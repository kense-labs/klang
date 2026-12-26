// `k fix` — Machine-applicable compiler quick-fix applier (v1.6 Vibe-Native K).
// Runs typecheck, collects non-overlapping compiler-attached fixes (`g_ast_diag_fixes`),
// applies edits atomically bottom-to-top per file, and loops up to `--max-passes` to
// converge cascading fixes (e.g. `?` -> `fails { E }` -> `needs { Cap }`).

import std;
import os;
import .strutil;
import .fsutil;
import .program_load;
import .cli_api;
import .compiler.ast;
import .compiler.program;
import .compiler.async_lower;
import .compiler.resolve;
import .compiler.tc_check;
import .compiler.lsp_analysis;

pure fn fix_clamp_passes(n: i64) -> i64
    ensures bounded: 1 <= result && result <= 8
{
    if n < 1 { return 1; }
    if n > 8 { return 8; }
    return n;
}

pure fn fix_ranges_disjoint(s1: i64, e1: i64, s2: i64, e2: i64) -> bool
    requires ord1: 0 <= s1 && s1 <= e1
    requires ord2: 0 <= s2 && s2 <= e2
    ensures exact: result == (e1 <= s2 || e2 <= s1)
{
    return e1 <= s2 || e2 <= s1;
}

struct FixEditRec {
    start_off: i64 = 0,
    end_off:   i64 = 0,
    line:      i64 = 0,
    col:       i64 = 0,
    path_o:    i64 = 0, path_l: i64 = 0,
    title_o:   i64 = 0, title_l: i64 = 0,
    repl_o:    i64 = 0, repl_l: i64 = 0,
}

fn fix_line_col_to_off(src: const u8[:], line_1: i64, col_1: i64) -> i64 {
    if line_1 < 1 || col_1 < 1 { return -1; }
    var cur: i64 = 1;
    var p:   i64 = 0;
    while p < src.len && cur < line_1 {
        if src[p] == '\n' { cur += 1; }
        p += 1;
    }
    if cur != line_1 { return -1; }
    var off = p + col_1 - 1;
    if off > src.len { off = src.len; }
    return off;
}

