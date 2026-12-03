// Stage-1 self-hosted K implementation of the DAP K watch/hover expression
// parser, evaluator, and LLDB expression rewriter (formerly in `src/dap.h`).

import std;
import binary;
import .strutil;
import .cli_update;
import .dap_map;
import .dap_decode;

let DAP_EV_INVALID:  i64 = 0;
let DAP_EV_REFPLACE: i64 = 1;
let DAP_EV_INT:      i64 = 2;
let DAP_EV_UINT:     i64 = 3;
let DAP_EV_FLOAT:    i64 = 4;
let DAP_EV_BOOL:     i64 = 5;
let DAP_EV_STR:      i64 = 6;
let DAP_EV_NULL:     i64 = 7;
let DAP_EV_ENUMTAG:  i64 = 8;

let DAP_INT64_MAX_U: u64 = 9223372036854775807;
let DAP_INT64_MIN_I: i64 = -9223372036854775807 - 1;

var g_dap_eval_strs: u8[>..<] = [];

fn dap_estr(sp: DapSpan) -> const u8[:] {
    return dap_pool_get(g_dap_eval_strs[..], sp);
}

fn dap_eadd(s: const u8[:]) -> DapSpan {
    return dap_pool_add(g_dap_eval_strs, s);
}

struct DapExprVal {
    kind:           i64     = 0,
    addr:           u64     = 0,
    type_id:        DapSpan = DapSpan {},
    inline_bytes:   bool    = false,
    direct_pointee: bool    = false,
    iv:             i64     = 0,
    uv:             u64     = 0,
    fv:             f64     = 0.0,
    bv:             bool    = false,
    sv:             DapSpan = DapSpan {},
    enum_name:      DapSpan = DapSpan {},
    variant_name:   DapSpan = DapSpan {},
    type_name:      DapSpan = DapSpan {},
}

struct DapRefTarget {
    ok:           bool    = false,
    target_addr:  u64     = 0,
    is_null:      bool    = false,
    target_bytes: bool    = false,
    target_type:  DapSpan = DapSpan {},
}

fn dap_resolve_ref_place(frame_id: i64, p: DapExprVal&) -> DapRefTarget {
    var res = DapRefTarget {};
    let tidx = dap_map_find_type(dap_estr(p.type_id));
    if tidx < 0 { return res; }
    let t = g_dap_types[tidx];
    if dap_mstr(t.kind) != "ref" { return res; }
    res.target_type = dap_eadd(dap_mstr(t.target));
    if p.direct_pointee {
        res.target_addr = p.addr;
        res.is_null = false;
        res.target_bytes = false;
        res.ok = true;
        return res;
    }
    res.target_bytes = t.target_bytes;
    if t.rel_bits > 0 {
        let raw, ok = dap_read_uint_le(p.addr, t.rel_bits / 8);
        if !ok { return res; }
        if raw == 0 && t.optional {
            res.target_addr = 0;
            res.is_null = true;
            res.ok = true;
            return res;
        }
        let pool = dap_mstr(t.pool);
        if pool.len > 0 {
            let paddr = dap_resolve_global_addr(frame_id, pool, dap_mstr(t.pool_storage));
            if paddr == 0 { return res; }
            let pbase, pok = dap_read_ptr(paddr);
            if !pok || pbase == 0 { return res; }
            res.target_addr = pbase - 1 + raw;
        } else {
            res.target_addr = ((p.addr as! i64) + dap_sign_extend(raw, t.rel_bits)) as! u64;
        }
        res.is_null = false;
        res.ok = true;
        return res;
    }
    if t.rel_varint {
        let raw, _, ok = dap_read_uleb(p.addr);
        if !ok { return res; }
        if raw == 0 && t.optional {
            res.target_addr = 0;
            res.is_null = true;
            res.ok = true;
            return res;
        }
        let pool = dap_mstr(t.pool);
        if pool.len > 0 {
            let paddr = dap_resolve_global_addr(frame_id, pool, dap_mstr(t.pool_storage));
            if paddr == 0 { return res; }
            let pbase, pok = dap_read_ptr(paddr);
            if !pok || pbase == 0 { return res; }
            res.target_addr = pbase - 1 + raw;
        } else {
            let zig = ((raw >> 1) ^ (0 - (raw & 1))) as! i64;
            res.target_addr = ((p.addr as! i64) + zig) as! u64;
        }
        res.is_null = false;
        res.ok = true;
        return res;
    }
    let ta, ok = dap_read_ptr(p.addr);
    if !ok { return res; }
    res.target_addr = ta;
    res.is_null = ta == 0;
    res.ok = true;
    return res;
}

fn dap_auto_deref_place(frame_id: i64, p: DapExprVal&) -> bool {
    if p.kind != DAP_EV_REFPLACE { return false; }
    for hop in 4 {
        let tidx = dap_map_find_type(dap_estr(p.type_id));
        if tidx < 0 { return false; }
        if dap_mstr(g_dap_types[tidx].kind) != "ref" { break; }
        let rt = dap_resolve_ref_place(frame_id, p);
        if !rt.ok || rt.is_null { return false; }
        p.addr = rt.target_addr;
        p.inline_bytes = rt.target_bytes;
        p.direct_pointee = false;
        p.type_id = rt.target_type;
    }
    return true;
}

fn dap_ensure_bytes_ptr_place(p: DapExprVal&) -> bool {
    if p.kind != DAP_EV_REFPLACE { return false; }
    let tidx = dap_map_find_type(dap_estr(p.type_id));
    if tidx < 0 { return false; }
    if g_dap_types[tidx].bytes && !p.inline_bytes {
        let ptr, ok = dap_read_ptr(p.addr);
        if !ok || ptr == 0 { return false; }
        p.addr = ptr;
        p.inline_bytes = true;
    }
    return true;
}

struct DapArrayMeta {
    ok:    bool = false,
    t_idx: i64  = -1,
    data:  u64  = 0,
    len:   i64  = 0,
}

fn dap_read_array_meta(p: DapExprVal&) -> DapArrayMeta {
    var m = DapArrayMeta {};
    let tidx = dap_map_find_type(dap_estr(p.type_id));
    if tidx < 0 { return m; }
    let t = g_dap_types[tidx];
    m.t_idx = tidx;
    let kind = dap_mstr(t.kind);
    let akind = dap_mstr(t.akind);
    if kind == "slice" || (kind == "array" && akind == "resizable") {
        let d, ok1 = dap_read_ptr(p.addr);
        let lu, ok2 = dap_read_uint_le(p.addr + (g_dap_pointer_bytes as u64), 8);
        if !ok1 || !ok2 { return m; }
        m.data = d;
        m.len = lu as! i64;
        m.ok = true;
        return m;
    }
    if kind == "array" && akind == "fixed" {
        m.data = p.addr;
        m.len = t.count;
        m.ok = true;
        return m;
    }
    if kind == "array" && akind == "limited" {
        if !t.bytes {
            let lu, ok = dap_read_uint_le(p.addr, t.len_bits / 8);
            if !ok { return m; }
            m.data = p.addr + (t.data_offset as u64);
            m.len = lu as! i64;
        } else {
            let lu, ok = dap_read_uint_le(p.addr + 4, 4);
            if !ok { return m; }
            m.data = p.addr + 8;
            m.len = lu as! i64;
        }
        m.ok = true;
        return m;
    }
    if kind == "array" && akind == "var" {
        if t.len_varint {
            let lu, pref, ok = dap_read_uleb(p.addr);
            if !ok { return m; }
            m.data = p.addr + (pref as u64);
            m.len = lu as! i64;
        } else {
            let pref = t.len_bits / 8;
            let lu, ok = dap_read_uint_le(p.addr, pref);
            if !ok { return m; }
            m.data = p.addr + (pref as u64);
            m.len = lu as! i64;
        }
        m.ok = true;
        return m;
    }
    return m;
}

