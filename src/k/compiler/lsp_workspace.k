// Pure-K LSP — workspace state, document overlays, incremental splice,
// multi-root scheduling, diagnostics publishing, and pure-K document formatting
// (`src/lsp_workspace.h` + `src/format.h`).

import json;
import strutil;
import .token;
import .lexer;
import .ast;
import .parser;
import .dump;
import .program;
import .derive_lower;
import .fails_lower;
import .resolve;
import .clone;
import .tc_state;
import .tc_check;
import .opt;
import .bce;
import .lsp_analysis;
import .lsp_finalize;
import lsp_rpc;
import lsp_features;
import format;
import diff;
import packages;
import project_graph;

const LSP_DEBOUNCE_MS: i64 = 150;

struct LspOpenDoc {
    alive:    bool = false,
    key_off:  u32  = 0,
    key_len:  u32  = 0,
    path_off: u32  = 0,
    path_len: u32  = 0,
    text_off: u32  = 0,
    text_len: u32  = 0,
}

struct LspPubDiag {
    uri_off:  u32 = 0,
    uri_len:  u32 = 0,
    json_off: u32 = 0,
    json_len: u32 = 0,
    key_len:  u32 = 0,
    root_id:  i32 = -1,
}

struct LspPubFix {
    uri_off:   u32 = 0,
    uri_len:   u32 = 0,
    title_off: u32 = 0,
    title_len: u32 = 0,
    repl_off:  u32 = 0,
    repl_len:  u32 = 0,
    diag_line: u32 = 0,
    line:      u32 = 0,
    col:       u32 = 0,
    end_line:  u32 = 0,
    end_col:   u32 = 0,
    root_id:   i32 = -1,
}

struct LspRootFile {
    root_id: i32 = -1,
    key_off: u32 = 0,
    key_len: u32 = 0,
}

struct LspRoot {
    id:         i32  = 0,
    path_off:   u32  = 0,
    path_len:   u32  = 0,
    key_off:    u32  = 0,
    key_len:    u32  = 0,
    configured: bool = false,
    snap_id:    i32  = -1,
    dirty:      bool = true,
    due_ms:     i64  = 0,
}

// Workspace global state
var g_lw_utf8:         bool              = false;
var g_lw_shutdown:     bool              = false;
var g_lw_next_root_id: i32               = 1;
var g_lw_next_req_id:  i64               = 0;
var g_lw_stdlib_nul:   u8[>..<]          = [];
var g_lw_runtime_ver:  u8[>..<]          = [];
var g_lw_refreshes:    u8                = 0; // bit0=codeLens, bit1=semanticTokens, bit2=inlayHint
var g_lw_headless:     bool              = false;
var g_lw_client_cmds:  u8[>..<]          = []; // NUL-delimited client command names
var g_lw_doc_buf:      u8[>..<]          = [];
var g_lw_docs:         LspOpenDoc[>..<]  = [];
var g_lw_str_buf:      u8[>..<]          = [];
var g_lw_roots:        LspRoot[>..<]     = [];
var g_lw_rfiles:       LspRootFile[>..<] = [];
var g_lw_pub_buf:      u8[>..<]          = [];
var g_lw_pubs:         LspPubDiag[>..<]  = [];
var g_lw_fix_buf:      u8[>..<]          = [];
var g_lw_fixes:        LspPubFix[>..<]   = [];

fn lsp_ws_fix_str(off: u32, len: u32) -> const u8[:] {
    return g_lw_fix_buf[(off as i64)..((off + len) as i64)];
}

fn lsp_ws_reset(stdlib_nul: const u8[:], runtime_ver: const u8[:]) {
    lsp_pools_clear_all();
    lsp_build_reset();
    g_lw_utf8 = false;
    g_lw_shutdown = false;
    g_lw_next_root_id = 1;
    g_lw_next_req_id = 0;
    g_lw_stdlib_nul.clear();
    g_lw_stdlib_nul.append(stdlib_nul);
    g_lw_runtime_ver.clear();
    g_lw_runtime_ver.append(runtime_ver);
    g_lw_refreshes = 0;
    g_lw_headless = false;
    g_lw_client_cmds.clear();
    g_lw_doc_buf.clear();
    g_lw_docs.clear();
    g_lw_str_buf.clear();
    g_lw_roots.clear();
    g_lw_rfiles.clear();
    g_lw_pub_buf.clear();
    g_lw_pubs.clear();
}

fn lsp_ws_has_cmd(cmd: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < g_lw_client_cmds.len {
        var end = sh_find_byte(g_lw_client_cmds[..], pos, 0);
        if end < 0 { end = g_lw_client_cmds.len; }
        if end - pos == cmd.len && sh_bytes_eq(g_lw_client_cmds[pos..end], cmd) { return true; }
        pos = end + 1;
    }
    return false;
}

fn lsp_ws_add_cmd(cmd: const u8[:]) {
    if cmd.len == 0 || lsp_ws_has_cmd(cmd) { return; }
    g_lw_client_cmds.append(cmd);
    g_lw_client_cmds.push(0);
}

fn lsp_ws_str_add(s: const u8[:]) -> u32, u32 {
    let o = g_lw_str_buf.len as u32;
    g_lw_str_buf.append(s);
    return o, s.len as u32;
}

fn lsp_ws_str(off: u32, len: u32) -> const u8[:] {
    if len == 0 { return ""; }
    return g_lw_str_buf[(off as i64)..((off + len) as i64)];
}

fn lsp_ws_doc_str(off: u32, len: u32) -> const u8[:] {
    if len == 0 { return ""; }
    return g_lw_doc_buf[(off as i64)..((off + len) as i64)];
}

fn lsp_ws_find_doc(key: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < g_lw_docs.len {
        let d = g_lw_docs[i];
        if d.alive && d.key_len == key.len && sh_bytes_eq(lsp_ws_doc_str(d.key_off, d.key_len), key) {
            return i;
        }
        i += 1;
    }
    return -1;
}

fn lsp_ws_compact_docs() {
    if g_lw_doc_buf.len < 2097152 { return; }
    var nb: u8[>..] = [];
    var i:  i64     = 0;
    while i < g_lw_docs.len {
        if g_lw_docs[i].alive {
            let d = g_lw_docs[i];
            let ko = nb.len as u32;
            nb.append(lsp_ws_doc_str(d.key_off, d.key_len));
            let po = nb.len as u32;
            nb.append(lsp_ws_doc_str(d.path_off, d.path_len));
            let to = nb.len as u32;
            nb.append(lsp_ws_doc_str(d.text_off, d.text_len));
            g_lw_docs[i].key_off = ko;
            g_lw_docs[i].path_off = po;
            g_lw_docs[i].text_off = to;
        }
        i += 1;
    }
    g_lw_doc_buf.clear();
    g_lw_doc_buf.append(nb[..]);
}

