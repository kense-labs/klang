// Slot 1 closes the list. A zero predecessor marks an absent key.
// Keep the value alongside the link used by the forward cursor.
import rng;
import ffi;

let N = 8000000;                         // BENCH_N
let CAP = N / 8;
let KEYS = CAP * 2;

let SLOTS = KEYS + 2;
let WINDOW = 8;

// Only immutable request data goes into the ring. A key fits in the
// low 32 bits. Keep the original four invalidation bits at 40..43.
inline fn request(state: u64) -> u64 {
    let a = xs_mod(state, KEYS);
    return ((a * a) / KEYS) as u64 | (state & 0xf0000000000);
}

inline fn prev(base: u64, i: i64) -> u64 {
    assert(i >= 0 && i < SLOTS);
    return base + (i as u64) * 4;
}

inline fn entry(base: u64, i: i64) -> u64 {
    assert(i >= 0 && i < SLOTS);
    return base + (SLOTS as u64) * 4 + (i as u64) * 8;
}

fn unlink(base: u64, i: i64) {
    let p = ffi::load_u32(prev(base, i));
    let q = ffi::load_u32(entry(base, i));
    ffi::store_u32(entry(base, p), q);
    ffi::store_u32(prev(base, q), p);
    ffi::store_u32(prev(base, i), 0);
}

fn main() {
    // The existing K allocator returns zero-filled storage. The first
    // SLOTS words hold predecessors, then each slot uses two words.
    assert(N >= 8 && N <= 32000000);
    let base = ffi::alloc(SLOTS * 12);
    assert(base != 0);
    // Inline both paths so the optimizer can rule out null field
    // addresses in the low half. Never strip bits from a high address.
    if base <= 0x7fffffffffffffff {
        run(base & 0x7fffffffffffffff);
    } else {
        run(base);
    }
    ffi::free(base);
}

inline fn run(base: u64) {
    ffi::store_u32(prev(base, 1), 1);
    ffi::store_u32(entry(base, 1), 1);
    var count = 0;
    var hits = 0;
    var misses = 0;
    var removes = 0;
    var r: u64 = 12345;
    var pending: u64[WINDOW] = [0; WINDOW];
    for j in 0..(if N < WINDOW { N } else { WINDOW }) {
        r = xs_next(r);
        pending[j] = request(r);
    }
    for op in N {
        let j = op % WINDOW;
        let current = pending[j];
        if op + WINDOW < N {
            r = xs_next(r);
            pending[j] = request(r);
        }
        // Read live links only after taking the next request in FIFO order.
        let key = (current & 0xffffffff) as i64;
        let i = key + 2;
        let p = ffi::load_u32(prev(base, i));
        let cached = p != 0;
        if (current >> 40) == 0 {
            if cached {
                unlink(base, i);
                count--;
                removes++;
            }
            continue;
        }
        var next_value: i32 = 0;
        if cached {
            next_value = ffi::load_i32(entry(base, i) + 4) + 1;
            let q = ffi::load_u32(entry(base, i));
            ffi::store_u32(entry(base, p), q);
            ffi::store_u32(prev(base, q), p);
            hits++;
        } else {
            misses++;
            if count == CAP {
                // The last node always points to slot 1, even at capacity one.
                let last = ffi::load_u32(prev(base, 1));
                let before = ffi::load_u32(prev(base, last));
                ffi::store_u32(entry(base, before), 1);
                ffi::store_u32(prev(base, 1), before);
                ffi::store_u32(prev(base, last), 0);
            } else {
                count++;
            }
            next_value = (key % 1000) as i32;
        }
        ffi::store_i32(entry(base, i) + 4, next_value);
        let first = ffi::load_u32(entry(base, 1));
        ffi::store_u32(prev(base, i), 1);
        ffi::store_u32(entry(base, i), first);
        ffi::store_u32(prev(base, first), i as u32);
        ffi::store_u32(entry(base, 1), i as u32);
    }
    var walk: u64 = 0;
    var vals = 0;
    var front = ffi::load_u32(entry(base, 1));
    var back = ffi::load_u32(prev(base, 1));
    // The back cursor prepends each key to the suffix hash.
    var suffix: u64 = 0;
    var power: u64 = 1;
    for j in count / 2 {
        walk = walk * 31 + (front - 2);
        suffix += power * (back - 2);
        power *= 31;
        vals += ffi::load_i32(entry(base, front) + 4);
        vals += ffi::load_i32(entry(base, back) + 4);
        front = ffi::load_u32(entry(base, front));
        back = ffi::load_u32(prev(base, back));
    }
    if count % 2 != 0 {
        walk = walk * 31 + (front - 2);
        vals += ffi::load_i32(entry(base, front) + 4);
    }
    walk = walk * power + suffix;
    print(hits);
    print(misses);
    print(removes);
    print(count);
    print(walk);
    print(vals);
}
