// Pure-K self-hosted compiler — multi-file program loader & import graph
// (`src/program.h`).
//
// Performance & K-idiomatic design:
// - Loads root file and transitive imports directly from disk via `os::read_file`
//   and `os::file_exists` (or from an in-memory NUL-delimited bundle for tests).
// - Tracks loaded source files, package roots, import edges, namespace-alias
//   validation, and post-order topological global initialization order in flat
//   arenas with zero C++ callbacks.

import os;
import strutil;
import sha256;
import .token;
import .ast;
import .parser;
import .fails_lower;
import .derive_lower;
import .async_lower;
import .resolve;

struct ProgPackage {
    name:             AstSpan = AstSpan {},
    root:             AstSpan = AstSpan {},
    is_stdlib:        bool    = false,
    main_thread_only: bool    = false,
    has_caps:         bool    = false,
    caps_mask:        u32     = 0,
}

struct ProgDylib {
    pkg:       i32     = 0,
    name:      AstSpan = AstSpan {},
    any:       AstSpan = AstSpan {},
    onwindows: AstSpan = AstSpan {},
    onmacos:   AstSpan = AstSpan {},
    onlinux:   AstSpan = AstSpan {},
}

struct ProgFile {
    path:    AstSpan = AstSpan {},
    pkg:     i32     = 0,
    rank:    i32     = 0,
    imp_off: u32     = 0,
    imp_len: u32     = 0,
}

struct ProgQueueItem {
    path:        AstSpan = AstSpan {},
    pkg:         i32     = 0,
    imp_fileidx: i32     = -1,
    imp_line:    u32     = 0,
    imp_col:     u32     = 0,
    imp_end_ln:  u32     = 0,
    imp_end_col: u32     = 0,
}

var g_prog_pkgs:      ProgPackage[>..<]   = [];
var g_prog_files:     ProgFile[>..<]      = [];
var g_prog_edges:     i32[>..<]           = [];
var g_prog_globals:   u32[>..<]           = [];
var g_prog_queue:     ProgQueueItem[>..<] = [];
var g_prog_decl_name: AstSpan[>..<]       = [];
var g_prog_decl_pkg:  i32[>..<]           = [];
var g_prog_dylibs:    ProgDylib[>..<]     = [];
var g_prog_tmp:       u8[>..<]            = [];
var g_prog_tmp2:      u8[>..<]            = [];

// DFS scratch state for import-order global ranking.
var g_prog_dfs_state: u8[>..<] = [];
var g_prog_dfs_next:  i32      = 0;

// Optional LSP program-loading extensions (zero overhead in CLI compilation).
var g_prog_keep_srcs: bool          = false;
var g_prog_offline:   bool          = false;
var g_prog_file_srcs: AstSpan[>..<] = [];
var g_prog_imp_paths: AstSpan[>..<] = [];
var g_prog_ov_buf:    u8[>..<]      = [];
var g_prog_ov_p_off:  u32[>..<]     = [];
var g_prog_ov_p_len:  u32[>..<]     = [];
var g_prog_ov_t_off:  u32[>..<]     = [];
var g_prog_ov_t_len:  u32[>..<]     = [];

fn prog_overlay_clear() {
    g_prog_ov_buf.clear();
    g_prog_ov_p_off.clear();
    g_prog_ov_p_len.clear();
    g_prog_ov_t_off.clear();
    g_prog_ov_t_len.clear();
}

fn prog_norm_path_into(path: const u8[:], out: u8[>..]&) {
    var p: u8[>..] = [];
    var i: i64     = 0;
    while i < path.len {
        let c = path[i];
        p.push(if c == '\\' { '/' } else { c });
        i += 1;
    }
    let abs = p.len > 0 && p[0] == '/';
    let has_drive = p.len >= 2 && sh_is_alpha(p[0]) && p[1] == ':';
    var seg_s: i64[>..] = [];
    var seg_e: i64[>..] = [];
    var pos:   i64      = 0;
    if has_drive {
        pos = 2;
        if pos < p.len && p[pos] == '/' { pos += 1; }
    }
    while pos < p.len {
        while pos < p.len && p[pos] == '/' { pos += 1; }
        if pos >= p.len { break; }
        var end = pos;
        while end < p.len && p[end] != '/' { end += 1; }
        let seg = p[pos..end];
        if seg.len == 1 && seg[0] == '.' {
            // drop
        } else if seg.len == 2 && seg[0] == '.' && seg[1] == '.' {
            if seg_s.len > 0 {
                let ps = seg_s[seg_s.len - 1];
                let pe = seg_e[seg_e.len - 1];
                if !(pe - ps == 2 && p[ps] == '.' && p[ps + 1] == '.') {
                    seg_s.pop();
                    seg_e.pop();
                } else if !abs && !has_drive {
                    seg_s.push(pos);
                    seg_e.push(end);
                }
            } else if !abs && !has_drive {
                seg_s.push(pos);
                seg_e.push(end);
            }
        } else {
            seg_s.push(pos);
            seg_e.push(end);
        }
        pos = end;
    }
    if has_drive {
        out.push(sh_to_lower(p[0]));
        out.push(':');
        out.push('/');
    } else if abs {
        out.push('/');
    }
    var si: i64 = 0;
    while si < seg_s.len {
        if si > 0 { out.push('/'); }
        out.append(p[seg_s[si]..seg_e[si]]);
        si += 1;
    }
}

