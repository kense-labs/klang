// Pure-K self-hosted compiler frontend — token kinds, compact 32-byte token
// representation, operator precedence, and O(1) length-switched keyword lookup.

import strutil;

// Misc tokens (matching src/lexer.h TOKENS_MISC)
const TK_EOF:    u8 = 0;
const TK_IDENT:  u8 = 1;
const TK_INTLIT: u8 = 2;
const TK_FLTLIT: u8 = 3;
const TK_STRLIT: u8 = 4;

// Punctuation & operators (matching src/lexer.h TOKENS_PUNCT)
const TK_LPAREN:     u8 = 5;
const TK_RPAREN:     u8 = 6;
const TK_LBRACKET:   u8 = 7;
const TK_RBRACKET:   u8 = 8;
const TK_LCURLY:     u8 = 9;
const TK_RCURLY:     u8 = 10;
const TK_COMMA:      u8 = 11;
const TK_SEMI:       u8 = 12;
const TK_COLON:      u8 = 13;
const TK_QUESTION:   u8 = 14;
const TK_QDOT:       u8 = 15;
const TK_QQUESTION:  u8 = 16;
const TK_AT:         u8 = 17;
const TK_COLONCOLON: u8 = 18;
const TK_DOT:        u8 = 19;
const TK_DOTDOT:     u8 = 20;
const TK_DOTASSIGN:  u8 = 21;
const TK_DOTEQ:      u8 = 22;
const TK_DOTNEQ:     u8 = 23;
const TK_PLUS:       u8 = 24;
const TK_MINUS:      u8 = 25;
const TK_MUL:        u8 = 26;
const TK_DIV:        u8 = 27;
const TK_MOD:        u8 = 28;
const TK_PLUSEQ:     u8 = 29;
const TK_MINUSEQ:    u8 = 30;
const TK_MULEQ:      u8 = 31;
const TK_DIVEQ:      u8 = 32;
const TK_MODEQ:      u8 = 33;
const TK_ANDEQ:      u8 = 34;
const TK_OREQ:       u8 = 35;
const TK_XOREQ:      u8 = 36;
const TK_INC:        u8 = 37;
const TK_DEC:        u8 = 38;
const TK_ASSIGN:     u8 = 39;
const TK_EQ:         u8 = 40;
const TK_NEQ:        u8 = 41;
const TK_LT:         u8 = 42;
const TK_GT:         u8 = 43;
const TK_LTEQ:       u8 = 44;
const TK_GTEQ:       u8 = 45;
const TK_SHL:        u8 = 46;
const TK_SHR:        u8 = 47;
const TK_SHLEQ:      u8 = 48;
const TK_SHREQ:      u8 = 49;
const TK_NOT:        u8 = 50;
const TK_BITNOT:     u8 = 51;
const TK_BITAND:     u8 = 52;
const TK_BITOR:      u8 = 53;
const TK_XOR:        u8 = 54;
const TK_ANDAND:     u8 = 55;
const TK_OROR:       u8 = 56;
const TK_ARROW:      u8 = 57;
const TK_FATARROW:   u8 = 58;

// Keywords (matching src/lexer.h TOKENS_KEYWORDS)
const TK_IMPORT:    u8 = 59;
const TK_NAMESPACE: u8 = 60;
const TK_STRUCT:    u8 = 61;
const TK_ENUM:      u8 = 62;
const TK_TYPE:      u8 = 63;
const TK_FN:        u8 = 64;
const TK_THREADFN:  u8 = 65;
const TK_EXPORT:    u8 = 66;
const TK_SIMD:      u8 = 67;
const TK_RECURSIVE: u8 = 68;
const TK_LET:       u8 = 69;
const TK_VAR:       u8 = 70;
const TK_EXTERN:    u8 = 71;
const TK_CONST:     u8 = 72;
const TK_PAD:       u8 = 73;
const TK_REUSABLE:  u8 = 74;
const TK_IF:        u8 = 75;
const TK_ELSE:      u8 = 76;
const TK_WHILE:     u8 = 77;
const TK_FOR:       u8 = 78;
const TK_IN:        u8 = 79;
const TK_LOOP:      u8 = 80;
const TK_BLOCK:     u8 = 81;
const TK_GUARD:     u8 = 82;
const TK_MATCH:     u8 = 83;
const TK_DEFER:     u8 = 84;
const TK_RETURN:    u8 = 85;
const TK_BREAK:     u8 = 86;
const TK_CONTINUE:  u8 = 87;
const TK_AS:        u8 = 88;
const TK_TRUE:      u8 = 89;
const TK_FALSE:     u8 = 90;
const TK_NULLLIT:   u8 = 91;
const TK_SELF:      u8 = 92;

