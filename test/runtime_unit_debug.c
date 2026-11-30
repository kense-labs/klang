/* Debug-mode (K_DEBUG=1) unit tests for src/runtime/runtime.h checked math & casts. */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <sys/wait.h>
#include <unistd.h>
#endif

#define K_DEBUG 1
#define K_SEPARATE_RUNTIME 1
#define K_NEED_THREADS 1
#define K_STACK_RESERVE (64u << 20)
#define K_STACK_GAP (64u << 10)
#include "../src/runtime/runtime.h"

static void chk(int ok, const char *what) {
    if (!ok) { fprintf(stderr, "runtime_unit_debug failed: %s\n", what); exit(2); }
}

#ifndef _WIN32
static void expect_abort_fn(void (*fn)(void), const char *what) {
    fflush(NULL);
    pid_t pid = fork();
    chk(pid >= 0, "fork");
    if (pid == 0) {
        freopen("/dev/null", "wb", stderr);
        fn();
        _exit(0);
    }
    int st = 0;
    chk(waitpid(pid, &st, 0) == pid, "waitpid");
    chk(WIFEXITED(st) && WEXITSTATUS(st) != 0, what);
}
static void ovf_sub_i8(void)  { (void)k_sub_i8(-128, 1, "t.k", 1); }
static void ovf_add_i64(void) { (void)k_add_i64(INT64_MAX, 1, "t.k", 2); }
static void ovf_sub_i64(void) { (void)k_sub_i64(INT64_MIN, 1, "t.k", 3); }
static void ovf_mul_i64(void) { (void)k_mul_i64(INT64_MAX, 2, "t.k", 4); }
static void ovf_neg_i64(void) { (void)k_neg_i64(INT64_MIN, "t.k", 5); }
static void ovf_f2ichk(void)  { (void)k_f2ichk(1e30, 0, INT64_MIN, INT64_MAX, "i64", "t.k", 6); }
static void ovf_f2ichk_lo(void) { (void)k_f2ichk(200.0, 0, -128, 127, "i8", "t.k", 6); }
static void ovf_f2ichk_frac(void) { (void)k_f2ichk(42.5, 0, INT64_MIN, INT64_MAX, "i64", "t.k", 6); }
static void ovf_f2uchk(void)  { (void)k_f2uchk(-1.0, 0, "t.k", 7); }
static void ovf_f2uchk_hi(void) { (void)k_f2uchk(1e30, 1, "t.k", 8); }
static void ovf_f2uchk_frac(void) { (void)k_f2uchk(42.5, 0, "t.k", 8); }
static void ovf_asfail_u(void) { k_asfail_u("out of range", 999u, "u8", "t.k", 9); }
static void ovf_rangechk(void) { (void)k_rangechk(200, -128, 127, "i8", "t.k", 9); }
static void ovf_rangechk_u(void) { (void)k_rangechk_u(300u, 255u, "u8", "t.k", 9); }
static void ovf_div_i8_zero(void) { (void)k_div_i8(10, 0, "t.k", 9); }
static void ovf_div_i8_min(void) { (void)k_div_i8(-128, -1, "t.k", 9); }
static void ovf_unreach(void) { K_UNREACHABLE("t.k", 10); }
#endif

