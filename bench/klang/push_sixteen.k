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
        // Keep the value in the upper field. Each run ends before a wrap.
        var next = (base as u32) << 20;
        var lane = 1;
        while lane < count {
            let end = if count - lane < 97 - (next >> 20) { count } else { lane + 96 - (next >> 20) };
            while end - lane >= 16 {
                for j in 16 {
                    r = xs_next(r);
                    let key_part = xs_mod(r, 1000000) as u32;
                    let value_part = next + (((j + 1) as u32) << 20);
                    items.push(Item { bits: key_part | value_part });
                }
                next += 16 * 1048576;
                lane += 16;
            }
            while lane < end {
                next += 1048576;
                r = xs_next(r);
                let k = xs_mod(r, 1000000) as u32;
                items.push(Item { bits: k | next });
                lane++;
            }
            if lane < count {
                next = 0;
                r = xs_next(r);
                items.push(Item { bits: xs_mod(r, 1000000) as u32 });
                lane++;
            }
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
        if group.len == 64 {
            // At most 64 * 999999 before widening to the full i64 sum.
            var subtotal: u32 = 0;
            for i in 64 { subtotal += (group[i].bits & 0xfffff); }
            total += subtotal;
        } else {
            for it in group { total += (it.bits & 0xfffff); }
        }
        start = end;
    }
    print(items.len);
    print(marks.len);
    print(total);
    print(mt);
}
