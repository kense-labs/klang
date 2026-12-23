// Pure-K Cryptographic Primitives Standard Library (`stdlib/crypto.k`).
//
// Zero external C dependencies: built purely in K on top of `stdlib/std.k`
// (`mul_wide_u64`, `add_carry_u64`, `sub_borrow_u64`, `ct_eq`, `ct_select_u64`,
// `secure_zero`), `stdlib/hex.k`, and `stdlib/os.k` (`random_bytes`).
//
// Algorithms:
//   - SHA-256 (FIPS 180-4)
//   - HMAC-SHA256 (RFC 2104 / RFC 4231)
//   - HKDF-SHA256 (RFC 5869) + TLS 1.3 HKDF-Expand-Label
//   - ChaCha20-Poly1305 (RFC 8439)
//   - AES-128-GCM (FIPS 197 + NIST SP 800-38D)
//   - X25519 (RFC 7748, 4x64-bit limb field arithmetic)
//   - ECDSA P-256 (FIPS 186-4 + RFC 6979 deterministic signing, 4x64-bit CIOS Montgomery)

namespace crypto;

import std;
import os;
import hex;

extern fn crypto_detail::aes128_block_hw(rk: const u8[:], src: const u8[:], dst: u8[:]) -> bool = "k_crypto_aes128_block_hw";
extern fn crypto_detail::aes128_ctr_hw(rk: const u8[:], nonce: const u8[:], ctr_init: u32, src: const u8[:], dst: u8[:]) -> bool = "k_crypto_aes128_ctr_hw";
extern fn crypto_detail::ghash_hw(x: u8[:], h: const u8[:], data: const u8[:]) -> bool = "k_crypto_ghash_hw";
extern fn sha256_blocks_raw(state32: u8[:], data: const u8[:]) = "k_crypto_sha256_blocks";

// ============================================================================
// SHA-256 (FIPS 180-4, hardware-accelerated via ARMv8 SHA2 / x86 SHA-NI)
// ============================================================================

struct Sha256 {
    h: u8[32] = [
        0x6a, 0x09, 0xe6, 0x67, 0xbb, 0x67, 0xae, 0x85,
        0x3c, 0x6e, 0xf3, 0x72, 0xa5, 0x4f, 0xf5, 0x3a,
        0x51, 0x0e, 0x52, 0x7f, 0x9b, 0x05, 0x68, 0x8c,
        0x1f, 0x83, 0xd9, 0xab, 0x5b, 0xe0, 0xcd, 0x19,
    ],
    buf:         u8[64] = [0; 64],
    buf_len:     i64    = 0,
    total_bytes: u64    = 0,
}

fn sha256_init() -> Sha256 {
    return Sha256 { .. };
}

fn sha256_update(st: Sha256&, data: const u8[:]) {
    var pos: i64 = 0;
    st.total_bytes += data.len as u64;
    if st.buf_len > 0 {
        let need = 64 - st.buf_len;
        let take = if data.len < need { data.len } else { need };
        for i in take { st.buf[st.buf_len + i] = data[i]; }
        st.buf_len += take;
        pos += take;
        if st.buf_len == 64 {
            sha256_blocks_raw(st.h[..], st.buf[..]);
            st.buf_len = 0;
        }
    }
    let rem = data.len - pos;
    if rem >= 64 {
        let full = rem - (rem & 63);
        sha256_blocks_raw(st.h[..], data[pos..pos + full]);
        pos += full;
    }
    while pos < data.len {
        st.buf[st.buf_len] = data[pos];
        st.buf_len += 1;
        pos += 1;
    }
}

fn sha256_final(st: Sha256&) -> u8[32] {
    let bits = st.total_bytes * 8;
    st.buf[st.buf_len] = 0x80;
    st.buf_len += 1;
    if st.buf_len > 56 {
        while st.buf_len < 64 { st.buf[st.buf_len] = 0; st.buf_len += 1; }
        sha256_blocks_raw(st.h[..], st.buf[..]);
        st.buf_len = 0;
    }
    while st.buf_len < 56 { st.buf[st.buf_len] = 0; st.buf_len += 1; }
    for i in 8 {
        st.buf[56 + i] = ((bits >> (((7 - i) * 8) as u64)) & 0xff) as! u8;
    }
    sha256_blocks_raw(st.h[..], st.buf[..]);
    var out: u8[32] = [0; 32];
    for i in 32 { out[i] = st.h[i]; }
    return out;
}

fn sha256(data: const u8[:]) -> u8[32] {
    var st = sha256_init();
    sha256_update(st, data);
    return sha256_final(st);
}

fn sha256_hex(data: const u8[:], out: u8[>..]&) {
    let digest = sha256(data);
    hex::encode(out, digest[..]);
}

// ============================================================================
// HMAC-SHA256 (RFC 2104) & HKDF-SHA256 (RFC 5869)
// ============================================================================

fn hmac_sha256(key: const u8[:], data: const u8[:]) -> u8[32] {
    var kblock: u8[64] = [0; 64];
    if key.len > 64 {
        var kh = sha256(key);
        for i in 32 { kblock[i] = kh[i]; }
        secure_zero(kh[..]);
    } else {
        for i in key.len { kblock[i] = key[i]; }
    }
    var inner: u8[64] = [0x36; 64];
    var outer: u8[64] = [0x5c; 64];
    for i in 64 {
        inner[i] ^= kblock[i];
        outer[i] ^= kblock[i];
    }
    var st1 = sha256_init();
    sha256_update(st1, inner[..]);
    sha256_update(st1, data);
    var mid = sha256_final(st1);

    var st2 = sha256_init();
    sha256_update(st2, outer[..]);
    sha256_update(st2, mid[..]);
    let tag = sha256_final(st2);

    secure_zero(st1.buf[..]);
    secure_zero(st2.buf[..]);
    secure_zero(st1.h[..]);
    secure_zero(st2.h[..]);
    secure_zero(mid[..]);
    secure_zero(kblock[..]);
    secure_zero(inner[..]);
    secure_zero(outer[..]);
    return tag;
}

fn hkdf_extract(salt: const u8[:], ikm: const u8[:]) -> u8[32] {
    if salt.len == 0 {
        let zeros: u8[32] = [0; 32];
        return hmac_sha256(zeros[..], ikm);
    }
    return hmac_sha256(salt, ikm);
}

// RFC 5869 HKDF-Expand with SHA-256. Appends `length` derived bytes to `out`.
fn hkdf_expand(prk: const u8[:], info: const u8[:], length: i64, out: u8[>..]&) -> bool {
    if length < 0 || length > 255 * 32 { return false; }
    if length == 0 { return true; }
    let start = out.len;
    let blocks = (length + 31) / 32;
    var prev: u8[32] = [0; 32];
    var has_prev = false;
    var msg: u8[>..] = [];
    for ctr in 1..(blocks + 1) {
        msg.clear();
        if has_prev { msg.append(prev[..]); }
        msg.append(info);
        msg.push(ctr as! u8);
        prev = hmac_sha256(prk, msg[..]);
        has_prev = true;
        let rem = length - (out.len - start);
        let take = if rem < 32 { rem } else { 32 };
        out.append(prev[..take]);
    }
    secure_zero(msg[..]);
    secure_zero(prev[..]);
    return true;
}

// RFC 8446 §7.1 TLS 1.3 HKDF-Expand-Label (up to 32 bytes).
fn hkdf_expand_label(secret: const u8[:], label: const u8[:], context: const u8[:], length: i64) -> u8[32] {
    if label.len > 249 || context.len > 255 || length < 0 || length > 32 { return [0; 32]; }
    var info: u8[>..] = [];
    info.push(((length >> 8) & 0xff) as! u8);
    info.push((length & 0xff) as! u8);
    info.push((6 + label.len) as! u8);
    info.append("tls13 ");
    info.append(label);
    info.push(context.len as! u8);
    info.append(context);
    info.push(1);
    let out = hmac_sha256(secret, info[..]);
    secure_zero(info[..]);
    return out;
}

// ============================================================================
// ChaCha20-Poly1305 (RFC 8439)
// ============================================================================

fn load_le32(s: const u8[:], off: i64) -> u32 {
    return s[off] | ((s[off + 1] as u32) << 8) |
           ((s[off + 2] as u32) << 16) | ((s[off + 3] as u32) << 24);
}

fn load_le64(s: const u8[:], off: i64) -> u64 {
    var x: u64 = 0;
    for i in 8 { x |= (s[off + i] as u64) << ((i * 8) as u64); }
    return x;
}

fn store_le64(v: u64, dst: u8[:], off: i64) {
    for i in 8 { dst[off + i] = ((v >> ((i * 8) as u64)) & 0xff) as! u8; }
}

fn chacha_quarter(x: u32[:], a: i64, b: i64, c: i64, d: i64) {
    x[a] += x[b]; x[d] = rotl(x[d] ^ x[a], 16);
    x[c] += x[d]; x[b] = rotl(x[b] ^ x[c], 12);
    x[a] += x[b]; x[d] = rotl(x[d] ^ x[a], 8);
    x[c] += x[d]; x[b] = rotl(x[b] ^ x[c], 7);
}

fn chacha20_block(key: const u8[:], nonce: const u8[:], counter: u32) -> u8[64] {
    var init: u32[16] = [0; 16];
    init[0] = 0x61707865; init[1] = 0x3320646e; init[2] = 0x79622d32; init[3] = 0x6b206574;
    for i in 8 { init[4 + i] = load_le32(key, i * 4); }
    init[12] = counter;
    for i in 3 { init[13 + i] = load_le32(nonce, i * 4); }
    var x = init;
    for _ in 10 {
        chacha_quarter(x, 0, 4, 8, 12);
        chacha_quarter(x, 1, 5, 9, 13);
        chacha_quarter(x, 2, 6, 10, 14);
        chacha_quarter(x, 3, 7, 11, 15);
        chacha_quarter(x, 0, 5, 10, 15);
        chacha_quarter(x, 1, 6, 11, 12);
        chacha_quarter(x, 2, 7, 8, 13);
        chacha_quarter(x, 3, 4, 9, 14);
    }
    var out: u8[64] = [0; 64];
    for i in 16 {
        let w = x[i] + init[i];
        out[i * 4] = (w & 0xff) as! u8;
        out[i * 4 + 1] = ((w >> 8) & 0xff) as! u8;
        out[i * 4 + 2] = ((w >> 16) & 0xff) as! u8;
        out[i * 4 + 3] = ((w >> 24) & 0xff) as! u8;
        init[i] = 0;
        x[i] = 0;
    }
    return out;
}

fn chacha20_xor(key: const u8[:], nonce: const u8[:], counter: u32, src: const u8[:], out: u8[>..]&) {
    if src.len == 0 || key.len != 32 || nonce.len != 12 { return; }
    let max_blocks: i64 = (0xffffffff as i64) - counter + 1;
    let need_blocks = (src.len + 63) / 64;
    if need_blocks > max_blocks { return; }
    var ctr = counter;
    var pos: i64    = 0;
    var blk: u8[64] = [0; 64];
    while pos < src.len {
        blk = chacha20_block(key, nonce, ctr);
        ctr += 1;
        let rem = src.len - pos;
        let take = if rem < 64 { rem } else { 64 };
        for i in take { blk[i] ^= src[pos + i]; }
        out.append(blk[..take]);
        pos += take;
    }
    secure_zero(blk[..]);
}

// Poly1305 in 3 x 64-bit limbs (mod 2^130 - 5) using `mul_wide_u64` + `add_carry_u64`.
struct Poly1305 {
    h0: u64 = 0, h1: u64 = 0, h2: u64 = 0,
    r0: u64 = 0, r1: u64 = 0,
    s0: u64 = 0, s1: u64 = 0,
}

