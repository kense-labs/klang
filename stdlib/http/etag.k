// The K standard library: `http.etag` — pure-K RFC 9110 §8.8.3 ETag generator,
// parser, formatter, and strong/weak conditional precondition evaluator
// with formally verified comparison and wire-length invariants.

namespace etag;

import std;
import hash;
import hex;

root struct ETag {
    tag:  u8[>..] = [],
    weak: bool    = false,
}

fn etag_strong_eq_flags(a_weak: bool, b_weak: bool, bytes_eq: bool) -> bool
    ensures exact: result == (!a_weak && !b_weak && bytes_eq)
{
    return !a_weak && !b_weak && bytes_eq;
}

fn etag_weak_eq_flags(bytes_eq: bool) -> bool
    ensures exact: result == bytes_eq
{
    return bytes_eq;
}

fn etag_wire_len(tag_len: i64, weak: bool) -> i64
    requires 0 <= tag_len && tag_len <= 1000000
    ensures exact: (weak && result == tag_len + 4) || (!weak && result == tag_len + 2)
{
    return if weak { tag_len + 4 } else { tag_len + 2 };
}

fn etag_is_valid_byte(c: u8) -> bool
    ensures exact: result == (c == 0x21 || (c >= 0x23 && c <= 0x7e))
{
    return c == 0x21 || (c >= 0x23 && c <= 0x7e);
}

fn generate_from_bytes(payload: const u8[:], weak: bool, out: ETag&) {
    out.tag.clear();
    out.weak = weak;
    let h = hash::fnv1a_64(payload);
    var raw: u8[8] = [0; 8];
    for i in 8 {
        raw[7 - i] = ((h >> ((i * 8) as! u64)) & 0xFF) as! u8;
    }
    hex::encode(out.tag, raw[..]);
}

fn parse(raw: const u8[:], out: ETag&) -> bool {
    out.tag.clear();
    out.weak = false;
    var a: i64 = 0;
    var b = raw.len;
    while a < b && (raw[a] == ' ' || raw[a] == '\t') { a += 1; }
    while b > a && (raw[b - 1] == ' ' || raw[b - 1] == '\t') { b -= 1; }
    let t = raw[a..b];
    var pos: i64 = 0;
    if t.len >= 2 && t[0] == 'W' && t[1] == '/' {
        out.weak = true;
        pos = 2;
    }
    if pos + 2 > t.len || t[pos] != '"' || t[t.len - 1] != '"' { return false; }
    let inner = t[pos + 1..t.len - 1];
    for c in inner {
        if !etag_is_valid_byte(c) { return false; }
    }
    out.tag.append(inner);
    return true;
}

fn format_etag(e: const ETag&, out: u8[>..]&) -> i64 {
    if e.weak { out.append("W/"); }
    out.push('"');
    out.append(e.tag[..]);
    out.push('"');
    return etag_wire_len(e.tag.len, e.weak);
}

fn strong_eq(a: const ETag&, b: const ETag&) -> bool {
    return etag_strong_eq_flags(a.weak, b.weak, a.tag[..] == b.tag[..]);
}

fn weak_eq(a: const ETag&, b: const ETag&) -> bool {
    return etag_weak_eq_flags(a.tag[..] == b.tag[..]);
}

fn eval_list(header: const u8[:], current: const ETag&, strong: bool) -> bool {
    var a: i64 = 0;
    var b = header.len;
    while a < b && (header[a] == ' ' || header[a] == '\t') { a += 1; }
    while b > a && (header[b - 1] == ' ' || header[b - 1] == '\t') { b -= 1; }
    let h = header[a..b];
    if h.len == 0 { return false; }
    if h == "*" { return true; }
    var pos: i64 = 0;
    while pos < h.len {
        var in_q = false;
        var end = pos;
        while end < h.len {
            if h[end] == '"' { in_q = !in_q; }
            else if h[end] == ',' && !in_q { break; }
            end += 1;
        }
        var cand = ETag { .. };
        if parse(h[pos..end], cand) {
            if strong {
                if strong_eq(cand, current) { return true; }
            } else {
                if weak_eq(cand, current) { return true; }
            }
        }
        pos = if end < h.len { end + 1 } else { h.len };
    }
    return false;
}

fn if_match(header: const u8[:], current: const ETag&) -> bool {
    return eval_list(header, current, true);
}

fn if_none_match(header: const u8[:], current: const ETag&) -> bool {
    return eval_list(header, current, false);
}
