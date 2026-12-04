// Pure-K Linux cgroup v2 memory boundary verification
// (replaces extensions/cordis/src/memory_budget.cpp and memory_budget.h).

namespace cordis_memory_budget;

import std;
import os;
import ffi;
import .cordis_graph;

const CGROUP2_SUPER_MAGIC: u64 = 1667723888; // 0x63677270

struct MemoryBoundary {
    group_visible: bool = false,
    has_max:       bool = false,
    memory_max:    u64  = 0,
    swap_disabled: bool = false,
}

fn is_linux() -> bool {
    var hos: u8[>..] = [];
    if !host_os(hos) { return false; }
    cordis_graph::bytes_eq(hos[..], "linux")
}

fn decode_mount_path(field: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < field.len {
        if field[i] == '\\' && i + 3 < field.len {
            let d0 = field[i + 1];
            let d1 = field[i + 2];
            let d2 = field[i + 3];
            if d0 >= '0' && d0 <= '7' && d1 >= '0' && d1 <= '7' && d2 >= '0' && d2 <= '7' {
                let v: i32 = ((d0 - '0') as i32) * 64 + ((d1 - '0') as i32) * 8 + (d2 - '0');
                if v > 0 && v <= 255 {
                    out.push(v as! u8);
                    i += 4;
                    continue;
                }
            }
        }
        out.push(field[i]);
        i += 1;
    }
}

fn normalize_abs_posix(p: const u8[:], out: u8[>..]&) -> bool {
    if p.len == 0 || p[0] != '/' { return false; }
    var parts = cordis_graph::StrList {};
    var i: i64 = 0;
    while i < p.len {
        while i < p.len && p[i] == '/' { i += 1; }
        let s = i;
        while i < p.len && p[i] != '/' { i += 1; }
        if i > s {
            let seg = p[s..i];
            if cordis_graph::bytes_eq(seg, "..") { return false; }
            if !cordis_graph::bytes_eq(seg, ".") {
                cordis_graph::strlist_push(parts, seg);
            }
        }
    }
    if parts.items.len == 0 {
        out.push('/');
        return true;
    }
    for k in 0..parts.items.len {
        out.push('/');
        out.append(cordis_graph::strlist_get(parts, k));
    }
    true
}

fn parse_u64_exact(s: const u8[:]) -> u64, bool {
    if s.len == 0 { return 0, false; }
    var v: u64 = 0;
    for i in 0..s.len {
        let ch = s[i];
        if ch < '0' || ch > '9' { return 0, false; }
        let d = (ch - '0') as u64;
        if v > (18446744073709551615 - d) / 10 { return 0, false; }
        v = v * 10 + d;
    }
    return v, true;
}

fn read_limit(path: const u8[:]) -> u64, bool {
    var txt: u8[>..] = [];
    if !read_file(path, txt) { return 0, false; }
    var s: i64 = 0;
    while s < txt.len && (txt[s] == ' ' || txt[s] == '\t' || txt[s] == '\r' || txt[s] == '\n') { s += 1; }
    var e = s;
    while e < txt.len && txt[e] != ' ' && txt[e] != '\t' && txt[e] != '\r' && txt[e] != '\n' { e += 1; }
    parse_u64_exact(txt[s..e])
}

fn in_group(dir: const u8[:], require_cgroup2_fs: bool) -> bool {
    if require_cgroup2_fs && ffi::fs_type_magic(dir) != CGROUP2_SUPER_MAGIC {
        return false;
    }
    let procs = str(dir, "/cgroup.procs");
    var txt: u8[>..] = [];
    if !read_file(procs[..], txt) { return false; }
    let me = getpid() as u64;
    var i: i64 = 0;
    while i < txt.len {
        while i < txt.len && (txt[i] == ' ' || txt[i] == '\t' || txt[i] == '\r' || txt[i] == '\n') { i += 1; }
        let s = i;
        while i < txt.len && txt[i] != ' ' && txt[i] != '\t' && txt[i] != '\r' && txt[i] != '\n' { i += 1; }
        if i > s {
            let v, ok = parse_u64_exact(txt[s..i]);
            if ok && v == me { return true; }
        }
    }
    false
}

fn parent_posix(p: const u8[:]) -> const u8[:] {
    if p.len <= 1 { return "/"; }
    var last = p.len - 1;
    while last > 0 && p[last] == '/' { last -= 1; }
    while last > 0 && p[last] != '/' { last -= 1; }
    if last == 0 { return "/"; }
    p[0..last]
}

