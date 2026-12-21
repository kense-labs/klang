// Pure-K DAP host utilities: lldb-dap discovery, K debug build helper,
// breakpoint path resolution, Content-Length client output, and pure-C11
// pipe/thread bridge (`src/k_host.c`), replacing `src/dap.h`.

import std;
import os;
import .strutil;
import .fsutil;
import .dap_helpers;
import .dap_io;

var g_dap_opt_exe:     u8[>..] = [];
var g_dap_opt_lldb:    u8[>..] = [];
var g_dap_opt_stdlib:  u8[>..] = [];
var g_dap_opt_cc:      u8[>..] = [];
var g_dap_tmp_dir:     u8[>..] = [];
var g_dap_backend_seq: i64     = 1;

fn sh_dap_cleanup_tmp() {
    if g_dap_tmp_dir.len > 0 {
        fs_remove_all(g_dap_tmp_dir[..]);
        g_dap_tmp_dir.clear();
    }
}

// Windows children inheriting the DAP input pipe can block behind the
// client reader. Only probes and builds use this noninteractive path.
fn dap_capture_tool(argv: const u8[:], timeout: i64, limit: i64, out: u8[>..]&) -> i64, i64 {
    fs_run_proc_capture_ex(argv, false, timeout, limit, out, false, fs_is_win())
}

fn sh_dap_can_run_lldb_dap(p: const u8[:]) -> bool {
    if p.len == 0 || !file_exists(p) { return false; }
    var argv: u8[>..] = [];
    argv.append(p); argv.push(0);
    argv.append("--help\0\0");
    var out: u8[>..] = [];
    let code, flags = dap_capture_tool(argv[..], 10000, 8192, out);
    (flags & 1) != 0 && code == 0
}

fn sh_dap_find_lldb_dap(override_path: const u8[:], out: u8[>..]&) -> bool {
    if klang_sh_host_fault_inject("dap.no_lldb_dap") != 0 { return false; }
    var tried:     u8[>..]  = [];
    var tried_off: i64[>..] = [];
    var tried_len: i64[>..] = [];

    fn try_exact(p: const u8[:], tried: u8[>..]&, toff: i64[>..]&, tlen: i64[>..]&, out: u8[>..]&) -> bool {
        if p.len == 0 { return false; }
        for i in 0..toff.len {
            if tlen[i] == p.len && sh_bytes_eq(tried[toff[i]..(toff[i] + tlen[i])], p) {
                return false;
            }
        }
        toff.push(tried.len);
        tlen.push(p.len);
        tried.append(p);
        if sh_dap_can_run_lldb_dap(p) {
            out.append(p);
            return true;
        }
        false
    }

    fn try_name_or_path(p: const u8[:], tried: u8[>..]&, toff: i64[>..]&, tlen: i64[>..]&, out: u8[>..]&) -> bool {
        if p.len == 0 { return false; }
        if file_exists(p) { return try_exact(p, tried, toff, tlen, out); }
        var resolved: u8[>..] = [];
        if fs_find_on_path(p, resolved) {
            // PATH lookup joins with '/'. Report and launch the native Windows path.
            if fs_is_win() {
                for i in resolved.len {
                    if resolved[i] == '/' { resolved[i] = '\\'; }
                }
            }
            return try_exact(resolved[..], tried, toff, tlen, out);
        }
        false
    }

    if try_name_or_path(override_path, tried, tried_off, tried_len, out) { return true; }
    var env_p: u8[>..] = [];
    if env("K_LLDB_DAP", env_p) && env_p.len > 0 {
        if try_name_or_path(env_p[..], tried, tried_off, tried_len, out) { return true; }
    }

    var hos: u8[>..] = [];
    if host_os(hos) && sh_bytes_eq(hos[..], "darwin") &&
       klang_sh_host_fault_inject("dap.no_xcrun") == 0 {
        var argv: u8[>..] = [];
        argv.append("xcrun\0--find\0lldb-dap\0\0");
        var xc_out: u8[>..] = [];
        let code, flags = fs_run_proc_capture(argv[..], 10000, 4096, xc_out);
        if (flags & 1) != 0 && code == 0 {
            let a, b = sh_trim_bounds(xc_out[..]);
            if b > a && try_exact(xc_out[a..b], tried, tried_off, tried_len, out) { return true; }
        }
    }

    if try_name_or_path("lldb-dap", tried, tried_off, tried_len, out) { return true; }
    if try_name_or_path("lldb-vscode", tried, tried_off, tried_len, out) { return true; }

    let cands_nul = if fs_is_win() {
        "C:\\Program Files\\LLVM\\bin\\lldb-dap.exe\0C:\\Program Files\\LLVM\\bin\\lldb-vscode.exe\0"
    } else {
        "/Applications/Xcode.app/Contents/Developer/usr/bin/lldb-dap\0/Library/Developer/CommandLineTools/usr/bin/lldb-dap\0/opt/homebrew/opt/llvm/bin/lldb-dap\0/usr/local/opt/llvm/bin/lldb-dap\0/usr/bin/lldb-dap\0/usr/bin/lldb-vscode\0"
    };
    var pos: i64 = 0;
    while pos < cands_nul.len {
        let nul = sh_find_byte(cands_nul, pos, 0);
        if nul < 0 { break; }
        if try_exact(cands_nul[pos..nul], tried, tried_off, tried_len, out) { return true; }
        pos = nul + 1;
    }
    false
}

