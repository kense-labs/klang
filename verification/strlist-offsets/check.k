import std;

fn check(text: u8[:]) {
    var copied: u8[][>..] = [];
    each_split(text, ' ') { if it.len > 0 { copied.push(it); } };
    var ends: u32[>..] = [];
    for c, i in text {
        if c == ' ' { ends.push(i as u32); }
    }
    assert(ends.len == copied.len);
    var a = 0;
    var b = 0;
    for pass in 4 {
        var lo = 0;
        for w, k in copied {
            let hi = ends[k];
            assert(text[lo..hi] == w[..]);
            a += w.len + w[0] + w[w.len - 1];
            b += hi - lo + text[lo] + text[hi - 1];
            lo = hi + 1;
        }
        assert(lo == text.len && a == b);
    }
}

fn main() {
    check("");
    var count = 1;
    var cases = 1;
    for n in 1..4 {
        cases *= 18;
        for code in cases {
            var text: u8[>..] = [];
            var digits = code;
            for word in n {
                let len = 3 + digits % 18;
                digits /= 18;
                for j in len { text.push(('a' + (word * 7 + j) % 26) as u8); }
                text.push(' ');
            }
            check(text[..]);
            count++;
        }
    }
    print(count);
}
