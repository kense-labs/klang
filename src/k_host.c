/* Pure C11 minimal OS/ABI host bridge for the self-hosted K compiler (src/k).
   Zero C++ dependencies: compiled strictly as C11. */

#if !defined(_WIN32) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif

#include "k_host.h"
#include "build_paths.h"
#include "k_selfhost.h"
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
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/time.h>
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

/* --- Portable mutex / condvar / thread helpers ------------------------------ */

#ifdef _WIN32
typedef CRITICAL_SECTION k_mutex_t;
typedef CONDITION_VARIABLE k_cond_t;
typedef HANDLE k_thread_t;
static void k_mutex_init(k_mutex_t *m) { InitializeCriticalSection(m); }
static void k_mutex_lock(k_mutex_t *m) { EnterCriticalSection(m); }
static void k_mutex_unlock(k_mutex_t *m) { LeaveCriticalSection(m); }
static void k_cond_init(k_cond_t *c) { InitializeConditionVariable(c); }
static void k_cond_wait(k_cond_t *c, k_mutex_t *m) { SleepConditionVariableCS(c, m, INFINITE); }
static int k_cond_timedwait_ms(k_cond_t *c, k_mutex_t *m, int64_t ms) {
    return SleepConditionVariableCS(c, m, (DWORD)(ms < 0 ? 0 : ms)) ? 1 : 0;
}
static void k_cond_signal_all(k_cond_t *c) { WakeAllConditionVariable(c); }
static void k_cond_signal_one(k_cond_t *c) { WakeConditionVariable(c); }
#else
typedef pthread_mutex_t k_mutex_t;
typedef pthread_cond_t k_cond_t;
typedef pthread_t k_thread_t;
static void k_mutex_init(k_mutex_t *m) { pthread_mutex_init(m, NULL); }
static void k_mutex_lock(k_mutex_t *m) { pthread_mutex_lock(m); }
static void k_mutex_unlock(k_mutex_t *m) { pthread_mutex_unlock(m); }
static void k_cond_init(k_cond_t *c) { pthread_cond_init(c, NULL); }
static void k_cond_wait(k_cond_t *c, k_mutex_t *m) { pthread_cond_wait(c, m); }
static int k_cond_timedwait_ms(k_cond_t *c, k_mutex_t *m, int64_t ms) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    int64_t total_us = (int64_t)tv.tv_usec + (ms > 0 ? ms * 1000 : 0);
    struct timespec ts;
    ts.tv_sec = tv.tv_sec + (time_t)(total_us / 1000000);
    ts.tv_nsec = (long)((total_us % 1000000) * 1000);
    return pthread_cond_timedwait(c, m, &ts) == 0 ? 1 : 0;
}
static void k_cond_signal_all(k_cond_t *c) { pthread_cond_broadcast(c); }
static void k_cond_signal_one(k_cond_t *c) { pthread_cond_signal(c); }
#endif

/* --- Dynamic byte buffer + thread-local reply buffer ------------------------ */

typedef struct KBuf {
    char *data;
    size_t len;
    size_t cap;
} KBuf;

