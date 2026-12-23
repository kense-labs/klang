// Pure-K self-hosted compiler — AST lowering for async functions & decorator
// task layers (`src/async_lower.h`).

import strutil;
import .token;
import .ast;
import .clone;

var g_al_buf: u8[>..<] = [];

fn al_make_name(prefix: AstSpan, suffix: const u8[:]) -> AstSpan {
    g_al_buf.clear();
    g_al_buf.append(ast_str(prefix));
    g_al_buf.append(suffix);
    return ast_text_add(g_al_buf[..]);
}

fn al_error(fileidx: i32, line: u32, col: u32, msg: const u8[:]) {
    g_ast_diags.push(AstDiag {
        msg:     ast_text_add(msg),
        fileidx: fileidx,
        line:    line,
        col:     col,
    });
}

fn al_named_call(nid: u32, name: const u8[:]) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_CALL || n.a == NO_ID { return NO_ID; }
    let callee = g_ast_nodes[n.a as i64];
    if callee.kind == NK_IDENT && ast_span_eq_str(callee.text, name) {
        return nid;
    }
    return NO_ID;
}

// Generic child walker for async_lower (reparent & await scan/lower).
// mode: 0 = reparent nested fns (`from_fn` -> `to_fn`)
//       1 = scan for `task#await` (sets `g_al_structured` / `g_al_err`)
//       2 = lower `task#await` calls (using `g_al_sf`, `g_al_cont`, `g_al_gen_off`, `g_al_gen_len`)
//       3 = check ContainsAwaitExpr (sets `g_al_found`)
var g_al_from_fn:    u32     = NO_ID;
var g_al_to_fn:      u32     = NO_ID;
var g_al_sf:         u32     = NO_ID;
var g_al_cont:       u32     = NO_ID;
var g_al_ns:         AstSpan = AstSpan {};
var g_al_gen_off:    u32     = 0;
var g_al_gen_len:    u32     = 0;
var g_al_structured: bool    = false;
var g_al_found:      bool    = false;
var g_al_err:        bool    = false;

