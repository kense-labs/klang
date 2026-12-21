// Replay each possible short access/invalidation trace against a sequence.
import ffi;
import std;

let CAP = 2;
let KEYS = CAP * 2;
let SLOTS = KEYS + 2;

inline fn prev(base: u64, i: i64) -> u64 {
    assert(i >= 0 && i < SLOTS);
    return base + (i as u64) * 4;
}

inline fn entry(base: u64, i: i64) -> u64 {
    assert(i >= 0 && i < SLOTS);
    return base + (SLOTS as u64) * 4 + (i as u64) * 8;
}

inline fn value(base: u64, i: i64) -> u64 {
    return entry(base, i) + 4;
}

fn unlink(base: u64, i: i64) {
    let p = ffi::load_u32(prev(base, i));
    let q = ffi::load_u32(entry(base, i));
    ffi::store_u32(entry(base, p), q);
    ffi::store_u32(prev(base, q), p);
    ffi::store_u32(prev(base, i), 0);
}

fn main() {
    let base = ffi::alloc(SLOTS * 12);
    assert(base != 0);
    var keys: i64[>..] = [];
    var expected: i64[>..] = [];
    push_n(keys, 0, CAP);
    push_n(expected, 0, CAP);
    let depth = if CAP == 3 { 6 } else { 7 };
    var traces = 1;
    for digit in depth { traces *= 2 * KEYS; }
    for trace in traces {
        var code = trace;
        for slot in SLOTS {
            ffi::store_u32(prev(base, slot), 0);
            ffi::store_u32(entry(base, slot), 0);
            ffi::store_i32(value(base, slot), 0);
        }
        var size = 0;
        var h = 0;
        var m = 0;
        var rm = 0;
        ffi::store_u32(prev(base, 1), 1);
        ffi::store_u32(entry(base, 1), 1);
        var count = 0;
        var hits = 0;
        var misses = 0;
        var removes = 0;

        for step in depth {
            let key = code % KEYS;
            let drop = code % (2 * KEYS) >= KEYS;
            code = code / (2 * KEYS);
            var at = size;
            for j in size { if keys[j] == key { at = j; } }
            var v = key % 1000;
            if at < size {
                if drop { rm++; } else { h++; }
                v = expected[at] + 1;
                size--;
                while at < size {
                    keys[at] = keys[at+1];
                    expected[at] = expected[at+1];
                    at++;
                }
            } else if !drop { m++; }
            if !drop {
                if size < CAP { size++; }
                var j = size - 1;
                while j > 0 {
                    keys[j] = keys[j-1];
                    expected[j] = expected[j-1];
                    j--;
                }
                keys[0] = key;
                expected[0] = v;
            }
            let i = key + 2;
            let p = ffi::load_u32(prev(base, i));
            let cached = p != 0;
            if drop {
                if cached {
                    unlink(base, i);
                    count--;
                    removes++;
                }
                continue;
            }
            let evict = !cached && count == CAP;
            let victim = if count == CAP { ffi::load_u32(prev(base, 1)) } else { 0 as u32 };
            let removed = if cached { i } else { victim as i64 };
            let left = ffi::load_u32(prev(base, removed));
            let right = ffi::load_u32(entry(base, removed));
            ffi::store_u32(entry(base, left), right);
            ffi::store_u32(prev(base, right), left);
            ffi::store_u32(prev(base, removed), 0);
            let v = if cached { ffi::load_i32(entry(base, i) + 4) + 1 } else { (key % 1000) as i32 };
            ffi::store_i32(entry(base, i) + 4, v);
            hits += if cached { 1 } else { 0 };
            misses += if cached { 0 } else { 1 };
            count += if cached || evict { 0 } else { 1 };
            let first = ffi::load_u32(entry(base, 1));
            ffi::store_u32(prev(base, i), 1);
            ffi::store_u32(entry(base, i), first);
            ffi::store_u32(prev(base, first), i as u32);
            ffi::store_u32(entry(base, 1), i as u32);
        }
        assert(ffi::load_u32(prev(base, 0)) == 0);
        assert(ffi::load_u32(entry(base, 0)) == 0);
        assert(ffi::load_i32(value(base, 0)) == 0);
        assert(count == size && hits == h && misses == m && removes == rm);
        var prior = 1;
        for j in size {
            let i = keys[j] + 2;
            assert(ffi::load_u32(entry(base, prior)) == i);
            assert(ffi::load_u32(prev(base, i)) == prior);
            assert(ffi::load_i32(value(base, i)) == expected[j]);
            prior = i;
        }
        assert(ffi::load_u32(entry(base, prior)) == 1);
        assert(ffi::load_u32(prev(base, 1)) == prior);
        var live = 0;
        for j in KEYS {
            if ffi::load_u32(prev(base, j + 2)) != 0 { live++; }
        }
        assert(live == size);
    }
    ffi::free(base);
    print(traces);
}
