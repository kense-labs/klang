// Keep typed references across growth. Keys below one million use 20 bits,
// leaving room for the seven-bit value in the same word.

import rng;

let N = 4000000;                         // BENCH_N

struct Item { bits: u32 }

fn main() {
    var items: Item[>..] = [];
    var marks: Item&[>..] = [];
    var r: u64 = 12345;
    // Full 64-item batches advance base mod 97 incrementally and split once at wrap.
    let full = N / 64;
    var base: i64 = 0;
    for batch in full {
        r = xs_next(r);
        let key = xs_mod(r, 1000000) as u32;
        var next = (base as u32) << 20;
        let first: Item& = items.push(Item { bits: key | next });
        marks.push(first);
        let stop = if base <= 33 { 64 } else { 97 - base };
        for lane in 1..stop {
            next += 1048576;
            r = xs_next(r);
            let k = xs_mod(r, 1000000) as u32;
            items.push(Item { bits: k | next });
        }
        if stop < 64 {
            next = 0;
            r = xs_next(r);
            items.push(Item { bits: xs_mod(r, 1000000) as u32 });
            for lane in stop + 1..64 {
                next += 1048576;
                r = xs_next(r);
                let k = xs_mod(r, 1000000) as u32;
                items.push(Item { bits: k | next });
            }
        }
        base += 64;
        if base >= 97 { base -= 97; }
    }
    let rem = N - full * 64;
    if rem > 0 {
        r = xs_next(r);
        let key = xs_mod(r, 1000000) as u32;
        var next = (base as u32) << 20;
        let first: Item& = items.push(Item { bits: key | next });
        marks.push(first);
        let stop = if rem < 97 - base { rem } else { 97 - base };
        for lane in 1..stop {
            next += 1048576;
            r = xs_next(r);
            let k = xs_mod(r, 1000000) as u32;
            items.push(Item { bits: k | next });
        }
        if stop < rem {
            next = 0;
            r = xs_next(r);
            items.push(Item { bits: xs_mod(r, 1000000) as u32 });
            for lane in stop + 1..rem {
                next += 1048576;
                r = xs_next(r);
                let k = xs_mod(r, 1000000) as u32;
                items.push(Item { bits: k | next });
            }
        }
    }
    var total = 0;
    var mt = 0;
    // Each saved reference starts a run of up to 64 items. Read both
    // fields while the corresponding cache lines are still hot.
    let items_s = items[..];
    var start = 0;
    for b in full {
        let m = marks[b];
        mt += (m.bits >> 20);
        let group = items_s[start..start + 64];
        var subtotal: u32 = 0;
        for i in 64 { subtotal += (group[i].bits & 0xfffff); }
        total += subtotal;
        start += 64;
    }
    if rem > 0 {
        let m = marks[full];
        mt += (m.bits >> 20);
        let group = items_s[start..items_s.len];
        for it in group { total += (it.bits & 0xfffff); }
    }
    print(items.len);
    print(marks.len);
    print(total);
    print(mt);
}
