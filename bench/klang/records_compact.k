// Alternative records_var layout for repeated sequential replay.
// Move stores (id, dx, dy), Say (id, length, first byte), Quit (id, code, 0)
// and Tick (1, 0, 0). Keep the full original payload for reconstruction.
// One tag per header. Only Say appends text, in event order.

import rng;

let N = 4000000;                         // BENCH_N
let PASSES = 4;

struct Header { id: i32, x: i16, y: i16 }

// A word of 4..15 letters from its own chain, so the caller's stream advances
// once per event whatever the variant is.
fn word(seed: u64) -> u8[..15] {
    var w: u8[..15] = [];
    var r = xs_next(seed);
    let n = 4 + xs_mod(r, 12);
    for i in n {
        r = xs_next(r);
        w.push(('a' + xs_mod(r, 26)) as! u8);
    }
    return w;
}

fn main() {
    var log: Header[>..] = [];
    var tags: u8[>..] = [];
    var texts: u8[varint][>..] = [];
    var r: u64 = 12345;
    for i in N {
        r = xs_next(r);
        let k = xs_mod(r, 8);
        let id = xs_mod(r >> 3, 100000);
        if k < 4 {
            tags.push(1);
            log.push(Header { id: id as i32,
                                  x: (xs_mod(r >> 20, 201) - 100) as i16,
                                  y: (xs_mod(r >> 40, 201) - 100) as i16 });
        } else if k < 6 {
            let w = word(r);
            log.push(Header { id: id as i32, x: w.len as i16, y: w[0] });
            tags.push(2);
            texts.push(w);
        } else if k < 7 {
            log.push(Header { id: id as i32, x: xs_mod(r >> 20, 256) as i16, y: 0 });
            tags.push(3);
        } else {
            log.push(Header { id: 1, x: 0, y: 0 });
            tags.push(0);
        }
    }
    var total = 0;
    for p in PASSES {
        for e in log {
            total += e.id + e.x + e.y;
        }
    }
    print(log.len);
    print(total);
}
