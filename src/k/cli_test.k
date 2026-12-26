// Self-hosted `k test` overlay synthesizer and report/list renderer, migrated
// from src/cli_test.h.

import .fsutil;
import .sha256;
import .project_graph;
import .project_manifest;
import std;
import os;
import json;
import .compiler.parser;

// Formally verified worker-pool concurrency calculation (`k verify --solver builtin --stats`).
pure fn test_effective_jobs(req: i64, cores: i64, total: i64) -> i64
    requires non_neg: req >= 0 && cores >= 1 && total >= 1
    ensures in_bounds: result >= 1 && result <= total
{
    let eff = if req == 0 { cores } else { req };
    let capped = if eff > 64 { 64 } else { eff };
    return if capped > total { total } else { capped };
}

fn sh_test_find_llvm_tool(name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if fs_find_on_path(name, out) { return true; }
    var xcmd: u8[>..] = [];
    if fs_find_on_path("xcrun", xcmd) {
        var argv: u8[>..] = [];
        argv.append(xcmd[..]); argv.push(0);
        argv.append("-f"); argv.push(0);
        argv.append(name); argv.push(0);
        argv.push(0);
        var buf: u8[>..] = [];
        let rc, fl = fs_run_proc_capture(argv[..], 5000, 4096, buf);
        if (fl & 1) != 0 && rc == 0 {
            var n = buf.len;
            while n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r' || buf[n - 1] == ' ') { n -= 1; }
            if n > 0 {
                out.append(buf[0..n]);
                return true;
            }
        }
    }
    return false;
}

fn sh_test_drain_pipe(pid: i64, is_err: bool, max_bytes: i64, cur_bytes: i64&,
                      out: u8[>..]&, truncated: bool&) -> bool {
    var sink: u8[>..] = [];
    while true {
        let rem = max_bytes - cur_bytes;
        let before = out.len;
        let n = if rem > 0 {
            if is_err { proc_read_err(pid, out, rem) }
            else { proc_read_out(pid, out, rem) }
        } else {
            sink.clear();
            let dn = if is_err { proc_read_err(pid, sink, 65536) } else { proc_read_out(pid, sink, 65536) };
            if dn > 0 { truncated = true; }
            dn
        };
        if out.len > before { cur_bytes += out.len - before; }
        if n == 0 || n == -1 { return false; }
        if n == -2 { return true; }
    }
    return false;
}

fn sh_discover_tests_into(src: const u8[:], out: u8[>..]&) -> i64 {
    let nd = comp_parse_source(src, 0, false);
    if nd > 0 { return -1; }
    var has_main = false;
    var cnt: i64 = 0;
    var i:   i64 = 0;
    while i < g_ast_topdecls.len {
        let d = g_ast_nodes[g_ast_topdecls[i] as i64];
        if d.kind == NK_FNDECL {
            let sf = g_ast_fns[d.a as i64];
            if (sf.flags & FNF_ASYNC_MAIN) != 0 || ast_span_eq_str(sf.qname, "main") {
                has_main = true;
            } else if (sf.flags & (FNF_EXTERN | FNF_THREAD)) == 0 && sf.params_len == 0 {
                let nm = ast_str(sf.name);
                if nm.len >= 5 && (sh_bytes_eq(nm[0..5], "test_") || sh_bytes_eq(nm[0..5], "prop_")) {
                    out.append(ast_str(sf.qname));
                    out.push(0);
                    out.push(if (sf.flags & FNF_ASYNC) != 0 || sf.async_body != NO_ID { '1' } else { '0' });
                    out.push(0);
                    cnt += 1;
                }
            }
        }
        i += 1;
    }
    if has_main || cnt == 0 { return 0; }
    cnt
}

fn sh_build_test_overlay(out: u8[>..]&, src: const u8[:], fn_name: const u8[:], is_async: bool) {
    out.append(src);
    if out.len > 0 && out[out.len - 1] != '\n' {
        out.push('\n');
    }
    out.append("fn ::main() { ");
    out.append(fn_name);
    if is_async {
        out.append("().join();");
    } else {
        out.append("();");
    }
    out.append(" }\n");
}

// Renders `k test --list` (text or json) from NUL-delimited `count, label...`.
fn sh_render_test_list(out: u8[>..]&, as_json: bool, packed: const u8[:]) {
    var cur = ShCursor { pos: 0 };
    let n = sh_cur_i64(packed, cur);
    if as_json {
        out.push('{');
        sh_json_member_i64(out, false, "count", n);
        sh_json_key(out, true, "tests");
        out.push('[');
        for i in 0..n {
            let la, lb = sh_cur_str(packed, cur);
            if i > 0 { out.push(','); }
            sh_append_json_quoted(out, packed[la..lb]);
        }
        out.append("]}\n");
    } else {
        for _ in 0..n {
            let la, lb = sh_cur_str(packed, cur);
            out.append(packed[la..lb]);
            out.push('\n');
        }
    }
}

fn sh_extract_line_tag(text: const u8[:], prefix: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var p: i64 = 0;
    while p < text.len {
        var e = p;
        while e < text.len && text[e] != '\n' && text[e] != '\r' { e += 1; }
        if e - p > prefix.len && sh_bytes_eq(text[p..p + prefix.len], prefix) {
            out.append(text[p + prefix.len..e]);
            return true;
        }
        p = e;
        while p < text.len && (text[p] == '\n' || text[p] == '\r') { p += 1; }
    }
    return false;
}

// Renders `k test` final summary (text or json).
// Packed format: passed, failed, skipped, filtered_out, total_ms, n_cases,
// then for each case: label, status, ms, truncated, byte count and output bytes.
fn sh_render_test_report(out: u8[>..]&, as_json: bool, packed: const u8[:]) {
    var cur = ShCursor { pos: 0 };
    let passed = sh_cur_i64(packed, cur);
    let failed = sh_cur_i64(packed, cur);
    let skipped = sh_cur_i64(packed, cur);
    let filtered_out = sh_cur_i64(packed, cur);
    let total_ms = sh_cur_i64(packed, cur);
    let n = sh_cur_i64(packed, cur);

    if as_json {
        out.push('{');
        sh_json_member_bool(out, false, "ok", failed == 0);
        sh_json_member_i64(out, true, "passed", passed);
        sh_json_member_i64(out, true, "failed", failed);
        sh_json_member_i64(out, true, "skipped", skipped);
        sh_json_member_i64(out, true, "filtered_out", filtered_out);
        sh_json_member_i64(out, true, "duration_ms", total_ms);
        sh_json_key(out, true, "tests");
        out.push('[');
        for i in 0..n {
            let la, lb = sh_cur_str(packed, cur);
            let status = sh_cur_i64(packed, cur);
            let ms = sh_cur_i64(packed, cur);
            let truncated = sh_cur_i64(packed, cur) != 0;
            let size = sh_cur_i64(packed, cur);
            let oa = cur.pos;
            let ob = oa + size;
            cur.pos = ob;
            if i > 0 { out.push(','); }
            out.push('{');
            sh_json_member_str(out, false, "name", packed[la..lb]);
            sh_json_member_str(out, true, "status", if status == 1 { "ok" } else if status == 2 { "timeout" } else { "failed" });
            sh_json_member_i64(out, true, "duration_ms", ms);
            if truncated { sh_json_member_bool(out, true, "output_truncated", true); }
            if ob > oa {
                var prop_seed:   u8[>..] = [];
                var prop_replay: u8[>..] = [];
                var diff_json:   u8[>..] = [];
                if sh_extract_line_tag(packed[oa..ob], "K_PROP_SEED=", prop_seed) {
                    sh_json_member_str(out, true, "seed", prop_seed[..]);
                }
                if sh_extract_line_tag(packed[oa..ob], "K_PROP_REPLAY=", prop_replay) {
                    sh_json_member_str(out, true, "replay", prop_replay[..]);
                }
                if sh_extract_line_tag(packed[oa..ob], "K_TEST_DIFF_JSON=", diff_json) &&
                   diff_json.len >= 2 && diff_json[0] == '{' && diff_json[diff_json.len - 1] == '}' {
                    out.append(",\"diff\":");
                    out.append(diff_json[..]);
                }
                sh_json_member_str(out, true, "output", packed[oa..ob]);
            }
            out.push('}');
        }
        out.append("]}\n");
    } else {
        out.append("\ntest result: ");
        out.append(if failed == 0 { "ok" } else { "FAILED" });
        out.append(". ");
        sh_append_i64(out, passed);
        out.append(" passed; ");
        sh_append_i64(out, failed);
        out.append(" failed; ");
        sh_append_i64(out, skipped);
        out.append(" skipped; ");
        sh_append_i64(out, filtered_out);
        out.append(" filtered out (");
        sh_append_i64(out, total_ms);
        out.append(" ms)\n");
    }
}