// Primitive type keywords (contiguous range TK_TBOOL..TK_TF64)
const TK_TBOOL:   u8 = 93;
const TK_TVARINT: u8 = 94;
const TK_TI8:     u8 = 95;
const TK_TI16:    u8 = 96;
const TK_TI32:    u8 = 97;
const TK_TI64:    u8 = 98;
const TK_TU8:     u8 = 99;
const TK_TU16:    u8 = 100;
const TK_TU32:    u8 = 101;
const TK_TU64:    u8 = 102;
const TK_TF32:    u8 = 103;
const TK_TF64:    u8 = 104;

// Lexer error sentinel token (enables single-pass lexing with exact recovery).
const TK_ERROR: u8 = 105;

// Token flags
const TF_IUNS:      u8 = 1; // TK_INTLIT > i64.max (unsigned u64 constant)
const TF_MULTILINE: u8 = 2; // TK_STRLIT: multi-line """ string
const TF_DECODED:   u8 = 4; // TK_STRLIT: decoded bytes live in g_lex_strs (aux -> LexStrMeta)
const TF_FSTR:      u8 = 8; // TK_STRLIT: interpolated f"..." string literal (raw body scanned by parser)

// Formatter token roles (matching src/parser.h TokenRole)
const TR_ANGLE_OPEN:   u16 = 1;
const TR_ANGLE_CLOSE:  u16 = 2;
const TR_GLUE:         u16 = 4;
const TR_TYPE_POSTFIX: u16 = 8;
const TR_UNARY:        u16 = 16;
const TR_GLUE_LEFT:    u16 = 32;
const TR_LIST:         u16 = 64;
const TR_FUNVAL:       u16 = 128;
const TR_USING:        u16 = 256;

// Compact 32-byte token record (2 tokens per 64-byte cache line).
struct Tok {
    kind:     u8  = 0,
    flags:    u8  = 0,
    _pad:     u16 = 0,
    off:      u32 = 0, // Byte offset of token start in source.
    len:      u32 = 0, // Byte length of raw token spelling in source.
    line:     u32 = 1, // 1-based line number of token start.
    line_off: u32 = 0, // Byte offset of token's line start in source.
    aux:      u32 = 0, // Payload index (int/flt/str/err pool).
    doc_idx:  u32 = 0, // 1-based index into g_lex_docs (0 = no doc comment).
    curlies:  i32 = 0, // Open '{' minus '}' AFTER this token.
}

struct LexSpan {
    off: u32 = 0,
    len: u32 = 0,
}

struct LexStrMeta {
    str_off:      u32 = 0, // Offset in g_lex_strs (decoded UTF-8/byte contents)
    str_len:      u32 = 0,
    end_line:     u32 = 1, // Line at one-past-end of raw token
    end_line_off: u32 = 0, // Byte offset of end_line start in source
}

struct LexErr {
    msg_off:  u32 = 0, // Offset in g_lex_strs
    msg_len:  u32 = 0,
    line:     u32 = 1,
    line_off: u32 = 0,
    caret:    u32 = 0, // Byte offset of caret in source
    tok_off:  u32 = 0, // Token start in source (for span width check)
    tok_len:  u32 = 0,
}

struct TokRoleRec {
    off:  u32 = 0,
    role: u16 = 0,
    _pad: u16 = 0,
}

fn tok_is_prim_type(k: u8) -> bool {
    return k >= TK_TBOOL && k <= TK_TF64;
}

fn tok_is_assign_op(k: u8) -> bool {
    if k == TK_ASSIGN || k == TK_DOTASSIGN { return true; }
    if k >= TK_PLUSEQ && k <= TK_XOREQ { return true; }
    return k == TK_SHLEQ || k == TK_SHREQ;
}

fn tok_bin_prec(k: u8) -> i64 {
    if k == TK_MUL || k == TK_DIV || k == TK_MOD { return 11; }
    if k == TK_PLUS || k == TK_MINUS { return 10; }
    if k == TK_SHL || k == TK_SHR { return 9; }
    if k == TK_BITAND { return 8; }
    if k == TK_XOR { return 7; }
    if k == TK_BITOR { return 6; }
    if k == TK_LT || k == TK_GT || k == TK_LTEQ || k == TK_GTEQ { return 5; }
    if k == TK_EQ || k == TK_NEQ || k == TK_DOTEQ || k == TK_DOTNEQ { return 4; }
    if k == TK_ANDAND { return 3; }
    if k == TK_OROR { return 2; }
    if k == TK_QQUESTION { return 1; }
    return 0;
}

