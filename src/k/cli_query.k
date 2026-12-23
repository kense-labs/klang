// Pure-K `k query` CLI engine backed by `.k/store/v1` (`def_store.k`).
//
// Provides fast, structured JSON/text code-graph introspection for humans and
// AI coding agents without brittle grep/regex over source files:
//   - `k query list <file.k> [--json]`
//   - `k query def <qname> <file.k> [--json]`
//   - `k query callers <qname> <file.k> [--json]`
//   - `k query callees <qname> <file.k> [--json]`
//   - `k query impact <qname-or-file> <file.k> [--json]`
//   - `k query store-sync <file.k> [--store <path>] [--json]`

import os;
import .strutil;
import .fsutil;
import .def_store;
import .compiler.ast;
import .compiler.tc_state;
import .compiler.program;

fn cq_find_fn(target: const u8[:]) -> u32 {
    // Exact qname match first
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let fid = fi as u32;
        if ds_is_user_fn(fid) && ast_span_eq_str(g_ast_fns[fi].qname, target) {
            return fid;
        }
        fi += 1;
    }
    // Short name match fallback
    fi = 0;
    while fi < g_ast_fns.len {
        let fid = fi as u32;
        if ds_is_user_fn(fid) && ast_span_eq_str(g_ast_fns[fi].name, target) {
            return fid;
        }
        fi += 1;
    }
    return NO_ID;
}

fn cq_collect_direct_callers(target_fid: u32, out: u32[>..]&) {
    out.clear();
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let fid = fi as u32;
        if ds_is_user_fn(fid) && fid != target_fid {
            var cal: u32[>..] = [];
            var st:  u32[>..] = [];
            var en:  u32[>..] = [];
            var gl:  u32[>..] = [];
            var uc = false;
            ds_collect_fn_deps(fid, NO_ID, cal, st, en, gl, uc);
            if ds_contains_u32(cal[..], target_fid) {
                out.push(fid);
            }
        }
        fi += 1;
    }
    ds_sort_u32(out);
}

fn cq_is_test_fn(fid: u32) -> bool {
    if !ds_is_user_fn(fid) { return false; }
    let f = g_ast_fns[fid as i64];
    if (f.flags & (FNF_EXTERN | FNF_THREAD)) != 0 || f.params_len != 0 { return false; }
    let nm = ast_str(f.name);
    return nm.len >= 5 && sh_bytes_eq(nm[0..5], "test_");
}

fn cq_append_fn_list_json(out: u8[>..]&, fids: const u32[:]) {
    out.push('[');
    var i: i64 = 0;
    while i < fids.len {
        let fid = fids[i];
        if i > 0 { out.push(','); }
        let f = g_ast_fns[fid as i64];
        out.push('{');
        sh_json_member_str(out, false, "qname", ast_str(f.qname));
        sh_json_member_str(out, true, "file", ds_fn_file_path(fid));
        sh_json_member_i64(out, true, "line", f.line);
        out.push('}');
        i += 1;
    }
    out.push(']');
}

