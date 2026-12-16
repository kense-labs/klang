// The K standard library: `text.wrap`: UTF-8-aware word wrapping, line indentation,
// common-prefix dedenting, and ellipsis truncation for CLIs and formatted text.

namespace text_wrap;

import std;
import text.unicode;

fn is_space(c: u8) -> bool { return c == ' ' || c == '\t'; }

// Prefix every non-empty line of `text` with `prefix` and append to `out`.
fn indent(text: const u8[:], prefix: const u8[:], out: u8[>..]&) {
    var pos: i64 = 0;
    while pos < text.len {
        var line_end = pos;
        while line_end < text.len && text[line_end] != '\n' { line_end += 1; }
        if line_end > pos {
            if prefix.len > 0 { out.append(prefix); }
            out.append(text[pos..line_end]);
        }
        if line_end < text.len {
            out.push('\n');
            pos = line_end + 1;
        } else {
            break;
        }
    }
}

// Remove the longest common leading space/tab prefix shared by all non-blank lines.
fn dedent(text: const u8[:], out: u8[>..]&) {
    var min_lead: i64 = -1;
    var pos:      i64 = 0;
    while pos < text.len {
        var line_end = pos;
        while line_end < text.len && text[line_end] != '\n' { line_end += 1; }
        var lead = pos;
        while lead < line_end && is_space(text[lead]) { lead += 1; }
        if lead < line_end {
            let n = lead - pos;
            if min_lead < 0 || n < min_lead { min_lead = n; }
        }
        pos = line_end + 1;
    }
    if min_lead < 0 { min_lead = 0; }

    pos = 0;
    while pos < text.len {
        var line_end = pos;
        while line_end < text.len && text[line_end] != '\n' { line_end += 1; }
        var lead = pos;
        while lead < line_end && is_space(text[lead]) { lead += 1; }
        if lead < line_end {
            out.append(text[pos + min_lead..line_end]);
        }
        if line_end < text.len {
            out.push('\n');
            pos = line_end + 1;
        } else {
            break;
        }
    }
}

// Wrap `text` to at most `width >= 1` Unicode runes per line, preserving blank-line
// paragraph breaks and breaking individual words only when a word exceeds `width`.
fn wrap(text: const u8[:], width: i64, out: u8[>..]&) -> bool {
    if width <= 0 { return false; }
    var col: i64 = 0;
    var i:   i64 = 0;
    var emitted_any = false;
    while i < text.len {
        // Count consecutive newlines to detect paragraph breaks (\n\n).
        var nls: i64 = 0;
        while i < text.len && (is_space(text[i]) || text[i] == '\n' || text[i] == '\r') {
            if text[i] == '\n' { nls += 1; }
            i += 1;
        }
        if i >= text.len { break; }
        if nls >= 2 && emitted_any {
            out.append("\n\n");
            col = 0;
        }
        let wstart = i;
        while i < text.len && !is_space(text[i]) && text[i] != '\n' && text[i] != '\r' {
            i += 1;
        }
        let word = text[wstart..i];
        let rc = unicode::rune_count(word);
        let wlen = if rc >= 0 { rc } else { word.len };
        if col > 0 {
            if col + 1 + wlen <= width {
                out.push(' ');
                out.append(word);
                col += 1 + wlen;
                emitted_any = true;
                continue;
            }
            out.push('\n');
            col = 0;
        }
        if wlen <= width {
            out.append(word);
            col = wlen;
        } else {
            // Hard-break an overlong single word on UTF-8 rune boundaries.
            var wp: i64 = 0;
            while wp < word.len {
                if col == width {
                    out.push('\n');
                    col = 0;
                }
                var cp: u32 = 0;
                var rw: i64 = 1;
                let ok = unicode::decode_rune(word, wp, cp, rw);
                let step = if ok { rw } else { 1 };
                out.append(word[wp..wp + step]);
                wp += step;
                col += 1;
            }
        }
        emitted_any = true;
    }
    return true;
}

// Truncate UTF-8 `text` to at most `max_runes` runes, appending `"..."` if truncated
// (when `max_runes >= 3`, or taking first `max_runes` runes when `max_runes < 3`).
fn truncate_ellipsis(text: const u8[:], max_runes: i64, out: u8[>..]&) {
    if max_runes <= 0 { return; }
    let rc = unicode::rune_count(text);
    let total = if rc >= 0 { rc } else { text.len };
    if total <= max_runes {
        if text.len > 0 { out.append(text); }
        return;
    }
    let keep = if max_runes >= 3 { max_runes - 3 } else { max_runes };
    var pos:   i64 = 0;
    var taken: i64 = 0;
    while pos < text.len && taken < keep {
        var cp: u32 = 0;
        var rw: i64 = 1;
        let ok = unicode::decode_rune(text, pos, cp, rw);
        let step = if ok { rw } else { 1 };
        out.append(text[pos..pos + step]);
        pos += step;
        taken += 1;
    }
    if max_runes >= 3 { out.append("..."); }
}
