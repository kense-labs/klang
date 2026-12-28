// Pure-K self-hosted compiler — typechecker type system, constant evaluation,
// generic substitution, struct/enum instantiation, validation, and cached type
// graph queries (`src/typecheck_types.h` + `src/typecheck.h` + `src/type_queries.h`).

import strutil;
import .token;
import .ast;
import .clone;
import .builtins;
import .tc_state;

// ============================================================================
// Basic Type Predicates & Constructors
// ============================================================================

fn tc_is_int_t(tid: u32) -> bool {
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_INT;
}

fn tc_is_flt_t(tid: u32) -> bool {
    return tid != NO_ID && g_ast_types[tid as i64].kind == TY_FLT;
}

fn tc_is_num_t(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let k = g_ast_types[tid as i64].kind;
    return k == TY_INT || k == TY_FLT;
}

recursive fn tc_mentions_unknown(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_STRUCT {
        if t.sub < g_ast_structs.len && g_ast_structs[t.sub as i64].is_unknown { return true; }
        var i: u32 = 0;
        while i < t.args_len {
            if tc_mentions_unknown(g_ast_type_ids[(t.args_off + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM || t.kind == TY_SPEC_SEQ || t.kind == TY_SPEC_MAP {
        var i: u32 = 0;
        while i < t.args_len {
            if tc_mentions_unknown(g_ast_type_ids[(t.args_off + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ARRAY || t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_VARIANT {
        return tc_mentions_unknown(t.sub);
    }
    if t.kind == TY_CALLABLE {
        var i: u32 = 0;
        while i < t.args_len {
            if tc_mentions_unknown(g_ast_type_ids[(t.args_off + i) as i64]) { return true; }
            i += 1;
        }
        i = 0;
        while i < t.rets_len {
            if tc_mentions_unknown(g_ast_type_ids[(t.rets_off + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    return false;
}

// Returns elementwise numeric kind of a fixed array or flat numeric struct:
// 0 = not eligible / mixed int+float, 1 = all integer leaves, 2 = all float leaves (§6.1).
recursive fn tc_elemwise_kind(tid: u32) -> u8 {
    if tid == NO_ID { return 0; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT {
        if t.storage == IS_VARINT || (t.flags & TYF_HAS_IX) != 0 { return 0; }
        return 1;
    }
    if t.kind == TY_FLT { return 2; }
    if t.kind == TY_ARRAY && t.akind == AK_FIXED {
        return tc_elemwise_kind(t.sub);
    }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return 0; }
        let inst = g_tc_sinsts[si as i64];
        if inst.sclass != SC_FIXED || !inst.flat { return 0; }
        let st = g_ast_structs[t.sub as i64];
        if st.is_root || st.closure_fn != NO_ID || st.task_frame { return 0; }
        var kind: u8  = 0;
        var i:    u32 = 0;
        while i < st.fields_len && i < inst.ftypes_len {
            if !g_ast_fields[(st.fields_off + i) as i64].is_pad {
                let fk = tc_elemwise_kind(g_tc_type_ids[(inst.ftypes_off + i) as i64]);
                if fk == 0 { return 0; }
                if kind == 0 { kind = fk; }
                else if kind != fk { return 0; }
            }
            i += 1;
        }
        return kind;
    }
    return 0;
}

recursive fn tc_elemwise_unsigned_type(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return if ast_int_is_unsigned(t.storage) { tid } else { NO_ID }; }
    if t.kind == TY_ARRAY && t.akind == AK_FIXED { return tc_elemwise_unsigned_type(t.sub); }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return NO_ID; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[t.sub as i64];
        var i: u32 = 0;
        while i < st.fields_len && i < inst.ftypes_len {
            if !g_ast_fields[(st.fields_off + i) as i64].is_pad {
                let u = tc_elemwise_unsigned_type(g_tc_type_ids[(inst.ftypes_off + i) as i64]);
                if u != NO_ID { return u; }
            }
            i += 1;
        }
    }
    return NO_ID;
}

recursive fn tc_elemwise_has_unsigned(tid: u32) -> bool {
    return tc_elemwise_unsigned_type(tid) != NO_ID;
}

recursive fn tc_elemwise_scalar_type_walk(tid: u32, leaf: u32&) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[t.sub as i64];
        var i: u32 = 0;
        while i < st.fields_len && i < inst.ftypes_len {
            if !g_ast_fields[(st.fields_off + i) as i64].is_pad {
                if !tc_elemwise_scalar_type_walk(g_tc_type_ids[(inst.ftypes_off + i) as i64], leaf) { return false; }
            }
            i += 1;
        }
        return true;
    }
    if t.kind == TY_ARRAY && t.akind == AK_FIXED {
        return tc_elemwise_scalar_type_walk(t.sub, leaf);
    }
    if t.kind == TY_INT || t.kind == TY_FLT {
        let lt = tc_load_type(tid);
        if leaf == NO_ID { leaf = lt; return true; }
        return tc_top_const_eq(leaf, lt);
    }
    return false;
}

fn tc_elemwise_scalar_type(tid: u32) -> u32 {
    if tc_elemwise_kind(tid) == 0 { return NO_ID; }
    var leaf = NO_ID;
    if tc_elemwise_scalar_type_walk(tid, leaf) { return leaf; }
    return NO_ID;
}

recursive fn tc_elemwise_fits_scalar(tid: u32, sv: TcVal) -> bool {
    let leaf = tc_elemwise_scalar_type(tid);
    if leaf == NO_ID { return false; }
    let t = g_ast_types[leaf as i64];
    let sk = g_ast_types[sv.type_id as i64].kind;
    if t.kind == TY_INT && sk != TY_INT { return false; }
    if t.kind == TY_FLT && sk != TY_FLT && sk != TY_INT { return false; }
    if t.kind == TY_INT {
        let ss = g_ast_types[sv.type_id as i64].storage;
        if ss == t.storage { return true; }
        if (sv.flags & VALF_UNSIZED) != 0 { return true; }
        if sv.ck == CK_INT { return tc_fits_int_storage(sv.ival, (sv.flags & VALF_UNS) != 0, t.storage); }
        return tc_implicit_int(ss, t.storage);
    }
    if t.kind == TY_FLT {
        if sk == TY_INT { return true; }
        let ss = g_ast_types[sv.type_id as i64].storage;
        if ss == t.storage || t.storage == FS_F64 { return true; }
        return (sv.flags & (VALF_LITFLOAT | VALF_UNSIZED)) != 0 || sv.ck == CK_FLT;
    }
    return false;
}

fn tc_is_ref_or_slice(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let k = g_ast_types[tid as i64].kind;
    return k == TY_REF || k == TY_SLICE;
}

fn tc_is_plain_ref(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && t.storage < 0;
}

fn tc_is_rel_ref(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && t.storage >= 0;
}

fn tc_is_self_rel_ref(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && t.storage >= 0 && t.name.len == 0;
}

fn tc_is_array_kind(tid: u32, ak: u8) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_ARRAY && t.akind == ak;
}

fn tc_is_pending_array(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_ARRAY && t.akind == AK_GROW && t.sub != NO_ID &&
           g_ast_types[t.sub as i64].kind == TY_VOID;
}

fn tc_is_untyped_empty_array(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_ARRAY && t.akind == AK_FIXED && t.sub != NO_ID &&
           g_ast_types[t.sub as i64].kind == TY_VOID;
}

fn tc_runtime_callable_type(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    var cur = tid;
    if g_ast_types[cur as i64].kind == TY_REF { cur = g_ast_types[cur as i64].sub; }
    if cur == NO_ID { return NO_ID; }
    let t = g_ast_types[cur as i64];
    if t.kind == TY_CALLABLE { return cur; }
    if t.kind == TY_STRUCT && g_ast_structs[t.sub as i64].callable_arity >= 0 {
        return cur;
    }
    return NO_ID;
}

fn tc_is_erased_task_type(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_TASK || (t.kind == TY_STRUCT && g_ast_structs[t.sub as i64].task_erased);
}

fn tc_empty_layout(foff: u32, flen: u32) -> bool {
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        if !f.is_pad || f.pad_size > 0 { return false; }
        i += 1;
    }
    return true;
}

fn tc_last_real_field(foff: u32, flen: u32) -> i32 {
    var i = (flen as i32) - 1;
    while i >= 0 {
        if !g_ast_fields[(foff as i64) + i].is_pad { return i; }
        i -= 1;
    }
    return -1;
}

fn tc_new_type(t: AstType) -> u32 {
    let id = ast_new_type(t);
    tc_ensure_type_tables();
    return id;
}

fn tc_const_of(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_CONST) != 0 { return tid; }
    var nt = t;
    nt.flags = nt.flags | TYF_CONST;
    return tc_new_type(nt);
}

fn tc_plain_of(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_CONST) == 0 { return tid; }
    var nt = t;
    nt.flags = nt.flags & (~TYF_CONST);
    return tc_new_type(nt);
}

fn tc_with_ownership(tid: u32, owns: bool) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    let has = (t.flags & TYF_OWNS) != 0;
    if has == owns { return tid; }
    var nt = t;
    if owns { nt.flags = nt.flags | TYF_OWNS; }
    else { nt.flags = nt.flags & (~TYF_OWNS); }
    return tc_new_type(nt);
}

fn tc_ref_to(sub: u32, fileidx: i32, line: u32, col: u32, optional: bool, cq: bool) -> u32 {
    // §3.8: there are no references to references; collapse T& / T? on a ref element.
    if sub != NO_ID && g_ast_types[sub as i64].kind == TY_REF {
        let st = g_ast_types[sub as i64];
        var nt = st;
        nt.storage = IS_NONE;
        nt.name = AstSpan {};
        if optional { nt.flags = nt.flags | TYF_OPTIONAL; }
        if cq { nt.flags = nt.flags | TYF_CONST; }
        if nt.flags == st.flags && st.storage == IS_NONE && st.name.len == 0 { return sub; }
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    var fl: u8 = 0;
    if optional { fl = fl | TYF_OPTIONAL; }
    if cq { fl = fl | TYF_CONST; }
    return tc_new_type(AstType {
        kind:    TY_REF,
        flags:   fl,
        storage: IS_NONE,
        fileidx: fileidx as i16,
        line:    line,
        col:     col,
        sub:     sub,
    });
}

fn tc_slice_of(sub: u32, fileidx: i32, line: u32, col: u32, cq: bool) -> u32 {
    let fl: u8 = if cq { TYF_CONST } else { 0 };
    return tc_new_type(AstType {
        kind:    TY_SLICE,
        flags:   fl,
        fileidx: fileidx as i16,
        line:    line,
        col:     col,
        sub:     sub,
    });
}

fn tc_array_of(sub: u32, ak: u8, fixed_sz: i64, fileidx: i32, line: u32, col: u32) -> u32 {
    let id = tc_new_type(AstType {
        kind:    TY_ARRAY,
        akind:   ak,
        storage: IS_NONE,
        fileidx: fileidx as i16,
        line:    line,
        col:     col,
        sub:     sub,
    });
    if fixed_sz >= 0 {
        g_tc_ty_size[g_ast_types[id as i64].detail_id as i64] = fixed_sz;
    }
    return id;
}

fn tc_pending_array(fileidx: i32, line: u32, col: u32) -> u32 {
    let v = tc_new_type(AstType { kind: TY_VOID, fileidx: fileidx as i16, line: line, col: col });
    return tc_array_of(v, AK_GROW, -1, fileidx, line, col);
}

fn tc_grow_u8_array(fileidx: i32, line: u32, col: u32) -> u32 {
    return tc_array_of(g_tc_prim_ints[IS_U8 as i64], AK_GROW, -1, fileidx, line, col);
}

fn tc_load_type(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT && t.storage == IS_VARINT { return g_tc_prim_ints[IS_I64 as i64]; }
    if (t.flags & TYF_CONST) != 0 && !tc_is_ref_or_slice(tid) { return tc_plain_of(tid); }
    if tc_is_rel_ref(tid) {
        return tc_ref_to(t.sub, t.fileidx, t.line, t.col,
                         (t.flags & TYF_OPTIONAL) != 0, (t.flags & TYF_CONST) != 0);
    }
    return tid;
}

fn tc_value_type(tid: u32) -> u32 {
    if tc_is_rel_ref(tid) { return tc_load_type(tid); }
    return tid;
}

fn tc_decl_type(written: u32, substed: u32) -> u32 {
    if tc_is_rel_ref(written) { return substed; }
    return tc_value_type(substed);
}

fn tc_pointee_of(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF { return tc_load_type(t.sub); }
    if t.kind == TY_SLICE { return t.sub; }
    return NO_ID;
}

// ============================================================================
// Diagnostic Type Formatting (`TypeStr`, §7.8 zero-alloc recursive)
// ============================================================================

fn tc_chain_has_rs(tid: u32) -> bool {
    var cur = tid;
    while cur != NO_ID {
        let t = g_ast_types[cur as i64];
        if t.kind == TY_REF || t.kind == TY_SLICE { return true; }
        if t.kind == TY_ARRAY { cur = t.sub; continue; }
        break;
    }
    return false;
}

recursive fn tc_append_type_sub(out: u8[>..<]&, inner: u32, outer_cq: bool) {
    let t = g_ast_types[inner as i64];
    let parens = t.kind == TY_FN ||
                 (t.flags & TYF_CONST) != 0 ||
                 ((t.flags & TYF_OWNS) != 0 && t.kind != TY_TASK) ||
                 (t.flags & TYF_HAS_IX) != 0 ||
                 t.kind == TY_CALLABLE ||
                 (outer_cq && tc_chain_has_rs(inner));
    if parens { out.push('('); }
    tc_append_type_str(out, inner);
    if parens { out.push(')'); }
}

recursive fn tc_append_type_args(out: u8[>..<]&, off: u32, len: u32) {
    if len == 0 { return; }
    out.push('<');
    var i: u32 = 0;
    while i < len {
        if i > 0 { out.append(", "); }
        tc_append_type_str(out, g_ast_type_ids[(off + i) as i64]);
        i += 1;
    }
    out.push('>');
}

recursive fn tc_append_type_str(out: u8[>..<]&, tid: u32) {
    if tid == NO_ID { out.append("<null>"); return; }
    if tc_is_untyped_empty_array(tid) { out.append("[]"); return; }
    let t = g_ast_types[tid as i64];
    let cq = (t.flags & TYF_CONST) != 0;
    if (t.flags & TYF_OWNS) != 0 && t.kind != TY_TASK { out.append("own "); }
    if cq { out.append("const "); }

    if t.kind == TY_INT {
        out.append(ast_int_storage_name(t.storage));
        if (t.flags & TYF_HAS_IX) != 0 {
            out.append(if (t.flags & TYF_IX_UPTO) != 0 { " upto " } else { " in " });
            out.append(ast_str(t.name));
        }
        return;
    }
    if t.kind == TY_FLT {
        out.append(if t.storage == FS_F32 { "f32" } else { "f64" });
        return;
    }
    if t.kind == TY_BOOL { out.append("bool"); return; }
    if t.kind == TY_VOID { out.append("void"); return; }
    if t.kind == TY_SPEC_SEQ {
        out.append("Seq");
        if t.args_len > 0 {
            out.push('<');
            tc_append_type_sub(out, g_ast_type_ids[t.args_off as i64], cq);
            out.push('>');
        }
        return;
    }
    if t.kind == TY_SPEC_MAP {
        out.append("Map");
        if t.args_len >= 2 {
            out.push('<');
            tc_append_type_sub(out, g_ast_type_ids[t.args_off as i64], cq);
            out.append(", ");
            tc_append_type_sub(out, g_ast_type_ids[(t.args_off + 1) as i64], cq);
            out.push('>');
        }
        return;
    }
    if t.kind == TY_SLICE {
        tc_append_type_sub(out, t.sub, cq);
        out.append("[:]");
        return;
    }
    if t.kind == TY_ARRAY {
        tc_append_type_sub(out, t.sub, cq);
        out.push('[');
        let det = t.detail_id as i64;
        let sz = if det < g_tc_ty_size.len { g_tc_ty_size[det] } else { -1 };
        if t.akind == AK_FIXED {
            if sz >= 0 { sh_append_i64(out, sz); }
            else { out.push('?'); }
        } else if t.akind == AK_VAR {
            if t.storage >= 0 { out.append(ast_int_storage_name(t.storage)); }
        } else if t.akind == AK_LIMITED {
            out.append("..");
            if sz >= 0 { sh_append_i64(out, sz); }
        } else if t.akind == AK_GROW {
            out.append(">..");
        } else {
            out.append(">..<");
        }
        out.push(']');
        return;
    }
    if t.kind == TY_REF {
        tc_append_type_sub(out, t.sub, cq);
        if t.storage >= 0 {
            out.push('&');
            out.push('<');
            out.append(ast_int_storage_name(t.storage));
            if t.name.len > 0 {
                out.append(" in ");
                out.append(ast_str(t.name));
            }
            out.push('>');
            if (t.flags & TYF_OPTIONAL) != 0 { out.push('?'); }
        } else if (t.flags & TYF_OPTIONAL) != 0 {
            out.push('?');
        } else {
            out.push('&');
        }
        return;
    }
    if t.kind == TY_STRUCT {
        out.append(ast_str(g_ast_structs[t.sub as i64].qname));
        tc_append_type_args(out, t.args_off, t.args_len);
        return;
    }
    if t.kind == TY_ENUM {
        out.append(ast_str(g_ast_enums[t.sub as i64].qname));
        tc_append_type_args(out, t.args_off, t.args_len);
        if (t.flags & TYF_VARMODE) != 0 { out.append(".."); }
        return;
    }
    if t.kind == TY_VARIANT {
        let et = g_ast_types[t.sub as i64];
        if et.kind == TY_ENUM && et.sub < g_ast_enums.len {
            out.append(ast_str(g_ast_enums[et.sub as i64].qname));
            tc_append_type_args(out, et.args_off, et.args_len);
        } else {
            tc_append_type_str(out, t.sub);
        }
        out.push('.');
        out.append(ast_str(t.name));
        return;
    }
    if t.kind == TY_GENERIC || t.kind == TY_UNRESOLVED {
        out.append(ast_str(t.name));
        tc_append_type_args(out, t.args_off, t.args_len);
        if (t.flags & TYF_VARMODE) != 0 { out.append(".."); }
        return;
    }
    if t.kind == TY_FN {
        out.append("fn");
        if (t.flags & TYF_FN_HAS_SIG) != 0 {
            out.push('(');
            var i: u32 = 0;
            while i < t.args_len {
                if i > 0 { out.append(", "); }
                tc_append_type_str(out, g_ast_type_ids[(t.args_off + i) as i64]);
                i += 1;
            }
            out.push(')');
            if t.rets_len > 0 {
                out.append(" -> ");
                i = 0;
                while i < t.rets_len {
                    if i > 0 { out.append(", "); }
                    tc_append_type_str(out, g_ast_type_ids[(t.rets_off + i) as i64]);
                    i += 1;
                }
            }
        }
        return;
    }
    if t.kind == TY_TASK {
        out.append("task<");
        var i: u32 = 0;
        while i < t.args_len {
            if i > 0 { out.append(", "); }
            tc_append_type_str(out, g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
        out.push('>');
        return;
    }
    if t.kind == TY_CALLABLE {
        out.append("fn");
        if (t.flags & TYF_CALLABLE_INLINE) != 0 {
            out.push('[');
            let ok, cap = tc_const_int(t.size_expr);
            if ok { sh_append_i64(out, cap); } else { out.push('?'); }
            out.push(']');
        } else {
            out.push('&');
        }
        out.push('(');
        var i: u32 = 0;
        while i < t.args_len {
            if i > 0 { out.append(", "); }
            tc_append_type_str(out, g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
        out.push(')');
        if t.rets_len > 0 {
            out.append(" -> ");
            i = 0;
            while i < t.rets_len {
                if i > 0 { out.append(", "); }
                tc_append_type_str(out, g_ast_type_ids[(t.rets_off + i) as i64]);
                i += 1;
            }
        }
        return;
    }
    out.append("callable");
}

// ============================================================================
// Implicit Numeric Widening & Numeric Unification (§6.3)
// ============================================================================

fn tc_implicit_int(from: i8, to: i8) -> bool {
    if from == IS_VARINT || to == IS_VARINT { return false; }
    if from == to { return true; }
    if to == IS_MATH_INT { return true; }
    if to == IS_MATH_NAT { return ast_int_is_unsigned(from) || from == IS_MATH_NAT; }
    if ast_int_is_math(from) { return false; }
    if tc_int_bits(from) >= tc_int_bits(to) { return false; }
    if ast_int_is_unsigned(to) { return ast_int_is_unsigned(from); }
    return true;
}

fn tc_carries_pool(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_REF || (t.flags & TYF_OPTIONAL) != 0 || t.storage >= 0 || t.sub == NO_ID {
        return false;
    }
    let st = g_ast_types[t.sub as i64];
    return st.kind == TY_ARRAY && st.akind == AK_GROW;
}

fn tc_type_fixes_extent(vid: u32, is_cap: bool) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let tid = g_tc_vars[vid as i64].type_id;
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_ARRAY { return false; }
    if is_cap { return t.akind == AK_LIMITED && t.size_expr != NO_ID; }
    return t.akind == AK_FIXED;
}

fn tc_rely_on_nonneg(v: TcVal, at: u32) -> u32 {
    var d = v.nonneg_from;
    while d != NO_ID && d < g_tc_vars.len {
        if g_tc_vars[d as i64].ref_write != NO_ID { return d; }
        if g_tc_vars[d as i64].nonneg_use == NO_ID { g_tc_vars[d as i64].nonneg_use = at; }
        let nxt = g_tc_vars[d as i64].nonneg_from;
        if nxt == d { break; }
        d = nxt;
    }
    return NO_ID;
}

fn tc_rely_on_constant(at: u32, named: u32, d: u32) {
    if d == NO_ID || d >= g_tc_vars.len { return; }
    let what_raw = if g_tc_const_what.len > 0 { ast_str(g_tc_const_what) } else { "constant expression" };
    let what = if sh_bytes_eq(what_raw, "array capacity") { "array size" } else { what_raw };
    if g_tc_vars[d as i64].ref_write != NO_ID {
        let rwn = g_ast_nodes[g_tc_vars[d as i64].ref_write as i64];
        g_tc_msg.clear();
        g_tc_msg.append("the ");
        g_tc_msg.append(what);
        g_tc_msg.append(" relies on ");
        if named != NO_ID && named < g_tc_vars.len {
            g_tc_msg.append(ast_str(g_tc_vars[named as i64].name));
        } else {
            g_tc_msg.append(ast_str(g_tc_vars[d as i64].name));
        }
        g_tc_msg.append(" keeping its initializer's value");
        if named != NO_ID && named != d && named < g_tc_vars.len {
            g_tc_msg.append(", which rests on ");
            g_tc_msg.append(ast_str(g_tc_vars[d as i64].name));
            g_tc_msg.append("'s");
        }
        g_tc_msg.append(", but a writable reference bound to ");
        g_tc_msg.append(ast_str(g_tc_vars[d as i64].name));
        g_tc_msg.append(" at ");
        tc_append_where(g_tc_msg, rwn.fileidx, rwn.line);
        g_tc_msg.append(" may change it (§4.4, §11.1); bind that reference to a copy of it, or declare ");
        g_tc_msg.append(ast_str(g_tc_vars[d as i64].name));
        g_tc_msg.append(" const");
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if g_tc_vars[d as i64].const_use == NO_ID {
        g_tc_vars[d as i64].const_use = at;
        g_tc_vars[d as i64].const_what = if g_tc_const_what.len > 0 { g_tc_const_what } else { ast_text_add("constant expression") };
    }
}

fn tc_rely_on_named(v: TcVal, at: u32) {
    if v.const_from == NO_ID || tc_stopped() { return; }
    let saved_what = g_tc_const_what;
    g_tc_const_what = ast_text_add("use as a literal");
    var d = v.const_from;
    while d != NO_ID && d < g_tc_vars.len && !tc_stopped() {
        tc_rely_on_constant(at, v.const_from, d);
        let nxt = g_tc_vars[d as i64].const_from;
        if nxt == d { break; }
        d = nxt;
    }
    g_tc_const_what = saved_what;
}

fn tc_rely_on_extent(at: u32, named: u32, d: u32, is_cap: bool) {
    if d == NO_ID || d >= g_tc_vars.len || tc_type_fixes_extent(d, is_cap) { return; }
    let vd = g_tc_vars[d as i64];
    let what = if is_cap { "capacity" } else { "length" };
    let cwhat = if g_tc_const_what.len > 0 { ast_str(g_tc_const_what) } else { "compile-time size" };
    if vd.type_id != NO_ID && (vd.flags & VF_ISVAR) != 0 {
        g_tc_msg.clear();
        g_tc_msg.append("the ");
        g_tc_msg.append(cwhat);
        g_tc_msg.append(" relies on ");
        if named != NO_ID && named < g_tc_vars.len {
            g_tc_msg.append(ast_str(g_tc_vars[named as i64].name));
        } else {
            g_tc_msg.append(ast_str(vd.name));
        }
        g_tc_msg.append(" keeping its initializer's ");
        g_tc_msg.append(what);
        if named != NO_ID && named != d && named < g_tc_vars.len {
            g_tc_msg.append(", which rests on ");
            g_tc_msg.append(ast_str(vd.name));
            g_tc_msg.append("'s");
        }
        g_tc_msg.append(", but ");
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" is a var of type ");
        tc_append_type_str(g_tc_msg, vd.type_id);
        g_tc_msg.append(", which does not fix it (§3.3)");
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if vd.ref_write != NO_ID {
        let rwn = g_ast_nodes[vd.ref_write as i64];
        g_tc_msg.clear();
        g_tc_msg.append("the ");
        g_tc_msg.append(cwhat);
        g_tc_msg.append(" relies on ");
        if named != NO_ID && named < g_tc_vars.len {
            g_tc_msg.append(ast_str(g_tc_vars[named as i64].name));
        } else {
            g_tc_msg.append(ast_str(vd.name));
        }
        g_tc_msg.append(" keeping its initializer's ");
        g_tc_msg.append(what);
        if named != NO_ID && named != d && named < g_tc_vars.len {
            g_tc_msg.append(", which rests on ");
            g_tc_msg.append(ast_str(vd.name));
            g_tc_msg.append("'s");
        }
        g_tc_msg.append(", but a writable reference bound to ");
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" at ");
        tc_append_where(g_tc_msg, rwn.fileidx, rwn.line);
        g_tc_msg.append(" may change it (§3.3, §4.4, §11.1); bind that reference to a copy of it, or give ");
        g_tc_msg.append(ast_str(vd.name));
        g_tc_msg.append(" a type that fixes its ");
        g_tc_msg.append(what);
        tc_error_node(at, g_tc_msg[..]);
        return;
    }
    if vd.extent_use == NO_ID {
        g_tc_vars[d as i64].extent_use = at;
        g_tc_vars[d as i64].extent_what = if g_tc_const_what.len > 0 { g_tc_const_what } else { ast_text_add("compile-time size") };
        if is_cap {
            g_tc_vars[d as i64].flags2 = g_tc_vars[d as i64].flags2 | VF2_EXTENT_CAP;
        } else {
            g_tc_vars[d as i64].flags2 = g_tc_vars[d as i64].flags2 & (~VF2_EXTENT_CAP);
        }
    }
}

fn tc_check_var_extent(vid: u32, at: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & VF_ISVAR) == 0 || vd.extent_use == NO_ID { return; }
    let is_cap = (vd.flags2 & VF2_EXTENT_CAP) != 0;
    if tc_type_fixes_extent(vid, is_cap) { return; }
    let what = if is_cap { "capacity" } else { "length" };
    let un = g_ast_nodes[vd.extent_use as i64];
    g_tc_msg.clear();
    g_tc_msg.append(ast_str(vd.name));
    g_tc_msg.append(" is a var of type ");
    tc_append_type_str(g_tc_msg, vd.type_id);
    g_tc_msg.append(", which does not fix its ");
    g_tc_msg.append(what);
    g_tc_msg.append(", while the ");
    g_tc_msg.append(if vd.extent_what.len > 0 { ast_str(vd.extent_what) } else { "array size" });
    g_tc_msg.append(" at ");
    tc_append_where(g_tc_msg, un.fileidx, un.line);
    g_tc_msg.append(" relies on it keeping its initializer's (§3.3)");
    tc_error_node(at, g_tc_msg[..]);
}

fn tc_unify_numeric(at: u32, op: u8, lv: TcVal, rv: TcVal, lt: u32, rt: u32) -> u32 {
    let l = g_ast_types[lt as i64];
    let r = g_ast_types[rt as i64];
    if l.kind == TY_FLT && r.kind == TY_FLT {
        if l.storage == r.storage { return lt; }
        let l_lit = (lv.flags & VALF_LITFLOAT) != 0 || lv.ck == CK_FLT;
        let r_lit = (rv.flags & VALF_LITFLOAT) != 0 || rv.ck == CK_FLT;
        if l_lit && !r_lit {
            if r.storage == FS_F32 { tc_rely_on_named(lv, at); }
            return rt;
        }
        if r_lit && !l_lit {
            if l.storage == FS_F32 { tc_rely_on_named(rv, at); }
            return lt;
        }
        if (lv.flags & VALF_UNSIZED) != 0 && (rv.flags & VALF_UNSIZED) == 0 { return lt; }
        if (rv.flags & VALF_UNSIZED) != 0 && (lv.flags & VALF_UNSIZED) == 0 { return rt; }
        return g_tc_prim_f64;
    }
    if l.kind == TY_INT && r.kind == TY_INT {
        let ls = l.storage;
        let rs = r.storage;
        if ls == rs { return lt; }
        let l_uns = (lv.flags & VALF_UNSIZED) != 0;
        let r_uns = (rv.flags & VALF_UNSIZED) != 0;
        let lconst = (lv.ck == CK_INT || (lv.flags & (VALF_LITINT | VALF_FLEXINT | VALF_NOTCONST)) != 0) && !l_uns;
        let rconst = (rv.ck == CK_INT || (rv.flags & (VALF_LITINT | VALF_FLEXINT | VALF_NOTCONST)) != 0) && !r_uns;
        if l_uns && !r_uns && !rconst { return rt; }
        if r_uns && !l_uns && !lconst { return lt; }
        if lconst && rconst {
            if (lv.flags & VALF_UNS) != 0 || (rv.flags & VALF_UNS) != 0 {
                let lneg = if (lv.flags & (VALF_LITINT | VALF_FLEXINT)) != 0 { lv.litlo < 0 } else { (lv.flags & VALF_UNS) == 0 && lv.ival < 0 };
                let rneg = if (rv.flags & (VALF_LITINT | VALF_FLEXINT)) != 0 { rv.litlo < 0 } else { (rv.flags & VALF_UNS) == 0 && rv.ival < 0 };
                if lneg || rneg {
                    tc_error_node(at, "constant operands have no common type (one is above i64.max, the other negative)");
                    return g_tc_prim_ints[IS_I64 as i64];
                }
                return g_tc_prim_ints[IS_U64 as i64];
            }
            return g_tc_prim_ints[IS_I64 as i64];
        }
        if lconst {
            let ok_l = if (lv.flags & VALF_NOTCONST) != 0 {
                rs != IS_VARINT && tc_fits_int_storage(lv.litlo, (lv.flags & VALF_UNS) != 0, rs)
            } else if (lv.flags & (VALF_LITINT | VALF_FLEXINT)) != 0 {
                tc_fits_int_storage(lv.litlo, (lv.flags & VALF_UNS) != 0, rs) &&
                tc_fits_int_storage(lv.lithi, (lv.flags & VALF_UNS) != 0, rs)
            } else {
                tc_fits_int_storage(lv.ival, (lv.flags & VALF_UNS) != 0, rs)
            };
            if ok_l {
                tc_rely_on_named(lv, at);
                return rt;
            }
            tc_const_no_fit_error(at, lv, rt);
            return rt;
        }
        if rconst {
            let ok_r = if (rv.flags & VALF_NOTCONST) != 0 {
                ls != IS_VARINT && tc_fits_int_storage(rv.litlo, (rv.flags & VALF_UNS) != 0, ls)
            } else if (rv.flags & (VALF_LITINT | VALF_FLEXINT)) != 0 {
                tc_fits_int_storage(rv.litlo, (rv.flags & VALF_UNS) != 0, ls) &&
                tc_fits_int_storage(rv.lithi, (rv.flags & VALF_UNS) != 0, ls)
            } else {
                tc_fits_int_storage(rv.ival, (rv.flags & VALF_UNS) != 0, ls)
            };
            if ok_r {
                tc_rely_on_named(rv, at);
                return lt;
            }
            tc_const_no_fit_error(at, rv, lt);
            return lt;
        }
        if tc_implicit_int(ls, rs) { return rt; }
        if tc_implicit_int(rs, ls) { return lt; }
        if ast_int_is_math(ls) || ast_int_is_math(rs) {
            return g_tc_prim_ints[IS_MATH_INT as i64];
        }
        let lu = ast_int_is_unsigned(ls);
        let ru = ast_int_is_unsigned(rs);
        if lu != ru {
            // §6.1: comparing u64 with a known non-negative signed integer compares unsigned.
            let is_cmp_op = op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ;
            if is_cmp_op {
                if ls == IS_U64 && (rv.flags & VALF_NONNEG) != 0 {
                    let w = tc_rely_on_nonneg(rv, at);
                    if w != NO_ID {
                        let rwn = g_ast_nodes[g_tc_vars[w as i64].ref_write as i64];
                        let n0 = if rv.nonneg_from != NO_ID && rv.nonneg_from < g_tc_vars.len { rv.nonneg_from } else { w };
                        g_tc_msg.clear();
                        g_tc_msg.append("comparing u64 with ");
                        tc_append_type_str(g_tc_msg, rt);
                        g_tc_msg.append(" relies on ");
                        g_tc_msg.append(ast_str(g_tc_vars[n0 as i64].name));
                        g_tc_msg.append(" being non-negative");
                        if n0 != w {
                            g_tc_msg.append(", which rests on ");
                            g_tc_msg.append(ast_str(g_tc_vars[w as i64].name));
                        }
                        g_tc_msg.append(", but a writable reference bound to ");
                        g_tc_msg.append(ast_str(g_tc_vars[w as i64].name));
                        g_tc_msg.append(" at ");
                        tc_append_where(g_tc_msg, rwn.fileidx, rwn.line);
                        g_tc_msg.append(" may make it negative (§4.4, §6.1); convert the signed side with `as`");
                        tc_error_node(at, g_tc_msg[..]);
                    }
                    return lt;
                }
                if rs == IS_U64 && (lv.flags & VALF_NONNEG) != 0 {
                    let w = tc_rely_on_nonneg(lv, at);
                    if w != NO_ID {
                        let rwn = g_ast_nodes[g_tc_vars[w as i64].ref_write as i64];
                        let n0 = if lv.nonneg_from != NO_ID && lv.nonneg_from < g_tc_vars.len { lv.nonneg_from } else { w };
                        g_tc_msg.clear();
                        g_tc_msg.append("comparing ");
                        tc_append_type_str(g_tc_msg, lt);
                        g_tc_msg.append(" with u64 relies on ");
                        g_tc_msg.append(ast_str(g_tc_vars[n0 as i64].name));
                        g_tc_msg.append(" being non-negative");
                        if n0 != w {
                            g_tc_msg.append(", which rests on ");
                            g_tc_msg.append(ast_str(g_tc_vars[w as i64].name));
                        }
                        g_tc_msg.append(", but a writable reference bound to ");
                        g_tc_msg.append(ast_str(g_tc_vars[w as i64].name));
                        g_tc_msg.append(" at ");
                        tc_append_where(g_tc_msg, rwn.fileidx, rwn.line);
                        g_tc_msg.append(" may make it negative (§4.4, §6.1); convert the signed side with `as`");
                        tc_error_node(at, g_tc_msg[..]);
                    }
                    return rt;
                }
                if ls == IS_U64 || rs == IS_U64 {
                    g_tc_msg.clear();
                    g_tc_msg.append("comparing ");
                    tc_append_type_str(g_tc_msg, lt);
                    g_tc_msg.append(" with ");
                    tc_append_type_str(g_tc_msg, rt);
                    g_tc_msg.append(" needs the signed side to be known non-negative (a literal, .len/.cap, or a `let` bound to one); convert it with `as` otherwise");
                    tc_error_node(at, g_tc_msg[..]);
                    return lt;
                }
            }
        }
        g_tc_msg.clear();
        g_tc_msg.append("operands of ");
        g_tc_msg.append(tok_name(op));
        g_tc_msg.append(" have no common type: ");
        tc_append_type_str(g_tc_msg, lt);
        g_tc_msg.append(" and ");
        tc_append_type_str(g_tc_msg, rt);
        g_tc_msg.append(" (convert one with `as`)");
        tc_error_node(at, g_tc_msg[..]);
        return lt;
    }
    if (l.kind == TY_FLT && r.kind == TY_INT) || (l.kind == TY_INT && r.kind == TY_FLT) {
        let flt_t = if l.kind == TY_FLT { lt } else { rt };
        return flt_t;
    }
    g_tc_msg.clear();
    g_tc_msg.append("operator ");
    g_tc_msg.append(tok_name(op));
    g_tc_msg.append(" cannot be applied to ");
    tc_append_type_str(g_tc_msg, lt);
    g_tc_msg.append(" and ");
    tc_append_type_str(g_tc_msg, rt);
    tc_error_node(at, g_tc_msg[..]);
    return lt;
}

// ============================================================================
// Constant Integer Evaluation & Folding
// ============================================================================

fn tc_fold_int(op: u8, l: TcVal, r: TcVal, out: TcVal&, at: u32) {
    let st = g_ast_types[out.type_id as i64].storage;
    let is_u = ast_int_is_unsigned(st);
    let bits = tc_int_bits(st);
    let lu = l.ival as! u64;
    let ru = r.ival as! u64;
    let l_uns = (l.flags & VALF_UNS) != 0;
    let r_uns = (r.flags & VALF_UNS) != 0;

    if op == TK_DIV || op == TK_MOD {
        if r.ival == 0 {
            if r.const_from != NO_ID {
                out.ck = CK_NONE;
                return;
            }
            if at != NO_ID { tc_error_node(at, "constant division by zero"); }
            out.ck = CK_NONE;
            return;
        }
        if is_u {
            let res = if op == TK_DIV { lu / ru } else { lu % ru };
            out.ival = res as! i64;
            out.ck = CK_INT;
            if st == IS_U64 && out.ival < 0 { out.flags = out.flags | VALF_UNS; }
            return;
        }
        if l.ival == (-9223372036854775807 - 1) && r.ival == -1 {
            if op == TK_MOD {
                out.ival = 0;
                out.ck = CK_INT;
                return;
            }
            out.ck = CK_NONE;
            return;
        }
        let res = if op == TK_DIV { l.ival / r.ival } else { l.ival % r.ival };
        if !tc_fits_int_storage(res, false, st) { out.ck = CK_NONE; return; }
        out.ival = res;
        out.ck = CK_INT;
        return;
    }

    if op == TK_SHL || op == TK_SHR {
        let sh = (r.ival as! u64) & ((bits - 1) as u64);
        if op == TK_SHL {
            let raw = lu << sh;
            if is_u {
                let masked = if bits < 64 { raw & (((1 as u64) << (bits as u64)) - 1) } else { raw };
                out.ival = masked as! i64;
                if st == IS_U64 && out.ival < 0 { out.flags = out.flags | VALF_UNS; }
            } else {
                out.ival = tc_wrap_storage(raw as! i64, st);
            }
            out.ck = CK_INT;
            return;
        }
        if is_u {
            let res = lu >> sh;
            out.ival = res as! i64;
            if st == IS_U64 && out.ival < 0 { out.flags = out.flags | VALF_UNS; }
        } else {
            out.ival = l.ival >> (sh as i64);
        }
        out.ck = CK_INT;
        return;
    }

    if op == TK_BITAND || op == TK_BITOR || op == TK_XOR {
        let raw = if op == TK_BITAND { lu & ru }
                  else if op == TK_BITOR { lu | ru }
                  else { lu ^ ru };
        if is_u && bits < 64 {
            out.ival = (raw & (((1 as u64) << (bits as u64)) - 1)) as! i64;
        } else {
            out.ival = tc_wrap_storage(raw as! i64, st);
        }
        if st == IS_U64 && out.ival < 0 { out.flags = out.flags | VALF_UNS; }
        out.ck = CK_INT;
        return;
    }

    if is_u {
        var res: u64 = 0;
        if op == TK_PLUS {
            res = lu + ru;
        } else if op == TK_MINUS {
            res = lu - ru;
        } else if op == TK_MUL {
            res = lu * ru;
        } else {
            out.ck = CK_NONE;
            return;
        }
        if bits < 64 {
            res = res & (((1 as u64) << (bits as u64)) - 1);
        }
        out.ival = res as! i64;
        if st == IS_U64 && out.ival < 0 { out.flags = out.flags | VALF_UNS; }
        out.ck = CK_INT;
        return;
    }

    // Signed +, -, *
    if l_uns || r_uns { out.ck = CK_NONE; return; }
    let imax: i64 = 9223372036854775807;
    let imin: i64 = -9223372036854775807 - 1;
    var res: i64 = 0;
    if op == TK_PLUS {
        if (r.ival > 0 && l.ival > imax - r.ival) || (r.ival < 0 && l.ival < imin - r.ival) {
            out.ck = CK_NONE;
            return;
        }
        res = l.ival + r.ival;
    } else if op == TK_MINUS {
        if (r.ival < 0 && l.ival > imax + r.ival) || (r.ival > 0 && l.ival < imin + r.ival) {
            out.ck = CK_NONE;
            return;
        }
        res = l.ival - r.ival;
    } else if op == TK_MUL {
        if l.ival != 0 && r.ival != 0 {
            if l.ival == -1 && r.ival == imin { out.ck = CK_NONE; return; }
            if r.ival == -1 && l.ival == imin { out.ck = CK_NONE; return; }
            let prod = ((l.ival as! u64) * (r.ival as! u64)) as! i64;
            if prod / l.ival != r.ival { out.ck = CK_NONE; return; }
            res = prod;
        } else {
            res = 0;
        }
    } else {
        out.ck = CK_NONE;
        return;
    }
    if !tc_fits_int_storage(res, false, st) { out.ck = CK_NONE; return; }
    out.ival = res;
    out.ck = CK_INT;
    if l.const_from != NO_ID && r.const_from != NO_ID { tc_rely_on_named(r, at); }
    out.const_from = if l.const_from != NO_ID { l.const_from } else { r.const_from };
}

recursive fn tc_const_int_value(nid: u32, v: TcVal&) -> bool, bool {
    if nid == NO_ID || tc_stopped() { return false, false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INTLIT {
        let uns = (n.flags & NF_FLAG0) != 0;
        v.type_id = if n.c != NO_ID { n.c } else { g_tc_prim_ints[if uns { IS_U64 as i64 } else { IS_I64 as i64 }] };
        v.ck = CK_INT;
        v.ival = g_ast_i64s[n.a as i64];
        v.flags = if uns { VALF_UNS } else { 0 };
        return true, n.c == NO_ID;
    }
    if n.kind == NK_IDENT {
        let nm = ast_str(n.text);
        if sh_find_sub(nm, 0, "::") < 0 {
            // Check lexical shadowing by type param, local var, or nested fn (§11.1)
            if tc_lookup_binding(nm) != NO_ID {
                g_tc_msg.clear();
                if g_tc_const_what.len > 0 { g_tc_msg.append(ast_str(g_tc_const_what)); }
                else { g_tc_msg.append("constant"); }
                g_tc_msg.push(' ');
                g_tc_msg.append(nm);
                g_tc_msg.append(" names a type parameter, not a constant");
                tc_error_node(nid, g_tc_msg[..]);
                return false, false;
            }
            if g_tc_topdecl_depth == 0 && g_tc_frames.len > 0 {
                tc_check_default_scope_name(nid, nm, false);
                if tc_stopped() { return false, false; }
                if tc_lookup_local_fn_first(nm) != NO_ID {
                    g_tc_msg.clear();
                    if g_tc_const_what.len > 0 { g_tc_msg.append(ast_str(g_tc_const_what)); }
                    else { g_tc_msg.append("constant"); }
                    g_tc_msg.push(' ');
                    g_tc_msg.append(nm);
                    g_tc_msg.append(" names a nested function, not a constant");
                    tc_error_node(nid, g_tc_msg[..]);
                    return false, false;
                }
                var sp = g_tc_frames[g_tc_frames.len - 1].lex_spec;
                while sp != NO_ID {
                    let spec = g_tc_specs[sp as i64];
                    var fvi: u32 = 0;
                    while fvi < spec.fnvals_len {
                        if ast_span_eq_str(g_tc_fnvals[(spec.fnvals_off + fvi) as i64].name, nm) {
                            g_tc_msg.clear();
                            if g_tc_const_what.len > 0 { g_tc_msg.append(ast_str(g_tc_const_what)); }
                            else { g_tc_msg.append("constant"); }
                            g_tc_msg.push(' ');
                            g_tc_msg.append(nm);
                            g_tc_msg.append(" names a type parameter, not a constant");
                            tc_error_node(nid, g_tc_msg[..]);
                            return false, false;
                        }
                        fvi += 1;
                    }
                    sp = spec.lex_parent;
                }
                var max_idx: i32 = if g_tc_const_frame_lim >= 0 { g_tc_const_var_lim } else { -1 };
                var fi = if g_tc_const_frame_lim >= 0 && g_tc_const_frame_lim < (g_tc_frames.len as i32) {
                    g_tc_const_frame_lim
                } else {
                    (g_tc_frames.len - 1) as i32
                };
                while fi >= 0 {
                    let fr = g_tc_frames[fi as i64];
                    var lim = if fi == (g_tc_frames.len - 1) as i32 {
                        g_tc_scope_vars.len as i32
                    } else {
                        g_tc_frames[(fi + 1) as i64].var_base
                    };
                    if max_idx >= 0 && max_idx < lim { lim = max_idx; }
                    var vi2 = lim - 1;
                    while vi2 >= fr.var_base {
                        let lvd0 = g_tc_vars[g_tc_scope_vars[vi2 as i64] as i64];
                        if ast_span_eq_str(lvd0.name, nm) {
                            g_tc_msg.clear();
                            if g_tc_const_what.len > 0 { g_tc_msg.append(ast_str(g_tc_const_what)); }
                            else { g_tc_msg.append("constant"); }
                            g_tc_msg.push(' ');
                            g_tc_msg.append(nm);
                            g_tc_msg.append(" names a local variable, not a constant");
                            tc_error_node(nid, g_tc_msg[..]);
                            return false, false;
                        }
                        vi2 -= 1;
                    }
                    max_idx = fr.lex_var_limit;
                    fi = fr.lex_frame;
                }
            }
        }
        let gnode = tc_lookup_global(nm, ast_str(n.ns));
        if gnode == NO_ID { return false, false; }
        let gn = g_ast_nodes[gnode as i64];
        if (gn.flags & NF_FLAG1) != 0 { return false, false; } // isvar
        let vd = g_ast_vardecls[gn.b as i64];
        if vd.inits_len != 1 { return false, false; }
        // Cycle detection on global constant initializers
        var vi: i64 = 0;
        while vi < g_tc_tmp_vis.len {
            if g_tc_tmp_vis[vi] == gnode {
                g_tc_msg.clear();
                g_tc_msg.append("cycle in constant initializer: ");
                g_tc_msg.append(ast_str(n.text));
                tc_error_node(nid, g_tc_msg[..]);
                return false, false;
            }
            vi += 1;
        }
        g_tc_tmp_vis.push(gnode);
        if g_tc_const_use_at != NO_ID && gnode < g_tc_nsym.len {
            let gvid = g_tc_nsym[gnode as i64];
            if gvid != NO_ID && gvid < g_tc_vars.len {
                if g_tc_const_use_named == NO_ID { g_tc_const_use_named = gvid; }
                tc_rely_on_constant(g_tc_const_use_at, g_tc_const_use_named, gvid);
                if tc_stopped() { g_tc_tmp_vis.pop(); return false, false; }
            }
        }
        let init_id = g_ast_node_ids[vd.inits_off as i64];
        let ok, _ = tc_const_int_value(init_id, v);
        g_tc_tmp_vis.pop();
        if !ok || tc_stopped() { return false, false; }
        if vd.type_id != NO_ID {
            let t = g_ast_types[vd.type_id as i64];
            if t.kind != TY_INT { return false, false; }
            if (v.flags & VALF_NOTCONST) != 0 {
                if !tc_fits_int_storage(v.litlo, false, t.storage) {
                    tc_error_node(nid, "constant does not fit annotated integer type");
                    return false, false;
                }
                v.ival = tc_wrap_storage(v.ival, t.storage);
                if t.storage == IS_U64 && v.ival < 0 { v.flags = v.flags | VALF_UNS; }
                else { v.flags = v.flags & (~VALF_UNS); }
                v.flags = v.flags & (~VALF_NOTCONST);
            }
            if !tc_fits_int_storage(v.ival, (v.flags & VALF_UNS) != 0, t.storage) {
                g_tc_msg.clear();
                g_tc_msg.append("constant ");
                tc_append_const_str(g_tc_msg, v.ival, (v.flags & VALF_UNS) != 0);
                g_tc_msg.append(" does not fit ");
                tc_append_type_str(g_tc_msg, vd.type_id);
                tc_error_node(nid, g_tc_msg[..]);
                return false, false;
            }
            v.type_id = tc_plain_of(vd.type_id);
            if t.storage == IS_U64 && v.ival < 0 { v.flags = v.flags | VALF_UNS; }
            else { v.flags = v.flags & (~VALF_UNS); }
        }
        return true, false;
    }
    if n.kind == NK_UNARY {
        if n.op != TK_MINUS && n.op != TK_BITNOT { return false, false; }
        let ok, lit = tc_const_int_value(n.a, v);
        if !ok || tc_stopped() { return false, false; }
        var adapts = lit;
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let cn = g_ast_nodes[n.a as i64];
            let gn = tc_lookup_global(ast_str(cn.text), ast_str(cn.ns));
            if gn != NO_ID && g_ast_vardecls[g_ast_nodes[gn as i64].b as i64].type_id == NO_ID {
                adapts = true;
            }
        }
        let s = g_ast_types[v.type_id as i64].storage;
        let imin: i64 = -9223372036854775807 - 1;
        if n.op == TK_MINUS {
            if (v.flags & VALF_UNS) != 0 && (!lit || v.ival != imin) {
                tc_error_node(nid, "negated constant too large for i64");
                return false, false;
            }
            if !lit && ast_int_is_unsigned(s) {
                g_tc_msg.clear();
                g_tc_msg.append("cannot negate a value of unsigned type ");
                tc_append_type_str(g_tc_msg, v.type_id);
                tc_error_node(nid, g_tc_msg[..]);
                return false, false;
            }
            if (v.flags & VALF_UNS) == 0 && v.ival == imin {
                tc_error_node(nid, "signed overflow in constant expression");
                return false, false;
            }
            v.ival = (0 - (v.ival as! u64)) as! i64;
            if lit { v.type_id = g_tc_prim_ints[IS_I64 as i64]; }
            v.flags = v.flags & (~(VALF_UNS | VALF_NOTCONST));
        } else if adapts && s == IS_I64 && (v.flags & VALF_NOTCONST) == 0 && v.ival >= 0 {
            v.flags = v.flags | VALF_NOTCONST;
            v.litlo = v.ival;
            v.lithi = v.ival;
            v.ival = ~v.ival;
        } else {
            v.ival = ~v.ival;
            let bits = tc_int_bits(s);
            if ast_int_is_unsigned(s) && bits < 64 {
                v.ival = ((v.ival as! u64) & (((1 as u64) << (bits as u64)) - 1)) as! i64;
            }
            if s == IS_U64 && v.ival < 0 { v.flags = v.flags | VALF_UNS; }
            else { v.flags = v.flags & (~VALF_UNS); }
            v.flags = v.flags & (~VALF_NOTCONST);
        }
        if !tc_fits_int_storage(v.ival, (v.flags & VALF_UNS) != 0, g_ast_types[v.type_id as i64].storage) {
            tc_error_node(nid, "signed overflow in constant expression");
            return false, false;
        }
        return true, lit;
    }
    if n.kind == NK_BINARY {
        let op = n.op;
        if op != TK_PLUS && op != TK_MINUS && op != TK_MUL && op != TK_DIV && op != TK_MOD &&
           op != TK_BITAND && op != TK_BITOR && op != TK_XOR && op != TK_SHL && op != TK_SHR {
            return false, false;
        }
        var lv = TcVal {};
        var rv = TcVal {};
        let lok, llit = tc_const_int_value(n.a, lv);
        if !lok || tc_stopped() { return false, false; }
        let rok, rlit = tc_const_int_value(n.b, rv);
        if !rok || tc_stopped() { return false, false; }
        if op == TK_SHL || op == TK_SHR {
            v.type_id = lv.type_id;
        } else {
            var lf = lv;
            var rf = rv;
            if !llit { lf.ck = CK_NONE; }
            if !rlit { rf.ck = CK_NONE; }
            v.type_id = tc_unify_numeric(nid, op, lf, rf, lv.type_id, rv.type_id);
            if tc_stopped() { return false, false; }
        }
        let imin: i64 = -9223372036854775807 - 1;
        if op == TK_DIV && !ast_int_is_unsigned(g_ast_types[v.type_id as i64].storage) &&
           lv.ival == imin && rv.ival == -1 {
            tc_error_node(nid, "constant division overflow");
            return false, false;
        }
        tc_fold_int(op, lv, rv, v, nid);
        if tc_stopped() { return false, false; }
        if v.ck != CK_INT {
            tc_error_node(nid, "signed overflow in constant expression");
            return false, false;
        }
        return true, llit && rlit;
    }
    if n.kind == NK_DOT && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        let bi = comp_lookup_builtin(ast_str(n.text));
        if bi != B_LEN && bi != B_CAP { return false, false; }
        let obj = g_ast_nodes[n.a as i64];
        let onm = ast_str(obj.text);
        if sh_find_sub(onm, 0, "::") < 0 && g_tc_topdecl_depth == 0 && g_tc_frames.len > 0 {
            var max_idx: i32 = if g_tc_const_frame_lim >= 0 { g_tc_const_var_lim } else { -1 };
            var fi = if g_tc_const_frame_lim >= 0 && g_tc_const_frame_lim < (g_tc_frames.len as i32) {
                g_tc_const_frame_lim
            } else {
                (g_tc_frames.len - 1) as i32
            };
            while fi >= 0 {
                let fr = g_tc_frames[fi as i64];
                var lim = if fi == (g_tc_frames.len - 1) as i32 {
                    g_tc_scope_vars.len as i32
                } else {
                    g_tc_frames[(fi + 1) as i64].var_base
                };
                if max_idx >= 0 && max_idx < lim { lim = max_idx; }
                var vi2 = lim - 1;
                while vi2 >= fr.var_base {
                    let lvd = g_tc_vars[g_tc_scope_vars[vi2 as i64] as i64];
                    if ast_span_eq_str(lvd.name, onm) {
                        g_tc_msg.clear();
                        if g_tc_const_what.len > 0 { g_tc_msg.append(ast_str(g_tc_const_what)); }
                        else { g_tc_msg.append("constant"); }
                        g_tc_msg.push(' ');
                        g_tc_msg.append(onm);
                        g_tc_msg.append(" names a local variable, not a constant");
                        tc_error_node(nid, g_tc_msg[..]);
                        return false, false;
                    }
                    vi2 -= 1;
                }
                max_idx = fr.lex_var_limit;
                fi = fr.lex_frame;
            }
        }
        let gnode = tc_lookup_global(onm, ast_str(obj.ns));
        if gnode == NO_ID { return false, false; }
        var vi: i64 = 0;
        while vi < g_tc_tmp_vis.len {
            if g_tc_tmp_vis[vi] == gnode {
                g_tc_msg.clear();
                g_tc_msg.append("cycle in constant initializer: ");
                g_tc_msg.append(ast_str(obj.text));
                tc_error_node(nid, g_tc_msg[..]);
                return false, false;
            }
            vi += 1;
        }
        g_tc_tmp_vis.push(gnode);
        let gn = g_ast_nodes[gnode as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        if vd.type_id != NO_ID {
            let gt = g_ast_types[vd.type_id as i64];
            if gt.kind == TY_ARRAY {
                if bi == B_LEN && gt.akind == AK_FIXED {
                    let sz = tc_array_size(vd.type_id);
                    g_tc_tmp_vis.pop();
                    if tc_stopped() { return false, false; }
                    v.type_id = g_tc_prim_ints[IS_I64 as i64];
                    v.ck = CK_INT;
                    v.ival = sz;
                    return true, false;
                }
                if bi == B_CAP && gt.akind == AK_LIMITED && gt.size_expr != NO_ID {
                    let sz = tc_array_size(vd.type_id);
                    g_tc_tmp_vis.pop();
                    if tc_stopped() { return false, false; }
                    v.type_id = g_tc_prim_ints[IS_I64 as i64];
                    v.ck = CK_INT;
                    v.ival = sz;
                    return true, false;
                }
            }
        } else if vd.inits_len == 1 {
            // Global initialized from an array/string literal or another fixed-size global
            let gvid_e = if gnode < g_tc_nsym.len { g_tc_nsym[gnode as i64] } else { NO_ID };
            if g_tc_const_use_at != NO_ID && g_tc_const_use_named == NO_ID && gvid_e != NO_ID {
                g_tc_const_use_named = gvid_e;
            }
            let init_id = g_ast_node_ids[vd.inits_off as i64];
            let init_n = g_ast_nodes[init_id as i64];
            if bi == B_LEN && init_n.kind == NK_STRLIT {
                g_tc_tmp_vis.pop();
                if g_tc_const_use_at != NO_ID && gvid_e != NO_ID {
                    tc_rely_on_extent(g_tc_const_use_at, g_tc_const_use_named, gvid_e, false);
                    if tc_stopped() { return false, false; }
                }
                v.type_id = g_tc_prim_ints[IS_I64 as i64];
                v.ck = CK_INT;
                v.ival = init_n.text.len;
                return true, false;
            }
            if bi == B_LEN && init_n.kind == NK_ARRAYLIT && (init_n.flags & NF_FLAG1) == 0 {
                if (init_n.flags & NF_FLAG0) != 0 {
                    var cntv = TcVal {};
                    let ok, _ = tc_const_int_value(init_n.b, cntv);
                    g_tc_tmp_vis.pop();
                    if ok && !tc_stopped() {
                        if g_tc_const_use_at != NO_ID && gvid_e != NO_ID {
                            tc_rely_on_extent(g_tc_const_use_at, g_tc_const_use_named, gvid_e, false);
                            if tc_stopped() { return false, false; }
                        }
                        v.type_id = g_tc_prim_ints[IS_I64 as i64];
                        v.ck = CK_INT;
                        v.ival = cntv.ival;
                        return true, false;
                    }
                    return false, false;
                } else {
                    g_tc_tmp_vis.pop();
                    if g_tc_const_use_at != NO_ID && gvid_e != NO_ID {
                        tc_rely_on_extent(g_tc_const_use_at, g_tc_const_use_named, gvid_e, false);
                        if tc_stopped() { return false, false; }
                    }
                    v.type_id = g_tc_prim_ints[IS_I64 as i64];
                    v.ck = CK_INT;
                    v.ival = init_n.b;
                    return true, false;
                }
            }
            if init_n.kind == NK_IDENT {
                let synth_dot = ast_new_node(AstNode {
                    kind:    NK_DOT,
                    fileidx: n.fileidx,
                    line:    n.line,
                    col:     n.col,
                    a:       init_id,
                    text:    n.text,
                });
                tc_ensure_node_tables();
                let ok, is_l = tc_const_int_value(synth_dot, v);
                g_tc_tmp_vis.pop();
                if ok && !tc_stopped() && g_tc_const_use_at != NO_ID && gvid_e != NO_ID {
                    tc_rely_on_extent(g_tc_const_use_at, g_tc_const_use_named, gvid_e, bi == B_CAP);
                    if tc_stopped() { return false, false; }
                }
                return ok, is_l;
            }
        }
        g_tc_tmp_vis.pop();
        return false, false;
    }
    return false, false;
}

recursive fn tc_const_int(nid: u32) -> bool, i64 {
    var v = TcVal {};
    let saved = g_tc_tmp_vis.len;
    let saved_at = g_tc_const_use_at;
    let saved_nm = g_tc_const_use_named;
    if g_tc_const_use_at == NO_ID {
        g_tc_const_use_at = nid;
        g_tc_const_use_named = NO_ID;
    }
    let ok, _ = tc_const_int_value(nid, v);
    g_tc_const_use_at = saved_at;
    g_tc_const_use_named = saved_nm;
    if g_tc_tmp_vis.len > saved { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - saved); }
    return ok, v.ival;
}

recursive fn tc_const_int_or_error(nid: u32, ctx: const u8[:]) -> i64 {
    let saved_what = g_tc_const_what;
    g_tc_const_what = ast_text_add(ctx);
    let ok, val = tc_const_int(nid);
    g_tc_const_what = saved_what;
    if tc_stopped() { return 0; }
    if !ok {
        g_tc_msg.clear();
        g_tc_msg.append("constant integer expression expected for ");
        g_tc_msg.append(ctx);
        tc_error_node(nid, g_tc_msg[..]);
        return 0;
    }
    return val;
}

fn tc_const_no_fit_error(at: u32, v: TcVal, dst_id: u32) {
    let dt_f = g_ast_types[dst_id as i64];
    g_tc_msg.clear();
    if (v.flags & VALF_NOTCONST) != 0 && dt_f.storage != IS_VARINT {
        g_tc_msg.append("~");
        sh_append_i64(g_tc_msg, v.litlo);
        g_tc_msg.append(" does not fit ");
        tc_append_type_str(g_tc_msg, dst_id);
        g_tc_msg.append(": ");
        sh_append_i64(g_tc_msg, v.litlo);
        g_tc_msg.append(" does not");
    } else if (v.flags & VALF_FLEXINT) != 0 && dt_f.storage != IS_VARINT && v.litlo != v.lithi {
        g_tc_msg.append("the constants ");
        tc_append_const_str(g_tc_msg, v.litlo, (v.flags & VALF_UNS) != 0);
        g_tc_msg.append(" to ");
        tc_append_const_str(g_tc_msg, v.lithi, (v.flags & VALF_UNS) != 0);
        g_tc_msg.append(" it is computed from do not all fit ");
        tc_append_type_str(g_tc_msg, dst_id);
    } else if (v.flags & VALF_LITINT) != 0 && dt_f.storage != IS_VARINT && v.litlo != v.lithi {
        g_tc_msg.append("the branches' constants ");
        tc_append_const_str(g_tc_msg, v.litlo, (v.flags & VALF_UNS) != 0);
        g_tc_msg.append(" to ");
        tc_append_const_str(g_tc_msg, v.lithi, (v.flags & VALF_UNS) != 0);
        g_tc_msg.append(" do not all fit ");
        tc_append_type_str(g_tc_msg, dst_id);
    } else {
        g_tc_msg.append("constant ");
        tc_append_const_str(g_tc_msg, if v.ck == CK_INT { v.ival } else { v.litlo }, (v.flags & VALF_UNS) != 0);
        g_tc_msg.append(" does not fit ");
        tc_append_type_str(g_tc_msg, dst_id);
    }
    tc_error_node(at, g_tc_msg[..]);
}

recursive fn tc_array_size(tid: u32) -> i64 {
    if tid == NO_ID { return -1; }
    let t = g_ast_types[tid as i64];
    let det = t.detail_id as i64;
    if det >= g_tc_ty_size.len { tc_ensure_type_tables(); }
    let cur = g_tc_ty_size[det];
    if cur < 0 && t.size_expr != NO_ID {
        let what = if t.akind == AK_LIMITED { "array capacity" } else { "array size" };
        let saved_cw_a = g_tc_const_what;
        let v = tc_const_int_or_error(t.size_expr, what);
        g_tc_const_what = saved_cw_a;
        if tc_stopped() { return -1; }
        if v < 0 {
            tc_error_node(t.size_expr, "array size cannot be negative");
            return -1;
        }
        g_tc_ty_size[det] = v;
        return v;
    }
    return cur;
}

// ============================================================================
// Type Equality (`TypeEq`, `TopConstEq`, `TypeArgsEq`, `LoadedTypeEq`)
// ============================================================================

fn tc_same_index(a: AstType, b: AstType) -> bool {
    let aix = (a.flags & TYF_HAS_IX) != 0;
    let bix = (b.flags & TYF_HAS_IX) != 0;
    if aix != bix { return false; }
    if !aix { return true; }
    if ((a.flags & TYF_IX_UPTO) != 0) != ((b.flags & TYF_IX_UPTO) != 0) { return false; }
    let ad = a.detail_id as i64;
    let bd = b.detail_id as i64;
    let ap = if ad < g_tc_ty_pool.len { g_tc_ty_pool[ad] } else { NO_ID };
    let bp = if bd < g_tc_ty_pool.len { g_tc_ty_pool[bd] } else { NO_ID };
    if ap != NO_ID || bp != NO_ID {
        if ap != bp { return false; }
        return ast_span_eq(a.name, b.name);
    }
    return ast_span_eq(a.name, b.name) && ast_span_eq(a.ns, b.ns);
}

recursive fn tc_type_args_eq(a_off: u32, a_len: u32, b_off: u32, b_len: u32) -> bool {
    if a_len != b_len { return false; }
    var i: u32 = 0;
    while i < a_len {
        if !tc_type_eq(g_ast_type_ids[(a_off + i) as i64], g_ast_type_ids[(b_off + i) as i64]) {
            return false;
        }
        i += 1;
    }
    return true;
}

recursive fn tc_type_eq(a_id: u32, b_id: u32) -> bool {
    if a_id == b_id { return true; }
    if a_id == NO_ID || b_id == NO_ID { return false; }
    let a = g_ast_types[a_id as i64];
    let b = g_ast_types[b_id as i64];
    if a.kind != b.kind { return false; }
    if ((a.flags & TYF_CONST) != 0) != ((b.flags & TYF_CONST) != 0) { return false; }
    if ((a.flags & TYF_OWNS) != 0) != ((b.flags & TYF_OWNS) != 0) { return false; }
    let k = a.kind;
    if k == TY_INT {
        return a.storage == b.storage && tc_same_index(a, b);
    }
    if k == TY_FLT { return a.storage == b.storage; }
    if k == TY_BOOL || k == TY_VOID || k == TY_FN { return true; }
    if k == TY_SPEC_SEQ {
        if a.args_len == 0 || b.args_len == 0 { return true; }
        return tc_type_eq(a.sub, b.sub);
    }
    if k == TY_SPEC_MAP {
        if a.args_len == 0 || b.args_len == 0 { return true; }
        return tc_type_args_eq(a.args_off, a.args_len, b.args_off, b.args_len);
    }
    if k == TY_STRUCT {
        if a.sub != b.sub { return false; }
        if a.args_len == 0 && b.args_len == 0 { return true; }
        if a_id < g_tc_ty_inst.len && b_id < g_tc_ty_inst.len {
            let sia = g_tc_ty_inst[a_id as i64];
            let sib = g_tc_ty_inst[b_id as i64];
            if sia != NO_ID && sib != NO_ID { return sia == sib; }
        }
        return tc_type_args_eq(a.args_off, a.args_len, b.args_off, b.args_len);
    }
    if k == TY_ENUM {
        if a.sub != b.sub { return false; }
        if ((a.flags & TYF_VARMODE) != 0) != ((b.flags & TYF_VARMODE) != 0) { return false; }
        if a.args_len == 0 && b.args_len == 0 { return true; }
        if a_id < g_tc_ty_inst.len && b_id < g_tc_ty_inst.len {
            let eia = g_tc_ty_inst[a_id as i64];
            let eib = g_tc_ty_inst[b_id as i64];
            if eia != NO_ID && eib != NO_ID { return eia == eib; }
        }
        return tc_type_args_eq(a.args_off, a.args_len, b.args_off, b.args_len);
    }
    if k == TY_ARRAY {
        if a.akind != b.akind || !tc_type_eq(a.sub, b.sub) { return false; }
        if a.akind == AK_FIXED {
            return tc_array_size(a_id) == tc_array_size(b_id);
        }
        if a.akind == AK_VAR {
            let la = if a.storage < 0 { IS_U32 } else { a.storage };
            let lb = if b.storage < 0 { IS_U32 } else { b.storage };
            return la == lb;
        }
        if a.akind == AK_LIMITED {
            let sa = if a.size_expr != NO_ID { tc_array_size(a_id) } else { -1 };
            let sb = if b.size_expr != NO_ID { tc_array_size(b_id) } else { -1 };
            return sa == sb;
        }
        return true;
    }
    if k == TY_SLICE { return tc_type_eq(a.sub, b.sub); }
    if k == TY_REF {
        if ((a.flags & TYF_OPTIONAL) != 0) != ((b.flags & TYF_OPTIONAL) != 0) { return false; }
        if a.storage != b.storage { return false; }
        let ap = if a.detail_id < g_tc_ty_pool.len { g_tc_ty_pool[a.detail_id as i64] } else { NO_ID };
        let bp = if b.detail_id < g_tc_ty_pool.len { g_tc_ty_pool[b.detail_id as i64] } else { NO_ID };
        if ap != bp { return false; }
        if !ast_span_eq(a.name, b.name) { return false; }
        return tc_type_eq(a.sub, b.sub);
    }
    if k == TY_VARIANT {
        return a.variant_idx == b.variant_idx && tc_same_adt(a.sub, b.sub);
    }
    if k == TY_GENERIC {
        let ao = if a.detail_id < g_tc_ty_opaque.len { g_tc_ty_opaque[a.detail_id as i64] != 0 } else { false };
        let bo = if b.detail_id < g_tc_ty_opaque.len { g_tc_ty_opaque[b.detail_id as i64] != 0 } else { false };
        if ao || bo { return a.detail_id == b.detail_id; }
        return ast_span_eq(a.name, b.name);
    }
    if k == TY_TASK {
        return tc_type_args_eq(a.args_off, a.args_len, b.args_off, b.args_len);
    }
    if k == TY_CALLABLE {
        let ai = (a.flags & TYF_CALLABLE_INLINE) != 0;
        let bi = (b.flags & TYF_CALLABLE_INLINE) != 0;
        if ai != bi { return false; }
        if ai {
            let aok, acap = tc_const_int(a.size_expr);
            let bok, bcap = tc_const_int(b.size_expr);
            if !aok || !bok || acap != bcap { return false; }
        }
        return tc_type_args_eq(a.args_off, a.args_len, b.args_off, b.args_len) &&
               tc_type_args_eq(a.rets_off, a.rets_len, b.rets_off, b.rets_len);
    }
    return false;
}

fn tc_is_opaque(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_GENERIC && t.detail_id < g_tc_ty_opaque.len && g_tc_ty_opaque[t.detail_id as i64] != 0;
}

recursive fn tc_has_opaque(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_GENERIC {
        return t.detail_id < g_tc_ty_opaque.len && g_tc_ty_opaque[t.detail_id as i64] != 0;
    }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_ARRAY {
        return tc_has_opaque(t.sub);
    }
    if t.kind == TY_STRUCT || t.kind == TY_ENUM || t.kind == TY_TASK {
        var i: u32 = 0;
        while i < t.args_len {
            if tc_has_opaque(g_ast_type_ids[(t.args_off + i) as i64]) { return true; }
            i += 1;
        }
    }
    return false;
}

fn tc_opaque_type(name: const u8[:]) -> u32 {
    let tid = tc_new_type(AstType {
        kind: TY_GENERIC,
        name: ast_text_add(name),
    });
    tc_ensure_type_tables();
    let did = g_ast_types[tid as i64].detail_id;
    g_tc_ty_opaque[did as i64] = 1;
    return tid;
}

fn tc_opaque_member() -> u32 {
    if g_tc_opaque_member == NO_ID {
        g_tc_opaque_member = tc_opaque_type("?");
    }
    return g_tc_opaque_member;
}

fn tc_top_const_eq(a_id: u32, b_id: u32) -> bool {
    if a_id == b_id { return true; }
    if a_id == NO_ID || b_id == NO_ID { return false; }
    let acq = (g_ast_types[a_id as i64].flags & TYF_CONST) != 0;
    let bcq = (g_ast_types[b_id as i64].flags & TYF_CONST) != 0;
    if acq == bcq { return tc_type_eq(a_id, b_id); }
    return tc_type_eq(tc_plain_of(a_id), tc_plain_of(b_id));
}

fn tc_same_adt(a_id: u32, b_id: u32) -> bool {
    let a = g_ast_types[a_id as i64];
    let b = g_ast_types[b_id as i64];
    return a.sub == b.sub && tc_type_args_eq(a.args_off, a.args_len, b.args_off, b.args_len);
}

fn tc_loaded_type_eq(t_id: u32, of_id: u32) -> bool {
    let t = g_ast_types[t_id as i64];
    if t.kind == TY_INT && t.storage == IS_VARINT {
        return tc_type_eq(g_tc_prim_ints[IS_I64 as i64], of_id);
    }
    if (t.flags & TYF_CONST) != 0 && !tc_is_ref_or_slice(t_id) {
        return tc_type_eq(tc_plain_of(t_id), of_id);
    }
    if tc_is_rel_ref(t_id) {
        let o = g_ast_types[of_id as i64];
        if o.kind != TY_REF || o.storage >= 0 { return false; }
        if ((t.flags & TYF_CONST) != 0) != ((o.flags & TYF_CONST) != 0) { return false; }
        if ((t.flags & TYF_OPTIONAL) != 0) != ((o.flags & TYF_OPTIONAL) != 0) { return false; }
        if ((t.flags & TYF_OWNS) != 0) != ((o.flags & TYF_OWNS) != 0) { return false; }
        return tc_type_eq(t.sub, o.sub);
    }
    return tc_type_eq(t_id, of_id);
}

// ============================================================================
// Generic Substitution (Zero-Allocation Scratch Stack)
// ============================================================================

fn tc_lookup_binding(name: const u8[:]) -> u32 {
    if g_tc_frames.len == 0 { return NO_ID; }
    var sp = g_tc_frames[g_tc_frames.len - 1].lex_spec;
    while sp != NO_ID {
        let spec = g_tc_specs[sp as i64];
        if spec.fn_id == NO_ID || g_ast_fns[spec.fn_id as i64].deco_layer == NO_ID {
            var i: u32 = 0;
            while i < spec.bindings_len {
                let b = g_tc_binds[(spec.bindings_off + i) as i64];
                if ast_span_eq_str(b.name, name) { return b.type_id; }
                i += 1;
            }
        }
        sp = spec.lex_parent;
    }
    return NO_ID;
}

fn tc_lookup_binding_outer(name: const u8[:]) -> u32 {
    if g_tc_extra_on {
        var i = g_tc_extra_base;
        while i < g_tc_extra_bnds.len {
            if ast_span_eq_str(g_tc_extra_bnds[i].name, name) {
                return g_tc_extra_bnds[i].type_id;
            }
            i += 1;
        }
    }
    if g_tc_bindonly || g_tc_frames.len == 0 { return NO_ID; }
    return tc_lookup_binding(name);
}

fn tc_local_fn_visible(lf: TcOuterFn) -> bool {
    if g_tc_frames.len > 0 && lf.env_frame >= 0 {
        var in_lex = false;
        var fi = (g_tc_frames.len - 1) as i32;
        while fi >= 0 {
            if fi == lf.env_frame { in_lex = true; break; }
            fi = g_tc_frames[fi as i64].lex_frame;
        }
        if !in_lex { return false; }
    }
    if lf.declared { return true; }
    if g_tc_frames.len > 0 {
        let cur_decl_ser = g_tc_frames[g_tc_frames.len - 1].decl_scope_serial;
        if cur_decl_ser >= 0 && cur_decl_ser == lf.scope_serial { return true; }
    }
    return false;
}

fn tc_lookup_local_fn_first(name: const u8[:]) -> u32 {
    if g_tc_frames.len == 0 { return NO_ID; }
    let top = (g_tc_frames.len - 1) as i32;
    let fr = g_tc_frames[top as i64];
    var min_li: i64 = 0;
    if fr.isdefault {
        let sb = fr.scope_base as i64;
        if sb >= g_tc_scopes.len { return NO_ID; }
        min_li = g_tc_scopes[sb].fn_base;
    }
    var i = g_tc_local_fns.len - 1;
    while i >= min_li {
        let lf = g_tc_local_fns[i];
        if lf.env_frame == top && lf.declared && ast_span_eq_str(g_ast_fns[lf.fn_id as i64].name, name) {
            return lf.fn_id;
        }
        i -= 1;
    }
    if fr.isdefault { return NO_ID; }
    var fi = top;
    while fi >= 0 {
        let cfr = g_tc_frames[fi as i64];
        if cfr.has_decl_fns {
            var di: u32 = 0;
            while di < cfr.decl_fns_len {
                let ofn = g_tc_decl_fns[(cfr.decl_fns_off + di) as i64];
                if ast_span_eq_str(g_ast_fns[ofn.fn_id as i64].name, name) {
                    return ofn.fn_id;
                }
                di += 1;
            }
            return NO_ID;
        }
        let p = cfr.lex_frame;
        if p < 0 { return NO_ID; }
        var j = g_tc_local_fns.len - 1;
        while j >= 0 {
            let lf = g_tc_local_fns[j];
            if lf.env_frame == p && lf.declared && ast_span_eq_str(g_ast_fns[lf.fn_id as i64].name, name) {
                return lf.fn_id;
            }
            j -= 1;
        }
        fi = p;
    }
    return NO_ID;
}

fn tc_lookup_local_fn_entry(fn_id: u32) -> i64 {
    var i = g_tc_local_fns.len - 1;
    while i >= 0 {
        if g_tc_local_fns[i].fn_id == fn_id { return i; }
        i -= 1;
    }
    return -1;
}

fn tc_spec_has_type_binding(spec_id: u32, name: const u8[:]) -> bool {
    var sp = spec_id;
    while sp != NO_ID {
        let s = g_tc_specs[sp as i64];
        if s.fn_id == NO_ID || g_ast_fns[s.fn_id as i64].deco_layer == NO_ID {
            var bi: u32 = 0;
            while bi < s.bindings_len {
                if ast_span_eq_str(g_tc_binds[(s.bindings_off + bi) as i64].name, name) {
                    return true;
                }
                bi += 1;
            }
        }
        sp = s.lex_parent;
    }
    return false;
}

fn tc_check_default_scope_name(nid: u32, name: const u8[:], fn_only: bool) {
    if sh_find_sub(name, 0, "::") >= 0 || g_tc_frames.len == 0 { return; }
    var fi = (g_tc_frames.len - 1) as i32;
    while fi >= 0 && g_tc_frames[fi as i64].default_fn == NO_ID {
        fi = g_tc_frames[fi as i64].lex_frame;
    }
    if fi < 0 { return; }
    let fr = g_tc_frames[fi as i64];
    let f = g_ast_fns[fr.default_fn as i64];
    let pname = ast_str(g_ast_params[(f.params_off + (fr.default_param as u32)) as i64].name);
    if !fn_only {
        var pi: u32 = 0;
        while pi < f.params_len {
            if ast_span_eq_str(g_ast_params[(f.params_off + pi) as i64].name, name) {
                g_tc_msg.clear();
                g_tc_msg.append("the default of parameter ");
                g_tc_msg.append(pname);
                g_tc_msg.append(" of ");
                g_tc_msg.append(ast_str(f.qname));
                g_tc_msg.append(" names parameter ");
                g_tc_msg.append(name);
                g_tc_msg.append(", which a default cannot: it names what a top-level declaration can (§7.1)");
                tc_error_node(nid, g_tc_msg[..]);
                return;
            }
            pi += 1;
        }
    }
    var gi: u32 = 0;
    while gi < f.generics_len {
        if ast_span_eq_str(g_ast_gparams[(f.generics_off + gi) as i64].name, name) {
            if tc_lookup_binding_outer(name) == NO_ID {
                g_tc_msg.clear();
                g_tc_msg.append("the default of parameter ");
                g_tc_msg.append(pname);
                g_tc_msg.append(" of ");
                g_tc_msg.append(ast_str(f.qname));
                g_tc_msg.append(" names function value ");
                g_tc_msg.append(name);
                g_tc_msg.append(", which a default cannot: it names what a top-level declaration can (§7.1)");
                tc_error_node(nid, g_tc_msg[..]);
            }
            return;
        }
        gi += 1;
    }
    if (f.flags & FNF_NESTED) != 0 {
        let lfi = tc_lookup_local_fn_entry(fr.default_fn);
        var env_spec = NO_ID;
        if lfi >= 0 {
            let lf = g_tc_local_fns[lfi];
            env_spec = lf.env_spec;
            let ef = lf.env_frame;
            if !fn_only && ef >= 0 && ef < (g_tc_frames.len as i32) {
                var max_v = lf.var_limit;
                var cur_f = ef;
                while cur_f >= 0 {
                    let cfr = g_tc_frames[cur_f as i64];
                    var lim = if cur_f == (g_tc_frames.len - 1) as i32 {
                        g_tc_scope_vars.len as i32
                    } else {
                        g_tc_frames[(cur_f + 1) as i64].var_base
                    };
                    if max_v >= 0 && max_v < lim { lim = max_v; }
                    var vi = lim - 1;
                    while vi >= cfr.var_base {
                        if ast_span_eq_str(g_tc_vars[g_tc_scope_vars[vi as i64] as i64].name, name) {
                            g_tc_msg.clear();
                            g_tc_msg.append("the default of parameter ");
                            g_tc_msg.append(pname);
                            g_tc_msg.append(" of ");
                            g_tc_msg.append(ast_str(f.qname));
                            g_tc_msg.append(" names ");
                            g_tc_msg.append(name);
                            g_tc_msg.append(", a local where ");
                            g_tc_msg.append(ast_str(f.qname));
                            g_tc_msg.append(" is declared, which a default cannot: it names what a top-level declaration can (§7.1)");
                            tc_error_node(nid, g_tc_msg[..]);
                            return;
                        }
                        vi -= 1;
                    }
                    max_v = cfr.lex_var_limit;
                    cur_f = cfr.lex_frame;
                }
            }
            // Check nested functions visible at f's declaration site
            var li = g_tc_local_fns.len - 1;
            while li >= 0 {
                let olf = g_tc_local_fns[li];
                var on_chain = olf.env_frame < 0;
                if !on_chain {
                    var cf2 = ef;
                    while cf2 >= 0 {
                        if cf2 == olf.env_frame { on_chain = true; break; }
                        cf2 = g_tc_frames[cf2 as i64].lex_frame;
                    }
                }
                if on_chain && (olf.declared || olf.scope_serial == lf.scope_serial) &&
                   ast_span_eq_str(g_ast_fns[olf.fn_id as i64].name, name) {
                    g_tc_msg.clear();
                    g_tc_msg.append("the default of parameter ");
                    g_tc_msg.append(pname);
                    g_tc_msg.append(" of ");
                    g_tc_msg.append(ast_str(f.qname));
                    g_tc_msg.append(" names ");
                    g_tc_msg.append(name);
                    g_tc_msg.append(", a nested function, which a default cannot: it names what a top-level declaration can (§7.1)");
                    tc_error_node(nid, g_tc_msg[..]);
                    return;
                }
                li -= 1;
            }
        }
        var ofn = f.outer_fn;
        while ofn != NO_ID && ofn < (g_ast_fns.len as u32) {
            let of = g_ast_fns[ofn as i64];
            var ogi: u32 = 0;
            while ogi < of.generics_len {
                if ast_span_eq_str(g_ast_gparams[(of.generics_off + ogi) as i64].name, name) {
                    if !tc_spec_has_type_binding(env_spec, name) {
                        g_tc_msg.clear();
                        g_tc_msg.append("the default of parameter ");
                        g_tc_msg.append(pname);
                        g_tc_msg.append(" of ");
                        g_tc_msg.append(ast_str(f.qname));
                        g_tc_msg.append(" names function value ");
                        g_tc_msg.append(name);
                        g_tc_msg.append(", which a default cannot: it names what a top-level declaration can (§7.1)");
                        tc_error_node(nid, g_tc_msg[..]);
                    }
                    return;
                }
                ogi += 1;
            }
            ofn = of.outer_fn;
        }
    }
}

recursive fn tc_subst_args(off: u32, len: u32) -> bool, u32, u32 {
    if len == 0 { return false, 0, 0; }
    let base = g_tmp_types.len;
    var changed = false;
    var i: u32 = 0;
    while i < len {
        let orig = g_ast_type_ids[(off + i) as i64];
        let sub = tc_subst(orig);
        if tc_stopped() {
            if g_tmp_types.len > base { g_tmp_types.pop_n(g_tmp_types.len - base); }
            return false, 0, 0;
        }
        if sub != orig { changed = true; }
        g_tmp_types.push(sub);
        i += 1;
    }
    if !changed {
        g_tmp_types.pop_n(g_tmp_types.len - base);
        return false, off, len;
    }
    let noff, nlen = ast_commit_types(base);
    return true, noff, nlen;
}

recursive fn tc_subst_raw(tid: u32) -> u32 {
    if tid == NO_ID || tc_stopped() { return tid; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_GENERIC {
        if t.detail_id < g_tc_ty_opaque.len && g_tc_ty_opaque[t.detail_id as i64] != 0 {
            return tid;
        }
        if tid < g_clone_type_err.len && g_clone_type_err[tid as i64].len > 0 {
            tc_error_type(tid, ast_str(g_clone_type_err[tid as i64]));
            return tid;
        }
        let b = tc_lookup_binding_outer(ast_str(t.name));
        if b == NO_ID { return tid; }
        if t.args_len > 0 {
            g_tc_msg.clear();
            g_tc_msg.append("generic parameter ");
            g_tc_msg.append(ast_str(t.name));
            g_tc_msg.append(" takes no type arguments");
            tc_error_type(tid, g_tc_msg[..]);
            return tid;
        }
        if (t.flags & TYF_VARMODE) != 0 {
            let bt = g_ast_types[b as i64];
            if bt.kind != TY_ENUM {
                g_tc_msg.clear();
                g_tc_msg.append("variable mode (..) requires an ADT type, not ");
                tc_append_type_str(g_tc_msg, b);
                tc_error_type(tid, g_tc_msg[..]);
                return tid;
            }
            if (bt.flags & TYF_VARMODE) != 0 { return b; }
            var nt = bt;
            nt.flags = nt.flags | TYF_VARMODE;
            nt.fileidx = t.fileidx;
            nt.line = t.line;
            nt.col = t.col;
            nt.detail_id = NO_ID;
            return tc_new_type(nt);
        }
        return b;
    }
    if k == TY_STRUCT || k == TY_ENUM {
        let chg, noff, nlen = tc_subst_args(t.args_off, t.args_len);
        if !chg { return tid; }
        var nt = t;
        nt.args_off = noff;
        nt.args_len = nlen;
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    if k == TY_ARRAY {
        let sub = tc_subst(t.sub);
        if sub == t.sub { return tid; }
        var nt = t;
        nt.sub = sub;
        nt.detail_id = NO_ID;
        let nid = tc_new_type(nt);
        // Preserve already-evaluated size if any
        if t.detail_id < g_tc_ty_size.len && g_tc_ty_size[t.detail_id as i64] >= 0 {
            g_tc_ty_size[g_ast_types[nid as i64].detail_id as i64] = g_tc_ty_size[t.detail_id as i64];
        }
        return nid;
    }
    if k == TY_SLICE {
        let sub = tc_subst(t.sub);
        if sub == t.sub { return tid; }
        var nt = t;
        nt.sub = sub;
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    if k == TY_REF {
        let sub = tc_subst(t.sub);
        if sub == t.sub { return tid; }
        let st = g_ast_types[sub as i64];
        if st.kind == TY_REF && t.storage < 0 {
            if (t.flags & TYF_OPTIONAL) == 0 { return tc_load_type(sub); }
            if (st.flags & TYF_OPTIONAL) != 0 { return sub; }
            var nt = st;
            nt.flags = nt.flags | TYF_OPTIONAL;
            nt.fileidx = t.fileidx;
            nt.line = t.line;
            nt.col = t.col;
            nt.detail_id = NO_ID;
            return tc_new_type(nt);
        }
        var nt = t;
        nt.sub = sub;
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    if k == TY_VARIANT {
        let adt = tc_subst(t.sub);
        if adt == t.sub { return tid; }
        let at = g_ast_types[adt as i64];
        if at.kind != TY_ENUM {
            g_tc_msg.clear();
            g_tc_msg.append("variant type of non-ADT type ");
            tc_append_type_str(g_tc_msg, adt);
            tc_error_type(tid, g_tc_msg[..]);
            return tid;
        }
        let en = g_ast_enums[at.sub as i64];
        var vi: u32 = 0;
        var found = NO_ID;
        while vi < en.vars_len {
            if ast_span_eq(g_ast_variants[(en.vars_off + vi) as i64].name, t.name) {
                found = vi;
                break;
            }
            vi += 1;
        }
        if found == NO_ID {
            if en.broken { tc_abandon(); return tid; }
            g_tc_msg.clear();
            g_tc_msg.append("enum ");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append(" has no variant named ");
            g_tc_msg.append(ast_str(t.name));
            tc_error_type(tid, g_tc_msg[..]);
            return tid;
        }
        var nt = t;
        nt.sub = adt;
        nt.variant_idx = found;
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    if k == TY_FN || k == TY_CALLABLE {
        let achg, aoff, alen = tc_subst_args(t.args_off, t.args_len);
        let rchg, roff, rlen = tc_subst_args(t.rets_off, t.rets_len);
        if !achg && !rchg { return tid; }
        var nt = t;
        nt.args_off = aoff;
        nt.args_len = alen;
        nt.rets_off = roff;
        nt.rets_len = rlen;
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    if k == TY_TASK || k == TY_SPEC_SEQ || k == TY_SPEC_MAP {
        let achg, aoff, alen = tc_subst_args(t.args_off, t.args_len);
        if !achg { return tid; }
        var nt = t;
        nt.args_off = aoff;
        nt.args_len = alen;
        if k == TY_SPEC_SEQ && alen > 0 { nt.sub = g_ast_type_ids[aoff as i64]; }
        nt.detail_id = NO_ID;
        return tc_new_type(nt);
    }
    return tid;
}

recursive fn tc_subst(tid: u32) -> u32 {
    if tid == NO_ID || tc_stopped() { return tid; }
    let t = g_ast_types[tid as i64];
    var n = tc_subst_raw(tid);
    if tc_stopped() { return n; }
    if (t.flags & TYF_OWNS) != 0 { n = tc_with_ownership(n, true); }
    if (t.flags & TYF_CONST) != 0 && (g_ast_types[n as i64].flags & TYF_CONST) == 0 {
        n = tc_const_of(n);
    }
    if !tc_stopped() && g_ast_types[n as i64].kind == TY_ARRAY && g_ast_types[n as i64].size_expr != NO_ID {
        let _ = tc_array_size(n);
    }
    return n;
}

// ============================================================================
// Struct & Enum Instantiation, Size Classes, & Validation
// ============================================================================

fn tc_limit_nested_insts(tid: u32) {
    let t = g_ast_types[tid as i64];
    var cnt: i64 = 0;
    var i:   i64 = 0;
    while i < g_tc_typechain.len {
        let ct = g_ast_types[g_tc_typechain[i] as i64];
        if ct.kind == t.kind && ct.sub == t.sub { cnt += 1; }
        i += 1;
    }
    if cnt < TC_MAX_NESTED_SPECS { return; }
    g_tc_msg.clear();
    g_tc_msg.append("instantiating ");
    tc_append_type_str(g_tc_msg, tid);
    g_tc_msg.append(" would chain more than ");
    sh_append_i64(g_tc_msg, TC_MAX_NESTED_SPECS);
    g_tc_msg.append(" instantiations of ");
    let qn = if t.kind == TY_STRUCT { g_ast_structs[t.sub as i64].qname } else { g_ast_enums[t.sub as i64].qname };
    g_tc_msg.append(ast_str(qn));
    g_tc_msg.append(", each needed by the one before (");
    var printed: i64 = 0;
    i = 0;
    while i < g_tc_typechain.len && printed < 3 {
        let ct = g_ast_types[g_tc_typechain[i] as i64];
        if ct.kind == t.kind && ct.sub == t.sub {
            tc_append_type_str(g_tc_msg, g_tc_typechain[i]);
            g_tc_msg.append(", ");
            printed += 1;
        }
        i += 1;
    }
    g_tc_msg.append("...): a generic type must reach a finite set of instantiations (§3.2)");
    tc_error_type(tid, g_tc_msg[..]);
}

fn tc_zero_size_kind(tid: u32) -> const u8[:] {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_VARIANT {
        let en_ty = g_ast_types[t.sub as i64];
        let en = g_ast_enums[en_ty.sub as i64];
        let v = g_ast_variants[(en.vars_off + t.variant_idx) as i64];
        if tc_empty_layout(v.fields_off, v.fields_len) {
            return "a variant type with no fields";
        }
    }
    if t.kind == TY_ARRAY && (t.akind == AK_FIXED || t.akind == AK_LIMITED) {
        if tc_array_size(tid) == 0 {
            return "a zero-length array";
        }
    }
    return "";
}

recursive fn tc_has_ownership(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 { g_tc_has_ownership = true; return true; }
    if t.kind == TY_STRUCT {
        let st = g_ast_structs[t.sub as i64];
        if st.task_join != NO_ID { g_tc_has_ownership = true; return true; }
        if st.closure_fn != NO_ID {
            let si = tc_get_struct_inst(tid);
            if si != NO_ID && g_tc_sinsts[si as i64].owns { g_tc_has_ownership = true; return true; }
        }
    }
    return false;
}

recursive fn tc_has_rel_ref(tid: u32, inpool: bool) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF {
        if t.storage < 0 { return false; }
        return inpool || t.name.len == 0;
    }
    if t.kind == TY_ARRAY { return tc_has_rel_ref(t.sub, inpool); }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && tc_has_rel_ref(ft, inpool) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_has_rel_ref(ft, inpool) { return true; }
                fi += 1;
            }
            vi += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && tc_has_rel_ref(ft, inpool) { return true; }
            fi += 1;
        }
        return false;
    }
    return false;
}

recursive fn tc_holds_index_t(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return (t.flags & TYF_HAS_IX) != 0; }
    if t.kind == TY_ARRAY || t.kind == TY_SLICE { return tc_holds_index_t(t.sub); }
    if t.kind == TY_REF { return tc_holds_index_t(t.sub); }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && tc_holds_index_t(ft) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_holds_index_t(ft) { return true; }
                fi += 1;
            }
            vi += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && tc_holds_index_t(ft) { return true; }
            fi += 1;
        }
        return false;
    }
    return false;
}

recursive fn tc_holds_plain_ref(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let ti = tid as i64;
    let tk0 = g_ast_types[ti].kind;
    if tk0 == TY_INT || tk0 == TY_FLT || tk0 == TY_BOOL || tk0 == TY_VOID || tk0 == TY_FN ||
       tk0 == TY_SPEC_SEQ || tk0 == TY_SPEC_MAP { return false; }
    if ti < g_tc_hpr_cache.len {
        let cv = g_tc_hpr_cache[ti];
        if cv != 0 { return cv == 2; }
    }
    let t = g_ast_types[ti];
    var res = false;
    if t.kind == TY_SLICE || t.kind == TY_CALLABLE {
        res = true;
    } else if t.kind == TY_REF {
        res = t.storage < 0;
    } else if t.kind == TY_ARRAY {
        res = tc_holds_plain_ref(t.sub);
    } else if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID && tc_holds_plain_ref(ft) { res = true; break; }
                i += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            var vi: u32 = 0;
            while vi < inst.vft_len && !res {
                let run = g_tc_vruns[(inst.vft_off + vi) as i64];
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID && tc_holds_plain_ref(ft) { res = true; break; }
                    fi += 1;
                }
                vi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let inst = g_tc_einsts[ei as i64];
            let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_holds_plain_ref(ft) { res = true; break; }
                fi += 1;
            }
        }
    }
    if g_tc_typesbuild == 0 && !tc_stopped() && tc_stable_ready(tid) {
        if ti >= g_tc_hpr_cache.len {
            let target = g_ast_types.len;
            while g_tc_hpr_cache.len < target { g_tc_hpr_cache.push(0); }
        }
        if ti < g_tc_hpr_cache.len { g_tc_hpr_cache[ti] = if res { 2 } else { 1 }; }
    }
    return res;
}

recursive fn tc_holds_limited_array(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        return t.akind == AK_LIMITED || tc_holds_limited_array(t.sub);
    }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && tc_holds_limited_array(ft) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_holds_limited_array(ft) { return true; }
                fi += 1;
            }
            vi += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && tc_holds_limited_array(ft) { return true; }
            fi += 1;
        }
        return false;
    }
    return false;
}

