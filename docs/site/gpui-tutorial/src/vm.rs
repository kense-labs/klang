//! Lightweight in-WASM K language lexer, parser, evaluator, step tracer, and beginner error coach.

use std::{
    cell::RefCell,
    collections::{BTreeMap, HashMap},
    rc::Rc,
};

/// A beginner-friendly diagnostic emitted when K code fails to parse or run.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct KError {
    pub line: usize,
    pub title: String,
    pub coach: String,
}

impl KError {
    fn new(line: usize, title: impl Into<String>, coach: impl Into<String>) -> Self {
        Self {
            line: line.max(1),
            title: title.into(),
            coach: coach.into(),
        }
    }
}

/// Snapshot of a single live variable for the GPUI inspector and visual stage.
#[derive(Clone, Debug)]
pub struct VarSnap {
    pub name: String,
    pub is_var: bool,
    pub type_name: String,
    pub display: String,
    pub kind: &'static str,
    pub int_val: Option<i64>,
    pub float_val: Option<f64>,
    pub items: Option<Vec<String>>,
    pub is_slice: bool,
    pub slice_range: Option<(usize, usize)>,
    pub fields: Option<Vec<(String, String)>>,
    pub enum_variant: Option<String>,
    pub growable: bool,
}

/// Semantic visual event produced by an executed statement.
#[derive(Clone, Debug)]
pub enum StepEvent {
    Print(String),
    Decl { name: String, is_var: bool },
    Assign { name: String, value: String },
    Branch { taken_then: bool },
    MatchHit { arm_index: usize, value: String },
    Guard { passed: bool },
    LoopTick { var_name: String, iter: usize, total: usize },
    Call { fn_name: String, args: Vec<String> },
    ReturnVal { fn_name: String, result: String },
    Push { index: usize, value: String },
    Pop { value: String },
    ScopeExit { count: usize },
}

/// One traced execution step for single-stepping & visual synchronization.
#[derive(Clone, Debug)]
pub struct ExecStep {
    pub line: usize,
    pub narration: String,
    pub outputs: Vec<String>,
    pub vars: Vec<VarSnap>,
    pub event: Option<StepEvent>,
}

/// Complete output of running a K snippet inside the browser/GPUI VM.
#[derive(Clone, Debug)]
pub struct RunResult {
    pub ok: bool,
    pub error: Option<KError>,
    pub outputs: Vec<String>,
    pub steps: Vec<ExecStep>,
    pub final_vars: Vec<VarSnap>,
}

// =========================================================================
// LEXER
// =========================================================================

#[derive(Clone, Debug, PartialEq)]
enum TokKind {
    Kw(String),
    Id(String),
    Int(i64),
    Float(f64),
    Str(String),
    Char(char),
    Op(String),
    Eof,
}

#[derive(Clone, Debug)]
struct Token {
    kind: TokKind,
    line: usize,
}

fn is_keyword(s: &str) -> bool {
    matches!(
        s,
        "fn" | "let"
            | "var"
            | "const"
            | "struct"
            | "enum"
            | "if"
            | "else"
            | "match"
            | "guard"
            | "for"
            | "in"
            | "while"
            | "loop"
            | "break"
            | "continue"
            | "return"
            | "from"
            | "defer"
            | "import"
            | "as"
            | "true"
            | "false"
            | "null"
            | "block"
    )
}

fn check_fullwidth_typos(src: &str) -> Result<(), KError> {
    let chars: Vec<char> = src.chars().collect();
    let mut in_str = false;
    let mut in_cm = false;
    let mut line = 1usize;
    let mut i = 0;
    while i < chars.len() {
        let ch = chars[i];
        if ch == '\n' {
            line += 1;
            in_cm = false;
            i += 1;
            continue;
        }
        if in_cm {
            i += 1;
            continue;
        }
        if !in_str && ch == '/' && chars.get(i + 1) == Some(&'/') {
            in_cm = true;
            i += 2;
            continue;
        }
        if ch == '"' {
            if !in_str {
                in_str = true;
            } else if i == 0 || chars[i - 1] != '\\' {
                in_str = false;
            }
            i += 1;
            continue;
        }
        if !in_str {
            match ch {
                '；' => {
                    return Err(KError::new(
                        line,
                        format!("line {line}: 发现了中文全角分号 `；`"),
                        "写代码时行尾分号必须使用英文半角 `;`（切换英文输入法再敲分号键即可）。",
                    ));
                }
                '“' | '”' => {
                    return Err(KError::new(
                        line,
                        format!("line {line}: 发现了中文引号 `{ch}`"),
                        "包住文字的双引号必须是英文半角 `\"...\"`，请把中文引号替换成英文双引号。",
                    ));
                }
                '（' | '）' => {
                    return Err(KError::new(
                        line,
                        format!("line {line}: 发现了中文圆括号 `{ch}`"),
                        "函数括号请使用英文半角 `(...)`。",
                    ));
                }
                '，' => {
                    return Err(KError::new(
                        line,
                        format!("line {line}: 发现了中文逗号 `，`"),
                        "分隔参数请使用英文半角 `,`（双引号里面的中文逗号不受影响）。",
                    ));
                }
                _ => {}
            }
        }
        i += 1;
    }
    Ok(())
}

fn tokenize(src: &str) -> Result<Vec<Token>, KError> {
    check_fullwidth_typos(src)?;
    let chars: Vec<char> = src.chars().collect();
    let n = chars.len();
    let mut i = 0usize;
    let mut line = 1usize;
    let mut out = Vec::new();

    while i < n {
        let c = chars[i];
        if c == ' ' || c == '\t' || c == '\r' {
            i += 1;
            continue;
        }
        if c == '\n' {
            line += 1;
            i += 1;
            continue;
        }
        if c == '/' && chars.get(i + 1) == Some(&'/') {
            while i < n && chars[i] != '\n' {
                i += 1;
            }
            continue;
        }
        if c == '/' && chars.get(i + 1) == Some(&'*') {
            i += 2;
            while i + 1 < n && !(chars[i] == '*' && chars[i + 1] == '/') {
                if chars[i] == '\n' {
                    line += 1;
                }
                i += 1;
            }
            i = (i + 2).min(n);
            continue;
        }
        // Triple-quoted multiline string
        if c == '"' && chars.get(i + 1) == Some(&'"') && chars.get(i + 2) == Some(&'"') {
            let start_line = line;
            i += 3;
            if chars.get(i) == Some(&'\r') {
                i += 1;
            }
            if chars.get(i) == Some(&'\n') {
                line += 1;
                i += 1;
            }
            let mut raw = String::new();
            while i + 2 < n
                && !(chars[i] == '"' && chars[i + 1] == '"' && chars[i + 2] == '"')
            {
                if chars[i] == '\n' {
                    line += 1;
                }
                raw.push(chars[i]);
                i += 1;
            }
            if i + 2 >= n {
                return Err(KError::new(
                    start_line,
                    format!("line {start_line}: 多行字符串 `\"\"\"` 没有闭合"),
                    "多行文本开头用了三个双引号 `\"\"\"`，结尾也必须补上三个双引号 `\"\"\"`。",
                ));
            }
            i += 3;
            let mut lines_arr: Vec<&str> = raw.split('\n').collect();
            let mut indent = "";
            if let Some(&last) = lines_arr.last()
                && last.chars().all(|ch| ch == ' ' || ch == '\t')
            {
                indent = last;
                lines_arr.pop();
            }
            let dedented = lines_arr
                .into_iter()
                .map(|ln| ln.strip_prefix(indent).unwrap_or(ln))
                .collect::<Vec<_>>()
                .join("\n");
            out.push(Token {
                kind: TokKind::Str(dedented),
                line: start_line,
            });
            continue;
        }
        // Normal string
        if c == '"' {
            let s_line = line;
            i += 1;
            let mut s = String::new();
            while i < n && chars[i] != '"' {
                if chars[i] == '\n' {
                    return Err(KError::new(
                        s_line,
                        format!("line {s_line}: 字符串缺少右双引号 `\"`"),
                        "检查这一行文字末尾是不是忘加英文右双引号 `\"` 了。",
                    ));
                }
                if chars[i] == '\\' {
                    i += 1;
                    let esc = *chars.get(i).unwrap_or(&'\\');
                    i += 1;
                    match esc {
                        'n' => s.push('\n'),
                        't' => s.push('\t'),
                        'r' => s.push('\r'),
                        '"' => s.push('"'),
                        '\\' => s.push('\\'),
                        other => s.push(other),
                    }
                } else {
                    s.push(chars[i]);
                    i += 1;
                }
            }
            if i >= n {
                return Err(KError::new(
                    s_line,
                    format!("line {s_line}: 字符串缺少右双引号 `\"`"),
                    "双引号必须成对出现，请在文字结尾补上 `\"`。",
                ));
            }
            i += 1;
            out.push(Token {
                kind: TokKind::Str(s),
                line: s_line,
            });
            continue;
        }
        // Char literal
        if c == '\'' {
            let c_line = line;
            i += 1;
            let ch = if chars.get(i) == Some(&'\\') {
                i += 1;
                let esc = *chars.get(i).unwrap_or(&' ');
                i += 1;
                match esc {
                    'n' => '\n',
                    't' => '\t',
                    'r' => '\r',
                    other => other,
                }
            } else {
                let ch = *chars.get(i).unwrap_or(&' ');
                i += 1;
                ch
            };
            if chars.get(i) != Some(&'\'') {
                return Err(KError::new(
                    c_line,
                    format!("line {c_line}: 字符字面量缺少右单引号 `'`"),
                    "单个字符用英文单引号包住，例如 `','` 或 `'\\n'`。",
                ));
            }
            i += 1;
            out.push(Token {
                kind: TokKind::Char(ch),
                line: c_line,
            });
            continue;
        }
        // Numbers
        if c.is_ascii_digit() {
            let n_line = line;
            let mut s = String::new();
            let mut is_flt = false;
            while i < n && (chars[i].is_ascii_digit() || chars[i] == '_') {
                if chars[i] != '_' {
                    s.push(chars[i]);
                }
                i += 1;
            }
            if chars.get(i) == Some(&'.')
                && chars.get(i + 1) != Some(&'.')
                && chars.get(i + 1).is_some_and(char::is_ascii_digit)
            {
                is_flt = true;
                s.push('.');
                i += 1;
                while i < n && (chars[i].is_ascii_digit() || chars[i] == '_') {
                    if chars[i] != '_' {
                        s.push(chars[i]);
                    }
                    i += 1;
                }
            }
            let kind = if is_flt {
                TokKind::Float(s.parse::<f64>().unwrap_or(0.0))
            } else {
                TokKind::Int(s.parse::<i64>().unwrap_or(0))
            };
            out.push(Token { kind, line: n_line });
            continue;
        }
        // Identifiers & keywords
        if c.is_ascii_alphabetic() || c == '_' {
            let id_line = line;
            let mut s = String::new();
            while i < n && (chars[i].is_ascii_alphanumeric() || chars[i] == '_') {
                s.push(chars[i]);
                i += 1;
            }
            let kind = if is_keyword(&s) {
                TokKind::Kw(s)
            } else {
                TokKind::Id(s)
            };
            out.push(Token {
                kind,
                line: id_line,
            });
            continue;
        }
        // 3-char operators
        if i + 2 < n {
            let three: String = chars[i..i + 3].iter().collect();
            if matches!(three.as_str(), ">.." | "..<" | ".==") {
                out.push(Token {
                    kind: TokKind::Op(three),
                    line,
                });
                i += 3;
                continue;
            }
        }
        // 2-char operators
        if i + 1 < n {
            let two: String = chars[i..i + 2].iter().collect();
            if matches!(
                two.as_str(),
                "->" | "=>"
                    | ".."
                    | "=="
                    | "!="
                    | "<="
                    | ">="
                    | "&&"
                    | "||"
                    | "+="
                    | "-="
                    | "*="
                    | "/="
                    | "++"
                    | "--"
                    | ".="
                    | "::"
            ) {
                out.push(Token {
                    kind: TokKind::Op(two),
                    line,
                });
                i += 2;
                continue;
            }
        }
        if "+-*/%<>=!&|^?:.,;(){}[]".contains(c) {
            out.push(Token {
                kind: TokKind::Op(c.to_string()),
                line,
            });
            i += 1;
            continue;
        }
        return Err(KError::new(
            line,
            format!("line {line}: 遇到了不认识的字符 `{c}`"),
            "确认它不是中文输入法下的全角符号，或者把它放进英文双引号 `\"...\"` 里。",
        ));
    }

    out.push(Token {
        kind: TokKind::Eof,
        line,
    });
    Ok(out)
}

// =========================================================================
// AST
// =========================================================================

#[derive(Clone, Debug)]
struct Program {
    structs: Vec<StructDecl>,
    enums: Vec<EnumDecl>,
    fns: Vec<FnDecl>,
    top_stmts: Vec<Stmt>,
}

#[derive(Clone, Debug)]
struct FieldDef {
    name: String,
    type_name: String,
    default: Option<Expr>,
}

#[derive(Clone, Debug)]
struct StructDecl {
    name: String,
    fields: Vec<FieldDef>,
}

#[derive(Clone, Debug)]
struct VariantDef {
    name: String,
    fields: Vec<FieldDef>,
}

#[derive(Clone, Debug)]
struct EnumDecl {
    name: String,
    variants: Vec<VariantDef>,
}

#[derive(Clone, Debug)]
struct ParamDef {
    name: String,
    type_name: Option<String>,
    default: Option<Expr>,
}

#[derive(Clone, Debug)]
struct FnDecl {
    name: String,
    params: Vec<ParamDef>,
    body: Block,
    line: usize,
}

#[derive(Clone, Debug)]
struct Block {
    stmts: Vec<Stmt>,
    tail: Option<Box<Expr>>,
    line: usize,
}

#[derive(Clone, Debug)]
enum Stmt {
    VarDecl {
        is_var: bool,
        names: Vec<String>,
        type_name: Option<String>,
        is_ref_bind: bool,
        init: Option<Expr>,
        line: usize,
    },
    Assign {
        op: String,
        target: Expr,
        rhs: Expr,
        line: usize,
    },
    IncDec {
        inc: bool,
        target: Expr,
        line: usize,
    },
    ExprStmt(Expr),
    Return {
        vals: Vec<Expr>,
        from_target: Option<String>,
        #[allow(dead_code)]
        line: usize,
    },
    Guard {
        cond: Expr,
        else_block: Block,
        line: usize,
    },
    For {
        by_ref: bool,
        v1: String,
        v2: Option<String>,
        iter: Expr,
        body: Block,
        line: usize,
    },
    While {
        cond: Expr,
        body: Block,
        line: usize,
    },
    Loop {
        body: Block,
        line: usize,
    },
    Break,
    Continue,
    Defer(Box<Stmt>),
    Block(Block),
}

