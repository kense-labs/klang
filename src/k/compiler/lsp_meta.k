// Pure-K LSP — clone indexing, header/type formatting, and semantic resolution
// helpers (`src/lsp_analysis.h` Build + `src/lsp_features.h` helpers).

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
import lsp_features;

// ============================================================================
// Clone & Post-TC Index Building (`Analysis::Build`)
// ============================================================================

fn lsp_clone_push(orig: u32, cl: u32, exemplar: bool) {
    if orig == NO_ID || cl == NO_ID { return; }
    let oi = orig as i64;
    while g_lb_clone_head.len <= oi {
        g_lb_clone_head.push(-1);
        g_lb_clone_tail.push(-1);
    }
    let idx = g_lb_clones.len as i32;
    g_lb_clones.push(LspCloneLink { clone_nid: cl, exemplar: exemplar, next: -1 });
    if g_lb_clone_head[oi] < 0 {
        g_lb_clone_head[oi] = idx;
        g_lb_clone_tail[oi] = idx;
    } else {
        g_lb_clones[g_lb_clone_tail[oi] as i64].next = idx;
        g_lb_clone_tail[oi] = idx;
    }
}

fn lsp_bind_def_place(vid: u32, p: LspPlace) {
    if vid == NO_ID || p.fileidx < 0 { return; }
    let vi = vid as i64;
    while g_lb_def_place.len <= vi { g_lb_def_place.push(LspPlace {}); }
    g_lb_def_place[vi] = p;
}

fn lsp_bind_var_decl(vid: u32, orig_vd: u32) {
    if vid == NO_ID || orig_vd == NO_ID { return; }
    let vi = vid as i64;
    while g_lb_var_decl.len <= vi { g_lb_var_decl.push(NO_ID); }
    g_lb_var_decl[vi] = orig_vd;
}

fn lsp_bind_pat_variant(orig_nid: u32, en_id: u32, var_idx: u32) {
    if orig_nid == NO_ID || en_id == NO_ID { return; }
    let oi = orig_nid as i64;
    while g_lb_pat_enum.len <= oi {
        g_lb_pat_enum.push(NO_ID);
        g_lb_pat_vi.push(0);
    }
    g_lb_pat_enum[oi] = en_id;
    g_lb_pat_vi[oi] = var_idx;
}

fn lsp_find_funval_by_body(orig_body: u32) -> u32 {
    var i: i64 = 0;
    while i < g_lb_funvals.len {
        if g_lb_funvals[i].body_nid == orig_body { return g_lb_funvals[i].fv_nid; }
        i += 1;
    }
    return NO_ID;
}

fn lsp_vardecl_vid_at(nid: u32, idx: u32) -> u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len || nid >= g_tc_nsym.len { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_VARDECL { return NO_ID; }
    let vd = g_ast_vardecls[n.b as i64];
    if idx >= vd.names_len { return NO_ID; }
    if vd.names_len == 1 {
        return g_tc_nsym[nid as i64];
    }
    if (g_tc_nflags[nid as i64] & TCNF_CHECKED) == 0 { return NO_ID; }
    let voff = g_tc_naux[nid as i64];
    let vi = (voff + idx) as i64;
    if vi < g_tc_var_ids.len { return g_tc_var_ids[vi]; }
    return NO_ID;
}

pure fn lsp_mark_bit(exemplar: bool) -> u8
    ensures exact: result == (if exemplar { 2 } else { 1 })
{
    return if exemplar { 2 } else { 1 };
}

