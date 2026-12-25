// Pure-K LSP — completion, document formatting, and full JSON-RPC 2.0
// request/notification router (`src/lsp.h` + `src/lsp_features.h`).

import json;
import strutil;
import fsutil;
import .token;
import .builtins;
import .lsp_builtins;
import .lsp_analysis;
import .lsp_workspace;
import .lsp_queries;
import lsp_rpc;
import lsp_features;
import diff;

// ============================================================================
// Completion (`textDocument/completion`)
// ============================================================================

root struct LspCompOut {
    buf:    u8[>..]  = [],
    l_off:  u32[>..] = [],
    l_len:  u32[>..] = [],
    d_off:  u32[>..] = [],
    d_len:  u32[>..] = [],
    dc_off: u32[>..] = [],
    dc_len: u32[>..] = [],
    kind:   u8[>..]  = [],
    group:  u8[>..]  = [],
}

fn lsp_comp_add(c: LspCompOut&, label: const u8[:], kind: u8, group: u8,
                detail: const u8[:], doc: const u8[:]) {
    if label.len == 0 { return; }
    var i: i64 = 0;
    while i < c.l_off.len {
        let o = c.l_off[i] as i64;
        let l = c.l_len[i] as i64;
        if l == label.len && sh_bytes_eq(c.buf[o..(o + l)], label) { return; }
        i += 1;
    }
    let lo = c.buf.len as u32;
    c.buf.append(label);
    let doff = c.buf.len as u32;
    c.buf.append(detail);
    let dcoff = c.buf.len as u32;
    c.buf.append(doc);
    c.l_off.push(lo);
    c.l_len.push(label.len as u32);
    c.d_off.push(doff);
    c.d_len.push(detail.len as u32);
    c.dc_off.push(dcoff);
    c.dc_len.push(doc.len as u32);
    c.kind.push(kind);
    c.group.push(group);
}

fn lsp_comp_write(c: const LspCompOut&, out: u8[>..]&) {
    out.append("{\"isIncomplete\":false,\"items\":[");
    var sbuf: u8[>..] = [];
    var i:    i64     = 0;
    while i < c.l_off.len {
        if i > 0 { out.push(','); }
        let lo = c.l_off[i] as i64;
        let ll = c.l_len[i] as i64;
        let lbl = c.buf[lo..(lo + ll)];
        out.append("{\"label\":");
        sh_append_json_quoted(out, lbl);
        out.append(",\"kind\":");
        format(out, c.kind[i] as i64);
        if c.d_len[i] > 0 {
            let doff = c.d_off[i] as i64;
            let dl = c.d_len[i] as i64;
            out.append(",\"detail\":");
            sh_append_json_quoted(out, c.buf[doff..(doff + dl)]);
        }
        if c.dc_len[i] > 0 {
            let dco = c.dc_off[i] as i64;
            let dcl = c.dc_len[i] as i64;
            out.append(",\"documentation\":{\"kind\":\"markdown\",\"value\":");
            sh_append_json_quoted(out, c.buf[dco..(dco + dcl)]);
            out.push('}');
        }
        sbuf.clear();
        sbuf.push('0' + c.group[i]);
        sbuf.append(lbl);
        out.append(",\"sortText\":");
        sh_append_json_quoted(out, sbuf[..]);
        out.push('}');
        i += 1;
    }
    out.append("]}");
}

fn lsp_comp_add_ns_decls(snap: LspSnap, want_ns: const u8[:], filter_ns: bool,
                         filens: const u8[:], out: LspCompOut&) {
    var qbuf: u8[>..] = [];
    var i:    u32     = 0;
    while i < snap.ns_decls_len {
        let it = g_ls_ns_decls[(snap.ns_decls_off + i) as i64];
        let ins = lsp_str(it.ns);
        if filter_ns {
            if sh_bytes_eq(ins, want_ns) {
                lsp_comp_add(out, lsp_str(it.label), it.kind, 1, lsp_str(it.detail), lsp_str(it.doc));
            }
        } else {
            if ins.len > 0 && !sh_bytes_eq(ins, filens) {
                qbuf.clear();
                qbuf.append(ins);
                qbuf.append("::");
                qbuf.append(lsp_str(it.label));
                lsp_comp_add(out, qbuf[..], it.kind, 1, lsp_str(it.detail), lsp_str(it.doc));
            } else {
                lsp_comp_add(out, lsp_str(it.label), it.kind, 1, lsp_str(it.detail), lsp_str(it.doc));
            }
        }
        i += 1;
    }
}

