// Pure-K FIPS 180-4 SHA-256 implementation for registry verification (`_preview_hashes.json`).

namespace kui_sha256;

import std;

let K_SHA256: u32[64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

fn rotr32(x: u32, n: u32) -> u32 {
    (x >> n) | (x << (32 - n))
}

fn add32(a: u32, b: u32) -> u32 {
    (((a as u64) + b) & 0xFFFFFFFF) as! u32
}

fn sha256_bytes(data: const u8[:]) -> u8[32] {
    var h0: u32 = 0x6a09e667;
    var h1: u32 = 0xbb67ae85;
    var h2: u32 = 0x3c6ef372;
    var h3: u32 = 0xa54ff53a;
    var h4: u32 = 0x510e527f;
    var h5: u32 = 0x9b05688c;
    var h6: u32 = 0x1f83d9ab;
    var h7: u32 = 0x5be0cd19;

    // Padded message: data + 0x80 + zeros + 64-bit big-endian bit length
    let msg_len = data.len;
    let bit_len: u64 = (msg_len as u64) * 8;
    let rem = (msg_len + 9) % 64;
    let pad_zeros = if rem == 0 { 0 } else { 64 - rem };
    let total_len = msg_len + 1 + pad_zeros + 8;

    var buf: u8[>..] = [];
    buf.append(data);
    buf.push(0x80);
    for _ in 0..pad_zeros {
        buf.push(0);
    }
    for s in 0..8 {
        let shift = ((7 - s) * 8) as u64;
        buf.push(((bit_len >> shift) & 0xFF) as u8);
    }

    var w: u32[64] = [0; 64];
    var off: i64 = 0;
    while off < buf.len {
        for i in 0..16 {
            let p = off + i * 4;
            w[i] = ((buf[p] as u32) << 24)
                 | ((buf[p + 1] as u32) << 16)
                 | ((buf[p + 2] as u32) << 8)
                 | buf[p + 3];
        }
        for i in 16..64 {
            let s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
            let s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = add32(add32(w[i - 16], s0), add32(w[i - 7], s1));
        }

        var a = h0;
        var b = h1;
        var c = h2;
        var d = h3;
        var e = h4;
        var f = h5;
        var g = h6;
        var h = h7;

        for i in 0..64 {
            let S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
            let ch = (e & f) ^ ((~e) & g);
            let temp1 = add32(add32(add32(h, S1), add32(ch, K_SHA256[i])), w[i]);
            let S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = add32(S0, maj);

            h = g;
            g = f;
            f = e;
            e = add32(d, temp1);
            d = c;
            c = b;
            b = a;
            a = add32(temp1, temp2);
        }

        h0 = add32(h0, a);
        h1 = add32(h1, b);
        h2 = add32(h2, c);
        h3 = add32(h3, d);
        h4 = add32(h4, e);
        h5 = add32(h5, f);
        h6 = add32(h6, g);
        h7 = add32(h7, h);
        off += 64;
    }

    var out: u8[32] = [0; 32];
    let hs: u32[8] = [h0, h1, h2, h3, h4, h5, h6, h7];
    for i in 0..8 {
        let v = hs[i];
        out[i * 4] = ((v >> 24) & 0xFF) as u8;
        out[i * 4 + 1] = ((v >> 16) & 0xFF) as u8;
        out[i * 4 + 2] = ((v >> 8) & 0xFF) as u8;
        out[i * 4 + 3] = (v & 0xFF) as u8;
    }
    out
}

fn hex_nibble(v: u8) -> u8 {
    if v < 10 { return '0' + v; }
    'a' + (v - 10)
}

fn sha256_hex(data: const u8[:], out: u8[>..]&) {
    let digest = sha256_bytes(data);
    for i in 0..32 {
        out.push(hex_nibble((digest[i] >> 4) & 0xF));
        out.push(hex_nibble(digest[i] & 0xF));
    }
}