fn poly1305_init(otk: const u8[:]) -> Poly1305 {
    let r0 = load_le64(otk, 0) & 0x0ffffffc0fffffff;
    let r1 = load_le64(otk, 8) & 0x0ffffffc0ffffffc;
    let s0 = load_le64(otk, 16);
    let s1 = load_le64(otk, 24);
    return Poly1305 { h0: 0, h1: 0, h2: 0, r0: r0, r1: r1, s0: s0, s1: s1 };
}

fn poly1305_block(st: Poly1305&, blk: const u8[:], hibit: u64) {
    let m0 = load_le64(blk, 0);
    let m1 = load_le64(blk, 8);
    let a0, c0 = add_carry_u64(st.h0, m0, 0);
    let a1, c1 = add_carry_u64(st.h1, m1, c0);
    let a2 = st.h2 + hibit + c1;

    // Multiply (a2, a1, a0) * (r1, r0) -> 192-bit (p2, p1, p0) with partial reduction
    let p00_lo, p00_hi = mul_wide_u64(a0, st.r0);
    let p01_lo, p01_hi = mul_wide_u64(a0, st.r1);
    let p10_lo, p10_hi = mul_wide_u64(a1, st.r0);
    let p11_lo, p11_hi = mul_wide_u64(a1, st.r1);
    let p20_lo, _ = mul_wide_u64(a2, st.r0);
    let p21_lo, _ = mul_wide_u64(a2, st.r1);

    // d0 = p00_lo
    let d0 = p00_lo;
    // d1 = p00_hi + p01_lo + p10_lo
    let d1_a, d1_ca = add_carry_u64(p00_hi, p01_lo, 0);
    let d1, d1_cb = add_carry_u64(d1_a, p10_lo, 0);
    let c_to_2 = d1_ca + d1_cb;
    // d2 = p01_hi + p10_hi + p11_lo + p20_lo + c_to_2
    let d2_a, d2_ca = add_carry_u64(p01_hi, p10_hi, 0);
    let d2_b, d2_cb = add_carry_u64(d2_a, p11_lo, 0);
    let d2_c, d2_cc = add_carry_u64(d2_b, p20_lo, 0);
    let d2, d2_cd = add_carry_u64(d2_c, c_to_2, 0);
    let d3 = p11_hi + p21_lo + d2_ca + d2_cb + d2_cc + d2_cd;

    // Partial reduction mod 2^130 - 5: bits >= 130 fold by * 5.
    // Note: top 2 bits of r1 are 0, so d3 fits well under 2^60.
    // Split (d3, d2) at bit 2 of d2: q = (d3 << 62) | (d2 >> 2), with hi = d3 >> 2.
    let q_lo = (d2 >> 2) | (d3 << 62);
    let q_hi = d3 >> 2;
    let h2_lo = d2 & 3;

    // Fold q * 5 = (q_hi, q_lo) * 5 into (h2_lo, d1, d0)
    let f0_lo, f0_hi = mul_wide_u64(q_lo, 5);
    let f1_lo = q_hi * 5;
    let r0, rc0 = add_carry_u64(d0, f0_lo, 0);
    let r1_a, rc1a = add_carry_u64(d1, f0_hi, rc0);
    let r1, rc1b = add_carry_u64(r1_a, f1_lo, 0);
    let r2 = h2_lo + rc1a + rc1b;

    // One more tiny fold of r2 >> 2
    let extra = (r2 >> 2) * 5;
    let nh0, nc0 = add_carry_u64(r0, extra, 0);
    let nh1, nc1 = add_carry_u64(r1, 0, nc0);
    st.h0 = nh0;
    st.h1 = nh1;
    st.h2 = (r2 & 3) + nc1;
}

fn poly1305_update_padded(st: Poly1305&, data: const u8[:]) {
    var pos: i64 = 0;
    while pos + 16 <= data.len {
        poly1305_block(st, data[pos..pos + 16], 1);
        pos += 16;
    }
    if pos < data.len {
        var tail: u8[16] = [0; 16];
        let rem = data.len - pos;
        for i in rem { tail[i] = data[pos + i]; }
        poly1305_block(st, tail[..], 1);
    }
}

fn poly1305_final(st: Poly1305&) -> u8[16] {
    // Full reduction mod 2^130 - 5: compute h + 5; if >= 2^130, use (h + 5) mod 2^130.
    let g0, gc0 = add_carry_u64(st.h0, 5, 0);
    let g1, gc1 = add_carry_u64(st.h1, 0, gc0);
    let g2 = st.h2 + gc1;
    let use_g = g2 >> 2;
    let h0 = ct_select_u64(use_g, g0, st.h0);
    let h1 = ct_select_u64(use_g, g1, st.h1);

    let t0, tc0 = add_carry_u64(h0, st.s0, 0);
    let t1, _ = add_carry_u64(h1, st.s1, tc0);
    var tag: u8[16] = [0; 16];
    store_le64(t0, tag[..], 0);
    store_le64(t1, tag[..], 8);
    return tag;
}

fn chacha20_poly1305_tag(key: const u8[:], nonce: const u8[:], aad: const u8[:], ct: const u8[:]) -> u8[16] {
    var otk = chacha20_block(key, nonce, 0);
    var st = poly1305_init(otk[..]);
    secure_zero(otk[..]);
    poly1305_update_padded(st, aad);
    poly1305_update_padded(st, ct);
    var lens: u8[16] = [0; 16];
    store_le64(aad.len as u64, lens[..], 0);
    store_le64(ct.len as u64, lens[..], 8);
    poly1305_block(st, lens[..], 1);
    let tag = poly1305_final(st);
    st = Poly1305 { .. };
    return tag;
}

fn chacha20_poly1305_seal(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                          plaintext: const u8[:], out: u8[>..]&) -> bool {
    // RFC 8439 §2.4: counter starts at 1, max 2^32 - 1 keystream blocks (~256 GiB).
    if key.len != 32 || nonce.len != 12 || plaintext.len > (0xfffffffe * 64) { return false; }
    let start = out.len;
    chacha20_xor(key, nonce, 1, plaintext, out);
    let tag = chacha20_poly1305_tag(key, nonce, aad, out[start..]);
    out.append(tag[..]);
    return true;
}

fn chacha20_poly1305_open(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                          ciphertext_and_tag: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 32 || nonce.len != 12 || ciphertext_and_tag.len < 16 { return false; }
    let ct_len = ciphertext_and_tag.len - 16;
    if ct_len > (0xfffffffe * 64) { return false; }
    let ct = ciphertext_and_tag[..ct_len];
    let want_tag = ciphertext_and_tag[ct_len..];
    let got_tag = chacha20_poly1305_tag(key, nonce, aad, ct);
    if !ct_eq(got_tag[..], want_tag) { return false; }
    chacha20_xor(key, nonce, 1, ct, out);
    return true;
}

// ============================================================================
// AES-128-GCM (FIPS 197 + NIST SP 800-38D) — Hardware AES-NI / ARMv8 CE + CT Fallback
// ============================================================================

const AES_RCON: u8[10] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36];

// Constant-time xtime in GF(2^8) mod x^8 + x^4 + x^3 + x + 1 (ct_select barrier).
fn aes_xtime(x: u8) -> u8 {
    let hi = ct_select_u64(x >> 7, 0x1b, 0) as! u8;
    return (x << 1) ^ hi;
}

// Constant-time GF(2^8) multiplication (no secret branches, no table lookups).
fn gf256_mul(a_in: u8, b_in: u8) -> u8 {
    var a = a_in;
    var b = b_in;
    var p: u8 = 0;
    for _ in 8 {
        p ^= ct_select_u64(b & 1, a, 0) as! u8;
        a = aes_xtime(a);
        b >>= 1;
    }
    return p;
}

// Constant-time FIPS 197 §5.1.1 S-box: algebraic x^254 in GF(2^8) + affine map.
fn aes_sbox_ct(x: u8) -> u8 {
    let x2 = gf256_mul(x, x);
    let x3 = gf256_mul(x2, x);
    let x6 = gf256_mul(x3, x3);
    let x12 = gf256_mul(x6, x6);
    let x14 = gf256_mul(x12, x2);
    let x15 = gf256_mul(x14, x);
    let x30 = gf256_mul(x15, x15);
    let x60 = gf256_mul(x30, x30);
    let x120 = gf256_mul(x60, x60);
    let x240 = gf256_mul(x120, x120);
    let inv = gf256_mul(x240, x14);
    let r1 = (inv << 1) | (inv >> 7);
    let r2 = (inv << 2) | (inv >> 6);
    let r3 = (inv << 3) | (inv >> 5);
    let r4 = (inv << 4) | (inv >> 4);
    return inv ^ r1 ^ r2 ^ r3 ^ r4 ^ 0x63;
}

fn aes128_expand_key(key: const u8[:], rk: u8[:]) {
    for i in 16 { rk[i] = key[i]; }
    for r in 10 {
        let prev = r * 16;
        let cur = (r + 1) * 16;
        rk[cur] = rk[prev] ^ aes_sbox_ct(rk[prev + 13]) ^ AES_RCON[r];
        rk[cur + 1] = rk[prev + 1] ^ aes_sbox_ct(rk[prev + 14]);
        rk[cur + 2] = rk[prev + 2] ^ aes_sbox_ct(rk[prev + 15]);
        rk[cur + 3] = rk[prev + 3] ^ aes_sbox_ct(rk[prev + 12]);
        for i in 4..16 {
            rk[cur + i] = rk[prev + i] ^ rk[cur + i - 4];
        }
    }
}

fn aes128_encrypt_block_rk_sw(rk: const u8[:], src: const u8[:], dst: u8[:]) {
    var s: u8[16] = [0; 16];
    for i in 16 { s[i] = src[i] ^ rk[i]; }
    var t: u8[16] = [0; 16];
    for r in 1..10 {
        // SubBytes + ShiftRows (constant-time algebraic S-box)
        t[0] = aes_sbox_ct(s[0]);   t[1] = aes_sbox_ct(s[5]);   t[2] = aes_sbox_ct(s[10]);  t[3] = aes_sbox_ct(s[15]);
        t[4] = aes_sbox_ct(s[4]);   t[5] = aes_sbox_ct(s[9]);   t[6] = aes_sbox_ct(s[14]);  t[7] = aes_sbox_ct(s[3]);
        t[8] = aes_sbox_ct(s[8]);   t[9] = aes_sbox_ct(s[13]);  t[10] = aes_sbox_ct(s[2]);  t[11] = aes_sbox_ct(s[7]);
        t[12] = aes_sbox_ct(s[12]); t[13] = aes_sbox_ct(s[1]);  t[14] = aes_sbox_ct(s[6]);  t[15] = aes_sbox_ct(s[11]);
        // MixColumns + AddRoundKey
        let off = r * 16;
        for col in 4 {
            let i = col * 4;
            let a0 = t[i]; let a1 = t[i + 1]; let a2 = t[i + 2]; let a3 = t[i + 3];
            let xr = a0 ^ a1 ^ a2 ^ a3;
            s[i] = a0 ^ xr ^ aes_xtime(a0 ^ a1) ^ rk[off + i];
            s[i + 1] = a1 ^ xr ^ aes_xtime(a1 ^ a2) ^ rk[off + i + 1];
            s[i + 2] = a2 ^ xr ^ aes_xtime(a2 ^ a3) ^ rk[off + i + 2];
            s[i + 3] = a3 ^ xr ^ aes_xtime(a3 ^ a0) ^ rk[off + i + 3];
        }
    }
    secure_zero(t[..]);
    // Final round (SubBytes + ShiftRows + AddRoundKey)
    dst[0] = aes_sbox_ct(s[0]) ^ rk[160];   dst[1] = aes_sbox_ct(s[5]) ^ rk[161];
    dst[2] = aes_sbox_ct(s[10]) ^ rk[162];  dst[3] = aes_sbox_ct(s[15]) ^ rk[163];
    dst[4] = aes_sbox_ct(s[4]) ^ rk[164];   dst[5] = aes_sbox_ct(s[9]) ^ rk[165];
    dst[6] = aes_sbox_ct(s[14]) ^ rk[166];  dst[7] = aes_sbox_ct(s[3]) ^ rk[167];
    dst[8] = aes_sbox_ct(s[8]) ^ rk[168];   dst[9] = aes_sbox_ct(s[13]) ^ rk[169];
    dst[10] = aes_sbox_ct(s[2]) ^ rk[170];  dst[11] = aes_sbox_ct(s[7]) ^ rk[171];
    dst[12] = aes_sbox_ct(s[12]) ^ rk[172]; dst[13] = aes_sbox_ct(s[1]) ^ rk[173];
    dst[14] = aes_sbox_ct(s[6]) ^ rk[174];  dst[15] = aes_sbox_ct(s[11]) ^ rk[175];
    secure_zero(s[..]);
}