fn cq_run_query(subcmd: const u8[:], target: const u8[:], store_path: const u8[:],
                as_json: bool, out: u8[>..]&) -> i64 {
    out.clear();
    if sh_bytes_eq(subcmd, "list") {
        if as_json {
            out.append("{\"defs\":[");
            var first = true;
            var fi: i64 = 0;
            while fi < g_ast_fns.len {
                let fid = fi as u32;
                if ds_is_user_fn(fid) {
                    let f = g_ast_fns[fi];
                    var sh: u8[>..] = [];
                    var bh: u8[>..] = [];
                    ds_hash_fn_sig(fid, sh);
                    ds_hash_fn_body(fid, bh);
                    if !first { out.push(','); }
                    first = false;
                    out.push('{');
                    sh_json_member_str(out, false, "kind", "fn");
                    sh_json_member_str(out, true, "qname", ast_str(f.qname));
                    sh_json_member_str(out, true, "file", ds_fn_file_path(fid));
                    sh_json_member_i64(out, true, "line", f.line);
                    sh_json_member_str(out, true, "sig_hash", sh[..]);
                    sh_json_member_str(out, true, "body_hash", bh[..]);
                    sh_json_member_bool(out, true, "pure", (f.flags & FNF_PURE) != 0);
                    sh_json_member_i64(out, true, "contracts", f.contracts_len);
                    out.push('}');
                }
                fi += 1;
            }
            out.append("]}\n");
        } else {
            var fi: i64 = 0;
            while fi < g_ast_fns.len {
                let fid = fi as u32;
                if ds_is_user_fn(fid) {
                    let f = g_ast_fns[fi];
                    var sh: u8[>..] = [];
                    ds_hash_fn_sig(fid, sh);
                    out.append("fn ");
                    out.append(ast_str(f.qname));
                    out.append("  ");
                    out.append(ds_fn_file_path(fid));
                    out.push(':');
                    sh_append_i64(out, f.line);
                    out.append("  sig=");
                    if sh.len >= 12 { out.append(sh[0..12]); }
                    out.push('\n');
                }
                fi += 1;
            }
        }
        return 0;
    }

    if sh_bytes_eq(subcmd, "def") {
        let fid = cq_find_fn(target);
        if fid == NO_ID {
            if as_json {
                out.append("{\"error\":\"definition_not_found\",\"target\":");
                sh_append_json_quoted(out, target);
                out.append("}\n");
            } else {
                out.append("k query def: definition not found: ");
                out.append(target);
                out.push('\n');
            }
            return 1;
        }
        let f = g_ast_fns[fid as i64];
        var sh: u8[>..] = [];
        var bh: u8[>..] = [];
        ds_hash_fn_sig(fid, sh);
        ds_hash_fn_body(fid, bh);
        var cal: u32[>..] = [];
        var st:  u32[>..] = [];
        var en:  u32[>..] = [];
        var gl:  u32[>..] = [];
        var uc = false;
        ds_collect_fn_deps(fid, NO_ID, cal, st, en, gl, uc);
        var user_cal: u32[>..] = [];
        var ci:       i64      = 0;
        while ci < cal.len {
            if cal[ci] != fid && ds_is_user_fn(cal[ci]) { user_cal.push(cal[ci]); }
            ci += 1;
        }
        ds_sort_u32(user_cal);
        var callers: u32[>..] = [];
        cq_collect_direct_callers(fid, callers);

        if as_json {
            out.push('{');
            sh_json_member_str(out, false, "kind", "fn");
            sh_json_member_str(out, true, "qname", ast_str(f.qname));
            sh_json_member_str(out, true, "file", ds_fn_file_path(fid));
            sh_json_member_i64(out, true, "line", f.line);
            sh_json_member_i64(out, true, "end_line", f.end_line);
            sh_json_member_str(out, true, "sig_hash", sh[..]);
            sh_json_member_str(out, true, "body_hash", bh[..]);
            sh_json_member_bool(out, true, "pure", (f.flags & FNF_PURE) != 0);
            sh_json_member_bool(out, true, "async", (f.flags & FNF_ASYNC) != 0);
            sh_json_member_i64(out, true, "contracts", f.contracts_len);
            sh_json_key(out, true, "callees");
            cq_append_fn_list_json(out, user_cal[..]);
            sh_json_key(out, true, "callers");
            cq_append_fn_list_json(out, callers[..]);
            out.append("}\n");
        } else {
            out.append("fn "); out.append(ast_str(f.qname)); out.push('\n');
            out.append("  location:  "); out.append(ds_fn_file_path(fid)); out.push(':'); sh_append_i64(out, f.line); out.push('\n');
            out.append("  sig_hash:  "); out.append(sh[..]); out.push('\n');
            out.append("  body_hash: "); out.append(bh[..]); out.push('\n');
            out.append("  callees:   "); sh_append_i64(out, user_cal.len); out.push('\n');
            out.append("  callers:   "); sh_append_i64(out, callers.len); out.push('\n');
        }
        return 0;
    }

    if sh_bytes_eq(subcmd, "caps") {
        let fid = cq_find_fn(target);
        if fid == NO_ID {
            if as_json {
                out.append("{\"error\":\"definition_not_found\",\"target\":");
                sh_append_json_quoted(out, target);
                out.append("}\n");
            } else {
                out.append("k query caps: definition not found: ");
                out.append(target); out.push('\n');
            }
            return 1;
        }
        let f = g_ast_fns[fid as i64];
        let explicit = (f.flags2 & FNF2_HAS_NEEDS) != 0;
        let decl_mask = if explicit { f.caps_mask } else { 0 };
        var inf_mask: u32 = 0;
        var spi:      i64 = 0;
        while spi < g_tc_specs.len {
            if g_tc_specs[spi].fn_id == fid && spi < g_tc_spec_caps.len {
                inf_mask = inf_mask | g_tc_spec_caps[spi];
            }
            spi += 1;
        }
        if as_json {
            out.push('{');
            sh_json_member_str(out, false, "qname", ast_str(f.qname));
            sh_json_member_bool(out, true, "explicit_needs", explicit);
            sh_json_key(out, true, "declared_caps");
            ast_append_caps_json(out, decl_mask);
            sh_json_key(out, true, "inferred_caps");
            ast_append_caps_json(out, inf_mask);
            out.append("}\n");
        } else {
            out.append("fn "); out.append(ast_str(f.qname));
            out.append(" declared={"); ast_append_caps_csv(out, decl_mask);
            out.append("} inferred={"); ast_append_caps_csv(out, inf_mask);
            out.append("}\n");
        }
        return 0;
    }

    if sh_bytes_eq(subcmd, "callers") || sh_bytes_eq(subcmd, "callees") {
        let fid = cq_find_fn(target);
        if fid == NO_ID {
            if as_json {
                out.append("{\"error\":\"definition_not_found\",\"target\":");
                sh_append_json_quoted(out, target);
                out.append("}\n");
            } else {
                out.append("k query "); out.append(subcmd); out.append(": definition not found: ");
                out.append(target); out.push('\n');
            }
            return 1;
        }
        var res: u32[>..] = [];
        if sh_bytes_eq(subcmd, "callers") {
            cq_collect_direct_callers(fid, res);
        } else {
            var cal: u32[>..] = [];
            var st:  u32[>..] = [];
            var en:  u32[>..] = [];
            var gl:  u32[>..] = [];
            var uc = false;
            ds_collect_fn_deps(fid, NO_ID, cal, st, en, gl, uc);
            var ci: i64 = 0;
            while ci < cal.len {
                if cal[ci] != fid && ds_is_user_fn(cal[ci]) { res.push(cal[ci]); }
                ci += 1;
            }
            ds_sort_u32(res);
        }
        if as_json {
            out.push('{');
            sh_json_member_str(out, false, "target", ast_str(g_ast_fns[fid as i64].qname));
            sh_json_key(out, true, subcmd);
            cq_append_fn_list_json(out, res[..]);
            out.append("}\n");
        } else {
            var i: i64 = 0;
            while i < res.len {
                let rf = g_ast_fns[res[i] as i64];
                out.append(ast_str(rf.qname)); out.append("  ");
                out.append(ds_fn_file_path(res[i])); out.push(':');
                sh_append_i64(out, rf.line); out.push('\n');
                i += 1;
            }
        }
        return 0;
    }

    if sh_bytes_eq(subcmd, "impact") {
        var seeds: u32[>..] = [];
        let exact = cq_find_fn(target);
        if exact != NO_ID {
            seeds.push(exact);
        } else {
            // Match by file suffix/substring
            var fi: i64 = 0;
            while fi < g_ast_fns.len {
                let fid = fi as u32;
                if ds_is_user_fn(fid) && sh_contains(ds_fn_file_path(fid), target) {
                    seeds.push(fid);
                }
                fi += 1;
            }
        }
        var affected: u32[>..] = [];
        ds_compute_reverse_impact(seeds[..], affected);
        var tests: u32[>..] = [];
        var ai:    i64      = 0;
        while ai < affected.len {
            if cq_is_test_fn(affected[ai]) { tests.push(affected[ai]); }
            ai += 1;
        }
        if as_json {
            out.push('{');
            sh_json_member_str(out, false, "target", target);
            sh_json_key(out, true, "seeds");
            cq_append_fn_list_json(out, seeds[..]);
            sh_json_key(out, true, "affected");
            cq_append_fn_list_json(out, affected[..]);
            sh_json_key(out, true, "affected_tests");
            cq_append_fn_list_json(out, tests[..]);
            out.append("}\n");
        } else {
            out.append("affected definitions ("); sh_append_i64(out, affected.len); out.append("):\n");
            var i: i64 = 0;
            while i < affected.len {
                out.append("  "); out.append(ast_str(g_ast_fns[affected[i] as i64].qname)); out.push('\n');
                i += 1;
            }
            out.append("affected tests ("); sh_append_i64(out, tests.len); out.append("):\n");
            i = 0;
            while i < tests.len {
                out.append("  "); out.append(ast_str(g_ast_fns[tests[i] as i64].qname)); out.push('\n');
                i += 1;
            }
        }
        return 0;
    }

    if sh_bytes_eq(subcmd, "store-sync") || sh_bytes_eq(subcmd, "store-diff") {
        let do_write = sh_bytes_eq(subcmd, "store-sync");
        var idx_path: u8[>..] = [];
        if store_path.len > 0 {
            fs_join_path(store_path, "index.tsv", idx_path);
        } else {
            idx_path.append(".k/store/v1/index.tsv");
        }
        var prev: u8[>..] = [];
        let had_prev = file_exists(idx_path[..]) && fs_read_source(idx_path[..], prev);
        var changed:  u32[>..] = [];
        var affected: u32[>..] = [];
        if had_prev {
            ds_diff_against_snapshot(prev[..], changed, affected);
        } else {
            var fi: i64 = 0;
            while fi < g_ast_fns.len {
                if ds_is_user_fn(fi as u32) {
                    changed.push(fi as u32);
                    affected.push(fi as u32);
                }
                fi += 1;
            }
        }
        let wrote = if do_write { ds_write_index_file(idx_path[..]) } else { true };
        var tests: u32[>..] = [];
        var ai:    i64      = 0;
        while ai < affected.len {
            if cq_is_test_fn(affected[ai]) { tests.push(affected[ai]); }
            ai += 1;
        }
        if as_json {
            out.push('{');
            sh_json_member_bool(out, false, "had_snapshot", had_prev);
            sh_json_member_bool(out, true, "wrote", do_write && wrote);
            sh_json_member_str(out, true, "index_path", idx_path[..]);
            sh_json_key(out, true, "changed");
            cq_append_fn_list_json(out, changed[..]);
            sh_json_key(out, true, "affected");
            cq_append_fn_list_json(out, affected[..]);
            sh_json_key(out, true, "affected_tests");
            cq_append_fn_list_json(out, tests[..]);
            out.append("}\n");
        } else {
            // Plain mode for `store-diff` emits one affected test qname per line
            if !do_write {
                if !had_prev {
                    out.append("*ALL*\n");
                } else {
                    var ti: i64 = 0;
                    while ti < tests.len {
                        out.append(ast_str(g_ast_fns[tests[ti] as i64].qname));
                        out.push('\n');
                        ti += 1;
                    }
                }
            } else {
                out.append("store: "); out.append(idx_path[..]);
                out.append(" changed="); sh_append_i64(out, changed.len);
                out.append(" affected="); sh_append_i64(out, affected.len);
                out.append(" tests="); sh_append_i64(out, tests.len);
                out.push('\n');
            }
        }
        return if wrote { 0 } else { 1 };
    }

    if as_json {
        out.append("{\"error\":\"unknown_subcommand\",\"subcommand\":");
        sh_append_json_quoted(out, subcmd);
        out.append("}\n");
    } else {
        out.append("k query: unknown subcommand (expected: list, def, callers, callees, impact, store-sync)\n");
    }
    return 1;
}