fn lsp_ws_set_doc(key: const u8[:], canon_path: const u8[:], text: const u8[:]) {
    let idx = lsp_ws_find_doc(key);
    let ko = g_lw_doc_buf.len as u32;
    g_lw_doc_buf.append(key);
    let po = g_lw_doc_buf.len as u32;
    g_lw_doc_buf.append(canon_path);
    let to = g_lw_doc_buf.len as u32;
    g_lw_doc_buf.append(text);
    let rec = LspOpenDoc {
        alive:    true,
        key_off:  ko,
        key_len:  key.len as u32,
        path_off: po,
        path_len: canon_path.len as u32,
        text_off: to,
        text_len: text.len as u32,
    };
    if idx >= 0 { g_lw_docs[idx] = rec; } else { g_lw_docs.push(rec); }
    lsp_ws_compact_docs();
}

fn lsp_ws_find_root(key: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < g_lw_roots.len {
        let r = g_lw_roots[i];
        if r.key_len == key.len && sh_bytes_eq(lsp_ws_str(r.key_off, r.key_len), key) {
            return i;
        }
        i += 1;
    }
    return -1;
}

fn lsp_ws_root_reaches(ri: i64, key: const u8[:]) -> bool {
    let r = g_lw_roots[ri];
    if r.key_len == key.len && sh_bytes_eq(lsp_ws_str(r.key_off, r.key_len), key) { return true; }
    var i: i64 = 0;
    while i < g_lw_rfiles.len {
        let rf = g_lw_rfiles[i];
        if rf.root_id == r.id && rf.key_len == key.len &&
           sh_bytes_eq(lsp_ws_str(rf.key_off, rf.key_len), key) {
            return true;
        }
        i += 1;
    }
    return false;
}

fn lsp_ws_any_reaches(key: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < g_lw_roots.len {
        if lsp_ws_root_reaches(i, key) { return true; }
        i += 1;
    }
    return false;
}

fn lsp_ws_dirty(ri: i64, delay_ms: i64) {
    g_lw_roots[ri].dirty = true;
    g_lw_roots[ri].due_ms = lsp_host_now_ms() + delay_ms;
}

fn lsp_ws_add_root(path: const u8[:], configured: bool) -> i64 {
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(path, canon, key);
    let po, pl = lsp_ws_str_add(canon[..]);
    let ko, kl = lsp_ws_str_add(key[..]);
    let rid = g_lw_next_root_id;
    g_lw_next_root_id += 1;
    let idx = g_lw_roots.len;
    g_lw_roots.push(LspRoot {
        id:         rid,
        path_off:   po,
        path_len:   pl,
        key_off:    ko,
        key_len:    kl,
        configured: configured,
        snap_id:    -1,
        dirty:      true,
        due_ms:     lsp_host_now_ms(),
    });
    return idx;
}

fn lsp_ws_pub_str(off: u32, len: u32) -> const u8[:] {
    if len == 0 { return ""; }
    return g_lw_pub_buf[(off as i64)..((off + len) as i64)];
}

