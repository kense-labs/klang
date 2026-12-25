// `k ide` — MoonBit `moon ide`-inspired stateless CLI semantic navigation.
// Reuses the pure-K LSP workspace & query engine (`lsp_workspace.k` / `lsp_queries.k`)
// without spawning a persistent JSON-RPC server, giving humans & AI agents exact
// `outline`, `def`, `refs`, `hover`, and `symbols` queries from the shell.

import std;
import os;
import json;
import .strutil;
import .fsutil;
import .lsp_rpc;
import .cli_api;
import .compiler.lsp_analysis;
import .compiler.lsp_workspace;
import .compiler.lsp_queries;

pure fn ide_to_zero_based(pos_1: i64) -> i64
    requires pos: pos_1 >= 1
    ensures exact: result == pos_1 - 1 && result >= 0
{
    return pos_1 - 1;
}

fn ide_parse_pos_int(s: const u8[:]) -> bool, i64 {
    if s.len == 0 { return false, 0; }
    var v: i64 = 0;
    for i in 0..s.len {
        let c = s[i];
        if c < '0' || c > '9' { return false, 0; }
        if v > 100000000 { return false, 0; }
        v = v * 10 + (c - '0');
    }
    return v >= 1, v;
}

// Parse `<file>:<line>:<col>` from the right so Windows drive prefixes (`C:\...`) work cleanly.
fn ide_parse_loc_spec(spec: const u8[:], file_out: u8[>..]&) -> bool, i64, i64 {
    var c2: i64 = -1;
    var i = spec.len - 1;
    while i >= 0 {
        if spec[i] == ':' { c2 = i; break; }
        i -= 1;
    }
    if c2 <= 0 { return false, 0, 0; }
    var c1: i64 = -1;
    i = c2 - 1;
    while i >= 0 {
        if spec[i] == ':' { c1 = i; break; }
        i -= 1;
    }
    if c1 <= 0 { return false, 0, 0; }
    let ok1, ln = ide_parse_pos_int(spec[(c1 + 1)..c2]);
    let ok2, cl = ide_parse_pos_int(spec[(c2 + 1)..spec.len]);
    if !ok1 || !ok2 { return false, 0, 0; }
    file_out.append(spec[0..c1]);
    return true, ln, cl;
}

fn ide_sym_kind_name(k: i64) -> const u8[:] {
    if k == LSK_FUNCTION { return "fn"; }
    if k == LSK_STRUCT { return "struct"; }
    if k == LSK_ENUM { return "enum"; }
    if k == LSK_ENUMMEMBER { return "variant"; }
    if k == LSK_FIELD { return "field"; }
    if k == LSK_CONSTANT { return "const"; }
    if k == LSK_VARIABLE { return "var"; }
    if k == LSK_NAMESPACE { return "namespace"; }
    return "symbol";
}

fn ide_read_source_line(path: const u8[:], line_1: i64, out: u8[>..]&) {
    var txt: u8[>..] = [];
    if line_1 < 1 || !read_file(path, txt) { return; }
    var cur: i64 = 1;
    var p:   i64 = 0;
    while p < txt.len {
        var e = sh_find_byte(txt[..], p, '\n');
        if e < 0 { e = txt.len; }
        if cur == line_1 {
            var line_end = e;
            if line_end > p && txt[line_end - 1] == '\r' { line_end -= 1; }
            out.append(txt[p..line_end]);
            return;
        }
        cur += 1;
        p = if e < txt.len { e + 1 } else { txt.len };
    }
}

fn ide_format_loc_node(node: json::Node?, out: u8[>..]&, with_snippet: bool) {
    guard node else { return; }
    let uri, _ = json::as_string(json::member(node, "uri"));
    let rng = json::member(node, "range");
    let st = json::member(rng, "start");
    let ln0, _ = json::as_i64(json::member(st, "line"));
    let ch0, _ = json::as_i64(json::member(st, "character"));
    var path: u8[>..] = [];
    sh_lsp_path_of_uri(uri, path);
    out.append(path[..]);
    out.push(':');
    sh_append_i64(out, ln0 + 1);
    out.push(':');
    sh_append_i64(out, ch0 + 1);
    if with_snippet {
        var snip: u8[>..] = [];
        ide_read_source_line(path[..], ln0 + 1, snip);
        if snip.len > 0 {
            out.append("  ");
            out.append(snip[..]);
        }
    }
    out.push('\n');
}