recursive fn lsp_mark_clone(nid: u32, exemplar: bool) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let bit = lsp_mark_bit(exemplar);
    let ni = nid as i64;
    while g_lb_mark_seen.len <= ni { g_lb_mark_seen.push(0); }
    if (g_lb_mark_seen[ni] & bit) != 0 { return; }
    g_lb_mark_seen[ni] = g_lb_mark_seen[ni] | bit;
    let orig = clone_origin_of(nid);
    if orig != nid {
        lsp_clone_push(orig, nid, exemplar);
    }
    let n = g_ast_nodes[nid as i64];
    let on = g_ast_nodes[orig as i64];
    let fidx = on.fileidx;
    let k = n.kind;

    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.names_len {
            let vid = lsp_vardecl_vid_at(nid, i);
            if vid != NO_ID {
                lsp_bind_var_decl(vid, orig);
                lsp_bind_def_place(vid, lsp_lb_place_of_vardecl_name(orig, i as i32));
            }
            i += 1;
        }
        i = 0;
        while i < vd.inits_len {
            lsp_mark_clone(g_ast_node_ids[(vd.inits_off + i) as i64], exemplar);
            i += 1;
        }
        return;
    }
    if k == NK_FORLOOP {
        if nid < g_tc_nsym.len && g_tc_nsym[nid as i64] != NO_ID {
            lsp_bind_def_place(g_tc_nsym[nid as i64], lsp_lb_place_of_for_var(orig, false));
        }
        if n.b < g_tc_for_idx.len && g_tc_for_idx[n.b as i64] != NO_ID {
            lsp_bind_def_place(g_tc_for_idx[n.b as i64], lsp_lb_place_of_for_var(orig, true));
        }
        let fd = g_ast_fors[n.b as i64];
        lsp_mark_clone(fd.iter, exemplar);
        lsp_mark_clone(fd.body, exemplar);
        return;
    }
    if k == NK_MATCHEXPR {
        lsp_mark_clone(n.a, exemplar);
        var i: u32 = 0;
        while i < n.c {
            let ai = (n.b + i) as i64;
            let arm = g_ast_arms[ai];
            if ai < g_tc_arm_binder.len && g_tc_arm_binder[ai] != NO_ID {
                let bvid = g_tc_arm_binder[ai];
                var bp = LspPlace {};
                if arm.body != NO_ID {
                    let ob = clone_origin_of(arm.body);
                    let obn = g_ast_nodes[ob as i64];
                    if obn.fileidx >= 0 && obn.fileidx < g_lb_files.len && arm.binder.len > 0 {
                        let bs = if ob < g_lb_node_start.len && g_lb_node_start[ob as i64] >= 0 {
                            g_lb_node_start[ob as i64]
                        } else {
                            lsp_lb_offset_of(obn.fileidx, obn.line, obn.col)
                        };
                        if bs >= 0 {
                            let off = lsp_scan_ident_before_sep(lsp_lb_src(obn.fileidx), bs, '=', '>', ast_str(arm.binder));
                            if off >= 0 {
                                bp = LspPlace { fileidx: obn.fileidx, start: off as u32, len: arm.binder.len };
                            }
                        }
                    }
                }
                lsp_bind_def_place(bvid, bp);
            }
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                if it.lo != NO_ID && it.lo < g_tc_nflags.len &&
                   (g_tc_nflags[it.lo as i64] & TCNF_VARIANT_CONST) != 0 {
                    let sym = g_tc_nsym[it.lo as i64];
                    let pen = if g_ast_nodes[it.lo as i64].kind == NK_DOT {
                        if sym < g_tc_einsts.len { g_tc_einsts[sym as i64].en_id } else { NO_ID }
                    } else {
                        sym
                    };
                    if pen != NO_ID && pen < g_ast_enums.len &&
                       g_tc_naux[it.lo as i64] < g_ast_enums[pen as i64].vars_len {
                        lsp_bind_pat_variant(clone_origin_of(it.lo), pen, g_tc_naux[it.lo as i64]);
                    }
                }
                lsp_mark_clone(it.lo, exemplar);
                lsp_mark_clone(it.hi, exemplar);
                pi += 1;
            }
            lsp_mark_clone(arm.body, exemplar);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID {
                let orig_fvb = clone_origin_of(ci.fv_body);
                let fv_nid = lsp_find_funval_by_body(orig_fvb);
                if fv_nid != NO_ID {
                    let fv = g_ast_funvals[g_ast_nodes[fv_nid as i64].b as i64];
                    let fv_fidx = g_ast_nodes[fv_nid as i64].fileidx;
                    var vi: u32 = 0;
                    while vi < ci.fv_params_len {
                        let pvid = g_tc_var_ids[(ci.fv_params_off + vi) as i64];
                        let pvn = g_tc_vars[pvid as i64].name;
                        var pi: u32 = 0;
                        while pi < fv.params_len {
                            let pm = g_ast_params[(fv.params_off + pi) as i64];
                            if ast_span_eq(pm.name, pvn) {
                                lsp_bind_def_place(pvid, lsp_lb_place_of_line(fv_fidx, pm.line, pm.col, pm.name.len));
                                break;
                            }
                            pi += 1;
                        }
                        vi += 1;
                    }
                }
                lsp_mark_clone(ci.fv_body, exemplar);
            }
            if ci.default_init != NO_ID { lsp_mark_clone(ci.default_init, exemplar); }
            var vai: u32 = 0;
            while vai < ci.val_args_len {
                let van = g_tc_call_args[(ci.val_args_off + vai) as i64];
                if van != NO_ID { lsp_mark_clone(van, exemplar); }
                vai += 1;
            }
        }
        let cd = g_ast_calls[n.b as i64];
        lsp_mark_clone(n.a, exemplar);
        var i: u32 = 0;
        while i < cd.args_len {
            lsp_mark_clone(g_ast_node_ids[(cd.args_off + i) as i64], exemplar);
            i += 1;
        }
        lsp_mark_clone(cd.trailing, exemplar);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { lsp_mark_clone(n.c, exemplar); }
        else if (n.flags & NF_FLAG0) != 0 {
            lsp_mark_clone(n.a, exemplar);
            lsp_mark_clone(n.b, exemplar);
        } else {
            var i: u32 = 0;
            while i < n.b { lsp_mark_clone(g_ast_node_ids[(n.a + i) as i64], exemplar); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len { lsp_mark_clone(g_ast_inits[(sd.inits_off + i) as i64].val, exemplar); i += 1; }
        lsp_mark_clone(sd.spread, exemplar);
        return;
    }
    if k == NK_UNARY || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT || k == NK_ASCAST {
        lsp_mark_clone(n.a, exemplar);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN {
        lsp_mark_clone(n.a, exemplar);
        lsp_mark_clone(n.b, exemplar);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        lsp_mark_clone(n.a, exemplar);
        lsp_mark_clone(n.b, exemplar);
        lsp_mark_clone(n.c, exemplar);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b { lsp_mark_clone(g_ast_node_ids[(n.a + i) as i64], exemplar); i += 1; }
        lsp_mark_clone(n.c, exemplar);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { lsp_mark_clone(g_ast_node_ids[(n.a + i) as i64], exemplar); i += 1; }
        return;
    }
    if k == NK_FUNVAL {
        lsp_mark_clone(g_ast_funvals[n.b as i64].body, exemplar);
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        if nid < g_tc_naux.len && g_tc_naux[nid as i64] != NO_ID {
            lsp_mark_clone(g_tc_naux[nid as i64], exemplar);
        }
        return;
    }
}

fn lsp_build_clones() {
    let normal_lim = if g_tc_exemplar_base != NO_ID && g_tc_exemplar_base <= g_tc_specs.len {
        g_tc_exemplar_base as i64
    } else {
        g_tc_specs.len
    };
    var si: i64 = 0;
    while si < normal_lim {
        if g_tc_specs[si].body != NO_ID { lsp_mark_clone(g_tc_specs[si].body, false); }
        si += 1;
    }
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gnid = g_prog_globals[gi];
        let gn = g_ast_nodes[gnid as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            lsp_mark_clone(g_ast_node_ids[(vd.inits_off + ii) as i64], false);
            ii += 1;
        }
        var ni: u32 = 0;
        while ni < vd.names_len {
            let vid = lsp_vardecl_vid_at(gnid, ni);
            if vid != NO_ID {
                lsp_bind_var_decl(vid, gnid);
                lsp_bind_def_place(vid, lsp_lb_place_of_vardecl_name(gnid, ni as i32));
            }
            ni += 1;
        }
        gi += 1;
    }
    // Exemplar specs: only own function and functions nested in it
    si = normal_lim;
    while si < g_tc_specs.len {
        let sp = g_tc_specs[si];
        if sp.body != NO_ID && sp.exemplar_fn != NO_ID {
            var own = false;
            var cur = sp.fn_id;
            while cur != NO_ID && !own {
                if cur == sp.exemplar_fn { own = true; break; }
                cur = g_ast_fns[cur as i64].outer_fn;
            }
            if own { lsp_mark_clone(sp.body, true); }
        }
        si += 1;
    }
}

fn lsp_in_exemplar(orig_nid: u32) -> bool {
    if orig_nid == NO_ID || orig_nid >= g_lb_clone_head.len { return false; }
    var c = g_lb_clone_head[orig_nid as i64];
    while c >= 0 {
        if g_lb_clones[c as i64].exemplar { return true; }
        c = g_lb_clones[c as i64].next;
    }
    return false;
}

fn lsp_node_type_of(orig_nid: u32) -> u32 {
    if orig_nid == NO_ID { return NO_ID; }
    if orig_nid < g_tc_nty.len && g_tc_nty[orig_nid as i64] != NO_ID {
        return g_tc_nty[orig_nid as i64];
    }
    if orig_nid < g_lb_clone_head.len {
        var c = g_lb_clone_head[orig_nid as i64];
        while c >= 0 {
            let cl = g_lb_clones[c as i64].clone_nid;
            if cl < g_tc_nty.len && g_tc_nty[cl as i64] != NO_ID {
                return g_tc_nty[cl as i64];
            }
            c = g_lb_clones[c as i64].next;
        }
    }
    return NO_ID;
}

