/* Bounded Model Checking (CBMC) verification for Klang v0.7.1 first-principles boundary fixes.
 * Run:
 *   cbmc verification/perf-v071/verify_v071.c --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 30
 * Planted mutants (EACH MUST FAIL):
 *   cbmc -DMUTANT_STACK_GAP=1 verification/perf-v071/verify_v071.c --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 30
 *   cbmc -DMUTANT_BCE_INF=1 verification/perf-v071/verify_v071.c --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 30
 *   cbmc -DMUTANT_CLOCK_DOUBLE=1 verification/perf-v071/verify_v071.c --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 30
 *   cbmc -DMUTANT_WIN_PROC_ABA=1 verification/perf-v071/verify_v071.c --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 30
 */
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <limits.h>

extern uint64_t nondet_u64(void);
extern int64_t nondet_i64(void);
extern uint32_t nondet_u32(void);
extern bool nondet_bool(void);

#define K_STACK_GAP_BYTES (1ULL << 20)

/* 1. [; cap] guard-gap non-leap & overflow safety (cg_body.k + runtime_impl.h) */
static void check_large_cap_guard(void) {
    uint64_t cap = (uint64_t)nondet_u32();
    uint64_t esz = nondet_u64();
    uint64_t usable = nondet_u64();
    uint64_t used = nondet_u64();
    __CPROVER_assume(esz >= 1 && esz <= (1ULL << 32));
    __CPROVER_assume(usable >= K_STACK_GAP_BYTES && usable <= (1ULL << 40));
    __CPROVER_assume(used <= usable);

    if (cap > (UINT64_MAX - 8ULL) / esz) return; /* aborts via k_stack_overflow */
    uint64_t bytes = 8ULL + cap * esz;
#ifdef MUTANT_STACK_GAP
    /* Planted mutant: no large-allocation check lets bytes >= 1 MiB leap over PROT_NONE gap. */
    (void)bytes;
#else
    if (bytes >= K_STACK_GAP_BYTES) {
        if (bytes > usable - used) return; /* aborts via k_stack_check_large */
    }
#endif
    /* Post-bump pointer must NEVER leap past the guard gap [usable, usable + GAP). */
    assert(used + bytes < usable + K_STACK_GAP_BYTES);
}

/* 2. BCE bce_max_before_add wrap-free threshold (bce_domain.k) */
static int64_t bce_max_before_add(int64_t hi, int64_t c) {
#ifdef MUTANT_BCE_INF
    /* Planted mutant: returning BCE_INF (INT64_MAX) allows x + c to wrap signed i64! */
    if (hi == INT64_MAX) return INT64_MAX;
    return hi - c;
#else
    if (hi == INT64_MAX) return INT64_MAX - c;
    return hi - c;
#endif
}

static void check_bce_shift_wrap(void) {
    int64_t x = nondet_i64();
    int64_t hi = nondet_i64();
    int64_t c = nondet_i64();
    __CPROVER_assume(c >= 1 && c <= 1000000);
    __CPROVER_assume(hi >= 0);
    int64_t lim = bce_max_before_add(hi, c);
    if (x <= lim) {
        /* Exact 128-bit sum must not exceed INT64_MAX or hi. */
        __int128 sum = (__int128)x + (__int128)c;
        assert(sum <= (__int128)INT64_MAX);
        assert(sum <= (__int128)hi);
    }
}

/* 3. Windows k_os_clock_ns exact 64-bit integer conversion (runtime_os.h) */
static void check_clock_ns_exact(void) {
    int64_t f = 10000000LL; /* Standard Windows 10 MHz QPC frequency */
    int64_t c = nondet_i64();
    /* Test across >104 days uptime where 53-bit double loses nanosecond precision (~9e13 ticks). */
    __CPROVER_assume(c >= 9007199254740992LL && c <= 9007199254741200LL);
    __int128 oracle = ((__int128)c * 1000000000LL) / (__int128)f;
#ifdef MUTANT_CLOCK_DOUBLE
    /* Planted mutant: double loses low bits past 2^53. */
    int64_t got = (int64_t)((double)c * (1000000000.0 / (double)f));
#else
    int64_t q = c / f;
    int64_t r = c % f;
    int64_t got = q * 1000000000LL + (r * 1000000000LL) / f;
#endif
    assert((__int128)got == oracle);
}

/* 4. Windows g_win_procs generation-tagged handle lookup ABA freedom (runtime_os.h) */
typedef struct {
    int used;
    uint32_t gen;
    int closing;
} win_proc_slot;

static void check_win_proc_aba(void) {
    win_proc_slot slot = { 1, 1, 0 };
    int64_t id1 = ((int64_t)slot.gen << 8) | 1;
    /* Close first process, reuse slot for second process with gen=2 */
    slot.used = 1;
    slot.gen = 2;
    slot.closing = 0;
    int64_t id2 = ((int64_t)slot.gen << 8) | 1;

    /* Lookup with stale id1 MUST NOT match slot holding gen=2 */
#ifdef MUTANT_WIN_PROC_ABA
    /* Planted mutant: raw slot index lookup matches reused slot! */
    bool stale_matched = (id1 >= 1 && slot.used);
#else
    uint32_t g1 = (uint32_t)((uint64_t)id1 >> 8);
    bool stale_matched = (slot.used && !slot.closing && slot.gen == g1);
#endif
    assert(!stale_matched);
    uint32_t g2 = (uint32_t)((uint64_t)id2 >> 8);
    assert(slot.used && !slot.closing && slot.gen == g2);
}

int main(void) {
    check_large_cap_guard();
    check_bce_shift_wrap();
    check_clock_ns_exact();
    check_win_proc_aba();
    return 0;
}
