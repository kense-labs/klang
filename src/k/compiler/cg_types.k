// Pure-K self-hosted compiler — C11 codegen type system, packed layouts,
// mangled type identities, on-demand typedefs, runtime size walkers,
// untrusted-image verifiers (`from_bytes`), defaults, and structural equality
// (`src/codegen_types.h`).

import strutil;
import .token;
import .ast;
import .builtins;
import .tc_state;
import .tc_types;
import .cg_state;

// ============================================================================
// Type Utilities, Instantiations & Size Classes
// ============================================================================

fn cg_arr_size(tid: u32) -> i64 {
    let det = g_ast_types[tid as i64].detail_id as i64;
    if det < g_tc_ty_size.len { return g_tc_ty_size[det]; }
    return -1;
}

fn cg_len_store(tid: u32) -> i8 {
    let t = g_ast_types[tid as i64];
    if t.akind == AK_VAR {
        if t.storage < 0 { return IS_U32; }
        return t.storage;
    }
    return cg_limited_len_storage(cg_arr_size(tid));
}

fn cg_tag_store(en_id: u32) -> i8 {
    if g_ast_enums[en_id as i64].vars_len <= 256 { return IS_U8; }
    return IS_U16;
}

fn cg_tag_size(en_id: u32) -> i64 {
    return cg_int_size(cg_tag_store(en_id));
}

fn cg_ref_pool(tid: u32) -> u32 {
    let det = g_ast_types[tid as i64].detail_id as i64;
    if det < g_tc_ty_pool.len { return g_tc_ty_pool[det]; }
    return NO_ID;
}

fn cg_is_self_rel_ref(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && t.storage >= 0 && cg_ref_pool(tid) == NO_ID;
}

fn cg_callable_storage(tid: u32) -> u32 {
    let t = g_ast_types[tid as i64];
    if t.kind != TY_STRUCT { return NO_ID; }
    let st = g_ast_structs[t.sub as i64];
    if !st.callable_inline || t.args_len == 0 { return NO_ID; }
    return g_ast_type_ids[(t.args_off + t.args_len - 1) as i64];
}

fn cg_callable_cap(tid: u32) -> bool, i64 {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_CALLABLE {
        if (t.flags & TYF_CALLABLE_INLINE) != 0 {
            if t.size_expr == NO_ID { return true, 0; }
            let ok, v = tc_const_int(t.size_expr);
            return true, if ok { v } else { 0 };
        }
        return false, 0;
    }
    let stor = cg_callable_storage(tid);
    if stor != NO_ID { return true, cg_arr_size(stor); }
    return false, 0;
}

recursive fn cg_si(tid: u32) -> u32 {
    if tid < g_tc_ty_inst.len && g_tc_ty_inst[tid as i64] != NO_ID {
        return g_tc_ty_inst[tid as i64];
    }
    let t = g_ast_types[tid as i64];
    var cur = g_tc_st_insts[t.sub as i64];
    while cur != NO_ID {
        let inst = g_tc_sinsts[cur as i64];
        if inst.args_len == t.args_len {
            var ok = true;
            var i: u32 = 0;
            while i < inst.args_len {
                if !cg_teq(g_ast_type_ids[(inst.args_off + i) as i64],
                           g_ast_type_ids[(t.args_off + i) as i64]) {
                    ok = false;
                    break;
                }
                i += 1;
            }
            if ok {
                if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] = cur; }
                return cur;
            }
        }
        cur = inst.next_inst;
    }
    return NO_ID;
}

recursive fn cg_ei_of(tid: u32) -> u32 {
    if tid < g_tc_ty_inst.len && g_tc_ty_inst[tid as i64] != NO_ID {
        return g_tc_ty_inst[tid as i64];
    }
    let t = g_ast_types[tid as i64];
    var cur = g_tc_en_insts[t.sub as i64];
    while cur != NO_ID {
        let inst = g_tc_einsts[cur as i64];
        if inst.args_len == t.args_len {
            var ok = true;
            var i: u32 = 0;
            while i < inst.args_len {
                if !cg_teq(g_ast_type_ids[(inst.args_off + i) as i64],
                           g_ast_type_ids[(t.args_off + i) as i64]) {
                    ok = false;
                    break;
                }
                i += 1;
            }
            if ok {
                if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] = cur; }
                return cur;
            }
        }
        cur = inst.next_inst;
    }
    return NO_ID;
}

recursive fn cg_ei_var(tid: u32) -> u32 {
    return cg_ei_of(g_ast_types[tid as i64].sub);
}

recursive fn cg_teq(a: u32, b: u32) -> bool {
    if a == b { return true; }
    if a == NO_ID || b == NO_ID { return false; }
    let ta = g_ast_types[a as i64];
    let tb = g_ast_types[b as i64];
    if ta.kind != tb.kind { return false; }
    let k = ta.kind;
    if k == TY_INT { return ta.storage == tb.storage; }
    if k == TY_FLT { return ta.storage == tb.storage; }
    if k == TY_BOOL || k == TY_VOID || k == TY_FN { return true; }
    if k == TY_STRUCT { return cg_si(a) == cg_si(b); }
    if k == TY_ENUM {
        return cg_ei_of(a) == cg_ei_of(b) &&
               ((ta.flags & TYF_VARMODE) != 0) == ((tb.flags & TYF_VARMODE) != 0);
    }
    if k == TY_ARRAY {
        if ta.akind != tb.akind || !cg_teq(ta.sub, tb.sub) { return false; }
        if ta.akind == AK_FIXED || ta.akind == AK_LIMITED {
            return cg_arr_size(a) == cg_arr_size(b);
        }
        if ta.akind == AK_VAR { return cg_len_store(a) == cg_len_store(b); }
        return true;
    }
    if k == TY_SLICE { return cg_teq(ta.sub, tb.sub); }
    if k == TY_REF {
        return cg_teq(ta.sub, tb.sub) &&
               ((ta.flags & TYF_OPTIONAL) != 0) == ((tb.flags & TYF_OPTIONAL) != 0) &&
               ta.storage == tb.storage;
    }
    if k == TY_VARIANT {
        return ta.variant_idx == tb.variant_idx && cg_teq(ta.sub, tb.sub);
    }
    return false;
}

recursive fn cg_cls(tid: u32) -> u8 {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT { return if t.storage == IS_VARINT { SC_VARIABLE } else { SC_FIXED }; }
    if k == TY_REF { return if t.storage == IS_VARINT { SC_VARIABLE } else { SC_FIXED }; }
    if k == TY_STRUCT { return g_tc_sinsts[cg_si(tid) as i64].sclass; }
    if k == TY_ENUM {
        if (t.flags & TYF_VARMODE) != 0 { return g_tc_einsts[cg_ei_of(tid) as i64].varclass; }
        return SC_FIXED;
    }
    if k == TY_ARRAY {
        if t.akind == AK_FIXED { return SC_FIXED; }
        if t.akind == AK_VAR { return SC_VARIABLE; }
        if t.akind == AK_LIMITED { return if cg_arr_size(tid) >= 0 { SC_FIXED } else { SC_VARIABLE }; }
        return SC_RESIZABLE;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var c: u8  = SC_FIXED;
        var i: u32 = 0;
        while i < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
            if ft != NO_ID {
                let fc = cg_cls(ft);
                if fc > c { c = fc; }
            }
            i += 1;
        }
        return c;
    }
    return SC_FIXED;
}

fn cg_is_fix(tid: u32) -> bool { return cg_cls(tid) == SC_FIXED; }
fn cg_is_resz(tid: u32) -> bool { return cg_cls(tid) == SC_RESIZABLE; }
fn cg_is_root(tid: u32) -> bool { return cg_cls(tid) == SC_ROOT; }
fn cg_is_bytes_t(tid: u32) -> bool { let c = cg_cls(tid); return c == SC_VARIABLE || c == SC_RESIZABLE; }
fn cg_is_void_t(tid: u32) -> bool { return tid == NO_ID || g_ast_types[tid as i64].kind == TY_VOID; }

fn cg_is_static_limited(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    return t.kind == TY_ARRAY && t.akind == AK_LIMITED && cg_is_fix(tid);
}

fn cg_is_frame_obj(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    return t.kind == TY_STRUCT && g_tc_sinsts[cg_si(tid) as i64].frameobj;
}

fn cg_is_fat_ref(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    return t.kind == TY_REF && t.storage < 0 && cg_is_resz(t.sub);
}

fn cg_struct_like(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    return t.kind == TY_STRUCT || t.kind == TY_VARIANT ||
           t.kind == TY_CALLABLE || t.kind == TY_TASK ||
           (t.kind == TY_ENUM && (t.flags & TYF_VARMODE) == 0);
}

recursive fn cg_holds_fat_ref_in(tid: u32, ep: u32) -> bool {
    if cg_is_root(tid) { return true; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_REF { return cg_is_fat_ref(tid) || cg_holds_fat_ref_in(t.sub, ep); }
    if k == TY_SLICE || k == TY_ARRAY { return cg_holds_fat_ref_in(t.sub, ep); }
    if k == TY_STRUCT {
        let si = cg_si(tid);
        if g_cg_fat_si_mark[si as i64] == ep { return false; }
        g_cg_fat_si_mark[si as i64] = ep;
        let inst = g_tc_sinsts[si as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && cg_holds_fat_ref_in(ft, ep) { return true; }
            i += 1;
        }
        return false;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        if g_cg_fat_ei_mark[ei as i64] == ep { return false; }
        g_cg_fat_ei_mark[ei as i64] = ep;
        let einst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + vi) as i64];
            var i: u32 = 0;
            while i < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
                if ft != NO_ID && cg_holds_fat_ref_in(ft, ep) { return true; }
                i += 1;
            }
            vi += 1;
        }
        return false;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
            if ft != NO_ID && cg_holds_fat_ref_in(ft, ep) { return true; }
            i += 1;
        }
        return false;
    }
    return false;
}

fn cg_holds_fat_ref(tid: u32) -> bool {
    let ti = tid as i64;
    if ti < g_cg_fat_cache.len {
        let cv = g_cg_fat_cache[ti];
        if cv != 0 { return cv == 2; }
    } else {
        while g_cg_fat_cache.len < g_ast_types.len { g_cg_fat_cache.push(0); }
        if ti < g_cg_fat_cache.len {
            let cv = g_cg_fat_cache[ti];
            if cv != 0 { return cv == 2; }
        }
    }
    cg_ensure_inst_tables();
    g_cg_fat_ep += 1;
    if g_cg_fat_ep == 0 {
        var i: i64 = 0;
        while i < g_cg_fat_si_mark.len { g_cg_fat_si_mark[i] = 0; i += 1; }
        i = 0;
        while i < g_cg_fat_ei_mark.len { g_cg_fat_ei_mark[i] = 0; i += 1; }
        g_cg_fat_ep = 1;
    }
    let res = cg_holds_fat_ref_in(tid, g_cg_fat_ep);
    if ti < g_cg_fat_cache.len { g_cg_fat_cache[ti] = if res { 2 } else { 1 }; }
    return res;
}

// ============================================================================
// Packed Layouts & Fixed Storage Sizes
// ============================================================================

fn cg_packed_pad_align(tid: u32) -> i64 {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return if t.storage == IS_VARINT { 1 } else { cg_int_size(t.storage) }; }
    if t.kind == TY_FLT { return if t.storage == FS_F32 { 4 } else { 8 }; }
    if t.kind == TY_REF {
        if t.storage >= 0 { return if t.storage == IS_VARINT { 1 } else { cg_int_size(t.storage) }; }
        return g_cg_opts.pointer_bytes;
    }
    if t.kind == TY_SLICE || t.kind == TY_CALLABLE { return g_cg_opts.pointer_bytes; }
    if t.kind == TY_TASK { return 8; }
    return 1;
}

recursive fn cg_layout_fields_slice(foff: u32, flen: u32, ftypes_off: u32) -> CgLayout {
    // Compute sizes of all non-pad fields first so nested layouts never interleave
    // with our contiguous g_cg_lo_offs push!
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        if !f.is_pad {
            let _ = cg_fixed_size(g_tc_type_ids[(ftypes_off + i) as i64]);
        }
        i += 1;
    }
    let offs_off = g_cg_lo_offs.len as u32;
    var bytes: i64 = 0;
    i = 0;
    while i < flen {
        g_cg_lo_offs.push(bytes);
        let f = g_ast_fields[(foff + i) as i64];
        if !f.is_pad {
            bytes = cg_add_layout_bytes(bytes, cg_fixed_size(g_tc_type_ids[(ftypes_off + i) as i64]));
        } else if f.pad_size >= 0 {
            bytes = cg_add_layout_bytes(bytes, f.pad_size);
        } else {
            var next_ty = NO_ID;
            var j = i + 1;
            while j < flen {
                let ft = g_tc_type_ids[(ftypes_off + j) as i64];
                if ft != NO_ID { next_ty = ft; break; }
                j += 1;
            }
            let al = if next_ty == NO_ID { 1 } else { cg_packed_pad_align(next_ty) };
            bytes = cg_add_layout_bytes(bytes, (al - (bytes % al)) % al);
        }
        i += 1;
    }
    return CgLayout { offs_off: offs_off, offs_len: flen, size: bytes, computed: true };
}

recursive fn cg_struct_layout(si: u32) -> CgLayout {
    cg_ensure_inst_tables();
    if g_cg_si_layout[si as i64].computed { return g_cg_si_layout[si as i64]; }
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    let lo = cg_layout_fields_slice(st.fields_off, st.fields_len, inst.ftypes_off);
    g_cg_si_layout[si as i64] = lo;
    return lo;
}

