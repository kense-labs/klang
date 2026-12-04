// Pure-K generator that extracts OrtApi vtable offsets from onnxruntime_c_api.h
// into a pure-K module (`ort_abi.k`) for extensions/cordis/src/onnx_inference.k.
// Usage: k run gen_ort_offsets.k -- /path/to/onnxruntime_c_api.h /path/to/ort_abi.k

import std;
import os;

fn is_ident(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'
}

fn is_ws(c: u8) -> bool {
    c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

fn eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len { if a[i] != b[i] { return false; } }
    true
}

fn find_sub(hay: const u8[:], start: i64, needle: const u8[:]) -> i64 {
    if needle.len == 0 { return start; }
    if start < 0 || needle.len > hay.len { return -1; }
    var i = start;
    while i + needle.len <= hay.len {
        var ok = true;
        for j in 0..needle.len {
            if hay[i + j] != needle[j] { ok = false; break; }
        }
        if ok { return i; }
        i += 1;
    }
    -1
}

fn strip_comments(src: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < src.len {
        if i + 1 < src.len && src[i] == '/' && src[i + 1] == '/' {
            i += 2;
            while i < src.len && src[i] != '\n' { i += 1; }
            continue;
        }
        if i + 1 < src.len && src[i] == '/' && src[i + 1] == '*' {
            i += 2;
            while i + 1 < src.len && !(src[i] == '*' && src[i + 1] == '/') { i += 1; }
            if i + 1 < src.len { i += 2; }
            out.push(' ');
            continue;
        }
        out.push(src[i]);
        i += 1;
    }
}

fn parse_api_version(src: const u8[:]) -> i64 {
    let tag = "#define ORT_API_VERSION ";
    var pos: i64 = 0;
    while pos < src.len {
        let p = find_sub(src, pos, tag);
        if p < 0 { break; }
        var i = p + tag.len;
        while i < src.len && (src[i] == ' ' || src[i] == '\t') { i += 1; }
        var v: i64 = 0;
        var got = false;
        while i < src.len && src[i] >= '0' && src[i] <= '9' {
            v = v * 10 + (src[i] - '0');
            got = true;
            i += 1;
        }
        if got && v > 0 { return v; }
        pos = p + tag.len;
    }
    0
}

fn trim(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && is_ws(s[a]) { a += 1; }
    while b > a && is_ws(s[b - 1]) { b -= 1; }
    s[a..b]
}

fn skip_ident(s: const u8[:], pos: i64) -> i64, i64 {
    var i = pos;
    while i < s.len && is_ws(s[i]) { i += 1; }
    let start = i;
    while i < s.len && is_ident(s[i]) { i += 1; }
    return start, i;
}

fn extract_member_name(stmt: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let s = trim(stmt);
    if s.len == 0 || s[0] == '#' { return false; }

    // ORT_CLASS_RELEASE(Foo) -> ReleaseFoo
    let cr = find_sub(s, 0, "ORT_CLASS_RELEASE(");
    if cr >= 0 {
        let a, b = skip_ident(s, cr + 18);
        if b > a {
            out.append("Release");
            out.append(s[a..b]);
            return true;
        }
        return false;
    }

    // ORT_API2_STATUS(Name, ...)
    let a2 = find_sub(s, 0, "ORT_API2_STATUS(");
    if a2 >= 0 {
        let a, b = skip_ident(s, a2 + 16);
        if b > a {
            out.append(s[a..b]);
            return true;
        }
        return false;
    }

    // ORT_API(ret, Name, ...)
    let a1 = find_sub(s, 0, "ORT_API(");
    if a1 >= 0 {
        var i = a1 + 8;
        while i < s.len && s[i] != ',' { i += 1; }
        if i < s.len {
            let a, b = skip_ident(s, i + 1);
            if b > a {
                out.append(s[a..b]);
                return true;
            }
        }
        return false;
    }

    // Raw function pointer: `ret (ORT_API_CALL* Name)(...)`
    let lp = find_sub(s, 0, "(");
    if lp >= 0 {
        var i = lp + 1;
        while i < s.len && s[i] != ')' && s[i] != '*' { i += 1; }
        if i < s.len && s[i] == '*' {
            let a, b = skip_ident(s, i + 1);
            if b > a {
                out.append(s[a..b]);
                return true;
            }
        }
    }
    false
}

struct Span { off: i64 = 0, len: i64 = 0 }

