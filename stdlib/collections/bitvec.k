// The K standard library: `collections.bitvec` — pure-K dense dynamic bit-vector
// with popcount, rank1, select1, and bitwise set algebra, backed by formally
// verified word/bit addressing invariants.

namespace bitvec;

import std;

root struct BitVec {
    words: u64[>..] = [],
    nbits: i64      = 0,
}

fn bv_word_index(bit_idx: i64) -> i64
    requires 0 <= bit_idx && bit_idx <= 1000000000
    ensures exact: result == bit_idx / 64 && result >= 0
{
    return bit_idx / 64;
}

fn bv_bit_offset(bit_idx: i64) -> i64
    requires 0 <= bit_idx && bit_idx <= 1000000000
    ensures in_word: 0 <= result && result < 64
{
    return bit_idx % 64;
}

fn bv_words_needed(nbits: i64) -> i64
    requires 0 <= nbits && nbits <= 1000000000
    ensures covers: result * 64 >= nbits && result >= 0
{
    return (nbits + 63) / 64;
}

fn init(bv: BitVec&, nbits: i64) {
    let n = if nbits > 0 { nbits } else { 0 };
    bv.words.clear();
    bv.nbits = n;
    let nw = bv_words_needed(n);
    for _ in nw { bv.words.push(0); }
}

fn len(bv: const BitVec&) -> i64 {
    return bv.nbits;
}

fn set(bv: BitVec&, idx: i64) -> bool {
    if idx < 0 || idx >= bv.nbits { return false; }
    let w = bv_word_index(idx);
    let b = bv_bit_offset(idx) as u64;
    bv.words[w] |= (1 as u64) << b;
    return true;
}

fn clear(bv: BitVec&, idx: i64) -> bool {
    if idx < 0 || idx >= bv.nbits { return false; }
    let w = bv_word_index(idx);
    let b = bv_bit_offset(idx) as u64;
    bv.words[w] &= ~((1 as u64) << b);
    return true;
}

fn toggle(bv: BitVec&, idx: i64) -> bool {
    if idx < 0 || idx >= bv.nbits { return false; }
    let w = bv_word_index(idx);
    let b = bv_bit_offset(idx) as u64;
    bv.words[w] ^= (1 as u64) << b;
    return true;
}

fn get(bv: const BitVec&, idx: i64) -> bool {
    if idx < 0 || idx >= bv.nbits { return false; }
    let w = bv_word_index(idx);
    let b = bv_bit_offset(idx) as u64;
    return ((bv.words[w] >> b) & 1) != 0;
}

fn popcount_u64(v: u64) -> i64 {
    var x = v;
    var c: i64 = 0;
    while x != 0 {
        x &= x - 1;
        c += 1;
    }
    return c;
}

fn popcount(bv: const BitVec&) -> i64 {
    var total: i64 = 0;
    for i in bv.words.len { total += popcount_u64(bv.words[i]); }
    return total;
}

// Count set bits in `[0..end_idx)`.
fn rank1(bv: const BitVec&, end_idx: i64) -> i64 {
    let lim = if end_idx < 0 { 0 } else if end_idx > bv.nbits { bv.nbits } else { end_idx };
    let full_w = bv_word_index(lim);
    let rem_b = bv_bit_offset(lim);
    var total: i64 = 0;
    for i in full_w { total += popcount_u64(bv.words[i]); }
    if rem_b > 0 {
        let mask: u64 = ((1 as u64) << (rem_b as u64)) - 1;
        total += popcount_u64(bv.words[full_w] & mask);
    }
    return total;
}

// Return bit index of the k-th set bit (0-indexed), or -1 if fewer than `k + 1` set bits exist.
fn select1(bv: const BitVec&, k: i64) -> i64 {
    if k < 0 { return -1; }
    var rem = k;
    for wi in bv.words.len {
        let w = bv.words[wi];
        let pc = popcount_u64(w);
        if rem < pc {
            for bi in 64 {
                if ((w >> (bi as u64)) & 1) != 0 {
                    if rem == 0 { return wi * 64 + bi; }
                    rem -= 1;
                }
            }
        }
        rem -= pc;
    }
    return -1;
}

fn and_with(dst: BitVec&, other: const BitVec&) {
    let n = if dst.words.len < other.words.len { dst.words.len } else { other.words.len };
    for i in n { dst.words[i] &= other.words[i]; }
}

fn or_with(dst: BitVec&, other: const BitVec&) {
    let n = if dst.words.len < other.words.len { dst.words.len } else { other.words.len };
    for i in n { dst.words[i] |= other.words[i]; }
}
