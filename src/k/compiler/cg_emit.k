// Pure-K self-hosted compiler — C11 codegen top-level emitter: task joins,
// structured task flows, task boxes, specialization & SIMD emission, render
// functions, thread thunks, globals, program init, exports, debug layout map,
// Natvis XML, and whole-program driver (`src/codegen_task_flow.h`,
// `src/codegen_emit.h`, `src/codegen_render.h`, `src/codegen_builtins.h`,
// `src/codegen_debugmap.h`, `src/codegen.h`).

import strutil;
import natvis;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .tc_safety;
import .opt;
import .bce_domain;
import .bce_terms;
import .bce;
import .cg_state;
import .cg_types;
import .cg_frames;
import .cg_values;
import .cg_body;

// ============================================================================
// Emit State, DebugMap Arena & Scratch Buffers (§7.8 Zero-Local-Alloc)
// ============================================================================

struct CgDbgLocal {
    kname:                CgStr = CgStr {},
    cname:                CgStr = CgStr {},
    alias_global:         CgStr = CgStr {},
    alias_global_storage: CgStr = CgStr {},
    type_key:             CgStr = CgStr {},
    decl_line:            u32   = 0,
    end_line:             u32   = 0,
    param:                bool  = false,
    captured:             bool  = false,
    indirect:             bool  = false,
    direct_pointee:       bool  = false,
    for_binder:           bool  = false,
}

struct CgDbgFn {
    cname:      CgStr = CgStr {},
    kname:      CgStr = CgStr {},
    file:       CgStr = CgStr {},
    line:       u32   = 0,
    end_line:   u32   = 0,
    locals_off: u32   = 0,
    locals_len: u32   = 0,
}

struct CgDbgGlobal {
    kname:    CgStr = CgStr {},
    cname:    CgStr = CgStr {},
    storage:  CgStr = CgStr {},
    type_key: CgStr = CgStr {},
}

var g_cg_dbg_fns:        CgDbgFn[>..<]     = [];
var g_cg_dbg_locals:     CgDbgLocal[>..<]  = [];
var g_cg_dbg_globals:    CgDbgGlobal[>..<] = [];
var g_cg_dbg_types_tbl:  CgStrSlot[>..]    = [];
var g_cg_dbg_types_cnt:  i64               = 0;
var g_cg_dbg_type_order: u32[>..<]         = [];
var g_cg_dbg_type_keys:  CgStr[>..<]       = [];
var g_cg_dbg_rec_ep:     u32               = 0;
var g_cg_dbg_rec_mark:   u32[>..<]         = [];
var g_cg_nv_seen_tbl:    CgStrSlot[>..]    = [];
var g_cg_nv_seen_cnt:    i64               = 0;

// Scratch buffers shared across non-overlapping emitter stages
var g_cg_e_cancel_names: AstSpan[>..<]         = [];
var g_cg_e_u32:          u32[>..<]             = [];
var g_cg_e_str:          CgStr[>..<]           = [];
var g_cg_e_buf1:         u8[>..]               = [];
var g_cg_e_buf2:         u8[>..]               = [];
var g_cg_e_buf3:         u8[>..]               = [];
var g_cg_e_buf4:         u8[>..]               = [];
var g_cg_e_dllibs:       CgDylibSpelling[>..<] = [];
var g_cg_e_dl_fi:        i32[>..<]             = [];
var g_cg_e_dl_ln:        u32[>..<]             = [];
var g_cg_e_qnames:       CgStr[>..<]           = [];
var g_cg_tf_loan_slots:  i64                   = 0;
var g_cg_tf_has_child:   bool                  = false;

fn cg_emit_reset_globals() {
    g_cg_dbg_fns.clear();
    g_cg_dbg_locals.clear();
    g_cg_dbg_globals.clear();
    g_cg_dbg_types_tbl.clear(); g_cg_dbg_types_cnt = 0;
    g_cg_dbg_type_order.clear();
    g_cg_dbg_type_keys.clear();
    g_cg_dbg_rec_ep = 0;
    g_cg_dbg_rec_mark.clear();
    g_cg_nv_seen_tbl.clear(); g_cg_nv_seen_cnt = 0;
    g_cg_e_cancel_names.clear();
    g_cg_e_u32.clear();
    g_cg_e_str.clear();
    g_cg_e_buf1.clear();
    g_cg_e_buf2.clear();
    g_cg_e_buf3.clear();
    g_cg_e_buf4.clear();
    g_cg_e_dllibs.clear();
    g_cg_e_dl_fi.clear();
    g_cg_e_dl_ln.clear();
    g_cg_e_qnames.clear();
    g_cg_tf_loan_slots = 0;
    g_cg_tf_has_child = false;
}

fn cg_reset_fn_all() {
    cg_reset_fn_state();
    g_cg_taskscopes.clear();
    g_cg_taskscope_tasks.clear();
    g_cg_ns_snaps.clear();
    g_cg_vs_refs.clear();
    g_cg_vs_fields.clear();
    g_cg_div_added.clear();
    g_cg_hoist_divs.clear();
}

// ============================================================================
// Part 1: Task Result Helpers, Task Joins, Task Flow & Task Boxes
// ============================================================================

fn cg_has_task_result_stacks(sp_id: u32) -> bool {
    let sp = g_tc_specs[sp_id as i64];
    var ri: u32 = 0;
    while ri < sp.rets_len {
        if cg_is_bytes_t(g_tc_type_ids[(sp.rets_off + ri) as i64]) { return true; }
        ri += 1;
    }
    return false;
}

fn cg_emit_task_result_field_decls(sp_id: u32, out: u8[>..]&) {
    let sp = g_tc_specs[sp_id as i64];
    var ri: u32 = 0;
    while ri < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
        if cg_is_resz(rt) {
            cg_emit_core_types();
            cg_out_s(out, "    k_stack *");
            cg_out_str(out, cg_task_result_stk_field(ri));
            cg_out_s(out, ";\n    ");
            cg_out_str(out, cg_rz_ct(rt));
            cg_out_c(out, ' ');
            cg_out_str(out, cg_task_result_field(ri));
            cg_out_s(out, ";\n");
        } else if cg_is_bytes_t(rt) {
            cg_out_s(out, "    k_stack *");
            cg_out_str(out, cg_task_result_stk_field(ri));
            cg_out_s(out, ";\n    uint8_t *");
            cg_out_str(out, cg_task_result_field(ri));
            cg_out_s(out, ";\n");
        } else {
            cg_out_s(out, "    ");
            cg_out_str(out, cg_ct(rt, true));
            cg_out_c(out, ' ');
            cg_out_str(out, cg_task_result_field(ri));
            cg_out_s(out, ";\n");
        }
        ri += 1;
    }
}

fn cg_emit_task_result_stack_init(sp_id: u32, access: const u8[:], out: u8[>..]&, indent: const u8[:] = "    ") {
    let sp = g_tc_specs[sp_id as i64];
    var ri: u32 = 0;
    while ri < sp.rets_len {
        if cg_is_bytes_t(g_tc_type_ids[(sp.rets_off + ri) as i64]) {
            cg_out_s(out, indent);
            cg_out_s(out, access);
            cg_out_str(out, cg_task_result_stk_field(ri));
            cg_out_s(out, " = NULL;\n");
        }
        ri += 1;
    }
}

fn cg_emit_task_result_stack_close(sp_id: u32, access: const u8[:], out: u8[>..]&, indent: const u8[:] = "    ") {
    let sp = g_tc_specs[sp_id as i64];
    var ri: u32 = 0;
    while ri < sp.rets_len {
        if cg_is_bytes_t(g_tc_type_ids[(sp.rets_off + ri) as i64]) {
            cg_out_s(out, indent);
            cg_out_s(out, "k_task_stack_close(&");
            cg_out_s(out, access);
            cg_out_str(out, cg_task_result_stk_field(ri));
            cg_out_s(out, ");\n");
        }
        ri += 1;
    }
}

fn cg_emit_task_join_return(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    let info = g_cg_sinfo[sp_id as i64];
    var ri: u32 = 0;
    while ri < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
        let res = cg_task_result_field(ri);
        if cg_is_resz(rt) {
            let stk = cg_task_result_stk_field(ri);
            let src_base = if cg_is_frame_obj(rt) {
                cg_cat_sc(cg_fo_tail_hdr(rt, cg_cat_ss("f.", res)), ".base")
            } else {
                cg_cat_s_str_s("f.", res, ".base")
            };
            cg_out_s(g_cg_code, "    {\n        size_t k_nb = (size_t)(f.");
            cg_out_str(g_cg_code, stk);
            cg_out_s(g_cg_code, "->top - ");
            cg_out_str(g_cg_code, src_base);
            cg_out_s(g_cg_code, ");\n");
            if g_cg_opts.checked_data_stacks {
                cg_out_s(g_cg_code, "        k_stack_check(k_dst");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, "->top, (uint64_t)k_nb);\n");
            }
            if cg_is_frame_obj(rt) {
                cg_out_s(g_cg_code, "        uint8_t *k_db = k_dst");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, "->top;\n        if (k_nb) K_MEMCPY(k_db, ");
                cg_out_str(g_cg_code, src_base);
                cg_out_s(g_cg_code, ", k_nb);\n        k_dst");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, "->top += k_nb;\n        *k_rl");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, " = f.");
                cg_out_str(g_cg_code, res);
                cg_out_s(g_cg_code, ";\n        ");
                let rlex = cg_cat_sc(cg_cat_si("(*k_rl", ri), ")");
                cg_out_str(g_cg_code, cg_fo_tail_hdr(rt, rlex));
                cg_out_s(g_cg_code, ".base = k_db;\n");
            } else {
                cg_out_s(g_cg_code, "        if (k_nb) K_MEMCPY(k_dst");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, "->top, ");
                cg_out_str(g_cg_code, src_base);
                cg_out_s(g_cg_code, ", k_nb);\n        k_dst");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, "->top += k_nb;\n        *k_rl");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, " = f.");
                cg_out_str(g_cg_code, res);
                cg_out_s(g_cg_code, ".len;\n");
            }
            cg_out_s(g_cg_code, "        k_task_stack_close(&f.");
            cg_out_str(g_cg_code, stk);
            cg_out_s(g_cg_code, ");\n    }\n");
        } else if cg_is_bytes_t(rt) {
            let stk = cg_task_result_stk_field(ri);
            cg_out_s(g_cg_code, "    {\n        size_t k_nb = (size_t)(f.");
            cg_out_str(g_cg_code, stk);
            cg_out_s(g_cg_code, "->top - f.");
            cg_out_str(g_cg_code, res);
            cg_out_s(g_cg_code, ");\n");
            if g_cg_opts.checked_data_stacks {
                cg_out_s(g_cg_code, "        k_stack_check(k_dst");
                cg_out_u64(g_cg_code, ri);
                cg_out_s(g_cg_code, "->top, (uint64_t)k_nb);\n");
            }
            cg_out_s(g_cg_code, "        if (k_nb) K_MEMCPY(k_dst");
            cg_out_u64(g_cg_code, ri);
            cg_out_s(g_cg_code, "->top, f.");
            cg_out_str(g_cg_code, res);
            cg_out_s(g_cg_code, ", k_nb);\n        k_dst");
            cg_out_u64(g_cg_code, ri);
            cg_out_s(g_cg_code, "->top += k_nb;\n        k_task_stack_close(&f.");
            cg_out_str(g_cg_code, stk);
            cg_out_s(g_cg_code, ");\n    }\n");
        } else if (ri as i32) != info.cret {
            cg_out_s(g_cg_code, "    *k_r");
            cg_out_u64(g_cg_code, ri);
            cg_out_s(g_cg_code, " = f.");
            cg_out_str(g_cg_code, res);
            cg_out_s(g_cg_code, ";\n");
        }
        ri += 1;
    }
    if info.cret >= 0 {
        cg_out_s(g_cg_code, "    return f.");
        cg_out_str(g_cg_code, cg_task_result_field(info.cret as u32));
        cg_out_s(g_cg_code, ";\n");
    }
}

