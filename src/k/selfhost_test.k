// Native K unit test suite (`k test src/k/selfhost_test.k`) directly
// verifying the self-hosted Stage-1 K toolchain modules under `src/k/`.

import .strutil;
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
import .sha256;
import .lsp_rpc;
import .dap_helpers;
import .dap_map;
import .dap_host;
import .toolchain;
import .packages;
import .native_tools;
import .natvis;
import .lsp_features;
import .build_flags;
import .stacks_report;
import .format;
import .compiler.token;
import .compiler.lexer;
import .compiler.ast;
import .compiler.parser_core;
import .compiler.parser;
import .compiler.dump;
import .compiler.resolve;
import .compiler.builtins;
import .compiler.clone;
import .compiler.async_lower;
import .compiler.program;
import .compiler.tc_state;
import .compiler.tc_types;
import .compiler.tc_scope;
import .compiler.tc_check;

fn test_strutil_and_json_utf8() {
    assert(sh_bytes_eq("klang", "klang"));
    assert(!sh_bytes_eq("klang", "clang"));
    assert(sh_starts_with("build-release", "build-"));
    assert(sh_ends_with("foo_test.k", "_test.k"));
    assert(sh_find_sub("hello world", 0, "world") == 6);

    // Valid UTF-8 passes through; invalid lone surrogate bytes become \ufffd.
    var jq: u8[>..] = [];
    let bad: u8[3] = [0xED, 0xA0, 0x80];
    sh_append_json_quoted(jq, bad[..]);
    assert(sh_bytes_eq(jq[..], "\"\\ufffd\\ufffd\\ufffd\""));

    var jq2: u8[>..] = [];
    sh_append_json_quoted(jq2, "a\"b\\c\n\t");
    assert(sh_bytes_eq(jq2[..], "\"a\\\"b\\\\c\\n\\t\""));
}

fn test_cli_help_sizes_and_edit_distance() {
    assert(sh_edit_distance("updte", "update") == 1);
    assert(sh_edit_distance("doctr", "doctor") == 1);
    assert(sh_edit_distance("tset", "test") == 2);
    assert(sh_adjacent_swap("tset", "test"));
    assert(!sh_adjacent_swap("tset", "tree"));
    assert(!sh_adjacent_swap("tset", "tests"));
    assert(sh_edit_distance("format", "format") == 0);

    assert(sh_command_score("tset", "test") == 1);
    assert(sh_command_score("tset", "tree") == 2);
    assert(sh_command_score("etst", "test") == 1);
    assert(sh_command_score("tets", "test") == 1);
    assert(sh_command_score("abxy", "baxy") == 1);
    assert(sh_command_score("abxy", "baxz") > 1);
    assert(sh_command_score("", "") == 0);
    assert(sh_command_score("a", "b") == 1);
    assert(sh_command_score("test", "te") == 2);
    assert(sh_command_score("t", "test") > 2);
    assert(sh_command_score("testing", "test") > 2);

    let ok1, v1 = sh_parse_size("64K");
    assert(ok1 && v1 == 65536);
    let ok2, v2 = sh_parse_size("2G");
    assert(ok2 && v2 == 2147483648);
    let ok3, _ = sh_parse_size("bad");
    assert(!ok3);

    let ok4, v4 = sh_parse_config_value("((1ULL << 20))");
    assert(ok4 && v4 == 1048576);

    var help: u8[>..] = [];
    assert(sh_build_help_text(help, "", "", "", "", "", ""));
    assert(sh_contains(help[..], "usage: k <command>"));
    assert(sh_contains(help[..], "format"));
}

fn test_cli_completion_and_manpage() {
    var sh_out: u8[>..] = [];
    assert(sh_build_completion_script(sh_out, "bash", "", "", "", "", "run\nformat\n", ""));
    assert(sh_contains(sh_out[..], "complete -o filenames -F _k k"));

    var man: u8[>..] = [];
    sh_build_man_page(man, "v0.2.2", "", "", "", "", "run\nformat\n", "");
    assert(sh_starts_with(man[..], ".TH K 1 \"\" \"k v0.2.2\""));
    assert(sh_contains(man[..], ".SS format\n"));
}

