// Self-hosted K code formatter core (`format::Width`, `format::EndCol`,
// `format::Space`, `format::Collect`, `format::Shift`, `format::Lines`,
// `format::Layout`), powered directly by the pure-K compiler frontend lexer.

import .strutil;
import .compiler.token;
import .compiler.lexer;

var g_fmt_glue_buf: u8[>..<] = [];

// Returns true if writing `a` and `b` adjacent would lex differently (e.g. `- -x` as `--x`).
fn sh_format_glues(a: const u8[:], b: const u8[:]) -> bool {
    if a.len == 0 || b.len == 0 { return false; }
    let a0 = a[0];
    let b0 = b[0];
    // Single-char delimiters and char literals never absorb any following byte in K's lexer.
    if a0 == '(' || a0 == ')' || a0 == '[' || a0 == ']' || a0 == '{' || a0 == '}' ||
        a0 == ',' || a0 == ';' || a0 == '@' || a0 == '~' || a0 == '\'' {
        return false;
    }
    // String literals only risk gluing if empty `""` is followed by `"` (forming raw `"""`).
    if a0 == '"' {
        if a.len != 2 || b0 != '"' { return false; }
    } else if lex_is_ident_start(a0) {
        return lex_is_ident_cont(b0);
    } else if sh_is_digit(a0) {
        if !lex_is_ident_cont(b0) && b0 != '.' { return false; }
    } else if a0 == ':' || a0 == '?' || a0 == '.' || a0 == '+' || a0 == '-' || a0 == '*' ||
        a0 == '/' || a0 == '%' || a0 == '=' || a0 == '!' || a0 == '<' || a0 == '>' ||
        a0 == '&' || a0 == '|' || a0 == '^' {
        if b0 != ':' && b0 != '.' && b0 != '?' && b0 != '=' && b0 != '!' && b0 != '+' &&
            b0 != '-' && b0 != '>' && b0 != '<' && b0 != '&' && b0 != '|' && b0 != '/' && b0 != '*' {
            return false;
        }
    }
    g_fmt_glue_buf.clear();
    g_fmt_glue_buf.append(a);
    g_fmt_glue_buf.append(b);
    lex_all(g_fmt_glue_buf[..]);
    if g_lex_errs.len > 0 || g_toks.len != 3 { return true; }
    if g_toks[0].off != 0 || g_toks[0].len != a.len { return true; }
    if g_toks[1].off != a.len || g_toks[1].len != b.len { return true; }
    g_toks[2].kind != TK_EOF
}

// Returns true if shifting a raw `"""` string preserves its decoded value and multiline flag.
fn sh_format_check_raw_str(before: const u8[:], after: const u8[:]) -> bool {
    lex_all(before);
    if g_lex_errs.len > 0 || g_toks.len < 2 || g_toks[0].kind != TK_STRLIT { return false; }
    let ml_before = (g_toks[0].flags & TF_MULTILINE) != 0;
    var val_before: u8[>..] = [];
    val_before.append(lex_tok_str_val(before, g_toks[0]));

    lex_all(after);
    if g_lex_errs.len > 0 || g_toks.len < 2 || g_toks[0].kind != TK_STRLIT { return false; }
    if g_toks[0].len != after.len { return false; }
    let ml_after = (g_toks[0].flags & TF_MULTILINE) != 0;
    if ml_before != ml_after { return false; }
    sh_bytes_eq(val_before[..], lex_tok_str_val(after, g_toks[0]))
}

// Stable formatter token categories mapped from lexer TType.
const FMT_TOK_OTHER:        i64 = 0;
const FMT_TOK_IDENT:        i64 = 1;
const FMT_TOK_LPAREN:       i64 = 2;
const FMT_TOK_RPAREN:       i64 = 3;
const FMT_TOK_LBRACKET:     i64 = 4;
const FMT_TOK_RBRACKET:     i64 = 5;
const FMT_TOK_LCURLY:       i64 = 6;
const FMT_TOK_RCURLY:       i64 = 7;
const FMT_TOK_COMMA:        i64 = 8;
const FMT_TOK_SEMI:         i64 = 9;
const FMT_TOK_COLON:        i64 = 10;
const FMT_TOK_QUESTION:     i64 = 11;
const FMT_TOK_QDOT:         i64 = 12;
const FMT_TOK_AT:           i64 = 13;
const FMT_TOK_COLONCOLON:   i64 = 14;
const FMT_TOK_DOT:          i64 = 15;
const FMT_TOK_DOTDOT:       i64 = 16;
const FMT_TOK_INC_DEC:      i64 = 17;
const FMT_TOK_ASSIGN:       i64 = 18;
const FMT_TOK_FATARROW:     i64 = 19;
const FMT_TOK_FN:           i64 = 20;
const FMT_TOK_REUSABLE:     i64 = 21;
const FMT_TOK_ELSE:         i64 = 22;
const FMT_TOK_OPERAND_ATOM: i64 = 23;
const FMT_TOK_DECL_KW:      i64 = 24;