recursive fn al_walk_children(nid: u32, mode: u8) {
    if nid == NO_ID { return; }
    if (mode == 1 || mode == 2) && g_al_err { return; }
    if mode == 3 && g_al_found { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            al_walk(n.c, mode);
        } else if (n.flags & NF_FLAG0) != 0 {
            al_walk(n.a, mode);
            al_walk(n.b, mode);
        } else {
            var i: u32 = 0;
            while i < n.b {
                al_walk(g_ast_node_ids[(n.a + i) as i64], mode);
                i += 1;
            }
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            al_walk(g_ast_inits[(sd.inits_off + i) as i64].val, mode);
            i += 1;
        }
        al_walk(sd.spread, mode);
        return;
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_EARLYBLOCK ||
       k == NK_LOOPEXPR || k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC ||
       k == NK_TRY_PROP || k == NK_FAIL || k == NK_PROVIDE {
        al_walk(n.a, mode);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE || k == NK_ASSIGN || k == NK_CATCH {
        al_walk(n.a, mode);
        al_walk(n.b, mode);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_IFEXPR {
        al_walk(n.a, mode);
        al_walk(n.b, mode);
        al_walk(n.c, mode);
        return;
    }
    if k == NK_CALL {
        al_walk(n.a, mode);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            al_walk(g_ast_node_ids[(cd.args_off + i) as i64], mode);
            i += 1;
        }
        al_walk(cd.trailing, mode);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            al_walk(g_ast_node_ids[(n.a + i) as i64], mode);
            i += 1;
        }
        al_walk(n.c, mode);
        return;
    }
    if k == NK_MATCHEXPR {
        al_walk(n.a, mode);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            if arm.expansion != NO_ID {
                al_walk(arm.expansion, mode);
            } else {
                var j: u32 = 0;
                while j < arm.items_len {
                    let pi = g_ast_patitems[(arm.items_off + j) as i64];
                    al_walk(pi.lo, mode);
                    al_walk(pi.hi, mode);
                    j += 1;
                }
                al_walk(arm.body, mode);
            }
            i += 1;
        }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        al_walk(fd.iter, mode);
        al_walk(fd.body, mode);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            al_walk(g_ast_node_ids[(n.a + i) as i64], mode);
            i += 1;
        }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            al_walk(g_ast_node_ids[(vd.inits_off + i) as i64], mode);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTFOR {
        let cf = g_ast_cfs[n.b as i64];
        var i: u32 = 0;
        while i < cf.constants_len {
            al_walk(g_ast_node_ids[(cf.constants_off + i) as i64], mode);
            i += 1;
        }
        al_walk(cf.body, mode);
        i = 0;
        while i < cf.inits_len {
            al_walk(g_ast_inits[(cf.inits_off + i) as i64].val, mode);
            i += 1;
        }
        i = 0;
        while i < cf.arms_len {
            let arm = g_ast_arms[(cf.arms_off + i) as i64];
            al_walk(arm.body, mode);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTIF {
        var i: u32 = 0;
        while i < n.b {
            let br = g_ast_cibr[(n.a + i) as i64];
            al_walk(br.cond, mode);
            al_walk(br.body, mode);
            var j: u32 = 0;
            while j < br.inits_len {
                al_walk(g_ast_inits[(br.inits_off + j) as i64].val, mode);
                j += 1;
            }
            j = 0;
            while j < br.arms_len {
                let arm = g_ast_arms[(br.arms_off + j) as i64];
                al_walk(arm.body, mode);
                j += 1;
            }
            i += 1;
        }
    }
}

recursive fn al_walk(nid: u32, mode: u8) {
    if nid == NO_ID { return; }
    if (mode == 1 || mode == 2) && g_al_err { return; }
    if mode == 3 && g_al_found { return; }
    let n = g_ast_nodes[nid as i64];
    if mode == 0 {
        if n.kind == NK_FNDECL {
            if g_ast_fns[n.a as i64].outer_fn == g_al_from_fn {
                g_ast_fns[n.a as i64].outer_fn = g_al_to_fn;
            }
            return;
        }
        al_walk_children(nid, 0);
        return;
    }
    if n.kind == NK_FNDECL || n.kind == NK_FUNVAL || n.kind == NK_DEFER {
        return;
    }
    if mode == 3 {
        if n.kind == NK_CALL {
            let cd = g_ast_calls[n.b as i64];
            if cd.task_await != TAW_NONE || al_named_call(nid, "task#await") != NO_ID {
                g_al_found = true;
                return;
            }
        }
        al_walk_children(nid, 3);
        return;
    }
    if n.kind == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if vd.inits_len == 1 && al_named_call(g_ast_node_ids[vd.inits_off as i64], "task#await") != NO_ID {
            let byref = (n.flags & NF_FLAG0) != 0;
            let isconst = (n.flags & NF_FLAG2) != 0;
            if byref || n.op != RU_NONE || isconst {
                al_error(n.fileidx, n.line, n.col, "an awaited result needs plain value bindings");
                g_al_err = true;
                return;
            }
        }
    }
    let aw = al_named_call(nid, "task#await");
    if aw == NO_ID {
        al_walk_children(nid, mode);
        return;
    }
    let cd_idx = g_ast_nodes[aw as i64].b as i64;
    let operand = g_ast_node_ids[g_ast_calls[cd_idx].args_off as i64];
    al_walk(operand, mode);
    if g_al_err { return; }
    if mode == 1 {
        g_al_structured = true;
        return;
    }
    // mode == 2: lower await call
    if g_al_cont != NO_ID {
        let next_id = al_named_call(operand, "next");
        if next_id != NO_ID {
            let ncd_idx = g_ast_nodes[next_id as i64].b as i64;
            let ncd = g_ast_calls[ncd_idx];
            if ncd.trailing != NO_ID || ncd.tyargs_len > 0 || ncd.args_len > 0 {
                let nn = g_ast_nodes[next_id as i64];
                al_error(nn.fileidx, nn.line, nn.col, "an async decorator continuation is awaited as await next()");
                g_al_err = true;
                return;
            }
            g_ast_calls[cd_idx].decorator_await = true;
            g_ast_calls[ncd_idx].task_stage = g_al_cont;
            g_ast_calls[ncd_idx].tyargs_off = g_al_gen_off;
            g_ast_calls[ncd_idx].tyargs_len = g_al_gen_len;
            let sf = g_ast_fns[g_al_sf as i64];
            let nn = g_ast_nodes[next_id as i64];
            let abase = g_tmp_nodes.len;
            var pi: u32 = 0;
            while pi < sf.params_len {
                let pm = g_ast_params[(sf.params_off + pi) as i64];
                let env_id = ast_new_node(AstNode {
                    kind:    NK_IDENT,
                    fileidx: nn.fileidx,
                    line:    nn.line,
                    col:     nn.col,
                    text:    ast_text_add("closure#env"),
                    ns:      g_al_ns,
                });
                let dot_id = ast_new_node(AstNode {
                    kind:    NK_DOT,
                    fileidx: nn.fileidx,
                    line:    nn.line,
                    col:     nn.col,
                    a:       env_id,
                    text:    pm.name,
                    ns:      g_al_ns,
                });
                g_tmp_nodes.push(dot_id);
                pi += 1;
            }
            let ao, al = ast_commit_nodes(abase);
            g_ast_calls[ncd_idx].args_off = ao;
            g_ast_calls[ncd_idx].args_len = al;
        }
    }
    let yld_id = al_named_call(operand, "yield_now");
    if yld_id != NO_ID {
        let ycd = g_ast_calls[g_ast_nodes[yld_id as i64].b as i64];
        if ycd.trailing != NO_ID || ycd.tyargs_len > 0 || ycd.args_len > 1 {
            al_error(n.fileidx, n.line, n.col, "yield_now expects at most one argument");
            g_al_err = true;
            return;
        }
        g_ast_calls[cd_idx].task_await = TAW_YIELD;
        g_ast_calls[cd_idx].args_off = ycd.args_off;
        g_ast_calls[cd_idx].args_len = ycd.args_len;
    } else {
        g_ast_calls[cd_idx].task_await = TAW_CHILD;
        let dot_id = ast_new_node(AstNode {
            kind:    NK_DOT,
            fileidx: n.fileidx,
            line:    n.line,
            col:     n.col,
            a:       operand,
            text:    ast_text_add("task#await_result"),
            ns:      g_al_ns,
        });
        g_ast_nodes[aw as i64].a = dot_id;
        g_ast_calls[cd_idx].args_off = 0;
        g_ast_calls[cd_idx].args_len = 0;
    }
}

