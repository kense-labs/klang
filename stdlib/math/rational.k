// The K standard library: `math.rational`: Exact reduced rational arithmetic
// (`num / den`, canonical `den > 0`, `gcd(|num|, den) == 1`, overflow-checked).

namespace rational;

import std;

const MAX_I64: i64 = 0x7fffffffffffffff;

struct Rat {
    num: i64 = 0,
    den: i64 = 1,
}

fn abs_u64(v: i64) -> u64 {
    return if v < 0 { 0 - (v as! u64) } else { v as! u64 };
}

fn gcd_u64(a_in: u64, b_in: u64) -> u64 {
    var a = a_in;
    var b = b_in;
    while b != 0 {
        let t = a % b;
        a = b;
        b = t;
    }
    return a;
}

fn mul_checked(a: i64, b: i64) -> i64, bool {
    if a == 0 || b == 0 { return 0, true; }
    let neg = (a < 0) != (b < 0);
    let lo, hi = mul_wide_u64(abs_u64(a), abs_u64(b));
    if hi != 0 || lo > (MAX_I64 as! u64) { return 0, false; }
    let mag = lo as! i64;
    return if neg { -mag } else { mag }, true;
}

fn add_checked(a: i64, b: i64) -> i64, bool
    ensures exact: (!result_1) || (result_0 == a + b)
{
    if b > 0 && a > MAX_I64 - b { return 0, false; }
    if b < 0 && a < (-MAX_I64) - b { return 0, false; }
    return a + b, true;
}

fn from_i64(v: i64) -> Rat
    ensures unit_den: result.num == v && result.den == 1
{
    return Rat { num: v, den: 1 };
}

// Construct a reduced canonical rational `num / den`. Rejects `den == 0` and MIN_I64 overflow.
fn make(num: i64, den: i64) -> Rat, bool {
    if den == 0 { return Rat { .. }, false; }
    if num == 0 { return Rat { num: 0, den: 1 }, true; }
    let neg = (num < 0) != (den < 0);
    let un = abs_u64(num);
    let ud = abs_u64(den);
    let g = gcd_u64(un, ud);
    let rn = un / g;
    let rd = ud / g;
    if rn > (MAX_I64 as! u64) || rd > (MAX_I64 as! u64) { return Rat { .. }, false; }
    let sn = rn as! i64;
    return Rat { num: if neg { -sn } else { sn }, den: rd as! i64 }, true;
}

fn neg(a: Rat) -> Rat { return Rat { num: -a.num, den: a.den }; }
fn abs(a: Rat) -> Rat { return Rat { num: if a.num < 0 { -a.num } else { a.num }, den: a.den }; }
fn to_f64(a: Rat) -> f64 { return (a.num as f64) / a.den; }

// Exact overflow-free comparison using 128-bit cross products (`a.num * b.den` vs `b.num * a.den`).
fn cmp(a: Rat, b: Rat) -> i32 {
    if (a.num < 0) != (b.num < 0) { return if a.num < 0 { -1 } else { 1 }; }
    let alo, ahi = mul_wide_u64(abs_u64(a.num), abs_u64(b.den));
    let blo, bhi = mul_wide_u64(abs_u64(b.num), abs_u64(a.den));
    var c: i32 = 0;
    if ahi < bhi {
        c = -1;
    } else if ahi > bhi {
        c = 1;
    } else if alo < blo {
        c = -1;
    } else if alo > blo {
        c = 1;
    }
    return if a.num < 0 { -c } else { c };
}

fn eq(a: Rat, b: Rat) -> bool
    ensures iff_eq: result == (a.num == b.num && a.den == b.den)
{
    return a.num == b.num && a.den == b.den;
}

fn add(a: Rat, b: Rat) -> Rat, bool {
    let g = gcd_u64(abs_u64(a.den), abs_u64(b.den)) as! i64;
    let ad = a.den / g;
    let bd = b.den / g;
    let lhs, ok1 = mul_checked(a.num, bd);
    let rhs, ok2 = mul_checked(b.num, ad);
    let den, ok3 = mul_checked(ad, b.den);
    if !ok1 || !ok2 || !ok3 { return Rat { .. }, false; }
    let num, ok4 = add_checked(lhs, rhs);
    if !ok4 { return Rat { .. }, false; }
    return make(num, den);
}

fn sub(a: Rat, b: Rat) -> Rat, bool { return add(a, neg(b)); }

fn mul(a: Rat, b: Rat) -> Rat, bool {
    let g1 = gcd_u64(abs_u64(a.num), abs_u64(b.den)) as! i64;
    let g2 = gcd_u64(abs_u64(b.num), abs_u64(a.den)) as! i64;
    let num, ok1 = mul_checked(a.num / g1, b.num / g2);
    let den, ok2 = mul_checked(a.den / g2, b.den / g1);
    if !ok1 || !ok2 { return Rat { .. }, false; }
    return make(num, den);
}

fn div(a: Rat, b: Rat) -> Rat, bool {
    if b.num == 0 { return Rat { .. }, false; }
    let recip, ok = make(b.den, b.num);
    if !ok { return Rat { .. }, false; }
    return mul(a, recip);
}

fn parse_i64_part(s: const u8[:], out: i64&) -> bool {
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
    var acc: i64 = 0;
    while pos < s.len {
        let c = s[pos];
        if c < '0' || c > '9' { return false; }
        let d: i64 = c - '0';
        if acc > (MAX_I64 - d) / 10 { return false; }
        acc = acc * 10 + d;
        pos += 1;
    }
    out = if neg { -acc } else { acc };
    return true;
}

// Parse `"num/den"` or integer `"num"` into a reduced `Rat`.
fn parse(s: const u8[:]) -> Rat, bool {
    var slash: i64 = -1;
    for i in s.len {
        if s[i] == '/' {
            slash = i;
            break;
        }
    }
    if slash < 0 {
        var n: i64 = 0;
        if !parse_i64_part(s, n) { return Rat { .. }, false; }
        return from_i64(n), true;
    }
    var n: i64 = 0;
    var d: i64 = 0;
    if !parse_i64_part(s[0..slash], n) || !parse_i64_part(s[slash + 1..], d) {
        return Rat { .. }, false;
    }
    return make(n, d);
}

fn append_i64_dec(v: i64, out: u8[>..]&) {
    var x = v;
    if x == 0 {
        out.push('0');
        return;
    }
    if x < 0 {
        out.push('-');
        x = -x;
    }
    var buf: u8[20] = [0; 20];
    var n:   i64    = 0;
    while x > 0 {
        buf[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(buf[n]);
    }
}

// Format `a` as `"num"` if `den == 1`, or `"num/den"` otherwise.
fn format(a: Rat, out: u8[>..]&) {
    append_i64_dec(a.num, out);
    if a.den != 1 {
        out.push('/');
        append_i64_dec(a.den, out);
    }
}