fn prog_overlay_add(path: const u8[:], text: const u8[:]) {
    var norm: u8[>..] = [];
    prog_norm_path_into(path, norm);
    let po = g_prog_ov_buf.len as u32;
    g_prog_ov_buf.append(norm[..]);
    let to = g_prog_ov_buf.len as u32;
    g_prog_ov_buf.append(text);
    g_prog_ov_p_off.push(po);
    g_prog_ov_p_len.push(norm.len as u32);
    g_prog_ov_t_off.push(to);
    g_prog_ov_t_len.push(text.len as u32);
}

fn prog_overlay_find(path: const u8[:]) -> i64 {
    var norm: u8[>..] = [];
    prog_norm_path_into(path, norm);
    var i: i64 = 0;
    while i < g_prog_ov_p_off.len {
        let po = g_prog_ov_p_off[i] as i64;
        let pl = g_prog_ov_p_len[i] as i64;
        if pl == norm.len && sh_bytes_eq(g_prog_ov_buf[po..(po + pl)], norm[..]) {
            return i;
        }
        i += 1;
    }
    return -1;
}

fn prog_file_exists_or_ov(path: const u8[:]) -> bool {
    if g_prog_ov_p_off.len > 0 && prog_overlay_find(path) >= 0 { return true; }
    return file_exists(path);
}

fn prog_is_remote_source(s: const u8[:]) -> bool {
    if sh_find_sub(s, 0, "://") >= 0 { return true; }
    if sh_starts_with(s, "git@") { return true; }
    if sh_find_byte(s, 0, '@') >= 0 { return true; }
    return false;
}

fn prog_reset() {
    g_prog_pkgs.clear();
    g_prog_files.clear();
    g_prog_edges.clear();
    g_prog_globals.clear();
    g_prog_queue.clear();
    g_prog_decl_name.clear();
    g_prog_decl_pkg.clear();
    g_prog_dylibs.clear();
    g_prog_file_srcs.clear();
    g_prog_imp_paths.clear();
}

fn prog_find_declared(name: const u8[:]) -> i32 {
    var i: i64 = 0;
    while i < g_prog_decl_name.len {
        if ast_span_eq_str(g_prog_decl_name[i], name) { return g_prog_decl_pkg[i]; }
        i += 1;
    }
    return -1;
}

fn prog_resolve_source_dir(src_s: const u8[:], from_dir: const u8[:], out: u8[>..<]&) {
    out.clear();
    let is_abs = (src_s.len > 0 && (src_s[0] == '/' || src_s[0] == '\\')) ||
                 (src_s.len >= 3 && src_s[1] == ':' && (src_s[2] == '/' || src_s[2] == '\\'));
    if !is_abs {
        out.append(from_dir);
    }
    if src_s.len >= 2 && src_s[0] == '.' && (src_s[1] == '/' || src_s[1] == '\\') {
        out.append(src_s[2..src_s.len]);
    } else {
        out.append(src_s);
    }
    if out.len > 0 && out[out.len - 1] != '/' && out[out.len - 1] != '\\' {
        out.push('/');
    }
}

fn prog_dir_of(path: const u8[:]) -> const u8[:] {
    var i = path.len;
    while i > 0 {
        i -= 1;
        let c = path[i];
        if c == '/' || c == '\\' {
            return path[0..(i + 1)];
        }
    }
    return path[0..0];
}

fn prog_stem_of(path: const u8[:]) -> const u8[:] {
    let dir = prog_dir_of(path);
    let base = path[dir.len..path.len];
    var dot = base.len;
    var i = base.len;
    while i > 0 {
        i -= 1;
        if base[i] == '.' {
            dot = i;
            break;
        }
    }
    return base[0..dot];
}

fn prog_strip_bom(src: const u8[:]) -> const u8[:] {
    if src.len >= 3 && src[0] == 0xEF && src[1] == 0xBB && src[2] == 0xBF {
        return src[3..src.len];
    }
    return src;
}

fn prog_find_file(path: const u8[:]) -> i32 {
    var i: i64 = 0;
    while i < g_prog_files.len {
        if ast_span_eq_str(g_prog_files[i].path, path) { return i as i32; }
        i += 1;
    }
    return -1;
}

fn prog_find_queued(path: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < g_prog_queue.len {
        if ast_span_eq_str(g_prog_queue[i].path, path) { return true; }
        i += 1;
    }
    return false;
}