fn dap_materialize_expr_val(frame_id: i64, in_v: DapExprVal&) -> DapExprVal, bool {
    if in_v.kind != DAP_EV_REFPLACE {
        return in_v, in_v.kind != DAP_EV_INVALID;
    }
    var p = in_v;
    for hop in 4 {
        let tidx = dap_map_find_type(dap_estr(p.type_id));
        if tidx < 0 { return DapExprVal {}, false; }
        if dap_mstr(g_dap_types[tidx].kind) != "ref" { break; }
        let rt = dap_resolve_ref_place(frame_id, p);
        if !rt.ok { return DapExprVal {}, false; }
        if rt.is_null {
            return DapExprVal { kind: DAP_EV_NULL, type_name: dap_eadd("null") }, true;
        }
        p.addr = rt.target_addr;
        p.inline_bytes = rt.target_bytes;
        p.direct_pointee = false;
        p.type_id = rt.target_type;
    }
    if !dap_ensure_bytes_ptr_place(p) { return DapExprVal {}, false; }
    let tidx = dap_map_find_type(dap_estr(p.type_id));
    if tidx < 0 { return DapExprVal {}, false; }
    let t = g_dap_types[tidx];
    let kind = dap_mstr(t.kind);
    if kind == "int" {
        let u, ok = dap_read_uint_le(p.addr, t.bits / 8);
        if !ok { return DapExprVal {}, false; }
        let tn = dap_eadd(dap_mstr(t.kname));
        if t.is_signed {
            return DapExprVal { kind: DAP_EV_INT, iv: dap_sign_extend(u, t.bits), type_name: tn }, true;
        }
        return DapExprVal { kind: DAP_EV_UINT, uv: u, type_name: tn }, true;
    }
    if kind == "varint" {
        let u, _, ok = dap_read_uleb(p.addr);
        if !ok { return DapExprVal {}, false; }
        return DapExprVal { kind: DAP_EV_UINT, uv: u, type_name: dap_eadd(dap_mstr(t.kname)) }, true;
    }
    if kind == "float" {
        var buf: u8[>..] = [];
        let tn = dap_eadd(dap_mstr(t.kname));
        if t.bits == 32 {
            if !dap_read_mem(p.addr, 4, buf) { return DapExprVal {}, false; }
            let fv, _ = binary::read_f32le(buf[..], 0);
            return DapExprVal { kind: DAP_EV_FLOAT, fv: fv, type_name: tn }, true;
        }
        if !dap_read_mem(p.addr, 8, buf) { return DapExprVal {}, false; }
        let dv, _ = binary::read_f64le(buf[..], 0);
        return DapExprVal { kind: DAP_EV_FLOAT, fv: dv, type_name: tn }, true;
    }
    if kind == "bool" {
        let u, ok = dap_read_uint_le(p.addr, 1);
        if !ok { return DapExprVal {}, false; }
        return DapExprVal { kind: DAP_EV_BOOL, bv: u != 0, type_name: dap_eadd("bool") }, true;
    }
    if (kind == "slice" || kind == "array") && t.is_u8 {
        let am = dap_read_array_meta(p);
        if !am.ok || am.len < 0 || am.len > 65536 { return DapExprVal {}, false; }
        var sv = DapSpan {};
        if am.len > 0 {
            if am.data == 0 { return DapExprVal {}, false; }
            var buf: u8[>..] = [];
            if !dap_read_mem(am.data, am.len, buf) { return DapExprVal {}, false; }
            sv = dap_eadd(buf[..]);
        }
        return DapExprVal { kind: DAP_EV_STR, sv: sv, type_name: dap_eadd(dap_mstr(t.kname)) }, true;
    }
    return DapExprVal {}, false;
}

fn dap_check_enum_tag_eq(frame_id: i64, place_in: DapExprVal&, tag: DapExprVal&) -> bool, bool {
    if place_in.kind != DAP_EV_REFPLACE || tag.kind != DAP_EV_ENUMTAG { return false, false; }
    var p = place_in;
    if !dap_auto_deref_place(frame_id, p) || !dap_ensure_bytes_ptr_place(p) { return false, false; }
    let tidx = dap_map_find_type(dap_estr(p.type_id));
    if tidx < 0 { return false, false; }
    let t = g_dap_types[tidx];
    if dap_mstr(t.kind) != "enum" { return false, false; }
    let tag_enum = dap_estr(tag.enum_name);
    if tag_enum.len > 0 {
        let kname = dap_mstr(t.kname);
        var name_ok = tag_enum == dap_mstr(t.ename) || tag_enum == kname;
        if !name_ok {
            var pos = -1;
            var i = 0;
            while i + 1 < kname.len {
                if kname[i] == ':' && kname[i + 1] == ':' { pos = i; }
                i++;
            }
            if pos >= 0 && kname[pos + 2..] == tag_enum { name_ok = true; }
        }
        if !name_ok { return false, false; }
    }
    let want_var = dap_estr(tag.variant_name);
    var known = false;
    for i in t.variants_len {
        if dap_mstr(g_dap_variants[t.variants_off + i].name) == want_var { known = true; break; }
    }
    if !known { return false, false; }
    let raw_tag, ok = dap_read_uint_le(p.addr, t.tag_size);
    if !ok { return false, false; }
    for i in t.variants_len {
        let v = g_dap_variants[t.variants_off + i];
        if (v.tag as! u64) == raw_tag {
            return dap_mstr(v.name) == want_var, true;
        }
    }
    return false, false;
}

fn dap_is_num_kind(k: i64) -> bool {
    return k == DAP_EV_INT || k == DAP_EV_UINT || k == DAP_EV_FLOAT;
}

fn dap_is_int_kind(k: i64) -> bool {
    return k == DAP_EV_INT || k == DAP_EV_UINT;
}

fn dap_val_as_f64(v: DapExprVal&) -> f64 {
    if v.kind == DAP_EV_FLOAT { return v.fv; }
    if v.kind == DAP_EV_UINT { return v.uv; }
    return v.iv;
}

fn dap_compare_int(a: DapExprVal&, b: DapExprVal&) -> i64, bool {
    if a.kind == DAP_EV_INT && b.kind == DAP_EV_INT {
        return if a.iv < b.iv { -1 } else if a.iv > b.iv { 1 } else { 0 }, true;
    }
    if a.kind == DAP_EV_UINT && b.kind == DAP_EV_UINT {
        return if a.uv < b.uv { -1 } else if a.uv > b.uv { 1 } else { 0 }, true;
    }
    if a.kind == DAP_EV_INT && b.kind == DAP_EV_UINT {
        if a.iv < 0 { return -1, true; }
        let au = a.iv as u64;
        return if au < b.uv { -1 } else if au > b.uv { 1 } else { 0 }, true;
    }
    if a.kind == DAP_EV_UINT && b.kind == DAP_EV_INT {
        if b.iv < 0 { return 1, true; }
        let bu = b.iv as u64;
        return if a.uv < bu { -1 } else if a.uv > bu { 1 } else { 0 }, true;
    }
    return 0, false;
}

