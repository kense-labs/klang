// runtime-debug all-levels
fn decimal(b: u8) -> bool { b >= '0' && b <= '9' }

fn parse(data: const u8[:], from: i64, seed: i64) -> i64, i64 {
    var pos = from;
    var value = seed;
    while pos < data.len && decimal(data[pos]) {
        value = value * 10 + (data[pos] - '0');
        pos++;
    }
    return pos, value;
}

fn bounded(data: const u8[:], offset: i64, base: i64) -> i64, i64 {
    var pos = offset;
    let start = base;
    var value = 0;
    while pos < data.len && decimal(data[pos]) {
        if pos - start == 4 { return pos, -1; }
        value = value * 10 + (data[pos] - '0');
        pos++;
    }
    return pos, value;
}

fn check(data: const u8[:], offset: i64) {
    var end = offset;
    var n = 0;
    var signed = -17;
    while end < data.len {
        let b = data[end];
        if b < 48 || b > 57 { break; }
        n = n * 10 + b - 48;
        signed = signed * 10 + b - 48;
        end++;
    }
    let stop, value = parse(data, offset, -17);
    assert(stop == end && value == signed);
    let last, result = bounded(data, offset, 0);
    if end > 4 { assert(last == 4 && result == -1); }
    else { assert(last == end && result == n); }
}

fn main() {
    var bytes: u8[>..] = [];
    for n in 10 {
        bytes.resize(n, '7');
        check(bytes, 0);
        if n > 0 { check(bytes, 1); }
        for i in n {
            for x in 256 {
                bytes[i] = x as u8;
                check(bytes, 0);
                check(bytes, 1);
            }
            bytes[i] = '7';
        }
    }
    print("ok");
}
