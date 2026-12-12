// Append to the instrumented benchmark as shown in README.md.
fn check_text(actual: const u8[:], ends: const u32[:]) {
    let vocab = N / 10 + 16;
    var r: u64 = 12345;
    var dict: u8[..MAXW][>..] = [];
    for i in vocab {
        var w: u8[..MAXW] = [];
        r = xs_next(r);
        let n = 3 + xs_mod(r, 12);
        for j in n {
            r = xs_next(r);
            w.push(('a' + xs_mod(r, 26)) as! u8);
        }
        dict.push(w);
    }
    assert(ends.len == N);
    var cursor = 0;
    for i in N {
        r = xs_next(r);
        let a = xs_mod(r, vocab);
        let k = (a * a) / vocab;
        for byte in dict[k] {
            assert(cursor < actual.len && actual[cursor] == byte);
            cursor++;
        }
        assert(cursor < actual.len && actual[cursor] == ' ');
        assert(ends[i] == cursor);
        cursor++;
    }
    assert(cursor == actual.len);
}
