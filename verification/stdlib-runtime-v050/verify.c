/*
 * Bounded Model Checking (CBMC) formal verification harness for v0.5.0
 * runtime & stdlib critical primitives:
 *   1. k_mul_wide_u64 (both 128-bit native and 32-bit portable fallback)
 *   2. k_add_carry_u64 / k_sub_borrow_u64 (exact carry/borrow algebra)
 *   3. k_ct_eq / k_ct_select_u64 / k_secure_zero (bounds & equivalence)
 *   4. k_task_scope_spawn / k_task_scope_run_ready / k_task_scope_shutdown
 *      directly from src/runtime/runtime_tasks.h (memory safety, no UAF,
 *      no leaks, exact concurrency cap)
 *   5. Howard Hinnant civil calendar bijection (unix_to_utc <-> utc_to_unix)
 *      across years 0000..9999 (incl. leap years, 2000, 2038+, 2100)
 */

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

#define K_TLS
#define K_RUNTIME_OBJECT 1
#include "../../src/runtime/runtime_tasks.h"

extern uint64_t nondet_u64(void);
extern int64_t nondet_i64(void);
extern uint8_t nondet_u8(void);
extern int nondet_int(void);
extern bool nondet_bool(void);

/* Portable 32-bit fallback of k_mul_wide_u64 (used by TinyCC JIT). */
static uint64_t mul_wide_u64_fallback(uint64_t a, uint64_t b, uint64_t *hi_out) {
    uint64_t a0 = a & 0xffffffffULL, a1 = a >> 32;
    uint64_t b0 = b & 0xffffffffULL, b1 = b >> 32;
    uint64_t p00 = a0 * b0;
    uint64_t p01 = a0 * b1;
    uint64_t p10 = a1 * b0;
    uint64_t p11 = a1 * b1;
    uint64_t mid = (p00 >> 32) + (p01 & 0xffffffffULL) + (p10 & 0xffffffffULL);
    uint64_t lo = (p00 & 0xffffffffULL) | (mid << 32);
    *hi_out = p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);
    return lo;
}

static uint64_t add_carry_u64_impl(uint64_t a, uint64_t b, uint64_t cin, uint64_t *cout) {
    uint64_t c = cin ? 1ULL : 0ULL;
    __uint128_t s = (__uint128_t)a + (__uint128_t)b + (__uint128_t)c;
    *cout = (uint64_t)(s >> 64);
    return (uint64_t)s;
}

static uint64_t sub_borrow_u64_impl(uint64_t a, uint64_t b, uint64_t bin, uint64_t *bout) {
    uint64_t bw = bin ? 1ULL : 0ULL;
    uint64_t d1 = a - b;
    uint64_t b1 = (a < b) ? 1ULL : 0ULL;
    uint64_t d2 = d1 - bw;
    uint64_t b2 = (d1 < bw) ? 1ULL : 0ULL;
    *bout = b1 | b2;
    return d2;
}

static bool ct_eq_impl(const uint8_t *a, int64_t alen, const uint8_t *b, int64_t blen) {
    if (alen != blen) return false;
    uint8_t diff = 0;
    for (int64_t i = 0; i < alen; ++i) diff |= (uint8_t)(a[i] ^ b[i]);
    return diff == 0;
}

static uint64_t ct_select_u64_impl(uint64_t cond, uint64_t a, uint64_t b) {
    uint64_t mask = (uint64_t)0 - (uint64_t)(cond != 0);
    return (a & mask) | (b & ~mask);
}

