// Self-hosted `k doctor` status aggregator and text/JSON renderer, migrated
// from src/cli_doctor.h.

// Packed wire format:
//   num_checks
//   for each check: name, status, detail, hint (all NUL-terminated)
// Returns exit code: 0 if zero failures, 1 otherwise.
fn sh_render_doctor(out: u8[>..]&, compiler_version: const u8[:], as_json: bool, packed: const u8[:]) -> i64 {
    var cur = ShCursor { pos: 0 };
    let n = sh_cur_i64(packed, cur);
    let checks_start = cur.pos;

    var failures: i64 = 0;
    var warnings: i64 = 0;
    for _ in 0..n {
        let _, _ = sh_cur_str(packed, cur);
        let sa, sb = sh_cur_str(packed, cur);
        let _, _ = sh_cur_str(packed, cur);
        let _, _ = sh_cur_str(packed, cur);
        let st = packed[sa..sb];
        if sh_bytes_eq(st, "fail") {
            failures += 1;
        } else if sh_bytes_eq(st, "warn") {
            warnings += 1;
        }
    }

    cur.pos = checks_start;
    if as_json {
        out.push('{');
        sh_json_member_bool(out, false, "ok", failures == 0);
        sh_json_member_i64(out, true, "failures", failures);
        sh_json_member_i64(out, true, "warnings", warnings);
        sh_json_key(out, true, "checks");
        out.push('[');
        for i in 0..n {
            let na, nb = sh_cur_str(packed, cur);
            let sa, sb = sh_cur_str(packed, cur);
            let da, db = sh_cur_str(packed, cur);
            let ha, hb = sh_cur_str(packed, cur);
            if i > 0 { out.push(','); }
            out.push('{');
            sh_json_member_str(out, false, "name", packed[na..nb]);
            sh_json_member_str(out, true, "status", packed[sa..sb]);
            sh_json_member_str(out, true, "detail", packed[da..db]);
            if hb > ha {
                sh_json_member_str(out, true, "hint", packed[ha..hb]);
            }
            out.push('}');
        }
        out.append("]}\n");
    } else {
        out.append("K toolchain doctor (");
        out.append(compiler_version);
        out.append(")\n\n");
        for _ in 0..n {
            let na, nb = sh_cur_str(packed, cur);
            let sa, sb = sh_cur_str(packed, cur);
            let da, db = sh_cur_str(packed, cur);
            let ha, hb = sh_cur_str(packed, cur);
            out.append("  [");
            sh_append_pad_left(out, packed[sa..sb], 4);
            out.append("] ");
            sh_append_pad_right(out, packed[na..nb], 17);
            out.push(' ');
            out.append(packed[da..db]);
            out.push('\n');
            if hb > ha {
                out.append("         hint: ");
                out.append(packed[ha..hb]);
                out.push('\n');
            }
        }
        let passed = n - warnings - failures;
        out.append("\nSummary: ");
        sh_append_i64(out, passed);
        out.append(" passed, ");
        sh_append_i64(out, warnings);
        out.append(" warning(s), ");
        sh_append_i64(out, failures);
        out.append(" failure(s)\n");
    }
    if failures == 0 { return 0; }
    1
}

// Parses `k doctor` flags in pure K. Returns 1 on ok (HostOut: json\0cc\0stdlib\0lldb\0),
// 0 on error (error written to stderr).
fn sh_doctor_parse_args(args_nul: const u8[:], out: u8[>..]&) -> bool {
    var as_json = false;
    var cc:     u8[>..] = [];
    var stdlib: u8[>..] = [];
    var lldb:   u8[>..] = [];
    var pos:    i64     = 0;
    while pos < args_nul.len {
        let nul = sh_find_byte(args_nul, pos, 0);
        if nul < 0 { break; }
        let a = args_nul[pos..nul];
        pos = nul + 1;
        if sh_bytes_eq(a, "--json") {
            as_json = true;
        } else if sh_bytes_eq(a, "--cc") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 {
                cc.clear();
                cc.append(args_nul[pos..n2]);
                pos = n2 + 1;
            }
        } else if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 {
                stdlib.clear();
                stdlib.append(args_nul[pos..n2]);
                pos = n2 + 1;
            }
        } else if sh_bytes_eq(a, "--lldb-dap") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 {
                lldb.clear();
                lldb.append(args_nul[pos..n2]);
                pos = n2 + 1;
            }
        } else {
            var err: u8[>..] = "k doctor: unknown option ";
            err.append(a);
            err.append(" (see k help doctor)\n");
            write_stderr(err[..]);
            return false;
        }
    }
    out.push(if as_json { '1' } else { '0' }); out.push(0);
    out.append(cc[..]); out.push(0);
    out.append(stdlib[..]); out.push(0);
    out.append(lldb[..]); out.push(0);
    true
}