fn prog_stdlib_pkg(dir: const u8[:]) -> i32 {
    var i: i64 = 0;
    while i < g_prog_pkgs.len {
        if g_prog_pkgs[i].is_stdlib && ast_span_eq_str(g_prog_pkgs[i].root, dir) {
            return i as i32;
        }
        i += 1;
    }
    let id = g_prog_pkgs.len as i32;
    g_prog_pkgs.push(ProgPackage {
        name:      ast_text_add("stdlib"),
        root:      ast_text_add(dir),
        is_stdlib: true,
    });
    return id;
}

fn prog_report_import_err(fileidx: i32, line: u32, col: u32, end_ln: u32, end_col: u32, msg: const u8[:]) {
    g_ast_diags.push(AstDiag {
        msg:      ast_text_add(msg),
        fileidx:  fileidx,
        line:     line,
        col:      col,
        end_line: end_ln,
        end_col:  end_col,
    });
}

fn prog_ns_exists(target: AstSpan) -> bool {
    var i: i64 = 0;
    while i < g_ast_fns.len {
        if ast_span_eq(g_ast_fns[i].ns, target) { return true; }
        i += 1;
    }
    i = 0;
    while i < g_ast_structs.len {
        if ast_span_eq(g_ast_structs[i].ns, target) { return true; }
        i += 1;
    }
    i = 0;
    while i < g_ast_enums.len {
        if ast_span_eq(g_ast_enums[i].ns, target) { return true; }
        i += 1;
    }
    i = 0;
    while i < g_ast_aliases.len {
        if ast_span_eq(g_ast_aliases[i].ns, target) { return true; }
        i += 1;
    }
    i = 0;
    while i < g_ast_topdecls.len {
        let n = g_ast_nodes[g_ast_topdecls[i] as i64];
        if n.kind == NK_VARDECL && (n.flags & NF_FLAG3) != 0 && ast_span_eq(n.ns, target) {
            return true;
        }
        i += 1;
    }
    return false;
}

fn comp_validate_ns_aliases() {
    if ast_error_count() > 0 { return; }
    var i: i64 = 0;
    while i < g_ast_nsaliases.len {
        let a = g_ast_nsaliases[i];
        if !prog_ns_exists(a.target) {
            g_prog_tmp.clear();
            g_prog_tmp.append("unknown namespace ");
            g_prog_tmp.append(ast_str(a.target));
            g_prog_tmp.append(" in namespace alias ");
            g_prog_tmp.append(ast_str(a.name));
            g_ast_diags.push(AstDiag {
                msg:      ast_text_add(g_prog_tmp[..]),
                fileidx:  a.fileidx,
                line:     a.target_line,
                col:      a.target_col,
                end_line: a.target_line,
                end_col:  a.target_col + a.target.len,
            });
        }
        i += 1;
    }
}

recursive fn prog_rank_visit(f: i32) {
    let fi = f as i64;
    if fi < 0 || fi >= g_prog_files.len { return; }
    if g_prog_dfs_state[fi] != 0 { return; }
    g_prog_dfs_state[fi] = 1;
    let pf = g_prog_files[fi];
    var i: u32 = 0;
    while i < pf.imp_len {
        let target = g_prog_edges[(pf.imp_off + i) as i64];
        if target >= 0 { prog_rank_visit(target); }
        i += 1;
    }
    g_prog_dfs_state[fi] = 2;
    g_prog_files[fi].rank = g_prog_dfs_next;
    g_prog_dfs_next += 1;
}

fn comp_rank_and_sort_globals() {
    g_prog_dfs_state.clear();
    var i: i64 = 0;
    while i < g_prog_files.len {
        g_prog_dfs_state.push(0);
        i += 1;
    }
    g_prog_dfs_next = 0;
    i = 0;
    while i < g_prog_files.len {
        prog_rank_visit(i as i32);
        i += 1;
    }

    g_prog_globals.clear();
    i = 0;
    while i < g_ast_topdecls.len {
        let nid = g_ast_topdecls[i];
        let n = g_ast_nodes[nid as i64];
        if n.kind == NK_VARDECL && (n.flags & NF_FLAG3) != 0 {
            g_prog_globals.push(nid);
        }
        i += 1;
    }
    // Stable insertion sort of globals by import-graph post-order rank.
    i = 1;
    while i < g_prog_globals.len {
        let key = g_prog_globals[i];
        let kf = g_ast_nodes[key as i64].fileidx as i64;
        let kr = if kf >= 0 && kf < g_prog_files.len { g_prog_files[kf].rank } else { 0 };
        var j = i - 1;
        while j >= 0 {
            let jf = g_ast_nodes[g_prog_globals[j] as i64].fileidx as i64;
            let jr = if jf >= 0 && jf < g_prog_files.len { g_prog_files[jf].rank } else { 0 };
            if jr <= kr { break; }
            g_prog_globals[j + 1] = g_prog_globals[j];
            j -= 1;
        }
        g_prog_globals[j + 1] = key;
        i += 1;
    }
}