fn tok_name(k: u8) -> const u8[:] {
    match k {
        TK_EOF => "end of file",
        TK_IDENT => "identifier",
        TK_INTLIT => "integer literal",
        TK_FLTLIT => "float literal",
        TK_STRLIT => "string literal",
        TK_LPAREN => "(",
        TK_RPAREN => ")",
        TK_LBRACKET => "[",
        TK_RBRACKET => "]",
        TK_LCURLY => "{",
        TK_RCURLY => "}",
        TK_COMMA => ",",
        TK_SEMI => ";",
        TK_COLON => ":",
        TK_QUESTION => "?",
        TK_QDOT => "?.",
        TK_QQUESTION => "??",
        TK_AT => "@",
        TK_COLONCOLON => "::",
        TK_DOT => ".",
        TK_DOTDOT => "..",
        TK_DOTASSIGN => ".=",
        TK_DOTEQ => ".==",
        TK_DOTNEQ => ".!=",
        TK_PLUS => "+",
        TK_MINUS => "-",
        TK_MUL => "*",
        TK_DIV => "/",
        TK_MOD => "%",
        TK_PLUSEQ => "+=",
        TK_MINUSEQ => "-=",
        TK_MULEQ => "*=",
        TK_DIVEQ => "/=",
        TK_MODEQ => "%=",
        TK_ANDEQ => "&=",
        TK_OREQ => "|=",
        TK_XOREQ => "^=",
        TK_INC => "++",
        TK_DEC => "--",
        TK_ASSIGN => "=",
        TK_EQ => "==",
        TK_NEQ => "!=",
        TK_LT => "<",
        TK_GT => ">",
        TK_LTEQ => "<=",
        TK_GTEQ => ">=",
        TK_SHL => "<<",
        TK_SHR => ">>",
        TK_SHLEQ => "<<=",
        TK_SHREQ => ">>=",
        TK_NOT => "!",
        TK_BITNOT => "~",
        TK_BITAND => "&",
        TK_BITOR => "|",
        TK_XOR => "^",
        TK_ANDAND => "&&",
        TK_OROR => "||",
        TK_ARROW => "->",
        TK_FATARROW => "=>",
        TK_IMPORT => "import",
        TK_NAMESPACE => "namespace",
        TK_STRUCT => "struct",
        TK_ENUM => "enum",
        TK_TYPE => "type",
        TK_FN => "fn",
        TK_THREADFN => "thread_fn",
        TK_EXPORT => "export",
        TK_SIMD => "simd",
        TK_RECURSIVE => "recursive",
        TK_LET => "let",
        TK_VAR => "var",
        TK_EXTERN => "extern",
        TK_CONST => "const",
        TK_PAD => "pad",
        TK_REUSABLE => "reusable",
        TK_IF => "if",
        TK_ELSE => "else",
        TK_WHILE => "while",
        TK_FOR => "for",
        TK_IN => "in",
        TK_LOOP => "loop",
        TK_BLOCK => "block",
        TK_GUARD => "guard",
        TK_MATCH => "match",
        TK_DEFER => "defer",
        TK_RETURN => "return",
        TK_BREAK => "break",
        TK_CONTINUE => "continue",
        TK_AS => "as",
        TK_TRUE => "true",
        TK_FALSE => "false",
        TK_NULLLIT => "null",
        TK_SELF => "self",
        TK_TBOOL => "bool",
        TK_TVARINT => "varint",
        TK_TI8 => "i8",
        TK_TI16 => "i16",
        TK_TI32 => "i32",
        TK_TI64 => "i64",
        TK_TU8 => "u8",
        TK_TU16 => "u16",
        TK_TU32 => "u32",
        TK_TU64 => "u64",
        TK_TF32 => "f32",
        TK_TF64 => "f64",
        _ => "?",
    }
}

