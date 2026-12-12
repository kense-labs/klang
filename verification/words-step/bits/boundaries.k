// Append to the scanner extracted from bits.k as shown in README.md.
fn main() {
    var checks = 0;
    for pattern in 256 {
        for len in 97 {
            var data: u8[>..] = [];
            var expected: u32[>..] = [];
            for i in len {
                // Shift the bit pattern for each lane so that lane exchanges
                // and errors at the 32-byte boundary are observable.
                let bit = (i + i / 8) % 8;
                if ((pattern >> bit) & 1) == 1 {
                    data.push(' ');
                    expected.push(i as u32);
                } else {
                    data.push(('a' + (i + pattern) % 26) as u8);
                }
            }
            scan(data[..], expected[..]);
            checks++;
        }
    }
    print(checks);
}