// Hash exactly the bytes parsed, including overlays, only for cached verification.
// Reopening paths later could associate proofs with a different source snapshot.
var g_prog_hash_inputs:  bool     = false;
var g_prog_input_hashes: u8[>..<] = [];

fn prog_parse_input(src: const u8[:], fidx: i32) {
    if g_prog_hash_inputs {
        var digest: u8[>..] = [];
        sh_sha256_hex(src, digest);
        g_prog_input_hashes.append(digest[..]);
    }
    let _ = comp_parse_file(src, fidx, false);
}

// Reads one source file into a function-scoped buffer (reclaimed immediately on
// return) and parses it into the shared flat Arena AST.
fn prog_read_and_parse(path: const u8[:], fidx: i32) -> bool {
    if g_prog_ov_p_off.len > 0 {
        let ovi = prog_overlay_find(path);
        if ovi >= 0 {
            let to = g_prog_ov_t_off[ovi] as i64;
            let tl = g_prog_ov_t_len[ovi] as i64;
            let src_ov = prog_strip_bom(g_prog_ov_buf[to..(to + tl)]);
            if g_prog_keep_srcs {
                while g_prog_file_srcs.len <= fidx { g_prog_file_srcs.push(AstSpan {}); }
                g_prog_file_srcs[fidx as i64] = ast_text_add(src_ov);
            }
            prog_parse_input(src_ov, fidx);
            return true;
        }
    }
    var fbuf: u8[>..] = [];
    if !read_file(path, fbuf) { return false; }
    let src = prog_strip_bom(fbuf[..]);
    if g_prog_keep_srcs {
        while g_prog_file_srcs.len <= fidx { g_prog_file_srcs.push(AstSpan {}); }
        g_prog_file_srcs[fidx as i64] = ast_text_add(src);
    }
    prog_parse_input(src, fidx);
    return true;
}

// Loads a root `.k` file and all transitive local + stdlib imports from disk.
// `stdlib_dirs_nul`: NUL-delimited list of candidate stdlib directories
// (each with or without trailing `/`).
fn comp_load_program_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:]) -> i64 {
    return comp_load_program_fs_ov(root_path, stdlib_dirs_nul, "", false);
}