#[derive(Clone, Debug)]
struct Closure {
    params: Vec<String>,
    body: Block,
}

#[derive(Clone, Debug)]
enum MatchPat {
    Wild,
    Variant { variant: String, bind: Option<String> },
    Expr(Expr),
}

#[derive(Clone, Debug)]
struct MatchArm {
    pats: Vec<MatchPat>,
    body: Expr,
}

#[derive(Clone, Debug)]
enum Expr {
    Int(i64, usize),
    Float(f64, usize),
    Str(String, usize),
    Bool(bool, usize),
    Null(usize),
    Id(String, usize),
    Unary {
        op: String,
        expr: Box<Expr>,
        line: usize,
    },
    Bin {
        op: String,
        l: Box<Expr>,
        r: Box<Expr>,
        line: usize,
    },
    Range {
        start: Box<Expr>,
        end: Box<Expr>,
        line: usize,
    },
    Cast {
        expr: Box<Expr>,
        to: String,
        line: usize,
    },
    ArrLit(Vec<Expr>, usize),
    ArrFill {
        val: Box<Expr>,
        count: Box<Expr>,
        line: usize,
    },
    DictLit {
        key_type: String,
        val_type: String,
        line: usize,
    },
    StructLit {
        name: String,
        fields: Vec<(Option<String>, Expr)>,
        line: usize,
    },
    EnumLit {
        enum_name: String,
        variant: String,
        fields: Vec<(Option<String>, Expr)>,
        line: usize,
    },
    Member {
        obj: Box<Expr>,
        prop: String,
        line: usize,
    },
    Index {
        obj: Box<Expr>,
        idx: Box<Expr>,
        from_end: bool,
        line: usize,
    },
    Slice {
        obj: Box<Expr>,
        start: Option<Box<Expr>>,
        end: Option<Box<Expr>>,
        from_end: bool,
        line: usize,
    },
    Call {
        callee: Box<Expr>,
        args: Vec<Expr>,
        block: Option<Closure>,
        line: usize,
    },
    If {
        cond: Box<Expr>,
        then_b: Block,
        else_b: Option<Box<Expr>>,
        line: usize,
    },
    Match {
        subj: Box<Expr>,
        arms: Vec<MatchArm>,
        line: usize,
    },
    BlockExpr(Block),
}

impl Expr {
    fn line(&self) -> usize {
        match self {
            Expr::Int(_, l)
            | Expr::Float(_, l)
            | Expr::Str(_, l)
            | Expr::Bool(_, l)
            | Expr::Null(l)
            | Expr::Id(_, l)
            | Expr::Unary { line: l, .. }
            | Expr::Bin { line: l, .. }
            | Expr::Range { line: l, .. }
            | Expr::Cast { line: l, .. }
            | Expr::ArrLit(_, l)
            | Expr::ArrFill { line: l, .. }
            | Expr::DictLit { line: l, .. }
            | Expr::StructLit { line: l, .. }
            | Expr::EnumLit { line: l, .. }
            | Expr::Member { line: l, .. }
            | Expr::Index { line: l, .. }
            | Expr::Slice { line: l, .. }
            | Expr::Call { line: l, .. }
            | Expr::If { line: l, .. }
            | Expr::Match { line: l, .. } => *l,
            Expr::BlockExpr(b) => b.line,
        }
    }
}

// =========================================================================
// PARSER
// =========================================================================

struct Parser {
    toks: Vec<Token>,
    pos: usize,
    allow_block: bool,
}

impl Parser {
    fn new(toks: Vec<Token>) -> Self {
        Self {
            toks,
            pos: 0,
            allow_block: true,
        }
    }

    fn peek(&self, off: usize) -> &Token {
        &self.toks[(self.pos + off).min(self.toks.len() - 1)]
    }

    fn next_tok(&mut self) -> Token {
        let tk = self.toks[self.pos.min(self.toks.len() - 1)].clone();
        if self.pos + 1 < self.toks.len() {
            self.pos += 1;
        }
        tk
    }

    fn at_kw(&self, kw: &str) -> bool {
        matches!(&self.peek(0).kind, TokKind::Kw(s) if s == kw)
    }

    fn at_op(&self, op: &str) -> bool {
        matches!(&self.peek(0).kind, TokKind::Op(s) if s == op)
    }

    fn at_eof(&self) -> bool {
        matches!(self.peek(0).kind, TokKind::Eof)
    }

    fn eat_kw(&mut self, kw: &str) -> Option<usize> {
        if self.at_kw(kw) {
            Some(self.next_tok().line)
        } else {
            None
        }
    }

    fn eat_op(&mut self, op: &str) -> Option<usize> {
        if self.at_op(op) {
            Some(self.next_tok().line)
        } else {
            None
        }
    }

    fn expect_op(&mut self, op: &str, coach: &str) -> Result<usize, KError> {
        if let Some(l) = self.eat_op(op) {
            Ok(l)
        } else {
            let tk = self.peek(0);
            Err(KError::new(
                tk.line,
                format!("line {}: 期望看到 `{op}`，但遇到了 {:?}", tk.line, tk.kind),
                coach,
            ))
        }
    }

    fn expect_id(&mut self, coach: &str) -> Result<(String, usize), KError> {
        let tk = self.peek(0).clone();
        if let TokKind::Id(s) = tk.kind {
            self.next_tok();
            Ok((s, tk.line))
        } else {
            Err(KError::new(
                tk.line,
                format!("line {}: 这里需要一个名称，但遇到了 {:?}", tk.line, tk.kind),
                coach,
            ))
        }
    }

    fn parse_type(&mut self) -> Result<String, KError> {
        let mut s = String::new();
        if self.eat_kw("const").is_some() {
            s.push_str("const ");
        }
        let (base, _) = self.expect_id("这里需要一个数据类型名，例如 `i64`、`f64`、`bool` 或 `u8`。")?;
        s.push_str(&base);
        while self.eat_op("::").is_some() {
            let (seg, _) = self.expect_id("命名空间后缺少类型名。")?;
            s.push_str("::");
            s.push_str(&seg);
        }
        if self.eat_op("<").is_some() {
            s.push('<');
            let mut first = true;
            while !self.at_op(">") && !self.at_eof() {
                if !first {
                    s.push_str(", ");
                }
                first = false;
                s.push_str(&self.parse_type()?);
                if self.eat_op(",").is_none() {
                    break;
                }
            }
            self.expect_op(">", "泛型类型尖括号 `<...>` 未闭合。")?;
            s.push('>');
        }
        if self.eat_op("..").is_some() {
            s.push_str("..");
        }
        while self.eat_op("[").is_some() {
            s.push('[');
            while !self.at_op("]") && !self.at_eof() {
                match self.next_tok().kind {
                    TokKind::Op(v) | TokKind::Id(v) | TokKind::Kw(v) => s.push_str(&v),
                    TokKind::Int(v) => s.push_str(&v.to_string()),
                    _ => {}
                }
            }
            self.expect_op("]", "数组类型方括号 `[...]` 未闭合。")?;
            s.push(']');
        }
        if self.eat_op("&").is_some() {
            s.push('&');
        }
        if self.eat_op("?").is_some() {
            s.push('?');
        }
        Ok(s)
    }

    fn parse_program(&mut self) -> Result<Program, KError> {
        let mut prog = Program {
            structs: Vec::new(),
            enums: Vec::new(),
            fns: Vec::new(),
            top_stmts: Vec::new(),
        };
        while !self.at_eof() {
            if self.eat_kw("import").is_some() {
                let _ = self.expect_id("`import` 后需要模块名，例如 `import std;`。")?;
                self.eat_op(";");
            } else if self.at_kw("struct") {
                prog.structs.push(self.parse_struct()?);
            } else if self.at_kw("enum") {
                prog.enums.push(self.parse_enum()?);
            } else if self.at_kw("fn") {
                prog.fns.push(self.parse_fn()?);
            } else {
                let st = self.parse_stmt()?;
                prog.top_stmts.push(st);
            }
        }
        Ok(prog)
    }

    fn parse_struct(&mut self) -> Result<StructDecl, KError> {
        self.eat_kw("struct");
        let (name, _) = self.expect_id("`struct` 后需要结构体名称。")?;
        self.expect_op("{", "结构体定义缺少 `{`。")?;
        let mut fields = Vec::new();
        while !self.at_op("}") && !self.at_eof() {
            let (fname, _) = self.expect_id("结构体字段缺少名字。")?;
            self.expect_op(":", "字段名与类型之间需要冒号 `:`。")?;
            let ftype = self.parse_type()?;
            let def = if self.eat_op("=").is_some() {
                Some(self.parse_expr()?)
            } else {
                None
            };
            fields.push(FieldDef {
                name: fname,
                type_name: ftype,
                default: def,
            });
            self.eat_op(",");
        }
        self.expect_op("}", "结构体定义缺少 `}`。")?;
        Ok(StructDecl { name, fields })
    }

    fn parse_enum(&mut self) -> Result<EnumDecl, KError> {
        self.eat_kw("enum");
        let (name, _) = self.expect_id("`enum` 后需要枚举名称。")?;
        self.expect_op("{", "枚举定义缺少 `{`。")?;
        let mut variants = Vec::new();
        while !self.at_op("}") && !self.at_eof() {
            let (vname, _) = self.expect_id("枚举变体缺少名字。")?;
            let mut fields = Vec::new();
            if self.eat_op("{").is_some() {
                while !self.at_op("}") && !self.at_eof() {
                    let (fn_name, _) = self.expect_id("变体字段缺少名字。")?;
                    self.expect_op(":", "字段名后需要冒号 `:`。")?;
                    let ft = self.parse_type()?;
                    let def = if self.eat_op("=").is_some() {
                        Some(self.parse_expr()?)
                    } else {
                        None
                    };
                    fields.push(FieldDef {
                        name: fn_name,
                        type_name: ft,
                        default: def,
                    });
                    self.eat_op(",");
                }
                self.expect_op("}", "枚举变体字段缺少 `}`。")?;
            }
            variants.push(VariantDef {
                name: vname,
                fields,
            });
            self.eat_op(",");
        }
        self.expect_op("}", "枚举定义缺少 `}`。")?;
        Ok(EnumDecl { name, variants })
    }

    fn parse_fn(&mut self) -> Result<FnDecl, KError> {
        let line = self.eat_kw("fn").unwrap_or(1);
        let (name, _) = self.expect_id("`fn` 后需要函数名字。")?;
        if self.eat_op("<").is_some() {
            while !self.at_op(">") && !self.at_eof() {
                self.next_tok();
            }
            self.expect_op(">", "泛型参数缺少 `>`。")?;
        }
        self.expect_op("(", "函数名后需要参数括号 `(...)`。")?;
        let mut params = Vec::new();
        while !self.at_op(")") && !self.at_eof() {
            let (pname, _) = self.expect_id("参数列表缺少参数名。")?;
            let ptype = if self.eat_op(":").is_some() {
                Some(self.parse_type()?)
            } else {
                None
            };
            let pdef = if self.eat_op("=").is_some() {
                Some(self.parse_expr()?)
            } else {
                None
            };
            params.push(ParamDef {
                name: pname,
                type_name: ptype,
                default: pdef,
            });
            if self.eat_op(",").is_none() {
                break;
            }
        }
        self.expect_op(")", "函数参数列表缺少右括号 `)`。")?;
        if self.eat_op("->").is_some() {
            loop {
                let _ = self.parse_type()?;
                if self.eat_op(",").is_none() {
                    break;
                }
            }
        }
        let body = self.parse_block()?;
        Ok(FnDecl {
            name,
            params,
            body,
            line,
        })
    }

    fn parse_block(&mut self) -> Result<Block, KError> {
        let line = self.expect_op("{", "代码块缺少左花括号 `{`。")?;
        let mut stmts = Vec::new();
        let mut tail = None;
        while !self.at_op("}") && !self.at_eof() {
            match self.parse_stmt_or_tail()? {
                StmtOrTail::Stmt(s) => stmts.push(s),
                StmtOrTail::Tail(e) => {
                    tail = Some(Box::new(e));
                    break;
                }
            }
        }
        self.expect_op("}", "检查这里是不是少写了一个右花括号 `}`。")?;
        Ok(Block { stmts, tail, line })
    }

    fn parse_stmt(&mut self) -> Result<Stmt, KError> {
        match self.parse_stmt_or_tail()? {
            StmtOrTail::Stmt(s) => Ok(s),
            StmtOrTail::Tail(e) => Err(KError::new(
                e.line(),
                format!("line {}: 这一行末尾缺少英文分号 `;`", e.line()),
                "普通执行语句结尾要加英文半角分号 `;` 哦。",
            )),
        }
    }

    fn parse_cond_expr(&mut self) -> Result<Expr, KError> {
        let prev = self.allow_block;
        self.allow_block = false;
        let res = self.parse_expr();
        self.allow_block = prev;
        res
    }

    fn parse_var_decl(&mut self) -> Result<Stmt, KError> {
        let kw = self.next_tok();
        let is_var = matches!(&kw.kind, TokKind::Kw(s) if s == "var");
        let (first, _) = self.expect_id("在 `let` / `var` 后面需要起一个英文变量名，例如 `let score = 90;`。")?;
        let mut names = vec![first];
        let mut type_name = None;
        if self.eat_op(",").is_some() {
            loop {
                let (nm, _) = self.expect_id("多变量绑定逗号后面缺少变量名。")?;
                names.push(nm);
                if self.eat_op(",").is_none() {
                    break;
                }
            }
        } else if self.eat_op(":").is_some() {
            type_name = Some(self.parse_type()?);
        }
        let mut is_ref_bind = false;
        let init = if self.eat_op(".=").is_some() {
            is_ref_bind = true;
            Some(self.parse_expr()?)
        } else if self.eat_op("=").is_some() {
            Some(self.parse_expr()?)
        } else {
            None
        };
        self.expect_op(";", "变量声明语句末尾需要加上英文分号 `;`。")?;
        Ok(Stmt::VarDecl {
            is_var,
            names,
            type_name,
            is_ref_bind,
            init,
            line: kw.line,
        })
    }