recursive fn tc_class_of(tid: u32) -> u8 {
    if tid == NO_ID || tc_stopped() { return SC_FIXED; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT {
        return if t.storage == IS_VARINT { SC_VARIABLE } else { SC_FIXED };
    }
    if k == TY_REF {
        return if t.storage == IS_VARINT { SC_VARIABLE } else { SC_FIXED };
    }
    if k == TY_FLT || k == TY_BOOL || k == TY_SLICE || k == TY_SPEC_SEQ || k == TY_SPEC_MAP { return SC_FIXED; }
    if k == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return SC_FIXED; }
        let inst = g_tc_sinsts[si as i64];
        if !inst.validated {
            g_tc_msg.clear();
            g_tc_msg.append("struct ");
            g_tc_msg.append(ast_str(g_ast_structs[inst.st_id as i64].name));
            g_tc_msg.append(" contains itself by value");
            tc_error_type(tid, g_tc_msg[..]);
            return SC_FIXED;
        }
        return inst.sclass;
    }
    if k == TY_ENUM {
        if (t.flags & TYF_VARMODE) == 0 { return SC_FIXED; }
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return SC_FIXED; }
        let inst = g_tc_einsts[ei as i64];
        if !inst.validated {
            g_tc_msg.clear();
            g_tc_msg.append("enum ");
            g_tc_msg.append(ast_str(g_ast_enums[inst.en_id as i64].name));
            g_tc_msg.append(" contains itself by value");
            tc_error_type(tid, g_tc_msg[..]);
            return SC_FIXED;
        }
        return inst.varclass;
    }
    if k == TY_ARRAY {
        if t.akind == AK_FIXED { return SC_FIXED; }
        if t.akind == AK_VAR { return SC_VARIABLE; }
        if t.akind == AK_LIMITED {
            return if tc_array_size(tid) >= 0 { SC_FIXED } else { SC_VARIABLE };
        }
        return SC_RESIZABLE;
    }
    if k == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return SC_FIXED; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var c:  u8  = SC_FIXED;
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID {
                let fc = tc_class_of(ft);
                if fc > c { c = fc; }
            }
            fi += 1;
        }
        return c;
    }
    return SC_FIXED;
}

