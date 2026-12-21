// Slot 1 closes the list. A zero predecessor marks an absent key.
// Keep the value alongside the link used by the forward cursor.
import rng;
import std;

let N = 8000000;                         // BENCH_N
let CAP = N / 8;
let KEYS = CAP * 2;

struct Entry { next: u32, value: i32 }
var entries: Entry[>..] = [];
var prevs: u32[>..] = [];

fn unlink(i: i64) {
    let p = prevs[i];
    let q = entries[i].next;
    entries[p].next = q;
    prevs[q] = p;
    prevs[i] = 0;
}

fn main() {
    push_n(entries, Entry { next: 0, value: 0 }, KEYS + 2);
    push_n(prevs, 0 as u32, KEYS + 2);
    assert(prevs.len == KEYS + 2 && entries.len == KEYS + 2);
    prevs[1] = 1;
    entries[1].next = 1;
    var count = 0;
    var hits = 0;
    var misses = 0;
    var removes = 0;
    var r: u64 = 12345;
    for op in N {
        r = xs_next(r);
        let a = xs_mod(r, KEYS);
        let key = (a * a) / KEYS;
        let i = key + 2;
        let p = prevs[i];
        let cached = p != 0;
        if xs_mod(r >> 40, 16) == 0 {
            if cached {
                unlink(i);
                count--;
                removes++;
            }
            continue;
        }
        if cached {
            entries[i].value += 1;
            let q = entries[i].next;
            entries[p].next = q;
            prevs[q] = p;
            hits++;
        } else {
            misses++;
            if count == CAP {
                unlink(prevs[1]);
            } else {
                count++;
            }
            entries[i].value = (key % 1000) as i32;
        }
        let first = entries[1].next;
        prevs[i] = 1;
        entries[i].next = first;
        prevs[first] = i as u32;
        entries[1].next = i as u32;
    }
    var walk: u64 = 0;
    var vals = 0;
    var front = entries[1].next;
    var back = prevs[1];
    // The back cursor prepends each key to the suffix hash.
    var suffix: u64 = 0;
    var power: u64 = 1;
    for j in count / 2 {
        walk = walk * 31 + (front - 2);
        suffix += power * (back - 2);
        power *= 31;
        vals += entries[front].value;
        vals += entries[back].value;
        front = entries[front].next;
        back = prevs[back];
    }
    if count % 2 != 0 {
        walk = walk * 31 + (front - 2);
        vals += entries[front].value;
    }
    walk = walk * power + suffix;
    print(hits);
    print(misses);
    print(removes);
    print(count);
    print(walk);
    print(vals);
}
