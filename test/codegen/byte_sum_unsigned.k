// runtime-debug all-levels
// Unsigned byte sums wrap even when the signed debug path traps.
fn check(n: i64, seed: u64, high: bool) {
    var data: u8[>..] = [];
    var expected = seed;
    for i in n {
        let b = if high { 255 as u8 } else { ((i * 97 + 3) % 256) as u8 };
        data.push(b);
        expected += b;
    }
    var total: u64 = seed;
    for b in data { total += b; }
    assert(total == expected);
    var via_slice: u64 = seed;
    for b in data[..] { via_slice += b; }
    assert(via_slice == expected);
}

fn main() {
    for n in 515 {
        check(n, 0xffffffffffffffff, true);
        check(n, 0xffffffffffff0000, false);
    }
    check(65537, 0xffffffffffff0001, true);
    print("ok");
}