fn lsp_deref_type(tid_in: u32) -> u32 {
    var t = tid_in;
    var depth: i32 = 0;
    while t != NO_ID && depth < 16 {
        let at = g_ast_types[t as i64];
        if at.kind == TY_REF && at.sub != NO_ID {
            t = at.sub;
            depth += 1;
        } else {
            break;
        }
    }
    return t;
}

fn lsp_nominal_ns(tid: u32) -> const u8[:] {
    let t = lsp_deref_type(tid);
    if t == NO_ID { return ""; }
    let at = g_ast_types[t as i64];
    if at.kind == TY_STRUCT && at.sub < g_ast_structs.len { return ast_str(g_ast_structs[at.sub as i64].ns); }
    if at.kind == TY_ENUM && at.sub < g_ast_enums.len { return ast_str(g_ast_enums[at.sub as i64].ns); }
    if at.kind == TY_VARIANT && at.sub != NO_ID {
        let et = g_ast_types[at.sub as i64];
        if et.kind == TY_ENUM && et.sub < g_ast_enums.len { return ast_str(g_ast_enums[et.sub as i64].ns); }
    }
    return "";
}

fn lsp_place_of_vardef(vid: u32) -> LspPlace {
    if vid == NO_ID || vid >= g_tc_vars.len { return LspPlace {}; }
    if vid < g_lb_def_place.len && g_lb_def_place[vid as i64].fileidx >= 0 {
        return g_lb_def_place[vid as i64];
    }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_ISPARAM) != 0 {
        return lsp_lb_place_of_line(vd.fileidx, vd.line, vd.col, vd.name.len);
    }
    return LspPlace {};
}

fn lsp_vardecl_of_vid(vid: u32) -> u32 {
    if vid == NO_ID || vid >= g_lb_var_decl.len { return NO_ID; }
    return g_lb_var_decl[vid as i64];
}

// ============================================================================
// Header & Detail Formatters (matching src/lsp_features.h)
// ============================================================================

fn lsp_fmt_type_into(out: u8[>..]&, tid: u32) {
    g_tc_msg.clear();
    tc_append_type_str(g_tc_msg, tid);
    out.append(g_tc_msg[..]);
}

fn lsp_fmt_generics(out: u8[>..]&, goff: u32, glen: u32) {
    if glen == 0 { return; }
    out.push('<');
    var i: u32 = 0;
    while i < glen {
        if i > 0 { out.append(", "); }
        let gp = g_ast_gparams[(goff + i) as i64];
        out.append(ast_str(gp.name));
        if gp.bound != NO_ID {
            out.append(": ");
            lsp_fmt_type_into(out, gp.bound);
        }
        i += 1;
    }
    out.push('>');
}

fn lsp_deco_target_name(dt: u8) -> const u8[:] {
    if dt == DT_FN { return "fn"; }
    if dt == DT_STRUCT { return "struct"; }
    if dt == DT_ENUM { return "enum"; }
    if dt == DT_FIELD { return "field"; }
    return "";
}

fn lsp_fmt_decl_struct(out: u8[>..]&, st_id: u32) {
    let st = g_ast_structs[st_id as i64];
    if st.deco_target != DT_NONE {
        out.append("decorator ");
        out.append(ast_str(st.qname));
        out.append(" on ");
        out.append(lsp_deco_target_name(st.deco_target));
        return;
    }
    if st.is_root { out.append("root "); }
    out.append("struct ");
    out.append(ast_str(st.qname));
    lsp_fmt_generics(out, st.generics_off, st.generics_len);
}

fn lsp_fmt_decl_enum(out: u8[>..]&, en_id: u32) {
    let en = g_ast_enums[en_id as i64];
    out.append("enum ");
    out.append(ast_str(en.qname));
    lsp_fmt_generics(out, en.generics_off, en.generics_len);
}

fn lsp_fmt_decl_alias(out: u8[>..]&, al_id: u32) {
    let al = g_ast_aliases[al_id as i64];
    out.append("type ");
    out.append(ast_str(al.qname));
    out.append(" = ");
    lsp_fmt_type_into(out, al.type_id);
}

fn lsp_fmt_variant_header(out: u8[>..]&, en_id: u32, var_idx: u32) {
    if en_id >= g_ast_enums.len {
        out.push('?');
        return;
    }
    let en = g_ast_enums[en_id as i64];
    out.append(ast_str(en.qname));
    if var_idx >= en.vars_len {
        out.append(".?");
        return;
    }
    let v = g_ast_variants[(en.vars_off + var_idx) as i64];
    out.push('.');
    out.append(ast_str(v.name));
    if v.has_payload {
        out.append(" {");
        var first = true;
        var fi: u32 = 0;
        while fi < v.fields_len {
            let fld = g_ast_fields[(v.fields_off + fi) as i64];
            if !fld.is_pad {
                out.append(if first { " " } else { ", " });
                out.append(ast_str(fld.name));
                out.append(": ");
                lsp_fmt_type_into(out, fld.type_id);
                first = false;
            }
            fi += 1;
        }
        out.append(" }");
    }
}

