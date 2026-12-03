// Pure-K artifact cache inventory and LRU/lease-aware pruner (`k cache`),
// migrated from src/artifact_cache.h and src/main.cpp:RunCache.

import std;
import os;
import .strutil;
import .fsutil;
import .cli_diag;
import .cli_help;
import .toolchain;

fn sh_cache_is_dir(path: const u8[:]) -> bool {
    stat_kind(path, false) == 2
}

fn sh_cache_native_bytes(entry: const u8[:]) -> u64 {
    var output: u8[>..] = [];
    fs_join_path(entry, "output", output);
    var marker: u8[>..] = [];
    fs_join_path(output[..], "aot-runtime-dependencies", marker);
    if stat_kind(marker[..], true) != 0 { return 0; }
    var total = fs_dir_bytes(output[..]);
    var deps: u8[>..] = [];
    fs_join_path(entry, "dependencies", deps);
    if !sh_cache_is_dir(deps[..]) { return total; }
    var names: u8[>..] = [];
    if !list_dir(deps[..], names) { return total; }
    var pos: i64 = 0;
    while pos < names.len {
        var end = sh_find_byte(names[..], pos, '\n');
        if end < 0 { end = names.len; }
        if end > pos {
            let name = names[pos..end];
            var child: u8[>..] = [];
            fs_join_path(deps[..], name, child);
            let ck = stat_kind(child[..], false);
            if !(sh_ends_with(name, "-src") && ck == 2) {
                if ck == 1 {
                    let sz = stat_size(child[..], false);
                    if sz > 0 { total += sz as u64; }
                } else if ck == 2 {
                    total += fs_dir_bytes(child[..]);
                }
            }
        }
        pos = end + 1;
    }
    total
}

fn sh_cache_read_entries(root: const u8[:], is_native: bool,
                         paths: u8[>..]&, p_off: i64[>..]&, p_len: i64[>..]&,
                         mtimes: i64[>..]&, bytes_arr: u64[>..]&, kinds: i64[>..]&) {
    let parent = fs_parent_of(root);
    if parent.len > 0 && !sh_cache_is_dir(parent) { return; }
    if !sh_cache_is_dir(root) { return; }
    var names: u8[>..] = [];
    if !list_dir(root, names) { return; }
    var pos: i64 = 0;
    while pos < names.len {
        var end = sh_find_byte(names[..], pos, '\n');
        if end < 0 { end = names.len; }
        if end > pos {
            let name = names[pos..end];
            if sh_cache_is_managed_entry(name, "v1-") {
                var child: u8[>..] = [];
                fs_join_path(root, name, child);
                if sh_cache_is_dir(child[..]) {
                    let b = if is_native { sh_cache_native_bytes(child[..]) } else { fs_dir_bytes(child[..]) };
                    if b > 0 {
                        var mt_path: u8[>..] = [];
                        if is_native {
                            var out_d: u8[>..] = [];
                            fs_join_path(child[..], "output", out_d);
                            if sh_cache_is_dir(out_d[..]) { mt_path.append(out_d[..]); }
                            else { mt_path.append(child[..]); }
                        } else {
                            mt_path.append(child[..]);
                        }
                        let mt = stat_mtime(mt_path[..], true);
                        if mt >= 0 {
                            p_off.push(paths.len);
                            p_len.push(child.len);
                            paths.append(child[..]);
                            mtimes.push(mt);
                            bytes_arr.push(b);
                            kinds.push(if is_native { 1 } else { 0 });
                        }
                    }
                }
            }
        }
        pos = end + 1;
    }
}

fn sh_cache_pack_u64(dst: u8[>..]&, v: u64) {
    format(dst, v);
    dst.push(0);
}

