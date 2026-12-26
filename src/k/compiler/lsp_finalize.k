// Pure-K LSP — post-typecheck snapshot finalizer (`src/lsp_features.h`).
// Precomputes hover, definition, semantic tokens, signature help, inlay hints,
// code lenses, document/workspace symbols, call hierarchy extents, and
// completion tables into compact persistent `g_ls_*` pools.

import strutil;
import .token;
import .ast;
import .builtins;
import .program;
import .resolve;
import .clone;
import .tc_state;
import .tc_types;
import .lsp_builtins;
import .lsp_analysis;
import .lsp_meta;
import lsp_rpc;
import lsp_features;

fn lsp_field_fileidx(field_id: u32) -> i32 {
    if field_id == NO_ID { return -1; }
    var si: i64 = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        if field_id >= st.fields_off && field_id < st.fields_off + st.fields_len {
            return st.fileidx;
        }
        si += 1;
    }
    var ei: i64 = 0;
    while ei < g_ast_enums.len {
        let en = g_ast_enums[ei];
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            if field_id >= v.fields_off && field_id < v.fields_off + v.fields_len {
                return en.fileidx;
            }
            vi += 1;
        }
        ei += 1;
    }
    return -1;
}

fn lsp_gparam_fileidx(gp_id: u32) -> i32 {
    if gp_id == NO_ID { return -1; }
    var i: i64 = 0;
    while i < g_ast_fns.len {
        let sf = g_ast_fns[i];
        if gp_id >= sf.generics_off && gp_id < sf.generics_off + sf.generics_len { return sf.fileidx; }
        i += 1;
    }
    i = 0;
    while i < g_ast_structs.len {
        let st = g_ast_structs[i];
        if gp_id >= st.generics_off && gp_id < st.generics_off + st.generics_len { return st.fileidx; }
        i += 1;
    }
    i = 0;
    while i < g_ast_enums.len {
        let en = g_ast_enums[i];
        if gp_id >= en.generics_off && gp_id < en.generics_off + en.generics_len { return en.fileidx; }
        i += 1;
    }
    return -1;
}

fn lsp_place_of_field(field_id: u32) -> LspPlace {
    if field_id == NO_ID || field_id >= g_ast_fields.len { return LspPlace {}; }
    let fidx = lsp_field_fileidx(field_id);
    let fld = g_ast_fields[field_id as i64];
    return lsp_lb_place_of_line(fidx, fld.line, fld.col, fld.name.len);
}

fn lsp_place_of_variant(en_id: u32, var_idx: u32) -> LspPlace {
    if en_id >= g_ast_enums.len { return LspPlace {}; }
    let en = g_ast_enums[en_id as i64];
    if var_idx >= en.vars_len { return LspPlace {}; }
    let v = g_ast_variants[(en.vars_off + var_idx) as i64];
    return lsp_lb_place_of_line(en.fileidx, v.line, v.col, v.name.len);
}

fn lsp_append_doc_text(out: u8[>..]&, doc: AstSpan) {
    if doc.len == 0 { return; }
    sh_lsp_doc_text(ast_str(doc), out);
}

fn lsp_append_exemplar_note(doc: u8[>..]&, is_ex: bool) {
    if !is_ex { return; }
    if doc.len > 0 { doc.append("\n\n"); }
    doc.append("In an exemplar instantiation: nothing instantiates this function, so each type parameter stands for an opaque type of its own.");
}

fn lsp_append_not_checked(doc: u8[>..]&, orig_nid: u32) {
    if doc.len > 0 { doc.append("\n\n"); }
    if lsp_in_exemplar(orig_nid) {
        doc.append("Not checked: the exemplar instantiation ends before this code.");
    } else {
        doc.append("Not checked: no instantiation reaches this code.");
    }
}

fn lsp_fmt_overloads_hover(fns: const u32[:], hdr: u8[>..]&, doc: u8[>..]&) {
    var i: i64 = 0;
    while i < fns.len {
        if i > 0 { hdr.push('\n'); }
        lsp_fmt_fn_header(hdr, fns[i]);
        i += 1;
    }
    if fns.len > 0 { lsp_append_doc_text(doc, g_ast_fns[fns[0] as i64].doc); }
}

fn lsp_fmt_builtin_call_hover(orig_call: u32, bi: i8, hdr: u8[>..]&, extra: u8[>..]&, doc: u8[>..]&) {
    let s = lsp_builtin_forms_str(bi);
    let fs = lsp_parse_builtin_forms(bi);
    doc.append(lsp_builtin_doc(bi));
    var matched_idx: i32 = -1;
    if orig_call != NO_ID && orig_call < g_ast_nodes.len {
        let cn = g_ast_nodes[orig_call as i64];
        let cd = g_ast_calls[cn.b as i64];
        let ufcs = cn.a != NO_ID && g_ast_nodes[cn.a as i64].kind == NK_DOT;
        let nargs = (cd.args_len as i32) + (if ufcs { 1 } else { 0 });
        matched_idx = lsp_match_builtin_form(fs, nargs);
    }
    if matched_idx >= 0 {
        let f = if matched_idx == 0 { fs.f0 } else { fs.f1 };
        hdr.append("builtin fn ");
        hdr.append(s[f.text_s..f.text_e]);
        var lines: LspStr[>..] = [];
        var first_ex = false;
        var got_first = false;
        var lbuf: u8[>..] = [];
        fn add_bc(cl: u32, ex: bool, bi: i8, f: LspBuiltinForm, lbuf: u8[>..]&,
                  lines: LspStr[>..]&, got_first: bool&, first_ex: bool&) {
            if cl == NO_ID || cl >= g_tc_nbi.len || g_tc_nbi[cl as i64] != bi { return; }
            if !lsp_fmt_builtin_call_line(bi, f, cl, lbuf) { return; }
            if !got_first { got_first = true; first_ex = ex; }
            var i: i64 = 0;
            while i < lines.len {
                if lsp_str_eq(lines[i], lbuf[..]) { return; }
                i += 1;
            }
            lines.push(lsp_str_add(lbuf[..]));
        }
        add_bc(orig_call, false, bi, f, lbuf, lines, got_first, first_ex);
        if orig_call != NO_ID && orig_call < g_lb_clone_head.len {
            var c = g_lb_clone_head[orig_call as i64];
            while c >= 0 {
                let lnk = g_lb_clones[c as i64];
                add_bc(lnk.clone_nid, lnk.exemplar, bi, f, lbuf, lines, got_first, first_ex);
                c = lnk.next;
            }
        }
        var li: i64 = 0;
        while li < lines.len {
            if li == 4 {
                extra.append("\n... ");
                format(extra, lines.len - 4);
                extra.append(" more");
                break;
            }
            if li > 0 { extra.push('\n'); }
            extra.append(lsp_str(lines[li]));
            li += 1;
        }
        if got_first { lsp_append_exemplar_note(doc, first_ex); }
    } else {
        lsp_append_builtin_header(hdr, bi);
    }
}

