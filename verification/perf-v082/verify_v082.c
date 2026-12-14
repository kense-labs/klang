/*
 * Pass-2 Bounded Model Checking Harness (CBMC 6.11+) for Klang v0.8.2 Audit.
 *
 * Covers 10 security/soundness invariants fixed in Pass 2 across M1-M5:
 *   P1:  `??` short-circuit ownership flow join (tc_ownership.k:1252)
 *   P2:  Mixed-width / mixed-sign integer constant folding (opt.k:2642)
 *   P3:  BCE_INF sentinel guard in bce_query / bce_shift_core (bce_domain.k:2633)
 *   P4:  TLS extension exact-end & duplicate-extension rejection (stdlib/tls.k)
 *   P5:  X.509 wildcard & NUL-byte hostname validation (stdlib/tls.k)
 *   P6:  k_os_reset_cancel drain-before-clear & re-signal race (runtime_os.h:5258)
 *   P7:  k_win_copy_cstr host length/NUL validation (runtime_os.h:8012)
 *   P8:  Windows k_net_set_timeout negative-unchanged semantics (runtime_os.h:8506)
 *   P9:  k_ffi_bytes negative length rejection (runtime_ext.h:44)
 *   P10: cordis_service ABI struct_size bounds check before deref (cordis_service.k:211)
 *
 * Build & run modes:
 *   - Assertions:  cbmc verify_v082.c --bounds-check --pointer-check --signed-overflow-check
 *   - Cover 100%:  cbmc verify_v082.c -DCBMC_COVER --cover cover
 *   - Mutants:     cbmc verify_v082.c -DMUTANT_k  (k = 1..10, each MUST FAIL)
 */
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef CBMC_COVER
#define K_COVER(c) __CPROVER_cover(c)
#else
#define K_COVER(c) ((void)0)
#endif

extern uint8_t nondet_u8(void);
extern int8_t nondet_i8(void);
extern uint16_t nondet_u16(void);
extern int16_t nondet_i16(void);
extern int32_t nondet_i32(void);
extern uint32_t nondet_u32(void);
extern bool nondet_bool(void);

/* --- P1: `??` short-circuit ownership flow join (tc_ownership.k:1252) --- */
static void prop_p1_qq_ownership_join(void) {
    bool lhs_present = nondet_bool();
    bool rhs_moves_h = nondet_bool();
    bool h_live_before = true;

    /* Abstract state after `opt ?? (rhs_moves_h ? consume(h) : fallback)` */
    bool branch_lhs_live = h_live_before;               /* RHS skipped */
    bool branch_rhs_live = h_live_before && !rhs_moves_h; /* RHS evaluated */

#ifdef MUTANT_1
    /* Mutant: treat `??` as straight-line without rf_join -> falsely thinks h always moved if rhs_moves_h */
    bool join_ok = true;
    bool post_live = branch_rhs_live;
#else
    /* Fixed: rf_join detects path disagreement and rejects conditional move of owned handle */
    bool join_ok = (branch_lhs_live == branch_rhs_live);
    bool post_live = branch_lhs_live;
#endif
    if (join_ok) {
        /* Concrete execution along whichever branch lhs_present picks MUST match post_live */
        bool concrete_live = lhs_present ? branch_lhs_live : branch_rhs_live;
        assert(concrete_live == post_live);
        K_COVER(lhs_present && !rhs_moves_h);
        K_COVER(!lhs_present && !rhs_moves_h);
    } else {
        assert(rhs_moves_h);
        K_COVER(rhs_moves_h);
    }
}

/* --- P2: Mixed-width / mixed-sign integer constant folding (opt.k:2642) --- */
static void prop_p2_mixed_width_fold(void) {
    uint8_t a = nondet_u8();
    int16_t b = nondet_i16();
    /* Ground truth in widened signed 32-bit common type */
    int32_t exact_lt = ((int32_t)a < (int32_t)b) ? 1 : 0;
    int32_t exact_add = (int32_t)a + (int32_t)b;

#ifdef MUTANT_2
    /* Mutant: pick LHS type (u8) only, truncating RHS int16 to uint8 */
    uint8_t b_trunc = (uint8_t)b;
    int32_t folded_lt = (a < b_trunc) ? 1 : 0;
    int32_t folded_add = (int32_t)(uint8_t)(a + b_trunc);
#else
    /* Fixed: widen to common type >= max(lhs_width, rhs_width) and signed if either signed */
    int32_t folded_lt = ((int32_t)a < (int32_t)b) ? 1 : 0;
    int32_t folded_add = (int32_t)a + (int32_t)b;
#endif
    assert(folded_lt == exact_lt);
    assert(folded_add == exact_add);
    K_COVER(a > 127 && b < 0);
    K_COVER(a < 10 && b > 0);
}

