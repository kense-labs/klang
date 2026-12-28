/* The same runtime object AOT programs link, hosted by the compiler. The JIT
   keeps its generated types, stack pointers and inline helpers in its own
   unit; platform operations and their headers are compiled here. */
#include "jit_runtime.h"
#include <setjmp.h>
#include <stddef.h>
#include <stdlib.h>

static jmp_buf k_jit_jump;
static int k_jit_status;
static const char *k_jit_resource_dir;
static KlangJitBacktraceHook k_jit_bt_hook;
static void k_jit_on_error(void);

/* Keep JIT-hosted runtime functions internal (static) so sharded standalone
   K libraries linked into the same binary (e.g. libk_selfhost.a) never collide. */
#define K_RUNTIME_OBJECT 1
#define K_NEED_THREADS 1
#define K_HOSTED_JIT 1
#define K_JIT_RESOURCE_DIR k_jit_resource_dir
#include "runtime/runtime.h"
static K_NORETURN void k_jit_exit(int code);
#include "runtime/runtime_impl.h"
static K_TLS int k_jit_active;
static K_TLS k_jit_state k_jit_local;
static k_jit_state *k_jit_tls(void) { return &k_jit_local; }

/* Return channels can have arbitrary program-defined types. Keep their
   storage aligned like calloc and allocate only channels this worker uses.
   Bindings live in an open-addressing pointer table so slot addresses stay
   stable across resizes while lookup stays O(1). */
typedef struct k_jit_binding {
    const void *key;
    void *data;
    unsigned char storage[1];
} k_jit_binding;
static K_TLS k_jit_binding **k_jit_tbl;
static K_TLS size_t k_jit_tbl_cap;
static K_TLS size_t k_jit_tbl_len;
static K_TLS int k_jit_torn_down;

static size_t k_jit_ptr_hash(const void *key) {
    uint64_t h = (uint64_t)(uintptr_t)key;
    h ^= h >> 30;
    h *= 0xbf58476d1ce4e5b9ULL;
    h ^= h >> 27;
    h *= 0x94d049bb133111ebULL;
    h ^= h >> 31;
    return (size_t)h;
}

static void k_jit_tbl_grow(void) {
    size_t ncap = k_jit_tbl_cap ? (k_jit_tbl_cap * 2) : 16;
    if (ncap < k_jit_tbl_cap || ncap > SIZE_MAX / sizeof(*k_jit_tbl))
        k_panic("out of memory growing JIT TLS table");
    k_jit_binding **ntbl = (k_jit_binding **)calloc(ncap, sizeof(*ntbl));
    if (!ntbl) k_panic("out of memory growing JIT TLS table");
    size_t mask = ncap - 1;
    for (size_t i = 0; i < k_jit_tbl_cap; i++) {
        k_jit_binding *b = k_jit_tbl[i];
        if (!b) continue;
        size_t idx = k_jit_ptr_hash(b->key) & mask;
        while (ntbl[idx]) idx = (idx + 1) & mask;
        ntbl[idx] = b;
    }
    free(k_jit_tbl);
    k_jit_tbl = ntbl;
    k_jit_tbl_cap = ncap;
}

static void k_jit_tls_clear(void);
static void k_jit_register_foreign(int already_counted);
static void *k_jit_storage(const void *key, size_t size, size_t align, int initialized) {
    /* A foreign thread can use C TLS before its first K callback. */
    if (!k_jit_tbl && !k_regions && !k_jit_active)
        k_jit_register_foreign(0);
    if (k_jit_tbl) {
        size_t mask = k_jit_tbl_cap - 1;
        size_t idx = k_jit_ptr_hash(key) & mask;
        while (k_jit_tbl[idx]) {
            if (k_jit_tbl[idx]->key == key) return k_jit_tbl[idx]->data;
            idx = (idx + 1) & mask;
        }
    }
    size_t hdr = offsetof(k_jit_binding, storage);
    if (!align || (align & (align - 1)) || align > SIZE_MAX - hdr ||
        size > SIZE_MAX - hdr - align)
        k_panic("invalid JIT TLS layout");
    k_jit_binding *b = (k_jit_binding *)malloc(hdr + size + align - 1);
    if (!b) k_panic("out of memory allocating JIT TLS");
    b->data = (void *)(((uintptr_t)b->storage + align - 1) & ~(uintptr_t)(align - 1));
    if (initialized) memcpy(b->data, key, size);
    else memset(b->data, 0, size);
    b->key = key;
    if (!k_jit_tbl || (k_jit_tbl_len + 1) * 4 > k_jit_tbl_cap * 3)
        k_jit_tbl_grow();
    size_t mask = k_jit_tbl_cap - 1;
    size_t idx = k_jit_ptr_hash(key) & mask;
    while (k_jit_tbl[idx]) idx = (idx + 1) & mask;
    k_jit_tbl[idx] = b;
    k_jit_tbl_len++;
    return b->data;
}

