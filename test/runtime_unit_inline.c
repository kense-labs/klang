/* Release-mode (no K_DEBUG, no K_RUNTIME_OBJECT) unit tests for per-program
   inline helpers in src/runtime/runtime.h and src/runtime/runtime_ext.h. */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define K_SEPARATE_RUNTIME 1
#define K_NEED_THREADS 1
#define K_STACK_RESERVE (64u << 20)
#define K_STACK_GAP (64u << 10)
#include "../src/runtime/runtime.h"

#pragma pack(push, 1)
typedef struct { uint8_t *base; int64_t len; } k_rhdr;
typedef struct { k_rhdr *hdr; k_stack *stk; } k_rref;
typedef struct { uint8_t *data; int64_t len; } sl_u8;
typedef struct {
    uint8_t members[256];
    uint8_t kind, invert, bytes[3], lo[16], hi[16];
} k_test_byteset;
#pragma pack(pop)

#include "../src/runtime/runtime_ext.h"

static void chk(int ok, const char *what) {
    if (!ok) { fprintf(stderr, "runtime_unit_inline failed: %s\n", what); exit(2); }
}

static sl_u8 sl_of(const char *s) {
    sl_u8 r = { (uint8_t *)s, (int64_t)strlen(s) };
    return r;
}

typedef struct {
    k_rhdr hdr;
    k_stack stk;
    uint8_t buf[512];
} InlineBuf;

static k_rref ib_reset(InlineBuf *t) {
    t->hdr.base = t->buf;
    t->hdr.len = 0;
    t->stk.top = t->buf;
    k_rref r = { &t->hdr, &t->stk };
    return r;
}

static void inline_worker(uint8_t *arg) {
    int *p = NULL;
    memcpy(&p, arg, sizeof p);
    if (p) *p = 123;
}