fn lsp_finalize_occ(ro: LspRawOcc) -> LspOcc {
    var o = LspOcc {
        kind:    ro.kind,
        callee:  ro.callee,
        is_decl: ro.kind >= LO_FN,
        is_var:  ro.is_var,
        start:   ro.start,
        len:     ro.len,
        name:    lsp_str_add(ast_str(ro.name)),
    };
    var hdr:   u8[>..] = [];
    var extra: u8[>..] = [];
    var doc:   u8[>..] = [];
    var def = LspPlace {};
    let k = ro.kind;
    let ro_mod: u8 = if ro.is_var { 0 } else { LSM_READONLY };

    if k == LO_FN {
        o.sem_type = LST_FUNCTION;
        o.sem_mods = LSM_DECLARATION;
        def = lsp_lb_place_of_fn(ro.decl_id);
        lsp_fmt_fn_header(hdr, ro.decl_id);
        lsp_append_doc_text(doc, g_ast_fns[ro.decl_id as i64].doc);
        lsp_fmt_specs_text(extra, ro.decl_id, 4);
    } else if k == LO_STRUCT {
        o.sem_type = LST_STRUCT;
        o.sem_mods = LSM_DECLARATION;
        def = lsp_lb_place_of_struct(ro.decl_id);
        lsp_fmt_decl_struct(hdr, ro.decl_id);
        lsp_append_doc_text(doc, g_ast_structs[ro.decl_id as i64].doc);
    } else if k == LO_ENUM {
        o.sem_type = LST_ENUM;
        o.sem_mods = LSM_DECLARATION;
        def = lsp_lb_place_of_enum(ro.decl_id);
        lsp_fmt_decl_enum(hdr, ro.decl_id);
        lsp_append_doc_text(doc, g_ast_enums[ro.decl_id as i64].doc);
    } else if k == LO_ALIAS {
        o.sem_type = LST_TYPE;
        o.sem_mods = LSM_DECLARATION;
        def = lsp_lb_place_of_alias(ro.decl_id);
        lsp_fmt_decl_alias(hdr, ro.decl_id);
        lsp_append_doc_text(doc, g_ast_aliases[ro.decl_id as i64].doc);
    } else if k == LO_FIELD {
        o.sem_type = LST_PROPERTY;
        o.sem_mods = LSM_DECLARATION | ro_mod;
        def = lsp_place_of_field(ro.decl_id);
        let fld = g_ast_fields[ro.decl_id as i64];
        if fld.is_const { hdr.append("let "); }
        hdr.append(ast_str(fld.name));
        hdr.append(": ");
        lsp_fmt_type_into(hdr, fld.type_id);
        lsp_append_doc_text(doc, fld.doc);
    } else if k == LO_VARIANT {
        o.sem_type = LST_ENUMMEMBER;
        o.sem_mods = LSM_DECLARATION;
        def = lsp_place_of_variant(ro.decl_id, ro.sub_id);
        lsp_fmt_variant_header(hdr, ro.decl_id, ro.sub_id);
        let en = g_ast_enums[ro.decl_id as i64];
        lsp_append_doc_text(doc, g_ast_variants[(en.vars_off + ro.sub_id) as i64].doc);
    } else if k == LO_PARAM {
        o.sem_type = LST_PARAMETER;
        o.sem_mods = LSM_DECLARATION | ro_mod;
        let sf = g_ast_fns[ro.decl_id as i64];
        let pm = g_ast_params[(sf.params_off + ro.sub_id) as i64];
        def = lsp_lb_place_of_line(sf.fileidx, pm.line, pm.col, pm.name.len);
        hdr.append("parameter ");
        if pm.is_var { hdr.append("var "); }
        hdr.append(ast_str(pm.name));
        if pm.type_id != NO_ID {
            hdr.append(": ");
            lsp_fmt_type_into(hdr, pm.type_id);
        } else {
            let normal_lim = if g_tc_exemplar_base != NO_ID && g_tc_exemplar_base <= g_tc_specs.len {
                g_tc_exemplar_base as i64
            } else { g_tc_specs.len };
            var seen: LspStr[>..] = [];
            var tbuf: u8[>..]     = [];
            var si:   i64         = 0;
            while si < normal_lim {
                let sp = g_tc_specs[si];
                if sp.fn_id == ro.decl_id && (sp.flags & SPF_ISFUNVAL) == 0 && ro.sub_id < sp.argtypes_len {
                    tbuf.clear();
                    lsp_fmt_type_into(tbuf, g_tc_type_ids[(sp.argtypes_off + ro.sub_id) as i64]);
                    var dup = false;
                    var j: i64 = 0;
                    while j < seen.len { if lsp_str_eq(seen[j], tbuf[..]) { dup = true; break; } j += 1; }
                    if !dup {
                        seen.push(lsp_str_add(tbuf[..]));
                        if seen.len <= 4 {
                            if extra.len > 0 { extra.push('\n'); }
                            extra.append(ast_str(pm.name));
                            extra.append(": ");
                            extra.append(tbuf[..]);
                        }
                    }
                }
                si += 1;
            }
            if seen.len == 0 {
                si = normal_lim;
                while si < g_tc_specs.len {
                    let sp = g_tc_specs[si];
                    if sp.fn_id == ro.decl_id && sp.exemplar_fn == ro.decl_id && ro.sub_id < sp.argtypes_len {
                        extra.append(ast_str(pm.name));
                        extra.append(": ");
                        lsp_fmt_type_into(extra, g_tc_type_ids[(sp.argtypes_off + ro.sub_id) as i64]);
                        if sp.body != NO_ID { lsp_append_exemplar_note(doc, true); }
                        seen.push(lsp_str_add("1"));
                        break;
                    }
                    si += 1;
                }
            }
            if seen.len == 0 { doc.append("Not checked: no instantiation reaches this code."); }
        }
    } else if k == LO_GENERIC {
        o.sem_type = LST_TYPEPARAMETER;
        o.sem_mods = LSM_DECLARATION;
        let gp = g_ast_gparams[ro.sub_id as i64];
        def = lsp_lb_place_of_line(ro.fileidx, gp.line, gp.col, gp.name.len);
        hdr.append("type parameter ");
        hdr.append(ast_str(gp.name));
        if gp.bound != NO_ID {
            hdr.append(": ");
            lsp_fmt_type_into(hdr, gp.bound);
        }
    } else if k == LO_GLOBAL || k == LO_LOCAL {
        o.sem_type = LST_VARIABLE;
        o.sem_mods = LSM_DECLARATION | ro_mod;
        def = LspPlace { fileidx: ro.fileidx, start: ro.start, len: ro.len };
        let gn = g_ast_nodes[ro.nid as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        let idx = ro.index as u32;
        var found_vid = lsp_vardecl_vid_at(ro.nid, idx);
        var found_ex = false;
        if (found_vid == NO_ID || g_tc_vars[found_vid as i64].type_id == NO_ID) && ro.nid < g_lb_clone_head.len {
            found_vid = NO_ID;
            var c = g_lb_clone_head[ro.nid as i64];
            while c >= 0 {
                let lnk = g_lb_clones[c as i64];
                let cv = lsp_vardecl_vid_at(lnk.clone_nid, idx);
                if cv != NO_ID && g_tc_vars[cv as i64].type_id != NO_ID {
                    found_vid = cv;
                    found_ex = lnk.exemplar;
                    break;
                }
                c = lnk.next;
            }
        }
        hdr.append(lsp_var_kw(gn.flags));
        hdr.append(ast_str(g_ast_spans[(vd.names_off + idx) as i64]));
        hdr.append(": ");
        if found_vid != NO_ID && g_tc_vars[found_vid as i64].type_id != NO_ID {
            lsp_fmt_type_into(hdr, g_tc_vars[found_vid as i64].type_id);
        } else if vd.type_id != NO_ID {
            lsp_fmt_type_into(hdr, vd.type_id);
        } else {
            hdr.push('?');
        }
        lsp_append_doc_text(doc, vd.doc);
        if found_vid != NO_ID { lsp_append_exemplar_note(doc, found_ex); }
        else if k == LO_LOCAL { lsp_append_not_checked(doc, ro.nid); }
    } else if k == LO_BINDER {
        o.sem_type = LST_VARIABLE;
        o.sem_mods = LSM_DECLARATION | ro_mod;
        def = LspPlace { fileidx: ro.fileidx, start: ro.start, len: ro.len };
        hdr.append(ast_str(ro.name));
        let bn = g_ast_nodes[ro.nid as i64];
        var bty = NO_ID;
        var found_ex = false;
        if bn.kind == NK_FORLOOP {
            fn for_vid(nid: u32, idx: i32) -> u32 {
                if nid == NO_ID || nid >= g_ast_nodes.len { return NO_ID; }
                let fn_n = g_ast_nodes[nid as i64];
                if idx != 0 {
                    return if fn_n.b < g_tc_for_idx.len { g_tc_for_idx[fn_n.b as i64] } else { NO_ID };
                }
                return if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
            }
            var fv = for_vid(ro.nid, ro.index);
            if fv == NO_ID && ro.nid < g_lb_clone_head.len {
                var c = g_lb_clone_head[ro.nid as i64];
                while c >= 0 {
                    let lnk = g_lb_clones[c as i64];
                    let cv = for_vid(lnk.clone_nid, ro.index);
                    if cv != NO_ID { fv = cv; found_ex = lnk.exemplar; break; }
                    c = lnk.next;
                }
            }
            if fv != NO_ID { bty = g_tc_vars[fv as i64].type_id; }
        } else if bn.kind == NK_MATCHEXPR {
            fn match_bvid(nid: u32, idx: i32) -> u32 {
                if nid == NO_ID || nid >= g_ast_nodes.len { return NO_ID; }
                let mn = g_ast_nodes[nid as i64];
                if idx < 0 || (idx as u32) >= mn.c { return NO_ID; }
                let ai = (mn.b + (idx as u32)) as i64;
                return if ai < g_tc_arm_binder.len { g_tc_arm_binder[ai] } else { NO_ID };
            }
            var mv = match_bvid(ro.nid, ro.index);
            if mv == NO_ID && ro.nid < g_lb_clone_head.len {
                var c = g_lb_clone_head[ro.nid as i64];
                while c >= 0 {
                    let lnk = g_lb_clones[c as i64];
                    let cv = match_bvid(lnk.clone_nid, ro.index);
                    if cv != NO_ID { mv = cv; found_ex = lnk.exemplar; break; }
                    c = lnk.next;
                }
            }
            if mv != NO_ID { bty = g_tc_vars[mv as i64].type_id; }
        } else if bn.kind == NK_CONSTFOR || bn.kind == NK_CONSTIF {
            var seen_t: LspStr[>..] = [];
            var tbuf:   u8[>..]     = [];
            var vi:     i64         = 0;
            while vi < g_lb_def_place.len {
                let dp = g_lb_def_place[vi];
                if dp.fileidx == ro.fileidx && dp.start == ro.start && g_tc_vars[vi].type_id != NO_ID {
                    tbuf.clear();
                    lsp_fmt_type_into(tbuf, g_tc_vars[vi].type_id);
                    var dup = false;
                    var j: i64 = 0;
                    while j < seen_t.len { if lsp_str_eq(seen_t[j], tbuf[..]) { dup = true; break; } j += 1; }
                    if !dup {
                        seen_t.push(lsp_str_add(tbuf[..]));
                        if extra.len == 0 { extra.append("// in the arms generated:"); }
                        extra.push('\n');
                        extra.append(ast_str(ro.name));
                        extra.append(": ");
                        extra.append(tbuf[..]);
                    }
                }
                vi += 1;
            }
        }
        if bty != NO_ID {
            hdr.append(": ");
            lsp_fmt_type_into(hdr, bty);
        }
        lsp_append_exemplar_note(doc, found_ex);
    } else if k == LO_INIT {
        o.sem_type = LST_PROPERTY;
        let fid = lsp_field_of_init(ro.nid, ro.name);
        if fid != NO_ID {
            def = lsp_place_of_field(fid);
            let fld = g_ast_fields[fid as i64];
            if fld.is_const { hdr.append("let "); }
            hdr.append(ast_str(fld.name));
            hdr.append(": ");
            lsp_fmt_type_into(hdr, fld.type_id);
            lsp_append_doc_text(doc, fld.doc);
        }
    } else if k == LO_TYPE {
        let t = g_ast_types[ro.tid as i64];
        var written: u8[>..] = [];
        lsp_fmt_type_into(written, ro.tid);
        if t.kind == TY_STRUCT && t.sub < g_ast_structs.len {
            let st = g_ast_structs[t.sub as i64];
            if st.is_unknown {
                hdr.append("unknown type ");
                hdr.append(written[..]);
            } else {
                o.sem_type = LST_STRUCT;
                def = lsp_lb_place_of_struct(t.sub);
                lsp_fmt_decl_struct(hdr, t.sub);
                lsp_append_doc_text(doc, st.doc);
                if st.generics_len > 0 { extra.append(written[..]); }
            }
        } else if t.kind == TY_ENUM && t.sub < g_ast_enums.len {
            o.sem_type = LST_ENUM;
            def = lsp_lb_place_of_enum(t.sub);
            lsp_fmt_decl_enum(hdr, t.sub);
            lsp_append_doc_text(doc, g_ast_enums[t.sub as i64].doc);
            if g_ast_enums[t.sub as i64].generics_len > 0 { extra.append(written[..]); }
        } else if t.kind == TY_VARIANT && t.sub != NO_ID {
            o.sem_type = LST_ENUMMEMBER;
            let et = g_ast_types[t.sub as i64];
            if et.kind == TY_ENUM && et.sub < g_ast_enums.len && t.variant_idx < g_ast_enums[et.sub as i64].vars_len {
                def = lsp_place_of_variant(et.sub, t.variant_idx);
                lsp_fmt_variant_header(hdr, et.sub, t.variant_idx);
                let en = g_ast_enums[et.sub as i64];
                lsp_append_doc_text(doc, g_ast_variants[(en.vars_off + t.variant_idx) as i64].doc);
            } else {
                hdr.append(written[..]);
            }
        } else if t.kind == TY_GENERIC {
            o.sem_type = LST_TYPEPARAMETER;
            hdr.append("type parameter ");
            hdr.append(written[..]);
            let gpid = lsp_generic_at(ro.fileidx, ro.start, ast_str(t.name));
            if gpid != NO_ID {
                let gp = g_ast_gparams[gpid as i64];
                def = lsp_lb_place_of_line(lsp_gparam_fileidx(gpid), gp.line, gp.col, gp.name.len);
            }
        } else {
            hdr.append(written[..]);
        }
    } else if k == LO_IDENT {
        let idn = g_ast_nodes[ro.nid as i64];
        let nm = ast_str(idn.text);
        let ns = ast_str(idn.ns);
        let pat_en = if ro.nid < g_lb_pat_enum.len { g_lb_pat_enum[ro.nid as i64] } else { NO_ID };
        if pat_en != NO_ID {
            let pvi = g_lb_pat_vi[ro.nid as i64];
            o.sem_type = LST_ENUMMEMBER;
            def = lsp_place_of_variant(pat_en, pvi);
            lsp_fmt_variant_header(hdr, pat_en, pvi);
            lsp_append_doc_text(doc, g_ast_variants[(g_ast_enums[pat_en as i64].vars_off + pvi) as i64].doc);
        } else {
            let ci_nid, ci_ex = lsp_resolved_ident(ro.nid);
            if ci_nid != NO_ID {
                let cfl = g_tc_nflags[ci_nid as i64];
                if (cfl & TCNF_FIELDREF) != 0 {
                    let fid = g_tc_naux[ci_nid as i64];
                    let fld = g_ast_fields[fid as i64];
                    o.sem_type = LST_PROPERTY;
                    o.sem_mods = if fld.is_const { LSM_READONLY } else { 0 };
                    def = lsp_place_of_field(fid);
                    if fld.is_const { hdr.append("let "); }
                    hdr.append(ast_str(fld.name));
                    hdr.append(": ");
                    lsp_fmt_type_into(hdr, fld.type_id);
                    lsp_append_doc_text(doc, fld.doc);
                } else if (cfl & TCNF_FNREF) != 0 {
                    let fn_id = g_tc_naux[ci_nid as i64];
                    o.sem_type = LST_FUNCTION;
                    def = lsp_lb_place_of_fn(fn_id);
                    lsp_fmt_fn_header(hdr, fn_id);
                    lsp_append_doc_text(doc, g_ast_fns[fn_id as i64].doc);
                } else {
                    let vid = g_tc_nsym[ci_nid as i64];
                    let vd = g_tc_vars[vid as i64];
                    o.sem_type = if (vd.flags & VF_ISPARAM) != 0 { LST_PARAMETER } else { LST_VARIABLE };
                    o.sem_mods = if (vd.flags & VF_ISVAR) != 0 { 0 } else { LSM_READONLY };
                    def = lsp_place_of_vardef(vid);
                    lsp_fmt_vardef_header(hdr, vid);
                    let vdnid = lsp_vardecl_of_vid(vid);
                    if vdnid != NO_ID {
                        lsp_append_doc_text(doc, g_ast_vardecls[g_ast_nodes[vdnid as i64].b as i64].doc);
                    }
                    // Types across distinct specializations (up to 4)
                    var tseen: LspStr[>..] = [];
                    var tbuf:  u8[>..]     = [];
                    fn add_t(cn: u32, tbuf: u8[>..]&, tseen: LspStr[>..]&) {
                        if cn == NO_ID || cn >= g_tc_nty.len || g_tc_nty[cn as i64] == NO_ID || tseen.len >= 4 { return; }
                        tbuf.clear();
                        lsp_fmt_type_into(tbuf, g_tc_nty[cn as i64]);
                        var i: i64 = 0;
                        while i < tseen.len { if lsp_str_eq(tseen[i], tbuf[..]) { return; } i += 1; }
                        tseen.push(lsp_str_add(tbuf[..]));
                    }
                    add_t(ro.nid, tbuf, tseen);
                    if ro.nid < g_lb_clone_head.len {
                        var c = g_lb_clone_head[ro.nid as i64];
                        while c >= 0 { add_t(g_lb_clones[c as i64].clone_nid, tbuf, tseen); c = g_lb_clones[c as i64].next; }
                    }
                    if tseen.len > 1 {
                        extra.append("// in other instantiations:");
                        var ti: i64 = 0;
                        while ti < tseen.len {
                            extra.push('\n');
                            extra.append(ast_str(vd.name));
                            extra.append(": ");
                            extra.append(lsp_str(tseen[ti]));
                            ti += 1;
                        }
                    }
                    lsp_append_exemplar_note(doc, ci_ex);
                }
            } else {
                var handled = false;
                if ro.callee && ro.call_nid != NO_ID {
                    let rc, _ = lsp_resolved_call(ro.call_nid);
                    if rc != NO_ID {
                        let cfn = lsp_callee_of_call(rc);
                        if cfn != NO_ID {
                            o.sem_type = LST_FUNCTION;
                            def = lsp_lb_place_of_fn(cfn);
                            lsp_fmt_fn_header(hdr, cfn);
                            lsp_append_doc_text(doc, g_ast_fns[cfn as i64].doc);
                            lsp_fmt_specs_text(extra, cfn, 4);
                            handled = true;
                        } else if g_tc_nbi[rc as i64] >= 0 {
                            o.sem_type = LST_FUNCTION;
                            o.sem_mods = LSM_DEFAULTLIBRARY;
                            o.is_builtin_use = true;
                            lsp_fmt_builtin_call_hover(ro.call_nid, g_tc_nbi[rc as i64], hdr, extra, doc);
                            handled = true;
                        } else if (g_tc_nflags[rc as i64] & TCNF_HAS_CINFO) != 0 &&
                                  g_tc_calls[g_tc_naux[rc as i64] as i64].fv_body != NO_ID {
                            o.sem_type = LST_VARIABLE;
                            hdr.append("function value ");
                            hdr.append(nm);
                            handled = true;
                        }
                    }
                }
                if !handled {
                    let tk, tid_sym, _ = res_lookup_type(nm, ns);
                    let en_id = if tk == SYM_ENUM { tid_sym } else { NO_ID };
                    let st_id = if tk == SYM_STRUCT { tid_sym } else { NO_ID };
                    if en_id != NO_ID {
                        o.sem_type = LST_ENUM;
                        def = lsp_lb_place_of_enum(en_id);
                        lsp_fmt_decl_enum(hdr, en_id);
                        lsp_append_doc_text(doc, g_ast_enums[en_id as i64].doc);
                    } else if st_id != NO_ID {
                        o.sem_type = LST_STRUCT;
                        def = lsp_lb_place_of_struct(st_id);
                        lsp_fmt_decl_struct(hdr, st_id);
                        lsp_append_doc_text(doc, g_ast_structs[st_id as i64].doc);
                    } else {
                        var fns: u32[>..] = [];
                        lsp_local_fns_at(ro.fileidx, ro.start, nm, fns);
                        if fns.len == 0 { lsp_collect_fn_chain(tc_lookup_fn_head(nm, ns), fns); }
                        let bi = comp_lookup_builtin(lsp_global_leaf_of(nm));
                        let is_bi_fn = bi != B_NONE && (comp_builtin_meta(bi).flags & BF_PROPERTY) == 0;
                        if fns.len > 0 {
                            if ro.callee { o.sem_type = LST_FUNCTION; }
                            def = lsp_lb_place_of_fn(fns[0]);
                            lsp_fmt_overloads_hover(fns[..], hdr, doc);
                        } else if is_bi_fn {
                            o.is_builtin_use = true;
                            if ro.callee { o.sem_type = LST_FUNCTION; o.sem_mods = LSM_DEFAULTLIBRARY; }
                            lsp_append_builtin_header(hdr, bi);
                            doc.append(lsp_builtin_doc(bi));
                        } else {
                            if ro.callee { o.sem_type = LST_FUNCTION; }
                            hdr.append(nm);
                            lsp_append_not_checked(doc, ro.nid);
                        }
                    }
                }
            }
        }
    } else if k == LO_DOT {
        let dn = g_ast_nodes[ro.nid as i64];
        let dnm = ast_str(dn.text);
        let cd, cd_ex = lsp_resolved_dot(ro.nid);
        var handled = false;
        if cd != NO_ID {
            let dfl = g_tc_nflags[cd as i64];
            if (dfl & TCNF_VARIANT_CONST) != 0 {
                let ei = g_tc_nsym[cd as i64];
                let en_id = if ei < g_tc_einsts.len { g_tc_einsts[ei as i64].en_id } else { NO_ID };
                let vi = g_tc_naux[cd as i64];
                if en_id != NO_ID && en_id < g_ast_enums.len && vi < g_ast_enums[en_id as i64].vars_len {
                    o.sem_type = LST_ENUMMEMBER;
                    def = lsp_place_of_variant(en_id, vi);
                    lsp_fmt_variant_header(hdr, en_id, vi);
                    lsp_append_doc_text(doc, g_ast_variants[(g_ast_enums[en_id as i64].vars_off + vi) as i64].doc);
                    lsp_append_exemplar_note(doc, cd_ex);
                    handled = true;
                }
            } else if g_tc_nbi[cd as i64] >= 0 &&
                      (comp_builtin_meta(g_tc_nbi[cd as i64]).flags & BF_PROPERTY) != 0 {
                let bi = g_tc_nbi[cd as i64];
                o.sem_type = LST_PROPERTY;
                o.sem_mods = LSM_DEFAULTLIBRARY | LSM_READONLY;
                o.is_builtin_use = true;
                hdr.append("builtin .");
                hdr.append(lsp_builtin_name(bi));
                hdr.append(": ");
                if g_tc_nty[cd as i64] != NO_ID && g_ast_types[g_tc_nty[cd as i64] as i64].kind != TY_VOID {
                    lsp_fmt_type_into(hdr, g_tc_nty[cd as i64]);
                } else {
                    hdr.append("i64");
                }
                doc.append(lsp_builtin_doc(bi));
                lsp_append_exemplar_note(doc, cd_ex);
                handled = true;
            } else if g_tc_nsym[cd as i64] != NO_ID {
                let fid = lsp_field_of_dot(cd);
                o.sem_type = LST_PROPERTY;
                if fid != NO_ID {
                    def = lsp_place_of_field(fid);
                    let fld = g_ast_fields[fid as i64];
                    if fld.is_const { hdr.append("let "); }
                    lsp_append_doc_text(doc, fld.doc);
                }
                hdr.append(dnm);
                hdr.append(": ");
                lsp_fmt_type_into(hdr, g_tc_nty[cd as i64]);
                lsp_append_exemplar_note(doc, cd_ex);
                handled = true;
            }
        }
        if !handled && ro.callee && ro.call_nid != NO_ID {
            let rc, _ = lsp_resolved_call(ro.call_nid);
            if rc != NO_ID {
                let cfn = lsp_callee_of_call(rc);
                if cfn != NO_ID {
                    o.sem_type = LST_METHOD;
                    def = lsp_lb_place_of_fn(cfn);
                    lsp_fmt_fn_header(hdr, cfn);
                    lsp_append_doc_text(doc, g_ast_fns[cfn as i64].doc);
                    lsp_fmt_specs_text(extra, cfn, 4);
                    handled = true;
                } else if g_tc_nbi[rc as i64] >= 0 {
                    o.sem_type = LST_METHOD;
                    o.sem_mods = LSM_DEFAULTLIBRARY;
                    o.is_builtin_use = true;
                    lsp_fmt_builtin_call_hover(ro.call_nid, g_tc_nbi[rc as i64], hdr, extra, doc);
                    handled = true;
                }
            }
            if !handled {
                var ufns: u32[>..] = [];
                let ubi = lsp_resolve_ufcs(ro.fileidx, ro.start, ro.nid, ufns);
                o.sem_type = LST_METHOD;
                if ubi != B_NONE {
                    o.sem_mods = LSM_DEFAULTLIBRARY;
                    o.is_builtin_use = true;
                    lsp_append_builtin_header(hdr, ubi);
                    doc.append(lsp_builtin_doc(ubi));
                    handled = true;
                } else if ufns.len > 0 {
                    def = lsp_lb_place_of_fn(ufns[0]);
                    lsp_fmt_overloads_hover(ufns[..], hdr, doc);
                    handled = true;
                }
            }
        }
        if !handled {
            let pbi = lsp_resolve_dot_prop(ro.nid);
            o.sem_type = if ro.callee { LST_METHOD } else { LST_PROPERTY };
            if pbi != B_NONE {
                o.sem_mods = LSM_DEFAULTLIBRARY | LSM_READONLY;
                o.is_builtin_use = true;
                lsp_append_builtin_header(hdr, pbi);
                doc.append(lsp_builtin_doc(pbi));
            } else {
                hdr.push('.');
                hdr.append(dnm);
                lsp_append_not_checked(doc, ro.nid);
            }
        }
    }

    o.def_file = def.fileidx;
    o.def_start = def.start;
    o.def_len = def.len;
    o.hover_hdr = lsp_str_add(hdr[..]);
    o.hover_extra = lsp_str_add(extra[..]);
    o.hover_doc = lsp_str_add(doc[..]);
    return o;
}

// ============================================================================
// Call Finalization (SignatureHelp + Parameter Inlay Hints)
// ============================================================================

fn lsp_push_fn_sig(fn_id: u32) {
    let sf = g_ast_fns[fn_id as i64];
    var hbuf: u8[>..] = [];
    var dbuf: u8[>..] = [];
    lsp_fmt_fn_header(hbuf, fn_id);
    lsp_append_doc_text(dbuf, sf.doc);
    let poff = g_ls_sig_params.len as u32;
    var pbuf: u8[>..] = [];
    var pi:   u32     = 0;
    while pi < sf.params_len {
        let pm = g_ast_params[(sf.params_off + pi) as i64];
        pbuf.clear();
        pbuf.append(ast_str(pm.name));
        if pm.type_id != NO_ID {
            pbuf.append(": ");
            lsp_fmt_type_into(pbuf, pm.type_id);
        }
        g_ls_sig_params.push(lsp_str_add(pbuf[..]));
        pi += 1;
    }
    g_ls_sigs.push(LspSig {
        label:      lsp_str_add(hbuf[..]),
        doc:        lsp_str_add(dbuf[..]),
        params_off: poff,
        params_len: sf.params_len as u16,
        minargs:    sf.params_len as i16,
        maxargs:    sf.params_len as i16,
        variadic:   false,
        is_builtin: false,
    });
}

fn lsp_push_builtin_sigs(bi: i8) {
    let s = lsp_builtin_forms_str(bi);
    let doc = lsp_builtin_doc(bi);
    let doc_sp = lsp_str_add(doc);
    let fs = lsp_parse_builtin_forms(bi);
    var lbuf: u8[>..] = [];
    var fi:   i32     = 0;
    while fi < fs.nforms {
        let f = if fi == 0 { fs.f0 } else { fs.f1 };
        lbuf.clear();
        lbuf.append("builtin fn ");
        lbuf.append(s[f.text_s..f.text_e]);
        let poff = g_ls_sig_params.len as u32;
        var pi: i32 = 0;
        while pi < f.nparams {
            let ps, pe = lsp_bf_param_span(f, pi);
            g_ls_sig_params.push(lsp_str_add(s[ps..pe]));
            pi += 1;
        }
        g_ls_sigs.push(LspSig {
            label:      lsp_str_add(lbuf[..]),
            doc:        doc_sp,
            params_off: poff,
            params_len: f.nparams as u16,
            minargs:    f.minargs as i16,
            maxargs:    f.maxargs as i16,
            variadic:   f.variadic,
            is_builtin: true,
        });
        fi += 1;
    }
}

fn lsp_emit_param_hint(rc: LspRawCall, arg_nid: u32, pname: const u8[:], hints: LspInlayHint[>..]&) {
    if pname.len == 0 || arg_nid == NO_ID || arg_nid >= g_ast_nodes.len { return; }
    let an = g_ast_nodes[arg_nid as i64];
    if an.kind == NK_IDENT && sh_bytes_eq(lsp_leaf_of(ast_str(an.text)), pname) { return; }
    let start = if arg_nid < g_lb_node_start.len { g_lb_node_start[arg_nid as i64] } else { -1 };
    if start < 0 || (start as u32) < rc.start || (start as u32) > rc.end { return; }
    var lbuf: u8[>..] = [];
    lbuf.append(pname);
    lbuf.push(':');
    hints.push(LspInlayHint {
        offset:    start as u32,
        label:     lsp_str_add(lbuf[..]),
        kind:      LIH_PARAMETER,
        pad_right: true,
    });
}

fn lsp_finalize_call(rc: LspRawCall, hints: LspInlayHint[>..]&) -> LspCall {
    let cn = g_ast_nodes[rc.call_nid as i64];
    let cd = g_ast_calls[cn.b as i64];
    var fns: u32[>..] = [];
    var bi:  i8       = B_NONE;
    var ufcs = false;
    if cn.a != NO_ID {
        let cal = g_ast_nodes[cn.a as i64];
        if cal.kind == NK_IDENT {
            let nm = ast_str(cal.text);
            lsp_local_fns_at(rc.fileidx, rc.start, nm, fns);
            if fns.len == 0 { lsp_collect_fn_chain(tc_lookup_fn_head(nm, ast_str(cal.ns)), fns); }
            let b0 = comp_lookup_builtin(lsp_global_leaf_of(nm));
            if b0 != B_NONE && (comp_builtin_meta(b0).flags & BF_PROPERTY) == 0 { bi = b0; }
        } else if cal.kind == NK_DOT {
            ufcs = true;
            let bc = lsp_resolved_builtin_call(rc.call_nid);
            if bc != NO_ID {
                bi = g_tc_nbi[bc as i64];
            } else {
                bi = lsp_resolve_ufcs(rc.fileidx, rc.start, cn.a, fns);
            }
        }
    }

    let soff = g_ls_sigs.len as u32;
    var fi: i64 = 0;
    while fi < fns.len { lsp_push_fn_sig(fns[fi]); fi += 1; }
    let bi_base = (g_ls_sigs.len as u32 - soff) as i16;
    if bi != B_NONE { lsp_push_builtin_sigs(bi); }
    let slen = (g_ls_sigs.len as u32 - soff) as u16;

    var active_sig: i16 = 0;
    var dyn_bi = false;
    let sc = lsp_specialized_call(rc.call_nid);
    let bc = lsp_resolved_builtin_call(rc.call_nid);
    if sc != NO_ID {
        let sfn = lsp_callee_of_call(sc);
        var i: i64 = 0;
        while i < fns.len {
            if fns[i] == sfn { active_sig = i as i16; break; }
            i += 1;
        }
    } else if bi != B_NONE && (bc != NO_ID || fns.len == 0) {
        dyn_bi = true;
        active_sig = bi_base;
    }

    // Parameter inlay hints
    let first: u32 = if ufcs { 1 } else { 0 };
    let written = rc.written_args as u32;
    if sc != NO_ID {
        let sfn = lsp_callee_of_call(sc);
        if sfn != NO_ID {
            let sf = g_ast_fns[sfn as i64];
            var i: u32 = 0;
            while i < written && i + first < sf.params_len && i < cd.args_len {
                let pm = g_ast_params[(sf.params_off + i + first) as i64];
                lsp_emit_param_hint(rc, g_ast_node_ids[(cd.args_off + i) as i64], ast_str(pm.name), hints);
                i += 1;
            }
        }
    } else if bc != NO_ID {
        let bkind = g_tc_nbi[bc as i64];
        let bm = comp_builtin_meta(bkind);
        let skip_recv = first == 0 && (bm.flags & BF_MEMBER) != 0;
        let min_wr: u32 = if skip_recv { 3 } else { 2 };
        if written >= min_wr {
            let s = lsp_builtin_forms_str(bkind);
            let fs = lsp_parse_builtin_forms(bkind);
            let mi = lsp_match_builtin_form(fs, (first + written) as i32);
            var i: u32 = if skip_recv { 1 } else { 0 };
            while i < written && i < cd.args_len {
                let arg_nid = g_ast_node_ids[(cd.args_off + i) as i64];
                if (bkind == B_THREAD_SPAWN || bkind == B_THREAD_SPAWN_CONTAINED) && i + first >= 1 {
                    let wsp = if bc < g_tc_nsym.len { g_tc_nsym[bc as i64] } else { NO_ID };
                    if wsp != NO_ID && wsp < g_tc_specs.len {
                        let wsf = g_ast_fns[g_tc_specs[wsp as i64].fn_id as i64];
                        let pi = i + first - 1;
                        if pi < wsf.params_len {
                            lsp_emit_param_hint(rc, arg_nid, ast_str(g_ast_params[(wsf.params_off + pi) as i64].name), hints);
                        }
                    }
                } else if mi >= 0 {
                    let fm = if mi == 0 { fs.f0 } else { fs.f1 };
                    let pidx = (i + first) as i32;
                    if pidx < fm.nparams && !(fm.variadic && pidx == fm.nparams - 1) {
                        let ps, pe = lsp_bf_param_span(fm, pidx);
                        let ns, ne = lsp_bf_param_name(s, ps, pe);
                        lsp_emit_param_hint(rc, arg_nid, s[ns..ne], hints);
                    }
                }
                i += 1;
            }
        }
    }

    return LspCall {
        start:        rc.start,
        end:          rc.end,
        ufcs:         ufcs,
        written_args: rc.written_args,
        sigs_off:     soff,
        sigs_len:     slen,
        active_sig:   active_sig,
        builtin_base: bi_base,
        dyn_builtin:  dyn_bi,
    };
}

// ============================================================================
// Type Inlay Hints, Document Symbols, Code Lenses, Scopes & Member Completions
// ============================================================================

fn lsp_emit_type_inlay_hint(ro: LspRawOcc, hints: LspInlayHint[>..]&) {
    if ro.kind != LO_LOCAL && ro.kind != LO_GLOBAL { return; }
    let gn = g_ast_nodes[ro.nid as i64];
    let vd = g_ast_vardecls[gn.b as i64];
    if vd.type_id != NO_ID { return; }
    let idx = ro.index as u32;
    var first_ty: u8[>..] = [];
    var tbuf:     u8[>..] = [];
    var cnt:      i32     = 0;
    var unknown = false;
    fn consider(nid: u32, idx: u32, tbuf: u8[>..]&, first_ty: u8[>..]&, cnt: i32&, unknown: bool&) {
        let vid = lsp_vardecl_vid_at(nid, idx);
        if vid == NO_ID { return; }
        let tid = g_tc_vars[vid as i64].type_id;
        if tid == NO_ID { return; }
        if tc_is_opaque(tid) && ast_span_eq_str(g_ast_types[tid as i64].name, "?") { unknown = true; }
        tbuf.clear();
        lsp_fmt_type_into(tbuf, tid);
        if cnt == 0 {
            first_ty.append(tbuf[..]);
            cnt = 1;
        } else if !sh_bytes_eq(first_ty[..], tbuf[..]) {
            cnt = 2;
        }
    }
    consider(ro.nid, idx, tbuf, first_ty, cnt, unknown);
    if ro.nid < g_lb_clone_head.len {
        var c = g_lb_clone_head[ro.nid as i64];
        while c >= 0 {
            consider(g_lb_clones[c as i64].clone_nid, idx, tbuf, first_ty, cnt, unknown);
            c = g_lb_clones[c as i64].next;
        }
    }
    if cnt != 1 || unknown { return; }
    var lbuf: u8[>..] = [];
    lbuf.append(": ");
    lbuf.append(first_ty[..]);
    hints.push(LspInlayHint {
        offset:    ro.start + ro.len,
        label:     lsp_str_add(lbuf[..]),
        kind:      LIH_TYPE,
        pad_right: false,
    });
}

recursive fn lsp_collect_nested_dsyms(nid: u32, fidx: i32, parent: i32, base: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL {
        let sf = g_ast_fns[n.a as i64];
        let s, e = lsp_lb_extent_in(fidx, n.line, n.col, n.end_line, n.end_col);
        let p = lsp_lb_place_of_fn(n.a);
        let my_idx = ((g_ls_dsyms.len as u32) - base) as i32;
        g_ls_dsyms.push(LspDSym {
            name:      lsp_str_add(ast_str(sf.name)),
            kind:      LSK_FUNCTION,
            start:     if s >= 0 { s as u32 } else { 0 },
            end:       if e >= 0 { e as u32 } else { 0 },
            sel_start: p.start,
            sel_len:   p.len,
            has_sel:   p.fileidx == fidx,
            parent:    parent,
        });
        if sf.body != NO_ID { lsp_collect_nested_dsyms(sf.body, fidx, my_idx, base); }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { lsp_collect_nested_dsyms(g_ast_node_ids[(n.a + i) as i64], fidx, parent, base); i += 1; }
        lsp_collect_nested_dsyms(n.c, fidx, parent, base);
    } else if k == NK_IFEXPR {
        lsp_collect_nested_dsyms(n.a, fidx, parent, base);
        lsp_collect_nested_dsyms(n.b, fidx, parent, base);
        lsp_collect_nested_dsyms(n.c, fidx, parent, base);
    } else if k == NK_WHILE {
        lsp_collect_nested_dsyms(n.a, fidx, parent, base);
        lsp_collect_nested_dsyms(n.b, fidx, parent, base);
    } else if k == NK_FORLOOP {
        lsp_collect_nested_dsyms(g_ast_fors[n.b as i64].body, fidx, parent, base);
    } else if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c { lsp_collect_nested_dsyms(g_ast_arms[(n.b + i) as i64].body, fidx, parent, base); i += 1; }
    } else if k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_DEFER {
        lsp_collect_nested_dsyms(n.a, fidx, parent, base);
    } else if k == NK_FUNVAL {
        lsp_collect_nested_dsyms(g_ast_funvals[n.b as i64].body, fidx, parent, base);
    }
}

