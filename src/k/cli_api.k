// `k api` — MoonBit `.mbti`-inspired contract interface generator & SemVer API diff gate.
// Emits deterministic, sorted public contract signatures (types, structs with `readonly` &
// `struct invariant`, enums, globals, and functions with `pure`/`checkfree`/`abortfree`/`total`/
// `nowrap`, `fails { ... }`, `needs { ... }`, `requires`/`ensures`) for human review & AI agents.

import std;
import os;
import .strutil;
import .fsutil;
import .project_manifest;
import .project_graph;
import .program_load;
import .compiler.ast;
import .compiler.dump;
import .compiler.program;
import .compiler.async_lower;
import .compiler.resolve;
import .compiler.fails_lower;
import .compiler.tc_check;
import .compiler.lsp_analysis;

const API_KIND_ALIAS:  u8 = 1;
const API_KIND_ENUM:   u8 = 2;
const API_KIND_STRUCT: u8 = 3;
const API_KIND_GLOBAL: u8 = 4;
const API_KIND_FN:     u8 = 5;

pure fn api_entry_kind_valid(k: u8) -> bool
    ensures exact: result == (k >= 1 && k <= 5)
{
    return k >= 1 && k <= 5;
}

struct ApiEntry {
    kind:   u8  = 0,
    name_o: i64 = 0, name_l: i64 = 0,
    sig_o:  i64 = 0, sig_l: i64 = 0,
    doc_o:  i64 = 0, doc_l: i64 = 0,
}

fn api_kind_name(k: u8) -> const u8[:] {
    if k == API_KIND_ALIAS { return "type"; }
    if k == API_KIND_ENUM { return "enum"; }
    if k == API_KIND_STRUCT { return "struct"; }
    if k == API_KIND_GLOBAL { return "global"; }
    return "fn";
}

fn api_str_lt(a: const u8[:], b: const u8[:]) -> bool {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in 0..n {
        if a[i] != b[i] { return a[i] < b[i]; }
    }
    return a.len < b.len;
}

fn api_entry_lt(buf: const u8[:], a: ApiEntry, b: ApiEntry) -> bool {
    if a.kind != b.kind { return a.kind < b.kind; }
    let na = buf[a.name_o..(a.name_o + a.name_l)];
    let nb = buf[b.name_o..(b.name_o + b.name_l)];
    return api_str_lt(na, nb);
}

fn api_is_internal_name(qn: const u8[:]) -> bool {
    sh_starts_with(qn, "__k_") || sh_contains(qn, "::__k_") || sh_contains(qn, "#")
}

fn api_path_in_sdirs(fpath: const u8[:], sdirs_nul: const u8[:]) -> bool {
    var abs_f: u8[>..] = [];
    if !realpath(fpath, abs_f) { abs_f.append(fpath); }
    var p: i64 = 0;
    while p < sdirs_nul.len {
        let e = sh_find_byte(sdirs_nul, p, 0);
        if e < 0 { break; }
        if e > p {
            var abs_d: u8[>..] = [];
            if !realpath(sdirs_nul[p..e], abs_d) { abs_d.append(sdirs_nul[p..e]); }
            if abs_d.len > 0 && sh_starts_with(abs_f[..], abs_d[..]) { return true; }
        }
        p = e + 1;
    }
    return false;
}

fn api_in_target_pkg(fileidx: i32, sdirs_nul: const u8[:]) -> bool {
    if fileidx < 0 || fileidx >= g_prog_files.len { return false; }
    if fileidx == 0 { return true; }
    let pf = g_prog_files[fileidx];
    if pf.pkg != 0 { return false; }
    if pf.pkg >= 0 && pf.pkg < g_prog_pkgs.len && g_prog_pkgs[pf.pkg].is_stdlib { return false; }
    if api_path_in_sdirs(ast_str(pf.path), sdirs_nul) { return false; }
    return true;
}

