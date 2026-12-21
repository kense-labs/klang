// The K standard library: `crypto.xchacha20`: draft-irtf-cfrg-xchacha
// HChaCha20 subkey derivation and XChaCha20-Poly1305 192-bit-nonce AEAD.

namespace xchacha20;

import std;
import crypto;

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

// draft-irtf-cfrg-xchacha §2.2: HChaCha20 derives a 32-byte subkey from a 32-byte key
// and 16-byte nonce prefix using 20 ChaCha rounds without the final state addition.
fn hchacha20(key: const u8[:], nonce16: const u8[:], out: u8[:]) -> bool {
    if key.len != 32 || nonce16.len != 16 || out.len != 32 { return false; }
    var st: u32[16] = [0; 16];
    st[0] = 0x61707865;
    st[1] = 0x3320646e;
    st[2] = 0x79622d32;
    st[3] = 0x6b206574;
    for i in 8 { st[4 + i] = load_le32(key, i * 4); }
    for i in 4 { st[12 + i] = load_le32(nonce16, i * 4); }

    for _ in 10 {
        crypto::chacha_quarter(st[..], 0, 4, 8, 12);
        crypto::chacha_quarter(st[..], 1, 5, 9, 13);
        crypto::chacha_quarter(st[..], 2, 6, 10, 14);
        crypto::chacha_quarter(st[..], 3, 7, 11, 15);
        crypto::chacha_quarter(st[..], 0, 5, 10, 15);
        crypto::chacha_quarter(st[..], 1, 6, 11, 12);
        crypto::chacha_quarter(st[..], 2, 7, 8, 13);
        crypto::chacha_quarter(st[..], 3, 4, 9, 14);
    }

    for i in 4 { store_le32(out, i * 4, st[i]); }
    for i in 4 { store_le32(out, 16 + i * 4, st[12 + i]); }
    return true;
}

// XChaCha20-Poly1305 seal (32-byte key, 24-byte nonce). Appends ciphertext || 16-byte tag to `out`.
fn seal(key: const u8[:], nonce24: const u8[:], aad: const u8[:],
        plaintext: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 32 || nonce24.len != 24 { return false; }
    var subkey: u8[32] = [0; 32];
    assert(hchacha20(key, nonce24[0..16], subkey[..]));
    var cn: u8[12] = [0; 12];
    for i in 8 { cn[4 + i] = nonce24[16 + i]; }
    let ok = crypto::chacha20_poly1305_seal(subkey[..], cn[..], aad, plaintext, out);
    secure_zero(subkey[..]);
    return ok;
}

// XChaCha20-Poly1305 open (32-byte key, 24-byte nonce). Verifies tag in constant time before decrypting.
fn open(key: const u8[:], nonce24: const u8[:], aad: const u8[:],
        ciphertext_and_tag: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 32 || nonce24.len != 24 { return false; }
    var subkey: u8[32] = [0; 32];
    assert(hchacha20(key, nonce24[0..16], subkey[..]));
    var cn: u8[12] = [0; 12];
    for i in 8 { cn[4 + i] = nonce24[16 + i]; }
    let ok = crypto::chacha20_poly1305_open(subkey[..], cn[..], aad, ciphertext_and_tag, out);
    secure_zero(subkey[..]);
    return ok;
}
