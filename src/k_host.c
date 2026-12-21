/* Pure C11 minimal OS/ABI host bridge for the self-hosted K compiler (src/k).
   Zero C++ dependencies: compiled strictly as C11. Only irreducible OS/C-library
   primitives live here (TinyCC JIT, cute_spirv shader compiler, DAP subprocess
   pipes, OS file locks, inode stat, atomic directory exchange, compiler stack). */

#if !defined(_WIN32) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif

#include "k_host.h"
#include "build_paths.h"
#include "runtime_inline_c.inc"
#include "shaderc.h"
#include "libtcc.h"
#include "jit_runtime.h"

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _MSC_VER
#pragma warning(push, 0)
#elif defined(__GNUC__) || defined(__clang__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wsign-compare"
#pragma GCC diagnostic ignored "-Wmissing-field-initializers"
#endif
#include "subprocess.h"
#ifdef _MSC_VER
#pragma warning(pop)
#elif defined(__GNUC__) || defined(__clang__)
#pragma GCC diagnostic pop
#endif

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <fcntl.h>
#include <io.h>
#include <process.h>
#include <windows.h>
#else
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif
#ifdef __linux__
#include <linux/fs.h>
#include <sys/syscall.h>
#endif
#endif

#ifdef K_STAGE0_SEED
static const char *const k_blessed_table_c = "";
static const KHostBuiltinPackage k_builtin_packages_c[] = { { NULL, NULL, NULL, NULL } };
#else
#include "builtin_packages_c.h"
#endif

#if defined(_MSC_VER)
#define K_TLS __declspec(thread)
#else
#define K_TLS _Thread_local
#endif

/* --- Portable mutex helper (for file lock table) ---------------------------- */

#ifdef _WIN32
typedef SRWLOCK k_mutex_t;
#define K_HOST_MUTEX_INIT SRWLOCK_INIT
static void k_mutex_lock(k_mutex_t *m) { AcquireSRWLockExclusive(m); }
static void k_mutex_unlock(k_mutex_t *m) { ReleaseSRWLockExclusive(m); }
#else
typedef pthread_mutex_t k_mutex_t;
#define K_HOST_MUTEX_INIT PTHREAD_MUTEX_INITIALIZER
static void k_mutex_lock(k_mutex_t *m) { pthread_mutex_lock(m); }
static void k_mutex_unlock(k_mutex_t *m) { pthread_mutex_unlock(m); }
#endif

/* --- Dynamic byte buffer + thread-local reply/out/err buffers --------------- */

typedef struct KBuf {
    char *data;
    size_t len;
    size_t cap;
} KBuf;

static void kbuf_reserve(KBuf *b, size_t need) {
    if (need <= b->cap) return;
    if (need > SIZE_MAX / 2) abort();
    size_t ncap = b->cap ? b->cap * 2 : 256;
    while (ncap < need) {
        if (ncap > SIZE_MAX / 2) { ncap = need; break; }
        ncap *= 2;
    }
    char *p = (char *)realloc(b->data, ncap);
    if (!p) abort();
    b->data = p;
    b->cap = ncap;
}

static void kbuf_clear(KBuf *b) { b->len = 0; }

static void kbuf_append(KBuf *b, const void *src, size_t n) {
    if (n == 0) return;
    kbuf_reserve(b, b->len + n + 1);
    memcpy(b->data + b->len, src, n);
    b->len += n;
    b->data[b->len] = '\0';
}

static void kbuf_push(KBuf *b, char c) {
    kbuf_reserve(b, b->len + 2);
    b->data[b->len++] = c;
    b->data[b->len] = '\0';
}

