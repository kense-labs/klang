// The K standard library: `fmt` — placeholder string formatting, padding,
// human-readable sizes, and overflow-checked numeric/boolean parsing (`strconv`).

namespace fmt;

import std;

const I64_MAX: i64 = 9223372036854775807;

fn digit_val(c: u8) -> i64 {
    if c >= '0' && c <= '9' { return (c - '0') as i64; }
    if c >= 'a' && c <= 'z' { return 10 + ((c - 'a') as i64); }
    if c >= 'A' && c <= 'Z' { return 10 + ((c - 'A') as i64); }
    return -1;
}

// Strict overflow-safe signed 64-bit integer parser for base 2..36 (or base 0 for
// auto-detecting `0x`/`0b`/`0o` prefixes). Handles exact INT64_MIN without overflow.
fn parse_i64_base(s: const u8[:], base: i32 = 10) -> i64, bool {
    if s.len == 0 || (base != 0 && (base < 2 || base > 36)) { return 0, false; }
    var pos: i64 = 0;
    var neg = false;
    if s[pos] == '+' {
        pos += 1;
    } else if s[pos] == '-' {
        neg = true;
        pos += 1;
    }
    if pos >= s.len { return 0, false; }
    var b: i64 = base;
    if b == 0 {
        b = 10;
        if s[pos] == '0' && pos + 1 < s.len {
            let p = s[pos + 1];
            if p == 'x' || p == 'X' {
                b = 16;
                pos += 2;
            } else if p == 'b' || p == 'B' {
                b = 2;
                pos += 2;
            } else if p == 'o' || p == 'O' {
                b = 8;
                pos += 2;
            }
        }
        if pos >= s.len { return 0, false; }
    }
    // Accumulate in unsigned magnitude: max = 2^63 for negative, 2^63 - 1 for positive.
    let limit: u64 = if neg { 9223372036854775808 } else { 9223372036854775807 };
    let bu:    u64 = b as! u64;
    let cutoff = limit / bu;
    let cutlim = limit % bu;
    var acc: u64 = 0;
    for i in pos..s.len {
        let d = digit_val(s[i]);
        if d < 0 || d >= b { return 0, false; }
        let du = d as! u64;
        if acc > cutoff || (acc == cutoff && du > cutlim) { return 0, false; }
        acc = acc * bu + du;
    }
    if neg {
        if acc == 9223372036854775808 { return (-I64_MAX) - 1, true; }
        return -(acc as! i64), true;
    }
    return acc as! i64, true;
}

// Strict overflow-safe unsigned 64-bit integer parser for base 2..36 (or base 0 auto-prefix).
fn parse_u64_base(s: const u8[:], base: i32 = 10) -> u64, bool {
    if s.len == 0 || (base != 0 && (base < 2 || base > 36)) { return 0, false; }
    var pos: i64 = 0;
    if s[pos] == '+' { pos += 1; }
    if pos >= s.len { return 0, false; }
    var b: i64 = base;
    if b == 0 {
        b = 10;
        if s[pos] == '0' && pos + 1 < s.len {
            let p = s[pos + 1];
            if p == 'x' || p == 'X' {
                b = 16;
                pos += 2;
            } else if p == 'b' || p == 'B' {
                b = 2;
                pos += 2;
            } else if p == 'o' || p == 'O' {
                b = 8;
                pos += 2;
            }
        }
        if pos >= s.len { return 0, false; }
    }
    let bu:   u64 = b as! u64;
    let umax: u64 = 18446744073709551615;
    let cutoff = umax / bu;
    let cutlim = umax % bu;
    var acc: u64 = 0;
    for i in pos..s.len {
        let d = digit_val(s[i]);
        if d < 0 || d >= b { return 0, false; }
        let du = d as! u64;
        if acc > cutoff || (acc == cutoff && du > cutlim) { return 0, false; }
        acc = acc * bu + du;
    }
    return acc, true;
}

// Exact IEEE-754 powers of 10 from 10^0 to 10^22 (all 23 are exactly representable in binary64).
fn exact_pow10(e: i64) -> f64 {
    let tbl: f64[23] = [
        1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7,
        1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15,
        1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
    ];
    return tbl[e];
}