fn lsp_finalize_file_dsyms(fidx: i32) -> u32, u32 {
    let base = g_ls_dsyms.len as u32;
    var di: i64 = 0;
    while di < g_ast_topdecls.len {
        let dnid = g_ast_topdecls[di];
        let dn = g_ast_nodes[dnid as i64];
        if dn.fileidx != fidx { di += 1; continue; }
        let s, e = lsp_lb_extent_in(fidx, dn.line, dn.col, dn.end_line, dn.end_col);
        let es: u32 = if s >= 0 { s as u32 } else { 0 };
        let ee: u32 = if e >= 0 { e as u32 } else { 0 };
        if dn.kind == NK_FNDECL {
            lsp_collect_nested_dsyms(dnid, fidx, -1, base);
        } else if dn.kind == NK_STRUCTDECL {
            let st = g_ast_structs[dn.a as i64];
            let p = lsp_lb_place_of_struct(dn.a);
            let pi = ((g_ls_dsyms.len as u32) - base) as i32;
            g_ls_dsyms.push(LspDSym {
                name:      lsp_str_add(ast_str(st.name)),
                kind:      LSK_STRUCT,
                start:     es,
                end:       ee,
                sel_start: p.start,
                sel_len:   p.len,
                has_sel:   p.fileidx == fidx,
                parent:    -1,
            });
            var fi: u32 = 0;
            while fi < st.fields_len {
                let fld = g_ast_fields[(st.fields_off + fi) as i64];
                if !fld.is_pad {
                    let fp = lsp_lb_place_of_line(fidx, fld.line, fld.col, fld.name.len);
                    g_ls_dsyms.push(LspDSym {
                        name:      lsp_str_add(ast_str(fld.name)),
                        kind:      LSK_FIELD,
                        start:     fp.start,
                        end:       fp.start + fp.len,
                        sel_start: fp.start,
                        sel_len:   fp.len,
                        has_sel:   fp.fileidx == fidx,
                        parent:    pi,
                    });
                }
                fi += 1;
            }
        } else if dn.kind == NK_ENUMDECL {
            let en = g_ast_enums[dn.a as i64];
            let p = lsp_lb_place_of_enum(dn.a);
            let pi = ((g_ls_dsyms.len as u32) - base) as i32;
            g_ls_dsyms.push(LspDSym {
                name:      lsp_str_add(ast_str(en.name)),
                kind:      LSK_ENUM,
                start:     es,
                end:       ee,
                sel_start: p.start,
                sel_len:   p.len,
                has_sel:   p.fileidx == fidx,
                parent:    -1,
            });
            var vi: u32 = 0;
            while vi < en.vars_len {
                let v = g_ast_variants[(en.vars_off + vi) as i64];
                let vp = lsp_lb_place_of_line(fidx, v.line, v.col, v.name.len);
                g_ls_dsyms.push(LspDSym {
                    name:      lsp_str_add(ast_str(v.name)),
                    kind:      LSK_ENUMMEMBER,
                    start:     vp.start,
                    end:       vp.start + vp.len,
                    sel_start: vp.start,
                    sel_len:   vp.len,
                    has_sel:   vp.fileidx == fidx,
                    parent:    pi,
                });
                vi += 1;
            }
        } else if dn.kind == NK_ALIASDECL {
            let al = g_ast_aliases[dn.a as i64];
            let p = lsp_lb_place_of_alias(dn.a);
            g_ls_dsyms.push(LspDSym {
                name:      lsp_str_add(ast_str(al.name)),
                kind:      LSK_TYPEPARAMETER,
                start:     es,
                end:       ee,
                sel_start: p.start,
                sel_len:   p.len,
                has_sel:   p.fileidx == fidx,
                parent:    -1,
            });
        } else if dn.kind == NK_VARDECL {
            let vd = g_ast_vardecls[dn.b as i64];
            let vkind: u8 = if (dn.flags & NF_FLAG1) != 0 { LSK_VARIABLE } else { LSK_CONSTANT };
            var ni: u32 = 0;
            while ni < vd.names_len {
                let p = lsp_lb_place_of_vardecl_name(dnid, ni as i32);
                g_ls_dsyms.push(LspDSym {
                    name:      lsp_str_add(ast_str(g_ast_spans[(vd.names_off + ni) as i64])),
                    kind:      vkind,
                    start:     es,
                    end:       ee,
                    sel_start: p.start,
                    sel_len:   p.len,
                    has_sel:   p.fileidx == fidx,
                    parent:    -1,
                });
                ni += 1;
            }
        }
        di += 1;
    }
    return base, (g_ls_dsyms.len as u32) - base;
}

