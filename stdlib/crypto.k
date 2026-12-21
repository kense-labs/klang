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

// ============================================================================
// SHA-256 (FIPS 180-4)
// ============================================================================

extern fn sha256_blocks_raw(state32: u8[:], data: const u8[:]) = "k_crypto_sha256_blocks";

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
        let kh = sha256(key);
        for i in 32 { kblock[i] = kh[i]; }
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
    let mid = sha256_final(st1);

    var st2 = sha256_init();
    sha256_update(st2, outer[..]);
    sha256_update(st2, mid[..]);
    let tag = sha256_final(st2);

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
    secure_zero(prev[..]);
    return true;
}

// RFC 8446 §7.1 TLS 1.3 HKDF-Expand-Label (up to 32 bytes).
fn hkdf_expand_label(secret: const u8[:], label: const u8[:], context: const u8[:], length: i64) -> u8[32] {
    assert(length >= 0 && length <= 32 && label.len <= 249 && context.len <= 255);
    var info: u8[>..] = [];
    info.push(((length >> 8) & 0xff) as! u8);
    info.push((length & 0xff) as! u8);
    info.push((6 + label.len) as! u8);
    info.append("tls13 ");
    info.append(label);
    info.push(context.len as! u8);
    info.append(context);
    info.push(1);
    return hmac_sha256(secret, info[..]);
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
    }
    return out;
}

fn chacha20_xor(key: const u8[:], nonce: const u8[:], counter: u32, src: const u8[:], out: u8[>..]&) {
    assert(key.len == 32 && nonce.len == 12);
    let blocks = (src.len + 63) / 64;
    assert(counter + (blocks as u64) <= 4294967296);
    var ctr = counter;
    var pos: i64 = 0;
    while pos < src.len {
        let blk = chacha20_block(key, nonce, ctr);
        ctr += 1;
        let rem = src.len - pos;
        let take = if rem < 64 { rem } else { 64 };
        for i in take { out.push(src[pos + i] ^ blk[i]); }
        pos += take;
    }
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
    return poly1305_final(st);
}

fn chacha20_poly1305_seal(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                          plaintext: const u8[:], out: u8[>..]&) -> bool {
    // RFC 8439 §2.8: max plaintext = (2^32 - 1) * 64 bytes so counter never wraps to 0.
    if key.len != 32 || nonce.len != 12 || plaintext.len > 274877906880 { return false; }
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
    if ct_len > 274877906880 { return false; }
    let ct = ciphertext_and_tag[..ct_len];
    let want_tag = ciphertext_and_tag[ct_len..];
    let got_tag = chacha20_poly1305_tag(key, nonce, aad, ct);
    if !ct_eq(got_tag[..], want_tag) { return false; }
    chacha20_xor(key, nonce, 1, ct, out);
    return true;
}

// ============================================================================
// AES-128-GCM (FIPS 197 + NIST SP 800-38D)
// ============================================================================

let AES_SBOX: u8[256] = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
];

let AES_RCON: u8[10] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36];

fn aes_xtime(x: u8) -> u8 {
    let hi: u8 = x >> 7;
    let mask: u8 = (0 - (hi as u32)) as! u8;
    return (x << 1) ^ (0x1b & mask);
}

fn aes128_expand_key(key: const u8[:], rk: u8[:]) {
    assert(key.len >= 16 && rk.len >= 176);
    for i in 16 { rk[i] = key[i]; }
    for r in 10 {
        let prev = r * 16;
        let cur = (r + 1) * 16;
        rk[cur] = rk[prev] ^ AES_SBOX[rk[prev + 13]] ^ AES_RCON[r];
        rk[cur + 1] = rk[prev + 1] ^ AES_SBOX[rk[prev + 14]];
        rk[cur + 2] = rk[prev + 2] ^ AES_SBOX[rk[prev + 15]];
        rk[cur + 3] = rk[prev + 3] ^ AES_SBOX[rk[prev + 12]];
        for i in 4..16 {
            rk[cur + i] = rk[prev + i] ^ rk[cur + i - 4];
        }
    }
}

