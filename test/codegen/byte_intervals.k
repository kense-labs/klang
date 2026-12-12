// Constant endpoints trigger the branch lowering. Dynamic endpoints
// independently check all 256 * (256 * 257 / 2) valid input triples.
fn in_digit(b: u8) -> bool {
    if b >= '0' && b <= '9' { return true; }
    return false;
}

fn outside_status(b: u8) -> bool {
    if b < '1' || b > '5' { return true; }
    return false;
}

var calls = 0;
fn next_byte() -> u8 {
    calls++;
    return if calls == 1 { 42 } else { 255 };
}

fn main() {
    var checked = 0;
    for x in 256 {
        let b = x as u8;
        assert(in_digit(b) == (x >= 48 && x <= 57));
        assert(outside_status(b) == (x < 49 || x > 53));
        if b >= 1 && b <= 254 { assert(x > 0 && x < 255); } else { assert(x == 0 || x == 255); }
        if b < 128 || b > 128 { assert(x != 128); } else { assert(x == 128); }
        if b >= 128 && b <= 127 { assert(false); }
        let other = (255 - x) as u8;
        if b >= 128 && other <= 127 { assert(x >= 128); } else { assert(x < 128); }
        for lo in 256 {
            let distance = b - (lo as u8);
            for hi in lo..256 {
                let span = (hi - lo) as u8;
                assert((distance <= span) == (x >= lo && x <= hi));
                assert((distance > span) == (x < lo || x > hi));
                checked++;
            }
        }
    }
    if next_byte() >= 42 && next_byte() <= 42 { assert(false); }
    assert(calls == 2);
    if next_byte() > 100 || next_byte() < 50 {} else { assert(false); }
    assert(calls == 3);
    assert(checked == 8421376);
    print(checked);
}
