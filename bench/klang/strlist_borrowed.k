// Keep read-only views of the completed text. The source outlives all scans.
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
    // Split it into a list of views; the trailing separator yields
    // an empty part, which is not a word.
    var words: const u8[:][>..] = [];
    each_split(text, ' ') { if it.len > 0 { words.push(it); } };
    // Scan the list repeatedly: length and first/last character of each word.
    var total = 0;
    for p in PASSES {
        for w in words { total += w.len + w[0] + w[w.len - 1]; }
    }
    print(words.len);
    print(total);
}
