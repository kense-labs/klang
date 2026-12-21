// Dense key variant. Node 1 closes the circular list. A zero predecessor
// means absent, so every key owns one fixed slot with no separate map.
import std;

let CAP = 2;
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

    var keys: i64[>..] = [];
    var values: i64[>..] = [];
    push_n(keys, 0, CAP);
    push_n(values, 0, CAP);
    let depth = if CAP == 3 { 6 } else { 7 };
    var traces = 1;
    for digit in depth { traces *= 2 * KEYS; }
    for trace in traces {
        var code = trace;
        for slot in nodes.len { nodes[slot] = Node {prev:0, next:0, val:0}; }
        var size = 0;
        var h = 0;
        var m = 0;
        var rm = 0;
        nodes[1].prev = 1;
        nodes[1].next = 1;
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
                v = values[at] + 1;
                size--;
                while at < size {
                    keys[at] = keys[at+1];
                    values[at] = values[at+1];
                    at++;
                }
            } else if !drop { m++; }
            if !drop {
                if size < CAP { size++; }
                var j = size - 1;
                while j > 0 {
                    keys[j] = keys[j-1];
                    values[j] = values[j-1];
                    j--;
                }
                keys[0] = key;
                values[0] = v;
            }
            let i = key + 2;
            let cached = nodes[i].prev != 0;
            if drop {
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

        assert(count == size && hits == h && misses == m && removes == rm);
        var prev = 1;
        for j in size {
            let i = keys[j]+2;
            assert(nodes[prev].next == i && nodes[i].prev == prev && nodes[i].val == values[j]);
            prev = i;
        }
        assert(nodes[prev].next == 1 && nodes[1].prev == prev);
        var live = 0;
        for j in KEYS { if nodes[j+2].prev != 0 {live++;} }
        assert(live == size);
    }
    print(CAP);
}
