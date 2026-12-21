import std;
fn main() {
    var x: u64 = 12345;
    var total: u64 = 0;
    for i in 1000000 {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        var buf: u8[..80] = [];
        let radix = 1 << (1 + i % 5);
        format_uint(buf, x, radix, 0, '0');
        for c in buf { total += c; }
    }
    print(total);
}