    fn parse_stmt_or_tail(&mut self) -> Result<StmtOrTail, KError> {
        if self.at_kw("let") || self.at_kw("var") {
            return Ok(StmtOrTail::Stmt(self.parse_var_decl()?));
        }
        if let Some(rl) = self.eat_kw("return") {
            let mut vals = Vec::new();
            let mut from_target = None;
            if !self.at_op(";") && !self.at_op("}") {
                vals.push(self.parse_expr()?);
                while self.eat_op(",").is_some() {
                    vals.push(self.parse_expr()?);
                }
                if self.eat_kw("from").is_some() {
                    from_target = Some(self.expect_id("`from` 后需要外层函数名。")?.0);
                }
            }
            self.expect_op(";", "`return` 语句末尾请加上英文分号 `;`。")?;
            return Ok(StmtOrTail::Stmt(Stmt::Return {
                vals,
                from_target,
                line: rl,
            }));
        }
        if let Some(gl) = self.eat_kw("guard") {
            let cond = self.parse_cond_expr()?;
            if self.eat_kw("else").is_none() {
                return Err(KError::new(
                    gl,
                    format!("line {gl}: `guard` 后面缺少 `else {{ ... }}`"),
                    "`guard` 的写法是 `guard 条件 else { return; }`。",
                ));
            }
            let else_block = self.parse_block()?;
            return Ok(StmtOrTail::Stmt(Stmt::Guard {
                cond,
                else_block,
                line: gl,
            }));
        }
        if let Some(fl) = self.eat_kw("for") {
            let by_ref = self.eat_op("&").is_some();
            let (v1, _) = self.expect_id("`for` 后缺少循环变量名。")?;
            let v2 = if self.eat_op(",").is_some() {
                Some(self.expect_id("`,` 后缺少索引变量名。")?.0)
            } else {
                None
            };
            if self.eat_kw("in").is_none() {
                return Err(KError::new(
                    fl,
                    format!("line {fl}: `for` 循环缺少 `in`"),
                    "`for` 循环格式是 `for i in 1..6 { ... }`。",
                ));
            }
            let iter = self.parse_cond_expr()?;
            let body = self.parse_block()?;
            return Ok(StmtOrTail::Stmt(Stmt::For {
                by_ref,
                v1,
                v2,
                iter,
                body,
                line: fl,
            }));
        }
        if let Some(wl) = self.eat_kw("while") {
            let cond = self.parse_cond_expr()?;
            let body = self.parse_block()?;
            return Ok(StmtOrTail::Stmt(Stmt::While {
                cond,
                body,
                line: wl,
            }));
        }
        if let Some(ll) = self.eat_kw("loop") {
            let body = self.parse_block()?;
            return Ok(StmtOrTail::Stmt(Stmt::Loop { body, line: ll }));
        }
        if self.eat_kw("break").is_some() {
            self.expect_op(";", "`break` 末尾请加 `;`。")?;
            return Ok(StmtOrTail::Stmt(Stmt::Break));
        }
        if self.eat_kw("continue").is_some() {
            self.expect_op(";", "`continue` 末尾请加 `;`。")?;
            return Ok(StmtOrTail::Stmt(Stmt::Continue));
        }
        if self.eat_kw("defer").is_some() {
            let inner = if self.at_op("{") {
                Stmt::Block(self.parse_block()?)
            } else {
                self.parse_stmt()?
            };
            return Ok(StmtOrTail::Stmt(Stmt::Defer(Box::new(inner))));
        }
        if self.at_op("{") {
            return Ok(StmtOrTail::Stmt(Stmt::Block(self.parse_block()?)));
        }

        let expr = self.parse_expr()?;
        let line = expr.line();
        if self.eat_op("++").is_some() {
            self.expect_op(";", "`++` 末尾请加英文分号 `;`。")?;
            return Ok(StmtOrTail::Stmt(Stmt::IncDec {
                inc: true,
                target: expr,
                line,
            }));
        }
        if self.eat_op("--").is_some() {
            self.expect_op(";", "`--` 末尾请加英文分号 `;`。")?;
            return Ok(StmtOrTail::Stmt(Stmt::IncDec {
                inc: false,
                target: expr,
                line,
            }));
        }
        if matches!(
            &self.peek(0).kind,
            TokKind::Op(s) if matches!(s.as_str(), "=" | "+=" | "-=" | "*=" | "/=" | ".=")
        ) {
            let op = match self.next_tok().kind {
                TokKind::Op(s) => s,
                _ => "=".into(),
            };
            let rhs = self.parse_expr()?;
            self.expect_op(";", "赋值语句末尾请加上英文分号 `;`。")?;
            return Ok(StmtOrTail::Stmt(Stmt::Assign {
                op,
                target: expr,
                rhs,
                line,
            }));
        }
        if self.eat_op(";").is_some() {
            return Ok(StmtOrTail::Stmt(Stmt::ExprStmt(expr)));
        }
        if self.at_op("}") {
            return Ok(StmtOrTail::Tail(expr));
        }
        if matches!(expr, Expr::If { .. } | Expr::Match { .. }) {
            return Ok(StmtOrTail::Stmt(Stmt::ExprStmt(expr)));
        }
        Err(KError::new(
            line,
            format!("line {line}: 这一行末尾缺少英文分号 `;`"),
            format!("第 {line} 行写完一条命令后，记得在末尾加上英文半角分号 `;`！"),
        ))
    }

    fn parse_expr(&mut self) -> Result<Expr, KError> {
        self.parse_or()
    }

    fn parse_or(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_and()?;
        while self.eat_op("||").is_some() {
            let line = left.line();
            let r = self.parse_and()?;
            left = Expr::Bin {
                op: "||".into(),
                l: Box::new(left),
                r: Box::new(r),
                line,
            };
        }
        Ok(left)
    }

    fn parse_and(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_eq()?;
        while self.eat_op("&&").is_some() {
            let line = left.line();
            let r = self.parse_eq()?;
            left = Expr::Bin {
                op: "&&".into(),
                l: Box::new(left),
                r: Box::new(r),
                line,
            };
        }
        Ok(left)
    }

    fn parse_eq(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_cmp()?;
        while matches!(&self.peek(0).kind, TokKind::Op(s) if matches!(s.as_str(), "==" | "!=" | ".=="))
        {
            let op = match self.next_tok().kind {
                TokKind::Op(s) => s,
                _ => break,
            };
            let line = left.line();
            let r = self.parse_cmp()?;
            left = Expr::Bin {
                op,
                l: Box::new(left),
                r: Box::new(r),
                line,
            };
        }
        Ok(left)
    }

    fn parse_cmp(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_range()?;
        while matches!(&self.peek(0).kind, TokKind::Op(s) if matches!(s.as_str(), "<" | ">" | "<=" | ">="))
        {
            let op = match self.next_tok().kind {
                TokKind::Op(s) => s,
                _ => break,
            };
            let line = left.line();
            let r = self.parse_range()?;
            left = Expr::Bin {
                op,
                l: Box::new(left),
                r: Box::new(r),
                line,
            };
        }
        Ok(left)
    }

    fn parse_range(&mut self) -> Result<Expr, KError> {
        let left = self.parse_add()?;
        if self.at_op("..") && !matches!(&self.peek(1).kind, TokKind::Op(s) if s == "]") {
            self.next_tok();
            let line = left.line();
            let right = self.parse_add()?;
            return Ok(Expr::Range {
                start: Box::new(left),
                end: Box::new(right),
                line,
            });
        }
        Ok(left)
    }

    fn parse_add(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_mul()?;
        while matches!(&self.peek(0).kind, TokKind::Op(s) if matches!(s.as_str(), "+" | "-")) {
            let op = match self.next_tok().kind {
                TokKind::Op(s) => s,
                _ => break,
            };
            let line = left.line();
            let r = self.parse_mul()?;
            left = Expr::Bin {
                op,
                l: Box::new(left),
                r: Box::new(r),
                line,
            };
        }
        Ok(left)
    }

    fn parse_mul(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_cast()?;
        while matches!(&self.peek(0).kind, TokKind::Op(s) if matches!(s.as_str(), "*" | "/" | "%"))
        {
            let op = match self.next_tok().kind {
                TokKind::Op(s) => s,
                _ => break,
            };
            let line = left.line();
            let r = self.parse_cast()?;
            left = Expr::Bin {
                op,
                l: Box::new(left),
                r: Box::new(r),
                line,
            };
        }
        Ok(left)
    }

    fn parse_cast(&mut self) -> Result<Expr, KError> {
        let mut left = self.parse_unary()?;
        while self.eat_kw("as").is_some() {
            self.eat_op("!");
            let to = self.parse_type()?;
            let line = left.line();
            left = Expr::Cast {
                expr: Box::new(left),
                to,
                line,
            };
        }
        Ok(left)
    }

    fn parse_unary(&mut self) -> Result<Expr, KError> {
        if matches!(&self.peek(0).kind, TokKind::Op(s) if matches!(s.as_str(), "-" | "!")) {
            let tk = self.next_tok();
            let op = match tk.kind {
                TokKind::Op(s) => s,
                _ => "-".into(),
            };
            let inner = self.parse_unary()?;
            return Ok(Expr::Unary {
                op,
                expr: Box::new(inner),
                line: tk.line,
            });
        }
        self.parse_postfix()
    }

    fn parse_trailing_block(&mut self) -> Result<Closure, KError> {
        let line = self.expect_op("{", "代码块缺少 `{`。")?;
        let saved = self.pos;
        let mut params = None;
        if let TokKind::Id(_) = &self.peek(0).kind {
            let mut pnames = Vec::new();
            while let TokKind::Id(s) = self.peek(0).kind.clone() {
                self.next_tok();
                pnames.push(s);
                if self.eat_op(",").is_none() {
                    break;
                }
            }
            if !pnames.is_empty() && self.eat_op("=>").is_some() {
                params = Some(pnames);
            } else {
                self.pos = saved;
            }
        }
        let mut stmts = Vec::new();
        let mut tail = None;
        while !self.at_op("}") && !self.at_eof() {
            match self.parse_stmt_or_tail()? {
                StmtOrTail::Stmt(s) => stmts.push(s),
                StmtOrTail::Tail(e) => {
                    tail = Some(Box::new(e));
                    break;
                }
            }
        }
        self.expect_op("}", "代码块缺少 `}`。")?;
        Ok(Closure {
            params: params.unwrap_or_else(|| vec!["it".into()]),
            body: Block { stmts, tail, line },
        })
    }

    fn parse_field_init_list(&mut self) -> Result<Vec<(Option<String>, Expr)>, KError> {
        self.expect_op("{", "字面量缺少 `{`。")?;
        let mut items = Vec::new();
        while !self.at_op("}") && !self.at_eof() {
            let named = matches!(&self.peek(0).kind, TokKind::Id(_))
                && matches!(&self.peek(1).kind, TokKind::Op(s) if s == ":");
            if named {
                let (nm, _) = self.expect_id("")?;
                self.next_tok();
                items.push((Some(nm), self.parse_expr()?));
            } else {
                items.push((None, self.parse_expr()?));
            }
            if self.eat_op(",").is_none() {
                break;
            }
        }
        self.expect_op("}", "字面量缺少 `}`。")?;
        Ok(items)
    }

    fn parse_postfix(&mut self) -> Result<Expr, KError> {
        let mut expr = self.parse_primary()?;
        loop {
            if self.eat_op("(").is_some() {
                let mut args = Vec::new();
                while !self.at_op(")") && !self.at_eof() {
                    args.push(self.parse_expr()?);
                    if self.eat_op(",").is_none() {
                        break;
                    }
                }
                self.expect_op(")", "函数调用缺少右括号 `)`。")?;
                let block = if self.allow_block && self.at_op("{") {
                    Some(self.parse_trailing_block()?)
                } else {
                    None
                };
                let line = expr.line();
                expr = Expr::Call {
                    callee: Box::new(expr),
                    args,
                    block,
                    line,
                };
            } else if self.eat_op(".").is_some() {
                let (prop, _) = self.expect_id("点号 `.` 后缺少字段或函数名。")?;
                let line = expr.line();
                if let Expr::Id(ref ename, _) = expr
                    && ename.starts_with(|c: char| c.is_ascii_uppercase())
                    && self.at_op("{")
                {
                    let fields = self.parse_field_init_list()?;
                    expr = Expr::EnumLit {
                        enum_name: ename.clone(),
                        variant: prop,
                        fields,
                        line,
                    };
                } else {
                    expr = Expr::Member {
                        obj: Box::new(expr),
                        prop,
                        line,
                    };
                }
            } else if self.eat_op("[").is_some() {
                let line = expr.line();
                let mut from_end = false;
                let mut is_slice = false;
                let mut start = None;
                let mut end = None;
                if self.eat_op("..").is_some() {
                    is_slice = true;
                    if !self.at_op("]") {
                        end = Some(Box::new(self.parse_expr()?));
                    }
                } else {
                    if self.eat_op("^").is_some() {
                        from_end = true;
                    }
                    let first = self.parse_expr()?;
                    if let Expr::Range {
                        start: rs,
                        end: re,
                        ..
                    } = first
                    {
                        is_slice = true;
                        start = Some(rs);
                        end = Some(re);
                    } else if self.eat_op("..").is_some() {
                        is_slice = true;
                        start = Some(Box::new(first));
                        if !self.at_op("]") {
                            end = Some(Box::new(self.parse_expr()?));
                        }
                    } else {
                        start = Some(Box::new(first));
                    }
                }
                self.expect_op("]", "方括号 `[...]` 缺少右括号 `]`。")?;
                expr = if is_slice {
                    Expr::Slice {
                        obj: Box::new(expr),
                        start,
                        end,
                        from_end,
                        line,
                    }
                } else {
                    Expr::Index {
                        obj: Box::new(expr),
                        idx: start.unwrap_or_else(|| Box::new(Expr::Int(0, line))),
                        from_end,
                        line,
                    }
                };
            } else {
                break;
            }
        }
        Ok(expr)
    }