// Parser::TokenRole bitmask (must match src/parser.h).
const FMT_R_ANGLE_OPEN:   i64 = 1;
const FMT_R_ANGLE_CLOSE:  i64 = 2;
const FMT_R_GLUE:         i64 = 4;
const FMT_R_TYPE_POSTFIX: i64 = 8;
const FMT_R_UNARY:        i64 = 16;
const FMT_R_GLUE_LEFT:    i64 = 32;
const FMT_R_LIST:         i64 = 64;
const FMT_R_FUNVAL:       i64 = 128;
const FMT_R_USING:        i64 = 256;

const FMT_ITEM_TOKEN:         i64 = 0;
const FMT_ITEM_LINE_COMMENT:  i64 = 1;
const FMT_ITEM_BLOCK_COMMENT: i64 = 2;

struct FmtItem {
    kind:       i64  = 0,
    tok:        i64  = 0,
    start:      i64  = 0,
    end:        i64  = 0,
    roles:      i64  = 0,
    closes:     i64  = 0,
    nl:         i64  = 0,
    space:      bool = false,
    oldcol:     i64  = 0,
    oldcodeend: i64  = 0,
    match_idx:  i64  = -1,
    comma:      bool = false,
}

struct FmtOpen {
    item:       i64,
    is_block:   bool,
    hanging:    bool,
    lineindent: i64,
    oldcol:     i64,
    newcol:     i64,
    anchored:   bool = false,
    aold:       i64  = 0,
    anew:       i64  = 0,
}

struct FmtOutLine {
    blank:         i64 = 0,
    orignl:        i64 = 0,
    text_start:    i64 = 0,
    text_end:      i64 = 0,
    comment_start: i64 = 0,
    comment_end:   i64 = 0,
    commentold:    i64 = 0,
    codeendold:    i64 = 0,
    delta:         i64 = 0,
    codeend:       i64 = 0,
    depth:         i64 = 0,
    cell0:         i64 = -1,
    cell1:         i64 = -1,
    cellcol0:      i64 = 0,
    cellcol1:      i64 = 0,
    key_start:     i64 = 0,
    key_end:       i64 = 0,
}

fn fmt_width_range(s: const u8[:], b: i64, e: i64, start_col: i64) -> i64 {
    var col = start_col;
    for i in b..e {
        let c = s[i];
        if c == '\t' {
            col = (col / 4 + 1) * 4;
        } else if (c & 0xC0) != 0x80 {
            col += 1;
        }
    }
    col
}

fn fmt_end_col(s: const u8[:], col: i64) -> i64 {
    let nl = sh_rfind_byte(s, '\n');
    if nl < 0 { return fmt_width_range(s, 0, s.len, col); }
    fmt_width_range(s, nl + 1, s.len, 0)
}

fn fmt_is_tok(it: const FmtItem&, t: i64) -> bool {
    it.kind == FMT_ITEM_TOKEN && it.tok == t
}

fn fmt_is_opener(it: const FmtItem&) -> bool {
    if it.kind != FMT_ITEM_TOKEN { return false; }
    it.tok == FMT_TOK_LPAREN || it.tok == FMT_TOK_LBRACKET || it.tok == FMT_TOK_LCURLY ||
        (it.roles & FMT_R_ANGLE_OPEN) != 0
}

fn fmt_closes(it: const FmtItem&) -> i64 {
    if it.kind != FMT_ITEM_TOKEN { return 0; }
    if it.tok == FMT_TOK_RPAREN || it.tok == FMT_TOK_RBRACKET || it.tok == FMT_TOK_RCURLY {
        return 1;
    }
    it.closes
}

fn fmt_is_block_curly(it: const FmtItem&) -> bool {
    fmt_is_tok(it, FMT_TOK_LCURLY) && (it.roles & FMT_R_LIST) == 0
}

