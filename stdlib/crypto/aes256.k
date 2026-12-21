// The K standard library: `crypto.aes256`: FIPS 197 constant-time AES-256 block
// cipher and NIST SP 800-38D AES-256-GCM authenticated encryption (AEAD).

namespace aes256;

import std;
import crypto;

const RCON: const u8[7] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40];

// FIPS 197 §5.2 AES-256 key expansion (32-byte key -> 240-byte schedule for 14 rounds).
fn expand_key(key: const u8[:], rk: u8[:]) {
    for i in 32 { rk[i] = key[i]; }
    var rcon_i: i64 = 0;
    var w:      i64 = 8;
    while w < 60 {
        let prev = (w - 1) * 4;
        var t0 = rk[prev];
        var t1 = rk[prev + 1];
        var t2 = rk[prev + 2];
        var t3 = rk[prev + 3];
        if w % 8 == 0 {
            let tmp = t0;
            t0 = crypto::aes_sbox_ct(t1) ^ RCON[rcon_i];
            t1 = crypto::aes_sbox_ct(t2);
            t2 = crypto::aes_sbox_ct(t3);
            t3 = crypto::aes_sbox_ct(tmp);
            rcon_i += 1;
        } else if w % 8 == 4 {
            t0 = crypto::aes_sbox_ct(t0);
            t1 = crypto::aes_sbox_ct(t1);
            t2 = crypto::aes_sbox_ct(t2);
            t3 = crypto::aes_sbox_ct(t3);
        }
        let back = (w - 8) * 4;
        let cur = w * 4;
        rk[cur] = rk[back] ^ t0;
        rk[cur + 1] = rk[back + 1] ^ t1;
        rk[cur + 2] = rk[back + 2] ^ t2;
        rk[cur + 3] = rk[back + 3] ^ t3;
        w += 1;
    }
}

// Constant-time 14-round AES-256 block encryption using an expanded 240-byte schedule.
fn encrypt_block_rk(rk: const u8[:], src: const u8[:], dst: u8[:]) {
    var s: u8[16] = [0; 16];
    for i in 16 { s[i] = src[i] ^ rk[i]; }
    var t: u8[16] = [0; 16];
    for r in 1..14 {
        t[0] = crypto::aes_sbox_ct(s[0]);   t[1] = crypto::aes_sbox_ct(s[5]);
        t[2] = crypto::aes_sbox_ct(s[10]); t[3] = crypto::aes_sbox_ct(s[15]);
        t[4] = crypto::aes_sbox_ct(s[4]);   t[5] = crypto::aes_sbox_ct(s[9]);
        t[6] = crypto::aes_sbox_ct(s[14]); t[7] = crypto::aes_sbox_ct(s[3]);
        t[8] = crypto::aes_sbox_ct(s[8]);   t[9] = crypto::aes_sbox_ct(s[13]);
        t[10] = crypto::aes_sbox_ct(s[2]);  t[11] = crypto::aes_sbox_ct(s[7]);
        t[12] = crypto::aes_sbox_ct(s[12]); t[13] = crypto::aes_sbox_ct(s[1]);
        t[14] = crypto::aes_sbox_ct(s[6]);  t[15] = crypto::aes_sbox_ct(s[11]);

        let off = r * 16;
        for col in 4 {
            let i = col * 4;
            let a0 = t[i];
            let a1 = t[i + 1];
            let a2 = t[i + 2];
            let a3 = t[i + 3];
            let xr = a0 ^ a1 ^ a2 ^ a3;
            s[i] = a0 ^ xr ^ crypto::aes_xtime(a0 ^ a1) ^ rk[off + i];
            s[i + 1] = a1 ^ xr ^ crypto::aes_xtime(a1 ^ a2) ^ rk[off + i + 1];
            s[i + 2] = a2 ^ xr ^ crypto::aes_xtime(a2 ^ a3) ^ rk[off + i + 2];
            s[i + 3] = a3 ^ xr ^ crypto::aes_xtime(a3 ^ a0) ^ rk[off + i + 3];
        }
    }
    secure_zero(t[..]);
    dst[0] = crypto::aes_sbox_ct(s[0]) ^ rk[224];
    dst[1] = crypto::aes_sbox_ct(s[5]) ^ rk[225];
    dst[2] = crypto::aes_sbox_ct(s[10]) ^ rk[226];
    dst[3] = crypto::aes_sbox_ct(s[15]) ^ rk[227];
    dst[4] = crypto::aes_sbox_ct(s[4]) ^ rk[228];
    dst[5] = crypto::aes_sbox_ct(s[9]) ^ rk[229];
    dst[6] = crypto::aes_sbox_ct(s[14]) ^ rk[230];
    dst[7] = crypto::aes_sbox_ct(s[3]) ^ rk[231];
    dst[8] = crypto::aes_sbox_ct(s[8]) ^ rk[232];
    dst[9] = crypto::aes_sbox_ct(s[13]) ^ rk[233];
    dst[10] = crypto::aes_sbox_ct(s[2]) ^ rk[234];
    dst[11] = crypto::aes_sbox_ct(s[7]) ^ rk[235];
    dst[12] = crypto::aes_sbox_ct(s[12]) ^ rk[236];
    dst[13] = crypto::aes_sbox_ct(s[1]) ^ rk[237];
    dst[14] = crypto::aes_sbox_ct(s[6]) ^ rk[238];
    dst[15] = crypto::aes_sbox_ct(s[11]) ^ rk[239];
    secure_zero(s[..]);
}