// Generic child-node visitor helper used by cancel scan, task-flow collect, and debug walk.
// Mirrors C++ `RunChildren(n, fn)` (skips non-executing bodies like nested FnDecl/FunVal).
recursive fn cg_scan_cancel_erased(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_CALL {
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if (ci.flags & CF_TASK_CANCEL) != 0 && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
                let obj = g_ast_nodes[n.a as i64].a;
                if obj != NO_ID && g_ast_nodes[obj as i64].kind == NK_IDENT {
                    g_cg_e_cancel_names.push(g_ast_nodes[obj as i64].text);
                }
            }
        }
        cg_scan_cancel_erased(n.a);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { cg_scan_cancel_erased(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { cg_scan_cancel_erased(ci.fv_body); }
        }
        return;
    }
    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return; }
        var i: u32 = 0;
        while i < n.b { cg_scan_cancel_erased(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_scan_cancel_erased(n.c);
        return;
    }
    if k == NK_INLINEBLOCK { cg_scan_cancel_erased(n.c); return; }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_scan_cancel_erased(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_scan_cancel_erased(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_IFEXPR { cg_scan_cancel_erased(n.a); cg_scan_cancel_erased(n.b); cg_scan_cancel_erased(n.c); return; }
    if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_scan_cancel_erased(n.a); cg_scan_cancel_erased(n.b); return;
    }
    if k == NK_SLICEEXPR { cg_scan_cancel_erased(n.a); cg_scan_cancel_erased(n.b); cg_scan_cancel_erased(n.c); return; }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INCDEC || k == NK_BREAK || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_DEFER {
        cg_scan_cancel_erased(n.a); return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        cg_scan_cancel_erased(fd.iter);
        cg_scan_cancel_erased(fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        cg_scan_cancel_erased(n.a);
        var i: u32 = 0;
        while i < n.c { cg_scan_cancel_erased(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_scan_cancel_erased(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_scan_cancel_erased(n.a); cg_scan_cancel_erased(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b { cg_scan_cancel_erased(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { cg_scan_cancel_erased(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        cg_scan_cancel_erased(sl.spread);
        return;
    }
}

fn cg_emit_cancel_erased_initial(initial: u32, cleanup: u32, sp_expr: const u8[:], at_expr: const u8[:],
                                 out: u8[>..]&, indent: const u8[:]) {
    if initial == NO_ID || g_ast_types[initial as i64].kind != TY_STRUCT { return; }
    let si = cg_si(initial);
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    g_cg_e_cancel_names.clear();
    if cleanup != NO_ID && g_tc_specs[cleanup as i64].body != NO_ID {
        cg_scan_cancel_erased(g_tc_specs[cleanup as i64].body);
    }
    let tok = cg_sanitize("token");
    var fi: u32 = 0;
    while fi < inst.ftypes_len {
        let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
        if !tc_is_erased_task_type(ft) { fi += 1; continue; }
        let fname = g_ast_fields[(st.fields_off + fi) as i64].name;
        var cancelled = false;
        var ci: i64 = 0;
        while ci < g_cg_e_cancel_names.len {
            if ast_span_eq(g_cg_e_cancel_names[ci], fname) { cancelled = true; break; }
            ci += 1;
        }
        if !cancelled {
            cg_out_s(out, indent);
            cg_out_s(out, "k_erased_task_cancel(f->initial.");
            cg_out_str(out, cg_sanitize_ast(fname));
            cg_out_c(out, '.');
            cg_out_str(out, tok);
            cg_out_s(out, ", ");
            cg_out_s(out, sp_expr);
            cg_out_s(out, ", ");
            cg_out_s(out, at_expr);
            cg_out_s(out, ");\n");
        }
        fi += 1;
    }
}

fn cg_emit_foreign_task_join(sp_id: u32) {
    if g_cg_taskcode[sp_id as i64].valid { return; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let initial = g_tc_type_ids[sp.argtypes_off as i64];
    let result = g_tc_type_ids[sp.rets_off as i64];
    if cg_is_large_fixed(result) {
        cg_fail(sf.fileidx, sf.line, "native task result exceeds native poll storage limit");
    }
    g_cg_usestasks = true;
    cg_reset_fn_all();
    g_cg_curspec = sp_id;
    let info = g_cg_sinfo[sp_id as i64];
    let params = cg_sig_params(sp_id, true, false);
    let name = info.cname;
    let frame = cg_unique(cg_cat_sc(name, "_frame"));
    let poll = cg_unique(cg_cat_sc(name, "_poll"));
    let cancel = cg_unique(cg_cat_sc(name, "_cancel"));
    let drain = cg_unique(cg_cat_sc(name, "_drain"));
    let finish = cg_unique(cg_cat_sc(name, "_finish"));
    let arm = cg_unique(cg_cat_sc(name, "_arm"));
    let ops = cg_unique(cg_cat_sc(name, "_ops"));
    g_cg_taskcode[sp_id as i64] = CgTaskCode { frame: frame, ops: ops, valid: true };
    let ret = cg_sig_ret(sp_id);
    let ict = cg_ct(initial, true);
    let rct = cg_ct(result, true);
    let tok = cg_sanitize("token");
    let loc_args = cg_loc_args(sf.fileidx, sf.line);
    let p0 = cg_local_name(g_tc_var_ids[sp.params_off as i64]);
    let noff = g_cg_spectext_names.len as u32;
    g_cg_spectext_names.push(name);
    let begin_pos = g_cg_code.len;

    cg_out_s(g_cg_code, "typedef struct {\n    ");
    cg_out_str(g_cg_code, ict);
    cg_out_s(g_cg_code, " initial;\n    ");
    cg_out_str(g_cg_code, rct);
    cg_out_s(g_cg_code, " result;\n");
    if info.located { cg_out_s(g_cg_code, "    const k_loc *at;\n"); }
    cg_out_s(g_cg_code, "} ");
    cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, ";\n");

    // poll
    cg_out_s(g_cg_code, "static k_task_poll "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    const k_foreign_task *op = k_foreign_task_get(f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ");\n    return op && op->result_size == sizeof(f->result) ?\n        op->poll(op->frame, &f->result) : K_TASK_POLL_ERROR;\n}\n");
    // cancel
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    const k_foreign_task *op = k_foreign_task_get(f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ");\n    if (op && op->request_cancel) op->request_cancel(op->frame);\n}\n");
    // drain
    cg_out_s(g_cg_code, "static bool "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    const k_foreign_task *op = k_foreign_task_get(f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ");\n    return !op || op->drain(op->frame);\n}\n");
    // finish
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, "(void *context, k_task_state state, bool started) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    const k_foreign_task *op = k_foreign_task_get(f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ");\n    if (op) op->finish(op->frame, state, started);\n}\n");
    // arm
    cg_out_s(g_cg_code, "static bool "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, "(void *context, const k_task_waker *waker) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    const k_foreign_task *op = k_foreign_task_get(f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ");\n    return k_foreign_task_arm(op, waker);\n}\n");
    // ops & join
    cg_out_s(g_cg_code, "static const k_task_ops "); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, " = { "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, " };\nstatic "); cg_out_str(g_cg_code, ret);
    cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, name);
    cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
    cg_out_s(g_cg_code, ") {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " f;\n    f.initial = "); cg_out_str(g_cg_code, p0);
    cg_out_s(g_cg_code, ";\n    if (!k_task_join_local(&f, &"); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, ")) k_abort(K_E_TAG, "); cg_out_str(g_cg_code, loc_args);
    cg_out_s(g_cg_code, ");\n");
    cg_out_s(g_cg_code, if info.cret >= 0 { "    return f.result;\n}\n\n" } else { "    *k_r0 = f.result;\n}\n\n" });

    g_cg_spectexts.push(CgSpecText {
        sp: sp_id, er: false, begin: begin_pos, end: g_cg_code.len, names_off: noff, names_len: 1,
    });
    g_cg_curspec = NO_ID;
}

fn cg_emit_erased_task_join(sp_id: u32) {
    if g_cg_taskcode[sp_id as i64].valid { return; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let initial = g_tc_type_ids[sp.argtypes_off as i64];
    g_cg_usestasks = true;
    cg_reset_fn_all();
    g_cg_curspec = sp_id;
    let info = g_cg_sinfo[sp_id as i64];
    let params = cg_sig_params(sp_id, true, false);
    let name = info.cname;
    let frame = cg_unique(cg_cat_sc(name, "_frame"));
    let poll = cg_unique(cg_cat_sc(name, "_poll"));
    let cancel = cg_unique(cg_cat_sc(name, "_cancel"));
    let drain = cg_unique(cg_cat_sc(name, "_drain"));
    let finish = cg_unique(cg_cat_sc(name, "_finish"));
    let arm = cg_unique(cg_cat_sc(name, "_arm"));
    let ops = cg_unique(cg_cat_sc(name, "_ops"));
    g_cg_taskcode[sp_id as i64] = CgTaskCode { frame: frame, ops: ops, valid: true };
    let ret = cg_sig_ret(sp_id);
    let ict = cg_ct(initial, true);
    let loc_args = cg_loc_args(sf.fileidx, sf.line);
    let tok = cg_sanitize("token");
    let sp_arg = if info.needssp { "f->sp" } else { "0" };
    let at_arg = if info.located { "f->at" } else { "NULL" };
    let p0 = cg_local_name(g_tc_var_ids[sp.params_off as i64]);
    let noff = g_cg_spectext_names.len as u32;
    g_cg_spectext_names.push(name);
    let begin_pos = g_cg_code.len;

    cg_out_s(g_cg_code, "typedef struct {\n    "); cg_out_str(g_cg_code, ict);
    cg_out_s(g_cg_code, " initial;\n");
    cg_emit_task_result_field_decls(sp_id, g_cg_code);
    if info.needssp { cg_out_s(g_cg_code, "    int64_t sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    const k_loc *at;\n"); }
    cg_out_s(g_cg_code, "} "); cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, ";\n");

    // poll
    cg_out_s(g_cg_code, "static k_task_poll "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ";\n    return h && h->vt && h->vt->poll ? h->vt->poll(h, f, ");
    cg_out_s(g_cg_code, sp_arg); cg_out_s(g_cg_code, ", "); cg_out_s(g_cg_code, at_arg);
    cg_out_s(g_cg_code, ") : K_TASK_POLL_ERROR;\n}\n");
    // cancel
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ";\n    if (h && h->vt && h->vt->request_cancel) h->vt->request_cancel(h);\n}\n");
    // drain
    cg_out_s(g_cg_code, "static bool "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ";\n    return !h || !h->vt || !h->vt->drain || h->vt->drain(h, ");
    cg_out_s(g_cg_code, sp_arg); cg_out_s(g_cg_code, ", "); cg_out_s(g_cg_code, at_arg);
    cg_out_s(g_cg_code, ");\n}\n");
    // finish
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, "(void *context, k_task_state state, bool started) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ";\n    if (h && h->vt && h->vt->finish) h->vt->finish(h, state, started, ");
    cg_out_s(g_cg_code, sp_arg); cg_out_s(g_cg_code, ", "); cg_out_s(g_cg_code, at_arg);
    cg_out_s(g_cg_code, ");\n    f->initial."); cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, " = 0;\n    if (state != K_TASK_SUCCEEDED) {\n");
    cg_emit_task_result_stack_close(sp_id, "f->", g_cg_code, "        ");
    cg_out_s(g_cg_code, "    }\n}\n");
    // arm
    cg_out_s(g_cg_code, "static bool "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, "(void *context, const k_task_waker *waker) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)f->initial.");
    cg_out_str(g_cg_code, tok);
    cg_out_s(g_cg_code, ";\n    return h && h->vt && h->vt->arm && h->vt->arm(h, waker);\n}\n");
    // ops & join
    cg_out_s(g_cg_code, "static const k_task_ops "); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, " = { "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, " };\nstatic "); cg_out_str(g_cg_code, ret);
    cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, name);
    cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
    cg_out_s(g_cg_code, ") {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " f;\n    f.initial = "); cg_out_str(g_cg_code, p0);
    cg_out_s(g_cg_code, ";\n");
    cg_emit_task_result_stack_init(sp_id, "f.", g_cg_code, "    ");
    if info.needssp { cg_out_s(g_cg_code, "    f.sp = k_sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    f.at = k_at;\n"); }
    cg_out_s(g_cg_code, "    if (!k_task_join_local(&f, &"); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, ")) k_abort(K_E_TAG, "); cg_out_str(g_cg_code, loc_args);
    cg_out_s(g_cg_code, ");\n");
    cg_emit_task_join_return(sp_id);
    cg_out_s(g_cg_code, "}\n\n");

    g_cg_spectexts.push(CgSpecText {
        sp: sp_id, er: false, begin: begin_pos, end: g_cg_code.len, names_off: noff, names_len: 1,
    });
    g_cg_curspec = NO_ID;
}

fn cg_emit_comb_sync(ch_sp: u32, idx: u32, ind_str: const u8[:]) {
    let ci = g_cg_sinfo[ch_sp as i64];
    if ci.needssp {
        cg_out_s(g_cg_code, ind_str);
        cg_out_s(g_cg_code, "f->cf");
        cg_out_u64(g_cg_code, idx);
        cg_out_s(g_cg_code, ".sp = f->sp;\n");
    }
    if ci.located {
        cg_out_s(g_cg_code, ind_str);
        cg_out_s(g_cg_code, "f->cf");
        cg_out_u64(g_cg_code, idx);
        cg_out_s(g_cg_code, ".at = f->at;\n");
    }
}

recursive fn cg_emit_combinator_task_join(sp_id: u32) {
    if g_cg_taskcode[sp_id as i64].valid { return; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let coff = g_tc_fn_comb_off[sp.fn_id as i64];
    let clen = g_tc_fn_comb_len[sp.fn_id as i64];
    let is_select = sf.task_comb == 2;
    var i: u32 = 0;
    while i < clen {
        let ch = g_tc_comb_kids[(coff + i) as i64];
        cg_emit_task_join(ch);
        let slot = cg_stk_slot(sp_id);
        let cid = g_cg_stk_calls.len as u32;
        g_cg_stk_calls.push(CgStackCall {
            callee: ch, offset: 0, fileidx: sf.fileidx, line: sf.line, next: g_cg_stk_call_head[slot],
        });
        g_cg_stk_call_head[slot] = cid;
        i += 1;
    }
    let initial = g_tc_type_ids[sp.argtypes_off as i64];
    g_cg_usestasks = true;
    cg_reset_fn_all();
    g_cg_curspec = sp_id;
    let info = g_cg_sinfo[sp_id as i64];
    let params = cg_sig_params(sp_id, true, false);
    let name = info.cname;
    let frame = cg_unique(cg_cat_sc(name, "_frame"));
    let poll = cg_unique(cg_cat_sc(name, "_poll"));
    let cancel = cg_unique(cg_cat_sc(name, "_cancel"));
    let drain = cg_unique(cg_cat_sc(name, "_drain"));
    let finish = cg_unique(cg_cat_sc(name, "_finish"));
    let arm = cg_unique(cg_cat_sc(name, "_arm"));
    let ops = cg_unique(cg_cat_sc(name, "_ops"));
    g_cg_taskcode[sp_id as i64] = CgTaskCode { frame: frame, ops: ops, suspends: true, valid: true };
    let ret = cg_sig_ret(sp_id);
    let ict = cg_ct(initial, true);
    let loc_args = cg_loc_args(sf.fileidx, sf.line);
    if is_select {
        let et0 = g_tc_type_ids[sp.rets_off as i64];
        if (g_ast_types[et0 as i64].flags & TYF_VARMODE) == 0 { let _ = cg_ct(et0, true); }
    }
    let noff = g_cg_spectext_names.len as u32;
    g_cg_spectext_names.push(name);
    let begin_pos = g_cg_code.len;

    cg_out_s(g_cg_code, "typedef struct {\n    "); cg_out_str(g_cg_code, ict);
    cg_out_s(g_cg_code, " initial;\n");
    cg_emit_task_result_field_decls(sp_id, g_cg_code);
    if info.needssp { cg_out_s(g_cg_code, "    int64_t sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    const k_loc *at;\n"); }
    cg_out_s(g_cg_code, "    uint8_t suspended;\n    bool cancelling;\n    uint32_t rr;\n");
    if is_select { cg_out_s(g_cg_code, "    int32_t winner;\n"); }
    i = 0;
    while i < clen {
        let ch = g_tc_comb_kids[(coff + i) as i64];
        cg_out_s(g_cg_code, "    k_task_embedded ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ";\n    "); cg_out_str(g_cg_code, g_cg_taskcode[ch as i64].frame);
        cg_out_s(g_cg_code, " cf"); cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ";\n");
        i += 1;
    }
    cg_out_s(g_cg_code, "} "); cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, ";\n");

    // poll
    cg_out_s(g_cg_code, "static k_task_poll "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    if (f->suspended == 0) {\n        f->suspended = 1;\n        f->cancelling = false;\n        f->rr = 0;\n");
    if is_select { cg_out_s(g_cg_code, "        f->winner = -1;\n"); }
    i = 0;
    while i < clen {
        let ch = g_tc_comb_kids[(coff + i) as i64];
        let cf = cg_sanitize(cg_str(cg_cat_si("c", i)));
        cg_out_s(g_cg_code, "        f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, " = (k_task_embedded){0};\n        K_MEMZERO(&f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", sizeof(f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, "));\n        f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".initial = f->initial."); cg_out_str(g_cg_code, cf); cg_out_s(g_cg_code, ";\n");
        cg_emit_comb_sync(ch, i, "        ");
        cg_out_s(g_cg_code, "        if (!k_task_embedded_init(&f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", &f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", &"); cg_out_str(g_cg_code, g_cg_taskcode[ch as i64].ops);
        cg_out_s(g_cg_code, ")) { f->suspended = 4; goto fail_drain; }\n");
        i += 1;
    }
    cg_out_s(g_cg_code, "    }\n    if (f->suspended == 1) {\n");
    if !is_select {
        cg_out_s(g_cg_code, "        bool k_all_done = true;\n        uint32_t k_start = f->rr++;\n        for (uint32_t k_step = 0; k_step < ");
        cg_out_u64(g_cg_code, clen);
        cg_out_s(g_cg_code, "u; ++k_step) {\n            switch ((k_start + k_step) % ");
        cg_out_u64(g_cg_code, clen); cg_out_s(g_cg_code, "u) {\n");
        i = 0;
        while i < clen {
            let ch = g_tc_comb_kids[(coff + i) as i64];
            cg_out_s(g_cg_code, "            case "); cg_out_u64(g_cg_code, i);
            cg_out_s(g_cg_code, "u:\n                if (f->ch"); cg_out_u64(g_cg_code, i);
            cg_out_s(g_cg_code, ".task.state != K_TASK_SUCCEEDED) {\n");
            cg_emit_comb_sync(ch, i, "                    ");
            cg_out_s(g_cg_code, "                    k_task_poll k_st = k_task_embedded_poll(&f->ch");
            cg_out_u64(g_cg_code, i);
            cg_out_s(g_cg_code, ");\n                    if (k_st == K_TASK_POLL_ERROR) { f->suspended = 4; goto fail_drain; }\n                    if (k_st == K_TASK_POLL_PENDING) k_all_done = false;\n                }\n                break;\n");
            i += 1;
        }
        cg_out_s(g_cg_code, "            }\n        }\n        if (!k_all_done) return K_TASK_POLL_PENDING;\n");
        var out_ri: u32 = 0;
        i = 0;
        while i < clen {
            let ch = g_tc_comb_kids[(coff + i) as i64];
            let csp = g_tc_specs[ch as i64];
            var r: u32 = 0;
            while r < csp.rets_len {
                let rt = g_tc_type_ids[(csp.rets_off + r) as i64];
                let dst_rf = cg_task_result_field(out_ri);
                let src_rf = cg_task_result_field(r);
                if cg_is_bytes_t(rt) {
                    let dst_sf = cg_task_result_stk_field(out_ri);
                    let src_sf = cg_task_result_stk_field(r);
                    cg_out_s(g_cg_code, "        f->"); cg_out_str(g_cg_code, dst_sf);
                    cg_out_s(g_cg_code, " = f->cf"); cg_out_u64(g_cg_code, i);
                    cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_sf);
                    cg_out_s(g_cg_code, ";\n        f->"); cg_out_str(g_cg_code, dst_rf);
                    cg_out_s(g_cg_code, " = f->cf"); cg_out_u64(g_cg_code, i);
                    cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_rf);
                    cg_out_s(g_cg_code, ";\n        f->cf"); cg_out_u64(g_cg_code, i);
                    cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_sf); cg_out_s(g_cg_code, " = NULL;\n");
                } else {
                    cg_out_s(g_cg_code, "        f->"); cg_out_str(g_cg_code, dst_rf);
                    cg_out_s(g_cg_code, " = f->cf"); cg_out_u64(g_cg_code, i);
                    cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_rf); cg_out_s(g_cg_code, ";\n");
                }
                out_ri += 1;
                r += 1;
            }
            i += 1;
        }
        cg_out_s(g_cg_code, "        f->suspended = 3;\n        return K_TASK_POLL_READY;\n    }\n");
    } else {
        cg_out_s(g_cg_code, "        uint32_t k_start = f->rr++;\n        for (uint32_t k_step = 0; k_step < ");
        cg_out_u64(g_cg_code, clen);
        cg_out_s(g_cg_code, "u; ++k_step) {\n            switch ((k_start + k_step) % ");
        cg_out_u64(g_cg_code, clen); cg_out_s(g_cg_code, "u) {\n");
        i = 0;
        while i < clen {
            let ch = g_tc_comb_kids[(coff + i) as i64];
            cg_out_s(g_cg_code, "            case "); cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, "u: {\n");
            cg_emit_comb_sync(ch, i, "                ");
            cg_out_s(g_cg_code, "                k_task_poll k_st = k_task_embedded_poll(&f->ch");
            cg_out_u64(g_cg_code, i);
            cg_out_s(g_cg_code, ");\n                if (k_st == K_TASK_POLL_READY) {\n                    f->winner = ");
            cg_out_u64(g_cg_code, i);
            cg_out_s(g_cg_code, ";\n                    f->suspended = 2;\n");
            var j: u32 = 0;
            while j < clen {
                if j != i {
                    cg_out_s(g_cg_code, "                    k_task_embedded_cancel(&f->ch");
                    cg_out_u64(g_cg_code, j); cg_out_s(g_cg_code, ");\n");
                }
                j += 1;
            }
            cg_out_s(g_cg_code, "                    goto drain_losers;\n                }\n                if (k_st == K_TASK_POLL_ERROR) { f->suspended = 4; goto fail_drain; }\n                break;\n            }\n");
            i += 1;
        }
        cg_out_s(g_cg_code, "            }\n        }\n        return K_TASK_POLL_PENDING;\n    }\n    if (f->suspended == 2) {\n    drain_losers:;\n        bool k_drained = true;\n");
        var j: u32 = 0;
        while j < clen {
            let ch = g_tc_comb_kids[(coff + j) as i64];
            cg_out_s(g_cg_code, "        if (f->winner != "); cg_out_u64(g_cg_code, j);
            cg_out_s(g_cg_code, " && f->ch"); cg_out_u64(g_cg_code, j);
            cg_out_s(g_cg_code, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch");
            cg_out_u64(g_cg_code, j); cg_out_s(g_cg_code, ".task.state)) {\n");
            cg_emit_comb_sync(ch, j, "            ");
            cg_out_s(g_cg_code, "            if (!k_task_embedded_drain(&f->ch"); cg_out_u64(g_cg_code, j);
            cg_out_s(g_cg_code, ")) k_drained = false;\n        }\n");
            j += 1;
        }
        cg_out_s(g_cg_code, "        if (!k_drained) return K_TASK_POLL_PENDING;\n");
        let et = g_tc_type_ids[sp.rets_off as i64];
        let ei = cg_ei_of(et);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        if (g_ast_types[et as i64].flags & TYF_VARMODE) != 0 {
            let ts = cg_tag_size(ein.en_id);
            let tct = cg_int_ct(cg_tag_store(ein.en_id), true);
            cg_out_s(g_cg_code, "        k_task_stack_open(&f->result_stk0);\n        f->result = f->result_stk0->top;\n        switch (f->winner) {\n");
            var vi: u32 = 0;
            while vi < clen {
                let tval = cg_tag_const(ei, vi);
                cg_out_s(g_cg_code, "        case "); cg_out_u64(g_cg_code, vi); cg_out_s(g_cg_code, ": {\n");
                if g_cg_opts.checked_data_stacks {
                    cg_out_s(g_cg_code, "            k_stack_check(f->result_stk0->top, (uint64_t)");
                    cg_out_i64(g_cg_code, ts); cg_out_s(g_cg_code, ");\n");
                }
                cg_out_s(g_cg_code, "            *("); cg_out_s(g_cg_code, tct);
                cg_out_s(g_cg_code, " *)f->result_stk0->top = "); cg_out_str(g_cg_code, tval);
                cg_out_s(g_cg_code, ";\n            f->result_stk0->top += ");
                cg_out_i64(g_cg_code, ts); cg_out_s(g_cg_code, ";\n");
                let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len {
                    let rt = g_tc_type_ids[(vr.ftypes_off + fi) as i64];
                    let src_rf = cg_task_result_field(fi);
                    if cg_is_bytes_t(rt) {
                        let src_sf = cg_task_result_stk_field(fi);
                        cg_out_s(g_cg_code, "            {\n                size_t k_nb = (size_t)(f->cf");
                        cg_out_u64(g_cg_code, vi); cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_sf);
                        cg_out_s(g_cg_code, "->top - f->cf"); cg_out_u64(g_cg_code, vi);
                        cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_rf); cg_out_s(g_cg_code, ");\n");
                        if g_cg_opts.checked_data_stacks {
                            cg_out_s(g_cg_code, "                k_stack_check(f->result_stk0->top, (uint64_t)k_nb);\n");
                        }
                        cg_out_s(g_cg_code, "                if (k_nb) K_MEMCPY(f->result_stk0->top, f->cf");
                        cg_out_u64(g_cg_code, vi); cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_rf);
                        cg_out_s(g_cg_code, ", k_nb);\n                f->result_stk0->top += k_nb;\n                k_task_stack_close(&f->cf");
                        cg_out_u64(g_cg_code, vi); cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_sf);
                        cg_out_s(g_cg_code, ");\n            }\n");
                    } else {
                        let rct = cg_ct(rt, true);
                        let fsz = cg_fixed_size(rt);
                        cg_out_s(g_cg_code, "            {\n                "); cg_out_str(g_cg_code, rct);
                        cg_out_s(g_cg_code, " k_v = f->cf"); cg_out_u64(g_cg_code, vi);
                        cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_rf); cg_out_s(g_cg_code, ";\n");
                        if fsz > 0 {
                            if g_cg_opts.checked_data_stacks {
                                cg_out_s(g_cg_code, "                k_stack_check(f->result_stk0->top, (uint64_t)");
                                cg_out_i64(g_cg_code, fsz); cg_out_s(g_cg_code, ");\n");
                            }
                            cg_out_s(g_cg_code, "                K_MEMCPY(f->result_stk0->top, &k_v, ");
                            cg_out_i64(g_cg_code, fsz);
                            cg_out_s(g_cg_code, ");\n                f->result_stk0->top += ");
                            cg_out_i64(g_cg_code, fsz); cg_out_s(g_cg_code, ";\n");
                        } else {
                            cg_out_s(g_cg_code, "                (void)k_v;\n");
                        }
                        cg_out_s(g_cg_code, "            }\n");
                    }
                    fi += 1;
                }
                cg_out_s(g_cg_code, "            break;\n        }\n");
                vi += 1;
            }
            cg_out_s(g_cg_code, "        }\n");
        } else {
            cg_out_s(g_cg_code, "        K_MEMZERO(&f->result, sizeof(f->result));\n        switch (f->winner) {\n");
            var vi: u32 = 0;
            while vi < clen {
                let tval = cg_tag_const(ei, vi);
                let ev = g_ast_variants[(en.vars_off + vi) as i64];
                let vname = cg_sanitize_ast(ev.name);
                cg_out_s(g_cg_code, "        case "); cg_out_u64(g_cg_code, vi);
                cg_out_s(g_cg_code, ":\n            f->result.tag = "); cg_out_str(g_cg_code, tval);
                cg_out_s(g_cg_code, ";\n");
                var fi: u32 = 0;
                while fi < ev.fields_len {
                    let fname = cg_sanitize_ast(g_ast_fields[(ev.fields_off + fi) as i64].name);
                    let src_rf = cg_task_result_field(fi);
                    cg_out_s(g_cg_code, "            f->result.u.v_"); cg_out_str(g_cg_code, vname);
                    cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, fname);
                    cg_out_s(g_cg_code, " = f->cf"); cg_out_u64(g_cg_code, vi);
                    cg_out_c(g_cg_code, '.'); cg_out_str(g_cg_code, src_rf); cg_out_s(g_cg_code, ";\n");
                    fi += 1;
                }
                cg_out_s(g_cg_code, "            break;\n");
                vi += 1;
            }
            cg_out_s(g_cg_code, "        }\n");
        }
        cg_out_s(g_cg_code, "        f->suspended = 3;\n        return K_TASK_POLL_READY;\n    }\n");
    }
    cg_out_s(g_cg_code, "    if (f->suspended == 3) return K_TASK_POLL_READY;\nfail_drain:;\n    {\n        bool k_fdrained = true;\n");
    var j: u32 = 0;
    while j < clen {
        let ch = g_tc_comb_kids[(coff + j) as i64];
        cg_out_s(g_cg_code, "        if (f->ch"); cg_out_u64(g_cg_code, j);
        cg_out_s(g_cg_code, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch");
        cg_out_u64(g_cg_code, j); cg_out_s(g_cg_code, ".task.state)) {\n            k_task_embedded_cancel(&f->ch");
        cg_out_u64(g_cg_code, j); cg_out_s(g_cg_code, ");\n");
        cg_emit_comb_sync(ch, j, "            ");
        cg_out_s(g_cg_code, "            if (!k_task_embedded_drain(&f->ch"); cg_out_u64(g_cg_code, j);
        cg_out_s(g_cg_code, ")) k_fdrained = false;\n        }\n");
        j += 1;
    }
    cg_out_s(g_cg_code, "        return k_fdrained ? K_TASK_POLL_ERROR : K_TASK_POLL_PENDING;\n    }\n}\n");

    // cancel
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    f->cancelling = true;\n    if (f->suspended > 0) {\n");
    i = 0;
    while i < clen {
        cg_out_s(g_cg_code, "        if (f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ".task.state)) k_task_embedded_cancel(&f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ");\n");
        i += 1;
    }
    cg_out_s(g_cg_code, "    }\n}\n");

    // drain
    cg_out_s(g_cg_code, "static bool "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    f->cancelling = true;\n    if (f->suspended == 0) return true;\n    bool k_drained = true;\n");
    i = 0;
    while i < clen {
        let ch = g_tc_comb_kids[(coff + i) as i64];
        cg_out_s(g_cg_code, "    if (f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ".task.state)) {\n");
        cg_emit_comb_sync(ch, i, "        ");
        cg_out_s(g_cg_code, "        if (!k_task_embedded_drain(&f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ")) k_drained = false;\n    }\n");
        i += 1;
    }
    cg_out_s(g_cg_code, "    return k_drained;\n}\n");

    // arm
    cg_out_s(g_cg_code, "static bool "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, "(void *context, const k_task_waker *waker) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    if (f->suspended == 0 || f->suspended == 3) return false;\n    bool k_any = false;\n");
    i = 0;
    while i < clen {
        cg_out_s(g_cg_code, "    if (f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ".task.state)) {\n        k_any = true;\n        if (!k_task_embedded_arm(&f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ", waker)) return false;\n    }\n");
        i += 1;
    }
    cg_out_s(g_cg_code, "    return k_any;\n}\n");

    // finish
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, "(void *context, k_task_state state, bool started) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *)context;\n    if (!started || f->suspended == 0) {\n");
    i = 0;
    while i < clen {
        let ch = g_tc_comb_kids[(coff + i) as i64];
        let cf = cg_sanitize(cg_str(cg_cat_si("c", i)));
        cg_out_s(g_cg_code, "        f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, " = (k_task_embedded){0};\n        K_MEMZERO(&f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", sizeof(f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, "));\n        f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".initial = f->initial."); cg_out_str(g_cg_code, cf); cg_out_s(g_cg_code, ";\n");
        cg_emit_comb_sync(ch, i, "        ");
        cg_out_s(g_cg_code, "        if ("); cg_out_str(g_cg_code, g_cg_taskcode[ch as i64].ops);
        cg_out_s(g_cg_code, ".finish) "); cg_out_str(g_cg_code, g_cg_taskcode[ch as i64].ops);
        cg_out_s(g_cg_code, ".finish(&f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", K_TASK_CANCELLED, false);\n");
        i += 1;
    }
    cg_emit_task_result_stack_close(sp_id, "f->", g_cg_code, "        ");
    cg_out_s(g_cg_code, "        return;\n    }\n");
    i = 0;
    while i < clen {
        let ch = g_tc_comb_kids[(coff + i) as i64];
        let cf = cg_sanitize(cg_str(cg_cat_si("c", i)));
        cg_out_s(g_cg_code, "    if (f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".task.state == K_TASK_EMPTY) {\n        K_MEMZERO(&f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", sizeof(f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, "));\n        f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ".initial = f->initial."); cg_out_str(g_cg_code, cf); cg_out_s(g_cg_code, ";\n");
        cg_emit_comb_sync(ch, i, "        ");
        cg_out_s(g_cg_code, "        if ("); cg_out_str(g_cg_code, g_cg_taskcode[ch as i64].ops);
        cg_out_s(g_cg_code, ".finish) "); cg_out_str(g_cg_code, g_cg_taskcode[ch as i64].ops);
        cg_out_s(g_cg_code, ".finish(&f->cf"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ", K_TASK_CANCELLED, false);\n    } else {\n        if (!k_task_terminal(f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ".task.state)) {\n            k_task_embedded_cancel(&f->ch");
        cg_out_u64(g_cg_code, i); cg_out_s(g_cg_code, ");\n");
        cg_emit_comb_sync(ch, i, "            ");
        cg_out_s(g_cg_code, "            while (!k_task_embedded_drain(&f->ch"); cg_out_u64(g_cg_code, i);
        cg_out_s(g_cg_code, ")) {}\n        }\n");
        let acc = cg_cat_sc(cg_cat_si("f->cf", i), ".");
        cg_emit_task_result_stack_close(ch, cg_str(acc), g_cg_code, "        ");
        cg_out_s(g_cg_code, "    }\n");
        i += 1;
    }
    cg_out_s(g_cg_code, "    if (state != K_TASK_SUCCEEDED) {\n");
    cg_emit_task_result_stack_close(sp_id, "f->", g_cg_code, "        ");
    cg_out_s(g_cg_code, "    }\n}\n");

    let p0 = cg_local_name(g_tc_var_ids[sp.params_off as i64]);
    cg_out_s(g_cg_code, "static const k_task_ops "); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, " = { "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, " };\nstatic "); cg_out_str(g_cg_code, ret);
    cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, name);
    cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
    cg_out_s(g_cg_code, ") {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " f;\n    K_MEMZERO(&f, sizeof(f));\n    f.initial = "); cg_out_str(g_cg_code, p0);
    cg_out_s(g_cg_code, ";\n");
    if info.needssp { cg_out_s(g_cg_code, "    f.sp = k_sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    f.at = k_at;\n"); }
    cg_out_s(g_cg_code, "    if (!k_task_join_local(&f, &"); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, ")) k_abort(K_E_TAG, "); cg_out_str(g_cg_code, loc_args);
    cg_out_s(g_cg_code, ");\n");
    cg_emit_task_join_return(sp_id);
    cg_out_s(g_cg_code, "}\n\n");

    g_cg_spectexts.push(CgSpecText {
        sp: sp_id, er: false, begin: begin_pos, end: g_cg_code.len, names_off: noff, names_len: 1,
    });
    g_cg_curspec = NO_ID;
}