// Strict precision decimal floating-point parser (supports sign, fractional part, and `e`/`E` exponent).
// Accumulates up to 19 significant decimal digits in an exact `u64` integer mantissa and scales via
// exact binary64 powers of 10 to eliminate cumulative `* 0.1` rounding drift (0 ULP on standard decimals).
fn parse_f64(s: const u8[:]) -> f64, bool {
    if s.len == 0 { return 0.0, false; }
    var pos: i64 = 0;
    var neg = false;
    if s[pos] == '+' {
        pos += 1;
    } else if s[pos] == '-' {
        neg = true;
        pos += 1;
    }
    if pos >= s.len { return 0.0, false; }
    var mant:    u64 = 0;
    var digits:  i64 = 0;
    var sig_cnt: i64 = 0;
    var exp10:   i64 = 0;
    var seen_dot = false;
    while pos < s.len {
        let c = s[pos];
        if c >= '0' && c <= '9' {
            let d: u64 = c - '0';
            digits += 1;
            if sig_cnt < 19 {
                if mant != 0 || d != 0 {
                    mant = mant * 10 + d;
                    sig_cnt += 1;
                }
                if seen_dot && sig_cnt > 0 { exp10 -= 1; }
            } else if !seen_dot {
                exp10 += 1;
            }
            pos += 1;
        } else if c == '.' && !seen_dot {
            seen_dot = true;
            pos += 1;
        } else {
            break;
        }
    }
    if digits == 0 { return 0.0, false; }
    if pos < s.len && (s[pos] == 'e' || s[pos] == 'E') {
        pos += 1;
        var exp_neg = false;
        if pos < s.len && s[pos] == '+' {
            pos += 1;
        } else if pos < s.len && s[pos] == '-' {
            exp_neg = true;
            pos += 1;
        }
        var exp_digits: i64 = 0;
        var exp_val:    i64 = 0;
        while pos < s.len && s[pos] >= '0' && s[pos] <= '9' {
            if exp_val < 10000 { exp_val = exp_val * 10 + (s[pos] - '0'); }
            exp_digits += 1;
            pos += 1;
        }
        if exp_digits == 0 { return 0.0, false; }
        exp10 += if exp_neg { -exp_val } else { exp_val };
    }
    if pos != s.len { return 0.0, false; }
    if mant == 0 { return if neg { -0.0 } else { 0.0 }, true; }
    if exp10 + sig_cnt - 1 > 308 { return 0.0, false; }
    if exp10 + sig_cnt - 1 < -325 { return if neg { -0.0 } else { 0.0 }, true; }

    var val: f64 = mant;
    if exp10 > 0 {
        var e = exp10;
        while e > 22 {
            val *= exact_pow10(22);
            e -= 22;
        }
        val *= exact_pow10(e);
    } else if exp10 < 0 {
        var e = -exp10;
        while e > 22 {
            val /= exact_pow10(22);
            e -= 22;
        }
        val /= exact_pow10(e);
    }
    return if neg { -val } else { val }, true;
}

// Parse common boolean literals (`true`/`false`/`1`/`0`/`yes`/`no`/`on`/`off`).
fn parse_bool(s: const u8[:]) -> bool, bool {
    if s == "true" || s == "TRUE" || s == "1" || s == "yes" || s == "on" { return true, true; }
    if s == "false" || s == "FALSE" || s == "0" || s == "no" || s == "off" { return false, true; }
    return false, false;
}

// Padding & alignment helpers.
fn pad_left(s: const u8[:], width: i64, fill: u8, out: u8[>..]&) {
    if s.len < width {
        for _ in width - s.len { out.push(fill); }
    }
    out.append(s);
}

fn pad_right(s: const u8[:], width: i64, fill: u8, out: u8[>..]&) {
    out.append(s);
    if s.len < width {
        for _ in width - s.len { out.push(fill); }
    }
}

fn center(s: const u8[:], width: i64, fill: u8, out: u8[>..]&) {
    if s.len >= width {
        out.append(s);
        return;
    }
    let total = width - s.len;
    let left = total / 2;
    let right = total - left;
    for _ in left { out.push(fill); }
    out.append(s);
    for _ in right { out.push(fill); }
}

// Format a signed integer with thousands separator (e.g. `1,234,567`).
fn format_int_grouped(v: i64, sep: u8, out: u8[>..]&) {
    var raw: u8[>..] = [];
    format_int(raw, v, 10, 0, ' ');
    var start: i64 = 0;
    if raw.len > 0 && raw[0] == '-' {
        out.push('-');
        start = 1;
    }
    let digits = raw.len - start;
    for i in digits {
        if i > 0 && (digits - i) % 3 == 0 { out.push(sep); }
        out.push(raw[start + i]);
    }
}

// Format a finite `f64` with exact fixed decimal places `prec` (0..12) and half-away-from-zero rounding.
fn format_float_fixed(v: f64, prec: i32, out: u8[>..]&) {
    var p = prec;
    if p < 0 { p = 0; }
    if p > 12 { p = 12; }
    var x = v;
    if x < 0.0 {
        out.push('-');
        x = -x;
    }
    var scale: i64 = 1;
    for _ in p { scale *= 10; }
    let scaled = (x * scale + 0.5) as! i64;
    let whole = scaled / scale;
    let frac = scaled % scale;
    format_int(out, whole, 10, 0, ' ');
    if p > 0 {
        out.push('.');
        var fbuf: u8[>..] = [];
        format_int(fbuf, frac, 10, 0, ' ');
        for _ in p - fbuf.len { out.push('0'); }
        out.append(fbuf[..]);
    }
}

