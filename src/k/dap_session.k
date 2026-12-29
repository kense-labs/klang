// Stage-1 self-hosted K implementation of the DAP session protocol router:
// event handling, stepping past `<k-generated>`, runtime failure inspection,
// and client request handlers (formerly in `src/dap.h`).

import std;
import os;
import json;
import .strutil;
import .fsutil;
import .dap_helpers;
import .dap_map;
import .dap_host;
import .dap_decode;
import .dap_eval;

fn dap_send_client_response(req_seq: i64, cmd: const u8[:], success: bool,
                            body_raw: const u8[:], has_body: bool, err_msg: const u8[:]) {
    var out: u8[>..] = [];
    out.push('{');
    var w = false;
    dap_j_kv_i64(out, w, "seq", g_dap_client_seq);
    g_dap_client_seq++;
    dap_j_kv_str(out, w, "type", "response");
    dap_j_kv_i64(out, w, "request_seq", req_seq);
    dap_j_kv_bool(out, w, "success", success);
    dap_j_kv_str(out, w, "command", cmd);
    if err_msg.len > 0 { dap_j_kv_str(out, w, "message", err_msg); }
    if has_body { dap_j_kv_raw(out, w, "body", body_raw); }
    out.push('}');
    sh_dap_send_client(out[..]);
}

fn dap_send_client_response_node(req_seq: i64, cmd: const u8[:], success: bool,
                                 body: json::Node?, err_msg: const u8[:]) {
    if body {
        var b: u8[>..] = [];
        dap_j_write_node(b, body);
        dap_send_client_response(req_seq, cmd, success, b[..], true, err_msg);
    } else {
        dap_send_client_response(req_seq, cmd, success, "", false, err_msg);
    }
}

fn dap_send_client_event(event: const u8[:], body_raw: const u8[:]) {
    var out: u8[>..] = [];
    out.push('{');
    var w = false;
    dap_j_kv_i64(out, w, "seq", g_dap_client_seq);
    g_dap_client_seq++;
    dap_j_kv_str(out, w, "type", "event");
    dap_j_kv_str(out, w, "event", event);
    dap_j_kv_raw(out, w, "body", body_raw);
    out.push('}');
    sh_dap_send_client(out[..]);
}

fn dap_send_output(category: const u8[:], text: const u8[:]) {
    var b: u8[>..] = [];
    b.push('{');
    var w = false;
    dap_j_kv_str(b, w, "category", category);
    dap_j_kv_str(b, w, "output", text);
    b.push('}');
    dap_send_client_event("output", b[..]);
}

fn dap_install_failure_breakpoints() {
    var args: u8[>..] = [];
    args.append("{\"breakpoints\":[");
    var first = true;
    for i in g_dap_user_fn_bps.len {
        if !first { args.push(','); }
        first = false;
        args.append(dap_pool_get(g_dap_user_fn_bp_strs[..], g_dap_user_fn_bps[i]));
    }
    if !first { args.push(','); }
    args.append("{\"name\":\"k_fail\"},{\"name\":\"k_panic\"}]}");
    var resp: u8[>..] = [];
    dap_backend_req("setFunctionBreakpoints", args[..], true, resp);
    g_dap_fail_bps_installed = true;
}

fn dap_parse_leading_i64(s: const u8[:]) -> i64, bool {
    var i = 0;
    while i < s.len && (s[i] == ' ' || s[i] == '\t') { i++; }
    if i >= s.len { return 0, false; }
    var neg = false;
    if s[i] == '-' { neg = true; i++; }
    else if s[i] == '+' { i++; }
    var v: i64 = 0;
    var digits = 0;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        v = v * 10 + (s[i] - '0');
        digits++;
        i++;
    }
    if digits == 0 { return 0, false; }
    return if neg { -v } else { v }, true;
}

fn dap_read_cstr(ptr: u64, max_len: i64, out: u8[>..]&) {
    if ptr == 0 { return; }
    let cap = if max_len < 512 { max_len } else { 512 };
    for i in cap {
        var buf: u8[>..] = [];
        if !dap_read_mem(ptr + (i as u64), 1, buf) { break; }
        if buf[0] == 0 { break; }
        out.push(buf[0]);
    }
}