fn sh_cache_stats(home: const u8[:], json_mode: bool, out: u8[>..]&) {
    var build: u8[>..] = [];
    fs_join_path(home, "build", build);
    let has_build = sh_cache_is_dir(build[..]);

    var p_pkg:  u8[>..] = []; fs_join_path(home, "pkg", p_pkg);
    var p_bpkg: u8[>..] = []; fs_join_path(home, "build/pkg", p_bpkg);
    var p_bnat: u8[>..] = []; fs_join_path(home, "build/native", p_bnat);
    var p_bbui: u8[>..] = []; fs_join_path(home, "build/builtin", p_bbui);
    var p_brt:  u8[>..] = []; fs_join_path(home, "build/runtime", p_brt);
    var p_bprg: u8[>..] = []; fs_join_path(home, "build/prog", p_bprg);
    var p_tc:   u8[>..] = []; fs_join_path(home, "toolchain", p_tc);

    let g_git = fs_dir_bytes(p_pkg[..]);
    let g_nat: u64 = if has_build { fs_dir_bytes(p_bpkg[..]) + fs_dir_bytes(p_bnat[..]) } else { 0 };
    let g_bui: u64 = if has_build { fs_dir_bytes(p_bbui[..]) } else { 0 };
    let g_rt:  u64 = if has_build { fs_dir_bytes(p_brt[..]) } else { 0 };
    let g_prg: u64 = if has_build { fs_dir_bytes(p_bprg[..]) } else { 0 };
    let g_tc = fs_dir_bytes(p_tc[..]);

    var paths:     u8[>..]  = [];
    var p_off:     i64[>..] = [];
    var p_len:     i64[>..] = [];
    var mtimes:    i64[>..] = [];
    var bytes_arr: u64[>..] = [];
    var kinds:     i64[>..] = [];
    sh_cache_read_entries(p_brt[..], false, paths, p_off, p_len, mtimes, bytes_arr, kinds);
    sh_cache_read_entries(p_bnat[..], true, paths, p_off, p_len, mtimes, bytes_arr, kinds);
    var managed_rt:  u64 = 0;
    var managed_nat: u64 = 0;
    for i in 0..kinds.len {
        if kinds[i] == 1 { managed_nat += bytes_arr[i]; }
        else { managed_rt += bytes_arr[i]; }
    }

    var packed: u8[>..] = [];
    packed.append(home); packed.push(0);
    sh_cache_pack_u64(packed, managed_rt);
    sh_cache_pack_u64(packed, managed_nat);
    packed.append("6\0");
    packed.append("git_checkouts\0"); sh_cache_pack_u64(packed, g_git);
    packed.append("native_packages\0"); sh_cache_pack_u64(packed, g_nat);
    packed.append("bundled_packages\0"); sh_cache_pack_u64(packed, g_bui);
    packed.append("runtime\0"); sh_cache_pack_u64(packed, g_rt);
    packed.append("project_builds\0"); sh_cache_pack_u64(packed, g_prg);
    packed.append("toolchain\0"); sh_cache_pack_u64(packed, g_tc);
    sh_cache_stats_report(packed[..], json_mode, out);
}

fn sh_cache_remove_runtime_entry(path: const u8[:], err: u8[>..]&) -> bool {
    let cfgs = "release\0debug\0";
    let objs = "k_runtime.o\0k_runtime.obj\0";
    var cp: i64 = 0;
    while cp < cfgs.len {
        let ce = sh_find_byte(cfgs, cp, 0);
        if ce < 0 { break; }
        var dir: u8[>..] = [];
        fs_join_path(path, cfgs[cp..ce], dir);
        cp = ce + 1;
        if sh_cache_is_dir(dir[..]) {
            var op: i64 = 0;
            while op < objs.len {
                let oe = sh_find_byte(objs, op, 0);
                if oe < 0 { break; }
                var objp: u8[>..] = [];
                fs_join_path(dir[..], objs[op..oe], objp);
                op = oe + 1;
                if stat_kind(objp[..], false) != 0 && !delete_file(objp[..]) {
                    err.append("cannot remove ");
                    err.append(objp[..]);
                    return false;
                }
            }
        }
    }
    fs_remove_all(path);
    if stat_kind(path, false) != 0 {
        err.append("cannot remove ");
        err.append(path);
        return false;
    }
    true
}

fn sh_cache_remove_native_entry(entry: const u8[:], err: u8[>..]&) -> bool {
    var output: u8[>..] = [];
    fs_join_path(entry, "output", output);
    if sh_cache_is_dir(output[..]) {
        var stamp: u8[>..] = [];
        fs_join_path(output[..], "stamp", stamp);
        if stat_kind(stamp[..], false) != 0 && !delete_file(stamp[..]) {
            err.append("cannot unpublish ");
            err.append(output[..]);
            return false;
        }
    }
    fs_remove_all(output[..]);
    if stat_kind(output[..], false) != 0 {
        err.append("cannot remove ");
        err.append(output[..]);
        return false;
    }
    var deps: u8[>..] = [];
    fs_join_path(entry, "dependencies", deps);
    if sh_cache_is_dir(deps[..]) {
        var names: u8[>..] = [];
        if list_dir(deps[..], names) {
            var pos: i64 = 0;
            while pos < names.len {
                var end = sh_find_byte(names[..], pos, '\n');
                if end < 0 { end = names.len; }
                if end > pos {
                    let name = names[pos..end];
                    var child: u8[>..] = [];
                    fs_join_path(deps[..], name, child);
                    if !(sh_ends_with(name, "-src") && sh_cache_is_dir(child[..])) {
                        fs_remove_all(child[..]);
                        if stat_kind(child[..], false) != 0 {
                            err.append("cannot remove ");
                            err.append(child[..]);
                            return false;
                        }
                    }
                }
                pos = end + 1;
            }
        }
        let _ = delete_dir(deps[..]);
    }
    let _ = delete_dir(entry);
    true
}

