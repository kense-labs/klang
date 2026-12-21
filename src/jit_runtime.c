/* The same runtime object AOT programs link, hosted by the compiler. The JIT
   keeps its generated types, stack pointers and inline helpers in its own
   unit; platform operations and their headers are compiled here. */
#include "jit_runtime.h"
#include <setjmp.h>
#include <stdlib.h>

static jmp_buf k_jit_jump;
static int k_jit_status;
static volatile int k_jit_in_entry;
static const char *k_jit_resource_dir;
static KlangJitBacktraceHook k_jit_bt_hook;
static _Noreturn void k_jit_exit(int code);
static void k_jit_on_error(void);

#define K_SEPARATE_RUNTIME 1
#define K_RUNTIME_OBJECT 1
#define K_NEED_THREADS 1
#define K_HOSTED_JIT 1
#define K_JIT_RESOURCE_DIR k_jit_resource_dir
#include "runtime/runtime.h"
static K_NORETURN void k_jit_exit(int code);
#include "runtime/runtime_impl.h"
#include "runtime/runtime_threads.h"
#include "runtime/runtime_ext.h"
#include "runtime/runtime_os.h"

static _Noreturn void k_jit_exit(int code) {
    /* Never longjmp onto main's frame from a worker thread or during teardown. */
    if (k_current_thread_id >= 0 || !k_jit_in_entry) {
        fflush(NULL);
        _Exit(code);
    }
    k_jit_in_entry = 0;
    k_jit_status = code;
    longjmp(k_jit_jump, 1);
}

static void k_jit_on_error(void) {
    if (!k_jit_bt_hook) return;
#if defined(__GNUC__) || defined(__clang__)
    k_jit_bt_hook(__builtin_frame_address(0), __builtin_return_address(0));
#elif defined(_MSC_VER)
    CONTEXT ctx;
    RtlCaptureContext(&ctx);
# if defined(_M_ARM64)
    {
        HMODULE self_mod = NULL;
        ULONG_PTR self_base = 0;
        if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                               GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                               (LPCSTR)(uintptr_t)&k_jit_on_error, &self_mod)) {
            self_base = (ULONG_PTR)self_mod;
        }
        int unwound = 0;
        for (int step = 0; step < 16; step++) {
            ULONG_PTR image_base = 0;
            PRUNTIME_FUNCTION fn = RtlLookupFunctionEntry(ctx.Pc, &image_base, NULL);
            if (!fn || (self_base && image_base != self_base)) break;
            PVOID handler_data = NULL;
            ULONG_PTR establisher_frame = 0;
            RtlVirtualUnwind(UNW_FLAG_NHANDLER, image_base, ctx.Pc, fn, &ctx,
                             &handler_data, &establisher_frame, NULL);
            unwound = 1;
            if (!ctx.Pc) break;
        }
        uintptr_t pc = (uintptr_t)ctx.Pc;
        if (unwound && pc > 4) pc -= 4;
        k_jit_bt_hook((void *)(uintptr_t)ctx.Fp, (void *)pc);
    }
# elif defined(_M_X64)
    {
        HMODULE self_mod = NULL;
        DWORD64 self_base = 0;
        if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                               GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                               (LPCSTR)(uintptr_t)&k_jit_on_error, &self_mod)) {
            self_base = (DWORD64)(uintptr_t)self_mod;
        }
        int unwound = 0;
        for (int step = 0; step < 16; step++) {
            DWORD64 image_base = 0;
            PRUNTIME_FUNCTION fn = RtlLookupFunctionEntry(ctx.Rip, &image_base, NULL);
            if (!fn || (self_base && image_base != self_base)) break;
            PVOID handler_data = NULL;
            DWORD64 establisher_frame = 0;
            RtlVirtualUnwind(UNW_FLAG_NHANDLER, image_base, ctx.Rip, fn, &ctx,
                             &handler_data, &establisher_frame, NULL);
            unwound = 1;
            if (!ctx.Rip) break;
        }
        uintptr_t ip = (uintptr_t)ctx.Rip;
        if (unwound && ip > 1) ip -= 1;
        k_jit_bt_hook((void *)(uintptr_t)ctx.Rbp, (void *)ip);
    }
# else
    k_jit_bt_hook(NULL, NULL);
# endif
#endif
}

void k_jit_set_backtrace_hook(KlangJitBacktraceHook hook) {
    k_jit_bt_hook = hook;
}

