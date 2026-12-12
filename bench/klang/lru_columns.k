// Dense LRU with separate arrays for each field. The final walk follows
// only the successor array to find the next key. Slot 1 is the sentinel,
// and a zero predecessor marks a missing key.
import rng;
import std;

let N = 8000000;                         // BENCH_N
let CAP = N / 8;
let KEYS = CAP * 2;

var prevs: i32[>..] = [];
var nexts: i32[>..] = [];
var values: i32[>..] = [];

fn unlink(i: i64) {
    let p = prevs[i];
    let q = nexts[i];
    nexts[p] = q;
    prevs[q] = p;
    prevs[i] = 0;
}

fn main() {
    push_n(prevs, 0 as i32, KEYS + 2);
    push_n(nexts, 0 as i32, KEYS + 2);
    push_n(values, 0 as i32, KEYS + 2);
    prevs[1] = 1;
    nexts[1] = 1;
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
        let cached = prevs[i] != 0;
        if xs_mod(r >> 40, 16) == 0 {
            if cached {
                unlink(i);
                count--;
                removes++;
            }
            continue;
        }
        if cached {
            values[i] += 1;
            unlink(i);
            hits++;
        } else {
            misses++;
            if count == CAP {
                unlink(prevs[1]);
            } else {
                count++;
            }
            values[i] = (key % 1000) as i32;
        }
        let first = nexts[1];
        prevs[i] = 1;
        nexts[i] = first;
        prevs[first] = i as i32;
        nexts[1] = i as i32;
    }
    var walk: u64 = 0;
    var vals = 0;
    var cur = nexts[1];
    while cur != 1 {
        walk = walk * 31 + (cur - 2) as u64;
        vals += values[cur];
        cur = nexts[cur];
    }
    print(hits);
    print(misses);
    print(removes);
    print(count);
    print(walk);
    print(vals);
}
