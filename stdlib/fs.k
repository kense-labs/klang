// The K standard library: `fs` — symlink-safe recursive directory walker,
// glob discovery, directory byte sizing, safe tree copy, upward file search,
// and CSPRNG-unique temp file creation.

namespace fs;

import std;
import os;
import path;
import hex;

struct WalkEntry {
    path_off: i64 = 0,
    path_len: i64 = 0,
    rel_off:  i64 = 0,
    rel_len:  i64 = 0,
    name_off: i64 = 0,
    name_len: i64 = 0,
    kind:     i32 = 0, // 1=file, 2=dir, 3=symlink, 4=other
    size:     i64 = 0,
    mtime:    i64 = 0,
    depth:    i32 = 0,
}

root struct WalkResult {
    pool:    u8[>..]        = [],
    entries: WalkEntry[>..] = [],
}

fn walk_path(wr: WalkResult&, idx: i64) -> const u8[:] {
    let e = wr.entries[idx];
    return wr.pool[e.path_off..e.path_off + e.path_len];
}

fn walk_rel(wr: WalkResult&, idx: i64) -> const u8[:] {
    let e = wr.entries[idx];
    return wr.pool[e.rel_off..e.rel_off + e.rel_len];
}

fn walk_name(wr: WalkResult&, idx: i64) -> const u8[:] {
    let e = wr.entries[idx];
    return wr.pool[e.name_off..e.name_off + e.name_len];
}

fn sort_dir_entries(entries: os::DirEntry[>..]&) {
    // Simple insertion sort: directories typically have small-to-medium entry counts
    // and insertion sort is deterministic, stable, and zero-allocation.
    for i in 1..entries.len {
        var j = i;
        while j > 0 && compare(entries[j - 1].name[..], entries[j].name[..]) > 0 {
            let tmp = entries[j - 1];
            entries[j - 1] = entries[j];
            entries[j] = tmp;
            j -= 1;
        }
    }
}

// Iteratively walk `root` up to `max_depth` (0 = direct children of `root`).
// Never follows symlinks (immune to symlink escape & directory cycles) and emits
// entries in deterministic lexicographic order within each directory.
fn walk_dir(root: const u8[:], max_depth: i32, out: WalkResult&) -> bool {
    out.pool.clear();
    out.entries.clear();
    let rst, rok = os::lstat(root);
    if !rok || rst.kind != 2 { return false; }

    var dpool:  u8[>..]  = [];
    var d_off:  i64[>..] = [];
    var d_len:  i64[>..] = [];
    var r_off:  i64[>..] = [];
    var r_len:  i64[>..] = [];
    var depths: i32[>..] = [];

    d_off.push(0);
    d_len.push(root.len);
    r_off.push(0);
    r_len.push(0);
    depths.push(0);
    dpool.append(root);

    var cur_dir:  u8[>..]           = [];
    var cur_rel:  u8[>..]           = [];
    var child_p:  u8[>..]           = [];
    var child_r:  u8[>..]           = [];
    var dentries: os::DirEntry[>..] = [];

    while d_off.len > 0 {
        let top = d_off.len - 1;
        let dp0 = d_off[top];
        let dpl = d_len[top];
        let rp0 = r_off[top];
        let rpl = r_len[top];
        let dep = depths[top];
        d_off.pop(); d_len.pop(); r_off.pop(); r_len.pop(); depths.pop();

        cur_dir.clear();
        cur_dir.append(dpool[dp0..dp0 + dpl]);
        cur_rel.clear();
        cur_rel.append(dpool[rp0..rp0 + rpl]);
        dpool.resize(dp0);

        dentries.clear();
        if !os::read_dir(cur_dir[..], dentries) { continue; }
        sort_dir_entries(dentries);

        // Push subdirectories onto DFS stack in reverse so forward pop visits in sorted order.
        var sub_idx: i64[>..] = [];
        for i in dentries.len {
            let nm = dentries[i].name[..];
            child_p.clear();
            path::join(cur_dir[..], nm, child_p);
            child_r.clear();
            if cur_rel.len > 0 {
                path::join(cur_rel[..], nm, child_r);
            } else {
                child_r.append(nm);
            }
            let st, ok = os::lstat(child_p[..]);
            if !ok { continue; }

            let po = out.pool.len;
            out.pool.append(child_p[..]);
            let ro = out.pool.len;
            out.pool.append(child_r[..]);
            let no = out.pool.len;
            out.pool.append(nm);
            out.entries.push(WalkEntry {
                path_off: po,
                path_len: child_p.len,
                rel_off:  ro,
                rel_len:  child_r.len,
                name_off: no,
                name_len: nm.len,
                kind:     st.kind,
                size:     st.size,
                mtime:    st.mtime,
                depth:    dep,
            });
            if st.kind == 2 && dep < max_depth {
                sub_idx.push(out.entries.len - 1);
            }
        }
        var si = sub_idx.len;
        while si > 0 {
            si -= 1;
            let e = out.entries[sub_idx[si]];
            let p_start = dpool.len;
            dpool.append(out.pool[e.path_off..e.path_off + e.path_len]);
            let r_start = dpool.len;
            dpool.append(out.pool[e.rel_off..e.rel_off + e.rel_len]);
            d_off.push(p_start);
            d_len.push(e.path_len);
            r_off.push(r_start);
            r_len.push(e.rel_len);
            depths.push(dep + 1);
        }
    }
    return true;
}

