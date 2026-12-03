// Pure-K blessed package table lookup and builtin package link-file resolver
// (replaces src/builtin.h).

import os;
import .strutil;
import .fsutil;

// Looks up `import_name` in the embedded blessed table (`src/blessed.txt`).
// Writes `package`, `source`, `ref` into the output builders when found.
fn sh_blessed_lookup(import_name: const u8[:], pkg_out: u8[>..]&, src_out: u8[>..]&, ref_out: u8[>..]&) -> bool {
    var table: u8[>..] = [];
    klang_sh_host_builtin_blessed();
    fs_read_host_reply(table);
    var pos: i64 = 0;
    while pos < table.len {
        var end = sh_find_byte(table[..], pos, '\n');
        if end < 0 { end = table.len; }
        var lend = end;
        let hash = sh_find_byte(table[pos..end], 0, '#');
        if hash >= 0 { lend = pos + hash; }
        var fs: i64[4] = [0; 4];
        var fe: i64[4] = [0; 4];
        var nf: i64    = 0;
        var i = pos;
        while i < lend && nf < 4 {
            while i < lend && (table[i] == ' ' || table[i] == '\t' || table[i] == '\r') { i += 1; }
            if i >= lend { break; }
            let st = i;
            while i < lend && table[i] != ' ' && table[i] != '\t' && table[i] != '\r' { i += 1; }
            fs[nf] = st;
            fe[nf] = i;
            nf += 1;
        }
        // Reject lines with >4 fields too.
        var extra = false;
        while i < lend {
            if table[i] != ' ' && table[i] != '\t' && table[i] != '\r' { extra = true; break; }
            i += 1;
        }
        if nf == 4 && !extra && sh_bytes_eq(table[fs[0]..fe[0]], import_name) {
            pkg_out.append(table[fs[1]..fe[1]]);
            src_out.append(table[fs[2]..fe[2]]);
            ref_out.append(table[fs[3]..fe[3]]);
            return true;
        }
        pos = end + 1;
    }
    false
}

fn sh_builtin_info(idx: i64, name_out: u8[>..]&, srcdir_out: u8[>..]&, rspdir_out: u8[>..]&) -> bool, bool {
    if klang_sh_host_builtin_info(idx) == 0 { return false, false; }
    var buf: u8[>..] = [];
    fs_read_host_reply(buf);
    var cur = ShCursor { pos: 0 };
    let n0, n1 = sh_cur_str(buf[..], cur);
    let s0, s1 = sh_cur_str(buf[..], cur);
    let r0, r1 = sh_cur_str(buf[..], cur);
    let h0, h1 = sh_cur_str(buf[..], cur);
    name_out.append(buf[n0..n1]);
    srcdir_out.append(buf[s0..s1]);
    rspdir_out.append(buf[r0..r1]);
    return true, h1 > h0 && buf[h0] == '1';
}

fn sh_builtin_lookup(pkg_name: const u8[:]) -> i64 {
    let n = klang_sh_host_builtin_count();
    for i in 0..n {
        var name: u8[>..] = [];
        var sd:   u8[>..] = [];
        var rd:   u8[>..] = [];
        let ok, _ = sh_builtin_info(i, name, sd, rd);
        if ok && sh_bytes_eq(name[..], pkg_name) { return i; }
    }
    -1
}