fn lsp_fmt_fn_header(out: u8[>..]&, fn_id: u32) {
    let sf = g_ast_fns[fn_id as i64];
    if (sf.flags & FNF_DEPRECATED) != 0 {
        out.append("deprecated ");
        if sf.dep_msg.len > 0 {
            sh_append_json_quoted(out, ast_str(sf.dep_msg));
            out.push(' ');
        }
    }
    if (sf.flags & FNF_EXPORT) != 0 {
        out.append("export ");
        if (sf.flags2 & FNF2_EXPORT_RAW) != 0 { out.append("raw "); }
    }
    if (sf.flags & FNF_EXTERN) != 0 {
        out.append("extern ");
        if (sf.flags2 & FNF2_EXTERN_PTR) != 0 { out.append("ptr "); }
    }
    if (sf.flags & FNF_TOTAL) != 0 && (sf.flags & FNF_INHERIT_TOT) == 0 && (sf.flags & FNF_NESTED) == 0 {
        out.append("total ");
    } else if (sf.flags & FNF_ABORTFREE) != 0 && (sf.flags & FNF_INHERIT_AF) == 0 && (sf.flags & FNF_NESTED) == 0 {
        out.append("abortfree ");
    } else if (sf.flags & FNF_CHECKFREE) != 0 && (sf.flags & FNF_INHERIT_CF) == 0 && (sf.flags & FNF_NESTED) == 0 {
        out.append("checkfree ");
    } else if (sf.flags & FNF_MAY_ABORT) != 0 && (sf.flags & FNF_NESTED) == 0 {
        out.append("may_abort ");
    }
    if (sf.flags & FNF_NOWRAP) != 0 { out.append("nowrap "); }
    if (sf.flags2 & FNF2_BROADCAST) != 0 { out.append("broadcast "); }
    if (sf.flags2 & FNF2_OPAQUE) != 0 { out.append("opaque "); }
    if (sf.flags2 & FNF2_PROOF) != 0 { out.append("proof "); }
    else if (sf.flags & FNF_SPEC) != 0 { out.append("spec "); }
    if (sf.flags & FNF_PURE) != 0 { out.append("pure "); }
    if (sf.flags & FNF_INLINE) != 0 { out.append("inline "); }
    if (sf.flags & FNF_SIMD) != 0 { out.append("simd "); }
    if (sf.flags & FNF_REC) != 0 { out.append("recursive "); }
    if sf.async_body != NO_ID { out.append("async "); }
    out.append(if (sf.flags & FNF_THREAD) != 0 { "thread_fn " } else { "fn " });
    out.append(ast_str(sf.qname));
    lsp_fmt_generics(out, sf.generics_off, sf.generics_len);
    out.push('(');
    var pi: u32 = 0;
    while pi < sf.params_len {
        let pm = g_ast_params[(sf.params_off + pi) as i64];
        if pi > 0 { out.append(", "); }
        if pm.is_var { out.append("var "); }
        out.append(ast_str(pm.name));
        if pm.type_id != NO_ID {
            out.append(": ");
            lsp_fmt_type_into(out, pm.type_id);
        }
        if pm.default_val != NO_ID { out.append(" = ..."); }
        pi += 1;
    }
    out.push(')');
    let roff = if sf.async_body != NO_ID { sf.async_rets_off } else { sf.rets_off };
    let rlen = if sf.async_body != NO_ID { sf.async_rets_len } else { sf.rets_len };
    if rlen > 0 && (sf.async_body != NO_ID || (sf.flags & FNF_HAS_RETS) != 0) {
        out.append(" -> ");
        var ri: u32 = 0;
        while ri < rlen {
            if ri > 0 { out.append(", "); }
            lsp_fmt_type_into(out, g_ast_type_ids[(roff + ri) as i64]);
            ri += 1;
        }
    }
    var ci: u32 = 0;
    while ci < sf.contracts_len {
        let cc = g_ast_contracts[(sf.contracts_off + ci) as i64];
        out.append(if cc.is_ensures { "\n    ensures" } else { "\n    requires" });
        if cc.name.len > 0 {
            out.push(' ');
            out.append(ast_str(cc.name));
            out.push(':');
        }
        out.append(" ...");
        ci += 1;
    }
    if sf.decreases != NO_ID {
        out.append("\n    decreases ...");
    }
}

fn lsp_var_kw(n_flags: u32) -> const u8[:] {
    if (n_flags & NF_FLAG2) != 0 { return "const "; }
    if (n_flags & NF_FLAG1) != 0 { return "var "; }
    return "let ";
}

fn lsp_fmt_vardef_header(out: u8[>..]&, vid: u32) {
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_ISPARAM) != 0 {
        out.append("parameter ");
        if (vd.flags & VF_ISVAR) != 0 { out.append("var "); }
    } else {
        out.append(if (vd.flags & VF_ISVAR) != 0 { "var " } else { "let " });
    }
    out.append(ast_str(vd.name));
    out.append(": ");
    lsp_fmt_type_into(out, vd.type_id);
}

// Collects distinct specialization signature strings for `fn_id` in creation order.
fn lsp_collect_spec_lines(fn_id: u32, lines: LspStr[>..]&) {
    let sf = g_ast_fns[fn_id as i64];
    let normal_lim = if g_tc_exemplar_base != NO_ID && g_tc_exemplar_base <= g_tc_specs.len {
        g_tc_exemplar_base as i64
    } else {
        g_tc_specs.len
    };
    // g_tc_fn_specs is prepended (newest first); collect via intrusive list and walk backwards.
    var sids: u32[>..] = [];
    if fn_id < g_tc_fn_specs.len {
        var cur = g_tc_fn_specs[fn_id as i64];
        while cur != NO_ID {
            let sp = g_tc_specs[cur as i64];
            if cur < normal_lim && (sp.flags & SPF_ISFUNVAL) == 0 && sp.exemplar_fn == NO_ID {
                sids.push(cur);
            }
            cur = sp.next_spec;
        }
    }
    var buf: u8[>..] = [];
    var ri = sids.len - 1;
    while ri >= 0 {
        let sp = g_tc_specs[sids[ri] as i64];
        buf.clear();
        buf.append(ast_str(sf.qname));
        buf.push('(');
        var pi: u32 = 0;
        while pi < sp.argtypes_len {
            if pi > 0 { buf.append(", "); }
            if pi < 64 && (sp.litmask & ((1 as u64) << pi)) != 0 {
                buf.append("literal ");
            }
            lsp_fmt_type_into(buf, g_tc_type_ids[(sp.argtypes_off + pi) as i64]);
            pi += 1;
        }
        buf.push(')');
        var dup = false;
        var li: i64 = 0;
        while li < lines.len {
            if lsp_str_eq(lines[li], buf[..]) { dup = true; break; }
            li += 1;
        }
        if !dup { lines.push(lsp_str_add(buf[..])); }
        ri -= 1;
    }
}

fn lsp_fmt_specs_text(out: u8[>..]&, fn_id: u32, most: i64) {
    var lines: LspStr[>..] = [];
    lsp_collect_spec_lines(fn_id, lines);
    var i: i64 = 0;
    while i < lines.len {
        if i == most {
            out.append("\n... ");
            format(out, lines.len - most);
            out.append(" more");
            break;
        }
        if i > 0 { out.push('\n'); }
        out.append(lsp_str(lines[i]));
        i += 1;
    }
}

