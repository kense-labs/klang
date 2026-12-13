// Matched safe Rust 8-pass u32[8] evaluator control matching bench/klang/interp_eval8.k.
mod bench;
use bench::*;

const DEPTH: i64 = 20;                   // BENCH_N
const PASSES: usize = 8;
const M: u32 = 1000003;
const M64: u64 = 1000003;

enum Node { Num(i32), Add(u32, u32), Mul(u32, u32), Neg(u32) }

fn build(pool: &mut Vec<Node>, depth: i64, seed: u64) -> u32 {
    let s = xs_next(seed);
    if depth == 0 {
        pool.push(Node::Num(xs_mod(s, 1000) as i32));
        return pool.len() as u32 - 1;
    }
    let k = xs_mod(s, 8);
    if k < 1 {
        let a = build(pool, depth - 1, s);
        pool.push(Node::Neg(a));
        return pool.len() as u32 - 1;
    }
    let a = build(pool, depth - 1, s);
    let b = build(pool, depth - 1, xs_next(s));
    pool.push(if k < 5 { Node::Add(a, b) } else { Node::Mul(a, b) });
    pool.len() as u32 - 1
}

fn eval8(pool: &[Node], i: u32, out: &mut [u32; 8]) {
    match &pool[i as usize] {
        Node::Num(v) => {
            let v = *v as u32;
            for j in 0..8 { out[j] = v + j as u32; }
        }
        Node::Add(l, r) => {
            let mut rv = [0u32; 8];
            eval8(pool, *l, out);
            eval8(pool, *r, &mut rv);
            for j in 0..8 {
                let s = out[j] + rv[j];
                out[j] = if s >= M { s - M } else { s };
            }
        }
        Node::Mul(l, r) => {
            let mut rv = [0u32; 8];
            eval8(pool, *l, out);
            eval8(pool, *r, &mut rv);
            for j in 0..8 {
                out[j] = (((out[j] as u64) * (rv[j] as u64)) % M64) as u32;
            }
        }
        Node::Neg(o) => {
            eval8(pool, *o, out);
            for j in 0..8 {
                let v = out[j];
                out[j] = if v == 0 { 0 } else { M - v };
            }
        }
    }
}

fn main() {
    let mut pool: Vec<Node> = Vec::new();
    let root = build(&mut pool, DEPTH, 12345);
    let mut res = [0u32; 8];
    eval8(&pool, root, &mut res);
    let mut total: u32 = 0;
    for p in 0..PASSES {
        let s = total + res[p];
        total = if s >= M { s - M } else { s };
    }
    emit(pool.len() as i64);
    emit(total as i64);
}
