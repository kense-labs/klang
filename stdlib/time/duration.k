// The K standard library: `time.duration`: Human-readable (Go-style) and
// ISO-8601 duration parser and formatter with nanosecond i64 precision.

namespace duration;

import std;

const NS:     i64 = 1;
const US:     i64 = 1000;
const MS:     i64 = 1000000;
const SEC:    i64 = 1000000000;
const MIN:    i64 = 60 * SEC;
const HOUR:   i64 = 60 * MIN;
const DAY:    i64 = 24 * HOUR;
const MAX_NS: i64 = 0x7fffffffffffffff;

fn parse_unit_go(s: const u8[:], pos: i64&) -> i64 {
    if pos >= s.len { return 0; }
    let c = s[pos];
    if c == 'd' { pos += 1; return DAY; }
    if c == 'h' { pos += 1; return HOUR; }
    if c == 's' { pos += 1; return SEC; }
    if c == 'n' && pos + 1 < s.len && s[pos + 1] == 's' {
        pos += 2;
        return NS;
    }
    if c == 'u' && pos + 1 < s.len && s[pos + 1] == 's' {
        pos += 2;
        return US;
    }
    // UTF-8 micro sign U+00B5 (0xC2 0xB5) + 's'.
    if c == 0xc2 && pos + 2 < s.len && s[pos + 1] == 0xb5 && s[pos + 2] == 's' {
        pos += 3;
        return US;
    }
    if c == 'm' {
        if pos + 1 < s.len && s[pos + 1] == 's' {
            pos += 2;
            return MS;
        }
        pos += 1;
        return MIN;
    }
    return 0;
}

fn parse_number_part(s: const u8[:], pos: i64&, int_out: i64&, frac_num: i64&, frac_scale: i64&) -> bool {
    var whole:  i64 = 0;
    var digits: i64 = 0;
    while pos < s.len && s[pos] >= '0' && s[pos] <= '9' {
        let d: i64 = s[pos] - '0';
        if whole > (MAX_NS - d) / 10 { return false; }
        whole = whole * 10 + d;
        digits += 1;
        pos += 1;
    }
    var fnum:   i64 = 0;
    var fscale: i64 = 1;
    if pos < s.len && s[pos] == '.' {
        pos += 1;
        while pos < s.len && s[pos] >= '0' && s[pos] <= '9' {
            let d: i64 = s[pos] - '0';
            if fscale <= 100000000 {
                fnum = fnum * 10 + d;
                fscale *= 10;
            }
            digits += 1;
            pos += 1;
        }
    }
    if digits == 0 { return false; }
    int_out = whole;
    frac_num = fnum;
    frac_scale = fscale;
    return true;
}

fn add_scaled(total: i64&, whole: i64, fnum: i64, fscale: i64, unit: i64) -> bool {
    if whole > MAX_NS / unit { return false; }
    let w_ns = whole * unit;
    let f_ns = (fnum * (unit / fscale)) + ((fnum * (unit % fscale)) / fscale);
    if w_ns > MAX_NS - f_ns { return false; }
    let part = w_ns + f_ns;
    if total > MAX_NS - part { return false; }
    total += part;
    return true;
}

fn parse_iso(s: const u8[:], start: i64, total_out: i64&) -> bool {
    var pos = start + 1; // skip 'P'
    var in_time = false;
    var any = false;
    var total: i64 = 0;
    while pos < s.len {
        if s[pos] == 'T' {
            if in_time { return false; }
            in_time = true;
            pos += 1;
            continue;
        }
        var whole:  i64 = 0;
        var fnum:   i64 = 0;
        var fscale: i64 = 1;
        if !parse_number_part(s, pos, whole, fnum, fscale) { return false; }
        if pos >= s.len { return false; }
        let u = s[pos];
        pos += 1;
        var unit: i64 = 0;
        if !in_time && u == 'D' {
            unit = DAY;
        } else if in_time && u == 'H' {
            unit = HOUR;
        } else if in_time && u == 'M' {
            unit = MIN;
        } else if in_time && u == 'S' {
            unit = SEC;
        } else {
            return false;
        }
        if !add_scaled(total, whole, fnum, fscale, unit) { return false; }
        any = true;
    }
    if !any { return false; }
    total_out = total;
    return true;
}