fn lsp_comp_members(snap: LspSnap, f: LspFile, dotpos: i64, out: LspCompOut&) {
    let text = lsp_str(f.text);
    var objend = dotpos;
    while objend > 0 && (text[objend - 1] == ' ' || text[objend - 1] == '\t') { objend -= 1; }
    var best_mg:    i32 = -1;
    var best_start: u32 = 0;
    var found = false;
    var si: u32 = 0;
    while si < f.spans_len {
        let sp = g_ls_spans[(f.spans_off + si) as i64];
        if sp.start >= objend { break; }
        if sp.end == objend && (!found || sp.start >= best_start) {
            found = true;
            best_start = sp.start;
            best_mg = sp.mem_group;
        }
        si += 1;
    }
    if found && best_mg >= 0 && best_mg < g_ls_type_mems.len {
        let tm = g_ls_type_mems[best_mg as i64];
        var i: u32 = 0;
        while i < tm.items_len {
            let it = g_ls_mem_items[(tm.items_off + i) as i64];
            lsp_comp_add(out, lsp_str(it.label), it.kind, it.group, lsp_str(it.detail), lsp_str(it.doc));
            i += 1;
        }
        return;
    }
    // Fallback when receiver type is unknown: all fields, all methods, all member/property builtins
    var i: u32 = 0;
    while i < snap.all_fields_len {
        let it = g_ls_all_fields[(snap.all_fields_off + i) as i64];
        lsp_comp_add(out, lsp_str(it.label), it.kind, 0, lsp_str(it.detail), lsp_str(it.doc));
        i += 1;
    }
    i = 0;
    while i < snap.all_methods_len {
        let it = g_ls_all_meths[(snap.all_methods_off + i) as i64];
        lsp_comp_add(out, lsp_str(it.label), it.kind, 1, lsp_str(it.detail), lsp_str(it.doc));
        i += 1;
    }
    var dbuf: u8[>..] = [];
    var bk:   i8      = 0;
    while bk < B_COUNT {
        let bm = comp_builtin_meta(bk);
        if (bm.flags & (BF_MEMBER | BF_PROPERTY)) != 0 && (bm.recv & BR_ANY) != 0 {
            dbuf.clear();
            lsp_append_builtin_completion_detail(dbuf, bk);
            lsp_comp_add(out, lsp_builtin_name(bk),
                         if (bm.flags & BF_PROPERTY) != 0 { LCK_PROPERTY } else { LCK_METHOD },
                         2, dbuf[..], lsp_builtin_doc(bk));
        }
        bk += 1;
    }
}

fn lsp_comp_scope(snap: LspSnap, f: LspFile, offset: i64, out: LspCompOut&) {
    // Collect active local bindings inner-first (highest scope_start first)
    var active_idx: i64[>..] = [];
    var active_st:  u32[>..] = [];
    var usens = lsp_str(f.filens);
    var usens_start: u32 = 0;
    var has_usens = false;
    var i: u32 = 0;
    while i < f.scopes_len {
        let idx = (f.scopes_off + i) as i64;
        let sc = g_ls_scopes[idx];
        if sc.scope_start <= offset && offset <= sc.scope_end &&
           sc.avail_from <= offset {
            if sc.label.len == 0 && sc.fn_ns.len > 0 {
                if !has_usens || sc.scope_start >= usens_start {
                    has_usens = true;
                    usens_start = sc.scope_start;
                    usens = lsp_str(sc.fn_ns);
                }
            } else if sc.label.len > 0 {
                active_idx.push(idx);
                active_st.push(sc.scope_start);
            }
        }
        i += 1;
    }
    var a: i64 = 1;
    while a < active_idx.len {
        let ki = active_idx[a];
        let ks = active_st[a];
        var b = a - 1;
        while b >= 0 && active_st[b] < ks {
            active_idx[b + 1] = active_idx[b];
            active_st[b + 1] = active_st[b];
            b -= 1;
        }
        active_idx[b + 1] = ki;
        active_st[b + 1] = ks;
        a += 1;
    }
    var ai: i64 = 0;
    while ai < active_idx.len {
        let sc = g_ls_scopes[active_idx[ai]];
        lsp_comp_add(out, lsp_str(sc.label), sc.kind, 0, lsp_str(sc.detail), lsp_str(sc.doc));
        ai += 1;
    }

    // Namespace declarations
    lsp_comp_add_ns_decls(snap, "", false, usens, out);

    // Non-property builtins
    var dbuf: u8[>..] = [];
    var bk:   i8      = 0;
    while bk < B_COUNT {
        let bm = comp_builtin_meta(bk);
        if (bm.flags & BF_PROPERTY) == 0 {
            dbuf.clear();
            lsp_append_builtin_completion_detail(dbuf, bk);
            lsp_comp_add(out, lsp_builtin_name(bk), LCK_FUNCTION, 2, dbuf[..], lsp_builtin_doc(bk));
        }
        bk += 1;
    }

    // Keywords
    var tk: u8 = TK_IMPORT;
    while tk <= TK_TF64 {
        lsp_comp_add(out, tok_name(tk), LCK_KEYWORD, 3, "", "");
        tk += 1;
    }
}

