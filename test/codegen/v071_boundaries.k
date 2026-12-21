import std;

// 1. Tail-recursive function mutating a `var` ref parameter (opt_tre_locate fix).
recursive fn tre_acc(n: i64, out: i64&) {
    if n <= 0 { return; }
    out += n;
    tre_acc(n - 1, out);
}

// 2. Optional reference method call with relative-ref holder (cg_non_null_ref_value fix).
struct BoxVal { x: i64 }
fn get(b: const BoxVal&) -> i64 { return b.x; }

fn opt_ref_call(p: const BoxVal?) -> i64 {
    return p?.get() ?? -1;
}

// 3. Zero-sized element array operations (esz == 0 div-by-zero fixes).
enum Unit { One }

// 4. Loop break + defer shrinking array must invalidate BCE facts on break exit.
fn loop_break_defer_shrink() -> i64 {
    var a: i64[>..<] = [7, 8, 9];
    var i: i64 = 0;
    while i < a.len {
        defer { if a.len > 1 { a.pop(); } }
        if i == 0 { break; }
        i += 1;
    }
    return a.len;
}

// 5. Large limited-capacity literal >= 1MB exercises k_stack_check_large safely.
fn large_cap_ok() -> i64 {
    var big: u8[..] = [..1100000];
    big.push(42);
    return big.len;
}

// 6. Euclidean modulo & compound div/mod/shift on narrow & 64-bit ints.
fn arith_checks() -> i64 {
    var x: i64 = -7;
    x %= 3;
    var y: i64 = -10;
    y /= 3;
    var b: u8 = 1;
    var s: u8 = 9; // 9 & 7 == 1
    b <<= s;
    var w: u16 = 3;
    var ws: u16 = 17; // 17 & 15 == 1
    w <<= ws;
    return x * 1000 + y * 100 + b * 10 + w;
}

fn main() {
    var total: i64 = 0;
    tre_acc(10, total);
    let bv = BoxVal { x: 42 };
    let r1 = opt_ref_call(bv);
    let r2 = opt_ref_call(null);

    var empties: Unit[>..] = [];
    for _ in 0..4 { empties.push(Unit.One); }
    let eidx = empties.index_of(empties[2]);

    let lbd = loop_break_defer_shrink();
    let lcap = large_cap_ok();
    let ac = arith_checks();

    print(total, " ", r1, " ", r2, " ", eidx, " ", lbd, " ", lcap, " ", ac);
}
