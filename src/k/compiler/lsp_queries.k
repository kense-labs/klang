// Pure-K LSP — feature query responders reading compact `g_ls_*` snapshots
// (`src/lsp_features.h`).

import json;
import strutil;
import .token;
import .builtins;
import .lsp_builtins;
import .lsp_analysis;
import .lsp_workspace;
import lsp_rpc;
import lsp_features;

// ============================================================================
// Position / Range / Location JSON Writers & Lookup Helpers
// ============================================================================

fn lsp_j_pos(out: u8[>..]&, f: LspFile, offset_in: i64) {
    let text = lsp_str(f.text);
    let starts = lsp_file_line_starts(f);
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

fn lsp_j_range(out: u8[>..]&, f: LspFile, s: i64, e: i64) {
    out.append("{\"start\":");
    lsp_j_pos(out, f, s);
    out.append(",\"end\":");
    lsp_j_pos(out, f, e);
    out.push('}');
}

fn lsp_j_loc(out: u8[>..]&, f: LspFile, s: i64, e: i64) {
    out.append("{\"uri\":");
    sh_append_json_quoted(out, lsp_str(f.uri));
    out.append(",\"range\":");
    lsp_j_range(out, f, s, e);
    out.push('}');
}

struct LspLocated {
    ok:      bool = false,
    snap_id: i32  = -1,
    fileidx: i32  = -1,
    f_idx:   i64  = -1, // Index into g_ls_files
    offset:  i64  = 0,
}

fn lsp_locate(params: json::Node?, need_pos: bool) -> LspLocated {
    let td = json::member(params, "textDocument");
    let uri, ok_u = json::as_string(json::member(td, "uri"));
    if !ok_u || uri.len == 0 { return LspLocated {}; }
    var rawp: u8[>..] = [];
    sh_lsp_path_of_uri(uri, rawp);
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(rawp[..], canon, key);
    let sid, fidx = lsp_ws_locate_key(key[..]);
    if sid < 0 || fidx < 0 { return LspLocated {}; }
    let snap = g_ls_snaps[sid as i64];
    let fi_abs = (snap.files_off + (fidx as u32)) as i64;
    var off: i64 = 0;
    if need_pos {
        let pos = json::member(params, "position");
        guard pos else { return LspLocated {}; }
        let ln, _ = json::as_i64(json::member(pos, "line"));
        let ch, _ = json::as_i64(json::member(pos, "character"));
        let f = g_ls_files[fi_abs];
        off = lsp_offset_of_pos(lsp_str(f.text), lsp_file_line_starts(f), ln, ch, g_lw_utf8);
    }
    return LspLocated { ok: true, snap_id: sid, fileidx: fidx, f_idx: fi_abs, offset: off };
}

fn lsp_file_occ_at(f: LspFile, offset: i64) -> i64 {
    if f.occs_len == 0 || offset < 0 { return -1; }
    let base = f.occs_off as i64;
    var lo: i64 = 0;
    var hi = f.occs_len as i64;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        if g_ls_occs[base + mid].start <= offset { lo = mid + 1; }
        else { hi = mid; }
    }
    if lo == 0 { return -1; }
    let idx = base + lo - 1;
    let o = g_ls_occs[idx];
    if offset < (o.start as i64) + o.len { return idx; }
    return -1;
}

fn lsp_word_bounds_at(text: const u8[:], offset_in: i64) -> i64, i64 {
    var s = offset_in;
    if s > text.len { s = text.len; }
    if s < 0 { s = 0; }
    while s > 0 && sh_is_ident_cont(text[s - 1]) { s -= 1; }
    var e = s;
    while e < text.len && sh_is_ident_cont(text[e]) { e += 1; }
    return s, e;
}

fn lsp_is_keyword(s: const u8[:]) -> bool {
    var t: u8 = TK_IMPORT;
    while t <= TK_TF64 {
        if sh_bytes_eq(tok_name(t), s) { return true; }
        t += 1;
    }
    return false;
}

fn lsp_is_identifier(s: const u8[:]) -> bool {
    if s.len == 0 || !sh_is_ident_start(s[0]) { return false; }
    var i: i64 = 1;
    while i < s.len {
        if !sh_is_ident_cont(s[i]) { return false; }
        i += 1;
    }
    return true;
}

// ============================================================================
// Hover & Go to Definition
// ============================================================================

fn lsp_q_hover(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let oi = lsp_file_occ_at(f, loc.offset);
    if oi < 0 { return false; }
    let o = g_ls_occs[oi];
    if o.hover_hdr.len == 0 { return false; }
    var val: u8[>..] = [];
    val.append("```klang\n");
    val.append(lsp_str(o.hover_hdr));
    val.append("\n```");
    if o.hover_extra.len > 0 {
        val.append("\n```klang\n");
        val.append(lsp_str(o.hover_extra));
        val.append("\n```");
    }
    if o.hover_doc.len > 0 {
        val.append("\n\n");
        val.append(lsp_str(o.hover_doc));
    }
    out.append("{\"contents\":{\"kind\":\"markdown\",\"value\":");
    sh_append_json_quoted(out, val[..]);
    out.append("},\"range\":");
    lsp_j_range(out, f, o.start, o.start + o.len);
    out.push('}');
    return true;
}