recursive fn ide_format_outline_arr(arr: json::Node?, depth: i64, out: u8[>..]&) {
    guard arr else { return; }
    var c = arr.first;
    while c {
        for _ in 0..depth { out.append("  "); }
        let kind_v, _ = json::as_i64(json::member(c, "kind"));
        let name_v, _ = json::as_string(json::member(c, "name"));
        let rng = json::member(c, "range");
        let st = json::member(rng, "start");
        let en = json::member(rng, "end");
        let sl, _ = json::as_i64(json::member(st, "line"));
        let sc, _ = json::as_i64(json::member(st, "character"));
        let el, _ = json::as_i64(json::member(en, "line"));
        out.append(ide_sym_kind_name(kind_v));
        out.push(' ');
        out.append(name_v);
        out.append("  L");
        sh_append_i64(out, sl + 1);
        out.push(':');
        sh_append_i64(out, sc + 1);
        if el > sl {
            out.append("-L");
            sh_append_i64(out, el + 1);
        }
        out.push('\n');
        let kids = json::member(c, "children");
        if kids { ide_format_outline_arr(kids, depth + 1, out); }
        c .= c.next;
    }
}

fn ide_open_headless(exe: const u8[:], stdlib_opt: const u8[:], file_path: const u8[:], uri_out: u8[>..]&) -> bool {
    var abs_p: u8[>..] = [];
    if !realpath(file_path, abs_p) { fs_abs_path(file_path, abs_p); }
    var text: u8[>..] = [];
    if !read_file(abs_p[..], text) {
        var em: u8[>..] = "k ide: cannot read file: "; em.append(file_path); em.push('\n');
        write_stderr(em[..]);
        return false;
    }
    var sdirs_nul: u8[>..] = [];
    lsp_host_stdlib_dirs(stdlib_opt, sdirs_nul);
    var rver: u8[>..] = [];
    sh_runtime_version(rver);
    let _ = exe;
    lsp_ws_reset(sdirs_nul[..], rver[..]);
    g_lw_headless = true;
    sh_lsp_uri_of_path(abs_p[..], uri_out);
    lsp_ws_open(uri_out[..], text[..]);
    lsp_ws_settle();
    return true;
}