fn comp_load_program_fs_ov(root_path: const u8[:], stdlib_dirs_nul: const u8[:],
                           root_overlay: const u8[:], has_overlay: bool) -> i64 {
    comp_begin_program();
    prog_reset();

    let root_dir = prog_dir_of(root_path);
    let root_stem = prog_stem_of(root_path);
    g_prog_pkgs.push(ProgPackage {
        name:      ast_text_add(root_stem),
        root:      ast_text_add(root_dir),
        is_stdlib: false,
    });
    // Optional pre-resolved package roots packed into stdlib_dirs_nul as `\x01name\x02root\0`
    var def_err_file: AstSpan[>..<] = [];
    var def_err_line: u32[>..<]     = [];
    var def_err_msg:  AstSpan[>..<] = [];
    var def_err_used: u8[>..<]      = [];
    var pp_pos:       i64           = 0;
    while pp_pos < stdlib_dirs_nul.len {
        var pp_end = sh_find_byte(stdlib_dirs_nul, pp_pos, 0);
        if pp_end < 0 { pp_end = stdlib_dirs_nul.len; }
        if pp_end > pp_pos && stdlib_dirs_nul[pp_pos] == 1 {
            let sep = sh_find_byte(stdlib_dirs_nul, pp_pos + 1, 2);
            if sep > pp_pos + 1 && sep < pp_end {
                let pnm = stdlib_dirs_nul[(pp_pos + 1)..sep];
                let prt = stdlib_dirs_nul[(sep + 1)..pp_end];
                if prog_find_declared(pnm) < 0 {
                    g_prog_tmp2.clear();
                    g_prog_tmp2.append(prt);
                    if g_prog_tmp2.len > 0 && g_prog_tmp2[g_prog_tmp2.len - 1] != '/' &&
                       g_prog_tmp2[g_prog_tmp2.len - 1] != '\\' {
                        g_prog_tmp2.push('/');
                    }
                    let dpk = g_prog_pkgs.len as i32;
                    let nm_sp = ast_text_add(pnm);
                    g_prog_pkgs.push(ProgPackage {
                        name:      nm_sp,
                        root:      ast_text_add(g_prog_tmp2[..]),
                        is_stdlib: false,
                    });
                    g_prog_decl_name.push(nm_sp);
                    g_prog_decl_pkg.push(dpk);
                }
            }
        } else if pp_end > pp_pos && stdlib_dirs_nul[pp_pos] == 3 {
            // `\x03pkg_name\x02name\x02any\x02win\x02mac\x02lin\0`
            let s1 = sh_find_byte(stdlib_dirs_nul, pp_pos + 1, 2);
            let s2 = if s1 >= 0 && s1 < pp_end { sh_find_byte(stdlib_dirs_nul, s1 + 1, 2) } else { -1 };
            let s3 = if s2 >= 0 && s2 < pp_end { sh_find_byte(stdlib_dirs_nul, s2 + 1, 2) } else { -1 };
            let s4 = if s3 >= 0 && s3 < pp_end { sh_find_byte(stdlib_dirs_nul, s3 + 1, 2) } else { -1 };
            let s5 = if s4 >= 0 && s4 < pp_end { sh_find_byte(stdlib_dirs_nul, s4 + 1, 2) } else { -1 };
            if s1 >= 0 && s2 > s1 && s3 > s2 && s4 > s3 && s5 > s4 && s5 <= pp_end {
                let dp_pnm = stdlib_dirs_nul[(pp_pos + 1)..s1];
                let dp_pkg = if dp_pnm.len == 0 { 0 } else { prog_find_declared(dp_pnm) };
                if dp_pkg >= 0 {
                    g_prog_dylibs.push(ProgDylib {
                        pkg:       dp_pkg,
                        name:      ast_text_add(stdlib_dirs_nul[(s1 + 1)..s2]),
                        any:       ast_text_add(stdlib_dirs_nul[(s2 + 1)..s3]),
                        onwindows: ast_text_add(stdlib_dirs_nul[(s3 + 1)..s4]),
                        onmacos:   ast_text_add(stdlib_dirs_nul[(s4 + 1)..s5]),
                        onlinux:   ast_text_add(stdlib_dirs_nul[(s5 + 1)..pp_end]),
                    });
                }
            }
        } else if pp_end > pp_pos && stdlib_dirs_nul[pp_pos] == 4 {
            let mt_pnm = stdlib_dirs_nul[(pp_pos + 1)..pp_end];
            let mt_pkg = if mt_pnm.len == 0 { 0 } else { prog_find_declared(mt_pnm) };
            if mt_pkg >= 0 && mt_pkg < g_prog_pkgs.len {
                g_prog_pkgs[mt_pkg as i64].main_thread_only = true;
            }
        } else if pp_end > pp_pos && stdlib_dirs_nul[pp_pos] == 6 {
            // `\x06pkg_name\x02caps_mask\0`
            let s1 = sh_find_byte(stdlib_dirs_nul, pp_pos + 1, 2);
            if s1 >= pp_pos + 1 && s1 < pp_end {
                let cp_pnm = stdlib_dirs_nul[(pp_pos + 1)..s1];
                let cp_pkg = if cp_pnm.len == 0 { 0 } else { prog_find_declared(cp_pnm) };
                if cp_pkg >= 0 && cp_pkg < g_prog_pkgs.len {
                    let ms = stdlib_dirs_nul[(s1 + 1)..pp_end];
                    var mv: u32 = 0;
                    var mk: i64 = 0;
                    while mk < ms.len {
                        let ch = ms[mk];
                        if ch >= '0' && ch <= '9' { mv = mv * 10 + (ch - '0'); }
                        mk += 1;
                    }
                    g_prog_pkgs[cp_pkg as i64].has_caps = true;
                    g_prog_pkgs[cp_pkg as i64].caps_mask = mv;
                }
            }
        } else if pp_end > pp_pos && stdlib_dirs_nul[pp_pos] == 5 {
            // `\x05file_path\x02line\x02msg\0`
            let s1 = sh_find_byte(stdlib_dirs_nul, pp_pos + 1, 2);
            let s2 = if s1 >= 0 && s1 < pp_end { sh_find_byte(stdlib_dirs_nul, s1 + 1, 2) } else { -1 };
            if s1 >= 0 && s2 > s1 && s2 <= pp_end {
                let ln_s = stdlib_dirs_nul[(s1 + 1)..s2];
                var ln_v: u32 = 0;
                var lk:   i64 = 0;
                while lk < ln_s.len {
                    let ch = ln_s[lk];
                    if ch >= '0' && ch <= '9' { ln_v = ln_v * 10 + (ch - '0'); }
                    lk += 1;
                }
                def_err_file.push(ast_text_add(stdlib_dirs_nul[(pp_pos + 1)..s1]));
                def_err_line.push(ln_v);
                def_err_msg.push(ast_text_add(stdlib_dirs_nul[(s2 + 1)..pp_end]));
                def_err_used.push(0);
            }
        }
        pp_pos = pp_end + 1;
    }

    g_prog_queue.push(ProgQueueItem {
        path:        ast_text_add(root_path),
        pkg:         0,
        imp_fileidx: -1,
    });

    // Temporary edge list storing (from_fileidx, resolved_path_span) so edges
    // can be resolved to file indices once all files are loaded.
    var edge_from: i32[>..<]     = [];
    var edge_path: AstSpan[>..<] = [];

    while g_prog_queue.len > 0 {
        let item = g_prog_queue[g_prog_queue.len - 1];
        g_prog_queue.pop();

        let fidx = g_prog_files.len as i32;
        let imp_start = g_ast_imports.len;
        var parsed_ok = false;
        if has_overlay && fidx == 0 {
            let src_ov = prog_strip_bom(root_overlay);
            if g_prog_keep_srcs {
                while g_prog_file_srcs.len <= fidx { g_prog_file_srcs.push(AstSpan {}); }
                g_prog_file_srcs[fidx as i64] = ast_text_add(src_ov);
            }
            prog_parse_input(src_ov, fidx);
            parsed_ok = true;
        } else {
            parsed_ok = prog_read_and_parse(ast_str(item.path), fidx);
        }
        if !parsed_ok {
            g_prog_tmp.clear();
            g_prog_tmp.append("cannot open file: ");
            g_prog_tmp.append(ast_str(item.path));
            let err_fi = if item.imp_fileidx >= 0 { item.imp_fileidx } else { 0 };
            prog_report_import_err(err_fi, item.imp_line, item.imp_col,
                                   item.imp_end_ln, item.imp_end_col, g_prog_tmp[..]);
            continue;
        }
        g_prog_files.push(ProgFile {
            path: item.path,
            pkg:  item.pkg,
        });
        let imp_end = g_ast_imports.len;

        var ii = imp_start;
        while ii < imp_end {
            let imp = g_ast_imports[ii];
            ii += 1;
            var hit_def_err = false;
            var dei: i64 = 0;
            while dei < def_err_file.len {
                if def_err_used[dei] == 0 && def_err_line[dei] == imp.line &&
                   sh_bytes_eq(ast_str(def_err_file[dei]), ast_str(item.path)) {
                    def_err_used[dei] = 1;
                    prog_report_import_err(fidx, imp.line, imp.col, imp.end_line, imp.end_col,
                                           ast_str(def_err_msg[dei]));
                    hit_def_err = true;
                    break;
                }
                dei += 1;
            }
            if hit_def_err { continue; }
            var imppkg = item.pkg;
            var found = false;
            g_prog_tmp.clear();
            if imp.source.len > 0 {
                let pname = ast_str(imp.path);
                let src_s = ast_str(imp.source);
                var dpk = prog_find_declared(pname);
                if dpk < 0 && g_prog_offline && prog_is_remote_source(src_s) {
                    g_prog_tmp2.clear();
                    g_prog_tmp2.append("package ");
                    g_prog_tmp2.append(pname);
                    g_prog_tmp2.append(" from \"");
                    g_prog_tmp2.append(src_s);
                    g_prog_tmp2.append("\" is not in the cache and --offline fetches nothing");
                    prog_report_import_err(fidx, imp.line, imp.col,
                                           imp.end_line, imp.end_col, g_prog_tmp2[..]);
                    continue;
                }
                if dpk < 0 {
                    prog_resolve_source_dir(src_s, prog_dir_of(ast_str(item.path)), g_prog_tmp2);
                    dpk = g_prog_pkgs.len as i32;
                    g_prog_pkgs.push(ProgPackage {
                        name:      imp.path,
                        root:      ast_text_add(g_prog_tmp2[..]),
                        is_stdlib: false,
                    });
                    g_prog_decl_name.push(imp.path);
                    g_prog_decl_pkg.push(dpk);
                }
                imppkg = dpk;
                g_prog_tmp.append(ast_str(g_prog_pkgs[imppkg as i64].root));
                g_prog_tmp.append(pname);
                g_prog_tmp.append(".k");
                found = true;
            } else if imp.relative {
                let pdir = prog_dir_of(ast_str(item.path));
                g_prog_tmp.append(pdir);
                g_prog_tmp.append(ast_str(imp.path));
                g_prog_tmp.append(".k");
                found = true;
            } else {
                // Check package root first, then declared packages, then stdlib dirs.
                let pkg_root = ast_str(g_prog_pkgs[item.pkg as i64].root);
                g_prog_tmp.append(pkg_root);
                g_prog_tmp.append(ast_str(imp.path));
                g_prog_tmp.append(".k");
                let local_avail = prog_file_exists_or_ov(g_prog_tmp[..]);
                let ip_d = ast_str(imp.path);
                let sl_d = sh_find_byte(ip_d, 0, '/');
                let first_d = if sl_d >= 0 { ip_d[0..sl_d] } else { ip_d };
                let rest_d = if sl_d >= 0 { ip_d[(sl_d + 1)..ip_d.len] } else { first_d };
                let dpk_u = prog_find_declared(first_d);
                if dpk_u >= 0 && dpk_u != item.pkg {
                    if local_avail {
                        g_prog_tmp2.clear();
                        g_prog_tmp2.append(ip_d);
                        g_prog_tmp2.append(" is both a file of this package (");
                        g_prog_tmp2.append(g_prog_tmp[..]);
                        g_prog_tmp2.append(") and the declared package ");
                        g_prog_tmp2.append(first_d);
                        g_prog_tmp2.append("'s module");
                        prog_report_import_err(fidx, imp.line, imp.col,
                                               imp.end_line, imp.end_col, g_prog_tmp2[..]);
                        continue;
                    }
                    imppkg = dpk_u;
                    g_prog_tmp.clear();
                    g_prog_tmp.append(ast_str(g_prog_pkgs[dpk_u as i64].root));
                    g_prog_tmp.append(rest_d);
                    g_prog_tmp.append(".k");
                    found = true;
                } else if local_avail {
                    found = true;
                }
                if !found {
                    var spos: i64 = 0;
                    while spos < stdlib_dirs_nul.len {
                        let send = sh_find_byte(stdlib_dirs_nul, spos, 0);
                        let end = if send < 0 { stdlib_dirs_nul.len } else { send };
                        if end > spos && stdlib_dirs_nul[spos] != 1 &&
                           stdlib_dirs_nul[spos] != 3 && stdlib_dirs_nul[spos] != 4 &&
                           stdlib_dirs_nul[spos] != 5 {
                            let sdir = stdlib_dirs_nul[spos..end];
                            g_prog_tmp2.clear();
                            g_prog_tmp2.append(sdir);
                            if sdir[sdir.len - 1] != '/' && sdir[sdir.len - 1] != '\\' {
                                g_prog_tmp2.push('/');
                            }
                            let dir_len = g_prog_tmp2.len;
                            g_prog_tmp2.append(ast_str(imp.path));
                            g_prog_tmp2.append(".k");
                            if prog_file_exists_or_ov(g_prog_tmp2[..]) {
                                g_prog_tmp.clear();
                                g_prog_tmp.append(g_prog_tmp2[..]);
                                imppkg = prog_stdlib_pkg(g_prog_tmp2[0..dir_len]);
                                found = true;
                                break;
                            }
                            // Check sibling `packages/<first>/<rest>.k` next to stdlib dir (blessed packages)
                            var pdir = sdir;
                            if pdir.len > 0 && (pdir[pdir.len - 1] == '/' || pdir[pdir.len - 1] == '\\') {
                                pdir = pdir[0..(pdir.len - 1)];
                            }
                            let parent_dir = prog_dir_of(pdir);
                            let ip = ast_str(imp.path);
                            let sl = sh_find_byte(ip, 0, '/');
                            let first = if sl >= 0 { ip[0..sl] } else { ip };
                            let rest = if sl >= 0 { ip[(sl + 1)..ip.len] } else { first };
                            let pkg_dir = if first == "audio" || first == "ui" { "gfx" } else { first };
                            g_prog_tmp2.clear();
                            g_prog_tmp2.append(parent_dir);
                            g_prog_tmp2.append("packages/");
                            g_prog_tmp2.append(pkg_dir);
                            g_prog_tmp2.push('/');
                            let pkdir_len = g_prog_tmp2.len;
                            g_prog_tmp2.append(rest);
                            g_prog_tmp2.append(".k");
                            if prog_file_exists_or_ov(g_prog_tmp2[..]) {
                                g_prog_tmp.clear();
                                g_prog_tmp.append(g_prog_tmp2[..]);
                                let dpk_bl = prog_find_declared(pkg_dir);
                                imppkg = if dpk_bl >= 0 { dpk_bl } else { prog_stdlib_pkg(g_prog_tmp2[0..pkdir_len]) };
                                found = true;
                                break;
                            }
                        }
                        if send < 0 { break; }
                        spos = send + 1;
                    }
                    if !found {
                        g_prog_tmp2.clear();
                        g_prog_tmp2.append("cannot find the module ");
                        let ip = ast_str(imp.path);
                        var k: i64 = 0;
                        while k < ip.len {
                            g_prog_tmp2.push(if ip[k] == '/' { '.' } else { ip[k] });
                            k += 1;
                        }
                        prog_report_import_err(fidx, imp.line, imp.col,
                                               imp.end_line, imp.end_col, g_prog_tmp2[..]);
                        continue;
                    }
                }
            }
            if !found { continue; }
            let resolved_sp = ast_text_add(g_prog_tmp[..]);
            while g_prog_imp_paths.len < ii { g_prog_imp_paths.push(AstSpan {}); }
            g_prog_imp_paths[ii - 1] = resolved_sp;
            edge_from.push(fidx);
            edge_path.push(resolved_sp);
            if prog_find_file(ast_str(resolved_sp)) < 0 && !prog_find_queued(ast_str(resolved_sp)) {
                g_prog_queue.push(ProgQueueItem {
                    path:        resolved_sp,
                    pkg:         imppkg,
                    imp_fileidx: fidx,
                    imp_line:    imp.line,
                    imp_col:     imp.col,
                    imp_end_ln:  imp.end_line,
                    imp_end_col: imp.end_col,
                });
            }
        }
    }

    // Reset g_cur_fileidx to 0 so post-parse clones of file-0 nodes preserve fileidx=0.
    g_cur_fileidx = 0;

    // Build contiguous per-file outgoing edge slices in g_prog_edges.
    var fi: i64 = 0;
    while fi < g_prog_files.len {
        let eoff = g_prog_edges.len as u32;
        var ei: i64 = 0;
        while ei < edge_from.len {
            if edge_from[ei] == (fi as i32) {
                let target = prog_find_file(ast_str(edge_path[ei]));
                if target >= 0 { g_prog_edges.push(target); }
            }
            ei += 1;
        }
        g_prog_files[fi].imp_off = eoff;
        g_prog_files[fi].imp_len = (g_prog_edges.len as u32) - eoff;
        fi += 1;
    }

    comp_validate_ns_aliases();
    comp_rank_and_sort_globals();
    if !g_prog_keep_srcs && ast_error_count() == 0 {
        let _ = comp_lower_derive_all();
    }
    if !g_prog_keep_srcs && ast_error_count() == 0 {
        let _ = comp_lower_fails_all();
    }
    if !g_prog_keep_srcs && ast_error_count() == 0 {
        let _ = comp_lower_async_all();
    }
    if !g_prog_keep_srcs && ast_error_count() == 0 {
        let _ = comp_resolve_types();
        if ast_error_count() == 0 { comp_lower_refinements(); }
    }
    return ast_error_count();
}