fn dap_str_cmp(a: const u8[:], b: const u8[:]) -> i64 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    return 0;
}

// --- K Watch expression parser & evaluator ----------------------------------

struct DapWatchParser {
    frame_id: i64 = 0,
    pos:      i64 = 0,
    depth:    i64 = 0,
}

fn dap_wp_is_id0(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}

fn dap_wp_is_id(c: u8) -> bool {
    return dap_wp_is_id0(c) || (c >= '0' && c <= '9');
}

fn dap_wp_is_space(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 11 || c == 12;
}

fn dap_wp_skip_ws(p: DapWatchParser&, s: const u8[:]) {
    while p.pos < s.len && dap_wp_is_space(s[p.pos]) { p.pos++; }
}

fn dap_wp_match_op(p: DapWatchParser&, s: const u8[:], op: const u8[:]) -> bool {
    dap_wp_skip_ws(p, s);
    if p.pos + op.len > s.len || s[p.pos..p.pos + op.len] != op { return false; }
    p.pos += op.len;
    return true;
}

fn dap_wp_match_kw(p: DapWatchParser&, s: const u8[:], kw: const u8[:]) -> bool {
    dap_wp_skip_ws(p, s);
    if p.pos + kw.len > s.len || s[p.pos..p.pos + kw.len] != kw { return false; }
    if p.pos + kw.len < s.len && dap_wp_is_id(s[p.pos + kw.len]) { return false; }
    p.pos += kw.len;
    return true;
}

fn dap_wp_apply_int_bin_op(frame_id: i64, op: u8, lhs: DapExprVal&, rhs: DapExprVal&) -> DapExprVal, bool {
    let lm, lok = dap_materialize_expr_val(frame_id, lhs);
    let rm, rok = dap_materialize_expr_val(frame_id, rhs);
    if !lok || !rok || !dap_is_int_kind(lm.kind) || !dap_is_int_kind(rm.kind) {
        return DapExprVal {}, false;
    }
    let use_u = (lm.kind == DAP_EV_UINT && rm.kind == DAP_EV_UINT) ||
        (lm.kind == DAP_EV_UINT && lm.uv > DAP_INT64_MAX_U && rm.kind == DAP_EV_INT && rm.iv >= 0) ||
        (rm.kind == DAP_EV_UINT && rm.uv > DAP_INT64_MAX_U && lm.kind == DAP_EV_INT && lm.iv >= 0);
    if op == '<' || op == '>' {
        let sh = if rm.kind == DAP_EV_UINT {
            if rm.uv <= 63 { rm.uv as! i64 } else { -1 }
        } else {
            rm.iv
        };
        if sh < 0 || sh >= 64 { return DapExprVal {}, false; }
        if lm.kind == DAP_EV_UINT {
            let v = if op == '<' { lm.uv << (sh as u64) } else { lm.uv >> (sh as u64) };
            return DapExprVal { kind: DAP_EV_UINT, uv: v, type_name: dap_eadd("u64") }, true;
        }
        let v = if op == '<' { ((lm.iv as! u64) << (sh as u64)) as! i64 } else { lm.iv >> sh };
        return DapExprVal { kind: DAP_EV_INT, iv: v, type_name: dap_eadd("i64") }, true;
    }
    if use_u {
        let a = if lm.kind == DAP_EV_UINT { lm.uv } else { lm.iv as! u64 };
        let b = if rm.kind == DAP_EV_UINT { rm.uv } else { rm.iv as! u64 };
        var v: u64 = 0;
        if op == '&' { v = a & b; }
        else if op == '|' { v = a | b; }
        else if op == '^' { v = a ^ b; }
        else if op == '+' { v = a + b; }
        else if op == '-' { v = a - b; }
        else if op == '*' { v = a * b; }
        else if op == '/' { if b == 0 { return DapExprVal {}, false; } v = a / b; }
        else if op == '%' { if b == 0 { return DapExprVal {}, false; } v = a % b; }
        else { return DapExprVal {}, false; }
        return DapExprVal { kind: DAP_EV_UINT, uv: v, type_name: dap_eadd("u64") }, true;
    }
    let a = if lm.kind == DAP_EV_INT { lm.iv } else { lm.uv as! i64 };
    let b = if rm.kind == DAP_EV_INT { rm.iv } else { rm.uv as! i64 };
    var v: i64 = 0;
    if op == '&' { v = a & b; }
    else if op == '|' { v = a | b; }
    else if op == '^' { v = a ^ b; }
    else if op == '+' { v = ((a as! u64) + (b as! u64)) as! i64; }
    else if op == '-' { v = ((a as! u64) - (b as! u64)) as! i64; }
    else if op == '*' { v = ((a as! u64) * (b as! u64)) as! i64; }
    else if op == '/' {
        if b == 0 || (a == DAP_INT64_MIN_I && b == -1) { return DapExprVal {}, false; }
        let neg_a = a < 0;
        let neg_b = b < 0;
        let ua = if neg_a { 0 - (a as! u64) } else { a as! u64 };
        let ub = if neg_b { 0 - (b as! u64) } else { b as! u64 };
        let q = ua / ub;
        v = if neg_a != neg_b { (0 - q) as! i64 } else { q as! i64 };
    } else if op == '%' {
        if b == 0 || (a == DAP_INT64_MIN_I && b == -1) { return DapExprVal {}, false; }
        let neg_a = a < 0;
        let neg_b = b < 0;
        let ua = if neg_a { 0 - (a as! u64) } else { a as! u64 };
        let ub = if neg_b { 0 - (b as! u64) } else { b as! u64 };
        let rem = ua % ub;
        v = if neg_a { (0 - rem) as! i64 } else { rem as! i64 };
    } else { return DapExprVal {}, false; }
    return DapExprVal { kind: DAP_EV_INT, iv: v, type_name: dap_eadd("i64") }, true;
}

fn dap_wp_apply_arith_op(frame_id: i64, op: u8, lhs: DapExprVal&, rhs: DapExprVal&) -> DapExprVal, bool {
    let lm, lok = dap_materialize_expr_val(frame_id, lhs);
    let rm, rok = dap_materialize_expr_val(frame_id, rhs);
    if !lok || !rok { return DapExprVal {}, false; }
    if lm.kind == DAP_EV_FLOAT || rm.kind == DAP_EV_FLOAT {
        if !dap_is_num_kind(lm.kind) || !dap_is_num_kind(rm.kind) || op == '%' {
            return DapExprVal {}, false;
        }
        let a = dap_val_as_f64(lm);
        let b = dap_val_as_f64(rm);
        var fv: f64 = 0.0;
        if op == '+' { fv = a + b; }
        else if op == '-' { fv = a - b; }
        else if op == '*' { fv = a * b; }
        else if op == '/' { fv = a / b; }
        else { return DapExprVal {}, false; }
        return DapExprVal { kind: DAP_EV_FLOAT, fv: fv, type_name: dap_eadd("f64") }, true;
    }
    return dap_wp_apply_int_bin_op(frame_id, op, lm, rm);
}