fn aes128_encrypt_block_rk(rk: const u8[:], src: const u8[:], dst: u8[:]) {
    if crypto_detail::aes128_block_hw(rk, src, dst) { return; }
    aes128_encrypt_block_rk_sw(rk, src, dst);
}

fn aes128_encrypt_block_sw(key: const u8[:], src: const u8[:], dst: u8[:]) -> bool {
    if key.len != 16 || src.len != 16 || dst.len != 16 { return false; }
    var rk: u8[176] = [0; 176];
    aes128_expand_key(key, rk[..]);
    aes128_encrypt_block_rk_sw(rk[..], src, dst);
    secure_zero(rk[..]);
    return true;
}

fn aes128_encrypt_block(key: const u8[:], src: const u8[:], dst: u8[:]) -> bool {
    if key.len != 16 || src.len != 16 || dst.len != 16 { return false; }
    var rk: u8[176] = [0; 176];
    aes128_expand_key(key, rk[..]);
    aes128_encrypt_block_rk(rk[..], src, dst);
    secure_zero(rk[..]);
    return true;
}

fn load_be64(s: const u8[:], off: i64) -> u64 {
    var x: u64 = 0;
    for i in 8 { x = (x << 8) | s[off + i]; }
    return x;
}

fn store_be64(v: u64, dst: u8[:], off: i64) {
    for i in 8 { dst[off + i] = ((v >> (((7 - i) * 8) as u64)) & 0xff) as! u8; }
}

// Constant-time GF(2^128) multiply (NIST SP 800-38D §6.3, polynomial x^128+x^7+x^2+x+1).
fn ghash_mul(x_hi: u64&, x_lo: u64&, h_hi: u64, h_lo: u64) {
    var z_hi: u64 = 0;
    var z_lo: u64 = 0;
    var v_hi = h_hi;
    var v_lo = h_lo;
    let xh = x_hi;
    let xl = x_lo;
    for bit in 64 {
        let b = (xh >> ((63 - bit) as u64)) & 1;
        z_hi = ct_select_u64(b, z_hi ^ v_hi, z_hi);
        z_lo = ct_select_u64(b, z_lo ^ v_lo, z_lo);
        let lsb = v_lo & 1;
        v_lo = (v_lo >> 1) | (v_hi << 63);
        v_hi = v_hi >> 1;
        v_hi = ct_select_u64(lsb, v_hi ^ 0xe100000000000000, v_hi);
    }
    for bit in 64 {
        let b = (xl >> ((63 - bit) as u64)) & 1;
        z_hi = ct_select_u64(b, z_hi ^ v_hi, z_hi);
        z_lo = ct_select_u64(b, z_lo ^ v_lo, z_lo);
        let lsb = v_lo & 1;
        v_lo = (v_lo >> 1) | (v_hi << 63);
        v_hi = v_hi >> 1;
        v_hi = ct_select_u64(lsb, v_hi ^ 0xe100000000000000, v_hi);
    }
    x_hi = z_hi;
    x_lo = z_lo;
}

fn ghash_update(x_hi: u64&, x_lo: u64&, h_hi: u64, h_lo: u64, data: const u8[:]) {
    var pos: i64 = 0;
    while pos + 16 <= data.len {
        x_hi ^= load_be64(data, pos);
        x_lo ^= load_be64(data, pos + 8);
        ghash_mul(x_hi, x_lo, h_hi, h_lo);
        pos += 16;
    }
    if pos < data.len {
        var blk: u8[16] = [0; 16];
        let rem = data.len - pos;
        for i in rem { blk[i] = data[pos + i]; }
        x_hi ^= load_be64(blk[..], 0);
        x_lo ^= load_be64(blk[..], 8);
        ghash_mul(x_hi, x_lo, h_hi, h_lo);
    }
}

fn aes128_gctr(rk: const u8[:], nonce: const u8[:], src: const u8[:], out: u8[>..]&) {
    // NIST SP 800-38D §5.2.1.1: max 2^32 - 2 blocks (ctr starts at 2, never wraps to 0/1).
    if src.len > (0xfffffffe * 16) { return; }
    var ctr_blk: u8[16] = [0; 16];
    for i in 12 { ctr_blk[i] = nonce[i]; }
    var ctr:   u32      = 2;
    var ks:    u8[16]   = [0; 16];
    var pos:   i64      = 0;
    var chunk: u8[4096] = [0; 4096];
    while pos < src.len {
        let rem = src.len - pos;
        let step = if rem < 4096 { rem } else { 4096 };
        if crypto_detail::aes128_ctr_hw(rk, nonce, ctr, src[pos..(pos + step)], chunk[..step]) {
            ctr += ((step + 15) / 16) as! u32;
            out.append(chunk[..step]);
            pos += step;
            continue;
        }
        var filled: i64 = 0;
        while filled < step {
            ctr_blk[12] = ((ctr >> 24) & 0xff) as! u8;
            ctr_blk[13] = ((ctr >> 16) & 0xff) as! u8;
            ctr_blk[14] = ((ctr >> 8) & 0xff) as! u8;
            ctr_blk[15] = (ctr & 0xff) as! u8;
            aes128_encrypt_block_rk_sw(rk, ctr_blk[..], ks[..]);
            ctr += 1;
            let brem = step - filled;
            let take = if brem < 16 { brem } else { 16 };
            for i in take { chunk[filled + i] = ks[i] ^ src[pos + filled + i]; }
            filled += take;
        }
        out.append(chunk[..step]);
        pos += step;
    }
    secure_zero(chunk[..]);
    secure_zero(ctr_blk[..]);
    secure_zero(ks[..]);
}

fn aes128_gcm_tag_h(rk: const u8[:], hblk: const u8[:], nonce: const u8[:], aad: const u8[:], ct: const u8[:]) -> u8[16] {
    var x_hi:   u64    = 0;
    var x_lo:   u64    = 0;
    var xblk:   u8[16] = [0; 16];
    var lenblk: u8[16] = [0; 16];
    store_be64((aad.len as u64) * 8, lenblk[..], 0);
    store_be64((ct.len as u64) * 8, lenblk[..], 8);
    if crypto_detail::ghash_hw(xblk[..], hblk, aad) {
        let _ = crypto_detail::ghash_hw(xblk[..], hblk, ct);
        let _ = crypto_detail::ghash_hw(xblk[..], hblk, lenblk[..]);
        x_hi = load_be64(xblk[..], 0);
        x_lo = load_be64(xblk[..], 8);
    } else {
        let h_hi = load_be64(hblk, 0);
        let h_lo = load_be64(hblk, 8);
        ghash_update(x_hi, x_lo, h_hi, h_lo, aad);
        ghash_update(x_hi, x_lo, h_hi, h_lo, ct);
        x_hi ^= (aad.len as u64) * 8;
        x_lo ^= (ct.len as u64) * 8;
        ghash_mul(x_hi, x_lo, h_hi, h_lo);
    }
    secure_zero(xblk[..]);

    var j0: u8[16] = [0; 16];
    for i in 12 { j0[i] = nonce[i]; }
    j0[15] = 1;
    var s0: u8[16] = [0; 16];
    aes128_encrypt_block_rk(rk, j0[..], s0[..]);

    var tag: u8[16] = [0; 16];
    store_be64(x_hi ^ load_be64(s0[..], 0), tag[..], 0);
    store_be64(x_lo ^ load_be64(s0[..], 8), tag[..], 8);
    secure_zero(s0[..]);
    return tag;
}

fn aes128_gcm_tag(rk: const u8[:], nonce: const u8[:], aad: const u8[:], ct: const u8[:]) -> u8[16] {
    let zeros: u8[16] = [0; 16];
    var hblk: u8[16] = [0; 16];
    aes128_encrypt_block_rk(rk, zeros[..], hblk[..]);
    let tag = aes128_gcm_tag_h(rk, hblk[..], nonce, aad, ct);
    secure_zero(hblk[..]);
    return tag;
}

fn aes128_gcm_seal_rkh(rk: const u8[:], hblk: const u8[:], nonce: const u8[:], aad: const u8[:],
                       plaintext: const u8[:], out: u8[>..]&) -> bool {
    if rk.len != 176 || hblk.len != 16 || nonce.len != 12 { return false; }
    if plaintext.len > (0xfffffffe * 16) || aad.len > (1 << 60) { return false; }
    let start = out.len;
    aes128_gctr(rk, nonce, plaintext, out);
    let tag = aes128_gcm_tag_h(rk, hblk, nonce, aad, out[start..]);
    out.append(tag[..]);
    return true;
}

fn aes128_gcm_open_rkh(rk: const u8[:], hblk: const u8[:], nonce: const u8[:], aad: const u8[:],
                       ciphertext_and_tag: const u8[:], out: u8[>..]&) -> bool {
    if rk.len != 176 || hblk.len != 16 || nonce.len != 12 || ciphertext_and_tag.len < 16 { return false; }
    let ct_len = ciphertext_and_tag.len - 16;
    if ct_len > (0xfffffffe * 16) || aad.len > (1 << 60) { return false; }
    let ct = ciphertext_and_tag[..ct_len];
    let want_tag = ciphertext_and_tag[ct_len..];
    let got_tag = aes128_gcm_tag_h(rk, hblk, nonce, aad, ct);
    if !ct_eq(got_tag[..], want_tag) { return false; }
    aes128_gctr(rk, nonce, ct, out);
    return true;
}

fn aes128_gcm_seal_rk(rk: const u8[:], nonce: const u8[:], aad: const u8[:],
                      plaintext: const u8[:], out: u8[>..]&) -> bool {
    if rk.len != 176 || nonce.len != 12 { return false; }
    if plaintext.len > (0xfffffffe * 16) || aad.len > (1 << 60) { return false; }
    let start = out.len;
    aes128_gctr(rk, nonce, plaintext, out);
    let tag = aes128_gcm_tag(rk, nonce, aad, out[start..]);
    out.append(tag[..]);
    return true;
}

fn aes128_gcm_open_rk(rk: const u8[:], nonce: const u8[:], aad: const u8[:],
                      ciphertext_and_tag: const u8[:], out: u8[>..]&) -> bool {
    if rk.len != 176 || nonce.len != 12 || ciphertext_and_tag.len < 16 { return false; }
    let ct_len = ciphertext_and_tag.len - 16;
    if ct_len > (0xfffffffe * 16) || aad.len > (1 << 60) { return false; }
    let ct = ciphertext_and_tag[..ct_len];
    let want_tag = ciphertext_and_tag[ct_len..];
    let got_tag = aes128_gcm_tag(rk, nonce, aad, ct);
    if !ct_eq(got_tag[..], want_tag) { return false; }
    aes128_gctr(rk, nonce, ct, out);
    return true;
}

