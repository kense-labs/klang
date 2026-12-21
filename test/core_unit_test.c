/* Pure-C11 white-box unit tests for the K compiler pure-C11 host layer (`k_host.c`)
   and self-hosted K exports (`k_selfhost`), zero C++ dependencies. */

#include "../src/k_host.h"
#include "../src/jit_runtime.h"
#include "../src/shaderc.h"
#include "../src/gfx_blob.h"
#include "k_selfhost.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <direct.h>
#define k_mkdir(p) _mkdir(p)
#define k_sleep_ms(ms) Sleep(ms)
#else
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#define k_mkdir(p) mkdir((p), 0755)
#define k_sleep_ms(ms) usleep((ms) * 1000)
#endif

#ifdef _MSC_VER
#include <crtdbg.h>
#endif

/* Indirect callers into k_host_api_table() for OS-level host unit tests. */
static const uint64_t *host_tbl(void) {
    return (const uint64_t *)(uintptr_t)k_host_api_table();
}
static void t_host_set_u64(uint64_t v) { ((void (*)(uint64_t))(uintptr_t)host_tbl()[1])(v); }
static int64_t t_reply_len(void) { return ((int64_t (*)(void))(uintptr_t)host_tbl()[2])(); }
static void t_reply_copy(uint8_t *p, int64_t n) { ((void (*)(uint8_t *, int64_t))(uintptr_t)host_tbl()[3])(p, n); }
static int64_t t_err_len(void) { return ((int64_t (*)(void))(uintptr_t)host_tbl()[4])(); }
static void t_err_copy(uint8_t *p, int64_t n) { ((void (*)(uint8_t *, int64_t))(uintptr_t)host_tbl()[5])(p, n); }
static void t_fast_exit(int64_t c) { ((void (*)(int64_t))(uintptr_t)host_tbl()[12])(c); }
static int64_t t_runtime_file(const char *p) {
    return ((int64_t (*)(const uint8_t *, int64_t))(uintptr_t)host_tbl()[13])((const uint8_t *)p, (int64_t)strlen(p));
}
static void t_path_identity(const char *p, int64_t ctime) {
    ((void (*)(const uint8_t *, int64_t, int64_t))(uintptr_t)host_tbl()[15])((const uint8_t *)p, (int64_t)strlen(p), ctime);
}
static int64_t t_lock_acquire(const char *p, int64_t mode) {
    return ((int64_t (*)(const uint8_t *, int64_t, int64_t))(uintptr_t)host_tbl()[16])((const uint8_t *)p, (int64_t)strlen(p), mode);
}
static void t_lock_release(int64_t h) { ((void (*)(int64_t))(uintptr_t)host_tbl()[17])(h); }
static void t_jit_clear(void) { ((void (*)(void))(uintptr_t)host_tbl()[23])(); }
static void t_jit_prepare(const char *csrc, const char *lp, const char *pn,
                          const char *args, size_t alen, const char *dfns, size_t dlen, int64_t dbg) {
    ((void (*)(const uint8_t *, int64_t, const uint8_t *, int64_t, const uint8_t *, int64_t,
               const uint8_t *, int64_t, const uint8_t *, int64_t, int64_t))(uintptr_t)host_tbl()[26])(
        (const uint8_t *)csrc, (int64_t)strlen(csrc),
        (const uint8_t *)lp, (int64_t)strlen(lp),
        (const uint8_t *)pn, (int64_t)strlen(pn),
        (const uint8_t *)args, (int64_t)alen,
        (const uint8_t *)dfns, (int64_t)dlen, dbg);
}
static int64_t t_dap_spawn(const char *p) {
    return ((int64_t (*)(const uint8_t *, int64_t))(uintptr_t)host_tbl()[27])((const uint8_t *)p, (int64_t)strlen(p));
}
static int64_t t_dap_read_stdout(uint8_t *b, int64_t cap) {
    return ((int64_t (*)(uint8_t *, int64_t))(uintptr_t)host_tbl()[28])(b, cap);
}
static int64_t t_dap_read_stderr(uint8_t *b, int64_t cap) {
    return ((int64_t (*)(uint8_t *, int64_t))(uintptr_t)host_tbl()[29])(b, cap);
}
static int64_t t_dap_write_stdin(const uint8_t *b, int64_t len) {
    return ((int64_t (*)(const uint8_t *, int64_t))(uintptr_t)host_tbl()[30])(b, len);
}
static void t_dap_terminate(void) { ((void (*)(void))(uintptr_t)host_tbl()[31])(); }
static void t_dap_join_destroy(void) { ((void (*)(void))(uintptr_t)host_tbl()[32])(); }