void run_runtime_inline_tests(void) {
    chk(k_is_le() == 1, "little endian");
    chk(k_bytemask(0) == 0 && k_bytemask(3) == 0xFFFFFFULL && k_bytemask(8) == UINT64_MAX, "bytemask");

    uint8_t buf[300], dst[300];
    for (int i = 0; i < 300; ++i) buf[i] = (uint8_t)i;
    size_t cpy_lens[] = { 0, 1, 2, 3, 4, 7, 8, 12, 16, 64, 256, 300 };
    for (size_t i = 0; i < sizeof(cpy_lens) / sizeof(cpy_lens[0]); ++i) {
        memset(dst, 0xCC, sizeof dst);
        k_memcpy(dst, buf, cpy_lens[i]);
        chk(memcmp(dst, buf, cpy_lens[i]) == 0, "k_memcpy sizes");
    }
    k_memmove(buf + 4, buf, 16);
    chk(buf[4] == 0 && buf[19] == 15, "memmove overlap");
    k_memmove(buf, buf, 0);

    uint8_t a300[300], b300[300];
    memset(a300, 0x5A, sizeof a300);
    memset(b300, 0x5A, sizeof b300);
    chk(k_memeq(a300, b300, 0) == 1 && k_memeq(a300, b300, 3) == 1, "memeq <4");
    chk(k_memeq(a300, b300, 6) == 1 && k_memeq(a300, b300, 12) == 1, "memeq 4..16");
    chk(k_memeq(a300, b300, 64) == 1 && k_memeq(a300, b300, 300) == 1, "memeq long/256+");
    b300[20] = 0x5B;
    chk(k_memeq(a300, b300, 64) == 0, "memeq long mid mismatch");
    b300[20] = 0x5A;
    b300[63] = 0x5B;
    chk(k_memeq(a300, b300, 64) == 0, "memeq long tail mismatch");
    b300[3] = 0x5B;
    chk(k_memeq(a300, b300, 7) == 0, "memeq short neq");

    /* Unsigned reciprocal division: 64-bit and 32-bit including d==0 (K_DIVU_NONE),
       powers of 2, odd, K_DIVU_ADD cases (e.g., 7, 14, 15, 29, 0x80000001). */
    uint8_t more0 = 0;
    chk(k_divu_gen(0, &more0) == 0 && more0 == K_DIVU_NONE, "divu_gen 0");
    chk(k_divu32_gen(0, &more0) == 0 && more0 == K_DIVU_NONE, "divu32_gen 0");
    uint64_t d64s[] = { 1, 2, 3, 4, 5, 7, 10, 12, 14, 15, 29, 100, 65537, (1ULL << 32) + 1, (1ULL << 63) + 1, UINT64_MAX };
    uint64_t x64s[] = { 0, 1, 7, 100, 123456789ULL, (1ULL << 63), UINT64_MAX - 1, UINT64_MAX };
    for (size_t i = 0; i < sizeof(d64s) / sizeof(d64s[0]); ++i) {
        uint8_t more = 0;
        uint64_t magic = k_divu_gen(d64s[i], &more);
        for (size_t j = 0; j < sizeof(x64s) / sizeof(x64s[0]); ++j) {
            chk(k_divu_q(x64s[j], magic, more) == x64s[j] / d64s[i], "divu_q");
        }
    }
    uint32_t d32s[] = { 1, 2, 3, 4, 5, 7, 10, 14, 15, 29, 100, 65537, 0x80000001u, UINT32_MAX };
    uint32_t x32s[] = { 0, 1, 7, 100, 123456789u, 0x80000000u, UINT32_MAX - 1, UINT32_MAX };
    for (size_t i = 0; i < sizeof(d32s) / sizeof(d32s[0]); ++i) {
        uint8_t more = 0;
        uint32_t magic = k_divu32_gen(d32s[i], &more);
        for (size_t j = 0; j < sizeof(x32s) / sizeof(x32s[0]); ++j) {
            chk(k_divu32_q(x32s[j], magic, more) == x32s[j] / d32s[i], "divu32_q");
        }
    }
    uint64_t rem = 0;
    chk(k_div128_u64(1, 3, &rem) == 0x5555555555555555ULL && rem == 1, "div128");
    chk(k_mulhi_u64(UINT64_MAX, UINT64_MAX) == UINT64_MAX - 1, "mulhi");

    /* f2iwrap / f2iwrap_slow */
    chk(k_f2iwrap(42.9) == 42 && k_f2iwrap(-42.9) == -42, "f2iwrap normal");
    chk(k_f2iwrap(NAN) == 0 && k_f2iwrap(INFINITY) == 0 && k_f2iwrap(-INFINITY) == 0, "f2iwrap nonfinite");
    chk(k_f2iwrap(ldexp(1.0, 120)) == 0 && k_f2iwrap(-ldexp(1.0, 64) - 4096.0) == -4096, "f2iwrap huge");
    chk(k_f2iwrap(ldexp(1.0, 63)) == INT64_MIN, "f2iwrap 2^63");

    /* Release fast-path ULEB & ZigZag (1..10 byte values, plus K_ULEB_SIZE/READ slow & page-end) */
    uint8_t ub[16];
    uint64_t uv[] = { 0, 1, 127, 128, 16383, 16384, (1ULL << 21) + 5, (1ULL << 35) + 3, (1ULL << 63) + 1, UINT64_MAX };
    for (size_t i = 0; i < sizeof(uv) / sizeof(uv[0]); ++i) {
        int64_t n = k_uleb_write(ub, uv[i]);
        chk(n >= 1 && n <= 10, "fast uleb_write");
        chk(K_ULEB_SIZE(ub) == n, "K_ULEB_SIZE");
        chk((uint64_t)K_ULEB_READ(ub) == uv[i], "K_ULEB_READ");
        uint64_t out = 0;
        chk(k_uleb_check(ub, ub + n, &out) == n && out == uv[i], "fast uleb_check");
    }
    int64_t zv[] = { 0, 1, -1, 63, -64, 1000, -1000, 100000, -100000, INT64_MAX, INT64_MIN };
    for (size_t i = 0; i < sizeof(zv) / sizeof(zv[0]); ++i) {
        int64_t n = k_zig_write(ub, zv[i]);
        int64_t out = 0;
        chk(k_zig_read(ub) == zv[i] && k_zig_check(ub, ub + n, &out) == n && out == zv[i], "fast zig");
    }
    /* Page-boundary fallback in k_zig_read (address ending in 0xfff) */
    uint8_t *page = (uint8_t *)calloc(2, 4096);
    chk(page != NULL, "calloc 2 pages");
    uint8_t *at_fff = (uint8_t *)(((uintptr_t)page + 4095u) & ~(uintptr_t)4095u) - 1;
    if (at_fff < page) at_fff += 4096;
    at_fff[0] = 0x04; /* zigzag(2) = 4, 1-byte at 0xfff */
    chk(k_zig_read(at_fff) == 2, "zig page boundary 1-byte");
    at_fff[0] = 0x80; at_fff[1] = 0x02; /* 2-byte at 0xfff */
    chk(k_zig_read(at_fff) == 128, "zig page boundary 2-byte");
    at_fff[0] = 0x80; at_fff[1] = 0x80; at_fff[2] = 0x02; /* 3-byte at 0xfff */
    chk(k_zig_read(at_fff) == 16384, "zig page boundary 3-byte");
    free(page);

    /* runtime_ext.h */
    InlineBuf tb;
    k_rref b = ib_reset(&tb);
    const char *hello = "hello-ffi";
    chk(k_ffi_cstr((uint64_t)(uintptr_t)hello, b) == 1 && tb.hdr.len == 9 && memcmp(tb.buf, hello, 9) == 0, "ffi_cstr");
    chk(k_ffi_cstr(0, b) == 0, "ffi_cstr null");
    b = ib_reset(&tb);
    chk(k_ffi_bytes((uint64_t)(uintptr_t)hello, 5, b) == 1 && tb.hdr.len == 5 && memcmp(tb.buf, "hello", 5) == 0, "ffi_bytes");
    chk(k_ffi_bytes(0, 5, b) == 0, "ffi_bytes null");
    chk(k_ffi_bytes((uint64_t)(uintptr_t)hello, -1, b) == 0 && tb.hdr.len == 5, "ffi_bytes neg");

    {
        uint8_t raw[16] = { 1, 2, 3, 4 };
        sl_u8 s = { raw, 4 };
        chk(k_ffi_slice_ptr(s) == (uint64_t)(uintptr_t)raw, "ffi_slice_ptr");
        uint64_t p = k_ffi_alloc(16);
        chk(p != 0, "ffi_alloc");
        p = k_ffi_realloc(p, 32);
        chk(p != 0, "ffi_realloc grow");
        chk(k_ffi_write_bytes(p, s) == 1, "ffi_write_bytes");
        chk(k_ffi_write_bytes(0, s) == 0, "ffi_write_bytes null");
        k_ffi_store_u8(p, 0x5A); chk(k_ffi_load_u8(p) == 0x5A, "ffi u8");
        k_ffi_store_i32(p, -42); chk(k_ffi_load_i32(p) == -42, "ffi i32");
        k_ffi_store_u32(p, 0x12345678u); chk(k_ffi_load_u32(p) == 0x12345678u, "ffi u32");
        k_ffi_store_i64(p, -999999999LL); chk(k_ffi_load_i64(p) == -999999999LL, "ffi i64");
        k_ffi_store_u64(p, 0xCAFEBABE12345678ULL); chk(k_ffi_load_u64(p) == 0xCAFEBABE12345678ULL, "ffi u64");
        k_ffi_store_f32(p, 1.5f); chk(k_ffi_load_f32(p) == 1.5f, "ffi f32");
        k_ffi_store_f64(p, 2.25); chk(k_ffi_load_f64(p) == 2.25, "ffi f64");
        uint64_t p2 = k_ffi_alloc(16);
        k_ffi_memcpy(p2, p, 8);
        chk(k_ffi_load_f64(p2) == 2.25, "ffi_memcpy");
        chk(k_ffi_realloc(p2, 0) == 0, "ffi_realloc free");
        k_ffi_free(p);
        chk(k_ct_select_u64(1, 11, 22) == 11 && k_ct_select_u64(0, 11, 22) == 22, "ct_select");
        k_secure_zero(s);
        chk(raw[0] == 0 && raw[3] == 0, "secure_zero");
    }

    for (int64_t n = 0; n <= 32; ++n) {
        uint8_t *input = (uint8_t *)malloc((size_t)n + 1);
        chk(input != NULL, "allocate builder input");
        for (int64_t i = 1; i <= n; ++i) input[i] = (uint8_t)i;
        b = ib_reset(&tb);
        memset(tb.buf, 0xff, sizeof tb.buf);
        uint8_t first = 0;
        k_bld_append(b, &first, 1);
        k_bld_append(b, n ? input + 1 : NULL, n);
        chk(tb.hdr.len == n + 1 && tb.stk.top == tb.buf + n + 1 &&
            tb.buf[0] == 0 && (n == 0 || memcmp(tb.buf + 1, input + 1, (size_t)n) == 0) &&
            tb.buf[n + 1] == 0xff, "builder appends exactly the requested bytes");
        free(input);
    }

    chk(k_mul_add_separate(2.0, 3.0, 4.0) == 10.0, "mul_add_separate");
    chk(k_mul_addf_separate(2.0f, 3.0f, 4.0f) == 10.0f, "mul_addf_separate");
    chk(k_mul_add(2.0, 3.0, 4.0) == 10.0, "mul_add macro");
    chk(k_mul_addf(2.0f, 3.0f, 4.0f) == 10.0f, "mul_addf macro");
    chk((k_mul_add)(2.0, 3.0, 4.0) == 10.0, "mul_add fn");
    chk((k_mul_addf)(2.0f, 3.0f, 4.0f) == 10.0f, "mul_addf fn");

    chk(k_popcount(0) == 0 && k_popcount(0xF0F0ULL) == 8 && k_popcount(UINT64_MAX) == 64, "popcount");
    chk(k_clz(0) == 64 && k_clz(1) == 63 && k_clz(1ULL << 63) == 0, "clz");
    chk(k_ctz(0) == 64 && k_ctz(1) == 0 && k_ctz(1ULL << 40) == 40, "ctz");
    chk(k_rotl32(0x12345678u, 8) == 0x34567812u && k_rotl32(0x12345678u, 0) == 0x12345678u, "rotl32");
    chk(k_rotr32(0x12345678u, 8) == 0x78123456u && k_rotr32(0x12345678u, 0) == 0x12345678u, "rotr32");
    chk(k_rotl64(0x0123456789ABCDEFULL, 8) == 0x23456789ABCDEF01ULL && k_rotl64(7, 0) == 7, "rotl64");
    chk(k_rotr64(0x0123456789ABCDEFULL, 8) == 0xEF0123456789ABCDULL && k_rotr64(7, 0) == 7, "rotr64");
    chk(k_byte_swap16(0x1234u) == 0x3412u, "bswap16");
    chk(k_byte_swap32(0x12345678u) == 0x78563412u, "bswap32");
    chk(k_byte_swap64(0x0123456789ABCDEFULL) == 0xEFCDAB8967452301ULL, "bswap64");
    chk(k_f32_from_bits(k_f32_to_bits(3.5f)) == 3.5f, "f32 bits");
    chk(k_f64_from_bits(k_f64_to_bits(3.5)) == 3.5, "f64 bits");

    chk(fabs(k_sqrt(9.0) - 3.0) < 1e-9 && fabsf(k_sqrtf(9.0f) - 3.0f) < 1e-6f, "sqrt");
    chk(fabs(k_sin(0.0)) < 1e-9 && fabsf(k_sinf(0.0f)) < 1e-6f, "sin");
    chk(fabs(k_cos(0.0) - 1.0) < 1e-9 && fabsf(k_cosf(0.0f) - 1.0f) < 1e-6f, "cos");
    chk(fabs(k_tan(0.0)) < 1e-9 && fabsf(k_tanf(0.0f)) < 1e-6f, "tan");
    chk(fabs(k_asin(0.0)) < 1e-9 && fabsf(k_asinf(0.0f)) < 1e-6f, "asin");
    chk(fabs(k_acos(1.0)) < 1e-9 && fabsf(k_acosf(1.0f)) < 1e-6f, "acos");
    chk(fabs(k_atan(0.0)) < 1e-9 && fabsf(k_atanf(0.0f)) < 1e-6f, "atan");
    chk(fabs(k_atan2(0.0, 1.0)) < 1e-9 && fabsf(k_atan2f(0.0f, 1.0f)) < 1e-6f, "atan2");
    chk(fabs(k_sinh(0.0)) < 1e-9 && fabsf(k_sinhf(0.0f)) < 1e-6f, "sinh");
    chk(fabs(k_cosh(0.0) - 1.0) < 1e-9 && fabsf(k_coshf(0.0f) - 1.0f) < 1e-6f, "cosh");
    chk(fabs(k_tanh(0.0)) < 1e-9 && fabsf(k_tanhf(0.0f)) < 1e-6f, "tanh");
    chk(fabs(k_exp(0.0) - 1.0) < 1e-9 && fabsf(k_expf(0.0f) - 1.0f) < 1e-6f, "exp");
    chk(fabs(k_exp2(3.0) - 8.0) < 1e-9 && fabsf(k_exp2f(3.0f) - 8.0f) < 1e-6f, "exp2");
    chk(fabs(k_expm1(0.0)) < 1e-9 && fabsf(k_expm1f(0.0f)) < 1e-6f, "expm1");
    chk(fabs(k_log(1.0)) < 1e-9 && fabsf(k_logf(1.0f)) < 1e-6f, "log");
    chk(fabs(k_log2(8.0) - 3.0) < 1e-9 && fabsf(k_log2f(8.0f) - 3.0f) < 1e-6f, "log2");
    chk(fabs(k_log10(100.0) - 2.0) < 1e-9 && fabsf(k_log10f(100.0f) - 2.0f) < 1e-6f, "log10");
    chk(fabs(k_log1p(0.0)) < 1e-9 && fabsf(k_log1pf(0.0f)) < 1e-6f, "log1p");
    chk(fabs(k_pow(2.0, 3.0) - 8.0) < 1e-9 && fabsf(k_powf(2.0f, 3.0f) - 8.0f) < 1e-6f, "pow");
    chk(fabs(k_hypot(3.0, 4.0) - 5.0) < 1e-9 && fabsf(k_hypotf(3.0f, 4.0f) - 5.0f) < 1e-6f, "hypot");
    chk(fabs(k_cbrt(27.0) - 3.0) < 1e-9 && fabsf(k_cbrtf(27.0f) - 3.0f) < 1e-6f, "cbrt");

    k_test_byteset bset_tab, bset_w, bset_o;
    memset(&bset_tab, 0, sizeof bset_tab);
    memset(&bset_w, 0, sizeof bset_w);
    memset(&bset_o, 0, sizeof bset_o);
    bset_tab.members[(uint8_t)'\t'] = 1; bset_tab.kind = 1; bset_tab.bytes[0] = (uint8_t)'\t';
    bset_w.members[(uint8_t)'w'] = 1; bset_w.kind = 1; bset_w.bytes[0] = (uint8_t)'w';
    bset_o.members[(uint8_t)'o'] = 1; bset_o.kind = 1; bset_o.bytes[0] = (uint8_t)'o';
    chk(k_find_any(sl_of("hello\tworld\n"), &bset_tab) == 5, "find_any");
    chk(k_find_pair(sl_of("hello\tworld\n"), &bset_w, 1, &bset_o) == 6, "find_pair");

    /* Per-program runtime lifecycle helpers (k_rt_init, k_stack_block, k_thread_spawn, k_rt_stats) */
    char *fake_argv[] = { (char *)"rtunit", NULL };
    k_rt_init(1, fake_argv, 1, 2, 1);
    int out_val = 0;
    int *out_ptr = &out_val;
    int64_t tid = k_thread_spawn(inline_worker, &out_ptr, sizeof out_ptr, 1);
    chk(tid >= 0, "k_thread_spawn");
    uint8_t *msg = NULL;
    int64_t mlen = 0;
    chk(k_thread_wait(tid, &msg, &mlen, "t.k", 1) == 1 && out_val == 123, "k_thread_spawn wait");
    k_rt_stats();
    k_rt_stop();
    k_thread_release();
}
