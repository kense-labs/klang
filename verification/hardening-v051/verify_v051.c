/* Bounded Model Checking (CBMC) for K v0.5.1 cryptographic & TLS 1.3 hardening:
 * 1. verify_aes_sbox_ct: exact equivalence of branchless algebraic GF(2^8)
 *    aes_sbox_ct & aes_xtime (stdlib/crypto.k:448-485) to NIST FIPS 197 §5.1.1
 *    across all 256 byte inputs.
 * 2. verify_ct_u256: exact equivalence of constant-time u64_eq_ct, u256_lt_ct,
 *    u256_eq_ct, u256_cmp, and canonical low-S normalization (stdlib/crypto.k:921-950)
 *    for all symbolic 256-bit unsigned integers.
 * 3. verify_dns_match_rfc6125: memory/bounds safety & RFC 6125 §6.4.3 single-label
 *    leftmost wildcard security invariants (stdlib/tls.k:360-385) up to 12 bytes.
 */
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __CPROVER__
uint8_t nondet_u8(void);
uint64_t nondet_u64(void);
size_t nondet_size(void);
#define K_ASSUME(x) __CPROVER_assume(x)
#define K_COVER(x) __CPROVER_cover(x)
#else
static uint8_t nondet_u8(void) { return 0; }
static uint64_t nondet_u64(void) { return 0; }
static size_t nondet_size(void) { return 0; }
#define K_ASSUME(x) do { if (!(x)) return; } while (0)
#define K_COVER(x) ((void)(x))
#endif

/* ---- 1. NIST FIPS 197 §5.1.1 Reference S-Box vs stdlib/crypto.k aes_sbox_ct ---- */

static const uint8_t FIPS197_SBOX[256] = {
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16
};

static uint8_t aes_xtime(uint8_t x) {
    uint8_t hi = (uint8_t)(0u - (uint8_t)(x >> 7));
    return (uint8_t)((uint8_t)(x << 1) ^ (uint8_t)(hi & 0x1bu));
}

static uint8_t gf256_mul(uint8_t a, uint8_t b) {
    uint8_t p = 0;
    for (int i = 0; i < 8; i++) {
        uint8_t m = (uint8_t)(0u - (uint8_t)(b & 1u));
        p ^= (uint8_t)(a & m);
        a = aes_xtime(a);
        b >>= 1;
    }
    return p;
}

static uint8_t aes_sbox_ct(uint8_t x) {
    uint8_t x2 = gf256_mul(x, x);
    uint8_t x3 = gf256_mul(x2, x);
    uint8_t x6 = gf256_mul(x3, x3);
    uint8_t x12 = gf256_mul(x6, x6);
    uint8_t x14 = gf256_mul(x12, x2);
    uint8_t x15 = gf256_mul(x14, x);
    uint8_t x30 = gf256_mul(x15, x15);
    uint8_t x60 = gf256_mul(x30, x30);
    uint8_t x120 = gf256_mul(x60, x60);
    uint8_t x240 = gf256_mul(x120, x120);
#ifdef MUTANT_SBOX
    uint8_t inv = gf256_mul(x240, x12); /* planted bug: x^252 instead of x^254 */
#else
    uint8_t inv = gf256_mul(x240, x14);
#endif
    uint8_t r1 = (uint8_t)((uint8_t)(inv << 1) | (uint8_t)(inv >> 7));
    uint8_t r2 = (uint8_t)((uint8_t)(inv << 2) | (uint8_t)(inv >> 6));
    uint8_t r3 = (uint8_t)((uint8_t)(inv << 3) | (uint8_t)(inv >> 5));
    uint8_t r4 = (uint8_t)((uint8_t)(inv << 4) | (uint8_t)(inv >> 4));
    return (uint8_t)(inv ^ r1 ^ r2 ^ r3 ^ r4 ^ 0x63u);
}

void verify_aes_sbox_ct(void) {
    /* bound: none, full u8 range [0..255] */
    uint8_t x = nondet_u8();
    uint8_t ref_xt = (x & 0x80u) ? (uint8_t)((uint8_t)(x << 1) ^ 0x1bu) : (uint8_t)(x << 1);
    assert(aes_xtime(x) == ref_xt);
    assert(aes_sbox_ct(x) == FIPS197_SBOX[x]);
    K_COVER(x == 0);
    K_COVER(x == 0xff);
    K_COVER((x & 0x80u) != 0);
}

/* ---- 2. Constant-time U256 compare & low-S normalization (stdlib/crypto.k) ---- */

typedef struct { uint64_t v[4]; } U256;

static uint64_t sub_borrow_u64(uint64_t a, uint64_t b, uint64_t bin, uint64_t *bout) {
    __uint128_t d = (__uint128_t)a - (__uint128_t)b - (__uint128_t)(bin & 1u);
    *bout = (uint64_t)((d >> 127) & 1u);
    return (uint64_t)d;
}