fn sh_dap_send_client(json_body: const u8[:]) {
    var frame: u8[>..] = [];
    frame.append("Content-Length: ");
    sh_append_i64(frame, json_body.len);
    frame.append("\r\n\r\n");
    frame.append(json_body);
    write_stdout(frame[..]);
    flush_stdout();
}

fn sh_dap_ensure_backend(err_out: u8[>..]&) -> bool {
    if dap_io_backend_started() { return true; }
    var path: u8[>..] = [];
    if !sh_dap_find_lldb_dap(g_dap_opt_lldb[..], path) {
        err_out.append("cannot find lldb-dap on PATH (install LLVM/LLDB or Xcode Command Line Tools, or set K_LLDB_DAP / --lldb-dap)");
        return false;
    }
    dap_io_start_backend(path[..], err_out)
}

fn sh_dap_backend_wire(cmd: const u8[:], args_json: const u8[:], has_args: bool, wire: u8[>..]&) -> i64 {
    let seq = g_dap_backend_seq;
    g_dap_backend_seq += 1;
    var body: u8[>..] = [];
    body.push('{');
    var w = false;
    dap_j_kv_i64(body, w, "seq", seq);
    dap_j_kv_str(body, w, "type", "request");
    dap_j_kv_str(body, w, "command", cmd);
    if has_args && args_json.len > 0 {
        dap_j_kv_raw(body, w, "arguments", args_json);
    }
    body.push('}');
    wire.append("Content-Length: ");
    sh_append_i64(wire, body.len);
    wire.append("\r\n\r\n");
    wire.append(body[..]);
    seq
}

fn sh_dap_backend_req(cmd: const u8[:], args_json: const u8[:], has_args: bool, resp_out: u8[>..]&) -> bool {
    if !dap_io_backend_started() { return false; }
    var wire: u8[>..] = [];
    let seq = sh_dap_backend_wire(cmd, args_json, has_args, wire);
    dap_io_backend_req(wire[..], seq, resp_out)
}

fn sh_dap_backend_stderr(out: u8[>..]&) {
    dap_io_backend_stderr(out);
}

fn sh_dap_prep_build_k(prog: const u8[:], abs_out: u8[>..]&, exe_out: u8[>..]&, cwd_out: u8[>..]&) {
    fs_abs_path(prog, abs_out);
    if g_dap_tmp_dir.len == 0 {
        if fs_make_temp_dir("klang-dap-", g_dap_tmp_dir) {
            if !fs_is_win() { let _ = chmod(g_dap_tmp_dir[..], 448); }
        } else {
            var tbase: u8[>..] = [];
            let _ = temp_dir(tbase);
            fs_join_path(tbase[..], "klang-dap", g_dap_tmp_dir);
            let _ = fs_make_dirs(g_dap_tmp_dir[..]);
        }
    }
    let stem = fs_path_stem(abs_out[..]);
    var h8: u8[>..] = [];
    fs_fnv1a_hex8(abs_out[..], h8);
    exe_out.append(g_dap_tmp_dir[..]);
    exe_out.push('/');
    exe_out.append(stem);
    exe_out.push('-');
    exe_out.append(h8[..]);
    if fs_is_win() { exe_out.append(".exe"); }
    let dir = fs_dir_of(abs_out[..]);
    cwd_out.append(dir);
    while cwd_out.len > 1 && fs_is_sep(cwd_out[cwd_out.len - 1]) { cwd_out.pop(); }
}

fn sh_dap_run_build_k(abs_prog: const u8[:], exe_path: const u8[:], extra_args_nul: const u8[:],
                      code_out: i64&, out_text: u8[>..]&) -> bool {
    var argv: u8[>..] = [];
    argv.append(g_dap_opt_exe[..]); argv.push(0);
    argv.append("build\0--debug\0-o\0");
    argv.append(exe_path); argv.push(0);
    if g_dap_opt_stdlib.len > 0 {
        argv.append("--stdlib\0");
        argv.append(g_dap_opt_stdlib[..]); argv.push(0);
    }
    if g_dap_opt_cc.len > 0 {
        argv.append("--cc\0");
        argv.append(g_dap_opt_cc[..]); argv.push(0);
    }
    var pos: i64 = 0;
    while pos < extra_args_nul.len {
        let nul = sh_find_byte(extra_args_nul, pos, 0);
        if nul < 0 { break; }
        argv.append(extra_args_nul[pos..nul]); argv.push(0);
        pos = nul + 1;
    }
    argv.append(abs_prog); argv.push(0);
    argv.push(0);
    let code, flags = dap_capture_tool(argv[..], 0, 1048576, out_text);
    code_out = code;
    (flags & 1) != 0 && code == 0
}

fn sh_dap_resolve_bp_path(path: const u8[:], out: u8[>..]&) -> bool {
    if path.len == 0 || stat_kind(path, true) == 0 { return false; }
    fs_abs_path(path, out);
    true
}
