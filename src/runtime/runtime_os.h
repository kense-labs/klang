/* K runtime: the OS primitives behind stdlib/os.k (spec §7.10),
   and std's slice_pool's span tree, as runtime_ext.h declares them, which
   this follows. */

#include <stdbool.h>
#include <time.h>
#ifndef _WIN32
#include <errno.h>
#include <fcntl.h>
#ifdef O_CLOEXEC
#define K_O_CLOEXEC O_CLOEXEC
#else
#define K_O_CLOEXEC 0
#endif
#include <dirent.h>
#ifndef __wasi__
#include <dlfcn.h>
#include <poll.h>
#include <sys/time.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <termios.h>
#include <sys/ioctl.h>
#include <signal.h>
#include <sys/utsname.h>
#include <sys/statvfs.h>
#endif
#include <limits.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <sys/event.h>
#include <sys/sysctl.h>
#include <mach/mach.h>
#include <mach/mach_host.h>
#endif
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
#include <sys/event.h>
#endif
#if defined(__APPLE__) || defined(__linux__)
#include <sys/random.h>
#endif
#ifdef __linux__
#include <sys/vfs.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/syscall.h>
#if defined(__aarch64__)
#include <sys/auxv.h>
#endif
#endif
#ifndef __wasi__
static int k_posix_pipe_cloexec(int p[2], int nonblock) {
    p[0] = p[1] = -1;
#if defined(__linux__) && defined(SYS_pipe2) && defined(O_CLOEXEC)
    int fl = O_CLOEXEC | (nonblock ? O_NONBLOCK : 0);
    if (!k_rt_fi("rt.os.pipe2_fb") && syscall(SYS_pipe2, p, fl) == 0) return 0;
#endif
    if (pipe(p) != 0) { p[0] = p[1] = -1; return -1; }
    for (int i = 0; i < 2; i++) {
        int fdfl = fcntl(p[i], F_GETFD);
        if (fdfl >= 0) (void)fcntl(p[i], F_SETFD, fdfl | FD_CLOEXEC);
        if (nonblock) {
            int sfl = fcntl(p[i], F_GETFL);
            if (sfl >= 0) (void)fcntl(p[i], F_SETFL, sfl | O_NONBLOCK);
        }
    }
    return 0;
}
#endif
#endif

/* Paths are UTF-8 on every platform, and reach the C APIs NUL-terminated in
   a buffer of K_OS_PATH_MAX characters. A path that would not fit, that
   holds a NUL byte (where C would end it) or, on Windows, that is not UTF-8
   is refused: cut short or read another way, it could name another file. */
#define K_OS_PATH_MAX 4096

#ifdef _WIN32
/* Windows names files in UTF-16, which its wide APIs take as it is; the
   narrow ones read their bytes in the ANSI code page. */
typedef wchar_t k_os_char;
#define k_os_fopen(p, mode) _wfopen(p, L##mode)
/* Vista's; TinyCC's winnls.h predates it. */
#ifndef WC_ERR_INVALID_CHARS
#define WC_ERR_INVALID_CHARS 0x80
#endif
#else
typedef char k_os_char;
#define k_os_fopen(p, mode) fopen(p, mode)
#endif

/* The native form of a path, or of an environment variable's name, in buf
   (K_OS_PATH_MAX characters): its length, or -1 where it is refused. */
static int k_os_native(sl_u8 s, k_os_char *buf) {
    if (s.len <= 0 || s.len >= K_OS_PATH_MAX || memchr(s.data, 0, (size_t)s.len))
        return -1;
    int n = (int)s.len;
#ifdef _WIN32
    /* A UTF-16 path has no more units than its UTF-8 form has bytes. */
    if (n > 0) {
        n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)s.data, n, buf,
                                K_OS_PATH_MAX - 1);
        if (n == 0) return -1;
    }
#else
    k_memcpy(buf, s.data, (size_t)n);
#endif
    buf[n] = 0;
    return n;
}

#ifdef _WIN32
/* Appends n UTF-16 units as UTF-8; where they are not valid UTF-16, appends
   nothing and returns 0. */
static int k_os_append_wide(k_rref out, const wchar_t *w, int n) {
    if (n <= 0) return 1;
    int k = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w, n, NULL, 0, NULL, NULL);
    char *s = k > 0 ? (char *)malloc((size_t)k) : NULL;
    int ok = s && WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w, n, s, k, NULL, NULL) == k;
    if (ok) k_bld_append(out, s, k);
    free(s);
    return ok;
}

/* Moves `from` to `to`, replacing `to` if there is one, in one step.
   Another process, such as a virus scanner reading a file just written, can
   hold either open for a moment: while `to` is open anywhere it cannot be
   replaced (ERROR_ACCESS_DENIED), nor `from` moved while it is open without
   delete sharing (ERROR_SHARING_VIOLATION). Those failures are tried again
   for about a second, unless `to` is a directory or read-only, which no
   wait changes. */
static int k_os_replace(const wchar_t *from, const wchar_t *to) {
    for (DWORD wait = 0;; wait = wait ? wait * 2 : 1) {
        if (MoveFileExW(from, to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return 1;
        DWORD e = GetLastError(), a = GetFileAttributesW(to);
        if ((e != ERROR_ACCESS_DENIED && e != ERROR_SHARING_VIOLATION) || wait > 512 ||
            (a != INVALID_FILE_ATTRIBUTES && (a & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_READONLY))))
            return 0;
        Sleep(wait);
    }
}
#else
/* An fsync that reaches the disk: on macOS a plain one stops at the drive's
   cache. */
static int k_os_fsync(int fd) {
    #ifdef F_FULLFSYNC
        if (!k_rt_fi("rt.os.fullfsync") && fcntl(fd, F_FULLFSYNC) == 0) return 1;
    #endif
    return fsync(fd) == 0;
}

/* A rename is on the disk once the directory holding the new name is (what
   MOVEFILE_WRITE_THROUGH waits for on Windows). Best effort: the rename has
   happened either way. */
static void k_os_sync_dir(const char *path) {
    char dir[K_OS_PATH_MAX];
    const char *slash = strrchr(path, '/');
    size_t n = slash ? (size_t)(slash - path) : 0;
    if (slash && n == 0) n = 1;
    if (n) memcpy(dir, path, n);
    else dir[n++] = '.';
    dir[n] = 0;
    int fd = open(dir, O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return;
    k_os_fsync(fd);
    close(fd);
}
#endif

K_API int64_t k_os_clock_ns(void);

static int64_t k_os_deadline_ns(int64_t timeout_ms) {
    if (timeout_ms <= 0) return 0;
    int64_t now = k_os_clock_ns();
    if (timeout_ms > (INT64_MAX - now) / 1000000LL) return INT64_MAX;
    return now + timeout_ms * 1000000LL;
}

/* What a native path names: 0 nothing that can be reached, 1 something
   other than a directory, 2 a directory. */
static int k_os_kind(const k_os_char *p) {
#ifdef _WIN32
    DWORD a = GetFileAttributesW(p);
    if (a == INVALID_FILE_ATTRIBUTES) return 0;
    return (a & FILE_ATTRIBUTE_DIRECTORY) ? 2 : 1;
#else
    struct stat st;
    if (stat(p, &st) != 0) return 0;
    return S_ISDIR(st.st_mode) ? 2 : 1;
#endif
}

#ifndef _WIN32
/* Bytes the kernel can write without reaching a data stack guard page. */
static size_t k_os_read_room(k_rref out) {
    uintptr_t top = (uintptr_t)out.stk->top;
    for (long i = 0; i < k_nregions; i++) {
        const k_region *r = &k_regions[i];
        if (r->stack != out.stk) continue;
        uintptr_t base = (uintptr_t)r->base;
        if (top < base || top - base > r->usable) break;
        size_t room = r->usable - (top - base);
        uint64_t lenroom = (uint64_t)(INT64_MAX - out.hdr->len);
        return room > lenroom ? (size_t)lenroom : room;
    }
    return 0;
}

static ssize_t k_os_read_retry(int fd, void *dst, size_t size) {
    ssize_t n;
    do {
        n = read(fd, dst, size);
    } while (n < 0 && errno == EINTR);
    return n;
}

static int k_os_read_fd(int fd, k_rref out) {
    enum { block = 65536, initial = 2 * block };
    size_t room = k_os_read_room(out);
    size_t chunk = room >= initial ? initial : block;
    struct stat st;
    if (room >= block && fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 0) {
        uintmax_t sz = (uintmax_t)st.st_size;
        chunk = sz < (uintmax_t)INT_MAX ? (size_t)sz : (size_t)INT_MAX;
    }
    int first = 1;
    while (room >= block) {
        ssize_t n = k_os_read_retry(fd, out.stk->top, room < chunk ? room : chunk);
        if (n <= 0) return n == 0;
        out.stk->top += n;
        out.hdr->len += n;
        room -= (size_t)n;
        if (first) {
            first = 0;
            chunk = block;
        }
    }

    /* Keep the full read size when there is less than a block of room.
       Appending in user space lets the guard page report any overflow. */
    uint8_t buf[block];
    for (;;) {
        ssize_t n = k_os_read_retry(fd, buf, sizeof buf);
        if (n <= 0) return n == 0;
        k_bld_append(out, buf, (int64_t)n);
    }
}
#endif

/* Thread-local scoped in-memory VFS stack for `provide { Fs = mem }`. Zero overhead when inactive. */
#if K_NEED_THREADS
static k_mutex g_k_provide_mu = K_MUTEX_INIT;
#define K_PROV_LOCK()   k_mutex_lock(&g_k_provide_mu)
#define K_PROV_UNLOCK() k_mutex_unlock(&g_k_provide_mu)
static void k_provide_register_threads(void);
#else
#define K_PROV_LOCK()   ((void)0)
#define K_PROV_UNLOCK() ((void)0)
#define k_provide_register_threads() ((void)0)
#endif

typedef struct {
    char *path;
    int64_t path_len;
    uint8_t *data;
    int64_t data_len;
    uint8_t is_dir;
} k_vfs_entry;

typedef struct k_vfs {
    struct k_vfs *prev;
    uint64_t id;
    int64_t refcount;
    k_vfs_entry *items;
    int64_t count, cap;
} k_vfs;

static K_TLS k_vfs *g_k_tls_vfs;
static K_TLS uint64_t g_k_provide_seq;
static int k_vconsole_write(int is_err, const uint8_t *p, int64_t len);

static void k_vfs_release(k_vfs *v) {
    if (!v) return;
    K_PROV_LOCK();
    int dead = (--v->refcount <= 0);
    K_PROV_UNLOCK();
    if (!dead) return;
    for (int64_t i = 0; i < v->count; i++) { free(v->items[i].path); free(v->items[i].data); }
    free(v->items);
    free(v);
}

static k_vfs *k_vfs_find_stack(uint64_t id) {
    for (k_vfs *v = g_k_tls_vfs; v; v = v->prev) if (v->id == id) return v;
    return NULL;
}

static int64_t k_vfs_find_path(const k_vfs *v, sl_u8 path) {
    for (int64_t i = 0; i < v->count; i++) {
        if (v->items[i].path_len == path.len &&
            (path.len == 0 || memcmp(v->items[i].path, path.data, (size_t)path.len) == 0)) return i;
    }
    return -1;
}

static uint8_t k_vfs_put_raw(k_vfs *v, sl_u8 path, sl_u8 data, uint8_t append, uint8_t is_dir) {
    if (!v || path.len <= 0) return 0;
    int64_t idx = k_vfs_find_path(v, path);
    if (idx >= 0) {
        k_vfs_entry *e = &v->items[idx];
        if (is_dir) return e->is_dir ? 1 : 0;
        if (e->is_dir) return 0;
        int64_t base = append ? e->data_len : 0;
        int64_t nlen = base + data.len;
        uint8_t *nb = (uint8_t *)malloc((size_t)(nlen > 0 ? nlen : 1));
        if (!nb) return 0;
        if (base > 0 && e->data) memcpy(nb, e->data, (size_t)base);
        if (data.len > 0 && data.data) memcpy(nb + base, data.data, (size_t)data.len);
        free(e->data);
        e->data = nb;
        e->data_len = nlen;
        return 1;
    }
    if (v->count >= v->cap) {
        int64_t ncap = v->cap ? v->cap * 2 : 16;
        k_vfs_entry *ni = (k_vfs_entry *)realloc(v->items, (size_t)ncap * sizeof(*ni));
        if (!ni) return 0;
        v->items = ni;
        v->cap = ncap;
    }
    char *ps = (char *)malloc((size_t)path.len + 1);
    uint8_t *db = is_dir ? NULL : (uint8_t *)malloc((size_t)(data.len > 0 ? data.len : 1));
    if (!ps || (!is_dir && !db)) { free(ps); free(db); return 0; }
    memcpy(ps, path.data, (size_t)path.len);
    ps[path.len] = 0;
    if (!is_dir && data.len > 0 && data.data) memcpy(db, data.data, (size_t)data.len);
    k_vfs_entry *e = &v->items[v->count++];
    e->path = ps; e->path_len = path.len;
    e->data = db; e->data_len = is_dir ? 0 : data.len;
    e->is_dir = is_dir;
    return 1;
}

static uint8_t k_vfs_read_raw(const k_vfs *v, sl_u8 path, k_rref out) {
    int64_t idx = v ? k_vfs_find_path(v, path) : -1;
    if (idx < 0 || v->items[idx].is_dir) return 0;
    if (v->items[idx].data_len > 0) k_bld_append(out, v->items[idx].data, v->items[idx].data_len);
    return 1;
}

static uint8_t k_vfs_exists_raw(const k_vfs *v, sl_u8 path, uint8_t want_dir) {
    int64_t idx = v ? k_vfs_find_path(v, path) : -1;
    return (idx >= 0 && v->items[idx].is_dir == want_dir) ? 1 : 0;
}

static uint8_t k_vfs_remove_raw(k_vfs *v, sl_u8 path, uint8_t want_dir) {
    int64_t idx = v ? k_vfs_find_path(v, path) : -1;
    if (idx < 0 || v->items[idx].is_dir != want_dir) return 0;
    free(v->items[idx].path);
    free(v->items[idx].data);
    v->items[idx] = v->items[--v->count];
    return 1;
}

static uint8_t k_vfs_rename_raw(k_vfs *v, sl_u8 from, sl_u8 to) {
    int64_t fi = v ? k_vfs_find_path(v, from) : -1;
    if (fi < 0 || to.len <= 0) return 0;
    int64_t ti = k_vfs_find_path(v, to);
    if (ti >= 0 && ti != fi) {
        free(v->items[ti].path); free(v->items[ti].data);
        v->items[ti] = v->items[--v->count];
        if (fi == v->count) fi = ti;
    }
    char *np = (char *)malloc((size_t)to.len + 1);
    if (!np) return 0;
    memcpy(np, to.data, (size_t)to.len);
    np[to.len] = 0;
    free(v->items[fi].path);
    v->items[fi].path = np;
    v->items[fi].path_len = to.len;
    return 1;
}

static uint8_t k_vfs_list_raw(const k_vfs *v, sl_u8 dir, k_rref out) {
    if (!v || dir.len <= 0) return 0;
    int64_t dlen = dir.len;
    while (dlen > 1 && dir.data[dlen - 1] == '/') dlen--;
    int is_root = (dlen == 1 && (dir.data[0] == '.' || dir.data[0] == '/'));
    int found_dir = is_root;
    for (int64_t i = 0; i < v->count; i++) {
        const k_vfs_entry *e = &v->items[i];
        if (e->is_dir && e->path_len == dlen && memcmp(e->path, dir.data, (size_t)dlen) == 0) found_dir = 1;
        const char *rel = NULL;
        int64_t rlen = 0;
        if (dlen == 1 && dir.data[0] == '.') {
            rel = e->path; rlen = e->path_len;
        } else if (dlen == 1 && dir.data[0] == '/' && e->path_len > 1 && e->path[0] == '/') {
            rel = e->path + 1; rlen = e->path_len - 1;
        } else if (e->path_len > dlen + 1 && e->path[dlen] == '/' && memcmp(e->path, dir.data, (size_t)dlen) == 0) {
            rel = e->path + dlen + 1; rlen = e->path_len - dlen - 1;
            found_dir = 1;
        }
        if (rel && rlen > 0 && !memchr(rel, '/', (size_t)rlen)) {
            k_bld_append(out, rel, rlen);
            k_bld_append(out, "\n", 1);
        }
    }
    return found_dir ? 1 : 0;
}

K_API uint64_t k_provide_fs_push(void) {
    k_vfs *v = (k_vfs *)calloc(1, sizeof(*v));
    if (!v) return 0;
    v->id = ++g_k_provide_seq;
    v->refcount = 1;
    v->prev = g_k_tls_vfs;
    g_k_tls_vfs = v;
    k_provide_register_threads();
    return v->id;
}

K_API void k_provide_fs_pop(uint64_t id) {
    k_vfs **pp = &g_k_tls_vfs;
    while (*pp && (*pp)->id != id) pp = &(*pp)->prev;
    if (!*pp) return;
    k_vfs *v = *pp;
    *pp = v->prev;
    v->prev = NULL;
    k_vfs_release(v);
}

K_API uint8_t k_provide_fs_read(uint64_t id, sl_u8 path, k_rref out) {
    K_PROV_LOCK();
    uint8_t r = k_vfs_read_raw(k_vfs_find_stack(id), path, out);
    K_PROV_UNLOCK();
    return r;
}
K_API uint8_t k_provide_fs_write(uint64_t id, sl_u8 path, sl_u8 data, uint8_t append) {
    K_PROV_LOCK();
    uint8_t r = k_vfs_put_raw(k_vfs_find_stack(id), path, data, append, 0);
    K_PROV_UNLOCK();
    return r;
}
K_API uint8_t k_provide_fs_exists(uint64_t id, sl_u8 path) {
    K_PROV_LOCK();
    uint8_t r = k_vfs_exists_raw(k_vfs_find_stack(id), path, 0);
    K_PROV_UNLOCK();
    return r;
}
K_API int64_t k_provide_fs_count(uint64_t id) {
    K_PROV_LOCK();
    k_vfs *v = k_vfs_find_stack(id);
    int64_t n = v ? v->count : 0;
    K_PROV_UNLOCK();
    return n;
}
K_API uint8_t k_provide_fs_entry(uint64_t id, int64_t idx, k_rref path_out, k_rref data_out) {
    K_PROV_LOCK();
    k_vfs *v = k_vfs_find_stack(id);
    if (!v || idx < 0 || idx >= v->count || v->items[idx].is_dir) { K_PROV_UNLOCK(); return 0; }
    k_bld_append(path_out, v->items[idx].path, v->items[idx].path_len);
    if (v->items[idx].data_len > 0) k_bld_append(data_out, v->items[idx].data, v->items[idx].data_len);
    K_PROV_UNLOCK();
    return 1;
}

/* Appends the whole file; on a failure, nothing. */
K_API uint8_t k_os_read_file(sl_u8 path, k_rref out) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_read_raw(g_k_tls_vfs, path, out); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    int64_t len = out.hdr->len;
    uint8_t *top = out.stk->top;
#ifdef _WIN32
    /* Windows commits data stack pages when user-space stores touch them. */
    FILE *f = k_os_fopen(p, "rb");
    if (!f) return 0;
    uint8_t buf[65536];
    while (!feof(f) && !ferror(f)) {
        size_t n = fread(buf, 1, sizeof buf, f);
        if (n == 0) break;
        k_bld_append(out, buf, (int64_t)n);
    }
    int ok = !ferror(f);
    fclose(f);
#else
    int fd = open(p, O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return 0;
    int ok = k_os_read_fd(fd, out);
    close(fd);
#endif
    if (!ok) {
        out.hdr->len = len;
        out.stk->top = top;
    }
    return (uint8_t)ok;
}

/* Active scoped readers in this thread. The ABI carries an ID instead of
   accepting a FILE pointer from K. A closed ID cannot name a later stream. */
typedef struct k_os_reader {
    struct k_os_reader *next;
    FILE *stream;
    uint64_t id;
} k_os_reader;

static K_TLS k_os_reader *k_os_readers;
static K_TLS uint64_t k_os_last_reader;

static k_os_reader **k_os_reader_slot(uint64_t id) {
    k_os_reader **slot = &k_os_readers;
    while (*slot && (*slot)->id != id) slot = &(*slot)->next;
    return slot;
}

K_API uint64_t k_os_reader_open(sl_u8 path) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_last_reader == UINT64_MAX || k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    FILE *f = _wfopen(p, L"rbN");
#else
    int fd = open(p, O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return 0;
    FILE *f = fdopen(fd, "rb");
    if (!f) { close(fd); return 0; }
#endif
    if (!f) return 0;
    k_os_reader *reader = k_rt_fi("rt.os.reader_oom") ? NULL : (k_os_reader *)malloc(sizeof *reader);
    if (!reader) {
        fclose(f);
        return 0;
    }
    reader->next = k_os_readers;
    reader->stream = f;
    reader->id = ++k_os_last_reader;
    k_os_readers = reader;
    return reader->id;
}

K_API int64_t k_os_reader_read(uint64_t id, k_rref out, int64_t max) {
    k_os_reader *reader = *k_os_reader_slot(id);
    if (!reader || max < 0) return -1;
    if (max == 0) return 0;
    FILE *f = reader->stream;
    if (ferror(f)) return -1;
    uint8_t buf[65536];
    size_t limit = max < (int64_t)sizeof buf ? (size_t)max : sizeof buf;
    size_t n = fread(buf, 1, limit, f);
    if (n == 0) return ferror(f) ? -1 : 0;
    k_bld_append(out, buf, (int64_t)n);
    return (int64_t)n;
}

K_API void k_os_reader_close(uint64_t id) {
    k_os_reader **slot = k_os_reader_slot(id);
    k_os_reader *reader = *slot;
    if (!reader) return;
    *slot = reader->next;
    fclose(reader->stream);
    free(reader);
}

/* Child processes, for the benchmark harness and other K tools that drive
   the compiler. The ABI carries an ID, never a pid or a handle the caller
   could forge; a closed ID cannot name a later child. argv is a flat byte
   string of NUL-terminated arguments with a trailing empty argument (two
   NULs) ending the list: the runtime copies it before handing arguments to
   the OS and never mutates the caller's slice. stdout and stderr may each be
   redirected to a path, or inherited when the path is empty. wait reaps the
   child exactly once, returning its exit status, or 128 + signal when it
   died from one. A timeout_ms of 0 waits forever; otherwise the child is
   killed once the budget is exhausted, and wait reports the termination.
   WASI has no process spawning and returns -1 explicitly. */
#ifndef __wasi__
typedef struct k_os_child {
    struct k_os_child *next;
    uint64_t id;
#ifdef _WIN32
    HANDLE proc;
    HANDLE job;
#else
    pid_t pid;
#endif
    int64_t deadline_ns;
    int done, status;
} k_os_child;

static K_TLS k_os_child *k_os_children;
static K_TLS uint64_t k_os_last_child;

static k_os_child **k_os_child_slot(uint64_t id) {
    k_os_child **slot = &k_os_children;
    while (*slot && (*slot)->id != id) slot = &(*slot)->next;
    return slot;
}

/* Parses a flat NUL-terminated argv slice into a freshly allocated copy and
   NULL-terminated pointer vector without modifying the caller's bytes.
   Returns argument count, or 0 on malformed/empty input or OOM. */
static size_t k_os_parse_argv(sl_u8 argv, char **copy_out, char ***vec_out) {
    size_t total = argv.len <= 0 ? 0 : (size_t)argv.len;
    if (total == 0 || !argv.data || argv.data[total - 1] != 0) return 0;
    size_t nargs = 0;
    for (size_t off = 0; off < total; ) {
        const uint8_t *nul = (const uint8_t *)memchr(argv.data + off, 0, total - off);
        if (!nul) return 0;
        size_t len = (size_t)(nul - (argv.data + off));
        if (len == 0 && off + 1 == total) break;   /* trailing empty sentinel */
        if (nargs == 0 && len == 0) return 0;      /* empty executable name */
        nargs++;
        off += len + 1;
    }
    if (nargs == 0) return 0;
    char *copy = (char *)malloc(total);
    char **vec = (char **)calloc(nargs + 1, sizeof(char *));
    if (!copy || !vec) { free(copy); free(vec); return 0; }
    memcpy(copy, argv.data, total);
    size_t n = 0;
    for (size_t off = 0; off < total && n < nargs; ) {
        char *s = copy + off;
        size_t len = strlen(s);
        if (len == 0 && off + 1 == total) break;
        vec[n++] = s;
        off += len + 1;
    }
    vec[n] = NULL;
    *copy_out = copy;
    *vec_out = vec;
    return n;
}
#endif

#if !defined(_WIN32) && !defined(__wasi__)
/* One terminated C string per K slice, on the stack while they are small. */
static char *k_os_cstr(sl_u8 s, char *buf, size_t cap) {
    size_t n = s.len < 0 ? 0 : (size_t)s.len;
    if (n >= cap) return NULL;
    memcpy(buf, s.data, n);
    buf[n] = 0;
    if (memchr(buf, 0, n)) return NULL;   /* an embedded NUL would truncate */
    return buf;
}

#include <spawn.h>
#include <sys/wait.h>
#include <signal.h>
extern char **environ;

static int k_os_spawn_raw(sl_u8 argv, sl_u8 out_path, sl_u8 err_path, pid_t *out_pid) {
    char *copy = NULL;
    char **argv_c = NULL;
    if (!k_os_parse_argv(argv, &copy, &argv_c)) return 0;

    posix_spawn_file_actions_t fa;
    int ok = posix_spawn_file_actions_init(&fa) == 0;
    if (ok && out_path.len > 0) {
        char path[K_OS_PATH_MAX];
        if (!k_os_cstr(out_path, path, sizeof path)) ok = 0;
        else if (posix_spawn_file_actions_addopen(&fa, 1, path,
                    O_WRONLY | O_CREAT | O_TRUNC, 0666) != 0) ok = 0;
    }
    if (ok && err_path.len > 0) {
        char path[K_OS_PATH_MAX];
        if (!k_os_cstr(err_path, path, sizeof path)) ok = 0;
        else if (posix_spawn_file_actions_addopen(&fa, 2, path,
                    O_WRONLY | O_CREAT | O_TRUNC, 0666) != 0) ok = 0;
    }
    posix_spawnattr_t attr;
    int have_attr = 0;
    if (ok && posix_spawnattr_init(&attr) == 0) {
        have_attr = 1;
        (void)posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP);
        (void)posix_spawnattr_setpgroup(&attr, 0);
    }
    pid_t pid = -1;
    if (ok) ok = posix_spawnp(&pid, argv_c[0], &fa, have_attr ? &attr : NULL, argv_c, environ) == 0;
    if (have_attr) posix_spawnattr_destroy(&attr);
    posix_spawn_file_actions_destroy(&fa);
    free(argv_c);
    free(copy);
    if (!ok) return 0;
    *out_pid = pid;
    return 1;
}

/* Event-driven wait for child exit, optional cancel wake_fd, or deadline_ns.
   Uses kqueue(EVFILT_PROC) on macOS/BSD and pidfd_open+poll on Linux. */
static void k_os_wait_pid_event(pid_t pid, int64_t deadline_ns, int wake_fd) {
    int64_t rem_ns = -1;
    if (deadline_ns > 0) {
        rem_ns = deadline_ns - k_os_clock_ns();
        if (rem_ns <= 0) return;
    }
#if defined(__APPLE__) || defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
    int kq = k_rt_fi("rt.os.wait_pid_fb") ? -1 : kqueue();
    if (kq >= 0) {
        fcntl(kq, F_SETFD, FD_CLOEXEC);
        struct kevent ch[2];
        int nch = 0;
        EV_SET(&ch[nch++], (uintptr_t)pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
        if (wake_fd >= 0) {
            EV_SET(&ch[nch++], (uintptr_t)wake_fd, EVFILT_READ, EV_ADD | EV_ONESHOT, 0, 0, NULL);
        }
        struct kevent out_ev;
        struct timespec ts, *tsp = NULL;
        if (rem_ns >= 0) {
            ts.tv_sec = (time_t)(rem_ns / 1000000000LL);
            ts.tv_nsec = (long)(rem_ns % 1000000000LL);
            tsp = &ts;
        }
        (void)kevent(kq, ch, nch, &out_ev, 1, tsp);
        close(kq);
        return;
    }
#elif defined(__linux__) && defined(__NR_pidfd_open)
    int pfd = k_rt_fi("rt.os.wait_pid_fb") ? -1 : (int)syscall(__NR_pidfd_open, pid, 0);
    if (pfd >= 0) {
        struct pollfd pfds[2];
        nfds_t nfds = 1;
        pfds[0].fd = pfd;
        pfds[0].events = POLLIN;
        pfds[0].revents = 0;
        if (wake_fd >= 0) {
            pfds[1].fd = wake_fd;
            pfds[1].events = POLLIN;
            pfds[1].revents = 0;
            nfds = 2;
        }
        int to_ms = -1;
        if (rem_ns >= 0) {
            int64_t ms = (rem_ns + 999999LL) / 1000000LL;
            to_ms = ms > INT_MAX ? INT_MAX : (int)ms;
        }
        (void)poll(pfds, nfds, to_ms);
        close(pfd);
        return;
    }
#endif
    if (wake_fd >= 0) {
        struct pollfd pfd;
        pfd.fd = wake_fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int to_ms = 5;
        if (rem_ns >= 0) {
            int64_t ms = (rem_ns + 999999LL) / 1000000LL;
            if (ms < to_ms) to_ms = (int)ms;
        }
        (void)poll(&pfd, 1, to_ms);
    } else {
        k_os_sleep_ms(1);
    }
}

/* Reap an entire child process group: SIGTERM with brief grace, then SIGKILL. */
static int k_os_kill_tree_and_reap(pid_t pid, int *status_out) {
    int st = 0;
    if (pid > 0) {
        (void)kill(-pid, SIGTERM);
        (void)kill(pid, SIGTERM);
        int64_t grace_ns = k_os_deadline_ns(50);
        for (;;) {
            pid_t r = waitpid(pid, &st, WNOHANG);
            if (r == pid) { *status_out = st; return 1; }
            if (r < 0 && errno == EINTR) continue;
            if (r < 0) return 0;
            if (k_os_clock_ns() >= grace_ns) break;
            k_os_wait_pid_event(pid, grace_ns, -1);
        }
        (void)kill(-pid, SIGKILL);
        (void)kill(pid, SIGKILL);
        for (;;) {
            pid_t r = k_rt_fi("rt.os.kill_wait_eintr") ? (errno = EINTR, (pid_t)-1)
                    : k_rt_fi("rt.os.kill_wait_fail") ? (errno = ECHILD, (pid_t)-1)
                    : waitpid(pid, &st, 0);
            if (r == pid) { *status_out = st; return 1; }
            if (r < 0 && errno == EINTR) continue;
            return 0;
        }
    }
    return 0;
}

K_API int64_t k_os_spawn(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                         int64_t timeout_ms) {
    pid_t pid = -1;
    if (k_os_last_child == UINT64_MAX || !k_os_spawn_raw(argv, out_path, err_path, &pid))
        return -1;

    k_os_child *child = k_rt_fi("rt.os.child_oom") ? NULL : (k_os_child *)malloc(sizeof *child);
    if (!child) {
        (void)kill(-pid, SIGKILL);
        (void)kill(pid, SIGKILL);
        while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {}
        return -1;
    }
    child->next = k_os_children;
    child->id = ++k_os_last_child;
    child->pid = pid;
    child->deadline_ns = k_os_deadline_ns(timeout_ms);
    child->done = 0;
    child->status = 0;
    k_os_children = child;
    return (int64_t)child->id;
}

K_API int32_t k_os_wait(uint64_t id) {
    k_os_child *child = *k_os_child_slot(id);
    if (!child) return -1;
    if (!child->done) {
        for (;;) {
            int status = 0;
            pid_t r = waitpid(child->pid, &status,
                              child->deadline_ns ? WNOHANG : 0);
            if (r == child->pid) {
                child->status = WIFEXITED(status) ? WEXITSTATUS(status)
                              : WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1;
                child->done = 1;
                break;
            }
            if (r < 0 && errno == EINTR) continue;
            if (r < 0) { child->status = -1; child->done = 1; break; }
            if (child->deadline_ns && k_os_clock_ns() >= child->deadline_ns) {
                if (k_os_kill_tree_and_reap(child->pid, &status)) {
                    child->status = WIFEXITED(status) ? WEXITSTATUS(status)
                                  : WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1;
                } else {
                    child->status = -1;
                }
                child->done = 1;
                break;
            }
            k_os_wait_pid_event(child->pid, child->deadline_ns, -1);
        }
    }
    return child->status;
}

K_API void k_os_child_close(uint64_t id) {
    k_os_child **slot = k_os_child_slot(id);
    k_os_child *child = *slot;
    if (!child) return;
    k_os_wait(id);   /* never leave a zombie behind */
    *slot = child->next;
    free(child);
}
#elif defined(_WIN32)
static int k_os_wbuf_push(wchar_t **buf, size_t *len, size_t *cap, wchar_t ch) {
    if (*len + 1 >= *cap) {
        size_t ncap = *cap ? *cap * 2 : 128;
        wchar_t *nb = (wchar_t *)realloc(*buf, ncap * sizeof(wchar_t));
        if (!nb) return 0;
        *buf = nb;
        *cap = ncap;
    }
    (*buf)[(*len)++] = ch;
    (*buf)[*len] = 0;
    return 1;
}

/* Appends one UTF-16 argument quoted per Microsoft CRT CommandLineToArgvW
   rules so spaces, tabs, quotes and trailing backslashes survive intact. */
static int k_os_win_append_arg(wchar_t **buf, size_t *len, size_t *cap,
                               const wchar_t *arg, size_t alen, int first) {
    if (!first && !k_os_wbuf_push(buf, len, cap, L' ')) return 0;
    int need_quote = alen == 0;
    for (size_t i = 0; i < alen && !need_quote; i++) {
        wchar_t c = arg[i];
        if (c == L' ' || c == L'\t' || c == L'\n' || c == L'\v' || c == L'"')
            need_quote = 1;
    }
    if (!need_quote) {
        for (size_t i = 0; i < alen; i++)
            if (!k_os_wbuf_push(buf, len, cap, arg[i])) return 0;
        return 1;
    }
    if (!k_os_wbuf_push(buf, len, cap, L'"')) return 0;
    for (size_t i = 0; i < alen; i++) {
        size_t bs = 0;
        while (i < alen && arg[i] == L'\\') { bs++; i++; }
        if (i == alen) {
            for (size_t k = 0; k < bs * 2; k++)
                if (!k_os_wbuf_push(buf, len, cap, L'\\')) return 0;
            break;
        }
        if (arg[i] == L'"') {
            for (size_t k = 0; k < bs * 2 + 1; k++)
                if (!k_os_wbuf_push(buf, len, cap, L'\\')) return 0;
            if (!k_os_wbuf_push(buf, len, cap, L'"')) return 0;
        } else {
            for (size_t k = 0; k < bs; k++)
                if (!k_os_wbuf_push(buf, len, cap, L'\\')) return 0;
            if (!k_os_wbuf_push(buf, len, cap, arg[i])) return 0;
        }
    }
    return k_os_wbuf_push(buf, len, cap, L'"');
}

static int k_os_spawn_raw(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                          HANDLE *out_proc, HANDLE *out_job) {
    if (out_job) *out_job = NULL;
    char *copy = NULL;
    char **argv_c = NULL;
    size_t nargs = k_os_parse_argv(argv, &copy, &argv_c);
    if (!nargs) return 0;

    wchar_t *cmdline = NULL;
    size_t clen = 0, ccap = 0;
    int ok = 1;
    for (size_t i = 0; i < nargs && ok; i++) {
        size_t slen = strlen(argv_c[i]);
        if (slen == 0) {
            ok = k_os_win_append_arg(&cmdline, &clen, &ccap, L"", 0, i == 0);
            continue;
        }
        if (slen > (size_t)INT32_MAX) { ok = 0; break; }
        int wlen = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                       argv_c[i], (int)slen, NULL, 0);
        if (wlen <= 0) { ok = 0; break; }
        wchar_t *warg = (wchar_t *)malloc((size_t)wlen * sizeof(wchar_t));
        if (!warg) { ok = 0; break; }
        if (k_rt_fi("rt.os.win_arg_utf8") ||
            MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                argv_c[i], (int)slen, warg, wlen) != wlen)
            ok = 0;
        else
            ok = k_os_win_append_arg(&cmdline, &clen, &ccap, warg, (size_t)wlen, i == 0);
        free(warg);
    }
    free(argv_c);
    free(copy);

    static volatile LONG k_win_spawn_lock = 0;
    while (InterlockedCompareExchange(&k_win_spawn_lock, 1, 0) != 0) Sleep(0);
    SECURITY_ATTRIBUTES sa;
    sa.nLength = sizeof sa;
    sa.lpSecurityDescriptor = NULL;
    sa.bInheritHandle = TRUE;
    HANDLE h_out = INVALID_HANDLE_VALUE, h_err = INVALID_HANDLE_VALUE;
    if (ok && out_path.len > 0) {
        wchar_t wout[K_OS_PATH_MAX];
        if (k_os_native(out_path, wout) < 0) ok = 0;
        else {
            h_out = CreateFileW(wout, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
            if (h_out == INVALID_HANDLE_VALUE) ok = 0;
        }
    }
    if (ok && err_path.len > 0) {
        wchar_t werr[K_OS_PATH_MAX];
        if (k_os_native(err_path, werr) < 0) ok = 0;
        else {
            h_err = CreateFileW(werr, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
            if (h_err == INVALID_HANDLE_VALUE) ok = 0;
        }
    }

    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof si);
    ZeroMemory(&pi, sizeof pi);
    si.cb = sizeof si;
    BOOL inherit = FALSE;
    if (h_out != INVALID_HANDLE_VALUE || h_err != INVALID_HANDLE_VALUE) {
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
        si.hStdOutput = h_out != INVALID_HANDLE_VALUE ? h_out : GetStdHandle(STD_OUTPUT_HANDLE);
        si.hStdError = h_err != INVALID_HANDLE_VALUE ? h_err : GetStdHandle(STD_ERROR_HANDLE);
        inherit = TRUE;
    }
    HANDLE job = NULL;
#ifndef __TINYC__
    if (ok && out_job) {
        job = CreateJobObjectW(NULL, NULL);
        if (job) {
            JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli;
            ZeroMemory(&jeli, sizeof jeli);
            jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            if (k_rt_fi("rt.os.win_job_info_fail") ||
                !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &jeli, sizeof jeli)) {
                CloseHandle(job);
                job = NULL;
            }
        }
    }
#endif
    DWORD flags = job ? CREATE_SUSPENDED : 0;
    if (ok) ok = CreateProcessW(NULL, cmdline, NULL, NULL, inherit, flags, NULL, NULL, &si, &pi) != 0;
    if (h_out != INVALID_HANDLE_VALUE) CloseHandle(h_out);
    if (h_err != INVALID_HANDLE_VALUE) CloseHandle(h_err);
    InterlockedExchange(&k_win_spawn_lock, 0);
    free(cmdline);
    if (!ok) {
        if (job) CloseHandle(job);
        return 0;
    }
#ifndef __TINYC__
    if (job) {
        if (k_rt_fi("rt.os.win_job_assign_fail") || !AssignProcessToJobObject(job, pi.hProcess)) {
            CloseHandle(job);
            job = NULL;
        }
        ResumeThread(pi.hThread);
    }
#endif
    CloseHandle(pi.hThread);
    *out_proc = pi.hProcess;
    if (out_job) *out_job = job;
    return 1;
}

K_API int64_t k_os_spawn(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                         int64_t timeout_ms) {
    HANDLE proc = NULL, job = NULL;
    if (k_os_last_child == UINT64_MAX || !k_os_spawn_raw(argv, out_path, err_path, &proc, &job))
        return -1;

    k_os_child *child = k_rt_fi("rt.os.child_oom") ? NULL : (k_os_child *)malloc(sizeof *child);
    if (!child) {
#ifndef __TINYC__
        if (job) { TerminateJobObject(job, 128 + 9); CloseHandle(job); }
#endif
        TerminateProcess(proc, 128 + 9);
        WaitForSingleObject(proc, INFINITE);
        CloseHandle(proc);
        return -1;
    }
    child->next = k_os_children;
    child->id = ++k_os_last_child;
    child->proc = proc;
    child->job = job;
    child->deadline_ns = k_os_deadline_ns(timeout_ms);
    child->done = 0;
    child->status = 0;
    k_os_children = child;
    return (int64_t)child->id;
}

K_API int32_t k_os_wait(uint64_t id) {
    k_os_child *child = *k_os_child_slot(id);
    if (!child) return -1;
    if (!child->done) {
        for (;;) {
            DWORD wait_ms = INFINITE;
            int chunked = 0;
            if (child->deadline_ns) {
                int64_t rem_ns = child->deadline_ns - k_os_clock_ns();
                int64_t rem_ms = rem_ns <= 0 ? 0 : (rem_ns + 999999LL) / 1000000LL;
                if (rem_ms > 0x7fffffffLL) { wait_ms = 0x7fffffffU; chunked = 1; }
                else wait_ms = (DWORD)rem_ms;
            }
            DWORD r = WaitForSingleObject(child->proc, wait_ms);
            if (r == WAIT_TIMEOUT) {
                if (chunked && k_os_clock_ns() < child->deadline_ns) continue;
#ifndef __TINYC__
                if (child->job) TerminateJobObject(child->job, 128 + 9);
#endif
                TerminateProcess(child->proc, 128 + 9);
                WaitForSingleObject(child->proc, INFINITE);
                child->status = 128 + 9;
                child->done = 1;
                break;
            } else if (r == WAIT_OBJECT_0) {
                DWORD code = 0;
                child->status = GetExitCodeProcess(child->proc, &code) ? (int)code : -1;
                child->done = 1;
                break;
            } else {
                child->status = -1;
                child->done = 1;
                break;
            }
        }
    }
    return child->status;
}

K_API void k_os_child_close(uint64_t id) {
    k_os_child **slot = k_os_child_slot(id);
    k_os_child *child = *slot;
    if (!child) return;
    k_os_wait(id);
    if (child->job) CloseHandle(child->job);
    CloseHandle(child->proc);
    *slot = child->next;
    free(child);
}
#else
K_API int64_t k_os_spawn(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                         int64_t timeout_ms) {
    (void)argv; (void)out_path; (void)err_path; (void)timeout_ms;
    return -1;   /* not supported on WASI */
}
K_API int32_t k_os_wait(uint64_t id) { (void)id; return -1; }
K_API void k_os_child_close(uint64_t id) { (void)id; }
#endif

/* write_file and append_file. */
static uint8_t k_os_put_file(sl_u8 path, sl_u8 data, int append) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    FILE *f = append ? k_os_fopen(p, "ab") : k_os_fopen(p, "wb");
    if (!f) return 0;
    size_t n = (size_t)(data.len < 0 ? 0 : data.len);
    int ok = fwrite(data.data, 1, n, f) == n;
    if (fclose(f) != 0) ok = 0;
    return ok ? 1 : 0;
#else
    int flags = O_WRONLY | O_CREAT | K_O_CLOEXEC | (append ? O_APPEND : O_TRUNC);
    int fd = open(p, flags, 0666);
    if (fd < 0) return 0;
    const uint8_t *src = data.data;
    size_t left = (size_t)(data.len < 0 ? 0 : data.len);
    int ok = 1;
    while (left > 0) {
        size_t chunk = left < (size_t)INT_MAX ? left : (size_t)INT_MAX;
        ssize_t w = k_rt_fi("rt.os.write_eintr") ? (errno = EINTR, -1)
                  : k_rt_fi("rt.os.write_err") ? (errno = EIO, -1)
                  : k_rt_fi("rt.os.write_zero") ? 0
                  : write(fd, src, chunk);
        if (w < 0) {
            if (errno == EINTR) continue;
            ok = 0;
            break;
        }
        if (w == 0) {
            ok = 0;
            break;
        }
        src += w;
        left -= (size_t)w;
    }
    if (close(fd) != 0) ok = 0;
    return ok ? 1 : 0;
#endif
}

K_API uint8_t k_os_write_file(sl_u8 path, sl_u8 data) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_put_raw(g_k_tls_vfs, path, data, 0, 0); K_PROV_UNLOCK(); return r; }
    return k_os_put_file(path, data, 0);
}

K_API uint8_t k_os_append_file(sl_u8 path, sl_u8 data) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_put_raw(g_k_tls_vfs, path, data, 1, 0); K_PROV_UNLOCK(); return r; }
    return k_os_put_file(path, data, 1);
}

K_API uint8_t k_os_file_exists(sl_u8 path) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_exists_raw(g_k_tls_vfs, path, 0); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX];
    return k_os_native(path, p) >= 0 && k_os_kind(p) == 1;
}

K_API uint8_t k_os_remove_file(sl_u8 path) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_remove_raw(g_k_tls_vfs, path, 0); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    DWORD a = GetFileAttributesW(p);
    if (a != INVALID_FILE_ATTRIBUTES &&
        (a & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) ==
            (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) {
        return RemoveDirectoryW(p) != 0;
    }
    return DeleteFileW(p) != 0;
#else
    /* Not remove, which takes an empty directory as well. */
    return unlink(p) == 0;
#endif
}

/* Replaces `to` if it exists, in one step: `to` names the old file or the
   moved one, never neither. */
K_API uint8_t k_os_rename_file(sl_u8 from, sl_u8 to) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_rename_raw(g_k_tls_vfs, from, to); K_PROV_UNLOCK(); return r; }
    k_os_char f[K_OS_PATH_MAX], t[K_OS_PATH_MAX];
    if (k_os_native(from, f) < 0 || k_os_native(to, t) < 0) return 0;
#ifdef _WIN32
    return (uint8_t)k_os_replace(f, t);
#else
    if (rename(f, t) != 0) return 0;
    k_os_sync_dir(t);
    return 1;
#endif
}

/* Writes data to a new file beside path, flushes it to the disk and renames
   it over path, so that path holds either its old contents or all of the
   new ones whatever happens meanwhile; on a failure the new file is removed.
   Its name is path's with a random tag and ".tmp" added, created only if
   nothing has that name already: one that does belongs to someone else, and
   another tag is drawn. */
K_API uint8_t k_os_write_file_atomic(sl_u8 path, sl_u8 data) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_put_raw(g_k_tls_vfs, path, data, 0, 0); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX], t[K_OS_PATH_MAX + 21];
    int n = k_os_native(path, p);
    if (n <= 0) return 0;
    const uint8_t *d = data.data;
    int64_t left = data.len;
    for (int tries = 0; tries < 8; tries++) {
        if (k_rt_fi("rt.os.atomic_exhaust")) break;
        uint64_t tag = k_os_random_u64();
        int k = n;
        memcpy(t, p, (size_t)n * sizeof *t);
        t[k++] = '.';
        for (int s = 60; s >= 0; s -= 4) t[k++] = "0123456789abcdef"[(tag >> s) & 15];
        t[k++] = '.';
        t[k++] = 't';
        t[k++] = 'm';
        t[k++] = 'p';
        t[k] = 0;
        int ok = 1;
#ifdef _WIN32
        HANDLE h = k_rt_fi("rt.os.atomic_open_eexist") ? (SetLastError(ERROR_FILE_EXISTS), INVALID_HANDLE_VALUE)
                 : k_rt_fi("rt.os.atomic_open_fail") ? (SetLastError(ERROR_ACCESS_DENIED), INVALID_HANDLE_VALUE)
                 : CreateFileW(t, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h == INVALID_HANDLE_VALUE) {
            if (GetLastError() == ERROR_FILE_EXISTS) continue;
            return 0;
        }
        while (ok && left > 0) {
            DWORD chunk = left > (1 << 30) ? (DWORD)1 << 30 : (DWORD)left, wrote = 0;
            ok = WriteFile(h, d, chunk, &wrote, NULL) && wrote == chunk;
            d += chunk;
            left -= chunk;
        }
        ok = ok && FlushFileBuffers(h);
        if (!CloseHandle(h)) ok = 0;
        ok = ok && k_os_replace(t, p);
        if (!ok) DeleteFileW(t);
#else
        int fd = k_rt_fi("rt.os.atomic_open_eexist") ? (errno = EEXIST, -1)
               : k_rt_fi("rt.os.atomic_open_fail") ? (errno = EACCES, -1)
               : open(t, O_WRONLY | O_CREAT | O_EXCL | K_O_CLOEXEC, 0666);
        if (fd < 0) {
            if (errno == EEXIST) continue;
            return 0;
        }
        /* Preserve the destination's mode on systems that expose it. */
#ifndef __wasi__
        struct stat st;
        if (lstat(p, &st) == 0 && S_ISREG(st.st_mode)) ok = fchmod(fd, st.st_mode & 0777) == 0;
#endif
        while (ok && left > 0) {
            ssize_t w = write(fd, d, left > (1 << 30) ? (size_t)1 << 30 : (size_t)left);
            if (w < 0 && errno == EINTR) continue;
            ok = w > 0;
            if (ok) {
                d += w;
                left -= w;
            }
        }
        ok = ok && k_os_fsync(fd);
        if (close(fd) != 0) ok = 0;
        ok = ok && rename(t, p) == 0;
        if (ok) k_os_sync_dir(p);
        else unlink(t);
#endif
        return ok ? 1 : 0;
    }
    return 0;
}

/* True where path is a directory afterwards, one that was there already
   included. */
K_API uint8_t k_os_make_dir(sl_u8 path) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); sl_u8 empty = { NULL, 0 }; uint8_t r = k_vfs_put_raw(g_k_tls_vfs, path, empty, 0, 1); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    if (CreateDirectoryW(p, NULL)) return 1;
#else
    if (mkdir(p, 0777) == 0) return 1;
#endif
    return k_os_kind(p) == 2;
}

/* Creates a new directory strictly exclusively (fails if it already exists). */
K_API uint8_t k_os_make_dir_exclusive(sl_u8 path) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    return CreateDirectoryW(p, NULL) ? 1 : 0;
#else
    return mkdir(p, 0700) == 0 ? 1 : 0;
#endif
}

/* Streamed single-open file copy; preserves file contents when src and dst refer to the same file. */
K_API uint8_t k_os_copy_file(sl_u8 src, sl_u8 dst) {
    k_os_char sp[K_OS_PATH_MAX], dp[K_OS_PATH_MAX];
    if (k_os_native(src, sp) < 0 || k_os_native(dst, dp) < 0) return 0;
#ifdef _WIN32
    HANDLE hs = CreateFileW(sp, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                            NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (hs == INVALID_HANDLE_VALUE) return 0;
    BY_HANDLE_FILE_INFORMATION si, di;
    int same = 0;
    if (GetFileInformationByHandle(hs, &si)) {
        if (si.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) { CloseHandle(hs); return 0; }
        HANDLE hd_chk = CreateFileW(dp, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        if (hd_chk != INVALID_HANDLE_VALUE) {
            if (GetFileInformationByHandle(hd_chk, &di) &&
                si.dwVolumeSerialNumber == di.dwVolumeSerialNumber &&
                si.nFileIndexHigh == di.nFileIndexHigh &&
                si.nFileIndexLow == di.nFileIndexLow) {
                same = 1;
            }
            CloseHandle(hd_chk);
        }
    }
    if (same) { CloseHandle(hs); return 1; }
    HANDLE hd = CreateFileW(dp, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (hd == INVALID_HANDLE_VALUE) { CloseHandle(hs); return 0; }
    uint8_t buf[65536];
    int ok = 1;
    for (;;) {
        DWORD got = 0;
        if (k_rt_fi("rt.os.copy_read_fail") || !ReadFile(hs, buf, (DWORD)sizeof buf, &got, NULL)) { ok = 0; break; }
        if (got == 0) break;
        DWORD off = 0;
        while (off < got) {
            DWORD put = 0;
            if (k_rt_fi("rt.os.copy_write_fail") || !WriteFile(hd, buf + off, got - off, &put, NULL) || put == 0) { ok = 0; break; }
            off += put;
        }
        if (!ok) break;
    }
    CloseHandle(hd);
    CloseHandle(hs);
    return (uint8_t)ok;
#else
    int sfd = open(sp, O_RDONLY | K_O_CLOEXEC);
    if (sfd < 0) return 0;
    struct stat sst;
    if (fstat(sfd, &sst) != 0 || !S_ISREG(sst.st_mode)) { close(sfd); return 0; }
    int dflags = O_WRONLY | O_CREAT | K_O_CLOEXEC;
#ifdef O_NOFOLLOW
    dflags |= O_NOFOLLOW;
#endif
    int dfd = open(dp, dflags, (mode_t)(sst.st_mode & 0777));
    if (dfd < 0) { close(sfd); return 0; }
    struct stat dst_st;
    if (fstat(dfd, &dst_st) != 0 || !S_ISREG(dst_st.st_mode)) {
        close(dfd);
        close(sfd);
        return 0;
    }
    if (sst.st_dev == dst_st.st_dev && sst.st_ino == dst_st.st_ino) {
        close(dfd);
        close(sfd);
        return 1;
    }
    if (k_rt_fi("rt.os.copy_trunc_fail") || ftruncate(dfd, 0) != 0) {
        close(dfd);
        close(sfd);
        return 0;
    }
    uint8_t buf[65536];
    int ok = 1;
    for (;;) {
        ssize_t n = k_rt_fi("rt.os.copy_read_eintr") ? (errno = EINTR, -1)
                  : k_rt_fi("rt.os.copy_read_fail") ? (errno = EIO, -1)
                  : read(sfd, buf, sizeof buf);
        if (n < 0) {
            if (errno == EINTR) continue;
            ok = 0;
            break;
        }
        if (n == 0) break;
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = k_rt_fi("rt.os.copy_write_eintr") ? (errno = EINTR, -1)
                      : k_rt_fi("rt.os.copy_write_fail") ? (errno = EIO, -1)
                      : write(dfd, buf + off, (size_t)(n - off));
            if (w < 0) {
                if (errno == EINTR) continue;
                ok = 0;
                break;
            }
            off += w;
        }
        if (!ok) break;
    }
#ifndef __wasi__
    if (ok) { (void)fchmod(dfd, (mode_t)(sst.st_mode & 0777)); }
#endif
    if (close(dfd) != 0) ok = 0;
    close(sfd);
    return (uint8_t)ok;
#endif
}

/* Flush file contents and metadata to durable storage. */
K_API uint8_t k_os_sync_file(sl_u8 path) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    HANDLE h = CreateFileW(p, GENERIC_WRITE | GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    BOOL ok = FlushFileBuffers(h);
    CloseHandle(h);
    return ok ? 1 : 0;
#elif defined(__wasi__)
    int fd = open(p, O_RDWR | K_O_CLOEXEC);
    if (fd < 0) fd = open(p, O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return 0;
    int ok = fsync(fd) == 0;
    close(fd);
    return ok ? 1 : 0;
#else
    int fd = open(p, O_RDWR | K_O_CLOEXEC);
    if (fd < 0) fd = open(p, O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return 0;
    int ok = k_os_fsync(fd);
    close(fd);
    return ok ? 1 : 0;
#endif
}

K_API uint8_t k_os_is_dir(sl_u8 path) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_exists_raw(g_k_tls_vfs, path, 1); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX];
    return k_os_native(path, p) >= 0 && k_os_kind(p) == 2;
}

/* An empty directory. */
K_API uint8_t k_os_remove_dir(sl_u8 path) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_remove_raw(g_k_tls_vfs, path, 1); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
#ifdef _WIN32
    return RemoveDirectoryW(p) != 0;
#else
    return rmdir(p) == 0;
#endif
}

/* The names a listing collects before sorting them: NUL-terminated, one
   after another. */
typedef struct {
    char *text;
    size_t len, cap, count;
} k_os_names;

/* A name with a newline in it cannot be a line of the listing, and is left
   out. */
static int k_os_names_add(k_os_names *ns, const char *name, size_t n) {
    if (memchr(name, '\n', n)) return 1;
    if (ns->len + n + 1 > ns->cap) {
        size_t cap = ns->cap ? ns->cap * 2 : 4096;
        while (cap < ns->len + n + 1) cap *= 2;
        char *text = (char *)realloc(ns->text, cap);
        if (!text) return 0;
        ns->text = text;
        ns->cap = cap;
    }
    memcpy(ns->text + ns->len, name, n);
    ns->text[ns->len + n] = 0;
    ns->len += n + 1;
    ns->count++;
    return 1;
}

static int k_os_name_order(const void *a, const void *b) {
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

/* Appends the names in bytewise order, each followed by a newline. */
static int k_os_names_put(k_os_names *ns, k_rref out) {
    if (!ns->count) return 1;
    const char **v = (const char **)malloc(ns->count * sizeof *v);
    if (!v) return 0;
    size_t i = 0;
    for (size_t at = 0; at < ns->len; at += strlen(ns->text + at) + 1) v[i++] = ns->text + at;
    qsort(v, ns->count, sizeof *v, k_os_name_order);
    for (i = 0; i < ns->count; i++) {
        k_bld_append(out, v[i], (int64_t)strlen(v[i]));
        k_bld_append(out, "\n", 1);
    }
    free(v);
    return 1;
}

/* Appends the name of every entry of a directory but "." and "..", sorted
   so that a listing does not depend on the file system; on a failure
   appends nothing. */
K_API uint8_t k_os_list_dir(sl_u8 path, k_rref out) {
    if (g_k_tls_vfs) { K_PROV_LOCK(); uint8_t r = k_vfs_list_raw(g_k_tls_vfs, path, out); K_PROV_UNLOCK(); return r; }
    k_os_char p[K_OS_PATH_MAX + 2];
    int n = k_os_native(path, p);
    if (n <= 0) return 0;
    k_os_names ns = { 0 };
    int ok = 1;
#ifdef _WIN32
    /* FindFirstFileW takes a pattern, which "*" after the directory makes
       every entry. */
    int dirlen = n;
    if (p[n - 1] != '/' && p[n - 1] != '\\' && p[n - 1] != ':') p[n++] = '\\';
    p[n++] = '*';
    p[n] = 0;
    WIN32_FIND_DATAW e;
    HANDLE h = FindFirstFileW(p, &e);
    if (h == INVALID_HANDLE_VALUE) {
        /* No entry at all, not even "." and "..": the empty root of a drive. */
        int empty = GetLastError() == ERROR_FILE_NOT_FOUND;
        p[dirlen] = 0;
        return empty && k_os_kind(p) == 2;
    }
    do {
        const wchar_t *w = e.cFileName;
        if (w[0] == '.' && (!w[1] || (w[1] == '.' && !w[2]))) continue;
        /* A name that is not valid UTF-16 has no UTF-8 spelling, and is left
           out. */
        char name[1024];
        int k = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w, -1, name, sizeof name,
                                    NULL, NULL);
        if (k > 1 && !k_os_names_add(&ns, name, (size_t)k - 1)) ok = 0;
    } while (ok && FindNextFileW(h, &e));
    if (ok && GetLastError() != ERROR_NO_MORE_FILES) ok = 0;
    FindClose(h);
#else
    DIR *d = opendir(p);
    if (!d) return 0;
    for (;;) {
        errno = 0;
        struct dirent *e = readdir(d);
        if (!e) {
            ok = errno == 0;
            break;
        }
        const char *w = e->d_name;
        if (w[0] == '.' && (!w[1] || (w[1] == '.' && !w[2]))) continue;
        if (k_rt_fi("rt.os.listdir_oom") || !k_os_names_add(&ns, w, strlen(w))) {
            ok = 0;
            break;
        }
    }
    closedir(d);
#endif
    ok = ok && k_os_names_put(&ns, out);
    free(ns.text);
    return ok ? 1 : 0;
}

K_API void k_os_write_stdout(sl_u8 s) {
    if (s.len <= 0 || k_vconsole_write(0, s.data, s.len)) return;
    fwrite(s.data, 1, (size_t)s.len, stdout);
}

K_API void k_os_write_stderr(sl_u8 s) {
    if (s.len <= 0 || k_vconsole_write(1, s.data, s.len)) return;
    fwrite(s.data, 1, (size_t)s.len, stderr);
}

K_API void k_os_flush_stdout(void) { fflush(stdout); }

/* fgetc takes the stream's lock for every byte; read_line takes it once
   per line and reads the bytes without it. */
#ifdef _WIN32
#define k_os_lock_stdin() _lock_file(stdin)
#define k_os_unlock_stdin() _unlock_file(stdin)
#define k_os_getc_stdin() _getc_nolock(stdin)
#elif defined(__wasi__)
#define k_os_lock_stdin() ((void)0)
#define k_os_unlock_stdin() ((void)0)
#define k_os_getc_stdin() fgetc(stdin)
#else
#define k_os_lock_stdin() flockfile(stdin)
#define k_os_unlock_stdin() funlockfile(stdin)
#define k_os_getc_stdin() getc_unlocked(stdin)
#endif

/* One line of stdin, without its newline or a carriage return before it;
   false at end of input. */
K_API uint8_t k_os_read_line(k_rref out) {
    k_os_lock_stdin();
    int c = k_os_getc_stdin();
    if (c == EOF) { k_os_unlock_stdin(); return 0; }
    int64_t start = out.hdr->len;
    while (c != EOF && c != '\n') {
        uint8_t b = (uint8_t)c;
        k_bld_append(out, &b, 1);
        c = k_os_getc_stdin();
    }
    k_os_unlock_stdin();
    if (c == '\n' && out.hdr->len > start && out.hdr->base[out.hdr->len - 1] == '\r') {
        out.hdr->len--;
        out.stk->top--;
    }
    return 1;
}

/* All of stdin. */
K_API void k_os_read_stdin(k_rref out) {
    uint8_t buf[65536];
    for (;;) {
        size_t n = fread(buf, 1, sizeof buf, stdin);
        if (n == 0) break;
        k_bld_append(out, buf, (int64_t)n);
    }
}

/* Up to max bytes of stdin; false when none were left. */
K_API uint8_t k_os_read_stdin_max(k_rref out, int64_t max) {
    uint8_t buf[65536];
    int64_t got = 0;
    while (got < max) {
        size_t want = max - got < (int64_t)sizeof buf ? (size_t)(max - got) : sizeof buf;
        size_t n = fread(buf, 1, want, stdin);
        if (n == 0) break;
        k_bld_append(out, buf, (int64_t)n);
        got += (int64_t)n;
    }
    return got > 0;
}

K_API int64_t k_os_arg_count(void) { return k_argc; }

/* The application's resource directory (resource_dir(), below) in native
   form with its final separator, NUL-terminated in buf (K_OS_PATH_MAX
   characters): its length, or 0 where it is not known. JIT supplies its
   entry source directory; AOT discovers the running executable. */
static int k_os_resource_native(k_os_char *buf) {
#ifdef K_JIT_RESOURCE_DIR
    sl_u8 dir = { (uint8_t *)K_JIT_RESOURCE_DIR, (int64_t)strlen(K_JIT_RESOURCE_DIR) };
    int n = k_os_native(dir, buf);
    return n < 0 ? 0 : n;
#elif defined(_WIN32)
    DWORD n = GetModuleFileNameW(NULL, buf, K_OS_PATH_MAX);
    if (!n || n >= K_OS_PATH_MAX) return 0;
    while (n && buf[n - 1] != L'\\' && buf[n - 1] != L'/') --n;
    buf[n] = 0;
    return (int)n;
#else
    char *path = buf;
    size_t n;
    #ifdef __APPLE__
        uint32_t capacity = K_OS_PATH_MAX;
        if (_NSGetExecutablePath(path, &capacity) != 0) return 0;
        /* Resolve the loader's possible relative path and symlinks. */
        char *resolved = realpath(path, NULL);
        if (!resolved) return 0;
        n = strlen(resolved);
        if (n >= (size_t)K_OS_PATH_MAX) { free(resolved); return 0; }
        memcpy(path, resolved, n + 1);
        free(resolved);
    #elif defined(__linux__)
        ssize_t count = readlink("/proc/self/exe", path, (size_t)K_OS_PATH_MAX);
        if (count <= 0 || (size_t)count >= (size_t)K_OS_PATH_MAX) return 0;
        n = (size_t)count;
    #else
        return 0;
    #endif
    while (n && path[n - 1] != '/') --n;
    if (!n) return 0;
    #ifdef __APPLE__
        const char suffix[] = ".app/Contents/MacOS/";
        size_t suffixlen = sizeof suffix - 1;
        if (n >= suffixlen && !memcmp(path + n - suffixlen, suffix, suffixlen)) {
            n -= sizeof "MacOS/" - 1;
            if (n + sizeof "Resources/" - 1 >= (size_t)K_OS_PATH_MAX) return 0;
            memcpy(path + n, "Resources/", sizeof "Resources/" - 1);
            n += sizeof "Resources/" - 1;
        }
    #endif
    path[n] = 0;
    return (int)n;
#endif
}

/* Application resources, independent of cwd and argv[0]. Append only on
   success, including a final path separator. */
K_API uint8_t k_os_resource_dir(k_rref out) {
    k_os_char path[K_OS_PATH_MAX];
    int n = k_os_resource_native(path);
    if (!n) return 0;
#ifdef _WIN32
    return (uint8_t)k_os_append_wide(out, path, n);
#else
    k_bld_append(out, path, (int64_t)n);
    return 1;
#endif
}

/* The shortest digits of a finite double (runtime_ext.h). */
K_API int64_t k_f64_digits(double x, sl_u8 dig, int64_t *point) {
    uint64_t b, frac;
    char buf[20];
    int k, n, bexp;
    if (x != x || isinf(x) || x == 0) return 0;
    memcpy(&b, &x, sizeof b);
    bexp = (int)(b >> 52) & 0x7FF;
    frac = b & (((uint64_t)1 << 52) - 1);
    n = k_float_digits(bexp ? frac | (uint64_t)1 << 52 : frac, (bexp ? bexp - 1 : 0) - 1074,
                        53, -1074, buf, &k);
    if (n > dig.len) n = (int)dig.len;
    memcpy(dig.data, buf, (size_t)n);
    *point = k;
    return n;
}

/* ---- Dynamic externs: the libraries the program's extern blocks name ---- */

/* The spelling this platform opens for a library, UTF-8 in buf (K_OS_PATH_MAX
   bytes): the sidecar's for the platform, else the block's name. A last
   component without a dot takes the platform's library form (SDL2 is
   SDL2.dll, libSDL2.dylib, libSDL2.so); a spelling with a separator, unless
   absolute, is under the resource directory; a bare one goes to the loader's
   search as it is. 0 where it does not fit or the resource directory is not
   known. */
static int k_dl_spelling(const k_dllib *lib, char *buf) {
#ifdef _WIN32
    const char *s = lib->onwindows, *prefix = "", *suffix = ".dll";
#elif defined(__APPLE__)
    const char *s = lib->onmacos, *prefix = "lib", *suffix = ".dylib";
#else
    const char *s = lib->onlinux, *prefix = "lib", *suffix = ".so";
#endif
    if (!s) s = lib->name;
    size_t len = strlen(s), dir = 0;
    for (size_t i = 0; i < len; i++) {
        int sep = s[i] == '/';
#ifdef _WIN32
        sep = sep || s[i] == '\\';
#endif
        if (sep) dir = i + 1;
    }
    const char *leaf = s + dir;
    int bare = !strchr(leaf, '.');
    int absolute = s[0] == '/';
#ifdef _WIN32
    int drive = (s[0] >= 'a' && s[0] <= 'z') || (s[0] >= 'A' && s[0] <= 'Z');
    absolute = absolute || s[0] == '\\' || (len >= 2 && drive && s[1] == ':');
#endif
    char root[K_OS_PATH_MAX];
    root[0] = 0;
    if (dir && !absolute) {
        k_os_char native[K_OS_PATH_MAX];
        int n = k_os_resource_native(native);
        if (!n) return 0;
#ifdef _WIN32
        n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, native, n, root, K_OS_PATH_MAX - 1,
                                NULL, NULL);
        if (n <= 0) return 0;
        root[n] = 0;
#else
        memcpy(root, native, (size_t)n + 1);
#endif
    }
    int n = snprintf(buf, K_OS_PATH_MAX, "%s%.*s%s%s%s", root, (int)dir, s, bare ? prefix : "",
                     leaf, bare ? suffix : "");
    return n > 0 && n < K_OS_PATH_MAX ? n : 0;
}

K_API void k_dl_bind(const k_dllib *libs, int64_t nlibs, const k_dlbind *binds,
                       int64_t nbinds) {
#ifdef __wasi__
    (void)libs; (void)nlibs; (void)binds; (void)nbinds;
    k_panic("dynamic libraries are unavailable on WASI Preview 1");
#else
    for (int64_t l = 0; l < nlibs; l++) {
        char spelling[K_OS_PATH_MAX], msg[K_OS_PATH_MAX + 512];
        if (!k_dl_spelling(&libs[l], spelling)) {
            snprintf(msg, sizeof msg, "cannot load %s: its path does not fit or is not known",
                     libs[l].name);
            k_panic(msg);
        }
#ifdef _WIN32
        sl_u8 utf8 = { (uint8_t *)spelling, (int64_t)strlen(spelling) };
        wchar_t wide[K_OS_PATH_MAX];
        HMODULE h = NULL;
        if (k_os_native(utf8, wide) >= 0) {
            /* A path, the resource directory's or an absolute one: the
               libraries it depends on are looked for beside it first, as
               a library shipped with its dependencies under lib/ needs.
               That search wants backslashes. A bare name keeps the
               loader's own search. */
            int path = 0;
            for (wchar_t *c = wide; *c; c++)
                if (*c == L'/' || *c == L'\\') { *c = L'\\'; path = 1; }
            h = path ? LoadLibraryExW(wide, NULL, LOAD_WITH_ALTERED_SEARCH_PATH) : LoadLibraryW(wide);
        }
        if (!h) {
            snprintf(msg, sizeof msg, "cannot load %s (%s): Windows error %u", libs[l].name,
                     spelling, (unsigned)GetLastError());
            k_panic(msg);
        }
#else
        void *h = dlopen(spelling, RTLD_NOW | RTLD_LOCAL);
        if (!h) {
            const char *why = dlerror();
            snprintf(msg, sizeof msg, "cannot load %s (%s): %s", libs[l].name, spelling,
                     why ? why : "unknown error");
            k_panic(msg);
        }
#endif
        for (int64_t b = 0; b < nbinds; b++) {
            if (binds[b].lib != l) continue;
#ifdef _WIN32
            void *f = (void *)GetProcAddress(h, binds[b].sym);
#else
            void *f = dlsym(h, binds[b].sym);
#endif
            if (!f) {
                snprintf(msg, sizeof msg, "%s (%s) has no symbol %s", libs[l].name, spelling,
                         binds[b].sym);
                k_panic(msg);
            }
            *binds[b].slot = f;
        }
    }
#endif
}

K_API void k_os_arg(int64_t i, k_rref out) {
    if (i < 0 || i >= k_argc) return;
    const char *a = k_argv[i];
#ifdef _WIN32
    /* main's argv is in the ANSI code page. The program gets it in UTF-8,
       the encoding of its paths, by way of UTF-16, which holds every
       character of the code page. */
    int n = MultiByteToWideChar(CP_ACP, 0, a, -1, NULL, 0);
    wchar_t *w = n > 0 ? (wchar_t *)malloc((size_t)n * sizeof *w) : NULL;
    int ok = !k_rt_fi("rt.os.win_arg_fallback") && w && MultiByteToWideChar(CP_ACP, 0, a, -1, w, n) == n &&
             k_os_append_wide(out, w, n - 1);
    free(w);
    if (ok) return;
#endif
    k_bld_append(out, a, (int64_t)strlen(a));
}

/* Thread-local scoped virtual environment stack for `provide { Env = env }`. */
typedef struct {
    char *name;
    int64_t name_len;
    char *val;
    int64_t val_len;
} k_venv_entry;

typedef struct k_venv {
    struct k_venv *prev;
    uint64_t id;
    int64_t refcount;
    k_venv_entry *items;
    int64_t count, cap;
} k_venv;

static K_TLS k_venv *g_k_tls_venv;

static void k_venv_release(k_venv *e) {
    if (!e) return;
    K_PROV_LOCK();
    int dead = (--e->refcount <= 0);
    K_PROV_UNLOCK();
    if (!dead) return;
    for (int64_t i = 0; i < e->count; i++) { free(e->items[i].name); free(e->items[i].val); }
    free(e->items);
    free(e);
}

static k_venv *k_venv_find_stack(uint64_t id) {
    for (k_venv *e = g_k_tls_venv; e; e = e->prev) if (e->id == id) return e;
    return NULL;
}

static int64_t k_venv_find_name(const k_venv *e, sl_u8 name) {
    for (int64_t i = 0; i < e->count; i++) {
        if (e->items[i].name_len == name.len &&
            (name.len == 0 || memcmp(e->items[i].name, name.data, (size_t)name.len) == 0)) return i;
    }
    return -1;
}

static uint8_t k_venv_set_raw(k_venv *e, sl_u8 name, sl_u8 val) {
    if (!e || name.len <= 0) return 0;
    K_PROV_LOCK();
    int64_t idx = k_venv_find_name(e, name);
    char *nv = (char *)malloc((size_t)(val.len > 0 ? val.len : 1));
    if (!nv) { K_PROV_UNLOCK(); return 0; }
    if (val.len > 0) memcpy(nv, val.data, (size_t)val.len);
    if (idx >= 0) {
        free(e->items[idx].val);
        e->items[idx].val = nv;
        e->items[idx].val_len = val.len;
        K_PROV_UNLOCK();
        return 1;
    }
    if (e->count == e->cap) {
        int64_t nc = e->cap ? e->cap * 2 : 8;
        k_venv_entry *ni = (k_venv_entry *)realloc(e->items, (size_t)nc * sizeof(*ni));
        if (!ni) { free(nv); K_PROV_UNLOCK(); return 0; }
        e->items = ni; e->cap = nc;
    }
    char *nn = (char *)malloc((size_t)name.len);
    if (!nn) { free(nv); K_PROV_UNLOCK(); return 0; }
    memcpy(nn, name.data, (size_t)name.len);
    e->items[e->count].name = nn;
    e->items[e->count].name_len = name.len;
    e->items[e->count].val = nv;
    e->items[e->count].val_len = val.len;
    e->count++;
    K_PROV_UNLOCK();
    return 1;
}

static uint8_t k_venv_get_raw(k_venv *e, sl_u8 name, k_rref out) {
    if (!e || name.len <= 0) return 0;
    K_PROV_LOCK();
    int64_t idx = k_venv_find_name(e, name);
    if (idx < 0) { K_PROV_UNLOCK(); return 0; }
    if (e->items[idx].val_len > 0) k_bld_append(out, e->items[idx].val, e->items[idx].val_len);
    K_PROV_UNLOCK();
    return 1;
}

static uint8_t k_venv_unset_raw(k_venv *e, sl_u8 name) {
    if (!e || name.len <= 0) return 0;
    K_PROV_LOCK();
    int64_t idx = k_venv_find_name(e, name);
    if (idx < 0) { K_PROV_UNLOCK(); return 0; }
    free(e->items[idx].name);
    free(e->items[idx].val);
    e->items[idx] = e->items[--e->count];
    K_PROV_UNLOCK();
    return 1;
}

K_API uint64_t k_provide_env_push(void) {
    k_venv *e = (k_venv *)calloc(1, sizeof(*e));
    if (!e) return 0;
    e->id = ++g_k_provide_seq;
    e->refcount = 1;
    e->prev = g_k_tls_venv;
    g_k_tls_venv = e;
    k_provide_register_threads();
    return e->id;
}

K_API void k_provide_env_pop(uint64_t id) {
    k_venv **pp = &g_k_tls_venv;
    while (*pp && (*pp)->id != id) pp = &(*pp)->prev;
    if (!*pp) return;
    k_venv *e = *pp;
    *pp = e->prev;
    e->prev = NULL;
    k_venv_release(e);
}

K_API uint8_t k_provide_env_set(uint64_t id, sl_u8 name, sl_u8 val) {
    return k_venv_set_raw(k_venv_find_stack(id), name, val);
}
K_API uint8_t k_provide_env_get(uint64_t id, sl_u8 name, k_rref out) {
    return k_venv_get_raw(k_venv_find_stack(id), name, out);
}
K_API uint8_t k_provide_env_unset(uint64_t id, sl_u8 name) {
    return k_venv_unset_raw(k_venv_find_stack(id), name);
}
K_API int64_t k_provide_env_count(uint64_t id) {
    K_PROV_LOCK();
    k_venv *e = k_venv_find_stack(id);
    int64_t n = e ? e->count : 0;
    K_PROV_UNLOCK();
    return n;
}
K_API uint8_t k_provide_env_entry(uint64_t id, int64_t idx, k_rref name_out, k_rref val_out) {
    K_PROV_LOCK();
    k_venv *e = k_venv_find_stack(id);
    if (!e || idx < 0 || idx >= e->count) { K_PROV_UNLOCK(); return 0; }
    k_bld_append(name_out, e->items[idx].name, e->items[idx].name_len);
    if (e->items[idx].val_len > 0) k_bld_append(val_out, e->items[idx].val, e->items[idx].val_len);
    K_PROV_UNLOCK();
    return 1;
}

K_API uint8_t k_os_getenv(sl_u8 name, k_rref out) {
    if (g_k_tls_venv) return k_venv_get_raw(g_k_tls_venv, name, out);
    k_os_char nm[K_OS_PATH_MAX];
    if (k_os_native(name, nm) < 0) return 0;
#ifdef _WIN32
    /* The environment holds UTF-16, which getenv would hand out in the ANSI
       code page. A value can change size between the calls. */
    wchar_t small[512], *v = small;
    DWORD cap = 512, len;
    for (;;) {
        SetLastError(0);
        len = GetEnvironmentVariableW(nm, v, cap);
        if (len < cap) break;
        if (v != small) free(v);
        cap = len;
        v = (wchar_t *)malloc(cap * sizeof *v);
        if (!v) return 0;
    }
    /* Zero is also the length of an empty value. */
    int ok = (len > 0 || GetLastError() != ERROR_ENVVAR_NOT_FOUND) &&
             k_os_append_wide(out, v, (int)len);
    if (v != small) free(v);
    return ok ? 1 : 0;
#else
    const char *v = getenv(nm);
    if (!v) return 0;
    k_bld_append(out, v, (int64_t)strlen(v));
    return 1;
#endif
}

/* Wall-clock time in nanoseconds since the Unix epoch. */
K_API int64_t k_os_time_ns(void) {
    /* Neither branch uses C11's timespec_get: the Microsoft C runtime tcc
       links against does not have it, and glibc hides it from a compiler
       announcing C99, which tcc also is. */
#ifdef _WIN32
    /* Windows counts 100 ns ticks from 1601; the offset to the Unix epoch is
       a constant. */
    FILETIME ft;
    GetSystemTimeAsFileTime(&ft);
    uint64_t t = ((uint64_t)ft.dwHighDateTime << 32) | ft.dwLowDateTime;
    return (int64_t)(t - 116444736000000000ull) * 100;
#else
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
#endif
}

/* Local civil date/time (POSIX localtime_r, Windows localtime_s, WASI returns 0). */
K_API uint8_t k_os_local_datetime(int32_t *year, uint8_t *month, uint8_t *day,
                                  uint8_t *hour, uint8_t *minute, uint8_t *second,
                                  uint8_t *weekday, int32_t *nano) {
    *year = 0; *month = 0; *day = 0; *hour = 0; *minute = 0; *second = 0; *weekday = 0; *nano = 0;
#ifdef __wasi__
    return 0;
#else
    struct tm parts;
    int32_t ns = 0;
#ifdef _WIN32
    FILETIME ft;
    GetSystemTimeAsFileTime(&ft);
    uint64_t ticks = ((uint64_t)ft.dwHighDateTime << 32) | ft.dwLowDateTime;
    ns = (int32_t)((ticks % 10000000ull) * 100ull);
    time_t now = (time_t)((ticks - 116444736000000000ull) / 10000000ull);
    if (localtime_s(&parts, &now) != 0) return 0;
#else
    struct timespec ts;
    if (clock_gettime(CLOCK_REALTIME, &ts) != 0) return 0;
    ns = (int32_t)ts.tv_nsec;
    time_t now = ts.tv_sec;
    if (!localtime_r(&now, &parts)) return 0;
#endif
    *year = parts.tm_year + 1900;
    *month = (uint8_t)(parts.tm_mon + 1);
    *day = (uint8_t)parts.tm_mday;
    *hour = (uint8_t)parts.tm_hour;
    *minute = (uint8_t)parts.tm_min;
    *second = (uint8_t)(parts.tm_sec <= 59 ? parts.tm_sec : 59);
    *weekday = (uint8_t)parts.tm_wday;
    *nano = ns;
    return 1;
#endif
}

/* Cut a UTF-8 buffer at <= max_chunk bytes without splitting a multi-byte scalar. */
static inline int k_term_utf8_cut(const uint8_t *data, int64_t len, int max_chunk) {
    int chunk = len > (int64_t)max_chunk ? max_chunk : (int)len;
    if ((int64_t)chunk < len) {
        int end = chunk;
        while (end > 0 && end > chunk - 4 && (data[end] & 0xC0) == 0x80) end--;
        if (end > 0 && end > chunk - 4) chunk = end;
    }
    return chunk;
}

/* Thread-local virtual clock & deterministic async timer wheel for `provide { Clock = clk }`. */
typedef struct k_vtimer k_vtimer;
typedef struct k_vclock {
    struct k_vclock *prev;
    uint64_t id;
    int64_t refcount;
    int64_t now_ns;
    k_vtimer *timers;
} k_vclock;

static K_TLS k_vclock *g_k_tls_vclock;
static void k_vclock_wake_due(k_vclock *c);
static void k_vclock_release(k_vclock *c);

static int64_t k_vclock_add_sat(int64_t cur, int64_t delta) {
    if (delta <= 0) return cur;
    return (delta > INT64_MAX - cur) ? INT64_MAX : (cur + delta);
}

/* A monotonic clock in nanoseconds, for measuring intervals. */
K_API int64_t k_os_clock_ns(void) {
    if (g_k_tls_vclock) { K_PROV_LOCK(); int64_t ns = g_k_tls_vclock->now_ns; K_PROV_UNLOCK(); return ns; }
#ifdef _WIN32
    LARGE_INTEGER f, c;
    QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&c);
    int64_t q = c.QuadPart / f.QuadPart;
    int64_t r = c.QuadPart % f.QuadPart;
    return q * 1000000000LL + (r * 1000000000LL) / f.QuadPart;
#else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
#endif
}

K_API void k_os_sleep_ms(int64_t ms) {
    if (ms <= 0) return;
    if (g_k_tls_vclock) {
        int64_t dns = ms <= 9223372036854LL ? ms * 1000000LL : INT64_MAX;
        K_PROV_LOCK();
        g_k_tls_vclock->now_ns = k_vclock_add_sat(g_k_tls_vclock->now_ns, dns);
        k_vclock_wake_due(g_k_tls_vclock);
        K_PROV_UNLOCK();
        return;
    }
#ifdef _WIN32
    /* Sleep takes 32 bits, the largest of them meaning INFINITE: a longer
       sleep goes in parts. */
    while (ms > 0) {
        DWORD part = ms > 0x7fffffff ? 0x7fffffff : (DWORD)ms;
        Sleep(part);
        ms -= part;
    }
#else
    struct timespec ts;
    ts.tv_sec = (time_t)(ms / 1000);
    ts.tv_nsec = (long)((ms % 1000) * 1000000);
    nanosleep(&ts, NULL);
#endif
}

/* Cancellable async timers and subprocesses backed by the ABI v1 foreign task
   contract (runtime_tasks.h). All background wakeups quiesce before finish
   returns, and cancellation wakes sleepers or terminates children at once.
   Uses the exact same C tag/typedef names as runtime_tasks.h so Clang UBSan
   -fsanitize=function sees identical function pointer types across translation
   units when the runtime object is compiled separately. */
#ifndef K_TASK_ABI_TYPES_DEFINED
#define K_TASK_ABI_TYPES_DEFINED
typedef enum k_task_state {
    K_TASK_EMPTY = 0,
    K_TASK_CREATED,
    K_TASK_PENDING,
    K_TASK_DRAINING,
    K_TASK_SUCCEEDED,
    K_TASK_FAILED,
    K_TASK_CANCELLED
} k_task_state;

typedef enum k_task_poll {
    K_TASK_POLL_PENDING = 0,
    K_TASK_POLL_READY = 1,
    K_TASK_POLL_ERROR = 2
} k_task_poll;

typedef struct k_task_waker {
    void *context;
    void (*signal)(void *context, uint32_t flags);
} k_task_waker;
#endif

typedef k_task_waker k_os_task_waker;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    size_t result_size;
    void *frame;
    k_task_poll (*poll)(void *frame, void *result);
    void (*request_cancel)(void *frame);
    bool (*drain)(void *frame);
    void (*finish)(void *frame, k_task_state terminal, bool started);
    bool (*arm)(void *frame, const k_task_waker *waker);
} k_os_foreign_task;

#ifdef K_RUNTIME_TASKS_H
typedef char k_os_ft_size_chk[sizeof(k_os_foreign_task) == sizeof(k_foreign_task_ready) ? 1 : -1];
typedef char k_os_ft_arm_chk[offsetof(k_os_foreign_task, arm) == offsetof(k_foreign_task_ready, arm) ? 1 : -1];
#endif

struct k_vtimer {
    k_os_foreign_task task;
    k_vclock *clk;
    k_vtimer *next;
    int64_t delay_ms;
    int64_t deadline_ns;
    int started;
    int armed;
    int cancelled;
    k_os_task_waker waker;
};

static void k_vclock_wake_due(k_vclock *c) {
    if (!c) return;
    for (k_vtimer *t = c->timers; t; t = t->next) {
        if (t->armed && !t->cancelled && c->now_ns >= t->deadline_ns) {
            k_os_task_waker w = t->waker;
            t->armed = 0;
            t->waker.signal = NULL;
            if (w.signal) w.signal(w.context, 1u);
        }
    }
}

static int k_vclock_advance_next(void) {
    k_vclock *c = g_k_tls_vclock;
    if (!c) return 0;
    int found = 0;
    int64_t min_dl = 0;
    for (k_vtimer *t = c->timers; t; t = t->next) {
        if (t->armed && !t->cancelled && (!found || t->deadline_ns < min_dl)) {
            min_dl = t->deadline_ns;
            found = 1;
        }
    }
    if (!found) return 0;
    if (min_dl > c->now_ns) c->now_ns = min_dl;
    k_vclock_wake_due(c);
    return 1;
}

static k_task_poll k_vtimer_poll(void *frame, void *result) {
    k_vtimer *t = (k_vtimer *)frame;
    if (t->cancelled || !t->clk) { *(int32_t *)result = -1; return K_TASK_POLL_READY; }
    if (!t->started) {
        t->started = 1;
        int64_t dns = t->delay_ms <= 0 ? 0 : (t->delay_ms <= 9223372036854LL ? t->delay_ms * 1000000LL : INT64_MAX);
        t->deadline_ns = k_vclock_add_sat(t->clk->now_ns, dns);
    }
    if (t->clk->now_ns >= t->deadline_ns) {
        *(int32_t *)result = 0;
        return K_TASK_POLL_READY;
    }
    return K_TASK_POLL_PENDING;
}

static void k_vtimer_cancel(void *frame) {
    k_vtimer *t = (k_vtimer *)frame;
    t->cancelled = 1;
    t->armed = 0;
    k_os_task_waker w = t->waker;
    t->waker.signal = NULL;
    if (w.signal) w.signal(w.context, 1u);
}

static bool k_vtimer_drain(void *frame) { (void)frame; return true; }

static void k_vtimer_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_vtimer *t = (k_vtimer *)frame;
    if (t->clk) {
        k_vtimer **pp = &t->clk->timers;
        while (*pp && *pp != t) pp = &(*pp)->next;
        if (*pp) *pp = t->next;
        t->clk = NULL;
    }
    free(t);
}

static bool k_vtimer_arm(void *frame, const k_os_task_waker *waker) {
    k_vtimer *t = (k_vtimer *)frame;
    if (t->cancelled || !t->clk || t->clk->now_ns >= t->deadline_ns) return false;
    if (waker && waker->signal) {
        t->waker = *waker;
        t->armed = 1;
    }
    return true;
}

static uint64_t k_vtimer_open(k_vclock *c, int64_t ms) {
    k_vtimer *t = (k_vtimer *)calloc(1, sizeof(*t));
    if (!t) return 0;
    t->clk = c;
    t->delay_ms = ms > 0 ? ms : 0;
    t->task.abi_version = 1;
    t->task.struct_size = (uint32_t)sizeof(t->task);
    t->task.result_size = sizeof(int32_t);
    t->task.frame = t;
    t->task.poll = k_vtimer_poll;
    t->task.request_cancel = k_vtimer_cancel;
    t->task.drain = k_vtimer_drain;
    t->task.finish = k_vtimer_finish;
    t->task.arm = k_vtimer_arm;
    k_vtimer **pp = &c->timers;
    while (*pp) pp = &(*pp)->next;
    *pp = t;
    return (uint64_t)(uintptr_t)&t->task;
}

static k_vclock *k_vclock_find_stack(uint64_t id) {
    for (k_vclock *c = g_k_tls_vclock; c; c = c->prev) if (c->id == id) return c;
    return NULL;
}

static void k_vclock_release(k_vclock *c) {
    if (!c) return;
    K_PROV_LOCK();
    int dead = (--c->refcount <= 0);
    K_PROV_UNLOCK();
    if (!dead) return;
    for (k_vtimer *t = c->timers; t; t = t->next) t->clk = NULL;
    free(c);
}

K_API uint64_t k_provide_clock_push(int64_t initial_ns) {
    k_vclock *c = (k_vclock *)calloc(1, sizeof(*c));
    if (!c) return 0;
    c->id = ++g_k_provide_seq;
    c->refcount = 1;
    c->now_ns = initial_ns >= 0 ? initial_ns : 0;
    c->prev = g_k_tls_vclock;
    g_k_tls_vclock = c;
    k_provide_register_threads();
#if K_NEED_TASK_WAIT
    k_task_set_idle_advance(k_vclock_advance_next);
#endif
    return c->id;
}

K_API int64_t k_provide_clock_pop(uint64_t id) {
    k_vclock **pp = &g_k_tls_vclock;
    while (*pp && (*pp)->id != id) pp = &(*pp)->prev;
    if (!*pp) return 0;
    k_vclock *c = *pp;
    *pp = c->prev;
    c->prev = NULL;
    K_PROV_LOCK();
    int64_t final_ns = c->now_ns;
    K_PROV_UNLOCK();
    k_vclock_release(c);
#if K_NEED_TASK_WAIT
    if (!g_k_tls_vclock) k_task_set_idle_advance(NULL);
#endif
    return final_ns;
}

K_API int64_t k_provide_clock_now(uint64_t id) {
    K_PROV_LOCK();
    k_vclock *c = k_vclock_find_stack(id);
    int64_t ns = c ? c->now_ns : 0;
    K_PROV_UNLOCK();
    return ns;
}

K_API int64_t k_provide_clock_advance(uint64_t id, int64_t delta_ns) {
    K_PROV_LOCK();
    k_vclock *c = k_vclock_find_stack(id);
    if (!c) { K_PROV_UNLOCK(); return 0; }
    c->now_ns = k_vclock_add_sat(c->now_ns, delta_ns);
    k_vclock_wake_due(c);
    int64_t ns = c->now_ns;
    K_PROV_UNLOCK();
    return ns;
}

#define K_OS_POLL_PENDING   K_TASK_POLL_PENDING
#define K_OS_POLL_READY     K_TASK_POLL_READY
#define K_OS_POLL_ERROR     K_TASK_POLL_ERROR
#define K_OS_WAKE_READY     1u
#define K_OS_TASK_SUCCEEDED K_TASK_SUCCEEDED
#define K_OS_TASK_CANCELLED K_TASK_CANCELLED

static uint8_t *k_os_dup_slice(sl_u8 s, int64_t *len_out) {
    *len_out = 0;
    if (s.len <= 0 || !s.data) return NULL;
    uint8_t *p = (uint8_t *)malloc((size_t)s.len);
    if (!p) return NULL;
    memcpy(p, s.data, (size_t)s.len);
    *len_out = s.len;
    return p;
}

typedef struct {
    uint8_t *data;
    int64_t len;
} k_os_file_buf;

static void k_os_file_buf_destroy(k_os_file_buf *b) {
    if (!b) return;
    free(b->data);
    free(b);
}

/* Heap-backed async file read transfer: K calls take/free on its own thread
   so background workers never touch K data stacks. */
K_API uint8_t k_os_file_buf_take(uint64_t buf_id, k_rref out) {
    if (!buf_id) return 0;
    k_os_file_buf *b = (k_os_file_buf *)(uintptr_t)buf_id;
    if (b->len > 0 && b->data) k_bld_append(out, b->data, b->len);
    k_os_file_buf_destroy(b);
    return 1;
}

K_API void k_os_file_buf_free(uint64_t buf_id) {
    if (!buf_id) return;
    k_os_file_buf_destroy((k_os_file_buf *)(uintptr_t)buf_id);
}

static k_os_file_buf *k_os_file_read_into_buf(sl_u8 path,
                                              int (*check_cancel)(void *),
                                              void *ctx) {
    if (check_cancel && check_cancel(ctx)) return NULL;
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return NULL;
    uint8_t *data = NULL;
    size_t len = 0, cap = 0;
    int ok = 1;
    uint8_t chunk[65536];
#ifdef _WIN32
    FILE *f = k_os_fopen(p, "rb");
    if (!f) return NULL;
    for (;;) {
        if (check_cancel && check_cancel(ctx)) { ok = 0; break; }
        size_t n = fread(chunk, 1, sizeof chunk, f);
        if (n == 0) {
            if (ferror(f)) ok = 0;
            break;
        }
        if (n > (size_t)INT64_MAX - len) { ok = 0; break; }
        if (len + n > cap) {
            size_t ncap = cap ? cap * 2 : 65536;
            if (ncap < len + n) ncap = len + n;
            uint8_t *nd = (uint8_t *)realloc(data, ncap);
            if (!nd) { ok = 0; break; }
            data = nd;
            cap = ncap;
        }
        memcpy(data + len, chunk, n);
        len += n;
    }
    fclose(f);
#else
    int fd = open(p, O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return NULL;
    for (;;) {
        if (check_cancel && check_cancel(ctx)) { ok = 0; break; }
        ssize_t r;
        do { r = read(fd, chunk, sizeof chunk); } while (r < 0 && errno == EINTR);
        if (r < 0) { ok = 0; break; }
        if (r == 0) break;
        size_t n = (size_t)r;
        if (n > (size_t)INT64_MAX - len) { ok = 0; break; }
        if (len + n > cap) {
            size_t ncap = cap ? cap * 2 : 65536;
            if (ncap < len + n) ncap = len + n;
            uint8_t *nd = (uint8_t *)realloc(data, ncap);
            if (!nd) { ok = 0; break; }
            data = nd;
            cap = ncap;
        }
        memcpy(data + len, chunk, n);
        len += n;
    }
    close(fd);
#endif
    if (!ok || k_rt_fi("rt.os.read_cancel") || (check_cancel && check_cancel(ctx))) {
        free(data);
        return NULL;
    }
    k_os_file_buf *b = k_rt_fi("rt.os.read_oom") ? NULL : (k_os_file_buf *)calloc(1, sizeof(*b));
    if (!b) {
        free(data);
        return NULL;
    }
    b->data = data;
    b->len = (int64_t)len;
    return b;
}

static uint8_t k_os_file_write_from_buf(sl_u8 path, sl_u8 data, uint8_t atomic,
                                        int (*check_cancel)(void *), void *ctx) {
    if (check_cancel && check_cancel(ctx)) return 0;
    k_os_char p[K_OS_PATH_MAX];
    int n = k_os_native(path, p);
    if (n <= 0) return 0;
    const uint8_t *src = data.data;
    size_t left = (size_t)(data.len < 0 ? 0 : data.len);
    if (!atomic) {
        int ok = 1;
#ifdef _WIN32
        FILE *f = k_os_fopen(p, "wb");
        if (!f) return 0;
        while (ok && left > 0) {
            if (check_cancel && check_cancel(ctx)) { ok = 0; break; }
            size_t chunk = left < 65536 ? left : 65536;
            if (fwrite(src, 1, chunk, f) != chunk) { ok = 0; break; }
            src += chunk;
            left -= chunk;
        }
        if (fclose(f) != 0) ok = 0;
#else
        int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC | K_O_CLOEXEC, 0666);
        if (fd < 0) return 0;
        while (ok && left > 0) {
            if (check_cancel && check_cancel(ctx)) { ok = 0; break; }
            size_t chunk = left < 65536 ? left : 65536;
            ssize_t w = k_rt_fi("rt.os.write_eintr") ? (errno = EINTR, -1)
                  : k_rt_fi("rt.os.write_err") ? (errno = EIO, -1)
                  : k_rt_fi("rt.os.write_zero") ? 0
                  : write(fd, src, chunk);
            if (w < 0) {
                if (errno == EINTR) continue;
                ok = 0;
                break;
            }
            if (w == 0) { ok = 0; break; }
            src += w;
            left -= (size_t)w;
        }
        if (close(fd) != 0) ok = 0;
#endif
        return (ok && !(check_cancel && check_cancel(ctx))) ? 1 : 0;
    }

    k_os_char t[K_OS_PATH_MAX + 21];
    for (int tries = 0; tries < 8; tries++) {
        if (k_rt_fi("rt.os.atomic_async_exhaust")) break;
        if (check_cancel && check_cancel(ctx)) return 0;
        uint64_t tag = k_os_random_u64();
        int k = n;
        memcpy(t, p, (size_t)n * sizeof *t);
        t[k++] = '.';
        for (int s = 60; s >= 0; s -= 4) t[k++] = "0123456789abcdef"[(tag >> s) & 15];
        t[k++] = '.';
        t[k++] = 't';
        t[k++] = 'm';
        t[k++] = 'p';
        t[k] = 0;
        int ok = 1;
        const uint8_t *d = src;
        size_t rem = left;
#ifdef _WIN32
        HANDLE h = k_rt_fi("rt.os.atomic_open_eexist") ? (SetLastError(ERROR_FILE_EXISTS), INVALID_HANDLE_VALUE)
                 : k_rt_fi("rt.os.atomic_open_fail") ? (SetLastError(ERROR_ACCESS_DENIED), INVALID_HANDLE_VALUE)
                 : CreateFileW(t, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h == INVALID_HANDLE_VALUE) {
            if (GetLastError() == ERROR_FILE_EXISTS) continue;
            return 0;
        }
        while (ok && rem > 0) {
            if (check_cancel && check_cancel(ctx)) { ok = 0; break; }
            DWORD chunk = rem < 65536 ? (DWORD)rem : 65536, wrote = 0;
            ok = WriteFile(h, d, chunk, &wrote, NULL) && wrote == chunk;
            d += chunk;
            rem -= chunk;
        }
        if (ok && check_cancel && check_cancel(ctx)) ok = 0;
        ok = ok && FlushFileBuffers(h);
        if (!CloseHandle(h)) ok = 0;
        if (ok && check_cancel && check_cancel(ctx)) ok = 0;
        ok = ok && k_os_replace(t, p);
        if (!ok) DeleteFileW(t);
#else
        int fd = k_rt_fi("rt.os.atomic_open_eexist") ? (errno = EEXIST, -1)
               : k_rt_fi("rt.os.atomic_open_fail") ? (errno = EACCES, -1)
               : open(t, O_WRONLY | O_CREAT | O_EXCL | K_O_CLOEXEC, 0666);
        if (fd < 0) {
            if (errno == EEXIST) continue;
            return 0;
        }
#ifndef __wasi__
        struct stat st;
        if (lstat(p, &st) == 0 && S_ISREG(st.st_mode)) ok = fchmod(fd, st.st_mode & 0777) == 0;
#endif
        while (ok && rem > 0) {
            if (check_cancel && check_cancel(ctx)) { ok = 0; break; }
            size_t chunk = rem < 65536 ? rem : 65536;
            ssize_t w = write(fd, d, chunk);
            if (w < 0 && errno == EINTR) continue;
            ok = w > 0;
            if (ok) {
                d += w;
                rem -= (size_t)w;
            }
        }
        if (ok && check_cancel && check_cancel(ctx)) ok = 0;
        ok = ok && k_os_fsync(fd);
        if (close(fd) != 0) ok = 0;
        if (ok && check_cancel && check_cancel(ctx)) ok = 0;
        ok = ok && rename(t, p) == 0;
        if (ok) k_os_sync_dir(p);
        else unlink(t);
#endif
        return ok ? 1 : 0;
    }
    return 0;
}

#if (K_NEED_THREADS || K_NEED_TASK_WAIT) && !defined(__wasi__)

#ifdef _WIN32
static inline void k_os_cond_wait_ms(k_cond *cv, k_mutex *mu, int64_t ms) {
    if (ms <= 0) return;
    DWORD wait = ms > 0x7fffffff ? 0x7fffffff : (DWORD)ms;
    SleepConditionVariableSRW(cv, mu, wait, 0);
}
#elif defined(__APPLE__)
static inline void k_os_cond_wait_ms(k_cond *cv, k_mutex *mu, int64_t ms) {
    if (ms <= 0) return;
    struct timespec ts;
    ts.tv_sec = (time_t)(ms / 1000);
    ts.tv_nsec = (long)((ms % 1000) * 1000000);
    pthread_cond_timedwait_relative_np(cv, mu, &ts);
}
#else
#ifdef __linux__
#define K_COND_WAIT_CLK CLOCK_MONOTONIC
#else
#define K_COND_WAIT_CLK CLOCK_REALTIME
#endif
static inline void k_os_cond_wait_ms(k_cond *cv, k_mutex *mu, int64_t ms) {
    if (ms <= 0) return;
    struct timespec ts = { 0, 0 };
    if (!clock_gettime(K_COND_WAIT_CLK, &ts)) {
        ts.tv_sec += (time_t)(ms / 1000);
        ts.tv_nsec += (long)((ms % 1000) * 1000000);
        if (ts.tv_nsec >= 1000000000L) {
            ts.tv_sec++;
            ts.tv_nsec -= 1000000000L;
        }
        pthread_cond_timedwait(cv, mu, &ts);
    }
}
#endif

static int k_os_cond_init_mono(k_cond *cv) {
#ifdef __linux__
    pthread_condattr_t attr;
    int status = pthread_condattr_init(&attr);
    if (status) return status;
    status = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
    if (!status) status = pthread_cond_init(cv, &attr);
    pthread_condattr_destroy(&attr);
    return status;
#elif defined(_WIN32)
    k_cond_init(cv);
    return 0;
#else
    return k_cond_init(cv);
#endif
}

#if !defined(_WIN32) && !defined(__wasi__) && (defined(__APPLE__) || defined(__linux__) || defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)) && (K_NEED_THREADS || K_NEED_TASK_WAIT)
#define K_HAVE_IO_REACTOR 1
#if defined(__linux__)
#define K_REACTOR_EPOLL 1
#else
#define K_REACTOR_KQUEUE 1
#endif

typedef struct k_reactor_op {
    int fd;
    int events;           /* 0 = timer/cancel, 1 = READ, 2 = WRITE */
    int is_cancel_wait;
    int64_t deadline_ns;  /* 0 = no timeout */
    int heap_idx;
    int done;             /* 0 = pending, 1 = ready, 2 = timeout, 3 = error, 4 = cancelled */
    int in_cb;
    k_os_task_waker waker;
    struct k_reactor_op *fd_next;
    struct k_reactor_op *cancel_next;
} k_reactor_op;

typedef struct {
    k_reactor_op *r_head;
    k_reactor_op *w_head;
} k_reactor_fd_slot;

static struct {
    pthread_mutex_t mu;
    pthread_cond_t drain_cv;
    int init_state;       /* 0 = uninit, 1 = running, -1 = failed */
    int kfd;
    int wake_fd;
    int cancel_pipe_watching;
    int cancel_pending;
    pthread_t thr;
    k_reactor_op **heap;
    int heap_len;
    int heap_cap;
    int64_t next_wake_ns;
    k_reactor_op *cancel_head;
    k_reactor_fd_slot *fd_map;
    int fd_map_cap;
    int drain_waiters;
} g_k_reactor = {
    PTHREAD_MUTEX_INITIALIZER,
    PTHREAD_COND_INITIALIZER,
    0, -1, -1, 0, 0, 0, NULL, 0, 0, 0, NULL, NULL, 0, 0
};

static void k_reactor_wake_locked(void) {
    if (g_k_reactor.kfd < 0) return;
#ifdef K_REACTOR_KQUEUE
    struct kevent kev;
    EV_SET(&kev, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
    kevent(g_k_reactor.kfd, &kev, 1, NULL, 0, NULL);
#else
    if (g_k_reactor.wake_fd >= 0) {
        uint64_t one = 1;
        ssize_t r = write(g_k_reactor.wake_fd, &one, sizeof one);
        (void)r;
    }
#endif
}

static void k_reactor_heap_swap(int a, int b) {
    k_reactor_op *oa = g_k_reactor.heap[a];
    k_reactor_op *ob = g_k_reactor.heap[b];
    g_k_reactor.heap[a] = ob;
    g_k_reactor.heap[b] = oa;
    ob->heap_idx = a;
    oa->heap_idx = b;
}

static void k_reactor_heap_sift_up(int idx) {
    while (idx > 0) {
        int p = (idx - 1) / 2;
        if (g_k_reactor.heap[p]->deadline_ns <= g_k_reactor.heap[idx]->deadline_ns) break;
        k_reactor_heap_swap(p, idx);
        idx = p;
    }
}

static void k_reactor_heap_sift_down(int idx) {
    for (;;) {
        int l = idx * 2 + 1;
        int r = l + 1;
        int sm = idx;
        if (l < g_k_reactor.heap_len && g_k_reactor.heap[l]->deadline_ns < g_k_reactor.heap[sm]->deadline_ns) sm = l;
        if (r < g_k_reactor.heap_len && g_k_reactor.heap[r]->deadline_ns < g_k_reactor.heap[sm]->deadline_ns) sm = r;
        if (sm == idx) break;
        k_reactor_heap_swap(idx, sm);
        idx = sm;
    }
}

static int k_reactor_heap_push_locked(k_reactor_op *op) {
    if (g_k_reactor.heap_len >= g_k_reactor.heap_cap) {
        int nc = g_k_reactor.heap_cap ? g_k_reactor.heap_cap * 2 : 64;
        k_reactor_op **nh = (k_reactor_op **)realloc(g_k_reactor.heap, (size_t)nc * sizeof(*nh));
        if (!nh) return 0;
        g_k_reactor.heap = nh;
        g_k_reactor.heap_cap = nc;
    }
    int idx = g_k_reactor.heap_len++;
    g_k_reactor.heap[idx] = op;
    op->heap_idx = idx;
    k_reactor_heap_sift_up(idx);
    return 1;
}

static void k_reactor_heap_remove_locked(k_reactor_op *op) {
    int idx = op->heap_idx;
    if (idx < 0 || idx >= g_k_reactor.heap_len || g_k_reactor.heap[idx] != op) return;
    int last = --g_k_reactor.heap_len;
    op->heap_idx = -1;
    if (idx < last) {
        g_k_reactor.heap[idx] = g_k_reactor.heap[last];
        g_k_reactor.heap[idx]->heap_idx = idx;
        k_reactor_heap_sift_up(idx);
        k_reactor_heap_sift_down(g_k_reactor.heap[idx]->heap_idx);
    }
}

static int k_reactor_ensure_fd_locked(int fd) {
    if (fd < 0 || fd >= (1 << 29)) return 0;
    if (fd >= g_k_reactor.fd_map_cap) {
        int nc = g_k_reactor.fd_map_cap ? g_k_reactor.fd_map_cap : 256;
        while (nc <= fd) nc *= 2;
        k_reactor_fd_slot *nm = (k_reactor_fd_slot *)realloc(g_k_reactor.fd_map, (size_t)nc * sizeof(*nm));
        if (!nm) return 0;
        for (int i = g_k_reactor.fd_map_cap; i < nc; i++) {
            nm[i].r_head = NULL;
            nm[i].w_head = NULL;
        }
        g_k_reactor.fd_map = nm;
        g_k_reactor.fd_map_cap = nc;
    }
    return 1;
}

#ifdef K_REACTOR_KQUEUE
static int k_reactor_kqueue_arm_locked(int fd, int events) {
    struct kevent kev;
    int16_t filt = (events == 2) ? EVFILT_WRITE : EVFILT_READ;
    EV_SET(&kev, (uintptr_t)fd, filt, EV_ADD | EV_ENABLE | EV_ONESHOT, 0, 0,
           (void *)(uintptr_t)(uint64_t)(uint32_t)fd);
    return kevent(g_k_reactor.kfd, &kev, 1, NULL, 0, NULL) == 0 ? 1 : 0;
}
#else
static int k_reactor_epoll_sync_fd_locked(int fd, int had_any) {
    int has_r = (g_k_reactor.fd_map[fd].r_head != NULL);
    int has_w = (g_k_reactor.fd_map[fd].w_head != NULL);
    uint32_t evs = 0;
    if (has_r) evs |= EPOLLIN | EPOLLRDHUP;
    if (has_w) evs |= EPOLLOUT;
    if (evs == 0) {
        if (had_any) epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_DEL, fd, NULL);
        return 1;
    }
    struct epoll_event ev;
    memset(&ev, 0, sizeof ev);
    ev.events = evs | EPOLLONESHOT;
    ev.data.u64 = (uint64_t)(uint32_t)fd;
    if (had_any) {
        int mr = k_rt_fi("rt.os.epoll_mod_enoent") ? (errno = ENOENT, -1)
               : k_rt_fi("rt.os.epoll_mod_err") ? (errno = EBADF, -1)
               : epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_MOD, fd, &ev);
        if (mr == 0) return 1;
        if (errno == ENOENT) return epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_ADD, fd, &ev) == 0 ? 1 : 0;
        return 0;
    }
    if (epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_ADD, fd, &ev) == 0) return 1;
    if (errno == EEXIST) return epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_MOD, fd, &ev) == 0 ? 1 : 0;
    return 0;
}
#endif

static void k_reactor_unreg_fd_locked(k_reactor_op *op) {
    int fd = op->fd;
    if (fd < 0 || op->events == 0) return;
    op->fd = -1;
    if (fd >= g_k_reactor.fd_map_cap) { op->fd_next = NULL; return; }
#ifndef K_REACTOR_KQUEUE
    int had_any = (g_k_reactor.fd_map[fd].r_head != NULL || g_k_reactor.fd_map[fd].w_head != NULL);
#endif
    k_reactor_op **head = (op->events == 2) ? &g_k_reactor.fd_map[fd].w_head : &g_k_reactor.fd_map[fd].r_head;
    k_reactor_op **pp = head;
    int removed = 0;
    while (*pp) {
        if (*pp == op) { *pp = op->fd_next; op->fd_next = NULL; removed = 1; break; }
        pp = &(*pp)->fd_next;
    }
    if (!removed) return;
#ifdef K_REACTOR_KQUEUE
    if (*head == NULL) {
        struct kevent kev;
        int16_t filt = (op->events == 2) ? EVFILT_WRITE : EVFILT_READ;
        EV_SET(&kev, (uintptr_t)fd, filt, EV_DELETE, 0, 0, NULL);
        kevent(g_k_reactor.kfd, &kev, 1, NULL, 0, NULL);
    }
#else
    if (*head == NULL) {
        k_reactor_epoll_sync_fd_locked(fd, had_any);
    }
#endif
}

static void k_reactor_unlink_cancel_locked(k_reactor_op *op) {
    if (!op->is_cancel_wait) return;
    k_reactor_op **pp = &g_k_reactor.cancel_head;
    while (*pp) {
        if (*pp == op) { *pp = op->cancel_next; op->cancel_next = NULL; break; }
        pp = &(*pp)->cancel_next;
    }
    op->is_cancel_wait = 0;
}

typedef struct {
    k_reactor_op *op;
    k_os_task_waker waker;
} k_reactor_ready_item;

static void k_reactor_collect_locked(k_reactor_op *op, int done_state,
                                     k_reactor_ready_item *batch, int *batch_len, int batch_cap) {
    if (!op || op->done != 0) return;
    k_reactor_heap_remove_locked(op);
    k_reactor_unreg_fd_locked(op);
    k_reactor_unlink_cancel_locked(op);
    op->done = done_state;
    k_os_task_waker w = op->waker;
    op->waker.signal = NULL;
    if (w.signal && *batch_len < batch_cap) {
        op->in_cb = 1;
        batch[*batch_len].op = op;
        batch[*batch_len].waker = w;
        (*batch_len)++;
    }
}

static void *k_reactor_thread(void *opaque) {
    (void)opaque;
    enum { K_RBATCH_CAP = 256 };
    k_reactor_ready_item batch[K_RBATCH_CAP];
#ifdef K_REACTOR_KQUEUE
    struct kevent evs[64];
#else
    struct epoll_event evs[64];
#endif
    for (;;) {
        pthread_mutex_lock(&g_k_reactor.mu);
        int64_t wait_ns = -1;
        if (g_k_reactor.cancel_pending && g_k_reactor.cancel_head) {
            wait_ns = 0;
            g_k_reactor.next_wake_ns = 0;
        } else if (g_k_reactor.heap_len > 0) {
            int64_t now = k_os_clock_ns();
            int64_t next_dl = g_k_reactor.heap[0]->deadline_ns;
            g_k_reactor.next_wake_ns = next_dl;
            wait_ns = next_dl > now ? (next_dl - now) : 0;
        } else {
            g_k_reactor.next_wake_ns = 0;
        }
        int kfd = g_k_reactor.kfd;
        pthread_mutex_unlock(&g_k_reactor.mu);

#ifdef K_REACTOR_KQUEUE
        struct timespec ts, *tsp = NULL;
        if (wait_ns >= 0) {
            ts.tv_sec = (time_t)(wait_ns / 1000000000LL);
            ts.tv_nsec = (long)(wait_ns % 1000000000LL);
            tsp = &ts;
        }
        int nev = kevent(kfd, NULL, 0, evs, 64, tsp);
#else
        int wait_ms = -1;
        if (wait_ns >= 0) {
            int64_t m = (wait_ns + 999999LL) / 1000000LL;
            wait_ms = m > INT_MAX ? INT_MAX : (int)m;
        }
        int nev = epoll_wait(kfd, evs, 64, wait_ms);
#endif
        if (nev < 0 && errno == EINTR) continue;

        int batch_len = 0;
        pthread_mutex_lock(&g_k_reactor.mu);
        int wake_cancels = g_k_reactor.cancel_pending;
        for (int i = 0; i < nev; i++) {
#ifdef K_REACTOR_KQUEUE
            if (evs[i].filter == EVFILT_USER) continue;
            uint64_t tok = (uint64_t)(uintptr_t)evs[i].udata;
            if (tok == UINT64_MAX) { wake_cancels = 1; continue; }
            int fd = (int)(uint32_t)tok;
            if (fd >= 0 && fd < g_k_reactor.fd_map_cap) {
                int ev_dir = (evs[i].filter == EVFILT_WRITE) ? 2 : 1;
                int st = (evs[i].flags & EV_ERROR) ? 3 : 1;
                k_reactor_op **head = (ev_dir == 2) ? &g_k_reactor.fd_map[fd].w_head : &g_k_reactor.fd_map[fd].r_head;
                while (*head && batch_len < K_RBATCH_CAP) {
                    k_reactor_op *op = *head;
                    *head = op->fd_next;
                    op->fd_next = NULL;
                    op->fd = -1;
                    k_reactor_collect_locked(op, st, batch, &batch_len, K_RBATCH_CAP);
                }
                if (*head) {
                    /* Batch filled before draining all waiters on this fd; re-arm ONESHOT. */
                    k_reactor_kqueue_arm_locked(fd, ev_dir);
                }
            }
#else
            uint64_t u = evs[i].data.u64;
            if (u == UINT64_MAX) {
                uint64_t dummy = 0;
                while (read(g_k_reactor.wake_fd, &dummy, sizeof dummy) > 0) {}
                continue;
            }
            if (u == (UINT64_MAX - 1)) { wake_cancels = 1; continue; }
            int fd = (int)(uint32_t)u;
            uint32_t rev = evs[i].events;
            if (fd >= 0 && fd < g_k_reactor.fd_map_cap) {
                if (g_k_reactor.fd_map[fd].r_head && (rev & (EPOLLIN | EPOLLHUP | EPOLLERR | EPOLLRDHUP))) {
                    while (g_k_reactor.fd_map[fd].r_head && batch_len < K_RBATCH_CAP) {
                        k_reactor_op *op = g_k_reactor.fd_map[fd].r_head;
                        g_k_reactor.fd_map[fd].r_head = op->fd_next;
                        op->fd_next = NULL;
                        op->fd = -1;
                        k_reactor_collect_locked(op, 1, batch, &batch_len, K_RBATCH_CAP);
                    }
                }
                if (g_k_reactor.fd_map[fd].w_head && (rev & (EPOLLOUT | EPOLLHUP | EPOLLERR))) {
                    while (g_k_reactor.fd_map[fd].w_head && batch_len < K_RBATCH_CAP) {
                        k_reactor_op *op = g_k_reactor.fd_map[fd].w_head;
                        g_k_reactor.fd_map[fd].w_head = op->fd_next;
                        op->fd_next = NULL;
                        op->fd = -1;
                        k_reactor_collect_locked(op, 1, batch, &batch_len, K_RBATCH_CAP);
                    }
                }
                /* Re-arm remaining direction or leftover waiters if any remain on this fd. */
                if (g_k_reactor.fd_map[fd].r_head || g_k_reactor.fd_map[fd].w_head) {
                    k_reactor_epoll_sync_fd_locked(fd, 1);
                } else {
                    epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_DEL, fd, NULL);
                }
            }
#endif
        }
        if (wake_cancels) {
            while (g_k_reactor.cancel_head && batch_len < K_RBATCH_CAP) {
                k_reactor_collect_locked(g_k_reactor.cancel_head, 1, batch, &batch_len, K_RBATCH_CAP);
            }
            g_k_reactor.cancel_pending = (g_k_reactor.cancel_head != NULL) ? 1 : 0;
        }
        if (g_k_reactor.heap_len > 0) {
            int64_t now = k_os_clock_ns();
            while (g_k_reactor.heap_len > 0 && g_k_reactor.heap[0]->deadline_ns <= now && batch_len < K_RBATCH_CAP) {
                k_reactor_collect_locked(g_k_reactor.heap[0], 2, batch, &batch_len, K_RBATCH_CAP);
            }
        }
        pthread_mutex_unlock(&g_k_reactor.mu);

        if (batch_len > 0) {
            for (int i = 0; i < batch_len; i++) {
                batch[i].waker.signal(batch[i].waker.context, K_OS_WAKE_READY);
            }
            pthread_mutex_lock(&g_k_reactor.mu);
            for (int i = 0; i < batch_len; i++) batch[i].op->in_cb = 0;
            if (g_k_reactor.drain_waiters > 0) pthread_cond_broadcast(&g_k_reactor.drain_cv);
            pthread_mutex_unlock(&g_k_reactor.mu);
        }
    }
    return NULL;
}

static int k_reactor_ensure_locked(void) {
    if (g_k_reactor.init_state == 1) return 1;
    if (g_k_reactor.init_state < 0) return 0;
#ifdef K_REACTOR_KQUEUE
    int kq = kqueue();
    if (kq < 0) goto fail;
    int kqfl = fcntl(kq, F_GETFD);
    if (kqfl >= 0) fcntl(kq, F_SETFD, kqfl | FD_CLOEXEC);
    g_k_reactor.kfd = kq;
    struct kevent kev;
    EV_SET(&kev, 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
    if (kevent(kq, &kev, 1, NULL, 0, NULL) != 0) goto fail;
#else
    int ep = k_rt_fi("rt.os.reactor_init_fail") ? -1 : epoll_create1(EPOLL_CLOEXEC);
    if (ep < 0) goto fail;
    g_k_reactor.kfd = ep;
    int efd = k_rt_fi("rt.os.reactor_efd_fail") ? -1 : eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (efd < 0) goto fail;
    g_k_reactor.wake_fd = efd;
    struct epoll_event ev;
    memset(&ev, 0, sizeof ev);
    ev.events = EPOLLIN;
    ev.data.u64 = UINT64_MAX;
    if (k_rt_fi("rt.os.reactor_add_fail") || epoll_ctl(ep, EPOLL_CTL_ADD, efd, &ev) != 0) goto fail;
#endif
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    int pr = pthread_create(&g_k_reactor.thr, &attr, k_reactor_thread, NULL);
    pthread_attr_destroy(&attr);
    if (pr != 0) goto fail;
    g_k_reactor.init_state = 1;
    return 1;
fail:
    if (g_k_reactor.kfd >= 0) { close(g_k_reactor.kfd); g_k_reactor.kfd = -1; }
    if (g_k_reactor.wake_fd >= 0) { close(g_k_reactor.wake_fd); g_k_reactor.wake_fd = -1; }
    g_k_reactor.init_state = -1;
    return 0;
}

static void k_reactor_wait_drain_locked(k_reactor_op *op) {
    if (!op->in_cb) return;
    g_k_reactor.drain_waiters++;
    while (op->in_cb) pthread_cond_wait(&g_k_reactor.drain_cv, &g_k_reactor.mu);
    g_k_reactor.drain_waiters--;
}

static int k_reactor_submit(k_reactor_op *op, int fd, int events, int64_t deadline_ns) {
    pthread_mutex_lock(&g_k_reactor.mu);
    k_reactor_wait_drain_locked(op);
    if (!k_reactor_ensure_locked()) { pthread_mutex_unlock(&g_k_reactor.mu); return 0; }
    op->fd = fd;
    op->events = events;
    op->is_cancel_wait = 0;
    op->deadline_ns = deadline_ns;
    op->heap_idx = -1;
    op->done = 0;
    op->fd_next = NULL;
    op->cancel_next = NULL;

    if (fd >= 0 && events != 0) {
        if (!k_reactor_ensure_fd_locked(fd)) { op->fd = -1; pthread_mutex_unlock(&g_k_reactor.mu); return 0; }
#ifdef K_REACTOR_KQUEUE
        k_reactor_op **head = (events == 2) ? &g_k_reactor.fd_map[fd].w_head : &g_k_reactor.fd_map[fd].r_head;
        int was_empty = (*head == NULL);
        if (was_empty && !k_reactor_kqueue_arm_locked(fd, events)) {
            op->fd = -1;
            pthread_mutex_unlock(&g_k_reactor.mu);
            return 0;
        }
        op->fd_next = *head;
        *head = op;
#else
        int had_r = (g_k_reactor.fd_map[fd].r_head != NULL);
        int had_w = (g_k_reactor.fd_map[fd].w_head != NULL);
        int had_any = had_r || had_w;
        k_reactor_op **head = (events == 2) ? &g_k_reactor.fd_map[fd].w_head : &g_k_reactor.fd_map[fd].r_head;
        int need_sync = (events == 2) ? !had_w : !had_r;
        op->fd_next = *head;
        *head = op;
        if (need_sync && !k_reactor_epoll_sync_fd_locked(fd, had_any)) {
            *head = op->fd_next;
            op->fd_next = NULL;
            op->fd = -1;
            pthread_mutex_unlock(&g_k_reactor.mu);
            return 0;
        }
#endif
    }
    if (deadline_ns > 0) {
        if (!k_reactor_heap_push_locked(op)) { k_reactor_unreg_fd_locked(op); pthread_mutex_unlock(&g_k_reactor.mu); return 0; }
        if (g_k_reactor.next_wake_ns == 0 || deadline_ns < g_k_reactor.next_wake_ns) {
            g_k_reactor.next_wake_ns = deadline_ns;
            k_reactor_wake_locked();
        }
    }
    pthread_mutex_unlock(&g_k_reactor.mu);
    return 1;
}

static int k_reactor_submit_cancel_wait(k_reactor_op *op, int cancel_pipe_rfd) {
    pthread_mutex_lock(&g_k_reactor.mu);
    k_reactor_wait_drain_locked(op);
    if (!k_reactor_ensure_locked()) { pthread_mutex_unlock(&g_k_reactor.mu); return 0; }
    if (!g_k_reactor.cancel_pipe_watching && cancel_pipe_rfd >= 0) {
#ifdef K_REACTOR_KQUEUE
        struct kevent kev;
        EV_SET(&kev, (uintptr_t)cancel_pipe_rfd, EVFILT_READ, EV_ADD | EV_ENABLE | EV_CLEAR, 0, 0, (void *)(uintptr_t)UINT64_MAX);
        if (kevent(g_k_reactor.kfd, &kev, 1, NULL, 0, NULL) == 0) g_k_reactor.cancel_pipe_watching = 1;
#else
        struct epoll_event ev;
        memset(&ev, 0, sizeof ev);
        ev.events = EPOLLIN | EPOLLET;
        ev.data.u64 = UINT64_MAX - 1;
        if (epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_ADD, cancel_pipe_rfd, &ev) == 0) g_k_reactor.cancel_pipe_watching = 1;
#endif
    }
    if (!g_k_reactor.cancel_pipe_watching) { pthread_mutex_unlock(&g_k_reactor.mu); return 0; }
    op->fd = -1;
    op->events = 0;
    op->deadline_ns = 0;
    op->heap_idx = -1;
    op->done = 0;
    op->fd_next = NULL;
    op->is_cancel_wait = 1;
    op->cancel_next = g_k_reactor.cancel_head;
    g_k_reactor.cancel_head = op;
    pthread_mutex_unlock(&g_k_reactor.mu);
    return 1;
}

static bool k_reactor_arm(k_reactor_op *op, const k_os_task_waker *waker) {
    pthread_mutex_lock(&g_k_reactor.mu);
    if (op->done != 0) {
        pthread_mutex_unlock(&g_k_reactor.mu);
        return false;
    }
    if (waker && waker->signal) op->waker = *waker;
    pthread_mutex_unlock(&g_k_reactor.mu);
    return true;
}

static int k_reactor_status(k_reactor_op *op) {
    pthread_mutex_lock(&g_k_reactor.mu);
    int d = op->done;
    pthread_mutex_unlock(&g_k_reactor.mu);
    return d;
}

static void k_reactor_cancel(k_reactor_op *op, int wait_cb) {
    pthread_mutex_lock(&g_k_reactor.mu);
    k_reactor_heap_remove_locked(op);
    k_reactor_unreg_fd_locked(op);
    k_reactor_unlink_cancel_locked(op);
    op->waker.signal = NULL;
    if (op->done == 0) op->done = 4;
    if (wait_cb) {
        k_reactor_wait_drain_locked(op);
    }
    pthread_mutex_unlock(&g_k_reactor.mu);
}

/* Detach and fail all pending reactor ops on fd BEFORE close(fd) so recycled
   FD numbers can never inherit stale waiters or cancel another socket's watch. */
static void k_reactor_on_fd_close(int fd) {
    if (fd < 0) return;
    enum { K_CLOSE_BATCH = 64 };
    k_reactor_ready_item batch[K_CLOSE_BATCH];
    pthread_mutex_lock(&g_k_reactor.mu);
    if (g_k_reactor.init_state != 1 || fd >= g_k_reactor.fd_map_cap) {
        pthread_mutex_unlock(&g_k_reactor.mu);
        return;
    }
    int had_r = (g_k_reactor.fd_map[fd].r_head != NULL);
    int had_w = (g_k_reactor.fd_map[fd].w_head != NULL);
    if (!had_r && !had_w) {
        pthread_mutex_unlock(&g_k_reactor.mu);
        return;
    }
#ifdef K_REACTOR_KQUEUE
    if (had_r) {
        struct kevent kev;
        EV_SET(&kev, (uintptr_t)fd, EVFILT_READ, EV_DELETE, 0, 0, NULL);
        kevent(g_k_reactor.kfd, &kev, 1, NULL, 0, NULL);
    }
    if (had_w) {
        struct kevent kev;
        EV_SET(&kev, (uintptr_t)fd, EVFILT_WRITE, EV_DELETE, 0, 0, NULL);
        kevent(g_k_reactor.kfd, &kev, 1, NULL, 0, NULL);
    }
#else
    epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_DEL, fd, NULL);
#endif
    for (;;) {
        int batch_len = 0;
        while (g_k_reactor.fd_map[fd].r_head && batch_len < K_CLOSE_BATCH) {
            k_reactor_op *op = g_k_reactor.fd_map[fd].r_head;
            g_k_reactor.fd_map[fd].r_head = op->fd_next;
            op->fd_next = NULL;
            op->fd = -1;
            k_reactor_collect_locked(op, 3, batch, &batch_len, K_CLOSE_BATCH);
        }
        while (g_k_reactor.fd_map[fd].w_head && batch_len < K_CLOSE_BATCH) {
            k_reactor_op *op = g_k_reactor.fd_map[fd].w_head;
            g_k_reactor.fd_map[fd].w_head = op->fd_next;
            op->fd_next = NULL;
            op->fd = -1;
            k_reactor_collect_locked(op, 3, batch, &batch_len, K_CLOSE_BATCH);
        }
        int more = (g_k_reactor.fd_map[fd].r_head != NULL || g_k_reactor.fd_map[fd].w_head != NULL);
        if (batch_len == 0) break;
        pthread_mutex_unlock(&g_k_reactor.mu);
        for (int i = 0; i < batch_len; i++) {
            batch[i].waker.signal(batch[i].waker.context, K_OS_WAKE_READY);
        }
        pthread_mutex_lock(&g_k_reactor.mu);
        for (int i = 0; i < batch_len; i++) batch[i].op->in_cb = 0;
        if (g_k_reactor.drain_waiters > 0) pthread_cond_broadcast(&g_k_reactor.drain_cv);
        if (!more) break;
    }
    pthread_mutex_unlock(&g_k_reactor.mu);
}
#endif /* K_HAVE_IO_REACTOR */

typedef struct {
    k_os_foreign_task task;
    int64_t delay_ms;
    int64_t deadline_ns;
#ifdef K_HAVE_IO_REACTOR
    k_reactor_op rop;
    int started, cancelled;
#else
    k_mutex mu;
    k_cond cv;
#ifdef _WIN32
    HANDLE thr;
#else
    pthread_t thr;
#endif
    int started, done, cancelled, thr_started, thr_joined;
    k_os_task_waker waker;
#endif
} k_os_timer;

#ifdef K_HAVE_IO_REACTOR
static k_task_poll k_os_timer_poll(void *frame, void *result) {
    k_os_timer *t = (k_os_timer *)frame;
    if (t->delay_ms <= 0) {
        *(int32_t *)result = 0;
        return K_OS_POLL_READY;
    }
    if (t->cancelled) return K_OS_POLL_ERROR;
    if (!t->started) {
        t->started = 1;
        t->deadline_ns = k_os_deadline_ns(t->delay_ms);
        if (k_rt_fi("rt.os.timer_thr") || !k_reactor_submit(&t->rop, -1, 0, t->deadline_ns)) {
            return K_OS_POLL_ERROR;
        }
    }
    int st = k_reactor_status(&t->rop);
    if (st == 1 || st == 2) {
        *(int32_t *)result = 0;
        return K_OS_POLL_READY;
    }
    if (st == 3 || st == 4) return K_OS_POLL_ERROR;
    return K_OS_POLL_PENDING;
}
static void k_os_timer_cancel(void *frame) {
    k_os_timer *t = (k_os_timer *)frame;
    t->cancelled = 1;
    if (t->started) k_reactor_cancel(&t->rop, 0);
}
static bool k_os_timer_drain(void *frame) {
    k_os_timer *t = (k_os_timer *)frame;
    t->cancelled = 1;
    if (t->started) k_reactor_cancel(&t->rop, 1);
    return true;
}
static void k_os_timer_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_os_timer *t = (k_os_timer *)frame;
    if (t->started) k_reactor_cancel(&t->rop, 1);
    free(t);
}
static bool k_os_timer_arm(void *frame, const k_os_task_waker *waker) {
    k_os_timer *t = (k_os_timer *)frame;
    if (!t->started || t->cancelled) return false;
    return k_reactor_arm(&t->rop, waker);
}
#else
#ifdef _WIN32
static DWORD WINAPI k_os_timer_worker(LPVOID opaque)
#else
static void *k_os_timer_worker(void *opaque)
#endif
{
    k_os_timer *t = (k_os_timer *)opaque;
    k_mutex_lock(&t->mu);
    while (!t->cancelled) {
        int64_t now = k_os_clock_ns();
        if (now >= t->deadline_ns) break;
        int64_t rem_ms = (t->deadline_ns - now + 999999) / 1000000;
        if (rem_ms > 10000) rem_ms = 10000;
        k_os_cond_wait_ms(&t->cv, &t->mu, rem_ms);
    }
    t->done = 1;
    k_os_task_waker w = t->waker;
    t->waker.signal = NULL;
    k_mutex_unlock(&t->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return 0;
}

static k_task_poll k_os_timer_poll(void *frame, void *result) {
    k_os_timer *t = (k_os_timer *)frame;
    if (t->delay_ms <= 0) {
        *(int32_t *)result = 0;
        return K_OS_POLL_READY;
    }
    k_mutex_lock(&t->mu);
    if (t->done) {
        k_mutex_unlock(&t->mu);
        *(int32_t *)result = 0;
        return K_OS_POLL_READY;
    }
    if (t->cancelled) {
        k_mutex_unlock(&t->mu);
        return K_OS_POLL_ERROR;
    }
    if (!t->started) {
        t->started = 1;
        t->deadline_ns = k_os_deadline_ns(t->delay_ms);
#ifdef _WIN32
        t->thr = k_rt_fi("rt.os.timer_thr") ? NULL : CreateThread(NULL, 0, k_os_timer_worker, t, 0, NULL);
        if (!t->thr) {
            t->done = 1;
            k_mutex_unlock(&t->mu);
            return K_OS_POLL_ERROR;
        }
#else
        if (k_rt_fi("rt.os.timer_thr") || pthread_create(&t->thr, NULL, k_os_timer_worker, t) != 0) {
            t->done = 1;
            k_mutex_unlock(&t->mu);
            return K_OS_POLL_ERROR;
        }
#endif
        t->thr_started = 1;
    }
    k_mutex_unlock(&t->mu);
    return K_OS_POLL_PENDING;
}

static void k_os_timer_cancel(void *frame) {
    k_os_timer *t = (k_os_timer *)frame;
    k_mutex_lock(&t->mu);
    t->cancelled = 1;
    t->waker.signal = NULL;
    k_cond_signal(&t->cv);
    k_mutex_unlock(&t->mu);
}

static bool k_os_timer_drain(void *frame) {
    k_os_timer *t = (k_os_timer *)frame;
    k_os_timer_cancel(frame);
    if (t->thr_started && !t->thr_joined) {
#ifdef _WIN32
        WaitForSingleObject(t->thr, INFINITE);
        CloseHandle(t->thr);
        t->thr = NULL;
#else
        pthread_join(t->thr, NULL);
#endif
        t->thr_joined = 1;
    }
    return true;
}

static void k_os_timer_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_os_timer *t = (k_os_timer *)frame;
    k_os_timer_drain(frame);
#ifndef _WIN32
    pthread_cond_destroy(&t->cv);
    pthread_mutex_destroy(&t->mu);
#endif
    free(t);
}

static bool k_os_timer_arm(void *frame, const k_os_task_waker *waker) {
    k_os_timer *t = (k_os_timer *)frame;
    k_mutex_lock(&t->mu);
    if (t->done || t->cancelled) {
        k_mutex_unlock(&t->mu);
        return false;
    }
    if (waker && waker->signal) t->waker = *waker;
    k_mutex_unlock(&t->mu);
    return true;
}
#endif /* K_HAVE_IO_REACTOR */

K_API uint64_t k_os_timer_open(int64_t ms) {
    if (g_k_tls_vclock) return k_vtimer_open(g_k_tls_vclock, ms);
    k_os_timer *t = (k_os_timer *)calloc(1, sizeof(*t));
    if (!t) return 0;
#ifndef K_HAVE_IO_REACTOR
#ifdef _WIN32
    k_mutex_init(&t->mu);
    k_os_cond_init_mono(&t->cv);
#else
    if (k_mutex_init(&t->mu) != 0) { free(t); return 0; }
    if (k_os_cond_init_mono(&t->cv) != 0) { pthread_mutex_destroy(&t->mu); free(t); return 0; }
#endif
#endif
    t->delay_ms = ms > 0 ? ms : 0;
    t->task.abi_version = 1;
    t->task.struct_size = (uint32_t)sizeof(t->task);
    t->task.result_size = sizeof(int32_t);
    t->task.frame = t;
    t->task.poll = k_os_timer_poll;
    t->task.request_cancel = k_os_timer_cancel;
    t->task.drain = k_os_timer_drain;
    t->task.finish = k_os_timer_finish;
    t->task.arm = k_os_timer_arm;
    return (uint64_t)(uintptr_t)&t->task;
}

K_API void k_os_timer_discard(uint64_t token) {
    if (!token) return;
    k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)token;
    ft->finish(ft->frame, 0, false);
}

typedef struct {
    k_os_foreign_task task;
    uint8_t *argv_buf, *out_buf, *err_buf;
    int64_t argv_len, out_len, err_len;
    int64_t timeout_ms, deadline_ns;
    k_mutex mu;
    k_cond cv;
#ifdef _WIN32
    HANDLE thr, proc, job, cancel_ev;
#else
    pthread_t thr;
    pid_t pid;
    int cancel_pipe[2];
    int killed, reaped;
#endif
    int started, done, cancelled, thr_started, thr_joined;
    int32_t exit_code;
    k_os_task_waker waker;
} k_os_spawn_task;

#ifdef _WIN32
static DWORD WINAPI k_os_spawn_worker(LPVOID opaque) {
    k_os_spawn_task *st = (k_os_spawn_task *)opaque;
    int64_t deadline_ns = k_os_deadline_ns(st->timeout_ms);
    HANDLE handles[2] = { st->proc, st->cancel_ev };
    int32_t code = -1;
    for (;;) {
        DWORD wait_ms = INFINITE;
        int chunked = 0;
        if (deadline_ns > 0) {
            int64_t rem_ns = deadline_ns - k_os_clock_ns();
            int64_t rem_ms = rem_ns <= 0 ? 0 : (rem_ns + 999999LL) / 1000000LL;
            if (rem_ms > 0x7fffffffLL) { wait_ms = 0x7fffffffU; chunked = 1; }
            else wait_ms = (DWORD)rem_ms;
        }
        DWORD r = WaitForMultipleObjects(2, handles, FALSE, wait_ms);
        if (r == WAIT_OBJECT_0) {
            DWORD ec = 0;
            code = GetExitCodeProcess(st->proc, &ec) ? (int32_t)ec : -1;
            break;
        }
        if (r == WAIT_TIMEOUT && chunked && k_os_clock_ns() < deadline_ns) continue;
#ifndef __TINYC__
        if (st->job) TerminateJobObject(st->job, 128 + 9);
#endif
        TerminateProcess(st->proc, 128 + 9);
        WaitForSingleObject(st->proc, INFINITE);
        code = 128 + 9;
        break;
    }
    if (st->job) { CloseHandle(st->job); st->job = NULL; }
    CloseHandle(st->proc);
    st->proc = NULL;
    k_mutex_lock(&st->mu);
    st->exit_code = code;
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    k_mutex_unlock(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return 0;
}
#else
static void k_os_spawn_pipe_wake(int p[2]) {
    if (p[1] >= 0) {
        uint8_t b = 1;
        ssize_t w = write(p[1], &b, 1);
        (void)w;
    }
}

static void *k_os_spawn_worker(void *opaque) {
    k_os_spawn_task *st = (k_os_spawn_task *)opaque;
    k_mutex_lock(&st->mu);
    for (;;) {
        int status = 0;
        pid_t r = waitpid(st->pid, &status, WNOHANG);
        if (r == st->pid) {
            st->exit_code = WIFEXITED(status) ? WEXITSTATUS(status)
                          : WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1;
            st->reaped = 1;
            break;
        }
        if (r < 0 && errno != EINTR) {
            st->exit_code = -1;
            st->reaped = 1;
            break;
        }
        if (st->cancelled || (st->deadline_ns > 0 && k_os_clock_ns() >= st->deadline_ns)) {
            pid_t pid = st->pid;
            int already_killed = st->killed;
            st->killed = 1;
            k_mutex_unlock(&st->mu);
            int kst = 0;
            int got = 0;
            if (!already_killed) {
                got = k_os_kill_tree_and_reap(pid, &kst);
            } else {
                for (;;) {
                    pid_t wr = k_rt_fi("rt.os.spawn_wait_eintr") ? (errno = EINTR, (pid_t)-1)
                             : k_rt_fi("rt.os.spawn_wait_fail") ? (errno = ECHILD, (pid_t)-1)
                             : waitpid(pid, &kst, 0);
                    if (wr == pid) { got = 1; break; }
                    if (wr < 0 && errno == EINTR) continue;
                    break;
                }
            }
            k_mutex_lock(&st->mu);
            st->exit_code = got ? (WIFEXITED(kst) ? WEXITSTATUS(kst)
                                : WIFSIGNALED(kst) ? 128 + WTERMSIG(kst) : -1)
                                : -1;
            st->reaped = 1;
            break;
        }
        pid_t pid = st->pid;
        int64_t dl = st->deadline_ns;
        int wake_fd = st->cancel_pipe[0];
        k_mutex_unlock(&st->mu);
        k_os_wait_pid_event(pid, dl, wake_fd);
        k_mutex_lock(&st->mu);
    }
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    k_mutex_unlock(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return NULL;
}
#endif

static k_task_poll k_os_spawn_task_poll(void *frame, void *result) {
    k_os_spawn_task *st = (k_os_spawn_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done) {
        int32_t code = st->exit_code;
        k_mutex_unlock(&st->mu);
        *(int32_t *)result = code;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        k_mutex_unlock(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->started) {
        st->started = 1;
        sl_u8 argv = { st->argv_buf, st->argv_len };
        sl_u8 outp = { st->out_buf, st->out_len };
        sl_u8 errp = { st->err_buf, st->err_len };
#ifdef _WIN32
        if (!k_os_spawn_raw(argv, outp, errp, &st->proc, &st->job)) {
            st->exit_code = -1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
        st->thr = k_rt_fi("rt.os.spawn_thr") ? NULL : CreateThread(NULL, 0, k_os_spawn_worker, st, 0, NULL);
        if (!st->thr) {
#ifndef __TINYC__
            if (st->job) { TerminateJobObject(st->job, 128 + 9); CloseHandle(st->job); st->job = NULL; }
#endif
            TerminateProcess(st->proc, 128 + 9);
            WaitForSingleObject(st->proc, INFINITE);
            CloseHandle(st->proc);
            st->proc = NULL;
            st->exit_code = -1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
#else
        if (!k_os_spawn_raw(argv, outp, errp, &st->pid)) {
            st->exit_code = -1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
        st->deadline_ns = k_os_deadline_ns(st->timeout_ms);
        if (k_rt_fi("rt.os.spawn_thr") || pthread_create(&st->thr, NULL, k_os_spawn_worker, st) != 0) {
            (void)kill(-st->pid, SIGKILL);
            (void)kill(st->pid, SIGKILL);
            while (waitpid(st->pid, NULL, 0) < 0 && errno == EINTR) {}
            st->reaped = 1;
            st->exit_code = -1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
#endif
        st->thr_started = 1;
    }
    k_mutex_unlock(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_os_spawn_task_cancel(void *frame) {
    k_os_spawn_task *st = (k_os_spawn_task *)frame;
    k_mutex_lock(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
#ifdef _WIN32
    if (st->cancel_ev) SetEvent(st->cancel_ev);
#else
    if (st->started && !st->reaped && !st->killed && st->pid > 0) {
        (void)kill(-st->pid, SIGKILL);
        (void)kill(st->pid, SIGKILL);
        st->killed = 1;
    }
    k_os_spawn_pipe_wake(st->cancel_pipe);
    k_cond_signal(&st->cv);
#endif
    k_mutex_unlock(&st->mu);
}

static bool k_os_spawn_task_drain(void *frame) {
    k_os_spawn_task *st = (k_os_spawn_task *)frame;
    k_os_spawn_task_cancel(frame);
    if (st->thr_started && !st->thr_joined) {
#ifdef _WIN32
        WaitForSingleObject(st->thr, INFINITE);
        CloseHandle(st->thr);
        st->thr = NULL;
#else
        pthread_join(st->thr, NULL);
#endif
        st->thr_joined = 1;
    }
    return true;
}

static void k_os_spawn_task_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_os_spawn_task *st = (k_os_spawn_task *)frame;
    k_os_spawn_task_drain(frame);
#ifdef _WIN32
    if (st->cancel_ev) CloseHandle(st->cancel_ev);
#else
    if (st->cancel_pipe[0] >= 0) close(st->cancel_pipe[0]);
    if (st->cancel_pipe[1] >= 0) close(st->cancel_pipe[1]);
    pthread_cond_destroy(&st->cv);
    pthread_mutex_destroy(&st->mu);
#endif
    free(st->argv_buf);
    free(st->out_buf);
    free(st->err_buf);
    free(st);
}

static bool k_os_spawn_task_arm(void *frame, const k_os_task_waker *waker) {
    k_os_spawn_task *st = (k_os_spawn_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done || st->cancelled) {
        k_mutex_unlock(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    k_mutex_unlock(&st->mu);
    return true;
}

K_API uint64_t k_os_spawn_task_open(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                                    int64_t timeout_ms) {
    k_os_spawn_task *st = (k_os_spawn_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
#ifdef _WIN32
    k_mutex_init(&st->mu);
    k_os_cond_init_mono(&st->cv);
    st->cancel_ev = CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!st->cancel_ev) { free(st); return 0; }
#else
    st->cancel_pipe[0] = st->cancel_pipe[1] = -1;
    if (k_mutex_init(&st->mu) != 0) { free(st); return 0; }
    if (k_os_cond_init_mono(&st->cv) != 0) { pthread_mutex_destroy(&st->mu); free(st); return 0; }
    if (k_rt_fi("rt.os.spawn_cancel_pipe_fail") || k_posix_pipe_cloexec(st->cancel_pipe, 1) != 0) {
        st->cancel_pipe[0] = st->cancel_pipe[1] = -1;
    }
#endif
    st->argv_buf = k_os_dup_slice(argv, &st->argv_len);
    st->out_buf = k_os_dup_slice(out_path, &st->out_len);
    st->err_buf = k_os_dup_slice(err_path, &st->err_len);
    st->timeout_ms = timeout_ms > 0 ? timeout_ms : 0;
    st->exit_code = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_os_spawn_task_poll;
    st->task.request_cancel = k_os_spawn_task_cancel;
    st->task.drain = k_os_spawn_task_drain;
    st->task.finish = k_os_spawn_task_finish;
    st->task.arm = k_os_spawn_task_arm;
    return (uint64_t)(uintptr_t)&st->task;
}

K_API void k_os_spawn_task_discard(uint64_t token) {
    if (!token) return;
    k_os_spawn_task_finish((void *)(uintptr_t)token, 0, false);
}

/* Cancellable async file read: worker reads chunks into a heap buffer,
   checking cancellation between chunks; K transfers bytes into its own
   data stack via k_os_file_buf_take on the driving thread. */
typedef struct {
    k_os_foreign_task task;
    uint8_t *path_buf;
    int64_t path_len;
    k_mutex mu;
    k_cond cb_cv;
#ifdef _WIN32
    HANDLE thr;
#else
    pthread_t thr;
#endif
    int started, done, cancelled, delivered, thr_started, thr_detached, in_cb, refs;
    k_os_file_buf *buf;
    k_os_task_waker waker;
} k_os_file_read_task;

static void k_os_file_read_destroy(k_os_file_read_task *rt) {
    if (rt->buf) { k_os_file_buf_destroy(rt->buf); rt->buf = NULL; }
#ifndef _WIN32
    pthread_cond_destroy(&rt->cb_cv);
    pthread_mutex_destroy(&rt->mu);
#endif
    free(rt->path_buf);
    free(rt);
}

static int k_os_file_read_is_cancelled(void *ctx) {
    k_os_file_read_task *rt = (k_os_file_read_task *)ctx;
    k_mutex_lock(&rt->mu);
    int c = rt->cancelled;
    k_mutex_unlock(&rt->mu);
    return c;
}

#ifdef _WIN32
static DWORD WINAPI k_os_file_read_worker(LPVOID opaque)
#else
static void *k_os_file_read_worker(void *opaque)
#endif
{
    k_os_file_read_task *rt = (k_os_file_read_task *)opaque;
    sl_u8 path = { rt->path_buf, rt->path_len };
    k_os_file_buf *res = k_os_file_read_into_buf(path, k_os_file_read_is_cancelled, rt);
    k_mutex_lock(&rt->mu);
    if (rt->cancelled) {
        k_os_file_buf_destroy(res);
        res = NULL;
    }
    rt->buf = res;
    rt->done = 1;
    k_os_task_waker w = rt->waker;
    rt->waker.signal = NULL;
    if (w.signal) {
        rt->in_cb = 1;
        k_mutex_unlock(&rt->mu);
        w.signal(w.context, K_OS_WAKE_READY);
        k_mutex_lock(&rt->mu);
        rt->in_cb = 0;
        k_cond_broadcast(&rt->cb_cv);
    }
    int last = (--rt->refs == 0);
    k_mutex_unlock(&rt->mu);
    if (last) k_os_file_read_destroy(rt);
    return 0;
}

static k_task_poll k_os_file_read_poll(void *frame, void *result) {
    k_os_file_read_task *rt = (k_os_file_read_task *)frame;
    k_mutex_lock(&rt->mu);
    if (rt->done) {
        uint64_t id = (uint64_t)(uintptr_t)rt->buf;
        rt->buf = NULL;
        rt->delivered = 1;
        k_mutex_unlock(&rt->mu);
        *(uint64_t *)result = id;
        return K_OS_POLL_READY;
    }
    if (rt->cancelled) {
        k_mutex_unlock(&rt->mu);
        return K_OS_POLL_ERROR;
    }
    if (!rt->started) {
        rt->started = 1;
        if (!rt->path_buf || rt->path_len <= 0) {
            rt->done = 1;
            rt->delivered = 1;
            k_mutex_unlock(&rt->mu);
            *(uint64_t *)result = 0;
            return K_OS_POLL_READY;
        }
        rt->refs++;
#ifdef _WIN32
        rt->thr = k_rt_fi("rt.os.fileread_thr") ? NULL : CreateThread(NULL, 0, k_os_file_read_worker, rt, 0, NULL);
        if (!rt->thr) {
            rt->refs--;
            rt->done = 1;
            rt->delivered = 1;
            k_mutex_unlock(&rt->mu);
            *(uint64_t *)result = 0;
            return K_OS_POLL_READY;
        }
#else
        if (k_rt_fi("rt.os.fileread_thr") || pthread_create(&rt->thr, NULL, k_os_file_read_worker, rt) != 0) {
            rt->refs--;
            rt->done = 1;
            rt->delivered = 1;
            k_mutex_unlock(&rt->mu);
            *(uint64_t *)result = 0;
            return K_OS_POLL_READY;
        }
#endif
        rt->thr_started = 1;
    }
    k_mutex_unlock(&rt->mu);
    return K_OS_POLL_PENDING;
}

static void k_os_file_read_cancel(void *frame) {
    k_os_file_read_task *rt = (k_os_file_read_task *)frame;
    k_mutex_lock(&rt->mu);
    rt->cancelled = 1;
    rt->waker.signal = NULL;
    k_mutex_unlock(&rt->mu);
}

static bool k_os_file_read_drain(void *frame) {
    k_os_file_read_cancel(frame);
    return true;
}

static void k_os_file_read_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_os_file_read_task *rt = (k_os_file_read_task *)frame;
    k_mutex_lock(&rt->mu);
    rt->cancelled = 1;
    rt->waker.signal = NULL;
    while (rt->in_cb) k_cond_wait(&rt->cb_cv, &rt->mu);
    if (rt->thr_started && !rt->thr_detached) {
#ifdef _WIN32
        CloseHandle(rt->thr);
        rt->thr = NULL;
#else
        pthread_detach(rt->thr);
#endif
        rt->thr_detached = 1;
    }
    int last = (--rt->refs == 0);
    k_mutex_unlock(&rt->mu);
    if (last) k_os_file_read_destroy(rt);
}

static bool k_os_file_read_arm(void *frame, const k_os_task_waker *waker) {
    k_os_file_read_task *rt = (k_os_file_read_task *)frame;
    k_mutex_lock(&rt->mu);
    if (rt->done || rt->cancelled) {
        k_mutex_unlock(&rt->mu);
        return false;
    }
    if (waker && waker->signal) rt->waker = *waker;
    k_mutex_unlock(&rt->mu);
    return true;
}

K_API uint64_t k_os_file_read_open(sl_u8 path) {
    k_os_file_read_task *rt = (k_os_file_read_task *)calloc(1, sizeof(*rt));
    if (!rt) return 0;
#ifdef _WIN32
    k_mutex_init(&rt->mu);
    k_cond_init(&rt->cb_cv);
#else
    if (k_mutex_init(&rt->mu) != 0) { free(rt); return 0; }
    if (k_cond_init(&rt->cb_cv) != 0) { pthread_mutex_destroy(&rt->mu); free(rt); return 0; }
#endif
    rt->refs = 1;
    rt->path_buf = k_os_dup_slice(path, &rt->path_len);
    rt->task.abi_version = 1;
    rt->task.struct_size = (uint32_t)sizeof(rt->task);
    rt->task.result_size = sizeof(uint64_t);
    rt->task.frame = rt;
    rt->task.poll = k_os_file_read_poll;
    rt->task.request_cancel = k_os_file_read_cancel;
    rt->task.drain = k_os_file_read_drain;
    rt->task.finish = k_os_file_read_finish;
    rt->task.arm = k_os_file_read_arm;
    return (uint64_t)(uintptr_t)&rt->task;
}

K_API void k_os_file_read_discard(uint64_t token) {
    if (!token) return;
    k_os_file_read_finish((void *)(uintptr_t)token, 0, false);
}

/* Cancellable async file write (plain or atomic temp-file + fsync + rename). */
typedef struct {
    k_os_foreign_task task;
    uint8_t *path_buf;
    int64_t path_len;
    uint8_t *data_buf;
    int64_t data_len;
    uint8_t atomic;
    uint8_t oom;
    k_mutex mu;
    k_cond cb_cv;
#ifdef _WIN32
    HANDLE thr;
#else
    pthread_t thr;
#endif
    int started, done, cancelled, thr_started, thr_detached, in_cb, refs;
    int32_t ok;
    k_os_task_waker waker;
} k_os_file_write_task;

static void k_os_file_write_destroy(k_os_file_write_task *wt) {
#ifndef _WIN32
    pthread_cond_destroy(&wt->cb_cv);
    pthread_mutex_destroy(&wt->mu);
#endif
    free(wt->path_buf);
    free(wt->data_buf);
    free(wt);
}

static int k_os_file_write_is_cancelled(void *ctx) {
    k_os_file_write_task *wt = (k_os_file_write_task *)ctx;
    k_mutex_lock(&wt->mu);
    int c = wt->cancelled;
    k_mutex_unlock(&wt->mu);
    return c;
}

#ifdef _WIN32
static DWORD WINAPI k_os_file_write_worker(LPVOID opaque)
#else
static void *k_os_file_write_worker(void *opaque)
#endif
{
    k_os_file_write_task *wt = (k_os_file_write_task *)opaque;
    sl_u8 path = { wt->path_buf, wt->path_len };
    sl_u8 data = { wt->data_buf, wt->data_len };
    uint8_t ok = k_os_file_write_from_buf(path, data, wt->atomic,
                                          k_os_file_write_is_cancelled, wt);
    k_mutex_lock(&wt->mu);
    wt->ok = (ok && !wt->cancelled) ? 1 : 0;
    wt->done = 1;
    k_os_task_waker w = wt->waker;
    wt->waker.signal = NULL;
    if (w.signal) {
        wt->in_cb = 1;
        k_mutex_unlock(&wt->mu);
        w.signal(w.context, K_OS_WAKE_READY);
        k_mutex_lock(&wt->mu);
        wt->in_cb = 0;
        k_cond_broadcast(&wt->cb_cv);
    }
    int last = (--wt->refs == 0);
    k_mutex_unlock(&wt->mu);
    if (last) k_os_file_write_destroy(wt);
    return 0;
}

static k_task_poll k_os_file_write_poll(void *frame, void *result) {
    k_os_file_write_task *wt = (k_os_file_write_task *)frame;
    k_mutex_lock(&wt->mu);
    if (wt->done) {
        int32_t ok = wt->ok;
        k_mutex_unlock(&wt->mu);
        *(int32_t *)result = ok;
        return K_OS_POLL_READY;
    }
    if (wt->cancelled) {
        k_mutex_unlock(&wt->mu);
        return K_OS_POLL_ERROR;
    }
    if (!wt->started) {
        wt->started = 1;
        if (wt->oom || !wt->path_buf || wt->path_len <= 0) {
            wt->ok = 0;
            wt->done = 1;
            k_mutex_unlock(&wt->mu);
            *(int32_t *)result = 0;
            return K_OS_POLL_READY;
        }
        wt->refs++;
#ifdef _WIN32
        wt->thr = k_rt_fi("rt.os.filewrite_thr") ? NULL : CreateThread(NULL, 0, k_os_file_write_worker, wt, 0, NULL);
        if (!wt->thr) {
            wt->refs--;
            wt->ok = 0;
            wt->done = 1;
            k_mutex_unlock(&wt->mu);
            *(int32_t *)result = 0;
            return K_OS_POLL_READY;
        }
#else
        if (k_rt_fi("rt.os.filewrite_thr") || pthread_create(&wt->thr, NULL, k_os_file_write_worker, wt) != 0) {
            wt->refs--;
            wt->ok = 0;
            wt->done = 1;
            k_mutex_unlock(&wt->mu);
            *(int32_t *)result = 0;
            return K_OS_POLL_READY;
        }
#endif
        wt->thr_started = 1;
    }
    k_mutex_unlock(&wt->mu);
    return K_OS_POLL_PENDING;
}

static void k_os_file_write_cancel(void *frame) {
    k_os_file_write_task *wt = (k_os_file_write_task *)frame;
    k_mutex_lock(&wt->mu);
    wt->cancelled = 1;
    wt->waker.signal = NULL;
    k_mutex_unlock(&wt->mu);
}

static bool k_os_file_write_drain(void *frame) {
    k_os_file_write_cancel(frame);
    return true;
}

static void k_os_file_write_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_os_file_write_task *wt = (k_os_file_write_task *)frame;
    k_mutex_lock(&wt->mu);
    wt->cancelled = 1;
    wt->waker.signal = NULL;
    while (wt->in_cb) k_cond_wait(&wt->cb_cv, &wt->mu);
    if (wt->thr_started && !wt->thr_detached) {
#ifdef _WIN32
        CloseHandle(wt->thr);
        wt->thr = NULL;
#else
        pthread_detach(wt->thr);
#endif
        wt->thr_detached = 1;
    }
    int last = (--wt->refs == 0);
    k_mutex_unlock(&wt->mu);
    if (last) k_os_file_write_destroy(wt);
}

static bool k_os_file_write_arm(void *frame, const k_os_task_waker *waker) {
    k_os_file_write_task *wt = (k_os_file_write_task *)frame;
    k_mutex_lock(&wt->mu);
    if (wt->done || wt->cancelled) {
        k_mutex_unlock(&wt->mu);
        return false;
    }
    if (waker && waker->signal) wt->waker = *waker;
    k_mutex_unlock(&wt->mu);
    return true;
}

K_API uint64_t k_os_file_write_open(sl_u8 path, sl_u8 data, uint8_t atomic) {
    k_os_file_write_task *wt = (k_os_file_write_task *)calloc(1, sizeof(*wt));
    if (!wt) return 0;
#ifdef _WIN32
    k_mutex_init(&wt->mu);
    k_cond_init(&wt->cb_cv);
#else
    if (k_mutex_init(&wt->mu) != 0) { free(wt); return 0; }
    if (k_cond_init(&wt->cb_cv) != 0) { pthread_mutex_destroy(&wt->mu); free(wt); return 0; }
#endif
    wt->refs = 1;
    wt->path_buf = k_os_dup_slice(path, &wt->path_len);
    if (data.len > 0) {
        wt->data_buf = k_os_dup_slice(data, &wt->data_len);
        if (!wt->data_buf) wt->oom = 1;
    }
    wt->atomic = atomic ? 1 : 0;
    wt->task.abi_version = 1;
    wt->task.struct_size = (uint32_t)sizeof(wt->task);
    wt->task.result_size = sizeof(int32_t);
    wt->task.frame = wt;
    wt->task.poll = k_os_file_write_poll;
    wt->task.request_cancel = k_os_file_write_cancel;
    wt->task.drain = k_os_file_write_drain;
    wt->task.finish = k_os_file_write_finish;
    wt->task.arm = k_os_file_write_arm;
    return (uint64_t)(uintptr_t)&wt->task;
}

K_API void k_os_file_write_discard(uint64_t token) {
    if (!token) return;
    k_os_file_write_finish((void *)(uintptr_t)token, 0, false);
}

#else /* WASI or single-threaded standalone build without K_NEED_TASK_WAIT */

typedef struct {
    k_os_foreign_task task;
    int64_t delay_ms;
    int64_t deadline_ns;
    int started;
} k_os_timer_st;

static k_task_poll k_os_timer_st_poll(void *frame, void *result) {
    k_os_timer_st *t = (k_os_timer_st *)frame;
    if (t->delay_ms <= 0) { *(int32_t *)result = 0; return K_OS_POLL_READY; }
    if (!t->started) {
        t->started = 1;
        t->deadline_ns = k_os_deadline_ns(t->delay_ms);
    }
    if (k_os_clock_ns() >= t->deadline_ns) {
        *(int32_t *)result = 0;
        return K_OS_POLL_READY;
    }
    return K_OS_POLL_PENDING;
}

static bool k_os_noop_drain(void *frame) { (void)frame; return true; }
static void k_os_free_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started; free(frame);
}
static bool k_os_noop_arm(void *frame, const k_os_task_waker *waker) {
    (void)frame; (void)waker; return false;
}
static k_task_poll k_os_spawn_unsupported_poll(void *frame, void *result) {
    (void)frame; *(int32_t *)result = -1; return K_OS_POLL_READY;
}

K_API uint64_t k_os_timer_open(int64_t ms) {
    if (g_k_tls_vclock) return k_vtimer_open(g_k_tls_vclock, ms);
    k_os_timer_st *t = (k_os_timer_st *)calloc(1, sizeof(*t));
    if (!t) return 0;
    t->delay_ms = ms > 0 ? ms : 0;
    t->task.abi_version = 1;
    t->task.struct_size = (uint32_t)sizeof(t->task);
    t->task.result_size = sizeof(int32_t);
    t->task.frame = t;
    t->task.poll = k_os_timer_st_poll;
    t->task.drain = k_os_noop_drain;
    t->task.finish = k_os_free_finish;
    t->task.arm = k_os_noop_arm;
    return (uint64_t)(uintptr_t)&t->task;
}
K_API void k_os_timer_discard(uint64_t token) {
    if (!token) return;
    k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)token;
    ft->finish(ft->frame, 0, false);
}
K_API uint64_t k_os_spawn_task_open(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                                    int64_t timeout_ms) {
    (void)argv; (void)out_path; (void)err_path; (void)timeout_ms;
    k_os_foreign_task *t = (k_os_foreign_task *)calloc(1, sizeof(*t));
    if (!t) return 0;
    t->abi_version = 1;
    t->struct_size = (uint32_t)sizeof(*t);
    t->result_size = sizeof(int32_t);
    t->frame = t;
    t->poll = k_os_spawn_unsupported_poll;
    t->drain = k_os_noop_drain;
    t->finish = k_os_free_finish;
    t->arm = k_os_noop_arm;
    return (uint64_t)(uintptr_t)t;
}
K_API void k_os_spawn_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}

typedef struct {
    k_os_foreign_task task;
    uint8_t *path_buf;
    int64_t path_len;
} k_os_file_read_st;

static k_task_poll k_os_file_read_st_poll(void *frame, void *result) {
    k_os_file_read_st *rt = (k_os_file_read_st *)frame;
    sl_u8 path = { rt->path_buf, rt->path_len };
    k_os_file_buf *b = k_os_file_read_into_buf(path, NULL, NULL);
    *(uint64_t *)result = (uint64_t)(uintptr_t)b;
    return K_OS_POLL_READY;
}

static void k_os_file_read_st_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_os_file_read_st *rt = (k_os_file_read_st *)frame;
    free(rt->path_buf);
    free(rt);
}

K_API uint64_t k_os_file_read_open(sl_u8 path) {
    k_os_file_read_st *rt = (k_os_file_read_st *)calloc(1, sizeof(*rt));
    if (!rt) return 0;
    rt->path_buf = k_os_dup_slice(path, &rt->path_len);
    rt->task.abi_version = 1;
    rt->task.struct_size = (uint32_t)sizeof(rt->task);
    rt->task.result_size = sizeof(uint64_t);
    rt->task.frame = rt;
    rt->task.poll = k_os_file_read_st_poll;
    rt->task.drain = k_os_noop_drain;
    rt->task.finish = k_os_file_read_st_finish;
    rt->task.arm = k_os_noop_arm;
    return (uint64_t)(uintptr_t)&rt->task;
}

K_API void k_os_file_read_discard(uint64_t token) {
    if (!token) return;
    k_os_file_read_st_finish((void *)(uintptr_t)token, 0, false);
}

typedef struct {
    k_os_foreign_task task;
    uint8_t *path_buf;
    int64_t path_len;
    uint8_t *data_buf;
    int64_t data_len;
    uint8_t atomic;
    uint8_t oom;
} k_os_file_write_st;

static k_task_poll k_os_file_write_st_poll(void *frame, void *result) {
    k_os_file_write_st *wt = (k_os_file_write_st *)frame;
    if (wt->oom || !wt->path_buf || wt->path_len <= 0) {
        *(int32_t *)result = 0;
        return K_OS_POLL_READY;
    }
    sl_u8 path = { wt->path_buf, wt->path_len };
    sl_u8 data = { wt->data_buf, wt->data_len };
    *(int32_t *)result = (int32_t)k_os_file_write_from_buf(path, data, wt->atomic, NULL, NULL);
    return K_OS_POLL_READY;
}

static void k_os_file_write_st_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_os_file_write_st *wt = (k_os_file_write_st *)frame;
    free(wt->path_buf);
    free(wt->data_buf);
    free(wt);
}

K_API uint64_t k_os_file_write_open(sl_u8 path, sl_u8 data, uint8_t atomic) {
    k_os_file_write_st *wt = (k_os_file_write_st *)calloc(1, sizeof(*wt));
    if (!wt) return 0;
    wt->path_buf = k_os_dup_slice(path, &wt->path_len);
    if (data.len > 0) {
        wt->data_buf = k_os_dup_slice(data, &wt->data_len);
        if (!wt->data_buf) wt->oom = 1;
    }
    wt->atomic = atomic ? 1 : 0;
    wt->task.abi_version = 1;
    wt->task.struct_size = (uint32_t)sizeof(wt->task);
    wt->task.result_size = sizeof(int32_t);
    wt->task.frame = wt;
    wt->task.poll = k_os_file_write_st_poll;
    wt->task.drain = k_os_noop_drain;
    wt->task.finish = k_os_file_write_st_finish;
    wt->task.arm = k_os_noop_arm;
    return (uint64_t)(uintptr_t)&wt->task;
}

K_API void k_os_file_write_discard(uint64_t token) {
    if (!token) return;
    k_os_file_write_st_finish((void *)(uintptr_t)token, 0, false);
}
#endif

/* Bounded async backpressure channels (stdlib/channel.k).
   Zero background threads: waiters park via ABI v1 `arm`/waker intrusive
   doubly-linked lists and wake directly from `try_send`, `try_recv`, `send`,
   `close`, and `release` after releasing channel locks. Works uniformly across
   multi-threaded hosts, cooperative single-threaded scopes, standalone builds,
   and 32-bit WASI. */
#if (K_NEED_THREADS || K_NEED_TASK_WAIT) && !defined(__wasi__)
#define K_CHAN_THREADED 1
#define K_CHAN_LOCK(m)   k_mutex_lock(m)
#define K_CHAN_UNLOCK(m) k_mutex_unlock(m)
static k_mutex k_chan_table_mu = K_MUTEX_INIT;
#else
#define K_CHAN_THREADED 0
#define K_CHAN_LOCK(m)   ((void)0)
#define K_CHAN_UNLOCK(m) ((void)0)
#endif

typedef struct {
    uint8_t *data;
    int64_t len;
} k_os_chan_chunk;

typedef struct k_os_chan k_os_chan;

typedef struct k_os_chan_waiter {
    k_os_foreign_task task;
    k_os_chan *ch;
    int32_t kind; /* 1 = sendable, 2 = readable */
    int is_send_task;
    uint8_t *send_data;
    int64_t send_len;
    int send_oom;
    int cancelled;
    int linked;
    int ready_notified;
    k_os_task_waker waker;
    struct k_os_chan_waiter *prev;
    struct k_os_chan_waiter *next;
} k_os_chan_waiter;

struct k_os_chan {
    uint64_t id;
    int64_t cap;
    int64_t max_chunk; /* <= 0 means unbounded per chunk */
    int64_t head;
    int64_t count;
    k_os_chan_chunk *ring;
    int closed;
    int64_t refcount; /* guarded solely by k_chan_table_mu */
#if K_CHAN_THREADED
    k_mutex mu;
    k_cond wake_cv;
#endif
    int waking;
    k_os_chan_waiter *send_head, *send_tail;
    k_os_chan_waiter *recv_head, *recv_tail;
};

/* O(1) generation-tagged channel slot table: id = (gen << 24) | (slot + 1). */
static k_os_chan **k_chan_slots = NULL;
static uint32_t k_chan_slots_cap = 0;
static uint64_t k_chan_next_gen = 0;

static k_os_chan *k_os_chan_lookup_ref(uint64_t id) {
    if (!id) return NULL;
    uint32_t slot = (uint32_t)((id & 0xFFFFFFu) - 1u);
    K_CHAN_LOCK(&k_chan_table_mu);
    k_os_chan *ch = (slot < k_chan_slots_cap && k_chan_slots[slot] && k_chan_slots[slot]->id == id)
                  ? k_chan_slots[slot] : NULL;
    if (ch) ch->refcount++;
    K_CHAN_UNLOCK(&k_chan_table_mu);
    return ch;
}

static void k_os_chan_unref(k_os_chan *ch) {
    if (!ch) return;
    K_CHAN_LOCK(&k_chan_table_mu);
    int dead = (--ch->refcount == 0);
    K_CHAN_UNLOCK(&k_chan_table_mu);
    if (!dead) return;
    if (ch->ring) {
        for (int64_t i = 0; i < ch->count; i++) {
            int64_t idx = (ch->head + i) % ch->cap;
            free(ch->ring[idx].data);
        }
        free(ch->ring);
    }
#if K_CHAN_THREADED && !defined(_WIN32)
    pthread_cond_destroy(&ch->wake_cv);
    pthread_mutex_destroy(&ch->mu);
#endif
    free(ch);
}

static void k_os_chan_unlink_waiter(k_os_chan *ch, k_os_chan_waiter *w) {
    if (!w->linked) return;
    k_os_chan_waiter **head = (w->kind == 1) ? &ch->send_head : &ch->recv_head;
    k_os_chan_waiter **tail = (w->kind == 1) ? &ch->send_tail : &ch->recv_tail;
    if (w->prev) w->prev->next = w->next;
    else *head = w->next;
    if (w->next) w->next->prev = w->prev;
    else *tail = w->prev;
    w->prev = NULL;
    w->next = NULL;
    w->linked = 0;
}

static void k_os_chan_append_waiter(k_os_chan *ch, k_os_chan_waiter *w) {
    if (w->linked) return;
    k_os_chan_waiter **head = (w->kind == 1) ? &ch->send_head : &ch->recv_head;
    k_os_chan_waiter **tail = (w->kind == 1) ? &ch->send_tail : &ch->recv_tail;
    w->prev = *tail;
    w->next = NULL;
    if (*tail) (*tail)->next = w;
    else *head = w;
    *tail = w;
    w->linked = 1;
}

static int k_os_chan_pop_waiter(k_os_chan *ch, k_os_chan_waiter **head, k_os_chan_waiter **tail,
                                k_os_task_waker *out) {
    k_os_chan_waiter *w = *head;
    if (!w) {
        out->context = NULL;
        out->signal = NULL;
        return 0;
    }
    *head = w->next;
    if (*head) (*head)->prev = NULL;
    else *tail = NULL;
    w->prev = NULL;
    w->next = NULL;
    w->linked = 0;
    w->ready_notified = 1;
    *out = w->waker;
    w->waker.signal = NULL;
    if (out->signal) ch->waking++;
    return 1;
}

static void k_os_chan_fire_wakers(k_os_chan *ch, const k_os_task_waker *wakes, int n) {
    for (int i = 0; i < n; i++) wakes[i].signal(wakes[i].context, K_OS_WAKE_READY);
    K_CHAN_LOCK(&ch->mu);
    ch->waking -= n;
#if K_CHAN_THREADED
    if (ch->waking == 0) k_cond_broadcast(&ch->wake_cv);
#endif
    K_CHAN_UNLOCK(&ch->mu);
}

static void k_os_chan_drain_all_waiters(k_os_chan *ch) {
    for (;;) {
        k_os_task_waker batch[32];
        int n = 0;
        K_CHAN_LOCK(&ch->mu);
        ch->closed = 1;
        while (n < 32 && ch->send_head) {
            k_os_chan_pop_waiter(ch, &ch->send_head, &ch->send_tail, &batch[n]);
            if (batch[n].signal) n++;
        }
        while (n < 32 && ch->recv_head) {
            k_os_chan_pop_waiter(ch, &ch->recv_head, &ch->recv_tail, &batch[n]);
            if (batch[n].signal) n++;
        }
        K_CHAN_UNLOCK(&ch->mu);
        if (n > 0) k_os_chan_fire_wakers(ch, batch, n);
        if (n < 32) break;
    }
}

K_API uint64_t k_os_chan_open(int64_t capacity, int64_t max_chunk_bytes) {
    if (capacity <= 0) return 0;
    if ((uint64_t)capacity > SIZE_MAX / sizeof(k_os_chan_chunk)) return 0;
    k_os_chan *ch = (k_os_chan *)calloc(1, sizeof(*ch));
    if (!ch) return 0;
    ch->ring = k_rt_fi("rt.os.chan_ring_oom") ? NULL : (k_os_chan_chunk *)calloc((size_t)capacity, sizeof(k_os_chan_chunk));
    if (!ch->ring) {
        free(ch);
        return 0;
    }
#if K_CHAN_THREADED
#ifdef _WIN32
    k_mutex_init(&ch->mu);
    k_cond_init(&ch->wake_cv);
#else
    if (k_rt_fi("rt.os.chan_mu_fail") || k_mutex_init(&ch->mu) != 0) {
        free(ch->ring);
        free(ch);
        return 0;
    }
    k_cond_init(&ch->wake_cv);
#endif
#endif
    ch->cap = capacity;
    ch->max_chunk = max_chunk_bytes;
    ch->refcount = 1;
    K_CHAN_LOCK(&k_chan_table_mu);
    uint32_t slot = k_chan_slots_cap;
    for (uint32_t i = 0; i < k_chan_slots_cap; i++) {
        if (!k_chan_slots[i]) { slot = i; break; }
    }
    if (slot == k_chan_slots_cap) {
        uint32_t ncap = k_chan_slots_cap ? k_chan_slots_cap * 2u : 8u;
        if (ncap > 0xFFFFFFu || ncap < k_chan_slots_cap) ncap = 0xFFFFFFu;
        k_os_chan **ns = (slot >= 0xFFFFFFu || k_rt_fi("rt.os.chan_slots_full") || k_rt_fi("rt.os.chan_slots_oom"))
            ? NULL
            : (k_os_chan **)realloc(k_chan_slots, (size_t)ncap * sizeof(*ns));
        if (!ns) {
            K_CHAN_UNLOCK(&k_chan_table_mu);
#if K_CHAN_THREADED && !defined(_WIN32)
            pthread_cond_destroy(&ch->wake_cv);
            pthread_mutex_destroy(&ch->mu);
#endif
            free(ch->ring);
            free(ch);
            return 0;
        }
        memset(ns + k_chan_slots_cap, 0, (size_t)(ncap - k_chan_slots_cap) * sizeof(*ns));
        k_chan_slots = ns;
        k_chan_slots_cap = ncap;
    }
    uint64_t gen = (++k_chan_next_gen) & 0xFFFFFFFFFFull;
    if (!gen) gen = (++k_chan_next_gen) & 0xFFFFFFFFFFull;
    uint64_t id = (gen << 24) | (uint64_t)(slot + 1u);
    ch->id = id;
    k_chan_slots[slot] = ch;
    K_CHAN_UNLOCK(&k_chan_table_mu);
    return id;
}

K_API void k_os_chan_close(uint64_t id) {
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) return;
    k_os_chan_drain_all_waiters(ch);
    k_os_chan_unref(ch);
}

K_API void k_os_chan_release(uint64_t id) {
    if (!id) return;
    uint32_t slot = (uint32_t)((id & 0xFFFFFFu) - 1u);
    K_CHAN_LOCK(&k_chan_table_mu);
    k_os_chan *ch = NULL;
    if (slot < k_chan_slots_cap && k_chan_slots[slot] && k_chan_slots[slot]->id == id) {
        ch = k_chan_slots[slot];
        k_chan_slots[slot] = NULL;
    }
    K_CHAN_UNLOCK(&k_chan_table_mu);
    if (!ch) return;
    k_os_chan_drain_all_waiters(ch);
    k_os_chan_unref(ch);
}

K_API uint8_t k_os_chan_is_closed(uint64_t id) {
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) return 1;
    K_CHAN_LOCK(&ch->mu);
    int closed = ch->closed;
    K_CHAN_UNLOCK(&ch->mu);
    k_os_chan_unref(ch);
    return closed ? 1 : 0;
}

K_API int64_t k_os_chan_len(uint64_t id) {
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) return 0;
    K_CHAN_LOCK(&ch->mu);
    int64_t n = ch->count;
    K_CHAN_UNLOCK(&ch->mu);
    k_os_chan_unref(ch);
    return n;
}

K_API int64_t k_os_chan_capacity(uint64_t id) {
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) return 0;
    int64_t cap = ch->cap;
    k_os_chan_unref(ch);
    return cap;
}

static int32_t k_os_chan_try_send_owned(uint64_t id, uint8_t *owned, int64_t len) {
    if (len < 0) { free(owned); return -1; }
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) { free(owned); return -1; }
    k_os_task_waker wake = { NULL, NULL };
    int32_t status = 1;
    K_CHAN_LOCK(&ch->mu);
    if (ch->closed || (ch->max_chunk > 0 && len > ch->max_chunk)) {
        status = -1;
    } else if (ch->count >= ch->cap) {
        status = 0;
    } else {
        int64_t tail = (ch->head + ch->count) % ch->cap;
        ch->ring[tail].data = owned;
        ch->ring[tail].len = len;
        ch->count++;
        k_os_chan_pop_waiter(ch, &ch->recv_head, &ch->recv_tail, &wake);
        owned = NULL;
    }
    K_CHAN_UNLOCK(&ch->mu);
    free(owned);
    if (wake.signal) k_os_chan_fire_wakers(ch, &wake, 1);
    k_os_chan_unref(ch);
    return status;
}

K_API int32_t k_os_chan_try_send(uint64_t id, sl_u8 data) {
    if (data.len < 0) return -1;
    uint8_t *copy = NULL;
    if (data.len > 0) {
        copy = (uint8_t *)malloc((size_t)data.len);
        if (!copy) return -1;
        memcpy(copy, data.data, (size_t)data.len);
    }
    return k_os_chan_try_send_owned(id, copy, data.len);
}

K_API int32_t k_os_chan_try_recv(uint64_t id, k_rref out) {
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) return -1;
    k_os_task_waker wake = { NULL, NULL };
    k_os_chan_chunk item = { NULL, 0 };
    int32_t status = 1;
    K_CHAN_LOCK(&ch->mu);
    if (ch->count == 0) {
        status = ch->closed ? -1 : 0;
    } else {
        item = ch->ring[ch->head];
        ch->ring[ch->head].data = NULL;
        ch->ring[ch->head].len = 0;
        ch->head = (ch->head + 1) % ch->cap;
        ch->count--;
        if (!ch->closed) k_os_chan_pop_waiter(ch, &ch->send_head, &ch->send_tail, &wake);
    }
    K_CHAN_UNLOCK(&ch->mu);
    if (wake.signal) k_os_chan_fire_wakers(ch, &wake, 1);
    if (status == 1) {
        if (item.len > 0 && item.data) k_bld_append(out, item.data, item.len);
        free(item.data);
    }
    k_os_chan_unref(ch);
    return status;
}

static k_task_poll k_os_chan_wait_poll(void *frame, void *result) {
    k_os_chan_waiter *w = (k_os_chan_waiter *)frame;
    k_os_chan *ch = w->ch;
    if (!ch) {
        *(int32_t *)result = -1;
        return K_OS_POLL_READY;
    }
    K_CHAN_LOCK(&ch->mu);
    if (w->cancelled) {
        k_os_chan_unlink_waiter(ch, w);
        K_CHAN_UNLOCK(&ch->mu);
        return K_OS_POLL_ERROR;
    }
    if (w->kind == 1) {
        if (ch->closed) {
            k_os_chan_unlink_waiter(ch, w);
            K_CHAN_UNLOCK(&ch->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
        if (ch->count < ch->cap) {
            k_os_chan_unlink_waiter(ch, w);
            K_CHAN_UNLOCK(&ch->mu);
            *(int32_t *)result = 1;
            return K_OS_POLL_READY;
        }
    } else {
        if (ch->count > 0) {
            k_os_chan_unlink_waiter(ch, w);
            K_CHAN_UNLOCK(&ch->mu);
            *(int32_t *)result = 1;
            return K_OS_POLL_READY;
        }
        if (ch->closed) {
            k_os_chan_unlink_waiter(ch, w);
            K_CHAN_UNLOCK(&ch->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
    }
    K_CHAN_UNLOCK(&ch->mu);
    return K_OS_POLL_PENDING;
}

static k_task_poll k_os_chan_send_poll(void *frame, void *result) {
    k_os_chan_waiter *w = (k_os_chan_waiter *)frame;
    k_os_chan *ch = w->ch;
    if (!ch || w->send_oom) {
        free(w->send_data);
        w->send_data = NULL;
        w->send_len = 0;
        *(uint8_t *)result = 0;
        return K_OS_POLL_READY;
    }
    k_os_task_waker wake = { NULL, NULL };
    K_CHAN_LOCK(&ch->mu);
    if (w->cancelled) {
        k_os_chan_unlink_waiter(ch, w);
        K_CHAN_UNLOCK(&ch->mu);
        return K_OS_POLL_ERROR;
    }
    if (ch->closed || (ch->max_chunk > 0 && w->send_len > ch->max_chunk)) {
        k_os_chan_unlink_waiter(ch, w);
        K_CHAN_UNLOCK(&ch->mu);
        free(w->send_data);
        w->send_data = NULL;
        w->send_len = 0;
        *(uint8_t *)result = 0;
        return K_OS_POLL_READY;
    }
    if (ch->count < ch->cap) {
        int64_t tail = (ch->head + ch->count) % ch->cap;
        ch->ring[tail].data = w->send_data;
        ch->ring[tail].len = w->send_len;
        w->send_data = NULL;
        w->send_len = 0;
        ch->count++;
        k_os_chan_unlink_waiter(ch, w);
        k_os_chan_pop_waiter(ch, &ch->recv_head, &ch->recv_tail, &wake);
        K_CHAN_UNLOCK(&ch->mu);
        if (wake.signal) k_os_chan_fire_wakers(ch, &wake, 1);
        *(uint8_t *)result = 1;
        return K_OS_POLL_READY;
    }
    K_CHAN_UNLOCK(&ch->mu);
    return K_OS_POLL_PENDING;
}

static bool k_os_chan_wait_arm(void *frame, const k_os_task_waker *waker) {
    k_os_chan_waiter *w = (k_os_chan_waiter *)frame;
    k_os_chan *ch = w->ch;
    if (!ch || (w->is_send_task && w->send_oom)) return false;
    K_CHAN_LOCK(&ch->mu);
    if (w->cancelled) {
        k_os_chan_unlink_waiter(ch, w);
        K_CHAN_UNLOCK(&ch->mu);
        return false;
    }
    int ready = 0;
    if (w->kind == 1) {
        ready = ch->closed || ch->count < ch->cap ||
                (w->is_send_task && ch->max_chunk > 0 && w->send_len > ch->max_chunk);
    } else {
        ready = ch->count > 0 || ch->closed;
    }
    if (ready) {
        k_os_chan_unlink_waiter(ch, w);
        K_CHAN_UNLOCK(&ch->mu);
        return false;
    }
    if (waker && waker->signal) {
        w->waker = *waker;
        w->ready_notified = 0;
        k_os_chan_append_waiter(ch, w);
    }
    K_CHAN_UNLOCK(&ch->mu);
    return true;
}

static void k_os_chan_wait_cancel(void *frame) {
    k_os_chan_waiter *w = (k_os_chan_waiter *)frame;
    k_os_chan *ch = w->ch;
    if (!ch) return;
    k_os_task_waker cascade = { NULL, NULL };
    K_CHAN_LOCK(&ch->mu);
    w->cancelled = 1;
    w->waker.signal = NULL;
    k_os_chan_unlink_waiter(ch, w);
    if (w->ready_notified) {
        w->ready_notified = 0;
        if (w->kind == 1 && !ch->closed && ch->count < ch->cap) {
            k_os_chan_pop_waiter(ch, &ch->send_head, &ch->send_tail, &cascade);
        } else if (w->kind == 2 && ch->count > 0) {
            k_os_chan_pop_waiter(ch, &ch->recv_head, &ch->recv_tail, &cascade);
        }
    }
    K_CHAN_UNLOCK(&ch->mu);
    if (cascade.signal) k_os_chan_fire_wakers(ch, &cascade, 1);
}

static bool k_os_chan_wait_drain(void *frame) {
    k_os_chan_wait_cancel(frame);
    return true;
}

static void k_os_chan_wait_finish(void *frame, k_task_state terminal, bool started) {
    (void)started;
    k_os_chan_waiter *w = (k_os_chan_waiter *)frame;
    k_os_chan *ch = w->ch;
    if (ch) {
        k_os_task_waker cascade = { NULL, NULL };
        K_CHAN_LOCK(&ch->mu);
        w->waker.signal = NULL;
        k_os_chan_unlink_waiter(ch, w);
#if K_CHAN_THREADED
        while (ch->waking > 0) k_cond_wait(&ch->wake_cv, &ch->mu);
#endif
        if (terminal != K_OS_TASK_SUCCEEDED && w->ready_notified) {
            w->ready_notified = 0;
            if (w->kind == 1 && !ch->closed && ch->count < ch->cap) {
                k_os_chan_pop_waiter(ch, &ch->send_head, &ch->send_tail, &cascade);
            } else if (w->kind == 2 && ch->count > 0) {
                k_os_chan_pop_waiter(ch, &ch->recv_head, &ch->recv_tail, &cascade);
            }
        }
        K_CHAN_UNLOCK(&ch->mu);
        if (cascade.signal) k_os_chan_fire_wakers(ch, &cascade, 1);
        k_os_chan_unref(ch);
        w->ch = NULL;
    }
    free(w->send_data);
    w->send_data = NULL;
    free(w);
}

K_API uint64_t k_os_chan_wait_open(uint64_t id, int32_t kind) {
    k_os_chan_waiter *w = (k_os_chan_waiter *)calloc(1, sizeof(*w));
    if (!w) return 0;
    w->ch = k_os_chan_lookup_ref(id);
    w->kind = (kind == 1) ? 1 : 2;
    w->task.abi_version = 1;
    w->task.struct_size = (uint32_t)sizeof(w->task);
    w->task.result_size = sizeof(int32_t);
    w->task.frame = w;
    w->task.poll = k_os_chan_wait_poll;
    w->task.request_cancel = k_os_chan_wait_cancel;
    w->task.drain = k_os_chan_wait_drain;
    w->task.finish = k_os_chan_wait_finish;
    w->task.arm = k_os_chan_wait_arm;
    return (uint64_t)(uintptr_t)&w->task;
}

K_API void k_os_chan_wait_discard(uint64_t token) {
    if (!token) return;
    k_os_chan_wait_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

K_API uint64_t k_os_chan_send_open(uint64_t id, sl_u8 data) {
    k_os_chan_waiter *w = (k_os_chan_waiter *)calloc(1, sizeof(*w));
    if (!w) return 0;
    w->ch = k_os_chan_lookup_ref(id);
    w->kind = 1;
    w->is_send_task = 1;
    if (data.len < 0) {
        w->send_oom = 1;
    } else if (data.len > 0) {
        w->send_data = k_os_dup_slice(data, &w->send_len);
        if (!w->send_data) w->send_oom = 1;
    }
    w->task.abi_version = 1;
    w->task.struct_size = (uint32_t)sizeof(w->task);
    w->task.result_size = sizeof(uint8_t);
    w->task.frame = w;
    w->task.poll = k_os_chan_send_poll;
    w->task.request_cancel = k_os_chan_wait_cancel;
    w->task.drain = k_os_chan_wait_drain;
    w->task.finish = k_os_chan_wait_finish;
    w->task.arm = k_os_chan_wait_arm;
    return (uint64_t)(uintptr_t)&w->task;
}

K_API void k_os_chan_send_discard(uint64_t token) {
    if (!token) return;
    k_os_chan_wait_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

/* Cryptographically secure random bytes from the OS into p[0..n): 1, or 0
   if it gives none. Windows: ProcessPrng (bcryptprimitives.dll, Windows 10
   and later, what Go and Rust use), else RtlGenRandom (advapi32.dll's
   SystemFunction036), each looked up when first needed, so that a program
   links no library beyond the runtime's (TinyCC's .def files list neither).
   Elsewhere getentropy(3), 256 bytes a call, else /dev/urandom. */
#ifdef _WIN32
typedef BOOL (WINAPI *k_os_process_prng)(PBYTE, SIZE_T);
typedef BOOLEAN (WINAPI *k_os_rtl_gen_random)(PVOID, ULONG);

/* A function of a system DLL: from the copy already loaded, else from one
   loaded out of System32 only, as Go does. bcryptprimitives.dll is not a
   KnownDLL, so a plain LoadLibraryW would look in the application's
   directory first, and a DLL placed there would supply the program's keys. */
static FARPROC k_os_system_proc(const wchar_t *dll, const char *name) {
    HMODULE h = GetModuleHandleW(dll);
    if (!h) h = LoadLibraryExW(dll, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    return h ? GetProcAddress(h, name) : NULL;
}

static int k_os_entropy(uint8_t *p, size_t n) {
    /* The function pointers themselves are published, with full barriers,
       so a thread that sees one sees it whole (ARM64 too). Workers racing
       the first call each look it up and find the same function. */
    static PVOID volatile prng_fn, rtl_fn;
    int skip_prng = k_rt_fi("rt.os.getentropy_fail");
    k_os_process_prng prng = skip_prng ? NULL : (k_os_process_prng)InterlockedCompareExchangePointer(&prng_fn, NULL, NULL);
    k_os_rtl_gen_random rtl = (k_os_rtl_gen_random)InterlockedCompareExchangePointer(&rtl_fn, NULL, NULL);
    if (!prng && !rtl) {
        prng = skip_prng ? NULL : (k_os_process_prng)(void *)k_os_system_proc(L"bcryptprimitives.dll", "ProcessPrng");
        if (prng) InterlockedExchangePointer(&prng_fn, (PVOID)prng);
        else {
            rtl = (k_os_rtl_gen_random)(void *)k_os_system_proc(L"advapi32.dll", "SystemFunction036");
            if (rtl) InterlockedExchangePointer(&rtl_fn, (PVOID)rtl);
        }
    }
    /* ProcessPrng always returns TRUE. */
    if (prng) return prng(p, n) ? 1 : 0;
    if (!rtl) return 0;
    while (n > 0) {
        ULONG part = n > 0x40000000u ? 0x40000000u : (ULONG)n;
        if (!rtl(p, part)) return 0;
        p += part;
        n -= part;
    }
    return 1;
}
#else
static int k_os_entropy(uint8_t *p, size_t n) {
    size_t done = 0;
    while (done < n) {
        size_t part = n - done > 256 ? 256 : n - done;
        if (k_rt_fi("rt.os.getentropy_fail") || getentropy(p + done, part) != 0) break;
        done += part;
    }
    if (done == n) return 1;
    /* No getentropy (ENOSYS: a kernel before Linux 3.17): unbuffered device read. */
    int fd = open("/dev/urandom", O_RDONLY | K_O_CLOEXEC);
    if (fd < 0) return 0;
    while (done < n) {
        ssize_t got = read(fd, p + done, n - done);
        if (got <= 0) { if (got < 0 && errno == EINTR) continue; break; }
        done += (size_t)got;
    }
    close(fd);
    return done == n;
}
#endif

/* Thread-local scoped deterministic PRNG stack for `provide { Rand = rng }`. */
typedef struct k_vrand {
    struct k_vrand *prev;
    uint64_t id;
    int64_t refcount;
    uint64_t state;
} k_vrand;

static K_TLS k_vrand *g_k_tls_vrand;

static void k_vrand_release(k_vrand *r) {
    if (!r) return;
    K_PROV_LOCK();
    int dead = (--r->refcount <= 0);
    K_PROV_UNLOCK();
    if (dead) free(r);
}

static k_vrand *k_vrand_find_stack(uint64_t id) {
    for (k_vrand *r = g_k_tls_vrand; r; r = r->prev) if (r->id == id) return r;
    return NULL;
}

static uint64_t k_vrand_next_u64_locked(k_vrand *r) {
    uint64_t z = (r->state += 0x9e3779b97f4a7c15ULL);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return z ^ (z >> 31);
}

static uint64_t k_vrand_u64_raw(k_vrand *r) {
    K_PROV_LOCK();
    uint64_t v = k_vrand_next_u64_locked(r);
    K_PROV_UNLOCK();
    return v;
}

static uint8_t k_vrand_bytes_raw(k_vrand *r, sl_u8 out) {
    K_PROV_LOCK();
    int64_t i = 0;
    while (i < out.len) {
        uint64_t w = k_vrand_next_u64_locked(r);
        for (int b = 0; b < 8 && i < out.len; b++, i++) {
            out.data[i] = (uint8_t)((w >> (b * 8)) & 0xFFu);
        }
    }
    K_PROV_UNLOCK();
    return 1;
}

K_API uint64_t k_provide_rand_push(uint64_t seed) {
    k_vrand *r = (k_vrand *)calloc(1, sizeof(*r));
    if (!r) return 0;
    r->id = ++g_k_provide_seq;
    r->refcount = 1;
    r->state = seed ? seed : 0x9e3779b97f4a7c15ULL;
    r->prev = g_k_tls_vrand;
    g_k_tls_vrand = r;
    k_provide_register_threads();
    return r->id;
}

K_API uint64_t k_provide_rand_pop(uint64_t id) {
    k_vrand **pp = &g_k_tls_vrand;
    while (*pp && (*pp)->id != id) pp = &(*pp)->prev;
    if (!*pp) return 0;
    k_vrand *r = *pp;
    *pp = r->prev;
    r->prev = NULL;
    K_PROV_LOCK();
    uint64_t st = r->state;
    K_PROV_UNLOCK();
    k_vrand_release(r);
    return st;
}

K_API uint64_t k_provide_rand_state(uint64_t id) {
    K_PROV_LOCK();
    k_vrand *r = k_vrand_find_stack(id);
    uint64_t st = r ? r->state : 0;
    K_PROV_UNLOCK();
    return st;
}

/* Thread-local scoped console capture stack for `provide { Console = cap }`. */
typedef struct k_vconsole {
    struct k_vconsole *prev;
    uint64_t id;
    int64_t refcount;
    uint8_t *out_buf; int64_t out_len, out_cap;
    uint8_t *err_buf; int64_t err_len, err_cap;
} k_vconsole;

static K_TLS k_vconsole *g_k_tls_vconsole;

static void k_vconsole_release(k_vconsole *c) {
    if (!c) return;
    K_PROV_LOCK();
    int dead = (--c->refcount <= 0);
    K_PROV_UNLOCK();
    if (!dead) return;
    free(c->out_buf);
    free(c->err_buf);
    free(c);
}

static void k_vbuf_append(uint8_t **buf, int64_t *len, int64_t *cap, const uint8_t *p, int64_t n) {
    if (n <= 0) return;
    if (*len + n > *cap) {
        int64_t nc = *cap ? *cap * 2 : 256;
        while (nc < *len + n) nc *= 2;
        uint8_t *nb = (uint8_t *)realloc(*buf, (size_t)nc);
        if (!nb) return;
        *buf = nb; *cap = nc;
    }
    memcpy(*buf + *len, p, (size_t)n);
    *len += n;
}

static int k_vconsole_write(int is_err, const uint8_t *p, int64_t len) {
    k_vconsole *c = g_k_tls_vconsole;
    if (!c) return 0;
    K_PROV_LOCK();
    if (is_err) k_vbuf_append(&c->err_buf, &c->err_len, &c->err_cap, p, len);
    else k_vbuf_append(&c->out_buf, &c->out_len, &c->out_cap, p, len);
    K_PROV_UNLOCK();
    return 1;
}

static int k_vconsole_out_hook(const uint8_t *p, int64_t len) {
    return k_vconsole_write(0, p, len);
}

K_API uint64_t k_provide_console_push(void) {
    k_vconsole *c = (k_vconsole *)calloc(1, sizeof(*c));
    if (!c) return 0;
    c->id = ++g_k_provide_seq;
    c->refcount = 1;
    c->prev = g_k_tls_vconsole;
    g_k_tls_vconsole = c;
    k_set_out_hook(k_vconsole_out_hook);
    k_provide_register_threads();
    return c->id;
}

K_API void k_provide_console_pop(uint64_t id, k_rref out_dst, k_rref err_dst) {
    k_vconsole **pp = &g_k_tls_vconsole;
    while (*pp && (*pp)->id != id) pp = &(*pp)->prev;
    if (!*pp) return;
    k_vconsole *c = *pp;
    *pp = c->prev;
    c->prev = NULL;
    K_PROV_LOCK();
    if (c->out_len > 0) k_bld_append(out_dst, c->out_buf, c->out_len);
    if (c->err_len > 0) k_bld_append(err_dst, c->err_buf, c->err_len);
    K_PROV_UNLOCK();
    k_vconsole_release(c);
}

/* Thread-local scoped loopback HTTP router stack for `provide { Net = lb }`. */
typedef struct {
    char *method, *path, *ct;
    uint8_t *body;
    int64_t m_len, p_len, ct_len, b_len;
    int32_t status;
} k_vnet_route;

typedef struct k_vnet {
    struct k_vnet *prev;
    uint64_t id;
    int64_t refcount;
    k_vnet_route *routes;
    int64_t count, cap;
    int64_t hits;
} k_vnet;

static K_TLS k_vnet *g_k_tls_vnet;

static void k_vnet_release(k_vnet *n) {
    if (!n) return;
    K_PROV_LOCK();
    int dead = (--n->refcount <= 0);
    K_PROV_UNLOCK();
    if (!dead) return;
    for (int64_t i = 0; i < n->count; i++) {
        free(n->routes[i].method);
        free(n->routes[i].path);
        free(n->routes[i].ct);
        free(n->routes[i].body);
    }
    free(n->routes);
    free(n);
}

static int k_vnet_eq_ci(const char *a, int64_t al, const uint8_t *b, int64_t bl) {
    if (al != bl) return 0;
    for (int64_t i = 0; i < al; i++) {
        uint8_t ca = (uint8_t)a[i], cb = b[i];
        if (ca >= 'A' && ca <= 'Z') ca = (uint8_t)(ca + 32);
        if (cb >= 'A' && cb <= 'Z') cb = (uint8_t)(cb + 32);
        if (ca != cb) return 0;
    }
    return 1;
}

static char *k_vnet_dup(sl_u8 s) {
    char *p = (char *)malloc((size_t)(s.len > 0 ? s.len : 1));
    if (p && s.len > 0) memcpy(p, s.data, (size_t)s.len);
    return p;
}

K_API uint64_t k_provide_net_push(void) {
    k_vnet *n = (k_vnet *)calloc(1, sizeof(*n));
    if (!n) return 0;
    n->id = ++g_k_provide_seq;
    n->refcount = 1;
    n->prev = g_k_tls_vnet;
    g_k_tls_vnet = n;
    k_provide_register_threads();
    return n->id;
}

K_API uint8_t k_provide_net_add_route(uint64_t id, sl_u8 method, sl_u8 path, int32_t status, sl_u8 content_type, sl_u8 body) {
    k_vnet *n = g_k_tls_vnet;
    while (n && n->id != id) n = n->prev;
    if (!n) return 0;
    K_PROV_LOCK();
    if (n->count == n->cap) {
        int64_t nc = n->cap ? n->cap * 2 : 8;
        k_vnet_route *nr = (k_vnet_route *)realloc(n->routes, (size_t)nc * sizeof(*nr));
        if (!nr) { K_PROV_UNLOCK(); return 0; }
        n->routes = nr; n->cap = nc;
    }
    k_vnet_route *r = &n->routes[n->count];
    r->method = k_vnet_dup(method); r->m_len = method.len;
    r->path = k_vnet_dup(path); r->p_len = path.len;
    r->ct = k_vnet_dup(content_type); r->ct_len = content_type.len;
    r->body = (uint8_t *)k_vnet_dup(body); r->b_len = body.len;
    r->status = status;
    n->count++;
    K_PROV_UNLOCK();
    return 1;
}

K_API uint8_t k_provide_net_active(void) {
    return g_k_tls_vnet != NULL ? 1 : 0;
}

K_API int32_t k_provide_net_dispatch(sl_u8 method, sl_u8 path, k_rref ct_out, k_rref body_out) {
    k_vnet *n = g_k_tls_vnet;
    if (!n) return 0;
    K_PROV_LOCK();
    n->hits++;
    for (int64_t i = 0; i < n->count; i++) {
        k_vnet_route *r = &n->routes[i];
        int m_ok = (r->m_len == 1 && r->method[0] == '*') || k_vnet_eq_ci(r->method, r->m_len, method.data, method.len);
        if (m_ok && r->p_len == path.len && (r->p_len == 0 || memcmp(r->path, path.data, (size_t)r->p_len) == 0)) {
            if (r->ct_len > 0) k_bld_append(ct_out, r->ct, r->ct_len);
            if (r->b_len > 0) k_bld_append(body_out, r->body, r->b_len);
            int32_t st = r->status;
            K_PROV_UNLOCK();
            return st;
        }
    }
    K_PROV_UNLOCK();
    return 404;
}

K_API int64_t k_provide_net_pop(uint64_t id) {
    k_vnet **pp = &g_k_tls_vnet;
    while (*pp && (*pp)->id != id) pp = &(*pp)->prev;
    if (!*pp) return 0;
    k_vnet *n = *pp;
    *pp = n->prev;
    n->prev = NULL;
    K_PROV_LOCK();
    int64_t hits = n->hits;
    K_PROV_UNLOCK();
    k_vnet_release(n);
    return hits;
}

#if K_NEED_THREADS
typedef struct {
    k_vfs *vfs;
    k_vclock *vclk;
    k_venv *venv;
    k_vrand *vrand;
    k_vconsole *vcon;
    k_vnet *vnet;
} k_provide_bundle;

static void *k_provide_thread_capture(void) {
    if (!g_k_tls_vfs && !g_k_tls_vclock && !g_k_tls_venv && !g_k_tls_vrand && !g_k_tls_vconsole && !g_k_tls_vnet) return NULL;
    k_provide_bundle *b = (k_provide_bundle *)calloc(1, sizeof(*b));
    if (!b) return NULL;
    K_PROV_LOCK();
    if (g_k_tls_vfs) { g_k_tls_vfs->refcount++; b->vfs = g_k_tls_vfs; }
    if (g_k_tls_vclock) { g_k_tls_vclock->refcount++; b->vclk = g_k_tls_vclock; }
    if (g_k_tls_venv) { g_k_tls_venv->refcount++; b->venv = g_k_tls_venv; }
    if (g_k_tls_vrand) { g_k_tls_vrand->refcount++; b->vrand = g_k_tls_vrand; }
    if (g_k_tls_vconsole) { g_k_tls_vconsole->refcount++; b->vcon = g_k_tls_vconsole; }
    if (g_k_tls_vnet) { g_k_tls_vnet->refcount++; b->vnet = g_k_tls_vnet; }
    K_PROV_UNLOCK();
    return b;
}

static void k_provide_thread_attach(void *p) {
    k_provide_bundle *b = (k_provide_bundle *)p;
    g_k_tls_vfs = b->vfs;
    g_k_tls_vclock = b->vclk;
    g_k_tls_venv = b->venv;
    g_k_tls_vrand = b->vrand;
    g_k_tls_vconsole = b->vcon;
    g_k_tls_vnet = b->vnet;
}

static void k_provide_thread_detach(void *p) {
    k_provide_bundle *b = (k_provide_bundle *)p;
    g_k_tls_vfs = NULL;
    g_k_tls_vclock = NULL;
    g_k_tls_venv = NULL;
    g_k_tls_vrand = NULL;
    g_k_tls_vconsole = NULL;
    g_k_tls_vnet = NULL;
    k_vfs_release(b->vfs);
    k_vclock_release(b->vclk);
    k_venv_release(b->venv);
    k_vrand_release(b->vrand);
    k_vconsole_release(b->vcon);
    k_vnet_release(b->vnet);
    free(b);
}

static void k_provide_register_threads(void) {
    k_provide_set_thread_hooks(k_provide_thread_capture, k_provide_thread_attach, k_provide_thread_detach);
}
#endif

K_API uint8_t k_os_random_bytes(sl_u8 out) {
    if (out.len <= 0) return 1;
    if (g_k_tls_vrand) return k_vrand_bytes_raw(g_k_tls_vrand, out);
    return (uint8_t)k_os_entropy(out.data, (size_t)out.len);
}

/* Entropy for seeding a PRNG: the OS's, as random_bytes takes it; if it
   gives none, a splitmix64 mix of the clocks, the process id and an
   address, which is not cryptographic. */
static uint64_t k_os_mix64(uint64_t x) {
    x += 0x9e3779b97f4a7c15u;
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9u;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebu;
    return x ^ (x >> 31);
}

K_API uint64_t k_os_random_u64(void) {
    if (g_k_tls_vrand) return k_vrand_u64_raw(g_k_tls_vrand);
    uint64_t v = 0;
    if (!k_rt_fi("rt.os.entropy_fail") && k_os_entropy((uint8_t *)&v, sizeof v)) return v;
    /* Which call this is, counted atomically: workers calling at once each
       get a count of their own. */
#ifdef _WIN32
    static volatile LONG64 counter;
    uint64_t count = (uint64_t)InterlockedIncrement64(&counter);
#else
    static uint64_t counter;
    uint64_t count = __atomic_add_fetch(&counter, 1, __ATOMIC_SEQ_CST);
#endif
    uint64_t seed = (uint64_t)k_os_time_ns();
    seed = k_os_mix64(seed ^ (uint64_t)k_os_clock_ns());
#ifdef _WIN32
    seed = k_os_mix64(seed ^ (uint64_t)GetCurrentProcessId());
#endif
    seed = k_os_mix64(seed ^ (uint64_t)(uintptr_t)&counter);
    return k_os_mix64(seed ^ count);
}

/* ---------------------------------------------------------------------------
   Extended OS & POSIX/socket primitives behind stdlib/os.k and stdlib/net.k.
   Thin syscall wrappers only; higher-level protocols live in K. */

K_API void k_os_flush_stderr(void) { fflush(stderr); }

K_API uint8_t k_os_host_os(k_rref out) {
#ifdef _WIN32
    const char *s = "windows";
#elif defined(__COSMOPOLITAN__)
    const char *s = "cosmopolitan";
#elif defined(__APPLE__)
    const char *s = "darwin";
#elif defined(__linux__)
    const char *s = "linux";
#elif defined(__wasi__)
    const char *s = "wasi";
#else
    const char *s = "unix";
#endif
    k_bld_append(out, s, (int64_t)strlen(s));
    return 1;
}

static const uint8_t *k_embed_zip_ptr = NULL;
static int64_t k_embed_zip_len = 0;

K_API void k_embed_register(const uint8_t *data, int64_t len) {
    k_embed_zip_ptr = (data && len > 0) ? data : NULL;
    k_embed_zip_len = (data && len > 0) ? len : 0;
}

K_API void k_embed_register_slice(sl_u8 data) {
    k_embed_register(data.data, data.len);
}

K_API int64_t k_embed_size(void) {
    return (k_embed_zip_ptr && k_embed_zip_len > 0) ? k_embed_zip_len : 0;
}

K_API uint8_t k_embed_copy(k_rref out) {
    if (!k_embed_zip_ptr || k_embed_zip_len <= 0) return 0;
    k_bld_append(out, (const char *)k_embed_zip_ptr, k_embed_zip_len);
    return 1;
}

K_API uint8_t k_os_host_arch(k_rref out) {
#if defined(__aarch64__) || defined(_M_ARM64)
    const char *s = "arm64";
#elif defined(__x86_64__) || defined(_M_X64)
    const char *s = "amd64";
#elif defined(__wasm32__)
    const char *s = "wasm32";
#else
    const char *s = "unknown";
#endif
    k_bld_append(out, s, (int64_t)strlen(s));
    return 1;
}

#if !defined(_WIN32) && !defined(__wasi__)

K_API uint8_t k_os_cwd(k_rref out) {
    char buf[K_OS_PATH_MAX];
    if (!getcwd(buf, sizeof buf)) return 0;
    k_bld_append(out, buf, (int64_t)strlen(buf));
    return 1;
}

K_API uint8_t k_os_chdir(sl_u8 path) {
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    return chdir(p) == 0 ? 1 : 0;
}

K_API uint8_t k_os_realpath(sl_u8 path, k_rref out) {
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    char *r = realpath(p, NULL);
    if (!r) return 0;
    k_bld_append(out, r, (int64_t)strlen(r));
    free(r);
    return 1;
}

K_API uint8_t k_os_temp_dir(k_rref out) {
    const char *t = getenv("TMPDIR");
    if (!t || !*t) t = "/tmp";
    size_t n = strlen(t);
    while (n > 1 && t[n - 1] == '/') n--;
    k_bld_append(out, t, (int64_t)n);
    return 1;
}

static int k_os_do_stat(sl_u8 path, uint8_t follow_links, struct stat *st) {
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    return (follow_links ? stat(p, st) : lstat(p, st)) == 0;
}

K_API int32_t k_os_stat_kind(sl_u8 path, uint8_t follow_links) {
    struct stat st;
    if (!k_os_do_stat(path, follow_links, &st)) return 0;
    if (S_ISLNK(st.st_mode)) return 3;
    if (S_ISDIR(st.st_mode)) return 2;
    if (S_ISREG(st.st_mode)) return 1;
    return 4;
}

K_API int32_t k_os_stat_mode(sl_u8 path, uint8_t follow_links) {
    struct stat st;
    if (!k_os_do_stat(path, follow_links, &st)) return -1;
    return (int32_t)(st.st_mode & 07777);
}

K_API int64_t k_os_stat_size(sl_u8 path, uint8_t follow_links) {
    struct stat st;
    if (!k_os_do_stat(path, follow_links, &st)) return -1;
    return (int64_t)st.st_size;
}

K_API int64_t k_os_stat_mtime(sl_u8 path, uint8_t follow_links) {
    struct stat st;
    if (!k_os_do_stat(path, follow_links, &st)) return -1;
    return (int64_t)st.st_mtime;
}

K_API uint8_t k_os_readlink(sl_u8 path, k_rref out) {
    char p[K_OS_PATH_MAX], buf[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    ssize_t n = readlink(p, buf, sizeof(buf) - 1);
    if (n < 0) return 0;
    k_bld_append(out, buf, (int64_t)n);
    return 1;
}

K_API uint8_t k_os_symlink(sl_u8 target, sl_u8 linkpath) {
    char t[K_OS_PATH_MAX], l[K_OS_PATH_MAX];
    if (k_os_native(target, t) < 0 || k_os_native(linkpath, l) < 0) return 0;
    return symlink(t, l) == 0 ? 1 : 0;
}

K_API uint8_t k_os_chmod(sl_u8 path, int32_t mode) {
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    return chmod(p, (mode_t)(mode & 07777)) == 0 ? 1 : 0;
}

K_API uint8_t k_os_utimes(sl_u8 path, int64_t mtime_sec) {
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    struct timeval tv[2];
    tv[0].tv_sec = (time_t)mtime_sec;
    tv[0].tv_usec = 0;
    tv[1].tv_sec = (time_t)mtime_sec;
    tv[1].tv_usec = 0;
    return utimes(p, tv) == 0 ? 1 : 0;
}

K_API uint8_t k_os_is_tty(int32_t fd) { return isatty(fd) ? 1 : 0; }
K_API int32_t k_os_tty_cols(int32_t fd) {
    struct winsize ws;
    return (ioctl(fd, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 0) ? (int32_t)ws.ws_col : 0;
}
K_API uint8_t k_os_enable_vt(int32_t fd) { (void)fd; return 1; }
K_API uint8_t k_os_read_line_noecho(k_rref out) {
    struct termios oldt, newt;
    int has_tty = isatty(0) && tcgetattr(0, &oldt) == 0;
    if (has_tty) {
        newt = oldt;
        newt.c_lflag &= ~(tcflag_t)ECHO;
        tcsetattr(0, TCSANOW, &newt);
    }
    uint8_t ok = k_os_read_line(out);
    if (has_tty) {
        tcsetattr(0, TCSANOW, &oldt);
    }
    return ok;
}

/* ---- Terminal TTY primitives (POSIX) ----------------------------------- */
static struct termios k_term_saved_termios;
static int k_term_raw_depth;
static volatile sig_atomic_t k_term_have_saved;
static volatile sig_atomic_t k_term_in_alt;
static volatile sig_atomic_t k_term_winch_wr = -1;
static int k_term_winch_rd = -1;
static int64_t k_term_raw_gen;
static int32_t k_term_raw_w = -1;
static int32_t k_term_raw_h = -1;
static int k_term_sig_installed;
static int k_term_atexit_installed;
static struct sigaction k_term_prev_winch, k_term_prev_term, k_term_prev_hup, k_term_prev_quit;

static uint8_t k_term_write_fd(int fd, const uint8_t *buf, size_t n) {
    size_t at = 0;
    while (at < n) {
        ssize_t w = write(fd, buf + at, n - at);
        if (w > 0) { at += (size_t)w; continue; }
        if (w < 0 && errno == EINTR) continue;
        return 0;
    }
    return 1;
}

static void k_term_emergency_restore(void) {
    if (!k_term_have_saved) return;
    int saved_errno = errno;
    k_term_have_saved = 0;
    /* Restore termios with TCSAFLUSH before writing reset escape sequences so
       XNU clears PENDIN cleanly without blocking on draining the reset bytes. */
    (void)tcsetattr(STDIN_FILENO, TCSAFLUSH, &k_term_saved_termios);
    static const uint8_t reset_seq[] =
        "\x1b[<1u\x1b[?1004l\x1b[?2004l\x1b[?1003l\x1b[?1006l\x1b[?1002l\x1b[?1000l\x1b[0m\x1b[?25h";
    (void)k_term_write_fd(STDOUT_FILENO, reset_seq, sizeof(reset_seq) - 1);
    if (k_term_in_alt) {
        k_term_in_alt = 0;
        static const uint8_t leave_alt[] = "\x1b[?1049l";
        (void)k_term_write_fd(STDOUT_FILENO, leave_alt, sizeof(leave_alt) - 1);
    }
    errno = saved_errno;
}

static void k_term_winch_handler(int sig) {
    (void)sig;
    int saved_errno = errno;
    int wr = (int)k_term_winch_wr;
    if (wr >= 0) {
        uint8_t byte = 'W';
        ssize_t ignored = write(wr, &byte, 1);
        (void)ignored;
    }
    errno = saved_errno;
}

static void k_term_term_handler(int sig) {
    k_term_emergency_restore();
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = SIG_DFL;
    sigemptyset(&sa.sa_mask);
    sigaction(sig, &sa, NULL);
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, sig);
    sigprocmask(SIG_UNBLOCK, &mask, NULL);
#if defined(K_COVERAGE_BUILD) && defined(__clang__)
    __llvm_profile_write_file();
#endif
    kill(getpid(), sig);
}

static void k_term_close_winch_pipe(void) {
    int wr = (int)k_term_winch_wr;
    k_term_winch_wr = -1;
    if (k_term_winch_rd >= 0) { close(k_term_winch_rd); k_term_winch_rd = -1; }
    if (wr >= 0) close(wr);
}

static void k_term_install_signals(void) {
    if (!k_term_atexit_installed) {
        atexit(k_term_emergency_restore);
        k_term_atexit_installed = 1;
    }
    if (k_term_sig_installed) return;
    int fds[2] = {-1, -1};
    if (k_posix_pipe_cloexec(fds, 1) == 0) {
        k_term_winch_rd = fds[0];
        k_term_winch_wr = (sig_atomic_t)fds[1];
    }
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sigemptyset(&sa.sa_mask);
    sa.sa_handler = k_term_winch_handler;
    sigaction(SIGWINCH, &sa, &k_term_prev_winch);
    sigaddset(&sa.sa_mask, SIGTERM);
    sigaddset(&sa.sa_mask, SIGHUP);
    sigaddset(&sa.sa_mask, SIGQUIT);
    sa.sa_handler = k_term_term_handler;
    sigaction(SIGTERM, &sa, &k_term_prev_term);
    sigaction(SIGHUP, &sa, &k_term_prev_hup);
    sigaction(SIGQUIT, &sa, &k_term_prev_quit);
    k_term_sig_installed = 1;
}

static void k_term_uninstall_signals(void) {
    if (!k_term_sig_installed) return;
    sigaction(SIGWINCH, &k_term_prev_winch, NULL);
    sigaction(SIGTERM, &k_term_prev_term, NULL);
    sigaction(SIGHUP, &k_term_prev_hup, NULL);
    sigaction(SIGQUIT, &k_term_prev_quit, NULL);
    k_term_close_winch_pipe();
    k_term_sig_installed = 0;
}

K_API uint8_t k_term_uses_vt_input(void) { return 1; }
K_API uint8_t k_term_is_tty_io(void) { return (isatty(STDIN_FILENO) && isatty(STDOUT_FILENO)) ? 1 : 0; }
K_API void k_term_set_alt_screen(uint8_t active) { k_term_in_alt = active ? 1 : 0; }
K_API int64_t k_term_raw_generation(void) { return k_term_raw_gen; }
K_API void k_term_raw_size(int32_t *width, int32_t *height) {
    *width = k_term_raw_w;
    *height = k_term_raw_h;
}

K_API uint8_t k_term_size(int32_t *width, int32_t *height) {
    *width = 0; *height = 0;
    struct winsize ws;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) != 0 && ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) != 0) return 0;
    if (ws.ws_col == 0 || ws.ws_row == 0) return 0;
    *width = (int32_t)ws.ws_col;
    *height = (int32_t)ws.ws_row;
    return 1;
}

K_API uint8_t k_term_pixels(int32_t *width, int32_t *height) {
    *width = 0; *height = 0;
    struct winsize ws;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) != 0 && ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) != 0) return 0;
    *width = (int32_t)ws.ws_xpixel;
    *height = (int32_t)ws.ws_ypixel;
    return 1;
}

K_API uint8_t k_term_enable_raw(void) {
    if (k_term_raw_depth > 0) { k_term_raw_depth++; return 1; }
    if (tcgetattr(STDIN_FILENO, &k_term_saved_termios) != 0) return 0;
    struct termios raw = k_term_saved_termios;
    raw.c_iflag &= (tcflag_t)~(BRKINT | ICRNL | INPCK | ISTRIP | IXON);
    raw.c_oflag &= (tcflag_t)~(OPOST);
    raw.c_cflag |= CS8;
    raw.c_lflag &= (tcflag_t)~(ECHO | ICANON | IEXTEN | ISIG);
    raw.c_cc[VMIN] = 0;
    raw.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) != 0) return 0;
    k_term_raw_w = -1;
    k_term_raw_h = -1;
    int32_t w = 0, h = 0;
    if (k_term_size(&w, &h)) { k_term_raw_w = w; k_term_raw_h = h; }
    k_term_raw_gen++;
    k_term_have_saved = 1;
    k_term_install_signals();
    k_term_raw_depth = 1;
    return 1;
}

K_API uint8_t k_term_disable_raw(void) {
    if (k_term_raw_depth == 0) return 1;
    k_term_raw_depth--;
    if (k_term_raw_depth > 0) return 1;
    if (!k_term_have_saved) return 0;
    k_term_have_saved = 0;
    k_term_in_alt = 0;
    k_term_uninstall_signals();
    k_term_raw_w = -1;
    k_term_raw_h = -1;
    k_term_raw_gen++;
    return tcsetattr(STDIN_FILENO, TCSAFLUSH, &k_term_saved_termios) == 0 ? 1 : 0;
}

K_API uint8_t k_term_write(sl_u8 bytes) {
    if (bytes.len <= 0) return 1;
    return k_term_write_fd(STDOUT_FILENO, bytes.data, (size_t)bytes.len);
}

K_API uint8_t k_term_write_cursor(sl_u8 bytes, int32_t x, int32_t y) {
    (void)x; (void)y;
    return k_term_write(bytes);
}

K_API uint8_t k_term_cursor_position(int32_t *x, int32_t *y) {
    *x = 0; *y = 0;
    return 0;
}

K_API int32_t k_term_read_raw(sl_u8 out, int32_t timeout_ms) {
    if (out.len <= 0 || !out.data) return 0;
    int64_t deadline_ns = timeout_ms > 0 ? k_os_clock_ns() + (int64_t)timeout_ms * 1000000LL : 0;
    struct pollfd fds[2];
    for (;;) {
        fds[0].fd = STDIN_FILENO;
        fds[0].events = POLLIN;
        fds[0].revents = 0;
        nfds_t nfds = 1;
        if (k_term_winch_rd >= 0) {
            fds[1].fd = k_term_winch_rd;
            fds[1].events = POLLIN;
            fds[1].revents = 0;
            nfds = 2;
        }
        int wait = timeout_ms;
        if (deadline_ns > 0) {
            int64_t left_ns = deadline_ns - k_os_clock_ns();
            if (left_ns <= 0) return 0;
            int64_t left_ms = (left_ns + 999999LL) / 1000000LL;
            wait = left_ms > 2147483647LL ? 2147483647 : (int)left_ms;
        }
        int ready = k_rt_fi("rt.term.poll_err") ? (errno = EIO, -1) : poll(fds, nfds, wait);
        if (ready == 0) return 0;
        if (ready < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (nfds == 2 && (fds[1].revents & POLLIN)) {
            uint8_t drain[32];
            while (read(k_term_winch_rd, drain, sizeof drain) > 0) {}
            return 0;
        }
        if (fds[0].revents & (POLLERR | POLLNVAL)) return -1;
        if (fds[0].revents & (POLLIN | POLLHUP)) {
            size_t want = out.len > 2147483647LL ? 2147483647U : (size_t)out.len;
            ssize_t count = k_rt_fi("rt.term.read_eintr") ? (errno = EINTR, -1)
                          : k_rt_fi("rt.term.read_err") ? (errno = EIO, -1)
                          : read(STDIN_FILENO, out.data, want);
            if (count > 0) return (int32_t)count;
            if (count == 0) return -1;
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
            return -1;
        }
    }
}

K_API int32_t k_term_read_win_record(int32_t *event_type, int32_t *a, int32_t *b, int32_t *c,
                                     int32_t *d, uint32_t *e, uint32_t *f, int32_t *win_left,
                                     int32_t *win_top, int32_t timeout_ms) {
    *event_type = 0; *a = 0; *b = 0; *c = 0; *d = 0; *e = 0; *f = 0; *win_left = 0; *win_top = 0;
    (void)timeout_ms;
    return -1;
}
K_API int32_t k_os_getuid(void) { return (int32_t)getuid(); }
K_API int32_t k_os_getgid(void) { return (int32_t)getgid(); }
K_API int32_t k_os_getpid(void) { return (int32_t)getpid(); }

K_API uint8_t k_os_env_all(k_rref out) {
    if (!environ) return 1;
    for (char **e = environ; *e; e++) {
        size_t n = strlen(*e);
        k_bld_append(out, *e, (int64_t)n);
        uint8_t z = 0;
        k_bld_append(out, &z, 1);
    }
    return 1;
}

K_API uint8_t k_os_setenv(sl_u8 name, sl_u8 val) {
    if (g_k_tls_venv) return k_venv_set_raw(g_k_tls_venv, name, val);
    char n[K_OS_PATH_MAX];
    if (!k_os_cstr(name, n, sizeof n) || !n[0] || strchr(n, '=')) return 0;
    size_t vlen = val.len < 0 ? 0 : (size_t)val.len;
    if (vlen > 0 && memchr(val.data, 0, vlen)) return 0;
    char *v = (char *)malloc(vlen + 1);
    if (!v) return 0;
    if (vlen > 0) memcpy(v, val.data, vlen);
    v[vlen] = 0;
    int ok = setenv(n, v, 1) == 0;
    free(v);
    return ok ? 1 : 0;
}

K_API uint8_t k_os_unsetenv(sl_u8 name) {
    if (g_k_tls_venv) return k_venv_unset_raw(g_k_tls_venv, name);
    char n[K_OS_PATH_MAX];
    if (!k_os_cstr(name, n, sizeof n) || !n[0] || strchr(n, '=')) return 0;
    return unsetenv(n) == 0 ? 1 : 0;
}

K_API uint8_t k_os_hostname(k_rref out) {
    char buf[256];
    if (gethostname(buf, sizeof(buf) - 1) != 0) return 0;
    buf[sizeof(buf) - 1] = 0;
    k_bld_append(out, buf, (int64_t)strlen(buf));
    return 1;
}

/* Extended child processes with cwd, custom/merged env, stdin bytes, and
   non-blocking stdout/stderr pipes. */
typedef struct k_os_proc_ex {
    struct k_os_proc_ex *next;
    uint64_t id;
    pid_t pid;
    int out_fd;
    int err_fd;
    int done;
    int status;
    int pgid_own;
} k_os_proc_ex;

static K_TLS k_os_proc_ex *k_os_procs_ex;
static K_TLS uint64_t k_os_last_proc_ex;

static k_os_proc_ex **k_os_proc_ex_slot(int64_t id) {
    uint64_t uid = id > 0 ? (uint64_t)id : 0;
    k_os_proc_ex **slot = &k_os_procs_ex;
    while (*slot && (*slot)->id != uid) slot = &(*slot)->next;
    return slot;
}

static void k_os_set_cloexec(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFD);
    if (fl >= 0) fcntl(fd, F_SETFD, fl | FD_CLOEXEC);
}

static void k_os_set_nonblock(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFL);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
}

static char **k_os_build_envp(sl_u8 env, uint8_t inherit_env, char ***owned_out, size_t *owned_cnt) {
    size_t cap = 64, cnt = 0;
    char **vec = (char **)calloc(cap, sizeof(char *));
    char **owned = (char **)calloc(cap, sizeof(char *));
    size_t ocnt = 0, ocap = cap;
    if (!vec || !owned) { free(vec); free(owned); return NULL; }

    if (inherit_env && environ) {
        for (char **e = environ; *e; e++) {
            if (cnt + 2 >= cap) {
                cap *= 2;
                char **nv = (char **)realloc(vec, cap * sizeof(char *));
                if (!nv) { free(vec); free(owned); return NULL; }
                vec = nv;
            }
            vec[cnt++] = *e;
        }
    }

    size_t total = env.len > 0 ? (size_t)env.len : 0;
    for (size_t off = 0; off < total; ) {
        const uint8_t *nul = (const uint8_t *)memchr(env.data + off, 0, total - off);
        size_t len = nul ? (size_t)(nul - (env.data + off)) : (total - off);
        if (len > 0) {
            char *entry = (ocnt > 0 && k_rt_fi("rt.os.envp_oom")) ? NULL : (char *)malloc(len + 1);
            if (!entry) goto oom;
            memcpy(entry, env.data + off, len);
            entry[len] = 0;
            if (ocnt + 1 >= ocap) {
                ocap *= 2;
                char **no = (char **)realloc(owned, ocap * sizeof(char *));
                if (!no) { free(entry); goto oom; }
                owned = no;
            }
            owned[ocnt++] = entry;
            char *eq = strchr(entry, '=');
            size_t klen = eq ? (size_t)(eq - entry) : 0;
            int replaced = 0;
            if (klen > 0) {
                for (size_t i = 0; i < cnt; i++) {
                    if (strncmp(vec[i], entry, klen) == 0 && vec[i][klen] == '=') {
                        vec[i] = entry;
                        replaced = 1;
                        break;
                    }
                }
            }
            if (!replaced) {
                if (cnt + 2 >= cap) {
                    cap *= 2;
                    char **nv = (char **)realloc(vec, cap * sizeof(char *));
                    if (!nv) goto oom;
                    vec = nv;
                }
                vec[cnt++] = entry;
            }
        }
        if (!nul) break;
        off += len + 1;
    }
    vec[cnt] = NULL;
    *owned_out = owned;
    *owned_cnt = ocnt;
    return vec;
oom:
    for (size_t i = 0; i < ocnt; i++) free(owned[i]);
    free(owned);
    free(vec);
    return NULL;
}

static int k_os_lift_fd(int *fd) {
    if (*fd >= 0 && *fd <= 2) {
        int n = fcntl(*fd, F_DUPFD_CLOEXEC, 3);
        if (n < 0) return 0;
        close(*fd);
        *fd = n;
    }
    return 1;
}

K_API int64_t k_os_proc_spawn_ex(sl_u8 argv, sl_u8 cwd, sl_u8 env, uint8_t inherit_env,
                                 sl_u8 stdin_data, uint8_t pipe_out, uint8_t pipe_err) {
    char *argv_copy = NULL;
    char **argv_c = NULL;
    if (k_os_last_proc_ex == UINT64_MAX || !k_os_parse_argv(argv, &argv_copy, &argv_c))
        return -1;

    char cwd_buf[K_OS_PATH_MAX];
    int has_cwd = 0;
    if (cwd.len > 0) {
        if (!k_os_cstr(cwd, cwd_buf, sizeof cwd_buf)) {
            free(argv_c); free(argv_copy);
            return -1;
        }
        has_cwd = 1;
    }

    char **owned = NULL;
    size_t owned_cnt = 0;
    char **envp = k_rt_fi("rt.os.proc_env_oom") ? NULL : k_os_build_envp(env, inherit_env, &owned, &owned_cnt);
    if (!envp) {
        free(argv_c); free(argv_copy);
        return -1;
    }

    int out_p[2] = { -1, -1 };
    int err_p[2] = { -1, -1 };
    int in_fd = -1;
    int ok = 1;

    if (pipe_out) {
        if (k_posix_pipe_cloexec(out_p, 0) != 0 || !k_os_lift_fd(&out_p[0]) || !k_os_lift_fd(&out_p[1])) ok = 0;
    }
    if (ok && pipe_err) {
        if (k_posix_pipe_cloexec(err_p, 0) != 0 || !k_os_lift_fd(&err_p[0]) || !k_os_lift_fd(&err_p[1])) ok = 0;
    }
    if (ok && stdin_data.len > 0) {
        char tmpl[K_OS_PATH_MAX];
        const char *td = getenv("TMPDIR");
        if (!td || !*td) td = "/tmp";
        snprintf(tmpl, sizeof tmpl, "%s/k_stdin_XXXXXX", td);
        in_fd = mkstemp(tmpl);
        if (in_fd < 0) ok = 0;
        else {
            unlink(tmpl);
            k_os_set_cloexec(in_fd);
            if (!k_os_lift_fd(&in_fd)) ok = 0;
            const uint8_t *src = stdin_data.data;
            size_t left = (size_t)stdin_data.len;
            while (left > 0) {
                ssize_t w = write(in_fd, src, left);
                if (w < 0 && errno == EINTR) continue;
                if (w <= 0) { ok = 0; break; }
                src += w;
                left -= (size_t)w;
            }
            if (ok && lseek(in_fd, 0, SEEK_SET) < 0) ok = 0;
        }
    }

    pid_t pid = -1;
    if (ok) {
        pid = k_rt_fi("rt.os.proc_fork_fail") ? -1 : fork();
        if (pid < 0) {
            ok = 0;
        } else if (pid == 0) {
            if (pipe_out || pipe_err) (void)setpgid(0, 0);
            if (has_cwd && chdir(cwd_buf) != 0) {
#if defined(K_COVERAGE_BUILD) && defined(__clang__)
                __llvm_profile_write_file();
#endif
                _exit(127);
            }
            if (in_fd >= 0) {
                dup2(in_fd, 0);
                close(in_fd);
            }
            if (pipe_out) {
                dup2(out_p[1], 1);
                close(out_p[0]);
                close(out_p[1]);
            }
            if (pipe_err) {
                dup2(err_p[1], 2);
                close(err_p[0]);
                close(err_p[1]);
            }
            environ = envp;
            execvp(argv_c[0], argv_c);
#if defined(K_COVERAGE_BUILD) && defined(__clang__)
            __llvm_profile_write_file();
#endif
            _exit(127);
        } else if (pipe_out || pipe_err) {
            (void)setpgid(pid, pid);
        }
    }

    if (in_fd >= 0) close(in_fd);
    if (out_p[1] >= 0) close(out_p[1]);
    if (err_p[1] >= 0) close(err_p[1]);
    for (size_t i = 0; i < owned_cnt; i++) free(owned[i]);
    free(owned);
    free(envp);
    free(argv_c);
    free(argv_copy);

    if (!ok) {
        if (out_p[0] >= 0) close(out_p[0]);
        if (err_p[0] >= 0) close(err_p[0]);
        return -1;
    }

    if (out_p[0] >= 0) k_os_set_nonblock(out_p[0]);
    if (err_p[0] >= 0) k_os_set_nonblock(err_p[0]);

    k_os_proc_ex *p = k_rt_fi("rt.os.proc_alloc_oom") ? NULL : (k_os_proc_ex *)calloc(1, sizeof *p);
    if (!p) {
        if (out_p[0] >= 0) close(out_p[0]);
        if (err_p[0] >= 0) close(err_p[0]);
        kill(pid, SIGKILL);
        while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {}
        return -1;
    }
    p->next = k_os_procs_ex;
    p->id = ++k_os_last_proc_ex;
    p->pid = pid;
    p->out_fd = out_p[0];
    p->err_fd = err_p[0];
    p->pgid_own = (pipe_out || pipe_err) ? 1 : 0;
    k_os_procs_ex = p;
    return (int64_t)p->id;
}

static void k_os_proc_try_reap(k_os_proc_ex *p) {
    if (!p || p->done) return;
    int status = 0;
    pid_t r = waitpid(p->pid, &status, WNOHANG);
    if (r == p->pid) {
        p->status = WIFEXITED(status) ? WEXITSTATUS(status)
                  : WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1;
        p->done = 1;
    }
}

K_API int64_t k_os_proc_spawn_ex_flags(sl_u8 argv, sl_u8 cwd, sl_u8 env, sl_u8 stdin_data, int64_t flags) {
    return k_os_proc_spawn_ex(argv, cwd, env, (uint8_t)(flags & 1), stdin_data,
                              (uint8_t)((flags >> 1) & 1), (uint8_t)((flags >> 2) & 1));
}

K_API int32_t k_os_proc_poll(int64_t id, int32_t timeout_ms) {
    k_os_proc_ex *p = *k_os_proc_ex_slot(id);
    if (!p) return -1;
    struct pollfd fds[2];
    int nfds = 0, out_idx = -1, err_idx = -1;
    if (p->out_fd >= 0) {
        out_idx = nfds;
        fds[nfds].fd = p->out_fd;
        fds[nfds].events = POLLIN;
        fds[nfds].revents = 0;
        nfds++;
    }
    if (p->err_fd >= 0) {
        err_idx = nfds;
        fds[nfds].fd = p->err_fd;
        fds[nfds].events = POLLIN;
        fds[nfds].revents = 0;
        nfds++;
    }
    if (nfds > 0) {
        int r;
        do {
            r = poll(fds, (nfds_t)nfds, timeout_ms);
        } while (r < 0 && errno == EINTR);
    } else if (timeout_ms > 0) {
        k_os_sleep_ms(timeout_ms < 10 ? timeout_ms : 10);
    }
    k_os_proc_try_reap(p);
    int32_t mask = 0;
    if (out_idx >= 0 && (fds[out_idx].revents & (POLLIN | POLLHUP | POLLERR))) mask |= 1;
    if (err_idx >= 0 && (fds[err_idx].revents & (POLLIN | POLLHUP | POLLERR))) mask |= 2;
    if (p->done) mask |= 4;
    return mask;
}

static int64_t k_os_proc_read_fd(int *fdp, k_rref out, int64_t max) {
    if (*fdp < 0) return 0;
    if (max <= 0) return 0;
    uint8_t buf[65536];
    size_t want = max < (int64_t)sizeof buf ? (size_t)max : sizeof buf;
    ssize_t n;
    do {
        n = read(*fdp, buf, want);
    } while (n < 0 && errno == EINTR);
    if (n > 0) {
        k_bld_append(out, buf, (int64_t)n);
        return (int64_t)n;
    }
    if (n == 0) {
        close(*fdp);
        *fdp = -1;
        return 0;
    }
    if (errno == EAGAIN || errno == EWOULDBLOCK) return -2;
    return -1;
}

K_API int64_t k_os_proc_read_out(int64_t id, k_rref out, int64_t max) {
    k_os_proc_ex *p = *k_os_proc_ex_slot(id);
    if (!p) return -1;
    return k_os_proc_read_fd(&p->out_fd, out, max);
}

K_API int64_t k_os_proc_read_err(int64_t id, k_rref out, int64_t max) {
    k_os_proc_ex *p = *k_os_proc_ex_slot(id);
    if (!p) return -1;
    return k_os_proc_read_fd(&p->err_fd, out, max);
}

K_API int32_t k_os_proc_wait(int64_t id) {
    k_os_proc_ex *p = *k_os_proc_ex_slot(id);
    if (!p) return -1;
    if (!p->done) {
        int status = 0;
        pid_t r;
        do {
            r = k_rt_fi("rt.os.waitpid_err") ? (errno = ECHILD, -1) : waitpid(p->pid, &status, 0);
        } while (r < 0 && errno == EINTR);
        if (r == p->pid) {
            p->status = WIFEXITED(status) ? WEXITSTATUS(status)
                      : WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1;
        } else {
            p->status = -1;
        }
        p->done = 1;
    }
    return p->status;
}

K_API uint8_t k_os_proc_kill(int64_t id, int32_t sig) {
    k_os_proc_ex *p = *k_os_proc_ex_slot(id);
    if (!p || p->done) return 0;
    int s = sig > 0 ? sig : SIGKILL;
    int ok = 0;
    if (p->pgid_own && kill(-p->pid, s) == 0) ok = 1;
    if (kill(p->pid, s) == 0) ok = 1;
    return (uint8_t)ok;
}

K_API void k_os_proc_close(int64_t id) {
    k_os_proc_ex **slot = k_os_proc_ex_slot(id);
    k_os_proc_ex *p = *slot;
    if (!p) return;
    if (p->out_fd >= 0) close(p->out_fd);
    if (p->err_fd >= 0) close(p->err_fd);
    if (!p->done) k_os_proc_wait(id);
    *slot = p->next;
    free(p);
}

/* ---- Networking (Unix domain sockets & TCP) ---- */

static void k_net_prep_sock(int fd) {
    k_os_set_cloexec(fd);
#ifdef SO_NOSIGPIPE
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
#elif defined(SIGPIPE)
    signal(SIGPIPE, SIG_IGN);
#endif
}

static void k_net_enable_nodelay_fd(int fd) {
    int one = 1;
    (void)setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
}

/* Cross-platform graceful cancel/reload flags, wake pipe, per-group cancel slots, and stdout mutex. */
static volatile sig_atomic_t g_k_cancel_flag = 0;
static volatile sig_atomic_t g_k_reload_flag = 0;
static volatile sig_atomic_t g_k_last_signal = 0;
static volatile sig_atomic_t g_k_cancel_wake_wr = -1;
static int g_k_cancel_wake_pipe[2] = { -1, -1 };
static pthread_mutex_t g_k_cancel_wake_mu = PTHREAD_MUTEX_INITIALIZER;
static volatile int32_t g_k_cancel_slot_used[256];
static volatile int32_t g_k_cancel_slot_val[256];
static pthread_mutex_t g_k_cancel_slot_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t g_k_stdout_mu = PTHREAD_MUTEX_INITIALIZER;

static void k_os_ensure_cancel_wake_pipe(void) {
    pthread_mutex_lock(&g_k_cancel_wake_mu);
    if (g_k_cancel_wake_pipe[0] < 0) {
        int p[2] = { -1, -1 };
        if (k_posix_pipe_cloexec(p, 1) == 0) {
            g_k_cancel_wake_pipe[0] = p[0];
            g_k_cancel_wake_pipe[1] = p[1];
            g_k_cancel_wake_wr = (sig_atomic_t)p[1];
        }
    }
    pthread_mutex_unlock(&g_k_cancel_wake_mu);
}

static void k_os_signal_cancel_wake_pipe(void) {
    int wfd = (int)g_k_cancel_wake_wr;
    if (wfd >= 0) {
        uint8_t b = 1;
        ssize_t r = write(wfd, &b, 1);
        (void)r;
    }
}

static void k_os_drain_cancel_wake_pipe(void) {
    int rfd = g_k_cancel_wake_pipe[0];
    if (rfd >= 0) {
        uint8_t buf[64];
        while (read(rfd, buf, sizeof buf) > 0) {}
    }
}

static void k_os_sig_cancel_handler(int sig) {
    int saved_errno = errno;
    g_k_last_signal = sig;
    if (g_k_cancel_flag) {
        signal(sig, SIG_DFL);
        raise(sig);
        errno = saved_errno;
        return;
    }
    g_k_cancel_flag = 1;
    k_os_signal_cancel_wake_pipe();
    errno = saved_errno;
}

static void k_os_sig_reload_handler(int sig) {
    g_k_last_signal = sig;
    g_k_reload_flag = 1;
}

K_API void k_os_install_cancel_handlers(void) {
    k_os_ensure_cancel_wake_pipe();
    g_k_cancel_flag = 0;
    g_k_reload_flag = 0;
    g_k_last_signal = 0;
    k_os_drain_cancel_wake_pipe();
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = k_os_sig_cancel_handler;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = 0;
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGTERM, &sa, NULL);
#ifdef SIGHUP
    struct sigaction sa_hup;
    memset(&sa_hup, 0, sizeof sa_hup);
    sa_hup.sa_handler = k_os_sig_reload_handler;
    sigemptyset(&sa_hup.sa_mask);
    sa_hup.sa_flags = SA_RESTART;
    sigaction(SIGHUP, &sa_hup, NULL);
#endif
}
K_API uint8_t k_os_is_cancelled(void) { return g_k_cancel_flag ? 1 : 0; }
K_API void k_os_request_cancel(void) {
    k_os_ensure_cancel_wake_pipe();
    g_k_cancel_flag = 1;
    k_os_signal_cancel_wake_pipe();
}
K_API void k_os_reset_cancel(void) {
    k_os_drain_cancel_wake_pipe();
    g_k_cancel_flag = 0;
    k_os_drain_cancel_wake_pipe();
    if (g_k_cancel_flag) k_os_signal_cancel_wake_pipe();
}
K_API uint8_t k_os_reload_requested(void) { return g_k_reload_flag ? 1 : 0; }
K_API void k_os_clear_reload(void) { g_k_reload_flag = 0; }
K_API int32_t k_os_last_signal(void) { return (int32_t)g_k_last_signal; }
K_API int32_t k_os_last_error(void) { return (int32_t)errno; }
K_API int32_t k_net_last_error(void) { return (int32_t)errno; }

K_API int64_t k_os_cancel_slot_alloc(void) {
    pthread_mutex_lock(&g_k_cancel_slot_mu);
    int64_t res = -1;
    for (int i = 0; i < 256; i++) {
        if (!g_k_cancel_slot_used[i]) {
            g_k_cancel_slot_used[i] = 1;
            __sync_lock_test_and_set(&g_k_cancel_slot_val[i], 0);
            res = i;
            break;
        }
    }
    pthread_mutex_unlock(&g_k_cancel_slot_mu);
    return res;
}
K_API void k_os_cancel_slot_set(int64_t slot) {
    if (slot >= 0 && slot < 256) __sync_lock_test_and_set(&g_k_cancel_slot_val[slot], 1);
}
K_API uint8_t k_os_cancel_slot_get(int64_t slot) {
    if (slot < 0 || slot >= 256) return 0;
    return __sync_fetch_and_add(&g_k_cancel_slot_val[slot], 0) ? 1 : 0;
}
K_API void k_os_cancel_slot_free(int64_t slot) {
    if (slot < 0 || slot >= 256) return;
    pthread_mutex_lock(&g_k_cancel_slot_mu);
    g_k_cancel_slot_used[slot] = 0;
    __sync_lock_test_and_set(&g_k_cancel_slot_val[slot], 0);
    pthread_mutex_unlock(&g_k_cancel_slot_mu);
}
K_API void k_os_stdout_lock(void) { pthread_mutex_lock(&g_k_stdout_mu); }
K_API void k_os_stdout_unlock(void) { pthread_mutex_unlock(&g_k_stdout_mu); }

static int k_net_socket_cloexec(int domain, int type, int proto) {
#ifdef SOCK_CLOEXEC
    if (!k_rt_fi("rt.os.sock_cloexec_fb")) {
        int s = socket(domain, type | SOCK_CLOEXEC, proto);
        if (s >= 0) return s;
    }
#endif
    int fd = socket(domain, type, proto);
    if (fd >= 0) k_os_set_cloexec(fd);
    return fd;
}

static int k_net_accept_cloexec(int lfd) {
    int cfd;
#if defined(__linux__) && defined(SYS_accept4) && defined(SOCK_CLOEXEC)
    do { cfd = (int)syscall(SYS_accept4, lfd, NULL, NULL, SOCK_CLOEXEC); } while (cfd < 0 && errno == EINTR);
    return cfd;
#else
    do { cfd = accept(lfd, NULL, NULL); } while (cfd < 0 && errno == EINTR);
    if (cfd >= 0) k_os_set_cloexec(cfd);
    return cfd;
#endif
}

K_API int64_t k_net_connect_unix(sl_u8 path) {
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof addr);
    if (path.len <= 0 || (size_t)path.len >= sizeof(addr.sun_path)) return -1;
    if (memchr(path.data, 0, (size_t)path.len)) return -1;
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, path.data, (size_t)path.len);
    addr.sun_path[path.len] = 0;
    int fd = k_net_socket_cloexec(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    k_net_prep_sock(fd);
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) {
        int saved = errno;
        close(fd);
        errno = saved;
        return -1;
    }
    return (int64_t)fd + 1;
}

K_API int64_t k_net_connect_pipe(sl_u8 path, int32_t timeout_ms) {
    (void)timeout_ms;
    return k_net_connect_unix(path);
}

K_API int64_t k_net_connect_tcp(sl_u8 host, int32_t port, int32_t timeout_ms) {
    char h[512];
    if (!k_os_cstr(host, h, sizeof h) || port < 0 || port > 65535) return -1;
    char pbuf[16];
    snprintf(pbuf, sizeof pbuf, "%d", port);
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(h[0] ? h : "127.0.0.1", pbuf, &hints, &res) != 0 || !res) return -1;
    int fd = -1;
    int64_t deadline_ns = timeout_ms > 0 ? k_os_deadline_ns(timeout_ms) : 0;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        if (timeout_ms > 0 && deadline_ns - k_os_clock_ns() <= 0) { errno = ETIMEDOUT; break; }
        int s = k_net_socket_cloexec(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (s < 0) continue;
        k_net_prep_sock(s);
        if (timeout_ms > 0) {
            int fl = fcntl(s, F_GETFL);
            if (fl >= 0) fcntl(s, F_SETFL, fl | O_NONBLOCK);
            int r = connect(s, ai->ai_addr, ai->ai_addrlen);
            if (r != 0 && errno == EINPROGRESS) {
                struct pollfd pfd;
                pfd.fd = s;
                pfd.events = POLLOUT;
                pfd.revents = 0;
                int pr = 0;
                for (;;) {
                    int64_t lns = deadline_ns - k_os_clock_ns();
                    if (lns <= 0) { pr = 0; break; }
                    int64_t lms = (lns + 999999LL) / 1000000LL;
                    int wms = lms > 2147483647LL ? 2147483647 : (int)lms;
                    pr = k_rt_fi("rt.os.connect_timeout") ? 0 : poll(&pfd, 1, wms);
                    if (pr < 0 && errno == EINTR) continue;
                    break;
                }
                if (pr > 0) {
                    int soerr = 0;
                    socklen_t slen = sizeof soerr;
                    if (getsockopt(s, SOL_SOCKET, SO_ERROR, &soerr, &slen) == 0) {
                        if (soerr == 0) r = 0;
                        else errno = soerr;
                    }
                } else if (pr == 0) {
                    errno = ETIMEDOUT;
                }
            }
            if (fl >= 0) fcntl(s, F_SETFL, fl);
            if (r == 0) { k_net_enable_nodelay_fd(s); fd = s; break; }
            { int saved = errno; close(s); errno = saved; }
        } else {
            if (connect(s, ai->ai_addr, ai->ai_addrlen) == 0) { k_net_enable_nodelay_fd(s); fd = s; break; }
            { int saved = errno; close(s); errno = saved; }
        }
    }
    freeaddrinfo(res);
    return fd >= 0 ? (int64_t)fd + 1 : -1;
}

K_API int64_t k_net_listen_tcp(sl_u8 host, int32_t port) {
    char h[512];
    if (host.len > 0) {
        if (!k_os_cstr(host, h, sizeof h)) return -1;
    } else {
        strcpy(h, "0.0.0.0");
    }
    if (port < 0 || port > 65535) return -1;
    char pbuf[16];
    snprintf(pbuf, sizeof pbuf, "%d", port);
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_flags = AI_PASSIVE;
    if (getaddrinfo(h[0] ? h : NULL, pbuf, &hints, &res) != 0 || !res) return -1;
    int fd = -1;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        int s = k_net_socket_cloexec(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (s < 0) continue;
        k_net_prep_sock(s);
        int one = 1;
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
        if (bind(s, ai->ai_addr, ai->ai_addrlen) == 0 && listen(s, 128) == 0) {
            k_os_set_nonblock(s);
            fd = s;
            break;
        }
        close(s);
    }
    freeaddrinfo(res);
    return fd >= 0 ? (int64_t)fd + 1 : -1;
}

K_API int32_t k_net_local_port(int64_t handle) {
    if (handle <= 0) return -1;
    int fd = (int)(handle - 1);
    struct sockaddr_storage ss;
    socklen_t len = sizeof ss;
    if (getsockname(fd, (struct sockaddr *)&ss, &len) != 0) return -1;
    if (ss.ss_family == AF_INET)
        return (int32_t)ntohs(((struct sockaddr_in *)&ss)->sin_port);
    if (ss.ss_family == AF_INET6)
        return (int32_t)ntohs(((struct sockaddr_in6 *)&ss)->sin6_port);
    return -1;
}

static uint8_t k_net_sockaddr_format(const struct sockaddr_storage *ss,
                                     k_rref host_out, int32_t *port_out) {
    char ip[INET6_ADDRSTRLEN];
    if (ss->ss_family == AF_INET) {
        const struct sockaddr_in *in = (const struct sockaddr_in *)ss;
        if (!inet_ntop(AF_INET, &in->sin_addr, ip, sizeof ip)) return 0;
        k_bld_append(host_out, ip, (int64_t)strlen(ip));
        if (port_out) *port_out = (int32_t)ntohs(in->sin_port);
        return 1;
    }
    if (ss->ss_family == AF_INET6) {
        const struct sockaddr_in6 *in6 = (const struct sockaddr_in6 *)ss;
        if (!inet_ntop(AF_INET6, &in6->sin6_addr, ip, sizeof ip)) return 0;
        k_bld_append(host_out, ip, (int64_t)strlen(ip));
        if (port_out) *port_out = (int32_t)ntohs(in6->sin6_port);
        return 1;
    }
    return 0;
}

K_API uint8_t k_net_local_addr(int64_t handle, k_rref host_out, int32_t *port_out) {
    if (handle <= 0) return 0;
    int fd = (int)(handle - 1);
    struct sockaddr_storage ss;
    socklen_t len = sizeof ss;
    memset(&ss, 0, sizeof ss);
    if (getsockname(fd, (struct sockaddr *)&ss, &len) != 0) return 0;
    return k_net_sockaddr_format(&ss, host_out, port_out);
}

K_API uint8_t k_net_peer_addr(int64_t handle, k_rref host_out, int32_t *port_out) {
    if (handle <= 0) return 0;
    int fd = (int)(handle - 1);
    struct sockaddr_storage ss;
    socklen_t len = sizeof ss;
    memset(&ss, 0, sizeof ss);
    if (getpeername(fd, (struct sockaddr *)&ss, &len) != 0) return 0;
    return k_net_sockaddr_format(&ss, host_out, port_out);
}

K_API uint8_t k_net_set_nodelay(int64_t handle, uint8_t on) {
    if (handle <= 0) return 0;
    int v = on ? 1 : 0;
    return setsockopt((int)(handle - 1), IPPROTO_TCP, TCP_NODELAY, &v, sizeof v) == 0 ? 1 : 0;
}

K_API uint8_t k_net_set_reuseport(int64_t handle, uint8_t on) {
    if (handle <= 0) return 0;
#ifdef SO_REUSEPORT
    int v = on ? 1 : 0;
    return setsockopt((int)(handle - 1), SOL_SOCKET, SO_REUSEPORT, &v, sizeof v) == 0 ? 1 : 0;
#else
    (void)on;
    return 0;
#endif
}

K_API int64_t k_net_bind_udp(sl_u8 host, int32_t port) {
    char h[512];
    if (host.len > 0) {
        if (!k_os_cstr(host, h, sizeof h)) return -1;
    } else {
        strcpy(h, "0.0.0.0");
    }
    if (port < 0 || port > 65535) return -1;
    char pbuf[16];
    snprintf(pbuf, sizeof pbuf, "%d", port);
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    hints.ai_flags = AI_PASSIVE;
    if (getaddrinfo(h[0] ? h : NULL, pbuf, &hints, &res) != 0 || !res) return -1;
    int fd = -1;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        int s = k_net_socket_cloexec(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (s < 0) continue;
        k_net_prep_sock(s);
        int one = 1;
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
        if (bind(s, ai->ai_addr, ai->ai_addrlen) == 0) {
            fd = s;
            break;
        }
        close(s);
    }
    freeaddrinfo(res);
    return fd >= 0 ? (int64_t)fd + 1 : -1;
}

static int64_t k_net_recvfrom_impl(int fd, k_rref out, int64_t max,
                                   k_rref peer_host, int32_t *peer_port, int flags) {
    if (max < 0) return -1;
    uint8_t buf[65536];
    size_t want = max < (int64_t)sizeof buf ? (size_t)max : sizeof buf;
    struct sockaddr_storage ss;
    socklen_t slen = sizeof ss;
    memset(&ss, 0, sizeof ss);
    ssize_t n;
    do {
        n = recvfrom(fd, buf, want, flags, (struct sockaddr *)&ss, &slen);
    } while (n < 0 && errno == EINTR);
    if (n >= 0) {
        if (n > 0) k_bld_append(out, buf, (int64_t)n);
        k_net_sockaddr_format(&ss, peer_host, peer_port);
        return (int64_t)n;
    }
    if (errno == EAGAIN || errno == EWOULDBLOCK) return -2;
    return -1;
}

K_API int64_t k_net_recvfrom(int64_t handle, k_rref out, int64_t max,
                             k_rref peer_host, int32_t *peer_port, int32_t timeout_ms) {
    if (handle <= 0 || max < 0) return -1;
    int fd = (int)(handle - 1);
    if (timeout_ms < 0) {
        return k_net_recvfrom_impl(fd, out, max, peer_host, peer_port, 0);
    }
    int flags = 0;
#ifdef MSG_DONTWAIT
    flags |= MSG_DONTWAIT;
#endif
    int64_t deadline_ns = timeout_ms > 0 ? k_os_deadline_ns(timeout_ms) : 0;
    for (;;) {
        int wait_ms = 0;
        if (timeout_ms > 0) {
            int64_t left_ns = deadline_ns - k_os_clock_ns();
            if (left_ns <= 0) return -2;
            int64_t left_ms = (left_ns + 999999LL) / 1000000LL;
            wait_ms = left_ms > 2147483647LL ? 2147483647 : (int)left_ms;
        }
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = k_rt_fi("rt.os.recvfrom_poll_eintr") ? (errno = EINTR, -1)
               : k_rt_fi("rt.os.recvfrom_poll_err") ? (errno = EBADF, -1)
               : poll(&pfd, 1, wait_ms);
        if (pr == 0) return -2;
        if (pr < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (pfd.revents & (POLLERR | POLLNVAL)) return -1;
        int64_t n = k_net_recvfrom_impl(fd, out, max, peer_host, peer_port, flags);
        if (n == -2 && timeout_ms > 0) continue;
        return n;
    }
}

K_API int64_t k_net_recvfrom_some(int64_t handle, k_rref out, int64_t max,
                                  k_rref peer_host, int32_t *peer_port) {
    if (handle <= 0 || max < 0) return -1;
    int flags = 0;
#ifdef MSG_DONTWAIT
    flags |= MSG_DONTWAIT;
#endif
    return k_net_recvfrom_impl((int)(handle - 1), out, max, peer_host, peer_port, flags);
}

static int64_t k_net_sendto_impl(int fd, sl_u8 data, sl_u8 host, int32_t port, int flags) {
    if (port < 0 || port > 65535 || data.len < 0) return -1;
    char h[512];
    if (!k_os_cstr(host, h, sizeof h) || !h[0]) return -1;
    struct sockaddr_storage ss;
    socklen_t slen = 0;
    memset(&ss, 0, sizeof ss);
    struct in_addr in4;
    struct in6_addr in6;
    if (inet_pton(AF_INET, h, &in4) == 1) {
        struct sockaddr_in *a = (struct sockaddr_in *)&ss;
        a->sin_family = AF_INET;
        a->sin_port = htons((uint16_t)port);
        a->sin_addr = in4;
        slen = sizeof(*a);
    } else if (inet_pton(AF_INET6, h, &in6) == 1) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)&ss;
        a->sin6_family = AF_INET6;
        a->sin6_port = htons((uint16_t)port);
        a->sin6_addr = in6;
        slen = sizeof(*a);
    } else {
        char pbuf[16];
        snprintf(pbuf, sizeof pbuf, "%d", port);
        struct sockaddr_storage lss;
        socklen_t lslen = sizeof lss;
        int fam = AF_UNSPEC;
        if (getsockname(fd, (struct sockaddr *)&lss, &lslen) == 0 &&
            (lss.ss_family == AF_INET || lss.ss_family == AF_INET6)) fam = lss.ss_family;
        struct addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof hints);
        hints.ai_family = fam;
        hints.ai_socktype = SOCK_DGRAM;
        if (getaddrinfo(h, pbuf, &hints, &res) != 0 || !res) return -1;
        if (res->ai_addrlen > sizeof ss) { freeaddrinfo(res); return -1; }
        memcpy(&ss, res->ai_addr, res->ai_addrlen);
        slen = res->ai_addrlen;
        freeaddrinfo(res);
    }
#ifdef MSG_NOSIGNAL
    flags |= MSG_NOSIGNAL;
#endif
    const uint8_t dummy = 0;
    const void *src = data.len > 0 ? (const void *)data.data : (const void *)&dummy;
    ssize_t w;
    do {
        w = sendto(fd, src, (size_t)data.len, flags, (struct sockaddr *)&ss, slen);
    } while (w < 0 && errno == EINTR);
    if (w >= 0) return (int64_t)w;
    if (errno == EAGAIN || errno == EWOULDBLOCK) return -2;
    return -1;
}

K_API int64_t k_net_sendto(int64_t handle, sl_u8 data, sl_u8 host, int32_t port) {
    if (handle <= 0) return -1;
    return k_net_sendto_impl((int)(handle - 1), data, host, port, 0);
}

K_API int64_t k_net_sendto_some(int64_t handle, sl_u8 data, sl_u8 host, int32_t port) {
    if (handle <= 0) return -1;
    int flags = 0;
#ifdef MSG_DONTWAIT
    flags |= MSG_DONTWAIT;
#endif
    return k_net_sendto_impl((int)(handle - 1), data, host, port, flags);
}

K_API int64_t k_net_accept(int64_t listener, int32_t timeout_ms) {
    if (listener <= 0) return -1;
    int lfd = (int)(listener - 1);
    int64_t deadline = timeout_ms > 0 ? k_os_clock_ns() + (int64_t)timeout_ms * 1000000LL : 0;
    for (;;) {
        int wait_ms = timeout_ms;
        if (deadline > 0) {
            int64_t rem = deadline - k_os_clock_ns();
            if (rem <= 0) return 0;
            int64_t ms = (rem + 999999LL) / 1000000LL;
            wait_ms = ms > INT_MAX ? INT_MAX : (int)ms;
        }
        struct pollfd pfd;
        pfd.fd = lfd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr;
        do { pr = poll(&pfd, 1, wait_ms); } while (pr < 0 && errno == EINTR);
        if (pr == 0) return 0;
        if (pr < 0 || (pfd.revents & (POLLERR | POLLNVAL))) return -1;
        int cfd = k_net_accept_cloexec(lfd);
        if (cfd < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK || errno == ECONNABORTED) { if (timeout_ms == 0) return 0; continue; }
            return -1;
        }
        int cfl = fcntl(cfd, F_GETFL);
        if (cfl >= 0 && (cfl & O_NONBLOCK)) fcntl(cfd, F_SETFL, cfl & ~O_NONBLOCK);
        k_net_prep_sock(cfd);
        k_net_enable_nodelay_fd(cfd);
        return (int64_t)cfd + 1;
    }
}

K_API int64_t k_net_read(int64_t handle, k_rref out, int64_t max) {
    if (handle <= 0 || max < 0) return -1;
    if (max == 0) return 0;
    int fd = (int)(handle - 1);
    uint8_t buf[65536];
    size_t want = max < (int64_t)sizeof buf ? (size_t)max : sizeof buf;
    ssize_t n;
    do {
        n = recv(fd, buf, want, 0);
    } while (n < 0 && errno == EINTR);
    if (n > 0) {
        k_bld_append(out, buf, (int64_t)n);
        return (int64_t)n;
    }
    if (n == 0) return 0;
    if (errno == EAGAIN || errno == EWOULDBLOCK) return -2;
    return -1;
}

K_API int64_t k_net_read_some(int64_t handle, k_rref out, int64_t max) {
    if (handle <= 0 || max < 0) return -1;
    if (max == 0) return 0;
    int fd = (int)(handle - 1);
    uint8_t buf[65536];
    size_t want = max < (int64_t)sizeof buf ? (size_t)max : sizeof buf;
    int flags = 0;
#ifdef MSG_DONTWAIT
    flags |= MSG_DONTWAIT;
#endif
    ssize_t n;
    do {
        n = recv(fd, buf, want, flags);
    } while (n < 0 && errno == EINTR);
    if (n > 0) {
        k_bld_append(out, buf, (int64_t)n);
        return (int64_t)n;
    }
    if (n == 0) return 0;
    if (errno == EAGAIN || errno == EWOULDBLOCK) return -2;
    return -1;
}

K_API int64_t k_net_write(int64_t handle, sl_u8 data) {
    if (handle <= 0) return -1;
    if (data.len <= 0) return 0;
    int fd = (int)(handle - 1);
    const uint8_t *src = data.data;
    size_t left = (size_t)data.len;
    int64_t written = 0;
    int flags = 0;
#ifdef MSG_NOSIGNAL
    flags = MSG_NOSIGNAL;
#endif
    while (left > 0) {
        size_t chunk = left < (size_t)INT_MAX ? left : (size_t)INT_MAX;
        ssize_t w = send(fd, src, chunk, flags);
        if (w < 0) {
            if (errno == EINTR) continue;
            return written > 0 ? written : -1;
        }
        if (w == 0) break;
        src += w;
        left -= (size_t)w;
        written += (int64_t)w;
    }
    return written;
}

K_API int64_t k_net_write_some(int64_t handle, sl_u8 data) {
    if (handle <= 0) return -1;
    if (data.len <= 0) return 0;
    int fd = (int)(handle - 1);
    int flags = 0;
#ifdef MSG_NOSIGNAL
    flags |= MSG_NOSIGNAL;
#endif
#ifdef MSG_DONTWAIT
    flags |= MSG_DONTWAIT;
#endif
    size_t chunk = (size_t)data.len < (size_t)INT_MAX ? (size_t)data.len : (size_t)INT_MAX;
#ifdef __APPLE__
    /* Avoid toggling O_NONBLOCK across concurrent readers/writers: XNU stream send()
       can still block on MSG_DONTWAIT when chunk exceeds free send-buffer space, so
       verify writability via poll(POLLOUT, 0) and bound chunk to (SO_SNDBUF - SO_NWRITE). */
    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLOUT;
    pfd.revents = 0;
    int pr;
    do { pr = poll(&pfd, 1, 0); } while (pr < 0 && errno == EINTR);
    if (pr < 0 || (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))) return -1;
    int sb = 0, nw = 0;
    socklen_t sl = (socklen_t)sizeof(int);
    if (pr == 0 || (getsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sb, &sl) == 0 &&
                    getsockopt(fd, SOL_SOCKET, SO_NWRITE, &nw, &sl) == 0 && sb <= nw))
        return 0;
    if (sb > nw && chunk > (size_t)(sb - nw)) chunk = (size_t)(sb - nw);
#endif
    ssize_t w;
    do {
        w = send(fd, data.data, chunk, flags);
    } while (w < 0 && errno == EINTR);
    if (w > 0) return (int64_t)w;
    if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) return 0;
    return -1;
}

K_API int32_t k_net_poll_read(int64_t handle, int32_t timeout_ms) {
    if (handle <= 0) return -1;
    struct pollfd pfd;
    pfd.fd = (int)(handle - 1);
    pfd.events = POLLIN;
    pfd.revents = 0;
    int r;
    do { r = poll(&pfd, 1, timeout_ms); } while (r < 0 && errno == EINTR);
    if (r < 0) return -1;
    if (r == 0) return 0;
    if (pfd.revents & POLLNVAL) return -1;
    return (pfd.revents & (POLLIN | POLLHUP | POLLERR)) ? 1 : 0;
}

K_API uint8_t k_net_set_timeout(int64_t handle, int32_t read_ms, int32_t write_ms) {
    if (handle <= 0) return 0;
    int fd = (int)(handle - 1);
    if (read_ms >= 0) {
        struct timeval tv;
        tv.tv_sec = read_ms / 1000;
        tv.tv_usec = (read_ms % 1000) * 1000;
        if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv) != 0) return 0;
    }
    if (write_ms >= 0) {
        struct timeval tv;
        tv.tv_sec = write_ms / 1000;
        tv.tv_usec = (write_ms % 1000) * 1000;
        if (setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv) != 0) return 0;
    }
    return 1;
}

K_API uint8_t k_net_shutdown_write(int64_t handle) {
    if (handle <= 0) return 0;
    return shutdown((int)(handle - 1), SHUT_WR) == 0 ? 1 : 0;
}

K_API void k_net_close(int64_t handle) {
    if (handle <= 0) return;
    int fd = (int)(handle - 1);
#ifdef K_HAVE_IO_REACTOR
    k_reactor_on_fd_close(fd);
#endif
    shutdown(fd, SHUT_RDWR);
    close(fd);
}

K_API uint8_t k_net_outbound_ip(k_rref out) {
    int s = k_net_socket_cloexec(AF_INET, SOCK_DGRAM, 0);
    if (s >= 0) {
        struct sockaddr_in dst;
        memset(&dst, 0, sizeof dst);
        dst.sin_family = AF_INET;
        dst.sin_port = htons(80);
        inet_pton(AF_INET, "8.8.8.8", &dst.sin_addr);
        if (!k_rt_fi("rt.os.local_ip_fail") && connect(s, (struct sockaddr *)&dst, sizeof dst) == 0) {
            struct sockaddr_in loc;
            socklen_t len = sizeof loc;
            if (getsockname(s, (struct sockaddr *)&loc, &len) == 0) {
                char ip[INET_ADDRSTRLEN];
                if (inet_ntop(AF_INET, &loc.sin_addr, ip, sizeof ip)) {
                    close(s);
                    k_bld_append(out, ip, (int64_t)strlen(ip));
                    return 1;
                }
            }
        }
        close(s);
    }
    k_bld_append(out, "127.0.0.1", 9);
    return 1;
}

#if K_NEED_THREADS || K_NEED_TASK_WAIT

static int k_net_cancel_pipe_init(int p[2]) {
    p[0] = p[1] = -1;
#if defined(__linux__) && defined(SYS_pipe2) && defined(O_CLOEXEC) && defined(O_NONBLOCK)
    if (!k_rt_fi("rt.os.pipe2_fb") && syscall(SYS_pipe2, p, O_CLOEXEC | O_NONBLOCK) == 0) return 1;
#endif
    if (pipe(p) != 0) return 0;
    for (int i = 0; i < 2; i++) {
        k_os_set_cloexec(p[i]);
        int fl = fcntl(p[i], F_GETFL);
        if (fl >= 0) fcntl(p[i], F_SETFL, fl | O_NONBLOCK);
    }
    return 1;
}

static void k_net_cancel_pipe_wake(int p[2]) {
    if (p[1] >= 0) {
        uint8_t b = 1;
        ssize_t r = write(p[1], &b, 1);
        (void)r;
    }
}

static void k_net_cancel_pipe_close(int p[2]) {
    if (p[0] >= 0) { close(p[0]); p[0] = -1; }
    if (p[1] >= 0) { close(p[1]); p[1] = -1; }
}

/* Waits for fd readiness or cancel_fd readability.
   Returns 1 on fd event (storing *revents_out), 0 on timeout,
   -2 on cancellation, -1 on poll error. */
static int k_net_poll_cancellable(int fd, short events, int cancel_fd,
                                  int32_t timeout_ms, int64_t deadline_ns,
                                  short *revents_out) {
    if (revents_out) *revents_out = 0;
    for (;;) {
        int wait_ms = -1;
        if (timeout_ms == 0) {
            wait_ms = 0;
        } else if (timeout_ms > 0) {
            int64_t rem_ns = deadline_ns - k_os_clock_ns();
            if (rem_ns <= 0) return 0;
            int64_t rem_ms = (rem_ns + 999999) / 1000000;
            wait_ms = rem_ms > INT_MAX ? INT_MAX : (int)rem_ms;
        }
        struct pollfd pfds[2];
        pfds[0].fd = fd;
        pfds[0].events = events;
        pfds[0].revents = 0;
        pfds[1].fd = cancel_fd;
        pfds[1].events = POLLIN;
        pfds[1].revents = 0;
        int r = k_rt_fi("rt.os.poll_err") ? (errno = EIO, -1)
              : poll(pfds, cancel_fd >= 0 ? 2 : 1, wait_ms);
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) return 0;
        if (cancel_fd >= 0 && pfds[1].revents != 0) return -2;
        if (pfds[0].revents != 0) {
            if (revents_out) *revents_out = pfds[0].revents;
            return 1;
        }
    }
}

/* Cancellable async TCP accept (result: int64_t handle >0, 0 timeout, -1 error). */
#ifdef K_HAVE_IO_REACTOR
typedef struct {
    k_os_foreign_task task;
    int64_t listener;
    int32_t timeout_ms;
    int64_t deadline_ns;
    k_reactor_op rop;
    int started, cancelled;
} k_net_accept_task;

static int64_t k_net_accept_try_now(int lfd) {
    struct pollfd pfd;
    pfd.fd = lfd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int pr;
    do { pr = poll(&pfd, 1, 0); } while (pr < 0 && errno == EINTR);
    if (pr == 0) return -2; /* would-block */
    if (pr < 0 || (pfd.revents & (POLLERR | POLLNVAL))) return -1;
    int cfd = k_net_accept_cloexec(lfd);
    if (cfd < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK || errno == ECONNABORTED) return -2;
        return -1;
    }
    int cfl = fcntl(cfd, F_GETFL);
    if (cfl >= 0 && (cfl & O_NONBLOCK)) fcntl(cfd, F_SETFL, cfl & ~O_NONBLOCK);
    k_net_prep_sock(cfd);
    k_net_enable_nodelay_fd(cfd);
    return (int64_t)cfd + 1;
}

static k_task_poll k_net_accept_poll(void *frame, void *result) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    if (st->cancelled) return K_OS_POLL_ERROR;
    if (st->listener <= 0) { *(int64_t *)result = -1; return K_OS_POLL_READY; }
    int lfd = (int)(st->listener - 1);
    if (!st->started) {
        if (k_rt_fi("rt.os.accept_thr")) { *(int64_t *)result = -1; return K_OS_POLL_READY; }
        int64_t fast = k_net_accept_try_now(lfd);
        if (fast != -2) { *(int64_t *)result = fast; return K_OS_POLL_READY; }
        if (st->timeout_ms == 0) { *(int64_t *)result = 0; return K_OS_POLL_READY; }
        st->deadline_ns = st->timeout_ms > 0
            ? k_os_clock_ns() + (int64_t)st->timeout_ms * 1000000LL : 0;
        st->started = 1;
        if (!k_reactor_submit(&st->rop, lfd, 1, st->deadline_ns)) { *(int64_t *)result = -1; return K_OS_POLL_READY; }
        return K_OS_POLL_PENDING;
    }
    int rs = k_reactor_status(&st->rop);
    if (rs == 0) return K_OS_POLL_PENDING;
    if (rs == 2) { *(int64_t *)result = 0; return K_OS_POLL_READY; }
    if (rs == 3) { *(int64_t *)result = -1; return K_OS_POLL_READY; }
    if (rs == 4) return K_OS_POLL_ERROR;
    /* Ready: attempt non-blocking accept; re-arm if spurious wakeup (EAGAIN). */
    int64_t got = k_net_accept_try_now(lfd);
    if (got != -2) { *(int64_t *)result = got; return K_OS_POLL_READY; }
    if (st->deadline_ns > 0 && k_os_clock_ns() >= st->deadline_ns) { *(int64_t *)result = 0; return K_OS_POLL_READY; }
    if (!k_reactor_submit(&st->rop, lfd, 1, st->deadline_ns)) { *(int64_t *)result = -1; return K_OS_POLL_READY; }
    return K_OS_POLL_PENDING;
}
static void k_net_accept_cancel(void *frame) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    st->cancelled = 1;
    if (st->started) k_reactor_cancel(&st->rop, 0);
}
static bool k_net_accept_drain(void *frame) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    st->cancelled = 1;
    if (st->started) k_reactor_cancel(&st->rop, 1);
    return true;
}
static void k_net_accept_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_net_accept_task *st = (k_net_accept_task *)frame;
    if (st->started) k_reactor_cancel(&st->rop, 1);
    free(st);
}
static bool k_net_accept_arm(void *frame, const k_os_task_waker *waker) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    if (!st->started || st->cancelled) return false;
    return k_reactor_arm(&st->rop, waker);
}
K_API uint64_t k_net_accept_task_open(int64_t listener, int32_t timeout_ms) {
    k_net_accept_task *st = (k_net_accept_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->listener = listener;
    st->timeout_ms = timeout_ms;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int64_t);
    st->task.frame = st;
    st->task.poll = k_net_accept_poll;
    st->task.request_cancel = k_net_accept_cancel;
    st->task.drain = k_net_accept_drain;
    st->task.finish = k_net_accept_finish;
    st->task.arm = k_net_accept_arm;
    return (uint64_t)(uintptr_t)&st->task;
}
#else
typedef struct {
    k_os_foreign_task task;
    int64_t listener;
    int32_t timeout_ms;
    int cancel_pipe[2];
    k_mutex mu;
    pthread_t thr;
    int started, done, cancelled, delivered, thr_started, thr_joined;
    int64_t result;
    k_os_task_waker waker;
} k_net_accept_task;

static void *k_net_accept_worker(void *opaque) {
    k_net_accept_task *st = (k_net_accept_task *)opaque;
    int lfd = (int)(st->listener - 1);
    int64_t deadline_ns = st->timeout_ms > 0
        ? k_os_clock_ns() + (int64_t)st->timeout_ms * 1000000LL : 0;
    int64_t res = -1;
    for (;;) {
        short rev = 0;
        int pr = k_net_poll_cancellable(lfd, POLLIN, st->cancel_pipe[0],
                                        st->timeout_ms, deadline_ns, &rev);
        if (pr == 0) { res = 0; break; }
        if (pr < 0) { res = -1; break; }
        if (rev & (POLLERR | POLLNVAL)) { res = -1; break; }
        int cfd = k_net_accept_cloexec(lfd);
        if (cfd < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK) {
                if (st->timeout_ms == 0) { res = 0; break; }
                continue;
            }
            res = -1;
            break;
        }
        k_net_prep_sock(cfd);
        k_net_enable_nodelay_fd(cfd);
        res = (int64_t)cfd + 1;
        break;
    }
    k_mutex_lock(&st->mu);
    if (st->cancelled && res > 0) {
        k_net_close(res);
        res = -1;
    }
    st->result = res;
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    k_mutex_unlock(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return NULL;
}

static k_task_poll k_net_accept_poll(void *frame, void *result) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done) {
        int64_t r = st->result;
        st->result = -1;
        st->delivered = 1;
        k_mutex_unlock(&st->mu);
        *(int64_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        k_mutex_unlock(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->started) {
        st->started = 1;
        if (st->listener <= 0 || st->cancel_pipe[0] < 0) {
            st->result = -1;
            st->done = 1;
            st->delivered = 1;
            k_mutex_unlock(&st->mu);
            *(int64_t *)result = -1;
            return K_OS_POLL_READY;
        }
        if (k_rt_fi("rt.os.accept_thr") || pthread_create(&st->thr, NULL, k_net_accept_worker, st) != 0) {
            st->result = -1;
            st->done = 1;
            st->delivered = 1;
            k_mutex_unlock(&st->mu);
            *(int64_t *)result = -1;
            return K_OS_POLL_READY;
        }
        st->thr_started = 1;
    }
    k_mutex_unlock(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_net_accept_cancel(void *frame) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    k_mutex_lock(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    k_net_cancel_pipe_wake(st->cancel_pipe);
    k_mutex_unlock(&st->mu);
}

static bool k_net_accept_drain(void *frame) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    k_net_accept_cancel(frame);
    if (st->thr_started && !st->thr_joined) {
        pthread_join(st->thr, NULL);
        st->thr_joined = 1;
    }
    return true;
}

static void k_net_accept_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_net_accept_task *st = (k_net_accept_task *)frame;
    k_net_accept_drain(frame);
    if (!st->delivered && st->result > 0) {
        k_net_close(st->result);
        st->result = -1;
    }
    k_net_cancel_pipe_close(st->cancel_pipe);
    pthread_mutex_destroy(&st->mu);
    free(st);
}

static bool k_net_accept_arm(void *frame, const k_os_task_waker *waker) {
    k_net_accept_task *st = (k_net_accept_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done || st->cancelled) {
        k_mutex_unlock(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    k_mutex_unlock(&st->mu);
    return true;
}

K_API uint64_t k_net_accept_task_open(int64_t listener, int32_t timeout_ms) {
    k_net_accept_task *st = (k_net_accept_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->cancel_pipe[0] = st->cancel_pipe[1] = -1;
    if (k_mutex_init(&st->mu) != 0) { free(st); return 0; }
    k_net_cancel_pipe_init(st->cancel_pipe);
    st->listener = listener;
    st->timeout_ms = timeout_ms;
    st->result = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int64_t);
    st->task.frame = st;
    st->task.poll = k_net_accept_poll;
    st->task.request_cancel = k_net_accept_cancel;
    st->task.drain = k_net_accept_drain;
    st->task.finish = k_net_accept_finish;
    st->task.arm = k_net_accept_arm;
    return (uint64_t)(uintptr_t)&st->task;
}
#endif /* K_HAVE_IO_REACTOR */

K_API void k_net_accept_task_discard(uint64_t token) {
    if (!token) return;
    k_net_accept_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

/* Cancellable async TCP connect (result: int64_t handle >0 or -1). */
typedef struct {
    k_os_foreign_task task;
    uint8_t *host_buf;
    int64_t host_len;
    int32_t port;
    int32_t timeout_ms;
    int cancel_pipe[2];
    k_mutex mu;
    k_cond cb_cv;
    pthread_t thr;
    int started, done, cancelled, delivered, thr_started, thr_detached, in_cb, refs;
    int64_t result;
    k_os_task_waker waker;
} k_net_connect_task;

static void k_net_connect_destroy(k_net_connect_task *st) {
    if (!st->delivered && st->result > 0) {
        k_net_close(st->result);
        st->result = -1;
    }
    k_net_cancel_pipe_close(st->cancel_pipe);
    pthread_cond_destroy(&st->cb_cv);
    pthread_mutex_destroy(&st->mu);
    free(st->host_buf);
    free(st);
}

static int k_net_connect_is_cancelled(k_net_connect_task *st) {
    k_mutex_lock(&st->mu);
    int c = st->cancelled;
    k_mutex_unlock(&st->mu);
    return c;
}

static void *k_net_connect_worker(void *opaque) {
    k_net_connect_task *st = (k_net_connect_task *)opaque;
    int64_t res = -1;
    char h[512];
    sl_u8 host_sl = { st->host_buf, st->host_len };
    int host_ok = (st->host_len == 0) ? (strcpy(h, "127.0.0.1"), 1)
                                      : (k_os_cstr(host_sl, h, sizeof h) != NULL);
    if (host_ok && st->port >= 0 && st->port <= 65535 && !k_net_connect_is_cancelled(st)) {
        char pbuf[16];
        snprintf(pbuf, sizeof pbuf, "%d", st->port);
        struct addrinfo hints, *ai_res = NULL;
        memset(&hints, 0, sizeof hints);
        hints.ai_family = AF_UNSPEC;
        hints.ai_socktype = SOCK_STREAM;
        if (getaddrinfo(h[0] ? h : "127.0.0.1", pbuf, &hints, &ai_res) == 0 && ai_res) {
            int32_t poll_to = st->timeout_ms > 0 ? st->timeout_ms : -1;
            int64_t deadline_ns = k_os_deadline_ns(st->timeout_ms);
            int fd = -1;
            for (struct addrinfo *ai = ai_res; ai; ai = ai->ai_next) {
                if (k_net_connect_is_cancelled(st)) break;
                int s = k_net_socket_cloexec(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
                if (s < 0) continue;
                k_net_prep_sock(s);
                int fl = fcntl(s, F_GETFL);
                if (fl >= 0) fcntl(s, F_SETFL, fl | O_NONBLOCK);
                int r = connect(s, ai->ai_addr, ai->ai_addrlen);
                int cancelled_or_timed_out = 0;
                if (r != 0 && errno == EINPROGRESS) {
                    short rev = 0;
                    int pr = k_net_poll_cancellable(s, POLLOUT, st->cancel_pipe[0],
                                                    poll_to, deadline_ns, &rev);
                    if (pr == 1) {
                        int soerr = 0;
                        socklen_t slen = sizeof soerr;
                        if (getsockopt(s, SOL_SOCKET, SO_ERROR, &soerr, &slen) == 0 && soerr == 0)
                            r = 0;
                    } else if (pr == 0 || pr == -2) {
                        cancelled_or_timed_out = 1;
                    }
                }
                if (r == 0) {
                    if (fl >= 0) fcntl(s, F_SETFL, fl);
                    k_net_enable_nodelay_fd(s);
                    fd = s;
                    break;
                }
                close(s);
                if (cancelled_or_timed_out) break;
            }
            freeaddrinfo(ai_res);
            if (fd >= 0) res = (int64_t)fd + 1;
        }
    }
    k_mutex_lock(&st->mu);
    if ((st->cancelled || k_rt_fi("rt.os.connect_cancel_race")) && res > 0) {
        k_net_close(res);
        res = -1;
    }
    st->result = res;
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    if (w.signal) {
        st->in_cb = 1;
        k_mutex_unlock(&st->mu);
        w.signal(w.context, K_OS_WAKE_READY);
        k_mutex_lock(&st->mu);
        st->in_cb = 0;
        k_cond_broadcast(&st->cb_cv);
    }
    int last = (--st->refs == 0);
    k_mutex_unlock(&st->mu);
    if (last) k_net_connect_destroy(st);
    return NULL;
}

static k_task_poll k_net_connect_poll(void *frame, void *result) {
    k_net_connect_task *st = (k_net_connect_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done) {
        int64_t r = st->result;
        st->result = -1;
        st->delivered = 1;
        k_mutex_unlock(&st->mu);
        *(int64_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        k_mutex_unlock(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->started) {
        st->started = 1;
        if (k_rt_fi("rt.os.connect_pipe") || st->cancel_pipe[0] < 0) {
            st->result = -1;
            st->done = 1;
            st->delivered = 1;
            k_mutex_unlock(&st->mu);
            *(int64_t *)result = -1;
            return K_OS_POLL_READY;
        }
        st->refs++;
        if (k_rt_fi("rt.os.connect_thr") || pthread_create(&st->thr, NULL, k_net_connect_worker, st) != 0) {
            st->refs--;
            st->result = -1;
            st->done = 1;
            st->delivered = 1;
            k_mutex_unlock(&st->mu);
            *(int64_t *)result = -1;
            return K_OS_POLL_READY;
        }
        st->thr_started = 1;
    }
    k_mutex_unlock(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_net_connect_cancel(void *frame) {
    k_net_connect_task *st = (k_net_connect_task *)frame;
    k_mutex_lock(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    k_net_cancel_pipe_wake(st->cancel_pipe);
    k_mutex_unlock(&st->mu);
}

static bool k_net_connect_drain(void *frame) {
    k_net_connect_cancel(frame);
    return true;
}

static void k_net_connect_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_net_connect_task *st = (k_net_connect_task *)frame;
    k_mutex_lock(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    k_net_cancel_pipe_wake(st->cancel_pipe);
    while (st->in_cb) k_cond_wait(&st->cb_cv, &st->mu);
    if (st->thr_started && !st->thr_detached) {
        pthread_detach(st->thr);
        st->thr_detached = 1;
    }
    int last = (--st->refs == 0);
    k_mutex_unlock(&st->mu);
    if (last) k_net_connect_destroy(st);
}

static bool k_net_connect_arm(void *frame, const k_os_task_waker *waker) {
    k_net_connect_task *st = (k_net_connect_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done || st->cancelled) {
        k_mutex_unlock(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    k_mutex_unlock(&st->mu);
    return true;
}

K_API uint64_t k_net_connect_tcp_task_open(sl_u8 host, int32_t port, int32_t timeout_ms) {
    k_net_connect_task *st = (k_net_connect_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->cancel_pipe[0] = st->cancel_pipe[1] = -1;
    if (k_mutex_init(&st->mu) != 0) { free(st); return 0; }
    if (k_cond_init(&st->cb_cv) != 0) { pthread_mutex_destroy(&st->mu); free(st); return 0; }
    k_net_cancel_pipe_init(st->cancel_pipe);
    st->refs = 1;
    st->host_buf = k_os_dup_slice(host, &st->host_len);
    st->port = port;
    st->timeout_ms = timeout_ms;
    st->result = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int64_t);
    st->task.frame = st;
    st->task.poll = k_net_connect_poll;
    st->task.request_cancel = k_net_connect_cancel;
    st->task.drain = k_net_connect_drain;
    st->task.finish = k_net_connect_finish;
    st->task.arm = k_net_connect_arm;
    return (uint64_t)(uintptr_t)&st->task;
}

K_API void k_net_connect_tcp_task_discard(uint64_t token) {
    if (!token) return;
    k_net_connect_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

/* Cancellable async socket readiness poll (events: 1=POLLIN, 2=POLLOUT;
   result: int32_t 1 ready, 0 timeout, -1 error/cancelled). */
/* Cancellable async readiness poll (events: 1=read, 2=write; result: 1 ready, 0 timeout, -1 error). */
#ifdef K_HAVE_IO_REACTOR
typedef struct {
    k_os_foreign_task task;
    int64_t handle;
    int32_t events;
    int32_t timeout_ms;
    k_reactor_op rop;
    int started, cancelled;
} k_net_poll_task;

static k_task_poll k_net_poll_task_poll(void *frame, void *result) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    if (st->cancelled) return K_OS_POLL_ERROR;
    if (st->handle <= 0 || (st->events != 1 && st->events != 2)) {
        *(int32_t *)result = -1;
        return K_OS_POLL_READY;
    }
    int fd = (int)(st->handle - 1);
    if (!st->started) {
        if (k_rt_fi("rt.os.poll_thr")) { *(int32_t *)result = -1; return K_OS_POLL_READY; }
        /* Fast path: instant non-blocking check before arming reactor. */
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = st->events == 2 ? POLLOUT : POLLIN;
        pfd.revents = 0;
        int pr;
        do { pr = poll(&pfd, 1, 0); } while (pr < 0 && errno == EINTR);
        if (pr < 0) { *(int32_t *)result = -1; return K_OS_POLL_READY; }
        if (pr > 0) {
            *(int32_t *)result = (pfd.revents & POLLNVAL) ? -1 : 1;
            return K_OS_POLL_READY;
        }
        if (st->timeout_ms == 0) { *(int32_t *)result = 0; return K_OS_POLL_READY; }
        int64_t dl = st->timeout_ms > 0
            ? k_os_clock_ns() + (int64_t)st->timeout_ms * 1000000LL : 0;
        st->started = 1;
        if (!k_reactor_submit(&st->rop, fd, st->events, dl)) { *(int32_t *)result = -1; return K_OS_POLL_READY; }
        return K_OS_POLL_PENDING;
    }
    int rs = k_reactor_status(&st->rop);
    if (rs == 0) return K_OS_POLL_PENDING;
    if (rs == 1) { *(int32_t *)result = 1; return K_OS_POLL_READY; }
    if (rs == 2) { *(int32_t *)result = 0; return K_OS_POLL_READY; }
    if (rs == 3) { *(int32_t *)result = -1; return K_OS_POLL_READY; }
    return K_OS_POLL_ERROR;
}
static void k_net_poll_task_cancel(void *frame) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    st->cancelled = 1;
    if (st->started) k_reactor_cancel(&st->rop, 0);
}
static bool k_net_poll_task_drain(void *frame) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    st->cancelled = 1;
    if (st->started) k_reactor_cancel(&st->rop, 1);
    return true;
}
static void k_net_poll_task_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_net_poll_task *st = (k_net_poll_task *)frame;
    if (st->started) k_reactor_cancel(&st->rop, 1);
    free(st);
}
static bool k_net_poll_task_arm(void *frame, const k_os_task_waker *waker) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    if (!st->started || st->cancelled) return false;
    return k_reactor_arm(&st->rop, waker);
}
K_API uint64_t k_net_poll_task_open(int64_t handle, int32_t events, int32_t timeout_ms) {
    k_net_poll_task *st = (k_net_poll_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->handle = handle;
    st->events = events;
    st->timeout_ms = timeout_ms;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_net_poll_task_poll;
    st->task.request_cancel = k_net_poll_task_cancel;
    st->task.drain = k_net_poll_task_drain;
    st->task.finish = k_net_poll_task_finish;
    st->task.arm = k_net_poll_task_arm;
    return (uint64_t)(uintptr_t)&st->task;
}
#else
typedef struct {
    k_os_foreign_task task;
    int64_t handle;
    int32_t events;
    int32_t timeout_ms;
    int cancel_pipe[2];
    k_mutex mu;
    pthread_t thr;
    int started, done, cancelled, thr_started, thr_joined;
    int32_t result;
    k_os_task_waker waker;
} k_net_poll_task;

static void *k_net_poll_worker(void *opaque) {
    k_net_poll_task *st = (k_net_poll_task *)opaque;
    int fd = (int)(st->handle - 1);
    short ev = st->events == 2 ? POLLOUT : POLLIN;
    int64_t deadline_ns = st->timeout_ms > 0
        ? k_os_clock_ns() + (int64_t)st->timeout_ms * 1000000LL : 0;
    short rev = 0;
    int pr = k_net_poll_cancellable(fd, ev, st->cancel_pipe[0],
                                    st->timeout_ms, deadline_ns, &rev);
    int32_t res = -1;
    if (pr == 0) {
        res = 0;
    } else if (pr == 1) {
        if (rev & POLLNVAL) res = -1;
        else if (rev & (ev | POLLHUP | POLLERR)) res = 1;
        else res = 0;
    }
    k_mutex_lock(&st->mu);
    st->result = st->cancelled ? -1 : res;
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    k_mutex_unlock(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return NULL;
}

static k_task_poll k_net_poll_task_poll(void *frame, void *result) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done) {
        int32_t r = st->result;
        k_mutex_unlock(&st->mu);
        *(int32_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        k_mutex_unlock(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->started) {
        st->started = 1;
        if (st->handle <= 0 || (st->events != 1 && st->events != 2) || st->cancel_pipe[0] < 0) {
            st->result = -1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
        if (k_rt_fi("rt.os.poll_thr") || pthread_create(&st->thr, NULL, k_net_poll_worker, st) != 0) {
            st->result = -1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
        st->thr_started = 1;
    }
    k_mutex_unlock(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_net_poll_task_cancel(void *frame) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    k_mutex_lock(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    k_net_cancel_pipe_wake(st->cancel_pipe);
    k_mutex_unlock(&st->mu);
}

static bool k_net_poll_task_drain(void *frame) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    k_net_poll_task_cancel(frame);
    if (st->thr_started && !st->thr_joined) {
        pthread_join(st->thr, NULL);
        st->thr_joined = 1;
    }
    return true;
}

static void k_net_poll_task_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal;
    (void)started;
    k_net_poll_task *st = (k_net_poll_task *)frame;
    k_net_poll_task_drain(frame);
    k_net_cancel_pipe_close(st->cancel_pipe);
    pthread_mutex_destroy(&st->mu);
    free(st);
}

static bool k_net_poll_task_arm(void *frame, const k_os_task_waker *waker) {
    k_net_poll_task *st = (k_net_poll_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done || st->cancelled) {
        k_mutex_unlock(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    k_mutex_unlock(&st->mu);
    return true;
}

K_API uint64_t k_net_poll_task_open(int64_t handle, int32_t events, int32_t timeout_ms) {
    k_net_poll_task *st = (k_net_poll_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->cancel_pipe[0] = st->cancel_pipe[1] = -1;
    if (k_mutex_init(&st->mu) != 0) { free(st); return 0; }
    k_net_cancel_pipe_init(st->cancel_pipe);
    st->handle = handle;
    st->events = events;
    st->timeout_ms = timeout_ms;
    st->result = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_net_poll_task_poll;
    st->task.request_cancel = k_net_poll_task_cancel;
    st->task.drain = k_net_poll_task_drain;
    st->task.finish = k_net_poll_task_finish;
    st->task.arm = k_net_poll_task_arm;
    return (uint64_t)(uintptr_t)&st->task;
}
#endif /* K_HAVE_IO_REACTOR */

K_API void k_net_poll_task_discard(uint64_t token) {
    if (!token) return;
    k_net_poll_task_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

/* Zero-polling async wait for global cancel (SIGINT/SIGTERM/request_cancel). */
#ifdef K_HAVE_IO_REACTOR
typedef struct {
    k_os_foreign_task task;
    k_reactor_op rop;
    int started, cancelled;
} k_os_cancel_wait_task;

static k_task_poll k_os_cancel_wait_poll(void *frame, void *result) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    if (g_k_cancel_flag) { *(int32_t *)result = 1; return K_OS_POLL_READY; }
    if (st->cancelled) return K_OS_POLL_ERROR;
    if (!st->started) {
        st->started = 1;
        k_os_ensure_cancel_wake_pipe();
        if (g_k_cancel_flag) { *(int32_t *)result = 1; return K_OS_POLL_READY; }
        if (!k_reactor_submit_cancel_wait(&st->rop, g_k_cancel_wake_pipe[0])) { *(int32_t *)result = 0; return K_OS_POLL_READY; }
        if (g_k_cancel_flag) { k_reactor_cancel(&st->rop, 1); *(int32_t *)result = 1; return K_OS_POLL_READY; }
        return K_OS_POLL_PENDING;
    }
    int rs = k_reactor_status(&st->rop);
    if (g_k_cancel_flag) { *(int32_t *)result = 1; return K_OS_POLL_READY; }
    if (rs == 4) return K_OS_POLL_ERROR;
    if (rs != 0 && !k_reactor_submit_cancel_wait(&st->rop, g_k_cancel_wake_pipe[0])) { *(int32_t *)result = 0; return K_OS_POLL_READY; }
    return K_OS_POLL_PENDING;
}
static void k_os_cancel_wait_cancel(void *frame) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    st->cancelled = 1;
    if (st->started) k_reactor_cancel(&st->rop, 0);
}
static bool k_os_cancel_wait_drain(void *frame) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    st->cancelled = 1;
    if (st->started) k_reactor_cancel(&st->rop, 1);
    return true;
}
static void k_os_cancel_wait_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    if (st->started) k_reactor_cancel(&st->rop, 1);
    free(st);
}
static bool k_os_cancel_wait_arm(void *frame, const k_os_task_waker *waker) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    if (!st->started || st->cancelled || g_k_cancel_flag) return false;
    return k_reactor_arm(&st->rop, waker);
}
K_API uint64_t k_os_cancel_wait_open(void) {
    k_os_ensure_cancel_wake_pipe();
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_os_cancel_wait_poll;
    st->task.request_cancel = k_os_cancel_wait_cancel;
    st->task.drain = k_os_cancel_wait_drain;
    st->task.finish = k_os_cancel_wait_finish;
    st->task.arm = k_os_cancel_wait_arm;
    return (uint64_t)(uintptr_t)&st->task;
}
#else
typedef struct {
    k_os_foreign_task task;
    int cancel_pipe[2];
    k_mutex mu;
    pthread_t thr;
    int started, done, cancelled, thr_started, thr_joined;
    int32_t result;
    k_os_task_waker waker;
} k_os_cancel_wait_task;

static void *k_os_cancel_wait_worker(void *opaque) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)opaque;
    int32_t res = 0;
    for (;;) {
        if (g_k_cancel_flag) { res = 1; break; }
        struct pollfd pfds[2];
        pfds[0].fd = g_k_cancel_wake_pipe[0];
        pfds[0].events = POLLIN;
        pfds[0].revents = 0;
        pfds[1].fd = st->cancel_pipe[0];
        pfds[1].events = POLLIN;
        pfds[1].revents = 0;
        int r = poll(pfds, 2, -1);
        if (r < 0) {
            if (errno == EINTR) continue;
            res = 0;
            break;
        }
        if (pfds[1].revents != 0) { res = 0; break; }
        if (g_k_cancel_flag || pfds[0].revents != 0) {
            if (g_k_cancel_flag) { res = 1; break; }
        }
    }
    k_mutex_lock(&st->mu);
    st->result = st->cancelled ? 0 : res;
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    k_mutex_unlock(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return NULL;
}

static k_task_poll k_os_cancel_wait_poll(void *frame, void *result) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    if (g_k_cancel_flag) {
        *(int32_t *)result = 1;
        return K_OS_POLL_READY;
    }
    k_mutex_lock(&st->mu);
    if (st->done) {
        int32_t r = st->result;
        k_mutex_unlock(&st->mu);
        *(int32_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        k_mutex_unlock(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->started) {
        st->started = 1;
        k_os_ensure_cancel_wake_pipe();
        if (g_k_cancel_flag) {
            st->result = 1;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = 1;
            return K_OS_POLL_READY;
        }
        if (g_k_cancel_wake_pipe[0] < 0 || st->cancel_pipe[0] < 0 ||
            pthread_create(&st->thr, NULL, k_os_cancel_wait_worker, st) != 0) {
            st->result = 0;
            st->done = 1;
            k_mutex_unlock(&st->mu);
            *(int32_t *)result = 0;
            return K_OS_POLL_READY;
        }
        st->thr_started = 1;
    }
    k_mutex_unlock(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_os_cancel_wait_cancel(void *frame) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    k_mutex_lock(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    k_net_cancel_pipe_wake(st->cancel_pipe);
    k_mutex_unlock(&st->mu);
}

static bool k_os_cancel_wait_drain(void *frame) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    k_os_cancel_wait_cancel(frame);
    if (st->thr_started && !st->thr_joined) {
        pthread_join(st->thr, NULL);
        st->thr_joined = 1;
    }
    return true;
}

static void k_os_cancel_wait_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    k_os_cancel_wait_drain(frame);
    k_net_cancel_pipe_close(st->cancel_pipe);
    pthread_mutex_destroy(&st->mu);
    free(st);
}

static bool k_os_cancel_wait_arm(void *frame, const k_os_task_waker *waker) {
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)frame;
    k_mutex_lock(&st->mu);
    if (st->done || st->cancelled || g_k_cancel_flag) {
        k_mutex_unlock(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    k_mutex_unlock(&st->mu);
    return true;
}

K_API uint64_t k_os_cancel_wait_open(void) {
    k_os_ensure_cancel_wake_pipe();
    k_os_cancel_wait_task *st = (k_os_cancel_wait_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    st->cancel_pipe[0] = st->cancel_pipe[1] = -1;
    if (k_mutex_init(&st->mu) != 0) { free(st); return 0; }
    k_net_cancel_pipe_init(st->cancel_pipe);
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_os_cancel_wait_poll;
    st->task.request_cancel = k_os_cancel_wait_cancel;
    st->task.drain = k_os_cancel_wait_drain;
    st->task.finish = k_os_cancel_wait_finish;
    st->task.arm = k_os_cancel_wait_arm;
    return (uint64_t)(uintptr_t)&st->task;
}
#endif /* K_HAVE_IO_REACTOR */

K_API void k_os_cancel_wait_discard(uint64_t token) {
    if (!token) return;
    k_os_cancel_wait_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

#else /* POSIX single-threaded standalone build without K_NEED_TASK_WAIT */

static k_task_poll k_net_unavail_i64_poll(void *frame, void *result) {
    (void)frame; *(int64_t *)result = -1; return K_OS_POLL_READY;
}
static k_task_poll k_net_unavail_i32_poll(void *frame, void *result) {
    (void)frame; *(int32_t *)result = -1; return K_OS_POLL_READY;
}
static uint64_t k_net_unavail_open(size_t result_size, k_task_poll (*poll_fn)(void *, void *)) {
    k_os_foreign_task *t = (k_os_foreign_task *)calloc(1, sizeof(*t));
    if (!t) return 0;
    t->abi_version = 1;
    t->struct_size = (uint32_t)sizeof(*t);
    t->result_size = result_size;
    t->frame = t;
    t->poll = poll_fn;
    t->drain = k_os_noop_drain;
    t->finish = k_os_free_finish;
    t->arm = k_os_noop_arm;
    return (uint64_t)(uintptr_t)t;
}
K_API uint64_t k_net_accept_task_open(int64_t listener, int32_t timeout_ms) {
    (void)listener; (void)timeout_ms;
    return k_net_unavail_open(sizeof(int64_t), k_net_unavail_i64_poll);
}
K_API void k_net_accept_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
K_API uint64_t k_net_connect_tcp_task_open(sl_u8 host, int32_t port, int32_t timeout_ms) {
    (void)host; (void)port; (void)timeout_ms;
    return k_net_unavail_open(sizeof(int64_t), k_net_unavail_i64_poll);
}
K_API void k_net_connect_tcp_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
K_API uint64_t k_net_poll_task_open(int64_t handle, int32_t events, int32_t timeout_ms) {
    (void)handle; (void)events; (void)timeout_ms;
    return k_net_unavail_open(sizeof(int32_t), k_net_unavail_i32_poll);
}
K_API void k_net_poll_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
K_API uint64_t k_os_cancel_wait_open(void) {
    return k_net_unavail_open(sizeof(int32_t), k_net_unavail_i32_poll);
}
K_API void k_os_cancel_wait_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
#endif

#elif defined(_WIN32)
/* Windows implementations for core OS primitives + Named Pipe IPC (\\.\pipe\docker_engine). */
K_API uint8_t k_os_cwd(k_rref out) {
    wchar_t w[K_OS_PATH_MAX];
    DWORD n = GetCurrentDirectoryW(K_OS_PATH_MAX, w);
    return (n > 0 && n < K_OS_PATH_MAX) ? (uint8_t)k_os_append_wide(out, w, (int)n) : 0;
}
K_API uint8_t k_os_chdir(sl_u8 path) {
    k_os_char p[K_OS_PATH_MAX];
    return k_os_native(path, p) >= 0 && SetCurrentDirectoryW(p) ? 1 : 0;
}
static const wchar_t *k_win_strip_device_prefix(wchar_t *w, int *slen_io) {
    int slen = *slen_io;
    if (slen >= 8 && wcsncmp(w, L"\\\\?\\UNC\\", 8) == 0) {
        /* Rewrite \\?\UNC\server\share -> \\server\share */
        w[6] = L'\\';
        *slen_io = slen - 6;
        return w + 6;
    }
    if (slen >= 4 && wcsncmp(w, L"\\\\?\\", 4) == 0) {
        *slen_io = slen - 4;
        return w + 4;
    }
    return w;
}
K_API uint8_t k_os_realpath(sl_u8 path, k_rref out) {
    k_os_char p[K_OS_PATH_MAX], w[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    HANDLE h = CreateFileW(p, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    typedef DWORD (WINAPI *k_gfpnh_fn)(HANDLE, LPWSTR, DWORD, DWORD);
    static k_gfpnh_fn gfpnh = NULL;
    static int gfpnh_loaded = 0;
    if (!gfpnh_loaded) {
        HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
        if (k32) gfpnh = (k_gfpnh_fn)(uintptr_t)GetProcAddress(k32, "GetFinalPathNameByHandleW");
        gfpnh_loaded = 1;
    }
    DWORD n = 0;
    if (gfpnh && !k_rt_fi("rt.os.win_realpath_fb")) n = gfpnh(h, w, K_OS_PATH_MAX, 0);
    CloseHandle(h);
    if (n > 0 && n < K_OS_PATH_MAX) {
        int slen = (int)n;
        const wchar_t *src = k_win_strip_device_prefix(w, &slen);
        return (uint8_t)k_os_append_wide(out, src, slen);
    }
    n = GetFullPathNameW(p, K_OS_PATH_MAX, w, NULL);
    return (n > 0 && n < K_OS_PATH_MAX) ? (uint8_t)k_os_append_wide(out, w, (int)n) : 0;
}
K_API uint8_t k_os_temp_dir(k_rref out) {
    wchar_t w[K_OS_PATH_MAX];
    DWORD n = GetTempPathW(K_OS_PATH_MAX, w);
    return (n > 0 && n < K_OS_PATH_MAX) ? (uint8_t)k_os_append_wide(out, w, (int)n) : 0;
}
K_API int32_t k_os_stat_kind(sl_u8 path, uint8_t follow_links) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    DWORD a = GetFileAttributesW(p);
    if (a == INVALID_FILE_ATTRIBUTES) return 0;
    if (!follow_links && (a & FILE_ATTRIBUTE_REPARSE_POINT)) return 3;
    return (a & FILE_ATTRIBUTE_DIRECTORY) ? 2 : 1;
}
K_API int32_t k_os_stat_mode(sl_u8 path, uint8_t follow_links) {
    (void)follow_links;
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return -1;
    DWORD a = GetFileAttributesW(p);
    if (a == INVALID_FILE_ATTRIBUTES) return -1;
    return (a & FILE_ATTRIBUTE_DIRECTORY) ? 0755 : 0644;
}
K_API int64_t k_os_stat_size(sl_u8 path, uint8_t follow_links) {
    (void)follow_links;
    k_os_char p[K_OS_PATH_MAX];
    WIN32_FILE_ATTRIBUTE_DATA d;
    if (k_os_native(path, p) < 0 || !GetFileAttributesExW(p, GetFileExInfoStandard, &d)) return -1;
    return ((int64_t)d.nFileSizeHigh << 32) | (int64_t)d.nFileSizeLow;
}
K_API int64_t k_os_stat_mtime(sl_u8 path, uint8_t follow_links) {
    (void)follow_links;
    k_os_char p[K_OS_PATH_MAX];
    WIN32_FILE_ATTRIBUTE_DATA d;
    if (k_os_native(path, p) < 0 || !GetFileAttributesExW(p, GetFileExInfoStandard, &d)) return -1;
    uint64_t t = ((uint64_t)d.ftLastWriteTime.dwHighDateTime << 32) | (uint64_t)d.ftLastWriteTime.dwLowDateTime;
    return (t >= 116444736000000000ULL) ? (int64_t)((t - 116444736000000000ULL) / 10000000ULL) : 0;
}
K_API uint8_t k_os_readlink(sl_u8 path, k_rref out) { (void)path; (void)out; return 0; }
K_API uint8_t k_os_symlink(sl_u8 target, sl_u8 linkpath) { (void)target; (void)linkpath; return 0; }
K_API uint8_t k_os_chmod(sl_u8 path, int32_t mode) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    DWORD a = GetFileAttributesW(p);
    if (a == INVALID_FILE_ATTRIBUTES) return 0;
    DWORD na = (mode & 0200) ? (a & ~(DWORD)FILE_ATTRIBUTE_READONLY) : (a | FILE_ATTRIBUTE_READONLY);
    return (na == a || SetFileAttributesW(p, na)) ? 1 : 0;
}
K_API uint8_t k_os_utimes(sl_u8 path, int64_t mtime_sec) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0 || mtime_sec < 0) return 0;
    HANDLE h = CreateFileW(p, FILE_WRITE_ATTRIBUTES,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    uint64_t t = (uint64_t)mtime_sec * 10000000ULL + 116444736000000000ULL;
    FILETIME ft;
    ft.dwLowDateTime = (DWORD)(t & 0xFFFFFFFFULL);
    ft.dwHighDateTime = (DWORD)(t >> 32);
    BOOL ok = SetFileTime(h, NULL, &ft, &ft);
    CloseHandle(h);
    return ok ? 1 : 0;
}
K_API uint8_t k_os_is_tty(int32_t fd) {
    HANDLE h = GetStdHandle(fd == 0 ? STD_INPUT_HANDLE : (fd == 2 ? STD_ERROR_HANDLE : STD_OUTPUT_HANDLE));
    DWORD m = 0;
    return (h && h != INVALID_HANDLE_VALUE && GetConsoleMode(h, &m)) ? 1 : 0;
}
K_API int32_t k_os_tty_cols(int32_t fd) {
    HANDLE h = GetStdHandle(fd == 0 ? STD_INPUT_HANDLE : (fd == 2 ? STD_ERROR_HANDLE : STD_OUTPUT_HANDLE));
    CONSOLE_SCREEN_BUFFER_INFO info;
    return (h && h != INVALID_HANDLE_VALUE && GetConsoleScreenBufferInfo(h, &info))
        ? (int32_t)(info.srWindow.Right - info.srWindow.Left + 1) : 0;
}
K_API uint8_t k_os_enable_vt(int32_t fd) {
    HANDLE h = GetStdHandle(fd == 2 ? STD_ERROR_HANDLE : STD_OUTPUT_HANDLE);
    DWORD m = 0;
    if (!h || h == INVALID_HANDLE_VALUE || !GetConsoleMode(h, &m)) return 1;
    return SetConsoleMode(h, m | 0x0004) ? 1 : 0;
}
K_API uint8_t k_os_read_line_noecho(k_rref out) {
    HANDLE h = GetStdHandle(STD_INPUT_HANDLE);
    DWORD oldm = 0;
    int has_con = (h && h != INVALID_HANDLE_VALUE && GetConsoleMode(h, &oldm));
    if (has_con) SetConsoleMode(h, oldm & ~(DWORD)ENABLE_ECHO_INPUT);
    uint8_t ok = k_os_read_line(out);
    if (has_con) SetConsoleMode(h, oldm);
    return ok;
}

/* ---- Terminal TTY primitives (Windows) --------------------------------- */
#ifndef ENABLE_VIRTUAL_TERMINAL_PROCESSING
#define ENABLE_VIRTUAL_TERMINAL_PROCESSING 0x0004
#endif
#ifndef ENABLE_EXTENDED_FLAGS
#define ENABLE_EXTENDED_FLAGS 0x0080
#endif
#ifndef ENABLE_QUICK_EDIT_MODE
#define ENABLE_QUICK_EDIT_MODE 0x0040
#endif
#ifndef ENABLE_WINDOW_INPUT
#define ENABLE_WINDOW_INPUT 0x0008
#endif
#ifndef ENABLE_MOUSE_INPUT
#define ENABLE_MOUSE_INPUT 0x0010
#endif

static HANDLE k_term_win_in;
static HANDLE k_term_win_out;
static DWORD k_term_win_in_mode;
static DWORD k_term_win_out_mode;
static UINT k_term_win_cp;
static int k_term_raw_depth;
static int k_term_have_saved;
static int64_t k_term_raw_gen;
static int32_t k_term_raw_w = -1;
static int32_t k_term_raw_h = -1;

K_API uint8_t k_term_uses_vt_input(void) { return 0; }
K_API uint8_t k_term_is_tty_io(void) { return (k_os_is_tty(0) && k_os_is_tty(1)) ? 1 : 0; }
K_API void k_term_set_alt_screen(uint8_t active) { (void)active; }
K_API int64_t k_term_raw_generation(void) { return k_term_raw_gen; }
K_API void k_term_raw_size(int32_t *width, int32_t *height) {
    *width = k_term_raw_w;
    *height = k_term_raw_h;
}

K_API uint8_t k_term_size(int32_t *width, int32_t *height) {
    *width = 0; *height = 0;
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (!GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), &info)) return 0;
    *width = (int32_t)(info.srWindow.Right - info.srWindow.Left + 1);
    *height = (int32_t)(info.srWindow.Bottom - info.srWindow.Top + 1);
    return (*width > 0 && *height > 0) ? 1 : 0;
}

K_API uint8_t k_term_pixels(int32_t *width, int32_t *height) {
    *width = 0; *height = 0;
    CONSOLE_FONT_INFO font;
    int32_t cols = 0, rows = 0;
    if (!k_term_size(&cols, &rows) || !GetCurrentConsoleFont(GetStdHandle(STD_OUTPUT_HANDLE), FALSE, &font)) return 0;
    *width = cols * (int32_t)font.dwFontSize.X;
    *height = rows * (int32_t)font.dwFontSize.Y;
    return 1;
}

K_API uint8_t k_term_enable_raw(void) {
    if (k_term_raw_depth > 0) { k_term_raw_depth++; return 1; }
    k_term_win_in = GetStdHandle(STD_INPUT_HANDLE);
    k_term_win_out = GetStdHandle(STD_OUTPUT_HANDLE);
    if (!GetConsoleMode(k_term_win_in, &k_term_win_in_mode) ||
        !GetConsoleMode(k_term_win_out, &k_term_win_out_mode)) return 0;
    DWORD in_mode = (k_term_win_in_mode | ENABLE_WINDOW_INPUT | ENABLE_MOUSE_INPUT | ENABLE_EXTENDED_FLAGS) &
                    ~(DWORD)(ENABLE_ECHO_INPUT | ENABLE_LINE_INPUT | ENABLE_PROCESSED_INPUT | ENABLE_QUICK_EDIT_MODE);
    DWORD out_mode = k_term_win_out_mode | ENABLE_PROCESSED_OUTPUT | ENABLE_VIRTUAL_TERMINAL_PROCESSING;
    if (!SetConsoleMode(k_term_win_in, in_mode)) return 0;
    if (!SetConsoleMode(k_term_win_out, out_mode)) { SetConsoleMode(k_term_win_in, k_term_win_in_mode); return 0; }
    k_term_win_cp = GetConsoleOutputCP();
    if (!k_term_win_cp || !SetConsoleOutputCP(CP_UTF8)) { SetConsoleMode(k_term_win_out, k_term_win_out_mode); SetConsoleMode(k_term_win_in, k_term_win_in_mode); return 0; }
    k_term_raw_w = -1;
    k_term_raw_h = -1;
    int32_t w = 0, h = 0;
    if (k_term_size(&w, &h)) { k_term_raw_w = w; k_term_raw_h = h; }
    k_term_raw_gen++;
    k_term_have_saved = 1;
    k_term_raw_depth = 1;
    return 1;
}

K_API uint8_t k_term_disable_raw(void) {
    if (k_term_raw_depth == 0) return 1;
    if (--k_term_raw_depth > 0) return 1;
    if (!k_term_have_saved) return 0;
    k_term_have_saved = 0;
    k_term_raw_w = -1;
    k_term_raw_h = -1;
    k_term_raw_gen++;
    BOOL in_ok = SetConsoleMode(k_term_win_in, k_term_win_in_mode);
    BOOL out_ok = SetConsoleMode(k_term_win_out, k_term_win_out_mode);
    BOOL cp_ok = SetConsoleOutputCP(k_term_win_cp);
    return (in_ok && out_ok && cp_ok) ? 1 : 0;
}

K_API uint8_t k_term_write(sl_u8 bytes) {
    if (bytes.len <= 0) return 1;
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    DWORD mode = 0;
    if (GetConsoleMode(output, &mode)) {
        WCHAR wide[4096];
        int64_t start = 0;
        while (start < bytes.len) {
            int chunk = k_term_utf8_cut(bytes.data + start, bytes.len - start, 4096);
            int n = MultiByteToWideChar(CP_UTF8, 0, (const char *)(bytes.data + start), chunk, wide, 4096);
            if (n <= 0) return 0;
            for (DWORD off = 0; off < (DWORD)n; ) {
                DWORD wrote = 0;
                if (!WriteConsoleW(output, wide + off, (DWORD)n - off, &wrote, NULL) || !wrote) return 0;
                off += wrote;
            }
            start += chunk;
        }
        return 1;
    }
    int64_t at = 0;
    while (at < bytes.len) {
        int chunk = bytes.len - at > 1048576 ? 1048576 : (int)(bytes.len - at);
        int wrote = _write(_fileno(stdout), bytes.data + at, (unsigned int)chunk);
        if (wrote <= 0) return 0;
        at += wrote;
    }
    return 1;
}

K_API uint8_t k_term_write_cursor(sl_u8 bytes, int32_t x, int32_t y) {
    if (!k_term_write(bytes)) return 0;
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (!GetConsoleScreenBufferInfo(output, &info)) return 0;
    if (x < 0 || y < 0 || x > (int32_t)(info.srWindow.Right - info.srWindow.Left) ||
        y > (int32_t)(info.srWindow.Bottom - info.srWindow.Top)) return 0;
    COORD target = {(SHORT)(info.srWindow.Left + x), (SHORT)(info.srWindow.Top + y)};
    if (target.X != info.dwCursorPosition.X || target.Y != info.dwCursorPosition.Y) {
        return SetConsoleCursorPosition(output, target) ? 1 : 0;
    }
    return 1;
}

K_API uint8_t k_term_cursor_position(int32_t *x, int32_t *y) {
    *x = 0; *y = 0;
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (!GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), &info)) return 0;
    *x = (int32_t)(info.dwCursorPosition.X - info.srWindow.Left);
    *y = (int32_t)(info.dwCursorPosition.Y - info.srWindow.Top);
    return (*x >= 0 && *y >= 0) ? 1 : 0;
}

K_API int32_t k_term_read_raw(sl_u8 out, int32_t timeout_ms) {
    (void)out; (void)timeout_ms;
    return -1;
}

K_API int32_t k_term_read_win_record(int32_t *event_type, int32_t *a, int32_t *b, int32_t *c,
                                     int32_t *d, uint32_t *e, uint32_t *f, int32_t *win_left,
                                     int32_t *win_top, int32_t timeout_ms) {
    *event_type = 0; *a = 0; *b = 0; *c = 0; *d = 0; *e = 0; *f = 0; *win_left = 0; *win_top = 0;
    HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
    DWORD timeout = timeout_ms < 0 ? INFINITE : (DWORD)timeout_ms;
    DWORD wait = WaitForSingleObject(input, timeout);
    if (wait == WAIT_TIMEOUT) return 0;
    if (wait != WAIT_OBJECT_0) return -1;
    INPUT_RECORD record;
    DWORD count = 0;
    if (!ReadConsoleInputW(input, &record, 1, &count) || count == 0) return -1;
    *event_type = (int32_t)record.EventType;
    if (record.EventType == KEY_EVENT) {
        *a = record.Event.KeyEvent.bKeyDown ? 1 : 0;
        *b = (int32_t)record.Event.KeyEvent.wRepeatCount;
        *c = (int32_t)record.Event.KeyEvent.wVirtualKeyCode;
        *d = (int32_t)record.Event.KeyEvent.wVirtualScanCode;
        *e = (uint32_t)record.Event.KeyEvent.uChar.UnicodeChar;
        *f = (uint32_t)record.Event.KeyEvent.dwControlKeyState;
    } else if (record.EventType == MOUSE_EVENT) {
        *a = (int32_t)record.Event.MouseEvent.dwMousePosition.X;
        *b = (int32_t)record.Event.MouseEvent.dwMousePosition.Y;
        *c = (int32_t)record.Event.MouseEvent.dwEventFlags;
        *e = (uint32_t)record.Event.MouseEvent.dwButtonState;
        *f = (uint32_t)record.Event.MouseEvent.dwControlKeyState;
        CONSOLE_SCREEN_BUFFER_INFO info;
        if (GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), &info)) {
            *win_left = (int32_t)info.srWindow.Left;
            *win_top = (int32_t)info.srWindow.Top;
        }
    } else if (record.EventType == WINDOW_BUFFER_SIZE_EVENT) {
        *a = (int32_t)record.Event.WindowBufferSizeEvent.dwSize.X;
        *b = (int32_t)record.Event.WindowBufferSizeEvent.dwSize.Y;
    } else if (record.EventType == FOCUS_EVENT) {
        *a = record.Event.FocusEvent.bSetFocus ? 1 : 0;
    }
    return 1;
}
K_API int32_t k_os_getuid(void) { return 0; }
K_API int32_t k_os_getgid(void) { return 0; }
K_API int32_t k_os_getpid(void) { return (int32_t)GetCurrentProcessId(); }
K_API uint8_t k_os_env_all(k_rref out) {
    LPWCH blk = GetEnvironmentStringsW();
    if (!blk) return 0;
    for (const wchar_t *p = blk; *p; ) {
        int len = (int)wcslen(p);
        if (p[0] != L'=') {
            k_os_append_wide(out, p, len);
            uint8_t z = 0;
            k_bld_append(out, &z, 1);
        }
        p += len + 1;
    }
    FreeEnvironmentStringsW(blk);
    return 1;
}
K_API uint8_t k_os_setenv(sl_u8 name, sl_u8 val) {
    if (g_k_tls_venv) return k_venv_set_raw(g_k_tls_venv, name, val);
    k_os_char n[K_OS_PATH_MAX], v[K_OS_PATH_MAX];
    if (k_os_native(name, n) < 0) return 0;
    if (val.len == 0) return SetEnvironmentVariableW(n, L"") ? 1 : 0;
    if (k_os_native(val, v) < 0) return 0;
    return SetEnvironmentVariableW(n, v) ? 1 : 0;
}
K_API uint8_t k_os_unsetenv(sl_u8 name) {
    if (g_k_tls_venv) return k_venv_unset_raw(g_k_tls_venv, name);
    k_os_char n[K_OS_PATH_MAX];
    if (k_os_native(name, n) < 0) return 0;
    return SetEnvironmentVariableW(n, NULL) ? 1 : 0;
}
K_API uint8_t k_os_hostname(k_rref out) {
    wchar_t w[256];
    DWORD n = 256;
    if (!GetComputerNameW(w, &n)) { k_bld_append(out, "localhost", 9); return 1; }
    return (uint8_t)k_os_append_wide(out, w, (int)n);
}

/* ---- Windows Cancel Handlers, Cancel Slots, and Stdout Lock ---- */
static volatile LONG g_k_win_cancel_flag = 0;
static volatile LONG g_k_win_reload_flag = 0;
static volatile LONG g_k_win_last_signal = 0;
static HANDLE g_k_win_cancel_ev = NULL;
static volatile LONG g_k_win_cancel_slot_used[256];
static volatile LONG g_k_win_cancel_slot_val[256];
static SRWLOCK g_k_win_slot_lock = SRWLOCK_INIT;
static SRWLOCK g_k_win_stdout_lock = SRWLOCK_INIT;

static void k_win_spin_lock(SRWLOCK *lk) { AcquireSRWLockExclusive(lk); }
static void k_win_spin_unlock(SRWLOCK *lk) { ReleaseSRWLockExclusive(lk); }

static void k_win_ensure_cancel_ev(void) {
    if (!g_k_win_cancel_ev || k_rt_fi("rt.os.win_cancel_ev_race")) {
        HANDLE ev = CreateEventW(NULL, TRUE, FALSE, NULL);
        if (ev) {
            if (InterlockedCompareExchangePointer((PVOID volatile *)&g_k_win_cancel_ev, ev, NULL) != NULL) {
                CloseHandle(ev);
            }
        }
    }
}

static BOOL WINAPI k_win_ctrl_handler(DWORD ctrl_type) {
    if (ctrl_type == CTRL_C_EVENT || ctrl_type == CTRL_BREAK_EVENT ||
        ctrl_type == CTRL_CLOSE_EVENT || ctrl_type == CTRL_SHUTDOWN_EVENT) {
        InterlockedExchange(&g_k_win_last_signal, (LONG)ctrl_type);
        if (InterlockedCompareExchange(&g_k_win_cancel_flag, 1, 0) != 0) {
            return FALSE; /* Second Ctrl-C terminates immediately */
        }
        if (g_k_win_cancel_ev) SetEvent(g_k_win_cancel_ev);
        return TRUE;
    }
    return FALSE;
}

K_API void k_os_install_cancel_handlers(void) {
    k_win_ensure_cancel_ev();
    InterlockedExchange(&g_k_win_cancel_flag, 0);
    InterlockedExchange(&g_k_win_reload_flag, 0);
    InterlockedExchange(&g_k_win_last_signal, 0);
    if (g_k_win_cancel_ev) ResetEvent(g_k_win_cancel_ev);
    SetConsoleCtrlHandler(k_win_ctrl_handler, TRUE);
}
K_API uint8_t k_os_is_cancelled(void) {
    return InterlockedCompareExchange(&g_k_win_cancel_flag, 0, 0) ? 1 : 0;
}
K_API void k_os_request_cancel(void) {
    k_win_ensure_cancel_ev();
    InterlockedExchange(&g_k_win_cancel_flag, 1);
    if (g_k_win_cancel_ev) SetEvent(g_k_win_cancel_ev);
}
K_API void k_os_reset_cancel(void) {
    InterlockedExchange(&g_k_win_cancel_flag, 0);
    if (g_k_win_cancel_ev) ResetEvent(g_k_win_cancel_ev);
}
K_API uint8_t k_os_reload_requested(void) {
    return InterlockedCompareExchange(&g_k_win_reload_flag, 0, 0) ? 1 : 0;
}
K_API void k_os_clear_reload(void) { InterlockedExchange(&g_k_win_reload_flag, 0); }
K_API int32_t k_os_last_signal(void) {
    return (int32_t)InterlockedCompareExchange(&g_k_win_last_signal, 0, 0);
}
K_API int32_t k_os_last_error(void) { return (int32_t)GetLastError(); }

K_API int64_t k_os_cancel_slot_alloc(void) {
    k_win_spin_lock(&g_k_win_slot_lock);
    int64_t res = -1;
    for (int i = 0; i < 256; i++) {
        if (!g_k_win_cancel_slot_used[i]) {
            g_k_win_cancel_slot_used[i] = 1;
            InterlockedExchange(&g_k_win_cancel_slot_val[i], 0);
            res = i;
            break;
        }
    }
    k_win_spin_unlock(&g_k_win_slot_lock);
    return res;
}
K_API void k_os_cancel_slot_set(int64_t slot) {
    if (slot >= 0 && slot < 256) InterlockedExchange(&g_k_win_cancel_slot_val[slot], 1);
}
K_API uint8_t k_os_cancel_slot_get(int64_t slot) {
    if (slot < 0 || slot >= 256) return 0;
    return InterlockedCompareExchange(&g_k_win_cancel_slot_val[slot], 0, 0) ? 1 : 0;
}
K_API void k_os_cancel_slot_free(int64_t slot) {
    if (slot < 0 || slot >= 256) return;
    k_win_spin_lock(&g_k_win_slot_lock);
    g_k_win_cancel_slot_used[slot] = 0;
    InterlockedExchange(&g_k_win_cancel_slot_val[slot], 0);
    k_win_spin_unlock(&g_k_win_slot_lock);
}
K_API void k_os_stdout_lock(void) { k_win_spin_lock(&g_k_win_stdout_lock); }
K_API void k_os_stdout_unlock(void) { k_win_spin_unlock(&g_k_win_stdout_lock); }

/* ---- Windows Extended Child Process (CreateProcessW + Pipes) ---- */
typedef struct k_win_proc_ex {
    int used;
    uint32_t gen;
    int refs;
    int closing;
    HANDLE h_proc;
    HANDLE h_out;
    HANDLE h_err;
    int done;
    int32_t status;
} k_win_proc_ex;

static k_win_proc_ex g_win_procs[256];
static SRWLOCK g_win_procs_lock = SRWLOCK_INIT;
static uint32_t g_win_proc_gen = 0;

static k_win_proc_ex *k_win_proc_find_locked(int64_t id) {
    int slot = (int)((id & 0xFF) - 1);
    uint32_t gen = (uint32_t)((uint64_t)id >> 8);
    if (id <= 0 || slot < 0 || slot >= 256 || !gen) return NULL;
    k_win_proc_ex *p = &g_win_procs[slot];
    return (p->used && p->gen == gen) ? p : NULL;
}

static k_win_proc_ex *k_win_proc_ref(int64_t id) {
    k_win_spin_lock(&g_win_procs_lock);
    k_win_proc_ex *p = k_win_proc_find_locked(id);
    if (p && !p->closing) p->refs++;
    else p = NULL;
    k_win_spin_unlock(&g_win_procs_lock);
    return p;
}

static void k_win_proc_unref(k_win_proc_ex *p) {
    k_win_spin_lock(&g_win_procs_lock);
    if (--p->refs == 0 && p->closing) {
        if (p->h_out) CloseHandle(p->h_out);
        if (p->h_err) CloseHandle(p->h_err);
        if (p->h_proc) CloseHandle(p->h_proc);
        memset(p, 0, sizeof *p);
    }
    k_win_spin_unlock(&g_win_procs_lock);
}

static void k_win_append_wstr(wchar_t **buf, size_t *len, size_t *cap, const wchar_t *src, size_t n) {
    if (*len + n + 4 > *cap) {
        size_t nc = (*cap ? *cap * 2 : 256) + n + 4;
        wchar_t *nb = (wchar_t *)realloc(*buf, nc * sizeof(wchar_t));
        if (!nb) return;
        *buf = nb;
        *cap = nc;
    }
    memcpy(*buf + *len, src, n * sizeof(wchar_t));
    *len += n;
    (*buf)[*len] = 0;
}

static void k_win_append_quoted_arg(wchar_t **buf, size_t *len, size_t *cap, const char *utf8, int ulen) {
    int wn = ulen > 0 ? MultiByteToWideChar(CP_UTF8, 0, utf8, ulen, NULL, 0) : 0;
    wchar_t *w = (wchar_t *)malloc(((size_t)wn + 1) * sizeof(wchar_t));
    if (!w) return;
    if (wn > 0) MultiByteToWideChar(CP_UTF8, 0, utf8, ulen, w, wn);
    w[wn] = 0;
    int need_quote = (wn == 0);
    for (int i = 0; i < wn; i++) {
        if (w[i] == L' ' || w[i] == L'\t' || w[i] == L'"') { need_quote = 1; break; }
    }
    if (!need_quote) {
        k_win_append_wstr(buf, len, cap, w, (size_t)wn);
        free(w);
        return;
    }
    wchar_t q = L'"', bs = L'\\';
    k_win_append_wstr(buf, len, cap, &q, 1);
    int nbs = 0;
    for (int i = 0; i < wn; i++) {
        if (w[i] == L'\\') {
            nbs++;
        } else if (w[i] == L'"') {
            for (int k = 0; k < nbs * 2 + 1; k++) k_win_append_wstr(buf, len, cap, &bs, 1);
            k_win_append_wstr(buf, len, cap, &q, 1);
            nbs = 0;
        } else {
            for (int k = 0; k < nbs; k++) k_win_append_wstr(buf, len, cap, &bs, 1);
            nbs = 0;
            k_win_append_wstr(buf, len, cap, &w[i], 1);
        }
    }
    for (int k = 0; k < nbs * 2; k++) k_win_append_wstr(buf, len, cap, &bs, 1);
    k_win_append_wstr(buf, len, cap, &q, 1);
    free(w);
}

static int k_win_env_has_key(sl_u8 env, const wchar_t *entry, size_t key_len) {
    int64_t off = 0;
    while (off < env.len) {
        int64_t end = off;
        while (end < env.len && env.data[end] != 0) end++;
        int elen = (int)(end - off);
        if (elen > 0) {
            int wn = MultiByteToWideChar(CP_UTF8, 0, (const char *)(env.data + off), elen, NULL, 0);
            if (wn > (int)key_len) {
                wchar_t *w = (wchar_t *)malloc(((size_t)wn + 1) * sizeof(wchar_t));
                if (w) {
                    MultiByteToWideChar(CP_UTF8, 0, (const char *)(env.data + off), elen, w, wn);
                    int match = (w[key_len] == L'=' && _wcsnicmp(w, entry, key_len) == 0);
                    free(w);
                    if (match) return 1;
                }
            }
        }
        off = end + 1;
    }
    return 0;
}

static wchar_t *k_win_build_env_block(sl_u8 env, uint8_t inherit_env) {
    if (inherit_env && env.len <= 0) return NULL;
    wchar_t *blk = NULL;
    size_t len = 0, cap = 0;
    if (inherit_env) {
        LPWCH cur = GetEnvironmentStringsW();
        if (cur) {
            const wchar_t *p = cur;
            while (*p) {
                size_t el = wcslen(p);
                const wchar_t *eq = wcschr(p, L'=');
                size_t kl = (eq && eq > p) ? (size_t)(eq - p) : 0;
                if (!kl || !k_win_env_has_key(env, p, kl))
                    k_win_append_wstr(&blk, &len, &cap, p, el + 1);
                p += el + 1;
            }
            FreeEnvironmentStringsW(cur);
        }
    }
    int64_t off = 0;
    while (off < env.len) {
        int64_t end = off;
        while (end < env.len && env.data[end] != 0) end++;
        int elen = (int)(end - off);
        if (elen > 0) {
            int wn = MultiByteToWideChar(CP_UTF8, 0, (const char *)(env.data + off), elen, NULL, 0);
            if (wn > 0) {
                wchar_t *w = (wchar_t *)malloc(((size_t)wn + 1) * sizeof(wchar_t));
                if (w) {
                    MultiByteToWideChar(CP_UTF8, 0, (const char *)(env.data + off), elen, w, wn);
                    w[wn] = 0;
                    k_win_append_wstr(&blk, &len, &cap, w, (size_t)wn + 1);
                    free(w);
                }
            }
        }
        off = end + 1;
    }
    wchar_t nul = 0;
    if (len == 0) k_win_append_wstr(&blk, &len, &cap, &nul, 1);
    k_win_append_wstr(&blk, &len, &cap, &nul, 1);
    return blk;
}

K_API int64_t k_os_proc_spawn_ex(sl_u8 argv, sl_u8 cwd, sl_u8 env, uint8_t inherit_env,
                                 sl_u8 stdin_data, uint8_t pipe_out, uint8_t pipe_err) {
    if (argv.len <= 0) return -1;
    wchar_t *cmdline = NULL;
    size_t clen = 0, ccap = 0;
    int argc = 0;
    int64_t off = 0;
    while (off < argv.len) {
        int64_t end = off;
        while (end < argv.len && argv.data[end] != 0) end++;
        if (end == off && end + 1 == argv.len) break;
        if (argc > 0) {
            wchar_t sp = L' ';
            k_win_append_wstr(&cmdline, &clen, &ccap, &sp, 1);
        }
        k_win_append_quoted_arg(&cmdline, &clen, &ccap, (const char *)(argv.data + off), (int)(end - off));
        argc++;
        off = end + 1;
    }
    if (!cmdline || argc == 0) { free(cmdline); return -1; }

    k_os_char wcwd[K_OS_PATH_MAX];
    const wchar_t *cwd_ptr = NULL;
    if (cwd.len > 0) {
        if (k_os_native(cwd, wcwd) < 0) { free(cmdline); return -1; }
        cwd_ptr = wcwd;
    }

    SECURITY_ATTRIBUTES sa;
    memset(&sa, 0, sizeof sa);
    sa.nLength = sizeof sa;
    sa.bInheritHandle = TRUE;

    HANDLE out_r = NULL, out_w = NULL, err_r = NULL, err_w = NULL, in_r = NULL;
    if (pipe_out) {
        if (!CreatePipe(&out_r, &out_w, &sa, 65536)) { free(cmdline); return -1; }
        SetHandleInformation(out_r, HANDLE_FLAG_INHERIT, 0);
    }
    if (pipe_err) {
        if (k_rt_fi("rt.os.proc_err_pipe") || !CreatePipe(&err_r, &err_w, &sa, 65536)) {
            if (out_r) CloseHandle(out_r);
            if (out_w) CloseHandle(out_w);
            free(cmdline);
            return -1;
        }
        SetHandleInformation(err_r, HANDLE_FLAG_INHERIT, 0);
    }
    if (stdin_data.len > 0) {
        wchar_t tdir[MAX_PATH], tfile[MAX_PATH];
        if (GetTempPathW(MAX_PATH, tdir) && GetTempFileNameW(tdir, L"ksi", 0, tfile)) {
            in_r = CreateFileW(tfile, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                               &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, NULL);
            if (in_r == INVALID_HANDLE_VALUE) { in_r = NULL; DeleteFileW(tfile); }
            else {
                const uint8_t *src = stdin_data.data;
                size_t left = (size_t)stdin_data.len;
                while (left > 0) {
                    DWORD chunk = left > 65536 ? 65536 : (DWORD)left, put = 0;
                    if (!WriteFile(in_r, src, chunk, &put, NULL) || put == 0) break;
                    src += put;
                    left -= put;
                }
                SetFilePointer(in_r, 0, NULL, FILE_BEGIN);
            }
        }
    }

    wchar_t *env_blk = k_win_build_env_block(env, inherit_env);
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    memset(&si, 0, sizeof si);
    memset(&pi, 0, sizeof pi);
    si.cb = sizeof si;
    if (pipe_out || pipe_err || in_r) {
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdInput = in_r ? in_r : GetStdHandle(STD_INPUT_HANDLE);
        si.hStdOutput = out_w ? out_w : GetStdHandle(STD_OUTPUT_HANDLE);
        si.hStdError = err_w ? err_w : GetStdHandle(STD_ERROR_HANDLE);
    }

    DWORD flags = CREATE_UNICODE_ENVIRONMENT;
#ifdef __TINYC__
    UINT prev_em = SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
#else
    DWORD prev_em = 0;
    SetThreadErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX, &prev_em);
#endif
    BOOL ok = CreateProcessW(NULL, cmdline, NULL, NULL, TRUE, flags, env_blk, cwd_ptr, &si, &pi);
    DWORD create_err = ok ? 0 : GetLastError();
#ifdef __TINYC__
    SetErrorMode(prev_em);
#else
    SetThreadErrorMode(prev_em, NULL);
#endif
    if (!ok) SetLastError(create_err);
    free(cmdline);
    free(env_blk);
    if (out_w) CloseHandle(out_w);
    if (err_w) CloseHandle(err_w);
    if (in_r) CloseHandle(in_r);
    if (!ok) {
        if (out_r) CloseHandle(out_r);
        if (err_r) CloseHandle(err_r);
        return -1;
    }
    CloseHandle(pi.hThread);

    k_win_spin_lock(&g_win_procs_lock);
    int slot = -1;
    uint32_t gen = 0;
    if (!k_rt_fi("rt.os.proc_alloc_oom")) {
        for (int i = 0; i < 256; i++) {
            if (!g_win_procs[i].used) {
                gen = ++g_win_proc_gen;
                if (!gen) gen = ++g_win_proc_gen;
                g_win_procs[i].used = 1;
                g_win_procs[i].gen = gen;
                g_win_procs[i].refs = 0;
                g_win_procs[i].closing = 0;
                g_win_procs[i].h_proc = pi.hProcess;
                g_win_procs[i].h_out = out_r;
                g_win_procs[i].h_err = err_r;
                g_win_procs[i].done = 0;
                g_win_procs[i].status = -1;
                slot = i;
                break;
            }
        }
    }
    k_win_spin_unlock(&g_win_procs_lock);
    if (slot < 0) {
        TerminateProcess(pi.hProcess, 1);
        CloseHandle(pi.hProcess);
        if (out_r) CloseHandle(out_r);
        if (err_r) CloseHandle(err_r);
        return -1;
    }
    return ((int64_t)gen << 8) | (int64_t)(slot + 1);
}

static void k_win_proc_try_reap(k_win_proc_ex *p) {
    if (!p || p->done) return;
    if (WaitForSingleObject(p->h_proc, 0) == WAIT_OBJECT_0) {
        DWORD code = 0;
        if (GetExitCodeProcess(p->h_proc, &code)) p->status = (int32_t)code;
        p->done = 1;
    }
}

K_API int64_t k_os_proc_spawn_ex_flags(sl_u8 argv, sl_u8 cwd, sl_u8 env, sl_u8 stdin_data, int64_t flags) {
    return k_os_proc_spawn_ex(argv, cwd, env, (uint8_t)(flags & 1), stdin_data,
                              (uint8_t)((flags >> 1) & 1), (uint8_t)((flags >> 2) & 1));
}

static int k_win_proc_peek_locked(HANDLE *hp) {
    k_win_spin_lock(&g_win_procs_lock);
    HANDLE h = *hp;
    int rdy = 0;
    if (h) {
        DWORD avail = 0;
        if (!PeekNamedPipe(h, NULL, 0, NULL, &avail, NULL) || avail > 0) rdy = 1;
    }
    k_win_spin_unlock(&g_win_procs_lock);
    return rdy;
}

K_API int32_t k_os_proc_poll(int64_t id, int32_t timeout_ms) {
    k_win_proc_ex *p = k_win_proc_ref(id);
    if (!p) return -1;
    int32_t mask = 0;
    if (k_win_proc_peek_locked(&p->h_out)) mask |= 1;
    if (k_win_proc_peek_locked(&p->h_err)) mask |= 2;
    k_win_proc_try_reap(p);
    if (mask == 0 && !p->done && timeout_ms > 0) {
        DWORD wt = timeout_ms > 50 ? 50 : (DWORD)timeout_ms;
        WaitForSingleObject(p->h_proc, wt);
        k_win_proc_try_reap(p);
        if (k_win_proc_peek_locked(&p->h_out)) mask |= 1;
        if (k_win_proc_peek_locked(&p->h_err)) mask |= 2;
    }
    if (p->done) mask |= 4;
    k_win_proc_unref(p);
    return mask;
}

static int64_t k_win_proc_read_pipe(HANDLE *hp, k_rref out, int64_t max) {
    if (max <= 0) return 0;
    uint8_t buf[65536];
    DWORD got = 0;
    k_win_spin_lock(&g_win_procs_lock);
    HANDLE h = *hp;
    if (!h) { k_win_spin_unlock(&g_win_procs_lock); return 0; }
    DWORD avail = 0;
    if (!PeekNamedPipe(h, NULL, 0, NULL, &avail, NULL)) {
        CloseHandle(h);
        *hp = NULL;
        k_win_spin_unlock(&g_win_procs_lock);
        return 0;
    }
    if (avail == 0) { k_win_spin_unlock(&g_win_procs_lock); return -2; }
    DWORD want = (DWORD)(max < (int64_t)sizeof(buf) ? max : (int64_t)sizeof(buf));
    if (want > avail) want = avail;
    if (k_rt_fi("rt.os.win_pipe_read_fail") || !ReadFile(h, buf, want, &got, NULL)) {
        CloseHandle(h);
        *hp = NULL;
        k_win_spin_unlock(&g_win_procs_lock);
        return 0;
    }
    k_win_spin_unlock(&g_win_procs_lock);
    if (got > 0) k_bld_append(out, buf, (int64_t)got);
    return (int64_t)got;
}

K_API int64_t k_os_proc_read_out(int64_t id, k_rref out, int64_t max) {
    k_win_proc_ex *p = k_win_proc_ref(id);
    if (!p) return -1;
    int64_t r = k_win_proc_read_pipe(&p->h_out, out, max);
    k_win_proc_unref(p);
    return r;
}
K_API int64_t k_os_proc_read_err(int64_t id, k_rref out, int64_t max) {
    k_win_proc_ex *p = k_win_proc_ref(id);
    if (!p) return -1;
    int64_t r = k_win_proc_read_pipe(&p->h_err, out, max);
    k_win_proc_unref(p);
    return r;
}
K_API int32_t k_os_proc_wait(int64_t id) {
    k_win_proc_ex *p = k_win_proc_ref(id);
    if (!p) return -1;
    if (!p->done) {
        WaitForSingleObject(p->h_proc, INFINITE);
        DWORD code = 0;
        if (GetExitCodeProcess(p->h_proc, &code)) p->status = (int32_t)code;
        p->done = 1;
    }
    int32_t st = p->status;
    k_win_proc_unref(p);
    return st;
}
K_API uint8_t k_os_proc_kill(int64_t id, int32_t sig) {
    (void)sig;
    k_win_proc_ex *p = k_win_proc_ref(id);
    if (!p) return 0;
    uint8_t ok = (!p->done && TerminateProcess(p->h_proc, 137)) ? 1 : 0;
    k_win_proc_unref(p);
    return ok;
}
K_API void k_os_proc_close(int64_t id) {
    k_win_spin_lock(&g_win_procs_lock);
    k_win_proc_ex *p = k_win_proc_find_locked(id);
    if (!p || p->closing) { k_win_spin_unlock(&g_win_procs_lock); return; }
    p->closing = 1;
    p->refs++;
    k_win_spin_unlock(&g_win_procs_lock);
    k_win_proc_unref(p);
}

/* ---- Windows Networking (Unified Named Pipe + Dynamic Winsock2 TCP) ---- */
typedef uintptr_t k_ws_socket;
typedef struct { uint16_t family; uint16_t port; uint32_t addr; uint8_t zero[8]; } k_ws_sockaddr_in;
typedef struct { int32_t flags; int32_t family; int32_t socktype; int32_t protocol; size_t addrlen; char *canonname; void *addr; void *next; } k_ws_addrinfo;
typedef struct { unsigned int fd_count; k_ws_socket fd_array[64]; } k_ws_fd_set;
typedef struct { long tv_sec; long tv_usec; } k_ws_timeval;

typedef int (WINAPI *k_ws_startup_fn)(WORD, void *);
typedef k_ws_socket (WINAPI *k_ws_socket_fn)(int, int, int);
typedef int (WINAPI *k_ws_close_fn)(k_ws_socket);
typedef int (WINAPI *k_ws_connect_fn)(k_ws_socket, const void *, int);
typedef int (WINAPI *k_ws_bind_fn)(k_ws_socket, const void *, int);
typedef int (WINAPI *k_ws_listen_fn)(k_ws_socket, int);
typedef k_ws_socket (WINAPI *k_ws_accept_fn)(k_ws_socket, void *, int *);
typedef int (WINAPI *k_ws_recv_fn)(k_ws_socket, char *, int, int);
typedef int (WINAPI *k_ws_send_fn)(k_ws_socket, const char *, int, int);
typedef int (WINAPI *k_ws_recvfrom_fn)(k_ws_socket, char *, int, int, void *, int *);
typedef int (WINAPI *k_ws_sendto_fn)(k_ws_socket, const char *, int, int, const void *, int);
typedef int (WINAPI *k_ws_shutdown_fn)(k_ws_socket, int);
typedef int (WINAPI *k_ws_setsockopt_fn)(k_ws_socket, int, int, const char *, int);
typedef int (WINAPI *k_ws_getsockopt_fn)(k_ws_socket, int, int, char *, int *);
typedef int (WINAPI *k_ws_getsockname_fn)(k_ws_socket, void *, int *);
typedef int (WINAPI *k_ws_getpeername_fn)(k_ws_socket, void *, int *);
typedef int (WINAPI *k_ws_select_fn)(int, k_ws_fd_set *, k_ws_fd_set *, k_ws_fd_set *, const k_ws_timeval *);
typedef int (WINAPI *k_ws_getaddrinfo_fn)(const char *, const char *, const k_ws_addrinfo *, k_ws_addrinfo **);
typedef void (WINAPI *k_ws_freeaddrinfo_fn)(k_ws_addrinfo *);
typedef uint16_t (WINAPI *k_ws_htons_fn)(uint16_t);
typedef uint16_t (WINAPI *k_ws_ntohs_fn)(uint16_t);
typedef uint32_t (WINAPI *k_ws_inet_addr_fn)(const char *);
typedef int (WINAPI *k_ws_ioctlsocket_fn)(k_ws_socket, long, unsigned long *);
typedef int (WINAPI *k_ws_getlasterror_fn)(void);
typedef HANDLE (WINAPI *k_ws_create_event_fn)(void);
typedef BOOL (WINAPI *k_ws_close_event_fn)(HANDLE);
typedef int (WINAPI *k_ws_event_select_fn)(k_ws_socket, HANDLE, long);
typedef int (WINAPI *k_ws_enum_events_fn)(k_ws_socket, HANDLE, void *);

typedef struct {
    long lNetworkEvents;
    int iErrorCode[10];
} k_ws_network_events;

#define K_WSA_FD_READ    0x01L
#define K_WSA_FD_WRITE   0x02L
#define K_WSA_FD_ACCEPT  0x08L
#define K_WSA_FD_CONNECT 0x10L
#define K_WSA_FD_CLOSE   0x20L
#define K_WSA_FIONBIO    ((long)0x8004667EUL)
#define K_WSA_EWOULDBLOCK 10035
#define K_WSA_SOL_SOCKET  0xFFFF
#define K_WSA_SO_ERROR    0x1007

static struct {
    volatile LONG init;
    int ok;
    k_ws_socket_fn socket_fn;
    k_ws_close_fn closesocket_fn;
    k_ws_connect_fn connect_fn;
    k_ws_bind_fn bind_fn;
    k_ws_listen_fn listen_fn;
    k_ws_accept_fn accept_fn;
    k_ws_recv_fn recv_fn;
    k_ws_send_fn send_fn;
    k_ws_recvfrom_fn recvfrom_fn;
    k_ws_sendto_fn sendto_fn;
    k_ws_shutdown_fn shutdown_fn;
    k_ws_setsockopt_fn setsockopt_fn;
    k_ws_getsockopt_fn getsockopt_fn;
    k_ws_getsockname_fn getsockname_fn;
    k_ws_getpeername_fn getpeername_fn;
    k_ws_select_fn select_fn;
    k_ws_getaddrinfo_fn getaddrinfo_fn;
    k_ws_freeaddrinfo_fn freeaddrinfo_fn;
    k_ws_htons_fn htons_fn;
    k_ws_ntohs_fn ntohs_fn;
    k_ws_inet_addr_fn inet_addr_fn;
    k_ws_ioctlsocket_fn ioctlsocket_fn;
    k_ws_getlasterror_fn getlasterror_fn;
    k_ws_create_event_fn wsa_create_event_fn;
    k_ws_close_event_fn wsa_close_event_fn;
    k_ws_event_select_fn wsa_event_select_fn;
    k_ws_enum_events_fn wsa_enum_events_fn;
    const char *(WINAPI *inet_ntop_fn)(int, const void *, char *, size_t);
    int (WINAPI *inet_pton_fn)(int, const char *, void *);
} g_ws;

static int k_ws_ensure_init(void) {
    if (InterlockedCompareExchange(&g_ws.init, 0, 0) == 2) return g_ws.ok;
    if (InterlockedCompareExchange(&g_ws.init, 1, 0) == 0) {
        HMODULE mod = LoadLibraryA("ws2_32.dll");
        if (mod) {
            k_ws_startup_fn startup = (k_ws_startup_fn)(void *)GetProcAddress(mod, "WSAStartup");
            g_ws.socket_fn = (k_ws_socket_fn)(void *)GetProcAddress(mod, "socket");
            g_ws.closesocket_fn = (k_ws_close_fn)(void *)GetProcAddress(mod, "closesocket");
            g_ws.connect_fn = (k_ws_connect_fn)(void *)GetProcAddress(mod, "connect");
            g_ws.bind_fn = (k_ws_bind_fn)(void *)GetProcAddress(mod, "bind");
            g_ws.listen_fn = (k_ws_listen_fn)(void *)GetProcAddress(mod, "listen");
            g_ws.accept_fn = (k_ws_accept_fn)(void *)GetProcAddress(mod, "accept");
            g_ws.recv_fn = (k_ws_recv_fn)(void *)GetProcAddress(mod, "recv");
            g_ws.send_fn = (k_ws_send_fn)(void *)GetProcAddress(mod, "send");
            g_ws.recvfrom_fn = (k_ws_recvfrom_fn)(void *)GetProcAddress(mod, "recvfrom");
            g_ws.sendto_fn = (k_ws_sendto_fn)(void *)GetProcAddress(mod, "sendto");
            g_ws.shutdown_fn = (k_ws_shutdown_fn)(void *)GetProcAddress(mod, "shutdown");
            g_ws.setsockopt_fn = (k_ws_setsockopt_fn)(void *)GetProcAddress(mod, "setsockopt");
            g_ws.getsockopt_fn = (k_ws_getsockopt_fn)(void *)GetProcAddress(mod, "getsockopt");
            g_ws.getsockname_fn = (k_ws_getsockname_fn)(void *)GetProcAddress(mod, "getsockname");
            g_ws.getpeername_fn = (k_ws_getpeername_fn)(void *)GetProcAddress(mod, "getpeername");
            g_ws.select_fn = (k_ws_select_fn)(void *)GetProcAddress(mod, "select");
            g_ws.getaddrinfo_fn = (k_ws_getaddrinfo_fn)(void *)GetProcAddress(mod, "getaddrinfo");
            g_ws.freeaddrinfo_fn = (k_ws_freeaddrinfo_fn)(void *)GetProcAddress(mod, "freeaddrinfo");
            g_ws.htons_fn = (k_ws_htons_fn)(void *)GetProcAddress(mod, "htons");
            g_ws.ntohs_fn = (k_ws_ntohs_fn)(void *)GetProcAddress(mod, "ntohs");
            g_ws.inet_addr_fn = (k_ws_inet_addr_fn)(void *)GetProcAddress(mod, "inet_addr");
            g_ws.ioctlsocket_fn = (k_ws_ioctlsocket_fn)(void *)GetProcAddress(mod, "ioctlsocket");
            g_ws.getlasterror_fn = (k_ws_getlasterror_fn)(void *)GetProcAddress(mod, "WSAGetLastError");
            g_ws.wsa_create_event_fn = (k_ws_create_event_fn)(void *)GetProcAddress(mod, "WSACreateEvent");
            g_ws.wsa_close_event_fn = (k_ws_close_event_fn)(void *)GetProcAddress(mod, "WSACloseEvent");
            g_ws.wsa_event_select_fn = (k_ws_event_select_fn)(void *)GetProcAddress(mod, "WSAEventSelect");
            g_ws.wsa_enum_events_fn = (k_ws_enum_events_fn)(void *)GetProcAddress(mod, "WSAEnumNetworkEvents");
            g_ws.inet_ntop_fn = (const char *(WINAPI *)(int, const void *, char *, size_t))(void *)GetProcAddress(mod, "inet_ntop");
            g_ws.inet_pton_fn = (int (WINAPI *)(int, const char *, void *))(void *)GetProcAddress(mod, "inet_pton");
            uint8_t wsa_data[512];
            if (startup && g_ws.socket_fn && g_ws.closesocket_fn && g_ws.connect_fn &&
                g_ws.bind_fn && g_ws.listen_fn && g_ws.accept_fn && g_ws.recv_fn && g_ws.send_fn &&
                g_ws.select_fn && g_ws.htons_fn && g_ws.ntohs_fn && startup(0x0202, wsa_data) == 0) {
                g_ws.ok = 1;
            }
        }
        InterlockedExchange(&g_ws.init, 2);
    } else {
        while (InterlockedCompareExchange(&g_ws.init, 0, 0) != 2) Sleep(0);
    }
    return g_ws.ok;
}

typedef struct k_win_net_entry {
    int kind; /* 0 = unused, 1 = named pipe, 2 = winsock2 */
    uint32_t gen;
    int refs;
    int closing;
    int32_t read_ms;
    int32_t write_ms;
    HANDLE pipe_h;
    k_ws_socket sock;
} k_win_net_entry;

#define K_WIN_NET_MAX_HANDLES 65536
static k_win_net_entry *g_win_net = NULL;
static int g_win_net_cap = 0;
static uint32_t g_win_net_gen = 0;
static SRWLOCK g_win_net_lock = SRWLOCK_INIT;

static int64_t k_win_net_alloc(int kind, HANDLE pipe_h, k_ws_socket sock) {
    k_win_spin_lock(&g_win_net_lock);
    int slot = -1;
    for (int i = 0; i < g_win_net_cap; i++) {
        if (g_win_net[i].kind == 0) { slot = i; break; }
    }
    if (slot < 0 && g_win_net_cap < K_WIN_NET_MAX_HANDLES) {
        int old_cap = g_win_net_cap;
        int new_cap = old_cap ? old_cap * 2 : 1024;
        if (new_cap > K_WIN_NET_MAX_HANDLES) new_cap = K_WIN_NET_MAX_HANDLES;
        k_win_net_entry *nt = (k_win_net_entry *)realloc(g_win_net, (size_t)new_cap * sizeof(*nt));
        if (nt) {
            memset(nt + old_cap, 0, (size_t)(new_cap - old_cap) * sizeof(*nt));
            g_win_net = nt;
            g_win_net_cap = new_cap;
            slot = old_cap;
        }
    }
    int64_t res = -1;
    if (slot >= 0) {
        uint32_t gen = ++g_win_net_gen;
        if (!gen) gen = ++g_win_net_gen;
        g_win_net[slot].kind = kind;
        g_win_net[slot].gen = gen;
        g_win_net[slot].refs = 0;
        g_win_net[slot].closing = 0;
        g_win_net[slot].read_ms = -1;
        g_win_net[slot].write_ms = -1;
        g_win_net[slot].pipe_h = pipe_h;
        g_win_net[slot].sock = sock;
        if (kind == 2 && g_ws.ioctlsocket_fn) {
            unsigned long nb = 1;
            g_ws.ioctlsocket_fn(sock, 0x8004667Eu, &nb);
        }
        res = ((int64_t)gen << 17) | (int64_t)(slot + 1);
    }
    k_win_spin_unlock(&g_win_net_lock);
    return res;
}

static int k_win_net_lookup(int64_t handle, k_win_net_entry *out) {
    int slot = (int)((handle & 0x1FFFF) - 1);
    uint32_t gen = (uint32_t)((uint64_t)handle >> 17);
    int ok = 0;
    if (handle > 0 && slot >= 0 && gen) {
        k_win_spin_lock(&g_win_net_lock);
        if (slot < g_win_net_cap && g_win_net[slot].kind != 0 &&
            g_win_net[slot].gen == gen && !g_win_net[slot].closing) {
            g_win_net[slot].refs++;
            *out = g_win_net[slot];
            ok = 1;
        }
        k_win_spin_unlock(&g_win_net_lock);
    }
    return ok;
}

static void k_win_net_release(int64_t handle) {
    int slot = (int)((handle & 0x1FFFF) - 1);
    uint32_t gen = (uint32_t)((uint64_t)handle >> 17);
    k_win_net_entry old = {0};
    k_win_spin_lock(&g_win_net_lock);
    if (slot >= 0 && slot < g_win_net_cap && g_win_net[slot].gen == gen && g_win_net[slot].refs > 0) {
        if (--g_win_net[slot].refs == 0 && g_win_net[slot].closing) {
            old = g_win_net[slot];
            memset(&g_win_net[slot], 0, sizeof old);
        }
    }
    k_win_spin_unlock(&g_win_net_lock);
    if (old.kind == 1 && old.pipe_h) CloseHandle(old.pipe_h); else if (old.kind == 2 && g_ws.closesocket_fn) g_ws.closesocket_fn(old.sock);
}

typedef union { uint64_t align; uint8_t bytes[128]; } k_ws_sockaddr_buf;
typedef struct { uint16_t family; uint16_t port; uint32_t flowinfo; uint8_t addr[16]; uint32_t scope_id; } k_ws_sockaddr_in6;

static int k_win_copy_cstr(sl_u8 s, char *buf, size_t cap, int allow_empty) {
    if (s.len < 0 || (size_t)s.len >= cap) return 0;
    if (s.len == 0) {
        if (!allow_empty) return 0;
        buf[0] = 0;
        return 1;
    }
    if (!s.data || memchr(s.data, 0, (size_t)s.len) != NULL) return 0;
    memcpy(buf, s.data, (size_t)s.len);
    buf[s.len] = 0;
    return 1;
}

static uint8_t k_win_net_format_sa(const k_ws_sockaddr_buf *sa, k_rref host_out, int32_t *port_out) {
    uint16_t fam = 0;
    memcpy(&fam, sa->bytes, 2);
    if (fam == 2) {
        const k_ws_sockaddr_in *a4 = (const k_ws_sockaddr_in *)sa->bytes;
        char ipbuf[32];
        const uint8_t *b = (const uint8_t *)&a4->addr;
        int n = snprintf(ipbuf, sizeof ipbuf, "%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
        k_bld_append(host_out, ipbuf, (int64_t)n);
        if (port_out) *port_out = (int32_t)g_ws.ntohs_fn(a4->port);
        return 1;
    }
    if (fam == 23 /* AF_INET6 */) {
        const k_ws_sockaddr_in6 *a6 = (const k_ws_sockaddr_in6 *)sa->bytes;
        char ip6[64];
        if (g_ws.inet_ntop_fn && g_ws.inet_ntop_fn(23, a6->addr, ip6, sizeof ip6)) {
            k_bld_append(host_out, ip6, (int64_t)strlen(ip6));
        } else {
            k_bld_append(host_out, "::", 2);
        }
        if (port_out) *port_out = (int32_t)g_ws.ntohs_fn(a6->port);
        return 1;
    }
    return 0;
}

K_API int64_t k_net_connect_unix(sl_u8 path) { (void)path; return -1; }
K_API int64_t k_net_connect_pipe(sl_u8 path, int32_t timeout_ms) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return -1;
    DWORD wt = timeout_ms > 0 ? (DWORD)timeout_ms : 5000;
    WaitNamedPipeW(p, wt);
    HANDLE h = CreateFileW(p, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return -1;
    int64_t id = k_win_net_alloc(1, h, (k_ws_socket)~(uintptr_t)0);
    if (id < 0) CloseHandle(h);
    return id;
}

K_API int64_t k_net_connect_tcp(sl_u8 host, int32_t port, int32_t timeout_ms) {
    char hbuf[256], pbuf[16];
    if (!k_ws_ensure_init() || port <= 0 || port > 65535 || !k_win_copy_cstr(host, hbuf, sizeof hbuf, 0)) return -1;
    snprintf(pbuf, sizeof pbuf, "%d", (int)port);
    k_ws_socket s = (k_ws_socket)~(uintptr_t)0;
    if (g_ws.getaddrinfo_fn && g_ws.freeaddrinfo_fn) {
        k_ws_addrinfo hints;
        memset(&hints, 0, sizeof hints);
        hints.family = 0; /* AF_UNSPEC (IPv4 + IPv6) */
        hints.socktype = 1; /* SOCK_STREAM */
        k_ws_addrinfo *res = NULL;
        if (g_ws.getaddrinfo_fn(hbuf, pbuf, &hints, &res) == 0 && res) {
            for (k_ws_addrinfo *it = res; it; it = (k_ws_addrinfo *)it->next) {
                k_ws_socket cand = g_ws.socket_fn(it->family, it->socktype, it->protocol);
                if (cand == (k_ws_socket)~(uintptr_t)0) continue;
                int connected = 0;
                if (timeout_ms > 0 && g_ws.ioctlsocket_fn && g_ws.getlasterror_fn && g_ws.getsockopt_fn) {
                    unsigned long nb = 1;
                    g_ws.ioctlsocket_fn(cand, K_WSA_FIONBIO, &nb);
                    int r = k_rt_fi("rt.os.win_connect_imm") ? 0 : g_ws.connect_fn(cand, it->addr, (int)it->addrlen);
                    if (r == 0) {
                        connected = 1;
                    } else {
                        int e = g_ws.getlasterror_fn();
                        if (e == K_WSA_EWOULDBLOCK || e == 10036 /* WSAEINPROGRESS */) {
                            k_ws_fd_set wfds, efds;
                            wfds.fd_count = 1; wfds.fd_array[0] = cand;
                            efds.fd_count = 1; efds.fd_array[0] = cand;
                            k_ws_timeval tv;
                            tv.tv_sec = timeout_ms / 1000;
                            tv.tv_usec = (timeout_ms % 1000) * 1000;
                            int sr = g_ws.select_fn(0, NULL, &wfds, &efds, &tv);
                            if (sr > 0) {
                                int soerr = 0, slen = (int)sizeof soerr;
                                if (g_ws.getsockopt_fn(cand, 0xFFFF, K_WSA_SO_ERROR, (char *)&soerr, &slen) == 0 && soerr == 0)
                                    connected = 1;
                            }
                        }
                    }
                    nb = 0;
                    g_ws.ioctlsocket_fn(cand, K_WSA_FIONBIO, &nb);
                } else if (g_ws.connect_fn(cand, it->addr, (int)it->addrlen) == 0) {
                    connected = 1;
                }
                if (connected) { s = cand; break; }
                {
                    DWORD saved = GetLastError();
                    g_ws.closesocket_fn(cand);
                    SetLastError(saved);
                }
            }
            g_ws.freeaddrinfo_fn(res);
        }
    }
    if (s == (k_ws_socket)~(uintptr_t)0) return -1;
    if (g_ws.setsockopt_fn) {
        int one = 1;
        g_ws.setsockopt_fn(s, 6 /*IPPROTO_TCP*/, 1 /*TCP_NODELAY*/, (const char *)&one, (int)sizeof one);
    }
    int64_t id = k_win_net_alloc(2, NULL, s);
    if (id < 0) g_ws.closesocket_fn(s);
    return id;
}

K_API int64_t k_net_listen_tcp(sl_u8 host, int32_t port) {
    if (!k_ws_ensure_init() || port < 0 || port > 65535) return -1;
    char hbuf[256], pbuf[16];
    if (!k_win_copy_cstr(host, hbuf, sizeof hbuf, 1)) return -1;
    if (!hbuf[0]) strcpy(hbuf, "0.0.0.0");
    snprintf(pbuf, sizeof pbuf, "%d", (int)port);
    k_ws_socket s = (k_ws_socket)~(uintptr_t)0;
    if (g_ws.getaddrinfo_fn && g_ws.freeaddrinfo_fn) {
        k_ws_addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof hints);
        hints.flags = 1; /* AI_PASSIVE */
        hints.family = 0; /* AF_UNSPEC (IPv4 + IPv6) */
        hints.socktype = 1; /* SOCK_STREAM */
        if (g_ws.getaddrinfo_fn(hbuf, pbuf, &hints, &res) == 0 && res) {
            for (k_ws_addrinfo *it = res; it; it = (k_ws_addrinfo *)it->next) {
                k_ws_socket cand = g_ws.socket_fn(it->family, it->socktype, it->protocol);
                if (cand == (k_ws_socket)~(uintptr_t)0) continue;
                int one = 1;
                if (g_ws.setsockopt_fn) g_ws.setsockopt_fn(cand, 0xFFFF, 0x0004, (const char *)&one, (int)sizeof one);
                if (g_ws.bind_fn(cand, it->addr, (int)it->addrlen) == 0 && g_ws.listen_fn(cand, 128) == 0) {
                    s = cand;
                    break;
                }
                g_ws.closesocket_fn(cand);
            }
            g_ws.freeaddrinfo_fn(res);
        }
    }
    if (s == (k_ws_socket)~(uintptr_t)0) return -1;
    int64_t id = k_win_net_alloc(2, NULL, s);
    if (id < 0) g_ws.closesocket_fn(s);
    return id;
}

K_API int32_t k_net_local_port(int64_t handle) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return -1;
    int32_t res = -1;
    if (e.kind == 2 && g_ws.getsockname_fn) {
        k_ws_sockaddr_buf sa;
        int alen = (int)sizeof sa;
        memset(&sa, 0, sizeof sa);
        if (g_ws.getsockname_fn(e.sock, &sa, &alen) == 0) {
            uint16_t fam = 0;
            memcpy(&fam, sa.bytes, 2);
            if (k_rt_fi("rt.os.win_bad_fam")) fam = 0;
            if (fam == 2) res = (int32_t)g_ws.ntohs_fn(((const k_ws_sockaddr_in *)sa.bytes)->port);
            else if (fam == 23) res = (int32_t)g_ws.ntohs_fn(((const k_ws_sockaddr_in6 *)sa.bytes)->port);
        }
    }
    k_win_net_release(handle);
    return res;
}

K_API uint8_t k_net_local_addr(int64_t handle, k_rref host_out, int32_t *port_out) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return 0;
    uint8_t ok = 0;
    if (e.kind == 2 && g_ws.getsockname_fn) {
        k_ws_sockaddr_buf sa;
        int alen = (int)sizeof sa;
        memset(&sa, 0, sizeof sa);
        if (g_ws.getsockname_fn(e.sock, &sa, &alen) == 0) ok = k_win_net_format_sa(&sa, host_out, port_out);
    }
    k_win_net_release(handle);
    return ok;
}

K_API uint8_t k_net_peer_addr(int64_t handle, k_rref host_out, int32_t *port_out) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return 0;
    uint8_t ok = 0;
    if (e.kind == 2 && g_ws.getpeername_fn) {
        k_ws_sockaddr_buf sa;
        int alen = (int)sizeof sa;
        memset(&sa, 0, sizeof sa);
        if (g_ws.getpeername_fn(e.sock, &sa, &alen) == 0) ok = k_win_net_format_sa(&sa, host_out, port_out);
    }
    k_win_net_release(handle);
    return ok;
}

K_API uint8_t k_net_set_nodelay(int64_t handle, uint8_t on) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return 0;
    uint8_t ok = 0;
    if (e.kind == 2 && g_ws.setsockopt_fn) {
        int v = on ? 1 : 0;
        ok = g_ws.setsockopt_fn(e.sock, 6 /*IPPROTO_TCP*/, 1 /*TCP_NODELAY*/,
                                (const char *)&v, (int)sizeof v) == 0 ? 1 : 0;
    }
    k_win_net_release(handle);
    return ok;
}

K_API uint8_t k_net_set_reuseport(int64_t handle, uint8_t on) {
    (void)handle; (void)on;
    return 0; /* Windows has no SO_REUSEPORT */
}

K_API int64_t k_net_bind_udp(sl_u8 host, int32_t port) {
    if (!k_ws_ensure_init() || port < 0 || port > 65535) return -1;
    char hbuf[256], pbuf[16];
    if (!k_win_copy_cstr(host, hbuf, sizeof hbuf, 1)) return -1;
    if (!hbuf[0]) strcpy(hbuf, "0.0.0.0");
    snprintf(pbuf, sizeof pbuf, "%d", (int)port);
    k_ws_socket s = (k_ws_socket)~(uintptr_t)0;
    if (g_ws.getaddrinfo_fn && g_ws.freeaddrinfo_fn) {
        k_ws_addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof hints);
        hints.flags = 1; /* AI_PASSIVE */
        hints.family = 0; /* AF_UNSPEC (IPv4 + IPv6) */
        hints.socktype = 2; /* SOCK_DGRAM */
        if (g_ws.getaddrinfo_fn(hbuf, pbuf, &hints, &res) == 0 && res) {
            for (k_ws_addrinfo *it = res; it; it = (k_ws_addrinfo *)it->next) {
                k_ws_socket cand = g_ws.socket_fn(it->family, it->socktype, it->protocol);
                if (cand == (k_ws_socket)~(uintptr_t)0) continue;
                int one = 1;
                if (g_ws.setsockopt_fn) g_ws.setsockopt_fn(cand, 0xFFFF, 0x0004, (const char *)&one, (int)sizeof one);
                if (g_ws.bind_fn(cand, it->addr, (int)it->addrlen) == 0) { s = cand; break; }
                g_ws.closesocket_fn(cand);
            }
            g_ws.freeaddrinfo_fn(res);
        }
    }
    if (s == (k_ws_socket)~(uintptr_t)0) return -1;
    int64_t id = k_win_net_alloc(2, NULL, s);
    if (id < 0) g_ws.closesocket_fn(s);
    return id;
}

static int k_win_wait_fd(k_ws_socket s, int writable, int32_t timeout_ms) {
    if (!g_ws.select_fn) return 1;
    k_ws_fd_set fds;
    fds.fd_count = 1;
    fds.fd_array[0] = s;
    k_ws_timeval tv;
    tv.tv_sec = timeout_ms > 0 ? timeout_ms / 1000 : 0;
    tv.tv_usec = timeout_ms > 0 ? (timeout_ms % 1000) * 1000 : 0;
    return g_ws.select_fn(0, writable ? NULL : &fds, writable ? &fds : NULL, NULL,
                          timeout_ms >= 0 ? &tv : NULL);
}

static int64_t k_win_net_recvfrom_impl(k_ws_socket s, k_rref out, int64_t max,
                                       k_rref peer_host, int32_t *peer_port) {
    if (!g_ws.recvfrom_fn || max < 0) return -1;
    if (max > 65536) max = 65536;
    uint8_t buf[65536];
    k_ws_sockaddr_buf from;
    int flen = (int)sizeof from;
    memset(&from, 0, sizeof from);
    int n = g_ws.recvfrom_fn(s, (char *)buf, (int)max, 0, &from, &flen);
    int err = (n < 0 && g_ws.getlasterror_fn) ? g_ws.getlasterror_fn() : 0;
    if (n >= 0) {
        if (n > 0) k_bld_append(out, buf, (int64_t)n);
        k_win_net_format_sa(&from, peer_host, peer_port);
        return (int64_t)n;
    }
    return err == K_WSA_EWOULDBLOCK ? -2 : -1;
}

K_API int64_t k_net_recvfrom(int64_t handle, k_rref out, int64_t max,
                             k_rref peer_host, int32_t *peer_port, int32_t timeout_ms) {
    k_win_net_entry e;
    if (max < 0 || !k_win_net_lookup(handle, &e)) return -1;
    int64_t res = -1;
    if (e.kind == 2) {
        int r = k_win_wait_fd(e.sock, 0, timeout_ms);
        res = (r > 0) ? k_win_net_recvfrom_impl(e.sock, out, max, peer_host, peer_port)
                      : (r == 0 ? -2 : -1);
    }
    k_win_net_release(handle);
    return res;
}

K_API int64_t k_net_recvfrom_some(int64_t handle, k_rref out, int64_t max,
                                  k_rref peer_host, int32_t *peer_port) {
    k_win_net_entry e;
    if (max < 0 || !k_win_net_lookup(handle, &e)) return -1;
    int64_t res = (e.kind == 2) ? k_win_net_recvfrom_impl(e.sock, out, max, peer_host, peer_port) : -1;
    k_win_net_release(handle);
    return res;
}

static int64_t k_win_net_sendto_impl(k_ws_socket s, sl_u8 data, sl_u8 host, int32_t port) {
    char hbuf[256], pbuf[16];
    if (!g_ws.sendto_fn || port < 0 || port > 65535 || data.len < 0 || data.len > 0x7fffffffLL ||
        !k_win_copy_cstr(host, hbuf, sizeof hbuf, 0)) return -1;
    snprintf(pbuf, sizeof pbuf, "%d", (int)port);
    k_ws_sockaddr_buf dst;
    int dst_len = 0;
    memset(&dst, 0, sizeof dst);
    uint32_t ip = g_ws.inet_addr_fn ? g_ws.inet_addr_fn(hbuf) : 0xFFFFFFFFu;
    if (ip != 0xFFFFFFFFu) {
        k_ws_sockaddr_in *d4 = (k_ws_sockaddr_in *)dst.bytes;
        d4->family = 2;
        d4->port = g_ws.htons_fn((uint16_t)port);
        d4->addr = ip;
        dst_len = (int)sizeof(*d4);
    } else if (g_ws.getaddrinfo_fn && g_ws.freeaddrinfo_fn) {
        k_ws_addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof hints);
        hints.family = 0; /* AF_UNSPEC */
        hints.socktype = 2; /* SOCK_DGRAM */
        if (g_ws.getaddrinfo_fn(hbuf, pbuf, &hints, &res) != 0 || !res || res->addrlen > sizeof dst) {
            if (res) g_ws.freeaddrinfo_fn(res);
            return -1;
        }
        memcpy(&dst, res->addr, res->addrlen);
        dst_len = (int)res->addrlen;
        g_ws.freeaddrinfo_fn(res);
    } else {
        return -1;
    }
    if (k_rt_fi("rt.os.win_sendto_wouldblock")) return -2;
    const char dummy = 0;
    const char *src = data.len > 0 ? (const char *)data.data : &dummy;
    int w = g_ws.sendto_fn(s, src, (int)data.len, 0, &dst, dst_len);
    int err = (w < 0 && g_ws.getlasterror_fn) ? g_ws.getlasterror_fn() : 0;
    if (w >= 0) return (int64_t)w;
    return err == K_WSA_EWOULDBLOCK ? -2 : -1;
}

K_API int64_t k_net_sendto(int64_t handle, sl_u8 data, sl_u8 host, int32_t port) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return -1;
    int64_t res = -1;
    if (e.kind == 2) {
        for (;;) {
            res = k_win_net_sendto_impl(e.sock, data, host, port);
            if (res != -2) break;
            if (k_win_wait_fd(e.sock, 1, e.write_ms) <= 0) { res = -1; break; }
        }
    }
    k_win_net_release(handle);
    return res;
}

K_API int64_t k_net_sendto_some(int64_t handle, sl_u8 data, sl_u8 host, int32_t port) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return -1;
    int64_t res = (e.kind == 2) ? k_win_net_sendto_impl(e.sock, data, host, port) : -1;
    k_win_net_release(handle);
    return res;
}

K_API int64_t k_net_accept(int64_t listener, int32_t timeout_ms) {
    k_win_net_entry e;
    if (!k_win_net_lookup(listener, &e)) return -1;
    int64_t res = -1;
    if (e.kind == 2) {
        int64_t deadline_ns = timeout_ms > 0 ? k_os_deadline_ns(timeout_ms) : 0;
        for (;;) {
            int32_t wait_ms = timeout_ms;
            if (timeout_ms > 0) {
                int64_t left_ns = deadline_ns - k_os_clock_ns();
                if (left_ns <= 0) { res = 0; break; }
                int64_t left_ms = (left_ns + 999999LL) / 1000000LL;
                wait_ms = left_ms > 2147483647LL ? 2147483647 : (int32_t)left_ms;
            }
            int r = k_win_wait_fd(e.sock, 0, wait_ms);
            if (r <= 0) {
                res = (r == 0) ? 0 : -1;
                break;
            }
            int fi_wb = k_rt_fi("rt.os.win_accept_wouldblock");
            int fi_er = !fi_wb && k_rt_fi("rt.os.win_accept_err");
            k_ws_socket cs = (fi_wb || fi_er) ? (k_ws_socket)~(uintptr_t)0 : g_ws.accept_fn(e.sock, NULL, NULL);
            if (cs != (k_ws_socket)~(uintptr_t)0) {
                if (g_ws.setsockopt_fn) {
                    int one = 1;
                    g_ws.setsockopt_fn(cs, 6 /*IPPROTO_TCP*/, 1 /*TCP_NODELAY*/, (const char *)&one, (int)sizeof one);
                }
                res = k_win_net_alloc(2, NULL, cs);
                if (res < 0) g_ws.closesocket_fn(cs);
                break;
            }
            int werr = fi_wb ? K_WSA_EWOULDBLOCK : (fi_er || !g_ws.getlasterror_fn) ? -1 : g_ws.getlasterror_fn();
            if (werr != K_WSA_EWOULDBLOCK) {
                res = -1;
                break;
            }
            if (timeout_ms == 0) { res = 0; break; }
        }
    }
    k_win_net_release(listener);
    return res;
}

K_API int64_t k_net_read(int64_t handle, k_rref out, int64_t max) {
    k_win_net_entry e;
    if (max < 0 || !k_win_net_lookup(handle, &e)) return -1;
    int64_t res = 0;
    if (max > 0) {
        if (max > 65536) max = 65536;
        uint8_t buf[65536];
        if (e.kind == 1) {
            DWORD got = 0;
            if (!ReadFile(e.pipe_h, buf, (DWORD)max, &got, NULL)) {
                DWORD err = GetLastError();
                res = (err == ERROR_BROKEN_PIPE || err == ERROR_HANDLE_EOF) ? 0 : -1;
            } else {
                if (got > 0) k_bld_append(out, buf, (int64_t)got);
                res = (int64_t)got;
            }
        } else {
            for (;;) {
                int n = g_ws.recv_fn(e.sock, (char *)buf, (int)max, 0);
                if (n > 0) { k_bld_append(out, buf, (int64_t)n); res = (int64_t)n; break; }
                if (n == 0 || !g_ws.getlasterror_fn || g_ws.getlasterror_fn() != K_WSA_EWOULDBLOCK ||
                    k_win_wait_fd(e.sock, 0, e.read_ms) <= 0) { res = (n == 0) ? 0 : -1; break; }
            }
        }
    }
    k_win_net_release(handle);
    return res;
}
K_API int64_t k_net_read_some(int64_t handle, k_rref out, int64_t max) {
    k_win_net_entry e;
    if (max < 0 || !k_win_net_lookup(handle, &e)) return -1;
    if (max == 0) { k_win_net_release(handle); return 0; }
    if (e.kind != 2) {
        k_win_net_release(handle);
        return k_net_read(handle, out, max);
    }
    if (max > 65536) max = 65536;
    uint8_t buf[65536];
    int n = g_ws.recv_fn(e.sock, (char *)buf, (int)max, 0);
    int err = (n < 0 && g_ws.getlasterror_fn) ? g_ws.getlasterror_fn() : 0;
    int64_t res;
    if (n > 0) { k_bld_append(out, buf, (int64_t)n); res = (int64_t)n; }
    else if (n == 0) res = 0;
    else res = (err == K_WSA_EWOULDBLOCK) ? -2 : -1;
    k_win_net_release(handle);
    return res;
}

K_API int64_t k_net_write(int64_t handle, sl_u8 data) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return -1;
    int64_t off = 0;
    if (e.kind == 1) {
        while (off < data.len) {
            int64_t rem = data.len - off;
            DWORD chunk = rem > 0x7fffffffLL ? 0x7fffffffU : (DWORD)rem;
            DWORD put = 0;
            if (!WriteFile(e.pipe_h, data.data + off, chunk, &put, NULL) || put == 0) { off = -1; break; }
            off += (int64_t)put;
        }
    } else {
        while (off < data.len) {
            int64_t rem = data.len - off;
            int chunk = rem > 0x7fffffffLL ? 0x7fffffff : (int)rem;
            int n = g_ws.send_fn(e.sock, (const char *)(data.data + off), chunk, 0);
            if (n > 0) off += (int64_t)n;
            else if (!g_ws.getlasterror_fn || g_ws.getlasterror_fn() != K_WSA_EWOULDBLOCK ||
                     k_win_wait_fd(e.sock, 1, e.write_ms) <= 0) { off = -1; break; }
        }
    }
    k_win_net_release(handle);
    return off;
}
K_API int64_t k_net_write_some(int64_t handle, sl_u8 data) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return -1;
    if (data.len <= 0) { k_win_net_release(handle); return 0; }
    if (e.kind != 2) {
        k_win_net_release(handle);
        return k_net_write(handle, data);
    }
    int chunk = data.len > 65536 ? 65536 : (int)data.len;
    int n = g_ws.send_fn(e.sock, (const char *)data.data, chunk, 0);
    int err = (n < 0 && g_ws.getlasterror_fn) ? g_ws.getlasterror_fn() : 0;
    int64_t res = (n > 0) ? (int64_t)n : ((err == K_WSA_EWOULDBLOCK) ? 0 : -1);
    k_win_net_release(handle);
    return res;
}

K_API int32_t k_net_poll_read(int64_t handle, int32_t timeout_ms) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return -1;
    int32_t res = -1;
    if (e.kind == 1) {
        DWORD avail = 0;
        if (!PeekNamedPipe(e.pipe_h, NULL, 0, NULL, &avail, NULL) || avail > 0) res = 1;
        else {
            if (timeout_ms > 0) Sleep((DWORD)(timeout_ms > 50 ? 50 : timeout_ms));
            if (!PeekNamedPipe(e.pipe_h, NULL, 0, NULL, &avail, NULL)) res = 1;
            else res = avail > 0 ? 1 : 0;
        }
    } else {
        k_ws_fd_set rfds;
        rfds.fd_count = 1;
        rfds.fd_array[0] = e.sock;
        k_ws_timeval tv;
        tv.tv_sec = timeout_ms > 0 ? timeout_ms / 1000 : 0;
        tv.tv_usec = timeout_ms > 0 ? (timeout_ms % 1000) * 1000 : 0;
        int r = g_ws.select_fn(0, &rfds, NULL, NULL, timeout_ms < 0 ? NULL : &tv);
        res = r > 0 ? 1 : (r == 0 ? 0 : -1);
    }
    k_win_net_release(handle);
    return res;
}

K_API uint8_t k_net_set_timeout(int64_t handle, int32_t read_ms, int32_t write_ms) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return 0;
    int slot = (int)((handle & 0x1FFFF) - 1);
    k_win_spin_lock(&g_win_net_lock);
    if (slot >= 0 && slot < g_win_net_cap && g_win_net[slot].gen == e.gen) {
        if (read_ms >= 0) g_win_net[slot].read_ms = read_ms > 0 ? read_ms : -1;
        if (write_ms >= 0) g_win_net[slot].write_ms = write_ms > 0 ? write_ms : -1;
    }
    k_win_spin_unlock(&g_win_net_lock);
    if (e.kind == 2 && g_ws.setsockopt_fn) {
        if (read_ms >= 0) {
            DWORD r = read_ms > 0 ? (DWORD)read_ms : 0;
            g_ws.setsockopt_fn(e.sock, 0xFFFF, 0x1006, (const char *)&r, (int)sizeof r);
        }
        if (write_ms >= 0) {
            DWORD w = write_ms > 0 ? (DWORD)write_ms : 0;
            g_ws.setsockopt_fn(e.sock, 0xFFFF, 0x1005, (const char *)&w, (int)sizeof w);
        }
    }
    k_win_net_release(handle);
    return 1;
}
K_API uint8_t k_net_shutdown_write(int64_t handle) {
    k_win_net_entry e;
    if (!k_win_net_lookup(handle, &e)) return 0;
    uint8_t ok = (e.kind == 2 && g_ws.shutdown_fn) ? (g_ws.shutdown_fn(e.sock, 1) == 0 ? 1 : 0) : 1;
    k_win_net_release(handle);
    return ok;
}
K_API int32_t k_net_last_error(void) {
    return (g_ws.ok && g_ws.getlasterror_fn) ? (int32_t)g_ws.getlasterror_fn() : (int32_t)GetLastError();
}
K_API void k_net_close(int64_t handle) {
    int slot = (int)((handle & 0x1FFFF) - 1);
    uint32_t gen = (uint32_t)((uint64_t)handle >> 17);
    if (handle <= 0 || slot < 0 || !gen) return;
    k_win_net_entry old = {0};
    k_ws_socket kick_sock = (k_ws_socket)~(uintptr_t)0;
    int kick_release = 0;
    k_win_spin_lock(&g_win_net_lock);
    if (slot < g_win_net_cap && g_win_net[slot].kind != 0 &&
        g_win_net[slot].gen == gen && !g_win_net[slot].closing) {
        g_win_net[slot].closing = 1;
        if (g_win_net[slot].refs == 0) {
            old = g_win_net[slot];
            memset(&g_win_net[slot], 0, sizeof old);
        } else if (g_win_net[slot].kind == 2) {
            g_win_net[slot].refs++;
            kick_sock = g_win_net[slot].sock;
            kick_release = 1;
        }
    }
    k_win_spin_unlock(&g_win_net_lock);
    if (kick_sock != (k_ws_socket)~(uintptr_t)0 && g_ws.shutdown_fn) g_ws.shutdown_fn(kick_sock, 2);
    if (kick_release) k_win_net_release(handle);
    if (old.kind == 1 && old.pipe_h) CloseHandle(old.pipe_h);
    else if (old.kind == 2 && g_ws.closesocket_fn) g_ws.closesocket_fn(old.sock);
}
K_API uint8_t k_net_outbound_ip(k_rref out) {
    if (k_ws_ensure_init() && g_ws.getsockname_fn) {
        k_ws_socket s = g_ws.socket_fn(2, 2, 17); /* SOCK_DGRAM, IPPROTO_UDP */
        if (s != (k_ws_socket)~(uintptr_t)0) {
            k_ws_sockaddr_in dst, loc;
            memset(&dst, 0, sizeof dst);
            dst.family = 2;
            dst.port = g_ws.htons_fn(80);
            dst.addr = 0x08080808u; /* 8.8.8.8 */
            if (!k_rt_fi("rt.os.local_ip_fail") && g_ws.connect_fn(s, &dst, (int)sizeof dst) == 0) {
                int alen = (int)sizeof loc;
                memset(&loc, 0, sizeof loc);
                if (g_ws.getsockname_fn(s, &loc, &alen) == 0 && loc.addr != 0) {
                    char ipbuf[32];
                    uint8_t *b = (uint8_t *)&loc.addr;
                    int n = snprintf(ipbuf, sizeof ipbuf, "%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
                    g_ws.closesocket_fn(s);
                    k_bld_append(out, ipbuf, (int64_t)n);
                    return 1;
                }
            }
            g_ws.closesocket_fn(s);
        }
    }
    k_bld_append(out, "127.0.0.1", 9);
    return 1;
}
/* Windows Winsock2 cancellable async TCP tasks (ABI v1 foreign tasks). */
static int k_win_net_select_cancellable(k_ws_socket s, int32_t events, HANDLE cancel_ev,
                                        int32_t timeout_ms) {
    if (!g_ws.select_fn) return -1;
    int64_t deadline_ns = timeout_ms > 0 ? k_os_clock_ns() + (int64_t)timeout_ms * 1000000LL : 0;
    for (;;) {
        if (cancel_ev && WaitForSingleObject(cancel_ev, 0) == WAIT_OBJECT_0) return -2;
        int32_t slice_ms = 5;
        if (timeout_ms == 0) {
            slice_ms = 0;
        } else if (timeout_ms > 0) {
            int64_t rem_ns = deadline_ns - k_os_clock_ns();
            if (rem_ns <= 0) return 0;
            int64_t rem_ms = (rem_ns + 999999LL) / 1000000LL;
            if (rem_ms < slice_ms) slice_ms = (int32_t)rem_ms;
        }
        k_ws_fd_set rfds, wfds, efds;
        rfds.fd_count = (events & 1) ? 1 : 0;
        rfds.fd_array[0] = s;
        wfds.fd_count = (events & 2) ? 1 : 0;
        wfds.fd_array[0] = s;
        efds.fd_count = 1;
        efds.fd_array[0] = s;
        k_ws_timeval tv;
        tv.tv_sec = slice_ms / 1000;
        tv.tv_usec = (slice_ms % 1000) * 1000;
        int sr = g_ws.select_fn(0, (events & 1) ? &rfds : NULL,
                                (events & 2) ? &wfds : NULL, &efds, &tv);
        if (sr > 0) return 1;
        if (sr < 0) return -1;
        if (timeout_ms == 0) return 0;
        if (timeout_ms > 0 && k_os_clock_ns() >= deadline_ns) return 0;
    }
}

typedef struct {
    k_os_foreign_task task;
    CRITICAL_SECTION mu;
    HANDLE cancel_ev;
    HANDLE thread;
    int thr_started;
    int thr_joined;
    int done;
    int cancelled;
    int delivered;
    k_os_task_waker waker;
    int64_t listener;
    int32_t timeout_ms;
    int64_t result;
} k_win_net_accept_task;

static DWORD WINAPI k_win_net_accept_worker(LPVOID arg) {
    k_win_net_accept_task *st = (k_win_net_accept_task *)arg;
    int64_t res = -1;
    if (k_ws_ensure_init() && g_ws.select_fn) {
        k_win_net_entry le;
        int held = k_win_net_lookup(st->listener, &le);
        k_ws_socket ls = (held && le.kind == 2) ? le.sock : (k_ws_socket)~(uintptr_t)0;
        if (ls != (k_ws_socket)~(uintptr_t)0) {
            int64_t deadline_ns = st->timeout_ms > 0
                ? k_os_clock_ns() + (int64_t)st->timeout_ms * 1000000LL : 0;
            for (;;) {
                int32_t rem_ms = st->timeout_ms;
                if (deadline_ns > 0) {
                    int64_t now = k_os_clock_ns();
                    if (now >= deadline_ns) { res = 0; break; }
                    int64_t r = (deadline_ns - now + 999999LL) / 1000000LL;
                    rem_ms = r > 0x7fffffffLL ? 0x7fffffff : (int32_t)r;
                }
                int pr = k_win_net_select_cancellable(ls, 1, st->cancel_ev, rem_ms);
                if (pr == 0) { res = 0; break; }
                if (pr != 1) { res = -1; break; }
                k_ws_socket cs = k_rt_fi("rt.os.win_accept_err") ? (k_ws_socket)~(uintptr_t)0
                               : g_ws.accept_fn(ls, NULL, NULL);
                int werr = (cs == (k_ws_socket)~(uintptr_t)0 && g_ws.getlasterror_fn)
                         ? g_ws.getlasterror_fn() : 0;
                if (cs == (k_ws_socket)~(uintptr_t)0) {
                    if (werr == 10035 /* WSAEWOULDBLOCK */ || werr == 10004 /* WSAEINTR */) {
                        if (st->timeout_ms == 0) { res = 0; break; }
                        continue;
                    }
                    res = -1;
                    break;
                }
                if (g_ws.setsockopt_fn) {
                    int one = 1;
                    g_ws.setsockopt_fn(cs, 6 /*IPPROTO_TCP*/, 1 /*TCP_NODELAY*/, (const char *)&one, (int)sizeof one);
                }
                EnterCriticalSection(&st->mu);
                int was_cancelled = st->cancelled;
                LeaveCriticalSection(&st->mu);
                if (was_cancelled) {
                    g_ws.closesocket_fn(cs);
                    res = -1;
                } else {
                    int64_t id = k_win_net_alloc(2, NULL, cs);
                    if (id < 0) g_ws.closesocket_fn(cs);
                    res = id;
                }
                break;
            }
        }
        if (held) k_win_net_release(st->listener);
    }
    k_os_task_waker w = { NULL, NULL };
    EnterCriticalSection(&st->mu);
    if ((st->cancelled || k_rt_fi("rt.os.win_accept_cancel_race")) && res > 0) {
        k_net_close(res);
        res = -1;
    }
    st->result = res;
    st->done = 1;
    w = st->waker;
    st->waker.signal = NULL;
    LeaveCriticalSection(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return 0;
}

static k_task_poll k_win_net_accept_poll(void *frame, void *result) {
    k_win_net_accept_task *st = (k_win_net_accept_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done) {
        int64_t r = st->result;
        st->result = -1;
        st->delivered = 1;
        LeaveCriticalSection(&st->mu);
        *(int64_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->thr_started) {
        st->thr_started = 1;
        st->thread = k_rt_fi("rt.os.accept_thr") ? NULL : CreateThread(NULL, 0, k_win_net_accept_worker, st, 0, NULL);
        if (!st->thread) {
            st->result = -1;
            st->done = 1;
            st->delivered = 1;
            LeaveCriticalSection(&st->mu);
            *(int64_t *)result = -1;
            return K_OS_POLL_READY;
        }
    }
    LeaveCriticalSection(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_win_net_accept_cancel(void *frame) {
    k_win_net_accept_task *st = (k_win_net_accept_task *)frame;
    EnterCriticalSection(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    if (st->cancel_ev) SetEvent(st->cancel_ev);
    LeaveCriticalSection(&st->mu);
}

static bool k_win_net_accept_drain(void *frame) {
    k_win_net_accept_task *st = (k_win_net_accept_task *)frame;
    k_win_net_accept_cancel(frame);
    if (st->thr_started && st->thread && !st->thr_joined) {
        WaitForSingleObject(st->thread, INFINITE);
        CloseHandle(st->thread);
        st->thread = NULL;
        st->thr_joined = 1;
    }
    return true;
}

static void k_win_net_accept_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_win_net_accept_task *st = (k_win_net_accept_task *)frame;
    k_win_net_accept_drain(frame);
    if (!st->delivered && st->result > 0) {
        k_net_close(st->result);
        st->result = -1;
    }
    if (st->cancel_ev) CloseHandle(st->cancel_ev);
    DeleteCriticalSection(&st->mu);
    free(st);
}

static bool k_win_net_accept_arm(void *frame, const k_os_task_waker *waker) {
    k_win_net_accept_task *st = (k_win_net_accept_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done || st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    LeaveCriticalSection(&st->mu);
    return true;
}

K_API uint64_t k_net_accept_task_open(int64_t listener, int32_t timeout_ms) {
    k_win_net_accept_task *st = (k_win_net_accept_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    InitializeCriticalSection(&st->mu);
    st->cancel_ev = k_rt_fi("rt.os.accept_ev") ? NULL : CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!st->cancel_ev) {
        DeleteCriticalSection(&st->mu);
        free(st);
        return 0;
    }
    st->listener = listener;
    st->timeout_ms = timeout_ms;
    st->result = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int64_t);
    st->task.frame = st;
    st->task.poll = k_win_net_accept_poll;
    st->task.request_cancel = k_win_net_accept_cancel;
    st->task.drain = k_win_net_accept_drain;
    st->task.finish = k_win_net_accept_finish;
    st->task.arm = k_win_net_accept_arm;
    return (uint64_t)(uintptr_t)&st->task;
}

K_API void k_net_accept_task_discard(uint64_t token) {
    if (!token) return;
    k_win_net_accept_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

typedef struct {
    k_os_foreign_task task;
    CRITICAL_SECTION mu;
    HANDLE cancel_ev;
    HANDLE thread;
    int thr_started;
    int thr_joined;
    int done;
    int cancelled;
    int delivered;
    k_os_task_waker waker;
    char host[256];
    int32_t port;
    int32_t timeout_ms;
    int64_t result;
} k_win_net_connect_task;

static DWORD WINAPI k_win_net_connect_worker(LPVOID arg) {
    k_win_net_connect_task *st = (k_win_net_connect_task *)arg;
    int64_t res = -1;
    if (k_ws_ensure_init() && g_ws.getaddrinfo_fn && g_ws.freeaddrinfo_fn &&
        g_ws.wsa_create_event_fn && g_ws.wsa_close_event_fn && g_ws.wsa_event_select_fn &&
        g_ws.wsa_enum_events_fn && g_ws.ioctlsocket_fn && g_ws.getsockopt_fn &&
        st->port > 0 && st->port <= 65535) {
        const char *host = st->host[0] ? st->host : "127.0.0.1";
        char pbuf[16];
        snprintf(pbuf, sizeof pbuf, "%d", (int)st->port);
        k_ws_addrinfo hints;
        memset(&hints, 0, sizeof hints);
        hints.family = 0; /* AF_UNSPEC */
        hints.socktype = 1; /* SOCK_STREAM */
        k_ws_addrinfo *ai = NULL;
        if (g_ws.getaddrinfo_fn(host, pbuf, &hints, &ai) == 0 && ai) {
            for (k_ws_addrinfo *it = ai; it; it = (k_ws_addrinfo *)it->next) {
                EnterCriticalSection(&st->mu);
                int was_cancelled = st->cancelled;
                LeaveCriticalSection(&st->mu);
                if (was_cancelled) break;
                k_ws_socket s = g_ws.socket_fn(it->family, it->socktype, it->protocol);
                if (s == (k_ws_socket)~(uintptr_t)0) continue;
                HANDLE net_ev = g_ws.wsa_create_event_fn();
                if (!net_ev || net_ev == INVALID_HANDLE_VALUE) {
                    g_ws.closesocket_fn(s);
                    continue;
                }
                g_ws.wsa_event_select_fn(s, net_ev, K_WSA_FD_CONNECT | K_WSA_FD_CLOSE);
                int cr = g_ws.connect_fn(s, it->addr, (int)it->addrlen);
                int connected = (cr == 0);
                int cancelled_or_timed_out = 0;
                if (!connected && g_ws.getlasterror_fn && g_ws.getlasterror_fn() == K_WSA_EWOULDBLOCK) {
                    HANDLE hs[2] = { st->cancel_ev, net_ev };
                    DWORD wt = st->timeout_ms > 0 ? (DWORD)st->timeout_ms : INFINITE;
                    DWORD wr = WaitForMultipleObjects(2, hs, FALSE, wt);
                    if (wr == WAIT_OBJECT_0 + 1) {
                        k_ws_network_events ne;
                        memset(&ne, 0, sizeof ne);
                        g_ws.wsa_enum_events_fn(s, net_ev, &ne);
                        int so_err = -1, slen = (int)sizeof so_err;
                        if (g_ws.getsockopt_fn(s, K_WSA_SOL_SOCKET, K_WSA_SO_ERROR,
                                               (char *)&so_err, &slen) == 0 && so_err == 0 &&
                            (ne.lNetworkEvents & K_WSA_FD_CONNECT) && ne.iErrorCode[4] == 0) {
                            connected = 1;
                        }
                    } else {
                        cancelled_or_timed_out = 1;
                    }
                }
                g_ws.wsa_event_select_fn(s, NULL, 0);
                unsigned long nb = 0;
                g_ws.ioctlsocket_fn(s, K_WSA_FIONBIO, &nb);
                g_ws.wsa_close_event_fn(net_ev);
                if (connected) {
                    EnterCriticalSection(&st->mu);
                    was_cancelled = st->cancelled;
                    LeaveCriticalSection(&st->mu);
                    if (was_cancelled) {
                        g_ws.closesocket_fn(s);
                    } else {
                        res = k_win_net_alloc(2, NULL, s);
                        if (res < 0) g_ws.closesocket_fn(s);
                    }
                    break;
                }
                g_ws.closesocket_fn(s);
                if (cancelled_or_timed_out) break;
            }
            g_ws.freeaddrinfo_fn(ai);
        }
    }
    k_os_task_waker w = { NULL, NULL };
    EnterCriticalSection(&st->mu);
    if ((st->cancelled || k_rt_fi("rt.os.win_connect_cancel_race")) && res > 0) {
        k_net_close(res);
        res = -1;
    }
    st->result = res;
    st->done = 1;
    w = st->waker;
    st->waker.signal = NULL;
    LeaveCriticalSection(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return 0;
}

static k_task_poll k_win_net_connect_poll(void *frame, void *result) {
    k_win_net_connect_task *st = (k_win_net_connect_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done) {
        int64_t r = st->result;
        st->result = -1;
        st->delivered = 1;
        LeaveCriticalSection(&st->mu);
        *(int64_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->thr_started) {
        st->thr_started = 1;
        st->thread = k_rt_fi("rt.os.connect_thr") ? NULL : CreateThread(NULL, 0, k_win_net_connect_worker, st, 0, NULL);
        if (!st->thread) {
            st->result = -1;
            st->done = 1;
            st->delivered = 1;
            LeaveCriticalSection(&st->mu);
            *(int64_t *)result = -1;
            return K_OS_POLL_READY;
        }
    }
    LeaveCriticalSection(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_win_net_connect_cancel(void *frame) {
    k_win_net_connect_task *st = (k_win_net_connect_task *)frame;
    EnterCriticalSection(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    if (st->cancel_ev) SetEvent(st->cancel_ev);
    LeaveCriticalSection(&st->mu);
}

static bool k_win_net_connect_drain(void *frame) {
    k_win_net_connect_task *st = (k_win_net_connect_task *)frame;
    k_win_net_connect_cancel(frame);
    if (st->thr_started && st->thread && !st->thr_joined) {
        WaitForSingleObject(st->thread, INFINITE);
        CloseHandle(st->thread);
        st->thread = NULL;
        st->thr_joined = 1;
    }
    return true;
}

static void k_win_net_connect_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_win_net_connect_task *st = (k_win_net_connect_task *)frame;
    k_win_net_connect_drain(frame);
    if (!st->delivered && st->result > 0) {
        k_net_close(st->result);
        st->result = -1;
    }
    if (st->cancel_ev) CloseHandle(st->cancel_ev);
    DeleteCriticalSection(&st->mu);
    free(st);
}

static bool k_win_net_connect_arm(void *frame, const k_os_task_waker *waker) {
    k_win_net_connect_task *st = (k_win_net_connect_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done || st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    LeaveCriticalSection(&st->mu);
    return true;
}

K_API uint64_t k_net_connect_tcp_task_open(sl_u8 host, int32_t port, int32_t timeout_ms) {
    char hbuf[256];
    if (port <= 0 || port > 65535 || !k_win_copy_cstr(host, hbuf, sizeof hbuf, 0)) return 0;
    k_win_net_connect_task *st = (k_win_net_connect_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    InitializeCriticalSection(&st->mu);
    st->cancel_ev = k_rt_fi("rt.os.connect_ev") ? NULL : CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!st->cancel_ev) {
        DeleteCriticalSection(&st->mu);
        free(st);
        return 0;
    }
    memcpy(st->host, hbuf, (size_t)host.len + 1);
    st->port = port;
    st->timeout_ms = timeout_ms;
    st->result = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int64_t);
    st->task.frame = st;
    st->task.poll = k_win_net_connect_poll;
    st->task.request_cancel = k_win_net_connect_cancel;
    st->task.drain = k_win_net_connect_drain;
    st->task.finish = k_win_net_connect_finish;
    st->task.arm = k_win_net_connect_arm;
    return (uint64_t)(uintptr_t)&st->task;
}

K_API void k_net_connect_tcp_task_discard(uint64_t token) {
    if (!token) return;
    k_win_net_connect_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

typedef struct {
    k_os_foreign_task task;
    CRITICAL_SECTION mu;
    HANDLE cancel_ev;
    HANDLE thread;
    int thr_started;
    int thr_joined;
    int done;
    int cancelled;
    k_os_task_waker waker;
    int64_t handle;
    int32_t events;
    int32_t timeout_ms;
    int32_t result;
} k_win_net_poll_task;

static DWORD WINAPI k_win_net_poll_worker(LPVOID arg) {
    k_win_net_poll_task *st = (k_win_net_poll_task *)arg;
    int32_t res = -1;
    if (k_ws_ensure_init() && g_ws.select_fn && (st->events & 3)) {
        k_win_net_entry pe;
        int held = k_win_net_lookup(st->handle, &pe);
        k_ws_socket s = (held && pe.kind == 2) ? pe.sock : (k_ws_socket)~(uintptr_t)0;
        if (s != (k_ws_socket)~(uintptr_t)0) {
            int pr = k_win_net_select_cancellable(s, st->events, st->cancel_ev, st->timeout_ms);
            res = (pr == 1) ? 1 : (pr == 0 ? 0 : -1);
        }
        if (held) k_win_net_release(st->handle);
    }
    k_os_task_waker w = { NULL, NULL };
    EnterCriticalSection(&st->mu);
    st->result = st->cancelled ? -1 : res;
    st->done = 1;
    w = st->waker;
    st->waker.signal = NULL;
    LeaveCriticalSection(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return 0;
}

static k_task_poll k_win_net_poll_poll(void *frame, void *result) {
    k_win_net_poll_task *st = (k_win_net_poll_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done) {
        int32_t r = st->result;
        LeaveCriticalSection(&st->mu);
        *(int32_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->thr_started) {
        st->thr_started = 1;
        st->thread = k_rt_fi("rt.os.poll_thr") ? NULL : CreateThread(NULL, 0, k_win_net_poll_worker, st, 0, NULL);
        if (!st->thread) {
            st->result = -1;
            st->done = 1;
            LeaveCriticalSection(&st->mu);
            *(int32_t *)result = -1;
            return K_OS_POLL_READY;
        }
    }
    LeaveCriticalSection(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_win_net_poll_cancel(void *frame) {
    k_win_net_poll_task *st = (k_win_net_poll_task *)frame;
    EnterCriticalSection(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    if (st->cancel_ev) SetEvent(st->cancel_ev);
    LeaveCriticalSection(&st->mu);
}

static bool k_win_net_poll_drain(void *frame) {
    k_win_net_poll_task *st = (k_win_net_poll_task *)frame;
    k_win_net_poll_cancel(frame);
    if (st->thr_started && st->thread && !st->thr_joined) {
        WaitForSingleObject(st->thread, INFINITE);
        CloseHandle(st->thread);
        st->thread = NULL;
        st->thr_joined = 1;
    }
    return true;
}

static void k_win_net_poll_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_win_net_poll_task *st = (k_win_net_poll_task *)frame;
    k_win_net_poll_drain(frame);
    if (st->cancel_ev) CloseHandle(st->cancel_ev);
    DeleteCriticalSection(&st->mu);
    free(st);
}

static bool k_win_net_poll_arm(void *frame, const k_os_task_waker *waker) {
    k_win_net_poll_task *st = (k_win_net_poll_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done || st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    LeaveCriticalSection(&st->mu);
    return true;
}

K_API uint64_t k_net_poll_task_open(int64_t handle, int32_t events, int32_t timeout_ms) {
    k_win_net_poll_task *st = (k_win_net_poll_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    InitializeCriticalSection(&st->mu);
    st->cancel_ev = k_rt_fi("rt.os.poll_ev") ? NULL : CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!st->cancel_ev) {
        DeleteCriticalSection(&st->mu);
        free(st);
        return 0;
    }
    st->handle = handle;
    st->events = events;
    st->timeout_ms = timeout_ms;
    st->result = -1;
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_win_net_poll_poll;
    st->task.request_cancel = k_win_net_poll_cancel;
    st->task.drain = k_win_net_poll_drain;
    st->task.finish = k_win_net_poll_finish;
    st->task.arm = k_win_net_poll_arm;
    return (uint64_t)(uintptr_t)&st->task;
}

K_API void k_net_poll_task_discard(uint64_t token) {
    if (!token) return;
    k_win_net_poll_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

typedef struct {
    k_os_foreign_task task;
    CRITICAL_SECTION mu;
    HANDLE cancel_ev;
    HANDLE thread;
    int thr_started, thr_joined, done, cancelled;
    k_os_task_waker waker;
    int32_t result;
} k_win_cancel_wait_task;

static DWORD WINAPI k_win_cancel_wait_worker(LPVOID arg) {
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)arg;
    k_win_ensure_cancel_ev();
    int32_t res = 0;
    if (InterlockedCompareExchange(&g_k_win_cancel_flag, 0, 0) != 0) {
        res = 1;
    } else if (g_k_win_cancel_ev) {
        HANDLE hs[2] = { g_k_win_cancel_ev, st->cancel_ev };
        DWORD wr = WaitForMultipleObjects(2, hs, FALSE, INFINITE);
        if (wr == WAIT_OBJECT_0 || InterlockedCompareExchange(&g_k_win_cancel_flag, 0, 0) != 0)
            res = 1;
    }
    EnterCriticalSection(&st->mu);
    st->result = st->cancelled ? 0 : res;
    st->done = 1;
    k_os_task_waker w = st->waker;
    st->waker.signal = NULL;
    LeaveCriticalSection(&st->mu);
    if (w.signal) w.signal(w.context, K_OS_WAKE_READY);
    return 0;
}

static k_task_poll k_win_cancel_wait_poll(void *frame, void *result) {
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)frame;
    if (InterlockedCompareExchange(&g_k_win_cancel_flag, 0, 0) != 0) {
        *(int32_t *)result = 1;
        return K_OS_POLL_READY;
    }
    EnterCriticalSection(&st->mu);
    if (st->done) {
        int32_t r = st->result;
        LeaveCriticalSection(&st->mu);
        *(int32_t *)result = r;
        return K_OS_POLL_READY;
    }
    if (st->cancelled) {
        LeaveCriticalSection(&st->mu);
        return K_OS_POLL_ERROR;
    }
    if (!st->thr_started) {
        st->thr_started = 1;
        st->thread = CreateThread(NULL, 0, k_win_cancel_wait_worker, st, 0, NULL);
        if (!st->thread) { st->result = 0; st->done = 1; LeaveCriticalSection(&st->mu); *(int32_t *)result = 0; return K_OS_POLL_READY; }
    }
    LeaveCriticalSection(&st->mu);
    return K_OS_POLL_PENDING;
}

static void k_win_cancel_wait_cancel(void *frame) {
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)frame;
    EnterCriticalSection(&st->mu);
    st->cancelled = 1;
    st->waker.signal = NULL;
    if (st->cancel_ev) SetEvent(st->cancel_ev);
    LeaveCriticalSection(&st->mu);
}

static bool k_win_cancel_wait_drain(void *frame) {
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)frame;
    k_win_cancel_wait_cancel(frame);
    if (st->thr_started && st->thread && !st->thr_joined) {
        WaitForSingleObject(st->thread, INFINITE);
        CloseHandle(st->thread);
        st->thread = NULL;
        st->thr_joined = 1;
    }
    return true;
}

static void k_win_cancel_wait_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started;
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)frame;
    k_win_cancel_wait_drain(frame);
    if (st->cancel_ev) CloseHandle(st->cancel_ev);
    DeleteCriticalSection(&st->mu);
    free(st);
}

static bool k_win_cancel_wait_arm(void *frame, const k_os_task_waker *waker) {
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)frame;
    EnterCriticalSection(&st->mu);
    if (st->done || st->cancelled || InterlockedCompareExchange(&g_k_win_cancel_flag, 0, 0) != 0) {
        LeaveCriticalSection(&st->mu);
        return false;
    }
    if (waker && waker->signal) st->waker = *waker;
    LeaveCriticalSection(&st->mu);
    return true;
}

K_API uint64_t k_os_cancel_wait_open(void) {
    k_win_ensure_cancel_ev();
    k_win_cancel_wait_task *st = (k_win_cancel_wait_task *)calloc(1, sizeof(*st));
    if (!st) return 0;
    InitializeCriticalSection(&st->mu);
    st->cancel_ev = CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!st->cancel_ev) { DeleteCriticalSection(&st->mu); free(st); return 0; }
    st->task.abi_version = 1;
    st->task.struct_size = (uint32_t)sizeof(st->task);
    st->task.result_size = sizeof(int32_t);
    st->task.frame = st;
    st->task.poll = k_win_cancel_wait_poll;
    st->task.request_cancel = k_win_cancel_wait_cancel;
    st->task.drain = k_win_cancel_wait_drain;
    st->task.finish = k_win_cancel_wait_finish;
    st->task.arm = k_win_cancel_wait_arm;
    return (uint64_t)(uintptr_t)&st->task;
}

K_API void k_os_cancel_wait_discard(uint64_t token) {
    if (!token) return;
    k_win_cancel_wait_finish((void *)(uintptr_t)token, K_OS_TASK_CANCELLED, false);
}

#else /* __wasi__: minimal fallbacks to preserve cross-target builds */

K_API uint8_t k_os_cwd(k_rref out) { (void)out; return 0; }
K_API uint8_t k_os_chdir(sl_u8 path) { (void)path; return 0; }
K_API uint8_t k_os_realpath(sl_u8 path, k_rref out) { (void)path; (void)out; return 0; }
K_API uint8_t k_os_temp_dir(k_rref out) { k_bld_append(out, "/tmp", 4); return 1; }
K_API int32_t k_os_stat_kind(sl_u8 path, uint8_t follow_links) {
    k_os_char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    struct stat st;
    if ((follow_links ? stat(p, &st) : lstat(p, &st)) != 0) return 0;
    if (!follow_links && S_ISLNK(st.st_mode)) return 3;
    return S_ISDIR(st.st_mode) ? 2 : 1;
}
K_API int32_t k_os_stat_mode(sl_u8 path, uint8_t follow_links) { (void)path; (void)follow_links; return -1; }
K_API int64_t k_os_stat_size(sl_u8 path, uint8_t follow_links) { (void)path; (void)follow_links; return -1; }
K_API int64_t k_os_stat_mtime(sl_u8 path, uint8_t follow_links) { (void)path; (void)follow_links; return -1; }
K_API uint8_t k_os_readlink(sl_u8 path, k_rref out) { (void)path; (void)out; return 0; }
K_API uint8_t k_os_symlink(sl_u8 target, sl_u8 linkpath) { (void)target; (void)linkpath; return 0; }
K_API uint8_t k_os_chmod(sl_u8 path, int32_t mode) { (void)path; (void)mode; return 0; }
K_API uint8_t k_os_utimes(sl_u8 path, int64_t mtime_sec) { (void)path; (void)mtime_sec; return 0; }
K_API uint8_t k_os_is_tty(int32_t fd) { (void)fd; return 0; }
K_API int32_t k_os_tty_cols(int32_t fd) { (void)fd; return 0; }
K_API uint8_t k_os_enable_vt(int32_t fd) { (void)fd; return 1; }
K_API uint8_t k_os_read_line_noecho(k_rref out) { return k_os_read_line(out); }
K_API uint8_t k_term_uses_vt_input(void) { return 0; }
K_API uint8_t k_term_is_tty_io(void) { return 0; }
K_API uint8_t k_term_size(int32_t *width, int32_t *height) { *width = 0; *height = 0; return 0; }
K_API uint8_t k_term_pixels(int32_t *width, int32_t *height) { *width = 0; *height = 0; return 0; }
K_API uint8_t k_term_enable_raw(void) { return 0; }
K_API uint8_t k_term_disable_raw(void) { return 1; }
K_API void k_term_set_alt_screen(uint8_t active) { (void)active; }
K_API int64_t k_term_raw_generation(void) { return 0; }
K_API void k_term_raw_size(int32_t *width, int32_t *height) { *width = -1; *height = -1; }
K_API uint8_t k_term_write(sl_u8 bytes) {
    if (bytes.len <= 0) return 1;
    size_t at = 0;
    while (at < (size_t)bytes.len) {
        ssize_t w = write(STDOUT_FILENO, bytes.data + at, (size_t)bytes.len - at);
        if (w > 0) { at += (size_t)w; continue; }
        return 0;
    }
    return 1;
}
K_API uint8_t k_term_write_cursor(sl_u8 bytes, int32_t x, int32_t y) {
    (void)x; (void)y;
    return k_term_write(bytes);
}
K_API uint8_t k_term_cursor_position(int32_t *x, int32_t *y) { *x = 0; *y = 0; return 0; }
K_API int32_t k_term_read_raw(sl_u8 out, int32_t timeout_ms) { (void)out; (void)timeout_ms; return -1; }
K_API int32_t k_term_read_win_record(int32_t *event_type, int32_t *a, int32_t *b, int32_t *c,
                                     int32_t *d, uint32_t *e, uint32_t *f, int32_t *win_left,
                                     int32_t *win_top, int32_t timeout_ms) {
    *event_type = 0; *a = 0; *b = 0; *c = 0; *d = 0; *e = 0; *f = 0; *win_left = 0; *win_top = 0;
    (void)timeout_ms;
    return -1;
}
K_API int32_t k_os_getuid(void) { return 0; }
K_API int32_t k_os_getgid(void) { return 0; }
K_API int32_t k_os_getpid(void) { return 0; }
K_API uint8_t k_os_env_all(k_rref out) { (void)out; return 0; }
K_API uint8_t k_os_setenv(sl_u8 name, sl_u8 val) {
    if (g_k_tls_venv) return k_venv_set_raw(g_k_tls_venv, name, val);
    (void)name; (void)val; return 0;
}
K_API uint8_t k_os_unsetenv(sl_u8 name) {
    if (g_k_tls_venv) return k_venv_unset_raw(g_k_tls_venv, name);
    (void)name; return 0;
}
K_API uint8_t k_os_hostname(k_rref out) { k_bld_append(out, "localhost", 9); return 1; }
K_API int64_t k_os_proc_spawn_ex(sl_u8 argv, sl_u8 cwd, sl_u8 env, uint8_t inherit_env,
                                 sl_u8 stdin_data, uint8_t pipe_out, uint8_t pipe_err) {
    (void)argv; (void)cwd; (void)env; (void)inherit_env; (void)stdin_data; (void)pipe_out; (void)pipe_err;
    return -1;
}
K_API int64_t k_os_proc_spawn_ex_flags(sl_u8 argv, sl_u8 cwd, sl_u8 env, sl_u8 stdin_data, int64_t flags) {
    return k_os_proc_spawn_ex(argv, cwd, env, (uint8_t)(flags & 1), stdin_data,
                              (uint8_t)((flags >> 1) & 1), (uint8_t)((flags >> 2) & 1));
}

K_API int32_t k_os_proc_poll(int64_t id, int32_t timeout_ms) { (void)id; (void)timeout_ms; return -1; }
K_API int64_t k_os_proc_read_out(int64_t id, k_rref out, int64_t max) { (void)id; (void)out; (void)max; return -1; }
K_API int64_t k_os_proc_read_err(int64_t id, k_rref out, int64_t max) { (void)id; (void)out; (void)max; return -1; }
K_API int32_t k_os_proc_wait(int64_t id) { (void)id; return -1; }
K_API uint8_t k_os_proc_kill(int64_t id, int32_t sig) { (void)id; (void)sig; return 0; }
K_API void k_os_proc_close(int64_t id) { (void)id; }
K_API void k_os_install_cancel_handlers(void) {}
K_API uint8_t k_os_is_cancelled(void) { return 0; }
K_API void k_os_request_cancel(void) {}
K_API void k_os_reset_cancel(void) {}
K_API uint8_t k_os_reload_requested(void) { return 0; }
K_API void k_os_clear_reload(void) {}
K_API int32_t k_os_last_signal(void) { return 0; }
K_API int32_t k_os_last_error(void) { return (int32_t)errno; }
K_API int32_t k_net_last_error(void) { return (int32_t)errno; }
K_API int64_t k_os_cancel_slot_alloc(void) { return -1; }
K_API void k_os_cancel_slot_set(int64_t slot) { (void)slot; }
K_API uint8_t k_os_cancel_slot_get(int64_t slot) { (void)slot; return 0; }
K_API void k_os_cancel_slot_free(int64_t slot) { (void)slot; }
K_API void k_os_stdout_lock(void) {}
K_API void k_os_stdout_unlock(void) {}
K_API int64_t k_net_connect_unix(sl_u8 path) { (void)path; return -1; }
K_API int64_t k_net_connect_pipe(sl_u8 path, int32_t timeout_ms) { (void)path; (void)timeout_ms; return -1; }
K_API int64_t k_net_connect_tcp(sl_u8 host, int32_t port, int32_t timeout_ms) { (void)host; (void)port; (void)timeout_ms; return -1; }
K_API int64_t k_net_listen_tcp(sl_u8 host, int32_t port) { (void)host; (void)port; return -1; }
K_API int64_t k_net_bind_udp(sl_u8 host, int32_t port) { (void)host; (void)port; return -1; }
K_API int64_t k_net_recvfrom(int64_t handle, k_rref out, int64_t max, k_rref peer_host, int32_t *peer_port, int32_t timeout_ms) {
    (void)handle; (void)out; (void)max; (void)peer_host; (void)peer_port; (void)timeout_ms; return -1;
}
K_API int64_t k_net_recvfrom_some(int64_t handle, k_rref out, int64_t max, k_rref peer_host, int32_t *peer_port) {
    (void)handle; (void)out; (void)max; (void)peer_host; (void)peer_port; return -1;
}
K_API int64_t k_net_sendto(int64_t handle, sl_u8 data, sl_u8 host, int32_t port) {
    (void)handle; (void)data; (void)host; (void)port; return -1;
}
K_API int64_t k_net_sendto_some(int64_t handle, sl_u8 data, sl_u8 host, int32_t port) {
    (void)handle; (void)data; (void)host; (void)port; return -1;
}
K_API int32_t k_net_local_port(int64_t handle) { (void)handle; return -1; }
K_API uint8_t k_net_local_addr(int64_t handle, k_rref host_out, int32_t *port_out) {
    (void)handle; (void)host_out; (void)port_out; return 0;
}
K_API uint8_t k_net_peer_addr(int64_t handle, k_rref host_out, int32_t *port_out) {
    (void)handle; (void)host_out; (void)port_out; return 0;
}
K_API uint8_t k_net_set_nodelay(int64_t handle, uint8_t on) { (void)handle; (void)on; return 0; }
K_API uint8_t k_net_set_reuseport(int64_t handle, uint8_t on) { (void)handle; (void)on; return 0; }
K_API int64_t k_net_accept(int64_t listener, int32_t timeout_ms) { (void)listener; (void)timeout_ms; return -1; }
K_API int64_t k_net_read(int64_t handle, k_rref out, int64_t max) { (void)handle; (void)out; (void)max; return -1; }
K_API int64_t k_net_read_some(int64_t handle, k_rref out, int64_t max) { (void)handle; (void)out; (void)max; return -1; }
K_API int64_t k_net_write(int64_t handle, sl_u8 data) { (void)handle; (void)data; return -1; }
K_API int64_t k_net_write_some(int64_t handle, sl_u8 data) { (void)handle; (void)data; return -1; }
K_API int32_t k_net_poll_read(int64_t handle, int32_t timeout_ms) { (void)handle; (void)timeout_ms; return -1; }
K_API uint8_t k_net_set_timeout(int64_t handle, int32_t read_ms, int32_t write_ms) { (void)handle; (void)read_ms; (void)write_ms; return 0; }
K_API uint8_t k_net_shutdown_write(int64_t handle) { (void)handle; return 0; }
K_API void k_net_close(int64_t handle) { (void)handle; }
K_API uint8_t k_net_outbound_ip(k_rref out) { k_bld_append(out, "127.0.0.1", 9); return 1; }

static k_task_poll k_net_stub_i64_poll(void *frame, void *result) {
    (void)frame; *(int64_t *)result = -1; return K_OS_POLL_READY;
}
static k_task_poll k_net_stub_i32_poll(void *frame, void *result) {
    (void)frame; *(int32_t *)result = -1; return K_OS_POLL_READY;
}
static bool k_net_stub_drain(void *frame) { (void)frame; return true; }
static void k_net_stub_finish(void *frame, k_task_state terminal, bool started) {
    (void)terminal; (void)started; free(frame);
}
static bool k_net_stub_arm(void *frame, const k_os_task_waker *waker) {
    (void)frame; (void)waker; return false;
}
static uint64_t k_net_stub_open(size_t result_size, k_task_poll (*poll_fn)(void *, void *)) {
    k_os_foreign_task *t = (k_os_foreign_task *)calloc(1, sizeof(*t));
    if (!t) return 0;
    t->abi_version = 1;
    t->struct_size = (uint32_t)sizeof(*t);
    t->result_size = result_size;
    t->frame = t;
    t->poll = poll_fn;
    t->drain = k_net_stub_drain;
    t->finish = k_net_stub_finish;
    t->arm = k_net_stub_arm;
    return (uint64_t)(uintptr_t)t;
}
K_API uint64_t k_net_accept_task_open(int64_t listener, int32_t timeout_ms) {
    (void)listener; (void)timeout_ms;
    return k_net_stub_open(sizeof(int64_t), k_net_stub_i64_poll);
}
K_API void k_net_accept_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
K_API uint64_t k_net_connect_tcp_task_open(sl_u8 host, int32_t port, int32_t timeout_ms) {
    (void)host; (void)port; (void)timeout_ms;
    return k_net_stub_open(sizeof(int64_t), k_net_stub_i64_poll);
}
K_API void k_net_connect_tcp_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
K_API uint64_t k_net_poll_task_open(int64_t handle, int32_t events, int32_t timeout_ms) {
    (void)handle; (void)events; (void)timeout_ms;
    return k_net_stub_open(sizeof(int32_t), k_net_stub_i32_poll);
}
K_API void k_net_poll_task_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
K_API uint64_t k_os_cancel_wait_open(void) {
    return k_net_stub_open(sizeof(int32_t), k_net_stub_i32_poll);
}
K_API void k_os_cancel_wait_discard(uint64_t token) {
    if (token) free((void *)(uintptr_t)token);
}
#endif

/* ---------------------------------------------------------------------------
   std's slice_pool (stdlib/slice_pool_internal.k) keeps the span tree
   of runtime_impl.h's k_spans_* in nodes of its own and a `tree` field for
   the header, both of which the program can write. These are those
   functions, taking the nodes as its externs pass them and the header
   apart from them, as `hd`, and with everything read from the tree checked
   before it is used: a node number must be one of the nodes past node 0
   (K_SPBADNUM), an entry count must fit the node it is read from as a leaf
   or inner node, a height must fit a path, and an entry moved into or out
   of a node must be one it has room for or holds. A node reached at two
   levels of a path, or one the chain hands out while it is in the tree,
   keeps every access inside the nodes: each count these write fits a leaf,
   and the counts that index an inner node's children are checked where
   they are read. Sums of stored indices and counts wrap. A check that fails
   aborts (K_E_SPANTREE); a wrong tree that passes them hands out wrong
   spans, which slice_pool checks against its length. New nodes start
   zeroed, as a pushed `node { .. }` would. reusable[]'s freelist is out of
   the program's reach, so it keeps the unchecked functions, and this copy
   goes when reusable[] does. It is here, not beside them, because the
   externs take a k_rref, which runtime_ext.h defines. */

typedef struct {
    k_sphead *hd;
    uint8_t *base;
    int64_t *n;
    uint8_t **top;
    const k_loc *at;    /* The call that a corrupt tree is reported at. */
    int64_t h, node[K_SPAN_DEPTH], pos[K_SPAN_DEPTH];
} k_spcpath;

#define K_SPCHEAD(p) ((p)->hd)
#define K_SPSUM(a, b) ((int64_t)((uint64_t)(a) + (uint64_t)(b)))

/* Macros rather than functions, which TinyCC would call at every level. */
#define K_SPBADNUM(p, i) ((uint64_t)(i) - 1 >= (uint64_t)*(p)->n - 1)
#define K_SPBADIN(p, i) (K_SPBADNUM(p, i) || (uint64_t)K_SPINNER(p, i)->n - 1 >= K_SPAN_FAN)
#define K_SPBADLEAF(p, i) (K_SPBADNUM(p, i) || (uint64_t)K_SPLEAF(p, i)->n > K_SPAN_LEAF)
#define K_SPBADH(h) ((uint64_t)(h) >= K_SPAN_DEPTH)

static K_NORETURN void k_spc_corrupt(const k_spcpath *p) {
    k_abort(K_E_SPANTREE, p->at->file, p->at->line);
}

#define K_SPSTART(p, tree, nodes, loc) \
    ((p)->hd = (k_sphead *)(tree), (p)->base = (nodes).hdr->base, (p)->n = &(nodes).hdr->len, \
     (p)->top = &(nodes).stk->top, (p)->at = (loc))

static int64_t k_spc_newnode(k_spcpath *p) {
    int64_t i = K_SPCHEAD(p)->chain;
    if (i) {
        if (K_SPBADNUM(p, i)) k_spc_corrupt(p);
        K_SPCHEAD(p)->chain = K_SPLEAF(p, i)->link;
        return i;
    }
    k_stack_check(*p->top, K_SPAN_NODE);
    i = (*p->n)++;
    memset(K_SPLEAF(p, i), 0, K_SPAN_NODE);
    *p->top += K_SPAN_NODE;
    return i;
}

static void k_spc_dropnode(k_spcpath *p, int64_t i) {
    K_SPLEAF(p, i)->link = K_SPCHEAD(p)->chain;
    K_SPCHEAD(p)->chain = i;
}

static void k_spc_open(const k_spcpath *p, k_spleaf *lf, int64_t s) {
    int64_t j;
    if ((uint64_t)lf->n >= K_SPAN_LEAF || (uint64_t)s > (uint64_t)lf->n) k_spc_corrupt(p);
    for (j = lf->n; j > s; j--) {
        lf->idx[j] = lf->idx[j - 1];
        lf->cnt[j] = lf->cnt[j - 1];
    }
    lf->n++;
}

static void k_spc_close(const k_spcpath *p, k_spleaf *lf, int64_t s) {
    int64_t j;
    if ((uint64_t)s >= (uint64_t)lf->n) k_spc_corrupt(p);
    lf->n--;
    for (j = s; j < lf->n; j++) {
        lf->idx[j] = lf->idx[j + 1];
        lf->cnt[j] = lf->cnt[j + 1];
    }
}

static void k_spc_openin(const k_spcpath *p, k_spinner *in, int64_t s) {
    int64_t j;
    if ((uint64_t)in->n >= K_SPAN_FAN || (uint64_t)s > (uint64_t)in->n) k_spc_corrupt(p);
    for (j = in->n; j > s; j--) {
        in->key[j] = in->key[j - 1];
        in->max[j] = in->max[j - 1];
        in->child[j] = in->child[j - 1];
    }
    in->n++;
}

static void k_spc_closein(const k_spcpath *p, k_spinner *in, int64_t s) {
    int64_t j;
    if (in->n > K_SPAN_FAN || (uint64_t)s >= (uint64_t)in->n) k_spc_corrupt(p);
    in->n--;
    for (j = s; j < in->n; j++) {
        in->key[j] = in->key[j + 1];
        in->max[j] = in->max[j + 1];
        in->child[j] = in->child[j + 1];
    }
}

static int64_t k_spc_max(k_spcpath *p, int64_t i, int leaf, int64_t stop) {
    return leaf ? k_sp_most(K_SPLEAF(p, i)->cnt, K_SPLEAF(p, i)->n, stop)
                : k_sp_most(K_SPINNER(p, i)->max, K_SPINNER(p, i)->n, stop);
}

static int64_t k_spc_key(k_spcpath *p, int64_t i, int leaf) {
    return leaf ? K_SPLEAF(p, i)->idx[0] : K_SPINNER(p, i)->key[0];
}

static void k_spc_fix(k_spcpath *p, int64_t l, int64_t was, int64_t now) {
    for (; l > 0; l--) {
        k_spinner *in = K_SPINNER(p, p->node[l - 1]);
        int64_t k = p->pos[l - 1], c = p->node[l], m = in->max[k];
        int leaf = l == p->h;
        int64_t key = k_spc_key(p, c, leaf);
        int64_t nm = now >= m ? now : was < m ? m : k_spc_max(p, c, leaf, was);
        if (in->key[k] == key && nm == m) return;
        in->key[k] = key;
        in->max[k] = nm;
        was = m;
        now = nm;
    }
}

static int64_t k_spc_find(k_spcpath *p, int64_t idx) {
    int64_t l, i = K_SPCHEAD(p)->root, k;
    k_spleaf *lf;
    p->h = K_SPCHEAD(p)->height;
    if (K_SPBADH(p->h)) k_spc_corrupt(p);
    for (l = 0; l < p->h; l++) {
        k_spinner *in;
        if (K_SPBADIN(p, i)) k_spc_corrupt(p);
        in = K_SPINNER(p, i);
        for (k = 1; k < in->n && in->key[k] <= idx; k++) {}
        p->node[l] = i;
        p->pos[l] = k - 1;
        i = in->child[k - 1];
    }
    p->node[p->h] = i;
    if (K_SPBADLEAF(p, i)) k_spc_corrupt(p);
    lf = K_SPLEAF(p, i);
    for (k = 0; k < lf->n && lf->idx[k] <= idx; k++) {}
    p->pos[p->h] = k - 1;
    return k - 1;
}

static void k_spc_newroot(k_spcpath *p, int64_t a, int64_t b, int leaf) {
    int64_t r = k_spc_newnode(p);
    k_spinner *rn = K_SPINNER(p, r);
    rn->n = 2;
    rn->key[0] = k_spc_key(p, a, leaf);
    rn->max[0] = k_spc_max(p, a, leaf, INT64_MAX);
    rn->child[0] = a;
    rn->key[1] = k_spc_key(p, b, leaf);
    rn->max[1] = k_spc_max(p, b, leaf, INT64_MAX);
    rn->child[1] = b;
    K_SPCHEAD(p)->root = r;
    K_SPCHEAD(p)->height++;
}

static void k_spc_addchild(k_spcpath *p, int64_t l, int64_t k, int64_t child, int leaf) {
    for (;;) {
        k_spinner *in = K_SPINNER(p, p->node[l]), *o = in;
        int64_t key = k_spc_key(p, child, leaf), max = k_spc_max(p, child, leaf, INT64_MAX);
        int64_t s = k, nn = 0;
        if (in->n == K_SPAN_FAN) {
            int64_t half = K_SPAN_FAN / 2;
            k_spinner *r;
            nn = k_spc_newnode(p);
            if (nn == p->node[l]) k_spc_corrupt(p);
            r = K_SPINNER(p, nn);
            r->n = in->n - half;
            memcpy(r->key, in->key + half, (size_t)r->n * 8);
            memcpy(r->max, in->max + half, (size_t)r->n * 8);
            memcpy(r->child, in->child + half, (size_t)r->n * 8);
            in->n = half;
            if (k > half) {
                o = r;
                s = k - half;
            }
        }
        k_spc_openin(p, o, s);
        o->key[s] = key;
        o->max[s] = max;
        o->child[s] = child;
        if (!nn) {
            k_spc_fix(p, l, 0, max);
            return;
        }
        if (l == 0) {
            k_spc_newroot(p, p->node[0], nn, 0);
            return;
        }
        k_spc_fix(p, l, INT64_MAX, 0);
        child = nn;
        leaf = 0;
        k = p->pos[l - 1] + 1;
        l--;
    }
}

static void k_spc_insert(k_spcpath *p, int64_t k, int64_t idx, int64_t cnt) {
    k_spleaf *lf = K_SPLEAF(p, p->node[p->h]), *o = lf;
    int64_t s = k, nn = 0;
    if (lf->n == K_SPAN_LEAF) {
        int64_t half = K_SPAN_LEAF / 2;
        k_spleaf *r;
        nn = k_spc_newnode(p);
        if (nn == p->node[p->h]) k_spc_corrupt(p);
        r = K_SPLEAF(p, nn);
        r->n = lf->n - half;
        memcpy(r->idx, lf->idx + half, (size_t)r->n * 8);
        memcpy(r->cnt, lf->cnt + half, (size_t)r->n * 8);
        lf->n = half;
        if (k > half) {
            o = r;
            s = k - half;
        }
    }
    k_spc_open(p, o, s);
    o->idx[s] = idx;
    o->cnt[s] = cnt;
    if (!nn) {
        k_spc_fix(p, p->h, 0, cnt);
    } else if (p->h == 0) {
        k_spc_newroot(p, p->node[0], nn, 1);
    } else {
        k_spc_fix(p, p->h, INT64_MAX, 0);
        k_spc_addchild(p, p->h - 1, p->pos[p->h - 1] + 1, nn, 1);
    }
}

static void k_spc_delete(k_spcpath *p, int64_t k) {
    k_spleaf *lf = K_SPLEAF(p, p->node[p->h]);
    int64_t c = lf->cnt[k], l;
    k_spc_close(p, lf, k);
    if (lf->n > 0 || p->h == 0) {
        k_spc_fix(p, p->h, c, 0);
        return;
    }
    k_spc_dropnode(p, p->node[p->h]);
    for (l = p->h - 1;; l--) {
        k_spinner *in = K_SPINNER(p, p->node[l]);
        int64_t e = p->pos[l], m = in->max[e];
        k_spc_closein(p, in, e);
        if (in->n > 0) {
            k_spc_fix(p, l, m, 0);
            break;
        }
        /* A root of one child, which the functions never leave. */
        if (l == 0) k_spc_corrupt(p);
        k_spc_dropnode(p, p->node[l]);
    }
    while (K_SPCHEAD(p)->height > 0) {
        int64_t r = K_SPCHEAD(p)->root;
        if (K_SPBADNUM(p, r)) k_spc_corrupt(p);
        if (K_SPINNER(p, r)->n != 1) break;
        K_SPCHEAD(p)->root = K_SPINNER(p, r)->child[0];
        K_SPCHEAD(p)->height--;
        k_spc_dropnode(p, r);
    }
}

static void k_spc_take(k_spcpath *p, int64_t k, int64_t cnt) {
    k_spleaf *lf = K_SPLEAF(p, p->node[p->h]);
    int64_t c = lf->cnt[k];
    if (c <= cnt) {
        k_spc_delete(p, k);
        return;
    }
    lf->idx[k] = K_SPSUM(lf->idx[k], cnt);
    lf->cnt[k] = c - cnt;
    k_spc_fix(p, p->h, c, c - cnt);
}

K_API int64_t k_slice_pool_place(k_rref nodes, void *tree, int64_t len, int64_t cnt,
                                   const k_loc *at) {
    k_spcpath p;
    int64_t l, i, k = 0, j, m, c, now, idx, before[K_SPAN_DEPTH];
    k_spleaf *lf = NULL;
    if (cnt == 0 || nodes.hdr->len == 0) return len;
    K_SPSTART(&p, tree, nodes, at);
    p.h = K_SPCHEAD(&p)->height;
    if (K_SPBADH(p.h)) k_spc_corrupt(&p);
    i = K_SPCHEAD(&p)->root;
    for (l = 0; l < p.h; l++) {
        k_spinner *in;
        if (K_SPBADIN(&p, i)) k_spc_corrupt(&p);
        in = K_SPINNER(&p, i);
        for (k = 0, m = 0; k < in->n && in->max[k] < cnt; k++)
            if (in->max[k] > m) m = in->max[k];
        if (k == in->n) break;
        p.node[l] = i;
        p.pos[l] = k;
        before[l] = m;
        i = in->child[k];
    }
    if (l == p.h) {
        if (K_SPBADLEAF(&p, i)) k_spc_corrupt(&p);
        lf = K_SPLEAF(&p, i);
        for (k = 0, m = 0; k < lf->n && lf->cnt[k] < cnt; k++)
            if (lf->cnt[k] > m) m = lf->cnt[k];
        before[l] = m;
    }
    if (l < p.h || k == lf->n) {
        for (l = 0, i = K_SPCHEAD(&p)->root; l < p.h; l++) {
            k_spinner *in;
            if (K_SPBADIN(&p, i)) k_spc_corrupt(&p);
            in = K_SPINNER(&p, i);
            p.node[l] = i;
            p.pos[l] = in->n - 1;
            i = in->child[in->n - 1];
        }
        p.node[p.h] = i;
        if (K_SPBADLEAF(&p, i)) k_spc_corrupt(&p);
        lf = K_SPLEAF(&p, i);
        k = lf->n - 1;
        if (k < 0 || K_SPSUM(lf->idx[k], lf->cnt[k]) != len) return len;
        idx = lf->idx[k];
        k_spc_take(&p, k, cnt);
        return idx;
    }
    p.node[p.h] = i;
    p.pos[p.h] = k;
    idx = lf->idx[k];
    c = lf->cnt[k];
    if (c > cnt) {
        lf->idx[k] = K_SPSUM(idx, cnt);
        lf->cnt[k] = now = c - cnt;
        j = k + 1;
    } else if (lf->n > 1 || p.h == 0) {
        k_spc_close(&p, lf, k);
        now = 0;
        j = k;
    } else {
        k_spc_delete(&p, k);
        return idx;
    }
    for (l = p.h; l > 0; l--) {
        k_spinner *in = K_SPINNER(&p, p.node[l - 1]);
        int64_t e = p.pos[l - 1], mx = in->max[e], nm = mx;
        int64_t key = k_spc_key(&p, p.node[l], l == p.h);
        if (c == mx) {
            const int64_t *v = l == p.h ? lf->cnt : K_SPINNER(&p, p.node[l])->max;
            int64_t w = l == p.h ? lf->n : K_SPINNER(&p, p.node[l])->n;
            nm = before[l] > now ? before[l] : now;
            for (; j < w && nm < c; j++)
                if (v[j] > nm) nm = v[j];
        }
        if (in->key[e] == key && nm == mx) break;
        in->key[e] = key;
        in->max[e] = nm;
        c = mx;
        now = nm;
        j = e + 1;
    }
    return idx;
}

typedef struct {
    k_spleaf *lf, *nl;
    int64_t k, nk;
    k_spcpath *np;
} k_spcnear;

static void k_spc_near(k_spcpath *p, k_spcpath *q, int64_t idx, int64_t end, k_spcnear *s) {
    int64_t l;
    s->k = k_spc_find(p, idx);
    s->lf = K_SPLEAF(p, p->node[p->h]);
    s->nl = NULL;
    s->nk = -1;
    s->np = p;
    if (s->k + 1 < s->lf->n) {
        s->nl = s->lf;
        s->nk = s->k + 1;
        return;
    }
    for (l = p->h - 1; l >= 0 && p->pos[l] + 1 >= K_SPINNER(p, p->node[l])->n; l--) {}
    if (l < 0 || K_SPINNER(p, p->node[l])->key[p->pos[l] + 1] != end) return;
    q->hd = p->hd;
    q->base = p->base;
    q->n = p->n;
    q->top = p->top;
    q->at = p->at;
    q->h = p->h;
    memcpy(q->node, p->node, (size_t)(l + 1) * 8);
    memcpy(q->pos, p->pos, (size_t)(l + 1) * 8);
    for (q->pos[l]++; l < q->h; l++) {
        int64_t c = K_SPINNER(q, q->node[l])->child[q->pos[l]];
        if (l + 1 < q->h ? K_SPBADIN(q, c) : K_SPBADLEAF(q, c)) k_spc_corrupt(q);
        q->node[l + 1] = c;
        q->pos[l + 1] = 0;
    }
    s->np = q;
    s->nl = K_SPLEAF(q, q->node[q->h]);
    s->nk = 0;
}

static void k_spc_release(k_spcpath *p, k_spcnear *s, int64_t idx, int64_t cnt) {
    k_spleaf *lf = s->lf, *nl = s->nl;
    int64_t k = s->k, nk = s->nk;
    int prev = k >= 0 && K_SPSUM(lf->idx[k], lf->cnt[k]) == idx;
    int next = nl && idx + cnt == nl->idx[nk];
    if (prev) {
        int64_t c = lf->cnt[k], m = K_SPSUM(K_SPSUM(c, cnt), next ? nl->cnt[nk] : 0);
        lf->cnt[k] = m;
        if (next && nl == lf) k_spc_close(p, lf, nk);
        k_spc_fix(p, p->h, c, m);
        if (next && nl != lf) k_spc_delete(s->np, nk);
    } else if (next) {
        int64_t c = nl->cnt[nk];
        nl->idx[nk] = idx;
        nl->cnt[nk] = K_SPSUM(c, cnt);
        k_spc_fix(s->np, s->np->h, c, nl->cnt[nk]);
    } else {
        k_spc_insert(p, k + 1, idx, cnt);
    }
}

K_API void k_slice_pool_free(k_rref nodes, void *tree, int64_t idx, int64_t cnt,
                               const k_loc *at) {
    k_spcpath p, q;
    k_spcnear s;
    if (cnt <= 0) return;
    K_SPSTART(&p, tree, nodes, at);
    if (*p.n == 0) {
        /* Node 0 stays zero, the chain's end. */
        k_stack_check(p.base, K_SPAN_NODE);
        memset(p.base, 0, K_SPAN_NODE);
        *p.n = 1;
        *p.top = p.base + K_SPAN_NODE;
        p.hd->chain = 0;
        p.hd->height = 0;
        p.hd->root = k_spc_newnode(&p);
    }
    k_spc_near(&p, &q, idx, idx + cnt, &s);
    k_spc_release(&p, &s, idx, cnt);
}

K_API int64_t k_slice_pool_regrow(k_rref nodes, void *tree, int64_t len, int64_t idx,
                                    int64_t ol, int64_t cnt, const k_loc *at) {
    k_spcpath p, q;
    k_spcnear s;
    int64_t end = idx + ol;
    if (nodes.hdr->len == 0) {
        k_slice_pool_free(nodes, tree, idx, ol, at);
        return k_slice_pool_place(nodes, tree, len, cnt, at);
    }
    K_SPSTART(&p, tree, nodes, at);
    k_spc_near(&p, &q, idx, end, &s);
    if (s.nl && s.nl->idx[s.nk] == end &&
        (s.nl->cnt[s.nk] >= cnt - ol || K_SPSUM(end, s.nl->cnt[s.nk]) == len)) {
        k_spc_take(s.np, s.nk, cnt - ol);
        return idx;
    }
    k_spc_release(&p, &s, idx, ol);
    return k_slice_pool_place(nodes, tree, len, cnt, at);
}

/* slice_pool's trim: returns the complete pages inside every free span to
   the OS (k_discard_pages), which reads them back as zeros. `items` is the
   pool's array viewed as bytes and `elem` its element size, so the span
   (idx, cnt) covers bytes [idx * elem, (idx + cnt) * elem). Free spans never
   touch, since a free merges with its neighbours, so each span is whole: a
   page is kept only where it also holds a live element, at either end.

   The walk visits each node once, so a tree whose children lead back to
   nodes already seen is corrupt, as is a span outside the array; both abort
   before anything is discarded past them. Pages are discarded below the
   array's stack top only, so k_trim_memory's commit mark is not moved.
   0 means an OS request failed. */
K_API uint8_t k_slice_pool_trim(k_rref nodes, void *tree, sl_u8 items, int64_t elem,
                                  const k_loc *at) {
    k_spcpath p;
    uintptr_t page = (uintptr_t)k_page_size;
    int64_t count, visits = 0, l = 0;
    int ok = 1;
    if (nodes.hdr->len == 0 || items.len <= 0 || elem <= 0 || page == 0) return 1;
    count = items.len / elem;
    K_SPSTART(&p, tree, nodes, at);
    p.h = K_SPCHEAD(&p)->height;
    if (K_SPBADH(p.h)) k_spc_corrupt(&p);
    p.node[0] = K_SPCHEAD(&p)->root;
    p.pos[0] = 0;
    if (p.h ? K_SPBADIN(&p, p.node[0]) : K_SPBADLEAF(&p, p.node[0])) k_spc_corrupt(&p);
    while (l >= 0) {
        if (l == p.h) {
            k_spleaf *lf = K_SPLEAF(&p, p.node[l]);
            if (++visits >= *p.n) k_spc_corrupt(&p);
            for (int64_t k = 0; k < lf->n; k++) {
                int64_t idx = lf->idx[k], cnt = lf->cnt[k];
                if (idx < 0 || cnt <= 0 || idx > count || cnt > count - idx) k_spc_corrupt(&p);
                uintptr_t lo = (uintptr_t)items.data + (uintptr_t)(idx * elem);
                uintptr_t hi = (uintptr_t)items.data + (uintptr_t)((idx + cnt) * elem);
                uintptr_t start = (lo + page - 1) / page * page;
                uintptr_t end = hi / page * page;
                if (start < end && !k_discard_pages(start, (size_t)(end - start))) ok = 0;
            }
            l--;
            continue;
        }
        k_spinner *in = K_SPINNER(&p, p.node[l]);
        if (p.pos[l] == 0 && ++visits >= *p.n) k_spc_corrupt(&p);
        if (p.pos[l] >= in->n) {
            l--;
            continue;
        }
        int64_t c = in->child[p.pos[l]++];
        if (l + 1 < p.h ? K_SPBADIN(&p, c) : K_SPBADLEAF(&p, c)) k_spc_corrupt(&p);
        l++;
        p.node[l] = c;
        p.pos[l] = 0;
    }
    return (uint8_t)ok;
}

/* ============================================================================
 * Typed C -> K callback thread-affinity & re-entry gates and cross-thread
 * callback bridge (stdlib/ffi.k, klang.h).
 * ============================================================================ */

enum {
    K_CB_RT_OK = 0,
    K_CB_RT_ERR_WRONG_THREAD = -1,
    K_CB_RT_ERR_REENTRANT = -2,
    K_CB_RT_ERR_DEPTH_LIMIT = -3,
    K_CB_RT_ERR_INVALID = -4
};

enum {
    K_CB_RT_POLICY_NONREENTRANT = 0,
    K_CB_RT_POLICY_REENTRANT = 1
};

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    int32_t (*gate_enter)(uint64_t gate_id);
    void    (*gate_leave)(uint64_t gate_id);
    uint8_t (*is_owner_thread)(void);
    int32_t (*bridge_post)(uint64_t bridge_id, int32_t tag, const void *data, int64_t len);
} k_cb_rt_host_api;

#if defined(_WIN32)
static volatile LONG k_cb_owner_bound = 0;
static DWORD k_cb_owner_tid = 0;
#elif !defined(__wasi__)
static pthread_mutex_t k_cb_owner_mu = PTHREAD_MUTEX_INITIALIZER;
static int k_cb_owner_bound = 0;
static pthread_t k_cb_owner_tid;
#else
static int k_cb_owner_bound = 1;
#endif

static void k_cb_ensure_bound(void) {
#if defined(_WIN32)
    if (InterlockedCompareExchange(&k_cb_owner_bound, 0, 0) != 2) {
        if (InterlockedCompareExchange(&k_cb_owner_bound, 1, 0) == 0) {
            k_cb_owner_tid = GetCurrentThreadId();
            InterlockedExchange(&k_cb_owner_bound, 2);
        } else {
            while (InterlockedCompareExchange(&k_cb_owner_bound, 0, 0) != 2) Sleep(0);
        }
    }
#elif !defined(__wasi__)
    pthread_mutex_lock(&k_cb_owner_mu);
    if (!k_cb_owner_bound) {
        k_cb_owner_tid = pthread_self();
        k_cb_owner_bound = 1;
    }
    pthread_mutex_unlock(&k_cb_owner_mu);
#else
    k_cb_owner_bound = 1;
#endif
}

K_API void k_cb_bind_thread(void) {
#if defined(_WIN32)
    k_cb_owner_tid = GetCurrentThreadId();
    InterlockedExchange(&k_cb_owner_bound, 2);
#elif !defined(__wasi__)
    pthread_mutex_lock(&k_cb_owner_mu);
    k_cb_owner_tid = pthread_self();
    k_cb_owner_bound = 1;
    pthread_mutex_unlock(&k_cb_owner_mu);
#else
    k_cb_owner_bound = 1;
#endif
}

K_API uint8_t k_cb_is_owner_thread(void) {
    k_cb_ensure_bound();
#if defined(_WIN32)
    return GetCurrentThreadId() == k_cb_owner_tid ? 1u : 0u;
#elif !defined(__wasi__)
    pthread_mutex_lock(&k_cb_owner_mu);
    pthread_t owner = k_cb_owner_tid;
    pthread_mutex_unlock(&k_cb_owner_mu);
    return pthread_equal(pthread_self(), owner) ? 1u : 0u;
#else
    return 1u;
#endif
}

typedef struct {
    int32_t policy;
    int32_t max_depth;
    int32_t depth;
    int32_t rejected_thread;
    int32_t rejected_reentry;
#if defined(_WIN32)
    CRITICAL_SECTION mu;
#elif !defined(__wasi__)
    pthread_mutex_t mu;
#endif
} k_cb_gate;

static void k_cb_gate_lock(k_cb_gate *g) {
#if defined(_WIN32)
    EnterCriticalSection(&g->mu);
#elif !defined(__wasi__)
    pthread_mutex_lock(&g->mu);
#else
    (void)g;
#endif
}

static void k_cb_gate_unlock(k_cb_gate *g) {
#if defined(_WIN32)
    LeaveCriticalSection(&g->mu);
#elif !defined(__wasi__)
    pthread_mutex_unlock(&g->mu);
#else
    (void)g;
#endif
}

K_API uint64_t k_cb_gate_open(int32_t policy, int32_t max_depth) {
    k_cb_ensure_bound();
    k_cb_gate *g = (k_cb_gate *)calloc(1, sizeof(*g));
    if (!g) return 0;
    g->policy = (policy == K_CB_RT_POLICY_REENTRANT)
                    ? K_CB_RT_POLICY_REENTRANT
                    : K_CB_RT_POLICY_NONREENTRANT;
    if (g->policy == K_CB_RT_POLICY_NONREENTRANT) {
        g->max_depth = 1;
    } else {
        g->max_depth = max_depth > 0 ? max_depth : 16;
    }
#if defined(_WIN32)
    InitializeCriticalSection(&g->mu);
#elif !defined(__wasi__)
    pthread_mutex_init(&g->mu, NULL);
#endif
    return (uint64_t)(uintptr_t)g;
}

K_API void k_cb_gate_close(uint64_t token) {
    k_cb_gate *g = (k_cb_gate *)(uintptr_t)token;
    if (!g) return;
#if defined(_WIN32)
    DeleteCriticalSection(&g->mu);
#elif !defined(__wasi__)
    pthread_mutex_destroy(&g->mu);
#endif
    free(g);
}

K_API uint64_t k_cb_gate_id(uint64_t token) {
    return token;
}

K_API int32_t k_cb_gate_enter(uint64_t gate_id) {
    k_cb_gate *g = (k_cb_gate *)(uintptr_t)gate_id;
    if (!g) return K_CB_RT_ERR_INVALID;
    if (!k_cb_is_owner_thread()) {
        k_cb_gate_lock(g);
        g->rejected_thread++;
        k_cb_gate_unlock(g);
        return K_CB_RT_ERR_WRONG_THREAD;
    }
    k_cb_gate_lock(g);
    int32_t rc = K_CB_RT_OK;
    if (g->policy == K_CB_RT_POLICY_NONREENTRANT && g->depth > 0) {
        g->rejected_reentry++;
        rc = K_CB_RT_ERR_REENTRANT;
    } else if (g->depth >= g->max_depth) {
        g->rejected_reentry++;
        rc = K_CB_RT_ERR_DEPTH_LIMIT;
    } else {
        g->depth++;
    }
    k_cb_gate_unlock(g);
    return rc;
}

K_API void k_cb_gate_leave(uint64_t gate_id) {
    k_cb_gate *g = (k_cb_gate *)(uintptr_t)gate_id;
    if (!g) return;
    k_cb_gate_lock(g);
    if (g->depth > 0) g->depth--;
    k_cb_gate_unlock(g);
}

K_API int32_t k_cb_gate_depth(uint64_t token) {
    k_cb_gate *g = (k_cb_gate *)(uintptr_t)token;
    if (!g) return 0;
    k_cb_gate_lock(g);
    int32_t d = g->depth;
    k_cb_gate_unlock(g);
    return d;
}

K_API int32_t k_cb_gate_rejected_thread(uint64_t token) {
    k_cb_gate *g = (k_cb_gate *)(uintptr_t)token;
    if (!g) return 0;
    k_cb_gate_lock(g);
    int32_t n = g->rejected_thread;
    k_cb_gate_unlock(g);
    return n;
}

K_API int32_t k_cb_gate_rejected_reentry(uint64_t token) {
    k_cb_gate *g = (k_cb_gate *)(uintptr_t)token;
    if (!g) return 0;
    k_cb_gate_lock(g);
    int32_t n = g->rejected_reentry;
    k_cb_gate_unlock(g);
    return n;
}

K_API uint64_t k_cb_bridge_open(int64_t capacity) {
    return k_os_chan_open(capacity > 0 ? capacity : 64, 1048576);
}

K_API void k_cb_bridge_close(uint64_t id) {
    k_os_chan_close(id);
}

K_API void k_cb_bridge_release(uint64_t id) {
    k_os_chan_release(id);
}

K_API int32_t k_cb_bridge_post(uint64_t id, int32_t tag, const void *data, int64_t len) {
    if (!id || len < 0 || len > 1048572) return -1;
    if (len > 0 && !data) return -1;
    uint8_t *buf = (uint8_t *)malloc((size_t)(len + 4));
    if (!buf) return -1;
    uint32_t utag = (uint32_t)tag;
    buf[0] = (uint8_t)(utag & 0xFFu);
    buf[1] = (uint8_t)((utag >> 8) & 0xFFu);
    buf[2] = (uint8_t)((utag >> 16) & 0xFFu);
    buf[3] = (uint8_t)((utag >> 24) & 0xFFu);
    if (len > 0) memcpy(buf + 4, data, (size_t)len);
    return k_os_chan_try_send_owned(id, buf, len + 4);
}

K_API int32_t k_cb_bridge_try_recv(uint64_t id, int32_t *out_tag, k_rref out) {
    k_os_chan *ch = k_os_chan_lookup_ref(id);
    if (!ch) return -1;
    k_os_task_waker wake = { NULL, NULL };
    k_os_chan_chunk item = { NULL, 0 };
    int32_t status = 1;
    K_CHAN_LOCK(&ch->mu);
    if (ch->count == 0) {
        status = ch->closed ? -1 : 0;
    } else {
        item = ch->ring[ch->head];
        ch->ring[ch->head].data = NULL;
        ch->ring[ch->head].len = 0;
        ch->head = (ch->head + 1) % ch->cap;
        ch->count--;
        if (!ch->closed) k_os_chan_pop_waiter(ch, &ch->send_head, &ch->send_tail, &wake);
    }
    K_CHAN_UNLOCK(&ch->mu);
    if (wake.signal) k_os_chan_fire_wakers(ch, &wake, 1);
    if (status == 1) {
        if (item.len >= 4 && item.data) {
            uint32_t utag = (uint32_t)item.data[0] |
                            ((uint32_t)item.data[1] << 8) |
                            ((uint32_t)item.data[2] << 16) |
                            ((uint32_t)item.data[3] << 24);
            if (out_tag) *out_tag = (int32_t)utag;
            if (item.len > 4) k_bld_append(out, item.data + 4, item.len - 4);
        } else {
            if (out_tag) *out_tag = 0;
        }
        free(item.data);
    }
    k_os_chan_unref(ch);
    return status;
}

K_API uint64_t k_cb_bridge_wait_open(uint64_t id) {
    return k_os_chan_wait_open(id, 2);
}

K_API void k_cb_bridge_wait_discard(uint64_t token) {
    k_os_chan_wait_discard(token);
}

static const k_cb_rt_host_api k_cb_host_api_v1 = {
    1u,
    (uint32_t)sizeof(k_cb_rt_host_api),
    k_cb_gate_enter,
    k_cb_gate_leave,
    k_cb_is_owner_thread,
    k_cb_bridge_post
};

K_API uint64_t k_cb_host_api_ptr(void) {
    k_cb_ensure_bound();
    return (uint64_t)(uintptr_t)&k_cb_host_api_v1;
}

/* ---- Systems FFI: dlopen/dlsym, mutex/cond, atomics (stdlib/ffi.k) -------- */

static K_TLS char k_ffi_dlerr_buf[512];

static void k_ffi_set_dlerr(const char *msg) {
    if (!msg) { k_ffi_dlerr_buf[0] = 0; return; }
    size_t n = strlen(msg);
    if (n >= sizeof(k_ffi_dlerr_buf)) n = sizeof(k_ffi_dlerr_buf) - 1;
    memcpy(k_ffi_dlerr_buf, msg, n);
    k_ffi_dlerr_buf[n] = 0;
}

static int k_ffi_path_valid(sl_u8 path) {
    return path.len >= 0 && (path.len == 0 || (path.data != NULL && memchr(path.data, 0, (size_t)path.len) == NULL));
}

K_API uint64_t k_ffi_dlopen(sl_u8 path) {
    k_ffi_dlerr_buf[0] = 0;
#ifdef __wasi__
    (void)path;
    k_ffi_set_dlerr("dynamic loading is not supported on WASI");
    return 0;
#elif defined(_WIN32)
    if (!k_ffi_path_valid(path)) { k_ffi_set_dlerr("invalid library path"); return 0; }
    char *s = (char *)malloc((size_t)path.len + 1);
    if (!s) { k_ffi_set_dlerr("out of memory"); return 0; }
    if (path.len > 0) memcpy(s, path.data, (size_t)path.len);
    s[path.len] = 0;
    int wn = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    wchar_t *wide = wn > 0 ? (wchar_t *)malloc((size_t)wn * sizeof(wchar_t)) : NULL;
    if (!wide || MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, wide, wn) <= 0) {
        free(s); free(wide);
        k_ffi_set_dlerr("invalid UTF-8 library path");
        return 0;
    }
    free(s);
    int has_sep = 0;
    for (wchar_t *c = wide; *c; c++) {
        if (*c == L'/' || *c == L'\\') { *c = L'\\'; has_sep = 1; }
    }
#ifdef __TINYC__
    UINT prev_em = SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
#else
    DWORD prev_em = 0;
    SetThreadErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX, &prev_em);
#endif
    HMODULE h = has_sep ? LoadLibraryExW(wide, NULL, LOAD_WITH_ALTERED_SEARCH_PATH) : LoadLibraryW(wide);
    DWORD dl_err = h ? 0 : GetLastError();
#ifdef __TINYC__
    SetErrorMode(prev_em);
#else
    SetThreadErrorMode(prev_em, NULL);
#endif
    free(wide);
    if (!h) {
        char buf[128];
        snprintf(buf, sizeof buf, "Windows error %u", (unsigned)dl_err);
        k_ffi_set_dlerr(buf);
        return 0;
    }
    return (uint64_t)(uintptr_t)h;
#else
    if (!k_ffi_path_valid(path)) { k_ffi_set_dlerr("invalid library path"); return 0; }
    char *s = (char *)malloc((size_t)path.len + 1);
    if (!s) { k_ffi_set_dlerr("out of memory"); return 0; }
    if (path.len > 0) memcpy(s, path.data, (size_t)path.len);
    s[path.len] = 0;
    void *h = dlopen(s, RTLD_NOW | RTLD_LOCAL);
    free(s);
    if (!h) {
        const char *e = dlerror();
        k_ffi_set_dlerr(e ? e : "dlopen failed");
        return 0;
    }
    return (uint64_t)(uintptr_t)h;
#endif
}

K_API uint64_t k_ffi_dlopen_global(sl_u8 path) {
#if !defined(__wasi__) && !defined(_WIN32)
    k_ffi_dlerr_buf[0] = 0;
    if (!k_ffi_path_valid(path)) { k_ffi_set_dlerr("invalid library path"); return 0; }
    char *s = (char *)malloc((size_t)path.len + 1);
    if (!s) { k_ffi_set_dlerr("out of memory"); return 0; }
    if (path.len > 0) memcpy(s, path.data, (size_t)path.len);
    s[path.len] = 0;
    void *h = dlopen(s, RTLD_NOW | RTLD_GLOBAL);
    free(s);
    if (!h) {
        const char *e = dlerror();
        k_ffi_set_dlerr(e ? e : "dlopen failed");
        return 0;
    }
    return (uint64_t)(uintptr_t)h;
#else
    return k_ffi_dlopen(path);
#endif
}

K_API uint64_t k_ffi_dlsym(uint64_t handle, sl_u8 sym) {
    k_ffi_dlerr_buf[0] = 0;
    if (!handle || sym.len <= 0 || !k_ffi_path_valid(sym)) return 0;
#ifdef __wasi__
    (void)handle; (void)sym;
    return 0;
#elif defined(_WIN32)
    char *s = (char *)malloc((size_t)sym.len + 1);
    if (!s) return 0;
    memcpy(s, sym.data, (size_t)sym.len);
    s[sym.len] = 0;
    FARPROC f = GetProcAddress((HMODULE)(uintptr_t)handle, s);
    free(s);
    if (!f) {
        char buf[128];
        snprintf(buf, sizeof buf, "Windows error %u", (unsigned)GetLastError());
        k_ffi_set_dlerr(buf);
        return 0;
    }
    return (uint64_t)(uintptr_t)f;
#else
    char *s = (char *)malloc((size_t)sym.len + 1);
    if (!s) return 0;
    memcpy(s, sym.data, (size_t)sym.len);
    s[sym.len] = 0;
    (void)dlerror();
    void *f = dlsym((void *)(uintptr_t)handle, s);
    free(s);
    if (!f) {
        const char *e = dlerror();
        if (e) k_ffi_set_dlerr(e);
        return 0;
    }
    return (uint64_t)(uintptr_t)f;
#endif
}

K_API void k_ffi_dlclose(uint64_t handle) {
    if (!handle) return;
#ifdef __wasi__
    (void)handle;
#elif defined(_WIN32)
    FreeLibrary((HMODULE)(uintptr_t)handle);
#else
    dlclose((void *)(uintptr_t)handle);
#endif
}

K_API void k_ffi_dlerror(k_rref out) {
    if (k_ffi_dlerr_buf[0]) {
        k_bld_append(out, k_ffi_dlerr_buf, (int64_t)strlen(k_ffi_dlerr_buf));
    }
}

#ifdef __wasi__
K_API uint64_t k_ffi_mutex_new(void) { return 1; }
K_API void k_ffi_mutex_lock(uint64_t mu) { (void)mu; }
K_API void k_ffi_mutex_unlock(uint64_t mu) { (void)mu; }
K_API void k_ffi_mutex_free(uint64_t mu) { (void)mu; }
K_API uint64_t k_ffi_cond_new(void) { return 1; }
K_API void k_ffi_cond_wait(uint64_t cv, uint64_t mu) { (void)cv; (void)mu; }
K_API uint8_t k_ffi_cond_timedwait_ms(uint64_t cv, uint64_t mu, int64_t ms) { (void)cv; (void)mu; (void)ms; return 0; }
K_API void k_ffi_cond_signal(uint64_t cv) { (void)cv; }
K_API void k_ffi_cond_broadcast(uint64_t cv) { (void)cv; }
K_API void k_ffi_cond_free(uint64_t cv) { (void)cv; }
#elif defined(_WIN32)
K_API uint64_t k_ffi_mutex_new(void) {
    SRWLOCK *m = (SRWLOCK *)malloc(sizeof(SRWLOCK));
    if (!m) return 0;
    InitializeSRWLock(m);
    return (uint64_t)(uintptr_t)m;
}
K_API void k_ffi_mutex_lock(uint64_t mu) { if (mu) AcquireSRWLockExclusive((SRWLOCK *)(uintptr_t)mu); }
K_API void k_ffi_mutex_unlock(uint64_t mu) { if (mu) ReleaseSRWLockExclusive((SRWLOCK *)(uintptr_t)mu); }
K_API void k_ffi_mutex_free(uint64_t mu) { free((void *)(uintptr_t)mu); }
K_API uint64_t k_ffi_cond_new(void) {
    CONDITION_VARIABLE *c = (CONDITION_VARIABLE *)malloc(sizeof(CONDITION_VARIABLE));
    if (!c) return 0;
    InitializeConditionVariable(c);
    return (uint64_t)(uintptr_t)c;
}
K_API void k_ffi_cond_wait(uint64_t cv, uint64_t mu) {
    if (cv && mu) SleepConditionVariableSRW((CONDITION_VARIABLE *)(uintptr_t)cv, (SRWLOCK *)(uintptr_t)mu, INFINITE, 0);
}
K_API uint8_t k_ffi_cond_timedwait_ms(uint64_t cv, uint64_t mu, int64_t ms) {
    if (!cv || !mu) return 0;
    DWORD d = ms <= 0 ? 0 : (ms > 0x7FFFFFFF ? 0x7FFFFFFF : (DWORD)ms);
    return SleepConditionVariableSRW((CONDITION_VARIABLE *)(uintptr_t)cv, (SRWLOCK *)(uintptr_t)mu, d, 0) ? 1 : 0;
}
K_API void k_ffi_cond_signal(uint64_t cv) { if (cv) WakeConditionVariable((CONDITION_VARIABLE *)(uintptr_t)cv); }
K_API void k_ffi_cond_broadcast(uint64_t cv) { if (cv) WakeAllConditionVariable((CONDITION_VARIABLE *)(uintptr_t)cv); }
K_API void k_ffi_cond_free(uint64_t cv) { free((void *)(uintptr_t)cv); }
#else
K_API uint64_t k_ffi_mutex_new(void) {
    pthread_mutex_t *m = (pthread_mutex_t *)malloc(sizeof(pthread_mutex_t));
    if (!m) return 0;
    if (pthread_mutex_init(m, NULL) != 0) { free(m); return 0; }
    return (uint64_t)(uintptr_t)m;
}
K_API void k_ffi_mutex_lock(uint64_t mu) { if (mu) pthread_mutex_lock((pthread_mutex_t *)(uintptr_t)mu); }
K_API void k_ffi_mutex_unlock(uint64_t mu) { if (mu) pthread_mutex_unlock((pthread_mutex_t *)(uintptr_t)mu); }
K_API void k_ffi_mutex_free(uint64_t mu) {
    if (!mu) return;
    pthread_mutex_destroy((pthread_mutex_t *)(uintptr_t)mu);
    free((void *)(uintptr_t)mu);
}
K_API uint64_t k_ffi_cond_new(void) {
    pthread_cond_t *c = (pthread_cond_t *)malloc(sizeof(pthread_cond_t));
    if (!c) return 0;
#ifdef __linux__
    pthread_condattr_t attr;
    if (pthread_condattr_init(&attr) != 0) { free(c); return 0; }
    int rc = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
    if (rc == 0) rc = pthread_cond_init(c, &attr);
    pthread_condattr_destroy(&attr);
    if (rc != 0) { free(c); return 0; }
#else
    if (pthread_cond_init(c, NULL) != 0) { free(c); return 0; }
#endif
    return (uint64_t)(uintptr_t)c;
}
K_API void k_ffi_cond_wait(uint64_t cv, uint64_t mu) {
    if (cv && mu) pthread_cond_wait((pthread_cond_t *)(uintptr_t)cv, (pthread_mutex_t *)(uintptr_t)mu);
}
K_API uint8_t k_ffi_cond_timedwait_ms(uint64_t cv, uint64_t mu, int64_t ms) {
    if (!cv || !mu) return 0;
    int64_t wait_ms = ms > 0 ? ms : 0;
#ifdef __APPLE__
    struct timespec ts;
    ts.tv_sec = (time_t)(wait_ms / 1000);
    ts.tv_nsec = (long)((wait_ms % 1000) * 1000000);
    return pthread_cond_timedwait_relative_np((pthread_cond_t *)(uintptr_t)cv,
                                              (pthread_mutex_t *)(uintptr_t)mu, &ts) == 0 ? 1 : 0;
#else
    struct timespec ts = { 0, 0 };
#ifdef __linux__
    const clockid_t clk = CLOCK_MONOTONIC;
#else
    const clockid_t clk = CLOCK_REALTIME;
#endif
    if (clock_gettime(clk, &ts) != 0) return 0;
    ts.tv_sec += (time_t)(wait_ms / 1000);
    ts.tv_nsec += (long)((wait_ms % 1000) * 1000000);
    if (ts.tv_nsec >= 1000000000L) {
        ts.tv_sec++;
        ts.tv_nsec -= 1000000000L;
    }
    return pthread_cond_timedwait((pthread_cond_t *)(uintptr_t)cv, (pthread_mutex_t *)(uintptr_t)mu, &ts) == 0 ? 1 : 0;
#endif
}
K_API void k_ffi_cond_signal(uint64_t cv) { if (cv) pthread_cond_signal((pthread_cond_t *)(uintptr_t)cv); }
K_API void k_ffi_cond_broadcast(uint64_t cv) { if (cv) pthread_cond_broadcast((pthread_cond_t *)(uintptr_t)cv); }
K_API void k_ffi_cond_free(uint64_t cv) {
    if (!cv) return;
    pthread_cond_destroy((pthread_cond_t *)(uintptr_t)cv);
    free((void *)(uintptr_t)cv);
}
#endif

#if !defined(_MSC_VER) && !((defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__))
#if defined(_WIN32)
static SRWLOCK g_k_ffi_atomic_lock = SRWLOCK_INIT;
static void k_ffi_atomic_fb_lock(void) { k_win_spin_lock(&g_k_ffi_atomic_lock); }
static void k_ffi_atomic_fb_unlock(void) { k_win_spin_unlock(&g_k_ffi_atomic_lock); }
#elif !defined(__wasi__)
static pthread_mutex_t g_k_ffi_atomic_lock = PTHREAD_MUTEX_INITIALIZER;
static void k_ffi_atomic_fb_lock(void) { pthread_mutex_lock(&g_k_ffi_atomic_lock); }
static void k_ffi_atomic_fb_unlock(void) { pthread_mutex_unlock(&g_k_ffi_atomic_lock); }
#else
static void k_ffi_atomic_fb_lock(void) {}
static void k_ffi_atomic_fb_unlock(void) {}
#endif
#endif

K_API int64_t k_ffi_atomic_load_i64(uint64_t p) {
    if (!p) return 0;
#if defined(_MSC_VER)
    return _InterlockedCompareExchange64((volatile LONG64 *)(uintptr_t)p, 0, 0);
#elif (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    return __atomic_load_n((volatile int64_t *)(uintptr_t)p, __ATOMIC_SEQ_CST);
#else
    k_ffi_atomic_fb_lock();
    int64_t v = *(volatile int64_t *)(uintptr_t)p;
    k_ffi_atomic_fb_unlock();
    return v;
#endif
}
K_API void k_ffi_atomic_store_i64(uint64_t p, int64_t v) {
    if (!p) return;
#if defined(_MSC_VER)
    _InterlockedExchange64((volatile LONG64 *)(uintptr_t)p, (LONG64)v);
#elif (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    __atomic_store_n((volatile int64_t *)(uintptr_t)p, v, __ATOMIC_SEQ_CST);
#else
    k_ffi_atomic_fb_lock();
    *(volatile int64_t *)(uintptr_t)p = v;
    k_ffi_atomic_fb_unlock();
#endif
}
K_API int64_t k_ffi_atomic_add_i64(uint64_t p, int64_t delta) {
    if (!p) return 0;
#if defined(_MSC_VER)
    return _InterlockedExchangeAdd64((volatile LONG64 *)(uintptr_t)p, (LONG64)delta);
#elif (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    return __atomic_fetch_add((volatile int64_t *)(uintptr_t)p, delta, __ATOMIC_SEQ_CST);
#else
    k_ffi_atomic_fb_lock();
    volatile int64_t *vp = (volatile int64_t *)(uintptr_t)p;
    int64_t old = *vp;
    *vp = old + delta;
    k_ffi_atomic_fb_unlock();
    return old;
#endif
}
K_API uint8_t k_ffi_atomic_cas_i64(uint64_t p, int64_t expected, int64_t desired) {
    if (!p) return 0;
#if defined(_MSC_VER)
    return _InterlockedCompareExchange64((volatile LONG64 *)(uintptr_t)p, (LONG64)desired, (LONG64)expected) == (LONG64)expected ? 1 : 0;
#elif (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    int64_t exp = expected;
    return __atomic_compare_exchange_n((volatile int64_t *)(uintptr_t)p, &exp, desired, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST) ? 1 : 0;
#else
    k_ffi_atomic_fb_lock();
    volatile int64_t *vp = (volatile int64_t *)(uintptr_t)p;
    uint8_t ok = 0;
    if (*vp == expected) { *vp = desired; ok = 1; }
    k_ffi_atomic_fb_unlock();
    return ok;
#endif
}

typedef struct { void (*fn)(uint64_t); uint64_t arg; } k_ffi_raw_th_ctx;
#ifdef __wasi__
K_API uint64_t k_ffi_thread_spawn_raw(uint64_t fn_ptr, uint64_t arg) { (void)fn_ptr; (void)arg; return 0; }
K_API void k_ffi_thread_join_raw(uint64_t handle) { (void)handle; }
K_API void k_ffi_thread_detach_raw(uint64_t handle) { (void)handle; }
#elif defined(_WIN32)
static DWORD WINAPI k_ffi_raw_th_trampoline(LPVOID p) {
    k_ffi_raw_th_ctx c = *(k_ffi_raw_th_ctx *)p;
    free(p);
    c.fn(c.arg);
    return 0;
}
K_API uint64_t k_ffi_thread_spawn_raw(uint64_t fn_ptr, uint64_t arg) {
    if (!fn_ptr) return 0;
    k_ffi_raw_th_ctx *c = (k_ffi_raw_th_ctx *)malloc(sizeof(*c));
    if (!c) return 0;
    c->fn = (void (*)(uint64_t))(uintptr_t)fn_ptr;
    c->arg = arg;
    HANDLE h = CreateThread(NULL, 0, k_ffi_raw_th_trampoline, c, 0, NULL);
    if (!h) { free(c); return 0; }
    return (uint64_t)(uintptr_t)h;
}
K_API void k_ffi_thread_join_raw(uint64_t handle) {
    if (!handle) return;
    HANDLE h = (HANDLE)(uintptr_t)handle;
    WaitForSingleObject(h, INFINITE);
    CloseHandle(h);
}
K_API void k_ffi_thread_detach_raw(uint64_t handle) {
    if (!handle) return;
    CloseHandle((HANDLE)(uintptr_t)handle);
}
#else
static void *k_ffi_raw_th_trampoline(void *p) {
    k_ffi_raw_th_ctx c = *(k_ffi_raw_th_ctx *)p;
    free(p);
    c.fn(c.arg);
    return NULL;
}
K_API uint64_t k_ffi_thread_spawn_raw(uint64_t fn_ptr, uint64_t arg) {
    if (!fn_ptr) return 0;
    k_ffi_raw_th_ctx *c = (k_ffi_raw_th_ctx *)malloc(sizeof(*c));
    pthread_t *t = (pthread_t *)malloc(sizeof(*t));
    if (!c || !t) { free(c); free(t); return 0; }
    c->fn = (void (*)(uint64_t))(uintptr_t)fn_ptr;
    c->arg = arg;
    if (k_rt_fi("rt.os.ffi_thr_fail") || pthread_create(t, NULL, k_ffi_raw_th_trampoline, c) != 0) {
        free(c); free(t); return 0;
    }
    return (uint64_t)(uintptr_t)t;
}
K_API void k_ffi_thread_join_raw(uint64_t handle) {
    if (!handle) return;
    pthread_t *t = (pthread_t *)(uintptr_t)handle;
    pthread_join(*t, NULL);
    free(t);
}
K_API void k_ffi_thread_detach_raw(uint64_t handle) {
    if (!handle) return;
    pthread_t *t = (pthread_t *)(uintptr_t)handle;
    pthread_detach(*t);
    free(t);
}
#endif

static int64_t k_ffi_tid_counter = 0;
static K_TLS uint64_t k_ffi_tid_self = 0;
K_API uint64_t k_ffi_thread_id(void) {
    if (!k_ffi_tid_self) {
        k_ffi_tid_self = (uint64_t)(k_ffi_atomic_add_i64((uint64_t)(uintptr_t)&k_ffi_tid_counter, 1) + 1);
    }
    return k_ffi_tid_self;
}

K_API uint64_t k_ffi_fs_type_magic(sl_u8 path) {
#ifdef __linux__
    char buf[K_OS_PATH_MAX];
    if (k_os_native(path, buf) < 0) return 0;
    struct statfs info;
    memset(&info, 0, sizeof info);
    if (statfs(buf, &info) != 0) return 0;
    return (uint64_t)info.f_type;
#else
    (void)path;
    return 0;
#endif
}

/* Raw OS socket primitives for C-ABI networking providers (stdlib/net.k). */
#ifdef __wasi__
K_API uint8_t k_net_raw_valid(uint64_t raw) { (void)raw; return 0; }
K_API uint8_t k_net_raw_open(uint64_t raw) { (void)raw; return 0; }
K_API void k_net_raw_close(uint64_t raw) { (void)raw; }
K_API void k_net_raw_shutdown_read(uint64_t raw) { (void)raw; }
K_API uint8_t k_net_raw_shutdown_write(uint64_t raw) { (void)raw; return 0; }
K_API uint8_t k_net_raw_set_nonblock(uint64_t raw, uint8_t on) { (void)raw; (void)on; return 0; }
K_API uint8_t k_net_raw_set_nodelay(uint64_t raw, uint8_t on) { (void)raw; (void)on; return 0; }
K_API uint8_t k_net_raw_set_abortive(uint64_t raw) { (void)raw; return 0; }
K_API uint64_t k_net_raw_listen_loopback(int32_t port, int32_t backlog, uint32_t *out_port) { (void)port; (void)backlog; if (out_port) *out_port = 0; return ~(uint64_t)0; }
K_API uint64_t k_net_raw_accept(uint64_t raw_listener, int32_t *out_retry) { (void)raw_listener; if (out_retry) *out_retry = 0; return ~(uint64_t)0; }
K_API uint64_t k_net_raw_connect_loopback(int32_t port) { (void)port; return ~(uint64_t)0; }
K_API int32_t k_net_raw_poll(uint64_t raw, int32_t events, int32_t timeout_ms, int32_t *out_eintr) { (void)raw; (void)events; (void)timeout_ms; if (out_eintr) *out_eintr = 0; return -1; }
K_API int32_t k_net_raw_recv(uint64_t raw, uint64_t dst, int32_t cap, uint8_t peek, int32_t *out_err) { (void)raw; (void)dst; (void)cap; (void)peek; if (out_err) *out_err = 22; return -1; }
K_API int32_t k_net_raw_send(uint64_t raw, uint64_t src, int32_t len, int32_t *out_err) { (void)raw; (void)src; (void)len; if (out_err) *out_err = 22; return -1; }
K_API uint64_t k_net_cancelable_new(void) { return 0; }
K_API void k_net_cancelable_interrupt(uint64_t cr, uint64_t raw) { (void)cr; (void)raw; }
K_API int32_t k_net_cancelable_read(uint64_t cr, uint64_t raw, uint64_t dst, int32_t cap, int32_t *out_err) { (void)cr; (void)raw; (void)dst; (void)cap; if (out_err) *out_err = 22; return -1; }
K_API void k_net_cancelable_free(uint64_t cr) { (void)cr; }
K_API int32_t k_net_raw_errno(int32_t kind) { return kind == 1 ? 11 : 22; }
#elif defined(_WIN32)
typedef struct { HANDLE cancel_ev; HANDLE net_ev; } k_win_cancelable;
K_API uint8_t k_net_raw_valid(uint64_t raw) {
    return (k_ws_socket)raw != (k_ws_socket)~(uintptr_t)0 && raw <= (uint64_t)(~(uintptr_t)0) - 1 ? 1 : 0;
}
K_API uint8_t k_net_raw_open(uint64_t raw) {
    if (!k_ws_ensure_init() || !g_ws.getsockopt_fn || !k_net_raw_valid(raw)) return 0;
    int type = 0, sz = (int)sizeof type;
    return g_ws.getsockopt_fn((k_ws_socket)raw, K_WSA_SOL_SOCKET, 0x1008, (char *)&type, &sz) == 0 ? 1 : 0;
}
K_API void k_net_raw_close(uint64_t raw) {
    if (k_ws_ensure_init() && g_ws.closesocket_fn && k_net_raw_valid(raw))
        g_ws.closesocket_fn((k_ws_socket)raw);
}
K_API void k_net_raw_shutdown_read(uint64_t raw) {
    if (k_ws_ensure_init() && g_ws.shutdown_fn && k_net_raw_valid(raw))
        g_ws.shutdown_fn((k_ws_socket)raw, 0);
}
K_API uint8_t k_net_raw_shutdown_write(uint64_t raw) {
    if (!k_ws_ensure_init() || !g_ws.shutdown_fn || !k_net_raw_valid(raw)) return 0;
    return g_ws.shutdown_fn((k_ws_socket)raw, 1) == 0 ? 1 : 0;
}
K_API uint8_t k_net_raw_set_nonblock(uint64_t raw, uint8_t on) {
    if (!k_ws_ensure_init() || !g_ws.ioctlsocket_fn || !k_net_raw_valid(raw)) return 0;
    unsigned long v = on ? 1 : 0;
    return g_ws.ioctlsocket_fn((k_ws_socket)raw, K_WSA_FIONBIO, &v) == 0 ? 1 : 0;
}
K_API uint8_t k_net_raw_set_nodelay(uint64_t raw, uint8_t on) {
    if (!k_ws_ensure_init() || !g_ws.setsockopt_fn || !k_net_raw_valid(raw)) return 0;
    int v = on ? 1 : 0;
    return g_ws.setsockopt_fn((k_ws_socket)raw, 6 /*IPPROTO_TCP*/, 1 /*TCP_NODELAY*/, (const char *)&v, (int)sizeof v) == 0 ? 1 : 0;
}
K_API uint8_t k_net_raw_set_abortive(uint64_t raw) {
    if (!k_ws_ensure_init() || !g_ws.setsockopt_fn || !k_net_raw_valid(raw)) return 0;
    struct { uint16_t onoff; uint16_t linger; } lg = { 1, 0 };
    return g_ws.setsockopt_fn((k_ws_socket)raw, K_WSA_SOL_SOCKET, 0x0080 /*SO_LINGER*/, (const char *)&lg, (int)sizeof lg) == 0 ? 1 : 0;
}
K_API uint64_t k_net_raw_listen_loopback(int32_t port, int32_t backlog, uint32_t *out_port) {
    if (out_port) *out_port = 0;
    if (!k_ws_ensure_init() || port < 0 || port > 65535) return ~(uint64_t)0;
    k_ws_socket s = g_ws.socket_fn(2, 1, 6);
    if (s == (k_ws_socket)~(uintptr_t)0) return ~(uint64_t)0;
    if (!k_net_raw_set_nonblock((uint64_t)s, 1)) { g_ws.closesocket_fn(s); return ~(uint64_t)0; }
    k_ws_sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.family = 2;
    addr.addr = 0x0100007Fu;
    addr.port = g_ws.htons_fn((uint16_t)port);
    if (g_ws.bind_fn(s, &addr, (int)sizeof addr) != 0 || g_ws.listen_fn(s, backlog > 0 ? backlog : 1) != 0) {
        g_ws.closesocket_fn(s); return ~(uint64_t)0;
    }
    int alen = (int)sizeof addr;
    if (g_ws.getsockname_fn(s, &addr, &alen) != 0) { g_ws.closesocket_fn(s); return ~(uint64_t)0; }
    if (out_port) *out_port = (uint32_t)g_ws.ntohs_fn(addr.port);
    return (uint64_t)s;
}
K_API uint64_t k_net_raw_accept(uint64_t raw_listener, int32_t *out_retry) {
    if (out_retry) *out_retry = 0;
    if (!k_ws_ensure_init() || !k_net_raw_valid(raw_listener)) return ~(uint64_t)0;
    k_ws_socket cs = g_ws.accept_fn((k_ws_socket)raw_listener, NULL, NULL);
    if (cs == (k_ws_socket)~(uintptr_t)0) {
        int err = g_ws.getlasterror_fn ? g_ws.getlasterror_fn() : 0;
        if (out_retry && (err == K_WSA_EWOULDBLOCK || err == 10004 || err == 10054 || err == 10053)) *out_retry = 1;
        return ~(uint64_t)0;
    }
    return (uint64_t)cs;
}
K_API uint64_t k_net_raw_connect_loopback(int32_t port) {
    if (!k_ws_ensure_init() || port <= 0 || port > 65535) return ~(uint64_t)0;
    k_ws_socket s = g_ws.socket_fn(2, 1, 6);
    if (s == (k_ws_socket)~(uintptr_t)0) return ~(uint64_t)0;
    k_ws_sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.family = 2;
    addr.addr = 0x0100007Fu;
    addr.port = g_ws.htons_fn((uint16_t)port);
    if (g_ws.connect_fn(s, &addr, (int)sizeof addr) != 0) { g_ws.closesocket_fn(s); return ~(uint64_t)0; }
    return (uint64_t)s;
}
K_API int32_t k_net_raw_poll(uint64_t raw, int32_t events, int32_t timeout_ms, int32_t *out_eintr) {
    if (out_eintr) *out_eintr = 0;
    if (!k_ws_ensure_init() || !g_ws.select_fn || !k_net_raw_valid(raw)) return -1;
    k_ws_fd_set rfds, wfds, efds;
    rfds.fd_count = (events & 1) ? 1 : 0; rfds.fd_array[0] = (k_ws_socket)raw;
    wfds.fd_count = (events & 2) ? 1 : 0; wfds.fd_array[0] = (k_ws_socket)raw;
    efds.fd_count = 1; efds.fd_array[0] = (k_ws_socket)raw;
    k_ws_timeval tv;
    int ms = timeout_ms < 0 ? 0 : timeout_ms;
    tv.tv_sec = ms / 1000; tv.tv_usec = (ms % 1000) * 1000;
    int r = g_ws.select_fn(0, (events & 1) ? &rfds : NULL, (events & 2) ? &wfds : NULL, &efds, timeout_ms < 0 ? NULL : &tv);
    if (r < 0 && out_eintr && g_ws.getlasterror_fn && g_ws.getlasterror_fn() == 10004) *out_eintr = 1;
    return r;
}
K_API int32_t k_net_raw_recv(uint64_t raw, uint64_t dst, int32_t cap, uint8_t peek, int32_t *out_err) {
    if (out_err) *out_err = 0;
    if (!k_ws_ensure_init() || !k_net_raw_valid(raw)) { if (out_err) *out_err = 10022; return -1; }
    int n = g_ws.recv_fn((k_ws_socket)raw, (char *)(uintptr_t)dst, cap, peek ? 2 /*MSG_PEEK*/ : 0);
    if (n >= 0) return n;
    int err = g_ws.getlasterror_fn ? g_ws.getlasterror_fn() : 10022;
    if (out_err) *out_err = err;
    if (err == 10004) return -3;
    if (err == K_WSA_EWOULDBLOCK) return -2;
    return -1;
}
K_API int32_t k_net_raw_send(uint64_t raw, uint64_t src, int32_t len, int32_t *out_err) {
    if (out_err) *out_err = 0;
    if (!k_ws_ensure_init() || !k_net_raw_valid(raw)) { if (out_err) *out_err = 10022; return -1; }
    int n = g_ws.send_fn((k_ws_socket)raw, (const char *)(uintptr_t)src, len, 0);
    if (n >= 0) return n;
    int err = g_ws.getlasterror_fn ? g_ws.getlasterror_fn() : 10022;
    if (out_err) *out_err = err;
    if (err == 10004) return -3;
    if (err == K_WSA_EWOULDBLOCK) return -2;
    return -1;
}
K_API uint64_t k_net_cancelable_new(void) {
    if (!k_ws_ensure_init()) return 0;
    k_win_cancelable *cr = (k_win_cancelable *)calloc(1, sizeof(*cr));
    if (!cr) return 0;
    cr->cancel_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
    cr->net_ev = g_ws.wsa_create_event_fn ? g_ws.wsa_create_event_fn() : NULL;
    return (uint64_t)(uintptr_t)cr;
}
K_API void k_net_cancelable_interrupt(uint64_t cr_u, uint64_t raw) {
    k_win_cancelable *cr = (k_win_cancelable *)(uintptr_t)cr_u;
    if (cr && cr->cancel_ev) SetEvent(cr->cancel_ev);
    k_net_raw_shutdown_read(raw);
}
K_API int32_t k_net_cancelable_read(uint64_t cr_u, uint64_t raw, uint64_t dst, int32_t cap, int32_t *out_err) {
    if (out_err) *out_err = 0;
    k_win_cancelable *cr = (k_win_cancelable *)(uintptr_t)cr_u;
    if (!cr || !cr->cancel_ev || !cr->net_ev || !g_ws.wsa_event_select_fn || !g_ws.wsa_enum_events_fn) {
        int32_t n;
        do { n = k_net_raw_recv(raw, dst, cap, 0, out_err); } while (n == -3);
        return n < 0 ? -1 : n;
    }
    k_ws_socket fd = (k_ws_socket)raw;
    if (g_ws.wsa_event_select_fn(fd, cr->net_ev, K_WSA_FD_READ | K_WSA_FD_CLOSE) != 0) {
        if (out_err && g_ws.getlasterror_fn) *out_err = g_ws.getlasterror_fn();
        return -1;
    }
    int saw_close = 0, close_err = 0;
    for (;;) {
        if (WaitForSingleObject(cr->cancel_ev, 0) == WAIT_OBJECT_0) {
            if (out_err) *out_err = 10053; /* WSAECONNABORTED */
            return -1;
        }
        int n = g_ws.recv_fn(fd, (char *)(uintptr_t)dst, cap, 0);
        if (n >= 0) return n;
        int err = g_ws.getlasterror_fn ? g_ws.getlasterror_fn() : 10022;
        if (err == 10004) continue;
        if (err != K_WSA_EWOULDBLOCK) { if (out_err) *out_err = err; return -1; }
        int fi_cerr = k_rt_fi("rt.os.win_cr_close_err");
        if (saw_close || fi_cerr || k_rt_fi("rt.os.win_cr_saw_close")) {
            if (close_err || fi_cerr) { if (out_err) *out_err = close_err ? close_err : 10054; return -1; }
            return 0;
        }
        HANDLE evs[2] = { cr->cancel_ev, cr->net_ev };
        DWORD w = WaitForMultipleObjects(2, evs, FALSE, INFINITE);
        if (w == WAIT_OBJECT_0) { if (out_err) *out_err = 10053; return -1; }
        if (w != WAIT_OBJECT_0 + 1) { if (out_err && g_ws.getlasterror_fn) *out_err = g_ws.getlasterror_fn(); return -1; }
        k_ws_network_events ne;
        memset(&ne, 0, sizeof ne);
        if (g_ws.wsa_enum_events_fn(fd, cr->net_ev, &ne) == 0 && (ne.lNetworkEvents & K_WSA_FD_CLOSE)) {
            saw_close = 1;
            close_err = ne.iErrorCode[5]; /* FD_CLOSE_BIT */
        }
    }
}
K_API void k_net_cancelable_free(uint64_t cr_u) {
    k_win_cancelable *cr = (k_win_cancelable *)(uintptr_t)cr_u;
    if (!cr) return;
    if (cr->cancel_ev) CloseHandle(cr->cancel_ev);
    if (cr->net_ev && g_ws.wsa_close_event_fn) g_ws.wsa_close_event_fn(cr->net_ev);
    free(cr);
}
K_API int32_t k_net_raw_errno(int32_t kind) { return kind == 1 ? 10055 /*WSAENOBUFS*/ : 10022 /*WSAEINVAL*/; }
#else
K_API uint8_t k_net_raw_valid(uint64_t raw) { return raw <= (uint64_t)INT_MAX ? 1 : 0; }
K_API uint8_t k_net_raw_open(uint64_t raw) {
    if (raw > (uint64_t)INT_MAX) return 0;
    int type = 0; socklen_t sz = sizeof type;
    return getsockopt((int)raw, SOL_SOCKET, SO_TYPE, &type, &sz) == 0 ? 1 : 0;
}
K_API void k_net_raw_close(uint64_t raw) { if (raw <= (uint64_t)INT_MAX) close((int)raw); }
K_API void k_net_raw_shutdown_read(uint64_t raw) { if (raw <= (uint64_t)INT_MAX) shutdown((int)raw, SHUT_RD); }
K_API uint8_t k_net_raw_shutdown_write(uint64_t raw) {
    return raw <= (uint64_t)INT_MAX && shutdown((int)raw, SHUT_WR) == 0 ? 1 : 0;
}
K_API uint8_t k_net_raw_set_nonblock(uint64_t raw, uint8_t on) {
    if (raw > (uint64_t)INT_MAX) return 0;
    int fl = fcntl((int)raw, F_GETFL);
    if (fl < 0) return 0;
    return fcntl((int)raw, F_SETFL, on ? (fl | O_NONBLOCK) : (fl & ~O_NONBLOCK)) == 0 ? 1 : 0;
}
K_API uint8_t k_net_raw_set_nodelay(uint64_t raw, uint8_t on) {
    if (raw > (uint64_t)INT_MAX) return 0;
    int fd = (int)raw, v = on ? 1 : 0;
#ifdef SO_NOSIGPIPE
    if (on && setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &v, sizeof v) != 0) return 0;
#endif
    return setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &v, sizeof v) == 0 ? 1 : 0;
}
K_API uint8_t k_net_raw_set_abortive(uint64_t raw) {
    if (raw > (uint64_t)INT_MAX) return 0;
    struct linger lg; lg.l_onoff = 1; lg.l_linger = 0;
    return setsockopt((int)raw, SOL_SOCKET, SO_LINGER, &lg, sizeof lg) == 0 ? 1 : 0;
}
K_API uint64_t k_net_raw_listen_loopback(int32_t port, int32_t backlog, uint32_t *out_port) {
    if (out_port) *out_port = 0;
    if (port < 0 || port > 65535) return ~(uint64_t)0;
    int fd = k_net_socket_cloexec(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (fd < 0) return ~(uint64_t)0;
    if (!k_net_raw_set_nonblock((uint64_t)fd, 1)) { close(fd); return ~(uint64_t)0; }
#ifdef __linux__
    int reuse = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof reuse) != 0) { close(fd); return ~(uint64_t)0; }
#endif
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = htons((uint16_t)port);
    if (bind(fd, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(fd, backlog > 0 ? backlog : 1) != 0) {
        close(fd); return ~(uint64_t)0;
    }
    socklen_t alen = sizeof addr;
    if (getsockname(fd, (struct sockaddr *)&addr, &alen) != 0) { close(fd); return ~(uint64_t)0; }
    if (out_port) *out_port = (uint32_t)ntohs(addr.sin_port);
    return (uint64_t)fd;
}
K_API uint64_t k_net_raw_accept(uint64_t raw_listener, int32_t *out_retry) {
    if (out_retry) *out_retry = 0;
    if (raw_listener > (uint64_t)INT_MAX) return ~(uint64_t)0;
    int cfd = k_net_accept_cloexec((int)raw_listener);
    if (cfd < 0) {
        int e = errno;
        if (out_retry && (e == EAGAIN || e == EWOULDBLOCK || e == EINTR || e == ECONNABORTED)) *out_retry = 1;
        return ~(uint64_t)0;
    }
    return (uint64_t)cfd;
}
K_API uint64_t k_net_raw_connect_loopback(int32_t port) {
    if (port <= 0 || port > 65535) return ~(uint64_t)0;
    int fd = k_net_socket_cloexec(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (fd < 0) return ~(uint64_t)0;
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = htons((uint16_t)port);
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) { close(fd); return ~(uint64_t)0; }
    return (uint64_t)fd;
}
K_API int32_t k_net_raw_poll(uint64_t raw, int32_t events, int32_t timeout_ms, int32_t *out_eintr) {
    if (out_eintr) *out_eintr = 0;
    if (raw > (uint64_t)INT_MAX) return -1;
    struct pollfd pfd;
    pfd.fd = (int)raw;
    pfd.events = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
    pfd.revents = 0;
    int r = poll(&pfd, 1, timeout_ms);
    if (r < 0 && out_eintr && errno == EINTR) *out_eintr = 1;
    return r;
}
K_API int32_t k_net_raw_recv(uint64_t raw, uint64_t dst, int32_t cap, uint8_t peek, int32_t *out_err) {
    if (out_err) *out_err = 0;
    if (raw > (uint64_t)INT_MAX || cap <= 0 || !dst) { if (out_err) *out_err = EINVAL; return -1; }
    ssize_t n = recv((int)raw, (void *)(uintptr_t)dst, (size_t)cap, peek ? MSG_PEEK : 0);
    if (n >= 0) return (int32_t)n;
    int e = errno;
    if (out_err) *out_err = e;
    if (e == EINTR) return -3;
    if (e == EAGAIN || e == EWOULDBLOCK) return -2;
    return -1;
}
K_API int32_t k_net_raw_send(uint64_t raw, uint64_t src, int32_t len, int32_t *out_err) {
    if (out_err) *out_err = 0;
    if (raw > (uint64_t)INT_MAX || len < 0 || (len > 0 && !src)) { if (out_err) *out_err = EINVAL; return -1; }
    int flags = 0;
#ifdef MSG_NOSIGNAL
    flags |= MSG_NOSIGNAL;
#endif
    ssize_t n = send((int)raw, (const void *)(uintptr_t)src, (size_t)len, flags);
    if (n >= 0) return (int32_t)n;
    int e = errno;
    if (out_err) *out_err = e;
    if (e == EINTR) return -3;
    if (e == EAGAIN || e == EWOULDBLOCK) return -2;
    return -1;
}
K_API uint64_t k_net_cancelable_new(void) { return 1; }
K_API void k_net_cancelable_interrupt(uint64_t cr, uint64_t raw) { (void)cr; k_net_raw_shutdown_read(raw); }
K_API int32_t k_net_cancelable_read(uint64_t cr, uint64_t raw, uint64_t dst, int32_t cap, int32_t *out_err) {
    (void)cr;
    int32_t n;
    do { n = k_net_raw_recv(raw, dst, cap, 0, out_err); } while (n == -3);
    return n < 0 ? -1 : n;
}
K_API void k_net_cancelable_free(uint64_t cr) { (void)cr; }
K_API int32_t k_net_raw_errno(int32_t kind) { return kind == 1 ? EAGAIN : EINVAL; }
#endif

/* Hardware-accelerated constant-time AES-128 block encryption (AES-NI / ARMv8 Crypto CE).
   Returns 1 if hardware AES executed, 0 to fall back to constant-time software AES in K. */
static inline void k_crypto_wipe(void *p, size_t n) {
    volatile uint8_t *vp = (volatile uint8_t *)p;
    for (size_t i = 0; i < n; i++) vp[i] = 0;
}

#if !defined(__TINYC__) && (defined(__x86_64__) || defined(_M_X64))
#include <wmmintrin.h>
#if defined(__GNUC__) || defined(__clang__)
static __attribute__((target("aes"))) void k_aes128_enc_ni(const uint8_t *rk, const uint8_t *src, uint8_t *dst) {
    __m128i s = _mm_loadu_si128((const __m128i *)src);
    s = _mm_xor_si128(s, _mm_loadu_si128((const __m128i *)rk));
    for (int r = 1; r < 10; r++) {
        s = _mm_aesenc_si128(s, _mm_loadu_si128((const __m128i *)(rk + r * 16)));
    }
    s = _mm_aesenclast_si128(s, _mm_loadu_si128((const __m128i *)(rk + 160)));
    _mm_storeu_si128((__m128i *)dst, s);
}
static __attribute__((target("aes"))) void k_aes128_ctr_ni(const uint8_t *rk, const uint8_t *nonce12, uint32_t ctr,
                                                           const uint8_t *src, uint8_t *dst, int64_t len) {
#else
static void k_aes128_enc_ni(const uint8_t *rk, const uint8_t *src, uint8_t *dst) {
    __m128i s = _mm_loadu_si128((const __m128i *)src);
    s = _mm_xor_si128(s, _mm_loadu_si128((const __m128i *)rk));
    for (int r = 1; r < 10; r++) {
        s = _mm_aesenc_si128(s, _mm_loadu_si128((const __m128i *)(rk + r * 16)));
    }
    s = _mm_aesenclast_si128(s, _mm_loadu_si128((const __m128i *)(rk + 160)));
    _mm_storeu_si128((__m128i *)dst, s);
}
static void k_aes128_ctr_ni(const uint8_t *rk, const uint8_t *nonce12, uint32_t ctr,
                            const uint8_t *src, uint8_t *dst, int64_t len) {
#endif
    __m128i k0 = _mm_loadu_si128((const __m128i *)(rk + 0)),   k1 = _mm_loadu_si128((const __m128i *)(rk + 16)),
            k2 = _mm_loadu_si128((const __m128i *)(rk + 32)),  k3 = _mm_loadu_si128((const __m128i *)(rk + 48)),
            k4 = _mm_loadu_si128((const __m128i *)(rk + 64)),  k5 = _mm_loadu_si128((const __m128i *)(rk + 80)),
            k6 = _mm_loadu_si128((const __m128i *)(rk + 96)),  k7 = _mm_loadu_si128((const __m128i *)(rk + 112)),
            k8 = _mm_loadu_si128((const __m128i *)(rk + 128)), k9 = _mm_loadu_si128((const __m128i *)(rk + 144)),
            k10 = _mm_loadu_si128((const __m128i *)(rk + 160));
    uint8_t cb[64];
    for (int j = 0; j < 4; j++) memcpy(cb + j * 16, nonce12, 12);
    int64_t pos = 0;
    while (pos + 64 <= len) {
        for (int j = 0; j < 4; j++) {
            uint32_t c = ctr + (uint32_t)j;
            cb[j * 16 + 12] = (uint8_t)(c >> 24); cb[j * 16 + 13] = (uint8_t)(c >> 16);
            cb[j * 16 + 14] = (uint8_t)(c >> 8);  cb[j * 16 + 15] = (uint8_t)c;
        }
        ctr += 4;
        __m128i s0 = _mm_xor_si128(_mm_loadu_si128((const __m128i *)(cb + 0)),  k0);
        __m128i s1 = _mm_xor_si128(_mm_loadu_si128((const __m128i *)(cb + 16)), k0);
        __m128i s2 = _mm_xor_si128(_mm_loadu_si128((const __m128i *)(cb + 32)), k0);
        __m128i s3 = _mm_xor_si128(_mm_loadu_si128((const __m128i *)(cb + 48)), k0);
#define K_NI4(k) do { s0 = _mm_aesenc_si128(s0, (k)); s1 = _mm_aesenc_si128(s1, (k)); \
                      s2 = _mm_aesenc_si128(s2, (k)); s3 = _mm_aesenc_si128(s3, (k)); } while (0)
        K_NI4(k1); K_NI4(k2); K_NI4(k3); K_NI4(k4); K_NI4(k5); K_NI4(k6); K_NI4(k7); K_NI4(k8); K_NI4(k9);
#undef K_NI4
        s0 = _mm_aesenclast_si128(s0, k10); s1 = _mm_aesenclast_si128(s1, k10);
        s2 = _mm_aesenclast_si128(s2, k10); s3 = _mm_aesenclast_si128(s3, k10);
        _mm_storeu_si128((__m128i *)(dst + pos + 0),  _mm_xor_si128(s0, _mm_loadu_si128((const __m128i *)(src + pos + 0))));
        _mm_storeu_si128((__m128i *)(dst + pos + 16), _mm_xor_si128(s1, _mm_loadu_si128((const __m128i *)(src + pos + 16))));
        _mm_storeu_si128((__m128i *)(dst + pos + 32), _mm_xor_si128(s2, _mm_loadu_si128((const __m128i *)(src + pos + 32))));
        _mm_storeu_si128((__m128i *)(dst + pos + 48), _mm_xor_si128(s3, _mm_loadu_si128((const __m128i *)(src + pos + 48))));
        pos += 64;
    }
    while (pos < len) {
        cb[12] = (uint8_t)(ctr >> 24); cb[13] = (uint8_t)(ctr >> 16);
        cb[14] = (uint8_t)(ctr >> 8);  cb[15] = (uint8_t)ctr;
        ctr += 1;
        __m128i s = _mm_xor_si128(_mm_loadu_si128((const __m128i *)cb), k0);
        s = _mm_aesenc_si128(s, k1); s = _mm_aesenc_si128(s, k2); s = _mm_aesenc_si128(s, k3);
        s = _mm_aesenc_si128(s, k4); s = _mm_aesenc_si128(s, k5); s = _mm_aesenc_si128(s, k6);
        s = _mm_aesenc_si128(s, k7); s = _mm_aesenc_si128(s, k8); s = _mm_aesenc_si128(s, k9);
        s = _mm_aesenclast_si128(s, k10);
        if (pos + 16 <= len) {
            _mm_storeu_si128((__m128i *)(dst + pos), _mm_xor_si128(s, _mm_loadu_si128((const __m128i *)(src + pos))));
            pos += 16;
        } else {
            uint8_t ks[16];
            _mm_storeu_si128((__m128i *)ks, s);
            for (int64_t i = 0; pos + i < len; i++) dst[pos + i] = (uint8_t)(src[pos + i] ^ ks[i]);
            k_crypto_wipe(ks, sizeof ks);
            pos = len;
        }
    }
    k_crypto_wipe(cb, sizeof cb);
}
static int k_cpu_has_aesni(void) {
#ifdef _WIN32
    static volatile LONG cached = -1;
    LONG v = InterlockedCompareExchange(&cached, -1, -1);
    if (v >= 0) return (int)v;
    int r[4];
    __cpuid(r, 1);
    LONG res = (LONG)((r[2] >> 25) & 1);
    InterlockedExchange(&cached, res);
    return (int)res;
#else
    static int cached = -1;
    int v = __atomic_load_n(&cached, __ATOMIC_RELAXED);
    if (v >= 0) return v;
    unsigned a, b, c, d;
    int res = (__get_cpuid(1, &a, &b, &c, &d) && ((c >> 25) & 1)) ? 1 : 0;
    __atomic_store_n(&cached, res, __ATOMIC_RELAXED);
    return res;
#endif
}
static int k_cpu_has_pclmul(void) {
#ifdef _WIN32
    static volatile LONG cached = -1;
    LONG v = InterlockedCompareExchange(&cached, -1, -1);
    if (v >= 0) return (int)v;
    int r[4];
    __cpuid(r, 1);
    LONG res = (LONG)((r[2] >> 1) & 1);
    InterlockedExchange(&cached, res);
    return (int)res;
#else
    static int cached = -1;
    int v = __atomic_load_n(&cached, __ATOMIC_RELAXED);
    if (v >= 0) return v;
    unsigned a, b, c, d;
    int res = (__get_cpuid(1, &a, &b, &c, &d) && ((c >> 1) & 1)) ? 1 : 0;
    __atomic_store_n(&cached, res, __ATOMIC_RELAXED);
    return res;
#endif
}
#if defined(__GNUC__) || defined(__clang__)
static __attribute__((target("pclmul"))) void k_ghash_clmul64(uint64_t a, uint64_t b, uint64_t *hi, uint64_t *lo) {
    __m128i va = _mm_cvtsi64_si128((long long)a);
    __m128i vb = _mm_cvtsi64_si128((long long)b);
    __m128i p = _mm_clmulepi64_si128(va, vb, 0x00);
    *lo = (uint64_t)_mm_cvtsi128_si64(p);
    *hi = (uint64_t)_mm_cvtsi128_si64(_mm_srli_si128(p, 8));
}
#else
static void k_ghash_clmul64(uint64_t a, uint64_t b, uint64_t *hi, uint64_t *lo) {
    __m128i va = _mm_cvtsi64_si128((long long)a);
    __m128i vb = _mm_cvtsi64_si128((long long)b);
    __m128i p = _mm_clmulepi64_si128(va, vb, 0x00);
    *lo = (uint64_t)_mm_cvtsi128_si64(p);
    *hi = (uint64_t)_mm_cvtsi128_si64(_mm_srli_si128(p, 8));
}
#endif
#elif !defined(__TINYC__) && defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && \
      (defined(__ARM_FEATURE_AES) || defined(__ARM_FEATURE_CRYPTO))
static void k_aes128_enc_arm64(const uint8_t *rk, const uint8_t *src, uint8_t *dst) {
    uint8x16_t s = vld1q_u8(src);
    for (int r = 0; r < 9; r++) {
        s = vaeseq_u8(s, vld1q_u8(rk + r * 16));
        s = vaesmcq_u8(s);
    }
    s = vaeseq_u8(s, vld1q_u8(rk + 9 * 16));
    s = veorq_u8(s, vld1q_u8(rk + 10 * 16));
    vst1q_u8(dst, s);
}
static void k_aes128_ctr_arm64(const uint8_t *rk, const uint8_t *nonce12, uint32_t ctr,
                               const uint8_t *src, uint8_t *dst, int64_t len) {
    uint8x16_t k0 = vld1q_u8(rk + 0),   k1 = vld1q_u8(rk + 16),  k2 = vld1q_u8(rk + 32),
               k3 = vld1q_u8(rk + 48),  k4 = vld1q_u8(rk + 64),  k5 = vld1q_u8(rk + 80),
               k6 = vld1q_u8(rk + 96),  k7 = vld1q_u8(rk + 112), k8 = vld1q_u8(rk + 128),
               k9 = vld1q_u8(rk + 144), k10 = vld1q_u8(rk + 160);
    uint8_t cb[64];
    for (int j = 0; j < 4; j++) memcpy(cb + j * 16, nonce12, 12);
    int64_t pos = 0;
    while (pos + 64 <= len) {
        for (int j = 0; j < 4; j++) {
            uint32_t c = ctr + (uint32_t)j;
            cb[j * 16 + 12] = (uint8_t)(c >> 24); cb[j * 16 + 13] = (uint8_t)(c >> 16);
            cb[j * 16 + 14] = (uint8_t)(c >> 8);  cb[j * 16 + 15] = (uint8_t)c;
        }
        ctr += 4;
        uint8x16_t s0 = vld1q_u8(cb + 0),  s1 = vld1q_u8(cb + 16),
                   s2 = vld1q_u8(cb + 32), s3 = vld1q_u8(cb + 48);
#define K_ARM4(k) do { s0 = vaesmcq_u8(vaeseq_u8(s0, (k))); s1 = vaesmcq_u8(vaeseq_u8(s1, (k))); \
                       s2 = vaesmcq_u8(vaeseq_u8(s2, (k))); s3 = vaesmcq_u8(vaeseq_u8(s3, (k))); } while (0)
        K_ARM4(k0); K_ARM4(k1); K_ARM4(k2); K_ARM4(k3); K_ARM4(k4);
        K_ARM4(k5); K_ARM4(k6); K_ARM4(k7); K_ARM4(k8);
#undef K_ARM4
        s0 = veorq_u8(vaeseq_u8(s0, k9), k10); s1 = veorq_u8(vaeseq_u8(s1, k9), k10);
        s2 = veorq_u8(vaeseq_u8(s2, k9), k10); s3 = veorq_u8(vaeseq_u8(s3, k9), k10);
        vst1q_u8(dst + pos + 0,  veorq_u8(s0, vld1q_u8(src + pos + 0)));
        vst1q_u8(dst + pos + 16, veorq_u8(s1, vld1q_u8(src + pos + 16)));
        vst1q_u8(dst + pos + 32, veorq_u8(s2, vld1q_u8(src + pos + 32)));
        vst1q_u8(dst + pos + 48, veorq_u8(s3, vld1q_u8(src + pos + 48)));
        pos += 64;
    }
    while (pos < len) {
        cb[12] = (uint8_t)(ctr >> 24); cb[13] = (uint8_t)(ctr >> 16);
        cb[14] = (uint8_t)(ctr >> 8);  cb[15] = (uint8_t)ctr;
        ctr += 1;
        uint8x16_t s = vld1q_u8(cb);
        s = vaesmcq_u8(vaeseq_u8(s, k0)); s = vaesmcq_u8(vaeseq_u8(s, k1));
        s = vaesmcq_u8(vaeseq_u8(s, k2)); s = vaesmcq_u8(vaeseq_u8(s, k3));
        s = vaesmcq_u8(vaeseq_u8(s, k4)); s = vaesmcq_u8(vaeseq_u8(s, k5));
        s = vaesmcq_u8(vaeseq_u8(s, k6)); s = vaesmcq_u8(vaeseq_u8(s, k7));
        s = vaesmcq_u8(vaeseq_u8(s, k8));
        s = veorq_u8(vaeseq_u8(s, k9), k10);
        if (pos + 16 <= len) {
            vst1q_u8(dst + pos, veorq_u8(s, vld1q_u8(src + pos)));
            pos += 16;
        } else {
            uint8_t ks[16];
            vst1q_u8(ks, s);
            for (int64_t i = 0; pos + i < len; i++) dst[pos + i] = (uint8_t)(src[pos + i] ^ ks[i]);
            k_crypto_wipe(ks, sizeof ks);
            pos = len;
        }
    }
    k_crypto_wipe(cb, sizeof cb);
}
static inline void k_ghash_clmul64(uint64_t a, uint64_t b, uint64_t *hi, uint64_t *lo) {
    poly128_t p = vmull_p64((poly64_t)a, (poly64_t)b);
    *lo = (uint64_t)p;
    *hi = (uint64_t)(p >> 64);
}
#endif

static inline uint64_t k_ghash_be64(const uint8_t *p) {
    return ((uint64_t)p[0] << 56) | ((uint64_t)p[1] << 48) | ((uint64_t)p[2] << 40) | ((uint64_t)p[3] << 32) |
           ((uint64_t)p[4] << 24) | ((uint64_t)p[5] << 16) | ((uint64_t)p[6] << 8)  | (uint64_t)p[7];
}
static inline void k_ghash_put_be64(uint8_t *p, uint64_t v) {
    p[0] = (uint8_t)(v >> 56); p[1] = (uint8_t)(v >> 48); p[2] = (uint8_t)(v >> 40); p[3] = (uint8_t)(v >> 32);
    p[4] = (uint8_t)(v >> 24); p[5] = (uint8_t)(v >> 16); p[6] = (uint8_t)(v >> 8);  p[7] = (uint8_t)v;
}

K_API uint8_t k_crypto_aes128_block_hw(sl_u8 rk, sl_u8 src, sl_u8 dst) {
    if (rk.len < 176 || src.len < 16 || dst.len < 16) return 0;
#if !defined(__TINYC__) && (defined(__x86_64__) || defined(_M_X64))
    if (!k_rt_fi("rt.crypto.no_aes_hw") && k_cpu_has_aesni()) {
        k_aes128_enc_ni(rk.data, src.data, dst.data);
        return 1;
    }
#elif !defined(__TINYC__) && defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && \
      (defined(__ARM_FEATURE_AES) || defined(__ARM_FEATURE_CRYPTO))
    if (!k_rt_fi("rt.crypto.no_aes_hw")) {
        k_aes128_enc_arm64(rk.data, src.data, dst.data);
        return 1;
    }
#endif
    return 0;
}

K_API uint8_t k_crypto_aes128_ctr_hw(sl_u8 rk, sl_u8 nonce12, uint32_t ctr_init, sl_u8 src, sl_u8 dst) {
    if (rk.len < 176 || nonce12.len < 12 || src.len < 0 || dst.len < src.len) return 0;
#if !defined(__TINYC__) && (defined(__x86_64__) || defined(_M_X64))
    if (!k_rt_fi("rt.crypto.no_aes_hw") && k_cpu_has_aesni()) {
        if (src.len > 0) k_aes128_ctr_ni(rk.data, nonce12.data, ctr_init, src.data, dst.data, src.len);
        return 1;
    }
#elif !defined(__TINYC__) && defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && \
      (defined(__ARM_FEATURE_AES) || defined(__ARM_FEATURE_CRYPTO))
    if (!k_rt_fi("rt.crypto.no_aes_hw")) {
        if (src.len > 0) k_aes128_ctr_arm64(rk.data, nonce12.data, ctr_init, src.data, dst.data, src.len);
        return 1;
    }
#else
    (void)ctr_init;
#endif
    return 0;
}

/* Hardware-accelerated constant-time GHASH over GF(2^128) (PCLMULQDQ / ARMv8 PMULL). */
K_API uint8_t k_crypto_ghash_hw(sl_u8 x16, sl_u8 h16, sl_u8 data) {
    if (x16.len < 16 || h16.len < 16) return 0;
#if (!defined(__TINYC__) && (defined(__x86_64__) || defined(_M_X64))) || \
    (!defined(__TINYC__) && defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && \
     (defined(__ARM_FEATURE_AES) || defined(__ARM_FEATURE_CRYPTO)))
    if (!k_rt_fi("rt.crypto.no_aes_hw")
#if defined(__x86_64__) || defined(_M_X64)
        && k_cpu_has_pclmul()
#endif
    ) {
        uint64_t x_hi = k_ghash_be64(x16.data);
        uint64_t x_lo = k_ghash_be64(x16.data + 8);
        uint64_t h_hi = k_ghash_be64(h16.data);
        uint64_t h_lo = k_ghash_be64(h16.data + 8);
        int64_t pos = 0;
        while (pos < data.len) {
            uint8_t blk[16];
            const uint8_t *bp = data.data + pos;
            if (pos + 16 > data.len) {
                memset(blk, 0, sizeof blk);
                memcpy(blk, bp, (size_t)(data.len - pos));
                bp = blk;
            }
            x_hi ^= k_ghash_be64(bp);
            x_lo ^= k_ghash_be64(bp + 8);
            uint64_t t0_hi, t0_lo, t1a_hi, t1a_lo, t1b_hi, t1b_lo, t2_hi, t2_lo;
            k_ghash_clmul64(x_lo, h_lo, &t0_hi, &t0_lo);
            k_ghash_clmul64(x_hi, h_lo, &t1a_hi, &t1a_lo);
            k_ghash_clmul64(x_lo, h_hi, &t1b_hi, &t1b_lo);
            k_ghash_clmul64(x_hi, h_hi, &t2_hi, &t2_lo);
            uint64_t p0 = t0_lo;
            uint64_t p1 = t0_hi ^ t1a_lo ^ t1b_lo;
            uint64_t p2 = t2_lo ^ t1a_hi ^ t1b_hi;
            uint64_t p3 = t2_hi;
            p3 = (p3 << 1) | (p2 >> 63);
            p2 = (p2 << 1) | (p1 >> 63);
            p1 = (p1 << 1) | (p0 >> 63);
            p0 = p0 << 1;
            p1 ^= (p0 << 63) ^ (p0 << 62) ^ (p0 << 57);
            p2 ^= p0 ^ (p0 >> 1) ^ (p0 >> 2) ^ (p0 >> 7);
            p2 ^= (p1 << 63) ^ (p1 << 62) ^ (p1 << 57);
            p3 ^= p1 ^ (p1 >> 1) ^ (p1 >> 2) ^ (p1 >> 7);
            x_hi = p3;
            x_lo = p2;
            pos += 16;
        }
        k_ghash_put_be64(x16.data, x_hi);
        k_ghash_put_be64(x16.data + 8, x_lo);
        return 1;
    }
#else
    (void)data;
#endif
    return 0;
}

#if !defined(__TINYC__) && !defined(__wasi__)
#if defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && (defined(__ARM_FEATURE_SHA2) || defined(__ARM_FEATURE_CRYPTO))
#include <arm_neon.h>
#endif
#if defined(__x86_64__) && !defined(_WIN32) && (defined(__clang__) || defined(__GNUC__))
#include <immintrin.h>
#include <cpuid.h>
#endif
#endif

/* ============================================================================
   Hardware-Accelerated SHA-256 Block Compression (FIPS 180-4)
   ============================================================================ */

static const uint32_t k_sha256_k[64] = {
    0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u, 0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
    0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u, 0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
    0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu, 0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
    0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u, 0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
    0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u, 0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
    0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u, 0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
    0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u, 0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
    0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u, 0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
};

static inline uint32_t k_sha256_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}
static inline void k_sha256_put_be32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);  p[3] = (uint8_t)v;
}
static inline uint32_t k_sha256_rotr(uint32_t x, unsigned n) { return (x >> n) | (x << (32u - n)); }

static inline void k_sha256_blocks_scalar(uint32_t h[8], const uint8_t *p, size_t nblocks) {
    for (size_t blk = 0; blk < nblocks; blk++, p += 64) {
        uint32_t w[64];
        for (int i = 0; i < 16; i++) w[i] = k_sha256_be32(p + i * 4);
        for (int i = 16; i < 64; i++) {
            uint32_t s0 = k_sha256_rotr(w[i - 15], 7) ^ k_sha256_rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
            uint32_t s1 = k_sha256_rotr(w[i - 2], 17) ^ k_sha256_rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }
        uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
        for (int i = 0; i < 64; i++) {
            uint32_t s1 = k_sha256_rotr(e, 6) ^ k_sha256_rotr(e, 11) ^ k_sha256_rotr(e, 25);
            uint32_t ch = (e & f) ^ ((~e) & g);
            uint32_t t1 = hh + s1 + ch + k_sha256_k[i] + w[i];
            uint32_t s0 = k_sha256_rotr(a, 2) ^ k_sha256_rotr(a, 13) ^ k_sha256_rotr(a, 22);
            uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = s0 + maj;
            hh = g; g = f; f = e; e = d + t1;
            d = c; c = b; b = a; a = t1 + t2;
        }
        h[0] += a; h[1] += b; h[2] += c; h[3] += d;
        h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
    }
}

#if !defined(__TINYC__) && !defined(__wasi__) && defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && (defined(__ARM_FEATURE_SHA2) || defined(__ARM_FEATURE_CRYPTO))
static void k_sha256_blocks_arm64(uint32_t h[8], const uint8_t *p, size_t nblocks) {
    uint32x4_t s0 = vld1q_u32(h);
    uint32x4_t s1 = vld1q_u32(h + 4);
    for (size_t blk = 0; blk < nblocks; blk++, p += 64) {
        uint32x4_t abcd = s0;
        uint32x4_t efgh = s1;
        uint32x4_t m0 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(p + 0)));
        uint32x4_t m1 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(p + 16)));
        uint32x4_t m2 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(p + 32)));
        uint32x4_t m3 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(p + 48)));
        uint32x4_t tmp, wk;
#define K_SHA256_ARM_ROUND(idx, msg) \
        do { wk = vaddq_u32((msg), vld1q_u32(k_sha256_k + (idx))); \
             tmp = abcd; abcd = vsha256hq_u32(abcd, efgh, wk); \
             efgh = vsha256h2q_u32(efgh, tmp, wk); } while (0)
#define K_SHA256_ARM_SCHED(a, b, c, d) \
        do { (a) = vsha256su1q_u32(vsha256su0q_u32((a), (b)), (c), (d)); } while (0)
        K_SHA256_ARM_ROUND(0, m0);  K_SHA256_ARM_SCHED(m0, m1, m2, m3);
        K_SHA256_ARM_ROUND(4, m1);  K_SHA256_ARM_SCHED(m1, m2, m3, m0);
        K_SHA256_ARM_ROUND(8, m2);  K_SHA256_ARM_SCHED(m2, m3, m0, m1);
        K_SHA256_ARM_ROUND(12, m3); K_SHA256_ARM_SCHED(m3, m0, m1, m2);
        K_SHA256_ARM_ROUND(16, m0); K_SHA256_ARM_SCHED(m0, m1, m2, m3);
        K_SHA256_ARM_ROUND(20, m1); K_SHA256_ARM_SCHED(m1, m2, m3, m0);
        K_SHA256_ARM_ROUND(24, m2); K_SHA256_ARM_SCHED(m2, m3, m0, m1);
        K_SHA256_ARM_ROUND(28, m3); K_SHA256_ARM_SCHED(m3, m0, m1, m2);
        K_SHA256_ARM_ROUND(32, m0); K_SHA256_ARM_SCHED(m0, m1, m2, m3);
        K_SHA256_ARM_ROUND(36, m1); K_SHA256_ARM_SCHED(m1, m2, m3, m0);
        K_SHA256_ARM_ROUND(40, m2); K_SHA256_ARM_SCHED(m2, m3, m0, m1);
        K_SHA256_ARM_ROUND(44, m3); K_SHA256_ARM_SCHED(m3, m0, m1, m2);
        K_SHA256_ARM_ROUND(48, m0);
        K_SHA256_ARM_ROUND(52, m1);
        K_SHA256_ARM_ROUND(56, m2);
        K_SHA256_ARM_ROUND(60, m3);
#undef K_SHA256_ARM_ROUND
#undef K_SHA256_ARM_SCHED
        s0 = vaddq_u32(s0, abcd);
        s1 = vaddq_u32(s1, efgh);
    }
    vst1q_u32(h, s0);
    vst1q_u32(h + 4, s1);
}
#endif

#if !defined(__TINYC__) && !defined(__wasi__) && defined(__x86_64__) && !defined(_WIN32) && (defined(__clang__) || defined(__GNUC__))
static int k_sha256_has_shani(void) {
    static int cached = -1;
    int v = __atomic_load_n(&cached, __ATOMIC_RELAXED);
    if (v >= 0) return v;
    unsigned int eax = 0, ebx = 0, ecx = 0, edx = 0;
    int res = 0;
    if (__get_cpuid(1, &eax, &ebx, &ecx, &edx) &&
        (ecx & (1u << 9)) && (ecx & (1u << 19)) &&
        __get_cpuid_count(7, 0, &eax, &ebx, &ecx, &edx) &&
        (ebx & (1u << 29))) {
        res = 1;
    }
    __atomic_store_n(&cached, res, __ATOMIC_RELAXED);
    return res;
}
__attribute__((target("sha,sse4.1,ssse3")))
static void k_sha256_blocks_x86_shani(uint32_t h[8], const uint8_t *p, size_t nblocks) {
    __m128i tmp = _mm_shuffle_epi32(_mm_loadu_si128((const __m128i *)h), 0xB1);
    __m128i s1 = _mm_shuffle_epi32(_mm_loadu_si128((const __m128i *)(h + 4)), 0x1B);
    __m128i s0 = _mm_alignr_epi8(tmp, s1, 8);
    s1 = _mm_blend_epi16(s1, tmp, 0xF0);
    const __m128i shuf = _mm_set_epi64x(0x0c0d0e0f08090a0bULL, 0x0405060700010203ULL);
    for (size_t blk = 0; blk < nblocks; blk++, p += 64) {
        __m128i abef = s0, cdgh = s1;
        __m128i m0 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(p + 0)), shuf);
        __m128i m1 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(p + 16)), shuf);
        __m128i m2 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(p + 32)), shuf);
        __m128i m3 = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(p + 48)), shuf);
        __m128i msg;
#define K_SHA256_X86_R4(idx, m) do { \
        msg = _mm_add_epi32((m), _mm_loadu_si128((const __m128i *)(k_sha256_k + (idx)))); \
        cdgh = _mm_sha256rnds2_epu32(cdgh, abef, msg); \
        msg = _mm_shuffle_epi32(msg, 0x0E); \
        abef = _mm_sha256rnds2_epu32(abef, cdgh, msg); } while (0)
#define K_SHA256_X86_S(a, b, c, d) do { \
        (a) = _mm_sha256msg1_epu32((a), (b)); \
        (a) = _mm_add_epi32((a), _mm_alignr_epi8((d), (c), 4)); \
        (a) = _mm_sha256msg2_epu32((a), (d)); } while (0)
        K_SHA256_X86_R4(0, m0);  K_SHA256_X86_S(m0, m1, m2, m3);
        K_SHA256_X86_R4(4, m1);  K_SHA256_X86_S(m1, m2, m3, m0);
        K_SHA256_X86_R4(8, m2);  K_SHA256_X86_S(m2, m3, m0, m1);
        K_SHA256_X86_R4(12, m3); K_SHA256_X86_S(m3, m0, m1, m2);
        K_SHA256_X86_R4(16, m0); K_SHA256_X86_S(m0, m1, m2, m3);
        K_SHA256_X86_R4(20, m1); K_SHA256_X86_S(m1, m2, m3, m0);
        K_SHA256_X86_R4(24, m2); K_SHA256_X86_S(m2, m3, m0, m1);
        K_SHA256_X86_R4(28, m3); K_SHA256_X86_S(m3, m0, m1, m2);
        K_SHA256_X86_R4(32, m0); K_SHA256_X86_S(m0, m1, m2, m3);
        K_SHA256_X86_R4(36, m1); K_SHA256_X86_S(m1, m2, m3, m0);
        K_SHA256_X86_R4(40, m2); K_SHA256_X86_S(m2, m3, m0, m1);
        K_SHA256_X86_R4(44, m3); K_SHA256_X86_S(m3, m0, m1, m2);
        K_SHA256_X86_R4(48, m0);
        K_SHA256_X86_R4(52, m1);
        K_SHA256_X86_R4(56, m2);
        K_SHA256_X86_R4(60, m3);
#undef K_SHA256_X86_R4
#undef K_SHA256_X86_S
        s0 = _mm_add_epi32(s0, abef);
        s1 = _mm_add_epi32(s1, cdgh);
    }
    tmp = _mm_shuffle_epi32(s0, 0x1B);
    s1 = _mm_shuffle_epi32(s1, 0xB1);
    s0 = _mm_blend_epi16(tmp, s1, 0xF0);
    s1 = _mm_alignr_epi8(s1, tmp, 8);
    _mm_storeu_si128((__m128i *)h, s0);
    _mm_storeu_si128((__m128i *)(h + 4), s1);
}
#endif

K_API void k_crypto_sha256_blocks(sl_u8 state32, sl_u8 data) {
    if (state32.len < 32 || data.len < 64) return;
    size_t nblocks = (size_t)data.len / 64;
    uint32_t h[8];
    for (int i = 0; i < 8; i++) h[i] = k_sha256_be32(state32.data + i * 4);
#if !defined(__TINYC__) && !defined(__wasi__) && defined(__aarch64__) && !defined(__ARM_BIG_ENDIAN) && (defined(__ARM_FEATURE_SHA2) || defined(__ARM_FEATURE_CRYPTO))
#ifdef __linux__
    static int arm_sha2 = -1;
    int has_sha2 = __atomic_load_n(&arm_sha2, __ATOMIC_RELAXED);
    if (has_sha2 < 0) {
        has_sha2 = (getauxval(AT_HWCAP) & (1UL << 6)) ? 1 : 0;
        __atomic_store_n(&arm_sha2, has_sha2, __ATOMIC_RELAXED);
    }
    if (!k_rt_fi("rt.crypto.no_sha256_hw") && has_sha2) k_sha256_blocks_arm64(h, data.data, nblocks);
    else k_sha256_blocks_scalar(h, data.data, nblocks);
#else
    if (!k_rt_fi("rt.crypto.no_sha256_hw")) k_sha256_blocks_arm64(h, data.data, nblocks);
    else k_sha256_blocks_scalar(h, data.data, nblocks);
#endif
#elif !defined(__TINYC__) && !defined(__wasi__) && defined(__x86_64__) && !defined(_WIN32) && (defined(__clang__) || defined(__GNUC__))
    if (!k_rt_fi("rt.crypto.no_sha256_hw") && k_sha256_has_shani()) k_sha256_blocks_x86_shani(h, data.data, nblocks);
    else k_sha256_blocks_scalar(h, data.data, nblocks);
#else
    k_sha256_blocks_scalar(h, data.data, nblocks);
#endif
    for (int i = 0; i < 8; i++) k_sha256_put_be32(state32.data + i * 4, h[i]);
}

/* ============================================================================
   Native RFC 1951 / RFC 1952 Gzip & Deflate (zero external zlib dependency)
   ============================================================================ */

static uint32_t k_gz_crc_tbl[8][256];
static void k_gz_crc_init_once(void) {
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int j = 0; j < 8; j++) c = (c & 1u) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        k_gz_crc_tbl[0][i] = c;
    }
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = k_gz_crc_tbl[0][i];
        for (int t = 1; t < 8; t++) {
            c = k_gz_crc_tbl[0][c & 0xFFu] ^ (c >> 8);
            k_gz_crc_tbl[t][i] = c;
        }
    }
}
static void k_gz_crc_init(void) {
#if !defined(_WIN32) && !defined(__wasi__)
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, k_gz_crc_init_once);
#elif defined(_WIN32)
    static volatile LONG ready = 0;
    static SRWLOCK lock = SRWLOCK_INIT;
    if (InterlockedCompareExchange(&ready, 0, 0)) return;
    k_win_spin_lock(&lock);
    if (!ready) {
        k_gz_crc_init_once();
        InterlockedExchange(&ready, 1);
    }
    k_win_spin_unlock(&lock);
#else
    static int ready = 0;
    if (!ready) { k_gz_crc_init_once(); ready = 1; }
#endif
}

static uint32_t k_gz_crc32(const uint8_t *p, size_t len) {
    k_gz_crc_init();
    uint32_t c = 0xFFFFFFFFu;
    size_t i = 0;
#if !defined(__TINYC__) && !defined(__wasi__) && defined(__aarch64__) && defined(__ARM_FEATURE_CRC32) && defined(__clang__)
    while (i + 8 <= len) {
        uint64_t v;
        memcpy(&v, p + i, 8);
        c = __builtin_arm_crc32d(c, v);
        i += 8;
    }
    while (i < len) c = __builtin_arm_crc32b(c, p[i++]);
#else
    while (i + 8 <= len) {
        uint32_t lo, hi;
        memcpy(&lo, p + i, 4);
        memcpy(&hi, p + i + 4, 4);
        lo ^= c;
        c = k_gz_crc_tbl[7][lo & 0xFFu] ^ k_gz_crc_tbl[6][(lo >> 8) & 0xFFu] ^
            k_gz_crc_tbl[5][(lo >> 16) & 0xFFu] ^ k_gz_crc_tbl[4][lo >> 24] ^
            k_gz_crc_tbl[3][hi & 0xFFu] ^ k_gz_crc_tbl[2][(hi >> 8) & 0xFFu] ^
            k_gz_crc_tbl[1][(hi >> 16) & 0xFFu] ^ k_gz_crc_tbl[0][hi >> 24];
        i += 8;
    }
    while (i < len) c = k_gz_crc_tbl[0][(c ^ p[i++]) & 0xFFu] ^ (c >> 8);
#endif
    return c ^ 0xFFFFFFFFu;
}

static const uint16_t k_gz_len_base[29] = {
    3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258
};
static const uint8_t k_gz_len_extra[29] = {
    0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0
};
static const uint16_t k_gz_dist_base[30] = {
    1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,
    1025,1537,2049,3073,4097,6145,8193,12289,16385,24577
};
static const uint8_t k_gz_dist_extra[30] = {
    0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13
};
static const uint8_t k_gz_cl_order[19] = {
    16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15
};

/* ---- RFC 1951 / 1952 Inflate ---- */
typedef struct {
    uint16_t counts[16];
    uint16_t syms[320];
    uint16_t fast[512]; /* 9-bit fast table: (len<<10)|sym, or 0 for slow path */
} k_gz_huff;

static uint16_t k_gz_rev_bits(uint16_t v, int bits) {
    uint16_t r = 0;
    for (int i = 0; i < bits; i++) { r = (uint16_t)((r << 1) | (v & 1u)); v >>= 1; }
    return r;
}

static int k_gz_huff_build(k_gz_huff *h, const uint8_t *lens, int nsyms) {
    memset(h->counts, 0, sizeof h->counts);
    memset(h->fast, 0, sizeof h->fast);
    for (int i = 0; i < nsyms; i++) {
        if (lens[i] > 15) return 0;
        h->counts[lens[i]]++;
    }
    if (h->counts[0] == (uint16_t)nsyms) return 1; /* empty distance tree */
    int left = 1;
    for (int b = 1; b <= 15; b++) {
        left <<= 1;
        left -= h->counts[b];
        if (left < 0) return 0; /* oversubscribed */
    }
    /* Incomplete tree is only valid if a single code of length 1 exists (e.g. distance tree). */
    if (left > 0 && !(h->counts[1] == 1 && (nsyms - h->counts[0]) == 1)) return 0;
    uint16_t offs[16];
    offs[1] = 0;
    for (int b = 1; b < 15; b++) offs[b + 1] = (uint16_t)(offs[b] + h->counts[b]);
    for (int s = 0; s < nsyms; s++) {
        if (lens[s] != 0) h->syms[offs[lens[s]]++] = (uint16_t)s;
    }
    uint16_t code = 0;
    int idx = 0;
    for (int b = 1; b <= 9; b++) {
        for (int c = 0; c < h->counts[b]; c++) {
            uint16_t sym = h->syms[idx++];
            uint16_t rev = k_gz_rev_bits(code, b);
            uint16_t entry = (uint16_t)((b << 10) | sym);
            for (int fill = rev; fill < 512; fill += (1 << b)) h->fast[fill] = entry;
            code++;
        }
        code <<= 1;
    }
    return 1;
}

typedef struct {
    const uint8_t *src;
    size_t len;
    size_t pos;
    uint64_t bb;
    int bbits;
} k_gz_br;

static inline void k_gz_br_fill(k_gz_br *br) {
    while (br->bbits <= 56 && br->pos < br->len) {
        br->bb |= ((uint64_t)br->src[br->pos++]) << br->bbits;
        br->bbits += 8;
    }
}
static inline int k_gz_br_bits(k_gz_br *br, int n, uint32_t *out) {
    if (n == 0) { *out = 0; return 1; }
    if (br->bbits < n) k_gz_br_fill(br);
    if (br->bbits < n) return 0;
    *out = (uint32_t)(br->bb & ((1ULL << n) - 1ULL));
    br->bb >>= n;
    br->bbits -= n;
    return 1;
}
static int k_gz_huff_dec(k_gz_br *br, const k_gz_huff *h, int *sym_out) {
    if (br->bbits < 15) k_gz_br_fill(br);
    if (br->bbits > 0) {
        uint16_t e = h->fast[br->bb & 511u];
        if (e != 0) {
            int nb = e >> 10;
            if (br->bbits >= nb) {
                br->bb >>= nb;
                br->bbits -= nb;
                *sym_out = e & 0x3FFu;
                return 1;
            }
        }
    }
    int code = 0, first = 0, idx = 0;
    for (int b = 1; b <= 15; b++) {
        uint32_t bit = 0;
        if (!k_gz_br_bits(br, 1, &bit)) return 0;
        code |= (int)bit;
        int cnt = h->counts[b];
        if (code - cnt < first) {
            *sym_out = h->syms[idx + (code - first)];
            return 1;
        }
        idx += cnt;
        first = (first + cnt) << 1;
        code <<= 1;
    }
    return 0;
}

K_API int64_t k_gzip_decompress(sl_u8 src, int64_t max_output, k_rref out) {
    if (max_output < 0 || src.len < 18) return -1;
    const uint8_t *p = src.data;
    size_t slen = (size_t)src.len;
    if (p[0] != 0x1F || p[1] != 0x8B || p[2] != 0x08) return -1;
    uint8_t flg = p[3];
    if (flg & 0xE0u) return -1; /* reserved RFC 1952 flags */
    size_t pos = 10;
    if (flg & 0x04u) { /* FEXTRA */
        if (pos + 2 > slen) return -1;
        uint16_t xlen = (uint16_t)(p[pos] | ((uint16_t)p[pos + 1] << 8));
        pos += 2;
        if (pos + xlen > slen) return -1;
        pos += xlen;
    }
    if (flg & 0x08u) { /* FNAME */
        while (pos < slen && p[pos] != 0) pos++;
        if (pos >= slen) return -1;
        pos++;
    }
    if (flg & 0x10u) { /* FCOMMENT */
        while (pos < slen && p[pos] != 0) pos++;
        if (pos >= slen) return -1;
        pos++;
    }
    if (flg & 0x02u) { /* FHCRC */
        if (pos + 2 > slen) return -1;
        uint16_t hcrc = (uint16_t)(p[pos] | ((uint16_t)p[pos + 1] << 8));
        if (hcrc != (uint16_t)(k_gz_crc32(p, pos) & 0xFFFFu)) return -1;
        pos += 2;
    }
    if (pos + 8 > slen) return -1;

    size_t out_cap = 4096;
    if (out_cap > (size_t)max_output) out_cap = (size_t)max_output;
    if (out_cap == 0) out_cap = 1;
    uint8_t *buf = (uint8_t *)malloc(out_cap);
    if (!buf) return -1;
    size_t out_len = 0;

    k_gz_br br;
    br.src = p;
    br.len = slen - 8; /* leave 8 bytes for CRC32 + ISIZE trailer */
    br.pos = pos;
    br.bb = 0;
    br.bbits = 0;

    int ok = 1;
    uint32_t bfinal = 0;
    k_gz_huff lit_h, dist_h, cl_h;
    while (!bfinal) {
        uint32_t btype = 0;
        if (!k_gz_br_bits(&br, 1, &bfinal) || !k_gz_br_bits(&br, 2, &btype)) { ok = 0; break; }
        if (btype == 0) {
            /* Stored block: discard padding bits up to byte boundary */
            int drop = br.bbits & 7;
            br.bb >>= drop;
            br.bbits -= drop;
            uint32_t blen = 0, nlen = 0;
            if (!k_gz_br_bits(&br, 16, &blen) || !k_gz_br_bits(&br, 16, &nlen)) { ok = 0; break; }
            if ((blen ^ 0xFFFFu) != nlen) { ok = 0; break; }
            if ((int64_t)(out_len + blen) > max_output) { ok = 0; break; }
            if (out_len + blen > out_cap) {
                size_t nc = out_cap;
                while (nc < out_len + blen) nc = nc < ((size_t)max_output / 2) ? nc * 2 : (size_t)max_output;
                uint8_t *nb = (uint8_t *)realloc(buf, nc);
                if (!nb) { ok = 0; break; }
                buf = nb; out_cap = nc;
            }
            while (blen > 0 && br.bbits >= 8) {
                buf[out_len++] = (uint8_t)(br.bb & 0xFFu);
                br.bb >>= 8;
                br.bbits -= 8;
                blen--;
            }
            if (blen > 0) {
                if (br.pos + blen > br.len) { ok = 0; break; }
                memcpy(buf + out_len, br.src + br.pos, blen);
                br.pos += blen;
                out_len += blen;
            }
        } else if (btype == 1 || btype == 2) {
            if (btype == 1) {
                uint8_t ll[288], dl[32];
                for (int i = 0; i <= 143; i++) ll[i] = 8;
                for (int i = 144; i <= 255; i++) ll[i] = 9;
                for (int i = 256; i <= 279; i++) ll[i] = 7;
                for (int i = 280; i <= 287; i++) ll[i] = 8;
                for (int i = 0; i < 32; i++) dl[i] = 5;
                k_gz_huff_build(&lit_h, ll, 288);
                k_gz_huff_build(&dist_h, dl, 32);
            } else {
                uint32_t hlit = 0, hdist = 0, hclen = 0;
                if (!k_gz_br_bits(&br, 5, &hlit) || !k_gz_br_bits(&br, 5, &hdist) ||
                    !k_gz_br_bits(&br, 4, &hclen)) { ok = 0; break; }
                int nlit = (int)hlit + 257, ndist = (int)hdist + 1, ncl = (int)hclen + 4;
                if (nlit > 286 || ndist > 30) { ok = 0; break; }
                uint8_t cl_lens[19];
                memset(cl_lens, 0, sizeof cl_lens);
                for (int i = 0; i < ncl; i++) {
                    uint32_t v = 0;
                    if (!k_gz_br_bits(&br, 3, &v)) { ok = 0; break; }
                    cl_lens[k_gz_cl_order[i]] = (uint8_t)v;
                }
                if (!ok || !k_gz_huff_build(&cl_h, cl_lens, 19)) { ok = 0; break; }
                uint8_t lens[316];
                int idx = 0, total = nlit + ndist;
                while (idx < total) {
                    int sym = 0;
                    if (!k_gz_huff_dec(&br, &cl_h, &sym)) { ok = 0; break; }
                    if (sym < 16) {
                        lens[idx++] = (uint8_t)sym;
                    } else if (sym == 16) {
                        uint32_t rep = 0;
                        if (idx == 0 || !k_gz_br_bits(&br, 2, &rep)) { ok = 0; break; }
                        rep += 3;
                        if (idx + (int)rep > total) { ok = 0; break; }
                        uint8_t prev = lens[idx - 1];
                        while (rep--) lens[idx++] = prev;
                    } else if (sym == 17) {
                        uint32_t rep = 0;
                        if (!k_gz_br_bits(&br, 3, &rep)) { ok = 0; break; }
                        rep += 3;
                        if (idx + (int)rep > total) { ok = 0; break; }
                        while (rep--) lens[idx++] = 0;
                    } else if (sym == 18) {
                        uint32_t rep = 0;
                        if (!k_gz_br_bits(&br, 7, &rep)) { ok = 0; break; }
                        rep += 11;
                        if (idx + (int)rep > total) { ok = 0; break; }
                        while (rep--) lens[idx++] = 0;
                    } else { ok = 0; break; }
                }
                if (!ok || lens[256] == 0) { ok = 0; break; }
                if (!k_gz_huff_build(&lit_h, lens, nlit) || !k_gz_huff_build(&dist_h, lens + nlit, ndist)) {
                    ok = 0; break;
                }
            }
            for (;;) {
                int sym = 0;
                if (!k_gz_huff_dec(&br, &lit_h, &sym)) { ok = 0; break; }
                if (sym < 256) {
                    if ((int64_t)(out_len + 1) > max_output) { ok = 0; break; }
                    if (out_len + 1 > out_cap) {
                        size_t nc = out_cap < ((size_t)max_output / 2) ? out_cap * 2 : (size_t)max_output;
                        if (nc < out_len + 1) nc = out_len + 1;
                        uint8_t *nb = (uint8_t *)realloc(buf, nc);
                        if (!nb) { ok = 0; break; }
                        buf = nb; out_cap = nc;
                    }
                    buf[out_len++] = (uint8_t)sym;
                } else if (sym == 256) {
                    break;
                } else {
                    int li = sym - 257;
                    if (li < 0 || li >= 29) { ok = 0; break; }
                    uint32_t lex = 0;
                    if (!k_gz_br_bits(&br, k_gz_len_extra[li], &lex)) { ok = 0; break; }
                    size_t mlen = (size_t)k_gz_len_base[li] + lex;
                    int dsym = 0;
                    if (!k_gz_huff_dec(&br, &dist_h, &dsym) || dsym >= 30) { ok = 0; break; }
                    uint32_t dex = 0;
                    if (!k_gz_br_bits(&br, k_gz_dist_extra[dsym], &dex)) { ok = 0; break; }
                    size_t dist = (size_t)k_gz_dist_base[dsym] + dex;
                    if (dist == 0 || dist > out_len) { ok = 0; break; }
                    if ((int64_t)(out_len + mlen) > max_output) { ok = 0; break; }
                    if (out_len + mlen > out_cap) {
                        size_t nc = out_cap;
                        while (nc < out_len + mlen) {
                            size_t next = nc < ((size_t)max_output / 2) ? nc * 2 : (size_t)max_output;
                            if (next <= nc) { nc = out_len + mlen; break; }
                            nc = next;
                        }
                        uint8_t *nb = (uint8_t *)realloc(buf, nc);
                        if (!nb) { ok = 0; break; }
                        buf = nb; out_cap = nc;
                    }
                    size_t src_i = out_len - dist;
                    for (size_t k = 0; k < mlen; k++) buf[out_len++] = buf[src_i + k];
                }
            }
            if (!ok) break;
        } else {
            ok = 0; break;
        }
    }

    if (ok) {
        /* Reject unconsumed trailing garbage: remaining whole bytes before 8-byte trailer must be 0. */
        int rem_bytes = br.bbits / 8;
        size_t consumed = br.pos - (size_t)rem_bytes;
        if (consumed != slen - 8) ok = 0;
    }
    if (ok) {
        const uint8_t *tr = p + (slen - 8);
        uint32_t exp_crc = (uint32_t)tr[0] | ((uint32_t)tr[1] << 8) | ((uint32_t)tr[2] << 16) | ((uint32_t)tr[3] << 24);
        uint32_t exp_sz  = (uint32_t)tr[4] | ((uint32_t)tr[5] << 8) | ((uint32_t)tr[6] << 16) | ((uint32_t)tr[7] << 24);
        uint32_t got_crc = k_gz_crc32(buf, out_len);
        if (got_crc != exp_crc || ((uint32_t)out_len != exp_sz)) ok = 0;
    }
    if (!ok) {
        free(buf);
        return -1;
    }
    if (out_len > 0) k_bld_append(out, buf, (int64_t)out_len);
    free(buf);
    return (int64_t)out_len;
}

/* ---- RFC 1951 / 1952 Deflate / Gzip Compress (LZ77 + Canonical Dynamic Huffman) ---- */
typedef struct {
    uint8_t *data;
    size_t len;
    size_t cap;
    uint64_t bb;
    int bbits;
    int oom;
} k_gz_bw;

static void k_gz_bw_grow(k_gz_bw *bw, size_t extra) {
    if (bw->oom) return;
    if (extra > SIZE_MAX - bw->len) { bw->oom = 1; return; }
    size_t need = bw->len + extra;
    if (need <= bw->cap) return;
    size_t nc = bw->cap ? bw->cap : 4096;
    while (nc < need) {
        if (nc > SIZE_MAX / 2) { nc = need; break; }
        nc *= 2;
    }
    uint8_t *nb = (uint8_t *)realloc(bw->data, nc);
    if (!nb) { bw->oom = 1; return; }
    bw->data = nb; bw->cap = nc;
}
static inline void k_gz_bw_put(k_gz_bw *bw, uint32_t bits, int n) {
    bw->bb |= ((uint64_t)bits) << bw->bbits;
    bw->bbits += n;
    if (bw->bbits >= 32) {
        if (bw->len + 8 > bw->cap) k_gz_bw_grow(bw, 8);
        if (!bw->oom) {
            uint32_t w = (uint32_t)bw->bb;
            memcpy(bw->data + bw->len, &w, 4);
            bw->len += 4;
        }
        bw->bb >>= 32;
        bw->bbits -= 32;
    }
}
static void k_gz_bw_flush_byte(k_gz_bw *bw) {
    if (bw->len + 8 > bw->cap) k_gz_bw_grow(bw, 8);
    while (bw->bbits > 0) {
        if (!bw->oom) bw->data[bw->len++] = (uint8_t)(bw->bb & 0xFFu);
        bw->bb >>= 8;
        bw->bbits = bw->bbits >= 8 ? bw->bbits - 8 : 0;
    }
}
static void k_gz_bw_bytes(k_gz_bw *bw, const uint8_t *p, size_t n) {
    if (n == 0) return;
    k_gz_bw_grow(bw, n);
    if (!bw->oom) { memcpy(bw->data + bw->len, p, n); bw->len += n; }
}

/* Length-limited canonical Huffman code generator (max_bits <= 15). */
static void k_gz_build_codes(const uint32_t *freqs, int nsyms, int max_bits,
                             uint8_t *lens, uint16_t *codes) {
    memset(lens, 0, (size_t)nsyms);
    memset(codes, 0, (size_t)nsyms * sizeof(uint16_t));
    int active[288];
    int nact = 0;
    for (int i = 0; i < nsyms; i++) if (freqs[i] > 0) active[nact++] = i;
    if (nact == 0) return;
    if (nact == 1) {
        lens[active[0]] = 1;
        codes[active[0]] = 0;
        return;
    }
    /* Sort active symbols by ascending frequency (tie-break by symbol index). */
    for (int i = 1; i < nact; i++) {
        int key = active[i];
        uint32_t kf = freqs[key];
        int j = i - 1;
        while (j >= 0 && (freqs[active[j]] > kf || (freqs[active[j]] == kf && active[j] > key))) {
            active[j + 1] = active[j];
            j--;
        }
        active[j + 1] = key;
    }
    /* Standard Moffat-Katajainen in-place Huffman tree -> depths, then Kraft length-limiting. */
    uint64_t a[288];
    int parent[576];
    uint64_t weight[576];
    for (int i = 0; i < nact; i++) { a[i] = freqs[active[i]]; weight[i] = a[i]; parent[i] = -1; }
    int leaf = 0, node = nact, next_node = nact;
    for (int step = 0; step < nact - 1; step++) {
        int c1, c2;
        if (leaf < nact && (node >= next_node || weight[leaf] <= weight[node])) c1 = leaf++;
        else c1 = node++;
        if (leaf < nact && (node >= next_node || weight[leaf] <= weight[node])) c2 = leaf++;
        else c2 = node++;
        weight[next_node] = weight[c1] + weight[c2];
        parent[c1] = next_node;
        parent[c2] = next_node;
        parent[next_node] = -1;
        next_node++;
    }
    int bl_count[32];
    memset(bl_count, 0, sizeof bl_count);
    int overflow = 0;
    uint8_t depth[288];
    for (int i = 0; i < nact; i++) {
        int d = 0, cur = i;
        while (parent[cur] >= 0) { d++; cur = parent[cur]; }
        if (d > max_bits) { d = max_bits; overflow++; }
        depth[i] = (uint8_t)d;
        bl_count[d]++;
    }
    /* Enforce exact Kraft equality sum(2^(max_bits - d)) == 2^max_bits when clamped. */
    if (overflow > 0) {
        int kraft = 0;
        for (int b = 1; b <= max_bits; b++) kraft += bl_count[b] << (max_bits - b);
        int limit = 1 << max_bits;
        while (kraft > limit) {
            int b = max_bits - 1;
            while (b > 0 && bl_count[b] == 0) b--;
            bl_count[b]--;
            bl_count[b + 1]++;
            kraft -= (1 << (max_bits - b - 1));
        }
        while (kraft < limit) {
            int gap = limit - kraft;
            int chosen = -1;
            for (int b = 2; b <= max_bits; b++) {
                if (bl_count[b] > 0 && (1 << (max_bits - b)) <= gap) { chosen = b; break; }
            }
            if (chosen < 0) break;
            bl_count[chosen]--;
            bl_count[chosen - 1]++;
            kraft += (1 << (max_bits - chosen));
        }
        /* Assign clamped lengths: highest freq gets shortest length. */
        int ai = nact - 1;
        for (int b = 1; b <= max_bits; b++) {
            for (int c = 0; c < bl_count[b]; c++) depth[ai--] = (uint8_t)b;
        }
    }
    for (int i = 0; i < nact; i++) lens[active[i]] = depth[i];
    uint16_t next_code[16];
    uint16_t code = 0;
    bl_count[0] = 0;
    for (int b = 1; b <= max_bits; b++) {
        code = (uint16_t)((code + bl_count[b - 1]) << 1);
        next_code[b] = code;
    }
    for (int s = 0; s < nsyms; s++) {
        int l = lens[s];
        if (l > 0) codes[s] = k_gz_rev_bits(next_code[l]++, l);
    }
}

static inline int k_gz_len_code(int len) {
    if (len == 258) return 28;
    int lo = 0, hi = 27;
    while (lo < hi) {
        int mid = (lo + hi + 1) >> 1;
        if (k_gz_len_base[mid] <= len) lo = mid; else hi = mid - 1;
    }
    return lo;
}
static inline int k_gz_dist_code(int dist) {
    int lo = 0, hi = 29;
    while (lo < hi) {
        int mid = (lo + hi + 1) >> 1;
        if (k_gz_dist_base[mid] <= dist) lo = mid; else hi = mid - 1;
    }
    return lo;
}

typedef struct {
    uint16_t litlen; /* 0..255 literal, 257..514 => match len = litlen - 256 (3..258) */
    uint16_t dist;   /* 1..32768 when litlen >= 257 */
} k_gz_tok;

static void k_gz_emit_block(k_gz_bw *bw, const uint8_t *blk_src, size_t blk_len,
                            const k_gz_tok *toks, size_t ntoks, int is_final) {
    uint32_t lfreq[286], dfreq[30];
    memset(lfreq, 0, sizeof lfreq);
    memset(dfreq, 0, sizeof dfreq);
    lfreq[256] = 1;
    for (size_t i = 0; i < ntoks; i++) {
        if (toks[i].litlen < 256) {
            lfreq[toks[i].litlen]++;
        } else {
            lfreq[257 + k_gz_len_code((int)toks[i].litlen - 256)]++;
            dfreq[k_gz_dist_code((int)toks[i].dist)]++;
        }
    }
    uint8_t ll[286], dl[30];
    uint16_t lc[286], dc[30];
    k_gz_build_codes(lfreq, 286, 15, ll, lc);
    k_gz_build_codes(dfreq, 30, 15, dl, dc);

    int hlit = 286;
    while (hlit > 257 && ll[hlit - 1] == 0) hlit--;
    int hdist = 30;
    while (hdist > 1 && dl[hdist - 1] == 0) hdist--;

    /* RLE encode ll[0..hlit] + dl[0..hdist] */
    uint8_t all_l[316];
    memcpy(all_l, ll, (size_t)hlit);
    memcpy(all_l + hlit, dl, (size_t)hdist);
    int nall = hlit + hdist;
    uint8_t rle_sym[320], rle_ex[320];
    int nrle = 0;
    uint32_t clfreq[19];
    memset(clfreq, 0, sizeof clfreq);
    for (int i = 0; i < nall; ) {
        uint8_t v = all_l[i];
        int run = 1;
        while (i + run < nall && all_l[i + run] == v) run++;
        if (v == 0) {
            while (run > 0) {
                if (run >= 11) {
                    int take = run > 138 ? 138 : run;
                    rle_sym[nrle] = 18; rle_ex[nrle++] = (uint8_t)(take - 11);
                    clfreq[18]++; run -= take;
                } else if (run >= 3) {
                    rle_sym[nrle] = 17; rle_ex[nrle++] = (uint8_t)(run - 3);
                    clfreq[17]++; run = 0;
                } else {
                    rle_sym[nrle] = 0; rle_ex[nrle++] = 0;
                    clfreq[0]++; run--;
                }
            }
        } else {
            rle_sym[nrle] = v; rle_ex[nrle++] = 0;
            clfreq[v]++; run--;
            while (run > 0) {
                if (run >= 3) {
                    int take = run > 6 ? 6 : run;
                    rle_sym[nrle] = 16; rle_ex[nrle++] = (uint8_t)(take - 3);
                    clfreq[16]++; run -= take;
                } else {
                    rle_sym[nrle] = v; rle_ex[nrle++] = 0;
                    clfreq[v]++; run--;
                }
            }
        }
        i += (v == 0) ? 0 : 0; /* advance handled below */
        /* Recompute run cleanly: */
        int adv = 1;
        while (i + adv < nall && all_l[i + adv] == v) adv++;
        i += adv;
    }

    uint8_t cll[19];
    uint16_t clc[19];
    k_gz_build_codes(clfreq, 19, 7, cll, clc);
    int hclen = 19;
    while (hclen > 4 && cll[k_gz_cl_order[hclen - 1]] == 0) hclen--;

    /* Compute bit costs: dynamic vs fixed vs stored */
    uint64_t dyn_bits = 3 + 5 + 5 + 4 + (uint64_t)hclen * 3;
    for (int i = 0; i < nrle; i++) {
        uint8_t s = rle_sym[i];
        dyn_bits += cll[s] + (s == 16 ? 2 : (s == 17 ? 3 : (s == 18 ? 7 : 0)));
    }
    uint64_t fix_bits = 3;
    for (int s = 0; s < 286; s++) {
        if (!lfreq[s]) continue;
        uint64_t ex = (s >= 257) ? k_gz_len_extra[s - 257] : 0;
        dyn_bits += (uint64_t)lfreq[s] * (ll[s] + ex);
        uint64_t fl = (s <= 143) ? 8 : (s <= 255 ? 9 : (s <= 279 ? 7 : 8));
        fix_bits += (uint64_t)lfreq[s] * (fl + ex);
    }
    for (int s = 0; s < 30; s++) {
        if (!dfreq[s]) continue;
        uint64_t ex = k_gz_dist_extra[s];
        dyn_bits += (uint64_t)dfreq[s] * (dl[s] + ex);
        fix_bits += (uint64_t)dfreq[s] * (5 + ex);
    }
    uint64_t stored_bits = (blk_len <= 65535) ? (3 + 7 + 32 + (uint64_t)blk_len * 8) : (uint64_t)-1;

    if (stored_bits <= dyn_bits && stored_bits <= fix_bits) {
        k_gz_bw_put(bw, (uint32_t)is_final, 1);
        k_gz_bw_put(bw, 0, 2);
        k_gz_bw_flush_byte(bw);
        uint8_t hdr[4];
        uint16_t l16 = (uint16_t)blk_len, n16 = (uint16_t)(~l16);
        hdr[0] = (uint8_t)(l16 & 0xFFu); hdr[1] = (uint8_t)(l16 >> 8);
        hdr[2] = (uint8_t)(n16 & 0xFFu); hdr[3] = (uint8_t)(n16 >> 8);
        k_gz_bw_bytes(bw, hdr, 4);
        k_gz_bw_bytes(bw, blk_src, blk_len);
        return;
    }

    if (fix_bits <= dyn_bits) {
        k_gz_bw_put(bw, (uint32_t)is_final, 1);
        k_gz_bw_put(bw, 1, 2);
        for (int i = 0; i <= 143; i++) ll[i] = 8;
        for (int i = 144; i <= 255; i++) ll[i] = 9;
        for (int i = 256; i <= 279; i++) ll[i] = 7;
        for (int i = 280; i <= 285; i++) ll[i] = 8;
        uint16_t fnext[10] = {0,0,0,0,0,0,0,0,0x30,0x190};
        for (int i = 0; i < 286; i++) {
            uint16_t c = (i <= 143) ? fnext[8]++ : (i <= 255 ? fnext[9]++ : (i <= 279 ? fnext[7]++ : fnext[8]++));
            lc[i] = k_gz_rev_bits(c, ll[i]);
        }
        for (int i = 0; i < 30; i++) { dl[i] = 5; dc[i] = k_gz_rev_bits((uint16_t)i, 5); }
    } else {
        k_gz_bw_put(bw, (uint32_t)is_final, 1);
        k_gz_bw_put(bw, 2, 2);
        k_gz_bw_put(bw, (uint32_t)(hlit - 257), 5);
        k_gz_bw_put(bw, (uint32_t)(hdist - 1), 5);
        k_gz_bw_put(bw, (uint32_t)(hclen - 4), 4);
        for (int i = 0; i < hclen; i++) k_gz_bw_put(bw, cll[k_gz_cl_order[i]], 3);
        for (int i = 0; i < nrle; i++) {
            uint8_t s = rle_sym[i];
            k_gz_bw_put(bw, clc[s], cll[s]);
            if (s == 16) k_gz_bw_put(bw, rle_ex[i], 2);
            else if (s == 17) k_gz_bw_put(bw, rle_ex[i], 3);
            else if (s == 18) k_gz_bw_put(bw, rle_ex[i], 7);
        }
    }

    for (size_t i = 0; i < ntoks; i++) {
        uint16_t v = toks[i].litlen;
        if (v < 256) {
            k_gz_bw_put(bw, lc[v], ll[v]);
        } else {
            int mlen = (int)v - 256;
            int li = k_gz_len_code(mlen);
            k_gz_bw_put(bw, lc[257 + li], ll[257 + li]);
            if (k_gz_len_extra[li]) k_gz_bw_put(bw, (uint32_t)(mlen - k_gz_len_base[li]), k_gz_len_extra[li]);
            int dist = (int)toks[i].dist;
            int di = k_gz_dist_code(dist);
            k_gz_bw_put(bw, dc[di], dl[di]);
            if (k_gz_dist_extra[di]) k_gz_bw_put(bw, (uint32_t)(dist - k_gz_dist_base[di]), k_gz_dist_extra[di]);
        }
    }
    k_gz_bw_put(bw, lc[256], ll[256]);
}

static inline uint32_t k_gz_hash3(const uint8_t *p) {
    uint32_t v = ((uint32_t)p[0] << 16) | ((uint32_t)p[1] << 8) | (uint32_t)p[2];
    return ((v * 2654435761u) >> 17) & 0x7FFFu;
}

static size_t k_gz_match_len(const uint8_t *a, const uint8_t *b, size_t max_len) {
    size_t n = 0;
    while (n + 8 <= max_len) {
        uint64_t va, vb;
        memcpy(&va, a + n, 8);
        memcpy(&vb, b + n, 8);
        uint64_t diff = va ^ vb;
        if (diff != 0) {
            while (n < max_len && a[n] == b[n]) n++;
            return n;
        }
        n += 8;
    }
    while (n < max_len && a[n] == b[n]) n++;
    return n;
}

K_API uint8_t k_gzip_compress(sl_u8 src, int32_t level, k_rref out) {
    if (src.len < 0) return 0;
    int lvl = level < 0 ? 6 : (level > 9 ? 9 : level);
    const uint8_t *p = src.data;
    size_t len = (size_t)src.len;
    k_gz_bw bw;
    memset(&bw, 0, sizeof bw);
    k_gz_bw_grow(&bw, len / 2 + 64);
    static const uint8_t hdr[10] = {0x1F, 0x8B, 0x08, 0, 0, 0, 0, 0, 0, 0xFF};
    k_gz_bw_bytes(&bw, hdr, 10);

    if (len == 0) {
        k_gz_bw_put(&bw, 1, 1); /* BFINAL=1 */
        k_gz_bw_put(&bw, 1, 2); /* BTYPE=fixed */
        k_gz_bw_put(&bw, 0, 7); /* EOB (256) */
    } else if (lvl == 0) {
        size_t pos = 0;
        while (pos < len) {
            size_t chunk = len - pos;
            if (chunk > 65535) chunk = 65535;
            int is_fin = (pos + chunk == len);
            k_gz_bw_put(&bw, (uint32_t)is_fin, 1);
            k_gz_bw_put(&bw, 0, 2);
            k_gz_bw_flush_byte(&bw);
            uint8_t sh[4];
            uint16_t l16 = (uint16_t)chunk, n16 = (uint16_t)(~l16);
            sh[0] = (uint8_t)(l16 & 0xFFu); sh[1] = (uint8_t)(l16 >> 8);
            sh[2] = (uint8_t)(n16 & 0xFFu); sh[3] = (uint8_t)(n16 >> 8);
            k_gz_bw_bytes(&bw, sh, 4);
            k_gz_bw_bytes(&bw, p + pos, chunk);
            pos += chunk;
        }
    } else {
        const size_t HASH_SZ = 32768;
        const size_t WIN_SZ  = 32768;
        const size_t BLK_MAX = 65536;
        int32_t *head = k_rt_fi("rt.os.gz_oom") ? NULL : (int32_t *)malloc(HASH_SZ * sizeof(int32_t));
        int32_t *prev = (int32_t *)malloc(WIN_SZ * sizeof(int32_t));
        k_gz_tok *toks = (k_gz_tok *)malloc(BLK_MAX * sizeof(k_gz_tok));
        if (!head || !prev || !toks) {
            free(head); free(prev); free(toks); free(bw.data);
            return 0;
        }
        for (size_t i = 0; i < HASH_SZ; i++) head[i] = -1;
        for (size_t i = 0; i < WIN_SZ; i++) prev[i] = -1;

        static const int chain_tbl[10] = {0, 4, 8, 16, 24, 32, 48, 96, 192, 512};
        static const int nice_tbl[10]  = {0, 16, 32, 48, 64, 96, 128, 192, 258, 258};
        int max_chain = chain_tbl[lvl];
        size_t nice_len = (size_t)nice_tbl[lvl];
        int do_lazy = (lvl >= 4);

        size_t pos = 0, blk_start = 0, ntoks = 0;
        while (pos < len) {
            size_t best_len = 0, best_dist = 0;
            if (pos + 3 <= len && pos <= (size_t)INT32_MAX) {
                uint32_t h = k_gz_hash3(p + pos);
                int32_t cand = head[h];
                prev[pos & 32767u] = cand;
                head[h] = (int32_t)pos;
                size_t max_l = len - pos;
                if (max_l > 258) max_l = 258;
                int steps = max_chain;
                while (cand >= 0 && steps-- > 0) {
                    size_t dist = pos - (size_t)cand;
                    if (dist == 0 || dist > 32768) break;
                    if (p[(size_t)cand + best_len] == p[pos + best_len] &&
                        p[(size_t)cand] == p[pos] && p[(size_t)cand + 1] == p[pos + 1]) {
                        size_t ml = k_gz_match_len(p + (size_t)cand, p + pos, max_l);
                        if (ml > best_len) {
                            best_len = ml;
                            best_dist = dist;
                            if (best_len >= nice_len || best_len >= max_l) break;
                        }
                    }
                    int32_t nxt = prev[(size_t)cand & 32767u];
                    if (nxt >= cand) break;
                    cand = nxt;
                }
            }
            /* Lazy matching at level >= 4: check pos + 1 for a strictly longer match */
            if (do_lazy && best_len >= 3 && best_len < nice_len && best_len + 2 <= len - pos) {
                size_t np = pos + 1;
                uint32_t h2 = k_gz_hash3(p + np);
                int32_t cand = head[h2];
                size_t max_l2 = len - np;
                if (max_l2 > 258) max_l2 = 258;
                size_t lazy_len = best_len;
                int steps = max_chain / 2;
                while (cand >= 0 && steps-- > 0) {
                    size_t dist = np - (size_t)cand;
                    if (dist == 0 || dist > 32768) break;
                    if (p[(size_t)cand + lazy_len] == p[np + lazy_len] &&
                        p[(size_t)cand] == p[np]) {
                        size_t ml = k_gz_match_len(p + (size_t)cand, p + np, max_l2);
                        if (ml > lazy_len) { lazy_len = ml; break; }
                    }
                    int32_t nxt = prev[(size_t)cand & 32767u];
                    if (nxt >= cand) break;
                    cand = nxt;
                }
                if (lazy_len > best_len + 1) best_len = 0; /* defer to pos + 1 */
            }

            if (best_len >= 3) {
                toks[ntoks].litlen = (uint16_t)(256 + best_len);
                toks[ntoks].dist = (uint16_t)best_dist;
                ntoks++;
                size_t end_p = pos + best_len;
                for (size_t ins = pos + 1; ins < end_p && ins + 3 <= len; ins++) {
                    uint32_t hi = k_gz_hash3(p + ins);
                    prev[ins & 32767u] = head[hi];
                    head[hi] = (int32_t)ins;
                }
                pos = end_p;
            } else {
                toks[ntoks].litlen = p[pos];
                toks[ntoks].dist = 0;
                ntoks++;
                pos++;
            }
            if (ntoks == BLK_MAX && pos < len) {
                k_gz_emit_block(&bw, p + blk_start, pos - blk_start, toks, ntoks, 0);
                blk_start = pos;
                ntoks = 0;
            }
        }
        k_gz_emit_block(&bw, p + blk_start, pos - blk_start, toks, ntoks, 1);
        free(head); free(prev); free(toks);
    }

    k_gz_bw_flush_byte(&bw);
    uint32_t crc = k_gz_crc32(p, len);
    uint32_t isz = (uint32_t)len;
    uint8_t tr[8] = {
        (uint8_t)(crc & 0xFFu), (uint8_t)((crc >> 8) & 0xFFu),
        (uint8_t)((crc >> 16) & 0xFFu), (uint8_t)(crc >> 24),
        (uint8_t)(isz & 0xFFu), (uint8_t)((isz >> 8) & 0xFFu),
        (uint8_t)((isz >> 16) & 0xFFu), (uint8_t)(isz >> 24)
    };
    k_gz_bw_bytes(&bw, tr, 8);
    if (bw.oom) { free(bw.data); return 0; }
    k_bld_append(out, bw.data, (int64_t)bw.len);
    free(bw.data);
    return 1;
}

/* ============================================================================
   Thread-Safe Atomics & Wakeable CancelToken (stdlib/sync.k)
   ============================================================================ */

#if !defined(_WIN32) && !defined(__wasi__)

K_API uint64_t k_sync_atomic_new(int64_t init) {
    int64_t *p = (int64_t *)calloc(1, sizeof(int64_t));
    if (!p) return 0;
    __atomic_store_n(p, init, __ATOMIC_SEQ_CST);
    return (uint64_t)(uintptr_t)p;
}
K_API int64_t k_sync_atomic_load(uint64_t h) {
    if (!h) return 0;
    return __atomic_load_n((int64_t *)(uintptr_t)h, __ATOMIC_SEQ_CST);
}
K_API void k_sync_atomic_store(uint64_t h, int64_t v) {
    if (!h) return;
    __atomic_store_n((int64_t *)(uintptr_t)h, v, __ATOMIC_SEQ_CST);
}
K_API int64_t k_sync_atomic_fetch_add(uint64_t h, int64_t delta) {
    if (!h) return 0;
    return __atomic_fetch_add((int64_t *)(uintptr_t)h, delta, __ATOMIC_SEQ_CST);
}
K_API uint8_t k_sync_atomic_cas(uint64_t h, int64_t expected, int64_t desired) {
    if (!h) return 0;
    int64_t exp = expected;
    return __atomic_compare_exchange_n((int64_t *)(uintptr_t)h, &exp, desired, 0,
                                       __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST) ? 1 : 0;
}
K_API void k_sync_atomic_free(uint64_t h) {
    if (h) free((void *)(uintptr_t)h);
}

typedef struct {
    int32_t refcount;
    int32_t canceled;
    int32_t done;
    int pipe_rd;
    int pipe_wr;
    pthread_mutex_t mu;
    pthread_cond_t cv;
} k_sync_cancel;

K_API uint64_t k_sync_cancel_new(void) {
    k_sync_cancel *c = (k_sync_cancel *)calloc(1, sizeof(k_sync_cancel));
    if (!c) return 0;
    int fds[2] = {-1, -1};
    if (k_posix_pipe_cloexec(fds, 1) != 0) { free(c); return 0; }
    c->refcount = 1;
    c->canceled = 0;
    c->done = 0;
    c->pipe_rd = fds[0];
    c->pipe_wr = fds[1];
    pthread_mutex_init(&c->mu, NULL);
    pthread_cond_init(&c->cv, NULL);
    return (uint64_t)(uintptr_t)c;
}

K_API uint64_t k_sync_cancel_clone(uint64_t tok) {
    if (!tok) return 0;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    __atomic_fetch_add(&c->refcount, 1, __ATOMIC_SEQ_CST);
    return tok;
}

K_API void k_sync_cancel_trigger(uint64_t tok) {
    if (!tok) return;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    int32_t prev = __atomic_exchange_n(&c->canceled, 1, __ATOMIC_SEQ_CST);
    if (prev == 0 && c->pipe_wr >= 0) {
        uint8_t b = 1;
        ssize_t w = write(c->pipe_wr, &b, 1);
        (void)w;
    }
}

K_API uint8_t k_sync_cancel_is_canceled(uint64_t tok) {
    if (!tok) return 0;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    return __atomic_load_n(&c->canceled, __ATOMIC_SEQ_CST) ? 1 : 0;
}

K_API void k_sync_cancel_mark_done(uint64_t tok) {
    if (!tok) return;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    pthread_mutex_lock(&c->mu);
    __atomic_store_n(&c->done, 1, __ATOMIC_SEQ_CST);
    pthread_cond_broadcast(&c->cv);
    pthread_mutex_unlock(&c->mu);
}

K_API uint8_t k_sync_cancel_wait_done(uint64_t tok, int64_t timeout_ms) {
    if (!tok) return 1;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    pthread_mutex_lock(&c->mu);
    if (!__atomic_load_n(&c->done, __ATOMIC_SEQ_CST) && timeout_ms != 0) {
        if (timeout_ms < 0) {
            while (!__atomic_load_n(&c->done, __ATOMIC_SEQ_CST)) {
                pthread_cond_wait(&c->cv, &c->mu);
            }
        } else {
            struct timespec ts;
            clock_gettime(CLOCK_REALTIME, &ts);
            ts.tv_sec += (time_t)(timeout_ms / 1000);
            ts.tv_nsec += (long)((timeout_ms % 1000) * 1000000L);
            if (ts.tv_nsec >= 1000000000L) { ts.tv_sec += 1; ts.tv_nsec -= 1000000000L; }
            while (!__atomic_load_n(&c->done, __ATOMIC_SEQ_CST)) {
                if (pthread_cond_timedwait(&c->cv, &c->mu, &ts) == ETIMEDOUT) break;
            }
        }
    }
    uint8_t ok = __atomic_load_n(&c->done, __ATOMIC_SEQ_CST) ? 1 : 0;
    pthread_mutex_unlock(&c->mu);
    return ok;
}

K_API int64_t k_sync_cancel_poll_fd(uint64_t tok) {
    if (!tok) return 0;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    return c->pipe_rd >= 0 ? ((int64_t)c->pipe_rd + 1) : 0;
}

K_API void k_sync_cancel_release(uint64_t tok) {
    if (!tok) return;
    k_sync_cancel *c = (k_sync_cancel *)(uintptr_t)tok;
    if (__atomic_sub_fetch(&c->refcount, 1, __ATOMIC_SEQ_CST) == 0) {
        if (c->pipe_rd >= 0) close(c->pipe_rd);
        if (c->pipe_wr >= 0) close(c->pipe_wr);
        pthread_cond_destroy(&c->cv);
        pthread_mutex_destroy(&c->mu);
        free(c);
    }
}

/* ============================================================================
   System Facts, Non-Following lstat/read_dir & Apple GPU Probe
   ============================================================================ */

K_API uint8_t k_os_uname_release(k_rref out) {
    struct utsname u;
    if (uname(&u) != 0) return 0;
    k_bld_append(out, u.release, (int64_t)strlen(u.release));
    return 1;
}

K_API int64_t k_os_cpu_count(void) {
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    return n > 0 ? (int64_t)n : 0;
}

K_API uint8_t k_os_cpu_brand(k_rref out) {
#ifdef __APPLE__
    char buf[256];
    size_t n = sizeof(buf) - 1;
    if (sysctlbyname("machdep.cpu.brand_string", buf, &n, NULL, 0) != 0 || n == 0) return 0;
    while (n > 0 && buf[n - 1] == '\0') n--;
    if (n == 0) return 0;
    k_bld_append(out, buf, (int64_t)n);
    return 1;
#elif defined(__linux__)
    FILE *f = fopen("/proc/cpuinfo", "r");
    if (!f) return 0;
    char line[512];
    uint8_t found = 0;
    while (fgets(line, sizeof line, f)) {
        if (strncmp(line, "model name", 10) == 0 || strncmp(line, "Hardware", 8) == 0) {
            char *colon = strchr(line, ':');
            if (!colon) continue;
            colon++;
            while (*colon == ' ' || *colon == '\t') colon++;
            size_t len = strlen(colon);
            while (len > 0 && (colon[len - 1] == '\n' || colon[len - 1] == '\r' || colon[len - 1] == ' ')) len--;
            if (len > 0) { k_bld_append(out, colon, (int64_t)len); found = 1; break; }
        }
    }
    fclose(f);
    return found;
#else
    (void)out;
    return 0;
#endif
}

K_API int64_t k_os_mem_total_bytes(void) {
#ifdef __APPLE__
    uint64_t mem = 0;
    size_t sz = sizeof mem;
    return sysctlbyname("hw.memsize", &mem, &sz, NULL, 0) == 0 ? (int64_t)mem : 0;
#elif defined(__linux__)
    long pages = sysconf(_SC_PHYS_PAGES);
    long ps = sysconf(_SC_PAGESIZE);
    return (pages > 0 && ps > 0) ? (int64_t)pages * (int64_t)ps : 0;
#else
    return 0;
#endif
}

K_API int64_t k_os_mem_available_bytes(void) {
#ifdef __APPLE__
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    vm_size_t ps = 0;
    host_page_size(mach_host_self(), &ps);
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &count) != KERN_SUCCESS) return 0;
    return (int64_t)((uint64_t)(vm.free_count + vm.inactive_count) * (uint64_t)ps);
#elif defined(__linux__)
    FILE *f = k_rt_fi("rt.os.meminfo_fail") ? NULL : fopen("/proc/meminfo", "r");
    if (f) {
        char line[256];
        int64_t kb = -1;
        while (fgets(line, sizeof line, f)) {
            if (strncmp(line, "MemAvailable:", 13) == 0) {
                char *p = line + 13;
                while (*p == ' ' || *p == '\t') p++;
                kb = strtoll(p, NULL, 10);
                break;
            }
        }
        fclose(f);
        if (kb >= 0) return kb * 1024LL;
    }
    long pages = sysconf(_SC_AVPHYS_PAGES);
    long ps = sysconf(_SC_PAGESIZE);
    return (pages > 0 && ps > 0) ? (int64_t)pages * (int64_t)ps : 0;
#else
    return 0;
#endif
}

K_API uint8_t k_os_disk_stats(sl_u8 path, int64_t *total_out, int64_t *avail_out) {
    int64_t z = 0;
    if (total_out) memcpy(total_out, &z, sizeof z);
    if (avail_out) memcpy(avail_out, &z, sizeof z);
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    struct statvfs v;
    if (statvfs(p, &v) != 0) return 0;
    int64_t tot = (int64_t)((uint64_t)v.f_blocks * (uint64_t)v.f_frsize);
    int64_t av  = (int64_t)((uint64_t)v.f_bavail * (uint64_t)v.f_frsize);
    if (total_out) memcpy(total_out, &tot, sizeof tot);
    if (avail_out) memcpy(avail_out, &av, sizeof av);
    return 1;
}

#ifdef __linux__
static uint8_t k_os_read_uuid_file(const char *path, k_rref out) {
    FILE *f = k_rt_fi("rt.os.host_uuid_fail") ? NULL : fopen(path, "r");
    if (!f) return 0;
    char buf[64];
    size_t n = fread(buf, 1, sizeof(buf) - 1, f);
    fclose(f);
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r' || buf[n - 1] == ' ')) n--;
    if (n == 36) {
        for (size_t j = 0; j < 36; j++) if (buf[j] >= 'a' && buf[j] <= 'f') buf[j] = (char)(buf[j] - 'a' + 'A');
        k_bld_append(out, buf, 36);
        return 1;
    }
    if (n == 32) {
        char fmt[37];
        for (size_t j = 0; j < 32; j++) if (buf[j] >= 'a' && buf[j] <= 'f') buf[j] = (char)(buf[j] - 'a' + 'A');
        snprintf(fmt, sizeof fmt, "%.8s-%.4s-%.4s-%.4s-%.12s", buf, buf + 8, buf + 12, buf + 16, buf + 20);
        k_bld_append(out, fmt, 36);
        return 1;
    }
    return 0;
}
#endif
K_API uint8_t k_os_host_uuid(k_rref out) {
#ifdef __APPLE__
    unsigned char raw[16];
    struct timespec wait = {0, 0};
    if (gethostuuid(raw, &wait) != 0) return 0;
    char text[37];
    snprintf(text, sizeof text,
             "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
             raw[0], raw[1], raw[2], raw[3], raw[4], raw[5], raw[6], raw[7],
             raw[8], raw[9], raw[10], raw[11], raw[12], raw[13], raw[14], raw[15]);
    k_bld_append(out, text, 36);
    return 1;
#elif defined(__linux__)
    const char *paths[2] = {"/sys/class/dmi/id/product_uuid", "/etc/machine-id"};
    if (!k_rt_fi("rt.os.host_uuid_none")) {
        for (int i = 0; i < 2; i++) {
            if (k_os_read_uuid_file(paths[i], out)) return 1;
        }
    }
    return 0;
#else
    (void)out;
    return 0;
#endif
}

K_API uint8_t k_os_lstat(sl_u8 path, int32_t *kind_out, int32_t *mode_out, int64_t *size_out, int64_t *mtime_out) {
    int32_t z32 = 0; int64_t z64 = 0;
    if (kind_out)  memcpy(kind_out,  &z32, sizeof z32);
    if (mode_out)  memcpy(mode_out,  &z32, sizeof z32);
    if (size_out)  memcpy(size_out,  &z64, sizeof z64);
    if (mtime_out) memcpy(mtime_out, &z64, sizeof z64);
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    struct stat st;
    if (lstat(p, &st) != 0) return 0;
    int32_t kind = 4;
    if (S_ISREG(st.st_mode)) kind = 1;
    else if (S_ISDIR(st.st_mode)) kind = 2;
    else if (S_ISLNK(st.st_mode)) kind = 3;
    int32_t mode = (int32_t)(st.st_mode & 07777);
    int64_t sz = (int64_t)st.st_size;
    int64_t mt = (int64_t)st.st_mtime;
    if (kind_out)  memcpy(kind_out,  &kind, sizeof kind);
    if (mode_out)  memcpy(mode_out,  &mode, sizeof mode);
    if (size_out)  memcpy(size_out,  &sz,   sizeof sz);
    if (mtime_out) memcpy(mtime_out, &mt,   sizeof mt);
    return 1;
}

K_API uint8_t k_os_read_dir_typed(sl_u8 path, k_rref out) {
    char p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    DIR *d = opendir(p);
    if (!d) return 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0) continue;
        char kch = '?';
#ifdef DT_REG
        if (e->d_type == DT_REG) kch = 'f';
        else if (e->d_type == DT_DIR) kch = 'd';
        else if (e->d_type == DT_LNK) kch = 'l';
        else if (e->d_type != DT_UNKNOWN) kch = 'o';
#endif
        k_bld_append(out, &kch, 1);
        k_bld_append(out, e->d_name, (int64_t)strlen(e->d_name));
        char nl = '\n';
        k_bld_append(out, &nl, 1);
    }
    closedir(d);
    return 1;
}

K_API uint8_t k_os_sysctl_u64(sl_u8 name, uint64_t *out_val) {
    uint64_t z = 0;
    if (out_val) memcpy(out_val, &z, sizeof z);
#ifdef __APPLE__
    char n[256];
    if (!k_os_cstr(name, n, sizeof n) || !n[0]) return 0;
    uint64_t v = 0;
    size_t sz = sizeof v;
    if (sysctlbyname(n, &v, &sz, NULL, 0) != 0) return 0;
    if (sz == 4) {
        uint32_t v32 = 0;
        memcpy(&v32, &v, 4);
        v = (uint64_t)v32;
    }
    if (out_val) memcpy(out_val, &v, sizeof v);
    return 1;
#else
    (void)name;
    return 0;
#endif
}

K_API uint8_t k_os_sysctl_str(sl_u8 name, k_rref out) {
#ifdef __APPLE__
    char n[256];
    if (!k_os_cstr(name, n, sizeof n) || !n[0]) return 0;
    size_t sz = 0;
    if (sysctlbyname(n, NULL, &sz, NULL, 0) != 0 || sz == 0 || sz > 65536) return 0;
    char *buf = (char *)malloc(sz + 1);
    if (!buf) return 0;
    if (sysctlbyname(n, buf, &sz, NULL, 0) != 0) { free(buf); return 0; }
    while (sz > 0 && buf[sz - 1] == '\0') sz--;
    if (sz > 0) k_bld_append(out, buf, (int64_t)sz);
    free(buf);
    return 1;
#else
    (void)name; (void)out;
    return 0;
#endif
}

K_API int64_t k_sys_apple_gpu_wired_limit_mb(void) {
#ifdef __APPLE__
    static void *iokit_lib = NULL;
    static void *(*p_matching)(const char *) = NULL;
    static unsigned int (*p_get)(unsigned int, void *) = NULL;
    static int (*p_release)(unsigned int) = NULL;
    static int probed = 0;
    if (!probed) {
        iokit_lib = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY | RTLD_LOCAL);
        if (iokit_lib) {
            p_matching = (void *(*)(const char *))dlsym(iokit_lib, "IOServiceMatching");
            p_get = (unsigned int (*)(unsigned int, void *))dlsym(iokit_lib, "IOServiceGetMatchingService");
            p_release = (int (*)(unsigned int))dlsym(iokit_lib, "IOObjectRelease");
        }
        probed = 1;
    }
    if (!p_matching || !p_get || !p_release) return -1;
    void *m = p_matching("IOAccelerator");
    if (!m) return -1;
    unsigned int svc = p_get(0, m);
    if (!svc) return -1;
    p_release(svc);
    uint64_t limit = 0;
    size_t sz = sizeof limit;
    if (!k_rt_fi("rt.os.apple_gpu_sysctl_fail") &&
        sysctlbyname("iogpu.wired_limit_mb", &limit, &sz, NULL, 0) == 0) return (int64_t)limit;
    return errno == ENOENT ? 0 : -1;
#else
    return -1;
#endif
}

/* ============================================================================
   DNS-First IP Resolution, Numeric-IP Connect, Multi-FD Poll, Abortive Close
   ============================================================================ */

K_API uint8_t k_net_resolve(sl_u8 host, k_rref out) {
    char h[512];
    if (!k_os_cstr(host, h, sizeof h) || !h[0]) return 0;
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(h, NULL, &hints, &res) != 0 || !res) return 0;
    int count = 0;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        char ip[INET6_ADDRSTRLEN];
        const void *addr = NULL;
        if (ai->ai_family == AF_INET) addr = &((struct sockaddr_in *)ai->ai_addr)->sin_addr;
        else if (ai->ai_family == AF_INET6) addr = &((struct sockaddr_in6 *)ai->ai_addr)->sin6_addr;
        if (addr && inet_ntop(ai->ai_family, addr, ip, sizeof ip)) {
            k_bld_append(out, ip, (int64_t)strlen(ip));
            char nl = '\n';
            k_bld_append(out, &nl, 1);
            count++;
        }
    }
    freeaddrinfo(res);
    return count > 0 ? 1 : 0;
}

K_API int64_t k_net_connect_ip(sl_u8 ip, int32_t port, int32_t timeout_ms, int64_t cancel_fd) {
    char ip_s[128];
    if (!k_os_cstr(ip, ip_s, sizeof ip_s) || !ip_s[0] || port < 1 || port > 65535) return -1;
    struct sockaddr_storage ss;
    socklen_t slen = 0;
    memset(&ss, 0, sizeof ss);
    struct in_addr in4;
    struct in6_addr in6;
    if (inet_pton(AF_INET, ip_s, &in4) == 1) {
        struct sockaddr_in *a = (struct sockaddr_in *)&ss;
        a->sin_family = AF_INET;
        a->sin_port = htons((uint16_t)port);
        a->sin_addr = in4;
        slen = sizeof(*a);
    } else if (inet_pton(AF_INET6, ip_s, &in6) == 1) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)&ss;
        a->sin6_family = AF_INET6;
        a->sin6_port = htons((uint16_t)port);
        a->sin6_addr = in6;
        slen = sizeof(*a);
    } else {
        return -1;
    }
    int s = k_net_socket_cloexec(ss.ss_family, SOCK_STREAM, 0);
    if (s < 0) return -1;
    k_net_prep_sock(s);
    int fl = fcntl(s, F_GETFL);
    if (fl >= 0) fcntl(s, F_SETFL, fl | O_NONBLOCK);
    int r = connect(s, (struct sockaddr *)&ss, slen);
    if (r != 0 && errno == EINPROGRESS) {
        int64_t deadline = timeout_ms > 0 ? k_os_clock_ns() + (int64_t)timeout_ms * 1000000LL : 0;
        for (;;) {
            int wait_ms = -1;
            if (timeout_ms > 0) {
                int64_t rem = deadline - k_os_clock_ns();
                if (rem <= 0) { r = -1; break; }
                wait_ms = (int)((rem + 999999LL) / 1000000LL);
            } else if (timeout_ms == 0) {
                wait_ms = 0;
            }
            struct pollfd pfds[2];
            nfds_t nfds = 1;
            pfds[0].fd = s; pfds[0].events = POLLOUT; pfds[0].revents = 0;
            if (cancel_fd > 0) {
                pfds[1].fd = (int)(cancel_fd - 1);
                pfds[1].events = POLLIN;
                pfds[1].revents = 0;
                nfds = 2;
            }
            int pr = k_rt_fi("rt.os.connect_ip_poll_eintr") ? (errno = EINTR, -1)
                   : k_rt_fi("rt.os.connect_ip_poll_err") ? (errno = EBADF, -1)
                   : poll(pfds, nfds, wait_ms);
            if (pr < 0) {
                if (errno == EINTR) continue;
                r = -1; break;
            }
            if (pr == 0) { r = -1; break; }
            if (nfds == 2 && (pfds[1].revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL))) {
                r = -1; break;
            }
            if (pfds[0].revents & (POLLOUT | POLLERR | POLLHUP)) {
                int soerr = 0;
                socklen_t elen = sizeof soerr;
                if (getsockopt(s, SOL_SOCKET, SO_ERROR, &soerr, &elen) == 0 && soerr == 0) r = 0;
                else r = -1;
                break;
            }
        }
    }
    if (fl >= 0) fcntl(s, F_SETFL, fl);
    if (r != 0) { close(s); return -1; }
    k_net_enable_nodelay_fd(s);
    return (int64_t)s + 1;
}

K_API int32_t k_net_poll_multi(int64_t sock_h, int32_t events, int64_t cancel_h, int64_t peer_h, int32_t timeout_ms) {
    struct pollfd pfds[3];
    int map[3];
    nfds_t n = 0;
    if (sock_h > 0 && events != 0) {
        pfds[n].fd = (int)(sock_h - 1);
        pfds[n].events = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
        pfds[n].revents = 0;
        map[n] = 1;
        n++;
    }
    if (cancel_h > 0) {
        pfds[n].fd = (int)(cancel_h - 1);
        pfds[n].events = POLLIN;
        pfds[n].revents = 0;
        map[n] = 2;
        n++;
    }
    if (peer_h > 0) {
        pfds[n].fd = (int)(peer_h - 1);
        pfds[n].events = POLLIN;
        pfds[n].revents = 0;
        map[n] = 4;
        n++;
    }
    if (n == 0) return 0;
    int pr;
    do { pr = poll(pfds, n, timeout_ms); } while (pr < 0 && errno == EINTR);
    if (pr <= 0) return pr;
    int32_t mask = 0;
    for (nfds_t i = 0; i < n; i++) {
        if (pfds[i].revents != 0) mask |= map[i];
    }
    return mask;
}

K_API void k_net_close_abort(int64_t handle) {
    if (handle <= 0) return;
    int fd = (int)(handle - 1);
#ifdef K_HAVE_IO_REACTOR
    k_reactor_on_fd_close(fd);
#endif
    struct linger lg;
    lg.l_onoff = 1;
    lg.l_linger = 0;
    setsockopt(fd, SOL_SOCKET, SO_LINGER, &lg, sizeof lg);
    close(fd);
}

/* ============================================================================
   Native TLS 1.2 / 1.3 Client & Server Transport (lazy dlopen OpenSSL/LibreSSL)
   ============================================================================ */

typedef struct {
    int loaded;
    int ok;
    void *ssl_lib;
    void *crypto_lib;
    void *(*TLS_client_method)(void);
    void *(*TLS_server_method)(void);
    void *(*SSL_CTX_new)(void *);
    void  (*SSL_CTX_free)(void *);
    long  (*SSL_CTX_ctrl)(void *, int, long, void *);
    int   (*SSL_CTX_set_default_verify_paths)(void *);
    int   (*SSL_CTX_load_verify_locations)(void *, const char *, const char *);
    void  (*SSL_CTX_set_verify)(void *, int, void *);
    int   (*SSL_CTX_use_certificate_chain_file)(void *, const char *);
    int   (*SSL_CTX_use_PrivateKey_file)(void *, const char *, int);
    int   (*SSL_CTX_check_private_key)(void *);
    void *(*SSL_new)(void *);
    void  (*SSL_free)(void *);
    int   (*SSL_set_fd)(void *, int);
    long  (*SSL_ctrl)(void *, int, long, void *);
    int   (*SSL_connect)(void *);
    int   (*SSL_accept)(void *);
    int   (*SSL_read)(void *, void *, int);
    int   (*SSL_write)(void *, const void *, int);
    int   (*SSL_get_error)(const void *, int);
    int   (*SSL_pending)(const void *);
    int   (*SSL_shutdown)(void *);
    void *(*SSL_get0_param)(void *);
    int   (*X509_VERIFY_PARAM_set1_host)(void *, const char *, size_t);
    int   (*X509_VERIFY_PARAM_set1_ip_asc)(void *, const char *);
    unsigned long (*ERR_get_error)(void);
    void  (*ERR_error_string_n)(unsigned long, char *, size_t);
    void  (*ERR_clear_error)(void);
} k_tls_api;

static k_tls_api g_k_tls;
static pthread_mutex_t g_k_tls_mu = PTHREAD_MUTEX_INITIALIZER;

static void *k_tls_sym(void *a, void *b, const char *name) {
    void *p = a ? dlsym(a, name) : NULL;
    if (!p && b) p = dlsym(b, name);
    return p;
}

static int k_tls_ensure_loaded(void) {
    pthread_mutex_lock(&g_k_tls_mu);
    if (g_k_tls.loaded) {
        int ok = g_k_tls.ok;
        pthread_mutex_unlock(&g_k_tls_mu);
        return ok;
    }
    g_k_tls.loaded = 1;
#ifdef __APPLE__
    static const char *ssl_cands[] = {
        "/opt/homebrew/opt/openssl@3/lib/libssl.3.dylib",
        "/usr/local/opt/openssl@3/lib/libssl.3.dylib",
        "/usr/lib/libssl.48.dylib",
        "/usr/lib/libssl.46.dylib",
        NULL
    };
    static const char *crypto_cands[] = {
        "/opt/homebrew/opt/openssl@3/lib/libcrypto.3.dylib",
        "/usr/local/opt/openssl@3/lib/libcrypto.3.dylib",
        "/usr/lib/libcrypto.46.dylib",
        "/usr/lib/libcrypto.44.dylib",
        NULL
    };
#else
    static const char *ssl_cands[] = { "libssl.so.3", "libssl.so.1.1", "libssl.so", NULL };
    static const char *crypto_cands[] = { "libcrypto.so.3", "libcrypto.so.1.1", "libcrypto.so", NULL };
#endif
    if (!k_rt_fi("rt.os.tls_dlopen_fail")) {
        for (int i = 0; ssl_cands[i]; i++) {
            void *s = dlopen(ssl_cands[i], RTLD_LAZY | RTLD_LOCAL);
            if (s) {
                g_k_tls.ssl_lib = s;
                if (crypto_cands[i]) g_k_tls.crypto_lib = dlopen(crypto_cands[i], RTLD_LAZY | RTLD_LOCAL);
                break;
            }
        }
    }
    if (!g_k_tls.ssl_lib) {
        pthread_mutex_unlock(&g_k_tls_mu);
        return 0;
    }
    void *S = g_k_tls.ssl_lib, *C = g_k_tls.crypto_lib;
#define K_TLS_LOAD(fn) g_k_tls.fn = k_tls_sym(S, C, #fn)
    K_TLS_LOAD(TLS_client_method);
    K_TLS_LOAD(TLS_server_method);
    K_TLS_LOAD(SSL_CTX_new);
    K_TLS_LOAD(SSL_CTX_free);
    K_TLS_LOAD(SSL_CTX_ctrl);
    K_TLS_LOAD(SSL_CTX_set_default_verify_paths);
    K_TLS_LOAD(SSL_CTX_load_verify_locations);
    K_TLS_LOAD(SSL_CTX_set_verify);
    K_TLS_LOAD(SSL_CTX_use_certificate_chain_file);
    K_TLS_LOAD(SSL_CTX_use_PrivateKey_file);
    K_TLS_LOAD(SSL_CTX_check_private_key);
    K_TLS_LOAD(SSL_new);
    K_TLS_LOAD(SSL_free);
    K_TLS_LOAD(SSL_set_fd);
    K_TLS_LOAD(SSL_ctrl);
    K_TLS_LOAD(SSL_connect);
    K_TLS_LOAD(SSL_accept);
    K_TLS_LOAD(SSL_read);
    K_TLS_LOAD(SSL_write);
    K_TLS_LOAD(SSL_get_error);
    K_TLS_LOAD(SSL_pending);
    K_TLS_LOAD(SSL_shutdown);
    K_TLS_LOAD(SSL_get0_param);
    K_TLS_LOAD(X509_VERIFY_PARAM_set1_host);
    K_TLS_LOAD(X509_VERIFY_PARAM_set1_ip_asc);
    K_TLS_LOAD(ERR_get_error);
    K_TLS_LOAD(ERR_error_string_n);
    K_TLS_LOAD(ERR_clear_error);
#undef K_TLS_LOAD
    g_k_tls.ok = (g_k_tls.TLS_client_method && g_k_tls.TLS_server_method &&
                  g_k_tls.SSL_CTX_new && g_k_tls.SSL_CTX_free && g_k_tls.SSL_new &&
                  g_k_tls.SSL_free && g_k_tls.SSL_set_fd && g_k_tls.SSL_connect &&
                  g_k_tls.SSL_accept && g_k_tls.SSL_read && g_k_tls.SSL_write &&
                  g_k_tls.SSL_get_error && g_k_tls.SSL_pending && g_k_tls.SSL_shutdown) ? 1 : 0;
    int ok = g_k_tls.ok;
    pthread_mutex_unlock(&g_k_tls_mu);
    return ok;
}

typedef struct {
    void *ctx;
    void *ssl;
    int fd;
    int is_server;
    uint8_t shared_ctx;
    char err_msg[256];
} k_tls_conn;

static void *g_k_tls_default_client_ctx = NULL;

static void *k_tls_get_default_client_ctx(void) {
    pthread_mutex_lock(&g_k_tls_mu);
    void *ctx = g_k_tls_default_client_ctx;
    pthread_mutex_unlock(&g_k_tls_mu);
    if (ctx) return ctx;
    ctx = g_k_tls.SSL_CTX_new(g_k_tls.TLS_client_method());
    if (!ctx) return NULL;
    if (g_k_tls.SSL_CTX_ctrl) {
        g_k_tls.SSL_CTX_ctrl(ctx, 123 /* SSL_CTRL_SET_MIN_PROTO_VERSION */, 0x0303, NULL);
        g_k_tls.SSL_CTX_ctrl(ctx, 33  /* SSL_CTRL_MODE */, 3 /* PARTIAL_WRITE|ACCEPT_MOVING_WRITE_BUFFER */, NULL);
    }
    if (g_k_tls.SSL_CTX_set_default_verify_paths)
        g_k_tls.SSL_CTX_set_default_verify_paths(ctx);
    static const char *sys_cas[] = {
        "/etc/ssl/cert.pem",
        "/etc/ssl/certs/ca-certificates.crt",
        "/etc/pki/tls/certs/ca-bundle.crt",
        NULL
    };
    for (int i = 0; sys_cas[i]; i++) {
        if (access(sys_cas[i], R_OK) == 0 && g_k_tls.SSL_CTX_load_verify_locations) {
            if (g_k_tls.SSL_CTX_load_verify_locations(ctx, sys_cas[i], NULL) == 1) break;
        }
    }
    if (g_k_tls.SSL_CTX_set_verify) g_k_tls.SSL_CTX_set_verify(ctx, 1 /* SSL_VERIFY_PEER */, NULL);
    pthread_mutex_lock(&g_k_tls_mu);
    if (g_k_tls_default_client_ctx) {
        void *cached = g_k_tls_default_client_ctx;
        pthread_mutex_unlock(&g_k_tls_mu);
        g_k_tls.SSL_CTX_free(ctx);
        return cached;
    }
    g_k_tls_default_client_ctx = ctx;
    pthread_mutex_unlock(&g_k_tls_mu);
    return ctx;
}

static void k_tls_capture_err(k_tls_conn *tc, const char *fallback) {
    if (g_k_tls.ERR_get_error && g_k_tls.ERR_error_string_n) {
        unsigned long e = g_k_tls.ERR_get_error();
        if (e != 0) {
            g_k_tls.ERR_error_string_n(e, tc->err_msg, sizeof tc->err_msg);
            return;
        }
    }
    if (fallback) snprintf(tc->err_msg, sizeof tc->err_msg, "%s", fallback);
}

K_API uint64_t k_tls_client_open(int64_t sock_h, sl_u8 server_name, sl_u8 ca_file,
                                 sl_u8 cert_file, sl_u8 key_file, uint8_t verify_peer) {
    if (sock_h <= 0 || !k_tls_ensure_loaded()) return 0;
    int fd = (int)(sock_h - 1);
    if (g_k_tls.ERR_clear_error) g_k_tls.ERR_clear_error();
    void *ctx = NULL;
    uint8_t shared_ctx = 0;
    const char *env_ca = getenv("SSL_CERT_FILE");
    int use_cached = (verify_peer && ca_file.len == 0 && cert_file.len == 0 &&
                      key_file.len == 0 && (!env_ca || !env_ca[0]));
    if (use_cached) {
        ctx = k_tls_get_default_client_ctx();
        if (!ctx) return 0;
        shared_ctx = 1;
    } else {
        ctx = g_k_tls.SSL_CTX_new(g_k_tls.TLS_client_method());
        if (!ctx) return 0;
        /* Enforce minimum TLS 1.2 (0x0303) and non-blocking partial/moving write buffers. */
        if (g_k_tls.SSL_CTX_ctrl) {
            g_k_tls.SSL_CTX_ctrl(ctx, 123 /* SSL_CTRL_SET_MIN_PROTO_VERSION */, 0x0303, NULL);
            g_k_tls.SSL_CTX_ctrl(ctx, 33  /* SSL_CTRL_MODE */, 3 /* PARTIAL_WRITE|ACCEPT_MOVING_WRITE_BUFFER */, NULL);
        }
        if (verify_peer) {
            char ca_buf[K_OS_PATH_MAX];
            int ca_loaded = 0;
            if (ca_file.len > 0) {
                if (!k_os_cstr(ca_file, ca_buf, sizeof ca_buf)) { g_k_tls.SSL_CTX_free(ctx); return 0; }
                ca_loaded = (g_k_tls.SSL_CTX_load_verify_locations &&
                             g_k_tls.SSL_CTX_load_verify_locations(ctx, ca_buf, NULL) == 1);
                if (!ca_loaded) { g_k_tls.SSL_CTX_free(ctx); return 0; }
            } else if (env_ca && env_ca[0]) {
                ca_loaded = (g_k_tls.SSL_CTX_load_verify_locations &&
                             g_k_tls.SSL_CTX_load_verify_locations(ctx, env_ca, NULL) == 1);
                if (!ca_loaded) { g_k_tls.SSL_CTX_free(ctx); return 0; }
            }
            if (g_k_tls.SSL_CTX_set_verify) g_k_tls.SSL_CTX_set_verify(ctx, 1 /* SSL_VERIFY_PEER */, NULL);
        } else {
            if (g_k_tls.SSL_CTX_set_verify) g_k_tls.SSL_CTX_set_verify(ctx, 0 /* SSL_VERIFY_NONE */, NULL);
        }
        if (cert_file.len > 0 && key_file.len > 0) {
            char cf[K_OS_PATH_MAX], kf[K_OS_PATH_MAX];
            if (!k_os_cstr(cert_file, cf, sizeof cf) || !k_os_cstr(key_file, kf, sizeof kf) ||
                !g_k_tls.SSL_CTX_use_certificate_chain_file || !g_k_tls.SSL_CTX_use_PrivateKey_file ||
                g_k_tls.SSL_CTX_use_certificate_chain_file(ctx, cf) != 1 ||
                g_k_tls.SSL_CTX_use_PrivateKey_file(ctx, kf, 1 /* SSL_FILETYPE_PEM */) != 1 ||
                (g_k_tls.SSL_CTX_check_private_key && g_k_tls.SSL_CTX_check_private_key(ctx) != 1)) {
                g_k_tls.SSL_CTX_free(ctx);
                return 0;
            }
        }
    }
    void *ssl = g_k_tls.SSL_new(ctx);
    if (!ssl) { if (!shared_ctx) g_k_tls.SSL_CTX_free(ctx); return 0; }
    char host[512];
    if (server_name.len > 0 && k_os_cstr(server_name, host, sizeof host) && host[0]) {
        struct in_addr in4; struct in6_addr in6;
        int is_ip = (inet_pton(AF_INET, host, &in4) == 1 || inet_pton(AF_INET6, host, &in6) == 1);
        if (!is_ip && g_k_tls.SSL_ctrl) {
            g_k_tls.SSL_ctrl(ssl, 55 /* SSL_CTRL_SET_TLSEXT_HOSTNAME */, 0, host);
        }
        if (verify_peer && g_k_tls.SSL_get0_param) {
            void *param = g_k_tls.SSL_get0_param(ssl);
            if (param) {
                int v_ok = is_ip
                    ? (g_k_tls.X509_VERIFY_PARAM_set1_ip_asc && g_k_tls.X509_VERIFY_PARAM_set1_ip_asc(param, host) == 1)
                    : (g_k_tls.X509_VERIFY_PARAM_set1_host && g_k_tls.X509_VERIFY_PARAM_set1_host(param, host, strlen(host)) == 1);
                if (!v_ok) { g_k_tls.SSL_free(ssl); if (!shared_ctx) g_k_tls.SSL_CTX_free(ctx); return 0; }
            }
        }
    }
    int fl = fcntl(fd, F_GETFL);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    if (k_rt_fi("rt.os.tls_set_fd_fail") || g_k_tls.SSL_set_fd(ssl, fd) != 1) {
        g_k_tls.SSL_free(ssl);
        if (!shared_ctx) g_k_tls.SSL_CTX_free(ctx);
        return 0;
    }
    k_tls_conn *tc = (k_tls_conn *)calloc(1, sizeof(k_tls_conn));
    if (!tc) { g_k_tls.SSL_free(ssl); if (!shared_ctx) g_k_tls.SSL_CTX_free(ctx); return 0; }
    tc->ctx = ctx; tc->ssl = ssl; tc->fd = fd; tc->is_server = 0; tc->shared_ctx = shared_ctx;
    return (uint64_t)(uintptr_t)tc;
}

K_API uint64_t k_tls_server_open(int64_t sock_h, sl_u8 cert_file, sl_u8 key_file,
                                 sl_u8 client_ca_file, uint8_t require_client_cert) {
    if (sock_h <= 0 || cert_file.len <= 0 || key_file.len <= 0 || !k_tls_ensure_loaded()) return 0;
    int fd = (int)(sock_h - 1);
    if (g_k_tls.ERR_clear_error) g_k_tls.ERR_clear_error();
    void *ctx = g_k_tls.SSL_CTX_new(g_k_tls.TLS_server_method());
    if (!ctx) return 0;
    if (g_k_tls.SSL_CTX_ctrl) {
        g_k_tls.SSL_CTX_ctrl(ctx, 123, 0x0303, NULL);
        g_k_tls.SSL_CTX_ctrl(ctx, 33, 3, NULL);
    }
    char cf[K_OS_PATH_MAX], kf[K_OS_PATH_MAX];
    if (!k_os_cstr(cert_file, cf, sizeof cf) || !k_os_cstr(key_file, kf, sizeof kf) ||
        !g_k_tls.SSL_CTX_use_certificate_chain_file || !g_k_tls.SSL_CTX_use_PrivateKey_file ||
        g_k_tls.SSL_CTX_use_certificate_chain_file(ctx, cf) != 1 ||
        g_k_tls.SSL_CTX_use_PrivateKey_file(ctx, kf, 1) != 1 ||
        (g_k_tls.SSL_CTX_check_private_key && g_k_tls.SSL_CTX_check_private_key(ctx) != 1)) {
        g_k_tls.SSL_CTX_free(ctx);
        return 0;
    }
    if (client_ca_file.len > 0) {
        char caf[K_OS_PATH_MAX];
        if (!k_os_cstr(client_ca_file, caf, sizeof caf) ||
            !g_k_tls.SSL_CTX_load_verify_locations ||
            g_k_tls.SSL_CTX_load_verify_locations(ctx, caf, NULL) != 1) {
            g_k_tls.SSL_CTX_free(ctx);
            return 0;
        }
        int mode = 1 /* SSL_VERIFY_PEER */ | (require_client_cert ? 2 /* SSL_VERIFY_FAIL_IF_NO_PEER_CERT */ : 0);
        if (g_k_tls.SSL_CTX_set_verify) g_k_tls.SSL_CTX_set_verify(ctx, mode, NULL);
    }
    void *ssl = g_k_tls.SSL_new(ctx);
    if (!ssl) { g_k_tls.SSL_CTX_free(ctx); return 0; }
    int fl = fcntl(fd, F_GETFL);
    if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    if (k_rt_fi("rt.os.tls_set_fd_fail") || g_k_tls.SSL_set_fd(ssl, fd) != 1) {
        g_k_tls.SSL_free(ssl);
        g_k_tls.SSL_CTX_free(ctx);
        return 0;
    }
    k_tls_conn *tc = (k_tls_conn *)calloc(1, sizeof(k_tls_conn));
    if (!tc) { g_k_tls.SSL_free(ssl); g_k_tls.SSL_CTX_free(ctx); return 0; }
    tc->ctx = ctx; tc->ssl = ssl; tc->fd = fd; tc->is_server = 1;
    return (uint64_t)(uintptr_t)tc;
}

K_API int32_t k_tls_handshake_step(uint64_t h) {
    if (!h) return -1;
    k_tls_conn *tc = (k_tls_conn *)(uintptr_t)h;
    if (g_k_tls.ERR_clear_error) g_k_tls.ERR_clear_error();
    int r = tc->is_server ? g_k_tls.SSL_accept(tc->ssl) : g_k_tls.SSL_connect(tc->ssl);
    if (r == 1) return 1;
    int err = g_k_tls.SSL_get_error(tc->ssl, r);
    if (err == 2 /* SSL_ERROR_WANT_READ */) return 2;
    if (err == 3 /* SSL_ERROR_WANT_WRITE */) return 3;
    k_tls_capture_err(tc, "TLS handshake failed");
    return -1;
}

K_API int64_t k_tls_read_some(uint64_t h, k_rref out, int64_t max) {
    if (!h || max <= 0) return -1;
    k_tls_conn *tc = (k_tls_conn *)(uintptr_t)h;
    int want = max > 65536 ? 65536 : (int)max;
    uint8_t sbuf[16384];
    uint8_t *buf = want <= (int)sizeof(sbuf) ? sbuf : (uint8_t *)malloc((size_t)want);
    if (!buf) return -1;
    if (g_k_tls.ERR_clear_error) g_k_tls.ERR_clear_error();
    int n = g_k_tls.SSL_read(tc->ssl, buf, want);
    if (n > 0) {
        k_bld_append(out, buf, (int64_t)n);
        if (buf != sbuf) free(buf);
        return (int64_t)n;
    }
    int err = g_k_tls.SSL_get_error(tc->ssl, n);
    if (buf != sbuf) free(buf);
    if (err == 6 /* SSL_ERROR_ZERO_RETURN */) return 0;
    if (err == 2 /* SSL_ERROR_WANT_READ */) return -2;
    if (err == 3 /* SSL_ERROR_WANT_WRITE */) return -3;
    if (err == 5 /* SSL_ERROR_SYSCALL */ && n == 0) return 0;
    k_tls_capture_err(tc, "TLS read failed");
    return -1;
}

K_API int64_t k_tls_write_some(uint64_t h, sl_u8 data) {
    if (!h) return -1;
    if (data.len <= 0) return 0;
    k_tls_conn *tc = (k_tls_conn *)(uintptr_t)h;
    int want = data.len > 65536 ? 65536 : (int)data.len;
    if (g_k_tls.ERR_clear_error) g_k_tls.ERR_clear_error();
    int n = g_k_tls.SSL_write(tc->ssl, data.data, want);
    if (n > 0) return (int64_t)n;
    int err = g_k_tls.SSL_get_error(tc->ssl, n);
    if (err == 2 /* SSL_ERROR_WANT_READ */) return -2;
    if (err == 3 /* SSL_ERROR_WANT_WRITE */) return -3;
    k_tls_capture_err(tc, "TLS write failed");
    return -1;
}

K_API int32_t k_tls_pending(uint64_t h) {
    if (!h) return 0;
    k_tls_conn *tc = (k_tls_conn *)(uintptr_t)h;
    return (int32_t)g_k_tls.SSL_pending(tc->ssl);
}

K_API void k_tls_last_error(uint64_t h, k_rref out) {
    if (!h) return;
    k_tls_conn *tc = (k_tls_conn *)(uintptr_t)h;
    if (tc->err_msg[0]) k_bld_append(out, tc->err_msg, (int64_t)strlen(tc->err_msg));
}

K_API void k_tls_close(uint64_t h, uint8_t abortive) {
    if (!h) return;
    k_tls_conn *tc = (k_tls_conn *)(uintptr_t)h;
    if (!abortive && tc->ssl) g_k_tls.SSL_shutdown(tc->ssl);
    if (tc->ssl) g_k_tls.SSL_free(tc->ssl);
    if (tc->ctx && !tc->shared_ctx) g_k_tls.SSL_CTX_free(tc->ctx);
    free(tc);
}

/* GA-2a: Read system root CA bundle (SSL_CERT_FILE -> OS standard PEM paths -> macOS Security.framework). */
static uint8_t k_os_append_file_bounded(const char *path, k_rref out, size_t max_bytes) {
    if (!path || !path[0]) return 0;
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    uint8_t buf[8192];
    size_t total = 0;
    for (;;) {
        size_t n = fread(buf, 1, sizeof buf, f);
        if (n == 0) break;
        if (total + n > max_bytes) { fclose(f); return 0; }
        k_bld_append(out, buf, (int64_t)n);
        total += n;
    }
    fclose(f);
    return total > 0 ? 1 : 0;
}

K_API uint8_t k_os_load_system_roots(k_rref out) {
    const char *env_ca = getenv("SSL_CERT_FILE");
    if (env_ca && env_ca[0]) return k_os_append_file_bounded(env_ca, out, 16u * 1024u * 1024u);
#ifdef __APPLE__
    void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
    void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
    size_t total = 0;
    if (sec && cf) {
        typedef int32_t (*fn_copy_anchors)(const void **);
        typedef const void *(*fn_cert_data)(const void *);
        typedef long (*fn_arr_cnt)(const void *);
        typedef const void *(*fn_arr_get)(const void *, long);
        typedef const uint8_t *(*fn_data_ptr)(const void *);
        typedef long (*fn_data_len)(const void *);
        typedef void (*fn_cf_rel)(const void *);
        fn_copy_anchors copy_anchors = (fn_copy_anchors)dlsym(sec, "SecTrustCopyAnchorCertificates");
        fn_cert_data cert_data = (fn_cert_data)dlsym(sec, "SecCertificateCopyData");
        fn_arr_cnt arr_cnt = (fn_arr_cnt)dlsym(cf, "CFArrayGetCount");
        fn_arr_get arr_get = (fn_arr_get)dlsym(cf, "CFArrayGetValueAtIndex");
        fn_data_ptr data_ptr = (fn_data_ptr)dlsym(cf, "CFDataGetBytePtr");
        fn_data_len data_len = (fn_data_len)dlsym(cf, "CFDataGetLength");
        fn_cf_rel cf_rel = (fn_cf_rel)dlsym(cf, "CFRelease");
        const void *anchors = NULL;
        if (copy_anchors && cert_data && arr_cnt && arr_get && data_ptr && data_len && cf_rel &&
            copy_anchors(&anchors) == 0 && anchors) {
            long cnt = arr_cnt(anchors);
            for (long i = 0; i < cnt && total < 16u * 1024u * 1024u; i++) {
                const void *cert = arr_get(anchors, i);
                if (!cert) continue;
                const void *der = cert_data(cert);
                if (!der) continue;
                long dlen = data_len(der);
                const uint8_t *dp = data_ptr(der);
                if (dp && dlen > 0 && total + (size_t)dlen <= 16u * 1024u * 1024u) {
                    k_bld_append(out, dp, (int64_t)dlen);
                    total += (size_t)dlen;
                }
                cf_rel(der);
            }
            cf_rel(anchors);
        }
    }
    return total > 0 ? 1 : 0;
#else
    static const char *sys_cas[] = {
        "/etc/ssl/certs/ca-certificates.crt",
        "/etc/pki/tls/certs/ca-bundle.crt",
        "/etc/ssl/ca-bundle.pem",
        "/etc/ssl/cert.pem",
        NULL
    };
    uint8_t found = 0;
    for (int i = 0; sys_cas[i] && !found; i++) {
        if (access(sys_cas[i], R_OK) == 0) found = k_os_append_file_bounded(sys_cas[i], out, 16u * 1024u * 1024u);
    }
    return found;
#endif
}

/* GA-3: Low-overhead POSIX ITIMER_PROF CPU sampling profiler + backtrace + memory snapshot. */
#define K_PROF_MAX_SAMPLES 1024
#define K_PROF_MAX_DEPTH   16
static uintptr_t k_prof_pcs[K_PROF_MAX_SAMPLES][K_PROF_MAX_DEPTH];
static int k_prof_depths[K_PROF_MAX_SAMPLES];
static volatile sig_atomic_t k_prof_count = 0;
static volatile sig_atomic_t k_prof_active = 0;
static struct sigaction k_prof_prev_act;

static void k_prof_sig_handler(int sig) {
    (void)sig;
    if (!k_prof_active) return;
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    int idx = (int)__atomic_fetch_add(&k_prof_count, 1, __ATOMIC_RELAXED);
#else
    int idx = (int)k_prof_count;
    k_prof_count = idx + 1;
#endif
    if (idx < 0 || idx >= K_PROF_MAX_SAMPLES) return;
    int n = 0;
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
    /* Async-signal-safe frame-pointer walk (avoids backtrace() dyld/malloc locks). */
    k_prof_pcs[idx][n++] = (uintptr_t)__builtin_return_address(0);
    uintptr_t fp = (uintptr_t)__builtin_frame_address(0);
    while (n < K_PROF_MAX_DEPTH && fp >= 0x1000u && (fp & 7u) == 0u) {
        uintptr_t *frame = (uintptr_t *)fp;
        uintptr_t next_fp = frame[0];
        uintptr_t ret_pc = frame[1];
        if (!ret_pc) break;
        k_prof_pcs[idx][n++] = ret_pc;
        if (next_fp <= fp || (next_fp - fp) > (1u << 20)) break;
        fp = next_fp;
    }
#else
    k_prof_pcs[idx][n++] = (uintptr_t)&k_prof_sig_handler;
#endif
    k_prof_depths[idx] = n;
}

K_API uint8_t k_prof_start(int32_t hz) {
    if (hz < 1 || hz > 1000 || k_prof_active) return 0;
    k_prof_count = 0;
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = k_prof_sig_handler;
    sa.sa_flags = SA_RESTART;
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGPROF, &sa, &k_prof_prev_act) != 0) return 0;
    k_prof_active = 1;
    long usec = 1000000L / (long)hz;
    if (usec < 1000L) usec = 1000L;
    struct itimerval tv;
    tv.it_interval.tv_sec = usec / 1000000L;
    tv.it_interval.tv_usec = usec % 1000000L;
    tv.it_value = tv.it_interval;
    if (setitimer(ITIMER_PROF, &tv, NULL) != 0) { k_prof_active = 0; sigaction(SIGPROF, &k_prof_prev_act, NULL); return 0; }
    return 1;
}

K_API uint8_t k_prof_stop(k_rref out) {
    if (!k_prof_active) return 0;
    struct itimerval zero;
    memset(&zero, 0, sizeof zero);
    setitimer(ITIMER_PROF, &zero, NULL);
    k_prof_active = 0;
    sigaction(SIGPROF, &k_prof_prev_act, NULL);
    int n = (int)k_prof_count;
    if (n > K_PROF_MAX_SAMPLES) n = K_PROF_MAX_SAMPLES;
    char line[512];
    for (int i = 0; i < n; i++) {
        int d = k_prof_depths[i];
        if (d <= 0) continue;
        int pos = 0;
        for (int j = d - 1; j >= 0 && pos < (int)sizeof(line) - 32; j--) {
            if (pos > 0) line[pos++] = ';';
            pos += snprintf(line + pos, sizeof(line) - (size_t)pos, "0x%llx",
                            (unsigned long long)k_prof_pcs[i][j]);
        }
        pos += snprintf(line + pos, sizeof(line) - (size_t)pos, " 1\n");
        k_bld_append(out, line, pos);
    }
    return 1;
}

K_API uint8_t k_rt_backtrace(k_rref out) {
#ifdef K_HAVE_EXECINFO
    void *frames[32];
    int n = backtrace(frames, 32);
    if (n <= 0) return 0;
    char line[64];
    for (int i = 0; i < n; i++) {
        int len = snprintf(line, sizeof line, "0x%llx\n", (unsigned long long)(uintptr_t)frames[i]);
        if (len > 0) k_bld_append(out, line, len);
    }
    return 1;
#else
    (void)out;
    return 0;
#endif
}

#elif defined(_WIN32)
/* Windows native implementations for sync, host facts, lstat/read_dir, and abortive close */
K_API uint64_t k_sync_atomic_new(int64_t init) {
    volatile LONG64 *p = (volatile LONG64 *)calloc(1, sizeof(LONG64));
    if (!p) return 0;
    InterlockedExchange64(p, (LONG64)init);
    return (uint64_t)(uintptr_t)p;
}
K_API int64_t k_sync_atomic_load(uint64_t h) {
    if (!h) return 0;
    return (int64_t)InterlockedCompareExchange64((volatile LONG64 *)(uintptr_t)h, 0, 0);
}
K_API void k_sync_atomic_store(uint64_t h, int64_t v) {
    if (h) InterlockedExchange64((volatile LONG64 *)(uintptr_t)h, (LONG64)v);
}
K_API int64_t k_sync_atomic_fetch_add(uint64_t h, int64_t delta) {
    if (!h) return 0;
    return (int64_t)InterlockedExchangeAdd64((volatile LONG64 *)(uintptr_t)h, (LONG64)delta);
}
K_API uint8_t k_sync_atomic_cas(uint64_t h, int64_t expected, int64_t desired) {
    if (!h) return 0;
    return InterlockedCompareExchange64((volatile LONG64 *)(uintptr_t)h, (LONG64)desired, (LONG64)expected) == (LONG64)expected ? 1 : 0;
}
K_API void k_sync_atomic_free(uint64_t h) {
    if (h) free((void *)(uintptr_t)h);
}

typedef struct {
    volatile LONG refcount;
    volatile LONG canceled;
    volatile LONG done;
    HANDLE done_ev;
    int64_t poll_id;
} k_win_cancel;

#define K_WIN_CANCEL_FD_TAG (1LL << 50)
typedef struct {
    int used;
    uint32_t gen;
    volatile LONG canceled;
} k_win_cancel_slot;
static k_win_cancel_slot *g_win_cancels = NULL;
static int g_win_cancels_cap = 0;
static uint32_t g_win_cancels_gen = 0;
static SRWLOCK g_win_cancels_lock = SRWLOCK_INIT;

static int64_t k_win_cancel_slot_alloc(void) {
    k_win_spin_lock(&g_win_cancels_lock);
    int slot = -1;
    for (int i = 0; i < g_win_cancels_cap; i++) {
        if (!g_win_cancels[i].used) { slot = i; break; }
    }
    if (slot < 0 && g_win_cancels_cap < 65536) {
        int old_cap = g_win_cancels_cap;
        int new_cap = old_cap ? old_cap * 2 : 128;
        if (new_cap > 65536) new_cap = 65536;
        k_win_cancel_slot *nt = (k_win_cancel_slot *)realloc(g_win_cancels, (size_t)new_cap * sizeof(*nt));
        if (nt) {
            memset(nt + old_cap, 0, (size_t)(new_cap - old_cap) * sizeof(*nt));
            g_win_cancels = nt;
            g_win_cancels_cap = new_cap;
            slot = old_cap;
        }
    }
    int64_t id = 0;
    if (slot >= 0) {
        uint32_t gen = ++g_win_cancels_gen;
        if (!gen) gen = ++g_win_cancels_gen;
        g_win_cancels[slot].used = 1;
        g_win_cancels[slot].gen = gen;
        g_win_cancels[slot].canceled = 0;
        id = K_WIN_CANCEL_FD_TAG | ((int64_t)gen << 17) | (int64_t)(slot + 1);
    }
    k_win_spin_unlock(&g_win_cancels_lock);
    return id;
}

static void k_win_cancel_slot_trigger(int64_t id) {
    if ((id & K_WIN_CANCEL_FD_TAG) == 0) return;
    int slot = (int)((id & 0x1FFFF) - 1);
    uint32_t gen = (uint32_t)(((uint64_t)(id & ~K_WIN_CANCEL_FD_TAG)) >> 17);
    k_win_spin_lock(&g_win_cancels_lock);
    if (slot >= 0 && slot < g_win_cancels_cap && g_win_cancels[slot].used && g_win_cancels[slot].gen == gen) {
        g_win_cancels[slot].canceled = 1;
    }
    k_win_spin_unlock(&g_win_cancels_lock);
}

static void k_win_cancel_slot_free(int64_t id) {
    if ((id & K_WIN_CANCEL_FD_TAG) == 0) return;
    int slot = (int)((id & 0x1FFFF) - 1);
    uint32_t gen = (uint32_t)(((uint64_t)(id & ~K_WIN_CANCEL_FD_TAG)) >> 17);
    k_win_spin_lock(&g_win_cancels_lock);
    if (slot >= 0 && slot < g_win_cancels_cap && g_win_cancels[slot].used && g_win_cancels[slot].gen == gen) {
        g_win_cancels[slot].used = 0;
        g_win_cancels[slot].canceled = 1;
    }
    k_win_spin_unlock(&g_win_cancels_lock);
}

static int k_win_cancel_fd_signaled(int64_t id) {
    if ((id & K_WIN_CANCEL_FD_TAG) == 0) return 0;
    int slot = (int)((id & 0x1FFFF) - 1);
    uint32_t gen = (uint32_t)(((uint64_t)(id & ~K_WIN_CANCEL_FD_TAG)) >> 17);
    int sig = 1;
    k_win_spin_lock(&g_win_cancels_lock);
    if (slot >= 0 && slot < g_win_cancels_cap && g_win_cancels[slot].used && g_win_cancels[slot].gen == gen) {
        sig = g_win_cancels[slot].canceled ? 1 : 0;
    }
    k_win_spin_unlock(&g_win_cancels_lock);
    return sig;
}

K_API uint64_t k_sync_cancel_new(void) {
    k_win_cancel *c = (k_win_cancel *)calloc(1, sizeof(k_win_cancel));
    if (!c) return 0;
    c->done_ev = CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!c->done_ev) { free(c); return 0; }
    c->poll_id = k_win_cancel_slot_alloc();
    c->refcount = 1;
    return (uint64_t)(uintptr_t)c;
}
K_API uint64_t k_sync_cancel_clone(uint64_t tok) {
    if (!tok) return 0;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    InterlockedIncrement(&c->refcount);
    return tok;
}
K_API void k_sync_cancel_trigger(uint64_t tok) {
    if (!tok) return;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    InterlockedExchange(&c->canceled, 1);
    k_win_cancel_slot_trigger(c->poll_id);
}
K_API uint8_t k_sync_cancel_is_canceled(uint64_t tok) {
    if (!tok) return 0;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    return InterlockedCompareExchange(&c->canceled, 0, 0) ? 1 : 0;
}
K_API void k_sync_cancel_mark_done(uint64_t tok) {
    if (!tok) return;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    InterlockedExchange(&c->done, 1);
    if (c->done_ev) SetEvent(c->done_ev);
}
K_API uint8_t k_sync_cancel_wait_done(uint64_t tok, int64_t timeout_ms) {
    if (!tok) return 1;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    if (InterlockedCompareExchange(&c->done, 0, 0)) return 1;
    if (timeout_ms == 0) return 0;
    DWORD ms = timeout_ms < 0 ? INFINITE : (timeout_ms > 0x7FFFFFFFLL ? 0x7FFFFFFFU : (DWORD)timeout_ms);
    if (c->done_ev) WaitForSingleObject(c->done_ev, ms);
    return InterlockedCompareExchange(&c->done, 0, 0) ? 1 : 0;
}
K_API int64_t k_sync_cancel_poll_fd(uint64_t tok) {
    if (!tok) return 0;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    return c->poll_id;
}
K_API void k_sync_cancel_release(uint64_t tok) {
    if (!tok) return;
    k_win_cancel *c = (k_win_cancel *)(uintptr_t)tok;
    if (InterlockedDecrement(&c->refcount) == 0) {
        k_win_cancel_slot_free(c->poll_id);
        if (c->done_ev) CloseHandle(c->done_ev);
        free(c);
    }
}

K_API uint8_t k_os_uname_release(k_rref out) {
    k_bld_append(out, "windows", 7);
    return 1;
}
K_API int64_t k_os_cpu_count(void) {
    SYSTEM_INFO si;
    GetSystemInfo(&si);
    return si.dwNumberOfProcessors > 0 ? (int64_t)si.dwNumberOfProcessors : 1;
}
K_API uint8_t k_os_cpu_brand(k_rref out) { (void)out; return 0; }
K_API int64_t k_os_mem_total_bytes(void) {
    MEMORYSTATUSEX ms;
    ms.dwLength = sizeof ms;
    return GlobalMemoryStatusEx(&ms) ? (int64_t)ms.ullTotalPhys : 0;
}
K_API int64_t k_os_mem_available_bytes(void) {
    MEMORYSTATUSEX ms;
    ms.dwLength = sizeof ms;
    return GlobalMemoryStatusEx(&ms) ? (int64_t)ms.ullAvailPhys : 0;
}
K_API uint8_t k_os_disk_stats(sl_u8 path, int64_t *total_out, int64_t *avail_out) {
    int64_t z = 0;
    if (total_out) memcpy(total_out, &z, sizeof z);
    if (avail_out) memcpy(avail_out, &z, sizeof z);
    wchar_t p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    ULARGE_INTEGER avail, total, freeb;
    if (!GetDiskFreeSpaceExW(p, &avail, &total, &freeb)) return 0;
    int64_t tot = (int64_t)total.QuadPart;
    int64_t av = (int64_t)avail.QuadPart;
    if (total_out) memcpy(total_out, &tot, sizeof tot);
    if (avail_out) memcpy(avail_out, &av, sizeof av);
    return 1;
}
K_API uint8_t k_os_host_uuid(k_rref out) { (void)out; return 0; }
K_API uint8_t k_os_lstat(sl_u8 path, int32_t *kind_out, int32_t *mode_out, int64_t *size_out, int64_t *mtime_out) {
    int32_t z32 = 0; int64_t z64 = 0;
    if (kind_out)  memcpy(kind_out,  &z32, sizeof z32);
    if (mode_out)  memcpy(mode_out,  &z32, sizeof z32);
    if (size_out)  memcpy(size_out,  &z64, sizeof z64);
    if (mtime_out) memcpy(mtime_out, &z64, sizeof z64);
    wchar_t p[K_OS_PATH_MAX];
    if (k_os_native(path, p) < 0) return 0;
    WIN32_FILE_ATTRIBUTE_DATA fad;
    if (!GetFileAttributesExW(p, GetFileExInfoStandard, &fad)) return 0;
    int32_t kind = 1;
    if (fad.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) kind = 3;
    else if (fad.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) kind = 2;
    int32_t mode = (fad.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? 0755 : 0644;
    int64_t sz = ((int64_t)fad.nFileSizeHigh << 32) | (int64_t)fad.nFileSizeLow;
    ULARGE_INTEGER ft;
    ft.LowPart = fad.ftLastWriteTime.dwLowDateTime;
    ft.HighPart = fad.ftLastWriteTime.dwHighDateTime;
    int64_t mt = ft.QuadPart > 116444736000000000ULL ? (int64_t)((ft.QuadPart - 116444736000000000ULL) / 10000000ULL) : 0;
    if (kind_out)  memcpy(kind_out,  &kind, sizeof kind);
    if (mode_out)  memcpy(mode_out,  &mode, sizeof mode);
    if (size_out)  memcpy(size_out,  &sz,   sizeof sz);
    if (mtime_out) memcpy(mtime_out, &mt,   sizeof mt);
    return 1;
}
K_API uint8_t k_os_read_dir_typed(sl_u8 path, k_rref out) {
    wchar_t p[K_OS_PATH_MAX];
    int n = k_os_native(path, p);
    if (n < 0 || n + 3 >= K_OS_PATH_MAX) return 0;
    if (n > 0 && p[n - 1] != L'\\' && p[n - 1] != L'/') p[n++] = L'\\';
    p[n++] = L'*';
    p[n] = 0;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(p, &fd);
    if (h == INVALID_HANDLE_VALUE) return 0;
    for (int more = 1; more; more = FindNextFileW(h, &fd) != 0) {
        if ((fd.cFileName[0] == L'.' && fd.cFileName[1] == 0) ||
            (fd.cFileName[0] == L'.' && fd.cFileName[1] == L'.' && fd.cFileName[2] == 0)) continue;
        char kch = 'f';
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) kch = 'l';
        else if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) kch = 'd';
        k_bld_append(out, &kch, 1);
        k_os_append_wide(out, fd.cFileName, (int)wcslen(fd.cFileName));
        char nl = '\n';
        k_bld_append(out, &nl, 1);
    }
    FindClose(h);
    return 1;
}
K_API uint8_t k_os_sysctl_u64(sl_u8 name, uint64_t *v) { (void)name; if (v) { uint64_t z = 0; memcpy(v, &z, sizeof z); } return 0; }
K_API uint8_t k_os_sysctl_str(sl_u8 name, k_rref out) { (void)name; (void)out; return 0; }
K_API int64_t k_sys_apple_gpu_wired_limit_mb(void) { return -1; }
static int k_ws_fd_set_has(const k_ws_fd_set *s, k_ws_socket sock) {
    for (unsigned int i = 0; i < s->fd_count; i++) {
        if (s->fd_array[i] == sock) return 1;
    }
    return 0;
}

static void k_ws_fd_set_add(k_ws_fd_set *s, k_ws_socket sock) {
    if (s->fd_count < 64 && !k_ws_fd_set_has(s, sock)) {
        s->fd_array[s->fd_count++] = sock;
    }
}

K_API uint8_t k_net_resolve(sl_u8 host, k_rref out) {
    char h[512];
    if (!k_ws_ensure_init() || !g_ws.getaddrinfo_fn || !g_ws.freeaddrinfo_fn ||
        !k_win_copy_cstr(host, h, sizeof h, 0)) return 0;
    k_ws_addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof hints);
    hints.family = 0;   /* AF_UNSPEC */
    hints.socktype = 1; /* SOCK_STREAM */
    if (g_ws.getaddrinfo_fn(h, NULL, &hints, &res) != 0 || !res) return 0;
    int count = 0;
    for (k_ws_addrinfo *ai = res; ai; ai = (k_ws_addrinfo *)ai->next) {
        char ip[64];
        const char *fmt = NULL;
        if (ai->family == 2 /* AF_INET */ && ai->addr && ai->addrlen >= sizeof(k_ws_sockaddr_in)) {
            const k_ws_sockaddr_in *a4 = (const k_ws_sockaddr_in *)ai->addr;
            if (g_ws.inet_ntop_fn && g_ws.inet_ntop_fn(2, &a4->addr, ip, sizeof ip)) {
                fmt = ip;
            } else {
                const uint8_t *b = (const uint8_t *)&a4->addr;
                snprintf(ip, sizeof ip, "%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
                fmt = ip;
            }
        } else if (ai->family == 23 /* AF_INET6 */ && ai->addr && ai->addrlen >= sizeof(k_ws_sockaddr_in6)) {
            const k_ws_sockaddr_in6 *a6 = (const k_ws_sockaddr_in6 *)ai->addr;
            if (g_ws.inet_ntop_fn && g_ws.inet_ntop_fn(23, a6->addr, ip, sizeof ip)) {
                fmt = ip;
            }
        }
        if (fmt && fmt[0]) {
            k_bld_append(out, fmt, (int64_t)strlen(fmt));
            char nl = '\n';
            k_bld_append(out, &nl, 1);
            count++;
        }
    }
    g_ws.freeaddrinfo_fn(res);
    return count > 0 ? 1 : 0;
}

K_API int64_t k_net_connect_ip(sl_u8 ip, int32_t port, int32_t timeout_ms, int64_t cancel_fd) {
    char ip_s[128];
    if (!k_ws_ensure_init() || port < 1 || port > 65535 ||
        !k_win_copy_cstr(ip, ip_s, sizeof ip_s, 0)) return -1;
    if (cancel_fd > 0 && (cancel_fd & K_WIN_CANCEL_FD_TAG) && k_win_cancel_fd_signaled(cancel_fd)) return -1;

    k_ws_sockaddr_buf sa;
    memset(&sa, 0, sizeof sa);
    int fam = 0, slen = 0;
    if (g_ws.inet_pton_fn) {
        k_ws_sockaddr_in *a4 = (k_ws_sockaddr_in *)sa.bytes;
        k_ws_sockaddr_in6 *a6 = (k_ws_sockaddr_in6 *)sa.bytes;
        if (g_ws.inet_pton_fn(2, ip_s, &a4->addr) == 1) {
            a4->family = 2;
            a4->port = g_ws.htons_fn((uint16_t)port);
            fam = 2;
            slen = (int)sizeof(*a4);
        } else if (g_ws.inet_pton_fn(23, ip_s, a6->addr) == 1) {
            a6->family = 23;
            a6->port = g_ws.htons_fn((uint16_t)port);
            fam = 23;
            slen = (int)sizeof(*a6);
        } else {
            return -1;
        }
    } else if (g_ws.getaddrinfo_fn && g_ws.freeaddrinfo_fn) {
        char pbuf[16];
        snprintf(pbuf, sizeof pbuf, "%d", (int)port);
        k_ws_addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof hints);
        hints.flags = 4; /* AI_NUMERICHOST */
        hints.family = 0;
        hints.socktype = 1;
        if (g_ws.getaddrinfo_fn(ip_s, pbuf, &hints, &res) != 0 || !res || res->addrlen > sizeof sa) {
            if (res) g_ws.freeaddrinfo_fn(res);
            return -1;
        }
        fam = res->family;
        slen = (int)res->addrlen;
        memcpy(sa.bytes, res->addr, res->addrlen);
        g_ws.freeaddrinfo_fn(res);
    } else {
        return -1;
    }

    k_ws_socket s = g_ws.socket_fn(fam, 1 /* SOCK_STREAM */, 6 /* IPPROTO_TCP */);
    if (s == (k_ws_socket)~(uintptr_t)0) return -1;
    if (g_ws.ioctlsocket_fn) {
        unsigned long nb = 1;
        g_ws.ioctlsocket_fn(s, K_WSA_FIONBIO, &nb);
    }
    int r = g_ws.connect_fn(s, sa.bytes, slen);
    int connected = (r == 0);
    if (!connected && g_ws.getlasterror_fn) {
        int err = g_ws.getlasterror_fn();
        if (err == K_WSA_EWOULDBLOCK || err == 10036 /* WSAEINPROGRESS */) {
            int64_t deadline = timeout_ms > 0 ? k_os_clock_ns() + (int64_t)timeout_ms * 1000000LL : 0;
            int has_cancel_tag = (cancel_fd > 0 && (cancel_fd & K_WIN_CANCEL_FD_TAG) != 0);
            for (;;) {
                if (has_cancel_tag && k_win_cancel_fd_signaled(cancel_fd)) break;
                int32_t wait_ms = has_cancel_tag ? 5 : timeout_ms;
                if (timeout_ms == 0) {
                    wait_ms = 0;
                } else if (timeout_ms > 0) {
                    int64_t rem = deadline - k_os_clock_ns();
                    if (rem <= 0) break;
                    int64_t rem_ms = (rem + 999999LL) / 1000000LL;
                    int32_t r32 = rem_ms > 2147483647LL ? 2147483647 : (int32_t)rem_ms;
                    wait_ms = has_cancel_tag ? (r32 < 5 ? r32 : 5) : r32;
                }
                k_ws_fd_set wfds, efds;
                wfds.fd_count = 1; wfds.fd_array[0] = s;
                efds.fd_count = 1; efds.fd_array[0] = s;
                k_ws_timeval tv;
                tv.tv_sec = wait_ms > 0 ? wait_ms / 1000 : 0;
                tv.tv_usec = wait_ms > 0 ? (wait_ms % 1000) * 1000 : 0;
                int sr = g_ws.select_fn(0, NULL, &wfds, &efds, (wait_ms < 0) ? NULL : &tv);
                if (sr < 0) break;
                if (sr > 0) {
                    if (efds.fd_count > 0) break;
                    if (wfds.fd_count > 0 && g_ws.getsockopt_fn) {
                        int soerr = -1, elen = (int)sizeof soerr;
                        if (g_ws.getsockopt_fn(s, K_WSA_SOL_SOCKET, K_WSA_SO_ERROR,
                                               (char *)&soerr, &elen) == 0 && soerr == 0) {
                            connected = 1;
                        }
                    }
                    break;
                }
                if (timeout_ms == 0) break;
            }
        }
    }
    if (!connected) {
        g_ws.closesocket_fn(s);
        return -1;
    }
    if (g_ws.setsockopt_fn) {
        int one = 1;
        g_ws.setsockopt_fn(s, 6 /* IPPROTO_TCP */, 1 /* TCP_NODELAY */, (const char *)&one, (int)sizeof one);
    }
    int64_t id = k_win_net_alloc(2, NULL, s);
    if (id < 0) g_ws.closesocket_fn(s);
    return id;
}

K_API int32_t k_net_poll_multi(int64_t sock_h, int32_t events, int64_t cancel_h, int64_t peer_h, int32_t timeout_ms) {
    if (!k_ws_ensure_init() || !g_ws.select_fn) return -1;
    k_win_net_entry se = {0}, ce = {0}, pe = {0};
    int has_s = 0, has_c_sock = 0, has_p = 0;
    int has_c_tag = (cancel_h > 0 && (cancel_h & K_WIN_CANCEL_FD_TAG) != 0);

    if (sock_h > 0 && events != 0) {
        if (!k_win_net_lookup(sock_h, &se) || se.kind != 2) {
            if (se.kind != 0) k_win_net_release(sock_h);
            return -1;
        }
        has_s = 1;
    }
    if (cancel_h > 0 && !has_c_tag) {
        if (k_win_net_lookup(cancel_h, &ce)) {
            if (ce.kind == 2) has_c_sock = 1;
            else k_win_net_release(cancel_h);
        }
    }
    if (peer_h > 0) {
        if (!k_win_net_lookup(peer_h, &pe) || pe.kind != 2) {
            if (pe.kind != 0) k_win_net_release(peer_h);
            if (has_c_sock) k_win_net_release(cancel_h);
            if (has_s) k_win_net_release(sock_h);
            return 4; /* peer handle closed */
        }
        has_p = 1;
    }

    int32_t mask = 0;
    if (!has_s && !has_c_sock && !has_p && !has_c_tag) {
        return 0;
    }
    int64_t deadline = timeout_ms > 0 ? k_os_clock_ns() + (int64_t)timeout_ms * 1000000LL : 0;
    for (;;) {
        if (has_c_tag && k_win_cancel_fd_signaled(cancel_h)) {
            mask |= 2;
            break;
        }
        int32_t wait_ms = has_c_tag ? 5 : timeout_ms;
        if (timeout_ms == 0) {
            wait_ms = 0;
        } else if (timeout_ms > 0) {
            int64_t rem = deadline - k_os_clock_ns();
            if (rem <= 0) break;
            int64_t rem_ms = (rem + 999999LL) / 1000000LL;
            int32_t r32 = rem_ms > 2147483647LL ? 2147483647 : (int32_t)rem_ms;
            wait_ms = has_c_tag ? (r32 < 5 ? r32 : 5) : r32;
        }
        if (!has_s && !has_c_sock && !has_p) {
            if (wait_ms == 0) break;
            Sleep((DWORD)wait_ms);
            continue;
        }
        k_ws_fd_set rfds, wfds, efds;
        rfds.fd_count = 0; wfds.fd_count = 0; efds.fd_count = 0;
        if (has_s) {
            if (events & 1) k_ws_fd_set_add(&rfds, se.sock);
            if (events & 2) k_ws_fd_set_add(&wfds, se.sock);
            k_ws_fd_set_add(&efds, se.sock);
        }
        if (has_c_sock) {
            k_ws_fd_set_add(&rfds, ce.sock);
            k_ws_fd_set_add(&efds, ce.sock);
        }
        if (has_p) {
            k_ws_fd_set_add(&rfds, pe.sock);
            k_ws_fd_set_add(&efds, pe.sock);
        }
        k_ws_timeval tv;
        tv.tv_sec = wait_ms > 0 ? wait_ms / 1000 : 0;
        tv.tv_usec = wait_ms > 0 ? (wait_ms % 1000) * 1000 : 0;
        int sr = g_ws.select_fn(0,
                                rfds.fd_count ? &rfds : NULL,
                                wfds.fd_count ? &wfds : NULL,
                                efds.fd_count ? &efds : NULL,
                                (wait_ms < 0) ? NULL : &tv);
        if (sr < 0) { mask = -1; break; }
        if (sr > 0) {
            if (has_s && (((events & 1) && k_ws_fd_set_has(&rfds, se.sock)) ||
                          ((events & 2) && k_ws_fd_set_has(&wfds, se.sock)) ||
                          k_ws_fd_set_has(&efds, se.sock))) mask |= 1;
            if (has_c_sock && (k_ws_fd_set_has(&rfds, ce.sock) || k_ws_fd_set_has(&efds, ce.sock))) mask |= 2;
            if (has_p && (k_ws_fd_set_has(&rfds, pe.sock) || k_ws_fd_set_has(&efds, pe.sock))) mask |= 4;
            break;
        }
        if (timeout_ms == 0) break;
        if (timeout_ms > 0 && k_os_clock_ns() >= deadline) break;
    }

    if (has_p) k_win_net_release(peer_h);
    if (has_c_sock) k_win_net_release(cancel_h);
    if (has_s) k_win_net_release(sock_h);
    return mask;
}
K_API void k_net_close_abort(int64_t h) {
    k_win_net_entry e;
    if (k_win_net_lookup(h, &e)) {
        if (e.kind == 2 && g_ws.setsockopt_fn) {
            struct { unsigned short onoff, linger; } lg = {1, 0};
            g_ws.setsockopt_fn(e.sock, 0xFFFF, 0x0080, (const char *)&lg, (int)sizeof lg);
        }
        k_win_net_release(h);
    }
    k_net_close(h);
}
/* ---- Windows Native TLS 1.2 / 1.3 Client Transport (Dynamic Schannel SSPI) ---- */
typedef struct { ULONG_PTR dwLower; ULONG_PTR dwUpper; } k_sec_handle;
typedef struct { unsigned long cbBuffer; unsigned long BufferType; void *pvBuffer; } k_sec_buffer;
typedef struct { unsigned long ulVersion; unsigned long cBuffers; k_sec_buffer *pBuffers; } k_sec_buffer_desc;
typedef struct {
    DWORD dwVersion;
    DWORD cCreds;
    void *paCred;
    void *hRootStore;
    DWORD cMappers;
    void *aphMappers;
    DWORD cSupportedAlgs;
    DWORD *palgSupportedAlgs;
    DWORD grbitEnabledProtocols;
    DWORD dwMinimumCipherStrength;
    DWORD dwMaximumCipherStrength;
    DWORD dwSessionLifespan;
    DWORD dwFlags;
    DWORD dwCredFormat;
} k_schannel_cred;
typedef struct {
    unsigned long cbHeader;
    unsigned long cbTrailer;
    unsigned long cbMaximumMessage;
    unsigned long cBuffers;
    unsigned long cbBlockSize;
} k_sec_stream_sizes;

typedef LONG (WINAPI *k_sspi_acq_cred_w_fn)(LPWSTR, LPWSTR, unsigned long, void *, void *, void *, void *, k_sec_handle *, void *);
typedef LONG (WINAPI *k_sspi_init_ctx_w_fn)(k_sec_handle *, k_sec_handle *, wchar_t *, unsigned long, unsigned long, unsigned long, k_sec_buffer_desc *, unsigned long, k_sec_handle *, k_sec_buffer_desc *, unsigned long *, void *);
typedef LONG (WINAPI *k_sspi_encrypt_fn)(k_sec_handle *, unsigned long, k_sec_buffer_desc *, unsigned long);
typedef LONG (WINAPI *k_sspi_decrypt_fn)(k_sec_handle *, k_sec_buffer_desc *, unsigned long, unsigned long *);
typedef LONG (WINAPI *k_sspi_query_attr_w_fn)(k_sec_handle *, unsigned long, void *);
typedef LONG (WINAPI *k_sspi_apply_ctrl_fn)(k_sec_handle *, k_sec_buffer_desc *);
typedef LONG (WINAPI *k_sspi_del_ctx_fn)(k_sec_handle *);
typedef LONG (WINAPI *k_sspi_free_cred_fn)(k_sec_handle *);
typedef LONG (WINAPI *k_sspi_free_buf_fn)(void *);

static struct {
    volatile LONG init;
    int ok;
    k_sspi_acq_cred_w_fn acq_cred_w;
    k_sspi_init_ctx_w_fn init_ctx_w;
    k_sspi_encrypt_fn encrypt_msg;
    k_sspi_decrypt_fn decrypt_msg;
    k_sspi_query_attr_w_fn query_attr_w;
    k_sspi_apply_ctrl_fn apply_ctrl;
    k_sspi_del_ctx_fn del_ctx;
    k_sspi_free_cred_fn free_cred;
    k_sspi_free_buf_fn free_buf;
} g_win_sspi;

static int k_win_sspi_ensure_init(void) {
    if (InterlockedCompareExchange(&g_win_sspi.init, 0, 0) == 2) return g_win_sspi.ok;
    if (InterlockedCompareExchange(&g_win_sspi.init, 1, 0) == 0) {
        HMODULE mod = LoadLibraryA("secur32.dll");
        if (!mod) mod = LoadLibraryA("sspicli.dll");
        if (mod) {
            g_win_sspi.acq_cred_w   = (k_sspi_acq_cred_w_fn)(void *)GetProcAddress(mod, "AcquireCredentialsHandleW");
            g_win_sspi.init_ctx_w   = (k_sspi_init_ctx_w_fn)(void *)GetProcAddress(mod, "InitializeSecurityContextW");
            g_win_sspi.encrypt_msg  = (k_sspi_encrypt_fn)(void *)GetProcAddress(mod, "EncryptMessage");
            g_win_sspi.decrypt_msg  = (k_sspi_decrypt_fn)(void *)GetProcAddress(mod, "DecryptMessage");
            g_win_sspi.query_attr_w = (k_sspi_query_attr_w_fn)(void *)GetProcAddress(mod, "QueryContextAttributesW");
            g_win_sspi.apply_ctrl   = (k_sspi_apply_ctrl_fn)(void *)GetProcAddress(mod, "ApplyControlToken");
            g_win_sspi.del_ctx      = (k_sspi_del_ctx_fn)(void *)GetProcAddress(mod, "DeleteSecurityContext");
            g_win_sspi.free_cred    = (k_sspi_free_cred_fn)(void *)GetProcAddress(mod, "FreeCredentialsHandle");
            g_win_sspi.free_buf     = (k_sspi_free_buf_fn)(void *)GetProcAddress(mod, "FreeContextBuffer");
            if (g_win_sspi.acq_cred_w && g_win_sspi.init_ctx_w && g_win_sspi.encrypt_msg &&
                g_win_sspi.decrypt_msg && g_win_sspi.query_attr_w && g_win_sspi.del_ctx &&
                g_win_sspi.free_cred && g_win_sspi.free_buf) {
                g_win_sspi.ok = 1;
            }
        }
        InterlockedExchange(&g_win_sspi.init, 2);
    } else {
        while (InterlockedCompareExchange(&g_win_sspi.init, 0, 0) != 2) Sleep(0);
    }
    return g_win_sspi.ok;
}

typedef struct {
    int64_t sock_h;
    k_sec_handle cred;
    k_sec_handle ctxt;
    int has_cred;
    int has_ctxt;
    int hs_state; /* 0=init, 1=handshaking, 2=established, -1=err */
    int eof;
    unsigned long isc_flags;
    wchar_t target_w[512];
    int has_target;
    k_sec_stream_sizes sizes;
    uint8_t *enc_in;
    size_t enc_in_len, enc_in_cap;
    uint8_t *enc_out;
    size_t enc_out_off, enc_out_len, enc_out_cap;
    size_t enc_out_plain_len;
    uint8_t *dec_in;
    size_t dec_in_off, dec_in_len, dec_in_cap;
    char err_msg[256];
} k_win_tls_conn;

static int k_win_buf_reserve(uint8_t **buf, size_t *cap, size_t need) {
    if (need <= *cap) return 1;
    size_t ncap = *cap ? *cap : 16384;
    while (ncap < need) {
        if (ncap > SIZE_MAX / 2) { ncap = need; break; }
        ncap *= 2;
    }
    uint8_t *nb = (uint8_t *)realloc(*buf, ncap);
    if (!nb) return 0;
    *buf = nb;
    *cap = ncap;
    return 1;
}

static int k_win_tls_queue_out(k_win_tls_conn *tc, const void *data, size_t len) {
    if (!len) return 1;
    if (tc->enc_out_off > 0 && tc->enc_out_off == tc->enc_out_len) {
        tc->enc_out_off = 0;
        tc->enc_out_len = 0;
    }
    if (len > SIZE_MAX - tc->enc_out_len) return 0;
    if (!k_win_buf_reserve(&tc->enc_out, &tc->enc_out_cap, tc->enc_out_len + len)) return 0;
    memcpy(tc->enc_out + tc->enc_out_len, data, len);
    tc->enc_out_len += len;
    return 1;
}

/* Flush queued ciphertext to socket. Returns 1 flushed, 0 want_write, -1 error. */
static int k_win_tls_flush(k_win_tls_conn *tc) {
    if (tc->enc_out_off >= tc->enc_out_len) {
        tc->enc_out_off = 0;
        tc->enc_out_len = 0;
        return 1;
    }
    k_win_net_entry e;
    if (!k_win_net_lookup(tc->sock_h, &e) || e.kind != 2) {
        if (e.kind != 0) k_win_net_release(tc->sock_h);
        snprintf(tc->err_msg, sizeof tc->err_msg, "TLS socket closed");
        return -1;
    }
    int res = 1;
    while (tc->enc_out_off < tc->enc_out_len) {
        size_t rem = tc->enc_out_len - tc->enc_out_off;
        int chunk = rem > 65536 ? 65536 : (int)rem;
        int n = g_ws.send_fn(e.sock, (const char *)(tc->enc_out + tc->enc_out_off), chunk, 0);
        if (n > 0) {
            tc->enc_out_off += (size_t)n;
        } else {
            int werr = g_ws.getlasterror_fn ? g_ws.getlasterror_fn() : -1;
            if (werr == K_WSA_EWOULDBLOCK) { res = 0; break; }
            snprintf(tc->err_msg, sizeof tc->err_msg, "TLS socket send error %d", werr);
            res = -1;
            break;
        }
    }
    k_win_net_release(tc->sock_h);
    if (tc->enc_out_off >= tc->enc_out_len) {
        tc->enc_out_off = 0;
        tc->enc_out_len = 0;
    }
    return res;
}

/* Recv raw ciphertext into enc_in. Returns >0 bytes, 0 EOF, -2 want_read, -1 error. */
static int64_t k_win_tls_recv_raw(k_win_tls_conn *tc) {
    if (!k_win_buf_reserve(&tc->enc_in, &tc->enc_in_cap, tc->enc_in_len + 16384)) return -1;
    k_win_net_entry e;
    if (!k_win_net_lookup(tc->sock_h, &e) || e.kind != 2) {
        if (e.kind != 0) k_win_net_release(tc->sock_h);
        snprintf(tc->err_msg, sizeof tc->err_msg, "TLS socket closed");
        return -1;
    }
    int n = g_ws.recv_fn(e.sock, (char *)(tc->enc_in + tc->enc_in_len), 16384, 0);
    int werr = (n < 0 && g_ws.getlasterror_fn) ? g_ws.getlasterror_fn() : 0;
    k_win_net_release(tc->sock_h);
    if (n > 0) { tc->enc_in_len += (size_t)n; return (int64_t)n; }
    if (n == 0) return 0;
    if (werr == K_WSA_EWOULDBLOCK) return -2;
    snprintf(tc->err_msg, sizeof tc->err_msg, "TLS socket recv error %d", werr);
    return -1;
}

K_API uint64_t k_tls_client_open(int64_t sock_h, sl_u8 server_name, sl_u8 ca_file,
                                 sl_u8 cert_file, sl_u8 key_file, uint8_t verify_peer) {
    (void)ca_file; (void)cert_file; (void)key_file;
    if (sock_h <= 0 || !k_ws_ensure_init() || !k_win_sspi_ensure_init()) return 0;
    k_win_tls_conn *tc = (k_win_tls_conn *)calloc(1, sizeof(k_win_tls_conn));
    if (!tc) return 0;
    tc->sock_h = sock_h;
    if (server_name.len > 0 && server_name.len < 510) {
        int wn = MultiByteToWideChar(CP_UTF8, 0, (const char *)server_name.data, (int)server_name.len,
                                     tc->target_w, 511);
        if (wn > 0) { tc->target_w[wn] = 0; tc->has_target = 1; }
    }
    k_schannel_cred sc;
    memset(&sc, 0, sizeof sc);
    sc.dwVersion = 4; /* SCHANNEL_CRED_VERSION */
    if (verify_peer) {
        sc.dwFlags = 0x00000010u /* SCH_CRED_NO_DEFAULT_CREDS */
                   | 0x00000020u /* SCH_CRED_AUTO_CRED_VALIDATION */
                   | 0x00000800u /* SCH_CRED_IGNORE_NO_REVOCATION_CHECK */
                   | 0x00001000u /* SCH_CRED_IGNORE_REVOCATION_OFFLINE */
                   | 0x00400000u /* SCH_USE_STRONG_CRYPTO */;
        tc->isc_flags = 0x00000008u /* ISC_REQ_SEQUENCE_DETECT */
                      | 0x00000004u /* ISC_REQ_REPLAY_DETECT */
                      | 0x00000010u /* ISC_REQ_CONFIDENTIALITY */
                      | 0x00004000u /* ISC_REQ_EXTENDED_ERROR */
                      | 0x00000100u /* ISC_REQ_ALLOCATE_MEMORY */
                      | 0x00008000u /* ISC_REQ_STREAM */
                      | 0x00000080u /* ISC_REQ_USE_SUPPLIED_CREDS */;
    } else {
        sc.dwFlags = 0x00000010u /* SCH_CRED_NO_DEFAULT_CREDS */
                   | 0x00000008u /* SCH_CRED_MANUAL_CRED_VALIDATION */
                   | 0x00000004u /* SCH_CRED_NO_SERVERNAME_CHECK */
                   | 0x00400000u /* SCH_USE_STRONG_CRYPTO */;
        tc->isc_flags = 0x00000008u | 0x00000004u | 0x00000010u | 0x00004000u
                      | 0x00000100u | 0x00008000u | 0x00000080u | 0x00080000u /* ISC_REQ_MANUAL_CRED_VALIDATION */;
    }
    wchar_t pkg[] = L"Microsoft Unified Security Protocol Provider";
    LONG st = g_win_sspi.acq_cred_w(NULL, pkg, 2 /* SECPKG_CRED_OUTBOUND */, NULL, &sc, NULL, NULL, &tc->cred, NULL);
    if (st != 0) {
        free(tc);
        return 0;
    }
    tc->has_cred = 1;
    return (uint64_t)(uintptr_t)tc;
}

K_API uint64_t k_tls_server_open(int64_t s, sl_u8 ce, sl_u8 ke, sl_u8 ca, uint8_t req) {
    (void)s; (void)ce; (void)ke; (void)ca; (void)req;
    return 0;
}

K_API int32_t k_tls_handshake_step(uint64_t h) {
    if (!h) return -1;
    k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
    if (tc->hs_state < 0) return -1;

    for (;;) {
        int fl = k_win_tls_flush(tc);
        if (fl < 0) { tc->hs_state = -1; return -1; }
        if (fl == 0) return 3; /* WANT_WRITE */
        if (tc->hs_state == 2) return 1;

        if (tc->hs_state == 0) {
            k_sec_buffer obuf = { 0, 2 /* SECBUFFER_TOKEN */, NULL };
            k_sec_buffer_desc odesc = { 0, 1, &obuf };
            unsigned long attrs = 0;
            LONG st = g_win_sspi.init_ctx_w(&tc->cred, NULL,
                                            tc->has_target ? tc->target_w : NULL,
                                            tc->isc_flags, 0, 0x10 /* SECURITY_NATIVE_DREP */,
                                            NULL, 0, &tc->ctxt, &odesc, &attrs, NULL);
            if (obuf.pvBuffer && obuf.cbBuffer > 0) {
                int qok = k_win_tls_queue_out(tc, obuf.pvBuffer, obuf.cbBuffer);
                g_win_sspi.free_buf(obuf.pvBuffer);
                if (!qok) { tc->hs_state = -1; return -1; }
            } else if (obuf.pvBuffer) {
                g_win_sspi.free_buf(obuf.pvBuffer);
            }
            if (st != (LONG)0x00090312L /* SEC_I_CONTINUE_NEEDED */ && st != 0) {
                snprintf(tc->err_msg, sizeof tc->err_msg, "Schannel init failed: 0x%08lx", (unsigned long)st);
                tc->hs_state = -1;
                return -1;
            }
            tc->has_ctxt = 1;
            tc->hs_state = 1;
            continue;
        }

        if (tc->enc_in_len == 0) {
            int64_t rn = k_win_tls_recv_raw(tc);
            if (rn == -2) return 2; /* WANT_READ */
            if (rn <= 0) {
                if (rn == 0) snprintf(tc->err_msg, sizeof tc->err_msg, "TLS peer closed during handshake");
                tc->hs_state = -1;
                return -1;
            }
        }

        k_sec_buffer ibufs[2];
        ibufs[0].cbBuffer = (unsigned long)tc->enc_in_len;
        ibufs[0].BufferType = 2; /* SECBUFFER_TOKEN */
        ibufs[0].pvBuffer = tc->enc_in;
        ibufs[1].cbBuffer = 0;
        ibufs[1].BufferType = 0; /* SECBUFFER_EMPTY */
        ibufs[1].pvBuffer = NULL;
        k_sec_buffer_desc idesc = { 0, 2, ibufs };

        k_sec_buffer obufs[2];
        obufs[0].cbBuffer = 0; obufs[0].BufferType = 2; obufs[0].pvBuffer = NULL;
        obufs[1].cbBuffer = 0; obufs[1].BufferType = 0; obufs[1].pvBuffer = NULL;
        k_sec_buffer_desc odesc = { 0, 2, obufs };

        unsigned long attrs = 0;
        LONG st = g_win_sspi.init_ctx_w(&tc->cred, &tc->ctxt,
                                        tc->has_target ? tc->target_w : NULL,
                                        tc->isc_flags, 0, 0x10,
                                        &idesc, 0, NULL, &odesc, &attrs, NULL);
        if (st == (LONG)0x80090318L /* SEC_E_INCOMPLETE_MESSAGE */) {
            int64_t rn = k_win_tls_recv_raw(tc);
            if (rn == -2) return 2;
            if (rn <= 0) {
                if (rn == 0) snprintf(tc->err_msg, sizeof tc->err_msg, "TLS peer closed during handshake");
                tc->hs_state = -1;
                return -1;
            }
            continue;
        }

        for (int i = 0; i < 2; i++) {
            if (obufs[i].pvBuffer) {
                if (obufs[i].cbBuffer > 0 && obufs[i].BufferType == 2) {
                    (void)k_win_tls_queue_out(tc, obufs[i].pvBuffer, obufs[i].cbBuffer);
                }
                g_win_sspi.free_buf(obufs[i].pvBuffer);
            }
        }

        if (ibufs[1].BufferType == 5 /* SECBUFFER_EXTRA */ && ibufs[1].cbBuffer > 0 &&
            ibufs[1].cbBuffer <= tc->enc_in_len) {
            size_t extra = ibufs[1].cbBuffer;
            memmove(tc->enc_in, tc->enc_in + (tc->enc_in_len - extra), extra);
            tc->enc_in_len = extra;
        } else {
            tc->enc_in_len = 0;
        }

        if (st == 0 /* SEC_E_OK */) {
            LONG qst = g_win_sspi.query_attr_w(&tc->ctxt, 4 /* SECPKG_ATTR_STREAM_SIZES */, &tc->sizes);
            if (qst != 0) {
                snprintf(tc->err_msg, sizeof tc->err_msg, "Schannel QueryContextAttributes failed: 0x%08lx", (unsigned long)qst);
                tc->hs_state = -1;
                return -1;
            }
            tc->hs_state = 2;
            continue; /* flushes any final handshake token, then returns 1 */
        }
        if (st == (LONG)0x00090312L /* SEC_I_CONTINUE_NEEDED */) {
            continue;
        }
        snprintf(tc->err_msg, sizeof tc->err_msg, "Schannel handshake failed: 0x%08lx", (unsigned long)st);
        tc->hs_state = -1;
        return -1;
    }
}

K_API int64_t k_tls_read_some(uint64_t h, k_rref out, int64_t max) {
    if (!h || max <= 0) return -1;
    k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
    if (tc->hs_state != 2) return -1;

    if (tc->dec_in_off < tc->dec_in_len) {
        size_t avail = tc->dec_in_len - tc->dec_in_off;
        size_t take = (size_t)max < avail ? (size_t)max : avail;
        k_bld_append(out, tc->dec_in + tc->dec_in_off, (int64_t)take);
        tc->dec_in_off += take;
        if (tc->dec_in_off >= tc->dec_in_len) { tc->dec_in_off = 0; tc->dec_in_len = 0; }
        return (int64_t)take;
    }
    if (tc->eof) return 0;

    for (;;) {
        if (tc->enc_in_len > 0) {
            k_sec_buffer bufs[4];
            memset(bufs, 0, sizeof bufs);
            bufs[0].cbBuffer = (unsigned long)tc->enc_in_len;
            bufs[0].BufferType = 1; /* SECBUFFER_DATA */
            bufs[0].pvBuffer = tc->enc_in;
            k_sec_buffer_desc desc = { 0, 4, bufs };
            LONG st = g_win_sspi.decrypt_msg(&tc->ctxt, &desc, 0, NULL);
            if (st == 0 /* SEC_E_OK */ || st == (LONG)0x00090321L /* SEC_I_RENEGOTIATE */) {
                const uint8_t *plain = NULL;
                size_t plain_len = 0;
                const uint8_t *extra = NULL;
                size_t extra_len = 0;
                for (int i = 0; i < 4; i++) {
                    if (bufs[i].BufferType == 1 && bufs[i].cbBuffer > 0) {
                        plain = (const uint8_t *)bufs[i].pvBuffer;
                        plain_len = bufs[i].cbBuffer;
                    } else if (bufs[i].BufferType == 5 && bufs[i].cbBuffer > 0) {
                        extra = (const uint8_t *)bufs[i].pvBuffer;
                        extra_len = bufs[i].cbBuffer;
                    }
                }
                if (plain && plain_len > 0) {
                    if (tc->dec_in_off == tc->dec_in_len) { tc->dec_in_off = 0; tc->dec_in_len = 0; }
                    if (!k_win_buf_reserve(&tc->dec_in, &tc->dec_in_cap, tc->dec_in_len + plain_len)) return -1;
                    memcpy(tc->dec_in + tc->dec_in_len, plain, plain_len);
                    tc->dec_in_len += plain_len;
                }
                if (extra && extra_len > 0) {
                    memmove(tc->enc_in, extra, extra_len);
                    tc->enc_in_len = extra_len;
                } else {
                    tc->enc_in_len = 0;
                }
                if (tc->dec_in_off < tc->dec_in_len) {
                    size_t avail = tc->dec_in_len - tc->dec_in_off;
                    size_t take = (size_t)max < avail ? (size_t)max : avail;
                    k_bld_append(out, tc->dec_in + tc->dec_in_off, (int64_t)take);
                    tc->dec_in_off += take;
                    if (tc->dec_in_off >= tc->dec_in_len) { tc->dec_in_off = 0; tc->dec_in_len = 0; }
                    return (int64_t)take;
                }
                continue;
            }
            if (st == (LONG)0x00090317L /* SEC_I_CONTEXT_EXPIRED */) {
                tc->eof = 1;
                tc->enc_in_len = 0;
                return 0;
            }
            if (st != (LONG)0x80090318L /* SEC_E_INCOMPLETE_MESSAGE */) {
                snprintf(tc->err_msg, sizeof tc->err_msg, "Schannel decrypt failed: 0x%08lx", (unsigned long)st);
                return -1;
            }
        }

        int64_t rn = k_win_tls_recv_raw(tc);
        if (rn == -2) return -2;
        if (rn == 0) { tc->eof = 1; return 0; }
        if (rn < 0) return -1;
    }
}

K_API int64_t k_tls_write_some(uint64_t h, sl_u8 data) {
    if (!h) return -1;
    k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
    if (tc->hs_state != 2) return -1;

    if (tc->enc_out_off < tc->enc_out_len) {
        int fl = k_win_tls_flush(tc);
        if (fl < 0) return -1;
        if (fl == 0) return -3; /* WANT_WRITE */
        if (tc->enc_out_plain_len > 0) {
            int64_t done = (int64_t)tc->enc_out_plain_len;
            tc->enc_out_plain_len = 0;
            return done;
        }
    }
    if (data.len <= 0) return 0;

    size_t max_msg = tc->sizes.cbMaximumMessage > 0 ? (size_t)tc->sizes.cbMaximumMessage : 16384;
    if (max_msg > 16384) max_msg = 16384;
    size_t chunk = (size_t)data.len < max_msg ? (size_t)data.len : max_msg;
    size_t total = (size_t)tc->sizes.cbHeader + chunk + (size_t)tc->sizes.cbTrailer;
    if (!k_win_buf_reserve(&tc->enc_out, &tc->enc_out_cap, total)) return -1;
    tc->enc_out_off = 0;
    tc->enc_out_len = 0;
    memcpy(tc->enc_out + tc->sizes.cbHeader, data.data, chunk);

    k_sec_buffer bufs[4];
    memset(bufs, 0, sizeof bufs);
    bufs[0].cbBuffer = tc->sizes.cbHeader;
    bufs[0].BufferType = 7; /* SECBUFFER_STREAM_HEADER */
    bufs[0].pvBuffer = tc->enc_out;
    bufs[1].cbBuffer = (unsigned long)chunk;
    bufs[1].BufferType = 1; /* SECBUFFER_DATA */
    bufs[1].pvBuffer = tc->enc_out + tc->sizes.cbHeader;
    bufs[2].cbBuffer = tc->sizes.cbTrailer;
    bufs[2].BufferType = 6; /* SECBUFFER_STREAM_TRAILER */
    bufs[2].pvBuffer = tc->enc_out + tc->sizes.cbHeader + chunk;
    k_sec_buffer_desc desc = { 0, 4, bufs };
    LONG st = g_win_sspi.encrypt_msg(&tc->ctxt, 0, &desc, 0);
    if (st != 0) {
        snprintf(tc->err_msg, sizeof tc->err_msg, "Schannel encrypt failed: 0x%08lx", (unsigned long)st);
        return -1;
    }
    tc->enc_out_len = (size_t)bufs[0].cbBuffer + (size_t)bufs[1].cbBuffer + (size_t)bufs[2].cbBuffer;
    int fl = k_win_tls_flush(tc);
    if (fl < 0) return -1;
    if (fl == 0) {
        tc->enc_out_plain_len = chunk;
        return -3; /* WANT_WRITE */
    }
    return (int64_t)chunk;
}

K_API int32_t k_tls_pending(uint64_t h) {
    if (!h) return 0;
    k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
    return tc->dec_in_len > tc->dec_in_off ? (int32_t)(tc->dec_in_len - tc->dec_in_off) : 0;
}

K_API void k_tls_last_error(uint64_t h, k_rref out) {
    if (!h) return;
    k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
    if (tc->err_msg[0]) k_bld_append(out, tc->err_msg, (int64_t)strlen(tc->err_msg));
}

K_API void k_tls_close(uint64_t h, uint8_t abortive) {
    if (!h) return;
    k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
    if (!abortive && tc->has_ctxt && tc->hs_state == 2 && g_win_sspi.apply_ctrl) {
        DWORD shut = 1; /* SCHANNEL_SHUTDOWN */
        k_sec_buffer sbuf = { sizeof shut, 2 /* SECBUFFER_TOKEN */, &shut };
        k_sec_buffer_desc sdesc = { 0, 1, &sbuf };
        if (g_win_sspi.apply_ctrl(&tc->ctxt, &sdesc) == 0) {
            k_sec_buffer obuf = { 0, 2, NULL };
            k_sec_buffer_desc odesc = { 0, 1, &obuf };
            unsigned long attrs = 0;
            (void)g_win_sspi.init_ctx_w(&tc->cred, &tc->ctxt,
                                        tc->has_target ? tc->target_w : NULL,
                                        tc->isc_flags, 0, 0x10, NULL, 0, NULL, &odesc, &attrs, NULL);
            if (obuf.pvBuffer) {
                if (obuf.cbBuffer > 0 && k_win_tls_queue_out(tc, obuf.pvBuffer, obuf.cbBuffer)) {
                    (void)k_win_tls_flush(tc);
                }
                g_win_sspi.free_buf(obuf.pvBuffer);
            }
        }
    }
    if (tc->has_ctxt) g_win_sspi.del_ctx(&tc->ctxt);
    if (tc->has_cred) g_win_sspi.free_cred(&tc->cred);
    free(tc->enc_in);
    free(tc->enc_out);
    free(tc->dec_in);
    free(tc);
}
K_API uint8_t k_os_load_system_roots(k_rref out) {
    wchar_t env_ca[4096];
    DWORD env_n = GetEnvironmentVariableW(L"SSL_CERT_FILE", env_ca, 4096);
    if (env_n > 0 && env_n < 4096) {
        FILE *f = _wfopen(env_ca, L"rb");
        if (!f) return 0;
        uint8_t buf[8192];
        size_t total = 0;
        for (;;) {
            size_t n = fread(buf, 1, sizeof buf, f);
            if (n == 0) break;
            if (total + n > 16u * 1024u * 1024u) { fclose(f); return 0; }
            k_bld_append(out, buf, (int64_t)n);
            total += n;
        }
        fclose(f);
        return total > 0 ? 1 : 0;
    }
    HMODULE c32 = LoadLibraryA("crypt32.dll");
    if (!c32) return 0;
    typedef void * (WINAPI *fn_open_store)(uintptr_t, const wchar_t *);
    typedef const void * (WINAPI *fn_enum_cert)(void *, const void *);
    typedef int (WINAPI *fn_close_store)(void *, unsigned long);
    fn_open_store p_open = (fn_open_store)(void *)GetProcAddress(c32, "CertOpenSystemStoreW");
    fn_enum_cert p_enum = (fn_enum_cert)(void *)GetProcAddress(c32, "CertEnumCertificatesInStore");
    fn_close_store p_close = (fn_close_store)(void *)GetProcAddress(c32, "CertCloseStore");
    if (!p_open || !p_enum || !p_close) { FreeLibrary(c32); return 0; }
    void *store = p_open(0, L"ROOT");
    if (!store) { FreeLibrary(c32); return 0; }
    typedef struct { unsigned long enc; uint8_t *pb; unsigned long cb; } k_win_cert_ctx;
    const void *cur = NULL;
    size_t total = 0;
    while ((cur = p_enum(store, cur)) != NULL) {
        const k_win_cert_ctx *cc = (const k_win_cert_ctx *)cur;
        if (cc->pb && cc->cb > 0 && total + cc->cb <= 16u * 1024u * 1024u) {
            k_bld_append(out, cc->pb, (int64_t)cc->cb);
            total += cc->cb;
        }
    }
    p_close(store, 0);
    FreeLibrary(c32);
    return total > 0 ? 1 : 0;
}
static volatile int k_win_prof_active = 0;
K_API uint8_t k_prof_start(int32_t hz) {
    if (hz < 1 || hz > 1000 || k_win_prof_active) return 0;
    k_win_prof_active = 1;
    return 1;
}
K_API uint8_t k_prof_stop(k_rref out) {
    if (!k_win_prof_active) return 0;
    k_win_prof_active = 0;
    void *frames[16];
    USHORT n = CaptureStackBackTrace(0, 16, frames, NULL);
    if (n > 0) {
        char line[512];
        int pos = 0;
        for (int j = (int)n - 1; j >= 0 && pos < (int)sizeof(line) - 32; j--) {
            if (pos > 0) line[pos++] = ';';
            pos += snprintf(line + pos, sizeof(line) - (size_t)pos, "0x%llx",
                            (unsigned long long)(uintptr_t)frames[j]);
        }
        pos += snprintf(line + pos, sizeof(line) - (size_t)pos, " 1\n");
        k_bld_append(out, line, pos);
    }
    return 1;
}
K_API uint8_t k_rt_backtrace(k_rref out) {
    void *frames[32];
    USHORT n = CaptureStackBackTrace(0, 32, frames, NULL);
    if (n == 0) return 0;
    char line[64];
    for (USHORT i = 0; i < n; i++) {
        int len = snprintf(line, sizeof line, "0x%llx\n", (unsigned long long)(uintptr_t)frames[i]);
        if (len > 0) k_bld_append(out, line, len);
    }
    return 1;
}

#else
/* WASI fallback stubs for sync, sys facts, net_resolve, native TLS */
K_API uint64_t k_sync_atomic_new(int64_t init) { int64_t *p = (int64_t *)calloc(1, sizeof(int64_t)); if (p) *p = init; return (uint64_t)(uintptr_t)p; }
K_API int64_t k_sync_atomic_load(uint64_t h) { return h ? *(volatile int64_t *)(uintptr_t)h : 0; }
K_API void k_sync_atomic_store(uint64_t h, int64_t v) { if (h) *(volatile int64_t *)(uintptr_t)h = v; }
K_API int64_t k_sync_atomic_fetch_add(uint64_t h, int64_t d) { if (!h) return 0; int64_t *p = (int64_t *)(uintptr_t)h; int64_t old = *p; *p += d; return old; }
K_API uint8_t k_sync_atomic_cas(uint64_t h, int64_t e, int64_t d) { if (!h) return 0; int64_t *p = (int64_t *)(uintptr_t)h; if (*p == e) { *p = d; return 1; } return 0; }
K_API void k_sync_atomic_free(uint64_t h) { if (h) free((void *)(uintptr_t)h); }
K_API uint64_t k_sync_cancel_new(void) { return k_sync_atomic_new(0); }
K_API uint64_t k_sync_cancel_clone(uint64_t tok) { return tok; }
K_API void k_sync_cancel_trigger(uint64_t tok) { k_sync_atomic_store(tok, 1); }
K_API uint8_t k_sync_cancel_is_canceled(uint64_t tok) { return k_sync_atomic_load(tok) != 0 ? 1 : 0; }
K_API void k_sync_cancel_mark_done(uint64_t tok) { (void)tok; }
K_API uint8_t k_sync_cancel_wait_done(uint64_t tok, int64_t timeout_ms) { (void)tok; (void)timeout_ms; return 1; }
K_API int64_t k_sync_cancel_poll_fd(uint64_t tok) { (void)tok; return 0; }
K_API void k_sync_cancel_release(uint64_t tok) { (void)tok; }
K_API uint8_t k_os_uname_release(k_rref out) { (void)out; return 0; }
K_API int64_t k_os_cpu_count(void) { return 1; }
K_API uint8_t k_os_cpu_brand(k_rref out) { (void)out; return 0; }
K_API int64_t k_os_mem_total_bytes(void) { return 0; }
K_API int64_t k_os_mem_available_bytes(void) { return 0; }
K_API uint8_t k_os_disk_stats(sl_u8 path, int64_t *t, int64_t *a) { (void)path; (void)t; (void)a; return 0; }
K_API uint8_t k_os_host_uuid(k_rref out) { (void)out; return 0; }
K_API uint8_t k_os_lstat(sl_u8 path, int32_t *k, int32_t *m, int64_t *s, int64_t *mt) { (void)path; (void)k; (void)m; (void)s; (void)mt; return 0; }
K_API uint8_t k_os_read_dir_typed(sl_u8 path, k_rref out) { (void)path; (void)out; return 0; }
K_API uint8_t k_os_sysctl_u64(sl_u8 name, uint64_t *v) { (void)name; (void)v; return 0; }
K_API uint8_t k_os_sysctl_str(sl_u8 name, k_rref out) { (void)name; (void)out; return 0; }
K_API int64_t k_sys_apple_gpu_wired_limit_mb(void) { return -1; }
K_API uint8_t k_net_resolve(sl_u8 host, k_rref out) { (void)host; (void)out; return 0; }
K_API int64_t k_net_connect_ip(sl_u8 ip, int32_t port, int32_t timeout_ms, int64_t cfd) { (void)ip; (void)port; (void)timeout_ms; (void)cfd; return -1; }
K_API int32_t k_net_poll_multi(int64_t s, int32_t e, int64_t c, int64_t p, int32_t t) { (void)s; (void)e; (void)c; (void)p; (void)t; return -1; }
K_API void k_net_close_abort(int64_t h) { k_net_close(h); }
K_API uint64_t k_tls_client_open(int64_t s, sl_u8 sn, sl_u8 ca, sl_u8 ce, sl_u8 ke, uint8_t vp) { (void)s; (void)sn; (void)ca; (void)ce; (void)ke; (void)vp; return 0; }
K_API uint64_t k_tls_server_open(int64_t s, sl_u8 ce, sl_u8 ke, sl_u8 ca, uint8_t req) { (void)s; (void)ce; (void)ke; (void)ca; (void)req; return 0; }
K_API int32_t k_tls_handshake_step(uint64_t h) { (void)h; return -1; }
K_API int64_t k_tls_read_some(uint64_t h, k_rref o, int64_t m) { (void)h; (void)o; (void)m; return -1; }
K_API int64_t k_tls_write_some(uint64_t h, sl_u8 d) { (void)h; (void)d; return -1; }
K_API int32_t k_tls_pending(uint64_t h) { (void)h; return 0; }
K_API void k_tls_last_error(uint64_t h, k_rref o) { (void)h; (void)o; }
K_API void k_tls_close(uint64_t h, uint8_t a) { (void)h; (void)a; }
K_API uint8_t k_os_load_system_roots(k_rref out) { (void)out; return 0; }
K_API uint8_t k_prof_start(int32_t hz) { (void)hz; return 0; }
K_API uint8_t k_prof_stop(k_rref out) { (void)out; return 0; }
K_API uint8_t k_rt_backtrace(k_rref out) { (void)out; return 0; }
#endif

/* GA-3: Cross-platform region/task-region memory snapshot in JSON. */
K_API uint8_t k_rt_mem_snapshot(k_rref out) {
    long nreg = k_nregions;
    uint64_t reserved = 0;
    for (long i = 0; i < nreg; i++) {
        if (k_regions && k_regions[i].base) reserved += (uint64_t)k_regions[i].size;
    }
    long ntasks = 0;
    int pooled = 0;
#ifndef __wasi__
    for (k_task_region *e = k_task_regions; e; e = e->next) {
        ntasks++;
        reserved += (uint64_t)e->region.size;
    }
    pooled = k_task_region_pool_n;
#endif
    char buf[256];
    int len = snprintf(buf, sizeof buf,
                       "{\"regions\":%ld,\"taskRegions\":%ld,\"pooledTaskRegions\":%d,\"reservedBytes\":%llu}",
                       nreg, ntasks, pooled, (unsigned long long)reserved);
    if (len <= 0) return 0;
    k_bld_append(out, buf, len);
    return 1;
}
