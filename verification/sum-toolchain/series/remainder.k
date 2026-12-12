import rng from "../../../bench/klang";

var calls = 0;
fn once(x: u64) -> u64 {
    calls++;
    return x;
}

fn check(x: u64, d: u64) {
    let reference = x - (x / d) * d;
    let before = calls;
    let result = once(x) % once(d);
    assert(calls == before + 2);
    assert(result == reference && result < d);
    var y = x;
    y %= once(d);
    assert(calls == before + 3 && y == reference);
}

fn main() {
    let values: u64[12] = [0, 1, 2, 3, 1000, 4294967294, 4294967295,
        4294967296, 4294967297, 0x7fffffffffffffff, 0x8000000000000000, 0xffffffffffffffff];
    for x in values {
        for d in values { if d != 0 { check(x, d); } }
    }
    var r: u64 = 12345;
    for i in 100000 {
        r = xs_next(r);
        let x = r;
        r = xs_next(r);
        check(x, r | 1);
        check(x, (r & 0xffffffff) | 1);
        check(x, 1000);
    }
    print(calls);
}
