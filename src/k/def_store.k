// Definition-addressed incremental store (`.k/store/v1`) & modular proof-key builder.
//
// Inspired by `anomalyco/blood`'s `.blood/store`:
//   - Plain `.k` files on disk remain the canonical source of truth.
//   - Each top-level definition (fn, struct, enum, global) receives two canonical
//     SHA-256 digests that are insensitive to comments, whitespace, and line numbers:
//       1. `sig_hash`:  signature + flags + contracts (`requires`/`ensures`/`decreases`)
//                       + struct/enum layouts & invariants + const values.
//       2. `body_hash`: canonical AST of function body (`dump_node`).
//   - Powers:
//       1. `builtin-v10` modular `k verify` proof cache: editing a comment, an unrelated
//          function, or a non-spec/non-compute callee's body (with unchanged contract)
//          preserves caller proof cache hits with fail-closed soundness.
//       2. `k test --affected`: reverse-reachability closure over changed definitions.
//       3. `k query <def|callers|callees|impact|list> --json`: fast symbol & impact queries.

import os;
import .strutil;
import .fsutil;
import .sha256;
import .compiler.token;
import .compiler.ast;
import .compiler.dump;
import .compiler.tc_state;
import .compiler.program;

// ============================================================================
// Formally Verified Core Invariants (`k verify --solver builtin --stats`)
// ============================================================================

pure fn ds_is_hex_digit(c: u8) -> bool
    ensures result == ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))
{
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
}

pure fn ds_edge_range_ok(off: i64, cnt: i64, total: i64) -> bool
    requires total >= 0
    ensures result == (off >= 0 && cnt >= 0 && off <= total && cnt <= total - off)
{
    if off < 0 || cnt < 0 { return false; }
    if off > total { return false; }
    return cnt <= total - off;
}

pure fn ds_clamp_depth(depth: i64, max_depth: i64) -> i64
    requires max_depth >= 0
    ensures result >= 0 && result <= max_depth
{
    if depth < 0 { return 0; }
    if depth > max_depth { return max_depth; }
    return depth;
}

pure fn ds_is_hex64(s: const u8[:]) -> bool
    ensures !result || s.len == 64
{
    if s.len != 64 { return false; }
    var i: i64 = 0;
    while i < 64
        invariant i >= 0 && i <= 64
    {
        if !ds_is_hex_digit(s[i]) { return false; }
        i += 1;
    }
    return true;
}

fn ds_contains_u32(arr: const u32[:], target: u32) -> bool {
    var i: i64 = 0;
    while i < arr.len {
        if arr[i] == target { return true; }
        i += 1;
    }
    return false;
}

fn ds_push_unique_u32(arr: u32[>..]&, val: u32) {
    if val == NO_ID { return; }
    if !ds_contains_u32(arr[..], val) {
        arr.push(val);
    }
}

fn ds_sort_u32(arr: u32[>..]&) {
    var i: i64 = 1;
    while i < arr.len {
        let key = arr[i];
        var j = i - 1;
        while j >= 0 && arr[j] > key {
            arr[j + 1] = arr[j];
            j -= 1;
        }
        arr[j + 1] = key;
        i += 1;
    }
}

// ============================================================================
// Canonical AST Hashing (Formatting-, Comment-, & Line-Number-Independent)
// ============================================================================

fn ds_append_fn_sig_payload(fid: u32, out: u8[>..]&) {
    if fid == NO_ID || fid >= g_ast_fns.len { return; }
    let f = g_ast_fns[fid as i64];
    out.append("FN_SIG\0");
    out.append(ast_str(f.qname)); out.push(0);
    sh_append_i64(out, f.flags); out.push(':');
    sh_append_i64(out, f.flags2); out.push(':');
    sh_append_i64(out, f.caps_mask); out.push(':');
    sh_append_i64(out, f.task_comb); out.push(0);

    var gi: u32 = 0;
    while gi < f.generics_len {
        let gp = g_ast_gparams[(f.generics_off + gi) as i64];
        out.append("G:"); out.append(ast_str(gp.name)); out.push('=');
        if gp.bound != NO_ID { dump_type(out, gp.bound); }
        out.push(0);
        gi += 1;
    }
    var pi: u32 = 0;
    while pi < f.params_len {
        let p = g_ast_params[(f.params_off + pi) as i64];
        out.append("P:"); out.append(ast_str(p.name)); out.push(':');
        out.push(if p.is_var { 'v' } else { 'l' });
        out.push(if p.borrows { 'b' } else { 'n' });
        out.push(':');
        if p.type_id != NO_ID { dump_type(out, p.type_id); }
        if p.default_val != NO_ID {
            out.push('=');
            dump_node(out, p.default_val, 0);
        }
        out.push(0);
        pi += 1;
    }
    var ri: u32 = 0;
    while ri < f.rets_len {
        out.append("R:");
        dump_type(out, g_ast_type_ids[(f.rets_off + ri) as i64]);
        out.push(0);
        ri += 1;
    }
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
        out.append(if ct.is_ensures { "ENS:" } else { "REQ:" });
        if ct.name.len > 0 { out.append(ast_str(ct.name)); out.push('='); }
        dump_node(out, ct.expr, 0);
        out.push(0);
        ci += 1;
    }
    if f.decreases != NO_ID {
        out.append("DEC:");
        dump_node(out, f.decreases, 0);
        out.push(0);
    }
}