fn aes128_gcm_seal(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                   plaintext: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 16 { return false; }
    var rk: u8[176] = [0; 176];
    aes128_expand_key(key, rk[..]);
    let ok = aes128_gcm_seal_rk(rk[..], nonce, aad, plaintext, out);
    secure_zero(rk[..]);
    return ok;
}

fn aes128_gcm_open(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                   ciphertext_and_tag: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 16 { return false; }
    var rk: u8[176] = [0; 176];
    aes128_expand_key(key, rk[..]);
    let ok = aes128_gcm_open_rk(rk[..], nonce, aad, ciphertext_and_tag, out);
    secure_zero(rk[..]);
    return ok;
}

// ============================================================================
// X25519 (RFC 7748) — 4 x 64-bit limbs accelerated by `mul_wide_u64`/`add_carry_u64`
// ============================================================================

struct Fe25519 { v: u64[4] = [0; 4] }

fn fe_zero() -> Fe25519 { return Fe25519 { v: [0, 0, 0, 0] }; }
fn fe_one() -> Fe25519 { return Fe25519 { v: [1, 0, 0, 0] }; }

fn fe_add(a: Fe25519, b: Fe25519) -> Fe25519 {
    let s0, c0 = add_carry_u64(a.v[0], b.v[0], 0);
    let s1, c1 = add_carry_u64(a.v[1], b.v[1], c0);
    let s2, c2 = add_carry_u64(a.v[2], b.v[2], c1);
    let s3, c3 = add_carry_u64(a.v[3], b.v[3], c2);
    // Fold carry: 2^256 == 38 (mod 2^255 - 19)
    let r0, k0 = add_carry_u64(s0, c3 * 38, 0);
    let r1, k1 = add_carry_u64(s1, 0, k0);
    let r2, k2 = add_carry_u64(s2, 0, k1);
    let r3, k3 = add_carry_u64(s3, 0, k2);
    return Fe25519 { v: [r0 + k3 * 38, r1, r2, r3] };
}

fn fe_sub(a: Fe25519, b: Fe25519) -> Fe25519 {
    let d0, b0 = sub_borrow_u64(a.v[0], b.v[0], 0);
    let d1, b1 = sub_borrow_u64(a.v[1], b.v[1], b0);
    let d2, b2 = sub_borrow_u64(a.v[2], b.v[2], b1);
    let d3, b3 = sub_borrow_u64(a.v[3], b.v[3], b2);
    // If borrow, add 2^256 - 38 (which wraps mod 2^256 to subtracting 38)
    let r0, k0 = sub_borrow_u64(d0, b3 * 38, 0);
    let r1, k1 = sub_borrow_u64(d1, 0, k0);
    let r2, k2 = sub_borrow_u64(d2, 0, k1);
    let r3, k3 = sub_borrow_u64(d3, 0, k2);
    return Fe25519 { v: [r0 - k3 * 38, r1, r2, r3] };
}

fn fe_mul(a: Fe25519, b: Fe25519) -> Fe25519 {
    var t: u64[8] = [0; 8];
    for i in 4 {
        var hi: u64 = 0;
        let ai = a.v[i];
        for j in 4 {
            let p_lo, p_hi = mul_wide_u64(ai, b.v[j]);
            let s1, c1 = add_carry_u64(t[i + j], p_lo, 0);
            let s2, c2 = add_carry_u64(s1, hi, 0);
            t[i + j] = s2;
            hi = p_hi + c1 + c2;
        }
        t[i + 4] = hi;
    }
    // Fold upper 4 limbs by * 38 into lower 4 limbs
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
    return Fe25519 { v: [r0 + k3 * 38, r1, r2, r3] };
}

// Dedicated 10-multiply squaring in GF(2^255 - 19) using cross-term symmetry.
fn fe_sq(a: Fe25519) -> Fe25519 {
    let a0 = a.v[0]; let a1 = a.v[1]; let a2 = a.v[2]; let a3 = a.v[3];
    let p01_lo, p01_hi = mul_wide_u64(a0, a1);
    let p02_lo, p02_hi = mul_wide_u64(a0, a2);
    let p03_lo, p03_hi = mul_wide_u64(a0, a3);
    let p12_lo, p12_hi = mul_wide_u64(a1, a2);
    let p13_lo, p13_hi = mul_wide_u64(a1, a3);
    let p23_lo, p23_hi = mul_wide_u64(a2, a3);
    let c1 = p01_lo;
    let c2, k2 = add_carry_u64(p01_hi, p02_lo, 0);
    let s3a, k3a = add_carry_u64(p02_hi, p03_lo, k2);
    let c3, k3b = add_carry_u64(s3a, p12_lo, 0);
    let s4a, k4a = add_carry_u64(p03_hi, p12_hi, k3a);
    let s4b, k4b = add_carry_u64(s4a, p13_lo, k3b);
    let c4 = s4b;
    let s5a, k5a = add_carry_u64(p13_hi, p23_lo, k4a);
    let c5, k5b = add_carry_u64(s5a, 0, k4b);
    let c6 = p23_hi + k5a + k5b;
    let d1 = c1 << 1;
    let d2 = (c2 << 1) | (c1 >> 63);
    let d3 = (c3 << 1) | (c2 >> 63);
    let d4 = (c4 << 1) | (c3 >> 63);
    let d5 = (c5 << 1) | (c4 >> 63);
    let d6 = (c6 << 1) | (c5 >> 63);
    let d7 = c6 >> 63;
    let q0_lo, q0_hi = mul_wide_u64(a0, a0);
    let q1_lo, q1_hi = mul_wide_u64(a1, a1);
    let q2_lo, q2_hi = mul_wide_u64(a2, a2);
    let q3_lo, q3_hi = mul_wide_u64(a3, a3);
    var t: u64[8] = [0; 8];
    t[0] = q0_lo;
    let t1, u1 = add_carry_u64(d1, q0_hi, 0); t[1] = t1;
    let t2, u2 = add_carry_u64(d2, q1_lo, u1); t[2] = t2;
    let t3, u3 = add_carry_u64(d3, q1_hi, u2); t[3] = t3;
    let t4, u4 = add_carry_u64(d4, q2_lo, u3); t[4] = t4;
    let t5, u5 = add_carry_u64(d5, q2_hi, u4); t[5] = t5;
    let t6, u6 = add_carry_u64(d6, q3_lo, u5); t[6] = t6;
    t[7] = d7 + q3_hi + u6;
    var carry: u64 = 0;
    for i in 4 {
        let p_lo, p_hi = mul_wide_u64(t[i + 4], 38);
        let s1, m1 = add_carry_u64(t[i], p_lo, 0);
        let s2, m2 = add_carry_u64(s1, carry, 0);
        t[i] = s2;
        carry = p_hi + m1 + m2;
    }
    let r0, w0 = add_carry_u64(t[0], carry * 38, 0);
    let r1, w1 = add_carry_u64(t[1], 0, w0);
    let r2, w2 = add_carry_u64(t[2], 0, w1);
    let r3, w3 = add_carry_u64(t[3], 0, w2);
    return Fe25519 { v: [r0 + w3 * 38, r1, r2, r3] };
}

fn fe_mul_a24(a: Fe25519) -> Fe25519 {
    // Multiply by 121665 ((486662 - 2) / 4)
    let p0_lo, p0_hi = mul_wide_u64(a.v[0], 121665);
    let p1_lo, p1_hi = mul_wide_u64(a.v[1], 121665);
    let p2_lo, p2_hi = mul_wide_u64(a.v[2], 121665);
    let p3_lo, p3_hi = mul_wide_u64(a.v[3], 121665);
    let s1, c1 = add_carry_u64(p1_lo, p0_hi, 0);
    let s2, c2 = add_carry_u64(p2_lo, p1_hi, c1);
    let s3, c3 = add_carry_u64(p3_lo, p2_hi, c2);
    let top = p3_hi + c3;
    let f_lo, f_hi = mul_wide_u64(top, 38);
    let r0, k0 = add_carry_u64(p0_lo, f_lo, 0);
    let r1, k1 = add_carry_u64(s1, f_hi, k0);
    let r2, k2 = add_carry_u64(s2, 0, k1);
    let r3, k3 = add_carry_u64(s3, 0, k2);
    return Fe25519 { v: [r0 + k3 * 38, r1, r2, r3] };
}

fn fe_cswap(a: Fe25519&, b: Fe25519&, cond: u64) {
    for i in 4 {
        let na = ct_select_u64(cond, b.v[i], a.v[i]);
        let nb = ct_select_u64(cond, a.v[i], b.v[i]);
        a.v[i] = na;
        b.v[i] = nb;
    }
}

fn fe_canonical(a: Fe25519) -> Fe25519 {
    let top = a.v[3] >> 63;
    let a3 = a.v[3] & 0x7fffffffffffffff;
    let r0, c0 = add_carry_u64(a.v[0], top * 19, 0);
    let r1, c1 = add_carry_u64(a.v[1], 0, c0);
    let r2, c2 = add_carry_u64(a.v[2], 0, c1);
    let r3 = a3 + c2;
    // Conditional subtract p = 2^255 - 19
    let d0, b0 = sub_borrow_u64(r0, 0xffffffffffffffed, 0);
    let d1, b1 = sub_borrow_u64(r1, 0xffffffffffffffff, b0);
    let d2, b2 = sub_borrow_u64(r2, 0xffffffffffffffff, b1);
    let d3, b3 = sub_borrow_u64(r3, 0x7fffffffffffffff, b2);
    return Fe25519 { v: [
        ct_select_u64(b3, r0, d0),
        ct_select_u64(b3, r1, d1),
        ct_select_u64(b3, r2, d2),
        ct_select_u64(b3, r3, d3),
    ] };
}

// Addition-chain inversion a^(p-2) mod (2^255 - 19) (255 squarings + 11 multiplies).
fn fe_invert(z: Fe25519) -> Fe25519 {
    let z2 = fe_sq(z);
    let z9 = fe_mul(fe_sq(fe_sq(z2)), z);
    let z11 = fe_mul(z9, z2);
    let t0 = fe_sq(z11);
    let z_5_0 = fe_mul(t0, z9);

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
    let z_250_0 = fe_mul(t7, z_50_0);

    var t8 = fe_sq(z_250_0);
    for _ in 4 { t8 = fe_sq(t8); }
    return fe_mul(t8, z11);
}