static void kbuf_reserve(KBuf *b, size_t need) {
    if (need <= b->cap) return;
    size_t ncap = b->cap ? b->cap * 2 : 256;
    while (ncap < need) ncap *= 2;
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

static K_TLS KBuf t_host_reply = { NULL, 0, 0 };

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

k_i64 klang_sh_host_reply_len(void) {
    return (k_i64)t_host_reply.len;
}

void klang_sh_host_reply_copy(sl_u8 dst) {
    if (t_host_reply.len > 0 && (size_t)dst.len >= t_host_reply.len) {
        memcpy(dst.data, t_host_reply.data, t_host_reply.len);
    }
}

/* --- Metadata, blessed/builtin tables, fault injection, PATH ---------------- */

static const char *g_blessed_override = NULL;

void k_host_set_blessed_override(const char *table) {
    g_blessed_override = table;
}

const KHostBuiltinPackage *k_host_builtin_packages(void) {
    return k_builtin_packages_c;
}

void klang_sh_host_version(void) {
    k_reply_set_cstr(k_compiler_version());
}

void klang_sh_host_build_paths(void) {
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
}

void klang_sh_host_builtin_blessed(void) {
    k_reply_set_cstr(g_blessed_override ? g_blessed_override : k_blessed_table_c);
}

k_i64 klang_sh_host_builtin_count(void) {
    k_i64 n = 0;
    while (k_builtin_packages_c[n].name) n++;
    return n;
}

k_i64 klang_sh_host_builtin_info(k_i64 idx) {
    k_i64 n = klang_sh_host_builtin_count();
    if (idx < 0 || idx >= n) return 0;
    const KHostBuiltinPackage *b = &k_builtin_packages_c[idx];
    k_reply_clear();
    k_reply_pack_cstr(b->name);
    k_reply_pack_cstr(b->srcdir ? b->srcdir : "");
    k_reply_pack_cstr(b->rspdir ? b->rspdir : "");
    k_reply_pack_cstr(b->symbols ? "1" : "0");
    return 1;
}

k_i64 klang_sh_host_fault_inject(sl_u8 name) {
    const char *env = getenv("K_TEST_FAULT_INJECT");
    if (!env || !*env || name.len <= 0) return 0;
    const char *p = env;
    size_t nlen = (size_t)name.len;
    while (*p) {
        const char *comma = strchr(p, ',');
        size_t slen = comma ? (size_t)(comma - p) : strlen(p);
        if (slen == nlen && memcmp(p, name.data, nlen) == 0) return 1;
        if (!comma) break;
        p = comma + 1;
    }
    return 0;
}

static char *g_inherited_path = NULL;
static int g_inherited_path_init = 0;

void klang_sh_host_inherited_path(void) {
    if (!g_inherited_path_init) {
        const char *p = getenv("PATH");
        size_t n = p ? strlen(p) : 0;
        g_inherited_path = (char *)malloc(n + 1);
        if (g_inherited_path) {
            if (n) memcpy(g_inherited_path, p, n);
            g_inherited_path[n] = '\0';
        }
        g_inherited_path_init = 1;
    }
    k_reply_set_cstr(g_inherited_path ? g_inherited_path : "");
}

void k_host_set_binary_stdio(void) {
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
}

void k_host_fast_exit(int code) {
    fflush(stdout);
    fflush(stderr);
#ifdef _WIN32
    TerminateProcess(GetCurrentProcess(), (UINT)code);
#else
    _exit(code);
#endif
}

void klang_sh_host_set_binary_stdio(void) {
    k_host_set_binary_stdio();
}

void klang_sh_host_fast_exit(k_i64 code) {
    k_host_fast_exit((int)code);
}

/* --- Minimal RFC-8259 top-level JSON field scanner (pure C11) --------------- */

static size_t k_json_skip_ws(const char *s, size_t n, size_t i) {
    while (i < n && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) i++;
    return i;
}

static size_t k_json_skip_string(const char *s, size_t n, size_t i) {
    if (i >= n || s[i] != '"') return n + 1;
    i++;
    while (i < n) {
        if (s[i] == '\\') {
            i += 2;
        } else if (s[i] == '"') {
            return i + 1;
        } else {
            i++;
        }
    }
    return n + 1;
}

static size_t k_json_skip_value(const char *s, size_t n, size_t i) {
    i = k_json_skip_ws(s, n, i);
    if (i >= n) return n + 1;
    if (s[i] == '"') return k_json_skip_string(s, n, i);
    if (s[i] == '{' || s[i] == '[') {
        int depth = 0;
        while (i < n) {
            if (s[i] == '"') {
                i = k_json_skip_string(s, n, i);
                if (i > n) return n + 1;
                continue;
            }
            if (s[i] == '{' || s[i] == '[') depth++;
            else if (s[i] == '}' || s[i] == ']') {
                depth--;
                if (depth == 0) return i + 1;
            }
            i++;
        }
        return n + 1;
    }
    while (i < n && s[i] != ',' && s[i] != '}' && s[i] != ']' &&
           s[i] != ' ' && s[i] != '\t' && s[i] != '\r' && s[i] != '\n') {
        i++;
    }
    return i;
}

/* Finds top-level field `key` inside JSON object `s[0..n)`. Sets val_out and val_len_out. */
static int k_json_find_field(const char *s, size_t n, const char *key,
                             const char **val_out, size_t *val_len_out) {
    size_t klen = strlen(key);
    size_t i = k_json_skip_ws(s, n, 0);
    if (i >= n || s[i] != '{') return 0;
    i++;
    for (;;) {
        i = k_json_skip_ws(s, n, i);
        if (i >= n || s[i] == '}') return 0;
        if (s[i] != '"') return 0;
        size_t ks = i + 1;
        size_t ke = k_json_skip_string(s, n, i);
        if (ke > n) return 0;
        size_t raw_klen = (ke - 1) - ks;
        i = k_json_skip_ws(s, n, ke);
        if (i >= n || s[i] != ':') return 0;
        i = k_json_skip_ws(s, n, i + 1);
        size_t vs = i;
        size_t ve = k_json_skip_value(s, n, vs);
        if (ve > n) return 0;
        if (raw_klen == klen && memcmp(s + ks, key, klen) == 0) {
            *val_out = s + vs;
            *val_len_out = ve - vs;
            return 1;
        }
        i = k_json_skip_ws(s, n, ve);
        if (i < n && s[i] == ',') { i++; continue; }
        return 0;
    }
}

static int k_json_raw_eq_str(const char *v, size_t vl, const char *lit) {
    size_t ll = strlen(lit);
    return vl == ll + 2 && v[0] == '"' && v[vl - 1] == '"' && memcmp(v + 1, lit, ll) == 0;
}

/* --- Framed Content-Length reader for FILE* stdin --------------------------- */

static int k_read_framed_file(FILE *in, KBuf *body) {
    size_t length = (size_t)-1;
    KBuf line = { NULL, 0, 0 };
    for (;;) {
        kbuf_clear(&line);
        int c;
        while ((c = fgetc(in)) != EOF && c != '\n') kbuf_push(&line, (char)c);
        if (c == EOF) { kbuf_free(&line); return 0; }
        if (line.len > 0 && line.data[line.len - 1] == '\r') {
            line.len--;
            line.data[line.len] = '\0';
        }
        if (line.len == 0) break;
        if (line.len >= 15 && memcmp(line.data, "Content-Length:", 15) == 0) {
            length = (size_t)strtoull(line.data + 15, NULL, 10);
        }
    }
    kbuf_free(&line);
    if (length == (size_t)-1 || length > ((size_t)64 << 20)) return 0;
    kbuf_clear(body);
    if (length > 0) {
        kbuf_reserve(body, length + 1);
        if (fread(body->data, 1, length, in) != length) return 0;
        body->len = length;
        body->data[length] = '\0';
    }
    return 1;
}

/* --- Pure C11 LSP Transport (stdin reader thread + cancel queue) ------------ */

typedef struct KLspMsgNode {
    char *body;
    size_t body_len;
    char *id;
    size_t id_len;
    int is_exit;
    struct KLspMsgNode *next;
} KLspMsgNode;

typedef struct KLspCancelNode {
    char *id;
    size_t id_len;
    struct KLspCancelNode *next;
} KLspCancelNode;

typedef struct KLspIoState {
    int initialized;
    k_mutex_t mu;
    k_cond_t cv;
    KLspMsgNode *q_head;
    KLspMsgNode *q_tail;
    KLspCancelNode *cancelled;
    volatile int cancel_flag;
    volatile int cancel_active;
} KLspIoState;

static KLspIoState g_lsp_io = { 0 };
static KHostLspExtCallback g_lsp_ext_cb = NULL;
static void *g_lsp_ext_ctx = NULL;

void k_host_set_lsp_ext_callback(KHostLspExtCallback cb, void *ctx) {
    g_lsp_ext_cb = cb;
    g_lsp_ext_ctx = ctx;
}

int k_host_lsp_cancel_triggered(void) {
    return g_lsp_io.cancel_active && g_lsp_io.cancel_flag;
}

static void k_lsp_io_push_locked(KLspMsgNode *node) {
    node->next = NULL;
    if (g_lsp_io.q_tail) g_lsp_io.q_tail->next = node;
    else g_lsp_io.q_head = node;
    g_lsp_io.q_tail = node;
}

static void k_lsp_io_reader_body(void) {
    KBuf body = { NULL, 0, 0 };
    while (k_read_framed_file(stdin, &body)) {
        const char *mv = NULL, *iv = NULL;
        size_t ml = 0, il = 0;
        int has_m = k_json_find_field(body.data, body.len, "method", &mv, &ml);
        int has_id = k_json_find_field(body.data, body.len, "id", &iv, &il);

        if (has_m && k_json_raw_eq_str(mv, ml, "$/cancelRequest")) {
            const char *pv = NULL, *cv = NULL;
            size_t pl = 0, cl = 0;
            if (k_json_find_field(body.data, body.len, "params", &pv, &pl) &&
                k_json_find_field(pv, pl, "id", &cv, &cl) && cl > 0) {
                KLspCancelNode *cn = (KLspCancelNode *)malloc(sizeof *cn);
                cn->id = (char *)malloc(cl + 1);
                memcpy(cn->id, cv, cl);
                cn->id[cl] = '\0';
                cn->id_len = cl;
                k_mutex_lock(&g_lsp_io.mu);
                cn->next = g_lsp_io.cancelled;
                g_lsp_io.cancelled = cn;
                k_cond_signal_all(&g_lsp_io.cv);
                k_mutex_unlock(&g_lsp_io.mu);
            }
            continue;
        }

        KLspMsgNode *node = (KLspMsgNode *)calloc(1, sizeof *node);
        node->body = (char *)malloc(body.len + 1);
        if (body.len > 0) memcpy(node->body, body.data, body.len);
        node->body[body.len] = '\0';
        node->body_len = body.len;
        if (has_id && il > 0) {
            node->id = (char *)malloc(il + 1);
            memcpy(node->id, iv, il);
            node->id[il] = '\0';
            node->id_len = il;
        }

        k_mutex_lock(&g_lsp_io.mu);
        if (has_m && (k_json_raw_eq_str(mv, ml, "textDocument/didChange") ||
                      k_json_raw_eq_str(mv, ml, "textDocument/didOpen") ||
                      k_json_raw_eq_str(mv, ml, "textDocument/didClose"))) {
            g_lsp_io.cancel_flag = 1;
        }
        k_lsp_io_push_locked(node);
        k_cond_signal_all(&g_lsp_io.cv);
        k_mutex_unlock(&g_lsp_io.mu);
    }
    kbuf_free(&body);

    KLspMsgNode *eof_node = (KLspMsgNode *)calloc(1, sizeof *eof_node);
    eof_node->is_exit = 1;
    k_mutex_lock(&g_lsp_io.mu);
    k_lsp_io_push_locked(eof_node);
    k_cond_signal_all(&g_lsp_io.cv);
    k_mutex_unlock(&g_lsp_io.mu);
}

#ifdef _WIN32
static unsigned __stdcall k_lsp_io_thread(void *arg) { (void)arg; k_lsp_io_reader_body(); return 0; }
#else
static void *k_lsp_io_thread(void *arg) { (void)arg; k_lsp_io_reader_body(); return NULL; }
#endif

void klang_sh_host_lsp_start(void) {
    if (!g_lsp_io.initialized) {
        k_mutex_init(&g_lsp_io.mu);
        k_cond_init(&g_lsp_io.cv);
        g_lsp_io.initialized = 1;
    }
    g_lsp_io.cancel_flag = 0;
    g_lsp_io.cancel_active = 0;
#ifdef _WIN32
    HANDLE h = (HANDLE)_beginthreadex(NULL, 0, k_lsp_io_thread, NULL, 0, NULL);
    if (h) CloseHandle(h);
#else
    pthread_t th;
    if (pthread_create(&th, NULL, k_lsp_io_thread, NULL) == 0) pthread_detach(th);
#endif
}

/* Returns: 0 = timeout, -1 = EOF, 1 = normal msg (in host reply), 2 = cancelled msg (in host reply). */
k_i64 klang_sh_host_lsp_pop(k_i64 wait_ms) {
    k_mutex_lock(&g_lsp_io.mu);
    if (wait_ms >= 0) {
        if (!g_lsp_io.q_head) {
            k_cond_timedwait_ms(&g_lsp_io.cv, &g_lsp_io.mu, wait_ms);
        }
        if (!g_lsp_io.q_head) {
            k_mutex_unlock(&g_lsp_io.mu);
            return 0;
        }
    } else {
        while (!g_lsp_io.q_head) k_cond_wait(&g_lsp_io.cv, &g_lsp_io.mu);
    }
    KLspMsgNode *node = g_lsp_io.q_head;
    g_lsp_io.q_head = node->next;
    if (!g_lsp_io.q_head) g_lsp_io.q_tail = NULL;

    int is_cancelled = 0;
    if (!node->is_exit && node->id && node->id_len > 0) {
        KLspCancelNode **pp = &g_lsp_io.cancelled;
        while (*pp) {
            KLspCancelNode *cur = *pp;
            if (cur->id_len == node->id_len && memcmp(cur->id, node->id, node->id_len) == 0) {
                *pp = cur->next;
                free(cur->id);
                free(cur);
                is_cancelled = 1;
                break;
            }
            pp = &cur->next;
        }
    }
    k_mutex_unlock(&g_lsp_io.mu);

    if (node->is_exit) {
        free(node);
        return -1;
    }
    k_reply_set(node->body, node->body_len);
    free(node->body);
    free(node->id);
    free(node);
    return is_cancelled ? 2 : 1;
}

void klang_sh_host_lsp_clear_cancel(void) {
    g_lsp_io.cancel_flag = 0;
}

void klang_sh_host_lsp_set_cancel_active_c(k_i64 active) {
    g_lsp_io.cancel_active = (active != 0) ? 1 : 0;
}

void klang_sh_host_lsp_send_stdout(sl_u8 body) {
    fprintf(stdout, "Content-Length: %zu\r\n\r\n", (size_t)body.len);
    if (body.len > 0) fwrite(body.data, 1, (size_t)body.len, stdout);
    fflush(stdout);
}

k_i64 klang_sh_host_lsp_ext_call_c(k_i64 op, sl_u8 a, sl_u8 b) {
    k_reply_clear();
    if (!g_lsp_ext_cb) return 0;
    char *rep = NULL;
    size_t rep_len = 0;
    int64_t rc = g_lsp_ext_cb(g_lsp_ext_ctx, (int64_t)op,
                              (const char *)a.data, (size_t)a.len,
                              (const char *)b.data, (size_t)b.len,
                              &rep, &rep_len);
    if (rep) {
        k_reply_set(rep, rep_len);
        free(rep);
    }
    return (k_i64)rc;
}

/* --- Pure C11 DAP Transport (stdin reader + lldb-dap subprocess pipes) ------ */

typedef struct KDapItem {
    int kind; /* 1=ClientMsg, 2=BackendEvent, 3=ClientEof, 4=BackendEof */
    char *raw;
    size_t len;
    struct KDapItem *next;
} KDapItem;

typedef struct KDapPending {
    int64_t seq;
    int done;
    char *resp;
    size_t resp_len;
    struct KDapPending *next;
} KDapPending;

typedef struct KDapIoState {
    int initialized;
    k_mutex_t q_mu;
    k_cond_t q_cv;
    KDapItem *q_head;
    KDapItem *q_tail;

    k_mutex_t pend_mu;
    k_cond_t pend_cv;
    KDapPending *pend_head;
    int backend_eof;

    k_mutex_t write_mu;
    k_mutex_t err_mu;
    KBuf err_buf;

    struct subprocess_s proc;
    int backend_started;
    int backend_joined;
    k_thread_t stderr_th;
    int stderr_th_started;
    k_thread_t backend_th;
    int backend_th_started;

    KBuf rbuf;
    size_t rpos;
} KDapIoState;

static KDapIoState g_dap_io = { 0 };

static void k_dap_init_once(void) {
    if (g_dap_io.initialized) return;
    k_mutex_init(&g_dap_io.q_mu);
    k_cond_init(&g_dap_io.q_cv);
    k_mutex_init(&g_dap_io.pend_mu);
    k_cond_init(&g_dap_io.pend_cv);
    k_mutex_init(&g_dap_io.write_mu);
    k_mutex_init(&g_dap_io.err_mu);
    g_dap_io.initialized = 1;
}

static void k_dap_push_item(int kind, const char *data, size_t len) {
    KDapItem *it = (KDapItem *)calloc(1, sizeof *it);
    it->kind = kind;
    if (data && len > 0) {
        it->raw = (char *)malloc(len + 1);
        memcpy(it->raw, data, len);
        it->raw[len] = '\0';
        it->len = len;
    }
    k_mutex_lock(&g_dap_io.q_mu);
    if (g_dap_io.q_tail) g_dap_io.q_tail->next = it;
    else g_dap_io.q_head = it;
    g_dap_io.q_tail = it;
    k_cond_signal_one(&g_dap_io.q_cv);
    k_mutex_unlock(&g_dap_io.q_mu);
}

static void k_dap_client_loop(void) {
    KBuf raw = { NULL, 0, 0 };
    while (k_read_framed_file(stdin, &raw)) {
        k_dap_push_item(1, raw.data, raw.len);
    }
    kbuf_free(&raw);
    k_dap_push_item(3, NULL, 0);
}

#ifdef _WIN32
static unsigned __stdcall k_dap_client_thread(void *arg) { (void)arg; k_dap_client_loop(); return 0; }
#else
static void *k_dap_client_thread(void *arg) { (void)arg; k_dap_client_loop(); return NULL; }
#endif

static int k_dap_pipe_refill(void) {
    if (g_dap_io.rpos > 0 && g_dap_io.rpos >= g_dap_io.rbuf.len) {
        g_dap_io.rbuf.len = 0;
        g_dap_io.rpos = 0;
    } else if (g_dap_io.rpos > 8192) {
        size_t rem = g_dap_io.rbuf.len - g_dap_io.rpos;
        memmove(g_dap_io.rbuf.data, g_dap_io.rbuf.data + g_dap_io.rpos, rem);
        g_dap_io.rbuf.len = rem;
        g_dap_io.rpos = 0;
    }
    char tmp[4096];
    unsigned n = subprocess_read_stdout(&g_dap_io.proc, tmp, sizeof tmp);
    if (!n) return 0;
    kbuf_append(&g_dap_io.rbuf, tmp, (size_t)n);
    return 1;
}

static int k_dap_pipe_read_line(KBuf *line) {
    kbuf_clear(line);
    for (;;) {
        for (size_t i = g_dap_io.rpos; i < g_dap_io.rbuf.len; i++) {
            if (g_dap_io.rbuf.data[i] == '\n') {
                size_t len = i - g_dap_io.rpos;
                if (len > 0 && g_dap_io.rbuf.data[g_dap_io.rpos + len - 1] == '\r') len--;
                kbuf_append(line, g_dap_io.rbuf.data + g_dap_io.rpos, len);
                g_dap_io.rpos = i + 1;
                return 1;
            }
        }
        if (!k_dap_pipe_refill()) return 0;
    }
}

static int k_dap_pipe_read_exact(size_t want, KBuf *out) {
    kbuf_clear(out);
    kbuf_reserve(out, want + 1);
    while (out->len < want) {
        size_t avail = g_dap_io.rbuf.len - g_dap_io.rpos;
        if (avail > 0) {
            size_t take = want - out->len;
            if (avail < take) take = avail;
            kbuf_append(out, g_dap_io.rbuf.data + g_dap_io.rpos, take);
            g_dap_io.rpos += take;
        } else if (!k_dap_pipe_refill()) {
            return 0;
        }
    }
    return 1;
}

static int k_dap_pipe_read_msg(KBuf *body) {
    size_t length = (size_t)-1;
    KBuf line = { NULL, 0, 0 };
    for (;;) {
        if (!k_dap_pipe_read_line(&line)) { kbuf_free(&line); return 0; }
        if (line.len == 0) break;
        if (line.len >= 15) {
            char pfx[16];
            for (int i = 0; i < 15; i++) {
                unsigned char c = (unsigned char)line.data[i];
                pfx[i] = (char)((c >= 'A' && c <= 'Z') ? (c + 32) : c);
            }
            pfx[15] = '\0';
            if (strcmp(pfx, "content-length:") == 0) {
                length = (size_t)strtoull(line.data + 15, NULL, 10);
            }
        }
    }
    kbuf_free(&line);
    if (length == (size_t)-1 || length > ((size_t)64 << 20)) return 0;
    return k_dap_pipe_read_exact(length, body);
}

static void k_dap_stderr_loop(void) {
    char buf[4096];
    unsigned n;
    while ((n = subprocess_read_stderr(&g_dap_io.proc, buf, sizeof buf)) > 0) {
        k_mutex_lock(&g_dap_io.err_mu);
        if (g_dap_io.err_buf.len < 16384) kbuf_append(&g_dap_io.err_buf, buf, (size_t)n);
        k_mutex_unlock(&g_dap_io.err_mu);
    }
}

static void k_dap_backend_loop(void) {
    KBuf raw = { NULL, 0, 0 };
    while (k_dap_pipe_read_msg(&raw)) {
        const char *tv = NULL;
        size_t tl = 0;
        if (k_json_find_field(raw.data, raw.len, "type", &tv, &tl) &&
            k_json_raw_eq_str(tv, tl, "response")) {
            const char *rv = NULL;
            size_t rl = 0;
            int64_t rseq = 0;
            if (k_json_find_field(raw.data, raw.len, "request_seq", &rv, &rl) && rl > 0) {
                char num[32];
                size_t cn = rl < sizeof(num) - 1 ? rl : sizeof(num) - 1;
                memcpy(num, rv, cn);
                num[cn] = '\0';
                rseq = strtoll(num, NULL, 10);
            }
            k_mutex_lock(&g_dap_io.pend_mu);
            for (KDapPending *p = g_dap_io.pend_head; p; p = p->next) {
                if (p->seq == rseq) {
                    p->resp = (char *)malloc(raw.len + 1);
                    if (raw.len > 0) memcpy(p->resp, raw.data, raw.len);
                    p->resp[raw.len] = '\0';
                    p->resp_len = raw.len;
                    p->done = 1;
                    k_cond_signal_all(&g_dap_io.pend_cv);
                    break;
                }
            }
            k_mutex_unlock(&g_dap_io.pend_mu);
        } else {
            k_dap_push_item(2, raw.data, raw.len);
        }
    }
    kbuf_free(&raw);

    k_mutex_lock(&g_dap_io.pend_mu);
    g_dap_io.backend_eof = 1;
    k_cond_signal_all(&g_dap_io.pend_cv);
    k_mutex_unlock(&g_dap_io.pend_mu);
    k_dap_push_item(4, NULL, 0);
}

#ifdef _WIN32
static unsigned __stdcall k_dap_stderr_thread(void *arg) { (void)arg; k_dap_stderr_loop(); return 0; }
static unsigned __stdcall k_dap_backend_thread(void *arg) { (void)arg; k_dap_backend_loop(); return 0; }
#else
static void *k_dap_stderr_thread(void *arg) { (void)arg; k_dap_stderr_loop(); return NULL; }
static void *k_dap_backend_thread(void *arg) { (void)arg; k_dap_backend_loop(); return NULL; }
#endif

void klang_sh_host_dap_start_client(void) {
    k_dap_init_once();
#ifdef _WIN32
    HANDLE h = (HANDLE)_beginthreadex(NULL, 0, k_dap_client_thread, NULL, 0, NULL);
    if (h) CloseHandle(h);
#else
    pthread_t th;
    if (pthread_create(&th, NULL, k_dap_client_thread, NULL) == 0) pthread_detach(th);
#endif
}

k_i64 klang_sh_host_dap_pop(void) {
    k_dap_init_once();
    k_mutex_lock(&g_dap_io.q_mu);
    while (!g_dap_io.q_head) k_cond_wait(&g_dap_io.q_cv, &g_dap_io.q_mu);
    KDapItem *it = g_dap_io.q_head;
    g_dap_io.q_head = it->next;
    if (!g_dap_io.q_head) g_dap_io.q_tail = NULL;
    k_mutex_unlock(&g_dap_io.q_mu);

    int kind = it->kind;
    if (it->raw && it->len > 0) k_reply_set(it->raw, it->len);
    else k_reply_clear();
    free(it->raw);
    free(it);
    return (k_i64)kind;
}

k_i64 klang_sh_host_dap_start_backend(sl_u8 path) {
    k_dap_init_once();
    if (g_dap_io.backend_started) return 1;
    char *exe = (char *)malloc((size_t)path.len + 1);
    if (!exe) return 0;
    if (path.len > 0) memcpy(exe, path.data, (size_t)path.len);
    exe[path.len] = '\0';

    const char *argv[2] = { exe, NULL };
    int opts = subprocess_option_inherit_environment |
               subprocess_option_search_user_path |
               subprocess_option_enable_async |
               subprocess_option_no_window;
    memset(&g_dap_io.proc, 0, sizeof g_dap_io.proc);
    if (subprocess_create_ex(argv, opts, NULL, NULL, &g_dap_io.proc) != 0) {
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
    g_dap_io.backend_started = 1;
    g_dap_io.backend_joined = 0;
    g_dap_io.backend_eof = 0;
    g_dap_io.rpos = 0;
    kbuf_clear(&g_dap_io.rbuf);
    kbuf_clear(&g_dap_io.err_buf);
#ifdef _WIN32
    g_dap_io.stderr_th = (HANDLE)_beginthreadex(NULL, 0, k_dap_stderr_thread, NULL, 0, NULL);
    g_dap_io.stderr_th_started = g_dap_io.stderr_th != NULL;
    g_dap_io.backend_th = (HANDLE)_beginthreadex(NULL, 0, k_dap_backend_thread, NULL, 0, NULL);
    g_dap_io.backend_th_started = g_dap_io.backend_th != NULL;
#else
    g_dap_io.stderr_th_started = (pthread_create(&g_dap_io.stderr_th, NULL, k_dap_stderr_thread, NULL) == 0);
    g_dap_io.backend_th_started = (pthread_create(&g_dap_io.backend_th, NULL, k_dap_backend_thread, NULL) == 0);
#endif
    return 1;
}

k_i64 klang_sh_host_dap_backend_started(void) {
    return g_dap_io.backend_started ? 1 : 0;
}

k_i64 klang_sh_host_dap_backend_req(sl_u8 wire, k_i64 seq) {
    if (!g_dap_io.backend_started) return 0;
    KDapPending pend;
    memset(&pend, 0, sizeof pend);
    pend.seq = (int64_t)seq;

    k_mutex_lock(&g_dap_io.pend_mu);
    if (g_dap_io.backend_eof) {
        k_mutex_unlock(&g_dap_io.pend_mu);
        return 0;
    }
    pend.next = g_dap_io.pend_head;
    g_dap_io.pend_head = &pend;
    k_mutex_unlock(&g_dap_io.pend_mu);

    int wrote = 0;
    k_mutex_lock(&g_dap_io.write_mu);
    if (g_dap_io.proc.stdin_file) {
        size_t n = (size_t)wire.len;
        wrote = (n == 0 || fwrite(wire.data, 1, n, g_dap_io.proc.stdin_file) == n) &&
                fflush(g_dap_io.proc.stdin_file) == 0;
    }
    k_mutex_unlock(&g_dap_io.write_mu);

    k_mutex_lock(&g_dap_io.pend_mu);
    if (wrote) {
        while (!pend.done && !g_dap_io.backend_eof) {
            k_cond_wait(&g_dap_io.pend_cv, &g_dap_io.pend_mu);
        }
    }
    KDapPending **pp = &g_dap_io.pend_head;
    while (*pp) {
        if (*pp == &pend) { *pp = pend.next; break; }
        pp = &(*pp)->next;
    }
    k_mutex_unlock(&g_dap_io.pend_mu);

    if (!pend.done) {
        free(pend.resp);
        return 0;
    }
    k_reply_set(pend.resp, pend.resp_len);
    free(pend.resp);
    return 1;
}

void klang_sh_host_dap_backend_stderr(void) {
    k_dap_init_once();
    k_mutex_lock(&g_dap_io.err_mu);
    k_reply_set(g_dap_io.err_buf.data, g_dap_io.err_buf.len);
    k_mutex_unlock(&g_dap_io.err_mu);
}

void klang_sh_host_dap_stop(void) {
    if (!g_dap_io.backend_started || g_dap_io.backend_joined) return;
    k_mutex_lock(&g_dap_io.write_mu);
    if (g_dap_io.proc.stdin_file) {
        fclose(g_dap_io.proc.stdin_file);
        g_dap_io.proc.stdin_file = NULL;
    }
    k_mutex_unlock(&g_dap_io.write_mu);
    subprocess_terminate(&g_dap_io.proc);
#ifdef _WIN32
    if (g_dap_io.backend_th_started) { WaitForSingleObject(g_dap_io.backend_th, INFINITE); CloseHandle(g_dap_io.backend_th); }
    if (g_dap_io.stderr_th_started) { WaitForSingleObject(g_dap_io.stderr_th, INFINITE); CloseHandle(g_dap_io.stderr_th); }
#else
    if (g_dap_io.backend_th_started) pthread_join(g_dap_io.backend_th, NULL);
    if (g_dap_io.stderr_th_started) pthread_join(g_dap_io.stderr_th, NULL);
#endif
    int code = 0;
    subprocess_join(&g_dap_io.proc, &code);
    subprocess_destroy(&g_dap_io.proc);
    g_dap_io.backend_joined = 1;
    g_dap_io.backend_started = 0;
}

/* --- Runtime inline files, exe path, macOS SDK, path identity, color -------- */

static const char *g_host_argv0 = "k";

void k_host_set_argv0(const char *argv0) {
    if (argv0 && *argv0) g_host_argv0 = argv0;
}

k_i64 klang_sh_host_runtime_file(sl_u8 name) {
    k_reply_clear();
    for (size_t i = 0; k_runtime_files_c[i].name; i++) {
        const char *rn = k_runtime_files_c[i].name;
        if (strlen(rn) == (size_t)name.len && memcmp(rn, name.data, (size_t)name.len) == 0) {
            const KRuntimeChunk *cs = k_runtime_files_c[i].chunks;
            for (size_t c = 0; c < k_runtime_files_c[i].count; c++) {
                kbuf_append(&t_host_reply, cs[c].text, cs[c].len);
            }
            return 1;
        }
    }
    return 0;
}

void klang_sh_host_runtime_version(void) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; k_runtime_files_c[i].name; i++) {
        const KRuntimeChunk *cs = k_runtime_files_c[i].chunks;
        for (size_t c = 0; c < k_runtime_files_c[i].count; c++) {
            const unsigned char *p = (const unsigned char *)cs[c].text;
            for (size_t k = 0; k < cs[c].len; k++) {
                h = (h ^ p[k]) * 1099511628211ULL;
            }
        }
    }
    char buf[17];
    snprintf(buf, sizeof buf, "%012llx", (unsigned long long)(h >> 16));
    k_reply_set_cstr(buf);
}

