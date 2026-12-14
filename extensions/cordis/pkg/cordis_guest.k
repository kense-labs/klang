// Shared pure-K guest call storage, fenced syntax parser, bridge generator,
// and source-map emitter for optional Cordis embedded languages
// (replaces extensions/cordis/src/guest_call.h and extensions/cordis/src/source_guest.h).

namespace cordis_guest;

import std;
import os;
import ffi;
import .cordis_service;

const KIND_INTEGER: i32 = 0;
const KIND_TEXT:    i32 = 1;
const KIND_BYTES:   i32 = 2;

struct GuestHandle { token: u64 = 0 }
struct GuestSlice { data: u64 = 0, len: i64 = 0 }

// ---- Heap-allocated Guest Call storage (guest_call.h) -----------------------
//
// Call layout (40 bytes):
//   0: inputs_ptr (u64 -> array of 40B Input records)
//   8: inputs_len (i64)
//  16: number (i64)
//  24: res_ptr (u64)
//  32: res_len (i64)
//
// Input record layout (40 bytes):
//   0: name_ptr (u64, NUL-terminated)
//   8: name_len (i64)
//  16: kind (i64)
//  24: number (i64) or bytes_ptr (u64)
//  32: bytes_len (i64)

fn slice_valid(s: GuestSlice) -> bool {
    s.len >= 0 && (s.data != 0 || s.len == 0)
}

fn call_new() -> GuestHandle {
    GuestHandle { token: ffi::alloc(40) }
}

fn call_valid(h: GuestHandle) -> i32 {
    if h.token != 0 { 1 } else { 0 }
}

fn call_clear_result(c: u64) {
    if c == 0 { return; }
    let rp = ffi::load_u64(c + 24);
    if rp != 0 { ffi::free(rp); }
    ffi::store_u64(c + 24, 0);
    ffi::store_i64(c + 32, 0);
}

fn call_set_result(c: u64, bytes: const u8[:]) {
    call_clear_result(c);
    if bytes.len == 0 { return; }
    let p = ffi::alloc(bytes.len + 1);
    if p == 0 { return; }
    let _ = ffi::write_bytes(p, bytes);
    ffi::store_u8(p + (bytes.len as u64), 0);
    ffi::store_u64(c + 24, p);
    ffi::store_i64(c + 32, bytes.len);
}

fn call_drop(h: GuestHandle) {
    let c = h.token;
    if c == 0 { return; }
    let ip = ffi::load_u64(c);
    let ilen = ffi::load_i64(c + 8);
    for i in 0..ilen {
        let base = ip + ((i * 40) as u64);
        ffi::free(ffi::load_u64(base));
        if ffi::load_i64(base + 16) != KIND_INTEGER {
            ffi::free(ffi::load_u64(base + 24));
        }
    }
    ffi::free(ip);
    call_clear_result(c);
    ffi::free(c);
}

fn call_add_integer(h: GuestHandle, name: GuestSlice, val: i64) -> i32 {
    let c = h.token;
    if c == 0 || !slice_valid(name) || cordis_service::fault_inject("cordis.guest.oom") { return 0; }
    let nlen = ffi::load_i64(c + 8);
    let nip = ffi::realloc(ffi::load_u64(c), (nlen + 1) * 40);
    if nip == 0 { return 0; }
    let np = ffi::alloc(name.len + 1);
    if np == 0 { ffi::store_u64(c, nip); return 0; }
    if name.len > 0 { ffi::memcpy(np, name.data, name.len); }
    ffi::store_u8(np + (name.len as u64), 0);
    let base = nip + ((nlen * 40) as u64);
    ffi::store_u64(base, np);
    ffi::store_i64(base + 8, name.len);
    ffi::store_i64(base + 16, KIND_INTEGER);
    ffi::store_i64(base + 24, val);
    ffi::store_i64(base + 32, 0);
    ffi::store_u64(c, nip);
    ffi::store_i64(c + 8, nlen + 1);
    1
}