// Pass 1 of EmitTaskFlowJoin: emit all child tasks (scoped and awaited) BEFORE
// touching g_cg_tf_* so nested EmitTaskFlowJoin calls never clobber our state.
recursive fn cg_tf_collect_children(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            var si: u32 = 0;
            while si < ci.scope_tasks_len {
                cg_emit_task_join(g_tc_spec_ids[(ci.scope_tasks_off + si) as i64]);
                si += 1;
            }
            if cd.task_await == TAW_CHILD && ci.spec_id != NO_ID {
                cg_emit_task_join(ci.spec_id);
            }
            if ci.fv_body != NO_ID { cg_tf_collect_children(ci.fv_body); }
        }
        cg_tf_collect_children(n.a);
        var i: u32 = 0;
        while i < cd.args_len { cg_tf_collect_children(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return; }
        var i: u32 = 0;
        while i < n.b { cg_tf_collect_children(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_tf_collect_children(n.c);
        return;
    }
    if k == NK_INLINEBLOCK { cg_tf_collect_children(n.c); return; }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_tf_collect_children(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_tf_collect_children(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_IFEXPR { cg_tf_collect_children(n.a); cg_tf_collect_children(n.b); cg_tf_collect_children(n.c); return; }
    if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_tf_collect_children(n.a); cg_tf_collect_children(n.b); return;
    }
    if k == NK_SLICEEXPR { cg_tf_collect_children(n.a); cg_tf_collect_children(n.b); cg_tf_collect_children(n.c); return; }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INCDEC || k == NK_BREAK || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_DEFER {
        cg_tf_collect_children(n.a); return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        cg_tf_collect_children(fd.iter);
        cg_tf_collect_children(fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        cg_tf_collect_children(n.a);
        var i: u32 = 0;
        while i < n.c { cg_tf_collect_children(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_tf_collect_children(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_tf_collect_children(n.a); cg_tf_collect_children(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b { cg_tf_collect_children(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { cg_tf_collect_children(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        cg_tf_collect_children(sl.spread);
        return;
    }
}

// Pass 2 of EmitTaskFlowJoin: populate g_cg_tf_* tables in exact source walk order.
recursive fn cg_tf_collect_flow(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL { return; }
    if k == NK_FORLOOP {
        if (g_tc_nflags[nid as i64] & TCNF_FOR_TASK_RESUMABLE) != 0 {
            let idx = g_cg_tf_loops.len as i32;
            g_cg_tf_loops.push(CgTfLoopEntry { for_nid: nid, idx: idx });
        }
        let fd = g_ast_fors[n.b as i64];
        cg_tf_collect_flow(fd.iter);
        cg_tf_collect_flow(fd.body);
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if cd.task_await != TAW_NONE && bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            let direct = cg_direct_await_stage(cd.task_await, ci) != NO_ID;
            if !direct {
                let sidx = g_cg_tf_sites.len;
                g_cg_tf_sites.push(CgTfAwaitSite { call_nid: nid, resume: cg_cat_si("k_task_resume_", sidx) });
                let lc = cg_task_loan_count(ci.task_loans_off, ci.task_loans_len, ci.task_slots_off, ci.task_slots_len);
                if lc > g_cg_tf_loan_slots { g_cg_tf_loan_slots = lc; }
                if cd.task_await == TAW_CHILD { g_cg_tf_has_child = true; }
            }
            // Retain storage for locals the ownership analysis made task-owned.
            var vi: u32 = 0;
            while vi < ci.task_vals_len {
                let v = g_tc_task_vals[(ci.task_vals_off + vi) as i64];
                if cg_task_owns_stack(v) {
                    if cg_tf_find_storage(v) < 0 {
                        let sl0 = g_cg_tf_storage.len as i32;
                        g_cg_tf_storage.push(CgTfSlotMap { vid: v, slot: sl0 });
                        if g_tc_vars[v as i64].ru_mode != RU_NONE {
                            let sl1 = g_cg_tf_storage.len as i32;
                            g_cg_tf_freelists.push(CgTfSlotMap { vid: v, slot: sl1 });
                            g_cg_tf_storage.push(CgTfSlotMap { vid: v, slot: sl1 });
                        }
                    }
                } else if (g_tc_vars[v as i64].flags & VF_TASK_PINNED) != 0 {
                    if cg_tf_find_pinned(v) < 0 {
                        let psl = g_cg_tf_pinned.len as i32;
                        g_cg_tf_pinned.push(CgTfSlotMap { vid: v, slot: psl });
                    }
                }
                vi += 1;
            }
            var oi: u32 = 0;
            while oi < ci.task_ops_len {
                let op = g_tc_task_ops[(ci.task_ops_off + oi) as i64];
                var found = false;
                var ei: i64 = 0;
                while ei < g_cg_tf_ops.len {
                    if g_cg_tf_ops[ei].op_nid == op.nid { found = true; break; }
                    ei += 1;
                }
                if !found {
                    g_cg_tf_ops.push(CgTfOpEntry { op_nid: op.nid, type_id: op.type_id, name: CgStr {} });
                }
                oi += 1;
            }
        }
        cg_tf_collect_flow(n.a);
        var i: u32 = 0;
        while i < cd.args_len { cg_tf_collect_flow(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID { cg_tf_collect_flow(ci.fv_body); }
        }
        return;
    }
    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return; }
        var i: u32 = 0;
        while i < n.b { cg_tf_collect_flow(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        cg_tf_collect_flow(n.c);
        return;
    }
    if k == NK_INLINEBLOCK { cg_tf_collect_flow(n.c); return; }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { cg_tf_collect_flow(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_tf_collect_flow(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_IFEXPR { cg_tf_collect_flow(n.a); cg_tf_collect_flow(n.b); cg_tf_collect_flow(n.c); return; }
    if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_tf_collect_flow(n.a); cg_tf_collect_flow(n.b); return;
    }
    if k == NK_SLICEEXPR { cg_tf_collect_flow(n.a); cg_tf_collect_flow(n.b); cg_tf_collect_flow(n.c); return; }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INCDEC || k == NK_BREAK || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_DEFER {
        cg_tf_collect_flow(n.a); return;
    }
    if k == NK_MATCHEXPR {
        cg_tf_collect_flow(n.a);
        var i: u32 = 0;
        while i < n.c { cg_tf_collect_flow(g_ast_arms[(n.b + i) as i64].body); i += 1; }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_tf_collect_flow(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { cg_tf_collect_flow(n.a); cg_tf_collect_flow(n.b); }
        else {
            var i: u32 = 0;
            while i < n.b { cg_tf_collect_flow(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { cg_tf_collect_flow(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        cg_tf_collect_flow(sl.spread);
        return;
    }
}

// Direct awaits are serialized in a flow frame. All eligible sites share
// one spare slot after the storage for locals, outside the wait union.
fn cg_tf_needs_result_slot() -> bool {
    for site in g_cg_tf_sites {
        let id = site.call_nid;
        let call = g_ast_calls[g_ast_nodes[id as i64].b as i64];
        if call.task_await != TAW_CHILD { continue; }
        let child = g_tc_calls[g_tc_naux[id as i64] as i64].spec_id;
        if child != NO_ID && g_cg_taskcode[child as i64].reuse_result { return true; }
    }
    return false;
}

recursive fn cg_emit_task_flow_join(owner_id: u32, stage_id: u32) {
    let owner = g_tc_specs[owner_id as i64];
    let stage = g_tc_specs[stage_id as i64];
    let osf = g_ast_fns[owner.fn_id as i64];
    let ssf = g_ast_fns[stage.fn_id as i64];

    // Pass 1: emit all child tasks before populating g_cg_tf_*.
    cg_tf_collect_children(stage.body);

    // Pass 2: collect flow metadata for this task.
    g_cg_tf_sites.clear();
    g_cg_tf_loops.clear();
    g_cg_tf_storage.clear();
    g_cg_tf_freelists.clear();
    g_cg_tf_pinned.clear();
    g_cg_tf_ops.clear();
    g_cg_tf_prep_lits.clear();
    g_cg_tf_prep_vals.clear();
    g_cg_tf_loan_slots = 0;
    g_cg_tf_has_child = false;
    cg_tf_collect_flow(stage.body);

    let info = g_cg_sinfo[owner_id as i64];
    let sinfo_st = g_cg_sinfo[stage_id as i64];
    if sinfo_st.hasrf || sinfo_st.fv_len > 0 || g_cg_fromid[stage_id as i64] != 0 {
        cg_fail(ssf.fileidx, ssf.line, "an async poll cannot return through or capture a separate function call");
    }
    let initial = g_tc_type_ids[owner.argtypes_off as i64];
    if cg_is_large_fixed(initial) {
        cg_fail(osf.fileidx, osf.line, "task frame value exceeds native poll storage limit");
    }
    var ri: u32 = 0;
    while ri < owner.rets_len {
        let rt = g_tc_type_ids[(owner.rets_off + ri) as i64];
        if cg_is_fix(rt) && cg_is_large_fixed(rt) {
            cg_fail(osf.fileidx, osf.line, "task frame value exceeds native poll storage limit");
        }
        ri += 1;
    }

    let name = info.cname;
    let has_child = g_cg_tf_has_child;
    let spare = cg_tf_needs_result_slot();
    let has_storage = g_cg_tf_storage.len > 0 || spare;
    let reuse_result = owner.rets_len == 1 && owner.task_cleanup == NO_ID &&
                       !cg_initial_has_erased_task(initial) && cg_has_task_result_stacks(owner_id);
    let pending_in = ssf.deco_next != NO_ID && owner.task_cleanup != NO_ID;
    let frame = cg_unique(cg_cat_sc(name, "_frame"));
    let ops = cg_unique(cg_cat_sc(name, "_ops"));
    let poll_body = cg_unique(cg_cat_sc(name, "_body"));
    g_cg_taskcode[owner_id as i64] = CgTaskCode {
        frame:        frame, ops: ops, suspends: true, has_child: has_child,
        reuse_result: reuse_result,
        has_storage:  has_storage, pending_input_cleanup: pending_in, valid: true,
    };
    g_cg_tf_frame = frame;
    g_cg_tf_poll_body = poll_body;
    g_cg_tf_pending_input_cleanup = pending_in;

    cg_out_s(g_cg_code, "typedef struct {\n    ");
    cg_out_str(g_cg_code, cg_ct(initial, true));
    cg_out_s(g_cg_code, " initial;\n    int suspended;\n");
    if has_child { cg_out_s(g_cg_code, "    k_task_embedded child;\n"); }
    if pending_in { cg_out_s(g_cg_code, "    bool forwarded;\n"); }
    if g_cg_tf_loan_slots > 0 {
        cg_out_s(g_cg_code, "    k_task_loan loans[");
        cg_out_i64(g_cg_code, g_cg_tf_loan_slots);
        cg_out_s(g_cg_code, "];\n");
    }
    cg_emit_task_result_field_decls(owner_id, g_cg_code);
    if info.needssp { cg_out_s(g_cg_code, "    int64_t sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    const k_loc *at;\n"); }
    var pi: i64 = 0;
    while pi < g_cg_tf_pinned.len {
        let pv = g_cg_tf_pinned[pi].vid;
        cg_out_s(g_cg_code, "    ");
        cg_out_str(g_cg_code, cg_ct(g_tc_vars[pv as i64].type_id, true));
        cg_out_s(g_cg_code, " pinned");
        cg_out_i64(g_cg_code, pi);
        cg_out_s(g_cg_code, ";\n");
        pi += 1;
    }
    if has_storage {
        cg_out_s(g_cg_code, "    k_stack *stacks[");
        cg_out_i64(g_cg_code, g_cg_tf_storage.len + (if spare { 1 } else { 0 }));
        cg_out_s(g_cg_code, "];\n");
        var si: i64 = 0;
        while si < g_cg_tf_storage.len {
            let ov = g_cg_tf_storage[si].vid;
            let ovd = g_tc_vars[ov as i64];
            let ot = ovd.type_id;
            if cg_is_resz(ot) { cg_emit_core_types(); }
            let ct = if cg_is_resz(ot) { cg_rz_ct(ot) }
                     else if (ovd.flags & VF_TASK_PINNED) != 0 { cg_cat_sc(cg_ct(ot, true), " *") }
                     else { cg_str_add("uint8_t *") };
            cg_out_s(g_cg_code, "    ");
            cg_out_str(g_cg_code, ct);
            cg_out_s(g_cg_code, " local");
            cg_out_i64(g_cg_code, si);
            cg_out_s(g_cg_code, ";\n");
            si += 1;
        }
    }
    var li: i64 = 0;
    while li < g_cg_tf_loops.len {
        let for_nid = g_cg_tf_loops[li].for_nid;
        let fn_n = g_ast_nodes[for_nid as i64];
        let fd = g_ast_fors[fn_n.b as i64];
        let ik = g_tc_naux[for_nid as i64] as u8;
        let it_ty = tc_get_node_ty(fd.iter);
        if ik == IK_ARRAY || ik == IK_SLICE {
            cg_out_s(g_cg_code, "    struct { int64_t counter");
            let is_sl = g_ast_nodes[fd.iter as i64].kind == NK_SLICEEXPR;
            let sl_obj = if is_sl { g_ast_nodes[fd.iter as i64].a } else { NO_ID };
            let sampled_ref = is_sl && sl_obj != NO_ID && g_ast_types[tc_get_node_ty(sl_obj) as i64].kind == TY_REF;
            let is_seq = (g_tc_nflags[for_nid as i64] & TCNF_FOR_TASK_SEQ) != 0;
            if is_sl && !sampled_ref {
                cg_out_s(g_cg_code, if is_seq { ", count" } else { ", first, count" });
            }
            if is_seq { cg_out_s(g_cg_code, ", offset"); }
            if sampled_ref {
                cg_out_s(g_cg_code, "; ");
                cg_out_str(g_cg_code, cg_ct(it_ty, true));
                cg_out_s(g_cg_code, " view");
            }
            if is_seq && (ik == IK_SLICE || g_ast_types[it_ty as i64].kind == TY_REF) {
                if g_ast_nodes[fd.iter as i64].kind == NK_IDENT {
                    let iv = g_tc_nsym[fd.iter as i64];
                    if iv != NO_ID && (g_tc_vars[iv as i64].flags & VF_ISVAR) != 0 {
                        cg_out_s(g_cg_code, "; uintptr_t base");
                    }
                }
            }
            cg_out_s(g_cg_code, "; } loop");
            cg_out_i64(g_cg_code, li);
            cg_out_s(g_cg_code, ";\n");
        } else {
            cg_out_s(g_cg_code, "    struct { ");
            cg_out_str(g_cg_code, cg_ct(it_ty, true));
            cg_out_s(g_cg_code, " counter, end;");
            if g_tc_for_idx[fn_n.b as i64] != NO_ID { cg_out_s(g_cg_code, " int64_t index;"); }
            cg_out_s(g_cg_code, " } loop");
            cg_out_i64(g_cg_code, li);
            cg_out_s(g_cg_code, ";\n");
        }
        li += 1;
    }
    if g_cg_tf_sites.len > 0 { cg_out_s(g_cg_code, "    union {\n"); }
    var si: i64 = 0;
    while si < g_cg_tf_sites.len {
        let cnid = g_cg_tf_sites[si].call_nid;
        let cn = g_ast_nodes[cnid as i64];
        let cd = g_ast_calls[cn.b as i64];
        let ci = g_tc_calls[g_tc_naux[cnid as i64] as i64];
        cg_out_s(g_cg_code, "        struct {\n");
        var bytes: i64 = 0;
        var saved = false;
        var j: u32 = 0;
        while j < ci.task_vals_len {
            let v = g_tc_task_vals[(ci.task_vals_off + j) as i64];
            let vfl = g_tc_vars[v as i64].flags;
            if (vfl & (VF_TASK_STORAGE | VF_TASK_PINNED)) != 0 { j += 1; continue; }
            let vt = g_tc_vars[v as i64].type_id;
            saved = true;
            bytes += (if cg_pref_var(v) { 2 } else { 1 }) * cg_fixed_size(vt);
            if bytes > CG_NATIVE_VALUE_LIMIT {
                cg_fail(cn.fileidx, cn.line, "task frame values exceed native poll storage limit");
            }
            cg_out_s(g_cg_code, "            ");
            cg_out_str(g_cg_code, cg_var_ct(v));
            cg_out_s(g_cg_code, " v");
            cg_out_u64(g_cg_code, j);
            cg_out_s(g_cg_code, ";\n");
            j += 1;
        }
        j = 0;
        while j < ci.task_ops_len {
            let ot = g_tc_task_ops[(ci.task_ops_off + j) as i64].type_id;
            bytes += cg_fixed_size(ot);
            if bytes > CG_NATIVE_VALUE_LIMIT {
                cg_fail(cn.fileidx, cn.line, "task frame values exceed native poll storage limit");
            }
            cg_out_s(g_cg_code, "            ");
            cg_out_str(g_cg_code, cg_ct(ot, true));
            cg_out_s(g_cg_code, " operand");
            cg_out_u64(g_cg_code, j);
            cg_out_s(g_cg_code, ";\n");
            j += 1;
        }
        if cd.task_await == TAW_CHILD {
            cg_out_s(g_cg_code, "            ");
            cg_out_str(g_cg_code, g_cg_taskcode[ci.spec_id as i64].frame);
            cg_out_s(g_cg_code, " child;\n");
        } else if ci.rettypes_len > 0 {
            let rt0 = g_tc_type_ids[ci.rettypes_off as i64];
            if cg_fixed_size(rt0) > CG_NATIVE_VALUE_LIMIT - bytes {
                cg_fail(cn.fileidx, cn.line, "task frame values exceed native poll storage limit");
            }
            cg_out_s(g_cg_code, "            ");
            cg_out_str(g_cg_code, cg_ct(rt0, true));
            cg_out_s(g_cg_code, " value;\n");
        } else if !saved && ci.task_ops_len == 0 {
            cg_out_s(g_cg_code, "            uint8_t unused;\n");
        }
        cg_out_s(g_cg_code, "        } s");
        cg_out_i64(g_cg_code, si);
        cg_out_s(g_cg_code, ";\n");
        si += 1;
    }
    if g_cg_tf_sites.len > 0 { cg_out_s(g_cg_code, "    } wait;\n"); }
    cg_out_s(g_cg_code, "} ");
    cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, ";\n");

    let n_storage = g_cg_tf_storage.len;
    g_cg_tf_active = true;
    g_cg_task_flow_active = true;
    cg_emit_spec(stage_id, false);
    g_cg_tf_active = false;
    g_cg_task_flow_active = false;

    cg_reset_fn_all();
    g_cg_curspec = owner_id;
    let params = cg_sig_params(owner_id, true, false);
    let poll = cg_unique(cg_cat_sc(name, "_poll"));
    let cancel = if has_child { cg_unique(cg_cat_sc(name, "_cancel")) } else { cg_str_add("NULL") };
    let drain = if has_child { cg_unique(cg_cat_sc(name, "_drain")) } else { cg_str_add("k_task_drain_local") };
    let arm = if has_child { cg_unique(cg_cat_sc(name, "_arm")) } else { cg_str_add("NULL") };
    let finish = cg_unique(cg_cat_sc(name, "_finish"));
    let loc_args = cg_loc_args(osf.fileidx, osf.line);
    let p0 = cg_local_name(g_tc_var_ids[owner.params_off as i64]);
    let noff = g_cg_spectext_names.len as u32;
    g_cg_spectext_names.push(name);
    let begin_pos = g_cg_code.len;

    cg_out_s(g_cg_code, "static k_task_poll "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, "(void *context) {\n    return "); cg_out_str(g_cg_code, poll_body);
    cg_out_s(g_cg_code, "(context, false);\n}\n");
    if has_child {
        cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, cancel);
        cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
        cg_out_s(g_cg_code, " *f = context;\n    k_task_embedded_cancel(&f->child);\n}\nstatic bool ");
        cg_out_str(g_cg_code, drain);
        cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
        cg_out_s(g_cg_code, " *f = context;\n    switch (f->suspended) {\n");
        si = 0;
        while si < g_cg_tf_sites.len {
            let cnid = g_cg_tf_sites[si].call_nid;
            let cd = g_ast_calls[g_ast_nodes[cnid as i64].b as i64];
            if cd.task_await == TAW_CHILD {
                let ci = g_tc_calls[g_tc_naux[cnid as i64] as i64];
                cg_out_s(g_cg_code, "    case "); cg_out_i64(g_cg_code, si + 1); cg_out_s(g_cg_code, ":\n");
                if g_cg_sinfo[ci.spec_id as i64].needssp {
                    cg_out_s(g_cg_code, "        f->wait.s"); cg_out_i64(g_cg_code, si);
                    cg_out_s(g_cg_code, ".child.sp = f->sp;\n");
                }
                cg_out_s(g_cg_code, "        return k_task_embedded_drain(&f->child);\n");
            }
            si += 1;
        }
        cg_out_s(g_cg_code, "    default: return true;\n    }\n}\nstatic bool ");
        cg_out_str(g_cg_code, arm);
        cg_out_s(g_cg_code, "(void *context, const k_task_waker *waker) {\n    "); cg_out_str(g_cg_code, frame);
        cg_out_s(g_cg_code, " *f = context;\n    return k_task_embedded_arm(&f->child, waker);\n}\n");
    }
    cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, "(void *context, k_task_state state, bool started) {\n    ");
    cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, " *f = context;\n");
    if spare {
        // The spare belongs to the parent on both success and failure.
        cg_out_s(g_cg_code, "    k_task_stack_close(&f->stacks[");
        cg_out_i64(g_cg_code, n_storage);
        cg_out_s(g_cg_code, "]);\n");
    }
    if pending_in {
        cg_out_s(g_cg_code, "    if (state != K_TASK_SUCCEEDED && started && f->suspended) (void)");
        cg_out_str(g_cg_code, poll_body); cg_out_s(g_cg_code, "(f, true);\n");
    } else {
        cg_out_s(g_cg_code, "    if (state == K_TASK_SUCCEEDED) return;\n");
    }
    let has_erased_in = cg_initial_has_erased_task(initial);
    if owner.task_cleanup != NO_ID {
        let cl = owner.task_cleanup;
        let cl_sp = g_tc_specs[cl as i64];
        let ci = g_cg_sinfo[cl as i64];
        if ci.hasrf || ci.fv_len > 0 {
            cg_fail(ssf.fileidx, ssf.line, "invalid async input cleanup");
        }
        cg_out_s(g_cg_code, "    if (");
        cg_out_s(g_cg_code, if pending_in { "!f->forwarded" } else { "!started" });
        cg_out_s(g_cg_code, ") {\n        ");
        cg_out_str(g_cg_code, ci.cname);
        cg_out_c(g_cg_code, '(');
        if cg_ptr_abi(g_tc_type_ids[cl_sp.argtypes_off as i64]) { cg_out_c(g_cg_code, '&'); }
        cg_out_s(g_cg_code, "f->initial");
        if ci.needssp { cg_out_s(g_cg_code, ", f->sp"); }
        if ci.located { cg_out_s(g_cg_code, ", f->at"); }
        cg_out_s(g_cg_code, ");\n");
        if has_erased_in {
            cg_emit_cancel_erased_initial(initial, cl,
                                          if info.needssp { "f->sp" } else { "0" },
                                          if info.located { "f->at" } else { "NULL" },
                                          g_cg_code, "        ");
        }
        if !pending_in { cg_out_s(g_cg_code, "        return;\n"); }
        cg_out_s(g_cg_code, "    }\n");
        cg_note_stack_call(cl, osf.fileidx, osf.line);
    } else if has_erased_in {
        cg_out_s(g_cg_code, "    if (!started) {\n");
        cg_emit_cancel_erased_initial(initial, NO_ID,
                                      if info.needssp { "f->sp" } else { "0" },
                                      if info.located { "f->at" } else { "NULL" },
                                      g_cg_code, "        ");
        cg_out_s(g_cg_code, "        return;\n    }\n");
    }
    if pending_in {
        cg_out_s(g_cg_code, "    if (state == K_TASK_SUCCEEDED) return;\n");
    } else {
        cg_out_s(g_cg_code, "    if (started && f->suspended) (void)");
        cg_out_str(g_cg_code, poll_body); cg_out_s(g_cg_code, "(f, true);\n");
    }
    if n_storage > 0 {
        cg_out_s(g_cg_code, "    for (size_t i = 0; i < ");
        cg_out_i64(g_cg_code, n_storage);
        cg_out_s(g_cg_code, "; ++i) k_task_stack_close(&f->stacks[i]);\n");
    }
    cg_emit_task_result_stack_close(owner_id, "f->", g_cg_code, "    ");
    cg_out_s(g_cg_code, "}\nstatic const k_task_ops "); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, " = { "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, cancel);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, drain);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, ", "); cg_out_str(g_cg_code, arm);
    cg_out_s(g_cg_code, " };\nstatic "); cg_out_str(g_cg_code, cg_sig_ret(owner_id));
    cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, name);
    cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
    cg_out_s(g_cg_code, ") {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " f;\n    f.initial = ");
    if cg_ptr_abi(initial) { cg_out_c(g_cg_code, '*'); }
    cg_out_str(g_cg_code, p0);
    cg_out_s(g_cg_code, ";\n    f.suspended = 0;\n");
    if has_child { cg_out_s(g_cg_code, "    f.child = (k_task_embedded){0};\n"); }
    if pending_in { cg_out_s(g_cg_code, "    f.forwarded = false;\n"); }
    if has_storage { cg_out_s(g_cg_code, "    K_MEMZERO(f.stacks, sizeof(f.stacks));\n"); }
    cg_emit_task_result_stack_init(owner_id, "f.", g_cg_code, "    ");
    if info.needssp { cg_out_s(g_cg_code, "    f.sp = k_sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    f.at = k_at;\n"); }
    cg_out_s(g_cg_code, "    if (!k_task_join_local(&f, &"); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, ")) k_abort(K_E_TAG, "); cg_out_str(g_cg_code, loc_args);
    cg_out_s(g_cg_code, ");\n");
    cg_emit_task_join_return(owner_id);
    cg_out_s(g_cg_code, "}\n\n");

    cg_note_stack_call(stage_id, osf.fileidx, osf.line);
    g_cg_spectexts.push(CgSpecText {
        sp: owner_id, er: false, begin: begin_pos, end: g_cg_code.len, names_off: noff, names_len: 1,
    });
    g_cg_curspec = NO_ID;
}

fn cg_emit_simple_poll_call(owner_id: u32, stage_id: u32, has_outputs: bool, indent: const u8[:],
                            result_stacks: bool) {
    let sp = g_tc_specs[owner_id as i64];
    let osf = g_ast_fns[sp.fn_id as i64];
    let stage = g_tc_specs[stage_id as i64];
    let ssf = g_ast_fns[stage.fn_id as i64];
    let stinfo = g_cg_sinfo[stage_id as i64];
    if stinfo.hasrf || stinfo.fv_len > 0 {
        cg_fail(ssf.fileidx, ssf.line, "a task poll cannot return to or capture a different activation");
    }
    if result_stacks {
        var ri: u32 = 0;
        while ri < stage.rets_len {
            let rt = g_tc_type_ids[(stage.rets_off + ri) as i64];
            if !cg_is_bytes_t(rt) { ri += 1; continue; }
            let stk = cg_cat_ss("f->", cg_task_result_stk_field(ri));
            let res = cg_cat_ss("f->", cg_task_result_field(ri));
            cg_out_s(g_cg_code, indent);
            cg_out_s(g_cg_code, "if (!"); cg_out_str(g_cg_code, stk); cg_out_s(g_cg_code, ") ");
            cg_out_s(g_cg_code, "k_task_stack_open(&"); cg_out_str(g_cg_code, stk); cg_out_s(g_cg_code, ");\n");
            if cg_is_resz(rt) {
                if cg_is_frame_obj(rt) {
                    cg_out_s(g_cg_code, indent); cg_out_str(g_cg_code, res);
                    cg_out_s(g_cg_code, " = ("); cg_out_str(g_cg_code, cg_ct(rt, true));
                    cg_out_s(g_cg_code, "){0};\n"); cg_out_s(g_cg_code, indent);
                    cg_out_str(g_cg_code, cg_fo_tail_hdr(rt, res));
                    cg_out_s(g_cg_code, ".base = "); cg_out_str(g_cg_code, stk); cg_out_s(g_cg_code, "->top;\n");
                } else {
                    cg_out_s(g_cg_code, indent); cg_out_str(g_cg_code, res);
                    cg_out_s(g_cg_code, " = (k_rhdr){ "); cg_out_str(g_cg_code, stk);
                    cg_out_s(g_cg_code, "->top, 0 };\n");
                }
            } else {
                cg_out_s(g_cg_code, indent); cg_out_str(g_cg_code, res);
                cg_out_s(g_cg_code, " = "); cg_out_str(g_cg_code, stk); cg_out_s(g_cg_code, "->top;\n");
            }
            ri += 1;
        }
    }
    cg_out_s(g_cg_code, indent);
    if has_outputs && stinfo.cret >= 0 {
        cg_out_s(g_cg_code, "f->");
        cg_out_str(g_cg_code, cg_task_result_field(stinfo.cret as u32));
        cg_out_s(g_cg_code, " = ");
    }
    cg_out_str(g_cg_code, stinfo.cname);
    cg_out_c(g_cg_code, '(');
    if cg_ptr_abi(g_tc_type_ids[stage.argtypes_off as i64]) { cg_out_c(g_cg_code, '&'); }
    cg_out_s(g_cg_code, "f->initial");
    if has_outputs {
        var i: u32 = 0;
        while i < stage.rets_len {
            let rt = g_tc_type_ids[(stage.rets_off + i) as i64];
            if result_stacks && cg_is_resz(rt) {
                cg_out_s(g_cg_code, ", f->"); cg_out_str(g_cg_code, cg_task_result_stk_field(i));
                cg_out_s(g_cg_code, ", &f->"); cg_out_str(g_cg_code, cg_task_result_field(i));
                if !cg_is_frame_obj(rt) { cg_out_s(g_cg_code, ".len"); }
            } else if result_stacks && cg_is_bytes_t(rt) {
                cg_out_s(g_cg_code, ", f->"); cg_out_str(g_cg_code, cg_task_result_stk_field(i));
            } else if (i as i32) != stinfo.cret {
                cg_out_s(g_cg_code, ", &f->"); cg_out_str(g_cg_code, cg_task_result_field(i));
            }
            i += 1;
        }
    }
    if stinfo.needssp { cg_out_s(g_cg_code, ", f->sp"); }
    if stinfo.located { cg_out_s(g_cg_code, ", f->at"); }
    cg_out_s(g_cg_code, ");\n");
    cg_note_stack_call(stage_id, osf.fileidx, osf.line);
}

fn cg_task_join_stage(sp_id: u32) -> u32 {
    let body = g_tc_specs[sp_id as i64].body;
    if body == NO_ID { return NO_ID; }
    let tail = g_ast_nodes[body as i64].c;
    if tail == NO_ID || g_ast_nodes[tail as i64].kind != NK_CALL { return NO_ID; }
    return if bce_has_cinfo(tail) { g_tc_calls[g_tc_naux[tail as i64] as i64].spec_id }
           else { g_tc_nsym[tail as i64] };
}

fn cg_task_direct_stage(sp_id: u32, ci: TcCallInfo) -> u32 {
    if sp_id == NO_ID || (ci.flags & CF_DECO_AWAIT) != 0 || ci.task_loans_len > 0 || ci.task_slots_len > 0 {
        return NO_ID;
    }
    let join = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
    if (join.flags2 & FNF2_TASK_JOIN) == 0 ||
       (join.flags2 & (FNF2_TASK_ERASED | FNF2_TASK_FOREIGN)) != 0 || join.task_comb != 0 { return NO_ID; }
    let stage_id = cg_task_join_stage(sp_id);
    if stage_id == NO_ID { return NO_ID; }
    let stage = g_tc_specs[stage_id as i64];
    let stage_fn = g_ast_fns[stage.fn_id as i64];
    if (stage_fn.flags2 & FNF2_TASK_STAGE) == 0 || stage_fn.task_final_of != g_tc_specs[sp_id as i64].fn_id ||
       (stage_fn.flags2 & FNF2_TASK_FLOW) != 0 ||
       (stage.flags & (SPF_INCYCLE | SPF_NEVER_RETURNS)) != 0 { return NO_ID; }
    return stage_id;
}

recursive fn cg_emit_task_join(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags2 & FNF2_TASK_ERASED) != 0 { cg_emit_erased_task_join(sp_id); return; }
    if (sf.flags2 & FNF2_TASK_FOREIGN) != 0 { cg_emit_foreign_task_join(sp_id); return; }
    if sf.task_comb != 0 { cg_emit_combinator_task_join(sp_id); return; }
    if g_cg_taskcode[sp_id as i64].valid {
        if g_cg_taskcode[sp_id as i64].frame.len == 0 {
            cg_fail(sf.fileidx, sf.line, "await requires a finite child task frame");
        }
        return;
    }
    g_cg_taskcode[sp_id as i64].valid = true;
    g_cg_usestasks = true;

    let resume_sp = cg_task_join_stage(sp_id);
    if resume_sp != NO_ID && (g_ast_fns[g_tc_specs[resume_sp as i64].fn_id as i64].flags2 & FNF2_TASK_FLOW) != 0 {
        cg_emit_task_flow_join(sp_id, resume_sp);
        return;
    }

    let initial = g_tc_type_ids[sp.argtypes_off as i64];
    let has_erased_in = cg_initial_has_erased_task(initial);
    let has_cleanup = sp.task_cleanup != NO_ID || cg_has_task_result_stacks(sp_id) || has_erased_in;
    if cg_is_large_fixed(initial) {
        cg_fail(sf.fileidx, sf.line, "task frame value exceeds native poll storage limit");
    }
    var ri: u32 = 0;
    while ri < sp.rets_len {
        let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
        if cg_is_fix(rt) && cg_is_large_fixed(rt) {
            cg_fail(sf.fileidx, sf.line, "task frame value exceeds native poll storage limit");
        }
        ri += 1;
    }

    cg_reset_fn_all();
    g_cg_curspec = sp_id;
    let params = cg_sig_params(sp_id, true, false);
    let info = g_cg_sinfo[sp_id as i64];
    let name = info.cname;
    let frame = cg_unique(cg_cat_sc(name, "_frame"));
    let poll = cg_unique(cg_cat_sc(name, "_poll"));
    let ops = cg_unique(cg_cat_sc(name, "_ops"));
    g_cg_taskcode[sp_id as i64].frame = frame;
    g_cg_taskcode[sp_id as i64].ops = ops;
    g_cg_taskcode[sp_id as i64].reuse_result = sp.rets_len == 1 && sp.task_cleanup == NO_ID &&
                                              !has_erased_in && cg_has_task_result_stacks(sp_id);
    let ret = cg_sig_ret(sp_id);
    let loc_args = cg_loc_args(sf.fileidx, sf.line);
    let p0 = cg_local_name(g_tc_var_ids[sp.params_off as i64]);
    let noff = g_cg_spectext_names.len as u32;
    g_cg_spectext_names.push(name);
    let begin_pos = g_cg_code.len;

    cg_out_s(g_cg_code, "typedef struct {\n    "); cg_out_str(g_cg_code, cg_ct(initial, true));
    cg_out_s(g_cg_code, " initial;\n");
    cg_emit_task_result_field_decls(sp_id, g_cg_code);
    if info.needssp { cg_out_s(g_cg_code, "    int64_t sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    const k_loc *at;\n"); }
    cg_out_s(g_cg_code, "} "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, ";\nstatic k_task_poll "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, "(void *context) {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, " *)context;\n");
    cg_emit_simple_poll_call(sp_id, resume_sp, true, "    ", true);
    let may_ret = (g_tc_specs[resume_sp as i64].flags & SPF_NEVER_RETURNS) == 0;
    let direct_spec = g_tc_specs[resume_sp as i64];
    let direct_info = g_cg_sinfo[resume_sp as i64];
    if may_ret && !g_cg_opts.noelide && g_cg_taskcode[sp_id as i64].reuse_result &&
       direct_spec.rets_len == 1 && (direct_spec.flags & SPF_INCYCLE) == 0 &&
       !direct_info.hasrf && direct_info.fv_len == 0 && !direct_info.located {
        let rt = g_tc_type_ids[sp.rets_off as i64];
        if rt == g_tc_type_ids[direct_spec.rets_off as i64] && cg_is_resz(rt) && !cg_is_frame_obj(rt) {
            g_cg_taskcode[sp_id as i64].direct_stage = resume_sp;
        }
    }
    cg_out_s(g_cg_code, if may_ret { "    return K_TASK_POLL_READY;\n}\n" } else { "    return K_TASK_POLL_ERROR;\n}\n" });

    let finish = if has_cleanup { cg_unique(cg_cat_sc(name, "_finish")) } else { cg_str_add("NULL") };
    if has_cleanup {
        cg_out_s(g_cg_code, "static void "); cg_out_str(g_cg_code, finish);
        cg_out_s(g_cg_code, "(void *context, k_task_state state, bool started) {\n    ");
        cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, " *f = ("); cg_out_str(g_cg_code, frame);
        cg_out_s(g_cg_code, " *)context;\n    if (state == K_TASK_SUCCEEDED) return;\n");
        if sp.task_cleanup != NO_ID || has_erased_in {
            cg_out_s(g_cg_code, "    if (!started) {\n");
            if sp.task_cleanup != NO_ID {
                cg_emit_simple_poll_call(sp_id, sp.task_cleanup, false, "        ", false);
            }
            cg_emit_cancel_erased_initial(initial, sp.task_cleanup,
                                          if info.needssp { "f->sp" } else { "0" },
                                          if info.located { "f->at" } else { "NULL" },
                                          g_cg_code, "        ");
            cg_out_s(g_cg_code, "        return;\n    }\n");
        }
        cg_emit_task_result_stack_close(sp_id, "f->", g_cg_code, "    ");
        cg_out_s(g_cg_code, "}\n");
    }
    cg_out_s(g_cg_code, "static const k_task_ops "); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, " = { "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, ", NULL, k_task_drain_local, "); cg_out_str(g_cg_code, finish);
    cg_out_s(g_cg_code, ", NULL };\nstatic "); cg_out_str(g_cg_code, ret);
    cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, name);
    cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
    cg_out_s(g_cg_code, ") {\n    "); cg_out_str(g_cg_code, frame);
    cg_out_s(g_cg_code, " f;\n    f.initial = ");
    if cg_ptr_abi(initial) { cg_out_c(g_cg_code, '*'); }
    cg_out_str(g_cg_code, p0); cg_out_s(g_cg_code, ";\n");
    cg_emit_task_result_stack_init(sp_id, "f.", g_cg_code, "    ");
    if info.needssp { cg_out_s(g_cg_code, "    f.sp = k_sp;\n"); }
    if info.located { cg_out_s(g_cg_code, "    f.at = k_at;\n"); }
    cg_out_s(g_cg_code, "    if (!k_task_join_local(&f, &"); cg_out_str(g_cg_code, ops);
    cg_out_s(g_cg_code, ")) k_abort(K_E_TAG, "); cg_out_str(g_cg_code, loc_args);
    cg_out_s(g_cg_code, ");\n");
    cg_emit_task_join_return(sp_id);
    cg_out_s(g_cg_code, "}\n\n");

    g_cg_spectexts.push(CgSpecText {
        sp: sp_id, er: false, begin: begin_pos, end: g_cg_code.len, names_off: noff, names_len: 1,
    });
    g_cg_curspec = NO_ID;
}

fn cg_emit_native_task_box(tb: CgTaskBox) {
    let child = g_tc_specs[tb.child_sp as i64];
    let erased = g_tc_specs[tb.erased_sp as i64];
    let input = cg_ct(g_tc_type_ids[child.argtypes_off as i64], true);
    let output = cg_ct(g_tc_type_ids[erased.argtypes_off as i64], true);
    let frame = g_cg_taskcode[tb.erased_sp as i64].frame;
    let token = cg_sanitize("token");
    let result = cg_task_result_field(0);
    let poll = cg_unique(cg_cat_sc(tb.cname, "_poll"));
    let embedded = cg_unique(cg_cat_sc(tb.cname, "_embedded"));
    let separate = cg_unique(cg_cat_sc(tb.cname, "_separate"));

    cg_out_s(g_cg_code, "static k_task_poll "); cg_out_str(g_cg_code, poll);
    cg_out_s(g_cg_code, "(void *box, void *dst, int64_t sp, const void *at) {\n    (void)sp; (void)at;\n");
    cg_out_s(g_cg_code, "    const k_foreign_task *op = ((k_erased_foreign_task *)box)->op;\n    ");
    cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, " *f = (");
    cg_out_str(g_cg_code, frame); cg_out_s(g_cg_code, " *)dst;\n    return op->result_size == sizeof(f->");
    cg_out_str(g_cg_code, result); cg_out_s(g_cg_code, ") ? op->poll(op->frame, &f->");
    cg_out_str(g_cg_code, result); cg_out_s(g_cg_code, ") : K_TASK_POLL_ERROR;\n}\n");
    for owned in 2 {
        cg_out_s(g_cg_code, "static const k_erased_task_vtable ");
        cg_out_str(g_cg_code, if owned == 0 { embedded } else { separate });
        cg_out_s(g_cg_code, " = { "); cg_out_str(g_cg_code, poll);
        cg_out_s(g_cg_code, ", k_erased_foreign_cancel, k_erased_foreign_drain, ");
        cg_out_s(g_cg_code, if owned == 0 { "k_erased_foreign_finish" } else { "k_erased_foreign_free" });
        cg_out_s(g_cg_code, ", k_erased_foreign_arm };\n");
    }
    cg_out_s(g_cg_code, "static "); cg_out_str(g_cg_code, output); cg_out_c(g_cg_code, ' ');
    cg_out_str(g_cg_code, tb.cname); cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, input);
    cg_out_s(g_cg_code, " init) {\n    "); cg_out_str(g_cg_code, output);
    cg_out_s(g_cg_code, " out = {0};\n    const k_foreign_task *op = k_foreign_task_get(init.");
    cg_out_str(g_cg_code, token); cg_out_s(g_cg_code, ");\n    if (!op) return out;\n");
    cg_out_s(g_cg_code, "    k_erased_foreign_task *box = (k_erased_foreign_task *)k_foreign_task_erasure_storage(op);\n");
    cg_out_s(g_cg_code, "    const k_erased_task_vtable *vt = &"); cg_out_str(g_cg_code, embedded);
    cg_out_s(g_cg_code, ";\n    if (!box) {\n        box = (k_erased_foreign_task *)malloc(sizeof(*box));\n");
    cg_out_s(g_cg_code, "        if (!box) k_panic(\"out of memory allocating task\");\n        vt = &");
    cg_out_str(g_cg_code, separate);
    cg_out_s(g_cg_code, ";\n    }\n    box->hdr.vt = vt;\n    box->op = op;\n    out.");
    cg_out_str(g_cg_code, token); cg_out_s(g_cg_code, " = (uint64_t)(uintptr_t)box;\n    return out;\n}\n\n");
}

fn cg_emit_task_boxes() {
    var bi: i64 = 0;
    while bi < g_cg_task_boxes.len {
        let tb = g_cg_task_boxes[bi];
        let child_sp = tb.child_sp;
        let erased_sp = tb.erased_sp;
        let bname = tb.cname;
        cg_emit_task_join(child_sp);
        cg_emit_task_join(erased_sp);
        g_cg_usestasks = true;
        let csf = g_ast_fns[g_tc_specs[child_sp as i64].fn_id as i64];
        let eslot = cg_stk_slot(erased_sp);
        let cid = g_cg_stk_calls.len as u32;
        g_cg_stk_calls.push(CgStackCall {
            callee: child_sp, offset: 0, fileidx: csf.fileidx, line: csf.line, next: g_cg_stk_call_head[eslot],
        });
        g_cg_stk_call_head[eslot] = cid;

        let spec = g_tc_specs[erased_sp as i64];
        if (csf.flags2 & FNF2_TASK_FOREIGN) != 0 && spec.rets_len == 1 &&
           !cg_is_bytes_t(g_tc_type_ids[spec.rets_off as i64]) {
            cg_emit_native_task_box(tb);
            bi += 1;
            continue;
        }

        let cg_child = g_cg_taskcode[child_sp as i64];
        let cg_erased = g_cg_taskcode[erased_sp as i64];
        let ci = g_cg_sinfo[child_sp as i64];
        let esp = g_tc_specs[erased_sp as i64];
        let csp = g_tc_specs[child_sp as i64];
        let btype = cg_unique(cg_cat_sc(bname, "_t"));
        let bpoll = cg_unique(cg_cat_sc(bname, "_poll"));
        let bcancel = cg_unique(cg_cat_sc(bname, "_cancel"));
        let bdrain = cg_unique(cg_cat_sc(bname, "_drain"));
        let bfinish = cg_unique(cg_cat_sc(bname, "_finish"));
        let barm = cg_unique(cg_cat_sc(bname, "_arm"));
        let bvt = cg_unique(cg_cat_sc(bname, "_vt"));
        let rct = cg_ct(g_tc_type_ids[esp.argtypes_off as i64], true);
        let ict = cg_ct(g_tc_type_ids[csp.argtypes_off as i64], true);
        let tok = cg_sanitize("token");

        cg_out_s(g_cg_code, "typedef struct {\n    k_erased_task_hdr hdr;\n    ");
        cg_out_str(g_cg_code, cg_child.frame); cg_out_s(g_cg_code, " inner;\n} ");
        cg_out_str(g_cg_code, btype); cg_out_s(g_cg_code, ";\nstatic k_task_poll ");
        cg_out_str(g_cg_code, bpoll);
        cg_out_s(g_cg_code, "(void *box, void *dst_raw, int64_t sp, const void *at) {\n    ");
        cg_out_str(g_cg_code, btype); cg_out_s(g_cg_code, " *b = ("); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *)box;\n    (void)dst_raw; (void)sp; (void)at;\n");
        if ci.needssp { cg_out_s(g_cg_code, "    b->inner.sp = sp;\n"); }
        if ci.located { cg_out_s(g_cg_code, "    b->inner.at = (const k_loc *)at;\n"); }
        cg_out_s(g_cg_code, "    k_task_poll st = "); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".poll(&b->inner);\n    if (st == K_TASK_POLL_READY) {\n");
        if esp.rets_len > 0 {
            cg_out_s(g_cg_code, "        "); cg_out_str(g_cg_code, cg_erased.frame);
            cg_out_s(g_cg_code, " *dst = ("); cg_out_str(g_cg_code, cg_erased.frame);
            cg_out_s(g_cg_code, " *)dst_raw;\n");
            var ri: u32 = 0;
            while ri < esp.rets_len {
                let rt = g_tc_type_ids[(esp.rets_off + ri) as i64];
                let rf = cg_task_result_field(ri);
                if cg_is_bytes_t(rt) {
                    let sf_name = cg_task_result_stk_field(ri);
                    cg_out_s(g_cg_code, "        dst->"); cg_out_str(g_cg_code, sf_name);
                    cg_out_s(g_cg_code, " = b->inner."); cg_out_str(g_cg_code, sf_name);
                    cg_out_s(g_cg_code, ";\n        dst->"); cg_out_str(g_cg_code, rf);
                    cg_out_s(g_cg_code, " = b->inner."); cg_out_str(g_cg_code, rf);
                    cg_out_s(g_cg_code, ";\n        b->inner."); cg_out_str(g_cg_code, sf_name);
                    cg_out_s(g_cg_code, " = NULL;\n");
                } else {
                    cg_out_s(g_cg_code, "        dst->"); cg_out_str(g_cg_code, rf);
                    cg_out_s(g_cg_code, " = b->inner."); cg_out_str(g_cg_code, rf);
                    cg_out_s(g_cg_code, ";\n");
                }
                ri += 1;
            }
        }
        cg_out_s(g_cg_code, "    }\n    return st;\n}\nstatic void ");
        cg_out_str(g_cg_code, bcancel); cg_out_s(g_cg_code, "(void *box) {\n    ");
        cg_out_str(g_cg_code, btype); cg_out_s(g_cg_code, " *b = ("); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *)box;\n    if ("); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".request_cancel) "); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".request_cancel(&b->inner);\n}\nstatic bool ");
        cg_out_str(g_cg_code, bdrain);
        cg_out_s(g_cg_code, "(void *box, int64_t sp, const void *at) {\n    ");
        cg_out_str(g_cg_code, btype); cg_out_s(g_cg_code, " *b = ("); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *)box;\n    (void)sp; (void)at;\n");
        if ci.needssp { cg_out_s(g_cg_code, "    b->inner.sp = sp;\n"); }
        if ci.located { cg_out_s(g_cg_code, "    b->inner.at = (const k_loc *)at;\n"); }
        cg_out_s(g_cg_code, "    return !"); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".drain || "); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".drain(&b->inner);\n}\nstatic void ");
        cg_out_str(g_cg_code, bfinish);
        cg_out_s(g_cg_code, "(void *box, k_task_state state, bool started, int64_t sp, const void *at) {\n    ");
        cg_out_str(g_cg_code, btype); cg_out_s(g_cg_code, " *b = ("); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *)box;\n    (void)sp; (void)at;\n");
        if ci.needssp { cg_out_s(g_cg_code, "    b->inner.sp = sp;\n"); }
        if ci.located { cg_out_s(g_cg_code, "    b->inner.at = (const k_loc *)at;\n"); }
        cg_out_s(g_cg_code, "    if ("); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".finish) "); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".finish(&b->inner, state, started);\n    free(b);\n}\nstatic bool ");
        cg_out_str(g_cg_code, barm);
        cg_out_s(g_cg_code, "(void *box, const k_task_waker *waker) {\n    ");
        cg_out_str(g_cg_code, btype); cg_out_s(g_cg_code, " *b = ("); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *)box;\n    return "); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".arm && "); cg_out_str(g_cg_code, cg_child.ops);
        cg_out_s(g_cg_code, ".arm(&b->inner, waker);\n}\nstatic const k_erased_task_vtable ");
        cg_out_str(g_cg_code, bvt); cg_out_s(g_cg_code, " = { ");
        cg_out_str(g_cg_code, bpoll); cg_out_s(g_cg_code, ", ");
        cg_out_str(g_cg_code, bcancel); cg_out_s(g_cg_code, ", ");
        cg_out_str(g_cg_code, bdrain); cg_out_s(g_cg_code, ", ");
        cg_out_str(g_cg_code, bfinish); cg_out_s(g_cg_code, ", ");
        cg_out_str(g_cg_code, barm); cg_out_s(g_cg_code, " };\nstatic ");
        cg_out_str(g_cg_code, rct); cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, bname);
        cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, ict);
        cg_out_s(g_cg_code, " init) {\n    "); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *b = ("); cg_out_str(g_cg_code, btype);
        cg_out_s(g_cg_code, " *)calloc(1, sizeof(*b));\n    if (!b) k_panic(\"out of memory allocating task\");\n    b->hdr.vt = &");
        cg_out_str(g_cg_code, bvt); cg_out_s(g_cg_code, ";\n    b->inner.initial = init;\n    ");
        cg_out_str(g_cg_code, rct); cg_out_s(g_cg_code, " out;\n    out.");
        cg_out_str(g_cg_code, tok); cg_out_s(g_cg_code, " = (uint64_t)(uintptr_t)b;\n    return out;\n}\n\n");
        bi += 1;
    }
}

