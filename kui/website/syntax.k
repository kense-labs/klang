// Shared escaped syntax markup for KUI static docs examples and fetched K source files.
// Exact 1:1 port of KUI website/syntax.rs extended for K language + shell.

namespace kui_syntax;

import std;

fn escape_html(text: const u8[:], out: u8[>..]&) {
    for i in 0..text.len {
        let ch = text[i];
        if ch == '&' { out.append("&amp;"); }
        else if ch == '<' { out.append("&lt;"); }
        else if ch == '>' { out.append("&gt;"); }
        else if ch == '"' { out.append("&quot;"); }
        else if ch == '\'' { out.append("&#39;"); }
        else { out.push(ch); }
    }
}

fn is_ident(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'
}

fn is_digit(c: u8) -> bool {
    c >= '0' && c <= '9'
}

fn is_upper(c: u8) -> bool {
    c >= 'A' && c <= 'Z'
}

fn is_k_keyword(w: const u8[:]) -> bool {
    w == "import" || w == "from" || w == "namespace" || w == "let" || w == "var"
        || w == "fn" || w == "struct" || w == "root" || w == "enum" || w == "if"
        || w == "else" || w == "match" || w == "for" || w == "in" || w == "while"
        || w == "break" || w == "continue" || w == "return" || w == "const" || w == "as"
        || w == "defer" || w == "guard" || w == "async" || w == "await" || w == "extern"
        || w == "export" || w == "own" || w == "recursive" || w == "use" || w == "pub"
}

fn highlight_line(line: const u8[:], shell: bool, out: u8[>..]&) {
    var i: i64 = 0;
    var cmd_start = true;
    while i < line.len {
        let ch = line[i];
        var end = i + 1;
        var kind: const u8[:] = "";

        if shell && (ch == '|' || ch == '&' || ch == ';' || ch == '(' || ch == ')' || ch == '<' || ch == '>') {
            cmd_start = true;
            kind = "keyword";
        } else if (!shell && i + 1 < line.len && ch == '/' && line[i + 1] == '/') || (shell && ch == '#') {
            end = line.len;
            kind = "comment";
        } else if ch == '"' || (shell && ch == '\'') {
            var j = i + 1;
            var esc = false;
            while j < line.len {
                let c2 = line[j];
                if c2 == ch && !esc {
                    j += 1;
                    break;
                }
                esc = (c2 == '\\') && !esc;
                j += 1;
            }
            end = j;
            kind = "string";
        } else if shell && ch != ' ' && ch != '\t' {
            var j = i + 1;
            while j < line.len {
                let c2 = line[j];
                if c2 == ' ' || c2 == '\t' || c2 == '"' || c2 == '\'' || c2 == '|' || c2 == '&' || c2 == ';' { break; }
                j += 1;
            }
            end = j;
            let word = line[i..end];
            if word[0] == '-' {
                kind = "keyword";
            } else if word[0] == '$' || is_digit(word[0]) {
                kind = "number";
            } else if cmd_start {
                cmd_start = false;
                kind = "tag";
            } else {
                var has_slash = false;
                for k in 0..word.len { if word[k] == '/' { has_slash = true; break; } }
                if has_slash || word[0] == '@' { kind = "string"; }
            }
        } else if is_ident(ch) {
            var j = i + 1;
            while j < line.len && is_ident(line[j]) { j += 1; }
            end = j;
            let word = line[i..end];
            if is_k_keyword(word) {
                kind = "keyword";
            } else if word == "true" || word == "false" || word == "null" || is_digit(ch) {
                kind = "number";
            } else if is_upper(ch) || (end < line.len && line[end] == '(') {
                kind = "tag";
            }
        }

        if kind.len == 0 {
            escape_html(line[i..end], out);
        } else {
            out.append("<span class=\"syn-");
            out.append(kind);
            out.append("\">");
            escape_html(line[i..end], out);
            out.append("</span>");
        }
        i = end;
    }
}

fn highlight(source: const u8[:], shell: bool, out: u8[>..]&) {
    var start: i64 = 0;
    var first = true;
    for i in 0..(source.len + 1) {
        if i == source.len || source[i] == '\n' {
            if !first { out.push('\n'); }
            first = false;
            var line_end = i;
            if line_end > start && source[line_end - 1] == '\r' { line_end -= 1; }
            out.append("<span class=\"line\">");
            highlight_line(source[start..line_end], shell, out);
            out.append("</span>");
            start = i + 1;
        }
    }
}
