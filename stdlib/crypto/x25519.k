// The K standard library: `crypto.x25519`: RFC 7748 X25519 Elliptic Curve
// Diffie-Hellman (constant-time Montgomery ladder over GF(2^255 - 19), zero C deps).

namespace x25519;

import std;
import binary;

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

fn fe_sq_n(a: Fe, n: i64) -> Fe {
    var r = a;
    for i in n { r = fe_sq(r); }
    return r;
}

// Compute z^(p - 2) = z^(2^255 - 21) mod p.
fn fe_inv(z: Fe) -> Fe {
    let z2 = fe_sq(z);
    let z9 = fe_mul(fe_sq_n(z2, 2), z);
    let z11 = fe_mul(z9, z2);
    let z_5_0 = fe_mul(fe_sq(z11), z9);
    let z_10_0 = fe_mul(fe_sq_n(z_5_0, 5), z_5_0);
    let z_20_0 = fe_mul(fe_sq_n(z_10_0, 10), z_10_0);
    let z_40_0 = fe_mul(fe_sq_n(z_20_0, 20), z_20_0);
    let z_50_0 = fe_mul(fe_sq_n(z_40_0, 10), z_10_0);
    let z_100_0 = fe_mul(fe_sq_n(z_50_0, 50), z_50_0);
    let z_200_0 = fe_mul(fe_sq_n(z_100_0, 100), z_100_0);
    let z_250_0 = fe_mul(fe_sq_n(z_200_0, 50), z_50_0);
    return fe_mul(fe_sq_n(z_250_0, 5), z11);
}

fn fe_cswap(swap: u64, a: Fe&, b: Fe&) {
    let mask: u64 = 0 - swap;
    for i in 4 {
        let diff = mask & (a.v[i] ^ b.v[i]);
        a.v[i] ^= diff;
        b.v[i] ^= diff;
    }
}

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
    return Fe {
        v: [
            ct_select_u64(b3, r0, d0),
            ct_select_u64(b3, r1, d1),
            ct_select_u64(b3, r2, d2),
            ct_select_u64(b3, r3, d3),
        ],
    };
}

fn fe_to_bytes(a: Fe, dst: u8[:]) {
    let c = fe_canonical(a);
    for i in 4 {
        let w = c.v[i];
        for j in 8 {
            dst[i * 8 + j] = ((w >> (j * 8)) & 0xff) as! u8;
        }
    }
}

fn fe_from_u_bytes(src: const u8[:]) -> Fe {
    var buf: u8[32] = [0; 32];
    for i in 32 { buf[i] = src[i]; }
    // RFC 7748 §5: clear bit 255 of u-coordinate.
    buf[31] &= 0x7f;
    return Fe {
        v: [
            binary::u64le(buf[..], 0),
            binary::u64le(buf[..], 8),
            binary::u64le(buf[..], 16),
            binary::u64le(buf[..], 24),
        ],
    };
}

// Raw RFC 7748 §5 X25519 scalar multiplication (clamps scalar, writes 32-byte result).
// Does not reject all-zero outputs; prefer `scalar_mult` for ECDH key agreement.
fn scalar_mult_raw(scalar: const u8[:], u_in: const u8[:], out: u8[:]) -> bool {
    if scalar.len != 32 || u_in.len != 32 || out.len != 32 { return false; }

    var k: u8[32] = [0; 32];
    for i in 32 { k[i] = scalar[i]; }
    k[0] &= 248;
    k[31] &= 127;
    k[31] |= 64;

    let x_1 = fe_from_u_bytes(u_in);
    let a24 = Fe { v: [121665, 0, 0, 0] };
    var x_2 = fe_one();
    var z_2 = fe_zero();
    var x_3 = x_1;
    var z_3 = fe_one();
    var swap: u64 = 0;

    var t: i64 = 254;
    while t >= 0 {
        let kt: u64 = (k[t >> 3] >> (t & 7)) & 1;
        swap ^= kt;
        fe_cswap(swap, x_2, x_3);
        fe_cswap(swap, z_2, z_3);
        swap = kt;

        let a = fe_add(x_2, z_2);
        let aa = fe_sq(a);
        let b = fe_sub(x_2, z_2);
        let bb = fe_sq(b);
        let e = fe_sub(aa, bb);
        let c = fe_add(x_3, z_3);
        let d = fe_sub(x_3, z_3);
        let da = fe_mul(d, a);
        let cb = fe_mul(c, b);
        x_3 = fe_sq(fe_add(da, cb));
        z_3 = fe_mul(x_1, fe_sq(fe_sub(da, cb)));
        x_2 = fe_mul(aa, bb);
        z_2 = fe_mul(e, fe_add(aa, fe_mul(a24, e)));
        t -= 1;
    }
    fe_cswap(swap, x_2, x_3);
    fe_cswap(swap, z_2, z_3);

    let res = fe_mul(x_2, fe_inv(z_2));
    fe_to_bytes(res, out);
    return true;
}

// Compute the 32-byte X25519 public key from a 32-byte private key.
fn public_key(priv: const u8[:], pub_out: u8[:]) -> bool {
    var base: u8[32] = [0; 32];
    base[0] = 9;
    return scalar_mult_raw(priv, base[..], pub_out);
}

// RFC 7748 §6.1 ECDH shared secret derivation.
// Rejects all-zero low-order shared secrets in constant time.
fn scalar_mult(priv: const u8[:], peer_pub: const u8[:], shared_out: u8[:]) -> bool {
    if !scalar_mult_raw(priv, peer_pub, shared_out) { return false; }
    var acc: u8 = 0;
    for i in 32 { acc |= shared_out[i]; }
    return acc != 0;
}
