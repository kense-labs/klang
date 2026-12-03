// Stage-1 self-hosted K implementation of package source parsing and git cache
// key calculation (formerly in `src/packages.h`).

import os;
import .strutil;
import .fsutil;
import .compiler.token;
import .compiler.lexer;

fn sh_pkg_fnv1a_hex8(s: const u8[:], out: u8[>..]&) {
    var h: u64 = 14695981039346656037;
    for i in s.len {
        h = (h ^ s[i]) * 1099511628211;
    }
    let top = (h >> 32) & 0xFFFFFFFF;
    let hex = "0123456789abcdef";
    var shift: i64 = 28;
    while shift >= 0 {
        out.push(hex[((top >> (shift as u64)) & 15) as! i64]);
        shift -= 4;
    }
}

fn sh_pkg_is_absolute_source(text: const u8[:]) -> bool {
    return (text.len > 0 && (text[0] == '/' || text[0] == '\\')) ||
        (text.len > 1 && text[1] == ':');
}

fn sh_pkg_is_path_source(text: const u8[:]) -> bool {
    if text == "." || text == ".." { return true; }
    if text.len >= 2 && text[0] == '.' && (text[1] == '/' || text[1] == '\\') { return true; }
    if text.len >= 3 && text[0] == '.' && text[1] == '.' && (text[2] == '/' || text[2] == '\\') {
        return true;
    }
    return sh_pkg_is_absolute_source(text);
}

// Parses a package source string.
// Returns:
//   0 = error (error message written to `out`)
//   1 = path source (raw path to resolve written to `out`)
//   2 = git source (`url\0ref\0` written to `out`)
fn sh_pkg_parse_source(text: const u8[:], fromdir: const u8[:], out: u8[>..]&) -> i64 {
    if text.len == 0 {
        out.append("a package source is a path or a git repository");
        return 0;
    }
    if sh_pkg_is_path_source(text) {
        if sh_pkg_is_absolute_source(text) {
            out.append(text);
        } else {
            out.append(fromdir);
            out.append(text);
        }
        return 1;
    }
    var at: i64 = -1;
    for i in text.len {
        if text[i] == '@' { at = i; }
    }
    var colon_after_at = false;
    if at >= 0 {
        var i = at;
        while i < text.len {
            if text[i] == ':' { colon_after_at = true; break; }
            i++;
        }
    }
    if at <= 0 || colon_after_at {
        out.append("the git source ");
        out.append(text);
        out.append(" needs a ref: host/owner/repo@tag, @branch or @commit");
        return 0;
    }
    let ref_s = text[at + 1..];
    let repo = text[..at];
    var url: u8[>..] = [];
    if sh_contains(repo, "://") || sh_find_byte(repo, 0, '@') >= 0 {
        url.append(repo);
    } else {
        var slashes: i64 = 0;
        for i in repo.len {
            if repo[i] == '/' { slashes++; }
        }
        if slashes == 1 {
            url.append("https://github.com/");
            url.append(repo);
        } else if slashes >= 2 {
            url.append("https://");
            url.append(repo);
        } else {
            out.append("the git source ");
            out.append(text);
            out.append(" is not owner/repo@ref, host/owner/repo@ref or a URL");
            return 0;
        }
    }
    if ref_s.len == 0 || url.len == 0 {
        out.append("the git source ");
        out.append(text);
        out.append(" needs a repository and a ref");
        return 0;
    }
    if url[0] == '-' || ref_s[0] == '-' {
        out.append("the git source ");
        out.append(text);
        out.append(" has a repository or ref starting with '-', which git would take for an option");
        return 0;
    }
    if ref_s[0] == '.' {
        out.append("the git source ");
        out.append(text);
        out.append(" has a ref starting with '.', which no tag, branch or commit does");
        return 0;
    }
    out.append(url[..]);
    out.push(0);
    out.append(ref_s);
    out.push(0);
    return 2;
}

