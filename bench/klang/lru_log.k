// 100% safe pure-K exact log-structured LRU (no ffi).
// Packs a 24-bit timestamp (0 = absent) and 8-bit hit delta into one u32 per
// key (8 MB for 2M keys). `type Key = u32 in slots` proves every key in the
// ring log is a valid index into `slots`, eliminating bounds checks across all
// 16-wide eviction and branchless final-walk loads.
import rng;
import std;

let N = 8000000;                         // BENCH_N
let CAP = N / 8;
let KEYS = CAP * 2;
let STAMP_MASK: u32 = 0xffffff;
let WINDOW = 16;

var slots: u32[>..] = [];
type Key = u32 in slots;

struct Carry { key: Key, blocks: i64 }

fn carry_add(carries: Carry[>..]&, key: Key) {
    for &c in carries {
        if c.key == key {
            c.blocks += 1;
            return;
        }
    }
    carries.push(Carry { key: key, blocks: 1 });
}

fn carry_clear(carries: Carry[>..]&, key: Key) {
    for &c in carries {
        if c.key == key {
            c.blocks = 0;
            return;
        }
    }
}

inline fn request(state: u64) -> u64 {
    let a = state % KEYS;
    return ((a * a) / KEYS) | (state & 0xf0000000000);
}

fn compact(log: Key[>..]&, rmask: i64, evict: u64, t: u64, count: i64) -> u64 {
    assert(log.len > 0 && (log.len & rmask) == 0);
    var live: Key[>..] = [];
    var cur = evict;
    while cur <= t {
        let cand = log[(cur as i64) & rmask];
        let w = slots[cand];
        if (w & STAMP_MASK) == (cur as u32) {
            live.push(cand);
        }
        cur++;
    }
    assert(live.len == count);
    var nt: u64 = 0;
    for k in live {
        nt++;
        let hi = slots[k] & 0xff000000;
        slots[k] = hi | (nt as u32);
        log[(nt as i64) & rmask] = k;
    }
    return nt;
}

fn main() {
    assert(N >= 8 && N <= 32000000);
    for i in KEYS { slots.push(0); }
    let ring = next_pow2(CAP * 2);
    let rmask = ring - 1;
    let zero = 0 as Key;
    var log: Key[>..] = [];
    for i in ring { log.push(zero); }
    assert(log.len == ring && (log.len & rmask) == 0);

    var carries: Carry[>..] = [];
    var count = 0;
    var hits = 0;
    var misses = 0;
    var removes = 0;
    var r: u64 = 12345;
    var t: u64 = 0;
    var evict: u64 = 1;

    var ev_cs: Key[16] = [zero; 16];
    var ev_base: u64 = 1;
    var ev_mask: u32 = 0;

    var pending: u64[WINDOW] = [0; WINDOW];
    let init = if N < WINDOW { N } else { WINDOW };
    for j in 0..init {
        r = xs_next(r);
        pending[j] = request(r);
    }

    for op in N {
        let j = op & (WINDOW - 1);
        let current = pending[j];
        if op + WINDOW < N {
            r = xs_next(r);
            pending[j] = request(r);
        }
        let key = (current & 0xffffffff) as Key;
        let w = slots[key];
        let st = w & STAMP_MASK;
        if (current >> 40) == 0 {
            if st != 0 {
                slots[key] = 0;
                if carries.len > 0 { carry_clear(carries, key); }
                count--;
                removes++;
            }
            continue;
        }
        if t - evict + 1 >= (ring as u64) || t >= 0xfffffe {
            t = compact(log, rmask, evict, t, count);
            evict = 1;
            ev_mask = 0;
        }
        t++;
        if st != 0 {
            hits++;
            var hi = w >> 24;
            if hi == 255 {
                carry_add(carries, key);
                hi = 0;
            } else {
                hi++;
            }
            slots[key] = (hi << 24) | (t as u32);
            log[(t as i64) & rmask] = key;
        } else {
            misses++;
            if count == CAP {
                var evicted = false;
                while !evicted {
                    if ev_mask != 0 {
                        let off = ctz(ev_mask) as u64;
                        ev_mask &= ev_mask - 1;
                        let victim = ev_cs[off as i64];
                        let et = (ev_base + off) as u32;
                        evict = if ev_mask != 0 { ev_base + (ctz(ev_mask) as u64) } else { ev_base + 16 };
                        if (slots[victim] & STAMP_MASK) == et {
                            slots[victim] = 0;
                            if carries.len > 0 { carry_clear(carries, victim); }
                            evicted = true;
                        }
                    } else if t - evict >= 16 {
                        ev_base = evict;
                        var ws: u32[16] = [0; 16];
                        for k in 16 {
                            ev_cs[k] = log[((ev_base + (k as u64)) as i64) & rmask];
                        }
                        for k in 16 {
                            ws[k] = slots[ev_cs[k]];
                        }
                        var mask: u32 = 0;
                        for k in 16 {
                            let live = if (ws[k] & STAMP_MASK) == ((ev_base + (k as u64)) as u32) { 1 as u32 } else { 0 as u32 };
                            mask |= live << (k as u32);
                        }
                        if mask != 0 {
                            let off = ctz(mask) as u64;
                            mask &= mask - 1;
                            ev_mask = mask;
                            evict = if mask != 0 { ev_base + (ctz(mask) as u64) } else { ev_base + 16 };
                            let victim = ev_cs[off as i64];
                            slots[victim] = 0;
                            if carries.len > 0 { carry_clear(carries, victim); }
                            evicted = true;
                        } else {
                            evict = ev_base + 16;
                        }
                    } else {
                        let cand = log[(evict as i64) & rmask];
                        let et = evict as u32;
                        evict++;
                        if (slots[cand] & STAMP_MASK) == et {
                            slots[cand] = 0;
                            if carries.len > 0 { carry_clear(carries, cand); }
                            evicted = true;
                        }
                    }
                }
            } else {
                count++;
            }
            slots[key] = t as u32;
            log[(t as i64) & rmask] = key;
        }
    }

    var walk: u64 = 0;
    var vals = 0;
    var cur = t;
    var rem = count;
    while rem > 0 && cur >= evict + 15 {
        var cs: Key[16] = [zero; 16];
        var ws: u32[16] = [0; 16];
        for k in 16 {
            cs[k] = log[((cur - (k as u64)) as i64) & rmask];
        }
        for k in 16 {
            ws[k] = slots[cs[k]];
        }
        for k in 16 {
            let cand = cs[k] as u64;
            let w = ws[k];
            let live = (w & STAMP_MASK) == ((cur - (k as u64)) as u32);
            walk = if live { walk * 31 + cand } else { walk };
            vals += if live { (cand % 1000) as i64 + (w >> 24) } else { 0 };
            rem -= if live { 1 } else { 0 };
        }
        cur -= 16;
    }
    while rem > 0 {
        let cand = log[(cur as i64) & rmask];
        let w = slots[cand];
        if (w & STAMP_MASK) == (cur as u32) {
            walk = walk * 31 + cand;
            vals += ((cand as u64) % 1000) as i64 + (w >> 24);
            rem--;
        }
        cur--;
    }
    for &c in carries {
        vals += c.blocks * 256;
    }
    print(hits);
    print(misses);
    print(removes);
    print(count);
    print(walk);
    print(vals);
}
