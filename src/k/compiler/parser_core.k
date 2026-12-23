// Pure-K self-hosted compiler frontend — parser state, O(1) flat-stream
// lookahead/backtracking, contextual keyword probes, error formatting, and
// statement/declaration recovery (matching src/parser.h).

import strutil;
import .token;
import .lexer;
import .ast;

var g_err_buf: u8[>..<] = [];

struct ParseState {
    pos:               i64     = 0,
    shr_half:          bool    = false,
    fileidx:           i32     = 0,
    record_roles:      bool    = false,
    no_struct_lit:     bool    = false,
    constcond:         bool    = false,
    stmt_level:        bool    = false,
    stmt_ended:        bool    = false,
    forbindtype:       bool    = false,
    declseen:          bool    = false,
    has_top_stmt:      bool    = false,
    eoferror:          bool    = false,
    tentative:         i32     = 0,
    depth:             i32     = 0,
    curfn:             u32     = NO_ID,
    top_main:          u32     = NO_ID,
    cur_top_block:     u32     = NO_ID,
    top_root_blk:      u32     = NO_ID,
    pendingdot:        u32     = NO_ID,
    using_anon_seq:    i64     = 0,
    default_fn_flags:  u32     = 0,
    default_has_needs: bool    = false,
    default_caps_mask: u32     = 0,
    filens:            AstSpan = AstSpan {},
    curns:             AstSpan = AstSpan {},
    // Zero-exception error state
    failed:       bool    = false,
    err_msg:      AstSpan = AstSpan {},
    err_line:     u32     = 0,
    err_col:      u32     = 0,
    err_end_line: u32     = 0,
    err_end_col:  u32     = 0,
}

fn ps_tok(p: const ParseState&) -> Tok {
    return g_toks[p.pos];
}

fn ps_depth_enter(p: ParseState&, src: const u8[:]) -> bool {
    if p.depth >= 12288 {
        if p.tentative > 0 { p.failed = true; }
        else { ps_fail(p, src, "nesting depth exceeds limit"); }
        return false;
    }
    p.depth += 1;
    true
}

fn ps_kind(p: const ParseState&) -> u8 {
    if p.shr_half { return TK_GT; }
    return g_toks[p.pos].kind;
}

fn ps_tok_at(idx: i64) -> Tok {
    if idx < g_toks.len { return g_toks[idx]; }
    return g_toks[g_toks.len - 1];
}

fn ps_peek_kind(p: const ParseState&, offset: i64) -> u8 {
    if p.shr_half && offset == 0 { return TK_GT; }
    let idx = p.pos + offset;
    if idx >= g_toks.len { return TK_EOF; }
    let k = g_toks[idx].kind;
    if k == TK_ERROR { return TK_EOF; }
    return k;
}

fn ps_raw(p: const ParseState&, src: const u8[:]) -> const u8[:] {
    let off = g_toks[p.pos].off;
    if p.shr_half {
        return src[(off + 1)..(off + 2)];
    }
    let len = g_toks[p.pos].len;
    if len == 0 { return ""; }
    return src[off..(off + len)];
}

fn ps_raw_at(idx: i64, src: const u8[:]) -> const u8[:] {
    let i = if idx < g_toks.len { idx } else { g_toks.len - 1 };
    let len = g_toks[i].len;
    if len == 0 { return ""; }
    let off = g_toks[i].off;
    return src[off..(off + len)];
}

fn ps_cur_off(p: const ParseState&) -> u32 {
    let off = g_toks[p.pos].off;
    if p.shr_half { return off + 1; }
    return off;
}

fn ps_cur_line_col(p: const ParseState&) -> u32, u32 {
    let ln = g_toks[p.pos].line;
    let col = (g_toks[p.pos].off - g_toks[p.pos].line_off) + 1 + (if p.shr_half { 1 as u32 } else { 0 as u32 });
    return ln, col;
}

fn ps_prev_end(p: const ParseState&) -> u32, u32 {
    if p.shr_half {
        return g_toks[p.pos].line, (g_toks[p.pos].off - g_toks[p.pos].line_off) + 2;
    }
    if p.pos <= 0 { return 1, 1; }
    let idx = p.pos - 1;
    if (g_toks[idx].flags & TF_MULTILINE) != 0 {
        let m = g_lex_str_meta[g_toks[idx].aux];
        let end_off = g_toks[idx].off + g_toks[idx].len;
        return m.end_line, (end_off - m.end_line_off) + 1;
    }
    return g_toks[idx].line, (g_toks[idx].off + g_toks[idx].len - g_toks[idx].line_off) + 1;
}