static void kbuf_free(KBuf *b) {
    free(b->data);
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

static char *k_dup_slice(const uint8_t *data, int64_t len) {
    size_t n = len > 0 ? (size_t)len : 0;
    char *s = (char *)malloc(n + 1);
    if (!s) abort();
    if (n > 0) memcpy(s, data, n);
    s[n] = '\0';
    return s;
}

static char *k_dup_cstr(const char *src) {
    size_t n = src ? strlen(src) : 0;
    char *s = (char *)malloc(n + 1);
    if (!s) abort();
    if (n > 0) memcpy(s, src, n);
    s[n] = '\0';
    return s;
}

static K_TLS KBuf t_host_reply = { NULL, 0, 0 };
static K_TLS KBuf t_host_out = { NULL, 0, 0 };
static K_TLS uint64_t t_host_u64 = 0;
static K_TLS KBuf t_host_err = { NULL, 0, 0 };

static void k_reply_clear(void) { kbuf_clear(&t_host_reply); }
static void k_reply_set(const void *p, size_t n) {
    kbuf_clear(&t_host_reply);
    kbuf_append(&t_host_reply, p, n);
}
static void k_reply_set_cstr(const char *s) {
    kbuf_clear(&t_host_reply);
    if (s) kbuf_append(&t_host_reply, s, strlen(s));
}
static void k_reply_pack_cstr(const char *s) {
    if (s) kbuf_append(&t_host_reply, s, strlen(s));
    kbuf_push(&t_host_reply, '\0');
}
static void k_err_set_cstr(const char *s) {
    kbuf_clear(&t_host_err);
    if (s) kbuf_append(&t_host_err, s, strlen(s));
}

void k_host_get_out(const char **data_out, size_t *len_out) {
    *data_out = t_host_out.data ? t_host_out.data : "";
    *len_out = t_host_out.len;
}
void k_host_clear_out(void) { kbuf_clear(&t_host_out); }
uint64_t k_host_get_u64(void) { return t_host_u64; }

/* host_hooks.k passes addresses as u64 through extern ptr fn. Match those
   signatures at the call boundary and convert to pointers inside each hook. */
static void k_hh_host_set(uint64_t addr, int64_t n) {
    kbuf_clear(&t_host_out);
    if (n > 0 && addr) kbuf_append(&t_host_out, (const void *)(uintptr_t)addr, (size_t)n);
}
static void k_hh_host_set_u64(uint64_t val) { t_host_u64 = val; }
static int64_t k_hh_reply_len(void) { return (int64_t)t_host_reply.len; }
static void k_hh_reply_copy(uint64_t addr, int64_t n) {
    if (t_host_reply.len > 0 && addr && n >= 0 && (size_t)n >= t_host_reply.len)
        memcpy((void *)(uintptr_t)addr, t_host_reply.data, t_host_reply.len);
}
static int64_t k_hh_err_len(void) { return (int64_t)t_host_err.len; }
static void k_hh_err_copy(uint64_t addr, int64_t n) {
    if (t_host_err.len > 0 && addr && n >= 0 && (size_t)n >= t_host_err.len)
        memcpy((void *)(uintptr_t)addr, t_host_err.data, t_host_err.len);
}

/* --- Build metadata, blessed/builtin tables, stdio, exit -------------------- */

static const char *g_blessed_override = NULL;
static const char *g_host_argv0 = "k";

void k_host_set_blessed_override(const char *table) { g_blessed_override = table; }
const KHostBuiltinPackage *k_host_builtin_packages(void) { return k_builtin_packages_c; }
void k_host_set_argv0(const char *argv0) { if (argv0 && *argv0) g_host_argv0 = argv0; }

void k_host_set_binary_stdio(void) {
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
}

void k_host_fast_exit(int code) {
    fflush(stdout);
    fflush(stderr);
#if defined(K_COVERAGE_BUILD) && defined(__clang__)
    /* LSP and DAP bypass exit handlers while their stdin reader can block. */
    extern int __llvm_profile_write_file(void);
    __llvm_profile_write_file();
#endif
#ifdef _WIN32
    TerminateProcess(GetCurrentProcess(), (UINT)code);
#else
    _exit(code);
#endif
}

static void k_hh_version(void) { k_reply_set_cstr(k_compiler_version()); }

static void k_hh_build_paths(void) {
    k_reply_clear();
#ifdef K_STDLIB_PATH
    k_reply_pack_cstr(K_STDLIB_PATH);
#else
    k_reply_pack_cstr("");
#endif
#ifdef K_TCC_LIB_PATH
    k_reply_pack_cstr(K_TCC_LIB_PATH);
#else
    k_reply_pack_cstr("");
#endif
#ifdef K_COMPILER_EXT_LIB
    k_reply_pack_cstr(K_COMPILER_EXT_LIB);
#else
    k_reply_pack_cstr("");
#endif
#ifdef K_COMPILER_EXT_PKG_DIR
    k_reply_pack_cstr(K_COMPILER_EXT_PKG_DIR);
#else
    k_reply_pack_cstr("");
#endif
}

static void k_hh_builtin_blessed(void) {
    k_reply_set_cstr(g_blessed_override ? g_blessed_override : k_blessed_table_c);
}

static int64_t k_hh_builtin_count(void) {
    int64_t n = 0;
    while (k_builtin_packages_c[n].name) n++;
    return n;
}

static int64_t k_hh_builtin_info(int64_t idx) {
    int64_t n = k_hh_builtin_count();
    if (idx < 0 || idx >= n) return 0;
    const KHostBuiltinPackage *b = &k_builtin_packages_c[idx];
    k_reply_clear();
    k_reply_pack_cstr(b->name);
    k_reply_pack_cstr(b->srcdir ? b->srcdir : "");
    k_reply_pack_cstr(b->rspdir ? b->rspdir : "");
    k_reply_pack_cstr(b->symbols ? "1" : "0");
    return 1;
}

static void k_hh_set_binary_stdio(void) { k_host_set_binary_stdio(); }
static void k_hh_fast_exit(int64_t code) { k_host_fast_exit((int)code); }

/* --- Embedded runtime sources, exe path, inode path identity ---------------- */

static int64_t k_hh_runtime_file(uint64_t addr, int64_t n) {
    const void *p = (const void *)(uintptr_t)addr;
    k_reply_clear();
    for (size_t i = 0; k_runtime_files_c[i].name; i++) {
        const char *rn = k_runtime_files_c[i].name;
        if (strlen(rn) == (size_t)n && (n == 0 || memcmp(rn, p, (size_t)n) == 0)) {
            const KRuntimeChunk *cs = k_runtime_files_c[i].chunks;
            for (size_t c = 0; c < k_runtime_files_c[i].count; c++)
                kbuf_append(&t_host_reply, cs[c].text, cs[c].len);
            return 1;
        }
    }
    return 0;
}

#ifdef K_COVERAGE_BUILD
int k_host_fi(const char *tag) {
    const char *env = getenv("K_HOST_FI");
    return env && strcmp(env, tag) == 0;
}
#endif

static void k_hh_exe_path(void) {
    if (!k_host_fi("host.exe_fallback")) {
#ifdef _WIN32
        char path[4096];
        DWORD n = GetModuleFileNameA(NULL, path, (DWORD)sizeof path);
        if (n > 0 && n < sizeof path) { k_reply_set(path, (size_t)n); return; }
#elif defined(__linux__)
        char path[4096];
        ssize_t n = readlink("/proc/self/exe", path, sizeof path);
        if (n > 0 && (size_t)n < sizeof path) { k_reply_set(path, (size_t)n); return; }
#elif defined(__APPLE__)
        char path[4096];
        uint32_t sz = (uint32_t)sizeof path;
        if (_NSGetExecutablePath(path, &sz) == 0) {
            char *resolved = realpath(path, NULL);
            if (resolved) {
                k_reply_set_cstr(resolved);
                free(resolved);
                return;
            }
        }
#endif
    }
    k_reply_set_cstr(g_host_argv0);
}

static void k_hh_path_identity(uint64_t path_addr, int64_t path_n, int64_t include_ctime) {
    k_reply_clear();
    char *p = k_dup_slice((const uint8_t *)(uintptr_t)path_addr, path_n);
#ifdef _WIN32
    HANDLE h = CreateFileA(p, FILE_READ_ATTRIBUTES,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    free(p);
    if (h == INVALID_HANDLE_VALUE) {
        DWORD err = GetLastError();
        if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND) k_reply_set_cstr("missing");
        return;
    }
    BY_HANDLE_FILE_INFORMATION info;
    memset(&info, 0, sizeof info);
    BOOL ok = GetFileInformationByHandle(h, &info);
    CloseHandle(h);
    if (!ok) return;
    char buf[256];
    int n = snprintf(buf, sizeof buf, "%lu:%lu:%lu:%lu:%lu:%lu:%lu:%lu",
                     (unsigned long)info.dwVolumeSerialNumber,
                     (unsigned long)info.nFileIndexHigh, (unsigned long)info.nFileIndexLow,
                     (unsigned long)info.dwFileAttributes,
                     (unsigned long)info.nFileSizeHigh, (unsigned long)info.nFileSizeLow,
                     (unsigned long)info.ftLastWriteTime.dwHighDateTime,
                     (unsigned long)info.ftLastWriteTime.dwLowDateTime);
    if (include_ctime && n > 0 && (size_t)n < sizeof buf) {
        snprintf(buf + n, sizeof(buf) - (size_t)n, ":%lu:%lu",
                 (unsigned long)info.ftCreationTime.dwHighDateTime,
                 (unsigned long)info.ftCreationTime.dwLowDateTime);
    }
    k_reply_set_cstr(buf);
#else
    struct stat st;
    int rc = stat(p, &st);
    int err = errno;
    free(p);
    if (rc != 0) {
        if (err == ENOENT) k_reply_set_cstr("missing");
        return;
    }
#ifdef __APPLE__
    struct timespec mod = st.st_mtimespec;
    struct timespec chg = st.st_ctimespec;
#else
    struct timespec mod = st.st_mtim;
    struct timespec chg = st.st_ctim;
#endif
    char buf[256];
    int n = snprintf(buf, sizeof buf, "%lld:%llu:%u:%lld:%lld:%ld",
                     (long long)st.st_dev, (unsigned long long)st.st_ino,
                     (unsigned)st.st_mode, (long long)st.st_size,
                     (long long)mod.tv_sec, (long)mod.tv_nsec);
    if (include_ctime && n > 0 && (size_t)n < sizeof buf) {
        snprintf(buf + n, sizeof(buf) - (size_t)n, ":%lld:%ld",
                 (long long)chg.tv_sec, (long)chg.tv_nsec);
    }
    k_reply_set_cstr(buf);
#endif
}

/* --- OS FileLock / ExchangeDirectories / RenamePath ------------------------- */

typedef struct KLockSlot {
    int64_t id;
    intptr_t handle;
    struct KLockSlot *next;
} KLockSlot;

static k_mutex_t g_lk_mu = K_HOST_MUTEX_INIT;
static int64_t g_lk_next = 1;
static KLockSlot *g_lk_head = NULL;

static int64_t k_hh_lock_acquire(uint64_t path_addr, int64_t path_n, int64_t mode) {
    kbuf_clear(&t_host_err);
    char *p = k_dup_slice((const uint8_t *)(uintptr_t)path_addr, path_n);
    intptr_t handle = -1;
#ifdef _WIN32
    HANDLE h = CreateFileA(p, GENERIC_READ | GENERIC_WRITE,
                           FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD err = h == INVALID_HANDLE_VALUE ? GetLastError() : ERROR_SUCCESS;
    if (h != INVALID_HANDLE_VALUE) {
        OVERLAPPED ov;
        memset(&ov, 0, sizeof ov);
        DWORD flags = (mode == 1) ? 0 : LOCKFILE_EXCLUSIVE_LOCK;
        if (mode == 2) flags |= LOCKFILE_FAIL_IMMEDIATELY;
        if (LockFileEx(h, flags, 0, 1, 0, &ov)) {
            handle = (intptr_t)h;
        } else {
            err = GetLastError();
            CloseHandle(h);
            if (mode == 2 && err == ERROR_LOCK_VIOLATION) { free(p); return 0; }
        }
    }
    if (handle == -1) {
        char msg[1024];
        snprintf(msg, sizeof msg, "cannot lock %s (Windows error %u)", p, (unsigned)err);
        k_err_set_cstr(msg);
        free(p);
        return -1;
    }
#else
    int fd = open(p, O_CREAT | O_RDWR | O_CLOEXEC, 0666);
    if (fd >= 0) {
        int flags = (mode == 1) ? LOCK_SH : LOCK_EX;
        if (mode == 2) flags |= LOCK_NB;
        int rc;
        if (k_host_fi("host.lock_err")) {
            rc = -1;
            errno = EIO;
        } else {
            do { rc = flock(fd, flags); } while (rc < 0 && errno == EINTR);
        }
        if (rc == 0) {
            handle = (intptr_t)fd;
        } else {
            int err = errno;
            close(fd);
            if (mode == 2 && (err == EAGAIN || err == EWOULDBLOCK)) { free(p); return 0; }
            errno = err;
        }
    }
    if (handle == -1) {
        char msg[1024];
        snprintf(msg, sizeof msg, "cannot lock %s: %s", p, strerror(errno));
        k_err_set_cstr(msg);
        free(p);
        return -1;
    }
#endif
    free(p);
    KLockSlot *slot = (KLockSlot *)malloc(sizeof *slot);
    if (!slot) {
#ifdef _WIN32
        CloseHandle((HANDLE)handle);
#else
        close((int)handle);
#endif
        k_err_set_cstr("out of memory acquiring lock");
        return -1;
    }
    k_mutex_lock(&g_lk_mu);
    int64_t id = g_lk_next++;
    slot->id = id;
    slot->handle = handle;
    slot->next = g_lk_head;
    g_lk_head = slot;
    k_mutex_unlock(&g_lk_mu);
    return id;
}

static void k_lock_release_impl(int64_t handle_id, int close_os) {
    if (handle_id <= 0) return;
    intptr_t h = -1;
    k_mutex_lock(&g_lk_mu);
    KLockSlot **pp = &g_lk_head;
    while (*pp) {
        KLockSlot *cur = *pp;
        if (cur->id == handle_id) {
            *pp = cur->next;
            h = cur->handle;
            free(cur);
            break;
        }
        pp = &cur->next;
    }
    k_mutex_unlock(&g_lk_mu);
    if (close_os && h != -1) {
#ifdef _WIN32
        CloseHandle((HANDLE)h);
#else
        close((int)h);
#endif
    }
}

static void k_hh_lock_release(int64_t handle) { k_lock_release_impl(handle, 1); }
static void k_hh_lock_keep(int64_t handle) { k_lock_release_impl(handle, 0); }

static int64_t k_hh_exchange_dirs(uint64_t a_addr, int64_t al, uint64_t b_addr, int64_t bl) {
    kbuf_clear(&t_host_err);
    char *sa = k_dup_slice((const uint8_t *)(uintptr_t)a_addr, al);
    char *sb = k_dup_slice((const uint8_t *)(uintptr_t)b_addr, bl);
    int rc = 0;
#if defined(__linux__) && defined(SYS_renameat2)
    long r = syscall(SYS_renameat2, AT_FDCWD, sa, AT_FDCWD, sb, RENAME_EXCHANGE);
    if (r == 0) rc = 1;
    else if (errno == ENOSYS || errno == EINVAL || errno == EOPNOTSUPP || errno == EPERM) rc = 0;
    else { k_err_set_cstr(strerror(errno)); rc = -1; }
#elif defined(__APPLE__) && defined(RENAME_SWAP)
    int r = renamex_np(sa, sb, RENAME_SWAP);
    if (r == 0) rc = 1;
    else if (errno == ENOTSUP || errno == EINVAL) rc = 0;
    else { k_err_set_cstr(strerror(errno)); rc = -1; }
#else
    rc = 0;
#endif
    free(sa);
    free(sb);
    return (int64_t)rc;
}

static int64_t k_hh_rename(uint64_t a_addr, int64_t al, uint64_t b_addr, int64_t bl) {
    kbuf_clear(&t_host_err);
    char *sa = k_dup_slice((const uint8_t *)(uintptr_t)a_addr, al);
    char *sb = k_dup_slice((const uint8_t *)(uintptr_t)b_addr, bl);
#ifdef _WIN32
    int ok = 0;
    DWORD last_err = 0;
    for (int wait = 1;; wait *= 2) {
        if (MoveFileExA(sa, sb, MOVEFILE_REPLACE_EXISTING)) { ok = 1; break; }
        last_err = GetLastError();
        if ((last_err == ERROR_ACCESS_DENIED || last_err == ERROR_SHARING_VIOLATION) && wait <= 1024) {
            Sleep((DWORD)wait);
            continue;
        }
        break;
    }
    if (!ok) {
        char msg[128];
        snprintf(msg, sizeof msg, "Windows error %u", (unsigned)last_err);
        k_err_set_cstr(msg);
    }
#else
    int ok = rename(sa, sb) == 0;
    if (!ok) k_err_set_cstr(strerror(errno));
#endif
    free(sa);
    free(sb);
    return ok ? 1 : 0;
}

/* --- Compiler stack runner (64MB/128MB thread) & stack-floor guard ---------- */

/* GCC and MSVC Debug builds use more native stack per typechecking call. */
#if !defined(NDEBUG) && (defined(_MSC_VER) || defined(K_COVERAGE_BUILD) || \
                        (defined(__GNUC__) && !defined(__clang__)))
#define K_HOST_COMPILER_STACK ((size_t)128 << 20)
#else
#define K_HOST_COMPILER_STACK ((size_t)64 << 20)
#endif
#define K_HOST_STACK_HEADROOM ((size_t)4 << 20)

static K_TLS uintptr_t t_k_host_stack_floor = 0;

void k_host_set_stack_floor(uintptr_t floor) { t_k_host_stack_floor = floor; }

static uintptr_t k_host_current_sp(void) {
#ifdef _MSC_VER
    return (uintptr_t)_AddressOfReturnAddress();
#else
    return (uintptr_t)__builtin_frame_address(0);
#endif
}

static int64_t k_hh_stack_low(void) {
    if (t_k_host_stack_floor == 0) return 0;
    return k_host_current_sp() < t_k_host_stack_floor ? 1 : 0;
}

typedef struct KStackRunCtx {
    int (*fn)(void *);
    void *arg;
    int rc;
} KStackRunCtx;

static void k_stack_run_body(KStackRunCtx *c) {
    uintptr_t sp = k_host_current_sp();
    uintptr_t lim = K_HOST_COMPILER_STACK - K_HOST_STACK_HEADROOM;
    t_k_host_stack_floor = sp > lim ? (sp - lim) : 0;
    c->rc = c->fn(c->arg);
    kbuf_free(&t_host_reply);
    kbuf_free(&t_host_out);
    kbuf_free(&t_host_err);
}

#ifdef _WIN32
static unsigned __stdcall k_stack_thread_fn(void *vp) { k_stack_run_body((KStackRunCtx *)vp); return 0; }
#else
static void *k_stack_thread_fn(void *vp) { k_stack_run_body((KStackRunCtx *)vp); return NULL; }
#endif

int k_host_run_on_compiler_stack(int (*fn)(void *), void *arg) {
    KStackRunCtx c = { fn, arg, 0 };
#ifdef _WIN32
    HANDLE h = (HANDLE)_beginthreadex(NULL, (unsigned)K_HOST_COMPILER_STACK, k_stack_thread_fn,
                                      &c, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (!h) return fn(arg);
    WaitForSingleObject(h, INFINITE);
    CloseHandle(h);
#else
    pthread_attr_t attr;
    pthread_t th;
    if (pthread_attr_init(&attr) != 0) return fn(arg);
    int failed = pthread_attr_setstacksize(&attr, K_HOST_COMPILER_STACK) != 0 ||
                 pthread_create(&th, &attr, k_stack_thread_fn, &c) != 0;
    pthread_attr_destroy(&attr);
    if (failed) return fn(arg);
    pthread_join(th, NULL);
#endif
    return c.rc;
}

/* --- Thin uncached wrapper around 3rd-party cute_spirv (cache is in K) ------ */

static int64_t k_hh_compile_shader_raw(uint64_t source_addr, int64_t sl,
                                       uint64_t path_addr, int64_t pl, int64_t stage) {
    char *src_s = k_dup_slice((const uint8_t *)(uintptr_t)source_addr, sl);
    char *path_s = k_dup_slice((const uint8_t *)(uintptr_t)path_addr, pl);
    k_shaderc_result r = k_shaderc_compile(src_s, path_s, (int)stage);
    free(src_s);
    free(path_s);
    if (!r.blob) {
        k_reply_set_cstr(r.error ? r.error : "shader compilation failed");
        k_shaderc_free(&r);
        return 0;
    }
    k_reply_set(r.blob, r.size);
    k_shaderc_free(&r);
    return 1;
}

/* --- TinyCC JIT launcher (dylib symbol loading lives in pure K) ------------- */

typedef struct KJitSym {
    char *name;
    const void *addr;
} KJitSym;

typedef struct KJitFnPair {
    char *cname;
    char *kname;
} KJitFnPair;

typedef struct KJitLaunch {
    int active;
    char *csrc;
    char *libpath;
    char *progname;
    char **progargs;
    size_t progarg_count;
    KJitSym *syms;
    size_t sym_count;
    size_t sym_cap;
    KJitFnPair *debug_fns;
    size_t debug_fn_count;
    int is_debug;
} KJitLaunch;

static KJitLaunch g_jit_launch = { 0 };

static void k_jit_push_sym(const char *name, const void *addr) {
    if (g_jit_launch.sym_count >= g_jit_launch.sym_cap) {
        size_t nc = g_jit_launch.sym_cap ? g_jit_launch.sym_cap * 2 : 64;
        KJitSym *ns = (KJitSym *)realloc(g_jit_launch.syms, nc * sizeof(KJitSym));
        if (!ns) abort();
        g_jit_launch.syms = ns;
        g_jit_launch.sym_cap = nc;
    }
    g_jit_launch.syms[g_jit_launch.sym_count].name = k_dup_cstr(name);
    g_jit_launch.syms[g_jit_launch.sym_count].addr = addr;
    g_jit_launch.sym_count++;
}

static void k_hh_jit_clear(void) {
    free(g_jit_launch.csrc);
    free(g_jit_launch.libpath);
    free(g_jit_launch.progname);
    for (size_t i = 0; i < g_jit_launch.progarg_count; i++) free(g_jit_launch.progargs[i]);
    free(g_jit_launch.progargs);
    for (size_t i = 0; i < g_jit_launch.sym_count; i++) free(g_jit_launch.syms[i].name);
    free(g_jit_launch.syms);
    for (size_t i = 0; i < g_jit_launch.debug_fn_count; i++) {
        free(g_jit_launch.debug_fns[i].cname);
        free(g_jit_launch.debug_fns[i].kname);
    }
    free(g_jit_launch.debug_fns);
    memset(&g_jit_launch, 0, sizeof g_jit_launch);
}

static void k_hh_jit_add_builtin(int64_t idx) {
    int64_t n = k_hh_builtin_count();
    if (idx < 0 || idx >= n) return;
    const KHostBuiltinPackage *b = &k_builtin_packages_c[idx];
    if (!b->symbols) return;
    for (const KHostSymbol *e = b->symbols(); e && e->name; e++)
        k_jit_push_sym(e->name, e->addr);
}

static void k_hh_jit_add_sym(uint64_t name_addr, int64_t nl, uint64_t addr) {
    char *nm = k_dup_slice((const uint8_t *)(uintptr_t)name_addr, nl);
    k_jit_push_sym(nm, (const void *)(uintptr_t)addr);
    free(nm);
}

static void k_hh_jit_prepare(uint64_t csrc_addr, int64_t cl, uint64_t lib_addr, int64_t ll,
                             uint64_t program_addr, int64_t pl, uint64_t args_addr, int64_t al,
                             uint64_t debug_addr, int64_t dl, int64_t is_debug) {
    const uint8_t *ap = (const uint8_t *)(uintptr_t)args_addr;
    const uint8_t *dp = (const uint8_t *)(uintptr_t)debug_addr;
    free(g_jit_launch.csrc); g_jit_launch.csrc = k_dup_slice((const uint8_t *)(uintptr_t)csrc_addr, cl);
    free(g_jit_launch.libpath); g_jit_launch.libpath = k_dup_slice((const uint8_t *)(uintptr_t)lib_addr, ll);
    free(g_jit_launch.progname); g_jit_launch.progname = k_dup_slice((const uint8_t *)(uintptr_t)program_addr, pl);
    g_jit_launch.is_debug = is_debug != 0;

    for (size_t i = 0; i < g_jit_launch.progarg_count; i++) free(g_jit_launch.progargs[i]);
    free(g_jit_launch.progargs);
    g_jit_launch.progargs = NULL;
    g_jit_launch.progarg_count = 0;

    size_t acap = 0;
    int64_t pos = 0;
    while (pos < al) {
        const uint8_t *z = (const uint8_t *)memchr(ap + pos, 0, (size_t)(al - pos));
        if (!z) break;
        int64_t slen = (int64_t)(z - (ap + pos));
        if (g_jit_launch.progarg_count >= acap) {
            acap = acap ? acap * 2 : 8;
            char **na = (char **)realloc(g_jit_launch.progargs, acap * sizeof(char *));
            if (!na) abort();
            g_jit_launch.progargs = na;
        }
        g_jit_launch.progargs[g_jit_launch.progarg_count++] = k_dup_slice(ap + pos, slen);
        pos += slen + 1;
    }

    for (size_t i = 0; i < g_jit_launch.debug_fn_count; i++) {
        free(g_jit_launch.debug_fns[i].cname);
        free(g_jit_launch.debug_fns[i].kname);
    }
    free(g_jit_launch.debug_fns);
    g_jit_launch.debug_fns = NULL;
    g_jit_launch.debug_fn_count = 0;

    size_t dcap = 0;
    pos = 0;
    while (pos < dl) {
        const uint8_t *z1 = (const uint8_t *)memchr(dp + pos, 0, (size_t)(dl - pos));
        if (!z1) break;
        int64_t l1 = (int64_t)(z1 - (dp + pos));
        int64_t p2 = pos + l1 + 1;
        if (p2 > dl) break;
        const uint8_t *z2 = (const uint8_t *)memchr(dp + p2, 0, (size_t)(dl - p2));
        if (!z2) break;
        int64_t l2 = (int64_t)(z2 - (dp + p2));
        if (g_jit_launch.debug_fn_count >= dcap) {
            dcap = dcap ? dcap * 2 : 16;
            KJitFnPair *nd = (KJitFnPair *)realloc(g_jit_launch.debug_fns, dcap * sizeof(KJitFnPair));
            if (!nd) abort();
            g_jit_launch.debug_fns = nd;
        }
        g_jit_launch.debug_fns[g_jit_launch.debug_fn_count].cname = k_dup_slice(dp + pos, l1);
        g_jit_launch.debug_fns[g_jit_launch.debug_fn_count].kname = k_dup_slice(dp + p2, l2);
        g_jit_launch.debug_fn_count++;
        pos = p2 + l2 + 1;
    }
    g_jit_launch.active = 1;
}

static void k_jit_diag_cb(void *opaque, const char *msg) {
    KBuf *b = (KBuf *)opaque;
    if (msg) kbuf_append(b, msg, strlen(msg));
    kbuf_push(b, '\n');
}

typedef struct KJitBtCtx {
    int printed_header;
    int shown;
} KJitBtCtx;

static const char *k_jit_lookup_kname(const char *fn) {
    if (!fn || !*fn) return NULL;
    const char *stripped = fn[0] == '_' ? fn + 1 : fn;
    for (size_t i = 0; i < g_jit_launch.debug_fn_count; i++) {
        const char *cn = g_jit_launch.debug_fns[i].cname;
        if (strcmp(cn, fn) == 0 || strcmp(cn, stripped) == 0) return g_jit_launch.debug_fns[i].kname;
    }
    return NULL;
}

static int k_jit_bt_cb(void *opaque, void *pc, const char *file, int line,
                       const char *func, const char *msg) {
    (void)pc;
    KJitBtCtx *ctx = (KJitBtCtx *)opaque;
    if (msg && *msg) {
        const char *m = msg;
        if (strncmp(m, "RUNTIME ERROR: ", 15) == 0) m += 15;
        fprintf(stderr, "klang runtime error: %s\n", m);
    }
    if ((!file || !*file) && (!func || !*func)) return ctx->shown == 0 ? 1 : 0;
    const char *raw = func ? func : "";
    const char *stripped = raw[0] == '_' ? raw + 1 : raw;
    if (strcmp(raw, "main") == 0 || strcmp(raw, "_main") == 0) return 0;
    const char *kn = k_jit_lookup_kname(raw);
    if (!kn && file && strcmp(file, "<k-generated>") == 0) return 1;
    const char *display = kn ? kn : (*raw ? raw : "???");
    if (!ctx->printed_header) {
        fputs("stack backtrace:\n", stderr);
        ctx->printed_header = 1;
    }
    const char *tag = ctx->shown == 0 ? "at" : "by";
    fprintf(stderr, "  %s %s", tag, display);
    if (file && *file && line > 0) fprintf(stderr, " (%s:%d)", file, line);
    fputc('\n', stderr);
    fflush(stderr);
    ctx->shown++;
    if (strcmp(display, "main") == 0 || strcmp(raw, "main_g") == 0 || strcmp(stripped, "main_g") == 0)
        return 0;
    return 1;
}

static void k_jit_rt_bt_hook(void *fp, void *ip) { tcc_backtrace_from(fp, ip, NULL); }

typedef struct KJitCompileCtx {
    TCCState *state;
    KBuf err;
} KJitCompileCtx;

static int k_jit_compile_worker(void *vp) {
    KJitCompileCtx *cc = (KJitCompileCtx *)vp;
    KBuf diags = { NULL, 0, 0 };
    TCCState *s = tcc_new();
    if (!s) { kbuf_append(&cc->err, "libtcc: out of memory", 21); return 1; }
    tcc_set_error_func(s, &diags, k_jit_diag_cb);
    tcc_set_lib_path(s, g_jit_launch.libpath);
    tcc_set_options(s, "-nostdinc -nostdlib -Wl,-nostdlib");
    if (g_jit_launch.is_debug) tcc_set_options(s, "-bt64");

    size_t lplen = strlen(g_jit_launch.libpath);
    char *inc1 = k_host_fi("host.jit.inc_oom") ? NULL : (char *)malloc(lplen + 32);
    char *inc2 = (char *)malloc(lplen + 32);
    char *sup = (char *)malloc(lplen + 32);
    if (!inc1 || !inc2 || !sup) {
        free(inc1); free(inc2); free(sup);
        tcc_delete(s);
        free(diags.data);
        kbuf_append(&cc->err, "libtcc: out of memory", 21);
        return 1;
    }
    snprintf(inc1, lplen + 32, "%s/klang/include", g_jit_launch.libpath);
    snprintf(inc2, lplen + 32, "%s/include", g_jit_launch.libpath);
#ifdef _WIN32
    snprintf(sup, lplen + 32, "%s/lib/libtcc1.a", g_jit_launch.libpath);
#else
    snprintf(sup, lplen + 32, "%s/libtcc1.a", g_jit_launch.libpath);
#endif
    tcc_add_sysinclude_path(s, inc1);
    tcc_add_sysinclude_path(s, inc2);
    free(inc1);
    free(inc2);

    const char *fail_what = NULL;
    if (tcc_set_output_type(s, TCC_OUTPUT_MEMORY) < 0) fail_what = "cannot target memory";
    if (!fail_what) {
        for (const KlangJitSymbol *p = k_jit_symbols(); p && p->name; ++p)
            tcc_add_symbol(s, p->name, p->address);
        for (size_t i = 0; i < g_jit_launch.sym_count; i++)
            tcc_add_symbol(s, g_jit_launch.syms[i].name, g_jit_launch.syms[i].addr);
        if (tcc_compile_string(s, g_jit_launch.csrc) < 0) fail_what = "compiling the generated C failed";
        else if (tcc_add_file(s, sup) < 0) fail_what = "loading compiler support failed";
        else if (tcc_relocate(s) < 0) fail_what = "relocating the generated C failed";
    }
    free(sup);
    if (fail_what) {
        kbuf_append(&cc->err, "libtcc: ", 8);
        kbuf_append(&cc->err, fail_what, strlen(fail_what));
        kbuf_push(&cc->err, '\n');
        kbuf_append(&cc->err, diags.data, diags.len);
        tcc_delete(s);
        kbuf_free(&diags);
        return 1;
    }
    tcc_set_error_func(s, NULL, NULL);
    kbuf_free(&diags);
    cc->state = s;
    return 0;
}

int k_host_execute_pending_jit(void) {
    if (!g_jit_launch.active) return 1;
    KJitCompileCtx cc = { NULL, { NULL, 0, 0 } };
    if (k_host_run_on_compiler_stack(k_jit_compile_worker, &cc) != 0 || !cc.state) {
        if (cc.err.len > 0) fwrite(cc.err.data, 1, cc.err.len, stderr);
        kbuf_free(&cc.err);
        k_hh_jit_clear();
        return 1;
    }
    kbuf_free(&cc.err);
    TCCState *s = cc.state;
    int (*entry)(int, char **) = (int (*)(int, char **))tcc_get_symbol(s, "main");
    void (*cleanup)(void) = (void (*)(void))tcc_get_symbol(s, "k_jit_cleanup");
    if (!entry || !cleanup) {
        fprintf(stderr, "libtcc: cannot find the program entry points\n");
        tcc_delete(s);
        k_hh_jit_clear();
        return 1;
    }

    const char *res_dir = "./";
    KBuf res_b = { NULL, 0, 0 };
#ifdef _WIN32
    char abs_buf[4096];
    DWORD fn_len = GetFullPathNameA(g_jit_launch.progname, (DWORD)sizeof abs_buf, abs_buf, NULL);
    if (fn_len > 0 && fn_len < sizeof abs_buf) {
        for (DWORD i = 0; i < fn_len; i++) if (abs_buf[i] == '\\') abs_buf[i] = '/';
        char *sl = strrchr(abs_buf, '/');
        if (sl) {
            kbuf_append(&res_b, abs_buf, (size_t)(sl - abs_buf) + 1);
            res_dir = res_b.data;
        }
    }
#else
    char cwd_buf[4096];
    if (g_jit_launch.progname[0] == '/') {
        kbuf_append(&res_b, g_jit_launch.progname, strlen(g_jit_launch.progname));
    } else if (getcwd(cwd_buf, sizeof cwd_buf)) {
        kbuf_append(&res_b, cwd_buf, strlen(cwd_buf));
        kbuf_push(&res_b, '/');
        kbuf_append(&res_b, g_jit_launch.progname, strlen(g_jit_launch.progname));
    }
    if (res_b.len > 0) {
        char *sl = strrchr(res_b.data, '/');
        if (sl) {
            res_b.len = (size_t)(sl - res_b.data) + 1;
            res_b.data[res_b.len] = '\0';
            res_dir = res_b.data;
        }
    }
#endif

    size_t argc = 1 + g_jit_launch.progarg_count;
    char **argv = (char **)malloc((argc + 1) * sizeof(char *));
    if (!argv) abort();
    argv[0] = k_dup_cstr(g_jit_launch.progname);
    for (size_t i = 0; i < g_jit_launch.progarg_count; i++)
        argv[i + 1] = k_dup_cstr(g_jit_launch.progargs[i]);
    argv[argc] = NULL;

    KJitBtCtx bt_ctx = { 0, 0 };
    if (g_jit_launch.is_debug) {
        tcc_set_backtrace_func(s, &bt_ctx, k_jit_bt_cb);
        k_jit_set_backtrace_hook(k_jit_rt_bt_hook);
    }
    int code = k_jit_run(entry, cleanup, (int)argc, argv, res_dir);
    if (g_jit_launch.is_debug) {
        k_jit_set_backtrace_hook(NULL);
        tcc_set_backtrace_func(s, NULL, NULL);
    }
    for (size_t i = 0; i < argc; i++) free(argv[i]);
    free(argv);
    kbuf_free(&res_b);
    tcc_delete(s);
    k_hh_jit_clear();
    return code;
}

/* --- DAP Transport (interactive 3-pipe subprocess_s bridge to lldb-dap) ----- */

/* --- Thin 3-pipe subprocess bridge for pure-K src/k/dap_io.k ---------------- */

static struct subprocess_s g_dap_proc;
static int g_dap_proc_live = 0;

static void k_hh_dap_proc_terminate(void);
static void k_hh_dap_proc_join_destroy(void);

static int64_t k_hh_dap_proc_spawn(uint64_t path_addr, int64_t pl) {
    if (g_dap_proc_live) {
        k_hh_dap_proc_terminate();
        k_hh_dap_proc_join_destroy();
    }
    char *exe = k_dup_slice((const uint8_t *)(uintptr_t)path_addr, pl);
    const char *argv[2] = { exe, NULL };
    int opts = subprocess_option_inherit_environment |
               subprocess_option_search_user_path |
               subprocess_option_enable_async |
               subprocess_option_no_window;
    memset(&g_dap_proc, 0, sizeof g_dap_proc);
    if (subprocess_create_ex(argv, opts, NULL, NULL, &g_dap_proc) != 0) {
        char msg[512];
#ifdef _WIN32
        snprintf(msg, sizeof msg, "cannot start %s (Windows error %u)", exe, (unsigned)GetLastError());
#else
        snprintf(msg, sizeof msg, "cannot start %s: %s", exe, strerror(errno));
#endif
        k_reply_set_cstr(msg);
        free(exe);
        return 0;
    }
    free(exe);
    setvbuf(g_dap_proc.stdin_file, NULL, _IONBF, 0);
    g_dap_proc_live = 1;
    return 1;
}

static int64_t k_hh_dap_proc_read_stdout(uint64_t addr, int64_t cap) {
    if (!g_dap_proc_live || !addr || cap <= 0) return 0;
    unsigned want = cap > (int64_t)UINT_MAX ? UINT_MAX : (unsigned)cap;
    return (int64_t)subprocess_read_stdout(&g_dap_proc, (char *)(uintptr_t)addr, want);
}

static int64_t k_hh_dap_proc_read_stderr(uint64_t addr, int64_t cap) {
    if (!g_dap_proc_live || !addr || cap <= 0) return 0;
    unsigned want = cap > (int64_t)UINT_MAX ? UINT_MAX : (unsigned)cap;
    return (int64_t)subprocess_read_stderr(&g_dap_proc, (char *)(uintptr_t)addr, want);
}

static int64_t k_hh_dap_proc_write_stdin(uint64_t addr, int64_t len) {
    if (!g_dap_proc_live || !g_dap_proc.stdin_file || len < 0 || (len > 0 && !addr)) return 0;
    const void *buf = (const void *)(uintptr_t)addr;
    size_t n = (size_t)len;
#ifndef _WIN32
    /* A debugger can close its pipe between the EOF check and the write.
       Handle EPIPE on this thread without changing signal handling in children. */
    sigset_t blocked, previous, pending;
    sigemptyset(&blocked);
    sigaddset(&blocked, SIGPIPE);
    if (pthread_sigmask(SIG_BLOCK, &blocked, &previous) != 0) return 0;
    int was_pending = sigpending(&pending) == 0 && sigismember(&pending, SIGPIPE) == 1;
#endif
    int wrote = (n == 0 || fwrite(buf, 1, n, g_dap_proc.stdin_file) == n) &&
                fflush(g_dap_proc.stdin_file) == 0;
#ifndef _WIN32
    if (!wrote && !was_pending && sigpending(&pending) == 0 && sigismember(&pending, SIGPIPE) == 1) {
        int signum;
        sigwait(&blocked, &signum);
    }
    pthread_sigmask(SIG_SETMASK, &previous, NULL);
#endif
    return wrote;
}

static void k_hh_dap_proc_terminate(void) {
    if (!g_dap_proc_live) return;
    if (g_dap_proc.stdin_file) {
        fclose(g_dap_proc.stdin_file);
        g_dap_proc.stdin_file = NULL;
    }
    subprocess_terminate(&g_dap_proc);
}

static void k_hh_dap_proc_join_destroy(void) {
    if (!g_dap_proc_live) return;
    int code = 0;
    subprocess_join(&g_dap_proc, &code);
    subprocess_destroy(&g_dap_proc);
    g_dap_proc_live = 0;
}

/* --- Exported 33-slot C-ABI table bound into pure-K src/k/host_hooks.k ------ */

uint64_t k_host_api_table(void) {
    static uint64_t tbl[33];
    static int init = 0;
    if (!init) {
        tbl[0]  = (uint64_t)(uintptr_t)k_hh_host_set;
        tbl[1]  = (uint64_t)(uintptr_t)k_hh_host_set_u64;
        tbl[2]  = (uint64_t)(uintptr_t)k_hh_reply_len;
        tbl[3]  = (uint64_t)(uintptr_t)k_hh_reply_copy;
        tbl[4]  = (uint64_t)(uintptr_t)k_hh_err_len;
        tbl[5]  = (uint64_t)(uintptr_t)k_hh_err_copy;
        tbl[6]  = (uint64_t)(uintptr_t)k_hh_version;
        tbl[7]  = (uint64_t)(uintptr_t)k_hh_build_paths;
        tbl[8]  = (uint64_t)(uintptr_t)k_hh_builtin_blessed;
        tbl[9]  = (uint64_t)(uintptr_t)k_hh_builtin_count;
        tbl[10] = (uint64_t)(uintptr_t)k_hh_builtin_info;
        tbl[11] = (uint64_t)(uintptr_t)k_hh_set_binary_stdio;
        tbl[12] = (uint64_t)(uintptr_t)k_hh_fast_exit;
        tbl[13] = (uint64_t)(uintptr_t)k_hh_runtime_file;
        tbl[14] = (uint64_t)(uintptr_t)k_hh_exe_path;
        tbl[15] = (uint64_t)(uintptr_t)k_hh_path_identity;
        tbl[16] = (uint64_t)(uintptr_t)k_hh_lock_acquire;
        tbl[17] = (uint64_t)(uintptr_t)k_hh_lock_release;
        tbl[18] = (uint64_t)(uintptr_t)k_hh_lock_keep;
        tbl[19] = (uint64_t)(uintptr_t)k_hh_exchange_dirs;
        tbl[20] = (uint64_t)(uintptr_t)k_hh_rename;
        tbl[21] = (uint64_t)(uintptr_t)k_hh_stack_low;
        tbl[22] = (uint64_t)(uintptr_t)k_hh_compile_shader_raw;
        tbl[23] = (uint64_t)(uintptr_t)k_hh_jit_clear;
        tbl[24] = (uint64_t)(uintptr_t)k_hh_jit_add_builtin;
        tbl[25] = (uint64_t)(uintptr_t)k_hh_jit_add_sym;
        tbl[26] = (uint64_t)(uintptr_t)k_hh_jit_prepare;
        tbl[27] = (uint64_t)(uintptr_t)k_hh_dap_proc_spawn;
        tbl[28] = (uint64_t)(uintptr_t)k_hh_dap_proc_read_stdout;
        tbl[29] = (uint64_t)(uintptr_t)k_hh_dap_proc_read_stderr;
        tbl[30] = (uint64_t)(uintptr_t)k_hh_dap_proc_write_stdin;
        tbl[31] = (uint64_t)(uintptr_t)k_hh_dap_proc_terminate;
        tbl[32] = (uint64_t)(uintptr_t)k_hh_dap_proc_join_destroy;
        init = 1;
    }
    return (uint64_t)(uintptr_t)tbl;
}
