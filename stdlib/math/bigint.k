// The K standard library: `math.bigint`: Arbitrary-precision signed integer
// arithmetic (base-2^32 limbs: add, sub, mul, div_rem, pow_mod, gcd, dec/hex).

namespace bigint;

import std;

root struct BigInt {
    neg:   bool     = false,
    limbs: u32[>..] = [],
}

fn trim(a: BigInt&) {
    while a.limbs.len > 0 && a.limbs[a.limbs.len - 1] == 0 {
        a.limbs.resize(a.limbs.len - 1);
    }
    if a.limbs.len == 0 { a.neg = false; }
}

fn is_zero(a: const BigInt&) -> bool { return a.limbs.len == 0; }

fn set_copy(dst: BigInt&, src: const BigInt&) {
    dst.neg = src.neg;
    dst.limbs.resize(0);
    if src.limbs.len > 0 { dst.limbs.append(src.limbs[..]); }
}

fn from_u64(v: u64, out: BigInt&) {
    out.neg = false;
    out.limbs.resize(0);
    if v == 0 { return; }
    out.limbs.push((v & 0xffffffff) as! u32);
    let hi = v >> 32;
    if hi != 0 { out.limbs.push(hi as! u32); }
}

fn from_i64(v: i64, out: BigInt&) {
    if v >= 0 {
        from_u64(v as! u64, out);
        return;
    }
    let mag: u64 = 0 - (v as! u64);
    from_u64(mag, out);
    out.neg = true;
}

fn cmp_abs(a: const BigInt&, b: const BigInt&) -> i32 {
    if a.limbs.len < b.limbs.len { return -1; }
    if a.limbs.len > b.limbs.len { return 1; }
    var i = a.limbs.len;
    while i > 0 {
        i -= 1;
        if a.limbs[i] < b.limbs[i] { return -1; }
        if a.limbs[i] > b.limbs[i] { return 1; }
    }
    return 0;
}

fn cmp(a: const BigInt&, b: const BigInt&) -> i32 {
    if a.neg != b.neg { return if a.neg { -1 } else { 1 }; }
    let c = cmp_abs(a, b);
    return if a.neg { -c } else { c };
}

fn eq(a: const BigInt&, b: const BigInt&) -> bool { return cmp(a, b) == 0; }

fn add_abs(a: const BigInt&, b: const BigInt&, out: BigInt&) {
    let n = if a.limbs.len > b.limbs.len { a.limbs.len } else { b.limbs.len };
    var res = BigInt { .. };
    var carry: u64 = 0;
    for i in n {
        let av: u64 = if i < a.limbs.len { a.limbs[i] } else { 0 };
        let bv: u64 = if i < b.limbs.len { b.limbs[i] } else { 0 };
        let sum = av + bv + carry;
        res.limbs.push((sum & 0xffffffff) as! u32);
        carry = sum >> 32;
    }
    if carry > 0 { res.limbs.push(carry as! u32); }
    set_copy(out, res);
}

// Requires |a| >= |b|.
fn sub_abs(a: const BigInt&, b: const BigInt&, out: BigInt&) {
    var res = BigInt { .. };
    var borrow: u64 = 0;
    for i in a.limbs.len {
        let av: u64 = a.limbs[i];
        let bv: u64 = if i < b.limbs.len { b.limbs[i] } else { 0 };
        let need = bv + borrow;
        if av >= need {
            res.limbs.push((av - need) as! u32);
            borrow = 0;
        } else {
            res.limbs.push(((av + 0x100000000) - need) as! u32);
            borrow = 1;
        }
    }
    trim(res);
    set_copy(out, res);
}

fn add(a: const BigInt&, b: const BigInt&, out: BigInt&) {
    if a.neg == b.neg {
        let s = a.neg;
        add_abs(a, b, out);
        out.neg = s;
        trim(out);
        return;
    }
    let c = cmp_abs(a, b);
    if c == 0 {
        out.neg = false;
        out.limbs.resize(0);
    } else if c > 0 {
        let s = a.neg;
        sub_abs(a, b, out);
        out.neg = s;
    } else {
        let s = b.neg;
        sub_abs(b, a, out);
        out.neg = s;
    }
}