fn sh_test_parse_uint(s: const u8[:], max_val: i64) -> bool, i64 {
    if s.len == 0 { return false, 0; }
    var v: i64 = 0;
    for i in 0..s.len {
        let c = s[i];
        if !sh_is_digit(c) { return false, 0; }
        v = v * 10 + (c - '0');
        if v > max_val { return false, 0; }
    }
    return true, v;
}

fn sh_test_error(as_json: bool, code: const u8[:], msg: const u8[:]) -> i64 {
    if as_json {
        var out: u8[>..] = "{\"error\":{";
        sh_json_member_str(out, false, "code", code);
        sh_json_member_str(out, true, "message", msg);
        out.append("}}\n");
        write_stdout(out[..]);
        flush_stdout();
    } else {
        var err: u8[>..] = "k test: ";
        err.append(msg);
        err.push('\n');
        write_stderr(err[..]);
    }
    1
}

fn sh_build_test_overlay_file(filename: const u8[:], out: u8[>..]&) -> bool {
    var doc_ov: u8[>..] = [];
    if env("K_TEST_DOC_OVERLAY", doc_ov) && doc_ov.len > 0 {
        return fs_read_source(doc_ov[..], out);
    }
    var fn_nm: u8[>..] = [];
    if !env("K_TEST_CASE_FN", fn_nm) || fn_nm.len == 0 { return false; }
    var src: u8[>..] = [];
    if !fs_read_source(filename, src) { return false; }
    var async_env: u8[>..] = [];
    let is_async = env("K_TEST_CASE_ASYNC", async_env) && sh_bytes_eq(async_env[..], "1");
    sh_build_test_overlay(out, src[..], fn_nm[..], is_async);
    true
}

// ============================================================================
// Inline Snapshot Patcher (`k test --update`) & Executable Doc Tests (`k test --doc`)
// ============================================================================

fn sh_test_hex_digit(v: u8) -> u8 {
    return if v < 10 { '0' + v } else { 'a' + (v - 10) };
}

fn sh_test_append_k_str(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for i in 0..s.len {
        let c = s[i];
        if c == '\\' { out.append("\\\\"); }
        else if c == '"' { out.append("\\\""); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c >= 32 && c <= 126 { out.push(c); }
        else {
            out.append("\\x");
            out.push(sh_test_hex_digit((c >> 4) & 0xF));
            out.push(sh_test_hex_digit(c & 0xF));
        }
    }
    out.push('"');
}

fn sh_test_skip_ws_comments(src: const u8[:], pos: i64) -> i64 {
    var p = pos;
    while p < src.len {
        let c = src[p];
        if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
            p += 1;
        } else if c == '/' && p + 1 < src.len && src[p + 1] == '/' {
            p += 2;
            while p < src.len && src[p] != '\n' { p += 1; }
        } else if c == '/' && p + 1 < src.len && src[p + 1] == '*' {
            p += 2;
            while p + 1 < src.len && !(src[p] == '*' && src[p + 1] == '/') { p += 1; }
            if p + 1 < src.len { p += 2; }
        } else {
            break;
        }
    }
    return p;
}

fn sh_test_scan_str_lit(src: const u8[:], start: i64) -> i64 {
    if start >= src.len || src[start] != '"' { return -1; }
    if start + 2 < src.len && src[start + 1] == '"' && src[start + 2] == '"' {
        var p = start + 3;
        while p + 2 < src.len {
            if src[p] == '"' && src[p + 1] == '"' && src[p + 2] == '"' { return p + 3; }
            p += 1;
        }
        return -1;
    }
    var p = start + 1;
    while p < src.len {
        if src[p] == '\\' { p += 2; continue; }
        if src[p] == '"' { return p + 1; }
        p += 1;
    }
    return -1;
}

fn sh_test_decode_str_lit(lit: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if lit.len < 2 || lit[0] != '"' || lit[lit.len - 1] != '"' { return false; }
    var p: i64 = 1;
    let end = lit.len - 1;
    while p < end {
        if lit[p] == '\\' && p + 1 < end {
            let e = lit[p + 1];
            if e == 'n' { out.push('\n'); p += 2; }
            else if e == 'r' { out.push('\r'); p += 2; }
            else if e == 't' { out.push('\t'); p += 2; }
            else if e == '\\' { out.push('\\'); p += 2; }
            else if e == '"' { out.push('"'); p += 2; }
            else { out.push(e); p += 2; }
        } else {
            out.push(lit[p]);
            p += 1;
        }
    }
    return true;
}

fn sh_test_is_ident_char(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}

// Locate byte range `[lo, hi)` of `fn <fn_name>(...) { ... }` in `src`.
// Falls back to `(0, src.len)` if `fn_name` is empty or not found.
fn sh_test_find_fn_range(src: const u8[:], fn_name: const u8[:]) -> i64, i64 {
    if fn_name.len == 0 { return 0, src.len; }
    // Strip optional `ns::` prefix from qualified test name.
    var short_nm = fn_name;
    var ci = fn_name.len - 1;
    while ci > 0 {
        if fn_name[ci - 1] == ':' && fn_name[ci] == ':' {
            short_nm = fn_name[(ci + 1)..fn_name.len];
            break;
        }
        ci -= 1;
    }
    var p: i64 = 0;
    while p < src.len {
        let c = src[p];
        if c == '/' && p + 1 < src.len && src[p + 1] == '/' {
            p += 2; while p < src.len && src[p] != '\n' { p += 1; } continue;
        }
        if c == '/' && p + 1 < src.len && src[p + 1] == '*' {
            p += 2; while p + 1 < src.len && !(src[p] == '*' && src[p + 1] == '/') { p += 1; }
            if p + 1 < src.len { p += 2; } continue;
        }
        if c == '"' {
            let se = sh_test_scan_str_lit(src, p);
            if se < 0 { break; } p = se; continue;
        }
        if sh_test_is_ident_char(c) {
            let s0 = p;
            while p < src.len && sh_test_is_ident_char(src[p]) { p += 1; }
            if !sh_bytes_eq(src[s0..p], "fn") { continue; }
            var q = sh_test_skip_ws_comments(src, p);
            if q + 1 < src.len && src[q] == ':' && src[q + 1] == ':' { q += 2; }
            let ns0 = q;
            while q < src.len && (sh_test_is_ident_char(src[q]) || src[q] == ':') { q += 1; }
            let decl_nm = src[ns0..q];
            if !sh_bytes_eq(decl_nm, fn_name) && !sh_bytes_eq(decl_nm, short_nm) { continue; }
            let lp = sh_test_skip_ws_comments(src, q);
            if lp >= src.len || src[lp] != '(' { continue; }
            // Advance to opening `{` of function body
            var cur = lp;
            var pd: i64 = 0;
            while cur < src.len {
                if src[cur] == '(' { pd += 1; cur += 1; }
                else if src[cur] == ')' { pd -= 1; cur += 1; if pd == 0 { break; } }
                else if src[cur] == '"' { let se = sh_test_scan_str_lit(src, cur); cur = if se < 0 { src.len } else { se }; }
                else { cur += 1; }
            }
            while cur < src.len && src[cur] != '{' && src[cur] != ';' {
                if src[cur] == '"' { let se = sh_test_scan_str_lit(src, cur); cur = if se < 0 { src.len } else { se }; }
                else { cur += 1; }
            }
            if cur >= src.len || src[cur] != '{' { continue; }
            let body_lo = cur;
            var bd: i64 = 1;
            cur += 1;
            while cur < src.len && bd > 0 {
                if src[cur] == '/' && cur + 1 < src.len && src[cur + 1] == '/' {
                    cur += 2; while cur < src.len && src[cur] != '\n' { cur += 1; } continue;
                }
                if src[cur] == '"' { let se = sh_test_scan_str_lit(src, cur); cur = if se < 0 { src.len } else { se }; continue; }
                if src[cur] == '{' { bd += 1; }
                else if src[cur] == '}' { bd -= 1; }
                cur += 1;
            }
            return body_lo, cur;
        }
        p += 1;
    }
    return 0, src.len;
}