void klang_sh_host_exe_path(void) {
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
    k_reply_set_cstr(g_host_argv0);
}

static int k_stderr_is_terminal(void) {
#ifdef _WIN32
    DWORD mode;
    return GetConsoleMode(GetStdHandle(STD_ERROR_HANDLE), &mode) != 0;
#else
    const char *term = getenv("TERM");
    return isatty(STDERR_FILENO) && !(term && strcmp(term, "dumb") == 0);
#endif
}

k_i64 klang_sh_host_stderr_color(k_i64 force_in) {
    int force = force_in != 0;
    if (!force) {
        const char *nc = getenv("NO_COLOR");
        if (nc && *nc) return 0;
        const char *cf = getenv("CLICOLOR_FORCE");
        force = (cf && *cf && strcmp(cf, "0") != 0);
    }
    if (!force && !k_stderr_is_terminal()) return 0;
#ifdef _WIN32
    HANDLE h = GetStdHandle(STD_ERROR_HANDLE);
    DWORD mode;
    if (GetConsoleMode(h, &mode) && !SetConsoleMode(h, mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING))
        return 0;
#endif
    return 1;
}

void klang_sh_host_mac_sdk(void) {
    k_reply_clear();
#ifdef __APPLE__
    void *xcs = dlopen("libxcselect.dylib", RTLD_GLOBAL | RTLD_LAZY);
    if (xcs) {
        typedef int (*xcselect_fn)(unsigned, char **);
        xcselect_fn fn = (xcselect_fn)dlsym(xcs, "xcselect_host_sdk_path");
        char *path = NULL;
        if (fn) fn(1, &path);
        if (path) {
            k_reply_set_cstr(path);
            free(path);
        }
    }
#endif
}

