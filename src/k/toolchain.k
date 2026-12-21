// Stage-1 self-hosted K implementation of toolchain banner parsing, `k toolchain`
// reporting, and `k cache` stats/prune/clean-all reporting
// (formerly in `src/toolchain.h`, `src/artifact_cache.h`, and `src/main.cpp`).

import std;
import os;
import .strutil;
import .fsutil;
import .buildfile;
import .builtin;
import .cli_diag;

fn sh_tc_first_line(text: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < text.len {
        var end = sh_find_byte(text, i, '\n');
        if end < 0 { end = text.len; }
        var trim = end;
        while trim > i && (text[trim - 1] == '\r' || text[trim - 1] == ' ') { trim--; }
        if trim > i {
            out.append(text[i..trim]);
            return;
        }
        i = end + 1;
    }
}

fn sh_tc_version_in(line: const u8[:], out: u8[>..]&) {
    var lower: u8[>..] = [];
    for i in line.len {
        lower.push(sh_to_lower(line[i]));
    }
    let at = sh_find_sub(lower[..], 0, "version ");
    if at >= 0 {
        let start = at + 8;
        var end = start;
        while end < line.len && line[end] != ' ' && line[end] != '\t' && line[end] != ',' {
            end++;
        }
        out.append(line[start..end]);
        return;
    }
    var sp: i64 = -1;
    for i in line.len {
        if line[i] == ' ' { sp = i; }
    }
    if sp < 0 { out.append(line); }
    else { out.append(line[sp + 1..]); }
}

// First ASCII dotted version `[0-9]+(\.[0-9]+)+` in a possibly localized MSVC banner.
fn sh_tc_msvc_version_in(banner: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < banner.len {
        if sh_is_digit(banner[i]) {
            let start = i;
            while i < banner.len && sh_is_digit(banner[i]) { i += 1; }
            var dots: i64 = 0;
            while i + 1 < banner.len && banner[i] == '.' && sh_is_digit(banner[i + 1]) {
                dots += 1;
                i += 1;
                while i < banner.len && sh_is_digit(banner[i]) { i += 1; }
            }
            if dots > 0 {
                out.append(banner[start..i]);
                return;
            }
        } else {
            i += 1;
        }
    }
}

fn sh_tc_lower_no_exe(name: const u8[:], out: u8[>..]&) {
    var tmp: u8[>..] = [];
    for i in name.len {
        tmp.push(sh_to_lower(name[i]));
    }
    if tmp.len > 4 && tmp[tmp.len - 4..] == ".exe" {
        out.append(tmp[..tmp.len - 4]);
    } else {
        out.append(tmp[..]);
    }
}

fn sh_tc_driver_kind_from_banner(banner: const u8[:], out: u8[>..]&) {
    var lower: u8[>..] = [];
    for i in banner.len {
        lower.push(sh_to_lower(banner[i]));
    }
    if sh_contains(lower[..], "clang") {
        out.append("clang");
    } else if sh_contains(lower[..], "gcc") || sh_contains(lower[..], "free software foundation") {
        out.append("gcc");
    } else {
        out.append("cc");
    }
}

fn sh_tc_append_json_tool(out: u8[>..]&, path: const u8[:], version: const u8[:]) {
    if path.len == 0 {
        out.append("null");
        return;
    }
    out.append("{\"path\": ");
    sh_append_json_quoted(out, path);
    out.append(", \"version\": ");
    sh_append_json_quoted(out, version);
    out.push('}');
}

fn sh_tc_append_text_tool(out: u8[>..]&, label: const u8[:], path: const u8[:], version: const u8[:]) {
    out.append(label);
    if path.len == 0 {
        out.append("not found on PATH\n");
        return;
    }
    out.append(path);
    out.append(" (");
    out.append(version);
    out.append(")\n");
}

