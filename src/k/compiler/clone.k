// Pure-K self-hosted compiler — flat-arena deep AST cloner (`src/clone.h`).
//
// Performance & §7.8 safety design:
// - Clones compact `AstNode` / `AstType` structs directly into flat arenas
//   with zero individual heap allocations (`new`/`delete`).
// - Supports both specialization body cloning (sharing TypeId templates) and
//   `const for` expansion cloning (substituting value/type/accessor/variant
//   bindings with 100,000-node expansion cap).
// - Uses global scratch stacks (`g_tmp_*`) for §7.8 zero-stack-allocation recursion.

import strutil;
import .token;
import .ast;

const EXPANSION_MAX_NODES: i64 = 100000;

struct ExpansionArg {
    binding: i32     = 0,
    value:   u32     = NO_ID, // NodeId
    type_id: u32     = NO_ID, // TypeId
    owner:   u32     = NO_ID, // TypeId
    field:   AstSpan = AstSpan {},
    variant: AstSpan = AstSpan {},
    nominal: bool    = false,
}

struct CloneFnMap {
    from_fn: u32 = NO_ID,
    to_fn:   u32 = NO_ID,
}

var g_clone_active:   bool               = false;
var g_clone_args:     ExpansionArg[>..<] = [];
var g_clone_fn_map:   CloneFnMap[>..<]   = [];
var g_clone_nodes:    i64                = 0;
var g_clone_overflow: bool               = false;
var g_clone_err_line: u32                = 0;
var g_clone_err_col:  u32                = 0;
var g_clone_err_file: i32                = 0;
var g_clone_msg:      u8[>..<]           = [];

// Side tables populated by expansion cloning when a bound Ident or Type is
// invalid (deferred until checking reaches the site, matching src/clone.h).
var g_clone_node_err:     AstSpan[>..<] = [];
var g_clone_type_err:     AstSpan[>..<] = [];
var g_clone_cur_trace:    AstSpan       = AstSpan {};
var g_clone_node_trace:   AstSpan[>..<] = [];
var g_clone_track_origin: bool          = false;
var g_clone_origin:       u32[>..<]     = [];

fn clone_reset_errors() {
    g_clone_node_err.clear();
    g_clone_type_err.clear();
    g_clone_cur_trace = AstSpan {};
    g_clone_node_trace.clear();
    g_clone_origin.clear();
}

fn clone_origin_of(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    if nid < g_clone_origin.len {
        let o = g_clone_origin[nid as i64];
        if o != NO_ID { return o; }
    }
    return nid;
}

fn clone_set_origin(cid: u32, orig: u32) {
    if cid == NO_ID || orig == NO_ID { return; }
    let root = clone_origin_of(orig);
    let idx = cid as i64;
    while g_clone_origin.len <= idx { g_clone_origin.push(NO_ID); }
    g_clone_origin[idx] = root;
}

fn clone_get_node_trace(nid: u32) -> AstSpan {
    if nid == NO_ID || nid >= g_clone_node_trace.len { return AstSpan {}; }
    return g_clone_node_trace[nid as i64];
}

fn clone_set_node_trace(nid: u32, tr: AstSpan) {
    if tr.len == 0 || nid == NO_ID { return; }
    let idx = nid as i64;
    while g_clone_node_trace.len <= idx { g_clone_node_trace.push(AstSpan {}); }
    g_clone_node_trace[idx] = tr;
}

fn clone_set_node_err(nid: u32, msg: AstSpan) {
    let idx = nid as i64;
    while g_clone_node_err.len <= idx { g_clone_node_err.push(AstSpan {}); }
    g_clone_node_err[idx] = msg;
}

fn clone_set_type_err(tid: u32, msg: AstSpan) {
    let idx = tid as i64;
    while g_clone_type_err.len <= idx { g_clone_type_err.push(AstSpan {}); }
    g_clone_type_err[idx] = msg;
}

fn clone_find_arg(bid: i32) -> i64 {
    if bid == 0 || !g_clone_active { return -1; }
    var i: i64 = 0;
    while i < g_clone_args.len {
        if g_clone_args[i].binding == bid { return i; }
        i += 1;
    }
    return -1;
}

fn clone_find_fn(fid: u32) -> u32 {
    var i: i64 = 0;
    while i < g_clone_fn_map.len {
        if g_clone_fn_map[i].from_fn == fid { return g_clone_fn_map[i].to_fn; }
        i += 1;
    }
    return NO_ID;
}

