// Pure-K self-hosted compiler — expansion name binding (`expansion_bind.h`)
// and post-parse type name resolution (`resolve.h`).
//
// Performance design:
// - Single flat open-addressing hash table (`g_res_sym_tbl`) indexes all
//   structs, enums, and aliases by (ns, name) in O(1) with zero heap trees.
// - Error deduplication and unknown-type synthesis index flat arrays directly
//   by `AstType.detail_id` (O(1) array hit vs C++ std::set/std::map).
// - Alias cycle detection uses a flat byte array indexed by `alias_id`.
// - Recursive walks obey K §7.8 zero-stack-allocation discipline via globals.

import strutil;
import .token;
import .ast;

// ============================================================================
// Part 1: Expansion Name Binding (matching src/expansion_bind.h)
// ============================================================================

struct EbEntry {
    name:        AstSpan = AstSpan {},
    id:          i32     = 0,
    is_accessor: bool    = false,
    is_type:     bool    = false,
}

var g_eb_stack: EbEntry[>..<] = [];
var g_eb_next:  i32           = 0;

fn eb_find(name: AstSpan, type_only: bool) -> i32, bool {
    var i = g_eb_stack.len - 1;
    while i >= 0 {
        let e = g_eb_stack[i];
        if (!type_only || e.is_type) && ast_span_eq(e.name, name) {
            return e.id, e.is_accessor;
        }
        i -= 1;
    }
    return 0, false;
}

fn eb_hide(name: AstSpan, is_type: bool) {
    if name.len == 0 { return; }
    g_eb_stack.push(EbEntry {
        name:        name,
        id:          0,
        is_accessor: false,
        is_type:     is_type,
    });
}

fn eb_hide_str(name: const u8[:], is_type: bool) {
    let sp = ast_text_add(name);
    g_eb_stack.push(EbEntry {
        name:        sp,
        id:          0,
        is_accessor: false,
        is_type:     is_type,
    });
}

fn eb_pop_to(base: i64) {
    if g_eb_stack.len > base {
        g_eb_stack.pop_n(g_eb_stack.len - base);
    }
}