fn fmt_operand_end(t: const FmtItem&) -> bool {
    if t.tok == FMT_TOK_IDENT || t.tok == FMT_TOK_OPERAND_ATOM ||
        t.tok == FMT_TOK_RPAREN || t.tok == FMT_TOK_RBRACKET ||
        t.tok == FMT_TOK_RCURLY || t.tok == FMT_TOK_INC_DEC {
        return true;
    }
    (t.roles & (FMT_R_ANGLE_CLOSE | FMT_R_TYPE_POSTFIX)) != 0
}

fn fmt_space(a: const FmtItem&, b: const FmtItem&) -> i64 {
    let rangea = a.tok == FMT_TOK_DOTDOT && (a.roles & (FMT_R_TYPE_POSTFIX | FMT_R_GLUE)) == 0;
    let rangeb = b.tok == FMT_TOK_DOTDOT && (b.roles & (FMT_R_TYPE_POSTFIX | FMT_R_GLUE)) == 0;
    if b.tok == FMT_TOK_COMMA || b.tok == FMT_TOK_SEMI || b.tok == FMT_TOK_RPAREN ||
        b.tok == FMT_TOK_RBRACKET || b.tok == FMT_TOK_INC_DEC ||
        b.tok == FMT_TOK_QUESTION || b.tok == FMT_TOK_QDOT {
        return 0;
    }
    if (b.roles & (FMT_R_TYPE_POSTFIX | FMT_R_ANGLE_CLOSE | FMT_R_GLUE_LEFT | FMT_R_GLUE)) != 0 {
        return 0;
    }
    if (a.roles & (FMT_R_GLUE | FMT_R_ANGLE_OPEN | FMT_R_UNARY)) != 0 {
        return 0;
    }
    if a.tok == FMT_TOK_LPAREN || a.tok == FMT_TOK_LBRACKET || a.tok == FMT_TOK_DOT ||
        a.tok == FMT_TOK_QDOT || a.tok == FMT_TOK_COLONCOLON || a.tok == FMT_TOK_AT {
        return 0;
    }
    if b.tok == FMT_TOK_LCURLY { return 1; }
    if a.tok == FMT_TOK_LCURLY { return if b.tok == FMT_TOK_RCURLY { 0 } else { 1 }; }
    if b.tok == FMT_TOK_RCURLY { return 1; }
    if b.tok == FMT_TOK_DOT { return if fmt_operand_end(a) { 0 } else { 1 }; }
    if b.tok == FMT_TOK_COLONCOLON { return if a.tok == FMT_TOK_IDENT { 0 } else { 1 }; }
    if rangeb { return if fmt_operand_end(a) { 0 } else { 1 }; }
    if rangea { return if b.tok == FMT_TOK_FATARROW { 1 } else { 0 }; }
    if b.tok == FMT_TOK_COLON { return 0; }
    if b.tok == FMT_TOK_LPAREN {
        return if (fmt_operand_end(a) && (a.roles & FMT_R_USING) == 0) || a.tok == FMT_TOK_FN { 0 } else { 1 };
    }
    if b.tok == FMT_TOK_LBRACKET {
        return if fmt_operand_end(a) || a.tok == FMT_TOK_REUSABLE { 0 } else { 1 };
    }
    if (b.roles & FMT_R_ANGLE_OPEN) != 0 {
        return if fmt_operand_end(a) { 0 } else { 1 };
    }
    1
}

fn fmt_decl_keyword(it: const FmtItem&) -> bool {
    if it.kind != FMT_ITEM_TOKEN { return false; }
    if (it.roles & FMT_R_USING) != 0 { return true; }
    it.tok == FMT_TOK_DECL_KW
}

fn fmt_pairs(o: const FmtItem&, c: const FmtItem&) -> bool {
    if (o.roles & FMT_R_ANGLE_OPEN) != 0 { return (c.roles & FMT_R_ANGLE_CLOSE) != 0; }
    (o.tok == FMT_TOK_LPAREN && c.tok == FMT_TOK_RPAREN) ||
        (o.tok == FMT_TOK_LBRACKET && c.tok == FMT_TOK_RBRACKET) ||
        (o.tok == FMT_TOK_LCURLY && c.tok == FMT_TOK_RCURLY)
}

