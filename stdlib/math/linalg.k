// The K standard library: `math.linalg` — dense `f64` matrices, vector norms,
// matrix multiply, transpose, determinant, and partial-pivot LU linear solver.

namespace linalg;

import std;
import math;

root struct Matrix {
    rows: i64      = 0,
    cols: i64      = 0,
    data: f64[>..] = [],
}

// Formally verified row-major index calculation (`r * cols + c` in `[0, rows * cols)`).
fn mat_index(r: i64, c: i64, rows: i64, cols: i64) -> i64
    requires 0 <= r && r < rows && 0 <= c && c < cols && rows <= 10000 && cols <= 10000
    ensures in_bounds: 0 <= result && result < 100000000 && result == r * cols + c
{
    return r * cols + c;
}

fn init(m: Matrix&, rows: i64, cols: i64) -> bool {
    if rows <= 0 || cols <= 0 || rows > 10000 || cols > 10000 { return false; }
    m.rows = rows;
    m.cols = cols;
    m.data.resize(0);
    m.data.resize(rows * cols, 0.0);
    return true;
}

fn identity(m: Matrix&, n: i64) -> bool {
    if !init(m, n, n) { return false; }
    for i in n { m.data[mat_index(i, i, n, n)] = 1.0; }
    return true;
}

fn get(m: const Matrix&, r: i64, c: i64) -> f64 {
    if r < 0 || r >= m.rows || c < 0 || c >= m.cols { return 0.0; }
    return m.data[mat_index(r, c, m.rows, m.cols)];
}

fn set(m: Matrix&, r: i64, c: i64, v: f64) -> bool {
    if r < 0 || r >= m.rows || c < 0 || c >= m.cols { return false; }
    m.data[mat_index(r, c, m.rows, m.cols)] = v;
    return true;
}

fn dot(a: const f64[:], b: const f64[:]) -> f64, bool {
    if a.len != b.len { return 0.0, false; }
    var acc = 0.0;
    for i in a.len { acc += a[i] * b[i]; }
    return acc, true;
}

fn norm2(v: const f64[:]) -> f64 {
    var acc = 0.0;
    for i in v.len { acc += v[i] * v[i]; }
    return sqrt(acc);
}

fn add(a: const Matrix&, b: const Matrix&, out: Matrix&) -> bool {
    if a.rows != b.rows || a.cols != b.cols || a.rows <= 0 || a.cols <= 0 { return false; }
    if !init(out, a.rows, a.cols) { return false; }
    for i in a.data.len { out.data[i] = a.data[i] + b.data[i]; }
    return true;
}

fn transpose(a: const Matrix&, out: Matrix&) -> bool {
    if a.rows <= 0 || a.cols <= 0 { return false; }
    if !init(out, a.cols, a.rows) { return false; }
    for r in a.rows {
        for c in a.cols {
            out.data[mat_index(c, r, out.rows, out.cols)] = a.data[mat_index(r, c, a.rows, a.cols)];
        }
    }
    return true;
}

fn matmul(a: const Matrix&, b: const Matrix&, out: Matrix&) -> bool {
    if a.rows <= 0 || a.cols <= 0 || b.cols <= 0 || a.cols != b.rows { return false; }
    if !init(out, a.rows, b.cols) { return false; }
    for r in a.rows {
        for k in a.cols {
            let av = a.data[mat_index(r, k, a.rows, a.cols)];
            for c in b.cols {
                let idx = mat_index(r, c, out.rows, out.cols);
                out.data[idx] += av * b.data[mat_index(k, c, b.rows, b.cols)];
            }
        }
    }
    return true;
}

// Solve `A * x = b` via Gaussian elimination with partial pivoting.
// Returns false if `A` is non-square, size mismatches `b`, or `A` is singular.
fn solve_lu(a: const Matrix&, b: const f64[:], x: f64[>..]&) -> bool {
    let n = a.rows;
    if n <= 0 || a.cols != n || b.len != n { return false; }
    var u: f64[>..] = [];
    u.append(a.data[..]);
    var rhs: f64[>..] = [];
    rhs.append(b[..]);
    for col in n {
        var piv = col;
        var max_v = abs(u[mat_index(col, col, n, n)]);
        for r in (col + 1)..n {
            let v = abs(u[mat_index(r, col, n, n)]);
            if v > max_v {
                max_v = v;
                piv = r;
            }
        }
        if max_v < 1e-12 { return false; }
        if piv != col {
            for c in col..n {
                let i1 = mat_index(col, c, n, n);
                let i2 = mat_index(piv, c, n, n);
                let tmp = u[i1];
                u[i1] = u[i2];
                u[i2] = tmp;
            }
            let rt = rhs[col];
            rhs[col] = rhs[piv];
            rhs[piv] = rt;
        }
        let diag = u[mat_index(col, col, n, n)];
        for r in (col + 1)..n {
            let factor = u[mat_index(r, col, n, n)] / diag;
            u[mat_index(r, col, n, n)] = 0.0;
            for c in (col + 1)..n {
                let ri = mat_index(r, c, n, n);
                u[ri] -= factor * u[mat_index(col, c, n, n)];
            }
            rhs[r] -= factor * rhs[col];
        }
    }
    x.resize(0);
    x.resize(n, 0.0);
    var row = n - 1;
    while row >= 0 {
        var s = rhs[row];
        for c in (row + 1)..n { s -= u[mat_index(row, c, n, n)] * x[c]; }
        x[row] = s / u[mat_index(row, row, n, n)];
        row -= 1;
    }
    return true;
}

// Determinant of a square matrix via partial-pivot elimination.
fn det(a: const Matrix&) -> f64, bool {
    let n = a.rows;
    if n <= 0 || a.cols != n { return 0.0, false; }
    var u: f64[>..] = [];
    u.append(a.data[..]);
    var sign = 1.0;
    for col in n {
        var piv = col;
        var max_v = abs(u[mat_index(col, col, n, n)]);
        for r in (col + 1)..n {
            let v = abs(u[mat_index(r, col, n, n)]);
            if v > max_v {
                max_v = v;
                piv = r;
            }
        }
        if max_v < 1e-12 { return 0.0, true; }
        if piv != col {
            for c in col..n {
                let i1 = mat_index(col, c, n, n);
                let i2 = mat_index(piv, c, n, n);
                let tmp = u[i1];
                u[i1] = u[i2];
                u[i2] = tmp;
            }
            sign = -sign;
        }
        let diag = u[mat_index(col, col, n, n)];
        for r in (col + 1)..n {
            let factor = u[mat_index(r, col, n, n)] / diag;
            for c in (col + 1)..n {
                let ri = mat_index(r, c, n, n);
                u[ri] -= factor * u[mat_index(col, c, n, n)];
            }
        }
    }
    var prod = sign;
    for i in n { prod *= u[mat_index(i, i, n, n)]; }
    return prod, true;
}
