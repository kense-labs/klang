// Pure-K self-hosted compiler frontend — full recursive-descent & Pratt parser.
// 100% spec-faithful port of src/parser.h onto the flat Arena AST (`ast.k`)
// and flat token stream (`lexer.k`), with zero exceptions, O(1) backtracking,
// and §7.8 zero-stack-allocation recursion via global scratch pools.

import strutil;
import .token;
import .lexer;
import .ast;
import .parser_core;

var g_top_stmts: u32[>..<] = [];
var g_top_base:  i64       = 0;

// --- Async helpers (matching src/async_lower.h parse-time checks) -----------

recursive fn ps_contains_await(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL || k == NK_DEFER { return false; }
    if k == NK_CALL {
        if (n.flags & (NF_FLAG0 | NF_FLAG1 | NF_FLAG2)) != 0 { return true; }
        let cd = g_ast_calls[n.b as i64];
        if ps_contains_await(n.a) { return true; }
        var i: u32 = 0;
        while i < cd.args_len {
            if ps_contains_await(g_ast_node_ids[(cd.args_off + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if ps_contains_await(g_ast_node_ids[(n.a + i) as i64]) { return true; }
            i += 1;
        }
        return ps_contains_await(n.c);
    }
    if k == NK_IFEXPR {
        return ps_contains_await(n.a) || ps_contains_await(n.b) || ps_contains_await(n.c);
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_PROVE_BY || k == NK_CATCH {
        return ps_contains_await(n.a) || ps_contains_await(n.b);
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_EARLYBLOCK ||
       k == NK_LOOPEXPR || k == NK_BREAK || k == NK_INCDEC || k == NK_REVEAL || k == NK_BROADCAST_USE ||
       k == NK_TRY_PROP || k == NK_FAIL {
        return ps_contains_await(n.a);
    }
    if k == NK_SLICEEXPR || k == NK_QUANT {
        return ps_contains_await(n.a) || ps_contains_await(n.b) || ps_contains_await(n.c);
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        return ps_contains_await(fd.iter) || ps_contains_await(fd.body);
    }
    if k == NK_MATCHEXPR {
        if ps_contains_await(n.a) { return true; }
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            if ps_contains_await(arm.body) || ps_contains_await(arm.expansion) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            if ps_contains_await(g_ast_node_ids[(vd.inits_off + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            if ps_contains_await(g_ast_node_ids[(n.a + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { return ps_contains_await(n.c); }
        if (n.flags & NF_FLAG0) != 0 { return ps_contains_await(n.a) || ps_contains_await(n.b); }
        var i: u32 = 0;
        while i < n.b {
            if ps_contains_await(g_ast_node_ids[(n.a + i) as i64]) { return true; }
            i += 1;
        }
        return false;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            if ps_contains_await(g_ast_inits[(sd.inits_off + i) as i64].val) { return true; }
            i += 1;
        }
        return ps_contains_await(sd.spread);
    }
    return false;
}

recursive fn ps_validate_async_node(p: ParseState&, src: const u8[:], nid: u32) {
    if p.failed || nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL || k == NK_DEFER { return; }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        if vd.inits_len == 1 {
            let init_id = g_ast_node_ids[vd.inits_off as i64];
            if g_ast_nodes[init_id as i64].kind == NK_CALL &&
               (g_ast_nodes[init_id as i64].flags & NF_FLAG2) != 0 {
                if (n.flags & NF_FLAG0) != 0 || n.op != RU_NONE || (n.flags & NF_FLAG2) != 0 {
                    ps_fail_at(p, src, "an awaited result needs plain value bindings",
                               n.line, 0, 0, 0, 0);
                    return;
                }
            }
        }
        var i: u32 = 0;
        while i < vd.inits_len {
            ps_validate_async_node(p, src, g_ast_node_ids[(vd.inits_off + i) as i64]);
            if p.failed { return; }
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if (n.flags & NF_FLAG2) != 0 && cd.args_len == 1 {
            let op_id = g_ast_node_ids[cd.args_off as i64];
            let op_n = g_ast_nodes[op_id as i64];
            if op_n.kind == NK_CALL && op_n.a != NO_ID && g_ast_nodes[op_n.a as i64].kind == NK_IDENT &&
               ast_span_eq_str(g_ast_nodes[op_n.a as i64].text, "yield_now") {
                let ycd = g_ast_calls[op_n.b as i64];
                if ycd.trailing != NO_ID || ycd.tyargs_len > 0 || ycd.args_len > 1 {
                    ps_fail_at(p, src, "yield_now expects at most one argument", n.line, 0, 0, 0, 0);
                    return;
                }
            }
            ps_validate_async_node(p, src, op_id);
            return;
        }
        ps_validate_async_node(p, src, n.a);
        var i: u32 = 0;
        while i < cd.args_len {
            ps_validate_async_node(p, src, g_ast_node_ids[(cd.args_off + i) as i64]);
            if p.failed { return; }
            i += 1;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            ps_validate_async_node(p, src, g_ast_node_ids[(n.a + i) as i64]);
            if p.failed { return; }
            i += 1;
        }
        ps_validate_async_node(p, src, n.c);
        return;
    }
    if k == NK_IFEXPR {
        ps_validate_async_node(p, src, n.a);
        ps_validate_async_node(p, src, n.b);
        ps_validate_async_node(p, src, n.c);
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_PROVE_BY || k == NK_CATCH {
        ps_validate_async_node(p, src, n.a);
        ps_validate_async_node(p, src, n.b);
        return;
    }
    if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_EARLYBLOCK ||
       k == NK_LOOPEXPR || k == NK_BREAK || k == NK_INCDEC || k == NK_REVEAL || k == NK_BROADCAST_USE ||
       k == NK_TRY_PROP || k == NK_FAIL {
        ps_validate_async_node(p, src, n.a);
        return;
    }
    if k == NK_SLICEEXPR || k == NK_QUANT {
        ps_validate_async_node(p, src, n.a);
        ps_validate_async_node(p, src, n.b);
        ps_validate_async_node(p, src, n.c);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        ps_validate_async_node(p, src, fd.iter);
        ps_validate_async_node(p, src, fd.body);
        return;
    }
    if k == NK_MATCHEXPR {
        ps_validate_async_node(p, src, n.a);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            ps_validate_async_node(p, src, arm.body);
            ps_validate_async_node(p, src, arm.expansion);
            if p.failed { return; }
            i += 1;
        }
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            ps_validate_async_node(p, src, g_ast_node_ids[(n.a + i) as i64]);
            if p.failed { return; }
            i += 1;
        }
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 { ps_validate_async_node(p, src, n.c); return; }
        if (n.flags & NF_FLAG0) != 0 {
            ps_validate_async_node(p, src, n.a);
            ps_validate_async_node(p, src, n.b);
            return;
        }
        var i: u32 = 0;
        while i < n.b {
            ps_validate_async_node(p, src, g_ast_node_ids[(n.a + i) as i64]);
            if p.failed { return; }
            i += 1;
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            ps_validate_async_node(p, src, g_ast_inits[(sd.inits_off + i) as i64].val);
            if p.failed { return; }
            i += 1;
        }
        ps_validate_async_node(p, src, sd.spread);
    }
}

fn ps_validate_async_fn(p: ParseState&, src: const u8[:], fn_id: u32) {
    let f = g_ast_fns[fn_id as i64];
    var i: u32 = 0;
    while i < f.params_len {
        if g_ast_params[(f.params_off + i) as i64].type_id == NO_ID {
            ps_fail_at(p, src, "async fn needs typed parameters", f.line, 0, 0, 0, 0);
            return;
        }
        i += 1;
    }
    if ast_span_eq_str(f.name, "main") && f.ns.len == 0 &&
       (f.params_len > 0 || f.rets_len > 0 || f.generics_len > 0) {
        ps_fail_at(p, src, "async fn main() takes no parameters and returns nothing", f.line, 0, 0, 0, 0);
        return;
    }
    ps_validate_async_node(p, src, f.body);
}

// ============================================================================
// Types
// ============================================================================

recursive fn ps_parse_type_size_expr(p: ParseState&, src: const u8[:]) -> u32 {
    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = false;
    p.stmt_level = false;
    p.stmt_ended = false;
    let e = ps_parse_expr(p, src);
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    return e;
}

recursive fn ps_parse_type_primary(p: ParseState&, src: const u8[:]) -> u32 {
    if p.failed { return NO_ID; }
    if !ps_depth_enter(p, src) { return NO_ID; }
    defer p.depth -= 1;
    if !ps_check_lex_err(p, src) { return NO_ID; }
    let line, col = ps_cur_line_col(p);
    let k = ps_kind(p);

    if tok_is_prim_type(k) {
        let tid = ps_prim_type(k, line, col);
        ps_next(p, src);
        if p.failed { return NO_ID; }
        let upto = ps_at_ident(p, src, "upto");
        if g_ast_types[tid as i64].kind == TY_INT && !p.forbindtype && (ps_kind(p) == TK_IN || upto) {
            let st = g_ast_types[tid as i64].storage;
            if !ast_int_is_unsigned(st) {
                if p.tentative > 0 { p.failed = true; return NO_ID; }
                g_err_buf.clear();
                g_err_buf.append("an index type is unsigned (u8, u16, u32 or u64), not ");
                g_err_buf.append(ast_int_storage_name(st));
                ps_fail(p, src, g_err_buf[..]);
                return NO_ID;
            }
            ps_next(p, src);
            let sname = ps_parse_storage_name(p, src, if upto { "bound type" } else { "index type" });
            if p.failed { return NO_ID; }
            let it_flags: u8 = TYF_HAS_IX | (if upto { TYF_IX_UPTO } else { 0 });
            let it_id = ast_new_type(AstType {
                kind:    TY_INT,
                flags:   it_flags,
                storage: st,
                line:    line,
                col:     col,
                name:    sname,
                ns:      p.curns,
            });
            let nk = ps_kind(p);
            if nk == TK_LBRACKET || nk == TK_BITAND || nk == TK_QUESTION ||
               nk == TK_QQUESTION || nk == TK_QDOT || nk == TK_DOTDOT || nk == TK_DOT {
                if p.tentative > 0 { p.failed = true; return NO_ID; }
                g_err_buf.clear();
                g_err_buf.append("an index type takes no postfix: parenthesize it, as in (");
                g_err_buf.append(ast_int_storage_name(st));
                g_err_buf.append(if upto { " upto " } else { " in " });
                g_err_buf.append(ast_str(sname));
                g_err_buf.push(')');
                g_err_buf.append(ps_tok_str(p, src));
                ps_fail(p, src, g_err_buf[..]);
                return NO_ID;
            }
            return it_id;
        }
        return tid;
    }

    if k == TK_IDENT || k == TK_COLONCOLON {
        if k == TK_IDENT && ps_peek_kind(p, 1) != TK_COLONCOLON {
            if ps_at_ident(p, src, "int") {
                ps_next(p, src);
                return ast_new_type(AstType { kind: TY_INT, storage: IS_MATH_INT, line: line, col: col });
            }
            if ps_at_ident(p, src, "nat") {
                ps_next(p, src);
                return ast_new_type(AstType { kind: TY_INT, storage: IS_MATH_NAT, line: line, col: col });
            }
        }
        if ps_at_ident(p, src, "task") && ps_peek_kind(p, 1) == TK_LT {
            ps_next(p, src); // 'task'
            ps_role(p, TR_ANGLE_OPEN);
            ps_next(p, src); // '<'
            let base = g_tmp_types.len;
            if ps_kind(p) != TK_GT && ps_kind(p) != TK_SHR {
                while true {
                    let rt = ps_parse_type(p, src);
                    if p.failed { ast_pop_tmp_types(base); return NO_ID; }
                    g_tmp_types.push(rt);
                    if !ps_is_next(p, src, TK_COMMA) { break; }
                    if ps_kind(p) == TK_GT || ps_kind(p) == TK_SHR { break; }
                }
            }
            ps_expect_closing_angle(p, src, "task type argument list");
            if p.failed { ast_pop_tmp_types(base); return NO_ID; }
            let roff, rlen = ast_commit_types(base);
            return ast_new_type(AstType {
                kind:     TY_TASK,
                flags:    TYF_OWNS,
                line:     line,
                col:      col,
                args_off: roff,
                args_len: rlen,
            });
        }
        let qn = ps_parse_qname(p, src, "type");
        if p.failed { return NO_ID; }
        let tid = ps_new_unresolved_type(p, qn, line, col);
        if ps_kind(p) == TK_LT { ps_role(p, TR_ANGLE_OPEN); }
        if ps_is_next(p, src, TK_LT) {
            let base = g_tmp_types.len;
            while true {
                let ta = ps_parse_type(p, src);
                if p.failed { ast_pop_tmp_types(base); return NO_ID; }
                g_tmp_types.push(ta);
                if !ps_is_next(p, src, TK_COMMA) { break; }
                if ps_kind(p) == TK_GT || ps_kind(p) == TK_SHR { break; }
            }
            ps_expect_closing_angle(p, src, "type argument list");
            if p.failed { ast_pop_tmp_types(base); return NO_ID; }
            let aoff, alen = ast_commit_types(base);
            g_ast_types[tid as i64].args_off = aoff;
            g_ast_types[tid as i64].args_len = alen;
        }
        return tid;
    }

    if k == TK_FN {
        ps_next(p, src);
        if ps_kind(p) == TK_BITAND { ps_role(p, TR_GLUE_LEFT); }
        let borrowed = ps_is_next(p, src, TK_BITAND);
        var cap_expr: u32 = NO_ID;
        if !borrowed && ps_kind(p) == TK_LBRACKET {
            ps_role(p, TR_LIST | TR_GLUE_LEFT);
            ps_next(p, src);
            cap_expr = ps_parse_expr(p, src);
            if p.failed { return NO_ID; }
            ps_expect(p, src, TK_RBRACKET, "callable capture capacity");
            if p.failed { return NO_ID; }
        }
        var has_sig = false;
        var aoff: u32 = 0;
        var alen: u32 = 0;
        var roff: u32 = 0;
        var rlen: u32 = 0;
        if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
        if ps_is_next(p, src, TK_LPAREN) {
            has_sig = true;
            let abase = g_tmp_types.len;
            while ps_kind(p) != TK_RPAREN && !p.failed {
                let pt = ps_parse_type(p, src);
                if p.failed { ast_pop_tmp_types(abase); return NO_ID; }
                g_tmp_types.push(pt);
                if !ps_is_next(p, src, TK_COMMA) { break; }
            }
            ps_expect(p, src, TK_RPAREN, "function type");
            if p.failed { ast_pop_tmp_types(abase); return NO_ID; }
            let ao, al = ast_commit_types(abase);
            aoff = ao; alen = al;
            if ps_is_next(p, src, TK_ARROW) {
                let rbase = g_tmp_types.len;
                if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
                if ps_is_next(p, src, TK_LPAREN) {
                    while ps_kind(p) != TK_RPAREN && !p.failed {
                        let rt = ps_parse_type(p, src);
                        if p.failed { ast_pop_tmp_types(rbase); return NO_ID; }
                        g_tmp_types.push(rt);
                        if !ps_is_next(p, src, TK_COMMA) { break; }
                    }
                    ps_expect(p, src, TK_RPAREN, "function type return list");
                } else {
                    let rt = ps_parse_type(p, src);
                    if !p.failed { g_tmp_types.push(rt); }
                }
                if p.failed { ast_pop_tmp_types(rbase); return NO_ID; }
                let ro, rl = ast_commit_types(rbase);
                roff = ro; rlen = rl;
            }
        }
        if !borrowed && cap_expr == NO_ID {
            let fflags: u8 = if has_sig { TYF_FN_HAS_SIG } else { 0 };
            return ast_new_type(AstType {
                kind:     TY_FN,
                flags:    fflags,
                line:     line,
                col:      col,
                args_off: aoff,
                args_len: alen,
                rets_off: roff,
                rets_len: rlen,
            });
        }
        if !has_sig {
            ps_fail(p, src, "a runtime callable requires a parameter list");
            return NO_ID;
        }
        let cflags: u8 = if cap_expr != NO_ID { TYF_CALLABLE_INLINE } else { 0 };
        return ast_new_type(AstType {
            kind:      TY_CALLABLE,
            flags:     cflags,
            line:      line,
            col:       col,
            size_expr: cap_expr,
            args_off:  aoff,
            args_len:  alen,
            rets_off:  roff,
            rets_len:  rlen,
        });
    }

    if k == TK_LPAREN {
        ps_next(p, src);
        let saved_fb = p.forbindtype;
        p.forbindtype = false;
        let inner = ps_parse_type(p, src);
        p.forbindtype = saved_fb;
        if p.failed { return NO_ID; }
        ps_expect(p, src, TK_RPAREN, "parenthesized type");
        return inner;
    }

    if p.tentative > 0 { p.failed = true; return NO_ID; }
    g_err_buf.clear();
    g_err_buf.append("type expected, found '");
    g_err_buf.append(ps_tok_str(p, src));
    g_err_buf.push('\'');
    ps_fail(p, src, g_err_buf[..]);
    return NO_ID;
}

recursive fn ps_parse_type(p: ParseState&, src: const u8[:]) -> u32 {
    if p.failed { return NO_ID; }
    if !ps_check_lex_err(p, src) { return NO_ID; }
    var owns = false;
    if ps_at_ident(p, src, "own") {
        let nx = ps_peek_kind(p, 1);
        owns = nx == TK_IDENT || nx == TK_LPAREN || nx == TK_CONST || nx == TK_FN || tok_is_prim_type(nx);
        if owns {
            g_ast_has_ownership = true;
            ps_next(p, src);
        }
    }
    var constq = ps_is_next(p, src, TK_CONST);
    var t = ps_parse_type_primary(p, src);
    if p.failed { return NO_ID; }

    while !p.failed {
        let line, col = ps_cur_line_col(p);
        let k = ps_kind(p);
        if k == TK_LBRACKET {
            ps_next(p, src);
            if ps_is_next(p, src, TK_COLON) {
                ps_expect(p, src, TK_RBRACKET, "slice type");
                if p.failed { return NO_ID; }
                let sflags: u8 = if constq { TYF_CONST } else { 0 };
                constq = false;
                t = ast_new_type(AstType {
                    kind:  TY_SLICE,
                    flags: sflags,
                    line:  line,
                    col:   col,
                    sub:   t,
                });
                continue;
            }
            var ak:      u8  = AK_FIXED;
            var sz_expr: u32 = NO_ID;
            var lst:     i8  = IS_NONE;
            if ps_is_next(p, src, TK_RBRACKET) {
                ak = AK_VAR;
                t = ast_new_type(AstType {
                    kind:      TY_ARRAY,
                    akind:     ak,
                    storage:   lst,
                    line:      line,
                    col:       col,
                    sub:       t,
                    size_expr: sz_expr,
                });
                continue;
            }
            if ps_is_next(p, src, TK_DOTDOT) {
                ak = AK_LIMITED;
                if ps_kind(p) != TK_RBRACKET {
                    sz_expr = ps_parse_type_size_expr(p, src);
                }
            } else if ps_kind(p) == TK_GT {
                ps_role(p, TR_GLUE);
                ps_next(p, src);
                if ps_kind(p) == TK_DOTDOT { ps_role(p, TR_GLUE); }
                ps_expect(p, src, TK_DOTDOT, "resizable array type");
                if !p.failed && ps_kind(p) == TK_LT { ps_role(p, TR_GLUE); }
                ak = if ps_is_next(p, src, TK_LT) { AK_GROWSHRINK } else { AK_GROW };
            } else if tok_is_prim_type(ps_kind(p)) {
                ak = AK_VAR;
                lst = ps_parse_len_storage(p, src, "array length type");
            } else {
                ak = AK_FIXED;
                sz_expr = ps_parse_type_size_expr(p, src);
            }
            if p.failed { return NO_ID; }
            ps_expect(p, src, TK_RBRACKET, "array type");
            if p.failed { return NO_ID; }
            t = ast_new_type(AstType {
                kind:      TY_ARRAY,
                akind:     ak,
                storage:   lst,
                line:      line,
                col:       col,
                sub:       t,
                size_expr: sz_expr,
            });
            continue;
        }
        if k == TK_BITAND {
            ps_role(p, TR_TYPE_POSTFIX);
            ps_next(p, src);
            let rflags: u8 = if constq { TYF_CONST } else { 0 };
            constq = false;
            var lst: i8 = IS_NONE;
            var pool_nm = AstSpan {};
            var pool_ns = AstSpan {};
            if ps_kind(p) == TK_LT { ps_role(p, TR_ANGLE_OPEN); }
            if ps_is_next(p, src, TK_LT) {
                lst = ps_parse_len_storage(p, src, "relative reference width");
                if p.failed { return NO_ID; }
                if ps_is_next(p, src, TK_IN) {
                    pool_nm = ps_parse_storage_name(p, src, "relative reference pool");
                    pool_ns = p.curns;
                    if p.failed { return NO_ID; }
                }
                ps_expect_closing_angle(p, src, "relative reference width");
                if p.failed { return NO_ID; }
            }
            t = ast_new_type(AstType {
                kind:    TY_REF,
                flags:   rflags,
                storage: lst,
                line:    line,
                col:     col,
                sub:     t,
                name:    pool_nm,
                ns:      pool_ns,
            });
            continue;
        }
        if k == TK_QUESTION {
            ps_role(p, TR_TYPE_POSTFIX);
            ps_next(p, src);
            if g_ast_types[t as i64].kind == TY_REF {
                if (g_ast_types[t as i64].flags & TYF_OPTIONAL) != 0 {
                    ps_fail(p, src, "type is already optional");
                    return NO_ID;
                }
                g_ast_types[t as i64].flags = g_ast_types[t as i64].flags | TYF_OPTIONAL;
            } else {
                let oflags: u8 = TYF_OPTIONAL | (if constq { TYF_CONST } else { 0 });
                constq = false;
                t = ast_new_type(AstType {
                    kind:    TY_REF,
                    flags:   oflags,
                    storage: IS_NONE,
                    line:    line,
                    col:     col,
                    sub:     t,
                });
            }
            continue;
        }
        if k == TK_QQUESTION {
            ps_fail(p, src, "type is already optional");
            return NO_ID;
        }
        if k == TK_DOTDOT {
            ps_role(p, TR_TYPE_POSTFIX);
            ps_next(p, src);
            if g_ast_types[t as i64].kind != TY_UNRESOLVED {
                ps_fail(p, src, "variable mode (..) applies only to ADT type names");
                return NO_ID;
            }
            if (g_ast_types[t as i64].flags & TYF_VARMODE) != 0 {
                ps_fail(p, src, "type is already variable-mode");
                return NO_ID;
            }
            g_ast_types[t as i64].flags = g_ast_types[t as i64].flags | TYF_VARMODE;
            continue;
        }
        if k == TK_DOT {
            ps_next(p, src);
            let vname = ps_expect_ident(p, src, "variant type");
            if p.failed { return NO_ID; }
            t = ast_new_type(AstType {
                kind: TY_VARIANT,
                line: line,
                col:  col,
                sub:  t,
                name: vname,
            });
            continue;
        }
        break;
    }
    if p.failed { return NO_ID; }
    if constq { t = ps_const_of(t); }
    if owns { t = ps_with_ownership(t); }
    return t;
}

recursive fn ps_parse_generics(p: ParseState&, src: const u8[:]) -> u32, u32 {
    if p.failed || ps_kind(p) != TK_LT { return 0, 0; }
    ps_role(p, TR_ANGLE_OPEN);
    ps_next(p, src);
    let base = g_tmp_gparams.len;
    while !p.failed {
        let line, col = ps_cur_line_col(p);
        let name = ps_expect_ident(p, src, "generic parameter list");
        if p.failed { ast_pop_tmp_gparams(base); return 0, 0; }
        var j = base;
        while j < g_tmp_gparams.len {
            if ast_span_eq(g_tmp_gparams[j].name, name) {
                g_err_buf.clear();
                g_err_buf.append("duplicate type parameter name: ");
                g_err_buf.append(ast_str(name));
                ps_fail(p, src, g_err_buf[..]);
                ast_pop_tmp_gparams(base);
                return 0, 0;
            }
            j += 1;
        }
        var bnd: u32 = NO_ID;
        if ps_is_next(p, src, TK_COLON) {
            bnd = ps_parse_type(p, src);
            if p.failed { ast_pop_tmp_gparams(base); return 0, 0; }
        }
        g_tmp_gparams.push(AstGenericParam { name: name, line: line, col: col, bound: bnd });
        p.pendingdot = NO_ID;
        if !ps_is_next(p, src, TK_COMMA) { break; }
        if ps_kind(p) == TK_GT || ps_kind(p) == TK_SHR { break; }
    }
    ps_expect_closing_angle(p, src, "generic parameter list");
    if p.failed { ast_pop_tmp_gparams(base); return 0, 0; }
    return ast_commit_gparams(base);
}

// ============================================================================
// Expressions
// ============================================================================

recursive fn ps_parse_scrutinee(p: ParseState&, src: const u8[:]) -> u32 {
    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = true;
    p.stmt_level = false;
    p.stmt_ended = false;
    let e = ps_parse_expr(p, src);
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    return e;
}

recursive fn ps_parse_expr(p: ParseState&, src: const u8[:]) -> u32 {
    if p.failed { return NO_ID; }
    if !ps_depth_enter(p, src) { return NO_ID; }
    defer p.depth -= 1;
    if !ps_check_lex_err(p, src) { return NO_ID; }
    let line, col = ps_cur_line_col(p);
    let k = ps_kind(p);

    if k == TK_IF {
        let e = ps_parse_if(p, src);
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_MATCH {
        let e = ps_parse_match(p, src);
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_BLOCK {
        ps_next(p, src);
        let body = ps_parse_block_expr(p, src, "block expression");
        if p.failed { return NO_ID; }
        let e = ps_finish(p, ast_new_node(AstNode { kind: NK_EARLYBLOCK, line: line, col: col, a: body }));
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if ps_at_ident(p, src, "provide") && ps_peek_kind(p, 1) == TK_LCURLY {
        ps_next(p, src); // 'provide'
        ps_next(p, src); // '{'
        var grant_mask: u32 = 0;
        let sbase = g_tmp_nodes.len;
        while !p.failed && ps_kind(p) != TK_RCURLY {
            let cl, cc = ps_cur_line_col(p);
            let cname = ps_expect_ident(p, src, "provide capability");
            if p.failed { break; }
            let cbit = ast_cap_bit_of_name(ast_str(cname));
            if cbit == 0 {
                g_err_buf.clear();
                g_err_buf.append("unknown capability in provide: ");
                g_err_buf.append(ast_str(cname));
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            grant_mask = grant_mask | cbit;
            if ps_is_next(p, src, TK_ASSIGN) {
                let expr = ps_parse_expr(p, src);
                if p.failed { break; }
                let sp_base = g_tmp_spans.len;
                g_tmp_spans.push(cname);
                let noff, nlen = ast_commit_spans(sp_base);
                let ibase = g_tmp_nodes.len;
                g_tmp_nodes.push(expr);
                let ioff, ilen = ast_commit_nodes(ibase);
                let vd_idx = g_ast_vardecls.len as u32;
                g_ast_vardecls.push(AstVarDeclData {
                    names_off: noff, names_len: nlen,
                    inits_off: ioff, inits_len: ilen,
                });
                g_tmp_nodes.push(ast_new_node(AstNode {
                    kind: NK_VARDECL, line: cl, col: cc, b: vd_idx,
                }));
            }
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        if !p.failed { ps_expect(p, src, TK_RCURLY, "provide capability block"); }
        if p.failed { ast_pop_tmp_nodes(sbase); return NO_ID; }
        let body = ps_parse_block_expr(p, src, "provide body");
        if p.failed { ast_pop_tmp_nodes(sbase); return NO_ID; }
        let soff, slen = ast_commit_nodes(sbase);
        let wrap_blk = ps_finish(p, ast_new_node(AstNode {
            kind: NK_BLOCK, line: line, col: col, a: soff, b: slen, c: body,
        }));
        let e = ps_finish(p, ast_new_node(AstNode {
            kind: NK_PROVIDE, flags: grant_mask as u16, line: line, col: col, a: wrap_blk,
        }));
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_LCURLY {
        let e = ps_parse_block_expr(p, src, "block");
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_WHILE {
        ps_next(p, src);
        let cond = ps_parse_scrutinee(p, src);
        if p.failed { return NO_ID; }
        var dec = NO_ID;
        let cbase = g_tmp_contracts.len;
        while !p.failed && (ps_at_ident(p, src, "decreases") || ps_at_ident(p, src, "invariant")) {
            if ps_at_ident(p, src, "decreases") {
                if dec != NO_ID {
                    ast_pop_tmp_contracts(cbase);
                    ps_fail(p, src, "while loop can only have one decreases clause");
                    return NO_ID;
                }
                ps_next(p, src);
                let saved_nsl = p.no_struct_lit;
                p.no_struct_lit = true;
                dec = ps_parse_expr(p, src);
                p.no_struct_lit = saved_nsl;
            } else {
                let il, ic = ps_cur_line_col(p);
                ps_next(p, src);
                var iname = AstSpan {};
                if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLON {
                    iname = ast_text_add(ps_raw(p, src));
                    ps_next(p, src);
                    ps_next(p, src);
                }
                let saved_nsl = p.no_struct_lit;
                p.no_struct_lit = true;
                let iexpr = ps_parse_expr(p, src);
                p.no_struct_lit = saved_nsl;
                if !p.failed {
                    g_tmp_contracts.push(AstContract {
                        is_ensures: false,
                        name:       iname,
                        expr:       iexpr,
                        fileidx:    p.fileidx,
                        line:       il,
                        col:        ic,
                    });
                }
            }
        }
        if p.failed { ast_pop_tmp_contracts(cbase); return NO_ID; }
        let ioff, ilen = ast_commit_contracts(cbase);
        var inv_eb: i32 = 0;
        if ilen > 0 {
            g_ast_loop_invs.push(AstLoopInvRange { invs_off: ioff, invs_len: ilen });
            inv_eb = g_ast_loop_invs.len as i32;
        }
        let body = ps_parse_block_expr(p, src, "while body");
        if p.failed { return NO_ID; }
        let e = ps_finish(p, ast_new_node(AstNode { kind: NK_WHILE, ebind: inv_eb, line: line, col: col, a: cond, b: body, c: dec }));
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_LOOP {
        ps_next(p, src);
        let body = ps_parse_block_expr(p, src, "loop body");
        if p.failed { return NO_ID; }
        let e = ps_finish(p, ast_new_node(AstNode { kind: NK_LOOPEXPR, line: line, col: col, a: body }));
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_FOR {
        let e = ps_parse_for(p, src);
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if ps_at_par_for(p, src) {
        ps_next(p, src);
        let e = ps_parse_for(p, src);
        if !p.failed && e != NO_ID {
            g_ast_nodes[e as i64].flags = g_ast_nodes[e as i64].flags | NF_FLAG6;
        }
        if p.stmt_level { p.stmt_ended = true; }
        return e;
    }
    if k == TK_GUARD {
        ps_fail(p, src, "guard is a statement: it guards the rest of the block it is in");
        return NO_ID;
    }
    if k == TK_DEFER {
        ps_fail(p, src, "defer is a statement: it runs its body when the block it is in ends");
        return NO_ID;
    }
    if k == TK_RETURN {
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.stmt_level = false;
        p.stmt_ended = false;
        let base = g_tmp_nodes.len;
        if ps_kind(p) != TK_SEMI && ps_kind(p) != TK_RCURLY && !ps_at_return_from(p, src) {
            while !p.failed {
                let v = ps_parse_expr(p, src);
                if p.failed { break; }
                g_tmp_nodes.push(v);
                if !ps_is_next(p, src, TK_COMMA) { break; }
            }
        }
        var from_sp = AstSpan {};
        var from_ns = AstSpan {};
        if !p.failed && ps_at_return_from(p, src) {
            ps_next(p, src);
            from_sp = ps_parse_qname(p, src, "return from");
            from_ns = p.curns;
        }
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed { ast_pop_tmp_nodes(base); return NO_ID; }
        let voff, vlen = ast_commit_nodes(base);
        return ps_finish(p, ast_new_node(AstNode {
            kind: NK_RETURN,
            line: line,
            col:  col,
            a:    voff,
            b:    vlen,
            text: from_sp,
            ns:   from_ns,
        }));
    }
    if k == TK_BREAK {
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.stmt_level = false;
        p.stmt_ended = false;
        var val: u32 = NO_ID;
        if ps_kind(p) != TK_SEMI && ps_kind(p) != TK_RCURLY {
            val = ps_parse_expr(p, src);
        }
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed { return NO_ID; }
        return ps_finish(p, ast_new_node(AstNode { kind: NK_BREAK, line: line, col: col, a: val }));
    }
    if k == TK_CONTINUE {
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode { kind: NK_CONTINUE, line: line, col: col }));
    }
    return ps_parse_binary(p, src, 1);
}

recursive fn ps_parse_if(p: ParseState&, src: const u8[:]) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_next(p, src);
    let cond = ps_parse_scrutinee(p, src);
    if p.failed { return NO_ID; }
    let thenb = ps_parse_block_expr(p, src, "if body");
    if p.failed { return NO_ID; }
    var elseb: u32 = NO_ID;
    if ps_is_next(p, src, TK_ELSE) {
        if ps_kind(p) == TK_IF {
            elseb = ps_parse_if(p, src);
        } else {
            elseb = ps_parse_block_expr(p, src, "else body");
        }
        if p.failed { return NO_ID; }
    }
    return ps_finish(p, ast_new_node(AstNode {
        kind: NK_IFEXPR,
        line: line,
        col:  col,
        a:    cond,
        b:    thenb,
        c:    elseb,
    }));
}

recursive fn ps_parse_for(p: ParseState&, src: const u8[:]) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_next(p, src);
    if ps_kind(p) == TK_BITAND { ps_role(p, TR_UNARY); }
    let byref = ps_is_next(p, src, TK_BITAND);
    let var_nm = ps_expect_ident(p, src, "for binding");
    if p.failed { return NO_ID; }
    var var_ty: u32 = NO_ID;
    var idx_nm = AstSpan {};
    var idx_ty: u32 = NO_ID;
    let saved_fb = p.forbindtype;
    p.forbindtype = true;
    if ps_is_next(p, src, TK_COLON) {
        var_ty = ps_parse_type(p, src);
    }
    if !p.failed && ps_is_next(p, src, TK_COMMA) {
        idx_nm = ps_expect_ident(p, src, "for index binding");
        if !p.failed && ps_is_next(p, src, TK_COLON) {
            idx_ty = ps_parse_type(p, src);
        }
    }
    p.forbindtype = saved_fb;
    if p.failed { return NO_ID; }
    ps_expect(p, src, TK_IN, "for statement");
    if p.failed { return NO_ID; }

    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = true;
    p.stmt_level = false;
    p.stmt_ended = false;
    var iter = ps_parse_expr(p, src);
    if !p.failed && ps_is_next(p, src, TK_DOTDOT) {
        let hi = ps_parse_expr(p, src);
        if !p.failed {
            iter = ps_finish(p, ast_new_node(AstNode {
                kind: NK_RANGEEXPR,
                line: line,
                col:  col,
                a:    iter,
                b:    hi,
            }));
        }
    }
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    if p.failed { return NO_ID; }

    let cbase = g_tmp_contracts.len;
    while !p.failed && ps_at_ident(p, src, "invariant") {
        let il, ic = ps_cur_line_col(p);
        ps_next(p, src);
        var iname = AstSpan {};
        if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLON {
            iname = ast_text_add(ps_raw(p, src));
            ps_next(p, src);
            ps_next(p, src);
        }
        let saved_nsl2 = p.no_struct_lit;
        p.no_struct_lit = true;
        let iexpr = ps_parse_expr(p, src);
        p.no_struct_lit = saved_nsl2;
        if !p.failed {
            g_tmp_contracts.push(AstContract {
                is_ensures: false,
                name:       iname,
                expr:       iexpr,
                fileidx:    p.fileidx,
                line:       il,
                col:        ic,
            });
        }
    }
    if p.failed { ast_pop_tmp_contracts(cbase); return NO_ID; }
    let ioff, ilen = ast_commit_contracts(cbase);

    let body = ps_parse_block_expr(p, src, "for body");
    if p.failed { return NO_ID; }
    let fidx = g_ast_fors.len as u32;
    g_ast_fors.push(AstForData {
        var_name: var_nm,
        idx_name: idx_nm,
        var_type: var_ty,
        idx_type: idx_ty,
        iter:     iter,
        body:     body,
        invs_off: ioff,
        invs_len: ilen,
    });
    let fflags: u16 = if byref { NF_FLAG0 } else { 0 };
    return ps_finish(p, ast_new_node(AstNode {
        kind:  NK_FORLOOP,
        flags: fflags,
        line:  line,
        col:   col,
        b:     fidx,
    }));
}

fn ps_arms_take_comma(aoff: u32, alen: u32) -> bool {
    if alen == 0 { return true; }
    let last = g_ast_arms[(aoff + alen - 1) as i64];
    if last.body == NO_ID { return true; }
    var nid = last.body;
    while true {
        let n = g_ast_nodes[nid as i64];
        if n.kind == NK_BREAK {
            if n.a == NO_ID { return false; }
            nid = n.a;
            continue;
        }
        if n.kind == NK_RETURN {
            return n.text.len > 0;
        }
        return true;
    }
    return true;
}

recursive fn ps_parse_pattern_bound(p: ParseState&, src: const u8[:]) -> u32 {
    if p.failed { return NO_ID; }
    let line, col = ps_cur_line_col(p);
    if ps_kind(p) == TK_MINUS { ps_role(p, TR_UNARY); }
    let neg = ps_is_next(p, src, TK_MINUS);
    let oline, ocol = ps_cur_line_col(p);
    let k = ps_kind(p);
    if k == TK_IDENT || k == TK_COLONCOLON {
        let qn = ps_parse_qname(p, src, "match pattern");
        if p.failed { return NO_ID; }
        let idn = ps_finish(p, ast_new_node(AstNode {
            kind: NK_IDENT,
            line: oline,
            col:  ocol,
            text: qn,
            ns:   p.curns,
        }));
        if neg {
            return ps_finish(p, ast_new_node(AstNode {
                kind: NK_UNARY,
                op:   TK_MINUS,
                line: line,
                col:  col,
                a:    idn,
            }));
        }
        return idn;
    }
    if !neg && k == TK_STRLIT {
        let t = ps_tok(p);
        let sval = ast_text_add(lex_tok_str_val(src, t));
        let nflags: u16 = if (t.flags & TF_MULTILINE) != 0 { NF_FLAG0 } else { 0 };
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode {
            kind:  NK_STRLIT,
            flags: nflags,
            line:  line,
            col:   col,
            text:  sval,
        }));
    }
    if k != TK_INTLIT {
        g_err_buf.clear();
        g_err_buf.append("integer constant expected in match pattern, found '");
        g_err_buf.append(ps_tok_str(p, src));
        g_err_buf.push('\'');
        ps_fail(p, src, g_err_buf[..]);
        return NO_ID;
    }
    let t = ps_tok(p);
    let raw_val = g_lex_i64s[t.aux as i64];
    let is_uns = (t.flags & TF_IUNS) != 0;
    let i64_min: i64 = -9223372036854775807 - 1;
    if neg && is_uns && raw_val != i64_min {
        ps_fail(p, src, "negated literal too large for i64");
        return NO_ID;
    }
    let val: i64 = if neg { (0 - (raw_val as! u64)) as! i64 } else { raw_val };
    let txt = if neg { AstSpan {} } else { ast_text_add(ps_raw(p, src)) };
    let idx = g_ast_i64s.len as u32;
    g_ast_i64s.push(val);
    let nflags: u16 = if !neg && is_uns { NF_FLAG0 } else { 0 };
    ps_next(p, src);
    return ps_finish(p, ast_new_node(AstNode {
        kind:  NK_INTLIT,
        flags: nflags,
        line:  line,
        col:   col,
        a:     idx,
        text:  txt,
    }));
}

recursive fn ps_parse_pattern_item(p: ParseState&, src: const u8[:]) -> AstPatItem {
    if ps_is_next(p, src, TK_DOT) {
        let oline, ocol = ps_cur_line_col(p);
        let vname = ps_expect_ident(p, src, "variant pattern");
        if p.failed { return AstPatItem {}; }
        let idn = ps_finish(p, ast_new_node(AstNode {
            kind: NK_IDENT,
            line: oline,
            col:  ocol,
            text: vname,
            ns:   p.curns,
        }));
        return AstPatItem { lo: idn, hi: NO_ID, dot: true };
    }
    let lo = ps_parse_pattern_bound(p, src);
    if p.failed { return AstPatItem {}; }
    var hi: u32 = NO_ID;
    var incl = false;
    if ps_is_next(p, src, TK_DOTDOT) {
        if ps_kind(p) == TK_ASSIGN {
            ps_role(p, TR_GLUE | TR_GLUE_LEFT);
            ps_next(p, src);
            incl = true;
        }
        hi = ps_parse_pattern_bound(p, src);
    }
    return AstPatItem { lo: lo, hi: hi, dot: false, incl: incl };
}

recursive fn ps_parse_arms(p: ParseState&, src: const u8[:]) -> u32, u32 {
    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.stmt_level = false;
    p.stmt_ended = false;
    let abase = g_tmp_arms.len;

    while ps_kind(p) != TK_RCURLY && !p.failed {
        if ps_kind(p) == TK_CONST && ps_peek_kind(p, 1) == TK_FOR {
            let ex = ps_parse_const_for(p, src, false, true);
            if p.failed { break; }
            g_tmp_arms.push(AstMatchArm { expansion: ex });
        } else if ps_kind(p) == TK_CONST && ps_peek_kind(p, 1) == TK_IF {
            let ex = ps_parse_const_if(p, src, false, true);
            if p.failed { break; }
            g_tmp_arms.push(AstMatchArm { expansion: ex });
        } else {
            // ParsePattern inline to stay flat and fast
            var arm = AstMatchArm {};
            if ps_at_ident(p, src, "_") {
                ps_next(p, src);
                if ps_kind(p) == TK_COMMA {
                    ps_fail(p, src, "_ cannot be listed with other patterns");
                    break;
                }
                arm.is_wildcard = true;
            } else if ps_is_next(p, src, TK_LBRACKET) {
                // Byte-slice / array destructuring pattern: `[0x16, 0x03, ver, ..body]`
                arm.is_slice_pat = true;
                let pbase = g_tmp_patitems.len;
                while ps_kind(p) != TK_RBRACKET && !p.failed {
                    if ps_is_next(p, src, TK_DOTDOT) {
                        arm.has_rest = true;
                        if ps_at_ident(p, src, "_") {
                            ps_next(p, src);
                        } else if ps_kind(p) == TK_IDENT {
                            arm.binder = ps_expect_ident(p, src, "rest slice binding");
                        }
                        let _ = ps_is_next(p, src, TK_COMMA);
                        break;
                    }
                    let el = ps_parse_pattern_bound(p, src);
                    if p.failed { break; }
                    g_tmp_patitems.push(AstPatItem { lo: el, hi: NO_ID, dot: false });
                    if !ps_is_next(p, src, TK_COMMA) { break; }
                }
                if p.failed { ast_pop_tmp_patitems(pbase); break; }
                ps_expect(p, src, TK_RBRACKET, "slice pattern");
                if p.failed { ast_pop_tmp_patitems(pbase); break; }
                let ioff, ilen = ast_commit_patitems(pbase);
                arm.items_off = ioff;
                arm.items_len = ilen;
            } else {
                let pbase = g_tmp_patitems.len;
                while !p.failed {
                    let pi = ps_parse_pattern_item(p, src);
                    if p.failed { break; }
                    g_tmp_patitems.push(pi);
                    let cnt = g_tmp_patitems.len - pbase;
                    let is_bare_ident = pi.lo != NO_ID && g_ast_nodes[pi.lo as i64].kind == NK_IDENT &&
                                        pi.hi == NO_ID && !ast_span_contains_cc(g_ast_nodes[pi.lo as i64].text);
                    if is_bare_ident && (ps_kind(p) == TK_BITAND || ps_kind(p) == TK_IDENT) {
                        if cnt > 1 {
                            ps_fail(p, src, "a list of patterns binds no payload: give the variant an arm of its own");
                            break;
                        }
                        if ps_kind(p) == TK_BITAND { ps_role(p, TR_UNARY); }
                        arm.byref = ps_is_next(p, src, TK_BITAND);
                        arm.binder = ps_expect_ident(p, src, "match binding");
                        if p.failed { break; }
                        if ps_kind(p) == TK_COMMA {
                            ps_fail(p, src, "a list of patterns binds no payload: give the variant an arm of its own");
                            break;
                        }
                        break;
                    }
                    if !ps_is_next(p, src, TK_COMMA) { break; }
                    if ps_is_next(p, src, TK_DOTDOT) {
                        if cnt != 1 || pi.lo == NO_ID || g_ast_nodes[pi.lo as i64].kind != NK_STRLIT || pi.hi != NO_ID {
                            ps_fail(p, src, "'..' rest pattern after comma is only valid after a string literal prefix");
                            break;
                        }
                        arm.has_rest = true;
                        if ps_at_ident(p, src, "_") {
                            ps_next(p, src);
                        } else if ps_kind(p) == TK_IDENT {
                            arm.binder = ps_expect_ident(p, src, "rest slice binding");
                        }
                        break;
                    }
                    if ps_at_ident(p, src, "_") {
                        ps_fail(p, src, "_ cannot be listed with other patterns");
                        break;
                    }
                }
                if p.failed { ast_pop_tmp_patitems(pbase); break; }
                let ioff, ilen = ast_commit_patitems(pbase);
                arm.items_off = ioff;
                arm.items_len = ilen;
            }
            if p.failed { break; }
            if ps_is_next(p, src, TK_IF) {
                arm.guard_expr = ps_parse_expr(p, src);
                if p.failed { break; }
            }
            ps_expect(p, src, TK_FATARROW, "match arm");
            if p.failed { break; }
            arm.body = ps_parse_expr(p, src);
            if p.failed { break; }
            g_tmp_arms.push(arm);
        }
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    if p.failed { ast_pop_tmp_arms(abase); return 0, 0; }
    return ast_commit_arms(abase);
}

recursive fn ps_parse_match(p: ParseState&, src: const u8[:]) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_next(p, src);
    let scrut = ps_parse_scrutinee(p, src);
    if p.failed { return NO_ID; }
    let open_off = ps_cur_off(p);
    ps_expect(p, src, TK_LCURLY, "match expression");
    if p.failed { return NO_ID; }
    let aoff, alen = ps_parse_arms(p, src);
    if p.failed { return NO_ID; }
    if ps_arms_take_comma(aoff, alen) { ps_role_at(p, open_off, TR_LIST); }
    ps_expect(p, src, TK_RCURLY, "match expression");
    if p.failed { return NO_ID; }
    if alen == 0 {
        ps_fail(p, src, "match must have at least one arm");
        return NO_ID;
    }
    return ps_finish(p, ast_new_node(AstNode {
        kind: NK_MATCHEXPR,
        line: line,
        col:  col,
        a:    scrut,
        b:    aoff,
        c:    alen,
    }));
}

recursive fn ps_parse_binary(p: ParseState&, src: const u8[:], minprec: i64) -> u32 {
    var l = ps_parse_unary(p, src);
    if p.failed { return NO_ID; }
    while !p.failed {
        if p.stmt_ended { return l; }
        let op = ps_kind(p);
        let prec = tok_bin_prec(op);
        if prec < minprec || prec == 0 { return l; }
        let line, col = ps_cur_line_col(p);
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.stmt_level = false;
        p.stmt_ended = false;
        let r = ps_parse_binary(p, src, prec + 1);
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed { return NO_ID; }
        l = ps_finish(p, ast_new_node(AstNode {
            kind: NK_BINARY,
            op:   op,
            line: line,
            col:  col,
            a:    l,
            b:    r,
        }));
    }
    return l;
}

recursive fn ps_parse_unary(p: ParseState&, src: const u8[:]) -> u32 {
    if p.failed { return NO_ID; }
    let line, col = ps_cur_line_col(p);
    if ps_at_ident(p, src, "await") {
        let nx = ps_peek_kind(p, 1);
        if nx == TK_IDENT || nx == TK_COLONCOLON {
            if !ps_depth_enter(p, src) { return NO_ID; }
            defer p.depth -= 1;
            ps_next(p, src);
            let op_expr = ps_parse_unary(p, src);
            if p.failed { return NO_ID; }
            let callee = ast_new_node(AstNode {
                kind: NK_IDENT,
                line: line,
                col:  col,
                text: ast_text_add("task#await"),
                ns:   p.curns,
            });
            let aoff = g_ast_node_ids.len as u32;
            g_ast_node_ids.push(op_expr);
            let cidx = g_ast_calls.len as u32;
            g_ast_calls.push(AstCallData { args_off: aoff, args_len: 1 });
            return ps_finish(p, ast_new_node(AstNode {
                kind:  NK_CALL,
                flags: NF_FLAG2,
                line:  line,
                col:   col,
                a:     callee,
                b:     cidx,
            }));
        }
    }
    let k = ps_kind(p);
    if k == TK_MINUS || k == TK_NOT || k == TK_BITNOT || k == TK_BITAND {
        if !ps_depth_enter(p, src) { return NO_ID; }
        defer p.depth -= 1;
        ps_role(p, TR_UNARY);
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.stmt_level = false;
        p.stmt_ended = false;
        let ch = ps_parse_unary(p, src);
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed { return NO_ID; }
        return ps_finish(p, ast_new_node(AstNode {
            kind: NK_UNARY,
            op:   k,
            line: line,
            col:  col,
            a:    ch,
        }));
    }
    return ps_parse_postfix(p, src);
}

recursive fn ps_try_parse_tyargs(p: ParseState&, src: const u8[:]) -> bool, u32, u32 {
    let save_pos = p.pos;
    let save_shr = p.shr_half;
    let mark = ast_mark();
    let role_mark = g_ast_roles.len;
    let tbase = g_tmp_types.len;
    p.tentative += 1;
    ps_role(p, TR_ANGLE_OPEN);
    ps_next(p, src); // '<'

    var ok = true;
    while !p.failed {
        let ta = ps_parse_type(p, src);
        if p.failed { ok = false; break; }
        g_tmp_types.push(ta);
        if !ps_is_next(p, src, TK_COMMA) { break; }
        if ps_kind(p) == TK_GT || ps_kind(p) == TK_SHR { break; }
    }
    if ok && !p.failed {
        if !p.shr_half && ps_kind(p) == TK_SHR {
            ps_role(p, TR_ANGLE_CLOSE);
            p.shr_half = true;
        } else if ps_kind(p) == TK_GT {
            ps_role(p, TR_ANGLE_CLOSE);
            ps_next(p, src);
        } else {
            ok = false;
        }
    }
    if ok && !p.failed {
        let nk = ps_kind(p);
        if nk == TK_LPAREN || (nk == TK_LCURLY && !p.no_struct_lit) {
            p.tentative -= 1;
            let off, len = ast_commit_types(tbase);
            return true, off, len;
        }
        if nk == TK_DOT && ps_peek_kind(p, 1) == TK_IDENT {
            p.tentative -= 1;
            let off, len = ast_commit_types(tbase);
            return true, off, len;
        }
    }
    p.tentative -= 1;
    p.failed = false;
    p.pos = save_pos;
    p.shr_half = save_shr;
    ast_pop_tmp_types(tbase);
    ast_drop_since(mark);
    ps_drop_roles(p, role_mark);
    return false, 0, 0;
}

recursive fn ps_parse_call_rest(
    p:      ParseState&,
    src:    const u8[:],
    callee: u32,
    ty_off: u32,
    ty_len: u32,
    line:   u32,
    col:    u32,
) -> u32 {
    let abase = g_tmp_nodes.len;
    let nbase = g_tmp_spans.len;
    var has_named = false;

    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = false;
    p.stmt_level = false;
    p.stmt_ended = false;

    while ps_kind(p) != TK_RPAREN && !p.failed {
        if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLON {
            let aname = ast_text_add(ps_raw(p, src));
            var j = nbase;
            while j < g_tmp_spans.len {
                if g_tmp_spans[j].len > 0 && ast_span_eq(g_tmp_spans[j], aname) {
                    g_err_buf.clear();
                    g_err_buf.append("duplicate argument name: ");
                    g_err_buf.append(ast_str(aname));
                    ps_fail(p, src, g_err_buf[..]);
                    break;
                }
                j += 1;
            }
            if p.failed { break; }
            let cur_args = g_tmp_nodes.len - abase;
            while g_tmp_spans.len - nbase < cur_args {
                g_tmp_spans.push(AstSpan {});
            }
            g_tmp_spans.push(aname);
            has_named = true;
            ps_next(p, src); // ident
            ps_next(p, src); // ':'
        } else if has_named {
            ps_fail(p, src, "positional argument cannot follow a named argument");
            break;
        }
        let arg = ps_parse_expr(p, src);
        if p.failed { break; }
        g_tmp_nodes.push(arg);
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    if !p.failed { ps_expect(p, src, TK_RPAREN, "call arguments"); }

    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;

    if p.failed {
        ast_pop_tmp_nodes(abase);
        ast_pop_tmp_spans(nbase);
        return NO_ID;
    }

    let aoff, alen = ast_commit_nodes(abase);
    let noff, nlen = ast_commit_spans(nbase);
    var trailing: u32 = NO_ID;
    if ps_kind(p) == TK_LCURLY && !p.no_struct_lit {
        trailing = ps_parse_fun_val(p, src);
        if p.failed { return NO_ID; }
        if p.stmt_level { p.stmt_ended = true; }
    }
    let cidx = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData {
        tyargs_off:   ty_off,
        tyargs_len:   ty_len,
        args_off:     aoff,
        args_len:     alen,
        argnames_off: noff,
        argnames_len: nlen,
        trailing:     trailing,
    });
    return ps_finish(p, ast_new_node(AstNode {
        kind: NK_CALL,
        line: line,
        col:  col,
        a:    callee,
        b:    cidx,
    }));
}

recursive fn ps_parse_index_or_slice(p: ParseState&, src: const u8[:], obj: u32, line: u32, col: u32) -> u32 {
    ps_next(p, src); // '['
    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = false;
    p.stmt_level = false;
    p.stmt_ended = false;

    var lo: u32 = NO_ID;
    var lo_end = false;
    var is_slice = ps_kind(p) == TK_DOTDOT;
    if !is_slice {
        if ps_kind(p) == TK_XOR { ps_role(p, TR_UNARY); }
        lo_end = ps_is_next(p, src, TK_XOR);
        lo = ps_parse_expr(p, src);
        if !p.failed { is_slice = ps_kind(p) == TK_DOTDOT; }
    }
    var res: u32 = NO_ID;
    if !p.failed {
        if is_slice {
            ps_next(p, src); // '..'
            var hi: u32 = NO_ID;
            var hi_end = false;
            if ps_kind(p) != TK_RBRACKET {
                if ps_kind(p) == TK_XOR { ps_role(p, TR_UNARY); }
                hi_end = ps_is_next(p, src, TK_XOR);
                hi = ps_parse_expr(p, src);
            }
            if !p.failed {
                let sflags: u16 = (if lo_end { NF_FLAG0 } else { 0 }) |
                                  (if hi_end { NF_FLAG1 } else { 0 });
                res = ast_new_node(AstNode {
                    kind:  NK_SLICEEXPR,
                    flags: sflags,
                    line:  line,
                    col:   col,
                    a:     obj,
                    b:     lo,
                    c:     hi,
                });
            }
        } else {
            if lo_end {
                ps_fail(p, src, "'^' bounds are only valid in slices");
            } else {
                res = ast_new_node(AstNode {
                    kind: NK_INDEX,
                    line: line,
                    col:  col,
                    a:    obj,
                    b:    lo,
                });
            }
        }
    }
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    if p.failed { return NO_ID; }
    ps_expect(p, src, TK_RBRACKET, "indexing");
    if p.failed { return NO_ID; }
    return ps_finish(p, res);
}

recursive fn ps_parse_postfix(p: ParseState&, src: const u8[:]) -> u32 {
    var e = ps_parse_primary(p, src);
    if p.failed { return NO_ID; }
    while !p.failed {
        if p.stmt_ended { return e; }
        let line, col = ps_cur_line_col(p);
        let k = ps_kind(p);
        if k == TK_LPAREN {
            ps_role(p, TR_LIST);
            ps_next(p, src);
            let cl = g_ast_nodes[e as i64].line;
            let cc = g_ast_nodes[e as i64].col;
            e = ps_parse_call_rest(p, src, e, 0, 0, cl, cc);
            continue;
        }
        if k == TK_LBRACKET {
            e = ps_parse_index_or_slice(p, src, e, line, col);
            continue;
        }
        if k == TK_DOT || k == TK_QDOT {
            let opt = k == TK_QDOT;
            ps_next(p, src);
            if p.failed { return NO_ID; }
            if !opt && ps_kind(p) != TK_IDENT && p.tentative == 0 {
                g_err_buf.clear();
                g_err_buf.append("expected identifier in field access, found '");
                g_err_buf.append(ps_tok_str(p, src));
                g_err_buf.push('\'');
                ps_report_at_tok(p, src, g_err_buf[..]);
                let d = ps_finish(p, ast_new_node(AstNode {
                    kind:  NK_DOT,
                    flags: NF_FLAG1,
                    line:  line,
                    col:   col,
                    a:     e,
                    ns:    p.curns,
                }));
                p.pendingdot = d;
                if p.curfn != NO_ID {
                    g_ast_fns[p.curfn as i64].flags = g_ast_fns[p.curfn as i64].flags | FNF_BROKEN;
                }
                return d;
            }
            let name = ps_expect_ident(p, src, if opt { "optional chaining" } else { "field access" });
            if p.failed { return NO_ID; }
            if ps_kind(p) == TK_LT {
                let nel, nec = ps_prev_end(p);
                let save_pos = p.pos;
                let save_shr = p.shr_half;
                let mark = ast_mark();
                let rmark = g_ast_roles.len;
                let ok, toff, tlen = ps_try_parse_tyargs(p, src);
                if ok {
                    if ps_kind(p) == TK_LPAREN {
                        ps_role(p, TR_LIST);
                        ps_next(p, src);
                        let dflags: u16 = if opt { NF_FLAG0 } else { 0 };
                        let d = ps_finish_at(ast_new_node(AstNode {
                            kind:  NK_DOT,
                            flags: dflags,
                            line:  line,
                            col:   col,
                            a:     e,
                            text:  name,
                            ns:    p.curns,
                        }), nel, nec);
                        e = ps_parse_call_rest(p, src, d, toff, tlen, line, col);
                        continue;
                    }
                    p.pos = save_pos;
                    p.shr_half = save_shr;
                    ast_drop_since(mark);
                    ps_drop_roles(p, rmark);
                }
            }
            if !opt && ps_kind(p) == TK_LCURLY && !p.no_struct_lit && g_ast_nodes[e as i64].kind == NK_IDENT {
                let en = g_ast_nodes[e as i64];
                let base_ty = ps_new_unresolved_type(p, en.text, en.line, en.col);
                let vty = ast_new_type(AstType {
                    kind: TY_VARIANT,
                    line: line,
                    col:  col,
                    sub:  base_ty,
                    name: name,
                });
                e = ps_parse_struct_lit_body(p, src, vty, line, col);
            } else {
                let dflags: u16 = if opt { NF_FLAG0 } else { 0 };
                e = ps_finish(p, ast_new_node(AstNode {
                    kind:  NK_DOT,
                    flags: dflags,
                    line:  line,
                    col:   col,
                    a:     e,
                    text:  name,
                    ns:    p.curns,
                }));
            }
            continue;
        }
        if k == TK_QUESTION {
            ps_next(p, src);
            e = ps_finish(p, ast_new_node(AstNode {
                kind: NK_TRY_PROP,
                line: line,
                col:  col,
                a:    e,
            }));
            continue;
        }
        if ps_at_ident(p, src, "catch") &&
           (ps_peek_kind(p, 1) == TK_BITOR || ps_peek_kind(p, 1) == TK_LCURLY) {
            ps_next(p, src); // 'catch'
            var binder = AstSpan {};
            if ps_is_next(p, src, TK_BITOR) {
                binder = ps_expect_ident(p, src, "catch error binder");
                if p.failed { return NO_ID; }
                ps_expect(p, src, TK_BITOR, "catch error binder");
                if p.failed { return NO_ID; }
            }
            let body = ps_parse_expr(p, src);
            if p.failed { return NO_ID; }
            e = ps_finish(p, ast_new_node(AstNode {
                kind: NK_CATCH,
                line: line,
                col:  col,
                a:    e,
                b:    body,
                text: binder,
            }));
            continue;
        }
        if k == TK_AS {
            ps_next(p, src);
            if ps_kind(p) == TK_NOT { ps_role(p, TR_GLUE_LEFT); }
            let unchk = ps_is_next(p, src, TK_NOT);
            let ty = ps_parse_type(p, src);
            if p.failed { return NO_ID; }
            let cflags: u16 = if unchk { NF_FLAG0 } else { 0 };
            e = ps_finish(p, ast_new_node(AstNode {
                kind:  NK_ASCAST,
                flags: cflags,
                line:  line,
                col:   col,
                a:     e,
                b:     ty,
            }));
            continue;
        }
        return e;
    }
    return e;
}

recursive fn ps_parse_async_block(p: ParseState&, src: const u8[:]) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_next(p, src); // 'async'
    var ret_ty: u32 = NO_ID;
    if ps_is_next(p, src, TK_ARROW) {
        ret_ty = ps_parse_type(p, src);
        if p.failed { return NO_ID; }
    }
    let fn_id = g_ast_fns.len as u32;
    g_err_buf.clear();
    g_err_buf.append("async#block");
    sh_append_i64(g_err_buf, (fn_id as i64) + 1);
    let fname = ast_text_add(g_err_buf[..]);
    let fqname = ast_qname(p.curns, fname);
    var roff:   u32 = 0;
    var rlen:   u32 = 0;
    var fflags: u32 = FNF_ASYNC;
    if ret_ty != NO_ID {
        roff = g_ast_type_ids.len as u32;
        g_ast_type_ids.push(ret_ty);
        rlen = 1;
        fflags = fflags | FNF_HAS_RETS;
    }
    g_ast_fns.push(AstFn {
        name:     fname,
        ns:       p.curns,
        qname:    fqname,
        line:     line,
        col:      col,
        fileidx:  p.fileidx,
        flags:    fflags,
        rets_off: roff,
        rets_len: rlen,
    });
    let saved_fn = p.curfn;
    p.curfn = fn_id;
    let body = ps_parse_block_expr(p, src, "async block");
    p.curfn = saved_fn;
    if p.failed { return NO_ID; }
    let el, ec = ps_prev_end(p);
    g_ast_fns[fn_id as i64].body = body;
    g_ast_fns[fn_id as i64].end_line = el;
    g_ast_fns[fn_id as i64].end_col = ec;
    if (g_ast_fns[fn_id as i64].flags & FNF_BROKEN) == 0 {
        ps_validate_async_fn(p, src, fn_id);
        if p.failed { return NO_ID; }
    }
    let callee = ast_new_node(AstNode { kind: NK_IDENT, line: line, col: col, text: fname, ns: p.curns });
    let cidx = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData { async_block_fn: fn_id });
    let c = ps_finish(p, ast_new_node(AstNode {
        kind:  NK_CALL,
        flags: NF_FLAG3,
        line:  line,
        col:   col,
        a:     callee,
        b:     cidx,
    }));
    if p.stmt_level && ps_kind(p) != TK_DOT && ps_kind(p) != TK_QDOT {
        p.stmt_ended = true;
    }
    return c;
}

recursive fn ps_parse_closure(p: ParseState&, src: const u8[:], line: u32, col: u32) -> u32 {
    ps_next(p, src); // 'fn'
    let st_id = g_ast_structs.len as u32;
    g_err_buf.clear();
    g_err_buf.append("closure#");
    sh_append_i64(g_err_buf, (st_id as i64) + 1);
    let cname = ast_text_add(g_err_buf[..]);
    let fn_id = g_ast_fns.len as u32;
    g_ast_structs.push(AstStruct {
        name:       cname,
        qname:      cname,
        line:       line,
        col:        col,
        fileidx:    p.fileidx,
        closure_fn: fn_id,
    });
    g_ast_fns.push(AstFn {
        name:    cname,
        qname:   cname,
        line:    line,
        col:     col,
        fileidx: p.fileidx,
    });
    let env_ty = ast_new_type(AstType {
        kind: TY_STRUCT,
        line: line,
        col:  col,
        sub:  st_id,
    });

    let fbase = g_tmp_fields.len;
    let ibase = g_tmp_inits.len;
    let pbase = g_tmp_params.len;
    let nbase = g_tmp_spans2.len; // duplicate binding name check

    g_tmp_params.push(AstParam {
        name:    ast_text_add("closure#env"),
        line:    line,
        col:     col,
        type_id: env_ty,
    });

    if ps_kind(p) == TK_LBRACKET {
        ps_role(p, TR_LIST | TR_GLUE_LEFT);
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.no_struct_lit = false;
        p.stmt_level = false;
        p.stmt_ended = false;
        while ps_kind(p) != TK_RBRACKET && !p.failed {
            let fline, fcol = ps_cur_line_col(p);
            let fnm = ps_expect_ident(p, src, "closure capture");
            if p.failed { break; }
            let fel, fec = ps_prev_end(p);
            var j = nbase;
            while j < g_tmp_spans2.len {
                if ast_span_eq(g_tmp_spans2[j], fnm) {
                    g_err_buf.clear();
                    g_err_buf.append("duplicate closure capture: ");
                    g_err_buf.append(ast_str(fnm));
                    ps_fail(p, src, g_err_buf[..]);
                    break;
                }
                j += 1;
            }
            if p.failed { break; }
            g_tmp_spans2.push(fnm);
            ps_expect(p, src, TK_COLON, "closure capture");
            if p.failed { break; }
            let fty = ps_parse_type(p, src);
            if p.failed { break; }
            var init_e: u32 = NO_ID;
            if ps_is_next(p, src, TK_ASSIGN) {
                init_e = ps_parse_expr(p, src);
            } else {
                init_e = ps_finish_at(ast_new_node(AstNode {
                    kind: NK_IDENT,
                    line: fline,
                    col:  fcol,
                    text: fnm,
                    ns:   p.curns,
                }), fel, fec);
            }
            if p.failed { break; }
            g_tmp_fields.push(AstField {
                name:     fnm,
                line:     fline,
                col:      fcol,
                type_id:  fty,
                is_const: true,
            });
            g_tmp_inits.push(AstFieldInit { name: fnm, val: init_e });
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        if !p.failed { ps_expect(p, src, TK_RBRACKET, "closure captures"); }
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed {
            ast_pop_tmp_fields(fbase);
            ast_pop_tmp_inits(ibase);
            ast_pop_tmp_params(pbase);
            ast_pop_tmp_spans2(nbase);
            return NO_ID;
        }
    }

    if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
    ps_expect(p, src, TK_LPAREN, "closure parameters");
    while !p.failed && ps_kind(p) != TK_RPAREN {
        let is_v = ps_is_next(p, src, TK_VAR);
        let pline, pcol = ps_cur_line_col(p);
        let pnm = ps_expect_ident(p, src, "closure parameter");
        if p.failed { break; }
        var j = nbase;
        while j < g_tmp_spans2.len {
            if ast_span_eq(g_tmp_spans2[j], pnm) {
                g_err_buf.clear();
                g_err_buf.append("duplicate closure binding: ");
                g_err_buf.append(ast_str(pnm));
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            j += 1;
        }
        if p.failed { break; }
        g_tmp_spans2.push(pnm);
        ps_expect(p, src, TK_COLON, "closure parameter");
        if p.failed { break; }
        let pty = ps_parse_type(p, src);
        if p.failed { break; }
        g_tmp_params.push(AstParam { name: pnm, line: pline, col: pcol, type_id: pty, is_var: is_v });
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    if !p.failed { ps_expect(p, src, TK_RPAREN, "closure parameters"); }
    ast_pop_tmp_spans2(nbase);
    if p.failed {
        ast_pop_tmp_fields(fbase);
        ast_pop_tmp_inits(ibase);
        ast_pop_tmp_params(pbase);
        return NO_ID;
    }

    var roff: u32 = 0;
    var rlen: u32 = 0;
    var has_rets = false;
    if ps_is_next(p, src, TK_ARROW) {
        has_rets = true;
        let rbase = g_tmp_types.len;
        while !p.failed {
            let rt = ps_parse_type(p, src);
            if p.failed { break; }
            g_tmp_types.push(rt);
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        if p.failed {
            ast_pop_tmp_types(rbase);
            ast_pop_tmp_fields(fbase);
            ast_pop_tmp_inits(ibase);
            ast_pop_tmp_params(pbase);
            return NO_ID;
        }
        let ro, rl = ast_commit_types(rbase);
        roff = ro; rlen = rl;
    }

    let foff, flen = ast_commit_fields(fbase);
    let ioff, ilen = ast_commit_inits(ibase);
    let poff, plen = ast_commit_params(pbase);

    let saved_fn = p.curfn;
    p.curfn = fn_id;
    let cbody = ps_parse_block_expr(p, src, "closure body");
    p.curfn = saved_fn;
    if p.failed { return NO_ID; }

    let el, ec = ps_prev_end(p);
    g_ast_structs[st_id as i64].fields_off = foff;
    g_ast_structs[st_id as i64].fields_len = flen;
    g_ast_structs[st_id as i64].end_line = el;
    g_ast_structs[st_id as i64].end_col = ec;

    g_ast_fns[fn_id as i64].params_off = poff;
    g_ast_fns[fn_id as i64].params_len = plen;
    g_ast_fns[fn_id as i64].rets_off = roff;
    g_ast_fns[fn_id as i64].rets_len = rlen;
    if has_rets { g_ast_fns[fn_id as i64].flags = g_ast_fns[fn_id as i64].flags | FNF_HAS_RETS; }
    g_ast_fns[fn_id as i64].closure_body = cbody;
    // Wrap closure body with `let cap: T = closure#env.cap;` bindings (`src/parser.h:2319-2368`)
    let cb_n = g_ast_nodes[cbody as i64];
    let sbase_c = g_tmp_nodes.len;
    var cfi: u32 = 0;
    while cfi < flen {
        let cf = g_ast_fields[(foff + cfi) as i64];
        let recv_id = ast_new_node(AstNode {
            kind: NK_IDENT,
            line: cf.line,
            col:  cf.col,
            text: ast_text_add("closure#env"),
            ns:   p.curns,
        });
        let dot_id = ast_new_node(AstNode {
            kind: NK_DOT,
            line: cf.line,
            col:  cf.col,
            a:    recv_id,
            text: cf.name,
            ns:   p.curns,
        });
        let c_noff = g_ast_spans.len as u32;
        g_ast_spans.push(cf.name);
        let c_ioff = g_ast_node_ids.len as u32;
        g_ast_node_ids.push(dot_id);
        let c_vd = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(AstVarDeclData {
            names_off: c_noff,
            names_len: 1,
            inits_off: c_ioff,
            inits_len: 1,
            type_id:   cf.type_id,
        });
        let bind_id = ast_new_node(AstNode {
            kind: NK_VARDECL,
            line: cf.line,
            col:  cf.col,
            b:    c_vd,
            ns:   p.curns,
        });
        g_tmp_nodes.push(bind_id);
        cfi += 1;
    }
    var c_tail = NO_ID;
    var c_brk: i32 = 0;
    if cb_n.kind == NK_BLOCK {
        var csi: u32 = 0;
        while csi < cb_n.b {
            g_tmp_nodes.push(g_ast_node_ids[(cb_n.a + csi) as i64]);
            csi += 1;
        }
        c_tail = cb_n.c;
        if cb_n.ebind > 0 { c_brk = cb_n.ebind + (flen as i32); }
    } else {
        c_tail = cbody;
    }
    let w_off, w_len = ast_commit_nodes(sbase_c);
    let wbody = ast_new_node(AstNode {
        kind:     NK_BLOCK,
        ebind:    c_brk,
        line:     cb_n.line,
        col:      cb_n.col,
        end_line: el,
        end_col:  ec,
        a:        w_off,
        b:        w_len,
        c:        c_tail,
    });
    g_ast_fns[fn_id as i64].body = wbody;
    g_ast_fns[fn_id as i64].end_line = el;
    g_ast_fns[fn_id as i64].end_col = ec;

    let sidx = g_ast_slits.len as u32;
    g_ast_slits.push(AstStructLitData { type_id: env_ty, inits_off: ioff, inits_len: ilen });
    return ps_finish(p, ast_new_node(AstNode { kind: NK_STRUCTLIT, line: line, col: col, b: sidx }));
}

recursive fn ps_parse_array_lit(p: ParseState&, src: const u8[:], line: u32, col: u32) -> u32 {
    let open_off = ps_cur_off(p);
    ps_next(p, src); // '['
    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = false;
    p.stmt_level = false;
    p.stmt_ended = false;

    var res: u32 = NO_ID;
    if ps_is_next(p, src, TK_DOTDOT) {
        let cap = ps_parse_expr(p, src);
        if !p.failed {
            res = ast_new_node(AstNode { kind: NK_ARRAYLIT, flags: NF_FLAG1, line: line, col: col, c: cap });
        }
    } else if ps_kind(p) != TK_RBRACKET {
        let first = ps_parse_expr(p, src);
        if !p.failed {
            if ps_is_next(p, src, TK_SEMI) {
                let cnt = ps_parse_expr(p, src);
                if !p.failed {
                    res = ast_new_node(AstNode {
                        kind:  NK_ARRAYLIT,
                        flags: NF_FLAG0,
                        line:  line,
                        col:   col,
                        a:     first,
                        b:     cnt,
                    });
                }
            } else {
                ps_role_at(p, open_off, TR_LIST);
                let base = g_tmp_nodes.len;
                g_tmp_nodes.push(first);
                while !p.failed && ps_is_next(p, src, TK_COMMA) && ps_kind(p) != TK_RBRACKET {
                    let elem = ps_parse_expr(p, src);
                    if p.failed { break; }
                    g_tmp_nodes.push(elem);
                }
                if p.failed {
                    ast_pop_tmp_nodes(base);
                } else {
                    let eoff, elen = ast_commit_nodes(base);
                    res = ast_new_node(AstNode {
                        kind: NK_ARRAYLIT,
                        line: line,
                        col:  col,
                        a:    eoff,
                        b:    elen,
                    });
                }
            }
        }
    } else {
        res = ast_new_node(AstNode { kind: NK_ARRAYLIT, line: line, col: col, a: 0, b: 0 });
    }
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    if p.failed { return NO_ID; }
    ps_expect(p, src, TK_RBRACKET, "array literal");
    if p.failed { return NO_ID; }
    return ps_finish(p, res);
}

recursive fn ps_parse_const_query(p: ParseState&, src: const u8[:], line: u32, col: u32) -> u32 {
    let qkind: u8 = if ps_at_ident(p, src, "same") { Q_SAME } else { Q_HAS_DEFAULT };
    ps_next(p, src);
    ps_role(p, TR_ANGLE_OPEN);
    ps_expect(p, src, TK_LT, "const if query");
    if p.failed { return NO_ID; }
    var name_sp = AstSpan {};
    var t0: u32 = NO_ID;
    var t1: u32 = NO_ID;
    if qkind == Q_HAS_DEFAULT {
        name_sp = ps_expect_ident(p, src, "has_default");
    } else {
        t0 = ps_parse_type(p, src);
        if !p.failed { ps_expect(p, src, TK_COMMA, "same, which takes two types"); }
        if !p.failed { t1 = ps_parse_type(p, src); }
        if !p.failed && ps_kind(p) == TK_COMMA {
            ps_fail(p, src, "same takes exactly two types");
        }
    }
    if !p.failed { ps_expect_closing_angle(p, src, "const if query"); }
    if p.failed { return NO_ID; }
    return ps_finish(p, ast_new_node(AstNode {
        kind: NK_CONSTQUERY,
        op:   qkind,
        line: line,
        col:  col,
        a:    t0,
        b:    t1,
        text: name_sp,
    }));
}

recursive fn ps_parse_init_list(
    p:            ParseState&,
    src:          const u8[:],
    fragment:     bool,
    allow_spread: bool,
) -> u32, u32, bool, u32 {
    if ps_kind(p) == TK_LCURLY { ps_role(p, TR_LIST); }
    ps_expect(p, src, TK_LCURLY, "constructor initializers");
    if p.failed { return 0, 0, false, NO_ID; }

    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = false;
    p.stmt_level = false;
    p.stmt_ended = false;

    let ibase = g_tmp_inits.len;
    var defall = false;
    var spread: u32 = NO_ID;

    while ps_kind(p) != TK_RCURLY && !p.failed {
        if ps_is_next(p, src, TK_DOTDOT) {
            if fragment {
                ps_fail(p, src, "trailing .. belongs to the whole constructor, not a const for fragment");
                break;
            }
            if allow_spread && ps_kind(p) != TK_RCURLY && ps_kind(p) != TK_COMMA {
                spread = ps_parse_expr(p, src);
                if !p.failed { let _ = ps_is_next(p, src, TK_COMMA); }
            } else {
                defall = true;
            }
            break;
        }
        if ps_kind(p) == TK_CONST && (ps_peek_kind(p, 1) == TK_FOR || ps_peek_kind(p, 1) == TK_IF) {
            let ex = if ps_peek_kind(p, 1) == TK_FOR {
                ps_parse_const_for(p, src, true, false)
            } else {
                ps_parse_const_if(p, src, true, false)
            };
            if p.failed { break; }
            g_tmp_inits.push(AstFieldInit { val: ex });
            if !ps_is_next(p, src, TK_COMMA) { break; }
            continue;
        }
        var fname = AstSpan {};
        if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLON {
            fname = ast_text_add(ps_raw(p, src));
            ps_next(p, src); // ident
            ps_next(p, src); // ':'
        }
        let val = ps_parse_expr(p, src);
        if p.failed { break; }
        g_tmp_inits.push(AstFieldInit { name: fname, val: val });
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
    if p.failed { ast_pop_tmp_inits(ibase); return 0, 0, false, NO_ID; }
    ps_expect(p, src, TK_RCURLY, "struct literal");
    if p.failed { ast_pop_tmp_inits(ibase); return 0, 0, false, NO_ID; }
    let ioff, ilen = ast_commit_inits(ibase);
    return ioff, ilen, defall, spread;
}

recursive fn ps_parse_struct_lit_body(p: ParseState&, src: const u8[:], ty_id: u32, line: u32, col: u32) -> u32 {
    let ioff, ilen, defall, spread = ps_parse_init_list(p, src, false, true);
    if p.failed { return NO_ID; }
    let sidx = g_ast_slits.len as u32;
    g_ast_slits.push(AstStructLitData {
        type_id:   ty_id,
        inits_off: ioff,
        inits_len: ilen,
        spread:    spread,
    });
    let sflags: u16 = if defall { NF_FLAG0 } else { 0 };
    let sl = ps_finish(p, ast_new_node(AstNode {
        kind:  NK_STRUCTLIT,
        flags: sflags,
        line:  line,
        col:   col,
        b:     sidx,
    }));
    var named: u32 = 0;
    var i:     u32 = 0;
    while i < ilen {
        let fi = g_ast_inits[(ioff + i) as i64];
        let fk = g_ast_nodes[fi.val as i64].kind;
        if fk == NK_CONSTFOR || fk == NK_CONSTIF { return sl; }
        if fi.name.len > 0 { named += 1; }
        i += 1;
    }
    if named > 0 && named != ilen {
        ps_fail(p, src, "struct literal mixes named and positional initializers");
        return NO_ID;
    }
    if spread != NO_ID && ilen > 0 && named == 0 {
        ps_fail(p, src, "struct update (..base) requires named field initializers");
        return NO_ID;
    }
    return sl;
}

recursive fn ps_parse_const_for(p: ParseState&, src: const u8[:], initializers: bool, arms: bool) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_expect(p, src, TK_CONST, "const for");
    ps_expect(p, src, TK_FOR, "const for");
    if !p.failed && ps_kind(p) == TK_LT { ps_role(p, TR_ANGLE_OPEN); }
    ps_expect(p, src, TK_LT, "const for bindings");
    if p.failed { return NO_ID; }

    let nbase = g_tmp_spans.len;
    while !p.failed {
        let bnm = ps_expect_ident(p, src, "const for binding");
        if p.failed { break; }
        var j = nbase;
        while j < g_tmp_spans.len {
            if ast_span_eq(g_tmp_spans[j], bnm) {
                g_err_buf.clear();
                g_err_buf.append("duplicate const for binding: ");
                g_err_buf.append(ast_str(bnm));
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            j += 1;
        }
        if p.failed { break; }
        g_tmp_spans.push(bnm);
        if !ps_is_next(p, src, TK_COMMA) { break; }
        if ps_kind(p) == TK_GT { break; }
    }
    if !p.failed { ps_expect_closing_angle(p, src, "const for bindings"); }
    if !p.failed { ps_expect(p, src, TK_IN, "const for"); }
    if p.failed { ast_pop_tmp_spans(nbase); return NO_ID; }
    let noff, nlen = ast_commit_spans(nbase);

    var esrc: u8  = ES_FIELDS;
    var toff: u32 = 0;
    var tlen: u32 = 0;
    var coff: u32 = 0;
    var clen: u32 = 0;
    var has_dns = false;
    var dns = AstSpan {};

    if ps_kind(p) == TK_LBRACKET { ps_role(p, TR_LIST); }
    if ps_is_next(p, src, TK_LBRACKET) {
        esrc = ES_CONSTANTS;
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.no_struct_lit = false;
        p.stmt_level = false;
        p.stmt_ended = false;
        let cbase = g_tmp_nodes.len;
        while ps_kind(p) != TK_RBRACKET && !p.failed {
            let ce = ps_parse_expr(p, src);
            if p.failed { break; }
            g_tmp_nodes.push(ce);
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        if !p.failed { ps_expect(p, src, TK_RBRACKET, "const for constant list"); }
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed { ast_pop_tmp_nodes(cbase); return NO_ID; }
        let co, cl = ast_commit_nodes(cbase);
        coff = co; clen = cl;
    } else {
        let q = ps_expect_ident(p, src, "const for source");
        if p.failed { return NO_ID; }
        if ast_span_eq_str(q, "fields") { esrc = ES_FIELDS; }
        else if ast_span_eq_str(q, "variants") { esrc = ES_VARIANTS; }
        else if ast_span_eq_str(q, "types") { esrc = ES_TYPES; }
        else if ast_span_eq_str(q, "decorated") { esrc = ES_DECORATED; }
        else {
            ps_fail(p, src, "const for source must be fields, variants, types, decorated, or [constants]");
            return NO_ID;
        }
        if ps_kind(p) == TK_LT { ps_role(p, TR_ANGLE_OPEN); }
        ps_expect(p, src, TK_LT, "const for source");
        if p.failed { return NO_ID; }
        let tbase = g_tmp_types.len;
        if esrc == ES_DECORATED {
            let t0 = ps_parse_type(p, src);
            if !p.failed { g_tmp_types.push(t0); ps_expect(p, src, TK_COMMA, "decorated source"); }
            if !p.failed {
                if ps_is_next(p, src, TK_NAMESPACE) {
                    has_dns = true;
                    if ps_is_next(p, src, TK_COLONCOLON) {
                        dns = AstSpan {};
                    } else {
                        let ns_in = ps_expect_ident(p, src, "decorated namespace");
                        if !p.failed {
                            let found, tgt = ast_find_ns_alias(ast_str(ns_in));
                            dns = if found { tgt } else { ns_in };
                        }
                    }
                } else {
                    let t1 = ps_parse_type(p, src);
                    if !p.failed { g_tmp_types.push(t1); }
                }
            }
            if !p.failed { let _ = ps_is_next(p, src, TK_COMMA); }
        } else {
            while ps_kind(p) != TK_GT && ps_kind(p) != TK_SHR && !p.failed {
                let tt = ps_parse_type(p, src);
                if p.failed { break; }
                g_tmp_types.push(tt);
                if !ps_is_next(p, src, TK_COMMA) { break; }
            }
        }
        if !p.failed { ps_expect_closing_angle(p, src, "const for source"); }
        if p.failed { ast_pop_tmp_types(tbase); return NO_ID; }
        let to, tl = ast_commit_types(tbase);
        toff = to; tlen = tl;
        if esrc == ES_FIELDS && tlen != 1 {
            ps_fail(p, src, "fields requires exactly one type");
            return NO_ID;
        }
        if esrc == ES_VARIANTS && tlen != 1 {
            ps_fail(p, src, "variants requires exactly one type");
            return NO_ID;
        }
    }

    let arity: u32 = if esrc == ES_DECORATED { 3 }
                     else if esrc == ES_FIELDS || esrc == ES_VARIANTS { 2 }
                     else { 1 };
    if nlen != arity {
        g_err_buf.clear();
        g_err_buf.append("const for source requires exactly ");
        sh_append_i64(g_err_buf, arity);
        g_err_buf.append(" binding(s)");
        ps_fail(p, src, g_err_buf[..]);
        return NO_ID;
    }

    var body: u32 = NO_ID;
    var ioff: u32 = 0;
    var ilen: u32 = 0;
    var aoff: u32 = 0;
    var alen: u32 = 0;
    if initializers {
        let io, il, _, _ = ps_parse_init_list(p, src, true, false);
        if p.failed { return NO_ID; }
        ioff = io; ilen = il;
    } else if arms {
        let open_off = ps_cur_off(p);
        ps_expect(p, src, TK_LCURLY, "const for arms");
        if p.failed { return NO_ID; }
        let ao, al = ps_parse_arms(p, src);
        if p.failed { return NO_ID; }
        if ps_arms_take_comma(ao, al) { ps_role_at(p, open_off, TR_LIST); }
        ps_expect(p, src, TK_RCURLY, "const for arms");
        if p.failed { return NO_ID; }
        aoff = ao; alen = al;
    } else {
        body = ps_parse_block_expr(p, src, "const for body");
        if p.failed { return NO_ID; }
    }

    let cf_idx = g_ast_cfs.len as u32;
    g_ast_cfs.push(AstConstForData {
        names_off:     noff,
        names_len:     nlen,
        types_off:     toff,
        types_len:     tlen,
        constants_off: coff,
        constants_len: clen,
        deco_ns:       dns,
        body:          body,
        inits_off:     ioff,
        inits_len:     ilen,
        arms_off:      aoff,
        arms_len:      alen,
    });
    let cflags: u16 = (if arms { NF_FLAG0 } else { 0 }) | (if has_dns { NF_FLAG1 } else { 0 });
    return ps_finish(p, ast_new_node(AstNode {
        kind:  NK_CONSTFOR,
        op:    esrc,
        flags: cflags,
        line:  line,
        col:   col,
        b:     cf_idx,
    }));
}

recursive fn ps_parse_const_if(p: ParseState&, src: const u8[:], initializers: bool, arms: bool) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_expect(p, src, TK_CONST, "const if");
    if p.failed { return NO_ID; }
    let bbase = g_tmp_cibr.len;
    var conditional = true;
    while !p.failed {
        var br = AstConstIfBranch {};
        if conditional {
            ps_expect(p, src, TK_IF, "const if");
            if p.failed { break; }
            let saved_cc = p.constcond;
            p.constcond = true;
            br.cond = ps_parse_scrutinee(p, src);
            p.constcond = saved_cc;
            if p.failed { break; }
        }
        if initializers {
            let io, il, _, _ = ps_parse_init_list(p, src, true, false);
            if p.failed { break; }
            br.inits_off = io;
            br.inits_len = il;
        } else if arms {
            let open_off = ps_cur_off(p);
            ps_expect(p, src, TK_LCURLY, "const if arms");
            if p.failed { break; }
            let ao, al = ps_parse_arms(p, src);
            if p.failed { break; }
            if ps_arms_take_comma(ao, al) { ps_role_at(p, open_off, TR_LIST); }
            ps_expect(p, src, TK_RCURLY, "const if arms");
            if p.failed { break; }
            br.arms_off = ao;
            br.arms_len = al;
        } else {
            br.body = ps_parse_block_expr(p, src, "const if body");
            if p.failed { break; }
        }
        g_tmp_cibr.push(br);
        if !conditional || !ps_is_next(p, src, TK_ELSE) { break; }
        if ps_kind(p) == TK_IF {
            ps_fail(p, src, "else if after const if: write else const if for a compile-time condition, or else { if ... } for a runtime one");
            break;
        }
        conditional = ps_is_next(p, src, TK_CONST);
    }
    if p.failed { ast_pop_tmp_cibr(bbase); return NO_ID; }
    let boff, blen = ast_commit_cibr(bbase);
    let cflags: u16 = if arms { NF_FLAG0 } else { 0 };
    return ps_finish(p, ast_new_node(AstNode {
        kind:  NK_CONSTIF,
        flags: cflags,
        line:  line,
        col:   col,
        a:     boff,
        b:     blen,
    }));
}

var g_fstr_args: u32[>..<] = [];
var g_fstr_lit:  u8[>..<]  = [];
var g_fstr_err:  u8[>..<]  = [];

recursive fn ps_parse_fstr(p: ParseState&, src: const u8[:], t: Tok, line: u32, col: u32) -> u32 {
    let raw = src[(t.off as i64)..((t.off + t.len) as i64)];
    if raw.len < 3 || raw[0] != 'f' || raw[1] != '"' || raw[raw.len - 1] != '"' {
        ps_fail(p, src, "malformed f-string literal");
        return NO_ID;
    }
    let body = raw[2..(raw.len - 1)];
    let fbase = g_fstr_args.len;
    let lbase = g_fstr_lit.len;
    defer {
        if g_fstr_args.len > fbase { g_fstr_args.pop_n(g_fstr_args.len - fbase); }
        if g_fstr_lit.len > lbase { g_fstr_lit.pop_n(g_fstr_lit.len - lbase); }
    }
    var i: i64 = 0;

    while i < body.len && !p.failed {
        let ch = body[i];
        if ch == '\\' {
            g_fstr_err.clear();
            let ok_e, cv, np = lex_escaped_char(body, i, '"', g_fstr_err);
            if !ok_e {
                ps_fail(p, src, g_fstr_err[..]);
                return NO_ID;
            }
            g_fstr_lit.push(cv as u8);
            i = np;
            continue;
        }
        if ch == '{' {
            if i + 1 < body.len && body[i + 1] == '{' {
                g_fstr_lit.push('{');
                i += 2;
                continue;
            }
            if g_fstr_lit.len > lbase {
                g_fstr_args.push(ps_finish(p, ast_new_node(AstNode {
                    kind: NK_STRLIT,
                    line: line,
                    col:  col,
                    text: ast_text_add(g_fstr_lit[lbase..g_fstr_lit.len]),
                })));
                g_fstr_lit.pop_n(g_fstr_lit.len - lbase);
            }
            let es = i + 1;
            var j = es;
            var depth: i32 = 1;
            var in_s = false;
            var in_c = false;
            while j < body.len && depth > 0 {
                let c2 = body[j];
                if in_s {
                    if c2 == '\\' && j + 1 < body.len { j += 2; continue; }
                    if c2 == '"' { in_s = false; }
                    j += 1;
                } else if in_c {
                    if c2 == '\\' && j + 1 < body.len { j += 2; continue; }
                    if c2 == '\'' { in_c = false; }
                    j += 1;
                } else {
                    if c2 == '"' { in_s = true; }
                    else if c2 == '\'' { in_c = true; }
                    else if c2 == '{' { depth += 1; }
                    else if c2 == '}' { depth -= 1; }
                    if depth > 0 { j += 1; }
                }
            }
            if depth != 0 {
                ps_fail(p, src, "unclosed '{' in f-string literal");
                return NO_ID;
            }
            let expr_src = body[es..j];
            var all_ws = true;
            for wi in 0..expr_src.len {
                let wc = expr_src[wi];
                if wc != ' ' && wc != '\t' && wc != '\r' && wc != '\n' { all_ws = false; break; }
            }
            if all_ws {
                ps_fail(p, src, "empty interpolation '{}' in f-string literal");
                return NO_ID;
            }
            let tok_mark = g_toks.len;
            let err_mark = g_lex_errs.len;
            let doc_mark = g_lex_docs.len;
            lex_scan_into(expr_src, line);
            var expr_nid: u32 = NO_ID;
            if g_lex_errs.len > err_mark {
                let le = g_lex_errs[err_mark];
                let emsg = g_lex_strs[(le.msg_off as i64)..((le.msg_off + le.msg_len) as i64)];
                ps_fail(p, src, emsg);
            } else {
                var sub = ParseState {
                    pos:     tok_mark,
                    fileidx: p.fileidx,
                    depth:   p.depth + 1,
                    curfn:   p.curfn,
                    filens:  p.filens,
                    curns:   p.curns,
                };
                expr_nid = ps_parse_expr(sub, expr_src);
                if sub.failed {
                    ps_fail(p, src, ast_str(sub.err_msg));
                } else if ps_kind(sub) != TK_EOF {
                    ps_fail(p, src, "unexpected trailing tokens inside f-string interpolation");
                }
            }
            if g_toks.len > tok_mark { g_toks.pop_n(g_toks.len - tok_mark); }
            if g_lex_errs.len > err_mark { g_lex_errs.pop_n(g_lex_errs.len - err_mark); }
            if g_lex_docs.len > doc_mark { g_lex_docs.pop_n(g_lex_docs.len - doc_mark); }
            if p.failed { return NO_ID; }
            g_fstr_args.push(expr_nid);
            i = j + 1;
            continue;
        }
        if ch == '}' {
            if i + 1 < body.len && body[i + 1] == '}' {
                g_fstr_lit.push('}');
                i += 2;
                continue;
            }
            ps_fail(p, src, "unmatched '}' in f-string literal (escape literal braces as '}}')");
            return NO_ID;
        }
        g_fstr_lit.push(ch);
        i += 1;
    }

    if g_fstr_lit.len > lbase || g_fstr_args.len == fbase {
        g_fstr_args.push(ps_finish(p, ast_new_node(AstNode {
            kind: NK_STRLIT,
            line: line,
            col:  col,
            text: ast_text_add(g_fstr_lit[lbase..g_fstr_lit.len]),
        })));
    }
    let callee = ps_finish(p, ast_new_node(AstNode {
        kind: NK_IDENT,
        line: line,
        col:  col,
        text: ast_text_add("str"),
    }));
    let abase = g_tmp_nodes.len;
    for fi in fbase..g_fstr_args.len { g_tmp_nodes.push(g_fstr_args[fi]); }
    let aoff, alen = ast_commit_nodes(abase);
    let cid = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData { args_off: aoff, args_len: alen });
    return ps_finish(p, ast_new_node(AstNode {
        kind: NK_CALL,
        line: line,
        col:  col,
        a:    callee,
        b:    cid,
    }));
}

recursive fn ps_parse_primary(p: ParseState&, src: const u8[:]) -> u32 {
    if p.failed { return NO_ID; }
    if !ps_check_lex_err(p, src) { return NO_ID; }
    let line, col = ps_cur_line_col(p);
    let k = ps_kind(p);
    let t = ps_tok(p);

    if k == TK_INTLIT {
        let idx = g_ast_i64s.len as u32;
        g_ast_i64s.push(g_lex_i64s[t.aux as i64]);
        let txt = ast_text_add(ps_raw(p, src));
        let nflags: u16 = if (t.flags & TF_IUNS) != 0 { NF_FLAG0 } else { 0 };
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode {
            kind:  NK_INTLIT,
            flags: nflags,
            line:  line,
            col:   col,
            a:     idx,
            text:  txt,
        }));
    }
    if k == TK_FLTLIT {
        let idx = g_ast_f64s.len as u32;
        g_ast_f64s.push(g_lex_f64s[t.aux as i64]);
        let txt = ast_text_add(ps_raw(p, src));
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode {
            kind: NK_FLTLIT,
            line: line,
            col:  col,
            a:    idx,
            text: txt,
        }));
    }
    if k == TK_STRLIT {
        if (t.flags & TF_FSTR) != 0 {
            ps_next(p, src);
            return ps_parse_fstr(p, src, t, line, col);
        }
        let sval = ast_text_add(lex_tok_str_val(src, t));
        let nflags: u16 = if (t.flags & TF_MULTILINE) != 0 { NF_FLAG0 } else { 0 };
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode {
            kind:  NK_STRLIT,
            flags: nflags,
            line:  line,
            col:   col,
            text:  sval,
        }));
    }
    if k == TK_TRUE {
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode { kind: NK_BOOLLIT, flags: NF_FLAG0, line: line, col: col }));
    }
    if k == TK_FALSE {
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode { kind: NK_BOOLLIT, line: line, col: col }));
    }
    if k == TK_NULLLIT {
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode { kind: NK_NULLLIT, line: line, col: col }));
    }
    if k == TK_SELF {
        ps_next(p, src);
        return ps_finish(p, ast_new_node(AstNode { kind: NK_SELFREF, line: line, col: col }));
    }
    if k == TK_FN {
        return ps_parse_closure(p, src, line, col);
    }
    if k == TK_LPAREN {
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.no_struct_lit = false;
        p.stmt_level = false;
        p.stmt_ended = false;
        let e = ps_parse_expr(p, src);
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if p.failed { return NO_ID; }
        ps_expect(p, src, TK_RPAREN, "parenthesized expression");
        return e;
    }
    if k == TK_LBRACKET {
        return ps_parse_array_lit(p, src, line, col);
    }
    if k == TK_DOT {
        ps_next(p, src);
        let vname = ps_expect_ident(p, src, "implicit enum variant");
        if p.failed { return NO_ID; }
        if ps_kind(p) == TK_LCURLY && !p.no_struct_lit {
            let sl = ps_parse_struct_lit_body(p, src, NO_ID, line, col);
            if p.failed { return NO_ID; }
            let sidx = g_ast_nodes[sl as i64].b as i64;
            g_ast_slits[sidx].implicit_variant = vname;
            return sl;
        }
        return ps_finish(p, ast_new_node(AstNode {
            kind: NK_DOT,
            line: line,
            col:  col,
            a:    NO_ID,
            text: vname,
            ns:   p.curns,
        }));
    }
    if k == TK_IDENT || k == TK_COLONCOLON {
        if ps_at_async_block(p, src) { return ps_parse_async_block(p, src); }
        if k == TK_IDENT && (ps_at_ident(p, src, "forall") || ps_at_ident(p, src, "exists")) &&
           ps_peek_kind(p, 1) == TK_LPAREN && ps_peek_kind(p, 2) == TK_IDENT && ps_peek_kind(p, 3) == TK_IN {
            let is_ex = ps_at_ident(p, src, "exists");
            ps_next(p, src);
            ps_next(p, src);
            let bvar = ps_expect_ident(p, src, "quantifier variable");
            ps_expect(p, src, TK_IN, "quantifier range");
            let s_nsl = p.no_struct_lit;
            let s_sl = p.stmt_level;
            let s_se = p.stmt_ended;
            p.no_struct_lit = false;
            p.stmt_level = false;
            p.stmt_ended = false;
            let qlo = ps_parse_expr(p, src);
            if !p.failed { ps_expect(p, src, TK_DOTDOT, "quantifier range '..'"); }
            let qhi = if !p.failed { ps_parse_expr(p, src) } else { NO_ID };
            if !p.failed { ps_expect(p, src, TK_RPAREN, "quantifier header"); }
            p.no_struct_lit = s_nsl;
            p.stmt_level = s_sl;
            p.stmt_ended = s_se;
            if p.failed { return NO_ID; }
            let qbody = ps_parse_expr(p, src);
            if p.failed { return NO_ID; }
            return ps_finish(p, ast_new_node(AstNode {
                kind:  NK_QUANT,
                flags: if is_ex { NF_FLAG0 } else { 0 },
                line:  line,
                col:   col,
                a:     qlo,
                b:     qhi,
                c:     qbody,
                text:  bvar,
            }));
        }
        if p.constcond && k == TK_IDENT && ps_peek_kind(p, 1) == TK_LT &&
           (ps_at_ident(p, src, "has_default") || ps_at_ident(p, src, "same")) {
            return ps_parse_const_query(p, src, line, col);
        }
        let name = ps_parse_qname(p, src, "expression");
        if p.failed { return NO_ID; }
        let nel, nec = ps_prev_end(p);
        if ps_kind(p) == TK_LT {
            let ok, toff, tlen = ps_try_parse_tyargs(p, src);
            if ok {
                if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
                if ps_is_next(p, src, TK_LPAREN) {
                    let idn = ps_finish_at(ast_new_node(AstNode {
                        kind: NK_IDENT,
                        line: line,
                        col:  col,
                        text: name,
                        ns:   p.curns,
                    }), nel, nec);
                    return ps_parse_call_rest(p, src, idn, toff, tlen, line, col);
                }
                let ty = ps_new_unresolved_type(p, name, line, col);
                g_ast_types[ty as i64].args_off = toff;
                g_ast_types[ty as i64].args_len = tlen;
                if ps_kind(p) == TK_DOT {
                    let dline, dcol = ps_cur_line_col(p);
                    ps_next(p, src);
                    let vname = ps_expect_ident(p, src, "variant literal");
                    if p.failed { return NO_ID; }
                    if ps_kind(p) == TK_LCURLY && !p.no_struct_lit {
                        let vty = ast_new_type(AstType {
                            kind: TY_VARIANT,
                            line: line,
                            col:  col,
                            sub:  ty,
                            name: vname,
                        });
                        return ps_parse_struct_lit_body(p, src, vty, line, col);
                    }
                    let idn = ps_finish_at(ast_new_node(AstNode {
                        kind: NK_IDENT,
                        line: line,
                        col:  col,
                        text: name,
                        ns:   p.curns,
                    }), nel, nec);
                    return ps_finish(p, ast_new_node(AstNode {
                        kind: NK_DOT,
                        line: dline,
                        col:  dcol,
                        a:    idn,
                        c:    ty,
                        text: vname,
                        ns:   p.curns,
                    }));
                }
                return ps_parse_struct_lit_body(p, src, ty, line, col);
            }
        }
        if ps_kind(p) == TK_LCURLY && !p.no_struct_lit {
            return ps_parse_struct_lit_body(p, src, ps_new_unresolved_type(p, name, line, col), line, col);
        }
        return ps_finish_at(ast_new_node(AstNode {
            kind: NK_IDENT,
            line: line,
            col:  col,
            text: name,
            ns:   p.curns,
        }), nel, nec);
    }

    if p.tentative > 0 { p.failed = true; return NO_ID; }
    g_err_buf.clear();
    g_err_buf.append("expression expected, found '");
    g_err_buf.append(ps_tok_str(p, src));
    g_err_buf.push('\'');
    ps_fail(p, src, g_err_buf[..]);
    return NO_ID;
}

recursive fn ps_parse_fun_val(p: ParseState&, src: const u8[:]) -> u32 {
    let line, col = ps_cur_line_col(p);
    if ps_kind(p) == TK_LCURLY { ps_role(p, TR_FUNVAL); }
    ps_expect(p, src, TK_LCURLY, "function value");
    if p.failed { return NO_ID; }

    var poff: u32 = 0;
    var plen: u32 = 0;
    var explicit = false;

    if ps_kind(p) == TK_IDENT || ps_kind(p) == TK_VAR {
        let save_pos = p.pos;
        let save_shr = p.shr_half;
        let rmark = g_ast_roles.len;
        let mark = ast_mark();
        let pbase = g_tmp_params.len;
        var ok = true;
        var dup_pos: i64 = -1;
        p.tentative += 1;
        while !p.failed {
            let is_v = ps_is_next(p, src, TK_VAR);
            if ps_kind(p) != TK_IDENT { ok = false; break; }
            let pline, pcol = ps_cur_line_col(p);
            let cur_p = p.pos;
            let pnm = ast_text_add(ps_raw(p, src));
            if dup_pos < 0 {
                var j = pbase;
                while j < g_tmp_params.len {
                    if ast_span_eq(g_tmp_params[j].name, pnm) { dup_pos = cur_p; break; }
                    j += 1;
                }
            }
            ps_next(p, src);
            var pty: u32 = NO_ID;
            if ps_is_next(p, src, TK_COLON) {
                pty = ps_parse_type(p, src);
                if p.failed { ok = false; break; }
            }
            g_tmp_params.push(AstParam { name: pnm, line: pline, col: pcol, type_id: pty, is_var: is_v });
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        if !ok || p.failed || !ps_is_next(p, src, TK_FATARROW) { ok = false; }
        p.tentative -= 1;
        p.failed = false;

        if ok {
            if dup_pos >= 0 {
                ast_pop_tmp_params(pbase);
                let dt = g_toks[dup_pos];
                g_err_buf.clear();
                g_err_buf.append("duplicate parameter name: ");
                g_err_buf.append(lex_tok_raw(src, dt));
                ps_fail_at(p, src, g_err_buf[..], dt.line, dt.line_off, dt.off, dt.off, dt.len);
                return NO_ID;
            }
            let po, pl = ast_commit_params(pbase);
            poff = po; plen = pl;
            explicit = true;
        } else {
            p.pos = save_pos;
            p.shr_half = save_shr;
            ast_pop_tmp_params(pbase);
            ast_drop_since(mark);
            ps_drop_roles(p, rmark);
        }
    }

    let b = ast_new_node(AstNode { kind: NK_BLOCK, line: line, col: col, a: 0, b: 0, c: NO_ID });
    ps_parse_block_body(p, src, b);
    let _ = ps_finish(p, b);
    let fv_idx = g_ast_funvals.len as u32;
    g_ast_funvals.push(AstFunValData { params_off: poff, params_len: plen, body: b });
    let fv_flags: u16 = if explicit { NF_FLAG0 } else { 0 };
    return ps_finish(p, ast_new_node(AstNode {
        kind:  NK_FUNVAL,
        flags: fv_flags,
        line:  line,
        col:   col,
        b:     fv_idx,
    }));
}

// ============================================================================
// Blocks & Statements
// ============================================================================

recursive fn ps_parse_block_expr(p: ParseState&, src: const u8[:], ctx: const u8[:]) -> u32 {
    let line, col = ps_cur_line_col(p);
    ps_expect(p, src, TK_LCURLY, ctx);
    if p.failed { return NO_ID; }
    let b = ast_new_node(AstNode { kind: NK_BLOCK, line: line, col: col, a: 0, b: 0, c: NO_ID });
    ps_parse_block_body(p, src, b);
    return ps_finish(p, b);
}

recursive fn ps_parse_block_body(p: ParseState&, src: const u8[:], blk_id: u32) {
    let s_nsl = p.no_struct_lit;
    let s_sl = p.stmt_level;
    let s_se = p.stmt_ended;
    p.no_struct_lit = false;
    p.stmt_level = false;
    p.stmt_ended = false;

    let base = g_tmp_nodes.len;
    var tail: u32 = NO_ID;

    while true {
        p.stmt_level = false;
        p.stmt_ended = false;
        if ps_is_next(p, src, TK_RCURLY) { break; }
        if ps_kind(p) == TK_EOF && p.eoferror { break; }

        let mark = ast_mark();
        let start_off = ps_cur_off(p);
        let stmt_depth = ps_depth_before(p);
        let stmt_base = g_tmp_nodes.len;
        p.pendingdot = NO_ID;

        let cont, got_tail = ps_parse_statement(p, src, base);
        if p.failed {
            if p.tentative > 0 {
                ast_pop_tmp_nodes(base);
                p.no_struct_lit = s_nsl;
                p.stmt_level = s_sl;
                p.stmt_ended = s_se;
                return;
            }
            ast_pop_tmp_nodes(stmt_base);
            if p.pendingdot != NO_ID {
                g_tmp_nodes.push(p.pendingdot);
                p.failed = false;
            } else {
                ps_report_current_err(p);
                p.failed = false;
                if g_ast_structs.len != mark.structs {
                    ast_drop_since(mark);
                } else if g_ast_fns.len > mark.fns {
                    g_ast_fns.pop_n(g_ast_fns.len - mark.fns);
                }
            }
            p.pendingdot = NO_ID;
            if p.curfn != NO_ID {
                g_ast_fns[p.curfn as i64].flags = g_ast_fns[p.curfn as i64].flags | FNF_BROKEN;
            }
            if g_ast_nodes[blk_id as i64].ebind == 0 {
                g_ast_nodes[blk_id as i64].ebind = ((g_tmp_nodes.len - base) as i32) + 1;
            }
            if ps_resync(p, src, false, start_off, stmt_depth) { break; }
            continue;
        }
        if got_tail != NO_ID { tail = got_tail; }
        if !cont { break; }
    }

    let soff, slen = ast_commit_nodes(base);
    g_ast_nodes[blk_id as i64].a = soff;
    g_ast_nodes[blk_id as i64].b = slen;
    g_ast_nodes[blk_id as i64].c = tail;

    p.no_struct_lit = s_nsl;
    p.stmt_level = s_sl;
    p.stmt_ended = s_se;
}

// Out-of-line helpers keep `ps_parse_statement`'s Debug (-O0) stack frame small for deep blocks.
recursive fn ps_parse_reveal_stmt(p: ParseState&, src: const u8[:]) -> bool {
    let rl, rc = ps_cur_line_col(p);
    ps_next(p, src); // 'reveal'
    ps_next(p, src); // '('
    while true {
        let fn_e = ps_parse_expr(p, src);
        if p.failed { return false; }
        g_tmp_nodes.push(ps_finish(p, ast_new_node(AstNode {
            kind: NK_REVEAL,
            line: rl,
            col:  rc,
            a:    fn_e,
        })));
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    ps_expect(p, src, TK_RPAREN, "reveal(...)");
    if p.failed { return false; }
    ps_expect(p, src, TK_SEMI, "reveal statement");
    return !p.failed;
}

recursive fn ps_parse_broadcast_use_stmt(p: ParseState&, src: const u8[:]) -> bool {
    let bl, bc = ps_cur_line_col(p);
    ps_next(p, src); // 'broadcast'
    ps_next(p, src); // 'use'
    while true {
        let lm_e = ps_parse_expr(p, src);
        if p.failed { return false; }
        g_tmp_nodes.push(ps_finish(p, ast_new_node(AstNode {
            kind: NK_BROADCAST_USE,
            line: bl,
            col:  bc,
            a:    lm_e,
        })));
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    ps_expect(p, src, TK_SEMI, "broadcast use statement");
    return !p.failed;
}

recursive fn ps_try_finish_prove_by(p: ParseState&, src: const u8[:], e: u32) -> bool {
    let cn = g_ast_nodes[e as i64];
    let cal = g_ast_nodes[cn.a as i64];
    let cd = g_ast_calls[cn.b as i64];
    if cal.kind != NK_IDENT || !(cal.ns.len == 0 || ast_span_eq(cal.ns, p.curns)) ||
       !ast_span_eq_str(cal.text, "prove") || cd.args_len != 1 {
        return false;
    }
    ps_next(p, src); // 'by'
    if ps_kind(p) == TK_LPAREN {
        ps_next(p, src); // '('
        var pflags: u16 = 0;
        if ps_at_ident(p, src, "compute") {
            pflags = NF_FLAG0;
            ps_next(p, src);
        } else if ps_at_ident(p, src, "bit_vector") {
            pflags = NF_FLAG1;
            ps_next(p, src);
        } else {
            ps_fail(p, src, "expected 'compute' or 'bit_vector' inside prove(...) by(...)");
            return true;
        }
        ps_expect(p, src, TK_RPAREN, "prove(...) by(...) tactic");
        if p.failed { return true; }
        let _ = ps_is_next(p, src, TK_SEMI);
        g_tmp_nodes.push(ps_finish(p, ast_new_node(AstNode {
            kind:  NK_PROVE_BY,
            flags: pflags,
            line:  cn.line,
            col:   cn.col,
            a:     g_ast_node_ids[cd.args_off as i64],
            b:     NO_ID,
        })));
        return true;
    }
    let by_blk = ps_parse_block_expr(p, src, "prove ... by block");
    if p.failed { return true; }
    let _ = ps_is_next(p, src, TK_SEMI);
    g_tmp_nodes.push(ps_finish(p, ast_new_node(AstNode {
        kind: NK_PROVE_BY,
        line: cn.line,
        col:  cn.col,
        a:    g_ast_node_ids[cd.args_off as i64],
        b:    by_blk,
    })));
    return true;
}

// Parses one statement, pushing stmt NodeId(s) onto g_tmp_nodes.
// Returns (continue_block, tail_node_id).
recursive fn ps_parse_statement(p: ParseState&, src: const u8[:], blk_base: i64) -> bool, u32 {
    let _ = blk_base;
    if ps_at_async(p, src) || ps_at_pure(p, src) || ps_at_inline(p, src) || ps_at_spec(p, src) ||
       ps_at_proof(p, src) || ps_at_opaque(p, src) || ps_at_broadcast_fn(p, src) ||
       ps_at_checkfree(p, src) || ps_at_abortfree(p, src) || ps_at_total(p, src) || ps_at_nowrap(p, src) || ps_at_may_abort(p, src) || ps_at_deprecated(p, src) {
        let fd = ps_parse_fn_decl(p, src, true, false, 0, 0, AstSpan {}, AstSpan {}, AstSpan {});
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(fd);
        return true, NO_ID;
    }
    if ps_at_using(p, src) {
        return ps_parse_using(p, src);
    }
    if ps_at_errdefer(p, src) {
        let d = ps_parse_defer(p, src, true);
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(d);
        return true, NO_ID;
    }
    if ps_at_ghost(p, src) {
        ps_next(p, src);
        if ps_kind(p) == TK_LCURLY {
            let gb = ps_parse_block_expr(p, src, "ghost block");
            if p.failed { return false, NO_ID; }
            g_ast_nodes[gb as i64].flags = g_ast_nodes[gb as i64].flags | NF_FLAG6;
            let _ = ps_is_next(p, src, TK_SEMI);
            g_tmp_nodes.push(gb);
            return true, NO_ID;
        }
        let gvd = ps_parse_vardecl(p, src, false, false);
        if p.failed { return false, NO_ID; }
        g_ast_nodes[gvd as i64].flags = g_ast_nodes[gvd as i64].flags | NF_FLAG6;
        ps_expect(p, src, TK_SEMI, "ghost variable declaration");
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(gvd);
        return true, NO_ID;
    }
    if ps_at_reveal_stmt(p, src) {
        return ps_parse_reveal_stmt(p, src), NO_ID;
    }
    if ps_at_broadcast_use(p, src) {
        return ps_parse_broadcast_use_stmt(p, src), NO_ID;
    }
    let k = ps_kind(p);
    if k == TK_LET || k == TK_VAR || k == TK_CONST || k == TK_REUSABLE {
        if k == TK_CONST && ps_peek_kind(p, 1) == TK_FOR {
            let cf = ps_parse_const_for(p, src, false, false);
            if p.failed { return false, NO_ID; }
            g_tmp_nodes.push(cf);
            return true, NO_ID;
        }
        if k == TK_CONST && ps_peek_kind(p, 1) == TK_IF {
            let ci = ps_parse_const_if(p, src, false, false);
            if p.failed { return false, NO_ID; }
            g_tmp_nodes.push(ci);
            return true, NO_ID;
        }
        let vd = ps_parse_vardecl(p, src, false, false);
        if p.failed { return false, NO_ID; }
        ps_expect(p, src, TK_SEMI, "variable declaration");
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(vd);
        return true, NO_ID;
    }
    if k == TK_FN {
        let nx = ps_peek_kind(p, 1);
        if nx != TK_LPAREN && nx != TK_LBRACKET {
            let fd = ps_parse_fn_decl(p, src, true, false, 0, 0, AstSpan {}, AstSpan {}, AstSpan {});
            if p.failed { return false, NO_ID; }
            g_tmp_nodes.push(fd);
            return true, NO_ID;
        }
    } else if k == TK_RECURSIVE || k == TK_THREADFN || k == TK_EXTERN || k == TK_EXPORT || k == TK_SIMD {
        let fd = ps_parse_fn_decl(p, src, true, false, 0, 0, AstSpan {}, AstSpan {}, AstSpan {});
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(fd);
        return true, NO_ID;
    } else if k == TK_GUARD {
        return ps_parse_guard(p, src);
    } else if k == TK_DEFER {
        let d = ps_parse_defer(p, src, false);
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(d);
        return true, NO_ID;
    } else if ps_at_ident(p, src, "fail") {
        let nk = ps_peek_kind(p, 1);
        if nk != TK_LPAREN && nk != TK_ASSIGN && nk != TK_DOT && nk != TK_COMMA &&
           nk != TK_SEMI && nk != TK_RPAREN && nk != TK_RCURLY && nk != TK_LBRACKET &&
           nk != TK_EQ && nk != TK_NEQ && nk != TK_PLUSEQ && nk != TK_COLON {
            let fl, fc = ps_cur_line_col(p);
            ps_next(p, src); // 'fail'
            let e_val = ps_parse_expr(p, src);
            if p.failed { return false, NO_ID; }
            let fn_node = ps_finish(p, ast_new_node(AstNode {
                kind: NK_FAIL,
                line: fl,
                col:  fc,
                a:    e_val,
            }));
            if ps_is_next(p, src, TK_SEMI) {
                g_tmp_nodes.push(fn_node);
                return true, NO_ID;
            }
            return true, fn_node;
        }
    }
    return ps_parse_expr_stmt(p, src, true);
}

recursive fn ps_parse_expr_stmt(p: ParseState&, src: const u8[:], tailok: bool) -> bool, u32 {
    p.stmt_level = true;
    let e = ps_parse_expr(p, src);
    p.stmt_level = false;
    if p.failed { return false, NO_ID; }
    let line, col = ps_cur_line_col(p);
    if !p.stmt_ended {
        if g_ast_nodes[e as i64].kind == NK_CALL && ps_at_ident(p, src, "by") &&
           (ps_peek_kind(p, 1) == TK_LCURLY || ps_peek_kind(p, 1) == TK_LPAREN) {
            if ps_try_finish_prove_by(p, src, e) {
                return !p.failed, NO_ID;
            }
        }
        let k = ps_kind(p);
        if tok_is_assign_op(k) {
            ps_next(p, src);
            let rhs = ps_parse_expr(p, src);
            if p.failed { return false, NO_ID; }
            ps_expect(p, src, TK_SEMI, "assignment statement");
            if p.failed { return false, NO_ID; }
            g_tmp_nodes.push(ps_finish(p, ast_new_node(AstNode {
                kind: NK_ASSIGN,
                op:   k,
                line: line,
                col:  col,
                a:    e,
                b:    rhs,
            })));
            return true, NO_ID;
        }
        if k == TK_INC || k == TK_DEC {
            ps_next(p, src);
            ps_expect(p, src, TK_SEMI, "increment statement");
            if p.failed { return false, NO_ID; }
            g_tmp_nodes.push(ps_finish(p, ast_new_node(AstNode {
                kind: NK_INCDEC,
                op:   k,
                line: line,
                col:  col,
                a:    e,
            })));
            return true, NO_ID;
        }
        if k == TK_COMMA {
            let ma = ps_parse_multi_assign(p, src, e, line, col);
            if p.failed { return false, NO_ID; }
            g_tmp_nodes.push(ma);
            return true, NO_ID;
        }
    }
    if ps_is_next(p, src, TK_SEMI) {
        g_tmp_nodes.push(e);
        return true, NO_ID;
    }
    if tailok && ps_is_next(p, src, TK_RCURLY) {
        return false, e;
    }
    if p.stmt_ended {
        g_tmp_nodes.push(e);
        return true, NO_ID;
    }
    g_err_buf.clear();
    g_err_buf.append("';' expected after expression, found '");
    g_err_buf.append(ps_tok_str(p, src));
    g_err_buf.push('\'');
    ps_fail(p, src, g_err_buf[..]);
    return false, NO_ID;
}

recursive fn ps_parse_defer(p: ParseState&, src: const u8[:], erronly: bool) -> u32 {
    let line, col = ps_cur_line_col(p);
    let kw = if erronly { "errdefer" } else { "defer" };
    ps_next(p, src);
    var body: u32 = NO_ID;
    if ps_kind(p) == TK_LCURLY {
        body = ps_parse_block_expr(p, src, if erronly { "errdefer body" } else { "defer body" });
        if p.failed { return NO_ID; }
        let _ = ps_is_next(p, src, TK_SEMI);
    } else {
        let k = ps_kind(p);
        if k == TK_LET || k == TK_VAR || k == TK_CONST || k == TK_REUSABLE || k == TK_GUARD ||
           k == TK_DEFER || k == TK_FN || k == TK_RECURSIVE || k == TK_THREADFN ||
           k == TK_EXTERN || k == TK_EXPORT || k == TK_SIMD ||
           ps_at_deprecated(p, src) || ps_at_using(p, src) || ps_at_errdefer(p, src) {
            g_err_buf.clear();
            g_err_buf.append(kw);
            g_err_buf.append(" takes a statement or a block, not `");
            g_err_buf.append(ps_tok_str(p, src));
            g_err_buf.push('`');
            ps_fail(p, src, g_err_buf[..]);
            return NO_ID;
        }
        let sbase = g_tmp_nodes.len;
        p.stmt_ended = false;
        let _, _ = ps_parse_expr_stmt(p, src, false);
        if p.failed { ast_pop_tmp_nodes(sbase); return NO_ID; }
        let soff, slen = ast_commit_nodes(sbase);
        body = ps_finish(p, ast_new_node(AstNode {
            kind: NK_BLOCK,
            line: line,
            col:  col,
            a:    soff,
            b:    slen,
            c:    NO_ID,
        }));
    }
    let dflags: u16 = if erronly { NF_FLAG0 } else { 0 };
    return ps_finish(p, ast_new_node(AstNode {
        kind:  NK_DEFER,
        flags: dflags,
        line:  line,
        col:   col,
        a:     body,
    }));
}

fn ps_make_dispose_defer(p: const ParseState&, line: u32, col: u32, name: AstSpan) -> u32 {
    let rec = ps_finish(p, ast_new_node(AstNode { kind: NK_IDENT, line: line, col: col, text: name }));
    let dot = ps_finish(p, ast_new_node(AstNode {
        kind: NK_DOT,
        line: line,
        col:  col,
        a:    rec,
        text: ast_text_add("dispose"),
        ns:   p.curns,
    }));
    let cidx = g_ast_calls.len as u32;
    g_ast_calls.push(AstCallData {});
    let call = ps_finish(p, ast_new_node(AstNode { kind: NK_CALL, line: line, col: col, a: dot, b: cidx }));
    let soff = g_ast_node_ids.len as u32;
    g_ast_node_ids.push(call);
    let db = ps_finish(p, ast_new_node(AstNode { kind: NK_BLOCK, line: line, col: col, a: soff, b: 1, c: NO_ID }));
    return ps_finish(p, ast_new_node(AstNode { kind: NK_DEFER, line: line, col: col, a: db }));
}

recursive fn ps_parse_using(p: ParseState&, src: const u8[:]) -> bool, u32 {
    let line, col = ps_cur_line_col(p);
    ps_role(p, TR_USING);
    ps_next(p, src); // 'using'

    if ps_kind(p) == TK_LET || ps_kind(p) == TK_VAR {
        let vd = ps_parse_vardecl(p, src, false, false);
        if p.failed { return false, NO_ID; }
        let vdd = g_ast_vardecls[g_ast_nodes[vd as i64].b as i64];
        if vdd.names_len != 1 || vdd.inits_len != 1 || (g_ast_nodes[vd as i64].flags & NF_FLAG0) != 0 {
            ps_fail(p, src, "using declaration requires a single initialized let or var");
            return false, NO_ID;
        }
        ps_expect(p, src, TK_SEMI, "using declaration");
        if p.failed { return false, NO_ID; }
        g_tmp_nodes.push(vd);
        g_tmp_nodes.push(ps_make_dispose_defer(p, line, col, g_ast_spans[vdd.names_off as i64]));
        return true, NO_ID;
    }

    ps_expect(p, src, TK_LPAREN, "using statement");
    if p.failed { return false, NO_ID; }
    var vd: u32 = NO_ID;
    if ps_kind(p) == TK_LET || ps_kind(p) == TK_VAR {
        vd = ps_parse_vardecl(p, src, false, false);
        if p.failed { return false, NO_ID; }
        let vdd = g_ast_vardecls[g_ast_nodes[vd as i64].b as i64];
        if vdd.names_len != 1 || vdd.inits_len != 1 || (g_ast_nodes[vd as i64].flags & NF_FLAG0) != 0 {
            ps_fail(p, src, "using declaration requires a single initialized let or var");
            return false, NO_ID;
        }
    } else {
        let expr = ps_parse_expr(p, src);
        if p.failed { return false, NO_ID; }
        p.using_anon_seq += 1;
        g_err_buf.clear();
        g_err_buf.append("using#");
        sh_append_i64(g_err_buf, p.using_anon_seq);
        let aname = ast_text_add(g_err_buf[..]);
        let noff = g_ast_spans.len as u32;
        g_ast_spans.push(aname);
        let ioff = g_ast_node_ids.len as u32;
        g_ast_node_ids.push(expr);
        let vd_idx = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(AstVarDeclData {
            names_off: noff,
            names_len: 1,
            inits_off: ioff,
            inits_len: 1,
        });
        vd = ps_finish(p, ast_new_node(AstNode {
            kind:  NK_VARDECL,
            flags: NF_FLAG5,
            line:  line,
            col:   col,
            b:     vd_idx,
            ns:    p.curns,
        }));
    }
    ps_expect(p, src, TK_RPAREN, "using statement");
    if p.failed { return false, NO_ID; }
    let body = ps_parse_block_expr(p, src, "using body");
    if p.failed { return false, NO_ID; }

    let vdd = g_ast_vardecls[g_ast_nodes[vd as i64].b as i64];
    let disp = ps_make_dispose_defer(p, line, col, g_ast_spans[vdd.names_off as i64]);
    let soff = g_ast_node_ids.len as u32;
    g_ast_node_ids.push(vd);
    g_ast_node_ids.push(disp);
    var slen:  u32 = 2;
    var stail: u32 = NO_ID;
    if g_ast_nodes[body as i64].c != NO_ID {
        stail = body;
    } else {
        g_ast_node_ids.push(body);
        slen = 3;
    }
    let scope = ps_finish(p, ast_new_node(AstNode {
        kind: NK_BLOCK,
        line: line,
        col:  col,
        a:    soff,
        b:    slen,
        c:    stail,
    }));
    let semi = ps_is_next(p, src, TK_SEMI);
    if stail != NO_ID && !semi && ps_is_next(p, src, TK_RCURLY) {
        return false, scope;
    }
    g_tmp_nodes.push(scope);
    return true, NO_ID;
}

recursive fn ps_parse_multi_assign(p: ParseState&, src: const u8[:], first: u32, line: u32, col: u32) -> u32 {
    let tbase = g_tmp_nodes.len;
    g_tmp_nodes.push(first);
    while ps_is_next(p, src, TK_COMMA) && !p.failed {
        let tgt = ps_parse_expr(p, src);
        if p.failed { break; }
        g_tmp_nodes.push(tgt);
    }
    if p.failed { ast_pop_tmp_nodes(tbase); return NO_ID; }
    let k = ps_kind(p);
    if tok_is_assign_op(k) && k != TK_ASSIGN {
        g_err_buf.clear();
        g_err_buf.append("several targets take a call's results with `=` alone, not `");
        g_err_buf.append(ps_tok_str(p, src));
        g_err_buf.append("` (§7.1)");
        ps_fail(p, src, g_err_buf[..]);
        ast_pop_tmp_nodes(tbase);
        return NO_ID;
    }
    if k != TK_ASSIGN {
        ps_fail(p, src, "several values exist only in `return a, b;` and in a call's results, so a block or branch cannot end in `a, b`: return from each branch instead (§7.1)");
        ast_pop_tmp_nodes(tbase);
        return NO_ID;
    }
    ps_next(p, src); // '='
    let rhs = ps_parse_expr(p, src);
    if !p.failed { ps_expect(p, src, TK_SEMI, "assignment statement"); }
    if p.failed { ast_pop_tmp_nodes(tbase); return NO_ID; }

    let cnt = g_tmp_nodes.len - tbase;
    let noff = g_ast_spans.len as u32;
    var i: i64 = 0;
    while i < cnt {
        g_err_buf.clear();
        g_err_buf.append("result#");
        sh_append_i64(g_err_buf, i + 1);
        g_ast_spans.push(ast_text_add(g_err_buf[..]));
        i += 1;
    }
    let ioff = g_ast_node_ids.len as u32;
    g_ast_node_ids.push(rhs);
    let vd_idx = g_ast_vardecls.len as u32;
    g_ast_vardecls.push(AstVarDeclData {
        names_off: noff,
        names_len: cnt as u32,
        inits_off: ioff,
        inits_len: 1,
    });
    let vd = ps_finish(p, ast_new_node(AstNode {
        kind:  NK_VARDECL,
        flags: NF_FLAG4,
        line:  line,
        col:   col,
        b:     vd_idx,
    }));

    let soff = g_ast_node_ids.len as u32;
    g_ast_node_ids.push(vd);
    i = 0;
    while i < cnt {
        let tgt = g_tmp_nodes[tbase + i];
        let rname = g_ast_spans[noff + i];
        let rid = ps_finish(p, ast_new_node(AstNode { kind: NK_IDENT, line: line, col: col, text: rname }));
        let asgn = ps_finish(p, ast_new_node(AstNode {
            kind: NK_ASSIGN,
            op:   TK_ASSIGN,
            line: line,
            col:  col,
            a:    tgt,
            b:    rid,
        }));
        g_ast_node_ids.push(asgn);
        i += 1;
    }
    ast_pop_tmp_nodes(tbase);
    return ps_finish(p, ast_new_node(AstNode {
        kind: NK_BLOCK,
        line: line,
        col:  col,
        a:    soff,
        b:    (cnt + 1) as u32,
        c:    NO_ID,
    }));
}

recursive fn ps_parse_guard(p: ParseState&, src: const u8[:]) -> bool, u32 {
    let line, col = ps_cur_line_col(p);
    ps_next(p, src); // 'guard'
    let cond = ps_parse_scrutinee(p, src);
    if p.failed { return false, NO_ID; }
    var elseb: u32 = NO_ID;
    if ps_is_next(p, src, TK_ELSE) {
        elseb = ps_parse_block_expr(p, src, "guard else");
        if p.failed { return false, NO_ID; }
        let _ = ps_is_next(p, src, TK_SEMI);
    } else {
        ps_expect(p, src, TK_SEMI, "guard");
        if p.failed { return false, NO_ID; }
    }
    let rest = ast_new_node(AstNode { kind: NK_BLOCK, line: line, col: col, a: 0, b: 0, c: NO_ID });
    ps_parse_block_body(p, src, rest);
    let _ = ps_finish(p, rest);
    let ife = ps_finish(p, ast_new_node(AstNode {
        kind: NK_IFEXPR,
        line: line,
        col:  col,
        a:    cond,
        b:    rest,
        c:    elseb,
    }));
    if g_ast_nodes[rest as i64].c != NO_ID {
        return false, ife;
    }
    g_tmp_nodes.push(ife);
    return false, NO_ID;
}

fn ps_register_global(p: ParseState&, src: const u8[:], vd_nid: u32) {
    if p.failed { return; }
    let n = g_ast_nodes[vd_nid as i64];
    let vdd = g_ast_vardecls[n.b as i64];
    let isvar = (n.flags & NF_FLAG1) != 0;
    if vdd.inits_len == 0 && !isvar {
        ps_fail(p, src, "let and const global declarations require an initializer");
        return;
    }
    if vdd.names_len != 1 {
        ps_fail(p, src, "global declarations declare a single name");
        return;
    }
    let gname = g_ast_spans[vdd.names_off as i64];
    if ast_has_global_name(n.ns, gname) {
        g_err_buf.clear();
        g_err_buf.append("global name already declared: ");
        if n.ns.len > 0 {
            g_err_buf.append(ast_str(n.ns));
            g_err_buf.append("::");
        }
        g_err_buf.append(ast_str(gname));
        ps_fail(p, src, g_err_buf[..]);
        return;
    }
    g_ast_globnames.push(AstNameEntry { ns: n.ns, name: gname });
}

recursive fn ps_parse_vardecl(p: ParseState&, src: const u8[:], isglobal: bool, reg_global: bool) -> u32 {
    let line, col = ps_cur_line_col(p);
    let doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
    var ru_mode: u8 = RU_NONE;
    if ps_is_next(p, src, TK_REUSABLE) {
        ru_mode = RU_SLOTS;
        if ps_is_next(p, src, TK_LBRACKET) {
            ps_expect(p, src, TK_RBRACKET, "reusable[]");
            if p.failed { return NO_ID; }
            ru_mode = RU_SLICES;
        }
    }
    var isvar = false;
    var isconst = false;
    if ps_is_next(p, src, TK_VAR) { isvar = true; }
    else if ps_is_next(p, src, TK_LET) { isvar = false; }
    else if ps_is_next(p, src, TK_CONST) { isconst = true; }
    else {
        ps_fail(p, src, "let, var or const expected");
        return NO_ID;
    }

    if ps_kind(p) == TK_LCURLY {
        if isglobal { ps_fail(p, src, "struct destructuring is not allowed at global scope"); return NO_ID; }
        if ru_mode != RU_NONE { ps_fail(p, src, "reusable cannot be combined with struct destructuring"); return NO_ID; }
        ps_role(p, TR_LIST);
        ps_next(p, src);
        let s_nsl = p.no_struct_lit;
        let s_sl = p.stmt_level;
        let s_se = p.stmt_ended;
        p.no_struct_lit = false;
        p.stmt_level = false;
        p.stmt_ended = false;
        let dbase = g_tmp_spans.len;
        let nbase = g_tmp_spans2.len;
        while ps_kind(p) != TK_RCURLY && !p.failed {
            let fname = ps_expect_ident(p, src, "struct destructuring");
            if p.failed { break; }
            let lname = if ps_is_next(p, src, TK_COLON) {
                ps_expect_ident(p, src, "struct destructuring binding")
            } else {
                fname
            };
            if p.failed { break; }
            g_tmp_spans.push(fname);
            g_tmp_spans2.push(lname);
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        p.no_struct_lit = s_nsl;
        p.stmt_level = s_sl;
        p.stmt_ended = s_se;
        if !p.failed { ps_expect(p, src, TK_RCURLY, "struct destructuring"); }
        if !p.failed && g_tmp_spans2.len == nbase {
            ps_fail(p, src, "struct destructuring must bind at least one field");
        }
        if !p.failed && ps_kind(p) == TK_COLON {
            ps_fail(p, src, "type annotations are not supported on struct destructuring");
        }
        var byref = false;
        if !p.failed {
            if ps_is_next(p, src, TK_DOTASSIGN) { byref = true; }
            else { ps_expect(p, src, TK_ASSIGN, "struct destructuring"); }
        }
        var init_e: u32 = NO_ID;
        if !p.failed { init_e = ps_parse_expr(p, src); }
        if p.failed {
            ast_pop_tmp_spans(dbase);
            ast_pop_tmp_spans2(nbase);
            return NO_ID;
        }
        let doff, dlen = ast_commit_spans(dbase);
        let noff, nlen = ast_commit_spans2(nbase);
        let ioff = g_ast_node_ids.len as u32;
        g_ast_node_ids.push(init_e);
        let vd_idx = g_ast_vardecls.len as u32;
        g_ast_vardecls.push(AstVarDeclData {
            names_off:    noff,
            names_len:    nlen,
            destruct_off: doff,
            destruct_len: dlen,
            inits_off:    ioff,
            inits_len:    1,
            doc:          doc,
        });
        let vflags: u16 = (if byref { NF_FLAG0 } else { 0 }) |
                          (if isvar { NF_FLAG1 } else { 0 }) |
                          (if isconst { NF_FLAG2 } else { 0 });
        return ps_finish(p, ast_new_node(AstNode {
            kind:  NK_VARDECL,
            op:    ru_mode,
            flags: vflags,
            line:  line,
            col:   col,
            b:     vd_idx,
            ns:    p.curns,
        }));
    }

    let nbase = g_tmp_spans.len;
    while !p.failed {
        let nm = if isglobal {
            ps_parse_decl_name(p, src, "global declaration")
        } else {
            ps_expect_ident(p, src, "variable declaration")
        };
        if p.failed { break; }
        g_tmp_spans.push(nm);
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    if p.failed { ast_pop_tmp_spans(nbase); return NO_ID; }
    let vd_ns = p.curns;
    let noff, nlen = ast_commit_spans(nbase);

    var ty: u32 = NO_ID;
    if ps_is_next(p, src, TK_COLON) {
        ty = ps_parse_type(p, src);
        if p.failed { return NO_ID; }
    }
    let byref = ps_is_next(p, src, TK_DOTASSIGN);
    var ioff: u32 = 0;
    var ilen: u32 = 0;
    if byref || ps_is_next(p, src, TK_ASSIGN) {
        let ibase = g_tmp_nodes.len;
        while !p.failed {
            let ie = ps_parse_expr(p, src);
            if p.failed { break; }
            g_tmp_nodes.push(ie);
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
        if p.failed { ast_pop_tmp_nodes(ibase); return NO_ID; }
        let io, il = ast_commit_nodes(ibase);
        ioff = io; ilen = il;
    }
    let vd_idx = g_ast_vardecls.len as u32;
    g_ast_vardecls.push(AstVarDeclData {
        names_off: noff,
        names_len: nlen,
        inits_off: ioff,
        inits_len: ilen,
        type_id:   ty,
        doc:       doc,
    });
    let vflags: u16 = (if byref { NF_FLAG0 } else { 0 }) |
                      (if isvar { NF_FLAG1 } else { 0 }) |
                      (if isconst { NF_FLAG2 } else { 0 }) |
                      (if isglobal { NF_FLAG3 } else { 0 });
    let nid = ps_finish(p, ast_new_node(AstNode {
        kind:  NK_VARDECL,
        op:    ru_mode,
        flags: vflags,
        line:  line,
        col:   col,
        b:     vd_idx,
        ns:    vd_ns,
    }));
    if isglobal && reg_global {
        ps_register_global(p, src, nid);
        if p.failed { return NO_ID; }
    }
    return nid;
}

// ============================================================================
// Top-level declarations
// ============================================================================

recursive fn ps_parse_deco_apps(p: ParseState&, src: const u8[:]) -> u32, u32 {
    let dbase = g_tmp_decos.len;
    while ps_kind(p) == TK_AT && !p.failed {
        let line, col = ps_cur_line_col(p);
        ps_next(p, src); // '@'
        let nline, ncol = ps_cur_line_col(p);
        let qn = ps_parse_qname(p, src, "decorator name");
        if p.failed { break; }
        let dty = ps_new_unresolved_type(p, qn, nline, ncol);
        var aoff: u32 = 0;
        var alen: u32 = 0;
        if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
        if ps_is_next(p, src, TK_LPAREN) {
            let abase = g_tmp_nodes.len;
            while ps_kind(p) != TK_RPAREN && !p.failed {
                let arg = ps_parse_expr(p, src);
                if p.failed { break; }
                g_tmp_nodes.push(arg);
                if !ps_is_next(p, src, TK_COMMA) { break; }
            }
            if !p.failed { ps_expect(p, src, TK_RPAREN, "decorator arguments"); }
            if p.failed { ast_pop_tmp_nodes(abase); break; }
            let ao, al = ast_commit_nodes(abase);
            aoff = ao; alen = al;
        }
        g_tmp_decos.push(AstDecoApp {
            type_id:  dty,
            line:     line,
            col:      col,
            args_off: aoff,
            args_len: alen,
        });
    }
    if p.failed { ast_pop_tmp_decos(dbase); return 0, 0; }
    return ast_commit_decos(dbase);
}

recursive fn ps_parse_field_list_into(p: ParseState&, src: const u8[:], ctx: const u8[:], clear_dot: bool, fbase: i64, kept: AstMark&, allow_invs: bool) {
    while ps_kind(p) != TK_RCURLY && !p.failed {
        if allow_invs && ps_at_ident(p, src, "invariant") && ps_peek_kind(p, 1) != TK_COLON {
            let il, ic = ps_cur_line_col(p);
            ps_next(p, src);
            var iname = AstSpan {};
            if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLON {
                iname = ast_text_add(ps_raw(p, src));
                ps_next(p, src);
                ps_next(p, src);
            }
            let saved_nsl = p.no_struct_lit;
            p.no_struct_lit = true;
            let iexpr = ps_parse_expr(p, src);
            p.no_struct_lit = saved_nsl;
            if p.failed { break; }
            g_tmp_contracts.push(AstContract {
                is_ensures: false,
                name:       iname,
                expr:       iexpr,
                fileidx:    p.fileidx,
                line:       il,
                col:        ic,
            });
            kept = ast_mark();
            if clear_dot { p.pendingdot = NO_ID; }
            if !ps_is_next(p, src, TK_COMMA) && !ps_is_next(p, src, TK_SEMI) { break; }
            continue;
        }
        var f = AstField {};
        let l0, c0 = ps_cur_line_col(p);
        f.line = l0; f.col = c0;
        f.doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
        if ps_kind(p) == TK_AT {
            let doff, dlen = ps_parse_deco_apps(p, src);
            if p.failed { break; }
            f.decos_off = doff;
            f.decos_len = dlen;
            if f.doc.len == 0 {
                f.doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
            }
        }
        if ps_kind(p) == TK_PAD {
            if f.decos_len > 0 {
                ps_fail(p, src, "padding cannot carry a decorator");
                break;
            }
            ps_next(p, src);
            f.is_pad = true;
            if ps_kind(p) == TK_INTLIT {
                f.pad_size = g_lex_i64s[ps_tok(p).aux as i64];
                ps_next(p, src);
            }
        } else {
            let ro_q = ps_at_ident(p, src, "readonly") && ps_peek_kind(p, 1) != TK_COLON;
            if ro_q { ps_next(p, src); f.is_readonly = true; }
            let constq = ps_is_next(p, src, TK_CONST);
            f.is_const = constq || ps_is_next(p, src, TK_LET);
            let fl, fc = ps_cur_line_col(p);
            f.line = fl; f.col = fc;
            f.name = ps_expect_ident(p, src, ctx);
            if p.failed { break; }
            var j = fbase;
            while j < g_tmp_fields.len {
                if !g_tmp_fields[j].is_pad && ast_span_eq(g_tmp_fields[j].name, f.name) {
                    g_err_buf.clear();
                    g_err_buf.append("duplicate field name: ");
                    g_err_buf.append(ast_str(f.name));
                    ps_fail(p, src, g_err_buf[..]);
                    break;
                }
                j += 1;
            }
            if p.failed { break; }
            ps_expect(p, src, TK_COLON, ctx);
            if p.failed { break; }
            f.type_id = ps_parse_type(p, src);
            if p.failed { break; }
            if constq { f.type_id = ps_const_of(f.type_id); }
            if ps_is_next(p, src, TK_ASSIGN) {
                f.default_val = ps_parse_expr(p, src);
                if p.failed { break; }
            }
        }
        g_tmp_fields.push(f);
        kept = ast_mark();
        if clear_dot { p.pendingdot = NO_ID; }
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
}

recursive fn ps_parse_field_list(p: ParseState&, src: const u8[:], ctx: const u8[:], clear_dot: bool) -> u32, u32 {
    let fbase = g_tmp_fields.len;
    var dummy = ast_mark();
    ps_parse_field_list_into(p, src, ctx, clear_dot, fbase, dummy, false);
    if p.failed { ast_pop_tmp_fields(fbase); return 0, 0; }
    return ast_commit_fields(fbase);
}

fn ps_at_readonly_struct(p: ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "readonly") { return false; }
    let k1 = ps_peek_kind(p, 1);
    if k1 == TK_STRUCT { return true; }
    if k1 == TK_IDENT && ps_peek_kind(p, 2) == TK_STRUCT {
        return sh_bytes_eq(ps_raw_at(p.pos + 1, src), "root");
    }
    return false;
}

recursive fn ps_parse_struct_decl(p: ParseState&, src: const u8[:], is_root_in: bool, is_readonly_in: bool = false) -> u32 {
    let first_type = g_ast_types.len;
    let line, col = ps_cur_line_col(p);
    let doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
    let depth = ps_depth_before(p);
    let start_off = ps_cur_off(p);
    var is_root = is_root_in;
    var is_readonly = is_readonly_in;
    if is_readonly { ps_next(p, src); }
    if is_root { ps_next(p, src); }
    else if ps_at_ident(p, src, "root") && ps_peek_kind(p, 1) == TK_STRUCT {
        is_root = true;
        ps_next(p, src);
    }
    ps_expect(p, src, TK_STRUCT, "struct declaration");
    if p.failed { return NO_ID; }
    let name = ps_parse_decl_name(p, src, "struct declaration");
    if p.failed { return NO_ID; }
    let st_ns = p.curns;
    let qn = ast_qname(st_ns, name);
    ps_check_fresh_type_name(p, src, st_ns, name);
    if p.failed { return NO_ID; }

    let st_id = g_ast_structs.len as u32;
    g_ast_structs.push(AstStruct {
        name:        name,
        ns:          st_ns,
        qname:       qn,
        doc:         doc,
        line:        line,
        col:         col,
        fileidx:     p.fileidx,
        is_root:     is_root,
        is_readonly: is_readonly,
    });
    g_ast_typenames.push(AstNameEntry { ns: st_ns, name: name });

    // Member-level error recovery matching ParseMembers
    var kept = ast_mark();
    var goff: u32 = 0;
    var glen: u32 = 0;
    let g_o, g_l = ps_parse_generics(p, src);
    if !p.failed {
        goff = g_o; glen = g_l;
        kept = ast_mark();
    }
    let fbase = g_tmp_fields.len;
    let cbase = g_tmp_contracts.len;
    if !p.failed {
        if ps_kind(p) == TK_LCURLY { ps_role(p, TR_LIST); }
        ps_expect(p, src, TK_LCURLY, "struct declaration");
    }
    if !p.failed {
        ps_parse_field_list_into(p, src, "struct body", true, fbase, kept, true);
    }
    if !p.failed { ps_expect(p, src, TK_RCURLY, "struct declaration"); }

    if p.failed {
        if p.tentative > 0 { ast_pop_tmp_fields(fbase); ast_pop_tmp_contracts(cbase); return NO_ID; }
        if p.pendingdot == NO_ID { ps_report_current_err(p); }
        p.pendingdot = NO_ID;
        p.failed = false;
        ast_drop_since(kept);
        let foff, flen = ast_commit_fields(fbase);
        let ioff, ilen = ast_commit_contracts(cbase);
        g_ast_structs[st_id as i64].generics_off = goff;
        g_ast_structs[st_id as i64].generics_len = glen;
        g_ast_structs[st_id as i64].fields_off = foff;
        g_ast_structs[st_id as i64].fields_len = flen;
        g_ast_structs[st_id as i64].invs_off = ioff;
        g_ast_structs[st_id as i64].invs_len = ilen;
        ps_bind_generic_names(first_type, goff, glen);
        g_ast_structs[st_id as i64].broken = true;
        if ps_tok(p).kind == TK_ERROR { ps_next_skipping(p, src); }
        if ps_depth_before(p) > depth { ps_skip_body(p, src, depth); }
        else { let _ = ps_resync(p, src, true, start_off, 0); }
    } else {
        let foff, flen = ast_commit_fields(fbase);
        let ioff, ilen = ast_commit_contracts(cbase);
        g_ast_structs[st_id as i64].generics_off = goff;
        g_ast_structs[st_id as i64].generics_len = glen;
        g_ast_structs[st_id as i64].fields_off = foff;
        g_ast_structs[st_id as i64].fields_len = flen;
        g_ast_structs[st_id as i64].invs_off = ioff;
        g_ast_structs[st_id as i64].invs_len = ilen;
        ps_bind_generic_names(first_type, goff, glen);
    }

    let el, ec = ps_prev_end(p);
    g_ast_structs[st_id as i64].end_line = el;
    g_ast_structs[st_id as i64].end_col = ec;
    let decl = ps_finish(p, ast_new_node(AstNode { kind: NK_STRUCTDECL, line: line, col: col, a: st_id }));
    g_ast_topdecls.push(decl);
    return decl;
}

recursive fn ps_parse_deco_decl(p: ParseState&, src: const u8[:]) {
    let line, col = ps_cur_line_col(p);
    let doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
    ps_next(p, src); // 'decorator'
    let name = ps_parse_decl_name(p, src, "decorator declaration");
    if p.failed { return; }
    let d_ns = p.curns;
    let qn = ast_qname(d_ns, name);
    ps_check_fresh_type_name(p, src, d_ns, name);
    if p.failed { return; }

    if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
    ps_expect(p, src, TK_LPAREN, "decorator declaration");
    if p.failed { return; }

    let fbase = g_tmp_fields.len;
    while ps_kind(p) != TK_RPAREN && !p.failed {
        let fl, fc = ps_cur_line_col(p);
        let fnm = ps_expect_ident(p, src, "decorator parameter");
        if p.failed { break; }
        var j = fbase;
        while j < g_tmp_fields.len {
            if ast_span_eq(g_tmp_fields[j].name, fnm) {
                g_err_buf.clear();
                g_err_buf.append("duplicate decorator parameter: ");
                g_err_buf.append(ast_str(fnm));
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            j += 1;
        }
        if p.failed { break; }
        ps_expect(p, src, TK_COLON, "decorator parameter");
        if p.failed { break; }
        let fty = ps_parse_type(p, src);
        if p.failed { break; }
        g_tmp_fields.push(AstField { name: fnm, line: fl, col: fc, type_id: fty, is_const: true });
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    if !p.failed { ps_expect(p, src, TK_RPAREN, "decorator declaration"); }
    if p.failed { ast_pop_tmp_fields(fbase); return; }
    let foff, flen = ast_commit_fields(fbase);

    if !ps_at_ident(p, src, "on") {
        ps_fail(p, src, "expected 'on' in decorator declaration");
        return;
    }
    ps_next(p, src);
    var target: u8 = DT_NONE;
    if ps_at_async(p, src) {
        target = DT_ASYNC_FN;
        ps_next(p, src);
    } else if ps_kind(p) == TK_FN {
        target = DT_FN;
    } else if ps_kind(p) == TK_STRUCT {
        target = DT_STRUCT;
    } else if ps_kind(p) == TK_ENUM {
        target = DT_ENUM;
    } else if ps_at_ident(p, src, "field") {
        target = DT_FIELD;
    } else {
        ps_fail(p, src, "expected fn, async fn, struct, enum or field as a decorator target");
        return;
    }

    var sig: u32 = NO_ID;
    if ps_kind(p) == TK_FN {
        sig = ps_parse_type_primary(p, src);
        if p.failed { return; }
        if g_ast_types[sig as i64].kind != TY_FN {
            ps_fail(p, src, "a decorator target uses a function declaration signature");
            return;
        }
    } else {
        ps_next(p, src);
    }

    var wrap_fn: u32 = NO_ID;
    if ps_is_next(p, src, TK_LCURLY) {
        if sig == NO_ID {
            ps_fail(p, src, "only a function decorator can declare a wrapper");
            return;
        }
        if !ps_at_ident(p, src, "wrap") {
            ps_fail(p, src, "expected 'wrap' in decorator body");
            return;
        }
        ps_next(p, src);
        let wl, wc = ps_cur_line_col(p);
        wrap_fn = g_ast_fns.len as u32;
        let pbase = g_tmp_params.len;
        var fi: u32 = 0;
        while fi < flen {
            let fld = g_ast_fields[(foff + fi) as i64];
            g_tmp_params.push(AstParam { name: fld.name, line: fld.line, col: fld.col, type_id: fld.type_id });
            fi += 1;
        }
        let poff, plen = ast_commit_params(pbase);
        g_ast_fns.push(AstFn {
            name:       name,
            ns:         d_ns,
            qname:      qn,
            line:       wl,
            col:        wc,
            fileidx:    p.fileidx,
            flags:      FNF_NESTED,
            params_off: poff,
            params_len: plen,
        });
        let saved_fn = p.curfn;
        p.curfn = wrap_fn;
        let wbody = ps_parse_block_expr(p, src, "decorator wrapper");
        p.curfn = saved_fn;
        if p.failed { return; }
        let wel, wec = ps_prev_end(p);
        g_ast_fns[wrap_fn as i64].body = wbody;
        g_ast_fns[wrap_fn as i64].end_line = wel;
        g_ast_fns[wrap_fn as i64].end_col = wec;
        ps_expect(p, src, TK_RCURLY, "decorator declaration");
        if p.failed { return; }
    } else {
        ps_expect(p, src, TK_SEMI, "decorator declaration");
        if p.failed { return; }
    }

    let el, ec = ps_prev_end(p);
    let st_id = g_ast_structs.len as u32;
    g_ast_structs.push(AstStruct {
        name:         name,
        ns:           d_ns,
        qname:        qn,
        doc:          doc,
        line:         line,
        col:          col,
        end_line:     el,
        end_col:      ec,
        fileidx:      p.fileidx,
        deco_target:  target,
        deco_sig:     sig,
        deco_wrapper: wrap_fn,
        fields_off:   foff,
        fields_len:   flen,
    });
    g_ast_typenames.push(AstNameEntry { ns: d_ns, name: name });
    g_ast_topdecls.push(ps_finish(p, ast_new_node(AstNode { kind: NK_STRUCTDECL, line: line, col: col, a: st_id })));
}

recursive fn ps_parse_enum_decl(p: ParseState&, src: const u8[:]) -> u32 {
    let first_type = g_ast_types.len;
    let line, col = ps_cur_line_col(p);
    let doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
    let depth = ps_depth_before(p);
    let start_off = ps_cur_off(p);
    ps_next(p, src); // 'enum'
    let name = ps_parse_decl_name(p, src, "enum declaration");
    if p.failed { return NO_ID; }
    let e_ns = p.curns;
    let qn = ast_qname(e_ns, name);
    ps_check_fresh_type_name(p, src, e_ns, name);
    if p.failed { return NO_ID; }

    let en_id = g_ast_enums.len as u32;
    g_ast_enums.push(AstEnum {
        name:    name,
        ns:      e_ns,
        qname:   qn,
        doc:     doc,
        line:    line,
        col:     col,
        fileidx: p.fileidx,
    });
    g_ast_typenames.push(AstNameEntry { ns: e_ns, name: name });

    var kept = ast_mark();
    var goff: u32 = 0;
    var glen: u32 = 0;
    let g_o, g_l = ps_parse_generics(p, src);
    if !p.failed {
        goff = g_o; glen = g_l;
        kept = ast_mark();
    }
    let vbase = g_tmp_variants.len;
    if !p.failed {
        if ps_kind(p) == TK_LCURLY { ps_role(p, TR_LIST); }
        ps_expect(p, src, TK_LCURLY, "enum declaration");
    }
    while !p.failed && ps_kind(p) != TK_RCURLY {
        let vl, vc = ps_cur_line_col(p);
        let vdoc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
        let vnm = ps_expect_ident(p, src, "enum variant");
        if p.failed { break; }
        var j = vbase;
        while j < g_tmp_variants.len {
            if ast_span_eq(g_tmp_variants[j].name, vnm) {
                g_err_buf.clear();
                g_err_buf.append("duplicate variant name: ");
                g_err_buf.append(ast_str(vnm));
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            j += 1;
        }
        if p.failed { break; }
        var has_pay = false;
        var foff: u32 = 0;
        var flen: u32 = 0;
        if ps_kind(p) == TK_LCURLY {
            ps_role(p, TR_LIST);
            ps_next(p, src);
            has_pay = true;
            let fo, fl = ps_parse_field_list(p, src, "variant body", false);
            if p.failed { break; }
            ps_expect(p, src, TK_RCURLY, "enum variant");
            if p.failed { break; }
            foff = fo; flen = fl;
        }
        g_tmp_variants.push(AstVariant {
            name:        vnm,
            doc:         vdoc,
            line:        vl,
            col:         vc,
            fields_off:  foff,
            fields_len:  flen,
            has_payload: has_pay,
        });
        kept = ast_mark();
        p.pendingdot = NO_ID;
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    if !p.failed { ps_expect(p, src, TK_RCURLY, "enum declaration"); }

    if p.failed {
        if p.tentative > 0 { ast_pop_tmp_variants(vbase); return NO_ID; }
        if p.pendingdot == NO_ID { ps_report_current_err(p); }
        p.pendingdot = NO_ID;
        p.failed = false;
        ast_drop_since(kept);
        let voff, vlen = ast_commit_variants(vbase);
        g_ast_enums[en_id as i64].generics_off = goff;
        g_ast_enums[en_id as i64].generics_len = glen;
        g_ast_enums[en_id as i64].vars_off = voff;
        g_ast_enums[en_id as i64].vars_len = vlen;
        ps_bind_generic_names(first_type, goff, glen);
        g_ast_enums[en_id as i64].broken = true;
        if ps_tok(p).kind == TK_ERROR { ps_next_skipping(p, src); }
        if ps_depth_before(p) > depth { ps_skip_body(p, src, depth); }
        else { let _ = ps_resync(p, src, true, start_off, 0); }
    } else {
        let voff, vlen = ast_commit_variants(vbase);
        g_ast_enums[en_id as i64].generics_off = goff;
        g_ast_enums[en_id as i64].generics_len = glen;
        g_ast_enums[en_id as i64].vars_off = voff;
        g_ast_enums[en_id as i64].vars_len = vlen;
        ps_bind_generic_names(first_type, goff, glen);
    }

    let el, ec = ps_prev_end(p);
    g_ast_enums[en_id as i64].end_line = el;
    g_ast_enums[en_id as i64].end_col = ec;
    let decl = ps_finish(p, ast_new_node(AstNode { kind: NK_ENUMDECL, line: line, col: col, a: en_id }));
    g_ast_topdecls.push(decl);
    return decl;
}

recursive fn ps_parse_extern_block(p: ParseState&, src: const u8[:], lib: AstSpan, depth: i32, start_off: u32) {
    if lib.len == 0 {
        ps_fail(p, src, "an extern block names the library it binds from: extern \"lib\" {");
        return;
    }
    ps_expect(p, src, TK_LCURLY, "extern block");
    if p.failed { return; }
    while ps_depth_before(p) > depth && ps_kind(p) != TK_RCURLY && ps_kind(p) != TK_EOF {
        let ml, mc = ps_cur_line_col(p);
        let mdoc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
        let member_off = ps_cur_off(p);
        let mark = ast_mark();
        let fd = ps_parse_fn_decl(p, src, false, true, ml, mc, mdoc, AstSpan {}, lib);
        if p.failed {
            if p.tentative > 0 { return; }
            if p.pendingdot == NO_ID { ps_report_current_err(p); }
            p.pendingdot = NO_ID;
            p.failed = false;
            ast_drop_since(mark);
            if ps_tok(p).kind == TK_ERROR { ps_next_skipping(p, src); }
            if ps_depth_before(p) > depth { ps_skip_body(p, src, depth); }
            else { let _ = ps_resync(p, src, true, start_off, 0); }
        } else {
            g_ast_topdecls.push(fd);
        }
        if ps_cur_off(p) == member_off && ps_kind(p) != TK_EOF { ps_next_skipping(p, src); }
    }
    if ps_depth_before(p) > depth { ps_expect(p, src, TK_RCURLY, "extern block"); }
}

recursive fn ps_parse_fn_decl(
    p:         ParseState&,
    src:       const u8[:],
    nested:    bool,
    has_pre:   bool,
    pre_line:  u32,
    pre_col:   u32,
    pre_doc:   AstSpan,
    pre_cname: AstSpan,
    pre_dylib: AstSpan,
) -> u32 {
    let first_type = g_ast_types.len;
    let cl0, cc0 = ps_cur_line_col(p);
    let line = if has_pre { pre_line } else { cl0 };
    let col = if has_pre { pre_col } else { cc0 };
    let start_off = ps_cur_off(p);
    let doc = if has_pre { pre_doc } else { ast_text_add(lex_tok_doc(src, ps_tok(p))) };

    var fflags: u32 = if nested { FNF_NESTED } else { 0 };
    var cname = AstSpan {};
    var dylib = AstSpan {};
    var dep_msg = AstSpan {};
    let inblock = has_pre && pre_dylib.len > 0;
    var oldcname = has_pre && !inblock && pre_cname.len > 0;
    var old_line: u32 = if oldcname { pre_line } else { 0 };
    var old_col:  u32 = if oldcname { pre_col } else { 0 };

    var is_raw_export = false;
    var is_ptr_extern = false;
    if has_pre {
        fflags = fflags | FNF_EXTERN;
        cname = pre_cname;
        dylib = pre_dylib;
        if !inblock && pre_cname.len == 0 && ps_at_ident(p, src, "ptr") {
            is_ptr_extern = true;
            ps_next(p, src);
        }
        if inblock && ps_kind(p) == TK_STRLIT {
            g_err_buf.clear();
            g_err_buf.append("a member's symbol follows its signature: fn name(...) = \"");
            g_err_buf.append(lex_tok_str_val(src, ps_tok(p)));
            g_err_buf.append("\"; (§7.10)");
            ps_fail(p, src, g_err_buf[..]);
            return NO_ID;
        }
    }

    if ps_at_deprecated(p, src) {
        fflags = fflags | FNF_DEPRECATED;
        ps_next(p, src);
        if ps_kind(p) == TK_STRLIT {
            dep_msg = ast_text_add(lex_tok_str_val(src, ps_tok(p)));
            ps_next(p, src);
        }
    }
    var is_checkfree = false;
    var is_abortfree = false;
    var is_total = false;
    var is_nowrap = false;
    var is_may_abort = false;
    var ispure = false;
    var is_spec = false;
    var is_proof = false;
    var is_opaque = false;
    var is_broadcast = false;
    if ps_at_opaque(p, src) { is_opaque = true; ps_next(p, src); }
    if ps_at_broadcast_fn(p, src) { is_broadcast = true; ps_next(p, src); }
    if ps_at_spec(p, src) { is_spec = true; ps_next(p, src); }
    if ps_at_proof(p, src) { is_proof = true; ps_next(p, src); }
    if ps_at_pure(p, src) { ispure = true; ps_next(p, src); }
    if ps_at_checkfree(p, src) { is_checkfree = true; ps_next(p, src); }
    if ps_at_abortfree(p, src) { is_abortfree = true; ps_next(p, src); }
    if ps_at_total(p, src) { is_total = true; ps_next(p, src); }
    if ps_at_nowrap(p, src) { is_nowrap = true; ps_next(p, src); }
    if ps_at_may_abort(p, src) { is_may_abort = true; ps_next(p, src); }
    if !is_opaque && ps_at_opaque(p, src) { is_opaque = true; ps_next(p, src); }
    if !is_broadcast && ps_at_broadcast_fn(p, src) { is_broadcast = true; ps_next(p, src); }
    if !is_spec && ps_at_spec(p, src) { is_spec = true; ps_next(p, src); }
    if !is_proof && ps_at_proof(p, src) { is_proof = true; ps_next(p, src); }
    if !is_checkfree && ps_at_checkfree(p, src) { is_checkfree = true; ps_next(p, src); }
    if !is_abortfree && ps_at_abortfree(p, src) { is_abortfree = true; ps_next(p, src); }
    if !is_total && ps_at_total(p, src) { is_total = true; ps_next(p, src); }
    if !is_nowrap && ps_at_nowrap(p, src) { is_nowrap = true; ps_next(p, src); }
    if !is_may_abort && ps_at_may_abort(p, src) { is_may_abort = true; ps_next(p, src); }
    if !ispure && ps_at_pure(p, src) { ispure = true; ps_next(p, src); }

    if ps_kind(p) == TK_EXPORT {
        if (fflags & FNF_EXTERN) != 0 { ps_fail(p, src, "export fn cannot be extern"); return NO_ID; }
        fflags = fflags | FNF_EXPORT;
        if nested { ps_fail(p, src, "export fn must be declared at top level"); return NO_ID; }
        ps_next(p, src);
        if ps_at_ident(p, src, "raw") {
            is_raw_export = true;
            ps_next(p, src);
        }
        if ps_kind(p) == TK_STRLIT {
            cname = ast_text_add(lex_tok_str_val(src, ps_tok(p)));
            ps_next(p, src);
        }
        if !is_raw_export && ps_at_ident(p, src, "raw") {
            is_raw_export = true;
            ps_next(p, src);
        }
    }
    if ps_kind(p) == TK_EXTERN {
        if (fflags & FNF_EXPORT) != 0 { ps_fail(p, src, "export fn cannot be extern"); return NO_ID; }
        if inblock {
            ps_fail(p, src, "a declaration in an extern block is written without extern: the block's extern covers it");
            return NO_ID;
        }
        if (fflags & FNF_EXTERN) != 0 { ps_fail(p, src, "extern repeated in a function declaration"); return NO_ID; }
        fflags = fflags | FNF_EXTERN;
        if nested { ps_fail(p, src, "extern fn must be declared at top level"); return NO_ID; }
        ps_next(p, src);
        if ps_at_ident(p, src, "ptr") {
            is_ptr_extern = true;
            ps_next(p, src);
        }
        if !is_ptr_extern && ps_kind(p) == TK_STRLIT {
            let sl, sc = ps_cur_line_col(p);
            cname = ast_text_add(lex_tok_str_val(src, ps_tok(p)));
            oldcname = true;
            old_line = sl;
            old_col = sc;
            ps_next(p, src);
        }
    }
    if !ispure && ps_at_pure(p, src) { ispure = true; ps_next(p, src); }
    if !is_checkfree && ps_at_checkfree(p, src) { is_checkfree = true; ps_next(p, src); }
    if !is_abortfree && ps_at_abortfree(p, src) { is_abortfree = true; ps_next(p, src); }
    if !is_total && ps_at_total(p, src) { is_total = true; ps_next(p, src); }
    if !is_nowrap && ps_at_nowrap(p, src) { is_nowrap = true; ps_next(p, src); }
    if !is_may_abort && ps_at_may_abort(p, src) { is_may_abort = true; ps_next(p, src); }
    if !ispure && ps_at_pure(p, src) { ispure = true; ps_next(p, src); }

    if is_may_abort && (is_checkfree || is_abortfree || is_total) {
        ps_fail(p, src, "may_abort cannot be combined with checkfree, abortfree, or total");
        return NO_ID;
    }
    if (is_checkfree || is_abortfree || is_total || is_nowrap) && (fflags & FNF_EXTERN) != 0 {
        ps_fail(p, src, "extern fn cannot be checkfree, abortfree, total, or nowrap: it has no body to check");
        return NO_ID;
    }
    let outer_cf = nested && p.curfn != NO_ID && (g_ast_fns[p.curfn as i64].flags & FNF_CHECKFREE) != 0;
    let outer_af = nested && p.curfn != NO_ID && (g_ast_fns[p.curfn as i64].flags & FNF_ABORTFREE) != 0;
    let outer_tot = nested && p.curfn != NO_ID && (g_ast_fns[p.curfn as i64].flags & FNF_TOTAL) != 0;
    let def_cf = !nested && !is_may_abort && (fflags & FNF_EXTERN) == 0 && (p.default_fn_flags & FNF_CHECKFREE) != 0;
    let def_af = !nested && !is_may_abort && (fflags & FNF_EXTERN) == 0 && (p.default_fn_flags & FNF_ABORTFREE) != 0;
    let def_tot = !nested && !is_may_abort && (fflags & FNF_EXTERN) == 0 && (p.default_fn_flags & FNF_TOTAL) != 0;
    let def_nw = !nested && !is_may_abort && (fflags & FNF_EXTERN) == 0 && (p.default_fn_flags & FNF_NOWRAP) != 0;
    if is_may_abort { fflags = fflags | FNF_MAY_ABORT; }
    if is_nowrap || def_nw { fflags = fflags | FNF_NOWRAP; }
    if !is_may_abort && (is_checkfree || is_abortfree || is_total || outer_cf || outer_af || outer_tot || def_cf || def_af || def_tot) { fflags = fflags | FNF_CHECKFREE; }
    if !is_may_abort && !is_checkfree && (is_abortfree || is_total || outer_cf || outer_af || outer_tot || def_cf || def_af || def_tot) { fflags = fflags | FNF_INHERIT_CF; }
    if !is_may_abort && (is_abortfree || is_total || outer_af || outer_tot || def_af || def_tot) { fflags = fflags | FNF_ABORTFREE; }
    if !is_may_abort && !is_abortfree && (is_total || outer_af || outer_tot || def_af || def_tot) { fflags = fflags | FNF_INHERIT_AF; }
    if !is_may_abort && (is_total || outer_tot || def_tot) { fflags = fflags | FNF_TOTAL; }
    if !is_may_abort && !is_total && (outer_tot || def_tot) { fflags = fflags | FNF_INHERIT_TOT; }
    if !is_spec && ps_at_spec(p, src) { is_spec = true; ps_next(p, src); }
    if !is_proof && ps_at_proof(p, src) { is_proof = true; ps_next(p, src); }
    if is_opaque && !is_spec {
        ps_fail(p, src, "opaque requires spec fn");
        return NO_ID;
    }
    if is_broadcast && !is_proof {
        if !(ps_kind(p) == TK_RECURSIVE && ps_peek_kind(p, 1) == TK_IDENT && sh_bytes_eq(ps_raw_at(p.pos + 1, src), "proof")) {
            ps_fail(p, src, "broadcast requires proof fn");
            return NO_ID;
        }
    }
    if is_spec && is_proof {
        ps_fail(p, src, "function cannot be both spec fn and proof fn");
        return NO_ID;
    }
    if is_spec || is_proof {
        if (fflags & (FNF_EXTERN | FNF_EXPORT)) != 0 {
            ps_fail(p, src, if is_proof { "proof fn cannot be extern or export" } else { "spec fn cannot be extern or export" });
            return NO_ID;
        }
        fflags = fflags | FNF_SPEC | FNF_PURE;
        ispure = true;
    }
    if ispure { fflags = fflags | FNF_PURE; }

    if ps_is_next(p, src, TK_SIMD) {
        if (fflags & FNF_EXTERN) != 0 {
            ps_fail(p, src, "extern fn cannot be simd: it has no body to compile");
            return NO_ID;
        }
        fflags = fflags | FNF_SIMD;
    }
    if ps_at_inline(p, src) {
        if (fflags & FNF_EXTERN) != 0 { ps_fail(p, src, "extern fn cannot be inline: it has no body to copy"); return NO_ID; }
        if (fflags & FNF_EXPORT) != 0 { ps_fail(p, src, "export fn cannot be inline: its C wrapper calls it"); return NO_ID; }
        if (fflags & FNF_SIMD) != 0 { ps_fail(p, src, "simd fn cannot be inline: its callers would run the baseline only"); return NO_ID; }
        fflags = fflags | FNF_INLINE;
        ps_next(p, src);
    }
    if ps_is_next(p, src, TK_RECURSIVE) {
        fflags = fflags | FNF_REC;
        if (fflags & FNF_INLINE) != 0 { ps_fail(p, src, "recursive fn cannot be inline"); return NO_ID; }
        if !is_proof && ps_at_proof(p, src) {
            is_proof = true;
            ps_next(p, src);
            fflags = fflags | FNF_SPEC | FNF_PURE;
            ispure = true;
        } else if !is_spec && ps_at_spec(p, src) {
            is_spec = true;
            ps_next(p, src);
            fflags = fflags | FNF_SPEC | FNF_PURE;
            ispure = true;
        }
    }
    let is_async = ps_at_async(p, src);
    if is_async {
        if ispure { ps_fail(p, src, "pure fn cannot be async"); return NO_ID; }
        if nested || (fflags & (FNF_EXTERN | FNF_EXPORT | FNF_REC | FNF_INLINE | FNF_SIMD)) != 0 {
            ps_fail(p, src, "async fn requires a plain top-level K function");
            return NO_ID;
        }
        fflags = fflags | FNF_ASYNC;
        ps_next(p, src);
    }
    var fn_kw_line: u32 = 0;
    var fn_kw_col:  u32 = 0;
    if ps_kind(p) == TK_THREADFN {
        if ispure { ps_fail(p, src, "thread_fn cannot be pure"); return NO_ID; }
        if (fflags & FNF_INLINE) != 0 { ps_fail(p, src, "thread_fn cannot be inline"); return NO_ID; }
        if nested { ps_fail(p, src, "thread_fn must be declared at top level"); return NO_ID; }
        fflags = fflags | FNF_THREAD;
        ps_next(p, src);
    } else {
        fn_kw_line, fn_kw_col = ps_cur_line_col(p);
        ps_expect(p, src, TK_FN, "function declaration");
        if p.failed { return NO_ID; }
    }

    var name = AstSpan {};
    if nested {
        name = ps_expect_ident(p, src, "function declaration");
        if p.failed { return NO_ID; }
        if ps_kind(p) == TK_COLONCOLON {
            ps_fail(p, src, "a nested function cannot be declared into a namespace");
            return NO_ID;
        }
    } else {
        name = ps_parse_decl_name(p, src, "function declaration");
        if p.failed { return NO_ID; }
    }
    let fn_ns = p.curns;
    let qn = ast_qname(fn_ns, name);

    let fn_id = g_ast_fns.len as u32;
    g_ast_fns.push(AstFn {
        name:       name,
        ns:         fn_ns,
        qname:      qn,
        doc:        doc,
        cname:      cname,
        dylib:      dylib,
        dep_msg:    dep_msg,
        line:       line,
        col:        col,
        fn_kw_line: fn_kw_line,
        fn_kw_col:  fn_kw_col,
        fileidx:    p.fileidx,
        flags:      fflags,
        outer_fn:   p.curfn,
    });

    // Header (with recovery for top-level non-extern-block fns)
    let mark = ast_mark();
    let goff, glen = ps_parse_generics(p, src);
    let pbase = g_tmp_params.len;
    if !p.failed {
        if ps_kind(p) == TK_LPAREN { ps_role(p, TR_LIST); }
        ps_expect(p, src, TK_LPAREN, "function declaration");
    }
    while !p.failed && ps_kind(p) != TK_RPAREN {
        let borrows = ps_at_ident(p, src, "borrow") && ps_peek_kind(p, 1) == TK_IDENT;
        if borrows { ps_next(p, src); }
        let is_v = ps_is_next(p, src, TK_VAR);
        let pl, pc = ps_cur_line_col(p);
        let pnm = ps_expect_ident(p, src, "parameter list");
        if p.failed { break; }
        var j = pbase;
        while j < g_tmp_params.len {
            if ast_span_eq(g_tmp_params[j].name, pnm) {
                g_err_buf.clear();
                g_err_buf.append("duplicate parameter name: ");
                g_err_buf.append(ast_str(pnm));
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            j += 1;
        }
        if p.failed { break; }
        var pty: u32 = NO_ID;
        if ps_is_next(p, src, TK_COLON) {
            pty = ps_parse_type(p, src);
            if p.failed { break; }
        }
        if borrows && (is_async || (fflags & (FNF_THREAD | FNF_EXPORT)) != 0 || is_v || pty == NO_ID || ps_kind(p) == TK_ASSIGN) {
            ps_fail(p, src, "borrow requires a typed parameter without a default on a synchronous or extern function");
            break;
        }
        var dval: u32 = NO_ID;
        if ps_is_next(p, src, TK_ASSIGN) {
            if pty == NO_ID {
                g_err_buf.clear();
                g_err_buf.append("parameter ");
                g_err_buf.append(ast_str(pnm));
                g_err_buf.append(" has a default but no type: an untyped parameter takes its type from its argument (§7.1)");
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            if (fflags & FNF_THREAD) != 0 {
                g_err_buf.clear();
                g_err_buf.append("thread_fn parameter ");
                g_err_buf.append(ast_str(pnm));
                g_err_buf.append(" cannot have a default: thread_spawn passes every argument (§11.2)");
                ps_fail(p, src, g_err_buf[..]);
                break;
            }
            dval = ps_parse_expr(p, src);
            if p.failed { break; }
        } else if g_tmp_params.len > pbase && g_tmp_params[g_tmp_params.len - 1].default_val != NO_ID {
            let prev_nm = g_tmp_params[g_tmp_params.len - 1].name;
            g_err_buf.clear();
            g_err_buf.append("parameter ");
            g_err_buf.append(ast_str(pnm));
            g_err_buf.append(" needs a default: only trailing parameters have defaults, and ");
            g_err_buf.append(ast_str(prev_nm));
            g_err_buf.append(" before it has one (§7.1)");
            ps_fail(p, src, g_err_buf[..]);
            break;
        }
        g_tmp_params.push(AstParam {
            name:        pnm,
            line:        pl,
            col:         pc,
            type_id:     pty,
            default_val: dval,
            is_var:      is_v,
            borrows:     borrows,
        });
        p.pendingdot = NO_ID;
        if !ps_is_next(p, src, TK_COMMA) { break; }
    }
    if !p.failed { ps_expect(p, src, TK_RPAREN, "function declaration"); }

    let rbase = g_tmp_types.len;
    if !p.failed && ps_is_next(p, src, TK_ARROW) {
        fflags = fflags | FNF_HAS_RETS;
        while !p.failed {
            let rt = ps_parse_type(p, src);
            if p.failed { break; }
            g_tmp_types.push(rt);
            p.pendingdot = NO_ID;
            if !ps_is_next(p, src, TK_COMMA) { break; }
        }
    }
    var roff_pre: u32 = 0;
    var rlen_pre: u32 = 0;
    if !p.failed { roff_pre, rlen_pre = ast_commit_types(rbase); }
    else { ast_pop_tmp_types(rbase); }

    let fbase = g_tmp_types.len;
    var has_needs = false;
    var caps_mask:        u32 = 0;
    var needs_rbrace_ln:  u32 = 0;
    var needs_rbrace_col: u32 = 0;
    var fails_rbrace_ln:  u32 = 0;
    var fails_rbrace_col: u32 = 0;
    var seen_fails = false;
    while !p.failed &&
          ((ps_at_ident(p, src, "needs") && ps_peek_kind(p, 1) == TK_LCURLY) ||
           (ps_at_ident(p, src, "fails") && ps_peek_kind(p, 1) == TK_LCURLY)) {
              if ps_at_ident(p, src, "needs") {
                  if has_needs {
                      ps_fail(p, src, "function can only have one needs { ... } clause");
                      break;
                  }
                  has_needs = true;
                  ps_next(p, src); // 'needs'
                  ps_expect(p, src, TK_LCURLY, "needs capability set");
                  while !p.failed && ps_kind(p) != TK_RCURLY {
                      let cn = ps_expect_ident(p, src, "capability name");
                      if p.failed { break; }
                      // Allow qualified capability name like `std::Fs` or `os::Fs`
                      var eff_nm = cn;
                      while ps_is_next(p, src, TK_COLONCOLON) {
                          eff_nm = ps_expect_ident(p, src, "capability name");
                          if p.failed { break; }
                      }
                      if p.failed { break; }
                      let bit = ast_cap_bit_of_name(ast_str(eff_nm));
                      if bit == 0 {
                          g_err_buf.clear();
                          g_err_buf.append("unknown capability in needs { ... }: ");
                          g_err_buf.append(ast_str(eff_nm));
                          ps_fail(p, src, g_err_buf[..]);
                          break;
                      }
                      caps_mask = caps_mask | bit;
                      if !ps_is_next(p, src, TK_COMMA) { break; }
                  }
                  if !p.failed {
                      if ps_kind(p) == TK_RCURLY {
                          needs_rbrace_ln, needs_rbrace_col = ps_cur_line_col(p);
                      }
                      ps_expect(p, src, TK_RCURLY, "needs capability set");
                  }
              } else {
                  if seen_fails {
                      ps_fail(p, src, "function can only have one fails { ... } clause");
                      break;
                  }
                  seen_fails = true;
                  if (fflags & FNF_EXTERN) != 0 {
                      ps_fail(p, src, "extern fn cannot declare fails { ... }");
                  } else if rlen_pre > 1 {
                      ps_fail(p, src, "fails { ... } currently supports single-value or void return functions");
                  } else {
                      ps_next(p, src); // 'fails'
                      ps_expect(p, src, TK_LCURLY, "fails error set");
                      while !p.failed && ps_kind(p) != TK_RCURLY {
                          let et = ps_parse_type(p, src);
                          if p.failed { break; }
                          g_tmp_types.push(et);
                          if !ps_is_next(p, src, TK_COMMA) { break; }
                      }
                      if !p.failed {
                          if ps_kind(p) == TK_RCURLY {
                              fails_rbrace_ln, fails_rbrace_col = ps_cur_line_col(p);
                          }
                          ps_expect(p, src, TK_RCURLY, "fails error set");
                      }
                      if !p.failed && g_tmp_types.len == fbase {
                          ps_fail(p, src, "fails { ... } must declare at least one error type");
                      }
                  }
              }
          }
    if !has_needs && !ispure && !nested && (fflags & FNF_EXTERN) == 0 && p.default_has_needs {
        has_needs = true;
        caps_mask = p.default_caps_mask;
    }
    if ispure && !has_needs {
        has_needs = true;
        caps_mask = 0;
    }

    let cbase = g_tmp_contracts.len;
    var dec_expr = NO_ID;
    while !p.failed && (fflags & FNF_EXTERN) == 0 &&
          (ps_at_ident(p, src, "requires") || ps_at_ident(p, src, "ensures") || ps_at_ident(p, src, "decreases")) {
        if ps_at_ident(p, src, "decreases") {
            if dec_expr != NO_ID {
                ps_fail(p, src, "function can only have one decreases clause");
                break;
            }
            ps_next(p, src);
            let saved_nsl = p.no_struct_lit;
            p.no_struct_lit = true;
            dec_expr = ps_parse_expr(p, src);
            p.no_struct_lit = saved_nsl;
            if p.failed { break; }
            let _ = ps_is_next(p, src, TK_COMMA);
            continue;
        }
        let is_ens = ps_at_ident(p, src, "ensures");
        let cl, cc = ps_cur_line_col(p);
        ps_next(p, src);
        var cname_sp = AstSpan {};
        if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLON {
            cname_sp = ast_text_add(ps_raw(p, src));
            ps_next(p, src);
            ps_next(p, src);
        }
        let saved_nsl = p.no_struct_lit;
        p.no_struct_lit = true;
        let cexpr = ps_parse_expr(p, src);
        p.no_struct_lit = saved_nsl;
        if p.failed { break; }
        let _ = ps_is_next(p, src, TK_COMMA);
        g_tmp_contracts.push(AstContract {
            is_ensures: is_ens,
            name:       cname_sp,
            expr:       cexpr,
            fileidx:    p.fileidx,
            line:       cl,
            col:        cc,
        });
    }

    if !p.failed {
        if (fflags & FNF_EXTERN) != 0 {
            if ps_is_next(p, src, TK_ASSIGN) {
                if ps_kind(p) != TK_STRLIT {
                    ps_fail(p, src, "an extern fn's symbol is a string: fn name(...) = \"symbol\"; (§7.10)");
                } else if oldcname {
                    g_err_buf.clear();
                    g_err_buf.append("extern fn ");
                    g_err_buf.append(ast_str(name));
                    g_err_buf.append(" names its symbol twice, as \"");
                    g_err_buf.append(ast_str(cname));
                    g_err_buf.append("\" and \"");
                    g_err_buf.append(lex_tok_str_val(src, ps_tok(p)));
                    g_err_buf.append("\": write only = \"");
                    g_err_buf.append(lex_tok_str_val(src, ps_tok(p)));
                    g_err_buf.push('"');
                    ps_fail(p, src, g_err_buf[..]);
                } else {
                    cname = ast_text_add(lex_tok_str_val(src, ps_tok(p)));
                    ps_next(p, src);
                }
            } else if oldcname && p.tentative == 0 {
                g_err_buf.clear();
                g_err_buf.append("extern \"");
                g_err_buf.append(ast_str(cname));
                g_err_buf.append("\" fn is deprecated: write the symbol after the signature, extern fn ");
                g_err_buf.append(ast_str(name));
                g_err_buf.append("(...) = \"");
                g_err_buf.append(ast_str(cname));
                g_err_buf.append("\"; (§7.10)");
                ast_report_diag(g_err_buf[..], old_line, old_col, old_line, old_col + 1, true);
            }
            if !p.failed {
                if cname.len == 0 { cname = name; }
                ps_expect(p, src, TK_SEMI, "extern declaration");
            }
        } else if ps_kind(p) == TK_ASSIGN {
            ps_fail(p, src, "only an extern fn takes a symbol after its signature: = \"symbol\" (§7.10)");
        } else if !nested && !inblock && ps_kind(p) != TK_LCURLY {
            ps_expect(p, src, TK_LCURLY, "function body");
        }
    }

    if p.failed {
        ast_pop_tmp_params(pbase);
        ast_pop_tmp_types(fbase);
        ast_pop_tmp_contracts(cbase);
        if nested || inblock || p.tentative > 0 { return NO_ID; }
        if p.pendingdot == NO_ID { ps_report_current_err(p); }
        p.pendingdot = NO_ID;
        p.failed = false;
        ast_drop_since(mark);
        g_ast_fns[fn_id as i64].flags = fflags | FNF_BROKEN_SIG;
        if ps_tok(p).kind == TK_ERROR { ps_next_skipping(p, src); }
        let _ = ps_resync(p, src, true, start_off, 0);
        let el, ec = ps_prev_end(p);
        g_ast_fns[fn_id as i64].end_line = el;
        g_ast_fns[fn_id as i64].end_col = ec;
        return ps_finish(p, ast_new_node(AstNode { kind: NK_FNDECL, line: line, col: col, a: fn_id }));
    }

    let poff, plen = ast_commit_params(pbase);
    let roff = roff_pre;
    let rlen = rlen_pre;
    let foff, flen = ast_commit_types(fbase);
    let coff, clen = ast_commit_contracts(cbase);
    if (fflags & FNF_EXPORT) != 0 && cname.len == 0 { cname = name; }

    g_ast_fns[fn_id as i64].flags = fflags;
    var ff2 = g_ast_fns[fn_id as i64].flags2;
    if is_raw_export { ff2 = ff2 | FNF2_EXPORT_RAW; }
    if is_ptr_extern { ff2 = ff2 | FNF2_EXTERN_PTR; }
    if is_proof { ff2 = ff2 | FNF2_PROOF; }
    if is_opaque { ff2 = ff2 | FNF2_OPAQUE; }
    if is_broadcast { ff2 = ff2 | FNF2_BROADCAST; }
    if has_needs { ff2 = ff2 | FNF2_HAS_NEEDS; }
    if (fflags & FNF_EXTERN) != 0 {
        if ast_span_eq_str(cname, "k_trim_memory") { ff2 = ff2 | FNF2_READS_ALL_TOPS; }
        if ast_span_eq_str(cname, "k_slice_pool_place") ||
           ast_span_eq_str(cname, "k_slice_pool_free") ||
           ast_span_eq_str(cname, "k_slice_pool_regrow") ||
           ast_span_eq_str(cname, "k_slice_pool_trim") {
            ff2 = ff2 | FNF2_TAKES_LOC;
        }
    }
    g_ast_fns[fn_id as i64].flags2 = ff2;
    g_ast_fns[fn_id as i64].cname = cname;
    g_ast_fns[fn_id as i64].generics_off = goff;
    g_ast_fns[fn_id as i64].generics_len = glen;
    g_ast_fns[fn_id as i64].params_off = poff;
    g_ast_fns[fn_id as i64].params_len = plen;
    g_ast_fns[fn_id as i64].rets_off = roff;
    g_ast_fns[fn_id as i64].rets_len = rlen;
    g_ast_fns[fn_id as i64].fails_off = foff;
    g_ast_fns[fn_id as i64].fails_len = flen;
    g_ast_fns[fn_id as i64].caps_mask = caps_mask;
    g_ast_fns[fn_id as i64].needs_rbrace_ln = needs_rbrace_ln;
    g_ast_fns[fn_id as i64].needs_rbrace_col = needs_rbrace_col;
    g_ast_fns[fn_id as i64].fails_rbrace_ln = fails_rbrace_ln;
    g_ast_fns[fn_id as i64].fails_rbrace_col = fails_rbrace_col;
    g_ast_fns[fn_id as i64].contracts_off = coff;
    g_ast_fns[fn_id as i64].contracts_len = clen;
    g_ast_fns[fn_id as i64].decreases = dec_expr;

    if (fflags & FNF_EXTERN) == 0 {
        let saved_fn = p.curfn;
        p.curfn = fn_id;
        let body = ps_parse_block_expr(p, src, "function body");
        p.curfn = saved_fn;
        if p.failed { return NO_ID; }
        g_ast_fns[fn_id as i64].body = body;
    }

    let el, ec = ps_prev_end(p);
    g_ast_fns[fn_id as i64].end_line = el;
    g_ast_fns[fn_id as i64].end_col = ec;
    ps_bind_generic_names(first_type, goff, glen);

    if is_async && g_ast_fns[fn_id as i64].body != NO_ID && (g_ast_fns[fn_id as i64].flags & FNF_BROKEN) == 0 {
        ps_validate_async_fn(p, src, fn_id);
        if p.failed { return NO_ID; }
    }
    if !nested && p.fileidx == 0 && ast_span_eq_str(name, "main") && fn_ns.len == 0 {
        g_ast_has_main = true;
    }
    return ps_finish(p, ast_new_node(AstNode { kind: NK_FNDECL, line: line, col: col, a: fn_id }));
}

fn ps_ensure_top_main(p: ParseState&, line: u32, col: u32) {
    if p.top_main != NO_ID { return; }
    let blk = ast_new_node(AstNode { kind: NK_BLOCK, line: line, col: col, a: 0, b: 0, c: NO_ID });
    let fid = g_ast_fns.len as u32;
    g_ast_fns.push(AstFn {
        name:    ast_text_add("main"),
        qname:   ast_text_add("main"),
        line:    line,
        col:     col,
        fileidx: p.fileidx,
        flags:   FNF_SYNTH_MAIN,
        body:    blk,
    });
    p.top_main = fid;
    p.top_root_blk = blk;
    p.cur_top_block = blk;
    g_top_base = g_top_stmts.len;
}

fn ps_add_top_stmt(p: ParseState&, st: u32) {
    p.has_top_stmt = true;
    let at_root = p.cur_top_block == p.top_root_blk;
    g_top_stmts.push(st);
    if at_root { g_ast_topdecls.push(st); }
}

fn ps_commit_cur_top_block(p: ParseState&) {
    if p.cur_top_block == NO_ID { return; }
    let cnt = g_top_stmts.len - g_top_base;
    let soff = g_ast_node_ids.len as u32;
    var i = g_top_base;
    while i < g_top_stmts.len {
        g_ast_node_ids.push(g_top_stmts[i]);
        i += 1;
    }
    g_ast_nodes[p.cur_top_block as i64].a = soff;
    g_ast_nodes[p.cur_top_block as i64].b = cnt as u32;
    g_top_base = g_top_stmts.len;
}

recursive fn ps_parse_top_decl_inner(p: ParseState&, src: const u8[:]) {
    if !ps_check_lex_err(p, src) { return; }
    let line, col = ps_cur_line_col(p);
    let doc = ast_text_add(lex_tok_doc(src, ps_tok(p)));
    p.curns = p.filens;
    let k = ps_kind(p);

    if k == TK_NAMESPACE {
        ps_next(p, src);
        if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_ASSIGN {
            if p.declseen {
                ps_report_at_tok(p, src, "a namespace alias must precede all declarations");
            }
            let aname = ast_text_add(ps_raw(p, src));
            let dup_found, _ = ast_find_ns_alias(ast_str(aname));
            if dup_found {
                g_err_buf.clear();
                g_err_buf.append("namespace alias ");
                g_err_buf.append(ast_str(aname));
                g_err_buf.append(" declared twice in this file");
                ps_fail(p, src, g_err_buf[..]);
                return;
            }
            if ast_span_eq(aname, p.filens) && p.filens.len > 0 {
                g_err_buf.clear();
                g_err_buf.append("namespace alias ");
                g_err_buf.append(ast_str(aname));
                g_err_buf.append(" is this file's own namespace");
                ps_fail(p, src, g_err_buf[..]);
                return;
            }
            ps_next(p, src);
            ps_expect(p, src, TK_ASSIGN, "namespace alias");
            if p.failed { return; }
            if ps_kind(p) == TK_IDENT {
                if ast_span_eq_str(aname, ps_raw(p, src)) {
                    g_err_buf.clear();
                    g_err_buf.append("namespace alias ");
                    g_err_buf.append(ast_str(aname));
                    g_err_buf.append(" names itself");
                    ps_fail(p, src, g_err_buf[..]);
                    return;
                }
                let afound, atgt = ast_find_ns_alias(ps_raw(p, src));
                if afound {
                    g_err_buf.clear();
                    g_err_buf.append("a namespace alias names a namespace, not an alias: ");
                    g_err_buf.append(ps_raw(p, src));
                    g_err_buf.append(" is an alias of ");
                    g_err_buf.append(ast_str(atgt));
                    ps_fail(p, src, g_err_buf[..]);
                    return;
                }
            }
            let tl, tc = ps_cur_line_col(p);
            let target = ps_expect_ident(p, src, "namespace alias");
            if p.failed { return; }
            ps_expect(p, src, TK_SEMI, "namespace alias");
            if p.failed { return; }
            g_ast_nsaliases.push(AstNsAlias {
                name:        aname,
                target:      target,
                fileidx:     p.fileidx,
                target_line: tl,
                target_col:  tc,
            });
            return;
        }
        if p.filens.len > 0 { ps_fail(p, src, "namespace declared twice in this file"); return; }
        if p.declseen { ps_fail(p, src, "the namespace declaration must precede all declarations"); return; }
        if ps_kind(p) == TK_IDENT {
            let afound, _ = ast_find_ns_alias(ps_raw(p, src));
            if afound {
                g_err_buf.clear();
                g_err_buf.append("namespace ");
                g_err_buf.append(ps_raw(p, src));
                g_err_buf.append(" is an alias in this file");
                ps_fail(p, src, g_err_buf[..]);
                return;
            }
        }
        p.filens = ps_expect_ident(p, src, "namespace declaration");
        if p.failed { return; }
        ps_expect(p, src, TK_SEMI, "namespace declaration");
        if p.failed { return; }
        p.curns = p.filens;
        return;
    }

    if k == TK_IMPORT {
        ps_next(p, src);
        let rel = ps_is_next(p, src, TK_DOT);
        let p0 = ps_expect_ident(p, src, "import");
        if p.failed { return; }
        var has_slash = false;
        var path_sp = p0;
        while ps_is_next(p, src, TK_DOT) {
            let p1 = ps_expect_ident(p, src, "import");
            if p.failed { return; }
            has_slash = true;
            let off = g_ast_text.len as u32;
            let a0 = path_sp.off as i64;
            let a1 = a0 + path_sp.len;
            var i = a0;
            while i < a1 { g_ast_text.push(g_ast_text[i]); i += 1; }
            g_ast_text.push('/');
            let b0 = p1.off as i64;
            let b1 = b0 + p1.len;
            i = b0;
            while i < b1 { g_ast_text.push(g_ast_text[i]); i += 1; }
            path_sp = AstSpan { off: off, len: (g_ast_text.len as u32) - off };
        }
        var src_sp = AstSpan {};
        if ps_at_ident(p, src, "from") {
            if rel || has_slash {
                ps_fail(p, src, "a sourced import names one package: import name from \"source\";");
                return;
            }
            ps_next(p, src);
            if ps_kind(p) != TK_STRLIT {
                ps_fail(p, src, "expected the package's source, a string, after from");
                return;
            }
            src_sp = ast_text_add(lex_tok_str_val(src, ps_tok(p)));
            ps_next(p, src);
        }
        ps_expect(p, src, TK_SEMI, "import");
        if p.failed { return; }
        let el, ec = ps_prev_end(p);
        g_ast_imports.push(AstImport {
            path:     path_sp,
            source:   src_sp,
            fileidx:  p.fileidx,
            line:     line,
            col:      col,
            end_line: el,
            end_col:  ec,
            relative: rel,
        });
        return;
    }

    if ps_at_default_directive(p, src) {
        ps_next(p, src);
        if ps_at_ident(p, src, "needs") {
            ps_next(p, src);
            ps_expect(p, src, TK_LCURLY, "default needs capability set");
            var dmask: u32 = 0;
            while !p.failed && ps_kind(p) != TK_RCURLY {
                let cn = ps_expect_ident(p, src, "capability name");
                if p.failed { break; }
                let bit = ast_cap_bit_of_name(ast_str(cn));
                if bit == 0 {
                    g_err_buf.clear();
                    g_err_buf.append("unknown capability in default needs: ");
                    g_err_buf.append(ast_str(cn));
                    ps_fail(p, src, g_err_buf[..]);
                    break;
                }
                dmask = dmask | bit;
                if !ps_is_next(p, src, TK_COMMA) { break; }
            }
            if !p.failed { ps_expect(p, src, TK_RCURLY, "default needs capability set"); }
            if !p.failed {
                p.default_has_needs = true;
                p.default_caps_mask = dmask;
                ps_expect(p, src, TK_SEMI, "default needs directive");
            }
            return;
        }
        if ps_at_ident(p, src, "total") {
            p.default_fn_flags = p.default_fn_flags | FNF_TOTAL | FNF_ABORTFREE | FNF_CHECKFREE;
        } else if ps_at_ident(p, src, "abortfree") {
            p.default_fn_flags = p.default_fn_flags | FNF_ABORTFREE | FNF_CHECKFREE;
        } else if ps_at_ident(p, src, "nowrap") {
            p.default_fn_flags = p.default_fn_flags | FNF_NOWRAP;
        } else {
            p.default_fn_flags = p.default_fn_flags | FNF_CHECKFREE;
        }
        ps_next(p, src);
        ps_expect(p, src, TK_SEMI, "default directive");
        return;
    }

    p.declseen = true;

    if ps_at_readonly_struct(p, src) {
        let _ = ps_parse_struct_decl(p, src, false, true);
        return;
    }
    if ps_at_root_struct(p, src) {
        let _ = ps_parse_struct_decl(p, src, true, false);
        return;
    }
    if ps_at_decorator(p, src) {
        ps_parse_deco_decl(p, src);
        return;
    }
    if ps_at_async(p, src) || ps_at_pure(p, src) || ps_at_inline(p, src) || ps_at_spec(p, src) ||
       ps_at_proof(p, src) || ps_at_opaque(p, src) || ps_at_broadcast_fn(p, src) ||
       ps_at_checkfree(p, src) || ps_at_abortfree(p, src) || ps_at_total(p, src) || ps_at_nowrap(p, src) || ps_at_may_abort(p, src) || ps_at_deprecated(p, src) {
        let fd = ps_parse_fn_decl(p, src, false, false, 0, 0, AstSpan {}, AstSpan {}, AstSpan {});
        if !p.failed { g_ast_topdecls.push(fd); }
        return;
    }

    if k == TK_AT {
        let doff, dlen = ps_parse_deco_apps(p, src);
        if p.failed { return; }
        let nk = ps_kind(p);
        if nk == TK_STRUCT || ps_at_root_struct(p, src) || ps_at_readonly_struct(p, src) {
            let sd = ps_parse_struct_decl(p, src, ps_at_root_struct(p, src), ps_at_readonly_struct(p, src));
            if p.failed { return; }
            g_ast_nodes[sd as i64].line = line;
            g_ast_nodes[sd as i64].col = col;
            let sid = g_ast_nodes[sd as i64].a as i64;
            if doc.len > 0 { g_ast_structs[sid].doc = doc; }
            g_ast_structs[sid].decos_off = doff;
            g_ast_structs[sid].decos_len = dlen;
            return;
        }
        if nk == TK_ENUM {
            let ed = ps_parse_enum_decl(p, src);
            if p.failed { return; }
            g_ast_nodes[ed as i64].line = line;
            g_ast_nodes[ed as i64].col = col;
            let eid = g_ast_nodes[ed as i64].a as i64;
            if doc.len > 0 { g_ast_enums[eid].doc = doc; }
            g_ast_enums[eid].decos_off = doff;
            g_ast_enums[eid].decos_len = dlen;
            return;
        }
        if nk == TK_FN || nk == TK_RECURSIVE || nk == TK_SIMD || nk == TK_EXPORT ||
           nk == TK_EXTERN || nk == TK_THREADFN || ps_at_async(p, src) || ps_at_pure(p, src) ||
           ps_at_inline(p, src) || ps_at_spec(p, src) || ps_at_proof(p, src) || ps_at_opaque(p, src) || ps_at_broadcast_fn(p, src) || ps_at_checkfree(p, src) || ps_at_abortfree(p, src) || ps_at_total(p, src) || ps_at_nowrap(p, src) || ps_at_may_abort(p, src) || ps_at_deprecated(p, src) {
            let fd = ps_parse_fn_decl(p, src, false, false, 0, 0, AstSpan {}, AstSpan {}, AstSpan {});
            if p.failed { return; }
            g_ast_nodes[fd as i64].line = line;
            g_ast_nodes[fd as i64].col = col;
            let fid = g_ast_nodes[fd as i64].a as i64;
            if doc.len > 0 { g_ast_fns[fid].doc = doc; }
            g_ast_fns[fid].decos_off = doff;
            g_ast_fns[fid].decos_len = dlen;
            g_ast_topdecls.push(fd);
            return;
        }
        ps_fail(p, src, "a decorator application needs a function, struct or enum declaration");
        return;
    }

    if k == TK_STRUCT { let _ = ps_parse_struct_decl(p, src, false); return; }
    if k == TK_ENUM { let _ = ps_parse_enum_decl(p, src); return; }
    if k == TK_TYPE {
        ps_next(p, src);
        let name = ps_parse_decl_name(p, src, "type alias");
        if p.failed { return; }
        let a_ns = p.curns;
        let qn = ast_qname(a_ns, name);
        ps_check_fresh_type_name(p, src, a_ns, name);
        if p.failed { return; }
        ps_expect(p, src, TK_ASSIGN, "type alias");
        if p.failed { return; }
        let ty = ps_parse_type(p, src);
        if p.failed { return; }
        var where_e = NO_ID;
        if ps_at_ident(p, src, "where") {
            ps_next(p, src);
            let saved_nsl = p.no_struct_lit;
            p.no_struct_lit = true;
            where_e = ps_parse_expr(p, src);
            p.no_struct_lit = saved_nsl;
            if p.failed { return; }
        }
        ps_expect(p, src, TK_SEMI, "type alias");
        if p.failed { return; }
        let el, ec = ps_prev_end(p);
        let al_id = g_ast_aliases.len as u32;
        g_ast_aliases.push(AstAlias {
            name:       name,
            ns:         a_ns,
            qname:      qn,
            doc:        doc,
            line:       line,
            col:        col,
            end_line:   el,
            end_col:    ec,
            fileidx:    p.fileidx,
            type_id:    ty,
            where_expr: where_e,
        });
        g_ast_typenames.push(AstNameEntry { ns: a_ns, name: name });
        g_ast_topdecls.push(ps_finish(p, ast_new_node(AstNode { kind: NK_ALIASDECL, line: line, col: col, a: al_id })));
        return;
    }

    if k == TK_EXTERN {
        let depth = ps_depth_before(p);
        let start_off = ps_cur_off(p);
        ps_next(p, src);
        var pre_cn = AstSpan {};
        if ps_kind(p) == TK_STRLIT {
            pre_cn = ast_text_add(lex_tok_str_val(src, ps_tok(p)));
            ps_next(p, src);
        }
        if ps_kind(p) == TK_LCURLY {
            ps_parse_extern_block(p, src, pre_cn, depth, start_off);
            return;
        }
        let fd = ps_parse_fn_decl(p, src, false, true, line, col, doc, pre_cn, AstSpan {});
        if !p.failed { g_ast_topdecls.push(fd); }
        return;
    }

    if k == TK_RECURSIVE || k == TK_FN || k == TK_THREADFN || k == TK_EXPORT || k == TK_SIMD {
        let fd = ps_parse_fn_decl(p, src, false, false, 0, 0, AstSpan {}, AstSpan {}, AstSpan {});
        if !p.failed { g_ast_topdecls.push(fd); }
        return;
    }

    if k == TK_REUSABLE || k == TK_LET || k == TK_VAR || k == TK_CONST {
        if p.fileidx == 0 && k == TK_CONST && (ps_peek_kind(p, 1) == TK_FOR || ps_peek_kind(p, 1) == TK_IF) {
            ps_ensure_top_main(p, line, col);
            let saved_fn = p.curfn;
            p.curfn = p.top_main;
            let n = if ps_peek_kind(p, 1) == TK_FOR {
                ps_parse_const_for(p, src, false, false)
            } else {
                ps_parse_const_if(p, src, false, false)
            };
            p.curfn = saved_fn;
            if !p.failed { ps_add_top_stmt(p, n); }
            return;
        }
        if p.fileidx == 0 &&
           (p.has_top_stmt || ((k == TK_LET || k == TK_VAR || k == TK_CONST) && ps_peek_kind(p, 1) == TK_LCURLY)) {
            ps_ensure_top_main(p, line, col);
            let saved_fn = p.curfn;
            p.curfn = p.top_main;
            let vd = ps_parse_vardecl(p, src, false, false);
            if !p.failed { ps_expect(p, src, TK_SEMI, "variable declaration"); }
            p.curfn = saved_fn;
            if !p.failed { ps_add_top_stmt(p, vd); }
            return;
        }
        let vd = ps_parse_vardecl(p, src, true, p.fileidx != 0);
        if p.failed { return; }
        ps_expect(p, src, TK_SEMI, "global declaration");
        if p.failed { return; }
        if p.fileidx == 0 && ast_span_eq(g_ast_nodes[vd as i64].ns, p.curns) {
            let vdd = g_ast_vardecls[g_ast_nodes[vd as i64].b as i64];
            if vdd.names_len != 1 || ps_contains_await(vd) {
                g_ast_nodes[vd as i64].flags = g_ast_nodes[vd as i64].flags & (~NF_FLAG3);
                ps_ensure_top_main(p, line, col);
                ps_add_top_stmt(p, vd);
                return;
            }
        }
        if p.fileidx == 0 {
            ps_register_global(p, src, vd);
            if p.failed { return; }
        }
        g_ast_topdecls.push(vd);
        return;
    }

    if p.fileidx == 0 && ps_can_start_top_stmt(p, src) {
        ps_ensure_top_main(p, line, col);
        let saved_fn = p.curfn;
        p.curfn = p.top_main;
        if k == TK_GUARD {
            ps_next(p, src);
            let cond = ps_parse_scrutinee(p, src);
            var elseb: u32 = NO_ID;
            if !p.failed {
                if ps_is_next(p, src, TK_ELSE) {
                    elseb = ps_parse_block_expr(p, src, "guard else");
                    if !p.failed { let _ = ps_is_next(p, src, TK_SEMI); }
                } else {
                    ps_expect(p, src, TK_SEMI, "guard");
                }
            }
            p.curfn = saved_fn;
            if p.failed { return; }
            let rest = ast_new_node(AstNode { kind: NK_BLOCK, line: line, col: col, a: 0, b: 0, c: NO_ID });
            let ife = ps_finish(p, ast_new_node(AstNode {
                kind:  NK_IFEXPR,
                flags: NF_FLAG0,
                line:  line,
                col:   col,
                a:     cond,
                b:     rest,
                c:     elseb,
            }));
            ps_add_top_stmt(p, ife);
            ps_commit_cur_top_block(p);
            p.cur_top_block = rest;
            return;
        }
        if ps_at_using(p, src) {
            let sbase = g_tmp_nodes.len;
            let _, _ = ps_parse_using(p, src);
            p.curfn = saved_fn;
            if p.failed { ast_pop_tmp_nodes(sbase); return; }
            var i = sbase;
            while i < g_tmp_nodes.len { ps_add_top_stmt(p, g_tmp_nodes[i]); i += 1; }
            ast_pop_tmp_nodes(sbase);
            return;
        }
        if ps_at_errdefer(p, src) {
            let d = ps_parse_defer(p, src, true);
            p.curfn = saved_fn;
            if !p.failed { ps_add_top_stmt(p, d); }
            return;
        }
        if k == TK_DEFER {
            let d = ps_parse_defer(p, src, false);
            p.curfn = saved_fn;
            if !p.failed { ps_add_top_stmt(p, d); }
            return;
        }
        let sbase = g_tmp_nodes.len;
        p.stmt_level = false;
        p.stmt_ended = false;
        let _, _ = ps_parse_expr_stmt(p, src, false);
        p.curfn = saved_fn;
        if p.failed { ast_pop_tmp_nodes(sbase); return; }
        var i = sbase;
        while i < g_tmp_nodes.len { ps_add_top_stmt(p, g_tmp_nodes[i]); i += 1; }
        ast_pop_tmp_nodes(sbase);
        return;
    }

    g_err_buf.clear();
    g_err_buf.append("top-level declaration expected, found '");
    g_err_buf.append(ps_tok_str(p, src));
    g_err_buf.push('\'');
    ps_fail(p, src, g_err_buf[..]);
}

fn ps_parse_top_decl(p: ParseState&, src: const u8[:]) {
    let mark = ast_mark();
    let saved_blk = p.cur_top_block;
    let saved_top_main = p.top_main;
    let saved_root_blk = p.top_root_blk;
    let saved_has_main = g_ast_has_main;
    let saved_top_len = g_top_stmts.len;
    let saved_top_base = g_top_base;
    let saved_has_stmt = p.has_top_stmt;
    let start_off = ps_cur_off(p);
    p.pendingdot = NO_ID;

    ps_parse_top_decl_inner(p, src);
    if p.failed {
        if p.pendingdot == NO_ID { ps_report_current_err(p); }
        p.pendingdot = NO_ID;
        p.failed = false;
        p.cur_top_block = saved_blk;
        p.top_main = saved_top_main;
        p.top_root_blk = saved_root_blk;
        g_ast_has_main = saved_has_main;
        if g_top_stmts.len > saved_top_len { g_top_stmts.pop_n(g_top_stmts.len - saved_top_len); }
        g_top_base = saved_top_base;
        p.has_top_stmt = saved_has_stmt;
        ast_drop_since(mark);
        let _ = ps_resync(p, src, true, start_off, 0);
    }
}

// Resets all AST arenas for a fresh compilation (single-file or multi-file).
fn comp_begin_program() {
    ast_reset();
    g_top_stmts.clear();
    g_top_base = 0;
    g_cur_fileidx = 0;
}

// Appends one parsed source file (with `fileidx`) into the active program AST.
fn comp_parse_file(src: const u8[:], fileidx: i32, record_roles: bool) -> i64 {
    g_ast_nsaliases.clear();
    g_top_stmts.clear();
    g_top_base = 0;
    g_cur_fileidx = fileidx;
    lex_all(src);

    var p = ParseState {
        pos:          0,
        fileidx:      fileidx,
        record_roles: record_roles,
    };

    while ps_kind(p) != TK_EOF {
        ps_parse_top_decl(p, src);
    }
    if p.top_main != NO_ID {
        ps_commit_cur_top_block(p);
        let el, ec = ps_prev_end(p);
        if p.cur_top_block != NO_ID && p.cur_top_block != p.top_root_blk {
            g_ast_nodes[p.cur_top_block as i64].end_line = el;
            g_ast_nodes[p.cur_top_block as i64].end_col = ec;
        }
        let root_len = if p.top_root_blk != NO_ID { g_ast_nodes[p.top_root_blk as i64].b } else { 0 };
        if root_len > 0 && g_ast_has_main {
            let tm = g_ast_fns[p.top_main as i64];
            ast_report_diag("cannot mix top-level statements with an explicit fn main()",
                            tm.line, tm.col, tm.line, tm.col + 1, false);
        }
    }
    return ast_error_count();
}

// Entry point: lexes and parses one standalone source file into the flat Arena AST.
fn comp_parse_source(src: const u8[:], fileidx: i32, record_roles: bool) -> i64 {
    comp_begin_program();
    return comp_parse_file(src, fileidx, record_roles);
}