fn x25519(scalar: const u8[:], peer: const u8[:], out: u8[:]) -> bool {
    if scalar.len != 32 || peer.len != 32 || out.len != 32 { return false; }
    var k: u8[32] = [0; 32];
    for i in 32 { k[i] = scalar[i]; }
    k[0] &= 248;
    k[31] = (k[31] & 127) | 64;

    var u_bytes: u8[32] = [0; 32];
    for i in 32 { u_bytes[i] = peer[i]; }
    u_bytes[31] &= 127;
    let x_1 = Fe25519 { v: [
        load_le64(u_bytes[..], 0),
        load_le64(u_bytes[..], 8),
        load_le64(u_bytes[..], 16),
        load_le64(u_bytes[..], 24),
    ] };

    var x_2 = fe_one();
    var z_2 = fe_zero();
    var x_3 = x_1;
    var z_3 = fe_one();
    var swap: u64 = 0;

    for t_rev in 255 {
        let t = 254 - t_rev;
        let k_t = ((k[t / 8] >> ((t % 8) as u8)) & 1) as u64;
        swap ^= k_t;
        fe_cswap(x_2, x_3, swap);
        fe_cswap(z_2, z_3, swap);
        swap = k_t;

        let a = fe_add(x_2, z_2);
        let aa = fe_sq(a);
        let b = fe_sub(x_2, z_2);
        let bb = fe_sq(b);
        let e = fe_sub(aa, bb);
        let c = fe_add(x_3, z_3);
        let d = fe_sub(x_3, z_3);
        let da = fe_mul(d, a);
        let cb = fe_mul(c, b);
        let sum = fe_add(da, cb);
        let diff = fe_sub(da, cb);
        x_3 = fe_sq(sum);
        z_3 = fe_mul(x_1, fe_sq(diff));
        x_2 = fe_mul(aa, bb);
        z_2 = fe_mul(e, fe_add(aa, fe_mul_a24(e)));
    }
    fe_cswap(x_2, x_3, swap);
    fe_cswap(z_2, z_3, swap);
    secure_zero(k[..]);

    let res = fe_canonical(fe_mul(x_2, fe_invert(z_2)));
    let nonzero = res.v[0] | res.v[1] | res.v[2] | res.v[3];
    if nonzero == 0 { return false; }
    store_le64(res.v[0], out, 0);
    store_le64(res.v[1], out, 8);
    store_le64(res.v[2], out, 16);
    store_le64(res.v[3], out, 24);
    return true;
}

fn x25519_public(scalar: const u8[:], out: u8[:]) -> bool {
    var base: u8[32] = [0; 32];
    base[0] = 9;
    return x25519(scalar, base[..], out);
}

// ============================================================================
// ECDSA P-256 (secp256r1) — 4 x 64-bit CIOS Montgomery arithmetic
// ============================================================================

struct U256 { v: u64[4] = [0; 4] }
struct Mont256 { m: U256, n0: u64, one: U256, r2: U256 }
struct P256Point { x: U256 = U256 { .. }, y: U256 = U256 { .. }, z: U256 = U256 { .. } }

fn u64_eq_ct(a: u64, b: u64) -> u64 {
    let d = a ^ b;
    return 1 - ((d | (0 - d)) >> 63);
}

fn u256_zero() -> U256 { return U256 { v: [0, 0, 0, 0] }; }
fn u256_is_zero_ct(a: U256) -> u64 { return u64_eq_ct(a.v[0] | a.v[1] | a.v[2] | a.v[3], 0); }
fn u256_is_zero(a: U256) -> bool { return u256_is_zero_ct(a) != 0; }

// Constant-time a < b (returns 1 if a < b, 0 otherwise).
fn u256_lt_ct(a: U256, b: U256) -> u64 {
    let _, b0 = sub_borrow_u64(a.v[0], b.v[0], 0);
    let _, b1 = sub_borrow_u64(a.v[1], b.v[1], b0);
    let _, b2 = sub_borrow_u64(a.v[2], b.v[2], b1);
    let _, b3 = sub_borrow_u64(a.v[3], b.v[3], b2);
    return b3;
}

// Constant-time a == b (returns 1 if a == b, 0 otherwise).
fn u256_eq_ct(a: U256, b: U256) -> u64 {
    let diff = (a.v[0] ^ b.v[0]) | (a.v[1] ^ b.v[1]) | (a.v[2] ^ b.v[2]) | (a.v[3] ^ b.v[3]);
    return u64_eq_ct(diff, 0);
}

// Constant-time three-way compare (-1, 0, 1).
fn u256_cmp(a: U256, b: U256) -> i64 {
    let lt = u256_lt_ct(a, b) as i64;
    let gt = u256_lt_ct(b, a) as i64;
    return gt - lt;
}

fn u256_select(cond: u64, a: U256, b: U256) -> U256 {
    return U256 { v: [
        ct_select_u64(cond, a.v[0], b.v[0]),
        ct_select_u64(cond, a.v[1], b.v[1]),
        ct_select_u64(cond, a.v[2], b.v[2]),
        ct_select_u64(cond, a.v[3], b.v[3]),
    ] };
}

fn u256_load_be(s: const u8[:]) -> U256 {
    var b: u8[32] = [0; 32];
    let n = if s.len > 32 { 32 } else { s.len };
    let off = 32 - n;
    for i in n { b[off + i] = s[i]; }
    return U256 { v: [
        load_be64(b[..], 24),
        load_be64(b[..], 16),
        load_be64(b[..], 8),
        load_be64(b[..], 0),
    ] };
}

fn u256_store_be(a: U256, dst: u8[:]) {
    store_be64(a.v[3], dst, 0);
    store_be64(a.v[2], dst, 8);
    store_be64(a.v[1], dst, 16);
    store_be64(a.v[0], dst, 24);
}

fn u256_bit(a: U256, pos: i64) -> u64 {
    return (a.v[pos / 64] >> ((pos % 64) as u64)) & 1;
}

fn mont_add(f: const Mont256&, a: U256, b: U256) -> U256 {
    let s0, c0 = add_carry_u64(a.v[0], b.v[0], 0);
    let s1, c1 = add_carry_u64(a.v[1], b.v[1], c0);
    let s2, c2 = add_carry_u64(a.v[2], b.v[2], c1);
    let s3, c3 = add_carry_u64(a.v[3], b.v[3], c2);
    let d0, b0 = sub_borrow_u64(s0, f.m.v[0], 0);
    let d1, b1 = sub_borrow_u64(s1, f.m.v[1], b0);
    let d2, b2 = sub_borrow_u64(s2, f.m.v[2], b1);
    let d3, b3 = sub_borrow_u64(s3, f.m.v[3], b2);
    let keep_s = (1 - c3) & b3;
    return U256 { v: [
        ct_select_u64(keep_s, s0, d0),
        ct_select_u64(keep_s, s1, d1),
        ct_select_u64(keep_s, s2, d2),
        ct_select_u64(keep_s, s3, d3),
    ] };
}

fn mont_sub(f: const Mont256&, a: U256, b: U256) -> U256 {
    let d0, b0 = sub_borrow_u64(a.v[0], b.v[0], 0);
    let d1, b1 = sub_borrow_u64(a.v[1], b.v[1], b0);
    let d2, b2 = sub_borrow_u64(a.v[2], b.v[2], b1);
    let d3, b3 = sub_borrow_u64(a.v[3], b.v[3], b2);
    let s0, c0 = add_carry_u64(d0, f.m.v[0], 0);
    let s1, c1 = add_carry_u64(d1, f.m.v[1], c0);
    let s2, c2 = add_carry_u64(d2, f.m.v[2], c1);
    let s3, _ = add_carry_u64(d3, f.m.v[3], c2);
    return U256 { v: [
        ct_select_u64(b3, s0, d0),
        ct_select_u64(b3, s1, d1),
        ct_select_u64(b3, s2, d2),
        ct_select_u64(b3, s3, d3),
    ] };
}

fn mont_mul(f: const Mont256&, a: U256, b: U256) -> U256 {
    var t0: u64 = 0; var t1: u64 = 0; var t2: u64 = 0; var t3: u64 = 0; var t4: u64 = 0;
    let b0 = b.v[0]; let b1 = b.v[1]; let b2 = b.v[2]; let b3 = b.v[3];
    let m0 = f.m.v[0]; let m1 = f.m.v[1]; let m2 = f.m.v[2]; let m3 = f.m.v[3];
    for i in 4 {
        let ai = a.v[i];
        // Multiply-accumulate ai * b into t[0..4], overflow into t5
        let p0_lo, p0_hi = mul_wide_u64(ai, b0);
        let u0, c0 = add_carry_u64(t0, p0_lo, 0);
        let h0 = p0_hi + c0;

        let p1_lo, p1_hi = mul_wide_u64(ai, b1);
        let u1a, c1a = add_carry_u64(t1, p1_lo, 0);
        let u1, c1b = add_carry_u64(u1a, h0, 0);
        let h1 = p1_hi + c1a + c1b;

        let p2_lo, p2_hi = mul_wide_u64(ai, b2);
        let u2a, c2a = add_carry_u64(t2, p2_lo, 0);
        let u2, c2b = add_carry_u64(u2a, h1, 0);
        let h2 = p2_hi + c2a + c2b;

        let p3_lo, p3_hi = mul_wide_u64(ai, b3);
        let u3a, c3a = add_carry_u64(t3, p3_lo, 0);
        let u3, c3b = add_carry_u64(u3a, h2, 0);
        let h3 = p3_hi + c3a + c3b;

        let u4, t5 = add_carry_u64(t4, h3, 0);

        // Montgomery reduction step: q = u0 * n0
        let q = u0 * f.n0;
        let r0_lo, r0_hi = mul_wide_u64(q, m0);
        let _, rc0 = add_carry_u64(u0, r0_lo, 0);
        let rh0 = r0_hi + rc0;

        let r1_lo, r1_hi = mul_wide_u64(q, m1);
        let v0a, rc1a = add_carry_u64(u1, r1_lo, 0);
        let v0, rc1b = add_carry_u64(v0a, rh0, 0);
        let rh1 = r1_hi + rc1a + rc1b;

        let r2_lo, r2_hi = mul_wide_u64(q, m2);
        let v1a, rc2a = add_carry_u64(u2, r2_lo, 0);
        let v1, rc2b = add_carry_u64(v1a, rh1, 0);
        let rh2 = r2_hi + rc2a + rc2b;

        let r3_lo, r3_hi = mul_wide_u64(q, m3);
        let v2a, rc3a = add_carry_u64(u3, r3_lo, 0);
        let v2, rc3b = add_carry_u64(v2a, rh2, 0);
        let rh3 = r3_hi + rc3a + rc3b;

        let v3, rc4 = add_carry_u64(u4, rh3, 0);
        t0 = v0; t1 = v1; t2 = v2; t3 = v3; t4 = t5 + rc4;
    }
    let d0, bw0 = sub_borrow_u64(t0, m0, 0);
    let d1, bw1 = sub_borrow_u64(t1, m1, bw0);
    let d2, bw2 = sub_borrow_u64(t2, m2, bw1);
    let d3, bw3 = sub_borrow_u64(t3, m3, bw2);
    let keep_t = (1 - t4) & bw3;
    return U256 { v: [
        ct_select_u64(keep_t, t0, d0),
        ct_select_u64(keep_t, t1, d1),
        ct_select_u64(keep_t, t2, d2),
        ct_select_u64(keep_t, t3, d3),
    ] };
}

fn mont_sq(f: const Mont256&, a: U256) -> U256 { return mont_mul(f, a, a); }
fn mont_enter(f: const Mont256&, x: U256) -> U256 { return mont_mul(f, x, f.r2); }
fn mont_leave(f: const Mont256&, x: U256) -> U256 { return mont_mul(f, x, U256 { v: [1, 0, 0, 0] }); }

fn mont_pow(f: const Mont256&, base: U256, exp: U256) -> U256 {
    var r = f.one;
    for i in 256 {
        let bit = 255 - i;
        r = mont_sq(f, r);
        let prod = mont_mul(f, r, base);
        r = u256_select(u256_bit(exp, bit), prod, r);
    }
    return r;
}

fn mont_inv(f: const Mont256&, a: U256) -> U256 {
    let e0, b0 = sub_borrow_u64(f.m.v[0], 2, 0);
    let e1, b1 = sub_borrow_u64(f.m.v[1], 0, b0);
    let e2, b2 = sub_borrow_u64(f.m.v[2], 0, b1);
    let e3, _ = sub_borrow_u64(f.m.v[3], 0, b2);
    return mont_pow(f, a, U256 { v: [e0, e1, e2, e3] });
}

