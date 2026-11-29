// BCE differential-fuzz program generator, in K. The Python harness
// (bench/bce_fuzz.py) decides which programs to run and compares the two
// JIT runs; this program only writes the sources, which is the part that
// was Python's string assembly and is the part a K implementation is for.
//
// Every program is built from 2..5 loop shapes chosen by an xorshift64
// stream seeded from the program's seed, with the same off-by-one
// mutations the Python generator applies, so a share of the programs are
// unsafe and a check the pass wrongly elides shows up as a difference
// between the --jit and the --no-bce run. The shapes are the 22 kinds of
// bench/bce_fuzz.py (kind 11 is absent there too); the random stream is
// this program's own, so a seed reproduces its programs here but need not
// match the Python generator's files byte for byte.
//
//   k run fuzzgen.k -- out_dir seed count     writes f<seed>.k .. f<seed+count-1>.k
//   k run fuzzgen.k -- out_dir seed count --stdout   writes to stdout instead

import rng;
import std;
import os;

struct Gen {
    r: u64,
    out: u8[>..],
}

fn next(g: Gen&) -> i64 {
    g.r = xs_next(g.r);
    xs_mod(g.r, 1 << 30)
}

// One of the arguments, with the first weighted triple like the Python
// pick's repeated entries (0, 0, 1).
fn pick2(g: Gen&, a: i64, b: i64, wa: i64, wb: i64) -> i64 {
    let k = xs_mod(next(g) as u64, wa + wb);
    if k < wa { a } else { b }
}

fn pick3(g: Gen&, a: i64, b: i64, c: i64) -> i64 {
    let k = next(g) % 3;
    if k == 0 { a } else if k == 1 { b } else { c }
}

fn pick4(g: Gen&, a: i64, b: i64, c: i64, d: i64) -> i64 {
    let k = next(g) % 4;
    if k == 0 { a } else if k == 1 { b } else if k == 2 { c } else { d }
}

fn put(g: Gen&, s: const u8[:]) { g.out.append(s); }

// A line of the shape, indented four spaces inside body().
fn line(g: Gen&) { put(g, "    "); }

fn endline(g: Gen&) { put(g, ";\n"); }

// Append a decimal integer.
fn int(g: Gen&, v: i64) { format_int(g.out, v, 10, 0, ' '); }

// Append one of the two array names.
fn arr(g: Gen&, a: i64) { put(g, if a == 0 { "a" } else { "b" }); }

// Append a shape-local name: prefix + n.
fn name(g: Gen&, prefix: const u8[:], n: i64) { put(g, prefix); int(g, n); }

// The optional offsets and pick lists each shape reads from the stream,
// in the order the Python shape() reads them, so a shape's own choices
// are stable within a program.
struct Ch {
    off: i64, off2: i64, k: i64,
}

fn choices(g: Gen&) -> Ch {
    var off = 0;
    let o = next(g) % 6;
    if o == 3 { off = 1; } else if o == 4 { off = -1; }
    var off2 = 0;
    let o2 = next(g) % 8;
    if o2 == 5 { off2 = 1; } else if o2 == 6 { off2 = -1; } else if o2 == 7 { off2 = 2; }
    Ch { off, off2, next(g) % 5 }
}

fn clampi3(x: i64, lo: i64, hi: i64) -> i64 { if x < lo { lo } else if x > hi { hi } else { x } }

// `lo + c` or `lo - c` by sign, without a sign prefix on nonnegative c.
fn signed(g: Gen&, base: const u8[:], c: i64) {
    put(g, base);
    if c < 0 { put(g, " - "); int(g, -c); } else if c > 0 { put(g, " + "); int(g, c); }
}

