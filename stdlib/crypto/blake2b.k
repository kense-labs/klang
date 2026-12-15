// Pure-K RFC 7693 BLAKE2b cryptographic hash & keyed MAC (1..64 byte digest).
// Constant-time ARX construction (no secret-dependent lookups or branches).
namespace blake2b;

import std;
import binary;

const IV0: u64 = 0x6a09e667f3bcc908;
const IV1: u64 = 0xbb67ae8584caa73b;
const IV2: u64 = 0x3c6ef372fe94f82b;
const IV3: u64 = 0xa54ff53a5f1d36f1;
const IV4: u64 = 0x510e527fade682d1;
const IV5: u64 = 0x9b05688c2b3e6c1f;
const IV6: u64 = 0x1f83d9abfb41bd6b;
const IV7: u64 = 0x5be0cd19137e2179;

struct State {
    h:       u64[8]  = [IV0, IV1, IV2, IV3, IV4, IV5, IV6, IV7],
    t0:      u64     = 0,
    t1:      u64     = 0,
    buf:     u8[128] = [0; 128],
    buf_len: i64     = 0,
    out_len: i64     = 64,
}

fn mix_g(v: u64[:], a: i64, b: i64, c: i64, d: i64, x: u64, y: u64) {
    v[a] = v[a] + v[b] + x;
    v[d] = rotr(v[d] ^ v[a], 32);
    v[c] = v[c] + v[d];
    v[b] = rotr(v[b] ^ v[c], 24);
    v[a] = v[a] + v[b] + y;
    v[d] = rotr(v[d] ^ v[a], 16);
    v[c] = v[c] + v[d];
    v[b] = rotr(v[b] ^ v[c], 63);
}

fn compress(st: State&, blk: const u8[:], is_last: bool) {
    let sigma: u8[160] = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
        14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3,
        11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4,
        7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8,
        9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13,
        2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9,
        12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11,
        13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10,
        6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5,
        10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0,
    ];

    var m: u64[16] = [0; 16];
    for i in 16 { m[i] = binary::u64le(blk, i * 8); }

    var v: u64[16] = [
        st.h[0], st.h[1], st.h[2], st.h[3], st.h[4], st.h[5], st.h[6], st.h[7],
        IV0, IV1, IV2, IV3, IV4 ^ st.t0, IV5 ^ st.t1, IV6, IV7,
    ];
    if is_last { v[14] = ~v[14]; }

    for r in 12 {
        let base = (r % 10) * 16;
        mix_g(v[..], 0, 4, 8, 12, m[sigma[base + 0]], m[sigma[base + 1]]);
        mix_g(v[..], 1, 5, 9, 13, m[sigma[base + 2]], m[sigma[base + 3]]);
        mix_g(v[..], 2, 6, 10, 14, m[sigma[base + 4]], m[sigma[base + 5]]);
        mix_g(v[..], 3, 7, 11, 15, m[sigma[base + 6]], m[sigma[base + 7]]);
        mix_g(v[..], 0, 5, 10, 15, m[sigma[base + 8]], m[sigma[base + 9]]);
        mix_g(v[..], 1, 6, 11, 12, m[sigma[base + 10]], m[sigma[base + 11]]);
        mix_g(v[..], 2, 7, 8, 13, m[sigma[base + 12]], m[sigma[base + 13]]);
        mix_g(v[..], 3, 4, 9, 14, m[sigma[base + 14]], m[sigma[base + 15]]);
    }

    for i in 8 {
        st.h[i] = st.h[i] ^ v[i] ^ v[i + 8];
    }
}

fn add_counter(st: State&, n: u64) {
    let prev = st.t0;
    st.t0 += n;
    if st.t0 < prev { st.t1 += 1; }
}

// Initialize BLAKE2b state with digest length `out_len` in 1..64 and optional `key` (0..64 bytes).
fn init(st: State&, out_len: i64, key: const u8[:]) -> bool {
    if out_len < 1 || out_len > 64 || key.len > 64 { return false; }
    st = State { out_len: out_len, .. };
    st.h[0] = IV0 ^ 0x01010000 ^ ((key.len as u64) << 8) ^ (out_len as u64);
    if key.len > 0 {
        for i in key.len { st.buf[i] = key[i]; }
        st.buf_len = 128;
    }
    return true;
}

// Absorb `data` into the streaming BLAKE2b state (retaining the final block for `final`).
fn update(st: State&, data: const u8[:]) {
    var pos: i64 = 0;
    while pos < data.len {
        if st.buf_len == 128 {
            add_counter(st, 128);
            compress(st, st.buf[..], false);
            st.buf_len = 0;
        }
        let space = 128 - st.buf_len;
        let rem = data.len - pos;
        let take = if rem < space { rem } else { space };
        for i in take { st.buf[st.buf_len + i] = data[pos + i]; }
        st.buf_len += take;
        pos += take;
    }
}

// Finalize and append `st.out_len` digest bytes to `out`.
fn final(st: State&, out: u8[>..]&) {
    add_counter(st, st.buf_len as u64);
    var i = st.buf_len;
    while i < 128 {
        st.buf[i] = 0;
        i += 1;
    }
    compress(st, st.buf[..], true);
    for k in st.out_len {
        let word = st.h[k / 8];
        let sh = ((k % 8) * 8) as! u64;
        out.push(((word >> sh) & 0xff) as! u8);
    }
}

// One-shot BLAKE2b hash or keyed MAC (`out_len` in 1..64, `key` 0..64 bytes).
fn hash(data: const u8[:], key: const u8[:], out_len: i64, out: u8[>..]&) -> bool {
    var st = State { .. };
    if !init(st, out_len, key) { return false; }
    update(st, data);
    final(st, out);
    return true;
}

fn sum256(data: const u8[:]) -> u8[32] {
    var tmp: u8[>..] = [];
    let _ = hash(data, "", 32, tmp);
    var out: u8[32] = [0; 32];
    for i in 32 { out[i] = tmp[i]; }
    return out;
}

fn sum512(data: const u8[:]) -> u8[64] {
    var tmp: u8[>..] = [];
    let _ = hash(data, "", 64, tmp);
    var out: u8[64] = [0; 64];
    for i in 64 { out[i] = tmp[i]; }
    return out;
}