fn ps_depth_before(p: const ParseState&) -> i32 {
    var d = g_toks[p.pos].curlies;
    let k = g_toks[p.pos].kind;
    if k == TK_LCURLY { d -= 1; }
    else if k == TK_RCURLY { d += 1; }
    return d;
}

fn ps_role(p: ParseState&, r: u16) {
    if !p.record_roles { return; }
    g_ast_roles.push(TokRoleRec { off: g_toks[p.pos].off, role: r });
}

fn ps_role_at(p: ParseState&, off: u32, r: u16) {
    if !p.record_roles { return; }
    g_ast_roles.push(TokRoleRec { off: off, role: r });
}

fn ps_drop_roles(p: ParseState&, mark: i64) {
    if !p.record_roles { return; }
    if g_ast_roles.len > mark { g_ast_roles.pop_n(g_ast_roles.len - mark); }
}

fn ps_fail_at(p: ParseState&, src: const u8[:], msg: const u8[:], line: u32, line_off: u32, caret: u32, tok_off: u32, tok_len: u32) {
    if p.failed { return; }
    p.failed = true;
    if p.tentative > 0 { return; }
    p.err_msg = ast_text_add(msg);
    p.err_line = line;
    p.err_col = 0;
    p.err_end_line = 0;
    p.err_end_col = 0;
    let n = src.len;
    var lend = line_off as i64;
    while lend < n && src[lend] != '\n' && src[lend] != '\r' { lend += 1; }
    let cpos = caret as i64;
    if cpos >= line_off && cpos <= lend {
        let col = (cpos - line_off) + 1;
        var span_len: i64 = 0;
        if caret == tok_off && tok_len > 0 {
            let te = (tok_off + tok_len) as i64;
            var has_nl = false;
            var k = tok_off as i64;
            while k < te && k < n {
                if src[k] == '\n' { has_nl = true; break; }
                k += 1;
            }
            if !has_nl { span_len = tok_len; }
        }
        if span_len < 1 { span_len = 1; }
        p.err_col = col as u32;
        p.err_end_line = line;
        p.err_end_col = (col + span_len) as u32;
    }
}

fn ps_fail(p: ParseState&, src: const u8[:], msg: const u8[:]) {
    if p.failed { return; }
    let t = ps_tok(p);
    if t.kind == TK_ERROR {
        let le = g_lex_errs[t.aux as i64];
        let lmsg = g_lex_strs[(le.msg_off as i64)..((le.msg_off + le.msg_len) as i64)];
        ps_fail_at(p, src, lmsg, le.line, le.line_off, le.caret, le.tok_off, le.tok_len);
        return;
    }
    let off = ps_cur_off(p);
    let len: u32 = if p.shr_half && t.kind == TK_SHR { 1 } else { t.len };
    ps_fail_at(p, src, msg, t.line, t.line_off, off, off, len);
}

fn ps_report_current_err(p: ParseState&) {
    if !p.failed { return; }
    g_ast_diags.push(AstDiag {
        msg:      p.err_msg,
        fileidx:  p.fileidx,
        line:     p.err_line,
        col:      p.err_col,
        end_line: p.err_end_line,
        end_col:  p.err_end_col,
        is_warn:  false,
    });
}

fn ps_report_at_tok(p: const ParseState&, src: const u8[:], msg: const u8[:]) {
    let t = ps_tok(p);
    let off = ps_cur_off(p);
    let len: u32 = if p.shr_half && t.kind == TK_SHR { 1 } else { t.len };
    let n = src.len;
    var lend = t.line_off as i64;
    while lend < n && src[lend] != '\n' && src[lend] != '\r' { lend += 1; }
    var col:   u32 = 0;
    var eline: u32 = 0;
    var ecol:  u32 = 0;
    let cpos = off as i64;
    if cpos >= t.line_off && cpos <= lend {
        col = ((cpos - t.line_off) + 1) as u32;
        var slen: u32 = if len > 0 { len } else { 1 };
        eline = t.line;
        ecol = col + slen;
    }
    ast_report_diag(msg, t.line, col, eline, ecol, false);
}