static void *k_jit_slot(const void *key, size_t size) {
    return k_jit_storage(key, size, 16, 0);
}
static void *k_jit_native_tls(const void *image, size_t size, size_t align) {
    return k_jit_storage(image, size, align, 1);
}

static void k_jit_tls_clear(void) {
    if (k_jit_tbl) {
        for (size_t i = 0; i < k_jit_tbl_cap; i++)
            free(k_jit_tbl[i]);
        free(k_jit_tbl);
        k_jit_tbl = NULL;
        k_jit_tbl_cap = 0;
        k_jit_tbl_len = 0;
    }
    memset(&k_jit_local, 0, sizeof(k_jit_local));
}
#include "runtime/runtime_threads.h"
#include "runtime/runtime_ext.h"
#include "runtime/runtime_os.h"

static K_NORETURN void k_jit_exit(int code) {
    /* Only the calling thread has a live setjmp target. */
    if (k_jit_active) {
        k_jit_status = code;
        longjmp(k_jit_jump, 1);
    }
    fflush(stdout);
    fflush(stderr);
    #if defined(K_COVERAGE_BUILD) && defined(__clang__)
        __llvm_profile_write_file();
    #endif
    _Exit(code);
}

static void k_jit_on_error(void) {
    if (!k_jit_bt_hook) return;
#if defined(_MSC_VER) && defined(_WIN64) && (defined(_M_X64) || defined(_M_ARM64))
    /* Windows x64/ARM64 ABI (both cl.exe and clang-cl) unwinds via .pdata
       rather than chained RBP/X29 frames across the host -> JIT boundary. */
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
# else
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
# endif
#elif defined(__GNUC__) || defined(__clang__)
    k_jit_bt_hook(__builtin_frame_address(0), __builtin_return_address(0));
#else
    k_jit_bt_hook(NULL, NULL);
#endif
}

void k_jit_set_backtrace_hook(KlangJitBacktraceHook hook) {
    k_jit_bt_hook = hook;
}

/* A native library can retain a raw callback, even after the last known
   worker was joined. No thread registry can prove that it will never enter
   again. Pin the one-shot CLI program before exposing its callbacks. */
static int k_jit_callbacks;
static void k_jit_pin_callbacks(void) {
    k_mutex_lock(&k_threads_mutex);
    k_jit_callbacks = 1;
    k_mutex_unlock(&k_threads_mutex);
}

/* Count a spawn before the OS can run its entry, including the window
   before its first K call. Foreign threads may enter without a K handle.
   Keep their registration until the OS invokes the TLS destructor. */
static size_t k_jit_pending;
static void k_jit_enter_foreign(void) {
    k_mutex_lock(&k_threads_mutex);
    ++k_jit_pending;
    k_mutex_unlock(&k_threads_mutex);
}
static void k_jit_leave_foreign(void) {
    k_mutex_lock(&k_threads_mutex);
    --k_jit_pending;
    k_mutex_unlock(&k_threads_mutex);
}

static void k_jit_raw_entry(uint64_t context) {
    k_ffi_raw_th_ctx *job = (k_ffi_raw_th_ctx *)(uintptr_t)context;
    k_ffi_raw_th_ctx copy = *job;
    free(job);
    /* Transfer the launch reservation before native code can call
       pthread_exit / ExitThread or leave via a cancellation point. */
    k_jit_register_foreign(1);
    copy.fn(copy.arg);
}

