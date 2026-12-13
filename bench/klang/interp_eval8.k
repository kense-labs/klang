// Expression-tree evaluator evaluating all 8 passes simultaneously in u32[8]
// lanes over K's compact variable-mode Expr pool (5-byte leaves/Neg, 9-byte
// binary nodes, 4-byte self-relative links, zero bounds checks).
// Preserves the exact Expr layout, build order, and modular arithmetic mod M.
import rng;

let DEPTH = 20;                          // BENCH_N
let PASSES = 8;
let M: u32 = 1000003;
let M64: u64 = 1000003;

enum Expr {
    Num { v: i32 },
    Add { l: Expr..&<u32>, r: Expr..&<u32> },
    Mul { l: Expr..&<u32>, r: Expr..&<u32> },
    Neg { of: Expr..&<u32> },
}

var pool: Expr..[>..] = [];

recursive fn build(depth: i64, seed: u64) -> Expr..& {
    let s = xs_next(seed);
    if depth == 0 { return pool.push(Expr.Num { v: xs_mod(s, 1000) as i32 }); }
    let k = xs_mod(s, 8);
    if k < 1 {
        let a: Expr..& = build(depth - 1, s);
        return pool.push(Expr.Neg { of: a });
    }
    let a: Expr..& = build(depth - 1, s);
    let b: Expr..& = build(depth - 1, xs_next(s));
    if k < 5 { return pool.push(Expr.Add { l: a, r: b }); }
    return pool.push(Expr.Mul { l: a, r: b });
}

recursive fn eval8(e: Expr.Num&, out: u32[8]&) {
    let v = e.v as u32;
    for i in 8 { out[i] = v + (i as u32); }
}

recursive fn eval8(e: Expr.Add&, out: u32[8]&) {
    var r: u32[8] = [0; 8];
    eval8(e.l, out);
    eval8(e.r, r);
    for i in 8 {
        let s = out[i] + r[i];
        let nv = if s >= M { s - M } else { s };
        out[i] = nv;
    }
}

recursive fn eval8(e: Expr.Mul&, out: u32[8]&) {
    var r: u32[8] = [0; 8];
    eval8(e.l, out);
    eval8(e.r, r);
    for i in 8 {
        out[i] = (((out[i] as u64) * r[i]) % M64) as u32;
    }
}

recursive fn eval8(e: Expr.Neg&, out: u32[8]&) {
    eval8(e.of, out);
    for i in 8 {
        let v = out[i];
        let nv = if v == 0 { 0 as u32 } else { M - v };
        out[i] = nv;
    }
}

fn main() {
    let root: Expr..& = build(DEPTH, 12345);
    var res: u32[8] = [0; 8];
    eval8(root, res);
    var total: u32 = 0;
    for p in PASSES {
        let s = total + res[p];
        total = if s >= M { s - M } else { s };
    }
    print(pool.len);
    print(total);
}