fn lsp_fmt_builtin_call_line(bi: i8, f: LspBuiltinForm, call_nid: u32, out: u8[>..]&) -> bool {
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let m = comp_builtin_meta(bi);
    let is_ufcs = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT;
    let total_args = (if is_ufcs { 1 } else { 0 }) + (cd.args_len as i64);
    if (m.flags & BF_TYARGS) == 0 && total_args == 0 { return false; }

    var has_ci = call_nid < g_tc_nflags.len && (g_tc_nflags[call_nid as i64] & TCNF_HAS_CINFO) != 0;
    var roff: u32 = 0;
    var rlen: u32 = 0;
    if has_ci {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        roff = ci.rettypes_off;
        rlen = ci.rettypes_len;
    }

    out.clear();
    out.append(lsp_builtin_name(bi));
    if (m.flags & BF_TYARGS) != 0 {
        var targ = NO_ID;
        if bi == B_QLIMIT {
            if call_nid < g_tc_naux.len { targ = g_tc_naux[call_nid as i64]; }
        } else if rlen > 0 {
            targ = g_tc_type_ids[roff as i64];
        } else if call_nid < g_tc_nty.len {
            targ = g_tc_nty[call_nid as i64];
        }
        if targ == NO_ID { return false; }
        out.push('<');
        lsp_fmt_type_into(out, targ);
        out.push('>');
    }
    out.push('(');
    var ai: i64 = 0;
    while ai < total_args {
        if ai > 0 { out.append(", "); }
        let an = if is_ufcs && ai == 0 {
            g_ast_nodes[n.a as i64].a
        } else {
            g_ast_node_ids[(cd.args_off + ((ai - (if is_ufcs { 1 } else { 0 })) as u32)) as i64]
        };
        if ai == 0 && (bi == B_THREAD_SPAWN || bi == B_THREAD_SPAWN_CONTAINED) {
            if an == NO_ID || g_ast_nodes[an as i64].kind != NK_IDENT ||
               an >= g_tc_nflags.len || (g_tc_nflags[an as i64] & TCNF_FNREF) == 0 {
                return false;
            }
            out.append(ast_str(g_ast_fns[g_tc_naux[an as i64] as i64].qname));
        } else {
            if an == NO_ID || an >= g_tc_nty.len || g_tc_nty[an as i64] == NO_ID ||
               g_ast_types[g_tc_nty[an as i64] as i64].kind == TY_VOID {
                return false;
            }
            lsp_fmt_type_into(out, g_tc_nty[an as i64]);
        }
        ai += 1;
    }
    out.push(')');
    if rlen == 0 && call_nid < g_tc_nty.len && g_tc_nty[call_nid as i64] != NO_ID &&
       g_ast_types[g_tc_nty[call_nid as i64] as i64].kind != TY_VOID {
        out.append(" -> ");
        lsp_fmt_type_into(out, g_tc_nty[call_nid as i64]);
    } else if rlen > 0 {
        out.append(" -> ");
        var ri: u32 = 0;
        while ri < rlen {
            if ri > 0 { out.append(", "); }
            lsp_fmt_type_into(out, g_tc_type_ids[(roff + ri) as i64]);
            ri += 1;
        }
    } else if f.ret_e > f.ret_s {
        return false;
    }
    return true;
}

// ============================================================================
// Lexical Scope & Resolution Helpers (matching src/lsp_features.h)
// ============================================================================

fn lsp_start_around(fileidx: i32, line: u32, col: u32, end_line: u32, end_col: u32, offset: u32) -> i64 {
    if end_line == 0 { return -1; }
    let s, e = lsp_lb_extent_in(fileidx, line, col, end_line, end_col);
    if s >= 0 && (s as u32) <= offset && offset <= (e as u32) { return s; }
    return -1;
}

struct LspFnExtCache {
    fn_id: u32 = 0,
    start: u32 = 0,
    end:   u32 = 0,
}

var g_lsp_fn_ext_ready: bool                = false;
var g_lsp_fn_ext_cnt:   i64                 = 0;
var g_lsp_fn_ext_off:   u32[>..<]           = [];
var g_lsp_fn_ext_len:   u32[>..<]           = [];
var g_lsp_fn_exts:      LspFnExtCache[>..<] = [];

fn lsp_fn_ext_reset() {
    g_lsp_fn_ext_ready = false;
    g_lsp_fn_ext_cnt = 0;
    g_lsp_fn_ext_off.clear();
    g_lsp_fn_ext_len.clear();
    g_lsp_fn_exts.clear();
}

fn lsp_fn_ext_ensure() {
    if g_lsp_fn_ext_ready && g_lsp_fn_ext_cnt == g_ast_fns.len { return; }
    let nfiles = g_lb_files.len;
    g_lsp_fn_ext_off.clear();
    g_lsp_fn_ext_len.clear();
    g_lsp_fn_exts.clear();
    var fi_z: i64 = 0;
    while fi_z < nfiles {
        g_lsp_fn_ext_off.push(0);
        g_lsp_fn_ext_len.push(0);
        fi_z += 1;
    }
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        if sf.end_line > 0 && sf.fileidx >= 0 && sf.fileidx < nfiles {
            g_lsp_fn_ext_len[sf.fileidx as i64] += 1;
        }
        fi += 1;
    }
    var total: u32 = 0;
    fi_z = 0;
    while fi_z < nfiles {
        g_lsp_fn_ext_off[fi_z] = total;
        total += g_lsp_fn_ext_len[fi_z];
        g_lsp_fn_ext_len[fi_z] = 0;
        fi_z += 1;
    }
    var ti: u32 = 0;
    while ti < total {
        g_lsp_fn_exts.push(LspFnExtCache {});
        ti += 1;
    }
    fi = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        if sf.end_line > 0 && sf.fileidx >= 0 && sf.fileidx < nfiles {
            let s, e = lsp_lb_extent_in(sf.fileidx, sf.line, sf.col, sf.end_line, sf.end_col);
            if s >= 0 && e >= s {
                let slot = g_lsp_fn_ext_off[sf.fileidx as i64] + g_lsp_fn_ext_len[sf.fileidx as i64];
                g_lsp_fn_exts[slot as i64] = LspFnExtCache {
                    fn_id: fi as u32,
                    start: s as u32,
                    end:   e as u32,
                };
                g_lsp_fn_ext_len[sf.fileidx as i64] += 1;
            }
        }
        fi += 1;
    }
    g_lsp_fn_ext_cnt = g_ast_fns.len;
    g_lsp_fn_ext_ready = true;
}

fn lsp_fns_around(fileidx: i32, offset: u32, out_fns: u32[>..]&) {
    if fileidx < 0 { return; }
    lsp_fn_ext_ensure();
    if fileidx >= g_lsp_fn_ext_off.len { return; }
    let off = g_lsp_fn_ext_off[fileidx as i64];
    let cnt = g_lsp_fn_ext_len[fileidx as i64];
    var starts: u32[>..] = [];
    var k:      u32      = 0;
    while k < cnt {
        let ext = g_lsp_fn_exts[(off + k) as i64];
        if ext.start <= offset && offset <= ext.end {
            out_fns.push(ext.fn_id);
            starts.push(ext.start);
        }
        k += 1;
    }
    // Insertion sort descending by start (innermost first)
    var i: i64 = 1;
    while i < out_fns.len {
        let kf = out_fns[i];
        let ks = starts[i];
        var j = i - 1;
        while j >= 0 && starts[j] < ks {
            out_fns[j + 1] = out_fns[j];
            starts[j + 1] = starts[j];
            j -= 1;
        }
        out_fns[j + 1] = kf;
        starts[j + 1] = ks;
        i += 1;
    }
}

