// The K standard library: `functional` — zero-cost monomorphized functional
// slice combinators powered by trailing closures (zero heap allocation, zero closure boxing).

namespace functional;

import std;

// Return true iff `Pred(x)` holds for every element of `xs`.
fn all<T, Pred>(xs: const T[:]) -> bool {
    for i in xs.len {
        if !Pred(xs[i]) { return false; }
    }
    return true;
}

// Return true iff `Pred(x)` holds for at least one element of `xs`.
fn any<T, Pred>(xs: const T[:]) -> bool {
    for i in xs.len {
        if Pred(xs[i]) { return true; }
    }
    return false;
}

// Return true iff `Pred(x)` holds for no element of `xs`.
fn none<T, Pred>(xs: const T[:]) -> bool {
    for i in xs.len {
        if Pred(xs[i]) { return false; }
    }
    return true;
}

// Count elements of `xs` satisfying `Pred(x)`.
fn count<T, Pred>(xs: const T[:]) -> i64 {
    var n: i64 = 0;
    for i in xs.len {
        if Pred(xs[i]) { n += 1; }
    }
    return n;
}

// Return the first index `i` where `Pred(xs[i])` is true, or `-1`.
fn find_index<T, Pred>(xs: const T[:]) -> i64 {
    for i in xs.len {
        if Pred(xs[i]) { return i; }
    }
    return -1;
}

// Return the last index `i` where `Pred(xs[i])` is true, or `-1`.
fn find_last_index<T, Pred>(xs: const T[:]) -> i64 {
    var i = xs.len;
    while i > 0 {
        i -= 1;
        if Pred(xs[i]) { return i; }
    }
    return -1;
}

// Left fold over `xs`: `acc = F(acc, xs[i])`.
fn fold<T, Acc, F>(xs: const T[:], init: Acc) -> Acc {
    var acc = init;
    for i in xs.len {
        acc = F(acc, xs[i]);
    }
    return acc;
}

// Invoke `F(i, xs[i])` for every element in order.
fn each_indexed<T, F>(xs: const T[:]) {
    for i in xs.len {
        F(i, xs[i]);
    }
}

// Invoke `F(a[i], b[i])` for every paired index up to `min(a.len, b.len)`.
// Returns the number of pairs visited.
fn zip_each<A, B, F>(a: const A[:], b: const B[:]) -> i64 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        F(a[i], b[i]);
    }
    return n;
}

// Invoke `F(chunk)` on contiguous non-overlapping sub-slices of length `<= chunk_size`.
// Returns the number of chunks visited (0 when `chunk_size <= 0` or `xs.len == 0`).
fn chunk_each<T, F>(xs: const T[:], chunk_size: i64) -> i64 {
    if chunk_size <= 0 || xs.len == 0 { return 0; }
    var pos:    i64 = 0;
    var chunks: i64 = 0;
    while pos < xs.len {
        let rem = xs.len - pos;
        let step = if rem < chunk_size { rem } else { chunk_size };
        F(xs[pos..pos + step]);
        pos += step;
        chunks += 1;
    }
    return chunks;
}

// Append all elements of `xs` matching `Pred(x)` into `out`. Returns appended count.
fn filter_into<T, Pred>(xs: const T[:], out: T[>..]&) -> i64 {
    var added: i64 = 0;
    for i in xs.len {
        if Pred(xs[i]) {
            out.push(xs[i]);
            added += 1;
        }
    }
    return added;
}

// Append `F(xs[i])` for every element into `out`. Returns appended count (`xs.len`).
fn map_into<T, U, F>(xs: const T[:], out: U[>..]&) -> i64 {
    for i in xs.len {
        out.push(F(xs[i]));
    }
    return xs.len;
}

// Partition `xs` into `yes` (where `Pred(x)` holds) and `no` (otherwise).
// Preserves element order and conserves length: `yes_added + no_added == xs.len`.
fn partition_into<T, Pred>(xs: const T[:], yes: T[>..]&, no: T[>..]&) -> i64 {
    var yes_n: i64 = 0;
    for i in xs.len {
        if Pred(xs[i]) {
            yes.push(xs[i]);
            yes_n += 1;
        } else {
            no.push(xs[i]);
        }
    }
    return yes_n;
}
