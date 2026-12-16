// The K standard library: `encoding.punycode`: RFC 3492 Punycode and IDNA
// `xn--` domain label codec over strict UTF-8 (`text.unicode`).

namespace punycode;

import std;
import text.unicode;

const BASE:         i64 = 36;
const TMIN:         i64 = 1;
const TMAX:         i64 = 26;
const SKEW:         i64 = 38;
const DAMP:         i64 = 700;
const INITIAL_BIAS: i64 = 72;
const INITIAL_N:    i64 = 128;
const MAX_DELTA:    i64 = 0x7fffffff;

fn adapt(delta_in: i64, num_points: i64, first_time: bool) -> i64 {
    var delta = if first_time { delta_in / DAMP } else { delta_in >> 1 };
    delta += delta / num_points;
    var k: i64 = 0;
    let thresh = ((BASE - TMIN) * TMAX) / 2;
    while delta > thresh {
        delta /= BASE - TMIN;
        k += BASE;
    }
    return k + ((BASE - TMIN + 1) * delta) / (delta + SKEW);
}

fn encode_digit(d: i64) -> u8 {
    if d < 26 { return ('a' + (d as! u8)); }
    return ('0' + ((d - 26) as! u8));
}

fn decode_digit(c: u8) -> i64 {
    if c >= 'a' && c <= 'z' { return (c - 'a') as! i64; }
    if c >= 'A' && c <= 'Z' { return (c - 'A') as! i64; }
    if c >= '0' && c <= '9' { return (26 + (c - '0')) as! i64; }
    return -1;
}

// RFC 3492 §6.3: Encode a UTF-8 string into its ASCII Punycode representation.
fn encode(utf8: const u8[:], out: u8[>..]&) -> bool {
    var cps: u32[>..] = [];
    var pos: i64      = 0;
    while pos < utf8.len {
        var cp: u32 = 0;
        var w:  i64 = 0;
        if !unicode::decode_rune(utf8, pos, cp, w) { return false; }
        cps.push(cp);
        pos += w;
    }

    var basic: i64 = 0;
    for i in cps.len {
        if cps[i] < 128 {
            out.push(cps[i] as! u8);
            basic += 1;
        }
    }
    var h = basic;
    if basic > 0 { out.push('-'); }

    var n = INITIAL_N;
    var delta: i64 = 0;
    var bias = INITIAL_BIAS;
    while h < cps.len {
        var m: i64 = 0x110000;
        for i in cps.len {
            let c: i64 = cps[i];
            if c >= n && c < m { m = c; }
        }
        delta += (m - n) * (h + 1);
        n = m;
        for i in cps.len {
            let c: i64 = cps[i];
            if c < n {
                delta += 1;
            } else if c == n {
                var q = delta;
                var k = BASE;
                while true {
                    let t = if k <= bias { TMIN } else if k >= bias + TMAX { TMAX } else { k - bias };
                    if q < t { break; }
                    out.push(encode_digit(t + (q - t) % (BASE - t)));
                    q = (q - t) / (BASE - t);
                    k += BASE;
                }
                out.push(encode_digit(q));
                bias = adapt(delta, h + 1, h == basic);
                delta = 0;
                h += 1;
            }
        }
        delta += 1;
        n += 1;
    }
    return true;
}

// RFC 3492 §6.2: Decode an ASCII Punycode string into UTF-8 appended to `out`.
fn decode(ascii: const u8[:], out: u8[>..]&) -> bool {
    var delim: i64 = -1;
    for i in ascii.len {
        if ascii[i] >= 128 { return false; }
        if ascii[i] == '-' { delim = i; }
    }
    var cps: u32[>..] = [];
    if delim > 0 {
        for i in delim { cps.push(ascii[i]); }
    }

    var n = INITIAL_N;
    var idx: i64 = 0;
    var bias = INITIAL_BIAS;
    var in_pos: i64 = if delim >= 0 { delim + 1 } else { 0 };
    while in_pos < ascii.len {
        let old_i = idx;
        var w: i64 = 1;
        var k = BASE;
        while true {
            if in_pos >= ascii.len { return false; }
            let d = decode_digit(ascii[in_pos]);
            in_pos += 1;
            if d < 0 { return false; }
            if d > (MAX_DELTA - idx) / w { return false; }
            idx += d * w;
            let t = if k <= bias { TMIN } else if k >= bias + TMAX { TMAX } else { k - bias };
            if d < t { break; }
            if w > MAX_DELTA / (BASE - t) { return false; }
            w *= BASE - t;
            k += BASE;
        }
        let next_len = cps.len + 1;
        bias = adapt(idx - old_i, next_len, old_i == 0);
        n += idx / next_len;
        idx %= next_len;
        if n > 0x10ffff || !unicode::is_valid_scalar(n as! u32) { return false; }
        // Insert `n` at position `idx`.
        cps.push(0);
        var j = cps.len - 1;
        while j > idx {
            cps[j] = cps[j - 1];
            j -= 1;
        }
        cps[idx] = n as! u32;
        idx += 1;
    }

    for i in cps.len {
        assert(unicode::encode_rune(cps[i], out));
    }
    return true;
}

// Convert a single DNS label to IDNA ASCII (`xn--...` if non-ASCII, unchanged if ASCII).
fn to_ascii_label(label: const u8[:], out: u8[>..]&) -> bool {
    var has_non_ascii = false;
    for i in label.len {
        if label[i] >= 128 {
            has_non_ascii = true;
            break;
        }
    }
    if !has_non_ascii {
        if label.len > 0 { out.append(label); }
        return true;
    }
    let start_len = out.len;
    out.append("xn--");
    if !encode(label, out) {
        out.resize(start_len);
        return false;
    }
    return true;
}

// Convert an IDNA ASCII label (`xn--...`, case-insensitive) back to UTF-8.
fn to_unicode_label(label: const u8[:], out: u8[>..]&) -> bool {
    if label.len >= 4 &&
       (label[0] == 'x' || label[0] == 'X') &&
       (label[1] == 'n' || label[1] == 'N') &&
       label[2] == '-' && label[3] == '-' {
        return decode(label[4..], out);
    }
    if label.len > 0 { out.append(label); }
    return true;
}
