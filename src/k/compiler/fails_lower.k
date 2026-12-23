// Pure-K self-hosted compiler — AST lowering for Blood-inspired checked error sets:
//   `fn f(...) -> T fails { E1, E2 }`, `fail expr;`, `expr?`, `expr catch |e| body`, `expr ?? default`.
//
// Design:
//   1. Runs right before `comp_lower_async_all()` and `comp_resolve_types()`.
//   2. For every `fn` declaring `fails { E1, ... }`:
//      - If `fails_len >= 2`, synthesizes an error union enum `__k_err_<fid>` with one
//        variant per declared error type (`<ShortName> { val: <ErrType> }`).
//      - Synthesizes a result enum `__k_res_<fid>` with:
//          `Ok` (unit if void, else `Ok { val: <OkType> }`)
//          `Err { err: <E0 or __k_err_<fid>> }`
//      - Rewrites `f`'s return type to `__k_res_<fid>` and rewrites `return` / tail
//        expressions in `f`'s body to construct `Ok`.
//   3. `NK_FAIL`, `NK_TRY_PROP` (`?`), `NK_CATCH`, and `fails ??` are typechecked and
//      lowered in-place inside `tc_check.k` into standard `NK_MATCHEXPR` / `NK_RETURN`
//      nodes so `defer`, `own` linear handles, `async fn`, BCE, C11, TinyCC, and the
//      pure-K native backend all work with zero backend duplication.

import strutil;
import .token;
import .ast;

// ============================================================================
// Formally Verified Helpers (`k verify --solver builtin --stats`)
// ============================================================================

pure fn fl_variant_index_valid(idx: i64, count: i64) -> bool
    requires count >= 0
    ensures result == (idx >= 0 && idx < count)
{
    return idx >= 0 && idx < count;
}

pure fn fl_subset_count_ok(sub_len: i64, sup_len: i64) -> bool
    requires sub_len >= 0 && sup_len >= 0
    ensures !result || sub_len <= sup_len
{
    return sub_len <= sup_len;
}

var g_fl_buf: u8[>..<] = [];

fn fl_make_synth_name(prefix: const u8[:], id: u32) -> AstSpan {
    g_fl_buf.clear();
    g_fl_buf.append(prefix);
    sh_append_i64(g_fl_buf, id);
    return ast_text_add(g_fl_buf[..]);
}

// Extracts a clean short variant identifier for an error type `tid` (e.g. `net::IoErr` -> `IoErr`, `i32` -> `i32`).
fn fl_err_variant_name(tid: u32, idx: u32) -> AstSpan {
    if tid != NO_ID && tid < g_ast_types.len {
        let t = g_ast_types[tid as i64];
        if t.name.len > 0 {
            return t.name;
        }
        if t.kind == TY_INT {
            return ast_text_add(ast_int_storage_name(t.storage));
        }
        if t.kind == TY_BOOL {
            return ast_text_add("bool");
        }
        if t.kind == TY_FLT {
            return ast_text_add(if t.storage == FS_F32 { "f32" } else { "f64" });
        }
    }
    return fl_make_synth_name("Err", idx);
}

// Builds `ResEnum.Ok { val: expr }` (or `.Ok` when `is_void`).
fn fl_make_ok_expr(res_en: u32, res_ty: u32, is_void: bool, val_nid: u32,
                   fileidx: i32, line: u32, col: u32) -> u32 {
    let ok_sp = ast_text_add("Ok");
    if is_void {
        let en = g_ast_enums[res_en as i64];
        let en_id_node = ast_new_node(AstNode {
            kind:    NK_IDENT,
            fileidx: fileidx,
            line:    line,
            col:     col,
            text:    en.name,
            ns:      en.ns,
        });
        return ast_new_node(AstNode {
            kind:    NK_DOT,
            fileidx: fileidx,
            line:    line,
            col:     col,
            a:       en_id_node,
            text:    ok_sp,
        });
    }
    let vty = ast_new_type(AstType {
        kind:        TY_VARIANT,
        fileidx:     fileidx as i16,
        line:        line,
        col:         col,
        sub:         res_ty,
        variant_idx: 0,
        name:        ok_sp,
    });
    let ibase = g_tmp_inits.len;
    g_tmp_inits.push(AstFieldInit {
        name: ast_text_add("val"),
        val:  val_nid,
    });
    let ioff, ilen = ast_commit_inits(ibase);
    let sidx = g_ast_slits.len as u32;
    g_ast_slits.push(AstStructLitData {
        type_id:   vty,
        inits_off: ioff,
        inits_len: ilen,
    });
    return ast_new_node(AstNode {
        kind:    NK_STRUCTLIT,
        fileidx: fileidx,
        line:    line,
        col:     col,
        b:       sidx,
    });
}

