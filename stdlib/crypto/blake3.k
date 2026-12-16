// The K standard library: `crypto.blake3`: Official BLAKE3 cryptographic hash,
// keyed MAC, key derivation (KDF), and arbitrary-length XOF (pure K, zero C deps).

namespace blake3;

import std;

const CHUNK_START:         u32 = 1;
const CHUNK_END:           u32 = 2;
const PARENT:              u32 = 4;
const ROOT:                u32 = 8;
const KEYED_HASH:          u32 = 16;
const DERIVE_KEY_CONTEXT:  u32 = 32;
const DERIVE_KEY_MATERIAL: u32 = 64;

const IV: const u32[8] = [
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
];

const MSG_PERM: const i64[16] = [
    2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8,
];

struct Output {
    input_cv:  u32[8]  = [0; 8],
    blk_words: u32[16] = [0; 16],
    counter:   u64     = 0,
    blk_len:   u32     = 0,
    flags:     u32     = 0,
}

struct Hasher {
    key_words:         u32[8]   = [0; 8],
    chunk_cv:          u32[8]   = [0; 8],
    chunk_counter:     u64      = 0,
    buf:               u8[64]   = [0; 64],
    buf_len:           i64      = 0,
    blocks_compressed: u8       = 0,
    flags:             u32      = 0,
    cv_stack:          u32[432] = [0; 432],
    cv_stack_len:      i64      = 0,
}

fn rotr32(x: u32, n: u32) -> u32 {
    return (x >> n) | (x << (32 - n));
}