fn lsp_generic_at(fileidx: i32, offset: u32, name: const u8[:]) -> u32 {
    var around: u32[>..] = [];
    lsp_fns_around(fileidx, offset, around);
    if around.len > 0 {
        var cur = around[0];
        while cur != NO_ID {
            let sf = g_ast_fns[cur as i64];
            var gi: u32 = 0;
            while gi < sf.generics_len {
                if ast_span_eq_str(g_ast_gparams[(sf.generics_off + gi) as i64].name, name) {
                    return sf.generics_off + gi;
                }
                gi += 1;
            }
            cur = sf.outer_fn;
        }
    }
    var si: i64 = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        if st.fileidx == fileidx && lsp_start_around(fileidx, st.line, st.col, st.end_line, st.end_col, offset) >= 0 {
            var gi: u32 = 0;
            while gi < st.generics_len {
                if ast_span_eq_str(g_ast_gparams[(st.generics_off + gi) as i64].name, name) {
                    return st.generics_off + gi;
                }
                gi += 1;
            }
        }
        si += 1;
    }
    var ei: i64 = 0;
    while ei < g_ast_enums.len {
        let en = g_ast_enums[ei];
        if en.fileidx == fileidx && lsp_start_around(fileidx, en.line, en.col, en.end_line, en.end_col, offset) >= 0 {
            var gi: u32 = 0;
            while gi < en.generics_len {
                if ast_span_eq_str(g_ast_gparams[(en.generics_off + gi) as i64].name, name) {
                    return en.generics_off + gi;
                }
                gi += 1;
            }
        }
        ei += 1;
    }
    return NO_ID;
}

fn lsp_node_contains(nid: u32, fileidx: i32, offset: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.fileidx != fileidx { return false; }
    let s, e = lsp_lb_extent_in(fileidx, n.line, n.col, n.end_line, n.end_col);
    return s >= 0 && (s as u32) <= offset && offset <= (e as u32);
}

recursive fn lsp_walk_local_fns(nid: u32, fileidx: i32, offset: u32, name: const u8[:],
                                outer_fn: bool, best: u32[>..]&) {
    if nid == NO_ID || !lsp_node_contains(nid, fileidx, offset) { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            lsp_walk_local_fns(g_ast_node_ids[(n.a + i) as i64], fileidx, offset, name, outer_fn, best);
            i += 1;
        }
        lsp_walk_local_fns(n.c, fileidx, offset, name, outer_fn, best);
        if best.len == 0 {
            i = 0;
            while i < n.b {
                let st = g_ast_node_ids[(n.a + i) as i64];
                let sn = g_ast_nodes[st as i64];
                if sn.kind == NK_FNDECL && ast_span_eq_str(g_ast_fns[sn.a as i64].name, name) {
                    let s = lsp_lb_offset_of(fileidx, sn.line, sn.col);
                    if outer_fn || (s >= 0 && (s as u32) <= offset) { best.push(sn.a); }
                }
                i += 1;
            }
        }
        return;
    }
    if k == NK_IFEXPR {
        lsp_walk_local_fns(n.a, fileidx, offset, name, outer_fn, best);
        lsp_walk_local_fns(n.b, fileidx, offset, name, outer_fn, best);
        lsp_walk_local_fns(n.c, fileidx, offset, name, outer_fn, best);
    } else if k == NK_WHILE {
        lsp_walk_local_fns(n.a, fileidx, offset, name, outer_fn, best);
        lsp_walk_local_fns(n.b, fileidx, offset, name, outer_fn, best);
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        lsp_walk_local_fns(fd.iter, fileidx, offset, name, outer_fn, best);
        lsp_walk_local_fns(fd.body, fileidx, offset, name, outer_fn, best);
    } else if k == NK_MATCHEXPR {
        lsp_walk_local_fns(n.a, fileidx, offset, name, outer_fn, best);
        var i: u32 = 0;
        while i < n.c {
            lsp_walk_local_fns(g_ast_arms[(n.b + i) as i64].body, fileidx, offset, name, outer_fn, best);
            i += 1;
        }
    } else if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            lsp_walk_local_fns(g_ast_node_ids[(cd.args_off + i) as i64], fileidx, offset, name, outer_fn, best);
            i += 1;
        }
        lsp_walk_local_fns(cd.trailing, fileidx, offset, name, outer_fn, best);
    } else if k == NK_FUNVAL {
        lsp_walk_local_fns(g_ast_funvals[n.b as i64].body, fileidx, offset, name, outer_fn, best);
    } else if k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_DEFER {
        lsp_walk_local_fns(n.a, fileidx, offset, name, outer_fn, best);
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            lsp_walk_local_fns(g_ast_node_ids[(vd.inits_off + i) as i64], fileidx, offset, name, outer_fn, best);
            i += 1;
        }
    } else if k == NK_ASSIGN {
        lsp_walk_local_fns(n.b, fileidx, offset, name, outer_fn, best);
    }
}

fn lsp_local_fns_at(fileidx: i32, offset: u32, name: const u8[:], out: u32[>..]&) {
    if sh_find_sub(name, 0, "::") >= 0 { return; }
    var around: u32[>..] = [];
    lsp_fns_around(fileidx, offset, around);
    var fi: i64 = 0;
    while fi < around.len {
        let sf = g_ast_fns[around[fi] as i64];
        let src = if sf.deco_written != NO_ID { sf.deco_written } else { sf.body };
        if src != NO_ID {
            lsp_walk_local_fns(src, fileidx, offset, name, fi > 0, out);
            if out.len > 0 { return; }
        }
        fi += 1;
    }
}

fn lsp_collect_fn_chain(head: u32, out: u32[>..]&) {
    var cur = head;
    while cur != NO_ID {
        out.push(cur);
        cur = g_tc_fn_next[cur as i64];
    }
}

fn lsp_lookup_methods(name: const u8[:], usens: const u8[:], recv_tid: u32, out: u32[>..]&) {
    if recv_tid == NO_ID {
        lsp_collect_fn_chain(tc_lookup_fn_head(name, usens), out);
        return;
    }
    if sh_find_sub(name, 0, "::") >= 0 {
        lsp_collect_fn_chain(tc_lookup_fn_head(name, usens), out);
        return;
    }
    let tns = lsp_nominal_ns(recv_tid);
    if tns.len > 0 {
        let h1 = tc_lookup_fn_head_exact(name, tns);
        if h1 != NO_ID { lsp_collect_fn_chain(h1, out); return; }
    }
    if usens.len > 0 {
        let h2 = tc_lookup_fn_head_exact(name, usens);
        if h2 != NO_ID { lsp_collect_fn_chain(h2, out); return; }
    }
    lsp_collect_fn_chain(tc_lookup_fn_head_exact(name, ""), out);
}

