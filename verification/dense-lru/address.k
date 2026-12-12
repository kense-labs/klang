// Check address arithmetic only. Never dereference synthetic addresses.
let N = 8000000;                         // BENCH_N
let CAP = N / 8;
let KEYS = CAP * 2;

let SLOTS = KEYS + 2;

inline fn prev(base: u64, i: i64) -> u64 {
    assert(i >= 0 && i < SLOTS);
    return base + (i as u64) * 4;
}

inline fn entry(base: u64, i: i64) -> u64 {
    assert(i >= 0 && i < SLOTS);
    return base + (SLOTS as u64) * 4 + (i as u64) * 8;
}


fn verify(base: u64) {
    var selected: u64 = 0;
    if base <= 0x7fffffffffffffff {
        selected = base & 0x7fffffffffffffff;
    } else {
        selected = base;
    }
    assert(selected == base);
    for i in SLOTS {
        let a = prev(selected, i);
        let b = entry(selected, i);
        assert(a == base + (i as u64) * 4);
        assert(b == base + ((i as u64) * 2 + SLOTS) * 4);
        assert(a != 0 && b != 0 && b + 4 != 0);
        assert(b + 7 >= b);
    }
}
fn main() {
    verify(4);
    verify(0x7ffffffffffffffc);
    verify(0x8000000000000000);
    verify(0xffffffffffffffff - (SLOTS * 12 - 1));
    print(SLOTS);
}