fn read_bounds(res: MemoryBoundary&, leaf: const u8[:], mount: const u8[:]) {
    res.group_visible = true;
    var cur: u8[>..] = [];
    cur.append(leaf);
    loop {
        let mmax_p = str(cur[..], "/memory.max");
        let mv, mok = read_limit(mmax_p[..]);
        if mok && (!res.has_max || mv < res.memory_max) {
            res.has_max = true;
            res.memory_max = mv;
        }
        let swap_p = str(cur[..], "/memory.swap.max");
        let sv, sok = read_limit(swap_p[..]);
        if sok && sv == 0 { res.swap_disabled = true; }
        if cordis_graph::bytes_eq(cur[..], mount) { break; }
        var par: u8[>..] = [];
        par.append(parent_posix(cur[..]));
        if cordis_graph::bytes_eq(par[..], cur[..]) { break; }
        cur.clear();
        cur.append(par[..]);
    }
}

fn rel_under_posix(group: const u8[:], root: const u8[:], out: u8[>..]&) -> bool {
    if cordis_graph::bytes_eq(group, root) { return true; }
    if cordis_graph::bytes_eq(root, "/") {
        if group.len > 1 && group[0] == '/' {
            out.append(group[1..group.len]);
            return true;
        }
        return false;
    }
    if group.len > root.len && cordis_graph::bytes_eq(group[0..root.len], root) && group[root.len] == '/' {
        out.append(group[(root.len + 1)..group.len]);
        return true;
    }
    false
}

fn join_posix(mount: const u8[:], rel: const u8[:], out: u8[>..]&) {
    out.append(mount);
    if rel.len == 0 { return; }
    if out.len > 0 && out[out.len - 1] != '/' { out.push('/'); }
    out.append(rel);
}

fn read_memory_boundary(cgroup_file: const u8[:], mountinfo_file: const u8[:],
                        require_cgroup2_fs: bool, out: MemoryBoundary&) {
    out.group_visible = false;
    out.has_max = false;
    out.memory_max = 0;
    out.swap_disabled = false;
    if !is_linux() { return; }

    var cgt: u8[>..] = [];
    if !read_file(cgroup_file, cgt) { return; }
    var raw_group: u8[>..] = [];
    var pos:       i64     = 0;
    while pos < cgt.len {
        var eol = pos;
        while eol < cgt.len && cgt[eol] != '\n' { eol += 1; }
        var end = eol;
        if end > pos && cgt[end - 1] == '\r' { end -= 1; }
        let line = cgt[pos..end];
        if line.len >= 3 && line[0] == '0' && line[1] == ':' && line[2] == ':' {
            raw_group.append(line[3..line.len]);
            break;
        }
        pos = eol + 1;
    }
    var group: u8[>..] = [];
    if !normalize_abs_posix(raw_group[..], group) { return; }

    var mit: u8[>..] = [];
    if !read_file(mountinfo_file, mit) { return; }
    pos = 0;
    while pos < mit.len {
        var eol = pos;
        while eol < mit.len && mit[eol] != '\n' { eol += 1; }
        var end = eol;
        if end > pos && mit[end - 1] == '\r' { end -= 1; }
        let line = mit[pos..end];
        pos = eol + 1;

        // Find " - cgroup2 "
        var sep: i64 = -1;
        var k:   i64 = 0;
        while k + 11 <= line.len {
            if cordis_graph::bytes_eq(line[k..(k + 11)], " - cgroup2 ") {
                sep = k;
                break;
            }
            k += 1;
        }
        if sep < 0 { continue; }

        // Parse whitespace-delimited fields 0..4 (id, parent, device, root, mount)
        var fidx: i32     = 0;
        var fi:   i64     = 0;
        var rf:   u8[>..] = [];
        var mf:   u8[>..] = [];
        while fi < sep && fidx < 5 {
            while fi < sep && (line[fi] == ' ' || line[fi] == '\t') { fi += 1; }
            let fs = fi;
            while fi < sep && line[fi] != ' ' && line[fi] != '\t' { fi += 1; }
            if fi > fs {
                if fidx == 3 { decode_mount_path(line[fs..fi], rf); }
                else if fidx == 4 { decode_mount_path(line[fs..fi], mf); }
                fidx += 1;
            }
        }
        if fidx < 5 { continue; }
        var root:  u8[>..] = [];
        var mount: u8[>..] = [];
        if !normalize_abs_posix(rf[..], root) || !normalize_abs_posix(mf[..], mount) { continue; }

        var rel: u8[>..] = [];
        if rel_under_posix(group[..], root[..], rel) {
            var leaf: u8[>..] = [];
            join_posix(mount[..], rel[..], leaf);
            if in_group(leaf[..], require_cgroup2_fs) {
                read_bounds(out, leaf[..], mount[..]);
                continue;
            }
        }
        var leaf2: u8[>..] = [];
        if cordis_graph::bytes_eq(group[..], "/") {
            leaf2.append(mount[..]);
        } else {
            join_posix(mount[..], group[1..group.len], leaf2);
        }
        if in_group(leaf2[..], require_cgroup2_fs) {
            read_bounds(out, leaf2[..], mount[..]);
        }
    }
}

fn process_memory_boundary(out: MemoryBoundary&) {
    read_memory_boundary("/proc/self/cgroup", "/proc/self/mountinfo", true, out);
}