recursive fn comp_clone_type(tid: u32) -> u32 {
    if tid == NO_ID || !g_clone_active { return tid; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_GENERIC {
        let ai = clone_find_arg(t.ebind);
        if ai >= 0 {
            let arg = g_clone_args[ai];
            if arg.type_id == NO_ID {
                var nt = t;
                nt.ebind = 0;
                nt.detail_id = NO_ID;
                let nid = ast_new_type(nt);
                g_clone_msg.clear();
                g_clone_msg.append("const for binding ");
                g_clone_msg.append(ast_str(t.name));
                g_clone_msg.append(" is not a type");
                clone_set_type_err(nid, ast_text_add(g_clone_msg[..]));
                return nid;
            }
            var b_id = arg.type_id;
            if t.args_len > 0 {
                if !arg.nominal {
                    var nt = t;
                    nt.ebind = 0;
                    nt.detail_id = NO_ID;
                    let nid = ast_new_type(nt);
                    clone_set_type_err(nid, ast_text_add("const for type binding takes no type arguments"));
                    return nid;
                }
                let tbase = g_tmp_types.len;
                var i: u32 = 0;
                while i < t.args_len {
                    g_tmp_types.push(comp_clone_type(g_ast_type_ids[(t.args_off + i) as i64]));
                    i += 1;
                }
                let aoff, alen = ast_commit_types(tbase);
                var bt = g_ast_types[b_id as i64];
                bt.line = t.line;
                bt.col = t.col;
                bt.fileidx = t.fileidx;
                bt.args_off = aoff;
                bt.args_len = alen;
                bt.detail_id = NO_ID;
                b_id = ast_new_type(bt);
            }
            if (t.flags & TYF_VARMODE) != 0 {
                if g_ast_types[b_id as i64].kind != TY_ENUM {
                    var nt = t;
                    nt.ebind = 0;
                    nt.detail_id = NO_ID;
                    let nid = ast_new_type(nt);
                    clone_set_type_err(nid, ast_text_add("variable mode requires an ADT type"));
                    return nid;
                }
                var bt = g_ast_types[b_id as i64];
                bt.flags = bt.flags | TYF_VARMODE;
                bt.detail_id = NO_ID;
                b_id = ast_new_type(bt);
            }
            if (t.flags & TYF_CONST) != 0 && (g_ast_types[b_id as i64].flags & TYF_CONST) == 0 {
                var bt = g_ast_types[b_id as i64];
                bt.flags = bt.flags | TYF_CONST;
                b_id = ast_new_type(bt);
            }
            return b_id;
        }
    }

    let k = t.kind;
    if k == TY_INT || k == TY_FLT || k == TY_BOOL || k == TY_VOID {
        return tid;
    }
    var nt = t;
    nt.detail_id = NO_ID;
    if k == TY_GENERIC || k == TY_UNRESOLVED || k == TY_STRUCT || k == TY_ENUM ||
       k == TY_SPEC_SEQ || k == TY_SPEC_MAP {
        if t.args_len > 0 {
            let tbase = g_tmp_types.len;
            var i: u32 = 0;
            while i < t.args_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(t.args_off + i) as i64]));
                i += 1;
            }
            let aoff, alen = ast_commit_types(tbase);
            nt.args_off = aoff;
            nt.args_len = alen;
            if k == TY_SPEC_SEQ && alen > 0 { nt.sub = g_ast_type_ids[aoff as i64]; }
        }
        return ast_new_type(nt);
    }
    if k == TY_ARRAY {
        nt.sub = comp_clone_type(t.sub);
        nt.size_expr = comp_clone_node(t.size_expr);
        return ast_new_type(nt);
    }
    if k == TY_SLICE || k == TY_REF || k == TY_VARIANT {
        nt.sub = comp_clone_type(t.sub);
        return ast_new_type(nt);
    }
    if k == TY_FN || k == TY_CALLABLE {
        if t.args_len > 0 {
            let abase = g_tmp_types.len;
            var i: u32 = 0;
            while i < t.args_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(t.args_off + i) as i64]));
                i += 1;
            }
            let aoff, alen = ast_commit_types(abase);
            nt.args_off = aoff;
            nt.args_len = alen;
        }
        if t.rets_len > 0 {
            let rbase = g_tmp_types.len;
            var i: u32 = 0;
            while i < t.rets_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(t.rets_off + i) as i64]));
                i += 1;
            }
            let roff, rlen = ast_commit_types(rbase);
            nt.rets_off = roff;
            nt.rets_len = rlen;
        }
        if k == TY_CALLABLE {
            nt.size_expr = comp_clone_node(t.size_expr);
        }
        return ast_new_type(nt);
    }
    if k == TY_TASK {
        if t.rets_len > 0 {
            let rbase = g_tmp_types.len;
            var i: u32 = 0;
            while i < t.rets_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(t.rets_off + i) as i64]));
                i += 1;
            }
            let roff, rlen = ast_commit_types(rbase);
            nt.rets_off = roff;
            nt.rets_len = rlen;
        }
        return ast_new_type(nt);
    }
    return tid;
}

