// The K standard library: `crypto.scrypt`: RFC 7914 scrypt password-based
// memory-hard key derivation function (Salsa20/8 + BlockMix + ROMix + PBKDF2-HMAC-SHA256).

namespace scrypt;

import std;
import crypto;

fn rotl32(v: u32, n: u32) -> u32 {
    return (v << n) | (v >> (32 - n));
}

fn load_le32(src: const u8[:], off: i64) -> u32 {
    let b0: u32 = src[off];
    let b1: u32 = src[off + 1];
    let b2: u32 = src[off + 2];
    let b3: u32 = src[off + 3];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn store_le32(dst: u8[:], off: i64, v: u32) {
    dst[off] = (v & 0xff) as! u8;
    dst[off + 1] = ((v >> 8) & 0xff) as! u8;
    dst[off + 2] = ((v >> 16) & 0xff) as! u8;
    dst[off + 3] = ((v >> 24) & 0xff) as! u8;
}

// RFC 7914 §3: Salsa20/8 core operating in-place on 16 u32 words.
fn salsa20_8(b: u32[:]) {
    var x: u32[16] = [0; 16];
    for i in 16 { x[i] = b[i]; }
    for _ in 4 {
        // Column round.
        x[4] ^= rotl32(x[0] + x[12], 7);
        x[8] ^= rotl32(x[4] + x[0], 9);
        x[12] ^= rotl32(x[8] + x[4], 13);
        x[0] ^= rotl32(x[12] + x[8], 18);

        x[9] ^= rotl32(x[5] + x[1], 7);
        x[13] ^= rotl32(x[9] + x[5], 9);
        x[1] ^= rotl32(x[13] + x[9], 13);
        x[5] ^= rotl32(x[1] + x[13], 18);

        x[14] ^= rotl32(x[10] + x[6], 7);
        x[2] ^= rotl32(x[14] + x[10], 9);
        x[6] ^= rotl32(x[2] + x[14], 13);
        x[10] ^= rotl32(x[6] + x[2], 18);

        x[3] ^= rotl32(x[15] + x[11], 7);
        x[7] ^= rotl32(x[3] + x[15], 9);
        x[11] ^= rotl32(x[7] + x[3], 13);
        x[15] ^= rotl32(x[11] + x[7], 18);

        // Row round.
        x[1] ^= rotl32(x[0] + x[3], 7);
        x[2] ^= rotl32(x[1] + x[0], 9);
        x[3] ^= rotl32(x[2] + x[1], 13);
        x[0] ^= rotl32(x[3] + x[2], 18);

        x[6] ^= rotl32(x[5] + x[4], 7);
        x[7] ^= rotl32(x[6] + x[5], 9);
        x[4] ^= rotl32(x[7] + x[6], 13);
        x[5] ^= rotl32(x[4] + x[7], 18);

        x[11] ^= rotl32(x[10] + x[9], 7);
        x[8] ^= rotl32(x[11] + x[10], 9);
        x[9] ^= rotl32(x[8] + x[11], 13);
        x[10] ^= rotl32(x[9] + x[8], 18);

        x[12] ^= rotl32(x[15] + x[14], 7);
        x[13] ^= rotl32(x[12] + x[15], 9);
        x[14] ^= rotl32(x[13] + x[12], 13);
        x[15] ^= rotl32(x[14] + x[13], 18);
    }
    for i in 16 { b[i] += x[i]; }
}

// RFC 7914 §4: scryptBlockMix on 2*r 16-word blocks (32*r u32s).
fn block_mix(src: const u32[:], dst: u32[:], r: i64) {
    let last_off = (2 * r - 1) * 16;
    var x: u32[16] = [0; 16];
    for i in 16 { x[i] = src[last_off + i]; }

    for bi in 2 * r {
        let boff = bi * 16;
        for j in 16 { x[j] ^= src[boff + j]; }
        salsa20_8(x[..]);
        let dst_bi = if (bi & 1) == 0 { bi >> 1 } else { r + (bi >> 1) };
        let doff = dst_bi * 16;
        for j in 16 { dst[doff + j] = x[j]; }
    }
}

// RFC 7914 §5: scryptROMix operating in-place on `x` (32*r u32 words).
fn romix(x: u32[:], n: i64, r: i64) {
    let words = 32 * r;
    var v: u32[>..] = [];
    v.resize(n * words, 0);
    var y: u32[>..] = [];
    y.resize(words, 0);

    for i in n {
        let voff = i * words;
        for k in words { v[voff + k] = x[k]; }
        block_mix(x, y[..], r);
        for k in words { x[k] = y[k]; }
    }

    let mask: u32 = (n - 1) as! u32;
    let idx_word = (2 * r - 1) * 16;
    for _ in n {
        let j: i64 = x[idx_word] & mask;
        let voff = j * words;
        for k in words { x[k] ^= v[voff + k]; }
        block_mix(x, y[..], r);
        for k in words { x[k] = y[k]; }
    }
}

// RFC 7914 §6: scrypt KDF. Appends `dk_len` derived key bytes to `out`.
// Requires `n >= 2` (power of 2), `r >= 1`, `p >= 1`, `r * p < 2^23`, and `dk_len >= 1`.
fn derive(password: const u8[:], salt: const u8[:], n: i64, r: i64, p: i64,
          dk_len: i64, out: u8[>..]&) -> bool {
    if n < 2 || (n & (n - 1)) != 0 { return false; }
    if r < 1 || p < 1 || dk_len < 1 { return false; }
    if r > 8388607 / p { return false; }

    let chunk_bytes = 128 * r;
    let chunk_words = 32 * r;
    var b_bytes: u8[>..] = [];
    assert(crypto::pbkdf2_hmac_sha256(password, salt, 1, p * chunk_bytes, b_bytes));

    var x: u32[>..] = [];
    x.resize(chunk_words, 0);
    for lane in p {
        let base = lane * chunk_bytes;
        for w in chunk_words {
            x[w] = load_le32(b_bytes[..], base + w * 4);
        }
        romix(x[..], n, r);
        for w in chunk_words {
            store_le32(b_bytes[..], base + w * 4, x[w]);
        }
    }
    return crypto::pbkdf2_hmac_sha256(password, b_bytes[..], 1, dk_len, out);
}
