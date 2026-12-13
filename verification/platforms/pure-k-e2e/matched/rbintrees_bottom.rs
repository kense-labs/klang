// Matched safe Rust arena binary-trees with bottom-3 unrolling matching bench/klang/bintrees_bottom.k.
mod bench;
use bench::*;

const MAXDEPTH: i64 = 17;                // BENCH_N
const MINDEPTH: i64 = 4;
const NONE: u32 = u32::MAX;

struct TNode { l: u32, r: u32 }

#[inline(always)]
fn make_depth_one(pool: &mut Vec<TNode>) -> u32 {
    let l = pool.len() as u32;
    pool.push(TNode { l: NONE, r: NONE });
    let r = pool.len() as u32;
    pool.push(TNode { l: NONE, r: NONE });
    let p = pool.len() as u32;
    pool.push(TNode { l, r });
    p
}

#[inline(always)]
fn make_depth_two(pool: &mut Vec<TNode>) -> u32 {
    let l = make_depth_one(pool);
    let r = make_depth_one(pool);
    let p = pool.len() as u32;
    pool.push(TNode { l, r });
    p
}

fn make(pool: &mut Vec<TNode>, depth: i64) -> u32 {
    if depth == 0 {
        let p = pool.len() as u32;
        pool.push(TNode { l: NONE, r: NONE });
        return p;
    }
    if depth == 3 {
        let l = make_depth_two(pool);
        let r = make_depth_two(pool);
        let p = pool.len() as u32;
        pool.push(TNode { l, r });
        return p;
    }
    if depth == 2 { return make_depth_two(pool); }
    if depth == 1 { return make_depth_one(pool); }
    let l = make(pool, depth - 1);
    let r = make(pool, depth - 1);
    let p = pool.len() as u32;
    pool.push(TNode { l, r });
    p
}

fn check(pool: &[TNode], id: u32) -> i64 {
    let n = &pool[id as usize];
    if n.l == NONE || n.r == NONE { return 1; }
    1 + check(pool, n.l) + check(pool, n.r)
}

fn tree_check(pool: &mut Vec<TNode>, depth: i64) -> i64 {
    pool.clear();
    let root = make(pool, depth);
    check(pool, root)
}

fn main() {
    let mut scratch: Vec<TNode> = Vec::with_capacity((1usize << (MAXDEPTH + 2)) - 1);
    emit(tree_check(&mut scratch, MAXDEPTH + 1));
    let mut long: Vec<TNode> = Vec::with_capacity((1usize << (MAXDEPTH + 1)) - 1);
    let lroot = make(&mut long, MAXDEPTH);
    let mut d = MINDEPTH;
    while d <= MAXDEPTH {
        let iters = 1i64 << (MAXDEPTH - d + MINDEPTH);
        let mut sum: i64 = 0;
        for _ in 0..iters { sum += tree_check(&mut scratch, d); }
        emit(iters);
        emit(d);
        emit(sum);
        d += 2;
    }
    emit(check(&long, lroot));
}