/* --- P3: BCE_INF sentinel guard (bce_domain.k:2633) --- */
#define MODEL_BCE_INF 32767
static int16_t model_bce_sat_add(int16_t x, int16_t c) {
    int32_t s = (int32_t)x + (int32_t)c;
    if (s >= MODEL_BCE_INF) return MODEL_BCE_INF;
    if (s <= -MODEL_BCE_INF) return -MODEL_BCE_INF;
    return (int16_t)s;
}
static void prop_p3_bce_inf_guard(void) {
    int16_t bound = nondet_i16();
    int16_t delta = nondet_i16();
    __CPROVER_assume(bound >= 0 && bound <= MODEL_BCE_INF);
    __CPROVER_assume(delta >= 0 && delta <= 100);

    int16_t shifted = model_bce_sat_add(bound, delta);
    /* Suppose array len is 32767 and index could be anything (unbounded) when bound == BCE_INF */
    int32_t concrete_idx = (bound == MODEL_BCE_INF) ? 40000 : ((int32_t)bound + (int32_t)delta);
    int32_t arr_len = MODEL_BCE_INF;

#ifdef MUTANT_3
    /* Mutant: forgets `< BCE_INF` check, treats saturated BCE_INF as proving idx <= arr_len */
    bool proven_in_bounds = (shifted <= arr_len);
#else
    /* Fixed: rejects BCE_INF sentinel as non-finite upper bound */
    bool proven_in_bounds = (bound < MODEL_BCE_INF) && (shifted < MODEL_BCE_INF) && (shifted < arr_len);
#endif
    if (proven_in_bounds) {
        assert(concrete_idx < arr_len);
        K_COVER(bound < 100 && proven_in_bounds);
    } else {
        K_COVER(bound == MODEL_BCE_INF);
    }
}

/* --- P4: TLS extension exact-end & duplicate-extension rejection (stdlib/tls.k) --- */
static bool model_parse_tls_exts(const uint16_t types[3], const uint8_t lens[3], uint8_t count, uint8_t ext_total) {
    uint16_t seen = 0;
    uint16_t off = 0;
    for (uint8_t i = 0; i < count; i++) {
        if (off + 4 > ext_total) return false;
        uint16_t et = types[i];
        uint8_t el = lens[i];
        if (off + 4 + el > ext_total) return false;
        uint16_t bit = (et < 16) ? (uint16_t)(1u << et) : 0u;
#ifndef MUTANT_4
        if (bit != 0 && (seen & bit) != 0) return false; /* duplicate extension rejected */
#endif
        seen |= bit;
        off = (uint16_t)(off + 4 + el);
    }
#ifdef MUTANT_4
    /* Mutant: allows trailing garbage bytes after last parsed extension */
    return true;
#else
    return off == ext_total;
#endif
}
static void prop_p4_tls_ext_strict(void) {
    uint16_t types[3];
    uint8_t lens[3];
    uint8_t count = nondet_u8();
    uint8_t ext_total = nondet_u8();
    __CPROVER_assume(count <= 3 && ext_total <= 32);
    for (int i = 0; i < 3; i++) {
        types[i] = nondet_u16() & 15u;
        lens[i] = nondet_u8() & 7u;
    }
    bool ok = model_parse_tls_exts(types, lens, count, ext_total);
    if (ok) {
        /* Exact consumed byte count must equal ext_total, and no duplicate types */
        uint16_t sum = 0;
        for (uint8_t i = 0; i < count; i++) {
            sum = (uint16_t)(sum + 4 + lens[i]);
            for (uint8_t j = 0; j < i; j++) assert(types[i] != types[j]);
        }
        assert(sum == ext_total);
        K_COVER(count == 2 && ok);
    } else {
        K_COVER(!ok);
    }
}