// Renders `k toolchain` (text or JSON) from a packed NUL-delimited payload:
// havecc("1"/"0"), name, style, cc, cxx, version, desc, id, how, ccwhy,
// cmake_path, cmake_ver, git_path, git_ver, home, builtin_count, builtins...
fn sh_tc_tools_report(packed: const u8[:], json_mode: bool, out: u8[>..]&) {
    var cur = ShCursor { pos: 0 };
    let hv0, hv1 = sh_cur_str(packed, cur);
    let havecc = packed[hv0..hv1] == "1";
    let n0, n1 = sh_cur_str(packed, cur);
    let s0, s1 = sh_cur_str(packed, cur);
    let cc0, cc1 = sh_cur_str(packed, cur);
    let cx0, cx1 = sh_cur_str(packed, cur);
    let v0, v1 = sh_cur_str(packed, cur);
    let d0, d1 = sh_cur_str(packed, cur);
    let id0, id1 = sh_cur_str(packed, cur);
    let hw0, hw1 = sh_cur_str(packed, cur);
    let why0, why1 = sh_cur_str(packed, cur);
    let cmp0, cmp1 = sh_cur_str(packed, cur);
    let cmv0, cmv1 = sh_cur_str(packed, cur);
    let gp0, gp1 = sh_cur_str(packed, cur);
    let gv0, gv1 = sh_cur_str(packed, cur);
    let hm0, hm1 = sh_cur_str(packed, cur);
    let bc0, bc1 = sh_cur_str(packed, cur);
    let bcount = sh_parse_i64_dec(packed[bc0..bc1]);

    let name = packed[n0..n1];
    let style = packed[s0..s1];
    let cc = packed[cc0..cc1];
    let cxx = packed[cx0..cx1];
    let ver = packed[v0..v1];
    let desc = packed[d0..d1];
    let id = packed[id0..id1];
    let how = packed[hw0..hw1];
    let ccwhy = packed[why0..why1];
    let cmake_p = packed[cmp0..cmp1];
    let cmake_v = packed[cmv0..cmv1];
    let git_p = packed[gp0..gp1];
    let git_v = packed[gv0..gv1];
    let home = packed[hm0..hm1];

    if json_mode {
        out.append("{\n");
        if havecc {
            out.append("  \"cc\": {\"name\": ");
            sh_append_json_quoted(out, name);
            out.append(", \"style\": ");
            sh_append_json_quoted(out, style);
            out.append(", \"path\": ");
            sh_append_json_quoted(out, cc);
            out.append(", \"cxx\": ");
            sh_append_json_quoted(out, cxx);
            out.append(", \"version\": ");
            sh_append_json_quoted(out, ver);
            out.append(", \"desc\": ");
            sh_append_json_quoted(out, desc);
            out.append(", \"id\": ");
            sh_append_json_quoted(out, id);
            out.append(", \"how\": ");
            sh_append_json_quoted(out, how);
            out.append("},\n");
        } else {
            out.append("  \"cc\": null,\n  \"cc_error\": ");
            sh_append_json_quoted(out, ccwhy);
            out.append(",\n");
        }
        out.append("  \"cmake\": ");
        sh_tc_append_json_tool(out, cmake_p, cmake_v);
        out.append(",\n  \"git\": ");
        sh_tc_append_json_tool(out, git_p, git_v);
        out.append(",\n  \"builtin\": [");
        for i in bcount {
            let b0, b1 = sh_cur_str(packed, cur);
            if i > 0 { out.append(", "); }
            sh_append_json_quoted(out, packed[b0..b1]);
        }
        out.append("],\n  \"home\": ");
        sh_append_json_quoted(out, home);
        out.append("\n}\n");
        return;
    }

    if havecc {
        out.append("C compiler:   ");
        out.append(desc);
        out.append(", found ");
        out.append(how);
        out.append("\n              ");
        out.append(cc);
        out.append("\nC++ compiler: ");
        out.append(if cxx.len == 0 { "none" } else { cxx });
        out.append("\nstyle:        ");
        out.append(style);
        out.append("\nid:           ");
        out.append(id);
        out.push('\n');
    } else {
        out.append("C compiler:   ");
        out.append(ccwhy);
        out.push('\n');
    }
    sh_tc_append_text_tool(out, "cmake:       ", cmake_p, cmake_v);
    sh_tc_append_text_tool(out, "git:         ", git_p, git_v);
    out.append("built in:     ");
    if bcount == 0 {
        out.append("no packages");
    } else {
        for i in bcount {
            let b0, b1 = sh_cur_str(packed, cur);
            if i > 0 { out.append(", "); }
            out.append(packed[b0..b1]);
        }
    }
    out.append("\nK_HOME:   ");
    out.append(home);
    out.push('\n');
}

// --- Artifact cache helpers & reports (`src/artifact_cache.h`, `main.cpp`) --

fn sh_cache_is_managed_entry(name: const u8[:], prefix: const u8[:]) -> bool {
    if name.len != prefix.len + 64 { return false; }
    if name[..prefix.len] != prefix { return false; }
    var i = prefix.len;
    while i < name.len {
        let c = name[i];
        if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) { return false; }
        i++;
    }
    return true;
}