recursive fn cg_variant_layout(ei: u32, vi: u32) -> CgLayout {
    cg_ensure_inst_tables();
    let idx = (g_cg_ei_vlo_off[ei as i64] + vi) as i64;
    if g_cg_vlayouts[idx].computed { return g_cg_vlayouts[idx]; }
    let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
    let lo = cg_layout_fields_slice(run.fields_off, run.fields_len, run.ftypes_off);
    g_cg_vlayouts[idx] = lo;
    return lo;
}

recursive fn cg_fixed_size(tid: u32) -> i64 {
    cg_ensure_type_tables();
    if g_cg_ty_fsize[tid as i64] >= 0 { return g_cg_ty_fsize[tid as i64]; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    var sz: i64 = 0;
    if k == TY_BOOL {
        sz = 1;
    } else if k == TY_INT {
        sz = cg_int_size(t.storage);
    } else if k == TY_FLT {
        sz = if t.storage == FS_F32 { 4 } else { 8 };
    } else if k == TY_REF {
        if t.storage >= 0 { sz = cg_int_size(t.storage); }
        else if cg_is_resz(t.sub) { sz = 2 * g_cg_opts.pointer_bytes; }
        else { sz = g_cg_opts.pointer_bytes; }
    } else if k == TY_SLICE {
        sz = g_cg_opts.pointer_bytes + 8;
    } else if k == TY_CALLABLE {
        let is_in, cap = cg_callable_cap(tid);
        if is_in { sz = cg_add_layout_bytes(g_cg_opts.pointer_bytes, cap); }
        else { sz = 2 * g_cg_opts.pointer_bytes; }
    } else if k == TY_TASK {
        sz = 8;
    } else if k == TY_STRUCT {
        let ssz = cg_struct_layout(cg_si(tid)).size;
        sz = if ssz > 1 { ssz } else { 1 };
    } else if k == TY_VARIANT {
        sz = cg_variant_layout(cg_ei_var(tid), t.variant_idx).size;
    } else if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let nv = g_ast_enums[en_id as i64].vars_len;
        var payload: i64 = 0;
        var vi:      u32 = 0;
        while vi < nv {
            let vs = cg_variant_layout(ei, vi).size;
            if vs > payload { payload = vs; }
            vi += 1;
        }
        sz = cg_add_layout_bytes(cg_tag_size(en_id), payload);
    } else if k == TY_ARRAY {
        let length = cg_arr_size(tid);
        let elem = cg_fixed_size(t.sub);
        var bytes: i64 = 0;
        if elem > 0 && length > CG_INT64_MAX / elem { bytes = CG_INT64_MAX; }
        else { bytes = elem * length; }
        if t.akind == AK_FIXED { sz = bytes; }
        else { sz = cg_add_layout_bytes(bytes, cg_int_size(cg_limited_len_storage(length))); }
    }
    g_cg_ty_fsize[tid as i64] = sz;
    return sz;
}

fn cg_is_large_fixed(tid: u32) -> bool {
    return cg_is_fix(tid) && cg_fixed_size(tid) > CG_NATIVE_VALUE_LIMIT;
}

fn cg_ptr_abi(tid: u32) -> bool {
    return cg_is_fix(tid) && cg_fixed_size(tid) > CG_FIXED_PTR_ABI_LIMIT;
}

fn cg_large_fixed_on_stack(tid: u32) -> bool {
    if !cg_is_large_fixed(tid) { return false; }
    if g_cg_curspec != NO_ID && (g_tc_specs[g_cg_curspec as i64].flags & SPF_INCYCLE) != 0 {
        return false;
    }
    return true;
}

recursive fn cg_needs_stack(tid: u32) -> bool {
    if cg_is_bytes_t(tid) || cg_is_large_fixed(tid) { return true; }
    if !cg_is_root(tid) { return false; }
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    var i: u32 = 0;
    while i < inst.ftypes_len {
        let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
        if ft != NO_ID && cg_needs_stack(ft) { return true; }
        i += 1;
    }
    return false;
}

// ============================================================================
// Frame Objects & Resizable Headers
// ============================================================================

recursive fn cg_fo_tail_hdr(tid: u32, obj: CgStr) -> CgStr {
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    let st = g_ast_structs[inst.st_id as i64];
    let ti = tc_last_real_field(st.fields_off, st.fields_len) as u32;
    let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + ti) as i64].name);
    let s = cg_cat_str_s_str(obj, ".", fnm);
    let ft = g_tc_type_ids[(inst.ftypes_off + ti) as i64];
    if cg_is_frame_obj(ft) { return cg_fo_tail_hdr(ft, s); }
    return s;
}

recursive fn cg_fo_tail_arr(tid: u32) -> u32 {
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    let st = g_ast_structs[inst.st_id as i64];
    let ti = tc_last_real_field(st.fields_off, st.fields_len) as u32;
    let ft = g_tc_type_ids[(inst.ftypes_off + ti) as i64];
    if cg_is_frame_obj(ft) { return cg_fo_tail_arr(ft); }
    return ft;
}

recursive fn cg_fo_bytes_prefix(tid: u32) -> i64 {
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var n: i64 = 0;
    var i: u32 = 0;
    while i < st.fields_len {
        let f = g_ast_fields[(st.fields_off + i) as i64];
        if f.is_pad {
            if f.pad_size > 0 { n += f.pad_size; }
            i += 1;
            continue;
        }
        let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
        if cg_is_resz(ft) {
            return n + (if cg_is_frame_obj(ft) { cg_fo_bytes_prefix(ft) } else { 0 });
        }
        n += cg_fixed_size(ft);
        i += 1;
    }
    return n;
}

fn cg_rz_len_lv(tid: u32, h: CgStr) -> CgStr {
    if cg_is_frame_obj(tid) { return h; }
    return cg_cat_sc(h, ".len");
}

fn cg_global_len_lv(vid: u32) -> CgStr {
    return cg_rz_len_lv(g_tc_vars[vid as i64].type_id, g_cg_gnames[vid as i64]);
}

// ============================================================================
// Mangled Type Identities
// ============================================================================

fn cg_variant_mangle_parent(variant: AstType) -> u32 {
    let parent = variant.sub;
    if (g_ast_types[parent as i64].flags & TYF_VARMODE) == 0 { return parent; }
    // The tag layout belongs to the enum. Its payload has the same C type
    // whether reached through a fixed- or variable-mode enum.
    let payload = cg_variant_type(parent, variant.variant_idx);
    return g_ast_types[payload as i64].sub;
}