fn main() {
    let av = args();
    if av.len != 5 {
        write_stderr("usage: gen_ort_offsets <onnxruntime_c_api.h> <out_entry.k> <pkg_dir> <src_dir>\n");
        exit(2);
    }
    var raw: u8[>..] = [];
    if !read_file(av[1], raw) {
        write_stderr(str("cannot read ", av[1], "\n")[..]);
        exit(1);
    }
    var clean: u8[>..] = [];
    strip_comments(raw[..], clean);
    let ver = parse_api_version(clean[..]);
    if ver <= 0 {
        write_stderr("could not find ORT_API_VERSION\n");
        exit(1);
    }

    let hdr = find_sub(clean[..], 0, "struct OrtApi {");
    if hdr < 0 {
        write_stderr("could not find struct OrtApi {\n");
        exit(1);
    }
    var i = hdr + 15;
    var depth: i32 = 1;
    let body_start = i;
    while i < clean.len && depth > 0 {
        if clean[i] == '{' { depth += 1; }
        else if clean[i] == '}' { depth -= 1; }
        if depth > 0 { i += 1; }
    }
    let body = clean[body_start..i];

    var pool:  u8[>..]   = [];
    var names: Span[>..] = [];
    var offs:  i64[>..]  = [];
    var slot:  i64       = 0;

    var pos: i64 = 0;
    while pos < body.len {
        // Skip preprocessor lines (#ifdef / #endif / #pragma)
        while pos < body.len && is_ws(body[pos]) { pos += 1; }
        if pos < body.len && body[pos] == '#' {
            while pos < body.len && body[pos] != '\n' { pos += 1; }
            continue;
        }
        var end = pos;
        var pdepth: i32 = 0;
        while end < body.len {
            let c = body[end];
            if c == '(' { pdepth += 1; }
            else if c == ')' && pdepth > 0 { pdepth -= 1; }
            else if c == ';' && pdepth == 0 { break; }
            end += 1;
        }
        var mname: u8[>..] = [];
        if extract_member_name(body[pos..end], mname) {
            let off = pool.len;
            pool.append(mname[..]);
            names.push(Span { off: off, len: mname.len });
            offs.push(slot * 8);
            slot += 1;
        }
        pos = end + 1;
    }

    fn lookup(target: const u8[:]) -> i64 {
        for k in 0..names.len {
            let nm = pool[names[k].off..(names[k].off + names[k].len)];
            if eq(nm, target) { return offs[k]; }
        }
        -1
    }

    var out: u8[>..] = [];
    out.append("// Generated by gen_ort_offsets.k from onnxruntime_c_api.h\n");
    out.append("import cordis_service from \"");
    out.append(av[3]);
    out.append("\";\nimport onnx_inference from \"");
    out.append(av[4]);
    out.append("\";\n\nexport raw \"k_cordis_inference_v1\" fn entry() -> u64 {\n");
    out.append("    let offs: u64[37] = [\n");

    let required: const u8[:][32] = [
        "GetErrorMessage", "ReleaseStatus", "CreateEnv", "ReleaseEnv",
        "DisableTelemetryEvents", "CreateSessionOptions", "ReleaseSessionOptions",
        "SetSessionExecutionMode", "SetIntraOpNumThreads", "SetInterOpNumThreads",
        "CreateSessionFromArray", "ReleaseSession", "SessionGetInputCount",
        "SessionGetOutputCount", "SessionGetInputTypeInfo", "SessionGetOutputTypeInfo",
        "ReleaseTypeInfo", "CastTypeInfoToTensorInfo", "GetTensorElementType",
        "GetDimensionsCount", "GetDimensions", "GetAllocatorWithDefaultOptions",
        "SessionGetInputName", "SessionGetOutputName", "CreateCpuMemoryInfo",
        "ReleaseMemoryInfo", "CreateRunOptions", "ReleaseRunOptions",
        "RunOptionsSetTerminate", "CreateTensorWithDataAsOrtValue", "ReleaseValue", "Run",
    ];
    for r in 0..32 {
        let nm = required[r];
        let o = lookup(nm);
        if o < 0 {
            write_stderr(str("missing required OrtApi member: ", nm, "\n")[..]);
            exit(1);
        }
        out.append("        ");
        format(out, o);
        out.append(", // ");
        out.append(nm);
        out.push('\n');
    }

    let optional: const u8[:][5] = [
        "CreateAllocator", "ReleaseAllocator", "AllocatorGetStats",
        "GetKeyValue", "ReleaseKeyValuePairs",
    ];
    var has_arena = ver >= 23;
    for r in 0..5 {
        let nm = optional[r];
        let o = lookup(nm);
        if o < 0 { has_arena = false; }
        out.append("        ");
        format(out, if o >= 0 { o } else { 0 });
        out.append(", // ");
        out.append(nm);
        out.push('\n');
    }
    out.append("    ];\n    onnx_inference::entry_with_abi(");
    format(out, ver);
    out.append(", offs[..], ");
    out.append(if has_arena { "true" } else { "false" });
    out.append(")\n}\n");

    if !write_file(av[2], out[..]) {
        write_stderr(str("cannot write ", av[2], "\n")[..]);
        exit(1);
    }
}