fn lsp_resolve_ufcs(fileidx: i32, offset: u32, dot_nid: u32, out_fns: u32[>..]&) -> i8 {
    let d = g_ast_nodes[dot_nid as i64];
    let dnm = ast_str(d.text);
    let rt = lsp_deref_type(lsp_node_type_of(d.a));
    var bi = comp_lookup_builtin(dnm);
    if bi != B_NONE && (comp_builtin_meta(bi).flags & BF_PROPERTY) != 0 { bi = B_NONE; }
    if rt != NO_ID && g_ast_types[rt as i64].kind == TY_ARRAY && bi != B_NONE &&
       (comp_builtin_meta(bi).flags & BF_MEMBER) != 0 {
        return bi;
    }
    if rt != NO_ID && g_ast_types[rt as i64].kind == TY_STRUCT {
        let st = g_ast_structs[g_ast_types[rt as i64].sub as i64];
        var fi: u32 = 0;
        while fi < st.fields_len {
            let fld = g_ast_fields[(st.fields_off + fi) as i64];
            if !fld.is_pad && ast_span_eq(fld.name, d.text) { return B_NONE; }
            fi += 1;
        }
    }
    if sh_find_sub(dnm, 0, "::") < 0 && lsp_generic_at(fileidx, offset, dnm) != NO_ID {
        return B_NONE;
    }
    lsp_local_fns_at(fileidx, offset, dnm, out_fns);
    if out_fns.len > 0 { return B_NONE; }
    lsp_lookup_methods(dnm, ast_str(d.ns), rt, out_fns);
    if out_fns.len > 0 { return B_NONE; }
    if bi != B_NONE {
        let bm = comp_builtin_meta(bi);
        if rt == NO_ID || tc_is_opaque(rt) || (bm.flags & BF_MEMBER) == 0 ||
           (comp_recv_kind_of(rt) & bm.recv) != 0 {
            return bi;
        }
    }
    return B_NONE;
}

fn lsp_resolve_dot_prop(dot_nid: u32) -> i8 {
    let d = g_ast_nodes[dot_nid as i64];
    let rt = lsp_deref_type(lsp_node_type_of(d.a));
    if rt == NO_ID { return B_NONE; }
    let bi = comp_lookup_builtin(ast_str(d.text));
    if bi == B_NONE { return B_NONE; }
    let bm = comp_builtin_meta(bi);
    if (bm.flags & BF_PROPERTY) != 0 && (comp_recv_kind_of(rt) & bm.recv) != 0 { return bi; }
    return B_NONE;
}

fn lsp_ns_of_file(fileidx: i32) -> const u8[:] {
    var i: i64 = 0;
    while i < g_ast_fns.len {
        let sf = g_ast_fns[i];
        if sf.fileidx == fileidx && (sf.flags & FNF_NESTED) == 0 { return ast_str(sf.ns); }
        i += 1;
    }
    i = 0;
    while i < g_ast_structs.len {
        if g_ast_structs[i].fileidx == fileidx { return ast_str(g_ast_structs[i].ns); }
        i += 1;
    }
    i = 0;
    while i < g_ast_enums.len {
        if g_ast_enums[i].fileidx == fileidx { return ast_str(g_ast_enums[i].ns); }
        i += 1;
    }
    i = 0;
    while i < g_ast_aliases.len {
        if g_ast_aliases[i].fileidx == fileidx { return ast_str(g_ast_aliases[i].ns); }
        i += 1;
    }
    i = 0;
    while i < g_prog_globals.len {
        let gn = g_ast_nodes[g_prog_globals[i] as i64];
        if gn.fileidx == fileidx { return ast_str(gn.ns); }
        i += 1;
    }
    return "";
}

fn lsp_field_of_dot(clone_dot: u32) -> u32 {
    if clone_dot == NO_ID || clone_dot >= g_tc_nsym.len || g_tc_nsym[clone_dot as i64] == NO_ID {
        return NO_ID;
    }
    let dn = g_ast_nodes[clone_dot as i64];
    if dn.a == NO_ID || dn.a >= g_tc_nty.len { return NO_ID; }
    let ot = lsp_deref_type(g_tc_nty[dn.a as i64]);
    if ot == NO_ID { return NO_ID; }
    let t = g_ast_types[ot as i64];
    let fi = g_tc_naux[clone_dot as i64];
    if t.kind == TY_STRUCT && t.sub < g_ast_structs.len {
        let st = g_ast_structs[t.sub as i64];
        if fi < st.fields_len { return st.fields_off + fi; }
    } else if t.kind == TY_VARIANT && t.sub != NO_ID {
        let et = g_ast_types[t.sub as i64];
        if et.kind == TY_ENUM && et.sub < g_ast_enums.len {
            let en = g_ast_enums[et.sub as i64];
            if t.variant_idx < en.vars_len {
                let v = g_ast_variants[(en.vars_off + t.variant_idx) as i64];
                if fi < v.fields_len { return v.fields_off + fi; }
            }
        }
    }
    return NO_ID;
}

fn lsp_field_of_init(orig_slit: u32, name: AstSpan) -> u32 {
    let tid = lsp_node_type_of(orig_slit);
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    var foff: u32 = 0;
    var flen: u32 = 0;
    if t.kind == TY_STRUCT && t.sub < g_ast_structs.len {
        let st = g_ast_structs[t.sub as i64];
        foff = st.fields_off;
        flen = st.fields_len;
    } else if t.kind == TY_VARIANT && t.sub != NO_ID {
        let et = g_ast_types[t.sub as i64];
        if et.kind == TY_ENUM && et.sub < g_ast_enums.len {
            let en = g_ast_enums[et.sub as i64];
            if t.variant_idx < en.vars_len {
                let v = g_ast_variants[(en.vars_off + t.variant_idx) as i64];
                foff = v.fields_off;
                flen = v.fields_len;
            }
        }
    }
    var i: u32 = 0;
    while i < flen {
        let fld = g_ast_fields[(foff + i) as i64];
        if !fld.is_pad && ast_span_eq(fld.name, name) { return foff + i; }
        i += 1;
    }
    return NO_ID;
}

fn lsp_callee_of_call(call_nid: u32) -> u32 {
    if call_nid == NO_ID || call_nid >= g_tc_nbi.len { return NO_ID; }
    if g_tc_nbi[call_nid as i64] >= 0 { return NO_ID; }
    if (g_tc_nflags[call_nid as i64] & TCNF_HAS_CINFO) != 0 {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        if ci.spec_id != NO_ID && ci.spec_id < g_tc_specs.len {
            return g_tc_specs[ci.spec_id as i64].fn_id;
        }
        if ci.dispatch_len > 0 {
            let dsp = g_tc_spec_ids[ci.dispatch_off as i64];
            if dsp != NO_ID && dsp < g_tc_specs.len { return g_tc_specs[dsp as i64].fn_id; }
        }
    }
    if g_tc_nsym[call_nid as i64] != NO_ID && g_tc_nsym[call_nid as i64] < g_tc_specs.len {
        return g_tc_specs[g_tc_nsym[call_nid as i64] as i64].fn_id;
    }
    return NO_ID;
}