    fn parse_primary(&mut self) -> Result<Expr, KError> {
        let tk = self.peek(0).clone();
        match tk.kind {
            TokKind::Int(v) => {
                self.next_tok();
                Ok(Expr::Int(v, tk.line))
            }
            TokKind::Float(v) => {
                self.next_tok();
                Ok(Expr::Float(v, tk.line))
            }
            TokKind::Str(s) => {
                self.next_tok();
                Ok(Expr::Str(s, tk.line))
            }
            TokKind::Char(c) => {
                self.next_tok();
                Ok(Expr::Str(c.to_string(), tk.line))
            }
            TokKind::Kw(ref s) if s == "true" => {
                self.next_tok();
                Ok(Expr::Bool(true, tk.line))
            }
            TokKind::Kw(ref s) if s == "false" => {
                self.next_tok();
                Ok(Expr::Bool(false, tk.line))
            }
            TokKind::Kw(ref s) if s == "null" => {
                self.next_tok();
                Ok(Expr::Null(tk.line))
            }
            TokKind::Op(ref s) if s == "(" => {
                self.next_tok();
                let inner = self.parse_expr()?;
                self.expect_op(")", "圆括号缺少右括号 `)`。")?;
                Ok(inner)
            }
            TokKind::Op(ref s) if s == "[" => {
                let al = self.next_tok().line;
                let mut elems = Vec::new();
                if !self.at_op("]") {
                    let first = self.parse_expr()?;
                    if self.eat_op(";").is_some() {
                        let cnt = self.parse_expr()?;
                        self.expect_op("]", "数组填充写法缺少 `]`。")?;
                        return Ok(Expr::ArrFill {
                            val: Box::new(first),
                            count: Box::new(cnt),
                            line: al,
                        });
                    }
                    elems.push(first);
                    while self.eat_op(",").is_some() {
                        if self.at_op("]") {
                            break;
                        }
                        elems.push(self.parse_expr()?);
                    }
                }
                self.expect_op("]", "列表方括号缺少 `]`。")?;
                Ok(Expr::ArrLit(elems, al))
            }
            TokKind::Kw(ref s) if s == "if" => self.parse_if_expr(),
            TokKind::Kw(ref s) if s == "match" => self.parse_match_expr(),
            TokKind::Kw(ref s) if s == "block" => {
                self.next_tok();
                Ok(Expr::BlockExpr(self.parse_block()?))
            }
            TokKind::Id(ref name) => {
                let id_line = tk.line;
                let nm = name.clone();
                self.next_tok();
                if nm == "dictionary" && self.eat_op("<").is_some() {
                    let kt = self.parse_type()?;
                    self.expect_op(",", "dictionary 需要两个类型参数 `<键类型, 值类型>`。")?;
                    let vt = self.parse_type()?;
                    self.expect_op(">", "dictionary 类型缺少 `>`。")?;
                    self.expect_op("{", "dictionary 构造需要 `{}`。")?;
                    self.expect_op("}", "dictionary 构造缺少 `}`。")?;
                    return Ok(Expr::DictLit {
                        key_type: kt,
                        val_type: vt,
                        line: id_line,
                    });
                }
                if nm.starts_with(|c: char| c.is_ascii_uppercase()) && self.at_op("{") {
                    let fields = self.parse_field_init_list()?;
                    return Ok(Expr::StructLit {
                        name: nm,
                        fields,
                        line: id_line,
                    });
                }
                Ok(Expr::Id(nm, id_line))
            }
            _ => Err(KError::new(
                tk.line,
                format!("line {}: 这里缺少表达式，但遇到了 {:?}", tk.line, tk.kind),
                "检查这一行是不是多写或漏写了某个符号。",
            )),
        }
    }

    fn parse_if_expr(&mut self) -> Result<Expr, KError> {
        let line = self.eat_kw("if").unwrap_or(1);
        let cond = self.parse_cond_expr()?;
        let then_b = self.parse_block()?;
        let else_b = if self.eat_kw("else").is_some() {
            if self.at_kw("if") {
                Some(Box::new(self.parse_if_expr()?))
            } else {
                Some(Box::new(Expr::BlockExpr(self.parse_block()?)))
            }
        } else {
            None
        };
        Ok(Expr::If {
            cond: Box::new(cond),
            then_b,
            else_b,
            line,
        })
    }

    fn parse_match_expr(&mut self) -> Result<Expr, KError> {
        let line = self.eat_kw("match").unwrap_or(1);
        let subj = self.parse_cond_expr()?;
        self.expect_op("{", "`match` 后面缺少 `{`。")?;
        let mut arms = Vec::new();
        while !self.at_op("}") && !self.at_eof() {
            let mut pats = Vec::new();
            loop {
                if matches!(&self.peek(0).kind, TokKind::Id(s) if s == "_") {
                    self.next_tok();
                    pats.push(MatchPat::Wild);
                } else if matches!(&self.peek(0).kind, TokKind::Id(s) if s.starts_with(|c: char| c.is_ascii_uppercase()))
                {
                    let (vn, _) = self.expect_id("")?;
                    let bind = if self.eat_op("&").is_some() {
                        Some(self.expect_id("`&` 后缺少绑定名。")?.0)
                    } else if matches!(&self.peek(0).kind, TokKind::Id(_)) && !self.at_op("=>") {
                        Some(self.expect_id("")?.0)
                    } else {
                        None
                    };
                    pats.push(MatchPat::Variant { variant: vn, bind });
                } else {
                    pats.push(MatchPat::Expr(self.parse_expr()?));
                }
                if self.eat_op(",").is_none() {
                    break;
                }
            }
            self.expect_op(
                "=>",
                "`match` 的每个分支需要用 `=>` 连接条件和结果，例如 `90..101 => \"优秀\"`。",
            )?;
            let body = if self.at_op("{") {
                Expr::BlockExpr(self.parse_block()?)
            } else {
                self.parse_expr()?
            };
            arms.push(MatchArm { pats, body });
            self.eat_op(",");
        }
        self.expect_op("}", "`match` 缺少闭合的 `}`。")?;
        Ok(Expr::Match {
            subj: Box::new(subj),
            arms,
            line,
        })
    }
}

enum StmtOrTail {
    Stmt(Stmt),
    Tail(Expr),
}

// =========================================================================
// RUNTIME VALUES & EVALUATOR
// =========================================================================

#[derive(Clone, Debug)]
struct ArrData {
    type_name: String,
    growable: bool,
    items: Vec<Val>,
    is_slice: bool,
    slice_range: Option<(usize, usize)>,
}

#[derive(Clone, Debug)]
struct StructData {
    type_name: String,
    fields: BTreeMap<String, Val>,
}

#[derive(Clone, Debug)]
struct EnumData {
    type_name: String,
    variant: String,
    fields: BTreeMap<String, Val>,
}

#[derive(Clone, Debug)]
struct DictData {
    type_name: String,
    entries: Vec<(String, Val)>,
}

#[derive(Clone, Debug)]
enum RefTarget {
    ArrElem(Rc<RefCell<ArrData>>, usize),
    #[allow(dead_code)]
    BoxCell(Rc<RefCell<VarBox>>),
    DictEntry(Rc<RefCell<DictData>>, usize),
}

#[derive(Clone, Debug)]
enum Val {
    Int(i64),
    Float(f64),
    Bool(bool),
    Str(Rc<RefCell<String>>, bool),
    Null,
    Arr(Rc<RefCell<ArrData>>),
    Struct(Rc<RefCell<StructData>>),
    Enum(EnumData),
    EnumType(String),
    Dict(Rc<RefCell<DictData>>),
    Multi(Vec<Val>),
    Ref(RefTarget),
}

#[derive(Clone, Debug)]
struct VarBox {
    #[allow(dead_code)]
    name: String,
    mutable: bool,
    type_name: String,
    val: Val,
}

#[derive(Clone, Debug)]
struct Env {
    parent: Option<Rc<RefCell<Env>>>,
    vars: HashMap<String, Rc<RefCell<VarBox>>>,
    order: Vec<String>,
    defers: Vec<Stmt>,
}

impl Env {
    fn new(parent: Option<Rc<RefCell<Env>>>) -> Rc<RefCell<Self>> {
        Rc::new(RefCell::new(Self {
            parent,
            vars: HashMap::new(),
            order: Vec::new(),
            defers: Vec::new(),
        }))
    }

    fn define(
        env: &Rc<RefCell<Self>>,
        name: String,
        mutable: bool,
        type_name: String,
        val: Val,
    ) {
        let mut e = env.borrow_mut();
        if !e.vars.contains_key(&name) {
            e.order.push(name.clone());
        }
        e.vars.insert(
            name.clone(),
            Rc::new(RefCell::new(VarBox {
                name,
                mutable,
                type_name,
                val,
            })),
        );
    }

    fn lookup(env: &Rc<RefCell<Self>>, name: &str) -> Option<Rc<RefCell<VarBox>>> {
        let cur = env.borrow();
        if let Some(b) = cur.vars.get(name) {
            return Some(b.clone());
        }
        cur.parent.as_ref().and_then(|p| Self::lookup(p, name))
    }
}

enum Flow {
    Return(Vec<Val>, Option<String>),
    Break,
    Continue,
    Err(KError),
}

impl From<KError> for Flow {
    fn from(e: KError) -> Self {
        Self::Err(e)
    }
}

fn format_float(n: f64) -> String {
    if !n.is_finite() {
        return n.to_string();
    }
    let s = format!("{:.12}", n)
        .trim_end_matches('0')
        .trim_end_matches('.')
        .to_string();
    if s.contains('.') {
        s
    } else {
        format!("{s}.0")
    }
}

fn deref(v: &Val) -> Val {
    match v {
        Val::Ref(RefTarget::ArrElem(arr, idx)) => {
            arr.borrow().items.get(*idx).cloned().unwrap_or(Val::Null)
        }
        Val::Ref(RefTarget::BoxCell(cell)) => deref(&cell.borrow().val),
        Val::Ref(RefTarget::DictEntry(dict, idx)) => {
            dict.borrow().entries.get(*idx).map(|e| e.1.clone()).unwrap_or(Val::Null)
        }
        other => other.clone(),
    }
}

fn deep_clone(v: &Val) -> Val {
    match deref(v) {
        Val::Str(s, g) => Val::Str(Rc::new(RefCell::new(s.borrow().clone())), g),
        Val::Arr(a) => {
            let b = a.borrow();
            Val::Arr(Rc::new(RefCell::new(ArrData {
                type_name: b.type_name.clone(),
                growable: b.growable,
                items: b.items.iter().map(deep_clone).collect(),
                is_slice: b.is_slice,
                slice_range: b.slice_range,
            })))
        }
        Val::Struct(s) => {
            let b = s.borrow();
            let fields = b
                .fields
                .iter()
                .map(|(k, v)| (k.clone(), deep_clone(v)))
                .collect();
            Val::Struct(Rc::new(RefCell::new(StructData {
                type_name: b.type_name.clone(),
                fields,
            })))
        }
        Val::Enum(e) => Val::Enum(EnumData {
            type_name: e.type_name,
            variant: e.variant,
            fields: e.fields.iter().map(|(k, v)| (k.clone(), deep_clone(v))).collect(),
        }),
        other => other,
    }
}

fn val_type_name(v: &Val) -> String {
    match deref(v) {
        Val::Int(_) => "i64".into(),
        Val::Float(_) => "f64".into(),
        Val::Bool(_) => "bool".into(),
        Val::Str(_, g) => if g { "u8[>..]" } else { "const u8[:]" }.into(),
        Val::Null => "null".into(),
        Val::Arr(a) => a.borrow().type_name.clone(),
        Val::Struct(s) => s.borrow().type_name.clone(),
        Val::Enum(e) => e.type_name,
        Val::EnumType(n) => n,
        Val::Dict(d) => d.borrow().type_name.clone(),
        Val::Multi(_) => "multi".into(),
        Val::Ref(_) => "ref".into(),
    }
}

fn is_truthy(v: &Val) -> bool {
    match deref(v) {
        Val::Null => false,
        Val::Bool(b) => b,
        _ => true,
    }
}

struct Runtime {
    structs: HashMap<String, StructDecl>,
    enums: HashMap<String, EnumDecl>,
    fns: HashMap<String, Vec<FnDecl>>,
    global_env: Rc<RefCell<Env>>,
    vfs: HashMap<String, String>,
    outputs: Vec<String>,
    steps: Vec<ExecStep>,
    step_count: usize,
    call_depth: usize,
}

impl Runtime {
    fn new(prog: &Program) -> Self {
        let mut structs = HashMap::new();
        for s in &prog.structs {
            structs.insert(s.name.clone(), s.clone());
        }
        let mut enums = HashMap::new();
        for e in &prog.enums {
            enums.insert(e.name.clone(), e.clone());
        }
        let mut fns: HashMap<String, Vec<FnDecl>> = HashMap::new();
        for f in &prog.fns {
            fns.entry(f.name.clone()).or_default().push(f.clone());
        }
        Self {
            structs,
            enums,
            fns,
            global_env: Env::new(None),
            vfs: HashMap::new(),
            outputs: Vec::new(),
            steps: Vec::new(),
            step_count: 0,
            call_depth: 0,
        }
    }

    fn val_to_text(&mut self, v: &Val, in_container: bool, allow_custom: bool) -> String {
        match deref(v) {
            Val::Int(n) => n.to_string(),
            Val::Float(f) => format_float(f),
            Val::Bool(b) => if b { "true" } else { "false" }.into(),
            Val::Str(s, _) => {
                let raw = s.borrow().clone();
                if in_container {
                    format!("\"{raw}\"")
                } else {
                    raw
                }
            }
            Val::Null => "null".into(),
            Val::Arr(a) => {
                let items = a.borrow().items.clone();
                let parts: Vec<String> = items
                    .iter()
                    .map(|it| self.val_to_text(it, true, allow_custom))
                    .collect();
                format!("[{}]", parts.join(", "))
            }
            Val::Struct(s) => {
                let (tname, fields) = {
                    let b = s.borrow();
                    (b.type_name.clone(), b.fields.clone())
                };
                if allow_custom
                    && let Some(fmt_fn) = self.find_custom_format(&tname)
                {
                    let buf = Rc::new(RefCell::new(String::new()));
                    let _ = self.call_user_fn(
                        &fmt_fn,
                        vec![Val::Str(buf.clone(), true), Val::Struct(s.clone())],
                        fmt_fn.line,
                        &self.global_env.clone(),
                    );
                    return buf.borrow().clone();
                }
                let parts: Vec<String> = fields
                    .values()
                    .map(|fv| self.val_to_text(fv, true, false))
                    .collect();
                format!("{tname} {{ {} }}", parts.join(", "))
            }
            Val::Enum(e) => {
                if e.fields.is_empty() {
                    format!("{}.{}", e.type_name, e.variant)
                } else {
                    let parts: Vec<String> = e
                        .fields
                        .values()
                        .map(|fv| self.val_to_text(fv, true, false))
                        .collect();
                    format!("{}.{} {{ {} }}", e.type_name, e.variant, parts.join(", "))
                }
            }
            Val::Dict(d) => format!("dictionary({} 项)", d.borrow().entries.len()),
            Val::Multi(vs) => vs
                .iter()
                .map(|x| self.val_to_text(x, false, false))
                .collect::<Vec<_>>()
                .join(", "),
            Val::EnumType(n) => n,
            Val::Ref(_) => "ref".into(),
        }
    }

