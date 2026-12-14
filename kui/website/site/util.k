// Shared string/template/file utilities for the pure-K KUI static site generator.

namespace kui_site;

import std;
import os;
import kui_web.syntax;

fn esc(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    kui_syntax::escape_html(s, out);
    out
}

fn tr(en: bool, english: const u8[:], chinese: const u8[:]) -> const u8[:] {
    if en { english } else { chinese }
}

fn to_lower(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for i in 0..s.len {
        let ch = s[i];
        if ch >= 'A' && ch <= 'Z' {
            out.push(ch + 32);
        } else {
            out.push(ch);
        }
    }
    out
}

fn replace_all(src: const u8[:], from: const u8[:], to: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if from.len == 0 {
        out.append(src);
        return out;
    }
    var i: i64 = 0;
    while i < src.len {
        if i + from.len <= src.len {
            var eq = true;
            for j in 0..from.len {
                if src[i + j] != from[j] { eq = false; break; }
            }
            if eq {
                out.append(to);
                i += from.len;
                continue;
            }
        }
        out.push(src[i]);
        i += 1;
    }
    out
}

fn replace_in_place(buf: u8[>..]&, from: const u8[:], to: const u8[:]) {
    let next = replace_all(buf, from, to);
    buf.resize(0);
    buf.append(next);
}

fn replace_once(src: const u8[:], from: const u8[:], to: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if from.len == 0 {
        out.append(src);
        return out;
    }
    var i: i64 = 0;
    var done = false;
    while i < src.len {
        if !done && i + from.len <= src.len {
            var eq = true;
            for j in 0..from.len {
                if src[i + j] != from[j] { eq = false; break; }
            }
            if eq {
                out.append(to);
                i += from.len;
                done = true;
                continue;
            }
        }
        out.push(src[i]);
        i += 1;
    }
    out
}

fn read_text(path: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if !read_file(path, out) {
        abort(str("kui-site: missing required asset file: ", path));
    }
    out
}

fn format_hex6(v: u32) -> u8[>..] {
    var out: u8[>..] = [];
    let hex = "0123456789abcdef";
    for s in 0..6 {
        let shift = ((5 - s) * 4) as u32;
        let nib = ((v >> shift) & 0xF) as i64;
        out.push(hex[nib]);
    }
    out
}