recursive fn tc_is_flat(tid: u32) -> bool {
    if tid == NO_ID || tc_stopped() { return true; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 { return false; }
    if t.kind == TY_REF || t.kind == TY_SLICE { return false; }
    if t.kind == TY_CALLABLE { return (t.flags & TYF_CALLABLE_INLINE) != 0; }
    if t.kind == TY_STRUCT {
        if g_ast_structs[t.sub as i64].task_join != NO_ID || g_ast_structs[t.sub as i64].is_root {
            return false;
        }
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return true; }
        return g_tc_sinsts[si as i64].flat;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return true; }
        return g_tc_einsts[ei as i64].flat;
    }
    if t.kind == TY_ARRAY { return tc_is_flat(t.sub); }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return true; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_is_flat(ft) { return false; }
            fi += 1;
        }
        return true;
    }
    return true;
}

fn tc_task_shared_storage(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let sc = tc_class_of(tid);
    if sc == SC_ROOT { return false; }
    return sc == SC_RESIZABLE || tc_holds_limited_array(tid);
}

fn tc_task_input_lifetime(vid: u32, spec_id: u32) -> bool {
    if vid == NO_ID || vid >= (g_tc_vars.len as u32) || spec_id == NO_ID || spec_id >= (g_tc_specs.len as u32) {
        return false;
    }
    let sp = g_tc_specs[spec_id as i64];
    if sp.fn_id == NO_ID || (g_ast_fns[sp.fn_id as i64].flags2 & FNF2_TASK_STAGE) == 0 || sp.params_len == 0 {
        return false;
    }
    let vd = g_tc_vars[vid as i64];
    if vid == g_tc_var_ids[sp.params_off as i64] && ast_span_eq_str(vd.name, "closure#env") {
        return true;
    }
    return (vd.flags & VF_TASK_INPUT_ROOT) != 0 && vd.owner_spec == spec_id;
}