fn shape(g: Gen&, a: i64, n: i64) {
    let c = choices(g);
    let off = c.off;
    let off2 = c.off2;
    let k = c.k;
    let kind = next(g) % 23;
    let i = n;
    let j = n;
    let lt = n;
    let s = n;
    let e = n;
    let w = n;
    if kind == 0 {   // two indices towards each other
        line(g); put(g, "var i"); int(g, i); put(g, " = "); int(g, if off < 0 { 0 } else { off }); endline(g);
        line(g); put(g, "var j"); int(g, j); put(g, " = "); arr(g, a); put(g, ".len - ");
        int(g, if off2 <= 1 { 1 - off2 } else { 0 }); endline(g);
        line(g); put(g, "while i"); int(g, i); put(g, " "); put(g, if k % 3 == 0 { "<" } else if k % 3 == 1 { "<" } else { "<=" });
        put(g, " j"); int(g, j); put(g, " {\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[i"); int(g, i); put(g, "] * 3 + "); arr(g, a);
        put(g, "[j"); int(g, j); put(g, "];\n");
        line(g); put(g, "    i"); int(g, i); put(g, "++;\n");
        line(g); put(g, "    j"); int(g, j); put(g, "--;\n");
        line(g); put(g, "}\n");
    } else if kind == 1 {   // lookahead
        line(g); put(g, "var i"); int(g, i); put(g, " = 0;\n");
        line(g); put(g, "while i"); int(g, i); put(g, " < "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    if "); arr(g, a); put(g, "[i"); int(g, i); put(g, "] > 4 && i"); int(g, i);
        put(g, " + "); int(g, 1 + (if off > 0 { off } else { 0 })); put(g, " "); put(g, if k % 3 == 2 { "<=" } else { "<" });
        put(g, " "); arr(g, a); put(g, ".len && "); arr(g, a); put(g, "[i"); int(g, i); put(g, " + 1] > 2 { acc += ");
        arr(g, a); put(g, "[i"); int(g, i); put(g, " + 1]; i"); int(g, i); put(g, " += 2; continue; }\n");
        line(g); put(g, "    i"); int(g, i); put(g, "++;\n");
        line(g); put(g, "}\n");
    } else if kind == 2 {   // branch-free partition
        line(g); put(g, "var lt"); int(g, lt); put(g, " = "); int(g, if off < 0 { 0 } else { off }); endline(g);
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len"); put(g, if off2 == 1 { " - 1" } else { "" }); put(g, " {\n");
        line(g); put(g, "    let x"); int(g, n); put(g, " = "); arr(g, a); put(g, "[i"); int(g, i); put(g, "];\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[lt"); int(g, lt); put(g, "];\n");
        line(g); put(g, "    lt"); int(g, lt); put(g, " += if x"); int(g, n); put(g, " < "); int(g, k + 2);
        put(g, " { 1 } else { "); int(g, pick3(g, 0, 0, 1)); put(g, " };\n");
        line(g); put(g, "}\n");
        line(g); put(g, "if lt"); int(g, lt); put(g, " < "); arr(g, a); put(g, ".len { acc += "); arr(g, a);
        put(g, "[lt"); int(g, lt); put(g, "]; }\n");
    } else if kind == 3 {   // min/max window
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    let s"); int(g, s); put(g, " = max(i"); int(g, i); put(g, " - "); int(g, k); put(g, ", ");
        int(g, pick3(g, 0, 0, -1)); put(g, ");\n");
        line(g); put(g, "    let e"); int(g, e); put(g, " = min(i"); int(g, i); put(g, " + "); int(g, k + 1); put(g, ", ");
        arr(g, a); put(g, ".len"); put(g, if off == 1 { " + 1" } else { "" }); put(g, ");\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in s"); int(g, s); put(g, "..e"); int(g, e);
        put(g, " { acc += "); arr(g, a); put(g, "[j"); int(g, j); put(g, "]; }\n");
        line(g); put(g, "}\n");
    } else if kind == 4 {   // i + c <= len steps
        line(g); put(g, "var i"); int(g, i); put(g, " = 0;\n");
        line(g); put(g, "while i"); int(g, i); put(g, " + "); int(g, 3 + off); put(g, " <= "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[i"); int(g, i); put(g, "] + "); arr(g, a);
        put(g, "[i"); int(g, i); put(g, " + 1] * 2 + "); arr(g, a); put(g, "[i"); int(g, i); put(g, " + 2] * 4;\n");
        line(g); put(g, "    i"); int(g, i); put(g, " += "); int(g, pick4(g, 3, 3, 2, 1)); put(g, ";\n");
        line(g); put(g, "}\n");
    } else if kind == 5 {   // chunks of len / c
        let cc = pick3(g, 2, 3, 4);
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len / "); int(g, cc + (if off == -1 { 1 } else { 0 })); put(g, " {\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in "); int(g, cc + (if off == 1 { 1 } else { 0 }));
        put(g, " { acc += "); arr(g, a); put(g, "[i"); int(g, i); put(g, " * "); int(g, cc); put(g, " + j"); int(g, j); put(g, "]; }\n");
        line(g); put(g, "}\n");
    } else if kind == 6 {   // window a..a + n
        line(g); put(g, "if "); int(g, k); put(g, " <= "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    let w"); int(g, w); put(g, " = "); arr(g, a); put(g, "["); int(g, pick2(g, 0, 1, 2, 1)); put(g, "..");
        int(g, pick2(g, 0, 1, 2, 1)); put(g, " + "); int(g, k); put(g, "];\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in "); int(g, k + off); put(g, " { acc += w"); int(g, w);
        put(g, "[j"); int(g, j); put(g, "]; }\n");
        line(g); put(g, "}\n");
    } else if kind == 7 {   // scanner slicing start..pos
        line(g); put(g, "var i"); int(g, i); put(g, " = 0;\n");
        line(g); put(g, "while i"); int(g, i); put(g, " < "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    let s"); int(g, s); put(g, " = i"); int(g, i); put(g, ";\n");
        line(g); put(g, "    while i"); int(g, i); put(g, " < "); arr(g, a); put(g, ".len && "); arr(g, a);
        put(g, "[i"); int(g, i); put(g, "] != "); int(g, k); put(g, " { i"); int(g, i); put(g, "++; }\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[s"); int(g, s); put(g, "..i"); int(g, i);
        put(g, if off == 1 { " + 1" } else { "" }); put(g, "].len;\n");
        line(g); put(g, "    if i"); int(g, i); put(g, " < "); arr(g, a); put(g, ".len { i"); int(g, i); put(g, "++; }\n");
        line(g); put(g, "}\n");
    } else if kind == 8 {   // range from i + 1
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in i"); int(g, i); put(g, " + "); int(g, 1 + off); put(g, "..");
        arr(g, a); put(g, ".len { acc += "); arr(g, a); put(g, "[j"); int(g, j); put(g, "] * "); arr(g, a);
        put(g, "[i"); int(g, i); put(g, "]; }\n");
        line(g); put(g, "}\n");
    } else if kind == 9 {   // inclusive range end
        line(g); put(g, "if "); arr(g, a); put(g, ".len > 0 {\n");
        line(g); put(g, "    let e"); int(g, e); put(g, " = "); arr(g, a); put(g, ".len - ");
        int(g, 1 - clampi3(off, -1, 1)); put(g, ";\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in "); int(g, pick2(g, 0, 1, 1, 1)); put(g, "..e"); int(g, e);
        put(g, " + 1 { acc += "); arr(g, a); put(g, "[j"); int(g, j); put(g, "]; }\n");
        line(g); put(g, "}\n");
    } else if kind == 10 {   // search, then index
        line(g); put(g, "if "); arr(g, a); put(g, ".len > 0 {\n");
        line(g); put(g, "    let e"); int(g, e); put(g, " = find("); arr(g, a); put(g, ", ");
        if next(g) % 2 == 0 { int(g, k); } else { arr(g, a); put(g, "["); arr(g, a); put(g, ".len - 1]"); }
        put(g, ");\n");
        line(g); put(g, "    if e"); int(g, e); put(g, " >= "); int(g, pick3(g, 0, 0, -1)); put(g, " { acc += "); arr(g, a);
        put(g, "[e"); int(g, e); put(g, if off == 1 { " + 1" } else { "" }); put(g, "]; }\n");
        line(g); put(g, "}\n");
    } else if kind == 12 {   // a helper with early returns
        line(g); put(g, "if "); arr(g, a); put(g, ".len > 0 {\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[clampi("); int(g, k); signed(g, "", off); put(g, ", ");
        int(g, pick3(g, 0, 0, -1)); put(g, ", "); arr(g, a); put(g, ".len - 1 + "); int(g, if off2 > 0 { off2 } else { 0 }); put(g, ")]; }\n");
    } else if kind == 13 {   // push loop a continue in a block may cut short
        line(g); put(g, "var q"); int(g, n); put(g, ": i64[>..] = [];\n");
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    block { if "); arr(g, a); put(g, "[i"); int(g, i); put(g, "] > "); int(g, k + 2); put(g, " { continue; } }\n");
        line(g); put(g, "    q"); int(g, n); put(g, ".push("); arr(g, a); put(g, "[i"); int(g, i); put(g, "]);\n");
        line(g); put(g, "}\n");
        line(g); put(g, "if "); arr(g, a); put(g, ".len > 0 { acc += q"); int(g, n); put(g, "[");
        let which = next(g) % 3;
        if which == 1 { arr(g, a); put(g, ".len - 1"); } else { put(g, "q"); int(g, n); put(g, ".len - 1"); }
        put(g, "]; }\n");
    } else if kind == 14 {   // a break that moved the cursor
        line(g); put(g, "var i"); int(g, i); put(g, " = 0;\n");
        line(g); put(g, "loop {\n");
        line(g); put(g, "    if i"); int(g, i); put(g, " >= "); arr(g, a); put(g, ".len { i"); int(g, i);
        put(g, " += "); int(g, if off > 0 { off } else { 0 }); put(g, "; break; }\n");
        line(g); put(g, "    i"); int(g, i); put(g, "++;\n");
        line(g); put(g, "}\n");
        line(g); put(g, "if i"); int(g, i); put(g, " > 0 { acc += "); arr(g, a); put(g, "[i"); int(g, i); put(g, " - 1]; }\n");
    } else if kind == 15 {   // an if's value as the index
        line(g); put(g, "if "); arr(g, a); put(g, ".len > 0 {\n");
        line(g); put(g, "    let e"); int(g, e); put(g, " = if "); arr(g, a); put(g, "[0] > "); int(g, k); put(g, " { ");
        arr(g, a); put(g, ".len - 1 } else { "); int(g, (if off > 0 { off } else { 0 }) + pick3(g, 0, 0, 1)); put(g, " };\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[e"); int(g, e); put(g, "];\n");
        line(g); put(g, "}\n");
    } else if kind == 16 {   // multiples of the index against a multiple of the length
        let cc = pick3(g, 2, 3, 4);
        line(g); put(g, "var r"); int(g, n); put(g, ": i64[>..] = [];\n");
        line(g); put(g, "r"); int(g, n); put(g, ".resize("); int(g, cc); put(g, " * "); arr(g, a); put(g, ".len");
        let rs = next(g) % 4;
        if rs == 2 { put(g, " - 1"); } else if rs == 3 { put(g, " + 1"); }
        put(g, ", 1);\n");
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in "); int(g, cc + (if off > 0 { off } else { 0 }));
        put(g, " { acc += r"); int(g, n); put(g, "[");
        if next(g) % 2 == 0 { put(g, "i"); int(g, i); put(g, " * "); int(g, cc); } else { int(g, cc); put(g, " * i"); int(g, i); }
        put(g, " + j"); int(g, j); put(g, "]; }\n");
        line(g); put(g, "    let w"); int(g, w); put(g, " = r"); int(g, n); put(g, "["); int(g, cc); put(g, " * i"); int(g, i);
        put(g, ".."); int(g, cc); put(g, " * i"); int(g, i); put(g, " + "); int(g, cc + (if off2 - 1 > 0 { off2 - 1 } else { 0 })); put(g, "];\n");
        line(g); put(g, "    acc += w"); int(g, w); put(g, "["); int(g, cc - 1 + (if off > 0 { off } else { 0 })); put(g, "] + r"); int(g, n);
        put(g, "[(i"); int(g, i); put(g, " + 1) * "); int(g, cc); put(g, " - "); int(g, 1 - clampi3(off, -1, 1)); put(g, "];\n");
        line(g); put(g, "}\n");
    } else if kind == 17 {   // quotients against a rounded-up quotient length
        let sh = pick4(g, 1, 2, 3, 5);
        line(g); put(g, "var f"); int(g, n); put(g, ": i64[>..] = [];\n");
        line(g); put(g, "f"); int(g, n); put(g, ".resize(("); arr(g, a); put(g, ".len + "); int(g, (1 << sh) - (if next(g) % 4 == 3 { 2 } else { 1 }));
        put(g, ") >> "); int(g, sh); put(g, ", 1);\n");
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len"); put(g, if off == 1 { " + 1" } else { "" }); put(g, " {\n");
        line(g); put(g, "    acc += f"); int(g, n); put(g, "[i"); int(g, i); put(g, " >> "); int(g, sh); put(g, "];\n");
        line(g); put(g, "    var j"); int(g, j); put(g, " = i"); int(g, i); put(g, " << 1;\n");
        line(g); put(g, "    while j"); int(g, j); put(g, " "); let wc = next(g) % 3;
        put(g, if wc == 2 { "<=" } else { "<" }); put(g, " "); arr(g, a); put(g, ".len { acc += f"); int(g, n); put(g, "[j");
        int(g, j); put(g, " >> "); int(g, sh); put(g, "]; j"); int(g, j); put(g, " += i"); int(g, i); put(g, " + 1; }\n");
        line(g); put(g, "}\n");
    } else if kind == 18 {   // a stride loop from a start above zero
        let cc = pick3(g, 2, 3, 4);
        line(g); put(g, "var j"); int(g, j); put(g, " = "); int(g, pick4(g, 1, 2, 3, 0)); put(g, ";\n");
        line(g); put(g, "while j"); int(g, j); put(g, " + "); int(g, cc + (if off < 0 { off } else { 0 })); put(g, " <= "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[j"); int(g, j); put(g, "] + "); arr(g, a); put(g, "[j"); int(g, j);
        put(g, " + "); int(g, cc - 1); put(g, "];\n");
        line(g); put(g, "    j"); int(g, j); put(g, " += "); int(g, cc); put(g, ";\n");
        line(g); put(g, "}\n");
    } else if kind == 19 {   // an open-addressing probe under a mask
        line(g); put(g, "if "); arr(g, a); put(g, ".len "); let nc = next(g) % 3;
        put(g, if nc == 2 { ">=" } else { "!=" }); put(g, " 0 {\n");
        line(g); put(g, "    let m"); int(g, n); put(g, " = "); arr(g, a); put(g, ".len");
        let mc = next(g) % 4;
        if mc == 0 || mc == 1 { put(g, " - 1"); } else if mc == 2 { put(g, " * 2 - 1"); }
        put(g, ";\n");
        line(g); put(g, "    var i"); int(g, i); put(g, " = "); int(g, k); put(g, " & m"); int(g, n); put(g, ";\n");
        line(g); put(g, "    for j"); int(g, j); put(g, " in 3 { acc += "); arr(g, a); put(g, "[i"); int(g, i); put(g, "]; i"); int(g, i);
        put(g, " = (i"); int(g, i); put(g, " + "); int(g, if next(g) % 3 == 2 { 3 } else { 1 }); put(g, ") & m"); int(g, n); put(g, "; }\n");
        line(g); put(g, "}\n");
    } else if kind == 20 {   // a nonzero guard before an index below
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    if i"); int(g, i); put(g, " != "); int(g, pick3(g, 0, 0, 1)); put(g, " { acc += "); arr(g, a);
        put(g, "[i"); int(g, i); put(g, " - 1]; }\n");
        line(g); put(g, "}\n");
        line(g); put(g, "if "); arr(g, a); put(g, ".len != "); int(g, pick3(g, 0, 0, 1)); put(g, " { acc += "); arr(g, a);
        put(g, "["); arr(g, a); put(g, ".len - 1] + "); arr(g, a); put(g, "[0]; }\n");
    } else if kind == 21 {   // whole-struct stores through element references
        line(g); put(g, "var q"); int(g, n); put(g, ": Pt[>..] = [];\n");
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len { q"); int(g, n); put(g, ".push(Pt { x: ");
        arr(g, a); put(g, "[i"); int(g, i); put(g, "], y: i"); int(g, i); put(g, " }); }\n");
        line(g); put(g, "for &p"); int(g, n); put(g, ", i"); int(g, i); put(g, " in q"); int(g, n); put(g, " {\n");
        line(g); put(g, "    p"); int(g, n); put(g, " = Pt { x: p"); int(g, n); put(g, ".y, y: p"); int(g, n); put(g, ".x };\n");
        line(g); put(g, "    acc += "); arr(g, a); put(g, "[i"); int(g, i); put(g, if off == 1 { " + 1" } else { "" }); put(g, "] + p");
        int(g, n); put(g, ".x;\n");
        line(g); put(g, "}\n");
    } else if kind == 22 {   // pops under a length guard
        let st = n;
        line(g); put(g, "var st"); int(g, st); put(g, ": i64");
        if next(g) % 2 == 0 { put(g, "[>..] = []"); } else { put(g, "[..] = [..24]"); }
        endline(g);
        line(g); put(g, "for i"); int(g, i); put(g, " in "); arr(g, a); put(g, ".len { st"); int(g, st); put(g, ".push("); arr(g, a);
        put(g, "[i"); int(g, i); put(g, "]); }\n");
        line(g); put(g, "while st"); int(g, st); put(g, ".len ");
        let wc = next(g) % 3;
        put(g, if wc == 0 { ">" } else if wc == 1 { "!=" } else { ">=" }); put(g, " ");
        let wc2 = next(g) % 4;
        int(g, if wc2 == 3 { -1 } else { wc2 }); put(g, " { acc += st"); int(g, st); put(g, ".pop(); }\n");
        line(g); put(g, "for i"); int(g, i); put(g, " in "); int(g, k); put(g, " { st"); int(g, st); put(g, ".push(i"); int(g, i); put(g, "); }\n");
        line(g); put(g, "if st"); int(g, st); put(g, ".len "); let wc3 = next(g) % 3;
        put(g, if wc3 == 2 { ">" } else { ">=" }); put(g, " "); int(g, if next(g) % 3 == 2 { 1 } else { 2 });
        put(g, " { acc += st"); int(g, st); put(g, ".pop() * 3 + st"); int(g, st); put(g, ".pop(); }\n");
        line(g); put(g, "if st"); int(g, st); put(g, ".len != 0 { st"); int(g, st); put(g, ".pop(); acc += st"); int(g, st); put(g, ".len; }\n");
    } else {   // doubling passes (kind 11 and the rest)
        line(g); put(g, "var w"); int(g, w); put(g, " = 1;\n");
        line(g); put(g, "while w"); int(g, w); put(g, " < "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "    var i"); int(g, i); put(g, " = 0;\n");
        line(g); put(g, "    while i"); int(g, i); put(g, " < "); arr(g, a); put(g, ".len {\n");
        line(g); put(g, "        let s"); int(g, s); put(g, " = min(i"); int(g, i); put(g, " + w"); int(g, w); put(g, ", "); arr(g, a); put(g, ".len);\n");
        line(g); put(g, "        if s"); int(g, s); put(g, " > i"); int(g, i); put(g, " { acc += "); arr(g, a); put(g, "[s"); int(g, s); put(g, " - 1]; }\n");
        line(g); put(g, "        acc += "); arr(g, a); put(g, "[min(i"); int(g, i); put(g, " + w"); int(g, w); put(g, if off == 1 { " + 1" } else { "" });
        put(g, ", "); arr(g, a); put(g, ".len - 1)];\n");
        line(g); put(g, "        i"); int(g, i); put(g, " += 2 * w"); int(g, w); put(g, ";\n");
        line(g); put(g, "    }\n");
        line(g); put(g, "    w"); int(g, w); put(g, " *= 2;\n");
        line(g); put(g, "}\n");
    }
}

fn program(seed: i64, count_shapes_min: i64, count_shapes_max: i64) -> u8[>..] {
    var g = Gen { r: (seed as u64) * 0x9E3779B97F4A7C15 + 0x1234567, out: [] };
    // Advance once so seed 0 does not start the stream at a constant.
    g.r = xs_next(g.r);
    put(g, "import std;\nstruct Pt { x: i64, y: i64 }\n");
    put(g, "fn find(xs: i64[:], v: i64) -> i64 {\n    for x, i in xs { if x == v { return i; } }\n    return -1;\n}\n");
    put(g, "fn clampi(x: i64, lo: i64, hi: i64) -> i64 {\n    if x < lo { return lo; }\n    if x > hi { return hi; }\n    return x;\n}\n");
    put(g, "fn body(a: i64[:], b: i64[:]) -> i64 {\n    var acc = 0;\n");
    let nshapes = count_shapes_min + next(g) % (count_shapes_max - count_shapes_min + 1);
    for n in nshapes {
        shape(g, next(g) % 2, n);
    }
    put(g, "    return acc;\n}\nfn main() {\n    var xs: i64[>..] = [");
    for i in 12 {
        if i > 0 { put(g, ", "); }
        int(g, next(g) % 10);
    }
    put(g, "];\n    var ks: i64[>..] = [");
    int(g, next(g) % 13);
    put(g, ", ");
    int(g, next(g) % 13);
    put(g, "];\n    print(body(xs[..ks[0]], xs[..ks[1]]));\n}\n");
    return copy(g.out);
}

fn main() {
    let a = args();
    if a.len < 4 {
        write_stderr("usage: fuzzgen.k -- out_dir seed count [--stdout]\n");
        exit(2);
    }
    let out_dir = a[1][..];
    let seed = parse_int(a[2][..]);
    let count = parse_int(a[3][..]);
    let to_stdout = a.len > 4 && a[4][..] == "--stdout";
    if !to_stdout && !make_dir(out_dir) {
        write_stderr("fuzzgen: cannot create directory ");
        write_stderr(out_dir);
        write_stderr("\n");
        exit(1);
    }
    for s in seed..seed + count {
        let text = program(s, 2, 5);
        if to_stdout {
            print(text[..]);
        } else {
            var path: u8[>..] = [];
            path.append(out_dir);
            path.append("/f");
            format_int(path, s, 10, 0, ' ');
            path.append(".k");
            if !write_file(path[..], text[..]) {
                write_stderr("fuzzgen: cannot write ");
                write_stderr(path[..]);
                write_stderr("\n");
                exit(1);
            }
        }
    }
}