recursive fn lsp_collect_fn_exts_walk(nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL {
        let sf = g_ast_fns[n.a as i64];
        if n.fileidx >= 0 && n.fileidx < g_lb_files.len {
            let s, e = lsp_lb_extent_in(n.fileidx, n.line, n.col, n.end_line, n.end_col);
            let p = lsp_lb_place_of_fn(n.a);
            var hbuf: u8[>..] = [];
            lsp_fmt_fn_header(hbuf, n.a);
            g_ls_fn_exts.push(LspFnExt {
                fileidx:    n.fileidx,
                start:      if s >= 0 { s as u32 } else { 0 },
                end:        if e >= 0 { e as u32 } else { 0 },
                name_start: p.start,
                name_len:   p.len,
                has_name:   p.fileidx == n.fileidx,
                name:       lsp_str_add(ast_str(sf.name)),
                header:     lsp_str_add(hbuf[..]),
            });
        }
        if sf.body != NO_ID { lsp_collect_fn_exts_walk(sf.body); }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { lsp_collect_fn_exts_walk(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        lsp_collect_fn_exts_walk(n.c);
    } else if k == NK_IFEXPR {
        lsp_collect_fn_exts_walk(n.a);
        lsp_collect_fn_exts_walk(n.b);
        lsp_collect_fn_exts_walk(n.c);
    } else if k == NK_WHILE {
        lsp_collect_fn_exts_walk(n.a);
        lsp_collect_fn_exts_walk(n.b);
    } else if k == NK_FORLOOP {
        lsp_collect_fn_exts_walk(g_ast_fors[n.b as i64].body);
    } else if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c { lsp_collect_fn_exts_walk(g_ast_arms[(n.b + i) as i64].body); i += 1; }
    } else if k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_DEFER {
        lsp_collect_fn_exts_walk(n.a);
    } else if k == NK_FUNVAL {
        lsp_collect_fn_exts_walk(g_ast_funvals[n.b as i64].body);
    }
}

fn lsp_finalize_file_clenses(fidx: i32) -> u32, u32 {
    let base = g_ls_clenses.len as u32;
    var di: i64 = 0;
    while di < g_ast_topdecls.len {
        let dnid = g_ast_topdecls[di];
        let dn = g_ast_nodes[dnid as i64];
        if dn.kind != NK_FNDECL || dn.fileidx != fidx { di += 1; continue; }
        let sf = g_ast_fns[dn.a as i64];
        let p = lsp_lb_place_of_fn(dn.a);
        if p.fileidx != fidx { di += 1; continue; }
        let is_gen = tc_fn_is_generic(dn.a);
        let is_main = ast_span_eq_str(sf.qname, "main") || (sf.flags & FNF_ASYNC_MAIN) != 0;
        let is_af = (sf.flags & FNF_ABORTFREE) != 0 && (sf.flags & FNF_INHERIT_AF) == 0;
        let is_cf = (sf.flags & FNF_CHECKFREE) != 0 && (sf.flags & FNF_INHERIT_CF) == 0;
        let is_tot = (sf.flags & FNF_TOTAL) != 0 && (sf.flags & FNF_INHERIT_TOT) == 0;
        let is_nw = (sf.flags & FNF_NOWRAP) != 0;
        let is_ma = (sf.flags & FNF_MAY_ABORT) != 0;
        let is_pure = (sf.flags & FNF_PURE) != 0;
        let is_proof = (sf.flags2 & FNF2_PROOF) != 0;
        let is_spec = (sf.flags & FNF_SPEC) != 0 && !is_proof;
        let is_opaque = (sf.flags2 & FNF2_OPAQUE) != 0;
        let is_broadcast = (sf.flags2 & FNF2_BROADCAST) != 0;
        if is_gen || is_main || is_af || is_cf || is_tot || is_nw || is_ma || is_pure ||
           is_spec || is_proof || is_opaque || is_broadcast || sf.contracts_len > 0 {
            let loff = g_ls_cl_lines.len as u32;
            if is_gen {
                var lines: LspStr[>..] = [];
                lsp_collect_spec_lines(dn.a, lines);
                var li: i64 = 0;
                while li < lines.len { g_ls_cl_lines.push(lines[li]); li += 1; }
            }
            let llen = (g_ls_cl_lines.len as u32) - loff;
            g_ls_clenses.push(LspCodeLens {
                start:         p.start,
                len:           p.len,
                qname:         lsp_str_add(ast_str(sf.qname)),
                is_main:       is_main,
                is_gen:        is_gen,
                is_checkfree:  is_cf,
                is_abortfree:  is_af,
                is_total:      is_tot,
                is_nowrap:     is_nw,
                is_may_abort:  is_ma,
                is_pure:       is_pure,
                is_spec:       is_spec,
                is_proof:      is_proof,
                is_opaque:     is_opaque,
                is_broadcast:  is_broadcast,
                contracts_len: sf.contracts_len,
                lines_off:     loff,
                lines_len:     llen,
            });
        }
        di += 1;
    }
    return base, (g_ls_clenses.len as u32) - base;
}

recursive fn lsp_collect_scope_walk(nid: u32, fidx: i32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    if n.fileidx != fidx { return; }
    let bs, be = lsp_lb_extent_in(fidx, n.line, n.col, n.end_line, n.end_col);
    let k = n.kind;
    if k == NK_BLOCK && bs >= 0 && be >= bs {
        var i: u32 = 0;
        while i < n.b {
            let st = g_ast_node_ids[(n.a + i) as i64];
            let sn = g_ast_nodes[st as i64];
            let _, se = lsp_lb_extent_in(fidx, sn.line, sn.col, sn.end_line, sn.end_col);
            if se >= 0 {
                let avail = (se + 1) as u32;
                if sn.kind == NK_VARDECL && (sn.flags & NF_FLAG4) == 0 && (sn.flags & NF_FLAG5) == 0 {
                    let vd = g_ast_vardecls[sn.b as i64];
                    let vk: u8 = if (sn.flags & NF_FLAG1) != 0 { LCK_VARIABLE } else { LCK_CONSTANT };
                    var dbuf: u8[>..] = [];
                    var ni:   u32     = 0;
                    while ni < vd.names_len {
                        let nm = ast_str(g_ast_spans[(vd.names_off + ni) as i64]);
                        dbuf.clear();
                        dbuf.append(lsp_var_kw(sn.flags));
                        dbuf.append(nm);
                        g_ls_scopes.push(LspScopeEntry {
                            scope_start: bs as u32,
                            scope_end:   be as u32,
                            avail_from:  avail,
                            kind:        vk,
                            label:       lsp_str_add(nm),
                            detail:      lsp_str_add(dbuf[..]),
                        });
                        ni += 1;
                    }
                } else if sn.kind == NK_FNDECL {
                    let sf = g_ast_fns[sn.a as i64];
                    var hbuf: u8[>..] = [];
                    var docb: u8[>..] = [];
                    lsp_fmt_fn_header(hbuf, sn.a);
                    lsp_append_doc_text(docb, sf.doc);
                    g_ls_scopes.push(LspScopeEntry {
                        scope_start: bs as u32,
                        scope_end:   be as u32,
                        avail_from:  avail,
                        kind:        LCK_FUNCTION,
                        label:       lsp_str_add(ast_str(sf.name)),
                        detail:      lsp_str_add(hbuf[..]),
                        doc:         lsp_str_add(docb[..]),
                    });
                }
            }
            lsp_collect_scope_walk(st, fidx);
            i += 1;
        }
        lsp_collect_scope_walk(n.c, fidx);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        if fd.body != NO_ID {
            let bn = g_ast_nodes[fd.body as i64];
            let s0, e0 = lsp_lb_extent_in(fidx, bn.line, bn.col, bn.end_line, bn.end_col);
            if s0 >= 0 && e0 >= s0 {
                var dbuf: u8[>..] = [];
                dbuf.append("for ");
                dbuf.append(ast_str(fd.var_name));
                g_ls_scopes.push(LspScopeEntry {
                    scope_start: s0 as u32,
                    scope_end:   e0 as u32,
                    avail_from:  s0 as u32,
                    kind:        LCK_VARIABLE,
                    label:       lsp_str_add(ast_str(fd.var_name)),
                    detail:      lsp_str_add(dbuf[..]),
                });
                if fd.idx_name.len > 0 {
                    dbuf.append(", ");
                    dbuf.append(ast_str(fd.idx_name));
                    g_ls_scopes.push(LspScopeEntry {
                        scope_start: s0 as u32,
                        scope_end:   e0 as u32,
                        avail_from:  s0 as u32,
                        kind:        LCK_VARIABLE,
                        label:       lsp_str_add(ast_str(fd.idx_name)),
                        detail:      lsp_str_add(dbuf[..]),
                    });
                }
            }
            lsp_collect_scope_walk(fd.body, fidx);
        }
        return;
    }
    if k == NK_MATCHEXPR {
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            if arm.body != NO_ID {
                if arm.binder.len > 0 {
                    let bn = g_ast_nodes[arm.body as i64];
                    let s0, e0 = lsp_lb_extent_in(fidx, bn.line, bn.col, bn.end_line, bn.end_col);
                    if s0 >= 0 && e0 >= s0 {
                        var dbuf: u8[>..] = [];
                        dbuf.append("match binding ");
                        dbuf.append(ast_str(arm.binder));
                        g_ls_scopes.push(LspScopeEntry {
                            scope_start: s0 as u32,
                            scope_end:   e0 as u32,
                            avail_from:  s0 as u32,
                            kind:        LCK_VARIABLE,
                            label:       lsp_str_add(ast_str(arm.binder)),
                            detail:      lsp_str_add(dbuf[..]),
                        });
                    }
                }
                lsp_collect_scope_walk(arm.body, fidx);
            }
            i += 1;
        }
        return;
    }
    if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        if fv.body != NO_ID {
            let bn = g_ast_nodes[fv.body as i64];
            let s0, e0 = lsp_lb_extent_in(fidx, bn.line, bn.col, bn.end_line, bn.end_col);
            if s0 >= 0 && e0 >= s0 {
                if fv.params_len == 0 {
                    g_ls_scopes.push(LspScopeEntry {
                        scope_start: s0 as u32,
                        scope_end:   e0 as u32,
                        avail_from:  s0 as u32,
                        kind:        LCK_VARIABLE,
                        label:       lsp_str_add("it"),
                        detail:      lsp_str_add("the block's parameter"),
                    });
                } else {
                    var pi:   u32     = 0;
                    var dbuf: u8[>..] = [];
                    while pi < fv.params_len {
                        let pm = g_ast_params[(fv.params_off + pi) as i64];
                        dbuf.clear();
                        dbuf.append("block parameter ");
                        dbuf.append(ast_str(pm.name));
                        g_ls_scopes.push(LspScopeEntry {
                            scope_start: s0 as u32,
                            scope_end:   e0 as u32,
                            avail_from:  s0 as u32,
                            kind:        LCK_VARIABLE,
                            label:       lsp_str_add(ast_str(pm.name)),
                            detail:      lsp_str_add(dbuf[..]),
                        });
                        pi += 1;
                    }
                }
            }
            lsp_collect_scope_walk(fv.body, fidx);
        }
        return;
    }
    if k == NK_IFEXPR {
        lsp_collect_scope_walk(n.a, fidx);
        lsp_collect_scope_walk(n.b, fidx);
        lsp_collect_scope_walk(n.c, fidx);
    } else if k == NK_WHILE {
        lsp_collect_scope_walk(n.a, fidx);
        lsp_collect_scope_walk(n.b, fidx);
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { lsp_collect_scope_walk(g_ast_node_ids[(cd.args_off + i) as i64], fidx); i += 1; }
        lsp_collect_scope_walk(cd.trailing, fidx);
    } else if k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_DEFER {
        lsp_collect_scope_walk(n.a, fidx);
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { lsp_collect_scope_walk(g_ast_node_ids[(vd.inits_off + i) as i64], fidx); i += 1; }
    } else if k == NK_ASSIGN {
        lsp_collect_scope_walk(n.b, fidx);
    } else if k == NK_FNDECL {
        let sf = g_ast_fns[n.a as i64];
        if sf.body != NO_ID { lsp_collect_scope_walk(sf.body, fidx); }
    }
}