    fn find_custom_format(&self, type_name: &str) -> Option<FnDecl> {
        let list = self.fns.get("format")?;
        list.iter()
            .find(|f| {
                f.params.len() == 2
                    && f.params[1]
                        .type_name
                        .as_deref()
                        .map(|t| t.trim_end_matches('&') == type_name)
                        .unwrap_or(false)
            })
            .cloned()
    }

    fn snapshot_vars(&mut self, env: &Rc<RefCell<Env>>) -> Vec<VarSnap> {
        let mut chain = Vec::new();
        let mut cur = Some(env.clone());
        while let Some(c) = cur {
            chain.push(c.clone());
            cur = c.borrow().parent.clone();
        }
        chain.reverse();
        let mut list: Vec<VarSnap> = Vec::new();
        let mut idx_map: HashMap<String, usize> = HashMap::new();
        for sc in chain {
            let (order, vars) = {
                let b = sc.borrow();
                (b.order.clone(), b.vars.clone())
            };
            for nm in order {
                if nm == "_" {
                    continue;
                }
                let Some(vbox) = vars.get(&nm) else {
                    continue;
                };
                let (mutable, type_name, val) = {
                    let b = vbox.borrow();
                    (b.mutable, b.type_name.clone(), deref(&b.val))
                };
                let display = self.val_to_text(&val, false, false);
                let (kind, int_val, float_val, items, is_slice, slice_range, fields, enum_variant, growable) =
                    match &val {
                        Val::Int(n) => ("int", Some(*n), None, None, false, None, None, None, false),
                        Val::Float(f) => ("float", None, Some(*f), None, false, None, None, None, false),
                        Val::Bool(_) => ("bool", None, None, None, false, None, None, None, false),
                        Val::Str(_, g) => ("str", None, None, None, false, None, None, None, *g),
                        Val::Arr(a) => {
                            let ab = a.borrow();
                            let its = ab
                                .items
                                .iter()
                                .map(|it| self.val_to_text(it, false, false))
                                .collect();
                            (
                                "arr",
                                None,
                                None,
                                Some(its),
                                ab.is_slice,
                                ab.slice_range,
                                None,
                                None,
                                ab.growable,
                            )
                        }
                        Val::Struct(s) => {
                            let sb = s.borrow();
                            let fs = sb
                                .fields
                                .iter()
                                .map(|(k, v)| (k.clone(), self.val_to_text(v, false, false)))
                                .collect();
                            ("struct", None, None, None, false, None, Some(fs), None, false)
                        }
                        Val::Enum(e) => {
                            let fs = e
                                .fields
                                .iter()
                                .map(|(k, v)| (k.clone(), self.val_to_text(v, false, false)))
                                .collect();
                            (
                                "enum",
                                None,
                                None,
                                None,
                                false,
                                None,
                                Some(fs),
                                Some(e.variant.clone()),
                                false,
                            )
                        }
                        Val::Dict(_) => ("dict", None, None, None, false, None, None, None, true),
                        _ => ("null", None, None, None, false, None, None, None, false),
                    };
                let snap = VarSnap {
                    name: nm.clone(),
                    is_var: mutable,
                    type_name,
                    display,
                    kind,
                    int_val,
                    float_val,
                    items,
                    is_slice,
                    slice_range,
                    fields,
                    enum_variant,
                    growable,
                };
                if let Some(&pos) = idx_map.get(&nm) {
                    list[pos] = snap;
                } else {
                    idx_map.insert(nm, list.len());
                    list.push(snap);
                }
            }
        }
        list
    }

    fn record(
        &mut self,
        line: usize,
        narration: impl Into<String>,
        env: &Rc<RefCell<Env>>,
        event: Option<StepEvent>,
    ) -> Result<(), Flow> {
        self.step_count += 1;
        if self.step_count > 45_000 {
            return Err(Flow::Err(KError::new(
                line,
                format!("line {line}: 循环步数超过上限，已自动安全暂停"),
                "检查一下 `while` 或 `loop` 里，是不是忘了更新退出条件或漏写了 `break`！",
            )));
        }
        if self.steps.len() < 160 {
            let vars = self.snapshot_vars(env);
            self.steps.push(ExecStep {
                line,
                narration: narration.into(),
                outputs: self.outputs.clone(),
                vars,
                event,
            });
        }
        Ok(())
    }

    fn make_default(&self, type_name: Option<&str>) -> Val {
        match type_name.unwrap_or("") {
            t if t.starts_with("u8[>..]") => Val::Str(Rc::new(RefCell::new(String::new())), true),
            t if t.contains("[>..") => Val::Arr(Rc::new(RefCell::new(ArrData {
                type_name: t.to_string(),
                growable: true,
                items: Vec::new(),
                is_slice: false,
                slice_range: None,
            }))),
            "bool" => Val::Bool(false),
            "f64" | "f32" => Val::Float(0.0),
            t if t.starts_with("u8[") => Val::Str(Rc::new(RefCell::new(String::new())), false),
            _ => Val::Int(0),
        }
    }

    fn call_user_fn(
        &mut self,
        fn_decl: &FnDecl,
        args: Vec<Val>,
        call_line: usize,
        caller_env: &Rc<RefCell<Env>>,
    ) -> Result<Val, Flow> {
        self.call_depth += 1;
        if self.call_depth > 64 {
            self.call_depth -= 1;
            return Err(Flow::Err(KError::new(
                call_line,
                format!("line {call_line}: 函数调用层数过深"),
                "检查函数是不是无限调用了自己却没有结束条件。",
            )));
        }
        let fn_env = Env::new(Some(self.global_env.clone()));
        for (i, p) in fn_decl.params.iter().enumerate() {
            let av = if i < args.len() {
                args[i].clone()
            } else if let Some(def) = &p.default {
                self.eval_expr(def, &self.global_env.clone())?
            } else {
                self.call_depth -= 1;
                return Err(Flow::Err(KError::new(
                    call_line,
                    format!("line {call_line}: 调用 `{}` 时参数不够", fn_decl.name),
                    format!("函数 `{}` 需要至少 {} 个参数。", fn_decl.name, i + 1),
                )));
            };
            let is_ref_param = p.type_name.as_deref().is_some_and(|t| t.ends_with('&'));
            let val = if is_ref_param || matches!(deref(&av), Val::Arr(_) | Val::Dict(_) | Val::Str(_, true)) {
                av
            } else {
                deep_clone(&av)
            };
            let tname = p.type_name.clone().unwrap_or_else(|| val_type_name(&val));
            Env::define(&fn_env, p.name.clone(), is_ref_param || matches!(val, Val::Arr(_)), tname, val);
        }

        if fn_decl.name != "main" && fn_decl.name != "format" {
            let arg_txts: Vec<String> = args.iter().map(|a| self.val_to_text(a, false, false)).collect();
            self.record(
                call_line,
                format!("调用函数 `{}({})`：把原料送进加工小工坊", fn_decl.name, arg_txts.join(", ")),
                &fn_env,
                Some(StepEvent::Call {
                    fn_name: fn_decl.name.clone(),
                    args: arg_txts,
                }),
            )?;
        }

        let res = match self.exec_block(&fn_decl.body, &fn_env, true) {
            Ok(v) => v.unwrap_or(Val::Null),
            Err(Flow::Return(vals, target)) => {
                if target.is_none() || target.as_deref() == Some(fn_decl.name.as_str()) {
                    if vals.len() > 1 {
                        Val::Multi(vals)
                    } else {
                        vals.into_iter().next().unwrap_or(Val::Null)
                    }
                } else {
                    self.run_defers(&fn_env)?;
                    self.call_depth -= 1;
                    return Err(Flow::Return(vals, target));
                }
            }
            Err(other) => {
                self.run_defers(&fn_env)?;
                self.call_depth -= 1;
                return Err(other);
            }
        };

        self.run_defers(&fn_env)?;
        self.call_depth -= 1;
        if fn_decl.name != "main" && fn_decl.name != "format" {
            let ret_txt = self.val_to_text(&res, false, false);
            self.record(
                call_line,
                format!(
                    "函数 `{}` 加工完成，返回：{}",
                    fn_decl.name,
                    if ret_txt == "null" { "（无返回值）" } else { &ret_txt }
                ),
                caller_env,
                Some(StepEvent::ReturnVal {
                    fn_name: fn_decl.name.clone(),
                    result: ret_txt,
                }),
            )?;
        }
        Ok(res)
    }

    fn run_defers(&mut self, env: &Rc<RefCell<Env>>) -> Result<(), Flow> {
        let defers = {
            let mut b = env.borrow_mut();
            std::mem::take(&mut b.defers)
        };
        for st in defers.into_iter().rev() {
            self.exec_stmt(&st, env)?;
        }
        Ok(())
    }

    fn exec_block(
        &mut self,
        block: &Block,
        parent: &Rc<RefCell<Env>>,
        reuse: bool,
    ) -> Result<Option<Val>, Flow> {
        let env = if reuse {
            parent.clone()
        } else {
            Env::new(Some(parent.clone()))
        };
        let mut tail_val = None;
        let res = (|| -> Result<(), Flow> {
            for st in &block.stmts {
                self.exec_stmt(st, &env)?;
            }
            if let Some(t) = &block.tail {
                tail_val = Some(self.eval_expr(t, &env)?);
            }
            Ok(())
        })();
        if !reuse {
            let _ = self.run_defers(&env);
            let freed_growable = env
                .borrow()
                .vars
                .values()
                .filter(|b| match &b.borrow().val {
                    Val::Arr(a) => a.borrow().growable,
                    Val::Str(_, g) => *g,
                    _ => false,
                })
                .count();
            if freed_growable > 0 && res.is_ok() {
                let _ = self.record(
                    block.line,
                    format!("离开代码块 `}}`：数据栈书签一步退回，瞬间回收 {freed_growable} 块临时数据！"),
                    parent,
                    Some(StepEvent::ScopeExit {
                        count: freed_growable,
                    }),
                );
            }
        }
        res?;
        Ok(tail_val)
    }

    fn exec_stmt(&mut self, st: &Stmt, env: &Rc<RefCell<Env>>) -> Result<(), Flow> {
        match st {
            Stmt::VarDecl {
                is_var,
                names,
                type_name,
                is_ref_bind,
                init,
                line,
            } => {
                let init_val = if let Some(expr) = init {
                    self.eval_expr(expr, env)?
                } else {
                    self.make_default(type_name.as_deref())
                };
                if names.len() > 1 {
                    let vals = match init_val {
                        Val::Multi(vs) => vs,
                        one => vec![one],
                    };
                    let mut parts = Vec::new();
                    for (idx, nm) in names.iter().enumerate() {
                        let v = deep_clone(vals.get(idx).unwrap_or(&Val::Null));
                        let txt = self.val_to_text(&v, false, false);
                        parts.push(format!("{nm} = {txt}"));
                        Env::define(env, nm.clone(), *is_var, val_type_name(&v), v);
                    }
                    self.record(
                        *line,
                        format!("接收多个返回值：{}", parts.join("，")),
                        env,
                        None,
                    )?;
                    return Ok(());
                }
                let nm = &names[0];
                let mut v = if *is_ref_bind {
                    init_val
                } else {
                    deep_clone(&init_val)
                };
                if let Some(tn) = type_name {
                    if tn.starts_with("u8[>..]") {
                        if let Val::Arr(a) = &v
                            && a.borrow().items.is_empty()
                        {
                            v = Val::Str(Rc::new(RefCell::new(String::new())), true);
                        }
                    } else if let Val::Arr(a) = &v {
                        let mut ab = a.borrow_mut();
                        ab.type_name = tn.clone();
                        ab.growable = tn.contains("[>..");
                    }
                }
                let tn = type_name.clone().unwrap_or_else(|| val_type_name(&v));
                let txt = self.val_to_text(&v, false, false);
                Env::define(env, nm.clone(), *is_var || *is_ref_bind, tn, v);
                let kind_desc = if *is_ref_bind {
                    "绑定引用"
                } else if *is_var {
                    "创建可翻盖的 `var` 盒子"
                } else {
                    "创建贴封条的 `let` 盒子"
                };
                self.record(
                    *line,
                    format!("{kind_desc} `{nm}`，里面装着 {txt}"),
                    env,
                    Some(StepEvent::Decl {
                        name: nm.clone(),
                        is_var: *is_var,
                    }),
                )?;
                Ok(())
            }
            Stmt::Assign {
                op,
                target,
                rhs,
                line,
            } => {
                let rv = self.eval_expr(rhs, env)?;
                self.assign_target(target, op, rv, env, *line)
            }
            Stmt::IncDec { inc, target, line } => {
                self.assign_target(target, if *inc { "+=" } else { "-=" }, Val::Int(1), env, *line)
            }
            Stmt::ExprStmt(e) => {
                self.eval_expr(e, env)?;
                Ok(())
            }
            Stmt::Return {
                vals, from_target, ..
            } => {
                let mut out = Vec::new();
                for e in vals {
                    out.push(self.eval_expr(e, env)?);
                }
                Err(Flow::Return(out, from_target.clone()))
            }
            Stmt::Guard {
                cond,
                else_block,
                line,
            } => {
                let pass = is_truthy(&self.eval_expr(cond, env)?);
                self.record(
                    *line,
                    if pass {
                        "`guard` 门卫检查通过！放行进入下面的主逻辑"
                    } else {
                        "`guard` 门卫检查未通过，触发 `else` 提前离开"
                    },
                    env,
                    Some(StepEvent::Guard { passed: pass }),
                )?;
                if !pass {
                    self.exec_block(else_block, env, false)?;
                }
                Ok(())
            }
            Stmt::For {
                by_ref,
                v1,
                v2,
                iter,
                body,
                line,
            } => {
                if let Expr::Range { start, end, .. } = iter {
                    let s = as_int(&self.eval_expr(start, env)?, *line)?;
                    let e = as_int(&self.eval_expr(end, env)?, *line)?;
                    let total = (e - s).max(0) as usize;
                    for cur in s..e {
                        let le = Env::new(Some(env.clone()));
                        Env::define(&le, v1.clone(), false, "i64".into(), Val::Int(cur));
                        self.record(
                            *line,
                            format!("循环推进：`{v1} = {cur}`（范围 {s}..{e}）"),
                            &le,
                            Some(StepEvent::LoopTick {
                                var_name: v1.clone(),
                                iter: (cur - s) as usize,
                                total,
                            }),
                        )?;
                        match self.exec_block(body, &le, true) {
                            Ok(_) | Err(Flow::Continue) => {}
                            Err(Flow::Break) => break,
                            Err(other) => return Err(other),
                        }
                    }
                    return Ok(());
                }
                let target = deref(&self.eval_expr(iter, env)?);
                match target {
                    Val::Int(count) => {
                        let total = count.max(0) as usize;
                        for idx in 0..count {
                            let le = Env::new(Some(env.clone()));
                            Env::define(&le, v1.clone(), false, "i64".into(), Val::Int(idx));
                            self.record(
                                *line,
                                format!("第 {} / {count} 圈：`{v1} = {idx}`", idx + 1),
                                &le,
                                Some(StepEvent::LoopTick {
                                    var_name: v1.clone(),
                                    iter: idx as usize,
                                    total,
                                }),
                            )?;
                            match self.exec_block(body, &le, true) {
                                Ok(_) | Err(Flow::Continue) => {}
                                Err(Flow::Break) => break,
                                Err(other) => return Err(other),
                            }
                        }
                        Ok(())
                    }
                    Val::Arr(arr) => {
                        let total = arr.borrow().items.len();
                        for idx in 0..total {
                            let le = Env::new(Some(env.clone()));
                            let elem_val = if *by_ref {
                                Val::Ref(RefTarget::ArrElem(arr.clone(), idx))
                            } else {
                                deep_clone(&arr.borrow().items[idx])
                            };
                            let elem_txt = self.val_to_text(&elem_val, false, false);
                            Env::define(
                                &le,
                                v1.clone(),
                                *by_ref,
                                val_type_name(&elem_val),
                                elem_val,
                            );
                            if let Some(idx_nm) = v2 {
                                Env::define(&le, idx_nm.clone(), false, "i64".into(), Val::Int(idx as i64));
                            }
                            self.record(
                                *line,
                                format!(
                                    "{}列表第 {idx} 号车厢：{elem_txt}",
                                    if *by_ref { "按引用 `&` 摸到" } else { "取出" }
                                ),
                                &le,
                                Some(StepEvent::LoopTick {
                                    var_name: v1.clone(),
                                    iter: idx,
                                    total,
                                }),
                            )?;
                            match self.exec_block(body, &le, true) {
                                Ok(_) | Err(Flow::Continue) => {}
                                Err(Flow::Break) => break,
                                Err(other) => return Err(other),
                            }
                        }
                        Ok(())
                    }
                    _ => Err(Flow::Err(KError::new(
                        *line,
                        format!("line {line}: `for ... in` 右边必须是整数、范围或列表"),
                        "检查 `in` 后面的内容是不是整数、范围（如 `1..6`）或列表。",
                    ))),
                }
            }
            Stmt::While { cond, body, line } => {
                let mut iter = 0usize;
                loop {
                    let ok = is_truthy(&self.eval_expr(cond, env)?);
                    self.record(
                        *line,
                        if ok {
                            format!("`while` 条件成立，开始第 {} 轮循环", iter + 1)
                        } else {
                            "`while` 条件不再成立，结束循环".into()
                        },
                        env,
                        Some(StepEvent::LoopTick {
                            var_name: "while".into(),
                            iter,
                            total: iter + 1,
                        }),
                    )?;
                    if !ok {
                        break;
                    }
                    iter += 1;
                    match self.exec_block(body, env, false) {
                        Ok(_) | Err(Flow::Continue) => {}
                        Err(Flow::Break) => break,
                        Err(other) => return Err(other),
                    }
                }
                Ok(())
            }
            Stmt::Loop { body, line } => {
                let mut iter = 0usize;
                loop {
                    iter += 1;
                    self.record(*line, format!("进入 `loop` 第 {iter} 轮"), env, None)?;
                    match self.exec_block(body, env, false) {
                        Ok(_) | Err(Flow::Continue) => {}
                        Err(Flow::Break) => break,
                        Err(other) => return Err(other),
                    }
                }
                Ok(())
            }
            Stmt::Break => Err(Flow::Break),
            Stmt::Continue => Err(Flow::Continue),
            Stmt::Defer(inner) => {
                env.borrow_mut().defers.push((**inner).clone());
                Ok(())
            }
            Stmt::Block(b) => {
                self.exec_block(b, env, false)?;
                Ok(())
            }
        }
    }