fn load_le32(src: const u8[:], off: i64) -> u32 {
    let b0: u32 = src[off];
    let b1: u32 = src[off + 1];
    let b2: u32 = src[off + 2];
    let b3: u32 = src[off + 3];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn words_from_le(src: const u8[:], dst: u32[:]) {
    for i in dst.len { dst[i] = load_le32(src, i * 4); }
}

fn g(st: u32[:], a: i64, b: i64, c: i64, d: i64, mx: u32, my: u32) {
    st[a] = st[a] + st[b] + mx;
    st[d] = rotr32(st[d] ^ st[a], 16);
    st[c] = st[c] + st[d];
    st[b] = rotr32(st[b] ^ st[c], 12);
    st[a] = st[a] + st[b] + my;
    st[d] = rotr32(st[d] ^ st[a], 8);
    st[c] = st[c] + st[d];
    st[b] = rotr32(st[b] ^ st[c], 7);
}

fn compress(cv: const u32[:], blk_words: const u32[:], counter: u64,
            blk_len: u32, flags: u32) -> u32[16] {
    var st: u32[16] = [
        cv[0], cv[1], cv[2], cv[3],
        cv[4], cv[5], cv[6], cv[7],
        IV[0], IV[1], IV[2], IV[3],
        (counter & 0xffffffff) as! u32,
        ((counter >> 32) & 0xffffffff) as! u32,
        blk_len,
        flags,
    ];
    var m: u32[16] = [0; 16];
    for i in 16 { m[i] = blk_words[i]; }
    var perm: u32[16] = [0; 16];

    for round in 7 {
        g(st[..], 0, 4, 8, 12, m[0], m[1]);
        g(st[..], 1, 5, 9, 13, m[2], m[3]);
        g(st[..], 2, 6, 10, 14, m[4], m[5]);
        g(st[..], 3, 7, 11, 15, m[6], m[7]);
        g(st[..], 0, 5, 10, 15, m[8], m[9]);
        g(st[..], 1, 6, 11, 12, m[10], m[11]);
        g(st[..], 2, 7, 8, 13, m[12], m[13]);
        g(st[..], 3, 4, 9, 14, m[14], m[15]);
        if round < 6 {
            for i in 16 { perm[i] = m[MSG_PERM[i]]; }
            for i in 16 { m[i] = perm[i]; }
        }
    }
    for i in 8 {
        st[i] ^= st[i + 8];
        st[i + 8] ^= cv[i];
    }
    return st;
}

fn output_cv(o: const Output&) -> u32[8] {
    let full = compress(o.input_cv[..], o.blk_words[..], o.counter, o.blk_len, o.flags);
    var cv: u32[8] = [0; 8];
    for i in 8 { cv[i] = full[i]; }
    return cv;
}

fn parent_output(left_cv: const u32[:], right_cv: const u32[:],
                 key_words: const u32[:], flags: u32) -> Output {
    var o = Output { counter: 0, blk_len: 64, flags: PARENT | flags, .. };
    for i in 8 {
        o.input_cv[i] = key_words[i];
        o.blk_words[i] = left_cv[i];
        o.blk_words[8 + i] = right_cv[i];
    }
    return o;
}

fn chunk_output(h: const Hasher&) -> Output {
    var padded: u8[64] = [0; 64];
    for i in h.buf_len { padded[i] = h.buf[i]; }
    var o = Output {
        counter: h.chunk_counter,
        blk_len: h.buf_len as! u32,
        flags:   h.flags | CHUNK_END | (if h.blocks_compressed == 0 { CHUNK_START } else { 0 }),
        ..
    };
    for i in 8 { o.input_cv[i] = h.chunk_cv[i]; }
    words_from_le(padded[..], o.blk_words[..]);
    return o;
}

fn init_internal(h: Hasher&, key_words: const u32[:], flags: u32) {
    h = Hasher { flags: flags, .. };
    for i in 8 {
        h.key_words[i] = key_words[i];
        h.chunk_cv[i] = key_words[i];
    }
}

// Initialize a standard BLAKE3 hasher.
fn init(h: Hasher&) {
    init_internal(h, IV[..], 0);
}

// Initialize a keyed-hash (MAC) BLAKE3 hasher with a 32-byte key.
fn init_keyed(h: Hasher&, key32: const u8[:]) -> bool {
    if key32.len != 32 { return false; }
    var kw: u32[8] = [0; 8];
    words_from_le(key32, kw[..]);
    init_internal(h, kw[..], KEYED_HASH);
    return true;
}

// Initialize a BLAKE3 key-derivation hasher from a domain-separation context string.
fn init_derive_key(h: Hasher&, context: const u8[:]) {
    var ctx_h = Hasher { .. };
    init_internal(ctx_h, IV[..], DERIVE_KEY_CONTEXT);
    update(ctx_h, context);
    var ctx_key: u8[>..] = [];
    finalize(ctx_h, 32, ctx_key);
    var kw: u32[8] = [0; 8];
    words_from_le(ctx_key[..], kw[..]);
    init_internal(h, kw[..], DERIVE_KEY_MATERIAL);
}

fn add_chunk_cv(h: Hasher&, new_cv_in: u32[8], total_chunks_in: u64) {
    var cv = new_cv_in;
    var tc = total_chunks_in;
    while (tc & 1) == 0 {
        h.cv_stack_len -= 1;
        let off = h.cv_stack_len * 8;
        let po = parent_output(h.cv_stack[off..off + 8], cv[..], h.key_words[..], h.flags);
        cv = output_cv(po);
        tc >>= 1;
    }
    let off = h.cv_stack_len * 8;
    for i in 8 { h.cv_stack[off + i] = cv[i]; }
    h.cv_stack_len += 1;
}

// Feed arbitrary input bytes into the streaming BLAKE3 hasher.
fn update(h: Hasher&, data: const u8[:]) {
    var pos: i64 = 0;
    while pos < data.len {
        let chunk_len = (h.blocks_compressed as! i64) * 64 + h.buf_len;
        if chunk_len == 1024 {
            let co = chunk_output(h);
            let cv = output_cv(co);
            let total_chunks = h.chunk_counter + 1;
            add_chunk_cv(h, cv, total_chunks);
            for i in 8 { h.chunk_cv[i] = h.key_words[i]; }
            h.chunk_counter = total_chunks;
            h.buf_len = 0;
            h.blocks_compressed = 0;
        }
        if h.buf_len == 64 {
            var bw: u32[16] = [0; 16];
            words_from_le(h.buf[..], bw[..]);
            let start_f: u32 = if h.blocks_compressed == 0 { CHUNK_START } else { 0 };
            let out16 = compress(h.chunk_cv[..], bw[..], h.chunk_counter, 64, h.flags | start_f);
            for i in 8 { h.chunk_cv[i] = out16[i]; }
            h.blocks_compressed += 1;
            h.buf_len = 0;
        }
        let want = 64 - h.buf_len;
        let rem = data.len - pos;
        let take = if rem < want { rem } else { want };
        for i in take { h.buf[h.buf_len + i] = data[pos + i]; }
        h.buf_len += take;
        pos += take;
    }
}

// Finalize and append `out_len` XOF output bytes to `out` (non-destructive on `h`).
fn finalize(h: const Hasher&, out_len: i64, out: u8[>..]&) {
    if out_len <= 0 { return; }
    var cur = chunk_output(h);
    var idx = h.cv_stack_len;
    while idx > 0 {
        idx -= 1;
        let off = idx * 8;
        let rcv = output_cv(cur);
        cur = parent_output(h.cv_stack[off..off + 8], rcv[..], h.key_words[..], h.flags);
    }
    var rem = out_len;
    var blk_ctr: u64 = 0;
    while rem > 0 {
        let words = compress(cur.input_cv[..], cur.blk_words[..], blk_ctr, cur.blk_len, cur.flags | ROOT);
        let take = if rem < 64 { rem } else { 64 };
        for i in take {
            let w = words[i >> 2];
            let shift: u32 = ((i & 3) * 8) as! u32;
            out.push(((w >> shift) & 0xff) as! u8);
        }
        rem -= take;
        blk_ctr += 1;
    }
}

// One-shot BLAKE3 32-byte digest.
fn sum256(data: const u8[:]) -> u8[32] {
    var h = Hasher { .. };
    init(h);
    update(h, data);
    var tmp: u8[>..] = [];
    finalize(h, 32, tmp);
    var out: u8[32] = [0; 32];
    for i in 32 { out[i] = tmp[i]; }
    return out;
}

// One-shot BLAKE3 keyed MAC (32-byte key -> 32-byte tag).
fn keyed_hash(key32: const u8[:], data: const u8[:], out: u8[:]) -> bool {
    if out.len != 32 { return false; }
    var h = Hasher { .. };
    if !init_keyed(h, key32) { return false; }
    update(h, data);
    var tmp: u8[>..] = [];
    finalize(h, 32, tmp);
    for i in 32 { out[i] = tmp[i]; }
    return true;
}

// One-shot BLAKE3 key derivation appending `out_len` derived key bytes to `out`.
fn derive_key(context: const u8[:], ikm: const u8[:], out_len: i64, out: u8[>..]&) {
    var h = Hasher { .. };
    init_derive_key(h, context);
    update(h, ikm);
    finalize(h, out_len, out);
}