fn dap_wp_eval_equality(frame_id: i64, lhs: DapExprVal&, rhs: DapExprVal&) -> bool, bool {
    if lhs.kind == DAP_EV_NULL || rhs.kind == DAP_EV_NULL {
        if lhs.kind == DAP_EV_NULL && rhs.kind == DAP_EV_NULL { return true, true; }
        let other = if lhs.kind == DAP_EV_NULL { rhs } else { lhs };
        if other.kind != DAP_EV_REFPLACE { return false, false; }
        let rt = dap_resolve_ref_place(frame_id, other);
        if !rt.ok { return false, false; }
        return rt.is_null, true;
    }
    if lhs.kind == DAP_EV_ENUMTAG && rhs.kind == DAP_EV_REFPLACE {
        return dap_check_enum_tag_eq(frame_id, rhs, lhs);
    }
    if rhs.kind == DAP_EV_ENUMTAG && lhs.kind == DAP_EV_REFPLACE {
        return dap_check_enum_tag_eq(frame_id, lhs, rhs);
    }
    if lhs.kind == DAP_EV_REFPLACE && rhs.kind == DAP_EV_REFPLACE {
        let rtl = dap_resolve_ref_place(frame_id, lhs);
        let rtr = dap_resolve_ref_place(frame_id, rhs);
        if rtl.ok && rtr.ok {
            let itl = dap_map_find_type(dap_estr(rtl.target_type));
            var prim = false;
            if itl >= 0 {
                let tk = dap_mstr(g_dap_types[itl].kind);
                prim = tk == "int" || tk == "varint" || tk == "float" || tk == "bool";
            }
            if !prim {
                let eq = (rtl.is_null && rtr.is_null) || (!rtl.is_null && !rtr.is_null && rtl.target_addr == rtr.target_addr);
                return eq, true;
            }
        }
    }
    let lm, lok = dap_materialize_expr_val(frame_id, lhs);
    let rm, rok = dap_materialize_expr_val(frame_id, rhs);
    if !lok || !rok { return false, false; }
    if lm.kind == DAP_EV_NULL && rm.kind == DAP_EV_NULL { return true, true; }
    if lm.kind == DAP_EV_NULL || rm.kind == DAP_EV_NULL { return false, true; }
    if lm.kind == DAP_EV_BOOL && rm.kind == DAP_EV_BOOL { return lm.bv == rm.bv, true; }
    if lm.kind == DAP_EV_STR && rm.kind == DAP_EV_STR { return dap_estr(lm.sv) == dap_estr(rm.sv), true; }
    if dap_is_num_kind(lm.kind) && dap_is_num_kind(rm.kind) {
        if lm.kind == DAP_EV_FLOAT || rm.kind == DAP_EV_FLOAT {
            return dap_val_as_f64(lm) == dap_val_as_f64(rm), true;
        }
        let cmp, ok = dap_compare_int(lm, rm);
        if !ok { return false, false; }
        return cmp == 0, true;
    }
    return false, false;
}

fn dap_wp_parse_escape(p: DapWatchParser&, s: const u8[:]) -> u8, bool {
    if p.pos >= s.len { return 0, false; }
    let e = s[p.pos];
    p.pos++;
    if e == 'n' { return '\n', true; }
    if e == 'r' { return '\r', true; }
    if e == 't' { return '\t', true; }
    if e == '0' { return 0, true; }
    if e == '\\' { return '\\', true; }
    if e == '"' { return '"', true; }
    if e == '\'' { return '\'', true; }
    if e == 'x' {
        if p.pos + 2 > s.len { return 0, false; }
        var v: u64 = 0;
        for k in 2 {
            let hc = s[p.pos];
            p.pos++;
            let d = sh_hex_val(hc);
            if d < 0 { return 0, false; }
            v = (v << 4) | (d as u64);
        }
        return v as! u8, true;
    }
    return 0, false;
}

