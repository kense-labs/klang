/* Pure-C11 entry point for the K compiler (`k` and `k_stage0`).
   Zero C++ runtime dependencies: runs `klang_sh_main` on the 64 MB compiler
   stack thread, cleanly tears down `k_selfhost` via `k_exit()`, and if `k run`
   prepared a TinyCC JIT launch (`K_HOST_RC_RUN_JIT`), executes it on the OS
   main thread. */

#include "k_host.h"
#include "k_selfhost.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif
#ifdef _MSC_VER
#include <crtdbg.h>
# if defined(__MSVC_RUNTIME_CHECKS)
#  include <rtcapi.h>
#  include <stdarg.h>
static int k_msvc_rtc_report(int errtype, const char *file, int line,
                             const char *module, const char *fmt, ...) {
    fprintf(stderr, "k: MSVC RTC failure type=%d at %s:%d (%s): ",
            errtype, file ? file : "?", line, module ? module : "?");
    if (fmt) {
        va_list ap;
        va_start(ap, fmt);
        vfprintf(stderr, fmt, ap);
        va_end(ap);
    }
    fputc('\n', stderr);
    fflush(stderr);
    return 1;
}
# endif
#endif

typedef struct {
    const char *args_buf;
    size_t      args_len;
} KMainCtx;

static int k_main_worker(void *vp) {
    KMainCtx *ctx = (KMainCtx *)vp;
    k_init(0, NULL);
    klang_sh_bind_host(k_host_api_table());
    sl_u8 args = { (uint8_t *)(uintptr_t)(ctx->args_buf ? ctx->args_buf : ""), (k_i64)ctx->args_len };
    int rc = (int)klang_sh_main(args);
    k_exit();
    return rc;
}

int main(int argc, char **argv) {
#ifdef _WIN32
    /* Suppress Windows modal "Bad Image" / "Unsupported application" dialogs on
       corrupt DLLs or executables under headless automation. */
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
#endif
#ifdef _MSC_VER
    /* Asserts and aborts go to stderr and exit, never a dialog, so failing
       debug runs terminate cleanly under test automation. */
    _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
    _CrtSetReportMode(_CRT_ASSERT, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ASSERT, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ERROR, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ERROR, _CRTDBG_FILE_STDERR);
# if defined(__MSVC_RUNTIME_CHECKS)
    _RTC_SetErrorFunc(k_msvc_rtc_report);
# endif
#endif
    k_host_set_argv0(argc > 0 && argv[0] ? argv[0] : "k");

    size_t total = 0;
    for (int i = 1; i < argc; i++) total += strlen(argv[i]) + 1;
    char *packed = NULL;
    if (total > 0) {
        packed = k_host_fi("host.main.oom") ? NULL : (char *)malloc(total);
        if (!packed) {
            fprintf(stderr, "k: out of memory\n");
            return 1;
        }
        size_t pos = 0;
        for (int i = 1; i < argc; i++) {
            size_t n = strlen(argv[i]) + 1;
            memcpy(packed + pos, argv[i], n);
            pos += n;
        }
    }

    KMainCtx ctx = { packed, total };
    int rc = k_host_run_on_compiler_stack(k_main_worker, &ctx);
    free(packed);

    if (rc == K_HOST_RC_RUN_JIT) {
        return k_host_execute_pending_jit();
    }
    return rc;
}