void klang_sh_host_path_identity(sl_u8 path, k_i64 include_ctime) {
    k_reply_clear();
    char *p = (char *)malloc((size_t)path.len + 1);
    if (!p) return;
    if (path.len > 0) memcpy(p, path.data, (size_t)path.len);
    p[path.len] = '\0';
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

void klang_sh_host_make_writable_tree(sl_u8 path) {
#ifdef _WIN32
    char *root = (char *)malloc((size_t)path.len + 1);
    if (!root) return;
    if (path.len > 0) memcpy(root, path.data, (size_t)path.len);
    root[path.len] = '\0';
    SetFileAttributesA(root, FILE_ATTRIBUTE_NORMAL);
    char **stack = (char **)malloc(sizeof(char *) * 64);
    size_t sp = 0, scap = 64;
    stack[sp++] = root;
    while (sp > 0) {
        char *dir = stack[--sp];
        size_t dlen = strlen(dir);
        char *pat = (char *)malloc(dlen + 3);
        memcpy(pat, dir, dlen);
        pat[dlen] = '\\'; pat[dlen + 1] = '*'; pat[dlen + 2] = '\0';
        WIN32_FIND_DATAA fd;
        HANDLE fh = FindFirstFileA(pat, &fd);
        free(pat);
        if (fh != INVALID_HANDLE_VALUE) {
            do {
                if (strcmp(fd.cFileName, ".") == 0 || strcmp(fd.cFileName, "..") == 0) continue;
                size_t clen = dlen + 1 + strlen(fd.cFileName);
                char *child = (char *)malloc(clen + 1);
                snprintf(child, clen + 1, "%s\\%s", dir, fd.cFileName);
                SetFileAttributesA(child, FILE_ATTRIBUTE_NORMAL);
                if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
                    if (sp >= scap) { scap *= 2; stack = (char **)realloc(stack, scap * sizeof(char *)); }
                    stack[sp++] = child;
                } else {
                    free(child);
                }
            } while (FindNextFileA(fh, &fd));
            FindClose(fh);
        }
        free(dir);
    }
    free(stack);
#else
    (void)path;
#endif
}