// Checks if current token is a lex error and triggers failure if so.
fn ps_check_lex_err(p: ParseState&, src: const u8[:]) -> bool {
    if p.failed { return false; }
    let t = ps_tok(p);
    if t.kind == TK_ERROR {
        let le = g_lex_errs[t.aux as i64];
        let lmsg = g_lex_strs[(le.msg_off as i64)..((le.msg_off + le.msg_len) as i64)];
        ps_fail_at(p, src, lmsg, le.line, le.line_off, le.caret, le.tok_off, le.tok_len);
        return false;
    }
    return true;
}

// Advances one token; if the newly reached token is a lex error, fails cleanly.
fn ps_next(p: ParseState&, src: const u8[:]) {
    if p.failed { return; }
    p.shr_half = false;
    if p.pos + 1 < g_toks.len { p.pos += 1; }
    if g_toks[p.pos].kind == TK_ERROR { let _ = ps_check_lex_err(p, src); }
}

// Advances past any TK_ERROR tokens, reporting each once (matching NextSkipping).
fn ps_next_skipping(p: ParseState&, src: const u8[:]) {
    p.failed = false;
    p.shr_half = false;
    if p.pos + 1 < g_toks.len { p.pos += 1; }
    while p.pos < g_toks.len && g_toks[p.pos].kind == TK_ERROR {
        let le = g_lex_errs[g_toks[p.pos].aux];
        let lmsg = g_lex_strs[(le.msg_off)..(le.msg_off + le.msg_len)];
        ps_fail_at(p, src, lmsg, le.line, le.line_off, le.caret, le.tok_off, le.tok_len);
        ps_report_current_err(p);
        p.failed = false;
        if p.pos + 1 < g_toks.len { p.pos += 1; } else { break; }
    }
}

fn ps_is_next(p: ParseState&, src: const u8[:], k: u8) -> bool {
    if p.failed { return false; }
    let ck = if p.shr_half { TK_GT } else { g_toks[p.pos].kind };
    if ck != k { return false; }
    p.shr_half = false;
    if p.pos + 1 < g_toks.len { p.pos += 1; }
    if g_toks[p.pos].kind == TK_ERROR { let _ = ps_check_lex_err(p, src); }
    return true;
}

fn ps_tok_str(p: const ParseState&, src: const u8[:]) -> const u8[:] {
    let k = ps_kind(p);
    if k == TK_IDENT || k == TK_INTLIT || k == TK_FLTLIT {
        return ps_raw(p, src);
    }
    if k == TK_STRLIT { return "string literal"; }
    return tok_name(k);
}

fn ps_expect(p: ParseState&, src: const u8[:], k: u8, ctx: const u8[:]) {
    if p.failed { return; }
    let ck = if p.shr_half { TK_GT } else { g_toks[p.pos].kind };
    if ck == k {
        p.shr_half = false;
        if p.pos + 1 < g_toks.len { p.pos += 1; }
        if g_toks[p.pos].kind == TK_ERROR { let _ = ps_check_lex_err(p, src); }
        return;
    }
    if !ps_check_lex_err(p, src) { return; }
    if p.tentative > 0 {
        p.failed = true;
        return;
    }
    g_err_buf.clear();
    g_err_buf.append("expected '");
    g_err_buf.append(tok_name(k));
    g_err_buf.append("' in ");
    g_err_buf.append(ctx);
    g_err_buf.append(", found '");
    g_err_buf.append(ps_tok_str(p, src));
    g_err_buf.push('\'');
    ps_fail(p, src, g_err_buf[..]);
}