fn ds_hash_fn_sig(fid: u32, hex_out: u8[>..]&) {
    var buf: u8[>..] = [];
    ds_append_fn_sig_payload(fid, buf);
    sh_sha256_hex(buf[..], hex_out);
}

fn ds_hash_fn_body(fid: u32, hex_out: u8[>..]&) {
    if fid == NO_ID || fid >= g_ast_fns.len {
        sh_sha256_hex("EMPTY_BODY", hex_out);
        return;
    }
    let f = g_ast_fns[fid as i64];
    var buf: u8[>..] = "FN_BODY\0";
    if f.body != NO_ID {
        dump_node(buf, f.body, 0);
    } else if f.async_body != NO_ID {
        dump_node(buf, f.async_body, 0);
    } else if f.closure_body != NO_ID {
        dump_node(buf, f.closure_body, 0);
    } else {
        buf.append("EXTERN:");
        buf.append(ast_str(f.cname));
    }
    sh_sha256_hex(buf[..], hex_out);
}

fn ds_hash_struct_sig(sid: u32, hex_out: u8[>..]&) {
    if sid == NO_ID || sid >= g_ast_structs.len { return; }
    let st = g_ast_structs[sid as i64];
    var buf: u8[>..] = "STRUCT_SIG\0";
    buf.append(ast_str(st.qname)); buf.push(0);
    buf.push(if st.is_root { '1' } else { '0' }); buf.push(0);
    var fi: u32 = 0;
    while fi < st.fields_len {
        let fld = g_ast_fields[(st.fields_off + fi) as i64];
        buf.append("F:"); buf.append(ast_str(fld.name)); buf.push(':');
        if fld.is_const { buf.push('c'); }
        if fld.is_pad { buf.push('p'); sh_append_i64(buf, fld.pad_size); }
        if fld.type_id != NO_ID { dump_type(buf, fld.type_id); }
        if fld.default_val != NO_ID { buf.push('='); dump_node(buf, fld.default_val, 0); }
        buf.push(0);
        fi += 1;
    }
    var ii: u32 = 0;
    while ii < st.invs_len {
        let iv = g_ast_contracts[(st.invs_off + ii) as i64];
        buf.append("INV:");
        if iv.name.len > 0 { buf.append(ast_str(iv.name)); buf.push('='); }
        dump_node(buf, iv.expr, 0);
        buf.push(0);
        ii += 1;
    }
    sh_sha256_hex(buf[..], hex_out);
}

fn ds_hash_enum_sig(eid: u32, hex_out: u8[>..]&) {
    if eid == NO_ID || eid >= g_ast_enums.len { return; }
    let en = g_ast_enums[eid as i64];
    var buf: u8[>..] = "ENUM_SIG\0";
    buf.append(ast_str(en.qname)); buf.push(0);
    var vi: u32 = 0;
    while vi < en.vars_len {
        let vr = g_ast_variants[(en.vars_off + vi) as i64];
        buf.append("V:"); buf.append(ast_str(vr.name)); buf.push(':');
        var fi: u32 = 0;
        while fi < vr.fields_len {
            let fld = g_ast_fields[(vr.fields_off + fi) as i64];
            buf.append(ast_str(fld.name)); buf.push('=');
            if fld.type_id != NO_ID { dump_type(buf, fld.type_id); }
            buf.push(';');
            fi += 1;
        }
        buf.push(0);
        vi += 1;
    }
    sh_sha256_hex(buf[..], hex_out);
}

// ============================================================================
// Dependency Collector (Callees, Structs, Globals, Compute/Reveal Detection)
// ============================================================================

fn ds_resolve_callee_fn(call_nid: u32) -> u32 {
    if call_nid == NO_ID || call_nid >= g_ast_nodes.len { return NO_ID; }
    if call_nid < g_tc_naux.len && (g_tc_nflags[call_nid as i64] & TCNF_HAS_CINFO) != 0 {
        let cidx = g_tc_naux[call_nid as i64];
        if cidx < g_tc_calls.len {
            let sp_id = g_tc_calls[cidx as i64].spec_id;
            if sp_id != NO_ID && sp_id < g_tc_specs.len {
                return g_tc_specs[sp_id as i64].fn_id;
            }
        }
    }
    let n = g_ast_nodes[call_nid as i64];
    if n.kind == NK_CALL && n.a != NO_ID && n.a < g_ast_nodes.len {
        let cn = g_ast_nodes[n.a as i64];
        if cn.kind == NK_IDENT || cn.kind == NK_DOT {
            let nm = ast_str(cn.text);
            let ns = ast_str(cn.ns);
            var fi: i64 = 0;
            while fi < g_ast_fns.len {
                let f = g_ast_fns[fi];
                if ns.len > 0 {
                    if ast_span_eq_str(f.name, nm) && ast_span_eq_str(f.ns, ns) { return fi as u32; }
                } else {
                    if ast_span_eq_str(f.qname, nm) || ast_span_eq_str(f.name, nm) { return fi as u32; }
                }
                fi += 1;
            }
        }
    }
    return NO_ID;
}