static uint64_t k_jit_spawn_raw(uint64_t fn, uint64_t arg) {
    if (!fn) return 0;
    k_ffi_raw_th_ctx *job = (k_ffi_raw_th_ctx *)malloc(sizeof(*job));
    if (!job) return 0;
    job->fn = (void (*)(uint64_t))(uintptr_t)fn;
    job->arg = arg;
    k_jit_enter_foreign();
    uint64_t handle = k_ffi_thread_spawn_raw((uint64_t)(uintptr_t)k_jit_raw_entry,
                                             (uint64_t)(uintptr_t)job);
    if (!handle) {
        free(job);
        k_jit_leave_foreign();
    }
    return handle;
}

/* Never place a TinyCC function address in an OS thread destructor.
   k_jit_local is the same state used by the generated cleanup thunk. */
static K_TLS int k_jit_registered;
static void k_jit_release_foreign(void) {
    free(k_jit_local.stks);
    k_jit_local.stks = NULL;
    k_jit_local.nstks = 0;
    if (k_regions) k_raw_detach_foreign();
    k_jit_tls_clear();
    k_jit_registered = 0;
    k_jit_torn_down = 1;
    k_jit_leave_foreign();
}

/* One thread owns one reservation and one host destructor, whether it
   enters through a raw launch, a C TLS accessor or a library callback. */
static void k_jit_register_foreign(int already_counted) {
    if (k_jit_registered || k_jit_torn_down) return;
    if (!already_counted) k_jit_enter_foreign();
    k_raw_register_cleanup(k_jit_release_foreign);
    k_jit_registered = 1;
}

static void k_jit_attach_foreign(int64_t regions, void (*cleanup)(void)) {
    (void)cleanup;
    if (k_regions) return;
    k_jit_register_foreign(0);
    k_raw_attach_foreign(regions, NULL);
}

static int k_jit_atexit(void (*callback)(void)) {
    k_jit_pin_callbacks();
    return atexit(callback);
}

#define K_JIT_SYMBOL(f) { #f, (const void *)f },
static const KlangJitSymbol k_core_jit_symbols[] = {
    K_JIT_SYMBOL(k_jit_pin_callbacks)
    K_JIT_SYMBOL(k_jit_tls)
    K_JIT_SYMBOL(k_jit_slot)
    K_JIT_SYMBOL(k_jit_native_tls)
/* Keep the exported symbol names while routing the addresses to the host. */
#define k_ffi_thread_spawn_raw k_jit_spawn_raw
#define k_raw_attach_foreign k_jit_attach_foreign
#include "jit_symbols.inc"
#undef k_raw_attach_foreign
#undef k_ffi_thread_spawn_raw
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
    { "atexit", (const void *)k_jit_atexit },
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
    k_jit_active = 1;
    if (!setjmp(k_jit_jump)) k_jit_status = entry(argc, argv);
    k_jit_active = 0;
    fflush(stdout);
    fflush(stderr);
    /* Never unload executable memory beneath a detached worker. A panic
       can also unwind while holding the registry lock. Do not wait here. */
#ifdef _WIN32
    if (!TryAcquireSRWLockExclusive(&k_threads_mutex)) _Exit(k_jit_status);
#else
    if (pthread_mutex_trylock(&k_threads_mutex) != 0) _Exit(k_jit_status);
#endif
    int running = k_threads != NULL || k_jit_pending != 0;
    int retained = k_jit_callbacks;
    k_mutex_unlock(&k_threads_mutex);
    if (running) _Exit(k_jit_status);
    /* Let the CRT run finalizers while their callbacks, argv, main TLS
       and code mapping are still valid. A live worker instead requires
       immediate termination (it may own a stdio or library lock). */
    if (retained) exit(k_jit_status);
    k_rt_stop();
    cleanup();
    k_jit_tls_clear();
    k_jit_resource_dir = NULL;
    return k_jit_status;
}