fn ps_expect_ident(p: ParseState&, src: const u8[:], ctx: const u8[:]) -> AstSpan {
    if p.failed { return AstSpan {}; }
    if !p.shr_half && g_toks[p.pos].kind == TK_IDENT {
        let off = g_toks[p.pos].off;
        let len = g_toks[p.pos].len;
        let sp = ast_text_add(src[off..(off + len)]);
        if p.pos + 1 < g_toks.len { p.pos += 1; }
        if g_toks[p.pos].kind == TK_ERROR { let _ = ps_check_lex_err(p, src); }
        return sp;
    }
    if !ps_check_lex_err(p, src) { return AstSpan {}; }
    if p.tentative > 0 {
        p.failed = true;
        return AstSpan {};
    }
    g_err_buf.clear();
    g_err_buf.append("expected identifier in ");
    g_err_buf.append(ctx);
    g_err_buf.append(", found '");
    g_err_buf.append(ps_tok_str(p, src));
    g_err_buf.push('\'');
    ps_fail(p, src, g_err_buf[..]);
    return AstSpan {};
}

fn ps_expect_closing_angle(p: ParseState&, src: const u8[:], ctx: const u8[:]) {
    if p.failed { return; }
    let k = ps_kind(p);
    if k == TK_SHR || k == TK_GT { ps_role(p, TR_ANGLE_CLOSE); }
    if !p.shr_half && k == TK_SHR {
        p.shr_half = true;
        return;
    }
    ps_expect(p, src, TK_GT, ctx);
}

fn ps_finish(p: const ParseState&, nid: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    let el, ec = ps_prev_end(p);
    g_ast_nodes[nid].end_line = el;
    g_ast_nodes[nid].end_col = ec;
    return nid;
}

fn ps_finish_at(nid: u32, el: u32, ec: u32) -> u32 {
    if nid == NO_ID { return NO_ID; }
    g_ast_nodes[nid].end_line = el;
    g_ast_nodes[nid].end_col = ec;
    return nid;
}

// --- Contextual keyword lookaheads (O(1), ZERO Lexer copy!) -----------------

fn ps_at_ident(p: const ParseState&, src: const u8[:], word: const u8[:]) -> bool {
    if p.shr_half || g_toks[p.pos].kind != TK_IDENT { return false; }
    let len = g_toks[p.pos].len;
    if len != word.len { return false; }
    let off = g_toks[p.pos].off;
    return sh_bytes_eq(src[off..(off + len)], word);
}

fn ps_at_async(p: const ParseState&, src: const u8[:]) -> bool {
    return ps_at_ident(p, src, "async") && ps_peek_kind(p, 1) == TK_FN;
}

fn ps_at_async_block(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "async") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_LCURLY || nx == TK_ARROW;
}

fn ps_at_root_struct(p: const ParseState&, src: const u8[:]) -> bool {
    return ps_at_ident(p, src, "root") && ps_peek_kind(p, 1) == TK_STRUCT;
}

fn ps_at_decorator(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "decorator") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_IDENT || nx == TK_COLONCOLON;
}

fn ps_at_pure(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "pure") { return false; }
    let nx = ps_peek_kind(p, 1);
    if nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN ||
       nx == TK_SIMD || nx == TK_EXTERN || nx == TK_EXPORT {
        return true;
    }
    if nx == TK_IDENT {
        let w = ps_raw_at(p.pos + 1, src);
        return sh_bytes_eq(w, "inline") || sh_bytes_eq(w, "checkfree") || sh_bytes_eq(w, "abortfree") || sh_bytes_eq(w, "total") || sh_bytes_eq(w, "may_abort") || sh_bytes_eq(w, "async");
    }
    return false;
}

fn ps_at_inline(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "inline") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN;
}

fn ps_at_checkfree(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "checkfree") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN ||
           nx == TK_SIMD || nx == TK_EXTERN || nx == TK_IDENT;
}

fn ps_at_abortfree(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "abortfree") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN ||
           nx == TK_SIMD || nx == TK_EXTERN || nx == TK_IDENT;
}

fn ps_at_total(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "total") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN ||
           nx == TK_SIMD || nx == TK_EXTERN || nx == TK_EXPORT || nx == TK_IDENT;
}

fn ps_at_may_abort(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "may_abort") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN ||
           nx == TK_SIMD || nx == TK_EXTERN || nx == TK_EXPORT || nx == TK_IDENT;
}

fn ps_at_spec(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "spec") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_IDENT;
}

fn ps_at_proof(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "proof") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_IDENT;
}

fn ps_at_opaque(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "opaque") { return false; }
    let nx = ps_peek_kind(p, 1);
    if nx != TK_IDENT { return false; }
    let w = ps_raw_at(p.pos + 1, src);
    return sh_bytes_eq(w, "spec");
}