recursive fn comp_clone_inits(ioff: u32, ilen: u32) -> u32, u32 {
    if ilen == 0 { return 0, 0; }
    let ibase = g_tmp_inits.len;
    var i: u32 = 0;
    while i < ilen {
        var fi = g_ast_inits[(ioff + i) as i64];
        fi.val = comp_clone_node(fi.val);
        let ai = clone_find_arg(fi.ebind);
        if ai >= 0 {
            fi.name = g_clone_args[ai].field;
            fi.accessor_owner = g_clone_args[ai].owner;
            fi.ebind = 0;
        }
        g_tmp_inits.push(fi);
        i += 1;
    }
    return ast_commit_inits(ibase);
}

recursive fn comp_clone_arms(aoff: u32, alen: u32) -> u32, u32 {
    if alen == 0 { return 0, 0; }
    let abase = g_tmp_arms.len;
    var i: u32 = 0;
    while i < alen {
        var arm = g_ast_arms[(aoff + i) as i64];
        arm.expansion = comp_clone_node(arm.expansion);
        arm.guard_expr = comp_clone_node(arm.guard_expr);
        if arm.items_len > 0 {
            let pbase = g_tmp_patitems.len;
            var j: u32 = 0;
            while j < arm.items_len {
                var pi = g_ast_patitems[(arm.items_off + j) as i64];
                if pi.lo != NO_ID {
                    let lon = g_ast_nodes[pi.lo as i64];
                    let ai = if lon.kind == NK_IDENT { clone_find_arg(lon.ebind) } else { -1 };
                    if ai >= 0 && g_clone_args[ai].variant.len > 0 {
                        let nid = ast_new_node(AstNode {
                            kind:     NK_IDENT,
                            fileidx:  lon.fileidx,
                            line:     lon.line,
                            col:      lon.col,
                            end_line: lon.end_line,
                            end_col:  lon.end_col,
                            text:     g_clone_args[ai].variant,
                        });
                        pi.lo = nid;
                        let vt = g_clone_args[ai].type_id;
                        if vt != NO_ID && g_ast_types[vt as i64].kind == TY_VARIANT {
                            pi.variant_owner = g_ast_types[vt as i64].sub;
                        }
                    } else {
                        pi.lo = comp_clone_node(pi.lo);
                    }
                }
                pi.hi = comp_clone_node(pi.hi);
                g_tmp_patitems.push(pi);
                j += 1;
            }
            let poff, plen = ast_commit_patitems(pbase);
            arm.items_off = poff;
            arm.items_len = plen;
        }
        arm.body = comp_clone_node(arm.body);
        g_tmp_arms.push(arm);
        i += 1;
    }
    return ast_commit_arms(abase);
}

recursive fn comp_clone_node_list(off: u32, len: u32) -> u32, u32 {
    if len == 0 || len == NO_ID || off == NO_ID { return 0, 0; }
    let base = g_tmp_nodes.len;
    var i: u32 = 0;
    while i < len {
        g_tmp_nodes.push(comp_clone_node(g_ast_node_ids[(off + i) as i64]));
        i += 1;
    }
    return ast_commit_nodes(base);
}

recursive fn comp_clone_node(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let cid = comp_clone_node_inner(nid);
    if cid != NO_ID {
        let tr = if g_clone_active && g_clone_cur_trace.len > 0 { g_clone_cur_trace } else { clone_get_node_trace(nid) };
        if tr.len > 0 { clone_set_node_trace(cid, tr); }
        if g_clone_track_origin { clone_set_origin(cid, clone_origin_of(nid)); }
    }
    return cid;
}