recursive fn cg_same_mangle(a: u32, b: u32) -> bool {
    if a == b { return true; }
    if a == NO_ID || b == NO_ID { return false; }
    let ta = g_ast_types[a as i64];
    let tb = g_ast_types[b as i64];
    if ta.kind != tb.kind { return false; }
    let k = ta.kind;
    if k == TY_INT {
        let aix = (ta.flags & TYF_HAS_IX) != 0;
        let bix = (tb.flags & TYF_HAS_IX) != 0;
        if ta.storage != tb.storage || aix != bix { return false; }
        if !aix { return true; }
        return cg_ref_pool(a) == cg_ref_pool(b) &&
               ((ta.flags & TYF_IX_UPTO) != 0) == ((tb.flags & TYF_IX_UPTO) != 0);
    }
    if k == TY_STRUCT {
        if ta.sub != tb.sub || ta.args_len != tb.args_len { return false; }
        var i: u32 = 0;
        while i < ta.args_len {
            if !cg_same_mangle(g_ast_type_ids[(ta.args_off + i) as i64],
                               g_ast_type_ids[(tb.args_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_ENUM {
        if ta.sub != tb.sub ||
           ((ta.flags & TYF_VARMODE) != 0) != ((tb.flags & TYF_VARMODE) != 0) ||
           ta.args_len != tb.args_len {
            return false;
        }
        var i: u32 = 0;
        while i < ta.args_len {
            if !cg_same_mangle(g_ast_type_ids[(ta.args_off + i) as i64],
                               g_ast_type_ids[(tb.args_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_VARIANT {
        return ta.variant_idx == tb.variant_idx &&
               cg_same_mangle(cg_variant_mangle_parent(ta), cg_variant_mangle_parent(tb));
    }
    if k == TY_ARRAY {
        if ta.akind != tb.akind || !cg_same_mangle(ta.sub, tb.sub) { return false; }
        if ta.akind == AK_FIXED || ta.akind == AK_LIMITED {
            return cg_arr_size(a) == cg_arr_size(b);
        }
        if ta.akind == AK_VAR { return cg_len_store(a) == cg_len_store(b); }
        return true;
    }
    if k == TY_SLICE { return cg_same_mangle(ta.sub, tb.sub); }
    if k == TY_REF {
        return ((ta.flags & TYF_OPTIONAL) != 0) == ((tb.flags & TYF_OPTIONAL) != 0) &&
               ta.storage == tb.storage && cg_same_mangle(ta.sub, tb.sub);
    }
    if k == TY_TASK {
        if ta.args_len != tb.args_len { return false; }
        var i: u32 = 0;
        while i < ta.args_len {
            if !cg_same_mangle(g_ast_type_ids[(ta.args_off + i) as i64],
                               g_ast_type_ids[(tb.args_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_CALLABLE {
        let ai, ac = cg_callable_cap(a);
        let bi, bc = cg_callable_cap(b);
        if ai != bi || ac != bc || ta.args_len != tb.args_len || ta.rets_len != tb.rets_len {
            return false;
        }
        var i: u32 = 0;
        while i < ta.args_len {
            if !cg_same_mangle(g_ast_type_ids[(ta.args_off + i) as i64],
                               g_ast_type_ids[(tb.args_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        i = 0;
        while i < ta.rets_len {
            if !cg_same_mangle(g_ast_type_ids[(ta.rets_off + i) as i64],
                               g_ast_type_ids[(tb.rets_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    return cg_teq(a, b);
}

recursive fn cg_raw_mangle(tid: u32) -> CgStr {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT {
        if t.storage == IS_VARINT { return cg_str_add("vi"); }
        if (t.flags & TYF_HAS_IX) == 0 { return cg_str_add(cg_int_sfx(t.storage)); }
        cg_ensure_var_tables();
        let arr_vid = cg_ref_pool(tid);
        var ix_num = g_cg_ix_id[arr_vid as i64];
        if ix_num < 0 {
            ix_num = g_cg_ix_next;
            g_cg_ix_next += 1;
            g_cg_ix_id[arr_vid as i64] = ix_num;
        }
        let off = cg_str_begin();
        cg_str_push_s(cg_int_sfx(t.storage));
        cg_str_push_c(if (t.flags & TYF_IX_UPTO) != 0 { 'b' } else { 'x' });
        cg_str_push_i64(ix_num);
        return cg_str_end(off);
    }
    if k == TY_FLT {
        return cg_str_add(if t.storage == FS_F32 { "f32" } else { "f64" });
    }
    if k == TY_BOOL { return cg_str_add("b"); }
    if k == TY_STRUCT {
        let st = g_ast_structs[t.sub as i64];
        let mark = cg_nest_mark();
        let base = cg_sanitize_ns_ast(st.ns, st.name);
        cg_nest_str(base);
        var i: u32 = 0;
        while i < t.args_len {
            let am = cg_mangle(g_ast_type_ids[(t.args_off + i) as i64]);
            cg_nest_c('_');
            cg_nest_str(am);
            i += 1;
        }
        return cg_nest_to_str(mark);
    }
    if k == TY_ENUM {
        let en = g_ast_enums[t.sub as i64];
        let mark = cg_nest_mark();
        let base = cg_sanitize_ns_ast(en.ns, en.name);
        cg_nest_str(base);
        var i: u32 = 0;
        while i < t.args_len {
            let am = cg_mangle(g_ast_type_ids[(t.args_off + i) as i64]);
            cg_nest_c('_');
            cg_nest_str(am);
            i += 1;
        }
        if (t.flags & TYF_VARMODE) != 0 { cg_nest_s("_vm"); }
        return cg_nest_to_str(mark);
    }
    if k == TY_VARIANT {
        let am = cg_mangle(cg_variant_mangle_parent(t));
        let en = g_ast_enums[g_ast_types[t.sub as i64].sub as i64];
        let v = g_ast_variants[(en.vars_off + t.variant_idx) as i64];
        let off = cg_str_begin();
        cg_str_push_str(am);
        cg_str_push_c('_');
        cg_str_push_ast(v.name);
        cg_str_push_s("_p");
        return cg_str_end(off);
    }
    if k == TY_ARRAY {
        let sm = cg_mangle(t.sub);
        let off = cg_str_begin();
        if t.akind == AK_FIXED {
            cg_str_push_c('a');
            cg_str_push_i64(cg_arr_size(tid));
            cg_str_push_c('_');
            cg_str_push_str(sm);
        } else if t.akind == AK_VAR {
            cg_str_push_c('v');
            cg_str_push_s(ast_int_storage_name(cg_len_store(tid)));
            cg_str_push_c('_');
            cg_str_push_str(sm);
        } else if t.akind == AK_LIMITED {
            let sz = cg_arr_size(tid);
            if sz >= 0 {
                cg_str_push_c('l');
                cg_str_push_i64(sz);
                cg_str_push_c('_');
                cg_str_push_str(sm);
            } else {
                cg_str_push_s("lv_");
                cg_str_push_str(sm);
            }
        } else if t.akind == AK_GROW {
            cg_str_push_s("gw_");
            cg_str_push_str(sm);
        } else {
            cg_str_push_s("gx_");
            cg_str_push_str(sm);
        }
        return cg_str_end(off);
    }
    if k == TY_SLICE {
        let sm = cg_mangle(t.sub);
        return cg_cat_ss("sl_", sm);
    }
    if k == TY_REF {
        let sm = cg_mangle(t.sub);
        let off = cg_str_begin();
        cg_str_push_c(if (t.flags & TYF_OPTIONAL) != 0 { 'o' } else { 'r' });
        if t.storage >= 0 {
            cg_str_push_c('l');
            cg_str_push_s(ast_int_storage_name(t.storage));
        }
        cg_str_push_c('_');
        cg_str_push_str(sm);
        return cg_str_end(off);
    }
    if k == TY_TASK {
        let mark = cg_nest_mark();
        cg_nest_s("task");
        var i: u32 = 0;
        while i < t.args_len {
            let am = cg_mangle(g_ast_type_ids[(t.args_off + i) as i64]);
            cg_nest_c('_');
            cg_nest_str(am);
            i += 1;
        }
        return cg_nest_to_str(mark);
    }
    if k == TY_CALLABLE {
        let mark = cg_nest_mark();
        let is_in, cap = cg_callable_cap(tid);
        cg_nest_s("fn");
        if is_in {
            cg_nest_s("_in");
            cg_nest_i64(cap);
        }
        var i: u32 = 0;
        while i < t.args_len {
            let am = cg_mangle(g_ast_type_ids[(t.args_off + i) as i64]);
            cg_nest_c('_');
            cg_nest_str(am);
            i += 1;
        }
        cg_nest_s("_r");
        i = 0;
        while i < t.rets_len {
            let rm = cg_mangle(g_ast_type_ids[(t.rets_off + i) as i64]);
            cg_nest_c('_');
            cg_nest_str(rm);
            i += 1;
        }
        return cg_nest_to_str(mark);
    }
    return cg_str_add("void");
}

recursive fn cg_mangle(tid: u32) -> CgStr {
    cg_ensure_type_tables();
    let cached = g_cg_ty_mangle[tid as i64];
    if cached.len > 0 { return cached; }
    let raw = cg_raw_mangle(tid);
    let has_head, head_idx = cg_smap_get_str(g_cg_mown_tbl[..], raw);
    if has_head {
        var cur = head_idx;
        while cur != NO_ID {
            let own = g_cg_mown_nodes[cur as i64];
            if cg_same_mangle(own.type_id, tid) {
                g_cg_ty_mangle[tid as i64] = own.mangle;
                return own.mangle;
            }
            cur = own.next;
        }
    }
    var m = raw;
    var n: i64 = 1;
    while cg_sset_has_str(g_cg_mangles_tbl[..], m) {
        m = cg_cat_str_s_i(raw, "_m", n);
        n += 1;
    }
    let _ = cg_sset_insert(g_cg_mangles_tbl, g_cg_mangles_cnt, m);
    let node_id = g_cg_mown_nodes.len as u32;
    g_cg_mown_nodes.push(CgMangleOwner {
        type_id: tid,
        mangle:  m,
        next:    if has_head { head_idx } else { NO_ID },
    });
    let _ = cg_smap_put(g_cg_mown_tbl, g_cg_mown_cnt, raw, node_id);
    g_cg_ty_mangle[tid as i64] = m;
    return m;
}

// ============================================================================
// On-Demand C Type Emission (`CT`, `NameCT`, Tag Enums, Variant Types)
// ============================================================================

fn cg_emit_core_types() {
    if g_cg_corebuiltins { return; }
    g_cg_corebuiltins = true;
    cg_out_s(g_cg_tdecls, "typedef struct { uint8_t *base; int64_t len; } k_rhdr;\n");
    cg_out_s(g_cg_tdecls, "typedef struct { k_rhdr *hdr; k_stack *stk; } k_rref;\n");
    cg_out_s(g_cg_tdecls, "typedef struct { k_rhdr *hdr; k_stack *stk; k_rhdr *fl; k_stack *flstk; } k_pref;\n\n");
    let _ = cg_sset_insert(g_cg_used_tbl, g_cg_used_cnt, cg_str_add("k_rhdr"));
    let _ = cg_sset_insert(g_cg_used_tbl, g_cg_used_cnt, cg_str_add("k_rref"));
    let _ = cg_sset_insert(g_cg_used_tbl, g_cg_used_cnt, cg_str_add("k_pref"));
}

fn cg_name_ct(tid: u32) -> CgStr {
    let m = cg_mangle(tid);
    let ok, idx = cg_smap_get_str(g_cg_ctypes_tbl[..], m);
    if ok { return g_cg_ct_names[idx as i64]; }
    cg_emit_core_types();
    let name = cg_unique(m);
    let cid = g_cg_ct_names.len as u32;
    g_cg_ct_names.push(name);
    let _ = cg_smap_put(g_cg_ctypes_tbl, g_cg_ctypes_cnt, m, cid);
    if cg_struct_like(tid) {
        cg_out_s(g_cg_tdecls, "typedef struct ");
        cg_out_str(g_cg_tdecls, name);
        cg_out_c(g_cg_tdecls, ' ');
        cg_out_str(g_cg_tdecls, name);
        cg_out_s(g_cg_tdecls, ";\n");
    }
    return name;
}

recursive fn cg_rz_ct(tid: u32) -> CgStr {
    if cg_is_frame_obj(tid) { return cg_ct(tid, true); }
    return cg_str_add("k_rhdr");
}

fn cg_fo_prefix_size(tid: u32) -> CgStr {
    let ct = cg_ct(tid, true);
    return cg_cat_s_str_s("(sizeof(", ct, ") - sizeof(k_rhdr))");
}

fn cg_ensure_tag_enum(ei: u32) {
    cg_ensure_inst_tables();
    if g_cg_tag_emitted[ei as i64] != 0 { return; }
    g_cg_tag_emitted[ei as i64] = 1;
    let einst = g_tc_einsts[ei as i64];
    let en = g_ast_enums[einst.en_id as i64];
    let mark = cg_nest_mark();
    cg_nest_str(cg_sanitize_ns_ast(en.ns, en.name));
    var i: u32 = 0;
    while i < einst.args_len {
        let am = cg_mangle(g_ast_type_ids[(einst.args_off + i) as i64]);
        cg_nest_c('_');
        cg_nest_str(am);
        i += 1;
    }
    let raw = cg_nest_to_str(mark);
    var base = raw;
    var n: i64 = 1;
    while !cg_sset_insert(g_cg_tagbases_tbl, g_cg_tagbases_cnt, base) {
        base = cg_cat_str_s_i(raw, "_m", n);
        n += 1;
    }
    g_cg_tag_prefix[ei as i64] = base;
    let dmark = cg_nest_mark();
    cg_nest_s("enum {\n");
    var vi: u32 = 0;
    while vi < en.vars_len {
        let vn = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
        cg_nest_s("    ");
        cg_nest_str(base);
        cg_nest_c('_');
        cg_nest_str(vn);
        cg_nest_s("_k = ");
        cg_nest_i64(vi);
        cg_nest_s(",\n");
        vi += 1;
    }
    cg_nest_s("};\n\n");
    cg_nest_flush(g_cg_tdecls, dmark);
}

fn cg_tag_const(ei: u32, vi: u32) -> CgStr {
    cg_ensure_tag_enum(ei);
    let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
    let vn = cg_sanitize_ast(g_ast_variants[(en.vars_off + vi) as i64].name);
    let off = cg_str_begin();
    cg_str_push_str(g_cg_tag_prefix[ei as i64]);
    cg_str_push_c('_');
    cg_str_push_str(vn);
    cg_str_push_s("_k");
    return cg_str_end(off);
}

fn cg_variant_type(enum_tid: u32, vi: u32) -> u32 {
    cg_ensure_inst_tables();
    let ei = cg_ei_of(enum_tid);
    let slot = (g_cg_ei_vlo_off[ei as i64] + vi) as i64;
    if g_cg_vtypes[slot] != NO_ID { return g_cg_vtypes[slot]; }
    let et = g_ast_types[enum_tid as i64];
    let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
    let v = g_ast_variants[(en.vars_off + vi) as i64];
    var base = enum_tid;
    if (et.flags & TYF_VARMODE) != 0 {
        var fnt = et;
        fnt.flags = fnt.flags & (~TYF_VARMODE);
        fnt.detail_id = NO_ID;
        base = tc_new_type(fnt);
        g_tc_ty_inst[base as i64] = ei;
    }
    let vt = tc_new_type(AstType {
        kind:        TY_VARIANT,
        fileidx:     et.fileidx,
        line:        et.line,
        col:         et.col,
        sub:         base,
        variant_idx: vi,
        name:        v.name,
    });
    cg_ensure_type_tables();
    g_cg_vtypes[slot] = vt;
    return vt;
}

recursive fn cg_emit_c_fields_nest(foff: u32, flen: u32, ftypes_off: u32) {
    var n = flen;
    while n > 0 {
        let ft = g_tc_type_ids[(ftypes_off + n - 1) as i64];
        if ft != NO_ID && cg_is_resz(ft) { n -= 1; } else { break; }
    }
    let lo = cg_layout_fields_slice(foff, n, ftypes_off);
    var npad: i64 = 0;
    var i:    u32 = 0;
    while i < n {
        let f = g_ast_fields[(foff + i) as i64];
        if f.is_pad {
            let next_off = if i + 1 < n { g_cg_lo_offs[(lo.offs_off + i + 1) as i64] } else { lo.size };
            let sz = next_off - g_cg_lo_offs[(lo.offs_off + i) as i64];
            if sz > 0 {
                cg_nest_s("    uint8_t k_pad");
                cg_nest_i64(npad);
                cg_nest_c('[');
                cg_nest_i64(sz);
                cg_nest_s("];\n");
                npad += 1;
            }
            i += 1;
            continue;
        }
        let fct = cg_ct(g_tc_type_ids[(ftypes_off + i) as i64], false);
        let fnm = cg_sanitize_ast(f.name);
        cg_nest_s("    ");
        cg_nest_str(fct);
        cg_nest_c(' ');
        cg_nest_str(fnm);
        cg_nest_s(";\n");
        i += 1;
    }
    i = n;
    while i < flen {
        cg_emit_core_types();
        let rct = cg_rz_ct(g_tc_type_ids[(ftypes_off + i) as i64]);
        let fnm = cg_sanitize_ast(g_ast_fields[(foff + i) as i64].name);
        cg_nest_s("    ");
        cg_nest_str(rct);
        cg_nest_c(' ');
        cg_nest_str(fnm);
        cg_nest_s(";\n");
        i += 1;
    }
}

recursive fn cg_ct(tid: u32, unaligned: bool) -> CgStr {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT { return cg_str_add(cg_int_ct(t.storage, unaligned)); }
    if k == TY_FLT {
        if t.storage == FS_F32 { return cg_str_add(if unaligned { "k_f32" } else { "float" }); }
        return cg_str_add(if unaligned { "k_f64" } else { "double" });
    }
    if k == TY_BOOL { return cg_str_add("uint8_t"); }
    if k == TY_VOID { return cg_str_add("void"); }
    if k == TY_REF {
        if t.storage >= 0 { return cg_str_add(cg_int_ct(t.storage, unaligned)); }
        cg_emit_core_types();
        if cg_is_resz(t.sub) { return cg_str_add("k_rref"); }
        if !unaligned {
            let sub = if cg_is_bytes_t(t.sub) { cg_str_add("uint8_t") }
                      else if cg_struct_like(t.sub) { cg_name_ct(t.sub) }
                      else { cg_ct(t.sub, true) };
            return cg_cat_sc(sub, " *");
        }
        let name = cg_name_ct(tid);
        let m = cg_mangle(tid);
        if cg_sset_insert(g_cg_cdef_tbl, g_cg_cdef_cnt, m) {
            let sub = if cg_is_bytes_t(t.sub) { cg_str_add("uint8_t") }
                      else if cg_struct_like(t.sub) { cg_name_ct(t.sub) }
                      else { cg_ct(t.sub, true) };
            cg_out_s(g_cg_tdecls, "typedef ");
            cg_out_str(g_cg_tdecls, sub);
            cg_out_s(g_cg_tdecls, " *");
            cg_out_str(g_cg_tdecls, name);
            cg_out_s(g_cg_tdecls, " K_ALIGN1;\n");
        }
        return name;
    }

    let name = cg_name_ct(tid);
    let m = cg_mangle(tid);
    if cg_sset_has_str(g_cg_cdef_tbl[..], m) { return name; }
    if k == TY_VARIANT && g_tc_einsts[cg_ei_var(tid) as i64].allfixed {
        let _ = cg_ct(t.sub, true);
        if cg_sset_has_str(g_cg_cdef_tbl[..], m) { return name; }
    }
    let _ = cg_sset_insert(g_cg_cdef_tbl, g_cg_cdef_cnt, m);

    if k == TY_SLICE {
        if cg_struct_like(t.sub) && !cg_is_bytes_t(t.sub) {
            let sname = cg_name_ct(t.sub);
            cg_out_s(g_cg_tdecls, "typedef struct { ");
            cg_out_str(g_cg_tdecls, sname);
            cg_out_s(g_cg_tdecls, " *data; int64_t len; } ");
            cg_out_str(g_cg_tdecls, name);
            cg_out_s(g_cg_tdecls, ";\n\n");
            let _ = cg_sset_insert(g_cg_slicects_tbl, g_cg_slicects_cnt, name);
            let _ = cg_ct(t.sub, true);
            return name;
        }
        let dmark = cg_nest_mark();
        let e = if cg_is_bytes_t(t.sub) { cg_str_add("uint8_t") } else { cg_ct(t.sub, true) };
        cg_nest_s("typedef struct { ");
        cg_nest_str(e);
        cg_nest_s(" *data; int64_t len; } ");
        cg_nest_str(name);
        cg_nest_s(";\n\n");
        let _ = cg_sset_insert(g_cg_slicects_tbl, g_cg_slicects_cnt, name);
        cg_nest_flush(g_cg_tdecls, dmark);
        return name;
    }

    let dmark = cg_nest_mark();
    if k == TY_ARRAY {
        let e = cg_ct(t.sub, false);
        let sz = cg_arr_size(tid);
        let arrn = if sz > 0 { sz } else { 1 };
        if t.akind == AK_FIXED {
            cg_nest_s("typedef struct { ");
            cg_nest_str(e);
            cg_nest_s(" e[");
            cg_nest_i64(arrn);
            cg_nest_s("]; } ");
            cg_nest_str(name);
            cg_nest_s(";\n");
        } else {
            cg_nest_s("typedef struct { ");
            cg_nest_s(cg_int_ct(cg_len_store(tid), false));
            cg_nest_s(" len; ");
            cg_nest_str(e);
            cg_nest_s(" e[");
            cg_nest_i64(arrn);
            cg_nest_s("]; } ");
            cg_nest_str(name);
            cg_nest_s(";\n");
        }
    } else if k == TY_STRUCT {
        let si = cg_si(tid);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        cg_nest_s("struct ");
        cg_nest_str(name);
        cg_nest_s(" {\n");
        if st.callable_arity >= 0 {
            cg_nest_s("    void (*invoke_g)(const void *, void *const *, void *const *, int64_t, const k_loc *);\n");
            let stor = cg_callable_storage(tid);
            if stor != NO_ID {
                let bytes = cg_arr_size(stor);
                if bytes != 0 {
                    cg_nest_s("    uint8_t storage_g[");
                    cg_nest_i64(bytes);
                    cg_nest_s("];\n");
                }
            } else {
                cg_nest_s("    const void *environment_g;\n");
            }
        } else if tc_empty_layout(st.fields_off, st.fields_len) {
            cg_nest_s("    uint8_t k_empty;\n");
        } else if st.is_root {
            var i: u32 = 0;
            while i < inst.ftypes_len {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID {
                    let rt = tc_new_type(AstType {
                        kind:    TY_REF,
                        storage: -1,
                        fileidx: t.fileidx,
                        line:    t.line,
                        col:     t.col,
                        sub:     ft,
                    });
                    cg_ensure_type_tables();
                    let rct = cg_ct(rt, true);
                    let fnm = cg_sanitize_ast(g_ast_fields[(st.fields_off + i) as i64].name);
                    cg_nest_s("    ");
                    cg_nest_str(rct);
                    cg_nest_c(' ');
                    cg_nest_str(fnm);
                    cg_nest_s(";\n");
                }
                i += 1;
            }
        } else {
            cg_emit_c_fields_nest(st.fields_off, st.fields_len, inst.ftypes_off);
        }
        cg_nest_s("};\n");
    } else if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        cg_nest_s("struct ");
        cg_nest_str(name);
        cg_nest_s(" {\n");
        if tc_empty_layout(run.fields_off, run.fields_len) {
            cg_nest_s("    uint8_t k_empty;\n");
        } else {
            cg_emit_c_fields_nest(run.fields_off, run.fields_len, run.ftypes_off);
        }
        cg_nest_s("};\n");
    } else if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let en = g_ast_enums[en_id as i64];
        cg_ensure_tag_enum(ei);
        cg_nest_s("struct ");
        cg_nest_str(name);
        cg_nest_s(" {\n    ");
        cg_nest_s(cg_int_ct(cg_tag_store(en_id), false));
        cg_nest_s(" tag;\n");
        let mmark = cg_nest_mark();
        cg_nest_s("    union {\n");
        var has_m = false;
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            if !tc_empty_layout(v.fields_off, v.fields_len) {
                has_m = true;
                let vt = cg_variant_type(tid, vi);
                let vct = cg_ct(vt, true);
                let vnm = cg_sanitize_ast(v.name);
                cg_nest_s("        ");
                cg_nest_str(vct);
                cg_nest_s(" v_");
                cg_nest_str(vnm);
                cg_nest_s(";\n");
            }
            vi += 1;
        }
        if has_m {
            cg_nest_s("    } u;\n");
        } else {
            cg_nest_pop(mmark);
        }
        cg_nest_s("};\n");
    } else if k == TY_CALLABLE {
        cg_nest_s("struct ");
        cg_nest_str(name);
        cg_nest_s(" {\n");
        cg_nest_s("    void (*invoke_g)(const void *, void *const *, void *const *, int64_t, const k_loc *);\n");
        let is_in, cap = cg_callable_cap(tid);
        if is_in {
            if cap != 0 {
                cg_nest_s("    uint8_t storage_g[");
                cg_nest_i64(cap);
                cg_nest_s("];\n");
            }
        } else {
            cg_nest_s("    const void *environment_g;\n");
        }
        cg_nest_s("};\n");
    } else if k == TY_TASK {
        cg_nest_s("struct ");
        cg_nest_str(name);
        cg_nest_s(" {\n    uint64_t token_g;\n};\n");
    }
    cg_nest_c('\n');
    cg_nest_flush(g_cg_tdecls, dmark);
    return name;
}

// ============================================================================
// Runtime Size Walkers (`k_size_<mangle>`) & `MinBytes`
// ============================================================================

recursive fn cg_emit_size_elems_nest(elem: u32, q: CgStr) {
    if cg_is_fix(elem) {
        cg_nest_s("    ");
        cg_nest_str(q);
        cg_nest_s(" += n * ");
        cg_nest_i64(cg_fixed_size(elem));
        cg_nest_s(";\n");
    } else {
        let sfn = cg_size_fn(elem);
        cg_nest_s("    for (int64_t i = 0; i < n; i++) ");
        cg_nest_str(q);
        cg_nest_s(" += ");
        cg_nest_str(sfn);
        cg_nest_c('(');
        cg_nest_str(q);
        cg_nest_s(");\n");
    }
}

recursive fn cg_emit_size_walk_nest(tid: u32, q: CgStr) {
    if cg_is_fix(tid) {
        cg_nest_s("    ");
        cg_nest_str(q);
        cg_nest_s(" += ");
        cg_nest_i64(cg_fixed_size(tid));
        cg_nest_s(";\n");
        return;
    }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT || k == TY_REF {
        cg_nest_s("    ");
        cg_nest_str(q);
        cg_nest_s(" += k_uleb_size(");
        cg_nest_str(q);
        cg_nest_s(");\n");
        return;
    }
    if k == TY_ARRAY {
        if t.akind == AK_VAR {
            let ls = cg_len_store(tid);
            if ls == IS_VARINT {
                cg_nest_s("    { int64_t n = K_ULEB_READ(");
                cg_nest_str(q);
                cg_nest_s("); ");
                cg_nest_str(q);
                cg_nest_s(" += K_ULEB_SIZE(");
                cg_nest_str(q);
                cg_nest_s(");\n");
            } else {
                cg_nest_s("    { int64_t n = (int64_t)*(");
                cg_nest_s(cg_int_ct(ls, true));
                cg_nest_s(" *)");
                cg_nest_str(q);
                cg_nest_s("; ");
                cg_nest_str(q);
                cg_nest_s(" += ");
                cg_nest_i64(cg_int_size(ls));
                cg_nest_s(";\n");
            }
            cg_emit_size_elems_nest(t.sub, q);
            cg_nest_s("    }\n");
            return;
        }
        if t.akind == AK_LIMITED {
            cg_nest_s("    ");
            cg_nest_str(q);
            cg_nest_s(" += 8 + (int64_t)*(k_u32 *)");
            cg_nest_str(q);
            cg_nest_s(" * ");
            cg_nest_i64(cg_fixed_size(t.sub));
            cg_nest_s(";\n");
            return;
        }
        return;
    }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if f.is_pad {
                if f.pad_size > 0 {
                    cg_nest_s("    ");
                    cg_nest_str(q);
                    cg_nest_s(" += ");
                    cg_nest_i64(f.pad_size);
                    cg_nest_s(";\n");
                }
            } else {
                cg_emit_size_walk_nest(g_tc_type_ids[(inst.ftypes_off + i) as i64], q);
            }
            i += 1;
        }
        return;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let f = g_ast_fields[(run.fields_off + i) as i64];
            if f.is_pad {
                if f.pad_size > 0 {
                    cg_nest_s("    ");
                    cg_nest_str(q);
                    cg_nest_s(" += ");
                    cg_nest_i64(f.pad_size);
                    cg_nest_s(";\n");
                }
            } else {
                cg_emit_size_walk_nest(g_tc_type_ids[(run.ftypes_off + i) as i64], q);
            }
            i += 1;
        }
        return;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let en = g_ast_enums[en_id as i64];
        let ts = cg_tag_size(en_id);
        cg_nest_s("    switch (*(");
        cg_nest_s(cg_int_ct(cg_tag_store(en_id), true));
        cg_nest_s(" *)");
        cg_nest_str(q);
        cg_nest_s(") {\n");
        var vi: u32 = 0;
        while vi < en.vars_len {
            cg_nest_s("    case ");
            cg_nest_i64(vi);
            cg_nest_s(": { ");
            cg_nest_str(q);
            cg_nest_s(" += ");
            cg_nest_i64(ts);
            cg_nest_s(";\n");
            cg_emit_size_walk_nest(cg_variant_type(tid, vi), q);
            cg_nest_s("    } break;\n");
            vi += 1;
        }
        cg_nest_s("    }\n");
    }
}

recursive fn cg_size_fn(tid: u32) -> CgStr {
    let m = cg_mangle(tid);
    let name = cg_cat_ss("k_size_", m);
    if cg_sset_has_str(g_cg_sizefns_tbl[..], m) { return name; }
    let _ = cg_sset_insert(g_cg_sizefns_tbl, g_cg_sizefns_cnt, m);
    cg_out_s(g_cg_protos, "static int64_t ");
    cg_out_str(g_cg_protos, name);
    cg_out_s(g_cg_protos, "(const uint8_t *p);\n");
    let bmark = cg_nest_mark();
    cg_nest_s("static int64_t ");
    cg_nest_str(name);
    cg_nest_s("(const uint8_t *p) {\n    const uint8_t *q = p;\n");
    cg_emit_size_walk_nest(tid, cg_str_add("q"));
    cg_nest_s("    return q - p;\n}\n\n");
    cg_nest_flush(g_cg_code, bmark);
    return name;
}

fn cg_size_x(tid: u32, ptr: CgStr) -> CgStr {
    if cg_is_fix(tid) { return cg_str_i64(cg_fixed_size(tid)); }
    let sfn = cg_size_fn(tid);
    let off = cg_str_begin();
    cg_str_push_str(sfn);
    cg_str_push_c('(');
    cg_str_push_str(ptr);
    cg_str_push_c(')');
    return cg_str_end(off);
}

recursive fn cg_min_bytes(tid: u32, zero: bool) -> i64 {
    if cg_is_fix(tid) { return cg_fixed_size(tid); }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT || k == TY_REF { return 1; }
    if k == TY_ARRAY {
        if t.akind == AK_VAR { return cg_prefix_bytes(cg_len_store(tid)); }
        if t.akind == AK_LIMITED { return 8; }
        return 0;
    }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var n: i64 = 0;
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if f.is_pad {
                if f.pad_size > 0 { n += f.pad_size; }
            } else {
                n += cg_min_bytes(g_tc_type_ids[(inst.ftypes_off + i) as i64], zero);
            }
            i += 1;
        }
        return n;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var n: i64 = 0;
        var i: u32 = 0;
        while i < run.fields_len {
            let f = g_ast_fields[(run.fields_off + i) as i64];
            if f.is_pad {
                if f.pad_size > 0 { n += f.pad_size; }
            } else {
                n += cg_min_bytes(g_tc_type_ids[(run.ftypes_off + i) as i64], zero);
            }
            i += 1;
        }
        return n;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let ts = cg_tag_size(en_id);
        if zero { return ts + cg_min_bytes(cg_variant_type(tid, 0), true); }
        let nv = g_ast_enums[en_id as i64].vars_len;
        var m = CG_INT64_MAX;
        var vi: u32 = 0;
        while vi < nv {
            let vm = cg_min_bytes(cg_variant_type(tid, vi), false);
            if vm < m { m = vm; }
            vi += 1;
        }
        return ts + m;
    }
    return 0;
}

// ============================================================================
// Relative-Reference Queries & Untrusted Image Verifiers (`k_verify_<mangle>`)
// ============================================================================

recursive fn cg_has_rel_ref(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_REF { return t.storage >= 0; }
    if k == TY_ARRAY {
        return (t.akind == AK_FIXED || t.akind == AK_LIMITED) && cg_has_rel_ref(t.sub);
    }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && cg_has_rel_ref(ft) { return true; }
            i += 1;
        }
        return false;
    }
    if k == TY_ENUM {
        if (t.flags & TYF_VARMODE) != 0 { return false; }
        let einst = g_tc_einsts[cg_ei_of(tid) as i64];
        var vi: u32 = 0;
        while vi < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + vi) as i64];
            var i: u32 = 0;
            while i < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
                if ft != NO_ID && cg_has_rel_ref(ft) { return true; }
                i += 1;
            }
            vi += 1;
        }
        return false;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
            if ft != NO_ID && cg_has_rel_ref(ft) { return true; }
            i += 1;
        }
        return false;
    }
    return false;
}

recursive fn cg_has_rel_ref_of(tid: u32, inpool: bool) -> bool {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_REF {
        return t.storage >= 0 && (inpool || cg_ref_pool(tid) == NO_ID);
    }
    if k == TY_ARRAY { return cg_has_rel_ref_of(t.sub, inpool); }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && cg_has_rel_ref_of(ft, inpool) { return true; }
            i += 1;
        }
        return false;
    }
    if k == TY_ENUM {
        let einst = g_tc_einsts[cg_ei_of(tid) as i64];
        var vi: u32 = 0;
        while vi < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + vi) as i64];
            var i: u32 = 0;
            while i < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
                if ft != NO_ID && cg_has_rel_ref_of(ft, inpool) { return true; }
                i += 1;
            }
            vi += 1;
        }
        return false;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
            if ft != NO_ID && cg_has_rel_ref_of(ft, inpool) { return true; }
            i += 1;
        }
        return false;
    }
    return false;
}

fn cg_has_rel_ref_any(tid: u32) -> bool { return cg_has_rel_ref_of(tid, true); }
fn cg_has_self_rel_ref(tid: u32) -> bool { return cg_has_rel_ref_of(tid, false); }

fn cg_needs_result_location(tid: u32) -> bool {
    return cg_is_fix(tid) && g_ast_types[tid as i64].kind != TY_REF && cg_has_rel_ref(tid);
}

recursive fn cg_is_flat_fixed(tid: u32) -> bool {
    if !cg_is_fix(tid) { return false; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_REF || k == TY_SLICE || k == TY_CALLABLE || k == TY_TASK { return false; }
    if k == TY_STRUCT { return g_tc_sinsts[cg_si(tid) as i64].flat; }
    if k == TY_ENUM { return g_tc_einsts[cg_ei_of(tid) as i64].flat; }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
            if ft != NO_ID && !cg_is_flat_fixed(ft) { return false; }
            i += 1;
        }
        return true;
    }
    if k == TY_ARRAY { return cg_is_flat_fixed(t.sub); }
    return true;
}

recursive fn cg_needs_verify_walk(tid: u32) -> bool {
    if !cg_is_fix(tid) { return true; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_BOOL { return true; }
    if k == TY_INT { return (t.flags & TYF_HAS_IX) != 0; }
    if k == TY_REF { return t.storage >= 0; }
    if k == TY_ENUM { return true; }
    if k == TY_ARRAY { return t.akind == AK_LIMITED || cg_needs_verify_walk(t.sub); }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        var i: u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID && cg_needs_verify_walk(ft) { return true; }
            i += 1;
        }
        return false;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + i) as i64];
            if ft != NO_ID && cg_needs_verify_walk(ft) { return true; }
            i += 1;
        }
        return false;
    }
    return false;
}

