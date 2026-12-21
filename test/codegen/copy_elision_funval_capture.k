// Regression test for cg_frames.k copy-elision soundness with FunVal captures & repetition.
struct Big {
    a: i64[8] = [1, 2, 3, 4, 5, 6, 7, 8],
}

fn read_across<F>(x: Big) -> i64 {
    let v = x.a[0];
    F();
    return v + x.a[0];
}

fn repeat2<F>() {
    F();
    F();
}

fn mutate_val(var x: Big) -> i64 {
    let r = x.a[0];
    x.a[0] = 999;
    return r;
}

fn main() {
    var s = Big {};
    let r1 = read_across(s) { s.a[0] = 999; };

    let s2 = Big {};
    var sum: i64 = 0;
    repeat2() { sum += mutate_val(s2); };

    print(r1, " ", sum);
}