recursive fn dap_wp_parse_primary(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    dap_wp_skip_ws(p, s);
    if p.pos >= s.len { return DapExprVal {}, false; }
    if s[p.pos] == '(' {
        p.pos++;
        let out, ok = dap_wp_parse_expr(p, s, eval);
        if !ok { return DapExprVal {}, false; }
        dap_wp_skip_ws(p, s);
        if p.pos >= s.len || s[p.pos] != ')' { return DapExprVal {}, false; }
        p.pos++;
        return out, true;
    }
    if dap_wp_match_kw(p, s, "true") {
        return DapExprVal { kind: DAP_EV_BOOL, bv: true, type_name: dap_eadd("bool") }, true;
    }
    if dap_wp_match_kw(p, s, "false") {
        return DapExprVal { kind: DAP_EV_BOOL, bv: false, type_name: dap_eadd("bool") }, true;
    }
    if dap_wp_match_kw(p, s, "null") {
        return DapExprVal { kind: DAP_EV_NULL, type_name: dap_eadd("null") }, true;
    }
    if s[p.pos] == '.' && p.pos + 1 < s.len && dap_wp_is_id0(s[p.pos + 1]) {
        p.pos++;
        let b = p.pos;
        while p.pos < s.len && dap_wp_is_id(s[p.pos]) { p.pos++; }
        return DapExprVal { kind: DAP_EV_ENUMTAG, variant_name: dap_eadd(s[b..p.pos]) }, true;
    }
    if s[p.pos] == '"' {
        p.pos++;
        var sv: u8[>..] = [];
        while p.pos < s.len && s[p.pos] != '"' {
            if s[p.pos] == '\\' {
                p.pos++;
                let ch, ok = dap_wp_parse_escape(p, s);
                if !ok { return DapExprVal {}, false; }
                sv.push(ch);
            } else {
                sv.push(s[p.pos]);
                p.pos++;
            }
        }
        if p.pos >= s.len || s[p.pos] != '"' { return DapExprVal {}, false; }
        p.pos++;
        return DapExprVal { kind: DAP_EV_STR, sv: dap_eadd(sv[..]), type_name: dap_eadd("const u8[:]") }, true;
    }
    if s[p.pos] == '\'' {
        p.pos++;
        if p.pos >= s.len { return DapExprVal {}, false; }
        var ch: u8 = 0;
        if s[p.pos] == '\\' {
            p.pos++;
            let esc, ok = dap_wp_parse_escape(p, s);
            if !ok { return DapExprVal {}, false; }
            ch = esc;
        } else {
            ch = s[p.pos];
            p.pos++;
        }
        if p.pos >= s.len || s[p.pos] != '\'' { return DapExprVal {}, false; }
        p.pos++;
        return DapExprVal { kind: DAP_EV_INT, iv: ch, type_name: dap_eadd("u8") }, true;
    }
    if s[p.pos] >= '0' && s[p.pos] <= '9' {
        let b = p.pos;
        if s[p.pos] == '0' && p.pos + 1 < s.len && (s[p.pos + 1] == 'x' || s[p.pos + 1] == 'X') {
            p.pos += 2;
            var v: u64 = 0;
            var digits = 0;
            while p.pos < s.len {
                let c = s[p.pos];
                if c == '_' { p.pos++; continue; }
                let d = sh_hex_val(c);
                if d < 0 { break; }
                v = (v << 4) | (d as u64);
                digits++;
                p.pos++;
            }
            if digits == 0 { return DapExprVal {}, false; }
            if v <= DAP_INT64_MAX_U {
                return DapExprVal { kind: DAP_EV_INT, iv: v as! i64, type_name: dap_eadd("i64") }, true;
            }
            return DapExprVal { kind: DAP_EV_UINT, uv: v, type_name: dap_eadd("u64") }, true;
        }
        if s[p.pos] == '0' && p.pos + 1 < s.len && (s[p.pos + 1] == 'b' || s[p.pos + 1] == 'B') {
            p.pos += 2;
            var v: u64 = 0;
            var digits = 0;
            while p.pos < s.len {
                let c = s[p.pos];
                if c == '_' { p.pos++; continue; }
                if c != '0' && c != '1' { break; }
                v = (v << 1) | (c - '0');
                digits++;
                p.pos++;
            }
            if digits == 0 { return DapExprVal {}, false; }
            if v <= DAP_INT64_MAX_U {
                return DapExprVal { kind: DAP_EV_INT, iv: v as! i64, type_name: dap_eadd("i64") }, true;
            }
            return DapExprVal { kind: DAP_EV_UINT, uv: v, type_name: dap_eadd("u64") }, true;
        }
        var clean: u8[>..] = [];
        var is_float = false;
        while p.pos < s.len && ((s[p.pos] >= '0' && s[p.pos] <= '9') || s[p.pos] == '_') {
            if s[p.pos] != '_' { clean.push(s[p.pos]); }
            p.pos++;
        }
        if p.pos + 1 < s.len && s[p.pos] == '.' && s[p.pos + 1] >= '0' && s[p.pos + 1] <= '9' {
            is_float = true;
            clean.push(s[p.pos]);
            p.pos++;
            while p.pos < s.len && ((s[p.pos] >= '0' && s[p.pos] <= '9') || s[p.pos] == '_') {
                if s[p.pos] != '_' { clean.push(s[p.pos]); }
                p.pos++;
            }
        }
        if p.pos < s.len && (s[p.pos] == 'e' || s[p.pos] == 'E') {
            is_float = true;
            clean.push(s[p.pos]);
            p.pos++;
            if p.pos < s.len && (s[p.pos] == '+' || s[p.pos] == '-') {
                clean.push(s[p.pos]);
                p.pos++;
            }
            let eb = clean.len;
            while p.pos < s.len && ((s[p.pos] >= '0' && s[p.pos] <= '9') || s[p.pos] == '_') {
                if s[p.pos] != '_' { clean.push(s[p.pos]); }
                p.pos++;
            }
            if clean.len == eb { return DapExprVal {}, false; }
        }
        if clean.len == 0 || p.pos == b { return DapExprVal {}, false; }
        if is_float {
            let dv, ok = parse_flt(clean[..]);
            if !ok { return DapExprVal {}, false; }
            return DapExprVal { kind: DAP_EV_FLOAT, fv: dv, type_name: dap_eadd("f64") }, true;
        }
        let uv, ok = parse_uint(clean[..], 10);
        if !ok { return DapExprVal {}, false; }
        if uv <= DAP_INT64_MAX_U {
            return DapExprVal { kind: DAP_EV_INT, iv: uv as! i64, type_name: dap_eadd("i64") }, true;
        }
        return DapExprVal { kind: DAP_EV_UINT, uv: uv, type_name: dap_eadd("u64") }, true;
    }
    if dap_wp_is_id0(s[p.pos]) {
        let b = p.pos;
        while p.pos < s.len && (dap_wp_is_id(s[p.pos]) || (s[p.pos] == ':' && p.pos + 1 < s.len && s[p.pos + 1] == ':')) {
            p.pos += if s[p.pos] == ':' { 2 } else { 1 };
        }
        let root_name = s[b..p.pos];
        if !eval { return DapExprVal {}, true; }
        var addr: u64 = 0;
        var type_id = DapSpan {};
        var direct_pointee = false;
        var found = false;
        let fi_idx = dap_find_frame_idx(p.frame_id);
        if fi_idx >= 0 {
            var active: i64[>..<] = [];
            dap_active_locals_for_frame(fi_idx, active);
            for i in active.len {
                let lidx = active[i];
                if dap_mstr(g_dap_locals[lidx].kname) == root_name {
                    let la, ok = dap_resolve_local_addr(p.frame_id, lidx);
                    if !ok { return DapExprVal {}, false; }
                    addr = la;
                    type_id = dap_eadd(dap_mstr(g_dap_locals[lidx].type_id));
                    direct_pointee = g_dap_locals[lidx].direct_pointee;
                    found = true;
                    break;
                }
            }
        }
        if !found {
            for i in g_dap_globals.len {
                let g = g_dap_globals[i];
                if dap_mstr(g.kname) == root_name {
                    let ga = dap_resolve_global_addr(p.frame_id, dap_mstr(g.cname), dap_mstr(g.storage));
                    if ga == 0 { return DapExprVal {}, false; }
                    addr = ga;
                    type_id = dap_eadd(dap_mstr(g.type_id));
                    found = true;
                    break;
                }
            }
        }
        if found {
            return DapExprVal {
                kind:           DAP_EV_REFPLACE,
                addr:           addr,
                type_id:        type_id,
                inline_bytes:   false,
                direct_pointee: direct_pointee,
            }, true;
        }
        dap_wp_skip_ws(p, s);
        if p.pos < s.len && s[p.pos] == '.' && p.pos + 1 < s.len && dap_wp_is_id0(s[p.pos + 1]) {
            p.pos++;
            let vb = p.pos;
            while p.pos < s.len && dap_wp_is_id(s[p.pos]) { p.pos++; }
            return DapExprVal {
                kind:         DAP_EV_ENUMTAG,
                enum_name:    dap_eadd(root_name),
                variant_name: dap_eadd(s[vb..p.pos]),
            }, true;
        }
        return DapExprVal {}, false;
    }
    return DapExprVal {}, false;
}