fn sh_cache_prune(home: const u8[:], budget: u64, json_mode: bool, out: u8[>..]&, err: u8[>..]&) -> bool {
    var build: u8[>..] = [];
    fs_join_path(home, "build", build);
    var p_brt: u8[>..] = [];
    fs_join_path(build[..], "runtime", p_brt);
    var p_bnat: u8[>..] = [];
    fs_join_path(build[..], "native", p_bnat);

    var before:    u64 = 0;
    var remaining: u64 = 0;
    var reclaimed: u64 = 0;
    var in_use:    u64 = 0;

    if sh_cache_is_dir(build[..]) && (sh_cache_is_dir(p_brt[..]) || sh_cache_is_dir(p_bnat[..])) {
        var plock_path: u8[>..] = [];
        fs_join_path(build[..], "cache-prune.lock", plock_path);
        let plock = klang_sh_host_lock_acquire(plock_path[..], "waiting for another cache prune", 0);
        if plock < 0 {
            fs_read_host_err(err);
            return false;
        }
        defer klang_sh_host_lock_release(plock);

        var paths:     u8[>..]  = [];
        var p_off:     i64[>..] = [];
        var p_len:     i64[>..] = [];
        var mtimes:    i64[>..] = [];
        var bytes_arr: u64[>..] = [];
        var kinds:     i64[>..] = [];
        sh_cache_read_entries(p_brt[..], false, paths, p_off, p_len, mtimes, bytes_arr, kinds);
        sh_cache_read_entries(p_bnat[..], true, paths, p_off, p_len, mtimes, bytes_arr, kinds);

        // Sort entries ascending by (mtime, path).
        var order: i64[>..] = [];
        for i in 0..p_off.len { order.push(i); }
        var si: i64 = 1;
        while si < order.len {
            let key_i = order[si];
            let km = mtimes[key_i];
            let kp = paths[p_off[key_i]..(p_off[key_i] + p_len[key_i])];
            var sj = si - 1;
            while sj >= 0 {
                let ci = order[sj];
                let cm = mtimes[ci];
                let cp = paths[p_off[ci]..(p_off[ci] + p_len[ci])];
                let less = km < cm || (km == cm && sh_bytes_lt(kp, cp));
                if !less { break; }
                order[sj + 1] = ci;
                sj -= 1;
            }
            order[sj + 1] = key_i;
            si += 1;
        }

        for i in 0..order.len { before += bytes_arr[order[i]]; }
        var estimated = before;
        for oi in 0..order.len {
            if estimated <= budget { break; }
            let idx = order[oi];
            let epath = paths[p_off[idx]..(p_off[idx] + p_len[idx])];
            let is_native = kinds[idx] == 1;
            var lpath: u8[>..] = [];
            lpath.append(epath);
            lpath.append(".lock");
            let lease = klang_sh_host_lock_acquire(lpath[..], "", 2);
            if lease < 0 {
                fs_read_host_err(err);
                return false;
            }
            let bytes = if is_native { sh_cache_native_bytes(epath) } else { fs_dir_bytes(epath) };
            if bytes == 0 {
                if lease > 0 { klang_sh_host_lock_release(lease); }
                estimated -= bytes_arr[idx];
                continue;
            }
            if lease == 0 {
                in_use += bytes;
                continue;
            }
            let ok = if is_native {
                sh_cache_remove_native_entry(epath, err)
            } else {
                sh_cache_remove_runtime_entry(epath, err)
            };
            klang_sh_host_lock_release(lease);
            if !ok { return false; }
            reclaimed += bytes;
            estimated -= bytes_arr[idx];
        }

        var r_paths: u8[>..]  = [];
        var r_off:   i64[>..] = [];
        var r_len:   i64[>..] = [];
        var r_mt:    i64[>..] = [];
        var r_bytes: u64[>..] = [];
        var r_kinds: i64[>..] = [];
        sh_cache_read_entries(p_brt[..], false, r_paths, r_off, r_len, r_mt, r_bytes, r_kinds);
        sh_cache_read_entries(p_bnat[..], true, r_paths, r_off, r_len, r_mt, r_bytes, r_kinds);
        for i in 0..r_bytes.len { remaining += r_bytes[i]; }
    }

    sh_cache_prune_report(home, budget, before, remaining, reclaimed, in_use, json_mode, out);
    true
}