fn sh_run_ide(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var subcmd:     u8[>..] = [];
    var arg1:       u8[>..] = [];
    var arg2:       u8[>..] = [];
    var stdlib_opt: u8[>..] = [];
    var as_json = false;

    var pos: i64 = 0;
    while pos < args_nul.len {
        let end = sh_find_byte(args_nul, pos, 0);
        if end < 0 { break; }
        let a = args_nul[pos..end];
        pos = end + 1;
        if sh_bytes_eq(a, "--json") { as_json = true; }
        else if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { stdlib_opt.clear(); stdlib_opt.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if a.len > 0 && a[0] == '-' {
            var em: u8[>..] = "k ide: unknown option "; em.append(a); em.push('\n');
            write_stderr(em[..]);
            return 2;
        } else if subcmd.len == 0 { subcmd.append(a); }
        else if arg1.len == 0 { arg1.append(a); }
        else if arg2.len == 0 { arg2.append(a); }
        else {
            write_stderr("k ide: too many positional arguments\n");
            return 2;
        }
    }

    if subcmd.len == 0 {
        write_stderr("usage: k ide <outline|def|refs|hover|symbols> <target> [--json]\n");
        return 2;
    }

    var uri:      u8[>..] = [];
    var pbuf:     u8[>..] = [];
    var res_json: u8[>..] = [];

    if sh_bytes_eq(subcmd[..], "outline") {
        if arg1.len == 0 { write_stderr("usage: k ide outline <file.k> [--json]\n"); return 2; }
        if !ide_open_headless(exe, stdlib_opt[..], arg1[..], uri) { return 1; }
        pbuf.append("{\"textDocument\":{\"uri\":");
        sh_append_json_quoted(pbuf, uri[..]);
        pbuf.append("}}");
        var jdoc: json::Node[>..] = [];
        var dec:  u8[>..]         = [];
        let root, _ = json::parse(pbuf[..], jdoc, dec);
        if !lsp_q_document_symbols(root, res_json) { res_json.append("[]"); }
        if as_json {
            res_json.push('\n');
            write_stdout(res_json[..]);
        } else {
            var rdoc: json::Node[>..] = [];
            var rdec: u8[>..]         = [];
            let rroot, _ = json::parse(res_json[..], rdoc, rdec);
            var txt: u8[>..] = [];
            ide_format_outline_arr(rroot, 0, txt);
            write_stdout(txt[..]);
        }
        flush_stdout();
        return 0;
    }

    if sh_bytes_eq(subcmd[..], "symbols") {
        if arg1.len == 0 {
            write_stderr("usage: k ide symbols <query> [file.k|dir] [--json]\n");
            return 2;
        }
        var sym_entry: u8[>..] = [];
        var sym_err:   u8[>..] = [];
        if !api_resolve_entry_target(arg2[..], sym_entry, sym_err) {
            sym_err.push('\n');
            write_stderr(sym_err[..]);
            return 1;
        }
        if !ide_open_headless(exe, stdlib_opt[..], sym_entry[..], uri) { return 1; }
        pbuf.append("{\"query\":");
        sh_append_json_quoted(pbuf, arg1[..]);
        pbuf.push('}');
        var jdoc: json::Node[>..] = [];
        var dec:  u8[>..]         = [];
        let root, _ = json::parse(pbuf[..], jdoc, dec);
        if !lsp_q_workspace_symbols(root, res_json) { res_json.append("[]"); }
        if as_json {
            res_json.push('\n');
            write_stdout(res_json[..]);
        } else {
            var rdoc: json::Node[>..] = [];
            var rdec: u8[>..]         = [];
            let rroot, _ = json::parse(res_json[..], rdoc, rdec);
            var txt: u8[>..] = [];
            if rroot {
                var c = rroot.first;
                while c {
                    let kv, _ = json::as_i64(json::member(c, "kind"));
                    let nv, _ = json::as_string(json::member(c, "name"));
                    txt.append(ide_sym_kind_name(kv));
                    txt.push(' ');
                    txt.append(nv);
                    txt.append("  ");
                    ide_format_loc_node(json::member(c, "location"), txt, false);
                    c .= c.next;
                }
            }
            write_stdout(txt[..]);
        }
        flush_stdout();
        return 0;
    }

    let is_def = sh_bytes_eq(subcmd[..], "def");
    let is_refs = sh_bytes_eq(subcmd[..], "refs");
    let is_hover = sh_bytes_eq(subcmd[..], "hover");
    if !is_def && !is_refs && !is_hover {
        var em: u8[>..] = "k ide: unknown subcommand "; em.append(subcmd[..]); em.push('\n');
        write_stderr(em[..]);
        return 2;
    }
    var file_p: u8[>..] = [];
    let ok_loc, ln1, col1 = ide_parse_loc_spec(arg1[..], file_p);
    if !ok_loc {
        write_stderr("k ide: expected <file.k>:<line>:<col> (1-based)\n");
        return 2;
    }
    if !ide_open_headless(exe, stdlib_opt[..], file_p[..], uri) { return 1; }
    let ln0 = ide_to_zero_based(ln1);
    let col0 = ide_to_zero_based(col1);
    pbuf.append("{\"textDocument\":{\"uri\":");
    sh_append_json_quoted(pbuf, uri[..]);
    pbuf.append("},\"position\":{\"line\":");
    sh_append_i64(pbuf, ln0);
    pbuf.append(",\"character\":");
    sh_append_i64(pbuf, col0);
    if is_refs {
        pbuf.append("},\"context\":{\"includeDeclaration\":true}}");
    } else {
        pbuf.append("}}");
    }
    var jdoc: json::Node[>..] = [];
    var dec:  u8[>..]         = [];
    let root, _ = json::parse(pbuf[..], jdoc, dec);

    var ok = false;
    if is_def { ok = lsp_q_definition(root, res_json); }
    else if is_refs { ok = lsp_q_references(root, res_json); }
    else { ok = lsp_q_hover(root, res_json); }

    if !ok {
        if as_json {
            write_stdout(if is_refs { "[]\n" } else { "null\n" });
            flush_stdout();
        }
        return if is_refs { 0 } else { 1 };
    }

    if as_json {
        res_json.push('\n');
        write_stdout(res_json[..]);
        flush_stdout();
        return 0;
    }

    var rdoc: json::Node[>..] = [];
    var rdec: u8[>..]         = [];
    let rroot, _ = json::parse(res_json[..], rdoc, rdec);
    var txt: u8[>..] = [];
    if is_def {
        ide_format_loc_node(rroot, txt, true);
    } else if is_refs {
        if rroot {
            var c = rroot.first;
            while c {
                ide_format_loc_node(c, txt, true);
                c .= c.next;
            }
        }
    } else {
        let contents = json::member(rroot, "contents");
        let val, _ = json::as_string(json::member(contents, "value"));
        txt.append(val);
        txt.push('\n');
    }
    write_stdout(txt[..]);
    flush_stdout();
    return 0;
}
