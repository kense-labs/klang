// Alternative records_var layout for repeated sequential replay.
// Move stores (id, dx, dy), Say (id, length, first byte), Quit (id, code, 0)
// and Tick (1, 0, 0). Keep the full original payload for reconstruction.
// One tag per header. Only Say appends length-prefixed text, in event order.

import rng;

let N = 4000000;                         // BENCH_N
let PASSES = 4;

struct Header { id: i32, x: i16, y: i16 }

fn main() {
    var log: Header[>..] = [];
    var tags: u8[>..] = [];
    var texts: u8[>..] = [];
    var r: u64 = 12345;
    for i in N {
        r = xs_next(r);
        let k = xs_mod(r, 8);
        if k < 4 {
            let id = xs_mod(r >> 3, 100000) as! i32;
            tags.push(1);
            log.push(Header { id: id,
                              x: (xs_mod(r >> 20, 201) - 100) as! i16,
                              y: (xs_mod(r >> 40, 201) - 100) as! i16 });
        } else if k < 6 {
            let id = xs_mod(r >> 3, 100000) as! i32;
            var wr = xs_next(r);
            let n = 4 + xs_mod(wr, 12);
            texts.push(n as! u8);
            wr = xs_next(wr);
            let first = ('a' + xs_mod(wr, 26)) as! u8;
            texts.push(first);
            for j in 1..n {
                wr = xs_next(wr);
                texts.push(('a' + xs_mod(wr, 26)) as! u8);
            }
            log.push(Header { id: id, x: n as! i16, y: first });
            tags.push(2);
        } else if k < 7 {
            let id = xs_mod(r >> 3, 100000) as! i32;
            log.push(Header { id: id, x: xs_mod(r >> 20, 256) as! i16, y: 0 });
            tags.push(3);
        } else {
            log.push(Header { id: 1, x: 0, y: 0 });
            tags.push(0);
        }
    }
    var total: u64 = 0;
    for p in PASSES {
        for &e in log {
            let ix: i64 = e.id;
            let xx: i64 = e.x;
            let yy: i64 = e.y;
            total += (ix as! u64) + (xx as! u64) + (yy as! u64);
        }
    }
    print(log.len);
    print(total as! i64);
}