fn api_format_fn_sig(sf: AstFn, out: u8[>..]&) {
    if (sf.flags & FNF_DEPRECATED) != 0 { out.append("deprecated "); }
    if (sf.flags & FNF_EXPORT) != 0 { out.append("export "); }
    if (sf.flags & FNF_EXTERN) != 0 && sf.dylib.len == 0 { out.append("extern "); }
    if (sf.flags & FNF_MAY_ABORT) != 0 { out.append("may_abort "); }
    if (sf.flags & FNF_TOTAL) != 0 && (sf.flags & FNF_INHERIT_TOT) == 0 { out.append("total "); }
    else if (sf.flags & FNF_ABORTFREE) != 0 && (sf.flags & FNF_INHERIT_AF) == 0 { out.append("abortfree "); }
    if (sf.flags & FNF_CHECKFREE) != 0 && (sf.flags & FNF_INHERIT_CF) == 0 { out.append("checkfree "); }
    if (sf.flags & FNF_NOWRAP) != 0 { out.append("nowrap "); }
    if (sf.flags2 & FNF2_BROADCAST) != 0 { out.append("broadcast "); }
    if (sf.flags2 & FNF2_OPAQUE) != 0 { out.append("opaque "); }
    if (sf.flags2 & FNF2_PROOF) != 0 { out.append("proof "); }
    else if (sf.flags & FNF_SPEC) != 0 { out.append("spec "); }
    else if (sf.flags & FNF_PURE) != 0 { out.append("pure "); }
    if (sf.flags & FNF_SIMD) != 0 { out.append("simd "); }
    if (sf.flags & FNF_INLINE) != 0 { out.append("inline "); }
    if (sf.flags & FNF_REC) != 0 { out.append("recursive "); }
    if (sf.flags & FNF_ASYNC) != 0 { out.append("async "); }
    out.append(if (sf.flags & FNF_THREAD) != 0 { "thread_fn " } else { "fn " });
    out.append(ast_str(sf.qname));
    dump_generics(out, sf.generics_off, sf.generics_len);
    out.push('(');
    var i: u32 = 0;
    while i < sf.params_len {
        if i > 0 { out.append(", "); }
        let pm = g_ast_params[(sf.params_off + i) as i64];
        if pm.borrows { out.append("borrow "); }
        if pm.is_var { out.append("var "); }
        out.append(ast_str(pm.name));
        if pm.type_id != NO_ID {
            out.append(": ");
            dump_type(out, pm.type_id);
        }
        if pm.default_val != NO_ID {
            out.append(" = ");
            dump_node(out, pm.default_val, 0);
        }
        i += 1;
    }
    out.push(')');
    if sf.fails_res_enum != NO_ID {
        if sf.fails_ok_ty != NO_ID {
            out.append(" -> ");
            dump_type(out, sf.fails_ok_ty);
        }
        out.append(" fails { ");
        var fi: u32 = 0;
        while fi < sf.fails_len {
            if fi > 0 { out.append(", "); }
            dump_type(out, g_ast_type_ids[(sf.fails_off + fi) as i64]);
            fi += 1;
        }
        out.append(" }");
    } else if (sf.flags & FNF_HAS_RETS) != 0 && sf.rets_len > 0 {
        out.append(" -> ");
        var ri: u32 = 0;
        while ri < sf.rets_len {
            if ri > 0 { out.append(", "); }
            dump_type(out, g_ast_type_ids[(sf.rets_off + ri) as i64]);
            ri += 1;
        }
    }
    if (sf.flags2 & FNF2_HAS_NEEDS) != 0 && sf.caps_mask != 0 {
        out.append(" needs { ");
        ast_append_caps_csv(out, sf.caps_mask);
        out.append(" }");
    }
    var ci: u32 = 0;
    while ci < sf.contracts_len {
        let ct = g_ast_contracts[(sf.contracts_off + ci) as i64];
        out.append("\n    ");
        out.append(if ct.is_ensures { "ensures " } else { "requires " });
        if ct.name.len > 0 {
            out.append(ast_str(ct.name));
            out.append(": ");
        }
        dump_node(out, ct.expr, 1);
        ci += 1;
    }
    if sf.decreases != NO_ID {
        out.append("\n    decreases ");
        dump_node(out, sf.decreases, 1);
    }
}

fn api_format_struct_sig(st: AstStruct, out: u8[>..]&) {
    if st.is_readonly { out.append("readonly "); }
    if st.is_root { out.append("root "); }
    out.append("struct ");
    out.append(ast_str(st.qname));
    dump_generics(out, st.generics_off, st.generics_len);
    out.append(" {");
    dump_fields(out, st.fields_off, st.fields_len, 0);
    var ii: u32 = 0;
    while ii < st.invs_len {
        let iv = g_ast_contracts[(st.invs_off + ii) as i64];
        out.append("\n    invariant ");
        if iv.name.len > 0 {
            out.append(ast_str(iv.name));
            out.append(": ");
        }
        dump_node(out, iv.expr, 1);
        out.push(',');
        ii += 1;
    }
    if st.fields_len > 0 || st.invs_len > 0 { out.push('\n'); }
    out.push('}');
}