/* --- Compiler stack runner (64MB/128MB thread) ------------------------------ */

#if !defined(NDEBUG) && (defined(_MSC_VER) || defined(K_COVERAGE_BUILD))
#define K_HOST_COMPILER_STACK ((size_t)128 << 20)
#else
#define K_HOST_COMPILER_STACK ((size_t)64 << 20)
#endif
#define K_HOST_STACK_HEADROOM ((size_t)4 << 20)

static K_TLS uintptr_t t_k_host_stack_floor = 0;

void k_host_set_stack_floor(uintptr_t floor) {
    t_k_host_stack_floor = floor;
}

static uintptr_t k_host_current_sp(void) {
#ifdef _MSC_VER
    return (uintptr_t)_AddressOfReturnAddress();
#else
    return (uintptr_t)__builtin_frame_address(0);
#endif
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

/* --- Pure C11 TinyCC JIT + Shared Library Loader (replaces src/jit.h) ------- */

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

static void k_jit_push_sym(const char *name, const void *addr) {
    if (g_jit_launch.sym_count >= g_jit_launch.sym_cap) {
        size_t nc = g_jit_launch.sym_cap ? g_jit_launch.sym_cap * 2 : 64;
        g_jit_launch.syms = (KJitSym *)realloc(g_jit_launch.syms, nc * sizeof(KJitSym));
        g_jit_launch.sym_cap = nc;
    }
    g_jit_launch.syms[g_jit_launch.sym_count].name = k_dup_cstr(name);
    g_jit_launch.syms[g_jit_launch.sym_count].addr = addr;
    g_jit_launch.sym_count++;
}

void klang_sh_host_jit_clear(void) {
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

void klang_sh_host_jit_add_builtin(k_i64 idx) {
    k_i64 n = klang_sh_host_builtin_count();
    if (idx < 0 || idx >= n) return;
    const KHostBuiltinPackage *b = &k_builtin_packages_c[idx];
    if (!b->symbols) return;
    for (const KHostSymbol *e = b->symbols(); e && e->name; e++) {
        k_jit_push_sym(e->name, e->addr);
    }
}

#ifdef K_PURE_C_HOST
static void k_err_set_cstr(const char *s);
#endif
static void k_set_dylib_err(const char *msg) {
    k_reply_set_cstr(msg);
#ifdef K_PURE_C_HOST
    k_err_set_cstr(msg);
#endif
}

k_i64 klang_sh_host_jit_add_dylib(sl_u8 path) {
    char *p = k_dup_slice(path.data, path.len);
    typedef const KHostSymbol *(*TableFn)(void);
    TableFn table = NULL;
#ifdef _WIN32
    int wlen = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, p, -1, NULL, 0);
    if (!wlen) {
        char msg[512];
        snprintf(msg, sizeof msg, "invalid UTF-8 library path %s", p);
        k_set_dylib_err(msg);
        free(p);
        return 0;
    }
    wchar_t *wp = (wchar_t *)malloc((size_t)wlen * sizeof(wchar_t));
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, p, -1, wp, wlen);
    DWORD old_mode = 0;
    BOOL restored = SetThreadErrorMode(SEM_FAILCRITICALERRORS | SEM_NOOPENFILEERRORBOX, &old_mode);
    HMODULE mod = LoadLibraryW(wp);
    DWORD load_err = mod ? 0 : GetLastError();
    if (restored) SetThreadErrorMode(old_mode, NULL);
    free(wp);
    if (!mod) {
        char msg[512];
        snprintf(msg, sizeof msg, "cannot load %s (Windows error %u)", p, (unsigned)load_err);
        k_set_dylib_err(msg);
        free(p);
        return 0;
    }
    table = (TableFn)GetProcAddress(mod, "k_symbols");
    if (!table) {
        FreeLibrary(mod);
        char msg[512];
        snprintf(msg, sizeof msg, "%s has no k_symbols table", p);
        k_set_dylib_err(msg);
        free(p);
        return 0;
    }
#else
    void *mod = dlopen(p, RTLD_NOW | RTLD_LOCAL);
    if (!mod) {
        const char *why = dlerror();
        char msg[1024];
        snprintf(msg, sizeof msg, "cannot load %s: %s", p, why ? why : "unknown error");
        k_set_dylib_err(msg);
        free(p);
        return 0;
    }
    table = (TableFn)dlsym(mod, "k_symbols");
    if (!table) {
        dlclose(mod);
        char msg[512];
        snprintf(msg, sizeof msg, "%s has no k_symbols table", p);
        k_set_dylib_err(msg);
        free(p);
        return 0;
    }
#endif
    for (const KHostSymbol *e = table(); e && e->name; e++) {
        k_jit_push_sym(e->name, e->addr);
    }
    free(p);
    return 1;
}

