// The K standard library: `crypto.argon2`: RFC 9106 Argon2id / Argon2i / Argon2d
// memory-hard password hashing and key derivation with PHC string encode/verify.

namespace argon2;

import std;
import base64;
import crypto.blake2b;

const TYPE_D:  u32 = 0;
const TYPE_I:  u32 = 1;
const TYPE_ID: u32 = 2;
const VERSION: u32 = 0x13;

struct Params {
    variant:     u32 = TYPE_ID,
    mem_kib:     u32 = 65536,
    iterations:  u32 = 3,
    parallelism: u32 = 1,
    tag_len:     i64 = 32,
}

fn rotr64(x: u64, n: u32) -> u64 {
    return (x >> n) | (x << (64 - n));
}

fn put_le32(dst: u8[:], off: i64, v: u32) {
    dst[off] = (v & 0xff) as! u8;
    dst[off + 1] = ((v >> 8) & 0xff) as! u8;
    dst[off + 2] = ((v >> 16) & 0xff) as! u8;
    dst[off + 3] = ((v >> 24) & 0xff) as! u8;
}

fn load_le64(src: const u8[:], off: i64) -> u64 {
    var v: u64 = 0;
    for i in 8 {
        let b: u64 = src[off + i];
        v |= b << (i * 8);
    }
    return v;
}

fn store_le64(dst: u8[:], off: i64, v: u64) {
    for i in 8 {
        dst[off + i] = ((v >> (i * 8)) & 0xff) as! u8;
    }
}

// RFC 9106 §3.6: BlaMka quarter-round GB(a, b, c, d).
fn gb(v: u64[:], ia: i64, ib: i64, ic: i64, id: i64) {
    var a = v[ia];
    var b = v[ib];
    var c = v[ic];
    var d = v[id];
    a = a + b + 2 * (a & 0xffffffff) * (b & 0xffffffff);
    d = rotr64(d ^ a, 32);
    c = c + d + 2 * (c & 0xffffffff) * (d & 0xffffffff);
    b = rotr64(b ^ c, 24);
    a = a + b + 2 * (a & 0xffffffff) * (b & 0xffffffff);
    d = rotr64(d ^ a, 16);
    c = c + d + 2 * (c & 0xffffffff) * (d & 0xffffffff);
    b = rotr64(b ^ c, 63);
    v[ia] = a;
    v[ib] = b;
    v[ic] = c;
    v[id] = d;
}

// RFC 9106 §3.5: Permutation P on 16 u64 words selected via index table.
fn permute_p(z: u64[:], idx: const i64[16]) {
    gb(z, idx[0], idx[4], idx[8], idx[12]);
    gb(z, idx[1], idx[5], idx[9], idx[13]);
    gb(z, idx[2], idx[6], idx[10], idx[14]);
    gb(z, idx[3], idx[7], idx[11], idx[15]);
    gb(z, idx[0], idx[5], idx[10], idx[15]);
    gb(z, idx[1], idx[6], idx[11], idx[12]);
    gb(z, idx[2], idx[7], idx[8], idx[13]);
    gb(z, idx[3], idx[4], idx[9], idx[14]);
}

// RFC 9106 §3.5: Compression function G(X, Y) -> out (128 u64s).
// If `xor_into` is true, XORs the result into `out` instead of overwriting.
fn compress_g(x: const u64[:], y: const u64[:], out: u64[:], xor_into: bool) {
    var r: u64[128] = [0; 128];
    var z: u64[128] = [0; 128];
    for i in 128 {
        let t = x[i] ^ y[i];
        r[i] = t;
        z[i] = t;
    }
    // 8 rows of 16 words.
    for row in 8 {
        let base = row * 16;
        let idx: i64[16] = [
            base, base + 1, base + 2, base + 3,
            base + 4, base + 5, base + 6, base + 7,
            base + 8, base + 9, base + 10, base + 11,
            base + 12, base + 13, base + 14, base + 15,
        ];
        permute_p(z[..], idx);
    }
    // 8 columns of 8 adjacent word pairs.
    for col in 8 {
        let c = col * 2;
        let idx: i64[16] = [
            c, c + 1, 16 + c, 17 + c,
            32 + c, 33 + c, 48 + c, 49 + c,
            64 + c, 65 + c, 80 + c, 81 + c,
            96 + c, 97 + c, 112 + c, 113 + c,
        ];
        permute_p(z[..], idx);
    }
    if xor_into {
        for i in 128 { out[i] ^= r[i] ^ z[i]; }
    } else {
        for i in 128 { out[i] = r[i] ^ z[i]; }
    }
}