fn lsp_q_definition(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok { return false; }
    let snap = g_ls_snaps[loc.snap_id as i64];
    let f = g_ls_files[loc.f_idx];
    let oi = lsp_file_occ_at(f, loc.offset);
    if oi >= 0 {
        let o = g_ls_occs[oi];
        if o.def_file < 0 || (o.def_file as u32) >= snap.files_len { return false; }
        let df = g_ls_files[(snap.files_off + (o.def_file as u32)) as i64];
        lsp_j_loc(out, df, o.def_start, o.def_start + o.def_len);
        return true;
    }
    // Check imports
    var ii: u32 = 0;
    while ii < snap.imports_len {
        let imp = g_ls_imports[(snap.imports_off + ii) as i64];
        if imp.fileidx == loc.fileidx && imp.start <= loc.offset && loc.offset <= imp.end {
            var uri = lsp_str(imp.uri);
            var fi: u32 = 0;
            while fi < snap.files_len {
                let sf = g_ls_files[(snap.files_off + fi) as i64];
                if lsp_str_eq_sp(sf.key, imp.key) { uri = lsp_str(sf.uri); break; }
                fi += 1;
            }
            out.append("{\"uri\":");
            sh_append_json_quoted(out, uri);
            out.append(",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":0}}}");
            return true;
        }
        ii += 1;
    }
    return false;
}

// ============================================================================
// Document Symbols & Workspace Symbols
// ============================================================================

recursive fn lsp_write_dsym_children(out: u8[>..]&, f: LspFile, parent: i32) {
    let base = f.dsyms_off as i64;
    let n = f.dsyms_len as i64;
    var first = true;
    var i: i64 = 0;
    while i < n {
        let s = g_ls_dsyms[base + i];
        if s.parent == parent {
            if !first { out.push(','); }
            first = false;
            out.append("{\"name\":");
            sh_append_json_quoted(out, lsp_str(s.name));
            out.append(",\"kind\":");
            format(out, s.kind as i64);
            out.append(",\"range\":");
            lsp_j_range(out, f, s.start, s.end);
            out.append(",\"selectionRange\":");
            if s.has_sel {
                lsp_j_range(out, f, s.sel_start, s.sel_start + s.sel_len);
            } else {
                lsp_j_range(out, f, s.start, s.start);
            }
            // Check if any children exist
            var has_ch = false;
            var j: i64 = 0;
            while j < n {
                if g_ls_dsyms[base + j].parent == (i as i32) { has_ch = true; break; }
                j += 1;
            }
            if has_ch || s.kind == LSK_FUNCTION || s.kind == LSK_STRUCT || s.kind == LSK_ENUM {
                out.append(",\"children\":[");
                if has_ch { lsp_write_dsym_children(out, f, i as i32); }
                out.push(']');
            }
            out.push('}');
        }
        i += 1;
    }
}

fn lsp_q_document_symbols(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, false);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    out.push('[');
    lsp_write_dsym_children(out, f, -1);
    out.push(']');
    return true;
}

fn lsp_substr_ci(hay: const u8[:], needle_lower: const u8[:]) -> bool {
    if needle_lower.len == 0 { return true; }
    if hay.len < needle_lower.len { return false; }
    var i: i64 = 0;
    let lim = hay.len - needle_lower.len;
    while i <= lim {
        var j: i64 = 0;
        var ok = true;
        while j < needle_lower.len {
            if sh_to_lower(hay[i + j]) != needle_lower[j] { ok = false; break; }
            j += 1;
        }
        if ok { return true; }
        i += 1;
    }
    return false;
}

fn lsp_q_workspace_symbols(params: json::Node?, out: u8[>..]&) -> bool {
    let qraw, _ = json::as_string(json::member(params, "query"));
    var qlow: u8[>..] = [];
    var qi:   i64     = 0;
    while qi < qraw.len { qlow.push(sh_to_lower(qraw[qi])); qi += 1; }

    var seen_uri:   LspStr[>..] = [];
    var seen_start: u32[>..]    = [];
    var count:      i64         = 0;
    out.push('[');
    var first = true;

    var ri: i64 = 0;
    while ri < g_lw_roots.len && count < 1000 {
        let sid = g_lw_roots[ri].snap_id;
        if sid >= 0 {
            let snap = g_ls_snaps[sid as i64];
            var wi: u32 = 0;
            while wi < snap.wsyms_len && count < 1000 {
                let ws = g_ls_wsyms[(snap.wsyms_off + wi) as i64];
                if ws.fileidx >= 0 && (ws.fileidx as u32) < snap.files_len &&
                   lsp_substr_ci(lsp_str(ws.name), qlow[..]) {
                    let f = g_ls_files[(snap.files_off + (ws.fileidx as u32)) as i64];
                    var dup = false;
                    var si: i64 = 0;
                    while si < seen_uri.len {
                        if seen_start[si] == ws.start && lsp_str_eq_sp(seen_uri[si], f.uri) {
                            dup = true;
                            break;
                        }
                        si += 1;
                    }
                    if !dup {
                        seen_uri.push(f.uri);
                        seen_start.push(ws.start);
                        count += 1;
                        if !first { out.push(','); }
                        first = false;
                        out.append("{\"name\":");
                        sh_append_json_quoted(out, lsp_str(ws.name));
                        out.append(",\"kind\":");
                        format(out, ws.kind as i64);
                        if ws.ns.len > 0 {
                            out.append(",\"containerName\":");
                            sh_append_json_quoted(out, lsp_str(ws.ns));
                        }
                        out.append(",\"location\":");
                        lsp_j_loc(out, f, ws.start, ws.start + ws.len);
                        out.push('}');
                    }
                }
                wi += 1;
            }
        }
        ri += 1;
    }
    out.push(']');
    return true;
}