// Payload: home, managed_runtime, managed_native, group_count, (name, bytes_dec)...
fn sh_cache_stats_report(packed: const u8[:], json_mode: bool, out: u8[>..]&) {
    var cur = ShCursor { pos: 0 };
    let h0, h1 = sh_cur_str(packed, cur);
    let r0, r1 = sh_cur_str(packed, cur);
    let n0, n1 = sh_cur_str(packed, cur);
    let gc0, gc1 = sh_cur_str(packed, cur);
    let home = packed[h0..h1];
    let runtime_s = packed[r0..r1];
    let native_s = packed[n0..n1];
    let gcount = sh_parse_i64_dec(packed[gc0..gc1]);

    var total: u64 = 0;
    if json_mode {
        out.append("{\"home\":");
        sh_append_json_quoted(out, home);
        out.append(",\"groups_bytes\":{");
        for i in gcount {
            let k0, k1 = sh_cur_str(packed, cur);
            let b0, b1 = sh_cur_str(packed, cur);
            let bv, _ = parse_uint(packed[b0..b1], 10);
            total += bv;
            if i > 0 { out.push(','); }
            sh_append_json_quoted(out, packed[k0..k1]);
            out.push(':');
            out.append(packed[b0..b1]);
        }
        out.append("},\"total_bytes\":");
        format(out, total);
        out.append(",\"managed_runtime_bytes\":");
        out.append(runtime_s);
        out.append(",\"managed_native_bytes\":");
        out.append(native_s);
        out.append("}\n");
        return;
    }

    out.append("K_HOME ");
    out.append(home);
    out.push('\n');
    for i in gcount {
        let k0, k1 = sh_cur_str(packed, cur);
        let b0, b1 = sh_cur_str(packed, cur);
        let bv, _ = parse_uint(packed[b0..b1], 10);
        total += bv;
        out.append(packed[k0..k1]);
        out.push(' ');
        out.append(packed[b0..b1]);
        out.append(" bytes\n");
    }
    out.append("total ");
    format(out, total);
    out.append(" bytes\nmanaged runtime ");
    out.append(runtime_s);
    out.append(" bytes\nmanaged native packages ");
    out.append(native_s);
    out.append(" bytes\n");
}

fn sh_cache_prune_report(home: const u8[:], budget: u64, before: u64, remaining: u64,
                         reclaimed: u64, in_use: u64, json_mode: bool, out: u8[>..]&) {
    let met = remaining <= budget;
    if !json_mode {
        out.append("managed artifacts ");
        format(out, before);
        out.append(" -> ");
        format(out, remaining);
        out.append(" bytes\nreclaimed ");
        format(out, reclaimed);
        out.append(" bytes, skipped in-use ");
        format(out, in_use);
        out.append(" bytes\nbudget ");
        format(out, budget);
        out.append(" bytes ");
        out.append(if met { "met\n" } else { "exceeded\n" });
        return;
    }
    out.append("{\"home\":");
    sh_append_json_quoted(out, home);
    out.append(",\"budget_bytes\":");
    format(out, budget);
    out.append(",\"before_bytes\":");
    format(out, before);
    out.append(",\"remaining_bytes\":");
    format(out, remaining);
    out.append(",\"reclaimed_bytes\":");
    format(out, reclaimed);
    out.append(",\"skipped_in_use_bytes\":");
    format(out, in_use);
    out.append(",\"budget_met\":");
    out.append(if met { "true" } else { "false" });
    out.append("}\n");
}

fn sh_cache_clean_all_report(home: const u8[:], before: u64, reclaimed: u64, after: u64,
                             json_mode: bool, out: u8[>..]&) {
    if json_mode {
        out.append("{\"home\":");
        sh_append_json_quoted(out, home);
        out.append(",\"all\":true,\"before_bytes\":");
        format(out, before);
        out.append(",\"reclaimed_bytes\":");
        format(out, reclaimed);
        out.append(",\"remaining_bytes\":");
        format(out, after);
        out.append("}\n");
        return;
    }
    out.append("cleaned ");
    out.append(home);
    out.append("/build: reclaimed ");
    format(out, reclaimed);
    out.append(" bytes (");
    format(out, after);
    out.append(" remaining)\n");
}

// --- Full C toolchain & tool discovery (replaces src/toolchain.h) -----------

var g_tc_vs_probed = false;
var g_tc_vs_dir: u8[>..] = [];

fn sh_tc_tool_version(path: const u8[:], arg1: const u8[:], out: u8[>..]&) {
    var argv: u8[>..] = [];
    argv.append(path); argv.push(0);
    if arg1.len > 0 { argv.append(arg1); argv.push(0); }
    argv.push(0);
    var pout: u8[>..] = [];
    let _, flags = fs_run_proc_capture(argv[..], 30000, 65536, pout);
    if (flags & 1) == 0 { return; }
    var fl: u8[>..] = [];
    sh_tc_first_line(pout[..], fl);
    sh_tc_version_in(fl[..], out);
}

fn sh_tc_find_tool(name: const u8[:], extra_dirs_nul: const u8[:], path_out: u8[>..]&, ver_out: u8[>..]&) {
    let _ = fs_find_on_path(name, path_out);
    var pos: i64 = 0;
    while path_out.len == 0 && pos < extra_dirs_nul.len {
        let nul = sh_find_byte(extra_dirs_nul, pos, 0);
        if nul < 0 { break; }
        let dir = extra_dirs_nul[pos..nul];
        pos = nul + 1;
        var cand: u8[>..] = [];
        cand.append(dir);
        cand.push('/');
        cand.append(name);
        if fs_is_win() { cand.append(".exe"); }
        if stat_kind(cand[..], true) != 0 {
            path_out.append(cand[..]);
            break;
        }
    }
    if path_out.len > 0 {
        sh_tc_tool_version(path_out[..], "--version", ver_out);
    }
}

