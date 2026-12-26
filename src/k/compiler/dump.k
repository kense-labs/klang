// Pure-K self-hosted compiler frontend — canonical AST source dumper & doc
// comment dumper matching src/dump.h character-for-character.
// All recursive functions write directly into `out: u8[>..]&` with zero local
// resizable allocations (§7.8).

import strutil;
import .token;
import .ast;

const DUMP_INDENT_MAX: i64 = 64;

fn dump_indent(out: u8[>..]&, ind: i64) {
    let n = if ind > DUMP_INDENT_MAX { DUMP_INDENT_MAX } else if ind < 0 { 0 } else { ind };
    sh_append_spaces(out, n * 4);
}

fn dump_nl(out: u8[>..]&, ind: i64) {
    out.push('\n');
    dump_indent(out, ind);
}

fn dump_escape_str(out: u8[>..]&, s: const u8[:], quote: u8) {
    out.push(quote);
    var i: i64 = 0;
    while i < s.len {
        let c = s[i];
        if c == '\n' { out.append("\\n"); }
        else if c == '\t' { out.append("\\t"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == 0 { out.append("\\0"); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '"' { out.append("\\\""); }
        else if c == '\'' { out.append("\\'"); }
        else if c < 32 || c == 127 {
            out.append("\\x");
            out.push(sh_hex_digit((c >> 4) & 0xF));
            out.push(sh_hex_digit(c & 0xF));
        } else {
            out.push(c);
        }
        i += 1;
    }
    out.push(quote);
}

fn dump_chain_has_rs(tid: u32) -> bool {
    var cur = tid;
    while cur != NO_ID {
        let t = g_ast_types[cur as i64];
        if t.kind == TY_REF || t.kind == TY_SLICE { return true; }
        if t.kind == TY_ARRAY { cur = t.sub; continue; }
        break;
    }
    return false;
}

recursive fn dump_type_args(out: u8[>..]&, off: u32, len: u32) {
    if len == 0 { return; }
    out.push('<');
    var i: u32 = 0;
    while i < len {
        if i > 0 { out.append(", "); }
        dump_type(out, g_ast_type_ids[(off + i) as i64]);
        i += 1;
    }
    out.push('>');
}

recursive fn dump_sub_type(out: u8[>..]&, inner: u32, outer_cq: bool) {
    let t = g_ast_types[inner as i64];
    let parens = t.kind == TY_FN ||
                 (t.flags & TYF_CONST) != 0 ||
                 ((t.flags & TYF_OWNS) != 0 && t.kind != TY_TASK) ||
                 (t.flags & TYF_HAS_IX) != 0 ||
                 t.kind == TY_CALLABLE ||
                 (outer_cq && dump_chain_has_rs(inner));
    if parens { out.push('('); }
    dump_type(out, inner);
    if parens { out.push(')'); }
}

recursive fn dump_type_ex(out: u8[>..]&, tid: u32, strip_const: bool) {
    if tid == NO_ID { return; }
    let t = g_ast_types[tid as i64];
    let cq = !strip_const && ((t.flags & TYF_CONST) != 0);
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
    if t.kind == TY_BOOL {
        out.append("bool");
        return;
    }
    if t.kind == TY_VOID {
        out.append("void");
        return;
    }
    if t.kind == TY_SPEC_SEQ {
        out.append("Seq");
        if t.args_len > 0 {
            out.push('<');
            dump_type(out, g_ast_type_ids[t.args_off as i64]);
            out.push('>');
        }
        return;
    }
    if t.kind == TY_SPEC_MAP {
        out.append("Map");
        if t.args_len >= 2 {
            out.push('<');
            dump_type(out, g_ast_type_ids[t.args_off as i64]);
            out.append(", ");
            dump_type(out, g_ast_type_ids[(t.args_off + 1) as i64]);
            out.push('>');
        }
        return;
    }
    if t.kind == TY_TASK {
        out.append("task<");
        var i: u32 = 0;
        while i < t.args_len {
            if i > 0 { out.append(", "); }
            dump_type(out, g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
        out.push('>');
        return;
    }
    if t.kind == TY_CALLABLE {
        out.append("fn");
        if (t.flags & TYF_CALLABLE_INLINE) != 0 {
            out.push('[');
            dump_node(out, t.size_expr, 0);
            out.push(']');
        } else {
            out.push('&');
        }
        out.push('(');
        var i: u32 = 0;
        while i < t.args_len {
            if i > 0 { out.append(", "); }
            dump_type(out, g_ast_type_ids[(t.args_off + i) as i64]);
            i += 1;
        }
        out.push(')');
        if t.rets_len > 0 {
            out.append(" -> ");
            if t.rets_len > 1 { out.push('('); }
            i = 0;
            while i < t.rets_len {
                if i > 0 { out.append(", "); }
                dump_type(out, g_ast_type_ids[(t.rets_off + i) as i64]);
                i += 1;
            }
            if t.rets_len > 1 { out.push(')'); }
        }
        return;
    }
    if t.kind == TY_STRUCT {
        let st = g_ast_structs[t.sub as i64];
        out.append(ast_str(st.qname));
        dump_type_args(out, t.args_off, t.args_len);
        return;
    }
    if t.kind == TY_ENUM {
        let en = g_ast_enums[t.sub as i64];
        out.append(ast_str(en.qname));
        dump_type_args(out, t.args_off, t.args_len);
        if (t.flags & TYF_VARMODE) != 0 { out.append(".."); }
        return;
    }
    if t.kind == TY_UNRESOLVED || t.kind == TY_GENERIC {
        out.append(ast_str(t.name));
        dump_type_args(out, t.args_off, t.args_len);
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
                dump_type(out, g_ast_type_ids[(t.args_off + i) as i64]);
                i += 1;
            }
            out.push(')');
            if t.rets_len > 0 {
                out.append(" -> ");
                if t.rets_len > 1 { out.push('('); }
                i = 0;
                while i < t.rets_len {
                    if i > 0 { out.append(", "); }
                    dump_type(out, g_ast_type_ids[(t.rets_off + i) as i64]);
                    i += 1;
                }
                if t.rets_len > 1 { out.push(')'); }
            }
        }
        return;
    }
    if t.kind == TY_ARRAY {
        dump_sub_type(out, t.sub, cq);
        if t.akind == AK_FIXED {
            out.push('[');
            if t.size_expr != NO_ID { dump_node(out, t.size_expr, 0); }
            out.push(']');
        } else if t.akind == AK_VAR {
            out.push('[');
            if t.storage >= 0 { out.append(ast_int_storage_name(t.storage)); }
            out.push(']');
        } else if t.akind == AK_LIMITED {
            out.append("[..");
            if t.size_expr != NO_ID { dump_node(out, t.size_expr, 0); }
            out.push(']');
        } else if t.akind == AK_GROW {
            out.append("[>..]");
        } else {
            out.append("[>..<]");
        }
        return;
    }
    if t.kind == TY_SLICE {
        dump_sub_type(out, t.sub, cq);
        out.append("[:]");
        return;
    }
    if t.kind == TY_REF {
        dump_sub_type(out, t.sub, cq);
        if t.storage >= 0 {
            out.append("&<");
            out.append(ast_int_storage_name(t.storage));
            if t.name.len > 0 {
                out.append(" in ");
                out.append(ast_str(t.name));
            }
            out.push('>');
            if (t.flags & TYF_OPTIONAL) != 0 { out.push('?'); }
        } else {
            out.push(if (t.flags & TYF_OPTIONAL) != 0 { '?' } else { '&' });
        }
        return;
    }
    if t.kind == TY_VARIANT {
        dump_sub_type(out, t.sub, cq);
        out.push('.');
        out.append(ast_str(t.name));
    }
}

recursive fn dump_type(out: u8[>..]&, tid: u32) {
    dump_type_ex(out, tid, false);
}

recursive fn dump_generics(out: u8[>..]&, off: u32, len: u32) {
    if len == 0 { return; }
    out.push('<');
    var i: u32 = 0;
    while i < len {
        if i > 0 { out.append(", "); }
        let g = g_ast_gparams[(off + i) as i64];
        out.append(ast_str(g.name));
        if g.bound != NO_ID {
            out.append(": ");
            dump_type(out, g.bound);
        }
        i += 1;
    }
    out.push('>');
}

fn dump_multi_assign_vd(blk_id: u32) -> u32 {
    let b = g_ast_nodes[blk_id as i64];
    if b.kind != NK_BLOCK || b.b == 0 || b.c != NO_ID { return NO_ID; }
    let first = g_ast_node_ids[b.a as i64];
    let fn0 = g_ast_nodes[first as i64];
    if fn0.kind != NK_VARDECL || (fn0.flags & NF_FLAG4) == 0 { return NO_ID; }
    let vdd = g_ast_vardecls[fn0.b as i64];
    if vdd.inits_len != 1 || b.b != vdd.names_len + 1 { return NO_ID; }
    var i: u32 = 1;
    while i < b.b {
        let an = g_ast_nodes[g_ast_node_ids[(b.a + i) as i64] as i64];
        if an.kind != NK_ASSIGN || an.op != TK_ASSIGN { return NO_ID; }
        i += 1;
    }
    return first;
}

fn dump_using_anon_of(blk_id: u32) -> u32, u32 {
    let b = g_ast_nodes[blk_id as i64];
    if b.kind != NK_BLOCK || b.b < 2 { return NO_ID, NO_ID; }
    let first = g_ast_node_ids[b.a as i64];
    let fn0 = g_ast_nodes[first as i64];
    if fn0.kind != NK_VARDECL || (fn0.flags & NF_FLAG5) == 0 { return NO_ID, NO_ID; }
    let vdd = g_ast_vardecls[fn0.b as i64];
    if vdd.inits_len != 1 { return NO_ID, NO_ID; }
    if g_ast_nodes[g_ast_node_ids[(b.a + 1) as i64] as i64].kind != NK_DEFER { return NO_ID, NO_ID; }
    var body: u32 = NO_ID;
    if b.b == 2 && b.c != NO_ID && g_ast_nodes[b.c as i64].kind == NK_BLOCK {
        body = b.c;
    } else if b.b == 3 && b.c == NO_ID {
        let s2 = g_ast_node_ids[(b.a + 2) as i64];
        if g_ast_nodes[s2 as i64].kind == NK_BLOCK { body = s2; }
    }
    if body == NO_ID { return NO_ID, NO_ID; }
    return first, body;
}

recursive fn dump_ends_in_block(nid: u32) -> bool {
    if nid == NO_ID { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        if dump_multi_assign_vd(nid) != NO_ID { return false; }
        return true;
    }
    if k == NK_IFEXPR || k == NK_MATCHEXPR || k == NK_EARLYBLOCK || k == NK_WHILE ||
       k == NK_LOOPEXPR || k == NK_FORLOOP || k == NK_FNDECL || k == NK_INLINEBLOCK ||
       k == NK_CONSTFOR || k == NK_CONSTIF {
        return true;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        return cd.trailing != NO_ID || cd.async_block_fn != NO_ID;
    }
    if k == NK_DEFER {
        let db = g_ast_nodes[n.a as i64];
        if db.b != 1 || db.c != NO_ID { return true; }
        return dump_ends_in_block(g_ast_node_ids[db.a as i64]);
    }
    return false;
}

recursive fn dump_operand(out: u8[>..]&, nid: u32, ind: i64, postfix: bool) {
    let n = g_ast_nodes[nid as i64];
    let is_async_blk = n.kind == NK_CALL && g_ast_calls[n.b as i64].async_block_fn != NO_ID;
    let parens = (dump_ends_in_block(nid) && (!is_async_blk || postfix)) ||
                 n.kind == NK_STRUCTLIT || n.kind == NK_RETURN || n.kind == NK_BREAK ||
                 n.kind == NK_CONTINUE ||
                 (postfix && (n.kind == NK_UNARY || n.kind == NK_INTLIT || n.kind == NK_FLTLIT));
    if parens { out.push('('); }
    dump_node(out, nid, ind);
    if parens { out.push(')'); }
}

recursive fn dump_block_body(out: u8[>..]&, blk_id: u32, ind: i64) {
    var cur = blk_id;
    var depth: i64 = 0;
    while true {
        let b = g_ast_nodes[cur as i64];
        var only_child: u32 = NO_ID;
        if b.b == 1 && b.c == NO_ID {
            let st = g_ast_node_ids[b.a as i64];
            if st != NO_ID && g_ast_nodes[st as i64].kind == NK_BLOCK &&
               dump_multi_assign_vd(st) == NO_ID {
                let uvd, _ = dump_using_anon_of(st);
                if uvd == NO_ID { only_child = st; }
            }
        } else if b.b == 0 && b.c != NO_ID {
            let st = b.c;
            if g_ast_nodes[st as i64].kind == NK_BLOCK &&
               dump_multi_assign_vd(st) == NO_ID {
                let uvd, _ = dump_using_anon_of(st);
                if uvd == NO_ID { only_child = st; }
            }
        }
        if only_child != NO_ID {
            dump_nl(out, ind + depth + 1);
            if (g_ast_nodes[only_child as i64].flags & NF_FLAG6) != 0 { out.append("ghost "); }
            out.push('{');
            cur = only_child;
            depth += 1;
            continue;
        }
        var i: u32 = 0;
        while i < b.b {
            let st = g_ast_node_ids[(b.a + i) as i64];
            if st == NO_ID { i += 1; continue; }
            dump_nl(out, ind + depth + 1);
            dump_node(out, st, ind + depth + 1);
            if !dump_ends_in_block(st) { out.push(';'); }
            i += 1;
        }
        if b.c != NO_ID {
            dump_nl(out, ind + depth + 1);
            dump_node(out, b.c, ind + depth + 1);
        }
        break;
    }
    while depth >= 0 {
        dump_nl(out, ind + depth);
        out.push('}');
        depth -= 1;
    }
}

recursive fn dump_arms(out: u8[>..]&, aoff: u32, alen: u32, ind: i64) {
    var i: u32 = 0;
    while i < alen {
        let arm = g_ast_arms[(aoff + i) as i64];
        dump_nl(out, ind + 1);
        if arm.expansion != NO_ID {
            dump_node(out, arm.expansion, ind + 1);
            out.push(',');
            i += 1;
            continue;
        }
        if arm.is_wildcard {
            out.push('_');
        } else if arm.is_slice_pat {
            out.push('[');
            var j: u32 = 0;
            while j < arm.items_len {
                if j > 0 { out.append(", "); }
                let pi = g_ast_patitems[(arm.items_off + j) as i64];
                dump_node(out, pi.lo, ind);
                j += 1;
            }
            if arm.has_rest {
                if arm.items_len > 0 { out.append(", "); }
                out.append("..");
                if arm.binder.len > 0 { out.append(ast_str(arm.binder)); }
            }
            out.push(']');
        } else {
            var j: u32 = 0;
            while j < arm.items_len {
                if j > 0 { out.append(", "); }
                let pi = g_ast_patitems[(arm.items_off + j) as i64];
                if pi.dot { out.push('.'); }
                dump_node(out, pi.lo, ind);
                if pi.hi != NO_ID {
                    out.append(if pi.incl { "..=" } else { ".." });
                    dump_node(out, pi.hi, ind);
                }
                j += 1;
            }
            if arm.has_rest {
                out.append(", ..");
                if arm.binder.len > 0 { out.append(ast_str(arm.binder)); }
            }
        }
        if !arm.is_slice_pat && !arm.has_rest && arm.binder.len > 0 {
            out.append(if arm.byref { " &" } else { " " });
            out.append(ast_str(arm.binder));
        }
        if arm.guard_expr != NO_ID {
            out.append(" if ");
            dump_operand(out, arm.guard_expr, ind, false);
        }
        out.append(" => ");
        let bn = g_ast_nodes[arm.body as i64];
        let is_empty_brk = bn.kind == NK_BREAK && bn.a == NO_ID;
        let is_ret = bn.kind == NK_RETURN;
        let is_empty_ret = is_ret && bn.b == 0 && bn.text.len == 0;
        if is_empty_brk || is_empty_ret {
            out.push('{');
            dump_nl(out, ind + 2);
            dump_node(out, arm.body, ind + 2);
            out.push(';');
            dump_nl(out, ind + 1);
            out.push('}');
        } else if is_ret {
            out.push('(');
            dump_node(out, arm.body, ind + 1);
            out.push(')');
        } else {
            dump_node(out, arm.body, ind + 1);
        }
        out.push(',');
        i += 1;
    }
    dump_nl(out, ind);
}

recursive fn dump_fragments(
    out:      u8[>..]&,
    ind:      i64,
    body:     u32,
    armfrags: bool,
    aoff:     u32,
    alen:     u32,
    ioff:     u32,
    ilen:     u32,
) {
    if body != NO_ID {
        dump_node(out, body, ind);
    } else if armfrags {
        out.push('{');
        dump_arms(out, aoff, alen, ind);
        out.push('}');
    } else {
        out.push('{');
        var i: u32 = 0;
        while i < ilen {
            let fi = g_ast_inits[(ioff + i) as i64];
            dump_nl(out, ind + 1);
            if fi.name.len > 0 {
                out.append(ast_str(fi.name));
                out.append(": ");
            }
            dump_node(out, fi.val, ind + 1);
            out.push(',');
            i += 1;
        }
        dump_nl(out, ind);
        out.push('}');
    }
}

recursive fn dump_decos(out: u8[>..]&, doff: u32, dlen: u32, ind: i64) {
    var i: u32 = 0;
    while i < dlen {
        let d = g_ast_decos[(doff + i) as i64];
        out.push('@');
        dump_type(out, d.type_id);
        if d.args_len > 0 {
            out.push('(');
            var j: u32 = 0;
            while j < d.args_len {
                if j > 0 { out.append(", "); }
                dump_node(out, g_ast_node_ids[(d.args_off + j) as i64], ind);
                j += 1;
            }
            out.push(')');
        }
        dump_nl(out, ind);
        i += 1;
    }
}

recursive fn dump_fields(out: u8[>..]&, foff: u32, flen: u32, ind: i64) {
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        dump_nl(out, ind + 1);
        dump_decos(out, f.decos_off, f.decos_len, ind + 1);
        if f.is_pad {
            out.append("pad");
            if f.pad_size >= 0 {
                out.push(' ');
                sh_append_i64(out, f.pad_size);
            }
        } else {
            if f.is_readonly { out.append("readonly "); }
            let sugar = f.is_const && f.type_id != NO_ID &&
                        (g_ast_types[f.type_id as i64].flags & TYF_CONST) != 0;
            if f.is_const { out.append(if sugar { "const " } else { "let " }); }
            out.append(ast_str(f.name));
            out.append(": ");
            dump_type_ex(out, f.type_id, sugar);
            if f.default_val != NO_ID {
                out.append(" = ");
                dump_node(out, f.default_val, ind + 1);
            }
        }
        out.push(',');
        i += 1;
    }
}

recursive fn dump_structlit(out: u8[>..]&, nid: u32, ind: i64) {
    let n = g_ast_nodes[nid as i64];
    let sd = g_ast_slits[n.b as i64];
    if sd.type_id != NO_ID && g_ast_types[sd.type_id as i64].kind == TY_STRUCT {
        let env = g_ast_structs[g_ast_types[sd.type_id as i64].sub as i64];
        if env.closure_fn != NO_ID {
            let cfn = g_ast_fns[env.closure_fn as i64];
            out.append("fn");
            if env.fields_len > 0 {
                out.push('[');
                var i: u32 = 0;
                while i < sd.inits_len {
                    if i > 0 { out.append(", "); }
                    let f = g_ast_fields[(env.fields_off + i) as i64];
                    out.append(ast_str(f.name));
                    out.append(": ");
                    dump_type(out, f.type_id);
                    let init_id = g_ast_inits[(sd.inits_off + i) as i64].val;
                    let init_n = g_ast_nodes[init_id as i64];
                    if !(init_n.kind == NK_IDENT && ast_span_eq(init_n.text, f.name)) {
                        out.append(" = ");
                        dump_node(out, init_id, ind);
                    }
                    i += 1;
                }
                out.push(']');
            }
            out.push('(');
            var i: u32 = 1;
            while i < cfn.params_len {
                if i > 1 { out.append(", "); }
                let pm = g_ast_params[(cfn.params_off + i) as i64];
                if pm.is_var { out.append("var "); }
                out.append(ast_str(pm.name));
                out.append(": ");
                dump_type(out, pm.type_id);
                i += 1;
            }
            out.push(')');
            if (cfn.flags & FNF_HAS_RETS) != 0 {
                out.append(" -> ");
                i = 0;
                while i < cfn.rets_len {
                    if i > 0 { out.append(", "); }
                    dump_type(out, g_ast_type_ids[(cfn.rets_off + i) as i64]);
                    i += 1;
                }
            }
            out.push(' ');
            dump_node(out, cfn.closure_body, ind);
            return;
        }
    }
    if sd.implicit_variant.len > 0 {
        out.push('.');
        out.append(ast_str(sd.implicit_variant));
    } else {
        dump_type(out, sd.type_id);
    }
    out.append(" { ");
    var i: u32 = 0;
    while i < sd.inits_len {
        if i > 0 { out.append(", "); }
        let fi = g_ast_inits[(sd.inits_off + i) as i64];
        if fi.name.len > 0 {
            out.append(ast_str(fi.name));
            out.append(": ");
        }
        dump_node(out, fi.val, ind);
        i += 1;
    }
    let defall = (n.flags & NF_FLAG0) != 0;
    if sd.spread != NO_ID {
        if sd.inits_len > 0 { out.append(", "); }
        out.append("..");
        dump_node(out, sd.spread, ind);
    } else if defall {
        out.append(if sd.inits_len == 0 { ".." } else { ", .." });
    }
    if sd.inits_len == 0 && !defall && sd.spread == NO_ID {
        out.push('}');
    } else {
        out.append(" }");
    }
}

recursive fn dump_call(out: u8[>..]&, nid: u32, ind: i64) {
    let n = g_ast_nodes[nid as i64];
    let cd = g_ast_calls[n.b as i64];
    if cd.async_block_fn != NO_ID {
        let afn = g_ast_fns[cd.async_block_fn as i64];
        out.append("async");
        if afn.rets_len > 0 {
            out.append(" -> ");
            dump_type(out, g_ast_type_ids[afn.rets_off as i64]);
        }
        out.push(' ');
        dump_node(out, afn.body, ind);
        return;
    }
    if (n.flags & NF_FLAG2) != 0 {
        out.append("await ");
        dump_operand(out, g_ast_node_ids[cd.args_off as i64], ind, false);
        return;
    }
    dump_operand(out, n.a, ind, true);
    if cd.tyargs_len > 0 {
        dump_type_args(out, cd.tyargs_off, cd.tyargs_len);
    }
    out.push('(');
    var i: u32 = 0;
    while i < cd.args_len {
        if i > 0 { out.append(", "); }
        if i < cd.argnames_len {
            let anm = g_ast_spans[(cd.argnames_off + i) as i64];
            if anm.len > 0 {
                out.append(ast_str(anm));
                out.append(": ");
            }
        }
        dump_node(out, g_ast_node_ids[(cd.args_off + i) as i64], ind);
        i += 1;
    }
    out.push(')');
    if cd.trailing != NO_ID {
        out.push(' ');
        dump_node(out, cd.trailing, ind);
    }
}

recursive fn dump_for(out: u8[>..]&, nid: u32, ind: i64) {
    let n = g_ast_nodes[nid as i64];
    let fd = g_ast_fors[n.b as i64];
    if (n.flags & NF_FLAG6) != 0 { out.append("par "); }
    out.append("for ");
    if (n.flags & NF_FLAG0) != 0 { out.push('&'); }
    out.append(ast_str(fd.var_name));
    if fd.var_type != NO_ID {
        out.append(": ");
        let has_ix = (g_ast_types[fd.var_type as i64].flags & TYF_HAS_IX) != 0;
        if has_ix { out.push('('); }
        dump_type(out, fd.var_type);
        if has_ix { out.push(')'); }
    }
    if fd.idx_name.len > 0 {
        out.append(", ");
        out.append(ast_str(fd.idx_name));
    }
    if fd.idx_type != NO_ID {
        out.append(": ");
        let has_ix = (g_ast_types[fd.idx_type as i64].flags & TYF_HAS_IX) != 0;
        if has_ix { out.push('('); }
        dump_type(out, fd.idx_type);
        if has_ix { out.push(')'); }
    }
    out.append(" in ");
    dump_operand(out, fd.iter, ind, false);
    var ii: u32 = 0;
    while ii < fd.invs_len {
        let ct = g_ast_contracts[(fd.invs_off + ii) as i64];
        out.append(" invariant ");
        if ct.name.len > 0 { out.append(ast_str(ct.name)); out.append(": "); }
        dump_operand(out, ct.expr, ind, false);
        ii += 1;
    }
    out.push(' ');
    dump_node(out, fd.body, ind);
}

recursive fn dump_constfor(out: u8[>..]&, nid: u32, ind: i64) {
    let n = g_ast_nodes[nid as i64];
    let cf = g_ast_cfs[n.b as i64];
    out.append("const for <");
    var i: u32 = 0;
    while i < cf.names_len {
        if i > 0 { out.append(", "); }
        out.append(ast_str(g_ast_spans[(cf.names_off + i) as i64]));
        i += 1;
    }
    out.append("> in ");
    if n.op == ES_CONSTANTS {
        out.push('[');
        i = 0;
        while i < cf.constants_len {
            if i > 0 { out.append(", "); }
            dump_node(out, g_ast_node_ids[(cf.constants_off + i) as i64], ind);
            i += 1;
        }
        out.push(']');
    } else {
        if n.op == ES_DECORATED { out.append("decorated<"); }
        else if n.op == ES_FIELDS { out.append("fields<"); }
        else if n.op == ES_VARIANTS { out.append("variants<"); }
        else { out.append("types<"); }
        i = 0;
        while i < cf.types_len {
            if i > 0 { out.append(", "); }
            dump_type(out, g_ast_type_ids[(cf.types_off + i) as i64]);
            i += 1;
        }
        if (n.flags & NF_FLAG1) != 0 {
            out.append(", namespace ");
            if cf.deco_ns.len == 0 { out.append("::"); }
            else { out.append(ast_str(cf.deco_ns)); }
        }
        out.push('>');
    }
    out.push(' ');
    dump_fragments(out, ind, cf.body, (n.flags & NF_FLAG0) != 0,
                   cf.arms_off, cf.arms_len, cf.inits_off, cf.inits_len);
}

recursive fn dump_vardecl(out: u8[>..]&, nid: u32, ind: i64) {
    let n = g_ast_nodes[nid as i64];
    let vdd = g_ast_vardecls[n.b as i64];
    if (n.flags & NF_FLAG6) != 0 { out.append("ghost "); }
    if n.op == RU_SLICES { out.append("reusable[] "); }
    else if n.op == RU_SLOTS { out.append("reusable "); }
    if (n.flags & NF_FLAG2) != 0 { out.append("const "); }
    else if (n.flags & NF_FLAG1) != 0 { out.append("var "); }
    else { out.append("let "); }
    if (n.flags & NF_FLAG3) != 0 && n.ns.len > 0 {
        out.append(ast_str(n.ns));
        out.append("::");
    }
    if vdd.destruct_len > 0 {
        out.append("{ ");
        var i: u32 = 0;
        while i < vdd.names_len {
            if i > 0 { out.append(", "); }
            let fnm = g_ast_spans[(vdd.destruct_off + i) as i64];
            let lnm = g_ast_spans[(vdd.names_off + i) as i64];
            out.append(ast_str(fnm));
            if !ast_span_eq(fnm, lnm) {
                out.append(": ");
                out.append(ast_str(lnm));
            }
            i += 1;
        }
        out.append(" }");
    } else {
        var i: u32 = 0;
        while i < vdd.names_len {
            if i > 0 { out.append(", "); }
            out.append(ast_str(g_ast_spans[(vdd.names_off + i) as i64]));
            i += 1;
        }
    }
    if vdd.type_id != NO_ID {
        out.append(": ");
        dump_type(out, vdd.type_id);
    }
    let byref = (n.flags & NF_FLAG0) != 0;
    var i: u32 = 0;
    while i < vdd.inits_len {
        if i > 0 { out.append(", "); }
        else { out.append(if byref { " .= " } else { " = " }); }
        dump_node(out, g_ast_node_ids[(vdd.inits_off + i) as i64], ind);
        i += 1;
    }
}

recursive fn dump_fndecl(out: u8[>..]&, fn_id: u32, ind: i64) {
    let sf = g_ast_fns[fn_id as i64];
    dump_decos(out, sf.decos_off, sf.decos_len, ind);
    if (sf.flags & FNF_DEPRECATED) != 0 {
        out.append("deprecated ");
        if sf.dep_msg.len > 0 {
            dump_escape_str(out, ast_str(sf.dep_msg), '"');
            out.push(' ');
        }
    }
    if (sf.flags & FNF_EXPORT) != 0 {
        out.append("export ");
        if (sf.flags2 & FNF2_EXPORT_RAW) != 0 { out.append("raw "); }
        if sf.cname.len > 0 && !ast_span_eq(sf.cname, sf.name) {
            dump_escape_str(out, ast_str(sf.cname), '"');
            out.push(' ');
        }
    }
    if (sf.flags & FNF_EXTERN) != 0 && sf.dylib.len == 0 {
        out.append("extern ");
        if (sf.flags2 & FNF2_EXTERN_PTR) != 0 { out.append("ptr "); }
    }
    if (sf.flags & FNF_MAY_ABORT) != 0 { out.append("may_abort "); }
    if (sf.flags & FNF_TOTAL) != 0 && (sf.flags & FNF_INHERIT_TOT) == 0 {
        out.append("total ");
    } else if (sf.flags & FNF_ABORTFREE) != 0 && (sf.flags & FNF_INHERIT_AF) == 0 {
        out.append("abortfree ");
    }
    if (sf.flags & FNF_CHECKFREE) != 0 && (sf.flags & FNF_INHERIT_CF) == 0 {
        out.append("checkfree ");
    }
    if (sf.flags & FNF_NOWRAP) != 0 { out.append("nowrap "); }
    if (sf.flags2 & FNF2_BROADCAST) != 0 { out.append("broadcast "); }
    if (sf.flags2 & FNF2_OPAQUE) != 0 { out.append("opaque "); }
    if (sf.flags2 & FNF2_PROOF) != 0 { out.append("proof "); }
    else if (sf.flags & FNF_SPEC) != 0 { out.append("spec "); }
    else if (sf.flags & FNF_PURE) != 0 { out.append("pure "); }
    if (sf.flags & FNF_SIMD) != 0 { out.append("simd "); }
    if (sf.flags & FNF_INLINE) != 0 { out.append("inline "); }
    if (sf.flags & FNF_REC) != 0 { out.append("recursive "); }
    if (sf.flags & FNF_ASYNC) != 0 { out.append("async "); }
    out.append(if (sf.flags & FNF_THREAD) != 0 { "thread_fn " } else { "fn " });
    if (sf.flags & FNF_NESTED) != 0 { out.append(ast_str(sf.name)); }
    else { out.append(ast_str(sf.qname)); }
    dump_generics(out, sf.generics_off, sf.generics_len);
    out.push('(');
    var i: u32 = 0;
    while i < sf.params_len {
        if i > 0 { out.append(", "); }
        let pm = g_ast_params[(sf.params_off + i) as i64];
        if pm.borrows { out.append("borrow "); }
        if pm.is_var { out.append("var "); }
        out.append(ast_str(pm.name));
        if pm.type_id != NO_ID {
            out.append(": ");
            dump_type(out, pm.type_id);
        }
        if pm.default_val != NO_ID {
            out.append(" = ");
            dump_node(out, pm.default_val, ind);
        }
        i += 1;
    }
    out.push(')');
    if (sf.flags & FNF_HAS_RETS) != 0 {
        out.append(" -> ");
        i = 0;
        while i < sf.rets_len {
            if i > 0 { out.append(", "); }
            dump_type(out, g_ast_type_ids[(sf.rets_off + i) as i64]);
            i += 1;
        }
    }
    if (sf.flags & FNF_EXTERN) != 0 {
        if sf.cname.len > 0 && !ast_span_eq(sf.cname, sf.name) {
            out.append(" = ");
            dump_escape_str(out, ast_str(sf.cname), '"');
        }
        out.push(';');
        return;
    }
    var ci: u32 = 0;
    while ci < sf.contracts_len {
        let ct = g_ast_contracts[(sf.contracts_off + ci) as i64];
        out.append(if ct.is_ensures { " ensures " } else { " requires " });
        if ct.name.len > 0 {
            out.append(ast_str(ct.name));
            out.append(": ");
        }
        dump_node(out, ct.expr, ind);
        ci += 1;
    }
    if sf.decreases != NO_ID {
        out.append(" decreases ");
        dump_node(out, sf.decreases, ind);
    }
    out.push(' ');
    dump_node(out, sf.body, ind);
}

recursive fn dump_structdecl(out: u8[>..]&, st_id: u32, ind: i64) {
    let st = g_ast_structs[st_id as i64];
    dump_decos(out, st.decos_off, st.decos_len, ind);
    if st.deco_target != DT_NONE {
        out.append("decorator ");
        out.append(ast_str(st.qname));
        out.push('(');
        var i: u32 = 0;
        while i < st.fields_len {
            if i > 0 { out.append(", "); }
            let f = g_ast_fields[(st.fields_off + i) as i64];
            out.append(ast_str(f.name));
            out.append(": ");
            dump_type(out, f.type_id);
            i += 1;
        }
        out.append(") on ");
        if st.deco_sig != NO_ID {
            if st.deco_target == DT_ASYNC_FN { out.append("async "); }
            dump_type(out, st.deco_sig);
        } else {
            out.append(ast_deco_target_name(st.deco_target));
        }
        if st.deco_wrapper != NO_ID {
            out.append(" {");
            dump_nl(out, ind + 1);
            out.append("wrap ");
            dump_node(out, g_ast_fns[st.deco_wrapper as i64].body, ind + 1);
            dump_nl(out, ind);
            out.push('}');
        } else {
            out.push(';');
        }
        return;
    }
    if st.is_readonly { out.append("readonly "); }
    if st.is_root { out.append("root "); }
    out.append("struct ");
    out.append(ast_str(st.qname));
    dump_generics(out, st.generics_off, st.generics_len);
    out.append(" {");
    dump_fields(out, st.fields_off, st.fields_len, ind);
    var ii: u32 = 0;
    while ii < st.invs_len {
        let iv = g_ast_contracts[(st.invs_off + ii) as i64];
        dump_nl(out, ind + 1);
        out.append("invariant ");
        if iv.name.len > 0 {
            out.append(ast_str(iv.name));
            out.append(": ");
        }
        dump_node(out, iv.expr, ind + 1);
        out.push(',');
        ii += 1;
    }
    dump_nl(out, ind);
    out.push('}');
}

recursive fn dump_enumdecl(out: u8[>..]&, en_id: u32, ind: i64) {
    let en = g_ast_enums[en_id as i64];
    dump_decos(out, en.decos_off, en.decos_len, ind);
    out.append("enum ");
    out.append(ast_str(en.qname));
    dump_generics(out, en.generics_off, en.generics_len);
    out.append(" {");
    var i: u32 = 0;
    while i < en.vars_len {
        let v = g_ast_variants[(en.vars_off + i) as i64];
        dump_nl(out, ind + 1);
        out.append(ast_str(v.name));
        if v.has_payload {
            out.append(" {");
            dump_fields(out, v.fields_off, v.fields_len, ind + 1);
            dump_nl(out, ind + 1);
            out.push('}');
        }
        out.push(',');
        i += 1;
    }
    dump_nl(out, ind);
    out.push('}');
}

recursive fn dump_funval(out: u8[>..]&, nid: u32, ind: i64) {
    let n = g_ast_nodes[nid as i64];
    let fv = g_ast_funvals[n.b as i64];
    out.push('{');
    if (n.flags & NF_FLAG0) != 0 {
        var i: u32 = 0;
        while i < fv.params_len {
            out.append(if i > 0 { ", " } else { " " });
            let pm = g_ast_params[(fv.params_off + i) as i64];
            if pm.is_var { out.append("var "); }
            out.append(ast_str(pm.name));
            if pm.type_id != NO_ID {
                out.append(": ");
                dump_type(out, pm.type_id);
            }
            i += 1;
        }
        out.append(" =>");
    }
    dump_block_body(out, fv.body, ind);
}

recursive fn dump_block_node(out: u8[>..]&, nid: u32, ind: i64) {
    let mvd = dump_multi_assign_vd(nid);
    if mvd != NO_ID {
        let n = g_ast_nodes[nid as i64];
        var i: u32 = 1;
        while i < n.b {
            if i > 1 { out.append(", "); }
            let an = g_ast_nodes[g_ast_node_ids[(n.a + i) as i64] as i64];
            dump_node(out, an.a, ind);
            i += 1;
        }
        out.append(" = ");
        let vdd = g_ast_vardecls[g_ast_nodes[mvd as i64].b as i64];
        dump_node(out, g_ast_node_ids[vdd.inits_off as i64], ind);
        return;
    }
    let uvd, ubody = dump_using_anon_of(nid);
    if uvd != NO_ID {
        let vdd = g_ast_vardecls[g_ast_nodes[uvd as i64].b as i64];
        out.append("using (");
        dump_node(out, g_ast_node_ids[vdd.inits_off as i64], ind);
        out.append(") ");
        dump_node(out, ubody, ind);
        return;
    }
    if (g_ast_nodes[nid as i64].flags & NF_FLAG6) != 0 { out.append("ghost "); }
    out.push('{');
    dump_block_body(out, nid, ind);
}

recursive fn dump_node(out: u8[>..]&, nid: u32, ind: i64) {
    if nid == NO_ID { return; }
    let k = g_ast_nodes[nid as i64].kind;
    if k == NK_BLOCK { dump_block_node(out, nid, ind); return; }
    if k == NK_INLINEBLOCK {
        let ibn = g_ast_nodes[nid as i64];
        out.append("inline ");
        if ibn.a < g_ast_fns.len { out.append(ast_str(g_ast_fns[ibn.a as i64].qname)); }
        out.push('#');
        sh_append_i64(out, ibn.b);
        out.push(' ');
        if ibn.c != NO_ID { dump_node(out, ibn.c, ind); }
        return;
    }
    if k == NK_CALL { dump_call(out, nid, ind); return; }
    if k == NK_VARDECL { dump_vardecl(out, nid, ind); return; }
    if k == NK_STRUCTLIT { dump_structlit(out, nid, ind); return; }
    if k == NK_FNDECL { dump_fndecl(out, g_ast_nodes[nid as i64].a, ind); return; }
    if k == NK_STRUCTDECL { dump_structdecl(out, g_ast_nodes[nid as i64].a, ind); return; }
    if k == NK_ENUMDECL { dump_enumdecl(out, g_ast_nodes[nid as i64].a, ind); return; }
    if k == NK_FORLOOP { dump_for(out, nid, ind); return; }
    if k == NK_CONSTFOR { dump_constfor(out, nid, ind); return; }
    if k == NK_FUNVAL { dump_funval(out, nid, ind); return; }

    let n = g_ast_nodes[nid as i64];
    if k == NK_INTLIT {
        if n.text.len > 0 {
            out.append(ast_str(n.text));
        } else if (n.flags & NF_FLAG0) != 0 {
            sh_append_u64(out, g_ast_i64s[n.a as i64] as! u64);
        } else {
            sh_append_i64(out, g_ast_i64s[n.a as i64]);
        }
        return;
    }
    if k == NK_FLTLIT { out.append(ast_str(n.text)); return; }
    if k == NK_BOOLLIT { out.append(if (n.flags & NF_FLAG0) != 0 { "true" } else { "false" }); return; }
    if k == NK_STRLIT { dump_escape_str(out, ast_str(n.text), '"'); return; }
    if k == NK_IDENT { out.append(ast_str(n.text)); return; }
    if k == NK_NULLLIT { out.append("null"); return; }
    if k == NK_SELFREF { out.append("self"); return; }
    if k == NK_CONTINUE { out.append("continue"); return; }

    if k == NK_ARRAYLIT {
        out.push('[');
        if (n.flags & NF_FLAG1) != 0 {
            out.append("..");
            dump_node(out, n.c, ind);
        } else if (n.flags & NF_FLAG0) != 0 {
            dump_node(out, n.a, ind);
            out.append("; ");
            dump_node(out, n.b, ind);
        } else {
            var i: u32 = 0;
            while i < n.b {
                if i > 0 { out.append(", "); }
                dump_node(out, g_ast_node_ids[(n.a + i) as i64], ind);
                i += 1;
            }
        }
        out.push(']');
        return;
    }
    if k == NK_UNARY {
        out.append(tok_name(n.op));
        dump_operand(out, n.a, ind, true);
        return;
    }
    if k == NK_BINARY {
        out.push('(');
        dump_operand(out, n.a, ind, false);
        out.push(' ');
        out.append(tok_name(n.op));
        out.push(' ');
        dump_operand(out, n.b, ind, false);
        out.push(')');
        return;
    }
    if k == NK_DOT {
        if n.c != NO_ID { dump_type(out, n.c); }
        else if n.a != NO_ID { dump_operand(out, n.a, ind, true); }
        out.append(if (n.flags & NF_FLAG0) != 0 { "?." } else { "." });
        out.append(ast_str(n.text));
        return;
    }
    if k == NK_INDEX {
        dump_operand(out, n.a, ind, true);
        out.push('[');
        dump_node(out, n.b, ind);
        out.push(']');
        return;
    }
    if k == NK_SLICEEXPR {
        dump_operand(out, n.a, ind, true);
        out.push('[');
        if n.b != NO_ID {
            if (n.flags & NF_FLAG0) != 0 { out.push('^'); }
            dump_node(out, n.b, ind);
        }
        out.append("..");
        if n.c != NO_ID {
            if (n.flags & NF_FLAG1) != 0 { out.push('^'); }
            dump_node(out, n.c, ind);
        }
        out.push(']');
        return;
    }
    if k == NK_ASCAST {
        out.push('(');
        dump_operand(out, n.a, ind, true);
        out.append(if (n.flags & NF_FLAG0) != 0 { " as! " } else { " as " });
        dump_type(out, n.b);
        out.push(')');
        return;
    }
    if k == NK_RANGEEXPR {
        dump_operand(out, n.a, ind, false);
        out.append("..");
        dump_operand(out, n.b, ind, false);
        return;
    }
    if k == NK_QUANT {
        out.append(if (n.flags & NF_FLAG0) != 0 { "exists(" } else { "forall(" });
        out.append(ast_str(n.text));
        out.append(" in ");
        dump_operand(out, n.a, ind, false);
        out.append("..");
        dump_operand(out, n.b, ind, false);
        out.append(") ");
        dump_operand(out, n.c, ind, false);
        return;
    }
    if k == NK_PROVE_BY {
        out.append("prove(");
        dump_operand(out, n.a, ind, false);
        if (n.flags & NF_FLAG0) != 0 {
            out.append(") by(compute)");
        } else if (n.flags & NF_FLAG1) != 0 {
            out.append(") by(bit_vector)");
        } else {
            out.append(") by ");
            dump_node(out, n.b, ind);
        }
        return;
    }
    if k == NK_REVEAL {
        out.append("reveal(");
        dump_operand(out, n.a, ind, false);
        out.push(')');
        return;
    }
    if k == NK_BROADCAST_USE {
        out.append("broadcast use ");
        dump_operand(out, n.a, ind, false);
        return;
    }
    if k == NK_TRY_PROP {
        dump_operand(out, n.a, ind, false);
        out.push('?');
        return;
    }
    if k == NK_FAIL {
        out.append("fail ");
        dump_node(out, n.a, ind);
        return;
    }
    if k == NK_CATCH {
        dump_operand(out, n.a, ind, false);
        out.append(" catch ");
        if n.text.len > 0 {
            out.push('|');
            out.append(ast_str(n.text));
            out.append("| ");
        }
        dump_node(out, n.b, ind);
        return;
    }
    if k == NK_PROVIDE {
        out.append("provide { ");
        let wb = g_ast_nodes[n.a as i64];
        var emitted: u32 = 0;
        var first = true;
        if wb.kind == NK_BLOCK {
            var si: u32 = 0;
            while si < wb.b {
                let sn = g_ast_nodes[g_ast_node_ids[(wb.a + si) as i64] as i64];
                if sn.kind == NK_VARDECL {
                    let vd = g_ast_vardecls[sn.b as i64];
                    if vd.names_len == 1 && vd.inits_len == 1 {
                        let cn = ast_str(g_ast_spans[vd.names_off as i64]);
                        emitted = emitted | ast_cap_bit_of_name(cn);
                        if !first { out.append(", "); }
                        first = false;
                        out.append(cn);
                        out.append(" = ");
                        dump_node(out, g_ast_node_ids[vd.inits_off as i64], ind);
                    }
                }
                si += 1;
            }
        }
        let rem = n.flags & ~emitted;
        if rem != 0 {
            if !first { out.append(", "); }
            ast_append_caps_csv(out, rem);
        }
        out.append(" } ");
        if wb.kind == NK_BLOCK && wb.c != NO_ID {
            dump_node(out, wb.c, ind);
        } else {
            dump_node(out, n.a, ind);
        }
        return;
    }
    if k == NK_IFEXPR {
        out.append("if ");
        dump_operand(out, n.a, ind, false);
        out.push(' ');
        dump_node(out, n.b, ind);
        if n.c != NO_ID {
            out.append(" else ");
            dump_node(out, n.c, ind);
        }
        return;
    }
    if k == NK_MATCHEXPR {
        out.append("match ");
        dump_operand(out, n.a, ind, false);
        out.append(" {");
        dump_arms(out, n.b, n.c, ind);
        out.push('}');
        return;
    }
    if k == NK_EARLYBLOCK { out.append("block "); dump_node(out, n.a, ind); return; }
    if k == NK_WHILE {
        out.append("while ");
        dump_operand(out, n.a, ind, false);
        let ioff, ilen = ast_while_invs(nid);
        var ii: u32 = 0;
        while ii < ilen {
            let ct = g_ast_contracts[(ioff + ii) as i64];
            out.append(" invariant ");
            if ct.name.len > 0 { out.append(ast_str(ct.name)); out.append(": "); }
            dump_operand(out, ct.expr, ind, false);
            ii += 1;
        }
        if n.c != NO_ID {
            out.append(" decreases ");
            dump_operand(out, n.c, ind, false);
        }
        out.push(' ');
        dump_node(out, n.b, ind);
        return;
    }
    if k == NK_LOOPEXPR { out.append("loop "); dump_node(out, n.a, ind); return; }
    if k == NK_CONSTIF {
        let armfrags = (n.flags & NF_FLAG0) != 0;
        var i: u32 = 0;
        while i < n.b {
            let br = g_ast_cibr[(n.a + i) as i64];
            if i > 0 { out.append(" else "); }
            if br.cond != NO_ID {
                out.append("const if ");
                dump_operand(out, br.cond, ind, false);
                out.push(' ');
            }
            dump_fragments(out, ind, br.body, armfrags,
                           br.arms_off, br.arms_len, br.inits_off, br.inits_len);
            i += 1;
        }
        return;
    }
    if k == NK_CONSTQUERY {
        if n.op == Q_SAME {
            out.append("same<");
            dump_type(out, n.a);
            out.append(", ");
            dump_type(out, n.b);
        } else {
            out.append("has_default<");
            out.append(ast_str(n.text));
        }
        out.push('>');
        return;
    }
    if k == NK_RETURN {
        out.append("return");
        var i: u32 = 0;
        while i < n.b {
            out.append(if i > 0 { ", " } else { " " });
            dump_node(out, g_ast_node_ids[(n.a + i) as i64], ind);
            i += 1;
        }
        if n.text.len > 0 {
            out.append(" from ");
            out.append(ast_str(n.text));
        }
        return;
    }
    if k == NK_BREAK {
        out.append("break");
        if n.a != NO_ID {
            out.push(' ');
            let vn = g_ast_nodes[n.a as i64];
            let parens = vn.kind == NK_RETURN && !(vn.b == 0 && vn.text.len == 0);
            if parens { out.push('('); }
            dump_node(out, n.a, ind);
            if parens { out.push(')'); }
        }
        return;
    }
    if k == NK_DEFER {
        out.append(if (n.flags & NF_FLAG0) != 0 { "errdefer " } else { "defer " });
        let db = g_ast_nodes[n.a as i64];
        if db.b == 1 && db.c == NO_ID {
            let s0 = g_ast_node_ids[db.a as i64];
            if g_ast_nodes[s0 as i64].kind != NK_BLOCK {
                dump_node(out, s0, ind);
                return;
            }
        }
        dump_node(out, n.a, ind);
        return;
    }
    if k == NK_ASSIGN {
        dump_node(out, n.a, ind);
        out.push(' ');
        out.append(tok_name(n.op));
        out.push(' ');
        dump_node(out, n.b, ind);
        return;
    }
    if k == NK_INCDEC {
        dump_node(out, n.a, ind);
        out.append(tok_name(n.op));
        return;
    }
    if k == NK_ALIASDECL {
        let al = g_ast_aliases[n.a as i64];
        out.append("type ");
        out.append(ast_str(al.qname));
        out.append(" = ");
        dump_type(out, al.type_id);
        out.push(';');
    }
}

// Qualifies decorator references when dumping a single file that declared them
// inside a namespace (matching src/dump.h DecoratorDumpScope).
fn dump_find_type_ns(name: AstSpan, pref_ns: AstSpan) -> bool, AstSpan {
    if pref_ns.len > 0 && ast_has_type_name(pref_ns, name) { return true, pref_ns; }
    if ast_has_type_name(AstSpan {}, name) { return true, AstSpan {}; }
    return false, AstSpan {};
}

fn dump_find_global_ns(name: AstSpan, pref_ns: AstSpan) -> bool, AstSpan {
    if pref_ns.len > 0 && ast_has_global_name(pref_ns, name) { return true, pref_ns; }
    if ast_has_global_name(AstSpan {}, name) { return true, AstSpan {}; }
    return false, AstSpan {};
}

fn dump_qualify_deco_type(tid: u32) {
    if tid == NO_ID { return; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_UNRESOLVED || ast_span_contains_cc(t.name) { return; }
    let ok, ns = dump_find_type_ns(t.name, t.ns);
    if ok && ns.len > 0 {
        g_ast_types[tid as i64].name = ast_qname(ns, t.name);
    }
}

recursive fn dump_qualify_deco_expr(nid: u32) {
    if nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT && !ast_span_contains_cc(n.text) {
        let ok, ns = dump_find_global_ns(n.text, n.ns);
        if ok && ns.len > 0 {
            g_ast_nodes[nid as i64].text = ast_qname(ns, n.text);
        }
        return;
    }
    if k == NK_ASCAST {
        dump_qualify_deco_type(n.b);
        dump_qualify_deco_expr(n.a);
        return;
    }
    if k == NK_UNARY || k == NK_DOT { dump_qualify_deco_expr(n.a); return; }
    if k == NK_BINARY || k == NK_INDEX { dump_qualify_deco_expr(n.a); dump_qualify_deco_expr(n.b); return; }
    if k == NK_CALL {
        dump_qualify_deco_expr(n.a);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            dump_qualify_deco_expr(g_ast_node_ids[(cd.args_off + i) as i64]);
            i += 1;
        }
    }
}

fn dump_prepare_decos(doff: u32, dlen: u32) {
    var i: u32 = 0;
    while i < dlen {
        let d = g_ast_decos[(doff + i) as i64];
        dump_qualify_deco_type(d.type_id);
        var j: u32 = 0;
        while j < d.args_len {
            dump_qualify_deco_expr(g_ast_node_ids[(d.args_off + j) as i64]);
            j += 1;
        }
        i += 1;
    }
}

fn comp_dump_ast(out: u8[>..]&) {
    var openlib = AstSpan {};
    var i: i64 = 0;
    while i < g_ast_topdecls.len {
        let d = g_ast_topdecls[i];
        let dn = g_ast_nodes[d as i64];
        var lib = AstSpan {};
        if dn.kind == NK_FNDECL {
            lib = g_ast_fns[dn.a as i64].dylib;
        }
        if openlib.len > 0 && !ast_span_eq(lib, openlib) {
            out.append("}\n");
            openlib = AstSpan {};
        }
        if lib.len > 0 && openlib.len == 0 {
            out.append("extern ");
            dump_escape_str(out, ast_str(lib), '"');
            out.append(" {\n");
            openlib = lib;
        }
        if openlib.len > 0 { out.append("    "); }

        if dn.kind == NK_FNDECL {
            let sf = g_ast_fns[dn.a as i64];
            dump_prepare_decos(sf.decos_off, sf.decos_len);
        } else if dn.kind == NK_STRUCTDECL {
            let st = g_ast_structs[dn.a as i64];
            dump_prepare_decos(st.decos_off, st.decos_len);
        } else if dn.kind == NK_ENUMDECL {
            let en = g_ast_enums[dn.a as i64];
            dump_prepare_decos(en.decos_off, en.decos_len);
        }

        dump_node(out, d, 0);
        if dn.kind != NK_FNDECL && dn.kind != NK_STRUCTDECL && dn.kind != NK_ENUMDECL &&
           dn.kind != NK_ALIASDECL && !dump_ends_in_block(d) {
            out.push(';');
        }
        out.push('\n');
        i += 1;
    }
    if openlib.len > 0 { out.append("}\n"); }
}

fn dump_doc_entry(out: u8[>..]&, prefix: const u8[:], owner: const u8[:], dot_member: const u8[:], doc: const u8[:]) {
    if doc.len == 0 { return; }
    out.append(prefix);
    out.append(owner);
    if dot_member.len > 0 {
        out.push('.');
        out.append(dot_member);
    }
    out.push('\n');
    var pos: i64 = 0;
    while pos <= doc.len {
        var end = sh_find_byte(doc, pos, '\n');
        if end < 0 { end = doc.len; }
        var lend = end;
        if lend > pos && doc[lend - 1] == '\r' { lend -= 1; }
        var first = pos;
        while first < lend && (doc[first] == ' ' || doc[first] == '\t') { first += 1; }
        out.append("    ");
        if first < lend { out.append(doc[first..lend]); }
        out.push('\n');
        pos = end + 1;
    }
}

fn comp_dump_docs(out: u8[>..]&) {
    var i: i64 = 0;
    while i < g_ast_topdecls.len {
        let d = g_ast_topdecls[i];
        let dn = g_ast_nodes[d as i64];
        if dn.kind == NK_FNDECL {
            let sf = g_ast_fns[dn.a as i64];
            dump_doc_entry(out, "fn ", ast_str(sf.qname), "", ast_str(sf.doc));
        } else if dn.kind == NK_STRUCTDECL {
            let st = g_ast_structs[dn.a as i64];
            let pfx = if st.deco_target != DT_NONE { "decorator " } else { "struct " };
            dump_doc_entry(out, pfx, ast_str(st.qname), "", ast_str(st.doc));
            var fi: u32 = 0;
            while fi < st.fields_len {
                let f = g_ast_fields[(st.fields_off + fi) as i64];
                if !f.is_pad {
                    dump_doc_entry(out, "field ", ast_str(st.qname), ast_str(f.name), ast_str(f.doc));
                }
                fi += 1;
            }
        } else if dn.kind == NK_ENUMDECL {
            let en = g_ast_enums[dn.a as i64];
            dump_doc_entry(out, "enum ", ast_str(en.qname), "", ast_str(en.doc));
            var vi: u32 = 0;
            while vi < en.vars_len {
                let v = g_ast_variants[(en.vars_off + vi) as i64];
                dump_doc_entry(out, "variant ", ast_str(en.qname), ast_str(v.name), ast_str(v.doc));
                var fi: u32 = 0;
                while fi < v.fields_len {
                    let f = g_ast_fields[(v.fields_off + fi) as i64];
                    if !f.is_pad {
                        var owner_buf: u8[>..] = [];
                        owner_buf.append(ast_str(en.qname));
                        owner_buf.push('.');
                        owner_buf.append(ast_str(v.name));
                        dump_doc_entry(out, "field ", owner_buf[..], ast_str(f.name), ast_str(f.doc));
                    }
                    fi += 1;
                }
                vi += 1;
            }
        } else if dn.kind == NK_ALIASDECL {
            let al = g_ast_aliases[dn.a as i64];
            dump_doc_entry(out, "type ", ast_str(al.qname), "", ast_str(al.doc));
        } else if dn.kind == NK_VARDECL && (dn.flags & NF_FLAG3) != 0 {
            let vdd = g_ast_vardecls[dn.b as i64];
            let pfx = if (dn.flags & NF_FLAG2) != 0 { "const " }
                      else if (dn.flags & NF_FLAG1) != 0 { "var " }
                      else { "let " };
            let qn = ast_qname(dn.ns, g_ast_spans[vdd.names_off as i64]);
            dump_doc_entry(out, pfx, ast_str(qn), "", ast_str(vdd.doc));
        }
        i += 1;
    }
}

fn comp_format_diags(filename: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < g_ast_diags.len {
        let d = g_ast_diags[i];
        out.append(filename);
        out.push(':');
        sh_append_i64(out, d.line);
        out.append(if d.is_warn { ": warning: " } else { ": error: " });
        out.append(ast_str(d.msg));
        out.push('\n');
        i += 1;
    }
}