fn lsp_finalize_file_scopes(fidx: i32) -> u32, u32 {
    let base = g_ls_scopes.len as u32;
    var dbuf: u8[>..] = [];
    var fi:   i64     = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        if sf.fileidx == fidx && sf.end_line > 0 {
            let s, e = lsp_lb_extent_in(fidx, sf.line, sf.col, sf.end_line, sf.end_col);
            if s >= 0 && e >= s {
                if sf.ns.len > 0 {
                    g_ls_scopes.push(LspScopeEntry {
                        scope_start: s as u32,
                        scope_end:   e as u32,
                        avail_from:  s as u32,
                        fn_ns:       lsp_str_add(ast_str(sf.ns)),
                    });
                }
                var pi: u32 = 0;
                while pi < sf.params_len {
                    let pm = g_ast_params[(sf.params_off + pi) as i64];
                    if !ast_span_eq_str(pm.name, "__closure_env") {
                        dbuf.clear();
                        dbuf.append("parameter ");
                        if pm.is_var { dbuf.append("var "); }
                        dbuf.append(ast_str(pm.name));
                        if pm.type_id != NO_ID { dbuf.append(": "); lsp_fmt_type_into(dbuf, pm.type_id); }
                        g_ls_scopes.push(LspScopeEntry {
                            scope_start: s as u32,
                            scope_end:   e as u32,
                            avail_from:  s as u32,
                            kind:        LCK_VARIABLE,
                            label:       lsp_str_add(ast_str(pm.name)),
                            detail:      lsp_str_add(dbuf[..]),
                        });
                    }
                    pi += 1;
                }
                var gi: u32 = 0;
                while gi < sf.generics_len {
                    let gp = g_ast_gparams[(sf.generics_off + gi) as i64];
                    dbuf.clear();
                    dbuf.append("type parameter ");
                    dbuf.append(ast_str(gp.name));
                    g_ls_scopes.push(LspScopeEntry {
                        scope_start: s as u32,
                        scope_end:   e as u32,
                        avail_from:  s as u32,
                        kind:        LCK_TYPEPARAMETER,
                        label:       lsp_str_add(ast_str(gp.name)),
                        detail:      lsp_str_add(dbuf[..]),
                    });
                    gi += 1;
                }
                if sf.body != NO_ID { lsp_collect_scope_walk(sf.body, fidx); }
            }
        }
        fi += 1;
    }
    return base, (g_ls_scopes.len as u32) - base;
}

