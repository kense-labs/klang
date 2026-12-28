// Pure-K native build driver, runtime object cache, Apple executable cache,
// and native/CMake package builder (replaces src/build_cache.h, src/build.h, src/native.h).

import os;
import .strutil;
import .fsutil;
import .sha256;
import .toolchain;
import .build_flags;
import .native_tools;
import .packages;
import .program_load;

struct ShTc {
    name_o:   i64 = 0, name_l: i64 = 0,
    style_o:  i64 = 0, style_l: i64 = 0,
    cc_o:     i64 = 0, cc_l: i64 = 0,
    cxx_o:    i64 = 0, cxx_l: i64 = 0,
    ver_o:    i64 = 0, ver_l: i64 = 0,
    desc_o:   i64 = 0, desc_l: i64 = 0,
    id_o:     i64 = 0, id_l: i64 = 0,
    how_o:    i64 = 0, how_l: i64 = 0,
    banner_o: i64 = 0, banner_l: i64 = 0,
}

struct ShBuildOpts {
    debug:              bool = false,
    verbose:            bool = false,
    dryrun:             bool = false,
    standalone:         bool = false,
    shared:             bool = false,
    offline:            bool = false,
    wasi:               bool = false,
    ape:                bool = false,
    opt_level:          i64  = 2,
    lto:                bool = false,
    native_cpu:         bool = false,
    coverage:           bool = false,
    instrument_runtime: bool = false,
    split_c:            i64  = 1,
    jobs:               i64  = 0,
}

fn bd_tc_unpack(packed: const u8[:], tc: ShTc&) {
    var cur = ShCursor { pos: 0 };
    var a: i64 = 0; var b: i64 = 0;
    a, b = sh_cur_str(packed, cur); tc.name_o = a; tc.name_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.style_o = a; tc.style_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.cc_o = a; tc.cc_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.cxx_o = a; tc.cxx_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.ver_o = a; tc.ver_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.desc_o = a; tc.desc_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.id_o = a; tc.id_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.how_o = a; tc.how_l = b - a;
    a, b = sh_cur_str(packed, cur); tc.banner_o = a; tc.banner_l = b - a;
}

fn bd_tc_name(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.name_o..(tc.name_o + tc.name_l)] }
fn bd_tc_style(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.style_o..(tc.style_o + tc.style_l)] }
fn bd_tc_cc(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.cc_o..(tc.cc_o + tc.cc_l)] }
fn bd_tc_cxx(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.cxx_o..(tc.cxx_o + tc.cxx_l)] }
fn bd_tc_ver(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.ver_o..(tc.ver_o + tc.ver_l)] }
fn bd_tc_desc(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.desc_o..(tc.desc_o + tc.desc_l)] }
fn bd_tc_id(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.id_o..(tc.id_o + tc.id_l)] }
fn bd_tc_banner(tc: ShTc, s: const u8[:]) -> const u8[:] { s[tc.banner_o..(tc.banner_o + tc.banner_l)] }

fn bd_sha256_file(path: const u8[:], out: u8[>..]&) -> bool {
    let id = os_reader::open(path);
    if id == 0 { return false; }
    defer os_reader::close(id);
    var st = ShSha256State {};
    var chunk: u8[>..] = [];
    while true {
        chunk.clear();
        let n = os_reader::read(id, chunk, 65536);
        if n < 0 { return false; }
        if n == 0 { break; }
        sh_sha256_add(st, chunk[..]);
    }
    sh_sha256_finish(st, out);
    true
}

fn bd_path_identity(path: const u8[:], include_ctime: bool, out: u8[>..]&) {
    klang_sh_host_path_identity(path, if include_ctime { 1 } else { 0 });
    fs_read_host_reply(out);
}

fn bd_write_msg(msgs_to_stderr: bool, s: const u8[:]) {
    if msgs_to_stderr { write_stderr(s); }
    else { write_stdout(s); }
}

fn bd_flush_msg(msgs_to_stderr: bool) {
    if msgs_to_stderr { flush_stderr(); }
    else { flush_stdout(); }
}

fn sh_runtime_file_get(name: const u8[:], out: u8[>..]&) -> bool {
    if klang_sh_host_runtime_file(name) == 0 { return false; }
    fs_read_host_reply(out);
    true
}

fn sh_runtime_version(out: u8[>..]&) {
    let names = "runtime.h\0runtime_impl.h\0runtime_threads.h\0runtime_ext.h\0runtime_os.h\0klang.h\0jit_c.h\0runtime_tasks.h\0";
    var h:   u64     = 14695981039346656037;
    var pos: i64     = 0;
    var buf: u8[>..] = [];
    while pos < names.len {
        let end = sh_find_byte(names, pos, 0);
        if end < 0 { break; }
        buf.clear();
        if sh_runtime_file_get(names[pos..end], buf) {
            for i in 0..buf.len { h = (h ^ buf[i]) * 1099511628211; }
        }
        pos = end + 1;
    }
    let hex = "0123456789abcdef";
    let v = h >> 16;
    var sh: u32 = 44;
    for _ in 0..12 {
        out.push(hex[((v >> sh) & 15) as i64]);
        if sh >= 4 { sh -= 4; }
    }
}

fn sh_runtime_sections(names_nul: const u8[:], emit_lines: bool, out: u8[>..]&) {
    var rt_dir: u8[>..] = [];
    if emit_lines {
        if env("K_INSTRUMENT_RUNTIME_DIR", rt_dir) && rt_dir.len > 0 {
            for i in 0..rt_dir.len { if rt_dir[i] == '\\' { rt_dir[i] = '/'; } }
            while rt_dir.len > 0 && rt_dir[rt_dir.len - 1] == '/' { rt_dir.pop(); }
        } else {
            rt_dir.clear();
        }
    }
    var pos: i64 = 0;
    while pos < names_nul.len {
        let end = sh_find_byte(names_nul, pos, 0);
        if end < 0 { break; }
        let name = names_nul[pos..end];
        pos = end + 1;
        var text: u8[>..] = [];
        if sh_runtime_file_get(name, text) {
            out.append("/* ==== ");
            out.append(name);
            out.append(" ==== */\n");
            if rt_dir.len > 0 {
                out.append("#include \"");
                out.append(rt_dir[..]);
                out.push('/');
                out.append(name);
                out.append("\"\n");
            } else {
                out.append(text[..]);
                out.push('\n');
            }
        }
    }
}

fn sh_runtime_object_source(out: u8[>..]&) {
    var rt_env: u8[>..] = [];
    let emit_lines = env("K_INSTRUMENT_RUNTIME_DIR", rt_env) && rt_env.len > 0;
    var ver: u8[>..] = [];
    sh_runtime_version(ver);
    out.append("/* The K runtime, written by `k --emit-runtime`. Do not edit.\n");
    out.append("   Compile it once, with the C compiler and flags of the programs it is\n");
    out.append("   for, and link the object with every program `k -o` writes (all\n");
    out.append("   but --standalone ones). It needs no -D: a program hands the runtime\n");
    out.append("   its configuration as it starts. A program from another version of\n");
    out.append("   the compiler fails to link against it, missing k_rt_start_<version>. */\n\n");
    out.append("#define K_SEPARATE_RUNTIME 1\n#define K_RUNTIME_OBJECT 1\n");
    out.append("#define K_NEED_THREADS 1\n#define K_RUNTIME_VERSION ");
    out.append(ver[..]);
    out.append("\n\n");
    sh_runtime_sections("runtime.h\0runtime_impl.h\0runtime_threads.h\0runtime_ext.h\0runtime_os.h\0",
                        emit_lines, out);
}

fn sh_klang_header(out: u8[>..]&) {
    let _ = sh_runtime_file_get("klang.h", out);
}

fn sh_program_build_dir(rootfile: const u8[:], out: u8[>..]&) {
    var abs: u8[>..] = [];
    fs_abs_path(rootfile, abs);
    if fs_is_win() {
        for i in 0..abs.len { abs[i] = sh_to_lower(abs[i]); }
    }
    fs_klang_home(out);
    out.append("/build/prog/");
    out.append(fs_path_stem(rootfile));
    out.push('-');
    fs_fnv1a_hex8(abs[..], out);
}

fn sh_build_cache_lock_path(out: u8[>..]&, err: u8[>..]&) -> bool {
    var kh: u8[>..] = [];
    fs_klang_home(kh);
    var home: u8[>..] = [];
    fs_abs_path(kh[..], home);
    if !fs_make_dirs(home[..]) {
        err.append("cannot create ");
        if fs_is_win() {
            for i in home.len {
                if home[i] == '/' { home[i] = '\\'; }
            }
        }
        err.append(home[..]);
        return false;
    }
    out.append(home[..]);
    if out.len > 0 && out[out.len - 1] != '/' { out.push('/'); }
    out.append("build-cache.lock");
    true
}

fn bd_banner_is_win_msvc(banner: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < banner.len {
        var end = sh_find_byte(banner, pos, '\n');
        if end < 0 { end = banner.len; }
        var trim = end;
        while trim > pos && (banner[trim - 1] == '\r' || banner[trim - 1] == ' ') { trim--; }
        let line = banner[pos..trim];
        if sh_starts_with(line, "Target: ") && sh_ends_with(line, "-windows-msvc") {
            return true;
        }
        pos = end + 1;
    }
    false
}

fn bd_flags_mask(opts: ShBuildOpts, has_lld_link: bool, tc: ShTc, tc_str: const u8[:]) -> i64 {
    var m: i64 = 0;
    if opts.debug { m |= 1; }
    if opts.lto { m |= 2; }
    if opts.wasi { m |= 4; }
    if opts.ape { m |= 1024; }
    if opts.native_cpu { m |= 8; }
    if opts.coverage { m |= 16; }
    if opts.shared { m |= 32; }
    if opts.instrument_runtime { m |= 64; }
    if has_lld_link { m |= 128; }
    // A driver named gcc can be Clang. Check the captured version banner too.
    if bd_tc_name(tc, tc_str) == "gcc" && bd_tc_style(tc, tc_str) == "cc" {
        let banner = bd_tc_banner(tc, tc_str);
        if sh_contains(banner, "Free Software Foundation") {
            var kind: u8[>..] = [];
            sh_tc_driver_kind_from_banner(banner, kind);
            if kind[..] == "gcc" { m |= 256; }
        }
    }
    // Windows MSVC-ABI Clang defaults to static libcmt; match rustc/CMake dynamic UCRT.
    if bd_tc_name(tc, tc_str) == "clang" && bd_tc_style(tc, tc_str) == "cc" {
        let banner = bd_tc_banner(tc, tc_str);
        if bd_banner_is_win_msvc(banner) {
            var kind: u8[>..] = [];
            sh_tc_driver_kind_from_banner(banner, kind);
            if kind[..] == "clang" { m |= 512; }
        }
    }
    m
}

fn bd_cflags(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, out_nul: u8[>..]&) {
    sh_build_cflags(bd_tc_style(tc, tc_str), bd_tc_name(tc, tc_str),
                    opts.opt_level, bd_flags_mask(opts, false, tc, tc_str), fs_is_apple_arm64(), out_nul);
}

fn bd_system_libs(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, out_nul: u8[>..]&) {
    let tgt_mode: i64 = if opts.wasi { 1 } else if opts.ape { 2 } else { 0 };
    sh_build_system_libs(bd_tc_style(tc, tc_str), tgt_mode,
                         fs_host_os_id(), out_nul);
}

fn bd_lib_flag(style: const u8[:], lib: const u8[:], out: u8[>..]&) {
    if sh_bytes_eq(style, "msvc") {
        out.append(lib);
        out.append(".lib");
    } else {
        out.append("-l");
        out.append(lib);
    }
}

fn bd_nul_count(nul: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var pos: i64 = 0;
    while pos < nul.len {
        let e = sh_find_byte(nul, pos, 0);
        if e < 0 { break; }
        cnt += 1;
        pos = e + 1;
    }
    cnt
}

fn bd_run(opts: ShBuildOpts, msgs_to_stderr: bool, argv_nul: const u8[:],
          what: const u8[:], logfile: const u8[:], track_progress: bool) -> bool {
    if opts.dryrun || opts.verbose {
        var cmd: u8[>..] = [];
        fs_cmd_line_text(argv_nul, cmd);
        cmd.push('\n');
        bd_write_msg(msgs_to_stderr, cmd[..]);
    }
    if opts.dryrun { return true; }
    bd_flush_msg(msgs_to_stderr);
    if track_progress { klang_sh_host_progress_step_begin(what, 0); }
    var output: u8[>..] = [];
    let code, started = fs_run_proc_progress(argv_nul, opts.verbose, output);
    if track_progress { klang_sh_host_progress_step_end(); }
    if logfile.len > 0 { let _ = fs_write_making_dirs(logfile, output[..]); }
    if started && code == 0 { return true; }
    var msg: u8[>..] = [];
    msg.append(what);
    msg.append(" failed");
    if started {
        msg.append(" (exit ");
        sh_append_i64(msg, code);
        msg.push(')');
    }
    msg.append(":\n    ");
    fs_cmd_line_text(argv_nul, msg);
    msg.push('\n');
    if !opts.verbose { msg.append(output[..]); }
    if logfile.len > 0 {
        if msg.len == 0 || msg[msg.len - 1] != '\n' { msg.push('\n'); }
        msg.append("(the output is in ");
        msg.append(logfile);
        msg.push(')');
    }
    klang_sh_host_progress_print(msg[..]);
    false
}

