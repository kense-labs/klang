// `k mcp` — Zero-dependency pure-K Model Context Protocol (MCP) stdio server (v1.6 Vibe-Native K).
// Speaks JSON-RPC 2.0 over stdin/stdout (newline-delimited MCP framing + Content-Length fallback),
// keeping a warm in-memory `lsp_workspace` for instant `k_ide` queries while dispatching compiler,
// prover, fixer, and test tools cleanly against the same `k` binary.

import std;
import os;
import json;
import .strutil;
import .fsutil;
import .lsp_io;
import .lsp_rpc;
import .cli_api;
import .cli_ide;
import .compiler.lsp_analysis;
import .compiler.lsp_workspace;
import .compiler.lsp_queries;

const MCP_TOOL_API:    i64 = 1;
const MCP_TOOL_CHECK:  i64 = 2;
const MCP_TOOL_FIX:    i64 = 3;
const MCP_TOOL_VERIFY: i64 = 4;
const MCP_TOOL_IDE:    i64 = 5;
const MCP_TOOL_QUERY:  i64 = 6;
const MCP_TOOL_TEST:   i64 = 7;
const MCP_TOOL_CLAIMS: i64 = 8;
const MCP_TOOL_FORMAT: i64 = 9;

pure fn mcp_tool_id_valid(id: i64) -> bool
    ensures exact: result == (id >= 1 && id <= 9)
{
    return id >= 1 && id <= 9;
}

pure fn mcp_clamp_timeout_ms(ms: i64) -> i64
    ensures bounded: 1000 <= result && result <= 120000
{
    if ms < 1000 { return 1000; }
    if ms > 120000 { return 120000; }
    return ms;
}

fn mcp_tool_id_of(name: const u8[:]) -> i64 {
    if sh_bytes_eq(name, "k_api") { return MCP_TOOL_API; }
    if sh_bytes_eq(name, "k_check") { return MCP_TOOL_CHECK; }
    if sh_bytes_eq(name, "k_fix") { return MCP_TOOL_FIX; }
    if sh_bytes_eq(name, "k_verify") { return MCP_TOOL_VERIFY; }
    if sh_bytes_eq(name, "k_ide") { return MCP_TOOL_IDE; }
    if sh_bytes_eq(name, "k_query") { return MCP_TOOL_QUERY; }
    if sh_bytes_eq(name, "k_test") { return MCP_TOOL_TEST; }
    if sh_bytes_eq(name, "k_claims") { return MCP_TOOL_CLAIMS; }
    if sh_bytes_eq(name, "k_format") { return MCP_TOOL_FORMAT; }
    return 0;
}

// Reads either a newline-delimited JSON-RPC message or a Content-Length framed message.
fn mcp_read_message(body: u8[>..]&, used_content_length: bool&) -> bool {
    var line: u8[>..] = [];
    loop {
        line.clear();
        if !read_line(line) { return false; }
        var s: i64 = 0;
        while s < line.len && (line[s] == ' ' || line[s] == '\t' || line[s] == '\r') { s += 1; }
        if s >= line.len { continue; }
        if line[s] == '{' {
            used_content_length = false;
            body.clear();
            var e = line.len;
            while e > s && line[e - 1] == '\r' { e -= 1; }
            body.append(line[s..e]);
            return true;
        }
        if lsp_is_content_length_ci(line[s..line.len]) {
            used_content_length = true;
            var pos = s + 15;
            while pos < line.len && (line[pos] == ' ' || line[pos] == '\t') { pos += 1; }
            var length: i64 = 0;
            var any = false;
            while pos < line.len && line[pos] >= '0' && line[pos] <= '9' {
                if length <= 100000000 { length = length * 10 + (line[pos] - '0'); }
                any = true;
                pos += 1;
            }
            // Drain remaining header lines until blank line
            loop {
                line.clear();
                if !read_line(line) { return false; }
                if line.len == 0 || (line.len == 1 && line[0] == '\r') { break; }
            }
            if !any || length <= 0 || length > 67108864 { return false; }
            body.clear();
            if !read_stdin(body, length) || body.len != length { return false; }
            return true;
        }
    }
}

fn mcp_write_response(payload: const u8[:], use_content_length: bool) {
    if use_content_length {
        var hdr: u8[>..] = "Content-Length: ";
        sh_append_i64(hdr, payload.len);
        hdr.append("\r\n\r\n");
        write_stdout(hdr[..]);
        write_stdout(payload);
    } else {
        write_stdout(payload);
        write_stdout("\n");
    }
    flush_stdout();
}