recursive fn tc_contains_index_type_walk(tid: u32, vbase: i64) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return (t.flags & TYF_HAS_IX) != 0; }
    if t.kind == TY_ARRAY || t.kind == TY_SLICE || t.kind == TY_REF {
        return tc_contains_index_type_walk(t.sub, vbase);
    }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let tag = 0x40000000 | si;
        var vi = vbase;
        while vi < g_tc_tmp_vis.len { if g_tc_tmp_vis[vi] == tag { return false; } vi += 1; }
        g_tc_tmp_vis.push(tag);
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            if tc_contains_index_type_walk(g_tc_type_ids[(inst.ftypes_off + fi) as i64], vbase) { return true; }
            fi += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return false; }
        let tag = 0x80000000 | ei;
        var vi = vbase;
        while vi < g_tc_tmp_vis.len { if g_tc_tmp_vis[vi] == tag { return false; } vi += 1; }
        g_tc_tmp_vis.push(tag);
        let inst = g_tc_einsts[ei as i64];
        let nv = g_ast_enums[inst.en_id as i64].vars_len;
        var vidx: u32 = 0;
        while vidx < nv {
            let run = g_tc_vruns[(inst.vft_off + vidx) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                if tc_contains_index_type_walk(g_tc_type_ids[(run.ftypes_off + fi) as i64], vbase) { return true; }
                fi += 1;
            }
            vidx += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let tag = 0xC0000000 | (ei * 4096 + t.variant_idx);
        var vi = vbase;
        while vi < g_tc_tmp_vis.len { if g_tc_tmp_vis[vi] == tag { return false; } vi += 1; }
        g_tc_tmp_vis.push(tag);
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            if tc_contains_index_type_walk(g_tc_type_ids[(run.ftypes_off + fi) as i64], vbase) { return true; }
            fi += 1;
        }
        return false;
    }
    return false;
}

