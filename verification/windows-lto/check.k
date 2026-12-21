import build_flags from "../../src/k";

fn main() {
    var cases = 0;
    for host in 3 {
        for tool in 3 {
            for setting in 512 {
                let mask = setting % 256;
                var packed: u8[>..] = [];
                packed.append("tool\0");
                packed.append(if tool == 0 { "msvc\0cl\0" } else if tool == 1 { "cc\0clang\0" } else { "cc\0gcc\0" });
                packed.append(if setting < 256 { "2\0" } else { "3\0" });
                packed.append(str(mask)[..]); packed.push(0);
                packed.append(str(host)[..]); packed.push(0);
                packed.append("0\0a.c\0a.exe\0a\0dir\0\0");
                for i in 3 { packed.append("0\0"); }
                var args: u8[>..] = [];
                sh_build_link_argv(packed[..], args);
                var count = 0;
                var incr = 0;
                var lto = false;
                var start = 0;
                for i in args.len {
                    if args[i] == 0 {
                        let arg = args[start..i];
                        if arg == "-fuse-ld=lld" { count++; }
                        if arg == "-Wl,/INCREMENTAL:NO" { incr++; }
                        if arg == "-flto" || arg == "-flto=thin" { lto = true; }
                        start = i + 1;
                    }
                }
                let native = host == 2 && tool != 0 && (mask & 4) == 0;
                let special = (mask & 80) != 0;
                let need = special || (tool == 1 && lto);
                assert(count == (if native && need && (mask & 128) != 0 { 1 } else { 0 }));
                assert(incr == (if native && special { 1 } else { 0 }));
                cases++;
            }
        }
    }
    print(cases);
}
