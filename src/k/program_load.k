// Pure-K program package graph loader (replaces src/program.h).

import os;
import .strutil;
import .fsutil;
import .builtin;
import std;
import .packages;
import .project_graph;
import .buildfile;

struct PlSpan {
    off: i64 = 0,
    len: i64 = 0,
}

struct PlDylib {
    pkg:   i64    = 0,
    name:  PlSpan = PlSpan {},
    any:   PlSpan = PlSpan {},
    win:   PlSpan = PlSpan {},
    macos: PlSpan = PlSpan {},
    linux: PlSpan = PlSpan {},
}

struct PlPkg {
    name:       PlSpan = PlSpan {},
    root:       PlSpan = PlSpan {},
    stdlib:     bool   = false,
    cachekey:   PlSpan = PlSpan {},
    revision:   PlSpan = PlSpan {},
    builtin:    i64    = -1,
    sidecar:    PlSpan = PlSpan {},
    hassidecar: bool   = false,
    // Each list field stores a NUL-separated byte span in g_pl_str.
    csources:         PlSpan = PlSpan {},
    cincludes:        PlSpan = PlSpan {},
    cheaders:         PlSpan = PlSpan {},
    cdefines:         PlSpan = PlSpan {},
    cflags_cc:        PlSpan = PlSpan {},
    cflags_msvc:      PlSpan = PlSpan {},
    clibs:            PlSpan = PlSpan {},
    cmake_target:     PlSpan = PlSpan {},
    cmake_options:    PlSpan = PlSpan {},
    exclude:          PlSpan = PlSpan {},
    main_thread_only: bool   = false,
    output:           PlSpan = PlSpan {},
    has_caps:         bool   = false,
    caps_mask:        u32    = 0,
}

struct PlSource {
    path: PlSpan = PlSpan {},
    text: PlSpan = PlSpan {},
    pkg:  i64    = -1,
}

struct PlDeclPkg {
    name:   PlSpan = PlSpan {},
    text:   PlSpan = PlSpan {},
    ispath: bool   = false,
    dir:    PlSpan = PlSpan {},
    url:    PlSpan = PlSpan {},
    ref_s:  PlSpan = PlSpan {},
    pkg:    i64    = 0,
    line:   i64    = 0,
}

struct PlFileDylib {
    fileidx: i64    = 0,
    lib:     PlSpan = PlSpan {},
}

struct PlDefErr {
    file: PlSpan = PlSpan {},
    line: i64    = 0,
    msg:  PlSpan = PlSpan {},
}

struct PlWarn {
    fileidx: i64    = 0,
    line:    i64    = 0,
    col:     i64    = 0,
    eline:   i64    = 0,
    ecol:    i64    = 0,
    msg:     PlSpan = PlSpan {},
}

var g_pl_str:     u8[>..]          = [];
var g_pl_pkgs:    PlPkg[>..]       = [];
var g_pl_dylibs:  PlDylib[>..]     = [];
var g_pl_req_p:   i64[>..]         = [];
var g_pl_req_dep: i64[>..]         = [];
var g_pl_srcs:    PlSource[>..]    = [];
var g_pl_fdylibs: PlFileDylib[>..] = [];
var g_pl_derrs:   PlDefErr[>..]    = [];
var g_pl_warns:   PlWarn[>..]      = [];

fn pl_reset() {
    g_pl_str.clear();
    g_pl_pkgs.clear();
    g_pl_dylibs.clear();
    g_pl_req_p.clear();
    g_pl_req_dep.clear();
    g_pl_srcs.clear();
    g_pl_fdylibs.clear();
    g_pl_derrs.clear();
    g_pl_warns.clear();
}

fn pl_intern(s: const u8[:]) -> PlSpan {
    let sp = PlSpan { off: g_pl_str.len, len: s.len };
    g_pl_str.append(s);
    sp
}

fn pl_slice(sp: PlSpan) -> const u8[:] {
    g_pl_str[sp.off..(sp.off + sp.len)]
}

fn pl_pkg_has_native(pi: i64) -> bool {
    let p = g_pl_pkgs[pi];
    p.csources.len > 0 || p.cmake_target.len > 0
}

fn pl_pkg_is_fetched_or_builtin(fileidx: i64) -> bool {
    if fileidx < 0 || fileidx >= g_pl_srcs.len { return false; }
    let pi = g_pl_srcs[fileidx].pkg;
    if pi < 0 || pi >= g_pl_pkgs.len { return false; }
    g_pl_pkgs[pi].cachekey.len > 0 || g_pl_pkgs[pi].builtin >= 0
}