static sl_u8 csl(const char *s) {
    sl_u8 r = { (uint8_t *)(uintptr_t)s, (k_i64)strlen(s) };
    return r;
}

static sl_u8 nsl(const char *s, size_t n) {
    sl_u8 r = { (uint8_t *)(uintptr_t)s, (k_i64)n };
    return r;
}

static void require_ok(int cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "core_unit_test failed: %s\n", msg);
        exit(1);
    }
}

static void write_file_str(const char *path, const char *data, size_t len) {
    FILE *f = fopen(path, "wb");
    require_ok(f != NULL, "write_file_str fopen failed");
    if (len > 0) require_ok(fwrite(data, 1, len, f) == len, "write_file_str fwrite failed");
    require_ok(fclose(f) == 0, "write_file_str fclose failed");
}

static char *read_host_out(size_t *len_out) {
    const char *d = NULL;
    size_t n = 0;
    k_host_get_out(&d, &n);
    if (len_out) *len_out = n;
    char *cp = (char *)malloc(n + 1);
    require_ok(cp != NULL, "oom");
    if (n > 0) memcpy(cp, d, n);
    cp[n] = '\0';
    return cp;
}

static char *read_host_reply(void) {
    int64_t n = t_reply_len();
    char *buf = (char *)malloc((size_t)(n > 0 ? n : 0) + 1);
    require_ok(buf != NULL, "oom");
    if (n > 0) t_reply_copy((uint8_t *)buf, n);
    buf[n > 0 ? n : 0] = '\0';
    return buf;
}

static char *read_host_err(void) {
    int64_t n = t_err_len();
    char *buf = (char *)malloc((size_t)(n > 0 ? n : 0) + 1);
    require_ok(buf != NULL, "oom");
    if (n > 0) t_err_copy((uint8_t *)buf, n);
    buf[n > 0 ? n : 0] = '\0';
    return buf;
}