fn lsp_q_completion(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok { return false; }
    let snap = g_ls_snaps[loc.snap_id as i64];
    let f = g_ls_files[loc.f_idx];
    let text = lsp_str(f.text);
    var offset = loc.offset;
    if offset > text.len { offset = text.len; }
    var start = offset;
    while start > 0 && sh_is_ident_cont(text[start - 1]) { start -= 1; }
    var comp = LspCompOut {};
    if start > 0 && text[start - 1] == '.' && !(start > 1 && text[start - 2] == '.') {
        lsp_comp_members(snap, f, start - 1, comp);
    } else if start > 1 && text[start - 1] == ':' && text[start - 2] == ':' {
        let nsend = start - 2;
        var nsstart = nsend;
        while nsstart > 0 && sh_is_ident_cont(text[nsstart - 1]) { nsstart -= 1; }
        var nsname = text[nsstart..nsend];
        var ai: u32 = 0;
        while ai < snap.ns_aliases_len {
            let na = g_ls_ns_aliases[(snap.ns_aliases_off + ai) as i64];
            if na.fileidx == loc.fileidx && lsp_str_eq(na.alias, nsname) {
                nsname = lsp_str(na.target);
                break;
            }
            ai += 1;
        }
        lsp_comp_add_ns_decls(snap, nsname, true, "", comp);
    } else {
        lsp_comp_scope(snap, f, offset, comp);
    }
    lsp_comp_write(comp, out);
    return true;
}

// ============================================================================
// Document Formatting (`textDocument/formatting`)
// ============================================================================

fn lsp_parse_i64_field(buf: const u8[:], pos: i64&) -> i64 {
    var v: i64 = 0;
    while pos < buf.len && buf[pos] != 0 {
        let c = buf[pos];
        if c >= '0' && c <= '9' { v = v * 10 + (c - '0'); }
        pos += 1;
    }
    if pos < buf.len && buf[pos] == 0 { pos += 1; }
    return v;
}

fn lsp_write_pos_raw(out: u8[>..]&, text: const u8[:], starts: const i64[:], offset_in: i64) {
    var off = offset_in;
    if off < 0 { off = 0; }
    if off > text.len { off = text.len; }
    let line = sh_lsp_line_of(starts, off);
    let ls, le = sh_lsp_line_bounds(text, starts, line);
    let ch = sh_lsp_protocol_col(text[ls..le], off - ls, g_lw_utf8);
    out.append("{\"line\":");
    format(out, line);
    out.append(",\"character\":");
    format(out, ch);
    out.push('}');
}

