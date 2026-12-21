import selfhost from "../../src/k";

fn main() {
    var cases = 0;
    for tool in 6 {
        var packed: u8[>..] = [];
        packed.append(if tool == 1 { "clang" } else if tool == 2 { "msvc" } else if tool == 3 { "cc" } else { "gcc" });
        packed.push(0);
        packed.append(if tool == 2 { "msvc" } else { "cc" });
        for i in 7 { packed.push(0); }
        if tool == 4 { packed.append("Apple clang version 21\n"); }
        if tool != 5 { packed.append("Copyright (C) Free Software Foundation, Inc."); }
        packed.push(0);
        var tc = ShTc {};
        bd_tc_unpack(packed[..], tc);
        for level in 4 {
            for flags in 256 {
                var opts = ShBuildOpts {};
                opts.debug = (flags & 1) != 0;
                opts.lto = (flags & 2) != 0;
                opts.wasi = (flags & 4) != 0;
                opts.native_cpu = (flags & 8) != 0;
                opts.coverage = (flags & 16) != 0;
                opts.shared = (flags & 32) != 0;
                opts.instrument_runtime = (flags & 64) != 0;
                opts.opt_level = level;
                let mask = bd_flags_mask(opts, (flags & 128) != 0, tc, packed[..]);
                assert((mask & 255) == flags);
                let style = bd_tc_style(tc, packed[..]);
                let name = bd_tc_name(tc, packed[..]);
                var args: u8[>..] = [];
                var baseline: u8[>..] = [];
                sh_build_cflags(style, name, level, mask, 0, args);
                sh_build_cflags(style, name, level, flags, 0, baseline);
                let expected = tool == 0 && level == 3 && (flags & 21) == 0;
                var pos = 0;
                var first = 0;
                var count = 0;
                for i in args.len {
                    if args[i] != 0 { continue; }
                    if args[first..i] == "--param=vect-max-version-for-alias-checks=64" {
                        count++;
                    } else {
                        let end = pos + (i + 1 - first);
                        assert(baseline[pos..end] == args[first..i + 1]);
                        pos = end;
                    }
                    first = i + 1;
                }
                assert(first == args.len && pos == baseline.len);
                assert(count == (if expected { 1 } else { 0 }));
                cases++;
            }
        }
    }
    print(cases);
}
