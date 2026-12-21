import std;

fn check(text: u8[:]) {
    var copies: u8[][>..] = [];
    var views: const u8[:][>..] = [];
    each_split(text, ' ') { if it.len > 0 { views.push(it); } };
    // Independent scanner that skips runs of separators.
    var i = 0;
    while i < text.len {
        if text[i] == ' ' {
            i++;
        } else {
            let start = i;
            while i < text.len && text[i] != ' ' { i++; }
            copies.push(text[start..i]);
        }
    }
    assert(copies.len == views.len);
    var a = 0;
    var b = 0;
    for pass in 4 {
        for w, j in copies {
            assert(w.len > 0 && w[..] == views[j][..]);
            a += w.len + w[0] + w[w.len - 1];
        }
        for w in views { b += w.len + w[0] + w[w.len - 1]; }
        assert(a == b);
    }
}

fn main() {
    var count = 0;
    var cases = 1;
    let alphabet: u8[3] = [32, 0, 255];
    for len in 10 {
        for code in cases {
            var n = code;
            var text: u8[>..] = [];
            for k in len {
                text.push(alphabet[n % 3]);
                n /= 3;
            }
            check(text[..]);
            count++;
        }
        cases *= 3;
    }
    print(count);
}