// Returns: 0=null (not open or parse error), 1=edits in out, 2=internal error in err_out
fn lsp_q_formatting(params: json::Node?, out: u8[>..]&, err_out: u8[>..]&) -> i32 {
    let td = json::member(params, "textDocument");
    let uri, ok_u = json::as_string(json::member(td, "uri"));
    if !ok_u || uri.len == 0 { return 0; }
    var rawp: u8[>..] = [];
    sh_lsp_path_of_uri(uri, rawp);
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(rawp[..], canon, key);
    let di = lsp_ws_find_doc(key[..]);
    if di < 0 { return 0; }
    let doc = g_lw_docs[di];
    var text_copy: u8[>..] = [];
    text_copy.append(lsp_ws_doc_str(doc.text_off, doc.text_len));
    var fmt_out: u8[>..] = [];
    var fmt_err: u8[>..] = [];
    let rc = lsp_format_source(text_copy[..], fmt_out, fmt_err);
    if rc == 0 { return 0; }
    if rc == 2 {
        err_out.append("internal error formatting ");
        err_out.append(lsp_ws_doc_str(doc.path_off, doc.path_len));
        err_out.append(": ");
        err_out.append(fmt_err[..]);
        return 2;
    }

    let bom: i64 = if text_copy.len >= 3 && text_copy[0] == 0xEF && text_copy[1] == 0xBB && text_copy[2] == 0xBF { 3 } else { 0 };
    var starts: i64[>..] = [];
    sh_lsp_build_linestarts(text_copy[..], starts);
    var diff_buf: u8[>..] = [];
    sh_line_changes(diff_buf, text_copy[bom..text_copy.len], fmt_out[..], 2000);

    var pos: i64 = 0;
    let cnt = lsp_parse_i64_field(diff_buf[..], pos);
    out.push('[');
    var i: i64 = 0;
    while i < cnt {
        if i > 0 { out.push(','); }
        let cs = lsp_parse_i64_field(diff_buf[..], pos);
        let ce = lsp_parse_i64_field(diff_buf[..], pos);
        let tlen = lsp_parse_i64_field(diff_buf[..], pos);
        let ntxt = if pos + tlen <= diff_buf.len { diff_buf[pos..(pos + tlen)] } else { "" };
        pos += tlen;
        out.append("{\"range\":{\"start\":");
        lsp_write_pos_raw(out, text_copy[..], starts[..], if cs > 0 { cs + bom } else { 0 });
        out.append(",\"end\":");
        lsp_write_pos_raw(out, text_copy[..], starts[..], ce + bom);
        out.append("},\"newText\":");
        sh_append_json_quoted(out, ntxt);
        out.push('}');
        i += 1;
    }
    out.push(']');
    return 1;
}

// ============================================================================
// JSON-RPC 2.0 Message Router (`Server::Handle`)
// ============================================================================

fn lsp_respond_raw(id_raw: const u8[:], res_raw: const u8[:], has_res: bool) {
    var out: u8[>..] = [];
    out.append("{\"jsonrpc\":\"2.0\",\"id\":");
    out.append(id_raw);
    out.append(",\"result\":");
    if has_res { out.append(res_raw); } else { out.append("null"); }
    out.push('}');
    lsp_host_send(out[..]);
}

fn lsp_respond_err(id_raw: const u8[:], code: i64, msg: const u8[:], data_raw: const u8[:]) {
    var out: u8[>..] = [];
    out.append("{\"jsonrpc\":\"2.0\",\"id\":");
    out.append(id_raw);
    out.append(",\"error\":{\"code\":");
    format(out, code);
    out.append(",\"message\":");
    sh_append_json_quoted(out, msg);
    if data_raw.len > 0 {
        out.append(",\"data\":");
        out.append(data_raw);
    }
    out.append("}}");
    lsp_host_send(out[..]);
}

fn lsp_asks_about_docs(method: const u8[:]) -> bool {
    if !sh_starts_with(method, "textDocument/") && !sh_starts_with(method, "callHierarchy/") &&
       !sh_bytes_eq(method, "workspace/symbol") {
        return false;
    }
    if sh_bytes_eq(method, "textDocument/formatting") { return false; }
    if sh_starts_with(method, "textDocument/codeLens") { return (g_lw_refreshes & 1) == 0; }
    if sh_starts_with(method, "textDocument/semanticTokens") { return (g_lw_refreshes & 2) == 0; }
    if sh_starts_with(method, "textDocument/inlayHint") { return (g_lw_refreshes & 4) == 0; }
    return true;
}

