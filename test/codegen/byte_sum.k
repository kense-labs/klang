// runtime-debug all-levels
// Keep an independent scalar reference while growing across block boundaries.
fn check(n: i64, seed: i64, high: bool) {
    var data: u8[>..] = [];
    var expected = seed;
    for i in n {
        let b = if high { 255 as u8 } else { ((i * 97 + 3) % 256) as u8 };
        data.push(b);
        expected += b;
    }
    var total: i64 = seed;
    for b in data { total += b; }
    assert(total == expected);
    var prefix: i64 = seed;
    var seen = 0;
    for b in data {
        prefix += b;
        seen += 1;
    }
    assert(seen == n && prefix == total);
}

fn main() {
    for n in 515 {
        check(n, 9223372036854775807 - n * 255, true);
        check(n, -9223372036854775807 - 1, false);
    }
    check(65537, -17, false);
    print("ok");
}