// ============================================================================
// Deduplicated Member Completion Table (`g_ls_type_mems`)
// ============================================================================

struct LspMemCacheKey {
    kind:   u8     = 0, // 0=type, 1=enum
    key:    LspStr = LspStr {},
    usens:  LspStr = LspStr {},
    grp_id: i32    = -1,
}

var g_lb_mem_cache: LspMemCacheKey[>..<] = [];

fn lsp_build_mem_group_for_node(nid: u32, fidx: i32, end_off: u32, filens: const u8[:]) -> i32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    let raw_ty = lsp_node_type_of(nid);
    if raw_ty == NO_ID {
        let n = g_ast_nodes[nid as i64];
        if n.kind == NK_IDENT {
            let en_id = tc_lookup_enum(ast_str(n.text), ast_str(n.ns));
            if en_id != NO_ID {
                let en = g_ast_enums[en_id as i64];
                let qn = ast_str(en.qname);
                var ci: i64 = 0;
                while ci < g_lb_mem_cache.len {
                    if g_lb_mem_cache[ci].kind == 1 && lsp_str_eq(g_lb_mem_cache[ci].key, qn) {
                        return g_lb_mem_cache[ci].grp_id;
                    }
                    ci += 1;
                }
                let ioff = g_ls_mem_items.len as u32;
                var hbuf: u8[>..] = [];
                var dbuf: u8[>..] = [];
                var vi:   u32     = 0;
                while vi < en.vars_len {
                    let v = g_ast_variants[(en.vars_off + vi) as i64];
                    hbuf.clear();
                    dbuf.clear();
                    lsp_fmt_variant_header(hbuf, en_id, vi);
                    lsp_append_doc_text(dbuf, v.doc);
                    g_ls_mem_items.push(LspCompItem {
                        label:  lsp_str_add(ast_str(v.name)),
                        detail: lsp_str_add(hbuf[..]),
                        doc:    lsp_str_add(dbuf[..]),
                        kind:   LCK_ENUMMEMBER,
                        group:  0,
                    });
                    vi += 1;
                }
                let gid = g_ls_type_mems.len as i32;
                g_ls_type_mems.push(LspTypeMem { items_off: ioff, items_len: (g_ls_mem_items.len as u32) - ioff });
                g_lb_mem_cache.push(LspMemCacheKey { kind: 1, key: lsp_str_add(qn), grp_id: gid });
                return gid;
            }
        }
        return -1;
    }

    let ty = lsp_deref_type(raw_ty);
    if ty == NO_ID { return -1; }
    let t = g_ast_types[ty as i64];
    if t.kind == TY_VOID || t.kind == TY_FN { return -1; }

    var tstr: u8[>..] = [];
    lsp_fmt_type_into(tstr, ty);
    var around: u32[>..] = [];
    lsp_fns_around(fidx, end_off, around);
    let usens = if around.len > 0 { ast_str(g_ast_fns[around[0] as i64].ns) } else { filens };

    var ci: i64 = 0;
    while ci < g_lb_mem_cache.len {
        let ck = g_lb_mem_cache[ci];
        if ck.kind == 0 && lsp_str_eq(ck.key, tstr[..]) && lsp_str_eq(ck.usens, usens) {
            return ck.grp_id;
        }
        ci += 1;
    }

    let ioff = g_ls_mem_items.len as u32;
    var hbuf: u8[>..] = [];
    var dbuf: u8[>..] = [];

    fn add_fields(foff: u32, flen: u32, ft_off: u32, ft_len: u32, hbuf: u8[>..]&, dbuf: u8[>..]&) {
        var i: u32 = 0;
        while i < flen {
            let fld = g_ast_fields[(foff + i) as i64];
            if !fld.is_pad {
                let ft = if i < ft_len { g_tc_type_ids[(ft_off + i) as i64] } else { fld.type_id };
                hbuf.clear();
                dbuf.clear();
                if fld.is_const { hbuf.append("let "); }
                hbuf.append(ast_str(fld.name));
                hbuf.append(": ");
                lsp_fmt_type_into(hbuf, if ft != NO_ID { ft } else { fld.type_id });
                lsp_append_doc_text(dbuf, fld.doc);
                g_ls_mem_items.push(LspCompItem {
                    label:  lsp_str_add(ast_str(fld.name)),
                    detail: lsp_str_add(hbuf[..]),
                    doc:    lsp_str_add(dbuf[..]),
                    kind:   LCK_FIELD,
                    group:  0,
                });
            }
            i += 1;
        }
    }

    if t.kind == TY_STRUCT && t.sub < g_ast_structs.len {
        let st = g_ast_structs[t.sub as i64];
        var ft_off: u32 = 0;
        var ft_len: u32 = 0;
        if ty < g_tc_ty_inst.len && g_tc_ty_inst[ty as i64] != NO_ID && g_tc_ty_inst[ty as i64] < g_tc_sinsts.len {
            let inst = g_tc_sinsts[g_tc_ty_inst[ty as i64] as i64];
            if !inst.failed { ft_off = inst.ftypes_off; ft_len = inst.ftypes_len; }
        }
        add_fields(st.fields_off, st.fields_len, ft_off, ft_len, hbuf, dbuf);
    } else if t.kind == TY_VARIANT && t.sub != NO_ID {
        let et = g_ast_types[t.sub as i64];
        if et.kind == TY_ENUM && et.sub < g_ast_enums.len && t.variant_idx < g_ast_enums[et.sub as i64].vars_len {
            let en = g_ast_enums[et.sub as i64];
            let v = g_ast_variants[(en.vars_off + t.variant_idx) as i64];
            var ft_off: u32 = 0;
            var ft_len: u32 = 0;
            if t.sub < g_tc_ty_inst.len && g_tc_ty_inst[t.sub as i64] != NO_ID && g_tc_ty_inst[t.sub as i64] < g_tc_einsts.len {
                let einst = g_tc_einsts[g_tc_ty_inst[t.sub as i64] as i64];
                if !einst.failed && t.variant_idx < einst.vft_len {
                    let run = g_tc_vruns[(einst.vft_off + t.variant_idx) as i64];
                    ft_off = run.ftypes_off;
                    ft_len = run.fields_len;
                }
            }
            add_fields(v.fields_off, v.fields_len, ft_off, ft_len, hbuf, dbuf);
        }
    }

    let rk = comp_recv_kind_of(ty);
    let tns = lsp_nominal_ns(ty);

    fn add_bis(rk: u8, hbuf: u8[>..]&) {
        if rk == 0 { return; }
        var bk: i8 = 0;
        while bk < B_COUNT {
            let bm = comp_builtin_meta(bk);
            if (bm.flags & (BF_MEMBER | BF_PROPERTY)) != 0 && (bm.recv & rk) != 0 {
                hbuf.clear();
                lsp_append_builtin_completion_detail(hbuf, bk);
                g_ls_mem_items.push(LspCompItem {
                    label:  lsp_str_add(lsp_builtin_name(bk)),
                    detail: lsp_str_add(hbuf[..]),
                    doc:    lsp_str_add(lsp_builtin_doc(bk)),
                    kind:   if (bm.flags & BF_PROPERTY) != 0 { LCK_PROPERTY } else { LCK_METHOD },
                    group:  2,
                });
            }
            bk += 1;
        }
    }

    fn add_methods(ty: u32, usens: const u8[:], tns: const u8[:], hbuf: u8[>..]&, dbuf: u8[>..]&) {
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let sf = g_ast_fns[fi];
            if (sf.flags & FNF_NESTED) == 0 && sf.params_len > 0 && sf.closure_body == NO_ID &&
               (sf.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) == 0 {
                let fns_s = ast_str(sf.ns);
                if fns_s.len == 0 || sh_bytes_eq(fns_s, usens) || sh_bytes_eq(fns_s, tns) {
                    let p0_ty = g_ast_params[sf.params_off as i64].type_id;
                    if lsp_first_param_takes(p0_ty, ty) {
                        hbuf.clear();
                        dbuf.clear();
                        lsp_fmt_fn_header(hbuf, fi as u32);
                        lsp_append_doc_text(dbuf, sf.doc);
                        g_ls_mem_items.push(LspCompItem {
                            label:  lsp_str_add(ast_str(sf.name)),
                            detail: lsp_str_add(hbuf[..]),
                            doc:    lsp_str_add(dbuf[..]),
                            kind:   LCK_METHOD,
                            group:  1,
                        });
                    }
                }
            }
            fi += 1;
        }
    }

    if t.kind == TY_ARRAY {
        add_bis(rk, hbuf);
        add_methods(ty, usens, tns, hbuf, dbuf);
    } else {
        add_methods(ty, usens, tns, hbuf, dbuf);
        add_bis(rk, hbuf);
    }

    let gid = g_ls_type_mems.len as i32;
    g_ls_type_mems.push(LspTypeMem { items_off: ioff, items_len: (g_ls_mem_items.len as u32) - ioff });
    g_lb_mem_cache.push(LspMemCacheKey {
        kind:   0,
        key:    lsp_str_add(tstr[..]),
        usens:  lsp_str_add(usens),
        grp_id: gid,
    });
    return gid;
}