/* --- P5: X.509 wildcard & NUL-byte hostname validation (stdlib/tls.k) --- */
static bool model_dns_label_ok(uint8_t c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '-' || c == '_';
}
static bool model_wildcard_match_3(const uint8_t host[5], uint8_t len) {
    /* Pattern is "*.a" (matches "<label>.a" where label has no '.', ':', '/', NUL) */
    if (len < 3 || len > 5) return false;
    if (host[len - 2] != '.' || host[len - 1] != 'a') return false;
    uint8_t lab_len = (uint8_t)(len - 2);
    for (uint8_t i = 0; i < lab_len; i++) {
#ifdef MUTANT_5
        /* Mutant: only rejects '.' in wildcard label, allowing ':', '/', NUL */
        if (host[i] == '.') return false;
#else
        if (!model_dns_label_ok(host[i])) return false;
#endif
    }
    return true;
}
static void prop_p5_x509_wildcard(void) {
    uint8_t host[5];
    uint8_t len = nondet_u8();
    __CPROVER_assume(len <= 5);
    for (int i = 0; i < 5; i++) host[i] = nondet_u8();
    bool m = model_wildcard_match_3(host, len);
    if (m) {
        for (uint8_t i = 0; i < len - 2; i++) {
            assert(host[i] != ':' && host[i] != '/' && host[i] != '\0' && host[i] != '.');
        }
        K_COVER(m);
    } else {
        K_COVER(!m);
    }
}

/* --- P6: k_os_reset_cancel drain-before-clear & re-signal (runtime_os.h:5258) --- */
static void prop_p6_reset_cancel_race(void) {
    /* Signal may arrive at step 0 (before reset), 1 (between clear and drain), or 2 (after) */
    uint8_t sig_at = nondet_u8();
    __CPROVER_assume(sig_at <= 3);
    bool flag = true;
    bool pipe_ready = true;

    if (sig_at == 0) { flag = true; pipe_ready = true; }
#ifdef MUTANT_6
    /* Mutant: clears flag BEFORE draining pipe without re-checking flag -> loses sig_at == 1 */
    flag = false;
    if (sig_at == 1) { flag = true; pipe_ready = true; }
    pipe_ready = false;
#else
    /* Fixed: drain, clear flag, drain again, and re-signal if flag flipped to true during drain */
    pipe_ready = false;
    flag = false;
    if (sig_at == 1) { flag = true; pipe_ready = true; }
    pipe_ready = false;
    if (flag) pipe_ready = true;
#endif
    if (sig_at == 2) { flag = true; pipe_ready = true; }

    /* Invariant: whenever cancel flag is asserted after reset, wake pipe MUST be readable */
    if (flag) assert(pipe_ready);
    K_COVER(sig_at == 1 && flag && pipe_ready);
    K_COVER(sig_at == 3 && !flag && !pipe_ready);
}

/* --- P7: k_win_copy_cstr host validation (runtime_os.h:8012) --- */
static bool model_win_copy_cstr(const uint8_t s[6], int8_t slen, uint8_t cap, bool allow_empty) {
    if (slen < 0 || (uint8_t)slen >= cap) return false;
    if (slen == 0) return allow_empty;
    for (int8_t i = 0; i < slen; i++) {
#ifndef MUTANT_7
        if (s[i] == 0) return false;
#endif
    }
    return true;
}
static void prop_p7_win_host_cstr(void) {
    uint8_t s[6];
    for (int i = 0; i < 6; i++) s[i] = nondet_u8();
    int8_t slen = nondet_i8();
    bool allow_empty = nondet_bool();
    __CPROVER_assume(slen >= -2 && slen <= 6);
    bool ok = model_win_copy_cstr(s, slen, 6, allow_empty);
    if (ok) {
        assert(slen >= 0 && slen < 6);
        if (!allow_empty) assert(slen > 0);
        for (int8_t i = 0; i < slen; i++) assert(s[i] != 0);
        K_COVER(slen > 0 && ok);
        K_COVER(slen == 0 && ok);
    } else {
        K_COVER(!ok);
    }
}