fn ps_at_broadcast_fn(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "broadcast") { return false; }
    let nx = ps_peek_kind(p, 1);
    if nx != TK_IDENT && nx != TK_RECURSIVE { return false; }
    if nx == TK_RECURSIVE {
        return ps_peek_kind(p, 2) == TK_IDENT && sh_bytes_eq(ps_raw_at(p.pos + 2, src), "proof");
    }
    let w = ps_raw_at(p.pos + 1, src);
    return sh_bytes_eq(w, "proof");
}

fn ps_at_broadcast_use(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "broadcast") { return false; }
    return ps_peek_kind(p, 1) == TK_IDENT && sh_bytes_eq(ps_raw_at(p.pos + 1, src), "use");
}

fn ps_at_reveal_stmt(p: const ParseState&, src: const u8[:]) -> bool {
    return ps_at_ident(p, src, "reveal") && ps_peek_kind(p, 1) == TK_LPAREN;
}

fn ps_at_nowrap(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "nowrap") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN ||
           nx == TK_SIMD || nx == TK_EXTERN || nx == TK_EXPORT || nx == TK_IDENT;
}

fn ps_at_default_directive(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "default") { return false; }
    if ps_peek_kind(p, 1) != TK_IDENT { return false; }
    let w = ps_raw_at(p.pos + 1, src);
    return sh_bytes_eq(w, "abortfree") || sh_bytes_eq(w, "checkfree") || sh_bytes_eq(w, "total") ||
           sh_bytes_eq(w, "nowrap") || sh_bytes_eq(w, "needs");
}

fn ps_at_deprecated(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "deprecated") { return false; }
    var idx = p.pos + 1;
    if idx < g_toks.len && g_toks[idx].kind == TK_STRLIT { idx += 1; }
    if idx >= g_toks.len { return false; }
    let k = g_toks[idx].kind;
    if k == TK_FN || k == TK_RECURSIVE || k == TK_THREADFN ||
       k == TK_SIMD || k == TK_EXTERN || k == TK_EXPORT {
        return true;
    }
    if k == TK_IDENT {
        let w = ps_raw_at(idx, src);
        return sh_bytes_eq(w, "inline") || sh_bytes_eq(w, "checkfree") || sh_bytes_eq(w, "abortfree") || sh_bytes_eq(w, "total") || sh_bytes_eq(w, "may_abort") || sh_bytes_eq(w, "pure") || sh_bytes_eq(w, "nowrap");
    }
    return false;
}

fn ps_at_errdefer(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "errdefer") { return false; }
    let nx = ps_peek_kind(p, 1);
    if nx == TK_LCURLY || nx == TK_IDENT || nx == TK_COLONCOLON || nx == TK_SELF ||
       nx == TK_IF || nx == TK_MATCH || nx == TK_WHILE || nx == TK_LOOP || nx == TK_FOR ||
       nx == TK_RETURN || nx == TK_BREAK || nx == TK_CONTINUE || nx == TK_DEFER ||
       nx == TK_GUARD || nx == TK_LET || nx == TK_VAR || nx == TK_CONST || nx == TK_REUSABLE ||
       nx == TK_FN || nx == TK_RECURSIVE || nx == TK_THREADFN || nx == TK_EXTERN ||
       nx == TK_EXPORT || nx == TK_SIMD || nx == TK_NOT || nx == TK_BITNOT || nx == TK_BITAND ||
       nx == TK_LBRACKET || nx == TK_INTLIT || nx == TK_FLTLIT || nx == TK_STRLIT ||
       nx == TK_TRUE || nx == TK_FALSE || nx == TK_NULLLIT {
        return true;
    }
    return false;
}

fn ps_at_using(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "using") { return false; }
    let nx = ps_peek_kind(p, 1);
    if nx == TK_LET || nx == TK_VAR { return true; }
    if nx != TK_LPAREN { return false; }
    var idx = p.pos + 2;
    if idx >= g_toks.len { return false; }
    if g_toks[idx].kind == TK_LET || g_toks[idx].kind == TK_VAR { return true; }
    var depth: i64 = 1;
    while depth > 0 && idx < g_toks.len {
        let k = g_toks[idx].kind;
        if k == TK_EOF || k == TK_ERROR { return false; }
        if k == TK_LPAREN { depth += 1; }
        else if k == TK_RPAREN { depth -= 1; }
        idx += 1;
    }
    return depth == 0 && idx < g_toks.len && g_toks[idx].kind == TK_LCURLY;
}