fn sh_tc_vs_install_dir(out: u8[>..]&) {
    if !fs_is_win() { return; }
    if g_tc_vs_probed {
        out.append(g_tc_vs_dir[..]);
        return;
    }
    g_tc_vs_probed = true;
    var pf: u8[>..] = [];
    if !env("ProgramFiles(x86)", pf) || pf.len == 0 {
        pf.clear();
        pf.append("C:\\Program Files (x86)");
    }
    var vswhere: u8[>..] = [];
    vswhere.append(pf[..]);
    vswhere.append("\\Microsoft Visual Studio\\Installer\\vswhere.exe");
    if stat_kind(vswhere[..], true) == 0 { return; }
    var argv: u8[>..] = [];
    argv.append(vswhere[..]); argv.push(0);
    argv.append("-latest\0-prerelease\0-products\0*\0-property\0installationPath\0\0");
    var pout: u8[>..] = [];
    let code, flags = fs_run_proc_capture(argv[..], 30000, 16384, pout);
    if (flags & 1) != 0 && code == 0 {
        sh_tc_first_line(pout[..], g_tc_vs_dir);
    }
    out.append(g_tc_vs_dir[..]);
}

fn sh_tc_import_vcvars(refresh: bool, cache: bool) -> bool {
    if !fs_is_win() { return false; }
    var vs: u8[>..] = [];
    sh_tc_vs_install_dir(vs);
    if vs.len == 0 { return false; }
    var vcvars: u8[>..] = [];
    vcvars.append(vs[..]);
    vcvars.append("\\VC\\Auxiliary\\Build\\vcvars64.bat");
    if stat_kind(vcvars[..], true) == 0 { return false; }
    let mtime = stat_mtime(vcvars[..], true);
    var header: u8[>..] = [];
    header.append("# ");
    header.append(vcvars[..]);
    header.push(' ');
    sh_append_i64(header, mtime);
    header.push('\n');

    var kh: u8[>..] = [];
    fs_klang_home(kh);
    var h8: u8[>..] = [];
    fs_fnv1a_hex8(vcvars[..], h8);
    var cachefile: u8[>..] = [];
    cachefile.append(kh[..]);
    cachefile.append("/toolchain/vcvars64-");
    cachefile.append(h8[..]);
    cachefile.append(".env");

    var env_text: u8[>..] = [];
    var raw:      u8[>..] = [];
    if !refresh && read_file(cachefile[..], raw) && sh_starts_with(raw[..], header[..]) {
        env_text.append(raw[header.len..raw.len]);
    } else {
        var probe: u8[>..] = [];
        if !fs_make_temp_dir("k-vcvars-", probe) { return false; }
        defer fs_remove_all(probe[..]);
        var bat: u8[>..] = [];
        fs_join_path(probe[..], "vcvars64-probe.bat", bat);
        var bat_src: u8[>..] = [];
        bat_src.append("@echo off\r\ncall \"");
        bat_src.append(vcvars[..]);
        bat_src.append("\" >nul 2>&1\r\nset\r\n");
        if !fs_write_making_dirs(bat[..], bat_src[..]) { return false; }
        var argv: u8[>..] = [];
        argv.append("cmd.exe\0/c\0");
        argv.append(bat[..]); argv.push(0); argv.push(0);
        let code, flags = fs_run_proc_capture(argv[..], 60000, 1048576, env_text);
        if (flags & 1) == 0 || code != 0 { return false; }
        if cache {
            var to_save: u8[>..] = [];
            to_save.append(header[..]);
            to_save.append(env_text[..]);
            let _ = fs_write_making_dirs(cachefile[..], to_save[..]);
        }
    }
    // Capture inherited PATH before mutating PATH below.
    var _cap_ipath: u8[>..] = [];
    fs_inherited_path(_cap_ipath);
    var pos: i64 = 0;
    while pos < env_text.len {
        var end = sh_find_byte(env_text[..], pos, '\n');
        if end < 0 { end = env_text.len; }
        var lend = end;
        while lend > pos && env_text[lend - 1] == '\r' { lend -= 1; }
        let line = env_text[pos..lend];
        pos = end + 1;
        let eq = sh_find_byte(line, 0, '=');
        if eq <= 0 { continue; }
        let _ = setenv(line[0..eq], line[(eq + 1)..line.len]);
    }
    true
}

fn sh_tc_vs_llvm_tool(name: const u8[:], out: u8[>..]&) {
    if !fs_is_win() { return; }
    var vs: u8[>..] = [];
    sh_tc_vs_install_dir(vs);
    if vs.len == 0 { return; }
    var p: u8[>..] = [];
    p.append(vs[..]);
    p.append("\\VC\\Tools\\Llvm\\x64\\bin\\");
    p.append(name);
    p.append(".exe");
    if stat_kind(p[..], true) != 0 { out.append(p[..]); }
}