fn lsp_ws_publish_uri(uri: const u8[:]) {
    if g_lw_headless { return; }
    var out: u8[>..] = [];
    out.append("{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":");
    sh_append_json_quoted(out, uri);
    out.append(",\"diagnostics\":[");
    var seen_off: u32[>..] = [];
    var seen_len: u32[>..] = [];
    var first = true;
    var ri: i64 = 0;
    while ri < g_lw_roots.len {
        let rid = g_lw_roots[ri].id;
        var pi: i64 = 0;
        while pi < g_lw_pubs.len {
            let pd = g_lw_pubs[pi];
            if pd.root_id == rid && pd.json_len > 0 && pd.uri_len == uri.len &&
               sh_bytes_eq(lsp_ws_pub_str(pd.uri_off, pd.uri_len), uri) {
                let dkey = lsp_ws_pub_str(pd.json_off, pd.key_len);
                var dup = false;
                var si: i64 = 0;
                while si < seen_off.len {
                    if seen_len[si] == dkey.len &&
                       sh_bytes_eq(lsp_ws_pub_str(seen_off[si], seen_len[si]), dkey) {
                        dup = true;
                        break;
                    }
                    si += 1;
                }
                if !dup {
                    seen_off.push(pd.json_off);
                    seen_len.push(pd.key_len);
                    if !first { out.push(','); }
                    first = false;
                    out.append(lsp_ws_pub_str(pd.json_off, pd.json_len));
                }
            }
            pi += 1;
        }
        ri += 1;
    }
    out.append("]}}");
    lsp_host_send(out[..]);
}

fn lsp_ws_remove_root(ri: i64) {
    if ri < 0 || ri >= g_lw_roots.len { return; }
    let rid = g_lw_roots[ri].id;
    let old_snap = g_lw_roots[ri].snap_id;
    if old_snap >= 0 && old_snap < g_ls_snaps.len { g_ls_snaps[old_snap as i64].alive = false; }

    // Collect URIs published by this root before removing
    var old_u_off: u32[>..] = [];
    var old_u_len: u32[>..] = [];
    var pi:        i64      = 0;
    while pi < g_lw_pubs.len {
        if g_lw_pubs[pi].root_id == rid {
            let u = lsp_ws_pub_str(g_lw_pubs[pi].uri_off, g_lw_pubs[pi].uri_len);
            var dup = false;
            var j: i64 = 0;
            while j < old_u_off.len {
                if old_u_len[j] == u.len && sh_bytes_eq(lsp_ws_pub_str(old_u_off[j], old_u_len[j]), u) {
                    dup = true;
                    break;
                }
                j += 1;
            }
            if !dup {
                old_u_off.push(g_lw_pubs[pi].uri_off);
                old_u_len.push(g_lw_pubs[pi].uri_len);
            }
        }
        pi += 1;
    }

    // Remove root entry (preserving order)
    var k = ri;
    while k + 1 < g_lw_roots.len {
        g_lw_roots[k] = g_lw_roots[k + 1];
        k += 1;
    }
    g_lw_roots.pop();

    // Remove root files
    var wi: i64 = 0;
    var i:  i64 = 0;
    while i < g_lw_rfiles.len {
        if g_lw_rfiles[i].root_id != rid {
            if wi != i { g_lw_rfiles[wi] = g_lw_rfiles[i]; }
            wi += 1;
        }
        i += 1;
    }
    if g_lw_rfiles.len > wi { g_lw_rfiles.pop_n(g_lw_rfiles.len - wi); }

    // Re-publish affected URIs so editor clears stale diagnostics
    var ui: i64 = 0;
    while ui < old_u_off.len {
        var ucopy: u8[>..] = [];
        ucopy.append(lsp_ws_pub_str(old_u_off[ui], old_u_len[ui]));
        lsp_ws_publish_uri(ucopy[..]);
        ui += 1;
    }

    // Remove published records of gone root
    wi = 0;
    i = 0;
    while i < g_lw_pubs.len {
        if g_lw_pubs[i].root_id != rid {
            if wi != i { g_lw_pubs[wi] = g_lw_pubs[i]; }
            wi += 1;
        }
        i += 1;
    }
    if g_lw_pubs.len > wi { g_lw_pubs.pop_n(g_lw_pubs.len - wi); }
    if g_lw_roots.len == 0 { lsp_pools_clear_all(); }
}

fn lsp_ws_root_open_files() {
    var i: i64 = 0;
    while i < g_lw_docs.len {
        if g_lw_docs[i].alive {
            let d = g_lw_docs[i];
            if !lsp_ws_any_reaches(lsp_ws_doc_str(d.key_off, d.key_len)) {
                var pcopy: u8[>..] = [];
                pcopy.append(lsp_ws_doc_str(d.path_off, d.path_len));
                let _ = lsp_ws_add_root(pcopy[..], false);
            }
        }
        i += 1;
    }
}

fn lsp_ws_prune_unreached() {
    var i: i64 = 0;
    while i < g_lw_roots.len {
        let r = g_lw_roots[i];
        let rkey = lsp_ws_str(r.key_off, r.key_len);
        var reached = false;
        var j: i64 = 0;
        while j < g_lw_roots.len {
            if j != i && lsp_ws_root_reaches(j, rkey) { reached = true; break; }
            j += 1;
        }
        if !r.configured && (reached || lsp_ws_find_doc(rkey) < 0) {
            lsp_ws_remove_root(i);
        } else {
            i += 1;
        }
    }
    lsp_ws_root_open_files();
}

fn lsp_ws_touch(key: const u8[:]) {
    var i: i64 = 0;
    while i < g_lw_roots.len {
        if lsp_ws_root_reaches(i, key) { lsp_ws_dirty(i, LSP_DEBOUNCE_MS); }
        i += 1;
    }
    lsp_ws_root_open_files();
}

fn lsp_ws_open(uri: const u8[:], text: const u8[:]) {
    var rawp: u8[>..] = [];
    sh_lsp_path_of_uri(uri, rawp);
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(rawp[..], canon, key);
    lsp_ws_set_doc(key[..], canon[..], text);
    lsp_ws_touch(key[..]);
}

fn lsp_ws_splice(text: const u8[:], sl: i64, sc: i64, el: i64, ec: i64, repl: const u8[:], out: u8[>..]&) {
    var starts: i64[>..] = [];
    sh_lsp_build_linestarts(text, starts);
    var from = lsp_offset_of_pos(text, starts[..], sl, sc, g_lw_utf8);
    var to = lsp_offset_of_pos(text, starts[..], el, ec, g_lw_utf8);
    if from < 0 { from = 0; }
    if from > text.len { from = text.len; }
    if to < from { to = from; }
    if to > text.len { to = text.len; }
    out.clear();
    out.append(text[0..from]);
    out.append(repl);
    out.append(text[to..text.len]);
}

fn lsp_ws_change_edits(uri: const u8[:], changes: json::Node?) {
    guard changes else { return; }
    var rawp: u8[>..] = [];
    sh_lsp_path_of_uri(uri, rawp);
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(rawp[..], canon, key);
    let di = lsp_ws_find_doc(key[..]);
    if di < 0 { return; }
    var cur: u8[>..] = [];
    cur.append(lsp_ws_doc_str(g_lw_docs[di].text_off, g_lw_docs[di].text_len));
    var next_buf: u8[>..] = [];
    var c = changes.first;
    var any = false;
    while c {
        any = true;
        let repl, _ = json::as_string(json::member(c, "text"));
        let rng = json::member(c, "range");
        if rng {
            let st = json::member(rng, "start");
            let en = json::member(rng, "end");
            let sl, _ = json::as_i64(json::member(st, "line"));
            let sc, _ = json::as_i64(json::member(st, "character"));
            let el, _ = json::as_i64(json::member(en, "line"));
            let ec, _ = json::as_i64(json::member(en, "character"));
            lsp_ws_splice(cur[..], sl, sc, el, ec, repl, next_buf);
            cur.clear();
            cur.append(next_buf[..]);
        } else {
            cur.clear();
            cur.append(repl);
        }
        c .= c.next;
    }
    if any {
        lsp_ws_set_doc(key[..], canon[..], cur[..]);
        lsp_ws_touch(key[..]);
    }
}

fn lsp_ws_close(uri: const u8[:]) {
    var rawp: u8[>..] = [];
    sh_lsp_path_of_uri(uri, rawp);
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(rawp[..], canon, key);
    let di = lsp_ws_find_doc(key[..]);
    if di >= 0 { g_lw_docs[di].alive = false; }
    let ri = lsp_ws_find_root(key[..]);
    if ri >= 0 && !g_lw_roots[ri].configured {
        lsp_ws_remove_root(ri);
        lsp_ws_root_open_files();
    } else {
        lsp_ws_touch(key[..]);
    }
}

fn lsp_ws_configure(options: json::Node?) {
    guard options else { return; }
    let lib, ok_lib = json::as_string(json::member(options, "stdlib"));
    if ok_lib && lib.len > 0 {
        var lbuf: u8[>..] = [];
        lsp_host_stdlib_dirs(lib, lbuf);
        g_lw_stdlib_nul.clear();
        g_lw_stdlib_nul.append(lbuf[..]);
    }
    let entries = json::member(options, "entryFiles");
    if entries {
        var keep_buf: u8[>..]  = [];
        var keep_off: u32[>..] = [];
        var keep_len: u32[>..] = [];
        var c = entries.first;
        while c {
            let es, ok_es = json::as_string(c);
            if ok_es && es.len > 0 {
                var canon: u8[>..] = [];
                var key:   u8[>..] = [];
                lsp_host_canon_and_key(es, canon, key);
                keep_off.push(keep_buf.len as u32);
                keep_len.push(key.len as u32);
                keep_buf.append(key[..]);
                let ri = lsp_ws_find_root(key[..]);
                if ri >= 0 { g_lw_roots[ri].configured = true; }
                else { let _ = lsp_ws_add_root(es, true); }
            }
            c .= c.next;
        }
        var ri: i64 = 0;
        while ri < g_lw_roots.len {
            if g_lw_roots[ri].configured {
                let rk = lsp_ws_str(g_lw_roots[ri].key_off, g_lw_roots[ri].key_len);
                var kept = false;
                var ki: i64 = 0;
                while ki < keep_off.len {
                    let ko = keep_off[ki] as i64;
                    let kl = keep_len[ki] as i64;
                    if kl == rk.len && sh_bytes_eq(keep_buf[ko..(ko + kl)], rk) { kept = true; break; }
                    ki += 1;
                }
                if !kept { g_lw_roots[ri].configured = false; }
            }
            ri += 1;
        }
        lsp_ws_prune_unreached();
    }
    var ri: i64 = 0;
    while ri < g_lw_roots.len {
        lsp_ws_dirty(ri, 0);
        ri += 1;
    }
}

// ============================================================================
// Diagnostics Rendering & Publishing
// ============================================================================

fn lsp_ws_write_diag_range(out: u8[>..]&, f: LspFile, line: u32, col: u32, end_line: u32, end_col: u32) {
    let text = lsp_str(f.text);
    let starts = lsp_file_line_starts(f);
    let ln: i64 = if line > 0 { (line as i64) - 1 } else { 0 };
    let ls, le = sh_lsp_line_bounds(text, starts, ln);
    let ltext = text[ls..le];
    var sc: i64 = 0;
    var ec: i64 = 0;
    var eln = ln;
    if col > 0 {
        sc = (col as i64) - 1;
        if sc > ltext.len { sc = ltext.len; }
        if end_line > 0 {
            eln = (end_line as i64) - 1;
            let els, ele = sh_lsp_line_bounds(text, starts, eln);
            let eltext = text[els..ele];
            ec = if end_col > 0 { (end_col as i64) - 1 } else { 0 };
            if ec > eltext.len { ec = eltext.len; }
        } else {
            let nl = sh_lsp_name_length_at(text, ls + sc);
            let step = if nl > 0 { nl } else { 1 };
            ec = sc + step;
            if ec > ltext.len { ec = ltext.len; }
            if ec < sc { ec = sc; }
        }
    } else {
        var fi: i64 = 0;
        while fi < ltext.len && (ltext[fi] == ' ' || ltext[fi] == '\t') { fi += 1; }
        sc = fi;
        ec = ltext.len;
    }
    let els2, ele2 = sh_lsp_line_bounds(text, starts, eln);
    out.append("\"range\":{\"start\":{\"line\":");
    format(out, ln);
    out.append(",\"character\":");
    format(out, sh_lsp_protocol_col(ltext, sc, g_lw_utf8));
    out.append("},\"end\":{\"line\":");
    format(out, eln);
    out.append(",\"character\":");
    format(out, sh_lsp_protocol_col(text[els2..ele2], ec, g_lw_utf8));
    out.append("}}");
}

fn lsp_ws_render_diag(out: u8[>..]&, d: AstDiag, snap: LspSnap, fileidx: i32, source: const u8[:]) -> u32 {
    let f = g_ls_files[(snap.files_off + (fileidx as u32)) as i64];
    out.clear();
    out.push('{');
    if d.fileidx == fileidx {
        lsp_ws_write_diag_range(out, f, d.line, d.col, d.end_line, d.end_col);
    } else {
        lsp_ws_write_diag_range(out, f, 1, 0, 0, 0);
    }
    out.append(",\"severity\":");
    out.push(if d.is_warn { '2' } else { '1' });
    out.append(",\"source\":");
    sh_append_json_quoted(out, source);
    var msg: u8[>..] = [];
    msg.append(ast_str(d.msg));
    var ri: u32 = 0;
    while ri < d.rel_len {
        let rel = g_ast_diag_rels[(d.rel_off + ri) as i64];
        if rel.fileidx < 0 || (rel.fileidx as u32) >= snap.files_len || rel.line == 0 {
            msg.push('\n');
            msg.append(ast_str(rel.msg));
        }
        ri += 1;
    }
    out.append(",\"message\":");
    sh_append_json_quoted(out, msg[..]);
    let key_len = out.len as u32;
    var any_rel = false;
    ri = 0;
    while ri < d.rel_len {
        let rel = g_ast_diag_rels[(d.rel_off + ri) as i64];
        if rel.fileidx >= 0 && (rel.fileidx as u32) < snap.files_len && rel.line > 0 {
            if !any_rel {
                out.append(",\"relatedInformation\":[");
                any_rel = true;
            } else {
                out.push(',');
            }
            let rf = g_ls_files[(snap.files_off + (rel.fileidx as u32)) as i64];
            out.append("{\"location\":{\"uri\":");
            sh_append_json_quoted(out, lsp_str(rf.uri));
            out.push(',');
            lsp_ws_write_diag_range(out, rf, rel.line, rel.col, rel.end_line, rel.end_col);
            out.append("},\"message\":");
            sh_append_json_quoted(out, ast_str(rel.msg));
            out.push('}');
        }
        ri += 1;
    }
    if any_rel { out.push(']'); }
    out.push('}');
    return key_len;
}

fn lsp_ws_publish_root(rid: i32, root_path: const u8[:], snap_id: i32) {
    let snap = g_ls_snaps[snap_id as i64];

    // Snapshot old URIs for this root
    var old_u_buf: u8[>..]  = [];
    var old_u_off: u32[>..] = [];
    var old_u_len: u32[>..] = [];
    var wi:        i64      = 0;
    var i:         i64      = 0;
    while i < g_lw_pubs.len {
        if g_lw_pubs[i].root_id == rid {
            let u = lsp_ws_pub_str(g_lw_pubs[i].uri_off, g_lw_pubs[i].uri_len);
            var dup = false;
            var j: i64 = 0;
            while j < old_u_off.len {
                let oo = old_u_off[j] as i64;
                let ol = old_u_len[j] as i64;
                if ol == u.len && sh_bytes_eq(old_u_buf[oo..(oo + ol)], u) { dup = true; break; }
                j += 1;
            }
            if !dup {
                old_u_off.push(old_u_buf.len as u32);
                old_u_len.push(u.len as u32);
                old_u_buf.append(u);
            }
        } else {
            if wi != i { g_lw_pubs[wi] = g_lw_pubs[i]; }
            wi += 1;
        }
        i += 1;
    }
    if g_lw_pubs.len > wi { g_lw_pubs.pop_n(g_lw_pubs.len - wi); }
    if g_lw_pubs.len == 0 { g_lw_pub_buf.clear(); }

    // Evict old Quick Fix entries for this root
    var fwi: i64 = 0;
    var fii: i64 = 0;
    while fii < g_lw_fixes.len {
        if g_lw_fixes[fii].root_id != rid {
            if fwi != fii { g_lw_fixes[fwi] = g_lw_fixes[fii]; }
            fwi += 1;
        }
        fii += 1;
    }
    if g_lw_fixes.len > fwi { g_lw_fixes.pop_n(g_lw_fixes.len - fwi); }
    if g_lw_fixes.len == 0 { g_lw_fix_buf.clear(); }

    var new_u_buf: u8[>..]  = [];
    var new_u_off: u32[>..] = [];
    var new_u_len: u32[>..] = [];
    fn record_uri(u: const u8[:], buf: u8[>..]&, offs: u32[>..]&, lens: u32[>..]&) {
        var j: i64 = 0;
        while j < offs.len {
            let oo = offs[j] as i64;
            let ol = lens[j] as i64;
            if ol == u.len && sh_bytes_eq(buf[oo..(oo + ol)], u) { return; }
            j += 1;
        }
        offs.push(buf.len as u32);
        lens.push(u.len as u32);
        buf.append(u);
    }

    var jbuf: u8[>..] = [];
    if snap.files_len > 0 {
        var fi: u32 = 0;
        while fi < snap.files_len {
            let f = g_ls_files[(snap.files_off + fi) as i64];
            let uri = lsp_str(f.uri);
            record_uri(uri, new_u_buf, new_u_off, new_u_len);
            let uo = g_lw_pub_buf.len as u32;
            g_lw_pub_buf.append(uri);
            var had = false;
            var di: i64 = 0;
            while di < g_ast_diags.len {
                let d = g_ast_diags[di];
                let in_this = (d.fileidx == (fi as i32) && d.line > 0) ||
                              (fi == 0 && (d.fileidx < 0 || (d.fileidx as u32) >= snap.files_len || d.line == 0));
                if in_this {
                    let klen = lsp_ws_render_diag(jbuf, d, snap, fi as i32, "klang");
                    let jo = g_lw_pub_buf.len as u32;
                    g_lw_pub_buf.append(jbuf[..]);
                    g_lw_pubs.push(LspPubDiag {
                        uri_off:  uo,
                        uri_len:  uri.len as u32,
                        json_off: jo,
                        json_len: jbuf.len as u32,
                        key_len:  klen,
                        root_id:  rid,
                    });
                    var fxi: u32 = 0;
                    while fxi < d.fix_len {
                        let fx = g_ast_diag_fixes[(d.fix_off + fxi) as i64];
                        let fuo = g_lw_fix_buf.len as u32;
                        let f_uri = if fx.fileidx >= 0 && (fx.fileidx as u32) < snap.files_len {
                            lsp_str(g_ls_files[(snap.files_off + (fx.fileidx as u32)) as i64].uri)
                        } else {
                            uri
                        };
                        g_lw_fix_buf.append(f_uri);
                        let ft_str = ast_str(fx.title);
                        let fto = g_lw_fix_buf.len as u32;
                        g_lw_fix_buf.append(ft_str);
                        let fr_str = ast_str(fx.replacement);
                        let fro = g_lw_fix_buf.len as u32;
                        g_lw_fix_buf.append(fr_str);
                        g_lw_fixes.push(LspPubFix {
                            uri_off:   fuo,
                            uri_len:   f_uri.len as u32,
                            title_off: fto,
                            title_len: ft_str.len as u32,
                            repl_off:  fro,
                            repl_len:  fr_str.len as u32,
                            diag_line: d.line,
                            line:      fx.line,
                            col:       fx.col,
                            end_line:  fx.end_line,
                            end_col:   fx.end_col,
                            root_id:   rid,
                        });
                        fxi += 1;
                    }
                    had = true;
                }
                di += 1;
            }
            if !had {
                g_lw_pubs.push(LspPubDiag { uri_off: uo, uri_len: uri.len as u32, root_id: rid });
            }
            fi += 1;
        }
        // Optional host extension diagnostics inspection (zero-cost no-op when inactive).
        var ext_probe: u8[>..] = [];
        if lsp_host_ext_call(6, "", "", ext_probe) != 0 {
            var snap_buf: u8[>..] = [];
            sh_append_i64(snap_buf, snap.files_len); snap_buf.push(0);
            var sfi: u32 = 0;
            while sfi < snap.files_len {
                let sf = g_ls_files[(snap.files_off + sfi) as i64];
                let sp = lsp_str(sf.path);
                let st = lsp_str(sf.text);
                sh_append_i64(snap_buf, sp.len); snap_buf.push(0); snap_buf.append(sp);
                sh_append_i64(snap_buf, st.len); snap_buf.push(0); snap_buf.append(st);
                sfi += 1;
            }
            sh_append_i64(snap_buf, g_ast_diags.len); snap_buf.push(0);
            var sdi: i64 = 0;
            while sdi < g_ast_diags.len {
                let sd = g_ast_diags[sdi];
                snap_buf.push(if sd.is_warn { '1' } else { '0' }); snap_buf.push(0);
                sh_append_i64(snap_buf, sd.fileidx); snap_buf.push(0);
                sh_append_i64(snap_buf, sd.line); snap_buf.push(0);
                sh_append_i64(snap_buf, sd.col); snap_buf.push(0);
                sh_append_i64(snap_buf, sd.end_line); snap_buf.push(0);
                sh_append_i64(snap_buf, sd.end_col); snap_buf.push(0);
                let sm = ast_str(sd.msg);
                sh_append_i64(snap_buf, sm.len); snap_buf.push(0); snap_buf.append(sm);
                sdi += 1;
            }
            var erep: u8[>..] = [];
            if lsp_host_ext_call(2, root_path, snap_buf[..], erep) == 1 && erep.len > 0 {
                var ecur = ShCursor { pos: 0 };
                let esa, esb = sh_cur_str(erep[..], ecur);
                let esrc = erep[esa..esb];
                let en = sh_cur_i64(erep[..], ecur);
                for _ in 0..en {
                    let eis_w = sh_cur_i64(erep[..], ecur) != 0;
                    let efi = sh_cur_i64(erep[..], ecur) as i32;
                    let eln = sh_cur_i64(erep[..], ecur) as u32;
                    let ecol = sh_cur_i64(erep[..], ecur) as u32;
                    let eeln = sh_cur_i64(erep[..], ecur) as u32;
                    let eecol = sh_cur_i64(erep[..], ecur) as u32;
                    let ema, emb = sh_cur_str(erep[..], ecur);
                    if efi >= 0 && (efi as u32) < snap.files_len {
                        let ef = g_ls_files[(snap.files_off + (efi as u32)) as i64];
                        let euri = lsp_str(ef.uri);
                        record_uri(euri, new_u_buf, new_u_off, new_u_len);
                        jbuf.clear();
                        jbuf.push('{');
                        lsp_ws_write_diag_range(jbuf, ef, eln, ecol, eeln, eecol);
                        jbuf.append(",\"severity\":");
                        jbuf.push(if eis_w { '2' } else { '1' });
                        jbuf.append(",\"source\":");
                        sh_append_json_quoted(jbuf, esrc);
                        jbuf.append(",\"message\":");
                        sh_append_json_quoted(jbuf, erep[ema..emb]);
                        let eklen = jbuf.len as u32;
                        jbuf.push('}');
                        let euo = g_lw_pub_buf.len as u32;
                        g_lw_pub_buf.append(euri);
                        let ejo = g_lw_pub_buf.len as u32;
                        g_lw_pub_buf.append(jbuf[..]);
                        g_lw_pubs.push(LspPubDiag {
                            uri_off:  euo,
                            uri_len:  euri.len as u32,
                            json_off: ejo,
                            json_len: jbuf.len as u32,
                            key_len:  eklen,
                            root_id:  rid,
                        });
                    }
                }
            }
        }
    } else if g_ast_diags.len > 0 {
        var ruri: u8[>..] = [];
        sh_lsp_uri_of_path(root_path, ruri);
        record_uri(ruri[..], new_u_buf, new_u_off, new_u_len);
        let uo = g_lw_pub_buf.len as u32;
        g_lw_pub_buf.append(ruri[..]);
        var di: i64 = 0;
        while di < g_ast_diags.len {
            let d = g_ast_diags[di];
            jbuf.clear();
            jbuf.append("{\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":0}},\"severity\":");
            jbuf.push(if d.is_warn { '2' } else { '1' });
            jbuf.append(",\"source\":\"klang\",\"message\":");
            sh_append_json_quoted(jbuf, ast_str(d.msg));
            jbuf.push('}');
            let jo = g_lw_pub_buf.len as u32;
            g_lw_pub_buf.append(jbuf[..]);
            g_lw_pubs.push(LspPubDiag {
                uri_off:  uo,
                uri_len:  ruri.len as u32,
                json_off: jo,
                json_len: jbuf.len as u32,
                key_len:  jbuf.len as u32,
                root_id:  rid,
            });
            di += 1;
        }
    }

    // Publish all newly reached URIs, then any previously reached URI no longer reached
    var ui: i64 = 0;
    while ui < new_u_off.len {
        let o = new_u_off[ui] as i64;
        let l = new_u_len[ui] as i64;
        lsp_ws_publish_uri(new_u_buf[o..(o + l)]);
        ui += 1;
    }
    ui = 0;
    while ui < old_u_off.len {
        let o = old_u_off[ui] as i64;
        let l = old_u_len[ui] as i64;
        let ou = old_u_buf[o..(o + l)];
        var in_new = false;
        var ni: i64 = 0;
        while ni < new_u_off.len {
            let no = new_u_off[ni] as i64;
            let nl = new_u_len[ni] as i64;
            if nl == ou.len && sh_bytes_eq(new_u_buf[no..(no + nl)], ou) { in_new = true; break; }
            ni += 1;
        }
        if !in_new { lsp_ws_publish_uri(ou); }
        ui += 1;
    }
}