    fn assign_target(
        &mut self,
        target: &Expr,
        op: &str,
        rhs: Val,
        env: &Rc<RefCell<Env>>,
        line: usize,
    ) -> Result<(), Flow> {
        match target {
            Expr::Id(name, _) => {
                let Some(vbox) = Env::lookup(env, name) else {
                    return Err(Flow::Err(KError::new(
                        line,
                        format!("line {line}: 找不到变量 `{name}`"),
                        format!("请先用 `var {name} = ...;` 创建它，再修改它的值。"),
                    )));
                };
                let (mutable, cur_val) = {
                    let b = vbox.borrow();
                    (b.mutable, b.val.clone())
                };
                if !mutable && op != ".=" {
                    return Err(Flow::Err(KError::new(
                        line,
                        format!("line {line}: cannot assign to let {name} (§4.4)"),
                        format!(
                            "盒子 `{name}` 是用 `let` 定义的（贴了封条不可修改）。如果你希望它能变化，把声明时的 `let` 改成 `var` 就好了！"
                        ),
                    )));
                }
                let next_v = if op == "=" || op == ".=" {
                    if op == ".=" { rhs } else { deep_clone(&rhs) }
                } else {
                    let bin = &op[..op.len() - 1];
                    apply_bin(bin, &deref(&cur_val), &deref(&rhs), line)?
                };
                let txt = self.val_to_text(&next_v, false, false);
                if op != ".=" {
                    match &cur_val {
                        Val::Ref(RefTarget::ArrElem(arr, idx)) => {
                            if let Some(slot) = arr.borrow_mut().items.get_mut(*idx) {
                                *slot = next_v;
                            }
                        }
                        Val::Ref(RefTarget::DictEntry(dict, idx)) => {
                            if let Some(ent) = dict.borrow_mut().entries.get_mut(*idx) {
                                ent.1 = next_v;
                            }
                        }
                        Val::Ref(RefTarget::BoxCell(cell)) => {
                            cell.borrow_mut().val = next_v;
                        }
                        _ => vbox.borrow_mut().val = next_v,
                    }
                } else {
                    vbox.borrow_mut().val = next_v;
                }
                self.record(
                    line,
                    format!("更新变量 `{name}` 为 {txt}"),
                    env,
                    Some(StepEvent::Assign {
                        name: name.clone(),
                        value: txt,
                    }),
                )?;
                Ok(())
            }
            Expr::Member { obj, prop, .. } => {
                let base = deref(&self.eval_expr(obj, env)?);
                let Val::Struct(st) = base else {
                    return Err(Flow::Err(KError::new(
                        line,
                        format!("line {line}: 无法修改 `.{prop}` 字段"),
                        "只有结构体字段可以直接修改。",
                    )));
                };
                let cur = st.borrow().fields.get(prop).cloned().unwrap_or(Val::Null);
                let next_v = if op == "=" {
                    deep_clone(&rhs)
                } else {
                    apply_bin(&op[..op.len() - 1], &deref(&cur), &deref(&rhs), line)?
                };
                let txt = self.val_to_text(&next_v, false, false);
                st.borrow_mut().fields.insert(prop.clone(), next_v);
                self.record(
                    line,
                    format!("修改结构体字段 `.{prop}` 为 {txt}"),
                    env,
                    Some(StepEvent::Assign {
                        name: prop.clone(),
                        value: txt,
                    }),
                )?;
                Ok(())
            }
            Expr::Index {
                obj, idx, from_end, ..
            } => {
                let base = deref(&self.eval_expr(obj, env)?);
                let Val::Arr(arr) = base else {
                    return Err(Flow::Err(KError::new(
                        line,
                        format!("line {line}: 只能按编号修改列表元素"),
                        "确认方括号前面是一个列表。",
                    )));
                };
                let raw_i = as_int(&self.eval_expr(idx, env)?, line)?;
                let len = arr.borrow().items.len() as i64;
                let real_i = if *from_end { len - raw_i } else { raw_i };
                if real_i < 0 || real_i >= len {
                    return Err(Flow::Err(KError::new(
                        line,
                        format!("line {line}: 编号 `{real_i}` 越界（列表共 {len} 项）"),
                        format!("列表编号从 0 开始，最大合法编号是 `{}`。", (len - 1).max(0)),
                    )));
                }
                let ui = real_i as usize;
                let cur = arr.borrow().items[ui].clone();
                let next_v = if op == "=" {
                    deep_clone(&rhs)
                } else {
                    apply_bin(&op[..op.len() - 1], &deref(&cur), &deref(&rhs), line)?
                };
                let txt = self.val_to_text(&next_v, false, false);
                arr.borrow_mut().items[ui] = next_v;
                self.record(line, format!("修改第 {ui} 号车厢为 {txt}"), env, None)?;
                Ok(())
            }
            _ => Err(Flow::Err(KError::new(
                line,
                format!("line {line}: 等号左边不能被赋值"),
                "等号左边必须是变量名、结构体字段或列表元素。",
            ))),
        }
    }

    fn eval_closure(&mut self, cl: &Closure, args: Vec<Val>, parent: &Rc<RefCell<Env>>) -> Result<Val, Flow> {
        let cenv = Env::new(Some(parent.clone()));
        for (i, p) in cl.params.iter().enumerate() {
            let v = args.get(i).cloned().unwrap_or(Val::Null);
            Env::define(&cenv, p.clone(), true, val_type_name(&v), v);
        }
        Ok(self.exec_block(&cl.body, &cenv, true)?.unwrap_or(Val::Null))
    }