// Rewrites `return` statements in a `fails` function body (without descending into
// nested functions, closures, or defers) so every normal `return v;` returns `Ok`.
recursive fn fl_rewrite_returns(nid: u32, res_en: u32, res_ty: u32, is_void: bool) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_FNDECL || k == NK_FUNVAL || k == NK_DEFER || k == NK_FAIL { return; }
    if k == NK_RETURN {
        // Do not rewrite labeled `return ... from block`
        if n.text.len > 0 { return; }
        if is_void {
            if n.b == 0 {
                let ok_e = fl_make_ok_expr(res_en, res_ty, true, NO_ID, n.fileidx, n.line, n.col);
                let nbase = g_tmp_nodes.len;
                g_tmp_nodes.push(ok_e);
                let roff, rlen = ast_commit_nodes(nbase);
                g_ast_nodes[nid as i64].a = roff;
                g_ast_nodes[nid as i64].b = rlen;
            }
        } else if n.b == 1 {
            let orig_val = g_ast_node_ids[n.a as i64];
            let ok_e = fl_make_ok_expr(res_en, res_ty, false, orig_val, n.fileidx, n.line, n.col);
            g_ast_node_ids[n.a as i64] = ok_e;
        }
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            fl_rewrite_returns(g_ast_node_ids[(n.a + i) as i64], res_en, res_ty, is_void);
            i += 1;
        }
        fl_rewrite_returns(n.c, res_en, res_ty, is_void);
        return;
    }
    if k == NK_IFEXPR {
        fl_rewrite_returns(n.a, res_en, res_ty, is_void);
        fl_rewrite_returns(n.b, res_en, res_ty, is_void);
        fl_rewrite_returns(n.c, res_en, res_ty, is_void);
        return;
    }
    if k == NK_MATCHEXPR {
        fl_rewrite_returns(n.a, res_en, res_ty, is_void);
        var i: u32 = 0;
        while i < n.c {
            fl_rewrite_returns(g_ast_arms[(n.b + i) as i64].body, res_en, res_ty, is_void);
            i += 1;
        }
        return;
    }
    if k == NK_WHILE || k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR {
        fl_rewrite_returns(n.a, res_en, res_ty, is_void);
        fl_rewrite_returns(n.b, res_en, res_ty, is_void);
        return;
    }
    if k == NK_CATCH {
        fl_rewrite_returns(n.a, res_en, res_ty, is_void);
        fl_rewrite_returns(n.b, res_en, res_ty, is_void);
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        fl_rewrite_returns(fd.iter, res_en, res_ty, is_void);
        fl_rewrite_returns(fd.body, res_en, res_ty, is_void);
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            fl_rewrite_returns(g_ast_node_ids[(vd.inits_off + i) as i64], res_en, res_ty, is_void);
            i += 1;
        }
        return;
    }
    if k == NK_CALL {
        fl_rewrite_returns(n.a, res_en, res_ty, is_void);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            fl_rewrite_returns(g_ast_node_ids[(cd.args_off + i) as i64], res_en, res_ty, is_void);
            i += 1;
        }
        return;
    }
    if k == NK_LOOPEXPR || k == NK_EARLYBLOCK || k == NK_UNARY || k == NK_ASCAST ||
       k == NK_DOT || k == NK_BREAK || k == NK_TRY_PROP || k == NK_INLINEBLOCK {
        fl_rewrite_returns(n.a, res_en, res_ty, is_void);
    }
}