fn lsp_ws_send_refresh(method: const u8[:]) {
    if g_lw_headless { return; }
    g_lw_next_req_id += 1;
    var out: u8[>..] = [];
    out.append("{\"jsonrpc\":\"2.0\",\"id\":");
    format(out, g_lw_next_req_id);
    out.append(",\"method\":");
    sh_append_json_quoted(out, method);
    out.push('}');
    lsp_host_send(out[..]);
}

// ============================================================================
// Root Analysis Pipeline (100% Pure-K Compiler + Snapshot Finalization)
// ============================================================================

fn lsp_ws_build_sdirs(root_path: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append(g_lw_stdlib_nul[..]);
    if out.len > 0 && out[out.len - 1] != 0 { out.push(0); }
    let rdir = prog_dir_of(root_path);
    var project: u8[>..] = [];
    if !kp_discover(if rdir.len == 0 { "." } else { rdir }, project) { return; }
    var nodes: KpNode[>..<] = [];
    var err:   u8[>..]      = [];
    let mode = KpMode { offline: true, test: true, lsp: true, .. };
    if kp_resolve(project[..], mode, nodes, err) {
        for n in nodes {
            if kp_path_eq(n.path[..], project[..]) {
                if n.has_caps {
                    out.push(6);
                    out.push(2);
                    sh_append_i64(out, n.caps_mask);
                    out.push(0);
                }
                continue;
            }
            if !n.visible { continue; }
            var dir: u8[>..] = [];
            sh_pkg_dir(n.path[..], dir);
            if n.name.len > 0 && dir.len > 0 {
                out.push(1);
                out.append(n.name[..]);
                out.push(2);
                out.append(dir[..]);
                out.push(0);
                if n.has_caps {
                    out.push(6);
                    out.append(n.name[..]);
                    out.push(2);
                    sh_append_i64(out, n.caps_mask);
                    out.push(0);
                }
            }
        }
    }
    var pdir: u8[>..] = [];
    sh_pkg_dir(project[..], pdir);
    if pdir.len > 0 && !sh_bytes_eq(pdir[..], rdir) {
        out.append(pdir[..]);
        out.push(0);
    }
}

