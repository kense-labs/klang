// Stage-1 self-hosted K implementation of C compiler / linker flag and argv
// assembly for `k build`, `k run`, and native package builds (src/build.h).

import .strutil;

// Bit positions in `flags_mask`:
//   bit 0 (1):   debug
//   bit 1 (2):   lto
//   bit 2 (4):   wasi
//   bit 3 (8):   native_cpu
//   bit 4 (16):  coverage
//   bit 5 (32):  shared
//   bit 6 (64):  instrument_runtime
//   bit 7 (128): has_lld_link
//   bit 8 (256): confirmed GCC banner
//   bit 9 (512): confirmed Windows MSVC-ABI Clang target
//   bit 10 (1024): Cosmopolitan APE target (`--target ape`)
//
// `host_os`: 0 = darwin, 1 = linux, 2 = windows

fn sh_build_push_arg(out: u8[>..]&, s: const u8[:]) {
    out.append(s);
    out.push(0);
}

fn sh_build_push_prefixed(out: u8[>..]&, prefix: const u8[:], val: const u8[:]) {
    out.append(prefix);
    out.append(val);
    out.push(0);
}

fn sh_build_cflags(
    style:          const u8[:],
    name:           const u8[:],
    opt_level:      i64,
    flags_mask:     i64,
    is_apple_arm64: i64,
    out:            u8[>..]&,
) {
    let debug = (flags_mask & 1) != 0;
    let lto = (flags_mask & 2) != 0;
    let wasi = (flags_mask & 4) != 0;
    let native_cpu = (flags_mask & 8) != 0;
    let coverage = (flags_mask & 16) != 0;
    let ape = (flags_mask & 1024) != 0;

    if sh_bytes_eq(style, "msvc") {
        sh_build_push_arg(out, "/nologo");
        if debug {
            sh_build_push_arg(out, "/Od");
            sh_build_push_arg(out, "/Zi");
        } else {
            sh_build_push_arg(out, "/O2");
            if opt_level >= 3 {
                sh_build_push_arg(out, "/Oi");
                sh_build_push_arg(out, "/Ot");
            }
            if lto && !wasi {
                sh_build_push_arg(out, "/GL");
            }
        }
        return;
    }

    if wasi {
        sh_build_push_arg(out, "--target=wasm32-wasip1");
    }
    if debug || coverage {
        sh_build_push_arg(out, "-O0");
        sh_build_push_arg(out, "-g");
    } else {
        if opt_level >= 3 {
            sh_build_push_arg(out, "-O3");
            // Match Clang/rustc non-trapping IEEE-754 semantics so GCC vectorizes
            // float-compare loops without relaxing rounding, NaN, Inf, or -0.0.
            if !wasi && !ape {
                sh_build_push_arg(out, "-fno-trapping-math");
            }
            // Permit more runtime disjointness checks for multi-row loops.
            if !wasi && !ape && (flags_mask & 256) != 0 {
                sh_build_push_arg(out, "--param=vect-max-version-for-alias-checks=64");
            }
        } else {
            sh_build_push_arg(out, "-O2");
        }
        // Match rustc/CMake dynamic UCRT on Windows MSVC-ABI Clang release builds.
        if !wasi && !ape && (flags_mask & 512) != 0 {
            sh_build_push_arg(out, "-fms-runtime-lib=dll");
        }
        if lto && !wasi && !ape {
            if sh_bytes_eq(name, "clang") && opt_level < 3 {
                sh_build_push_arg(out, "-flto=thin");
            } else {
                sh_build_push_arg(out, "-flto");
            }
        }
        if native_cpu && !wasi && !ape {
            if is_apple_arm64 != 0 {
                sh_build_push_arg(out, "-mcpu=native");
            } else {
                sh_build_push_arg(out, "-march=native");
            }
        }
    }
    if coverage && !wasi {
        sh_build_push_arg(out, "-fprofile-instr-generate");
        sh_build_push_arg(out, "-fcoverage-mapping");
        sh_build_push_arg(out, "-DK_COVERAGE_BUILD=1");
    }
}

fn sh_build_system_libs(style: const u8[:], wasi: i64, host_os: i64, out: u8[>..]&) {
    if wasi == 1 {
        sh_build_push_arg(out, "-lm");
        return;
    }
    if wasi == 2 {
        // Cosmopolitan APE (`cosmocc`): portable libc/pthreads/math bundled.
        sh_build_push_arg(out, "-lm");
        sh_build_push_arg(out, "-pthread");
        return;
    }
    if host_os == 2 { return; }
    if sh_bytes_eq(style, "msvc") { return; }
    sh_build_push_arg(out, "-lm");
    sh_build_push_arg(out, "-pthread");
    if host_os == 1 {
        sh_build_push_arg(out, "-ldl");
    }
}

