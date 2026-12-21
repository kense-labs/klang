// Dense key variant. Node 1 closes the circular list. A zero predecessor
// means absent, so every key owns one fixed slot with no separate map.
import std;

let CAP = 2;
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

    var keys: i64[>..] = [];
    var expected: i64[>..] = [];
    push_n(keys, 0, CAP);
    push_n(expected, 0, CAP);
    let depth = if CAP == 3 { 6 } else { 7 };
    var traces = 1;
    for digit in depth { traces *= 2 * KEYS; }
    for trace in traces {
        var code = trace;
        for slot in prevs.len { prevs[slot] = 0; entries[slot].next = 0; entries[slot].value = 0; }
        var size = 0;
        var h = 0;
        var m = 0;
        var rm = 0;
        prevs[1] = 1;
        entries[1].next = 1;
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
            let p = prevs[i];
            let cached = p != 0;
            if drop {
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

        assert(count == size && hits == h && misses == m && removes == rm);
        var prev = 1;
        for j in size {
            let i = keys[j]+2;
            assert(entries[prev].next == i && prevs[i] == prev && entries[i].value == expected[j]);
            prev = i;
        }
        assert(entries[prev].next == 1 && prevs[1] == prev);
        var live = 0;
        for j in KEYS { if prevs[j+2] != 0 {live++;} }
        assert(live == size);
        var hash: u64 = 0;
        var total = 0;
        for j in size {
            hash = hash * 31 + keys[j] as u64;
            total += expected[j];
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
        assert(hash == walk && vals == total);
    }
    print(CAP);
}