fn lsp_ws_analyze_root(ri: i64, cancellable: bool) {
    if ri < 0 || ri >= g_lw_roots.len { return; }
    let rid = g_lw_roots[ri].id;
    var rpath: u8[>..] = [];
    rpath.append(lsp_ws_str(g_lw_roots[ri].path_off, g_lw_roots[ri].path_len));

    // Populate multi-file overlay table from open documents
    prog_overlay_clear();
    var di: i64 = 0;
    while di < g_lw_docs.len {
        if g_lw_docs[di].alive {
            let d = g_lw_docs[di];
            prog_overlay_add(lsp_ws_doc_str(d.path_off, d.path_len), lsp_ws_doc_str(d.text_off, d.text_len));
        }
        di += 1;
    }

    lsp_build_reset();
    g_prog_keep_srcs = true;
    g_prog_offline = true;
    g_clone_track_origin = true;
    g_tc_lsp_mode = true;
    g_tc_exemplars = true;
    lsp_host_set_cancel_active(if cancellable { 1 } else { 0 });

    var sdirs: u8[>..] = [];
    lsp_ws_build_sdirs(rpath[..], sdirs);
    let load_errs = comp_load_program_fs_ov(rpath[..], sdirs[..], "", false);
    var parsed = false;
    if load_errs == 0 || g_prog_files.len > 0 {
        if ast_error_count() == 0 { let _ = comp_lower_derive_all(); }
        if ast_error_count() == 0 { let _ = comp_lower_fails_all(); }
        if ast_error_count() == 0 { let _ = comp_lower_async_all(); }
        let _ = comp_resolve_types();
        if ast_error_count() == 0 { comp_lower_refinements(); }
        parsed = true;
        lsp_index_source();
        let _ = comp_typecheck_program(false, true);
    }

    let was_cancelled = g_tc_cancelled;
    lsp_host_set_cancel_active(0);
    g_prog_keep_srcs = false;
    g_prog_offline = false;
    g_clone_track_origin = false;
    g_tc_lsp_mode = false;
    g_tc_exemplars = false;
    prog_overlay_clear();

    if was_cancelled {
        lsp_build_reset();
        return;
    }

    // Build compact snapshot right while AST + TC + clones + exemplars are warm
    let snap_id = lsp_finalize_snapshot(parsed);

    // Truncate exemplar specs before running Optimizer(-O2) + BCE(checkfree)
    if g_tc_exemplar_base != NO_ID && g_tc_exemplar_base < g_tc_specs.len {
        g_tc_specs.pop_n(g_tc_specs.len - g_tc_exemplar_base);
    }
    if parsed && ast_error_count() == 0 {
        comp_optimize_program(2, false);
        comp_bce_program();
        var cfi: i64 = 0;
        while cfi < g_bce_cf_fails.len {
            let cf = g_bce_cf_fails[cfi];
            g_ast_diags.push(AstDiag {
                msg:     cf.msg,
                fileidx: cf.fileidx,
                line:    cf.line,
                col:     cf.col,
            });
            cfi += 1;
        }
    }

    // Re-locate root (index unchanged since no re-entrancy)
    g_lw_roots[ri].dirty = false;

    // Update reached file keys for this root
    var wi: i64 = 0;
    var i:  i64 = 0;
    while i < g_lw_rfiles.len {
        if g_lw_rfiles[i].root_id != rid {
            if wi != i { g_lw_rfiles[wi] = g_lw_rfiles[i]; }
            wi += 1;
        }
        i += 1;
    }
    if g_lw_rfiles.len > wi { g_lw_rfiles.pop_n(g_lw_rfiles.len - wi); }
    let snap = g_ls_snaps[snap_id as i64];
    var fi: u32 = 0;
    while fi < snap.files_len {
        let f = g_ls_files[(snap.files_off + fi) as i64];
        let ko, kl = lsp_ws_str_add(lsp_str(f.key));
        g_lw_rfiles.push(LspRootFile { root_id: rid, key_off: ko, key_len: kl });
        fi += 1;
    }

    lsp_ws_publish_root(rid, rpath[..], snap_id);

    if parsed || g_lw_roots[ri].snap_id < 0 {
        let old_snap = g_lw_roots[ri].snap_id;
        if old_snap >= 0 && old_snap < g_ls_snaps.len { g_ls_snaps[old_snap as i64].alive = false; }
        g_lw_roots[ri].snap_id = snap_id;
        if (g_lw_refreshes & 1) != 0 { lsp_ws_send_refresh("workspace/codeLens/refresh"); }
        if (g_lw_refreshes & 2) != 0 { lsp_ws_send_refresh("workspace/semanticTokens/refresh"); }
        if (g_lw_refreshes & 4) != 0 { lsp_ws_send_refresh("workspace/inlayHint/refresh"); }
    } else {
        g_ls_snaps[snap_id as i64].alive = false;
    }
    lsp_ws_prune_unreached();
}

