// Compare the changed scan step on every zero-, one- and two-byte prefix.
fn scan(input: u8[:], reuse: bool) -> i64, i64 {
    if input.len == 0 { return -1, 0; }
    let c = input[0];
    if c < '0' || c > '9' { return -2, 0; }
    var pos = 0;
    var value = 0;
    if reuse {
        value = c - '0';
        pos++;
    }
    while pos < input.len && input[pos] >= '0' && input[pos] <= '9' {
        value = value * 10 + (input[pos] - '0');
        pos++;
    }
    return value, pos;
}

fn check(input: u8[:]) {
    let v1, p1 = scan(input, false);
    let v2, p2 = scan(input, true);
    assert(v1 == v2 && p1 == p2 && p2 <= input.len);
}

fn main() {
    for i in 4 {
        let ch = if i == 0 { '+' } else if i == 1 { '-' } else if i == 2 { '*' } else { '/' };
        assert("+-*/"[i] == ch);
    }
    var buf: u8[2] = [0; 2];
    check(buf[..0]);
    for i in 256 {
        buf[0] = i as u8;
        check(buf[..1]);
        for j in 256 {
            buf[1] = j as u8;
            check(buf[..]);
        }
    }
    print(1 + 256 + 256 * 256);
}
