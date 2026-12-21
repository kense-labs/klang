// Keep typed references across growth. Keys below one million use 20 bits,
// leaving room for the seven-bit value in the same word.

import rng;

let N = 16000000;                         // BENCH_N

struct Item { bits: u32 }

fn main() {
    var items: Item[>..] = [];
    var marks: Item&[>..] = [];
    var r: u64 = 12345;
    var field: u32 = 0;
    for i in N {
        r = xs_next(r);
        let key = xs_mod(r, 1000000) as u32;
        let e: Item& = items.push(Item { bits: key | field });
        if i % 64 == 0 { marks.push(e); }    // A pointer, kept across all later growth.
        field += 1048576;
        if field == (97 << 20) { field = 0; }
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