// Shifts continuation lines of a multi-line raw string or block comment by
// `delta` columns. Writes result to `out` and returns `applied` shift.
fn fmt_shift(out: u8[>..]&, text: const u8[:], delta: i64, comment: bool) -> i64 {
    var line_starts: i64[>..] = [];
    var line_ends:   i64[>..] = [];
    var pos:         i64      = 0;
    loop {
        let e = sh_find_byte(text, pos, '\n');
        var lend = if e < 0 { text.len } else { e };
        if comment {
            while lend > pos && (text[lend - 1] == ' ' || text[lend - 1] == '\t' || text[lend - 1] == '\r') {
                lend -= 1;
            }
        }
        line_starts.push(pos);
        line_ends.push(lend);
        if e < 0 { break; }
        pos = e + 1;
    }

    var verbatim: u8[>..] = [];
    for i in 0..line_starts.len {
        if i > 0 { verbatim.push('\n'); }
        verbatim.append(text[line_starts[i]..line_ends[i]]);
    }
    if delta == 0 {
        out.append(verbatim[..]);
        return 0;
    }

    var moved: u8[>..] = [];
    moved.append(text[line_starts[0]..line_ends[0]]);
    for i in 1..line_starts.len {
        moved.push('\n');
        let s = line_starts[i];
        let e = line_ends[i];
        let len = e - s;
        if len == 0 { continue; }
        if delta > 0 {
            sh_append_spaces(moved, delta);
            moved.append(text[s..e]);
            continue;
        }
        let n = -delta;
        var lead: i64 = 0;
        while s + lead < e && text[s + lead] == ' ' { lead += 1; }
        if lead >= n {
            moved.append(text[(s + n)..e]);
        } else {
            var all_ws = true;
            for k in s..e {
                if text[k] != ' ' && text[k] != '\t' {
                    all_ws = false;
                    break;
                }
            }
            if all_ws {
                let drop = if n < len { n } else { len };
                moved.append(text[(s + drop)..e]);
            } else {
                out.append(verbatim[..]);
                return 0;
            }
        }
    }

    if !comment {
        if !sh_format_check_raw_str(text, moved[..]) {
            out.append(verbatim[..]);
            return 0;
        }
    }
    out.append(moved[..]);
    delta
}