// Patch matching `expect_snapshot("id", ..., "OLD")` / `check_snapshot(...)` /
// `suite_expect_snapshot(s, "id", ..., "OLD")` literal inside `src` (scoped to `fn_name` when given).
fn sh_test_patch_snapshot_in_src(src: u8[>..]&, id: const u8[:], actual: const u8[:], fn_name: const u8[:]) -> bool {
    let scan_lo, scan_hi = sh_test_find_fn_range(src[..], fn_name);
    var p: i64 = scan_lo;
    while p < scan_hi {
        let c = src[p];
        if c == '/' && p + 1 < src.len && src[p + 1] == '/' {
            p += 2;
            while p < src.len && src[p] != '\n' { p += 1; }
            continue;
        }
        if c == '/' && p + 1 < src.len && src[p + 1] == '*' {
            p += 2;
            while p + 1 < src.len && !(src[p] == '*' && src[p + 1] == '/') { p += 1; }
            if p + 1 < src.len { p += 2; }
            continue;
        }
        if c == '"' {
            let se = sh_test_scan_str_lit(src[..], p);
            if se < 0 { break; }
            p = se;
            continue;
        }
        if c == '\'' {
            p += 1;
            while p < src.len {
                if src[p] == '\\' { p += 2; continue; }
                if src[p] == '\'' { p += 1; break; }
                p += 1;
            }
            continue;
        }
        if sh_test_is_ident_char(c) {
            let is = p;
            while p < src.len && sh_test_is_ident_char(src[p]) { p += 1; }
            let nm = src[is..p];
            var id_arg_idx:  i64 = -1;
            var exp_arg_idx: i64 = -1;
            if sh_bytes_eq(nm, "expect_snapshot") || sh_bytes_eq(nm, "check_snapshot") {
                id_arg_idx = 0;
                exp_arg_idx = 2;
            } else if sh_bytes_eq(nm, "suite_expect_snapshot") {
                id_arg_idx = 1;
                exp_arg_idx = 3;
            }
            if id_arg_idx < 0 { continue; }
            let lp = sh_test_skip_ws_comments(src[..], p);
            if lp >= src.len || src[lp] != '(' { continue; }
            // Split top-level call arguments inside `(...)`
            var arg_s: i64[8] = [0; 8];
            var arg_e: i64[8] = [0; 8];
            var argc:  i64    = 0;
            var cur = lp + 1;
            var as0 = cur;
            var depth: i64 = 1;
            while cur < src.len && depth > 0 {
                let ch = src[cur];
                if ch == '/' && cur + 1 < src.len && src[cur + 1] == '/' {
                    cur += 2;
                    while cur < src.len && src[cur] != '\n' { cur += 1; }
                    continue;
                }
                if ch == '"' {
                    let se = sh_test_scan_str_lit(src[..], cur);
                    if se < 0 { cur = src.len; break; }
                    cur = se;
                    continue;
                }
                if ch == '\'' {
                    cur += 1;
                    while cur < src.len {
                        if src[cur] == '\\' { cur += 2; continue; }
                        if src[cur] == '\'' { cur += 1; break; }
                        cur += 1;
                    }
                    continue;
                }
                if ch == '(' || ch == '[' || ch == '{' { depth += 1; cur += 1; }
                else if ch == ')' || ch == ']' || ch == '}' {
                    depth -= 1;
                    if depth == 0 {
                        if argc < 8 { arg_s[argc] = as0; arg_e[argc] = cur; argc += 1; }
                    }
                    cur += 1;
                } else if ch == ',' && depth == 1 {
                    if argc < 8 { arg_s[argc] = as0; arg_e[argc] = cur; argc += 1; }
                    cur += 1;
                    as0 = cur;
                } else {
                    cur += 1;
                }
            }
            if argc <= exp_arg_idx { continue; }
            let ids = sh_test_skip_ws_comments(src[..], arg_s[id_arg_idx]);
            let ide = sh_test_scan_str_lit(src[..], ids);
            if ide < 0 || ide > arg_e[id_arg_idx] { continue; }
            var dec_id: u8[>..] = [];
            if !sh_test_decode_str_lit(src[ids..ide], dec_id) || !sh_bytes_eq(dec_id[..], id) { continue; }
            let exs = sh_test_skip_ws_comments(src[..], arg_s[exp_arg_idx]);
            let exe_end = sh_test_scan_str_lit(src[..], exs);
            if exe_end < 0 || exe_end > arg_e[exp_arg_idx] { continue; }
            var next_src: u8[>..] = [];
            next_src.append(src[0..exs]);
            sh_test_append_k_str(next_src, actual);
            next_src.append(src[exe_end..src.len]);
            src.clear();
            src.append(next_src[..]);
            return true;
        } else {
            p += 1;
        }
    }
    return false;
}

fn sh_test_apply_snapshot_file(snap_dat_path: const u8[:], test_src_path: const u8[:], fn_name: const u8[:]) -> i64 {
    var dat: u8[>..] = [];
    if !read_file(snap_dat_path, dat) || dat.len == 0 { return 0; }
    var src: u8[>..] = [];
    if !read_file(test_src_path, src) { return 0; }
    var updated: i64 = 0;
    var p:       i64 = 0;
    while p < dat.len {
        let c1 = sh_find_byte(dat[..], p, ':');
        if c1 < 0 { break; }
        let ok1, id_len = sh_test_parse_uint(dat[p..c1], 1048576);
        if !ok1 || c1 + 1 + id_len > dat.len { break; }
        let id = dat[(c1 + 1)..(c1 + 1 + id_len)];
        let p2 = c1 + 1 + id_len;
        let c2 = sh_find_byte(dat[..], p2, ':');
        if c2 < 0 { break; }
        let ok2, val_len = sh_test_parse_uint(dat[p2..c2], 16777216);
        if !ok2 || c2 + 1 + val_len > dat.len { break; }
        let actual = dat[(c2 + 1)..(c2 + 1 + val_len)];
        p = c2 + 1 + val_len;
        if p < dat.len && dat[p] == '\n' { p += 1; }
        if sh_test_patch_snapshot_in_src(src, id, actual, fn_name) {
            updated += 1;
        }
    }
    if updated > 0 {
        let _ = write_file_atomic(test_src_path, src[..]);
    }
    return updated;
}

fn sh_test_trim_line(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r') { b -= 1; }
    return s[a..b];
}

// Find offset immediately after top-level `namespace`/`import` lines so doc-test imports splice cleanly.
fn sh_test_after_header_imports(src: const u8[:]) -> i64 {
    var pos:   i64 = 0;
    var after: i64 = 0;
    while pos < src.len {
        var nl = sh_find_byte(src, pos, '\n');
        if nl < 0 { nl = src.len; }
        let tr = sh_test_trim_line(src[pos..nl]);
        if tr.len == 0 || sh_starts_with(tr, "//") || sh_starts_with(tr, "namespace ") || sh_starts_with(tr, "import ") {
            after = if nl < src.len { nl + 1 } else { src.len };
            pos = after;
        } else {
            break;
        }
    }
    return after;
}

fn sh_test_has_real_main(src: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < src.len {
        var nl = sh_find_byte(src, pos, '\n');
        if nl < 0 { nl = src.len; }
        let tr = sh_test_trim_line(src[pos..nl]);
        if tr.len > 0 && !sh_starts_with(tr, "//") {
            if sh_contains(tr, "fn main(") || sh_contains(tr, "fn ::main(") || sh_contains(tr, "async fn main(") {
                return true;
            }
        }
        pos = if nl < src.len { nl + 1 } else { src.len };
    }
    return false;
}