fn p256_prime_field() -> Mont256 {
    // p = 2^256 - 2^224 + 2^192 + 2^96 - 1
    // R mod p = [0x0000000000000001, 0xffffffff00000000, 0xffffffffffffffff, 0x00000000fffffffe]
    // R^2 mod p = [0x0000000000000003, 0xfffffffbffffffff, 0xfffffffffffffffe, 0x00000004fffffffd]
    return Mont256 {
        m:   U256 { v: [0xffffffffffffffff, 0x00000000ffffffff, 0x0000000000000000, 0xffffffff00000001] },
        n0:  1,
        one: U256 { v: [0x0000000000000001, 0xffffffff00000000, 0xffffffffffffffff, 0x00000000fffffffe] },
        r2:  U256 { v: [0x0000000000000003, 0xfffffffbffffffff, 0xfffffffffffffffe, 0x00000004fffffffd] },
    };
}

fn p256_order_field() -> Mont256 {
    // n = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551
    // -n[0]^{-1} mod 2^64 = 0xccd1c8aaee00bc4f
    // R mod n = [0x0c46353d039cdaaf, 0x4319055258e8617b, 0x0000000000000000, 0x00000000ffffffff]
    // R^2 mod n = [0x83244c95be79eea2, 0x4699799c49bd6fa6, 0x2845b2392b6bec59, 0x66e12d94f3d95620]
    return Mont256 {
        m:   U256 { v: [0xf3b9cac2fc632551, 0xbce6faada7179e84, 0xffffffffffffffff, 0xffffffff00000000] },
        n0:  0xccd1c8aaee00bc4f,
        one: U256 { v: [0x0c46353d039cdaaf, 0x4319055258e8617b, 0x0000000000000000, 0x00000000ffffffff] },
        r2:  U256 { v: [0x83244c95be79eea2, 0x4699799c49bd6fa6, 0x2845b2392b6bec59, 0x66e12d94f3d95620] },
    };
}

fn p256_base(f: const Mont256&) -> P256Point {
    let gx = u256_load_be("\x6b\x17\xd1\xf2\xe1\x2c\x42\x47\xf8\xbc\xe6\xe5\x63\xa4\x40\xf2\x77\x03\x7d\x81\x2d\xeb\x33\xa0\xf4\xa1\x39\x45\xd8\x98\xc2\x96");
    let gy = u256_load_be("\x4f\xe3\x42\xe2\xfe\x1a\x7f\x9b\x8e\xe7\xeb\x4a\x7c\x0f\x9e\x16\x2b\xce\x33\x57\x6b\x31\x5e\xce\xcb\xb6\x40\x68\x37\xbf\x51\xf5");
    return P256Point { x: mont_enter(f, gx), y: mont_enter(f, gy), z: f.one };
}

fn p256_b_mont(f: const Mont256&) -> U256 {
    return mont_enter(f, u256_load_be("\x5a\xc6\x35\xd8\xaa\x3a\x93\xe7\xb3\xeb\xbd\x55\x76\x98\x86\xbc\x65\x1d\x06\xb0\xcc\x53\xb0\xf6\x3b\xce\x3c\x3e\x27\xd2\x60\x4b"));
}

fn p256_inf(f: const Mont256&) -> P256Point {
    return P256Point { x: u256_zero(), y: f.one, z: u256_zero() };
}

fn p256_select_point(cond: u64, a: P256Point, b: P256Point) -> P256Point {
    return P256Point {
        x: u256_select(cond, a.x, b.x),
        y: u256_select(cond, a.y, b.y),
        z: u256_select(cond, a.z, b.z),
    };
}

fn p256_twice(f: const Mont256&, a: U256) -> U256 { return mont_add(f, a, a); }

// Renes-Costello-Batina (2015, Algorithm 6) complete projective doubling for a = -3.
// Exception-free and branchless for all inputs including infinity (0 : 1 : 0).
fn p256_double_complete(f: const Mont256&, b_m: U256, p: P256Point) -> P256Point {
    var t0 = mont_sq(f, p.x);
    let t1 = mont_sq(f, p.y);
    var t2 = mont_sq(f, p.z);
    var t3 = mont_mul(f, p.x, p.y);
    t3 = mont_add(f, t3, t3);
    var z3 = mont_mul(f, p.x, p.z);
    z3 = mont_add(f, z3, z3);
    var y3 = mont_mul(f, b_m, t2);
    y3 = mont_sub(f, y3, z3);
    var x3 = mont_add(f, y3, y3);
    y3 = mont_add(f, x3, y3);
    x3 = mont_sub(f, t1, y3);
    y3 = mont_add(f, t1, y3);
    y3 = mont_mul(f, x3, y3);
    x3 = mont_mul(f, x3, t3);
    t3 = mont_add(f, t2, t2);
    t2 = mont_add(f, t2, t3);
    z3 = mont_mul(f, b_m, z3);
    z3 = mont_sub(f, z3, t2);
    z3 = mont_sub(f, z3, t0);
    t3 = mont_add(f, z3, z3);
    z3 = mont_add(f, z3, t3);
    t3 = mont_add(f, t0, t0);
    t0 = mont_add(f, t3, t0);
    t0 = mont_sub(f, t0, t2);
    t0 = mont_mul(f, t0, z3);
    y3 = mont_add(f, y3, t0);
    t0 = mont_mul(f, p.y, p.z);
    t0 = mont_add(f, t0, t0);
    z3 = mont_mul(f, t0, z3);
    x3 = mont_sub(f, x3, z3);
    z3 = mont_mul(f, t0, t1);
    z3 = mont_add(f, z3, z3);
    z3 = mont_add(f, z3, z3);
    return P256Point { x: x3, y: y3, z: z3 };
}

// Renes-Costello-Batina (2015, Algorithm 4) complete projective addition for a = -3.
// Exception-free and branchless for P=O, Q=O, P=Q, P=-Q, and general P+Q.
fn p256_add_complete(f: const Mont256&, b_m: U256, p: P256Point, q: P256Point) -> P256Point {
    var t0 = mont_mul(f, p.x, q.x);
    var t1 = mont_mul(f, p.y, q.y);
    var t2 = mont_mul(f, p.z, q.z);
    var t3 = mont_add(f, p.x, p.y);
    var t4 = mont_add(f, q.x, q.y);
    t3 = mont_mul(f, t3, t4);
    t4 = mont_add(f, t0, t1);
    t3 = mont_sub(f, t3, t4);
    t4 = mont_add(f, p.y, p.z);
    var x3 = mont_add(f, q.y, q.z);
    t4 = mont_mul(f, t4, x3);
    x3 = mont_add(f, t1, t2);
    t4 = mont_sub(f, t4, x3);
    x3 = mont_add(f, p.x, p.z);
    var y3 = mont_add(f, q.x, q.z);
    x3 = mont_mul(f, x3, y3);
    y3 = mont_add(f, t0, t2);
    y3 = mont_sub(f, x3, y3);
    var z3 = mont_mul(f, b_m, t2);
    x3 = mont_sub(f, y3, z3);
    z3 = mont_add(f, x3, x3);
    x3 = mont_add(f, x3, z3);
    z3 = mont_sub(f, t1, x3);
    x3 = mont_add(f, t1, x3);
    y3 = mont_mul(f, b_m, y3);
    t1 = mont_add(f, t2, t2);
    t2 = mont_add(f, t1, t2);
    y3 = mont_sub(f, y3, t2);
    y3 = mont_sub(f, y3, t0);
    t1 = mont_add(f, y3, y3);
    y3 = mont_add(f, t1, y3);
    t1 = mont_add(f, t0, t0);
    t0 = mont_add(f, t1, t0);
    t0 = mont_sub(f, t0, t2);
    t1 = mont_mul(f, t4, y3);
    t2 = mont_mul(f, t0, y3);
    y3 = mont_mul(f, x3, z3);
    y3 = mont_add(f, y3, t2);
    x3 = mont_mul(f, t3, x3);
    x3 = mont_sub(f, x3, t1);
    z3 = mont_mul(f, t4, z3);
    t1 = mont_mul(f, t3, t0);
    z3 = mont_add(f, z3, t1);
    return P256Point { x: x3, y: y3, z: z3 };
}

// Renes-Costello-Batina (2015, Algorithm 5) complete mixed addition (q.z == 1, q != O).
fn p256_add_mixed_complete(f: const Mont256&, b_m: U256, p: P256Point, q: P256Point) -> P256Point {
    var t0 = mont_mul(f, p.x, q.x);
    var t1 = mont_mul(f, p.y, q.y);
    var t3 = mont_add(f, q.x, q.y);
    var t4 = mont_add(f, p.x, p.y);
    t3 = mont_mul(f, t3, t4);
    t4 = mont_add(f, t0, t1);
    t3 = mont_sub(f, t3, t4);
    t4 = mont_mul(f, q.y, p.z);
    t4 = mont_add(f, t4, p.y);
    var y3 = mont_mul(f, q.x, p.z);
    y3 = mont_add(f, y3, p.x);
    var z3 = mont_mul(f, b_m, p.z);
    var x3 = mont_sub(f, y3, z3);
    z3 = mont_add(f, x3, x3);
    x3 = mont_add(f, x3, z3);
    z3 = mont_sub(f, t1, x3);
    x3 = mont_add(f, t1, x3);
    y3 = mont_mul(f, b_m, y3);
    t1 = mont_add(f, p.z, p.z);
    var t2 = mont_add(f, t1, p.z);
    y3 = mont_sub(f, y3, t2);
    y3 = mont_sub(f, y3, t0);
    t1 = mont_add(f, y3, y3);
    y3 = mont_add(f, t1, y3);
    t1 = mont_add(f, t0, t0);
    t0 = mont_add(f, t1, t0);
    t0 = mont_sub(f, t0, t2);
    t1 = mont_mul(f, t4, y3);
    t2 = mont_mul(f, t0, y3);
    y3 = mont_mul(f, x3, z3);
    y3 = mont_add(f, y3, t2);
    x3 = mont_mul(f, t3, x3);
    x3 = mont_sub(f, x3, t1);
    z3 = mont_mul(f, t4, z3);
    t1 = mont_mul(f, t3, t0);
    z3 = mont_add(f, z3, t1);
    return P256Point { x: x3, y: y3, z: z3 };
}

// Constant-time 4-bit fixed-window scalar multiplication scalar * G.
// Zero secret-dependent branches or secret-indexed memory accesses.
fn p256_scalar_base(f: const Mont256&, scalar: U256) -> P256Point {
    let b_m = p256_b_mont(f);
    let g = p256_base(f);
    var tbl: P256Point[16] = [P256Point { .. }; 16];
    tbl[0] = p256_inf(f);
    tbl[1] = g;
    for i in 2..16 {
        tbl[i] = p256_add_mixed_complete(f, b_m, tbl[i - 1], g);
    }
    var p = p256_inf(f);
    for w in 64 {
        let shift = (63 - w) * 4;
        let nib = (scalar.v[shift / 64] >> ((shift % 64) as u64)) & 15;
        p = p256_double_complete(f, b_m, p);
        p = p256_double_complete(f, b_m, p);
        p = p256_double_complete(f, b_m, p);
        p = p256_double_complete(f, b_m, p);
        var chosen = tbl[0];
        for idx in 1..16 {
            chosen = p256_select_point(u64_eq_ct(nib, idx as u64), tbl[idx], chosen);
        }
        p = p256_add_complete(f, b_m, p, chosen);
    }
    return p;
}

