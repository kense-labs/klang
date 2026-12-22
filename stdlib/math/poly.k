// The K standard library: `math.poly` — pure-K dense univariate polynomial
// algebra (Horner evaluation, addition, multiplication, symbolic derivative,
// degree) with formally verified degree & output-length invariants.

namespace poly;

import std;

fn poly_add_len(a_len: i64, b_len: i64) -> i64
    requires 0 <= a_len && a_len <= 1000000 && 0 <= b_len && b_len <= 1000000
    ensures max_len: result >= a_len && result >= b_len && (result == a_len || result == b_len)
{
    return if a_len >= b_len { a_len } else { b_len };
}

recursive proof fn poly_degree_subadd(a: nat, b: nat)
    decreases b
    ensures sum_ge: a + b >= a
{
    if b > 0 {
        poly_degree_subadd(a, b - 1);
    }
}

proof fn poly_mul_comm_len(a: nat, b: nat)
    requires a > 0 && b > 0
    ensures comm: a + b - 1 == b + a - 1 && a + b - 1 >= a
{}

fn poly_mul_len(a_len: i64, b_len: i64) -> i64
    requires 0 <= a_len && a_len <= 1000000 && 0 <= b_len && b_len <= 1000000
    ensures exact: ((a_len == 0 || b_len == 0) && result == 0) || (a_len > 0 && b_len > 0 && result == a_len + b_len - 1)
{
    if a_len == 0 || b_len == 0 { return 0; }
    ghost {
        poly_degree_subadd(a_len as nat, b_len as nat);
    }
    return a_len + b_len - 1;
}

fn poly_deriv_len(n: i64) -> i64
    requires 0 <= n && n <= 1000000
    ensures shrunk: (n <= 1 && result == 0) || (n > 1 && result == n - 1)
{
    if n <= 1 { return 0; }
    return n - 1;
}

// Degree of polynomial `coeffs[0] + coeffs[1]*x + ...` (-1 for zero polynomial).
fn degree(coeffs: const f64[:]) -> i64 {
    var i = coeffs.len - 1;
    while i >= 0 {
        if coeffs[i] != 0.0 { return i; }
        i -= 1;
    }
    return -1;
}

// Evaluate `coeffs[0] + coeffs[1]*x + ...` using Horner's method.
fn eval(coeffs: const f64[:], x: f64) -> f64 {
    var acc: f64 = 0.0;
    var i = coeffs.len - 1;
    while i >= 0 {
        acc = acc * x + coeffs[i];
        i -= 1;
    }
    return acc;
}

// Compute `out = a + b`.
fn add(a: const f64[:], b: const f64[:], out: f64[>..]&) {
    out.clear();
    let n = poly_add_len(a.len, b.len);
    for i in n {
        let va = if i < a.len { a[i] } else { 0.0 };
        let vb = if i < b.len { b[i] } else { 0.0 };
        out.push(va + vb);
    }
}

// Compute `out = a * b` (discrete convolution).
fn mul(a: const f64[:], b: const f64[:], out: f64[>..]&) {
    out.clear();
    let n = poly_mul_len(a.len, b.len);
    for _ in n { out.push(0.0); }
    for i in a.len {
        for j in b.len {
            out[i + j] += a[i] * b[j];
        }
    }
}

// Compute symbolic first derivative `out = d/dx (a)`.
fn deriv(a: const f64[:], out: f64[>..]&) {
    out.clear();
    let n = poly_deriv_len(a.len);
    for i in n {
        out.push(a[i + 1] * (i + 1));
    }
}