// Code Actions (`textDocument/codeAction`): machine-applicable Quick Fixes
fn lsp_q_code_action(params: json::Node?, out: u8[>..]&) -> bool {
    let td = json::member(params, "textDocument");
    let uri, ok_u = json::as_string(json::member(td, "uri"));
    if !ok_u || uri.len == 0 {
        out.append("[]");
        return true;
    }
    let loc = lsp_locate(params, false);
    let canon_uri = if loc.ok { lsp_str(g_ls_files[loc.f_idx].uri) } else { uri };
    let rng = json::member(params, "range");
    let sline_i, ok_s = json::as_i64(json::member(json::member(rng, "start"), "line"));
    let eline_i, ok_e = json::as_i64(json::member(json::member(rng, "end"), "line"));
    let r_start = if ok_s { sline_i } else { 0 };
    let r_end = if ok_e { eline_i } else { r_start };

    out.push('[');
    var count: i64 = 0;
    var i:     i64 = 0;
    while i < g_lw_fixes.len {
        let fx = g_lw_fixes[i];
        let furi = lsp_ws_fix_str(fx.uri_off, fx.uri_len);
        let dln0: i64 = if fx.diag_line > 0 { (fx.diag_line as i64) - 1 } else { 0 };
        let same_doc = sh_bytes_eq(furi, canon_uri) || sh_bytes_eq(furi, uri);
        if same_doc && dln0 >= r_start && dln0 <= r_end {
            let sln0:  i64 = if fx.line > 0 { (fx.line as i64) - 1 } else { 0 };
            let scol0: i64 = if fx.col > 0 { (fx.col as i64) - 1 } else { 0 };
            let eln0:  i64 = if fx.end_line > 0 { (fx.end_line as i64) - 1 } else { sln0 };
            let ecol0: i64 = if fx.end_col > 0 { (fx.end_col as i64) - 1 } else { scol0 };
            let edit_uri = if sh_bytes_eq(furi, canon_uri) { uri } else { furi };
            if count > 0 { out.push(','); }
            out.append("{\"title\":");
            sh_append_json_quoted(out, lsp_ws_fix_str(fx.title_off, fx.title_len));
            out.append(",\"kind\":\"quickfix\",\"isPreferred\":true,\"edit\":{\"changes\":{");
            sh_append_json_quoted(out, edit_uri);
            out.append(":[{\"range\":{\"start\":{\"line\":");
            sh_append_i64(out, sln0);
            out.append(",\"character\":");
            sh_append_i64(out, scol0);
            out.append("},\"end\":{\"line\":");
            sh_append_i64(out, eln0);
            out.append(",\"character\":");
            sh_append_i64(out, ecol0);
            out.append("}},\"newText\":");
            sh_append_json_quoted(out, lsp_ws_fix_str(fx.repl_off, fx.repl_len));
            out.append("}]}}}");
            count += 1;
        }
        i += 1;
    }
    out.push(']');
    return true;
}