// ============================================================================
// Semantic Tokens, Folding Ranges, Selection Ranges, Inlay Hints, Code Lenses
// ============================================================================

fn lsp_q_semantic_tokens(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, false);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let text = lsp_str(f.text);
    let starts = lsp_file_line_starts(f);
    var entries: i64[>..] = [];
    var i:       u32      = 0;
    while i < f.occs_len {
        let o = g_ls_occs[(f.occs_off + i) as i64];
        if o.sem_type >= 0 {
            let off = o.start as i64;
            let line = sh_lsp_line_of(starts, off);
            let ls, le = sh_lsp_line_bounds(text, starts, line);
            let ltext = text[ls..le];
            let sbyte = off - ls;
            let ch = sh_lsp_protocol_col(ltext, sbyte, g_lw_utf8);
            let length = sh_lsp_protocol_col(ltext, sbyte + o.len, g_lw_utf8) - ch;
            if length > 0 {
                entries.push(line);
                entries.push(ch);
                entries.push(length);
                entries.push(o.sem_type);
                entries.push(o.sem_mods);
            }
        }
        i += 1;
    }
    sh_lsp_semantic_tokens(entries[..], out);
    return true;
}

fn lsp_q_folding_ranges(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, false);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let fo = f.folds_off as i64;
    let fe = fo + f.folds_len;
    sh_lsp_folding_ranges(lsp_str(f.text), g_ls_folds[fo..fe], out);
    return true;
}

fn lsp_q_selection_ranges(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, false);
    if !loc.ok { return false; }
    let positions = json::member(params, "positions");
    guard positions else { return false; }
    let f = g_ls_files[loc.f_idx];
    let text = lsp_str(f.text);
    let starts = lsp_file_line_starts(f);
    var packed: i64[>..] = [];
    var p = positions.first;
    while p {
        let ln, _ = json::as_i64(json::member(p, "line"));
        let ch, _ = json::as_i64(json::member(p, "character"));
        let off = lsp_offset_of_pos(text, starts, ln, ch, g_lw_utf8);
        packed.push(off);
        let cnt_idx = packed.len;
        packed.push(0);
        var cnt: i64 = 0;
        let oi = lsp_file_occ_at(f, off);
        if oi >= 0 {
            let o = g_ls_occs[oi];
            packed.push(o.start);
            packed.push(o.start + o.len);
            cnt += 1;
        } else {
            let ws, we = lsp_word_bounds_at(text, off);
            if we > ws {
                packed.push(ws);
                packed.push(we);
                cnt += 1;
            }
        }
        var si: u32 = 0;
        while si < f.spans_len {
            let sp = g_ls_spans[(f.spans_off + si) as i64];
            if sp.start > off { break; }
            if off <= sp.end {
                packed.push(sp.start);
                packed.push(sp.end);
                cnt += 1;
            }
            si += 1;
        }
        packed[cnt_idx] = cnt;
        p .= p.next;
    }
    sh_lsp_selection_ranges(text, packed[..], g_lw_utf8, out);
    return true;
}

fn lsp_q_inlay_hints(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, false);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let text = lsp_str(f.text);
    let starts = lsp_file_line_starts(f);
    var from: i64 = 0;
    var to = text.len;
    let rng = json::member(params, "range");
    if rng {
        let st = json::member(rng, "start");
        let en = json::member(rng, "end");
        if st {
            let sl, _ = json::as_i64(json::member(st, "line"));
            let sc, _ = json::as_i64(json::member(st, "character"));
            from = lsp_offset_of_pos(text, starts, sl, sc, g_lw_utf8);
        }
        if en {
            let el, _ = json::as_i64(json::member(en, "line"));
            let ec, _ = json::as_i64(json::member(en, "character"));
            to = lsp_offset_of_pos(text, starts, el, ec, g_lw_utf8);
        }
    }
    out.push('[');
    var first = true;
    var i: u32 = 0;
    while i < f.ihints_len {
        let h = g_ls_ihints[(f.ihints_off + i) as i64];
        let ho = h.offset as i64;
        if ho >= from && ho <= to {
            if !first { out.push(','); }
            first = false;
            out.append("{\"position\":");
            lsp_j_pos(out, f, ho);
            out.append(",\"label\":");
            sh_append_json_quoted(out, lsp_str(h.label));
            out.append(",\"kind\":");
            format(out, h.kind as i64);
            if h.pad_right { out.append(",\"paddingRight\":true"); }
            out.push('}');
        }
        i += 1;
    }
    out.push(']');
    return true;
}