recursive fn comp_clone_node_inner(nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if g_clone_active {
        g_clone_nodes += 1;
        if g_clone_nodes > EXPANSION_MAX_NODES && !g_clone_overflow {
            g_clone_overflow = true;
            g_clone_err_line = n.line;
            g_clone_err_col = n.col;
            g_clone_err_file = n.fileidx;
            return NO_ID;
        }
        if g_clone_overflow { return NO_ID; }
        if n.kind == NK_IDENT {
            let ai = clone_find_arg(n.ebind);
            if ai >= 0 {
                let arg = g_clone_args[ai];
                if arg.value == NO_ID {
                    var nn = n;
                    nn.ebind = 0;
                    let cid = ast_new_node(nn);
                    g_clone_msg.clear();
                    g_clone_msg.append("const for binding ");
                    g_clone_msg.append(ast_str(n.text));
                    if arg.variant.len == 0 {
                        g_clone_msg.append(" is not a value (or a callable function)");
                    } else {
                        g_clone_msg.append(" is the variant ");
                        g_clone_msg.append(ast_str(arg.variant));
                        g_clone_msg.append(", which has a payload: construct it with ");
                        g_clone_msg.append(ast_str(n.text));
                        g_clone_msg.append(" { ... }");
                    }
                    clone_set_node_err(cid, ast_text_add(g_clone_msg[..]));
                    return cid;
                }
                let cid = comp_clone_node(arg.value);
                if cid != NO_ID {
                    g_ast_nodes[cid as i64].line = n.line;
                    g_ast_nodes[cid as i64].col = n.col;
                    g_ast_nodes[cid as i64].end_line = n.end_line;
                    g_ast_nodes[cid as i64].end_col = n.end_col;
                    g_ast_nodes[cid as i64].fileidx = n.fileidx;
                }
                return cid;
            }
        }
    }

    var nn = n;
    let k = n.kind;
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_IDENT || k == NK_NULLLIT || k == NK_SELFREF || k == NK_CONTINUE ||
       k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL {
        return ast_new_node(nn);
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            nn.c = comp_clone_node(n.c);
        } else if (n.flags & NF_FLAG0) != 0 {
            nn.a = comp_clone_node(n.a);
            nn.b = comp_clone_node(n.b);
        } else {
            let lo, ll = comp_clone_node_list(n.a, n.b);
            nn.a = lo;
            nn.b = ll;
        }
        return ast_new_node(nn);
    }
    if k == NK_STRUCTLIT {
        var sd = g_ast_slits[n.b as i64];
        sd.type_id = comp_clone_type(sd.type_id);
        let io, il = comp_clone_inits(sd.inits_off, sd.inits_len);
        sd.inits_off = io;
        sd.inits_len = il;
        sd.spread = comp_clone_node(sd.spread);
        let sid = g_ast_slits.len as u32;
        g_ast_slits.push(sd);
        nn.b = sid;
        return ast_new_node(nn);
    }
    if k == NK_UNARY || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
       k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC {
        nn.a = comp_clone_node(n.a);
        return ast_new_node(nn);
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR ||
       k == NK_ASSIGN {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_node(n.b);
        return ast_new_node(nn);
    }
    if k == NK_WHILE {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_node(n.b);
        nn.c = comp_clone_node(n.c);
        if n.ebind > 0 && n.ebind - 1 < g_ast_loop_invs.len {
            let lr = g_ast_loop_invs[n.ebind - 1];
            let cbase = g_tmp_contracts.len;
            var ci: u32 = 0;
            while ci < lr.invs_len {
                var ct = g_ast_contracts[(lr.invs_off + ci) as i64];
                ct.expr = comp_clone_node(ct.expr);
                g_tmp_contracts.push(ct);
                ci += 1;
            }
            let ioff, ilen = ast_commit_contracts(cbase);
            g_ast_loop_invs.push(AstLoopInvRange { invs_off: ioff, invs_len: ilen });
            nn.ebind = g_ast_loop_invs.len as i32;
        }
        return ast_new_node(nn);
    }
    if k == NK_QUANT {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_node(n.b);
        nn.c = comp_clone_node(n.c);
        return ast_new_node(nn);
    }
    if k == NK_PROVE_BY {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_node(n.b);
        return ast_new_node(nn);
    }
    if k == NK_REVEAL || k == NK_BROADCAST_USE || k == NK_TRY_PROP || k == NK_FAIL || k == NK_PROVIDE {
        nn.a = comp_clone_node(n.a);
        return ast_new_node(nn);
    }
    if k == NK_CATCH {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_node(n.b);
        return ast_new_node(nn);
    }
    if k == NK_DOT {
        nn.a = comp_clone_node(n.a);
        if n.b != NO_ID { nn.b = comp_clone_type(n.b); }
        if n.c != NO_ID {
            nn.c = comp_clone_type(n.c);
        } else if g_clone_active && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let ai = clone_find_arg(g_ast_nodes[n.a as i64].ebind);
            if ai >= 0 && g_clone_args[ai].nominal && g_clone_args[ai].type_id != NO_ID &&
               g_ast_types[g_clone_args[ai].type_id as i64].kind == TY_ENUM {
                nn.c = g_clone_args[ai].type_id;
            }
        }
        let ai = clone_find_arg(n.ebind);
        if ai >= 0 {
            nn.text = g_clone_args[ai].field;
            nn.b = g_clone_args[ai].owner;
            nn.ebind = 0;
        }
        return ast_new_node(nn);
    }
    if k == NK_CALL {
        var cd = g_ast_calls[n.b as i64];
        nn.a = comp_clone_node(n.a);
        if cd.tyargs_len > 0 && g_clone_active {
            let tbase = g_tmp_types.len;
            var i: u32 = 0;
            while i < cd.tyargs_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(cd.tyargs_off + i) as i64]));
                i += 1;
            }
            let to, tl = ast_commit_types(tbase);
            cd.tyargs_off = to;
            cd.tyargs_len = tl;
        }
        let ao, al = comp_clone_node_list(cd.args_off, cd.args_len);
        cd.args_off = ao;
        cd.args_len = al;
        cd.trailing = comp_clone_node(cd.trailing);
        let cid = g_ast_calls.len as u32;
        g_ast_calls.push(cd);
        nn.b = cid;
        return ast_new_node(nn);
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_node(n.b);
        nn.c = comp_clone_node(n.c);
        return ast_new_node(nn);
    }
    if k == NK_ASCAST {
        nn.a = comp_clone_node(n.a);
        nn.b = comp_clone_type(n.b);
        return ast_new_node(nn);
    }
    if k == NK_BLOCK {
        let so, sl = comp_clone_node_list(n.a, n.b);
        nn.a = so;
        nn.b = sl;
        nn.c = comp_clone_node(n.c);
        return ast_new_node(nn);
    }
    if k == NK_MATCHEXPR {
        nn.a = comp_clone_node(n.a);
        let ao, al = comp_clone_arms(n.b, n.c);
        nn.b = ao;
        nn.c = al;
        return ast_new_node(nn);
    }
    if k == NK_FORLOOP {
        var fd = g_ast_fors[n.b as i64];
        fd.var_type = comp_clone_type(fd.var_type);
        fd.idx_type = comp_clone_type(fd.idx_type);
        fd.iter = comp_clone_node(fd.iter);
        fd.body = comp_clone_node(fd.body);
        if fd.invs_len > 0 {
            let cbase = g_tmp_contracts.len;
            var ci: u32 = 0;
            while ci < fd.invs_len {
                var ct = g_ast_contracts[(fd.invs_off + ci) as i64];
                ct.expr = comp_clone_node(ct.expr);
                g_tmp_contracts.push(ct);
                ci += 1;
            }
            let ioff, ilen = ast_commit_contracts(cbase);
            fd.invs_off = ioff;
            fd.invs_len = ilen;
        }
        let fid = g_ast_fors.len as u32;
        g_ast_fors.push(fd);
        nn.b = fid;
        return ast_new_node(nn);
    }
    if k == NK_RETURN {
        let vo, vl = comp_clone_node_list(n.a, n.b);
        nn.a = vo;
        nn.b = vl;
        return ast_new_node(nn);
    }
    if k == NK_FUNVAL {
        var fv = g_ast_funvals[n.b as i64];
        if fv.params_len > 0 && g_clone_active {
            let pbase = g_tmp_params.len;
            var i: u32 = 0;
            while i < fv.params_len {
                var pm = g_ast_params[(fv.params_off + i) as i64];
                pm.type_id = comp_clone_type(pm.type_id);
                g_tmp_params.push(pm);
                i += 1;
            }
            let po, pl = ast_commit_params(pbase);
            fv.params_off = po;
            fv.params_len = pl;
        }
        fv.body = comp_clone_node(fv.body);
        let fvid = g_ast_funvals.len as u32;
        g_ast_funvals.push(fv);
        nn.b = fvid;
        return ast_new_node(nn);
    }
    if k == NK_VARDECL {
        var vdd = g_ast_vardecls[n.b as i64];
        vdd.type_id = comp_clone_type(vdd.type_id);
        let io, il = comp_clone_node_list(vdd.inits_off, vdd.inits_len);
        vdd.inits_off = io;
        vdd.inits_len = il;
        let vid = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(vdd);
        nn.b = vid;
        return ast_new_node(nn);
    }
    if k == NK_FNDECL {
        if !g_clone_active { return ast_new_node(nn); }
        let old_id = n.a;
        var sf = g_ast_fns[old_id as i64];
        let new_id = g_ast_fns.len as u32;
        g_ast_fns.push(sf);
        g_clone_fn_map.push(CloneFnMap { from_fn: old_id, to_fn: new_id });
        let mapped_outer = clone_find_fn(sf.outer_fn);
        if mapped_outer != NO_ID { sf.outer_fn = mapped_outer; }
        if sf.generics_len > 0 {
            let gbase = g_tmp_gparams.len;
            var i: u32 = 0;
            while i < sf.generics_len {
                var gp = g_ast_gparams[(sf.generics_off + i) as i64];
                gp.bound = comp_clone_type(gp.bound);
                g_tmp_gparams.push(gp);
                i += 1;
            }
            let go, gl = ast_commit_gparams(gbase);
            sf.generics_off = go;
            sf.generics_len = gl;
        }
        if sf.params_len > 0 {
            let pbase = g_tmp_params.len;
            var i: u32 = 0;
            while i < sf.params_len {
                var pm = g_ast_params[(sf.params_off + i) as i64];
                pm.type_id = comp_clone_type(pm.type_id);
                pm.default_val = comp_clone_node(pm.default_val);
                g_tmp_params.push(pm);
                i += 1;
            }
            let po, pl = ast_commit_params(pbase);
            sf.params_off = po;
            sf.params_len = pl;
        }
        if sf.rets_len > 0 {
            let rbase = g_tmp_types.len;
            var i: u32 = 0;
            while i < sf.rets_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(sf.rets_off + i) as i64]));
                i += 1;
            }
            let ro, rl = ast_commit_types(rbase);
            sf.rets_off = ro;
            sf.rets_len = rl;
        }
        sf.body = comp_clone_node(sf.body);
        g_ast_fns[new_id as i64] = sf;
        nn.a = new_id;
        return ast_new_node(nn);
    }
    if k == NK_CONSTFOR {
        var cf = g_ast_cfs[n.b as i64];
        if cf.types_len > 0 && g_clone_active {
            let tbase = g_tmp_types.len;
            var i: u32 = 0;
            while i < cf.types_len {
                g_tmp_types.push(comp_clone_type(g_ast_type_ids[(cf.types_off + i) as i64]));
                i += 1;
            }
            let to, tl = ast_commit_types(tbase);
            cf.types_off = to;
            cf.types_len = tl;
        }
        let co, cl = comp_clone_node_list(cf.constants_off, cf.constants_len);
        cf.constants_off = co;
        cf.constants_len = cl;
        cf.body = comp_clone_node(cf.body);
        let io, il = comp_clone_inits(cf.inits_off, cf.inits_len);
        cf.inits_off = io;
        cf.inits_len = il;
        let ao, al = comp_clone_arms(cf.arms_off, cf.arms_len);
        cf.arms_off = ao;
        cf.arms_len = al;
        let cfid = g_ast_cfs.len as u32;
        g_ast_cfs.push(cf);
        nn.b = cfid;
        return ast_new_node(nn);
    }
    if k == NK_CONSTQUERY {
        if n.op == Q_SAME {
            nn.a = comp_clone_type(n.a);
            nn.b = comp_clone_type(n.b);
        } else {
            let ai = clone_find_arg(n.ebind);
            if ai >= 0 {
                nn.a = g_clone_args[ai].owner;
                nn.text = g_clone_args[ai].field;
                nn.ebind = 0;
            }
        }
        return ast_new_node(nn);
    }
    if k == NK_CONSTIF {
        let cbase = g_tmp_cibr.len;
        var i: u32 = 0;
        while i < n.b {
            var br = g_ast_cibr[(n.a + i) as i64];
            br.cond = comp_clone_node(br.cond);
            br.body = comp_clone_node(br.body);
            let io, il = comp_clone_inits(br.inits_off, br.inits_len);
            br.inits_off = io;
            br.inits_len = il;
            let ao, al = comp_clone_arms(br.arms_off, br.arms_len);
            br.arms_off = ao;
            br.arms_len = al;
            g_tmp_cibr.push(br);
            i += 1;
        }
        let bo, bl = ast_commit_cibr(cbase);
        nn.a = bo;
        nn.b = bl;
        return ast_new_node(nn);
    }
    return ast_new_node(nn);
}