fn api_format_enum_sig(en: AstEnum, out: u8[>..]&) {
    out.append("enum ");
    out.append(ast_str(en.qname));
    dump_generics(out, en.generics_off, en.generics_len);
    out.append(" {");
    var vi: u32 = 0;
    while vi < en.vars_len {
        let v = g_ast_variants[(en.vars_off + vi) as i64];
        out.append("\n    ");
        out.append(ast_str(v.name));
        if v.has_payload {
            out.append(" {");
            dump_fields(out, v.fields_off, v.fields_len, 1);
            if v.fields_len > 0 { out.append("\n    "); }
            out.push('}');
        }
        out.push(',');
        vi += 1;
    }
    if en.vars_len > 0 { out.push('\n'); }
    out.push('}');
}

fn api_emit_line_diff(old_s: const u8[:], new_s: const u8[:], out: u8[>..]&) {
    var o_off: i64[>..] = [];
    var o_len: i64[>..] = [];
    var p:     i64      = 0;
    while p < old_s.len {
        var e = sh_find_byte(old_s, p, '\n');
        if e < 0 { e = old_s.len; }
        o_off.push(p); o_len.push(e - p);
        p = if e < old_s.len { e + 1 } else { old_s.len };
    }
    var n_off: i64[>..] = [];
    var n_len: i64[>..] = [];
    p = 0;
    while p < new_s.len {
        var e = sh_find_byte(new_s, p, '\n');
        if e < 0 { e = new_s.len; }
        n_off.push(p); n_len.push(e - p);
        p = if e < new_s.len { e + 1 } else { new_s.len };
    }
    let m = if o_off.len > n_off.len { o_off.len } else { n_off.len };
    var shown: i64 = 0;
    for i in 0..m {
        let has_o = i < o_off.len;
        let has_n = i < n_off.len;
        let ol = if has_o { old_s[o_off[i]..(o_off[i] + o_len[i])] } else { "" };
        let nl = if has_n { new_s[n_off[i]..(n_off[i] + n_len[i])] } else { "" };
        if has_o && has_n && sh_bytes_eq(ol, nl) { continue; }
        if shown < 40 {
            if has_o { out.append("- "); out.append(ol); out.push('\n'); }
            if has_n { out.append("+ "); out.append(nl); out.push('\n'); }
        }
        shown += 1;
    }
}

fn api_resolve_entry_target(raw_target: const u8[:], out_file: u8[>..]&, err: u8[>..]&) -> bool {
    var tgt: u8[>..] = [];
    if raw_target.len > 0 { tgt.append(raw_target); } else { tgt.push('.'); }
    if stat_kind(tgt[..], false) == 1 {
        out_file.append(tgt[..]);
        return true;
    }
    if stat_kind(tgt[..], false) == 2 {
        var proj = str("");
        if kp_discover(tgt[..], proj) {
            var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = [];
            if !kp_read(proj[..], m, deps, members, err) { return false; }
            if m.entry.len > 0 {
                let ef = kp_join(proj[..], m.entry[..]);
                if file_exists(ef[..]) { out_file.append(ef[..]); return true; }
            }
            if m.name.len > 0 {
                let libf = str(proj[..], "/", m.name[..], ".k");
                if file_exists(libf[..]) { out_file.append(libf[..]); return true; }
            }
            let mf = kp_join(proj[..], "main.k");
            if file_exists(mf[..]) { out_file.append(mf[..]); return true; }
        }
        let direct = kp_join(tgt[..], "main.k");
        if file_exists(direct[..]) { out_file.append(direct[..]); return true; }
        err.append("k api: no entry .k file found in directory: ");
        err.append(tgt[..]);
        return false;
    }
    err.append("k api: cannot open file or directory: ");
    err.append(tgt[..]);
    return false;
}