void klang_sh_host_jit_prepare(sl_u8 csrc, sl_u8 libpath, sl_u8 progname,
                               sl_u8 progargs_nul, sl_u8 debug_fns_nul, k_i64 is_debug) {
    free(g_jit_launch.csrc); g_jit_launch.csrc = k_dup_slice(csrc.data, csrc.len);
    free(g_jit_launch.libpath); g_jit_launch.libpath = k_dup_slice(libpath.data, libpath.len);
    free(g_jit_launch.progname); g_jit_launch.progname = k_dup_slice(progname.data, progname.len);
    g_jit_launch.is_debug = is_debug != 0;

    for (size_t i = 0; i < g_jit_launch.progarg_count; i++) free(g_jit_launch.progargs[i]);
    free(g_jit_launch.progargs);
    g_jit_launch.progargs = NULL;
    g_jit_launch.progarg_count = 0;

    size_t acap = 0;
    int64_t pos = 0;
    while (pos < progargs_nul.len) {
        const uint8_t *z = (const uint8_t *)memchr(progargs_nul.data + pos, 0,
                                                   (size_t)(progargs_nul.len - pos));
        if (!z) break;
        int64_t slen = (int64_t)(z - (progargs_nul.data + pos));
        if (g_jit_launch.progarg_count >= acap) {
            acap = acap ? acap * 2 : 8;
            g_jit_launch.progargs = (char **)realloc(g_jit_launch.progargs, acap * sizeof(char *));
        }
        g_jit_launch.progargs[g_jit_launch.progarg_count++] = k_dup_slice(progargs_nul.data + pos, slen);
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
    while (pos < debug_fns_nul.len) {
        const uint8_t *z1 = (const uint8_t *)memchr(debug_fns_nul.data + pos, 0,
                                                    (size_t)(debug_fns_nul.len - pos));
        if (!z1) break;
        int64_t l1 = (int64_t)(z1 - (debug_fns_nul.data + pos));
        int64_t p2 = pos + l1 + 1;
        if (p2 > debug_fns_nul.len) break;
        const uint8_t *z2 = (const uint8_t *)memchr(debug_fns_nul.data + p2, 0,
                                                    (size_t)(debug_fns_nul.len - p2));
        if (!z2) break;
        int64_t l2 = (int64_t)(z2 - (debug_fns_nul.data + p2));
        if (g_jit_launch.debug_fn_count >= dcap) {
            dcap = dcap ? dcap * 2 : 16;
            g_jit_launch.debug_fns = (KJitFnPair *)realloc(g_jit_launch.debug_fns, dcap * sizeof(KJitFnPair));
        }
        g_jit_launch.debug_fns[g_jit_launch.debug_fn_count].cname = k_dup_slice(debug_fns_nul.data + pos, l1);
        g_jit_launch.debug_fns[g_jit_launch.debug_fn_count].kname = k_dup_slice(debug_fns_nul.data + p2, l2);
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
        if (strcmp(g_jit_launch.debug_fns[i].cname, fn) == 0) return g_jit_launch.debug_fns[i].kname;
    }
    if (stripped != fn) {
        for (size_t i = 0; i < g_jit_launch.debug_fn_count; i++) {
            if (strcmp(g_jit_launch.debug_fns[i].cname, stripped) == 0) return g_jit_launch.debug_fns[i].kname;
        }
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
    if (file && *file && line > 0)
        fprintf(stderr, "  %s %s (%s:%d)\n", tag, display, file, line);
    else
        fprintf(stderr, "  %s %s\n", tag, display);
    fflush(stderr);
    ctx->shown++;
    if (strcmp(display, "main") == 0 || strcmp(raw, "main_g") == 0 || strcmp(stripped, "main_g") == 0)
        return 0;
    return 1;
}

static void k_jit_rt_bt_hook(void *fp, void *ip) {
    tcc_backtrace_from(fp, ip, NULL);
}

typedef struct KJitCompileCtx {
    TCCState *state;
    KBuf err;
} KJitCompileCtx;

static int k_jit_compile_worker(void *vp) {
    KJitCompileCtx *cc = (KJitCompileCtx *)vp;
    KBuf diags = { NULL, 0, 0 };
    TCCState *s = tcc_new();
    if (!s) {
        kbuf_append(&cc->err, "libtcc: out of memory", 21);
        return 1;
    }
    tcc_set_error_func(s, &diags, k_jit_diag_cb);
    tcc_set_lib_path(s, g_jit_launch.libpath);
    tcc_set_options(s, "-nostdinc -nostdlib -Wl,-nostdlib");
    if (g_jit_launch.is_debug) tcc_set_options(s, "-bt64");

    size_t lplen = strlen(g_jit_launch.libpath);
    char *inc1 = (char *)malloc(lplen + 32);
    char *inc2 = (char *)malloc(lplen + 32);
    char *sup = (char *)malloc(lplen + 32);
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
        klang_sh_host_jit_clear();
        return 1;
    }
    kbuf_free(&cc.err);
    TCCState *s = cc.state;
    int (*entry)(int, char **) = (int (*)(int, char **))tcc_get_symbol(s, "main");
    void (*cleanup)(void) = (void (*)(void))tcc_get_symbol(s, "k_jit_cleanup");
    if (!entry || !cleanup) {
        fprintf(stderr, "libtcc: cannot find the program entry points\n");
        tcc_delete(s);
        klang_sh_host_jit_clear();
        return 1;
    }

    /* Resolve absolute parent directory of progname for os::resource_dir(). */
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
    klang_sh_host_jit_clear();
    return code;
}

/* --- Pure C11 replacements for selfhost_bridge.cpp / progress.cpp / process.cpp --- */
#ifdef K_PURE_C_HOST

static K_TLS KBuf t_host_out = { NULL, 0, 0 };
static K_TLS uint64_t t_host_u64 = 0;
static K_TLS KBuf t_host_err = { NULL, 0, 0 };
static K_TLS KBuf t_shader_buf = { NULL, 0, 0 };

void k_host_get_out(const char **data_out, size_t *len_out) {
    *data_out = t_host_out.data ? t_host_out.data : "";
    *len_out = t_host_out.len;
}

void k_host_clear_out(void) { kbuf_clear(&t_host_out); }
uint64_t k_host_get_u64(void) { return t_host_u64; }

void klang_sh_host_set(sl_u8 data) {
    kbuf_clear(&t_host_out);
    if (data.len > 0) kbuf_append(&t_host_out, data.data, (size_t)data.len);
}

void klang_sh_host_set_u64(k_u64 val) {
    t_host_u64 = (uint64_t)val;
}

k_i64 klang_sh_k_rounds(void) {
    return getenv("K_ROUNDS") ? 1 : 0;
}

void klang_sh_stderr(sl_u8 s) {
    if (s.len > 0) fwrite(s.data, 1, (size_t)s.len, stderr);
}

k_i64 klang_sh_stack_low(void) {
    if (k_host_lsp_cancel_triggered()) return 2;
    if (t_k_host_stack_floor == 0) return 0;
    return k_host_current_sp() < t_k_host_stack_floor ? 1 : 0;
}

/* Shader compiler cache (pure C11) */
typedef struct KShaderEntry {
    int stage;
    char *path;
    char *src;
    size_t src_len;
    char *blob;
    size_t blob_len;
} KShaderEntry;

static int g_sc_init = 0;
static k_mutex_t g_sc_mu;
static KShaderEntry *g_sc_items = NULL;
static size_t g_sc_count = 0;
static size_t g_sc_cap = 0;

k_i64 klang_sh_compile_shader(sl_u8 source, sl_u8 path, k_i64 stage) {
    if (!g_sc_init) { k_mutex_init(&g_sc_mu); g_sc_init = 1; }
    char *src_s = k_dup_slice(source.data, source.len);
    char *path_s = k_dup_slice(path.data, path.len);
    int st = (int)stage;
    k_mutex_lock(&g_sc_mu);
    for (size_t i = 0; i < g_sc_count; i++) {
        if (g_sc_items[i].stage == st &&
            g_sc_items[i].src_len == (size_t)source.len &&
            strcmp(g_sc_items[i].path, path_s) == 0 &&
            memcmp(g_sc_items[i].src, src_s, (size_t)source.len) == 0) {
            kbuf_clear(&t_shader_buf);
            kbuf_append(&t_shader_buf, g_sc_items[i].blob, g_sc_items[i].blob_len);
            k_mutex_unlock(&g_sc_mu);
            free(src_s);
            free(path_s);
            return 1;
        }
    }
    k_mutex_unlock(&g_sc_mu);

    k_shaderc_result r = k_shaderc_compile(src_s, path_s, st);
    if (!r.blob) {
        kbuf_clear(&t_shader_buf);
        const char *e = r.error ? r.error : "shader compilation failed";
        kbuf_append(&t_shader_buf, e, strlen(e));
        k_shaderc_free(&r);
        free(src_s);
        free(path_s);
        return 0;
    }
    kbuf_clear(&t_shader_buf);
    kbuf_append(&t_shader_buf, r.blob, r.size);
    char *blob_copy = (char *)malloc(r.size ? r.size : 1);
    if (r.size) memcpy(blob_copy, r.blob, r.size);
    size_t blob_sz = r.size;
    k_shaderc_free(&r);

    k_mutex_lock(&g_sc_mu);
    if (g_sc_count >= g_sc_cap) {
        size_t nc = g_sc_cap ? g_sc_cap * 2 : 16;
        g_sc_items = (KShaderEntry *)realloc(g_sc_items, nc * sizeof(KShaderEntry));
        g_sc_cap = nc;
    }
    g_sc_items[g_sc_count].stage = st;
    g_sc_items[g_sc_count].path = path_s;
    g_sc_items[g_sc_count].src = src_s;
    g_sc_items[g_sc_count].src_len = (size_t)source.len;
    g_sc_items[g_sc_count].blob = blob_copy;
    g_sc_items[g_sc_count].blob_len = blob_sz;
    g_sc_count++;
    k_mutex_unlock(&g_sc_mu);
    return 1;
}

k_i64 klang_sh_shader_len(void) { return (k_i64)t_shader_buf.len; }
void klang_sh_shader_copy(sl_u8 dst) {
    if (t_shader_buf.len > 0 && (size_t)dst.len >= t_shader_buf.len)
        memcpy(dst.data, t_shader_buf.data, t_shader_buf.len);
}

/* Pure C11 live terminal progress line (replaces src/progress.cpp) */
typedef struct KProgStep {
    char *label;
    int announce;
} KProgStep;

typedef struct KProgState {
    int init;
    k_mutex_t mu;
    k_cond_t wake;
    k_thread_t ticker;
    int ticker_active;
    int stop;
    int mode; /* -1=undecided, 0=plain, 1=live */
    KProgStep *steps;
    size_t step_count;
    size_t step_cap;
    int64_t start_ms;
    KBuf detail;
    KBuf partial;
    int escape;
    size_t shown;
    int spin;
} KProgState;

static KProgState g_prog = { 0 };

static int64_t k_prog_now_ms(void) {
#ifdef _WIN32
    return (int64_t)GetTickCount64();
#else
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (int64_t)tv.tv_sec * 1000 + (int64_t)(tv.tv_usec / 1000);
#endif
}

static void k_prog_init(void) {
    if (g_prog.init) return;
    k_mutex_init(&g_prog.mu);
    k_cond_init(&g_prog.wake);
    g_prog.mode = -1;
    g_prog.init = 1;
}

static size_t k_prog_cols(void) {
#ifdef _WIN32
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (GetConsoleScreenBufferInfo(GetStdHandle(STD_ERROR_HANDLE), &info))
        return (size_t)(info.srWindow.Right - info.srWindow.Left + 1);
#else
    struct winsize ws;
    if (ioctl(STDERR_FILENO, TIOCGWINSZ, &ws) == 0 && ws.ws_col) return (size_t)ws.ws_col;
#endif
    const char *env = getenv("COLUMNS");
    if (env && atoi(env) > 0) return (size_t)atoi(env);
    return 80;
}

static void k_prog_decide(void) {
    if (g_prog.mode >= 0) return;
    const char *env = getenv("K_PROGRESS");
    if (env && strcmp(env, "plain") == 0) g_prog.mode = 0;
    else if (env && strcmp(env, "live") == 0) g_prog.mode = 1;
    else g_prog.mode = k_stderr_is_terminal();
}

static void k_prog_write(const char *s, size_t n) {
    if (n > 0) fwrite(s, 1, n, stderr);
    fflush(stderr);
}

static void k_prog_erase(void) {
    if (!g_prog.shown) return;
    KBuf b = { NULL, 0, 0 };
    kbuf_push(&b, '\r');
    for (size_t i = 0; i < g_prog.shown; i++) kbuf_push(&b, ' ');
    kbuf_push(&b, '\r');
    k_prog_write(b.data, b.len);
    kbuf_free(&b);
    g_prog.shown = 0;
}

static void k_prog_draw(void) {
    size_t cols = k_prog_cols();
    if (cols < 21) return;
    cols -= 1;
    KProgStep *top = &g_prog.steps[g_prog.step_count - 1];
    const char *name = top->announce ? "" : top->label;
    int64_t secs = (k_prog_now_ms() - g_prog.start_ms) / 1000;
    if (secs < 0) secs = 0;
    char el[32];
    if (secs < 60) snprintf(el, sizeof el, "%llds", (long long)secs);
    else if (secs < 3600) snprintf(el, sizeof el, "%lldm%02llds", (long long)(secs / 60), (long long)(secs % 60));
    else snprintf(el, sizeof el, "%lldh%02lldm", (long long)(secs / 3600), (long long)((secs / 60) % 60));
    char spin_ch = "|/-\\"[g_prog.spin++ % 4];
    KBuf line = { NULL, 0, 0 };
    char pfx[64];
    snprintf(pfx, sizeof pfx, "  %c %s  ", spin_ch, el);
    kbuf_append(&line, pfx, strlen(pfx));
    if (*name) kbuf_append(&line, name, strlen(name));
    if (*name && g_prog.detail.len > 0) kbuf_append(&line, ": ", 2);
    if (g_prog.detail.len > 0) kbuf_append(&line, g_prog.detail.data, g_prog.detail.len);

    size_t width = 0;
    size_t cut_byte = line.len;
    for (size_t i = 0; i < line.len; i++) {
#ifndef _WIN32
        if (((unsigned char)line.data[i] & 0xC0) == 0x80) continue;
#endif
        if (width == cols - 3) cut_byte = i;
        width++;
    }
    if (width > cols) {
        line.len = cut_byte;
        kbuf_append(&line, "...", 3);
        width = cols;
    }
    KBuf out = { NULL, 0, 0 };
    kbuf_push(&out, '\r');
    kbuf_append(&out, line.data, line.len);
    for (size_t i = width; i < g_prog.shown; i++) kbuf_push(&out, ' ');
    k_prog_write(out.data, out.len);
    kbuf_free(&out);
    kbuf_free(&line);
    g_prog.shown = width;
}

static void k_prog_tick_body(void) {
    k_mutex_lock(&g_prog.mu);
    while (!g_prog.stop) {
        k_cond_timedwait_ms(&g_prog.wake, &g_prog.mu, 100);
        if (g_prog.stop) break;
        if (g_prog.step_count > 0 && k_prog_now_ms() - g_prog.start_ms >= 250) k_prog_draw();
    }
    k_mutex_unlock(&g_prog.mu);
}

#ifdef _WIN32
static unsigned __stdcall k_prog_tick_thread(void *a) { (void)a; k_prog_tick_body(); return 0; }
#else
static void *k_prog_tick_thread(void *a) { (void)a; k_prog_tick_body(); return NULL; }
#endif

void klang_sh_host_progress_step_begin(sl_u8 label, k_i64 announce) {
    k_prog_init();
    k_mutex_lock(&g_prog.mu);
    k_prog_decide();
    fflush(stdout);
    char *ls = k_dup_slice(label.data, label.len);
    if (announce) {
        k_prog_erase();
        k_prog_write(ls, (size_t)label.len);
        k_prog_write("\n", 1);
    }
    if (g_prog.step_count >= g_prog.step_cap) {
        size_t nc = g_prog.step_cap ? g_prog.step_cap * 2 : 8;
        g_prog.steps = (KProgStep *)realloc(g_prog.steps, nc * sizeof(KProgStep));
        g_prog.step_cap = nc;
    }
    g_prog.steps[g_prog.step_count].label = ls;
    g_prog.steps[g_prog.step_count].announce = announce != 0;
    g_prog.step_count++;
    kbuf_clear(&g_prog.detail);
    kbuf_clear(&g_prog.partial);
    g_prog.escape = 0;
    if (g_prog.mode == 1 && g_prog.step_count == 1) {
        g_prog.start_ms = k_prog_now_ms();
        g_prog.stop = 0;
#ifdef _WIN32
        g_prog.ticker = (HANDLE)_beginthreadex(NULL, 0, k_prog_tick_thread, NULL, 0, NULL);
        g_prog.ticker_active = g_prog.ticker != NULL;
#else
        g_prog.ticker_active = (pthread_create(&g_prog.ticker, NULL, k_prog_tick_thread, NULL) == 0);
#endif
    }
    k_mutex_unlock(&g_prog.mu);
}

void klang_sh_host_progress_step_end(void) {
    k_prog_init();
    k_mutex_lock(&g_prog.mu);
    if (g_prog.step_count > 0) {
        g_prog.step_count--;
        free(g_prog.steps[g_prog.step_count].label);
    }
    kbuf_clear(&g_prog.detail);
    kbuf_clear(&g_prog.partial);
    g_prog.escape = 0;
    if (g_prog.step_count > 0 || !g_prog.ticker_active) {
        k_mutex_unlock(&g_prog.mu);
        return;
    }
    g_prog.stop = 1;
    k_cond_signal_all(&g_prog.wake);
    k_mutex_unlock(&g_prog.mu);
#ifdef _WIN32
    WaitForSingleObject(g_prog.ticker, INFINITE);
    CloseHandle(g_prog.ticker);
#else
    pthread_join(g_prog.ticker, NULL);
#endif
    k_mutex_lock(&g_prog.mu);
    g_prog.ticker_active = 0;
    k_prog_erase();
    k_mutex_unlock(&g_prog.mu);
}

void klang_sh_host_progress_print(sl_u8 text) {
    k_prog_init();
    k_mutex_lock(&g_prog.mu);
    fflush(stdout);
    k_prog_erase();
    if (text.len > 0) k_prog_write((const char *)text.data, (size_t)text.len);
    if (text.len == 0 || text.data[text.len - 1] != '\n') k_prog_write("\n", 1);
    k_mutex_unlock(&g_prog.mu);
}

void klang_sh_host_progress_output(sl_u8 data) {
    k_prog_init();
    k_mutex_lock(&g_prog.mu);
    if (g_prog.mode != 1 || g_prog.step_count == 0) {
        k_mutex_unlock(&g_prog.mu);
        return;
    }
    for (int64_t i = 0; i < data.len; i++) {
        unsigned char c = data.data[i];
        if (g_prog.escape == 1) { g_prog.escape = (c == '[') ? 2 : 0; continue; }
        if (g_prog.escape == 2) { if (c >= 0x40 && c <= 0x7e) g_prog.escape = 0; continue; }
        if (c == 0x1b) {
            g_prog.escape = 1;
        } else if (c == '\n' || c == '\r') {
            size_t b = 0, e = g_prog.partial.len;
            while (b < e && g_prog.partial.data[b] == ' ') b++;
            while (e > b && g_prog.partial.data[e - 1] == ' ') e--;
            if (e > b) {
                kbuf_clear(&g_prog.detail);
                kbuf_append(&g_prog.detail, g_prog.partial.data + b, e - b);
            }
            kbuf_clear(&g_prog.partial);
        } else if (g_prog.partial.len < 1000) {
            if (c == '\t') kbuf_push(&g_prog.partial, ' ');
            else if (c >= 0x20 && c != 0x7f) kbuf_push(&g_prog.partial, (char)c);
        }
    }
    k_mutex_unlock(&g_prog.mu);
}

k_i64 klang_sh_host_progress_live(void) {
    k_prog_init();
    k_mutex_lock(&g_prog.mu);
    k_prog_decide();
    int live = g_prog.mode == 1;
    k_mutex_unlock(&g_prog.mu);
    return live ? 1 : 0;
}

void klang_sh_host_progress_plain(void) {
    k_prog_init();
    k_mutex_lock(&g_prog.mu);
    g_prog.mode = 0;
    k_mutex_unlock(&g_prog.mu);
}

/* Pure C11 FileLock / ExchangeDirectories / RenamePath / HostErr */
typedef struct KLockSlot {
    int64_t id;
    intptr_t handle;
    struct KLockSlot *next;
} KLockSlot;

static int g_lk_init = 0;
static k_mutex_t g_lk_mu;
static int64_t g_lk_next = 1;
static KLockSlot *g_lk_head = NULL;

static void k_err_set_cstr(const char *s) {
    kbuf_clear(&t_host_err);
    if (s) kbuf_append(&t_host_err, s, strlen(s));
}

k_i64 klang_sh_host_err_len(void) { return (k_i64)t_host_err.len; }
void klang_sh_host_err_copy(sl_u8 dst) {
    if (t_host_err.len > 0 && (size_t)dst.len >= t_host_err.len)
        memcpy(dst.data, t_host_err.data, t_host_err.len);
}

k_i64 klang_sh_host_lock_acquire(sl_u8 path, sl_u8 waiting, k_i64 mode) {
    kbuf_clear(&t_host_err);
    if (!g_lk_init) { k_mutex_init(&g_lk_mu); g_lk_init = 1; }
    int pushed_step = waiting.len > 0;
    if (pushed_step) klang_sh_host_progress_step_begin(waiting, 0);
    char *p = k_dup_slice(path.data, path.len);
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
            if (mode == 2 && err == ERROR_LOCK_VIOLATION) {
                free(p);
                if (pushed_step) klang_sh_host_progress_step_end();
                return 0;
            }
        }
    }
    if (handle == -1) {
        char msg[1024];
        snprintf(msg, sizeof msg, "cannot lock %s (Windows error %u)", p, (unsigned)err);
        k_err_set_cstr(msg);
        free(p);
        if (pushed_step) klang_sh_host_progress_step_end();
        return -1;
    }