fn sh_tc_vs_cmake_dirs(out_nul: u8[>..]&) {
    if !fs_is_win() { return; }
    var vs: u8[>..] = [];
    sh_tc_vs_install_dir(vs);
    if vs.len == 0 { return; }
    out_nul.append(vs[..]);
    out_nul.append("\\Common7\\IDE\\CommonExtensions\\Microsoft\\CMake\\CMake\\bin");
    out_nul.push(0);
}

fn sh_tc_cmake_path(out: u8[>..]&) {
    if fs_is_win() {
        var extra: u8[>..] = [];
        sh_tc_vs_cmake_dirs(extra);
        var ver: u8[>..] = [];
        sh_tc_find_tool("cmake", extra[..], out, ver);
    } else {
        let _ = fs_find_on_path("cmake", out);
    }
}

fn sh_tc_ninja_path(out: u8[>..]&) {
    if fs_find_on_path("ninja", out) { return; }
    if fs_is_win() {
        var vs: u8[>..] = [];
        sh_tc_vs_install_dir(vs);
        if vs.len > 0 {
            var cand: u8[>..] = [];
            cand.append(vs[..]);
            cand.append("\\Common7\\IDE\\CommonExtensions\\Microsoft\\CMake\\Ninja\\ninja.exe");
            if stat_kind(cand[..], true) != 0 { out.append(cand[..]); }
        }
    }
}

fn sh_tc_find_on_inherited_path(name: const u8[:], out: u8[>..]&) -> bool {
    var ipath: u8[>..] = [];
    fs_inherited_path(ipath);
    fs_find_on_path_in(name, ipath[..], out)
}

fn sh_tc_cxx_beside(kind: const u8[:], cc: const u8[:], out: u8[>..]&) {
    let plus: const u8[:] = if sh_bytes_eq(kind, "clang") { "clang++" }
                            else if sh_bytes_eq(kind, "gcc") { "g++" }
                            else { "c++" };
    let dir = fs_dir_of(cc);
    if dir.len > 0 {
        var c1: u8[>..] = [];
        c1.append(dir); c1.append(plus);
        if stat_kind(c1[..], true) != 0 { out.append(c1[..]); return; }
        c1.append(".exe");
        if stat_kind(c1[..], true) != 0 { out.append(c1[..]); return; }
    }
    let _ = sh_tc_find_on_inherited_path(plus, out);
}

// Packs a Toolchain struct into NUL-delimited fields:
// name, style, cc, cxx, version, desc, id, how, banner.
fn sh_tc_describe(name: const u8[:], style: const u8[:], cc: const u8[:],
                  cxx: const u8[:], how: const u8[:], banner: const u8[:], out_packed: u8[>..]&) {
    var version: u8[>..] = [];
    var desc:    u8[>..] = [];
    if sh_bytes_eq(name, "msvc") {
        var argv: u8[>..] = [];
        argv.append(cc); argv.push(0); argv.push(0);
        var pout: u8[>..] = [];
        let _, flags = fs_run_proc_capture(argv[..], 30000, 65536, pout);
        if (flags & 1) != 0 {
            // Search full combined stdout+stderr because `cl.exe` writes usage to stdout
            // and the compiler version banner to stderr, which can arrive in either order.
            sh_tc_msvc_version_in(pout[..], version);
        }
        desc.append("MSVC ");
        desc.append(version[..]);
        var toolset: u8[>..] = [];
        if env("VCToolsVersion", toolset) && toolset.len > 0 {
            desc.append(" (toolset ");
            desc.append(toolset[..]);
            desc.push(')');
        }
    } else {
        var fl: u8[>..] = [];
        sh_tc_first_line(banner, fl);
        sh_tc_version_in(fl[..], version);
        desc.append(name);
        desc.push(' ');
        desc.append(version[..]);
    }
    var id_key: u8[>..] = [];
    id_key.append(cc);
    id_key.push('|');
    id_key.append(style);
    var h8: u8[>..] = [];
    fs_fnv1a_hex8(id_key[..], h8);
    var id: u8[>..] = [];
    id.append(name); id.push('-'); id.append(version[..]); id.push('-'); id.append(h8[..]);

    out_packed.append(name); out_packed.push(0);
    out_packed.append(style); out_packed.push(0);
    out_packed.append(cc); out_packed.push(0);
    out_packed.append(cxx); out_packed.push(0);
    out_packed.append(version[..]); out_packed.push(0);
    out_packed.append(desc[..]); out_packed.push(0);
    out_packed.append(id[..]); out_packed.push(0);
    out_packed.append(how); out_packed.push(0);
    out_packed.append(banner); out_packed.push(0);
}