// ============================================================================
// Part 2: Spec Emission, SIMD Versions, RenderFn & Thread Thunk
// ============================================================================

fn cg_emit_simd_versions(sp_id: u32, name: CgStr, params: CgStr, fnbody: const u8[:]) {
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let aoff = cg_str_begin();
    if !cg_str_eq_s(params, "void") {
        let ps = cg_str(params);
        var b: i64 = 0;
        var first = true;
        while b <= ps.len {
            var e = sh_find_byte(ps, b, ',');
            if e < 0 { e = ps.len; }
            var nb = e;
            while nb > b && cg_is_id_char(ps[nb - 1]) { nb -= 1; }
            if !first { cg_str_push_s(", "); }
            cg_str_push_s(ps[nb..e]);
            first = false;
            b = e + 1;
        }
    }
    let args = cg_str_end(aoff);
    let ret = cg_sig_ret(sp_id);
    let ldir = cg_line_directive(sf.fileidx, sf.line);
    let rdir = cg_reset_debug_line();
    var v1 = CgStr {};
    var v2 = CgStr {};
    var lv = CG_SIMD_LEVELS;
    while lv >= 1 {
        let vn = cg_unique(cg_cat_str_s_i(name, "_simd", lv));
        if lv == 2 { v2 = vn; } else { v1 = vn; }
        g_cg_spectext_names.push(vn);
        cg_out_s(g_cg_code, "#if K_SIMD >= "); cg_out_i64(g_cg_code, lv);
        cg_out_s(g_cg_code, "\n#undef K_MUL_ADD_MODE\n#define K_MUL_ADD_MODE fused\n");
        cg_out_str(g_cg_code, ldir);
        cg_out_s(g_cg_code, "K_SIMD_TARGET"); cg_out_i64(g_cg_code, lv);
        cg_out_s(g_cg_code, " static "); cg_out_str(g_cg_code, ret);
        cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, vn);
        cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
        cg_out_s(g_cg_code, ") {\n");
        cg_out_s(g_cg_code, fnbody);
        cg_out_s(g_cg_code, "}\n");
        cg_out_s(g_cg_code, rdir);
        cg_out_s(g_cg_code, "#undef K_MUL_ADD_MODE\n#define K_MUL_ADD_MODE K_MUL_ADD_BASE\n#endif\n");
        lv -= 1;
    }
    cg_out_str(g_cg_code, ldir);
    cg_out_s(g_cg_code, "static "); cg_out_str(g_cg_code, ret);
    cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, name);
    cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, params);
    cg_out_s(g_cg_code, ") {\n#if K_SIMD >= 1\n    switch (k_simd_level()) {\n");
    let is_void = cg_str_eq_s(ret, "void");
    lv = CG_SIMD_LEVELS;
    while lv >= 1 {
        let vn = if lv == 2 { v2 } else { v1 };
        if lv > 1 { cg_out_s(g_cg_code, "#if K_SIMD >= "); cg_out_i64(g_cg_code, lv); cg_out_c(g_cg_code, '\n'); }
        cg_out_s(g_cg_code, "    case "); cg_out_i64(g_cg_code, lv);
        cg_out_s(g_cg_code, if is_void { ": " } else { ": return " });
        cg_out_str(g_cg_code, vn); cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, args);
        cg_out_s(g_cg_code, if is_void { "); return;\n" } else { ");\n" });
        if lv > 1 { cg_out_s(g_cg_code, "#endif\n"); }
        lv -= 1;
    }
    cg_out_s(g_cg_code, "    }\n#endif\n");
    cg_out_s(g_cg_code, fnbody);
    cg_out_s(g_cg_code, "}\n");
    cg_out_s(g_cg_code, rdir);
    cg_out_c(g_cg_code, '\n');
}

fn cg_pin_debug_lines(src: const u8[:], out: u8[>..]&) {
    out.clear();
    var cur_line: i64 = 0;
    var offset:   i64 = 0;
    var pos:      i64 = 0;
    while pos < src.len {
        let nl = sh_find_byte(src, pos, '\n');
        let next = if nl < 0 { src.len } else { nl + 1 };
        let sv = src[pos..next];
        if sh_starts_with(sv, "#line ") {
            out.append(sv);
            var p: i64 = 6;
            var v: i64 = 0;
            while p < sv.len && sv[p] >= '0' && sv[p] <= '9' {
                v = v * 10 + (sv[p] - '0');
                p += 1;
            }
            cur_line = v;
            offset = 0;
        } else {
            if cur_line > 0 && offset > 0 {
                out.append("#line ");
                sh_append_i64(out, cur_line);
                out.push('\n');
            }
            out.append(sv);
            if cur_line > 0 { offset += 1; }
        }
        pos = next;
    }
}

// Ordinary functions emit directly into the code stream. SIMD versions
// share one assembled body, so only they need an intermediate buffer.
fn cg_append_function_body(out: u8[>..]&) {
    cg_out_s(out, cg_reset_debug_line());
    out.append(g_cg_paramcopies[..]);
    out.append(g_cg_e_buf2[..]);
    var ti: i64 = 0;
    while ti < g_cg_toporder.len {
        if g_cg_plan_fnlocals[ti].len > 0 {
            cg_out_s(out, "    uint8_t *");
            cg_out_str(out, g_cg_plan_fnlocals[ti]);
            cg_out_s(out, " = ");
            cg_out_str(out, g_cg_toporder[ti]);
            cg_out_s(out, "->top;\n");
        }
        ti += 1;
    }
    out.append(g_cg_plan_fnlens[..]);
    var pbi: i64 = 0;
    while pbi < g_cg_poolbases.len {
        let pb = g_cg_poolbases[pbi];
        cg_out_s(out, "    uint8_t *");
        cg_out_str(out, pb.cname);
        cg_out_s(out, " = ");
        cg_out_str(out, g_cg_gnames[pb.pool_vid as i64]);
        cg_out_s(out, ".base;\n");
        pbi += 1;
    }
    out.append(g_cg_e_buf1[..]);
}

recursive fn cg_emit_spec(sp_id: u32, er: bool = false) {
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags2 & FNF2_TASK_JOIN) != 0 { cg_emit_task_join(sp_id); return; }
    g_cg_curspec = sp_id;
    g_cg_emiter = er;
    cg_reset_fn_all();
    let info = g_cg_sinfo[sp_id as i64];
    g_cg_spexpr = cg_str_add(if info.needssp { "k_sp" } else { "0" });
    cg_find_ref_aliases(sp_id);
    cg_plan_top_classes(sp_id);
    if g_cg_tf_active { g_cg_cachetops = false; }
    g_cg_markers = true;
    cg_push_sc(CG_SC_FN);

    var params = CgStr {};
    if g_cg_tf_active {
        g_cg_paramcopies.clear();
        params = cg_cat_sc(g_cg_tf_frame, " *f, bool cancelling");
        let p0 = g_tc_var_ids[sp.params_off as i64];
        g_cg_vname_ep[p0 as i64] = g_cg_fn_ep;
        g_cg_vname[p0 as i64] = cg_str_add("f->initial");
        if info.needssp { cg_l1("int64_t k_sp = f->sp;"); }
        if info.located { cg_l1("const k_loc *k_at = f->at;"); }
        cg_l1("switch (f->suspended) {");
        cg_l1("case 0: break;");
        var si: i64 = 0;
        while si < g_cg_tf_sites.len {
            cg_b_ind();
            cg_b_s("case ");
            cg_b_i64(si + 1);
            cg_b_s(": goto ");
            cg_b_str(g_cg_tf_sites[si].resume);
            cg_b_s(";\n");
            si += 1;
        }
        cg_l1("default: return K_TASK_POLL_ERROR;");
        cg_l1("}");
    } else {
        params = cg_sig_params(sp_id, true, er);
    }

    if g_cg_reftops {
        var pi: u32 = 0;
        while pi < sp.params_len {
            let pt = g_tc_type_ids[(sp.argtypes_off + pi) as i64];
            let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
            if g_ast_types[pt as i64].kind == TY_REF && cg_is_root(g_ast_types[pt as i64].sub) {
                var owner = cg_var_loc(pvid);
                cg_deref_loc(owner);
                let inst = g_tc_sinsts[cg_si(owner.t) as i64];
                var fi: u32 = 0;
                while fi < inst.ftypes_len {
                    let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                    if ft != NO_ID && cg_is_resz(ft) {
                        let _ = cg_sset_insert(g_cg_refstk_tbl, g_cg_refstk_cnt, cg_field_loc_at(owner, fi as i32).stk);
                    }
                    fi += 1;
                }
                pi += 1;
                continue;
            }
            if !cg_is_fat_ref(pt) { pi += 1; continue; }
            let pn = cg_local_name(pvid);
            let _ = cg_sset_insert(g_cg_refstk_tbl, g_cg_refstk_cnt, cg_cat_sc(pn, ".stk"));
            if cg_is_pool_param(sp_id, pi) {
                let _ = cg_sset_insert(g_cg_refstk_tbl, g_cg_refstk_cnt, cg_cat_sc(pn, ".flstk"));
            }
            pi += 1;
        }
    }
    if g_cg_topcap {
        var fvi: u32 = 0;
        while fvi < info.fv_len {
            let fv = g_cg_sinfo_fvs[(info.fv_off + fvi) as i64];
            let fvd = g_tc_vars[fv as i64];
            if fvd.type_id != NO_ID && cg_is_resz(fvd.type_id) && fvd.ru_mode == RU_NONE {
                let _ = cg_sset_insert(g_cg_capstk_tbl, g_cg_capstk_cnt, cg_vstk_of(fv));
            }
            fvi += 1;
        }
    }
    if !er && !g_cg_tf_active { cg_detect_nrvo(sp_id); }
    if g_cg_fromid[sp_id as i64] != 0 {
        cg_ensure_from_channels(sp_id);
        let tid = g_cg_fromid[sp_id as i64];
        var ri: u32 = 0;
        while ri < sp.rets_len {
            let rt = g_tc_type_ids[(sp.rets_off + ri) as i64];
            if cg_needs_result_location(rt) {
                let sav = cg_t();
                let ch_off = cg_str_begin();
                cg_str_push_s("k_lret_"); cg_str_push_i64(tid); cg_str_push_c('_'); cg_str_push_i64(ri);
                let chan = cg_str_end(ch_off);
                cg_b_ind(); cg_b_str(cg_ct(rt, true)); cg_b_s(" *"); cg_b_str(sav);
                cg_b_s(" = "); cg_b_str(chan); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(chan); cg_b_s(" = k_r"); cg_b_i64(ri); cg_b_s(";\n");
                g_cg_fdstsaves.push(cg_cat_str_s_str(chan, " = ", sav));
            } else if cg_is_bytes_t(rt) {
                let sav = cg_t();
                let ch_off = cg_str_begin();
                cg_str_push_s("k_fdst_"); cg_str_push_i64(tid); cg_str_push_c('_'); cg_str_push_i64(ri);
                let chan = cg_str_end(ch_off);
                cg_b_ind(); cg_b_s("k_stack *"); cg_b_str(sav); cg_b_s(" = "); cg_b_str(chan); cg_b_s(";\n");
                cg_b_ind(); cg_b_str(chan); cg_b_s(" = k_dst"); cg_b_i64(ri); cg_b_s(";\n");
                g_cg_fdstsaves.push(cg_cat_str_s_str(chan, " = ", sav));
            }
            ri += 1;
        }
    }

    let bn = g_ast_nodes[sp.body as i64];
    var sti: u32 = 0;
    while sti < bn.b {
        cg_gen_stmt(g_ast_node_ids[(bn.a + sti) as i64]);
        sti += 1;
    }
    if bn.c != NO_ID {
        let tail = bn.c;
        let tn = g_ast_nodes[tail as i64];
        var asvalue = sp.rets_len > 0;
        if tn.kind == NK_IFEXPR && tn.c == NO_ID { asvalue = false; }
        if asvalue && !cg_is_void_t(tc_get_node_ty(tail)) {
            cg_emit_line(tn.fileidx, tn.line);
            let voff = g_ast_node_ids.len as u32;
            g_ast_node_ids.push(tail);
            cg_gen_normal_return(voff, 1, false);
            g_ast_node_ids.pop_n(1);
        } else {
            cg_gen_stmt(tail);
        }
    }
    if !g_cg_termjump {
        if g_cg_tf_active {
            if sp.rets_len == 0 { cg_gen_normal_return(0, 0, false); }
            else { cg_l1("return K_TASK_POLL_ERROR;"); }
        } else if info.cret >= 0 {
            cg_b_ind(); cg_b_s("K_UNREACHABLE(");
            cg_b_str(cg_loc_args(sf.fileidx, sf.line)); cg_b_s(");\n");
            let d = cg_t();
            cg_b_ind(); cg_b_str(cg_ct(g_tc_type_ids[(sp.rets_off + (info.cret as u32)) as i64], true));
            cg_b_c(' '); cg_b_str(d); cg_b_s(" = {0};\n");
            cg_b_ind(); cg_b_s("return "); cg_b_str(d); cg_b_s(";\n");
        } else {
            cg_emit_line(sf.fileidx, sf.end_line);
            cg_epilogue(CgStr {}, false, true, false);
        }
    }
    g_cg_cscopes.clear();
    g_cg_scope_saves.clear();
    g_cg_scope_defers.clear();
    if g_cg_stkmax > 0 && !info.needssp {
        let msg = cg_cat_s_str_s("internal: ", info.cname, " uses data stacks without k_sp");
        cg_fail(sf.fileidx, sf.line, cg_str(msg));
    }
    let sslot = cg_stk_slot(sp_id);
    if g_cg_stkmax > g_cg_stk_own[sslot] { g_cg_stk_own[sslot] = g_cg_stkmax; }

    cg_plan_top_caches();
    cg_expand_top_markers(g_cg_body[..], g_cg_e_buf1);
    cg_hoist_aggregate_decls(g_cg_e_buf1, g_cg_e_buf2);
    if g_cg_opts.debuglines {
        cg_pin_debug_lines(g_cg_e_buf1[..], g_cg_e_buf3);
        g_cg_e_buf1.clear();
        g_cg_e_buf1.append(g_cg_e_buf3[..]);
    }

    let name = if g_cg_tf_active { g_cg_tf_poll_body }
               else if er { g_cg_ername[sp_id as i64] }
               else { info.cname };
    let ret = if g_cg_tf_active { cg_str_add("k_task_poll") } else { cg_sig_ret(sp_id) };
    let noff = g_cg_spectext_names.len as u32;
    g_cg_spectext_names.push(name);
    let begin_pos = g_cg_code.len;
    if (sf.flags & FNF_SIMD) != 0 {
        g_cg_e_buf3.clear();
        cg_append_function_body(g_cg_e_buf3);
        cg_emit_simd_versions(sp_id, name, params, g_cg_e_buf3[..]);
    } else {
        cg_out_str(g_cg_code, cg_line_directive(sf.fileidx, sf.line));
        cg_out_s(g_cg_code, "static ");
        cg_out_s(g_cg_code, cg_fn_attrs(sp_id));
        if !er && !g_cg_tf_active { cg_out_s(g_cg_code, cg_purity_attr(sp_id)); }
        cg_out_str(g_cg_code, ret);
        cg_out_c(g_cg_code, ' ');
        cg_out_str(g_cg_code, name);
        cg_out_c(g_cg_code, '(');
        cg_out_str(g_cg_code, params);
        cg_out_s(g_cg_code, ") {\n");
        cg_append_function_body(g_cg_code);
        cg_out_s(g_cg_code, "}\n");
        cg_out_s(g_cg_code, cg_reset_debug_line());
        cg_out_c(g_cg_code, '\n');
    }
    let end_pos = g_cg_code.len;
    let nlen = (g_cg_spectext_names.len as u32) - noff;
    if g_cg_opts.debuglines && !er && !g_cg_tf_active {
        var ni: u32 = 0;
        while ni < nlen {
            cg_record_debug_function(sp_id, g_cg_spectext_names[(noff + ni) as i64]);
            ni += 1;
        }
    }
    g_cg_spectexts.push(CgSpecText {
        sp: sp_id, er: er, begin: begin_pos, end: end_pos, names_off: noff, names_len: nlen,
    });
    g_cg_curspec = NO_ID;
    g_cg_emiter = false;
    g_cg_markers = false;
}

