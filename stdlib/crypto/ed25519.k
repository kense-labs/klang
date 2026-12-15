// Pure-K RFC 8032 Ed25519 Digital Signatures (zero C deps, constant-time field & scalar ops).
namespace ed25519;

import std;
import crypto;
import binary;

// ---- Field arithmetic in GF(2^255 - 19) using 4x64-bit limbs ----

struct Fe {
    v: u64[4] = [0; 4],
}

fn fe_zero() -> Fe { return Fe { v: [0, 0, 0, 0] }; }
fn fe_one() -> Fe { return Fe { v: [1, 0, 0, 0] }; }

fn fe_add(a: Fe, b: Fe) -> Fe {
    let s0, c0 = add_carry_u64(a.v[0], b.v[0], 0);
    let s1, c1 = add_carry_u64(a.v[1], b.v[1], c0);
    let s2, c2 = add_carry_u64(a.v[2], b.v[2], c1);
    let s3, c3 = add_carry_u64(a.v[3], b.v[3], c2);
    let r0, k0 = add_carry_u64(s0, c3 * 38, 0);
    let r1, k1 = add_carry_u64(s1, 0, k0);
    let r2, k2 = add_carry_u64(s2, 0, k1);
    let r3, k3 = add_carry_u64(s3, 0, k2);
    return Fe { v: [r0 + k3 * 38, r1, r2, r3] };
}

fn fe_sub(a: Fe, b: Fe) -> Fe {
    let d0, b0 = sub_borrow_u64(a.v[0], b.v[0], 0);
    let d1, b1 = sub_borrow_u64(a.v[1], b.v[1], b0);
    let d2, b2 = sub_borrow_u64(a.v[2], b.v[2], b1);
    let d3, b3 = sub_borrow_u64(a.v[3], b.v[3], b2);
    let r0, k0 = sub_borrow_u64(d0, b3 * 38, 0);
    let r1, k1 = sub_borrow_u64(d1, 0, k0);
    let r2, k2 = sub_borrow_u64(d2, 0, k1);
    let r3, k3 = sub_borrow_u64(d3, 0, k2);
    return Fe { v: [r0 - k3 * 38, r1, r2, r3] };
}

fn fe_mul(a: Fe, b: Fe) -> Fe {
    var t: u64[8] = [0; 8];
    for i in 4 {
        var carry: u64 = 0;
        for j in 4 {
            let p_lo, p_hi = mul_wide_u64(a.v[i], b.v[j]);
            let s1, c1 = add_carry_u64(t[i + j], p_lo, 0);
            let s2, c2 = add_carry_u64(s1, carry, 0);
            t[i + j] = s2;
            carry = p_hi + c1 + c2;
        }
        t[i + 4] += carry;
    }
    var carry: u64 = 0;
    for i in 4 {
        let p_lo, p_hi = mul_wide_u64(t[i + 4], 38);
        let s1, c1 = add_carry_u64(t[i], p_lo, 0);
        let s2, c2 = add_carry_u64(s1, carry, 0);
        t[i] = s2;
        carry = p_hi + c1 + c2;
    }
    let r0, k0 = add_carry_u64(t[0], carry * 38, 0);
    let r1, k1 = add_carry_u64(t[1], 0, k0);
    let r2, k2 = add_carry_u64(t[2], 0, k1);
    let r3, k3 = add_carry_u64(t[3], 0, k2);
    return Fe { v: [r0 + k3 * 38, r1, r2, r3] };
}

fn fe_sq(a: Fe) -> Fe { return fe_mul(a, a); }
fn fe_neg(a: Fe) -> Fe { return fe_sub(fe_zero(), a); }

fn fe_canonical(a: Fe) -> Fe {
    let top = a.v[3] >> 63;
    let a3 = a.v[3] & 0x7fffffffffffffff;
    let r0, c0 = add_carry_u64(a.v[0], top * 19, 0);
    let r1, c1 = add_carry_u64(a.v[1], 0, c0);
    let r2, c2 = add_carry_u64(a.v[2], 0, c1);
    let r3 = a3 + c2;
    let d0, b0 = sub_borrow_u64(r0, 0xffffffffffffffed, 0);
    let d1, b1 = sub_borrow_u64(r1, 0xffffffffffffffff, b0);
    let d2, b2 = sub_borrow_u64(r2, 0xffffffffffffffff, b1);
    let d3, b3 = sub_borrow_u64(r3, 0x7fffffffffffffff, b2);
    return Fe { v: [
        ct_select_u64(b3, r0, d0),
        ct_select_u64(b3, r1, d1),
        ct_select_u64(b3, r2, d2),
        ct_select_u64(b3, r3, d3),
    ] };
}