// Collects NUL-terminated import names of blessed packages compiled into this binary.
fn sh_builtin_installed_imports(out_nul: u8[>..]&, count_out: i64&) {
    var table: u8[>..] = [];
    klang_sh_host_builtin_blessed();
    fs_read_host_reply(table);
    var pos: i64 = 0;
    while pos < table.len {
        var end = sh_find_byte(table[..], pos, '\n');
        if end < 0 { end = table.len; }
        var lend = end;
        let hash = sh_find_byte(table[pos..end], 0, '#');
        if hash >= 0 { lend = pos + hash; }
        var fs: i64[4] = [0; 4];
        var fe: i64[4] = [0; 4];
        var nf: i64    = 0;
        var i = pos;
        while i < lend && nf < 4 {
            while i < lend && (table[i] == ' ' || table[i] == '\t' || table[i] == '\r') { i += 1; }
            if i >= lend { break; }
            let st = i;
            while i < lend && table[i] != ' ' && table[i] != '\t' && table[i] != '\r' { i += 1; }
            fs[nf] = st;
            fe[nf] = i;
            nf += 1;
        }
        var extra = false;
        while i < lend {
            if table[i] != ' ' && table[i] != '\t' && table[i] != '\r' { extra = true; break; }
            i += 1;
        }
        if nf == 4 && !extra && sh_builtin_lookup(table[fs[1]..fe[1]]) >= 0 {
            out_nul.append(table[fs[0]..fe[0]]);
            out_nul.push(0);
            count_out += 1;
        }
        pos = end + 1;
    }
}

fn sh_builtin_srcdir(idx: i64, exedir: const u8[:], out: u8[>..]&) {
    var name: u8[>..] = [];
    var sd:   u8[>..] = [];
    var rd:   u8[>..] = [];
    let ok, _ = sh_builtin_info(idx, name, sd, rd);
    if !ok { return; }
    if sd.len > 0 {
        var entry: u8[>..] = [];
        entry.append(sd[..]);
        entry.append(name[..]);
        entry.append(".k");
        if stat_kind(entry[..], true) != 0 {
            out.append(sd[..]);
            return;
        }
    }
    var beside: u8[>..] = [];
    beside.append(exedir);
    beside.append("pkg/");
    beside.append(name[..]);
    beside.push('/');
    for i in 0..beside.len {
        if beside[i] == '\\' { beside[i] = '/'; }
    }
    out.append(beside[..]);
}

fn sh_absolute_link_file(rsp: const u8[:], pkgname: const u8[:], style: const u8[:],
                         out_path: u8[>..]&, err: u8[>..]&) -> bool {
    var text: u8[>..] = [];
    if !read_file(rsp, text) {
        err.append("cannot read ");
        err.append(rsp);
        return false;
    }
    var abs_rsp: u8[>..] = [];
    fs_abs_path(rsp, abs_rsp);
    let dir = fs_parent_of(abs_rsp[..]);

    var rendered: u8[>..] = [];
    var pos:      i64     = 0;
    while pos < text.len {
        let start = pos;
        var end = sh_find_byte(text[..], pos, '\n');
        if end < 0 { end = text.len; }
        var lend = end;
        if lend > start && text[lend - 1] == '\r' { lend -= 1; }
        pos = end + 1;
        if lend <= start { continue; }
        var ia = start;
        var ib = lend;
        if ib - ia > 1 && text[ia] == '"' && text[ib - 1] == '"' {
            ia += 1;
            ib -= 1;
        }
        var item: u8[>..] = [];
        item.append(text[ia..ib]);
        if item.len > 0 && item[0] != '-' && !fs_is_abs_path(item[..]) {
            var cand: u8[>..] = [];
            fs_join_path(dir, item[..], cand);
            if stat_kind(cand[..], true) != 0 {
                var norm: u8[>..] = [];
                fs_norm_path(cand[..], norm);
                item.clear();
                item.append(norm[..]);
            }
        }
        if sh_find_byte(item[..], 0, ' ') >= 0 {
            rendered.push('"');
            rendered.append(item[..]);
            rendered.push('"');
        } else {
            rendered.append(item[..]);
        }
        rendered.push('\n');
    }

    var kh: u8[>..] = [];
    fs_klang_home(kh);
    var h8: u8[>..] = [];
    fs_fnv1a_hex8(dir, h8);
    var dest: u8[>..] = [];
    dest.append(kh[..]);
    dest.append("/build/builtin/");
    dest.append(pkgname);
    dest.push('-');
    dest.append(h8[..]);
    dest.append("/link-");
    dest.append(style);
    dest.append(".rsp");

    var old: u8[>..] = [];
    if read_file(dest[..], old) && sh_bytes_eq(old[..], rendered[..]) {
        out_path.append(dest[..]);
        return true;
    }
    let _ = fs_make_dirs(fs_parent_of(dest[..]));
    var lpath: u8[>..] = [];
    lpath.append(dest[..]);
    lpath.append(".lock");
    var wait_msg: u8[>..] = [];
    wait_msg.append("waiting for another klang writing the link file of ");
    wait_msg.append(pkgname);
    let lk = klang_sh_host_lock_acquire(lpath[..], wait_msg[..], 0);
    if lk < 0 {
        fs_read_host_err(err);
        return false;
    }
    defer klang_sh_host_lock_release(lk);
    if !fs_write_file_if_changed(dest[..], rendered[..]) {
        err.append("cannot write ");
        err.append(dest[..]);
        return false;
    }
    out_path.append(dest[..]);
    true
}

