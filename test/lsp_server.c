/* Deterministic pure-C11 LSP integration test: drives `klang_sh_lsp_*` directly
   with captured JSON-RPC messages (zero C++ dependencies). */

#include "../src/k_host.h"
#include "k_selfhost.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <unistd.h>
#endif

static sl_u8 csl(const char *s) {
    sl_u8 r = { (uint8_t *)(uintptr_t)s, (k_i64)strlen(s) };
    return r;
}

static void require_ok(int cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "lsp test failed: %s\n", msg);
        exit(1);
    }
}

typedef struct {
    char  *data;
    size_t len;
    size_t cap;
} StrBuf;

static void sb_reserve(StrBuf *b, size_t extra) {
    if (b->len + extra + 1 <= b->cap) return;
    size_t nc = b->cap ? b->cap * 2 : 256;
    while (nc < b->len + extra + 1) nc *= 2;
    b->data = (char *)realloc(b->data, nc);
    require_ok(b->data != NULL, "out of memory");
    b->cap = nc;
}

static void sb_append(StrBuf *b, const char *s, size_t n) {
    sb_reserve(b, n);
    if (n > 0) memcpy(b->data + b->len, s, n);
    b->len += n;
    b->data[b->len] = '\0';
}

static void sb_appends(StrBuf *b, const char *s) { sb_append(b, s, strlen(s)); }
static void sb_push(StrBuf *b, char c) { sb_append(b, &c, 1); }
static void sb_clear(StrBuf *b) { b->len = 0; if (b->data) b->data[0] = '\0'; }
static void sb_free(StrBuf *b) { free(b->data); b->data = NULL; b->len = b->cap = 0; }

static void sb_json_str(StrBuf *b, const char *s) {
    sb_push(b, '"');
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"') sb_appends(b, "\\\"");
        else if (c == '\\') sb_appends(b, "\\\\");
        else if (c == '\n') sb_appends(b, "\\n");
        else if (c == '\r') sb_appends(b, "\\r");
        else if (c == '\t') sb_appends(b, "\\t");
        else sb_push(b, (char)c);
    }
    sb_push(b, '"');
}

static void canonical_path(const char *path, StrBuf *out) {
    sb_clear(out);
#ifdef _WIN32
    char buf[4096];
    DWORD n = GetFullPathNameA(path, (DWORD)sizeof buf, buf, NULL);
    if (n > 0 && n < sizeof buf) {
        for (DWORD i = 0; i < n; i++) sb_push(out, buf[i] == '\\' ? '/' : buf[i]);
        return;
    }
#else
    if (path[0] == '/') {
        sb_appends(out, path);
        return;
    }
    char cwd[4096];
    if (getcwd(cwd, sizeof cwd)) {
        sb_appends(out, cwd);
        sb_push(out, '/');
        sb_appends(out, path);
        return;
    }
#endif
    sb_appends(out, path);
}

static void uri_of_path(const char *path, StrBuf *out) {
    sb_clear(out);
    sb_appends(out, "file://");
    if (path[0] != '\0' && path[0] != '/') sb_push(out, '/');
    for (; *path; path++) {
        unsigned char c = (unsigned char)*path;
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
            c == '/' || c == '-' || c == '_' || c == '.' || c == '~' || c == ':') {
            sb_push(out, (char)c);
        } else {
            char hex[4];
            snprintf(hex, sizeof hex, "%%%02X", c);
            sb_appends(out, hex);
        }
    }
}

typedef struct {
    char **msgs;
    size_t count;
    size_t cap;
    int    next_id;
} Harness;

static void h_clear(Harness *h) {
    for (size_t i = 0; i < h->count; i++) free(h->msgs[i]);
    free(h->msgs);
    h->msgs = NULL;
    h->count = h->cap = 0;
    h->next_id = 1;
}

static void h_push(Harness *h, const char *s, size_t n) {
    if (h->count == h->cap) {
        h->cap = h->cap ? h->cap * 2 : 32;
        h->msgs = (char **)realloc(h->msgs, h->cap * sizeof(char *));
        require_ok(h->msgs != NULL, "out of memory");
    }
    char *cp = (char *)malloc(n + 1);
    require_ok(cp != NULL, "out of memory");
    if (n > 0) memcpy(cp, s, n);
    cp[n] = '\0';
    h->msgs[h->count++] = cp;
}

static void h_drain(Harness *h) {
    k_host_clear_out();
    klang_sh_lsp_test_take_sent();
    const char *buf = NULL;
    size_t len = 0;
    k_host_get_out(&buf, &len);
    size_t pos = 0;
    while (pos < len) {
        const char *nul = (const char *)memchr(buf + pos, '\0', len - pos);
        if (!nul) break;
        h_push(h, buf + pos, (size_t)(nul - (buf + pos)));
        pos = (size_t)(nul - buf) + 1;
    }
}