fn fix_run_pass(exe: const u8[:], entry_file: const u8[:], sdirs_base: const u8[:],
                offline: bool, dry_run: bool, applied_out: FixEditRec[>..]&,
                pool_out: u8[>..]&, rem_errs_out: i64&) -> bool {
    var err: u8[>..] = [];
    let fmode: i64 = if offline { 2 } else { 0 };
    if !sh_program_load(entry_file, sdirs_base, fs_dir_of(exe), fmode, "", false, err, false, false) {
        rem_errs_out = 1;
        return false;
    }
    var sdirs_nul: u8[>..] = [];
    sh_pl_build_sdirs_nul(sdirs_base, sdirs_nul);
    let lerrs = comp_load_program_fs_ov(entry_file, sdirs_nul[..], "", false);
    if lerrs == 0 {
        let _ = comp_lower_async_all();
        let _ = comp_resolve_types();
        if ast_error_count() == 0 { comp_lower_refinements(); }
        if ast_error_count() == 0 { let _ = comp_typecheck_program(false, true); }
    }
    rem_errs_out = lerrs + ast_error_count();

    // Group candidate fixes per unique target-package file path
    var file_paths: u8[>..]         = []; // NUL-separated unique paths
    var cands:      FixEditRec[>..] = [];
    var cpool:      u8[>..]         = [];
    var di:         i64             = 0;
    while di < g_ast_diags.len {
        let dg = g_ast_diags[di];
        di += 1;
        if dg.fix_len == 0 { continue; }
        // Take the primary (first) machine-applicable fix on each diagnostic.
        let fx = g_ast_diag_fixes[dg.fix_off as i64];
        if fx.fileidx < 0 || fx.fileidx >= g_prog_files.len { continue; }
        if !api_in_target_pkg(fx.fileidx, sdirs_nul[..]) { continue; }
        let fpath = ast_str(g_prog_files[fx.fileidx].path);
        var fsrc: u8[>..] = [];
        if !read_file(fpath, fsrc) { continue; }
        let s_off = fix_line_col_to_off(fsrc[..], fx.line, fx.col);
        let e_off = fix_line_col_to_off(fsrc[..], fx.end_line, fx.end_col);
        if s_off < 0 || e_off < s_off { continue; }
        let po = cpool.len; cpool.append(fpath);
        let to = cpool.len; cpool.append(ast_str(fx.title));
        let ro = cpool.len; cpool.append(ast_str(fx.replacement));
        cands.push(FixEditRec {
            start_off: s_off,
            end_off:   e_off,
            line:      fx.line,
            col:       fx.col,
            path_o:    po, path_l: fpath.len,
            title_o:   to, title_l: fx.title.len,
            repl_o:    ro, repl_l: fx.replacement.len,
        });
        if !sh_nul_contains(file_paths[..], fpath) {
            file_paths.append(fpath);
            file_paths.push(0);
        }
    }
    if cands.len == 0 { return false; }

    var any_applied = false;
    var fp: i64 = 0;
    while fp < file_paths.len {
        let fe = sh_find_byte(file_paths[..], fp, 0);
        if fe < 0 { break; }
        let fpath = file_paths[fp..fe];
        fp = fe + 1;

        var f_edits: FixEditRec[>..] = [];
        for ci in 0..cands.len {
            let c = cands[ci];
            if !sh_bytes_eq(cpool[c.path_o..(c.path_o + c.path_l)], fpath) { continue; }
            var dup_or_ov = false;
            for ei in 0..f_edits.len {
                let ex = f_edits[ei];
                if ex.start_off == c.start_off && ex.end_off == c.end_off {
                    dup_or_ov = true;
                    break;
                }
                if !fix_ranges_disjoint(ex.start_off, ex.end_off, c.start_off, c.end_off) {
                    dup_or_ov = true;
                    break;
                }
            }
            if !dup_or_ov { f_edits.push(c); }
        }
        if f_edits.len == 0 { continue; }

        // Sort descending by start_off (bottom-to-top) so byte offsets stay exact.
        var si: i64 = 1;
        while si < f_edits.len {
            let cur = f_edits[si];
            var sj = si - 1;
            while sj >= 0 && f_edits[sj].start_off < cur.start_off {
                f_edits[sj + 1] = f_edits[sj];
                sj -= 1;
            }
            f_edits[sj + 1] = cur;
            si += 1;
        }

        if !dry_run {
            var src: u8[>..] = [];
            if !read_file(fpath, src) { continue; }
            for ei in 0..f_edits.len {
                let ed = f_edits[ei];
                let repl = cpool[ed.repl_o..(ed.repl_o + ed.repl_l)];
                var next_s: u8[>..] = [];
                next_s.append(src[0..ed.start_off]);
                next_s.append(repl);
                next_s.append(src[ed.end_off..src.len]);
                src.clear();
                src.append(next_s[..]);
            }
            if !write_file(fpath, src[..]) { continue; }
        }
        for ei in 0..f_edits.len {
            let ed = f_edits[ei];
            let po = pool_out.len; pool_out.append(cpool[ed.path_o..(ed.path_o + ed.path_l)]);
            let to = pool_out.len; pool_out.append(cpool[ed.title_o..(ed.title_o + ed.title_l)]);
            let ro = pool_out.len; pool_out.append(cpool[ed.repl_o..(ed.repl_o + ed.repl_l)]);
            applied_out.push(FixEditRec {
                start_off: ed.start_off,
                end_off:   ed.end_off,
                line:      ed.line,
                col:       ed.col,
                path_o:    po, path_l: ed.path_l,
                title_o:   to, title_l: ed.title_l,
                repl_o:    ro, repl_l: ed.repl_l,
            });
            any_applied = true;
        }
    }
    return any_applied;
}