fn fe_to_bytes(a: Fe) -> u8[32] {
    let c = fe_canonical(a);
    var out: u8[32] = [0; 32];
    for i in 4 {
        let w = c.v[i];
        for j in 8 {
            out[i * 8 + j] = ((w >> ((j * 8) as! u64)) & 0xff) as! u8;
        }
    }
    return out;
}

fn fe_from_bytes(b: const u8[:]) -> Fe {
    return Fe { v: [
        binary::u64le(b, 0),
        binary::u64le(b, 8),
        binary::u64le(b, 16),
        binary::u64le(b, 24) & 0x7fffffffffffffff,
    ] };
}

fn fe_eq(a: Fe, b: Fe) -> bool {
    let ab = fe_to_bytes(a);
    let bb = fe_to_bytes(b);
    return ct_eq(ab[..], bb[..]);
}

// Shared addition chain: returns `(z^(2^250 - 1), z^11)`.
fn fe_chain_250(z: Fe) -> Fe, Fe {
    let z2 = fe_sq(z);
    let z9 = fe_mul(fe_sq(fe_sq(z2)), z);
    let z11 = fe_mul(z9, z2);
    let z_5_0 = fe_mul(fe_sq(z11), z9);
    var t1 = fe_sq(z_5_0);
    for _ in 4 { t1 = fe_sq(t1); }
    let z_10_0 = fe_mul(t1, z_5_0);
    var t2 = fe_sq(z_10_0);
    for _ in 9 { t2 = fe_sq(t2); }
    let z_20_0 = fe_mul(t2, z_10_0);
    var t3 = fe_sq(z_20_0);
    for _ in 19 { t3 = fe_sq(t3); }
    let z_40_0 = fe_mul(t3, z_20_0);
    var t4 = fe_sq(z_40_0);
    for _ in 9 { t4 = fe_sq(t4); }
    let z_50_0 = fe_mul(t4, z_10_0);
    var t5 = fe_sq(z_50_0);
    for _ in 49 { t5 = fe_sq(t5); }
    let z_100_0 = fe_mul(t5, z_50_0);
    var t6 = fe_sq(z_100_0);
    for _ in 99 { t6 = fe_sq(t6); }
    let z_200_0 = fe_mul(t6, z_100_0);
    var t7 = fe_sq(z_200_0);
    for _ in 49 { t7 = fe_sq(t7); }
    return fe_mul(t7, z_50_0), z11;
}

fn fe_invert(z: Fe) -> Fe {
    let z250, z11 = fe_chain_250(z);
    var t = fe_sq(z250);
    for _ in 4 { t = fe_sq(t); }
    return fe_mul(t, z11);
}

fn fe_pow22523(z: Fe) -> Fe {
    let z250, _ = fe_chain_250(z);
    return fe_mul(fe_sq(fe_sq(z250)), z);
}

// ---- Extended twisted Edwards curve points (X, Y, Z, T) ----

struct Point {
    x: Fe = Fe { .. },
    y: Fe = Fe { .. },
    z: Fe = Fe { .. },
    t: Fe = Fe { .. },
}

fn pt_d() -> Fe {
    return Fe { v: [0x75eb4dca135978a3, 0x00700a4d4141d8ab, 0x8cc740797779e898, 0x52036cee2b6ffe73] };
}

fn pt_sqrt_m1() -> Fe {
    return Fe { v: [0xc4ee1b274a0ea0b0, 0x2f431806ad2fe478, 0x2b4d00993dfbd7a7, 0x2b8324804fc1df0b] };
}

fn pt_identity() -> Point {
    return Point { x: fe_zero(), y: fe_one(), z: fe_one(), t: fe_zero() };
}

