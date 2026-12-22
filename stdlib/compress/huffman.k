// The K standard library: `compress.huffman` — pure-K canonical Huffman
// table builder (with Kraft-McMillan validation), bitstream encoder, and
// decoder with formally verified bit-length and byte-count invariants.

namespace huffman;

import std;

const HUFF_MAX_BITS: i64 = 16;

struct CodeTable {
    lens:  u8[256]  = [0; 256],
    codes: u32[256] = [0; 256],
    max_b: i64      = 0,
}

fn huff_valid_bitlen(bits: i64) -> bool
    ensures valid: result == (1 <= bits && bits <= HUFF_MAX_BITS)
{
    return 1 <= bits && bits <= HUFF_MAX_BITS;
}

fn huff_kraft_weight(bits: i64) -> i64
    requires 1 <= bits && bits <= HUFF_MAX_BITS
    ensures pos: result >= 1
{
    return 1 << (HUFF_MAX_BITS - bits);
}

opaque spec fn huff_min_bytes(num_bits: nat) -> int {
    return (num_bits + 7) / 8;
}

broadcast proof fn huff_min_bytes_covers(num_bits: nat)
    ensures covers: huff_min_bytes(num_bits) * 8 >= num_bits
{
    reveal(huff_min_bytes);
}

fn huff_bytes_for_bits(num_bits: i64) -> i64
    requires 0 <= num_bits && num_bits <= 100000000
    ensures sufficient: result >= 0 && result * 8 >= num_bits && (num_bits == 0 || (result - 1) * 8 < num_bits) && huff_min_bytes(num_bits as nat) * 8 >= num_bits
{
    ghost {
        broadcast use huff_min_bytes_covers;
    }
    return (num_bits + 7) / 8;
}

fn build_canonical(bit_lens: const u8[:], tbl: CodeTable&) -> bool {
    if bit_lens.len != 256 { return false; }
    var bl_count: i64[17] = [0; 17];
    var kraft:    i64     = 0;
    var max_b:    i64     = 0;
    for sym in 256 {
        let bl: i64 = bit_lens[sym];
        tbl.lens[sym] = bit_lens[sym];
        tbl.codes[sym] = 0;
        if bl > 0 {
            if !huff_valid_bitlen(bl) { return false; }
            bl_count[bl] += 1;
            kraft += huff_kraft_weight(bl);
            if bl > max_b { max_b = bl; }
        }
    }
    if max_b == 0 || kraft > 65536 { return false; }
    var next_code: u32[17] = [0; 17];
    var code:      u32     = 0;
    for bits in 1..17 {
        code = (code + (bl_count[bits - 1] as! u32)) << 1;
        next_code[bits] = code;
    }
    for sym in 256 {
        let bl: i64 = tbl.lens[sym];
        if bl > 0 {
            tbl.codes[sym] = next_code[bl];
            next_code[bl] += 1;
        }
    }
    tbl.max_b = max_b;
    return true;
}

fn encode(tbl: const CodeTable&, src: const u8[:], out: u8[>..]&, bit_count_out: i64&) -> bool {
    var acc:   u32 = 0;
    var nbits: i64 = 0;
    var total: i64 = 0;
    for b in src {
        let sym: i64 = b;
        let bl:  i64 = tbl.lens[sym];
        if bl == 0 { return false; }
        let c = tbl.codes[sym];
        var shift = bl - 1;
        while shift >= 0 {
            acc = (acc << 1) | ((c >> (shift as! u32)) & 1);
            nbits += 1;
            total += 1;
            if nbits == 8 {
                out.push((acc & 0xFF) as! u8);
                acc = 0;
                nbits = 0;
            }
            shift -= 1;
        }
    }
    if nbits > 0 {
        out.push(((acc << ((8 - nbits) as! u32)) & 0xFF) as! u8);
    }
    bit_count_out = total;
    return true;
}

fn decode(tbl: const CodeTable&, src: const u8[:], total_bits: i64, out: u8[>..]&) -> bool {
    if total_bits < 0 || huff_bytes_for_bits(total_bits) > src.len { return false; }
    var code: u32 = 0;
    var len:  i64 = 0;
    for bi in total_bits {
        let byte_v = src[bi / 8];
        let bit: u32 = (byte_v >> ((7 - (bi % 8)) as! u32)) & 1;
        code = (code << 1) | bit;
        len += 1;
        var matched = false;
        for sym in 256 {
            if tbl.lens[sym] == len && tbl.codes[sym] == code {
                out.push(sym as! u8);
                code = 0;
                len = 0;
                matched = true;
                break;
            }
        }
        if !matched && len >= tbl.max_b { return false; }
    }
    return len == 0;
}