fn tc_contains_index_type(tid: u32) -> bool {
    let vb = g_tc_tmp_vis.len;
    let res = tc_contains_index_type_walk(tid, vb);
    if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
    return res;
}

recursive fn tc_image_safe(tid: u32, why: u8[>..<]&) -> bool {
    if tid == NO_ID { return true; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_CALLABLE {
        why.append("runtime callables hold code addresses");
        return false;
    }
    if tc_class_of(tid) == SC_ROOT {
        why.append("a root owner has no contiguous byte image; serialize its fields separately");
        return false;
    }
    if t.kind == TY_SLICE {
        tc_append_type_str(why, tid);
        why.append(" is a slice, which is an address");
        return false;
    }
    if t.kind == TY_REF {
        if !tc_is_rel_ref(tid) {
            tc_append_type_str(why, tid);
            why.append(" is a plain reference, which is an address");
            return false;
        }
        if t.name.len > 0 && t.detail_id < g_tc_ty_pool.len {
            tc_append_type_str(why, tid);
            why.append(" is measured from ");
            why.append(ast_str(t.name));
            why.append(", not from the image");
            return false;
        }
        return true;
    }
    if t.kind == TY_ARRAY { return tc_image_safe(t.sub, why); }
    if t.kind == TY_FN {
        why.append("function values are addresses");
        return false;
    }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return true; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_image_safe(ft, why) { return false; }
            fi += 1;
        }
        return true;
    }
    if t.kind == TY_ENUM || t.kind == TY_VARIANT {
        let etid = if t.kind == TY_VARIANT { t.sub } else { tid };
        let ei = tc_get_enum_inst(etid);
        if ei == NO_ID || tc_stopped() { return true; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            if t.kind == TY_VARIANT && vi != t.variant_idx { vi += 1; continue; }
            let vr = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < vr.fields_len {
                let ft = g_tc_type_ids[(vr.ftypes_off + fi) as i64];
                if ft != NO_ID && !tc_image_safe(ft, why) { return false; }
                fi += 1;
            }
            vi += 1;
        }
        return true;
    }
    return true;
}

recursive fn tc_verifiable_elem(tid: u32, elem: u32, why: u8[>..<]&) -> bool {
    if tid == NO_ID { return true; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF {
        if !tc_image_safe(tid, why) { return false; }
        let p = t.sub;
        if tc_type_eq(p, elem) { return true; }
        if p != NO_ID && g_ast_types[p as i64].kind == TY_VARIANT &&
           g_ast_types[elem as i64].kind == TY_ENUM && tc_same_adt(g_ast_types[p as i64].sub, elem) {
            return true;
        }
        tc_append_type_str(why, tid);
        why.append(" points at ");
        tc_append_type_str(why, p);
        why.append(", not at an element of the array or one of its variants");
        return false;
    }
    if t.kind == TY_ARRAY { return tc_verifiable_elem(t.sub, elem, why); }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return true; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && !tc_verifiable_elem(ft, elem, why) { return false; }
            fi += 1;
        }
        return true;
    }
    if t.kind == TY_ENUM || t.kind == TY_VARIANT {
        let etid = if t.kind == TY_VARIANT { t.sub } else { tid };
        let ei = tc_get_enum_inst(etid);
        if ei == NO_ID || tc_stopped() { return true; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            if t.kind == TY_VARIANT && vi != t.variant_idx { vi += 1; continue; }
            let vr = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < vr.fields_len {
                let ft = g_tc_type_ids[(vr.ftypes_off + fi) as i64];
                if ft != NO_ID && !tc_verifiable_elem(ft, elem, why) { return false; }
                fi += 1;
            }
            vi += 1;
        }
        return true;
    }
    return tc_image_safe(tid, why);
}

fn tc_end_type_build() {
    if g_tc_typesbuild == 1 {
        var i: i64 = 0;
        while i < g_tc_later_pts.len {
            if tc_stopped() { break; }
            let lp = g_tc_later_pts[i];
            let saved_len = g_tc_typechain.len;
            var j: u32 = 0;
            while j < lp.chain_len {
                g_tc_typechain.push(g_tc_later_ch[(lp.chain_off + j) as i64]);
                j += 1;
            }
            tc_validate_pointee(lp.type_id, lp.fileidx, lp.line, lp.col);
            if g_tc_typechain.len > saved_len {
                g_tc_typechain.pop_n(g_tc_typechain.len - saved_len);
            }
            i += 1;
        }
        g_tc_later_pts.clear();
        g_tc_later_ch.clear();
    }
    g_tc_typesbuild -= 1;
}

recursive fn tc_get_struct_inst(tid: u32) -> u32 {
    if tid == NO_ID || tc_stopped() { return NO_ID; }
    if tid >= g_tc_ty_inst.len { tc_ensure_type_tables(); }
    let cached = g_tc_ty_inst[tid as i64];
    if cached != NO_ID {
        if g_tc_sinsts[cached as i64].failed { tc_abandon(); return NO_ID; }
        return cached;
    }
    let t = g_ast_types[tid as i64];
    let st_id = t.sub;
    if st_id >= g_tc_st_insts.len { tc_ensure_decl_heads(); }
    var cur = g_tc_st_insts[st_id as i64];
    while cur != NO_ID {
        let inst = g_tc_sinsts[cur as i64];
        if tc_type_args_eq(inst.args_off, inst.args_len, t.args_off, t.args_len) {
            g_tc_ty_inst[tid as i64] = cur;
            if inst.canon_tid == NO_ID && (t.flags & (TYF_CONST | TYF_OWNS)) == 0 {
                g_tc_sinsts[cur as i64].canon_tid = tid;
            }
            if inst.failed { tc_abandon(); return NO_ID; }
            return cur;
        }
        cur = inst.next_inst;
    }
    tc_limit_nested_insts(tid);
    if tc_stopped() { return NO_ID; }
    g_tc_topdecl_depth += 1;
    defer { g_tc_topdecl_depth -= 1; }

    let st = g_ast_structs[st_id as i64];
    let inst_id = g_tc_sinsts.len as u32;
    let init_sclass: u8 = if st.is_root { SC_ROOT } else { SC_FIXED };
    let init_flat = !st.is_root && st.callable_arity < 0;
    g_tc_sinsts.push(TcStructInst {
        st_id:     st_id,
        next_inst: g_tc_st_insts[st_id as i64],
        canon_tid: if (t.flags & (TYF_CONST | TYF_OWNS)) == 0 { tid } else { NO_ID },
        args_off:  t.args_off,
        args_len:  t.args_len,
        sclass:    init_sclass,
        flat:      init_flat,
    });
    g_tc_st_insts[st_id as i64] = inst_id;
    g_tc_ty_inst[tid as i64] = inst_id;
    if t.args_len != st.generics_len {
        g_tc_sinsts[inst_id as i64].failed = true;
        g_tc_msg.clear();
        g_tc_msg.append("struct ");
        g_tc_msg.append(ast_str(st.name));
        g_tc_msg.append(" takes ");
        sh_append_i64(g_tc_msg, st.generics_len);
        g_tc_msg.append(" type argument(s), ");
        sh_append_i64(g_tc_msg, t.args_len);
        g_tc_msg.append(" given");
        tc_error_type(tid, g_tc_msg[..]);
        return NO_ID;
    }

    // Bind generics exclusively (bindonly = true) and substitute fields
    let saved_on = g_tc_extra_on;
    let saved_base = g_tc_extra_base;
    let saved_bo = g_tc_bindonly;
    let bbase = g_tc_extra_bnds.len;
    var gi: u32 = 0;
    while gi < st.generics_len {
        let gp = g_ast_gparams[(st.generics_off + gi) as i64];
        g_tc_extra_bnds.push(TcBind {
            name:    gp.name,
            type_id: g_ast_type_ids[(t.args_off + gi) as i64],
        });
        gi += 1;
    }
    g_tc_extra_base = bbase;
    g_tc_extra_on = true;
    g_tc_bindonly = true;

    let fbase = g_tc_tmp_types.len;
    var fi: u32 = 0;
    while fi < st.fields_len {
        let fld = g_ast_fields[(st.fields_off + fi) as i64];
        if fld.is_pad {
            g_tc_tmp_types.push(NO_ID);
        } else {
            let sft = tc_subst(fld.type_id);
            g_tc_tmp_types.push(sft);
        }
        fi += 1;
    }
    let foff, flen = tc_commit_type_ids(fbase);
    if g_tc_extra_bnds.len > bbase { g_tc_extra_bnds.pop_n(g_tc_extra_bnds.len - bbase); }
    g_tc_extra_base = saved_base;
    g_tc_extra_on = saved_on;
    g_tc_bindonly = saved_bo;
    g_tc_sinsts[inst_id as i64].ftypes_off = foff;
    g_tc_sinsts[inst_id as i64].ftypes_len = flen;
    if tc_stopped() {
        g_tc_sinsts[inst_id as i64].failed = true;
        return NO_ID;
    }

    let lastreal = tc_last_real_field(st.fields_off, st.fields_len);
    g_tc_typechain.push(tid);
    g_tc_typesbuild += 1;
    let owning_frame = st.task_join != NO_ID;

    fi = 0;
    while fi < st.fields_len {
        let fld = g_ast_fields[(st.fields_off + fi) as i64];
        if st.is_root && fld.is_pad {
            tc_error_at(st.fileidx, st.line, st.col,
                        "root structs have no packed byte layout; padding belongs inside a component");
            break;
        }
        if fld.is_pad { fi += 1; continue; }
        let ft = g_tc_type_ids[(foff + fi) as i64];
        let pos: u8 = if (st.closure_fn != NO_ID || owning_frame) && tc_has_ownership(ft) {
            VT_CAPTURE
        } else {
            VT_FIELD
        };
        tc_validate_type(ft, st.fileidx, st.line, st.col, pos);
        if tc_stopped() { break; }
        if pos == VT_CAPTURE { g_tc_sinsts[inst_id as i64].owns = true; }
        let comb_child = st.task_join != NO_ID && g_ast_fns[st.task_join as i64].task_comb != 0 &&
                         g_ast_types[ft as i64].kind == TY_STRUCT &&
                         g_ast_structs[g_ast_types[ft as i64].sub as i64].task_join != NO_ID;
        if !st.callable_inline && !comb_child {
            let zs = tc_zero_size_kind(ft);
            if zs.len > 0 {
                g_tc_msg.clear();
                g_tc_msg.append("field ");
                g_tc_msg.append(ast_str(fld.name));
                g_tc_msg.append(" of struct ");
                g_tc_msg.append(ast_str(st.name));
                g_tc_msg.append(" cannot be ");
                g_tc_msg.append(zs);
                g_tc_msg.append(": ");
                tc_append_type_str(g_tc_msg, ft);
                g_tc_msg.append(" (§3.4)");
                tc_error_at(st.fileidx, st.line, st.col, g_tc_msg[..]);
                break;
            }
        }
        let c = tc_class_of(ft);
        if tc_stopped() { break; }
        if st.task_frame && c != SC_FIXED {
            g_tc_msg.clear();
            g_tc_msg.append("task frame value ");
            g_tc_msg.append(ast_str(fld.name));
            g_tc_msg.append(" needs a fixed-size type without references");
            tc_error_at(st.fileidx, fld.line, fld.col, g_tc_msg[..]);
            break;
        }
        if st.closure_fn != NO_ID && c != SC_FIXED {
            g_tc_msg.clear();
            g_tc_msg.append("closure capture ");
            g_tc_msg.append(ast_str(fld.name));
            g_tc_msg.append(" must have a fixed-size type; use a reference or slice");
            tc_error_at(st.fileidx, fld.line, fld.col, g_tc_msg[..]);
            break;
        }
        if c == SC_RESIZABLE && !st.is_root {
            if ((fi as i32) + 1) < (st.fields_len as i32) {
                g_tc_msg.clear();
                g_tc_msg.append("resizable field ");
                g_tc_msg.append(ast_str(fld.name));
                g_tc_msg.append(" of struct ");
                g_tc_msg.append(ast_str(st.name));
                g_tc_msg.append(" must be the final field");
                if (fi as i32) == lastreal { g_tc_msg.append(", with no pad after it"); }
                g_tc_msg.append("; use root struct for independently stored fields");
                tc_error_at(st.fileidx, st.line, st.col, g_tc_msg[..]);
                break;
            }
            g_tc_sinsts[inst_id as i64].sclass = SC_RESIZABLE;
        } else if c == SC_VARIABLE && g_tc_sinsts[inst_id as i64].sclass == SC_FIXED {
            g_tc_sinsts[inst_id as i64].sclass = SC_VARIABLE;
        }
        if g_tc_sinsts[inst_id as i64].flat && !tc_is_flat(ft) {
            g_tc_sinsts[inst_id as i64].flat = false;
        }
        fi += 1;
    }

    if !tc_stopped() && g_tc_sinsts[inst_id as i64].sclass == SC_RESIZABLE {
        var fo = true;
        fi = 0;
        while fi < st.fields_len {
            let fld = g_ast_fields[(st.fields_off + fi) as i64];
            if fld.is_pad { fi += 1; continue; }
            let ft = g_tc_type_ids[(foff + fi) as i64];
            if (fi as i32) == lastreal {
                let ft_k = g_ast_types[ft as i64].kind;
                if ft_k == TY_ARRAY {
                    // ok
                } else if ft_k == TY_STRUCT {
                    let sub_si = tc_get_struct_inst(ft);
                    if sub_si == NO_ID || !g_tc_sinsts[sub_si as i64].frameobj { fo = false; }
                } else {
                    fo = false;
                }
            } else {
                if tc_class_of(ft) != SC_FIXED || tc_has_rel_ref(ft, false) { fo = false; }
            }
            fi += 1;
        }
        g_tc_sinsts[inst_id as i64].frameobj = fo;
    }

    g_tc_typechain.pop();
    if tc_stopped() {
        g_tc_sinsts[inst_id as i64].failed = true;
        g_tc_typesbuild -= 1;
        return NO_ID;
    }
    g_tc_sinsts[inst_id as i64].validated = true;
    tc_end_type_build();
    return inst_id;
}