fn dap_read_failure_message(frame_id: i64, fn_name: const u8[:],
                            msg_out: u8[>..]&, file_out: u8[>..]&) -> i64 {
    var line_out: i64 = 0;
    let voff, vlen = dap_get_lldb_frame_vars(frame_id);
    if fn_name == "k_fail" {
        let fidx = dap_find_lldb_var(voff, vlen, "file");
        if fidx >= 0 {
            let ok, fp = sh_dap_parse_hex_addr(dap_sstr(g_dap_lldb_vars[fidx].value));
            if ok && fp != 0 { dap_read_cstr(fp, 512, file_out); }
        }
        let lidx = dap_find_lldb_var(voff, vlen, "line");
        if lidx >= 0 {
            let lv, ok = dap_parse_leading_i64(dap_sstr(g_dap_lldb_vars[lidx].value));
            if ok { line_out = lv; }
        }
    }
    var msg_ptr: u64 = 0;
    let midx = dap_find_lldb_var(voff, vlen, "msg");
    if midx >= 0 {
        let ok, mp = sh_dap_parse_hex_addr(dap_sstr(g_dap_lldb_vars[midx].value));
        if ok { msg_ptr = mp; }
    }
    if fn_name == "k_fail" && msg_ptr != 0 {
        var len: i64 = 0;
        let len_idx = dap_find_lldb_var(voff, vlen, "len");
        if len_idx >= 0 {
            let lv, ok = dap_parse_leading_i64(dap_sstr(g_dap_lldb_vars[len_idx].value));
            if ok { len = lv; }
        }
        if len > 0 && len <= 512 {
            var buf: u8[>..] = [];
            if dap_read_mem(msg_ptr, len, buf) {
                msg_out.append(buf[..]);
                return line_out;
            }
        }
    }
    if msg_ptr != 0 {
        var s: u8[>..] = [];
        dap_read_cstr(msg_ptr, 256, s);
        if s.len > 0 {
            msg_out.append(s[..]);
            return line_out;
        }
    }
    msg_out.append("K runtime check failed");
    return line_out;
}

// --- Backend event handler --------------------------------------------------

fn dap_handle_backend_event(raw: const u8[:]) {
    var text: u8[>..] = [];
    text.append(raw);
    var doc: json::Node[>..] = [];
    var dec: u8[>..]         = [];
    let ev, err = json::parse(text[..], doc, dec);
    if err.len > 0 || !dap_j_is_obj(ev) { return; }

    let event = dap_j_member_str(ev, "event");
    if event == "stopped" {
        dap_clear_stop_caches();
        let body = json::member(ev, "body");
        if dap_j_is_obj(body) && g_dap_map_loaded {
            let tid = dap_j_member_i64(body, "threadId", 0);
            let reason = dap_j_member_str(body, "reason");
            var st_args: u8[>..] = [];
            st_args.push('{');
            var w = false;
            dap_j_kv_i64(st_args, w, "threadId", tid);
            dap_j_kv_i64(st_args, w, "startFrame", 0);
            dap_j_kv_i64(st_args, w, "levels", 32);
            st_args.push('}');
            var st_raw: u8[>..] = [];
            if dap_backend_req("stackTrace", st_args[..], true, st_raw) {
                var sdoc: json::Node[>..] = [];
                var sdec: u8[>..]         = [];
                let st_resp, serr = json::parse(st_raw[..], sdoc, sdec);
                if serr.len == 0 && dap_j_member_bool(st_resp, "success", false) {
                    let sb = json::member(st_resp, "body");
                    let top = dap_j_arr_first(json::member(sb, "stackFrames"));
                    if top {
                        let top_name = dap_j_member_str(top, "name");
                        let top_id = dap_j_member_i64(top, "id", 0);
                        let top_src_node = json::member(top, "source");
                        let top_src = dap_j_member_str(top_src_node, "name");

                        if top_name == "k_fail" || top_name == "k_panic" {
                            g_dap_auto_step_depth = 0;
                            var msg:   u8[>..] = [];
                            var ffile: u8[>..] = [];
                            let fline = dap_read_failure_message(top_id, top_name, msg, ffile);
                            g_dap_exc_active = true;
                            g_dap_exc_id = dap_pool_add(g_dap_stop_strs, "klang_runtime_error");
                            g_dap_exc_desc = dap_pool_add(g_dap_stop_strs, msg[..]);
                            g_dap_exc_file = dap_pool_add(g_dap_stop_strs, ffile[..]);
                            g_dap_exc_line = fline;

                            var nb: u8[>..] = [];
                            nb.push('{');
                            var bw = dap_j_write_obj_members_except(nb, body, "reason", "text", "description", "");
                            dap_j_kv_str(nb, bw, "reason", "exception");
                            dap_j_kv_str(nb, bw, "text", msg[..]);
                            dap_j_kv_str(nb, bw, "description", "Paused on K runtime check failure");
                            nb.push('}');

                            var out_ev: u8[>..] = [];
                            out_ev.push('{');
                            var ew = dap_j_write_obj_members_except(out_ev, ev, "seq", "body", "", "");
                            dap_j_kv_i64(out_ev, ew, "seq", g_dap_client_seq);
                            g_dap_client_seq++;
                            dap_j_kv_raw(out_ev, ew, "body", nb[..]);
                            out_ev.push('}');
                            sh_dap_send_client(out_ev[..]);
                            return;
                        }

                        if reason == "step" && dap_map_find_fn(top_name) < 0 {
                            var has_k_below = false;
                            var fc = top.next;
                            while fc {
                                if dap_map_find_fn(dap_j_member_str(fc, "name")) >= 0 {
                                    has_k_below = true;
                                    break;
                                }
                                fc .= fc.next;
                            }
                            if has_k_below && g_dap_auto_step_depth < 6 {
                                g_dap_auto_step_depth++;
                                var so: u8[>..] = [];
                                so.append("{\"threadId\":");
                                format(so, tid);
                                so.push('}');
                                var so_resp: u8[>..] = [];
                                dap_backend_req("stepOut", so[..], true, so_resp);
                                return;
                            }
                            if !has_k_below && top_src == "<k-generated>" && g_dap_auto_step_depth < 2 {
                                g_dap_auto_step_depth++;
                                var cont: u8[>..] = [];
                                cont.append("{\"threadId\":");
                                format(cont, tid);
                                cont.push('}');
                                var cont_resp: u8[>..] = [];
                                dap_backend_req("continue", cont[..], true, cont_resp);
                                return;
                            }
                        }
                        g_dap_auto_step_depth = 0;
                    }
                }
            }
        }
    } else if event == "continued" || event == "terminated" || event == "exited" {
        dap_clear_stop_caches();
    }

    var out_ev: u8[>..] = [];
    out_ev.push('{');
    var ew = dap_j_write_obj_members_except(out_ev, ev, "seq", "", "", "");
    dap_j_kv_i64(out_ev, ew, "seq", g_dap_client_seq);
    g_dap_client_seq++;
    out_ev.push('}');
    sh_dap_send_client(out_ev[..]);
}