// Collects items (tokens + comments), matches brackets, and marks trailing commas.
// `toks` holds 6 i64s per token: [prevend, start, end, fmt_tok, roles, closes],
// ending with an EOF sentinel whose fmt_tok == -1.
// Returns true on success; on error writes message to `err_out`.
fn fmt_collect(src: const u8[:], toks: const i64[:], items: FmtItem[>..]&, err_out: u8[>..]&) -> bool {
    var linestart: i64 = 0;
    var colfrom:   i64 = 0;
    var colat:     i64 = 0;
    var nl:        i64 = 0;
    var space = false;

    let n_records = toks.len / 6;
    for r in 0..n_records {
        let base = r * 6;
        let gap_b = toks[base];
        let gap_e = toks[base + 1];
        let tok_end = toks[base + 2];
        let tok_kind = toks[base + 3];
        let tok_roles = toks[base + 4];
        let tok_closes = toks[base + 5];

        // Scan whitespace and comments in gap [gap_b, gap_e).
        var p = gap_b;
        while p < gap_e {
            let c = src[p];
            if c == '\n' {
                nl += 1;
                space = false;
                p += 1;
                linestart = p;
            } else if c == ' ' || c == '\t' || c == '\r' {
                space = true;
                p += 1;
            } else if c == '/' && p + 1 < gap_e && src[p + 1] == '/' {
                var q = p;
                while q < gap_e && src[q] != '\n' { q += 1; }
                var cend = q;
                while cend > p && (src[cend - 1] == ' ' || src[cend - 1] == '\t' || src[cend - 1] == '\r') {
                    cend -= 1;
                }
                var code = p;
                while code > linestart && (src[code - 1] == ' ' || src[code - 1] == '\t' || src[code - 1] == '\r') {
                    code -= 1;
                }
                if colfrom < linestart || colfrom > code {
                    colfrom = linestart;
                    colat = 0;
                }
                colat = fmt_width_range(src, colfrom, code, colat);
                colfrom = code;
                let code_end_col = colat;

                if colfrom < linestart || colfrom > p {
                    colfrom = linestart;
                    colat = 0;
                }
                colat = fmt_width_range(src, colfrom, p, colat);
                colfrom = p;
                let oldcol = colat;

                items.push(FmtItem {
                    kind:       FMT_ITEM_LINE_COMMENT,
                    tok:        FMT_TOK_OTHER,
                    start:      p,
                    end:        cend,
                    roles:      0,
                    closes:     0,
                    nl:         nl,
                    space:      space,
                    oldcol:     oldcol,
                    oldcodeend: code_end_col,
                    match_idx:  -1,
                    comma:      false,
                });
                nl = 0;
                space = false;
                p = q;
            } else if c == '/' && p + 1 < gap_e && src[p + 1] == '*' {
                var q = p + 2;
                var nesting: i64 = 1;
                while nesting > 0 && q < gap_e {
                    if q + 1 < gap_e && src[q] == '*' && src[q + 1] == '/' {
                        nesting -= 1;
                        q += 2;
                    } else if q + 1 < gap_e && src[q] == '/' && src[q + 1] == '*' {
                        nesting += 1;
                        q += 2;
                    } else {
                        q += 1;
                    }
                }
                if colfrom < linestart || colfrom > p {
                    colfrom = linestart;
                    colat = 0;
                }
                colat = fmt_width_range(src, colfrom, p, colat);
                colfrom = p;
                let oldcol = colat;
                for k in p..q {
                    if src[k] == '\n' { linestart = k + 1; }
                }
                items.push(FmtItem {
                    kind:       FMT_ITEM_BLOCK_COMMENT,
                    tok:        FMT_TOK_OTHER,
                    start:      p,
                    end:        q,
                    roles:      0,
                    closes:     0,
                    nl:         nl,
                    space:      space,
                    oldcol:     oldcol,
                    oldcodeend: 0,
                    match_idx:  -1,
                    comma:      false,
                });
                nl = 0;
                space = false;
                p = q;
            } else {
                err_out.append("unexpected text between tokens: byte ");
                sh_append_i64(err_out, c);
                return false;
            }
        }

        if tok_kind < 0 { break; }

        if colfrom < linestart || colfrom > gap_e {
            colfrom = linestart;
            colat = 0;
        }
        colat = fmt_width_range(src, colfrom, gap_e, colat);
        colfrom = gap_e;
        let oldcol = colat;
        for k in gap_e..tok_end {
            if src[k] == '\n' { linestart = k + 1; }
        }
        items.push(FmtItem {
            kind:       FMT_ITEM_TOKEN,
            tok:        tok_kind,
            start:      gap_e,
            end:        tok_end,
            roles:      tok_roles,
            closes:     tok_closes,
            nl:         nl,
            space:      space,
            oldcol:     oldcol,
            oldcodeend: 0,
            match_idx:  -1,
            comma:      false,
        });
        nl = 0;
        space = false;
    }

    // Match brackets.
    var open: i64[>..] = [];
    for i in 0..items.len {
        var n = fmt_closes(items[i]);
        while n > 0 {
            if open.len == 0 || !fmt_pairs(items[open[open.len - 1]], items[i]) {
                err_out.append("unmatched ");
                err_out.append(src[items[i].start..items[i].end]);
                return false;
            }
            let oi = open[open.len - 1];
            items[oi].match_idx = i;
            if items[i].match_idx < 0 { items[i].match_idx = oi; }
            open.pop();
            n -= 1;
        }
        if fmt_is_opener(items[i]) { open.push(i); }
    }
    if open.len > 0 {
        let oi = open[open.len - 1];
        err_out.append("unclosed ");
        err_out.append(src[items[oi].start..items[oi].end]);
        return false;
    }

    // Trailing commas before a closing bracket that starts a new line.
    for o in 0..items.len {
        if (items[o].roles & FMT_R_LIST) == 0 || !fmt_is_opener(items[o]) { continue; }
        let c = items[o].match_idx;
        if items[c].nl == 0 { continue; }
        var t = c - 1;
        while t > o && items[t].kind != FMT_ITEM_TOKEN { t -= 1; }
        if t == o || fmt_is_tok(items[t], FMT_TOK_COMMA) { continue; }
        if fmt_is_tok(items[t], FMT_TOK_DOTDOT) && (items[t].roles & FMT_R_TYPE_POSTFIX) == 0 &&
            fmt_is_tok(items[o], FMT_TOK_LCURLY) {
            continue;
        }
        items[t].comma = true;
    }
    true
}