fn sh_pkg_is_commit_hash(ref_s: const u8[:]) -> bool {
    if ref_s.len < 7 || ref_s.len > 40 { return false; }
    for i in ref_s.len {
        if sh_hex_val(ref_s[i]) < 0 { return false; }
    }
    return true;
}

fn sh_pkg_git_cache_key(url: const u8[:], ref_s: const u8[:], out: u8[>..]&) {
    var start: i64 = 0;
    let scheme = sh_find_sub(url, 0, "://");
    if scheme >= 0 { start = scheme + 3; }
    var end = url.len;
    while end > start && url[end - 1] == '/' { end--; }
    if end - start > 4 && url[end - 4..end] == ".git" { end -= 4; }
    let key = url[start..end];

    var safe = true;
    var slashes: i64 = 0;
    for i in key.len {
        let c = key[i];
        if c == '/' { slashes++; }
        if !(sh_is_alnum(c) || c == '.' || c == '_' || c == '-' || c == '/') {
            safe = false;
        }
    }
    var comps: u8[>..] = [];
    comps.push('/');
    comps.append(key);
    comps.push('/');
    if sh_contains(comps[..], "/./") || sh_contains(comps[..], "/../") {
        safe = false;
    }
    if !safe || slashes != 2 || (key.len > 0 && key[0] == '/') {
        var last_sl: i64 = -1;
        for i in key.len {
            if key[i] == '/' { last_sl = i; }
        }
        let raw_repo = key[last_sl + 1..];
        if raw_repo.len == 0 {
            out.append("repo");
        } else {
            for i in raw_repo.len {
                let c = raw_repo[i];
                if sh_is_alnum(c) || c == '.' || c == '_' || c == '-' { out.push(c); }
                else { out.push('_'); }
            }
        }
        out.push('-');
        sh_pkg_fnv1a_hex8(url, out);
    } else {
        out.append(key);
    }
    out.push('/');
    let rlen = if sh_pkg_is_commit_hash(ref_s) && ref_s.len > 12 { 12 } else { ref_s.len };
    for i in rlen {
        let c = ref_s[i];
        out.push(if c == '/' || c == '\\' { '_' } else { c });
    }
}

fn sh_pkg_forward_slashes(path: const u8[:], out: u8[>..]&) {
    for i in 0..path.len {
        let c = path[i];
        out.push(if c == '\\' { '/' } else { c });
    }
}

// `dir` absolute, with forward slashes and one trailing slash.
fn sh_pkg_dir(dir: const u8[:], out: u8[>..]&) {
    var abs: u8[>..] = [];
    fs_abs_path(dir, abs);
    var sl: u8[>..] = [];
    sh_pkg_forward_slashes(abs[..], sl);
    while sl.len > 1 && sl[sl.len - 1] == '/' { sl.pop(); }
    out.append(sl[..]);
    out.push('/');
}

fn sh_pkg_git_cache_dir(url: const u8[:], ref_s: const u8[:], out: u8[>..]&) {
    fs_klang_home(out);
    out.append("/pkg/");
    sh_pkg_git_cache_key(url, ref_s, out);
}

// What a terminal shows of `output`, keeping the last carriage-return redraw per line.
fn sh_pkg_as_shown(output: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < output.len {
        var end = sh_find_byte(output, i, '\n');
        let has_nl = end >= 0;
        if end < 0 { end = output.len; }
        var lend = end;
        if lend > i && output[lend - 1] == '\r' { lend -= 1; }
        var last_cr: i64 = -1;
        var k = i;
        while k < lend {
            if output[k] == '\r' { last_cr = k; }
            k += 1;
        }
        let st = if last_cr >= 0 { last_cr + 1 } else { i };
        out.append(output[st..lend]);
        if has_nl { out.push('\n'); }
        i = end + 1;
    }
}

fn sh_pkg_remove_tree(path: const u8[:]) {
    if stat_kind(path, false) == 0 { return; }
    klang_sh_host_make_writable_tree(path);
    fs_remove_all(path);
}

