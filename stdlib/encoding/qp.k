// The K standard library: `encoding.qp`: RFC 2045 §6.7 Quoted-Printable
// encoder and decoder (76-column soft line breaks, email & MIME safe).

namespace qp;

import std;

const HEX_UPPER: const u8[16] = "0123456789ABCDEF";

fn hex_val(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as! i32; }
    if c >= 'A' && c <= 'F' { return (10 + (c - 'A')) as! i32; }
    if c >= 'a' && c <= 'f' { return (10 + (c - 'a')) as! i32; }
    return -1;
}

fn emit_hex(b: u8, col: i64&, out: u8[>..]&) {
    if col + 3 > 75 {
        out.append("=\r\n");
        col = 0;
    }
    out.push('=');
    out.push(HEX_UPPER[(b >> 4) & 0xf]);
    out.push(HEX_UPPER[b & 0xf]);
    col += 3;
}

// RFC 2045 §6.7: Encode `src` into Quoted-Printable appended to `out` (max 76 chars/line).
fn encode(src: const u8[:], out: u8[>..]&) {
    var col: i64 = 0;
    var i:   i64 = 0;
    while i < src.len {
        let c = src[i];
        if c == '\r' && i + 1 < src.len && src[i + 1] == '\n' {
            out.append("\r\n");
            col = 0;
            i += 2;
            continue;
        }
        if c == '\n' {
            out.append("\r\n");
            col = 0;
            i += 1;
            continue;
        }
        let is_ws = c == ' ' || c == '\t';
        let at_eol = (i + 1 == src.len) || src[i + 1] == '\r' || src[i + 1] == '\n';
        let literal = (c >= 33 && c <= 126 && c != '=') || (is_ws && !at_eol);
        if literal {
            if col + 1 > 75 {
                out.append("=\r\n");
                col = 0;
            }
            out.push(c);
            col += 1;
        } else {
            emit_hex(c, col, out);
        }
        i += 1;
    }
}

// RFC 2045 §6.7: Decode Quoted-Printable `src` into `out`, stripping soft line breaks.
// Returns false (restoring `out`) on malformed `=` escape sequences.
fn decode(src: const u8[:], out: u8[>..]&) -> bool {
    let start_len = out.len;
    var i: i64 = 0;
    while i < src.len {
        let c = src[i];
        if c == '=' {
            if i + 1 >= src.len {
                out.resize(start_len);
                return false;
            }
            if src[i + 1] == '\n' {
                i += 2;
                continue;
            }
            if src[i + 1] == '\r' && i + 2 < src.len && src[i + 2] == '\n' {
                i += 3;
                continue;
            }
            if i + 2 >= src.len {
                out.resize(start_len);
                return false;
            }
            let hi = hex_val(src[i + 1]);
            let lo = hex_val(src[i + 2]);
            if hi < 0 || lo < 0 {
                out.resize(start_len);
                return false;
            }
            out.push(((hi << 4) | lo) as! u8);
            i += 3;
        } else {
            out.push(c);
            i += 1;
        }
    }
    return true;
}