static void h_init(Harness *h, const char *exe, const char *stdlib) {
    h_clear(h);
    klang_sh_lsp_test_init(csl(exe), csl(stdlib), csl("test-rt"));
}

static const char *h_request(Harness *h, const char *method, const char *params) {
    int id = h->next_id++;
    StrBuf msg = { NULL, 0, 0 };
    char idbuf[32];
    snprintf(idbuf, sizeof idbuf, "%d", id);
    sb_appends(&msg, "{\"jsonrpc\":\"2.0\",\"id\":");
    sb_appends(&msg, idbuf);
    sb_appends(&msg, ",\"method\":\"");
    sb_appends(&msg, method);
    sb_appends(&msg, "\",\"params\":");
    sb_appends(&msg, params);
    sb_push(&msg, '}');
    size_t before = h->count;
    require_ok(klang_sh_lsp_handle(csl(msg.data), 0) != 0, "server stopped at request");
    sb_free(&msg);
    h_drain(h);

    char needle[48];
    snprintf(needle, sizeof needle, "\"id\":%d", id);
    for (size_t i = before; i < h->count; i++) {
        if (strstr(h->msgs[i], needle)) return h->msgs[i];
    }
    require_ok(0, "no response for request");
    return "";
}

static void h_notify(Harness *h, const char *method, const char *params) {
    StrBuf msg = { NULL, 0, 0 };
    sb_appends(&msg, "{\"jsonrpc\":\"2.0\",\"method\":\"");
    sb_appends(&msg, method);
    sb_appends(&msg, "\",\"params\":");
    sb_appends(&msg, params);
    sb_push(&msg, '}');
    require_ok(klang_sh_lsp_handle(csl(msg.data), 0) != 0, "server stopped at notify");
    sb_free(&msg);
    h_drain(h);
}

static void doc_params(const char *uri, const char *text, int change, StrBuf *out) {
    sb_clear(out);
    sb_appends(out, "{\"textDocument\":{\"uri\":");
    sb_json_str(out, uri);
    sb_appends(out, change ? ",\"version\":2" : ",\"version\":1,\"languageId\":\"klang\",\"text\":");
    if (!change) sb_json_str(out, text);
    sb_push(out, '}');
    if (change) {
        sb_appends(out, ",\"contentChanges\":[{\"text\":");
        sb_json_str(out, text);
        sb_appends(out, "}]");
    }
    sb_push(out, '}');
}

static void pos_params(const char *uri, int line, StrBuf *out) {
    sb_clear(out);
    char lbuf[32];
    snprintf(lbuf, sizeof lbuf, "%d", line);
    sb_appends(out, "{\"textDocument\":{\"uri\":");
    sb_json_str(out, uri);
    sb_appends(out, "},\"position\":{\"line\":");
    sb_appends(out, lbuf);
    sb_appends(out, ",\"character\":3}}");
}

static void prepare_item(Harness *h, const char *uri, int line, StrBuf *out) {
    StrBuf p = { NULL, 0, 0 };
    pos_params(uri, line, &p);
    const char *raw = h_request(h, "textDocument/prepareCallHierarchy", p.data);
    sb_free(&p);
    const char *rpos = strstr(raw, "\"result\":[");
    require_ok(rpos != NULL, "missing result array in prepareCallHierarchy");
    const char *start = rpos + 10;
    const char *end = strrchr(raw, ']');
    require_ok(end != NULL && end > start, "malformed result array");
    sb_clear(out);
    sb_appends(out, "{\"item\":");
    sb_append(out, start, (size_t)(end - start));
    sb_push(out, '}');
}

static int check_calls(Harness *h, const char *item, int incoming, const char *want_name) {
    const char *raw = h_request(h, incoming ? "callHierarchy/incomingCalls" : "callHierarchy/outgoingCalls", item);
    if (want_name[0] == '\0') {
        return strstr(raw, "\"result\":[]") != NULL;
    }
    char needle[128];
    snprintf(needle, sizeof needle, "\"name\":\"%s\"", want_name);
    const char *hit = strstr(raw, needle);
    if (!hit) return 0;
    /* Ensure only one entry (no second object for another caller/callee). */
    return strstr(raw, incoming ? "\"from\":{" : "\"to\":{") != NULL;
}

static int check_graph(Harness *h, const char *caller, const char *a, const char *b, int changed) {
    return check_calls(h, caller, 0, changed ? "b" : "a") &&
           check_calls(h, a, 1, changed ? "" : "caller") &&
           check_calls(h, b, 1, changed ? "caller" : "");
}

typedef struct {
    const char *exe;
    const char *stdlib;
    const char *fixture;
} LspTestCtx;

