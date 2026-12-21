// Exercise literal divisors separately from the variable-divisor checks.
var calls = 0;

fn read_value(x: u64) -> u64 {
    calls++;
    return x;
}

fn check(x: u64) {
    let before = calls;
    assert(read_value(x) % 1 == 0);
    assert(read_value(x) % 2 == (x & 1));
    assert(read_value(x) % 3 == x - x / 3 * 3);
    assert(read_value(x) % 6 == x - x / 6 * 6);
    assert(read_value(x) % 65534 == x - x / 65534 * 65534);
    assert(read_value(x) % 65535 == x - x / 65535 * 65535);
    assert(read_value(x) % 65536 == (x & 65535));
    assert(read_value(x) % 65538 == x - x / 65538 * 65538);
    assert(read_value(x) % 4294967297 == x - x / 4294967297 * 4294967297);
    assert(calls == before + 9);
}

fn main() {
    let values: u64[10] = [0, 1, 65533, 65534, 65535, 65536, 65537,
        4294967296, 0x8000000000000000, 0xffffffffffffffff];
    for x in values { check(x); }
    for i in 65536 {
        let x = i as u64;
        check(x);
        check(0xffffffffffffffff - x);
    }
    print(calls);
}
