// The K standard library: `diag.fuzz` — pure-K deterministic property and
// structure-aware byte fuzzer (SplitMix64 PRNG, interesting-boundary mutator,
// splice/bitflip/insert/delete operators, and seed corpus) with formally
// verified budget and index invariants.

namespace fuzz;

import std;

const EDGE_MAP_SIZE: i64 = 4096;

struct FuzzRng {
    state: u64 = 0x9e3779b97f4a7c15,
}

// AFL-style 4 KiB edge-coverage bitmap (`prev_loc >> 1 ^ cur_loc`) for coverage-guided fuzzing.
struct EdgeMap {
    hits:     u8[4096] = [0; 4096],
    prev_loc: u64      = 0,
}

struct FuzzStats {
    execs:        i64 = 0,
    corpus_adds:  i64 = 0,
    unique_edges: i64 = 0,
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

// Map `(prev_loc, cur_loc)` into `[0, EDGE_MAP_SIZE)` using AFL edge hashing,
// formally proved in-bounds via isolated `by(bit_vector)`.
fn fuzz_edge_slot(prev_loc: u64, cur_loc: u64) -> i64
    ensures in_range: 0 <= result && result < EDGE_MAP_SIZE
{
    let h: u64 = ((prev_loc >> 1) ^ cur_loc) & 4095;
    ghost {
        prove((h & 4095) <= 4095) by(bit_vector);
    }
    return (h & 4095) as! i64;
}

// AFL power-of-2 hit-count bucketing (`0 -> 0`, positive -> non-zero bitmask).
fn fuzz_hit_bucket(cnt: u8) -> u8
    ensures bucket_ok: (cnt == 0 && result == 0) || (cnt > 0 && result >= 1)
{
    if cnt == 0 { return 0; }
    if cnt == 1 { return 1; }
    if cnt == 2 { return 2; }
    if cnt == 3 { return 4; }
    if cnt <= 7 { return 8; }
    if cnt <= 15 { return 16; }
    if cnt <= 31 { return 32; }
    if cnt <= 127 { return 64; }
    return 128;
}

fn edge_map_clear(m: EdgeMap&) {
    for i in EDGE_MAP_SIZE { m.hits[i] = 0; }
    m.prev_loc = 0;
}

fn edge_record(m: EdgeMap&, cur_loc: u64) {
    let slot = fuzz_edge_slot(m.prev_loc, cur_loc);
    if m.hits[slot] < 255 { m.hits[slot] += 1; }
    m.prev_loc = cur_loc;
}

// Merge bucketed edge hits from `run_map` into `global_map`.
// Returns the number of newly covered edge-bucket bits discovered in this run.
fn edge_merge_new(global_map: EdgeMap&, run_map: const EdgeMap&) -> i64 {
    var newly: i64 = 0;
    for i in EDGE_MAP_SIZE {
        let h = run_map.hits[i];
        if h > 0 {
            let b = fuzz_hit_bucket(h);
            if (global_map.hits[i] & b) == 0 {
                global_map.hits[i] = global_map.hits[i] | b;
                newly += 1;
            }
        }
    }
    return newly;
}

fn edge_covered_count(m: const EdgeMap&) -> i64 {
    var cnt: i64 = 0;
    for i in EDGE_MAP_SIZE {
        if m.hits[i] != 0 { cnt += 1; }
    }
    return cnt;
}

// AFL-style crossover splice between two corpus seeds followed by deterministic mutation.
fn corpus_splice(c: const Corpus&, r: FuzzRng&, max_len: i64, out: u8[>..]&) {
    if c.offs.len < 2 {
        mutate_bytes(corpus_pick(c, r), r, max_len, out);
        return;
    }
    let a = corpus_pick(c, r);
    let b = corpus_pick(c, r);
    var combined: u8[>..] = [];
    if a.len > 0 {
        let cut_a = fuzz_pick_index(rng_nonneg_i64(r), a.len) + 1;
        let take_a = fuzz_clamp_len(cut_a, max_len);
        if take_a > 0 { combined.append(a[0..take_a]); }
    }
    if b.len > 0 && combined.len < max_len {
        let cut_b = fuzz_pick_index(rng_nonneg_i64(r), b.len);
        let rem = max_len - combined.len;
        let avail_b = b.len - cut_b;
        let take_b = if avail_b < rem { avail_b } else { rem };
        if take_b > 0 { combined.append(b[cut_b..cut_b + take_b]); }
    }
    mutate_bytes(combined[..], r, max_len, out);
}

// Observe one fuzzer execution's edge map: promotes `input` into `c` iff new edge coverage was hit.
fn guided_observe(c: Corpus&, global_map: EdgeMap&, run_map: const EdgeMap&,
                  input: const u8[:], stats: FuzzStats&) -> bool {
    stats.execs += 1;
    let newly = edge_merge_new(global_map, run_map);
    if newly > 0 {
        corpus_add(c, input);
        stats.corpus_adds += 1;
        stats.unique_edges = edge_covered_count(global_map);
        return true;
    }
    return false;
}
