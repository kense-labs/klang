// Matched safe Rust arena sexp control with leaf-inlined list parsing
// and iterative sibling walk matching bench/klang/sexp_inline.k.
mod bench;
use bench::*;

const N: i64 = 100000;                    // BENCH_N
const DEPTH: i64 = 4;
const PASSES: i64 = 4;

fn emit_sym(text: &mut String, seed: u64) {
    let mut r = seed;
    let n = 3 + xs_mod(r, 12);
    for _ in 0..n { r = xs_next(r); text.push((b'a' + xs_mod(r, 26) as u8) as char); }
}

fn emit_num(text: &mut String, v: i64) {
    if v == 0 { text.push('0'); return; }
    let mut tmp = [0u8; 24];
    let (mut k, mut d) = (0usize, v);
    while d > 0 { tmp[k] = b'0' + (d % 10) as u8; k += 1; d /= 10; }
    while k > 0 { k -= 1; text.push(tmp[k] as char); }
}

fn gen(text: &mut String, depth: i64, seed: u64) -> u64 {
    let mut r = xs_next(seed);
    if depth == 0 || xs_mod(r, 4) == 0 {
        if xs_mod(r >> 8, 2) == 0 { emit_sym(text, r); }
        else { emit_num(text, xs_mod(r >> 16, 100000)); }
        text.push(' ');
        return r;
    }
    text.push('(');
    let kids = 2 + xs_mod(r >> 24, 4);
    for _ in 0..kids { r = gen(text, depth - 1, r); }
    text.push(')');
    text.push(' ');
    r
}

enum Node<'a> {
    Sym { name: &'a str, next: u32 },
    Num { v: i32, next: u32 },
    List { first: u32, next: u32 },
}

#[inline(always)]
fn scan_num(b: &[u8], mut p: usize, d0: u8) -> (i32, usize) {
    let n = b.len();
    let mut v = d0 as i64;
    p += 1;
    while p < n {
        let d = b[p].wrapping_sub(b'0');
        if d > 9 { break; }
        v = v * 10 + d as i64;
        p += 1;
    }
    (v as i32, p)
}

#[inline(always)]
fn scan_sym(b: &[u8], mut p: usize) -> usize {
    let n = b.len();
    p += 1;
    while p < n {
        let ch = b[p];
        if ch <= b')' && (ch == b' ' || ch == b'(' || ch == b')') { break; }
        p += 1;
    }
    p
}

fn parse_list<'a>(text: &'a str, b: &[u8], mut p: usize, pool: &mut Vec<Node<'a>>, prev: u32) -> (u32, usize) {
    let n = b.len();
    let mut chain: u32 = 0;
    loop {
        while p < n && b[p] == b' ' { p += 1; }
        let ch = b[p];
        if ch == b')' { p += 1; break; }
        if ch == b'(' {
            let (node, np) = parse_list(text, b, p + 1, pool, chain);
            chain = node;
            p = np;
        } else {
            let d0 = ch.wrapping_sub(b'0');
            if d0 <= 9 {
                let (v, np) = scan_num(b, p, d0);
                p = np;
                pool.push(Node::Num { v, next: chain });
                chain = pool.len() as u32 - 1;
            } else {
                let start = p;
                p = scan_sym(b, p);
                pool.push(Node::Sym { name: &text[start..p], next: chain });
                chain = pool.len() as u32 - 1;
            }
        }
    }
    pool.push(Node::List { first: chain, next: prev });
    (pool.len() as u32 - 1, p)
}

fn walk_chain(pool: &[Node], mut c: u32, p: i64) -> i64 {
    let mut acc: i64 = 0;
    while c != 0 {
        match &pool[c as usize] {
            Node::Sym { name, next } => {
                acc += name.len() as i64 + name.as_bytes()[0] as i64 + p;
                c = *next;
            }
            Node::Num { v, next } => {
                acc += (*v as i64) ^ p;
                c = *next;
            }
            Node::List { first, next } => {
                acc += 1 + walk_chain(pool, *first, p);
                c = *next;
            }
        }
    }
    acc
}

fn walk(pool: &[Node], i: u32, p: i64) -> i64 {
    match &pool[i as usize] {
        Node::Sym { name, .. } => name.len() as i64 + name.as_bytes()[0] as i64 + p,
        Node::Num { v, .. } => (*v as i64) ^ p,
        Node::List { first, .. } => 1 + walk_chain(pool, *first, p),
    }
}

fn main() {
    let mut text = String::new();
    let mut seed: u64 = 12345;
    for _ in 0..N { seed = gen(&mut text, DEPTH, seed); }
    let b = text.as_bytes();
    let n = b.len();
    let mut p = 0usize;
    let mut pool: Vec<Node> = Vec::new();
    pool.push(Node::Num { v: 0, next: 0 });
    let mut roots: Vec<u32> = Vec::new();
    loop {
        while p < n && b[p] == b' ' { p += 1; }
        if p >= n { break; }
        let ch = b[p];
        if ch == b'(' {
            let (r, np) = parse_list(&text, b, p + 1, &mut pool, 0);
            p = np;
            roots.push(r);
        } else {
            let d0 = ch.wrapping_sub(b'0');
            if d0 <= 9 {
                let (v, np) = scan_num(b, p, d0);
                p = np;
                pool.push(Node::Num { v, next: 0 });
                roots.push(pool.len() as u32 - 1);
            } else {
                let start = p;
                p = scan_sym(b, p);
                pool.push(Node::Sym { name: &text[start..p], next: 0 });
                roots.push(pool.len() as u32 - 1);
            }
        }
    }
    emit(text.len() as i64);
    emit(pool.len() as i64 - 1);
    emit(roots.len() as i64);
    emit(0);
    let mut total: i64 = 0;
    for &r in &roots {
        for pass in 0..PASSES { total += walk(&pool, r, pass); }
    }
    emit(total);
}