fn lsp_ws_first_due() -> i64 {
    var best: i64 = -1;
    var i:    i64 = 0;
    while i < g_lw_roots.len {
        if g_lw_roots[i].dirty {
            if best < 0 || g_lw_roots[i].due_ms < g_lw_roots[best].due_ms { best = i; }
        }
        i += 1;
    }
    return best;
}

fn lsp_ws_next_due_ms() -> i64 {
    let idx = lsp_ws_first_due();
    if idx < 0 { return -1; }
    let now = lsp_host_now_ms();
    let d = g_lw_roots[idx].due_ms - now;
    return if d > 0 { d } else { 0 };
}

fn lsp_ws_analyze_due() -> bool {
    let idx = lsp_ws_first_due();
    if idx < 0 { return false; }
    if g_lw_roots[idx].due_ms > lsp_host_now_ms() { return false; }
    lsp_ws_analyze_root(idx, true);
    return true;
}

fn lsp_ws_settle() {
    while true {
        let idx = lsp_ws_first_due();
        if idx < 0 { break; }
        lsp_ws_analyze_root(idx, false);
    }
}

fn lsp_ws_locate_key(key: const u8[:]) -> i32, i32 {
    var pass: i32 = 0;
    while pass < 2 {
        let want_cfg = pass == 0;
        var ri: i64 = 0;
        while ri < g_lw_roots.len {
            let r = g_lw_roots[ri];
            if r.configured == want_cfg && r.snap_id >= 0 {
                let snap = g_ls_snaps[r.snap_id as i64];
                var fi: u32 = 0;
                while fi < snap.files_len {
                    let f = g_ls_files[(snap.files_off + fi) as i64];
                    if lsp_str_eq(f.key, key) { return r.snap_id, fi as i32; }
                    fi += 1;
                }
            }
            ri += 1;
        }
        pass += 1;
    }
    return -1, -1;
}

