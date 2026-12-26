// Pure-K self-hosted compiler frontend — single-pass zero-copy flat-stream
// lexer matching src/lexer.h semantics, diagnostics, and error recovery.
//
// Performance design:
// - Scans the source buffer once into a flat 32-byte `Tok` array (`g_toks`).
// - Unescaped `"..."` strings are zero-copy (sliced directly from `src`).
// - Keywords use O(1) length + first-byte dispatch (`tok_keyword`), zero hash.
// - Backtracking in the parser is a single `i64` token-index save/restore.

import std;
import strutil;
import .token;

var g_toks:         Tok[>..<]        = [];
var g_lex_i64s:     i64[>..<]        = [];
var g_lex_f64s:     f64[>..<]        = [];
var g_lex_strs:     u8[>..<]         = [];
var g_lex_str_meta: LexStrMeta[>..<] = [];
var g_lex_docs:     LexSpan[>..<]    = [];
var g_lex_errs:     LexErr[>..<]     = [];

fn lex_reset() {
    g_toks.clear();
    g_lex_i64s.clear();
    g_lex_f64s.clear();
    g_lex_strs.clear();
    g_lex_str_meta.clear();
    g_lex_docs.clear();
    g_lex_errs.clear();
}

fn lex_is_ident_start(c: u8) -> bool {
    let lc = c | 32;
    return (lc >= 'a' && lc <= 'z') || c == '_';
}

fn lex_is_ident_cont(c: u8) -> bool {
    let lc = c | 32;
    return (lc >= 'a' && lc <= 'z') || (c >= '0' && c <= '9') || c == '_';
}

fn lex_is_hex(c: u8) -> bool {
    let lc = c | 32;
    return (c >= '0' && c <= '9') || (lc >= 'a' && lc <= 'f');
}

fn lex_hex_val(c: u8) -> u64 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'a' && c <= 'f' { return c - 'a' + 10; }
    return c - 'A' + 10;
}

fn lex_append_hex4_upper(out: u8[>..<]&, cp: u32) {
    let digits = "0123456789ABCDEF";
    if cp >= 0x10000 {
        if cp >= 0x100000 {
            out.push(digits[((cp >> 20) & 0xF) as i64]);
        }
        out.push(digits[((cp >> 16) & 0xF) as i64]);
    }
    out.push(digits[((cp >> 12) & 0xF) as i64]);
    out.push(digits[((cp >> 8) & 0xF) as i64]);
    out.push(digits[((cp >> 4) & 0xF) as i64]);
    out.push(digits[(cp & 0xF) as i64]);
}

// Formats the byte/UTF-8 character at `src[pos]` matching C++ QuotedCharAt.
fn lex_append_quoted_char_at(out: u8[>..<]&, src: const u8[:], pos: i64) {
    if pos >= src.len {
        out.append("byte 0");
        return;
    }
    let b0 = src[pos];
    let n = sh_utf8_seq_len(src, pos);
    if n == 0 {
        out.append("byte ");
        sh_append_i64(out, b0);
        return;
    }
    out.push('\'');
    out.append(src[pos..(pos + n)]);
    out.push('\'');
    if n == 1 {
        out.append(" (");
        sh_append_i64(out, b0);
        out.push(')');
        return;
    }
    var cp: u32 = b0 & ((0xFF as u32) >> ((n + 1) as u32));
    for i in 1..n {
        cp = (cp << 6) | ((src[pos + i] as u32) & 0x3F);
    }
    out.append(" (U+");
    lex_append_hex4_upper(out, cp);
    out.push(')');
}

fn lex_push_err(
    msg:          const u8[:],
    err_line:     u32,
    err_line_off: u32,
    caret:        u32,
    tok_off:      u32,
    curlies:      i32,
) {
    let msg_off = g_lex_strs.len as u32;
    g_lex_strs.append(msg);
    let msg_len = (g_lex_strs.len as u32) - msg_off;
    let err_idx = g_lex_errs.len as u32;
    g_lex_errs.push(LexErr {
        msg_off:  msg_off,
        msg_len:  msg_len,
        line:     err_line,
        line_off: err_line_off,
        caret:    caret,
        tok_off:  tok_off,
        tok_len:  0,
    });
    g_toks.push(Tok {
        kind:     TK_ERROR,
        flags:    0,
        off:      tok_off,
        len:      0,
        line:     err_line,
        line_off: err_line_off,
        aux:      err_idx,
        doc_idx:  0,
        curlies:  curlies,
    });
}