recursive fn ds_collect_type_refs(tid: u32, structs: u32[>..]&, enums: u32[>..]&, depth: i64) {
    if tid == NO_ID || tid >= g_ast_types.len || depth > 16 { return; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_STRUCT && t.sub != NO_ID && t.sub < g_ast_structs.len {
        ds_push_unique_u32(structs, t.sub);
    } else if t.kind == TY_ENUM && t.sub != NO_ID && t.sub < g_ast_enums.len {
        ds_push_unique_u32(enums, t.sub);
    } else if t.sub != NO_ID && t.sub < g_ast_types.len {
        ds_collect_type_refs(t.sub, structs, enums, depth + 1);
    }
    var i: u32 = 0;
    while i < t.args_len {
        ds_collect_type_refs(g_ast_type_ids[(t.args_off + i) as i64], structs, enums, depth + 1);
        i += 1;
    }
    var j: u32 = 0;
    while j < t.rets_len {
        ds_collect_type_refs(g_ast_type_ids[(t.rets_off + j) as i64], structs, enums, depth + 1);
        j += 1;
    }
}

recursive fn ds_walk_node_deps(nid: u32, callees: u32[>..]&, structs: u32[>..]&,
                               enums: u32[>..]&, globals: u32[>..]&,
                               uses_compute: bool&, truncated: bool&, depth: i64) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    if depth > 512 { truncated = true; return; }
    if nid < g_tc_nty.len && g_tc_nty[nid as i64] != NO_ID {
        ds_collect_type_refs(g_tc_nty[nid as i64], structs, enums, 0);
    }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL { return; }
    if k == NK_IDENT {
        if nid < g_tc_nsym.len {
            let vid = g_tc_nsym[nid as i64];
            if vid != NO_ID && vid < g_tc_vars.len && (g_tc_vars[vid as i64].flags & VF_ISGLOBAL) != 0 {
                ds_push_unique_u32(globals, vid);
            }
        }
        return;
    }
    if k == NK_PROVE_BY {
        if (n.flags & NF_FLAG0) != 0 { uses_compute = true; }
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.b, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_REVEAL {
        // Record revealed opaque spec fn by name
        let rnm = ast_str(n.text);
        let rns = ast_str(n.ns);
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let f = g_ast_fns[fi];
            if (rns.len > 0 && ast_span_eq_str(f.name, rnm) && ast_span_eq_str(f.ns, rns)) ||
               (rns.len == 0 && (ast_span_eq_str(f.qname, rnm) || ast_span_eq_str(f.name, rnm))) {
                ds_push_unique_u32(callees, fi as u32);
            }
            fi += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cfid = ds_resolve_callee_fn(nid);
        if cfid != NO_ID { ds_push_unique_u32(callees, cfid); }
        if nid < g_tc_naux.len && (g_tc_nflags[nid as i64] & TCNF_HAS_CINFO) != 0 {
            let cidx = g_tc_naux[nid as i64];
            if cidx < g_tc_calls.len {
                let ci = g_tc_calls[cidx as i64];
                var di: u32 = 0;
                while di < ci.dispatch_len {
                    let dsp = g_tc_spec_ids[(ci.dispatch_off + di) as i64];
                    if dsp != NO_ID && dsp < g_tc_specs.len {
                        ds_push_unique_u32(callees, g_tc_specs[dsp as i64].fn_id);
                    }
                    di += 1;
                }
                if ci.fv_body != NO_ID {
                    ds_walk_node_deps(ci.fv_body, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
                }
            }
        }
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            ds_walk_node_deps(g_ast_node_ids[(cd.args_off + ai) as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            ai += 1;
        }
        if cd.trailing != NO_ID {
            ds_walk_node_deps(cd.trailing, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            ds_walk_node_deps(g_ast_node_ids[(n.a + i) as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            i += 1;
        }
        ds_walk_node_deps(n.c, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if vd.type_id != NO_ID { ds_collect_type_refs(vd.type_id, structs, enums, 0); }
        var i: u32 = 0;
        while i < vd.inits_len {
            ds_walk_node_deps(g_ast_node_ids[(vd.inits_off + i) as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            i += 1;
        }
        return;
    }
    if k == NK_IFEXPR || k == NK_SLICEEXPR {
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.b, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.c, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_MATCHEXPR {
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        var i: u32 = 0;
        while i < n.c {
            ds_walk_node_deps(g_ast_arms[(n.b + i) as i64].body, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            i += 1;
        }
        return;
    }
    if k == NK_WHILE {
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.b, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.c, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        let ioff, ilen = ast_while_invs(nid);
        var ii: u32 = 0;
        while ii < ilen {
            ds_walk_node_deps(g_ast_node_ids[(ioff + ii) as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            ii += 1;
        }
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_ASSIGN {
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.b, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        ds_walk_node_deps(fd.iter, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(fd.body, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        var ii: u32 = 0;
        while ii < fd.invs_len {
            ds_walk_node_deps(g_ast_contracts[(fd.invs_off + ii) as i64].expr, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            ii += 1;
        }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            ds_walk_node_deps(g_ast_node_ids[(n.a + i) as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            i += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            ds_walk_node_deps(n.c, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        } else if (n.flags & NF_FLAG0) != 0 {
            ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            ds_walk_node_deps(n.b, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        } else {
            var i: u32 = 0;
            while i < n.b {
                ds_walk_node_deps(g_ast_node_ids[(n.a + i) as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
                i += 1;
            }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        if sd.type_id != NO_ID { ds_collect_type_refs(sd.type_id, structs, enums, 0); }
        if sd.spread != NO_ID {
            ds_walk_node_deps(sd.spread, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        }
        var i: u32 = 0;
        while i < sd.inits_len {
            ds_walk_node_deps(g_ast_inits[(sd.inits_off + i) as i64].val, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
            i += 1;
        }
        return;
    }
    if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        ds_walk_node_deps(fv.body, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_QUANT {
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.b, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        ds_walk_node_deps(n.c, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_CONSTFOR || k == NK_CONSTIF {
        if nid < g_tc_naux.len && g_tc_naux[nid as i64] != NO_ID {
            ds_walk_node_deps(g_tc_naux[nid as i64], callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        }
        return;
    }
    if k == NK_DOT {
        if nid < g_tc_nsym.len {
            let vid = g_tc_nsym[nid as i64];
            if vid != NO_ID && vid < g_tc_vars.len && (g_tc_vars[vid as i64].flags & VF_ISGLOBAL) != 0 {
                ds_push_unique_u32(globals, vid);
            }
        }
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_UNARY ||
       k == NK_ASCAST || k == NK_BREAK || k == NK_INCDEC || k == NK_INLINEBLOCK ||
       k == NK_TRY_PROP || k == NK_FAIL {
        ds_walk_node_deps(n.a, callees, structs, enums, globals, uses_compute, truncated, depth + 1);
    }
}

fn ds_collect_fn_deps(fid: u32, sp_id: u32, callees: u32[>..]&, structs: u32[>..]&,
                      enums: u32[>..]&, globals: u32[>..]&, uses_compute: bool&) -> bool {
    var truncated = false;
    if fid == NO_ID || fid >= g_ast_fns.len { return false; }
    let f = g_ast_fns[fid as i64];
    var pi: u32 = 0;
    while pi < f.params_len {
        ds_collect_type_refs(g_ast_params[(f.params_off + pi) as i64].type_id, structs, enums, 0);
        pi += 1;
    }
    var ri: u32 = 0;
    while ri < f.rets_len {
        ds_collect_type_refs(g_ast_type_ids[(f.rets_off + ri) as i64], structs, enums, 0);
        ri += 1;
    }
    var ci: u32 = 0;
    while ci < f.contracts_len {
        ds_walk_node_deps(g_ast_contracts[(f.contracts_off + ci) as i64].expr, callees, structs, enums, globals, uses_compute, truncated, 0);
        ci += 1;
    }
    if f.decreases != NO_ID {
        ds_walk_node_deps(f.decreases, callees, structs, enums, globals, uses_compute, truncated, 0);
    }
    if sp_id != NO_ID && sp_id < g_tc_specs.len {
        let sp = g_tc_specs[sp_id as i64];
        var spi: u32 = 0;
        while spi < sp.params_len {
            let pv = g_tc_var_ids[(sp.params_off + spi) as i64];
            if pv != NO_ID && pv < g_tc_vars.len {
                ds_collect_type_refs(g_tc_vars[pv as i64].type_id, structs, enums, 0);
            }
            spi += 1;
        }
        if sp.body != NO_ID {
            ds_walk_node_deps(sp.body, callees, structs, enums, globals, uses_compute, truncated, 0);
        }
    } else if f.body != NO_ID {
        ds_walk_node_deps(f.body, callees, structs, enums, globals, uses_compute, truncated, 0);
    }
    return truncated;
}

// Checks whether `start_fid` can reach `target_fid` in the call graph (mutual recursion soundness).
// Conservatively returns `true` when the BFS limit is hit (fail-closed).
fn ds_can_reach_fn(start_fid: u32, target_fid: u32) -> bool {
    if start_fid == NO_ID || target_fid == NO_ID { return false; }
    var visited: u32[>..] = [];
    var queue:   u32[>..] = [];
    queue.push(start_fid);
    visited.push(start_fid);
    var head: i64 = 0;
    while head < queue.len {
        if visited.len >= 1024 { return true; }
        let cur = queue[head];
        head += 1;
        var cal: u32[>..] = [];
        var st:  u32[>..] = [];
        var en:  u32[>..] = [];
        var gl:  u32[>..] = [];
        var uc = false;
        let _ = ds_collect_fn_deps(cur, NO_ID, cal, st, en, gl, uc);
        var i: i64 = 0;
        while i < cal.len {
            let nxt = cal[i];
            if nxt == target_fid { return true; }
            if !ds_contains_u32(visited[..], nxt) {
                visited.push(nxt);
                queue.push(nxt);
            }
            i += 1;
        }
    }
    return false;
}

// ============================================================================
// Modular `builtin-v10` Proof Key Builder (Sound & Contract-Isolated)
// ============================================================================

fn ds_append_global_const_hash(vid: u32, out: u8[>..]&) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let gv = g_tc_vars[vid as i64];
    out.append("GLOB:");
    out.append(ast_str(gv.name)); out.push(':');
    sh_append_i64(out, gv.flags); out.push(':');
    if gv.type_id != NO_ID { dump_type(out, gv.type_id); }
    out.push('=');
    if (gv.flags & VF_CONSTLIT) != 0 {
        sh_append_i64(out, gv.const_val);
    } else if gv.const_from != NO_ID && gv.const_from < g_ast_nodes.len {
        dump_node(out, gv.const_from, 0);
    } else {
        // Fallback: match both fileidx and name so cross-namespace globals cannot collide
        var ti: i64 = 0;
        while ti < g_ast_topdecls.len {
            let dn = g_ast_nodes[g_ast_topdecls[ti] as i64];
            if dn.kind == NK_VARDECL && (dn.flags & NF_FLAG3) != 0 && dn.fileidx == gv.fileidx {
                let vd = g_ast_vardecls[dn.b as i64];
                if vd.names_len > 0 && ast_span_eq(g_ast_spans[vd.names_off as i64], gv.name) {
                    dump_node(out, g_ast_topdecls[ti], 0);
                    break;
                }
            }
            ti += 1;
        }
    }
    out.push(0);
}

// Builds a modular SHA-256 verification key for `(fid, sp_id)` that isolates
// verification from unrelated files, comments, and non-spec/non-compute callee
// body edits while remaining 100% sound (fail-closed) when any contract,
// revealed spec body, const global, struct invariant, or broadcast lemma changes.
// Compute the 64-byte SHA-256 hex digest of a specialization's proof dependencies
// (shared across all `ensures` clauses of `(fid, sp_id)`).
// Leaves `out` empty if any dependency traversal exceeds safe limits (skip cache).
fn ds_build_modular_proof_prefix(fid: u32, sp_id: u32, no_mutant: bool, out: u8[>..]&)
    ensures valid_len: out.len == 0 || out.len == 64
{
    out.clear();
    var payload: u8[>..] = "builtin-v10\0";
    if no_mutant { payload.append("nm\0"); }

    // 1. Own signature + body + specialized body
    ds_hash_fn_sig(fid, payload); payload.push(0);
    ds_hash_fn_body(fid, payload); payload.push(0);
    if sp_id != NO_ID && sp_id < g_tc_specs.len {
        let sp = g_tc_specs[sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len {
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            if pv != NO_ID && pv < g_tc_vars.len && g_tc_vars[pv as i64].type_id != NO_ID {
                dump_type(payload, g_tc_vars[pv as i64].type_id);
            }
            payload.push(',');
            pi += 1;
        }
        payload.append("->");
        var ri: u32 = 0;
        while ri < sp.rets_len {
            dump_type(payload, g_tc_type_ids[(sp.rets_off + ri) as i64]);
            payload.push(',');
            ri += 1;
        }
        payload.push(0);
        if sp.body != NO_ID {
            var spb: u8[>..] = [];
            dump_node(spb, sp.body, 0);
            sh_sha256_hex(spb[..], payload);
            payload.push(0);
        }
    }

    // 2. Direct dependencies + transitive expansion for spec fns / by(compute) / mutual recursion
    var callees: u32[>..] = [];
    var structs: u32[>..] = [];
    var enums:   u32[>..] = [];
    var globals: u32[>..] = [];
    var uses_compute = false;
    var truncated = ds_collect_fn_deps(fid, sp_id, callees, structs, enums, globals, uses_compute);

    // Queue of callees whose bodies must also be hashed (spec fns, by(compute), mutual recursion)
    var body_queue: u32[>..] = [];
    var body_seen:  u32[>..] = [];
    var ci:         i64      = 0;
    while ci < callees.len {
        let cfid = callees[ci];
        if cfid != fid && cfid < g_ast_fns.len {
            let cf = g_ast_fns[cfid as i64];
            let need_body = (cf.flags & FNF_SPEC) != 0 || uses_compute || ds_can_reach_fn(cfid, fid);
            if need_body && !ds_contains_u32(body_seen[..], cfid) {
                body_seen.push(cfid);
                body_queue.push(cfid);
            }
        }
        ci += 1;
    }

    var bq_head: i64 = 0;
    while bq_head < body_queue.len {
        if body_seen.len >= 1024 { truncated = true; break; }
        let bfid = body_queue[bq_head];
        bq_head += 1;
        var sub_cal: u32[>..] = [];
        var sub_uc = false;
        if ds_collect_fn_deps(bfid, NO_ID, sub_cal, structs, enums, globals, sub_uc) {
            truncated = true;
        }
        if sub_uc && !uses_compute {
            uses_compute = true;
            var ri_uc: i64 = 0;
            while ri_uc < callees.len {
                let rcf = callees[ri_uc];
                if rcf != fid && rcf < g_ast_fns.len && !ds_contains_u32(body_seen[..], rcf) {
                    body_seen.push(rcf);
                    body_queue.push(rcf);
                }
                ri_uc += 1;
            }
        }
        var si: i64 = 0;
        while si < sub_cal.len {
            let sc = sub_cal[si];
            ds_push_unique_u32(callees, sc);
            if sc != fid && sc < g_ast_fns.len {
                let scf = g_ast_fns[sc as i64];
                if ((scf.flags & FNF_SPEC) != 0 || uses_compute) && !ds_contains_u32(body_seen[..], sc) {
                    body_seen.push(sc);
                    body_queue.push(sc);
                }
            }
            si += 1;
        }
    }

    // Transitively expand nested struct field types and struct invariant dependencies
    var st_exp_i: i64 = 0;
    while st_exp_i < structs.len {
        if st_exp_i >= 1024 { truncated = true; break; }
        let st = g_ast_structs[structs[st_exp_i] as i64];
        var sfi: u32 = 0;
        while sfi < st.fields_len {
            let fld = g_ast_fields[(st.fields_off + sfi) as i64];
            if fld.type_id != NO_ID { ds_collect_type_refs(fld.type_id, structs, enums, 0); }
            if fld.default_val != NO_ID {
                ds_walk_node_deps(fld.default_val, callees, structs, enums, globals, uses_compute, truncated, 0);
            }
            sfi += 1;
        }
        var sii: u32 = 0;
        while sii < st.invs_len {
            ds_walk_node_deps(g_ast_contracts[(st.invs_off + sii) as i64].expr, callees, structs, enums, globals, uses_compute, truncated, 0);
            sii += 1;
        }
        st_exp_i += 1;
    }
    if truncated { out.clear(); return; }

    ds_sort_u32(callees);
    ds_sort_u32(body_seen);
    ds_sort_u32(structs);
    ds_sort_u32(enums);
    ds_sort_u32(globals);

    // Emit callee signatures (and bodies only when required for soundness)
    ci = 0;
    while ci < callees.len {
        let cfid = callees[ci];
        if cfid != fid && cfid < g_ast_fns.len {
            payload.append("CAL:");
            ds_hash_fn_sig(cfid, payload);
            if ds_contains_u32(body_seen[..], cfid) {
                payload.push('+');
                ds_hash_fn_body(cfid, payload);
            }
            payload.push(0);
        }
        ci += 1;
    }

    // 3. Referenced structs & enums (layouts + invariants)
    var sti: i64 = 0;
    while sti < structs.len {
        payload.append("ST:");
        ds_hash_struct_sig(structs[sti], payload);
        payload.push(0);
        sti += 1;
    }
    var eni: i64 = 0;
    while eni < enums.len {
        payload.append("EN:");
        ds_hash_enum_sig(enums[eni], payload);
        payload.push(0);
        eni += 1;
    }

    // 4. Referenced globals/consts
    var gli: i64 = 0;
    while gli < globals.len {
        ds_append_global_const_hash(globals[gli], payload);
        gli += 1;
    }

    // 5. All ambient `broadcast proof fn` lemmas in the program
    var bfi: i64 = 0;
    while bfi < g_ast_fns.len {
        if (g_ast_fns[bfi].flags2 & FNF2_BROADCAST) != 0 {
            payload.append("BCAST:");
            ds_hash_fn_sig(bfi as u32, payload);
            payload.push(0);
        }
        bfi += 1;
    }

    sh_sha256_hex(payload[..], out);
    if out.len != 64 { out.clear(); }
}

fn ds_finalize_modular_proof_key(prefix: const u8[:], clause_idx: i64, out: u8[>..]&)
    ensures valid_len: out.len == 0 || out.len == 64
{
    out.clear();
    if prefix.len == 0 { return; }
    var payload: u8[>..] = [];
    payload.append(prefix);
    payload.push(0);
    sh_append_i64(payload, clause_idx);
    sh_sha256_hex(payload[..], out);
    if out.len != 64 { out.clear(); }
}

fn ds_build_modular_proof_key(fid: u32, sp_id: u32, clause_idx: i64, no_mutant: bool, out: u8[>..]&) {
    var prefix: u8[>..] = [];
    ds_build_modular_proof_prefix(fid, sp_id, no_mutant, prefix);
    ds_finalize_modular_proof_key(prefix[..], clause_idx, out);
}

// ============================================================================
// Persistent `.k/store/v1/index.tsv` Snapshot & Reverse-Impact Analysis
// ============================================================================

fn ds_fn_file_path(fid: u32) -> const u8[:] {
    if fid == NO_ID || fid >= g_ast_fns.len { return ""; }
    let fi = g_ast_fns[fid as i64].fileidx as i64;
    if fi >= 0 && fi < g_prog_files.len {
        return ast_str(g_prog_files[fi].path);
    }
    return "";
}

fn ds_is_user_fn(fid: u32) -> bool {
    if fid == NO_ID || fid >= g_ast_fns.len { return false; }
    let f = g_ast_fns[fid as i64];
    if (f.flags & (FNF_SYNTH_MAIN | FNF_NESTED | FNF_BROKEN)) != 0 { return false; }
    let fi = f.fileidx as i64;
    if fi >= 0 && fi < g_prog_files.len {
        let pkg = g_prog_files[fi].pkg as i64;
        if pkg >= 0 && pkg < g_prog_pkgs.len && g_prog_pkgs[pkg].is_stdlib { return false; }
    }
    return f.qname.len > 0;
}

// Serializes all user definitions + call edges into `.k/store/v1/index.tsv`.
fn ds_serialize_index(out: u8[>..]&) {
    out.clear();
    out.append("K_DEF_STORE_V1\n");
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let fid = fi as u32;
        if ds_is_user_fn(fid) {
            let f = g_ast_fns[fi];
            var sh: u8[>..] = [];
            var bh: u8[>..] = [];
            ds_hash_fn_sig(fid, sh);
            ds_hash_fn_body(fid, bh);
            var cal: u32[>..] = [];
            var st:  u32[>..] = [];
            var en:  u32[>..] = [];
            var gl:  u32[>..] = [];
            var uc = false;
            let _ = ds_collect_fn_deps(fid, NO_ID, cal, st, en, gl, uc);
            ds_sort_u32(cal);

            out.append("FN\t");
            out.append(ast_str(f.qname)); out.push('\t');
            out.append(ds_fn_file_path(fid)); out.push('\t');
            sh_append_i64(out, f.line); out.push('\t');
            out.append(sh[..]); out.push('\t');
            out.append(bh[..]); out.push('\t');
            var first_c = true;
            var ci: i64 = 0;
            while ci < cal.len {
                let cfid = cal[ci];
                if cfid != fid && ds_is_user_fn(cfid) {
                    if !first_c { out.push(','); }
                    out.append(ast_str(g_ast_fns[cfid as i64].qname));
                    first_c = false;
                }
                ci += 1;
            }
            out.push('\n');
        }
        fi += 1;
    }
    var si: i64 = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        let pfi = st.fileidx as i64;
        var is_std = false;
        if pfi >= 0 && pfi < g_prog_files.len {
            let pkg = g_prog_files[pfi].pkg as i64;
            if pkg >= 0 && pkg < g_prog_pkgs.len && g_prog_pkgs[pkg].is_stdlib { is_std = true; }
        }
        if !is_std && !st.broken && st.qname.len > 0 && !st.task_frame && !st.task_erased {
            var sh: u8[>..] = [];
            ds_hash_struct_sig(si as u32, sh);
            out.append("STRUCT\t");
            out.append(ast_str(st.qname)); out.push('\t');
            if pfi >= 0 && pfi < g_prog_files.len { out.append(ast_str(g_prog_files[pfi].path)); }
            out.push('\t');
            sh_append_i64(out, st.line); out.push('\t');
            out.append(sh[..]); out.push('\t');
            out.append(sh[..]); out.push('\t');
            out.push('\n');
        }
        si += 1;
    }
}

fn ds_write_index_file(index_path: const u8[:]) -> bool {
    var data: u8[>..] = [];
    ds_serialize_index(data);
    if !fs_make_dirs(fs_dir_of(index_path)) { return false; }
    var lock_path: u8[>..] = [];
    lock_path.append(index_path);
    lock_path.append(".lock");
    let lk = klang_sh_host_lock_acquire(lock_path[..], "", 0);
    let ok = write_file_atomic(index_path, data[..]);
    if lk > 0 { klang_sh_host_lock_release(lk); }
    return ok;
}

// Looks up `(sig_hash, body_hash)` of `kind\tqname` in a saved `K_DEF_STORE_V1` snapshot.
fn ds_find_prev_hashes(prev: const u8[:], kind: const u8[:], qname: const u8[:],
                       sig_out: u8[>..]&, body_out: u8[>..]&) -> bool {
    sig_out.clear();
    body_out.clear();
    var pos: i64 = 0;
    while pos < prev.len {
        var eol = sh_find_byte(prev, pos, '\n');
        if eol < 0 { eol = prev.len; }
        var line_end = eol;
        if line_end > pos && prev[line_end - 1] == '\r' { line_end -= 1; }
        let line = prev[pos..line_end];
        pos = eol + 1;
        let t1 = sh_find_byte(line, 0, '\t');
        if t1 < 0 { continue; }
        if !sh_bytes_eq(line[0..t1], kind) { continue; }
        let t2 = sh_find_byte(line, t1 + 1, '\t');
        if t2 < 0 { continue; }
        if !sh_bytes_eq(line[(t1 + 1)..t2], qname) { continue; }
        let t3 = sh_find_byte(line, t2 + 1, '\t');
        if t3 < 0 { continue; }
        let t4 = sh_find_byte(line, t3 + 1, '\t');
        if t4 < 0 { continue; }
        let t5 = sh_find_byte(line, t4 + 1, '\t');
        if t5 < 0 { continue; }
        var t6 = sh_find_byte(line, t5 + 1, '\t');
        if t6 < 0 { t6 = line.len; }
        sig_out.append(line[(t4 + 1)..t5]);
        body_out.append(line[(t5 + 1)..t6]);
        return true;
    }
    return false;
}

// Computes reverse-impact closure from a list of seed `FnId`s: returns all `FnId`s
// (including seeds) that transitively call any seed.
fn ds_compute_reverse_impact(seeds: const u32[:], affected: u32[>..]&) {
    affected.clear();
    var i: i64 = 0;
    while i < seeds.len {
        ds_push_unique_u32(affected, seeds[i]);
        i += 1;
    }
    // Build direct caller lookup: iterate until fixed point (user fn count is bounded & fast)
    var changed = true;
    var rounds: i64 = 0;
    while changed && rounds < 64 {
        changed = false;
        rounds += 1;
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let fid = fi as u32;
            if ds_is_user_fn(fid) && !ds_contains_u32(affected[..], fid) {
                var cal: u32[>..] = [];
                var st:  u32[>..] = [];
                var en:  u32[>..] = [];
                var gl:  u32[>..] = [];
                var uc = false;
                let _ = ds_collect_fn_deps(fid, NO_ID, cal, st, en, gl, uc);
                var ci: i64 = 0;
                while ci < cal.len {
                    if ds_contains_u32(affected[..], cal[ci]) {
                        affected.push(fid);
                        changed = true;
                        break;
                    }
                    ci += 1;
                }
            }
            fi += 1;
        }
    }
    ds_sort_u32(affected);
}

// Compares the currently loaded program against `prev_snapshot` and populates
// `changed_fns` (fns whose sig/body changed or whose referenced struct changed)
// and `affected_fns` (reverse-impact closure).
fn ds_diff_against_snapshot(prev_snapshot: const u8[:],
                            changed_fns: u32[>..]&, affected_fns: u32[>..]&) {
    changed_fns.clear();
    affected_fns.clear();

    // 1. Detect changed structs
    var changed_structs: u32[>..] = [];
    var si:              i64      = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        let pfi = st.fileidx as i64;
        var is_std = false;
        if pfi >= 0 && pfi < g_prog_files.len {
            let pkg = g_prog_files[pfi].pkg as i64;
            if pkg >= 0 && pkg < g_prog_pkgs.len && g_prog_pkgs[pkg].is_stdlib { is_std = true; }
        }
        if !is_std && !st.broken && st.qname.len > 0 && !st.task_frame && !st.task_erased {
            var cur_sh: u8[>..] = [];
            ds_hash_struct_sig(si as u32, cur_sh);
            var prev_sh: u8[>..] = [];
            var prev_bh: u8[>..] = [];
            if !ds_find_prev_hashes(prev_snapshot, "STRUCT", ast_str(st.qname), prev_sh, prev_bh) ||
               !sh_bytes_eq(cur_sh[..], prev_sh[..]) {
                changed_structs.push(si as u32);
            }
        }
        si += 1;
    }

    // 2. Detect changed functions (sig_hash or body_hash changed, or references a changed struct)
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let fid = fi as u32;
        if ds_is_user_fn(fid) {
            let f = g_ast_fns[fi];
            var cur_sh: u8[>..] = [];
            var cur_bh: u8[>..] = [];
            ds_hash_fn_sig(fid, cur_sh);
            ds_hash_fn_body(fid, cur_bh);
            var prev_sh: u8[>..] = [];
            var prev_bh: u8[>..] = [];
            var dirty = !ds_find_prev_hashes(prev_snapshot, "FN", ast_str(f.qname), prev_sh, prev_bh) ||
                        !sh_bytes_eq(cur_sh[..], prev_sh[..]) ||
                        !sh_bytes_eq(cur_bh[..], prev_bh[..]);
            if !dirty && changed_structs.len > 0 {
                var cal: u32[>..] = [];
                var st:  u32[>..] = [];
                var en:  u32[>..] = [];
                var gl:  u32[>..] = [];
                var uc = false;
                let _ = ds_collect_fn_deps(fid, NO_ID, cal, st, en, gl, uc);
                var j: i64 = 0;
                while j < st.len {
                    if ds_contains_u32(changed_structs[..], st[j]) { dirty = true; break; }
                    j += 1;
                }
            }
            if dirty {
                changed_fns.push(fid);
            }
        }
        fi += 1;
    }

    ds_compute_reverse_impact(changed_fns[..], affected_fns);
}