fn p256_parse_pubkey(f: const Mont256&, encoded: const u8[:], out: P256Point&) -> bool {
    if encoded.len == 65 && encoded[0] == 4 {
        let x = u256_load_be(encoded[1..33]);
        let y = u256_load_be(encoded[33..65]);
        if u256_cmp(x, f.m) >= 0 || u256_cmp(y, f.m) >= 0 { return false; }
        let a = mont_enter(f, x);
        let b = mont_enter(f, y);
        let coef = p256_b_mont(f);
        let cube = mont_mul(f, mont_sq(f, a), a);
        let rhs = mont_add(f, mont_sub(f, cube, mont_add(f, p256_twice(f, a), a)), coef);
        if u256_cmp(mont_sq(f, b), rhs) != 0 { return false; }
        out = P256Point { x: a, y: b, z: f.one };
        return true;
    }
    if encoded.len == 33 && (encoded[0] == 2 || encoded[0] == 3) {
        let x = u256_load_be(encoded[1..33]);
        if u256_cmp(x, f.m) >= 0 { return false; }
        let a = mont_enter(f, x);
        let coef = p256_b_mont(f);
        let cube = mont_mul(f, mont_sq(f, a), a);
        let rhs = mont_add(f, mont_sub(f, cube, mont_add(f, p256_twice(f, a), a)), coef);
        // p ≡ 3 (mod 4): sqrt(rhs) = rhs^((p+1)/4) mod p
        let sqrt_exp = U256 { v: [0x0000000000000000, 0x0000000040000000, 0x4000000000000000, 0x3fffffffc0000000] };
        var b = mont_pow(f, rhs, sqrt_exp);
        if u256_cmp(mont_sq(f, b), rhs) != 0 { return false; }
        let y_std = mont_leave(f, b);
        if ((y_std.v[0] & 1) as u8) != (encoded[0] & 1) { b = mont_sub(f, u256_zero(), b); }
        out = P256Point { x: a, y: b, z: f.one };
        return true;
    }
    return false;
}

// Constant-time reduction of 256-bit x modulo P-256 order n (0 <= x < 2*n).
fn p256_reduce_order(n: const Mont256&, x: U256) -> U256 {
    let d0, b0 = sub_borrow_u64(x.v[0], n.m.v[0], 0);
    let d1, b1 = sub_borrow_u64(x.v[1], n.m.v[1], b0);
    let d2, b2 = sub_borrow_u64(x.v[2], n.m.v[2], b1);
    let d3, b3 = sub_borrow_u64(x.v[3], n.m.v[3], b2);
    return u256_select(b3, x, U256 { v: [d0, d1, d2, d3] });
}

fn p256_verify_rs(pub65: const u8[:], message: const u8[:], r: U256, s: U256) -> bool {
    let f = p256_prime_field();
    var q = P256Point { .. };
    if !p256_parse_pubkey(f, pub65, q) { return false; }
    let n = p256_order_field();
    if u256_is_zero(r) || u256_is_zero(s) || u256_cmp(r, n.m) >= 0 || u256_cmp(s, n.m) >= 0 { return false; }
    let digest = sha256(message);
    let z = p256_reduce_order(n, u256_load_be(digest[..]));
    let w = mont_inv(n, mont_enter(n, s));
    let u1 = mont_mul(n, w, z);
    let u2 = mont_mul(n, w, r);
    let b_m = p256_b_mont(f);
    let g = p256_base(f);
    var sum = p256_inf(f);
    for i in 256 {
        let bit = 255 - i;
        sum = p256_double_complete(f, b_m, sum);
        if u256_bit(u1, bit) != 0 { sum = p256_add_mixed_complete(f, b_m, sum, g); }
        if u256_bit(u2, bit) != 0 { sum = p256_add_mixed_complete(f, b_m, sum, q); }
    }
    if u256_is_zero(sum.z) { return false; }
    let x = mont_leave(f, mont_mul(f, sum.x, mont_inv(f, sum.z)));
    let xr = p256_reduce_order(n, x);
    return u256_cmp(xr, r) == 0;
}

fn p256_der_read_int(s: const u8[:], p: i64&, out: U256&) -> bool {
    if s.len - p < 3 || s[p] != 2 { return false; }
    let size = s[p + 1] as i64;
    p += 2;
    if size < 1 || size > 33 || size > s.len - p || s[p] >= 128 { return false; }
    let end = p + size;
    if s[p] == 0 && size > 1 {
        if s[p + 1] < 128 { return false; }
        p += 1;
    }
    if end - p > 32 { return false; }
    out = u256_load_be(s[p..end]);
    p = end;
    return true;
}

fn p256_verify_der(pub65: const u8[:], message: const u8[:], sig_der: const u8[:]) -> bool {
    if sig_der.len < 8 || sig_der.len > 72 || sig_der[0] != 48 || sig_der[1] != sig_der.len - 2 {
        return false;
    }
    var p: i64 = 2;
    var r = u256_zero();
    var s = u256_zero();
    if !p256_der_read_int(sig_der, p, r) || !p256_der_read_int(sig_der, p, s) || p != sig_der.len {
        return false;
    }
    return p256_verify_rs(pub65, message, r, s);
}

fn p256_verify_raw(pub65: const u8[:], message: const u8[:], sig64: const u8[:]) -> bool {
    if sig64.len != 64 { return false; }
    return p256_verify_rs(pub65, message, u256_load_be(sig64[..32]), u256_load_be(sig64[32..64]));
}

fn p256_der_write_int(bytes: const u8[:], out: u8[>..]&) {
    var first: i64 = 0;
    while first + 1 < bytes.len && bytes[first] == 0 { first += 1; }
    let padded = bytes[first] >= 128;
    out.push(2);
    out.push((bytes.len - first + (if padded { 1 } else { 0 })) as! u8);
    if padded { out.push(0); }
    out.append(bytes[first..]);
}

// RFC 6979 §3.2(h) deterministic candidate loop (factored for direct retry-path testing).
fn p256_rfc6979_sign(f: const Mont256&, n: const Mont256&, d: U256, z: U256,
                     k_in: const u8[:], v_in: const u8[:], input_in: const u8[:],
                     out: u8[>..]&) -> bool {
    let half_n = U256 { v: [0x79dce5617e3192a8, 0xde737d56d38bcf42, 0x7fffffffffffffff, 0x7fffffff80000000] };
    var k:     u8[32] = [0; 32];
    var v:     u8[32] = [0; 32];
    var input: u8[97] = [0; 97];
    for i in 32 { k[i] = k_in[i]; v[i] = v_in[i]; }
    for i in 97 { input[i] = input_in[i]; }
    var ok = false;
    for _ in 16 {
        v = hmac_sha256(k[..], v[..]);
        var nonce = u256_load_be(v[..]);
        if !u256_is_zero(nonce) && u256_cmp(nonce, n.m) < 0 {
            let p = p256_scalar_base(f, nonce);
            let x = mont_leave(f, mont_mul(f, p.x, mont_inv(f, p.z)));
            let r = p256_reduce_order(n, x);
            var rd = mont_mul(n, mont_enter(n, r), d);
            let s_raw = mont_mul(n, mont_inv(n, mont_enter(n, nonce)), mont_add(n, z, rd));
            nonce = u256_zero();
            rd = u256_zero();
            // Enforce canonical low-S (s <= n/2) in constant time to prevent malleability.
            let neg_s = mont_sub(n, u256_zero(), s_raw);
            let s = u256_select(u256_lt_ct(half_n, s_raw), neg_s, s_raw);
            if !u256_is_zero(r) && !u256_is_zero(s) {
                var rbytes: u8[32] = [0; 32];
                var sbytes: u8[32] = [0; 32];
                u256_store_be(r, rbytes[..]);
                u256_store_be(s, sbytes[..]);
                var body: u8[>..] = [];
                p256_der_write_int(rbytes[..], body);
                p256_der_write_int(sbytes[..], body);
                out.push(48);
                out.push(body.len as! u8);
                out.append(body[..]);
                secure_zero(rbytes[..]);
                secure_zero(sbytes[..]);
                ok = true;
                break;
            }
        }
        for i in 32 { input[i] = v[i]; }
        input[32] = 0;
        k = hmac_sha256(k[..], input[..33]);
        v = hmac_sha256(k[..], v[..]);
    }
    secure_zero(input[..]);
    secure_zero(v[..]);
    secure_zero(k[..]);
    return ok;
}

// RFC 6979 deterministic ECDSA P-256 signing (DER-encoded canonical low-S signature).
fn p256_sign_der(secret: const u8[:], pub65: const u8[:], message: const u8[:], out: u8[>..]&) -> bool {
    if secret.len != 32 || pub65.len != 65 { return false; }
    let n = p256_order_field();
    let d = u256_load_be(secret);
    if u256_is_zero(d) || u256_cmp(d, n.m) >= 0 { return false; }
    let f = p256_prime_field();
    var q = P256Point { .. };
    if !p256_parse_pubkey(f, pub65, q) { return false; }

    let digest = sha256(message);
    let z = p256_reduce_order(n, u256_load_be(digest[..]));
    var input: u8[97] = [0; 97];
    u256_store_be(z, input[65..97]);
    var v: u8[32] = [1; 32];
    var k: u8[32] = [0; 32];
    for i in 32 { input[33 + i] = secret[i]; }
    for step in 2 {
        for i in 32 { input[i] = v[i]; }
        input[32] = step as! u8;
        k = hmac_sha256(k[..], input[..]);
        v = hmac_sha256(k[..], v[..]);
    }
    let ok = p256_rfc6979_sign(f, n, d, z, k[..], v[..], input[..], out);
    secure_zero(input[..]);
    secure_zero(v[..]);
    secure_zero(k[..]);
    return ok;
}

// Constant-time 4-bit fixed-window scalar multiplication scalar * base_pt (arbitrary point).
fn p256_scalar_mul(f: const Mont256&, base_pt: P256Point, scalar: U256) -> P256Point {
    let b_m = p256_b_mont(f);
    var tbl: P256Point[16] = [P256Point { .. }; 16];
    tbl[0] = p256_inf(f);
    tbl[1] = base_pt;
    for i in 2..16 {
        tbl[i] = p256_add_mixed_complete(f, b_m, tbl[i - 1], base_pt);
    }
    var p = p256_inf(f);
    for w in 64 {
        let shift = (63 - w) * 4;
        let nib = (scalar.v[shift / 64] >> ((shift % 64) as u64)) & 15;
        p = p256_double_complete(f, b_m, p);
        p = p256_double_complete(f, b_m, p);
        p = p256_double_complete(f, b_m, p);
        p = p256_double_complete(f, b_m, p);
        var chosen = tbl[0];
        for idx in 1..16 {
            chosen = p256_select_point(u64_eq_ct(nib, idx as u64), tbl[idx], chosen);
        }
        p = p256_add_complete(f, b_m, p, chosen);
    }
    return p;
}

// Constant-time NIST P-256 ECDH (RFC 8446 §7.4.2): returns 32-byte x-coordinate of secret * peer_pub65.
fn p256_ecdh(secret: const u8[:], peer_pub65: const u8[:], out32: u8[:]) -> bool {
    if secret.len != 32 || peer_pub65.len != 65 || out32.len != 32 { return false; }
    let d = u256_load_be(secret);
    let n = p256_order_field();
    if u256_is_zero(d) || u256_cmp(d, n.m) >= 0 { return false; }
    let f = p256_prime_field();
    var peer = P256Point { .. };
    if !p256_parse_pubkey(f, peer_pub65, peer) { return false; }
    let shared = p256_scalar_mul(f, peer, d);
    if u256_is_zero(shared.z) { return false; }
    let inv = mont_inv(f, shared.z);
    let x = mont_leave(f, mont_mul(f, shared.x, inv));
    u256_store_be(x, out32);
    return true;
}