fn mcp_append_id_json(out: u8[>..]&, id_node: json::Node?) {
    if !id_node {
        out.append("null");
        return;
    }
    let s, is_s = json::as_string(id_node);
    if is_s {
        sh_append_json_quoted(out, s);
        return;
    }
    let iv, is_i = json::as_i64(id_node);
    if is_i {
        sh_append_i64(out, iv);
        return;
    }
    out.append("null");
}

fn mcp_send_result(id_node: json::Node?, result_json: const u8[:], use_cl: bool) {
    var out: u8[>..] = "{\"jsonrpc\":\"2.0\",\"id\":";
    mcp_append_id_json(out, id_node);
    out.append(",\"result\":");
    out.append(result_json);
    out.push('}');
    mcp_write_response(out[..], use_cl);
}

fn mcp_send_error(id_node: json::Node?, code: i64, msg: const u8[:], use_cl: bool) {
    var out: u8[>..] = "{\"jsonrpc\":\"2.0\",\"id\":";
    mcp_append_id_json(out, id_node);
    out.append(",\"error\":{\"code\":");
    sh_append_i64(out, code);
    out.append(",\"message\":");
    sh_append_json_quoted(out, msg);
    out.append("}}");
    mcp_write_response(out[..], use_cl);
}

fn mcp_send_tool_text(id_node: json::Node?, text: const u8[:], is_err: bool, use_cl: bool) {
    var res: u8[>..] = "{\"content\":[{\"type\":\"text\",\"text\":";
    sh_append_json_quoted(res, text);
    res.append("}],\"isError\":");
    res.append(if is_err { "true" } else { "false" });
    res.push('}');
    mcp_send_result(id_node, res[..], use_cl);
}

fn mcp_tools_list_json(out: u8[>..]&) {
    out.append("""{"tools":[""");
    out.append("""{"name":"k_api","description":"Emit deterministic .ki contract interface summary (or check API drift) for a K file or project directory.","inputSchema":{"type":"object","properties":{"target":{"type":"string"},"only":{"type":"string"},"includeDocs":{"type":"boolean"},"checkFile":{"type":"string"},"json":{"type":"boolean"}}}},""");
    out.append("""{"name":"k_check","description":"Typecheck a K file and return structured JSON diagnostics with stable error codes and machine-applicable fixes.","inputSchema":{"type":"object","properties":{"target":{"type":"string"}},"required":["target"]}},""");
    out.append("""{"name":"k_fix","description":"Preview (dryRun) or apply machine-applicable compiler quick fixes with cascading multi-pass convergence.","inputSchema":{"type":"object","properties":{"target":{"type":"string"},"apply":{"type":"boolean"},"maxPasses":{"type":"integer"}},"required":["target"]}},""");
    out.append("""{"name":"k_verify","description":"Run K's built-in pure-K formal mathematical prover (or z3 / cross-check) returning JSON proof results and repair hints.","inputSchema":{"type":"object","properties":{"target":{"type":"string"},"only":{"type":"string"},"solver":{"type":"string"},"crossCheck":{"type":"boolean"}},"required":["target"]}},""");
    out.append("""{"name":"k_ide","description":"Run warm in-memory semantic code navigation (outline, def, refs, hover, symbols) via K's pure-K LSP analyzer.","inputSchema":{"type":"object","properties":{"action":{"type":"string","enum":["outline","def","refs","hover","symbols"]},"target":{"type":"string"},"query":{"type":"string"}},"required":["action"]}},""");
    out.append("""{"name":"k_query","description":"Query the definition-addressed .k/store call graph (list, def, callers, callees, impact, caps).","inputSchema":{"type":"object","properties":{"subcmd":{"type":"string"},"target":{"type":"string"},"symbol":{"type":"string"}},"required":["subcmd","target"]}},""");
    out.append("""{"name":"k_test","description":"Run K unit tests, prop_* property tests, inline snapshots, or /// doc tests returning structured JSON with expected/actual diffs.","inputSchema":{"type":"object","properties":{"target":{"type":"string"},"filter":{"type":"string"},"affected":{"type":"boolean"},"doc":{"type":"boolean"},"updateSnapshots":{"type":"boolean"},"jobs":{"type":"integer"}}}},""");
    out.append("""{"name":"k_claims","description":"Audit per-function safety claims (checkfree, abortfree, total, nowrap), static capabilities, and reachable FFI assumptions.","inputSchema":{"type":"object","properties":{"target":{"type":"string"},"only":{"type":"string"},"failOnAssumedFfi":{"type":"boolean"}},"required":["target"]}},""");
    out.append("""{"name":"k_format","description":"Format or check canonical formatting of a K file or directory.","inputSchema":{"type":"object","properties":{"target":{"type":"string"},"check":{"type":"boolean"}},"required":["target"]}}""");
    out.append("]}");
}