fn cg_vneed_nest(q: CgStr, bytes: CgStr) {
    cg_nest_s("    if (n - ");
    cg_nest_str(q);
    cg_nest_s(" < ");
    cg_nest_str(bytes);
    cg_nest_s(") return -1;\n");
}

fn cg_emit_verify_link_nest(rt: u32, elem: u32, q: CgStr, off_expr: CgStr) {
    let v = cg_vtmp();
    let rty = g_ast_types[rt as i64];
    let pt = rty.sub;
    let is_var = g_ast_types[pt as i64].kind == TY_VARIANT && g_ast_types[elem as i64].kind == TY_ENUM;
    var skip: i64 = 0;
    var vi:   i64 = 0;
    var ts:   i8  = IS_U8;
    if is_var {
        let ei = cg_ei_var(pt);
        vi = g_ast_types[pt as i64].variant_idx;
        ts = cg_tag_store(g_tc_einsts[ei as i64].en_id);
        skip = cg_int_size(ts);
    }
    if (rty.flags & TYF_OPTIONAL) != 0 {
        cg_nest_s("    if (");
        cg_nest_str(off_expr);
        cg_nest_s(" != 0) {\n");
    } else {
        cg_nest_s("    {\n");
    }
    cg_nest_s("        int64_t ");
    cg_nest_str(v);
    cg_nest_s(" = ");
    cg_nest_str(q);
    if skip != 0 {
        cg_nest_s(" - ");
        cg_nest_i64(skip);
    }
    cg_nest_s(";\n        if (");
    cg_nest_str(off_expr);
    cg_nest_s(" < -");
    cg_nest_str(v);
    cg_nest_s(" || ");
    cg_nest_str(off_expr);
    cg_nest_s(" >= n - ");
    cg_nest_str(v);
    cg_nest_s(") return -1;\n        ");
    cg_nest_str(v);
    cg_nest_s(" += ");
    cg_nest_str(off_expr);
    cg_nest_s(";\n");
    if cg_is_fix(elem) {
        let esz = cg_fixed_size(elem);
        cg_nest_s("        if (");
        cg_nest_str(v);
        cg_nest_s(" % ");
        cg_nest_i64(if esz > 1 { esz } else { 1 });
        cg_nest_s(") return -1;\n");
    } else {
        cg_nest_s("        if (!K_BM_GET(bm, ");
        cg_nest_str(v);
        cg_nest_s(")) return -1;\n");
    }
    if is_var {
        cg_nest_s("        if (n - ");
        cg_nest_str(v);
        cg_nest_s(" < ");
        cg_nest_i64(skip);
        cg_nest_s(" || *(const ");
        cg_nest_s(cg_int_ct(ts, true));
        cg_nest_s(" *)(p + ");
        cg_nest_str(v);
        cg_nest_s(") != ");
        cg_nest_i64(vi);
        cg_nest_s(") return -1;\n");
    }
    cg_nest_s("    }\n");
}

