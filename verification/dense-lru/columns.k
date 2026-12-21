// Dense key variant. Node 1 closes the circular list. A zero predecessor
// means absent, so every key owns one fixed slot with no separate map.
import std;

let CAP = 2;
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

    var keys: i64[>..] = [];
    var expected: i64[>..] = [];
    push_n(keys, 0, CAP);
    push_n(expected, 0, CAP);
    let depth = if CAP == 3 { 6 } else { 7 };
    var traces = 1;
    for digit in depth { traces *= 2 * KEYS; }
    for trace in traces {
        var code = trace;
        for slot in prevs.len { prevs[slot] = 0; nexts[slot] = 0; values[slot] = 0; }
        var size = 0;
        var h = 0;
        var m = 0;
        var rm = 0;
        prevs[1] = 1;
        nexts[1] = 1;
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
            let cached = prevs[i] != 0;
            if drop {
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

        assert(count == size && hits == h && misses == m && removes == rm);
        var prev = 1;
        for j in size {
            let i = keys[j]+2;
            assert(nexts[prev] == i && prevs[i] == prev && values[i] == expected[j]);
            prev = i;
        }
        assert(nexts[prev] == 1 && prevs[1] == prev);
        var live = 0;
        for j in KEYS { if prevs[j+2] != 0 {live++;} }
        assert(live == size);
    }
    print(CAP);
}