// Fast pure-K float parser for decimal (exact IEEE-754 via std::parse_flt)
// and C99 hex float spellings (without `_`).
fn lex_parse_f64_digits(buf: u8[:], is_hex: bool) -> f64 {
    if is_hex {
        // Format: 0x<hex>[.<hex>]p[+-]<dec>
        var i:   i64 = 2;
        var val: f64 = 0.0;
        while i < buf.len && buf[i] != '.' && buf[i] != 'p' && buf[i] != 'P' {
            val = val * 16.0 + lex_hex_val(buf[i]);
            i += 1;
        }
        if i < buf.len && buf[i] == '.' {
            i += 1;
            var scale: f64 = 1.0 / 16.0;
            while i < buf.len && buf[i] != 'p' && buf[i] != 'P' {
                val = val + lex_hex_val(buf[i]) * scale;
                scale = scale / 16.0;
                i += 1;
            }
        }
        var exp: i64 = 0;
        var eneg = false;
        if i < buf.len && (buf[i] == 'p' || buf[i] == 'P') {
            i += 1;
            if i < buf.len && buf[i] == '-' { eneg = true; i += 1; }
            else if i < buf.len && buf[i] == '+' { i += 1; }
            while i < buf.len {
                if exp < 100000 { exp = exp * 10 + (buf[i] - '0'); }
                i += 1;
            }
        }
        if eneg { exp = -exp; }
        var p = exp;
        while p > 0 {
            val = val * 2.0;
            p -= 1;
        }
        while p < 0 {
            val = val * 0.5;
            p += 1;
        }
        return val;
    }

    // Decimal float: exact IEEE-754 rounding via std::parse_flt
    let fv, _ = parse_flt(buf);
    return fv;
}

// Advances past a broken token identically to C++ Lexer::SkipBrokenToken.
fn lex_skip_broken(src: const u8[:], start: i64, p_in: i64, line_in: i64, line_off_in: i64) -> i64, i64, i64 {
    let n = src.len;
    var p = p_in;
    var line = line_in;
    var line_off = line_off_in;
    if start + 2 < n && src[start] == '"' && src[start + 1] == '"' && src[start + 2] == '"' {
        var q = start + 3;
        while q + 2 < n {
            if src[q] == '"' && src[q + 1] == '"' && src[q + 2] == '"' {
                var r = line_off;
                while r < q {
                    if src[r] == '\n' {
                        line += 1;
                        line_off = r + 1;
                    }
                    r += 1;
                }
                return q + 3, line, line_off;
            }
            q += 1;
        }
    }
    while p < n && src[p] != '\n' { p += 1; }
    return p, line, line_off;
}

// Decodes one character (possibly escaped) inside a char or string literal.
// Returns (ok, ch_val, new_p, err_msg_in_buf).
fn lex_escaped_char(src: const u8[:], p_in: i64, quote: u8, err_out: u8[>..<]&) -> bool, i64, i64 {
    let n = src.len;
    if p_in >= n || src[p_in] == '\n' || src[p_in] == 0 {
        err_out.append("unterminated ");
        if quote == '"' { err_out.append("string"); } else { err_out.append("character"); }
        err_out.append(" literal");
        return false, 0, p_in;
    }
    let c = src[p_in];
    var p = p_in + 1;
    if c != '\\' {
        return true, c, p;
    }
    if p >= n {
        err_out.append("unknown escape sequence: \\byte 0");
        return false, 0, p_in;
    }
    let e = src[p];
    p += 1;
    if e == 'n' { return true, '\n', p; }
    if e == 't' { return true, '\t', p; }
    if e == 'r' { return true, '\r', p; }
    if e == '0' { return true, 0, p; }
    if e == '\\' { return true, '\\', p; }
    if e == '"' { return true, '"', p; }
    if e == '\'' { return true, '\'', p; }
    if e == 'x' {
        if p + 1 >= n || !lex_is_hex(src[p]) || !lex_is_hex(src[p + 1]) {
            err_out.append("\\x escape requires two hex digits");
            return false, 0, p;
        }
        let v = ((lex_hex_val(src[p]) << 4) | lex_hex_val(src[p + 1])) as i64;
        return true, v, p + 2;
    }
    err_out.append("unknown escape sequence: \\");
    let seq_n = sh_utf8_seq_len(src, p_in + 1);
    if seq_n == 0 {
        lex_append_quoted_char_at(err_out, src, p_in + 1);
    } else {
        err_out.append(src[(p_in + 1)..(p_in + 1 + seq_n)]);
    }
    return false, 0, p_in;
}