recursive fn cg_emit_verify_fields_nest(foff: u32, flen: u32, ftypes_off: u32,
                                        has_lo: bool, lo: CgLayout, total: i64,
                                        elem: u32, q: CgStr, links: bool) {
    var start = CgStr {};
    if has_lo {
        start = cg_vtmp();
        cg_nest_s("    int64_t ");
        cg_nest_str(start);
        cg_nest_s(" = ");
        cg_nest_str(q);
        cg_nest_s(";\n");
        cg_vneed_nest(q, cg_str_i64(total));
    }
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        if f.is_pad {
            if !has_lo && f.pad_size > 0 {
                cg_nest_s("    ");
                cg_nest_str(q);
                cg_nest_s(" += ");
                cg_nest_i64(f.pad_size);
                cg_nest_s(";\n");
            }
            i += 1;
            continue;
        }
        let ft = g_tc_type_ids[(ftypes_off + i) as i64];
        if has_lo && !cg_needs_verify_walk(ft) { i += 1; continue; }
        if has_lo {
            cg_nest_s("    ");
            cg_nest_str(q);
            cg_nest_s(" = ");
            cg_nest_str(start);
            cg_nest_s(" + ");
            cg_nest_i64(g_cg_lo_offs[(lo.offs_off + i) as i64]);
            cg_nest_s(";\n");
        }
        cg_emit_verify_walk_nest(ft, elem, q, links);
        i += 1;
    }
    if has_lo {
        cg_nest_s("    ");
        cg_nest_str(q);
        cg_nest_s(" = ");
        cg_nest_str(start);
        cg_nest_s(" + ");
        cg_nest_i64(total);
        cg_nest_s(";\n");
    }
}