fn sh_pkg_run_git(git: const u8[:], args_nul: const u8[:], err: u8[>..]&) -> bool {
    var argv: u8[>..] = [];
    argv.append(git); argv.push(0);
    argv.append("-c\0core.longpaths=true\0-c\0advice.detachedHead=false\0");
    argv.append(args_nul);
    var out: u8[>..] = [];
    let code, started = fs_run_proc_progress(argv[..], false, out);
    if started && code == 0 { return true; }
    fs_cmd_line_text(argv[..], err);
    err.push('\n');
    sh_pkg_as_shown(out[..], err);
    false
}

// Fetches (or updates) a git package into K_HOME/pkg/.
// `fetch_mode`: 0 = FetchMissing, 1 = Update, 2 = Offline.
fn sh_pkg_fetch(text: const u8[:], url: const u8[:], ref_s: const u8[:],
                name: const u8[:], fetch_mode: i64, dir_out: u8[>..]&, err: u8[>..]&) -> bool {
    var dir: u8[>..] = [];
    sh_pkg_git_cache_dir(url, ref_s, dir);
    var have = is_dir(dir[..]);
    if !have && fetch_mode == 2 {
        err.append("the package ");
        err.append(name);
        err.append(" from ");
        err.append(text);
        err.append(" is not fetched, and --offline fetches nothing: `k fetch` fetches it");
        return false;
    }
    let refresh = fetch_mode == 1 && !sh_pkg_is_commit_hash(ref_s);
    var update = have && refresh;
    if !have || update {
        let parent = fs_parent_of(dir[..]);
        if parent.len > 0 && !fs_make_dirs(parent) {
            err.append("cannot create ");
            err.append(parent);
            return false;
        }
        var lpath: u8[>..] = [];
        lpath.append(dir[..]);
        lpath.append(".lock");
        var wait_msg: u8[>..] = "waiting for another klang fetching the package ";
        wait_msg.append(name);
        let lk = klang_sh_host_lock_acquire(lpath[..], wait_msg[..], 0);
        if lk < 0 {
            fs_read_host_err(err);
            return false;
        }
        defer klang_sh_host_lock_release(lk);

        have = is_dir(dir[..]);
        update = have && refresh;
        if have && !update {
            dir_out.append(dir[..]);
            dir_out.push('/');
            return true;
        }
        var git: u8[>..] = [];
        if !fs_find_on_path("git", git) {
            err.append("cannot find `git` on PATH, needed to fetch the package ");
            err.append(name);
            err.append(" from ");
            err.append(text);
            err.append(". Install git, or clone that repository yourself and declare it as\n    import ");
            err.append(name);
            err.append(" from \"<the directory>\";");
            return false;
        }
        var step_msg: u8[>..] = [];
        step_msg.append(if update { "updating" } else { "fetching" });
        step_msg.append(" the package ");
        step_msg.append(name);
        step_msg.append(" from ");
        step_msg.append(text);
        klang_sh_host_progress_step_begin(step_msg[..], 1);
        defer klang_sh_host_progress_step_end();

        let prog: const u8[:] = if klang_sh_host_progress_live() != 0 { "--progress" } else { "--no-progress" };
        var gerr: u8[>..] = [];
        if update {
            var a1: u8[>..] = [];
            a1.append("-C\0"); a1.append(dir[..]); a1.push(0);
            a1.append("fetch\0-q\0"); a1.append(prog); a1.push(0);
            a1.append("--depth\01\0--\0"); a1.append(url); a1.push(0);
            a1.append(ref_s); a1.push(0);
            var ok = sh_pkg_run_git(git[..], a1[..], gerr);
            if ok {
                var a2: u8[>..] = [];
                a2.append("-C\0"); a2.append(dir[..]); a2.push(0);
                a2.append("checkout\0-q\0--detach\0FETCH_HEAD\0");
                ok = sh_pkg_run_git(git[..], a2[..], gerr);
            }
            if ok {
                var a3: u8[>..] = [];
                a3.append("-C\0"); a3.append(dir[..]); a3.push(0);
                a3.append("submodule\0update\0-q\0--init\0--recursive\0--depth\01\0");
                ok = sh_pkg_run_git(git[..], a3[..], gerr);
            }
            if !ok {
                err.append("cannot fetch the package ");
                err.append(name);
                err.append(" from ");
                err.append(text);
                err.append(":\n");
                err.append(gerr[..]);
                return false;
            }
        } else {
            var tmp: u8[>..] = [];
            tmp.append(dir[..]);
            tmp.append(".tmp");
            sh_pkg_remove_tree(tmp[..]);
            var ok = false;
            if sh_pkg_is_commit_hash(ref_s) {
                var a1: u8[>..] = [];
                a1.append("init\0-q\0"); a1.append(tmp[..]); a1.push(0);
                ok = sh_pkg_run_git(git[..], a1[..], gerr);
                if ok {
                    var a2: u8[>..] = [];
                    a2.append("-C\0"); a2.append(tmp[..]); a2.push(0);
                    a2.append("fetch\0-q\0"); a2.append(prog); a2.push(0);
                    a2.append("--depth\01\0--\0"); a2.append(url); a2.push(0);
                    a2.append(ref_s); a2.push(0);
                    ok = sh_pkg_run_git(git[..], a2[..], gerr);
                }
                if ok {
                    var a3: u8[>..] = [];
                    a3.append("-C\0"); a3.append(tmp[..]); a3.push(0);
                    a3.append("checkout\0-q\0--detach\0FETCH_HEAD\0");
                    ok = sh_pkg_run_git(git[..], a3[..], gerr);
                }
                if ok {
                    var a4: u8[>..] = [];
                    a4.append("-C\0"); a4.append(tmp[..]); a4.push(0);
                    a4.append("submodule\0update\0-q\0--init\0--recursive\0--depth\01\0");
                    ok = sh_pkg_run_git(git[..], a4[..], gerr);
                }
            } else {
                var a1: u8[>..] = [];
                a1.append("clone\0-q\0"); a1.append(prog); a1.push(0);
                a1.append("--depth\01\0--branch\0"); a1.append(ref_s); a1.push(0);
                a1.append("--recurse-submodules\0--shallow-submodules\0--\0");
                a1.append(url); a1.push(0);
                a1.append(tmp[..]); a1.push(0);
                ok = sh_pkg_run_git(git[..], a1[..], gerr);
            }
            if !ok {
                sh_pkg_remove_tree(tmp[..]);
                err.append("cannot fetch the package ");
                err.append(name);
                err.append(" from ");
                err.append(text);
                err.append(":\n");
                err.append(gerr[..]);
                return false;
            }
            if klang_sh_host_rename(tmp[..], dir[..]) == 0 {
                err.append("cannot fetch the package ");
                err.append(name);
                err.append(" from ");
                err.append(text);
                err.append(":\ncannot move ");
                err.append(tmp[..]);
                err.append(" to ");
                err.append(dir[..]);
                err.append(": ");
                fs_read_host_err(err);
                return false;
            }
        }
    }
    dir_out.append(dir[..]);
    dir_out.push('/');
    true
}