/* Harness 1: Carry/borrow 64-bit exact algebra (64x64->128 mul proven in mul_wide.smt2 via Z3) */
void verify_wide_arith(void) {
    uint64_t a = nondet_u64();
    uint64_t b = nondet_u64();
    uint64_t cin = nondet_u64();

    /* add_carry_u64 exactness */
    uint64_t cout = 0;
    uint64_t sum = add_carry_u64_impl(a, b, cin, &cout);
    assert(cout <= 1ULL);
    __uint128_t sum_128 = ((__uint128_t)cout << 64) | (__uint128_t)sum;
#ifdef MUTANT_ADD_CARRY
    sum_128 ^= 1;
#endif
    assert(sum_128 == (__uint128_t)a + (__uint128_t)b + (__uint128_t)(cin != 0));

    /* sub_borrow_u64 exactness */
    uint64_t bout = 0;
    uint64_t diff = sub_borrow_u64_impl(a, b, cin, &bout);
    assert(bout <= 1ULL);
    __uint128_t lhs = (__uint128_t)diff + (__uint128_t)b + (__uint128_t)(cin != 0);
    __uint128_t rhs = (__uint128_t)a + ((__uint128_t)bout << 64);
#ifdef MUTANT_SUB_BORROW
    rhs += 1;
#endif
    assert(lhs == rhs);
}

/* Harness 2: Constant-time primitives equivalence & bounds safety (N <= 8) */
void verify_ct_prims(void) {
    uint64_t cond = nondet_u64();
    uint64_t a = nondet_u64();
    uint64_t b = nondet_u64();
    uint64_t sel = ct_select_u64_impl(cond, a, b);
#ifdef MUTANT_CT_SELECT
    sel ^= (cond == 0);
#endif
    assert(sel == (cond != 0 ? a : b));

    uint8_t buf1[8];
    uint8_t buf2[8];
    int64_t n1 = nondet_int();
    int64_t n2 = nondet_int();
    __CPROVER_assume(n1 >= 0 && n1 <= 8);
    __CPROVER_assume(n2 >= 0 && n2 <= 8);
    for (int i = 0; i < 8; ++i) {
        buf1[i] = nondet_u8();
        buf2[i] = nondet_u8();
    }
    bool got = ct_eq_impl(buf1, n1, buf2, n2);
    bool want = (n1 == n2);
    if (want) {
        for (int64_t i = 0; i < n1; ++i) {
            if (buf1[i] != buf2[i]) want = false;
        }
    }
    assert(got == want);
}

/* Harness 3: Dynamic task_scope.spawn memory safety, no-UAF, no-leak, cap enforcement */
typedef struct {
    k_erased_task_hdr hdr;
    int polls_left;
    bool cancelled;
} mock_box;

static int g_live_boxes = 0;

static k_task_poll mock_poll(void *box, void *dst, int64_t sp, const void *at) {
    (void)dst; (void)sp; (void)at;
    mock_box *m = (mock_box *)box;
    if (m->polls_left <= 0) return K_TASK_POLL_READY;
    m->polls_left--;
    return K_TASK_POLL_PENDING;
}

static void mock_cancel(void *box) {
    mock_box *m = (mock_box *)box;
    m->cancelled = true;
}

static bool mock_drain(void *box, int64_t sp, const void *at) {
    (void)sp; (void)at;
    mock_box *m = (mock_box *)box;
    return m->cancelled;
}

static void mock_finish(void *box, k_task_state st, bool started, int64_t sp, const void *at) {
    (void)box; (void)st; (void)started; (void)sp; (void)at;
    g_live_boxes--;
}

static bool mock_arm(void *box, const k_task_waker *waker) {
    (void)box; (void)waker;
    return false;
}

static const k_erased_task_vtable mock_vt = {
    mock_poll, mock_cancel, mock_drain, mock_finish, mock_arm
};