fn test_cli_project_and_doc() {
    assert(sh_is_skipped_project_dir(".git"));
    assert(sh_is_skipped_project_dir("build-release"));
    assert(!sh_is_skipped_project_dir("src"));

    assert(sh_is_valid_k_ident("my_app_2"));
    assert(!sh_is_valid_k_ident("2fast"));
    assert(!sh_is_valid_k_ident("a-b"));

    var san: u8[>..] = [];
    sh_sanitize_project_name("123-demo.app", san);
    assert(sh_bytes_eq(san[..], "_123_demo_app"));

    var files: u8[>..] = [];
    sh_build_scaffold_files(files, "mylib", true);
    assert(sh_contains(files[..], "namespace mylib;"));

    var cleaned: u8[>..] = [];
    sh_clean_doc_comment("  // Line 1\r\n    // Line 2", cleaned);
    assert(sh_bytes_eq(cleaned[..], "// Line 1\n// Line 2"));
}

fn test_child_argv_sentinel() {
    let trim = if fs_is_win() { 1 } else { 0 };
    assert(fs_child_argv_len("") == 0);
    assert(fs_child_argv_len("a") == 1);
    assert(fs_child_argv_len("a\0") == 2);
    assert(fs_child_argv_len("a\0\0") == 3 - trim);
    assert(fs_child_argv_len("a\0\0\0") == 4 - trim);
    assert(fs_child_argv_len("a\0\0b\0") == 5);
    assert(fs_child_argv_len("a\0\0b\0\0") == 6 - trim);
}

fn test_cli_doctor_test_and_update() {
    var doc_pack: u8[>..] = [];
    doc_pack.append("2");
    doc_pack.push(0);
    doc_pack.append("compiler"); doc_pack.push(0);
    doc_pack.append("ok"); doc_pack.push(0);
    doc_pack.append("k v0.2.2"); doc_pack.push(0);
    doc_pack.push(0);
    doc_pack.append("wasi"); doc_pack.push(0);
    doc_pack.append("warn"); doc_pack.push(0);
    doc_pack.append("missing"); doc_pack.push(0);
    doc_pack.append("set WASI_SDK_PATH"); doc_pack.push(0);

    var dr: u8[>..] = [];
    let rc = sh_render_doctor(dr, "v0.2.2", true, doc_pack[..]);
    assert(rc == 0);
    assert(sh_contains(dr[..], "\"ok\":true"));
    assert(sh_contains(dr[..], "\"warnings\":1"));

    var ov: u8[>..] = [];
    sh_build_test_overlay(ov, "fn test_ok() {}", "test_ok", false);
    assert(sh_contains(ov[..], "fn ::main() { test_ok(); }\n"));

    var asset_buf: u8[>..] = [];
    assert(sh_select_update_asset(asset_buf, "macos-arm64", "default", "v0.2.2"));
    assert(sh_starts_with(asset_buf[..], "klang-v0.2.2-macos-arm64.tar.gz"));

    var tag: u8[>..] = [];
    assert(sh_extract_first_release_tag("[{\"draft\":true,\"tag_name\":\"v9\"},{\"draft\":false,\"tag_name\":\"v0.2.2\"}]", tag));
    assert(sh_bytes_eq(tag[..], "v0.2.2"));

    var sha_found: u8[>..] = [];
    let sums = "# comment\nABCDEF01  *klang-v0.2.2-macos-arm64.tar.gz\n";
    assert(sh_lookup_checksum_in_sums(sums, "klang-v0.2.2-macos-arm64.tar.gz", sha_found));
    assert(sh_bytes_eq(sha_found[..], "abcdef01"));
}

