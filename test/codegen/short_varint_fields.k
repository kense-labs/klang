// runtime-debug: exercise the two short ZigZag widths, adjacent fields,
// and the generic fallback[0]. The input expression must run exactly once.
struct Pair { first: varint, second: varint, marker: u8 }
var calls = 0;

fn counted(x: i64) -> i64 {
    calls++;
    return x;
}

fn check(value: i64, width: i64) {
    let before = calls;
    let p = Pair { first: counted(value), second: counted(-1), marker: 91 };
    assert(calls == before + 2);
    assert(p.first == value && p.second == -1 && p.marker == 91);
    let bytes = to_bytes([copy(p)]);
    assert(bytes.len == width + 3 && bytes[width + 1] == 1 && bytes[width + 2] == 91);
    let back, ok = from_bytes<Pair[>..]>(bytes);
    assert(ok && back.len == 1);
    for item in back { assert(item.first == value && item.second == -1 && item.marker == 91); }
}

fn main() {
    for i in 16384 {
        let value = i - 8192;
        check(value, if value >= -64 && value <= 63 { 1 } else { 2 });
    }
    check(-8193, 3);
    check(8192, 3);
    check(-9223372036854775807 - 1, 10);
    check(9223372036854775807, 10);
    print(calls);
}
