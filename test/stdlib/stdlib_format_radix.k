// runtime-debug: compare integer rendering with independent division in every radix.
import std;

fn check_digits(x: u64, base: i64, width: i64, padc: u8 = '_') {
    var buf: u8[..80] = [];
    format_uint(buf, x, base, width, padc);
    var n = buf.len;
    var v = x;
    let b = base as u64;
    loop {
        assert(n > 0);
        n--;
        let d = (v % b) as i64;
        assert(buf[n] == "0123456789abcdefghijklmnopqrstuvwxyz"[d]);
        v /= b;
        if v == 0 { break; }
    }
    assert(buf.len == max(width, buf.len - n));
    for i in n { assert(buf[i] == padc); }
}

fn main() {
    for i in 35 {
        let base = i + 2;
        check_digits(0, base, 0);
        check_digits(0, base, 7);
        check_digits(18446744073709551615, base, 70);
        for j in 64 {
            let v: u64 = 1 << j;
            check_digits(v - 1, base, -1);
            check_digits(v, base, 3);
            check_digits(v + 1, base, 37);
        }
    }
    // The top digit can be partial (octal and base 32).
    for j in 5 {
        let bits = j + 1;
        let radix = 1 << bits;
        let limit = 1 + 63 / bits;
        for width in 0..(limit + 2) {
            check_digits(0, radix, width, '0');
            check_digits(1, radix, width, '0');
            check_digits(0xabc, radix, width, '0');
            check_digits(0x8000000000000000, radix, width, '0');
            check_digits(0xabc, radix, width, ' ');
        }
    }
    // Eight digits still fit in the short path. Check the first
    // longer value, the last partial word and all possible top bits.
    for bits in [1, 2, 3, 5] {
        let radix = 1 << bits;
        let width = 1 + 63 / bits;
        for length in [8, 9, width - 1, width] {
            let first: u64 = 1 << ((length - 1) * bits);
            for low in 256 {
                check_digits(first | (low as u64), radix, 0);
                check_digits(low as u64, radix, length, '0');
                check_digits(first - 1 - ((low as u64) & (first - 1)), radix, length, ' ');
            }
        }
    }
    // Cross chunk boundaries with a nonzero prefix and no spare capacity.
    var exact: u8[..65] = [];
    exact.push(':');
    format_uint(exact, 18446744073709551615, 2, 0, '0');
    assert(exact.len == 65 && exact[0] == ':');
    for i in 64 { assert(exact[i + 1] == '1'); }
    var text: u8[>..] = [];
    format_uint(text, 4294967296, 16, 0, '_');
    format_uint(text, 65537, 2, 0, '_');
    format_uint(text, 0, 4, 2, '_');
    assert(text[..] == "10000000010000000000000001_0");
    for i in 256 { check_digits((256 + i) as u64, 2, 12); }
    // Exercise all 256 pairs at each byte position, including internal
    // zeroes, an odd leading digit and folded zero padding.
    for lane in 8 {
        for byte in 256 {
            let x = (byte as u64) << (8 * lane);
            check_digits(x, 2, 64, '0');
            check_digits(x, 2, 49, '0');
            check_digits(x | (1 as u64 << 48), 2, 0);
            check_digits(x, 16, 16, '0');
            check_digits(x, 16, 15, '0');
            check_digits(x | 0x100, 16, 0);
        }
    }
    var odd: u8[..16] = [];
    odd.push(':');
    format_uint(odd, 0xace, 16, 15, '0');
    assert(odd[..] == ":000000000000ace");
    // Check every hex digit in order and a trimmed first nibble, appended
    // consecutively to an exactly sized buffer.
    var hex: u8[..31] = [];
    format_uint(hex, 0xfedcba9876543210, 16, 0, ' ');
    format_uint(hex, 0x123456789abcdef, 16, 0, ' ');
    assert(hex[..] == "fedcba9876543210123456789abcdef");
    var buf: u8[>..] = [];
    format_int(buf, -9223372036854775807 - 1, 16, 20, '0');
    format_int(buf, -5, 2, 5, '0');
    assert(buf[..] == "-0008000000000000000-0101");
}