recursive fn cg_emit_verify_walk_nest(tid: u32, elem: u32, q: CgStr, links: bool) {
    if !cg_needs_verify_walk(tid) {
        let sz = cg_fixed_size(tid);
        if sz > 0 {
            cg_vneed_nest(q, cg_str_i64(sz));
            cg_nest_s("    ");
            cg_nest_str(q);
            cg_nest_s(" += ");
            cg_nest_i64(sz);
            cg_nest_s(";\n");
        }
        return;
    }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_BOOL {
        cg_vneed_nest(q, cg_str_add("1"));
        cg_nest_s("    if (p[");
        cg_nest_str(q);
        cg_nest_s("] > 1) return -1;\n    ");
        cg_nest_str(q);
        cg_nest_s("++;\n");
        return;
    }
    if k == TY_INT {
        if (t.flags & TYF_HAS_IX) != 0 {
            let sz = cg_int_size(t.storage);
            let v = cg_vtmp();
            let glv = cg_global_len_lv(cg_ref_pool(tid));
            cg_vneed_nest(q, cg_str_i64(sz));
            cg_nest_s("    { ");
            cg_nest_s(cg_int_ct(t.storage, true));
            cg_nest_c(' ');
            cg_nest_str(v);
            cg_nest_s("; K_MEMCPY(&");
            cg_nest_str(v);
            cg_nest_s(", p + ");
            cg_nest_str(q);
            cg_nest_s(", ");
            cg_nest_i64(sz);
            cg_nest_s("); if ((uint64_t)");
            cg_nest_str(v);
            cg_nest_s(if (t.flags & TYF_IX_UPTO) != 0 { " > " } else { " >= " });
            cg_nest_s("(uint64_t)");
            cg_nest_str(glv);
            cg_nest_s(") return -1; ");
            cg_nest_str(q);
            cg_nest_s(" += ");
            cg_nest_i64(sz);
            cg_nest_s("; }\n");
            return;
        }
        let v = cg_vtmp();
        cg_nest_s("    { uint64_t ");
        cg_nest_str(v);
        cg_nest_s("u; int64_t ");
        cg_nest_str(v);
        cg_nest_s(" = k_uleb_check(p + ");
        cg_nest_str(q);
        cg_nest_s(", e, &");
        cg_nest_str(v);
        cg_nest_s("u); if (!");
        cg_nest_str(v);
        cg_nest_s(") return -1; ");
        cg_nest_str(q);
        cg_nest_s(" += ");
        cg_nest_str(v);
        cg_nest_s("; }\n");
        return;
    }
    if k == TY_REF {
        let w = t.storage;
        let v = cg_vtmp();
        cg_nest_s("    {\n");
        if w == IS_VARINT {
            if links {
                cg_nest_s("        int64_t ");
                cg_nest_str(v);
                cg_nest_s("o;\n        int64_t ");
                cg_nest_str(v);
                cg_nest_s("k = k_zig_check(p + ");
                cg_nest_str(q);
                cg_nest_s(", e, &");
                cg_nest_str(v);
                cg_nest_s("o);\n");
            } else {
                cg_nest_s("        uint64_t ");
                cg_nest_str(v);
                cg_nest_s("u;\n        int64_t ");
                cg_nest_str(v);
                cg_nest_s("k = k_uleb_check(p + ");
                cg_nest_str(q);
                cg_nest_s(", e, &");
                cg_nest_str(v);
                cg_nest_s("u);\n        (void)");
                cg_nest_str(v);
                cg_nest_s("u;\n");
            }
            cg_nest_s("        if (!");
            cg_nest_str(v);
            cg_nest_s("k) return -1;\n");
        } else {
            cg_nest_s("        if (n - ");
            cg_nest_str(q);
            cg_nest_s(" < ");
            cg_nest_i64(cg_int_size(w));
            cg_nest_s(") return -1;\n");
            if links {
                cg_nest_s("        int64_t ");
                cg_nest_str(v);
                cg_nest_s("o = (int64_t)*(const ");
                cg_nest_s(cg_rel_ct_ty(tid));
                cg_nest_s(" *)(p + ");
                cg_nest_str(q);
                cg_nest_s(");\n");
            }
        }
        if links { cg_emit_verify_link_nest(tid, elem, q, cg_cat_sc(v, "o")); }
        cg_nest_s("        ");
        cg_nest_str(q);
        cg_nest_s(" += ");
        if w == IS_VARINT { cg_nest_str(v); cg_nest_c('k'); }
        else { cg_nest_i64(cg_int_size(w)); }
        cg_nest_s(";\n    }\n");
        return;
    }
    if k == TY_ARRAY {
        if t.akind == AK_FIXED {
            let iv = cg_vtmp();
            cg_nest_s("    for (int64_t ");
            cg_nest_str(iv);
            cg_nest_s(" = 0; ");
            cg_nest_str(iv);
            cg_nest_s(" < ");
            cg_nest_i64(cg_arr_size(tid));
            cg_nest_s("; ");
            cg_nest_str(iv);
            cg_nest_s("++) {\n");
            cg_emit_verify_walk_nest(t.sub, elem, q, links);
            cg_nest_s("    }\n");
            return;
        }
        if t.akind == AK_VAR {
            let ls = cg_len_store(tid);
            let v = cg_vtmp();
            cg_nest_s("    {\n        int64_t ");
            cg_nest_str(v);
            cg_nest_s("n;\n");
            if ls == IS_VARINT {
                cg_nest_s("        uint64_t ");
                cg_nest_str(v);
                cg_nest_s("u;\n        int64_t ");
                cg_nest_str(v);
                cg_nest_s("k = k_uleb_check(p + ");
                cg_nest_str(q);
                cg_nest_s(", e, &");
                cg_nest_str(v);
                cg_nest_s("u);\n        if (!");
                cg_nest_str(v);
                cg_nest_s("k || ");
                cg_nest_str(v);
                cg_nest_s("u > (uint64_t)INT64_MAX) return -1;\n        ");
                cg_nest_str(v);
                cg_nest_s("n = (int64_t)");
                cg_nest_str(v);
                cg_nest_s("u; ");
                cg_nest_str(q);
                cg_nest_s(" += ");
                cg_nest_str(v);
                cg_nest_s("k;\n");
            } else {
                let lsz = cg_int_size(ls);
                cg_nest_s("        if (n - ");
                cg_nest_str(q);
                cg_nest_s(" < ");
                cg_nest_i64(lsz);
                cg_nest_s(") return -1;\n        ");
                cg_nest_str(v);
                cg_nest_s("n = (int64_t)*(const ");
                cg_nest_s(cg_int_ct(ls, true));
                cg_nest_s(" *)(p + ");
                cg_nest_str(q);
                cg_nest_s("); ");
                cg_nest_str(q);
                cg_nest_s(" += ");
                cg_nest_i64(lsz);
                cg_nest_s(";\n");
            }
            let mb = cg_min_bytes(t.sub, false);
            cg_nest_s("        if (");
            cg_nest_str(v);
            cg_nest_s("n < 0 || ");
            cg_nest_str(v);
            cg_nest_s("n > (n - ");
            cg_nest_str(q);
            cg_nest_s(") / ");
            cg_nest_i64(if mb > 1 { mb } else { 1 });
            cg_nest_s(") return -1;\n");
            if !cg_needs_verify_walk(t.sub) {
                cg_nest_s("        ");
                cg_nest_str(q);
                cg_nest_s(" += ");
                cg_nest_str(v);
                cg_nest_s("n * ");
                cg_nest_i64(cg_fixed_size(t.sub));
                cg_nest_s(";\n");
            } else {
                let iv = cg_vtmp();
                cg_nest_s("        for (int64_t ");
                cg_nest_str(iv);
                cg_nest_s(" = 0; ");
                cg_nest_str(iv);
                cg_nest_s(" < ");
                cg_nest_str(v);
                cg_nest_s("n; ");
                cg_nest_str(iv);
                cg_nest_s("++) {\n");
                cg_emit_verify_walk_nest(t.sub, elem, q, links);
                cg_nest_s("        }\n");
            }
            cg_nest_s("    }\n");
            return;
        }
        if t.akind == AK_LIMITED {
            let v = cg_vtmp();
            let raw_esz = cg_fixed_size(t.sub);
            let esz = if raw_esz > 1 { raw_esz } else { 1 };
            let stat = cg_is_fix(tid);
            cg_nest_s("    {\n        int64_t ");
            cg_nest_str(v);
            cg_nest_s("s = ");
            cg_nest_str(q);
            cg_nest_s(", ");
            cg_nest_str(v);
            cg_nest_s("n;\n");
            if stat {
                let ls = cg_len_store(tid);
                cg_nest_s("        if (n - ");
                cg_nest_str(q);
                cg_nest_s(" < ");
                cg_nest_i64(cg_fixed_size(tid));
                cg_nest_s(") return -1;\n        ");
                cg_nest_str(v);
                cg_nest_s("n = (int64_t)*(const ");
                cg_nest_s(cg_int_ct(ls, true));
                cg_nest_s(" *)(p + ");
                cg_nest_str(q);
                cg_nest_s(");\n        if (");
                cg_nest_str(v);
                cg_nest_s("n < 0 || ");
                cg_nest_str(v);
                cg_nest_s("n > ");
                cg_nest_i64(cg_arr_size(tid));
                cg_nest_s(") return -1;\n        ");
                cg_nest_str(q);
                cg_nest_s(" += ");
                cg_nest_i64(cg_int_size(ls));
                cg_nest_s(";\n");
            } else {
                cg_nest_s("        int64_t ");
                cg_nest_str(v);
                cg_nest_s("c;\n        if (n - ");
                cg_nest_str(q);
                cg_nest_s(" < 8) return -1;\n        ");
                cg_nest_str(v);
                cg_nest_s("c = (int64_t)*(const k_u32 *)(p + ");
                cg_nest_str(q);
                cg_nest_s(");\n        ");
                cg_nest_str(v);
                cg_nest_s("n = (int64_t)*(const k_u32 *)(p + ");
                cg_nest_str(q);
                cg_nest_s(" + 4);\n        if (");
                cg_nest_str(v);
                cg_nest_s("n > ");
                cg_nest_str(v);
                cg_nest_s("c || ");
                cg_nest_str(v);
                cg_nest_s("c > (n - ");
                cg_nest_str(q);
                cg_nest_s(" - 8) / ");
                cg_nest_i64(esz);
                cg_nest_s(") return -1;\n        ");
                cg_nest_str(q);
                cg_nest_s(" += 8;\n");
            }
            if cg_needs_verify_walk(t.sub) {
                let iv = cg_vtmp();
                cg_nest_s("        for (int64_t ");
                cg_nest_str(iv);
                cg_nest_s(" = 0; ");
                cg_nest_str(iv);
                cg_nest_s(" < ");
                cg_nest_str(v);
                cg_nest_s("n; ");
                cg_nest_str(iv);
                cg_nest_s("++) {\n");
                cg_emit_verify_walk_nest(t.sub, elem, q, links);
                cg_nest_s("        }\n");
            }
            if stat {
                cg_nest_s("        ");
                cg_nest_str(q);
                cg_nest_s(" = ");
                cg_nest_str(v);
                cg_nest_s("s + ");
                cg_nest_i64(cg_fixed_size(tid));
                cg_nest_s(";\n");
            } else {
                cg_nest_s("        ");
                cg_nest_str(q);
                cg_nest_s(" = ");
                cg_nest_str(v);
                cg_nest_s("s + 8 + ");
                cg_nest_str(v);
                cg_nest_s("c * ");
                cg_nest_i64(raw_esz);
                cg_nest_s(";\n");
            }
            cg_nest_s("    }\n");
            return;
        }
        return;
    }
    if k == TY_STRUCT {
        let si = cg_si(tid);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let fix = cg_is_fix(tid);
        let lo = if fix { cg_struct_layout(si) } else { CgLayout {} };
        cg_emit_verify_fields_nest(st.fields_off, st.fields_len, inst.ftypes_off,
                                   fix, lo, if fix { cg_fixed_size(tid) } else { 0 },
                                   elem, q, links);
        return;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let vi = t.variant_idx;
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
        let fix = cg_is_fix(tid);
        let lo = if fix { cg_variant_layout(ei, vi) } else { CgLayout {} };
        cg_emit_verify_fields_nest(run.fields_off, run.fields_len, run.ftypes_off,
                                   fix, lo, if fix { cg_fixed_size(tid) } else { 0 },
                                   elem, q, links);
        return;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let ts = cg_tag_store(en_id);
        let nv = g_ast_enums[en_id as i64].vars_len;
        let fix = (t.flags & TYF_VARMODE) == 0;
        let v = cg_vtmp();
        cg_nest_s("    {\n");
        if fix {
            cg_nest_s("        int64_t ");
            cg_nest_str(v);
            cg_nest_s("s = ");
            cg_nest_str(q);
            cg_nest_s(";\n");
        }
        cg_nest_s("        int64_t ");
        cg_nest_str(v);
        cg_nest_s("t;\n        if (n - ");
        cg_nest_str(q);
        cg_nest_s(" < ");
        cg_nest_i64(if fix { cg_fixed_size(tid) } else { cg_int_size(ts) });
        cg_nest_s(") return -1;\n        ");
        cg_nest_str(v);
        cg_nest_s("t = (int64_t)*(const ");
        cg_nest_s(cg_int_ct(ts, true));
        cg_nest_s(" *)(p + ");
        cg_nest_str(q);
        cg_nest_s(");\n        if ((uint64_t)");
        cg_nest_str(v);
        cg_nest_s("t >= ");
        cg_nest_i64(nv);
        cg_nest_s("u) return -1;\n        ");
        cg_nest_str(q);
        cg_nest_s(" += ");
        cg_nest_i64(cg_int_size(ts));
        cg_nest_s(";\n        switch (");
        cg_nest_str(v);
        cg_nest_s("t) {\n");
        var vi: u32 = 0;
        while vi < nv {
            let vt = cg_variant_type(tid, vi);
            cg_nest_s("        case ");
            cg_nest_i64(vi);
            cg_nest_s(": {\n");
            if !fix || cg_needs_verify_walk(vt) { cg_emit_verify_walk_nest(vt, elem, q, links); }
            cg_nest_s("        } break;\n");
            vi += 1;
        }
        cg_nest_s("        default: return -1;\n        }\n");
        if fix {
            cg_nest_s("        ");
            cg_nest_str(q);
            cg_nest_s(" = ");
            cg_nest_str(v);
            cg_nest_s("s + ");
            cg_nest_i64(cg_fixed_size(tid));
            cg_nest_s(";\n");
        }
        cg_nest_s("    }\n");
    }
}

fn cg_verify_fn(elem: u32) -> CgStr {
    let m = cg_mangle(elem);
    let name = cg_cat_ss("k_verify_", m);
    if cg_sset_has_str(g_cg_verifyfns_tbl[..], m) { return name; }
    let _ = cg_sset_insert(g_cg_verifyfns_tbl, g_cg_verifyfns_cnt, m);
    cg_out_s(g_cg_protos, "static int64_t ");
    cg_out_str(g_cg_protos, name);
    cg_out_s(g_cg_protos, "(const uint8_t *p, int64_t n, uint8_t *bm);\n");
    g_cg_vtmpn = 0;
    let bmark = cg_nest_mark();
    cg_nest_s("static int64_t ");
    cg_nest_str(name);
    cg_nest_s("(const uint8_t *p, int64_t n, uint8_t *bm) {\n");
    let min_bytes = cg_min_bytes(elem, false);
    if min_bytes <= 0 {
        cg_nest_s("    (void)p; (void)bm;\n    return n == 0 ? 0 : -1;\n}\n\n");
        cg_nest_flush(g_cg_code, bmark);
        return name;
    }
    // A layout with no value checks has a fixed width. A complete run of
    // elements is exactly a nonnegative multiple of that width.
    if !cg_needs_verify_walk(elem) {
        cg_nest_s("    (void)p; (void)bm;\n    return n >= 0 && n % ");
        cg_nest_i64(min_bytes);
        cg_nest_s(" == 0 ? n / ");
        cg_nest_i64(min_bytes);
        cg_nest_s(" : -1;\n}\n\n");
        cg_nest_flush(g_cg_code, bmark);
        return name;
    }
    let fixed = cg_is_fix(elem);
    let rel = cg_has_rel_ref_any(elem);
    let q = cg_str_add("q");
    cg_nest_s("    const uint8_t *e = p + n;\n");
    cg_nest_s("    int64_t q = 0, cnt = 0;\n");
    cg_nest_s("    (void)e; (void)bm;\n");
    cg_nest_s("    while (q < n) {\n");
    if !fixed && rel { cg_nest_s("        K_BM_SET(bm, q);\n"); }
    cg_emit_verify_walk_nest(elem, elem, q, fixed && rel);
    cg_nest_s("        cnt++;\n    }\n    if (q != n) return -1;\n");
    if !fixed && rel {
        cg_nest_s("    q = 0;\n    while (q < n) {\n");
        cg_emit_verify_walk_nest(elem, elem, q, true);
        cg_nest_s("    }\n");
    }
    cg_nest_s("    return cnt;\n}\n\n");
    cg_nest_flush(g_cg_code, bmark);
    return name;
}

// ============================================================================
// Defaults (`default<T>()`)
// ============================================================================

recursive fn cg_has_field_defaults(tid: u32) -> bool {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if !f.is_pad && (f.default_val != NO_ID || cg_has_field_defaults(g_tc_type_ids[(inst.ftypes_off + i) as i64])) {
                return true;
            }
            i += 1;
        }
        return false;
    }
    if k == TY_ENUM {
        if (t.flags & TYF_VARMODE) != 0 { return false; }
        let einst = g_tc_einsts[cg_ei_of(tid) as i64];
        if einst.vft_len == 0 { return false; }
        let run = g_tc_vruns[einst.vft_off as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let f = g_ast_fields[(run.fields_off + i) as i64];
            if !f.is_pad && (f.default_val != NO_ID || cg_has_field_defaults(g_tc_type_ids[(run.ftypes_off + i) as i64])) {
                return true;
            }
            i += 1;
        }
        return false;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let f = g_ast_fields[(run.fields_off + i) as i64];
            if !f.is_pad && (f.default_val != NO_ID || cg_has_field_defaults(g_tc_type_ids[(run.ftypes_off + i) as i64])) {
                return true;
            }
            i += 1;
        }
        return false;
    }
    if k == TY_ARRAY {
        return t.akind == AK_FIXED && cg_arr_size(tid) > 0 && cg_has_field_defaults(t.sub);
    }
    return false;
}

fn cg_emit_default_into(lv: CgStr, tid: u32) {
    let _ = tid;
    cg_b_ind();
    cg_b_s("K_MEMZERO(&");
    cg_b_str(lv);
    cg_b_s(", sizeof(");
    cg_b_str(lv);
    cg_b_s("));\n");
}

recursive fn cg_zero_default_flat(ft: u32) -> bool {
    if !cg_is_fix(ft) { return false; }
    let t = g_ast_types[ft as i64];
    let k = t.kind;
    if k == TY_INT || k == TY_FLT || k == TY_BOOL { return true; }
    if k == TY_STRUCT { return g_tc_sinsts[cg_si(ft) as i64].flat; }
    if k == TY_ARRAY { return t.akind == AK_FIXED && cg_zero_default_flat(t.sub); }
    return false;
}