fn sh_build_compile_argv(packed: const u8[:], out: u8[>..]&) {
    var cur = ShCursor {};
    let cc0, cc1 = sh_cur_str(packed, cur);
    let st0, st1 = sh_cur_str(packed, cur);
    let nm0, nm1 = sh_cur_str(packed, cur);
    let opt_level = sh_cur_i64(packed, cur);
    let flags_mask = sh_cur_i64(packed, cur);
    let is_apple_arm64 = sh_cur_i64(packed, cur);
    let src0, src1 = sh_cur_str(packed, cur);
    let obj0, obj1 = sh_cur_str(packed, cur);
    let dep0, dep1 = sh_cur_str(packed, cur);
    let extra_n = sh_cur_i64(packed, cur);

    let style = packed[st0..st1];
    let debug = (flags_mask & 1) != 0;

    sh_build_push_arg(out, packed[cc0..cc1]);
    sh_build_cflags(style, packed[nm0..nm1], opt_level, flags_mask, is_apple_arm64, out);
    for _ in 0..extra_n {
        let e0, e1 = sh_cur_str(packed, cur);
        sh_build_push_arg(out, packed[e0..e1]);
    }

    if sh_bytes_eq(style, "msvc") {
        sh_build_push_arg(out, "/c");
        if dep1 > dep0 {
            sh_build_push_arg(out, "/showIncludes");
        }
        sh_build_push_arg(out, packed[src0..src1]);
        sh_build_push_prefixed(out, "/Fo:", packed[obj0..obj1]);
        if debug {
            out.append("/Fd:");
            out.append(packed[obj0..obj1]);
            out.append(".pdb");
            out.push(0);
        }
    } else {
        sh_build_push_arg(out, "-c");
        if dep1 > dep0 {
            sh_build_push_arg(out, "-MMD");
            sh_build_push_arg(out, "-MF");
            sh_build_push_arg(out, packed[dep0..dep1]);
            sh_build_push_arg(out, "-MT");
            sh_build_push_arg(out, packed[obj0..obj1]);
        }
        sh_build_push_arg(out, packed[src0..src1]);
        sh_build_push_arg(out, "-o");
        sh_build_push_arg(out, packed[obj0..obj1]);
    }
}

fn sh_build_link_shared_argv(packed: const u8[:], out: u8[>..]&) {
    var cur = ShCursor {};
    let cc0, cc1 = sh_cur_str(packed, cur);
    let st0, st1 = sh_cur_str(packed, cur);
    let wasi = sh_cur_i64(packed, cur);
    let host_os = sh_cur_i64(packed, cur);
    let out0, out1 = sh_cur_str(packed, cur);
    let bd0, bd1 = sh_cur_str(packed, cur);
    let obj_n = sh_cur_i64(packed, cur);

    let style = packed[st0..st1];
    sh_build_push_arg(out, packed[cc0..cc1]);

    if sh_bytes_eq(style, "msvc") {
        sh_build_push_arg(out, "/nologo");
        sh_build_push_arg(out, "/LD");
        sh_build_push_prefixed(out, "/Fe:", packed[out0..out1]);
        out.append("/Fo:");
        out.append(packed[bd0..bd1]);
        out.push('\\');
        out.push(0);
        for _ in 0..obj_n {
            let o0, o1 = sh_cur_str(packed, cur);
            sh_build_push_arg(out, packed[o0..o1]);
        }
        let lib_n = sh_cur_i64(packed, cur);
        for _ in 0..lib_n {
            let l0, l1 = sh_cur_str(packed, cur);
            sh_build_push_arg(out, packed[l0..l1]);
        }
    } else {
        sh_build_push_arg(out, "-shared");
        for _ in 0..obj_n {
            let o0, o1 = sh_cur_str(packed, cur);
            sh_build_push_arg(out, packed[o0..o1]);
        }
        sh_build_push_arg(out, "-o");
        sh_build_push_arg(out, packed[out0..out1]);
        let lib_n = sh_cur_i64(packed, cur);
        for _ in 0..lib_n {
            let l0, l1 = sh_cur_str(packed, cur);
            sh_build_push_arg(out, packed[l0..l1]);
        }
        sh_build_system_libs(style, wasi, host_os, out);
    }
}