// RFC 9106 §3.3: Variable-length hash H'(X, tag_len).
fn h_prime(msg: const u8[:], tag_len: i64, out: u8[>..]&) {
    var prefix: u8[4] = [0; 4];
    put_le32(prefix[..], 0, tag_len as! u32);
    let empty_key: u8[0] = [];
    if tag_len <= 64 {
        var st = blake2b::State { .. };
        assert(blake2b::init(st, tag_len, empty_key[..]));
        blake2b::update(st, prefix[..]);
        blake2b::update(st, msg);
        blake2b::final(st, out);
        return;
    }
    var v_prev: u8[>..] = [];
    var st = blake2b::State { .. };
    assert(blake2b::init(st, 64, empty_key[..]));
    blake2b::update(st, prefix[..]);
    blake2b::update(st, msg);
    blake2b::final(st, v_prev);
    out.append(v_prev[0..32]);

    let r = (tag_len + 31) / 32 - 2;
    var v_cur: u8[>..] = [];
    var i:     i64     = 2;
    while i <= r {
        v_cur.resize(0);
        assert(blake2b::hash(v_prev[..], empty_key[..], 64, v_cur));
        out.append(v_cur[0..32]);
        v_prev.resize(0);
        v_prev.append(v_cur[..]);
        i += 1;
    }
    let rem = tag_len - 32 * r;
    v_cur.resize(0);
    assert(blake2b::hash(v_prev[..], empty_key[..], rem, v_cur));
    out.append(v_cur[..]);
}

fn next_addresses(addr_blk: u64[:], input_blk: u64[:]) {
    var zero: u64[128] = [0; 128];
    var tmp:  u64[128] = [0; 128];
    input_blk[6] += 1;
    compress_g(zero[..], input_blk, tmp[..], false);
    compress_g(zero[..], tmp[..], addr_blk, false);
}

fn update_le32(st: blake2b::State&, v: u32) {
    var buf: u8[4] = [0; 4];
    put_le32(buf[..], 0, v);
    blake2b::update(st, buf[..]);
}

fn update_len_bytes(st: blake2b::State&, data: const u8[:]) {
    update_le32(st, data.len as! u32);
    if data.len > 0 { blake2b::update(st, data); }
}