static void test_buildfile_and_packages(const char *tmp) {
    char p[1024], root[1024];
    snprintf(root, sizeof root, "%s/bf_unit/", tmp);
    k_mkdir(root);

    snprintf(p, sizeof p, "%s/bf_unit/cfg_ok", tmp);
    write_file_str(p, "cc = \"clang\";\n", 14);
    k_host_clear_out();
    require_ok(klang_sh_load_cc_config(csl(p)) == 1, "load_cc_config ok");
    char *o = read_host_out(NULL);
    require_ok(strcmp(o, "clang") == 0, "load_cc_config value");
    free(o);

    snprintf(p, sizeof p, "%s/bf_unit/cfg_int", tmp);
    write_file_str(p, "cc = 42;\n", 9);
    k_host_clear_out();
    require_ok(klang_sh_load_cc_config(csl(p)) < 0, "load_cc_config int err");
    o = read_host_out(NULL);
    require_ok(strstr(o, "must be a string") != NULL, "load_cc_config int msg");
    free(o);

    snprintf(p, sizeof p, "%s/bf_unit/cfg_badtok", tmp);
    write_file_str(p, "x = *;\n", 7);
    k_host_clear_out();
    require_ok(klang_sh_load_cc_config(csl(p)) < 0, "load_cc_config badtok");
    o = read_host_out(NULL);
    require_ok(strstr(o, "expected a string, an integer") != NULL, "badtok msg");
    free(o);

    /* Sidecar validation via klang_sh_load_sidecar */
    snprintf(p, sizeof p, "%s/bf_unit/t.build", tmp);
    write_file_str(p, "c_defines = \"FOO\";\nmain_thread_only = true;\n", 44);
    k_host_clear_out();
    require_ok(klang_sh_load_sidecar(csl(p), csl(root), 0) > 0, "sidecar ok");

    write_file_str(p, "main_thread_only = 42;\n", 23);
    k_host_clear_out();
    require_ok(klang_sh_load_sidecar(csl(p), csl(root), 0) < 0, "sidecar bool on int");
    o = read_host_out(NULL);
    require_ok(strstr(o, "must be true or false") != NULL, "sidecar bool msg");
    free(o);

    write_file_str(p, "c_defines = 42;\n", 16);
    k_host_clear_out();
    require_ok(klang_sh_load_sidecar(csl(p), csl(root), 0) < 0, "sidecar list on int");
    o = read_host_out(NULL);
    require_ok(strstr(o, "must be a list of strings") != NULL, "sidecar list msg");
    free(o);

    write_file_str(p, "c_sources = [\"a.c\"];\ncmake_target = \"t\";\n", 41);
    k_host_clear_out();
    require_ok(klang_sh_load_sidecar(csl(p), csl(root), 0) < 0, "sidecar conflict");
    o = read_host_out(NULL);
    require_ok(strstr(o, "either c_sources or a cmake_target") != NULL, "sidecar conflict msg");
    free(o);

    /* Package source parsing & extern_names qualified leaf */
    k_host_clear_out();
    require_ok(klang_sh_pkg_parse_source(csl("gitlab.com/org/repo@v1.0"), csl("")) == 2, "host/owner/repo@ref");
    k_host_clear_out();
    require_ok(klang_sh_pkg_parse_source(csl(""), csl("")) == 0, "empty source");
    k_host_clear_out();
    require_ok(klang_sh_pkg_parse_source(csl("onlyone@v1"), csl("")) == 0, "single seg");
    k_host_clear_out();
    require_ok(klang_sh_pkg_parse_source(csl("https://host.com/a/b@"), csl("")) == 0, "empty ref");

    k_host_clear_out();
    klang_sh_extern_names(csl("extern fn ns::sym_name() -> i64;\n"));
    o = read_host_out(NULL);
    require_ok(strcmp(o, "sym_name") == 0, "extern_names qualified leaf");
    free(o);
}

static void test_format_and_diff(void) {
    require_ok(klang_sh_format_glues(csl("0"), csl("x")) != 0, "Glues 0 + x");

    k_host_clear_out();
    require_ok(klang_sh_frontend_parse(csl("lex0.k"), csl("\"unterminated"), 0, 4) != 0, "lex error");
    k_host_clear_out();
    require_ok(klang_sh_format_verify(csl("\"unterminated"), csl("lex0.k"), 0) == 0, "format lex diag");

    const char *vsrc =
        "fn main() {\n"
        "            /*\n"
        "            indented\n"
        "      \n"
        "            */\n"
        "        let s = \"\"\"\n"
        "        line1\n"
        "        line2\n"
        "        \"\"\";\n"
        "}\n";
    k_host_clear_out();
    require_ok(klang_sh_format_verify(csl(vsrc), csl("c.k"), 1) == 1, "format verbatim unindent");

    const char *tsrc =
        "decorator D() on fn;\n"
        "struct S { a: i64 }\n"
        "@D\n"
        "fn f(s: S?) {\n"
        "    reusable[] var p: i64[>..] = [];\n"
        "    var x = 0;\n"
        "    x++;\n"
        "    x--;\n"
        "    let _ = s?.a;\n"
        "}\n";
    k_host_clear_out();
    require_ok(klang_sh_format_verify(csl(tsrc), csl("toks.k"), 1) == 1, "format token cases");

    k_host_clear_out();
    require_ok(klang_sh_format_shift(csl("1234\n    5678"), -4, 0) == 0, "shift non-string");
    k_host_clear_out();
    require_ok(klang_sh_format_check_raw_str(csl("\"\"\"\n  a\n  \"\"\""), csl("\"\"\"\n  b\n  \"\"\"")) == 0,
               "raw str mismatch");

#ifndef _WIN32
    setenv("K_TEST_FAULT_INJECT", "format.layout", 1);
    k_host_clear_out();
    require_ok(klang_sh_format_verify(csl("fn main() {}\n"), csl("fl.k"), 0) == 2, "format layout fault");
    setenv("K_TEST_FAULT_INJECT", "format.idempotent_fail", 1);
    k_host_clear_out();
    require_ok(klang_sh_format_verify(csl("fn main() {}\n"), csl("fif.k"), 1) == 2, "format idemp fail");
    setenv("K_TEST_FAULT_INJECT", "format.idempotent_diff", 1);
    k_host_clear_out();
    require_ok(klang_sh_format_verify(csl("fn main() {\n    print(1);\n}\n"), csl("fid.k"), 1) == 2, "format idemp diff");
    unsetenv("K_TEST_FAULT_INJECT");
#endif

    k_host_clear_out();
    klang_sh_line_changes(csl("a\nb\nc\nd\ne\n"), csl("a\nx\ny\nz\ne\n"), 1);
    size_t diff_n = 0;
    char *diff_o = read_host_out(&diff_n);
    const char *needle = "x\ny\nz\n";
    size_t nlen = strlen(needle);
    int found_diff = 0;
    for (size_t i = 0; i + nlen <= diff_n; i++) {
        if (memcmp(diff_o + i, needle, nlen) == 0) { found_diff = 1; break; }
    }
    require_ok(found_diff, "line_changes limit fallback");
    free(diff_o);
}