recursive fn tc_build_variant(inst_id: u32, vi: u32) {
    let inst = g_tc_einsts[inst_id as i64];
    let vb_idx = (inst.vbuilt_off + vi) as i64;
    if g_tc_vbuilt[vb_idx] != 0 { return; }
    g_tc_vbuilt[vb_idx] = 1;
    let en = g_ast_enums[inst.en_id as i64];
    let v = g_ast_variants[(en.vars_off + vi) as i64];
    let run = g_tc_vruns[(inst.vft_off + vi) as i64];
    let lastreal = tc_last_real_field(v.fields_off, v.fields_len);
    var i: u32 = 0;
    while i < v.fields_len {
        let fld = g_ast_fields[(v.fields_off + i) as i64];
        if fld.is_pad { i += 1; continue; }
        let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
        tc_validate_type(ft, en.fileidx, en.line, en.col, VT_FIELD);
        if tc_stopped() { return; }
        let zs = tc_zero_size_kind(ft);
        if zs.len > 0 {
            g_tc_msg.clear();
            g_tc_msg.append("field ");
            g_tc_msg.append(ast_str(fld.name));
            g_tc_msg.append(" of variant ");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.push('.');
            g_tc_msg.append(ast_str(v.name));
            g_tc_msg.append(" cannot be ");
            g_tc_msg.append(zs);
            g_tc_msg.append(": ");
            tc_append_type_str(g_tc_msg, ft);
            g_tc_msg.append(" (§3.4)");
            tc_error_at(en.fileidx, en.line, en.col, g_tc_msg[..]);
            return;
        }
        let c = tc_class_of(ft);
        if tc_stopped() { return; }
        if c == SC_RESIZABLE {
            if ((i as i32) + 1) < (v.fields_len as i32) {
                g_tc_msg.clear();
                g_tc_msg.append("resizable field ");
                g_tc_msg.append(ast_str(fld.name));
                g_tc_msg.append(" of variant ");
                g_tc_msg.append(ast_str(en.name));
                g_tc_msg.push('.');
                g_tc_msg.append(ast_str(v.name));
                g_tc_msg.append(" must be the final field");
                if (i as i32) == lastreal { g_tc_msg.append(", with no pad after it"); }
                tc_error_at(en.fileidx, en.line, en.col, g_tc_msg[..]);
                return;
            }
            g_tc_einsts[inst_id as i64].varclass = SC_RESIZABLE;
        }
        if c != SC_FIXED { g_tc_einsts[inst_id as i64].allfixed = false; }
        if tc_has_rel_ref(ft, false) { g_tc_einsts[inst_id as i64].selfrel = true; }
        if g_tc_einsts[inst_id as i64].flat && !tc_is_flat(ft) {
            g_tc_einsts[inst_id as i64].flat = false;
        }
        i += 1;
    }
    g_tc_vbuilt[vb_idx] = 2;
}

recursive fn tc_get_enum_inst(tid: u32) -> u32 {
    if tid == NO_ID || tc_stopped() { return NO_ID; }
    if tid >= g_tc_ty_inst.len { tc_ensure_type_tables(); }
    let cached = g_tc_ty_inst[tid as i64];
    if cached != NO_ID {
        if g_tc_einsts[cached as i64].failed { tc_abandon(); return NO_ID; }
        return cached;
    }
    let t = g_ast_types[tid as i64];
    let en_id = t.sub;
    if en_id >= g_tc_en_insts.len { tc_ensure_decl_heads(); }
    var cur = g_tc_en_insts[en_id as i64];
    while cur != NO_ID {
        let inst = g_tc_einsts[cur as i64];
        if tc_type_args_eq(inst.args_off, inst.args_len, t.args_off, t.args_len) {
            g_tc_ty_inst[tid as i64] = cur;
            if inst.canon_tid == NO_ID && (t.flags & (TYF_CONST | TYF_OWNS | TYF_VARMODE)) == 0 {
                g_tc_einsts[cur as i64].canon_tid = tid;
            }
            if inst.failed { tc_abandon(); return NO_ID; }
            return cur;
        }
        cur = inst.next_inst;
    }
    tc_limit_nested_insts(tid);
    if tc_stopped() { return NO_ID; }
    g_tc_topdecl_depth += 1;
    defer { g_tc_topdecl_depth -= 1; }

    let en = g_ast_enums[en_id as i64];
    if t.args_len != en.generics_len {
        g_tc_msg.clear();
        g_tc_msg.append("enum ");
        g_tc_msg.append(ast_str(en.name));
        g_tc_msg.append(" takes ");
        sh_append_i64(g_tc_msg, en.generics_len);
        g_tc_msg.append(" type argument(s), ");
        sh_append_i64(g_tc_msg, t.args_len);
        g_tc_msg.append(" given");
        tc_error_type(tid, g_tc_msg[..]);
        return NO_ID;
    }

    let inst_id = g_tc_einsts.len as u32;
    let vbuilt_off = g_tc_vbuilt.len as u32;
    var vi: u32 = 0;
    while vi < en.vars_len { g_tc_vbuilt.push(0); vi += 1; }

    g_tc_einsts.push(TcEnumInst {
        en_id:      en_id,
        next_inst:  g_tc_en_insts[en_id as i64],
        canon_tid:  if (t.flags & (TYF_CONST | TYF_OWNS | TYF_VARMODE)) == 0 { tid } else { NO_ID },
        args_off:   t.args_off,
        args_len:   t.args_len,
        vbuilt_off: vbuilt_off,
    });
    g_tc_en_insts[en_id as i64] = inst_id;
    g_tc_ty_inst[tid as i64] = inst_id;

    let saved_on = g_tc_extra_on;
    let saved_base = g_tc_extra_base;
    let saved_bo = g_tc_bindonly;
    let bbase = g_tc_extra_bnds.len;
    var gi: u32 = 0;
    while gi < en.generics_len {
        let gp = g_ast_gparams[(en.generics_off + gi) as i64];
        g_tc_extra_bnds.push(TcBind {
            name:    gp.name,
            type_id: g_ast_type_ids[(t.args_off + gi) as i64],
        });
        gi += 1;
    }
    g_tc_extra_base = bbase;
    g_tc_extra_on = true;
    g_tc_bindonly = true;

    let vft_off = g_tc_vruns.len as u32;
    vi = 0;
    while vi < en.vars_len {
        let v = g_ast_variants[(en.vars_off + vi) as i64];
        let fbase = g_tc_tmp_types.len;
        var fi: u32 = 0;
        while fi < v.fields_len {
            let fld = g_ast_fields[(v.fields_off + fi) as i64];
            if fld.is_pad { g_tc_tmp_types.push(NO_ID); }
            else { g_tc_tmp_types.push(tc_subst(fld.type_id)); }
            fi += 1;
        }
        let foff, _ = tc_commit_type_ids(fbase);
        g_tc_vruns.push(TcFieldRunRef {
            fields_off: v.fields_off,
            fields_len: v.fields_len,
            ftypes_off: foff,
        });
        vi += 1;
    }
    if g_tc_extra_bnds.len > bbase { g_tc_extra_bnds.pop_n(g_tc_extra_bnds.len - bbase); }
    g_tc_extra_base = saved_base;
    g_tc_extra_on = saved_on;
    g_tc_bindonly = saved_bo;
    g_tc_einsts[inst_id as i64].vft_off = vft_off;
    g_tc_einsts[inst_id as i64].vft_len = en.vars_len;
    if tc_stopped() {
        g_tc_einsts[inst_id as i64].failed = true;
        return NO_ID;
    }

    g_tc_typechain.push(tid);
    g_tc_typesbuild += 1;
    vi = 0;
    while vi < en.vars_len {
        tc_build_variant(inst_id, vi);
        if tc_stopped() { break; }
        vi += 1;
    }
    g_tc_typechain.pop();
    if tc_stopped() {
        g_tc_einsts[inst_id as i64].failed = true;
        g_tc_typesbuild -= 1;
        return NO_ID;
    }
    g_tc_einsts[inst_id as i64].validated = true;
    tc_end_type_build();
    // §3.9 / §4.4 / §8.1: a resizable enum's payloads bind by value only, so non-resizable
    // variants cannot hold self-relative references (which a copy does not preserve).
    let ei_chk = g_tc_einsts[inst_id as i64];
    if ei_chk.selfrel && ei_chk.varclass == SC_RESIZABLE && !tc_stopped() {
        var tail_vi: u32 = 0;
        var vci:     u32 = 0;
        while vci < en.vars_len {
            let run_t = g_tc_vruns[(ei_chk.vft_off + vci) as i64];
            var fti: u32 = 0;
            var v_res = false;
            while fti < run_t.fields_len {
                let ft = g_tc_type_ids[(run_t.ftypes_off + fti) as i64];
                if ft != NO_ID && tc_class_of(ft) == SC_RESIZABLE { v_res = true; break; }
                fti += 1;
            }
            if v_res { tail_vi = vci; break; }
            vci += 1;
        }
        vci = 0;
        while vci < en.vars_len && !tc_stopped() {
            let run_v = g_tc_vruns[(ei_chk.vft_off + vci) as i64];
            var v_res = false;
            var v_rel = false;
            var fti: u32 = 0;
            while fti < run_v.fields_len {
                let ft = g_tc_type_ids[(run_v.ftypes_off + fti) as i64];
                if ft != NO_ID {
                    if tc_class_of(ft) == SC_RESIZABLE { v_res = true; }
                    if tc_has_rel_ref(ft, false) { v_rel = true; }
                }
                fti += 1;
            }
            if !v_res && v_rel {
                g_tc_msg.clear();
                g_tc_msg.append("enum ");
                g_tc_msg.append(ast_str(en.qname));
                tc_append_type_args(g_tc_msg, t.args_off, t.args_len);
                g_tc_msg.append(" is resizable (its variant ");
                g_tc_msg.append(ast_str(g_ast_variants[(en.vars_off + tail_vi) as i64].name));
                g_tc_msg.append("'s payload is), so a whole assignment may replace its variant (§4.4) and its payloads bind only by value (§8.1); the payload of its variant ");
                g_tc_msg.append(ast_str(g_ast_variants[(en.vars_off + vci) as i64].name));
                g_tc_msg.append(" holds self-relative references, which a copy does not keep (§3.9): make them plain or `in pool` references");
                tc_error_at(en.fileidx, en.line, en.col, g_tc_msg[..]);
                return NO_ID;
            }
            vci += 1;
        }
    }
    return inst_id;
}

recursive fn tc_validate_pointee(tid: u32, fileidx: i32, line: u32, col: u32) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_SLICE {
        tc_validate_type(t.sub, fileidx, line, col, VT_ELEM);
        return;
    }
    tc_validate_type(t.sub, fileidx, line, col, VT_POINTEE);
    if tc_stopped() { return; }
    if t.storage >= 0 && tc_class_of(t.sub) == SC_ROOT {
        tc_error_at(fileidx, line, col,
                    "root struct references must be plain references, not relative references");
    }
}

recursive fn tc_validate_type(tid: u32, fileidx: i32, line: u32, col: u32, pos: u8) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 && t.kind != TY_TASK {
        var ok = t.kind == TY_STRUCT;
        if ok {
            let st = g_ast_structs[t.sub as i64];
            if st.is_root || st.closure_fn != NO_ID { ok = false; }
        }
        if ok {
            if tc_class_of(tid) != SC_FIXED { ok = false; }
            else {
                let si = tc_get_struct_inst(tid);
                if si == NO_ID || !g_tc_sinsts[si as i64].flat { ok = false; }
            }
        }
        if !ok && !tc_stopped() {
            tc_error_at(fileidx, line, col, "own qualifies a fixed-size C-compatible handle record");
            return;
        }
    }
    if g_ast_has_ownership && tc_has_ownership(tid) &&
       (pos == VT_GLOBAL || pos == VT_FIELD || pos == VT_ELEM || pos == VT_POINTEE) {
        tc_error_at(fileidx, line, col, "owned values require a local, parameter, result, or closure capture");
        return;
    }

    let k = t.kind;
    if k == TY_GENERIC {
        if t.detail_id < g_tc_ty_opaque.len && g_tc_ty_opaque[t.detail_id as i64] != 0 {
            return;
        }
        g_tc_msg.clear();
        g_tc_msg.append("unknown type: ");
        g_tc_msg.append(ast_str(t.name));
        tc_error_at(fileidx, line, col, g_tc_msg[..]);
        return;
    }
    if k == TY_INT {
        let compound = pos == VT_FIELD || pos == VT_ELEM || pos == VT_POINTEE;
        if t.storage == IS_VARINT && !compound {
            tc_error_at(fileidx, line, col, "varint is a storage type: only fields and array elements");
        }
        if ast_int_is_math(t.storage) && g_tc_in_spec == 0 {
            tc_error_at(fileidx, line, col, "mathematical type 'int'/'nat' is only allowed in spec, proof, ghost, requires, or ensures contexts");
        }
        return;
    }
    if k == TY_FLT || k == TY_BOOL { return; }
    if k == TY_SPEC_SEQ || k == TY_SPEC_MAP {
        if g_tc_in_spec == 0 {
            tc_error_at(fileidx, line, col, "mathematical type 'Seq'/'Map' is only allowed in spec, proof, ghost, requires, or ensures contexts");
            return;
        }
        var ai: u32 = 0;
        while ai < t.args_len {
            tc_validate_type(g_ast_type_ids[(t.args_off + ai) as i64], fileidx, line, col, VT_ELEM);
            if tc_stopped() { return; }
            ai += 1;
        }
        return;
    }
    if k == TY_VOID {
        tc_error_at(fileidx, line, col, "expression has no value here");
        return;
    }
    if k == TY_FN {
        tc_error_at(fileidx, line, col, "function value types are compile-time only and cannot be stored");
        return;
    }
    if k == TY_REF && pos == VT_RET && tc_is_rel_ref(tid) {
        g_tc_msg.clear();
        g_tc_msg.append("a function cannot return ");
        tc_append_type_str(g_tc_msg, tid);
        g_tc_msg.append(": a result is a value, never a relative reference (§3.9)");
        tc_error_at(fileidx, line, col, g_tc_msg[..]);
        return;
    }
    if k == TY_TASK {
        var i: u32 = 0;
        while i < t.args_len {
            let rt = g_ast_type_ids[(t.args_off + i) as i64];
            tc_validate_type(rt, fileidx, line, col, VT_RET);
            if tc_stopped() { return; }
            if rt != NO_ID && !tc_is_generic_or_unresolved(rt) {
                let r_owns = (g_ast_types[rt as i64].flags & TYF_OWNS) != 0;
                if r_owns && t.args_len > 1 {
                    tc_error_at(fileidx, line, col, "a task returning an owned value must return it as the sole result");
                    return;
                }
                let owned_handle = r_owns && g_ast_types[rt as i64].kind == TY_STRUCT &&
                                   tc_is_flat(tc_with_ownership(rt, false));
                let flat_value = !r_owns && tc_class_of(rt) != SC_ROOT && tc_is_flat(rt);
                if !owned_handle && !flat_value {
                    tc_error_at(fileidx, line, col, "a task type result needs a value without references or an owned handle");
                    return;
                }
            }
            i += 1;
        }
        return;
    }
    if k == TY_CALLABLE {
        if (t.flags & TYF_CALLABLE_INLINE) != 0 && t.size_expr != NO_ID {
            let cap_c = tc_const_int_or_error(t.size_expr, "owned callable byte capacity");
            if tc_stopped() { return; }
            if cap_c < 0 || cap_c > (9223372036854775807 - 8) {
                tc_error_at(fileidx, line, col, "owned callable byte capacity exceeds the fixed layout limit");
                return;
            }
        }
        var i: u32 = 0;
        while i < t.args_len {
            let cat = g_ast_type_ids[(t.args_off + i) as i64];
            if !tc_has_opaque(cat) {
                tc_validate_type(cat, fileidx, line, col, VT_PARAM);
                if tc_stopped() { return; }
                let ct_p = g_ast_types[cat as i64];
                let oh_p = (ct_p.flags & TYF_OWNS) != 0 && ct_p.kind == TY_STRUCT &&
                           tc_get_struct_inst(cat) != NO_ID && g_tc_sinsts[tc_get_struct_inst(cat) as i64].flat;
                let ok_val_p = tc_class_of(cat) == SC_FIXED && (tc_is_flat(cat) || oh_p) && !tc_holds_index_t(cat);
                let ok_cb_p = ct_p.kind == TY_CALLABLE ||
                              (ct_p.kind == TY_STRUCT && g_ast_structs[ct_p.sub as i64].callable_arity >= 0);
                var ok_vw_p = false;
                if tc_is_ref_or_slice(cat) && (ct_p.flags & TYF_CONST) != 0 && !tc_is_rel_ref(cat) {
                    let ptee_p = ct_p.sub;
                    ok_vw_p = ptee_p != NO_ID && tc_class_of(ptee_p) == SC_FIXED &&
                              tc_is_flat(ptee_p) && !tc_holds_index_t(ptee_p);
                }
                if !ok_val_p && !ok_cb_p && !ok_vw_p {
                    tc_error_at(fileidx, line, col, "a runtime callable needs fixed reference-free results and fixed values, read-only views or runtime callables as parameters");
                    return;
                }
            }
            i += 1;
        }
        i = 0;
        while i < t.rets_len {
            let crt = g_ast_type_ids[(t.rets_off + i) as i64];
            if !tc_has_opaque(crt) {
                tc_validate_type(crt, fileidx, line, col, VT_RET);
                if tc_stopped() { return; }
                if t.rets_len > 1 && tc_has_ownership(crt) {
                    tc_error_at(fileidx, line, col, "return an owned value as the sole result");
                    return;
                }
                let ct_r = g_ast_types[crt as i64];
                let oh_r = (ct_r.flags & TYF_OWNS) != 0 && ct_r.kind == TY_STRUCT &&
                           tc_get_struct_inst(crt) != NO_ID && g_tc_sinsts[tc_get_struct_inst(crt) as i64].flat;
                let ok_val_r = tc_class_of(crt) == SC_FIXED && (tc_is_flat(crt) || oh_r) && !tc_holds_index_t(crt);
                if !ok_val_r {
                    tc_error_at(fileidx, line, col, "a runtime callable needs fixed reference-free results and fixed values, read-only views or runtime callables as parameters");
                    return;
                }
            }
            i += 1;
        }
        return;
    }
    if k == TY_STRUCT {
        let st = g_ast_structs[t.sub as i64];
        if st.is_root && pos != VT_LOCAL && pos != VT_GLOBAL && pos != VT_POINTEE {
            g_tc_msg.clear();
            g_tc_msg.append("root struct ");
            tc_append_type_str(g_tc_msg, tid);
            g_tc_msg.append(" can only be owned by a local or global variable; ");
            if pos == VT_PARAM { g_tc_msg.append("pass it by reference instead"); }
            else if pos == VT_RET { g_tc_msg.append("return a reference instead"); }
            else { g_tc_msg.append("nested root owners are not supported"); }
            tc_error_at(fileidx, line, col, g_tc_msg[..]);
            return;
        }
        let _ = tc_get_struct_inst(tid);
        return;
    }
    if k == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return; }
        let inst = g_tc_einsts[ei as i64];
        let en = g_ast_enums[t.sub as i64];
        let vm = (t.flags & TYF_VARMODE) != 0;
        if !inst.validated && !vm {
            g_tc_msg.clear();
            g_tc_msg.append("enum ");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append(" contains itself by value");
            tc_error_at(fileidx, line, col, g_tc_msg[..]);
            return;
        }
        if inst.validated && !vm && !inst.allfixed {
            g_tc_msg.clear();
            g_tc_msg.append("enum ");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append(" has non-fixed-size payloads and can only be used in variable mode (");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append("..)");
            tc_error_at(fileidx, line, col, g_tc_msg[..]);
            return;
        }
        if inst.validated && !vm && inst.selfrel {
            g_tc_msg.clear();
            g_tc_msg.append("enum ");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append(" has payloads holding self-relative references, which a copy does not keep (§3.9), and a fixed-mode ");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append(" binds its payloads only by value (§3.5): use it in variable mode (");
            g_tc_msg.append(ast_str(en.name));
            g_tc_msg.append("..), whose payloads bind by reference, or make the references `in pool`");
            tc_error_at(fileidx, line, col, g_tc_msg[..]);
            return;
        }
        return;
    }
    if k == TY_VARIANT {
        let at = g_ast_types[t.sub as i64];
        if at.kind != TY_ENUM {
            g_tc_msg.clear();
            g_tc_msg.append("variant type of non-ADT type ");
            tc_append_type_str(g_tc_msg, t.sub);
            tc_error_at(fileidx, line, col, g_tc_msg[..]);
            return;
        }
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return; }
        let inst = g_tc_einsts[ei as i64];
        if !inst.validated {
            if g_tc_vbuilt[(inst.vbuilt_off + t.variant_idx) as i64] == 1 {
                g_tc_msg.clear();
                g_tc_msg.append("variant ");
                g_tc_msg.append(ast_str(g_ast_enums[inst.en_id as i64].name));
                g_tc_msg.push('.');
                g_tc_msg.append(ast_str(t.name));
                g_tc_msg.append(" contains itself by value");
                tc_error_at(fileidx, line, col, g_tc_msg[..]);
                return;
            }
            tc_build_variant(ei, t.variant_idx);
            if tc_stopped() { return; }
        }
    } else if k == TY_ARRAY {
        if tc_is_pending_array(tid) {
            tc_error_at(fileidx, line, col,
                        "the element type of this array is not known yet (it was declared with `= []`): push or append into it first, or annotate the declaration");
            return;
        }
        tc_validate_type(t.sub, fileidx, line, col, VT_ELEM);
        if tc_stopped() { return; }
        let ec = tc_class_of(t.sub);
        if tc_stopped() { return; }
        if t.akind == AK_FIXED {
            let _ = tc_array_size(tid);
            if tc_stopped() { return; }
            if ec != SC_FIXED {
                g_tc_msg.clear();
                g_tc_msg.append("fixed array elements must be fixed-size: ");
                tc_append_type_str(g_tc_msg, t.sub);
                tc_error_at(fileidx, line, col, g_tc_msg[..]);
                return;
            }
        } else if t.akind == AK_LIMITED {
            if t.size_expr != NO_ID { let _ = tc_array_size(tid); if tc_stopped() { return; } }
            if ec != SC_FIXED {
                g_tc_msg.clear();
                g_tc_msg.append("limited array elements must be fixed-size: ");
                tc_append_type_str(g_tc_msg, t.sub);
                tc_error_at(fileidx, line, col, g_tc_msg[..]);
                return;
            }
        } else if t.akind == AK_GROWSHRINK {
            if ec != SC_FIXED {
                g_tc_msg.clear();
                g_tc_msg.append("grow-shrink array elements must be fixed-size: ");
                tc_append_type_str(g_tc_msg, t.sub);
                tc_error_at(fileidx, line, col, g_tc_msg[..]);
                return;
            }
        } else {
            if ec == SC_RESIZABLE {
                g_tc_msg.clear();
                g_tc_msg.append("array elements may not be resizable: ");
                tc_append_type_str(g_tc_msg, t.sub);
                tc_error_at(fileidx, line, col, g_tc_msg[..]);
                return;
            }
        }
    } else if k == TY_SLICE || k == TY_REF {
        if g_tc_typesbuild > 0 {
            let coff = g_tc_later_ch.len as u32;
            let clen = g_tc_typechain.len as u32;
            if clen > 0 { g_tc_later_ch.append(g_tc_typechain[0..g_tc_typechain.len]); }
            g_tc_later_pts.push(TcLaterPointee {
                type_id:   tid,
                fileidx:   fileidx,
                line:      line,
                col:       col,
                chain_off: coff,
                chain_len: clen,
            });
        } else {
            tc_validate_pointee(tid, fileidx, line, col);
        }
        return;
    }

    if pos == VT_ELEM {
        let zs = tc_zero_size_kind(tid);
        if zs.len > 0 {
            g_tc_msg.clear();
            g_tc_msg.append("an element cannot be ");
            g_tc_msg.append(zs);
            g_tc_msg.append(": ");
            tc_append_type_str(g_tc_msg, tid);
            g_tc_msg.append(" (§3.4)");
            tc_error_at(fileidx, line, col, g_tc_msg[..]);
        }
    }
}

