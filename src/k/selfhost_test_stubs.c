// Minimal host extern stubs for running `k test src/k/selfhost_test.k` via JIT.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint8_t *data; int64_t len; } k_sl_u8;

int64_t klang_sh_stack_low(void) { return 0; }
int64_t klang_sh_k_rounds(void) { return 0; }
void klang_sh_stderr(k_sl_u8 s) { (void)s; }
int64_t klang_sh_compile_shader(k_sl_u8 source, k_sl_u8 path, int64_t stage) {
    (void)source; (void)path; (void)stage;
    return 0;
}
int64_t klang_sh_shader_len(void) { return 0; }
void klang_sh_shader_copy(k_sl_u8 dst) { (void)dst; }
int64_t klang_sh_host_lock_acquire(k_sl_u8 path, k_sl_u8 waiting, int64_t mode) {
    (void)path; (void)waiting; (void)mode;
    return 1;
}
void klang_sh_host_lock_release(int64_t handle) { (void)handle; }
int64_t klang_sh_host_exchange_dirs(k_sl_u8 a, k_sl_u8 b) {
    (void)a; (void)b;
    return 0;
}
int64_t klang_sh_host_rename(k_sl_u8 a, k_sl_u8 b) {
    char *sa = (char *)malloc((size_t)a.len + 1);
    char *sb = (char *)malloc((size_t)b.len + 1);
    if (!sa || !sb) { free(sa); free(sb); return 0; }
    if (a.len > 0) memcpy(sa, a.data, (size_t)a.len);
    if (b.len > 0) memcpy(sb, b.data, (size_t)b.len);
    sa[a.len] = 0;
    sb[b.len] = 0;
    int ok = rename(sa, sb) == 0 ? 1 : 0;
    free(sa);
    free(sb);
    return ok;
}
int64_t klang_sh_host_err_len(void) { return 0; }
void klang_sh_host_err_copy(k_sl_u8 dst) { (void)dst; }
int64_t klang_sh_host_reply_len(void) { return 0; }
void klang_sh_host_reply_copy(k_sl_u8 dst) { (void)dst; }
void klang_sh_host_version(void) {}
void klang_sh_host_build_paths(void) {}
void klang_sh_host_builtin_blessed(void) {}
int64_t klang_sh_host_builtin_count(void) { return 0; }
int64_t klang_sh_host_builtin_info(int64_t idx) { (void)idx; return 0; }
int64_t klang_sh_host_fault_inject(k_sl_u8 name) { (void)name; return 0; }
void klang_sh_host_inherited_path(void) {}
void klang_sh_host_set_binary_stdio(void) {}
void klang_sh_host_fast_exit(int64_t code) { exit((int)code); }
void klang_sh_host_progress_step_begin(k_sl_u8 label, int64_t announce) { (void)label; (void)announce; }
void klang_sh_host_progress_step_end(void) {}
void klang_sh_host_progress_print(k_sl_u8 text) { (void)text; }
int64_t klang_sh_host_progress_live(void) { return 0; }
void klang_sh_host_progress_plain(void) {}
void klang_sh_host_progress_output(k_sl_u8 data) { (void)data; }
void klang_sh_host_lock_keep(int64_t handle) { (void)handle; }
int64_t klang_sh_host_runtime_file(k_sl_u8 name) { (void)name; return 0; }
void klang_sh_host_runtime_version(void) {}
void klang_sh_host_exe_path(void) {}
int64_t klang_sh_host_stderr_color(int64_t force) { (void)force; return 0; }
void klang_sh_host_mac_sdk(void) {}
void klang_sh_host_path_identity(k_sl_u8 path, int64_t include_ctime) { (void)path; (void)include_ctime; }
void klang_sh_host_make_writable_tree(k_sl_u8 path) { (void)path; }
void klang_sh_host_jit_clear(void) {}
void klang_sh_host_jit_add_builtin(int64_t idx) { (void)idx; }
int64_t klang_sh_host_jit_add_dylib(k_sl_u8 path) { (void)path; return 0; }
void klang_sh_host_jit_prepare(k_sl_u8 csrc, k_sl_u8 libpath, k_sl_u8 progname,
                               k_sl_u8 progargs_nul, k_sl_u8 debug_fns_nul, int64_t is_debug) {
    (void)csrc; (void)libpath; (void)progname; (void)progargs_nul; (void)debug_fns_nul; (void)is_debug;
}
void klang_sh_host_dap_start_client(void) {}
int64_t klang_sh_host_dap_pop(void) { return 3; }
int64_t klang_sh_host_dap_start_backend(k_sl_u8 path) { (void)path; return 0; }
int64_t klang_sh_host_dap_backend_started(void) { return 0; }
int64_t klang_sh_host_dap_backend_req(k_sl_u8 wire, int64_t seq) { (void)wire; (void)seq; return 0; }
void klang_sh_host_dap_backend_stderr(void) {}
void klang_sh_host_dap_stop(void) {}
void klang_sh_host_lsp_start(void) {}
int64_t klang_sh_host_lsp_pop(int64_t wait_ms) { (void)wait_ms; return -1; }
void klang_sh_host_lsp_clear_cancel(void) {}
void klang_sh_host_lsp_set_cancel_active_c(int64_t active) { (void)active; }
void klang_sh_host_lsp_send_stdout(k_sl_u8 body) { (void)body; }
int64_t klang_sh_host_lsp_ext_call_c(int64_t op, k_sl_u8 a, k_sl_u8 b) { (void)op; (void)a; (void)b; return 0; }
