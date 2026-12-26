// Stage-1 self-hosted K toolchain entry point.
// Compiled by Stage-0 `k_bootstrap` during CMake build into `k_selfhost` and
// linked directly into the `k` executable, `k_lsp_test`, and `k_core_unit_test`.

import os;
import .strutil;
import .host_hooks;
import .progress;
import .lsp_io;
import .fsutil;
import .buildfile;
import .builtin;
import .artifact_cache;
import .cli_shader;
import .cli_help;
import .cli_completion;
import .cli_project;
import .cli_doc;
import .cli_doctor;
import .cli_test;
import .cli_update;
import .cli_diag;
import .diff;
import .format;
import .sha256;
import .lsp_rpc;
import .dap_helpers;
import .dap_map;
import .dap_io;
import .dap_host;
import .dap_decode;
import .dap_eval;
import .dap_session;
import .toolchain;
import .packages;
import .program_load;
import .build_driver;
import .cli_main;
import .native_tools;
import .natvis;
import .lsp_features;
import .build_flags;
import .stacks_report;
import .def_store;
import .cli_query;
import .cli_api;
import .cli_ide;
import .cli_fix;
import .cli_mcp;
import .verify_smt;
import .compiler.token;
import .compiler.lexer;
import .compiler.ast;
import .compiler.parser_core;
import .compiler.parser;
import .compiler.dump;
import .compiler.resolve;
import .compiler.builtins;
import .compiler.clone;
import .compiler.fails_lower;
import .compiler.async_lower;
import .compiler.program;
import .compiler.tc_state;
import .compiler.tc_types;
import .compiler.tc_scope;
import .compiler.tc_check;
import .compiler.opt;
import .compiler.bce_domain;
import .compiler.bce_terms;
import .compiler.bce;
import .compiler.cg_state;
import .compiler.cg_types;
import .compiler.cg_frames;
import .compiler.cg_values;
import .compiler.cg_body;
import .compiler.cg_emit;
import .compiler.mc_arm64;
import .compiler.mc_x64;
import .compiler.mc_isa;
import .compiler.mc_macho;
import .compiler.mc_elf;
import .compiler.mc_pe;
import .compiler.mc_lower;
import .compiler.lsp_builtins;
import .compiler.lsp_analysis;
import .compiler.lsp_meta;
import .compiler.lsp_finalize;
import .compiler.lsp_workspace;
import .compiler.lsp_queries;
import .compiler.lsp_server;

export fn klang_sh_bind_host(tbl: u64) {
    hh_bind(tbl);
}

export fn klang_sh_progress_step_begin(label: const u8[:], announce: i64) {
    klang_sh_host_progress_step_begin(label, announce);
}

export fn klang_sh_progress_step_end() {
    klang_sh_host_progress_step_end();
}

export fn klang_sh_progress_output(data: const u8[:]) {
    klang_sh_host_progress_output(data);
}

export fn klang_sh_progress_live() -> i64 {
    klang_sh_host_progress_live()
}

export fn klang_sh_progress_plain() {
    klang_sh_host_progress_plain();
}

export fn klang_sh_jit_add_dylib(path: const u8[:]) -> i64 {
    var err: u8[>..] = [];
    if fs_jit_add_dylib(path, err) { return 1; }
    klang_sh_host_set(err[..]);
    0
}

export fn klang_sh_edit_distance(a: const u8[:], b: const u8[:]) -> i64 {
    sh_edit_distance(a, b)
}

export fn klang_sh_parse_size(s: const u8[:]) -> i64 {
    let ok, val = sh_parse_size(s);
    if !ok { return 0; }
    klang_sh_host_set_u64(val);
    1
}

export fn klang_sh_parse_config_value(s: const u8[:]) -> i64 {
    let ok, val = sh_parse_config_value(s);
    if !ok { return 0; }
    klang_sh_host_set_u64(val);
    1
}