fn lsp_call_is_resolved(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_tc_nbi.len { return false; }
    if g_tc_nbi[nid as i64] >= 0 { return true; }
    if g_tc_nsym[nid as i64] != NO_ID { return true; }
    if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
        let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
        return ci.spec_id != NO_ID || ci.dispatch_len > 0 || ci.fv_body != NO_ID;
    }
    return false;
}

fn lsp_resolved_call(orig_call: u32) -> u32, bool {
    if orig_call == NO_ID { return NO_ID, false; }
    if lsp_call_is_resolved(orig_call) { return orig_call, false; }
    if orig_call < g_lb_clone_head.len {
        var c = g_lb_clone_head[orig_call as i64];
        while c >= 0 {
            let cl = g_lb_clones[c as i64];
            if lsp_call_is_resolved(cl.clone_nid) { return cl.clone_nid, cl.exemplar; }
            c = cl.next;
        }
    }
    return NO_ID, false;
}

fn lsp_specialized_call(orig_call: u32) -> u32 {
    if orig_call == NO_ID { return NO_ID; }
    fn is_spec_call(nid: u32) -> bool {
        if nid == NO_ID || nid >= g_tc_nbi.len || g_tc_nbi[nid as i64] >= 0 { return false; }
        if (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 &&
           g_tc_calls[g_tc_naux[nid as i64] as i64].spec_id != NO_ID {
            return true;
        }
        return g_tc_nsym[nid as i64] != NO_ID && g_tc_nsym[nid as i64] < g_tc_specs.len;
    }
    if is_spec_call(orig_call) { return orig_call; }
    if orig_call < g_lb_clone_head.len {
        var c = g_lb_clone_head[orig_call as i64];
        while c >= 0 {
            if is_spec_call(g_lb_clones[c as i64].clone_nid) { return g_lb_clones[c as i64].clone_nid; }
            c = g_lb_clones[c as i64].next;
        }
    }
    return NO_ID;
}

fn lsp_resolved_builtin_call(orig_call: u32) -> u32 {
    if orig_call == NO_ID { return NO_ID; }
    if orig_call < g_tc_nbi.len && g_tc_nbi[orig_call as i64] >= 0 { return orig_call; }
    if orig_call < g_lb_clone_head.len {
        var c = g_lb_clone_head[orig_call as i64];
        while c >= 0 {
            let cl = g_lb_clones[c as i64].clone_nid;
            if cl < g_tc_nbi.len && g_tc_nbi[cl as i64] >= 0 { return cl; }
            c = g_lb_clones[c as i64].next;
        }
    }
    return NO_ID;
}

fn lsp_resolved_ident(orig_nid: u32) -> u32, bool {
    fn is_res(nid: u32) -> bool {
        if nid == NO_ID || nid >= g_tc_nflags.len { return false; }
        let fl = g_tc_nflags[nid as i64];
        if (fl & (TCNF_FIELDREF | TCNF_FNREF)) != 0 { return true; }
        return g_tc_nsym[nid as i64] != NO_ID && (fl & TCNF_VARIANT_CONST) == 0;
    }
    if is_res(orig_nid) { return orig_nid, false; }
    if orig_nid < g_lb_clone_head.len {
        var c = g_lb_clone_head[orig_nid as i64];
        while c >= 0 {
            let cl = g_lb_clones[c as i64];
            if is_res(cl.clone_nid) { return cl.clone_nid, cl.exemplar; }
            c = cl.next;
        }
    }
    return NO_ID, false;
}

fn lsp_resolved_dot(orig_nid: u32) -> u32, bool {
    fn is_res(nid: u32) -> bool {
        if nid == NO_ID || nid >= g_tc_nflags.len { return false; }
        if (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 { return true; }
        if g_tc_nbi[nid as i64] >= 0 { return true; }
        return g_tc_nsym[nid as i64] != NO_ID;
    }
    if is_res(orig_nid) { return orig_nid, false; }
    if orig_nid < g_lb_clone_head.len {
        var c = g_lb_clone_head[orig_nid as i64];
        while c >= 0 {
            let cl = g_lb_clones[c as i64];
            if is_res(cl.clone_nid) { return cl.clone_nid, cl.exemplar; }
            c = cl.next;
        }
    }
    return NO_ID, false;
}

recursive fn lsp_type_takes(pt: u32, ot: u32, constref: bool = false) -> bool {
    if pt == NO_ID || ot == NO_ID { return false; }
    let p = g_ast_types[pt as i64];
    let o = g_ast_types[ot as i64];
    if p.kind == TY_GENERIC { return true; }
    if (o.flags & TYF_CONST) != 0 && (p.flags & TYF_CONST) == 0 && !constref { return false; }
    if p.kind == TY_STRUCT && o.kind == TY_STRUCT && p.args_len > 0 {
        if p.sub != o.sub || p.args_len != o.args_len { return false; }
        var i: u32 = 0;
        while i < p.args_len {
            if !lsp_type_takes(g_ast_type_ids[(p.args_off + i) as i64], g_ast_type_ids[(o.args_off + i) as i64], false) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if p.kind == TY_ENUM && o.kind == TY_ENUM && p.args_len > 0 {
        if p.sub != o.sub || p.args_len != o.args_len { return false; }
        var i: u32 = 0;
        while i < p.args_len {
            if !lsp_type_takes(g_ast_type_ids[(p.args_off + i) as i64], g_ast_type_ids[(o.args_off + i) as i64], false) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    var ps: u8[>..] = [];
    var os: u8[>..] = [];
    lsp_fmt_type_into(ps, pt);
    lsp_fmt_type_into(os, ot);
    let pa = if sh_starts_with(ps[..], "const ") { ps[6..ps.len] } else { ps[..] };
    let oa = if sh_starts_with(os[..], "const ") { os[6..os.len] } else { os[..] };
    return sh_bytes_eq(pa, oa);
}

fn lsp_first_param_takes(pt: u32, ot: u32) -> bool {
    if pt == NO_ID { return true; }
    let p = g_ast_types[pt as i64];
    if p.kind == TY_REF && p.sub != NO_ID {
        return lsp_type_takes(p.sub, ot, (p.flags & TYF_CONST) != 0);
    }
    return lsp_type_takes(pt, ot, false);
}