fn sub(a: const BigInt&, b: const BigInt&, out: BigInt&) {
    var nb = BigInt { .. };
    set_copy(nb, b);
    if !is_zero(nb) { nb.neg = !nb.neg; }
    add(a, nb, out);
}

fn mul(a: const BigInt&, b: const BigInt&, out: BigInt&) {
    if is_zero(a) || is_zero(b) {
        out.neg = false;
        out.limbs.resize(0);
        return;
    }
    var res = BigInt { .. };
    res.limbs.resize(a.limbs.len + b.limbs.len, 0);
    for i in a.limbs.len {
        var carry: u64 = 0;
        let av: u64 = a.limbs[i];
        for j in b.limbs.len {
            let bv:  u64 = b.limbs[j];
            let cur: u64 = res.limbs[i + j];
            let prod = av * bv + cur + carry;
            res.limbs[i + j] = (prod & 0xffffffff) as! u32;
            carry = prod >> 32;
        }
        res.limbs[i + b.limbs.len] = carry as! u32;
    }
    res.neg = a.neg != b.neg;
    trim(res);
    set_copy(out, res);
}

fn shl1_add_bit(a: BigInt&, bit: u32) {
    var carry: u64 = bit;
    for i in a.limbs.len {
        let v: u64 = a.limbs[i];
        let nxt = (v << 1) | carry;
        a.limbs[i] = (nxt & 0xffffffff) as! u32;
        carry = nxt >> 32;
    }
    if carry > 0 { a.limbs.push(carry as! u32); }
}

fn set_bit(a: BigInt&, bit_idx: i64) {
    let w = bit_idx >> 5;
    let b: u32 = (bit_idx & 31) as! u32;
    if w >= a.limbs.len { a.limbs.resize(w + 1, 0); }
    a.limbs[w] |= (1 as u32) << b;
}

fn get_bit(a: const BigInt&, bit_idx: i64) -> u32 {
    let w = bit_idx >> 5;
    let b: u32 = (bit_idx & 31) as! u32;
    return (a.limbs[w] >> b) & 1;
}

// Signed truncating division and remainder (`a = q * b + r`, `r` takes sign of `a`).
// Returns false on division by zero.
fn div_rem(a: const BigInt&, b: const BigInt&, q_out: BigInt&, r_out: BigInt&) -> bool {
    if is_zero(b) { return false; }
    let q_neg = a.neg != b.neg;
    let r_neg = a.neg;
    if cmp_abs(a, b) < 0 {
        var rem_copy = BigInt { .. };
        set_copy(rem_copy, a);
        q_out.neg = false;
        q_out.limbs.resize(0);
        set_copy(r_out, rem_copy);
        return true;
    }
    var div = BigInt { .. };
    set_copy(div, b);
    div.neg = false;

    var q = BigInt { .. };
    var r = BigInt { .. };
    let total_bits = a.limbs.len * 32;
    var bi = total_bits;
    while bi > 0 {
        bi -= 1;
        shl1_add_bit(r, get_bit(a, bi));
        if cmp_abs(r, div) >= 0 {
            sub_abs(r, div, r);
            set_bit(q, bi);
        }
    }
    q.neg = q_neg;
    r.neg = r_neg;
    trim(q);
    trim(r);
    set_copy(q_out, q);
    set_copy(r_out, r);
    return true;
}

// Modular exponentiation `base^exp mod modulus` for `base >= 0`, `exp >= 0`, `modulus > 0`.
fn pow_mod(base: const BigInt&, exp: const BigInt&, modulus: const BigInt&, out: BigInt&) -> bool {
    if base.neg || exp.neg || modulus.neg || is_zero(modulus) { return false; }
    var res = BigInt { .. };
    from_u64(1, res);
    var q = BigInt { .. };
    assert(div_rem(res, modulus, q, res));

    var b = BigInt { .. };
    assert(div_rem(base, modulus, q, b));

    let total_bits = exp.limbs.len * 32;
    for bi in total_bits {
        if get_bit(exp, bi) != 0 {
            mul(res, b, res);
            assert(div_rem(res, modulus, q, res));
        }
        mul(b, b, b);
        assert(div_rem(b, modulus, q, b));
    }
    set_copy(out, res);
    return true;
}