fn call_add_slice(h: GuestHandle, name: GuestSlice, val: GuestSlice, kind: i32) -> i32 {
    let c = h.token;
    if c == 0 || !slice_valid(name) || !slice_valid(val) ||
       (kind != KIND_TEXT && kind != KIND_BYTES) || cordis_service::fault_inject("cordis.guest.oom") {
        return 0;
    }
    let nlen = ffi::load_i64(c + 8);
    let nip = ffi::realloc(ffi::load_u64(c), (nlen + 1) * 40);
    if nip == 0 { return 0; }
    let np = ffi::alloc(name.len + 1);
    let vp = ffi::alloc(val.len + 1);
    if np == 0 || vp == 0 {
        ffi::free(np);
        ffi::free(vp);
        ffi::store_u64(c, nip);
        return 0;
    }
    if name.len > 0 { ffi::memcpy(np, name.data, name.len); }
    ffi::store_u8(np + (name.len as u64), 0);
    if val.len > 0 { ffi::memcpy(vp, val.data, val.len); }
    ffi::store_u8(vp + (val.len as u64), 0);
    let base = nip + ((nlen * 40) as u64);
    ffi::store_u64(base, np);
    ffi::store_i64(base + 8, name.len);
    ffi::store_i64(base + 16, kind);
    ffi::store_u64(base + 24, vp);
    ffi::store_i64(base + 32, val.len);
    ffi::store_u64(c, nip);
    ffi::store_i64(c + 8, nlen + 1);
    1
}

fn call_result_integer(h: GuestHandle) -> i64 {
    if h.token == 0 { 0 } else { ffi::load_i64(h.token + 16) }
}

fn call_result_size(h: GuestHandle) -> i64 {
    if h.token == 0 { 0 } else { ffi::load_i64(h.token + 32) }
}

fn call_result_copy(h: GuestHandle, out: GuestSlice) {
    if h.token == 0 { return; }
    let rp = ffi::load_u64(h.token + 24);
    let rn = ffi::load_i64(h.token + 32);
    if out.data != 0 && out.len == rn && rn > 0 && rp != 0 {
        ffi::memcpy(out.data, rp, rn);
    }
}

// ---- Fenced guest syntax parser & K bridge lowering (source_guest.h) --------

struct Profile {
    language:        const u8[:] = "",
    title:           const u8[:] = "",
    quoted_language: const u8[:] = "",
    reserved:        const u8[:] = "",
    module:          const u8[:] = "",
    extension:       const u8[:] = "",
}

struct Binding {
    name:  cordis_graph::Span = cordis_graph::Span {},
    kind:  i32                = 0,
    start: i64                = 0,
    end:   i64                = 0,
}

struct Block {
    start:    i64 = 0,
    end:      i64 = 0,
    body:     i64 = 0,
    code_len: i64 = 0,
    bind_off: i64 = 0,
    bind_len: i64 = 0,
    result:   i32 = 0,
}

root struct ScanResult {
    pool:     u8[>..]      = [],
    bindings: Binding[>..] = [],
    blocks:   Block[>..]   = [],
    failed:   bool         = false,
    fail_off: i64          = 0,
    fail_msg: u8[>..]      = [],
}

