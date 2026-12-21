// The K standard library: `hash`: pure-K checksums and keyed hashing:
//   - CRC-32 (IEEE 802.3 / ISO 3309 / Ethernet / Gzip / ZIP)
//   - CRC-32C (Castagnoli: storage, Parquet, RocksDB, gRPC, NVMe)
//   - Adler-32 (RFC 1950 zlib checksum)
//   - FNV-1a 64-bit (fast non-cryptographic hash)
//   - SipHash-2-4 (Aumasson-Bernstein keyed DoS-resistant 64-bit PRF)

namespace hash;

import std;

// ============================================================================
// CRC-32 (IEEE 802.3, reflected polynomial 0xEDB88320)
// ============================================================================

const CRC32_IEEE_NIB: u32[16] = [
    0x00000000, 0x1db71064, 0x3b6e20c8, 0x26d930ac,
    0x76dc4190, 0x6b6b51f4, 0x4db26158, 0x5005713c,
    0xedb88320, 0xf00f9344, 0xd6d6a3e8, 0xcb61b38c,
    0x9b64c2b0, 0x86d3d2d4, 0xa00ae278, 0xbdbdf21c,
];

struct Crc32 {
    state: u32 = 0xffffffff,
}

fn crc32_init() -> Crc32
    ensures init_val: result.state == 0xffffffff
{ return Crc32 { .. }; }

fn crc32_update(st: Crc32&, data: const u8[:]) {
    var c = st.state;
    for i in data.len {
        c ^= data[i];
        c = (c >> 4) ^ CRC32_IEEE_NIB[(c & 0x0f) as i64];
        c = (c >> 4) ^ CRC32_IEEE_NIB[(c & 0x0f) as i64];
    }
    st.state = c;
}

fn crc32_final(st: Crc32) -> u32 { return st.state ^ 0xffffffff; }

fn crc32(data: const u8[:]) -> u32 {
    var st = crc32_init();
    crc32_update(st, data);
    return crc32_final(st);
}

// ============================================================================
// CRC-32C (Castagnoli, reflected polynomial 0x82F63B78)
// ============================================================================

const CRC32C_NIB: u32[16] = [
    0x00000000, 0x105ec76f, 0x20bd8ede, 0x30e349b1,
    0x417b1dbc, 0x5125dad3, 0x61c69362, 0x7198540d,
    0x82f63b78, 0x92a8fc17, 0xa24bb5a6, 0xb21572c9,
    0xc38d26c4, 0xd3d3e1ab, 0xe330a81a, 0xf36e6f75,
];

struct Crc32c {
    state: u32 = 0xffffffff,
}

fn crc32c_init() -> Crc32c
    ensures init_val: result.state == 0xffffffff
{ return Crc32c { .. }; }

fn crc32c_update(st: Crc32c&, data: const u8[:]) {
    var c = st.state;
    for i in data.len {
        c ^= data[i];
        c = (c >> 4) ^ CRC32C_NIB[(c & 0x0f) as i64];
        c = (c >> 4) ^ CRC32C_NIB[(c & 0x0f) as i64];
    }
    st.state = c;
}

fn crc32c_final(st: Crc32c) -> u32 { return st.state ^ 0xffffffff; }

fn crc32c(data: const u8[:]) -> u32 {
    var st = crc32c_init();
    crc32c_update(st, data);
    return crc32c_final(st);
}

// ============================================================================
// Adler-32 (RFC 1950, modulus 65521 with deferred NMAX=5552 reduction)
// ============================================================================

struct Adler32 {
    s1: u32 = 1,
    s2: u32 = 0,
}

fn adler32_init() -> Adler32
    ensures init_val: result.s1 == 1 && result.s2 == 0
{ return Adler32 { .. }; }

fn adler32_update(st: Adler32&, data: const u8[:]) {
    var a = st.s1;
    var b = st.s2;
    var pos: i64 = 0;
    while pos < data.len {
        let rem = data.len - pos;
        let chunk = if rem > 5552 { 5552 } else { rem };
        for i in chunk {
            a += data[pos + i];
            b += a;
        }
        a %= 65521;
        b %= 65521;
        pos += chunk;
    }
    st.s1 = a;
    st.s2 = b;
}

fn adler32_final(st: Adler32) -> u32 { return (st.s2 << 16) | st.s1; }

fn adler32(data: const u8[:]) -> u32 {
    var st = adler32_init();
    adler32_update(st, data);
    return adler32_final(st);
}

// ============================================================================
// FNV-1a 64-bit
// ============================================================================

struct Fnv1a64 {
    state: u64 = 0xcbf29ce484222325,
}

fn fnv1a_init() -> Fnv1a64
    ensures init_val: result.state == 0xcbf29ce484222325
{ return Fnv1a64 { .. }; }

fn fnv1a_update(st: Fnv1a64&, data: const u8[:]) {
    var h = st.state;
    for i in data.len {
        h ^= data[i];
        h *= 0x100000001b3;
    }
    st.state = h;
}

fn fnv1a_final(st: Fnv1a64) -> u64
    ensures exact: result == st.state
{ return st.state; }

fn fnv1a_64(data: const u8[:]) -> u64 {
    var st = fnv1a_init();
    fnv1a_update(st, data);
    return fnv1a_final(st);
}

// ============================================================================
// SipHash-2-4 (Aumasson-Bernstein, keyed DoS-resistant 64-bit hash)
// ============================================================================

inline fn sip_round(v0: u64&, v1: u64&, v2: u64&, v3: u64&) {
    v0 += v1; v1 = rotl(v1, 13); v1 ^= v0; v0 = rotl(v0, 32);
    v2 += v3; v3 = rotl(v3, 16); v3 ^= v2;
    v0 += v3; v3 = rotl(v3, 21); v3 ^= v0;
    v2 += v1; v1 = rotl(v1, 17); v1 ^= v2; v2 = rotl(v2, 32);
}

fn sip_le64(data: const u8[:], off: i64) -> u64 {
    return data[off] | ((data[off + 1] as u64) << 8) |
           ((data[off + 2] as u64) << 16) | ((data[off + 3] as u64) << 24) |
           ((data[off + 4] as u64) << 32) | ((data[off + 5] as u64) << 40) |
           ((data[off + 6] as u64) << 48) | ((data[off + 7] as u64) << 56);
}

fn siphash24(k0: u64, k1: u64, data: const u8[:]) -> u64 {
    var v0: u64 = 0x736f6d6570736575 ^ k0;
    var v1: u64 = 0x646f72616e646f6d ^ k1;
    var v2: u64 = 0x6c7967656e657261 ^ k0;
    var v3: u64 = 0x7465646279746573 ^ k1;

    var pos: i64 = 0;
    while pos + 8 <= data.len {
        let m = sip_le64(data, pos);
        v3 ^= m;
        sip_round(v0, v1, v2, v3);
        sip_round(v0, v1, v2, v3);
        v0 ^= m;
        pos += 8;
    }

    var b: u64 = ((data.len as! u64) & 0xff) << 56;
    let rem = data.len - pos;
    for i in rem {
        b |= (data[pos + i] as u64) << ((i * 8) as u64);
    }
    v3 ^= b;
    sip_round(v0, v1, v2, v3);
    sip_round(v0, v1, v2, v3);
    v0 ^= b;

    v2 ^= 0xff;
    for r in 4 { sip_round(v0, v1, v2, v3); }
    return v0 ^ v1 ^ v2 ^ v3;
}