fn lsp_q_code_lenses(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, false);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let has_show = lsp_ws_has_cmd("klang.showInstantiations");
    let has_run = lsp_ws_has_cmd("klang.run");
    out.push('[');
    var first = true;
    var i: u32 = 0;
    while i < f.clenses_len {
        let cl = g_ls_clenses[(f.clenses_off + i) as i64];
        if cl.is_gen {
            if !first { out.push(','); }
            first = false;
            var title: u8[>..] = [];
            if cl.lines_len == 0 {
                title.append("not instantiated");
            } else {
                format(title, cl.lines_len as i64);
                title.append(if cl.lines_len == 1 { " instantiation" } else { " instantiations" });
            }
            out.append("{\"range\":");
            lsp_j_range(out, f, cl.start, cl.start + cl.len);
            out.append(",\"command\":{\"title\":");
            sh_append_json_quoted(out, title[..]);
            out.append(",\"command\":");
            if cl.lines_len > 0 && has_show {
                out.append("\"klang.showInstantiations\",\"arguments\":[");
                sh_append_json_quoted(out, lsp_str(cl.qname));
                out.append(",[");
                var li: u32 = 0;
                while li < cl.lines_len {
                    if li > 0 { out.push(','); }
                    sh_append_json_quoted(out, lsp_str(g_ls_cl_lines[(cl.lines_off + li) as i64]));
                    li += 1;
                }
                out.append("]]}");
            } else {
                out.append("\"\"}");
            }
            out.append(",\"data\":[");
            var li2: u32 = 0;
            while li2 < cl.lines_len {
                if li2 > 0 { out.push(','); }
                sh_append_json_quoted(out, lsp_str(g_ls_cl_lines[(cl.lines_off + li2) as i64]));
                li2 += 1;
            }
            out.append("]}");
        }
        if cl.is_main && has_run {
            if !first { out.push(','); }
            first = false;
            out.append("{\"range\":");
            lsp_j_range(out, f, cl.start, cl.start + cl.len);
            out.append(",\"command\":{\"title\":\"Run\",\"command\":\"klang.run\",\"arguments\":[");
            sh_append_json_quoted(out, lsp_str(f.uri));
            out.append("]}}");
        }
        if cl.is_total || cl.is_abortfree || cl.is_checkfree || cl.is_nowrap || cl.is_may_abort ||
           cl.is_pure || cl.is_spec || cl.is_proof || cl.is_opaque || cl.is_broadcast || cl.contracts_len > 0 {
            if !first { out.push(','); }
            first = false;
            var badge: u8[>..] = "claims: ";
            var sep = false;
            if cl.is_broadcast { badge.append("broadcast proof"); sep = true; }
            else if cl.is_proof { badge.append("proof"); sep = true; }
            else if cl.is_opaque { badge.append("opaque spec"); sep = true; }
            else if cl.is_spec { badge.append("spec"); sep = true; }
            if cl.is_total { if sep { badge.append(" · "); } badge.append("total"); sep = true; }
            else if cl.is_abortfree { if sep { badge.append(" · "); } badge.append("abortfree"); sep = true; }
            else if cl.is_checkfree { if sep { badge.append(" · "); } badge.append("checkfree"); sep = true; }
            if cl.is_nowrap {
                if sep { badge.append(" · "); }
                badge.append("nowrap");
                sep = true;
            }
            if cl.is_pure {
                if sep { badge.append(" · "); }
                badge.append("pure");
                sep = true;
            }
            if cl.is_may_abort {
                if sep { badge.append(" · "); }
                badge.append("may_abort");
                sep = true;
            }
            if cl.contracts_len > 0 {
                if sep { badge.append(" · "); }
                sh_append_i64(badge, cl.contracts_len);
                badge.append(if cl.contracts_len == 1 { " contract" } else { " contracts" });
            }
            out.append("{\"range\":");
            lsp_j_range(out, f, cl.start, cl.start + cl.len);
            out.append(",\"command\":{\"title\":");
            sh_append_json_quoted(out, badge[..]);
            out.append(",\"command\":\"\"}}");
        }
        i += 1;
    }
    out.push(']');
    return true;
}

// ============================================================================
// Signature Help
// ============================================================================

fn lsp_q_signature_help(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let text = lsp_str(f.text);
    var best_ci:    i64 = -1;
    var best_paren: i64 = 0;
    var ci:         u32 = 0;
    while ci < f.calls_len {
        let c = g_ls_calls[(f.calls_off + ci) as i64];
        if c.start > loc.offset { break; }
        if loc.offset <= c.end {
            let p = sh_find_byte(text, c.start, '(');
            if p >= 0 && p < loc.offset && p <= c.end {
                if best_ci < 0 || c.start >= g_ls_calls[best_ci].start {
                    best_ci = f.calls_off + ci;
                    best_paren = p;
                }
            }
        }
        ci += 1;
    }
    if best_ci < 0 { return false; }
    let c = g_ls_calls[best_ci];
    if c.sigs_len == 0 { return false; }

    var active: i64 = 0;
    var depth:  i64 = 0;
    var end = loc.offset;
    if end > text.len { end = text.len; }
    var i = best_paren + 1;
    while i < end {
        let ch = text[i];
        if i + 2 < end && ch == '"' && text[i + 1] == '"' && text[i + 2] == '"' {
            let cl = sh_find_sub(text[0..end], i + 3, "\"\"\"");
            i = if cl >= 0 { cl + 3 } else { end };
            continue;
        }
        if ch == '"' || ch == '\'' {
            let q = ch;
            i += 1;
            while i < end && text[i] != q {
                if text[i] == '\\' { i += 2; } else { i += 1; }
            }
            i += 1;
            continue;
        }
        if i + 1 < end && ch == '/' && text[i + 1] == '/' {
            while i < end && text[i] != '\n' { i += 1; }
            i += 1;
            continue;
        }
        if i + 1 < end && ch == '/' && text[i + 1] == '*' {
            var nest: i32 = 1;
            i += 2;
            while i + 1 < end && nest > 0 {
                if text[i] == '/' && text[i + 1] == '*' { nest += 1; i += 2; }
                else if text[i] == '*' && text[i + 1] == '/' { nest -= 1; i += 2; }
                else { i += 1; }
            }
            continue;
        }
        if ch == '(' || ch == '[' || ch == '{' { depth += 1; }
        else if ch == ')' || ch == ']' || ch == '}' { depth -= 1; }
        else if ch == ',' && depth == 0 { active += 1; }
        i += 1;
    }

    out.append("{\"signatures\":[");
    var si: u16 = 0;
    while si < c.sigs_len {
        let sig = g_ls_sigs[(c.sigs_off + si) as i64];
        if si > 0 { out.push(','); }
        out.append("{\"label\":");
        sh_append_json_quoted(out, lsp_str(sig.label));
        if sig.doc.len > 0 {
            out.append(",\"documentation\":{\"kind\":\"markdown\",\"value\":");
            sh_append_json_quoted(out, lsp_str(sig.doc));
            out.push('}');
        }
        out.append(",\"parameters\":[");
        var pi: u16 = 0;
        while pi < sig.params_len {
            if pi > 0 { out.push(','); }
            out.append("{\"label\":");
            sh_append_json_quoted(out, lsp_str(g_ls_sig_params[(sig.params_off + pi) as i64]));
            out.push('}');
            pi += 1;
        }
        out.append("]}");
        si += 1;
    }
    out.push(']');

    let ufcs_add: i64 = if c.ufcs { 1 } else { 0 };
    var nargs = c.written_args + ufcs_add;
    let dyn_args = if active > 0 { active + 1 + ufcs_add } else { ufcs_add };
    if dyn_args > nargs { nargs = dyn_args; }
    var asig = c.active_sig as i64;
    if c.dyn_builtin && c.builtin_base >= 0 {
        asig = c.builtin_base;
        var bi = c.builtin_base as i64;
        while bi < c.sigs_len {
            let sg = g_ls_sigs[c.sigs_off + bi];
            if nargs >= sg.minargs && nargs <= sg.maxargs {
                asig = bi;
                break;
            }
            bi += 1;
        }
    }
    var aparam = active + ufcs_add;
    if asig >= 0 && asig < c.sigs_len {
        let sg = g_ls_sigs[c.sigs_off + asig];
        if sg.variadic && sg.params_len > 0 && aparam >= sg.params_len {
            aparam = (sg.params_len as i64) - 1;
        }
    }
    out.append(",\"activeSignature\":");
    format(out, asig);
    out.append(",\"activeParameter\":");
    format(out, aparam);
    out.push('}');
    return true;
}