fn pl_add_required(pkg: i64, dep: i64) {
    for i in 0..g_pl_req_p.len {
        if g_pl_req_p[i] == pkg && g_pl_req_dep[i] == dep { return; }
    }
    g_pl_req_p.push(pkg);
    g_pl_req_dep.push(dep);
}

fn pl_unpack_list(packed: const u8[:], cur: ShCursor&) -> PlSpan {
    let n = sh_cur_i64(packed, cur);
    var tmp: u8[>..] = [];
    for _ in 0..n {
        let a, b = sh_cur_str(packed, cur);
        tmp.append(packed[a..b]);
        tmp.push(0);
    }
    pl_intern(tmp[..])
}

fn pl_load_sidecar(pi: i64, is_program: bool, err: u8[>..]&) -> bool {
    var sc_path: u8[>..] = [];
    sc_path.append(pl_slice(g_pl_pkgs[pi].root));
    sc_path.append(pl_slice(g_pl_pkgs[pi].name));
    sc_path.append(".build");
    g_pl_pkgs[pi].sidecar = pl_intern(sc_path[..]);

    var packed: u8[>..] = [];
    let rc = sh_load_sidecar(pl_slice(g_pl_pkgs[pi].sidecar), pl_slice(g_pl_pkgs[pi].root),
                             is_program, packed);
    if rc < 0 {
        err.append(packed[..]);
        return false;
    }
    if rc == 0 {
        g_pl_pkgs[pi].hassidecar = false;
        return true;
    }
    g_pl_pkgs[pi].hassidecar = true;
    var cur = ShCursor { pos: 0 };
    g_pl_pkgs[pi].csources = pl_unpack_list(packed[..], cur);
    g_pl_pkgs[pi].cincludes = pl_unpack_list(packed[..], cur);
    g_pl_pkgs[pi].cheaders = pl_unpack_list(packed[..], cur);
    g_pl_pkgs[pi].cdefines = pl_unpack_list(packed[..], cur);
    g_pl_pkgs[pi].cflags_cc = pl_unpack_list(packed[..], cur);
    g_pl_pkgs[pi].cflags_msvc = pl_unpack_list(packed[..], cur);
    g_pl_pkgs[pi].clibs = pl_unpack_list(packed[..], cur);
    let ta, tb = sh_cur_str(packed[..], cur);
    g_pl_pkgs[pi].cmake_target = pl_intern(packed[ta..tb]);
    g_pl_pkgs[pi].cmake_options = pl_unpack_list(packed[..], cur);
    let ma, mb = sh_cur_str(packed[..], cur);
    g_pl_pkgs[pi].main_thread_only = mb > ma && packed[ma] == '1';
    g_pl_pkgs[pi].exclude = pl_unpack_list(packed[..], cur);
    let oa, ob = sh_cur_str(packed[..], cur);
    if is_program { g_pl_pkgs[pi].output = pl_intern(packed[oa..ob]); }
    let dcnt = sh_cur_i64(packed[..], cur);
    for _ in 0..dcnt {
        let na, nb = sh_cur_str(packed[..], cur);
        let aa, ab = sh_cur_str(packed[..], cur);
        let wa, wb = sh_cur_str(packed[..], cur);
        let la, lb = sh_cur_str(packed[..], cur);
        let xa, xb = sh_cur_str(packed[..], cur);
        g_pl_dylibs.push(PlDylib {
            pkg:   pi,
            name:  pl_intern(packed[na..nb]),
            any:   pl_intern(packed[aa..ab]),
            win:   pl_intern(packed[wa..wb]),
            macos: pl_intern(packed[xa..xb]),
            linux: pl_intern(packed[la..lb]),
        });
    }
    true
}

fn pl_check_root(name: const u8[:], root: const u8[:], err: u8[>..]&) -> bool {
    var i: i64 = 1;
    while i < g_pl_pkgs.len {
        if !g_pl_pkgs[i].stdlib && sh_bytes_eq(pl_slice(g_pl_pkgs[i].root), root) {
            err.append("the packages ");
            err.append(pl_slice(g_pl_pkgs[i].name));
            err.append(" and ");
            err.append(name);
            err.append(" have the same root, ");
            err.append(root);
            err.append(": each package needs a directory of its own");
            return false;
        }
        i += 1;
    }
    true
}

fn pl_find_decl(decls: const PlDeclPkg[:], name: const u8[:]) -> i64 {
    for i in 0..decls.len {
        if sh_bytes_eq(pl_slice(decls[i].name), name) { return i; }
    }
    -1
}