fn ps_at_return_from(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "from") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_IDENT || nx == TK_COLONCOLON;
}

fn ps_at_ghost(p: const ParseState&, src: const u8[:]) -> bool {
    if !ps_at_ident(p, src, "ghost") { return false; }
    let nx = ps_peek_kind(p, 1);
    return nx == TK_LET || nx == TK_VAR || nx == TK_LCURLY;
}

fn ps_at_par_for(p: const ParseState&, src: const u8[:]) -> bool {
    return ps_at_ident(p, src, "par") && ps_peek_kind(p, 1) == TK_FOR;
}

fn ps_can_start_top_stmt(p: const ParseState&, src: const u8[:]) -> bool {
    if ps_at_using(p, src) || ps_at_errdefer(p, src) || ps_at_async_block(p, src) ||
       ps_at_ghost(p, src) || ps_at_par_for(p, src) { return true; }
    let k = ps_kind(p);
    if k == TK_DEFER || k == TK_GUARD || k == TK_IF || k == TK_WHILE || k == TK_FOR ||
       k == TK_LOOP || k == TK_MATCH || k == TK_BLOCK || k == TK_RETURN || k == TK_BREAK ||
       k == TK_CONTINUE || k == TK_LCURLY || k == TK_LPAREN || k == TK_LBRACKET ||
       k == TK_IDENT || k == TK_COLONCOLON || k == TK_SELF || k == TK_INTLIT ||
       k == TK_FLTLIT || k == TK_STRLIT || k == TK_TRUE || k == TK_FALSE || k == TK_NULLLIT ||
       k == TK_MINUS || k == TK_NOT || k == TK_BITNOT || k == TK_BITAND || k == TK_DOT {
        return true;
    }
    return false;
}

fn ps_starts_next(p: const ParseState&, src: const u8[:], decl: bool) -> bool {
    let k = ps_kind(p);
    if k == TK_LET || k == TK_VAR || k == TK_CONST || k == TK_REUSABLE || k == TK_RECURSIVE ||
       k == TK_THREADFN || k == TK_EXTERN || k == TK_EXPORT || k == TK_SIMD {
        return true;
    }
    if k == TK_FN {
        let nx = ps_peek_kind(p, 1);
        return nx == TK_IDENT || nx == TK_COLONCOLON;
    }
    if k == TK_IMPORT || k == TK_NAMESPACE || k == TK_STRUCT || k == TK_ENUM ||
       k == TK_TYPE || k == TK_AT {
        return decl;
    }
    if k == TK_IF || k == TK_MATCH || k == TK_LOOP || k == TK_WHILE || k == TK_FOR ||
       k == TK_GUARD || k == TK_DEFER || k == TK_RETURN || k == TK_BREAK || k == TK_CONTINUE {
        return !decl;
    }
    if (decl && (ps_at_decorator(p, src) || ps_at_default_directive(p, src))) || ps_at_async(p, src) || ps_at_pure(p, src) ||
       ps_at_inline(p, src) || ps_at_checkfree(p, src) || ps_at_abortfree(p, src) || ps_at_total(p, src) || ps_at_nowrap(p, src) || ps_at_may_abort(p, src) || ps_at_deprecated(p, src) {
        return true;
    }
    if !decl && (ps_at_using(p, src) || ps_at_errdefer(p, src)) { return true; }
    return false;
}

fn ps_starts_decl_in_body(p: const ParseState&, src: const u8[:]) -> bool {
    let k = ps_kind(p);
    if k == TK_LET || k == TK_CONST { return false; }
    return ps_starts_next(p, src, true);
}