fn comp_format_program_diags(out: u8[>..]&) {
    var i: i64 = 0;
    while i < g_ast_diags.len {
        let d = g_ast_diags[i];
        let fi = d.fileidx as i64;
        if fi >= 0 && fi < g_prog_files.len {
            out.append(ast_str(g_prog_files[fi].path));
        }
        out.push(':');
        sh_append_i64(out, d.line);
        out.append(if d.is_warn { ": warning: " } else { ": error: " });
        out.append(ast_str(d.msg));
        out.push('\n');
        i += 1;
    }
}

fn comp_format_program_warnings(out: u8[>..]&) {
    var i: i64 = 0;
    while i < g_ast_diags.len {
        let d = g_ast_diags[i];
        if d.is_warn {
            let fi = d.fileidx as i64;
            if fi >= 0 && fi < g_prog_files.len {
                out.append(ast_str(g_prog_files[fi].path));
            }
            out.push(':');
            sh_append_i64(out, d.line);
            out.append(": warning: ");
            out.append(ast_str(d.msg));
            out.push('\n');
        }
        i += 1;
    }
}

// Packs all AstDiags (errors and warnings) as NUL-delimited tuples:
//   is_warn("1"|"0")\0file_path\0line\0col\0end_line\0end_col\0msg\0rel_len\0
//   followed by rel_len * (r_path\0r_line\0r_col\0r_eline\0r_ecol\0r_msg\0)
fn comp_pack_structured_diags(out: u8[>..]&) {
    var i: i64 = 0;
    while i < g_ast_diags.len {
        let d = g_ast_diags[i];
        out.push(if d.is_warn { '1' } else { '0' });
        out.push(0);
        let fi = d.fileidx as i64;
        if fi >= 0 && fi < g_prog_files.len {
            out.append(ast_str(g_prog_files[fi].path));
        }
        out.push(0);
        sh_append_i64(out, d.line);
        out.push(0);
        sh_append_i64(out, d.col);
        out.push(0);
        sh_append_i64(out, d.end_line);
        out.push(0);
        sh_append_i64(out, d.end_col);
        out.push(0);
        out.append(ast_str(d.msg));
        out.push(0);
        sh_append_i64(out, d.rel_len);
        out.push(0);
        var ri: u32 = 0;
        while ri < d.rel_len {
            let r = g_ast_diag_rels[(d.rel_off + ri) as i64];
            let rfi = r.fileidx as i64;
            if rfi >= 0 && rfi < g_prog_files.len {
                out.append(ast_str(g_prog_files[rfi].path));
            }
            out.push(0);
            sh_append_i64(out, r.line);
            out.push(0);
            sh_append_i64(out, r.col);
            out.push(0);
            sh_append_i64(out, r.end_line);
            out.push(0);
            sh_append_i64(out, r.end_col);
            out.push(0);
            out.append(ast_str(r.msg));
            out.push(0);
            ri += 1;
        }
        sh_append_i64(out, d.fix_len);
        out.push(0);
        var fxi: u32 = 0;
        while fxi < d.fix_len {
            let fx = g_ast_diag_fixes[(d.fix_off + fxi) as i64];
            let ffi = fx.fileidx as i64;
            if ffi >= 0 && ffi < g_prog_files.len {
                out.append(ast_str(g_prog_files[ffi].path));
            }
            out.push(0);
            sh_append_i64(out, fx.line);
            out.push(0);
            sh_append_i64(out, fx.col);
            out.push(0);
            sh_append_i64(out, fx.end_line);
            out.push(0);
            sh_append_i64(out, fx.end_col);
            out.push(0);
            out.append(ast_str(fx.title));
            out.push(0);
            out.append(ast_str(fx.replacement));
            out.push(0);
            fxi += 1;
        }
        i += 1;
    }
}