fn pt_base() -> Point {
    let bx = Fe { v: [0xc9562d608f25d51a, 0x692cc7609525a7b2, 0xc0a4e231fdd6dc5c, 0x216936d3cd6e53fe] };
    let by = Fe { v: [0x6666666666666658, 0x6666666666666666, 0x6666666666666666, 0x6666666666666666] };
    return Point { x: bx, y: by, z: fe_one(), t: fe_mul(bx, by) };
}

// Complete unified extended point addition (Hisil et al. 2008, a = -1).
fn pt_add(p1: Point, p2: Point) -> Point {
    let a = fe_mul(fe_sub(p1.y, p1.x), fe_sub(p2.y, p2.x));
    let b = fe_mul(fe_add(p1.y, p1.x), fe_add(p2.y, p2.x));
    let d2 = fe_add(pt_d(), pt_d());
    let c = fe_mul(fe_mul(p1.t, d2), p2.t);
    let z12 = fe_mul(p1.z, p2.z);
    let d = fe_add(z12, z12);
    let e = fe_sub(b, a);
    let f = fe_sub(d, c);
    let g = fe_add(d, c);
    let h = fe_add(b, a);
    return Point {
        x: fe_mul(e, f),
        y: fe_mul(g, h),
        z: fe_mul(f, g),
        t: fe_mul(e, h),
    };
}

fn fe_select(cond: u64, a: Fe, b: Fe) -> Fe {
    return Fe { v: [
        ct_select_u64(cond, a.v[0], b.v[0]),
        ct_select_u64(cond, a.v[1], b.v[1]),
        ct_select_u64(cond, a.v[2], b.v[2]),
        ct_select_u64(cond, a.v[3], b.v[3]),
    ] };
}

fn pt_select(cond: u64, a: Point, b: Point) -> Point {
    return Point {
        x: fe_select(cond, a.x, b.x),
        y: fe_select(cond, a.y, b.y),
        z: fe_select(cond, a.z, b.z),
        t: fe_select(cond, a.t, b.t),
    };
}

// Constant-time scalar multiplication `s * P` for 256-bit little-endian scalar `s`.
fn pt_scalar_mul(p: Point, s: const u8[:]) -> Point {
    var acc = pt_identity();
    var bit_idx: i64 = 255;
    while bit_idx >= 0 {
        acc = pt_add(acc, acc);
        let b = ((s[bit_idx / 8] >> ((bit_idx % 8) as! u8)) & 1) as u64;
        let added = pt_add(acc, p);
        acc = pt_select(b, added, acc);
        bit_idx -= 1;
    }
    return acc;
}

fn pt_encode(p: Point) -> u8[32] {
    let zinv = fe_invert(p.z);
    let x = fe_mul(p.x, zinv);
    let y = fe_mul(p.y, zinv);
    var out = fe_to_bytes(y);
    let xb = fe_to_bytes(x);
    out[31] = out[31] | ((xb[0] & 1) << 7);
    return out;
}

fn pt_decode(enc: const u8[:], out: Point&) -> bool {
    if enc.len != 32 { return false; }
    // Reject non-canonical y >= p (RFC 8032 §5.1.3).
    var y_raw: u64[4] = [
        binary::u64le(enc, 0),
        binary::u64le(enc, 8),
        binary::u64le(enc, 16),
        binary::u64le(enc, 24) & 0x7fffffffffffffff,
    ];
    let _, b0 = sub_borrow_u64(y_raw[0], 0xffffffffffffffed, 0);
    let _, b1 = sub_borrow_u64(y_raw[1], 0xffffffffffffffff, b0);
    let _, b2 = sub_borrow_u64(y_raw[2], 0xffffffffffffffff, b1);
    let _, b3 = sub_borrow_u64(y_raw[3], 0x7fffffffffffffff, b2);
    if b3 == 0 { return false; }

    let sign_bit = (enc[31] >> 7) & 1;
    let y = fe_from_bytes(enc);
    let y2 = fe_sq(y);
    let u = fe_sub(y2, fe_one());
    let v = fe_add(fe_mul(pt_d(), y2), fe_one());
    let v3 = fe_mul(fe_sq(v), v);
    let v7 = fe_mul(fe_sq(v3), v);
    var x = fe_mul(fe_mul(u, v3), fe_pow22523(fe_mul(u, v7)));
    let vx2 = fe_mul(v, fe_sq(x));
    if !fe_eq(vx2, u) {
        if !fe_eq(vx2, fe_neg(u)) { return false; }
        x = fe_mul(x, pt_sqrt_m1());
    }
    let xb = fe_to_bytes(x);
    if fe_eq(x, fe_zero()) && sign_bit == 1 { return false; }
    if (xb[0] & 1) != sign_bit { x = fe_neg(x); }
    out = Point { x: x, y: y, z: fe_one(), t: fe_mul(x, y) };
    return true;
}