#else
    int fd = open(p, O_CREAT | O_RDWR | O_CLOEXEC, 0666);
    if (fd >= 0) {
        int flags = (mode == 1) ? LOCK_SH : LOCK_EX;
        if (mode == 2) flags |= LOCK_NB;
        int rc;
        do { rc = flock(fd, flags); } while (rc < 0 && errno == EINTR);
        if (rc == 0) {
            handle = (intptr_t)fd;
        } else {
            int err = errno;
            close(fd);
            if (mode == 2 && (err == EAGAIN || err == EWOULDBLOCK)) {
                free(p);
                if (pushed_step) klang_sh_host_progress_step_end();
                return 0;
            }
            errno = err;
        }
    }
    if (handle == -1) {
        char msg[1024];
        snprintf(msg, sizeof msg, "cannot lock %s: %s", p, strerror(errno));
        k_err_set_cstr(msg);
        free(p);
        if (pushed_step) klang_sh_host_progress_step_end();
        return -1;
    }
#endif
    free(p);
    if (pushed_step) klang_sh_host_progress_step_end();
    KLockSlot *slot = (KLockSlot *)malloc(sizeof *slot);
    k_mutex_lock(&g_lk_mu);
    slot->id = g_lk_next++;
    slot->handle = handle;
    slot->next = g_lk_head;
    g_lk_head = slot;
    k_mutex_unlock(&g_lk_mu);
    return (k_i64)slot->id;
}