fn mcp_push_arg(cmd: u8[>..]&, s: const u8[:]) {
    cmd.append(s);
    cmd.push(0);
}

fn mcp_resolve_target(raw: const u8[:], ws_dir: const u8[:], out: u8[>..]&) {
    if raw.len == 0 {
        if ws_dir.len > 0 { out.append(ws_dir); } else { out.push('.'); }
        return;
    }
    if ws_dir.len > 0 && raw[0] != '/' && !(raw.len >= 2 && raw[1] == ':') {
        fs_join_path(ws_dir, raw, out);
        return;
    }
    out.append(raw);
}

var g_mcp_warm_path: u8[>..<] = [];
var g_mcp_warm_uri:  u8[>..<] = [];
var g_mcp_warm_text: u8[>..<] = [];

fn mcp_ensure_warm_file(exe: const u8[:], stdlib_opt: const u8[:], file_path: const u8[:], uri_out: u8[>..]&) -> bool {
    var abs_p: u8[>..] = [];
    if !realpath(file_path, abs_p) { fs_abs_path(file_path, abs_p); }
    var text: u8[>..] = [];
    if !read_file(abs_p[..], text) { return false; }
    if g_mcp_warm_path.len > 0 && sh_bytes_eq(g_mcp_warm_path[..], abs_p[..]) &&
       sh_bytes_eq(g_mcp_warm_text[..], text[..]) {
        uri_out.append(g_mcp_warm_uri[..]);
        return true;
    }
    var uri: u8[>..] = [];
    if !ide_open_headless(exe, stdlib_opt, abs_p[..], uri) { return false; }
    g_mcp_warm_path.clear(); g_mcp_warm_path.append(abs_p[..]);
    g_mcp_warm_uri.clear();  g_mcp_warm_uri.append(uri[..]);
    g_mcp_warm_text.clear(); g_mcp_warm_text.append(text[..]);
    uri_out.append(uri[..]);
    return true;
}