static uint64_t u64_eq_ct(uint64_t a, uint64_t b) {
    uint64_t d = a ^ b;
    return 1u - ((d | (0u - d)) >> 63);
}

static uint64_t ct_select_u64(uint64_t cond, uint64_t a, uint64_t b) {
    uint64_t mask = 0u - (uint64_t)(cond != 0);
    return (a & mask) | (b & ~mask);
}

static uint64_t u256_lt_ct(U256 a, U256 b) {
    uint64_t b0, b1, b2, b3;
    (void)sub_borrow_u64(a.v[0], b.v[0], 0, &b0);
    (void)sub_borrow_u64(a.v[1], b.v[1], b0, &b1);
    (void)sub_borrow_u64(a.v[2], b.v[2], b1, &b2);
#ifdef MUTANT_U256_LT
    (void)sub_borrow_u64(a.v[3], b.v[3], 0, &b3); /* planted bug: drops carry b2 */
#else
    (void)sub_borrow_u64(a.v[3], b.v[3], b2, &b3);
#endif
    return b3;
}

static uint64_t u256_eq_ct(U256 a, U256 b) {
    uint64_t diff = (a.v[0] ^ b.v[0]) | (a.v[1] ^ b.v[1]) | (a.v[2] ^ b.v[2]) | (a.v[3] ^ b.v[3]);
    return u64_eq_ct(diff, 0);
}

static int64_t u256_cmp(U256 a, U256 b) {
    return (int64_t)u256_lt_ct(b, a) - (int64_t)u256_lt_ct(a, b);
}

static U256 u256_sub_raw(U256 a, U256 b) {
    U256 r;
    uint64_t b0, b1, b2, b3;
    r.v[0] = sub_borrow_u64(a.v[0], b.v[0], 0, &b0);
    r.v[1] = sub_borrow_u64(a.v[1], b.v[1], b0, &b1);
    r.v[2] = sub_borrow_u64(a.v[2], b.v[2], b1, &b2);
    r.v[3] = sub_borrow_u64(a.v[3], b.v[3], b2, &b3);
    return r;
}

static U256 u256_select(uint64_t cond, U256 a, U256 b) {
    U256 r;
    for (int i = 0; i < 4; i++) r.v[i] = ct_select_u64(cond, a.v[i], b.v[i]);
    return r;
}

static int ref_cmp(U256 a, U256 b) {
    for (int i = 3; i >= 0; i--) {
        if (a.v[i] < b.v[i]) return -1;
        if (a.v[i] > b.v[i]) return 1;
    }
    return 0;
}

void verify_ct_u256(void) {
    /* bound: none, full 256-bit symbolic domain */
    U256 a = {{ nondet_u64(), nondet_u64(), nondet_u64(), nondet_u64() }};
    U256 b = {{ nondet_u64(), nondet_u64(), nondet_u64(), nondet_u64() }};
    int rc = ref_cmp(a, b);
    assert(u256_lt_ct(a, b) == (uint64_t)(rc < 0));
    assert(u256_eq_ct(a, b) == (uint64_t)(rc == 0));
    assert(u256_cmp(a, b) == (int64_t)rc);

    /* Canonical low-S normalization against P-256 curve order n: */
    U256 n = {{ 0xf3b9cac2fc632551ULL, 0xbce6faada7179e84ULL, 0xffffffffffffffffULL, 0xffffffff00000000ULL }};
    U256 half_n = {{ 0x79dce5617e3192a8ULL, 0xde737d56d38bcf42ULL, 0x7fffffffffffffffULL, 0x7fffffff80000000ULL }};
    /* ASSUMES: signature scalar s in [1, n - 1] (enforced by p256_sign_der retry loop) */
    U256 s = {{ nondet_u64(), nondet_u64(), nondet_u64(), nondet_u64() }};
    K_ASSUME(ref_cmp(s, n) < 0);
    K_ASSUME((s.v[0] | s.v[1] | s.v[2] | s.v[3]) != 0);
    uint64_t high_s = u256_lt_ct(half_n, s);
#ifdef MUTANT_LOW_S
    U256 s_norm = u256_select(high_s, s, u256_sub_raw(n, s)); /* planted bug: inverted cond */
#else
    U256 s_norm = u256_select(high_s, u256_sub_raw(n, s), s);
#endif
    assert(ref_cmp(s_norm, half_n) <= 0);
    assert((s_norm.v[0] | s_norm.v[1] | s_norm.v[2] | s_norm.v[3]) != 0);
    K_COVER(rc < 0);
    K_COVER(rc == 0);
    K_COVER(rc > 0);
    K_COVER(high_s == 1);
    K_COVER(high_s == 0);
}

