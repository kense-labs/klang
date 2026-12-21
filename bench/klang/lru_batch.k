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
    var keys: i64[8] = [0; 8];
    var invalid: bool[8] = [false; 8];
    var pos = 0;
    while pos < N {
        let count_in_batch = if N - pos < 8 { N - pos } else { 8 };
        for j in count_in_batch {
            r = xs_next(r);
            let a = xs_mod(r, KEYS);
            keys[j] = (a * a) / KEYS;
            invalid[j] = xs_mod(r >> 40, 16) == 0;
        }
        pos += count_in_batch;
        for j in count_in_batch {
            let key = keys[j];
            let i = key + 2;
            let cached = prevs[i] != 0;
            if invalid[j] {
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
