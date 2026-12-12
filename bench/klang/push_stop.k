// Keep typed references across growth. Keys below one million use 20 bits,
// leaving room for the seven-bit value in the same word.

import rng;

let N = 4000000;                         // BENCH_N

struct Item { bits: u32 }

fn main() {
    var items: Item[>..] = [];
    var marks: Item&[>..] = [];
    var r: u64 = 12345;
    // A full batch needs one mark and at most one wrap of the value.
    for batch in (N + 63) / 64 {
        let start = batch * 64;
        let base = start % 97;
        r = xs_next(r);
        let key = xs_mod(r, 1000000) as u32;
        let first: Item& = items.push(Item { bits: key | ((base as u32) << 20) });
        marks.push(first);
        let count = if N - start < 64 { N - start } else { 64 };
        // At most one wrap. The second run starts with value zero.
        let stop = if count < 97 - base { count } else { 97 - base };
        for lane in 1..stop {
            r = xs_next(r);
            let k = xs_mod(r, 1000000) as u32;
            items.push(Item { bits: k | (((base + lane) as u32) << 20) });
        }
        for lane in stop..count {
            r = xs_next(r);
            let k = xs_mod(r, 1000000) as u32;
            items.push(Item { bits: k | (((lane - stop) as u32) << 20) });
        }
    }
    var total = 0;
    var mt = 0;
    // Each saved reference starts a run of up to 64 items. Read both
    // fields while the corresponding cache lines are still hot.
    var start = 0;
    for m in marks {
        mt += (m.bits >> 20);
        let end = if items.len - start < 64 { items.len } else { start + 64 };
        let group = items[start..end];
        for it in group { total += (it.bits & 0xfffff); }
        start = end;
    }
    print(items.len);
    print(marks.len);
    print(total);
    print(mt);
}