    fn call_fn_by_name(
        &mut self,
        name: &str,
        args: Vec<Val>,
        block: Option<&Closure>,
        env: &Rc<RefCell<Env>>,
        line: usize,
    ) -> Result<Val, Flow> {
        match name {
            "print" => {
                let mut line_txt = String::new();
                for a in &args {
                    line_txt.push_str(&self.val_to_text(a, false, true));
                }
                self.outputs.push(line_txt.clone());
                self.record(
                    line,
                    format!("向屏幕输出：`\"{line_txt}\"`"),
                    env,
                    Some(StepEvent::Print(line_txt)),
                )?;
                Ok(Val::Null)
            }
            "str" => {
                let mut s = String::new();
                for a in &args {
                    s.push_str(&self.val_to_text(a, false, true));
                }
                Ok(Val::Str(Rc::new(RefCell::new(s)), true))
            }
            "format" => {
                let mut add = String::new();
                for a in args.iter().skip(1) {
                    add.push_str(&self.val_to_text(a, false, true));
                }
                if let Some(Val::Str(buf, _)) = args.first().map(deref) {
                    buf.borrow_mut().push_str(&add);
                }
                Ok(Val::Null)
            }
            "format_flt" => {
                if args.len() >= 3
                    && let Val::Str(buf, _) = deref(&args[0])
                {
                    let num = as_float(&args[1], line)?;
                    let dec = as_int(&args[2], line)?.max(0) as usize;
                    buf.borrow_mut().push_str(&format!("{num:.dec$}"));
                }
                Ok(Val::Null)
            }
            "copy" => Ok(args.first().map(deep_clone).unwrap_or(Val::Null)),
            "push" => {
                if args.len() < 2 {
                    return Ok(Val::Null);
                }
                match deref(&args[0]) {
                    Val::Str(buf, _) => {
                        let t = self.val_to_text(&args[1], false, false);
                        buf.borrow_mut().push_str(&t);
                        Ok(Val::Null)
                    }
                    Val::Arr(arr) => {
                        let elem = deep_clone(&args[1]);
                        let txt = self.val_to_text(&elem, false, false);
                        let new_idx = {
                            let mut ab = arr.borrow_mut();
                            ab.items.push(elem);
                            ab.items.len() - 1
                        };
                        self.record(
                            line,
                            format!("`.push({txt})`：在列表尾部接上第 {new_idx} 号新车厢（前车纹丝不动！）"),
                            env,
                            Some(StepEvent::Push {
                                index: new_idx,
                                value: txt,
                            }),
                        )?;
                        Ok(Val::Ref(RefTarget::ArrElem(arr, new_idx)))
                    }
                    _ => Ok(Val::Null),
                }
            }
            "pop" => {
                if let Some(Val::Arr(arr)) = args.first().map(deref) {
                    let Some(popped) = arr.borrow_mut().items.pop() else {
                        return Err(Flow::Err(KError::new(
                            line,
                            format!("line {line}: 列表已空，不能再 `.pop()`"),
                            "调用 `.pop()` 前请先确认 `list.len > 0`。",
                        )));
                    };
                    let txt = self.val_to_text(&popped, false, false);
                    self.record(
                        line,
                        format!("`.pop()`：从末尾拿走元素 {txt}"),
                        env,
                        Some(StepEvent::Pop { value: txt }),
                    )?;
                    return Ok(popped);
                }
                Ok(Val::Null)
            }
            "append" => {
                if args.len() >= 2 {
                    match (deref(&args[0]), deref(&args[1])) {
                        (Val::Str(dst, _), other) => {
                            let add = self.val_to_text(&other, false, false);
                            dst.borrow_mut().push_str(&add);
                        }
                        (Val::Arr(dst), Val::Arr(src)) => {
                            let clones: Vec<Val> =
                                src.borrow().items.iter().map(deep_clone).collect();
                            dst.borrow_mut().items.extend(clones);
                        }
                        _ => {}
                    }
                }
                Ok(Val::Null)
            }
            "clear" => {
                if let Some(v) = args.first().map(deref) {
                    match v {
                        Val::Arr(a) => a.borrow_mut().items.clear(),
                        Val::Str(s, _) => s.borrow_mut().clear(),
                        Val::Dict(d) => d.borrow_mut().entries.clear(),
                        _ => {}
                    }
                }
                Ok(Val::Null)
            }
            "trim" => {
                let s = args
                    .first()
                    .map(|a| self.val_to_text(a, false, false))
                    .unwrap_or_default();
                Ok(Val::Str(Rc::new(RefCell::new(s.trim().to_string())), false))
            }
            "split" => {
                let s = self.val_to_text(args.first().unwrap_or(&Val::Null), false, false);
                let sep = self.val_to_text(args.get(1).unwrap_or(&Val::Null), false, false);
                let items = s
                    .split(&sep)
                    .map(|p| Val::Str(Rc::new(RefCell::new(p.to_string())), false))
                    .collect();
                Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                    type_name: "const u8[:][>..]".into(),
                    growable: true,
                    items,
                    is_slice: false,
                    slice_range: None,
                }))))
            }
            "split_once" => {
                let s = self.val_to_text(args.first().unwrap_or(&Val::Null), false, false);
                let sep = self.val_to_text(args.get(1).unwrap_or(&Val::Null), false, false);
                if let Some((a, b)) = s.split_once(&sep) {
                    Ok(Val::Multi(vec![
                        Val::Str(Rc::new(RefCell::new(a.to_string())), false),
                        Val::Str(Rc::new(RefCell::new(b.to_string())), false),
                        Val::Bool(true),
                    ]))
                } else {
                    Ok(Val::Multi(vec![
                        Val::Str(Rc::new(RefCell::new(s)), false),
                        Val::Str(Rc::new(RefCell::new(String::new())), false),
                        Val::Bool(false),
                    ]))
                }
            }
            "words" => {
                let s = self.val_to_text(args.first().unwrap_or(&Val::Null), false, false);
                let items = s
                    .split_whitespace()
                    .map(|p| Val::Str(Rc::new(RefCell::new(p.to_string())), false))
                    .collect();
                Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                    type_name: "const u8[:][>..]".into(),
                    growable: true,
                    items,
                    is_slice: false,
                    slice_range: None,
                }))))
            }
            "each_split" => {
                let s = self.val_to_text(args.first().unwrap_or(&Val::Null), false, false);
                let sep = self.val_to_text(args.get(1).unwrap_or(&Val::Null), false, false);
                if let Some(cl) = block {
                    for part in s.split(&sep) {
                        let pv = Val::Str(Rc::new(RefCell::new(part.to_string())), false);
                        self.eval_closure(cl, vec![pv], env)?;
                    }
                }
                Ok(Val::Null)
            }
            "parse_int" => {
                let s = self.val_to_text(args.first().unwrap_or(&Val::Null), false, false);
                if let Ok(n) = s.trim().parse::<i64>() {
                    Ok(Val::Multi(vec![Val::Int(n), Val::Bool(true)]))
                } else {
                    Ok(Val::Multi(vec![Val::Int(0), Val::Bool(false)]))
                }
            }
            "parse_flt" => {
                let s = self.val_to_text(args.first().unwrap_or(&Val::Null), false, false);
                if let Ok(f) = s.trim().parse::<f64>() {
                    Ok(Val::Multi(vec![Val::Float(f), Val::Bool(true)]))
                } else {
                    Ok(Val::Multi(vec![Val::Float(0.0), Val::Bool(false)]))
                }
            }
            "sort" => {
                if let Some(Val::Arr(arr)) = args.first().map(deref) {
                    let mut items = arr.borrow().items.clone();
                    // Simple deterministic insertion sort so closures can borrow `self` cleanly
                    for i in 1..items.len() {
                        let mut j = i;
                        while j > 0 {
                            let before = if let Some(cl) = block {
                                is_truthy(&self.eval_closure(
                                    cl,
                                    vec![items[j].clone(), items[j - 1].clone()],
                                    env,
                                )?)
                            } else {
                                cmp_less(&items[j], &items[j - 1])
                            };
                            if before {
                                items.swap(j, j - 1);
                                j -= 1;
                            } else {
                                break;
                            }
                        }
                    }
                    arr.borrow_mut().items = items;
                    self.record(line, "`.sort()`：将列表重新排好队", env, None)?;
                }
                Ok(Val::Null)
            }
            "filter" => {
                if let (Some(Val::Arr(arr)), Some(cl)) = (args.first().map(deref), block) {
                    let (tname, items) = {
                        let b = arr.borrow();
                        (b.type_name.clone(), b.items.clone())
                    };
                    let mut kept = Vec::new();
                    for it in items {
                        if is_truthy(&self.eval_closure(cl, vec![it.clone()], env)?) {
                            kept.push(deep_clone(&it));
                        }
                    }
                    return Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                        type_name: tname,
                        growable: true,
                        items: kept,
                        is_slice: false,
                        slice_range: None,
                    }))));
                }
                Ok(Val::Null)
            }
            "map" => {
                if let (Some(Val::Arr(arr)), Some(cl)) = (args.first().map(deref), block) {
                    let (tname, items) = {
                        let b = arr.borrow();
                        (b.type_name.clone(), b.items.clone())
                    };
                    let mut out = Vec::new();
                    for it in items {
                        out.push(self.eval_closure(cl, vec![it], env)?);
                    }
                    return Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                        type_name: tname,
                        growable: true,
                        items: out,
                        is_slice: false,
                        slice_range: None,
                    }))));
                }
                Ok(Val::Null)
            }
            "fold" => {
                if let (Some(Val::Arr(arr)), Some(init), Some(cl)) =
                    (args.first().map(deref), args.get(1), block)
                {
                    let items = arr.borrow().items.clone();
                    let mut acc = deep_clone(init);
                    for it in items {
                        acc = self.eval_closure(cl, vec![acc, it], env)?;
                    }
                    return Ok(acc);
                }
                Ok(args.get(1).map(deep_clone).unwrap_or(Val::Int(0)))
            }
            "find" => {
                if args.len() >= 2 {
                    let hay = self.val_to_text(&args[0], false, false);
                    let needle = self.val_to_text(&args[1], false, false);
                    if let Some(pos) = hay.find(&needle) {
                        return Ok(Val::Int(pos as i64));
                    }
                }
                Ok(Val::Int(-1))
            }
            "insert" => {
                if args.len() >= 3
                    && let Val::Dict(d) = deref(&args[0])
                {
                    let k = self.val_to_text(&args[1], false, false);
                    let v = deep_clone(&args[2]);
                    let mut db = d.borrow_mut();
                    if let Some(pos) = db.entries.iter().position(|e| e.0 == k) {
                        db.entries[pos].1 = v;
                        return Ok(Val::Bool(false));
                    }
                    db.entries.push((k, v));
                    return Ok(Val::Bool(true));
                }
                Ok(Val::Bool(false))
            }
            "get" => {
                if args.len() >= 2
                    && let Val::Dict(d) = deref(&args[0])
                {
                    let k = self.val_to_text(&args[1], false, false);
                    if let Some((_, v)) = d.borrow().entries.iter().find(|e| e.0 == k) {
                        return Ok(v.clone());
                    }
                }
                Ok(Val::Null)
            }
            "update" => {
                if args.len() >= 3
                    && let (Val::Dict(d), Some(cl)) = (deref(&args[0]), block)
                {
                    let k = self.val_to_text(&args[1], false, false);
                    let init_v = deep_clone(&args[2]);
                    let idx = {
                        let mut db = d.borrow_mut();
                        if let Some(pos) = db.entries.iter().position(|e| e.0 == k) {
                            pos
                        } else {
                            db.entries.push((k, init_v));
                            db.entries.len() - 1
                        }
                    };
                    self.eval_closure(cl, vec![Val::Ref(RefTarget::DictEntry(d, idx))], env)?;
                }
                Ok(Val::Null)
            }
            "write_file" => {
                if args.len() >= 2 {
                    let p = self.val_to_text(&args[0], false, false);
                    let content = self.val_to_text(&args[1], false, false);
                    self.vfs.insert(p, content);
                    return Ok(Val::Bool(true));
                }
                Ok(Val::Bool(false))
            }
            "read_file" => {
                if args.len() >= 2 {
                    let p = self.val_to_text(&args[0], false, false);
                    if let (Some(content), Val::Str(buf, _)) =
                        (self.vfs.get(&p).cloned(), deref(&args[1]))
                    {
                        buf.borrow_mut().push_str(&content);
                        return Ok(Val::Bool(true));
                    }
                }
                Ok(Val::Bool(false))
            }
            "delete_file" => {
                if let Some(a) = args.first() {
                    let p = self.val_to_text(a, false, false);
                    self.vfs.remove(&p);
                }
                Ok(Val::Bool(true))
            }
            _ => {
                if let Some(list) = self.fns.get(name).cloned()
                    && let Some(decl) = list.first()
                {
                    return self.call_user_fn(decl, args, line, env);
                }
                Err(Flow::Err(KError::new(
                    line,
                    format!("line {line}: unknown function: {name}"),
                    format!(
                        "找不到名为 `{name}` 的函数。检查一下是不是拼错了一个字母，或忘了写 `import std;`？"
                    ),
                )))
            }
        }
    }

    fn eval_expr(&mut self, expr: &Expr, env: &Rc<RefCell<Env>>) -> Result<Val, Flow> {
        match expr {
            Expr::Int(n, _) => Ok(Val::Int(*n)),
            Expr::Float(f, _) => Ok(Val::Float(*f)),
            Expr::Str(s, _) => Ok(Val::Str(Rc::new(RefCell::new(s.clone())), false)),
            Expr::Bool(b, _) => Ok(Val::Bool(*b)),
            Expr::Null(_) => Ok(Val::Null),
            Expr::Id(nm, line) => {
                if let Some(b) = Env::lookup(env, nm) {
                    return Ok(b.borrow().val.clone());
                }
                if self.enums.contains_key(nm) {
                    return Ok(Val::EnumType(nm.clone()));
                }
                Err(Flow::Err(KError::new(
                    *line,
                    format!("line {line}: 找不到变量 `{nm}`"),
                    format!("请确认 `{nm}` 已经用 `let` 或 `var` 定义过，并且大小写完全一致。"),
                )))
            }
            Expr::Unary { op, expr, line } => {
                let v = deref(&self.eval_expr(expr, env)?);
                match op.as_str() {
                    "-" => match v {
                        Val::Int(n) => Ok(Val::Int(-n)),
                        Val::Float(f) => Ok(Val::Float(-f)),
                        _ => Err(Flow::Err(KError::new(*line, "只能对数字取负号", "确认 `-` 右边是数字。"))),
                    },
                    "!" => Ok(Val::Bool(!is_truthy(&v))),
                    _ => Ok(v),
                }
            }
            Expr::Bin { op, l, r, line } => {
                if op == "&&" {
                    let lv = self.eval_expr(l, env)?;
                    if !is_truthy(&lv) {
                        return Ok(Val::Bool(false));
                    }
                    return Ok(Val::Bool(is_truthy(&self.eval_expr(r, env)?)));
                }
                if op == "||" {
                    let lv = self.eval_expr(l, env)?;
                    if is_truthy(&lv) {
                        return Ok(Val::Bool(true));
                    }
                    return Ok(Val::Bool(is_truthy(&self.eval_expr(r, env)?)));
                }
                let lv = deref(&self.eval_expr(l, env)?);
                let rv = deref(&self.eval_expr(r, env)?);
                apply_bin(op, &lv, &rv, *line).map_err(Flow::Err)
            }
            Expr::Cast { expr, to, line } => {
                let v = deref(&self.eval_expr(expr, env)?);
                match to.as_str() {
                    "f64" | "f32" => Ok(Val::Float(as_float(&v, *line)?)),
                    "i64" | "i32" | "u8" => Ok(Val::Int(as_float(&v, *line)? as i64)),
                    _ => Ok(v),
                }
            }
            Expr::ArrLit(elems, _) => {
                let mut items = Vec::new();
                for e in elems {
                    items.push(deep_clone(&self.eval_expr(e, env)?));
                }
                Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                    type_name: "array".into(),
                    growable: false,
                    items,
                    is_slice: false,
                    slice_range: None,
                }))))
            }
            Expr::ArrFill { val, count, line } => {
                let v = self.eval_expr(val, env)?;
                let cnt = as_int(&self.eval_expr(count, env)?, *line)?.max(0) as usize;
                let items = (0..cnt).map(|_| deep_clone(&v)).collect();
                Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                    type_name: "array".into(),
                    growable: false,
                    items,
                    is_slice: false,
                    slice_range: None,
                }))))
            }
            Expr::DictLit {
                key_type, val_type, ..
            } => Ok(Val::Dict(Rc::new(RefCell::new(DictData {
                type_name: format!("dictionary<{key_type}, {val_type}>"),
                entries: Vec::new(),
            })))),
            Expr::StructLit { name, fields, line } => {
                let Some(decl) = self.structs.get(name).cloned() else {
                    return Err(Flow::Err(KError::new(
                        *line,
                        format!("line {line}: 找不到结构体 `{name}`"),
                        format!("请先在上面用 `struct {name} {{ ... }}` 定义它。"),
                    )));
                };
                let mut map = BTreeMap::new();
                for (idx, fd) in decl.fields.iter().enumerate() {
                    let given = fields
                        .iter()
                        .find(|(k, _)| k.as_deref() == Some(fd.name.as_str()))
                        .or_else(|| fields.get(idx).filter(|(k, _)| k.is_none()));
                    let val = if let Some((_, e)) = given {
                        deep_clone(&self.eval_expr(e, env)?)
                    } else if let Some(def) = &fd.default {
                        deep_clone(&self.eval_expr(def, &self.global_env.clone())?)
                    } else {
                        self.make_default(Some(&fd.type_name))
                    };
                    map.insert(fd.name.clone(), val);
                }
                Ok(Val::Struct(Rc::new(RefCell::new(StructData {
                    type_name: name.clone(),
                    fields: map,
                }))))
            }
            Expr::EnumLit {
                enum_name,
                variant,
                fields,
                ..
            } => {
                let mut map = BTreeMap::new();
                if let Some(ed) = self.enums.get(enum_name).cloned()
                    && let Some(vd) = ed.variants.iter().find(|v| v.name == *variant)
                {
                    for (idx, fd) in vd.fields.iter().enumerate() {
                        let given = fields
                            .iter()
                            .find(|(k, _)| k.as_deref() == Some(fd.name.as_str()))
                            .or_else(|| fields.get(idx));
                        let val = if let Some((_, e)) = given {
                            deep_clone(&self.eval_expr(e, env)?)
                        } else {
                            self.make_default(Some(&fd.type_name))
                        };
                        map.insert(fd.name.clone(), val);
                    }
                }
                Ok(Val::Enum(EnumData {
                    type_name: enum_name.clone(),
                    variant: variant.clone(),
                    fields: map,
                }))
            }
            Expr::Member { obj, prop, line } => {
                let base = deref(&self.eval_expr(obj, env)?);
                match base {
                    Val::EnumType(en) => Ok(Val::Enum(EnumData {
                        type_name: en,
                        variant: prop.clone(),
                        fields: BTreeMap::new(),
                    })),
                    Val::Arr(a) if prop == "len" => Ok(Val::Int(a.borrow().items.len() as i64)),
                    Val::Str(s, _) if prop == "len" => Ok(Val::Int(s.borrow().len() as i64)),
                    Val::Dict(d) if prop == "count" => {
                        Ok(Val::Int(d.borrow().entries.len() as i64))
                    }
                    Val::Struct(s) => s
                        .borrow()
                        .fields
                        .get(prop)
                        .cloned()
                        .ok_or_else(|| {
                            Flow::Err(KError::new(
                                *line,
                                format!("line {line}: 结构体没有字段 `.{prop}`"),
                                "检查字段名字是否拼写正确。",
                            ))
                        }),
                    Val::Enum(e) => e.fields.get(prop).cloned().ok_or_else(|| {
                        Flow::Err(KError::new(
                            *line,
                            format!("line {line}: 枚举变体没有字段 `.{prop}`"),
                            "检查枚举变体的字段名字是否正确。",
                        ))
                    }),
                    _ => Err(Flow::Err(KError::new(
                        *line,
                        format!("line {line}: 找不到属性 `.{prop}`"),
                        "检查这个值是否支持该字段或属性。",
                    ))),
                }
            }
            Expr::Index {
                obj,
                idx,
                from_end,
                line,
            } => {
                let base = deref(&self.eval_expr(obj, env)?);
                let raw = as_int(&self.eval_expr(idx, env)?, *line)?;
                match base {
                    Val::Arr(a) => {
                        let len = a.borrow().items.len() as i64;
                        let ri = if *from_end { len - raw } else { raw };
                        if ri < 0 || ri >= len {
                            return Err(Flow::Err(KError::new(
                                *line,
                                format!("line {line}: 索引 `{ri}` 越界（列表长度 {len}）"),
                                format!("列表编号从 0 开始，最大合法编号是 `{}`。", (len - 1).max(0)),
                            )));
                        }
                        Ok(a.borrow().items[ri as usize].clone())
                    }
                    Val::Str(s, _) => {
                        let cs: Vec<char> = s.borrow().chars().collect();
                        let len = cs.len() as i64;
                        let ri = if *from_end { len - raw } else { raw };
                        Ok(Val::Str(
                            Rc::new(RefCell::new(
                                cs.get(ri as usize).map(char::to_string).unwrap_or_default(),
                            )),
                            false,
                        ))
                    }
                    _ => Err(Flow::Err(KError::new(
                        *line,
                        format!("line {line}: 无法按索引读取这个值"),
                        "只有列表或字符串可以用 `[编号]` 读取。",
                    ))),
                }
            }
            Expr::Slice {
                obj,
                start,
                end,
                from_end,
                line,
            } => {
                let base = deref(&self.eval_expr(obj, env)?);
                match base {
                    Val::Arr(a) => {
                        let len = a.borrow().items.len();
                        let mut s = if let Some(se) = start {
                            as_int(&self.eval_expr(se, env)?, *line)?.max(0) as usize
                        } else {
                            0
                        };
                        if *from_end {
                            s = len.saturating_sub(s);
                        }
                        let e = if let Some(ee) = end {
                            as_int(&self.eval_expr(ee, env)?, *line)?.max(0) as usize
                        } else {
                            len
                        };
                        let s = s.min(len);
                        let e = e.clamp(s, len);
                        let sliced = a.borrow().items[s..e].to_vec();
                        Ok(Val::Arr(Rc::new(RefCell::new(ArrData {
                            type_name: "slice[:]".into(),
                            growable: false,
                            items: sliced,
                            is_slice: true,
                            slice_range: Some((s, e)),
                        }))))
                    }
                    Val::Str(st, _) => {
                        let cs: Vec<char> = st.borrow().chars().collect();
                        let len = cs.len();
                        let mut s = if let Some(se) = start {
                            as_int(&self.eval_expr(se, env)?, *line)?.max(0) as usize
                        } else {
                            0
                        };
                        if *from_end {
                            s = len.saturating_sub(s);
                        }
                        let e = if let Some(ee) = end {
                            as_int(&self.eval_expr(ee, env)?, *line)?.max(0) as usize
                        } else {
                            len
                        };
                        let s = s.min(len);
                        let e = e.clamp(s, len);
                        let txt: String = cs[s..e].iter().collect();
                        Ok(Val::Str(Rc::new(RefCell::new(txt)), false))
                    }
                    _ => Ok(Val::Null),
                }
            }
            Expr::Call {
                callee,
                args,
                block,
                line,
            } => match callee.as_ref() {
                Expr::Member { obj, prop, .. } => {
                    let recv = self.eval_expr(obj, env)?;
                    let mut all = vec![recv];
                    for a in args {
                        all.push(self.eval_expr(a, env)?);
                    }
                    self.call_fn_by_name(prop, all, block.as_ref(), env, *line)
                }
                Expr::Id(nm, _) => {
                    let ref_flags: Vec<bool> = self
                        .fns
                        .get(nm)
                        .and_then(|list| list.first())
                        .map(|f| {
                            f.params
                                .iter()
                                .map(|p| p.type_name.as_deref().is_some_and(|t| t.ends_with('&')))
                                .collect()
                        })
                        .unwrap_or_default();
                    let mut evaled = Vec::new();
                    for (idx, a) in args.iter().enumerate() {
                        if ref_flags.get(idx).copied().unwrap_or(false)
                            && let Expr::Id(var_nm, _) = a
                            && let Some(cell) = Env::lookup(env, var_nm)
                        {
                            evaled.push(Val::Ref(RefTarget::BoxCell(cell)));
                        } else {
                            evaled.push(self.eval_expr(a, env)?);
                        }
                    }
                    self.call_fn_by_name(nm, evaled, block.as_ref(), env, *line)
                }
                _ => Err(Flow::Err(KError::new(
                    *line,
                    format!("line {line}: 无法调用该表达式"),
                    "请确认圆括号前面是一个函数名。",
                ))),
            },
            Expr::If {
                cond,
                then_b,
                else_b,
                line,
            } => {
                let c = is_truthy(&self.eval_expr(cond, env)?);
                self.record(
                    *line,
                    if c {
                        "`if` 条件成立（true），驶入左侧分支！"
                    } else {
                        "`if` 条件不成立（false），转向 `else` 分支！"
                    },
                    env,
                    Some(StepEvent::Branch { taken_then: c }),
                )?;
                if c {
                    Ok(self.exec_block(then_b, env, false)?.unwrap_or(Val::Null))
                } else if let Some(eb) = else_b {
                    self.eval_expr(eb, env)
                } else {
                    Ok(Val::Null)
                }
            }
            Expr::Match { subj, arms, line } => {
                let sv = deref(&self.eval_expr(subj, env)?);
                let sv_txt = self.val_to_text(&sv, false, false);
                for (ai, arm) in arms.iter().enumerate() {
                    let mut matched = false;
                    let mut bind_pair: Option<(String, Val)> = None;
                    for pat in &arm.pats {
                        match pat {
                            MatchPat::Wild => {
                                matched = true;
                                break;
                            }
                            MatchPat::Variant { variant, bind } => {
                                if let Val::Enum(ed) = &sv
                                    && ed.variant == *variant
                                {
                                    matched = true;
                                    if let Some(bn) = bind {
                                        bind_pair = Some((bn.clone(), sv.clone()));
                                    }
                                    break;
                                }
                            }
                            MatchPat::Expr(Expr::Range { start, end, .. }) => {
                                let rs = as_int(&self.eval_expr(start, env)?, *line)?;
                                let re = as_int(&self.eval_expr(end, env)?, *line)?;
                                if let Val::Int(n) = sv
                                    && n >= rs
                                    && n < re
                                {
                                    matched = true;
                                    break;
                                }
                            }
                            MatchPat::Expr(pe) => {
                                let pv = deref(&self.eval_expr(pe, env)?);
                                if val_eq(&sv, &pv) {
                                    matched = true;
                                    break;
                                }
                            }
                        }
                    }
                    if matched {
                        self.record(
                            *line,
                            format!(
                                "`match` 精准命中第 {} 条通道（匹配值：{sv_txt}）",
                                ai + 1
                            ),
                            env,
                            Some(StepEvent::MatchHit {
                                arm_index: ai,
                                value: sv_txt,
                            }),
                        )?;
                        let menv = Env::new(Some(env.clone()));
                        if let Some((bn, bv)) = bind_pair {
                            Env::define(&menv, bn, false, val_type_name(&bv), bv);
                        }
                        return self.eval_expr(&arm.body, &menv);
                    }
                }
                Ok(Val::Null)
            }
            Expr::BlockExpr(b) => Ok(self.exec_block(b, env, false)?.unwrap_or(Val::Null)),
            Expr::Range { .. } => Ok(Val::Null),
        }
    }
}

