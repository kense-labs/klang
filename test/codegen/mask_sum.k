// runtime-debug all-levels
// Cross the sign boundary before widening. The reference keeps all three
// operations in one loop so the single-statement optimization cannot match.
fn check_i32(data: const i32[:]) {
    var a = -5;
    var b = 11;
    var c = -13;
    for m in 256 { for v in data { a += v ^ m; } }
    for m in 256 { for v in data { b += m & v; } }
    for m in 256 { for v in data { c += v | m; } }
    var ra = -5;
    var rb = 11;
    var rc = -13;
    for m in 256 {
        for v in data {
            ra += v ^ m;
            rb += m & v;
            rc += v | m;
        }
    }
    assert(a == ra && b == rb && c == rc);
}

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
    let edges: i32[9] = [-2147483648, -2147483647, -257, -1, 0, 1, 255, 256, 2147483647];
    for n in 10 { check_i32(edges[..n]); }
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