// ---- Scalar reduction mod L (constant-time shift-and-subtract) ----

fn sc_reduce_words(words: const u64[:]) -> u8[32] {
    var r0: u64 = 0; var r1: u64 = 0; var r2: u64 = 0; var r3: u64 = 0; var r4: u64 = 0;
    let l0: u64 = 0x5812631a5cf5d3ed;
    let l1: u64 = 0x14def9dea2f79cd6;
    let l2: u64 = 0x0000000000000000;
    let l3: u64 = 0x1000000000000000;

    var wi = words.len - 1;
    while wi >= 0 {
        let w = words[wi];
        var bi: i64 = 63;
        while bi >= 0 {
            let bit = (w >> (bi as! u64)) & 1;
            r4 = (r4 << 1) | (r3 >> 63);
            r3 = (r3 << 1) | (r2 >> 63);
            r2 = (r2 << 1) | (r1 >> 63);
            r1 = (r1 << 1) | (r0 >> 63);
            r0 = (r0 << 1) | bit;

            let d0, b0 = sub_borrow_u64(r0, l0, 0);
            let d1, b1 = sub_borrow_u64(r1, l1, b0);
            let d2, b2 = sub_borrow_u64(r2, l2, b1);
            let d3, b3 = sub_borrow_u64(r3, l3, b2);
            let d4, b4 = sub_borrow_u64(r4, 0, b3);
            let keep = b4; // 1 if r < L, 0 if r >= L
            r0 = ct_select_u64(keep, r0, d0);
            r1 = ct_select_u64(keep, r1, d1);
            r2 = ct_select_u64(keep, r2, d2);
            r3 = ct_select_u64(keep, r3, d3);
            r4 = ct_select_u64(keep, r4, d4);
            bi -= 1;
        }
        wi -= 1;
    }

    var out: u8[32] = [0; 32];
    let rs: u64[4] = [r0, r1, r2, r3];
    for i in 4 {
        for j in 8 {
            out[i * 8 + j] = ((rs[i] >> ((j * 8) as! u64)) & 0xff) as! u8;
        }
    }
    return out;
}

fn sc_reduce64(h: const u8[:]) -> u8[32] {
    var w: u64[8] = [0; 8];
    for i in 8 { w[i] = binary::u64le(h, i * 8); }
    return sc_reduce_words(w[..]);
}

fn sc_muladd(a: const u8[:], b: const u8[:], c: const u8[:]) -> u8[32] {
    var aw: u64[4] = [0; 4];
    var bw: u64[4] = [0; 4];
    var t:  u64[9] = [0; 9];
    for i in 4 {
        aw[i] = binary::u64le(a, i * 8);
        bw[i] = binary::u64le(b, i * 8);
        t[i] = binary::u64le(c, i * 8);
    }
    for i in 4 {
        var carry: u64 = 0;
        for j in 4 {
            let p_lo, p_hi = mul_wide_u64(aw[i], bw[j]);
            let s1, c1 = add_carry_u64(t[i + j], p_lo, 0);
            let s2, c2 = add_carry_u64(s1, carry, 0);
            t[i + j] = s2;
            carry = p_hi + c1 + c2;
        }
        var k = i + 4;
        while carry > 0 {
            let s, co = add_carry_u64(t[k], carry, 0);
            t[k] = s;
            carry = co;
            k += 1;
        }
    }
    return sc_reduce_words(t[..]);
}