fn aes128_encrypt_block_rk(rk: const u8[:], src: const u8[:], dst: u8[:]) {
    assert(rk.len >= 176 && src.len >= 16 && dst.len >= 16);
    var s: u8[16] = [0; 16];
    for i in 16 { s[i] = src[i] ^ rk[i]; }
    for r in 1..10 {
        var t: u8[16] = [0; 16];
        // SubBytes + ShiftRows
        t[0] = AES_SBOX[s[0]];   t[1] = AES_SBOX[s[5]];   t[2] = AES_SBOX[s[10]];  t[3] = AES_SBOX[s[15]];
        t[4] = AES_SBOX[s[4]];   t[5] = AES_SBOX[s[9]];   t[6] = AES_SBOX[s[14]];  t[7] = AES_SBOX[s[3]];
        t[8] = AES_SBOX[s[8]];   t[9] = AES_SBOX[s[13]];  t[10] = AES_SBOX[s[2]];  t[11] = AES_SBOX[s[7]];
        t[12] = AES_SBOX[s[12]]; t[13] = AES_SBOX[s[1]];  t[14] = AES_SBOX[s[6]];  t[15] = AES_SBOX[s[11]];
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
    // Final round (SubBytes + ShiftRows + AddRoundKey)
    dst[0] = AES_SBOX[s[0]] ^ rk[160];   dst[1] = AES_SBOX[s[5]] ^ rk[161];
    dst[2] = AES_SBOX[s[10]] ^ rk[162];  dst[3] = AES_SBOX[s[15]] ^ rk[163];
    dst[4] = AES_SBOX[s[4]] ^ rk[164];   dst[5] = AES_SBOX[s[9]] ^ rk[165];
    dst[6] = AES_SBOX[s[14]] ^ rk[166];  dst[7] = AES_SBOX[s[3]] ^ rk[167];
    dst[8] = AES_SBOX[s[8]] ^ rk[168];   dst[9] = AES_SBOX[s[13]] ^ rk[169];
    dst[10] = AES_SBOX[s[2]] ^ rk[170];  dst[11] = AES_SBOX[s[7]] ^ rk[171];
    dst[12] = AES_SBOX[s[12]] ^ rk[172]; dst[13] = AES_SBOX[s[1]] ^ rk[173];
    dst[14] = AES_SBOX[s[6]] ^ rk[174];  dst[15] = AES_SBOX[s[11]] ^ rk[175];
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
    var ctr_blk: u8[16] = [0; 16];
    for i in 12 { ctr_blk[i] = nonce[i]; }
    var ctr: u32 = 2;
    var ks: u8[16] = [0; 16];
    var pos: i64 = 0;
    while pos < src.len {
        ctr_blk[12] = ((ctr >> 24) & 0xff) as! u8;
        ctr_blk[13] = ((ctr >> 16) & 0xff) as! u8;
        ctr_blk[14] = ((ctr >> 8) & 0xff) as! u8;
        ctr_blk[15] = (ctr & 0xff) as! u8;
        aes128_encrypt_block_rk(rk, ctr_blk[..], ks[..]);
        ctr += 1;
        let rem = src.len - pos;
        let take = if rem < 16 { rem } else { 16 };
        for i in take { out.push(src[pos + i] ^ ks[i]); }
        pos += take;
    }
    secure_zero(ks[..]);
}

fn aes128_gcm_tag(rk: const u8[:], nonce: const u8[:], aad: const u8[:], ct: const u8[:]) -> u8[16] {
    let zeros: u8[16] = [0; 16];
    var hblk: u8[16] = [0; 16];
    aes128_encrypt_block_rk(rk, zeros[..], hblk[..]);
    let h_hi = load_be64(hblk[..], 0);
    let h_lo = load_be64(hblk[..], 8);
    secure_zero(hblk[..]);

    var x_hi: u64 = 0;
    var x_lo: u64 = 0;
    ghash_update(x_hi, x_lo, h_hi, h_lo, aad);
    ghash_update(x_hi, x_lo, h_hi, h_lo, ct);
    x_hi ^= (aad.len as u64) * 8;
    x_lo ^= (ct.len as u64) * 8;
    ghash_mul(x_hi, x_lo, h_hi, h_lo);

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

fn aes128_gcm_seal(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                   plaintext: const u8[:], out: u8[>..]&) -> bool {
    // NIST SP 800-38D §5.2.1.1: plaintext <= (2^32 - 2)*16 bytes, AAD < 2^61 bytes.
    if key.len != 16 || nonce.len != 12 || plaintext.len > 68719476704 || aad.len >= 2305843009213693952 {
        return false;
    }
    var rk: u8[176] = [0; 176];
    aes128_expand_key(key, rk[..]);
    let start = out.len;
    aes128_gctr(rk[..], nonce, plaintext, out);
    let tag = aes128_gcm_tag(rk[..], nonce, aad, out[start..]);
    secure_zero(rk[..]);
    out.append(tag[..]);
    return true;
}

fn aes128_gcm_open(key: const u8[:], nonce: const u8[:], aad: const u8[:],
                   ciphertext_and_tag: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 16 || nonce.len != 12 || ciphertext_and_tag.len < 16 ||
       ciphertext_and_tag.len - 16 > 68719476704 || aad.len >= 2305843009213693952 {
        return false;
    }
    var rk: u8[176] = [0; 176];
    aes128_expand_key(key, rk[..]);
    let ct_len = ciphertext_and_tag.len - 16;
    let ct = ciphertext_and_tag[..ct_len];
    let want_tag = ciphertext_and_tag[ct_len..];
    let got_tag = aes128_gcm_tag(rk[..], nonce, aad, ct);
    if !ct_eq(got_tag[..], want_tag) {
        secure_zero(rk[..]);
        return false;
    }
    aes128_gctr(rk[..], nonce, ct, out);
    secure_zero(rk[..]);
    return true;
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

fn fe_sq(a: Fe25519) -> Fe25519 { return fe_mul(a, a); }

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

fn u256_zero() -> U256 { return U256 { v: [0, 0, 0, 0] }; }
fn u256_is_zero(a: U256) -> bool { return (a.v[0] | a.v[1] | a.v[2] | a.v[3]) == 0; }

fn u256_cmp(a: U256, b: U256) -> i64 {
    var i: i64 = 3;
    while i >= 0 {
        if a.v[i] != b.v[i] { return if a.v[i] < b.v[i] { -1 } else { 1 }; }
        i -= 1;
    }
    return 0;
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

fn p256_twice(f: const Mont256&, a: U256) -> U256 { return mont_add(f, a, a); }

// Jacobian doubling for a = -3.
fn p256_double(f: const Mont256&, p: P256Point) -> P256Point {
    if u256_is_zero(p.z) || u256_is_zero(p.y) { return P256Point { .. }; }
    let delta = mont_sq(f, p.z);
    let gamma = mont_sq(f, p.y);
    let beta = mont_mul(f, p.x, gamma);
    let factor = mont_mul(f, mont_sub(f, p.x, delta), mont_add(f, p.x, delta));
    let alpha = mont_add(f, p256_twice(f, factor), factor);
    let four = p256_twice(f, p256_twice(f, beta));
    let x = mont_sub(f, mont_sq(f, alpha), p256_twice(f, four));
    let z = p256_twice(f, mont_mul(f, p.y, p.z));
    let y = mont_sub(f, mont_mul(f, alpha, mont_sub(f, four, x)),
                     p256_twice(f, p256_twice(f, p256_twice(f, mont_sq(f, gamma)))));
    return P256Point { x: x, y: y, z: z };
}

// Mixed Jacobian + affine addition (q.z == 1).
fn p256_add_affine(f: const Mont256&, p: P256Point, q: P256Point) -> P256Point {
    if u256_is_zero(p.z) { return q; }
    let zz = mont_sq(f, p.z);
    let h = mont_sub(f, mont_mul(f, q.x, zz), p.x);
    let r = mont_sub(f, mont_mul(f, q.y, mont_mul(f, p.z, zz)), p.y);
    if u256_is_zero(h) {
        if u256_is_zero(r) { return p256_double(f, p); }
        return P256Point { .. };
    }
    let hh = mont_sq(f, h);
    let hhh = mont_mul(f, h, hh);
    let v = mont_mul(f, p.x, hh);
    let x = mont_sub(f, mont_sub(f, mont_sq(f, r), hhh), p256_twice(f, v));
    let y = mont_sub(f, mont_mul(f, r, mont_sub(f, v, x)), mont_mul(f, p.y, hhh));
    return P256Point { x: x, y: y, z: mont_mul(f, p.z, h) };
}

fn u256_is_zero_u64(a: U256) -> u64 {
    let nz = a.v[0] | a.v[1] | a.v[2] | a.v[3];
    return 1 - ((nz | (0 - nz)) >> 63);
}

fn p256_select_point(cond: u64, a: P256Point, b: P256Point) -> P256Point {
    return P256Point {
        x: u256_select(cond, a.x, b.x),
        y: u256_select(cond, a.y, b.y),
        z: u256_select(cond, a.z, b.z),
    };
}

// Branchless Jacobian doubling for a = -3 (constant-time, preserves z == 0 infinity).
fn p256_double_ct(f: const Mont256&, p: P256Point) -> P256Point {
    let delta = mont_sq(f, p.z);
    let gamma = mont_sq(f, p.y);
    let beta = mont_mul(f, p.x, gamma);
    let factor = mont_mul(f, mont_sub(f, p.x, delta), mont_add(f, p.x, delta));
    let alpha = mont_add(f, p256_twice(f, factor), factor);
    let four = p256_twice(f, p256_twice(f, beta));
    let x = mont_sub(f, mont_sq(f, alpha), p256_twice(f, four));
    let z = p256_twice(f, mont_mul(f, p.y, p.z));
    let y = mont_sub(f, mont_mul(f, alpha, mont_sub(f, four, x)),
                     p256_twice(f, p256_twice(f, p256_twice(f, mont_sq(f, gamma)))));
    return P256Point { x: x, y: y, z: z };
}

// Branchless mixed Jacobian + affine addition (q.z == 1, constant-time on all inputs).
fn p256_add_affine_ct(f: const Mont256&, p: P256Point, q: P256Point) -> P256Point {
    let zz = mont_sq(f, p.z);
    let h = mont_sub(f, mont_mul(f, q.x, zz), p.x);
    let r = mont_sub(f, mont_mul(f, q.y, mont_mul(f, p.z, zz)), p.y);
    let hh = mont_sq(f, h);
    let hhh = mont_mul(f, h, hh);
    let v = mont_mul(f, p.x, hh);
    let x = mont_sub(f, mont_sub(f, mont_sq(f, r), hhh), p256_twice(f, v));
    let y = mont_sub(f, mont_mul(f, r, mont_sub(f, v, x)), mont_mul(f, p.y, hhh));
    let normal = P256Point { x: x, y: y, z: mont_mul(f, p.z, h) };
    let dbl = p256_double_ct(f, p);
    let inf = P256Point { .. };
    let p_inf = u256_is_zero_u64(p.z);
    let h_zero = u256_is_zero_u64(h);
    let r_zero = u256_is_zero_u64(r);
    let deg = p256_select_point(r_zero, dbl, inf);
    let step1 = p256_select_point(h_zero, deg, normal);
    return p256_select_point(p_inf, q, step1);
}

// Constant-time scalar multiplication scalar * G (no secret-dependent early returns).
fn p256_scalar_base(f: const Mont256&, scalar: U256) -> P256Point {
    let g = p256_base(f);
    var p = P256Point { .. };
    for j in 256 {
        let bit = 255 - j;
        let take = u256_bit(scalar, bit);
        let doubled = p256_double_ct(f, p);
        let added = p256_add_affine_ct(f, doubled, g);
        p = p256_select_point(take, added, doubled);
    }
    return p;
}

fn p256_parse_pubkey(f: const Mont256&, encoded: const u8[:], out: P256Point&) -> bool {
    if encoded.len != 65 || encoded[0] != 4 { return false; }
    let x = u256_load_be(encoded[1..33]);
    let y = u256_load_be(encoded[33..65]);
    if u256_cmp(x, f.m) >= 0 || u256_cmp(y, f.m) >= 0 { return false; }
    let a = mont_enter(f, x);
    let b = mont_enter(f, y);
    let coef = mont_enter(f, u256_load_be("\x5a\xc6\x35\xd8\xaa\x3a\x93\xe7\xb3\xeb\xbd\x55\x76\x98\x86\xbc\x65\x1d\x06\xb0\xcc\x53\xb0\xf6\x3b\xce\x3c\x3e\x27\xd2\x60\x4b"));
    let cube = mont_mul(f, mont_sq(f, a), a);
    let rhs = mont_add(f, mont_sub(f, cube, mont_add(f, p256_twice(f, a), a)), coef);
    if u256_cmp(mont_sq(f, b), rhs) != 0 { return false; }
    out = P256Point { x: a, y: b, z: f.one };
    return true;
}

fn p256_reduce_order(n: const Mont256&, x: U256) -> U256 {
    if u256_cmp(x, n.m) >= 0 {
        let d0, b0 = sub_borrow_u64(x.v[0], n.m.v[0], 0);
        let d1, b1 = sub_borrow_u64(x.v[1], n.m.v[1], b0);
        let d2, b2 = sub_borrow_u64(x.v[2], n.m.v[2], b1);
        let d3, _ = sub_borrow_u64(x.v[3], n.m.v[3], b2);
        return U256 { v: [d0, d1, d2, d3] };
    }
    return x;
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
    let g = p256_base(f);
    var sum = P256Point { .. };
    for i in 256 {
        let bit = 255 - i;
        sum = p256_double(f, sum);
        if u256_bit(u1, bit) != 0 { sum = p256_add_affine(f, sum, g); }
        if u256_bit(u2, bit) != 0 { sum = p256_add_affine(f, sum, q); }
    }
    if u256_is_zero(sum.z) { return false; }
    let x = mont_leave(f, mont_mul(f, sum.x, mont_inv(f, mont_sq(f, sum.z))));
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

// RFC 6979 deterministic ECDSA P-256 signing (DER-encoded signature).
fn p256_sign_der(secret: const u8[:], pub65: const u8[:], message: const u8[:], out: u8[>..]&) -> bool {
    if secret.len != 32 || pub65.len != 65 { return false; }
    let n = p256_order_field();
    let d = u256_load_be(secret);
    if u256_is_zero(d) || u256_cmp(d, n.m) >= 0 { return false; }
    let f = p256_prime_field();
    var q = P256Point { .. };
    if !p256_parse_pubkey(f, pub65, q) { return false; }
    let pub = p256_scalar_base(f, d);
    let zz = mont_sq(f, pub.z);
    let px = mont_mul(f, q.x, zz);
    let py = mont_mul(f, q.y, mont_mul(f, zz, pub.z));
    if u256_cmp(pub.x, px) != 0 || u256_cmp(pub.y, py) != 0 { return false; }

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

    var ok = false;
    for _ in 16 {
        v = hmac_sha256(k[..], v[..]);
        let nonce = u256_load_be(v[..]);
        if !u256_is_zero(nonce) && u256_cmp(nonce, n.m) < 0 {
            let p = p256_scalar_base(f, nonce);
            let x = mont_leave(f, mont_mul(f, p.x, mont_inv(f, mont_sq(f, p.z))));
            let r = p256_reduce_order(n, x);
            let rd = mont_mul(n, mont_enter(n, r), d);
            let s = mont_mul(n, mont_inv(n, mont_enter(n, nonce)), mont_add(n, z, rd));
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

fn p256_public_from_secret(secret: const u8[:], out65: u8[:]) -> bool {
    if secret.len != 32 || out65.len != 65 { return false; }
    let d = u256_load_be(secret);
    let n = p256_order_field();
    if u256_is_zero(d) || u256_cmp(d, n.m) >= 0 { return false; }
    let f = p256_prime_field();
    let p = p256_scalar_base(f, d);
    if u256_is_zero(p.z) { return false; }
    let inv = mont_inv(f, p.z);
    let zz = mont_sq(f, inv);
    let x = mont_leave(f, mont_mul(f, p.x, zz));
    let y = mont_leave(f, mont_mul(f, p.y, mont_mul(f, zz, inv)));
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
    return true;
}

fn p256_keygen_sec1(out121: u8[:]) -> bool {
    if out121.len != 121 { return false; }
    var cand: u8[32] = [0; 32];
    for _ in 16 {
        if !random_bytes(cand[..]) { return false; }
        if p256_encode_sec1(cand[..], out121) {
            secure_zero(cand[..]);
            return true;
        }
    }
    secure_zero(cand[..]);
    return false;
}