fn pl_stdlib_pkg(dir: const u8[:]) -> i64 {
    for i in 0..g_pl_pkgs.len {
        if g_pl_pkgs[i].stdlib && sh_bytes_eq(pl_slice(g_pl_pkgs[i].root), dir) { return i; }
    }
    let idx = g_pl_pkgs.len;
    g_pl_pkgs.push(PlPkg {
        name:   pl_intern("stdlib"),
        root:   pl_intern(dir),
        stdlib: true,
    });
    idx
}

fn pl_load_blessed(be_pkg: const u8[:], be_src: const u8[:], be_ref: const u8[:],
                   stdlib_dirs_nul: const u8[:], exedir: const u8[:], fetch_mode: i64,
                   decls: PlDeclPkg[>..]&, err: u8[>..]&) -> i64 {
    let existing = pl_find_decl(decls[..], be_pkg);
    if existing >= 0 { return decls[existing].pkg; }
    let bi = sh_builtin_lookup(be_pkg);
    var builtindir: u8[>..] = [];
    if bi >= 0 { sh_builtin_srcdir(bi, exedir, builtindir); }

    var src_ispath = false;
    var src_dir:  u8[>..] = [];
    var src_url:  u8[>..] = [];
    var src_ref:  u8[>..] = [];
    var src_text: u8[>..] = [];
    src_text.append(be_src);
    var root: u8[>..] = [];

    var bi_entry: u8[>..] = [];
    if bi >= 0 {
        bi_entry.append(builtindir[..]);
        bi_entry.append(be_pkg);
        bi_entry.append(".k");
    }
    if bi >= 0 && stat_kind(bi_entry[..], true) != 0 {
        src_ispath = true;
        src_dir.append(builtindir[..]);
        root.append(builtindir[..]);
    } else if sh_pkg_is_path_source(be_src) {
        let rel = if sh_starts_with(be_src, "./") { be_src[2..be_src.len] } else { be_src };
        var sp: i64 = 0;
        while sp < stdlib_dirs_nul.len {
            let se = sh_find_byte(stdlib_dirs_nul, sp, 0);
            if se < 0 { break; }
            var cand: u8[>..] = [];
            cand.append(stdlib_dirs_nul[sp..se]);
            cand.append("../");
            cand.append(rel);
            var probe: u8[>..] = [];
            probe.append(cand[..]);
            probe.push('/');
            probe.append(be_pkg);
            probe.append(".k");
            if stat_kind(probe[..], true) != 0 {
                src_ispath = true;
                sh_pkg_dir(cand[..], src_dir);
                break;
            }
            sp = se + 1;
        }
        if src_dir.len == 0 {
            err.append("cannot find the blessed package ");
            err.append(be_pkg);
            err.append(" at ");
            err.append(be_src);
            err.append(" of the source tree");
            return -1;
        }
        if !sh_pkg_root(src_text[..], true, src_dir[..], "", "", be_pkg, fetch_mode, root, err) {
            return -1;
        }
    } else {
        var combined: u8[>..] = [];
        combined.append(be_src);
        combined.push('@');
        combined.append(be_ref);
        var pout: u8[>..] = [];
        let prc = sh_pkg_parse_source(combined[..], "", pout);
        if prc == 0 {
            err.append(pout[..]);
            return -1;
        }
        src_text.clear();
        src_text.append(combined[..]);
        if prc == 1 {
            src_ispath = true;
            sh_pkg_dir(pout[..], src_dir);
        } else {
            let n1 = sh_find_byte(pout[..], 0, 0);
            let n2 = sh_find_byte(pout[..], n1 + 1, 0);
            src_url.append(pout[0..n1]);
            src_ref.append(pout[(n1 + 1)..n2]);
        }
        if !sh_pkg_root(src_text[..], src_ispath, src_dir[..], src_url[..], src_ref[..],
                        be_pkg, fetch_mode, root, err) {
            return -1;
        }
    }

    if !pl_check_root(be_pkg, root[..], err) { return -1; }
    let pi = g_pl_pkgs.len;
    g_pl_pkgs.push(PlPkg {
        name:    pl_intern(be_pkg),
        root:    pl_intern(root[..]),
        stdlib:  false,
        builtin: if bi >= 0 && sh_bytes_eq(root[..], builtindir[..]) { bi } else { -1 },
    });
    var ck:  u8[>..] = [];
    var rev: u8[>..] = [];
    if !sh_pkg_checkout_revision(src_ispath, src_url[..], src_ref[..], root[..], ck, rev, err) {
        return -1;
    }
    g_pl_pkgs[pi].cachekey = pl_intern(ck[..]);
    g_pl_pkgs[pi].revision = pl_intern(rev[..]);
    if !pl_load_sidecar(pi, false, err) { return -1; }
    decls.push(PlDeclPkg {
        name:   pl_intern(be_pkg),
        text:   pl_intern(src_text[..]),
        ispath: src_ispath,
        dir:    pl_intern(src_dir[..]),
        url:    pl_intern(src_url[..]),
        ref_s:  pl_intern(src_ref[..]),
        pkg:    pi,
        line:   0,
    });
    pi
}