// Extract executable `/// ```k` fenced doc-test blocks into `tmp_dir`.
// Modes: 0 = run (expect exit 0), 1 = check (expect exit 0), 2 = compile_fail (expect non-zero).
fn sh_test_extract_doc_tests(orig_file: const u8[:], src: const u8[:], tmp_dir: const u8[:],
                             doc_seq: i64&, filter: const u8[:],
                             sel_buf: u8[>..]&, sel_cnt: i64&, filtered_out: i64&,
                             doc_ignored: i64&, c_doc_mode: u8[>..]&) {
    let orig_has_main = sh_test_has_real_main(src);
    var in_fence = false;
    var mode:       u8      = 0;
    var start_line: i64     = 0;
    var body:       u8[>..] = [];
    var line_no:    i64     = 0;
    var p:          i64     = 0;
    while p <= src.len {
        let nl = if p < src.len { sh_find_byte(src, p, '\n') } else { -1 };
        let le = if nl >= 0 { nl } else { src.len };
        line_no += 1;
        let raw_line = if p <= le { src[p..le] } else { "" };
        let tr = sh_test_trim_line(raw_line);
        let is_doc = tr.len >= 3 && tr[0] == '/' && tr[1] == '/' && tr[2] == '/';
        if is_doc {
            var after = tr[3..tr.len];
            if after.len > 0 && after[0] == ' ' { after = after[1..after.len]; }
            let atr = sh_test_trim_line(after);
            if !in_fence {
                if atr.len >= 4 && sh_starts_with(atr, "```") {
                    let info = sh_test_trim_line(atr[3..atr.len]);
                    let is_k = sh_bytes_eq(info, "k") || sh_starts_with(info, "k ") || sh_starts_with(info, "k,");
                    if is_k {
                        in_fence = true;
                        start_line = line_no;
                        body.clear();
                        if sh_contains(info, "ignore") { mode = 3; }
                        else if sh_contains(info, "compile_fail") { mode = 2; }
                        else if sh_contains(info, "check") { mode = 1; }
                        else { mode = 0; }
                    }
                }
            } else {
                if atr.len >= 3 && sh_starts_with(atr, "```") {
                    in_fence = false;
                    if mode == 3 {
                        doc_ignored += 1;
                    } else {
                        var lbl: u8[>..] = [];
                        lbl.append(orig_file);
                        lbl.append(":L");
                        sh_append_i64(lbl, start_line);
                        lbl.append(" (doc)");
                        if filter.len > 0 && !sh_contains(lbl[..], filter) {
                            filtered_out += 1;
                        } else {
                            var syn: u8[>..] = [];
                            let has_main = sh_contains(body[..], "fn main(") ||
                                           sh_contains(body[..], "fn ::main(") ||
                                           sh_contains(body[..], "async fn main(");
                            let use_overlay = !has_main;
                            if has_main {
                                syn.append(body[..]);
                            } else {
                                var imps:  u8[>..] = [];
                                var stmts: u8[>..] = [];
                                var has_std = use_overlay && sh_contains(src, "import std;");
                                var bp: i64 = 0;
                                while bp < body.len {
                                    var be = sh_find_byte(body[..], bp, '\n');
                                    if be < 0 { be = body.len; }
                                    let bl = body[bp..be];
                                    let btr = sh_test_trim_line(bl);
                                    if sh_starts_with(btr, "import ") {
                                        if sh_starts_with(btr, "import std;") { has_std = true; }
                                        imps.append(bl); imps.push('\n');
                                    } else {
                                        stmts.append("    ");
                                        stmts.append(bl);
                                        stmts.push('\n');
                                    }
                                    bp = if be < body.len { be + 1 } else { body.len };
                                }
                                if use_overlay {
                                    let hdr = sh_test_after_header_imports(src);
                                    syn.append(src[0..hdr]);
                                    if !has_std { syn.append("import std;\n"); }
                                    syn.append(imps[..]);
                                    if orig_has_main {
                                        var sp: i64 = hdr;
                                        while sp < src.len {
                                            var se = sh_find_byte(src, sp, '\n');
                                            if se < 0 { se = src.len; }
                                            let sl = src[sp..se];
                                            if sh_starts_with(sl, "fn main(") {
                                                syn.append("fn __k_doctest_host_main(");
                                                syn.append(sl[8..sl.len]);
                                            } else if sh_starts_with(sl, "fn ::main(") {
                                                syn.append("fn ::__k_doctest_host_main(");
                                                syn.append(sl[10..sl.len]);
                                            } else if sh_starts_with(sl, "async fn main(") {
                                                syn.append("async fn __k_doctest_host_main(");
                                                syn.append(sl[14..sl.len]);
                                            } else {
                                                syn.append(sl);
                                            }
                                            if se < src.len { syn.push('\n'); }
                                            sp = if se < src.len { se + 1 } else { src.len };
                                        }
                                    } else {
                                        syn.append(src[hdr..src.len]);
                                    }
                                    if syn.len > 0 && syn[syn.len - 1] != '\n' { syn.push('\n'); }
                                    syn.append("fn ::main() {\n");
                                    syn.append(stmts[..]);
                                    syn.append("}\n");
                                } else {
                                    if !has_std { syn.append("import std;\n"); }
                                    syn.append(imps[..]);
                                    syn.append("fn main() {\n");
                                    syn.append(stmts[..]);
                                    syn.append("}\n");
                                }
                            }
                            var dname: u8[>..] = "doctest_";
                            sh_append_i64(dname, doc_seq);
                            dname.append(".k");
                            doc_seq += 1;
                            var dpath: u8[>..] = [];
                            fs_join_path(tmp_dir, dname[..], dpath);
                            if write_file(dpath[..], syn[..]) {
                                if use_overlay {
                                    sel_buf.append(orig_file); sel_buf.push(0);
                                    sel_buf.append(dpath[..]); sel_buf.push(0);
                                } else {
                                    sel_buf.append(dpath[..]); sel_buf.push(0);
                                    sel_buf.push(0);
                                }
                                sel_buf.push('0'); sel_buf.push(0);
                                sel_buf.append(lbl[..]); sel_buf.push(0);
                                c_doc_mode.push(mode);
                                sel_cnt += 1;
                            }
                        }
                    }
                } else {
                    body.append(after);
                    body.push('\n');
                }
            }
        } else {
            in_fence = false;
        }
        if nl < 0 { break; }
        p = nl + 1;
    }
}