fn mcp_call_warm_ide(exe: const u8[:], stdlib_opt: const u8[:], ws_dir: const u8[:],
                     args: json::Node?, out_text: u8[>..]&) -> bool {
    let action_s, ok_a = json::as_string(json::member(args, "action"));
    if !ok_a || action_s.len == 0 {
        out_text.append("k_ide requires 'action' (outline|def|refs|hover|symbols)");
        return false;
    }
    var action: u8[>..] = []; action.append(action_s);
    let raw_t, _ = json::as_string(json::member(args, "target"));
    let query_s, _ = json::as_string(json::member(args, "query"));
    var qbuf: u8[>..] = []; qbuf.append(query_s);

    if sh_bytes_eq(action[..], "outline") {
        var resolved: u8[>..] = [];
        mcp_resolve_target(raw_t, ws_dir, resolved);
        var entry: u8[>..] = [];
        var err:   u8[>..] = [];
        if !api_resolve_entry_target(resolved[..], entry, err) { out_text.append(err[..]); return false; }
        var uri: u8[>..] = [];
        if !mcp_ensure_warm_file(exe, stdlib_opt, entry[..], uri) {
            out_text.append("k_ide: failed to open file");
            return false;
        }
        var pbuf: u8[>..] = "{\"textDocument\":{\"uri\":";
        sh_append_json_quoted(pbuf, uri[..]);
        pbuf.append("}}");
        var jdoc: json::Node[>..] = [];
        var dec:  u8[>..]         = [];
        let proot, _ = json::parse(pbuf[..], jdoc, dec);
        if !lsp_q_document_symbols(proot, out_text) { out_text.append("[]"); }
        return true;
    }
    if sh_bytes_eq(action[..], "symbols") {
        var resolved: u8[>..] = [];
        mcp_resolve_target(raw_t, ws_dir, resolved);
        var entry: u8[>..] = [];
        var err:   u8[>..] = [];
        if !api_resolve_entry_target(resolved[..], entry, err) { out_text.append(err[..]); return false; }
        var uri: u8[>..] = [];
        if !mcp_ensure_warm_file(exe, stdlib_opt, entry[..], uri) {
            out_text.append("k_ide: failed to open workspace entry");
            return false;
        }
        var pbuf: u8[>..] = "{\"query\":";
        sh_append_json_quoted(pbuf, qbuf[..]);
        pbuf.push('}');
        var jdoc: json::Node[>..] = [];
        var dec:  u8[>..]         = [];
        let proot, _ = json::parse(pbuf[..], jdoc, dec);
        if !lsp_q_workspace_symbols(proot, out_text) { out_text.append("[]"); }
        return true;
    }
    if sh_bytes_eq(action[..], "def") || sh_bytes_eq(action[..], "refs") || sh_bytes_eq(action[..], "hover") {
        var fpart: u8[>..] = [];
        let ok_l, ln1, cl1 = ide_parse_loc_spec(raw_t, fpart);
        if !ok_l {
            out_text.append("k_ide: expected target '<file.k>:<line>:<col>'");
            return false;
        }
        var resolved: u8[>..] = [];
        mcp_resolve_target(fpart[..], ws_dir, resolved);
        var uri: u8[>..] = [];
        if !mcp_ensure_warm_file(exe, stdlib_opt, resolved[..], uri) {
            out_text.append("k_ide: failed to open file");
            return false;
        }
        let ln0 = ide_to_zero_based(ln1);
        let cl0 = ide_to_zero_based(cl1);
        var pbuf: u8[>..] = "{\"textDocument\":{\"uri\":";
        sh_append_json_quoted(pbuf, uri[..]);
        pbuf.append("},\"position\":{\"line\":");
        sh_append_i64(pbuf, ln0);
        pbuf.append(",\"character\":");
        sh_append_i64(pbuf, cl0);
        if sh_bytes_eq(action[..], "refs") { pbuf.append("},\"context\":{\"includeDeclaration\":true}}"); }
        else { pbuf.append("}}"); }
        var jdoc: json::Node[>..] = [];
        var dec:  u8[>..]         = [];
        let proot, _ = json::parse(pbuf[..], jdoc, dec);
        var ok_q = false;
        if sh_bytes_eq(action[..], "def") { ok_q = lsp_q_definition(proot, out_text); }
        else if sh_bytes_eq(action[..], "refs") { ok_q = lsp_q_references(proot, out_text); }
        else { ok_q = lsp_q_hover(proot, out_text); }
        if !ok_q { out_text.append(if sh_bytes_eq(action[..], "refs") { "[]" } else { "null" }); }
        return true;
    }
    out_text.append("k_ide: unknown action");
    return false;
}

