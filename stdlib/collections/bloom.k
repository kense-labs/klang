// The K standard library: `collections.bloom`: Space-efficient Bloom Filter
// using Kirsch-Mitzenmacher double hashing (SipHash-2-4 + FNV-1a-64).

namespace bloom;

import std;
import hash;

const SIP_K0: u64 = 0x736f6d6570736575;
const SIP_K1: u64 = 0x646f72616e646f6d;

root struct Filter {
    bits:       u64[>..] = [],
    num_bits:   i64      = 0,
    num_hashes: i64      = 0,
    count:      i64      = 0,
}

fn bloom_valid_params(num_bits: i64, num_hashes: i64) -> bool
    ensures exact: result == (num_bits > 0 && num_hashes >= 1 && num_hashes <= 32)
{
    return num_bits > 0 && num_hashes >= 1 && num_hashes <= 32;
}

fn bloom_word_count(num_bits: i64) -> i64
    requires 1 <= num_bits && num_bits <= 1000000000
    ensures sufficient: result >= 1 && result * 64 >= num_bits && (result - 1) * 64 < num_bits
{
    return (num_bits + 63) / 64;
}

fn bloom_word_idx(idx: i64) -> i64
    requires 0 <= idx && idx <= 1000000000
    ensures exact: 0 <= result && result == idx / 64
{
    return idx >> 6;
}

fn bloom_bit_offset(idx: i64) -> i64
    requires 0 <= idx && idx <= 1000000000
    ensures bounded: 0 <= result && result < 64
{
    return idx & 63;
}

// Initialize a Bloom filter with `num_bits > 0` bits and `1 <= num_hashes <= 32` hash probes.
fn init(f: Filter&, num_bits: i64, num_hashes: i64) -> bool {
    if !bloom_valid_params(num_bits, num_hashes) { return false; }
    let words = bloom_word_count(num_bits);
    f.bits.resize(0);
    f.bits.resize(words, 0);
    f.num_bits = num_bits;
    f.num_hashes = num_hashes;
    f.count = 0;
    return true;
}

// Insert `key` into the Bloom filter.
fn add(f: Filter&, key: const u8[:]) {
    if f.num_bits <= 0 { return; }
    let h1 = hash::siphash24(SIP_K0, SIP_K1, key);
    let h2 = hash::fnv1a_64(key) | 1;
    let m: u64 = f.num_bits as! u64;
    for i in f.num_hashes {
        let idx: i64 = ((h1 + (i as! u64) * h2) % m) as! i64;
        let word = bloom_word_idx(idx);
        let bit: u64 = 1 << (bloom_bit_offset(idx) as! u64);
        f.bits[word] |= bit;
    }
    f.count += 1;
}

// Test whether `key` might be in the set (false positives possible, false negatives impossible).
fn might_contain(f: const Filter&, key: const u8[:]) -> bool {
    if f.num_bits <= 0 { return false; }
    let h1 = hash::siphash24(SIP_K0, SIP_K1, key);
    let h2 = hash::fnv1a_64(key) | 1;
    let m: u64 = f.num_bits as! u64;
    for i in f.num_hashes {
        let idx: i64 = ((h1 + (i as! u64) * h2) % m) as! i64;
        let word = bloom_word_idx(idx);
        let bit: u64 = 1 << (bloom_bit_offset(idx) as! u64);
        if (f.bits[word] & bit) == 0 { return false; }
    }
    return true;
}

// Merge `src` into `dst` (bitwise OR). Requires matching `num_bits` and `num_hashes`.
fn union_with(dst: Filter&, src: const Filter&) -> bool {
    if dst.num_bits != src.num_bits || dst.num_hashes != src.num_hashes { return false; }
    for i in dst.bits.len {
        dst.bits[i] |= src.bits[i];
    }
    dst.count += src.count;
    return true;
}

// Clear all bits and reset insertion count to zero.
fn clear(f: Filter&) {
    for i in f.bits.len { f.bits[i] = 0; }
    f.count = 0;
}

// Count the total number of set bits across the filter.
fn bit_count(f: const Filter&) -> i64 {
    var total: i64 = 0;
    for i in f.bits.len {
        var x = f.bits[i];
        while x != 0 {
            x &= x - 1;
            total += 1;
        }
    }
    return total;
}

// Fraction of set bits in [0.0, 1.0].
fn fill_ratio(f: const Filter&) -> f64 {
    if f.num_bits <= 0 { return 0.0; }
    return (bit_count(f) as f64) / f.num_bits;
}
