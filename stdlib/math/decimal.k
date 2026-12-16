// The K standard library: `math.decimal`: Exact base-10 fixed-point financial
// Decimal (`mantissa * 10^-scale`, 0 <= scale <= 18) with overflow checking and
// ROUND_HALF_UP / Banker's ROUND_HALF_EVEN rounding.

namespace decimal;

import std;

const MAX_SCALE:       i32 = 18;
const ROUND_HALF_UP:   i32 = 0;
const ROUND_HALF_EVEN: i32 = 1;
const MAX_I64:         i64 = 0x7fffffffffffffff;

const POW10: const i64[19] = [
    1,
    10,
    100,
    1000,
    10000,
    100000,
    1000000,
    10000000,
    100000000,
    1000000000,
    10000000000,
    100000000000,
    1000000000000,
    10000000000000,
    100000000000000,
    1000000000000000,
    10000000000000000,
    100000000000000000,
    1000000000000000000,
];

struct Decimal {
    mantissa: i64 = 0,
    scale:    i32 = 0,
}

fn from_i64(v: i64) -> Decimal { return Decimal { mantissa: v, scale: 0 }; }

fn make(mantissa: i64, scale: i32) -> Decimal, bool {
    if scale < 0 || scale > MAX_SCALE { return Decimal { .. }, false; }
    return Decimal { mantissa: mantissa, scale: scale }, true;
}

// Strip trailing decimal zeros (zero normalizes to scale 0).
fn normalize(d: Decimal) -> Decimal {
    if d.mantissa == 0 { return Decimal { mantissa: 0, scale: 0 }; }
    var m = d.mantissa;
    var s = d.scale;
    while s > 0 && m % 10 == 0 {
        m /= 10;
        s -= 1;
    }
    return Decimal { mantissa: m, scale: s };
}

fn mul_checked(a: i64, b: i64) -> i64, bool {
    if a == 0 || b == 0 { return 0, true; }
    let neg = (a < 0) != (b < 0);
    let ua: u64 = if a < 0 { 0 - (a as! u64) } else { a as! u64 };
    let ub: u64 = if b < 0 { 0 - (b as! u64) } else { b as! u64 };
    let lo, hi = mul_wide_u64(ua, ub);
    if hi != 0 || lo > (MAX_I64 as! u64) { return 0, false; }
    let mag = lo as! i64;
    return if neg { -mag } else { mag }, true;
}

fn add_checked(a: i64, b: i64) -> i64, bool {
    if b > 0 && a > MAX_I64 - b { return 0, false; }
    if b < 0 && a < (-MAX_I64) - b { return 0, false; }
    return a + b, true;
}

fn round_div(num: i64, den: i64, mode: i32) -> i64 {
    let neg = (num < 0) != (den < 0);
    let un: u64 = if num < 0 { 0 - (num as! u64) } else { num as! u64 };
    let ud: u64 = if den < 0 { 0 - (den as! u64) } else { den as! u64 };
    var q = un / ud;
    let rem = un % ud;
    let twice = rem * 2;
    var inc = false;
    if twice > ud {
        inc = true;
    } else if twice == ud {
        inc = if mode == ROUND_HALF_EVEN { (q & 1) == 1 } else { true };
    }
    if inc { q += 1; }
    let res = q as! i64;
    return if neg { -res } else { res };
}

// Change `d`'s scale to `new_scale`, rounding with `mode` when reducing precision.
fn rescale(d: Decimal, new_scale: i32, mode: i32) -> Decimal, bool {
    if new_scale < 0 || new_scale > MAX_SCALE { return Decimal { .. }, false; }
    if new_scale == d.scale { return d, true; }
    if new_scale > d.scale {
        let diff = new_scale - d.scale;
        let scaled, ok = mul_checked(d.mantissa, POW10[diff]);
        if !ok { return Decimal { .. }, false; }
        return Decimal { mantissa: scaled, scale: new_scale }, true;
    }
    let diff = d.scale - new_scale;
    let m = round_div(d.mantissa, POW10[diff], mode);
    return Decimal { mantissa: m, scale: new_scale }, true;
}

fn align(a: Decimal, b: Decimal) -> i64, i64, i32, bool {
    if a.scale == b.scale { return a.mantissa, b.mantissa, a.scale, true; }
    if a.scale < b.scale {
        let ma, ok = mul_checked(a.mantissa, POW10[b.scale - a.scale]);
        return ma, b.mantissa, b.scale, ok;
    }
    let mb, ok = mul_checked(b.mantissa, POW10[a.scale - b.scale]);
    return a.mantissa, mb, a.scale, ok;
}