// Format byte size into IEC binary units (`512 B`, `1.50 KiB`, `2.34 MiB`, `4.00 GiB`, `1.25 TiB`).
fn format_bytes_human(bytes: i64, out: u8[>..]&) {
    var b = bytes;
    if b < 0 {
        out.push('-');
        b = -b;
    }
    if b < 1024 {
        format_int(out, b, 10, 0, ' ');
        out.append(" B");
        return;
    }
    let kib: f64 = 1024.0;
    let mib: f64 = 1048576.0;
    let gib: f64 = 1073741824.0;
    let tib: f64 = 1099511627776.0;
    let bf:  f64 = b;
    if bf < mib {
        format_float_fixed(bf / kib, 2, out);
        out.append(" KiB");
    } else if bf < gib {
        format_float_fixed(bf / mib, 2, out);
        out.append(" MiB");
    } else if bf < tib {
        format_float_fixed(bf / gib, 2, out);
        out.append(" GiB");
    } else {
        format_float_fixed(bf / tib, 2, out);
        out.append(" TiB");
    }
}

// Argument bag for template formatting (`{}` positional, `{0}` indexed, `{:>8}`, `{:<8}`, `{:^8}`, `{:08x}`, `{{`/`}}`).
root struct Args {
    buf:    u8[>..]  = [],
    starts: i64[>..] = [],
    lens:   i64[>..] = [],
}

fn args_str(a: Args&, s: const u8[:]) {
    a.starts.push(a.buf.len);
    a.lens.push(s.len);
    a.buf.append(s);
}

fn args_i64(a: Args&, v: i64, base: i32 = 10) {
    let start = a.buf.len;
    format_int(a.buf, v, base, 0, ' ');
    a.starts.push(start);
    a.lens.push(a.buf.len - start);
}

fn args_u64(a: Args&, v: u64, base: i32 = 10) {
    let start = a.buf.len;
    format_uint(a.buf, v, base, 0, ' ');
    a.starts.push(start);
    a.lens.push(a.buf.len - start);
}

fn args_f64(a: Args&, v: f64, prec: i32 = 2) {
    let start = a.buf.len;
    format_float_fixed(v, prec, a.buf);
    a.starts.push(start);
    a.lens.push(a.buf.len - start);
}

fn args_bool(a: Args&, v: bool) {
    args_str(a, if v { "true" } else { "false" });
}

fn apply_spec(val: const u8[:], spec: const u8[:], out: u8[>..]&) {
    if spec.len == 0 {
        out.append(val);
        return;
    }
    var pos:   i64 = 0;
    var fill:  u8  = ' ';
    var align: u8  = '<';
    if spec.len >= 2 && (spec[1] == '<' || spec[1] == '>' || spec[1] == '^') {
        fill = spec[0];
        align = spec[1];
        pos = 2;
    } else if spec[0] == '<' || spec[0] == '>' || spec[0] == '^' {
        align = spec[0];
        pos = 1;
    } else if spec[0] == '0' {
        fill = '0';
        align = '>';
        pos = 1;
    }
    var width: i64 = 0;
    while pos < spec.len && spec[pos] >= '0' && spec[pos] <= '9' {
        width = width * 10 + (spec[pos] - '0');
        pos += 1;
    }
    if align == '>' {
        pad_left(val, width, fill, out);
    } else if align == '^' {
        center(val, width, fill, out);
    } else {
        pad_right(val, width, fill, out);
    }
}

// Render `tmpl` using `args` into `out`. Returns false on malformed brace syntax or out-of-range index.
fn format(tmpl: const u8[:], args: Args&, out: u8[>..]&) -> bool {
    var pos:      i64 = 0;
    var auto_idx: i64 = 0;
    while pos < tmpl.len {
        let c = tmpl[pos];
        if c == '{' {
            if pos + 1 < tmpl.len && tmpl[pos + 1] == '{' {
                out.push('{');
                pos += 2;
                continue;
            }
            var end = pos + 1;
            while end < tmpl.len && tmpl[end] != '}' { end += 1; }
            if end >= tmpl.len { return false; }
            let inner = tmpl[pos + 1..end];
            var colon: i64 = -1;
            for j in inner.len {
                if inner[j] == ':' {
                    colon = j;
                    break;
                }
            }
            let idx_part = if colon >= 0 { inner[..colon] } else { inner };
            let spec = if colon >= 0 { inner[colon + 1..] } else { "" };
            var idx: i64 = 0;
            if idx_part.len == 0 {
                idx = auto_idx;
                auto_idx += 1;
            } else {
                let parsed, ok = parse_i64_base(idx_part, 10);
                if !ok || parsed < 0 { return false; }
                idx = parsed;
            }
            if idx >= args.starts.len { return false; }
            let s = args.starts[idx];
            let val = args.buf[s..s + args.lens[idx]];
            apply_spec(val, spec, out);
            pos = end + 1;
        } else if c == '}' {
            if pos + 1 < tmpl.len && tmpl[pos + 1] == '}' {
                out.push('}');
                pos += 2;
                continue;
            }
            return false;
        } else {
            out.push(c);
            pos += 1;
        }
    }
    return true;
}