fn sc_is_canonical(s: const u8[:]) -> bool {
    let s0 = binary::u64le(s, 0);
    let s1 = binary::u64le(s, 8);
    let s2 = binary::u64le(s, 16);
    let s3 = binary::u64le(s, 24);
    let _, b0 = sub_borrow_u64(s0, 0x5812631a5cf5d3ed, 0);
    let _, b1 = sub_borrow_u64(s1, 0x14def9dea2f79cd6, b0);
    let _, b2 = sub_borrow_u64(s2, 0x0000000000000000, b1);
    let _, b3 = sub_borrow_u64(s3, 0x1000000000000000, b2);
    return b3 == 1;
}

// ---- Public RFC 8032 Ed25519 API ----

// Derive the 32-byte Ed25519 public key from a 32-byte secret seed.
fn public_key(seed: const u8[:], pub_out: u8[:]) -> bool {
    if seed.len != 32 || pub_out.len != 32 { return false; }
    var h = crypto::sha512(seed);
    h[0] &= 248;
    h[31] = (h[31] & 127) | 64;
    let pt = pt_scalar_mul(pt_base(), h[..32]);
    let enc = pt_encode(pt);
    for i in 32 { pub_out[i] = enc[i]; }
    secure_zero(h[..]);
    return true;
}

// Deterministically sign `msg` with a 32-byte secret `seed`, writing a 64-byte signature to `sig_out`.
fn sign(seed: const u8[:], msg: const u8[:], sig_out: u8[:]) -> bool {
    if seed.len != 32 || sig_out.len != 64 { return false; }
    var h = crypto::sha512(seed);
    var a: u8[32] = [0; 32];
    for i in 32 { a[i] = h[i]; }
    a[0] &= 248;
    a[31] = (a[31] & 127) | 64;
    let pub_bytes = pt_encode(pt_scalar_mul(pt_base(), a[..]));

    // r = SHA-512(h[32..64] || msg) mod L
    var st_r = crypto::sha512_init();
    crypto::sha512_update(st_r, h[32..64]);
    crypto::sha512_update(st_r, msg);
    var r_hash = crypto::sha512_final(st_r);
    var r_sc = sc_reduce64(r_hash[..]);
    let r_enc = pt_encode(pt_scalar_mul(pt_base(), r_sc[..]));

    // k = SHA-512(R || A || msg) mod L
    var st_k = crypto::sha512_init();
    crypto::sha512_update(st_k, r_enc[..]);
    crypto::sha512_update(st_k, pub_bytes[..]);
    crypto::sha512_update(st_k, msg);
    let k_hash = crypto::sha512_final(st_k);
    let k_sc = sc_reduce64(k_hash[..]);

    // S = (r + k * a) mod L
    let s_sc = sc_muladd(k_sc[..], a[..], r_sc[..]);
    for i in 32 { sig_out[i] = r_enc[i]; }
    for i in 32 { sig_out[32 + i] = s_sc[i]; }

    secure_zero(h[..]);
    secure_zero(a[..]);
    secure_zero(r_hash[..]);
    secure_zero(r_sc[..]);
    return true;
}

// Verify a 64-byte Ed25519 signature over `msg` against a 32-byte public key.
// Enforces canonical S < L and canonical point encoding (non-malleable RFC 8032 §5.1.7).
fn verify(pub_key: const u8[:], msg: const u8[:], sig: const u8[:]) -> bool {
    if pub_key.len != 32 || sig.len != 64 { return false; }
    if !sc_is_canonical(sig[32..64]) { return false; }
    var pt_a = Point { .. };
    var pt_r = Point { .. };
    if !pt_decode(pub_key, pt_a) { return false; }
    if !pt_decode(sig[..32], pt_r) { return false; }

    var st_k = crypto::sha512_init();
    crypto::sha512_update(st_k, sig[..32]);
    crypto::sha512_update(st_k, pub_key);
    crypto::sha512_update(st_k, msg);
    let k_hash = crypto::sha512_final(st_k);
    let k_sc = sc_reduce64(k_hash[..]);

    // Check [S]B == R + [k]A
    let lhs = pt_encode(pt_scalar_mul(pt_base(), sig[32..64]));
    let rhs = pt_encode(pt_add(pt_r, pt_scalar_mul(pt_a, k_sc[..])));
    return ct_eq(lhs[..], rhs[..]);
}
