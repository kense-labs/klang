// Dense key variant. Node 1 closes the circular list. A zero predecessor
// means absent, so every key owns one fixed slot with no separate map.
import rng;
import std;

let N = 8000000;                         // BENCH_N
let CAP = N / 8;
let KEYS = CAP * 2;

struct Node { prev: i32, next: i32, val: i32 }
var nodes: Node[>..] = [];

fn unlink(i: i64) {
    let p = nodes[i].prev;
    let q = nodes[i].next;
    nodes[p].next = q;
    nodes[q].prev = p;
    nodes[i].prev = 0;
}

fn main() {
    push_n(nodes, Node { prev: 0, next: 0, val: 0 }, KEYS + 2);
    nodes[1].prev = 1;
    nodes[1].next = 1;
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
        let cached = nodes[i].prev != 0;
        if xs_mod(r >> 40, 16) == 0 {
            if cached {
                unlink(i);
                count--;
                removes++;
            }
            continue;
        }
        if cached {
            nodes[i].val += 1;
            unlink(i);
            hits++;
        } else {
            misses++;
            if count == CAP {
                unlink(nodes[1].prev);
            } else {
                count++;
            }
            nodes[i].val = (key % 1000) as i32;
        }
        let first = nodes[1].next;
        nodes[i].prev = 1;
        nodes[i].next = first;
        nodes[first].prev = i as i32;
        nodes[1].next = i as i32;
    }
    var walk: u64 = 0;
    var vals = 0;
    var cur = nodes[1].next;
    while cur != 1 {
        walk = walk * 31 + (cur - 2) as u64;
        vals += nodes[cur].val;
        cur = nodes[cur].next;
    }
    print(hits);
    print(misses);
    print(removes);
    print(count);
    print(walk);
    print(vals);
}