fn sh_pkg_root(text: const u8[:], ispath: bool, src_dir: const u8[:],
               url: const u8[:], ref_s: const u8[:], name: const u8[:],
               fetch_mode: i64, root_out: u8[>..]&, err: u8[>..]&) -> bool {
    var dir: u8[>..] = [];
    if ispath {
        if !is_dir(src_dir) {
            err.append("the package ");
            err.append(name);
            err.append("'s source ");
            err.append(text);
            err.append(" is not a directory (");
            err.append(src_dir);
            err.push(')');
            return false;
        }
        dir.append(src_dir);
    } else {
        if !sh_pkg_fetch(text, url, ref_s, name, fetch_mode, dir, err) {
            return false;
        }
    }
    var entry: u8[>..] = [];
    entry.append(dir[..]);
    entry.append(name);
    entry.append(".k");
    if stat_kind(entry[..], true) == 0 {
        err.append("the package ");
        err.append(name);
        err.append(" at ");
        err.append(dir[..]);
        err.append(" has no ");
        err.append(name);
        err.append(".k");
        return false;
    }
    root_out.append(dir[..]);
    true
}

fn sh_pkg_checkout_revision(ispath: bool, url: const u8[:], ref_s: const u8[:], root: const u8[:],
                            cachekey_out: u8[>..]&, rev_out: u8[>..]&, err: u8[>..]&) -> bool {
    if ispath { return true; }
    sh_pkg_git_cache_key(url, ref_s, cachekey_out);
    if !sh_pkg_is_commit_hash(ref_s) { return true; }
    var head_path: u8[>..] = [];
    head_path.append(root);
    head_path.append(".git/HEAD");
    var head: u8[>..] = [];
    if !read_file(head_path[..], head) {
        err.append("cannot identify the locked checkout at ");
        err.append(root);
        return false;
    }
    while head.len > 0 && (head[head.len - 1] == '\r' || head[head.len - 1] == '\n' || head[head.len - 1] == ' ') {
        head.pop();
    }
    var ref_lo: u8[>..] = [];
    for i in 0..ref_s.len { ref_lo.push(sh_to_lower(ref_s[i])); }
    if head.len != 40 || !sh_pkg_is_commit_hash(head[..]) || !sh_starts_with(head[..], ref_lo[..]) {
        err.append("checkout at ");
        err.append(root);
        err.append(" does not match the locked revision ");
        err.append(ref_s);
        return false;
    }
    rev_out.append(head[..]);
    true
}