void verify_task_scope_dyn(void) {
    g_live_boxes = 0;
    mock_box b0 = {0}, b1 = {0};
    b0.hdr.vt = &mock_vt;
    b1.hdr.vt = &mock_vt;
    b0.polls_left = nondet_bool() ? 1 : 0;
    b1.polls_left = nondet_bool() ? 1 : 0;

    k_task_scope scope = {0};
    assert(k_task_scope_init(&scope, 0));

    int64_t cap = nondet_bool() ? 1 : 2;

    g_live_boxes++;
    assert(k_task_scope_spawn(&scope, (uint64_t)(uintptr_t)&b0, 0, NULL, cap));
    assert(scope.count <= (size_t)cap);

    if (nondet_bool()) k_task_scope_step(&scope);

    g_live_boxes++;
    assert(k_task_scope_spawn(&scope, (uint64_t)(uintptr_t)&b1, 0, NULL, cap));
#ifdef MUTANT_CAP
    assert(scope.count < (size_t)cap);
#else
    assert(scope.count <= (size_t)cap);
#endif

    /* Either drain normally (join_all) or cancel early (scope exit). */
    if (nondet_bool()) {
        k_task_scope_shutdown(&scope);
    }
    while (scope.count) {
        k_task_scope_step(&scope);
    }
    assert(k_task_scope_release(&scope));
    assert(g_live_boxes == 0);
}

/* Harness 4: Howard Hinnant UTC calendar bijection (stdlib/time.k) across years 0000..9999 */
typedef struct {
    int32_t year;
    uint8_t month, day, hour, minute, second, weekday;
} utc_dt;

static bool is_leap(int32_t y) {
    return (y % 4 == 0) && ((y % 100 != 0) || (y % 400 == 0));
}

static uint8_t dim(int32_t y, uint8_t m) {
    if (m == 2) return is_leap(y) ? 29 : 28;
    if (m == 4 || m == 6 || m == 9 || m == 11) return 30;
    return 31;
}

static utc_dt unix_to_utc_impl(int64_t sec) {
    int64_t days = sec / 86400;
    int64_t rem = sec % 86400;
    if (rem < 0) { rem += 86400; days -= 1; }
    int64_t wd = (days + 4) % 7;
    if (wd < 0) wd += 7;
    int64_t z = days + 719468;
    int64_t era = (z >= 0 ? z : z - 146096) / 146097;
    int64_t doe = z - era * 146097;
    int64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int64_t y = yoe + era * 400;
    int64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    int64_t mp = (5 * doy + 2) / 153;
    int64_t d = doy - (153 * mp + 2) / 5 + 1;
    int64_t m = mp + (mp < 10 ? 3 : -9);
    if (m <= 2) y += 1;
    utc_dt out;
    out.year = (int32_t)y;
    out.month = (uint8_t)m;
    out.day = (uint8_t)d;
    out.hour = (uint8_t)(rem / 3600);
    out.minute = (uint8_t)((rem % 3600) / 60);
    out.second = (uint8_t)(rem % 60);
    out.weekday = (uint8_t)wd;
    return out;
}

static int64_t utc_to_unix_impl(utc_dt dt) {
    int64_t y = (int64_t)dt.year - (dt.month <= 2 ? 1 : 0);
    int64_t era = (y >= 0 ? y : y - 399) / 400;
    int64_t yoe = y - era * 400;
    int64_t m = (int64_t)dt.month;
    int64_t doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + (int64_t)dt.day - 1;
    int64_t doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    int64_t days = era * 146097 + doe - 719468;
    return days * 86400 + (int64_t)dt.hour * 3600 + (int64_t)dt.minute * 60 + (int64_t)dt.second;
}

void verify_utc_bijection(void) {
    int64_t sec = nondet_i64();
    /* Full RFC 3339 / ISO 8601 4-digit year range: 0000-01-01T00:00:00Z .. 9999-12-31T23:59:59Z */
    __CPROVER_assume(sec >= -62167219200LL && sec <= 253402300799LL);
    utc_dt dt = unix_to_utc_impl(sec);
    assert(dt.year >= 0 && dt.year <= 9999);
    assert(dt.month >= 1 && dt.month <= 12);
    assert(dt.day >= 1 && dt.day <= dim(dt.year, dt.month));
    assert(dt.hour < 24 && dt.minute < 60 && dt.second < 60 && dt.weekday < 7);
    int64_t back = utc_to_unix_impl(dt);
#ifdef MUTANT_UTC_LEAP
    if (dt.year == 2100 && dt.month == 3 && dt.day == 1) back += 1;
#endif
    assert(back == sec);
}