// ============================================================================
// Pure-K Formatter (`src/format.h` equivalent using parser.k + format.k + diff.k)
// ============================================================================

fn lsp_map_fmt_token(k: u8) -> i64 {
    match k {
        TK_IDENT => 1,
        TK_LPAREN => 2,
        TK_RPAREN => 3,
        TK_LBRACKET => 4,
        TK_RBRACKET => 5,
        TK_LCURLY => 6,
        TK_RCURLY => 7,
        TK_COMMA => 8,
        TK_SEMI => 9,
        TK_COLON => 10,
        TK_QUESTION => 11,
        TK_QDOT => 12,
        TK_AT => 13,
        TK_COLONCOLON => 14,
        TK_DOT => 15,
        TK_DOTDOT => 16,
        TK_INC => 17,
        TK_DEC => 17,
        TK_ASSIGN => 18,
        TK_FATARROW => 19,
        TK_FN => 20,
        TK_REUSABLE => 21,
        TK_ELSE => 22,
        TK_INTLIT => 23,
        TK_FLTLIT => 23,
        TK_STRLIT => 23,
        TK_TRUE => 23,
        TK_FALSE => 23,
        TK_NULLLIT => 23,
        TK_SELF => 23,
        TK_EXPORT => 24,
        TK_LET => 24,
        TK_VAR => 24,
        TK_CONST => 24,
        TK_EXTERN => 24,
        TK_PAD => 24,
        _ => if tok_is_prim_type(k) { 23 } else { 0 },
    }
}

fn lsp_fmt_trim_docs(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var e = sh_find_byte(raw, pos, '\n');
        if e < 0 { e = raw.len; }
        var t = e;
        while t > pos && (raw[t - 1] == ' ' || raw[t - 1] == '\t' || raw[t - 1] == '\r') { t -= 1; }
        if t > pos { out.append(raw[pos..t]); }
        out.push('\n');
        pos = e + 1;
    }
}

fn lsp_fmt_scan_comments(src: const u8[:], b: i64, e: i64, coff: u32[>..]&, clen: u32[>..]&, cbuf: u8[>..]&) {
    var p = b;
    while p < e {
        if p + 1 < e && src[p] == '/' && (src[p + 1] == '/' || src[p + 1] == '*') {
            var q = p + 2;
            if src[p + 1] == '/' {
                while q < e && src[q] != '\n' { q += 1; }
            } else {
                var nest: i32 = 1;
                while nest > 0 && q < e {
                    if q + 1 < e && src[q] == '*' && src[q + 1] == '/' { nest -= 1; q += 2; }
                    else if q + 1 < e && src[q] == '/' && src[q + 1] == '*' { nest += 1; q += 2; }
                    else { q += 1; }
                }
            }
            let co = cbuf.len as u32;
            var l = p;
            var first = true;
            while l < q {
                var le = l;
                while le < q && src[le] != '\n' { le += 1; }
                var lb = l;
                var lend = le;
                while lb < lend && (src[lb] == ' ' || src[lb] == '\t' || src[lb] == '\r') { lb += 1; }
                while lend > lb && (src[lend - 1] == ' ' || src[lend - 1] == '\t' || src[lend - 1] == '\r') { lend -= 1; }
                if !first { cbuf.push('\n'); }
                first = false;
                cbuf.append(src[lb..lend]);
                l = if le < q { le + 1 } else { le };
            }
            coff.push(co);
            clen.push((cbuf.len as u32) - co);
            p = q;
        } else {
            p += 1;
        }
    }
}

fn lsp_fmt_lex_check(src: const u8[:], kinds: u8[>..]&, mls: u8[>..]&, lines: u32[>..]&,
                     toff: u32[>..]&, tlen: u32[>..]&, tbuf: u8[>..]&,
                     coff: u32[>..]&, clen: u32[>..]&, cbuf: u8[>..]&, err_out: u8[>..]&) -> bool {
    lex_all(src);
    var prev_end: i64 = 0;
    var i:        i64 = 0;
    while i < g_toks.len {
        let tk = g_toks[i];
        let s_off = tk.off as i64;
        if tk.kind == TK_ERROR {
            let le = g_lex_errs[tk.aux as i64];
            err_out.clear();
            err_out.append("the formatted text does not lex: ");
            err_out.append(g_lex_strs[le.msg_off..(le.msg_off + le.msg_len)]);
            return false;
        }
        lsp_fmt_scan_comments(src, prev_end, s_off, coff, clen, cbuf);
        if tk.kind == TK_EOF { break; }
        kinds.push(tk.kind);
        mls.push(if tk.kind == TK_STRLIT && (tk.flags & TF_MULTILINE) != 0 { 1 } else { 0 });
        lines.push(tk.line);
        let to = tbuf.len as u32;
        if tk.kind == TK_STRLIT { tbuf.append(lex_tok_str_val(src, tk)); }
        else { tbuf.append(lex_tok_raw(src, tk)); }
        toff.push(to);
        tlen.push((tbuf.len as u32) - to);
        prev_end = s_off + tk.len;
        i += 1;
    }
    return true;
}