// ============================================================================
// Cross-Root References, Rename & Call Hierarchy
// ============================================================================

struct LspRefHit {
    snap_id: i32 = -1,
    f_idx:   i64 = -1,
    o_idx:   i64 = -1,
}

fn lsp_collect_refs(loc: LspLocated, def_file: i32, def_start: u32, hits: LspRefHit[>..]&) {
    let base_snap = g_ls_snaps[loc.snap_id as i64];
    let tf = g_ls_files[(base_snap.files_off + (def_file as u32)) as i64];
    let tkey = lsp_str(tf.key);
    let ttext = lsp_str(tf.text);

    var seen_uri: LspStr[>..] = [];
    var seen_txt: LspStr[>..] = [];

    var pass: i32 = 0;
    while pass < 2 {
        let want_cfg = pass == 0;
        var ri: i64 = 0;
        while ri < g_lw_roots.len {
            let r = g_lw_roots[ri];
            if r.configured == want_cfg && r.snap_id >= 0 {
                let snap = g_ls_snaps[r.snap_id as i64];
                var match_fi: i32 = -1;
                var fi:       u32 = 0;
                while fi < snap.files_len {
                    let sf = g_ls_files[(snap.files_off + fi) as i64];
                    if lsp_str_eq(sf.key, tkey) && lsp_str_eq(sf.text, ttext) {
                        match_fi = fi as i32;
                        break;
                    }
                    fi += 1;
                }
                if match_fi >= 0 {
                    fi = 0;
                    while fi < snap.files_len {
                        let f_abs = (snap.files_off + fi) as i64;
                        let sf = g_ls_files[f_abs];
                        var text_ok = true;
                        var found_u = false;
                        var ui: i64 = 0;
                        while ui < seen_uri.len {
                            if lsp_str_eq_sp(seen_uri[ui], sf.uri) {
                                found_u = true;
                                if !lsp_str_eq_sp(seen_txt[ui], sf.text) { text_ok = false; }
                                break;
                            }
                            ui += 1;
                        }
                        if !found_u {
                            seen_uri.push(sf.uri);
                            seen_txt.push(sf.text);
                        }
                        if text_ok {
                            var oi: u32 = 0;
                            while oi < sf.occs_len {
                                let o_abs = (sf.occs_off + oi) as i64;
                                let o = g_ls_occs[o_abs];
                                if o.def_file == match_fi && o.def_start == def_start {
                                    hits.push(LspRefHit { snap_id: r.snap_id, f_idx: f_abs, o_idx: o_abs });
                                }
                                oi += 1;
                            }
                        }
                        fi += 1;
                    }
                }
            }
            ri += 1;
        }
        pass += 1;
    }
}

fn lsp_q_references(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok { return false; }
    let f = g_ls_files[loc.f_idx];
    let oi = lsp_file_occ_at(f, loc.offset);
    if oi < 0 { return false; }
    let o = g_ls_occs[oi];
    if o.def_file < 0 { return false; }
    let ctx = json::member(params, "context");
    let with_decl, _ = json::as_bool(json::member(ctx, "includeDeclaration"));
    var hits: LspRefHit[>..] = [];
    lsp_collect_refs(loc, o.def_file, o.def_start, hits);
    var seen_uri: LspStr[>..] = [];
    var seen_st:  u32[>..]    = [];
    out.push('[');
    var first = true;
    var hi: i64 = 0;
    while hi < hits.len {
        let hf = g_ls_files[hits[hi].f_idx];
        let ho = g_ls_occs[hits[hi].o_idx];
        if with_decl || !ho.is_decl {
            var dup = false;
            var si: i64 = 0;
            while si < seen_uri.len {
                if seen_st[si] == ho.start && lsp_str_eq_sp(seen_uri[si], hf.uri) { dup = true; break; }
                si += 1;
            }
            if !dup {
                seen_uri.push(hf.uri);
                seen_st.push(ho.start);
                if !first { out.push(','); }
                first = false;
                lsp_j_loc(out, hf, ho.start, ho.start + ho.len);
            }
        }
        hi += 1;
    }
    out.push(']');
    return true;
}