fn cmp(a: Decimal, b: Decimal) -> i32 {
    let na = normalize(a);
    let nb = normalize(b);
    let ma, mb, _, ok = align(na, nb);
    if ok {
        if ma < mb { return -1; }
        if ma > mb { return 1; }
        return 0;
    }
    // Overflow during alignment means the smaller-scale non-zero value has strictly larger magnitude.
    let ia = na.mantissa / POW10[na.scale];
    let ib = nb.mantissa / POW10[nb.scale];
    return if ia < ib { -1 } else { 1 };
}

fn eq(a: Decimal, b: Decimal) -> bool { return cmp(a, b) == 0; }

fn add(a: Decimal, b: Decimal) -> Decimal, bool {
    let ma, mb, sc, ok1 = align(a, b);
    if !ok1 { return Decimal { .. }, false; }
    let sum, ok2 = add_checked(ma, mb);
    if !ok2 { return Decimal { .. }, false; }
    return Decimal { mantissa: sum, scale: sc }, true;
}

fn sub(a: Decimal, b: Decimal) -> Decimal, bool {
    return add(a, Decimal { mantissa: -b.mantissa, scale: b.scale });
}

fn mul(a: Decimal, b: Decimal) -> Decimal, bool {
    let na = normalize(a);
    let nb = normalize(b);
    let sc = na.scale + nb.scale;
    if sc > MAX_SCALE { return Decimal { .. }, false; }
    let prod, ok = mul_checked(na.mantissa, nb.mantissa);
    if !ok { return Decimal { .. }, false; }
    return Decimal { mantissa: prod, scale: sc }, true;
}

// Divide `a / b` rounded to `out_scale` decimal places using `ROUND_HALF_UP` or `ROUND_HALF_EVEN`.
fn div_round(a: Decimal, b: Decimal, out_scale: i32, mode: i32) -> Decimal, bool {
    if b.mantissa == 0 || out_scale < 0 || out_scale > MAX_SCALE {
        return Decimal { .. }, false;
    }
    let shift = out_scale + b.scale - a.scale;
    var num = a.mantissa;
    var den = b.mantissa;
    if shift > 0 {
        if shift > MAX_SCALE { return Decimal { .. }, false; }
        let snum, ok = mul_checked(num, POW10[shift]);
        if !ok { return Decimal { .. }, false; }
        num = snum;
    } else if shift < 0 {
        let neg_shift = -shift;
        if neg_shift > MAX_SCALE { return Decimal { .. }, false; }
        let sden, ok = mul_checked(den, POW10[neg_shift]);
        if !ok { return Decimal { .. }, false; }
        den = sden;
    }
    return Decimal { mantissa: round_div(num, den, mode), scale: out_scale }, true;
}

// Parse a decimal string (e.g. "-1234.56", "+0.005", "42") with exact scale preservation.
fn parse(s: const u8[:]) -> Decimal, bool {
    if s.len == 0 { return Decimal { .. }, false; }
    var pos: i64 = 0;
    var neg = false;
    if s[pos] == '-' {
        neg = true;
        pos += 1;
    } else if s[pos] == '+' {
        pos += 1;
    }
    var acc:   i64 = 0;
    var scale: i32 = 0;
    var in_frac = false;
    var digits: i64 = 0;
    while pos < s.len {
        let c = s[pos];
        if c == '.' {
            if in_frac { return Decimal { .. }, false; }
            in_frac = true;
            pos += 1;
            continue;
        }
        if c < '0' || c > '9' { return Decimal { .. }, false; }
        let d: i64 = c - '0';
        if acc > (MAX_I64 - d) / 10 { return Decimal { .. }, false; }
        acc = acc * 10 + d;
        digits += 1;
        if in_frac {
            scale += 1;
            if scale > MAX_SCALE { return Decimal { .. }, false; }
        }
        pos += 1;
    }
    if digits == 0 { return Decimal { .. }, false; }
    return Decimal { mantissa: if neg { -acc } else { acc }, scale: scale }, true;
}

// Format `d` as an exact base-10 string appended to `out`.
fn format(d: Decimal, out: u8[>..]&) {
    var m = d.mantissa;
    if m < 0 {
        out.push('-');
        m = -m;
    }
    var digits: u8[20] = [0; 20];
    var n:      i64    = 0;
    if m == 0 {
        digits[0] = '0';
        n = 1;
    } else {
        var x = m;
        while x > 0 {
            digits[n] = ('0' + ((x % 10) as! u8));
            x /= 10;
            n += 1;
        }
    }
    if d.scale == 0 {
        while n > 0 {
            n -= 1;
            out.push(digits[n]);
        }
        return;
    }
    let sc: i64 = d.scale;
    if n <= sc {
        out.append("0.");
        for _ in sc - n { out.push('0'); }
        while n > 0 {
            n -= 1;
            out.push(digits[n]);
        }
    } else {
        var i = n;
        while i > sc {
            i -= 1;
            out.push(digits[i]);
        }
        out.push('.');
        while i > 0 {
            i -= 1;
            out.push(digits[i]);
        }
    }
}