recursive fn dap_wp_parse_postfix(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_primary(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        dap_wp_skip_ws(p, s);
        if p.pos >= s.len { break; }
        if s[p.pos] == '.' {
            p.pos++;
            let b = p.pos;
            while p.pos < s.len && dap_wp_is_id(s[p.pos]) { p.pos++; }
            if p.pos == b { return DapExprVal {}, false; }
            let member = s[b..p.pos];
            if !eval { continue; }
            if out.kind != DAP_EV_REFPLACE { return DapExprVal {}, false; }
            if !dap_auto_deref_place(p.frame_id, out) || !dap_ensure_bytes_ptr_place(out) {
                return DapExprVal {}, false;
            }
            let tidx = dap_map_find_type(dap_estr(out.type_id));
            if tidx < 0 { return DapExprVal {}, false; }
            let t = g_dap_types[tidx];
            if member == "len" {
                let am = dap_read_array_meta(out);
                if !am.ok || am.len < 0 { return DapExprVal {}, false; }
                out = DapExprVal { kind: DAP_EV_INT, iv: am.len, type_name: dap_eadd("i64") };
                continue;
            }
            let kind = dap_mstr(t.kind);
            if kind == "struct" {
                var hit = false;
                var cur = out.addr;
                for i in t.fields_len {
                    let f = g_dap_fields[t.fields_off + i];
                    if t.bytes { cur += f.pad_before as u64; }
                    let faddr = if t.bytes { cur } else { out.addr + (f.offset as u64) };
                    if dap_mstr(f.name) == member {
                        if t.root && f.root_ref {
                            let ptr, pok = dap_read_ptr(faddr);
                            if !pok || ptr == 0 { return DapExprVal {}, false; }
                            out.addr = ptr;
                            let ft_idx = dap_map_find_type(dap_mstr(f.type_id));
                            out.inline_bytes = ft_idx >= 0 && g_dap_types[ft_idx].bytes;
                        } else {
                            out.addr = faddr;
                            out.inline_bytes = t.bytes;
                        }
                        out.type_id = dap_eadd(dap_mstr(f.type_id));
                        out.direct_pointee = false;
                        hit = true;
                        break;
                    }
                    if t.bytes {
                        let fv = dap_decode_value(p.frame_id, cur, dap_mstr(f.type_id), true, 1, false);
                        if fv.bytes_consumed <= 0 { return DapExprVal {}, false; }
                        cur += fv.bytes_consumed as u64;
                    }
                }
                if !hit { return DapExprVal {}, false; }
            } else if kind == "enum" {
                let tag, tok = dap_read_uint_le(out.addr, t.tag_size);
                if !tok { return DapExprVal {}, false; }
                var matched = -1;
                for i in t.variants_len {
                    if (g_dap_variants[t.variants_off + i].tag as! u64) == tag {
                        matched = t.variants_off + i;
                        break;
                    }
                }
                if matched < 0 { return DapExprVal {}, false; }
                let v = g_dap_variants[matched];
                var hit = false;
                let base = out.addr + (t.tag_size as u64);
                var cur = base;
                for i in v.fields_len {
                    let f = g_dap_fields[v.fields_off + i];
                    if t.bytes { cur += f.pad_before as u64; }
                    let faddr = if t.bytes { cur } else { base + (f.offset as u64) };
                    if dap_mstr(f.name) == member {
                        out.addr = faddr;
                        out.inline_bytes = t.bytes;
                        out.type_id = dap_eadd(dap_mstr(f.type_id));
                        out.direct_pointee = false;
                        hit = true;
                        break;
                    }
                    if t.bytes {
                        let fv = dap_decode_value(p.frame_id, cur, dap_mstr(f.type_id), true, 1, false);
                        if fv.bytes_consumed <= 0 { return DapExprVal {}, false; }
                        cur += fv.bytes_consumed as u64;
                    }
                }
                if !hit { return DapExprVal {}, false; }
            } else {
                return DapExprVal {}, false;
            }
        } else if s[p.pos] == '[' {
            p.pos++;
            let idx_val, iok = dap_wp_parse_expr(p, s, eval);
            if !iok { return DapExprVal {}, false; }
            dap_wp_skip_ws(p, s);
            if p.pos >= s.len || s[p.pos] != ']' { return DapExprVal {}, false; }
            p.pos++;
            if !eval { continue; }
            let im, mok = dap_materialize_expr_val(p.frame_id, idx_val);
            if !mok { return DapExprVal {}, false; }
            var idx: i64 = -1;
            if im.kind == DAP_EV_INT { idx = im.iv; }
            else if im.kind == DAP_EV_UINT && im.uv <= DAP_INT64_MAX_U { idx = im.uv as! i64; }
            else { return DapExprVal {}, false; }
            if out.kind != DAP_EV_REFPLACE { return DapExprVal {}, false; }
            if !dap_auto_deref_place(p.frame_id, out) || !dap_ensure_bytes_ptr_place(out) {
                return DapExprVal {}, false;
            }
            let am = dap_read_array_meta(out);
            if !am.ok || idx < 0 || idx >= am.len || am.data == 0 { return DapExprVal {}, false; }
            let at = g_dap_types[am.t_idx];
            if !at.elem_bytes && at.elem_size >= 0 {
                out.addr = am.data + ((idx * at.elem_size) as u64);
                out.inline_bytes = false;
            } else {
                var cur = am.data;
                for i in idx {
                    let ev = dap_decode_value(p.frame_id, cur, dap_mstr(at.elem), true, 1, false);
                    if ev.bytes_consumed <= 0 { return DapExprVal {}, false; }
                    cur += ev.bytes_consumed as u64;
                }
                out.addr = cur;
                out.inline_bytes = true;
            }
            out.type_id = dap_eadd(dap_mstr(at.elem));
            out.direct_pointee = false;
        } else {
            break;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_unary(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    dap_wp_skip_ws(p, s);
    if p.pos >= s.len { return DapExprVal {}, false; }
    let c = s[p.pos];
    if c == '-' || c == '+' || c == '!' || c == '~' || c == '*' {
        p.pos++;
        let sub, ok = dap_wp_parse_unary(p, s, eval);
        if !ok { return DapExprVal {}, false; }
        if !eval { return DapExprVal {}, true; }
        if c == '*' {
            if sub.kind != DAP_EV_REFPLACE { return DapExprVal {}, false; }
            let rt = dap_resolve_ref_place(p.frame_id, sub);
            if !rt.ok || rt.is_null { return DapExprVal {}, false; }
            return DapExprVal {
                kind:           DAP_EV_REFPLACE,
                addr:           rt.target_addr,
                type_id:        rt.target_type,
                inline_bytes:   rt.target_bytes,
                direct_pointee: false,
            }, true;
        }
        let m, mok = dap_materialize_expr_val(p.frame_id, sub);
        if !mok { return DapExprVal {}, false; }
        if c == '!' {
            if m.kind != DAP_EV_BOOL { return DapExprVal {}, false; }
            return DapExprVal { kind: DAP_EV_BOOL, bv: !m.bv, type_name: dap_eadd("bool") }, true;
        }
        if c == '~' {
            if m.kind == DAP_EV_INT {
                return DapExprVal { kind: DAP_EV_INT, iv: ~m.iv, type_name: dap_eadd("i64") }, true;
            }
            if m.kind == DAP_EV_UINT {
                return DapExprVal { kind: DAP_EV_UINT, uv: ~m.uv, type_name: dap_eadd("u64") }, true;
            }
            return DapExprVal {}, false;
        }
        if c == '+' {
            if !dap_is_num_kind(m.kind) { return DapExprVal {}, false; }
            return m, true;
        }
        if m.kind == DAP_EV_FLOAT {
            return DapExprVal { kind: DAP_EV_FLOAT, fv: -m.fv, type_name: dap_eadd("f64") }, true;
        }
        if m.kind == DAP_EV_INT {
            return DapExprVal { kind: DAP_EV_INT, iv: (0 - (m.iv as! u64)) as! i64, type_name: dap_eadd("i64") }, true;
        }
        if m.kind == DAP_EV_UINT {
            return DapExprVal { kind: DAP_EV_INT, iv: (0 - m.uv) as! i64, type_name: dap_eadd("i64") }, true;
        }
        return DapExprVal {}, false;
    }
    return dap_wp_parse_postfix(p, s, eval);
}

recursive fn dap_wp_parse_cast(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_unary(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    while dap_wp_match_kw(p, s, "as") {
        dap_wp_skip_ws(p, s);
        let b = p.pos;
        while p.pos < s.len && dap_wp_is_id(s[p.pos]) { p.pos++; }
        if p.pos == b { return DapExprVal {}, false; }
        let tn = s[b..p.pos];
        let known = tn == "i8" || tn == "i16" || tn == "i32" || tn == "i64" ||
            tn == "u8" || tn == "u16" || tn == "u32" || tn == "u64" ||
            tn == "f32" || tn == "f64" || tn == "bool";
        if !known { return DapExprVal {}, false; }
        if eval {
            let m, mok = dap_materialize_expr_val(p.frame_id, out);
            if !mok || (!dap_is_num_kind(m.kind) && m.kind != DAP_EV_BOOL) {
                return DapExprVal {}, false;
            }
            let dv = if m.kind == DAP_EV_BOOL {
                if m.bv { 1.0 } else { 0.0 }
            } else {
                dap_val_as_f64(m)
            };
            let iv = if m.kind == DAP_EV_FLOAT { m.fv as! i64 }
                else if m.kind == DAP_EV_UINT { m.uv as! i64 }
                else if m.kind == DAP_EV_BOOL { if m.bv { 1 } else { 0 } }
                else { m.iv };
            let uv = if m.kind == DAP_EV_FLOAT { m.fv as! u64 }
                else if m.kind == DAP_EV_INT { m.iv as! u64 }
                else if m.kind == DAP_EV_BOOL { if m.bv { 1 as u64 } else { 0 as u64 } }
                else { m.uv };
            let tspan = dap_eadd(tn);
            if tn == "i8" { out = DapExprVal { kind: DAP_EV_INT, iv: iv as! i8, type_name: tspan }; }
            else if tn == "i16" { out = DapExprVal { kind: DAP_EV_INT, iv: iv as! i16, type_name: tspan }; }
            else if tn == "i32" { out = DapExprVal { kind: DAP_EV_INT, iv: iv as! i32, type_name: tspan }; }
            else if tn == "i64" { out = DapExprVal { kind: DAP_EV_INT, iv: iv, type_name: tspan }; }
            else if tn == "u8" { out = DapExprVal { kind: DAP_EV_UINT, uv: uv as! u8, type_name: tspan }; }
            else if tn == "u16" { out = DapExprVal { kind: DAP_EV_UINT, uv: uv as! u16, type_name: tspan }; }
            else if tn == "u32" { out = DapExprVal { kind: DAP_EV_UINT, uv: uv as! u32, type_name: tspan }; }
            else if tn == "u64" { out = DapExprVal { kind: DAP_EV_UINT, uv: uv, type_name: tspan }; }
            else if tn == "f32" { out = DapExprVal { kind: DAP_EV_FLOAT, fv: dv as! f32, type_name: tspan }; }
            else if tn == "f64" { out = DapExprVal { kind: DAP_EV_FLOAT, fv: dv, type_name: tspan }; }
            else {
                let bv = if m.kind == DAP_EV_FLOAT { m.fv != 0.0 } else { uv != 0 };
                out = DapExprVal { kind: DAP_EV_BOOL, bv: bv, type_name: tspan };
            }
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_mul(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_cast(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        var op: u8 = 0;
        if dap_wp_match_op(p, s, "*") { op = '*'; }
        else if dap_wp_match_op(p, s, "/") { op = '/'; }
        else if dap_wp_match_op(p, s, "%") { op = '%'; }
        else { break; }
        let rhs, rok = dap_wp_parse_cast(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let nv, aok = dap_wp_apply_arith_op(p.frame_id, op, out, rhs);
            if !aok { return DapExprVal {}, false; }
            out = nv;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_add(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_mul(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        var op: u8 = 0;
        if dap_wp_match_op(p, s, "+") { op = '+'; }
        else if dap_wp_match_op(p, s, "-") { op = '-'; }
        else { break; }
        let rhs, rok = dap_wp_parse_mul(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let nv, aok = dap_wp_apply_arith_op(p.frame_id, op, out, rhs);
            if !aok { return DapExprVal {}, false; }
            out = nv;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_shift(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_add(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        var op: u8 = 0;
        if dap_wp_match_op(p, s, "<<") { op = '<'; }
        else if dap_wp_match_op(p, s, ">>") { op = '>'; }
        else { break; }
        let rhs, rok = dap_wp_parse_add(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let nv, aok = dap_wp_apply_int_bin_op(p.frame_id, op, out, rhs);
            if !aok { return DapExprVal {}, false; }
            out = nv;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_rel(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_shift(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        var op: i64 = 0;
        if dap_wp_match_op(p, s, "<=") { op = 2; }
        else if dap_wp_match_op(p, s, ">=") { op = 4; }
        else {
            dap_wp_skip_ws(p, s);
            if p.pos < s.len && s[p.pos] == '<' && (p.pos + 1 >= s.len || s[p.pos + 1] != '<') {
                p.pos++;
                op = 1;
            } else if p.pos < s.len && s[p.pos] == '>' && (p.pos + 1 >= s.len || s[p.pos + 1] != '>') {
                p.pos++;
                op = 3;
            } else {
                break;
            }
        }
        let rhs, rok = dap_wp_parse_shift(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let lm, lok = dap_materialize_expr_val(p.frame_id, out);
            let rm, mok = dap_materialize_expr_val(p.frame_id, rhs);
            if !lok || !mok { return DapExprVal {}, false; }
            var res = false;
            if lm.kind == DAP_EV_STR && rm.kind == DAP_EV_STR {
                let c = dap_str_cmp(dap_estr(lm.sv), dap_estr(rm.sv));
                res = if op == 1 { c < 0 } else if op == 2 { c <= 0 } else if op == 3 { c > 0 } else { c >= 0 };
            } else if dap_is_num_kind(lm.kind) && dap_is_num_kind(rm.kind) {
                if lm.kind == DAP_EV_FLOAT || rm.kind == DAP_EV_FLOAT {
                    let da = dap_val_as_f64(lm);
                    let db = dap_val_as_f64(rm);
                    res = if op == 1 { da < db } else if op == 2 { da <= db } else if op == 3 { da > db } else { da >= db };
                } else {
                    let c, cok = dap_compare_int(lm, rm);
                    if !cok { return DapExprVal {}, false; }
                    res = if op == 1 { c < 0 } else if op == 2 { c <= 0 } else if op == 3 { c > 0 } else { c >= 0 };
                }
            } else {
                return DapExprVal {}, false;
            }
            out = DapExprVal { kind: DAP_EV_BOOL, bv: res, type_name: dap_eadd("bool") };
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_eq(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_rel(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        var is_eq = false;
        if dap_wp_match_op(p, s, "==") { is_eq = true; }
        else if dap_wp_match_op(p, s, "!=") { is_eq = false; }
        else { break; }
        let rhs, rok = dap_wp_parse_rel(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let eq, eok = dap_wp_eval_equality(p.frame_id, out, rhs);
            if !eok { return DapExprVal {}, false; }
            out = DapExprVal { kind: DAP_EV_BOOL, bv: if is_eq { eq } else { !eq }, type_name: dap_eadd("bool") };
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_bit_and(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_eq(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        dap_wp_skip_ws(p, s);
        if p.pos >= s.len || s[p.pos] != '&' || (p.pos + 1 < s.len && s[p.pos + 1] == '&') { break; }
        p.pos++;
        let rhs, rok = dap_wp_parse_eq(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let nv, aok = dap_wp_apply_int_bin_op(p.frame_id, '&', out, rhs);
            if !aok { return DapExprVal {}, false; }
            out = nv;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_bit_xor(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_bit_and(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    while dap_wp_match_op(p, s, "^") {
        let rhs, rok = dap_wp_parse_bit_and(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let nv, aok = dap_wp_apply_int_bin_op(p.frame_id, '^', out, rhs);
            if !aok { return DapExprVal {}, false; }
            out = nv;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_bit_or(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_bit_xor(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    loop {
        dap_wp_skip_ws(p, s);
        if p.pos >= s.len || s[p.pos] != '|' || (p.pos + 1 < s.len && s[p.pos + 1] == '|') { break; }
        p.pos++;
        let rhs, rok = dap_wp_parse_bit_xor(p, s, eval);
        if !rok { return DapExprVal {}, false; }
        if eval {
            let nv, aok = dap_wp_apply_int_bin_op(p.frame_id, '|', out, rhs);
            if !aok { return DapExprVal {}, false; }
            out = nv;
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_and(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_bit_or(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    while dap_wp_match_op(p, s, "&&") {
        var lhs_b = false;
        var eval_rhs = eval;
        if eval {
            let lm, lok = dap_materialize_expr_val(p.frame_id, out);
            if !lok || lm.kind != DAP_EV_BOOL { return DapExprVal {}, false; }
            lhs_b = lm.bv;
            if !lhs_b { eval_rhs = false; }
        }
        let rhs, rok = dap_wp_parse_bit_or(p, s, eval_rhs);
        if !rok { return DapExprVal {}, false; }
        if eval {
            var res = false;
            if lhs_b {
                let rm, mok = dap_materialize_expr_val(p.frame_id, rhs);
                if !mok || rm.kind != DAP_EV_BOOL { return DapExprVal {}, false; }
                res = rm.bv;
            }
            out = DapExprVal { kind: DAP_EV_BOOL, bv: res, type_name: dap_eadd("bool") };
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_or(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    var out, ok = dap_wp_parse_and(p, s, eval);
    if !ok { return DapExprVal {}, false; }
    while dap_wp_match_op(p, s, "||") {
        var lhs_b = false;
        var eval_rhs = eval;
        if eval {
            let lm, lok = dap_materialize_expr_val(p.frame_id, out);
            if !lok || lm.kind != DAP_EV_BOOL { return DapExprVal {}, false; }
            lhs_b = lm.bv;
            if lhs_b { eval_rhs = false; }
        }
        let rhs, rok = dap_wp_parse_and(p, s, eval_rhs);
        if !rok { return DapExprVal {}, false; }
        if eval {
            var res = lhs_b;
            if !lhs_b {
                let rm, mok = dap_materialize_expr_val(p.frame_id, rhs);
                if !mok || rm.kind != DAP_EV_BOOL { return DapExprVal {}, false; }
                res = rm.bv;
            }
            out = DapExprVal { kind: DAP_EV_BOOL, bv: res, type_name: dap_eadd("bool") };
        }
    }
    return out, true;
}

recursive fn dap_wp_parse_expr(p: DapWatchParser&, s: const u8[:], eval: bool) -> DapExprVal, bool {
    p.depth++;
    if p.depth > 64 { p.depth--; return DapExprVal {}, false; }
    let out, ok = dap_wp_parse_or(p, s, eval);
    p.depth--;
    return out, ok;
}

fn dap_eval_k_watch(frame_id: i64, expr: const u8[:]) -> DapDecodedVal, bool {
    g_dap_eval_strs.clear();
    var trimmed: u8[>..] = [];
    sh_update_trim(expr, trimmed);
    if trimmed.len == 0 { return DapDecodedVal {}, false; }
    var parser = DapWatchParser { frame_id: frame_id, pos: 0, depth: 0 };
    let val, ok = dap_wp_parse_expr(parser, trimmed[..], true);
    if !ok { return DapDecodedVal {}, false; }
    dap_wp_skip_ws(parser, trimmed[..]);
    if parser.pos != trimmed.len { return DapDecodedVal {}, false; }

    var out = DapDecodedVal {};
    if val.kind == DAP_EV_REFPLACE {
        let tid = dap_estr(val.type_id);
        if val.direct_pointee {
            let tit = dap_map_find_type(tid);
            if tit >= 0 && dap_mstr(g_dap_types[tit].kind) == "ref" {
                let t = g_dap_types[tit];
                let inner = dap_decode_value(frame_id, val.addr, dap_mstr(t.target), false, 0, true);
                if t.optional {
                    out.text = inner.text;
                } else {
                    var s: u8[>..] = [];
                    s.push('&');
                    s.append(dap_dstr(inner.text));
                    out.text = dap_dadd(s[..]);
                }
                out.type_name = dap_dadd(dap_mstr(t.kname));
                out.child_ref = inner.child_ref;
                out.named_vars = inner.named_vars;
                out.indexed_vars = inner.indexed_vars;
                out.bytes_consumed = inner.bytes_consumed;
                return out, true;
            }
        }
        return dap_decode_value(frame_id, val.addr, tid, val.inline_bytes, 0, true), true;
    }
    if val.kind == DAP_EV_INT {
        var s: u8[>..] = [];
        format(s, val.iv);
        out.text = dap_dadd(s[..]);
        let tn = dap_estr(val.type_name);
        out.type_name = dap_dadd(if tn.len > 0 { tn } else { "i64" });
        return out, true;
    }
    if val.kind == DAP_EV_UINT {
        var s: u8[>..] = [];
        format(s, val.uv);
        out.text = dap_dadd(s[..]);
        let tn = dap_estr(val.type_name);
        out.type_name = dap_dadd(if tn.len > 0 { tn } else { "u64" });
        return out, true;
    }
    if val.kind == DAP_EV_FLOAT {
        var s: u8[>..] = [];
        dap_fmt_f64_g(s, val.fv);
        out.text = dap_dadd(s[..]);
        let tn = dap_estr(val.type_name);
        out.type_name = dap_dadd(if tn.len > 0 { tn } else { "f64" });
        return out, true;
    }
    if val.kind == DAP_EV_BOOL {
        out.text = dap_dadd(if val.bv { "true" } else { "false" });
        out.type_name = dap_dadd("bool");
        return out, true;
    }
    if val.kind == DAP_EV_STR {
        let sv = dap_estr(val.sv);
        var s: u8[>..] = [];
        dap_format_quoted_bytes(s, sv, sv.len, false);
        out.text = dap_dadd(s[..]);
        let tn = dap_estr(val.type_name);
        out.type_name = dap_dadd(if tn.len > 0 { tn } else { "const u8[:]" });
        return out, true;
    }
    if val.kind == DAP_EV_NULL {
        out.text = dap_dadd("null");
        out.type_name = dap_dadd("null");
        return out, true;
    }
    return DapDecodedVal {}, false;
}

// Rewrites K local/global names into C names before forwarding fallback expressions to lldb-dap.
fn dap_rewrite_expr_for_lldb(frame_id: i64, expr: const u8[:], out: u8[>..]&) {
    var active: i64[>..<] = [];
    let fi_idx = dap_find_frame_idx(frame_id);
    if fi_idx >= 0 { dap_active_locals_for_frame(fi_idx, active); }
    var i = 0;
    while i < expr.len {
        if dap_wp_is_id0(expr[i]) {
            let b = i;
            while i < expr.len && dap_wp_is_id(expr[i]) { i++; }
            let tok = expr[b..i];
            let after_dot = b > 0 && (expr[b - 1] == '.' || (expr[b - 1] == '>' && b > 1 && expr[b - 2] == '-'));
            var replaced = false;
            if !after_dot {
                for j in active.len {
                    let loc = g_dap_locals[active[j]];
                    if dap_mstr(loc.kname) == tok && loc.cname.len > 0 {
                        if loc.indirect {
                            out.append("(*");
                            out.append(dap_mstr(loc.cname));
                            out.push(')');
                        } else {
                            out.append(dap_mstr(loc.cname));
                        }
                        replaced = true;
                        break;
                    }
                }
                if !replaced {
                    for j in g_dap_globals.len {
                        let g = g_dap_globals[j];
                        if dap_mstr(g.kname) == tok {
                            if dap_mstr(g.storage) == "global_block" {
                                out.append("k_globals_main.");
                            }
                            out.append(dap_mstr(g.cname));
                            replaced = true;
                            break;
                        }
                    }
                }
            }
            if !replaced { out.append(tok); }
        } else {
            out.push(expr[i]);
            i++;
        }
    }
}