// ============================================================================
// StableTypeGraph (O(1) Flat Byte Array) + Cached CanContain
// ============================================================================

recursive fn tc_stable_visit(tid: u32, seen_base: i64) -> bool {
    if tid == NO_ID { return false; }
    if tid < g_tc_stable.len && g_tc_stable[tid as i64] != 0 { return true; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT || k == TY_FLT || k == TY_BOOL || k == TY_VOID || k == TY_SPEC_SEQ || k == TY_SPEC_MAP { return true; }
    var si = seen_base;
    while si < g_tc_tmp_seen.len {
        if g_tc_tmp_seen[si] == tid { return true; }
        si += 1;
    }
    g_tc_tmp_seen.push(tid);
    if k == TY_SLICE { return tc_stable_visit(t.sub, seen_base); }
    if k == TY_REF {
        if t.name.len > 0 {
            let pid = if t.detail_id < g_tc_ty_pool.len { g_tc_ty_pool[t.detail_id as i64] } else { NO_ID };
            if pid == NO_ID { return false; }
        }
        return tc_stable_visit(t.sub, seen_base);
    }
    if k == TY_ARRAY {
        if t.akind == AK_GROW && t.sub != NO_ID && g_ast_types[t.sub as i64].kind == TY_VOID { return false; }
        let sz = if t.detail_id < g_tc_ty_size.len { g_tc_ty_size[t.detail_id as i64] } else { -1 };
        if t.akind == AK_FIXED && sz < 0 { return false; }
        if t.size_expr != NO_ID && sz < 0 { return false; }
        return tc_stable_visit(t.sub, seen_base);
    }
    if k == TY_STRUCT {
        let inst_id = if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] } else { NO_ID };
        if inst_id == NO_ID { return false; }
        let inst = g_tc_sinsts[inst_id as i64];
        if !inst.validated { return false; }
        var i: u32 = 0;
        while i < t.args_len {
            if !tc_stable_visit(g_ast_type_ids[(t.args_off + i) as i64], seen_base) { return false; }
            i += 1;
        }
        i = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && !tc_stable_visit(ft, seen_base) { return false; }
            i += 1;
        }
        return true;
    }
    if k == TY_ENUM {
        let inst_id = if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] } else { NO_ID };
        if inst_id == NO_ID { return false; }
        let inst = g_tc_einsts[inst_id as i64];
        if !inst.validated { return false; }
        var i: u32 = 0;
        while i < t.args_len {
            if !tc_stable_visit(g_ast_type_ids[(t.args_off + i) as i64], seen_base) { return false; }
            i += 1;
        }
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && !tc_stable_visit(ft, seen_base) { return false; }
                fi += 1;
            }
            vi += 1;
        }
        return true;
    }
    if k == TY_VARIANT {
        return t.variant_idx != NO_ID && tc_stable_visit(t.sub, seen_base);
    }
    return false;
}

fn tc_stable_ready(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let k0 = g_ast_types[tid as i64].kind;
    if k0 == TY_INT || k0 == TY_FLT || k0 == TY_BOOL || k0 == TY_VOID || k0 == TY_SPEC_SEQ || k0 == TY_SPEC_MAP {
        return true;
    }
    if tid >= g_tc_stable.len { tc_ensure_type_tables(); }
    if g_tc_stable[tid as i64] != 0 { return true; }
    let base = g_tc_tmp_seen.len;
    let ok = tc_stable_visit(tid, base);
    if ok {
        var si = base;
        while si < g_tc_tmp_seen.len {
            let stid = g_tc_tmp_seen[si];
            if stid >= g_tc_stable.len { tc_ensure_type_tables(); }
            if stid < g_tc_stable.len { g_tc_stable[stid as i64] = 1; }
            si += 1;
        }
        g_tc_stable[tid as i64] = 1;
    }
    if g_tc_tmp_seen.len > base { g_tc_tmp_seen.pop_n(g_tc_tmp_seen.len - base); }
    return ok;
}

fn tc_canon_type(tid: u32) -> u32 {
    if tid == NO_ID { return NO_ID; }
    let t = g_ast_types[tid as i64];
    if (t.flags & (TYF_CONST | TYF_OWNS)) != 0 { return tid; }
    let k = t.kind;
    if k == TY_INT {
        if (t.flags & TYF_HAS_IX) == 0 && t.storage >= 0 && t.storage < 11 {
            let p = g_tc_prim_ints[t.storage as i64];
            if p != NO_ID { return p; }
        }
        return tid;
    }
    if k == TY_FLT {
        if t.storage == FS_F32 && g_tc_prim_f32 != NO_ID { return g_tc_prim_f32; }
        if t.storage == FS_F64 && g_tc_prim_f64 != NO_ID { return g_tc_prim_f64; }
        return tid;
    }
    if k == TY_BOOL && g_tc_prim_bool != NO_ID { return g_tc_prim_bool; }
    if k == TY_VOID && g_tc_prim_void != NO_ID { return g_tc_prim_void; }
    if k == TY_STRUCT {
        if tid < g_tc_ty_inst.len {
            let si = g_tc_ty_inst[tid as i64];
            if si != NO_ID && g_tc_sinsts[si as i64].canon_tid != NO_ID {
                return g_tc_sinsts[si as i64].canon_tid;
            }
        }
        return tid;
    }
    if k == TY_ENUM && (t.flags & TYF_VARMODE) == 0 {
        if tid < g_tc_ty_inst.len {
            let ei = g_tc_ty_inst[tid as i64];
            if ei != NO_ID && g_tc_einsts[ei as i64].canon_tid != NO_ID {
                return g_tc_einsts[ei as i64].canon_tid;
            }
        }
        return tid;
    }
    return tid;
}

fn tc_type_or_loaded_eq(tid: u32, of_id: u32) -> bool {
    if tid == of_id { return true; }
    let t = g_ast_types[tid as i64];
    let o = g_ast_types[of_id as i64];
    if t.kind != o.kind { return false; }
    if tc_type_eq(tid, of_id) { return true; }
    if (t.flags & TYF_CONST) != 0 || (t.kind == TY_INT && t.storage == IS_VARINT) || tc_is_rel_ref(tid) {
        return tc_loaded_type_eq(tid, of_id);
    }
    return false;
}

recursive fn tc_can_contain_walk(tid: u32, of_id: u32) -> bool {
    if tc_type_or_loaded_eq(tid, of_id) { return true; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_STRUCT {
        if g_ast_structs[t.sub as i64].is_root { return false; }
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && tc_can_contain(ft, of_id) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_ARRAY { return tc_can_contain(t.sub, of_id); }
    if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && tc_can_contain(ft, of_id) { return true; }
                fi += 1;
            }
            vi += 1;
        }
        return false;
    }
    if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        let run = g_tc_vruns[(inst.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && tc_can_contain(ft, of_id) { return true; }
            fi += 1;
        }
        return false;
    }
    return false;
}

recursive fn tc_can_contain(tid: u32, of_id: u32) -> bool {
    if tid == NO_ID || of_id == NO_ID || tc_stopped() { return false; }
    let ctid = tc_canon_type(tid);
    let cofid = tc_canon_type(of_id);
    if ctid == cofid { return true; }
    let t = g_ast_types[ctid as i64];
    let k = t.kind;
    if k == TY_STRUCT && g_ast_structs[t.sub as i64].is_root {
        return tc_type_or_loaded_eq(ctid, cofid);
    }
    if k == TY_STRUCT || k == TY_ENUM || k == TY_VARIANT || k == TY_ARRAY {
        let key = tc_pair_key(1, ctid, cofid);
        let hit = tc_pair_get(key);
        if hit >= 0 { return hit != 0; }
        if g_tc_typesbuild > 0 || !tc_stable_ready(ctid) || !tc_stable_ready(cofid) {
            return tc_can_contain_walk(ctid, cofid);
        }
        let r = tc_can_contain_walk(ctid, cofid);
        tc_pair_put(key, r);
        return r;
    }
    return tc_type_or_loaded_eq(ctid, cofid);
}

// ============================================================================
// HasDefault (§4.2) & Pool / Index Type Resolution
// ============================================================================

recursive fn tc_has_default(tid: u32, why: u8[>..<]&) -> bool {
    if tid == NO_ID || tc_stopped() { return false; }
    let t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 {
        why.clear();
        why.append("an owned resource must come from an owning producer");
        return false;
    }
    if t.kind == TY_INT {
        if (t.flags & TYF_HAS_IX) != 0 {
            why.clear();
            tc_append_type_str(why, tid);
            why.append(" has no value every state of ");
            why.append(ast_str(t.name));
            why.append(" allows");
            return false;
        }
        return true;
    }
    if t.kind == TY_FLT || t.kind == TY_BOOL || t.kind == TY_SLICE ||
       t.kind == TY_SPEC_SEQ || t.kind == TY_SPEC_MAP { return true; }
    if t.kind == TY_REF {
        if (t.flags & TYF_OPTIONAL) != 0 { return true; }
        why.clear();
        tc_append_type_str(why, tid);
        why.append(" is a non-optional reference");
        return false;
    }
    if t.kind == TY_ARRAY {
        if t.akind != AK_FIXED { return true; }
        return tc_has_default(t.sub, why);
    }
    if t.kind == TY_CALLABLE {
        why.clear();
        why.append("a runtime callable requires an invocation target");
        return false;
    }
    if t.kind == TY_STRUCT {
        if tc_runtime_callable_type(tid) == tid {
            why.clear();
            why.append("a runtime callable requires an invocation target");
            return false;
        }
        let st = g_ast_structs[t.sub as i64];
        if st.closure_fn != NO_ID {
            why.clear();
            why.append("a closure requires its capture initializers");
            return false;
        }
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let fld = g_ast_fields[(st.fields_off + i) as i64];
            if !fld.is_pad && fld.default_val == NO_ID {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if !tc_has_default(ft, why) {
                    // Prepend "field <name> has no declared default and "
                    g_tc_msg2.clear();
                    g_tc_msg2.append("field ");
                    g_tc_msg2.append(ast_str(fld.name));
                    g_tc_msg2.append(" has no declared default and ");
                    g_tc_msg2.append(why[..]);
                    why.clear();
                    why.append(g_tc_msg2[..]);
                    return false;
                }
            }
            i += 1;
        }
        return true;
    }
    if t.kind == TY_ENUM || t.kind == TY_VARIANT {
        let etid = if t.kind == TY_ENUM { tid } else { t.sub };
        let ei = tc_get_enum_inst(etid);
        if ei == NO_ID || tc_stopped() { return false; }
        let inst = g_tc_einsts[ei as i64];
        if t.kind == TY_ENUM && inst.vft_len == 0 {
            why.clear();
            tc_append_type_str(why, tid);
            why.append(" has no variants");
            return false;
        }
        let vi: u32 = if t.kind == TY_ENUM { 0 } else { t.variant_idx };
        let run = g_tc_vruns[(inst.vft_off + vi) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let fld = g_ast_fields[(run.fields_off + i) as i64];
            if !fld.is_pad && fld.default_val == NO_ID {
                let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
                if !tc_has_default(ft, why) {
                    g_tc_msg2.clear();
                    g_tc_msg2.append("field ");
                    g_tc_msg2.append(ast_str(fld.name));
                    g_tc_msg2.append(" has no declared default and ");
                    g_tc_msg2.append(why[..]);
                    why.clear();
                    why.append(g_tc_msg2[..]);
                    return false;
                }
            }
            i += 1;
        }
        return true;
    }
    why.clear();
    tc_append_type_str(why, tid);
    why.append(" has no default value");
    return false;
}

