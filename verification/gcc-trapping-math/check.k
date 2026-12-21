// Exhaustive check of `-fno-trapping-math` emission in `src/k/build_flags.k:sh_build_cflags`
// across 4 compiler styles/names, 4 opt levels, and 512 flag masks (8,192 total cases).
import build_flags from "../../src/k";

fn main() {
    var cases = 0;
    for tool in 4 {
        let style = if tool == 0 { "msvc" } else { "cc" };
        let name = if tool == 0 { "cl" } else if tool == 1 { "gcc" } else if tool == 2 { "clang" } else { "cc" };
        for level in 4 {
            for mask in 512 {
                var args: u8[>..] = [];
                sh_build_cflags(style, name, level, mask, 0, args);
                let debug = (mask & 1) != 0;
                let wasi = (mask & 4) != 0;
                let coverage = (mask & 16) != 0;
                let expected = tool != 0 && !debug && !coverage && !wasi && level >= 3;
                var pos = 0;
                var count = 0;
                var o3_pos = -1;
                var ntm_pos = -1;
                var idx = 0;
                for i in args.len {
                    if args[i] != 0 { continue; }
                    let tok = args[pos..i];
                    if tok == "-O3" { o3_pos = idx; }
                    if tok == "-fno-trapping-math" {
                        count++;
                        ntm_pos = idx;
                    }
                    pos = i + 1;
                    idx++;
                }
                assert(pos == args.len);
                assert(count == (if expected { 1 } else { 0 }));
                if expected {
                    assert(o3_pos >= 0 && ntm_pos == o3_pos + 1);
                }
                cases++;
            }
        }
    }
    print(cases);
}