// Non-negative greatest common divisor `gcd(|a|, |b|)`.
fn gcd(a: const BigInt&, b: const BigInt&, out: BigInt&) {
    var x = BigInt { .. };
    var y = BigInt { .. };
    var q = BigInt { .. };
    var r = BigInt { .. };
    set_copy(x, a);
    set_copy(y, b);
    x.neg = false;
    y.neg = false;
    while !is_zero(y) {
        assert(div_rem(x, y, q, r));
        set_copy(x, y);
        set_copy(y, r);
    }
    set_copy(out, x);
}

fn mul_u32_add(a: BigInt&, mult: u64, addv: u64) {
    var carry = addv;
    for i in a.limbs.len {
        let v: u64 = a.limbs[i];
        let p = v * mult + carry;
        a.limbs[i] = (p & 0xffffffff) as! u32;
        carry = p >> 32;
    }
    if carry > 0 { a.limbs.push(carry as! u32); }
}

fn div_u32_inplace(a: BigInt&, div: u64) -> u64 {
    var rem: u64 = 0;
    var i = a.limbs.len;
    while i > 0 {
        i -= 1;
        let cur = (rem << 32) | a.limbs[i];
        a.limbs[i] = (cur / div) as! u32;
        rem = cur % div;
    }
    trim(a);
    return rem;
}

// Parse an optional-sign decimal string into `out`.
fn from_dec(s: const u8[:], out: BigInt&) -> bool {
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
    var res = BigInt { .. };
    while pos < s.len {
        let c = s[pos];
        if c < '0' || c > '9' { return false; }
        mul_u32_add(res, 10, c - '0');
        pos += 1;
    }
    res.neg = neg;
    trim(res);
    set_copy(out, res);
    return true;
}

// Format `a` in base 10 appended to `out`.
fn to_dec(a: const BigInt&, out: u8[>..]&) {
    if is_zero(a) {
        out.push('0');
        return;
    }
    if a.neg { out.push('-'); }
    var tmp = BigInt { .. };
    set_copy(tmp, a);
    tmp.neg = false;
    var rev: u8[>..] = [];
    while !is_zero(tmp) {
        let d = div_u32_inplace(tmp, 10);
        rev.push(('0' + (d as! u8)));
    }
    var i = rev.len;
    while i > 0 {
        i -= 1;
        out.push(rev[i]);
    }
}

fn hex_val(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as! i32; }
    if c >= 'a' && c <= 'f' { return (10 + (c - 'a')) as! i32; }
    if c >= 'A' && c <= 'F' { return (10 + (c - 'A')) as! i32; }
    return -1;
}

// Parse an optional-sign, optional-`0x` hex string into `out`.
fn from_hex(s: const u8[:], out: BigInt&) -> bool {
    if s.len == 0 { return false; }
    var pos: i64 = 0;
    var neg = false;
    if s[pos] == '-' {
        neg = true;
        pos += 1;
    } else if s[pos] == '+' {
        pos += 1;
    }
    if pos + 2 <= s.len && s[pos] == '0' && (s[pos + 1] == 'x' || s[pos + 1] == 'X') {
        pos += 2;
    }
    if pos >= s.len { return false; }
    var res = BigInt { .. };
    while pos < s.len {
        let v = hex_val(s[pos]);
        if v < 0 { return false; }
        mul_u32_add(res, 16, v as! u64);
        pos += 1;
    }
    res.neg = neg;
    trim(res);
    set_copy(out, res);
    return true;
}

// Format `a` in lowercase hexadecimal appended to `out`.
fn to_hex(a: const BigInt&, out: u8[>..]&) {
    if is_zero(a) {
        out.push('0');
        return;
    }
    if a.neg { out.push('-'); }
    let hex_chars: const u8[16] = "0123456789abcdef";
    let top_idx = a.limbs.len - 1;
    var top = a.limbs[top_idx];
    var started = false;
    var nib: i64 = 7;
    while nib >= 0 {
        let d = (top >> ((nib * 4) as! u32)) & 0xf;
        if started || d != 0 {
            out.push(hex_chars[d]);
            started = true;
        }
        nib -= 1;
    }
    var i = top_idx;
    while i > 0 {
        i -= 1;
        let w = a.limbs[i];
        var j: i64 = 7;
        while j >= 0 {
            out.push(hex_chars[(w >> ((j * 4) as! u32)) & 0xf]);
            j -= 1;
        }
    }
}