fn comp_contains_await(nid: u32) -> bool {
    g_al_found = false;
    al_walk(nid, 3);
    return g_al_found;
}

fn al_empty_body(body_id: u32) -> u32 {
    let b = g_ast_nodes[body_id as i64];
    return ast_new_node(AstNode {
        kind:     NK_BLOCK,
        fileidx:  b.fileidx,
        line:     b.line,
        col:      b.col,
        end_line: b.end_line,
        end_col:  b.end_col,
        a:        0,
        b:        0,
        c:        NO_ID,
    });
}

fn al_make_helper(sf_id: u32, prefix: AstSpan, suffix: const u8[:], receiver: const u8[:],
                  arg_ty: u32, rets_off: u32, rets_len: u32, body_id: u32) -> u32 {
    let sf = g_ast_fns[sf_id as i64];
    let hname = al_make_name(prefix, suffix);
    let pbase = g_tmp_params.len;
    g_tmp_params.push(AstParam {
        name:    ast_text_add(receiver),
        line:    sf.line,
        col:     sf.col,
        type_id: arg_ty,
    });
    let po, pl = ast_commit_params(pbase);
    let blk = al_empty_body(body_id);
    let fid = g_ast_fns.len as u32;
    let hflags: u32 = if rets_len > 0 { FNF_HAS_RETS } else { 0 };
    g_ast_fns.push(AstFn {
        name:         hname,
        qname:        hname,
        line:         sf.line,
        col:          sf.col,
        end_line:     sf.end_line,
        end_col:      sf.end_col,
        fileidx:      sf.fileidx,
        flags:        hflags,
        generics_off: sf.generics_off,
        generics_len: sf.generics_len,
        params_off:   po,
        params_len:   pl,
        rets_off:     rets_off,
        rets_len:     rets_len,
        body:         blk,
    });
    return fid;
}

