// The K standard library: `diag.fuzz` — pure-K deterministic property and
// structure-aware byte fuzzer (SplitMix64 PRNG, interesting-boundary mutator,
// splice/bitflip/insert/delete operators, and seed corpus) with formally
// verified budget and index invariants.

namespace fuzz;

import std;

struct FuzzRng {
    state: u64 = 0x9e3779b97f4a7c15,
}

root struct Corpus {
    pool: u8[>..]  = [],
    offs: i64[>..] = [],
    lens: i64[>..] = [],
}

fn fuzz_valid_budget(iters: i64, max_len: i64) -> bool
    ensures valid: result == (1 <= iters && iters <= 10000000 && 1 <= max_len && max_len <= 1048576)
{
    return 1 <= iters && iters <= 10000000 && 1 <= max_len && max_len <= 1048576;
}

fn fuzz_pick_index(raw: i64, len: i64) -> i64
    requires 0 <= raw && 1 <= len && len <= 1048576
    ensures in_bounds: 0 <= result && result < len
{
    return raw % len;
}

fn fuzz_clamp_len(n: i64, max_len: i64) -> i64
    requires 1 <= max_len && max_len <= 1048576
    ensures bounded: 0 <= result && result <= max_len
{
    if n < 0 { return 0; }
    if n > max_len { return max_len; }
    return n;
}

fn rng_init(seed: u64) -> FuzzRng {
    return FuzzRng { state: if seed == 0 { 0x9e3779b97f4a7c15 } else { seed } };
}

fn rng_u64(r: FuzzRng&) -> u64 {
    r.state += 0x9e3779b97f4a7c15;
    var z = r.state;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    return z ^ (z >> 31);
}

fn rng_nonneg_i64(r: FuzzRng&) -> i64 {
    return (rng_u64(r) & 0x7fffffffffffffff) as! i64;
}

fn interesting_u8(r: FuzzRng&) -> u8 {
    let lut: u8[8] = [0x00, 0x01, 0x0a, 0x0d, 0x20, 0x7f, 0x80, 0xff];
    return lut[fuzz_pick_index(rng_nonneg_i64(r), 8)];
}

fn corpus_add(c: Corpus&, seed: const u8[:]) {
    let off = c.pool.len;
    c.pool.append(seed);
    c.offs.push(off);
    c.lens.push(seed.len);
}

fn corpus_len(c: const Corpus&) -> i64 {
    return c.offs.len;
}

fn corpus_pick(c: const Corpus&, r: FuzzRng&) -> const u8[:] {
    let idx = fuzz_pick_index(rng_nonneg_i64(r), c.offs.len);
    let o = c.offs[idx];
    return c.pool[o..o + c.lens[idx]];
}

// Apply 1..4 deterministic mutations (bit-flip, interesting byte, insert, delete, truncate)
// into `out`, strictly respecting `max_len`.
fn mutate_bytes(seed: const u8[:], r: FuzzRng&, max_len: i64, out: u8[>..]&) {
    out.clear();
    let keep = fuzz_clamp_len(seed.len, max_len);
    if keep > 0 { out.append(seed[0..keep]); }
    let steps = 1 + fuzz_pick_index(rng_nonneg_i64(r), 4);
    for _ in steps {
        let op = fuzz_pick_index(rng_nonneg_i64(r), 5);
        if op == 0 && out.len > 0 {
            // Bit flip
            let idx = fuzz_pick_index(rng_nonneg_i64(r), out.len);
            let bit: u8 = (1 << (fuzz_pick_index(rng_nonneg_i64(r), 8) as! u8)) as! u8;
            out[idx] ^= bit;
        } else if op == 1 && out.len > 0 {
            // Replace with interesting boundary byte
            let idx = fuzz_pick_index(rng_nonneg_i64(r), out.len);
            out[idx] = interesting_u8(r);
        } else if op == 2 && out.len < max_len {
            // Append random or interesting byte
            out.push(interesting_u8(r));
        } else if op == 3 && out.len > 0 {
            // Delete last byte
            out.resize(out.len - 1);
        } else if out.len > 1 {
            // Truncate to random prefix
            let new_len = fuzz_pick_index(rng_nonneg_i64(r), out.len);
            out.resize(new_len);
        }
    }
}