#define K_JIT_SYMBOL(f) { #f, (const void *)f },
static const KlangJitSymbol k_core_jit_symbols[] = {
#include "jit_symbols.inc"
    K_JIT_SYMBOL(memcpy)
    K_JIT_SYMBOL(memmove)
    K_JIT_SYMBOL(memset)
    K_JIT_SYMBOL(memcmp)
    K_JIT_SYMBOL(memchr)
    K_JIT_SYMBOL(strlen)
    K_JIT_SYMBOL(malloc)
    K_JIT_SYMBOL(calloc)
    K_JIT_SYMBOL(realloc)
    K_JIT_SYMBOL(qsort)
    K_JIT_SYMBOL(free)
    K_JIT_SYMBOL(abs)
#define K_JIT_MATH(fn) K_JIT_SYMBOL(fn) K_JIT_SYMBOL(fn##f)
    K_JIT_MATH(sqrt)
    K_JIT_MATH(sin)
    K_JIT_MATH(cos)
    K_JIT_MATH(tan)
    K_JIT_MATH(asin)
    K_JIT_MATH(acos)
    K_JIT_MATH(atan)
    K_JIT_MATH(atan2)
    K_JIT_MATH(exp)
    K_JIT_MATH(log)
    K_JIT_MATH(log2)
    K_JIT_MATH(log10)
    K_JIT_MATH(pow)
    K_JIT_MATH(floor)
    K_JIT_MATH(ceil)
    K_JIT_MATH(round)
    K_JIT_MATH(trunc)
    K_JIT_MATH(fabs)
    K_JIT_MATH(fmod)
    K_JIT_MATH(cbrt)
    K_JIT_MATH(hypot)
    K_JIT_MATH(exp2)
    K_JIT_MATH(expm1)
    K_JIT_MATH(log1p)
    K_JIT_MATH(sinh)
    K_JIT_MATH(cosh)
    K_JIT_MATH(tanh)
    K_JIT_MATH(copysign)
    K_JIT_MATH(ldexp)
    K_JIT_MATH(frexp)
    K_JIT_MATH(acosh)
    K_JIT_MATH(asinh)
    K_JIT_MATH(atanh)
    K_JIT_MATH(erf)
    K_JIT_MATH(erfc)
    K_JIT_MATH(tgamma)
    K_JIT_MATH(lgamma)
    K_JIT_MATH(logb)
    K_JIT_MATH(rint)
    K_JIT_MATH(nearbyint)
    K_JIT_MATH(fmin)
    K_JIT_MATH(fmax)
    K_JIT_MATH(fdim)
    K_JIT_MATH(nextafter)
    K_JIT_MATH(remainder)
    K_JIT_MATH(fma)
    K_JIT_MATH(scalbn)
    K_JIT_MATH(scalbln)
    K_JIT_MATH(ilogb)
    K_JIT_MATH(lrint)
    K_JIT_MATH(llrint)
    K_JIT_MATH(lround)
    K_JIT_MATH(llround)
    K_JIT_MATH(modf)
    K_JIT_MATH(remquo)
    K_JIT_MATH(nan)
#undef K_JIT_MATH
    { "exit", (const void *)k_jit_exit },
    { NULL, NULL }
};
#undef K_JIT_SYMBOL

const KlangJitSymbol *k_jit_symbols(void) { return k_core_jit_symbols; }

int k_jit_run(int (*entry)(int, char **), void (*cleanup)(void),
                  int argc, char **argv, const char *resource_dir) {
    k_jit_resource_dir = resource_dir;
    k_thread_cap = INT64_MAX;
    k_jit_status = 0;
    k_jit_in_entry = 1;
    if (!setjmp(k_jit_jump)) k_jit_status = entry(argc, argv);
    k_jit_in_entry = 0;
    fflush(NULL);
    /* If detached workers are still running, exit the process directly so
       tcc_delete() cannot unmap JIT code out from under active workers (spec §11.2). */
    k_mutex_lock(&k_threads_mutex);
    int has_live_workers = (k_threads != NULL);
    k_mutex_unlock(&k_threads_mutex);
    if (has_live_workers) _Exit(k_jit_status);
    /* Main's regions and fault handling, then the program's stack block. */
    k_rt_release();
    cleanup();
    k_jit_resource_dir = NULL;
    return k_jit_status;
}