static void test_sha256_and_shader(const char *tmp) {
    k_host_clear_out();
    klang_sh_sha256(csl("abc"));
    char *h = read_host_out(NULL);
    require_ok(strcmp(h, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") == 0,
               "sha256 abc");
    free(h);

    klang_sh_sha256_init();
    klang_sh_sha256_update(csl("a"));
    klang_sh_sha256_update(csl("bc"));
    k_host_clear_out();
    klang_sh_sha256_finish();
    h = read_host_out(NULL);
    require_ok(strcmp(h, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") == 0,
               "sha256 streaming");
    free(h);

    require_ok(klang_sh_shader_message_at(csl("other.vert:1: error: bad"), csl("my.vert")) < 0,
               "shader message wrong path");
    char vs[1024];
    snprintf(vs, sizeof vs, "%s/wb_vtx.vert", tmp);
    const char *vcode = "#version 450\nlayout(location = 0) in vec4 pos;\nvoid main() { gl_Position = pos; }\n";
    write_file_str(vs, vcode, strlen(vcode));
    k_host_clear_out();
    require_ok(klang_sh_dump_shader(csl(vs), csl("")) != 0, "dump_shader ok");
    char *so = read_host_out(NULL);
    require_ok(strstr(so, "input location 0") != NULL, "dump_shader input loc");
    free(so);

    k_shaderc_result r = k_shaderc_compile("#version 450\nvoid main() { gl_Position = vec4(0.0); }\n",
                                           "bare.vert", K_GFX_STAGE_VERTEX);
    require_ok(!r.error && r.size > 0, "k_shaderc_compile bare");
    k_shaderc_free(&r);

    /* Error originating in an #included file does not start with "shader:". */
    char inc_hdr[1024], inc_main[1024];
    snprintf(inc_hdr, sizeof inc_hdr, "%s/wb_bad_inc.glsl", tmp);
    write_file_str(inc_hdr, "void broken_fn( { }\n", 20);
    snprintf(inc_main, sizeof inc_main, "%s/wb_inc_main.vert", tmp);
    k_shaderc_result r2 = k_shaderc_compile(
        "#version 450\n#include \"wb_bad_inc.glsl\"\nvoid main() { gl_Position = vec4(0.0); }\n",
        inc_main, K_GFX_STAGE_VERTEX);
    require_ok(r2.error != NULL, "k_shaderc_compile included error");
    k_shaderc_free(&r2);

    /* Reject Windows drive-letter include paths on all platforms (shaderc_include_path_safe). */
    k_shaderc_result r3 = k_shaderc_compile(
        "#version 450\n#include \"C:drive_escape.glsl\"\nvoid main() { gl_Position = vec4(0.0); }\n",
        inc_main, K_GFX_STAGE_VERTEX);
    require_ok(r3.error != NULL, "k_shaderc_compile drive-letter include rejected");
    k_shaderc_free(&r3);
}

static void test_host_primitives_and_update(const char *tmp) {
    /* Build cache header / link-input parsers */
    k_host_clear_out();
    require_ok(klang_sh_buildcache_parse_headers(csl("k: a$$b.h\n")) != 0, "parse_headers $$");
    k_host_clear_out();
    require_ok(klang_sh_buildcache_parse_headers(csl("k: a$x.h\n")) == 0, "parse_headers bad $");
    const char bad_kind[3] = { (char)(int8_t)-103, 'x', '\0' };
    k_host_clear_out();
    require_ok(klang_sh_buildcache_parse_link_inputs(nsl(bad_kind, 3)) == 0, "parse_link_inputs bad kind");

    /* FileLock missing parent error + acquire/release */
    char lp[1024];
    snprintf(lp, sizeof lp, "%s/no_such_dir/sub/x.lock", tmp);
    require_ok(t_lock_acquire(lp, 0) < 0, "lock missing dir");
    char *err = read_host_err();
    require_ok(strstr(err, "cannot lock") != NULL, "lock err msg");
    free(err);

    snprintf(lp, sizeof lp, "%s/ok.lock", tmp);
    int64_t lk = t_lock_acquire(lp, 0);
    require_ok(lk >= 0, "lock acquire ok");
    char lp2[1024];
    snprintf(lp2, sizeof lp2, "%s/ok2.lock", tmp);
    int64_t lk2 = t_lock_acquire(lp2, 0);
    require_ok(lk2 >= 0, "lock2 acquire ok");
    t_lock_release(lk);
    t_lock_release(lk2);
    int64_t lk3 = t_lock_acquire(lp2, 0);
    require_ok(lk3 >= 0, "lock3 acquire ok");
    ((void (*)(int64_t))(uintptr_t)host_tbl()[18])(lk3); /* k_hh_lock_keep */

#ifdef K_COVERAGE_BUILD
    /* Exercise fallback exe_path and non-EAGAIN flock failure under K_COVERAGE_BUILD */
#ifdef _WIN32
    _putenv_s("K_HOST_FI", "host.exe_fallback");
    ((void (*)(void))(uintptr_t)host_tbl()[14])();
    _putenv_s("K_HOST_FI", "");
#else
    setenv("K_HOST_FI", "host.exe_fallback", 1);
    ((void (*)(void))(uintptr_t)host_tbl()[14])();
    setenv("K_HOST_FI", "host.lock_err", 1);
    require_ok(t_lock_acquire(lp2, 0) < 0, "lock fault-injected error");
    unsetenv("K_HOST_FI");
#endif
#endif

    /* Host utility setters/getters and missing runtime file */
    t_host_set_u64(0x12345678ULL);
    require_ok(k_host_get_u64() == 0x12345678ULL, "host u64 roundtrip");
    k_host_set_blessed_override("demo\0");
    k_host_set_blessed_override(NULL);
    require_ok(k_host_builtin_packages() != NULL, "builtin packages non-null");
    k_host_set_stack_floor(0);
    require_ok(t_runtime_file("no_such_runtime_file_999.h") == 0, "missing runtime file");

    /* JIT prepare double-free of debug_fns + missing entry points error */
    ((void (*)(void))(uintptr_t)host_tbl()[7])();
    int64_t bp_len = t_reply_len();
    char *bp_buf = (char *)malloc((size_t)(bp_len > 0 ? bp_len : 0) + 2);
    require_ok(bp_buf != NULL, "oom");
    if (bp_len > 0) t_reply_copy((uint8_t *)bp_buf, bp_len);
    bp_buf[bp_len > 0 ? bp_len : 0] = '\0';
    const char *tcc_dir = "";
    if (bp_len > 0) {
        size_t first_len = strlen(bp_buf);
        if ((int64_t)(first_len + 1) < bp_len) tcc_dir = bp_buf + first_len + 1;
    }
    const char dfns[] = "foo\0k_foo\0";
    const char jargs[] = "arg1\0";
    t_jit_clear();
    t_jit_prepare("int not_main(void) { return 0; }\n", tcc_dir, "t.k", jargs, sizeof(jargs) - 1,
                  dfns, sizeof(dfns) - 1, 1);
    t_jit_prepare("int not_main(void) { return 0; }\n", tcc_dir, "t.k", jargs, sizeof(jargs) - 1,
                  dfns, sizeof(dfns) - 1, 1);
    require_ok(k_host_execute_pending_jit() == 1, "jit missing entry points");
    free(bp_buf);

    /* DAP 3-pipe subprocess bridge: inactive guards + live echo roundtrip */
    {
        uint8_t dbuf[64];
        require_ok(t_dap_read_stdout(dbuf, sizeof dbuf) == 0, "dap inactive stdout");
        require_ok(t_dap_read_stderr(dbuf, sizeof dbuf) == 0, "dap inactive stderr");
        require_ok(t_dap_write_stdin(dbuf, 1) == 0, "dap inactive stdin");
        t_dap_terminate();
        t_dap_join_destroy();
#ifdef _WIN32
        const char *sh_exe = "cmd.exe";
        const char *sh_cmd = "echo hi_out&echo hi_err 1>&2&exit\r\n";
#else
        const char *sh_exe = "/bin/sh";
        const char *sh_cmd = "echo hi_out; echo hi_err >&2; exit 0\n";
#endif
        require_ok(t_dap_spawn(sh_exe) == 1, "dap spawn shell");
        require_ok(t_dap_write_stdin((const uint8_t *)sh_cmd, (int64_t)strlen(sh_cmd)) == 1, "dap write stdin");
        int64_t got_out = t_dap_read_stdout(dbuf, sizeof dbuf);
        int64_t got_err = t_dap_read_stderr(dbuf, sizeof dbuf);
        require_ok(got_out > 0 && got_err > 0, "dap read stdout/stderr");
        t_dap_terminate();
        t_dap_join_destroy();
    }

#ifndef _WIN32
    /* Fast exit in an isolated child process (flushes coverage under K_COVERAGE_BUILD) */
    {
        fflush(NULL);
        pid_t pid = fork();
        require_ok(pid >= 0, "fork fast_exit");
        if (pid == 0) t_fast_exit(0);
        int st = 0;
        require_ok(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "fast_exit status");
    }
#endif

    /* Path identity on missing path */
    snprintf(lp, sizeof lp, "%s/no_such_file_xyz", tmp);
    t_path_identity(lp, 1);
    char *pid = read_host_reply();
    require_ok(strcmp(pid, "missing") == 0, "path_identity missing");
    free(pid);

    /* Bad dylib error path (pure K) */
    char badlib[1024];
    snprintf(badlib, sizeof badlib, "%s/garbage.dylib", tmp);
    write_file_str(badlib, "not a mach-o library", 20);
    t_jit_clear();
    k_host_clear_out();
    require_ok(klang_sh_jit_add_dylib(csl(badlib)) == 0, "bad dylib fails");
    {
        const char *d = NULL;
        size_t n = 0;
        k_host_get_out(&d, &n);
        require_ok(n > 0, "bad dylib err msg");
    }

    /* Progress live ANSI + plain (pure K) */
#ifndef _WIN32
    setenv("K_PROGRESS", "live", 1);
#endif
    klang_sh_progress_step_begin(csl("testing progress"), 0);
    const char *seq = "\x1b[32mgreen\x1b[0m\x1bX\ttext\r\nline2\n";
    klang_sh_progress_output(csl(seq));
    k_sleep_ms(50);
    klang_sh_progress_step_end();
    klang_sh_progress_plain();
    require_ok(klang_sh_progress_live() == 0, "progress plain disables live");

    /* DAP backend start error path (missing binary) + clean stop */
    char nobin[1024];
    snprintf(nobin, sizeof nobin, "%s/no_such_dap_999", tmp);
    k_host_clear_out();
    require_ok(klang_sh_dap_start_backend(csl(nobin)) == 0, "dap backend missing binary fails");
    err = read_host_out(NULL);
    require_ok(strlen(err) > 0, "dap backend missing binary err");
    free(err);
    klang_sh_dap_stop();

    /* SelectUpdateAsset matrix + publish_update swap & recovery */
    k_host_clear_out();
    require_ok(klang_sh_select_update_asset(csl("macos-arm64"), csl("default"), csl("v1.0.0")) != 0, "upd macos");
    k_host_clear_out();
    require_ok(klang_sh_select_update_asset(csl("linux-arm64"), csl("default"), csl("v1.0.0")) != 0, "upd linux-arm64");
    k_host_clear_out();
    require_ok(klang_sh_select_update_asset(csl("macos-arm64"), csl("invalid"), csl("v1.0.0")) == 0, "upd bad profile");

    char upd[1024], src1[1024], dst1[1024], marker[1024], missing[1024];
    snprintf(upd, sizeof upd, "%s/cli_update_swap", tmp);
    k_mkdir(upd);
    snprintf(src1, sizeof src1, "%s/src1", upd);
    k_mkdir(src1);
    snprintf(marker, sizeof marker, "%s/marker.txt", src1);
    write_file_str(marker, "v1", 2);
    snprintf(dst1, sizeof dst1, "%s/inst", upd);
    snprintf(missing, sizeof missing, "%s/no_such_src", upd);
    k_host_clear_out();
    require_ok(klang_sh_publish_update(csl(src1), csl(dst1)) != 0, "publish_update ok");
    k_host_clear_out();
    require_ok(klang_sh_publish_update(csl(missing), csl(dst1)) == 0, "publish_update missing fails");
#ifndef _WIN32
    /* Exercise k_jit_exit() fallback to _Exit() when invoked outside k_jit_run. */
    void (*jit_exit_fn)(int) = NULL;
    for (const KlangJitSymbol *p = k_jit_symbols(); p && p->name; ++p) {
        if (strcmp(p->name, "exit") == 0) {
            jit_exit_fn = (void (*)(int))(uintptr_t)p->address;
            break;
        }
    }
    require_ok(jit_exit_fn != NULL, "jit_symbols has exit");
    pid_t jpid = fork();
    if (jpid == 0) jit_exit_fn(42);
    require_ok(jpid > 0, "fork for k_jit_exit");
    int jst = 0;
    require_ok(waitpid(jpid, &jst, 0) == jpid && WIFEXITED(jst) && WEXITSTATUS(jst) == 42, "k_jit_exit _Exit(42)");
#endif
}

static int unit_worker(void *vp) {
    const char *tmp = (const char *)vp;
    k_init(0, NULL);
    klang_sh_bind_host(k_host_api_table());
    test_buildfile_and_packages(tmp);
    test_format_and_diff();
    test_sha256_and_shader(tmp);
    test_host_primitives_and_update(tmp);
    k_exit();
    return 0;
}

int main(int argc, char **argv) {
#ifdef _WIN32
    /* Exercise the same non-interactive loader mode as the compiler CLI. */
    SetErrorMode(GetErrorMode() | SEM_FAILCRITICALERRORS | SEM_NOOPENFILEERRORBOX);
#endif
#ifdef _MSC_VER
    _CrtSetReportMode(_CRT_WARN, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_WARN, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ERROR, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ERROR, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ASSERT, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ASSERT, _CRTDBG_FILE_STDERR);
    _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
#endif
    k_host_set_argv0(argc > 0 && argv[0] ? argv[0] : "k_core_unit_test");
    char tmp[512];
#ifdef _WIN32
    const char *base = getenv("TEMP");
    if (!base || !*base) base = ".";
    snprintf(tmp, sizeof tmp, "%s/k_core_unit_%lu", base, (unsigned long)GetCurrentProcessId());
#else
    snprintf(tmp, sizeof tmp, "/tmp/k_core_unit_%ld", (long)getpid());
#endif
    k_mkdir(tmp);
    int rc = k_host_run_on_compiler_stack(unit_worker, tmp);
    if (rc == 0) printf("core_unit_test ok\n");
    return rc;
}
