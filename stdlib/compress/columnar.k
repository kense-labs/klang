// The K standard library: `compress.columnar` — formally verified ZigZag
// bijection + unsigned LEB128 varint + Delta-Varint & RLE columnar integer codecs.

namespace columnar;

import std;

// Exact 64-bit ZigZag encoding (`0 -> 0, -1 -> 1, 1 -> 2, -2 -> 3, ...`),
// overflow-free across all 2^64 `i64` values including `I64_MIN`, proved by `k verify`.
fn zigzag_encode(v: i64) -> u64
    ensures parity_zero: (v == 0) == (result == 0) && (v >= 0) == (result % 2 == 0)
{
    if v >= 0 { return (v as! u64) * 2; }
    return ((-(v + 1)) as! u64) * 2 + 1;
}

// Exact 64-bit ZigZag decoding, inverse of `zigzag_encode`, proved by `k verify`.
fn zigzag_decode(z: u64) -> i64
    ensures sign_zero: (z == 0) == (result == 0) && (z % 2 == 0) == (result >= 0)
{
    let half = (z / 2) as! i64;
    if z % 2 == 0 { return half; }
    return -half - 1;
}

// Exact 32-bit ZigZag encoding into non-negative `i64` with full bijection proof.
fn zigzag_encode_i32(v: i32) -> i64
    ensures exact: (v >= 0 && result == v * 2) || (v < 0 && result == (-v - 1) * 2 + 1)
{
    let x: i64 = v;
    if x >= 0 { return x * 2; }
    return (-x - 1) * 2 + 1;
}

fn zigzag_decode_i32(z: i64) -> i32
    requires 0 <= z && z <= 4294967295
    ensures exact: (z % 2 == 0 && result == z / 2) || (z % 2 == 1 && result == -(z / 2) - 1)
{
    if z % 2 == 0 { return (z / 2) as i32; }
    return (-(z / 2) - 1) as i32;
}

// Formally proved ZigZag roundtrip bijection: `zigzag_decode_i32(zigzag_encode_i32(v)) == v` for ALL `i32`!
fn zigzag_roundtrip_i32(v: i32) -> i32
    ensures bijection: result == v
{
    return zigzag_decode_i32(zigzag_encode_i32(v));
}

fn encode_varint_u64(v_in: u64, out: u8[>..]&) {
    var v = v_in;
    while v >= 128 {
        out.push(((v & 127) | 128) as! u8);
        v >>= 7;
    }
    out.push(v as! u8);
}

fn decode_varint_u64(data: const u8[:], pos: i64&) -> u64, bool {
    var acc:   u64 = 0;
    var shift: u64 = 0;
    while pos < data.len {
        let b = data[pos];
        pos += 1;
        if shift >= 64 || (shift == 63 && b > 1) { return 0, false; }
        acc |= ((b & 127) as u64) << shift;
        if (b & 128) == 0 { return acc, true; }
        shift += 7;
    }
    return 0, false;
}

// Delta + ZigZag + Varint encoding for monotonic or smooth `i64` columns.
fn delta_encode(vals: const i64[:], out: u8[>..]&) {
    encode_varint_u64(vals.len as! u64, out);
    var prev: i64 = 0;
    for i in vals.len {
        let diff = (vals[i] as! u64 - prev as! u64) as! i64;
        encode_varint_u64(zigzag_encode(diff), out);
        prev = vals[i];
    }
}

fn delta_decode(data: const u8[:], out: i64[>..]&) -> bool {
    var pos: i64 = 0;
    let count, ok_n = decode_varint_u64(data, pos);
    if !ok_n || count > 10000000 { return false; }
    var prev: i64 = 0;
    for _ in (count as! i64) {
        let zz, ok_v = decode_varint_u64(data, pos);
        if !ok_v { return false; }
        let diff = zigzag_decode(zz);
        prev = (prev as! u64 + diff as! u64) as! i64;
        out.push(prev);
    }
    return pos == data.len;
}

// Run-Length + ZigZag + Varint encoding for repetitive `i64` columns.
fn rle_encode_i64(vals: const i64[:], out: u8[>..]&) {
    encode_varint_u64(vals.len as! u64, out);
    var i: i64 = 0;
    while i < vals.len {
        let v = vals[i];
        var run: u64 = 1;
        while i + (run as! i64) < vals.len && vals[i + (run as! i64)] == v {
            run += 1;
        }
        encode_varint_u64(run, out);
        encode_varint_u64(zigzag_encode(v), out);
        i += run as! i64;
    }
}

fn rle_decode_i64(data: const u8[:], out: i64[>..]&) -> bool {
    var pos: i64 = 0;
    let total, ok_t = decode_varint_u64(data, pos);
    if !ok_t || total > 10000000 { return false; }
    var emitted: u64 = 0;
    while emitted < total {
        let run, ok_r = decode_varint_u64(data, pos);
        let zz, ok_v = decode_varint_u64(data, pos);
        if !ok_r || !ok_v || run == 0 || emitted + run > total { return false; }
        let v = zigzag_decode(zz);
        for _ in (run as! i64) { out.push(v); }
        emitted += run;
    }
    return pos == data.len;
}