/* --- P8: Windows k_net_set_timeout negative-unchanged (runtime_os.h:8506) --- */
static void prop_p8_win_set_timeout(void) {
    int32_t old_r = nondet_i32();
    int32_t old_w = nondet_i32();
    int32_t req_r = nondet_i32();
    int32_t req_w = nondet_i32();
    __CPROVER_assume(old_r >= -1 && old_r <= 5000);
    __CPROVER_assume(old_w >= -1 && old_w <= 5000);
    __CPROVER_assume(req_r >= -1 && req_r <= 5000);
    __CPROVER_assume(req_w >= -1 && req_w <= 5000);

    int32_t new_r = old_r;
    int32_t new_w = old_w;
#ifdef MUTANT_8
    /* Mutant: unconditionally overwrites read_ms/write_ms even when negative */
    new_r = req_r > 0 ? req_r : -1;
    new_w = req_w > 0 ? req_w : -1;
#else
    if (req_r >= 0) new_r = req_r > 0 ? req_r : -1;
    if (req_w >= 0) new_w = req_w > 0 ? req_w : -1;
#endif
    if (req_r < 0) assert(new_r == old_r);
    if (req_w < 0) assert(new_w == old_w);
    if (req_r == 0) assert(new_r == -1);
    if (req_r > 0) assert(new_r == req_r);
    K_COVER(req_r < 0 && old_r > 0);
    K_COVER(req_r > 0 && req_w < 0);
}

/* --- P9: k_ffi_bytes negative length rejection (runtime_ext.h:44) --- */
static void prop_p9_ffi_bytes_neg(void) {
    bool ptr_nonnull = nondet_bool();
    int32_t n = nondet_i32();
    __CPROVER_assume(n >= -10 && n <= 10);
#ifdef MUTANT_9
    /* Mutant: only checks ptr_nonnull, letting negative n pass into memcpy/append */
    bool ok = ptr_nonnull;
#else
    bool ok = ptr_nonnull && (n >= 0);
#endif
    if (ok) {
        assert(ptr_nonnull && n >= 0);
        K_COVER(ok && n > 0);
    } else {
        K_COVER(!ok && n < 0);
    }
}

/* --- P10: cordis_service ABI struct_size bounds check before deref (cordis_service.k:211) --- */
static void prop_p10_cordis_abi_bounds(void) {
    uint32_t ver = nondet_u32();
    uint32_t sz = nondet_u32();
    uint32_t min_sz = nondet_u32();
    int32_t req_off = nondet_i32();
    __CPROVER_assume(ver <= 2 && sz <= 128 && min_sz >= 24 && min_sz <= 64);
    __CPROVER_assume(req_off >= -1 && req_off <= 120);

    bool deref_oob = false;
#ifdef MUTANT_10
    /* Mutant: loads api+8, api+16, api+req_off BEFORE checking sz >= min_sz */
    if (sz < 24 || (req_off >= 0 && (uint32_t)req_off + 8u > sz)) deref_oob = true;
    bool abi_ok = (ver == 1 && sz >= min_sz);
#else
    bool abi_ok = (ver == 1 && sz >= min_sz && sz >= 24 &&
                   (req_off < 0 || (uint32_t)req_off + 8u <= sz));
    if (abi_ok) {
        /* Only dereference inside verified [0, sz) */
        if (24u > sz || (req_off >= 0 && (uint32_t)req_off + 8u > sz)) deref_oob = true;
    }
#endif
    assert(!deref_oob);
    K_COVER(abi_ok && req_off >= 0);
    K_COVER(!abi_ok && sz < min_sz);
}

int main(void) {
    prop_p1_qq_ownership_join();
    prop_p2_mixed_width_fold();
    prop_p3_bce_inf_guard();
    prop_p4_tls_ext_strict();
    prop_p5_x509_wildcard();
    prop_p6_reset_cancel_race();
    prop_p7_win_host_cstr();
    prop_p8_win_set_timeout();
    prop_p9_ffi_bytes_neg();
    prop_p10_cordis_abi_bounds();
    return 0;
}