// Walk `root` and retain only entries matching glob `pattern` (matches relative
// path if `pattern` contains `/`, otherwise matches each entry's basename).
fn glob_walk(root: const u8[:], pattern: const u8[:], max_depth: i32, out: WalkResult&) -> bool {
    var all = WalkResult { .. };
    if !walk_dir(root, max_depth, all) { return false; }
    var match_rel = false;
    for k in pattern.len {
        if pattern[k] == '/' { match_rel = true; break; }
    }
    out.pool.clear();
    out.entries.clear();
    for i in all.entries.len {
        let rel = walk_rel(all, i);
        let nm = walk_name(all, i);
        let target = if match_rel { rel } else { nm };
        if path::match_glob(pattern, target) {
            let e = all.entries[i];
            let fp = walk_path(all, i);
            let po = out.pool.len;
            out.pool.append(fp);
            let ro = out.pool.len;
            out.pool.append(rel);
            let no = out.pool.len;
            out.pool.append(nm);
            out.entries.push(WalkEntry {
                path_off: po,
                path_len: fp.len,
                rel_off:  ro,
                rel_len:  rel.len,
                name_off: no,
                name_len: nm.len,
                kind:     e.kind,
                size:     e.size,
                mtime:    e.mtime,
                depth:    e.depth,
            });
        }
    }
    return true;
}

// Symlink-safe total regular-file byte size under `root` (or single file size if `root` is a file).
fn dir_size_bytes(root: const u8[:], max_depth: i32 = 32) -> i64, bool {
    let st, ok = os::lstat(root);
    if !ok || st.kind == 3 { return 0, false; }
    if st.kind == 1 { return st.size, true; }
    var wr = WalkResult { .. };
    if !walk_dir(root, max_depth, wr) { return 0, false; }
    var total: i64 = 0;
    for i in wr.entries.len {
        if wr.entries[i].kind == 1 { total += wr.entries[i].size; }
    }
    return total, true;
}

// Safely copy a directory tree `src` -> `dst` (creates `dst`, skips symlinks).
fn copy_tree(src: const u8[:], dst: const u8[:], max_depth: i32 = 32) -> bool {
    var wr = WalkResult { .. };
    if !walk_dir(src, max_depth, wr) { return false; }
    if !os::make_dir_all(dst) { return false; }
    var target: u8[>..] = [];
    var data:   u8[>..] = [];
    for i in wr.entries.len {
        let e = wr.entries[i];
        let rel = walk_rel(wr, i);
        target.clear();
        path::join(dst, rel, target);
        if e.kind == 2 {
            if !os::make_dir_all(target[..]) { return false; }
        } else if e.kind == 1 {
            data.clear();
            if !os::read_file(walk_path(wr, i), data) { return false; }
            if !os::write_file(target[..], data[..]) { return false; }
        }
    }
    return true;
}

// Search upward from `start_dir` for `filename` (e.g. `k.kcl`), writing the full match into `out`.
fn find_up(start_dir: const u8[:], filename: const u8[:], out: u8[>..]&) -> bool {
    if start_dir.len == 0 || filename.len == 0 { return false; }
    var cur:  u8[>..] = [];
    var cand: u8[>..] = [];
    var next: u8[>..] = [];
    path::clean(start_dir, cur);
    for _ in 64 {
        cand.clear();
        path::join(cur[..], filename, cand);
        if os::file_exists(cand[..]) {
            out.clear();
            out.append(cand[..]);
            return true;
        }
        let parent = path::dir(cur[..]);
        if parent == cur[..] { break; }
        next.clear();
        next.append(parent);
        cur.clear();
        cur.append(next[..]);
    }
    return false;
}

// Create a CSPRNG-unique empty file inside the OS temp directory and write its path to `out_path`.
fn temp_file(prefix: const u8[:], suffix: const u8[:], out_path: u8[>..]&) -> bool {
    var td: u8[>..] = [];
    if !temp_dir(td) { return false; }
    var rnd: u8[8]   = [0; 8];
    var hx:  u8[>..] = [];
    var nm:  u8[>..] = [];
    var fp:  u8[>..] = [];
    for _ in 16 {
        if !random_bytes(rnd[..]) { return false; }
        hx.clear();
        hex::encode(hx, rnd[..]);
        nm.clear();
        nm.append(prefix);
        nm.append(hx[..]);
        nm.append(suffix);
        fp.clear();
        path::join(td[..], nm[..], fp);
        if !os::file_exists(fp[..]) && os::write_file(fp[..], "") {
            out_path.clear();
            out_path.append(fp[..]);
            return true;
        }
    }
    return false;
}