// RFC 9106 Argon2 key derivation with optional secret key and associated data.
// Appends `params.tag_len` bytes to `out` on success.
fn derive_ext(password: const u8[:], salt: const u8[:], secret: const u8[:],
              ad: const u8[:], params: Params, out: u8[>..]&) -> bool {
    if params.variant > TYPE_ID { return false; }
    if params.parallelism < 1 || params.iterations < 1 { return false; }
    if params.mem_kib < 8 * params.parallelism { return false; }
    if params.tag_len < 4 || salt.len < 8 { return false; }

    let p:       i64 = params.parallelism;
    let t:       i64 = params.iterations;
    let m_kib:   i64 = params.mem_kib;
    let m_prime: i64 = 4 * p * (m_kib / (4 * p));
    let q:       i64 = m_prime / p;
    let seg_len: i64 = q / 4;

    // Initial 64-byte hash H_0.
    let empty_key: u8[0] = [];
    var st = blake2b::State { .. };
    assert(blake2b::init(st, 64, empty_key[..]));
    update_le32(st, params.parallelism);
    update_le32(st, params.tag_len as! u32);
    update_le32(st, params.mem_kib);
    update_le32(st, params.iterations);
    update_le32(st, VERSION);
    update_le32(st, params.variant);
    update_len_bytes(st, password);
    update_len_bytes(st, salt);
    update_len_bytes(st, secret);
    update_len_bytes(st, ad);
    var h0: u8[>..] = [];
    blake2b::final(st, h0);

    // Allocate memory matrix: m_prime blocks * 128 u64 words.
    var mem: u64[>..] = [];
    mem.resize(m_prime * 128, 0);

    // Initialize first two blocks of every lane.
    var seed: u8[72] = [0; 72];
    for i in 64 { seed[i] = h0[i]; }
    var blk_bytes: u8[>..] = [];
    for lane in p {
        put_le32(seed[..], 68, lane as! u32);
        for bidx in 2 {
            put_le32(seed[..], 64, bidx as! u32);
            blk_bytes.resize(0);
            h_prime(seed[..], 1024, blk_bytes);
            let off = (lane * q + bidx) * 128;
            for w in 128 {
                mem[off + w] = load_le64(blk_bytes[..], w * 8);
            }
        }
    }

    // Fill memory slices across `t` passes.
    var input_blk: u64[128] = [0; 128];
    var addr_blk:  u64[128] = [0; 128];
    for pass in t {
        for sl in 4 {
            for lane in p {
                let data_indep = params.variant == TYPE_I ||
                                 (params.variant == TYPE_ID && pass == 0 && sl < 2);
                let start_idx: i64 = if pass == 0 && sl == 0 { 2 } else { 0 };
                if data_indep {
                    for w in 128 { input_blk[w] = 0; }
                    input_blk[0] = pass as! u64;
                    input_blk[1] = lane as! u64;
                    input_blk[2] = sl as! u64;
                    input_blk[3] = m_prime as! u64;
                    input_blk[4] = t as! u64;
                    input_blk[5] = params.variant;
                    input_blk[6] = 0;
                    if start_idx > 0 {
                        next_addresses(addr_blk[..], input_blk[..]);
                    }
                }
                var idx = start_idx;
                while idx < seg_len {
                    let cur_col = sl * seg_len + idx;
                    let prev_col = if cur_col == 0 { q - 1 } else { cur_col - 1 };
                    let prev_off = (lane * q + prev_col) * 128;
                    var prand: u64 = 0;
                    if data_indep {
                        if idx % 128 == 0 {
                            next_addresses(addr_blk[..], input_blk[..]);
                        }
                        prand = addr_blk[idx % 128];
                    } else {
                        prand = mem[prev_off];
                    }
                    let j1: u64 = prand & 0xffffffff;
                    let j2: u64 = prand >> 32;
                    let ref_lane: i64 = if pass == 0 && sl == 0 {
                        lane
                    } else {
                        (j2 % (p as! u64)) as! i64
                    };

                    var area: i64 = 0;
                    if pass == 0 {
                        if sl == 0 {
                            area = idx - 1;
                        } else if ref_lane == lane {
                            area = sl * seg_len + idx - 1;
                        } else {
                            area = sl * seg_len - (if idx == 0 { 1 } else { 0 });
                        }
                    } else if ref_lane == lane {
                        area = q - seg_len + idx - 1;
                    } else {
                        area = q - seg_len - (if idx == 0 { 1 } else { 0 });
                    }

                    let area_u:  u64 = area as! u64;
                    let x_val:   u64 = (j1 * j1) >> 32;
                    let y_val:   u64 = (area_u * x_val) >> 32;
                    let rel_pos: i64 = (area_u - 1 - y_val) as! i64;
                    let start_pos: i64 = if pass != 0 && sl != 3 {
                        (sl + 1) * seg_len
                    } else {
                        0
                    };
                    let ref_col = (start_pos + rel_pos) % q;
                    let ref_off = (ref_lane * q + ref_col) * 128;
                    let cur_off = (lane * q + cur_col) * 128;
                    compress_g(mem[prev_off..prev_off + 128],
                               mem[ref_off..ref_off + 128],
                               mem[cur_off..cur_off + 128],
                               pass > 0);
                    idx += 1;
                }
            }
        }
    }

    // Finalize: XOR the last block of every lane, serialize LE, then apply H'.
    var final_blk: u64[128] = [0; 128];
    for lane in p {
        let off = (lane * q + q - 1) * 128;
        for w in 128 { final_blk[w] ^= mem[off + w]; }
    }
    var final_bytes: u8[1024] = [0; 1024];
    for w in 128 { store_le64(final_bytes[..], w * 8, final_blk[w]); }
    h_prime(final_bytes[..], params.tag_len, out);
    return true;
}

// Derive key without secret or associated data.
fn derive(password: const u8[:], salt: const u8[:], params: Params, out: u8[>..]&) -> bool {
    let empty: u8[0] = [];
    return derive_ext(password, salt, empty[..], empty[..], params, out);
}