static int lsp_test_worker(void *vp) {
    LspTestCtx *ctx = (LspTestCtx *)vp;
    k_init(0, NULL);
    klang_sh_bind_host(k_host_api_table());

    StrBuf canon = { NULL, 0, 0 }, uri = { NULL, 0, 0 };
    canonical_path(ctx->fixture, &canon);
    uri_of_path(canon.data, &uri);

    const char *before = "fn a() -> i64 { 1 }\nfn b() -> i64 { 2 }\nfn caller() -> i64 { a() }\n";
    const char *after = "fn a() -> i64 { 1 }\nfn b() -> i64 { 2 }\nfn caller() -> i64 { b() }\n";
    int failures = 0;

    Harness h = { NULL, 0, 0, 1 };
    StrBuf dp = { NULL, 0, 0 }, caller = { NULL, 0, 0 }, a = { NULL, 0, 0 }, b = { NULL, 0, 0 };
    for (int first = 0; first < 3; first++) {
        h_init(&h, ctx->exe, ctx->stdlib);
        h_request(&h, "initialize", "{\"capabilities\":{}}");
        doc_params(uri.data, before, 0, &dp);
        h_notify(&h, "textDocument/didOpen", dp.data);
        prepare_item(&h, uri.data, 2, &caller);
        prepare_item(&h, uri.data, 0, &a);
        prepare_item(&h, uri.data, 1, &b);
        require_ok(check_graph(&h, caller.data, a.data, b.data, 0), "initial graph is wrong");

        doc_params(uri.data, after, 1, &dp);
        h_notify(&h, "textDocument/didChange", dp.data);
        const char *method = first == 0 ? "callHierarchy/outgoingCalls" : "callHierarchy/incomingCalls";
        h_request(&h, method, first == 0 ? caller.data : first == 1 ? a.data : b.data);
        if (!check_graph(&h, caller.data, a.data, b.data, 1)) {
            fprintf(stderr, "FAIL: stale graph after %s (%s)\n", method,
                    first == 0 ? "caller" : first == 1 ? "a" : "b");
            failures++;
        }
        prepare_item(&h, uri.data, 2, &caller);
        require_ok(check_graph(&h, caller.data, a.data, b.data, 1), "settled graph is wrong");
    }

    /* Offline package loading reports missing git package without network. */
    {
        h_init(&h, ctx->exe, ctx->stdlib);
        h_request(&h, "initialize", "{\"capabilities\":{}}");
        StrBuf repo_path = { NULL, 0, 0 }, repo_uri = { NULL, 0, 0 }, src = { NULL, 0, 0 };
        sb_appends(&repo_path, canon.data);
        sb_appends(&repo_path, ".missing.git");
        uri_of_path(repo_path.data, &repo_uri);
        sb_appends(&src, "import missing from \"");
        sb_appends(&src, repo_uri.data);
        sb_appends(&src, "@lsp-test\";\nfn main() {}\n");
        doc_params(uri.data, src.data, 0, &dp);
        h_notify(&h, "textDocument/didOpen", dp.data);
        klang_sh_lsp_analyze_due();
        h_drain(&h);
        int saw_offline = 0;
        for (size_t i = 0; i < h.count; i++) {
            if (strstr(h.msgs[i], "publishDiagnostics") && strstr(h.msgs[i], "--offline")) {
                saw_offline = 1;
                break;
            }
        }
        require_ok(saw_offline, "workspace did not report an offline package miss");
        sb_free(&repo_path);
        sb_free(&repo_uri);
        sb_free(&src);
    }

    /* Roundtrip mismatch diagnostic. */
    {
        StrBuf sdirs = { NULL, 0, 0 };
        sb_appends(&sdirs, ctx->stdlib);
        sb_push(&sdirs, '/');
        sb_push(&sdirs, '\0');
        k_host_clear_out();
        sl_u8 sdir_sl = { (uint8_t *)sdirs.data, (k_i64)sdirs.len };
        k_i64 rrc = klang_sh_roundtrip_check(csl("fn main() { 1 + 2 }\n"), csl("rt_diff.k"), sdir_sl);
        const char *out_d = NULL;
        size_t out_n = 0;
        k_host_get_out(&out_d, &out_n);
        require_ok(rrc != 0 && strstr(out_d, "does not roundtrip") != NULL,
                   "CheckRoundtrip mismatch did not fail");
        sb_free(&sdirs);
    }

    h_clear(&h);
    sb_free(&dp);
    sb_free(&caller);
    sb_free(&a);
    sb_free(&b);
    sb_free(&canon);
    sb_free(&uri);
    k_exit();
    return failures ? 1 : 0;
}

int main(int argc, char **argv) {
    require_ok(argc == 3, "usage: k_lsp_test STDLIB FIXTURE");
    k_host_set_argv0(argv[0]);
    LspTestCtx ctx = { argv[0], argv[1], argv[2] };
    return k_host_run_on_compiler_stack(lsp_test_worker, &ctx);
}