fn sh_pkg_source_for_root(text: const u8[:], ispath: bool, src_dir: const u8[:],
                          rootdir: const u8[:], out: u8[>..]&) {
    if !ispath {
        out.append(text);
        return;
    }
    let trimmed = if src_dir.len > 0 { src_dir[0..(src_dir.len - 1)] } else { src_dir };
    var pdir: u8[>..] = [];
    sh_pkg_dir(if rootdir.len == 0 { "." } else { rootdir }, pdir);
    var rel_raw: u8[>..] = [];
    fs_relative_to(trimmed, pdir[..], rel_raw);
    var rel: u8[>..] = [];
    sh_pkg_forward_slashes(rel_raw[..], rel);
    if sh_bytes_eq(rel[..], trimmed) {
        out.append(rel[..]);
        return;
    }
    if !sh_starts_with(rel[..], "../") && !sh_starts_with(rel[..], "./") {
        out.append("./");
    }
    out.append(rel[..]);
}

// Scans extern fn C symbol names and extern "lib" block library names via lexer.k.
fn sh_scan_extern_names_into(src: const u8[:], names_out: u8[>..]&, libs_out: u8[>..]&) {
    lex_all(src);
    var i: i64 = 0;
    while i < g_toks.len && g_toks[i].kind != TK_EOF && g_toks[i].kind != TK_ERROR {
        if g_toks[i].kind != TK_EXTERN {
            i += 1;
            continue;
        }
        i += 1;
        var cname: u8[>..] = [];
        if i < g_toks.len && g_toks[i].kind == TK_STRLIT {
            cname.append(lex_tok_str_val(src, g_toks[i]));
            i += 1;
        }
        if i < g_toks.len && g_toks[i].kind == TK_LCURLY {
            if cname.len > 0 {
                libs_out.append(cname[..]);
                libs_out.push(0);
            }
            var depth: i32 = 0;
            while i < g_toks.len && g_toks[i].kind != TK_EOF && g_toks[i].kind != TK_ERROR {
                if g_toks[i].kind == TK_LCURLY { depth += 1; }
                else if g_toks[i].kind == TK_RCURLY { depth -= 1; }
                i += 1;
                if depth <= 0 { break; }
            }
            continue;
        }
        if i >= g_toks.len || g_toks[i].kind != TK_FN { continue; }
        i += 1;
        if i < g_toks.len && g_toks[i].kind == TK_IDENT {
            var leaf: u8[>..] = [];
            leaf.append(lex_tok_raw(src, g_toks[i]));
            i += 1;
            if i < g_toks.len && g_toks[i].kind == TK_COLONCOLON {
                i += 1;
                if i < g_toks.len && g_toks[i].kind == TK_IDENT {
                    leaf.clear();
                    leaf.append(lex_tok_raw(src, g_toks[i]));
                }
            }
            var parens: i32 = 0;
            while i < g_toks.len && g_toks[i].kind != TK_SEMI && g_toks[i].kind != TK_EOF &&
                  g_toks[i].kind != TK_ERROR && g_toks[i].kind != TK_EXTERN {
                let k = g_toks[i].kind;
                if k == TK_LPAREN { parens += 1; }
                else if k == TK_RPAREN { parens -= 1; }
                else if k == TK_ASSIGN && parens == 0 {
                    i += 1;
                    if i < g_toks.len && g_toks[i].kind == TK_STRLIT {
                        cname.clear();
                        cname.append(lex_tok_str_val(src, g_toks[i]));
                    }
                    continue;
                }
                i += 1;
            }
            if cname.len == 0 { cname.append(leaf[..]); }
        }
        if cname.len > 0 {
            names_out.append(cname[..]);
            names_out.push(0);
        }
    }
}