fn cg_emit_render_fn(r: CgRenderFnReq) {
    g_cg_curspec = NO_ID;
    cg_reset_fn_all();
    g_cg_spexpr = cg_str_add("0");
    cg_push_sc(CG_SC_FN);
    var out = cg_fat_ref_loc(cg_str_add("k_out"), cg_grow_u8());
    var v = CgLoc {};
    if cg_is_resz(r.t) {
        v = cg_fat_ref_loc(cg_str_add("k_v"), r.t);
    } else {
        v.t = r.t;
        v.val = !cg_is_bytes_t(r.t);
        v.s = if v.val { cg_pointee_lv(cg_str_add("k_v"), r.t) } else { cg_str_add("k_v") };
    }
    cg_render_loc(out, v, r.t, true, NO_ID, 0, 0, r.fileidx, r.line);
    g_cg_cscopes.clear();
    g_cg_scope_saves.clear();
    g_cg_scope_defers.clear();
    g_cg_e_buf1.clear();
    g_cg_e_buf1.append(g_cg_body[..]);
    cg_hoist_aggregate_decls(g_cg_e_buf1, g_cg_e_buf2);
    cg_out_str(g_cg_code, r.sig);
    cg_out_s(g_cg_code, " {\n");
    g_cg_code.append(g_cg_e_buf2[..]);
    g_cg_code.append(g_cg_e_buf1[..]);
    cg_out_s(g_cg_code, "}\n\n");
}

fn cg_emit_thread_thunk(sp_id: u32, stacks: i64) {
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let name = g_cg_thunk[sp_id as i64];
    let ki = g_cg_sinfo[sp_id as i64];
    g_cg_e_buf1.clear();
    cg_out_s(g_cg_e_buf1, "static void ");
    cg_out_str(g_cg_e_buf1, name);
    cg_out_s(g_cg_e_buf1, "(uint8_t *p) {\n    k_stack_block(");
    cg_out_i64(g_cg_e_buf1, stacks);
    cg_out_s(g_cg_e_buf1, ");\n    k_entry_state = 2;\n");

    g_cg_e_str.clear();
    var regions: i32 = 0;
    var i:       u32 = 0;
    while i < sp.argtypes_len {
        let pt = g_tc_type_ids[(sp.argtypes_off + i) as i64];
        let a = cg_cat_si("a", i);
        if cg_is_resz(pt) {
            cg_emit_core_types();
            let stk = cg_cat_sc(a, "_stk");
            regions += 1;
            cg_out_s(g_cg_e_buf1, "    k_stack "); cg_out_str(g_cg_e_buf1, stk);
            cg_out_s(g_cg_e_buf1, "; k_stack_init(&"); cg_out_str(g_cg_e_buf1, stk);
            cg_out_s(g_cg_e_buf1, ");\n    "); cg_out_str(g_cg_e_buf1, cg_rz_ct(pt));
            cg_out_c(g_cg_e_buf1, ' '); cg_out_str(g_cg_e_buf1, a);
            cg_out_s(g_cg_e_buf1, ";\n    {\n        int64_t sz = *(k_i64 *)p; p += 8;\n");
            let is_fo = cg_is_frame_obj(pt);
            let pre = if is_fo { cg_fo_prefix_size(pt) } else { cg_str_add("0") };
            let hdr = if is_fo { cg_fo_tail_hdr(pt, a) } else { a };
            if is_fo {
                cg_out_s(g_cg_e_buf1, "        K_MEMCPY(&"); cg_out_str(g_cg_e_buf1, a);
                cg_out_s(g_cg_e_buf1, ", p + 8, "); cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, ");\n");
            }
            cg_out_s(g_cg_e_buf1, "        "); cg_out_str(g_cg_e_buf1, hdr);
            cg_out_s(g_cg_e_buf1, ".base = "); cg_out_str(g_cg_e_buf1, stk);
            cg_out_s(g_cg_e_buf1, ".top;\n        "); cg_out_str(g_cg_e_buf1, hdr);
            cg_out_s(g_cg_e_buf1, ".len = *(k_i64 *)p;\n");
            if g_cg_opts.checked_data_stacks {
                cg_out_s(g_cg_e_buf1, "        k_stack_check("); cg_out_str(g_cg_e_buf1, stk);
                cg_out_s(g_cg_e_buf1, ".top, (uint64_t)(sz - 8 - "); cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, "));\n");
            }
            cg_out_s(g_cg_e_buf1, "        K_MEMCPY(");
            cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, ".top, p + 8 + ");
            cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, ", (size_t)(sz - 8 - ");
            cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, "));\n        ");
            cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, ".top += sz - 8 - ");
            cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, "; p += sz;\n    }\n");
            g_cg_e_str.push(a);
            g_cg_e_str.push(cg_cat_ss("&", stk));
        } else if cg_is_bytes_t(pt) {
            cg_out_s(g_cg_e_buf1, "    uint8_t *"); cg_out_str(g_cg_e_buf1, a);
            cg_out_s(g_cg_e_buf1, " = p;\n    p += ");
            cg_out_str(g_cg_e_buf1, cg_size_x(pt, a));
            cg_out_s(g_cg_e_buf1, ";\n");
            g_cg_e_str.push(a);
        } else if cg_ptr_abi(pt) {
            let ct = cg_ct(pt, true);
            cg_out_s(g_cg_e_buf1, "    "); cg_out_str(g_cg_e_buf1, ct);
            cg_out_s(g_cg_e_buf1, " *"); cg_out_str(g_cg_e_buf1, a);
            cg_out_s(g_cg_e_buf1, " = ("); cg_out_str(g_cg_e_buf1, ct);
            cg_out_s(g_cg_e_buf1, " *)p; p += "); cg_out_i64(g_cg_e_buf1, cg_fixed_size(pt));
            cg_out_s(g_cg_e_buf1, ";\n");
            g_cg_e_str.push(a);
        } else if cg_fixed_size(pt) == 0 {
            cg_out_s(g_cg_e_buf1, "    "); cg_out_str(g_cg_e_buf1, cg_ct(pt, true));
            cg_out_c(g_cg_e_buf1, ' '); cg_out_str(g_cg_e_buf1, a);
            cg_out_s(g_cg_e_buf1, " = {0};\n");
            g_cg_e_str.push(a);
        } else {
            let ct = cg_ct(pt, true);
            cg_out_s(g_cg_e_buf1, "    "); cg_out_str(g_cg_e_buf1, ct);
            cg_out_c(g_cg_e_buf1, ' '); cg_out_str(g_cg_e_buf1, a);
            cg_out_s(g_cg_e_buf1, " = *("); cg_out_str(g_cg_e_buf1, ct);
            cg_out_s(g_cg_e_buf1, " *)p; p += "); cg_out_i64(g_cg_e_buf1, cg_fixed_size(pt));
            cg_out_s(g_cg_e_buf1, ";\n");
            cg_push_arg(g_cg_e_str, pt, cg_is_pool_param(sp_id, i), a);
        }
        i += 1;
    }
    if ki.needssp { g_cg_e_str.push(cg_str_add("0")); }
    if ki.located { g_cg_e_str.push(cg_caller_loc(sf.fileidx, sf.line)); }

    cg_out_s(g_cg_e_buf1, "    k_gl = calloc(1, sizeof(k_globals_t));\n    if (!k_gl) k_panic(\"out of memory copying globals\");\n");
    let tgoff, tglen = cg_thread_globals(sp_id);
    var gi: u32 = 0;
    while gi < tglen {
        let d = g_cg_tglob_vars[(tgoff + gi) as i64];
        let vd = g_tc_vars[d as i64];
        let gn = g_cg_gnames[d as i64];
        cg_out_s(g_cg_e_buf1, "    {\n        int64_t sz = *(k_i64 *)p; p += 8; uint8_t *img = p; p += sz;\n");
        if cg_is_resz(vd.type_id) {
            let stk = g_cg_gstks[d as i64];
            regions += 1;
            cg_out_s(g_cg_e_buf1, "        k_stack_init("); cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, ");\n");
            if cg_is_frame_obj(vd.type_id) {
                let th = cg_fo_tail_hdr(vd.type_id, gn);
                let pre = cg_fo_prefix_size(vd.type_id);
                cg_out_s(g_cg_e_buf1, "        K_MEMCPY(&"); cg_out_str(g_cg_e_buf1, gn);
                cg_out_s(g_cg_e_buf1, ", img + 8, "); cg_out_str(g_cg_e_buf1, pre);
                cg_out_s(g_cg_e_buf1, ");\n        "); cg_out_str(g_cg_e_buf1, th);
                cg_out_s(g_cg_e_buf1, ".base = "); cg_out_str(g_cg_e_buf1, stk);
                cg_out_s(g_cg_e_buf1, "->top;\n        "); cg_out_str(g_cg_e_buf1, th);
                cg_out_s(g_cg_e_buf1, ".len = *(k_i64 *)img;\n");
                if g_cg_opts.checked_data_stacks {
                    cg_out_s(g_cg_e_buf1, "        k_stack_check("); cg_out_str(g_cg_e_buf1, stk);
                    cg_out_s(g_cg_e_buf1, "->top, (uint64_t)(sz - 8 - "); cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, "));\n");
                }
                cg_out_s(g_cg_e_buf1, "        K_MEMCPY(");
                cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, "->top, img + 8 + ");
                cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, ", (size_t)(sz - 8 - ");
                cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, "));\n        ");
                cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, "->top += sz - 8 - ");
                cg_out_str(g_cg_e_buf1, pre); cg_out_s(g_cg_e_buf1, ";\n");
            } else if vd.ru_mode != RU_NONE {
                let fl = g_cg_gpool_fl[d as i64];
                let flstk = g_cg_gpool_flstk[d as i64];
                let esz = cg_fixed_size(g_ast_types[vd.type_id as i64].sub);
                let flsz = cg_fl_entry_size(d);
                regions += 1;
                cg_out_s(g_cg_e_buf1, "        int64_t cnt = *(k_i64 *)img, ebytes = cnt * ");
                cg_out_i64(g_cg_e_buf1, esz);
                cg_out_s(g_cg_e_buf1, ";\n        "); cg_out_str(g_cg_e_buf1, gn);
                cg_out_s(g_cg_e_buf1, ".base = "); cg_out_str(g_cg_e_buf1, stk);
                cg_out_s(g_cg_e_buf1, "->top;\n        "); cg_out_str(g_cg_e_buf1, gn);
                cg_out_s(g_cg_e_buf1, ".len = cnt;\n");
                if g_cg_opts.checked_data_stacks {
                    cg_out_s(g_cg_e_buf1, "        k_stack_check("); cg_out_str(g_cg_e_buf1, stk);
                    cg_out_s(g_cg_e_buf1, "->top, (uint64_t)ebytes);\n");
                }
                cg_out_s(g_cg_e_buf1, "        K_MEMCPY("); cg_out_str(g_cg_e_buf1, stk);
                cg_out_s(g_cg_e_buf1, "->top, img + 8, (size_t)ebytes);\n        ");
                cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, "->top += ebytes;\n        k_stack_init(");
                cg_out_str(g_cg_e_buf1, flstk); cg_out_s(g_cg_e_buf1, ");\n        ");
                cg_out_str(g_cg_e_buf1, fl); cg_out_s(g_cg_e_buf1, ".base = ");
                cg_out_str(g_cg_e_buf1, flstk); cg_out_s(g_cg_e_buf1, "->top;\n        ");
                cg_out_str(g_cg_e_buf1, fl); cg_out_s(g_cg_e_buf1, ".len = *(k_i64 *)(img + 8 + ebytes);\n");
                if g_cg_opts.checked_data_stacks {
                    cg_out_s(g_cg_e_buf1, "        k_stack_check("); cg_out_str(g_cg_e_buf1, flstk);
                    cg_out_s(g_cg_e_buf1, "->top, (uint64_t)("); cg_out_str(g_cg_e_buf1, fl);
                    cg_out_s(g_cg_e_buf1, ".len * "); cg_out_s(g_cg_e_buf1, flsz); cg_out_s(g_cg_e_buf1, "));\n");
                }
                cg_out_s(g_cg_e_buf1, "        K_MEMCPY(");
                cg_out_str(g_cg_e_buf1, flstk); cg_out_s(g_cg_e_buf1, "->top, img + 16 + ebytes, (size_t)(");
                cg_out_str(g_cg_e_buf1, fl); cg_out_s(g_cg_e_buf1, ".len * "); cg_out_s(g_cg_e_buf1, flsz);
                cg_out_s(g_cg_e_buf1, "));\n        "); cg_out_str(g_cg_e_buf1, flstk);
                cg_out_s(g_cg_e_buf1, "->top += "); cg_out_str(g_cg_e_buf1, fl);
                cg_out_s(g_cg_e_buf1, ".len * "); cg_out_s(g_cg_e_buf1, flsz); cg_out_s(g_cg_e_buf1, ";\n");
            } else {
                cg_out_s(g_cg_e_buf1, "        "); cg_out_str(g_cg_e_buf1, gn);
                cg_out_s(g_cg_e_buf1, ".base = "); cg_out_str(g_cg_e_buf1, stk);
                cg_out_s(g_cg_e_buf1, "->top;\n        "); cg_out_str(g_cg_e_buf1, gn);
                cg_out_s(g_cg_e_buf1, ".len = *(k_i64 *)img;\n");
                if g_cg_opts.checked_data_stacks {
                    cg_out_s(g_cg_e_buf1, "        k_stack_check("); cg_out_str(g_cg_e_buf1, stk);
                    cg_out_s(g_cg_e_buf1, "->top, (uint64_t)(sz - 8));\n");
                }
                cg_out_s(g_cg_e_buf1, "        K_MEMCPY(");
                cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, "->top, img + 8, (size_t)(sz - 8));\n        ");
                cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, "->top += sz - 8;\n");
            }
        } else if cg_is_bytes_t(vd.type_id) {
            let stk = g_cg_gstks[d as i64];
            regions += 1;
            cg_out_s(g_cg_e_buf1, "        k_stack_init("); cg_out_str(g_cg_e_buf1, stk);
            cg_out_s(g_cg_e_buf1, ");\n        "); cg_out_str(g_cg_e_buf1, gn);
            cg_out_s(g_cg_e_buf1, " = "); cg_out_str(g_cg_e_buf1, stk);
            cg_out_s(g_cg_e_buf1, "->top;\n");
            if g_cg_opts.checked_data_stacks {
                cg_out_s(g_cg_e_buf1, "        k_stack_check("); cg_out_str(g_cg_e_buf1, stk);
                cg_out_s(g_cg_e_buf1, "->top, (uint64_t)sz);\n");
            }
            cg_out_s(g_cg_e_buf1, "        K_MEMCPY("); cg_out_str(g_cg_e_buf1, stk);
            cg_out_s(g_cg_e_buf1, "->top, img, (size_t)sz);\n        ");
            cg_out_str(g_cg_e_buf1, stk); cg_out_s(g_cg_e_buf1, "->top += sz;\n");
        } else {
            cg_out_s(g_cg_e_buf1, "        K_MEMCPY(&"); cg_out_str(g_cg_e_buf1, gn);
            cg_out_s(g_cg_e_buf1, ", img, (size_t)sz);\n");
        }
        cg_out_s(g_cg_e_buf1, "    }\n");
        gi += 1;
    }

    cg_out_s(g_cg_e_buf1, "    ");
    cg_out_str(g_cg_e_buf1, ki.cname);
    cg_out_c(g_cg_e_buf1, '(');
    var ai: i64 = 0;
    while ai < g_cg_e_str.len {
        if ai > 0 { cg_out_s(g_cg_e_buf1, ", "); }
        cg_out_str(g_cg_e_buf1, g_cg_e_str[ai]);
        ai += 1;
    }
    cg_out_s(g_cg_e_buf1, ");\n}\n\n");
    g_cg_code.append(g_cg_e_buf1[..]);
    g_cg_thunk_regions[sp_id as i64] = regions;
}

// ============================================================================
// Part 3: Globals, Program Init, Exports, ExportHeader & Main
// ============================================================================

recursive fn cg_static_init_x(nid: u32, tid: u32) -> bool, CgStr {
    if nid == NO_ID || tid == NO_ID || !cg_is_fix(tid) || cg_has_rel_ref(tid) {
        return false, CgStr {};
    }
    let n = g_ast_nodes[nid as i64];
    let t = g_ast_types[tid as i64];
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if vid == NO_ID || vid >= g_cg_gstatic.len || g_cg_gstatic[vid as i64] == NO_ID {
            return false, CgStr {};
        }
        let vt = g_tc_vars[vid as i64].type_id;
        if !(cg_teq(vt, tid) || (t.kind == TY_INT && g_ast_types[vt as i64].kind == TY_INT)) {
            return false, CgStr {};
        }
        return cg_static_init_x(g_cg_gstatic[vid as i64], tid);
    }
    if t.kind == TY_INT {
        if n.kind != NK_INTLIT || t.storage == IS_VARINT { return false, CgStr {}; }
        let iv = g_ast_i64s[n.a as i64];
        if iv < 0 && t.storage == IS_U64 {
            let off = cg_str_begin();
            cg_str_push_u64(iv as u64);
            cg_str_push_s("ULL");
            return true, cg_str_end(off);
        }
        return true, cg_int_str(iv);
    }
    if t.kind == TY_FLT {
        if n.kind != NK_FLTLIT { return false, CgStr {}; }
        return true, cg_flt_str(g_ast_f64s[n.a as i64], t.storage == FS_F32);
    }
    if t.kind == TY_BOOL {
        if n.kind != NK_BOOLLIT { return false, CgStr {}; }
        return true, cg_str_add(if (n.flags & NF_FLAG0) != 0 { "1" } else { "0" });
    }
    if t.kind == TY_STRUCT {
        if n.kind != NK_STRUCTLIT { return false, CgStr {}; }
        let si = cg_si(tid);
        if g_tc_nsym[nid as i64] != si { return false, CgStr {}; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let mark = cg_nest_mark();
        cg_nest_s("{ ");
        var any = false;
        var fi: u32 = 0;
        while fi < st.fields_len {
            let fld = g_ast_fields[(st.fields_off + fi) as i64];
            if fld.is_pad { fi += 1; continue; }
            let ini = cg_structlit_init_for(nid, st.fields_off, st.fields_len, fi);
            let ok, fx = cg_static_init_x(ini, g_tc_type_ids[(inst.ftypes_off + fi) as i64]);
            if !ok { cg_nest_pop(mark); return false, CgStr {}; }
            if any { cg_nest_s(", "); }
            cg_nest_c('.');
            cg_nest_str(cg_sanitize_ast(fld.name));
            cg_nest_s(" = ");
            cg_nest_str(fx);
            any = true;
            fi += 1;
        }
        if !any {
            cg_nest_pop(mark);
            return true, cg_str_add("{ 0 }");
        }
        cg_nest_s(" }");
        return true, cg_nest_to_str(mark);
    }
    if t.kind == TY_ARRAY {
        if t.akind != AK_FIXED { return false, CgStr {}; }
        let k = cg_arr_size(tid);
        if k < 1 { return false, CgStr {}; }
        let mark = cg_nest_mark();
        cg_nest_s("{ { ");
        if n.kind == NK_STRLIT {
            let sv = ast_str(n.text);
            if k > CG_MAXSTATICELEMS || !cg_is_u8(t.sub) || sv.len != k {
                cg_nest_pop(mark);
                return false, CgStr {};
            }
            var e: i64 = 0;
            while e < k {
                if e > 0 { cg_nest_s(", "); }
                cg_nest_i64(sv[e]);
                e += 1;
            }
        } else if n.kind == NK_ARRAYLIT {
            if (n.flags & NF_FLAG0) != 0 {
                if k > CG_MAXSTATICELEMS { cg_nest_pop(mark); return false, CgStr {}; }
                let ok, ex = cg_static_init_x(n.a, t.sub);
                if !ok { cg_nest_pop(mark); return false, CgStr {}; }
                var e: i64 = 0;
                while e < k {
                    if e > 0 { cg_nest_s(", "); }
                    cg_nest_str(ex);
                    e += 1;
                }
            } else {
                if (n.flags & NF_FLAG1) != 0 || n.b != k {
                    cg_nest_pop(mark);
                    return false, CgStr {};
                }
                var e: i64 = 0;
                while e < k {
                    let ok, ex = cg_static_init_x(g_ast_node_ids[n.a + e], t.sub);
                    if !ok { cg_nest_pop(mark); return false, CgStr {}; }
                    if e > 0 { cg_nest_s(", "); }
                    cg_nest_str(ex);
                    e += 1;
                }
            }
        } else {
            cg_nest_pop(mark);
            return false, CgStr {};
        }
        cg_nest_s(" } }");
        return true, cg_nest_to_str(mark);
    }
    return false, CgStr {};
}

fn cg_gblock_member(ty: CgStr, name: CgStr) {
    cg_out_s(g_cg_gblock, "    ");
    cg_out_str(g_cg_gblock, ty);
    cg_out_c(g_cg_gblock, ' ');
    cg_out_str(g_cg_gblock, name);
    cg_out_s(g_cg_gblock, ";\n");
}

fn cg_gblock_member_s(ty: const u8[:], name: CgStr) {
    cg_out_s(g_cg_gblock, "    ");
    cg_out_s(g_cg_gblock, ty);
    cg_out_c(g_cg_gblock, ' ');
    cg_out_str(g_cg_gblock, name);
    cg_out_s(g_cg_gblock, ";\n");
}

fn cg_emit_global_decls() {
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let g = g_prog_globals[gi];
        let gn = g_ast_nodes[g as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        let dcnt = bce_vardecl_def_count(g);
        var di: u32 = 0;
        while di < dcnt {
            let d = bce_vardecl_def_at(g, di);
            let dvd = g_tc_vars[d as i64];
            let name = cg_unique(cg_sanitize_ns_ast(gn.ns, dvd.name));
            g_cg_gnames[d as i64] = cg_cat_ss("K_GL->", name);
            if cg_is_root(dvd.type_id) {
                cg_gblock_member(cg_ct(dvd.type_id, true), name);
                var ci: u32 = 0;
                while ci < dvd.comps_len {
                    let c = g_tc_var_ids[(dvd.comps_off + ci) as i64];
                    if c == NO_ID { ci += 1; continue; }
                    let cvd = g_tc_vars[c as i64];
                    let off = cg_str_begin();
                    cg_str_push_s("k_component_"); cg_str_push_str(name);
                    cg_str_push_c('_'); cg_str_push_i64(cvd.comp_field);
                    let cn = cg_unique(cg_str_end(off));
                    g_cg_gnames[c as i64] = cg_cat_ss("K_GL->", cn);
                    let ct = cvd.type_id;
                    if cg_is_resz(ct) && !cg_is_frame_obj(ct) {
                        cg_gblock_member_s("k_rhdr", cn);
                    } else if cg_is_bytes_t(ct) && !cg_is_frame_obj(ct) {
                        cg_gblock_member_s("uint8_t *", cn);
                    } else {
                        cg_gblock_member(cg_ct(ct, true), cn);
                    }
                    if cg_is_bytes_t(ct) {
                        let stk = cg_unique(cg_cat_ss("k_gstk_", cn));
                        cg_gblock_member_s("k_stack", stk);
                        let sexpr = cg_cat_s_str_s("(&K_GL->", stk, ")");
                        g_cg_gstks[c as i64] = sexpr;
                        let _ = cg_smap_put(g_cg_gstk_tbl, g_cg_gstk_cnt, sexpr, c);
                    }
                    ci += 1;
                }
            } else if cg_is_resz(dvd.type_id) {
                cg_emit_core_types();
                let stk = cg_unique(cg_cat_ss("k_gstk_", name));
                cg_gblock_member(cg_rz_ct(dvd.type_id), name);
                cg_gblock_member_s("k_stack", stk);
                let sexpr = cg_cat_s_str_s("(&K_GL->", stk, ")");
                g_cg_gstks[d as i64] = sexpr;
                let _ = cg_smap_put(g_cg_gstk_tbl, g_cg_gstk_cnt, sexpr, d);
                if dvd.ru_mode != RU_NONE {
                    let fln = cg_unique(cg_cat_sc(name, "_fl"));
                    let flstk = cg_unique(cg_cat_ss("k_gstk_", fln));
                    cg_gblock_member_s("k_rhdr", fln);
                    cg_gblock_member_s("k_stack", flstk);
                    let fl_e = cg_cat_ss("K_GL->", fln);
                    let fls_e = cg_cat_s_str_s("(&K_GL->", flstk, ")");
                    g_cg_gpool_fl[d as i64] = fl_e;
                    g_cg_gpool_flstk[d as i64] = fls_e;
                    let _ = cg_smap_put(g_cg_gstk_tbl, g_cg_gstk_cnt, fls_e, d);
                }
            } else if cg_is_bytes_t(dvd.type_id) {
                let stk = cg_unique(cg_cat_ss("k_gstk_", name));
                cg_gblock_member_s("uint8_t *", name);
                cg_gblock_member_s("k_stack", stk);
                let sexpr = cg_cat_s_str_s("(&K_GL->", stk, ")");
                g_cg_gstks[d as i64] = sexpr;
                let _ = cg_smap_put(g_cg_gstk_tbl, g_cg_gstk_cnt, sexpr, d);
            } else {
                let is_const_let = (dvd.flags & VF_ISVAR) == 0 &&
                                   (g_ast_types[dvd.type_id as i64].flags & TYF_CONST) != 0 &&
                                   !cg_pref_var(d);
                let init_nid = if di < vd.inits_len { g_ast_node_ids[(vd.inits_off + di) as i64] } else { NO_ID };
                var done = false;
                if is_const_let {
                    let ok, sinit = cg_static_init_x(init_nid, dvd.type_id);
                    if ok {
                        let vct = cg_var_ct(d);
                        cg_out_s(g_cg_data, "static const ");
                        cg_out_str(g_cg_data, vct);
                        cg_out_c(g_cg_data, ' ');
                        cg_out_str(g_cg_data, name);
                        cg_out_s(g_cg_data, " = ");
                        cg_out_str(g_cg_data, sinit);
                        cg_out_s(g_cg_data, ";\n");
                        g_cg_gstatic[d as i64] = init_nid;
                        let off = cg_str_begin();
                        cg_str_push_s("(*("); cg_str_push_str(vct);
                        cg_str_push_s(" *)&"); cg_str_push_str(name); cg_str_push_c(')');
                        g_cg_gnames[d as i64] = cg_str_end(off);
                        done = true;
                    } else if cg_is_flat_fixed(dvd.type_id) {
                        cg_out_s(g_cg_data, "static ");
                        cg_out_str(g_cg_data, cg_var_ct(d));
                        cg_out_c(g_cg_data, ' ');
                        cg_out_str(g_cg_data, name);
                        cg_out_s(g_cg_data, ";\n");
                        g_cg_gshared[d as i64] = 1;
                        g_cg_gnames[d as i64] = name;
                        done = true;
                    }
                }
                if !done { cg_gblock_member(cg_var_ct(d), name); }
            }
            di += 1;
        }
        gi += 1;
    }
}