fn p256_public_from_secret(secret: const u8[:], out65: u8[:]) -> bool {
    if secret.len != 32 || out65.len != 65 { return false; }
    let d = u256_load_be(secret);
    let n = p256_order_field();
    if u256_is_zero(d) || u256_cmp(d, n.m) >= 0 { return false; }
    let f = p256_prime_field();
    let p = p256_scalar_base(f, d);
    if u256_is_zero(p.z) { return false; }
    let inv = mont_inv(f, p.z);
    let x = mont_leave(f, mont_mul(f, p.x, inv));
    let y = mont_leave(f, mont_mul(f, p.y, inv));
    out65[0] = 4;
    u256_store_be(x, out65[1..33]);
    u256_store_be(y, out65[33..65]);
    return true;
}

// RFC 5915 SEC1 ECPrivateKey (121 bytes, namedCurve secp256r1 + uncompressed publicKey).
fn p256_encode_sec1(secret: const u8[:], out121: u8[:]) -> bool {
    if secret.len != 32 || out121.len != 121 { return false; }
    var pub65: u8[65] = [0; 65];
    if !p256_public_from_secret(secret, pub65[..]) { return false; }
    let prefix = "\x30\x77\x02\x01\x01\x04\x20";
    let curve = "\xa0\x0a\x06\x08\x2a\x86\x48\xce\x3d\x03\x01\x07\xa1\x44\x03\x42\x00";
    for i in 7 { out121[i] = prefix[i]; }
    for i in 32 { out121[7 + i] = secret[i]; }
    for i in 17 { out121[39 + i] = curve[i]; }
    for i in 65 { out121[56 + i] = pub65[i]; }
    secure_zero(pub65[..]);
    return true;
}

// FIPS 186-5 Appendix A.2.2 constant-time P-256 key generation using 384 random bits
// reduced modulo (n - 1) and shifted by +1 into [1, n - 1] (bias < 2^-128, no rejection loop).
fn p256_keygen_sec1(out121: u8[:]) -> bool {
    if out121.len != 121 { return false; }
    var raw: u8[48] = [0; 48];
    if !random_bytes(raw[..]) { return false; }
    let m0: u64 = 0xf3b9cac2fc632550; // n - 1
    let m1: u64 = 0xbce6faada7179e84;
    let m2: u64 = 0xffffffffffffffff;
    let m3: u64 = 0xffffffff00000000;
    var r0: u64 = 0;
    var r1: u64 = 0;
    var r2: u64 = 0;
    var r3: u64 = 0;
    for bi in 48 {
        let bv = raw[bi] as u64;
        for j in 8 {
            let bit = (bv >> ((7 - j) as u64)) & 1;
            let c0 = r0 >> 63; let n0 = (r0 << 1) | bit;
            let c1 = r1 >> 63; let n1 = (r1 << 1) | c0;
            let c2 = r2 >> 63; let n2 = (r2 << 1) | c1;
            let c3 = r3 >> 63; let n3 = (r3 << 1) | c2;
            let d0, bw0 = sub_borrow_u64(n0, m0, 0);
            let d1, bw1 = sub_borrow_u64(n1, m1, bw0);
            let d2, bw2 = sub_borrow_u64(n2, m2, bw1);
            let d3, bw3 = sub_borrow_u64(n3, m3, bw2);
            let take_d = c3 | (1 - bw3);
            r0 = ct_select_u64(take_d, d0, n0);
            r1 = ct_select_u64(take_d, d1, n1);
            r2 = ct_select_u64(take_d, d2, n2);
            r3 = ct_select_u64(take_d, d3, n3);
        }
    }
    let s0, a0 = add_carry_u64(r0, 1, 0);
    let s1, a1 = add_carry_u64(r1, 0, a0);
    let s2, a2 = add_carry_u64(r2, 0, a1);
    let s3, _ = add_carry_u64(r3, 0, a2);
    var cand: u8[32] = [0; 32];
    u256_store_be(U256 { v: [s0, s1, s2, s3] }, cand[..]);
    let ok = p256_encode_sec1(cand[..], out121);
    secure_zero(raw[..]);
    secure_zero(cand[..]);
    return ok;
}

// ============================================================================
// SHA-512 (FIPS 180-4) & HMAC-SHA512 (RFC 2104 / RFC 4231)
// ============================================================================

const SHA512_K: u64[80] = [
    0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc,
    0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118,
    0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2,
    0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694,
    0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65,
    0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
    0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4,
    0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70,
    0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df,
    0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b,
    0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30,
    0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
    0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8,
    0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3,
    0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec,
    0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b,
    0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178,
    0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
    0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c,
    0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817,
];

struct Sha512 {
    h: u64[8] = [
        0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
        0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
    ],
    buf:      u8[128] = [0; 128],
    buf_len:  i64     = 0,
    total_lo: u64     = 0,
    total_hi: u64     = 0,
}

fn sha512_init() -> Sha512 { return Sha512 { .. }; }

fn sha512_block(st: Sha512&, blk: const u8[:]) {
    var w: u64[80] = [0; 80];
    for i in 16 {
        let j = i * 8;
        w[i] = ((blk[j] as u64) << 56) | ((blk[j + 1] as u64) << 48) |
               ((blk[j + 2] as u64) << 40) | ((blk[j + 3] as u64) << 32) |
               ((blk[j + 4] as u64) << 24) | ((blk[j + 5] as u64) << 16) |
               ((blk[j + 6] as u64) << 8) | blk[j + 7];
    }
    for i in 16..80 {
        let s0 = rotr(w[i - 15], 1) ^ rotr(w[i - 15], 8) ^ (w[i - 15] >> 7);
        let s1 = rotr(w[i - 2], 19) ^ rotr(w[i - 2], 61) ^ (w[i - 2] >> 6);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    var a = st.h[0];
    var b = st.h[1];
    var c = st.h[2];
    var d = st.h[3];
    var e = st.h[4];
    var f = st.h[5];
    var g = st.h[6];
    var h = st.h[7];
    for i in 80 {
        let s1 = rotr(e, 14) ^ rotr(e, 18) ^ rotr(e, 41);
        let ch = (e & f) ^ ((~e) & g);
        let t1 = h + s1 + ch + SHA512_K[i] + w[i];
        let s0 = rotr(a, 28) ^ rotr(a, 34) ^ rotr(a, 39);
        let maj = (a & b) ^ (a & c) ^ (b & c);
        let t2 = s0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    st.h[0] += a; st.h[1] += b; st.h[2] += c; st.h[3] += d;
    st.h[4] += e; st.h[5] += f; st.h[6] += g; st.h[7] += h;
}

fn sha512_update(st: Sha512&, data: const u8[:]) {
    let add_lo = (data.len as! u64) << 3;
    let add_hi = (data.len as! u64) >> 61;
    let new_lo, carry = add_carry_u64(st.total_lo, add_lo, 0);
    st.total_lo = new_lo;
    st.total_hi += add_hi + carry;
    var pos: i64 = 0;
    if st.buf_len > 0 {
        let need = 128 - st.buf_len;
        let take = if data.len < need { data.len } else { need };
        for i in take { st.buf[st.buf_len + i] = data[i]; }
        st.buf_len += take;
        pos += take;
        if st.buf_len == 128 {
            sha512_block(st, st.buf[..]);
            st.buf_len = 0;
        }
    }
    while pos + 128 <= data.len {
        sha512_block(st, data[pos..pos + 128]);
        pos += 128;
    }
    while pos < data.len {
        st.buf[st.buf_len] = data[pos];
        st.buf_len += 1;
        pos += 1;
    }
}

fn sha512_final(st: Sha512&) -> u8[64] {
    st.buf[st.buf_len] = 0x80;
    st.buf_len += 1;
    if st.buf_len > 112 {
        while st.buf_len < 128 { st.buf[st.buf_len] = 0; st.buf_len += 1; }
        sha512_block(st, st.buf[..]);
        st.buf_len = 0;
    }
    while st.buf_len < 112 { st.buf[st.buf_len] = 0; st.buf_len += 1; }
    for i in 8 {
        st.buf[112 + i] = ((st.total_hi >> (((7 - i) * 8) as u64)) & 0xff) as! u8;
        st.buf[120 + i] = ((st.total_lo >> (((7 - i) * 8) as u64)) & 0xff) as! u8;
    }
    sha512_block(st, st.buf[..]);
    var out: u8[64] = [0; 64];
    for i in 8 {
        let v = st.h[i];
        for b in 8 {
            out[i * 8 + b] = ((v >> (((7 - b) * 8) as u64)) & 0xff) as! u8;
        }
    }
    return out;
}

fn sha512(data: const u8[:]) -> u8[64] {
    var st = sha512_init();
    sha512_update(st, data);
    return sha512_final(st);
}

fn sha512_hex(data: const u8[:], out: u8[>..]&) {
    let dig = sha512(data);
    hex::encode(out, dig[..]);
}

fn hmac_sha512(key: const u8[:], data: const u8[:]) -> u8[64] {
    var kblock: u8[128] = [0; 128];
    if key.len > 128 {
        var kh = sha512(key);
        for i in 64 { kblock[i] = kh[i]; }
        secure_zero(kh[..]);
    } else {
        for i in key.len { kblock[i] = key[i]; }
    }
    var inner: u8[128] = [0x36; 128];
    var outer: u8[128] = [0x5c; 128];
    for i in 128 {
        inner[i] ^= kblock[i];
        outer[i] ^= kblock[i];
    }
    var st1 = sha512_init();
    sha512_update(st1, inner[..]);
    sha512_update(st1, data);
    var mid = sha512_final(st1);

    var st2 = sha512_init();
    sha512_update(st2, outer[..]);
    sha512_update(st2, mid[..]);
    let tag = sha512_final(st2);

    secure_zero(st1.buf[..]);
    secure_zero(st2.buf[..]);
    secure_zero(mid[..]);
    secure_zero(kblock[..]);
    secure_zero(inner[..]);
    secure_zero(outer[..]);
    return tag;
}

// ============================================================================
// PBKDF2-HMAC-SHA256 (RFC 2898 / RFC 8018 / NIST SP 800-132)
// ============================================================================

// Derives `dk_len` bytes from `password` and `salt` with `iterations >= 1`, appending to `out`.
fn pbkdf2_hmac_sha256(password: const u8[:], salt: const u8[:], iterations: i64, dk_len: i64, out: u8[>..]&) -> bool {
    if iterations < 1 || dk_len < 0 { return false; }
    if dk_len == 0 { return true; }
    let blocks = (dk_len + 31) / 32;
    let start = out.len;
    var salt_blk: u8[>..] = [];
    salt_blk.append(salt);
    salt_blk.resize(salt.len + 4, 0);
    for bi in 1..(blocks + 1) {
        let be = bi as! u32;
        salt_blk[salt.len] = ((be >> 24) & 0xff) as! u8;
        salt_blk[salt.len + 1] = ((be >> 16) & 0xff) as! u8;
        salt_blk[salt.len + 2] = ((be >> 8) & 0xff) as! u8;
        salt_blk[salt.len + 3] = (be & 0xff) as! u8;
        var u = hmac_sha256(password, salt_blk[..]);
        var t = u;
        for iter in 1..iterations {
            u = hmac_sha256(password, u[..]);
            for j in 32 { t[j] ^= u[j]; }
        }
        let rem = dk_len - (out.len - start);
        let take = if rem < 32 { rem } else { 32 };
        out.append(t[..take]);
        secure_zero(u[..]);
        secure_zero(t[..]);
    }
    return true;
}