fn fmt_lines(src: const u8[:], items: const FmtItem[:], pads: const i64[:],
             out: FmtOutLine[>..]&, text_buf: u8[>..]&, key_buf: u8[>..]&) {
    var stack: FmtOpen[>..] = [];
    var top = FmtOpen { item: -1, is_block: true, hanging: true, lineindent: 0, oldcol: 0, newcol: 0 };
    var havecode = false;
    var ended = true;
    var prevhang = false;

    var i: i64 = 0;
    while i < items.len {
        var j = i + 1;
        while j < items.len && items[j].nl == 0 { j += 1; }

        let first = items[i];
        var L = FmtOutLine {};
        L.orignl = first.nl;
        L.depth = stack.len;
        let closerfirst = fmt_closes(first) > 0;
        if out.len == 0 || closerfirst || prevhang {
            L.blank = 0;
        } else {
            var b = first.nl - 1;
            if b < 0 { b = 0; }
            if b > 1 { b = 1; }
            L.blank = b;
        }

        var lasttoken = j;
        for k in i..j {
            if items[k].kind == FMT_ITEM_TOKEN { lasttoken = k; }
        }
        let hascode = lasttoken < j;
        let oldindent = first.oldcol;
        var indent: i64 = 0;
        let iselse = fmt_is_tok(first, FMT_TOK_ELSE);
        let cont = havecode && (!ended || iselse);

        if closerfirst {
            indent = oldindent;
            var si = stack.len;
            while si > 0 {
                si -= 1;
                if stack[si].item == first.match_idx {
                    indent = stack[si].lineindent;
                    break;
                }
            }
        } else {
            let cur_anchored = if stack.len == 0 { top.anchored } else { stack[stack.len - 1].anchored };
            let cur_aold = if stack.len == 0 { top.aold } else { stack[stack.len - 1].aold };
            let cur_anew = if stack.len == 0 { top.anew } else { stack[stack.len - 1].anew };
            if cont && cur_anchored && (fmt_is_block_curly(first) || iselse) {
                indent = oldindent + cur_anew - cur_aold;
                if indent < 0 { indent = 0; }
            } else if cont && cur_anchored {
                indent = oldindent + cur_anew - cur_aold;
                if indent < cur_anew { indent = cur_anew; }
            } else if stack.len > 0 {
                let c = stack[stack.len - 1];
                if c.hanging {
                    indent = c.lineindent + 4;
                } else {
                    let cand = oldindent + c.newcol - c.oldcol;
                    indent = if cand > c.lineindent { cand } else { c.lineindent + 4 };
                }
            }
            if !cont && hascode {
                if stack.len == 0 {
                    top.anchored = true;
                    top.aold = oldindent;
                    top.anew = indent;
                } else {
                    stack[stack.len - 1].anchored = true;
                    stack[stack.len - 1].aold = oldindent;
                    stack[stack.len - 1].anew = indent;
                }
            }
        }

        if indent > 256 { indent = 256; }

        // Table cell detection for `[decl_kw...|readonly] ident : type [= ...]`.
        var prefix = i;
        while prefix < j && fmt_decl_keyword(items[prefix]) { prefix += 1; }
        if prefix + 2 < j && fmt_is_tok(items[prefix], FMT_TOK_IDENT) &&
            fmt_is_tok(items[prefix + 1], FMT_TOK_IDENT) && fmt_is_tok(items[prefix + 2], FMT_TOK_COLON) &&
            sh_bytes_eq(src[items[prefix].start..items[prefix].end], "readonly") {
            prefix += 1;
        }
        if !cont && hascode && prefix + 2 < j && fmt_is_tok(items[prefix], FMT_TOK_IDENT) &&
            fmt_is_tok(items[prefix + 1], FMT_TOK_COLON) && items[prefix + 2].kind == FMT_ITEM_TOKEN {
            L.cell0 = prefix + 2;
            var d: i64 = 0;
            var q = prefix + 2;
            while q < j && items[q].kind == FMT_ITEM_TOKEN {
                d -= fmt_closes(items[q]);
                if d < 0 || fmt_is_tok(items[q], FMT_TOK_SEMI) { break; }
                if d == 0 && fmt_is_tok(items[q], FMT_TOK_ASSIGN) {
                    L.cell1 = q;
                    break;
                }
                if fmt_is_opener(items[q]) { d += 1; }
                q += 1;
            }
            L.key_start = key_buf.len;
            sh_append_i64(key_buf, L.depth);
            key_buf.push(' ');
            sh_append_i64(key_buf, indent);
            for kq in i..prefix {
                key_buf.push(' ');
                key_buf.append(src[items[kq].start..items[kq].end]);
            }
            L.key_end = key_buf.len;
        }

        L.text_start = text_buf.len;
        sh_append_spaces(text_buf, indent);
        var col = indent;
        var lowest = stack.len;
        var delta = indent - oldindent;
        var has_prev = false;
        var prev_idx: i64 = 0;

        var depth0 = stack.len;
        var openindent = indent;
        let cur_anch2 = if stack.len == 0 { top.anchored } else { stack[stack.len - 1].anchored };
        let cur_anew2 = if stack.len == 0 { top.anew } else { stack[stack.len - 1].anew };
        let bodyindent = if !closerfirst && cont && cur_anch2 { cur_anew2 } else { indent };

        for k in i..j {
            let it = items[k];
            if it.kind == FMT_ITEM_LINE_COMMENT && k != i {
                L.comment_start = it.start;
                L.comment_end = it.end;
                L.commentold = it.oldcol;
                L.codeendold = it.oldcodeend;
                break;
            }
            if has_prev {
                let prev = items[prev_idx];
                var sp: i64 = 0;
                if it.kind == FMT_ITEM_TOKEN && prev.kind == FMT_ITEM_TOKEN {
                    sp = fmt_space(prev, it);
                } else {
                    sp = if it.space { 1 } else { 0 };
                }
                if sp == 0 && it.kind == FMT_ITEM_TOKEN && prev.kind == FMT_ITEM_TOKEN {
                    let prev_txt = if prev.comma { "," } else { src[prev.start..prev.end] };
                    if sh_format_glues(prev_txt, src[it.start..it.end]) {
                        sp = 1;
                    }
                }
                if it.kind == FMT_ITEM_TOKEN && fmt_is_tok(prev, FMT_TOK_SEMI) && it.oldcol > prev.oldcol + 2 {
                    let want = it.oldcol + delta - col;
                    if want > sp { sp = want; }
                }
                sp += pads[k];
                sh_append_spaces(text_buf, sp);
                col += sp;
            }
            let startcol = col;
            if L.cell0 == k { L.cellcol0 = col; }
            if L.cell1 == k { L.cellcol1 = col; }

            let it_text = src[it.start..it.end];
            if sh_find_byte(it_text, 0, '\n') >= 0 {
                let before_len = text_buf.len;
                let applied = fmt_shift(text_buf, it_text, delta, it.kind != FMT_ITEM_TOKEN);
                col = fmt_end_col(text_buf[before_len..text_buf.len], col);
                delta = applied;
            } else {
                text_buf.append(it_text);
                col = fmt_width_range(it_text, 0, it_text.len, col);
            }
            if it.comma {
                text_buf.push(',');
                col += 1;
            }
            if it.kind == FMT_ITEM_TOKEN {
                var cn = fmt_closes(it);
                while cn > 0 && stack.len > 0 {
                    if stack.len <= depth0 {
                        openindent = stack[stack.len - 1].lineindent;
                        depth0 = stack.len - 1;
                    }
                    stack.pop();
                    cn -= 1;
                }
                if stack.len < lowest { lowest = stack.len; }
                if fmt_is_opener(it) {
                    let last = k == lasttoken;
                    let is_blk = fmt_is_block_curly(it);
                    var lineindent = openindent;
                    if is_blk && (it.roles & FMT_R_FUNVAL) == 0 && bodyindent < lineindent {
                        lineindent = bodyindent;
                    }
                    stack.push(FmtOpen {
                        item:       k,
                        is_block:   is_blk,
                        hanging:    is_blk || last,
                        lineindent: lineindent,
                        oldcol:     it.oldcol,
                        newcol:     startcol,
                    });
                }
            }
            has_prev = true;
            prev_idx = k;
        }

        L.text_end = text_buf.len;
        L.delta = delta;
        L.codeend = col;
        if lowest < L.depth || stack.len != L.depth ||
            sh_find_byte(text_buf[L.text_start..L.text_end], 0, '\n') >= 0 {
            L.cell0 = -1;
            L.cell1 = -1;
        }
        prevhang = false;
        if hascode {
            let last_idx = lasttoken;
            let last = items[last_idx];
            let inblock = if stack.len == 0 { top.is_block } else { stack[stack.len - 1].is_block };
            let comma = last.comma || fmt_is_tok(last, FMT_TOK_COMMA);
            havecode = true;
            ended = fmt_is_tok(last, FMT_TOK_SEMI) || fmt_is_tok(last, FMT_TOK_RCURLY) ||
                fmt_is_opener(last) || (comma && !inblock) ||
                (fmt_is_tok(last, FMT_TOK_FATARROW) && inblock && stack.len > 0);
            prevhang = fmt_is_opener(last) && stack.len > 0 &&
                stack[stack.len - 1].item == last_idx && stack[stack.len - 1].hanging;
        }
        out.push(L);
        i = j;
    }
}