fn al_push_bind_stmts(sf_id: u32) {
    let sf = g_ast_fns[sf_id as i64];
    var i: u32 = 0;
    while i < sf.params_len {
        let pm = g_ast_params[(sf.params_off + i) as i64];
        let env_id = ast_new_node(AstNode {
            kind:    NK_IDENT,
            fileidx: sf.fileidx,
            line:    sf.line,
            col:     sf.col,
            text:    ast_text_add("closure#env"),
            ns:      sf.ns,
        });
        let dot_id = ast_new_node(AstNode {
            kind:    NK_DOT,
            fileidx: sf.fileidx,
            line:    pm.line,
            col:     pm.col,
            a:       env_id,
            text:    pm.name,
            ns:      sf.ns,
        });
        let nbase = g_tmp_spans.len;
        g_tmp_spans.push(pm.name);
        let noff, nlen = ast_commit_spans(nbase);
        let ibase = g_tmp_nodes.len;
        g_tmp_nodes.push(dot_id);
        let ioff, ilen = ast_commit_nodes(ibase);
        let vidx = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(AstVarDeclData {
            names_off: noff,
            names_len: nlen,
            inits_off: ioff,
            inits_len: ilen,
            type_id:   pm.type_id,
        });
        let vflags: u16 = if pm.is_var { NF_FLAG1 } else { 0 };
        let vid = ast_new_node(AstNode {
            kind:    NK_VARDECL,
            flags:   vflags,
            fileidx: sf.fileidx,
            line:    pm.line,
            col:     pm.col,
            b:       vidx,
        });
        g_tmp_nodes.push(vid);
        i += 1;
    }
}

fn al_clone_exp(nid: u32, map_from: u32, map_to: u32) -> u32 {
    let saved_act = g_clone_active;
    let saved_cnt = g_clone_nodes;
    let saved_ov = g_clone_overflow;
    let saved_args = g_clone_args.len;
    let saved_fmap = g_clone_fn_map.len;
    g_clone_active = true;
    g_clone_nodes = 0;
    g_clone_overflow = false;
    if map_from != NO_ID {
        g_clone_fn_map.push(CloneFnMap { from_fn: map_from, to_fn: map_to });
    }
    let res = comp_clone_node(nid);
    if g_clone_args.len > saved_args { g_clone_args.pop_n(g_clone_args.len - saved_args); }
    if g_clone_fn_map.len > saved_fmap { g_clone_fn_map.pop_n(g_clone_fn_map.len - saved_fmap); }
    g_clone_active = saved_act;
    g_clone_nodes = saved_cnt;
    g_clone_overflow = saved_ov;
    return res;
}

fn al_reparent(from_fn: u32, to_fn: u32) {
    g_al_from_fn = from_fn;
    g_al_to_fn = to_fn;
    al_walk_children(g_ast_fns[to_fn as i64].body, 0);
}

