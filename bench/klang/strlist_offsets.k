import rng;
import std;

let N = 400000;                          // BENCH_N
let PASSES = 4;

fn main() {
    // One text buffer of space-separated random words.
    var text: u8[>..] = [];
    var r: u64 = 12345;
    for i in N {
        r = xs_next(r);
        let wl = 3 + xs_mod(r, 18);
        for j in wl {
            r = xs_next(r);
            text.push(('a' + xs_mod(r, 26)) as! u8);
        }
        text.push(' ');
    }
    var words: u32[>..] = [];
    var start = 0;
    for c, i in text {
        if c == ' ' {
            words.push(i as u32);
            start = i + 1;
        }
    }
    assert(start == text.len);
    var total = 0;
    for p in PASSES {
        var lo = 0;
        for hi in words {
            total += hi - lo + text[lo] + text[hi - 1];
            lo = hi + 1;
        }
    }
    print(words.len);
    print(total);
}