fn sh_builtin_package_link_file_raw(name: const u8[:], has_symbols: bool, rspdir: const u8[:],
                                    style: const u8[:], exedir: const u8[:],
                                    out_path: u8[>..]&, err: u8[>..]&) -> bool {
    if !sh_bytes_eq(style, "msvc") && !sh_bytes_eq(style, "cc") {
        err.append("the link style is msvc or cc, not ");
        err.append(style);
        return false;
    }
    if !has_symbols {
        err.append("the package ");
        err.append(name);
        err.append(" has no native part to link");
        return false;
    }
    var fname: u8[>..] = [];
    fname.append("link-");
    fname.append(style);
    fname.append(".rsp");
    if rspdir.len > 0 {
        var recorded: u8[>..] = [];
        recorded.append(rspdir);
        recorded.push('/');
        recorded.append(fname[..]);
        if stat_kind(recorded[..], true) != 0 {
            out_path.append(recorded[..]);
            return true;
        }
    }
    var beside: u8[>..] = [];
    beside.append(exedir);
    beside.append("pkg/");
    beside.append(name);
    var shipped: u8[>..] = [];
    shipped.append(beside[..]);
    shipped.push('/');
    shipped.append(fname[..]);
    if stat_kind(shipped[..], true) != 0 {
        return sh_absolute_link_file(shipped[..], name, style, out_path, err);
    }
    err.append("cannot find ");
    err.append(fname[..]);
    err.append(" of the builtin package ");
    err.append(name);
    err.append(" (looked in ");
    if rspdir.len > 0 {
        err.append(rspdir);
        err.append(" and ");
    }
    err.append(beside[..]);
    err.push(')');
    false
}

fn sh_builtin_package_link_file(idx: i64, style: const u8[:], exedir: const u8[:],
                                out_path: u8[>..]&, err: u8[>..]&) -> bool {
    var name: u8[>..] = [];
    var sd:   u8[>..] = [];
    var rd:   u8[>..] = [];
    let ok, has_sym = sh_builtin_info(idx, name, sd, rd);
    if !ok {
        err.append("invalid builtin package index");
        return false;
    }
    sh_builtin_package_link_file_raw(name[..], has_sym, rd[..], style, exedir, out_path, err)
}

fn sh_builtin_link_file(import_name: const u8[:], style: const u8[:], exedir: const u8[:],
                        out_path: u8[>..]&, err: u8[>..]&) -> bool {
    var pkg: u8[>..] = [];
    var src: u8[>..] = [];
    var r:   u8[>..] = [];
    if !sh_blessed_lookup(import_name, pkg, src, r) {
        err.append("--");
        err.append(import_name);
        err.append("-link: no blessed package is imported as ");
        err.append(import_name);
        return false;
    }
    let idx = sh_builtin_lookup(pkg[..]);
    if idx < 0 {
        err.append("this compiler was built without the package ");
        err.append(pkg[..]);
        err.append(" (configure with -DK_BUILTIN_LIBS=all); k build and k run fetch and build it instead");
        return false;
    }
    sh_builtin_package_link_file(idx, style, exedir, out_path, err)
}