fn sh_tc_gcc_style(cc: const u8[:], how: const u8[:], kind_hint: const u8[:], out_packed: u8[>..]&) {
    var argv: u8[>..] = [];
    argv.append(cc); argv.push(0); argv.append("--version\0\0");
    var probe: u8[>..] = [];
    let code, flags = fs_run_proc_capture(argv[..], 30000, 65536, probe);
    let captured = (flags & 1) != 0;
    var k: u8[>..] = [];
    if kind_hint.len > 0 { k.append(kind_hint); }
    else if captured { sh_tc_driver_kind_from_banner(probe[..], k); }
    else { k.append("cc"); }
    var cxx: u8[>..] = [];
    sh_tc_cxx_beside(k[..], cc, cxx);
    let banner = if captured && code == 0 { probe[..] } else { "" };
    sh_tc_describe(k[..], "cc", cc, cxx[..], how, banner, out_packed);
}

fn sh_tc_msvc_style(name: const u8[:], cc: const u8[:], how: const u8[:], out_packed: u8[>..]&) {
    sh_tc_describe(name, "msvc", cc, cc, how, "", out_packed);
}

fn sh_tc_request(req_in: const u8[:], request: u8[>..]&, how: u8[>..]&, err_out: u8[>..]&) -> bool {
    request.append(req_in);
    how.append("--cc");
    if request.len == 0 {
        var env_cc: u8[>..] = [];
        if env("K_CC", env_cc) && env_cc.len > 0 {
            request.append(env_cc[..]);
            how.clear();
            how.append("K_CC");
        }
    }
    if request.len == 0 {
        var cfg_path: u8[>..] = [];
        fs_klang_home(cfg_path);
        cfg_path.append("/config");
        var cfg_val: u8[>..] = [];
        let rc = sh_load_cc_config(cfg_path[..], cfg_val);
        if rc < 0 {
            err_out.append(cfg_val[..]);
            return false;
        }
        if rc > 0 {
            request.append(cfg_val[..]);
            how.clear();
            how.append("K_HOME/config");
        }
    }
    true
}

fn sh_tc_unix_driver(name: const u8[:], path: u8[>..]&, kind_hint: u8[>..]&) -> bool {
    let unix_names = "cc\0gcc\0clang\0";
    var pos: i64 = 0;
    while pos < unix_names.len {
        let end = sh_find_byte(unix_names, pos, 0);
        if end < 0 { break; }
        let candidate = unix_names[pos..end];
        pos = end + 1;
        if name.len > 0 && !sh_bytes_eq(name, candidate) { continue; }
        if fs_find_on_path(candidate, path) {
            if !sh_bytes_eq(candidate, "cc") { kind_hint.append(candidate); }
            return true;
        }
    }
    false
}

// Resolve the system driver for an executable receipt without running it.
fn sh_tc_receipt_driver(req_in: const u8[:], path: u8[>..]&) -> bool {
    let macos = fs_is_macos();
    if !macos && fs_host_os_id() != 1 { return false; }
    let named_driver = if macos { "/usr/bin/clang" } else { "/usr/bin/gcc" };
    var request: u8[>..] = [];
    var how: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_tc_request(req_in, request, how, err) { return false; }
    if sh_bytes_eq(request[..], "/usr/bin/cc") || sh_bytes_eq(request[..], named_driver) {
        path.append(request[..]);
    } else {
        var kind_hint: u8[>..] = [];
        if !sh_tc_unix_driver(request[..], path, kind_hint) { return false; }
    }
    (sh_bytes_eq(path[..], "/usr/bin/cc") || sh_bytes_eq(path[..], named_driver)) &&
        stat_kind(path[..], true) == 1
}

