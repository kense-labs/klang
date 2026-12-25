// Self-hosted `k test` overlay synthesizer and report/list renderer, migrated
// from src/cli_test.h.

import .fsutil;
import .sha256;
import .project_graph;
import .project_manifest;
import std;
import os;
import .compiler.parser;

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
                if sh_extract_line_tag(packed[oa..ob], "K_PROP_SEED=", prop_seed) {
                    sh_json_member_str(out, true, "seed", prop_seed[..]);
                }
                if sh_extract_line_tag(packed[oa..ob], "K_PROP_REPLAY=", prop_replay) {
                    sh_json_member_str(out, true, "replay", prop_replay[..]);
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
    var fn_nm: u8[>..] = [];
    if !env("K_TEST_CASE_FN", fn_nm) || fn_nm.len == 0 { return false; }
    var src: u8[>..] = [];
    if !fs_read_source(filename, src) { return false; }
    var async_env: u8[>..] = [];
    let is_async = env("K_TEST_CASE_ASYNC", async_env) && sh_bytes_eq(async_env[..], "1");
    sh_build_test_overlay(out, src[..], fn_nm[..], is_async);
    true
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
           sh_bytes_eq(a, "--replay") || sh_bytes_eq(a, "--prop-iters") {
            let n1 = sh_find_byte(args_nul, p0, 0);
            if n1 >= 0 { p0 = n1 + 1; } else { break; }
        }
    }

    var list_only = false;
    var use_build = false;
    var fail_fast = false;
    var debug = false;
    var locked = false;
    var offline = false;
    var verbose = false;
    var require_tests = false;
    var affected_only = false;
    var literal = false;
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
        if !fs_collect_k_files(inputs[ip..nul], true, files, err) {
            return sh_test_error(as_json, "discovery_failed", err[..]);
        }
        ip = nul + 1;
    }

    // Discover tests per file: pack selected triples `file\0fn_name\0async('1'|'0')\0label\0`
    var sel_buf:      u8[>..] = [];
    var sel_cnt:      i64     = 0;
    var filtered_out: i64     = 0;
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

    var tmp_dir: u8[>..] = [];
    if use_build && sel_cnt > 0 {
        if !fs_make_temp_dir("k-test-", tmp_dir) {
            return sh_test_error(as_json, "setup_failed", "cannot create a temporary test directory");
        }
    }
    defer { if tmp_dir.len > 0 { fs_remove_all(tmp_dir[..]); } }

    if !as_json {
        var hdr: u8[>..] = "running ";
        sh_append_i64(hdr, sel_cnt);
        hdr.append(if sel_cnt == 1 { " test\n" } else { " tests\n" });
        write_stdout(hdr[..]);
        flush_stdout();
    }

    var saved_fn: u8[>..] = [];
    let had_fn = env("K_TEST_CASE_FN", saved_fn);
    var saved_async: u8[>..] = [];
    let had_async = env("K_TEST_CASE_ASYNC", saved_async);
    var saved_seed: u8[>..] = [];
    let had_seed = env("K_TEST_SEED", saved_seed);
    if seed_str.len > 0 { let _ = setenv("K_TEST_SEED", seed_str[..]); }
    var saved_replay: u8[>..] = [];
    let had_replay = env("K_TEST_REPLAY", saved_replay);
    if replay_str.len > 0 { let _ = setenv("K_TEST_REPLAY", replay_str[..]); }
    var saved_piters: u8[>..] = [];
    let had_piters = env("K_TEST_PROP_ITERS", saved_piters);
    if prop_iters_str.len > 0 { let _ = setenv("K_TEST_PROP_ITERS", prop_iters_str[..]); }

    var passed:   i64     = 0;
    var failed:   i64     = 0;
    var skipped:  i64     = 0;
    var res_cnt:  i64     = 0;
    var res_pack: u8[>..] = [];
    let suite_t0 = clock_ns();

    var sp2: i64 = 0;
    for idx in 0..sel_cnt {
        let n1 = sh_find_byte(sel_buf[..], sp2, 0);
        let n2 = sh_find_byte(sel_buf[..], n1 + 1, 0);
        let n3 = sh_find_byte(sel_buf[..], n2 + 1, 0);
        let n4 = sh_find_byte(sel_buf[..], n3 + 1, 0);
        let t_file = sel_buf[sp2..n1];
        let t_fn = sel_buf[(n1 + 1)..n2];
        let t_async = sel_buf[(n2 + 1)..n3];
        let t_label = sel_buf[(n3 + 1)..n4];
        sp2 = n4 + 1;

        var src_arg: u8[>..] = [];
        if t_file.len > 0 && t_file[0] == '-' { src_arg.append("./"); }
        src_arg.append(t_file);

        let _ = setenv("K_TEST_CASE_FN", t_fn);
        let _ = setenv("K_TEST_CASE_ASYNC", if t_async.len > 0 && t_async[0] == '1' { "1" } else { "0" });

        var common: u8[>..] = [];
        if optflag.len > 0 { common.append(optflag[..]); common.push(0); }
        if debug { common.append("--debug"); common.push(0); }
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

        let t0 = clock_ns();
        var out_buf: u8[>..] = [];
        var r_code:  i64     = -1;
        var r_flags: i64     = 0;

        if use_build {
            var bin:   u8[>..] = [];
            var cname: u8[>..] = "case_";
            sh_append_i64(cname, idx);
            if fs_is_win() { cname.append(".exe"); }
            fs_join_path(tmp_dir[..], cname[..], bin);

            var bcmd: u8[>..] = [];
            bcmd.append(exe); bcmd.push(0);
            bcmd.append("build"); bcmd.push(0);
            bcmd.append("-o"); bcmd.push(0);
            bcmd.append(bin[..]); bcmd.push(0);
            bcmd.append(common[..]);
            bcmd.append(src_arg[..]); bcmd.push(0);
            bcmd.push(0);
            let b_to = if timeout_seconds > 0 { timeout_seconds * 1000 } else { 0 };
            r_code, r_flags = fs_run_proc_capture(bcmd[..], b_to, capture_limit, out_buf);
            if (r_flags & 1) != 0 && r_code == 0 {
                let _ = setenv("K_TEST_CASE_FN", "");
                let _ = setenv("K_TEST_CASE_ASYNC", "");
                let el_ms = (clock_ns() - t0) / 1000000;
                let rem = timeout_seconds * 1000 - el_ms;
                out_buf.clear();
                if timeout_seconds > 0 && rem <= 0 {
                    r_code = -1;
                    r_flags = 3; // started + timed_out
                } else {
                    var rcmd: u8[>..] = [];
                    rcmd.append(bin[..]); rcmd.push(0);
                    rcmd.push(0);
                    r_code, r_flags = fs_run_proc_capture(rcmd[..], if timeout_seconds > 0 { rem } else { 0 }, capture_limit, out_buf);
                }
            }
        } else {
            var rcmd: u8[>..] = [];
            rcmd.append(exe); rcmd.push(0);
            rcmd.append("run"); rcmd.push(0);
            rcmd.append(common[..]);
            rcmd.append(src_arg[..]); rcmd.push(0);
            rcmd.push(0);
            let r_to = if timeout_seconds > 0 { timeout_seconds * 1000 } else { 0 };
            r_code, r_flags = fs_run_proc_capture(rcmd[..], r_to, capture_limit, out_buf);
        }

        let ms = (clock_ns() - t0) / 1000000;
        let started = (r_flags & 1) != 0;
        let timed_out = (r_flags & 2) != 0;
        let truncated = (r_flags & 4) != 0;
        let ok = started && r_code == 0;
        if ok { passed += 1; } else { failed += 1; }

        if !as_json {
            var line: u8[>..] = "test ";
            line.append(t_label);
            line.append(" ... ");
            line.append(if ok { "ok" } else if timed_out { "TIMEOUT" } else { "FAILED" });
            line.append(" (");
            sh_append_i64(line, ms);
            line.append(" ms)\n");
            write_stdout(line[..]);
            if !ok || verbose {
                if out_buf.len > 0 {
                    write_stdout(out_buf[..]);
                    if out_buf[out_buf.len - 1] != '\n' { write_stdout("\n"); }
                }
                if truncated { write_stdout("[test output truncated]\n"); }
            }
            flush_stdout();
        }

        res_pack.append(t_label); res_pack.push(0);
        sh_append_i64(res_pack, if ok { 1 } else if timed_out { 2 } else { 0 }); res_pack.push(0);
        sh_append_i64(res_pack, ms); res_pack.push(0);
        res_pack.push(if truncated { '1' } else { '0' }); res_pack.push(0);
        sh_append_i64(res_pack, out_buf.len); res_pack.push(0);
        res_pack.append(out_buf[..]);
        res_cnt += 1;

        if !ok && fail_fast {
            skipped = sel_cnt - idx - 1;
            break;
        }
    }

    if had_fn { let _ = setenv("K_TEST_CASE_FN", saved_fn[..]); } else { let _ = unsetenv("K_TEST_CASE_FN"); }
    if had_async { let _ = setenv("K_TEST_CASE_ASYNC", saved_async[..]); } else { let _ = unsetenv("K_TEST_CASE_ASYNC"); }
    if had_seed { let _ = setenv("K_TEST_SEED", saved_seed[..]); } else if seed_str.len > 0 { let _ = unsetenv("K_TEST_SEED"); }
    if had_replay { let _ = setenv("K_TEST_REPLAY", saved_replay[..]); } else if replay_str.len > 0 { let _ = unsetenv("K_TEST_REPLAY"); }
    if had_piters { let _ = setenv("K_TEST_PROP_ITERS", saved_piters[..]); } else if prop_iters_str.len > 0 { let _ = unsetenv("K_TEST_PROP_ITERS"); }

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
    write_stdout(rep[..]);
    flush_stdout();
    if failed == 0 { 0 } else { 1 }
}
