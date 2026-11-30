// Checked `pure fn` effect verification: local mutation, immutable const/let
// globals, pure recursion, generic pure functions with inline trailing blocks,
// pure extern math calls, and `pure` remaining an ordinary identifier elsewhere.
import math;
import binary;

const SCALE: i64 = 3;
let BIAS: i64 = 5;

pure fn weighted_sum(xs: const i64[:]) -> i64 {
    var acc: i64 = 0;
    var tmp: i64[>..] = [];
    for x in xs {
        tmp.push(x * SCALE + BIAS);
    }
    for v in tmp {
        acc += v;
    }
    return acc;
}

pure recursive fn fact(n: i64) -> i64 {
    if n <= 1 { return 1; }
    return n * fact(n - 1);
}

pure fn fold_pure<T, F>(xs: const T[:], init: T) -> T {
    var acc = init;
    for x in xs {
        acc = F(acc, x);
    }
    return acc;
}

pure inline fn hypot_bits(a: f32, b: f32) -> f32, u32 {
    let h = sqrt(a * a + b * b);
    return h, binary::bits_of_f32(h);
}

fn main() {
    // `pure` remains an ordinary identifier outside function declarations.
    let pure = 7;
    let xs: i64[3] = [1, 2, 3];
    print("sum ", weighted_sum(xs), " fact ", fact(5), " ident ", pure);
    let folded = fold_pure(xs, 10) { a, b => a + b * 2 };
    let h, bits = hypot_bits(3.0, 4.0);
    print("fold ", folded, " hypot ", h, " bits ", bits == binary::bits_of_f32(5.0));
}