// --- Client request router --------------------------------------------------

fn dap_forward_raw_response(req_seq: i64, cmd: const u8[:], resp_raw: const u8[:], default_ok: bool) {
    var text: u8[>..] = [];
    text.append(resp_raw);
    var doc: json::Node[>..] = [];
    var dec: u8[>..]         = [];
    let resp, err = json::parse(text[..], doc, dec);
    if err.len > 0 {
        dap_send_client_response(req_seq, cmd, default_ok, "", false, "");
        return;
    }
    dap_send_client_response_node(req_seq, cmd, dap_j_member_bool(resp, "success", default_ok),
                                  json::member(resp, "body"), dap_j_member_str(resp, "message"));
}

// Only the session thread accesses this mapping. LLDB can defer the
// launch response until configurationDone, so keep dispatching events.
var g_launch_backend: i64 = 0;
var g_launch_client:  i64 = 0;

fn dap_finish_launch(raw: const u8[:]) {
    if g_launch_backend == 0 { return; }
    let client = g_launch_client;
    if raw.len == 0 {
        g_launch_backend = 0;
        dap_send_client_response(client, "launch", false, "", false, "lldb-dap failed during launch");
        return;
    }
    var text: u8[>..] = [];
    text.append(raw);
    var doc: json::Node[>..] = [];
    var dec: u8[>..]         = [];
    let resp, err = json::parse(text[..], doc, dec);
    if err.len > 0 || dap_j_member_i64(resp, "request_seq", 0) != g_launch_backend { return; }
    g_launch_backend = 0;
    dap_send_client_response_node(client, "launch", dap_j_member_bool(resp, "success", false),
                                  json::member(resp, "body"), dap_j_member_str(resp, "message"));
}

