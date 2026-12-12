// runtime-debug all-levels
fn check(data: const i64[:], seed: i64) {
    var a = seed;
    var b = seed;
    var c = seed;
    for m in 16 { for x in data { a += x ^ m; } }
    for m in 32 { for x in data { b += m & x; } }
    for m in 64 { for x in data { c += m | x; } }
    var ra = seed;
    var rb = seed;
    var rc = seed;
    // Dynamic loop boundaries and multiple statements keep this scalar.
    for x in data {
        for m in 64 {
            if m < 16 { ra += m ^ x; }
            if m < 32 { rb += x & m; }
            rc += x | m;
        }
    }
    assert(a == ra && b == rb && c == rc);
}

fn main() {
    var data: i64[>..] = [];
    check(data, -7);
    for i in 129 {
        data.push(i * 3 - 171);
        check(data, i - 32);
    }
    let fixed: i32[4] = [-3, 5, 8, 37];
    var sum: i64 = 0;
    for m in 8 { for v in fixed { sum += v ^ m; } }
    var expected: i64 = 0;
    var visits = 0;
    for m in 8 {
        for v in fixed {
            visits++;
            expected += v ^ m;
        }
    }
    assert(visits == 32 && expected == sum);
    for m in 3 { for v in fixed { sum += v & m; } }
    for v in fixed { expected += (v & 1) + (v & 2); }
    assert(sum == expected);
    print("ok");
}