fn sh_doc_add_check(packed: u8[>..]&, cnt: i64&, name: const u8[:], status: const u8[:],
                    detail: const u8[:], hint: const u8[:]) {
    packed.append(name); packed.push(0);
    packed.append(status); packed.push(0);
    packed.append(detail); packed.push(0);
    packed.append(hint); packed.push(0);
    cnt += 1;
}

// Runs the full `k doctor` check suite and prints text or JSON report.
// `probe_nul` packs host-side probes:
//   as_json, exe, compiler_ver, runtime_ver, ext_desc, stdlib_arg, stdlib_dirs_count, stdlib_dirs...,
//   jitlib, cc_req, tools_ok(1=ok,0=err), tools_err, have_cc, cc_desc, cc_path,
//   cmake_ver, cmake_path, git_ver, git_path, builtins_csv, lldb_path, k_home.
fn sh_run_doctor(probe_nul: const u8[:]) -> i64 {
    var cur = ShCursor { pos: 0 };
    let as_json = sh_cur_i64(probe_nul, cur) != 0;
    let exa, exb = sh_cur_str(probe_nul, cur);
    let cva, cvb = sh_cur_str(probe_nul, cur);
    let rva, rvb = sh_cur_str(probe_nul, cur);
    let eda, edb = sh_cur_str(probe_nul, cur);
    let saa, sab = sh_cur_str(probe_nul, cur);
    let sd_cnt = sh_cur_i64(probe_nul, cur);
    var found_stdlib: u8[>..] = [];
    if sab > saa {
        var norm: u8[>..] = [];
        var raw:  u8[>..] = [];
        raw.append(probe_nul[saa..sab]);
        raw.push('/');
        fs_norm_path(raw[..], norm);
        if norm.len > 0 && norm[norm.len - 1] != '/' { norm.push('/'); }
        var stdk: u8[>..] = [];
        stdk.append(norm[..]);
        stdk.append("std.k");
        if file_exists(stdk[..]) { found_stdlib.append(norm[..]); }
        for _ in 0..sd_cnt { let _, _ = sh_cur_str(probe_nul, cur); }
    } else {
        for _ in 0..sd_cnt {
            let da, db = sh_cur_str(probe_nul, cur);
            if found_stdlib.len == 0 {
                var stdk: u8[>..] = [];
                stdk.append(probe_nul[da..db]);
                if stdk.len > 0 && stdk[stdk.len - 1] != '/' { stdk.push('/'); }
                stdk.append("std.k");
                if file_exists(stdk[..]) { found_stdlib.append(probe_nul[da..db]); }
            }
        }
    }
    let jla, jlb = sh_cur_str(probe_nul, cur);
    let cra, crb = sh_cur_str(probe_nul, cur);
    let tools_ok = sh_cur_i64(probe_nul, cur) != 0;
    let tea, teb = sh_cur_str(probe_nul, cur);
    let have_cc = sh_cur_i64(probe_nul, cur) != 0;
    let cda, cdb = sh_cur_str(probe_nul, cur);
    let cpa, cpb = sh_cur_str(probe_nul, cur);
    let cmva, cmvb = sh_cur_str(probe_nul, cur);
    let cmpa, cmpb = sh_cur_str(probe_nul, cur);
    let gva, gvb = sh_cur_str(probe_nul, cur);
    let gpa, gpb = sh_cur_str(probe_nul, cur);
    let bia, bib = sh_cur_str(probe_nul, cur);
    let lla, llb = sh_cur_str(probe_nul, cur);
    let kha, khb = sh_cur_str(probe_nul, cur);

    var items: u8[>..] = [];
    var cnt:   i64     = 0;

    // 1. compiler
    var cdet: u8[>..] = "k ";
    cdet.append(probe_nul[cva..cvb]);
    cdet.append(" (runtime ");
    cdet.append(probe_nul[rva..rvb]);
    cdet.append(", ");
    cdet.append(probe_nul[eda..edb]);
    cdet.append(") at ");
    cdet.append(probe_nul[exa..exb]);
    sh_doc_add_check(items, cnt, "compiler", "ok", cdet[..], "");

    // 2. stdlib
    if found_stdlib.len > 0 {
        sh_doc_add_check(items, cnt, "stdlib", "ok", found_stdlib[..], "");
    } else {
        sh_doc_add_check(items, cnt, "stdlib", "fail", "stdlib/std.k not found",
                         "set K_STDLIB or pass --stdlib <dir>");
    }

    // 3. jit_runtime
    var tcc_ok = false;
    if jlb > jla {
        var stddef: u8[>..] = [];
        stddef.append(probe_nul[jla..jlb]);
        stddef.append("/include/stddef.h");
        tcc_ok = file_exists(stddef[..]);
    }
    if tcc_ok {
        sh_doc_add_check(items, cnt, "jit_runtime", "ok", probe_nul[jla..jlb], "");
    } else {
        sh_doc_add_check(items, cnt, "jit_runtime", "fail", "tcclib/include/stddef.h not found",
                         "keep tcclib/ beside the k binary or set K_TCCLIB");
    }

    // 4. c_compiler, cmake, git
    if !tools_ok {
        sh_doc_add_check(items, cnt, "c_compiler", "fail", probe_nul[tea..teb],
                         "pass a valid --cc or check K_CC");
    } else {
        if have_cc {
            var d: u8[>..] = [];
            d.append(probe_nul[cda..cdb]);
            d.append(" (");
            d.append(probe_nul[cpa..cpb]);
            d.push(')');
            sh_doc_add_check(items, cnt, "c_compiler", "ok", d[..], "");
        } else if crb > cra {
            var d: u8[>..] = "requested C compiler not found: ";
            d.append(probe_nul[cra..crb]);
            sh_doc_add_check(items, cnt, "c_compiler", "fail", d[..],
                             "pass a valid --cc or check K_CC");
        } else {
            sh_doc_add_check(items, cnt, "c_compiler", "warn", "no C compiler found",
                             "install Xcode Command Line Tools (macOS), clang/gcc (Linux), or Visual Studio Build Tools (Windows)");
        }
        if cmpb > cmpa {
            var d: u8[>..] = [];
            d.append(probe_nul[cmva..cmvb]);
            d.append(" (");
            d.append(probe_nul[cmpa..cmpb]);
            d.push(')');
            sh_doc_add_check(items, cnt, "cmake", "ok", d[..], "");
        } else {
            sh_doc_add_check(items, cnt, "cmake", "warn", "cmake not found on PATH",
                             "install CMake 3.27+ to build CMake native packages");
        }
        if gpb > gpa {
            var d: u8[>..] = [];
            d.append(probe_nul[gva..gvb]);
            d.append(" (");
            d.append(probe_nul[gpa..gpb]);
            d.push(')');
            sh_doc_add_check(items, cnt, "git", "ok", d[..], "");
        } else {
            sh_doc_add_check(items, cnt, "git", "warn", "git not found on PATH",
                             "install git to fetch remote K packages");
        }
    }

    // 5. builtin_packages
    if bib > bia {
        sh_doc_add_check(items, cnt, "builtin_packages", "ok", probe_nul[bia..bib], "");
    } else {
        sh_doc_add_check(items, cnt, "builtin_packages", "ok",
                         "none (core-only build; native packages build on demand)", "");
    }

    // 6. wasi
    var wasi_env:   u8[>..] = [];
    var wasi_clang: u8[>..] = [];
    if env("WASI_SDK_PATH", wasi_env) && wasi_env.len > 0 {
        var cand: u8[>..] = [];
        cand.append(wasi_env[..]);
        cand.append(if fs_is_win() { "\\bin\\clang.exe" } else { "/bin/clang" });
        if file_exists(cand[..]) { wasi_clang.append(cand[..]); }
    }
    var wasmtime: u8[>..] = [];
    let _ = fs_find_on_path("wasmtime", wasmtime);
    if wasi_clang.len > 0 {
        var d: u8[>..] = "WASI SDK clang=";
        d.append(wasi_clang[..]);
        if wasmtime.len == 0 {
            d.append(" (wasmtime not on PATH)");
        } else {
            d.append(", wasmtime=");
            d.append(wasmtime[..]);
        }
        sh_doc_add_check(items, cnt, "wasi", "ok", d[..], "");
    } else {
        sh_doc_add_check(items, cnt, "wasi", "warn", "WASI_SDK_PATH not configured (optional)",
                         "set WASI_SDK_PATH to build wasm32-wasip1 modules");
    }

    // 6b. APE / Cosmopolitan toolchain (optional)
    var ape_cc:  u8[>..] = [];
    var ape_env: u8[>..] = [];
    if env("COSMOCC_PATH", ape_env) && ape_env.len > 0 {
        if is_dir(ape_env[..]) {
            var cand: u8[>..] = [];
            fs_join_path(ape_env[..], if fs_is_win() { "bin/cosmocc.exe" } else { "bin/cosmocc" }, cand);
            if file_exists(cand[..]) { ape_cc.append(cand[..]); }
        } else if file_exists(ape_env[..]) {
            ape_cc.append(ape_env[..]);
        }
    } else {
        let _ = fs_find_on_path("cosmocc", ape_cc);
    }
    if ape_cc.len > 0 {
        var d: u8[>..] = "cosmocc=";
        d.append(ape_cc[..]);
        sh_doc_add_check(items, cnt, "ape", "ok", d[..], "");
    } else {
        sh_doc_add_check(items, cnt, "ape", "warn", "COSMOCC_PATH not configured (optional)",
                         "set COSMOCC_PATH to build cross-OS APE executables (--target ape)");
    }

    // 7. debugger
    if llb > lla {
        var d: u8[>..] = "lldb-dap at ";
        d.append(probe_nul[lla..llb]);
        sh_doc_add_check(items, cnt, "debugger", "ok", d[..], "");
    } else {
        sh_doc_add_check(items, cnt, "debugger", "warn", "lldb-dap not found (optional)",
                         "install LLVM/Xcode for `k dap` debugging or set K_LLDB_DAP");
    }

    // 8. k_home
    var kh_norm: u8[>..] = [];
    fs_abs_path(probe_nul[kha..khb], kh_norm);
    if !fs_make_dirs(kh_norm[..]) {
        var d: u8[>..] = "cannot create ";
        d.append(kh_norm[..]);
        sh_doc_add_check(items, cnt, "k_home", "fail", d[..],
                         "set K_HOME to a writable directory");
    } else {
        let bytes = fs_dir_bytes(kh_norm[..]);
        var d: u8[>..] = [];
        d.append(kh_norm[..]);
        d.append(" (");
        sh_append_u64(d, bytes);
        d.append(" bytes)");
        sh_doc_add_check(items, cnt, "k_home", "ok", d[..], "");
    }

    var packed: u8[>..] = [];
    sh_append_i64(packed, cnt);
    packed.push(0);
    packed.append(items[..]);
    var rendered: u8[>..] = [];
    let code = sh_render_doctor(rendered, probe_nul[cva..cvb], as_json, packed[..]);
    write_stdout(rendered[..]);
    flush_stdout();
    code
}