fn sh_format_layout(out_text: u8[>..]&, src: const u8[:], toks: const i64[:], err_out: u8[>..]&) -> bool {
    var items: FmtItem[>..] = [];
    if !fmt_collect(src, toks, items, err_out) {
        return false;
    }

    var pads: i64[>..] = [];
    pads.resize(items.len, 0);

    var lines:    FmtOutLine[>..] = [];
    var text_buf: u8[>..]         = [];
    var key_buf:  u8[>..]         = [];
    fmt_lines(src, items[..], pads[..], lines, text_buf, key_buf);

    // Gofmt-style table alignment for consecutive declaration lines.
    var any_pad = false;
    var a: i64 = 0;
    while a < lines.len {
        if lines[a].cell0 < 0 {
            a += 1;
            continue;
        }
        var b = a + 1;
        let key_a = key_buf[lines[a].key_start..lines[a].key_end];
        while b < lines.len && lines[b].cell0 >= 0 && lines[b].orignl == 1 &&
            sh_bytes_eq(key_buf[lines[b].key_start..lines[b].key_end], key_a) {
            b += 1;
        }
        if b - a >= 2 {
            var at: i64 = 0;
            for k in a..b {
                if lines[k].cellcol0 > at { at = lines[k].cellcol0; }
            }
            for k in a..b {
                if at > lines[k].cellcol0 {
                    pads[lines[k].cell0] = at - lines[k].cellcol0;
                    any_pad = true;
                }
            }
            var c = a;
            while c < b {
                if lines[c].cell1 < 0 {
                    c += 1;
                    continue;
                }
                var e = c + 1;
                while e < b && lines[e].cell1 >= 0 { e += 1; }
                if e - c >= 2 {
                    var eq: i64 = 0;
                    for k in c..e {
                        let m = lines[k].cellcol1 + pads[lines[k].cell0];
                        if m > eq { eq = m; }
                    }
                    for k in c..e {
                        let m = lines[k].cellcol1 + pads[lines[k].cell0];
                        if eq > m {
                            pads[lines[k].cell1] = eq - m;
                            any_pad = true;
                        }
                    }
                }
                c = e;
            }
        }
        a = b;
    }

    if any_pad {
        lines.clear();
        text_buf.clear();
        key_buf.clear();
        fmt_lines(src, items[..], pads[..], lines, text_buf, key_buf);
    }

    // Trailing comment column alignment.
    var commentcol: i64[>..] = [];
    commentcol.resize(lines.len, 0);
    var ca: i64 = 0;
    while ca < lines.len {
        if lines[ca].comment_end <= lines[ca].comment_start {
            ca += 1;
            continue;
        }
        var cb = ca + 1;
        while cb < lines.len && lines[cb].comment_end > lines[cb].comment_start &&
            lines[cb].orignl == 1 && lines[cb].depth == lines[ca].depth &&
            lines[cb].commentold == lines[ca].commentold {
            cb += 1;
        }
        if cb - ca >= 2 {
            var col: i64 = 0;
            for k in ca..cb {
                let c1 = lines[k].commentold + lines[k].delta;
                let c2 = lines[k].codeend + 1;
                if c1 > col { col = c1; }
                if c2 > col { col = c2; }
            }
            for k in ca..cb { commentcol[k] = col; }
        } else {
            let l = lines[ca];
            if l.commentold == l.codeendold + 1 {
                commentcol[ca] = l.codeend + 1;
            } else {
                let c1 = l.commentold + l.delta;
                let c2 = l.codeend + 1;
                commentcol[ca] = if c1 > c2 { c1 } else { c2 };
            }
        }
        ca = cb;
    }

    for k in 0..lines.len {
        let l = lines[k];
        sh_append_char_n(out_text, '\n', l.blank);
        out_text.append(text_buf[l.text_start..l.text_end]);
        if l.comment_end > l.comment_start {
            var gap = commentcol[k] - l.codeend;
            if gap < 1 { gap = 1; }
            sh_append_spaces(out_text, gap);
            out_text.append(src[l.comment_start..l.comment_end]);
        }
        out_text.push('\n');
    }
    true
}