recursive fn eb_walk_type(tid: u32) {
    if tid == NO_ID { return; }
    let k = g_ast_types[tid as i64].kind;
    if k == TY_UNRESOLVED || k == TY_GENERIC {
        let nm = g_ast_types[tid as i64].name;
        let id, _ = eb_find(nm, true);
        if id != 0 {
            g_ast_types[tid as i64].kind = TY_GENERIC;
            g_ast_types[tid as i64].ebind = id;
        }
        let aoff = g_ast_types[tid as i64].args_off;
        let alen = g_ast_types[tid as i64].args_len;
        var i: u32 = 0;
        while i < alen {
            eb_walk_type(g_ast_type_ids[(aoff + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == TY_ARRAY {
        eb_walk_type(g_ast_types[tid as i64].sub);
        eb_walk_node(g_ast_types[tid as i64].size_expr);
        return;
    }
    if k == TY_SLICE || k == TY_REF || k == TY_VARIANT {
        eb_walk_type(g_ast_types[tid as i64].sub);
        return;
    }
    if k == TY_FN || k == TY_CALLABLE {
        let aoff = g_ast_types[tid as i64].args_off;
        let alen = g_ast_types[tid as i64].args_len;
        var i: u32 = 0;
        while i < alen {
            eb_walk_type(g_ast_type_ids[(aoff + i) as i64]);
            i += 1;
        }
        let roff = g_ast_types[tid as i64].rets_off;
        let rlen = g_ast_types[tid as i64].rets_len;
        i = 0;
        while i < rlen {
            eb_walk_type(g_ast_type_ids[(roff + i) as i64]);
            i += 1;
        }
        if k == TY_CALLABLE {
            eb_walk_node(g_ast_types[tid as i64].size_expr);
        }
        return;
    }
    if k == TY_TASK {
        let roff = g_ast_types[tid as i64].rets_off;
        let rlen = g_ast_types[tid as i64].rets_len;
        var i: u32 = 0;
        while i < rlen {
            eb_walk_type(g_ast_type_ids[(roff + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == TY_STRUCT || k == TY_ENUM {
        let aoff = g_ast_types[tid as i64].args_off;
        let alen = g_ast_types[tid as i64].args_len;
        var i: u32 = 0;
        while i < alen {
            eb_walk_type(g_ast_type_ids[(aoff + i) as i64]);
            i += 1;
        }
    }
}

recursive fn eb_walk_inits(ioff: u32, ilen: u32) {
    var i: u32 = 0;
    while i < ilen {
        let idx = (ioff + i) as i64;
        let nm = g_ast_inits[idx].name;
        if nm.len > 0 {
            let id, is_acc = eb_find(nm, false);
            if is_acc { g_ast_inits[idx].ebind = id; }
        }
        eb_walk_node(g_ast_inits[idx].val);
        i += 1;
    }
}

recursive fn eb_walk_arms(aoff: u32, alen: u32) {
    var i: u32 = 0;
    while i < alen {
        let arm = g_ast_arms[(aoff + i) as i64];
        if arm.expansion != NO_ID {
            eb_walk_node(arm.expansion);
        } else {
            var j: u32 = 0;
            while j < arm.items_len {
                let pi = g_ast_patitems[(arm.items_off + j) as i64];
                eb_walk_node(pi.lo);
                eb_walk_node(pi.hi);
                j += 1;
            }
            let base = g_eb_stack.len;
            eb_hide(arm.binder, false);
            eb_walk_node(arm.body);
            eb_pop_to(base);
        }
        i += 1;
    }
}

recursive fn eb_walk_fn(fn_id: u32) {
    if fn_id == NO_ID { return; }
    let base = g_eb_stack.len;
    let sf = g_ast_fns[fn_id as i64];
    eb_hide(sf.name, false);
    var i: u32 = 0;
    while i < sf.generics_len {
        eb_hide(g_ast_gparams[(sf.generics_off + i) as i64].name, true);
        i += 1;
    }
    i = 0;
    while i < sf.generics_len {
        eb_walk_type(g_ast_gparams[(sf.generics_off + i) as i64].bound);
        i += 1;
    }
    i = 0;
    while i < sf.params_len {
        eb_hide(g_ast_params[(sf.params_off + i) as i64].name, false);
        i += 1;
    }
    i = 0;
    while i < sf.params_len {
        let pm = g_ast_params[(sf.params_off + i) as i64];
        eb_walk_type(pm.type_id);
        eb_walk_node(pm.default_val);
        i += 1;
    }
    i = 0;
    while i < sf.rets_len {
        eb_walk_type(g_ast_type_ids[(sf.rets_off + i) as i64]);
        i += 1;
    }
    if sf.closure_body != NO_ID {
        eb_walk_node(sf.closure_body);
    } else {
        eb_walk_node(sf.body);
    }
    eb_pop_to(base);
}

recursive fn eb_walk_node(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;

    if k == NK_CONSTFOR {
        let cf_idx = n.b as i64;
        let cf = g_ast_cfs[cf_idx];
        var i: u32 = 0;
        while i < cf.types_len {
            eb_walk_type(g_ast_type_ids[(cf.types_off + i) as i64]);
            i += 1;
        }
        i = 0;
        while i < cf.constants_len {
            eb_walk_node(g_ast_node_ids[(cf.constants_off + i) as i64]);
            i += 1;
        }
        let base = g_eb_stack.len;
        let boff = g_ast_cf_bindings.len as u32;
        let field_source = (n.op == ES_FIELDS) ||
                           (n.op == ES_DECORATED && (n.flags & NF_FLAG1) == 0);
        i = 0;
        while i < cf.names_len {
            g_eb_next += 1;
            let bid = g_eb_next;
            g_ast_cf_bindings.push(bid);
            g_eb_stack.push(EbEntry {
                name:        g_ast_spans[(cf.names_off + i) as i64],
                id:          bid,
                is_accessor: field_source && i == 1,
                is_type:     true,
            });
            i += 1;
        }
        g_ast_cfs[cf_idx].bindings_off = boff;
        g_ast_cfs[cf_idx].bindings_len = cf.names_len;
        eb_walk_node(cf.body);
        eb_walk_inits(cf.inits_off, cf.inits_len);
        eb_walk_arms(cf.arms_off, cf.arms_len);
        eb_pop_to(base);
        return;
    }
    if k == NK_CONSTIF {
        var i: u32 = 0;
        while i < n.b {
            let br = g_ast_cibr[(n.a + i) as i64];
            eb_walk_node(br.cond);
            eb_walk_node(br.body);
            eb_walk_inits(br.inits_off, br.inits_len);
            eb_walk_arms(br.arms_off, br.arms_len);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTQUERY {
        if n.op == Q_HAS_DEFAULT {
            let id, is_acc = eb_find(n.text, false);
            if is_acc { g_ast_nodes[nid as i64].ebind = id; }
        } else {
            eb_walk_type(n.a);
            eb_walk_type(n.b);
        }
        return;
    }
    if k == NK_BLOCK {
        let base = g_eb_stack.len;
        var i: u32 = 0;
        while i < n.b {
            let st = g_ast_node_ids[(n.a + i) as i64];
            eb_walk_node(st);
            let sk = g_ast_nodes[st as i64].kind;
            if sk == NK_VARDECL {
                let vdd = g_ast_vardecls[g_ast_nodes[st as i64].b as i64];
                var j: u32 = 0;
                while j < vdd.names_len {
                    eb_hide(g_ast_spans[(vdd.names_off + j) as i64], false);
                    j += 1;
                }
            } else if sk == NK_FNDECL {
                let fid = g_ast_nodes[st as i64].a;
                eb_hide(g_ast_fns[fid as i64].name, false);
            }
            i += 1;
        }
        eb_walk_node(n.c);
        eb_pop_to(base);
        return;
    }
    if k == NK_FNDECL {
        eb_walk_fn(n.a);
        return;
    }
    if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        let base = g_eb_stack.len;
        if (n.flags & NF_FLAG0) == 0 {
            eb_hide_str("it", false);
        }
        var i: u32 = 0;
        while i < fv.params_len {
            eb_hide(g_ast_params[(fv.params_off + i) as i64].name, false);
            i += 1;
        }
        i = 0;
        while i < fv.params_len {
            eb_walk_type(g_ast_params[(fv.params_off + i) as i64].type_id);
            i += 1;
        }
        eb_walk_node(fv.body);
        eb_pop_to(base);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        eb_walk_type(fd.var_type);
        eb_walk_type(fd.idx_type);
        eb_walk_node(fd.iter);
        let base = g_eb_stack.len;
        eb_hide(fd.var_name, false);
        eb_hide(fd.idx_name, false);
        eb_walk_node(fd.body);
        eb_pop_to(base);
        return;
    }
    if k == NK_MATCHEXPR {
        eb_walk_node(n.a);
        eb_walk_arms(n.b, n.c);
        return;
    }
    if k == NK_IDENT {
        let id, _ = eb_find(n.text, false);
        g_ast_nodes[nid as i64].ebind = id;
        return;
    }
    if k == NK_DOT {
        let id, is_acc = eb_find(n.text, false);
        if is_acc { g_ast_nodes[nid as i64].ebind = id; }
        eb_walk_type(n.c);
        eb_walk_node(n.a);
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        eb_walk_type(sd.type_id);
        let is_closure = sd.type_id != NO_ID &&
                         g_ast_types[sd.type_id as i64].kind == TY_STRUCT &&
                         g_ast_structs[g_ast_types[sd.type_id as i64].sub as i64].closure_fn != NO_ID;
        if is_closure {
            var i: u32 = 0;
            while i < sd.inits_len {
                eb_walk_node(g_ast_inits[(sd.inits_off + i) as i64].val);
                i += 1;
            }
        } else {
            eb_walk_inits(sd.inits_off, sd.inits_len);
        }
        eb_walk_node(sd.spread);
        return;
    }
    if k == NK_VARDECL {
        let vdd = g_ast_vardecls[n.b as i64];
        eb_walk_type(vdd.type_id);
        var i: u32 = 0;
        while i < vdd.inits_len {
            eb_walk_node(g_ast_node_ids[(vdd.inits_off + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.tyargs_len {
            eb_walk_type(g_ast_type_ids[(cd.tyargs_off + i) as i64]);
            i += 1;
        }
        if cd.async_block_fn != NO_ID {
            eb_walk_fn(cd.async_block_fn);
        }
        eb_walk_node(n.a);
        i = 0;
        while i < cd.args_len {
            eb_walk_node(g_ast_node_ids[(cd.args_off + i) as i64]);
            i += 1;
        }
        eb_walk_node(cd.trailing);
        return;
    }
    if k == NK_ASCAST {
        eb_walk_type(n.b);
        eb_walk_node(n.a);
        return;
    }
    if k == NK_STRUCTDECL {
        let st = g_ast_structs[n.a as i64];
        var i: u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            eb_walk_type(f.type_id);
            eb_walk_node(f.default_val);
            i += 1;
        }
        return;
    }
    if k == NK_ENUMDECL {
        let en = g_ast_enums[n.a as i64];
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            var fi: u32 = 0;
            while fi < v.fields_len {
                let f = g_ast_fields[(v.fields_off + fi) as i64];
                eb_walk_type(f.type_id);
                eb_walk_node(f.default_val);
                fi += 1;
            }
            vi += 1;
        }
        return;
    }
    if k == NK_ALIASDECL {
        eb_walk_type(g_ast_aliases[n.a as i64].type_id);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            eb_walk_node(n.c);
        } else if (n.flags & NF_FLAG0) != 0 {
            eb_walk_node(n.a);
            eb_walk_node(n.b);
        } else {
            var i: u32 = 0;
            while i < n.b {
                eb_walk_node(g_ast_node_ids[(n.a + i) as i64]);
                i += 1;
            }
        }
        return;
    }
    if k == NK_UNARY || k == NK_EARLYBLOCK || k == NK_LOOPEXPR || k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC {
        eb_walk_node(n.a);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN || k == NK_PROVE_BY {
        eb_walk_node(n.a);
        eb_walk_node(n.b);
        return;
    }
    if k == NK_REVEAL || k == NK_BROADCAST_USE || k == NK_TRY_PROP || k == NK_FAIL || k == NK_PROVIDE {
        eb_walk_node(n.a);
        return;
    }
    if k == NK_CATCH {
        eb_walk_node(n.a);
        eb_walk_node(n.b);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR || k == NK_QUANT {
        eb_walk_node(n.a);
        eb_walk_node(n.b);
        eb_walk_node(n.c);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            eb_walk_node(g_ast_node_ids[(n.a + i) as i64]);
            i += 1;
        }
    }
}

fn comp_bind_expansion_names() {
    g_eb_stack.clear();
    g_eb_next = 0;
    var i: i64 = 0;
    while i < g_ast_topdecls.len {
        eb_walk_node(g_ast_topdecls[i]);
        i += 1;
    }
    i = 0;
    while i < g_ast_structs.len {
        let w = g_ast_structs[i].deco_wrapper;
        if w != NO_ID { eb_walk_fn(w); }
        i += 1;
    }
    i = 0;
    while i < g_ast_fns.len {
        let f = g_ast_fns[i];
        if f.closure_body != NO_ID || (f.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) != 0 {
            eb_walk_fn(i as u32);
        }
        i += 1;
    }
}

// ============================================================================
// Part 2: Post-Parse Type Name Resolution (matching src/resolve.h)
// ============================================================================

const SYM_NONE:   u8 = 0;
const SYM_STRUCT: u8 = 1;
const SYM_ENUM:   u8 = 2;
const SYM_ALIAS:  u8 = 3;

struct ResSymSlot {
    ns:      AstSpan = AstSpan {},
    name:    AstSpan = AstSpan {},
    decl_id: u32     = NO_ID,
    kind:    u8      = SYM_NONE,
}

var g_res_sym_tbl:     ResSymSlot[>..<] = [];
var g_res_sym_mask:    u64              = 0;
var g_res_reported:    u8[>..<]         = [];
var g_res_unknowns:    u32[>..<]        = [];
var g_res_alias_state: u8[>..<]         = [];
var g_res_errs:        AstDiag[>..<]    = [];
var g_res_msg:         u8[>..<]         = [];

fn res_hash_pair(ns: const u8[:], name: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    var i: i64 = 0;
    while i < ns.len {
        h = (h ^ ns[i]) * 1099511628211;
        i += 1;
    }
    h = (h ^ 0xFF) * 1099511628211;
    i = 0;
    while i < name.len {
        h = (h ^ name[i]) * 1099511628211;
        i += 1;
    }
    return h;
}

fn res_sym_insert(ns: AstSpan, name: AstSpan, kind: u8, decl_id: u32) {
    var slot = (res_hash_pair(ast_str(ns), ast_str(name)) & g_res_sym_mask) as i64;
    while true {
        if g_res_sym_tbl[slot].kind == SYM_NONE {
            g_res_sym_tbl[slot] = ResSymSlot {
                ns:      ns,
                name:    name,
                decl_id: decl_id,
                kind:    kind,
            };
            return;
        }
        if ast_span_eq(g_res_sym_tbl[slot].ns, ns) && ast_span_eq(g_res_sym_tbl[slot].name, name) {
            return;
        }
        slot = ((slot as u64 + 1) & g_res_sym_mask) as i64;
    }
}

fn res_sym_probe(ns: const u8[:], name: const u8[:]) -> u8, u32 {
    if g_res_sym_tbl.len == 0 { return SYM_NONE, NO_ID; }
    var slot = (res_hash_pair(ns, name) & g_res_sym_mask) as i64;
    while true {
        let k = g_res_sym_tbl[slot].kind;
        if k == SYM_NONE { return SYM_NONE, NO_ID; }
        if sh_bytes_eq(ast_str(g_res_sym_tbl[slot].ns), ns) &&
           sh_bytes_eq(ast_str(g_res_sym_tbl[slot].name), name) {
            return k, g_res_sym_tbl[slot].decl_id;
        }
        slot = ((slot as u64 + 1) & g_res_sym_mask) as i64;
    }
    return SYM_NONE, NO_ID;
}

// Splits `name` on `"::"` matching src/ast.h SplitName(name, usens).
// Returns (leaf, resolved_ns, is_qualified).
fn res_split_name(name: const u8[:], usens: const u8[:]) -> const u8[:], const u8[:], bool {
    let pos = sh_find_sub(name, 0, "::");
    if pos < 0 {
        return name, usens, false;
    }
    return name[(pos + 2)..name.len], name[0..pos], true;
}

// Nearest-declaration type lookup matching Ast::LookupStruct/Enum/Alias.
fn res_lookup_type(name: const u8[:], usens: const u8[:]) -> u8, u32, bool {
    let leaf, ns, qual = res_split_name(name, usens);
    let k1, id1 = res_sym_probe(ns, leaf);
    if k1 != SYM_NONE { return k1, id1, qual; }
    if !qual && ns.len > 0 {
        let k2, id2 = res_sym_probe("", leaf);
        return k2, id2, qual;
    }
    return SYM_NONE, NO_ID, qual;
}

fn res_build_sym_table() {
    let total = g_ast_structs.len + g_ast_enums.len + g_ast_aliases.len;
    var cap: i64 = 32;
    while cap < total * 3 + 8 { cap = cap * 2; }
    g_res_sym_tbl.clear();
    var i: i64 = 0;
    while i < cap {
        g_res_sym_tbl.push(ResSymSlot {});
        i += 1;
    }
    g_res_sym_mask = (cap - 1) as u64;

    i = 0;
    while i < g_ast_structs.len {
        let st = g_ast_structs[i];
        if !st.is_unknown && st.closure_fn == NO_ID {
            res_sym_insert(st.ns, st.name, SYM_STRUCT, i as u32);
        }
        i += 1;
    }
    i = 0;
    while i < g_ast_enums.len {
        let en = g_ast_enums[i];
        res_sym_insert(en.ns, en.name, SYM_ENUM, i as u32);
        i += 1;
    }
    i = 0;
    while i < g_ast_aliases.len {
        let al = g_ast_aliases[i];
        res_sym_insert(al.ns, al.name, SYM_ALIAS, i as u32);
        i += 1;
    }
}

fn res_ensure_detail_cap(did: u32) {
    let need = (did as i64) + 1;
    while g_res_reported.len < need { g_res_reported.push(0); }
    while g_res_unknowns.len < need { g_res_unknowns.push(NO_ID); }
}

fn res_error_at(tid: u32, detail_id: u32, msg: const u8[:], wlen: u32) {
    res_ensure_detail_cap(detail_id);
    if g_res_reported[detail_id as i64] != 0 { return; }
    g_res_reported[detail_id as i64] = 1;
    let t = g_ast_types[tid as i64];
    var eline: u32 = 0;
    var ecol:  u32 = 0;
    if wlen > 0 && t.col > 0 {
        eline = t.line;
        ecol = t.col + wlen;
    }
    let sp = ast_text_add(msg);
    g_res_errs.push(AstDiag {
        msg:      sp,
        fileidx:  t.fileidx,
        line:     t.line,
        col:      t.col,
        end_line: eline,
        end_col:  ecol,
        is_warn:  false,
    });
}

fn res_make_unknown(tid: u32, detail_id: u32, name: const u8[:]) {
    res_ensure_detail_cap(detail_id);
    var st_id = g_res_unknowns[detail_id as i64];
    if st_id == NO_ID {
        let t = g_ast_types[tid as i64];
        let nm_sp = ast_text_add(name);
        st_id = g_ast_structs.len as u32;
        g_ast_structs.push(AstStruct {
            name:       nm_sp,
            qname:      nm_sp,
            line:       t.line,
            col:        t.col,
            end_line:   t.line,
            end_col:    t.col,
            fileidx:    t.fileidx,
            broken:     true,
            is_unknown: true,
        });
        g_res_unknowns[detail_id as i64] = st_id;
    }
    g_ast_types[tid as i64].kind = TY_STRUCT;
    g_ast_types[tid as i64].sub = st_id;
    g_ast_types[tid as i64].args_off = 0;
    g_ast_types[tid as i64].args_len = 0;
}

recursive fn res_unknown_in(tid: u32, goff: u32, glen: u32) {
    if tid == NO_ID { return; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_GENERIC {
        var i: u32 = 0;
        while i < t.args_len {
            res_unknown_in(g_ast_type_ids[(t.args_off + i) as i64], goff, glen);
            i += 1;
        }
        if t.ebind != 0 { return; }
        i = 0;
        while i < glen {
            if ast_span_eq(g_ast_gparams[(goff + i) as i64].name, t.name) { return; }
            i += 1;
        }
        g_res_msg.clear();
        g_res_msg.append("unknown type: ");
        g_res_msg.append(ast_str(t.name));
        res_error_at(tid, t.detail_id, g_res_msg[..], t.name.len);
        res_make_unknown(tid, t.detail_id, ast_str(t.name));
        return;
    }
    if k == TY_ARRAY || k == TY_REF || k == TY_SLICE || k == TY_VARIANT {
        res_unknown_in(t.sub, goff, glen);
        return;
    }
    if k == TY_STRUCT || k == TY_ENUM || k == TY_UNRESOLVED || k == TY_SPEC_SEQ || k == TY_SPEC_MAP {
        var i: u32 = 0;
        while i < t.args_len {
            res_unknown_in(g_ast_type_ids[(t.args_off + i) as i64], goff, glen);
            i += 1;
        }
        return;
    }
    if k == TY_FN || k == TY_CALLABLE {
        var i: u32 = 0;
        while i < t.args_len {
            res_unknown_in(g_ast_type_ids[(t.args_off + i) as i64], goff, glen);
            i += 1;
        }
        i = 0;
        while i < t.rets_len {
            res_unknown_in(g_ast_type_ids[(t.rets_off + i) as i64], goff, glen);
            i += 1;
        }
        return;
    }
    if k == TY_TASK {
        var i: u32 = 0;
        while i < t.rets_len {
            res_unknown_in(g_ast_type_ids[(t.rets_off + i) as i64], goff, glen);
            i += 1;
        }
    }
}

recursive fn res_check_aliases(tid: u32) {
    if tid == NO_ID { return; }
    let t = g_ast_types[tid as i64];
    let k = t.kind;
    if k == TY_UNRESOLVED {
        let sk, aid, _ = res_lookup_type(ast_str(t.name), ast_str(t.ns));
        if sk != SYM_ALIAS { return; }
        let st = g_res_alias_state[aid as i64];
        if st == 1 {
            g_res_msg.clear();
            g_res_msg.append("type alias cycle involving: ");
            g_res_msg.append(ast_str(t.name));
            res_error_at(tid, t.detail_id, g_res_msg[..], 0);
            res_make_unknown(tid, t.detail_id, ast_str(t.name));
            return;
        }
        if st == 2 { return; }
        g_res_alias_state[aid as i64] = 1;
        res_check_aliases(g_ast_aliases[aid as i64].type_id);
        g_res_alias_state[aid as i64] = 2;
        return;
    }
    if k == TY_ARRAY || k == TY_REF || k == TY_SLICE || k == TY_VARIANT {
        res_check_aliases(t.sub);
        return;
    }
    if k == TY_STRUCT || k == TY_ENUM {
        var i: u32 = 0;
        while i < t.args_len {
            res_check_aliases(g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == TY_FN || k == TY_CALLABLE {
        var i: u32 = 0;
        while i < t.args_len {
            res_check_aliases(g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
        i = 0;
        while i < t.rets_len {
            res_check_aliases(g_ast_type_ids[(t.rets_off + i) as i64]);
            i += 1;
        }
        return;
    }
    if k == TY_TASK {
        var i: u32 = 0;
        while i < t.rets_len {
            res_check_aliases(g_ast_type_ids[(t.rets_off + i) as i64]);
            i += 1;
        }
    }
}

fn res_diag_lt(a: AstDiag, b: AstDiag) -> bool {
    if a.fileidx != b.fileidx { return a.fileidx < b.fileidx; }
    if a.line != b.line { return a.line < b.line; }
    return a.col < b.col;
}

// Entry point: runs expansion binding + post-parse type name resolution.
// Appends any resolution diagnostics (sorted in source order) to `g_ast_diags`.
// Returns total diagnostic count (`g_ast_diags.len`).
fn comp_resolve_types() -> i64 {
    comp_bind_expansion_names();
    res_build_sym_table();

    g_res_reported.clear();
    g_res_unknowns.clear();
    g_res_errs.clear();
    let ntypes = g_ast_types.len;
    var i: i64 = 0;
    while i < ntypes {
        g_res_reported.push(0);
        g_res_unknowns.push(NO_ID);
        i += 1;
    }

    // 1. Classify every parsed TY_UNRESOLVED that is not an alias use.
    i = 0;
    while i < ntypes {
        if g_ast_types[i].kind != TY_UNRESOLVED {
            i += 1;
            continue;
        }
        let t = g_ast_types[i];
        let sk, did, qual = res_lookup_type(ast_str(t.name), ast_str(t.ns));
        if sk == SYM_STRUCT {
            if (t.flags & TYF_VARMODE) != 0 {
                g_res_msg.clear();
                g_res_msg.append("struct ");
                g_res_msg.append(ast_str(t.name));
                g_res_msg.append(" has no variable mode (.. applies to enums)");
                res_error_at(i as u32, t.detail_id, g_res_msg[..], 0);
            }
            g_ast_types[i].kind = TY_STRUCT;
            g_ast_types[i].sub = did;
        } else if sk == SYM_ENUM {
            g_ast_types[i].kind = TY_ENUM;
            g_ast_types[i].sub = did;
        } else if sk != SYM_ALIAS {
            if qual {
                g_res_msg.clear();
                g_res_msg.append("unknown type: ");
                g_res_msg.append(ast_str(t.name));
                res_error_at(i as u32, t.detail_id, g_res_msg[..], t.name.len);
                res_make_unknown(i as u32, t.detail_id, ast_str(t.name));
            } else if sh_bytes_eq(ast_str(t.name), "Seq") && (t.args_len == 0 || t.args_len == 1) {
                g_ast_types[i].kind = TY_SPEC_SEQ;
                if t.args_len == 1 {
                    g_ast_types[i].sub = g_ast_type_ids[t.args_off as i64];
                }
            } else if sh_bytes_eq(ast_str(t.name), "Map") && (t.args_len == 0 || t.args_len == 2) {
                g_ast_types[i].kind = TY_SPEC_MAP;
            } else {
                g_ast_types[i].kind = TY_GENERIC;
            }
        }
        i += 1;
    }

    // 2. Reject unknown type names inside struct, enum, and alias declarations.
    let orig_structs = g_ast_structs.len;
    i = 0;
    while i < orig_structs {
        let st = g_ast_structs[i];
        if !st.is_unknown && st.closure_fn == NO_ID {
            var fi: u32 = 0;
            while fi < st.fields_len {
                res_unknown_in(g_ast_fields[(st.fields_off + fi) as i64].type_id,
                               st.generics_off, st.generics_len);
                fi += 1;
            }
            res_unknown_in(st.deco_sig, 0, 0);
        }
        i += 1;
    }
    i = 0;
    while i < g_ast_enums.len {
        let en = g_ast_enums[i];
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            var fi: u32 = 0;
            while fi < v.fields_len {
                res_unknown_in(g_ast_fields[(v.fields_off + fi) as i64].type_id,
                               en.generics_off, en.generics_len);
                fi += 1;
            }
            vi += 1;
        }
        i += 1;
    }
    i = 0;
    while i < g_ast_aliases.len {
        res_unknown_in(g_ast_aliases[i].type_id, 0, 0);
        i += 1;
    }

    // 3. Detect structural type alias cycles before substitution.
    g_res_alias_state.clear();
    i = 0;
    while i < g_ast_aliases.len {
        g_res_alias_state.push(0);
        i += 1;
    }
    i = 0;
    while i < g_ast_aliases.len {
        res_check_aliases(g_ast_aliases[i].type_id);
        i += 1;
    }

    // 4. Substitute alias uses in place.
    i = 0;
    while i < g_ast_types.len {
        if g_ast_types[i].kind != TY_UNRESOLVED {
            i += 1;
            continue;
        }
        let orig = g_ast_types[i];
        if orig.args_len > 0 {
            g_res_msg.clear();
            g_res_msg.append("type alias ");
            g_res_msg.append(ast_str(orig.name));
            g_res_msg.append(" takes no type arguments");
            res_error_at(i as u32, orig.detail_id, g_res_msg[..], 0);
        }
        var target_id = i as u32;
        var ref_aid: u32 = NO_ID;
        var depth:   i64 = 0;
        while g_ast_types[target_id as i64].kind == TY_UNRESOLVED && depth <= g_ast_aliases.len {
            let cur = g_ast_types[target_id as i64];
            let sk, aid, _ = res_lookup_type(ast_str(cur.name), ast_str(cur.ns));
            if sk != SYM_ALIAS { break; }
            if ref_aid == NO_ID && g_ast_aliases[aid as i64].where_expr != NO_ID { ref_aid = aid; }
            target_id = g_ast_aliases[aid as i64].type_id;
            depth += 1;
        }
        let target = g_ast_types[target_id as i64];
        var varmode = (orig.flags & TYF_VARMODE) != 0;
        if varmode && target.kind == TY_ENUM && (target.flags & TYF_VARMODE) != 0 {
            res_error_at(i as u32, orig.detail_id, "type is already variable-mode", 0);
            varmode = false;
        } else if varmode && target.kind != TY_ENUM {
            if !(target.kind == TY_STRUCT && g_ast_structs[target.sub as i64].is_unknown) {
                res_error_at(i as u32, orig.detail_id, "variable mode (..) requires an ADT type", 0);
            }
            varmode = false;
        }
        if varmode {
            var nt = target;
            nt.line = orig.line;
            nt.col = orig.col;
            nt.fileidx = orig.fileidx;
            nt.flags = target.flags | TYF_VARMODE | (orig.flags & (TYF_CONST | TYF_OWNS));
            nt.flags2 = target.flags2 | TYF2_ALIAS_USE;
            nt.detail_id = i as u32;
            if ref_aid != NO_ID { nt.alias_id = ref_aid; }
            g_ast_types[i] = nt;
        } else {
            var nt = target;
            nt.line = orig.line;
            nt.col = orig.col;
            nt.fileidx = orig.fileidx;
            nt.flags = target.flags | (orig.flags & (TYF_CONST | TYF_OWNS));
            nt.flags2 = target.flags2 | TYF2_ALIAS_USE;
            if ref_aid != NO_ID { nt.alias_id = ref_aid; }
            g_ast_types[i] = nt;
        }
        i += 1;
    }

    // 5. Resolve variant names (`Enum.Variant`) now that all ADT names are resolved.
    i = 0;
    while i < g_ast_types.len {
        if g_ast_types[i].kind != TY_VARIANT {
            i += 1;
            continue;
        }
        let t = g_ast_types[i];
        let adt = g_ast_types[t.sub as i64];
        if adt.kind == TY_STRUCT && g_ast_structs[adt.sub as i64].is_unknown {
            g_res_msg.clear();
            g_res_msg.append(ast_str(g_ast_structs[adt.sub as i64].name));
            g_res_msg.push('.');
            g_res_msg.append(ast_str(t.name));
            res_make_unknown(i as u32, t.detail_id, g_res_msg[..]);
            i += 1;
            continue;
        }
        if adt.kind != TY_ENUM {
            i += 1;
            continue;
        }
        let en = g_ast_enums[adt.sub as i64];
        var found: u32 = NO_ID;
        var vi:    u32 = 0;
        while vi < en.vars_len {
            if ast_span_eq(g_ast_variants[(en.vars_off + vi) as i64].name, t.name) {
                found = vi;
                break;
            }
            vi += 1;
        }
        if found == NO_ID {
            if !en.broken {
                g_res_msg.clear();
                g_res_msg.append("enum ");
                g_res_msg.append(ast_str(en.name));
                g_res_msg.append(" has no variant named ");
                g_res_msg.append(ast_str(t.name));
                res_error_at(i as u32, t.detail_id, g_res_msg[..], 0);
            }
            g_res_msg.clear();
            g_res_msg.append(ast_str(en.qname));
            g_res_msg.push('.');
            g_res_msg.append(ast_str(t.name));
            res_make_unknown(i as u32, t.detail_id, g_res_msg[..]);
            i += 1;
            continue;
        }
        g_ast_types[i].variant_idx = found;
        i += 1;
    }

    // 6. Stable-sort resolution errors by (fileidx, line, col) and report.
    var s: i64 = 1;
    while s < g_res_errs.len {
        let key = g_res_errs[s];
        var j = s - 1;
        while j >= 0 && res_diag_lt(key, g_res_errs[j]) {
            g_res_errs[j + 1] = g_res_errs[j];
            j -= 1;
        }
        g_res_errs[j + 1] = key;
        s += 1;
    }
    i = 0;
    while i < g_res_errs.len {
        g_ast_diags.push(g_res_errs[i]);
        i += 1;
    }
    return ast_error_count();
}