// Finds the C toolchain. Returns:
//   1 = found (`out_packed` has 9 NUL-delimited fields)
//   0 = not found (`why_out` explains what was tried)
//  -1 = config file error (`err_out` holds CompileError message)
fn sh_tc_find_toolchain(req_in: const u8[:], refresh: bool, cache: bool,
                        out_packed: u8[>..]&, why_out: u8[>..]&, err_out: u8[>..]&) -> i64 {
    klang_sh_host_progress_step_begin("finding the C compiler", 0);
    defer klang_sh_host_progress_step_end();

    var request: u8[>..] = [];
    var how: u8[>..] = [];
    if !sh_tc_request(req_in, request, how, err_out) { return -1; }

    var lowered: u8[>..] = [];
    for i in 0..request.len { lowered.push(sh_to_lower(request[i])); }
    var has_sep = false;
    for i in 0..request.len { if fs_is_sep(request[i]) { has_sep = true; break; } }
    let bypath = has_sep || (lowered.len > 4 && sh_ends_with(lowered[..], ".exe"));

    if request.len > 0 && bypath {
        if stat_kind(request[..], true) == 0 {
            why_out.append("the C compiler ");
            why_out.append(request[..]);
            why_out.append(" (");
            why_out.append(how[..]);
            why_out.append(") is not there");
            return 0;
        }
        var base: u8[>..] = [];
        sh_tc_lower_no_exe(fs_filename_of(request[..]), base);
        if sh_bytes_eq(base[..], "cl") || sh_bytes_eq(base[..], "clang-cl") {
            if fs_is_win() && sh_bytes_eq(base[..], "cl") {
                var clp: u8[>..] = [];
                if !fs_find_on_path("cl", clp) { let _ = sh_tc_import_vcvars(refresh, cache); }
            }
            let nm: const u8[:] = if sh_bytes_eq(base[..], "cl") { "msvc" } else { base[..] };
            sh_tc_msvc_style(nm, request[..], how[..], out_packed);
        } else {
            sh_tc_gcc_style(request[..], how[..], "", out_packed);
        }
        return 1;
    }

    var name: u8[>..] = [];
    if sh_bytes_eq(request[..], "cl") { name.append("msvc"); }
    else { name.append(request[..]); }

    if fs_is_win() {
        if name.len == 0 || sh_bytes_eq(name[..], "msvc") {
            var p: u8[>..] = [];
            if sh_tc_find_on_inherited_path("cl", p) {
                sh_tc_msvc_style("msvc", p[..], "on PATH", out_packed);
                return 1;
            }
        }
        if name.len == 0 || sh_bytes_eq(name[..], "clang-cl") {
            var p: u8[>..] = [];
            sh_tc_vs_llvm_tool("clang-cl", p);
            if p.len > 0 {
                sh_tc_msvc_style("clang-cl", p[..], "in Visual Studio", out_packed);
                return 1;
            }
            if sh_tc_find_on_inherited_path("clang-cl", p) {
                sh_tc_msvc_style("clang-cl", p[..], "on PATH", out_packed);
                return 1;
            }
        }
        if name.len == 0 || sh_bytes_eq(name[..], "clang") {
            var p: u8[>..] = [];
            if sh_tc_find_on_inherited_path("clang", p) {
                sh_tc_gcc_style(p[..], "on PATH", "clang", out_packed);
                return 1;
            }
            sh_tc_vs_llvm_tool("clang", p);
            if p.len > 0 {
                sh_tc_gcc_style(p[..], "in Visual Studio", "clang", out_packed);
                return 1;
            }
            var pf: u8[>..] = [];
            if env("ProgramFiles", pf) && pf.len > 0 {
                var cand: u8[>..] = [];
                cand.append(pf[..]);
                cand.append("\\LLVM\\bin\\clang.exe");
                if stat_kind(cand[..], true) != 0 {
                    sh_tc_gcc_style(cand[..], "in Program Files\\LLVM", "clang", out_packed);
                    return 1;
                }
            }
        }
        if name.len == 0 || sh_bytes_eq(name[..], "msvc") {
            if sh_tc_import_vcvars(refresh, cache) {
                var cl: u8[>..] = [];
                if fs_find_on_path("cl", cl) {
                    sh_tc_msvc_style("msvc", cl[..], "in Visual Studio (vcvars64)", out_packed);
                    return 1;
                }
            }
        }
        if name.len == 0 || sh_bytes_eq(name[..], "gcc") {
            var p: u8[>..] = [];
            if sh_tc_find_on_inherited_path("gcc", p) {
                sh_tc_gcc_style(p[..], "on PATH", "gcc", out_packed);
                return 1;
            }
        }
        if name.len == 0 || sh_bytes_eq(name[..], "cc") {
            var p: u8[>..] = [];
            if sh_tc_find_on_inherited_path("cc", p) {
                sh_tc_gcc_style(p[..], "on PATH", "", out_packed);
                return 1;
            }
        }
        if name.len > 0 && !sh_bytes_eq(name[..], "msvc") && !sh_bytes_eq(name[..], "clang-cl") &&
           !sh_bytes_eq(name[..], "clang") && !sh_bytes_eq(name[..], "gcc") && !sh_bytes_eq(name[..], "cc") {
            why_out.append("unknown C compiler name ");
            why_out.append(request[..]);
            why_out.append(" (");
            why_out.append(how[..]);
            why_out.append("): the names are msvc, clang-cl, clang, gcc and cc, or give a path");
            return 0;
        }
        if name.len == 0 {
            why_out.append("cannot find a C compiler (looked for cl, clang-cl and clang on PATH and in Visual Studio, for clang in Program Files\\LLVM, and for gcc and cc on PATH); install Visual Studio with C++ or LLVM, or set K_CC");
        } else {
            why_out.append("cannot find the C compiler ");
            why_out.append(request[..]);
            why_out.append(" (");
            why_out.append(how[..]);
            why_out.append(") on PATH or in Visual Studio");
        }
        return 0;
    }

    var p: u8[>..] = [];
    var kind_hint: u8[>..] = [];
    if sh_tc_unix_driver(name[..], p, kind_hint) {
        sh_tc_gcc_style(p[..], "on PATH", kind_hint[..], out_packed);
        return 1;
    }
    if name.len > 0 && !sh_bytes_eq(name[..], "clang") && !sh_bytes_eq(name[..], "gcc") && !sh_bytes_eq(name[..], "cc") {
        why_out.append("unknown C compiler name ");
        why_out.append(request[..]);
        why_out.append(" (");
        why_out.append(how[..]);
        why_out.append("): the names are clang, gcc and cc, or give a path");
        return 0;
    }
    if name.len == 0 {
        why_out.append("cannot find a C compiler (looked for cc, gcc and clang on PATH); install one, or set K_CC");
    } else {
        why_out.append("cannot find the C compiler ");
        why_out.append(request[..]);
        why_out.append(" (");
        why_out.append(how[..]);
        why_out.append(") on PATH");
    }
    0
}