fn comp_lower_async_fn(fn_id: u32) -> bool {
    let sf = g_ast_fns[fn_id as i64];
    if sf.body == NO_ID || sf.async_body != NO_ID { return true; }
    let saved_fidx = g_cur_fileidx;
    g_cur_fileidx = sf.fileidx;

    var pi: u32 = 0;
    while pi < sf.params_len {
        if g_ast_params[(sf.params_off + pi) as i64].type_id == NO_ID {
            al_error(sf.fileidx, sf.line, sf.col, "async fn needs typed parameters");
            g_cur_fileidx = saved_fidx;
            return false;
        }
        pi += 1;
    }
    if ast_span_eq_str(sf.name, "main") && sf.ns.len == 0 &&
       (sf.params_len > 0 || sf.rets_len > 0 || sf.generics_len > 0) {
        al_error(sf.fileidx, sf.line, sf.col, "async fn main() takes no parameters and returns nothing");
        g_cur_fileidx = saved_fidx;
        return false;
    }

    let body = sf.body;
    let cont = if sf.deco_result_source != NO_ID { sf.deco_next } else { NO_ID };
    g_al_buf.clear();
    g_al_buf.append("task#");
    sh_append_i64(g_al_buf, g_ast_structs.len);
    let prefix = ast_text_add(g_al_buf[..]);

    // Build generic type arguments matching sf.generics
    let gbase = g_tmp_types.len;
    var gi: u32 = 0;
    while gi < sf.generics_len {
        let gp = g_ast_gparams[(sf.generics_off + gi) as i64];
        let gt = ast_new_type(AstType {
            kind:    TY_GENERIC,
            fileidx: sf.fileidx as i16,
            line:    gp.line,
            col:     gp.col,
            name:    gp.name,
            ns:      sf.ns,
        });
        g_tmp_types.push(gt);
        gi += 1;
    }
    let gen_off, gen_len = ast_commit_types(gbase);

    // Create initial frame struct
    let fbase = g_tmp_fields.len;
    if sf.params_len == 0 {
        let u8_ty = ast_new_type(AstType {
            kind:    TY_INT,
            storage: IS_U8,
            fileidx: sf.fileidx as i16,
            line:    sf.line,
            col:     sf.col,
        });
        g_tmp_fields.push(AstField {
            name:    ast_text_add("task#empty"),
            line:    sf.line,
            col:     sf.col,
            type_id: u8_ty,
        });
    } else {
        pi = 0;
        while pi < sf.params_len {
            let pm = g_ast_params[(sf.params_off + pi) as i64];
            g_tmp_fields.push(AstField {
                name:    pm.name,
                line:    pm.line,
                col:     pm.col,
                type_id: pm.type_id,
            });
            pi += 1;
        }
    }
    let foff, flen = ast_commit_fields(fbase);
    let frame_name = al_make_name(prefix, "#initial");
    let frame_st = g_ast_structs.len as u32;
    g_ast_structs.push(AstStruct {
        name:         frame_name,
        qname:        frame_name,
        line:         sf.line,
        col:          sf.col,
        fileidx:      sf.fileidx,
        task_frame:   true,
        generics_off: sf.generics_off,
        generics_len: sf.generics_len,
        fields_off:   foff,
        fields_len:   flen,
    });
    let initial_ty = ast_new_type(AstType {
        kind:     TY_STRUCT,
        fileidx:  sf.fileidx as i16,
        line:     sf.line,
        col:      sf.col,
        sub:      frame_st,
        args_off: gen_off,
        args_len: gen_len,
    });

    // Create join helper
    let join_id = al_make_helper(fn_id, prefix, "#join", "task#value", initial_ty, sf.rets_off, sf.rets_len, body);
    g_ast_fns[join_id as i64].flags2 = g_ast_fns[join_id as i64].flags2 | FNF2_TASK_JOIN;
    g_ast_structs[frame_st as i64].task_join = join_id;

    // Leading defers
    let bn = g_ast_nodes[body as i64];
    var lead_cnt: u32 = 0;
    while lead_cnt < bn.b {
        let sid = g_ast_node_ids[(bn.a + lead_cnt) as i64];
        if g_ast_nodes[sid as i64].kind != NK_DEFER { break; }
        lead_cnt += 1;
    }
    if cont != NO_ID {
        g_ast_fns[join_id as i64].deco_result_source = sf.deco_result_source;
        let proto = g_ast_fns[sf.deco_result_source as i64].task_cleanup;
        if proto != NO_ID {
            let un_id = al_make_helper(fn_id, prefix, "#unstarted", "closure#env", initial_ty, 0, 0, body);
            g_ast_fns[un_id as i64].flags2 = g_ast_fns[un_id as i64].flags2 | FNF2_TASK_STAGE;
            if (g_ast_fns[proto as i64].flags & FNF_CHECKFREE) != 0 {
                g_ast_fns[un_id as i64].flags = g_ast_fns[un_id as i64].flags | FNF_CHECKFREE;
            }
            g_ast_fns[un_id as i64].body = al_clone_exp(g_ast_fns[proto as i64].body, proto, un_id);
            g_ast_fns[join_id as i64].task_cleanup = un_id;
        }
    } else if lead_cnt > 0 {
        let un_id = al_make_helper(fn_id, prefix, "#unstarted", "closure#env", initial_ty, 0, 0, body);
        g_ast_fns[un_id as i64].flags2 = g_ast_fns[un_id as i64].flags2 | FNF2_TASK_STAGE;
        if (sf.flags & FNF_CHECKFREE) != 0 {
            g_ast_fns[un_id as i64].flags = g_ast_fns[un_id as i64].flags | FNF_CHECKFREE;
        }
        let sbase = g_tmp_nodes.len;
        al_push_bind_stmts(fn_id);
        var di: u32 = 0;
        while di < lead_cnt {
            let did = g_ast_node_ids[(bn.a + di) as i64];
            g_tmp_nodes.push(al_clone_exp(did, NO_ID, NO_ID));
            di += 1;
        }
        let so, sl = ast_commit_nodes(sbase);
        let ublk = g_ast_fns[un_id as i64].body;
        g_ast_nodes[ublk as i64].a = so;
        g_ast_nodes[ublk as i64].b = sl;
        al_reparent(fn_id, un_id);
        g_ast_fns[join_id as i64].task_cleanup = un_id;
    }

    // Scan body for awaits
    g_al_sf = fn_id;
    g_al_cont = cont;
    g_al_ns = sf.ns;
    g_al_gen_off = gen_off;
    g_al_gen_len = gen_len;
    g_al_structured = cont != NO_ID;
    g_al_err = false;
    al_walk(body, 1);
    if g_al_err {
        g_cur_fileidx = saved_fidx;
        return false;
    }

    var stage_id = NO_ID;
    if g_al_structured {
        stage_id = al_make_helper(fn_id, prefix, "#flow", "closure#env", initial_ty, sf.rets_off, sf.rets_len, body);
        g_ast_fns[stage_id as i64].flags2 = g_ast_fns[stage_id as i64].flags2 | FNF2_TASK_STAGE | FNF2_TASK_FLOW;
        g_ast_fns[stage_id as i64].task_final_of = join_id;
        g_ast_fns[stage_id as i64].deco_layer = sf.deco_layer;
        g_ast_fns[stage_id as i64].deco_next = cont;
        if (sf.flags & FNF_CHECKFREE) != 0 {
            g_ast_fns[stage_id as i64].flags = g_ast_fns[stage_id as i64].flags | FNF_CHECKFREE;
        }
        let lowered = al_clone_exp(body, NO_ID, NO_ID);
        g_al_err = false;
        al_walk(lowered, 2);
        if g_al_err {
            g_cur_fileidx = saved_fidx;
            return false;
        }
        let sbase = g_tmp_nodes.len;
        if cont == NO_ID { al_push_bind_stmts(fn_id); }
        let bound = (g_tmp_nodes.len - sbase) as i32;
        let ln = g_ast_nodes[lowered as i64];
        var si: u32 = 0;
        while si < ln.b {
            g_tmp_nodes.push(g_ast_node_ids[(ln.a + si) as i64]);
            si += 1;
        }
        let so, sl = ast_commit_nodes(sbase);
        let sblk = g_ast_fns[stage_id as i64].body;
        g_ast_nodes[sblk as i64].a = so;
        g_ast_nodes[sblk as i64].b = sl;
        g_ast_nodes[sblk as i64].c = ln.c;
        if ln.ebind > 0 {
            g_ast_nodes[sblk as i64].ebind = ln.ebind + bound;
        }
        al_reparent(fn_id, stage_id);
    } else {
        stage_id = al_make_helper(fn_id, prefix, "#stage0", "closure#env", initial_ty, sf.rets_off, sf.rets_len, body);
        g_ast_fns[stage_id as i64].flags2 = g_ast_fns[stage_id as i64].flags2 | FNF2_TASK_STAGE;
        g_ast_fns[stage_id as i64].task_final_of = join_id;
        if (sf.flags & FNF_CHECKFREE) != 0 {
            g_ast_fns[stage_id as i64].flags = g_ast_fns[stage_id as i64].flags | FNF_CHECKFREE;
        }
        let sbase = g_tmp_nodes.len;
        al_push_bind_stmts(fn_id);
        let bound = (g_tmp_nodes.len - sbase) as i32;
        var si: u32 = 0;
        while si < bn.b {
            g_tmp_nodes.push(g_ast_node_ids[(bn.a + si) as i64]);
            si += 1;
        }
        let so, sl = ast_commit_nodes(sbase);
        let sblk = g_ast_fns[stage_id as i64].body;
        g_ast_nodes[sblk as i64].a = so;
        g_ast_nodes[sblk as i64].b = sl;
        g_ast_nodes[sblk as i64].c = bn.c;
        if bn.ebind > 0 {
            g_ast_nodes[sblk as i64].ebind = bn.ebind + bound;
        }
        al_reparent(fn_id, stage_id);
    }

    // Wire join->body->tail = stage(task#value)
    let jparam = g_ast_params[g_ast_fns[join_id as i64].params_off as i64];
    let arg_id = ast_new_node(AstNode {
        kind:    NK_IDENT,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        text:    jparam.name,
        ns:      sf.ns,
    });
    let abase = g_tmp_nodes.len;
    g_tmp_nodes.push(arg_id);
    let ao, al = ast_commit_nodes(abase);
    let callee_id = ast_new_node(AstNode {
        kind:    NK_IDENT,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        text:    g_ast_fns[stage_id as i64].name,
    });
    let cidx = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData {
        tyargs_off: gen_off,
        tyargs_len: gen_len,
        args_off:   ao,
        args_len:   al,
        task_stage: stage_id,
    });
    let call_id = ast_new_node(AstNode {
        kind:    NK_CALL,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        a:       callee_id,
        b:       cidx,
    });
    let jblk = g_ast_fns[join_id as i64].body;
    g_ast_nodes[jblk as i64].c = call_id;

    // Finish: rewrite sf body to construct `initial { ... }` and return `initial_ty`.
    let ibase = g_tmp_inits.len;
    if sf.params_len == 0 {
        let zero_idx = g_ast_i64s.len as u32;
        g_ast_i64s.push(0);
        let zero_id = ast_new_node(AstNode {
            kind:    NK_INTLIT,
            fileidx: sf.fileidx,
            line:    sf.line,
            col:     sf.col,
            a:       zero_idx,
            text:    ast_text_add("0"),
        });
        g_tmp_inits.push(AstFieldInit {
            name: ast_text_add("task#empty"),
            val:  zero_id,
        });
    } else {
        pi = 0;
        while pi < sf.params_len {
            let pm = g_ast_params[(sf.params_off + pi) as i64];
            let pid = ast_new_node(AstNode {
                kind:    NK_IDENT,
                fileidx: sf.fileidx,
                line:    pm.line,
                col:     pm.col,
                text:    pm.name,
                ns:      sf.ns,
            });
            g_tmp_inits.push(AstFieldInit {
                name: pm.name,
                val:  pid,
            });
            pi += 1;
        }
    }
    let ioff, ilen = ast_commit_inits(ibase);
    let sidx = g_ast_slits.len as u32;
    g_ast_slits.push(AstStructLitData {
        type_id:   initial_ty,
        inits_off: ioff,
        inits_len: ilen,
    });
    let lit_id = ast_new_node(AstNode {
        kind:    NK_STRUCTLIT,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        b:       sidx,
    });
    let new_body = al_empty_body(body);
    g_ast_nodes[new_body as i64].c = lit_id;

    let rbase = g_tmp_types.len;
    g_tmp_types.push(initial_ty);
    let nroff, nrlen = ast_commit_types(rbase);

    g_ast_fns[fn_id as i64].async_body = body;
    g_ast_fns[fn_id as i64].async_rets_off = sf.rets_off;
    g_ast_fns[fn_id as i64].async_rets_len = sf.rets_len;
    g_ast_fns[fn_id as i64].body = new_body;
    g_ast_fns[fn_id as i64].rets_off = nroff;
    g_ast_fns[fn_id as i64].rets_len = nrlen;
    g_ast_fns[fn_id as i64].flags = g_ast_fns[fn_id as i64].flags | FNF_HAS_RETS;
    g_ast_has_ownership = true;
    g_cur_fileidx = saved_fidx;
    return true;
}