// Skips tokens after a parse error identically to C++ Parser::Resync.
fn ps_resync(p: ParseState&, src: const u8[:], decl: bool, start_off: u32, stmt_depth: i32) -> bool {
    p.failed = false;
    p.shr_half = false;
    if ps_tok(p).kind == TK_ERROR { ps_next_skipping(p, src); }
    var depth: i32 = 0;
    var consumed = ps_cur_off(p) != start_off;
    while true {
        let k = ps_kind(p);
        let at_stmt = !decl && ps_depth_before(p) <= stmt_depth;
        if k == TK_EOF {
            p.eoferror = true;
            return true;
        }
        if k == TK_SEMI {
            if depth == 0 {
                ps_next_skipping(p, src);
                return false;
            }
        } else if k == TK_LCURLY {
            depth += 1;
        } else if k == TK_RCURLY {
            if at_stmt {
                ps_next_skipping(p, src);
                return true;
            }
            if depth > 0 {
                depth -= 1;
                if depth == 0 && decl {
                    ps_next_skipping(p, src);
                    return false;
                }
            }
        } else {
            let at_ok = if decl { depth == 0 } else { at_stmt };
            if at_ok && consumed && ps_starts_next(p, src, decl) {
                return false;
            }
        }
        ps_next_skipping(p, src);
        consumed = true;
    }
    return true;
}

fn ps_skip_body(p: ParseState&, src: const u8[:], depth: i32) {
    p.failed = false;
    p.shr_half = false;
    while ps_kind(p) != TK_EOF {
        let in_body = ps_depth_before(p) == depth + 1;
        if in_body && ps_kind(p) == TK_RCURLY {
            ps_next_skipping(p, src);
            return;
        }
        if in_body && ps_starts_decl_in_body(p, src) { return; }
        ps_next_skipping(p, src);
    }
}

// --- Qualified names & type-name helpers ------------------------------------

fn ps_parse_qname(p: ParseState&, src: const u8[:], ctx: const u8[:]) -> AstSpan {
    if p.failed { return AstSpan {}; }
    if ps_is_next(p, src, TK_COLONCOLON) {
        let leaf = ps_expect_ident(p, src, ctx);
        if p.failed { return AstSpan {}; }
        return ast_prefix_cc(leaf);
    }
    let first = ps_expect_ident(p, src, ctx);
    if p.failed { return AstSpan {}; }
    if !ps_is_next(p, src, TK_COLONCOLON) { return first; }
    var ns_sp = first;
    let found, target = ast_find_ns_alias(ast_str(first));
    if found { ns_sp = target; }
    let leaf = ps_expect_ident(p, src, ctx);
    if p.failed { return AstSpan {}; }
    return ast_qname(ns_sp, leaf);
}

fn ps_parse_storage_name(p: ParseState&, src: const u8[:], ctx: const u8[:]) -> AstSpan {
    var cur = ps_parse_qname(p, src, ctx);
    if p.failed { return AstSpan {}; }
    while ps_is_next(p, src, TK_DOT) {
        let part = ps_expect_ident(p, src, ctx);
        if p.failed { return AstSpan {}; }
        let off = g_ast_text.len as u32;
        let a0 = cur.off as i64;
        let a1 = a0 + cur.len;
        var i = a0;
        while i < a1 { g_ast_text.push(g_ast_text[i]); i += 1; }
        g_ast_text.push('.');
        let b0 = part.off as i64;
        let b1 = b0 + part.len;
        i = b0;
        while i < b1 { g_ast_text.push(g_ast_text[i]); i += 1; }
        cur = AstSpan { off: off, len: (g_ast_text.len as u32) - off };
    }
    return cur;
}

fn ps_parse_decl_name(p: ParseState&, src: const u8[:], ctx: const u8[:]) -> AstSpan {
    if p.failed { return AstSpan {}; }
    if ps_kind(p) == TK_IDENT && ps_peek_kind(p, 1) == TK_COLONCOLON {
        let found, target = ast_find_ns_alias(ps_raw(p, src));
        if found {
            g_err_buf.clear();
            g_err_buf.append("a declaration names its namespace, not an alias: ");
            g_err_buf.append(ps_raw(p, src));
            g_err_buf.append(" is an alias of ");
            g_err_buf.append(ast_str(target));
            ps_fail(p, src, g_err_buf[..]);
            return AstSpan {};
        }
    }
    var name = AstSpan {};
    if ps_kind(p) != TK_COLONCOLON {
        name = ps_expect_ident(p, src, ctx);
        if p.failed { return AstSpan {}; }
    }
    if ps_is_next(p, src, TK_COLONCOLON) {
        p.curns = name;
        name = ps_expect_ident(p, src, ctx);
        if p.failed { return AstSpan {}; }
    }
    return name;
}

