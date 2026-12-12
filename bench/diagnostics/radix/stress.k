import std;
fn main() {
    var x: u64 = 12345;
    for i in 350000 {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        let radix = 2 + i % 35;
        var buf: u8[..160] = [];
        format_uint(buf, x, radix, (i % 77) - 1, '_');
        buf.push('|');
        format_int(buf, x as! i64, radix, (i % 79) - 1, '0');
        print(buf);
    }
}
