// Keep the full array. Apply each mask to the newly appended range before
// producing the next group. The scalar control remains in bench/klang/sum.k.

import rng;

let N = 16000000;                         // BENCH_N
let PASSES = 8;

fn main() {
    var data: i32[>..] = [];
    var r: u64 = 12345;
    var total = 0;
    var start = 0;
    while start < N {
        let count = if N - start < 16 { N - start } else { 16 };
        for i in count {
            r = xs_next(r);
            data.push(xs_mod(r, 1000) as i32);
        }
        let part = data[start..start + count];
        for p in PASSES {
            for x in part { total += x ^ p; }
        }
        start += count;
    }
    print(data.len);
    print(total);
}