fn ps_check_fresh_type_name(p: ParseState&, src: const u8[:], ns: AstSpan, name: AstSpan) {
    if p.failed { return; }
    if ast_has_type_name(ns, name) {
        g_err_buf.clear();
        g_err_buf.append("type name already declared: ");
        if ns.len > 0 {
            g_err_buf.append(ast_str(ns));
            g_err_buf.append("::");
        }
        g_err_buf.append(ast_str(name));
        ps_fail(p, src, g_err_buf[..]);
    }
}

fn ps_new_unresolved_type(p: const ParseState&, name: AstSpan, line: u32, col: u32) -> u32 {
    return ast_new_type(AstType {
        kind: TY_UNRESOLVED,
        line: line,
        col:  col,
        name: name,
        ns:   p.curns,
    });
}

fn ps_const_of(tid: u32) -> u32 {
    var t = g_ast_types[tid as i64];
    if (t.flags & TYF_CONST) != 0 { return tid; }
    t.flags = t.flags | TYF_CONST;
    return ast_new_type(t);
}

fn ps_with_ownership(tid: u32) -> u32 {
    var t = g_ast_types[tid as i64];
    if (t.flags & TYF_OWNS) != 0 { return tid; }
    t.flags = t.flags | TYF_OWNS;
    return ast_new_type(t);
}

fn ps_prim_type(k: u8, line: u32, col: u32) -> u32 {
    if k == TK_TBOOL {
        return ast_new_type(AstType { kind: TY_BOOL, line: line, col: col });
    }
    if k == TK_TF32 {
        return ast_new_type(AstType { kind: TY_FLT, storage: FS_F32, line: line, col: col });
    }
    if k == TK_TF64 {
        return ast_new_type(AstType { kind: TY_FLT, storage: FS_F64, line: line, col: col });
    }
    var st: i8 = IS_I64;
    if k == TK_TI8 { st = IS_I8; }
    else if k == TK_TI16 { st = IS_I16; }
    else if k == TK_TI32 { st = IS_I32; }
    else if k == TK_TI64 { st = IS_I64; }
    else if k == TK_TU8 { st = IS_U8; }
    else if k == TK_TU16 { st = IS_U16; }
    else if k == TK_TU32 { st = IS_U32; }
    else if k == TK_TU64 { st = IS_U64; }
    else if k == TK_TVARINT { st = IS_VARINT; }
    return ast_new_type(AstType { kind: TY_INT, storage: st, line: line, col: col });
}

fn ps_parse_len_storage(p: ParseState&, src: const u8[:], ctx: const u8[:]) -> i8 {
    if p.failed { return IS_NONE; }
    let k = ps_kind(p);
    var st: i8 = IS_NONE;
    if k == TK_TU8 { st = IS_U8; }
    else if k == TK_TU16 { st = IS_U16; }
    else if k == TK_TU32 { st = IS_U32; }
    else if k == TK_TU64 { st = IS_U64; }
    else if k == TK_TVARINT { st = IS_VARINT; }
    else {
        if p.tentative > 0 { p.failed = true; return IS_NONE; }
        g_err_buf.clear();
        g_err_buf.append("unsigned integer storage type or varint expected in ");
        g_err_buf.append(ctx);
        g_err_buf.append(", found '");
        g_err_buf.append(ps_tok_str(p, src));
        g_err_buf.push('\'');
        ps_fail(p, src, g_err_buf[..]);
        return IS_NONE;
    }
    ps_next(p, src);
    return st;
}

fn ps_bind_generic_names(first_type: i64, g_off: u32, g_len: u32) {
    if g_len == 0 { return; }
    var i = first_type;
    while i < g_ast_types.len {
        if g_ast_types[i].kind == TY_UNRESOLVED {
            let tname = g_ast_types[i].name;
            var j: u32 = 0;
            while j < g_len {
                if ast_span_eq(tname, g_ast_gparams[(g_off + j) as i64].name) {
                    g_ast_types[i].kind = TY_GENERIC;
                    break;
                }
                j += 1;
            }
        }
        i += 1;
    }
}