fn cg_init_global_stack(vid: u32) {
    let vd = g_tc_vars[vid as i64];
    let stk = g_cg_gstks[vid as i64];
    g_cg_global_regions += 1;
    cg_b_ind(); cg_b_s("k_stack_init("); cg_b_str(stk); cg_b_s(");\n");
    if cg_is_resz(vd.type_id) && cg_is_frame_obj(vd.type_id) {
        // Tail header is set when the value is constructed.
    } else if cg_is_resz(vd.type_id) {
        cg_b_ind(); cg_b_str(g_cg_gnames[vid as i64]); cg_b_s(".base = "); cg_b_str(cg_top(stk)); cg_b_s(";\n");
        cg_b_ind(); cg_b_str(g_cg_gnames[vid as i64]); cg_b_s(".len = 0;\n");
    } else {
        cg_b_ind(); cg_b_str(g_cg_gnames[vid as i64]); cg_b_s(" = "); cg_b_str(cg_top(stk)); cg_b_s(";\n");
    }
    if vd.ru_mode != RU_NONE {
        let fl = g_cg_gpool_fl[vid as i64];
        let flstk = g_cg_gpool_flstk[vid as i64];
        g_cg_global_regions += 1;
        cg_b_ind(); cg_b_s("k_stack_init("); cg_b_str(flstk); cg_b_s(");\n");
        cg_b_ind(); cg_b_str(fl); cg_b_s(".base = "); cg_b_str(cg_top(flstk)); cg_b_s(";\n");
        cg_b_ind(); cg_b_str(fl); cg_b_s(".len = 0;\n");
    }
}

recursive fn cg_init_global_value(vid: u32, init_nid: u32) {
    let vd = g_tc_vars[vid as i64];
    let in_n = g_ast_nodes[init_nid as i64];
    if cg_is_root(vd.type_id) {
        let si = g_tc_nsym[init_nid as i64];
        let st = g_ast_structs[g_tc_sinsts[si as i64].st_id as i64];
        var ci: u32 = 0;
        while ci < vd.comps_len {
            let c = g_tc_var_ids[(vd.comps_off + ci) as i64];
            if c == NO_ID { ci += 1; continue; }
            let cvd = g_tc_vars[c as i64];
            let fidx = cvd.comp_field as u32;
            let fini = cg_structlit_init_for(init_nid, st.fields_off, st.fields_len, fidx);
            cg_init_global_value(c, fini);
            let ref_s = if g_ast_types[cvd.type_id as i64].kind == TY_REF {
                cg_cat_ss("&", cg_var_loc(c).s)
            } else {
                cg_gen_ref_val_of_var(c, in_n.fileidx, in_n.line)
            };
            cg_b_ind();
            cg_b_str(g_cg_gnames[vid as i64]);
            cg_b_c('.');
            cg_b_str(cg_sanitize_ast(g_ast_fields[(st.fields_off + fidx) as i64].name));
            cg_b_s(" = ");
            cg_b_str(ref_s);
            cg_b_s(";\n");
            ci += 1;
        }
    } else if cg_is_resz(vd.type_id) {
        cg_init_global_stack(vid);
        cg_gen_construct(init_nid, g_cg_gstks[vid as i64], vd.type_id, cg_global_len_lv(vid));
    } else if cg_is_bytes_t(vd.type_id) {
        cg_init_global_stack(vid);
        cg_gen_construct(init_nid, g_cg_gstks[vid as i64], vd.type_id, CgStr {});
    } else if cg_pref_var(vid) {
        let pv = cg_gen_pref_val(init_nid);
        cg_b_ind(); cg_b_str(g_cg_gnames[vid as i64]); cg_b_s(" = "); cg_b_str(pv); cg_b_s(";\n");
    } else if tc_is_rel_ref(vd.type_id) {
        let rv = cg_gen_x(init_nid);
        cg_emit_rel_store_at(cg_cat_ss("(uint8_t *)&", g_cg_gnames[vid as i64]),
                             vd.type_id, rv, in_n.fileidx, in_n.line, true, cg_rel_value(init_nid));
    } else {
        cg_gen_any(init_nid, CgDst { k: DK_LVALUE, s: g_cg_gnames[vid as i64], t: vd.type_id });
    }
}

fn cg_emit_global_init() {
    g_cg_curspec = NO_ID;
    cg_reset_fn_all();
    g_cg_spexpr = cg_str_add("0");
    cg_push_sc(CG_SC_FN);
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let g = g_prog_globals[gi];
        let gn = g_ast_nodes[g as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        if vd.inits_len == 0 { gi += 1; continue; }
        cg_push_sc(CG_SC_STMT);
        let dcnt = bce_vardecl_def_count(g);
        var i: u32 = 0;
        while i < dcnt {
            let d = bce_vardecl_def_at(g, i);
            if g_cg_gstatic[d as i64] != NO_ID {
                if g_cg_opts.debuglines {
                    let cn, _ = cg_debug_global_cname(d);
                    if cn.len > 0 {
                        let keep = cg_t();
                        cg_b_ind(); cg_b_s("const void *volatile "); cg_b_str(keep);
                        cg_b_s(" = (const void *)&"); cg_b_str(cn);
                        cg_b_s("; (void)"); cg_b_str(keep); cg_b_s(";\n");
                    }
                }
                i += 1;
                continue;
            }
            cg_emit_line(gn.fileidx, gn.line);
            cg_init_global_value(d, g_ast_node_ids[(vd.inits_off + i) as i64]);
            i += 1;
        }
        if g_cg_termjump {
            let top_sc = g_cg_cscopes.len - 1;
            let sb = g_cg_cscopes[top_sc].saves_base as i64;
            if g_cg_scope_saves.len > sb { g_cg_scope_saves.pop_n(g_cg_scope_saves.len - sb); }
        }
        cg_pop_sc();
        g_cg_termjump = false;
        gi += 1;
    }
    cg_emit_exit_restores(0, false, false);
    g_cg_cscopes.clear();
    g_cg_scope_saves.clear();
    g_cg_scope_defers.clear();
    let null_slot = cg_stk_slot(NO_ID);
    if g_cg_stkmax > g_cg_stk_own[null_slot] { g_cg_stk_own[null_slot] = g_cg_stkmax; }
    g_cg_e_buf1.clear();
    g_cg_e_buf1.append(g_cg_body[..]);
    cg_hoist_aggregate_decls(g_cg_e_buf1, g_cg_e_buf2);
    cg_out_s(g_cg_code, "static void k_init_globals(void) {\n");
    g_cg_code.append(g_cg_e_buf2[..]);
    g_cg_code.append(g_cg_e_buf1[..]);
    cg_out_s(g_cg_code, "}\n");
    cg_out_s(g_cg_code, cg_reset_debug_line());
    cg_out_c(g_cg_code, '\n');
}

fn cg_collect_dl_libs() {
    g_cg_e_dllibs.clear();
    g_cg_e_dl_fi.clear();
    g_cg_e_dl_ln.clear();
    var i: i64 = 0;
    while i < g_cg_usedexterns.len {
        let sp = g_cg_usedexterns[i];
        let sf = g_ast_fns[g_tc_specs[sp as i64].fn_id as i64];
        if sf.dylib.len == 0 { i += 1; continue; }
        let d = cg_dl_spelling(sp);
        var found: i64 = -1;
        var j:     i64 = 0;
        while j < g_cg_e_dllibs.len {
            if cg_same_dylib(g_cg_e_dllibs[j], d) { found = j; break; }
            j += 1;
        }
        if found < 0 {
            g_cg_e_dllibs.push(d);
            g_cg_e_dl_fi.push(sf.fileidx);
            g_cg_e_dl_ln.push(sf.line);
        } else if sf.fileidx < g_cg_e_dl_fi[found] ||
                  (sf.fileidx == g_cg_e_dl_fi[found] && sf.line < g_cg_e_dl_ln[found]) {
            g_cg_e_dl_fi[found] = sf.fileidx;
            g_cg_e_dl_ln[found] = sf.line;
        }
        i += 1;
    }
    // Stable insertion sort by (fileidx, line)
    var k: i64 = 1;
    while k < g_cg_e_dllibs.len {
        let kd = g_cg_e_dllibs[k];
        let kf = g_cg_e_dl_fi[k];
        let kl = g_cg_e_dl_ln[k];
        var j = k - 1;
        while j >= 0 && (g_cg_e_dl_fi[j] > kf || (g_cg_e_dl_fi[j] == kf && g_cg_e_dl_ln[j] > kl)) {
            g_cg_e_dllibs[j + 1] = g_cg_e_dllibs[j];
            g_cg_e_dl_fi[j + 1] = g_cg_e_dl_fi[j];
            g_cg_e_dl_ln[j + 1] = g_cg_e_dl_ln[j];
            j -= 1;
        }
        g_cg_e_dllibs[j + 1] = kd;
        g_cg_e_dl_fi[j + 1] = kf;
        g_cg_e_dl_ln[j + 1] = kl;
        k += 1;
    }
}

fn cg_main_spec() -> u32 {
    let mfn = cg_main_fn();
    if mfn == NO_ID || mfn >= g_tc_fn_specs.len { return NO_ID; }
    var sp = g_tc_fn_specs[mfn as i64];
    var first = NO_ID;
    while sp != NO_ID {
        first = sp;
        sp = g_tc_specs[sp as i64].next_spec;
    }
    if first != NO_ID && g_cg_sinfo[first as i64].live { return first; }
    return NO_ID;
}

fn cg_main_call() -> CgStr {
    let msp = cg_main_spec();
    if msp == NO_ID { return CgStr {}; }
    let mi = g_cg_sinfo[msp as i64];
    let off = cg_str_begin();
    cg_str_push_s("    ");
    cg_str_push_str(mi.cname);
    cg_str_push_c('(');
    if mi.needssp { cg_str_push_c('0'); }
    cg_str_push_s(");\n");
    return cg_str_end(off);
}

fn cg_str_gt(a: CgStr, b: CgStr) -> bool {
    let sa = cg_str(a);
    let sb = cg_str(b);
    let n = if sa.len < sb.len { sa.len } else { sb.len };
    var i: i64 = 0;
    while i < n {
        if sa[i] != sb[i] { return sa[i] > sb[i]; }
        i += 1;
    }
    return sa.len > sb.len;
}

fn cg_sort_cgstrs(arr: CgStr[>..<]&) {
    var i: i64 = 1;
    while i < arr.len {
        let key = arr[i];
        var j = i - 1;
        while j >= 0 && cg_str_gt(arr[j], key) {
            arr[j + 1] = arr[j];
            j -= 1;
        }
        arr[j + 1] = key;
        i += 1;
    }
}

fn cg_emit_program_init() {
    cg_out_s(g_cg_data, "static int k_program_initialized;\nstatic K_TLS int k_entry_state;\n");
    if g_cg_has_raw_export { cg_out_s(g_cg_data, "static K_TLS int k_raw_depth;\n"); }
    cg_bound_stacks();
    cg_main_roots(g_cg_e_u32);
    let mainstacks = cg_program_stacks(g_cg_e_u32[..]);
    var raw_stride: i64 = 0;
    if g_cg_has_raw_export {
        var rfi: i64 = 0;
        while rfi < g_ast_fns.len {
            let rsf = g_ast_fns[rfi];
            if (rsf.flags & FNF_EXPORT) != 0 && (rsf.flags2 & FNF2_EXPORT_RAW) != 0 {
                let rsp = if rfi < g_tc_fn_specs.len { g_tc_fn_specs[rfi] } else { NO_ID };
                if rsp != NO_ID {
                    let rneed = g_cg_stk_need[cg_stk_slot(rsp)];
                    if rneed > raw_stride { raw_stride = rneed; }
                }
            }
            rfi += 1;
        }
    }
    g_cg_raw_mainstacks = mainstacks;
    g_cg_raw_stride = raw_stride;
    let total_stacks = mainstacks + (if g_cg_has_raw_export { raw_stride * 2 } else { 0 });
    let mfn = cg_main_fn();
    let mfi = if mfn != NO_ID { g_ast_fns[mfn as i64].fileidx } else { -1 };
    let mln = if mfn != NO_ID { g_ast_fns[mfn as i64].line } else { 0 };
    cg_check_stack_limit("the main program", total_stacks, mfi, mln);

    var workerregions: i64 = 0;
    cg_worker_entries(g_cg_e_u32);
    var wi: i64 = 0;
    while wi < g_cg_e_u32.len {
        let wsp = g_cg_e_u32[wi];
        let wsf = g_ast_fns[g_tc_specs[wsp as i64].fn_id as i64];
        let wneed = g_cg_stk_need[cg_stk_slot(wsp)];
        let nneed = g_cg_stk_need[cg_stk_slot(NO_ID)];
        let stacks = if wneed > nneed { wneed } else { nneed };
        let what = cg_cat_ss("thread program ", cg_str_from_ast(wsf.qname));
        cg_check_stack_limit(cg_str(what), stacks, wsf.fileidx, wsf.line);
        cg_emit_thread_thunk(wsp, stacks);
        let wr = stacks + g_cg_thunk_regions[wsp as i64];
        if wr > workerregions { workerregions = wr; }
        wi += 1;
    }

    if g_cg_has_raw_export {
        cg_out_s(g_cg_code, "static void k_program_init_inner(int argc, char **argv) {\n    if (k_program_initialized) return;\n");
        if g_cg_opts.sharedlibrary { cg_out_s(g_cg_code, "    k_raw_set_shared_mode();\n"); }
    } else {
        cg_out_s(g_cg_code, "static void k_program_init(int argc, char **argv) {\n    if (k_program_initialized) return;\n");
    }
    if g_cg_opts.sharedlibrary {
        // FreeLibrary does not unregister vectored exception handlers.
        // Register before k_rt_init installs one. Explicit k_exit clears the
        // handle, and a later init reuses this module's single CRT callback.
        cg_out_s(g_cg_code, "#if defined(_WIN32) && !defined(K_SEPARATE_RUNTIME)\n");
        cg_out_s(g_cg_code, "    static int k_fault_cleanup_registered;\n    if (!k_fault_cleanup_registered) {\n");
        cg_out_s(g_cg_code, "        if (atexit(k_fault_uninstall) != 0) k_panic(\"cannot register DLL fault cleanup\");\n");
        cg_out_s(g_cg_code, "        k_fault_cleanup_registered = 1;\n    }\n#endif\n");
    }
    cg_out_s(g_cg_code, "    k_rt_init(argc, argv, ");
    cg_out_i64(g_cg_code, total_stacks);
    cg_out_s(g_cg_code, ", ");
    cg_out_i64(g_cg_code, total_stacks + g_cg_global_regions);
    cg_out_s(g_cg_code, ", ");
    cg_out_i64(g_cg_code, workerregions);
    cg_out_s(g_cg_code, ");\n");

    cg_collect_dl_libs();
    var ei: i64 = 0;
    while ei < g_cg_usedexterns.len {
        if g_ast_fns[g_tc_specs[g_cg_usedexterns[ei] as i64].fn_id as i64].dylib.len > 0 {
            g_cg_dlbinds += 1;
        }
        ei += 1;
    }
    if g_cg_e_dllibs.len > 0 {
        cg_out_s(g_cg_code, "    k_dl_bind(k_dllibs, ");
        cg_out_i64(g_cg_code, g_cg_e_dllibs.len);
        cg_out_s(g_cg_code, ", k_dlbinds, ");
        cg_out_u64(g_cg_code, g_cg_dlbinds);
        cg_out_s(g_cg_code, ");\n");
    }

    g_cg_e_qnames.clear();
    var qi: i64 = 0;
    while qi < g_cg_queues_tbl.len {
        let sl = g_cg_queues_tbl[qi];
        if sl.hash != 0 { g_cg_e_qnames.push(g_cg_str_vals[sl.val as i64]); }
        qi += 1;
    }
    cg_sort_cgstrs(g_cg_e_qnames);
    qi = 0;
    while qi < g_cg_e_qnames.len {
        cg_out_s(g_cg_code, "    k_qinit(&");
        cg_out_str(g_cg_code, g_cg_e_qnames[qi]);
        cg_out_s(g_cg_code, ");\n");
        qi += 1;
    }
    cg_out_s(g_cg_code, "    k_entry_state = 2;\n    k_gl = &k_globals_main;\n    k_init_globals();\n    k_program_initialized = 1;\n}\n\n");

    if g_cg_has_raw_export {
        cg_out_s(g_cg_code, "static void k_program_init(int argc, char **argv) {\n    k_raw_once_lock();\n    k_program_init_inner(argc, argv);\n    k_raw_once_unlock();\n}\n\n");
        cg_out_s(g_cg_code, "static void k_raw_thread_cleanup(void) {\n    free(k_stks);\n    k_stks = NULL;\n    k_nstks = 0;\n    k_raw_detach_foreign();\n}\n\n");
        cg_out_s(g_cg_code, "static void k_raw_enter(void) {\n    k_raw_once_lock();\n    if (!k_program_initialized) {\n        k_program_init_inner(0, NULL);\n");
        cg_out_str(g_cg_code, cg_main_call());
        cg_out_s(g_cg_code, "        k_entry_state = 1;\n    }\n    k_raw_once_unlock();\n    if (!k_stks) {\n        k_raw_attach_foreign(");
        cg_out_i64(g_cg_code, total_stacks + g_cg_global_regions);
        cg_out_s(g_cg_code, ", k_raw_thread_cleanup);\n        k_stack_block(");
        cg_out_i64(g_cg_code, total_stacks);
        cg_out_s(g_cg_code, ");\n        k_gl = &k_globals_main;\n        k_entry_state = 1;\n    }\n}\n\n");
    }

    if g_cg_opts.library {
        let hostexport = if g_cg_opts.sharedlibrary {
            "#ifdef _WIN32\n__declspec(dllexport)\n#elif defined(__GNUC__) || defined(__clang__)\n__attribute__((visibility(\"default\")))\n#endif\n"
        } else { "" };
        cg_out_s(g_cg_code, hostexport);
        cg_out_s(g_cg_code, "void k_init(int argc, char **argv) {\n    if (k_program_initialized) return;\n    k_program_init(argc, argv);\n");
        cg_out_str(g_cg_code, cg_main_call());
        cg_out_s(g_cg_code, "    k_entry_state = 1;\n}\n\n");
        cg_out_s(g_cg_code, hostexport);
        cg_out_s(g_cg_code, "void k_exit(void) {\n    if (!k_program_initialized) return;\n    k_entry_state = 0;\n    k_rt_stop();\n    free(k_stks);\n    k_stks = NULL;\n    k_nstks = 0;\n");
        qi = 0;
        while qi < g_cg_e_qnames.len {
            cg_out_s(g_cg_code, "    k_qfree(&");
            cg_out_str(g_cg_code, g_cg_e_qnames[qi]);
            cg_out_s(g_cg_code, ");\n");
            qi += 1;
        }
        cg_out_s(g_cg_code, "    k_program_initialized = 0;\n}\n\n");
    }
}

fn cg_emit_exports() {
    let hostexport = if g_cg_opts.sharedlibrary {
        "#ifdef _WIN32\n__declspec(dllexport)\n#elif defined(__GNUC__) || defined(__clang__)\n__attribute__((visibility(\"default\")))\n#endif\n"
    } else { "" };
    var refusal = false;
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        if (sf.flags & FNF_EXPORT) == 0 { fi += 1; continue; }
        let is_raw = (sf.flags2 & FNF2_EXPORT_RAW) != 0;
        let sp_id = if fi < g_tc_fn_specs.len { g_tc_fn_specs[fi] } else { NO_ID };
        if sp_id == NO_ID || g_tc_specs[sp_id as i64].next_spec != NO_ID || !g_cg_sinfo[sp_id as i64].live {
            let msg = cg_cat_s_str_s("export fn ", cg_str_from_ast(sf.name), " has no emitted specialization");
            cg_fail(sf.fileidx, sf.line, cg_str(msg));
            fi += 1;
            continue;
        }
        let sp = g_tc_specs[sp_id as i64];
        let si = g_cg_sinfo[sp_id as i64];
        let returnslice = sp.rets_len > 0 && g_ast_types[g_tc_type_ids[sp.rets_off as i64] as i64].kind == TY_SLICE;

        let p_mark = cg_nest_mark();
        g_cg_e_str.clear();
        var i: u32 = 0;
        while i < sp.argtypes_len {
            let pt = g_tc_type_ids[(sp.argtypes_off + i) as i64];
            let arg = cg_unique(cg_cat_si("k_export_arg", i));
            if i > 0 { cg_nest_s(", "); }
            let readonly_byte = cg_const_byte_ref(pt);
            if readonly_byte { cg_nest_s("const uint8_t *"); }
            else { cg_nest_str(cg_ct(pt, true)); }
            cg_nest_c(' ');
            cg_nest_str(arg);
            if readonly_byte {
                // K type checking enforces the const contract inside the function.
                g_cg_e_str.push(cg_cat_ss("(uint8_t *)", arg));
            } else if cg_ptr_abi(pt) { g_cg_e_str.push(cg_cat_ss("&", arg)); }
            else { cg_push_arg(g_cg_e_str, pt, cg_is_pool_param(sp_id, i), arg); }
            i += 1;
        }
        let outres = if sp.rets_len > 0 && !returnslice && si.cret != 0 { cg_unique_s("k_export_result") }
                     else { CgStr {} };
        if outres.len > 0 { g_cg_e_str.push(cg_cat_ss("&", outres)); }
        let outlen = cg_unique_s("k_export_len");
        if returnslice {
            if g_cg_nest.len > p_mark { cg_nest_s(", "); }
            cg_nest_s("k_i64 *");
            cg_nest_str(outlen);
        }
        let params = if g_cg_nest.len == p_mark { cg_str_add("void") } else { cg_nest_to_str(p_mark) };

        let a_mark = cg_nest_mark();
        var ai: i64 = 0;
        while ai < g_cg_e_str.len {
            if ai > 0 { cg_nest_s(", "); }
            cg_nest_str(g_cg_e_str[ai]);
            ai += 1;
        }
        if si.needssp {
            if g_cg_nest.len > a_mark { cg_nest_s(", "); }
            if is_raw { cg_nest_s("k_raw_sp"); } else { cg_nest_c('0'); }
        }
        let args = cg_nest_to_str(a_mark);

        let ret = if sp.rets_len == 0 { cg_str_add("void") }
                  else if returnslice { cg_str_add("const uint8_t *") }
                  else { cg_ct(g_tc_type_ids[sp.rets_off as i64], true) };

        cg_out_str(g_cg_exportprotos, ret);
        cg_out_c(g_cg_exportprotos, ' ');
        cg_out_ast(g_cg_exportprotos, sf.cname);
        cg_out_c(g_cg_exportprotos, '(');
        cg_out_str(g_cg_exportprotos, params);
        cg_out_s(g_cg_exportprotos, ");\n");
        if g_cg_has_cfnptr {
            cg_out_s(g_cg_protos, hostexport);
            cg_out_str(g_cg_protos, ret);
            cg_out_c(g_cg_protos, ' ');
            cg_out_ast(g_cg_protos, sf.cname);
            cg_out_c(g_cg_protos, '(');
            cg_out_str(g_cg_protos, params);
            cg_out_s(g_cg_protos, ");\n");
        }

        if !is_raw && !refusal {
            refusal = true;
            cg_out_s(g_cg_code, "static K_NORETURN void k_export_refused(const char *reentered) {\n    if (!k_program_initialized)\n        k_panic(\"k_init must be called before exported functions\");\n    if (!k_entry_state)\n        k_panic(\"exported functions must be called on the thread the program started on (k_init's)\");\n    k_panic(reentered);\n}\n\n");
        }
        cg_out_s(g_cg_code, hostexport);
        cg_out_str(g_cg_code, ret);
        cg_out_c(g_cg_code, ' ');
        cg_out_ast(g_cg_code, sf.cname);
        cg_out_c(g_cg_code, '(');
        cg_out_str(g_cg_code, params);
        if is_raw {
            cg_out_s(g_cg_code, ") {\n    if (!k_stks) k_raw_enter();\n    int k_raw_prev = k_entry_state;\n");
            if si.needssp {
                cg_out_s(g_cg_code, "    int k_raw_re = (k_raw_prev == 2);\n    int64_t k_raw_sp = 0;\n    if (k_raw_re) {\n        if (k_raw_depth >= 2) k_panic(\"export raw fn re-entry depth exceeded\");\n        k_raw_sp = ");
                cg_out_i64(g_cg_code, g_cg_raw_mainstacks);
                cg_out_s(g_cg_code, " + (int64_t)k_raw_depth * ");
                cg_out_i64(g_cg_code, g_cg_raw_stride);
                cg_out_s(g_cg_code, ";\n        k_raw_depth++;\n    }\n");
            }
            cg_out_s(g_cg_code, "    k_entry_state = 2;\n");
        } else {
            cg_out_s(g_cg_code, ") {\n    if (k_entry_state != 1)\n        k_export_refused(\"export fn ");
            cg_out_ast(g_cg_code, sf.name);
            cg_out_s(g_cg_code, " was called by C that K code called, before it returned; only a C host may call an export, between its calls into K\");\n    k_entry_state = 2;\n");
        }
        let restore_state = if is_raw {
            if si.needssp { "    if (k_raw_re) k_raw_depth--;\n    k_entry_state = k_raw_prev;\n" }
            else { "    k_entry_state = k_raw_prev;\n" }
        } else {
            "    k_entry_state = 1;\n"
        };
        if returnslice {
            let val = cg_unique_s("k_export_result");
            cg_out_s(g_cg_code, "    if (!"); cg_out_str(g_cg_code, outlen);
            cg_out_s(g_cg_code, ") k_panic(\"exported slice length pointer is null\");\n    ");
            cg_out_str(g_cg_code, cg_ct(g_tc_type_ids[sp.rets_off as i64], true));
            cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, val);
            cg_out_s(g_cg_code, " = "); cg_out_str(g_cg_code, si.cname);
            cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, args);
            cg_out_s(g_cg_code, ");\n");
            cg_out_s(g_cg_code, restore_state);
            cg_out_s(g_cg_code, "    *"); cg_out_str(g_cg_code, outlen);
            cg_out_s(g_cg_code, " = "); cg_out_str(g_cg_code, val);
            cg_out_s(g_cg_code, ".len;\n    return (const uint8_t *)"); cg_out_str(g_cg_code, val);
            cg_out_s(g_cg_code, ".data;\n");
        } else if sp.rets_len == 0 {
            cg_out_s(g_cg_code, "    "); cg_out_str(g_cg_code, si.cname);
            cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, args);
            cg_out_s(g_cg_code, ");\n");
            cg_out_s(g_cg_code, restore_state);
        } else if outres.len > 0 {
            cg_out_s(g_cg_code, "    "); cg_out_str(g_cg_code, cg_ct(g_tc_type_ids[sp.rets_off as i64], true));
            cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, outres);
            cg_out_s(g_cg_code, ";\n    "); cg_out_str(g_cg_code, si.cname);
            cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, args);
            cg_out_s(g_cg_code, ");\n");
            cg_out_s(g_cg_code, restore_state);
            cg_out_s(g_cg_code, "    return "); cg_out_str(g_cg_code, outres);
            cg_out_s(g_cg_code, ";\n");
        } else {
            let val = cg_unique_s("k_export_result");
            cg_out_s(g_cg_code, "    "); cg_out_str(g_cg_code, cg_ct(g_tc_type_ids[sp.rets_off as i64], true));
            cg_out_c(g_cg_code, ' '); cg_out_str(g_cg_code, val);
            cg_out_s(g_cg_code, " = "); cg_out_str(g_cg_code, si.cname);
            cg_out_c(g_cg_code, '('); cg_out_str(g_cg_code, args);
            cg_out_s(g_cg_code, ");\n");
            cg_out_s(g_cg_code, restore_state);
            cg_out_s(g_cg_code, "    return "); cg_out_str(g_cg_code, val);
            cg_out_s(g_cg_code, ";\n");
        }
        cg_out_s(g_cg_code, "}\n\n");
        fi += 1;
    }
}