fn lsp_handle_message(raw_json: const u8[:], is_cancelled: bool) -> bool {
    // Single JSON parse (eliminates redundant lsp_msg_needs_settle re-parse).
    var raw_buf: u8[>..] = [];
    raw_buf.append(raw_json);
    var doc:     json::Node[>..] = [];
    var decoded: u8[>..]         = [];
    let root, perr = json::parse(raw_buf[..], doc, decoded);
    guard root else { return true; }

    let method_s, ok_m = json::as_string(json::member(root, "method"));
    if !ok_m || method_s.len == 0 { return true; }
    var m_buf: u8[>..] = [];
    m_buf.append(method_s);
    let method = m_buf[..];

    var id_raw: u8[>..] = [];
    let id_node = json::member(root, "id");
    if id_node {
        let id_i, ok_i = json::as_i64(id_node);
        if ok_i {
            format(id_raw, id_i);
        } else {
            let id_s, ok_s = json::as_string(id_node);
            if ok_s { sh_append_json_quoted(id_raw, id_s); }
        }
    }
    let has_id = id_raw.len > 0;

    if !is_cancelled && id_node && lsp_asks_about_docs(method) {
        lsp_ws_settle();
    }

    if has_id && is_cancelled {
        lsp_respond_err(id_raw[..], -32800, "the request was cancelled", "");
        return true;
    }

    let params = json::member(root, "params");

    if sh_bytes_eq(method, "initialize") {
        let opts = json::member(params, "initializationOptions");
        lsp_ws_configure(opts);
        let cmds = json::member(opts, "commands");
        if cmds {
            var c = cmds.first;
            while c {
                let cs, ok_c = json::as_string(c);
                if ok_c { lsp_ws_add_cmd(cs); }
                c .= c.next;
            }
        }
        let caps = json::member(params, "capabilities");
        let gcaps = json::member(caps, "general");
        let encs = json::member(gcaps, "positionEncodings");
        g_lw_utf8 = false;
        if encs {
            var e = encs.first;
            while e {
                let es, ok_e = json::as_string(e);
                if ok_e && sh_bytes_eq(es, "utf-8") { g_lw_utf8 = true; }
                e .= e.next;
            }
        }
        let wcaps = json::member(caps, "workspace");
        g_lw_refreshes = 0;
        let r0, _ = json::as_bool(json::member(json::member(wcaps, "codeLens"), "refreshSupport"));
        if r0 { g_lw_refreshes = g_lw_refreshes | 1; }
        let r1, _ = json::as_bool(json::member(json::member(wcaps, "semanticTokens"), "refreshSupport"));
        if r1 { g_lw_refreshes = g_lw_refreshes | 2; }
        let r2, _ = json::as_bool(json::member(json::member(wcaps, "inlayHint"), "refreshSupport"));
        if r2 { g_lw_refreshes = g_lw_refreshes | 4; }

        var exp_raw: u8[>..] = [];
        let _ = lsp_host_ext_call(0, "", "", exp_raw);
        var res: u8[>..] = [];
        sh_lsp_capabilities_json(g_lw_utf8, g_lw_runtime_ver[..], exp_raw[..], res);
        if has_id { lsp_respond_raw(id_raw[..], res[..], true); }
        return true;
    }
    if sh_bytes_eq(method, "shutdown") {
        g_lw_shutdown = true;
        if has_id { lsp_respond_raw(id_raw[..], "", false); }
        return true;
    }
    if sh_bytes_eq(method, "exit") {
        return false;
    }
    if sh_bytes_eq(method, "textDocument/didOpen") {
        let td = json::member(params, "textDocument");
        if td {
            let u, _ = json::as_string(json::member(td, "uri"));
            let t, _ = json::as_string(json::member(td, "text"));
            lsp_ws_open(u, t);
        }
        return true;
    }
    if sh_bytes_eq(method, "textDocument/didChange") {
        let td = json::member(params, "textDocument");
        let ch = json::member(params, "contentChanges");
        if td && ch {
            let u, _ = json::as_string(json::member(td, "uri"));
            lsp_ws_change_edits(u, ch);
        }
        return true;
    }
    if sh_bytes_eq(method, "textDocument/didClose") {
        let td = json::member(params, "textDocument");
        if td {
            let u, _ = json::as_string(json::member(td, "uri"));
            lsp_ws_close(u);
        }
        return true;
    }
    if sh_bytes_eq(method, "workspace/didChangeConfiguration") {
        let st = json::member(params, "settings");
        lsp_ws_configure(json::member(st, "klang"));
        return true;
    }
    if sh_bytes_eq(method, "workspace/didChangeWatchedFiles") {
        let ch = json::member(params, "changes");
        if ch {
            var c = ch.first;
            while c {
                let u, _ = json::as_string(json::member(c, "uri"));
                var rawp: u8[>..] = [];
                sh_lsp_path_of_uri(u, rawp);
                var canon: u8[>..] = [];
                var key:   u8[>..] = [];
                lsp_host_canon_and_key(rawp[..], canon, key);
                if lsp_ws_find_doc(key[..]) < 0 { lsp_ws_touch(key[..]); }
                c .= c.next;
            }
        }
        return true;
    }

    if !has_id { return true; }

    var res: u8[>..] = [];
    if sh_bytes_eq(method, "textDocument/hover") {
        let ok = lsp_q_hover(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/definition") {
        let ok = lsp_q_definition(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/documentSymbol") {
        let ok = lsp_q_document_symbols(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "workspace/symbol") {
        let ok = lsp_q_workspace_symbols(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/semanticTokens/full") {
        let ok = lsp_q_semantic_tokens(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/signatureHelp") {
        let ok = lsp_q_signature_help(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/completion") {
        let ok = lsp_q_completion(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/references") {
        let ok = lsp_q_references(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/rename") {
        var rerr: u8[>..] = [];
        if lsp_q_rename(params, res, rerr) {
            lsp_respond_raw(id_raw[..], res[..], true);
        } else {
            lsp_respond_err(id_raw[..], -32803, rerr[..], "");
        }
    } else if sh_bytes_eq(method, "textDocument/prepareCallHierarchy") {
        let ok = lsp_q_prepare_call_hierarchy(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "callHierarchy/incomingCalls") {
        let ok = lsp_q_incoming_calls(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "callHierarchy/outgoingCalls") {
        let ok = lsp_q_outgoing_calls(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/inlayHint") {
        let ok = lsp_q_inlay_hints(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/foldingRange") {
        let ok = lsp_q_folding_ranges(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/selectionRange") {
        let ok = lsp_q_selection_ranges(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/codeLens") {
        let ok = lsp_q_code_lenses(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/codeAction") {
        let ok = lsp_q_code_action(params, res);
        lsp_respond_raw(id_raw[..], res[..], ok);
    } else if sh_bytes_eq(method, "textDocument/formatting") {
        var ferr: u8[>..] = [];
        let frc = lsp_q_formatting(params, res, ferr);
        if frc == 2 { lsp_respond_err(id_raw[..], -32603, ferr[..], ""); }
        else { lsp_respond_raw(id_raw[..], res[..], frc == 1); }
    } else if has_id {
        var ebuf: u8[>..] = [];
        let erc = lsp_host_ext_call(1, method, raw_buf[..], ebuf);
        if erc != 0 {
            if (erc & 4) != 0 {
                var ri: i64 = 0;
                while ri < g_lw_roots.len { lsp_ws_dirty(ri, 0); ri += 1; }
            }
            let kind = erc & 3;
            if kind == 1 {
                lsp_respond_raw(id_raw[..], ebuf[..], ebuf.len > 0);
            } else if kind == 2 {
                // Reply format: `code\0msg\0data`
                var p0: i64 = 0;
                let ec = lsp_parse_i64_field(ebuf[..], p0);
                let n1 = sh_find_byte(ebuf[..], p0, 0);
                let emsg = if n1 >= 0 { ebuf[p0..n1] } else { ebuf[p0..ebuf.len] };
                let edata = if n1 >= 0 && n1 + 1 < ebuf.len { ebuf[(n1 + 1)..ebuf.len] } else { "" };
                lsp_respond_err(id_raw[..], -ec, emsg, edata);
            } else {
                lsp_respond_raw(id_raw[..], "", false);
            }
        } else {
            var umsg: u8[>..] = [];
            umsg.append("k lsp does not handle ");
            umsg.append(method);
            lsp_respond_err(id_raw[..], -32601, umsg[..], "");
        }
    }
    return true;
}

fn sh_run_lsp_loop(exe: const u8[:], stdlib_arg: const u8[:], runtime_ver: const u8[:],
                   extra_sdirs_nul: const u8[:]) -> i64 {
    g_lsp_capture_mode = false;
    g_lsp_captured_nul.clear();
    g_lsp_exe.clear(); g_lsp_exe.append(exe);
    g_lsp_extra_sdirs.clear(); g_lsp_extra_sdirs.append(extra_sdirs_nul);

    var sdirs_nul: u8[>..] = [];
    lsp_host_stdlib_dirs(stdlib_arg, sdirs_nul);
    lsp_ws_reset(sdirs_nul[..], runtime_ver);

    klang_sh_host_set_binary_stdio();
    lsp_io_start();
    var body: u8[>..] = [];
    while true {
        let wait_ms = lsp_ws_next_due_ms();
        let rc = lsp_io_pop(wait_ms, body);
        if rc < 0 { break; }
        if rc == 0 {
            lsp_io_clear_cancel();
            let _ = lsp_ws_analyze_due();
            continue;
        }
        if !lsp_handle_message(body[..], rc == 2) { break; }
    }
    lsp_host_set_cancel_active(0);
    if g_lw_shutdown { 0 } else { 1 }
}