fn mcp_dispatch_tool(exe: const u8[:], stdlib_opt: const u8[:], ws_dir: const u8[:],
                     id_node: json::Node?, params: json::Node?, use_cl: bool) {
    let tname, ok_n = json::as_string(json::member(params, "name"));
    if !ok_n || tname.len == 0 {
        mcp_send_error(id_node, -32602, "missing tool name", use_cl);
        return;
    }
    let tid = mcp_tool_id_of(tname);
    if !mcp_tool_id_valid(tid) {
        mcp_send_error(id_node, -32602, "unknown tool name", use_cl);
        return;
    }
    let args = json::member(params, "arguments");

    if tid == MCP_TOOL_IDE {
        var res_txt: u8[>..] = [];
        let ok = mcp_call_warm_ide(exe, stdlib_opt, ws_dir, args, res_txt);
        mcp_send_tool_text(id_node, res_txt[..], !ok, use_cl);
        return;
    }

    var cmd: u8[>..] = [];
    mcp_push_arg(cmd, exe);
    var timeout_ms: i64 = 60000;

    let raw_t, has_t = json::as_string(json::member(args, "target"));
    var target: u8[>..] = [];
    mcp_resolve_target(if has_t { raw_t } else { "" }, ws_dir, target);

    if tid == MCP_TOOL_API {
        mcp_push_arg(cmd, "api");
        mcp_push_arg(cmd, target[..]);
        let only_s, ok_o = json::as_string(json::member(args, "only"));
        if ok_o && only_s.len > 0 { mcp_push_arg(cmd, "--only"); mcp_push_arg(cmd, only_s); }
        let inc_d, ok_id = json::as_bool(json::member(args, "includeDocs"));
        if ok_id && inc_d { mcp_push_arg(cmd, "--include-docs"); }
        let chk_f, ok_cf = json::as_string(json::member(args, "checkFile"));
        if ok_cf && chk_f.len > 0 { mcp_push_arg(cmd, "--check"); mcp_push_arg(cmd, chk_f); }
        let as_j, ok_j = json::as_bool(json::member(args, "json"));
        if ok_j && as_j { mcp_push_arg(cmd, "--json"); }
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
    } else if tid == MCP_TOOL_CHECK {
        mcp_push_arg(cmd, "check");
        mcp_push_arg(cmd, "--diagnostics"); mcp_push_arg(cmd, "json");
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
        mcp_push_arg(cmd, target[..]);
    } else if tid == MCP_TOOL_FIX {
        mcp_push_arg(cmd, "fix");
        mcp_push_arg(cmd, "--json");
        let do_apply, ok_ap = json::as_bool(json::member(args, "apply"));
        if !ok_ap || !do_apply { mcp_push_arg(cmd, "--dry-run"); }
        let mp, ok_mp = json::as_i64(json::member(args, "maxPasses"));
        if ok_mp && mp > 0 {
            var mps: u8[>..] = [];
            sh_append_i64(mps, mp);
            mcp_push_arg(cmd, "--max-passes"); mcp_push_arg(cmd, mps[..]);
        }
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
        mcp_push_arg(cmd, target[..]);
    } else if tid == MCP_TOOL_VERIFY {
        timeout_ms = 120000;
        mcp_push_arg(cmd, "verify");
        mcp_push_arg(cmd, "--json");
        let only_s, ok_o = json::as_string(json::member(args, "only"));
        if ok_o && only_s.len > 0 { mcp_push_arg(cmd, "--only"); mcp_push_arg(cmd, only_s); }
        let solv, ok_sv = json::as_string(json::member(args, "solver"));
        if ok_sv && solv.len > 0 { mcp_push_arg(cmd, "--solver"); mcp_push_arg(cmd, solv); }
        let cc, ok_cc = json::as_bool(json::member(args, "crossCheck"));
        if ok_cc && cc { mcp_push_arg(cmd, "--cross-check"); }
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
        mcp_push_arg(cmd, target[..]);
    } else if tid == MCP_TOOL_QUERY {
        let sub, _ = json::as_string(json::member(args, "subcmd"));
        let sym, ok_sy = json::as_string(json::member(args, "symbol"));
        mcp_push_arg(cmd, "query");
        mcp_push_arg(cmd, if sub.len > 0 { sub } else { "list" });
        if ok_sy && sym.len > 0 { mcp_push_arg(cmd, sym); }
        mcp_push_arg(cmd, target[..]);
        mcp_push_arg(cmd, "--json");
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
    } else if tid == MCP_TOOL_TEST {
        timeout_ms = 120000;
        mcp_push_arg(cmd, "test");
        mcp_push_arg(cmd, "--json");
        let flt, ok_f = json::as_string(json::member(args, "filter"));
        if ok_f && flt.len > 0 { mcp_push_arg(cmd, "--filter"); mcp_push_arg(cmd, flt); }
        let aff, ok_af = json::as_bool(json::member(args, "affected"));
        if ok_af && aff { mcp_push_arg(cmd, "--affected"); }
        let is_doc, ok_d = json::as_bool(json::member(args, "doc"));
        if ok_d && is_doc { mcp_push_arg(cmd, "--doc"); }
        let upd, ok_u = json::as_bool(json::member(args, "updateSnapshots"));
        if ok_u && upd { mcp_push_arg(cmd, "--update"); }
        let jobs, ok_jb = json::as_i64(json::member(args, "jobs"));
        if ok_jb && jobs > 0 {
            var js: u8[>..] = [];
            sh_append_i64(js, jobs);
            mcp_push_arg(cmd, "-j"); mcp_push_arg(cmd, js[..]);
        }
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
        if has_t && raw_t.len > 0 { mcp_push_arg(cmd, target[..]); }
        else if ws_dir.len > 0 { mcp_push_arg(cmd, ws_dir); }
    } else if tid == MCP_TOOL_CLAIMS {
        mcp_push_arg(cmd, "claims");
        mcp_push_arg(cmd, "--json");
        let only_s, ok_o = json::as_string(json::member(args, "only"));
        if ok_o && only_s.len > 0 { mcp_push_arg(cmd, "--only"); mcp_push_arg(cmd, only_s); }
        let fffi, ok_ff = json::as_bool(json::member(args, "failOnAssumedFfi"));
        if ok_ff && fffi { mcp_push_arg(cmd, "--fail-on-assumed-ffi"); }
        if stdlib_opt.len > 0 { mcp_push_arg(cmd, "--stdlib"); mcp_push_arg(cmd, stdlib_opt); }
        mcp_push_arg(cmd, target[..]);
    } else if tid == MCP_TOOL_FORMAT {
        mcp_push_arg(cmd, "format");
        let chk, ok_c = json::as_bool(json::member(args, "check"));
        if ok_c && chk { mcp_push_arg(cmd, "--check"); }
        mcp_push_arg(cmd, target[..]);
    }
    cmd.push(0);

    var captured: u8[>..] = [];
    let rc, flags = fs_run_proc_capture(cmd[..], mcp_clamp_timeout_ms(timeout_ms), 2097152, captured);
    if flags != 1 {
        mcp_send_tool_text(id_node, "k mcp: tool process timed out or failed to launch", true, use_cl);
        return;
    }
    if captured.len == 0 && rc == 0 {
        captured.append("ok");
    }
    // Note: k_check / k_verify / k_test / k_fix return exit 1 on diagnostics/failures while
    // producing valid structured JSON; report `isError: false` when JSON output is present so
    // MCP clients parse the structured findings cleanly.
    let is_json_out = captured.len > 0 && (captured[0] == '{' || captured[0] == '[');
    mcp_send_tool_text(id_node, captured[..], rc != 0 && !is_json_out, use_cl);
}