// ============================================================================
// Master Snapshot Finalizer (`lsp_finalize_snapshot`)
// ============================================================================

fn lsp_finalize_snapshot(parsed: bool) -> i32 {
    if !g_lb_indexed { lsp_index_files_only(); }
    if parsed { lsp_build_clones(); }
    g_lb_mem_cache.clear();
    lsp_fn_ext_reset();

    let nfiles = g_lb_files.len;
    let files_off = g_ls_files.len as u32;

    var fi: i64 = 0;
    while fi < nfiles {
        let bf = g_lb_files[fi];
        let src = ast_str(bf.src_sp);
        let text_sp = lsp_str_add(src);
        let filens_s = if parsed { lsp_ns_of_file(fi as i32) } else { "" };
        let filens_sp = lsp_str_add(filens_s);

        // Copy line starts
        let loff = g_ls_lstarts.len as u32;
        var li: u32 = 0;
        while li < bf.lstarts_len {
            g_ls_lstarts.push(g_lb_lstarts[(bf.lstarts_off + li) as i64]);
            li += 1;
        }
        let llen = bf.lstarts_len;

        // Collect, sort, and deduplicate occurrences for file `fi`
        var f_occs: LspRawOcc[>..] = [];
        if parsed {
            var oi: i64 = 0;
            while oi < g_lb_occs.len {
                if g_lb_occs[oi].fileidx == (fi as i32) { f_occs.push(g_lb_occs[oi]); }
                oi += 1;
            }
            var a: i64 = 1;
            while a < f_occs.len {
                let cur = f_occs[a];
                var b = a - 1;
                while b >= 0 && f_occs[b].start > cur.start {
                    f_occs[b + 1] = f_occs[b];
                    b -= 1;
                }
                f_occs[b + 1] = cur;
                a += 1;
            }
        }
        let occs_off = g_ls_occs.len as u32;
        var hints: LspInlayHint[>..] = [];
        var oi:    i64               = 0;
        while oi < f_occs.len {
            if oi == 0 || f_occs[oi].start != f_occs[oi - 1].start {
                g_ls_occs.push(lsp_finalize_occ(f_occs[oi]));
                lsp_emit_type_inlay_hint(f_occs[oi], hints);
            }
            oi += 1;
        }
        let occs_len = (g_ls_occs.len as u32) - occs_off;

        // Collect & sort calls for file `fi`
        var f_calls: LspRawCall[>..] = [];
        if parsed {
            var ci: i64 = 0;
            while ci < g_lb_calls.len {
                if g_lb_calls[ci].fileidx == (fi as i32) { f_calls.push(g_lb_calls[ci]); }
                ci += 1;
            }
            var a: i64 = 1;
            while a < f_calls.len {
                let cur = f_calls[a];
                var b = a - 1;
                while b >= 0 && f_calls[b].start > cur.start {
                    f_calls[b + 1] = f_calls[b];
                    b -= 1;
                }
                f_calls[b + 1] = cur;
                a += 1;
            }
        }
        let calls_off = g_ls_calls.len as u32;
        var ci: i64 = 0;
        while ci < f_calls.len {
            g_ls_calls.push(lsp_finalize_call(f_calls[ci], hints));
            ci += 1;
        }
        let calls_len = (g_ls_calls.len as u32) - calls_off;

        // Commit inlay hints for file `fi`
        let ihints_off = g_ls_ihints.len as u32;
        var hi: i64 = 0;
        while hi < hints.len { g_ls_ihints.push(hints[hi]); hi += 1; }
        let ihints_len = (g_ls_ihints.len as u32) - ihints_off;

        // Collect & sort spans (start asc, end desc) + fold spans
        var f_spans: LspRawSpan[>..] = [];
        if parsed {
            var si: i64 = 0;
            while si < g_lb_spans.len {
                if g_lb_spans[si].fileidx == (fi as i32) { f_spans.push(g_lb_spans[si]); }
                si += 1;
            }
            var a: i64 = 1;
            while a < f_spans.len {
                let cur = f_spans[a];
                var b = a - 1;
                while b >= 0 && (f_spans[b].start > cur.start ||
                                 (f_spans[b].start == cur.start && f_spans[b].end < cur.end)) {
                    f_spans[b + 1] = f_spans[b];
                    b -= 1;
                }
                f_spans[b + 1] = cur;
                a += 1;
            }
        }
        let spans_off = g_ls_spans.len as u32;
        let folds_off = g_ls_folds.len as u32;
        var si: i64 = 0;
        while si < f_spans.len {
            let sp = f_spans[si];
            let mg = lsp_build_mem_group_for_node(sp.nid, fi as i32, sp.end, filens_s);
            g_ls_spans.push(LspSpan { start: sp.start, end: sp.end, mem_group: mg });
            if sp.is_fold {
                g_ls_folds.push(sp.start);
                g_ls_folds.push(sp.end);
            }
            si += 1;
        }
        let spans_len = (g_ls_spans.len as u32) - spans_off;
        let folds_len = (g_ls_folds.len as u32) - folds_off;

        var dsyms_off:   u32 = 0;
        var dsyms_len:   u32 = 0;
        var clenses_off: u32 = 0;
        var clenses_len: u32 = 0;
        var scopes_off:  u32 = 0;
        var scopes_len:  u32 = 0;
        if parsed {
            dsyms_off, dsyms_len = lsp_finalize_file_dsyms(fi as i32);
            clenses_off, clenses_len = lsp_finalize_file_clenses(fi as i32);
            scopes_off, scopes_len = lsp_finalize_file_scopes(fi as i32);
        }

        g_ls_files.push(LspFile {
            fileidx:     fi as i32,
            uri:         bf.uri,
            path:        bf.path,
            key:         bf.key,
            text:        text_sp,
            filens:      filens_sp,
            lstarts_off: loff,
            lstarts_len: llen,
            occs_off:    occs_off,
            occs_len:    occs_len,
            calls_off:   calls_off,
            calls_len:   calls_len,
            spans_off:   spans_off,
            spans_len:   spans_len,
            folds_off:   folds_off,
            folds_len:   folds_len,
            dsyms_off:   dsyms_off,
            dsyms_len:   dsyms_len,
            ihints_off:  ihints_off,
            ihints_len:  ihints_len,
            clenses_off: clenses_off,
            clenses_len: clenses_len,
            scopes_off:  scopes_off,
            scopes_len:  scopes_len,
        });
        fi += 1;
    }

    // Snapshot-level tables: wsyms, fn_exts, imports, ns_decls, ns_aliases, fallback fields/methods
    let wsyms_off = g_ls_wsyms.len as u32;
    let fn_exts_off = g_ls_fn_exts.len as u32;
    let imports_off = g_ls_imports.len as u32;
    let ns_decls_off = g_ls_ns_decls.len as u32;
    let ns_aliases_off = g_ls_ns_aliases.len as u32;
    let all_fields_off = g_ls_all_fields.len as u32;
    let all_methods_off = g_ls_all_meths.len as u32;

    if parsed {
        var hbuf: u8[>..] = [];
        var dbuf: u8[>..] = [];

        // Workspace symbols + ns_decls + all_methods
        var i: i64 = 0;
        while i < g_ast_fns.len {
            let sf = g_ast_fns[i];
            if (sf.flags & FNF_NESTED) == 0 && sf.closure_body == NO_ID &&
               (sf.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) == 0 {
                let p = lsp_lb_place_of_fn(i as u32);
                if p.fileidx >= 0 {
                    g_ls_wsyms.push(LspWSym {
                        name:    lsp_str_add(ast_str(sf.name)),
                        ns:      lsp_str_add(ast_str(sf.ns)),
                        kind:    LSK_FUNCTION,
                        fileidx: p.fileidx,
                        start:   p.start,
                        len:     p.len,
                    });
                }
                hbuf.clear();
                dbuf.clear();
                lsp_fmt_fn_header(hbuf, i as u32);
                lsp_append_doc_text(dbuf, sf.doc);
                let nm_sp = lsp_str_add(ast_str(sf.name));
                let h_sp = lsp_str_add(hbuf[..]);
                let d_sp = lsp_str_add(dbuf[..]);
                g_ls_ns_decls.push(LspCompItem {
                    label:  nm_sp,
                    ns:     lsp_str_add(ast_str(sf.ns)),
                    detail: h_sp,
                    doc:    d_sp,
                    kind:   LCK_FUNCTION,
                    group:  1,
                });
                if sf.params_len > 0 {
                    g_ls_all_meths.push(LspCompItem {
                        label:  nm_sp,
                        detail: h_sp,
                        doc:    d_sp,
                        kind:   LCK_METHOD,
                        group:  1,
                    });
                }
            }
            i += 1;
        }
        i = 0;
        while i < g_ast_structs.len {
            let st = g_ast_structs[i];
            if !st.is_unknown && st.closure_fn == NO_ID && !st.task_frame && st.callable_arity < 0 {
                let p = lsp_lb_place_of_struct(i as u32);
                if p.fileidx >= 0 {
                    g_ls_wsyms.push(LspWSym {
                        name:    lsp_str_add(ast_str(st.name)),
                        ns:      lsp_str_add(ast_str(st.ns)),
                        kind:    LSK_STRUCT,
                        fileidx: p.fileidx,
                        start:   p.start,
                        len:     p.len,
                    });
                }
                hbuf.clear();
                dbuf.clear();
                lsp_fmt_decl_struct(hbuf, i as u32);
                lsp_append_doc_text(dbuf, st.doc);
                g_ls_ns_decls.push(LspCompItem {
                    label:  lsp_str_add(ast_str(st.name)),
                    ns:     lsp_str_add(ast_str(st.ns)),
                    detail: lsp_str_add(hbuf[..]),
                    doc:    lsp_str_add(dbuf[..]),
                    kind:   LCK_STRUCT,
                    group:  1,
                });
                var fli: u32 = 0;
                while fli < st.fields_len {
                    let fld = g_ast_fields[(st.fields_off + fli) as i64];
                    if !fld.is_pad {
                        hbuf.clear();
                        dbuf.clear();
                        if fld.is_const { hbuf.append("let "); }
                        hbuf.append(ast_str(fld.name));
                        hbuf.append(": ");
                        lsp_fmt_type_into(hbuf, fld.type_id);
                        lsp_append_doc_text(dbuf, fld.doc);
                        g_ls_all_fields.push(LspCompItem {
                            label:  lsp_str_add(ast_str(fld.name)),
                            detail: lsp_str_add(hbuf[..]),
                            doc:    lsp_str_add(dbuf[..]),
                            kind:   LCK_FIELD,
                            group:  0,
                        });
                    }
                    fli += 1;
                }
            }
            i += 1;
        }
        i = 0;
        while i < g_ast_enums.len {
            let en = g_ast_enums[i];
            let p = lsp_lb_place_of_enum(i as u32);
            if p.fileidx >= 0 {
                g_ls_wsyms.push(LspWSym {
                    name:    lsp_str_add(ast_str(en.name)),
                    ns:      lsp_str_add(ast_str(en.ns)),
                    kind:    LSK_ENUM,
                    fileidx: p.fileidx,
                    start:   p.start,
                    len:     p.len,
                });
            }
            hbuf.clear();
            dbuf.clear();
            lsp_fmt_decl_enum(hbuf, i as u32);
            lsp_append_doc_text(dbuf, en.doc);
            g_ls_ns_decls.push(LspCompItem {
                label:  lsp_str_add(ast_str(en.name)),
                ns:     lsp_str_add(ast_str(en.ns)),
                detail: lsp_str_add(hbuf[..]),
                doc:    lsp_str_add(dbuf[..]),
                kind:   LCK_ENUM,
                group:  1,
            });
            var vi: u32 = 0;
            while vi < en.vars_len {
                let v = g_ast_variants[(en.vars_off + vi) as i64];
                var fli: u32 = 0;
                while fli < v.fields_len {
                    let fld = g_ast_fields[(v.fields_off + fli) as i64];
                    if !fld.is_pad {
                        hbuf.clear();
                        dbuf.clear();
                        if fld.is_const { hbuf.append("let "); }
                        hbuf.append(ast_str(fld.name));
                        hbuf.append(": ");
                        lsp_fmt_type_into(hbuf, fld.type_id);
                        lsp_append_doc_text(dbuf, fld.doc);
                        g_ls_all_fields.push(LspCompItem {
                            label:  lsp_str_add(ast_str(fld.name)),
                            detail: lsp_str_add(hbuf[..]),
                            doc:    lsp_str_add(dbuf[..]),
                            kind:   LCK_FIELD,
                            group:  0,
                        });
                    }
                    fli += 1;
                }
                vi += 1;
            }
            i += 1;
        }
        i = 0;
        while i < g_ast_aliases.len {
            let al = g_ast_aliases[i];
            let p = lsp_lb_place_of_alias(i as u32);
            if p.fileidx >= 0 {
                g_ls_wsyms.push(LspWSym {
                    name:    lsp_str_add(ast_str(al.name)),
                    ns:      lsp_str_add(ast_str(al.ns)),
                    kind:    LSK_TYPEPARAMETER,
                    fileidx: p.fileidx,
                    start:   p.start,
                    len:     p.len,
                });
            }
            hbuf.clear();
            dbuf.clear();
            lsp_fmt_decl_alias(hbuf, i as u32);
            lsp_append_doc_text(dbuf, al.doc);
            g_ls_ns_decls.push(LspCompItem {
                label:  lsp_str_add(ast_str(al.name)),
                ns:     lsp_str_add(ast_str(al.ns)),
                detail: lsp_str_add(hbuf[..]),
                doc:    lsp_str_add(dbuf[..]),
                kind:   LCK_TYPEPARAMETER,
                group:  1,
            });
            i += 1;
        }
        i = 0;
        while i < g_prog_globals.len {
            let gnid = g_prog_globals[i];
            let gn = g_ast_nodes[gnid as i64];
            let vd = g_ast_vardecls[gn.b as i64];
            let is_v = (gn.flags & NF_FLAG1) != 0;
            var ni: u32 = 0;
            while ni < vd.names_len {
                let nm = ast_str(g_ast_spans[(vd.names_off + ni) as i64]);
                let p = lsp_lb_place_of_vardecl_name(gnid, ni as i32);
                if p.fileidx >= 0 {
                    g_ls_wsyms.push(LspWSym {
                        name:    lsp_str_add(nm),
                        ns:      lsp_str_add(ast_str(gn.ns)),
                        kind:    if is_v { LSK_VARIABLE } else { LSK_CONSTANT },
                        fileidx: p.fileidx,
                        start:   p.start,
                        len:     p.len,
                    });
                }
                hbuf.clear();
                dbuf.clear();
                hbuf.append(lsp_var_kw(gn.flags));
                hbuf.append(nm);
                let gvid = lsp_vardecl_vid_at(gnid, ni);
                if gvid != NO_ID && g_tc_vars[gvid as i64].type_id != NO_ID {
                    hbuf.append(": ");
                    lsp_fmt_type_into(hbuf, g_tc_vars[gvid as i64].type_id);
                }
                lsp_append_doc_text(dbuf, vd.doc);
                g_ls_ns_decls.push(LspCompItem {
                    label:  lsp_str_add(nm),
                    ns:     lsp_str_add(ast_str(gn.ns)),
                    detail: lsp_str_add(hbuf[..]),
                    doc:    lsp_str_add(dbuf[..]),
                    kind:   if is_v { LCK_VARIABLE } else { LCK_CONSTANT },
                    group:  1,
                });
                ni += 1;
            }
            i += 1;
        }

        // Function extents for call hierarchy
        i = 0;
        while i < g_ast_topdecls.len {
            lsp_collect_fn_exts_walk(g_ast_topdecls[i]);
            i += 1;
        }

        // Imports (for Definition on `import ...;`)
        var imp_cbuf: u8[>..] = [];
        var imp_kbuf: u8[>..] = [];
        var imp_ubuf: u8[>..] = [];
        i = 0;
        while i < g_ast_imports.len {
            let imp = g_ast_imports[i];
            let s, e = lsp_lb_extent_in(imp.fileidx, imp.line, imp.col, imp.end_line, imp.end_col);
            if s >= 0 && i < g_prog_imp_paths.len && g_prog_imp_paths[i].len > 0 {
                let ip = ast_str(g_prog_imp_paths[i]);
                lsp_host_canon_and_key(ip, imp_cbuf, imp_kbuf);
                imp_ubuf.clear();
                sh_lsp_uri_of_path(imp_cbuf[..], imp_ubuf);
                g_ls_imports.push(LspImportRec {
                    fileidx: imp.fileidx,
                    start:   s as u32,
                    end:     e as u32,
                    key:     lsp_str_add(imp_kbuf[..]),
                    uri:     lsp_str_add(imp_ubuf[..]),
                });
            }
            i += 1;
        }

        // Namespace aliases (for `alias::` completion)
        i = 0;
        while i < g_ast_nsaliases.len {
            let na = g_ast_nsaliases[i];
            g_ls_ns_aliases.push(LspNsAliasRec {
                fileidx: na.fileidx,
                alias:   lsp_str_add(ast_str(na.name)),
                target:  lsp_str_add(ast_str(na.target)),
            });
            i += 1;
        }
    }

    let snap_id = g_ls_snaps.len as i32;
    g_ls_snaps.push(LspSnap {
        alive:           true,
        parsed:          parsed,
        files_off:       files_off,
        files_len:       nfiles as u32,
        wsyms_off:       wsyms_off,
        wsyms_len:       (g_ls_wsyms.len as u32) - wsyms_off,
        fn_exts_off:     fn_exts_off,
        fn_exts_len:     (g_ls_fn_exts.len as u32) - fn_exts_off,
        imports_off:     imports_off,
        imports_len:     (g_ls_imports.len as u32) - imports_off,
        ns_decls_off:    ns_decls_off,
        ns_decls_len:    (g_ls_ns_decls.len as u32) - ns_decls_off,
        ns_aliases_off:  ns_aliases_off,
        ns_aliases_len:  (g_ls_ns_aliases.len as u32) - ns_aliases_off,
        all_fields_off:  all_fields_off,
        all_fields_len:  (g_ls_all_fields.len as u32) - all_fields_off,
        all_methods_off: all_methods_off,
        all_methods_len: (g_ls_all_meths.len as u32) - all_methods_off,
    });
    g_lb_mem_cache.clear();
    lsp_fn_ext_reset();
    lsp_build_reset();
    return snap_id;
}