fn sh_build_link_argv(packed: const u8[:], out: u8[>..]&) {
    var cur = ShCursor {};
    let cc0, cc1 = sh_cur_str(packed, cur);
    let st0, st1 = sh_cur_str(packed, cur);
    let nm0, nm1 = sh_cur_str(packed, cur);
    let opt_level = sh_cur_i64(packed, cur);
    let flags_mask = sh_cur_i64(packed, cur);
    let host_os = sh_cur_i64(packed, cur);
    let is_apple_arm64 = sh_cur_i64(packed, cur);
    let src0, src1 = sh_cur_str(packed, cur);
    let exe0, exe1 = sh_cur_str(packed, cur);
    let stem0, stem1 = sh_cur_str(packed, cur);
    let bd0, bd1 = sh_cur_str(packed, cur);
    let nv0, nv1 = sh_cur_str(packed, cur);

    let style = packed[st0..st1];
    let debug = (flags_mask & 1) != 0;
    let lto = (flags_mask & 2) != 0;
    let wasi = (flags_mask & 4) != 0;
    let coverage = (flags_mask & 16) != 0;
    let shared = (flags_mask & 32) != 0;
    let inst_rt = (flags_mask & 64) != 0;
    let has_lld = (flags_mask & 128) != 0;

    sh_build_push_arg(out, packed[cc0..cc1]);
    sh_build_cflags(style, packed[nm0..nm1], opt_level, flags_mask, is_apple_arm64, out);

    let extra_n = sh_cur_i64(packed, cur);
    for _ in 0..extra_n {
        let e0, e1 = sh_cur_str(packed, cur);
        sh_build_push_arg(out, packed[e0..e1]);
    }
    let obj_n = sh_cur_i64(packed, cur);

    if sh_bytes_eq(style, "msvc") {
        if shared {
            sh_build_push_arg(out, "/LD");
        }
        sh_build_push_prefixed(out, "/Fe:", packed[exe0..exe1]);
        out.append("/Fo:");
        out.append(packed[bd0..bd1]);
        out.push('\\');
        out.push(0);
        if debug {
            out.append("/Fd:");
            out.append(packed[bd0..bd1]);
            out.push('\\');
            out.append(packed[stem0..stem1]);
            out.append(".pdb");
            out.push(0);
        }
        if src1 > src0 {
            sh_build_push_arg(out, packed[src0..src1]);
        }
        for _ in 0..obj_n {
            let o0, o1 = sh_cur_str(packed, cur);
            sh_build_push_arg(out, packed[o0..o1]);
        }
        let rsp_n = sh_cur_i64(packed, cur);
        for _ in 0..rsp_n {
            let r0, r1 = sh_cur_str(packed, cur);
            sh_build_push_prefixed(out, "@", packed[r0..r1]);
        }
        let has_ltcg = !debug && lto && !wasi;
        let has_nv = debug && (nv1 > nv0);
        if has_ltcg || debug {
            sh_build_push_arg(out, "/link");
            if debug {
                sh_build_push_arg(out, "/PDBALTPATH:%_PDB%");
            }
            if has_ltcg {
                sh_build_push_arg(out, "/LTCG");
            }
            if has_nv {
                sh_build_push_prefixed(out, "/NATVIS:", packed[nv0..nv1]);
            }
        }
    } else {
        if shared {
            if host_os != 2 {
                sh_build_push_arg(out, "-fPIC");
            }
            sh_build_push_arg(out, "-shared");
        }
        if src1 > src0 {
            sh_build_push_arg(out, packed[src0..src1]);
        }
        for _ in 0..obj_n {
            let o0, o1 = sh_cur_str(packed, cur);
            sh_build_push_arg(out, packed[o0..o1]);
        }
        sh_build_push_arg(out, "-o");
        sh_build_push_arg(out, packed[exe0..exe1]);
        let rsp_n = sh_cur_i64(packed, cur);
        for _ in 0..rsp_n {
            let r0, r1 = sh_cur_str(packed, cur);
            sh_build_push_prefixed(out, "@", packed[r0..r1]);
        }
        let wasi_i: i64 = if wasi { 1 } else { 0 };
        sh_build_system_libs(style, wasi_i, host_os, out);
        // Clang <= 20 GCC-driver on Windows passes -defaultlib:libcmt even with
        // -fms-runtime-lib=dll; suppress static CRT defaults so link.exe resolves
        // dynamic UCRT from the object files' /DEFAULTLIB:msvcrt directive.
        if host_os == 2 && !wasi && !debug && !coverage && (flags_mask & 512) != 0 {
            sh_build_push_arg(out, "-Wl,/NODEFAULTLIB:libcmt");
            sh_build_push_arg(out, "-Wl,/NODEFAULTLIB:libucrt");
            sh_build_push_arg(out, "-Wl,/NODEFAULTLIB:libvcruntime");
        }
        // Windows link.exe cannot consume Clang LTO bitcode, and MinGW gcc
        // expects GNU ld rather than lld-link flags or ld.lld rsp escaping.
        let is_clang = sh_bytes_eq(packed[nm0..nm1], "clang");
        let clang_lto = lto && !debug && is_clang;
        if host_os == 2 && !wasi && is_clang && has_lld && (coverage || inst_rt || clang_lto) {
            sh_build_push_arg(out, "-fuse-ld=lld");
        }
        if host_os == 2 && is_clang && (coverage || inst_rt) && !wasi {
            sh_build_push_arg(out, "-Wl,/INCREMENTAL:NO");
        }
    }
}
