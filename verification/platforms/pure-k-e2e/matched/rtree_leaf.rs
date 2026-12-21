// Matched safe Rust arena binary tree with depth-1 leaf shortcut matching bench/klang/tree_leaf.k.
mod bench;
use bench::*;

const DEPTH: i64 = 20;                   // BENCH_N
const PASSES: i64 = 8;
const NONE: u32 = u32::MAX;

struct TNode { v: i32, l: u32, r: u32 }

fn build(pool: &mut Vec<TNode>, depth: i64, seed: u64) -> u32 {
    if depth == 0 {
        let idx = pool.len() as u32;
        pool.push(TNode { v: xs_mod(seed, 1000) as i32, l: NONE, r: NONE });
        return idx;
    }
    let l = build(pool, depth - 1, xs_next(seed));
    let r = build(pool, depth - 1, xs_next(seed + 1));
    let idx = pool.len() as u32;
    pool.push(TNode { v: xs_mod(seed, 1000) as i32, l, r });
    idx
}

fn sum_tree(pool: &[TNode], id: u32, p: i64, depth: i64) -> i64 {
    let n = &pool[id as usize];
    let mut t: i64 = (n.v as i64) ^ p;
    if n.l != NONE {
        t += if depth == 1 { (pool[n.l as usize].v as i64) ^ p } else { sum_tree(pool, n.l, p, depth - 1) };
    }
    if n.r != NONE {
        t += if depth == 1 { (pool[n.r as usize].v as i64) ^ p } else { sum_tree(pool, n.r, p, depth - 1) };
    }
    t
}

fn main() {
    let mut pool: Vec<TNode> = Vec::with_capacity((1usize << (DEPTH + 1)) - 1);
    let root = build(&mut pool, DEPTH, 12345);
    let mut total: i64 = 0;
    for p in 0..PASSES { total += sum_tree(&pool, root, p, DEPTH); }
    emit(pool.len() as i64);
    emit(total);
}