recursive fn cg_zero_default_value(nid: u32, tid: u32) -> bool {
    if nid == NO_ID || !cg_zero_default_flat(tid) || cg_has_field_defaults(tid) { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_CALL {
        if g_tc_nbi[nid as i64] != B_DEFAULT { return false; }
        let ci_ok = (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0;
        if !ci_ok { return cg_teq(g_tc_nty[nid as i64], tid); }
        let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
        return ci.rettypes_len == 1 && cg_teq(g_tc_type_ids[ci.rettypes_off as i64], tid);
    }
    if n.kind != NK_STRUCTLIT { return false; }
    let sl = g_ast_slits[n.b as i64];
    if sl.spread != NO_ID || g_ast_types[tid as i64].kind != TY_STRUCT || !cg_teq(g_tc_nty[nid as i64], tid) {
        return false;
    }
    let inst = g_tc_sinsts[cg_si(tid) as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var i: u32 = 0;
    while i < st.fields_len {
        let f = g_ast_fields[(st.fields_off + i) as i64];
        if !f.is_pad {
            let ini_val = cg_structlit_init_for(nid, st.fields_off, st.fields_len, i);
            if !cg_zero_default_value(ini_val, g_tc_type_ids[(inst.ftypes_off + i) as i64]) {
                return false;
            }
        }
        i += 1;
    }
    return true;
}

// ============================================================================
// Relative Reference Parts & Structural Equality (`k_eq_<mangle>`)
// ============================================================================

fn cg_rel_parts(lv: CgLoc) -> CgStr, CgStr {
    let t = g_ast_types[lv.t as i64];
    if t.storage == IS_VARINT {
        let has_pool = cg_ref_pool(lv.t) != NO_ID;
        let off_x = cg_cat_s_str_s(if has_pool { "k_uleb_read(" } else { "k_zig_read(" }, lv.s, ")");
        return lv.s, off_x;
    }
    if lv.val {
        let fa = cg_cat_s_str_s("((uint8_t *)&", lv.s, ")");
        let off = cg_str_begin();
        cg_str_push_s("(int64_t)(");
        cg_str_push_s(cg_rel_ct_ty(lv.t));
        cg_str_push_c(')');
        cg_str_push_str(lv.s);
        return fa, cg_str_end(off);
    }
    let off = cg_str_begin();
    cg_str_push_s("(int64_t)*(");
    cg_str_push_s(cg_rel_ct_ty(lv.t));
    cg_str_push_s(" *)(");
    cg_str_push_str(lv.s);
    cg_str_push_c(')');
    return lv.s, cg_str_end(off);
}

recursive fn cg_bitwise_eq(tid: u32) -> bool {
    if !cg_is_fix(tid) { return false; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            if g_ast_fields[(st.fields_off + i) as i64].is_pad ||
               !cg_bitwise_eq(g_tc_type_ids[(inst.ftypes_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            if g_ast_fields[(run.fields_off + i) as i64].is_pad ||
               !cg_bitwise_eq(g_tc_type_ids[(run.ftypes_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_ENUM { return false; }
    if k == TY_ARRAY {
        if t.akind == AK_LIMITED { return false; }
        return cg_bitwise_eq(t.sub);
    }
    if k == TY_FLT { return false; }
    if k == TY_REF { return !cg_is_self_rel_ref(tid); }
    return true;
}

fn cg_scalar_eq(tid: u32) -> bool {
    let k = g_ast_types[tid as i64].kind;
    return k == TY_INT || k == TY_FLT || k == TY_BOOL ||
           (k == TY_REF && cg_is_fix(tid) && !cg_is_self_rel_ref(tid) && !cg_is_fat_ref(tid));
}

recursive fn cg_eq_scalars(tid: u32, cap: i64) -> i64 {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var n: i64 = 0;
        var i: u32 = 0;
        while i < st.fields_len && n < cap {
            if !g_ast_fields[(st.fields_off + i) as i64].is_pad {
                n += cg_eq_scalars(g_tc_type_ids[(inst.ftypes_off + i) as i64], cap - n);
            }
            i += 1;
        }
        return if n < cap { n } else { cap };
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var n: i64 = 0;
        var i: u32 = 0;
        while i < run.fields_len && n < cap {
            if !g_ast_fields[(run.fields_off + i) as i64].is_pad {
                n += cg_eq_scalars(g_tc_type_ids[(run.ftypes_off + i) as i64], cap - n);
            }
            i += 1;
        }
        return if n < cap { n } else { cap };
    }
    if k == TY_ARRAY {
        let per = cg_eq_scalars(t.sub, cap);
        let sz = cg_arr_size(tid);
        if per > 0 && sz > cap / per { return cap; }
        return per * sz;
    }
    if cg_scalar_eq(tid) || k == TY_REF || (k == TY_SLICE && !cg_is_bytes_t(t.sub)) { return 1; }
    return cap;
}

recursive fn cg_eq_origins_nest(tid: u32) {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_REF {
        if t.storage >= 0 {
            cg_nest_s(if cg_ref_pool(tid) != NO_ID { "_pool" } else { "_self" });
        }
    } else if k == TY_ARRAY {
        cg_eq_origins_nest(t.sub);
    } else if k == TY_STRUCT || k == TY_ENUM {
        var i: u32 = 0;
        while i < t.args_len {
            cg_eq_origins_nest(g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
    } else if k == TY_VARIANT {
        cg_eq_origins_nest(t.sub);
    }
}

recursive fn cg_eq_bytes_bitwise(tid: u32) -> bool {
    if cg_is_fix(tid) { return cg_bitwise_eq(tid); }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_INT { return true; }
    if k == TY_REF { return !cg_is_self_rel_ref(tid); }
    if k == TY_ARRAY { return t.akind != AK_LIMITED && cg_eq_bytes_bitwise(t.sub); }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            if g_ast_fields[(st.fields_off + i) as i64].is_pad ||
               !cg_eq_bytes_bitwise(g_tc_type_ids[(inst.ftypes_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            if g_ast_fields[(run.fields_off + i) as i64].is_pad ||
               !cg_eq_bytes_bitwise(g_tc_type_ids[(run.ftypes_off + i) as i64]) {
                return false;
            }
            i += 1;
        }
        return true;
    }
    if k == TY_ENUM {
        let einst = g_tc_einsts[cg_ei_of(tid) as i64];
        var vi: u32 = 0;
        while vi < einst.vft_len {
            let run = g_tc_vruns[(einst.vft_off + vi) as i64];
            var i: u32 = 0;
            while i < run.fields_len {
                if g_ast_fields[(run.fields_off + i) as i64].is_pad ||
                   !cg_eq_bytes_bitwise(g_tc_type_ids[(run.ftypes_off + i) as i64]) {
                    return false;
                }
                i += 1;
            }
            vi += 1;
        }
        return true;
    }
    return false;
}

recursive fn cg_eq_x(tid: u32, a: CgStr, b: CgStr) -> CgStr {
    if cg_scalar_eq(tid) {
        let off = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(a);
        cg_str_push_s(" == ");
        cg_str_push_str(b);
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_REF && cg_is_fat_ref(tid) {
        let off = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(a);
        cg_str_push_s(".hdr == ");
        cg_str_push_str(b);
        cg_str_push_s(".hdr)");
        return cg_str_end(off);
    }
    if t.kind == TY_SLICE && !cg_is_bytes_t(t.sub) {
        let off = cg_str_begin();
        cg_str_push_c('(');
        cg_str_push_str(a);
        cg_str_push_s(".data == ");
        cg_str_push_str(b);
        cg_str_push_s(".data && ");
        cg_str_push_str(a);
        cg_str_push_s(".len == ");
        cg_str_push_str(b);
        cg_str_push_s(".len)");
        return cg_str_end(off);
    }
    if cg_is_fix(tid) {
        if cg_bitwise_eq(tid) && cg_eq_scalars(tid, 5) > 4 {
            let fsz = cg_fixed_size(tid);
            let off = cg_str_begin();
            cg_str_push_s("(memcmp(&");
            cg_str_push_str(a);
            cg_str_push_s(", &");
            cg_str_push_str(b);
            cg_str_push_s(", ");
            cg_str_push_i64(fsz);
            cg_str_push_s(") == 0)");
            return cg_str_end(off);
        }
        let fnm = cg_eq_fn(tid);
        let off = cg_str_begin();
        cg_str_push_str(fnm);
        cg_str_push_s("(&");
        cg_str_push_str(a);
        cg_str_push_s(", &");
        cg_str_push_str(b);
        cg_str_push_c(')');
        return cg_str_end(off);
    }
    let fnm = cg_eq_fn(tid);
    let off = cg_str_begin();
    cg_str_push_str(fnm);
    cg_str_push_c('(');
    cg_str_push_str(a);
    cg_str_push_s(", ");
    cg_str_push_str(b);
    cg_str_push_c(')');
    return cg_str_end(off);
}

fn cg_emit_eq_word_nest(w: i64) {
    cg_nest_s("    d |= (k_ld64(pa");
    if w < 0 { cg_nest_s(" - "); cg_nest_i64(-w); }
    else if w > 0 { cg_nest_s(" + "); cg_nest_i64(w); }
    cg_nest_s(") ^ k_ld64(pb");
    if w < 0 { cg_nest_s(" - "); cg_nest_i64(-w); }
    else if w > 0 { cg_nest_s(" + "); cg_nest_i64(w); }
    cg_nest_s(")) & k_bytemask(n");
    if w < 0 { cg_nest_s(" + "); cg_nest_i64(-w); }
    else if w > 0 { cg_nest_s(" - "); cg_nest_i64(w); }
    cg_nest_s(");\n");
}

recursive fn cg_emit_eq_fixed_nest(tid: u32) {
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_CALLABLE {
        let is_in, cap = cg_callable_cap(tid);
        cg_nest_s("    return a->invoke_g == b->invoke_g");
        if is_in {
            if cap != 0 {
                cg_nest_s(" && k_memeq(a->storage_g, b->storage_g, sizeof(a->storage_g))");
            }
        } else {
            cg_nest_s(" && a->environment_g == b->environment_g");
        }
        cg_nest_s(";\n");
        return;
    }
    if k == TY_TASK {
        cg_nest_s("    return a->token_g == b->token_g;\n");
        return;
    }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        let stor = cg_callable_storage(tid);
        if stor != NO_ID {
            cg_nest_s("    return a->invoke_g == b->invoke_g");
            if cg_arr_size(stor) != 0 {
                cg_nest_s(" && k_memeq(a->storage_g, b->storage_g, sizeof(a->storage_g))");
            }
            cg_nest_s(";\n");
            return;
        }
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if !f.is_pad {
                let fnm = cg_sanitize_ast(f.name);
                let eq = cg_eq_x(g_tc_type_ids[(inst.ftypes_off + i) as i64],
                                 cg_cat_ss("a->", fnm), cg_cat_ss("b->", fnm));
                cg_nest_s("    if (!");
                cg_nest_str(eq);
                cg_nest_s(") return 0;\n");
            }
            i += 1;
        }
        cg_nest_s("    return 1;\n");
        return;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let f = g_ast_fields[(run.fields_off + i) as i64];
            if !f.is_pad {
                let fnm = cg_sanitize_ast(f.name);
                let eq = cg_eq_x(g_tc_type_ids[(run.ftypes_off + i) as i64],
                                 cg_cat_ss("a->", fnm), cg_cat_ss("b->", fnm));
                cg_nest_s("    if (!");
                cg_nest_str(eq);
                cg_nest_s(") return 0;\n");
            }
            i += 1;
        }
        cg_nest_s("    return 1;\n");
        return;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
        cg_nest_s("    if (a->tag != b->tag) return 0;\n    switch (a->tag) {\n");
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            if !tc_empty_layout(v.fields_off, v.fields_len) {
                let un = cg_cat_ss("u.v_", cg_sanitize_ast(v.name));
                let tagk = cg_tag_const(ei, vi);
                let eq = cg_eq_x(cg_variant_type(tid, vi), cg_cat_ss("a->", un), cg_cat_ss("b->", un));
                cg_nest_s("    case ");
                cg_nest_str(tagk);
                cg_nest_s(": return ");
                cg_nest_str(eq);
                cg_nest_s(";\n");
            }
            vi += 1;
        }
        cg_nest_s("    default: return 1;\n    }\n");
        return;
    }
    if k == TY_ARRAY {
        let sz = cg_arr_size(tid);
        if t.akind == AK_FIXED {
            let eq = cg_eq_x(t.sub, cg_str_add("a->e[i]"), cg_str_add("b->e[i]"));
            cg_nest_s("    for (int64_t i = 0; i < ");
            cg_nest_i64(sz);
            cg_nest_s("; i++)\n        if (!");
            cg_nest_str(eq);
            cg_nest_s(") return 0;\n    return 1;\n");
        } else if cg_bitwise_eq(t.sub) && sz > 0 {
            let esz = cg_fixed_size(t.sub);
            let bytes = sz * esz;
            let lw = cg_int_size(cg_len_store(tid));
            cg_nest_s("    if (a->len != b->len) return 0;\n");
            if bytes <= 64 && lw + bytes >= 8 {
                cg_nest_s("    int64_t n = (int64_t)a->len * ");
                cg_nest_i64(esz);
                cg_nest_s(";\n    const uint8_t *pa = (const uint8_t *)a->e, *pb = (const uint8_t *)b->e;\n");
                cg_nest_s("    uint64_t d = 0;\n");
                var w: i64 = 0;
                while w + 8 <= bytes {
                    cg_emit_eq_word_nest(w);
                    w += 8;
                }
                if w < bytes { cg_emit_eq_word_nest(bytes - 8); }
                cg_nest_s("    return d == 0;\n");
            } else {
                cg_nest_s("    return k_memeq(a->e, b->e, (size_t)a->len * ");
                cg_nest_i64(esz);
                cg_nest_s(");\n");
            }
        } else {
            let eq = cg_eq_x(t.sub, cg_str_add("a->e[i]"), cg_str_add("b->e[i]"));
            cg_nest_s("    if (a->len != b->len) return 0;\n");
            cg_nest_s("    for (int64_t i = 0; i < (int64_t)a->len; i++)\n        if (!");
            cg_nest_str(eq);
            cg_nest_s(") return 0;\n    return 1;\n");
        }
    }
}

fn cg_emit_eq_adv_nest(tid: u32, p: CgStr, out_var: CgStr) {
    let t = g_ast_types[tid as i64];
    if t.akind == AK_VAR {
        let ls = cg_len_store(tid);
        if ls == IS_VARINT {
            cg_nest_s("    int64_t ");
            cg_nest_str(out_var);
            cg_nest_s(" = K_ULEB_READ(");
            cg_nest_str(p);
            cg_nest_s("); ");
            cg_nest_str(p);
            cg_nest_s(" += K_ULEB_SIZE(");
            cg_nest_str(p);
            cg_nest_s(");\n");
        } else {
            cg_nest_s("    int64_t ");
            cg_nest_str(out_var);
            cg_nest_s(" = (int64_t)*(");
            cg_nest_s(cg_int_ct(ls, true));
            cg_nest_s(" *)");
            cg_nest_str(p);
            cg_nest_s("; ");
            cg_nest_str(p);
            cg_nest_s(" += ");
            cg_nest_i64(cg_int_size(ls));
            cg_nest_s(";\n");
        }
    } else if t.akind == AK_LIMITED {
        cg_nest_s("    int64_t ");
        cg_nest_str(out_var);
        cg_nest_s("cap = (int64_t)*(k_u32 *)");
        cg_nest_str(p);
        cg_nest_s("; int64_t ");
        cg_nest_str(out_var);
        cg_nest_s(" = (int64_t)*(k_u32 *)(");
        cg_nest_str(p);
        cg_nest_s(" + 4); ");
        cg_nest_str(p);
        cg_nest_s(" += 8;\n");
    } else {
        cg_nest_s("    int64_t ");
        cg_nest_str(out_var);
        cg_nest_s(" = *(k_i64 *)");
        cg_nest_str(p);
        cg_nest_s("; ");
        cg_nest_str(p);
        cg_nest_s(" += 8;\n");
    }
}

recursive fn cg_emit_eq_walk_nest(tid: u32, pa: CgStr, pb: CgStr, depth: i32) {
    if cg_is_fix(tid) {
        let ct = cg_ct(tid, true);
        let fsz = cg_fixed_size(tid);
        if cg_bitwise_eq(tid) {
            cg_nest_s("    if (memcmp(");
            cg_nest_str(pa);
            cg_nest_s(", ");
            cg_nest_str(pb);
            cg_nest_s(", ");
            cg_nest_i64(fsz);
            cg_nest_s(") != 0) return 0;\n");
        } else {
            let ea = cg_cat_str_s_str(cg_cat_s_str_s("(*(", ct, " *)"), "", cg_cat_sc(pa, ")"));
            let eb = cg_cat_str_s_str(cg_cat_s_str_s("(*(", ct, " *)"), "", cg_cat_sc(pb, ")"));
            let eq = cg_eq_x(tid, ea, eb);
            cg_nest_s("    if (!");
            cg_nest_str(eq);
            cg_nest_s(") return 0;\n");
        }
        cg_nest_s("    ");
        cg_nest_str(pa);
        cg_nest_s(" += ");
        cg_nest_i64(fsz);
        cg_nest_s("; ");
        cg_nest_str(pb);
        cg_nest_s(" += ");
        cg_nest_i64(fsz);
        cg_nest_s(";\n");
        return;
    }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_REF && cg_is_self_rel_ref(tid) {
        let fnm = cg_eq_fn(tid);
        cg_nest_s("    if (!");
        cg_nest_str(fnm);
        cg_nest_c('(');
        cg_nest_str(pa);
        cg_nest_s(", ");
        cg_nest_str(pb);
        cg_nest_s(")) return 0;\n    ");
        cg_nest_str(pa);
        cg_nest_s(" += k_uleb_size(");
        cg_nest_str(pa);
        cg_nest_s("); ");
        cg_nest_str(pb);
        cg_nest_s(" += k_uleb_size(");
        cg_nest_str(pb);
        cg_nest_s(");\n");
        return;
    }
    if k == TY_REF || k == TY_INT {
        cg_nest_s("    { int64_t n = k_uleb_size(");
        cg_nest_str(pa);
        cg_nest_s(");\n      if (k_uleb_size(");
        cg_nest_str(pb);
        cg_nest_s(") != n || memcmp(");
        cg_nest_str(pa);
        cg_nest_s(", ");
        cg_nest_str(pb);
        cg_nest_s(", (size_t)n) != 0) return 0;\n      ");
        cg_nest_str(pa);
        cg_nest_s(" += n; ");
        cg_nest_str(pb);
        cg_nest_s(" += n; }\n");
        return;
    }
    if k == TY_ARRAY {
        let lena = cg_cat_si("na", depth);
        let lenb = cg_cat_si("nb", depth);
        let iv = cg_cat_si("i", depth);
        cg_nest_s("    {\n");
        cg_emit_eq_adv_nest(tid, pa, lena);
        cg_emit_eq_adv_nest(tid, pb, lenb);
        cg_nest_s("    if (");
        cg_nest_str(lena);
        cg_nest_s(" != ");
        cg_nest_str(lenb);
        cg_nest_s(") return 0;\n    for (int64_t ");
        cg_nest_str(iv);
        cg_nest_s(" = 0; ");
        cg_nest_str(iv);
        cg_nest_s(" < ");
        cg_nest_str(lena);
        cg_nest_s("; ");
        cg_nest_str(iv);
        cg_nest_s("++) {\n");
        cg_emit_eq_walk_nest(t.sub, pa, pb, depth + 1);
        cg_nest_s("    }\n");
        if t.akind == AK_LIMITED {
            let esz = cg_fixed_size(t.sub);
            cg_nest_s("    ");
            cg_nest_str(pa);
            cg_nest_s(" += (");
            cg_nest_str(lena);
            cg_nest_s("cap - ");
            cg_nest_str(lena);
            cg_nest_s(") * ");
            cg_nest_i64(esz);
            cg_nest_s("; ");
            cg_nest_str(pb);
            cg_nest_s(" += (");
            cg_nest_str(lenb);
            cg_nest_s("cap - ");
            cg_nest_str(lenb);
            cg_nest_s(") * ");
            cg_nest_i64(esz);
            cg_nest_s(";\n");
        }
        cg_nest_s("    }\n");
        return;
    }
    if k == TY_STRUCT {
        let inst = g_tc_sinsts[cg_si(tid) as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if !f.is_pad {
                cg_emit_eq_walk_nest(g_tc_type_ids[(inst.ftypes_off + i) as i64], pa, pb, depth);
            } else if f.pad_size > 0 {
                cg_nest_s("    ");
                cg_nest_str(pa);
                cg_nest_s(" += ");
                cg_nest_i64(f.pad_size);
                cg_nest_s("; ");
                cg_nest_str(pb);
                cg_nest_s(" += ");
                cg_nest_i64(f.pad_size);
                cg_nest_s(";\n");
            }
            i += 1;
        }
        return;
    }
    if k == TY_VARIANT {
        let ei = cg_ei_var(tid);
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var i: u32 = 0;
        while i < run.fields_len {
            let f = g_ast_fields[(run.fields_off + i) as i64];
            if !f.is_pad {
                cg_emit_eq_walk_nest(g_tc_type_ids[(run.ftypes_off + i) as i64], pa, pb, depth);
            } else if f.pad_size > 0 {
                cg_nest_s("    ");
                cg_nest_str(pa);
                cg_nest_s(" += ");
                cg_nest_i64(f.pad_size);
                cg_nest_s("; ");
                cg_nest_str(pb);
                cg_nest_s(" += ");
                cg_nest_i64(f.pad_size);
                cg_nest_s(";\n");
            }
            i += 1;
        }
        return;
    }
    if k == TY_ENUM {
        let ei = cg_ei_of(tid);
        let en_id = g_tc_einsts[ei as i64].en_id;
        let ts = cg_tag_size(en_id);
        let tt = cg_int_ct(cg_tag_store(en_id), true);
        let nv = g_ast_enums[en_id as i64].vars_len;
        cg_nest_s("    if (*(");
        cg_nest_s(tt);
        cg_nest_s(" *)");
        cg_nest_str(pa);
        cg_nest_s(" != *(");
        cg_nest_s(tt);
        cg_nest_s(" *)");
        cg_nest_str(pb);
        cg_nest_s(") return 0;\n    switch (*(");
        cg_nest_s(tt);
        cg_nest_s(" *)");
        cg_nest_str(pa);
        cg_nest_s(") {\n");
        var vi: u32 = 0;
        while vi < nv {
            cg_nest_s("    case ");
            cg_nest_i64(vi);
            cg_nest_s(": {\n    ");
            cg_nest_str(pa);
            cg_nest_s(" += ");
            cg_nest_i64(ts);
            cg_nest_s("; ");
            cg_nest_str(pb);
            cg_nest_s(" += ");
            cg_nest_i64(ts);
            cg_nest_s(";\n");
            cg_emit_eq_walk_nest(cg_variant_type(tid, vi), pa, pb, depth + 1);
            cg_nest_s("    } break;\n");
            vi += 1;
        }
        cg_nest_s("    }\n");
    }
}

recursive fn cg_emit_eq_bytes_nest(tid: u32) {
    if cg_eq_bytes_bitwise(tid) {
        let sa = cg_size_x(tid, cg_str_add("a"));
        let sb = cg_size_x(tid, cg_str_add("b"));
        cg_nest_s("    int64_t na = ");
        cg_nest_str(sa);
        cg_nest_s(", nb = ");
        cg_nest_str(sb);
        cg_nest_s(";\n    return na == nb && memcmp(a, b, (size_t)na) == 0;\n");
        return;
    }
    cg_nest_s("    const uint8_t *pa = a, *pb = b;\n");
    cg_emit_eq_walk_nest(tid, cg_str_add("pa"), cg_str_add("pb"), 1);
    cg_nest_s("    return 1;\n");
}

recursive fn cg_eq_fn(tid: u32) -> CgStr {
    let mmark = cg_nest_mark();
    cg_nest_str(cg_mangle(tid));
    cg_eq_origins_nest(tid);
    let m = cg_nest_to_str(mmark);
    let name = cg_cat_ss("k_eq_", m);
    if cg_sset_has_str(g_cg_eqfns_tbl[..], m) { return name; }
    let _ = cg_sset_insert(g_cg_eqfns_tbl, g_cg_eqfns_cnt, m);
    let bytes = cg_is_bytes_t(tid);
    var sig = CgStr {};
    if bytes {
        sig = cg_cat_s_str_s("static uint8_t ", name, "(const uint8_t *a, const uint8_t *b)");
    } else {
        let ct = cg_ct(tid, true);
        let off = cg_str_begin();
        cg_str_push_s("static uint8_t ");
        cg_str_push_str(name);
        cg_str_push_s("(const ");
        cg_str_push_str(ct);
        cg_str_push_s(" *a, const ");
        cg_str_push_str(ct);
        cg_str_push_s(" *b)");
        sig = cg_str_end(off);
    }
    cg_out_str(g_cg_protos, sig);
    cg_out_s(g_cg_protos, ";\n");

    let bmark = cg_nest_mark();
    cg_nest_str(sig);
    cg_nest_s(" {\n");
    if tc_is_rel_ref(tid) {
        let la = CgLoc { s: cg_str_add("((const uint8_t *)a)"), t: tid };
        let lb = CgLoc { s: cg_str_add("((const uint8_t *)b)"), t: tid };
        let fa, oa = cg_rel_parts(la);
        let fb, ob = cg_rel_parts(lb);
        cg_nest_s("    int64_t oa = ");
        cg_nest_str(oa);
        cg_nest_s(", ob = ");
        cg_nest_str(ob);
        cg_nest_s(";\n");
        if cg_ref_pool(tid) != NO_ID {
            cg_nest_s("    return oa == ob;\n");
        } else {
            let opt = (g_ast_types[tid as i64].flags & TYF_OPTIONAL) != 0;
            cg_nest_s("    return ");
            if opt {
                cg_nest_s("(oa ? (");
                cg_nest_str(fa);
                cg_nest_s(" + oa) : NULL) == (ob ? (");
                cg_nest_str(fb);
                cg_nest_s(" + ob) : NULL);\n");
            } else {
                cg_nest_c('(');
                cg_nest_str(fa);
                cg_nest_s(" + oa) == (");
                cg_nest_str(fb);
                cg_nest_s(" + ob);\n");
            }
        }
    } else if bytes {
        cg_emit_eq_bytes_nest(tid);
    } else {
        cg_emit_eq_fixed_nest(tid);
    }
    cg_nest_s("}\n\n");
    cg_nest_flush(g_cg_code, bmark);
    return name;
}