fn pl_available(path: const u8[:], rootpath: const u8[:], has_overlay: bool) -> bool {
    (has_overlay && sh_bytes_eq(path, rootpath)) || file_exists(path)
}

// Loads a program's package/import graph into `g_pl_*`.
// Returns true on success; false with top-level error message in `err_out`.
fn sh_program_load(rootpath: const u8[:], stdlib_dirs_nul: const u8[:], exedir: const u8[:],
                   fetch_mode: i64, root_overlay: const u8[:], has_overlay: bool,
                   err_out: u8[>..]&, locked: bool = false, project_test: bool = false) -> bool {
    pl_reset();
    let rootdir = fs_dir_of(rootpath);
    g_pl_pkgs.push(PlPkg {
        name:   pl_intern(fs_path_stem(rootpath)),
        root:   pl_intern(rootdir),
        stdlib: false,
    });
    if !pl_load_sidecar(0, true, err_out) { return false; }

    var decls:       PlDeclPkg[>..] = [];
    var failed_pkgs: u8[>..]        = [];

    var project = str("");
    if kp_discover(if rootdir.len == 0 { "." } else { rootdir }, project) {
        var nodes: KpNode[>..<] = [];
        let testing = has_overlay || project_test;
        let mode = KpMode { offline: fetch_mode == 2, refresh: fetch_mode == 1, write: fetch_mode == 1, strict: locked, test: testing, .. };
        if !kp_resolve(project, mode, nodes, err_out) { return false; }
        for n in nodes {
            if kp_path_eq(n.path[..], project[..]) {
                g_pl_pkgs[0].has_caps = n.has_caps;
                g_pl_pkgs[0].caps_mask = n.caps_mask;
                continue;
            }
            if !n.visible { continue; }
            var dir = str(""); sh_pkg_dir(n.path, dir);
            if !pl_check_root(n.name, dir, err_out) { return false; }
            let pi = g_pl_pkgs.len;
            g_pl_pkgs.push(PlPkg { name: pl_intern(n.name), root: pl_intern(dir), stdlib: false });
            g_pl_pkgs[pi].cachekey = pl_intern(n.digest);
            g_pl_pkgs[pi].revision = pl_intern(n.commit);
            g_pl_pkgs[pi].has_caps = n.has_caps;
            g_pl_pkgs[pi].caps_mask = n.caps_mask;
            if !pl_load_sidecar(pi, false, err_out) { return false; }
            decls.push(PlDeclPkg { name: pl_intern(n.name), text: pl_intern(n.source), ispath: n.commit.len == 0,
                 dir: pl_intern(dir), url: pl_intern(n.source), ref_s: pl_intern(n.commit), pkg: pi, line: 0 });
        }
    } else if locked { return kp_fail(err_out, "--locked requires k.kcl"); }

    // Queue of (path, pkg).
    var q_path: PlSpan[>..] = [];
    var q_pkg:  i64[>..]    = [];
    q_path.push(pl_intern(rootpath));
    q_pkg.push(0);

    // Loaded paths set + importedat map (parallel arrays).
    var loaded:   PlSpan[>..] = [];
    var imp_file: PlSpan[>..] = [];
    var imp_line: i64[>..]    = [];
    loaded.push(q_path[0]);
    imp_file.push(PlSpan {});
    imp_line.push(0);

    while q_path.len > 0 {
        let p_sp = q_path.pop();
        let pkg = q_pkg.pop();
        var path_buf: u8[>..] = [];
        path_buf.append(pl_slice(p_sp));

        var contents: u8[>..] = [];
        if has_overlay && sh_bytes_eq(path_buf[..], rootpath) {
            if root_overlay.len >= 3 && root_overlay[0] == 239 &&
               root_overlay[1] == 187 && root_overlay[2] == 191 {
                contents.append(root_overlay[3..root_overlay.len]);
            } else {
                contents.append(root_overlay);
            }
        } else if !fs_read_source(path_buf[..], contents) {
            var imp_idx: i64 = -1;
            var li:      i64 = 1;
            while li < loaded.len {
                if sh_bytes_eq(pl_slice(loaded[li]), path_buf[..]) {
                    imp_idx = li;
                    break;
                }
                li += 1;
            }
            if imp_idx < 0 {
                err_out.append("cannot open file: ");
                err_out.append(path_buf[..]);
                return false;
            }
            var emsg: u8[>..] = "cannot open file: ";
            emsg.append(path_buf[..]);
            g_pl_derrs.push(PlDefErr {
                file: imp_file[imp_idx],
                line: imp_line[imp_idx],
                msg:  pl_intern(emsg[..]),
            });
            continue;
        }

        let fileidx = g_pl_srcs.len;
        let path_sp = pl_intern(path_buf[..]);
        let text_sp = pl_intern(contents[..]);
        g_pl_srcs.push(PlSource { path: path_sp, text: text_sp, pkg: pkg });

        var imp_buf:  u8[>..] = [];
        var dlib_buf: u8[>..] = [];
        sh_scan_imports_into(contents[..], imp_buf, dlib_buf);

        var dp: i64 = 0;
        while dp < dlib_buf.len {
            let de = sh_find_byte(dlib_buf[..], dp, 0);
            if de < 0 { break; }
            g_pl_fdylibs.push(PlFileDylib { fileidx: fileidx, lib: pl_intern(dlib_buf[dp..de]) });
            dp = de + 1;
        }

        var cur = ShCursor { pos: 0 };
        while cur.pos < imp_buf.len {
            let pa, pb = sh_cur_str(imp_buf[..], cur);
            let sa, sb = sh_cur_str(imp_buf[..], cur);
            let ra, rb = sh_cur_str(imp_buf[..], cur);
            let ln = sh_cur_i64(imp_buf[..], cur);
            let col = sh_cur_i64(imp_buf[..], cur);
            let eln = sh_cur_i64(imp_buf[..], cur);
            let ecol = sh_cur_i64(imp_buf[..], cur);
            let ipath = imp_buf[pa..pb];
            let isrc = imp_buf[sa..sb];
            let irel = rb > ra && imp_buf[ra] == '1';

            var pkgname: u8[>..] = [];
            var imppkg:  i64     = pkg;
            var imppath: u8[>..] = [];
            var ierr:    u8[>..] = [];
            var skip = false;

            if isrc.len > 0 {
                if sh_nul_contains(failed_pkgs[..], ipath) { continue; }
                pkgname.append(ipath);
                var pout: u8[>..] = [];
                let prc = sh_pkg_parse_source(isrc, fs_dir_of(path_buf[..]), pout);
                var s_ispath = false;
                var s_dir: u8[>..] = [];
                var s_url: u8[>..] = [];
                var s_ref: u8[>..] = [];
                if prc == 0 {
                    ierr.append(pout[..]);
                } else if prc == 1 {
                    s_ispath = true;
                    sh_pkg_dir(pout[..], s_dir);
                } else {
                    let n1 = sh_find_byte(pout[..], 0, 0);
                    let n2 = sh_find_byte(pout[..], n1 + 1, 0);
                    s_url.append(pout[0..n1]);
                    s_ref.append(pout[(n1 + 1)..n2]);
                }
                if project.len > 0 && ierr.len == 0 {
                    var canonical = str("");
                    if !s_ispath || !realpath(s_dir, canonical) || canonical[..] != project[..] || pkg != 0 {
                        ierr.append("declare external sources in k.kcl");
                    }
                }
                if ierr.len == 0 {
                    var di = pl_find_decl(decls[..], ipath);
                    if fileidx == 0 {
                        if di >= 0 {
                            ierr.append("the package ");
                            ierr.append(ipath);
                            ierr.append(" is declared twice");
                        } else {
                            var root: u8[>..] = [];
                            if sh_pkg_root(isrc, s_ispath, s_dir[..], s_url[..], s_ref[..],
                                           ipath, fetch_mode, root, ierr) &&
                               pl_check_root(ipath, root[..], ierr) {
                                let pi = g_pl_pkgs.len;
                                g_pl_pkgs.push(PlPkg {
                                    name:   pl_intern(ipath),
                                    root:   pl_intern(root[..]),
                                    stdlib: false,
                                });
                                var ck:  u8[>..] = [];
                                var rev: u8[>..] = [];
                                if sh_pkg_checkout_revision(s_ispath, s_url[..], s_ref[..],
                                                            root[..], ck, rev, ierr) {
                                    g_pl_pkgs[pi].cachekey = pl_intern(ck[..]);
                                    g_pl_pkgs[pi].revision = pl_intern(rev[..]);
                                    if pl_load_sidecar(pi, false, ierr) {
                                        di = decls.len;
                                        decls.push(PlDeclPkg {
                                            name:   pl_intern(ipath),
                                            text:   pl_intern(isrc),
                                            ispath: s_ispath,
                                            dir:    pl_intern(s_dir[..]),
                                            url:    pl_intern(s_url[..]),
                                            ref_s:  pl_intern(s_ref[..]),
                                            pkg:    pi,
                                            line:   ln,
                                        });
                                    }
                                }
                            }
                        }
                    } else {
                        if di < 0 {
                            var bp: u8[>..] = [];
                            var bs: u8[>..] = [];
                            var br: u8[>..] = [];
                            if sh_blessed_lookup(ipath, bp, bs, br) && sh_bytes_eq(bp[..], ipath) {
                                let bpi = pl_load_blessed(bp[..], bs[..], br[..], stdlib_dirs_nul,
                                                          exedir, fetch_mode, decls, ierr);
                                if bpi >= 0 { di = pl_find_decl(decls[..], ipath); }
                            }
                        }
                    }
                    if ierr.len == 0 {
                        if di < 0 {
                            var sfr: u8[>..] = [];
                            sh_pkg_source_for_root(isrc, s_ispath, s_dir[..], rootdir, sfr);
                            ierr.append(pl_slice(g_pl_pkgs[pkg].name));
                            ierr.append(" needs the package ");
                            ierr.append(ipath);
                            ierr.append(": add\n    import ");
                            ierr.append(ipath);
                            ierr.append(" from \"");
                            ierr.append(sfr[..]);
                            ierr.append("\";\nto ");
                            ierr.append(rootpath);
                            ierr.append(" (packages are declared by the root file only)");
                        } else {
                            let d = decls[di];
                            let same_src = d.ispath == s_ispath &&
                                (if d.ispath { sh_bytes_eq(pl_slice(d.dir), s_dir[..]) }
                                 else { sh_bytes_eq(pl_slice(d.url), s_url[..]) });
                            if fileidx != 0 && !same_src {
                                ierr.append(pl_slice(g_pl_pkgs[pkg].name));
                                ierr.append(" needs the package ");
                                ierr.append(ipath);
                                ierr.append(" from ");
                                ierr.append(isrc);
                                ierr.append(", which ");
                                ierr.append(rootpath);
                                ierr.push(':');
                                sh_append_i64(ierr, d.line);
                                ierr.append(" declared from a different source, ");
                                ierr.append(pl_slice(d.text));
                            } else {
                                if fileidx != 0 && !sh_bytes_eq(pl_slice(d.ref_s), s_ref[..]) {
                                    var wmsg: u8[>..] = [];
                                    wmsg.append(pl_slice(g_pl_pkgs[pkg].name));
                                    wmsg.append(" needs the package ");
                                    wmsg.append(ipath);
                                    wmsg.append(" at ");
                                    wmsg.append(s_ref[..]);
                                    wmsg.append(", which ");
                                    wmsg.append(rootpath);
                                    wmsg.push(':');
                                    sh_append_i64(wmsg, d.line);
                                    wmsg.append(" declares at ");
                                    wmsg.append(pl_slice(d.ref_s));
                                    g_pl_warns.push(PlWarn {
                                        fileidx: fileidx,
                                        line:    ln, col: col, eline: eln, ecol: ecol,
                                        msg:     pl_intern(wmsg[..]),
                                    });
                                }
                                imppkg = d.pkg;
                                if fileidx != 0 && pkg != imppkg {
                                    pl_add_required(pkg, imppkg);
                                }
                                imppath.append(pl_slice(g_pl_pkgs[imppkg].root));
                                imppath.append(ipath);
                                imppath.append(".k");
                            }
                        }
                    }
                }
            } else if irel {
                imppath.append(fs_dir_of(path_buf[..]));
                imppath.append(ipath);
                imppath.append(".k");
            } else {
                var local: u8[>..] = [];
                local.append(pl_slice(g_pl_pkgs[pkg].root));
                local.append(ipath);
                local.append(".k");
                let sl = sh_find_byte(ipath, 0, '/');
                let first = if sl >= 0 { ipath[0..sl] } else { ipath };
                let rest = if sl >= 0 { ipath[(sl + 1)..ipath.len] } else { first };
                var di = pl_find_decl(decls[..], first);
                if di >= 0 && decls[di].pkg == pkg { di = -1; }
                if di < 0 && sh_nul_contains(failed_pkgs[..], first) {
                    skip = true;
                }
                if !skip {
                    let local_avail = pl_available(local[..], rootpath, has_overlay);
                    var bp: u8[>..] = [];
                    var bs: u8[>..] = [];
                    var br: u8[>..] = [];
                    let is_blessed = project.len == 0 && di < 0 && !local_avail && sh_blessed_lookup(first, bp, bs, br);
                    if is_blessed { pkgname.append(bp[..]); }
                    if di >= 0 {
                        if local_avail {
                            ierr.append(ipath);
                            ierr.append(" is both a file of this package (");
                            ierr.append(local[..]);
                            ierr.append(") and the declared package ");
                            ierr.append(first);
                            ierr.append("'s module");
                        } else {
                            imppkg = decls[di].pkg;
                            pl_add_required(pkg, imppkg);
                            imppath.append(pl_slice(g_pl_pkgs[imppkg].root));
                            imppath.append(rest);
                            imppath.append(".k");
                        }
                    } else if is_blessed {
                        let bpi = pl_load_blessed(bp[..], bs[..], br[..], stdlib_dirs_nul,
                                                  exedir, fetch_mode, decls, ierr);
                        if bpi >= 0 {
                            imppkg = bpi;
                            imppath.append(pl_slice(g_pl_pkgs[imppkg].root));
                            imppath.append(rest);
                            imppath.append(".k");
                        }
                    } else if local_avail {
                        imppath.append(local[..]);
                    } else {
                        var found_std = false;
                        var sp: i64 = 0;
                        while sp < stdlib_dirs_nul.len {
                            let se = sh_find_byte(stdlib_dirs_nul, sp, 0);
                            if se < 0 { break; }
                            let sdir = stdlib_dirs_nul[sp..se];
                            var cand: u8[>..] = [];
                            cand.append(sdir);
                            cand.append(ipath);
                            cand.append(".k");
                            if pl_available(cand[..], rootpath, has_overlay) {
                                imppath.append(cand[..]);
                                imppkg = pl_stdlib_pkg(sdir);
                                found_std = true;
                                break;
                            }
                            sp = se + 1;
                        }
                        if !found_std {
                            var mname: u8[>..] = [];
                            for mi in 0..ipath.len {
                                mname.push(if ipath[mi] == '/' { '.' } else { ipath[mi] });
                            }
                            var l_abs: u8[>..] = [];
                            fs_abs_path(local[..], l_abs);
                            var l_sl: u8[>..] = [];
                            sh_pkg_forward_slashes(l_abs[..], l_sl);
                            ierr.append("cannot find the module ");
                            ierr.append(mname[..]);
                            ierr.append(", looked for\n    ");
                            ierr.append(l_sl[..]);
                            var havestd = false;
                            sp = 0;
                            while sp < stdlib_dirs_nul.len {
                                let se = sh_find_byte(stdlib_dirs_nul, sp, 0);
                                if se < 0 { break; }
                                let sdir = stdlib_dirs_nul[sp..se];
                                var stdk: u8[>..] = [];
                                stdk.append(sdir);
                                stdk.append("std.k");
                                if file_exists(stdk[..]) {
                                    havestd = true;
                                    var cand: u8[>..] = [];
                                    cand.append(sdir);
                                    cand.append(ipath);
                                    cand.append(".k");
                                    var cabs: u8[>..] = [];
                                    fs_abs_path(cand[..], cabs);
                                    ierr.append("\n    ");
                                    sh_pkg_forward_slashes(cabs[..], ierr);
                                }
                                sp = se + 1;
                            }
                            if !havestd {
                                ierr.append("\nand found no standard library, looking in");
                                sp = 0;
                                while sp < stdlib_dirs_nul.len {
                                    let se = sh_find_byte(stdlib_dirs_nul, sp, 0);
                                    if se < 0 { break; }
                                    var dabs: u8[>..] = [];
                                    fs_abs_path(stdlib_dirs_nul[sp..se], dabs);
                                    ierr.append("\n    ");
                                    sh_pkg_forward_slashes(dabs[..], ierr);
                                    sp = se + 1;
                                }
                                ierr.append("\nset --stdlib or K_STDLIB to its directory");
                            }
                        }
                    }
                }
            }

            if skip { continue; }
            if ierr.len > 0 {
                g_pl_derrs.push(PlDefErr {
                    file: path_sp,
                    line: ln,
                    msg:  pl_intern(ierr[..]),
                });
                if pkgname.len > 0 && pl_find_decl(decls[..], pkgname[..]) < 0 {
                    failed_pkgs.append(pkgname[..]);
                    failed_pkgs.push(0);
                }
                continue;
            }
            var seen = false;
            for li in 0..loaded.len {
                if sh_bytes_eq(pl_slice(loaded[li]), imppath[..]) {
                    seen = true;
                    break;
                }
            }
            if !seen {
                let imp_sp = pl_intern(imppath[..]);
                loaded.push(imp_sp);
                imp_file.push(path_sp);
                imp_line.push(ln);
                q_path.push(imp_sp);
                q_pkg.push(imppkg);
            }
        }
    }

    // Validate every sidecar's dylibs entries against extern blocks (program.h:436-461).
    var scanned_libs: u8[>..]  = [];
    var sc_off:       i64[>..] = [];
    var sc_len:       i64[>..] = [];
    var sc_done:      i64[>..] = [];
    for _ in 0..g_pl_pkgs.len {
        sc_off.push(0);
        sc_len.push(0);
        sc_done.push(0);
    }
    for di in 0..g_pl_dylibs.len {
        let d = g_pl_dylibs[di];
        let p = d.pkg;
        let dname = pl_slice(d.name);
        var is_decl = false;
        for fi in 0..g_pl_fdylibs.len {
            let fd = g_pl_fdylibs[fi];
            if sh_bytes_eq(pl_slice(fd.lib), dname) && (p == 0 || g_pl_srcs[fd.fileidx].pkg == p) {
                is_decl = true;
                break;
            }
        }
        var q: i64 = 1;
        while q < g_pl_pkgs.len && !is_decl {
            let pq = g_pl_pkgs[q];
            if (p == 0 || q == p) && !pq.stdlib && pq.builtin < 0 && pq.root.len > 0 {
                if sc_done[q] == 0 {
                    var en: u8[>..] = [];
                    var el: u8[>..] = [];
                    sh_pkg_extern_names(pl_slice(pq.root), pl_slice(pq.exclude), en, el);
                    sc_off[q] = scanned_libs.len;
                    sc_len[q] = el.len;
                    scanned_libs.append(el[..]);
                    sc_done[q] = 1;
                }
                if sh_nul_contains(scanned_libs[sc_off[q]..(sc_off[q] + sc_len[q])], dname) {
                    is_decl = true;
                }
            }
            q += 1;
        }
        if !is_decl {
            err_out.append(pl_slice(g_pl_pkgs[p].sidecar));
            err_out.append(": dylibs maps ");
            err_out.append(dname);
            err_out.append(", which no extern block ");
            err_out.append(if p == 0 { "in the program" } else { "of the package" });
            err_out.append(" names");
            return false;
        }
    }
    true
}