fn sh_run_cache(args_nul: const u8[:], color: bool) -> i64 {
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
    let action: const u8[:] = if a_off.len > 0 { args_nul[a_off[0]..(a_off[0] + a_len[0])] } else { "" };
    var json_mode = false;
    var clean_all = false;
    var has_budget = false;
    var budget: u64 = 0;

    var i: i64 = 1;
    while i < a_off.len {
        let arg = args_nul[a_off[i]..(a_off[i] + a_len[i])];
        if sh_bytes_eq(arg, "--json") {
            json_mode = true;
        } else if sh_bytes_eq(arg, "--all") && sh_bytes_eq(action, "clean") {
            clean_all = true;
        } else if sh_bytes_eq(arg, "--budget") && sh_bytes_eq(action, "prune") && !has_budget && i + 1 < a_off.len {
            i += 1;
            let val = args_nul[a_off[i]..(a_off[i] + a_len[i])];
            let ok, bv = sh_parse_u64_dec(val);
            if !ok {
                write_stderr("k cache prune expects a nonnegative integer byte budget\n");
                return 1;
            }
            budget = bv;
            has_budget = true;
        } else {
            write_stderr("unexpected cache argument ");
            write_stderr(arg);
            write_stderr(" (see k help cache)\n");
            return 1;
        }
        i += 1;
    }

    if !sh_bytes_eq(action, "stats") && !sh_bytes_eq(action, "clean") &&
       !(sh_bytes_eq(action, "prune") && has_budget) {
        var help: u8[>..] = [];
        let _ = sh_build_help_text(help, "cache", "", "", "", "", "");
        write_stderr(help[..]);
        return 1;
    }

    var kh: u8[>..] = [];
    fs_klang_home(kh);
    var home: u8[>..] = [];
    fs_abs_path(kh[..], home);

    if sh_bytes_eq(action, "clean") && clean_all {
        if !fs_make_dirs(home[..]) {
            var e: u8[>..] = [];
            e.append("cannot create ");
            e.append(home[..]);
            sh_print_diag(e[..], color);
            return 1;
        }
        var bclock: u8[>..] = [];
        fs_join_path(home[..], "build-cache.lock", bclock);
        let lk = klang_sh_host_lock_acquire(bclock[..], "", 2);
        if lk < 0 {
            var e: u8[>..] = [];
            fs_read_host_err(e);
            sh_print_diag(e[..], color);
            return 1;
        }
        if lk == 0 {
            sh_print_diag("cannot clean the build cache while it is in use", color);
            return 1;
        }
        defer klang_sh_host_lock_release(lk);

        var build_dir: u8[>..] = [];
        fs_join_path(home[..], "build", build_dir);
        let before = fs_dir_bytes(build_dir[..]);
        fs_remove_all(build_dir[..]);
        let after = fs_dir_bytes(build_dir[..]);
        let reclaimed: u64 = if before >= after { before - after } else { 0 };
        var rep: u8[>..] = [];
        sh_cache_clean_all_report(home[..], before, reclaimed, after, json_mode, rep);
        write_stdout(rep[..]);
        if stat_kind(build_dir[..], false) != 0 {
            write_stderr("k cache clean: cannot remove ");
            write_stderr(build_dir[..]);
            write_stderr("\n");
            return 1;
        }
        return 0;
    }

    if has_budget || sh_bytes_eq(action, "clean") {
        if !fs_make_dirs(home[..]) {
            var e: u8[>..] = [];
            e.append("cannot create ");
            e.append(home[..]);
            sh_print_diag(e[..], color);
            return 1;
        }
        var bclock: u8[>..] = [];
        fs_join_path(home[..], "build-cache.lock", bclock);
        let lk = klang_sh_host_lock_acquire(bclock[..], "waiting for the build cache", 1);
        if lk < 0 {
            var e: u8[>..] = [];
            fs_read_host_err(e);
            sh_print_diag(e[..], color);
            return 1;
        }
        defer klang_sh_host_lock_release(lk);

        var rep: u8[>..] = [];
        var err: u8[>..] = [];
        let bval: u64 = if has_budget { budget } else { 0 };
        if !sh_cache_prune(home[..], bval, json_mode, rep, err) {
            sh_print_diag(err[..], color);
            return 1;
        }
        write_stdout(rep[..]);
        return 0;
    }

    var rep: u8[>..] = [];
    sh_cache_stats(home[..], json_mode, rep);
    write_stdout(rep[..]);
    0
}
