// Expression-tree evaluator evaluating all 8 passes simultaneously in u32[8]
// lanes over K's compact variable-mode Expr pool (5-byte leaves/Neg, 9-byte
// binary nodes, 4-byte self-relative links, zero bounds checks).
// Uses K multiple dispatch for two-sided commutative Num leaf fusion and
// double-negation elimination while preserving the exact Expr layout, build
// order, and modular arithmetic mod M = 1000003.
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

inline fn add_const(out: u32[8]&, v: u32) {
    for i in 8 {
        let s = out[i] + v + (i as! u32);
        let nv = if s >= M { s - M } else { s };
        out[i] = nv;
    }
}

inline fn mul_const(out: u32[8]&, v: u32) {
    for i in 8 {
        out[i] = (((out[i] as u64) * (v + (i as! u32))) % M64) as! u32;
    }
}

inline fn combine_add(out: u32[8]&, r: u32[8]&) {
    for i in 8 {
        let s = out[i] + r[i];
        let nv = if s >= M { s - M } else { s };
        out[i] = nv;
    }
}

inline fn combine_mul(out: u32[8]&, r: u32[8]&) {
    for i in 8 {
        out[i] = (((out[i] as u64) * r[i]) % M64) as! u32;
    }
}

// Right-child leaf fusion when left operand is already in `out`.
recursive fn eval8_add_r(e: Expr.Num&, out: u32[8]&) { add_const(out, e.v as! u32); }
recursive fn eval8_add_r(e: Expr.Add&, out: u32[8]&) { var r: u32[8] = [0; 8]; eval8(e, r); combine_add(out, r); }
recursive fn eval8_add_r(e: Expr.Mul&, out: u32[8]&) { var r: u32[8] = [0; 8]; eval8(e, r); combine_add(out, r); }
recursive fn eval8_add_r(e: Expr.Neg&, out: u32[8]&) { var r: u32[8] = [0; 8]; eval8(e, r); combine_add(out, r); }

recursive fn eval8_mul_r(e: Expr.Num&, out: u32[8]&) { mul_const(out, e.v as! u32); }
recursive fn eval8_mul_r(e: Expr.Add&, out: u32[8]&) { var r: u32[8] = [0; 8]; eval8(e, r); combine_mul(out, r); }
recursive fn eval8_mul_r(e: Expr.Mul&, out: u32[8]&) { var r: u32[8] = [0; 8]; eval8(e, r); combine_mul(out, r); }
recursive fn eval8_mul_r(e: Expr.Neg&, out: u32[8]&) { var r: u32[8] = [0; 8]; eval8(e, r); combine_mul(out, r); }

// Left-is-Num fusion via commutativity (Num op r == r op Num; Num op Num in 1 loop).
recursive fn eval8_add_num(e: Expr.Num&, lv: u32, out: u32[8]&) {
    let s0 = lv + (e.v as! u32);
    for i in 8 {
        let s = s0 + ((i * 2) as! u32);
        let nv = if s >= M { s - M } else { s };
        out[i] = nv;
    }
}
recursive fn eval8_add_num(e: Expr.Add&, lv: u32, out: u32[8]&) { eval8(e, out); add_const(out, lv); }
recursive fn eval8_add_num(e: Expr.Mul&, lv: u32, out: u32[8]&) { eval8(e, out); add_const(out, lv); }
recursive fn eval8_add_num(e: Expr.Neg&, lv: u32, out: u32[8]&) { eval8(e, out); add_const(out, lv); }

recursive fn eval8_mul_num(e: Expr.Num&, lv: u32, out: u32[8]&) {
    let rv = e.v as! u32;
    for i in 8 {
        let ii = i as! u32;
        out[i] = ((((lv + ii) as u64) * (rv + ii)) % M64) as! u32;
    }
}
recursive fn eval8_mul_num(e: Expr.Add&, lv: u32, out: u32[8]&) { eval8(e, out); mul_const(out, lv); }
recursive fn eval8_mul_num(e: Expr.Mul&, lv: u32, out: u32[8]&) { eval8(e, out); mul_const(out, lv); }
recursive fn eval8_mul_num(e: Expr.Neg&, lv: u32, out: u32[8]&) { eval8(e, out); mul_const(out, lv); }

// Left-child dispatch for Add and Mul.
recursive fn eval8_add_l(l: Expr.Num&, r: Expr..&, out: u32[8]&) { eval8_add_num(r, l.v as! u32, out); }
recursive fn eval8_add_l(l: Expr.Add&, r: Expr..&, out: u32[8]&) { eval8(l, out); eval8_add_r(r, out); }
recursive fn eval8_add_l(l: Expr.Mul&, r: Expr..&, out: u32[8]&) { eval8(l, out); eval8_add_r(r, out); }
recursive fn eval8_add_l(l: Expr.Neg&, r: Expr..&, out: u32[8]&) { eval8(l, out); eval8_add_r(r, out); }

recursive fn eval8_mul_l(l: Expr.Num&, r: Expr..&, out: u32[8]&) { eval8_mul_num(r, l.v as! u32, out); }
recursive fn eval8_mul_l(l: Expr.Add&, r: Expr..&, out: u32[8]&) { eval8(l, out); eval8_mul_r(r, out); }
recursive fn eval8_mul_l(l: Expr.Mul&, r: Expr..&, out: u32[8]&) { eval8(l, out); eval8_mul_r(r, out); }
recursive fn eval8_mul_l(l: Expr.Neg&, r: Expr..&, out: u32[8]&) { eval8(l, out); eval8_mul_r(r, out); }

// Negation dispatch: fuse Num leaf and cancel double negation (-(-x) == x mod M).
recursive fn eval8_neg_of(e: Expr.Num&, out: u32[8]&) {
    let v = e.v as! u32;
    for i in 8 {
        let x = v + (i as! u32);
        let nv = if x == 0 { 0 } else { M - x };
        out[i] = nv;
    }
}
recursive fn eval8_neg_of(e: Expr.Add&, out: u32[8]&) {
    eval8(e, out);
    for i in 8 { let v = out[i]; out[i] = if v == 0 { 0 } else { M - v }; }
}
recursive fn eval8_neg_of(e: Expr.Mul&, out: u32[8]&) {
    eval8(e, out);
    for i in 8 { let v = out[i]; out[i] = if v == 0 { 0 } else { M - v }; }
}
recursive fn eval8_neg_of(e: Expr.Neg&, out: u32[8]&) {
    eval8(e.of, out);
}

recursive fn eval8(e: Expr.Num&, out: u32[8]&) {
    let v = e.v as! u32;
    for i in 8 { out[i] = v + (i as! u32); }
}
recursive fn eval8(e: Expr.Add&, out: u32[8]&) { eval8_add_l(e.l, e.r, out); }
recursive fn eval8(e: Expr.Mul&, out: u32[8]&) { eval8_mul_l(e.l, e.r, out); }
recursive fn eval8(e: Expr.Neg&, out: u32[8]&) { eval8_neg_of(e.of, out); }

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