fn sh_run_api(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    var target:     u8[>..] = [];
    var write_path: u8[>..] = [];
    var check_path: u8[>..] = [];
    var only_pfx:   u8[>..] = [];
    var stdlib_opt: u8[>..] = [];
    var as_json = false;
    var include_docs = false;
    var offline = false;

    var pos: i64 = 0;
    while pos < args_nul.len {
        let end = sh_find_byte(args_nul, pos, 0);
        if end < 0 { break; }
        let a = args_nul[pos..end];
        pos = end + 1;
        if sh_bytes_eq(a, "--json") { as_json = true; }
        else if sh_bytes_eq(a, "--include-docs") { include_docs = true; }
        else if sh_bytes_eq(a, "--offline") { offline = true; }
        else if sh_bytes_eq(a, "--write") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { write_path.clear(); write_path.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if sh_bytes_eq(a, "--check") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { check_path.clear(); check_path.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if sh_bytes_eq(a, "--only") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { only_pfx.clear(); only_pfx.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if sh_bytes_eq(a, "--stdlib") && pos < args_nul.len {
            let e2 = sh_find_byte(args_nul, pos, 0);
            if e2 >= 0 { stdlib_opt.clear(); stdlib_opt.append(args_nul[pos..e2]); pos = e2 + 1; }
        } else if a.len > 0 && a[0] == '-' {
            var em: u8[>..] = "k api: unknown or incomplete option ";
            em.append(a); em.push('\n');
            write_stderr(em[..]);
            return 2;
        } else if target.len == 0 {
            target.append(a);
        } else {
            write_stderr("k api: expected at most one input file or directory\n");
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
    let fmode: i64 = if offline { 2 } else { 0 };
    if !sh_program_load(entry_file[..], sdirs_base[..], fs_dir_of(exe), fmode, "", false, err, false, false) {
        err.push('\n'); write_stderr(err[..]); return 1;
    }
    var sdirs_nul: u8[>..] = [];
    sh_pl_build_sdirs_nul(sdirs_base[..], sdirs_nul);
    let lerrs = comp_load_program_fs_ov(entry_file[..], sdirs_nul[..], "", false);
    if lerrs == 0 {
        let _ = comp_lower_async_all();
        let _ = comp_resolve_types();
        if ast_error_count() == 0 { comp_lower_refinements(); }
        if ast_error_count() == 0 { let _ = comp_typecheck_program(false, true); }
    }
    if lerrs > 0 || ast_error_count() > 0 {
        var diag_out: u8[>..] = [];
        comp_format_diags(entry_file[..], diag_out);
        write_stderr(diag_out[..]);
        return 1;
    }

    // Collect top-level declarations belonging to the target package (pkg == 0)
    var buf:     u8[>..]       = [];
    var entries: ApiEntry[>..] = [];
    var sig:     u8[>..]       = [];
    var i:       i64           = 0;
    while i < g_ast_topdecls.len {
        let d = g_ast_topdecls[i];
        let dn = g_ast_nodes[d as i64];
        i += 1;
        if !api_in_target_pkg(dn.fileidx, sdirs_nul[..]) { continue; }
        sig.clear();
        var ek:     u8      = 0;
        var qn_sp:  AstSpan = AstSpan {};
        var doc_sp: AstSpan = AstSpan {};
        if dn.kind == NK_ALIASDECL {
            let al = g_ast_aliases[dn.a as i64];
            qn_sp = al.qname; doc_sp = al.doc; ek = API_KIND_ALIAS;
            sig.append("type "); sig.append(ast_str(qn_sp));
            sig.append(" = "); dump_type(sig, al.type_id);
            if al.where_expr != NO_ID {
                sig.append(" where "); dump_node(sig, al.where_expr, 0);
            }
        } else if dn.kind == NK_ENUMDECL {
            let en = g_ast_enums[dn.a as i64];
            if en.is_fails_res { continue; }
            qn_sp = en.qname; doc_sp = en.doc; ek = API_KIND_ENUM;
            if api_is_internal_name(ast_str(qn_sp)) { continue; }
            api_format_enum_sig(en, sig);
        } else if dn.kind == NK_STRUCTDECL {
            let st = g_ast_structs[dn.a as i64];
            if st.task_frame || st.closure_fn != NO_ID || st.deco_target != DT_NONE { continue; }
            qn_sp = st.qname; doc_sp = st.doc; ek = API_KIND_STRUCT;
            if api_is_internal_name(ast_str(qn_sp)) { continue; }
            api_format_struct_sig(st, sig);
        } else if dn.kind == NK_VARDECL && (dn.flags & NF_FLAG3) != 0 {
            let vdd = g_ast_vardecls[dn.b as i64];
            if vdd.names_len == 0 { continue; }
            qn_sp = ast_qname(dn.ns, g_ast_spans[vdd.names_off as i64]); doc_sp = vdd.doc; ek = API_KIND_GLOBAL;
            if api_is_internal_name(ast_str(qn_sp)) { continue; }
            sig.append(if (dn.flags & NF_FLAG2) != 0 { "const " } else if (dn.flags & NF_FLAG1) != 0 { "var " } else { "let " });
            sig.append(ast_str(qn_sp));
            if vdd.type_id != NO_ID { sig.append(": "); dump_type(sig, vdd.type_id); }
        } else if dn.kind == NK_FNDECL {
            let sf = g_ast_fns[dn.a as i64];
            if (sf.flags & FNF_NESTED) != 0 || (sf.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) != 0 { continue; }
            qn_sp = sf.qname; doc_sp = sf.doc; ek = API_KIND_FN;
            if api_is_internal_name(ast_str(qn_sp)) { continue; }
            api_format_fn_sig(sf, sig);
        } else { continue; }

        let qn = ast_str(qn_sp);
        let doc = ast_str(doc_sp);

        if !api_entry_kind_valid(ek) { continue; }
        if only_pfx.len > 0 && !sh_starts_with(qn, only_pfx[..]) { continue; }
        let no = buf.len; buf.append(qn);
        let so = buf.len; buf.append(sig[..]);
        let d_o = buf.len; buf.append(doc);
        entries.push(ApiEntry {
            kind:   ek,
            name_o: no, name_l: qn.len,
            sig_o:  so, sig_l: sig.len,
            doc_o:  d_o, doc_l: doc.len,
        });
    }

    // Deterministic insertion sort by (kind, qname)
    var si: i64 = 1;
    while si < entries.len {
        let cur = entries[si];
        var sj = si - 1;
        while sj >= 0 && api_entry_lt(buf[..], cur, entries[sj]) {
            entries[sj + 1] = entries[sj];
            sj -= 1;
        }
        entries[sj + 1] = cur;
        si += 1;
    }

    var rendered: u8[>..] = [];
    if as_json {
        rendered.append("{\"file\":");
        sh_append_json_quoted(rendered, entry_file[..]);
        rendered.append(",\"count\":");
        sh_append_i64(rendered, entries.len);
        rendered.append(",\"entries\":[");
        for ei in 0..entries.len {
            let e = entries[ei];
            if ei > 0 { rendered.push(','); }
            rendered.append("{\"kind\":");
            sh_append_json_quoted(rendered, api_kind_name(e.kind));
            rendered.append(",\"name\":");
            sh_append_json_quoted(rendered, buf[e.name_o..(e.name_o + e.name_l)]);
            rendered.append(",\"signature\":");
            sh_append_json_quoted(rendered, buf[e.sig_o..(e.sig_o + e.sig_l)]);
            if include_docs && e.doc_l > 0 {
                rendered.append(",\"doc\":");
                sh_append_json_quoted(rendered, buf[e.doc_o..(e.doc_o + e.doc_l)]);
            }
            rendered.push('}');
        }
        rendered.append("]}\n");
    } else {
        rendered.append("// Generated by `k api` — contract interface summary\n");
        for ei in 0..entries.len {
            let e = entries[ei];
            if include_docs && e.doc_l > 0 {
                let dtxt = buf[e.doc_o..(e.doc_o + e.doc_l)];
                var dp: i64 = 0;
                while dp < dtxt.len {
                    var de = sh_find_byte(dtxt, dp, '\n');
                    if de < 0 { de = dtxt.len; }
                    rendered.append("/// ");
                    rendered.append(dtxt[dp..de]);
                    rendered.push('\n');
                    dp = if de < dtxt.len { de + 1 } else { dtxt.len };
                }
            }
            rendered.append(buf[e.sig_o..(e.sig_o + e.sig_l)]);
            rendered.push('\n');
        }
    }

    if write_path.len > 0 {
        if !fs_write_making_dirs(write_path[..], rendered[..]) {
            var em: u8[>..] = "k api: failed to write "; em.append(write_path[..]); em.push('\n');
            write_stderr(em[..]);
            return 1;
        }
        var okm: u8[>..] = "wrote "; okm.append(write_path[..]); okm.push('\n');
        write_stdout(okm[..]);
        flush_stdout();
        return 0;
    }

    if check_path.len > 0 {
        var existing: u8[>..] = [];
        if !read_file(check_path[..], existing) {
            var em: u8[>..] = "k api --check: cannot read "; em.append(check_path[..]); em.push('\n');
            write_stderr(em[..]);
            return 1;
        }
        if sh_bytes_eq(existing[..], rendered[..]) {
            return 0;
        }
        var df: u8[>..] = "k api --check: API contract drift detected against ";
        df.append(check_path[..]); df.push('\n');
        api_emit_line_diff(existing[..], rendered[..], df);
        write_stderr(df[..]);
        return 1;
    }

    write_stdout(rendered[..]);
    flush_stdout();
    return 0;
}