fn comp_lower_fails_all() -> bool {
    let nfns = g_ast_fns.len;
    var fi: i64 = 0;
    while fi < nfns {
        let f = g_ast_fns[fi];
        if f.fails_len == 0 || (f.flags & (FNF_EXTERN | FNF_BROKEN | FNF_BROKEN_SIG)) != 0 ||
           f.fails_res_enum != NO_ID {
            fi += 1;
            continue;
        }
        let is_void = f.rets_len == 0;
        let ok_ty = if is_void { NO_ID } else { g_ast_type_ids[f.rets_off as i64] };

        // 1. If `fails_len >= 2`, synthesize the canonical error union enum `__k_err_<fi>`
        var err_en_id: u32 = NO_ID;
        var err_ty:    u32 = g_ast_type_ids[f.fails_off as i64];
        if f.fails_len >= 2 {
            let err_en_name = fl_make_synth_name("__k_err_", fi as u32);
            let err_en_qn = ast_qname(f.ns, err_en_name);
            let vbase = g_tmp_variants.len;
            var ei: u32 = 0;
            while ei < f.fails_len {
                let et = g_ast_type_ids[(f.fails_off + ei) as i64];
                let vnm = fl_err_variant_name(et, ei);
                let fbase = g_tmp_fields.len;
                g_tmp_fields.push(AstField {
                    name:    ast_text_add("val"),
                    line:    f.line,
                    col:     f.col,
                    type_id: et,
                });
                let foff, flen = ast_commit_fields(fbase);
                g_tmp_variants.push(AstVariant {
                    name:        vnm,
                    line:        f.line,
                    col:         f.col,
                    fields_off:  foff,
                    fields_len:  flen,
                    has_payload: true,
                });
                ei += 1;
            }
            let voff, vlen = ast_commit_variants(vbase);
            err_en_id = g_ast_enums.len as u32;
            g_ast_enums.push(AstEnum {
                name:     err_en_name,
                ns:       f.ns,
                qname:    err_en_qn,
                line:     f.line,
                col:      f.col,
                end_line: f.line,
                end_col:  f.col,
                fileidx:  f.fileidx,
                vars_off: voff,
                vars_len: vlen,
            });
            g_ast_typenames.push(AstNameEntry { ns: f.ns, name: err_en_name });
            let ed_node = ast_new_node(AstNode {
                kind:    NK_ENUMDECL,
                fileidx: f.fileidx,
                line:    f.line,
                col:     f.col,
                a:       err_en_id,
            });
            g_ast_topdecls.push(ed_node);
            err_ty = ast_new_type(AstType {
                kind:    TY_ENUM,
                fileidx: f.fileidx as i16,
                line:    f.line,
                col:     f.col,
                sub:     err_en_id,
                name:    err_en_name,
                ns:      f.ns,
            });
        }

        // 2. Synthesize result enum `__k_res_<fi>` with `Ok` and `Err { err: err_ty }`
        let res_en_name = fl_make_synth_name("__k_res_", fi as u32);
        let res_en_qn = ast_qname(f.ns, res_en_name);
        let rvbase = g_tmp_variants.len;
        if is_void {
            g_tmp_variants.push(AstVariant {
                name:        ast_text_add("Ok"),
                line:        f.line,
                col:         f.col,
                has_payload: false,
            });
        } else {
            let ofbase = g_tmp_fields.len;
            g_tmp_fields.push(AstField {
                name:    ast_text_add("val"),
                line:    f.line,
                col:     f.col,
                type_id: ok_ty,
            });
            let ofoff, oflen = ast_commit_fields(ofbase);
            g_tmp_variants.push(AstVariant {
                name:        ast_text_add("Ok"),
                line:        f.line,
                col:         f.col,
                fields_off:  ofoff,
                fields_len:  oflen,
                has_payload: true,
            });
        }
        let efbase = g_tmp_fields.len;
        g_tmp_fields.push(AstField {
            name:    ast_text_add("err"),
            line:    f.line,
            col:     f.col,
            type_id: err_ty,
        });
        let efoff, eflen = ast_commit_fields(efbase);
        g_tmp_variants.push(AstVariant {
            name:        ast_text_add("Err"),
            line:        f.line,
            col:         f.col,
            fields_off:  efoff,
            fields_len:  eflen,
            has_payload: true,
        });
        let rvoff, rvlen = ast_commit_variants(rvbase);
        let res_en_id = g_ast_enums.len as u32;
        g_ast_enums.push(AstEnum {
            name:           res_en_name,
            ns:             f.ns,
            qname:          res_en_qn,
            line:           f.line,
            col:            f.col,
            end_line:       f.line,
            end_col:        f.col,
            fileidx:        f.fileidx,
            vars_off:       rvoff,
            vars_len:       rvlen,
            is_fails_res:   true,
            fails_is_void:  is_void,
            fails_err_enum: err_en_id,
            fails_ok_ty:    ok_ty,
            fails_off:      f.fails_off,
            fails_len:      f.fails_len,
        });
        g_ast_typenames.push(AstNameEntry { ns: f.ns, name: res_en_name });
        let rd_node = ast_new_node(AstNode {
            kind:    NK_ENUMDECL,
            fileidx: f.fileidx,
            line:    f.line,
            col:     f.col,
            a:       res_en_id,
        });
        g_ast_topdecls.push(rd_node);

        let res_ty = ast_new_type(AstType {
            kind:    TY_ENUM,
            fileidx: f.fileidx as i16,
            line:    f.line,
            col:     f.col,
            sub:     res_en_id,
            name:    res_en_name,
            ns:      f.ns,
        });

        // 3. Rewrite function return signature to `-> __k_res_<fi>`
        let tbase = g_tmp_types.len;
        g_tmp_types.push(res_ty);
        let roff, rlen = ast_commit_types(tbase);
        g_ast_fns[fi].rets_off = roff;
        g_ast_fns[fi].rets_len = rlen;
        g_ast_fns[fi].flags = g_ast_fns[fi].flags | FNF_HAS_RETS;
        g_ast_fns[fi].fails_res_enum = res_en_id;
        g_ast_fns[fi].fails_err_enum = err_en_id;
        g_ast_fns[fi].fails_ok_ty = ok_ty;

        // 4. Rewrite normal returns and block tail in body (or async_body) to wrap in `Ok`
        let body_nid = if g_ast_fns[fi].body != NO_ID { g_ast_fns[fi].body } else { g_ast_fns[fi].async_body };
        if body_nid != NO_ID && g_ast_nodes[body_nid as i64].kind == NK_BLOCK {
            fl_rewrite_returns(body_nid, res_en_id, res_ty, is_void);
            let tail = g_ast_nodes[body_nid as i64].c;
            if is_void {
                if tail == NO_ID {
                    g_ast_nodes[body_nid as i64].c = fl_make_ok_expr(res_en_id, res_ty, true, NO_ID, f.fileidx, f.end_line, f.end_col);
                } else if g_ast_nodes[tail as i64].kind != NK_FAIL && g_ast_nodes[tail as i64].kind != NK_RETURN {
                    // Move void tail expression into statements and append Ok tail
                    let bn = g_ast_nodes[body_nid as i64];
                    let nbase = g_tmp_nodes.len;
                    var si: u32 = 0;
                    while si < bn.b {
                        g_tmp_nodes.push(g_ast_node_ids[(bn.a + si) as i64]);
                        si += 1;
                    }
                    g_tmp_nodes.push(tail);
                    let noff, nlen = ast_commit_nodes(nbase);
                    g_ast_nodes[body_nid as i64].a = noff;
                    g_ast_nodes[body_nid as i64].b = nlen;
                    g_ast_nodes[body_nid as i64].c = fl_make_ok_expr(res_en_id, res_ty, true, NO_ID, f.fileidx, f.end_line, f.end_col);
                }
            } else if tail != NO_ID && g_ast_nodes[tail as i64].kind != NK_FAIL && g_ast_nodes[tail as i64].kind != NK_RETURN {
                let tn = g_ast_nodes[tail as i64];
                g_ast_nodes[body_nid as i64].c = fl_make_ok_expr(res_en_id, res_ty, false, tail, tn.fileidx, tn.line, tn.col);
            }
        }
        fi += 1;
    }
    return true;
}