// Scans `src` into `g_toks` without resetting existing lexer buffers (used by `lex_all`
// and by `parser.k` when parsing interpolated `f"..."` expressions).
fn lex_scan_into(src: const u8[:], init_line: i64) {
    let n = src.len;
    var p:        i64      = 0;
    var line:     i64      = init_line;
    var line_off: i64      = 0;
    var curlies:  i32      = 0;
    var numbuf:   u8[>..<] = [];
    var errbuf:   u8[>..<] = [];

    while true {
        var doc_start: i64 = -1;
        var doc_end:   i64 = -1;
        var doc_line:  i64 = 0;

        // Skip whitespace and comments, capturing any contiguous doc-comment run.
        var ws_done = false;
        var fatal_eof = false;
        while !ws_done {
            while p < n {
                let ch = src[p];
                if ch == ' ' || ch == '\t' {
                    p += 1;
                } else if ch == '\r' {
                    if p + 1 >= n || src[p + 1] != '\n' {
                        let at = p as u32;
                        lex_push_err(
                            "a carriage return without a line feed after it: line endings are LF or CRLF",
                            line as u32,
                            line_off as u32,
                            at,
                            at,
                            curlies,
                        );
                        p = n;
                        ws_done = true;
                        fatal_eof = true;
                        break;
                    }
                    p += 1;
                } else if ch == '\n' {
                    p += 1;
                    line += 1;
                    line_off = p;
                } else {
                    break;
                }
            }
            if fatal_eof { break; }
            if p + 1 < n && src[p] == '/' && src[p + 1] == '/' {
                let cstart = p;
                var own = true;
                var q = line_off;
                while q < cstart {
                    if src[q] != ' ' && src[q] != '\t' { own = false; break; }
                    q += 1;
                }
                if own && (doc_start < 0 || doc_line + 1 != line) {
                    doc_start = cstart;
                }
                p += 2;
                while p < n {
                    let ch = src[p];
                    if ch == '\n' || ch == '\r' { break; }
                    p += 1;
                }
                if own {
                    doc_end = p;
                    doc_line = line;
                }
                continue;
            }
            if p + 1 < n && src[p] == '/' && src[p + 1] == '*' {
                let cstart = p;
                let cline = line;
                let cline_off = line_off;
                p += 2;
                var nesting: i64 = 1;
                while nesting > 0 {
                    if p >= n {
                        lex_push_err(
                            "unterminated /* comment",
                            cline as u32,
                            cline_off as u32,
                            cstart as u32,
                            cstart as u32,
                            curlies,
                        );
                        ws_done = true;
                        fatal_eof = true;
                        break;
                    }
                    let bc = src[p];
                    p += 1;
                    if bc == '\n' {
                        line += 1;
                        line_off = p;
                    } else if bc == '*' && p < n && src[p] == '/' {
                        p += 1;
                        nesting -= 1;
                    } else if bc == '/' && p < n && src[p] == '*' {
                        p += 1;
                        nesting += 1;
                    }
                }
                if fatal_eof { break; }
                continue;
            }
            ws_done = true;
        }

        let start = p;
        let tok_line = line;
        let tok_line_off = line_off;
        var doc_idx: u32 = 0;
        if doc_start >= 0 && doc_line + 1 == tok_line {
            g_lex_docs.push(LexSpan { off: doc_start as u32, len: (doc_end - doc_start) as u32 });
            doc_idx = g_lex_docs.len as u32;
        }

        if p >= n {
            g_toks.push(Tok {
                kind:     TK_EOF,
                flags:    0,
                off:      start as u32,
                len:      0,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      0,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            return;
        }

        let c = src[p];
        p += 1;

        if c == 0 {
            lex_push_err("NUL character in source", tok_line as u32, tok_line_off as u32,
                         start as u32, start as u32, curlies);
            let np, nl, nlo = lex_skip_broken(src, start, p, line, line_off);
            p = np; line = nl; line_off = nlo;
            continue;
        }

        // Interpolated string literal: f"..." (contextual: only when `f` is immediately followed by `"`).
        if c == 'f' && p < n && src[p] == '"' && !(p + 2 < n && src[p + 1] == '"' && src[p + 2] == '"') {
            p += 1; // consume opening '"'
            var f_depth: i32 = 0;
            var f_in_str = false;
            var f_in_chr = false;
            var f_closed = false;
            while p < n {
                let ch = src[p];
                if ch == '\n' || ch == 0 { break; }
                if f_depth == 0 {
                    if ch == '"' {
                        p += 1;
                        f_closed = true;
                        break;
                    }
                    if ch == '\\' {
                        p += 1;
                        if p < n && src[p] != '\n' && src[p] != 0 { p += 1; }
                        continue;
                    }
                    if ch == '{' {
                        if p + 1 < n && src[p + 1] == '{' {
                            p += 2;
                            continue;
                        }
                        f_depth = 1;
                        p += 1;
                        continue;
                    }
                    if ch == '}' {
                        if p + 1 < n && src[p + 1] == '}' {
                            p += 2;
                            continue;
                        }
                        p += 1;
                        continue;
                    }
                    p += 1;
                } else {
                    if f_in_str {
                        if ch == '\\' {
                            p += 1;
                            if p < n && src[p] != '\n' && src[p] != 0 { p += 1; }
                            continue;
                        }
                        if ch == '"' { f_in_str = false; }
                        p += 1;
                    } else if f_in_chr {
                        if ch == '\\' {
                            p += 1;
                            if p < n && src[p] != '\n' && src[p] != 0 { p += 1; }
                            continue;
                        }
                        if ch == '\'' { f_in_chr = false; }
                        p += 1;
                    } else {
                        if ch == '"' { f_in_str = true; }
                        else if ch == '\'' { f_in_chr = true; }
                        else if ch == '{' { f_depth += 1; }
                        else if ch == '}' { f_depth -= 1; }
                        p += 1;
                    }
                }
            }
            if !f_closed {
                lex_push_err("unterminated f-string literal", tok_line as u32, tok_line_off as u32,
                             start as u32, start as u32, curlies);
                let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                p = sp; line = sl; line_off = slo;
                continue;
            }
            g_toks.push(Tok {
                kind:     TK_STRLIT,
                flags:    TF_FSTR,
                off:      start as u32,
                len:      (p - start) as u32,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      0,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            continue;
        }

        // Fast path: identifiers & keywords (most frequent token class in K source).
        if lex_is_ident_start(c) {
            while p < n {
                if !lex_is_ident_cont(src[p]) { break; }
                p += 1;
            }
            let kind = tok_keyword(src[start..p]);
            g_toks.push(Tok {
                kind:     kind,
                flags:    0,
                off:      start as u32,
                len:      (p - start) as u32,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      0,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            continue;
        }

        // Single-character punctuation & multi-character operators (O(1) jump table).
        let simple_kind: u8 = match c {
            '(' => TK_LPAREN,
            ')' => TK_RPAREN,
            '[' => TK_LBRACKET,
            ']' => TK_RBRACKET,
            '{' => { curlies += 1; TK_LCURLY },
            '}' => { curlies -= 1; TK_RCURLY },
            ',' => TK_COMMA,
            ';' => TK_SEMI,
            '@' => TK_AT,
            '~' => TK_BITNOT,
            ':' => {
                if p < n && src[p] == ':' { p += 1; TK_COLONCOLON } else { TK_COLON }
            },
            '?' => {
                if p < n && src[p] == '.' { p += 1; TK_QDOT }
                else if p < n && src[p] == '?' { p += 1; TK_QQUESTION }
                else { TK_QUESTION }
            },
            '.' => {
                if p < n && src[p] == '.' { p += 1; TK_DOTDOT }
                else if p + 1 < n && src[p] == '=' && src[p + 1] == '=' { p += 2; TK_DOTEQ }
                else if p + 1 < n && src[p] == '!' && src[p + 1] == '=' { p += 2; TK_DOTNEQ }
                else if p < n && src[p] == '=' { p += 1; TK_DOTASSIGN }
                else { TK_DOT }
            },
            '+' => {
                if p < n && src[p] == '+' { p += 1; TK_INC }
                else if p < n && src[p] == '=' { p += 1; TK_PLUSEQ }
                else { TK_PLUS }
            },
            '-' => {
                if p < n && src[p] == '-' { p += 1; TK_DEC }
                else if p < n && src[p] == '=' { p += 1; TK_MINUSEQ }
                else if p < n && src[p] == '>' { p += 1; TK_ARROW }
                else { TK_MINUS }
            },
            '*' => {
                if p < n && src[p] == '=' { p += 1; TK_MULEQ } else { TK_MUL }
            },
            '/' => {
                if p < n && src[p] == '=' { p += 1; TK_DIVEQ } else { TK_DIV }
            },
            '%' => {
                if p < n && src[p] == '=' { p += 1; TK_MODEQ } else { TK_MOD }
            },
            '=' => {
                if p < n && src[p] == '=' { p += 1; TK_EQ }
                else if p < n && src[p] == '>' { p += 1; TK_FATARROW }
                else { TK_ASSIGN }
            },
            '!' => {
                if p < n && src[p] == '=' { p += 1; TK_NEQ } else { TK_NOT }
            },
            '<' => {
                if p < n && src[p] == '=' { p += 1; TK_LTEQ }
                else if p + 1 < n && src[p] == '<' && src[p + 1] == '=' { p += 2; TK_SHLEQ }
                else if p < n && src[p] == '<' { p += 1; TK_SHL }
                else { TK_LT }
            },
            '>' => {
                if p < n && src[p] == '=' { p += 1; TK_GTEQ }
                else if p + 1 < n && src[p] == '>' && src[p + 1] == '=' { p += 2; TK_SHREQ }
                else if p < n && src[p] == '>' { p += 1; TK_SHR }
                else { TK_GT }
            },
            '&' => {
                if p < n && src[p] == '&' { p += 1; TK_ANDAND }
                else if p < n && src[p] == '=' { p += 1; TK_ANDEQ }
                else { TK_BITAND }
            },
            '|' => {
                if p < n && src[p] == '|' { p += 1; TK_OROR }
                else if p < n && src[p] == '=' { p += 1; TK_OREQ }
                else { TK_BITOR }
            },
            '^' => {
                if p < n && src[p] == '=' { p += 1; TK_XOREQ } else { TK_XOR }
            },
            _ => 255,
        };

        if simple_kind != 255 {
            g_toks.push(Tok {
                kind:     simple_kind,
                flags:    0,
                off:      start as u32,
                len:      (p - start) as u32,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      0,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            continue;
        }

        // Character literal: 'x'
        if c == '\'' {
            errbuf.clear();
            let ok, ch_val, np = lex_escaped_char(src, p, '\'', errbuf);
            if !ok {
                lex_push_err(errbuf[..], tok_line as u32, tok_line_off as u32,
                             start as u32, start as u32, curlies);
                let sp, sl, slo = lex_skip_broken(src, start, np, line, line_off);
                p = sp; line = sl; line_off = slo;
                continue;
            }
            p = np;
            if p >= n || src[p] != '\'' {
                lex_push_err("expected closing ' of character literal", tok_line as u32, tok_line_off as u32,
                             start as u32, start as u32, curlies);
                let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                p = sp; line = sl; line_off = slo;
                continue;
            }
            p += 1;
            let aux = g_lex_i64s.len as u32;
            g_lex_i64s.push(ch_val);
            g_toks.push(Tok {
                kind:     TK_INTLIT,
                flags:    0,
                off:      start as u32,
                len:      (p - start) as u32,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      aux,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            continue;
        }

        // String literal: "..." or raw """..."""
        if c == '"' {
            if p + 1 < n && src[p] == '"' && src[p + 1] == '"' {
                // Raw """ string
                p += 2;
                var q = p;
                while q < n && (src[q] == ' ' || src[q] == '\t' || src[q] == '\r') { q += 1; }
                let multiline = q < n && src[q] == '\n';
                let str_off = g_lex_strs.len as u32;
                if !multiline {
                    var failed = false;
                    while true {
                        if p + 2 < n && src[p] == '"' && src[p + 1] == '"' && src[p + 2] == '"' {
                            p += 3;
                            break;
                        }
                        if p >= n || src[p] == 0 {
                            let drop_n = (g_lex_strs.len as u32) - str_off;
                            if drop_n > 0 { g_lex_strs.pop_n(drop_n as i64); }
                            lex_push_err("unterminated \"\"\" string", tok_line as u32, tok_line_off as u32,
                                         start as u32, start as u32, curlies);
                            failed = true;
                            break;
                        }
                        if src[p] == '\n' || (src[p] == '\r' && p + 1 < n && src[p + 1] == '\n') {
                            let drop_n = (g_lex_strs.len as u32) - str_off;
                            if drop_n > 0 { g_lex_strs.pop_n(drop_n as i64); }
                            lex_push_err("a multi-line string's text starts on the line after its opening \"\"\"",
                                         tok_line as u32, tok_line_off as u32,
                                         start as u32, start as u32, curlies);
                            failed = true;
                            break;
                        }
                        g_lex_strs.push(src[p]);
                        p += 1;
                    }
                    if failed {
                        let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                        p = sp; line = sl; line_off = slo;
                        continue;
                    }
                    let meta_idx = g_lex_str_meta.len as u32;
                    g_lex_str_meta.push(LexStrMeta {
                        str_off:      str_off,
                        str_len:      (g_lex_strs.len as u32) - str_off,
                        end_line:     line as u32,
                        end_line_off: line_off as u32,
                    });
                    g_toks.push(Tok {
                        kind:     TK_STRLIT,
                        flags:    TF_DECODED,
                        off:      start as u32,
                        len:      (p - start) as u32,
                        line:     tok_line as u32,
                        line_off: tok_line_off as u32,
                        aux:      meta_idx,
                        doc_idx:  doc_idx,
                        curlies:  curlies,
                    });
                    continue;
                }

                // Multiline """ string
                let first = q + 1;
                var close = first;
                var found_close = false;
                while close + 2 < n {
                    if src[close] == '"' && src[close + 1] == '"' && src[close + 2] == '"' {
                        found_close = true;
                        break;
                    }
                    close += 1;
                }
                if !found_close {
                    lex_push_err("unterminated \"\"\" string", tok_line as u32, tok_line_off as u32,
                                 start as u32, start as u32, curlies);
                    let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }
                var close_start = close;
                while close_start > first && src[close_start - 1] != '\n' { close_start -= 1; }
                let margin_len = close - close_start;
                var margin_ok = true;
                var mi: i64 = 0;
                while mi < margin_len {
                    let mc = src[close_start + mi];
                    if mc != ' ' && mc != '\t' { margin_ok = false; break; }
                    mi += 1;
                }
                if !margin_ok {
                    var nl_count: i64 = 0;
                    var ci = first;
                    while ci < close_start {
                        if src[ci] == '\n' { nl_count += 1; }
                        ci += 1;
                    }
                    lex_push_err(
                        "only indentation may come before the closing \"\"\" of a multi-line string",
                        (line + 1 + nl_count) as u32,
                        close_start as u32,
                        close as u32,
                        start as u32,
                        curlies,
                    );
                    let sp, sl, slo = lex_skip_broken(src, start, close + 3, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }

                line += 1;
                var l = first;
                var bad_line = false;
                while l < close_start {
                    line_off = l;
                    var e = l;
                    while e < n && src[e] != '\n' { e += 1; }
                    var te = e;
                    if te > l && src[te - 1] == '\r' { te -= 1; }
                    if l != first { g_lex_strs.push('\n'); }
                    let tlen = te - l;
                    var has_margin = tlen >= margin_len;
                    if has_margin {
                        var k: i64 = 0;
                        while k < margin_len {
                            if src[l + k] != src[close_start + k] { has_margin = false; break; }
                            k += 1;
                        }
                    }
                    if has_margin {
                        g_lex_strs.append(src[(l + margin_len)..te]);
                    } else {
                        var non_ws = false;
                        var k = l;
                        while k < te {
                            if src[k] != ' ' && src[k] != '\t' { non_ws = true; break; }
                            k += 1;
                        }
                        if non_ws {
                            var bad = l;
                            while (bad - l) < margin_len && bad < te && src[bad] == src[close_start + (bad - l)] {
                                bad += 1;
                            }
                            let drop_n = (g_lex_strs.len as u32) - str_off;
                            if drop_n > 0 { g_lex_strs.pop_n(drop_n as i64); }
                            lex_push_err(
                                "a line of a multi-line string must start with the indentation of its closing \"\"\"",
                                line as u32,
                                l as u32,
                                bad as u32,
                                start as u32,
                                curlies,
                            );
                            let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                            p = sp; line = sl; line_off = slo;
                            bad_line = true;
                            break;
                        }
                    }
                    l = e + 1;
                    line += 1;
                }
                if bad_line { continue; }
                line_off = close_start;
                p = close + 3;
                let meta_idx = g_lex_str_meta.len as u32;
                g_lex_str_meta.push(LexStrMeta {
                    str_off:      str_off,
                    str_len:      (g_lex_strs.len as u32) - str_off,
                    end_line:     line as u32,
                    end_line_off: line_off as u32,
                });
                g_toks.push(Tok {
                    kind:     TK_STRLIT,
                    flags:    TF_DECODED | TF_MULTILINE,
                    off:      start as u32,
                    len:      (p - start) as u32,
                    line:     tok_line as u32,
                    line_off: tok_line_off as u32,
                    aux:      meta_idx,
                    doc_idx:  doc_idx,
                    curlies:  curlies,
                });
                continue;
            }

            // Regular "..." string: fast zero-copy scan until '"' or '\\' or '\n'/EOF.
            let body_start = p;
            var has_escape = false;
            while p < n {
                let ch = src[p];
                if ch == '"' || ch == '\\' || ch == '\n' || ch == 0 { break; }
                p += 1;
            }
            if p < n && src[p] == '"' {
                // Zero-copy fast path!
                p += 1;
                g_toks.push(Tok {
                    kind:     TK_STRLIT,
                    flags:    0,
                    off:      start as u32,
                    len:      (p - start) as u32,
                    line:     tok_line as u32,
                    line_off: tok_line_off as u32,
                    aux:      0,
                    doc_idx:  doc_idx,
                    curlies:  curlies,
                });
                continue;
            }

            // Slow path (escape or unterminated).
            let str_off = g_lex_strs.len as u32;
            if p > body_start { g_lex_strs.append(src[body_start..p]); }
            var str_failed = false;
            while true {
                if p < n && src[p] == '"' {
                    p += 1;
                    break;
                }
                errbuf.clear();
                let ok, ch_val, np = lex_escaped_char(src, p, '"', errbuf);
                if !ok {
                    let drop_n = (g_lex_strs.len as u32) - str_off;
                    if drop_n > 0 { g_lex_strs.pop_n(drop_n as i64); }
                    lex_push_err(errbuf[..], tok_line as u32, tok_line_off as u32,
                                 start as u32, start as u32, curlies);
                    let sp, sl, slo = lex_skip_broken(src, start, np, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    str_failed = true;
                    break;
                }
                g_lex_strs.push(ch_val as u8);
                p = np;
                has_escape = true;
            }
            if str_failed { continue; }
            let meta_idx = g_lex_str_meta.len as u32;
            g_lex_str_meta.push(LexStrMeta {
                str_off:      str_off,
                str_len:      (g_lex_strs.len as u32) - str_off,
                end_line:     line as u32,
                end_line_off: line_off as u32,
            });
            let _ = has_escape;
            g_toks.push(Tok {
                kind:     TK_STRLIT,
                flags:    TF_DECODED,
                off:      start as u32,
                len:      (p - start) as u32,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      meta_idx,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            continue;
        }

        // Numeric literals (int, hex int, decimal float, C99 hex float).
        if sh_is_digit(c) {
            numbuf.clear();
            var num_failed = false;

            if c == '0' && p < n && (src[p] == 'x' || src[p] == 'X') {
                p += 1;
                numbuf.append("0x");
                let num_start = p;
                while p < n && (lex_is_hex(src[p]) || src[p] == '_') {
                    if src[p] == '_' {
                        if p <= num_start || !lex_is_hex(src[p - 1]) || p + 1 >= n || !lex_is_hex(src[p + 1]) {
                            lex_push_err("invalid numeric separator", tok_line as u32, tok_line_off as u32,
                                         start as u32, start as u32, curlies);
                            num_failed = true;
                            break;
                        }
                    } else {
                        numbuf.push(src[p]);
                    }
                    p += 1;
                }
                if num_failed {
                    let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }
                if p == num_start {
                    lex_push_err("hex digits expected after 0x", tok_line as u32, tok_line_off as u32,
                                 start as u32, start as u32, curlies);
                    let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }
                var is_hex_float = false;
                if p + 1 < n && src[p] == '.' && lex_is_hex(src[p + 1]) {
                    is_hex_float = true;
                    numbuf.push('.');
                    p += 1;
                    let fstart = p;
                    while p < n && (lex_is_hex(src[p]) || src[p] == '_') {
                        if src[p] == '_' {
                            if p <= fstart || !lex_is_hex(src[p - 1]) || p + 1 >= n || !lex_is_hex(src[p + 1]) {
                                lex_push_err("invalid numeric separator", tok_line as u32, tok_line_off as u32,
                                             start as u32, start as u32, curlies);
                                num_failed = true;
                                break;
                            }
                        } else {
                            numbuf.push(src[p]);
                        }
                        p += 1;
                    }
                    if num_failed {
                        let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                        p = sp; line = sl; line_off = slo;
                        continue;
                    }
                }
                if p < n && (src[p] == 'p' || src[p] == 'P') {
                    is_hex_float = true;
                    numbuf.push('p');
                    p += 1;
                    if p < n && (src[p] == '+' || src[p] == '-') {
                        numbuf.push(src[p]);
                        p += 1;
                    }
                    if p >= n || !sh_is_digit(src[p]) {
                        lex_push_err("exponent digits expected in hex float", tok_line as u32, tok_line_off as u32,
                                     start as u32, start as u32, curlies);
                        let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                        p = sp; line = sl; line_off = slo;
                        continue;
                    }
                    let estart = p;
                    while p < n && (sh_is_digit(src[p]) || src[p] == '_') {
                        if src[p] == '_' {
                            if p <= estart || !sh_is_digit(src[p - 1]) || p + 1 >= n || !sh_is_digit(src[p + 1]) {
                                lex_push_err("invalid numeric separator", tok_line as u32, tok_line_off as u32,
                                             start as u32, start as u32, curlies);
                                num_failed = true;
                                break;
                            }
                        } else {
                            numbuf.push(src[p]);
                        }
                        p += 1;
                    }
                    if num_failed {
                        let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                        p = sp; line = sl; line_off = slo;
                        continue;
                    }
                } else if is_hex_float {
                    lex_push_err("hex float requires a p exponent", tok_line as u32, tok_line_off as u32,
                                 start as u32, start as u32, curlies);
                    let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }
                if is_hex_float {
                    let fv = lex_parse_f64_digits(numbuf[..], true);
                    let aux = g_lex_f64s.len as u32;
                    g_lex_f64s.push(fv);
                    g_toks.push(Tok {
                        kind:     TK_FLTLIT,
                        flags:    0,
                        off:      start as u32,
                        len:      (p - start) as u32,
                        line:     tok_line as u32,
                        line_off: tok_line_off as u32,
                        aux:      aux,
                        doc_idx:  doc_idx,
                        curlies:  curlies,
                    });
                    continue;
                }
                // Parse base-16 u64 with overflow check
                var acc: u64 = 0;
                var ovf = false;
                var di: i64 = 2;
                while di < numbuf.len {
                    if acc > 0x0FFFFFFFFFFFFFFF { ovf = true; break; }
                    acc = (acc << 4) | lex_hex_val(numbuf[di]);
                    di += 1;
                }
                if ovf {
                    lex_push_err("hex literal too large for 64 bits", tok_line as u32, tok_line_off as u32,
                                 start as u32, start as u32, curlies);
                    let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }
                let ival = acc as! i64;
                let flags: u8 = if ival < 0 { TF_IUNS } else { 0 };
                let aux = g_lex_i64s.len as u32;
                g_lex_i64s.push(ival);
                g_toks.push(Tok {
                    kind:     TK_INTLIT,
                    flags:    flags,
                    off:      start as u32,
                    len:      (p - start) as u32,
                    line:     tok_line as u32,
                    line_off: tok_line_off as u32,
                    aux:      aux,
                    doc_idx:  doc_idx,
                    curlies:  curlies,
                });
                continue;
            }

            // Decimal int / float
            numbuf.push(c);
            while p < n && (sh_is_digit(src[p]) || src[p] == '_') {
                if src[p] == '_' {
                    if !sh_is_digit(src[p - 1]) || p + 1 >= n || !sh_is_digit(src[p + 1]) {
                        lex_push_err("invalid numeric separator", tok_line as u32, tok_line_off as u32,
                                     start as u32, start as u32, curlies);
                        num_failed = true;
                        break;
                    }
                } else {
                    numbuf.push(src[p]);
                }
                p += 1;
            }
            if num_failed {
                let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                p = sp; line = sl; line_off = slo;
                continue;
            }
            var is_float = p + 1 < n && src[p] == '.' && sh_is_digit(src[p + 1]);
            if is_float {
                numbuf.push('.');
                p += 1;
                while p < n && (sh_is_digit(src[p]) || src[p] == '_') {
                    if src[p] == '_' {
                        if !sh_is_digit(src[p - 1]) || p + 1 >= n || !sh_is_digit(src[p + 1]) {
                            lex_push_err("invalid numeric separator", tok_line as u32, tok_line_off as u32,
                                         start as u32, start as u32, curlies);
                            num_failed = true;
                            break;
                        }
                    } else {
                        numbuf.push(src[p]);
                    }
                    p += 1;
                }
                if num_failed {
                    let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                    p = sp; line = sl; line_off = slo;
                    continue;
                }
            }
            if p < n && (src[p] == 'e' || src[p] == 'E') &&
               ((p + 1 < n && sh_is_digit(src[p + 1])) ||
                (p + 2 < n && (src[p + 1] == '+' || src[p + 1] == '-') && sh_is_digit(src[p + 2]))) {
                   is_float = true;
                   numbuf.push('e');
                   p += 1;
                   if p < n && (src[p] == '+' || src[p] == '-') {
                       numbuf.push(src[p]);
                       p += 1;
                   }
                   while p < n && (sh_is_digit(src[p]) || src[p] == '_') {
                       if src[p] == '_' {
                           if !sh_is_digit(src[p - 1]) || p + 1 >= n || !sh_is_digit(src[p + 1]) {
                               lex_push_err("invalid numeric separator", tok_line as u32, tok_line_off as u32,
                                            start as u32, start as u32, curlies);
                               num_failed = true;
                               break;
                           }
                       } else {
                           numbuf.push(src[p]);
                       }
                       p += 1;
                   }
                   if num_failed {
                       let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                       p = sp; line = sl; line_off = slo;
                       continue;
                   }
               }
            if is_float {
                let fv = lex_parse_f64_digits(numbuf[..], false);
                let aux = g_lex_f64s.len as u32;
                g_lex_f64s.push(fv);
                g_toks.push(Tok {
                    kind:     TK_FLTLIT,
                    flags:    0,
                    off:      start as u32,
                    len:      (p - start) as u32,
                    line:     tok_line as u32,
                    line_off: tok_line_off as u32,
                    aux:      aux,
                    doc_idx:  doc_idx,
                    curlies:  curlies,
                });
                continue;
            }
            let ok, acc = sh_parse_u64_dec(numbuf[..]);
            if !ok {
                errbuf.clear();
                errbuf.append("integer literal too large for 64 bits: ");
                errbuf.append(numbuf[..]);
                lex_push_err(errbuf[..], tok_line as u32, tok_line_off as u32,
                             start as u32, start as u32, curlies);
                let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
                p = sp; line = sl; line_off = slo;
                continue;
            }
            let ival = acc as! i64;
            let flags: u8 = if ival < 0 { TF_IUNS } else { 0 };
            let aux = g_lex_i64s.len as u32;
            g_lex_i64s.push(ival);
            g_toks.push(Tok {
                kind:     TK_INTLIT,
                flags:    flags,
                off:      start as u32,
                len:      (p - start) as u32,
                line:     tok_line as u32,
                line_off: tok_line_off as u32,
                aux:      aux,
                doc_idx:  doc_idx,
                curlies:  curlies,
            });
            continue;
        }

        // Illegal character
        errbuf.clear();
        errbuf.append("illegal character: ");
        lex_append_quoted_char_at(errbuf, src, start);
        lex_push_err(errbuf[..], tok_line as u32, tok_line_off as u32,
                     start as u32, start as u32, curlies);
        let sp, sl, slo = lex_skip_broken(src, start, p, line, line_off);
        p = sp; line = sl; line_off = slo;
    }
}

// Scans the entire source slice into `g_toks` in a single linear pass.
fn lex_all(src: const u8[:]) {
    lex_reset();
    lex_scan_into(src, 1);
}

// Helper: returns decoded string literal bytes for token `t`.
fn lex_tok_str_val(src: const u8[:], t: Tok) -> const u8[:] {
    if (t.flags & TF_DECODED) != 0 {
        let m = g_lex_str_meta[t.aux as i64];
        return g_lex_strs[(m.str_off as i64)..((m.str_off + m.str_len) as i64)];
    }
    let s = (t.off as i64) + 1;
    let e = (t.off as i64) + t.len - 1;
    return src[s..e];
}

// Helper: returns raw source spelling of token `t`.
fn lex_tok_raw(src: const u8[:], t: Tok) -> const u8[:] {
    return src[(t.off as i64)..((t.off + t.len) as i64)];
}

// Helper: returns doc comment slice for token `t` (empty if none).
fn lex_tok_doc(src: const u8[:], t: Tok) -> const u8[:] {
    if t.doc_idx == 0 { return ""; }
    let sp = g_lex_docs[(t.doc_idx as i64) - 1];
    return src[(sp.off as i64)..((sp.off + sp.len) as i64)];
}