fn sh_run_mcp(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var stdlib_opt: u8[>..] = [];
    var ws_dir:     u8[>..] = [];
    var probe = false;

    var pos: i64 = 0;
    while pos < args_nul.len {
        let end = sh_find_byte(args_nul, pos, 0);
        if end < 0 { break; }
        let a = args_nul[pos..end];
        pos = end + 1;
        if sh_bytes_eq(a, "--probe") { probe = true; }
        else if sh_bytes_eq(a, "--stdio") { /* default */ }
        else if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { stdlib_opt.clear(); stdlib_opt.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if sh_bytes_eq(a, "--workspace") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { ws_dir.clear(); ws_dir.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else {
            var em: u8[>..] = "k mcp: unknown option "; em.append(a); em.push('\n');
            write_stderr(em[..]);
            return 2;
        }
    }

    if probe {
        write_stdout("k mcp 2025-03-26 (9 tools: k_api, k_check, k_fix, k_verify, k_ide, k_query, k_test, k_claims, k_format)\n");
        flush_stdout();
        return 0;
    }

    g_mcp_warm_path.clear();
    g_mcp_warm_uri.clear();
    g_mcp_warm_text.clear();

    var body: u8[>..] = [];
    var use_cl = false;
    while mcp_read_message(body, use_cl) {
        var doc:     json::Node[>..] = [];
        var decoded: u8[>..]         = [];
        let root, perr = json::parse(body[..], doc, decoded);
        if perr.len > 0 || !root {
            mcp_send_error(null, -32700, "parse error", use_cl);
            continue;
        }
        let id_node = json::member(root, "id");
        let method, ok_m = json::as_string(json::member(root, "method"));
        if !ok_m || method.len == 0 { continue; }

        if sh_bytes_eq(method, "initialize") {
            let init_res = """{"protocolVersion":"2025-03-26","capabilities":{"tools":{"listChanged":false}},"serverInfo":{"name":"klang-mcp","version":"1.6.0"}}""";
            mcp_send_result(id_node, init_res, use_cl);
        } else if sh_bytes_eq(method, "notifications/initialized") || sh_starts_with(method, "notifications/") {
            // Notifications take no response
        } else if sh_bytes_eq(method, "ping") {
            mcp_send_result(id_node, "{}", use_cl);
        } else if sh_bytes_eq(method, "tools/list") {
            var tl: u8[>..] = [];
            mcp_tools_list_json(tl);
            mcp_send_result(id_node, tl[..], use_cl);
        } else if sh_bytes_eq(method, "tools/call") {
            mcp_dispatch_tool(exe, stdlib_opt[..], ws_dir[..], id_node, json::member(root, "params"), use_cl);
        } else if sh_bytes_eq(method, "shutdown") {
            mcp_send_result(id_node, "null", use_cl);
            break;
        } else {
            if id_node {
                mcp_send_error(id_node, -32601, "method not found", use_cl);
            }
        }
    }
    return 0;
}