// Encrypt a single 16-byte block under a 32-byte AES-256 key.
fn encrypt_block(key: const u8[:], src: const u8[:], dst: u8[:]) -> bool {
    if key.len != 32 || src.len != 16 || dst.len != 16 { return false; }
    var rk: u8[240] = [0; 240];
    expand_key(key, rk[..]);
    encrypt_block_rk(rk[..], src, dst);
    secure_zero(rk[..]);
    return true;
}

fn gctr(rk: const u8[:], nonce: const u8[:], src: const u8[:], out: u8[>..]&) {
    if src.len == 0 { return; }
    var cb: u8[16] = [0; 16];
    for i in 12 { cb[i] = nonce[i]; }
    var ctr: u32    = 2;
    var ks:  u8[16] = [0; 16];
    var pos: i64    = 0;
    while pos < src.len {
        cb[12] = ((ctr >> 24) & 0xff) as! u8;
        cb[13] = ((ctr >> 16) & 0xff) as! u8;
        cb[14] = ((ctr >> 8) & 0xff) as! u8;
        cb[15] = (ctr & 0xff) as! u8;
        encrypt_block_rk(rk, cb[..], ks[..]);
        let rem = src.len - pos;
        let take = if rem < 16 { rem } else { 16 };
        for i in take { out.push(src[pos + i] ^ ks[i]); }
        pos += take;
        ctr += 1;
    }
    secure_zero(ks[..]);
}

fn gcm_tag(rk: const u8[:], nonce: const u8[:], aad: const u8[:], ct: const u8[:]) -> u8[16] {
    let zeros: u8[16] = [0; 16];
    var hblk: u8[16] = [0; 16];
    encrypt_block_rk(rk, zeros[..], hblk[..]);
    let h_hi = crypto::load_be64(hblk[..], 0);
    let h_lo = crypto::load_be64(hblk[..], 8);
    secure_zero(hblk[..]);

    var x_hi: u64 = 0;
    var x_lo: u64 = 0;
    crypto::ghash_update(x_hi, x_lo, h_hi, h_lo, aad);
    crypto::ghash_update(x_hi, x_lo, h_hi, h_lo, ct);
    x_hi ^= (aad.len as! u64) * 8;
    x_lo ^= (ct.len as! u64) * 8;
    crypto::ghash_mul(x_hi, x_lo, h_hi, h_lo);

    var j0: u8[16] = [0; 16];
    for i in 12 { j0[i] = nonce[i]; }
    j0[15] = 1;
    var s0: u8[16] = [0; 16];
    encrypt_block_rk(rk, j0[..], s0[..]);

    var tag: u8[16] = [0; 16];
    crypto::store_be64(x_hi ^ crypto::load_be64(s0[..], 0), tag[..], 0);
    crypto::store_be64(x_lo ^ crypto::load_be64(s0[..], 8), tag[..], 8);
    secure_zero(s0[..]);
    return tag;
}

// NIST SP 800-38D AES-256-GCM seal (32-byte key, 12-byte nonce, 16-byte tag).
// Appends ciphertext to `ct_out` and writes 16-byte authentication tag to `tag_out`.
fn gcm_seal(key: const u8[:], nonce: const u8[:], aad: const u8[:], pt: const u8[:],
            ct_out: u8[>..]&, tag_out: u8[:]) -> bool {
    if key.len != 32 || nonce.len != 12 || tag_out.len != 16 { return false; }
    var rk: u8[240] = [0; 240];
    expand_key(key, rk[..]);
    let ct_start = ct_out.len;
    gctr(rk[..], nonce, pt, ct_out);
    let tag = gcm_tag(rk[..], nonce, aad, ct_out[ct_start..]);
    for i in 16 { tag_out[i] = tag[i]; }
    secure_zero(rk[..]);
    return true;
}

// NIST SP 800-38D AES-256-GCM open (verify-before-decrypt with constant-time tag check).
// Leaves `pt_out` untouched if authentication fails.
fn gcm_open(key: const u8[:], nonce: const u8[:], aad: const u8[:], ct: const u8[:],
            tag: const u8[:], pt_out: u8[>..]&) -> bool {
    if key.len != 32 || nonce.len != 12 || tag.len != 16 { return false; }
    var rk: u8[240] = [0; 240];
    expand_key(key, rk[..]);
    let expected = gcm_tag(rk[..], nonce, aad, ct);
    var diff: u8 = 0;
    for i in 16 { diff |= expected[i] ^ tag[i]; }
    if diff != 0 {
        secure_zero(rk[..]);
        return false;
    }
    gctr(rk[..], nonce, ct, pt_out);
    secure_zero(rk[..]);
    return true;
}