fn cg_build_export_header() {
    g_cg_header_out.clear();
    cg_out_s(g_cg_header_out, "#pragma once\n#include <stdint.h>\n#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)\n#define K_ALIGN1 __attribute__((aligned(1)))\n#else\n#define K_ALIGN1\n#endif\ntypedef int16_t k_i16 K_ALIGN1;\ntypedef int32_t k_i32 K_ALIGN1;\ntypedef int64_t k_i64 K_ALIGN1;\ntypedef uint16_t k_u16 K_ALIGN1;\ntypedef uint32_t k_u32 K_ALIGN1;\ntypedef uint64_t k_u64 K_ALIGN1;\ntypedef float k_f32 K_ALIGN1;\ntypedef double k_f64 K_ALIGN1;\ntypedef struct k_stack k_stack;\n#pragma pack(push, 1)\n");
    g_cg_header_out.append(g_cg_tdecls[..]);
    cg_out_s(g_cg_header_out, "#pragma pack(pop)\n\n#ifdef __cplusplus\nextern \"C\" {\n#endif\nvoid k_init(int argc, char **argv);\nvoid k_exit(void);\n");
    g_cg_header_out.append(g_cg_exportprotos[..]);
    cg_out_s(g_cg_header_out, "#ifdef __cplusplus\n}\n#endif\n");
}

fn cg_emit_main() {
    cg_out_s(g_cg_code, "int main(int argc, char **argv) {\n    k_program_init(argc, argv);\n");
    cg_out_str(g_cg_code, cg_main_call());
    cg_out_s(g_cg_code, "    k_rt_stats();\n    return 0;\n}\n");
}

// ============================================================================
// Part 4: Debug Layout Map & Natvis XML (`src/codegen_debugmap.h`)
// ============================================================================

recursive fn cg_register_debug_type(tid: u32) -> CgStr {
    if tid == NO_ID { return CgStr {}; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_VOID || t.kind == TY_FN { return CgStr {}; }
    let key = cg_mangle(tid);
    if cg_sset_has_str(g_cg_dbg_types_tbl[..], key) { return key; }
    let idx = g_cg_dbg_type_order.len as u32;
    let _ = cg_smap_put(g_cg_dbg_types_tbl, g_cg_dbg_types_cnt, key, idx);
    g_cg_dbg_type_order.push(tid);
    g_cg_dbg_type_keys.push(key);
    if t.kind == TY_SLICE || t.kind == TY_ARRAY || t.kind == TY_REF {
        let _ = cg_register_debug_type(t.sub);
    } else if t.kind == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        if st.callable_arity < 0 {
            var i: u32 = 0;
            while i < st.fields_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if !g_ast_fields[(st.fields_off + i) as i64].is_pad && ft != NO_ID {
                    let _ = cg_register_debug_type(ft);
                }
                i += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ein = g_tc_einsts[cg_ei_of(tid) as i64];
        let en = g_ast_enums[ein.en_id as i64];
        var vi: u32 = 0;
        while vi < en.vars_len {
            let ev = g_ast_variants[(en.vars_off + vi) as i64];
            let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < ev.fields_len {
                let ft = g_tc_type_ids[(vr.ftypes_off + fi) as i64];
                if !g_ast_fields[(ev.fields_off + fi) as i64].is_pad && ft != NO_ID {
                    let _ = cg_register_debug_type(ft);
                }
                fi += 1;
            }
            vi += 1;
        }
    } else if t.kind == TY_VARIANT {
        let ein = g_tc_einsts[cg_ei_var(tid) as i64];
        let en = g_ast_enums[ein.en_id as i64];
        let vi = t.variant_idx;
        let ev = g_ast_variants[(en.vars_off + vi) as i64];
        let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
        var fi: u32 = 0;
        while fi < ev.fields_len {
            let ft = g_tc_type_ids[(vr.ftypes_off + fi) as i64];
            if !g_ast_fields[(ev.fields_off + fi) as i64].is_pad && ft != NO_ID {
                let _ = cg_register_debug_type(ft);
            }
            fi += 1;
        }
    }
    return key;
}

fn cg_debug_global_cname(vid: u32) -> CgStr, CgStr {
    if vid == NO_ID || vid >= g_cg_gnames.len { return CgStr {}, CgStr {}; }
    let g = g_cg_gnames[vid as i64];
    if g.len == 0 { return CgStr {}, CgStr {}; }
    let gs = cg_str(g);
    if sh_starts_with(gs, "K_GL->") {
        return cg_str_add(gs[6..gs.len]), cg_str_add("global_block");
    }
    var amp: i64 = -1;
    var i = gs.len - 1;
    while i >= 0 {
        if gs[i] == '&' { amp = i; break; }
        i -= 1;
    }
    if amp >= 0 && gs[gs.len - 1] == ')' {
        return cg_str_add(gs[(amp + 1)..(gs.len - 1)]), cg_str_add("static");
    }
    return g, cg_str_add("static");
}

fn cg_dbg_add_var(vid: u32, decl_line: u32, end_line: u32, param: bool, captured: bool, for_binder: bool) {
    if vid == NO_ID { return; }
    let vd = g_tc_vars[vid as i64];
    if vd.type_id == NO_ID || vd.comp_owner != NO_ID || vd.name.len == 0 { return; }
    let nm = ast_str(vd.name);
    if sh_find_byte(nm, 0, '#') >= 0 { return; }
    while g_cg_dbg_rec_mark.len < g_tc_vars.len { g_cg_dbg_rec_mark.push(0); }
    if g_cg_dbg_rec_mark[vid as i64] == g_cg_dbg_rec_ep { return; }
    g_cg_dbg_rec_mark[vid as i64] = g_cg_dbg_rec_ep;

    var loc = CgDbgLocal {
        kname:     cg_str_from_ast(vd.name),
        decl_line: decl_line, end_line: end_line,
        param:     param, captured: captured, for_binder: for_binder,
    };

    if g_cg_refalias_ep[vid as i64] == g_cg_fn_ep {
        if g_cg_aliaspath[vid as i64] != NO_ID { return; }
        var target = g_cg_refalias[vid as i64];
        while target != NO_ID && g_cg_refalias_ep[target as i64] == g_cg_fn_ep && g_cg_aliaspath[target as i64] == NO_ID {
            target = g_cg_refalias[target as i64];
        }
        if target == NO_ID || g_tc_vars[target as i64].type_id == NO_ID { return; }
        let tvd = g_tc_vars[target as i64];
        if (tvd.flags & VF_ISGLOBAL) != 0 {
            let gn, gst = cg_debug_global_cname(target);
            if gn.len == 0 { return; }
            loc.alias_global = gn;
            loc.alias_global_storage = gst;
            loc.direct_pointee = g_ast_types[vd.type_id as i64].kind == TY_REF &&
                                 g_ast_types[tvd.type_id as i64].kind != TY_REF;
        } else if g_cg_vname_ep[target as i64] == g_cg_fn_ep {
            let raw = g_cg_vname[target as i64];
            let rs = cg_str(raw);
            if rs.len >= 3 && rs[0] == '(' && rs[1] == '*' && rs[rs.len - 1] == ')' {
                loc.cname = cg_str_add(rs[2..(rs.len - 1)]);
                loc.indirect = true;
            } else {
                loc.cname = raw;
                loc.indirect = g_cg_fvptr_ep[target as i64] == g_cg_fn_ep;
            }
            loc.direct_pointee = g_ast_types[vd.type_id as i64].kind == TY_REF &&
                                 g_ast_types[tvd.type_id as i64].kind != TY_REF;
        } else {
            return;
        }
    } else if g_cg_vname_ep[vid as i64] == g_cg_fn_ep {
        let raw = g_cg_vname[vid as i64];
        let rs = cg_str(raw);
        if rs.len >= 3 && rs[0] == '(' && rs[1] == '*' && rs[rs.len - 1] == ')' {
            loc.cname = cg_str_add(rs[2..(rs.len - 1)]);
            loc.indirect = true;
        } else {
            loc.cname = raw;
            loc.indirect = g_cg_fvptr_ep[vid as i64] == g_cg_fn_ep;
        }
        if g_cg_splitroot[vid as i64] != 0 { loc.direct_pointee = true; }
    } else {
        return;
    }

    loc.type_key = cg_register_debug_type(vd.type_id);
    if loc.type_key.len == 0 { return; }
    if loc.direct_pointee && g_ast_types[vd.type_id as i64].kind == TY_REF {
        let _ = cg_register_debug_type(g_ast_types[vd.type_id as i64].sub);
    }
    g_cg_dbg_locals.push(loc);
}

recursive fn cg_dbg_walk_body(nid: u32, cur_end: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        let bend = if n.end_line > 0 { n.end_line } else { cur_end };
        var i: u32 = 0;
        while i < n.b { cg_dbg_walk_body(g_ast_node_ids[(n.a + i) as i64], bend); i += 1; }
        cg_dbg_walk_body(n.c, bend);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if (n.flags & (NF_FLAG4 | NF_FLAG5)) == 0 {
            let dcnt = bce_vardecl_def_count(nid);
            var i: u32 = 0;
            while i < dcnt {
                let d = bce_vardecl_def_at(nid, i);
                if d != NO_ID {
                    let dl = if g_tc_vars[d as i64].line > 0 { g_tc_vars[d as i64].line } else { n.line };
                    cg_dbg_add_var(d, dl, cur_end, false, false, false);
                }
                i += 1;
            }
        }
        var i: u32 = 0;
        while i < vd.inits_len { cg_dbg_walk_body(g_ast_node_ids[(vd.inits_off + i) as i64], cur_end); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let fend = if fd.body != NO_ID && g_ast_nodes[fd.body as i64].end_line > 0 {
            g_ast_nodes[fd.body as i64].end_line
        } else { cur_end };
        let vdef = g_tc_nsym[nid as i64];
        if vdef != NO_ID { cg_dbg_add_var(vdef, n.line, fend, false, false, true); }
        let idxdef = g_tc_for_idx[n.b as i64];
        if idxdef != NO_ID { cg_dbg_add_var(idxdef, n.line, fend, false, false, true); }
        cg_dbg_walk_body(fd.iter, cur_end);
        cg_dbg_walk_body(fd.body, fend);
        return;
    }
    if k == NK_MATCHEXPR {
        cg_dbg_walk_body(n.a, cur_end);
        var i: u32 = 0;
        while i < n.c {
            let ai = n.b + i;
            let arm = g_ast_arms[ai as i64];
            let aend = if arm.body != NO_ID && g_ast_nodes[arm.body as i64].end_line > 0 {
                g_ast_nodes[arm.body as i64].end_line
            } else { cur_end };
            let bnd = g_tc_arm_binder[ai as i64];
            if bnd != NO_ID {
                let bl = if g_tc_vars[bnd as i64].line > 0 { g_tc_vars[bnd as i64].line } else { n.line };
                cg_dbg_add_var(bnd, bl, aend, false, false, true);
            }
            cg_dbg_walk_body(arm.body, aend);
            i += 1;
        }
        return;
    }
    if k == NK_INLINEBLOCK { cg_dbg_walk_body(n.c, cur_end); return; }
    if k == NK_CALL {
        cg_dbg_walk_body(n.a, cur_end);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { cg_dbg_walk_body(g_ast_node_ids[(cd.args_off + i) as i64], cur_end); i += 1; }
        if cd.trailing != NO_ID { cg_dbg_walk_body(cd.trailing, cur_end); }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { cg_dbg_walk_body(g_ast_node_ids[(n.a + i) as i64], cur_end); i += 1; }
        return;
    }
    if k == NK_IFEXPR { cg_dbg_walk_body(n.a, cur_end); cg_dbg_walk_body(n.b, cur_end); cg_dbg_walk_body(n.c, cur_end); return; }
    if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        cg_dbg_walk_body(n.a, cur_end); cg_dbg_walk_body(n.b, cur_end); return;
    }
    if k == NK_SLICEEXPR { cg_dbg_walk_body(n.a, cur_end); cg_dbg_walk_body(n.b, cur_end); cg_dbg_walk_body(n.c, cur_end); return; }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_INCDEC || k == NK_BREAK || k == NK_UNARY || k == NK_ASCAST || k == NK_DOT || k == NK_DEFER {
        cg_dbg_walk_body(n.a, cur_end); return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { cg_dbg_walk_body(n.c, cur_end); }
        else if (n.flags & NF_FLAG0) != 0 { cg_dbg_walk_body(n.a, cur_end); cg_dbg_walk_body(n.b, cur_end); }
        else {
            var i: u32 = 0;
            while i < n.b { cg_dbg_walk_body(g_ast_node_ids[(n.a + i) as i64], cur_end); i += 1; }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { cg_dbg_walk_body(g_ast_inits[(sl.inits_off + i) as i64].val, cur_end); i += 1; }
        cg_dbg_walk_body(sl.spread, cur_end);
        return;
    }
}

fn cg_record_debug_function(sp_id: u32, cname: CgStr) {
    if !g_cg_opts.debuglines || sp_id == NO_ID { return; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags & FNF_EXTERN) != 0 { return; }
    if sf.fileidx < 0 || sf.fileidx >= g_prog_files.len { return; }
    let path = cg_debug_file_path(sf.fileidx);
    if path.len == 0 { return; }

    var kname = CgStr {};
    if (sf.flags & FNF_ASYNC_MAIN) != 0 {
        kname = cg_str_add("main");
    } else if (sf.flags & FNF_NESTED) != 0 && sf.outer_fn != NO_ID {
        let off = cg_str_begin();
        cg_str_push_ast(g_ast_fns[sf.outer_fn as i64].qname);
        cg_str_push_s("::");
        cg_str_push_ast(sf.name);
        kname = cg_str_end(off);
    } else {
        kname = cg_str_from_ast(sf.qname);
    }
    let fn_line = sf.line;
    let fn_end = if sf.end_line > 0 { sf.end_line }
                 else if sp.body != NO_ID && g_ast_nodes[sp.body as i64].end_line > 0 { g_ast_nodes[sp.body as i64].end_line }
                 else { fn_line };

    g_cg_dbg_rec_ep += 1;
    let loff = g_cg_dbg_locals.len as u32;
    var pi: u32 = 0;
    while pi < sp.params_len {
        cg_dbg_add_var(g_tc_var_ids[(sp.params_off + pi) as i64], fn_line, fn_end, true, false, false);
        pi += 1;
    }
    let info = g_cg_sinfo[sp_id as i64];
    var fvi: u32 = 0;
    while fvi < info.fv_len {
        cg_dbg_add_var(g_cg_sinfo_fvs[(info.fv_off + fvi) as i64], fn_line, fn_end, false, true, false);
        fvi += 1;
    }
    cg_dbg_walk_body(sp.body, fn_end);
    let llen = (g_cg_dbg_locals.len as u32) - loff;
    g_cg_dbg_fns.push(CgDbgFn {
        cname:      cname, kname: kname, file: path, line: fn_line, end_line: fn_end,
        locals_off: loff, locals_len: llen,
    });
}

fn cg_record_debug_globals() {
    if !g_cg_opts.debuglines { return; }
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let g = g_prog_globals[gi];
        let gn = g_ast_nodes[g as i64];
        let dcnt = bce_vardecl_def_count(g);
        var di: u32 = 0;
        while di < dcnt {
            let d = bce_vardecl_def_at(g, di);
            if d == NO_ID { di += 1; continue; }
            let vd = g_tc_vars[d as i64];
            if vd.type_id == NO_ID || vd.name.len == 0 || sh_find_byte(ast_str(vd.name), 0, '#') >= 0 {
                di += 1; continue;
            }
            let cname, storage = cg_debug_global_cname(d);
            if cname.len == 0 { di += 1; continue; }
            let tkey = cg_register_debug_type(vd.type_id);
            if tkey.len == 0 { di += 1; continue; }
            var kname = CgStr {};
            if gn.ns.len == 0 {
                kname = cg_str_from_ast(vd.name);
            } else {
                let off = cg_str_begin();
                cg_str_push_ast(gn.ns); cg_str_push_s("::"); cg_str_push_ast(vd.name);
                kname = cg_str_end(off);
            }
            g_cg_dbg_globals.push(CgDbgGlobal {
                kname: kname, cname: cname, storage: storage, type_key: tkey,
            });
            di += 1;
        }
        gi += 1;
    }
}

// Compact JSON writer helpers for g_cg_debugmap
fn cg_json_hex(n: u8) -> u8 {
    return if n < 10 { '0' + n } else { 'a' + (n - 10) };
}

fn cg_json_str(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    var i: i64 = 0;
    while i < s.len {
        let c = s[i];
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 32 {
            out.append("\\u00");
            out.push(cg_json_hex((c >> 4) & 15));
            out.push(cg_json_hex(c & 15));
        } else {
            out.push(c);
        }
        i += 1;
    }
    out.push('"');
}

fn cg_json_comma(out: u8[>..]&, first: bool&) {
    if !first { out.push(','); }
    first = false;
}

fn cg_json_key(out: u8[>..]&, first: bool&, k: const u8[:]) {
    cg_json_comma(out, first);
    cg_json_str(out, k);
    out.push(':');
}

fn cg_json_kv_s(out: u8[>..]&, first: bool&, k: const u8[:], v: const u8[:]) {
    cg_json_key(out, first, k);
    cg_json_str(out, v);
}

fn cg_json_kv_i64(out: u8[>..]&, first: bool&, k: const u8[:], v: i64) {
    cg_json_key(out, first, k);
    sh_append_i64(out, v);
}

fn cg_json_kv_bool(out: u8[>..]&, first: bool&, k: const u8[:], v: bool) {
    cg_json_key(out, first, k);
    out.append(if v { "true" } else { "false" });
}

fn cg_dbg_emit_fields(out: u8[>..]&, first_parent: bool&, foff: u32, flen: u32, ftypes_off: u32,
                      fixed_layout: bool, frameobj: bool, isroot: bool) {
    cg_json_key(out, first_parent, "fields");
    out.push('[');
    var af = true;
    if isroot {
        var off: i64 = 0;
        var i:   u32 = 0;
        while i < flen {
            let fld = g_ast_fields[(foff + i) as i64];
            let ft = g_tc_type_ids[(ftypes_off + i) as i64];
            if fld.is_pad || ft == NO_ID { i += 1; continue; }
            let fat = cg_is_resz(ft);
            cg_json_comma(out, af);
            out.push('{');
            var f = true;
            cg_json_kv_s(out, f, "name", ast_str(fld.name));
            cg_json_kv_i64(out, f, "offset", off);
            cg_json_kv_s(out, f, "type", cg_str(cg_mangle(ft)));
            cg_json_kv_bool(out, f, "root_ref", true);
            cg_json_kv_bool(out, f, "fat", fat);
            out.push('}');
            off += if fat { g_cg_opts.pointer_bytes * 2 } else { g_cg_opts.pointer_bytes };
            i += 1;
        }
    } else if frameobj {
        var n = flen;
        while n > 0 {
            let ft = g_tc_type_ids[(ftypes_off + n - 1) as i64];
            if ft != NO_ID && cg_is_resz(ft) { n -= 1; } else { break; }
        }
        let lo = cg_layout_fields_slice(foff, n, ftypes_off);
        var i: u32 = 0;
        while i < n {
            let fld = g_ast_fields[(foff + i) as i64];
            let ft = g_tc_type_ids[(ftypes_off + i) as i64];
            if fld.is_pad || ft == NO_ID { i += 1; continue; }
            cg_json_comma(out, af);
            out.push('{');
            var f = true;
            cg_json_kv_s(out, f, "name", ast_str(fld.name));
            cg_json_kv_i64(out, f, "offset", g_cg_lo_offs[(lo.offs_off + i) as i64]);
            cg_json_kv_s(out, f, "type", cg_str(cg_mangle(ft)));
            out.push('}');
            i += 1;
        }
        var tail_off = lo.size;
        i = n;
        while i < flen {
            let fld = g_ast_fields[(foff + i) as i64];
            let ft = g_tc_type_ids[(ftypes_off + i) as i64];
            if fld.is_pad || ft == NO_ID { i += 1; continue; }
            cg_json_comma(out, af);
            out.push('{');
            var f = true;
            cg_json_kv_s(out, f, "name", ast_str(fld.name));
            cg_json_kv_i64(out, f, "offset", tail_off);
            cg_json_kv_s(out, f, "type", cg_str(cg_mangle(ft)));
            out.push('}');
            tail_off += g_cg_opts.pointer_bytes + 8;
            i += 1;
        }
    } else if fixed_layout {
        let lo = cg_layout_fields_slice(foff, flen, ftypes_off);
        var i: u32 = 0;
        while i < flen {
            let fld = g_ast_fields[(foff + i) as i64];
            let ft = g_tc_type_ids[(ftypes_off + i) as i64];
            if fld.is_pad || ft == NO_ID { i += 1; continue; }
            cg_json_comma(out, af);
            out.push('{');
            var f = true;
            cg_json_kv_s(out, f, "name", ast_str(fld.name));
            cg_json_kv_i64(out, f, "offset", g_cg_lo_offs[(lo.offs_off + i) as i64]);
            cg_json_kv_s(out, f, "type", cg_str(cg_mangle(ft)));
            out.push('}');
            i += 1;
        }
    } else {
        var pad_bytes: i64 = 0;
        var i:         u32 = 0;
        while i < flen {
            let fld = g_ast_fields[(foff + i) as i64];
            if fld.is_pad {
                if fld.pad_size > 0 { pad_bytes += fld.pad_size; }
                i += 1; continue;
            }
            let ft = g_tc_type_ids[(ftypes_off + i) as i64];
            if ft == NO_ID { i += 1; continue; }
            cg_json_comma(out, af);
            out.push('{');
            var f = true;
            cg_json_kv_s(out, f, "name", ast_str(fld.name));
            if pad_bytes > 0 { cg_json_kv_i64(out, f, "pad_before", pad_bytes); }
            cg_json_kv_s(out, f, "type", cg_str(cg_mangle(ft)));
            out.push('}');
            pad_bytes = 0;
            i += 1;
        }
    }
    out.push(']');
}

fn cg_emit_natvis() {
    g_cg_natvis.clear();
    g_cg_e_buf1.clear();
    g_cg_nv_seen_tbl.clear(); g_cg_nv_seen_cnt = 0;
    let _ = cg_sset_insert(g_cg_nv_seen_tbl, g_cg_nv_seen_cnt, cg_str_add("k_rhdr"));
    var i: i64 = 0;
    while i < g_cg_dbg_type_order.len {
        let tid = g_cg_dbg_type_order[i];
        let t = g_ast_types[tid as i64];
        if !cg_is_fix(tid) || t.kind == TY_VOID || t.kind == TY_INT || t.kind == TY_FLT ||
           t.kind == TY_BOOL || t.kind == TY_REF {
            i += 1; continue;
        }
        let ct = cg_ct(tid, true);
        if ct.len == 0 || !cg_sset_insert(g_cg_nv_seen_tbl, g_cg_nv_seen_cnt, ct) {
            i += 1; continue;
        }
        if t.kind == TY_SLICE {
            cg_pack_str(g_cg_e_buf1, "S");
            cg_pack_str(g_cg_e_buf1, cg_str(ct));
            cg_pack_str(g_cg_e_buf1, if cg_is_u8(t.sub) { "1" } else { "0" });
            cg_pack_str(g_cg_e_buf1, if cg_is_fix(t.sub) { "1" } else { "0" });
        } else if t.kind == TY_ARRAY {
            if t.akind == AK_FIXED {
                cg_pack_str(g_cg_e_buf1, "F");
                cg_pack_str(g_cg_e_buf1, cg_str(ct));
                cg_pack_str(g_cg_e_buf1, if cg_is_u8(t.sub) { "1" } else { "0" });
                cg_pack_i64(g_cg_e_buf1, cg_arr_size(tid));
            } else if t.akind == AK_LIMITED && cg_arr_size(tid) >= 0 {
                cg_pack_str(g_cg_e_buf1, "L");
                cg_pack_str(g_cg_e_buf1, cg_str(ct));
                cg_pack_str(g_cg_e_buf1, if cg_is_u8(t.sub) { "1" } else { "0" });
            }
        } else if t.kind == TY_STRUCT {
            let inst = g_tc_sinsts[cg_si(tid) as i64];
            let st = g_ast_structs[inst.st_id as i64];
            if !cg_is_fix(tid) || st.callable_arity >= 0 || st.closure_fn != NO_ID || st.task_frame {
                i += 1; continue;
            }
            var fcnt: i64 = 0;
            var fi:   u32 = 0;
            while fi < st.fields_len {
                if !g_ast_fields[(st.fields_off + fi) as i64].is_pad &&
                   g_tc_type_ids[(inst.ftypes_off + fi) as i64] != NO_ID {
                    fcnt += 1;
                }
                fi += 1;
            }
            cg_pack_str(g_cg_e_buf1, "T");
            cg_pack_str(g_cg_e_buf1, cg_str(ct));
            cg_pack_str(g_cg_e_buf1, ast_str(st.name));
            cg_pack_i64(g_cg_e_buf1, fcnt);
            fi = 0;
            while fi < st.fields_len {
                let fld = g_ast_fields[(st.fields_off + fi) as i64];
                if !fld.is_pad && g_tc_type_ids[(inst.ftypes_off + fi) as i64] != NO_ID {
                    cg_pack_str(g_cg_e_buf1, ast_str(fld.name));
                    cg_pack_str(g_cg_e_buf1, cg_str(cg_sanitize_ast(fld.name)));
                }
                fi += 1;
            }
        } else if t.kind == TY_ENUM && (t.flags & TYF_VARMODE) == 0 {
            let ein = g_tc_einsts[cg_ei_of(tid) as i64];
            let en = g_ast_enums[ein.en_id as i64];
            cg_pack_str(g_cg_e_buf1, "E");
            cg_pack_str(g_cg_e_buf1, cg_str(ct));
            cg_pack_i64(g_cg_e_buf1, en.vars_len);
            var vi: u32 = 0;
            while vi < en.vars_len {
                let ev = g_ast_variants[(en.vars_off + vi) as i64];
                let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
                var has_fields = false;
                var fi: u32 = 0;
                while fi < ev.fields_len {
                    if !g_ast_fields[(ev.fields_off + fi) as i64].is_pad &&
                       g_tc_type_ids[(vr.ftypes_off + fi) as i64] != NO_ID {
                        has_fields = true; break;
                    }
                    fi += 1;
                }
                cg_pack_str(g_cg_e_buf1, ast_str(ev.name));
                cg_pack_str(g_cg_e_buf1, if has_fields { "1" } else { "0" });
                if has_fields {
                    cg_pack_str(g_cg_e_buf1, cg_str(cg_cat_ss("u.v_", cg_sanitize_ast(ev.name))));
                } else {
                    cg_pack_str(g_cg_e_buf1, "");
                }
                vi += 1;
            }
        }
        i += 1;
    }
    sh_natvis_emit(g_cg_e_buf1[..], g_cg_natvis);
}