// Fast lexer-only top-level import & extern-block dylib scanner.
fn sh_scan_imports_into(src: const u8[:], imp_out: u8[>..]&, lib_out: u8[>..]&) {
    lex_all(src);
    var depth: i32 = 0;
    var i:     i64 = 0;
    while i < g_toks.len && g_toks[i].kind != TK_EOF && g_toks[i].kind != TK_ERROR {
        let tk = g_toks[i];
        if tk.kind == TK_LCURLY {
            depth += 1;
            i += 1;
            continue;
        }
        if tk.kind == TK_RCURLY {
            if depth > 0 { depth -= 1; }
            i += 1;
            continue;
        }
        if depth == 0 && tk.kind == TK_EXTERN {
            if i + 2 < g_toks.len && g_toks[i + 1].kind == TK_STRLIT && g_toks[i + 2].kind == TK_LCURLY {
                let dlib = lex_tok_str_val(src, g_toks[i + 1]);
                if dlib.len > 0 {
                    lib_out.append(dlib);
                    lib_out.push(0);
                }
            }
            i += 1;
            continue;
        }
        if depth == 0 && tk.kind == TK_IMPORT {
            let line = tk.line;
            let col = (tk.off - tk.line_off) + 1;
            i += 1;
            var rel = false;
            if i < g_toks.len && g_toks[i].kind == TK_DOT {
                rel = true;
                i += 1;
            }
            if i >= g_toks.len || g_toks[i].kind != TK_IDENT { continue; }
            var ipath: u8[>..] = [];
            ipath.append(lex_tok_raw(src, g_toks[i]));
            i += 1;
            while i + 1 < g_toks.len && g_toks[i].kind == TK_DOT && g_toks[i + 1].kind == TK_IDENT {
                ipath.push('/');
                ipath.append(lex_tok_raw(src, g_toks[i + 1]));
                i += 2;
            }
            var isrc: u8[>..] = [];
            if i + 1 < g_toks.len && g_toks[i].kind == TK_IDENT &&
               sh_bytes_eq(lex_tok_raw(src, g_toks[i]), "from") && g_toks[i + 1].kind == TK_STRLIT {
                isrc.append(lex_tok_str_val(src, g_toks[i + 1]));
                i += 2;
            }
            if isrc.len > 0 && sh_find_byte(ipath[..], 0, '/') >= 0 { continue; }
            if i < g_toks.len && g_toks[i].kind == TK_SEMI {
                let etk = g_toks[i];
                let eline = etk.line;
                let ecol = (etk.off - etk.line_off) + etk.len + 1;
                imp_out.append(ipath[..]); imp_out.push(0);
                imp_out.append(isrc[..]); imp_out.push(0);
                imp_out.push(if rel { '1' } else { '0' }); imp_out.push(0);
                sh_append_i64(imp_out, line); imp_out.push(0);
                sh_append_i64(imp_out, col); imp_out.push(0);
                sh_append_i64(imp_out, eline); imp_out.push(0);
                sh_append_i64(imp_out, ecol); imp_out.push(0);
                i += 1;
            }
            continue;
        }
        i += 1;
    }
}