fn test_sha256_vectors() {
    // NIST FIPS 180-4 test vectors.
    var h_empty: u8[>..] = [];
    sh_sha256_hex("", h_empty);
    assert(sh_bytes_eq(h_empty[..], "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));

    var h_abc: u8[>..] = [];
    sh_sha256_hex("abc", h_abc);
    assert(sh_bytes_eq(h_abc[..], "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"));

    // Streaming equivalence across chunk boundaries.
    var st = ShSha256State {};
    sh_sha256_add(st, "abcdbcdecdefdefgefghfghighij");
    sh_sha256_add(st, "hijkijkljklmklmnlmnomnopnopq");
    var h_stream: u8[>..] = [];
    sh_sha256_finish(st, h_stream);
    assert(sh_bytes_eq(h_stream[..], "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"));
}

fn test_lsp_rpc_and_dap_helpers() {
    var path: u8[>..] = [];
    sh_lsp_path_of_uri("file:///c%3A/dir/hello%20world.k", path);
    assert(sh_bytes_eq(path[..], "c:/dir/hello world.k"));

    var uri: u8[>..] = [];
    sh_lsp_uri_of_path("C:\\dir\\a b.k", uri);
    assert(sh_bytes_eq(uri[..], "file:///c%3A/dir/a%20b.k"));

    // 4-byte UTF-8 emoji counts as 2 UTF-16 code units.
    let emoji: u8[5] = ['a', 0xF0, 0x9F, 0x98, 0x80];
    assert(sh_lsp_protocol_col(emoji[..], 5, false) == 3);
    assert(sh_lsp_byte_col(emoji[..], 3, false) == 5);
    assert(sh_lsp_name_length_at("::foo::bar + 1", 0) == 10);

    var b64: u8[>..] = [];
    assert(sh_dap_decode_base64("S0xhbmc=", b64));
    assert(sh_bytes_eq(b64[..], "KLang"));

    let hok, addr = sh_dap_parse_hex_addr("  0x1a2b ");
    assert(hok && addr == 0x1a2b);
    var hstr: u8[>..] = [];
    sh_dap_hex_addr(0x1a2b, hstr);
    assert(sh_bytes_eq(hstr[..], "0x1a2b"));
}

fn test_myers_line_diff() {
    var diff_out: u8[>..] = [];
    sh_line_changes(diff_out, "a\nb\nc\n", "a\nB\nc\n", 2000);
    var cur = ShCursor { pos: 0 };
    assert(sh_cur_i64(diff_out[..], cur) == 1);
    assert(sh_cur_i64(diff_out[..], cur) == 2);
    assert(sh_cur_i64(diff_out[..], cur) == 4);
    assert(sh_cur_i64(diff_out[..], cur) == 2);
    assert(sh_bytes_eq(diff_out[cur.pos..(cur.pos + 2)], "B\n"));
}

fn test_dap_map_and_float_format() {
    var f1: u8[>..] = [];
    dap_fmt_f64_g(f1, -42.0);
    assert(sh_bytes_eq(f1[..], "-42"));

    var f2: u8[>..] = [];
    dap_fmt_f64_g(f2, 3.5);
    assert(sh_bytes_eq(f2[..], "3.5"));

    let sample = "{\"version\":1,\"pointer_bytes\":8,\"types\":{\"i32\":{\"kname\":\"i32\",\"kind\":\"int\",\"bits\":32,\"signed\":true,\"size\":4}},\"functions\":{\"k_main\":{\"kname\":\"main\",\"file\":\"a.k\",\"line\":1,\"end\":5,\"locals\":[{\"kname\":\"x\",\"cname\":\"v_x\",\"type\":\"i32\",\"decl_line\":2,\"end_line\":4}]}},\"globals\":[]}";
    assert(dap_map_load_text(sample));
    assert(g_dap_map_loaded);
    assert(g_dap_pointer_bytes == 8);
    assert(dap_map_find_type("i32") >= 0);
    assert(dap_map_find_fn("k_main") >= 0);
    assert(dap_map_find_fn("missing") < 0);
    dap_map_clear();
}

fn test_toolchain_and_cache() {
    var fl: u8[>..] = [];
    sh_tc_first_line("\nApple clang version 16.0.0  \r\nTarget: arm64", fl);
    assert(sh_bytes_eq(fl[..], "Apple clang version 16.0.0"));

    var ver: u8[>..] = [];
    sh_tc_version_in(fl[..], ver);
    assert(sh_bytes_eq(ver[..], "16.0.0"));

    var low: u8[>..] = [];
    sh_tc_lower_no_exe("Clang-CL.EXE", low);
    assert(sh_bytes_eq(low[..], "clang-cl"));

    var dk: u8[>..] = [];
    sh_tc_driver_kind_from_banner("Apple clang version 16.0.0", dk);
    assert(sh_bytes_eq(dk[..], "clang"));
    var dk2: u8[>..] = [];
    sh_tc_driver_kind_from_banner("gcc (Ubuntu 13.2.0) 13.2.0", dk2);
    assert(sh_bytes_eq(dk2[..], "gcc"));

    assert(sh_cache_is_managed_entry(
        "k_runtime-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
        "k_runtime-",
    ));
    assert(!sh_cache_is_managed_entry("k_runtime-short", "k_runtime-"));

    var pr: u8[>..] = [];
    sh_cache_prune_report("/tmp/k", 1024, 2048, 512, 1536, 0, false, pr);
    assert(sh_contains(pr[..], "reclaimed 1536 bytes"));
    assert(sh_contains(pr[..], "budget 1024 bytes met\n"));
    var cl: u8[>..] = [];
    sh_cache_clean_all_report("/tmp/k", 2048, 2048, 0, true, cl);
    assert(sh_contains(cl[..], "\"reclaimed_bytes\":2048"));
}

fn test_packages_and_native_tools() {
    assert(sh_pkg_is_commit_hash("0123456789abcdef0123456789abcdef01234567"));
    assert(!sh_pkg_is_commit_hash("v1.0.0"));

    var parsed: u8[>..] = [];
    assert(sh_pkg_parse_source("github.com/kense-labs/demo@v1.2.3", "/work", parsed) == 2);
    var cur = ShCursor {};
    let u0, u1 = sh_cur_str(parsed[..], cur);
    assert(sh_bytes_eq(parsed[u0..u1], "https://github.com/kense-labs/demo"));
    let r0, r1 = sh_cur_str(parsed[..], cur);
    assert(sh_bytes_eq(parsed[r0..r1], "v1.2.3"));

    var gkey: u8[>..] = [];
    sh_pkg_git_cache_key("https://github.com/kense-labs/demo.git", "v1.2.3", gkey);
    assert(sh_bytes_eq(gkey[..], "github.com/kense-labs/demo/v1.2.3"));

    var sym: u8[>..] = [];
    sh_native_symbol_table("mathx", "add\0sub\0", sym);
    assert(sh_contains(sym[..], "const k_symbol *k_symbols(void)"));
    assert(sh_contains(sym[..], "\"add\""));
    assert(sh_contains(sym[..], "\"sub\""));

    var tok: u8[>..] = [];
    sh_native_split_fragment("-L\"/my dir\" -lfoo", tok);
    assert(sh_bytes_eq(tok[..], "-L/my dir\0-lfoo\0"));

    var deps: u8[>..] = [];
    assert(sh_native_make_deps("a.o: src/a.c \\\n  inc/b.h\n", deps));
    assert(sh_bytes_eq(deps[..], "src/a.c\0inc/b.h\0"));

    // Windows Clang `-MD -MF`: drive-letter colons, backslashes, escaped spaces, CRLF continuations.
    var wdeps: u8[>..] = [];
    assert(sh_native_make_deps(
        "D:\\tmp\\header.o: D:\\tmp\\header.c \\\r\n  C:\\Program\\ Files\\ (x86)\\stdint.h \\\r\n  D:\\tmp\\include\\value.h\r\n",
        wdeps));
    assert(sh_bytes_eq(wdeps[..],
        "D:\\tmp\\header.c\0C:\\Program Files (x86)\\stdint.h\0D:\\tmp\\include\\value.h\0"));

    var fdeps: u8[>..] = [];
    assert(sh_native_make_deps("C:/build/a.o: C:/src/a.c C:/inc/b.h\n", fdeps));
    assert(sh_bytes_eq(fdeps[..], "C:/src/a.c\0C:/inc/b.h\0"));

    var edeps: u8[>..] = [];
    assert(sh_native_make_deps("a\\:b.o: dir\\\\ file.h dir\\\\\\ space.h\n", edeps));
    assert(sh_bytes_eq(edeps[..], "dir\\\0file.h\0dir\\ space.h\0"));

    var bad_deps: u8[>..] = [];
    assert(!sh_native_make_deps("a.o: b.c\\", bad_deps));

    var hdrs: u8[>..] = [];
    assert(sh_buildcache_parse_headers("k: a.h b.h\n", hdrs));
    assert(sh_bytes_eq(hdrs[..], "a.h\0b.h\0"));
}

fn test_natvis_and_lsp_features() {
    var nv_in: u8[>..] = [];
    nv_in.append("S"); nv_in.push(0);
    nv_in.append("k_slice_u8"); nv_in.push(0);
    nv_in.append("1"); nv_in.push(0);
    nv_in.append("1"); nv_in.push(0);
    var nv_out: u8[>..] = [];
    sh_natvis_emit(nv_in[..], nv_out);
    assert(sh_contains(nv_out[..], "<AutoVisualizer"));
    assert(sh_contains(nv_out[..], "k_slice_u8"));
    assert(sh_contains(nv_out[..], "<StringView>data,[len]s8</StringView>"));
    assert(sh_contains(nv_out[..], "</AutoVisualizer>"));

    var caps: u8[>..] = [];
    sh_lsp_capabilities_json(true, "rt-1", "", caps);
    assert(sh_contains(caps[..], "\"positionEncoding\":\"utf-8\""));
    assert(sh_contains(caps[..], "\"foldingRangeProvider\":true"));

    var doc: u8[>..] = [];
    sh_lsp_doc_text("  // Hello\r\n  //   World", doc);
    assert(sh_bytes_eq(doc[..], "Hello\n  World"));

    let fold_spans: i64[2] = [0, 22];
    var fold_out: u8[>..] = [];
    sh_lsp_folding_ranges("fn a() {\n    return;\n}\n", fold_spans[..], fold_out);
    assert(sh_contains(fold_out[..], "\"startLine\":0,\"endLine\":2,\"kind\":\"region\""));

    let sem_entries: i64[10] = [0, 3, 2, 1, 0, 0, 8, 4, 2, 1];
    var sem_out: u8[>..] = [];
    sh_lsp_semantic_tokens(sem_entries[..], sem_out);
    assert(sh_bytes_eq(sem_out[..], "{\"data\":[0,3,2,1,0,0,5,4,2,1]}"));
}

fn test_build_flags_and_stacks_report() {
    var cf_msvc: u8[>..] = [];
    sh_build_cflags("msvc", "cl", 3, 2, 0, cf_msvc);
    assert(sh_bytes_eq(cf_msvc[..], "/nologo\0/O2\0/Oi\0/Ot\0/GL\0"));

    var cf_apple: u8[>..] = [];
    sh_build_cflags("cc", "clang", 2, 10, 1, cf_apple);
    assert(sh_bytes_eq(cf_apple[..], "-O2\0-flto=thin\0-mcpu=native\0"));

    var libs_linux: u8[>..] = [];
    sh_build_system_libs("cc", 0, 1, libs_linux);
    assert(sh_bytes_eq(libs_linux[..], "-lm\0-pthread\0-ldl\0"));

    var libs_wasi: u8[>..] = [];
    sh_build_system_libs("cc", 1, 0, libs_wasi);
    assert(sh_bytes_eq(libs_wasi[..], "-lm\0"));

    var sz: u8[>..] = [];
    sh_stacks_fmt_size(1048576, sz);
    assert(sh_bytes_eq(sz[..], "1 MB"));

    var st_in: u8[>..] = [];
    st_in.append("1048576"); st_in.push(0); // reserve = 1 MB
    st_in.append("1048576"); st_in.push(0); // gap = 1 MB
    st_in.append("104857600"); st_in.push(0); // budget = 100 MB -> 50 regions
    st_in.append("64"); st_in.push(0);      // maxstacks
    st_in.append("0"); st_in.push(0);       // checked_data_stacks
    st_in.append("2"); st_in.push(0);       // main_stacks
    st_in.append("1"); st_in.push(0);       // globalregions
    st_in.append("1"); st_in.push(0);       // 1 worker
    st_in.append("bg"); st_in.push(0);
    st_in.append("3"); st_in.push(0);
    st_in.append("1"); st_in.push(0);
    st_in.append("2"); st_in.push(0);       // 2 fns (unsorted)
    st_in.append("alpha"); st_in.push(0);
    st_in.append("1"); st_in.push(0);
    st_in.append("1"); st_in.push(0);
    st_in.append("beta"); st_in.push(0);
    st_in.append("2"); st_in.push(0);
    st_in.append("3"); st_in.push(0);
    st_in.append("1"); st_in.push(0);       // globals_own
    st_in.append("2"); st_in.push(0);       // globals_need

    var st_out: u8[>..] = [];
    sh_stacks_report(st_in[..], st_out);
    assert(sh_contains(st_out[..], "1 MB reserved per stack, 1 MB guard gap, 100 MB budget: 50 regions, K_MAX_STACKS 64\n"));
    assert(sh_contains(st_out[..], "main program: 2 data stacks + 1 global stacks = 3 regions\n"));
    assert(sh_contains(st_out[..], "worker `bg`: 3 data stacks + 1 argument and global stacks = 4 regions\n"));
    assert(sh_contains(st_out[..], "thread cap: 11 workers ((50 - 3) / 4)"));
    let pos_beta = sh_find_sub(st_out[..], 0, "fn beta: 2 own, 3 with callees\n");
    let pos_alpha = sh_find_sub(st_out[..], 0, "fn alpha: 1 own, 1 with callees\n");
    assert(pos_beta >= 0 && pos_alpha > pos_beta);
    assert(sh_contains(st_out[..], "global initializers: 1 own, 2 with callees\n"));
}

fn test_compiler_frontend_and_format_oracles() {
    // Format lexer oracles run in pure K (zero C++ callbacks).
    assert(sh_format_glues("-", "-"));
    assert(sh_format_glues("0", "x"));
    assert(!sh_format_glues("foo", "("));
    assert(sh_format_check_raw_str("\"\"\"\n  a\n  \"\"\"", "\"\"\"\n    a\n    \"\"\""));
    assert(!sh_format_check_raw_str("\"\"\"\n  a\n  \"\"\"", "\"\"\"\n  b\n  \"\"\""));
    assert(!sh_format_check_raw_str("\"unterm", "\"unterm"));

    // Pure-K frontend parse + dump + roundtrip idempotency + doc comments.
    let sample = "// Greeting helper.\nstruct Pair<T> { a: T, b: T }\nfn sum(p: Pair<i64>) -> i64 { p.a + p.b }\n";
    let nd1 = comp_parse_source(sample, 0, true);
    assert(nd1 == 0);
    assert(g_ast_roles.len > 0);

    var dump1: u8[>..] = [];
    comp_dump_ast(dump1);
    assert(sh_contains(dump1[..], "struct Pair<T>"));
    assert(sh_contains(dump1[..], "fn sum(p: Pair<i64>) -> i64"));

    var docs: u8[>..] = [];
    comp_dump_docs(docs);
    assert(sh_contains(docs[..], "struct Pair\n    // Greeting helper.\n"));

    // Roundtrip: parsing the dumped AST reproduces the exact same dump.
    let nd2 = comp_parse_source(dump1[..], 0, false);
    assert(nd2 == 0);
    var dump2: u8[>..] = [];
    comp_dump_ast(dump2);
    assert(sh_bytes_eq(dump1[..], dump2[..]));

    // Error recovery: reports syntax errors cleanly without aborting.
    let nd_err = comp_parse_source("fn bad(a: i64, b: ) -> i64 { a }\nfn ok() -> i64 { 42 }\n", 0, false);
    assert(nd_err > 0);
    var errs: u8[>..] = [];
    comp_format_diags("err.k", errs);
    assert(sh_contains(errs[..], "err.k:1: error:"));
}

fn test_compiler_resolve_builtins_clone_async() {
    // Builtins O(1) lookup + metadata verification.
    assert(comp_lookup_builtin("push") == B_PUSH);
    assert(comp_lookup_builtin("pop_n") == B_POP_N);
    assert(comp_lookup_builtin("thread_spawn") == B_THREAD_SPAWN);
    assert(comp_lookup_builtin("not_a_builtin") == B_NONE);
    assert(sh_bytes_eq(comp_builtin_grows(B_PUSH), "push into"));
    assert(sh_bytes_eq(comp_builtin_grows(B_APPEND), "append to"));
    assert(comp_builtin_grows(B_POP).len == 0);
    assert((comp_builtin_meta(B_PUSH).flags & BF_WRITE) != 0);
    assert((comp_builtin_meta(B_LEN).flags & BF_WRITE) == 0);

    // Type resolution + alias expansion + cycle detection + expansion binding.
    let ok_src = "type Id = i64;\nstruct Box<T> { v: T }\nenum Opt<T> { None, Some { x: T } }\nfn f(b: Box<Id>) -> Opt<Id> { Opt<Id>.Some { x: b.v } }\n";
    assert(comp_parse_source(ok_src, 0, false) == 0);
    assert(comp_resolve_types() == 0);
    // Field type of Box<T>.v should remain generic; param type of f should resolve to TY_STRUCT.
    let f_param_ty = g_ast_params[g_ast_fns[0].params_off as i64].type_id;
    assert(g_ast_types[f_param_ty as i64].kind == TY_STRUCT);
    let f_arg0 = g_ast_type_ids[g_ast_types[f_param_ty as i64].args_off as i64];
    assert(g_ast_types[f_arg0 as i64].kind == TY_INT && g_ast_types[f_arg0 as i64].storage == IS_I64);

    // Cyclic type alias error detection.
    let cyc_src = "type A = B;\ntype B = A;\nfn main() {}\n";
    assert(comp_parse_source(cyc_src, 0, false) == 0);
    assert(comp_resolve_types() > 0);
    var cerrs: u8[>..] = [];
    comp_format_diags("cyc.k", cerrs);
    assert(sh_contains(cerrs[..], "type alias cycle involving:"));

    // Deep AST cloning (plain + ExpansionClone substitution).
    let clone_src = "fn add(a: i64, b: i64) -> i64 { a + b }\n";
    assert(comp_parse_source(clone_src, 0, false) == 0);
    let orig_body = g_ast_fns[0].body;
    let cloned_body = comp_clone_node(orig_body);
    assert(cloned_body != NO_ID && cloned_body != orig_body);
    assert(g_ast_nodes[cloned_body as i64].kind == NK_BLOCK);
    assert(g_ast_nodes[cloned_body as i64].c != g_ast_nodes[orig_body as i64].c);

    // Async function lowering (suspending + non-suspending + async main).
    let async_src = "async fn leaf(x: i64) -> i64 { x + 1 }\nasync fn main() { let v = await leaf(41); assert(v == 42); }\n";
    assert(comp_parse_source(async_src, 0, false) == 0);
    assert(comp_lower_async_all());
    assert(comp_resolve_types() == 0);
    // Should have synthesized task#initial frames, join/stage helpers, and wrapper main().
    assert(g_ast_structs.len >= 2);
    assert(g_ast_structs[0].task_frame);
    assert(g_ast_structs[0].task_join != NO_ID);

    // Multi-file program path helpers + live self-hosting multi-file load.
    assert(sh_bytes_eq(prog_dir_of("/a/b/c.k"), "/a/b/"));
    assert(sh_bytes_eq(prog_stem_of("/a/b/hello.k"), "hello"));
    if file_exists("src/k/selfhost.k") && file_exists("stdlib/std.k") {
        assert(comp_load_program_fs("src/k/selfhost.k", "stdlib") == 0);
        assert(g_prog_files.len >= 35);
        assert(g_ast_fns.len >= 300);
    }
}

fn test_compiler_tc_types_and_instantiation() {
    let src = "let N = 8;\nlet M = N * 2 + 1;\nstruct Vec<T> { len: i64, data: T[>..] }\nstruct Node { x: i32, next: Node?&<u32> }\nstruct BadSelf { a: BadSelf }\nenum Val<T> { Empty, Num { v: T }, Buf { b: u8[>..] } }\nfn use_types(v: Vec<i64>, a: u8[M], e: Val<i32>.., bad: BadSelf) {}\n";
    assert(comp_parse_source(src, 0, false) == 0);
    assert(comp_resolve_types() == 0);
    tc_reset();
    tc_build_symbol_tables();
    tc_resolve_pools_and_indices();
    assert(!tc_stopped());

    // Function & global O(1) lookup tables
    assert(tc_lookup_global("N", "") != NO_ID);
    assert(tc_lookup_global("M", "") != NO_ID);
    assert(tc_lookup_fn_head("use_types", "") != NO_ID);

    // Constant evaluation & fixed array size resolution (M == 17)
    let f = g_ast_fns[0];
    let p_vec = g_ast_params[f.params_off as i64].type_id;
    let p_arr = g_ast_params[(f.params_off + 1) as i64].type_id;
    let p_enu = g_ast_params[(f.params_off + 2) as i64].type_id;
    let p_bad = g_ast_params[(f.params_off + 3) as i64].type_id;

    assert(tc_array_size(p_arr) == 17);
    assert(tc_class_of(p_arr) == SC_FIXED);
    assert(tc_is_flat(p_arr));

    // Generic struct instantiation + size class + frameobj + StableTypeGraph + CanContain
    let si = tc_get_struct_inst(p_vec);
    assert(si != NO_ID && !tc_stopped());
    assert(g_tc_sinsts[si as i64].sclass == SC_RESIZABLE);
    assert(g_tc_sinsts[si as i64].frameobj);
    assert(g_tc_sinsts[si as i64].flat);
    assert(tc_stable_ready(p_vec));
    assert(tc_can_contain(p_vec, g_tc_prim_ints[IS_I64 as i64]));
    assert(!tc_can_contain(p_vec, g_tc_prim_f64));

    // Enum instantiation in variable mode (has resizable payload `Buf`)
    let ei = tc_get_enum_inst(p_enu);
    assert(ei != NO_ID && !tc_stopped());
    assert(!g_tc_einsts[ei as i64].allfixed);
    assert(g_tc_einsts[ei as i64].varclass == SC_RESIZABLE);
    assert(tc_class_of(p_enu) == SC_RESIZABLE);

    // Inline 2-slot + spill TcRoots
    var r = TcRoots {};
    assert(tc_roots_add_alt(r, TcRootAlt { root: 1, flags: RAF_EXACT }));
    assert(tc_roots_exact(r));
    assert(tc_roots_add_alt(r, TcRootAlt { root: 2, flags: RAF_EXACT }));
    assert(tc_roots_add_alt(r, TcRootAlt { root: 3, flags: RAF_EXACT }));
    assert(r.len == 3 && tc_roots_has(r, 1) && tc_roots_has(r, 2) && tc_roots_has(r, 3));

    // Self-referential by-value struct rejected cleanly without crashing
    let _ = tc_get_struct_inst(p_bad);
    assert(g_tc_failed);
    var errs: u8[>..] = [];
    comp_format_diags("bad.k", errs);
    assert(sh_contains(errs[..], "contains itself by value"));
}

fn test_compiler_typecheck_end_to_end() {
    // 1. Positive end-to-end program: generics, overloads, UFCS, structs, enums,
    //    match, for/while/loop, pending `var x = []`, slices, multi-return, recursion.
    let prog = "struct Pair<T> { a: T, b: T }\nenum Opt<T> { None, Some { v: T } }\nfn sum(p: Pair<i64>) -> i64 { p.a + p.b }\nfn swap<T>(a: T, b: T) -> T, T { return b, a; }\nrecursive fn fib(n: i64) -> i64 { if n <= 1 { return n; } return fib(n - 1) + fib(n - 2); }\nfn main() {\n    let p = Pair<i64> { a: 10, b: 32 };\n    let s = p.sum();\n    let x, y = swap(s, fib(6));\n    var arr = [];\n    arr.push(x);\n    arr.push(y);\n    var total: i64 = 0;\n    for v in arr { total += v; }\n    let o: Opt<i64> = Opt<i64>.Some { v: total };\n    let res = match o { Some item => item.v, None => 0 };\n    assert(res > 0);\n}\n";
    assert(comp_parse_source(prog, 0, false) == 0);
    assert(comp_resolve_types() == 0);
    assert(comp_typecheck_program() == 0);
    assert(g_tc_specs.len >= 4);
    assert(g_tc_sinsts.len >= 1);
    assert(g_tc_einsts.len >= 1);

    // 2. Negative tests: type mismatch & missing `recursive fn` caught cleanly.
    let bad_ty = "fn f(x: i64) -> i64 { return \"oops\"; }\nfn main() { let _ = f(1); }\n";
    assert(comp_parse_source(bad_ty, 0, false) == 0);
    assert(comp_resolve_types() == 0);
    assert(comp_typecheck_program() > 0);
    var e1: u8[>..] = [];
    comp_format_diags("bad_ty.k", e1);
    assert(sh_contains(e1[..], "expected a value of type i64"));

    let bad_rec = "fn r(n: i64) -> i64 { if n <= 0 { return 0; } return r(n - 1); }\nfn main() { let _ = r(3); }\n";
    assert(comp_parse_source(bad_rec, 0, false) == 0);
    assert(comp_resolve_types() == 0);
    assert(comp_typecheck_program() > 0);
    var e2: u8[>..] = [];
    comp_format_diags("bad_rec.k", e2);
    assert(sh_contains(e2[..], "not declared `recursive fn`"));
}

fn test_wave_b_buildfile_cache_update_helpers() {
    var mv1: u8[>..] = [];
    sh_tc_msvc_version_in("Microsoft (R) C/C++ Optimizing Compiler Version 19.44.35207 for x64", mv1);
    assert(sh_bytes_eq(mv1[..], "19.44.35207"));
    var mv2: u8[>..] = [];
    sh_tc_msvc_version_in("cl.exe for x64", mv2);
    assert(mv2.len == 0);

    assert(sh_takes_value("update", "--version"));
    assert(sh_takes_value("cache", "--budget"));
    assert(sh_takes_value("build", "--gfx-link"));
    assert(!sh_takes_value("format", "--budget"));

    var rv: u8[>..] = [];
    sh_reported_update_version("k v0.2.3 (runtime abc123)\n", rv);
    assert(sh_bytes_eq(rv[..], "v0.2.3"));
    assert(sh_update_is_valid_tag("v0.2.3-rc.1+build"));
    assert(!sh_update_is_valid_tag("../evil"));

    var bf:   u8[>..] = [];
    var berr: u8[>..] = [];
    assert(sh_bf_parse_buf("s = \"hi\";\nb = true;\nl = [\"a\", \"b\"];\n", bf, berr));
    var sv: u8[>..] = [];
    assert(sh_bf_get_str(bf[..], "t.build", "s", sv, berr) && sh_bytes_eq(sv[..], "hi"));
    let bok, bval = sh_bf_get_bool(bf[..], "t.build", "b", berr);
    assert(bok && bval);
    var items: u8[>..] = [];
    var cnt:   i64     = 0;
    assert(sh_bf_append_strings(bf[..], "t.build", "l", items, cnt, berr) && cnt == 2);
}