fn lsp_q_rename(params: json::Node?, out: u8[>..]&, err_out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok {
        err_out.append("the file has not been analyzed yet");
        return false;
    }
    let newname, _ = json::as_string(json::member(params, "newName"));
    if !lsp_is_identifier(newname) || lsp_is_keyword(newname) {
        err_out.push('\'');
        err_out.append(newname);
        err_out.append("' is not a name a declaration can have");
        return false;
    }
    let f = g_ls_files[loc.f_idx];
    let oi = lsp_file_occ_at(f, loc.offset);
    if oi < 0 {
        let text = lsp_str(f.text);
        let ws, we = lsp_word_bounds_at(text, loc.offset);
        let word = text[ws..we];
        if lsp_is_keyword(word) {
            err_out.push('\'');
            err_out.append(word);
            err_out.append("' is a keyword");
        } else {
            err_out.append("there is no name to rename here");
        }
        return false;
    }
    let o = g_ls_occs[oi];
    let leaf = lsp_leaf_of(lsp_str(o.name));
    if o.def_file < 0 {
        err_out.push('\'');
        err_out.append(leaf);
        if o.is_builtin_use { err_out.append("' is a builtin"); }
        else { err_out.append("' has no declaration to rename"); }
        return false;
    }
    let snap = g_ls_snaps[loc.snap_id as i64];
    let tf = g_ls_files[(snap.files_off + (o.def_file as u32)) as i64];
    let tftxt = lsp_str(tf.text);
    let ts = o.def_start as i64;
    let te = ts + o.def_len;
    if te > tftxt.len || !sh_bytes_eq(tftxt[ts..te], leaf) {
        err_out.push('\'');
        err_out.append(leaf);
        err_out.append("' is a name the compiler gives, not one declared");
        return false;
    }

    var hits: LspRefHit[>..] = [];
    lsp_collect_refs(loc, o.def_file, o.def_start, hits);

    // Group unique edit spans by URI
    var u_uris: LspStr[>..] = [];
    var u_fidx: i64[>..]    = [];
    var e_u:    i64[>..]    = [];
    var e_s:    u32[>..]    = [];
    var e_e:    u32[>..]    = [];
    var hi:     i64         = 0;
    while hi < hits.len {
        let hf = g_ls_files[hits[hi].f_idx];
        let ho = g_ls_occs[hits[hi].o_idx];
        var ui: i64 = -1;
        var j:  i64 = 0;
        while j < u_uris.len {
            if lsp_str_eq_sp(u_uris[j], hf.uri) { ui = j; break; }
            j += 1;
        }
        if ui < 0 {
            ui = u_uris.len;
            u_uris.push(hf.uri);
            u_fidx.push(hits[hi].f_idx);
        }
        let hnm = lsp_str(ho.name);
        let hl = lsp_leaf_of(hnm);
        let rs = ho.start + ((hnm.len - hl.len) as u32);
        let re = ho.start + ho.len;
        var dup = false;
        j = 0;
        while j < e_u.len {
            if e_u[j] == ui && e_s[j] == rs && e_e[j] == re { dup = true; break; }
            j += 1;
        }
        if !dup {
            e_u.push(ui);
            e_s.push(rs);
            e_e.push(re);
        }
        hi += 1;
    }

    // Shadowing/capture conflict check
    let decl_oi = lsp_file_occ_at(tf, o.def_start);
    let is_local = decl_oi >= 0 && (g_ls_occs[decl_oi].kind == LO_LOCAL ||
                                    g_ls_occs[decl_oi].kind == LO_PARAM ||
                                    g_ls_occs[decl_oi].kind == LO_BINDER);
    if !sh_bytes_eq(newname, leaf) {
        var ri: i64 = 0;
        while ri < g_lw_roots.len {
            let rsid = g_lw_roots[ri].snap_id;
            if rsid >= 0 {
                let rsnap = g_ls_snaps[rsid as i64];
                var fi: u32 = 0;
                while fi < rsnap.files_len {
                    let rf = g_ls_files[(rsnap.files_off + fi) as i64];
                    if !is_local || lsp_str_eq_sp(rf.uri, tf.uri) {
                        var in_edits = false;
                        var ui: i64 = 0;
                        while ui < u_uris.len {
                            if lsp_str_eq_sp(u_uris[ui], rf.uri) { in_edits = true; break; }
                            ui += 1;
                        }
                        var coi: u32 = 0;
                        while coi < rf.occs_len {
                            let co = g_ls_occs[(rf.occs_off + coi) as i64];
                            if sh_bytes_eq(lsp_leaf_of(lsp_str(co.name)), newname) &&
                               (in_edits || (co.is_decl && co.kind != LO_LOCAL && co.kind != LO_PARAM &&
                                             co.kind != LO_BINDER && co.kind != LO_GENERIC)) {
                                   let ln = sh_lsp_line_of(lsp_file_line_starts(rf), co.start) + 1;
                                   err_out.push('\'');
                                   err_out.append(newname);
                                   err_out.append("' is already used at ");
                                   err_out.append(lsp_str(rf.uri));
                                   err_out.push(':');
                                   format(err_out, ln);
                                   err_out.append("; renaming could change what it refers to");
                                   return false;
                               }
                            coi += 1;
                        }
                    }
                    fi += 1;
                }
            }
            ri += 1;
        }
    }

    out.append("{\"changes\":{");
    var ui: i64 = 0;
    while ui < u_uris.len {
        if ui > 0 { out.push(','); }
        sh_append_json_quoted(out, lsp_str(u_uris[ui]));
        out.append(":[");
        let ef = g_ls_files[u_fidx[ui]];
        var first_e = true;
        var ei: i64 = 0;
        while ei < e_u.len {
            if e_u[ei] == ui {
                if !first_e { out.push(','); }
                first_e = false;
                out.append("{\"range\":");
                lsp_j_range(out, ef, e_s[ei], e_e[ei]);
                out.append(",\"newText\":");
                sh_append_json_quoted(out, newname);
                out.push('}');
            }
            ei += 1;
        }
        out.push(']');
        ui += 1;
    }
    out.append("}}");
    return true;
}