fn dap_handle_client_request(raw: const u8[:]) -> i64 {
    var text: u8[>..] = [];
    text.append(raw);
    var doc: json::Node[>..] = [];
    var dec: u8[>..]         = [];
    let req, err = json::parse(text[..], doc, dec);
    if err.len > 0 || !dap_j_is_obj(req) { return 1; }
    if dap_j_member_str(req, "type") != "request" { return 1; }

    let req_seq = dap_j_member_i64(req, "seq", 0);
    var cmd_buf: u8[>..] = [];
    cmd_buf.append(dap_j_member_str(req, "command"));
    let cmd = cmd_buf[..];
    let args = json::member(req, "arguments");

    if cmd == "initialize" {
        var errmsg: u8[>..] = [];
        if !sh_dap_ensure_backend(errmsg) {
            dap_send_client_response(req_seq, cmd, false, "", false, errmsg[..]);
            return 0;
        }
        var fwd: u8[>..] = [];
        fwd.push('{');
        var w = dap_j_write_obj_members_except(fwd, args, "supportsMemoryReferences", "", "", "");
        dap_j_kv_bool(fwd, w, "supportsMemoryReferences", true);
        if !json::member(args, "linesStartAt1") { dap_j_kv_bool(fwd, w, "linesStartAt1", true); }
        if !json::member(args, "columnsStartAt1") { dap_j_kv_bool(fwd, w, "columnsStartAt1", true); }
        if !json::member(args, "pathFormat") { dap_j_kv_str(fwd, w, "pathFormat", "path"); }
        fwd.push('}');
        var resp_raw: u8[>..] = [];
        if !dap_backend_req("initialize", fwd[..], true, resp_raw) {
            var se: u8[>..] = [];
            sh_dap_backend_stderr(se);
            var msg: u8[>..] = [];
            msg.append("lldb-dap exited during initialize: ");
            msg.append(se[..]);
            dap_send_client_response(req_seq, cmd, false, "", false, msg[..]);
            return 0;
        }
        var rdoc: json::Node[>..] = [];
        var rdec: u8[>..]         = [];
        let resp, _ = json::parse(resp_raw[..], rdoc, rdec);
        let rbody = json::member(resp, "body");
        // K values are decoded from memory. Older adapters may exit on an
        // unsupported readMemory request, leaving a half-working session.
        if dap_j_member_bool(resp, "success", false) && !dap_j_member_bool(rbody, "supportsReadMemoryRequest", false) {
            dap_send_client_response(req_seq, cmd, false, "", false,
                "K debugging requires lldb-dap with readMemory support. Select a compatible adapter with --lldb-dap or K_LLDB_DAP (tested with LLDB 20.1.2).");
            return 0;
        }
        var body: u8[>..] = [];
        body.push('{');
        var bw = dap_j_write_obj_members_except(body, rbody,
            "supportsConfigurationDoneRequest", "supportsEvaluateForHovers",
            "supportsFunctionBreakpoints", "supportsExceptionInfoRequest");
        dap_j_kv_bool(body, bw, "supportsConfigurationDoneRequest", true);
        dap_j_kv_bool(body, bw, "supportsEvaluateForHovers", true);
        dap_j_kv_bool(body, bw, "supportsFunctionBreakpoints", true);
        dap_j_kv_bool(body, bw, "supportsExceptionInfoRequest", true);
        body.push('}');
        dap_send_client_response(req_seq, cmd, dap_j_member_bool(resp, "success", true),
                                 body[..], true, dap_j_member_str(resp, "message"));
        return 1;
    }

    if cmd == "launch" {
        if g_launch_backend != 0 {
            dap_send_client_response(req_seq, cmd, false, "", false, "launch already pending");
            return 1;
        }
        let prog = dap_j_member_str(args, "program");
        if prog.len == 0 {
            dap_send_client_response(req_seq, cmd, false, "", false, "launch requires a 'program' path");
            return 1;
        }
        let is_k = prog.len >= 2 && prog[prog.len - 2] == '.' &&
            (prog[prog.len - 1] == 'k' || prog[prog.len - 1] == 'K');
        var fwd: u8[>..] = [];
        if is_k {
            var abs_prog_b: u8[>..] = [];
            var exe_path_b: u8[>..] = [];
            var def_cwd_b:  u8[>..] = [];
            sh_dap_prep_build_k(prog, abs_prog_b, exe_path_b, def_cwd_b);
            let abs_prog = abs_prog_b[..];
            let exe_path = exe_path_b[..];
            let default_cwd = def_cwd_b[..];

            var extra: u8[>..] = [];
            var bc = dap_j_arr_first(json::member(args, "buildArgs"));
            while bc {
                let s, sok = json::as_string(bc);
                if sok {
                    extra.append(s);
                    extra.push(0);
                }
                bc .= bc.next;
            }
            var build_msg: u8[>..] = [];
            build_msg.append("Building ");
            build_msg.append(abs_prog);
            build_msg.append(" (--debug)...\n");
            dap_send_output("console", build_msg[..]);

            var bcode: i64     = -1;
            var bout:  u8[>..] = [];
            if !sh_dap_run_build_k(abs_prog, exe_path, extra[..], bcode, bout) {
                if bout.len > 0 { dap_send_output("stderr", bout[..]); }
                var emsg: u8[>..] = [];
                emsg.append("K build failed (exit ");
                sh_append_i64(emsg, bcode);
                emsg.push(')');
                dap_send_client_response(req_seq, cmd, false, "", false, emsg[..]);
                return 1;
            }
            var dmap_path: u8[>..] = [];
            dmap_path.append(exe_path);
            dmap_path.append(".debug.json");
            dap_map_load_file(dmap_path[..]);

            let cur_cwd = dap_j_member_str(args, "cwd");
            let override_cwd = cur_cwd.len == 0 && default_cwd.len > 0;
            fwd.push('{');
            var w = dap_j_write_obj_members_except(fwd, args, "program",
                if override_cwd { "cwd" } else { "" }, "", "");
            dap_j_kv_str(fwd, w, "program", exe_path);
            if override_cwd { dap_j_kv_str(fwd, w, "cwd", default_cwd); }
            fwd.push('}');
        } else {
            let explicit_map = dap_j_member_str(args, "debugMap");
            if explicit_map.len > 0 {
                dap_map_load_file(explicit_map);
            } else {
                var dmap_path: u8[>..] = [];
                dmap_path.append(prog);
                dmap_path.append(".debug.json");
                dap_map_load_file(dmap_path[..]);
            }
            if dap_j_is_obj(args) { dap_j_write_node(fwd, args); }
            else { fwd.append("{}"); }
        }
        var wire: u8[>..] = [];
        g_launch_client = req_seq;
        g_launch_backend = sh_dap_request_wire(cmd, fwd[..], true, wire);
        if !dap_io_backend_started() || !dap_io_write_request(wire[..]) {
            dap_finish_launch("");
        }
        return 1;
    }

    if cmd == "setBreakpoints" {
        var fwd: u8[>..] = [];
        let src = json::member(args, "source");
        let p = dap_j_member_str(src, "path");
        var resolved: u8[>..] = [];
        let has_res = sh_dap_resolve_bp_path(p, resolved);
        if has_res && dap_j_is_obj(src) {
            var nsrc: u8[>..] = [];
            nsrc.push('{');
            var sw = dap_j_write_obj_members_except(nsrc, src, "path", "", "", "");
            dap_j_kv_str(nsrc, sw, "path", resolved[..]);
            nsrc.push('}');
            fwd.push('{');
            var w = dap_j_write_obj_members_except(fwd, args, "source", "", "", "");
            dap_j_kv_raw(fwd, w, "source", nsrc[..]);
            fwd.push('}');
        } else if dap_j_is_obj(args) {
            dap_j_write_node(fwd, args);
        } else {
            fwd.append("{}");
        }
        var resp_raw: u8[>..] = [];
        if !dap_backend_req(cmd, fwd[..], true, resp_raw) {
            dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
            return 1;
        }
        dap_forward_raw_response(req_seq, cmd, resp_raw[..], false);
        return 1;
    }

    if cmd == "setFunctionBreakpoints" {
        g_dap_user_fn_bp_strs.clear();
        g_dap_user_fn_bps.clear();
        var bc = dap_j_arr_first(json::member(args, "breakpoints"));
        while bc {
            var s: u8[>..] = [];
            dap_j_write_node(s, bc);
            g_dap_user_fn_bps.push(dap_pool_add(g_dap_user_fn_bp_strs, s[..]));
            bc .= bc.next;
        }
        var fwd: u8[>..] = [];
        fwd.append("{\"breakpoints\":[");
        var first = true;
        for i in g_dap_user_fn_bps.len {
            if !first { fwd.push(','); }
            first = false;
            fwd.append(dap_pool_get(g_dap_user_fn_bp_strs[..], g_dap_user_fn_bps[i]));
        }
        if !first { fwd.push(','); }
        fwd.append("{\"name\":\"k_fail\"},{\"name\":\"k_panic\"}]}");
        var resp_raw: u8[>..] = [];
        if !dap_backend_req(cmd, fwd[..], true, resp_raw) {
            dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
            return 1;
        }
        g_dap_fail_bps_installed = true;
        var rdoc: json::Node[>..] = [];
        var rdec: u8[>..]         = [];
        let resp, _ = json::parse(resp_raw[..], rdoc, rdec);
        var body: u8[>..] = [];
        body.append("{\"breakpoints\":[");
        let rb = json::member(resp, "body");
        var rc = dap_j_arr_first(json::member(rb, "breakpoints"));
        var cnt = 0;
        while rc && cnt < g_dap_user_fn_bps.len {
            if cnt > 0 { body.push(','); }
            dap_j_write_node(body, rc);
            cnt++;
            rc .= rc.next;
        }
        body.append("]}");
        dap_send_client_response(req_seq, cmd, dap_j_member_bool(resp, "success", false),
                                 body[..], true, dap_j_member_str(resp, "message"));
        return 1;
    }

    if cmd == "configurationDone" {
        if !g_dap_fail_bps_installed && g_dap_map_loaded { dap_install_failure_breakpoints(); }
        var fwd: u8[>..] = [];
        let has_args = !dap_j_is_null(args);
        if has_args { dap_j_write_node(fwd, args); }
        var resp_raw: u8[>..] = [];
        if !dap_backend_req(cmd, fwd[..], has_args, resp_raw) {
            dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
            return 1;
        }
        dap_forward_raw_response(req_seq, cmd, resp_raw[..], false);
        return 1;
    }

    if cmd == "stackTrace" {
        let req_start = dap_j_member_i64(args, "startFrame", 0);
        let req_levels = dap_j_member_i64(args, "levels", 0);
        var ask_levels = req_start + req_levels + 32;
        if ask_levels < 64 { ask_levels = 64; }
        var fwd: u8[>..] = [];
        fwd.push('{');
        var w = dap_j_write_obj_members_except(fwd, args, "startFrame", "levels", "", "");
        dap_j_kv_i64(fwd, w, "startFrame", 0);
        dap_j_kv_i64(fwd, w, "levels", ask_levels);
        fwd.push('}');
        var resp_raw: u8[>..] = [];
        if !dap_backend_req(cmd, fwd[..], true, resp_raw) {
            dap_send_client_response(req_seq, cmd, false, "", false, "");
            return 1;
        }
        var rdoc: json::Node[>..] = [];
        var rdec: u8[>..]         = [];
        let resp, rerr = json::parse(resp_raw[..], rdoc, rdec);
        if rerr.len > 0 || !dap_j_member_bool(resp, "success", false) {
            dap_send_client_response_node(req_seq, cmd, false, json::member(resp, "body"),
                                          dap_j_member_str(resp, "message"));
            return 1;
        }
        if !g_dap_map_loaded {
            dap_send_client_response_node(req_seq, cmd, true, json::member(resp, "body"), "");
            return 1;
        }
        let rb = json::member(resp, "body");
        var k_frame_buf:     u8[>..<]      = [];
        var k_frame_spans:   DapSpan[>..<] = [];
        var raw_frame_buf:   u8[>..<]      = [];
        var raw_frame_spans: DapSpan[>..<] = [];
        var fc = dap_j_arr_first(json::member(rb, "stackFrames"));
        while fc {
            var rfs: u8[>..] = [];
            dap_j_write_node(rfs, fc);
            raw_frame_spans.push(dap_pool_add(raw_frame_buf, rfs[..]));

            let cname = dap_j_member_str(fc, "name");
            let fidx = dap_map_find_fn(cname);
            if fidx >= 0 {
                let dfn = g_dap_fns[fidx];
                let fid = dap_j_member_i64(fc, "id", 0);
                var line = dap_j_member_i64(fc, "line", dfn.line);
                let src = json::member(fc, "source");
                let synthetic_src = !src || dap_j_member_str(src, "name") == "<k-generated>" ||
                    dap_j_member_str(src, "path").len == 0 ||
                    dap_j_member_i64(src, "sourceReference", 0) > 0;
                var override_line = false;
                if k_frame_spans.len == 0 && g_dap_exc_active && g_dap_exc_line > 0 {
                    line = g_dap_exc_line;
                    override_line = true;
                } else if synthetic_src && (line < dfn.line || (dfn.end_line > 0 && line > dfn.end_line)) {
                    line = dfn.line;
                    override_line = true;
                }
                dap_set_frame_info(fid, cname, line, fidx);

                var kf: u8[>..] = [];
                kf.push('{');
                var kw = dap_j_write_obj_members_except(kf, fc, "name",
                    if synthetic_src { "source" } else { "" },
                    if override_line { "line" } else { "" }, "");
                dap_j_kv_str(kf, kw, "name", dap_mstr(dfn.kname));
                if synthetic_src {
                    let fpath = dap_mstr(dfn.file);
                    var slash = -1;
                    for si in fpath.len {
                        if fpath[si] == '/' { slash = si; }
                    }
                    let bname = if slash < 0 { fpath } else { fpath[slash + 1..] };
                    var ns: u8[>..] = [];
                    ns.push('{');
                    var nsw = false;
                    dap_j_kv_str(ns, nsw, "name", bname);
                    dap_j_kv_str(ns, nsw, "path", fpath);
                    ns.push('}');
                    dap_j_kv_raw(kf, kw, "source", ns[..]);
                }
                if override_line { dap_j_kv_i64(kf, kw, "line", line); }
                kf.push('}');
                k_frame_spans.push(dap_pool_add(k_frame_buf, kf[..]));
            }
            fc .= fc.next;
        }
        let use_k = k_frame_spans.len > 0;
        let total = if use_k { k_frame_spans.len } else { raw_frame_spans.len };
        var start = if req_start > 0 { req_start } else { 0 };
        if start > total { start = total; }
        var end_i = if req_levels > 0 { start + req_levels } else { total };
        if end_i > total { end_i = total; }

        var body: u8[>..] = [];
        body.append("{\"stackFrames\":[");
        for i in end_i - start {
            if i > 0 { body.push(','); }
            if use_k {
                body.append(dap_pool_get(k_frame_buf[..], k_frame_spans[start + i]));
            } else {
                body.append(dap_pool_get(raw_frame_buf[..], raw_frame_spans[start + i]));
            }
        }
        body.append("],\"totalFrames\":");
        format(body, total);
        body.push('}');
        dap_send_client_response(req_seq, cmd, true, body[..], true, "");
        return 1;
    }

    if cmd == "scopes" {
        let fid = dap_j_member_i64(args, "frameId", 0);
        if !g_dap_map_loaded || dap_find_frame_idx(fid) < 0 {
            var fwd: u8[>..] = [];
            let has_args = !dap_j_is_null(args);
            if has_args { dap_j_write_node(fwd, args); }
            var resp_raw: u8[>..] = [];
            if !dap_backend_req(cmd, fwd[..], has_args, resp_raw) {
                dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
                return 1;
            }
            dap_forward_raw_response(req_seq, cmd, resp_raw[..], false);
            return 1;
        }
        let lref = dap_alloc_handle(DapVarHandle { kind: DAP_HANDLE_LOCALS, frame_id: fid });
        var body: u8[>..] = [];
        body.append("{\"scopes\":[{\"name\":\"Locals\",\"presentationHint\":\"locals\",\"variablesReference\":");
        format(body, lref);
        body.append(",\"expensive\":false}");
        if g_dap_globals.len > 0 {
            let gref = dap_alloc_handle(DapVarHandle { kind: DAP_HANDLE_GLOBALS, frame_id: fid });
            body.append(",{\"name\":\"Globals\",\"presentationHint\":\"globals\",\"variablesReference\":");
            format(body, gref);
            body.append(",\"expensive\":false}");
        }
        body.append("]}");
        dap_send_client_response(req_seq, cmd, true, body[..], true, "");
        return 1;
    }

    if cmd == "variables" {
        let vref = dap_j_member_i64(args, "variablesReference", 0);
        if vref < DAP_HANDLE_BASE || vref - DAP_HANDLE_BASE >= g_dap_handles.len {
            var fwd: u8[>..] = [];
            let has_args = !dap_j_is_null(args);
            if has_args { dap_j_write_node(fwd, args); }
            var resp_raw: u8[>..] = [];
            if !dap_backend_req(cmd, fwd[..], has_args, resp_raw) {
                dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
                return 1;
            }
            dap_forward_raw_response(req_seq, cmd, resp_raw[..], false);
            return 1;
        }
        // Copy handle by value because decoding may append new child handles.
        g_dap_dec_strs.clear();
        let h = g_dap_handles[vref - DAP_HANDLE_BASE];
        var body: u8[>..] = [];
        body.append("{\"variables\":[");
        var first = true;
        if h.kind == DAP_HANDLE_LOCALS {
            let fi_idx = dap_find_frame_idx(h.frame_id);
            if fi_idx >= 0 {
                var active: i64[>..<] = [];
                dap_active_locals_for_frame(fi_idx, active);
                for i in active.len {
                    let lidx = active[i];
                    var dv = dap_decode_local(h.frame_id, lidx, true);
                    if !first { body.push(','); }
                    first = false;
                    dap_write_variable_json(body, dap_mstr(g_dap_locals[lidx].kname), dv);
                }
            }
        } else if h.kind == DAP_HANDLE_GLOBALS {
            for i in g_dap_globals.len {
                let g = g_dap_globals[i];
                let addr = dap_resolve_global_addr(h.frame_id, dap_mstr(g.cname), dap_mstr(g.storage));
                var dv = DapDecodedVal {};
                if addr != 0 {
                    dv = dap_decode_value(h.frame_id, addr, dap_mstr(g.type_id), false, 0, true);
                } else {
                    dv.text = dap_dadd("<unavailable>");
                    let tit = dap_map_find_type(dap_mstr(g.type_id));
                    if tit >= 0 { dv.type_name = dap_dadd(dap_mstr(g_dap_types[tit].kname)); }
                }
                if !first { body.push(','); }
                first = false;
                dap_write_variable_json(body, dap_mstr(g.kname), dv);
            }
        } else if h.kind == DAP_HANDLE_FIELDS {
            for i in h.fields_len {
                let nc = g_dap_handle_children[h.fields_off + i];
                var dv = dap_decode_value(h.frame_id, nc.addr, dap_sstr(nc.type_id), nc.inline_bytes, 0, true);
                if !first { body.push(','); }
                first = false;
                dap_write_variable_json(body, dap_sstr(nc.name), dv);
            }
        } else if h.kind == DAP_HANDLE_ELEMENTS {
            var start = dap_j_member_i64(args, "start", 0);
            if start < 0 { start = 0; }
            let req_count = dap_j_member_i64(args, "count", 0);
            var end_i = if req_count > 0 { start + req_count } else { start + 64 };
            if end_i > h.count { end_i = h.count; }
            let etype = dap_sstr(h.elem_type);
            var i = start;
            while i < end_i {
                let eaddr = if h.elem_bytes {
                    if i < h.var_addrs_len { g_dap_handle_var_addrs[h.var_addrs_off + i] } else { 0 as u64 }
                } else {
                    h.data_addr + ((i * h.elem_size) as u64)
                };
                var dv = dap_decode_value(h.frame_id, eaddr, etype, h.elem_bytes, 0, true);
                var nm: u8[>..] = [];
                nm.push('[');
                format(nm, i);
                nm.push(']');
                if !first { body.push(','); }
                first = false;
                dap_write_variable_json(body, nm[..], dv);
                i++;
            }
        }
        body.append("]}");
        dap_send_client_response(req_seq, cmd, true, body[..], true, "");
        return 1;
    }

    if cmd == "evaluate" {
        var expr_buf: u8[>..] = [];
        expr_buf.append(dap_j_member_str(args, "expression"));
        let expr = expr_buf[..];
        let fid = dap_j_member_i64(args, "frameId", 0);
        if g_dap_map_loaded && fid > 0 {
            g_dap_dec_strs.clear();
            let dv, ok = dap_eval_k_watch(fid, expr);
            if ok {
                var body: u8[>..] = [];
                body.push('{');
                var w = false;
                dap_j_kv_str(body, w, "result", dap_dstr(dv.text));
                let tn = dap_dstr(dv.type_name);
                if tn.len > 0 { dap_j_kv_str(body, w, "type", tn); }
                dap_j_kv_i64(body, w, "variablesReference", dv.child_ref);
                if dv.named_vars > 0 { dap_j_kv_i64(body, w, "namedVariables", dv.named_vars); }
                if dv.indexed_vars > 0 { dap_j_kv_i64(body, w, "indexedVariables", dv.indexed_vars); }
                body.push('}');
                dap_send_client_response(req_seq, cmd, true, body[..], true, "");
                return 1;
            }
        }
        var fwd: u8[>..] = [];
        if g_dap_map_loaded && expr.len > 0 {
            var rewritten: u8[>..] = [];
            dap_rewrite_expr_for_lldb(fid, expr, rewritten);
            fwd.push('{');
            var w = dap_j_write_obj_members_except(fwd, args, "expression", "", "", "");
            dap_j_kv_str(fwd, w, "expression", rewritten[..]);
            fwd.push('}');
        } else if dap_j_is_obj(args) {
            dap_j_write_node(fwd, args);
        } else {
            fwd.append("{}");
        }
        var resp_raw: u8[>..] = [];
        if !dap_backend_req(cmd, fwd[..], true, resp_raw) {
            dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
            return 1;
        }
        dap_forward_raw_response(req_seq, cmd, resp_raw[..], false);
        return 1;
    }

    if cmd == "exceptionInfo" {
        if g_dap_exc_active {
            var body: u8[>..] = [];
            body.push('{');
            var w = false;
            dap_j_kv_str(body, w, "exceptionId", dap_sstr(g_dap_exc_id));
            dap_j_kv_str(body, w, "description", dap_sstr(g_dap_exc_desc));
            dap_j_kv_str(body, w, "breakMode", "always");
            body.push('}');
            dap_send_client_response(req_seq, cmd, true, body[..], true, "");
            return 1;
        }
    }

    if cmd == "disconnect" || cmd == "terminate" {
        if dap_io_backend_started() {
            var fwd: u8[>..] = [];
            let has_args = !dap_j_is_null(args);
            if has_args { dap_j_write_node(fwd, args); }
            var resp_raw: u8[>..] = [];
            dap_backend_req(cmd, fwd[..], has_args, resp_raw);
            dap_forward_raw_response(req_seq, cmd, resp_raw[..], true);
        } else {
            dap_send_client_response(req_seq, cmd, true, "", false, "");
        }
        return if cmd == "disconnect" { 0 } else { 1 };
    }

    if cmd == "continue" || cmd == "next" || cmd == "stepIn" || cmd == "stepOut" {
        g_dap_auto_step_depth = 0;
    }
    var fwd: u8[>..] = [];
    let has_args = !dap_j_is_null(args);
    if has_args { dap_j_write_node(fwd, args); }
    var resp_raw: u8[>..] = [];
    if !dap_backend_req(cmd, fwd[..], has_args, resp_raw) {
        dap_send_client_response(req_seq, cmd, false, "", false, "backend disconnected");
        return 1;
    }
    dap_forward_raw_response(req_seq, cmd, resp_raw[..], false);
    return 1;
}

