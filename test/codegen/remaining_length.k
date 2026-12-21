// runtime-debug: the last requested index can exceed the signed range.
// A negative position must still use the signed subtraction.
fn unknown(data: const u8[:], pos: i64) -> bool {
    return data.len - pos < 5;
}

fn check(data: const u8[:], pos: i64) {
    assert(pos >= 0);
    let remaining = data.len - pos;
    assert((data.len - pos < 0) == (remaining < 0));
    assert((data.len - pos < 1) == (remaining < 1));
    assert((data.len - pos < 5) == (remaining < 5));
    assert((data.len - pos < 9223372036854775807) == (remaining < 9223372036854775807));
}

fn scan(data: const u8[:]) -> i64 {
    var pos = 0;
    var count = 0;
    while pos < data.len {
        if data.len - pos < 5 { break; }
        count += data[pos + 4];
        pos++;
    }
    return count;
}

fn main() {
    assert(!unknown("1234", -1) && unknown("1234", 0));
    for pos in [-10, -6, -1, 0, 1, 7] {
        assert(unknown("1234", pos) == (pos >= 0));
    }
    assert(scan("") == 0 && scan("1234") == 0);
    assert(scan("12345") == '5' && scan("123456") == '5' + '6');
    for pos in [0, 1, 4, 5, 6, 9223372036854775806, 9223372036854775807] {
        check("", pos);
        check("12345", pos);
    }
    print("ok");
}