static void k_lock_release_impl(k_i64 handle_id, int close_os) {
    if (handle_id <= 0 || !g_lk_init) return;
    intptr_t h = -1;
    k_mutex_lock(&g_lk_mu);
    KLockSlot **pp = &g_lk_head;
    while (*pp) {
        KLockSlot *cur = *pp;
        if (cur->id == (int64_t)handle_id) {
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

void klang_sh_host_lock_release(k_i64 handle) { k_lock_release_impl(handle, 1); }
void klang_sh_host_lock_keep(k_i64 handle) { k_lock_release_impl(handle, 0); }

k_i64 klang_sh_host_exchange_dirs(sl_u8 a, sl_u8 b) {
    kbuf_clear(&t_host_err);
    char *sa = k_dup_slice(a.data, a.len);
    char *sb = k_dup_slice(b.data, b.len);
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
    return (k_i64)rc;
}

k_i64 klang_sh_host_rename(sl_u8 a, sl_u8 b) {
    kbuf_clear(&t_host_err);
    char *sa = k_dup_slice(a.data, a.len);
    char *sb = k_dup_slice(b.data, b.len);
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
    free(sa);
    free(sb);
    return ok ? 1 : 0;
#else
    int ok = rename(sa, sb) == 0;
    if (!ok) k_err_set_cstr(strerror(errno));
    free(sa);
    free(sb);
    return ok ? 1 : 0;
#endif
}

#endif /* K_PURE_C_HOST */