fn sh_run_dap(self_exe: const u8[:], args_nul: const u8[:]) -> i64 {
    g_dap_opt_exe.clear(); g_dap_opt_exe.append(self_exe);
    g_dap_opt_lldb.clear();
    g_dap_opt_stdlib.clear();
    g_dap_opt_cc.clear();
    g_dap_backend_seq = 1;
    g_launch_backend = 0;

    var a_off: i64[>..] = [];
    var a_len: i64[>..] = [];
    var p:     i64      = 0;
    while p < args_nul.len {
        let nul = sh_find_byte(args_nul, p, 0);
        if nul < 0 { break; }
        a_off.push(p);
        a_len.push(nul - p);
        p = nul + 1;
    }
    var probe = false;
    var i: i64 = 0;
    while i < a_off.len {
        let a = args_nul[a_off[i]..(a_off[i] + a_len[i])];
        if sh_bytes_eq(a, "--lldb-dap") && i + 1 < a_off.len {
            i += 1; g_dap_opt_lldb.clear(); g_dap_opt_lldb.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        } else if sh_bytes_eq(a, "--stdlib") && i + 1 < a_off.len {
            i += 1; g_dap_opt_stdlib.clear(); g_dap_opt_stdlib.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        } else if sh_bytes_eq(a, "--cc") && i + 1 < a_off.len {
            i += 1; g_dap_opt_cc.clear(); g_dap_opt_cc.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        } else if sh_bytes_eq(a, "--probe") {
            probe = true;
        } else {
            write_stderr("k dap: unknown option ");
            write_stderr(a);
            write_stderr(" (see k help dap)\n");
            return 1;
        }
        i += 1;
    }
    if probe {
        var found: u8[>..] = [];
        if !sh_dap_find_lldb_dap(g_dap_opt_lldb[..], found) {
            write_stderr("lldb-dap not found\n");
            return 1;
        }
        found.push('\n');
        write_stdout(found[..]);
        return 0;
    }
    klang_sh_host_set_binary_stdio();
    dap_reset_session();
    dap_io_start_client();
    var running = true;
    while running {
        var raw: u8[>..] = [];
        let kind = dap_io_pop(raw);
        if kind == 1 {
            running = dap_handle_client_request(raw[..]) != 0;
        } else if kind == 2 {
            dap_handle_backend_event(raw[..]);
        } else if kind == 3 {
            running = false;
        } else if kind == 4 {
            dap_finish_launch("");
        } else if kind == 5 {
            dap_finish_launch(raw[..]);
        }
    }
    dap_io_stop();
    sh_dap_cleanup_tmp();
    klang_sh_host_fast_exit(0);
    0
}