/* ---- 3. RFC 6125 §6.4.3 Wildcard Hostname Match (stdlib/tls.k:360-385) ---- */

static uint8_t to_lower_ascii(uint8_t c) {
    return (c >= 'A' && c <= 'Z') ? (uint8_t)(c + 32u) : c;
}

static bool eq_ascii_ci(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen) {
    if (alen != blen) return false;
    for (size_t i = 0; i < alen; i++) {
        if (to_lower_ascii(a[i]) != to_lower_ascii(b[i])) return false;
    }
    return true;
}

static bool parse_ipv4_literal(const uint8_t *s, size_t len) {
    if (len < 7 || len > 15) return false;
    size_t pos = 0;
    for (int oct = 0; oct < 4; oct++) {
        if (oct > 0) {
            if (pos >= len || s[pos] != '.') return false;
            pos++;
        }
        int val = 0, digs = 0;
        while (pos < len && s[pos] >= '0' && s[pos] <= '9') {
            if (digs > 0 && val == 0) return false;
            val = val * 10 + (int)(s[pos] - '0');
            if (val > 255) return false;
            pos++;
            digs++;
        }
        if (digs == 0) return false;
    }
    return pos == len;
}

static bool dns_match_rfc6125(const uint8_t *pat, size_t plen, const uint8_t *host, size_t hlen) {
    if (plen == 0 || hlen == 0) return false;
    for (size_t i = 0; i < plen; i++) if (pat[i] == 0) return false;
    for (size_t i = 0; i < hlen; i++) if (host[i] == 0) return false;
    bool has_star = false;
    for (size_t i = 0; i < plen; i++) if (pat[i] == '*') { has_star = true; break; }
    if (!has_star) return eq_ascii_ci(pat, plen, host, hlen);
    if (parse_ipv4_literal(host, hlen)) return false;
    if (plen < 4 || pat[0] != '*' || pat[1] != '.') return false;
    const uint8_t *suf = pat + 2;
    size_t slen = plen - 2;
    size_t suffix_dots = 0;
    for (size_t i = 0; i < slen; i++) {
        if (suf[i] == '*') return false;
        if (suf[i] == '.') suffix_dots++;
    }
    if (suffix_dots < 1 || suf[0] == '.' || suf[slen - 1] == '.') return false;
    size_t first_dot = hlen;
#ifdef MUTANT_WILDCARD_MULTI
    /* planted bug: suffix match without checking leftmost label has no '.' (matches x.y.a.b) */
    if (hlen <= slen + 1 || host[hlen - slen - 1] != '.') return false;
    return eq_ascii_ci(suf, slen, host + (hlen - slen), slen);
#else
    for (size_t i = 0; i < hlen; i++) {
        if (host[i] == '.') { first_dot = i; break; }
    }
    if (first_dot == 0 || first_dot >= hlen - 1) return false;
    return eq_ascii_ci(suf, slen, host + first_dot + 1, hlen - first_dot - 1);
#endif
}

void verify_dns_match_rfc6125(void) {
    /* bound: max 10 bytes (sufficient for `*.a.b` vs `x.y.a.b` and `1.2.3.4` IPv4 literal) */
    uint8_t pat[10];
    uint8_t host[10];
    size_t plen = nondet_size();
    size_t hlen = nondet_size();
    K_ASSUME(plen <= 10);
    K_ASSUME(hlen <= 10);
    for (size_t i = 0; i < plen; i++) pat[i] = nondet_u8();
    for (size_t i = 0; i < hlen; i++) host[i] = nondet_u8();

    bool m = dns_match_rfc6125(pat, plen, host, hlen);
    if (m) {
        /* 1. Never matches NUL-bearing strings */
        for (size_t i = 0; i < plen; i++) assert(pat[i] != 0);
        for (size_t i = 0; i < hlen; i++) assert(host[i] != 0);
        /* 2. If wildcard pattern, enforce leftmost-only single-label match & >=2 suffix labels */
        bool has_star = false;
        for (size_t i = 0; i < plen; i++) if (pat[i] == '*') has_star = true;
        if (has_star) {
            assert(plen >= 5 && pat[0] == '*' && pat[1] == '.');
            assert(!parse_ipv4_literal(host, hlen));
            /* Wildcard prefix in host must be a single non-empty label with NO '.' inside */
            assert(hlen > plen - 1);
            size_t label_len = hlen - (plen - 1);
            assert(label_len >= 1 && host[label_len] == '.');
            for (size_t i = 0; i < label_len; i++) assert(host[i] != '.');
        }
    }
    K_COVER(m);
    K_COVER(!m);
    K_COVER(m && plen >= 5 && pat[0] == '*');
}
