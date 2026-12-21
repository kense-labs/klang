// Exhaustive check of Windows MSVC-ABI Clang `-fms-runtime-lib=dll` selection
// in `src/k/build_driver.k:bd_flags_mask` and `src/k/build_flags.k:sh_build_cflags`
// across 10 toolchain profiles x 4 opt levels x 256 flag masks (10,240 cases),
// plus compile/link argv consistency.
import selfhost from "../../src/k";

fn count_flag(args: const u8[:], flag: const u8[:]) -> i64 {
    var pos = 0;
    var cnt = 0;
    for i in args.len {
        if args[i] != 0 { continue; }
        if args[pos..i] == flag { cnt++; }
        pos = i + 1;
    }
    assert(pos == args.len);
    cnt
}

fn main() {
    var cases = 0;
    for prof in 10 {
        var packed: u8[>..] = [];
        // name
        if prof == 0 || prof == 1 || prof == 2 || prof == 3 || prof == 4 || prof == 9 {
            packed.append("clang");
        } else if prof == 5 || prof == 6 {
            packed.append("gcc");
        } else if prof == 7 {
            packed.append("cl");
        } else {
            packed.append("cc");
        }
        packed.push(0);
        // style
        packed.append(if prof == 7 { "msvc" } else { "cc" });
        for _ in 7 { packed.push(0); }
        // banner
        if prof == 0 {
            packed.append("clang version 22.1.8\r\nTarget: x86_64-pc-windows-msvc\r\nThread model: posix\r\n");
        } else if prof == 1 {
            packed.append("clang version 21.1.0\nTarget: aarch64-pc-windows-msvc\n");
        } else if prof == 2 {
            packed.append("clang version 21.1.0\nTarget: x86_64-w64-windows-gnu\n");
        } else if prof == 3 {
            packed.append("Apple clang version 17.0.0\nTarget: arm64-apple-darwin25.0.0\n");
        } else if prof == 4 {
            packed.append("Ubuntu clang version 21.1.0\nTarget: aarch64-unknown-linux-gnu\n");
        } else if prof == 5 {
            packed.append("gcc (Ubuntu 15.2.0) 15.2.0\nCopyright (C) Free Software Foundation, Inc.\nTarget: x86_64-pc-windows-msvc\n");
        } else if prof == 6 {
            packed.append("Apple clang version 21\nTarget: x86_64-pc-windows-msvc\n");
        } else if prof == 7 {
            packed.append("Microsoft (R) C/C++ Optimizing Compiler\nTarget: x86_64-pc-windows-msvc\n");
        } else if prof == 8 {
            packed.append("clang version 22.1.8\nTarget: x86_64-pc-windows-msvc\n");
        } else {
            // Spoofed InstalledDir containing -windows-msvc, but Target is linux-gnu.
            packed.append("clang version 22.1.8\nTarget: x86_64-unknown-linux-gnu\nInstalledDir: /opt/x86_64-pc-windows-msvc/bin\n");
        }
        packed.push(0);

        var tc = ShTc {};
        bd_tc_unpack(packed[..], tc);
        let style = bd_tc_style(tc, packed[..]);
        let name = bd_tc_name(tc, packed[..]);
        let expect_bit9 = prof == 0 || prof == 1;
        let expect_bit8 = prof == 5;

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
                assert(((mask & 256) != 0) == expect_bit8);
                assert(((mask & 512) != 0) == expect_bit9);
                assert(!(((mask & 256) != 0) && ((mask & 512) != 0)));

                var args: u8[>..] = [];
                var base: u8[>..] = [];
                sh_build_cflags(style, name, level, mask, 0, args);
                sh_build_cflags(style, name, level, mask & 511, 0, base);

                let expect_dll = expect_bit9 && !opts.debug && !opts.coverage && !opts.wasi;
                let dll_cnt = count_flag(args[..], "-fms-runtime-lib=dll");
                assert(dll_cnt == (if expect_dll { 1 } else { 0 }));

                // Removing `-fms-runtime-lib=dll` from `args` must match `base` byte-for-byte.
                var pos = 0;
                var bpos = 0;
                for i in args.len {
                    if args[i] != 0 { continue; }
                    if args[pos..i] != "-fms-runtime-lib=dll" {
                        let span = i + 1 - pos;
                        assert(base[bpos..bpos + span] == args[pos..i + 1]);
                        bpos += span;
                    }
                    pos = i + 1;
                }
                assert(pos == args.len && bpos == base.len);

                // Verify compile_argv and link_argv agree on `-fms-runtime-lib=dll` (no CRT mismatch).
                if level == 3 && (flags == 0 || flags == 1 || flags == 2 || flags == 4 || flags == 10) {
                    var cpack: u8[>..] = [];
                    cpack.append("cc\0"); cpack.append(style); cpack.push(0); cpack.append(name); cpack.push(0);
                    cpack.append("3\0"); cpack.append(str(mask)[..]); cpack.push(0);
                    cpack.append("0\0a.c\0a.o\0\0"); cpack.append("0\0");
                    var cargs: u8[>..] = [];
                    sh_build_compile_argv(cpack[..], cargs);

                    var lpack: u8[>..] = [];
                    lpack.append("cc\0"); lpack.append(style); lpack.push(0); lpack.append(name); lpack.push(0);
                    lpack.append("3\0"); lpack.append(str(mask)[..]); lpack.push(0);
                    lpack.append("2\0"); lpack.append("0\0a.c\0a.exe\0a\0dir\0\0");
                    lpack.append("0\00\00\0");
                    var largs: u8[>..] = [];
                    sh_build_link_argv(lpack[..], largs);

                    assert(count_flag(cargs[..], "-fms-runtime-lib=dll") == dll_cnt);
                    assert(count_flag(largs[..], "-fms-runtime-lib=dll") == dll_cnt);
                }

                cases++;
            }
        }
    }
    print(cases);
}