// ============================================================================
// Call Hierarchy
// ============================================================================

fn lsp_fn_ext_at_place(snap: LspSnap, fileidx: i32, name_start: u32) -> i64 {
    var i: u32 = 0;
    while i < snap.fn_exts_len {
        let idx = (snap.fn_exts_off + i) as i64;
        let fe = g_ls_fn_exts[idx];
        if fe.has_name && fe.fileidx == fileidx && fe.name_start == name_start { return idx; }
        i += 1;
    }
    return -1;
}

fn lsp_enclosing_fn_ext(snap: LspSnap, fileidx: i32, offset: u32) -> i64 {
    var best: i64 = -1;
    var i:    u32 = 0;
    while i < snap.fn_exts_len {
        let idx = (snap.fn_exts_off + i) as i64;
        let fe = g_ls_fn_exts[idx];
        if fe.fileidx == fileidx && fe.start <= offset && offset < fe.end {
            if best < 0 || fe.start >= g_ls_fn_exts[best].start { best = idx; }
        }
        i += 1;
    }
    return best;
}

fn lsp_write_call_item(out: u8[>..]&, snap: LspSnap, fe_idx: i64) {
    let fe = g_ls_fn_exts[fe_idx];
    let f = g_ls_files[(snap.files_off + (fe.fileidx as u32)) as i64];
    out.append("{\"name\":");
    sh_append_json_quoted(out, lsp_str(fe.name));
    out.append(",\"kind\":");
    format(out, LSK_FUNCTION as i64);
    out.append(",\"detail\":");
    sh_append_json_quoted(out, lsp_str(fe.header));
    out.append(",\"uri\":");
    sh_append_json_quoted(out, lsp_str(f.uri));
    out.append(",\"range\":");
    lsp_j_range(out, f, fe.start, fe.end);
    out.append(",\"selectionRange\":");
    if fe.has_name {
        lsp_j_range(out, f, fe.name_start, fe.name_start + fe.name_len);
    } else {
        lsp_j_range(out, f, fe.start, fe.start);
    }
    out.push('}');
}

fn lsp_fn_of_ch_item(params: json::Node?) -> LspLocated, i64 {
    let item = json::member(params, "item");
    let sel = json::member(item, "selectionRange");
    let start = json::member(sel, "start");
    let uri, ok_u = json::as_string(json::member(item, "uri"));
    guard start else { return LspLocated {}, -1; }
    if !ok_u || uri.len == 0 { return LspLocated {}, -1; }
    var rawp: u8[>..] = [];
    sh_lsp_path_of_uri(uri, rawp);
    var canon: u8[>..] = [];
    var key:   u8[>..] = [];
    lsp_host_canon_and_key(rawp[..], canon, key);
    let sid, fidx = lsp_ws_locate_key(key[..]);
    if sid < 0 || fidx < 0 { return LspLocated {}, -1; }
    let snap = g_ls_snaps[sid as i64];
    let f_abs = (snap.files_off + (fidx as u32)) as i64;
    let f = g_ls_files[f_abs];
    let ln, _ = json::as_i64(json::member(start, "line"));
    let ch, _ = json::as_i64(json::member(start, "character"));
    let off = lsp_offset_of_pos(lsp_str(f.text), lsp_file_line_starts(f), ln, ch, g_lw_utf8);
    let oi = lsp_file_occ_at(f, off);
    if oi < 0 { return LspLocated {}, -1; }
    let o = g_ls_occs[oi];
    if o.def_file < 0 { return LspLocated {}, -1; }
    let fe_idx = lsp_fn_ext_at_place(snap, o.def_file, o.def_start);
    return LspLocated { ok: fe_idx >= 0, snap_id: sid, fileidx: fidx, f_idx: f_abs, offset: off }, fe_idx;
}

fn lsp_q_prepare_call_hierarchy(params: json::Node?, out: u8[>..]&) -> bool {
    let loc = lsp_locate(params, true);
    if !loc.ok { return false; }
    let snap = g_ls_snaps[loc.snap_id as i64];
    let f = g_ls_files[loc.f_idx];
    let oi = lsp_file_occ_at(f, loc.offset);
    if oi < 0 { return false; }
    let o = g_ls_occs[oi];
    if o.def_file < 0 { return false; }
    let fe_idx = lsp_fn_ext_at_place(snap, o.def_file, o.def_start);
    if fe_idx < 0 { return false; }
    out.push('[');
    lsp_write_call_item(out, snap, fe_idx);
    out.push(']');
    return true;
}