fn bd_compile_object(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, msgs_to_stderr: bool,
                     src:     const u8[:], obj: const u8[:], what: const u8[:],
                     logfile: const u8[:], extra_nul: const u8[:],
                     track_progress: bool, depfile: const u8[:]) -> bool {
    var packed: u8[>..] = [];
    packed.append(bd_tc_cc(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_style(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_name(tc, tc_str)); packed.push(0);
    sh_append_i64(packed, opts.opt_level); packed.push(0);
    sh_append_i64(packed, bd_flags_mask(opts, false, tc, tc_str)); packed.push(0);
    sh_append_i64(packed, fs_is_apple_arm64()); packed.push(0);
    packed.append(src); packed.push(0);
    packed.append(obj); packed.push(0);
    packed.append(depfile); packed.push(0);
    sh_append_i64(packed, bd_nul_count(extra_nul)); packed.push(0);
    packed.append(extra_nul);
    var argv: u8[>..] = [];
    sh_build_compile_argv(packed[..], argv);
    bd_run(opts, msgs_to_stderr, argv[..], what, logfile, track_progress)
}

fn bd_link_shared(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, msgs_to_stderr: bool,
                  objs_nul: const u8[:], libs_nul: const u8[:], out_path: const u8[:],
                  builddir: const u8[:], logfile: const u8[:], what: const u8[:]) -> bool {
    var packed: u8[>..] = [];
    packed.append(bd_tc_cc(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_style(tc, tc_str)); packed.push(0);
    sh_append_i64(packed, if opts.wasi { 1 } else { 0 }); packed.push(0);
    sh_append_i64(packed, fs_host_os_id()); packed.push(0);
    packed.append(out_path); packed.push(0);
    packed.append(builddir); packed.push(0);
    sh_append_i64(packed, bd_nul_count(objs_nul)); packed.push(0);
    packed.append(objs_nul);
    sh_append_i64(packed, bd_nul_count(libs_nul)); packed.push(0);
    packed.append(libs_nul);
    var argv: u8[>..] = [];
    sh_build_link_shared_argv(packed[..], argv);
    bd_run(opts, msgs_to_stderr, argv[..], what, logfile, true)
}

fn bd_link(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, msgs_to_stderr: bool,
           src: const u8[:], objs_nul: const u8[:], rsps_nul: const u8[:],
           exe: const u8[:], builddir: const u8[:], logfile: const u8[:],
           extra_nul: const u8[:], natvis_path: const u8[:]) -> bool {
    var has_lld = false;
    let is_clang = sh_bytes_eq(bd_tc_name(tc, tc_str), "clang");
    let clang_lto = opts.lto && !opts.debug && is_clang;
    if fs_is_win() && is_clang && (opts.coverage || opts.instrument_runtime || clang_lto) &&
       !opts.wasi && !sh_bytes_eq(bd_tc_style(tc, tc_str), "msvc") {
        var lp: u8[>..] = [];
        has_lld = fs_find_on_path("lld-link", lp);
    }
    var packed: u8[>..] = [];
    packed.append(bd_tc_cc(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_style(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_name(tc, tc_str)); packed.push(0);
    sh_append_i64(packed, opts.opt_level); packed.push(0);
    sh_append_i64(packed, bd_flags_mask(opts, has_lld, tc, tc_str)); packed.push(0);
    sh_append_i64(packed, fs_host_os_id()); packed.push(0);
    sh_append_i64(packed, fs_is_apple_arm64()); packed.push(0);
    packed.append(src); packed.push(0);
    packed.append(exe); packed.push(0);
    packed.append(fs_path_stem(exe)); packed.push(0);
    packed.append(builddir); packed.push(0);
    packed.append(natvis_path); packed.push(0);
    sh_append_i64(packed, bd_nul_count(extra_nul)); packed.push(0);
    packed.append(extra_nul);
    sh_append_i64(packed, bd_nul_count(objs_nul)); packed.push(0);
    packed.append(objs_nul);
    sh_append_i64(packed, bd_nul_count(rsps_nul)); packed.push(0);
    packed.append(rsps_nul);
    var argv: u8[>..] = [];
    sh_build_link_argv(packed[..], argv);
    var what: u8[>..] = "building ";
    what.append(exe);
    bd_run(opts, msgs_to_stderr, argv[..], what[..], logfile, true)
}

fn bd_append_toolchain_identity(input: u8[>..]&, tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts) {
    var driver: u8[>..] = [];
    fs_abs_path(bd_tc_cc(tc, tc_str), driver);
    var drv_id: u8[>..] = [];
    bd_path_identity(driver[..], true, drv_id);
    input.append(driver[..]); input.push(0);
    input.append(drv_id[..]); input.push(0);
    input.append(bd_tc_style(tc, tc_str)); input.push(0);
    input.append(bd_tc_ver(tc, tc_str)); input.push(0);
    input.append(bd_tc_banner(tc, tc_str)); input.push(0);
    var cflags: u8[>..] = [];
    bd_cflags(tc, tc_str, opts, cflags);
    input.append(cflags[..]);
    if opts.instrument_runtime && !opts.coverage &&
       sh_bytes_eq(bd_tc_name(tc, tc_str), "clang") && !opts.wasi {
        input.append("instrument_runtime=1");
        input.push(0);
    }
    let env_names = "PATH\0CPATH\0C_INCLUDE_PATH\0COMPILER_PATH\0GCC_EXEC_PREFIX\0SDKROOT\0DEVELOPER_DIR\0TOOLCHAINS\0MACOSX_DEPLOYMENT_TARGET\0CCC_OVERRIDE_OPTIONS\0CLANG_CONFIG_FILE_SYSTEM_DIR\0CLANG_CONFIG_FILE_USER_DIR\0SOURCE_DATE_EPOCH\0CL\0_CL_\0INCLUDE\0VCToolsInstallDir\0WindowsSdkDir\0WindowsSDKVersion\0UniversalCRTSdkDir\0UCRTVersion\0VSCMD_ARG_TGT_ARCH\0";
    var pos: i64 = 0;
    while pos < env_names.len {
        let end = sh_find_byte(env_names, pos, 0);
        if end < 0 { break; }
        let name = env_names[pos..end];
        pos = end + 1;
        var val: u8[>..] = [];
        let has = env(name, val);
        input.append(name);
        input.push('=');
        input.push(if has { '1' } else { '0' });
        if has { input.append(val[..]); }
        input.push(0);
    }
    var dummy: u8[>..] = [];
    if env("CPATH", dummy) || env("C_INCLUDE_PATH", dummy) || env("CL", dummy) ||
       env("_CL_", dummy) || env("CCC_OVERRIDE_OPTIONS", dummy) {
        var cur: u8[>..] = [];
        fs_abs_path(".", cur);
        input.append(cur[..]);
        input.push(0);
    }
    if fs_is_macos() {
        var sdk: u8[>..] = [];
        fs_mac_sdk(sdk);
        var sdk_ov: u8[>..] = [];
        if env("SDKROOT", sdk_ov) && sdk_ov.len > 0 {
            sdk.clear();
            fs_abs_path(sdk_ov[..], sdk);
        }
        if sdk.len > 0 {
            var sid: u8[>..] = [];
            bd_path_identity(sdk[..], true, sid);
            var settings: u8[>..] = [];
            settings.append(sdk[..]);
            settings.append("/SDKSettings.json");
            var set_id: u8[>..] = [];
            bd_path_identity(settings[..], true, set_id);
            input.append(sdk[..]); input.push(0);
            input.append(sid[..]); input.push(0);
            input.append(set_id[..]); input.push(0);
        }
    }
}

fn bd_runtime_entry_path(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, out: u8[>..]&) {
    var rt_src: u8[>..] = [];
    sh_runtime_object_source(rt_src);
    var src_hash: u8[>..] = [];
    sh_sha256_hex(rt_src[..], src_hash);
    var input: u8[>..] = [];
    input.append(src_hash[..]);
    input.push(0);
    bd_append_toolchain_identity(input, tc, tc_str, opts);
    var key_hash: u8[>..] = [];
    sh_sha256_hex(input[..], key_hash);
    var raw: u8[>..] = [];
    fs_klang_home(raw);
    raw.append("/build/runtime/v1-");
    raw.append(key_hash[..]);
    fs_norm_path(raw[..], out);
}

fn bd_seed_runtime_object(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts,
                          msgs_to_stderr: bool, dir: const u8[:],
                          src: const u8[:], tmp: const u8[:]) -> bool {
    if !fs_is_macos() { return false; }
    let cc = bd_tc_cc(tc, tc_str);
    let banner = bd_tc_banner(tc, tc_str);
    if dir.len == 0 || opts.debug || opts.coverage || opts.instrument_runtime ||
       (!sh_bytes_eq(cc, "/usr/bin/cc") && !sh_bytes_eq(cc, "/usr/bin/clang")) ||
       !sh_starts_with(banner, "Apple clang version ") {
        return false;
    }
    var cf: u8[>..] = [];
    bd_cflags(tc, tc_str, opts, cf);
    if !sh_bytes_eq(cf[..], "-O2\0") { return false; }
    let bad_envs = "CCC_OVERRIDE_OPTIONS\0CLANG_CONFIG_FILE_SYSTEM_DIR\0CLANG_CONFIG_FILE_USER_DIR\0COMPILER_PATH\0TOOLCHAINS\0";
    var ep: i64 = 0;
    while ep < bad_envs.len {
        let ee = sh_find_byte(bad_envs, ep, 0);
        if ee < 0 { break; }
        var dv: u8[>..] = [];
        if env(bad_envs[ep..ee], dv) { return false; }
        ep = ee + 1;
    }
    var target: u8[>..] = [];
    let has_target = env("MACOSX_DEPLOYMENT_TARGET", target);
    if has_target && !sh_bytes_eq(target[..], "13.3") { return false; }
    var prefix: u8[>..] = [];
    prefix.append(dir);
    prefix.push('/');
    prefix.append(if has_target { "13.3" } else { "default" });
    var stamp_path: u8[>..] = [];
    stamp_path.append(prefix[..]);
    stamp_path.append(".stamp");
    var obj_path: u8[>..] = [];
    obj_path.append(prefix[..]);
    obj_path.append(".o");
    var stamp:  u8[>..] = [];
    var object: u8[>..] = [];
    if !read_file(stamp_path[..], stamp) || !read_file(obj_path[..], object) || object.len == 0 {
        return false;
    }
    var plan_argv: u8[>..] = [];
    plan_argv.append(cc); plan_argv.push(0);
    plan_argv.append("-O2\0-###\0-c\0-x\0c\0-\0-o\0-\0-fdebug-compilation-dir=/\0-fcoverage-compilation-dir=/\0");
    if opts.verbose {
        var cmd: u8[>..] = [];
        fs_cmd_line_text(plan_argv[..], cmd);
        cmd.push('\n');
        bd_write_msg(msgs_to_stderr, cmd[..]);
        bd_flush_msg(msgs_to_stderr);
    }
    var plan_out: u8[>..] = [];
    let p_code, p_started = fs_run_proc_progress(plan_argv[..], false, plan_out);
    if !p_started || p_code != 0 { return false; }
    var header: u8[>..] = "k-native-runtime-v1\n";
    sh_sha256_hex(plan_out[..], header);
    header.push('\n');
    sh_sha256_hex(object[..], header);
    header.push('\n');
    if !sh_starts_with(stamp[..], header[..]) || stamp.len != header.len + 65 { return false; }

    var pp_argv: u8[>..] = [];
    pp_argv.append(cc); pp_argv.push(0);
    pp_argv.append("-O2\0-E\0-P\0");
    pp_argv.append(src); pp_argv.push(0);
    if opts.verbose {
        var cmd: u8[>..] = [];
        fs_cmd_line_text(pp_argv[..], cmd);
        cmd.push('\n');
        bd_write_msg(msgs_to_stderr, cmd[..]);
        bd_flush_msg(msgs_to_stderr);
    }
    var pp_out: u8[>..] = [];
    let i_code, i_started = fs_run_proc_progress(pp_argv[..], false, pp_out);
    if !i_started || i_code != 0 { return false; }
    header.clear();
    header.append("k-native-runtime-v1\n");
    sh_sha256_hex(plan_out[..], header);
    header.push('\n');
    sh_sha256_hex(object[..], header);
    header.push('\n');
    sh_sha256_hex(pp_out[..], header);
    header.push('\n');
    if !sh_bytes_eq(stamp[..], header[..]) { return false; }
    fs_write_making_dirs(tmp, object[..])
}

// Returns: 1 = ok, 0 = compile failed (message printed), -1 = fatal error in `err`.
fn bd_runtime_object(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts, msgs_to_stderr: bool,
                     obj: const u8[:], seed_dir: const u8[:], err: u8[>..]&) -> i64 {
    if stat_kind(obj, true) != 0 && !opts.dryrun { return 1; }
    let dir = fs_parent_of(obj);
    var src: u8[>..] = [];
    src.append(dir); src.append("/k_runtime.c");
    var log: u8[>..] = [];
    log.append(dir); log.append("/cc.log");
    if opts.dryrun {
        let _ = bd_compile_object(tc, tc_str, opts, msgs_to_stderr, src[..], obj,
                                  "compiling the runtime", log[..], "", true, "");
        return 1;
    }
    if !fs_make_dirs(dir) {
        err.append("cannot create ");
        err.append(dir);
        return -1;
    }
    var lpath: u8[>..] = [];
    lpath.append(dir); lpath.append("/build.lock");
    let lk = klang_sh_host_lock_acquire(lpath[..], "waiting for another klang compiling the runtime", 0);
    if lk < 0 {
        fs_read_host_err(err);
        return -1;
    }
    defer klang_sh_host_lock_release(lk);
    if stat_kind(obj, true) != 0 { return 1; }

    var rt_src: u8[>..] = [];
    sh_runtime_object_source(rt_src);
    if !fs_write_making_dirs(src[..], rt_src[..]) {
        err.append("cannot write ");
        err.append(src[..]);
        return -1;
    }
    var tmp: u8[>..] = [];
    tmp.append(dir);
    tmp.append("/k_runtime.tmp.");
    tmp.append(if sh_bytes_eq(bd_tc_style(tc, tc_str), "msvc") { "obj" } else { "o" });
    if stat_kind(tmp[..], false) != 0 && !delete_file(tmp[..]) {
        err.append("cannot remove ");
        err.append(tmp[..]);
        return -1;
    }
    let seeded = bd_seed_runtime_object(tc, tc_str, opts, msgs_to_stderr, seed_dir, src[..], tmp[..]);
    if !seeded {
        var rt_extra: u8[>..] = [];
        if opts.instrument_runtime && !opts.coverage &&
           sh_bytes_eq(bd_tc_name(tc, tc_str), "clang") && !opts.wasi {
            rt_extra.append("-fprofile-instr-generate\0-fcoverage-mapping\0-DK_COVERAGE_BUILD=1\0");
        }
        var step_msg: u8[>..] = "compiling the runtime for ";
        step_msg.append(bd_tc_desc(tc, tc_str));
        klang_sh_host_progress_step_begin(step_msg[..], 1);
        let ok = bd_compile_object(tc, tc_str, opts, msgs_to_stderr, src[..], tmp[..],
                                   "compiling the runtime", log[..], rt_extra[..], true, "");
        klang_sh_host_progress_step_end();
        if !ok { return 0; }
    }
    if klang_sh_host_rename(tmp[..], obj) == 0 {
        err.append("cannot publish ");
        err.append(obj);
        err.append(": ");
        fs_read_host_err(err);
        return -1;
    }
    if seeded { klang_sh_host_progress_print("using packaged runtime object\n"); }
    1
}

// --- PendingExecutable staging & publication (build_cache.h) ---

fn bd_pending_publish_sidecars(exe: const u8[:], stage_dir: const u8[:],
                               staged_path: const u8[:], err: u8[>..]&) -> bool {
    let parent = fs_parent_of(exe);
    let out_name = fs_filename_of(staged_path);
    var entries: u8[>..] = [];
    if !list_dir(stage_dir, entries) {
        err.append("cannot inspect staged output ");
        err.append(stage_dir);
        return false;
    }
    var pos: i64 = 0;
    while pos < entries.len {
        var end = sh_find_byte(entries[..], pos, '\n');
        if end < 0 { end = entries.len; }
        if end > pos {
            let name = entries[pos..end];
            if !sh_bytes_eq(name, out_name) {
                var sidecar: u8[>..] = [];
                fs_join_path(stage_dir, name, sidecar);
                var dest: u8[>..] = [];
                fs_join_path(parent, name, dest);
                if klang_sh_host_rename(sidecar[..], dest[..]) == 0 {
                    var ren_err: u8[>..] = [];
                    fs_read_host_err(ren_err);
                    if stat_kind(sidecar[..], false) == 2 && stat_kind(dest[..], false) == 2 {
                        let ex_rc = klang_sh_host_exchange_dirs(sidecar[..], dest[..]);
                        if ex_rc == 1 {
                            pos = end + 1;
                            continue;
                        }
                        if ex_rc == -1 {
                            err.append("cannot publish ");
                            err.append(dest[..]);
                            err.append(": ");
                            fs_read_host_err(err);
                            return false;
                        }
                        // Unsupported exchange: backup-and-swap fallback.
                        var bdir: u8[>..] = [];
                        let pdir: const u8[:] = if parent.len > 0 { parent } else { "." };
                        if !fs_make_temp_dir_in(pdir, ".k-sidecar-", bdir) {
                            err.append("cannot stage backup for ");
                            err.append(dest[..]);
                            return false;
                        }
                        var backup: u8[>..] = [];
                        fs_join_path(bdir[..], name, backup);
                        var ok = klang_sh_host_rename(dest[..], backup[..]) != 0;
                        var fail_msg: u8[>..] = [];
                        if !ok {
                            fs_read_host_err(fail_msg);
                        } else if klang_sh_host_rename(sidecar[..], dest[..]) == 0 {
                            ok = false;
                            fs_read_host_err(fail_msg);
                            if klang_sh_host_rename(backup[..], dest[..]) == 0 {
                                var rerr: u8[>..] = [];
                                fs_read_host_err(rerr);
                                fs_remove_all(bdir[..]);
                                err.append("cannot publish ");
                                err.append(dest[..]);
                                err.append(": ");
                                err.append(fail_msg[..]);
                                err.append("; cannot restore backup at ");
                                err.append(backup[..]);
                                err.append(": ");
                                err.append(rerr[..]);
                                return false;
                            }
                        }
                        fs_remove_all(bdir[..]);
                        if !ok {
                            err.append("cannot publish ");
                            err.append(dest[..]);
                            err.append(": ");
                            err.append(fail_msg[..]);
                            return false;
                        }
                    } else {
                        err.append("cannot publish ");
                        err.append(dest[..]);
                        err.append(": ");
                        err.append(ren_err[..]);
                        return false;
                    }
                }
            }
        }
        pos = end + 1;
    }
    true
}

fn bd_pending_publish(exe: const u8[:], staged_path: const u8[:],
                      pub_id_out: u8[>..]&, err: u8[>..]&) -> bool {
    var own: u8[>..] = [];
    bd_path_identity(staged_path, false, own);
    if klang_sh_host_rename(staged_path, exe) == 0 {
        err.append("cannot publish ");
        err.append(exe);
        err.append(": ");
        fs_read_host_err(err);
        return false;
    }
    var pub: u8[>..] = [];
    bd_path_identity(exe, true, pub);
    var prefix: u8[>..] = [];
    prefix.append(own[..]);
    prefix.push(':');
    if sh_starts_with(pub[..], prefix[..]) {
        pub_id_out.append(pub[..]);
    }
    true
}

// --- Apple ExecutableCache (build_cache.h) ---

fn bd_ec_open(tc: ShTc, tc_str: const u8[:], dir: const u8[:], cfile: const u8[:],
              runtime:  const u8[:], exe: const u8[:], flags_nul: const u8[:],
              libs_nul: const u8[:], ext_cache_id: const u8[:],
              key_out:  u8[>..]&, sdk_out: u8[>..]&, tc_dir_out: u8[>..]&,
              inputs_nul_out: u8[>..]&) -> bool {
    if !fs_is_macos() { return false; }
    let cc = bd_tc_cc(tc, tc_str);
    let banner = bd_tc_banner(tc, tc_str);
    if (!sh_bytes_eq(cc, "/usr/bin/cc") && !sh_bytes_eq(cc, "/usr/bin/clang")) ||
       !sh_starts_with(banner, "Apple clang version ") {
        return false;
    }
    let bad_envs = "CPATH\0C_INCLUDE_PATH\0LIBRARY_PATH\0SDKROOT\0DEVELOPER_DIR\0TOOLCHAINS\0CCC_OVERRIDE_OPTIONS\0CLANG_CONFIG_FILE_SYSTEM_DIR\0CLANG_CONFIG_FILE_USER_DIR\0COMPILER_PATH\0LD_LIBRARY_PATH\0DYLD_LIBRARY_PATH\0DYLD_FALLBACK_LIBRARY_PATH\0DYLD_INSERT_LIBRARIES\0LD_FORCE_CLASSIC\0LD_NO_CLASSIC_LINKER\0";
    var ep: i64 = 0;
    while ep < bad_envs.len {
        let ee = sh_find_byte(bad_envs, ep, 0);
        if ee < 0 { break; }
        var dv: u8[>..] = [];
        if env(bad_envs[ep..ee], dv) { return false; }
        ep = ee + 1;
    }
    let id_pos = sh_find_sub(banner, 0, "\nInstalledDir: ");
    if id_pos < 0 { return false; }
    let bstart = id_pos + 15;
    var bend = sh_find_byte(banner, bstart, '\n');
    if bend < 0 { bend = banner.len; }
    let bin = banner[bstart..bend];
    var sdk: u8[>..] = [];
    fs_mac_sdk(sdk);
    if sdk.len == 0 || bin.len == 0 || bin[0] != '/' { return false; }

    var alias: u8[>..] = [];
    alias.append(fs_dir_of(sdk[..]));
    alias.append("MacOSX.sdk");
    var r_sdk:   u8[>..] = [];
    var r_alias: u8[>..] = [];
    if realpath(sdk[..], r_sdk) && realpath(alias[..], r_alias) && sh_bytes_eq(r_sdk[..], r_alias[..]) {
        sdk.clear();
        sdk.append(alias[..]);
    }
    let toolchain_dir = fs_parent_of(bin);
    // Check overlays are missing.
    var ov: u8[>..] = [];
    ov.append("/usr/local/include\0/usr/local/lib\0");
    ov.append(sdk[..]); ov.append("/usr/local/include\0");
    ov.append(sdk[..]); ov.append("/usr/local/lib\0");
    var op: i64 = 0;
    while op < ov.len {
        let oe = sh_find_byte(ov[..], op, 0);
        if oe < 0 { break; }
        var id: u8[>..] = [];
        bd_path_identity(ov[op..oe], true, id);
        if !sh_bytes_eq(id[..], "missing") { return false; }
        op = oe + 1;
    }
    var output: u8[>..] = [];
    fs_abs_path(exe, output);
    let st = stat_kind(output[..], false);
    if st != 0 && st != 1 { return false; }

    var cwd_abs: u8[>..] = [];
    fs_abs_path(".", cwd_abs);
    key_out.append("apple-executable-v2");
    key_out.push(0); key_out.append(cc);
    key_out.push(0); key_out.append(banner);
    key_out.push(0); key_out.append(sdk[..]);
    key_out.push(0); key_out.append(output[..]);
    key_out.push(0); key_out.append(cwd_abs[..]);
    var fp: i64 = 0;
    while fp < flags_nul.len {
        let fe = sh_find_byte(flags_nul, fp, 0);
        if fe < 0 { break; }
        key_out.push(0); key_out.append(flags_nul[fp..fe]);
        fp = fe + 1;
    }
    var lp: i64 = 0;
    while lp < libs_nul.len {
        let le = sh_find_byte(libs_nul, lp, 0);
        if le < 0 { break; }
        key_out.push(0); key_out.append(libs_nul[lp..le]);
        lp = le + 1;
    }
    let key_envs = "PATH\0MACOSX_DEPLOYMENT_TARGET\0SOURCE_DATE_EPOCH\0";
    var kp: i64 = 0;
    while kp < key_envs.len {
        let ke = sh_find_byte(key_envs, kp, 0);
        if ke < 0 { break; }
        key_out.push(0);
        var ev: u8[>..] = [];
        if env(key_envs[kp..ke], ev) { key_out.append(ev[..]); }
        kp = ke + 1;
    }
    if ext_cache_id.len > 0 {
        key_out.push(0);
        key_out.append(ext_cache_id);
    }
    sdk_out.append(sdk[..]);
    tc_dir_out.append(toolchain_dir);

    var cfile_abs: u8[>..] = []; fs_abs_path(cfile, cfile_abs);
    var rt_abs:    u8[>..] = []; fs_abs_path(runtime, rt_abs);
    inputs_nul_out.append(output[..]); inputs_nul_out.push(0);
    inputs_nul_out.append(cfile_abs[..]); inputs_nul_out.push(0);
    inputs_nul_out.append(rt_abs[..]); inputs_nul_out.push(0);
    inputs_nul_out.append(cc); inputs_nul_out.push(0);
    inputs_nul_out.append(bin); inputs_nul_out.append("/clang\0");
    inputs_nul_out.append(bin); inputs_nul_out.append("/ld\0");
    inputs_nul_out.append(sdk[..]); inputs_nul_out.push(0);
    inputs_nul_out.append(sdk[..]); inputs_nul_out.append("/SDKSettings.json\0");
    inputs_nul_out.append(sdk[..]); inputs_nul_out.append("/usr/include\0");
    inputs_nul_out.append(sdk[..]); inputs_nul_out.append("/usr/lib\0");
    inputs_nul_out.append("/usr/local/include\0/usr/local/lib\0");
    inputs_nul_out.append(sdk[..]); inputs_nul_out.append("/usr/local/include\0");
    inputs_nul_out.append(sdk[..]); inputs_nul_out.append("/usr/local/lib\0");
    true
}

fn bd_ec_hit(dir: const u8[:], key: const u8[:], sdk: const u8[:], tc_dir: const u8[:]) -> bool {
    var path: u8[>..] = [];
    path.append(dir); path.append("/exe.inputs");
    var saved: u8[>..] = [];
    if !read_file(path[..], saved) { return false; }
    if saved.len <= key.len + 1 || !sh_starts_with(saved[..], key) || saved[key.len] != 0 {
        return false;
    }
    var pos = key.len + 1;
    while pos < saved.len {
        let p_end = sh_find_byte(saved[..], pos, 0);
        if p_end < 0 || p_end == pos { return false; }
        var p: u8[>..] = [];
        if saved[pos] == 'S' {
            p.append(sdk);
            p.append(saved[(pos + 1)..p_end]);
        } else if saved[pos] == 'T' {
            p.append(tc_dir);
            p.append(saved[(pos + 1)..p_end]);
        } else {
            p.append(saved[pos..p_end]);
        }
        pos = p_end + 1;
        let i_end = sh_find_byte(saved[..], pos, 0);
        if i_end < 0 || i_end == pos { return false; }
        var cur_id: u8[>..] = [];
        bd_path_identity(p[..], true, cur_id);
        if !sh_bytes_eq(cur_id[..], saved[pos..i_end]) { return false; }
        pos = i_end + 1;
    }
    true
}

fn bd_ec_remove_reports(dir: const u8[:]) {
    let names = "exe.headers\0exe.link-inputs\0exe.app.o\0";
    var pos: i64 = 0;
    while pos < names.len {
        let end = sh_find_byte(names, pos, 0);
        if end < 0 { break; }
        var p: u8[>..] = [];
        p.append(dir); p.push('/'); p.append(names[pos..end]);
        let _ = delete_file(p[..]);
        pos = end + 1;
    }
}

fn bd_ec_save(dir: const u8[:], key: const u8[:], sdk: const u8[:], tc_dir: const u8[:],
              base_inputs_nul: const u8[:], output_identity: const u8[:]) {
    if output_identity.len == 0 { return; }
    var raw_files: u8[>..] = [];
    raw_files.append(base_inputs_nul);

    // Read headers
    var hpath: u8[>..] = [];
    hpath.append(dir); hpath.append("/exe.headers");
    var htext: u8[>..] = [];
    if !read_file(hpath[..], htext) { return; }
    var hp_out: u8[>..] = [];
    if !sh_buildcache_parse_headers(htext[..], hp_out) { return; }
    var hp: i64 = 0;
    while hp < hp_out.len {
        let he = sh_find_byte(hp_out[..], hp, 0);
        if he < 0 { break; }
        var abs: u8[>..] = [];
        fs_abs_path(hp_out[hp..he], abs);
        if stat_kind(abs[..], true) == 0 { return; }
        raw_files.append(abs[..]);
        raw_files.push(0);
        hp = he + 1;
    }

    // Read link inputs
    var lpath: u8[>..] = [];
    lpath.append(dir); lpath.append("/exe.link-inputs");
    var lrecs: u8[>..] = [];
    if !read_file(lpath[..], lrecs) { return; }
    var lp_out: u8[>..] = [];
    if !sh_buildcache_parse_link_inputs(lrecs[..], lp_out) { return; }
    var app_path: u8[>..] = [];
    var app_raw:  u8[>..] = [];
    app_raw.append(dir); app_raw.append("/exe.app.o");
    fs_abs_path(app_raw[..], app_path);
    var found = false;
    var lp: i64 = 0;
    while lp < lp_out.len {
        let le = sh_find_byte(lp_out[..], lp, 0);
        if le < 0 { break; }
        if le > lp {
            let tag = lp_out[lp];
            let p = lp_out[(lp + 1)..le];
            if tag == 'I' {
                var abs: u8[>..] = [];
                fs_abs_path(p, abs);
                if !sh_bytes_eq(abs[..], app_path[..]) {
                    let sk = stat_kind(p, true);
                    if sk == 1 {
                        raw_files.append(abs[..]);
                        raw_files.push(0);
                        found = true;
                    } else if sk != 0 || !sh_ends_with(p, ".o") {
                        return;
                    }
                }
            } else {
                var abs: u8[>..] = [];
                fs_abs_path(p, abs);
                raw_files.append(abs[..]);
                raw_files.push(0);
            }
        }
        lp = le + 1;
    }
    if !found { return; }

    var files: u8[>..] = [];
    sh_nul_sort_dedup(raw_files[..], files);

    let first_nul = sh_find_byte(base_inputs_nul, 0, 0);
    let output_abs = if first_nul > 0 { base_inputs_nul[0..first_nul] } else { "" };

    var sdk_slash: u8[>..] = []; sdk_slash.append(sdk); sdk_slash.push('/');
    var tc_slash:  u8[>..] = []; tc_slash.append(tc_dir); tc_slash.push('/');

    var saved: u8[>..] = [];
    saved.append(key);
    saved.push(0);
    var fp: i64 = 0;
    while fp < files.len {
        let fe = sh_find_byte(files[..], fp, 0);
        if fe < 0 { break; }
        let path = files[fp..fe];
        fp = fe + 1;
        var id: u8[>..] = [];
        if sh_bytes_eq(path, output_abs) {
            id.append(output_identity);
        } else {
            bd_path_identity(path, true, id);
        }
        if id.len == 0 { return; }
        if sh_starts_with(path, sdk_slash[..]) {
            saved.push('S');
            saved.append(path[sdk.len..path.len]);
        } else if sh_starts_with(path, tc_slash[..]) {
            saved.push('T');
            saved.append(path[tc_dir.len..path.len]);
        } else {
            saved.append(path);
        }
        saved.push(0);
        saved.append(id[..]);
        saved.push(0);
    }
    var inp_path: u8[>..] = [];
    inp_path.append(dir); inp_path.append("/exe.inputs");
    let _ = fs_write_file_if_changed(inp_path[..], saved[..]);
}

pure fn bd_clamp_shard_jobs(req: i64, cores: i64, nshards: i64) -> i64
    requires valid_n: 1 <= nshards && nshards <= 64
    ensures in_range: 1 <= result && result <= nshards
{
    let c = if cores < 1 { 1 } else if cores > 64 { 64 } else { cores };
    let j = if req <= 0 { c } else if req > 64 { 64 } else { req };
    return if j > nshards { nshards } else { j };
}

fn bd_shard_base_path(cfile: const u8[:]) -> const u8[:] {
    return if sh_ends_with(cfile, ".c") { cfile[0..(cfile.len - 2)] } else { cfile };
}

fn bd_append_shard_c(base: const u8[:], idx: i64, out: u8[>..]&) {
    out.append(base);
    out.push('_');
    out.push(('0' + (idx / 10)) as u8);
    out.push(('0' + (idx % 10)) as u8);
    out.append(".c");
}

fn bd_build_shard_argv(tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts,
                       src: const u8[:], obj: const u8[:], extra_nul: const u8[:],
                       argv: u8[>..]&) {
    var packed: u8[>..] = [];
    packed.append(bd_tc_cc(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_style(tc, tc_str)); packed.push(0);
    packed.append(bd_tc_name(tc, tc_str)); packed.push(0);
    sh_append_i64(packed, opts.opt_level); packed.push(0);
    sh_append_i64(packed, bd_flags_mask(opts, false, tc, tc_str)); packed.push(0);
    sh_append_i64(packed, fs_is_apple_arm64()); packed.push(0);
    packed.append(src); packed.push(0);
    packed.append(obj); packed.push(0);
    packed.push(0); // depfile = ""
    sh_append_i64(packed, bd_nul_count(extra_nul)); packed.push(0);
    packed.append(extra_nul);
    sh_build_compile_argv(packed[..], argv);
}

// Compiles `--split-c N` C shards in parallel with content-hashed `.o`/`.obj` caching.
// Appends all N object paths (NUL-terminated) in shard order `00..N-1` to `objects_out_nul`.
// Returns: 1 = ok, 0 = compile failed (diagnostics printed), -1 = fatal error in `err`.
fn bd_compile_shards(cfile: const u8[:], builddir: const u8[:], tc: ShTc, tc_str: const u8[:],
                     opts: ShBuildOpts, msgs_to_stderr: bool,
                     objects_out_nul: u8[>..]&, err: u8[>..]&) -> i64 {
    let nshards = opts.split_c;
    if nshards < 2 || nshards > 64 {
        err.append("internal: invalid split-c shard count");
        return -1;
    }
    let is_msvc = sh_bytes_eq(bd_tc_style(tc, tc_str), "msvc");
    let obj_ext: const u8[:] = if is_msvc { ".obj" } else { ".o" };
    let base = bd_shard_base_path(cfile);
    let inc_dir = fs_parent_of(cfile);

    var shard_extra: u8[>..] = [];
    if inc_dir.len > 0 {
        if is_msvc {
            shard_extra.append("/I"); shard_extra.append(inc_dir); shard_extra.push(0);
        } else {
            shard_extra.append("-I\0"); shard_extra.append(inc_dir); shard_extra.push(0);
        }
    }
    if opts.shared && !is_msvc && !fs_is_win() {
        shard_extra.append("-fPIC\0");
    }

    var shard_dir: u8[>..] = [];
    shard_dir.append(builddir);
    shard_dir.append("/shards");

    if opts.dryrun {
        var s: i64 = 0;
        while s < nshards {
            var spath: u8[>..] = [];
            bd_append_shard_c(base, s, spath);
            var obj: u8[>..] = [];
            obj.append(shard_dir[..]); obj.append("/s");
            obj.push(('0' + (s / 10)) as u8); obj.push(('0' + (s % 10)) as u8);
            obj.append(obj_ext);
            let _ = bd_compile_object(tc, tc_str, opts, msgs_to_stderr, spath[..], obj[..],
                                      "compiling shard", "", shard_extra[..], false, "");
            objects_out_nul.append(obj[..]);
            objects_out_nul.push(0);
            s += 1;
        }
        return 1;
    }

    if !fs_make_dirs(shard_dir[..]) {
        err.append("cannot create "); err.append(shard_dir[..]);
        return -1;
    }

    // Build shared cache prefix hash: toolchain identity + shard compile flags + <base>_common.h
    var hdr_path: u8[>..] = [];
    hdr_path.append(base); hdr_path.append("_common.h");
    var hdr_bytes: u8[>..] = [];
    if !read_file(hdr_path[..], hdr_bytes) {
        err.append("cannot read shard header "); err.append(hdr_path[..]);
        return -1;
    }
    var prefix_in: u8[>..] = [];
    bd_append_toolchain_identity(prefix_in, tc, tc_str, opts);
    prefix_in.append(shard_extra[..]);
    prefix_in.push(0);
    var hdr_hex: u8[>..] = [];
    sh_sha256_hex(hdr_bytes[..], hdr_hex);
    prefix_in.append(hdr_hex[..]);
    var prefix_hex: u8[>..] = [];
    sh_sha256_hex(prefix_in[..], prefix_hex);

    // Resolve each shard's content-addressed object path and collect cache misses (`dirty_*`)
    var dirty_idx: i64[>..] = [];
    var dirty_src: u8[>..]  = [];
    var dirty_so:  i64[>..] = [];
    var dirty_sl:  i64[>..] = [];
    var dirty_obj: u8[>..]  = [];
    var dirty_oo:  i64[>..] = [];
    var dirty_ol:  i64[>..] = [];
    var dirty_tmp: u8[>..]  = [];
    var dirty_to:  i64[>..] = [];
    var dirty_tl:  i64[>..] = [];

    var s: i64 = 0;
    while s < nshards {
        var spath: u8[>..] = [];
        bd_append_shard_c(base, s, spath);
        var sbytes: u8[>..] = [];
        if !read_file(spath[..], sbytes) {
            err.append("cannot read shard "); err.append(spath[..]);
            return -1;
        }
        var sh_in: u8[>..] = [];
        sh_in.append(prefix_hex[..]);
        sh_in.push(0);
        sh_sha256_hex(sbytes[..], sh_in);
        var sh_hex: u8[>..] = [];
        sh_sha256_hex(sh_in[..], sh_hex);

        var obj: u8[>..] = [];
        obj.append(shard_dir[..]); obj.append("/s");
        obj.push(('0' + (s / 10)) as u8); obj.push(('0' + (s % 10)) as u8);
        obj.push('_');
        obj.append(sh_hex[0..16]);
        obj.append(obj_ext);
        objects_out_nul.append(obj[..]);
        objects_out_nul.push(0);

        if stat_kind(obj[..], true) == 0 {
            var tmp: u8[>..] = [];
            tmp.append(shard_dir[..]); tmp.append("/tmp_");
            tmp.push(('0' + (s / 10)) as u8); tmp.push(('0' + (s % 10)) as u8);
            tmp.push('_'); tmp.append(sh_hex[0..8]);
            tmp.append(obj_ext);
            dirty_idx.push(s);
            dirty_so.push(dirty_src.len); dirty_sl.push(spath.len); dirty_src.append(spath[..]);
            dirty_oo.push(dirty_obj.len); dirty_ol.push(obj.len);   dirty_obj.append(obj[..]);
            dirty_to.push(dirty_tmp.len); dirty_tl.push(tmp.len);   dirty_tmp.append(tmp[..]);
        }
        s += 1;
    }

    if dirty_idx.len == 0 {
        if opts.verbose {
            var m: u8[>..] = "all "; sh_append_i64(m, nshards);
            m.append(" C shards cached\n");
            bd_write_msg(msgs_to_stderr, m[..]);
        }
        return 1;
    }

    let cores = hardware_threads();
    let eff_jobs = bd_clamp_shard_jobs(opts.jobs, cores, dirty_idx.len);
    var sl_di:       i64[64]  = [-1; 64];
    var sl_pid:      i64[64]  = [-1; 64];
    var sl_out_open: u8[64]   = [0; 64];
    var sl_err_open: u8[64]   = [0; 64];
    var sl_log_buf:  u8[>..]  = [];
    var sl_log_o:    i64[>..] = [];
    var sl_log_l:    i64[>..] = [];
    var sl_log_di:   i64[>..] = [];

    var next_d: i64 = 0;
    var active: i64 = 0;
    var failed_any = false;
    var fail_di:   i64 = -1;
    var fail_code: i64 = 0;
    var fail_started = true;
    var fail_argv: u8[>..] = [];

    var step_msg: u8[>..] = "compiling ";
    sh_append_i64(step_msg, dirty_idx.len);
    step_msg.append("/");
    sh_append_i64(step_msg, nshards);
    step_msg.append(" C shards (");
    sh_append_i64(step_msg, eff_jobs);
    step_msg.append(" jobs)");
    klang_sh_host_progress_step_begin(step_msg[..], 0);
    defer klang_sh_host_progress_step_end();

    var chunk: u8[>..] = [];
    while (next_d < dirty_idx.len && !failed_any) || active > 0 {
        while active < eff_jobs && next_d < dirty_idx.len && !failed_any {
            var k: i64 = 0;
            while k < eff_jobs && sl_di[k] >= 0 { k += 1; }
            if k >= eff_jobs { break; }
            let di = next_d;
            next_d += 1;
            let sp = dirty_src[dirty_so[di]..(dirty_so[di] + dirty_sl[di])];
            let tp = dirty_tmp[dirty_to[di]..(dirty_to[di] + dirty_tl[di])];
            var argv: u8[>..] = [];
            bd_build_shard_argv(tc, tc_str, opts, sp, tp, shard_extra[..], argv);
            if opts.verbose {
                var cmd: u8[>..] = [];
                fs_cmd_line_text(argv[..], cmd);
                cmd.push('\n');
                bd_write_msg(msgs_to_stderr, cmd[..]);
                bd_flush_msg(msgs_to_stderr);
            }
            let pid = proc_spawn_ex(argv[..fs_child_argv_len(argv[..])], "", "", true, "", true, true);
            if pid < 0 {
                failed_any = true;
                fail_di = di;
                fail_code = -1;
                fail_started = false;
                fail_argv.clear();
                fail_argv.append(argv[..]);
            } else {
                sl_di[k] = di;
                sl_pid[k] = pid;
                sl_out_open[k] = 1;
                sl_err_open[k] = 1;
                active += 1;
            }
        }
        if active > 0 {
            let poll_wait: i32 = if active == 1 { 20 } else { 5 };
            var k: i64 = 0;
            while k < eff_jobs {
                if sl_di[k] < 0 { k += 1; continue; }
                let di = sl_di[k];
                let pid = sl_pid[k];
                let mask = proc_poll(pid, poll_wait);
                var finished = mask < 0;
                if !finished {
                    if sl_out_open[k] != 0 && ((mask & 1) != 0 || (mask & 4) != 0) {
                        while true {
                            chunk.clear();
                            let n = proc_read_out(pid, chunk, 8192);
                            if n > 0 {
                                sl_log_di.push(di);
                                sl_log_o.push(sl_log_buf.len);
                                sl_log_l.push(chunk.len);
                                sl_log_buf.append(chunk[..]);
                            } else {
                                if n == 0 { sl_out_open[k] = 0; }
                                break;
                            }
                        }
                    }
                    if sl_err_open[k] != 0 && ((mask & 2) != 0 || (mask & 4) != 0) {
                        while true {
                            chunk.clear();
                            let n = proc_read_err(pid, chunk, 8192);
                            if n > 0 {
                                sl_log_di.push(di);
                                sl_log_o.push(sl_log_buf.len);
                                sl_log_l.push(chunk.len);
                                sl_log_buf.append(chunk[..]);
                            } else {
                                if n == 0 { sl_err_open[k] = 0; }
                                break;
                            }
                        }
                    }
                    if (mask & 4) != 0 && sl_out_open[k] == 0 && sl_err_open[k] == 0 {
                        finished = true;
                    }
                }
                if finished {
                    let code = proc_wait(pid) as i64;
                    proc_close(pid);
                    let tp = dirty_tmp[dirty_to[di]..(dirty_to[di] + dirty_tl[di])];
                    let op = dirty_obj[dirty_oo[di]..(dirty_oo[di] + dirty_ol[di])];
                    if code != 0 {
                        let _ = delete_file(tp);
                        if !failed_any {
                            failed_any = true;
                            fail_di = di;
                            fail_code = code;
                            fail_started = true;
                            let sp = dirty_src[dirty_so[di]..(dirty_so[di] + dirty_sl[di])];
                            fail_argv.clear();
                            bd_build_shard_argv(tc, tc_str, opts, sp, tp, shard_extra[..], fail_argv);
                        }
                    } else {
                        if klang_sh_host_rename(tp, op) == 0 && stat_kind(op, true) == 0 {
                            let _ = delete_file(tp);
                            err.append("cannot publish shard object "); err.append(op);
                            return -1;
                        }
                        if opts.verbose {
                            var li: i64 = 0;
                            while li < sl_log_di.len {
                                if sl_log_di[li] == di {
                                    bd_write_msg(msgs_to_stderr, sl_log_buf[sl_log_o[li]..(sl_log_o[li] + sl_log_l[li])]);
                                }
                                li += 1;
                            }
                        }
                    }
                    sl_di[k] = -1;
                    sl_pid[k] = -1;
                    active -= 1;
                }
                k += 1;
            }
        }
    }

    if failed_any {
        var msg: u8[>..] = "compiling shard ";
        if fail_di >= 0 { sh_append_i64(msg, dirty_idx[fail_di]); }
        msg.append(" failed");
        if fail_started {
            msg.append(" (exit "); sh_append_i64(msg, fail_code); msg.push(')');
        }
        msg.append(":\n    ");
        fs_cmd_line_text(fail_argv[..], msg);
        msg.push('\n');
        var li: i64 = 0;
        while li < sl_log_di.len {
            if sl_log_di[li] == fail_di {
                msg.append(sl_log_buf[sl_log_o[li]..(sl_log_o[li] + sl_log_l[li])]);
            }
            li += 1;
        }
        klang_sh_host_progress_print(msg[..]);
        return 0;
    }
    1
}

// --- BuildExecutable (build.h:388-556) ---
// Returns: 0 = ok, 1 = link/compile failure (already printed), -1 = fatal error in `err`.
fn sh_build_executable(rootfile: const u8[:], cfile: const u8[:], builddir: const u8[:],
                       tc:             ShTc, tc_str: const u8[:], opts: ShBuildOpts, exe_opt: const u8[:],
                       msgs_to_stderr: bool, nativersps_nul: const u8[:], output_sidecar: const u8[:],
                       seed_dir:       const u8[:], uses_system_headers: bool,
                       debugmap:       const u8[:], natvis: const u8[:], ext_cache_id: const u8[:],
                       err: u8[>..]&) -> i64 {
    var runtime:  u8[>..] = [];
    var rt_lease: i64     = -1;
    if !opts.standalone {
        var entry: u8[>..] = [];
        bd_runtime_entry_path(tc, tc_str, opts, entry);
        runtime.append(entry[..]);
        runtime.push('/');
        runtime.append(if opts.debug { "debug" } else { "release" });
        runtime.push('/');
        runtime.append(if sh_bytes_eq(bd_tc_style(tc, tc_str), "msvc") { "k_runtime.obj" } else { "k_runtime.o" });
        if !opts.dryrun {
            let eparent = fs_parent_of(entry[..]);
            if eparent.len > 0 && !fs_make_dirs(eparent) {
                err.append("cannot create ");
                err.append(eparent);
                return -1;
            }
            var lpath: u8[>..] = [];
            lpath.append(entry[..]);
            lpath.append(".lock");
            rt_lease = klang_sh_host_lock_acquire(lpath[..], "waiting for runtime cache pruning", 1);
            if rt_lease < 0 {
                fs_read_host_err(err);
                return -1;
            }
        }
    }
    defer if rt_lease >= 0 { klang_sh_host_lock_release(rt_lease); }

    var exe: u8[>..] = [];
    if exe_opt.len > 0 {
        exe.append(exe_opt);
    } else {
        let stem = if output_sidecar.len > 0 { output_sidecar } else { fs_path_stem(rootfile) };
        let rdir = fs_dir_of(rootfile);
        if opts.wasi {
            exe.append(rdir); exe.append(stem);
            if !sh_ends_with(stem, ".wasm") { exe.append(".wasm"); }
        } else if opts.ape {
            exe.append(rdir); exe.append(stem);
            if !sh_ends_with(stem, ".com") { exe.append(".com"); }
        } else if opts.shared {
            exe.append(rdir);
            if fs_is_win() {
                exe.append(stem); exe.append(".dll");
            } else if fs_is_macos() {
                exe.append("lib"); exe.append(stem); exe.append(".dylib");
            } else {
                exe.append("lib"); exe.append(stem); exe.append(".so");
            }
        } else {
            exe.append(rdir); exe.append(stem);
            if fs_is_win() && !sh_ends_with(exe[..], ".exe") { exe.append(".exe"); }
        }
    }
    if fs_is_win() && !opts.wasi && !opts.ape {
        let fname = fs_filename_of(exe[..]);
        if sh_find_byte(fname, 0, '.') < 0 {
            exe.append(if opts.shared { ".dll" } else { ".exe" });
        }
    }
    if !opts.dryrun {
        let exep = fs_parent_of(exe[..]);
        if exep.len > 0 { let _ = fs_make_dirs(exep); }
    }

    var extra_nul: u8[>..] = [];
    if opts.wasi {
        extra_nul.append("-mexec-model=command\0-Wl,--stack-first,-z,stack-size=2097152,--max-memory=4294901760\0");
    }

    var ec_active = false;
    var ec_key:    u8[>..] = [];
    var ec_sdk:    u8[>..] = [];
    var ec_tc_dir: u8[>..] = [];
    var ec_inputs: u8[>..] = [];
    if fs_is_macos() && uses_system_headers && nativersps_nul.len == 0 && runtime.len > 0 &&
       opts.split_c <= 1 && !opts.shared && !opts.debug && !opts.dryrun && !opts.coverage {
        var cf: u8[>..] = []; bd_cflags(tc, tc_str, opts, cf);
        var sl: u8[>..] = []; bd_system_libs(tc, tc_str, opts, sl);
        ec_active = bd_ec_open(tc, tc_str, builddir, cfile, runtime[..], exe[..],
                               cf[..], sl[..], ext_cache_id, ec_key, ec_sdk, ec_tc_dir, ec_inputs);
        if ec_active {
            if bd_ec_hit(builddir, ec_key[..], ec_sdk[..], ec_tc_dir[..]) {
                var msg: u8[>..] = "up to date ";
                msg.append(exe[..]);
                msg.push('\n');
                bd_write_msg(msgs_to_stderr, msg[..]);
                return 0;
            }
            let rnames = "exe.inputs\0exe.headers\0exe.link-inputs\0exe.app.o\0";
            var rp: i64 = 0;
            while rp < rnames.len {
                let re = sh_find_byte(rnames, rp, 0);
                if re < 0 { break; }
                var p: u8[>..] = [];
                p.append(builddir); p.push('/'); p.append(rnames[rp..re]);
                if stat_kind(p[..], false) != 0 && !delete_file(p[..]) {
                    ec_active = false;
                    break;
                }
                rp = re + 1;
            }
        }
        if ec_active {
            extra_nul.append("-Xlinker\0-dependency_info\0-Xlinker\0");
            extra_nul.append(builddir); extra_nul.append("/exe.link-inputs\0");
            extra_nul.append("-MD\0-MF\0");
            extra_nul.append(builddir); extra_nul.append("/exe.headers\0-MT\0k\0");
        }
    }

    var stage_dir:   u8[>..] = [];
    var staged_path: u8[>..] = [];
    var destination: u8[>..] = [];
    if !opts.dryrun {
        let ep = fs_parent_of(exe[..]);
        let pdir: const u8[:] = if ep.len > 0 { ep } else { "." };
        if !fs_make_temp_dir_in(pdir, ".k-link-", stage_dir) {
            err.append("cannot stage ");
            err.append(exe[..]);
            return -1;
        }
        fs_join_path(stage_dir[..], fs_filename_of(exe[..]), staged_path);
        destination.append(staged_path[..]);
    } else {
        destination.append(exe[..]);
    }
    defer if stage_dir.len > 0 { fs_remove_all(stage_dir[..]); }

    var objects_nul: u8[>..] = [];
    if opts.split_c > 1 {
        let src_rc = bd_compile_shards(cfile, builddir, tc, tc_str, opts, msgs_to_stderr, objects_nul, err);
        if src_rc < 0 { return -1; }
        if src_rc == 0 { return 1; }
    }
    if runtime.len > 0 {
        let rrc = bd_runtime_object(tc, tc_str, opts, msgs_to_stderr, runtime[..], seed_dir, err);
        if rrc < 0 { return -1; }
        if rrc == 0 {
            if ec_active { bd_ec_remove_reports(builddir); }
            return 1;
        }
        objects_nul.append(runtime[..]);
        objects_nul.push(0);
        if opts.instrument_runtime && !opts.coverage &&
           sh_bytes_eq(bd_tc_name(tc, tc_str), "clang") && !opts.wasi {
            extra_nul.append("-fprofile-instr-generate\0");
        }
    }
    var natvis_path: u8[>..] = [];
    if !opts.dryrun && opts.debug && sh_bytes_eq(bd_tc_style(tc, tc_str), "msvc") && natvis.len > 0 {
        natvis_path.append(exe[..]);
        natvis_path.append(".natvis");
        if !fs_write_making_dirs(natvis_path[..], natvis) {
            err.append("cannot write natvis: ");
            err.append(natvis_path[..]);
            return -1;
        }
    }
    var cc_log: u8[>..] = [];
    cc_log.append(builddir); cc_log.append("/cc.log");
    let link_src: const u8[:] = if opts.split_c > 1 { "" } else { cfile };
    let linked = bd_link(tc, tc_str, opts, msgs_to_stderr, link_src, objects_nul[..], nativersps_nul,
                         destination[..], builddir, cc_log[..], extra_nul[..], natvis_path[..]);
    if !linked {
        if ec_active { bd_ec_remove_reports(builddir); }
        return 1;
    }
    if opts.wasi && !opts.dryrun {
        var hdr: u8[>..] = [];
        let rid = os_reader::open(destination[..]);
        if rid != 0 {
            let _ = os_reader::read(rid, hdr, 8);
            os_reader::close(rid);
        }
        let valid = hdr.len == 8 && hdr[0] == 0 && hdr[1] == 'a' && hdr[2] == 's' &&
                    hdr[3] == 'm' && hdr[4] == 1 && hdr[5] == 0 && hdr[6] == 0 && hdr[7] == 0;
        if !valid {
            err.append("the WASI toolchain did not produce a WebAssembly executable");
            return -1;
        }
    }
    if !opts.dryrun {
        if !bd_pending_publish_sidecars(exe[..], stage_dir[..], staged_path[..], err) { return -1; }
        var pub_id: u8[>..] = [];
        if !bd_pending_publish(exe[..], staged_path[..], pub_id, err) { return -1; }
        if ec_active {
            bd_ec_save(builddir, ec_key[..], ec_sdk[..], ec_tc_dir[..], ec_inputs[..], pub_id[..]);
            bd_ec_remove_reports(builddir);
        }
    }
    if !opts.dryrun && opts.debug && debugmap.len > 0 {
        var mpath: u8[>..] = [];
        mpath.append(exe[..]); mpath.append(".debug.json");
        if !fs_write_making_dirs(mpath[..], debugmap) {
            err.append("cannot write debug map: ");
            err.append(mpath[..]);
            return -1;
        }
    }
    if !opts.dryrun {
        var msg: u8[>..] = "built ";
        msg.append(exe[..]);
        msg.push('\n');
        bd_write_msg(msgs_to_stderr, msg[..]);
    }
    0
}

// --- Native package building (native.h) ---

fn sh_native_packages_used(used_pkg_names_nul: const u8[:], order_out: i64[>..]&) {
    var needed: i64[>..] = [];
    for _ in 0..g_pl_pkgs.len { needed.push(0); }
    if g_pl_pkgs.len > 0 && pl_pkg_has_native(0) { needed[0] = 1; }
    var pos: i64 = 0;
    while pos < used_pkg_names_nul.len {
        let end = sh_find_byte(used_pkg_names_nul, pos, 0);
        if end < 0 { break; }
        let pn = used_pkg_names_nul[pos..end];
        pos = end + 1;
        if pn.len == 0 {
            if g_pl_pkgs.len > 0 && pl_pkg_has_native(0) { needed[0] = 1; }
            continue;
        }
        var pi: i64 = 1;
        while pi < g_pl_pkgs.len {
            if sh_bytes_eq(pl_slice(g_pl_pkgs[pi].name), pn) && pl_pkg_has_native(pi) {
                needed[pi] = 1;
                break;
            }
            pi += 1;
        }
    }
    // Compute dependency depths iteratively (Bellman-Ford relaxation bounded by N).
    var depth: i64[>..] = [];
    for _ in 0..g_pl_pkgs.len { depth.push(0); }
    for _ in 0..g_pl_pkgs.len {
        var changed = false;
        for ei in 0..g_pl_req_p.len {
            let u = g_pl_req_p[ei];
            let v = g_pl_req_dep[ei];
            if u >= 0 && u < depth.len && v >= 0 && v < depth.len {
                if depth[u] < depth[v] + 1 {
                    depth[u] = depth[v] + 1;
                    changed = true;
                }
            }
        }
        if !changed { break; }
    }
    for pi in 0..g_pl_pkgs.len {
        if needed[pi] != 0 { order_out.push(pi); }
    }
    // Stable insertion sort by depth descending.
    var i: i64 = 1;
    while i < order_out.len {
        let k = order_out[i];
        let dk = depth[k];
        var j = i - 1;
        while j >= 0 && depth[order_out[j]] < dk {
            order_out[j + 1] = order_out[j];
            j -= 1;
        }
        order_out[j + 1] = k;
        i += 1;
    }
}

fn bd_native_build_dir(pkg: i64, rootfile: const u8[:], tc: ShTc, tc_str: const u8[:],
                       debug: bool, out: u8[>..]&) {
    let p = g_pl_pkgs[pkg];
    if pkg == 0 {
        sh_program_build_dir(rootfile, out);
        out.append("/native/");
        out.append(bd_tc_id(tc, tc_str));
        if debug { out.append("-debug"); }
        return;
    }
    if p.cachekey.len > 0 {
        fs_klang_home(out);
        out.append("/build/pkg/");
        out.append(pl_slice(p.cachekey));
        out.push('/');
        out.append(bd_tc_id(tc, tc_str));
        return;
    }
    fs_klang_home(out);
    out.append("/build/pkg/local/");
    fs_fnv1a_hex8(pl_slice(p.root), out);
    out.push('/');
    out.append(bd_tc_id(tc, tc_str));
}

fn bd_native_extern_names(pkg: i64, out_nul: u8[>..]&) {
    if pkg != 0 {
        var libs_dummy: u8[>..] = [];
        sh_pkg_extern_names(pl_slice(g_pl_pkgs[pkg].root), pl_slice(g_pl_pkgs[pkg].exclude),
                            out_nul, libs_dummy);
        return;
    }
    var raw:   u8[>..] = [];
    var dummy: u8[>..] = [];
    for i in 0..g_pl_srcs.len {
        if g_pl_srcs[i].pkg != 0 { continue; }
        sh_scan_extern_names_into(pl_slice(g_pl_srcs[i].text), raw, dummy);
    }
    sh_nul_sort_dedup(raw[..], out_nul);
}

fn bd_canonical_norm(path: const u8[:], out: u8[>..]&) {
    if !realpath(path, out) { fs_abs_path(path, out); }
    for i in 0..out.len { if out[i] == '\\' { out[i] = '/'; } }
    while out.len > 1 && out[out.len - 1] == '/' { out.pop(); }
}

fn bd_within_root(root_canon: const u8[:], path: const u8[:]) -> bool {
    var real: u8[>..] = [];
    bd_canonical_norm(path, real);
    if sh_bytes_eq(real[..], root_canon) { return true; }
    if root_canon.len == 1 && root_canon[0] == '/' {
        return real.len > 0 && real[0] == '/';
    }
    sh_starts_with(real[..], root_canon) && real.len > root_canon.len && real[root_canon.len] == '/'
}

fn bd_all_within_root(root_canon: const u8[:], list_nul: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < list_nul.len {
        let end = sh_find_byte(list_nul, pos, 0);
        if end < 0 { break; }
        if !bd_within_root(root_canon, list_nul[pos..end]) { return false; }
        pos = end + 1;
    }
    true
}

fn bd_locked_native_entry(pkg: i64, tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts,
                          wantjit: bool, sidecar: const u8[:], externs_text: const u8[:],
                          out: u8[>..]&) {
    let p = g_pl_pkgs[pkg];
    if p.revision.len == 0 { return; }
    var root: u8[>..] = [];
    bd_canonical_norm(pl_slice(p.root), root);
    if !bd_all_within_root(root[..], pl_slice(p.csources)) ||
       !bd_all_within_root(root[..], pl_slice(p.cincludes)) ||
       !bd_all_within_root(root[..], pl_slice(p.cheaders)) {
        return;
    }
    var input: u8[>..] = [];
    input.append("native-package-v1\0");
    if fs_is_win() && sh_bytes_eq(bd_tc_style(tc, tc_str), "cc") && p.cmake_target.len == 0 {
        input.append("windows-native-response-v2\0");
    }
    input.append(pl_slice(p.revision)); input.push(0);
    input.append(pl_slice(p.name)); input.push(0);
    input.append(root[..]); input.push(0);
    sh_sha256_hex(sidecar, input); input.push(0);
    sh_sha256_hex(externs_text, input); input.push(0);
    var khdr: u8[>..] = [];
    sh_klang_header(khdr);
    sh_sha256_hex(khdr[..], input); input.push(0);
    bd_append_toolchain_identity(input, tc, tc_str, opts);
    let lib_envs = "LIBRARY_PATH\0LD_LIBRARY_PATH\0DYLD_LIBRARY_PATH\0LIB\0";
    var ep: i64 = 0;
    while ep < lib_envs.len {
        let ee = sh_find_byte(lib_envs, ep, 0);
        if ee < 0 { break; }
        let name = lib_envs[ep..ee];
        ep = ee + 1;
        input.append(name); input.push(0);
        var v: u8[>..] = [];
        if env(name, v) { input.append(v[..]); input.push(0); }
    }
    // Hash csources & cheaders
    let csrcs = pl_slice(p.csources);
    var sp: i64 = 0;
    while sp < csrcs.len {
        let se = sh_find_byte(csrcs, sp, 0);
        if se < 0 { break; }
        let path = csrcs[sp..se];
        sp = se + 1;
        input.append(path); input.push(0);
        var fh: u8[>..] = [];
        if bd_sha256_file(path, fh) { input.append(fh[..]); } else { input.append("missing"); }
        input.push(0);
    }
    let chdrs = pl_slice(p.cheaders);
    sp = 0;
    while sp < chdrs.len {
        let se = sh_find_byte(chdrs, sp, 0);
        if se < 0 { break; }
        let path = chdrs[sp..se];
        sp = se + 1;
        input.append(path); input.push(0);
        var fh: u8[>..] = [];
        if bd_sha256_file(path, fh) { input.append(fh[..]); } else { input.append("missing"); }
        input.push(0);
    }
    if p.cmake_target.len > 0 {
        input.append(if wantjit { "cmake-jit\0" } else { "cmake-aot\0" });
        var cml: u8[>..] = [];
        cml.append(pl_slice(p.root));
        cml.append("CMakeLists.txt");
        input.append(cml[..]); input.push(0);
        var ch: u8[>..] = [];
        if bd_sha256_file(cml[..], ch) { input.append(ch[..]); } else { input.append("missing"); }
        input.push(0);
        var cm_p: u8[>..] = []; sh_tc_cmake_path(cm_p);
        var ni_p: u8[>..] = []; sh_tc_ninja_path(ni_p);
        let cxx_p = bd_tc_cxx(tc, tc_str);
        input.append(cm_p[..]); input.push(0);
        if cm_p.len > 0 { bd_path_identity(cm_p[..], true, input); input.push(0); }
        input.append(ni_p[..]); input.push(0);
        if ni_p.len > 0 { bd_path_identity(ni_p[..], true, input); input.push(0); }
        input.append(cxx_p); input.push(0);
        if cxx_p.len > 0 { bd_path_identity(cxx_p, true, input); input.push(0); }
        let cm_envs = "CC\0CXX\0CPPFLAGS\0CFLAGS\0CXXFLAGS\0LDFLAGS\0OBJCFLAGS\0OBJCXXFLAGS\0CMAKE_GENERATOR\0CMAKE_GENERATOR_PLATFORM\0CMAKE_GENERATOR_TOOLSET\0CMAKE_TOOLCHAIN_FILE\0CMAKE_PREFIX_PATH\0PKG_CONFIG_PATH\0";
        ep = 0;
        while ep < cm_envs.len {
            let ee = sh_find_byte(cm_envs, ep, 0);
            if ee < 0 { break; }
            let name = cm_envs[ep..ee];
            ep = ee + 1;
            input.append(name); input.push(0);
            var v: u8[>..] = [];
            if env(name, v) { input.append(v[..]); input.push(0); }
        }
    }
    var kh:     u8[>..] = []; fs_klang_home(kh);
    var kh_abs: u8[>..] = []; fs_abs_path(kh[..], kh_abs);
    out.append(kh_abs[..]);
    if out.len > 0 && out[out.len - 1] != '/' { out.push('/'); }
    out.append("build/native/v1-");
    sh_sha256_hex(input[..], out);
}

fn bd_write_klang_header(dir: const u8[:], err: u8[>..]&) -> bool {
    var path: u8[>..] = [];
    path.append(dir); path.append("/include/klang.h");
    var hdr: u8[>..] = [];
    sh_klang_header(hdr);
    if !fs_write_file_if_changed(path[..], hdr[..]) {
        err.append("cannot write ");
        err.append(path[..]);
        return false;
    }
    true
}

// Returns: 1 = ok, 0 = build failed (already printed), -1 = fatal error in `err`.
fn bd_build_cmake_part(pkg: i64, tc: ShTc, tc_str: const u8[:], opts: ShBuildOpts,
                       msgs_to_stderr: bool, wantjit: bool, externs_nul: const u8[:],
                       nb_dir:         const u8[:], nb_rsp: const u8[:], nb_deps: const u8[:],
                       err: u8[>..]&) -> i64 {
    let p = g_pl_pkgs[pkg];
    let pname = pl_slice(p.name);
    let cm_target = pl_slice(p.cmake_target);
    var root: u8[>..] = [];
    sh_pkg_dir(if p.root.len == 0 { "." } else { pl_slice(p.root) }, root);
    if root.len > 1 { root.pop(); }

    var cmake: u8[>..] = [];
    sh_tc_cmake_path(cmake);
    if cmake.len == 0 {
        err.append("cannot find `cmake` on PATH, needed to build the C part of the package ");
        err.append(pname);
        err.append(" (target ");
        err.append(cm_target);
        err.append(" of ");
        err.append(root[..]);
        err.append("/CMakeLists.txt). Install CMake 3.20 or later.");
        return -1;
    }
    if fs_is_win() { let _ = sh_tc_import_vcvars(false, !opts.dryrun); }

    var wrapper:     u8[>..] = []; wrapper.append(nb_dir); wrapper.append("/wrapper");
    var builddir:    u8[>..] = []; builddir.append(nb_dir); builddir.append("/cmake");
    var symsrc:      u8[>..] = []; symsrc.append(nb_dir); symsrc.append("/k_symbols.c");
    var probesrc:    u8[>..] = []; probesrc.append(nb_dir); probesrc.append("/k_linkprobe.c");
    var cm_outdir:   u8[>..] = []; sh_pkg_forward_slashes(nb_dir, cm_outdir);
    var cm_incdir:   u8[>..] = []; cm_incdir.append(cm_outdir[..]); cm_incdir.append("/include");
    var cm_symsrc:   u8[>..] = []; sh_pkg_forward_slashes(symsrc[..], cm_symsrc);
    var cm_probesrc: u8[>..] = []; sh_pkg_forward_slashes(probesrc[..], cm_probesrc);
    var jitname:     u8[>..] = "k_jit_"; jitname.append(pname);

    var lists: u8[>..] = "# Generated by the K compiler for the package ";
    lists.append(pname);
    lists.append(". Do not edit.\ncmake_minimum_required(VERSION 3.20)\nproject(k_pkg_");
    lists.append(pname);
    lists.append(" C)\ninclude(CheckLanguage)\ncheck_language(CXX)\nif(CMAKE_CXX_COMPILER)\n    enable_language(CXX)\nendif()\nif(APPLE)\n    check_language(OBJC)\n    if(CMAKE_OBJC_COMPILER)\n        enable_language(OBJC)\n    endif()\n    check_language(OBJCXX)\n    if(CMAKE_OBJCXX_COMPILER)\n        enable_language(OBJCXX)\n    endif()\nendif()\nset(CMAKE_MSVC_RUNTIME_LIBRARY \"MultiThreaded\")\nset(CMAKE_POSITION_INDEPENDENT_CODE ON)\ninclude_directories(\"");
    lists.append(cm_incdir[..]);
    lists.append("\")\nadd_subdirectory(\"");
    lists.append(root[..]);
    lists.append("\" pkg EXCLUDE_FROM_ALL)\nif(NOT TARGET ");
    lists.append(cm_target);
    lists.append(")\n    message(FATAL_ERROR \"the package ");
    lists.append(pname);
    lists.append("'s sidecar names the CMake target ");
    lists.append(cm_target);
    lists.append(", which ");
    lists.append(root[..]);
    lists.append("/CMakeLists.txt does not define\")\nendif()\nadd_library(");
    lists.append(jitname[..]);
    lists.append(" SHARED \"");
    lists.append(cm_symsrc[..]);
    lists.append("\")\ntarget_link_libraries(");
    lists.append(jitname[..]);
    lists.append(" PRIVATE ");
    lists.append(cm_target);
    lists.append(")\nset_target_properties(");
    lists.append(jitname[..]);
    lists.append(" PROPERTIES PREFIX \"\" OUTPUT_NAME \"");
    lists.append(jitname[..]);
    lists.append("\"\n    LIBRARY_OUTPUT_DIRECTORY \"");
    lists.append(cm_outdir[..]);
    lists.append("\" RUNTIME_OUTPUT_DIRECTORY \"");
    lists.append(cm_outdir[..]);
    lists.append("\"\n    LIBRARY_OUTPUT_DIRECTORY_RELEASE \"");
    lists.append(cm_outdir[..]);
    lists.append("\" RUNTIME_OUTPUT_DIRECTORY_RELEASE \"");
    lists.append(cm_outdir[..]);
    lists.append("\")\nadd_executable(k_linkprobe \"");
    lists.append(cm_probesrc[..]);
    lists.append("\")\ntarget_link_libraries(k_linkprobe PRIVATE ");
    lists.append(cm_target);
    lists.append(")\n");

    if !opts.dryrun {
        var sym_code: u8[>..] = [];
        sh_native_symbol_table(pname, externs_nul, sym_code);
        if !fs_write_file_if_changed(symsrc[..], sym_code[..]) ||
           !fs_write_file_if_changed(probesrc[..], "/* Its link line is the package's link closure. */\nint main(void) { return 0; }\n") {
            err.append("cannot write into ");
            err.append(nb_dir);
            return -1;
        }
        var w_cml: u8[>..] = [];
        w_cml.append(wrapper[..]); w_cml.append("/CMakeLists.txt");
        if !fs_write_file_if_changed(w_cml[..], lists[..]) {
            err.append("cannot write into ");
            err.append(wrapper[..]);
            return -1;
        }
        var qfile: u8[>..] = [];
        qfile.append(builddir[..]); qfile.append("/.cmake/api/v1/query/codemodel-v2");
        let _ = fs_write_making_dirs(qfile[..], "");
    }

    var argv: u8[>..] = [];
    argv.append(cmake[..]); argv.push(0);
    argv.append("-S\0"); argv.append(wrapper[..]); argv.push(0);
    argv.append("-B\0"); argv.append(builddir[..]); argv.push(0);
    argv.append("-DCMAKE_BUILD_TYPE=Release\0");
    var ninja: u8[>..] = [];
    sh_tc_ninja_path(ninja);
    let cxx_c = if tc.cxx_l > 0 { bd_tc_cxx(tc, tc_str) } else { bd_tc_cc(tc, tc_str) };
    if ninja.len > 0 {
        argv.append("-G\0Ninja\0-DCMAKE_MAKE_PROGRAM="); argv.append(ninja[..]); argv.push(0);
        argv.append("-DCMAKE_C_COMPILER="); argv.append(bd_tc_cc(tc, tc_str)); argv.push(0);
        argv.append("-DCMAKE_CXX_COMPILER="); argv.append(cxx_c); argv.push(0);
    } else if fs_is_win() {
        if sh_bytes_eq(bd_tc_name(tc, tc_str), "clang-cl") {
            argv.append("-T\0ClangCL\0");
        }
    } else {
        argv.append("-DCMAKE_C_COMPILER="); argv.append(bd_tc_cc(tc, tc_str)); argv.push(0);
        argv.append("-DCMAKE_CXX_COMPILER="); argv.append(cxx_c); argv.push(0);
    }
    if nb_deps.len > 0 {
        argv.append("-DFETCHCONTENT_BASE_DIR="); argv.append(nb_deps); argv.push(0);
    }
    let cm_opts = pl_slice(p.cmake_options);
    var op: i64 = 0;
    while op < cm_opts.len {
        let oe = sh_find_byte(cm_opts, op, 0);
        if oe < 0 { break; }
        argv.append("-D"); argv.append(cm_opts[op..oe]); argv.push(0);
        op = oe + 1;
    }
    if opts.offline { argv.append("-DFETCHCONTENT_FULLY_DISCONNECTED=ON\0"); }

    var configured: u8[>..] = [];
    configured.append(builddir[..]); configured.append("/klang-configured.txt");
    var argvtext: u8[>..] = [];
    var ap:       i64     = 0;
    while ap < argv.len {
        let ae = sh_find_byte(argv[..], ap, 0);
        if ae < 0 { break; }
        argvtext.append(argv[ap..ae]);
        argvtext.push('\n');
        ap = ae + 1;
    }
    var have: u8[>..] = [];
    let _ = read_file(configured[..], have);
    if opts.dryrun || !sh_bytes_eq(have[..], argvtext[..]) {
        if !opts.dryrun {
            let _ = delete_file(configured[..]);
            var cc_txt: u8[>..] = []; cc_txt.append(builddir[..]); cc_txt.append("/CMakeCache.txt");
            let _ = delete_file(cc_txt[..]);
            var cf_dir: u8[>..] = []; cf_dir.append(builddir[..]); cf_dir.append("/CMakeFiles");
            fs_remove_all(cf_dir[..]);
        }
        var cwhat: u8[>..] = "configuring the package ";
        cwhat.append(pname); cwhat.append(" with CMake");
        var clog: u8[>..] = []; clog.append(nb_dir); clog.append("/cmake-configure.log");
        if !bd_run(opts, msgs_to_stderr, argv[..], cwhat[..], clog[..], true) { return 0; }
        if !opts.dryrun && !fs_write_making_dirs(configured[..], argvtext[..]) {
            err.append("cannot write ");
            err.append(configured[..]);
            return -1;
        }
    }

    var build_argv: u8[>..] = [];
    build_argv.append(cmake[..]); build_argv.push(0);
    build_argv.append("--build\0"); build_argv.append(builddir[..]); build_argv.push(0);
    build_argv.append("--config\0Release\0--target\0k_linkprobe\0");
    if wantjit { build_argv.append(jitname[..]); build_argv.push(0); }
    var bwhat: u8[>..] = "building the package ";
    bwhat.append(pname); bwhat.append(" with CMake");
    var blog: u8[>..] = []; blog.append(nb_dir); blog.append("/cmake-build.log");
    if !bd_run(opts, msgs_to_stderr, build_argv[..], bwhat[..], blog[..], true) { return 0; }
    if opts.dryrun { return 1; }

    var closure: u8[>..] = [];
    if !sh_native_cmake_link_closure(builddir[..], "k_linkprobe", closure) {
        err.append(closure[..]);
        return -1;
    }
    var rsp: u8[>..] = [];
    let is_msvc = sh_bytes_eq(bd_tc_style(tc, tc_str), "msvc");
    var cp: i64 = 0;
    while cp < closure.len {
        let ce = sh_find_byte(closure[..], cp, 0);
        if ce < 0 { break; }
        let item = closure[cp..ce];
        cp = ce + 1;
        if is_msvc {
            if sh_find_byte(item, 0, ' ') >= 0 {
                rsp.push('"'); rsp.append(item); rsp.push('"');
            } else {
                rsp.append(item);
            }
            rsp.push('\n');
        } else {
            rsp.push('"');
            for k in 0..item.len {
                if item[k] == '\\' || item[k] == '"' { rsp.push('\\'); }
                rsp.push(item[k]);
            }
            rsp.append("\"\n");
        }
    }
    if !fs_write_file_if_changed(nb_rsp, rsp[..]) {
        err.append("cannot write ");
        err.append(nb_rsp);
        return -1;
    }
    1
}

fn bd_files_hash(paths_nul: const u8[:], out: u8[>..]&) {
    var input: u8[>..] = "native-source-contents-v1\n";
    var pos:   i64     = 0;
    while pos < paths_nul.len {
        let end = sh_find_byte(paths_nul, pos, 0);
        if end < 0 { break; }
        let p = paths_nul[pos..end];
        pos = end + 1;
        input.append(p); input.push(0);
        var fh: u8[>..] = [];
        if bd_sha256_file(p, fh) { input.append(fh[..]); } else { input.append("missing"); }
        input.push(0);
    }
    sh_sha256_hex(input[..], out);
}

fn bd_save_dependencies(style: const u8[:], source: const u8[:], object: const u8[:],
                        logfile: const u8[:], depfile: const u8[:], err: u8[>..]&) -> bool {
    var raw_deps: u8[>..] = [];
    var ok = false;
    if sh_bytes_eq(style, "msvc") {
        ok = sh_native_msvc_deps(logfile, raw_deps);
    } else {
        var dtext: u8[>..] = [];
        if read_file(depfile, dtext) && dtext.len > 0 {
            ok = sh_native_make_deps(dtext[..], raw_deps);
        }
    }
    if !ok {
        err.append("cannot record native header dependencies for ");
        err.append(object);
        return false;
    }
    var abs_deps: u8[>..] = [];
    var pos:      i64     = 0;
    while pos < raw_deps.len {
        let end = sh_find_byte(raw_deps[..], pos, 0);
        if end < 0 { break; }
        var a: u8[>..] = [];
        fs_abs_path(raw_deps[pos..end], a);
        abs_deps.append(a[..]);
        abs_deps.push(0);
        pos = end + 1;
    }
    var src_abs: u8[>..] = [];
    fs_abs_path(source, src_abs);
    abs_deps.append(src_abs[..]);
    abs_deps.push(0);
    var sorted: u8[>..] = [];
    sh_nul_sort_dedup(abs_deps[..], sorted);

    var text: u8[>..] = [];
    pos = 0;
    while pos < sorted.len {
        let end = sh_find_byte(sorted[..], pos, 0);
        if end < 0 { break; }
        let d = sorted[pos..end];
        pos = end + 1;
        sh_append_i64(text, d.len);
        text.push(':');
        text.append(d);
        text.push('\n');
    }
    if !fs_write_file_if_changed(depfile, text[..]) {
        err.append("cannot record native header dependencies for ");
        err.append(object);
        return false;
    }
    true
}

fn bd_dependencies_hash(depfiles_nul: const u8[:], out: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    var pos: i64     = 0;
    while pos < depfiles_nul.len {
        let end = sh_find_byte(depfiles_nul, pos, 0);
        if end < 0 { break; }
        var text: u8[>..] = [];
        if !read_file(depfiles_nul[pos..end], text) { return false; }
        if !sh_native_read_deps(text[..], raw) { return false; }
        pos = end + 1;
    }
    var deps: u8[>..] = [];
    sh_nul_sort_dedup(raw[..], deps);
    var input: u8[>..] = "native-header-dependencies-v1\n";
    pos = 0;
    while pos < deps.len {
        let end = sh_find_byte(deps[..], pos, 0);
        if end < 0 { break; }
        let p = deps[pos..end];
        pos = end + 1;
        input.append(p); input.push(0);
        var fh: u8[>..] = [];
        if bd_sha256_file(p, fh) { input.append(fh[..]); } else { input.append("missing"); }
        input.push(0);
    }
    sh_sha256_hex(input[..], out);
    true
}

fn bd_native_shared_output(root: const u8[:]) -> bool {
    if root.len == 0 || stat_kind(root, false) != 2 { return false; }
    var dirs:  u8[>..]  = [];
    var d_off: i64[>..] = [];
    var d_len: i64[>..] = [];
    d_off.push(0); d_len.push(root.len); dirs.append(root);
    while d_off.len > 0 {
        let off = d_off.pop();
        let len = d_len.pop();
        var entries: u8[>..] = [];
        if !list_dir(dirs[off..(off + len)], entries) { continue; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                let name = entries[pos..end];
                var child: u8[>..] = [];
                fs_join_path(dirs[off..(off + len)], name, child);
                let ck = stat_kind(child[..], false);
                if ck == 2 {
                    d_off.push(dirs.len); d_len.push(child.len); dirs.append(child[..]);
                } else if ck != 0 {
                    if sh_ends_with(name, ".dll") || sh_ends_with(name, ".dylib") ||
                       sh_ends_with(name, ".so") || sh_find_sub(name, 0, ".so.") >= 0 {
                        return true;
                    }
                }
            }
            pos = end + 1;
        }
    }
    false
}

fn bd_make_native_stamp(entry: const u8[:], tc_id: const u8[:], inputs_nul: const u8[:],
                        sidecartext: const u8[:], externtext: const u8[:],
                        deps_val: const u8[:], out: u8[>..]&) {
    if entry.len > 0 {
        out.append(fs_filename_of(entry));
        out.push('\n');
        return;
    }
    out.append("native-local-v2\n");
    out.append(tc_id); out.push('\n');
    bd_files_hash(inputs_nul, out); out.push('\n');
    sh_sha256_hex(sidecartext, out); out.push('\n');
    sh_sha256_hex(externtext, out); out.push('\n');
    var kh: u8[>..] = [];
    sh_klang_header(kh);
    sh_sha256_hex(kh[..], out); out.push('\n');
    out.append(deps_val); out.push('\n');
}

// Returns: 1 = ok, 0 = build failed (already printed), -1 = fatal error in `err`.
fn sh_build_native_part(pkg: i64, rootfile: const u8[:], tc: ShTc, tc_str: const u8[:],
                        prog_opts: ShBuildOpts, msgs_to_stderr: bool, wantjit: bool,
                        rsp_out:   u8[>..]&, jitlib_out: u8[>..]&,
                        lease_handle_out: i64&, err: u8[>..]&) -> i64 {
    lease_handle_out = -1;
    let p = g_pl_pkgs[pkg];
    let pname = pl_slice(p.name);
    var opts = prog_opts;
    opts.debug = opts.debug && pkg == 0 && p.cmake_target.len == 0;

    var inputs_nul: u8[>..] = [];
    inputs_nul.append(pl_slice(p.csources));
    var sc_abs: u8[>..] = [];
    fs_abs_path(pl_slice(p.sidecar), sc_abs);
    sh_pkg_forward_slashes(sc_abs[..], inputs_nul);
    inputs_nul.push(0);

    var sidecartext: u8[>..] = [];
    let _ = read_file(pl_slice(p.sidecar), sidecartext);

    var externs_nul: u8[>..] = [];
    bd_native_extern_names(pkg, externs_nul);
    var externtext: u8[>..] = [];
    var ep:         i64     = 0;
    while ep < externs_nul.len {
        let ee = sh_find_byte(externs_nul[..], ep, 0);
        if ee < 0 { break; }
        externtext.append(externs_nul[ep..ee]);
        externtext.push('\n');
        ep = ee + 1;
    }

    var entry: u8[>..] = [];
    bd_locked_native_entry(pkg, tc, tc_str, opts, wantjit, sidecartext[..], externtext[..], entry);
    var dir: u8[>..] = [];
    if entry.len == 0 {
        bd_native_build_dir(pkg, rootfile, tc, tc_str, opts.debug, dir);
    } else {
        dir.append(entry[..]);
        dir.append("/output");
    }
    let style = bd_tc_style(tc, tc_str);
    let is_msvc = sh_bytes_eq(style, "msvc");

    rsp_out.append(dir[..]); rsp_out.append("/link-"); rsp_out.append(style); rsp_out.append(".rsp");
    jitlib_out.append(dir[..]); jitlib_out.append("/k_jit_"); jitlib_out.append(pname);
    jitlib_out.append(if fs_is_win() { ".dll" } else if fs_is_macos() { ".dylib" } else { ".so" });

    var nb_deps: u8[>..] = [];
    if entry.len > 0 && p.cmake_target.len > 0 {
        nb_deps.append(entry[..]); nb_deps.append("/dependencies");
    }
    if entry.len > 0 && !opts.dryrun {
        let eparent = fs_parent_of(entry[..]);
        if eparent.len > 0 && !fs_make_dirs(eparent) {
            err.append("cannot create ");
            err.append(eparent);
            return -1;
        }
        var lp: u8[>..] = [];
        lp.append(entry[..]); lp.append(".lock");
        let lkh = klang_sh_host_lock_acquire(lp[..], "waiting for native cache pruning", 1);
        if lkh < 0 {
            fs_read_host_err(err);
            return -1;
        }
        lease_handle_out = lkh;
    }

    var depfiles_nul: u8[>..] = [];
    if entry.len == 0 && p.cmake_target.len == 0 {
        let csrcs = pl_slice(p.csources);
        var sp: i64 = 0;
        while sp < csrcs.len {
            let se = sh_find_byte(csrcs, sp, 0);
            if se < 0 { break; }
            let src = csrcs[sp..se];
            sp = se + 1;
            depfiles_nul.append(dir[..]); depfiles_nul.push('/');
            depfiles_nul.append(fs_path_stem(src)); depfiles_nul.push('-');
            fs_fnv1a_hex8(src, depfiles_nul);
            depfiles_nul.append(if is_msvc { ".obj.d" } else { ".o.d" });
            depfiles_nul.push(0);
        }
    }

    var dep_hash: u8[>..] = [];
    var has_deps = false;
    if depfiles_nul.len == 0 {
        dep_hash.append("managed\n");
        has_deps = true;
    } else {
        has_deps = bd_dependencies_hash(depfiles_nul[..], dep_hash);
    }
    var made: u8[>..] = [];
    bd_make_native_stamp(entry[..], bd_tc_id(tc, tc_str), inputs_nul[..], sidecartext[..],
                         externtext[..], if has_deps { dep_hash[..] } else { "unread" }, made);
    var aotstamp:  u8[>..] = []; aotstamp.append(made[..]); aotstamp.append("aot\n");
    var jitstamp:  u8[>..] = []; jitstamp.append(made[..]); jitstamp.append("jit\n");
    var stampfile: u8[>..] = []; stampfile.append(dir[..]); stampfile.append("/stamp");

    let always_cmake = p.cmake_target.len > 0 && p.cachekey.len == 0;
    var have: u8[>..] = [];
    let _ = read_file(stampfile[..], have);
    if !opts.dryrun && !always_cmake &&
       (sh_bytes_eq(have[..], jitstamp[..]) || (!wantjit && sh_bytes_eq(have[..], aotstamp[..]))) &&
       stat_kind(rsp_out[..], true) != 0 && (!wantjit || stat_kind(jitlib_out[..], true) != 0) {
        return 1;
    }

    var build_lk: i64 = -1;
    if !opts.dryrun {
        if !fs_make_dirs(dir[..]) {
            err.append("cannot create ");
            err.append(dir[..]);
            return -1;
        }
        var blpath:   u8[>..] = []; blpath.append(dir[..]); blpath.append("/build.lock");
        var wait_msg: u8[>..] = "waiting for another klang building the package ";
        wait_msg.append(pname); wait_msg.append("'s C");
        build_lk = klang_sh_host_lock_acquire(blpath[..], wait_msg[..], 0);
        if build_lk < 0 {
            fs_read_host_err(err);
            return -1;
        }
    }
    defer if build_lk >= 0 { klang_sh_host_lock_release(build_lk); }

    if !opts.dryrun {
        if depfiles_nul.len > 0 {
            dep_hash.clear();
            has_deps = bd_dependencies_hash(depfiles_nul[..], dep_hash);
            made.clear();
            bd_make_native_stamp(entry[..], bd_tc_id(tc, tc_str), inputs_nul[..], sidecartext[..],
                                 externtext[..], if has_deps { dep_hash[..] } else { "unread" }, made);
            aotstamp.clear(); aotstamp.append(made[..]); aotstamp.append("aot\n");
            jitstamp.clear(); jitstamp.append(made[..]); jitstamp.append("jit\n");
        }
        have.clear();
        let _ = read_file(stampfile[..], have);
        if !always_cmake &&
           (sh_bytes_eq(have[..], jitstamp[..]) || (!wantjit && sh_bytes_eq(have[..], aotstamp[..]))) &&
           stat_kind(rsp_out[..], true) != 0 && (!wantjit || stat_kind(jitlib_out[..], true) != 0) {
            return 1;
        }
    }

    var step_msg: u8[>..] = "building the package ";
    step_msg.append(pname); step_msg.append("'s C");
    if p.cmake_target.len > 0 { step_msg.append(" with CMake"); }
    klang_sh_host_progress_step_begin(step_msg[..], if opts.dryrun { 0 } else { 1 });
    defer klang_sh_host_progress_step_end();

    if !opts.dryrun && !bd_write_klang_header(dir[..], err) { return -1; }

    if p.cmake_target.len > 0 {
        let cmrc = bd_build_cmake_part(pkg, tc, tc_str, opts, msgs_to_stderr, wantjit,
                                       externs_nul[..], dir[..], rsp_out[..], nb_deps[..], err);
        if cmrc <= 0 { return cmrc; }
        if !opts.dryrun && entry.len > 0 && !wantjit &&
           (bd_native_shared_output(dir[..]) || bd_native_shared_output(nb_deps[..])) {
            var marker: u8[>..] = [];
            marker.append(dir[..]); marker.append("/aot-runtime-dependencies");
            if !fs_write_file_if_changed(marker[..], "retained for AOT runtime use\n") {
                err.append("cannot publish ");
                err.append(marker[..]);
                return -1;
            }
        }
        if !opts.dryrun && !fs_write_file_if_changed(stampfile[..], if wantjit { jitstamp[..] } else { aotstamp[..] }) {
            err.append("cannot publish ");
            err.append(stampfile[..]);
            return -1;
        }
        return 1;
    }

    let objectsbuilt = (sh_bytes_eq(have[..], aotstamp[..]) || sh_bytes_eq(have[..], jitstamp[..])) &&
                       stat_kind(rsp_out[..], true) != 0 && (depfiles_nul.len == 0 || has_deps);
    var flags_nul: u8[>..] = [];
    let ipfx: const u8[:] = if is_msvc { "/I" } else { "-I" };
    let dpfx: const u8[:] = if is_msvc { "/D" } else { "-D" };
    let cincs = pl_slice(p.cincludes);
    var ip: i64 = 0;
    while ip < cincs.len {
        let ie = sh_find_byte(cincs, ip, 0);
        if ie < 0 { break; }
        flags_nul.append(ipfx); flags_nul.append(cincs[ip..ie]); flags_nul.push(0);
        ip = ie + 1;
    }
    flags_nul.append(ipfx); flags_nul.append(dir[..]); flags_nul.append("/include\0");
    let cdefs = pl_slice(p.cdefines);
    ip = 0;
    while ip < cdefs.len {
        let ie = sh_find_byte(cdefs, ip, 0);
        if ie < 0 { break; }
        flags_nul.append(dpfx); flags_nul.append(cdefs[ip..ie]); flags_nul.push(0);
        ip = ie + 1;
    }
    flags_nul.append(if is_msvc { pl_slice(p.cflags_msvc) } else { pl_slice(p.cflags_cc) });
    if !fs_is_win() && !is_msvc && !opts.wasi {
        flags_nul.append("-fPIC\0");
    }

    var objects_nul: u8[>..] = [];
    let csrcs = pl_slice(p.csources);
    var sp: i64 = 0;
    while sp < csrcs.len {
        let se = sh_find_byte(csrcs, sp, 0);
        if se < 0 { break; }
        let src = csrcs[sp..se];
        sp = se + 1;
        var base: u8[>..] = [];
        base.append(dir[..]); base.push('/');
        base.append(fs_path_stem(src)); base.push('-');
        fs_fnv1a_hex8(src, base);
        var obj: u8[>..] = []; obj.append(base[..]); obj.append(if is_msvc { ".obj" } else { ".o" });
        var log: u8[>..] = []; log.append(base[..]); log.append(".cc.log");
        var dep: u8[>..] = []; dep.append(obj[..]); dep.append(".d");
        if !objectsbuilt {
            var what: u8[>..] = "compiling ";
            what.append(src); what.append(" for the package "); what.append(pname);
            if !bd_compile_object(tc, tc_str, opts, msgs_to_stderr, src, obj[..], what[..],
                                  log[..], flags_nul[..], true, dep[..]) {
                let _ = delete_file(dep[..]);
                return 0;
            }
            if !opts.dryrun && !bd_save_dependencies(style, src, obj[..], log[..], dep[..], err) {
                return -1;
            }
        }
        objects_nul.append(obj[..]);
        objects_nul.push(0);
    }

    var libs_nul: u8[>..] = [];
    let clibs = pl_slice(p.clibs);
    ip = 0;
    while ip < clibs.len {
        let ie = sh_find_byte(clibs, ip, 0);
        if ie < 0 { break; }
        bd_lib_flag(style, clibs[ip..ie], libs_nul);
        libs_nul.push(0);
        ip = ie + 1;
    }

    var rsp: u8[>..] = [];
    var op:  i64     = 0;
    while op < objects_nul.len {
        let oe = sh_find_byte(objects_nul[..], op, 0);
        if oe < 0 { break; }
        rsp.push('"');
        if fs_is_win() { sh_pkg_forward_slashes(objects_nul[op..oe], rsp); }
        else { rsp.append(objects_nul[op..oe]); }
        rsp.append("\"\n");
        op = oe + 1;
    }
    op = 0;
    while op < libs_nul.len {
        let oe = sh_find_byte(libs_nul[..], op, 0);
        if oe < 0 { break; }
        rsp.append(libs_nul[op..oe]);
        rsp.push('\n');
        op = oe + 1;
    }
    if !opts.dryrun && !fs_write_file_if_changed(rsp_out[..], rsp[..]) {
        err.append("cannot write ");
        err.append(rsp_out[..]);
        return -1;
    }

    if wantjit {
        var symsrc: u8[>..] = []; symsrc.append(dir[..]); symsrc.append("/k_symbols.c");
        var symobj: u8[>..] = []; symobj.append(dir[..]); symobj.append(if is_msvc { "/k_symbols.obj" } else { "/k_symbols.o" });
        if !opts.dryrun {
            var sym_code: u8[>..] = [];
            sh_native_symbol_table(pname, externs_nul[..], sym_code);
            if !fs_write_making_dirs(symsrc[..], sym_code[..]) {
                err.append("cannot write ");
                err.append(symsrc[..]);
                return -1;
            }
        }
        var symflags: u8[>..] = [];
        symflags.append(if is_msvc { "/w\0" } else { "-w\0" });
        if !fs_is_win() && !is_msvc && !opts.wasi { symflags.append("-fPIC\0"); }
        var swhat: u8[>..] = "compiling the symbol table of the package "; swhat.append(pname);
        var slog:  u8[>..] = []; slog.append(dir[..]); slog.append("/k_symbols.cc.log");
        if !bd_compile_object(tc, tc_str, opts, msgs_to_stderr, symsrc[..], symobj[..], swhat[..],
                              slog[..], symflags[..], true, "") {
            return 0;
        }
        objects_nul.append(symobj[..]); objects_nul.push(0);
        var jwhat: u8[>..] = "building the package "; jwhat.append(pname); jwhat.append("'s library for the JIT");
        var jlog:  u8[>..] = []; jlog.append(dir[..]); jlog.append("/jit.cc.log");
        if !bd_link_shared(tc, tc_str, opts, msgs_to_stderr, objects_nul[..], libs_nul[..],
                           jitlib_out[..], dir[..], jlog[..], jwhat[..]) {
            return 0;
        }
    }

    if depfiles_nul.len > 0 && !opts.dryrun {
        var built: u8[>..] = [];
        if !bd_dependencies_hash(depfiles_nul[..], built) {
            err.append("cannot read native dependencies for the package ");
            err.append(pname);
            return -1;
        }
        made.clear();
        bd_make_native_stamp(entry[..], bd_tc_id(tc, tc_str), inputs_nul[..], sidecartext[..],
                             externtext[..], built[..], made);
        aotstamp.clear(); aotstamp.append(made[..]); aotstamp.append("aot\n");
        jitstamp.clear(); jitstamp.append(made[..]); jitstamp.append("jit\n");
        var recheck: u8[>..] = [];
        if !bd_dependencies_hash(depfiles_nul[..], recheck) || !sh_bytes_eq(recheck[..], built[..]) {
            err.append("native inputs changed while publishing the package ");
            err.append(pname);
            return -1;
        }
    }
    if !opts.dryrun && !fs_write_file_if_changed(stampfile[..], if wantjit { jitstamp[..] } else { aotstamp[..] }) {
        err.append("cannot publish ");
        err.append(stampfile[..]);
        return -1;
    }
    1
}