fn append_u32_dec(v: u32, out: u8[>..]&) {
    var digits: u8[10] = [0; 10];
    var n:      i64    = 0;
    var x = v;
    while x > 0 {
        digits[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(digits[n]);
    }
}

fn b64_encode_nopad(src: const u8[:], out: u8[>..]&) {
    var tmp: u8[>..] = [];
    base64::encode(tmp, src);
    var end = tmp.len;
    while end > 0 && tmp[end - 1] == '=' { end -= 1; }
    out.append(tmp[0..end]);
}

fn b64_decode_nopad(src: const u8[:], out: u8[>..]&) -> bool {
    if src.len == 0 || src.len % 4 == 1 { return false; }
    var padded: u8[>..] = [];
    padded.append(src);
    while padded.len % 4 != 0 { padded.push('='); }
    return base64::decode_strict(out, padded[..]);
}

// Encode an Argon2 hash in PHC string format:
// `$argon2id$v=19$m=<m>,t=<t>,p=<p>$<b64-salt>$<b64-hash>`
fn encode_phc(password: const u8[:], salt: const u8[:], params: Params, out: u8[>..]&) -> bool {
    var tag: u8[>..] = [];
    if !derive(password, salt, params, tag) { return false; }
    if params.variant == TYPE_D {
        out.append("$argon2d$v=19$m=");
    } else if params.variant == TYPE_I {
        out.append("$argon2i$v=19$m=");
    } else {
        out.append("$argon2id$v=19$m=");
    }
    append_u32_dec(params.mem_kib, out);
    out.append(",t=");
    append_u32_dec(params.iterations, out);
    out.append(",p=");
    append_u32_dec(params.parallelism, out);
    out.push('$');
    b64_encode_nopad(salt, out);
    out.push('$');
    b64_encode_nopad(tag[..], out);
    return true;
}

fn parse_u32_field(s: const u8[:], pos: i64&, stop: u8, val: u32&) -> bool {
    var acc:    u64 = 0;
    var digits: i64 = 0;
    while pos < s.len && s[pos] != stop {
        let c = s[pos];
        if c < '0' || c > '9' { return false; }
        acc = acc * 10 + (c - '0');
        if acc > 0xffffffff { return false; }
        digits += 1;
        pos += 1;
    }
    if digits == 0 { return false; }
    val = acc as! u32;
    return true;
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

// Verify a password against an Argon2 PHC string using constant-time comparison.
fn verify_phc(password: const u8[:], phc: const u8[:]) -> bool {
    if phc.len < 20 || phc[0] != '$' { return false; }
    // Split 5 `$`-prefixed fields: variant, version, params, salt, hash.
    var cuts: i64[6] = [0; 6];
    var nf:   i64    = 0;
    for i in phc.len {
        if phc[i] == '$' {
            if nf >= 5 { return false; }
            cuts[nf] = i;
            nf += 1;
        }
    }
    if nf != 5 { return false; }
    cuts[5] = phc.len;

    let var_s = phc[cuts[0] + 1..cuts[1]];
    var variant: u32 = TYPE_ID;
    if bytes_eq(var_s, "argon2d") {
        variant = TYPE_D;
    } else if bytes_eq(var_s, "argon2i") {
        variant = TYPE_I;
    } else if bytes_eq(var_s, "argon2id") {
        variant = TYPE_ID;
    } else {
        return false;
    }
    if !bytes_eq(phc[cuts[1] + 1..cuts[2]], "v=19") { return false; }

    let ps = phc[cuts[2] + 1..cuts[3]];
    var pos: i64 = 0;
    if ps.len < 11 || ps[0] != 'm' || ps[1] != '=' { return false; }
    pos = 2;
    var mem_kib: u32 = 0;
    if !parse_u32_field(ps, pos, ',', mem_kib) { return false; }
    if pos + 3 > ps.len || ps[pos] != ',' || ps[pos + 1] != 't' || ps[pos + 2] != '=' { return false; }
    pos += 3;
    var iters: u32 = 0;
    if !parse_u32_field(ps, pos, ',', iters) { return false; }
    if pos + 3 > ps.len || ps[pos] != ',' || ps[pos + 1] != 'p' || ps[pos + 2] != '=' { return false; }
    pos += 3;
    var lanes: u32 = 0;
    if !parse_u32_field(ps, pos, '$', lanes) || pos != ps.len { return false; }

    var salt:     u8[>..] = [];
    var expected: u8[>..] = [];
    if !b64_decode_nopad(phc[cuts[3] + 1..cuts[4]], salt) { return false; }
    if !b64_decode_nopad(phc[cuts[4] + 1..cuts[5]], expected) { return false; }

    let params = Params {
        variant:     variant,
        mem_kib:     mem_kib,
        iterations:  iters,
        parallelism: lanes,
        tag_len:     expected.len,
    };
    var computed: u8[>..] = [];
    if !derive(password, salt[..], params, computed) { return false; }
    var diff: u8 = 0;
    for i in expected.len { diff |= computed[i] ^ expected[i]; }
    return diff == 0;
}