struct LspCallGrp {
    snap_id: i32 = -1,
    fe_idx:  i64 = -1,
    f_idx:   i64 = -1,
}

fn lsp_emit_call_groups(out: u8[>..]&, key: const u8[:], grps: const LspCallGrp[:],
                        r_g: const i64[:], r_s: const u32[:], r_e: const u32[:]) {
    out.push('[');
    var gi: i64 = 0;
    while gi < grps.len {
        if gi > 0 { out.push(','); }
        let g = grps[gi];
        out.append("{\"");
        out.append(key);
        out.append("\":");
        lsp_write_call_item(out, g_ls_snaps[g.snap_id as i64], g.fe_idx);
        out.append(",\"fromRanges\":[");
        let rf = g_ls_files[g.f_idx];
        var first_r = true;
        var ri: i64 = 0;
        while ri < r_g.len {
            if r_g[ri] == gi {
                if !first_r { out.push(','); }
                first_r = false;
                lsp_j_range(out, rf, r_s[ri], r_e[ri]);
            }
            ri += 1;
        }
        out.append("]}");
        gi += 1;
    }
    out.push(']');
}

fn lsp_add_call_grp(grps: LspCallGrp[>..]&, r_g: i64[>..]&, r_s: u32[>..]&, r_e: u32[>..]&,
                    snap_id: i32, fe_idx: i64, f_idx: i64, s: u32, e: u32) {
    let snap = g_ls_snaps[snap_id as i64];
    let fe = g_ls_fn_exts[fe_idx];
    let fe_uri = g_ls_files[(snap.files_off + (fe.fileidx as u32)) as i64].uri;
    var gi: i64 = -1;
    var i:  i64 = 0;
    while i < grps.len {
        let g = grps[i];
        let gfe = g_ls_fn_exts[g.fe_idx];
        let guri = g_ls_files[(g_ls_snaps[g.snap_id as i64].files_off + (gfe.fileidx as u32)) as i64].uri;
        if gfe.start == fe.start && lsp_str_eq_sp(guri, fe_uri) { gi = i; break; }
        i += 1;
    }
    if gi < 0 {
        gi = grps.len;
        grps.push(LspCallGrp { snap_id: snap_id, fe_idx: fe_idx, f_idx: f_idx });
    }
    i = 0;
    while i < r_g.len {
        if r_g[i] == gi && r_s[i] == s && r_e[i] == e { return; }
        i += 1;
    }
    r_g.push(gi);
    r_s.push(s);
    r_e.push(e);
}

fn lsp_q_incoming_calls(params: json::Node?, out: u8[>..]&) -> bool {
    let loc, fe_idx = lsp_fn_of_ch_item(params);
    if !loc.ok || fe_idx < 0 { return false; }
    let target = g_ls_fn_exts[fe_idx];
    var hits: LspRefHit[>..] = [];
    lsp_collect_refs(loc, target.fileidx, target.name_start, hits);
    var grps: LspCallGrp[>..] = [];
    var r_g:  i64[>..]        = [];
    var r_s:  u32[>..]        = [];
    var r_e:  u32[>..]        = [];
    var hi:   i64             = 0;
    while hi < hits.len {
        let ho = g_ls_occs[hits[hi].o_idx];
        if ho.callee {
            let hf = g_ls_files[hits[hi].f_idx];
            let hsnap = g_ls_snaps[hits[hi].snap_id as i64];
            let caller = lsp_enclosing_fn_ext(hsnap, hf.fileidx, ho.start);
            if caller >= 0 {
                lsp_add_call_grp(grps, r_g, r_s, r_e, hits[hi].snap_id, caller, hits[hi].f_idx,
                                 ho.start, ho.start + ho.len);
            }
        }
        hi += 1;
    }
    lsp_emit_call_groups(out, "from", grps[..], r_g[..], r_s[..], r_e[..]);
    return true;
}

fn lsp_q_outgoing_calls(params: json::Node?, out: u8[>..]&) -> bool {
    let loc, fe_idx = lsp_fn_of_ch_item(params);
    if !loc.ok || fe_idx < 0 { return false; }
    let snap = g_ls_snaps[loc.snap_id as i64];
    let target = g_ls_fn_exts[fe_idx];
    let f_abs = (snap.files_off + (target.fileidx as u32)) as i64;
    let f = g_ls_files[f_abs];
    var grps: LspCallGrp[>..] = [];
    var r_g:  i64[>..]        = [];
    var r_s:  u32[>..]        = [];
    var r_e:  u32[>..]        = [];
    var oi:   u32             = 0;
    while oi < f.occs_len {
        let o = g_ls_occs[(f.occs_off + oi) as i64];
        if o.start >= target.start && o.start < target.end && o.callee && o.def_file >= 0 {
            if lsp_enclosing_fn_ext(snap, target.fileidx, o.start) == fe_idx {
                let callee = lsp_fn_ext_at_place(snap, o.def_file, o.def_start);
                if callee >= 0 {
                    lsp_add_call_grp(grps, r_g, r_s, r_e, loc.snap_id, callee, f_abs,
                                     o.start, o.start + o.len);
                }
            }
        }
        oi += 1;
    }
    lsp_emit_call_groups(out, "to", grps[..], r_g[..], r_s[..], r_e[..]);
    return true;
}