fn cg_build_debug_map() {
    if !g_cg_opts.debuglines { return; }
    g_cg_debugmap.clear();
    g_cg_debugmap.push('{');
    var rf = true;
    cg_json_kv_i64(g_cg_debugmap, rf, "version", 1);
    cg_json_kv_i64(g_cg_debugmap, rf, "pointer_bytes", g_cg_opts.pointer_bytes);

    cg_json_key(g_cg_debugmap, rf, "types");
    g_cg_debugmap.push('{');
    var tf = true;
    var i: i64 = 0;
    while i < g_cg_dbg_type_order.len {
        let tid = g_cg_dbg_type_order[i];
        let key = g_cg_dbg_type_keys[i];
        let t = g_ast_types[tid as i64];
        cg_json_key(g_cg_debugmap, tf, cg_str(key));
        g_cg_debugmap.push('{');
        var f = true;
        cg_json_kv_s(g_cg_debugmap, f, "kname", cg_str(cg_type_dump_str(tid)));
        if t.kind == TY_INT {
            if t.storage == IS_VARINT {
                cg_json_kv_s(g_cg_debugmap, f, "kind", "varint");
                cg_json_kv_bool(g_cg_debugmap, f, "bytes", true);
            } else {
                cg_json_kv_s(g_cg_debugmap, f, "kind", "int");
                cg_json_kv_i64(g_cg_debugmap, f, "bits", cg_int_bits(t.storage));
                cg_json_kv_bool(g_cg_debugmap, f, "signed", !ast_int_is_unsigned(t.storage));
                cg_json_kv_i64(g_cg_debugmap, f, "size", cg_int_size(t.storage));
            }
        } else if t.kind == TY_FLT {
            cg_json_kv_s(g_cg_debugmap, f, "kind", "float");
            cg_json_kv_i64(g_cg_debugmap, f, "bits", if t.storage == FS_F32 { 32 } else { 64 });
            cg_json_kv_i64(g_cg_debugmap, f, "size", if t.storage == FS_F32 { 4 } else { 8 });
        } else if t.kind == TY_BOOL {
            cg_json_kv_s(g_cg_debugmap, f, "kind", "bool");
            cg_json_kv_i64(g_cg_debugmap, f, "size", 1);
        } else if t.kind == TY_SLICE {
            cg_json_kv_s(g_cg_debugmap, f, "kind", "slice");
            cg_json_kv_s(g_cg_debugmap, f, "elem", cg_str(cg_mangle(t.sub)));
            cg_json_kv_bool(g_cg_debugmap, f, "is_u8", cg_is_u8(t.sub));
            cg_json_kv_bool(g_cg_debugmap, f, "elem_bytes", cg_is_bytes_t(t.sub));
            cg_json_kv_i64(g_cg_debugmap, f, "elem_size", if cg_is_fix(t.sub) { cg_fixed_size(t.sub) } else { -1 });
            cg_json_kv_i64(g_cg_debugmap, f, "size", g_cg_opts.pointer_bytes + 8);
        } else if t.kind == TY_ARRAY {
            cg_json_kv_s(g_cg_debugmap, f, "kind", "array");
            cg_json_kv_s(g_cg_debugmap, f, "elem", cg_str(cg_mangle(t.sub)));
            cg_json_kv_bool(g_cg_debugmap, f, "is_u8", cg_is_u8(t.sub));
            cg_json_kv_bool(g_cg_debugmap, f, "elem_bytes", cg_is_bytes_t(t.sub));
            cg_json_kv_i64(g_cg_debugmap, f, "elem_size", if cg_is_fix(t.sub) { cg_fixed_size(t.sub) } else { -1 });
            if t.akind == AK_FIXED {
                cg_json_kv_s(g_cg_debugmap, f, "akind", "fixed");
                cg_json_kv_i64(g_cg_debugmap, f, "count", cg_arr_size(tid));
                cg_json_kv_i64(g_cg_debugmap, f, "size", cg_fixed_size(tid));
            } else if t.akind == AK_LIMITED {
                cg_json_kv_s(g_cg_debugmap, f, "akind", "limited");
                if cg_arr_size(tid) >= 0 {
                    let ls = cg_len_store(tid);
                    cg_json_kv_i64(g_cg_debugmap, f, "cap", cg_arr_size(tid));
                    cg_json_kv_i64(g_cg_debugmap, f, "len_bits", cg_int_bits(ls));
                    cg_json_kv_i64(g_cg_debugmap, f, "data_offset", cg_int_size(ls));
                    cg_json_kv_i64(g_cg_debugmap, f, "size", cg_fixed_size(tid));
                } else {
                    cg_json_kv_bool(g_cg_debugmap, f, "bytes", true);
                }
            } else if t.akind == AK_GROW || t.akind == AK_GROWSHRINK {
                cg_json_kv_s(g_cg_debugmap, f, "akind", "resizable");
                cg_json_kv_i64(g_cg_debugmap, f, "size", g_cg_opts.pointer_bytes + 8);
            } else {
                let ls = cg_len_store(tid);
                cg_json_kv_s(g_cg_debugmap, f, "akind", "var");
                cg_json_kv_bool(g_cg_debugmap, f, "bytes", true);
                cg_json_kv_bool(g_cg_debugmap, f, "len_varint", ls == IS_VARINT);
                if ls != IS_VARINT { cg_json_kv_i64(g_cg_debugmap, f, "len_bits", cg_int_bits(ls)); }
            }
        } else if t.kind == TY_STRUCT {
            let inst = g_tc_sinsts[cg_si(tid) as i64];
            let st = g_ast_structs[inst.st_id as i64];
            if st.callable_arity >= 0 {
                cg_json_kv_s(g_cg_debugmap, f, "kind", "callable");
                cg_json_kv_i64(g_cg_debugmap, f, "size", cg_fixed_size(tid));
            } else {
                cg_json_kv_s(g_cg_debugmap, f, "kind", "struct");
                cg_json_kv_s(g_cg_debugmap, f, "sname", ast_str(st.name));
                let fo = cg_is_frame_obj(tid);
                let rt = cg_is_root(tid);
                let fx = cg_is_fix(tid);
                if fo { cg_json_kv_bool(g_cg_debugmap, f, "frameobj", true); }
                if rt { cg_json_kv_bool(g_cg_debugmap, f, "root", true); }
                if !fx && !fo && !rt { cg_json_kv_bool(g_cg_debugmap, f, "bytes", true); }
                if fx { cg_json_kv_i64(g_cg_debugmap, f, "size", cg_fixed_size(tid)); }
                cg_dbg_emit_fields(g_cg_debugmap, f, st.fields_off, st.fields_len, inst.ftypes_off, fx, fo, rt);
            }
        } else if t.kind == TY_ENUM {
            let ein = g_tc_einsts[cg_ei_of(tid) as i64];
            let en = g_ast_enums[ein.en_id as i64];
            let vm = (t.flags & TYF_VARMODE) != 0;
            cg_json_kv_s(g_cg_debugmap, f, "kind", "enum");
            cg_json_kv_s(g_cg_debugmap, f, "ename", ast_str(en.name));
            cg_json_kv_i64(g_cg_debugmap, f, "tag_size", cg_tag_size(ein.en_id));
            if vm { cg_json_kv_bool(g_cg_debugmap, f, "bytes", true); }
            else { cg_json_kv_i64(g_cg_debugmap, f, "size", cg_fixed_size(tid)); }
            cg_json_key(g_cg_debugmap, f, "variants");
            g_cg_debugmap.push('[');
            var vf = true;
            var vi: u32 = 0;
            while vi < en.vars_len {
                let ev = g_ast_variants[(en.vars_off + vi) as i64];
                let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
                cg_json_comma(g_cg_debugmap, vf);
                g_cg_debugmap.push('{');
                var vff = true;
                cg_json_kv_s(g_cg_debugmap, vff, "name", ast_str(ev.name));
                cg_json_kv_i64(g_cg_debugmap, vff, "tag", vi);
                cg_dbg_emit_fields(g_cg_debugmap, vff, ev.fields_off, ev.fields_len, vr.ftypes_off, !vm, false, false);
                g_cg_debugmap.push('}');
                vi += 1;
            }
            g_cg_debugmap.push(']');
        } else if t.kind == TY_VARIANT {
            let ein = g_tc_einsts[cg_ei_var(tid) as i64];
            let en = g_ast_enums[ein.en_id as i64];
            let vi = t.variant_idx;
            let ev = g_ast_variants[(en.vars_off + vi) as i64];
            let vr = g_tc_vruns[(ein.vft_off + vi) as i64];
            let fx = cg_is_fix(tid);
            cg_json_kv_s(g_cg_debugmap, f, "kind", "struct");
            let off = cg_str_begin();
            cg_str_push_ast(en.name); cg_str_push_c('.'); cg_str_push_ast(ev.name);
            cg_json_kv_s(g_cg_debugmap, f, "sname", cg_str(cg_str_end(off)));
            if fx { cg_json_kv_i64(g_cg_debugmap, f, "size", cg_fixed_size(tid)); }
            else { cg_json_kv_bool(g_cg_debugmap, f, "bytes", true); }
            cg_dbg_emit_fields(g_cg_debugmap, f, ev.fields_off, ev.fields_len, vr.ftypes_off, fx, false, false);
        } else if t.kind == TY_REF {
            cg_json_kv_s(g_cg_debugmap, f, "kind", "ref");
            cg_json_kv_s(g_cg_debugmap, f, "target", cg_str(cg_mangle(t.sub)));
            cg_json_kv_bool(g_cg_debugmap, f, "optional", (t.flags & TYF_OPTIONAL) != 0);
            cg_json_kv_bool(g_cg_debugmap, f, "target_bytes", cg_is_bytes_t(t.sub) && !cg_is_resz(t.sub));
            if t.storage >= 0 {
                if t.storage == IS_VARINT {
                    cg_json_kv_bool(g_cg_debugmap, f, "rel_varint", true);
                    cg_json_kv_bool(g_cg_debugmap, f, "bytes", true);
                } else {
                    cg_json_kv_i64(g_cg_debugmap, f, "rel_bits", cg_int_bits(t.storage));
                    cg_json_kv_i64(g_cg_debugmap, f, "size", cg_int_size(t.storage));
                }
                let pool = if t.detail_id < g_tc_ty_pool.len { g_tc_ty_pool[t.detail_id as i64] } else { NO_ID };
                if pool != NO_ID {
                    let pn, pst = cg_debug_global_cname(pool);
                    cg_json_kv_s(g_cg_debugmap, f, "pool", cg_str(pn));
                    cg_json_kv_s(g_cg_debugmap, f, "pool_storage", cg_str(pst));
                }
            } else {
                let fat = cg_is_resz(t.sub);
                cg_json_kv_bool(g_cg_debugmap, f, "fat", fat);
                cg_json_kv_i64(g_cg_debugmap, f, "size", if fat { g_cg_opts.pointer_bytes * 2 } else { g_cg_opts.pointer_bytes });
            }
        } else {
            cg_json_kv_s(g_cg_debugmap, f, "kind", "opaque");
        }
        g_cg_debugmap.push('}');
        i += 1;
    }
    g_cg_debugmap.push('}');

    cg_json_key(g_cg_debugmap, rf, "functions");
    g_cg_debugmap.push('{');
    var ff = true;
    i = 0;
    while i < g_cg_dbg_fns.len {
        let dfn = g_cg_dbg_fns[i];
        cg_json_key(g_cg_debugmap, ff, cg_str(dfn.cname));
        g_cg_debugmap.push('{');
        var f = true;
        cg_json_kv_s(g_cg_debugmap, f, "kname", cg_str(dfn.kname));
        cg_json_kv_s(g_cg_debugmap, f, "file", cg_str(dfn.file));
        cg_json_kv_i64(g_cg_debugmap, f, "line", dfn.line);
        cg_json_kv_i64(g_cg_debugmap, f, "end", dfn.end_line);
        cg_json_key(g_cg_debugmap, f, "locals");
        g_cg_debugmap.push('[');
        var lf = true;
        var li: u32 = 0;
        while li < dfn.locals_len {
            let loc = g_cg_dbg_locals[(dfn.locals_off + li) as i64];
            cg_json_comma(g_cg_debugmap, lf);
            g_cg_debugmap.push('{');
            var lff = true;
            cg_json_kv_s(g_cg_debugmap, lff, "kname", cg_str(loc.kname));
            if loc.cname.len > 0 { cg_json_kv_s(g_cg_debugmap, lff, "cname", cg_str(loc.cname)); }
            if loc.alias_global.len > 0 {
                cg_json_kv_s(g_cg_debugmap, lff, "alias_global", cg_str(loc.alias_global));
                cg_json_kv_s(g_cg_debugmap, lff, "alias_global_storage", cg_str(loc.alias_global_storage));
            }
            cg_json_kv_s(g_cg_debugmap, lff, "type", cg_str(loc.type_key));
            cg_json_kv_i64(g_cg_debugmap, lff, "decl_line", loc.decl_line);
            cg_json_kv_i64(g_cg_debugmap, lff, "end_line", loc.end_line);
            if loc.param { cg_json_kv_bool(g_cg_debugmap, lff, "param", true); }
            if loc.captured { cg_json_kv_bool(g_cg_debugmap, lff, "captured", true); }
            if loc.indirect { cg_json_kv_bool(g_cg_debugmap, lff, "indirect", true); }
            if loc.direct_pointee { cg_json_kv_bool(g_cg_debugmap, lff, "direct_pointee", true); }
            if loc.for_binder { cg_json_kv_bool(g_cg_debugmap, lff, "for_binder", true); }
            g_cg_debugmap.push('}');
            li += 1;
        }
        g_cg_debugmap.push(']');
        g_cg_debugmap.push('}');
        i += 1;
    }
    g_cg_debugmap.push('}');

    cg_json_key(g_cg_debugmap, rf, "globals");
    g_cg_debugmap.push('[');
    var gf = true;
    i = 0;
    while i < g_cg_dbg_globals.len {
        let dg = g_cg_dbg_globals[i];
        cg_json_comma(g_cg_debugmap, gf);
        g_cg_debugmap.push('{');
        var f = true;
        cg_json_kv_s(g_cg_debugmap, f, "kname", cg_str(dg.kname));
        cg_json_kv_s(g_cg_debugmap, f, "cname", cg_str(dg.cname));
        cg_json_kv_s(g_cg_debugmap, f, "storage", cg_str(dg.storage));
        cg_json_kv_s(g_cg_debugmap, f, "type", cg_str(dg.type_key));
        g_cg_debugmap.push('}');
        i += 1;
    }
    g_cg_debugmap.push(']');
    g_cg_debugmap.push('}');
    cg_emit_natvis();
}

// ============================================================================
// Part 5: Whole-Program C11 Codegen Entry Point (`CodeGen::CodeGen`)
// ============================================================================

fn comp_codegen_program(opts: CgOptions, runtime_ext_text: const u8[:]) -> bool {
    g_cg_opts = opts;
    if g_cg_opts.pointer_bytes <= 0 { g_cg_opts.pointer_bytes = 8; }
    cg_reset();
    cg_body_reset_globals();
    cg_emit_reset_globals();
    g_cg_pkg_dylibs.clear();
    var pdi: i64 = 0;
    while pdi < g_prog_dylibs.len {
        let pd = g_prog_dylibs[pdi];
        g_cg_pkg_dylibs.push(CgDylibSpelling {
            pkg:       pd.pkg,
            name:      cg_str_from_ast(pd.name),
            any:       cg_str_from_ast(pd.any),
            onwindows: cg_str_from_ast(pd.onwindows),
            onmacos:   cg_str_from_ast(pd.onmacos),
            onlinux:   cg_str_from_ast(pd.onlinux),
        });
        pdi += 1;
    }
    g_cg_runtime_ext_text.clear();
    g_cg_runtime_ext_text.append(runtime_ext_text);

    // Register pool globals from all types
    var ti: i64 = 0;
    while ti < g_ast_types.len {
        let t = g_ast_types[ti];
        if t.kind == TY_REF && t.detail_id < g_tc_ty_pool.len {
            let pv = g_tc_ty_pool[t.detail_id as i64];
            if pv != NO_ID && pv < g_cg_poolglobals.len { g_cg_poolglobals[pv as i64] = 1; }
        }
        ti += 1;
    }

    cg_compute_rel_root_max();
    cg_collect_specs();
    g_cg_usestasks = g_tc_has_task_loans;

    var li: i64 = 0;
    while li < g_cg_livespecs.len {
        let si = g_cg_sinfo[g_cg_livespecs[li] as i64];
        var fvi: u32 = 0;
        while fvi < si.fv_len {
            let fv = g_cg_sinfo_fvs[(si.fv_off + fvi) as i64];
            g_cg_captured[fv as i64] = 1;
            fvi += 1;
        }
        li += 1;
    }

    cg_find_known_root_params();
    cg_find_split_root_params();
    if g_cg_from_next > 0 { cg_out_s(g_cg_data, "static K_TLS int32_t k_rf;\n"); }
    cg_emit_global_decls();

    // Prototypes for every live specialization
    li = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let sf = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
        if (sf.flags2 & FNF2_TASK_FLOW) != 0 { li += 1; continue; }
        let ret = cg_sig_ret(sp_id);
        let params = cg_sig_params(sp_id, false, false);
        cg_out_s(g_cg_protos, "static ");
        cg_out_s(g_cg_protos, cg_fn_attrs(sp_id));
        cg_out_s(g_cg_protos, cg_purity_attr(sp_id));
        cg_out_str(g_cg_protos, ret);
        cg_out_c(g_cg_protos, ' ');
        cg_out_str(g_cg_protos, g_cg_sinfo[sp_id as i64].cname);
        cg_out_c(g_cg_protos, '(');
        cg_out_str(g_cg_protos, params);
        cg_out_s(g_cg_protos, ");\n");
        li += 1;
    }
    var bi: i64 = 0;
    while bi < g_cg_task_boxes.len {
        let tb = g_cg_task_boxes[bi];
        let rct = cg_ct(g_tc_type_ids[g_tc_specs[tb.erased_sp as i64].argtypes_off as i64], true);
        let ict = cg_ct(g_tc_type_ids[g_tc_specs[tb.child_sp as i64].argtypes_off as i64], true);
        cg_out_s(g_cg_protos, "static ");
        cg_out_str(g_cg_protos, rct);
        cg_out_c(g_cg_protos, ' ');
        cg_out_str(g_cg_protos, tb.cname);
        cg_out_c(g_cg_protos, '(');
        cg_out_str(g_cg_protos, ict);
        cg_out_s(g_cg_protos, " init);\n");
        bi += 1;
    }

    var rfi0: i64 = 0;
    while rfi0 < g_ast_fns.len {
        if (g_ast_fns[rfi0].flags & FNF_EXPORT) != 0 && (g_ast_fns[rfi0].flags2 & FNF2_EXPORT_RAW) != 0 {
            g_cg_has_raw_export = true;
            break;
        }
        rfi0 += 1;
    }

    // Emit task joins, task boxes, and live specializations
    li = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        if (g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64].flags2 & FNF2_TASK_JOIN) != 0 {
            cg_emit_task_join(sp_id);
        }
        li += 1;
    }
    cg_emit_task_boxes();
    li = 0;
    while li < g_cg_livespecs.len {
        let sp_id = g_cg_livespecs[li];
        let f2 = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64].flags2;
        if (f2 & (FNF2_TASK_JOIN | FNF2_TASK_FLOW)) == 0 {
            cg_emit_spec(sp_id, false);
        }
        li += 1;
    }
    cg_emit_global_init();

    // Element-run twins requested by call sites (may push more)
    var eri: i64 = 0;
    while eri < g_cg_erqueue.len {
        cg_emit_spec(g_cg_erqueue[eri], true);
        eri += 1;
    }
    // Recursive render functions (may push more)
    var rqi: i64 = 0;
    while rqi < g_cg_renderqueue.len {
        cg_emit_render_fn(g_cg_renderqueue[rqi]);
        rqi += 1;
    }

    cg_emit_program_init();
    g_cg_cs_glb_bits.clear();
    cg_emit_exports();
    if !g_cg_opts.library { cg_emit_main(); }
    if !g_cg_opts.debuglines { cg_merge_specs(); }
    if g_cg_opts.debuglines {
        cg_record_debug_globals();
        cg_build_debug_map();
    }

    if g_cg_usesthreads {
        cg_out_s(g_cg_predefs, "#define K_NEED_THREADS 1\n");
    } else if g_cg_has_raw_export {
        // export raw functions may be called from foreign/spawned OS threads; enable TLS outside JIT/WASI.
        cg_out_s(g_cg_predefs, "#if !defined(__TINYC__) && !defined(__wasi__)\n#define K_NEED_THREADS 1\n#endif\n");
    }
    if g_tc_has_task_loans || g_tc_has_task_resize_loans { cg_out_s(g_cg_predefs, "#define K_NEED_TASK_LOANS 1\n"); }
    if g_tc_has_task_resize_loans { cg_out_s(g_cg_predefs, "#define K_NEED_TASK_RESIZE_LOANS 1\n"); }
    if g_tc_has_task_holder_loans { cg_out_s(g_cg_predefs, "#define K_NEED_TASK_HOLDER_LOANS 1\n"); }
    if g_cg_thv_cnt > 0 { cg_out_s(g_cg_predefs, "#define K_NEED_TASK_HOLDER_GRAPHS 1\n"); }

    cg_out_s(g_cg_data, "typedef struct {\n");
    if g_cg_gblock.len == 0 { cg_out_s(g_cg_data, "    uint8_t k_none;\n"); }
    else { g_cg_data.append(g_cg_gblock[..]); }
    cg_out_s(g_cg_data, "} k_globals_t;\nstatic k_globals_t k_globals_main;\n");
    cg_out_s(g_cg_data, if g_cg_usesthreads { "#define K_GL ((k_globals_t *)k_gl)\n" }
                        else { "#define K_GL (&k_globals_main)\n" });

    // Emit types for all declared externs (even unused ones) so user headers see their C structs.
    var efi: i64 = 0;
    while efi < g_ast_fns.len {
        let esf = g_ast_fns[efi];
        if (esf.flags & FNF_EXTERN) != 0 && esf.generics_len == 0 &&
           (esf.flags & FNF_BROKEN_SIG) == 0 && esf.dylib.len == 0 {
            var pi_e: u32 = 0;
            while pi_e < esf.params_len {
                let pt_e = g_ast_params[(esf.params_off + pi_e) as i64].type_id;
                if pt_e != NO_ID && g_ast_types[pt_e as i64].kind != TY_UNRESOLVED {
                    let _ = cg_ct(pt_e, true);
                    if g_ast_types[pt_e as i64].kind == TY_REF && !cg_is_resz(g_ast_types[pt_e as i64].sub) {
                        let _ = cg_ct(g_ast_types[pt_e as i64].sub, true);
                    }
                }
                pi_e += 1;
            }
            var ri_e: u32 = 0;
            while ri_e < esf.rets_len {
                let rt_e = g_ast_type_ids[(esf.rets_off + ri_e) as i64];
                if rt_e != NO_ID && g_ast_types[rt_e as i64].kind != TY_UNRESOLVED {
                    let _ = cg_ct(rt_e, true);
                }
                ri_e += 1;
            }
        }
        efi += 1;
    }
    var spi: i64 = 0;
    while spi < g_tc_specs.len {
        let sp = g_tc_specs[spi];
        if (g_ast_fns[sp.fn_id as i64].flags & FNF_EXTERN) != 0 {
            var ai: u32 = 0;
            while ai < sp.argtypes_len {
                let at = g_tc_type_ids[(sp.argtypes_off + ai) as i64];
                let _ = cg_ct(at, true);
                if g_ast_types[at as i64].kind == TY_REF && !cg_is_resz(g_ast_types[at as i64].sub) {
                    let _ = cg_ct(g_ast_types[at as i64].sub, true);
                }
                ai += 1;
            }
            var ri: u32 = 0;
            while ri < sp.rets_len {
                let _ = cg_ct(g_tc_type_ids[(sp.rets_off + ri) as i64], true);
                ri += 1;
            }
        }
        spi += 1;
    }

    g_cg_e_buf4.clear();
    if g_cg_usedexterns.len > 0 || g_cg_runtime_ext_text.len > 0 {
        cg_emit_core_types();
        let u8sl = tc_slice_of(g_tc_prim_ints[IS_U8 as i64], 0, 0, 0, false);
        let _ = cg_ct(u8sl, true);
    }
    var uei: i64 = 0;
    while uei < g_cg_usedexterns.len {
        let sp_id = g_cg_usedexterns[uei];
        let sf = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
        if sf.dylib.len == 0 && cg_is_runtime_extern(g_tc_specs[sp_id as i64].fn_id, sf.cname) {
            uei += 1; continue;
        }
        cg_extern_proto(sp_id, g_cg_e_buf4);
        uei += 1;
    }

    cg_collect_dl_libs();
    if g_cg_e_dllibs.len > 0 {
        cg_out_s(g_cg_e_buf4, "static const k_dllib k_dllibs[] = {\n");
        var di: i64 = 0;
        while di < g_cg_e_dllibs.len {
            let lib = g_cg_e_dllibs[di];
            cg_out_s(g_cg_e_buf4, "    { ");
            cg_out_str(g_cg_e_buf4, cg_cstr(cg_str(lib.name)));
            cg_out_s(g_cg_e_buf4, ", ");
            if lib.onwindows.len == 0 { cg_out_c(g_cg_e_buf4, '0'); }
            else { cg_out_str(g_cg_e_buf4, cg_cstr(cg_str(lib.onwindows))); }
            cg_out_s(g_cg_e_buf4, ", ");
            if lib.onmacos.len == 0 { cg_out_c(g_cg_e_buf4, '0'); }
            else { cg_out_str(g_cg_e_buf4, cg_cstr(cg_str(lib.onmacos))); }
            cg_out_s(g_cg_e_buf4, ", ");
            if lib.onlinux.len == 0 { cg_out_c(g_cg_e_buf4, '0'); }
            else { cg_out_str(g_cg_e_buf4, cg_cstr(cg_str(lib.onlinux))); }
            cg_out_s(g_cg_e_buf4, " },\n");
            di += 1;
        }
        cg_out_s(g_cg_e_buf4, "};\nstatic const k_dlbind k_dlbinds[] = {\n");
        uei = 0;
        while uei < g_cg_usedexterns.len {
            let sp_id = g_cg_usedexterns[uei];
            let sf = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
            if sf.dylib.len == 0 { uei += 1; continue; }
            let d = cg_dl_spelling(sp_id);
            var lidx: i64 = 0;
            while lidx < g_cg_e_dllibs.len {
                if cg_same_dylib(g_cg_e_dllibs[lidx], d) { break; }
                lidx += 1;
            }
            cg_out_s(g_cg_e_buf4, "    { ");
            cg_out_i64(g_cg_e_buf4, lidx);
            cg_out_s(g_cg_e_buf4, ", ");
            cg_out_str(g_cg_e_buf4, cg_cstr(ast_str(sf.cname)));
            cg_out_s(g_cg_e_buf4, ", (void **)&");
            cg_out_str(g_cg_e_buf4, cg_dl_slot(sp_id));
            cg_out_s(g_cg_e_buf4, " },\n");
            uei += 1;
        }
        cg_out_s(g_cg_e_buf4, "};\n");
    }

    if g_cg_opts.library || g_cg_opts.want_header { cg_build_export_header(); }

    cg_out_s(g_cg_head, "\n/* ---- types ---- */\n#pragma pack(push, 1)\n");
    g_cg_head.append(g_cg_tdecls[..]);
    g_cg_head.append(g_cg_pdata[..]);
    cg_out_s(g_cg_head, "#pragma pack(pop)\n\n/* ---- data ---- */\n");
    g_cg_head.append(g_cg_data[..]);

    cg_out_s(g_cg_result, "\n/* ---- extern prototypes ---- */\n");
    g_cg_result.append(g_cg_e_buf4[..]);
    cg_out_s(g_cg_result, "\n#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)\n#define K_ATTR_CONST __attribute__((const))\n#define K_ATTR_PURE __attribute__((pure))\n#else\n#define K_ATTR_CONST\n#define K_ATTR_PURE\n#endif\n\n/* ---- prototypes ---- */\n");
    g_cg_result.append(g_cg_protos[..]);
    cg_out_s(g_cg_result, "\n/* ---- code ---- */\n");
    g_cg_result.append(g_cg_callable_code[..]);
    g_cg_result.append(g_cg_dispcode[..]);
    g_cg_result.append(g_cg_task_holder_code[..]);
    if !g_cg_opts.split_code {
        g_cg_result.append(g_cg_code[..]);
        g_cg_code.clear();
    }

    return !g_cg_failed;
}
