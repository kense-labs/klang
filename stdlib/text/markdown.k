// Pure-K XSS-safe Markdown-to-HTML renderer (CommonMark subset).
// Always HTML-escapes text/attributes and blocks unsafe URL schemes (`javascript:`, `data:`, `vbscript:`).
namespace markdown;

import std;

fn escape_html(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else if c == '"' { out.append("&quot;"); }
        else { out.push(c); }
    }
}

fn to_lower(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return (c - 'A' + 'a') as! u8; }
    return c;
}

fn starts_icase(s: const u8[:], pref: const u8[:]) -> bool {
    if s.len < pref.len { return false; }
    for i in pref.len { if to_lower(s[i]) != to_lower(pref[i]) { return false; } }
    return true;
}

// Allow http:, https:, mailto:, relative paths, and fragment links; reject script/data schemes.
fn is_safe_url(u: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < u.len && (u[i] == ' ' || u[i] == '\t') { i += 1; }
    let s = u[i..];
    if s.len == 0 { return false; }
    if starts_icase(s, "http://") || starts_icase(s, "https://") || starts_icase(s, "mailto:") {
        return true;
    }
    // Relative URL (no ':' before first '/', '?', or '#')
    for k in s.len {
        let c = s[k];
        if c == '/' || c == '?' || c == '#' { return true; }
        if c == ':' { return false; }
    }
    return true;
}

fn find_char(s: const u8[:], from: i64, ch: u8) -> i64 {
    var i = from;
    while i < s.len {
        if s[i] == ch { return i; }
        i += 1;
    }
    return -1;
}

fn find_double_star(s: const u8[:], from: i64) -> i64 {
    var i = from;
    while i + 1 < s.len {
        if s[i] == '*' && s[i + 1] == '*' { return i; }
        i += 1;
    }
    return -1;
}

fn render_inline(s: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < s.len {
        let c = s[i];
        if c == '`' {
            let end = find_char(s, i + 1, '`');
            if end > i + 1 {
                out.append("<code>");
                escape_html(s[i + 1..end], out);
                out.append("</code>");
                i = end + 1;
                continue;
            }
        }
        if c == '*' && i + 1 < s.len && s[i + 1] == '*' {
            let end = find_double_star(s, i + 2);
            if end > i + 2 {
                out.append("<strong>");
                escape_html(s[i + 2..end], out);
                out.append("</strong>");
                i = end + 2;
                continue;
            }
        }
        if c == '*' {
            let end = find_char(s, i + 1, '*');
            if end > i + 1 {
                out.append("<em>");
                escape_html(s[i + 1..end], out);
                out.append("</em>");
                i = end + 1;
                continue;
            }
        }
        if c == '[' {
            let rb = find_char(s, i + 1, ']');
            if rb > i + 1 && rb + 1 < s.len && s[rb + 1] == '(' {
                let rp = find_char(s, rb + 2, ')');
                if rp > rb + 2 {
                    let text = s[i + 1..rb];
                    let href = s[rb + 2..rp];
                    if is_safe_url(href) {
                        out.append("<a href=\"");
                        escape_html(href, out);
                        out.append("\">");
                        escape_html(text, out);
                        out.append("</a>");
                    } else {
                        escape_html(text, out);
                    }
                    i = rp + 1;
                    continue;
                }
            }
        }
        escape_html(s[i..i + 1], out);
        i += 1;
    }
}

fn is_hr(line: const u8[:]) -> bool {
    if line.len < 3 { return false; }
    let ch = line[0];
    if ch != '-' && ch != '*' && ch != '_' { return false; }
    for i in line.len { if line[i] != ch { return false; } }
    return true;
}

fn ol_prefix_len(line: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < line.len && line[i] >= '0' && line[i] <= '9' { i += 1; }
    if i > 0 && i + 1 < line.len && line[i] == '.' && line[i + 1] == ' ' { return i + 2; }
    return 0;
}

// Render Markdown source to sanitized HTML, appending into `out`.
fn to_html(src: const u8[:], out: u8[>..]&) {
    var pos: i64 = 0;
    var in_code = false;
    var in_ul = false;
    var in_ol = false;

    while pos < src.len {
        let ls = pos;
        var le = pos;
        while le < src.len && src[le] != '\n' { le += 1; }
        var te = le;
        if te > ls && src[te - 1] == '\r' { te -= 1; }
        pos = if le < src.len { le + 1 } else { le };
        let line = src[ls..te];

        // Fenced code block toggle ```
        if line.len >= 3 && line[0] == '`' && line[1] == '`' && line[2] == '`' {
            if in_ul { out.append("</ul>\n"); in_ul = false; }
            if in_ol { out.append("</ol>\n"); in_ol = false; }
            if !in_code {
                out.append("<pre><code>");
                in_code = true;
            } else {
                out.append("</code></pre>\n");
                in_code = false;
            }
            continue;
        }
        if in_code {
            escape_html(line, out);
            out.push('\n');
            continue;
        }

        // Blank line closes open lists
        if line.len == 0 {
            if in_ul { out.append("</ul>\n"); in_ul = false; }
            if in_ol { out.append("</ol>\n"); in_ol = false; }
            continue;
        }

        // Unordered list `- item` or `* item`
        if line.len >= 2 && (line[0] == '-' || line[0] == '*') && line[1] == ' ' {
            if in_ol { out.append("</ol>\n"); in_ol = false; }
            if !in_ul { out.append("<ul>\n"); in_ul = true; }
            out.append("<li>");
            render_inline(line[2..], out);
            out.append("</li>\n");
            continue;
        }

        // Ordered list `1. item`
        let olp = ol_prefix_len(line);
        if olp > 0 {
            if in_ul { out.append("</ul>\n"); in_ul = false; }
            if !in_ol { out.append("<ol>\n"); in_ol = true; }
            out.append("<li>");
            render_inline(line[olp..], out);
            out.append("</li>\n");
            continue;
        }

        if in_ul { out.append("</ul>\n"); in_ul = false; }
        if in_ol { out.append("</ol>\n"); in_ol = false; }

        // Horizontal rule
        if is_hr(line) {
            out.append("<hr/>\n");
            continue;
        }

        // Heading `#`..`######`
        if line[0] == '#' {
            var lvl: i64 = 0;
            while lvl < line.len && lvl < 6 && line[lvl] == '#' { lvl += 1; }
            if lvl < line.len && line[lvl] == ' ' {
                out.append("<h");
                format(out, lvl);
                out.push('>');
                render_inline(line[lvl + 1..], out);
                out.append("</h");
                format(out, lvl);
                out.append(">\n");
                continue;
            }
        }

        // Blockquote `> text`
        if line[0] == '>' {
            let start = if line.len > 1 && line[1] == ' ' { 2 } else { 1 };
            out.append("<blockquote>");
            render_inline(line[start..], out);
            out.append("</blockquote>\n");
            continue;
        }

        // Paragraph
        out.append("<p>");
        render_inline(line, out);
        out.append("</p>\n");
    }

    if in_code { out.append("</code></pre>\n"); }
    if in_ul { out.append("</ul>\n"); }
    if in_ol { out.append("</ol>\n"); }
}