fn comp_synth_async_main(fn_id: u32) -> u32 {
    let sf = g_ast_fns[fn_id as i64];
    let saved_fidx = g_cur_fileidx;
    g_cur_fileidx = sf.fileidx;
    let async_name = ast_text_add("main#async");
    g_ast_fns[fn_id as i64].flags = sf.flags | FNF_ASYNC_MAIN;
    g_ast_fns[fn_id as i64].name = async_name;
    g_ast_fns[fn_id as i64].qname = async_name;

    let wblk = ast_new_node(AstNode {
        kind:     NK_BLOCK,
        fileidx:  sf.fileidx,
        line:     sf.line,
        col:      sf.col,
        end_line: sf.end_line,
        end_col:  sf.end_col,
        a:        0,
        b:        0,
        c:        NO_ID,
    });
    let start_callee = ast_new_node(AstNode {
        kind:    NK_IDENT,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        text:    async_name,
    });
    let scidx = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData {});
    let start_call = ast_new_node(AstNode {
        kind:    NK_CALL,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        a:       start_callee,
        b:       scidx,
    });
    let join_dot = ast_new_node(AstNode {
        kind:    NK_DOT,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        a:       start_call,
        text:    ast_text_add("join"),
    });
    let jcidx = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData {});
    let join_call = ast_new_node(AstNode {
        kind:    NK_CALL,
        fileidx: sf.fileidx,
        line:    sf.line,
        col:     sf.col,
        a:       join_dot,
        b:       jcidx,
    });
    let sbase = g_tmp_nodes.len;
    g_tmp_nodes.push(join_call);
    let so, sl = ast_commit_nodes(sbase);
    g_ast_nodes[wblk as i64].a = so;
    g_ast_nodes[wblk as i64].b = sl;

    let wid = g_ast_fns.len as u32;
    let mname = ast_text_add("main");
    g_ast_fns.push(AstFn {
        name:     mname,
        qname:    mname,
        line:     sf.line,
        col:      sf.col,
        end_line: sf.end_line,
        end_col:  sf.end_col,
        fileidx:  sf.fileidx,
        flags:    FNF_SYNTH_MAIN,
        body:     wblk,
    });
    g_cur_fileidx = saved_fidx;
    return wid;
}