recursive fn tc_pre_eval_type_sizes(tid: u32) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        if t.size_expr != NO_ID { let _ = tc_array_size(tid); }
        tc_pre_eval_type_sizes(t.sub);
        return;
    }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_VARIANT {
        tc_pre_eval_type_sizes(t.sub);
        return;
    }
    if t.kind == TY_STRUCT || t.kind == TY_ENUM {
        var i: u32 = 0;
        while i < t.args_len && !tc_stopped() {
            tc_pre_eval_type_sizes(g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
    }
}

fn tc_resolve_pools_and_indices() {
    tc_ensure_type_tables();
    var ai: i64 = 0;
    while ai < g_ast_aliases.len && !tc_stopped() {
        tc_pre_eval_type_sizes(g_ast_aliases[ai].type_id);
        ai += 1;
    }
    if tc_stopped() { return; }
    var i: i64 = 0;
    while i < g_ast_types.len {
        let t = g_ast_types[i];
        let det = t.detail_id as i64;
        if t.kind == TY_REF && t.name.len > 0 && g_tc_ty_pool[det] == NO_ID {
            let nm = ast_str(t.name);
            let dot = sh_find_byte(nm, 0, '.');
            let base = if dot >= 0 { nm[0..dot] } else { nm };
            let gnode = tc_lookup_global(base, ast_str(t.ns));
            if gnode == NO_ID {
                g_tc_msg.clear();
                g_tc_msg.append("in ");
                g_tc_msg.append(nm);
                g_tc_msg.append(": a relative reference's pool must be a global variable; a local or parameter pool has no name at this declaration, so use the self-relative form ");
                tc_append_type_str(g_tc_msg, t.sub);
                g_tc_msg.append("&<");
                g_tc_msg.append(ast_int_storage_name(t.storage));
                g_tc_msg.append("> instead (§3.9)");
                tc_error_type(i as u32, g_tc_msg[..]);
                return;
            }
            let pvid_r = g_tc_nsym[gnode as i64];
            g_tc_ty_pool[det] = pvid_r;
            if pvid_r != NO_ID && pvid_r < g_tc_vars.len {
                g_tc_vars[pvid_r as i64].flags = g_tc_vars[pvid_r as i64].flags | VF_POOLGLOBAL;
            }
        } else if t.kind == TY_INT && (t.flags & TYF_HAS_IX) != 0 && g_tc_ty_pool[det] == NO_ID {
            let nm = ast_str(t.name);
            let dot = sh_find_byte(nm, 0, '.');
            let base = if dot >= 0 { nm[0..dot] } else { nm };
            let gnode = tc_lookup_global(base, ast_str(t.ns));
            if gnode == NO_ID {
                g_tc_msg.clear();
                g_tc_msg.append("in ");
                g_tc_msg.append(nm);
                g_tc_msg.append(": the array of an index type must be a global variable; a local or parameter has no name where a type is declared (§3.11)");
                tc_error_type(i as u32, g_tc_msg[..]);
                return;
            }
            let pvid_i = g_tc_nsym[gnode as i64];
            g_tc_ty_pool[det] = pvid_i;
            if pvid_i != NO_ID && pvid_i < g_tc_vars.len {
                g_tc_vars[pvid_i as i64].flags = g_tc_vars[pvid_i as i64].flags | VF_POOLGLOBAL;
            }
        }
        i += 1;
    }
}

fn tc_check_copyable(nid: u32, tid: u32) {
    if tid == NO_ID || tc_stopped() || tc_is_ref_or_slice(tid) { return; }
    if tc_class_of(tid) == SC_ROOT {
        g_tc_msg.clear();
        g_tc_msg.append("copying a root struct of type ");
        tc_append_type_str(g_tc_msg, tid);
        g_tc_msg.append(" is not supported");
        tc_error_node(nid, g_tc_msg[..]);
        return;
    }
    if tc_has_rel_ref(tid, false) {
        g_tc_msg.clear();
        g_tc_msg.append("copying a value of type ");
        tc_append_type_str(g_tc_msg, tid);
        g_tc_msg.append(", which contains self-relative references, is not supported; construct it in place, or bind a reference to it");
        tc_error_node(nid, g_tc_msg[..]);
    }
}

// Allocates per-field component VarIds for any SC_ROOT variable (or reference to one)
// so each independent component has its own root identity in provenance & index checks.
recursive fn tc_alloc_root_components_for(vid: u32, rty_in: u32) {
    if vid == NO_ID || tc_stopped() { return; }
    let vd = g_tc_vars[vid as i64];
    if vd.comps_len > 0 { return; }
    var rty = if rty_in != NO_ID { rty_in } else { vd.type_id };
    if rty == NO_ID { return; }
    if g_ast_types[rty as i64].kind == TY_REF { rty = g_ast_types[rty as i64].sub; }
    if rty == NO_ID || g_ast_types[rty as i64].kind != TY_STRUCT { return; }
    let st_id = g_ast_types[rty as i64].sub;
    if !g_ast_structs[st_id as i64].is_root { return; }
    let si = tc_get_struct_inst(rty);
    if si == NO_ID || tc_stopped() { return; }
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[st_id as i64];
    let vpool = vd.class_pool;
    if vpool != NO_ID && vpool < g_tc_vars.len && g_tc_vars[vpool as i64].comps_len == 0 {
        tc_alloc_root_components_for(vpool, rty);
    }
    let coff = g_tc_var_ids.len as u32;
    var fi: u32 = 0;
    while fi < st.fields_len && fi < inst.ftypes_len {
        let fld = g_ast_fields[(st.fields_off + fi) as i64];
        let fty = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
        let cvid = g_tc_vars.len as u32;
        var cfl = (vd.flags & (VF_ISGLOBAL | VF_ISPARAM | VF_POOLCLASS)) |
                  (if !fld.is_const { VF_ISVAR } else { 0 }) | VF_ASSIGNED | VF_MAYBEASSIGNED;
        var cpool = NO_ID;
        if vpool != NO_ID && vpool < g_tc_vars.len && fi < g_tc_vars[vpool as i64].comps_len {
            cpool = g_tc_var_ids[(g_tc_vars[vpool as i64].comps_off + fi) as i64];
        }
        g_tc_msg2.clear();
        g_tc_msg2.append(ast_str(vd.name));
        g_tc_msg2.push('.');
        g_tc_msg2.append(ast_str(fld.name));
        let cname = ast_text_add(g_tc_msg2[..]);
        g_tc_vars.push(TcVar {
            name:       cname,
            type_id:    fty,
            fileidx:    vd.fileidx,
            line:       fld.line,
            col:        fld.col,
            flags:      cfl,
            depth:      vd.depth,
            owner_spec: vd.owner_spec,
            comp_owner: vid,
            comp_field: fi as i32,
            comp_base:  tc_plain_of(rty),
            class_pool: cpool,
        });
        g_tc_var_ids.push(cvid);
        fi += 1;
    }
    g_tc_vars[vid as i64].comps_off = coff;
    g_tc_vars[vid as i64].comps_len = (g_tc_var_ids.len as u32) - coff;
    if (vd.flags & VF_ISGLOBAL) != 0 { g_tc_glob_ver += 1; }
}

fn tc_alloc_root_components(vid: u32) {
    tc_alloc_root_components_for(vid, NO_ID);
}

recursive fn tc_is_generic_or_unresolved(tid: u32) -> bool {
    if tid == NO_ID { return true; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_GENERIC || t.kind == TY_UNRESOLVED { return true; }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_ARRAY || t.kind == TY_VARIANT {
        return tc_is_generic_or_unresolved(t.sub);
    }
    if t.kind == TY_STRUCT || t.kind == TY_ENUM {
        var i: u32 = 0;
        while i < t.args_len {
            if tc_is_generic_or_unresolved(g_ast_type_ids[(t.args_off + i) as i64]) { return true; }
            i += 1;
        }
    }
    return false;
}

// Validates resolved pool & index-type global targets once global types are known:
// resolves root component paths (`state.items`), enforces grow-only mutable arrays,
// checks element containment for `in pool` relative refs, and marks VF_HAS_INDEX_TYPE.
fn tc_validate_pools_and_indices() {
    tc_ensure_type_tables();
    var i: i64 = 0;
    while i < g_ast_types.len && !tc_stopped() {
        let t = g_ast_types[i];
        let det = t.detail_id as i64;
        let is_pool_ref = t.kind == TY_REF && t.name.len > 0;
        let is_ix = t.kind == TY_INT && (t.flags & TYF_HAS_IX) != 0;
        if (is_pool_ref || is_ix) && det < g_tc_ty_pool.len && g_tc_ty_pool[det] != NO_ID {
            var pvid = g_tc_ty_pool[det];
            let nm = ast_str(t.name);
            let dot = sh_find_byte(nm, 0, '.');
            if dot >= 0 && g_tc_vars[pvid as i64].comp_owner == NO_ID {
                let gvd = g_tc_vars[pvid as i64];
                if sh_find_byte(nm, dot + 1, '.') >= 0 || gvd.type_id == NO_ID || tc_class_of(gvd.type_id) != SC_ROOT {
                    g_tc_msg.clear();
                    g_tc_msg.append("in ");
                    g_tc_msg.append(nm);
                    g_tc_msg.append(": a named array component must be a direct field of a global root owner");
                    tc_error_type(i as u32, g_tc_msg[..]);
                    return;
                }
                let fname = nm[(dot + 1)..nm.len];
                let st_id = g_ast_types[gvd.type_id as i64].sub;
                let st = g_ast_structs[st_id as i64];
                var found_fi: i32 = -1;
                var fi:       u32 = 0;
                while fi < st.fields_len {
                    if ast_span_eq_str(g_ast_fields[(st.fields_off + fi) as i64].name, fname) {
                        found_fi = fi as i32;
                        break;
                    }
                    fi += 1;
                }
                if found_fi < 0 {
                    g_tc_msg.clear();
                    g_tc_msg.append("in ");
                    g_tc_msg.append(nm);
                    g_tc_msg.append(": root struct ");
                    g_tc_msg.append(ast_str(st.qname));
                    g_tc_msg.append(" has no field ");
                    g_tc_msg.append(fname);
                    tc_error_type(i as u32, g_tc_msg[..]);
                    return;
                }
                let fld = g_ast_fields[(st.fields_off + (found_fi as u32)) as i64];
                if fld.is_const || (g_ast_types[gvd.type_id as i64].flags & TYF_CONST) != 0 {
                    g_tc_msg.clear();
                    g_tc_msg.append("in ");
                    g_tc_msg.append(nm);
                    g_tc_msg.append(": a named array component must be mutable");
                    tc_error_type(i as u32, g_tc_msg[..]);
                    return;
                }
                if gvd.comps_len == 0 { tc_alloc_root_components(pvid); }
                let gvd2 = g_tc_vars[pvid as i64];
                if (found_fi as u32) < gvd2.comps_len {
                    g_tc_vars[pvid as i64].flags = g_tc_vars[pvid as i64].flags | VF_POOLGLOBAL;
                    pvid = g_tc_var_ids[(gvd2.comps_off + (found_fi as u32)) as i64];
                    g_tc_ty_pool[det] = pvid;
                    if pvid != NO_ID && pvid < g_tc_vars.len {
                        g_tc_vars[pvid as i64].flags = g_tc_vars[pvid as i64].flags | VF_POOLGLOBAL;
                    }
                }
            }
            if pvid != NO_ID && pvid < g_tc_vars.len {
                g_tc_vars[pvid as i64].flags = g_tc_vars[pvid as i64].flags | VF_POOLGLOBAL;
                let co_pg = g_tc_vars[pvid as i64].comp_owner;
                if co_pg != NO_ID && co_pg < g_tc_vars.len {
                    g_tc_vars[co_pg as i64].flags = g_tc_vars[co_pg as i64].flags | VF_POOLGLOBAL;
                }
            }
            let pvd = g_tc_vars[pvid as i64];
            let pty = pvd.type_id;
            if pty != NO_ID {
                let pt = g_ast_types[pty as i64];
                let owner_is_var = if pvd.comp_owner != NO_ID && pvd.comp_owner < g_tc_vars.len {
                    (g_tc_vars[pvd.comp_owner as i64].flags & VF_ISVAR) != 0
                } else {
                    (pvd.flags & VF_ISVAR) != 0
                };
                let ok_grow = pt.kind == TY_ARRAY && pt.akind == AK_GROW &&
                              (pt.flags & TYF_CONST) == 0 && owner_is_var;
                if !ok_grow {
                    g_tc_msg.clear();
                    g_tc_msg.append("in ");
                    g_tc_msg.append(nm);
                    if is_ix {
                        g_tc_msg.append(": the array of an index type must be a grow-only resizable global var (");
                        g_tc_msg.append(nm);
                        g_tc_msg.append(": T[>..]), not ");
                        tc_append_type_str(g_tc_msg, pty);
                        g_tc_msg.append(", since the type relies on its length never going down (§3.11)");
                    } else {
                        if !owner_is_var {
                            g_tc_msg.append(": a relative reference's pool must be a var");
                        } else {
                            g_tc_msg.append(": a relative reference's pool must be a grow-only resizable global (");
                            g_tc_msg.append(nm);
                            g_tc_msg.append(": T[>..]), not ");
                            tc_append_type_str(g_tc_msg, pty);
                        }
                    }
                    tc_error_type(i as u32, g_tc_msg[..]);
                    return;
                }
                if is_ix && tc_class_of(pt.sub) != SC_FIXED {
                    g_tc_msg.clear();
                    g_tc_msg.append("in ");
                    g_tc_msg.append(nm);
                    g_tc_msg.append(": array holds variable-size elements, which cannot be indexed (§3.11)");
                    tc_error_type(i as u32, g_tc_msg[..]);
                    return;
                }
                if is_pool_ref && t.sub != NO_ID && !tc_is_generic_or_unresolved(t.sub) {
                    if !tc_can_contain(pty, t.sub) {
                        g_tc_msg.clear();
                        g_tc_msg.append("in ");
                        g_tc_msg.append(nm);
                        g_tc_msg.append(": ");
                        tc_append_type_str(g_tc_msg, pty);
                        g_tc_msg.append(" cannot hold a value of type ");
                        tc_append_type_str(g_tc_msg, t.sub);
                        g_tc_msg.append(", so nothing in it can be pointed at");
                        tc_error_type(i as u32, g_tc_msg[..]);
                        return;
                    }
                }
                if is_ix {
                    g_tc_vars[pvid as i64].flags = g_tc_vars[pvid as i64].flags | VF_HAS_INDEX_TYPE;
                }
            }
        }
        i += 1;
    }
}

pure fn tc_kind_may_hold_array(k: u8) -> bool
    ensures result == (k == TY_ARRAY || k == TY_STRUCT || k == TY_ENUM || k == TY_VARIANT)
{
    return k == TY_ARRAY || k == TY_STRUCT || k == TY_ENUM || k == TY_VARIANT;
}

pure fn tc_kind_may_reach_array(k: u8) -> bool
    ensures !(k == TY_ARRAY || k == TY_STRUCT || k == TY_ENUM || k == TY_VARIANT) || result
    ensures result == (k == TY_REF || k == TY_SLICE || k == TY_ARRAY ||
                       k == TY_STRUCT || k == TY_ENUM || k == TY_VARIANT)
{
    return k == TY_REF || k == TY_SLICE || k == TY_ARRAY ||
           k == TY_STRUCT || k == TY_ENUM || k == TY_VARIANT;
}

recursive fn tc_holds_by_value(tid: u32, of_ty: u32, obase: i64) -> bool {
    if tid == NO_ID || of_ty == NO_ID { return false; }
    if tc_type_eq(tid, of_ty) { return true; }
    let t = g_ast_types[tid as i64];
    if !tc_kind_may_hold_array(t.kind) { return false; }
    var oi = obase;
    while oi < g_tc_tmp_vis.len {
        if tc_type_eq(g_tc_tmp_vis[oi], tid) { return false; }
        oi += 1;
    }
    g_tc_tmp_vis.push(tid);
    var holds = false;
    if t.kind == TY_ARRAY {
        holds = tc_holds_by_value(t.sub, of_ty, obase);
    } else if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len {
                if tc_holds_by_value(g_tc_type_ids[(inst.ftypes_off + fi) as i64], of_ty, obase) {
                    holds = true;
                    break;
                }
                fi += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            var vi: u32 = 0;
            while vi < einst.vft_len && !holds {
                let vr = g_tc_vruns[(einst.vft_off + vi) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len {
                    if tc_holds_by_value(g_tc_type_ids[(vr.ftypes_off + fi) as i64], of_ty, obase) {
                        holds = true;
                        break;
                    }
                    fi += 1;
                }
                vi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            if t.variant_idx < einst.vft_len {
                let vr = g_tc_vruns[(einst.vft_off + t.variant_idx) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len {
                    if tc_holds_by_value(g_tc_type_ids[(vr.ftypes_off + fi) as i64], of_ty, obase) {
                        holds = true;
                        break;
                    }
                    fi += 1;
                }
            }
        }
    }
    g_tc_tmp_vis.pop();
    return holds;
}

recursive fn tc_elem_array_places(tid: u32, of_ty: u32) -> i32 {
    if tid == NO_ID || of_ty == NO_ID { return 0; }
    if tc_type_eq(tid, of_ty) { return 2; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_ARRAY {
        let ob = g_tc_tmp_vis.len;
        if !tc_type_eq(t.sub, of_ty) {
            let h = tc_holds_by_value(t.sub, of_ty, ob);
            if g_tc_tmp_vis.len > ob { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - ob); }
            return if h { 2 } else { 0 };
        }
        // Check if `of_ty` itself holds another `of_ty` in a field
        let ot = g_ast_types[of_ty as i64];
        var nested = false;
        if ot.kind == TY_STRUCT {
            let si = tc_get_struct_inst(of_ty);
            if si != NO_ID && !tc_stopped() {
                let inst = g_tc_sinsts[si as i64];
                var fi: u32 = 0;
                while fi < inst.ftypes_len {
                    if tc_holds_by_value(g_tc_type_ids[(inst.ftypes_off + fi) as i64], of_ty, ob) {
                        nested = true;
                        break;
                    }
                    fi += 1;
                }
            }
        } else if ot.kind == TY_ARRAY {
            nested = tc_holds_by_value(ot.sub, of_ty, ob);
        }
        if g_tc_tmp_vis.len > ob { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - ob); }
        return if nested { 2 } else { 1 };
    }
    var n: i32 = 0;
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len && n < 2 {
                n += tc_elem_array_places(g_tc_type_ids[(inst.ftypes_off + fi) as i64], of_ty);
                if n > 2 { n = 2; }
                fi += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            var vi: u32 = 0;
            while vi < einst.vft_len && n < 2 {
                let vr = g_tc_vruns[(einst.vft_off + vi) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len && n < 2 {
                    n += tc_elem_array_places(g_tc_type_ids[(vr.ftypes_off + fi) as i64], of_ty);
                    if n > 2 { n = 2; }
                    fi += 1;
                }
                vi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            if t.variant_idx < einst.vft_len {
                let vr = g_tc_vruns[(einst.vft_off + t.variant_idx) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len && n < 2 {
                    n += tc_elem_array_places(g_tc_type_ids[(vr.ftypes_off + fi) as i64], of_ty);
                    if n > 2 { n = 2; }
                    fi += 1;
                }
            }
        }
    }
    return n;
}

recursive fn tc_struct_ensure_reached(tid: u32, si: u32) -> bool {
    if si == NO_ID || tc_stopped() { return false; }
    if g_tc_sinsts[si as i64].reached_ready { return true; }
    if g_tc_typesbuild > 0 || !g_tc_sinsts[si as i64].validated || g_tc_in_reached_fill { return false; }
    g_tc_in_reached_fill = true;
    defer { g_tc_in_reached_fill = false; }
    let ob = g_tc_tmp_types2.len;
    let vb = g_tc_tmp_vis.len;
    tc_array_elems_reached_walk(tid, ob, vb);
    if g_tc_tmp_vis.len > vb { g_tc_tmp_vis.pop_n(g_tc_tmp_vis.len - vb); }
    let rlen = (g_tc_tmp_types2.len - ob) as u32;
    if tc_stopped() {
        if rlen > 0 { g_tc_tmp_types2.pop_n(rlen as i64); }
        return false;
    }
    let roff = g_tc_type_ids.len as u32;
    if rlen > 0 {
        g_tc_type_ids.append(g_tc_tmp_types2[ob..g_tc_tmp_types2.len]);
        g_tc_tmp_types2.pop_n(rlen as i64);
    }
    g_tc_sinsts[si as i64].reached_off = roff;
    g_tc_sinsts[si as i64].reached_len = rlen;
    g_tc_sinsts[si as i64].reached_ready = true;
    return true;
}

fn tc_struct_ensure_onearr(tid: u32, si: u32) -> bool {
    if si == NO_ID || tc_stopped() { return false; }
    if g_tc_sinsts[si as i64].onearr_ready { return true; }
    if g_tc_typesbuild > 0 || !g_tc_sinsts[si as i64].validated { return false; }
    if !tc_struct_ensure_reached(tid, si) { return false; }
    let roff = g_tc_sinsts[si as i64].reached_off;
    let rlen = g_tc_sinsts[si as i64].reached_len;
    let plain_tid = tc_plain_of(tid);
    let ob = g_tc_tmp_types2.len;
    var i: u32 = 0;
    while i < rlen {
        let e = g_tc_type_ids[(roff + i) as i64];
        if tc_elem_array_places(plain_tid, e) == 1 {
            g_tc_tmp_types2.push(e);
        }
        i += 1;
    }
    let olen = (g_tc_tmp_types2.len - ob) as u32;
    if tc_stopped() {
        if olen > 0 { g_tc_tmp_types2.pop_n(olen as i64); }
        return false;
    }
    let ooff = g_tc_type_ids.len as u32;
    if olen > 0 {
        g_tc_type_ids.append(g_tc_tmp_types2[ob..g_tc_tmp_types2.len]);
        g_tc_tmp_types2.pop_n(olen as i64);
    }
    g_tc_sinsts[si as i64].onearr_off = ooff;
    g_tc_sinsts[si as i64].onearr_len = olen;
    g_tc_sinsts[si as i64].onearr_ready = true;
    return true;
}

fn tc_one_array_of(r: u32, elem: u32) -> bool {
    if r == NO_ID || r == ROOT_STATIC || r >= g_tc_vars.len || elem == NO_ID { return false; }
    let vd = g_tc_vars[r as i64];
    if vd.type_id != NO_ID {
        if g_ast_types[vd.type_id as i64].kind == TY_STRUCT {
            let si = tc_get_struct_inst(vd.type_id);
            if si != NO_ID && tc_struct_ensure_onearr(vd.type_id, si) {
                let ooff = g_tc_sinsts[si as i64].onearr_off;
                let olen = g_tc_sinsts[si as i64].onearr_len;
                var oi: u32 = 0;
                while oi < olen {
                    if tc_type_eq(g_tc_type_ids[(ooff + oi) as i64], elem) { return true; }
                    oi += 1;
                }
                return false;
            }
        }
        return tc_elem_array_places(vd.type_id, elem) == 1;
    }
    var i: u32 = 0;
    while i < vd.onearr_len {
        if tc_type_eq(g_tc_type_ids[(vd.onearr_off + i) as i64], elem) { return true; }
        i += 1;
    }
    return false;
}

recursive fn tc_array_elems_reached_walk(tid: u32, obase: i64, vbase: i64) {
    if tid == NO_ID || tc_stopped() { return; }
    let t = g_ast_types[tid as i64];
    if !tc_kind_may_reach_array(t.kind) { return; }
    if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si == NO_ID || tc_stopped() { return; }
        if !g_tc_sinsts[si as i64].reached_ready && !g_tc_in_reached_fill &&
           g_tc_typesbuild == 0 && g_tc_sinsts[si as i64].validated {
            let _ = tc_struct_ensure_reached(tid, si);
        }
        if g_tc_sinsts[si as i64].reached_ready {
            let rlen = g_tc_sinsts[si as i64].reached_len;
            if rlen == 0 { return; }
            var vi0 = vbase;
            while vi0 < g_tc_tmp_vis.len {
                if tc_type_eq(g_tc_tmp_vis[vi0], tid) { return; }
                vi0 += 1;
            }
            g_tc_tmp_vis.push(tid);
            let roff = g_tc_sinsts[si as i64].reached_off;
            if g_tc_tmp_types2.len == obase {
                g_tc_tmp_types2.append(g_tc_type_ids[(roff as i64)..((roff + rlen) as i64)]);
            } else {
                var ri: u32 = 0;
                while ri < rlen {
                    let re = g_tc_type_ids[(roff + ri) as i64];
                    var seen = false;
                    var oi = obase;
                    while oi < g_tc_tmp_types2.len {
                        if tc_type_eq(g_tc_tmp_types2[oi], re) { seen = true; break; }
                        oi += 1;
                    }
                    if !seen { g_tc_tmp_types2.push(re); }
                    ri += 1;
                }
            }
            return;
        }
    }
    var vi = vbase;
    while vi < g_tc_tmp_vis.len {
        if tc_type_eq(g_tc_tmp_vis[vi], tid) { return; }
        vi += 1;
    }
    g_tc_tmp_vis.push(tid);
    if t.kind == TY_REF {
        tc_array_elems_reached_walk(tc_load_type(t.sub), obase, vbase);
    } else if t.kind == TY_SLICE {
        tc_array_elems_reached_walk(t.sub, obase, vbase);
    } else if t.kind == TY_ARRAY {
        var seen = false;
        var oi = obase;
        while oi < g_tc_tmp_types2.len {
            if tc_type_eq(g_tc_tmp_types2[oi], t.sub) { seen = true; break; }
            oi += 1;
        }
        if !seen { g_tc_tmp_types2.push(t.sub); }
        tc_array_elems_reached_walk(t.sub, obase, vbase);
    } else if t.kind == TY_STRUCT {
        let si = tc_get_struct_inst(tid);
        if si != NO_ID && !tc_stopped() {
            let inst = g_tc_sinsts[si as i64];
            var fi: u32 = 0;
            while fi < inst.ftypes_len {
                tc_array_elems_reached_walk(g_tc_type_ids[(inst.ftypes_off + fi) as i64], obase, vbase);
                fi += 1;
            }
        }
    } else if t.kind == TY_ENUM {
        let ei = tc_get_enum_inst(tid);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            var evi: u32 = 0;
            while evi < einst.vft_len {
                let vr = g_tc_vruns[(einst.vft_off + evi) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len {
                    tc_array_elems_reached_walk(g_tc_type_ids[(vr.ftypes_off + fi) as i64], obase, vbase);
                    fi += 1;
                }
                evi += 1;
            }
        }
    } else if t.kind == TY_VARIANT {
        let ei = tc_get_enum_inst(t.sub);
        if ei != NO_ID && !tc_stopped() {
            let einst = g_tc_einsts[ei as i64];
            if t.variant_idx < einst.vft_len {
                let vr = g_tc_vruns[(einst.vft_off + t.variant_idx) as i64];
                var fi: u32 = 0;
                while fi < vr.fields_len {
                    tc_array_elems_reached_walk(g_tc_type_ids[(vr.ftypes_off + fi) as i64], obase, vbase);
                    fi += 1;
                }
            }
        }
    }
}