// Parse a Go-style ("1h30m45s", "1.5s", "250ms", "500us", "2d4h", "-15m", "0")
// or ISO-8601 ("PT1H30M5S", "P2DT3H", "-PT1.5S") duration string into nanoseconds.
fn parse(s: const u8[:], ns_out: i64&) -> bool {
    if s.len == 0 { return false; }
    var pos: i64 = 0;
    var neg = false;
    if s[pos] == '-' {
        neg = true;
        pos += 1;
    } else if s[pos] == '+' {
        pos += 1;
    }
    if pos >= s.len { return false; }

    if pos + 1 == s.len && s[pos] == '0' {
        ns_out = 0;
        return true;
    }

    var total: i64 = 0;
    if s[pos] == 'P' {
        if !parse_iso(s, pos, total) { return false; }
    } else {
        while pos < s.len {
            var whole:  i64 = 0;
            var fnum:   i64 = 0;
            var fscale: i64 = 1;
            if !parse_number_part(s, pos, whole, fnum, fscale) { return false; }
            let unit = parse_unit_go(s, pos);
            if unit == 0 { return false; }
            if !add_scaled(total, whole, fnum, fscale, unit) { return false; }
        }
    }
    ns_out = if neg { -total } else { total };
    return true;
}

fn append_i64_dec(v: i64, out: u8[>..]&) {
    var digits: u8[20] = [0; 20];
    var n:      i64    = 0;
    var x = v;
    while x > 0 {
        digits[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(digits[n]);
    }
}

// Format a duration in nanoseconds as a compact Go-style string (e.g. "1h30m45s", "250ms", "0s").
fn format(ns: i64, out: u8[>..]&) {
    if ns == 0 {
        out.append("0s");
        return;
    }
    var rem = ns;
    if rem < 0 {
        out.push('-');
        rem = -rem;
    }
    if rem >= DAY {
        append_i64_dec(rem / DAY, out);
        out.push('d');
        rem %= DAY;
    }
    if rem >= HOUR {
        append_i64_dec(rem / HOUR, out);
        out.push('h');
        rem %= HOUR;
    }
    if rem >= MIN {
        append_i64_dec(rem / MIN, out);
        out.push('m');
        rem %= MIN;
    }
    if rem >= SEC {
        append_i64_dec(rem / SEC, out);
        out.push('s');
        rem %= SEC;
    }
    if rem >= MS {
        append_i64_dec(rem / MS, out);
        out.append("ms");
        rem %= MS;
    }
    if rem >= US {
        append_i64_dec(rem / US, out);
        out.append("us");
        rem %= US;
    }
    if rem > 0 {
        append_i64_dec(rem, out);
        out.append("ns");
    }
}

// Format a duration in nanoseconds as an ISO-8601 duration string (e.g. "P1DT2H3M4.5S", "PT0S").
fn format_iso8601(ns: i64, out: u8[>..]&) {
    if ns == 0 {
        out.append("PT0S");
        return;
    }
    var rem = ns;
    if rem < 0 {
        out.push('-');
        rem = -rem;
    }
    out.push('P');
    if rem >= DAY {
        append_i64_dec(rem / DAY, out);
        out.push('D');
        rem %= DAY;
    }
    if rem == 0 { return; }
    out.push('T');
    if rem >= HOUR {
        append_i64_dec(rem / HOUR, out);
        out.push('H');
        rem %= HOUR;
    }
    if rem >= MIN {
        append_i64_dec(rem / MIN, out);
        out.push('M');
        rem %= MIN;
    }
    if rem > 0 {
        let secs = rem / SEC;
        let frac = rem % SEC;
        if secs == 0 {
            out.push('0');
        } else {
            append_i64_dec(secs, out);
        }
        if frac > 0 {
            out.push('.');
            var fbuf: u8[9] = ['0'; 9];
            var x = frac;
            var idx: i64 = 8;
            while idx >= 0 {
                fbuf[idx] = ('0' + ((x % 10) as! u8));
                x /= 10;
                idx -= 1;
            }
            var end: i64 = 9;
            while end > 0 && fbuf[end - 1] == '0' { end -= 1; }
            out.append(fbuf[0..end]);
        }
        out.push('S');
    }
}