// Lowers all parsed `async fn` and top-level `async` scripts in the AST,
// matching C++ Parser::ParseTop / ParseFnDecl / ParseAsyncBlock.
fn comp_lower_async_all() -> bool {
    let nfns = g_ast_fns.len;
    // Wrap bare top-level void `async { ... }` statements in synthetic main with `task#await` (src/parser.h:646)
    var si: i64 = 0;
    while si < nfns {
        let sf = g_ast_fns[si];
        if (sf.flags & FNF_SYNTH_MAIN) != 0 && sf.body != NO_ID {
            let bn = g_ast_nodes[sf.body as i64];
            if bn.kind == NK_BLOCK {
                let saved_fi = g_cur_fileidx;
                g_cur_fileidx = sf.fileidx;
                var bi: u32 = 0;
                while bi < bn.b {
                    let slot = (bn.a + bi) as i64;
                    let st = g_ast_node_ids[slot];
                    let stn = g_ast_nodes[st as i64];
                    if stn.kind == NK_CALL {
                        let abf = g_ast_calls[stn.b as i64].async_block_fn;
                        if abf != NO_ID && g_ast_fns[abf as i64].rets_len == 0 {
                            let id_n = ast_new_node(AstNode {
                                kind:    NK_IDENT,
                                fileidx: stn.fileidx,
                                line:    stn.line,
                                col:     stn.col,
                                text:    ast_text_add("task#await"),
                                ns:      g_ast_fns[abf as i64].ns,
                            });
                            let aoff = g_ast_node_ids.len as u32;
                            g_ast_node_ids.push(st);
                            let cidx = g_ast_calls.len as u32;
                            g_ast_calls.push(AstCallData { args_off: aoff, args_len: 1 });
                            let aw = ast_new_node(AstNode {
                                kind:    NK_CALL,
                                fileidx: stn.fileidx,
                                line:    stn.line,
                                col:     stn.col,
                                a:       id_n,
                                b:       cidx,
                            });
                            g_ast_node_ids[slot] = aw;
                        }
                    }
                    bi += 1;
                }
                g_cur_fileidx = saved_fi;
            }
        }
        si += 1;
    }
    var i: i64 = 0;
    while i < nfns {
        let f = g_ast_fns[i];
        let is_broken = (f.flags & FNF_BROKEN) != 0;
        let is_async = (f.flags & FNF_ASYNC) != 0 ||
            ((f.flags & FNF_SYNTH_MAIN) != 0 && f.body != NO_ID && comp_contains_await(f.body));
        if is_async && f.body != NO_ID && f.async_body == NO_ID && !is_broken {
            if !comp_lower_async_fn(i as u32) { return false; }
            let f2 = g_ast_fns[i];
            let is_top_script_main = (f2.flags & FNF_SYNTH_MAIN) != 0;
            let is_user_main = (f2.flags & FNF_NESTED) == 0 && f2.fileidx == 0 &&
                ast_span_eq_str(f2.name, "main") && f2.ns.len == 0;
            if is_top_script_main || is_user_main {
                let _ = comp_synth_async_main(i as u32);
            }
        }
        i += 1;
    }
    return true;
}
