// Pure-K generator that parses PyConfig field offsets from CPython's
// cpython/initconfig.h and writes a thin pure-K entry wrapper for
// k_cordis_python_transform or k_cordis_python_runtime.
// Usage: k run gen_py_abi.k -- <mode:transform|runtime> <initconfig.h> <libpython_path> <python_exe> <out.k> <pkg_dir> <src_dir>

import std;
import os;

fn is_ws(c: u8) -> bool { c == ' ' || c == '\t' || c == '\r' || c == '\n' }
fn is_id(c: u8) -> bool { (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' }

fn eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len { if a[i] != b[i] { return false; } }
    true
}

fn find_sub(hay: const u8[:], start: i64, needle: const u8[:]) -> i64 {
    var i = start;
    while i + needle.len <= hay.len {
        var ok = true;
        for j in 0..needle.len { if hay[i + j] != needle[j] { ok = false; break; } }
        if ok { return i; }
        i += 1;
    }
    -1
}

fn align_up(v: i64, a: i64) -> i64 {
    (v + a - 1) & (~(a - 1))
}

fn quote_k(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for i in 0..s.len {
        let c = s[i];
        if c == '"' || c == '\\' { out.push('\\'); out.push(c); }
        else { out.push(c); }
    }
    out.push('"');
}

fn main() {
    let av = args();
    if av.len != 8 {
        write_stderr("usage: gen_py_abi <transform|runtime> <initconfig.h> <libpython> <python_exe> <out.k> <pkg_dir> <src_dir>\n");
        exit(2);
    }
    let mode = av[1];
    var raw: u8[>..] = [];
    if !read_file(av[2], raw) {
        write_stderr(str("cannot read ", av[2], "\n")[..]);
        exit(1);
    }
    var hos: u8[>..] = [];
    let _ = host_os(hos);
    let is_win = eq(hos[..], "windows");

    // Locate `typedef struct PyConfig {` (or `struct PyConfig {`)
    var start = find_sub(raw[..], 0, "struct PyConfig {");
    if start < 0 {
        write_stderr("cannot find struct PyConfig in initconfig.h\n");
        exit(1);
    }
    start += 17;
    let end_b = find_sub(raw[..], start, "} PyConfig;");
    if end_b < 0 {
        write_stderr("cannot find closing } PyConfig;\n");
        exit(1);
    }
    let body = raw[start..end_b];

    // Walk line-by-line computing C struct layout on 64-bit host (LP64 on POSIX, LLP64 on Windows).
    var off:      i64 = 0;
    var off_site: i64 = -1;
    var off_bc:   i64 = -1;
    var off_buf:  i64 = -1;
    var off_prog: i64 = -1;
    var skip_win = false;
    var in_block_comment = false;

    var pos: i64 = 0;
    while pos < body.len {
        var eol = pos;
        while eol < body.len && body[eol] != '\n' { eol += 1; }
        let line = body[pos..eol];
        pos = eol + 1;

        // Strip comments on this line
        var clean: u8[>..] = [];
        var i:     i64     = 0;
        while i < line.len {
            if in_block_comment {
                if i + 1 < line.len && line[i] == '*' && line[i + 1] == '/' {
                    in_block_comment = false;
                    i += 2;
                } else { i += 1; }
                continue;
            }
            if i + 1 < line.len && line[i] == '/' && line[i + 1] == '/' { break; }
            if i + 1 < line.len && line[i] == '/' && line[i + 1] == '*' {
                in_block_comment = true;
                i += 2;
                continue;
            }
            clean.push(line[i]);
            i += 1;
        }

        // Trim whitespace
        var a: i64 = 0;
        var b = clean.len;
        while a < b && is_ws(clean[a]) { a += 1; }
        while b > a && is_ws(clean[b - 1]) { b -= 1; }
        let s = clean[a..b];
        if s.len == 0 { continue; }
        if s[0] == '#' {
            if find_sub(s, 0, "MS_WINDOWS") >= 0 { skip_win = !is_win; }
            else if find_sub(s, 0, "endif") >= 0 { skip_win = false; }
            else if find_sub(s, 0, "else") >= 0 { skip_win = !skip_win; }
            continue;
        }
        if skip_win { continue; }
        let semi = find_sub(s, 0, ";");
        if semi < 0 { continue; }
        let decl = s[0..semi];

        // Extract field name (trailing identifier)
        var ne = decl.len;
        while ne > 0 && is_ws(decl[ne - 1]) { ne -= 1; }
        var ns = ne;
        while ns > 0 && is_id(decl[ns - 1]) { ns -= 1; }
        let fname = decl[ns..ne];
        let ty = decl[0..ns];

        var fsize:  i64 = 4;
        var falign: i64 = 4;
        if find_sub(ty, 0, "*") >= 0 {
            fsize = 8; falign = 8;
        } else if find_sub(ty, 0, "PyWideStringList") >= 0 {
            fsize = 16; falign = 8;
        } else if find_sub(ty, 0, "unsigned long") >= 0 {
            fsize = if is_win { 4 } else { 8 };
            falign = fsize;
        } else if find_sub(ty, 0, "Py_ssize_t") >= 0 || find_sub(ty, 0, "int64_t") >= 0 {
            fsize = 8; falign = 8;
        } else {
            fsize = 4; falign = 4;
        }
        off = align_up(off, falign);
        if eq(fname, "site_import") { off_site = off; }
        else if eq(fname, "write_bytecode") { off_bc = off; }
        else if eq(fname, "buffered_stdio") { off_buf = off; }
        else if eq(fname, "program_name") { off_prog = off; }
        off += fsize;
    }
    let total_size = align_up(off, 8);
    if off_site < 0 || off_bc < 0 || off_buf < 0 || off_prog < 0 {
        write_stderr("failed to find all PyConfig fields in initconfig.h\n");
        exit(1);
    }

    var out: u8[>..] = [];
    out.append("// Generated by gen_py_abi.k from CPython initconfig.h\n");
    out.append("import cordis_python from "); quote_k(out, av[6]); out.append(";\n");
    if eq(mode, "transform") {
        out.append("import python_transform from "); quote_k(out, av[7]); out.append(";\n\n");
        out.append("export raw \"k_cordis_source_transform_v1\" fn entry() -> u64 {\n    cordis_python::configure(");
        quote_k(out, av[3]); out.append(", "); quote_k(out, av[4]);
        out.append(", "); format(out, total_size);
        out.append(", "); format(out, off_site);
        out.append(", "); format(out, off_bc);
        out.append(", "); format(out, off_buf);
        out.append(", "); format(out, off_prog);
        out.append(");\n    python_transform::entry()\n}\n");
    } else {
        out.append("import python_runtime from "); quote_k(out, av[7]); out.append(";\n\n");
        out.append("fn init_cfg() {\n    cordis_python::configure(");
        quote_k(out, av[3]); out.append(", "); quote_k(out, av[4]);
        out.append(", "); format(out, total_size);
        out.append(", "); format(out, off_site);
        out.append(", "); format(out, off_bc);
        out.append(", "); format(out, off_buf);
        out.append(", "); format(out, off_prog);
        out.append(");\n}\n\n");
        out.append("export raw \"k_cordis_python_new_v1\" fn py_new() -> cordis_guest::GuestHandle { init_cfg(); cordis_guest::call_new() }\n");
        out.append("export raw \"k_cordis_python_valid_v1\" fn py_valid(h: cordis_guest::GuestHandle) -> i32 { cordis_guest::call_valid(h) }\n");
        out.append("export raw \"k_cordis_python_drop_v1\" fn py_drop(h: cordis_guest::GuestHandle) { cordis_guest::call_drop(h); }\n");
        out.append("export raw \"k_cordis_python_integer_v1\" fn py_int(h: cordis_guest::GuestHandle, n: cordis_guest::GuestSlice, v: i64) -> i32 { cordis_guest::call_add_integer(h, n, v) }\n");
        out.append("export raw \"k_cordis_python_slice_v1\" fn py_sl(h: cordis_guest::GuestHandle, n: cordis_guest::GuestSlice, v: cordis_guest::GuestSlice, k: i32) -> i32 { cordis_guest::call_add_slice(h, n, v, k) }\n");
        out.append("export raw \"k_cordis_python_eval_v1\" fn py_eval(h: cordis_guest::GuestHandle, code: cordis_guest::GuestSlice, file: cordis_guest::GuestSlice, line: i64, kind: i32) -> i32 { init_cfg(); python_runtime::eval_v1(h, code, file, line, kind) }\n");
        out.append("export raw \"k_cordis_python_result_integer_v1\" fn py_ri(h: cordis_guest::GuestHandle) -> i64 { cordis_guest::call_result_integer(h) }\n");
        out.append("export raw \"k_cordis_python_result_size_v1\" fn py_rs(h: cordis_guest::GuestHandle) -> i64 { cordis_guest::call_result_size(h) }\n");
        out.append("export raw \"k_cordis_python_result_copy_v1\" fn py_rc(h: cordis_guest::GuestHandle, out: cordis_guest::GuestSlice) { cordis_guest::call_result_copy(h, out); }\n");
    }
    if !write_file(av[5], out[..]) {
        write_stderr(str("cannot write ", av[5], "\n")[..]);
        exit(1);
    }
}