fn as_int(v: &Val, line: usize) -> Result<i64, KError> {
    match deref(v) {
        Val::Int(n) => Ok(n),
        Val::Float(f) => Ok(f as i64),
        _ => Err(KError::new(
            line,
            format!("line {line}: 这里需要一个整数"),
            "检查一下这个位置是不是误传了文字或其他类型。",
        )),
    }
}

fn as_float(v: &Val, line: usize) -> Result<f64, KError> {
    match deref(v) {
        Val::Int(n) => Ok(n as f64),
        Val::Float(f) => Ok(f),
        _ => Err(KError::new(
            line,
            format!("line {line}: 这里需要一个数字"),
            "检查一下这个位置是不是误传了非数字类型。",
        )),
    }
}

fn cmp_less(a: &Val, b: &Val) -> bool {
    match (deref(a), deref(b)) {
        (Val::Int(x), Val::Int(y)) => x < y,
        (Val::Float(x), Val::Float(y)) => x < y,
        (Val::Int(x), Val::Float(y)) => (x as f64) < y,
        (Val::Float(x), Val::Int(y)) => x < (y as f64),
        _ => false,
    }
}

fn val_eq(a: &Val, b: &Val) -> bool {
    match (deref(a), deref(b)) {
        (Val::Null, Val::Null) => true,
        (Val::Int(x), Val::Int(y)) => x == y,
        (Val::Float(x), Val::Float(y)) => x == y,
        (Val::Int(x), Val::Float(y)) => (x as f64) == y,
        (Val::Float(x), Val::Int(y)) => x == (y as f64),
        (Val::Bool(x), Val::Bool(y)) => x == y,
        (Val::Str(x, _), Val::Str(y, _)) => *x.borrow() == *y.borrow(),
        _ => false,
    }
}

fn apply_bin(op: &str, l: &Val, r: &Val, line: usize) -> Result<Val, KError> {
    match op {
        "==" => return Ok(Val::Bool(val_eq(l, r))),
        "!=" => return Ok(Val::Bool(!val_eq(l, r))),
        _ => {}
    }
    match (l, r) {
        (Val::Int(a), Val::Int(b)) => match op {
            "+" => Ok(Val::Int(a.wrapping_add(*b))),
            "-" => Ok(Val::Int(a.wrapping_sub(*b))),
            "*" => Ok(Val::Int(a.wrapping_mul(*b))),
            "/" => {
                if *b == 0 {
                    Err(KError::new(
                        line,
                        format!("line {line}: 除以 0 错误！"),
                        "数学里 0 不能做除数，请先用 `if b == 0` 拦住或者改一个非零数字。",
                    ))
                } else {
                    Ok(Val::Int(a / b))
                }
            }
            "%" => {
                if *b == 0 {
                    Err(KError::new(
                        line,
                        format!("line {line}: 对 0 取余错误！"),
                        "求余数的右边不能是 0。",
                    ))
                } else {
                    Ok(Val::Int(a.rem_euclid(b.abs())))
                }
            }
            "<" => Ok(Val::Bool(a < b)),
            "<=" => Ok(Val::Bool(a <= b)),
            ">" => Ok(Val::Bool(a > b)),
            ">=" => Ok(Val::Bool(a >= b)),
            _ => Err(KError::new(line, format!("不支持运算 `{op}`"), "请检查运算符拼写。")),
        },
        (Val::Float(_), Val::Float(_))
        | (Val::Int(_), Val::Float(_))
        | (Val::Float(_), Val::Int(_)) => {
            let a = as_float(l, line)?;
            let b = as_float(r, line)?;
            match op {
                "+" => Ok(Val::Float(a + b)),
                "-" => Ok(Val::Float(a - b)),
                "*" => Ok(Val::Float(a * b)),
                "/" => {
                    if b == 0.0 {
                        Err(KError::new(
                            line,
                            format!("line {line}: 除以 0 错误！"),
                            "除数不能为 0。",
                        ))
                    } else {
                        Ok(Val::Float(a / b))
                    }
                }
                "<" => Ok(Val::Bool(a < b)),
                "<=" => Ok(Val::Bool(a <= b)),
                ">" => Ok(Val::Bool(a > b)),
                ">=" => Ok(Val::Bool(a >= b)),
                _ => Err(KError::new(line, format!("不支持运算 `{op}`"), "请检查运算符。")),
            }
        }
        _ => Err(KError::new(
            line,
            format!("line {line}: 类型不匹配，无法计算 `{op}`"),
            format!("运算符 `{op}` 两边类型不一致；拼接文字和数字请用 `str(...)` 或 `print(...)`。"),
        )),
    }
}

/// Run a complete K snippet inside the lightweight Rust VM and collect execution steps.
pub fn run_k(source: &str) -> RunResult {
    let tokens = match tokenize(source) {
        Ok(t) => t,
        Err(e) => {
            return RunResult {
                ok: false,
                error: Some(e),
                outputs: Vec::new(),
                steps: Vec::new(),
                final_vars: Vec::new(),
            };
        }
    };
    let prog = match Parser::new(tokens).parse_program() {
        Ok(p) => p,
        Err(e) => {
            return RunResult {
                ok: false,
                error: Some(e),
                outputs: Vec::new(),
                steps: Vec::new(),
                final_vars: Vec::new(),
            };
        }
    };
    let mut rt = Runtime::new(&prog);
    let global = rt.global_env.clone();
    for st in &prog.top_stmts {
        if let Err(Flow::Err(e)) = rt.exec_stmt(st, &global) {
            let final_vars = rt.steps.last().map(|s| s.vars.clone()).unwrap_or_default();
            return RunResult {
                ok: false,
                error: Some(e),
                outputs: rt.outputs,
                steps: rt.steps,
                final_vars,
            };
        }
    }
    if let Some(main_fn) = rt.fns.get("main").and_then(|l| l.first()).cloned()
        && let Err(Flow::Err(e)) = rt.call_user_fn(&main_fn, Vec::new(), main_fn.line, &global)
    {
        let final_vars = rt.steps.last().map(|s| s.vars.clone()).unwrap_or_default();
        return RunResult {
            ok: false,
            error: Some(e),
            outputs: rt.outputs,
            steps: rt.steps,
            final_vars,
        };
    }
    let final_vars = rt.steps.last().map(|s| s.vars.clone()).unwrap_or_default();
    RunResult {
        ok: true,
        error: None,
        outputs: rt.outputs,
        steps: rt.steps,
        final_vars,
    }
}