// Finds toolchain + cmake + git + home + builtins.
// Returns: 1 = ok & havecc, 0 = ok & !havecc, -1 = error (`err_out`).
// Packs directly in `sh_tc_tools_report` format into `report_packed`.
fn sh_tc_find_tools_packed(ccrequest: const u8[:], refresh: bool,
                           report_packed: u8[>..]&, err_out: u8[>..]&) -> i64 {
    var tc_pack: u8[>..] = [];
    var why:     u8[>..] = [];
    let rc = sh_tc_find_toolchain(ccrequest, refresh, true, tc_pack, why, err_out);
    if rc < 0 { return -1; }
    let havecc = rc > 0;

    var cm_extra: u8[>..] = [];
    if fs_is_win() { sh_tc_vs_cmake_dirs(cm_extra); }
    var cm_p: u8[>..] = [];
    var cm_v: u8[>..] = [];
    sh_tc_find_tool("cmake", cm_extra[..], cm_p, cm_v);

    var git_p: u8[>..] = [];
    var git_v: u8[>..] = [];
    sh_tc_find_tool("git", "", git_p, git_v);

    var home: u8[>..] = [];
    fs_klang_home(home);

    var builtins: u8[>..] = [];
    var bcnt:     i64     = 0;
    sh_builtin_installed_imports(builtins, bcnt);

    report_packed.push(if havecc { '1' } else { '0' }); report_packed.push(0);
    if havecc {
        var cur = ShCursor { pos: 0 };
        for _ in 0..8 {
            let a, b = sh_cur_str(tc_pack[..], cur);
            report_packed.append(tc_pack[a..b]);
            report_packed.push(0);
        }
    } else {
        for _ in 0..8 { report_packed.push(0); }
    }
    report_packed.append(why[..]); report_packed.push(0);
    report_packed.append(cm_p[..]); report_packed.push(0);
    report_packed.append(cm_v[..]); report_packed.push(0);
    report_packed.append(git_p[..]); report_packed.push(0);
    report_packed.append(git_v[..]); report_packed.push(0);
    report_packed.append(home[..]); report_packed.push(0);
    sh_append_i64(report_packed, bcnt); report_packed.push(0);
    report_packed.append(builtins[..]);
    if havecc { 1 } else { 0 }
}

fn sh_run_toolchain(args_nul: const u8[:], color: bool) -> i64 {
    var a_off: i64[>..] = [];
    var a_len: i64[>..] = [];
    var p:     i64      = 0;
    while p < args_nul.len {
        let nul = sh_find_byte(args_nul, p, 0);
        if nul < 0 { break; }
        a_off.push(p);
        a_len.push(nul - p);
        p = nul + 1;
    }
    var as_json = false;
    var refresh = false;
    var compiler: u8[>..] = [];
    var i:        i64     = 0;
    while i < a_off.len {
        let arg = args_nul[a_off[i]..(a_off[i] + a_len[i])];
        if sh_bytes_eq(arg, "--json") { as_json = true; }
        else if sh_bytes_eq(arg, "--refresh") { refresh = true; }
        else if sh_bytes_eq(arg, "--cc") && i + 1 < a_off.len &&
                !sh_bytes_eq(args_nul[a_off[i + 1]..(a_off[i + 1] + a_len[i + 1])], "--") {
            i += 1;
            compiler.clear();
            compiler.append(args_nul[a_off[i]..(a_off[i] + a_len[i])]);
        } else {
            write_stderr("k toolchain: unexpected or incomplete argument ");
            write_stderr(arg);
            write_stderr("\n");
            return 1;
        }
        i += 1;
    }

    var packed: u8[>..] = [];
    var err:    u8[>..] = [];
    let rc = sh_tc_find_tools_packed(compiler[..], refresh, packed, err);
    if rc < 0 {
        sh_print_diag(err[..], color);
        return 1;
    }
    var out: u8[>..] = [];
    sh_tc_tools_report(packed[..], as_json, out);
    write_stdout(out[..]);
    if rc > 0 { 0 } else { 1 }
}