fn word_start(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

fn word_part(c: u8) -> bool {
    word_start(c) || (c >= '0' && c <= '9')
}

fn is_space(c: u8) -> bool {
    c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

fn starts_at(text: const u8[:], pos: i64, needle: const u8[:]) -> bool {
    if pos + needle.len > text.len { return false; }
    cordis_graph::bytes_eq(text[pos..(pos + needle.len)], needle)
}

fn find_from(text: const u8[:], start: i64, needle: const u8[:]) -> i64 {
    var i = start;
    while i + needle.len <= text.len {
        if cordis_graph::bytes_eq(text[i..(i + needle.len)], needle) { return i; }
        i += 1;
    }
    -1
}

fn skip_comment(text: const u8[:], pos: i64&) -> bool {
    if starts_at(text, pos, "//") {
        pos += 2;
        while pos < text.len && text[pos] != '\n' && text[pos] != '\r' { pos += 1; }
        return true;
    }
    if !starts_at(text, pos, "/*") { return false; }
    pos += 2;
    var depth: i64 = 1;
    while depth > 0 && pos < text.len {
        if starts_at(text, pos, "/*") { depth += 1; pos += 2; }
        else if starts_at(text, pos, "*/") { depth -= 1; pos += 2; }
        else { pos += 1; }
    }
    true
}

fn skip_literal(text: const u8[:], pos: i64&) -> bool {
    if starts_at(text, pos, "\"\"\"") {
        pos += 3;
        let end = find_from(text, pos, "\"\"\"");
        pos = if end < 0 { text.len } else { end + 3 };
        return true;
    }
    if pos >= text.len { return false; }
    let q = text[pos];
    if q != '"' && q != '\'' { return false; }
    pos += 1;
    while pos < text.len {
        let ch = text[pos];
        pos += 1;
        if ch == '\\' && pos < text.len { pos += 1; }
        else if ch == q || ch == '\n' { break; }
    }
    true
}

fn skip_trivia(text: const u8[:], pos: i64&) {
    while pos < text.len {
        if is_space(text[pos]) { pos += 1; }
        else if !skip_comment(text, pos) { break; }
    }
}

fn take_tok(text: const u8[:], pos: i64&, tok: const u8[:]) -> bool {
    if !starts_at(text, pos, tok) { return false; }
    pos += tok.len;
    true
}

fn read_word(text: const u8[:], pos: i64&) -> const u8[:] {
    let s = pos;
    if pos < text.len && word_start(text[pos]) {
        pos += 1;
        while pos < text.len && word_part(text[pos]) { pos += 1; }
    }
    text[s..pos]
}

fn scan_blocks(text: const u8[:], prof: Profile, out: ScanResult&) -> bool {
    out.pool.clear();
    out.bindings.clear();
    out.blocks.clear();
    out.failed = false;
    out.fail_off = 0;
    out.fail_msg.clear();

    fn fail(off: i64, msg: const u8[:]) -> bool {
        out.failed = true;
        out.fail_off = off;
        out.fail_msg.clear();
        out.fail_msg.append(msg);
        false
    }

    var pos: i64 = 0;
    while pos < text.len {
        if skip_comment(text, pos) || skip_literal(text, pos) { continue; }
        if !word_start(text[pos]) { pos += 1; continue; }
        let start = pos;
        let nm = read_word(text, pos);
        if !cordis_graph::bytes_eq(nm, "using") || (start > 0 && word_part(text[start - 1])) { continue; }
        let resume = pos;
        skip_trivia(text, pos);
        if !take_tok(text, pos, prof.quoted_language) {
            pos = resume;
            continue;
        }

        // Parse Guest block header: (bindings) -> type {| \n ... |}
        skip_trivia(text, pos);
        if !take_tok(text, pos, "(") { return fail(pos, str("expected ( in ", prof.title, " using header")[..]); }
        skip_trivia(text, pos);

        let bind_off = out.bindings.len;
        var seen = cordis_graph::StrList {};
        while !take_tok(text, pos, ")") {
            let nstart = pos;
            let bname = read_word(text, pos);
            if bname.len == 0 { return fail(pos, str("expected a ", prof.title, " binding name")[..]); }
            if cordis_graph::bytes_eq(bname, "answer") ||
               cordis_graph::bytes_eq(bname, prof.reserved) ||
               !cordis_graph::strlist_insert_sorted(seen, bname) {
                return fail(nstart, str("invalid or duplicate ", prof.title, " binding ", bname)[..]);
            }
            skip_trivia(text, pos);
            if !take_tok(text, pos, ":") { return fail(pos, str("expected : in ", prof.title, " using header")[..]); }
            skip_trivia(text, pos);
            let tstart = pos;
            let tname = read_word(text, pos);
            var bkind: i32 = -1;
            if cordis_graph::bytes_eq(tname, "i64") { bkind = KIND_INTEGER; }
            else if cordis_graph::bytes_eq(tname, "text") { bkind = KIND_TEXT; }
            else if cordis_graph::bytes_eq(tname, "bytes") { bkind = KIND_BYTES; }
            else { return fail(tstart, str("expected i64, text or bytes in ", prof.title, " using header")[..]); }

            skip_trivia(text, pos);
            if !take_tok(text, pos, "=") { return fail(pos, str("expected = in ", prof.title, " using header")[..]); }
            skip_trivia(text, pos);
            let expr_start = pos;
            var pending: u8[>..] = [];
            var found_end = false;
            while pos < text.len {
                if skip_comment(text, pos) || skip_literal(text, pos) { continue; }
                let ch = text[pos];
                if pending.len == 0 && (ch == ')' || ch == ',') { found_end = true; break; }
                if ch == '(' { pending.push(')'); }
                else if ch == '[' { pending.push(']'); }
                else if ch == '{' { pending.push('}'); }
                else if ch == ')' || ch == ']' || ch == '}' {
                    if pending.len == 0 || pending[pending.len - 1] != ch {
                        return fail(pos, str("unbalanced ", prof.title, " binding expression")[..]);
                    }
                    pending.pop();
                }
                pos += 1;
            }
            if !found_end { return fail(pos, str("unterminated ", prof.title, " binding expression")[..]); }
            let expr_end = pos;
            if expr_end == expr_start {
                return fail(pos, str("expected a K expression for the ", prof.title, " binding")[..]);
            }
            out.bindings.push(Binding {
                name:  cordis_graph::pool_put(out.pool, bname),
                kind:  bkind,
                start: expr_start,
                end:   expr_end,
            });
            if take_tok(text, pos, ",") { skip_trivia(text, pos); }
            else if !starts_at(text, pos, ")") { return fail(pos, "expected comma or closing parenthesis"); }
        }
        let bind_len = out.bindings.len - bind_off;

        skip_trivia(text, pos);
        if !take_tok(text, pos, "->") { return fail(pos, str("expected -> in ", prof.title, " using header")[..]); }
        skip_trivia(text, pos);
        let rstart = pos;
        let rname = read_word(text, pos);
        var rkind: i32 = -1;
        if cordis_graph::bytes_eq(rname, "i64") { rkind = KIND_INTEGER; }
        else if cordis_graph::bytes_eq(rname, "text") { rkind = KIND_TEXT; }
        else if cordis_graph::bytes_eq(rname, "bytes") { rkind = KIND_BYTES; }
        else { return fail(rstart, str("expected i64, text or bytes in ", prof.title, " using header")[..]); }

        skip_trivia(text, pos);
        if !take_tok(text, pos, "{|") { return fail(pos, str("expected {| in ", prof.title, " using header")[..]); }
        while pos < text.len && (text[pos] == ' ' || text[pos] == '\t' || text[pos] == '\r') { pos += 1; }
        if !take_tok(text, pos, "\n") {
            return fail(pos, str("expected a newline after the ", prof.title, " opening fence")[..]);
        }
        let body = pos;
        var closed = false;
        var code_len:  i64 = 0;
        var block_end: i64 = 0;
        while pos < text.len {
            let line = pos;
            while pos < text.len && (text[pos] == ' ' || text[pos] == '\t') { pos += 1; }
            if take_tok(text, pos, "|}") {
                code_len = line - body;
                block_end = pos;
                closed = true;
                break;
            }
            let nl = find_from(text, pos, "\n");
            if nl < 0 { break; }
            pos = nl + 1;
        }
        if !closed { return fail(start, str("missing closing ", prof.title, " fence |}")[..]); }
        out.blocks.push(Block {
            start:    start, end: block_end, body: body, code_len: code_len,
            bind_off: bind_off, bind_len: bind_len, result: rkind,
        });
    }
    true
}

fn position_of(text: const u8[:], offset: i64) -> i32, i32 {
    var line: i32 = 1;
    var col:  i32 = 1;
    let lim = if offset < text.len { offset } else { text.len };
    for i in 0..lim {
        if text[i] == '\n' { line += 1; col = 1; }
        else { col += 1; }
    }
    return line, col;
}

fn append_quoted(out: u8[>..]&, value: const u8[:]) {
    let hex = "0123456789abcdef";
    out.push('"');
    for i in 0..value.len {
        let ch = value[i];
        if ch == '"' || ch == '\\' {
            out.push('\\');
            out.push(ch);
        } else if ch == '\n' {
            out.append("\\n");
        } else if ch >= 32 && ch <= 126 {
            out.push(ch);
        } else {
            out.append("\\x");
            out.push(hex[(ch >> 4) as i64]);
            out.push(hex[(ch & 15) as i64]);
        }
    }
    out.push('"');
}

fn module_path(path: const u8[:], out: u8[>..]&) {
    var dot:   i64 = -1;
    var slash: i64 = -1;
    for i in 0..path.len {
        if path[i] == '.' { dot = i; }
        else if path[i] == '/' { slash = i; }
    }
    if dot > 0 && (slash < 0 || dot > slash + 1) {
        out.append(path[0..dot]);
    } else {
        out.append(path);
    }
    out.append(".k");
}

fn runtime_asset_path(prof: Profile, out: u8[>..]&) {
    var hos: u8[>..] = [];
    let _ = host_os(hos);
    out.append(prof.language);
    if cordis_graph::bytes_eq(hos[..], "windows") { out.append("/runtime.dll"); }
    else if cordis_graph::bytes_eq(hos[..], "macos") || cordis_graph::bytes_eq(hos[..], "darwin") { out.append("/runtime.dylib"); }
    else { out.append("/runtime.so"); }
}

fn append_bridge_header(out: u8[>..]&, prof: Profile, rt_path: const u8[:]) {
    out.append("namespace ");
    out.append(prof.module);
    out.append(";\nextern \"assets/");
    out.append(rt_path);
    out.append("\" {\n");
    out.append("    fn bridge_new() -> own Call = \"k_cordis_"); out.append(prof.language); out.append("_new_v1\";\n");
    out.append("    fn bridge_valid(borrow call: Call) -> i32 = \"k_cordis_"); out.append(prof.language); out.append("_valid_v1\";\n");
    out.append("    fn bridge_drop(call: own Call) = \"k_cordis_"); out.append(prof.language); out.append("_drop_v1\";\n");
    out.append("    fn bridge_integer(borrow call: Call, name: const u8[:], value: i64) -> i32 = \"k_cordis_"); out.append(prof.language); out.append("_integer_v1\";\n");
    out.append("    fn bridge_slice(borrow call: Call, name: const u8[:], value: const u8[:], kind: i32) -> i32 = \"k_cordis_"); out.append(prof.language); out.append("_slice_v1\";\n");
    out.append("    fn bridge_eval(borrow call: Call, code: const u8[:], file: const u8[:], line: i64, kind: i32) -> i32 = \"k_cordis_"); out.append(prof.language); out.append("_eval_v1\";\n");
    out.append("    fn bridge_value(borrow call: Call) -> i64 = \"k_cordis_"); out.append(prof.language); out.append("_result_integer_v1\";\n");
    out.append("    fn bridge_size(borrow call: Call) -> i64 = \"k_cordis_"); out.append(prof.language); out.append("_result_size_v1\";\n");
    out.append("    fn bridge_copy(borrow call: Call, out: u8[:]) = \"k_cordis_"); out.append(prof.language); out.append("_result_copy_v1\";\n");
    out.append("}\nstruct Call { token: u64 }\n\nfn message(text: const u8[:]) -> u8[>..] {\n    var copy: u8[>..] = [];\n    copy.append(text);\n    return copy;\n}\n");
}

fn append_wrapper(bridge: u8[>..]&, prof: Profile, scan: ScanResult&, blk: Block,
                  number: i64, path: const u8[:], line: i32, program: const u8[:]) {
    let is_int = blk.result == KIND_INTEGER;
    let empty = if is_int { "0" } else { "[]" };
    bridge.append("\nfn block_");
    format(bridge, number);
    bridge.push('(');
    for i in 0..blk.bind_len {
        if i > 0 { bridge.append(", "); }
        bridge.push('p');
        format(bridge, i);
        bridge.append(": ");
        bridge.append(if scan.bindings[blk.bind_off + i].kind == KIND_INTEGER { "i64" } else { "const u8[:]" });
    }
    bridge.append(") -> ");
    bridge.append(if is_int { "i64" } else { "u8[>..]" });
    bridge.append(", u8[>..] {\n    let call = bridge_new();\n    defer bridge_drop(call);\n    if bridge_valid(call) == 0 { return ");
    bridge.append(empty);
    bridge.append(", message(\"cannot allocate ");
    bridge.append(prof.title);
    bridge.append(" call\"); }\n");
    for i in 0..blk.bind_len {
        let b = scan.bindings[blk.bind_off + i];
        bridge.append("    if ");
        bridge.append(if b.kind == KIND_INTEGER { "bridge_integer" } else { "bridge_slice" });
        bridge.append("(call, ");
        append_quoted(bridge, cordis_graph::span_str(scan.pool[..], b.name));
        bridge.append(", p");
        format(bridge, i);
        if b.kind != KIND_INTEGER {
            bridge.append(", ");
            format(bridge, b.kind);
        }
        bridge.append(") == 0 { return ");
        bridge.append(empty);
        bridge.append(", message(\"cannot copy ");
        bridge.append(prof.title);
        bridge.append(" binding\"); }\n");
    }
    bridge.append("    let status = bridge_eval(call, ");
    append_quoted(bridge, program);
    bridge.append(", ");
    append_quoted(bridge, path);
    bridge.append(", ");
    format(bridge, line);
    bridge.append(", ");
    format(bridge, blk.result);
    bridge.append(");\n    if status < 0 { return ");
    bridge.append(empty);
    bridge.append(", message(\"");
    bridge.append(prof.title);
    bridge.append(" bridge failed\"); }\n    var payload: u8[>..] = [];\n    payload.resize(bridge_size(call), 0);\n    bridge_copy(call, payload[..]);\n    if status == 0 { return ");
    bridge.append(empty);
    bridge.append(", payload; }\n    return ");
    bridge.append(if is_int { "bridge_value(call)" } else { "payload" });
    bridge.append(", [];\n}\n");
}

// Diagnostic state stored in heap (24 bytes):
//   0: file (i32), 4: line (i32), 8: col (i32), 12: pad
//  16: msg_ptr (u64), 24: msg_len (i64)  -> 32 bytes total
extern ptr fn call_emit_diag_v1(fp: u64, sink: u64, diag_ptr: u64) -> i32;
extern ptr fn call_emit_source_v1(fp: u64, sink: u64, result_ptr: u64) -> i32;

fn diag_clear(d: u64) {
    if d == 0 { return; }
    ffi::store_i32(d, -1);
    ffi::store_i32(d + 4, 0);
    ffi::store_i32(d + 8, 0);
    let mp = ffi::load_u64(d + 16);
    if mp != 0 { ffi::free(mp); }
    ffi::store_u64(d + 16, 0);
    ffi::store_i64(d + 24, 0);
}

fn diag_set(d: u64, file: i32, line: i32, col: i32, msg: const u8[:]) {
    diag_clear(d);
    ffi::store_i32(d, file);
    ffi::store_i32(d + 4, line);
    ffi::store_i32(d + 8, col);
    if msg.len > 0 {
        ffi::store_u64(d + 16, cordis_service::heap_dup_str(msg));
        ffi::store_i64(d + 24, msg.len);
    }
}

fn diag_report(d: u64, emit: u64, sink: u64) -> i32 {
    if d == 0 || emit == 0 { return 0; }
    let mp = ffi::load_u64(d + 16);
    let mn = ffi::load_i64(d + 24);
    if mp == 0 || mn <= 0 { return 0; }
    // k_cordis_diagnostic_v1 (40 bytes): file(0), line(4), col(8), end_line(12), end_col(16), sev(20=0), msg{data(24),size(32)}
    let issue = ffi::alloc(40);
    ffi::store_i32(issue, ffi::load_i32(d));
    ffi::store_i32(issue + 4, ffi::load_i32(d + 4));
    ffi::store_i32(issue + 8, ffi::load_i32(d + 8));
    ffi::store_u64(issue + 24, mp);
    ffi::store_u64(issue + 32, mn as u64);
    let rc = call_emit_diag_v1(emit, sink, issue);
    ffi::free(issue);
    rc
}

fn request_tracked_input(req: u64, name: const u8[:], out: u8[>..]&) -> bool {
    let inputs = ffi::load_u64(req + 16);
    let count = ffi::load_u64(req + 24);
    var i: u64 = 0;
    while i < count {
        let base = inputs + i * 32;
        var nm: u8[>..] = [];
        let np = ffi::load_u64(base);
        let nl = ffi::load_u64(base + 8);
        if np != 0 && nl > 0 { let _ = ffi::bytes(np, nl as i64, nm); }
        if cordis_graph::bytes_eq(nm[..], name) {
            let cp = ffi::load_u64(base + 16);
            let cl = ffi::load_u64(base + 24);
            if cp != 0 && cl > 0 { let _ = ffi::bytes(cp, cl as i64, out); }
            return true;
        }
        i += 1;
    }
    false
}

struct EmittedFile {
    path: cordis_graph::Span = cordis_graph::Span {},
    text: cordis_graph::Span = cordis_graph::Span {},
}

struct EmittedSpan {
    gen_path: cordis_graph::Span = cordis_graph::Span {},
    gen_off:  i64                = 0,
    src_idx:  i64                = 0,
    orig_off: i64                = 0,
    size:     i64                = 0,
}

fn emit_source_result(pool: const u8[:], modules: const EmittedFile[:],
                      artifacts: const EmittedFile[:], spans: const EmittedSpan[:],
                      emit: u64, sink: u64) -> i32 {
    if modules.len == 0 || emit == 0 { return 1; }
    let base_ptr = ffi::slice_ptr(pool);
    let f_arr = ffi::alloc(modules.len * 32);
    for i in 0..modules.len {
        let b = f_arr + ((i * 32) as u64);
        ffi::store_u64(b, base_ptr + (modules[i].path.off as u64));
        ffi::store_u64(b + 8, modules[i].path.len as u64);
        ffi::store_u64(b + 16, base_ptr + (modules[i].text.off as u64));
        ffi::store_u64(b + 24, modules[i].text.len as u64);
    }
    let a_arr = if artifacts.len > 0 { ffi::alloc(artifacts.len * 32) } else { 0 };
    for i in 0..artifacts.len {
        let b = a_arr + ((i * 32) as u64);
        ffi::store_u64(b, base_ptr + (artifacts[i].path.off as u64));
        ffi::store_u64(b + 8, artifacts[i].path.len as u64);
        ffi::store_u64(b + 16, base_ptr + (artifacts[i].text.off as u64));
        ffi::store_u64(b + 24, artifacts[i].text.len as u64);
    }
    let s_arr = if spans.len > 0 { ffi::alloc(spans.len * 48) } else { 0 };
    for i in 0..spans.len {
        let b = s_arr + ((i * 48) as u64);
        ffi::store_u64(b, base_ptr + (spans[i].gen_path.off as u64));
        ffi::store_u64(b + 8, spans[i].gen_path.len as u64);
        ffi::store_u64(b + 16, spans[i].gen_off as u64);
        ffi::store_u64(b + 24, spans[i].src_idx as u64);
        ffi::store_u64(b + 32, spans[i].orig_off as u64);
        ffi::store_u64(b + 40, spans[i].size as u64);
    }
    // k_cordis_source_result_v1 (56 bytes): entry{0,8}, modules(16), artifacts(24), mod_cnt(32), art_cnt(40), spans(48), span_cnt(56) -> 64 bytes!
    let res = ffi::alloc(64);
    ffi::store_u64(res, base_ptr + (modules[0].path.off as u64));
    ffi::store_u64(res + 8, modules[0].path.len as u64);
    ffi::store_u64(res + 16, f_arr);
    ffi::store_u64(res + 24, a_arr);
    ffi::store_u64(res + 32, modules.len as u64);
    ffi::store_u64(res + 40, artifacts.len as u64);
    ffi::store_u64(res + 48, s_arr);
    ffi::store_u64(res + 56, spans.len as u64);
    let ok = call_emit_source_v1(emit, sink, res) != 0;
    ffi::free(res);
    ffi::free(s_arr);
    ffi::free(a_arr);
    ffi::free(f_arr);
    if ok { 0 } else { 1 }
}