void run_runtime_debug_tests(void) {
    chk(k_add_i8(10, 20, "t.k", 1) == 30, "add_i8");
    chk(k_sub_i8(20, 10, "t.k", 1) == 10, "sub_i8");
    chk(k_mul_i8(3, 4, "t.k", 1) == 12, "mul_i8");
    chk(k_neg_i8(5, "t.k", 1) == -5, "neg_i8");
    chk(k_shl_i8(1, 3) == 8 && k_shr_i8(16, 2) == 4, "shift_i8");

    chk(k_add_i16(100, 200, "t.k", 1) == 300, "add_i16");
    chk(k_sub_i16(200, 100, "t.k", 1) == 100, "sub_i16");
    chk(k_mul_i16(10, 20, "t.k", 1) == 200, "mul_i16");
    chk(k_neg_i16(7, "t.k", 1) == -7, "neg_i16");
    chk(k_shl_i16(1, 4) == 16 && k_shr_i16(32, 2) == 8, "shift_i16");

    chk(k_add_i32(1000, 2000, "t.k", 1) == 3000, "add_i32");
    chk(k_sub_i32(2000, 1000, "t.k", 1) == 1000, "sub_i32");
    chk(k_mul_i32(100, 200, "t.k", 1) == 20000, "mul_i32");
    chk(k_neg_i32(9, "t.k", 1) == -9, "neg_i32");
    chk(k_shl_i32(1, 5) == 32 && k_shr_i32(64, 2) == 16, "shift_i32");

    chk(k_add_u8(200, 100) == 44 && k_sub_u8(10, 20) == 246 && k_mul_u8(16, 16) == 0, "u8");
    chk(k_shl_u8(1, 3) == 8 && k_shr_u8(16, 2) == 4, "shift_u8");
    chk(k_add_u16(60000, 10000) == 4464 && k_sub_u16(1, 2) == 65535 && k_mul_u16(256, 256) == 0, "u16");
    chk(k_shl_u16(1, 4) == 16 && k_shr_u16(32, 2) == 8, "shift_u16");
    chk(k_add_u32(1, 2) == 3 && k_sub_u32(5, 2) == 3 && k_mul_u32(6, 7) == 42, "u32");
    chk(k_shl_u32(1, 5) == 32 && k_shr_u32(64, 2) == 16, "shift_u32");

    chk(k_add_i64(10, 20, "t.k", 1) == 30, "add_i64");
    chk(k_sub_i64(20, 10, "t.k", 1) == 10, "sub_i64");
    chk(k_mul_i64(6, 7, "t.k", 1) == 42, "mul_i64");
    chk(k_neg_i64(42, "t.k", 1) == -42, "neg_i64");
    chk(k_shl_i64(1, 10) == 1024 && k_shr_i64(1024, 3) == 128, "shift_i64");
    chk(k_add_u64(1, 2) == 3 && k_sub_u64(5, 2) == 3 && k_mul_u64(6, 7) == 42, "u64");
    chk(k_shl_u64(1, 10) == 1024 && k_shr_u64(1024, 3) == 128, "shift_u64");

    chk(k_div_i8(10, 2, "t.k", 1) == 5 && k_div_i16(100, 5, "t.k", 1) == 20 && k_div_i32(1000, 10, "t.k", 1) == 100, "div_i8..i32");
    chk(k_rangechk(42, -128, 127, "i8", "t.k", 1) == 42, "rangechk ok");
    chk(k_rangechk_u(42u, 255u, "u8", "t.k", 1) == 42u, "rangechk_u ok");
    chk(k_f2ichk(42.0, 0, INT64_MIN, INT64_MAX, "i64", "t.k", 1) == 42, "f2ichk");
    chk(k_f2uchk(42.0, 0, "t.k", 1) == 42u, "f2uchk");

    /* ULEB slow paths in K_DEBUG mode */
    uint8_t ubuf[16];
    uint64_t vals[] = { 0, 127, 128, 16383, 16384, (1ULL << 28) + 7, (1ULL << 56) + 9, UINT64_MAX };
    for (size_t i = 0; i < sizeof(vals) / sizeof(vals[0]); ++i) {
        int64_t n = k_uleb_write(ubuf, vals[i]);
        chk(n >= 1 && n <= 10, "uleb_write len");
        chk(k_uleb_size(ubuf) == n, "uleb_size");
        uint64_t out = 0;
        chk(k_uleb_read(ubuf) == (int64_t)vals[i], "uleb_read");
        chk(k_uleb_check(ubuf, ubuf + n, &out) == n && out == vals[i], "uleb_check");
    }
    int64_t zvals[] = { 0, 1, -1, 63, -64, 123456, -123456, INT64_MAX, INT64_MIN };
    for (size_t i = 0; i < sizeof(zvals) / sizeof(zvals[0]); ++i) {
        int64_t n = k_zig_write(ubuf, zvals[i]);
        int64_t out = 0;
        chk(k_zig_read(ubuf) == zvals[i], "zig_read");
        chk(k_zig_check(ubuf, ubuf + n, &out) == n && out == zvals[i], "zig_check");
    }
    /* Malformed zig/uleb check returns 0 */
    uint8_t bad_u[10] = { 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02 };
    uint8_t non_short[2] = { 0x80, 0x00 };
    int64_t zout = 0;
    chk(k_zig_check(bad_u, bad_u + 1, &zout) == 0, "zig truncated");
    chk(k_zig_check(bad_u, bad_u + 10, &zout) == 0, "zig overflow");
    chk(k_zig_check(non_short, non_short + 2, &zout) == 0, "zig non-shortest");

#ifndef _WIN32
    expect_abort_fn(ovf_sub_i8, "ovf_sub_i8");
    expect_abort_fn(ovf_add_i64, "ovf_add_i64");
    expect_abort_fn(ovf_sub_i64, "ovf_sub_i64");
    expect_abort_fn(ovf_mul_i64, "ovf_mul_i64");
    expect_abort_fn(ovf_neg_i64, "ovf_neg_i64");
    expect_abort_fn(ovf_f2ichk, "ovf_f2ichk");
    expect_abort_fn(ovf_f2ichk_lo, "ovf_f2ichk_lo");
    expect_abort_fn(ovf_f2ichk_frac, "ovf_f2ichk_frac");
    expect_abort_fn(ovf_f2uchk, "ovf_f2uchk");
    expect_abort_fn(ovf_f2uchk_hi, "ovf_f2uchk_hi");
    expect_abort_fn(ovf_f2uchk_frac, "ovf_f2uchk_frac");
    expect_abort_fn(ovf_asfail_u, "ovf_asfail_u");
    expect_abort_fn(ovf_rangechk, "ovf_rangechk");
    expect_abort_fn(ovf_rangechk_u, "ovf_rangechk_u");
    expect_abort_fn(ovf_div_i8_zero, "ovf_div_i8_zero");
    expect_abort_fn(ovf_div_i8_min, "ovf_div_i8_min");
    expect_abort_fn(ovf_unreach, "ovf_unreach");
#endif
}
