// The K standard library: `crypto.sha3`: NIST FIPS 202 SHA3-256, SHA3-512,
// SHAKE128, and SHAKE256 (streaming Keccak-f[1600] sponge + XOF).

namespace sha3;

import std;

const RC: const u64[24] = [
    0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
    0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
    0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
    0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
    0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
];

const PI_LANE: const i64[24] = [
    10, 7, 11, 17, 18, 3, 5, 16, 8, 21, 24, 4,
    15, 23, 19, 13, 12, 2, 20, 14, 22, 9, 6, 1,
];

const RHO_ROT: const u32[24] = [
    1, 3, 6, 10, 15, 21, 28, 36, 45, 55, 2, 14,
    27, 41, 56, 8, 25, 43, 62, 18, 39, 61, 20, 44,
];

struct State {
    a:         u64[25] = [0; 25],
    rate:      i64     = 136,
    pos:       i64     = 0,
    domain:    u8      = 0x06,
    finalized: bool    = false,
}

fn rotl64(x: u64, n: u32) -> u64 {
    return (x << n) | (x >> (64 - n));
}

fn keccak_f1600(a: u64[:]) {
    var bc: u64[5] = [0; 5];
    for round in 24 {
        // Theta.
        for i in 5 {
            bc[i] = a[i] ^ a[i + 5] ^ a[i + 10] ^ a[i + 15] ^ a[i + 20];
        }
        for i in 5 {
            let t = bc[(i + 4) % 5] ^ rotl64(bc[(i + 1) % 5], 1);
            for j in 5 { a[i + j * 5] ^= t; }
        }
        // Rho + Pi.
        var t = a[1];
        for i in 24 {
            let j = PI_LANE[i];
            let tmp = a[j];
            a[j] = rotl64(t, RHO_ROT[i]);
            t = tmp;
        }
        // Chi.
        for row in 5 {
            let base = row * 5;
            for i in 5 { bc[i] = a[base + i]; }
            for i in 5 {
                a[base + i] ^= (~bc[(i + 1) % 5]) & bc[(i + 2) % 5];
            }
        }
        // Iota.
        a[0] ^= RC[round];
    }
}

fn xor_byte(st: State&, byte_pos: i64, val: u8) {
    let lane = byte_pos >> 3;
    let shift: u64 = ((byte_pos & 7) * 8) as! u64;
    let v:     u64 = val;
    st.a[lane] ^= v << shift;
}

fn read_byte(st: const State&, byte_pos: i64) -> u8 {
    let lane = byte_pos >> 3;
    let shift: u64 = ((byte_pos & 7) * 8) as! u64;
    return ((st.a[lane] >> shift) & 0xff) as! u8;
}

fn init_sha3_256(st: State&) {
    st = State { rate: 136, domain: 0x06, .. };
}

fn init_sha3_512(st: State&) {
    st = State { rate: 72, domain: 0x06, .. };
}

fn init_shake128(st: State&) {
    st = State { rate: 168, domain: 0x1f, .. };
}

fn init_shake256(st: State&) {
    st = State { rate: 136, domain: 0x1f, .. };
}

// Absorb `data` bytes into the Keccak sponge.
fn update(st: State&, data: const u8[:]) {
    if st.finalized { return; }
    for i in data.len {
        xor_byte(st, st.pos, data[i]);
        st.pos += 1;
        if st.pos == st.rate {
            keccak_f1600(st.a[..]);
            st.pos = 0;
        }
    }
}

// Finalize absorption (on first call) and squeeze `out_len` bytes appended to `out`.
fn squeeze(st: State&, out_len: i64, out: u8[>..]&) {
    if out_len <= 0 { return; }
    if !st.finalized {
        xor_byte(st, st.pos, st.domain);
        xor_byte(st, st.rate - 1, 0x80);
        keccak_f1600(st.a[..]);
        st.pos = 0;
        st.finalized = true;
    }
    var rem = out_len;
    while rem > 0 {
        if st.pos == st.rate {
            keccak_f1600(st.a[..]);
            st.pos = 0;
        }
        out.push(read_byte(st, st.pos));
        st.pos += 1;
        rem -= 1;
    }
}

// One-shot SHA3-256 returning 32-byte digest.
fn sum256(data: const u8[:]) -> u8[32] {
    var st = State { .. };
    init_sha3_256(st);
    update(st, data);
    var tmp: u8[>..] = [];
    squeeze(st, 32, tmp);
    var out: u8[32] = [0; 32];
    for i in 32 { out[i] = tmp[i]; }
    return out;
}

// One-shot SHA3-512 returning 64-byte digest.
fn sum512(data: const u8[:]) -> u8[64] {
    var st = State { .. };
    init_sha3_512(st);
    update(st, data);
    var tmp: u8[>..] = [];
    squeeze(st, 64, tmp);
    var out: u8[64] = [0; 64];
    for i in 64 { out[i] = tmp[i]; }
    return out;
}

// One-shot SHAKE128 XOF appending `out_len` bytes to `out`.
fn shake128(data: const u8[:], out_len: i64, out: u8[>..]&) {
    var st = State { .. };
    init_shake128(st);
    update(st, data);
    squeeze(st, out_len, out);
}

// One-shot SHAKE256 XOF appending `out_len` bytes to `out`.
fn shake256(data: const u8[:], out_len: i64, out: u8[>..]&) {
    var st = State { .. };
    init_shake256(st);
    update(st, data);
    squeeze(st, out_len, out);
}