// Encodes `stdlib_dirs_nul` + loaded package roots/dylibs/main_thread_only/deferred_import_errors
// into the exact `sdirs_nul` control-byte protocol consumed by `comp_load_program_fs_ov`.
fn sh_pl_build_sdirs_nul(stdlib_dirs_nul: const u8[:], out: u8[>..]&) {
    out.append(stdlib_dirs_nul);
    for pi in 0..g_pl_pkgs.len {
        let pk = g_pl_pkgs[pi];
        if pi >= 1 && !pk.stdlib && pk.name.len > 0 && pk.root.len > 0 {
            out.push(1);
            out.append(pl_slice(pk.name));
            out.push(2);
            out.append(pl_slice(pk.root));
            out.push(0);
        }
        if pk.main_thread_only {
            out.push(4);
            if pi >= 1 { out.append(pl_slice(pk.name)); }
            out.push(0);
        }
        if pk.has_caps {
            out.push(6);
            if pi >= 1 { out.append(pl_slice(pk.name)); }
            out.push(2);
            sh_append_i64(out, pk.caps_mask);
            out.push(0);
        }
    }
    for di in 0..g_pl_dylibs.len {
        let d = g_pl_dylibs[di];
        out.push(3);
        if d.pkg >= 1 { out.append(pl_slice(g_pl_pkgs[d.pkg].name)); }
        out.push(2);
        out.append(pl_slice(d.name));
        out.push(2);
        out.append(pl_slice(d.any));
        out.push(2);
        out.append(pl_slice(d.win));
        out.push(2);
        out.append(pl_slice(d.macos));
        out.push(2);
        out.append(pl_slice(d.linux));
        out.push(0);
    }
    for ei in 0..g_pl_derrs.len {
        let de = g_pl_derrs[ei];
        out.push(5);
        out.append(pl_slice(de.file));
        out.push(2);
        sh_append_i64(out, de.line);
        out.push(2);
        out.append(pl_slice(de.msg));
        out.push(0);
    }
}