fn sh_pkg_has_sidecar(dir: const u8[:]) -> bool {
    var entries: u8[>..] = [];
    if !list_dir(dir, entries) { return false; }
    var pos: i64 = 0;
    while pos < entries.len {
        var end = sh_find_byte(entries[..], pos, '\n');
        if end < 0 { end = entries.len; }
        if end > pos {
            let name = entries[pos..end];
            if sh_ends_with(name, ".build") {
                var child: u8[>..] = [];
                fs_join_path(dir, name, child);
                if stat_kind(child[..], true) == 1 { return true; }
            }
        }
        pos = end + 1;
    }
    false
}

fn sh_nul_contains(nul_list: const u8[:], item: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < nul_list.len {
        let end = sh_find_byte(nul_list, pos, 0);
        if end < 0 { break; }
        if sh_bytes_eq(nul_list[pos..end], item) { return true; }
        pos = end + 1;
    }
    false
}

fn sh_nul_sort_dedup(raw_nul: const u8[:], out_nul: u8[>..]&) {
    var sorted: u8[>..] = [];
    sh_lex_sort_nul(raw_nul, sorted);
    var pos:   i64 = 0;
    var p_off: i64 = -1;
    var p_len: i64 = -1;
    while pos < sorted.len {
        let end = sh_find_byte(sorted[..], pos, 0);
        if end < 0 { break; }
        let len = end - pos;
        let dup = p_off >= 0 && p_len == len && sh_bytes_eq(sorted[p_off..(p_off + p_len)], sorted[pos..end]);
        if !dup {
            out_nul.append(sorted[pos..end]);
            out_nul.push(0);
            p_off = pos;
            p_len = len;
        }
        pos = end + 1;
    }
}

// Scans all .k files under `root`, skipping `exclude_nul` dirs and subdirs with a `.build` sidecar.
fn sh_pkg_extern_names(root: const u8[:], exclude_nul: const u8[:],
                       names_nul_out: u8[>..]&, libs_nul_out: u8[>..]&) {
    if root.len == 0 || !is_dir(root) { return; }
    var raw_names: u8[>..]  = [];
    var raw_libs:  u8[>..]  = [];
    var dirs:      u8[>..]  = [];
    var d_off:     i64[>..] = [];
    var d_len:     i64[>..] = [];
    d_off.push(0);
    d_len.push(root.len);
    dirs.append(root);
    while d_off.len > 0 {
        let off = d_off.pop();
        let len = d_len.pop();
        let cur_dir = dirs[off..(off + len)];
        var entries: u8[>..] = [];
        if !list_dir(cur_dir, entries) { continue; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                let name = entries[pos..end];
                var child: u8[>..] = [];
                fs_join_path(cur_dir, name, child);
                var sl: u8[>..] = [];
                sh_pkg_forward_slashes(child[..], sl);
                let ck = stat_kind(sl[..], false);
                if ck == 2 {
                    var with_sl: u8[>..] = [];
                    with_sl.append(sl[..]);
                    if with_sl.len > 0 && with_sl[with_sl.len - 1] != '/' { with_sl.push('/'); }
                    if !sh_nul_contains(exclude_nul, with_sl[..]) && !sh_pkg_has_sidecar(sl[..]) {
                        d_off.push(dirs.len);
                        d_len.push(sl.len);
                        dirs.append(sl[..]);
                    }
                } else if ck == 1 && sh_ends_with(name, ".k") {
                    var src: u8[>..] = [];
                    if fs_read_source(sl[..], src) {
                        sh_scan_extern_names_into(src[..], raw_names, raw_libs);
                    }
                }
            }
            pos = end + 1;
        }
    }
    sh_nul_sort_dedup(raw_names[..], names_nul_out);
    sh_nul_sort_dedup(raw_libs[..], libs_nul_out);
}
