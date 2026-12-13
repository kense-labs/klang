// S-expression generate, parse, and walk with leaf-inlined list parsing
// and tail-recursive sibling traversal over the compact variable-width pool.
// Keeps the exact Sexp enum layout (inline u8[varint] symbols, 4-byte
// self-relative links), `return from` error handling, and four-pass root walk
// of sexp_roots.k.
import rng;
import std;

let N = 200000;                          // BENCH_N
let DEPTH = 4;
let PASSES = 4;

enum Sexp {
    Sym  { next: Sexp..&<u32>?, name: u8[varint] },
    Num  { next: Sexp..&<u32>?, v: i64 },
    List { next: Sexp..&<u32>?, first: Sexp..&<u32>? },
}

var text: u8[>..] = [];
var pool: Sexp..[>..] = [];
var roots: Sexp..&[>..] = [];

// --- generation --------------------------------------------------------------

fn emit_sym(seed: u64) {
    var r = seed;
    let n = 3 + xs_mod(r, 12);
    for i in n {
        r = xs_next(r);
        text.push(('a' + xs_mod(r, 26)) as! u8);
    }
}

recursive fn gen(depth: i64, seed: u64) -> u64 {
    var r = xs_next(seed);
    if depth == 0 || xs_mod(r, 4) == 0 {
        if xs_mod(r >> 8, 2) == 0 { emit_sym(r); }
        else { format_int(text, xs_mod(r >> 16, 100000), 10, 0, ' '); }
        text.push(' ');
        return r;
    }
    text.push('(');
    let kids = 2 + xs_mod(r >> 24, 4);
    for k in kids { r = gen(depth - 1, r); }
    text.push(')');
    text.push(' ');
    r
}

// --- parsing (leaves handled inline in list loop; only '(' recurses) ---------

inline fn scan_num(s: const u8[:], p0: u64, d0: u8) -> i64, u64 {
    let n = s.len as u64;
    var v: i64 = d0;
    var p = p0 + 1;
    while p < n {
        let d = s[p] - '0';
        if d > 9 { break; }
        v = v * 10 + d;
        p++;
    }
    return v, p;
}

inline fn scan_sym(s: const u8[:], p0: u64) -> u64 {
    let n = s.len as u64;
    var p = p0 + 1;
    while p < n {
        let b = s[p];
        if b <= ')' && (b == ' ' || b == '(' || b == ')') { break; }
        p++;
    }
    return p;
}

recursive fn parse_list(s: const u8[:], p0: u64, prev: Sexp..&?) -> Sexp..&, u64 {
    let n = s.len as u64;
    var p = p0;
    var chain: Sexp..&? = null;
    loop {
        while p < n && s[p] == ' ' { p++; }
        guard p < n else { return 0, "unclosed" from parse_all; }
        let ch = s[p];
        if ch == ')' { p++; break; }
        if ch == '(' {
            let node, np = parse_list(s, p + 1, chain);
            chain .= node;
            p = np;
        } else {
            let d0 = ch - '0';
            if d0 <= 9 {
                let v, np = scan_num(s, p, d0);
                p = np;
                chain .= pool.push(Sexp.Num { next: chain, v: v });
            } else {
                let start = p;
                p = scan_sym(s, p);
                chain .= pool.push(Sexp.Sym { next: chain, name: s[start..p] });
            }
        }
    }
    return pool.push(Sexp.List { next: prev, first: chain }), p;
}

fn parse_all() -> i64, u8[] {
    let s = text[..];
    let n = s.len as u64;
    var p: u64 = 0;
    loop {
        while p < n && s[p] == ' ' { p++; }
        guard p < n else { break; }
        let ch = s[p];
        if ch == '(' {
            let r, np = parse_list(s, p + 1, null);
            p = np;
            roots.push(r);
        } else {
            let d0 = ch - '0';
            if d0 <= 9 {
                let v, np = scan_num(s, p, d0);
                p = np;
                roots.push(pool.push(Sexp.Num { next: null, v: v }));
            } else {
                let start = p;
                p = scan_sym(s, p);
                roots.push(pool.push(Sexp.Sym { next: null, name: s[start..p] }));
            }
        }
    }
    return roots.len, "";
}

// --- walking (tail-recursive sibling traversal) ------------------------------

inline fn sym_val(n: Sexp.Sym&, p: i64) -> i64 {
    let nm = n.name;
    if nm.len > 0 { return nm.len + nm[0] + p; }
    return p;
}

recursive fn walk(n: Sexp.Sym&, p: i64) -> i64 { sym_val(n, p) }
recursive fn walk(n: Sexp.Num&, p: i64) -> i64 { n.v ^ p }
recursive fn walk(n: Sexp.List&, p: i64) -> i64 { 1 + walk_chain(n.first, p, 0) }

recursive fn siblings(n: Sexp.Sym&, p: i64, acc: i64) -> i64 {
    return walk_chain(n.next, p, acc + sym_val(n, p));
}
recursive fn siblings(n: Sexp.Num&, p: i64, acc: i64) -> i64 {
    return walk_chain(n.next, p, acc + (n.v ^ p));
}
recursive fn siblings(n: Sexp.List&, p: i64, acc: i64) -> i64 {
    return walk_chain(n.next, p, acc + 1 + walk_chain(n.first, p, 0));
}

recursive fn walk_chain(c: Sexp..?, p: i64, acc: i64) -> i64 {
    guard c else { return acc; }
    return siblings(c, p, acc);
}

fn main() {
    var seed: u64 = 12345;
    for i in N { seed = gen(DEPTH, seed); }
    let nroots, err = parse_all();
    print(text.len);
    print(pool.len);
    print(nroots);
    print(err.len);
    var total = 0;
    for r in roots {
        for p in PASSES { total += walk(r, p); }
    }
    print(total);
}
