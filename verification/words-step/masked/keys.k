// Append to the extracted mask builder and word reader shown in README.md.
    var checks = 0;
    for len in 3..15 {
        for prefix in 16 {
            for fill in 256 {
                var text: u8[>..] = [];
                for i in prefix { text.push(' '); }
                for i in len { text.push(((fill + i) % 256) as u8); }
                text.push(' ');
                for i in 16 { text.push(fill as u8); }
                let a, b = read_key(text[..], prefix, prefix + len);
                assert((b >> 56) == len as u64);
                for i in 15 {
                    let part = if i < 8 { a } else { b };
                    let byte = (part >> (8 * (i % 8))) & 255;
                    let expected = if i < len { text[prefix + i] } else { 0 as u8 };
                    assert(byte == expected);
                }
                checks++;
            }
        }
    }
    print(checks);
}