// Pure-K `k test` runner (`src/cli_test.h`).
fn sh_run_test(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    // First pass: check `--json` before `--` so invalid-argument errors render as JSON.
    var as_json = false;
    var p0: i64 = 0;
    while p0 < args_nul.len {
        let n0 = sh_find_byte(args_nul, p0, 0);
        if n0 < 0 { break; }
        let a = args_nul[p0..n0];
        p0 = n0 + 1;
        if sh_bytes_eq(a, "--") { break; }
        if sh_bytes_eq(a, "--json") { as_json = true; }
        if sh_bytes_eq(a, "--filter") || sh_bytes_eq(a, "--timeout") ||
           sh_bytes_eq(a, "--max-output") || sh_bytes_eq(a, "--stdlib") || sh_bytes_eq(a, "--cc") ||
           sh_bytes_eq(a, "--store") || sh_bytes_eq(a, "--seed") ||
           sh_bytes_eq(a, "--replay") || sh_bytes_eq(a, "--prop-iters") ||
           sh_bytes_eq(a, "-j") || sh_bytes_eq(a, "--jobs") {
            let n1 = sh_find_byte(args_nul, p0, 0);
            if n1 >= 0 { p0 = n1 + 1; } else { break; }
        }
    }

    var list_only = false;
    var use_build = false;
    var with_coverage = false;
    var fail_fast = false;
    var debug = false;
    var locked = false;
    var offline = false;
    var verbose = false;
    var require_tests = false;
    var affected_only = false;
    var update_snapshots = false;
    var doc_mode = false;
    var literal = false;
    var jobs_req:        i64     = 1;
    var timeout_seconds: i64     = 120;
    var capture_limit:   i64     = 1048576;
    var filter:          u8[>..] = [];
    var store_dir:       u8[>..] = [];
    var seed_str:        u8[>..] = [];
    var replay_str:      u8[>..] = [];
    var prop_iters_str:  u8[>..] = [];
    var stdlibdir:       u8[>..] = [];
    var ccrequest:       u8[>..] = [];
    var optflag:         u8[>..] = [];
    var inputs:          u8[>..] = [];

    var pos: i64 = 0;
    while pos < args_nul.len {
        let nul = sh_find_byte(args_nul, pos, 0);
        if nul < 0 { break; }
        let a = args_nul[pos..nul];
        pos = nul + 1;
        if literal {
            inputs.append(a); inputs.push(0);
        } else if sh_bytes_eq(a, "--") {
            literal = true;
        } else if sh_bytes_eq(a, "--list") {
            list_only = true;
        } else if sh_bytes_eq(a, "--build") {
            use_build = true;
        } else if sh_bytes_eq(a, "--coverage") {
            with_coverage = true;
            use_build = true;
        } else if sh_bytes_eq(a, "-j") || sh_bytes_eq(a, "--jobs") {
            var ok_j = false;
            var jval: i64 = 1;
            if pos < args_nul.len {
                let n2 = sh_find_byte(args_nul, pos, 0);
                if n2 >= 0 {
                    let jarg = args_nul[pos..n2];
                    pos = n2 + 1;
                    if sh_bytes_eq(jarg, "auto") {
                        ok_j = true;
                        jval = 0;
                    } else {
                        ok_j, jval = sh_test_parse_uint(jarg, 64);
                        if jval == 0 { ok_j = false; }
                    }
                }
            }
            if !ok_j {
                return sh_test_error(as_json, "invalid_arguments", "--jobs expects 'auto' or an integer from 1 to 64");
            }
            jobs_req = jval;
        } else if sh_bytes_eq(a, "--fail-fast") {
            fail_fast = true;
        } else if sh_bytes_eq(a, "--json") {
            // handled
        } else if sh_bytes_eq(a, "--debug") {
            debug = true;
        } else if a == "--locked" { locked = true;
        } else if sh_bytes_eq(a, "--offline") {
            offline = true;
        } else if sh_bytes_eq(a, "--require-tests") {
            require_tests = true;
        } else if sh_bytes_eq(a, "--affected") {
            affected_only = true;
        } else if sh_bytes_eq(a, "-u") || sh_bytes_eq(a, "--update") || sh_bytes_eq(a, "--update-snapshots") {
            update_snapshots = true;
        } else if sh_bytes_eq(a, "--doc") {
            doc_mode = true;
        } else if sh_bytes_eq(a, "--store") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { store_dir.clear(); store_dir.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--seed") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { seed_str.clear(); seed_str.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--replay") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { replay_str.clear(); replay_str.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--prop-iters") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { prop_iters_str.clear(); prop_iters_str.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--timeout") || sh_bytes_eq(a, "--max-output") {
            let is_to = sh_bytes_eq(a, "--timeout");
            let max_v: i64 = if is_to { 86400 } else { 67108864 };
            var ok_v = false;
            var val: i64 = 0;
            if pos < args_nul.len {
                let n2 = sh_find_byte(args_nul, pos, 0);
                if n2 >= 0 {
                    ok_v, val = sh_test_parse_uint(args_nul[pos..n2], max_v);
                    pos = n2 + 1;
                }
            }
            if !ok_v {
                var msg: u8[>..] = [];
                msg.append(a);
                msg.append(" expects an integer from 0 to ");
                sh_append_i64(msg, max_v);
                return sh_test_error(as_json, "invalid_arguments", msg[..]);
            }
            if is_to { timeout_seconds = val; } else { capture_limit = val; }
        } else if sh_bytes_eq(a, "-v") {
            verbose = true;
        } else if sh_bytes_eq(a, "-O0") || sh_bytes_eq(a, "-O1") || sh_bytes_eq(a, "-O2") || sh_bytes_eq(a, "-O3") {
            optflag.clear();
            optflag.append(a);
        } else if sh_bytes_eq(a, "--filter") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { filter.clear(); filter.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { stdlibdir.clear(); stdlibdir.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--cc") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { ccrequest.clear(); ccrequest.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if a.len > 0 && a[0] == '-' {
            var msg: u8[>..] = "unknown or incomplete option ";
            msg.append(a);
            msg.append(" (see k help test)");
            return sh_test_error(as_json, "invalid_arguments", msg[..]);
        } else {
            inputs.append(a); inputs.push(0);
        }
    }
    if inputs.len == 0 {
        var dir = str("");
        if kp_discover(".", dir) {
            var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = []; var err = str("");
            if !kp_read(dir, m, deps, members, err) { return sh_test_error(as_json, "project", err); }
            if m.tests.len > 0 {
                let root = kp_join(dir, m.tests); let e2e = kp_join(root, "e2e.k");
                if file_exists(e2e) { inputs.append(e2e); inputs.push(0); }
                inputs.append(root); inputs.push(0);
            }
        }
        if inputs.len == 0 { inputs.push('.'); inputs.push(0); }
    }

    // --locked also applies to empty, filtered and list-only test selections.
    var verified = str("");
    var files: u8[>..] = [];
    var ip:    i64     = 0;
    while ip < inputs.len {
        let nul = sh_find_byte(inputs[..], ip, 0);
        if nul < 0 { break; }
        var err: u8[>..] = [];
        if locked {
            let input = inputs[ip..nul];
            let parent = if is_dir(input) { input } else { fs_dir_of(input) };
            var project = str("");
            if !kp_discover(if parent.len > 0 { parent } else { "." }, project) {
                return sh_test_error(as_json, "project", "--locked requires k.kcl");
            }
            if !sh_nul_contains(verified, project) {
                var nodes: KpNode[>..<] = [];
                if !kp_resolve(project, KpMode { strict: true, offline: offline, test: true, .. }, nodes, err) {
                    return sh_test_error(as_json, "project", err);
                }
                verified.append(project); verified.push(0);
            }
        }
        if !fs_collect_k_files(inputs[ip..nul], !doc_mode, files, err) {
            return sh_test_error(as_json, "discovery_failed", err[..]);
        }
        ip = nul + 1;
    }

    var tmp_dir:  u8[>..] = [];
    var prof_dir: u8[>..] = [];
    defer { if tmp_dir.len > 0 { fs_remove_all(tmp_dir[..]); } }
    if doc_mode {
        if !fs_make_temp_dir("k-doctest-", tmp_dir) {
            return sh_test_error(as_json, "setup_failed", "cannot create temporary doc-test directory");
        }
    }

    // Discover tests per file: pack selected triples `file\0fn_name\0async('1'|'0')\0label\0`
    var sel_buf:      u8[>..] = [];
    var sel_cnt:      i64     = 0;
    var filtered_out: i64     = 0;
    var doc_ignored:  i64     = 0;
    var c_doc_mode:   u8[>..] = [];
    var doc_seq:      i64     = 0;
    var fp:           i64     = 0;
    while fp < files.len {
        let nul = sh_find_byte(files[..], fp, 0);
        if nul < 0 { break; }
        let fpath = files[fp..nul];
        fp = nul + 1;
        var src: u8[>..] = [];
        if !fs_read_source(fpath, src) {
            var msg: u8[>..] = "cannot read ";
            msg.append(fpath);
            return sh_test_error(as_json, "discovery_failed", msg[..]);
        }
        if doc_mode {
            sh_test_extract_doc_tests(fpath, src[..], tmp_dir[..], doc_seq, filter[..],
                                      sel_buf, sel_cnt, filtered_out, doc_ignored, c_doc_mode);
            continue;
        }
        var disc: u8[>..] = [];
        let cnt = sh_discover_tests_into(src[..], disc);
        var aff_lines: u8[>..] = [];
        var aff_all = true;
        if affected_only && cnt > 0 {
            var base_store: u8[>..] = [];
            if store_dir.len > 0 { base_store.append(store_dir[..]); }
            else { base_store.append(".k/store/v1"); }
            var fhex: u8[>..] = [];
            sh_sha256_hex(fpath, fhex);
            var fstore: u8[>..] = [];
            fs_join_path(base_store[..], fhex[0..16], fstore);
            var qcmd: u8[>..] = [];
            qcmd.append(exe); qcmd.push(0);
            qcmd.append("query"); qcmd.push(0);
            qcmd.append("store-diff"); qcmd.push(0);
            qcmd.append("--store"); qcmd.push(0);
            qcmd.append(fstore[..]); qcmd.push(0);
            if offline { qcmd.append("--offline"); qcmd.push(0); }
            if stdlibdir.len > 0 { qcmd.append("--stdlib"); qcmd.push(0); qcmd.append(stdlibdir[..]); qcmd.push(0); }
            qcmd.append(fpath); qcmd.push(0);
            qcmd.push(0);
            let qrc, qfl = fs_run_proc_capture(qcmd[..], 30000, 1048576, aff_lines);
            if (qfl & 1) != 0 && qrc == 0 && !sh_starts_with(aff_lines[..], "*ALL*\n") &&
               !sh_starts_with(aff_lines[..], "*ALL*\r\n") {
                aff_all = false;
            }
        }
        if cnt <= 0 {
            if filter.len > 0 && !sh_contains(fpath, filter[..]) {
                filtered_out += 1;
            } else {
                sel_buf.append(fpath); sel_buf.push(0);
                sel_buf.push(0);
                sel_buf.push('0'); sel_buf.push(0);
                sel_buf.append(fpath); sel_buf.push(0);
                c_doc_mode.push(0);
                sel_cnt += 1;
            }
        } else {
            var dp: i64 = 0;
            while dp < disc.len {
                let n1 = sh_find_byte(disc[..], dp, 0);
                if n1 < 0 { break; }
                let n2 = sh_find_byte(disc[..], n1 + 1, 0);
                if n2 < 0 { break; }
                let fnm = disc[dp..n1];
                let asy = disc[(n1 + 1)..n2];
                dp = n2 + 1;
                var lbl: u8[>..] = [];
                lbl.append(fpath);
                lbl.append("::");
                lbl.append(fnm);
                var is_aff = aff_all;
                if !aff_all {
                    var lp: i64 = 0;
                    while lp < aff_lines.len {
                        var le = sh_find_byte(aff_lines[..], lp, '\n');
                        if le < 0 { le = aff_lines.len; }
                        var line_end = le;
                        if line_end > lp && aff_lines[line_end - 1] == '\r' { line_end -= 1; }
                        if sh_bytes_eq(aff_lines[lp..line_end], fnm) { is_aff = true; break; }
                        lp = le + 1;
                    }
                }
                if !is_aff || (filter.len > 0 && !sh_contains(lbl[..], filter[..])) {
                    filtered_out += 1;
                } else {
                    sel_buf.append(fpath); sel_buf.push(0);
                    sel_buf.append(fnm); sel_buf.push(0);
                    sel_buf.append(asy); sel_buf.push(0);
                    sel_buf.append(lbl[..]); sel_buf.push(0);
                    c_doc_mode.push(0);
                    sel_cnt += 1;
                }
            }
        }
    }

    if require_tests && sel_cnt == 0 {
        return sh_test_error(as_json, "no_tests", "no tests selected");
    }

    if list_only {
        var packed: u8[>..] = [];
        sh_append_i64(packed, sel_cnt); packed.push(0);
        var sp: i64 = 0;
        for _ in 0..sel_cnt {
            let n1 = sh_find_byte(sel_buf[..], sp, 0);
            let n2 = sh_find_byte(sel_buf[..], n1 + 1, 0);
            let n3 = sh_find_byte(sel_buf[..], n2 + 1, 0);
            let n4 = sh_find_byte(sel_buf[..], n3 + 1, 0);
            packed.append(sel_buf[(n3 + 1)..n4]); packed.push(0);
            sp = n4 + 1;
        }
        var out: u8[>..] = [];
        sh_render_test_list(out, as_json, packed[..]);
        write_stdout(out[..]);
        flush_stdout();
        return 0;
    }

    if (use_build || update_snapshots) && sel_cnt > 0 {
        if tmp_dir.len == 0 && !fs_make_temp_dir("k-test-", tmp_dir) {
            return sh_test_error(as_json, "setup_failed", "cannot create a temporary test directory");
        }
        if with_coverage {
            fs_join_path(tmp_dir[..], "prof", prof_dir);
            if !make_dir(prof_dir[..]) {
                return sh_test_error(as_json, "setup_failed", "cannot create coverage profile directory");
            }
        }
    }

    var cov_profdata: u8[>..] = [];
    var cov_tool:     u8[>..] = [];
    if with_coverage && sel_cnt > 0 {
        if !sh_test_find_llvm_tool("llvm-profdata", cov_profdata) ||
           !sh_test_find_llvm_tool("llvm-cov", cov_tool) {
            return sh_test_error(as_json, "setup_failed", "coverage requires llvm-profdata and llvm-cov on PATH");
        }
    }

    if !as_json {
        var hdr: u8[>..] = "running ";
        sh_append_i64(hdr, sel_cnt);
        hdr.append(if sel_cnt == 1 { " test\n" } else { " tests\n" });
        write_stdout(hdr[..]);
        flush_stdout();
    }

    // Index all selected test cases into flat offset arrays for O(1) parallel dispatch
    var c_file_o:  i64[>..] = [];
    var c_file_l:  i64[>..] = [];
    var c_fn_o:    i64[>..] = [];
    var c_fn_l:    i64[>..] = [];
    var c_async_v: u8[>..]  = [];
    var c_lbl_o:   i64[>..] = [];
    var c_lbl_l:   i64[>..] = [];
    var sp2:       i64      = 0;
    for _ in 0..sel_cnt {
        let n1 = sh_find_byte(sel_buf[..], sp2, 0);
        let n2 = sh_find_byte(sel_buf[..], n1 + 1, 0);
        let n3 = sh_find_byte(sel_buf[..], n2 + 1, 0);
        let n4 = sh_find_byte(sel_buf[..], n3 + 1, 0);
        c_file_o.push(sp2); c_file_l.push(n1 - sp2);
        c_fn_o.push(n1 + 1); c_fn_l.push(n2 - (n1 + 1));
        c_async_v.push(if n3 > n2 + 1 && sel_buf[n2 + 1] == '1' { 1 } else { 0 });
        c_lbl_o.push(n3 + 1); c_lbl_l.push(n4 - (n3 + 1));
        sp2 = n4 + 1;
    }

    var common: u8[>..] = [];
    if optflag.len > 0 { common.append(optflag[..]); common.push(0); }
    if debug { common.append("--debug"); common.push(0); }
    if with_coverage { common.append("--coverage"); common.push(0); }
    common.append("--project-test\0");
    if locked { common.append("--locked\0"); }
    if offline { common.append("--offline"); common.push(0); }
    if stdlibdir.len > 0 {
        common.append("--stdlib"); common.push(0);
        common.append(stdlibdir[..]); common.push(0);
    }
    if ccrequest.len > 0 {
        common.append("--cc"); common.push(0);
        common.append(ccrequest[..]); common.push(0);
    }
    common.append("--color"); common.push(0);
    common.append("never"); common.push(0);

    var base_env: u8[>..] = [];
    if seed_str.len > 0 {
        base_env.append("K_TEST_SEED="); base_env.append(seed_str[..]); base_env.push(0);
    }
    if replay_str.len > 0 {
        base_env.append("K_TEST_REPLAY="); base_env.append(replay_str[..]); base_env.push(0);
    }
    if prop_iters_str.len > 0 {
        base_env.append("K_TEST_PROP_ITERS="); base_env.append(prop_iters_str[..]); base_env.push(0);
    }

    // Per-case result slots (stored by discovery index for deterministic output ordering)
    var r_done:         u8[>..]  = [];
    var r_ok:           u8[>..]  = [];
    var r_to:           u8[>..]  = [];
    var r_tr:           u8[>..]  = [];
    var r_ms:           i64[>..] = [];
    var r_oo:           i64[>..] = [];
    var r_ol:           i64[>..] = [];
    var r_obuf:         u8[>..]  = [];
    var built_bins_nul: u8[>..]  = [];
    for _ in 0..sel_cnt {
        r_done.push(0); r_ok.push(0); r_to.push(0); r_tr.push(0);
        r_ms.push(0); r_oo.push(0); r_ol.push(0);
    }

    // Active worker slots (parallel pool bounded by `eff_jobs`)
    var cores = hardware_threads();
    if cores < 1 { cores = 1; }
    let eff_jobs = if sel_cnt > 0 { test_effective_jobs(jobs_req, cores, sel_cnt) } else { 1 };
    var sl_case:     i64[64]  = [-1; 64];
    var sl_phase:    i64[64]  = [0; 64]; // 1 = build (if use_build), 2 = run
    var sl_pid:      i64[64]  = [-1; 64];
    var sl_t0:       i64[64]  = [0; 64];
    var sl_out_open: u8[64]   = [0; 64];
    var sl_err_open: u8[64]   = [0; 64];
    var sl_trunc:    u8[64]   = [0; 64];
    var sl_timed:    u8[64]   = [0; 64];
    var sl_bytes:    i64[64]  = [0; 64];
    var ch_case:     i64[>..] = [];
    var ch_phase:    u8[>..]  = [];
    var ch_off:      i64[>..] = [];
    var ch_len:      i64[>..] = [];
    var ch_buf:      u8[>..]  = [];
    var tmp_chunk:   u8[>..]  = [];

    var passed:   i64 = 0;
    var failed:   i64 = 0;
    var skipped:  i64 = doc_ignored;
    var next_idx: i64 = 0;
    var active:   i64 = 0;
    var print_at: i64 = 0;
    let suite_t0 = clock_ns();
    let to_ms_limit = if timeout_seconds > 0 { timeout_seconds * 1000 } else { 0 };

    while next_idx < sel_cnt || active > 0 {
        // 1. Fill idle worker slots unless fail_fast tripped
        while active < eff_jobs && next_idx < sel_cnt && !(fail_fast && failed > 0) {
            var sidx: i64 = -1;
            for k in 0..eff_jobs {
                if sl_case[k] < 0 { sidx = k; break; }
            }
            if sidx < 0 { break; }
            let ci = next_idx;
            next_idx += 1;

            let t_file = sel_buf[c_file_o[ci]..(c_file_o[ci] + c_file_l[ci])];
            let t_fn = sel_buf[c_fn_o[ci]..(c_fn_o[ci] + c_fn_l[ci])];
            var src_arg: u8[>..] = [];
            if t_file.len > 0 && t_file[0] == '-' { src_arg.append("./"); }
            src_arg.append(t_file);

            var cenv: u8[>..] = [];
            cenv.append(base_env[..]);
            if doc_mode && t_fn.len > 0 {
                cenv.append("K_TEST_DOC_OVERLAY="); cenv.append(t_fn); cenv.push(0);
            } else {
                cenv.append("K_TEST_CASE_FN="); cenv.append(t_fn); cenv.push(0);
                cenv.append("K_TEST_CASE_ASYNC="); cenv.push(if c_async_v[ci] != 0 { '1' } else { '0' }); cenv.push(0);
            }
            if update_snapshots {
                var sname: u8[>..] = "snap_";
                sh_append_i64(sname, ci);
                sname.append(".dat");
                var spath: u8[>..] = [];
                fs_join_path(tmp_dir[..], sname[..], spath);
                cenv.append("K_TEST_SNAPSHOT_OUT="); cenv.append(spath[..]); cenv.push(0);
            }

            let dmode = c_doc_mode[ci];
            let case_build = use_build && dmode == 0;
            var cmd: u8[>..] = [];
            cmd.append(exe); cmd.push(0);
            if dmode == 1 || dmode == 2 {
                cmd.append("check"); cmd.push(0);
            } else if case_build {
                var bin:   u8[>..] = [];
                var cname: u8[>..] = "case_";
                sh_append_i64(cname, ci);
                if fs_is_win() { cname.append(".exe"); }
                fs_join_path(tmp_dir[..], cname[..], bin);
                cmd.append("build"); cmd.push(0);
                cmd.append("-o"); cmd.push(0);
                cmd.append(bin[..]); cmd.push(0);
            } else {
                cmd.append("run"); cmd.push(0);
            }
            if dmode == 1 || dmode == 2 {
                if offline { cmd.append("--offline"); cmd.push(0); }
                if stdlibdir.len > 0 {
                    cmd.append("--stdlib"); cmd.push(0);
                    cmd.append(stdlibdir[..]); cmd.push(0);
                }
                cmd.append("--color"); cmd.push(0);
                cmd.append("never"); cmd.push(0);
            } else {
                cmd.append(common[..]);
            }
            cmd.append(src_arg[..]); cmd.push(0);
            cmd.push(0);

            let pid = proc_spawn_ex(cmd[..fs_child_argv_len(cmd[..])], "", cenv[..], true, "", true, true);
            if pid < 0 {
                r_done[ci] = 1;
                r_ok[ci] = 0;
                r_ms[ci] = 0;
                failed += 1;
            } else {
                sl_case[sidx] = ci;
                sl_phase[sidx] = if case_build { 1 } else { 2 };
                sl_pid[sidx] = pid;
                sl_t0[sidx] = clock_ns();
                sl_out_open[sidx] = 1;
                sl_err_open[sidx] = 1;
                sl_trunc[sidx] = 0;
                sl_timed[sidx] = 0;
                sl_bytes[sidx] = 0;
                active += 1;
            }
        }

        // 2. Poll active slots
        if active > 0 {
            let poll_wait: i32 = if active == 1 { 20 } else { 5 };
            for k in 0..eff_jobs {
                if sl_case[k] < 0 { continue; }
                let ci = sl_case[k];
                let pid = sl_pid[k];
                var finished = false;
                if to_ms_limit > 0 {
                    let el = (clock_ns() - sl_t0[k]) / 1000000;
                    if el >= to_ms_limit {
                        let _ = proc_kill(pid, 9);
                        sl_timed[k] = 1;
                        finished = true;
                    }
                }
                if !finished {
                    let mask = proc_poll(pid, poll_wait);
                    if mask < 0 {
                        finished = true;
                    } else {
                        var tr_b = sl_trunc[k] != 0;
                        var cur_b = sl_bytes[k];
                        tmp_chunk.clear();
                        if sl_out_open[k] != 0 && ((mask & 1) != 0 || (mask & 4) != 0) {
                            if !sh_test_drain_pipe(pid, false, capture_limit, cur_b, tmp_chunk, tr_b) { sl_out_open[k] = 0; }
                        }
                        if sl_err_open[k] != 0 && ((mask & 2) != 0 || (mask & 4) != 0) {
                            if !sh_test_drain_pipe(pid, true, capture_limit, cur_b, tmp_chunk, tr_b) { sl_err_open[k] = 0; }
                        }
                        sl_bytes[k] = cur_b;
                        if tmp_chunk.len > 0 {
                            ch_case.push(ci);
                            ch_phase.push(sl_phase[k] as u8);
                            ch_off.push(ch_buf.len);
                            ch_len.push(tmp_chunk.len);
                            ch_buf.append(tmp_chunk[..]);
                        }
                        if tr_b { sl_trunc[k] = 1; }
                        if (mask & 4) != 0 && sl_out_open[k] == 0 && sl_err_open[k] == 0 {
                            finished = true;
                        }
                    }
                }
                if finished {
                    let code = proc_wait(pid) as i64;
                    proc_close(pid);
                    let timed_out = sl_timed[k] != 0;
                    if sl_phase[k] == 1 && !timed_out && code == 0 {
                        // Phase 1 (build) succeeded -> launch phase 2 (run built binary)
                        var bin:   u8[>..] = [];
                        var cname: u8[>..] = "case_";
                        sh_append_i64(cname, ci);
                        if fs_is_win() { cname.append(".exe"); }
                        fs_join_path(tmp_dir[..], cname[..], bin);
                        if with_coverage {
                            built_bins_nul.append(bin[..]);
                            built_bins_nul.push(0);
                        }
                        sl_trunc[k] = 0;
                        sl_bytes[k] = 0;
                        var renv: u8[>..] = [];
                        renv.append(base_env[..]);
                        renv.append("K_TEST_CASE_FN=\0K_TEST_CASE_ASYNC=\0");
                        if update_snapshots {
                            var sname: u8[>..] = "snap_";
                            sh_append_i64(sname, ci);
                            sname.append(".dat");
                            var spath: u8[>..] = [];
                            fs_join_path(tmp_dir[..], sname[..], spath);
                            renv.append("K_TEST_SNAPSHOT_OUT="); renv.append(spath[..]); renv.push(0);
                        }
                        if with_coverage {
                            var pfile: u8[>..] = [];
                            var pname: u8[>..] = "case_";
                            sh_append_i64(pname, ci);
                            pname.append("-%p-%m.profraw");
                            fs_join_path(prof_dir[..], pname[..], pfile);
                            renv.append("LLVM_PROFILE_FILE=");
                            renv.append(pfile[..]);
                            renv.push(0);
                        }
                        var rcmd: u8[>..] = [];
                        rcmd.append(bin[..]); rcmd.push(0);
                        rcmd.push(0);
                        let rpid = proc_spawn_ex(rcmd[..fs_child_argv_len(rcmd[..])], "", renv[..], true, "", true, true);
                        if rpid >= 0 {
                            sl_phase[k] = 2;
                            sl_pid[k] = rpid;
                            sl_out_open[k] = 1;
                            sl_err_open[k] = 1;
                            continue;
                        }
                        // Spawn failed
                        r_done[ci] = 1;
                        r_ok[ci] = 0;
                        r_ms[ci] = (clock_ns() - sl_t0[k]) / 1000000;
                        failed += 1;
                    } else {
                        let ok = if c_doc_mode[ci] == 2 { !timed_out && code != 0 } else { !timed_out && code == 0 };
                        r_done[ci] = 1;
                        r_ok[ci] = if ok { 1 } else { 0 };
                        r_to[ci] = if timed_out { 1 } else { 0 };
                        r_tr[ci] = sl_trunc[k];
                        r_ms[ci] = (clock_ns() - sl_t0[k]) / 1000000;
                        r_oo[ci] = r_obuf.len;
                        let final_ph = sl_phase[k] as u8;
                        for chi in 0..ch_case.len {
                            if ch_case[chi] == ci && ch_phase[chi] == final_ph {
                                r_obuf.append(ch_buf[ch_off[chi]..(ch_off[chi] + ch_len[chi])]);
                            }
                        }
                        r_ol[ci] = r_obuf.len - r_oo[ci];
                        if ok { passed += 1; } else { failed += 1; }
                    }
                    sl_case[k] = -1;
                    sl_pid[k] = -1;
                    active -= 1;
                }
            }
        }

        // 3. Flush completed results in strict discovery order when in text mode
        while !as_json && print_at < sel_cnt && r_done[print_at] != 0 {
            let t_label = sel_buf[c_lbl_o[print_at]..(c_lbl_o[print_at] + c_lbl_l[print_at])];
            let ok = r_ok[print_at] != 0;
            let timed_out = r_to[print_at] != 0;
            let truncated = r_tr[print_at] != 0;
            var line: u8[>..] = "test ";
            line.append(t_label);
            line.append(" ... ");
            line.append(if ok { "ok" } else if timed_out { "TIMEOUT" } else { "FAILED" });
            line.append(" (");
            sh_append_i64(line, r_ms[print_at]);
            line.append(" ms)\n");
            write_stdout(line[..]);
            let ob = r_obuf[r_oo[print_at]..(r_oo[print_at] + r_ol[print_at])];
            if !ok || verbose {
                if ob.len > 0 {
                    write_stdout(ob);
                    if ob[ob.len - 1] != '\n' { write_stdout("\n"); }
                }
                if truncated { write_stdout("[test output truncated]\n"); }
            }
            flush_stdout();
            print_at += 1;
        }

        if fail_fast && failed > 0 && active == 0 {
            skipped = doc_ignored + (sel_cnt - next_idx);
            break;
        }
    }

    var res_cnt:  i64     = 0;
    var res_pack: u8[>..] = [];
    for idx in 0..sel_cnt {
        if r_done[idx] == 0 { continue; }
        let t_label = sel_buf[c_lbl_o[idx]..(c_lbl_o[idx] + c_lbl_l[idx])];
        let ok = r_ok[idx] != 0;
        let timed_out = r_to[idx] != 0;
        let truncated = r_tr[idx] != 0;
        let ob = r_obuf[r_oo[idx]..(r_oo[idx] + r_ol[idx])];
        res_pack.append(t_label); res_pack.push(0);
        sh_append_i64(res_pack, if ok { 1 } else if timed_out { 2 } else { 0 }); res_pack.push(0);
        sh_append_i64(res_pack, r_ms[idx]); res_pack.push(0);
        res_pack.push(if truncated { '1' } else { '0' }); res_pack.push(0);
        sh_append_i64(res_pack, ob.len); res_pack.push(0);
        res_pack.append(ob);
        res_cnt += 1;
    }

    // Optional project coverage aggregation (`k test --coverage`)
    var cov_ok = false;
    var cov_covered: i64 = 0;
    var cov_total:   i64 = 0;
    if with_coverage && built_bins_nul.len > 0 {
        var prof_list: u8[>..] = [];
        let _ = list_dir(prof_dir[..], prof_list);
        var mcmd: u8[>..] = [];
        mcmd.append(cov_profdata[..]); mcmd.push(0);
        mcmd.append("merge"); mcmd.push(0);
        mcmd.append("-sparse"); mcmd.push(0);
        var pcount: i64 = 0;
        var lp:     i64 = 0;
        while lp < prof_list.len {
            var le = lp;
            while le < prof_list.len && prof_list[le] != '\n' && prof_list[le] != '\r' { le += 1; }
            let ent = prof_list[lp..le];
            if sh_ends_with(ent, ".profraw") {
                var fullp: u8[>..] = [];
                fs_join_path(prof_dir[..], ent, fullp);
                mcmd.append(fullp[..]); mcmd.push(0);
                pcount += 1;
            }
            lp = le;
            while lp < prof_list.len && (prof_list[lp] == '\n' || prof_list[lp] == '\r') { lp += 1; }
        }
        if pcount > 0 {
            var merged: u8[>..] = [];
            fs_join_path(tmp_dir[..], "merged.profdata", merged);
            mcmd.append("-o"); mcmd.push(0);
            mcmd.append(merged[..]); mcmd.push(0);
            mcmd.push(0);
            var msink: u8[>..] = [];
            let mrc, mfl = fs_run_proc_capture(mcmd[..], 30000, 65536, msink);
            if (mfl & 1) != 0 && mrc == 0 {
                var ecmd: u8[>..] = [];
                ecmd.append(cov_tool[..]); ecmd.push(0);
                ecmd.append("export"); ecmd.push(0);
                ecmd.append("--summary-only"); ecmd.push(0);
                var ipf: u8[>..] = "-instr-profile=";
                ipf.append(merged[..]);
                ecmd.append(ipf[..]); ecmd.push(0);
                var bp: i64 = 0;
                var bfirst = true;
                while bp < built_bins_nul.len {
                    let bn = sh_find_byte(built_bins_nul[..], bp, 0);
                    if bn < 0 { break; }
                    if !bfirst { ecmd.append("-object"); ecmd.push(0); }
                    ecmd.append(built_bins_nul[bp..bn]); ecmd.push(0);
                    bfirst = false;
                    bp = bn + 1;
                }
                ecmd.push(0);
                var cov_json: u8[>..] = [];
                let crc, cfl = fs_run_proc_capture(ecmd[..], 30000, 4194304, cov_json);
                if (cfl & 1) != 0 && crc == 0 && cov_json.len > 0 {
                    var jdoc: json::Node[>..] = [];
                    var jdec: u8[>..]         = [];
                    let jroot, jerr = json::parse(cov_json[..], jdoc, jdec);
                    if jroot != null && jerr.len == 0 {
                        let data_arr = json::member(jroot, "data");
                        if data_arr != null && data_arr.first != null {
                            let totals = json::member(data_arr.first, "totals");
                            let lines = json::member(totals, "lines");
                            let lc, ok_c = json::as_i64(json::member(lines, "covered"));
                            let lt, ok_t = json::as_i64(json::member(lines, "count"));
                            if ok_c && ok_t {
                                cov_covered = lc;
                                cov_total = lt;
                                cov_ok = true;
                            }
                        }
                    }
                }
            }
        }
    }

    if affected_only && failed == 0 && !list_only {
        var base_store: u8[>..] = [];
        if store_dir.len > 0 { base_store.append(store_dir[..]); }
        else { base_store.append(".k/store/v1"); }
        var sfp: i64 = 0;
        while sfp < files.len {
            let nul = sh_find_byte(files[..], sfp, 0);
            if nul < 0 { break; }
            let fpath = files[sfp..nul];
            sfp = nul + 1;
            var fhex: u8[>..] = [];
            sh_sha256_hex(fpath, fhex);
            var fstore: u8[>..] = [];
            fs_join_path(base_store[..], fhex[0..16], fstore);
            var scmd: u8[>..] = [];
            scmd.append(exe); scmd.push(0);
            scmd.append("query"); scmd.push(0);
            scmd.append("store-sync"); scmd.push(0);
            scmd.append("--store"); scmd.push(0);
            scmd.append(fstore[..]); scmd.push(0);
            if offline { scmd.append("--offline"); scmd.push(0); }
            if stdlibdir.len > 0 { scmd.append("--stdlib"); scmd.push(0); scmd.append(stdlibdir[..]); scmd.push(0); }
            scmd.append(fpath); scmd.push(0);
            scmd.push(0);
            var sink: u8[>..] = [];
            let _, _ = fs_run_proc_capture(scmd[..], 30000, 65536, sink);
        }
    }

    var snapshots_updated: i64 = 0;
    if update_snapshots && tmp_dir.len > 0 {
        for ci in 0..sel_cnt {
            if r_done[ci] == 0 { continue; }
            var sname: u8[>..] = "snap_";
            sh_append_i64(sname, ci);
            sname.append(".dat");
            var spath: u8[>..] = [];
            fs_join_path(tmp_dir[..], sname[..], spath);
            let t_file = sel_buf[c_file_o[ci]..(c_file_o[ci] + c_file_l[ci])];
            let t_fn = sel_buf[c_fn_o[ci]..(c_fn_o[ci] + c_fn_l[ci])];
            snapshots_updated += sh_test_apply_snapshot_file(spath[..], t_file, if doc_mode { "" } else { t_fn });
        }
    }

    let total_ms = (clock_ns() - suite_t0) / 1000000;
    var packed: u8[>..] = [];
    sh_append_i64(packed, passed); packed.push(0);
    sh_append_i64(packed, failed); packed.push(0);
    sh_append_i64(packed, skipped); packed.push(0);
    sh_append_i64(packed, filtered_out); packed.push(0);
    sh_append_i64(packed, total_ms); packed.push(0);
    sh_append_i64(packed, res_cnt); packed.push(0);
    packed.append(res_pack[..]);

    var rep: u8[>..] = [];
    sh_render_test_report(rep, as_json, packed[..]);
    if cov_ok {
        let pct_x100: i64 = if cov_total > 0 { (cov_covered * 10000) / cov_total } else { 10000 };
        let pct_whole = pct_x100 / 100;
        let pct_frac = pct_x100 % 100;
        if as_json {
            // Splice `"coverage":{...}` cleanly before the final `}\n`
            if rep.len >= 2 && rep[rep.len - 2] == '}' && rep[rep.len - 1] == '\n' {
                rep.pop(); rep.pop();
                rep.append(",\"coverage\":{\"covered\":");
                sh_append_i64(rep, cov_covered);
                rep.append(",\"total\":");
                sh_append_i64(rep, cov_total);
                rep.append(",\"percent\":");
                sh_append_i64(rep, pct_whole);
                rep.push('.');
                if pct_frac < 10 { rep.push('0'); }
                sh_append_i64(rep, pct_frac);
                rep.append("}}\n");
            }
        } else {
            rep.append("coverage: ");
            sh_append_i64(rep, cov_covered);
            rep.push('/');
            sh_append_i64(rep, cov_total);
            rep.append(" lines (");
            sh_append_i64(rep, pct_whole);
            rep.push('.');
            if pct_frac < 10 { rep.push('0'); }
            sh_append_i64(rep, pct_frac);
            rep.append("%)\n");
        }
    }
    if snapshots_updated > 0 {
        if as_json {
            if rep.len >= 2 && rep[rep.len - 2] == '}' && rep[rep.len - 1] == '\n' {
                rep.pop(); rep.pop();
                rep.append(",\"snapshots_updated\":");
                sh_append_i64(rep, snapshots_updated);
                rep.append("}\n");
            }
        } else {
            rep.append("updated ");
            sh_append_i64(rep, snapshots_updated);
            rep.append(if snapshots_updated == 1 { " snapshot\n" } else { " snapshots\n" });
        }
    }
    write_stdout(rep[..]);
    flush_stdout();
    if failed == 0 { 0 } else { 1 }
}