fn sh_run_fix(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var target:     u8[>..] = [];
    var stdlib_opt: u8[>..] = [];
    var dry_run = false;
    var as_json = false;
    var offline = false;
    var max_passes: i64 = 4;

    var pos: i64 = 0;
    while pos < args_nul.len {
        let end = sh_find_byte(args_nul, pos, 0);
        if end < 0 { break; }
        let a = args_nul[pos..end];
        pos = end + 1;
        if sh_bytes_eq(a, "--dry-run") { dry_run = true; }
        else if sh_bytes_eq(a, "--json") { as_json = true; }
        else if sh_bytes_eq(a, "--offline") { offline = true; }
        else if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { stdlib_opt.clear(); stdlib_opt.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if sh_bytes_eq(a, "--max-passes") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 {
                let pv = sh_parse_i64_dec(args_nul[pos..e2]);
                if pv > 0 { max_passes = fix_clamp_passes(pv); }
                pos = e2 + 1;
            }
        } else if a.len > 0 && a[0] == '-' {
            var em: u8[>..] = "k fix: unknown or incomplete option ";
            em.append(a); em.push('\n');
            write_stderr(em[..]);
            return 2;
        } else if target.len == 0 {
            target.append(a);
        } else {
            write_stderr("k fix: expected at most one input file or directory\n");
            return 2;
        }
    }

    var entry_file: u8[>..] = [];
    var err:        u8[>..] = [];
    if !api_resolve_entry_target(target[..], entry_file, err) {
        err.push('\n'); write_stderr(err[..]); return 1;
    }

    var sdirs_base: u8[>..] = [];
    lsp_host_stdlib_dirs(stdlib_opt[..], sdirs_base);

    var applied:  FixEditRec[>..] = [];
    var pool:     u8[>..]         = [];
    var rem_errs: i64             = 0;
    var passes:   i64             = 0;
    let limit = if dry_run { 1 } else { fix_clamp_passes(max_passes) };
    while passes < limit {
        passes += 1;
        let did = fix_run_pass(exe, entry_file[..], sdirs_base[..], offline, dry_run, applied, pool, rem_errs);
        if !did { break; }
    }
    // Re-check final error count after edits were written.
    if !dry_run && applied.len > 0 {
        var dummy_ed: FixEditRec[>..] = [];
        var dummy_p:  u8[>..]         = [];
        let _ = fix_run_pass(exe, entry_file[..], sdirs_base[..], offline, true, dummy_ed, dummy_p, rem_errs);
    }

    var out: u8[>..] = [];
    if as_json {
        out.append("{\"file\":");
        sh_append_json_quoted(out, entry_file[..]);
        out.append(",\"dry_run\":");
        out.append(if dry_run { "true" } else { "false" });
        out.append(",\"passes\":");
        sh_append_i64(out, passes);
        out.append(",\"applied\":");
        sh_append_i64(out, applied.len);
        out.append(",\"remaining_errors\":");
        sh_append_i64(out, rem_errs);
        out.append(",\"edits\":[");
        for i in 0..applied.len {
            let e = applied[i];
            if i > 0 { out.push(','); }
            out.append("{\"file\":");
            sh_append_json_quoted(out, pool[e.path_o..(e.path_o + e.path_l)]);
            out.append(",\"line\":"); sh_append_i64(out, e.line);
            out.append(",\"col\":"); sh_append_i64(out, e.col);
            out.append(",\"title\":");
            sh_append_json_quoted(out, pool[e.title_o..(e.title_o + e.title_l)]);
            out.append(",\"replacement\":");
            sh_append_json_quoted(out, pool[e.repl_o..(e.repl_o + e.repl_l)]);
            out.push('}');
        }
        out.append("]}\n");
    } else {
        for i in 0..applied.len {
            let e = applied[i];
            out.append(if dry_run { "would fix " } else { "fixed " });
            out.append(pool[e.path_o..(e.path_o + e.path_l)]);
            out.push(':'); sh_append_i64(out, e.line);
            out.push(':'); sh_append_i64(out, e.col);
            out.append(" — ");
            out.append(pool[e.title_o..(e.title_o + e.title_l)]);
            out.push('\n');
        }
        out.append(if dry_run { "k fix (dry-run): " } else { "k fix: " });
        sh_append_i64(out, applied.len);
        out.append(" fix(es), ");
        sh_append_i64(out, rem_errs);
        out.append(" remaining error(s)\n");
    }
    write_stdout(out[..]);
    flush_stdout();
    return if rem_errs == 0 || (dry_run && applied.len > 0) { 0 } else { 1 };
}