export fn klang_sh_help_text(topic: const u8[:],
                             ext_overview:     const u8[:],
                             ext_compile_opts: const u8[:],
                             ext_lsp_usage:    const u8[:],
                             ext_lsp_opts:     const u8[:],
                             ext_help_kv: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let ok = sh_build_help_text(out, topic, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
    if !ok { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_completion_script(shell: const u8[:],
                                     ext_overview:     const u8[:],
                                     ext_compile_opts: const u8[:],
                                     ext_lsp_usage:    const u8[:],
                                     ext_lsp_opts:     const u8[:],
                                     verbs_nl:         const u8[:],
                                     ext_help_kv: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let ok = sh_build_completion_script(out, shell, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, verbs_nl, ext_help_kv);
    if !ok { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_man_page(compiler_version: const u8[:],
                            ext_overview:     const u8[:],
                            ext_compile_opts: const u8[:],
                            ext_lsp_usage:    const u8[:],
                            ext_lsp_opts:     const u8[:],
                            verbs_nl:         const u8[:],
                            ext_help_kv: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_build_man_page(out, compiler_version, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, verbs_nl, ext_help_kv);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_is_skipped_dir(name: const u8[:]) -> i64 {
    if sh_is_skipped_project_dir(name) { return 1; }
    0
}

export fn klang_sh_is_valid_ident(name: const u8[:]) -> i64 {
    if sh_is_valid_k_ident(name) { return 1; }
    0
}

export fn klang_sh_sanitize_project_name(raw: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_sanitize_project_name(raw, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_scaffold_files(proj_name: const u8[:], is_lib: i64) -> i64 {
    var out: u8[>..] = [];
    sh_build_scaffold_files(out, proj_name, is_lib != 0);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_clean_doc_comment(raw: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_clean_doc_comment(raw, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_render_docs(format: const u8[:], symbol: const u8[:], packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let matched = sh_render_docs(out, format, symbol, packed);
    if matched < 0 { return -1; }
    klang_sh_host_set(out[..]);
    matched
}

export fn klang_sh_render_doctor(compiler_version: const u8[:], as_json: i64, packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let code = sh_render_doctor(out, compiler_version, as_json != 0, packed);
    klang_sh_host_set(out[..]);
    code
}

export fn klang_sh_build_test_overlay(src: const u8[:], fn_name: const u8[:], is_async: i64) -> i64 {
    var out: u8[>..] = [];
    sh_build_test_overlay(out, src, fn_name, is_async != 0);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_render_test_list(as_json: i64, packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_render_test_list(out, as_json != 0, packed);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_render_test_report(as_json: i64, packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_render_test_report(out, as_json != 0, packed);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_update_trim(s: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_update_trim(s, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_select_update_asset(platform: const u8[:], profile: const u8[:], version: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let ok = sh_select_update_asset(out, platform, profile, version);
    klang_sh_host_set(out[..]);
    if ok { return 1; }
    0
}

export fn klang_sh_extract_release_tag(json_text: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_extract_first_release_tag(json_text, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lookup_checksum(sums_text: const u8[:], asset_name: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_lookup_checksum_in_sums(sums_text, asset_name, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_render_update_status(as_json: i64, packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_render_update_status(out, as_json != 0, packed);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_render_diagnostics_json(packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_render_diagnostics_json(out, packed);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_line_changes(from: const u8[:], to: const u8[:], limit: i64) -> i64 {
    var out: u8[>..] = [];
    sh_line_changes(out, from, to, limit);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_format_width(s: const u8[:], col: i64) -> i64 {
    fmt_width_range(s, 0, s.len, col)
}

export fn klang_sh_format_end_col(s: const u8[:], col: i64) -> i64 {
    fmt_end_col(s, col)
}

export fn klang_sh_format_shift(text: const u8[:], delta: i64, comment: i64) -> i64 {
    var out: u8[>..] = [];
    let applied = fmt_shift(out, text, delta, comment != 0);
    klang_sh_host_set(out[..]);
    applied
}

export fn klang_sh_format_layout(src: const u8[:], toks: const i64[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_format_layout(out, src, toks, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_sha256(data: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_sha256_hex(data, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_sha256_init() -> i64 {
    sh_sha256_reset(sh_sha256_ctx);
    1
}

export fn klang_sh_sha256_update(data: const u8[:]) -> i64 {
    sh_sha256_add(sh_sha256_ctx, data);
    1
}

export fn klang_sh_sha256_finish() -> i64 {
    var out: u8[>..] = [];
    sh_sha256_finish(sh_sha256_ctx, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_path_of_uri(uri: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_path_of_uri(uri, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_uri_of_path(path: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_uri_of_path(path, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_protocol_col(line: const u8[:], bytecol: i64, utf8_mode: i64) -> i64 {
    sh_lsp_protocol_col(line, bytecol, utf8_mode != 0)
}

export fn klang_sh_lsp_byte_col(line: const u8[:], units: i64, utf8_mode: i64) -> i64 {
    sh_lsp_byte_col(line, units, utf8_mode != 0)
}

export fn klang_sh_lsp_name_length_at(text: const u8[:], offset: i64) -> i64 {
    sh_lsp_name_length_at(text, offset)
}

export fn klang_sh_dap_decode_base64(input: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_dap_decode_base64(input, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_dap_parse_hex_addr(raw: const u8[:]) -> i64 {
    let ok, val = sh_dap_parse_hex_addr(raw);
    if !ok { return 0; }
    klang_sh_host_set_u64(val);
    1
}

export fn klang_sh_dap_hex_addr(addr: u64) -> i64 {
    var out: u8[>..] = [];
    sh_dap_hex_addr(addr, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_dap_session_reset() -> i64 {
    dap_reset_session();
    1
}

export fn klang_sh_dap_handle_client_request(raw: const u8[:]) -> i64 {
    dap_handle_client_request(raw)
}

export fn klang_sh_dap_handle_backend_event(raw: const u8[:]) -> i64 {
    dap_handle_backend_event(raw);
    1
}

export fn klang_sh_tc_first_line(text: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_tc_first_line(text, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_tc_version_in(line: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_tc_version_in(line, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_tc_lower_no_exe(name: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_tc_lower_no_exe(name, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_tc_driver_kind(banner: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_tc_driver_kind_from_banner(banner, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_tc_tools_report(packed: const u8[:], json_mode: i64) -> i64 {
    var out: u8[>..] = [];
    sh_tc_tools_report(packed, json_mode != 0, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_cache_is_managed(name: const u8[:], prefix: const u8[:]) -> i64 {
    if sh_cache_is_managed_entry(name, prefix) { 1 } else { 0 }
}

export fn klang_sh_cache_stats_report(packed: const u8[:], json_mode: i64) -> i64 {
    var out: u8[>..] = [];
    sh_cache_stats_report(packed, json_mode != 0, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_cache_prune_report(home: const u8[:], budget: u64, before: u64, remaining: u64,
                                      reclaimed: u64, in_use: u64, json_mode: i64) -> i64 {
    var out: u8[>..] = [];
    sh_cache_prune_report(home, budget, before, remaining, reclaimed, in_use, json_mode != 0, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_cache_clean_all_report(home: const u8[:], before: u64, reclaimed: u64,
                                          after: u64, json_mode: i64) -> i64 {
    var out: u8[>..] = [];
    sh_cache_clean_all_report(home, before, reclaimed, after, json_mode != 0, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_pkg_parse_source(text: const u8[:], fromdir: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let rc = sh_pkg_parse_source(text, fromdir, out);
    klang_sh_host_set(out[..]);
    rc
}

export fn klang_sh_pkg_is_commit_hash(ref_s: const u8[:]) -> i64 {
    if sh_pkg_is_commit_hash(ref_s) { 1 } else { 0 }
}

export fn klang_sh_pkg_git_cache_key(url: const u8[:], ref_s: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_pkg_git_cache_key(url, ref_s, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_native_symbol_table(pkgname: const u8[:], names_nul: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_native_symbol_table(pkgname, names_nul, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_native_split_fragment(frag: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_native_split_fragment(frag, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_native_cmake_link_closure(builddir: const u8[:], target: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let ok = sh_native_cmake_link_closure(builddir, target, out);
    klang_sh_host_set(out[..]);
    if ok { 1 } else { 0 }
}

export fn klang_sh_native_read_deps(text: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_native_read_deps(text, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_native_make_deps(text: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_native_make_deps(text, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_native_msvc_deps(logfile: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_native_msvc_deps(logfile, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_buildcache_parse_headers(text: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_buildcache_parse_headers(text, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_buildcache_parse_link_inputs(records: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_buildcache_parse_link_inputs(records, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_natvis_emit(packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_natvis_emit(packed, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_capabilities(utf8_mode: i64, runtime_ver: const u8[:],
                                    experimental_raw: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_capabilities_json(utf8_mode != 0, runtime_ver, experimental_raw, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_doc_text(doc: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_doc_text(doc, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_folding_ranges(text: const u8[:], spans: const i64[:]) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_folding_ranges(text, spans, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_selection_ranges(text: const u8[:], packed: const i64[:], utf8_mode: i64) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_selection_ranges(text, packed, utf8_mode != 0, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_lsp_semantic_tokens(entries: const i64[:]) -> i64 {
    var out: u8[>..] = [];
    sh_lsp_semantic_tokens(entries, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_build_cflags(
    style:          const u8[:],
    name:           const u8[:],
    opt_level:      i64,
    flags_mask:     i64,
    is_apple_arm64: i64,
) -> i64 {
    var out: u8[>..] = [];
    sh_build_cflags(style, name, opt_level, flags_mask, is_apple_arm64, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_build_system_libs(style: const u8[:], wasi: i64, host_os: i64) -> i64 {
    var out: u8[>..] = [];
    sh_build_system_libs(style, wasi, host_os, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_build_compile_argv(packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_build_compile_argv(packed, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_build_link_shared_argv(packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_build_link_shared_argv(packed, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_build_link_argv(packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_build_link_argv(packed, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_stacks_report(packed: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_stacks_report(packed, out);
    klang_sh_host_set(out[..]);
    1
}

// Mode: 0=parse-only, 1=parse+dump, 2=parse+dump_docs, 3=parse+roles, 4=parse+dump\0trimmed_docs.
// Returns number of error/warning diagnostics recorded (g_ast_diags.len).
export fn klang_sh_frontend_parse(
    filename: const u8[:],
    src:      const u8[:],
    fileidx:  i64,
    mode:     i64,
) -> i64 {
    let record_roles = mode == 3;
    let ndiags = comp_parse_source(src, fileidx as i32, record_roles);
    var out: u8[>..] = [];
    if mode == 1 {
        if ndiags == 0 {
            comp_dump_ast(out);
        } else {
            comp_format_diags(filename, out);
        }
    } else if mode == 2 {
        if ndiags == 0 {
            comp_dump_docs(out);
        } else {
            comp_format_diags(filename, out);
        }
    } else if mode == 3 {
        var i: i64 = 0;
        while i < g_ast_roles.len {
            let r = g_ast_roles[i];
            sh_append_i64(out, r.off);
            out.push('\t');
            sh_append_i64(out, r.role);
            out.push('\n');
            i += 1;
        }
    } else if mode == 4 {
        if ndiags == 0 {
            comp_dump_ast(out);
            out.push(0);
            var raw_docs: u8[>..] = [];
            comp_dump_docs(raw_docs);
            let rd = raw_docs[..];
            var pos: i64 = 0;
            while pos < rd.len {
                var e = sh_find_byte(rd, pos, '\n');
                if e < 0 { e = rd.len; }
                var t = e;
                while t > pos && (rd[t - 1] == ' ' || rd[t - 1] == '\t' || rd[t - 1] == '\r') {
                    t -= 1;
                }
                if t > pos { out.append(rd[pos..t]); }
                out.push('\n');
                pos = e + 1;
            }
        } else {
            comp_format_diags(filename, out);
        }
    } else if ndiags > 0 {
        comp_format_diags(filename, out);
    }
    klang_sh_host_set(out[..]);
    ndiags
}

export fn klang_sh_format_glues(a: const u8[:], b: const u8[:]) -> i64 {
    if sh_format_glues(a, b) { return 1; }
    0
}

export fn klang_sh_format_check_raw_str(before: const u8[:], after: const u8[:]) -> i64 {
    if sh_format_check_raw_str(before, after) { return 1; }
    0
}

// Parses a NUL-delimited multi-file bundle `(filename\0src\0)*` and runs
// `comp_resolve_types()` if parsing produced no errors. Writes formatted
// diagnostics to `HostOut()` and returns diagnostic count.
export fn klang_sh_resolve_program(packed_files: const u8[:]) -> i64 {
    comp_begin_program();
    var fstarts: i64[>..] = [];
    var fends:   i64[>..] = [];
    var pos:     i64      = 0;
    var fidx:    i32      = 0;
    while pos < packed_files.len {
        let fn_end = sh_find_byte(packed_files, pos, 0);
        if fn_end < 0 { break; }
        let src_start = fn_end + 1;
        let src_end = sh_find_byte(packed_files, src_start, 0);
        if src_end < 0 { break; }
        fstarts.push(pos);
        fends.push(fn_end);
        let _ = comp_parse_file(packed_files[src_start..src_end], fidx, false);
        fidx += 1;
        pos = src_end + 1;
    }
    if g_ast_diags.len == 0 {
        let _ = comp_lower_fails_all();
    }
    if g_ast_diags.len == 0 {
        let _ = comp_lower_async_all();
    }
    if g_ast_diags.len == 0 {
        let _ = comp_resolve_types();
    }
    var out: u8[>..] = [];
    var i:   i64     = 0;
    while i < g_ast_diags.len {
        let d = g_ast_diags[i];
        let fi = d.fileidx as i64;
        if fi >= 0 && fi < fstarts.len {
            out.append(packed_files[fstarts[fi]..fends[fi]]);
        }
        out.push(':');
        sh_append_i64(out, d.line);
        out.append(if d.is_warn { ": warning: " } else { ": error: " });
        out.append(ast_str(d.msg));
        out.push('\n');
        i += 1;
    }
    klang_sh_host_set(out[..]);
    g_ast_diags.len
}

// Loads a root `.k` file + transitive imports from disk, lowers async fns,
// resolves types, and optionally typechecks (`run_tc != 0`) in pure K.
export fn klang_sh_load_program_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:]) -> i64 {
    let nd = comp_load_program_fs(root_path, stdlib_dirs_nul);
    var out: u8[>..] = [];
    if nd > 0 {
        comp_format_program_diags(out);
    } else {
        sh_append_i64(out, g_prog_files.len);
        out.push(' ');
        sh_append_i64(out, g_ast_fns.len);
        out.push(' ');
        sh_append_i64(out, g_ast_structs.len);
        out.push(' ');
        sh_append_i64(out, g_ast_enums.len);
        out.push(' ');
        sh_append_i64(out, g_ast_nodes.len);
        out.push(' ');
        sh_append_i64(out, g_ast_types.len);
    }
    klang_sh_host_set(out[..]);
    nd
}

export fn klang_sh_typecheck_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:]) -> i64 {
    var nd = comp_load_program_fs(root_path, stdlib_dirs_nul);
    if nd == 0 {
        nd = comp_typecheck_program();
    }
    var out: u8[>..] = [];
    if nd > 0 {
        comp_format_program_diags(out);
    } else {
        sh_append_i64(out, g_prog_files.len);
        out.push(' ');
        sh_append_i64(out, g_tc_specs.len);
        out.push(' ');
        sh_append_i64(out, g_tc_sinsts.len);
        out.push(' ');
        sh_append_i64(out, g_tc_einsts.len);
        out.push(' ');
        sh_append_i64(out, g_tc_vars.len);
    }
    klang_sh_host_set(out[..]);
    nd
}

export fn klang_sh_tc_warns_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:]) -> i64 {
    var nd = comp_load_program_fs(root_path, stdlib_dirs_nul);
    if nd == 0 {
        nd = comp_typecheck_program();
    }
    var out: u8[>..] = [];
    if nd > 0 {
        comp_format_program_diags(out);
    } else {
        comp_format_program_warnings(out);
    }
    klang_sh_host_set(out[..]);
    nd
}

export fn klang_sh_opt_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:], level: i64, debug: i64) -> i64 {
    var nd = comp_load_program_fs(root_path, stdlib_dirs_nul);
    if nd == 0 {
        nd = comp_typecheck_program();
    }
    var out: u8[>..] = [];
    if nd > 0 {
        comp_format_program_diags(out);
    } else {
        comp_optimize_program(level as i32, debug == 1);
        if debug == 2 { comp_dump_opt_specs(out); }
        else { comp_format_opt_stats(out); }
    }
    klang_sh_host_set(out[..]);
    nd
}

// mode: 0=stats, 1=verify annotations, 2=bce-lines, 3=stats+lines, 4=checkfree errors
export fn klang_sh_bce_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:], level: i64, mode: i64) -> i64 {
    var nd = comp_load_program_fs(root_path, stdlib_dirs_nul);
    if nd == 0 {
        nd = comp_typecheck_program();
    }
    var out: u8[>..] = [];
    if nd > 0 {
        comp_format_program_diags(out);
        klang_sh_host_set(out[..]);
        return nd;
    }
    comp_optimize_program(level as i32, false);
    comp_bce_program();
    if g_bce_cf_fails.len > 0 {
        comp_format_checkfree_errors(out);
        klang_sh_host_set(out[..]);
        return g_bce_cf_fails.len;
    }
    if mode == 1 {
        let fails = comp_bce_verify_annotations(out);
        klang_sh_host_set(out[..]);
        if fails > 0 { return -fails; }
        return 0;
    }
    if mode == 2 {
        comp_format_bce_lines(out);
    } else if mode == 3 {
        comp_format_bce_stats(out);
        comp_format_bce_lines(out);
    } else {
        comp_format_bce_stats(out);
    }
    klang_sh_host_set(out[..]);
    0
}

fn sh_cg_pack_section(out: u8[>..]&, data: const u8[:]) {
    var n = data.len as u64;
    var i: i64 = 0;
    while i < 8 {
        out.push((n & 0xFF) as u8);
        n = n >> 8;
        i += 1;
    }
    out.append(data);
}

// Pure-K end-to-end compiler pipeline (load -> tc -> opt -> bce -> C11 codegen).
// flags bits:
//   1 = norfcheck, 2 = library, 4 = sharedlibrary, 8 = noelide,
//   16 = checked_data_stacks (wasi), 32 = debuglines, 64 = no_bce, 128 = stacks_report
// Returns 0 on success (host buffer holds length-prefixed sections:
//   [flags_out(u64)][predefs][head][result][header][debugmap][natvis][stacks_report]),
// or >0 on diagnostic/codegen error (host buffer holds error message text).
export fn klang_sh_codegen_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:],
                              runtime_ext_text: const u8[:], level: i64, flags: i64,
                              maxstacks: i64, pointer_bytes: i64) -> i64 {
    var nd = comp_load_program_fs(root_path, stdlib_dirs_nul);
    if nd == 0 {
        nd = comp_typecheck_program();
    }
    var out: u8[>..] = [];
    if nd > 0 {
        comp_format_program_diags(out);
        klang_sh_host_set(out[..]);
        return nd;
    }
    let debug = (flags & 32) != 0;
    comp_optimize_program(level as i32, debug);
    if (flags & 64) == 0 {
        comp_bce_program();
        if g_bce_cf_fails.len > 0 {
            comp_format_checkfree_errors(out);
            klang_sh_host_set(out[..]);
            return g_bce_cf_fails.len;
        }
    }
    let opts = CgOptions {
        norfcheck:           (flags & 1) != 0,
        library:             (flags & 2) != 0,
        sharedlibrary:       (flags & 4) != 0,
        noelide:             (flags & 8) != 0,
        checked_data_stacks: (flags & 16) != 0,
        debuglines:          debug,
        maxstacks:           maxstacks,
        pointer_bytes:       if pointer_bytes > 0 { pointer_bytes } else { 8 },
    };
    let ok = comp_codegen_program(opts, runtime_ext_text);
    if !ok {
        klang_sh_host_set(g_cg_err[..]);
        return 1;
    }
    var fout: u64 = 0;
    if g_cg_usesthreads { fout = fout | 1; }
    if g_cg_usestasks { fout = fout | 2; }
    var i: i64 = 0;
    while i < 8 {
        out.push(((fout >> (i * 8)) & 0xFF) as u8);
        i += 1;
    }
    sh_cg_pack_section(out, g_cg_predefs[..]);
    sh_cg_pack_section(out, g_cg_head[..]);
    sh_cg_pack_section(out, g_cg_result[..]);
    sh_cg_pack_section(out, g_cg_header_out[..]);
    sh_cg_pack_section(out, g_cg_debugmap[..]);
    sh_cg_pack_section(out, g_cg_natvis[..]);
    var srep: u8[>..] = [];
    if (flags & 128) != 0 {
        cg_stack_report(CgStackConfig { maxstacks: maxstacks }, srep);
    }
    sh_cg_pack_section(out, srep[..]);
    klang_sh_host_set(out[..]);
    0
}

var g_sh_claims_only:         u8[>..] = [];
var g_sh_claims_out:          u8[>..] = [];
var g_sh_claims_rc:           i64     = 0;
var g_sh_mcfb_out:            u8[>..] = [];
var g_sh_verify_solver:       u8[>..] = [];
var g_sh_verify_timeout_ms:   i64     = 5000;
var g_sh_verify_freeze:       u8[>..] = [];
var g_sh_verify_check_freeze: u8[>..] = [];
var g_sh_verify_emit_repro:   u8[>..] = [];
var g_sh_verify_emit_bmc:     u8[>..] = [];
var g_sh_verify_sarif:        u8[>..] = [];
var g_sh_verify_cert:         u8[>..] = [];
var g_sh_verify_check_cert:   u8[>..] = [];
var g_sh_verify_emit_smt2:    u8[>..] = [];
var g_sh_verify_exe:          u8[>..] = [];
var g_sh_verify_no_cache:     bool    = false;
var g_sh_verify_replay:       bool    = false;
var g_sh_verify_no_mutant:    bool    = false;
var g_sh_verify_bmc:          bool    = false;
var g_sh_verify_cross_check:  bool    = false;
var g_sh_verify_stats:        bool    = false;
var g_sh_verify_profile:      bool    = false;
var g_sh_verify_unwind:       i64     = 16;
var g_sh_verify_out:          u8[>..] = [];
var g_sh_verify_rc:           i64     = 0;
var g_sh_query_subcmd:        u8[>..] = [];
var g_sh_query_target:        u8[>..] = [];
var g_sh_query_store:         u8[>..] = [];
var g_sh_query_out:           u8[>..] = [];
var g_sh_query_rc:            i64     = 0;
var g_sh_split_c:             i64     = 1;

// Unified pure-K compiler driver entrypoint used by default in live `k`.
// flags bits:
//   1=norfcheck, 2=library, 4=sharedlibrary, 8=noelide, 16=wasi(checked_data_stacks),
//   32=debuglines, 64=no_bce, 128=stacks_report, 256=nocgen, 512=has_overlay,
//   1024=want_specs, 2048=want_stats, 4096=want_bcelines, 8192=want_bcetest, 16384=want_header,
//   32768=want_parsed_stats
// Return codes:
//   0 = success (HostOut holds fout u64 + 14 length-prefixed sections)
//   1 = compile/checkfree/codegen error (HostOut holds 3 sections: [diags_packed][err_text][parsed_stats])
//   2 = bce-test annotation failure (HostOut holds 3 sections: [diags_packed][bcetest_msg][parsed_stats])
fn sh_compile_fs_into(root_path: const u8[:], stdlib_dirs_nul: const u8[:],
                      root_overlay: const u8[:], runtime_ext_text: const u8[:],
                      level:        i64, flags: i64, maxstacks: i64, pointer_bytes: i64,
                      stk_reserve: u64, stk_gap: u64, stk_budget: u64, out: u8[>..]&) -> i64 {
    let library = (flags & 2) != 0;
    let debug = (flags & 32) != 0;
    let no_bce = (flags & 64) != 0;
    let want_stacks = (flags & 128) != 0;
    let nocgen = (flags & 256) != 0;
    let has_overlay = (flags & 512) != 0;
    let want_specs = (flags & 1024) != 0;
    let want_stats = (flags & 2048) != 0;
    let want_bcelines = (flags & 4096) != 0;
    let want_bcetest = (flags & 8192) != 0;
    let want_header = (flags & 16384) != 0;
    let want_parsed_stats = (flags & 32768) != 0;
    let no_pack_cg = (flags & 65536) != 0;
    let keep_srcs = (flags & 131072) != 0;
    let native_be = (flags & 262144) != 0;
    let want_claims = (flags & 524288) != 0;
    let claims_json = (flags & 1048576) != 0;
    let claims_fail_on_ffi = (flags & 2097152) != 0;
    let no_restrict = (flags & 4194304) != 0;
    let want_mc_fb = (flags & 8388608) != 0;
    let mc_fb_json = (flags & 16777216) != 0;
    let want_verify = (flags & 33554432) != 0;
    let want_query = (flags & 67108864) != 0;

    var dpack:        u8[>..] = [];
    var err_txt:      u8[>..] = [];
    var parsed_stats: u8[>..] = [];

    if keep_srcs { g_prog_keep_srcs = true; }
    g_prog_input_hashes.clear();
    g_prog_hash_inputs = want_verify && !g_sh_verify_no_cache && !g_sh_verify_cross_check &&
                         (g_sh_verify_solver.len == 0 || sh_bytes_eq(g_sh_verify_solver[..], "builtin"));
    var nd = comp_load_program_fs_ov(root_path, stdlib_dirs_nul, root_overlay, has_overlay);
    g_prog_hash_inputs = false;
    if keep_srcs { g_prog_keep_srcs = false; }
    if nd == 0 {
        if want_parsed_stats {
            parsed_stats.append("parsed ok: ");
            sh_append_i64(parsed_stats, g_ast_topdecls.len);
            parsed_stats.append(" top-level declarations, ");
            sh_append_i64(parsed_stats, g_prog_files.len);
            parsed_stats.append(" file(s)\n");
        }
        nd = comp_typecheck_program(library, nocgen);
    }
    if nd > 0 {
        comp_pack_structured_diags(dpack);
        comp_format_program_diags(err_txt);
        sh_cg_pack_section(out, dpack[..]);
        sh_cg_pack_section(out, err_txt[..]);
        sh_cg_pack_section(out, parsed_stats[..]);
        return 1;
    }

    comp_optimize_program(level as i32, debug);

    var specs_out: u8[>..] = [];
    if want_specs {
        comp_dump_opt_specs(specs_out);
    }

    var stats_out: u8[>..] = [];
    if want_stats {
        stats_out.append(parsed_stats[..]);
        stats_out.append("typechecked ok: ");
        sh_append_i64(stats_out, g_tc_specs.len);
        stats_out.append(" specialization(s), ");
        sh_append_i64(stats_out, g_tc_sinsts.len);
        stats_out.append(" struct/");
        sh_append_i64(stats_out, g_tc_einsts.len);
        stats_out.append(" enum instance(s); optimized -O");
        sh_append_i64(stats_out, level);
        stats_out.append(": ");
        sh_append_i64(stats_out, g_opt_inlined);
        stats_out.append(" inlined, ");
        sh_append_i64(stats_out, g_opt_basecases);
        stats_out.append(" base case(s), ");
        sh_append_i64(stats_out, g_opt_folded);
        stats_out.append(" folded, ");
        sh_append_i64(stats_out, g_opt_propagated);
        stats_out.append(" propagated, ");
        sh_append_i64(stats_out, g_opt_tailloops);
        stats_out.append(" tail loop(s), ");
        sh_append_i64(stats_out, g_opt_reassociated);
        stats_out.append(" reassociated\n");
    }

    var bcelines_out: u8[>..] = [];
    var bcetest_out:  u8[>..] = [];
    g_sh_claims_out.clear();
    g_sh_claims_rc = 0;
    g_sh_verify_out.clear();
    g_sh_verify_rc = 0;
    g_sh_query_out.clear();
    g_sh_query_rc = 0;
    if want_query {
        g_sh_query_rc = cq_run_query(g_sh_query_subcmd[..], g_sh_query_target[..],
                                     g_sh_query_store[..], claims_json, g_sh_query_out);
    }
    if !no_bce && !want_query {
        g_bce_collect_claims = want_claims || want_verify;
        comp_bce_program();
        g_bce_collect_claims = false;
        vsmt_check_nowrap_fns(want_claims || want_verify);
        if g_bce_cf_fails.len > 0 {
            vsmt_discharge_bce_ensures_with_native(!want_verify);
        }
        if want_claims {
            g_sh_claims_rc = comp_format_claims(g_sh_claims_out, g_sh_claims_only[..], claims_json, claims_fail_on_ffi);
        }
        if want_verify {
            let vopts = VsmtOpts {
                timeout_ms:   g_sh_verify_timeout_ms,
                json_mode:    claims_json,
                no_cache:     g_sh_verify_no_cache,
                replay:       g_sh_verify_replay,
                no_mutant:    g_sh_verify_no_mutant,
                bmc_mode:     g_sh_verify_bmc,
                bmc_unwind:   g_sh_verify_unwind,
                cross_check:  g_sh_verify_cross_check,
                show_stats:   g_sh_verify_stats,
                show_profile: g_sh_verify_profile,
            };
            g_sh_verify_rc = comp_verify_smt(g_sh_verify_out, g_sh_claims_only[..],
                                             g_sh_verify_solver[..],
                                             g_sh_verify_freeze[..],
                                             g_sh_verify_check_freeze[..],
                                             g_sh_verify_emit_repro[..],
                                             g_sh_verify_emit_bmc[..],
                                             g_sh_verify_sarif[..],
                                             g_sh_verify_cert[..],
                                             g_sh_verify_exe[..],
                                             vopts);
        }
        if want_stats {
            comp_format_bce_stats(stats_out);
        }
        if g_bce_cf_fails.len > 0 && !want_claims && !want_verify {
            comp_pack_structured_diags(dpack);
            var cfi: i64 = 0;
            while cfi < g_bce_cf_fails.len {
                let f_c = g_bce_cf_fails[cfi];
                dpack.push('0');
                dpack.push(0);
                if f_c.fileidx >= 0 && f_c.fileidx < g_prog_files.len {
                    dpack.append(ast_str(g_prog_files[f_c.fileidx as i64].path));
                }
                dpack.push(0);
                sh_append_i64(dpack, f_c.line);
                dpack.push(0);
                sh_append_i64(dpack, f_c.col);
                dpack.push(0);
                sh_append_i64(dpack, 0);
                dpack.push(0);
                sh_append_i64(dpack, 0);
                dpack.push(0);
                dpack.append(ast_str(f_c.msg));
                dpack.push(0);
                dpack.push('0');
                dpack.push(0);
                dpack.push('0');
                dpack.push(0);
                cfi += 1;
            }
            comp_format_checkfree_errors(err_txt);
            sh_cg_pack_section(out, dpack[..]);
            sh_cg_pack_section(out, err_txt[..]);
            sh_cg_pack_section(out, parsed_stats[..]);
            return 1;
        }
    } else {
        // Warn when checkfree functions are unchecked under --no-bce (src/main.cpp:2042-2048).
        var fi_cf: i64 = 0;
        while fi_cf < g_ast_fns.len {
            let f_cf = g_ast_fns[fi_cf];
            if ((f_cf.flags & FNF_CHECKFREE) != 0 || f_cf.contracts_len > 0) && (f_cf.flags & FNF_NESTED) == 0 {
                let pfi = f_cf.fileidx as i64;
                let is_std = pfi >= 0 && pfi < g_prog_files.len &&
                             g_prog_files[pfi].pkg >= 0 && g_prog_files[pfi].pkg < g_prog_pkgs.len &&
                             g_prog_pkgs[g_prog_files[pfi].pkg as i64].is_stdlib;
                if !is_std {
                    g_ast_diags.push(AstDiag {
                        msg: ast_text_add(if f_cf.contracts_len > 0 {
                            "contracts (requires/ensures) are not statically verified under --no-bce"
                        } else if (f_cf.flags & FNF_ABORTFREE) != 0 {
                            "abortfree and checkfree are not verified under --no-bce"
                        } else {
                            "checkfree is not verified under --no-bce"
                        }),
                        fileidx: -1,
                        is_warn: true,
                    });
                    break;
                }
            }
            fi_cf += 1;
        }
    }
    if want_bcelines {
        comp_format_bce_lines(bcelines_out);
    }
    if want_bcetest {
        let fails = comp_bce_verify_annotations(bcetest_out);
        if fails > 0 {
            bcetest_out.append("bce-test: ");
            sh_append_i64(bcetest_out, fails);
            bcetest_out.append(" annotation failure(s)\n");
            comp_pack_structured_diags(dpack);
            sh_cg_pack_section(out, dpack[..]);
            sh_cg_pack_section(out, bcetest_out[..]);
            sh_cg_pack_section(out, parsed_stats[..]);
            return 2;
        }
        bcetest_out.append("bce-test: all annotations verified\n");
    }

    var fout:      u64     = 0;
    var srep:      u8[>..] = [];
    var used_pkgs: u8[>..] = [];
    var dbg_fns:   u8[>..] = [];
    let run_cg = !nocgen || want_stacks || want_mc_fb;
    g_sh_mcfb_out.clear();
    if run_cg && (native_be || want_mc_fb) {
        g_mc_bin_out.clear();
        g_mc_err.clear();
        g_mc_collect_fallbacks = want_mc_fb;
        let nok = comp_native_program(g_mc_target, fs_path_stem(root_path), g_mc_bin_out, g_mc_err);
        g_mc_collect_fallbacks = false;
        if want_mc_fb {
            comp_format_mc_fallbacks(g_sh_mcfb_out, mc_fb_json);
        }
        if !nok && !want_mc_fb {
            comp_pack_structured_diags(dpack);
            sh_cg_pack_section(out, dpack[..]);
            sh_cg_pack_section(out, g_mc_err[..]);
            sh_cg_pack_section(out, parsed_stats[..]);
            return 1;
        }
    } else if run_cg {
        // Reclaim dead frontend/typecheck/opt/bce scratch pools before codegen allocates C output
        g_toks.clear();
        tc_release_scratch();
        opt_release_scratch();
        bce_release_scratch();
        let _ = trim_memory();
        let opts = CgOptions {
            norfcheck:           (flags & 1) != 0,
            library:             library,
            sharedlibrary:       (flags & 4) != 0,
            want_header:         want_header,
            noelide:             (flags & 8) != 0,
            checked_data_stacks: (flags & 16) != 0,
            debuglines:          debug,
            maxstacks:           maxstacks,
            pointer_bytes:       if pointer_bytes > 0 { pointer_bytes } else { 8 },
            split_code:          no_pack_cg,
            norestrict:          no_restrict,
            split_c:             if cg_split_c_valid(g_sh_split_c) { g_sh_split_c } else { 1 },
        };
        let ok = comp_codegen_program(opts, runtime_ext_text);
        if !ok {
            comp_pack_structured_diags(dpack);
            sh_cg_pack_section(out, dpack[..]);
            sh_cg_pack_section(out, g_cg_err[..]);
            sh_cg_pack_section(out, parsed_stats[..]);
            return 1;
        }
        if g_cg_usesthreads { fout = fout | 1; }
        if g_cg_usestasks { fout = fout | 2; }
        if g_cg_e_dllibs.len > 0 { fout = fout | 4; }
        if want_stacks {
            cg_stack_report(CgStackConfig {
                reserve:   stk_reserve,
                gap:       stk_gap,
                budget:    stk_budget,
                maxstacks: maxstacks,
            }, srep);
        }
        // Pack non-dylib used extern package names (NUL-delimited; "" for root pkg 0).
        var uei: i64 = 0;
        while uei < g_cg_usedexterns.len {
            let sp_id = g_cg_usedexterns[uei];
            let sf = g_ast_fns[g_tc_specs[sp_id as i64].fn_id as i64];
            if sf.dylib.len == 0 && sf.fileidx >= 0 && sf.fileidx < g_prog_files.len {
                let pk_i = g_prog_files[sf.fileidx as i64].pkg as i64;
                if pk_i == 0 {
                    used_pkgs.push(0);
                } else if pk_i > 0 && pk_i < g_prog_pkgs.len {
                    used_pkgs.append(ast_str(g_prog_pkgs[pk_i].name));
                    used_pkgs.push(0);
                }
            }
            uei += 1;
        }
        if debug {
            var dfi: i64 = 0;
            while dfi < g_cg_dbg_fns.len {
                let dfn = g_cg_dbg_fns[dfi];
                dbg_fns.append(cg_str(dfn.cname));
                dbg_fns.push(0);
                dbg_fns.append(cg_str(dfn.kname));
                dbg_fns.push(0);
                dfi += 1;
            }
        }
    }

    comp_pack_structured_diags(dpack);
    var fi_o: i64 = 0;
    while fi_o < 8 {
        out.push(((fout >> (fi_o * 8)) & 0xFF) as u8);
        fi_o += 1;
    }
    if run_cg && !no_pack_cg {
        sh_cg_pack_section(out, g_cg_predefs[..]);
        sh_cg_pack_section(out, g_cg_head[..]);
        sh_cg_pack_section(out, g_cg_result[..]);
        sh_cg_pack_section(out, g_cg_header_out[..]);
        sh_cg_pack_section(out, g_cg_debugmap[..]);
        sh_cg_pack_section(out, g_cg_natvis[..]);
    } else if run_cg {
        // Direct in-process CLI path: skip copying large C output buffers into `out`;
        // reclaim cleared g_cg_code pages before caller assembles final C buffer.
        let _ = trim_memory();
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, g_cg_header_out[..]);
        sh_cg_pack_section(out, g_cg_debugmap[..]);
        sh_cg_pack_section(out, g_cg_natvis[..]);
    } else {
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
        sh_cg_pack_section(out, "");
    }
    sh_cg_pack_section(out, srep[..]);
    sh_cg_pack_section(out, used_pkgs[..]);
    sh_cg_pack_section(out, dbg_fns[..]);
    sh_cg_pack_section(out, specs_out[..]);
    sh_cg_pack_section(out, stats_out[..]);
    sh_cg_pack_section(out, bcelines_out[..]);
    sh_cg_pack_section(out, bcetest_out[..]);
    sh_cg_pack_section(out, dpack[..]);
    0
}

export fn klang_sh_compile_fs(root_path: const u8[:], stdlib_dirs_nul: const u8[:],
                              root_overlay: const u8[:], runtime_ext_text: const u8[:],
                              level:        i64, flags: i64, maxstacks: i64, pointer_bytes: i64,
                              stk_reserve: u64, stk_gap: u64, stk_budget: u64) -> i64 {
    var out: u8[>..] = [];
    let rc = sh_compile_fs_into(root_path, stdlib_dirs_nul, root_overlay, runtime_ext_text,
                                level, flags, maxstacks, pointer_bytes,
                                stk_reserve, stk_gap, stk_budget, out);
    klang_sh_host_set(out[..]);
    rc
}

// In-process pure-K frontend benchmark over NUL-delimited (filename\0src\0)* corpus.
// do_dump: 0=parse, 1=parse+dump, 2=parse+resolve.
export fn klang_sh_frontend_bench(packed_files: const u8[:], iters: i64, do_dump: i64) -> i64 {
    var total_toks:  u64 = 0;
    var total_nodes: u64 = 0;
    var total_bytes: u64 = 0;
    var first_diags: i64 = 0;
    var it:          i64 = 0;
    while it < iters {
        var pos: i64 = 0;
        while pos < packed_files.len {
            let fn_end = sh_find_byte(packed_files, pos, 0);
            if fn_end < 0 { break; }
            let src_start = fn_end + 1;
            let src_end = sh_find_byte(packed_files, src_start, 0);
            if src_end < 0 { break; }
            let src = packed_files[src_start..src_end];
            let nd = comp_parse_source(src, 0, false);
            if do_dump == 2 && nd == 0 {
                let _ = comp_lower_fails_all();
                let _ = comp_lower_async_all();
                let nd2 = comp_resolve_types();
                if it == 0 { first_diags += nd2; }
                total_bytes += g_ast_types.len as u64;
            } else {
                if it == 0 { first_diags += nd; }
                if do_dump == 1 && nd == 0 {
                    var out: u8[>..] = [];
                    comp_dump_ast(out);
                    total_bytes += out.len as u64;
                }
            }
            total_toks += g_toks.len as u64;
            total_nodes += g_ast_nodes.len as u64;
            pos = src_end + 1;
        }
        it += 1;
    }
    klang_sh_host_set_u64(total_toks + total_nodes + total_bytes);
    first_diags
}

export fn klang_sh_lsp_init(stdlib_nul: const u8[:], runtime_ver: const u8[:]) {
    lsp_ws_reset(stdlib_nul, runtime_ver);
}

export fn klang_sh_lsp_handle(raw_json: const u8[:], is_cancelled: i64) -> i64 {
    if lsp_handle_message(raw_json, is_cancelled != 0) { return 1; }
    return 0;
}

export fn klang_sh_lsp_next_due_ms() -> i64 {
    return lsp_ws_next_due_ms();
}

export fn klang_sh_lsp_analyze_due() -> i64 {
    if lsp_ws_analyze_due() { return 1; }
    return 0;
}

export fn klang_sh_lsp_was_shutdown() -> i64 {
    if g_lw_shutdown { return 1; }
    return 0;
}

fn sh_format_verify_buf(input: const u8[:], filename: const u8[:], verify_idempotent: bool,
                        out_txt: u8[>..]&, err_out: u8[>..]&) -> i64 {
    out_txt.clear();
    err_out.clear();
    var fi_env: u8[>..] = [];
    let has_fi = env("K_TEST_FAULT_INJECT", fi_env);
    if has_fi && sh_bytes_eq(fi_env[..], "format.layout") {
        err_out.append("injected layout error");
        return 2;
    }
    let stripped = prog_strip_bom(input);
    var norm_src: u8[>..] = [];
    for i in 0..stripped.len {
        if !(stripped[i] == '\r' && i + 1 < stripped.len && stripped[i + 1] == '\n') {
            norm_src.push(stripped[i]);
        }
    }
    let rc = lsp_format_source(norm_src[..], out_txt, err_out);
    if rc == 2 { return 2; }
    if rc == 0 {
        var i: i64 = 0;
        var any = false;
        while i < g_ast_diags.len {
            let d = g_ast_diags[i];
            if !d.is_warn {
                if any { err_out.push(0); }
                sh_render_diag_text(err_out, filename, norm_src[..],
                                    d.line, d.col, d.end_line, d.end_col,
                                    false, ast_str(d.msg));
                any = true;
            }
            i += 1;
        }
        if !any {
            err_out.append(filename);
            err_out.append(": error: parse failed");
        }
        return 0;
    }
    if verify_idempotent {
        var again:     u8[>..] = [];
        var again_err: u8[>..] = [];
        var arc = lsp_format_source(out_txt[..], again, again_err);
        if has_fi && sh_bytes_eq(fi_env[..], "format.idempotent_fail") { arc = 0; }
        if arc != 1 {
            err_out.clear();
            err_out.append("formatting the result again fails: ");
            if arc == 2 && again_err.len > 0 { err_out.append(again_err[..]); }
            else { err_out.append("it does not parse"); }
            return 2;
        }
        if has_fi && sh_bytes_eq(fi_env[..], "format.idempotent_diff") {
            again.append("\n ");
        }
        if !sh_bytes_eq(again[..], out_txt[..]) {
            var line: i64 = 1;
            var k:    i64 = 0;
            while k < out_txt.len && k < again.len && out_txt[k] == again[k] {
                if out_txt[k] == '\n' { line += 1; }
                k += 1;
            }
            err_out.clear();
            err_out.append("formatting the result again changes its line ");
            sh_append_i64(err_out, line);
            return 2;
        }
    }
    1
}

fn sh_format_report_err(name: const u8[:], rc: i64, err_buf: const u8[:], use_color: bool) {
    if rc == 0 {
        var pos: i64 = 0;
        while pos <= err_buf.len {
            var end = sh_find_byte(err_buf, pos, 0);
            if end < 0 { end = err_buf.len; }
            if end > pos { sh_print_diag(err_buf[pos..end], use_color); }
            if end == err_buf.len { break; }
            pos = end + 1;
        }
    } else {
        var msg: u8[>..] = "internal error formatting ";
        msg.append(name);
        msg.append(": ");
        msg.append(err_buf);
        msg.append("; file left unchanged\n");
        write_stderr(msg[..]);
    }
}

export fn klang_sh_format_verify(input: const u8[:], filename: const u8[:], verify_idempotent: i64) -> i64 {
    var out_txt: u8[>..] = [];
    var err_out: u8[>..] = [];
    let rc = sh_format_verify_buf(input, filename, verify_idempotent != 0, out_txt, err_out);
    if rc == 1 {
        klang_sh_host_set(out_txt[..]);
    } else {
        klang_sh_host_set(err_out[..]);
    }
    rc
}

export fn klang_sh_run_format(args_nul: const u8[:], use_color: i64) -> i64 {
    let col = use_color != 0;
    var check = false;
    var verify = false;
    var usestdin = false;
    var paths: u8[>..] = [];
    var pos:   i64     = 0;
    while pos < args_nul.len {
        let nul = sh_find_byte(args_nul, pos, 0);
        if nul < 0 { break; }
        let a = args_nul[pos..nul];
        pos = nul + 1;
        if sh_bytes_eq(a, "--check") {
            check = true;
        } else if sh_bytes_eq(a, "--verify") {
            verify = true;
        } else if sh_bytes_eq(a, "-") {
            usestdin = true;
        } else if a.len > 1 && a[0] == '-' {
            var err: u8[>..] = "k format takes --check, files and directories, or - for standard input, not ";
            err.append(a);
            err.push('\n');
            write_stderr(err[..]);
            return 2;
        } else {
            paths.append(a); paths.push(0);
        }
    }
    if usestdin && paths.len > 0 {
        write_stderr("k format -: standard input is the only input, with no files\n");
        return 2;
    }
    if check && verify {
        write_stderr("k format takes --check or --verify, not both\n");
        return 2;
    }
    if paths.len == 0 {
        var inp: u8[>..] = [];
        read_stdin(inp);
        var out_txt: u8[>..] = [];
        var err_out: u8[>..] = [];
        let rc = sh_format_verify_buf(inp[..], "<stdin>", verify, out_txt, err_out);
        if rc != 1 {
            sh_format_report_err("<stdin>", rc, err_out[..], col);
            return 2;
        }
        if verify { return 0; }
        if check {
            if sh_bytes_eq(out_txt[..], inp[..]) { return 0; }
            write_stdout("<stdin>\n");
            flush_stdout();
            return 1;
        }
        write_stdout(out_txt[..]);
        flush_stdout();
        return 0;
    }
    var code:  i64     = 0;
    var files: u8[>..] = [];
    var pp:    i64     = 0;
    while pp < paths.len {
        let nul = sh_find_byte(paths[..], pp, 0);
        if nul < 0 { break; }
        let p = paths[pp..nul];
        pp = nul + 1;
        let k = stat_kind(p, true);
        if k == 2 {
            if !fs_format_files_under(p, files) {
                var err: u8[>..] = "cannot read the directory ";
                err.append(p);
                err.push('\n');
                write_stderr(err[..]);
                code = 2;
            }
        } else if k != 0 {
            files.append(p); files.push(0);
        } else {
            var err: u8[>..] = "cannot open file: ";
            err.append(p);
            err.push('\n');
            write_stderr(err[..]);
            code = 2;
        }
    }
    var verified: i64 = 0;
    var skipped:  i64 = 0;
    var fp:       i64 = 0;
    while fp < files.len {
        let nul = sh_find_byte(files[..], fp, 0);
        if nul < 0 { break; }
        let f = files[fp..nul];
        fp = nul + 1;
        var inp: u8[>..] = [];
        if !read_file(f, inp) {
            var err: u8[>..] = "cannot read ";
            err.append(f);
            err.push('\n');
            write_stderr(err[..]);
            code = 2;
            continue;
        }
        var out_txt: u8[>..] = [];
        var err_out: u8[>..] = [];
        let rc = sh_format_verify_buf(inp[..], f, verify, out_txt, err_out);
        if rc != 1 {
            if verify && rc == 0 {
                var msg: u8[>..] = "skip ";
                msg.append(f);
                msg.append(": does not parse\n");
                write_stdout(msg[..]);
                skipped += 1;
                continue;
            }
            sh_format_report_err(f, rc, err_out[..], col);
            code = 2;
            continue;
        }
        if verify {
            verified += 1;
            continue;
        }
        if sh_bytes_eq(out_txt[..], inp[..]) { continue; }
        if check {
            write_stdout(f);
            write_stdout("\n");
            if code == 0 { code = 1; }
            continue;
        }
        if !fs_write_formatted(f, out_txt[..]) {
            var err: u8[>..] = "cannot write ";
            err.append(f);
            err.append("; file left unchanged\n");
            write_stderr(err[..]);
            code = 2;
        }
    }
    if verify {
        var msg: u8[>..] = "k format --verify: ";
        sh_append_i64(msg, verified);
        msg.append(" file(s) verified, ");
        sh_append_i64(msg, skipped);
        msg.append(" skipped\n");
        write_stdout(msg[..]);
    }
    flush_stdout();
    code
}

export fn klang_sh_format_file(src: const u8[:]) -> i64 {
    var out_txt: u8[>..] = [];
    var err_txt: u8[>..] = [];
    let rc = lsp_format_source(src, out_txt, err_txt);
    if rc == 1 {
        klang_sh_host_set(out_txt[..]);
        return 1;
    }
    if rc == 2 {
        klang_sh_host_set(err_txt[..]);
        return 2;
    }
    var dpack: u8[>..] = [];
    var i:     i64     = 0;
    while i < g_ast_diags.len {
        let d = g_ast_diags[i];
        if !d.is_warn {
            sh_append_i64(dpack, d.line); dpack.push(0);
            sh_append_i64(dpack, d.col); dpack.push(0);
            sh_append_i64(dpack, d.end_line); dpack.push(0);
            sh_append_i64(dpack, d.end_col); dpack.push(0);
            dpack.append(ast_str(d.msg)); dpack.push(0);
        }
        i += 1;
    }
    klang_sh_host_set(dpack[..]);
    return 0;
}

// Pure-K buildfile parser (`src/k/buildfile.k`). Returns 1 on ok (packed entries), 0 on error (packed diag).
export fn klang_sh_parse_buildfile(src: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_bf_parse_buf(src, out, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_load_cc_config(path: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let rc = sh_load_cc_config(path, out);
    klang_sh_host_set(out[..]);
    rc
}

export fn klang_sh_load_sidecar(sidecar_path: const u8[:], pkg_root: const u8[:], is_program: i64) -> i64 {
    var out: u8[>..] = [];
    let rc = sh_load_sidecar(sidecar_path, pkg_root, is_program != 0, out);
    klang_sh_host_set(out[..]);
    rc
}

export fn klang_sh_tc_msvc_version_in(banner: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    sh_tc_msvc_version_in(banner, out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_run_cache(args_nul: const u8[:], color: i64) -> i64 {
    sh_run_cache(args_nul, color != 0)
}

export fn klang_sh_run_update(exe: const u8[:], current: const u8[:], args_nul: const u8[:]) -> i64 {
    sh_run_update(exe, current, args_nul)
}

export fn klang_sh_publish_update(stage: const u8[:], dest: const u8[:]) -> i64 {
    var err: u8[>..] = [];
    if !sh_publish_update(stage, dest, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    1
}

export fn klang_sh_download_url(url: const u8[:], dest: const u8[:], is_api: i64, verbose: i64) -> i64 {
    var err: u8[>..] = [];
    if !sh_download_url_to_file(url, dest, is_api != 0, verbose != 0, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    1
}

export fn klang_sh_extract_archive(archive: const u8[:], dest: const u8[:], verbose: i64) -> i64 {
    var err: u8[>..] = [];
    if !sh_extract_release_archive(archive, dest, verbose != 0, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    1
}

export fn klang_sh_gen_runtime_header(exe: const u8[:]) -> i64 {
    var msg: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_gen_runtime_header(exe, msg, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(msg[..]);
    1
}

export fn klang_sh_takes_value(verb: const u8[:], arg: const u8[:]) -> i64 {
    if sh_takes_value(verb, arg) { 1 } else { 0 }
}

export fn klang_sh_stack_config_of(runtime_h: const u8[:], cdefines_nul: const u8[:], wasi: i64) -> i64 {
    var out: u8[>..] = [];
    sh_stack_config_of(runtime_h, cdefines_nul, wasi != 0, out);
    klang_sh_host_set(out[..]);
    1
}

fn sh_roundtrip_check_into(dumped: const u8[:], path: const u8[:], sdirs_nul: const u8[:], err: u8[>..]&) -> i64 {
    g_prog_keep_srcs = true;
    let nd = comp_load_program_fs_ov(path, sdirs_nul, dumped, true);
    g_prog_keep_srcs = false;
    if nd > 0 {
        err.append("the dump does not parse again:\n");
        comp_format_program_diags(err);
        return 1;
    }
    var redumped: u8[>..] = [];
    comp_dump_ast(redumped);
    if sh_bytes_eq(redumped[..], dumped) { return 0; }
    var pos:  i64 = 0;
    var line: i64 = 1;
    while pos < dumped.len && pos < redumped.len && dumped[pos] == redumped[pos] {
        if dumped[pos] == '\n' { line += 1; }
        pos += 1;
    }
    var ds: i64 = pos;
    while ds > 0 && dumped[ds - 1] != '\n' { ds -= 1; }
    var de = sh_find_byte(dumped, pos, '\n');
    if de < 0 { de = dumped.len; }
    var rs: i64 = if pos <= redumped.len { pos } else { redumped.len };
    while rs > 0 && redumped[rs - 1] != '\n' { rs -= 1; }
    var re = sh_find_byte(redumped[..], if pos <= redumped.len { pos } else { redumped.len }, '\n');
    if re < 0 { re = redumped.len; }
    err.append("the dump does not roundtrip: its line ");
    sh_append_i64(err, line);
    err.append(" reads\n    ");
    err.append(dumped[ds..de]);
    err.append("\nand dumps again as\n    ");
    err.append(redumped[rs..re]);
    1
}

export fn klang_sh_roundtrip_check(dumped: const u8[:], path: const u8[:], sdirs_nul: const u8[:]) -> i64 {
    var err: u8[>..] = [];
    let rc = sh_roundtrip_check_into(dumped, path, sdirs_nul, err);
    if rc != 0 { klang_sh_host_set(err[..]); }
    rc
}

export fn klang_sh_run_dap(self_exe: const u8[:], args_nul: const u8[:]) -> i64 {
    sh_run_dap(self_exe, args_nul)
}

export fn klang_sh_find_lldb_dap(override_path: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_dap_find_lldb_dap(override_path, out) { return 0; }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_run_lsp_loop(exe: const u8[:], stdlib_arg: const u8[:],
                                runtime_ver: const u8[:], extra_sdirs_nul: const u8[:]) -> i64 {
    sh_run_lsp_loop(exe, stdlib_arg, runtime_ver, extra_sdirs_nul)
}

export fn klang_sh_lsp_test_init(exe: const u8[:], stdlib_arg: const u8[:], runtime_ver: const u8[:]) -> i64 {
    g_lsp_capture_mode = true;
    g_lsp_captured_nul.clear();
    g_lsp_exe.clear(); g_lsp_exe.append(exe);
    g_lsp_extra_sdirs.clear();
    let _ = lsp_host_ext_call(10, exe, "", g_lsp_extra_sdirs);
    var sdirs_nul: u8[>..] = [];
    lsp_host_stdlib_dirs(stdlib_arg, sdirs_nul);
    lsp_ws_reset(sdirs_nul[..], runtime_ver);
    1
}

export fn klang_sh_lsp_test_take_sent() -> i64 {
    klang_sh_host_set(g_lsp_captured_nul[..]);
    g_lsp_captured_nul.clear();
    1
}

export fn klang_sh_run_toolchain(args_nul: const u8[:], color: i64) -> i64 {
    sh_run_toolchain(args_nul, color != 0)
}

export fn klang_sh_find_toolchain(request: const u8[:], refresh: i64, cache: i64) -> i64 {
    var out: u8[>..] = [];
    var why: u8[>..] = [];
    var err: u8[>..] = [];
    let rc = sh_tc_find_toolchain(request, refresh != 0, cache != 0, out, why, err);
    if rc > 0 { klang_sh_host_set(out[..]); }
    else if rc == 0 { klang_sh_host_set(why[..]); }
    else { klang_sh_host_set(err[..]); }
    rc
}

export fn klang_sh_find_tools_packed(ccrequest: const u8[:], refresh: i64) -> i64 {
    var packed: u8[>..] = [];
    var err:    u8[>..] = [];
    let rc = sh_tc_find_tools_packed(ccrequest, refresh != 0, packed, err);
    if rc < 0 { klang_sh_host_set(err[..]); return -1; }
    klang_sh_host_set(packed[..]);
    rc
}

export fn klang_sh_cmake_path() -> i64 {
    var out: u8[>..] = [];
    sh_tc_cmake_path(out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_ninja_path() -> i64 {
    var out: u8[>..] = [];
    sh_tc_ninja_path(out);
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_import_vcvars(refresh: i64, cache: i64) -> i64 {
    if sh_tc_import_vcvars(refresh != 0, cache != 0) { 1 } else { 0 }
}

export fn klang_sh_builtin_link_file(import_name: const u8[:], style: const u8[:], exedir: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_builtin_link_file(import_name, style, exedir, out, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_builtin_package_link_file(idx: i64, style: const u8[:], exedir: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_builtin_package_link_file(idx, style, exedir, out, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_absolute_link_file(rsp: const u8[:], pkgname: const u8[:], style: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_absolute_link_file(rsp, pkgname, style, out, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    1
}

export fn klang_sh_stdlib_dirs(stdlib_arg: const u8[:], exe: const u8[:], extra_nul: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    fs_stdlib_dirs(stdlib_arg, exe, extra_nul, out);
    klang_sh_host_set(out[..]);
    1
}

// Scans extern fn C symbol names and extern "lib" block library names via lexer.k.
// Packs: name1\0name2\0...\x01lib1\0lib2\0...
export fn klang_sh_extern_names(src: const u8[:]) -> i64 {
    var names_out: u8[>..] = [];
    var libs_out:  u8[>..] = [];
    sh_scan_extern_names_into(src, names_out, libs_out);
    var out: u8[>..] = [];
    out.append(names_out[..]);
    out.push(1);
    out.append(libs_out[..]);
    klang_sh_host_set(out[..]);
    return 1;
}

// Discovers zero-arg `test_*` functions for `k test`.
// Returns: -1 on parse error, 0 if `main` exists or no `test_*` found, else count with packed pairs.
export fn klang_sh_discover_tests(src: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let cnt = sh_discover_tests_into(src, out);
    if cnt > 0 { klang_sh_host_set(out[..]); }
    return cnt;
}

// Extracts structured doc items into `out` and returns item count (>=0), or -1 on parse error (`err`).
fn sh_extract_docs_into(filename: const u8[:], src: const u8[:], out: u8[>..]&, err: u8[>..]&) -> i64 {
    let nd = comp_parse_source(src, 0, false);
    if nd > 0 {
        comp_format_diags(filename, err);
        while err.len > 0 && err[err.len - 1] == '\n' { err.pop(); }
        return -1;
    }
    var sig:   u8[>..] = [];
    var doc:   u8[>..] = [];
    var m_buf: u8[>..] = [];
    var icnt:  i64     = 0;
    var i:     i64     = 0;
    while i < g_ast_topdecls.len {
        let d = g_ast_nodes[g_ast_topdecls[i] as i64];
        if d.kind == NK_FNDECL {
            let sf = g_ast_fns[d.a as i64];
            let nm = if (sf.flags & FNF_ASYNC_MAIN) != 0 { "main" } else { ast_str(sf.qname) };
            let leaf = if (sf.flags & FNF_ASYNC_MAIN) != 0 { "main" } else { ast_str(sf.name) };
            sig.clear();
            if (sf.flags & FNF_DEPRECATED) != 0 { sig.append("deprecated "); }
            if (sf.flags & FNF_EXPORT) != 0 { sig.append("export "); }
            if (sf.flags & FNF_EXTERN) != 0 { sig.append("extern "); }
            if (sf.flags & FNF_ABORTFREE) != 0 && (sf.flags & FNF_INHERIT_AF) == 0 { sig.append("abortfree "); }
            if (sf.flags & FNF_CHECKFREE) != 0 && (sf.flags & FNF_INHERIT_CF) == 0 { sig.append("checkfree "); }
            if (sf.flags & FNF_PURE) != 0 { sig.append("pure "); }
            if (sf.flags & FNF_SIMD) != 0 { sig.append("simd "); }
            if (sf.flags & FNF_INLINE) != 0 { sig.append("inline "); }
            if (sf.flags & FNF_REC) != 0 { sig.append("recursive "); }
            if (sf.flags & FNF_ASYNC) != 0 || sf.async_body != NO_ID { sig.append("async "); }
            sig.append(if (sf.flags & FNF_THREAD) != 0 { "thread_fn " } else { "fn " });
            sig.append(nm);
            dump_generics(sig, sf.generics_off, sf.generics_len);
            sig.push('(');
            var pi: u32 = 0;
            while pi < sf.params_len {
                if pi > 0 { sig.append(", "); }
                let pm = g_ast_params[(sf.params_off + pi) as i64];
                if pm.borrows { sig.append("borrow "); }
                if pm.is_var { sig.append("var "); }
                sig.append(ast_str(pm.name));
                if pm.type_id != NO_ID {
                    sig.append(": ");
                    dump_type(sig, pm.type_id);
                }
                pi += 1;
            }
            sig.push(')');
            let roff = if sf.async_body != NO_ID { sf.async_rets_off } else { sf.rets_off };
            let rlen = if sf.async_body != NO_ID { sf.async_rets_len } else { sf.rets_len };
            if if sf.async_body != NO_ID { rlen > 0 } else { (sf.flags & FNF_HAS_RETS) != 0 } {
                sig.append(" -> ");
                var ri: u32 = 0;
                while ri < rlen {
                    if ri > 0 { sig.append(", "); }
                    dump_type(sig, g_ast_type_ids[(roff + ri) as i64]);
                    ri += 1;
                }
            }
            doc.clear();
            sh_clean_doc_comment(ast_str(sf.doc), doc);
            out.append("fn"); out.push(0);
            out.append(nm); out.push(0);
            out.append(leaf); out.push(0);
            out.append(sig[..]); out.push(0);
            sh_append_i64(out, sf.line); out.push(0);
            out.append(doc[..]); out.push(0);
            out.push('0'); out.push(0);
            icnt += 1;
        } else if d.kind == NK_STRUCTDECL {
            let st = g_ast_structs[d.a as i64];
            let kind_s = if st.deco_target != DT_NONE { "decorator" } else { "struct" };
            let qn = ast_str(st.qname);
            sig.clear();
            sig.append(kind_s);
            sig.push(' ');
            sig.append(qn);
            dump_generics(sig, st.generics_off, st.generics_len);
            doc.clear();
            sh_clean_doc_comment(ast_str(st.doc), doc);
            var mcnt: i64 = 0;
            m_buf.clear();
            var fi: u32 = 0;
            while fi < st.fields_len {
                let fl = g_ast_fields[(st.fields_off + fi) as i64];
                if !fl.is_pad {
                    let fnm = ast_str(fl.name);
                    m_buf.append("field"); m_buf.push(0);
                    m_buf.append(qn); m_buf.push('.'); m_buf.append(fnm); m_buf.push(0);
                    m_buf.append(fnm);
                    if fl.type_id != NO_ID {
                        m_buf.append(": ");
                        dump_type(m_buf, fl.type_id);
                    }
                    m_buf.push(0);
                    var fdoc: u8[>..] = [];
                    sh_clean_doc_comment(ast_str(fl.doc), fdoc);
                    m_buf.append(fdoc[..]); m_buf.push(0);
                    mcnt += 1;
                }
                fi += 1;
            }
            out.append(kind_s); out.push(0);
            out.append(qn); out.push(0);
            out.append(ast_str(st.name)); out.push(0);
            out.append(sig[..]); out.push(0);
            sh_append_i64(out, st.line); out.push(0);
            out.append(doc[..]); out.push(0);
            sh_append_i64(out, mcnt); out.push(0);
            out.append(m_buf[..]);
            icnt += 1;
        } else if d.kind == NK_ENUMDECL {
            let en = g_ast_enums[d.a as i64];
            let qn = ast_str(en.qname);
            sig.clear();
            sig.append("enum ");
            sig.append(qn);
            dump_generics(sig, en.generics_off, en.generics_len);
            doc.clear();
            sh_clean_doc_comment(ast_str(en.doc), doc);
            var mcnt: i64 = 0;
            m_buf.clear();
            var vi: u32 = 0;
            while vi < en.vars_len {
                let vr = g_ast_variants[(en.vars_off + vi) as i64];
                let vnm = ast_str(vr.name);
                m_buf.append("variant"); m_buf.push(0);
                m_buf.append(qn); m_buf.push('.'); m_buf.append(vnm); m_buf.push(0);
                m_buf.append(vnm);
                if vr.fields_len > 0 {
                    m_buf.append(" { ");
                    var first_f = true;
                    var fi: u32 = 0;
                    while fi < vr.fields_len {
                        let fl = g_ast_fields[(vr.fields_off + fi) as i64];
                        if !fl.is_pad {
                            if !first_f { m_buf.append(", "); }
                            first_f = false;
                            m_buf.append(ast_str(fl.name));
                            if fl.type_id != NO_ID {
                                m_buf.append(": ");
                                dump_type(m_buf, fl.type_id);
                            }
                        }
                        fi += 1;
                    }
                    m_buf.append(" }");
                }
                m_buf.push(0);
                var vdoc: u8[>..] = [];
                sh_clean_doc_comment(ast_str(vr.doc), vdoc);
                m_buf.append(vdoc[..]); m_buf.push(0);
                mcnt += 1;
                vi += 1;
            }
            out.append("enum"); out.push(0);
            out.append(qn); out.push(0);
            out.append(ast_str(en.name)); out.push(0);
            out.append(sig[..]); out.push(0);
            sh_append_i64(out, en.line); out.push(0);
            out.append(doc[..]); out.push(0);
            sh_append_i64(out, mcnt); out.push(0);
            out.append(m_buf[..]);
            icnt += 1;
        } else if d.kind == NK_ALIASDECL {
            let al = g_ast_aliases[d.a as i64];
            let qn = ast_str(al.qname);
            sig.clear();
            sig.append("type ");
            sig.append(qn);
            if al.type_id != NO_ID {
                sig.append(" = ");
                dump_type(sig, al.type_id);
            }
            doc.clear();
            sh_clean_doc_comment(ast_str(al.doc), doc);
            out.append("type"); out.push(0);
            out.append(qn); out.push(0);
            out.append(ast_str(al.name)); out.push(0);
            out.append(sig[..]); out.push(0);
            sh_append_i64(out, al.line); out.push(0);
            out.append(doc[..]); out.push(0);
            out.push('0'); out.push(0);
            icnt += 1;
        } else if d.kind == NK_VARDECL && (d.flags & NF_FLAG3) != 0 {
            let vd = g_ast_vardecls[d.b as i64];
            if vd.names_len > 0 {
                let kind_s = if (d.flags & NF_FLAG2) != 0 { "const" } else if (d.flags & NF_FLAG1) != 0 { "var" } else { "let" };
                let leaf = ast_str(g_ast_spans[vd.names_off as i64]);
                var qn: u8[>..] = [];
                if d.ns.len > 0 {
                    qn.append(ast_str(d.ns));
                    qn.append("::");
                }
                qn.append(leaf);
                sig.clear();
                sig.append(kind_s);
                sig.push(' ');
                sig.append(qn[..]);
                if vd.type_id != NO_ID {
                    sig.append(": ");
                    dump_type(sig, vd.type_id);
                }
                doc.clear();
                sh_clean_doc_comment(ast_str(vd.doc), doc);
                out.append(kind_s); out.push(0);
                out.append(qn[..]); out.push(0);
                out.append(leaf); out.push(0);
                out.append(sig[..]); out.push(0);
                sh_append_i64(out, d.line); out.push(0);
                out.append(doc[..]); out.push(0);
                out.push('0'); out.push(0);
                icnt += 1;
            }
        }
        i += 1;
    }
    return icnt;
}

// Extracts structured doc items for `k doc`.
export fn klang_sh_extract_docs(filename: const u8[:], src: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let icnt = sh_extract_docs_into(filename, src, out, err);
    if icnt < 0 {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    return 1;
}

// Pure-K `k doc` subcommand (`src/cli_project.h`).
export fn klang_sh_run_doc(args_nul: const u8[:], use_color: i64) -> i64 {
    var fmt:     u8[>..] = "text";
    var symbol:  u8[>..] = [];
    var outpath: u8[>..] = [];
    var inputs:  u8[>..] = [];
    var pos:     i64     = 0;
    while pos < args_nul.len {
        let nul = sh_find_byte(args_nul, pos, 0);
        if nul < 0 { break; }
        let a = args_nul[pos..nul];
        pos = nul + 1;
        if sh_bytes_eq(a, "--format") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { fmt.clear(); fmt.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "--symbol") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { symbol.clear(); symbol.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if sh_bytes_eq(a, "-o") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 { outpath.clear(); outpath.append(args_nul[pos..n2]); pos = n2 + 1; }
        } else if a.len > 0 && a[0] == '-' {
            var err: u8[>..] = "k doc: unknown option ";
            err.append(a);
            err.append(" (see k help doc)\n");
            write_stderr(err[..]);
            return 1;
        } else {
            inputs.append(a); inputs.push(0);
        }
    }
    if !sh_bytes_eq(fmt[..], "text") && !sh_bytes_eq(fmt[..], "markdown") && !sh_bytes_eq(fmt[..], "json") {
        var err: u8[>..] = "k doc: --format takes text, markdown or json, not ";
        err.append(fmt[..]);
        err.push('\n');
        write_stderr(err[..]);
        return 1;
    }
    if inputs.len == 0 {
        inputs.push('.'); inputs.push(0);
    }
    var files: u8[>..] = [];
    var ip:    i64     = 0;
    while ip < inputs.len {
        let nul = sh_find_byte(inputs[..], ip, 0);
        if nul < 0 { break; }
        var err: u8[>..] = [];
        if !fs_collect_k_files(inputs[ip..nul], false, files, err) {
            var msg: u8[>..] = "k doc: ";
            msg.append(err[..]);
            msg.push('\n');
            write_stderr(msg[..]);
            return 1;
        }
        ip = nul + 1;
    }
    if files.len == 0 {
        write_stderr("k doc: no .k files found\n");
        return 1;
    }
    var fcnt: i64 = 0;
    var p0:   i64 = 0;
    while p0 < files.len {
        let nul = sh_find_byte(files[..], p0, 0);
        if nul < 0 { break; }
        fcnt += 1;
        p0 = nul + 1;
    }
    var packed: u8[>..] = [];
    sh_append_i64(packed, fcnt); packed.push(0);
    var fp: i64 = 0;
    while fp < files.len {
        let nul = sh_find_byte(files[..], fp, 0);
        if nul < 0 { break; }
        let f = files[fp..nul];
        fp = nul + 1;
        var src: u8[>..] = [];
        if !fs_read_source(f, src) {
            var err: u8[>..] = "cannot open file: ";
            err.append(f);
            sh_print_diag(err[..], use_color != 0);
            return 1;
        }
        var items: u8[>..] = [];
        var derr:  u8[>..] = [];
        let icnt = sh_extract_docs_into(f, src[..], items, derr);
        if icnt < 0 {
            sh_print_diag(derr[..], use_color != 0);
            return 1;
        }
        packed.append(f); packed.push(0);
        sh_append_i64(packed, icnt); packed.push(0);
        packed.append(items[..]);
    }
    var rendered: u8[>..] = [];
    let total_items = sh_render_docs(rendered, fmt[..], symbol[..], packed[..]);
    if symbol.len > 0 && total_items == 0 {
        var err: u8[>..] = "k doc: symbol '";
        err.append(symbol[..]);
        err.append("' not found\n");
        write_stderr(err[..]);
        return 1;
    }
    if outpath.len > 0 {
        if !fs_write_making_dirs(outpath[..], rendered[..]) {
            var err: u8[>..] = "k doc: cannot write ";
            err.append(outpath[..]);
            err.push('\n');
            write_stderr(err[..]);
            return 1;
        }
        var msg: u8[>..] = "wrote ";
        msg.append(outpath[..]);
        msg.append(" (");
        sh_append_i64(msg, rendered.len);
        msg.append(" bytes)\n");
        write_stdout(msg[..]);
        flush_stdout();
    } else {
        write_stdout(rendered[..]);
        flush_stdout();
    }
    0
}

export fn klang_sh_run_init_or_new(is_new: i64, args_nul: const u8[:]) -> i64 {
    return sh_run_init_or_new(is_new != 0, args_nul);
}

export fn klang_sh_run_test(exe: const u8[:], args_nul: const u8[:]) -> i64 {
    return sh_run_test(exe, args_nul);
}

export fn klang_sh_build_test_overlay_file(filename: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_build_test_overlay_file(filename, out) { return 0; }
    klang_sh_host_set(out[..]);
    return 1;
}

export fn klang_sh_doctor_parse_args(args_nul: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    if !sh_doctor_parse_args(args_nul, out) { return 0; }
    klang_sh_host_set(out[..]);
    return 1;
}

export fn klang_sh_run_doctor(probe_nul: const u8[:]) -> i64 {
    return sh_run_doctor(probe_nul);
}

export fn klang_sh_dump_shader(path: const u8[:], source_kind: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if !sh_dump_shader(path, source_kind, out, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    klang_sh_host_set(out[..]);
    return 1;
}

export fn klang_sh_shader_message_at(err: const u8[:], path: const u8[:]) -> i64 {
    var msg: u8[>..] = [];
    let ok, ln = sh_shader_message_at(err, path, msg);
    if !ok { return -1; }
    klang_sh_host_set(msg[..]);
    return ln;
}

// Fast lexer-only top-level import & extern-block dylib scanner for pure-K package graph loading.
// Packs imports: (path\0source\0rel('1'|'0')\0line\0col\0endline\0endcol\0)* then \x01 then (dylib\0)*
export fn klang_sh_scan_imports(src: const u8[:]) -> i64 {
    var imp_out: u8[>..] = [];
    var lib_out: u8[>..] = [];
    sh_scan_imports_into(src, imp_out, lib_out);
    var out: u8[>..] = [];
    out.append(imp_out[..]);
    out.push(1);
    out.append(lib_out[..]);
    klang_sh_host_set(out[..]);
    return 1;
}

// Pure-K `--tokens` dumper (`src/main.cpp:DumpTokens`). Returns 0 on success, 1 on lex error.
fn sh_dump_tokens_into(filename: const u8[:], src: const u8[:], out: u8[>..]&) -> i64 {
    lex_all(src);
    var i: i64 = 0;
    while i < g_toks.len {
        let tk = g_toks[i];
        if tk.kind == TK_EOF { break; }
        if tk.kind == TK_ERROR {
            let le = g_lex_errs[tk.aux as i64];
            out.clear();
            out.append(filename);
            out.push(':');
            sh_append_i64(out, le.line);
            out.append(": error: ");
            out.append(g_lex_strs[le.msg_off..(le.msg_off + le.msg_len)]);
            return 1;
        }
        out.append(tok_name(tk.kind));
        if tk.kind == TK_IDENT {
            out.push(' ');
            out.append(lex_tok_raw(src, tk));
        } else if tk.kind == TK_INTLIT {
            out.push(' ');
            sh_append_i64(out, g_lex_i64s[tk.aux as i64]);
            out.append(" (");
            out.append(lex_tok_raw(src, tk));
            out.push(')');
        } else if tk.kind == TK_FLTLIT {
            out.push(' ');
            format(out, g_lex_f64s[tk.aux as i64]);
        } else if tk.kind == TK_STRLIT {
            out.push(' ');
            dump_escape_str(out, lex_tok_str_val(src, tk), '"');
        }
        out.push('\n');
        i += 1;
    }
    0
}

export fn klang_sh_dump_tokens(filename: const u8[:], src: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    let rc = sh_dump_tokens_into(filename, src, out);
    klang_sh_host_set(out[..]);
    rc
}

fn sh_frontend_program_into(root_path: const u8[:], stdlib_dirs_nul: const u8[:],
                            root_overlay: const u8[:], has_overlay: bool,
                            mode: i64, out: u8[>..]&) -> i64 {
    var text_out:  u8[>..] = [];
    var stats_out: u8[>..] = [];
    var dpack:     u8[>..] = [];
    var err_txt:   u8[>..] = [];

    g_prog_keep_srcs = true;
    var nd = comp_load_program_fs_ov(root_path, stdlib_dirs_nul, root_overlay, has_overlay);
    g_prog_keep_srcs = false;
    if nd > 0 {
        comp_pack_structured_diags(dpack);
        comp_format_program_diags(err_txt);
        sh_cg_pack_section(out, dpack[..]);
        sh_cg_pack_section(out, err_txt[..]);
        sh_cg_pack_section(out, text_out[..]);
        return 1;
    }
    if mode == 2 {
        comp_dump_docs(text_out);
    } else {
        comp_dump_ast(text_out);
    }
    if mode == 3 {
        nd = comp_resolve_types();
        if nd > 0 {
            comp_pack_structured_diags(dpack);
            comp_format_program_diags(err_txt);
            sh_cg_pack_section(out, dpack[..]);
            sh_cg_pack_section(out, err_txt[..]);
            sh_cg_pack_section(out, text_out[..]);
            return 1;
        }
        stats_out.append("parsed ok: ");
        sh_append_i64(stats_out, g_ast_topdecls.len);
        stats_out.append(" top-level declarations, ");
        sh_append_i64(stats_out, g_prog_files.len);
        stats_out.append(" file(s)\n");
    }
    comp_pack_structured_diags(dpack);
    sh_cg_pack_section(out, text_out[..]);
    sh_cg_pack_section(out, stats_out[..]);
    sh_cg_pack_section(out, dpack[..]);
    0
}

export fn klang_sh_frontend_program(root_path: const u8[:], stdlib_dirs_nul: const u8[:],
                                    root_overlay: const u8[:], has_overlay: i64, mode: i64) -> i64 {
    var out: u8[>..] = [];
    let rc = sh_frontend_program_into(root_path, stdlib_dirs_nul, root_overlay, has_overlay != 0, mode, out);
    klang_sh_host_set(out[..]);
    rc
}

export fn klang_sh_dap_start_backend(path: const u8[:]) -> i64 {
    var err: u8[>..] = [];
    if !dap_io_start_backend(path, err) {
        klang_sh_host_set(err[..]);
        return 0;
    }
    1
}

export fn klang_sh_dap_stop() {
    dap_io_stop();
}

// Pure-K main entry point called by `src/k_main.c`.
// Returns 0..255 as normal exit code, or 256 (`K_HOST_RC_RUN_JIT`) to hand off to TinyCC on OS main thread.
export fn klang_sh_main(args_nul: const u8[:]) -> i64 {
    defer prog_shutdown();
    defer dap_io_shutdown();
    sh_cli_main(args_nul)
}