// Formats a K source buffer in pure K. Returns: 0=parse error, 1=ok, 2=internal error.
fn lsp_format_source(input: const u8[:], out_text: u8[>..]&, err_out: u8[>..]&) -> i32 {
    out_text.clear();
    err_out.clear();
    let stripped = prog_strip_bom(input);
    var src: u8[>..] = [];
    var i:   i64     = 0;
    while i < stripped.len {
        if !(stripped[i] == '\r' && i + 1 < stripped.len && stripped[i + 1] == '\n') {
            src.push(stripped[i]);
        }
        i += 1;
    }

    comp_begin_program();
    let errs = comp_parse_file(src[..], 0, true);
    if errs > 0 { return 0; }

    var dump_in: u8[>..] = [];
    comp_dump_ast(dump_in);
    var raw_docs_in: u8[>..] = [];
    comp_dump_docs(raw_docs_in);
    var docs_in: u8[>..] = [];
    lsp_fmt_trim_docs(raw_docs_in[..], docs_in);

    // Sort g_ast_roles by off (insertion sort is O(N) on nearly-sorted parser output)
    var ra: i64 = 1;
    while ra < g_ast_roles.len {
        let cur = g_ast_roles[ra];
        var rb = ra - 1;
        while rb >= 0 && g_ast_roles[rb].off > cur.off {
            g_ast_roles[rb + 1] = g_ast_roles[rb];
            rb -= 1;
        }
        g_ast_roles[rb + 1] = cur;
        ra += 1;
    }

    // Pack tokens + recorded parser roles into `i64[>..]` for `sh_format_layout` (O(N))
    var toks:     i64[>..] = [];
    var prev_end: i64      = 0;
    var ri:       i64      = 0;
    var ti:       i64      = 0;
    while ti < g_toks.len {
        let tk = g_toks[ti];
        let s_off = tk.off as i64;
        if tk.kind == TK_EOF {
            toks.push(prev_end);
            toks.push(s_off);
            toks.push(s_off);
            toks.push(-1);
            toks.push(0);
            toks.push(0);
            break;
        }
        while ri < g_ast_roles.len && g_ast_roles[ri].off < tk.off { ri += 1; }
        var rbits:  u16 = 0;
        var closes: i64 = 0;
        var rj = ri;
        while rj < g_ast_roles.len && g_ast_roles[rj].off == tk.off {
            rbits = rbits | g_ast_roles[rj].role;
            if g_ast_roles[rj].role == TR_ANGLE_CLOSE { closes += 1; }
            rj += 1;
        }
        ri = rj;
        let e_off = s_off + tk.len;
        toks.push(prev_end);
        toks.push(s_off);
        toks.push(e_off);
        toks.push(lsp_map_fmt_token(tk.kind));
        toks.push(rbits);
        toks.push(closes);
        prev_end = e_off;
        ti += 1;
    }

    if !sh_format_layout(out_text, src[..], toks[..], err_out) {
        return 2;
    }

    // Full CheckSame: tokens, comments, AST dump, and trimmed doc comments
    var ak:  u8[>..]  = []; var aml: u8[>..] = []; var aln: u32[>..] = [];
    var ato: u32[>..] = []; var atl: u32[>..] = []; var atb: u8[>..] = [];
    var aco: u32[>..] = []; var acl: u32[>..] = []; var acb: u8[>..] = [];
    if !lsp_fmt_lex_check(src[..], ak, aml, aln, ato, atl, atb, aco, acl, acb, err_out) { return 2; }
    var bk:  u8[>..]  = []; var bml: u8[>..] = []; var bln: u32[>..] = [];
    var bto: u32[>..] = []; var btl: u32[>..] = []; var btb: u8[>..] = [];
    var bco: u32[>..] = []; var bcl: u32[>..] = []; var bcb: u8[>..] = [];
    if !lsp_fmt_lex_check(out_text[..], bk, bml, bln, bto, btl, btb, bco, bcl, bcb, err_out) { return 2; }

    var ai: i64 = 0;
    var bi: i64 = 0;
    while ai < ak.len || bi < bk.len {
        if ai < ak.len && bi < bk.len && ak[ai] == bk[bi] && aml[ai] == bml[bi] &&
           atl[ai] == btl[bi] &&
           sh_bytes_eq(atb[ato[ai]..(ato[ai] + atl[ai])], btb[bto[bi]..(bto[bi] + btl[bi])]) {
            ai += 1;
            bi += 1;
            continue;
        }
        if bi + 1 < bk.len && bk[bi] == TK_COMMA &&
           (bk[bi + 1] == TK_RPAREN || bk[bi + 1] == TK_RBRACKET || bk[bi + 1] == TK_RCURLY) &&
           ai < ak.len && ak[ai] == bk[bi + 1] && (ai == 0 || ak[ai - 1] != TK_COMMA) {
            bi += 1;
            continue;
        }
        let dline: i64 = if bi < bln.len { bln[bi] } else if bln.len == 0 { 1 } else { bln[bln.len - 1] };
        err_out.clear();
        err_out.append("the formatted text's tokens differ from the input's at its line ");
        sh_append_i64(err_out, dline);
        return 2;
    }
    if aco.len != bco.len {
        err_out.clear();
        err_out.append("the formatted text's comments differ from the input's");
        return 2;
    }
    var ci: i64 = 0;
    while ci < aco.len {
        if acl[ci] != bcl[ci] ||
           !sh_bytes_eq(acb[aco[ci]..(aco[ci] + acl[ci])], bcb[bco[ci]..(bco[ci] + bcl[ci])]) {
            err_out.clear();
            err_out.append("the formatted text's comments differ from the input's");
            return 2;
        }
        ci += 1;
    }

    comp_begin_program();
    let errs2 = comp_parse_file(out_text[..], 0, false);
    if errs2 > 0 {
        err_out.clear();
        err_out.append("the formatted text does not parse");
        return 2;
    }
    var dump_out: u8[>..] = [];
    comp_dump_ast(dump_out);
    if !sh_bytes_eq(dump_in[..], dump_out[..]) {
        err_out.clear();
        err_out.append("the formatted text parses to a different program");
        return 2;
    }
    var raw_docs_out: u8[>..] = [];
    comp_dump_docs(raw_docs_out);
    var docs_out: u8[>..] = [];
    lsp_fmt_trim_docs(raw_docs_out[..], docs_out);
    if !sh_bytes_eq(docs_in[..], docs_out[..]) {
        err_out.clear();
        err_out.append("the formatted text's documentation comments differ");
        return 2;
    }
    return 1;
}