// Zero-hash, zero-allocation O(1) keyword classifier switched on length + first byte.
fn tok_keyword(s: const u8[:]) -> u8 {
    let n = s.len;
    if n < 2 || n > 9 { return TK_IDENT; }
    let c0 = s[0];
    if n == 2 {
        let c1 = s[1];
        if c0 == 'i' {
            if c1 == 'f' { return TK_IF; }
            if c1 == 'n' { return TK_IN; }
            if c1 == '8' { return TK_TI8; }
        } else if c0 == 'f' && c1 == 'n' {
            return TK_FN;
        } else if c0 == 'a' && c1 == 's' {
            return TK_AS;
        } else if c0 == 'u' && c1 == '8' {
            return TK_TU8;
        }
        return TK_IDENT;
    }
    if n == 3 {
        if c0 == 'l' && s[1] == 'e' && s[2] == 't' { return TK_LET; }
        if c0 == 'v' && s[1] == 'a' && s[2] == 'r' { return TK_VAR; }
        if c0 == 'f' {
            if s[1] == 'o' && s[2] == 'r' { return TK_FOR; }
            if s[1] == '3' && s[2] == '2' { return TK_TF32; }
            if s[1] == '6' && s[2] == '4' { return TK_TF64; }
        }
        if c0 == 'p' && s[1] == 'a' && s[2] == 'd' { return TK_PAD; }
        if c0 == 'i' {
            if s[1] == '1' && s[2] == '6' { return TK_TI16; }
            if s[1] == '3' && s[2] == '2' { return TK_TI32; }
            if s[1] == '6' && s[2] == '4' { return TK_TI64; }
        }
        if c0 == 'u' {
            if s[1] == '1' && s[2] == '6' { return TK_TU16; }
            if s[1] == '3' && s[2] == '2' { return TK_TU32; }
            if s[1] == '6' && s[2] == '4' { return TK_TU64; }
        }
        return TK_IDENT;
    }
    if n == 4 {
        if c0 == 'e' {
            if sh_bytes_eq(s, "else") { return TK_ELSE; }
            if sh_bytes_eq(s, "enum") { return TK_ENUM; }
        } else if c0 == 't' {
            if sh_bytes_eq(s, "true") { return TK_TRUE; }
            if sh_bytes_eq(s, "type") { return TK_TYPE; }
        } else if c0 == 's' {
            if sh_bytes_eq(s, "self") { return TK_SELF; }
            if sh_bytes_eq(s, "simd") { return TK_SIMD; }
        } else if c0 == 'b' && sh_bytes_eq(s, "bool") {
            return TK_TBOOL;
        } else if c0 == 'l' && sh_bytes_eq(s, "loop") {
            return TK_LOOP;
        } else if c0 == 'n' && sh_bytes_eq(s, "null") {
            return TK_NULLLIT;
        }
        return TK_IDENT;
    }
    if n == 5 {
        if c0 == 'c' && sh_bytes_eq(s, "const") { return TK_CONST; }
        if c0 == 'w' && sh_bytes_eq(s, "while") { return TK_WHILE; }
        if c0 == 'b' {
            if sh_bytes_eq(s, "break") { return TK_BREAK; }
            if sh_bytes_eq(s, "block") { return TK_BLOCK; }
        }
        if c0 == 'f' && sh_bytes_eq(s, "false") { return TK_FALSE; }
        if c0 == 'm' && sh_bytes_eq(s, "match") { return TK_MATCH; }
        if c0 == 'd' && sh_bytes_eq(s, "defer") { return TK_DEFER; }
        if c0 == 'g' && sh_bytes_eq(s, "guard") { return TK_GUARD; }
        return TK_IDENT;
    }
    if n == 6 {
        if c0 == 'r' && sh_bytes_eq(s, "return") { return TK_RETURN; }
        if c0 == 's' && sh_bytes_eq(s, "struct") { return TK_STRUCT; }
        if c0 == 'i' && sh_bytes_eq(s, "import") { return TK_IMPORT; }
        if c0 == 'e' {
            if sh_bytes_eq(s, "extern") { return TK_EXTERN; }
            if sh_bytes_eq(s, "export") { return TK_EXPORT; }
        }
        if c0 == 'v' && sh_bytes_eq(s, "varint") { return TK_TVARINT; }
        return TK_IDENT;
    }
    if n == 8 {
        if c0 == 'c' && sh_bytes_eq(s, "continue") { return TK_CONTINUE; }
        if c0 == 'r' && sh_bytes_eq(s, "reusable") { return TK_REUSABLE; }
        return TK_IDENT;
    }
    if n == 9 {
        if c0 == 'n' && sh_bytes_eq(s, "namespace") { return TK_NAMESPACE; }
        if c0 == 'r' && sh_bytes_eq(s, "recursive") { return TK_RECURSIVE; }
        if c0 == 't' && sh_bytes_eq(s, "thread_fn") { return TK_THREADFN; }
    }
    return TK_IDENT;
}
