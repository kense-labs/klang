/* K runtime: extern-fn support, spliced in after the generated type
   declarations, since it is written against them: sl_u8 (a u8 slice: data,
   len) and k_rref (a reference to a resizable: its header and its data
   stack). The runtime object has no generated types, and lays out the ones
   it uses here as codegen does (CodeGen::EmitCoreTypes, CT). An --include
   header follows this and may use what it defines. The generated program
   calls the OS primitives behind stdlib/os.k (spec §7.10), slice_pool's
   span tree (both defined in runtime_os.h) and std's byte search directly
   from `extern "k_..." fn` declarations; no prototype is emitted for a
   function declared here. */

#ifdef K_RUNTIME_OBJECT
#pragma pack(push, 1)
typedef struct { uint8_t *base; int64_t len; } k_rhdr;
typedef struct { k_rhdr *hdr; k_stack *stk; } k_rref;
typedef struct { uint8_t *data; int64_t len; } sl_u8;
#pragma pack(pop)
#endif

/* Appends n bytes to the u8[>..] a builder reference points at: the
   resizable's elements top its stack, so the bytes go at the stack top and
   the header's count grows. */
static void k_bld_append(k_rref b, const void *p, int64_t n) {
    if (n <= 0) return;
    k_stack_check(b.stk->top, (uint64_t)n);
    K_MEMCPY(b.stk->top, p, (size_t)n);
    b.stk->top += n;
    b.hdr->len += n;
}

#ifndef K_RUNTIME_OBJECT

/* ffi's cstr and bytes (stdlib/ffi.k): the bytes at a pointer a C
   library handed back as a u64, copied into a builder, so nothing foreign
   is a K value without a copy. The pointer is trusted as every extern
   call trusts C; a null one appends nothing and is the false result. */
static uint8_t k_ffi_cstr(uint64_t p, k_rref out) {
    const char *s = (const char *)(uintptr_t)p;
    if (!s) return 0;
    k_bld_append(out, s, (int64_t)strlen(s));
    return 1;
}
static uint8_t k_ffi_bytes(uint64_t p, int64_t n, k_rref out) {
    if (!p || n < 0) return 0;
    k_bld_append(out, (const void *)(uintptr_t)p, n);
    return 1;
}
static uint64_t k_ffi_slice_ptr(sl_u8 s) { return (uint64_t)(uintptr_t)s.data; }
static uint64_t k_ffi_alloc(int64_t bytes) {
    if (bytes <= 0) return 0;
    return (uint64_t)(uintptr_t)calloc(1, (size_t)bytes);
}
static uint64_t k_ffi_realloc(uint64_t p, int64_t bytes) {
    if (bytes <= 0) { free((void *)(uintptr_t)p); return 0; }
    return (uint64_t)(uintptr_t)realloc((void *)(uintptr_t)p, (size_t)bytes);
}
static void k_ffi_free(uint64_t p) { free((void *)(uintptr_t)p); }
static uint8_t k_ffi_write_bytes(uint64_t dst, sl_u8 src) {
    if (!dst && src.len > 0) return 0;
    if (src.len > 0) memcpy((void *)(uintptr_t)dst, src.data, (size_t)src.len);
    return 1;
}
static void k_ffi_memcpy(uint64_t dst, uint64_t src, int64_t len) {
    if (dst && src && len > 0) memcpy((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)len);
}
static uint8_t k_ffi_load_u8(uint64_t p) { uint8_t v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 1); return v; }
static int32_t k_ffi_load_i32(uint64_t p) { int32_t v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 4); return v; }
static uint32_t k_ffi_load_u32(uint64_t p) { uint32_t v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 4); return v; }
static int64_t k_ffi_load_i64(uint64_t p) { int64_t v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 8); return v; }
static uint64_t k_ffi_load_u64(uint64_t p) { uint64_t v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 8); return v; }
static float k_ffi_load_f32(uint64_t p) { float v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 4); return v; }
static double k_ffi_load_f64(uint64_t p) { double v = 0; if (p) memcpy(&v, (const void *)(uintptr_t)p, 8); return v; }
static void k_ffi_store_u8(uint64_t p, uint8_t v) { if (p) memcpy((void *)(uintptr_t)p, &v, 1); }
static void k_ffi_store_i32(uint64_t p, int32_t v) { if (p) memcpy((void *)(uintptr_t)p, &v, 4); }
static void k_ffi_store_u32(uint64_t p, uint32_t v) { if (p) memcpy((void *)(uintptr_t)p, &v, 4); }
static void k_ffi_store_i64(uint64_t p, int64_t v) { if (p) memcpy((void *)(uintptr_t)p, &v, 8); }
static void k_ffi_store_u64(uint64_t p, uint64_t v) { if (p) memcpy((void *)(uintptr_t)p, &v, 8); }
static void k_ffi_store_f32(uint64_t p, float v) { if (p) memcpy((void *)(uintptr_t)p, &v, 4); }
static void k_ffi_store_f64(uint64_t p, double v) { if (p) memcpy((void *)(uintptr_t)p, &v, 8); }

/* math's sqrt (stdlib/math.k). K has no errno, and C's sqrt has to
   set it for a negative argument: clang and gcc then guard the square root
   instruction with a test and a library call at every use, and will not
   vectorize a loop around one. A compiler that has a square root without
   errno uses that instead; the value is the same correctly rounded root
   either way, and NaN for a negative argument. */
#if defined(__has_builtin)
#if __has_builtin(__builtin_elementwise_sqrt)
#define K_SQRT_NO_ERRNO 1
#endif
#endif
#ifdef K_SQRT_NO_ERRNO
static double k_sqrt(double x) { return __builtin_elementwise_sqrt(x); }
static float k_sqrtf(float x) { return __builtin_elementwise_sqrt(x); }
#else
static double k_sqrt(double x) { return sqrt(x); }
static float k_sqrtf(float x) { return sqrtf(x); }
#endif

/* binary's float reads and writes (stdlib/binary.k): a value from its
   bits and back, which memcpy keeps exactly, NaN payloads included. */
static float k_f32_from_bits(uint32_t bits) {
    float x;
    memcpy(&x, &bits, sizeof x);
    return x;
}
static double k_f64_from_bits(uint64_t bits) {
    double x;
    memcpy(&x, &bits, sizeof x);
    return x;
}
static uint32_t k_f32_to_bits(float x) {
    uint32_t bits;
    memcpy(&bits, &x, sizeof bits);
    return bits;
}
static uint64_t k_f64_to_bits(double x) {
    uint64_t bits;
    memcpy(&bits, &x, sizeof bits);
    return bits;
}

/* math's mul_add (stdlib/math.k): x * y + z, fused into one rounding
   where the code is built for FMA, as two roundings elsewhere
   (K_MUL_ADD_MODE, runtime.h). A call names the macro, which picks the
   mode where the call is written: a simd function's AVX2 and AVX-512
   versions fuse whatever the target. A function value is resolved at
   compile time, so its calls name the macro too. The function of the same
   name, in the target's mode, is only for C that names it without the
   macro. The fused form is inlined into its caller, so that it is built
   with the caller's FMA. */
static inline double k_mul_add_separate(double x, double y, double z) { return x * y + z; }
static inline float k_mul_addf_separate(float x, float y, float z) { return x * y + z; }
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
static inline __attribute__((always_inline)) double k_mul_add_fused(double x, double y, double z) {
    return __builtin_fma(x, y, z);
}
static inline __attribute__((always_inline)) float k_mul_addf_fused(float x, float y, float z) {
    return __builtin_fmaf(x, y, z);
}
#else
static inline double k_mul_add_fused(double x, double y, double z) { return fma(x, y, z); }
static inline float k_mul_addf_fused(float x, float y, float z) { return fmaf(x, y, z); }
#endif
#define K_MUL_ADD_CAT2(a, b) a##b
#define K_MUL_ADD_CAT(a, b) K_MUL_ADD_CAT2(a, b)
static double k_mul_add(double x, double y, double z) {
    return K_MUL_ADD_CAT(k_mul_add_, K_MUL_ADD_BASE)(x, y, z);
}
static float k_mul_addf(float x, float y, float z) {
    return K_MUL_ADD_CAT(k_mul_addf_, K_MUL_ADD_BASE)(x, y, z);
}
#define k_mul_add(x, y, z) K_MUL_ADD_CAT(k_mul_add_, K_MUL_ADD_MODE)(x, y, z)
#define k_mul_addf(x, y, z) K_MUL_ADD_CAT(k_mul_addf_, K_MUL_ADD_MODE)(x, y, z)

/* math's other libm functions (stdlib/math.k). C has them set errno on a
   domain or range error, so a C compiler takes each call for a write to
   memory: a loop around one loads again after it whatever it had hoisted
   out or kept in registers. K has no errno, so gcc and clang are told
   that each depends on its arguments alone. Under clang each is libm's own
   function declared under a name of its own with an asm label, which clang
   still knows as that libm function where symbols take no prefix. Where
   they do (Apple's leading underscore), clang marks the label as a literal
   symbol name, "\01_pow", and no longer knows it as libm's. gcc knows a
   function only by the name it is declared under, so there, and under
   clang on Apple, each name forwards to libm's, redeclared const: the
   compiler then still combines sin and cos of one value into sincos, turns
   pow(x, 2.0) into x * x and folds constant arguments. Since gcc 16, gcc
   turns pow(x, 2.0) into x * x only without -fmath-errno (the call would
   set errno on overflow), so under gcc pow squares a constant 2 itself;
   that is the only one of gcc's folds that errno holds back. Elsewhere the
   name forwards to libm. */
#if defined(__clang__) && !defined(__APPLE__) && !defined(__TINYC__)
#define K_LIBM_SYM2(p, f) #p #f
#define K_LIBM_SYM(p, f) K_LIBM_SYM2(p, f)
#define K_LIBM
#define K_LIBM1(f) __asm__(K_LIBM_SYM(__USER_LABEL_PREFIX__, f)) __attribute__((const));
#define K_LIBM2(f) K_LIBM1(f)
#define K_LIBM_POW(f) K_LIBM1(f)
#elif defined(__GNUC__) && !defined(__TINYC__)
__attribute__((const)) double sin(double), cos(double), tan(double), asin(double), acos(double),
    atan(double), atan2(double, double), exp(double), log(double), log2(double), log10(double),
    pow(double, double), hypot(double, double), cbrt(double), exp2(double), expm1(double),
    log1p(double), sinh(double), cosh(double), tanh(double);
__attribute__((const)) float sinf(float), cosf(float), tanf(float), asinf(float), acosf(float),
    atanf(float), atan2f(float, float), expf(float), logf(float), log2f(float), log10f(float),
    powf(float, float), hypotf(float, float), cbrtf(float), exp2f(float), expm1f(float),
    log1pf(float), sinhf(float), coshf(float), tanhf(float);
#define K_LIBM static inline
#define K_LIBM1(f) { return f(x); }
#define K_LIBM2(f) { return f(x, y); }
#define K_LIBM_POW(f) { return __builtin_constant_p(y) && y == 2 ? x * x : f(x, y); }
#else
#define K_LIBM static
#define K_LIBM1(f) { return f(x); }
#define K_LIBM2(f) { return f(x, y); }
#define K_LIBM_POW(f) K_LIBM2(f)
#endif
K_LIBM double k_sin(double x) K_LIBM1(sin)
K_LIBM double k_cos(double x) K_LIBM1(cos)
K_LIBM double k_tan(double x) K_LIBM1(tan)
K_LIBM double k_asin(double x) K_LIBM1(asin)
K_LIBM double k_acos(double x) K_LIBM1(acos)
K_LIBM double k_atan(double x) K_LIBM1(atan)
K_LIBM double k_atan2(double x, double y) K_LIBM2(atan2)
K_LIBM double k_exp(double x) K_LIBM1(exp)
K_LIBM double k_log(double x) K_LIBM1(log)
K_LIBM double k_log2(double x) K_LIBM1(log2)
K_LIBM double k_log10(double x) K_LIBM1(log10)
K_LIBM double k_pow(double x, double y) K_LIBM_POW(pow)
K_LIBM double k_hypot(double x, double y) K_LIBM2(hypot)
K_LIBM double k_cbrt(double x) K_LIBM1(cbrt)
K_LIBM double k_exp2(double x) K_LIBM1(exp2)
K_LIBM double k_expm1(double x) K_LIBM1(expm1)
K_LIBM double k_log1p(double x) K_LIBM1(log1p)
K_LIBM double k_sinh(double x) K_LIBM1(sinh)
K_LIBM double k_cosh(double x) K_LIBM1(cosh)
K_LIBM double k_tanh(double x) K_LIBM1(tanh)
K_LIBM float k_sinf(float x) K_LIBM1(sinf)
K_LIBM float k_cosf(float x) K_LIBM1(cosf)
K_LIBM float k_tanf(float x) K_LIBM1(tanf)
K_LIBM float k_asinf(float x) K_LIBM1(asinf)
K_LIBM float k_acosf(float x) K_LIBM1(acosf)
K_LIBM float k_atanf(float x) K_LIBM1(atanf)
K_LIBM float k_atan2f(float x, float y) K_LIBM2(atan2f)
K_LIBM float k_expf(float x) K_LIBM1(expf)
K_LIBM float k_logf(float x) K_LIBM1(logf)
K_LIBM float k_log2f(float x) K_LIBM1(log2f)
K_LIBM float k_log10f(float x) K_LIBM1(log10f)
K_LIBM float k_powf(float x, float y) K_LIBM_POW(powf)
K_LIBM float k_hypotf(float x, float y) K_LIBM2(hypotf)
K_LIBM float k_cbrtf(float x) K_LIBM1(cbrtf)
K_LIBM float k_exp2f(float x) K_LIBM1(exp2f)
K_LIBM float k_expm1f(float x) K_LIBM1(expm1f)
K_LIBM float k_log1pf(float x) K_LIBM1(log1pf)
K_LIBM float k_sinhf(float x) K_LIBM1(sinhf)
K_LIBM float k_coshf(float x) K_LIBM1(coshf)
K_LIBM float k_tanhf(float x) K_LIBM1(tanhf)

/* std's find_any and find_pair over a slice (k_scan_any, k_scan_pair); a
   set is a pointer to std's ByteSet. */
static int64_t k_find_any(sl_u8 s, const void *set) { return k_scan_any(s.data, s.len, set); }
static int64_t k_find_pair(sl_u8 s, const void *a, int64_t d, const void *b) {
    return k_scan_pair(s.data, s.len, a, d, b);
}

/* std's popcount, clz and ctz (64 for zero): the instruction where the C
   compiler has one, and counting under TinyCC. MSVC's popcount is an
   instruction past x86-64's baseline, which /arch:AVX and up promise. */
#if defined(_MSC_VER) && !defined(__clang__)
#include <intrin.h>
#endif
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
static int64_t k_popcount(uint64_t x) { return __builtin_popcountll(x); }
static int64_t k_clz(uint64_t x) { return x ? __builtin_clzll(x) : 64; }
static int64_t k_ctz(uint64_t x) { return x ? __builtin_ctzll(x) : 64; }
#elif defined(_MSC_VER) && (defined(_M_X64) || defined(_M_ARM64))
static int64_t k_popcount(uint64_t x) {
#if defined(_M_X64) && defined(__AVX__)
    return (int64_t)__popcnt64(x);
#else
    int64_t n = 0;
    while (x) { x &= x - 1; n++; }
    return n;
#endif
}
static int64_t k_clz(uint64_t x) {
    unsigned long i;
    return _BitScanReverse64(&i, x) ? 63 - (int64_t)i : 64;
}
static int64_t k_ctz(uint64_t x) {
    unsigned long i;
    return _BitScanForward64(&i, x) ? (int64_t)i : 64;
}
#else
static int64_t k_popcount(uint64_t x) {
    int64_t n = 0;
    while (x) { x &= x - 1; n++; }
    return n;
}
static int64_t k_clz(uint64_t x) {
    int64_t n = 0;
    if (!x) return 64;
    while (!(x >> 63)) { x <<= 1; n++; }
    return n;
}
static int64_t k_ctz(uint64_t x) {
    int64_t n = 0;
    if (!x) return 64;
    while (!(x & 1)) { x >>= 1; n++; }
    return n;
}
#endif

/* std's rotl, rotr and byte_swap, so each is one instruction rather than an
   idiom the C compiler may or may not recognize: MSVC's intrinsics, GCC's
   and clang's byte-swap builtins, and the rotate idiom both GCC and clang
   turn into rol/ror. Under TinyCC they are plain shifts. The count is taken
   modulo the width, so a negative one turns the other way. */
#if defined(_MSC_VER) && !defined(__clang__)
static uint32_t k_rotl32(uint32_t x, int64_t n) { return _rotl(x, (int)(n & 31)); }
static uint64_t k_rotl64(uint64_t x, int64_t n) { return _rotl64(x, (int)(n & 63)); }
static uint32_t k_rotr32(uint32_t x, int64_t n) { return _rotr(x, (int)(n & 31)); }
static uint64_t k_rotr64(uint64_t x, int64_t n) { return _rotr64(x, (int)(n & 63)); }
#else
static uint32_t k_rotl32(uint32_t x, int64_t n) {
    uint32_t s = (uint32_t)n & 31;
    return (x << s) | (x >> (-s & 31));
}
static uint64_t k_rotl64(uint64_t x, int64_t n) {
    uint32_t s = (uint32_t)n & 63;
    return (x << s) | (x >> (-s & 63));
}
static uint32_t k_rotr32(uint32_t x, int64_t n) {
    uint32_t s = (uint32_t)n & 31;
    return (x >> s) | (x << (-s & 31));
}
static uint64_t k_rotr64(uint64_t x, int64_t n) {
    uint32_t s = (uint32_t)n & 63;
    return (x >> s) | (x << (-s & 63));
}
#endif
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
static uint16_t k_byte_swap16(uint16_t x) { return __builtin_bswap16(x); }
static uint32_t k_byte_swap32(uint32_t x) { return __builtin_bswap32(x); }
static uint64_t k_byte_swap64(uint64_t x) { return __builtin_bswap64(x); }
#elif defined(_MSC_VER)
static uint16_t k_byte_swap16(uint16_t x) { return _byteswap_ushort(x); }
static uint32_t k_byte_swap32(uint32_t x) { return _byteswap_ulong(x); }
static uint64_t k_byte_swap64(uint64_t x) { return _byteswap_uint64(x); }
#else
static uint16_t k_byte_swap16(uint16_t x) { return (uint16_t)((x << 8) | (x >> 8)); }
static uint32_t k_byte_swap32(uint32_t x) {
    return (x << 24) | ((x & 0xFF00) << 8) | ((x >> 8) & 0xFF00) | (x >> 24);
}
static uint64_t k_byte_swap64(uint64_t x) {
    return ((uint64_t)k_byte_swap32((uint32_t)x) << 32) | k_byte_swap32((uint32_t)(x >> 32));
}
#endif

/* Wide 64x64->128 multiply and carry/borrow u64 primitives for big-integer
   and cryptography hot loops, plus constant-time comparison/selection and
   non-elidable zeroization. */
#if defined(__SIZEOF_INT128__) && !defined(__TINYC__)
static inline uint64_t k_mul_wide_u64(uint64_t a, uint64_t b, uint64_t *hi) {
    __uint128_t p = (__uint128_t)a * (__uint128_t)b;
    *hi = (uint64_t)(p >> 64);
    return (uint64_t)p;
}
static inline uint64_t k_add_carry_u64(uint64_t a, uint64_t b, uint64_t carry_in, uint64_t *carry_out) {
    __uint128_t s = (__uint128_t)a + (__uint128_t)b + (__uint128_t)(carry_in ? 1u : 0u);
    *carry_out = (uint64_t)(s >> 64);
    return (uint64_t)s;
}
static inline uint64_t k_sub_borrow_u64(uint64_t a, uint64_t b, uint64_t borrow_in, uint64_t *borrow_out) {
    __uint128_t d = (__uint128_t)a - (__uint128_t)b - (__uint128_t)(borrow_in ? 1u : 0u);
    *borrow_out = (uint64_t)((d >> 127) & 1u);
    return (uint64_t)d;
}
#elif defined(_MSC_VER) && (defined(_M_X64) || defined(_M_ARM64))
static inline uint64_t k_mul_wide_u64(uint64_t a, uint64_t b, uint64_t *hi) {
#if defined(_M_X64)
    return _umul128(a, b, hi);
#else
    *hi = __umulh(a, b);
    return a * b;
#endif
}
static inline uint64_t k_add_carry_u64(uint64_t a, uint64_t b, uint64_t carry_in, uint64_t *carry_out) {
    uint64_t c = carry_in ? 1u : 0u;
    uint64_t s1 = a + b;
    uint64_t c1 = s1 < a ? 1u : 0u;
    uint64_t s2 = s1 + c;
    uint64_t c2 = s2 < s1 ? 1u : 0u;
    *carry_out = c1 + c2;
    return s2;
}
static inline uint64_t k_sub_borrow_u64(uint64_t a, uint64_t b, uint64_t borrow_in, uint64_t *borrow_out) {
    uint64_t br = borrow_in ? 1u : 0u;
    uint64_t d1 = a - b;
    uint64_t b1 = a < b ? 1u : 0u;
    uint64_t d2 = d1 - br;
    uint64_t b2 = d1 < br ? 1u : 0u;
    *borrow_out = b1 + b2;
    return d2;
}
#else
static inline uint64_t k_mul_wide_u64(uint64_t a, uint64_t b, uint64_t *hi) {
    uint64_t a0 = (uint32_t)a, a1 = a >> 32;
    uint64_t b0 = (uint32_t)b, b1 = b >> 32;
    uint64_t p00 = a0 * b0;
    uint64_t p01 = a0 * b1;
    uint64_t p10 = a1 * b0;
    uint64_t p11 = a1 * b1;
    uint64_t mid = (p00 >> 32) + (uint32_t)p01 + (uint32_t)p10;
    *hi = p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);
    return (mid << 32) | (uint32_t)p00;
}
static inline uint64_t k_add_carry_u64(uint64_t a, uint64_t b, uint64_t carry_in, uint64_t *carry_out) {
    uint64_t c = carry_in ? 1u : 0u;
    uint64_t s1 = a + b;
    uint64_t c1 = s1 < a ? 1u : 0u;
    uint64_t s2 = s1 + c;
    uint64_t c2 = s2 < s1 ? 1u : 0u;
    *carry_out = c1 + c2;
    return s2;
}
static inline uint64_t k_sub_borrow_u64(uint64_t a, uint64_t b, uint64_t borrow_in, uint64_t *borrow_out) {
    uint64_t br = borrow_in ? 1u : 0u;
    uint64_t d1 = a - b;
    uint64_t b1 = a < b ? 1u : 0u;
    uint64_t d2 = d1 - br;
    uint64_t b2 = d1 < br ? 1u : 0u;
    *borrow_out = b1 + b2;
    return d2;
}
#endif

#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
#define K_CT_BARRIER_U64(m) __asm__ volatile("" : "+r"(m))
#define K_CT_MEM_BARRIER(p) __asm__ volatile("" : : "r"(p) : "memory")
#elif defined(_MSC_VER)
#include <intrin.h>
#define K_CT_BARRIER_U64(m) do { volatile uint64_t _vm = (m); (m) = _vm; } while (0)
#define K_CT_MEM_BARRIER(p) do { (void)(p); _ReadWriteBarrier(); } while (0)
#else
#define K_CT_BARRIER_U64(m) do { volatile uint64_t _vm = (m); (m) = _vm; } while (0)
#define K_CT_MEM_BARRIER(p) do { (void)(p); } while (0)
#endif

static inline uint8_t k_ct_eq(sl_u8 a, sl_u8 b) {
    if (a.len != b.len) return 0;
    uint64_t diff = 0;
    const volatile uint8_t *pa = (const volatile uint8_t *)a.data;
    const volatile uint8_t *pb = (const volatile uint8_t *)b.data;
    for (int64_t i = 0; i < a.len; i++) {
        diff |= (uint64_t)(pa[i] ^ pb[i]);
    }
    K_CT_BARRIER_U64(diff);
    uint64_t res = 1ull & ((diff - 1ull) >> 63);
    K_CT_BARRIER_U64(res);
    return (uint8_t)res;
}

static inline uint64_t k_ct_select_u64(uint64_t cond, uint64_t a, uint64_t b) {
    uint64_t nz = (cond | (0ull - cond)) >> 63;
    uint64_t mask = 0ull - nz;
    K_CT_BARRIER_U64(mask);
    return (a & mask) | (b & ~mask);
}

static inline void k_secure_zero(sl_u8 buf) {
    if (buf.len > 0) {
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
        memset(buf.data, 0, (size_t)buf.len);
        K_CT_MEM_BARRIER(buf.data);
#else
        volatile uint8_t *p = (volatile uint8_t *)buf.data;
        for (int64_t i = 0; i < buf.len; i++) p[i] = 0;
        K_CT_MEM_BARRIER(p);
#endif
    }
}

#endif  /* K_RUNTIME_OBJECT */

K_API uint8_t k_crypto_aes128_block_hw(sl_u8 rk, sl_u8 src, sl_u8 dst);
K_API uint8_t k_crypto_aes128_ctr_hw(sl_u8 rk, sl_u8 nonce12, uint32_t ctr_init, sl_u8 src, sl_u8 dst);
K_API uint8_t k_crypto_ghash_hw(sl_u8 x16, sl_u8 h16, sl_u8 data);

K_API uint8_t k_os_read_file(sl_u8 path, k_rref out);
K_API uint64_t k_os_reader_open(sl_u8 path);
K_API int64_t k_os_reader_read(uint64_t id, k_rref out, int64_t max);
K_API void k_os_reader_close(uint64_t id);
K_API int64_t k_os_spawn(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                         int64_t timeout_ms);
K_API int32_t k_os_wait(uint64_t id);
K_API void k_os_child_close(uint64_t id);
K_API uint8_t k_os_write_file(sl_u8 path, sl_u8 data);
K_API uint8_t k_os_write_file_atomic(sl_u8 path, sl_u8 data);
K_API uint8_t k_os_append_file(sl_u8 path, sl_u8 data);
K_API uint8_t k_os_file_exists(sl_u8 path);
K_API uint8_t k_os_remove_file(sl_u8 path);
K_API uint8_t k_os_rename_file(sl_u8 from, sl_u8 to);
K_API uint8_t k_os_make_dir(sl_u8 path);
K_API uint8_t k_os_make_dir_exclusive(sl_u8 path);
K_API uint8_t k_os_copy_file(sl_u8 src, sl_u8 dst);
K_API uint8_t k_os_sync_file(sl_u8 path);
K_API uint8_t k_os_is_dir(sl_u8 path);
K_API uint8_t k_os_remove_dir(sl_u8 path);
K_API uint8_t k_os_list_dir(sl_u8 path, k_rref out);
K_API void k_os_write_stdout(sl_u8 s);
K_API void k_os_write_stderr(sl_u8 s);
K_API void k_os_flush_stdout(void);
K_API void k_os_flush_stderr(void);
K_API uint8_t k_os_cwd(k_rref out);
K_API uint8_t k_os_chdir(sl_u8 path);
K_API uint8_t k_os_realpath(sl_u8 path, k_rref out);
K_API uint8_t k_os_temp_dir(k_rref out);
K_API int32_t k_os_stat_kind(sl_u8 path, uint8_t follow_links);
K_API int32_t k_os_stat_mode(sl_u8 path, uint8_t follow_links);
K_API int64_t k_os_stat_size(sl_u8 path, uint8_t follow_links);
K_API int64_t k_os_stat_mtime(sl_u8 path, uint8_t follow_links);
K_API uint8_t k_os_readlink(sl_u8 path, k_rref out);
K_API uint8_t k_os_symlink(sl_u8 target, sl_u8 linkpath);
K_API uint8_t k_os_chmod(sl_u8 path, int32_t mode);
K_API uint8_t k_os_utimes(sl_u8 path, int64_t mtime_sec);
K_API uint8_t k_os_is_tty(int32_t fd);
K_API int32_t k_os_tty_cols(int32_t fd);
K_API uint8_t k_os_enable_vt(int32_t fd);
K_API uint8_t k_os_local_datetime(int32_t *year, uint8_t *month, uint8_t *day, uint8_t *hour, uint8_t *minute, uint8_t *second, uint8_t *weekday, int32_t *nano);
K_API uint8_t k_term_uses_vt_input(void);
K_API uint8_t k_term_is_tty_io(void);
K_API uint8_t k_term_size(int32_t *width, int32_t *height);
K_API uint8_t k_term_pixels(int32_t *width, int32_t *height);
K_API uint8_t k_term_enable_raw(void);
K_API uint8_t k_term_disable_raw(void);
K_API void k_term_set_alt_screen(uint8_t active);
K_API int64_t k_term_raw_generation(void);
K_API void k_term_raw_size(int32_t *width, int32_t *height);
K_API uint8_t k_term_write(sl_u8 bytes);
K_API uint8_t k_term_write_cursor(sl_u8 bytes, int32_t x, int32_t y);
K_API uint8_t k_term_cursor_position(int32_t *x, int32_t *y);
K_API int32_t k_term_read_raw(sl_u8 out, int32_t timeout_ms);
K_API int32_t k_term_read_win_record(int32_t *event_type, int32_t *a, int32_t *b, int32_t *c, int32_t *d, uint32_t *e, uint32_t *f, int32_t *win_left, int32_t *win_top, int32_t timeout_ms);
K_API int32_t k_os_getuid(void);
K_API int32_t k_os_getgid(void);
K_API int32_t k_os_getpid(void);
K_API uint8_t k_os_env_all(k_rref out);
K_API uint8_t k_os_setenv(sl_u8 name, sl_u8 val);
K_API uint8_t k_os_unsetenv(sl_u8 name);
K_API uint8_t k_os_host_os(k_rref out);
K_API uint8_t k_os_host_arch(k_rref out);
K_API uint8_t k_os_hostname(k_rref out);
K_API void k_embed_register(const uint8_t *data, int64_t len);
K_API void k_embed_register_slice(sl_u8 data);
K_API int64_t k_embed_size(void);
K_API uint8_t k_embed_copy(k_rref out);
K_API uint64_t k_provide_fs_push(void);
K_API void k_provide_fs_pop(uint64_t id);
K_API uint8_t k_provide_fs_read(uint64_t id, sl_u8 path, k_rref out);
K_API uint8_t k_provide_fs_write(uint64_t id, sl_u8 path, sl_u8 data, uint8_t append);
K_API uint8_t k_provide_fs_exists(uint64_t id, sl_u8 path);
K_API int64_t k_provide_fs_count(uint64_t id);
K_API uint8_t k_provide_fs_entry(uint64_t id, int64_t idx, k_rref path_out, k_rref data_out);
K_API uint64_t k_provide_clock_push(int64_t initial_ns);
K_API int64_t k_provide_clock_pop(uint64_t id);
K_API int64_t k_provide_clock_now(uint64_t id);
K_API int64_t k_provide_clock_advance(uint64_t id, int64_t delta_ns);
K_API uint64_t k_provide_env_push(void);
K_API void k_provide_env_pop(uint64_t id);
K_API uint8_t k_provide_env_set(uint64_t id, sl_u8 name, sl_u8 val);
K_API uint8_t k_provide_env_get(uint64_t id, sl_u8 name, k_rref out);
K_API uint8_t k_provide_env_unset(uint64_t id, sl_u8 name);
K_API int64_t k_provide_env_count(uint64_t id);
K_API uint8_t k_provide_env_entry(uint64_t id, int64_t idx, k_rref name_out, k_rref val_out);
K_API uint64_t k_provide_rand_push(uint64_t seed);
K_API uint64_t k_provide_rand_pop(uint64_t id);
K_API uint64_t k_provide_rand_state(uint64_t id);
K_API uint64_t k_provide_console_push(void);
K_API void k_provide_console_pop(uint64_t id, k_rref out_dst, k_rref err_dst);
K_API uint64_t k_provide_net_push(void);
K_API uint8_t k_provide_net_add_route(uint64_t id, sl_u8 method, sl_u8 path, int32_t status, sl_u8 content_type, sl_u8 body);
K_API uint8_t k_provide_net_active(void);
K_API int32_t k_provide_net_dispatch(sl_u8 method, sl_u8 path, k_rref ct_out, k_rref body_out);
K_API int64_t k_provide_net_pop(uint64_t id);
K_API int64_t k_os_proc_spawn_ex(sl_u8 argv, sl_u8 cwd, sl_u8 env, uint8_t inherit_env, sl_u8 stdin_data, uint8_t pipe_out, uint8_t pipe_err);
K_API int64_t k_os_proc_spawn_ex_flags(sl_u8 argv, sl_u8 cwd, sl_u8 env, sl_u8 stdin_data, int64_t flags);
K_API int32_t k_os_proc_poll(int64_t id, int32_t timeout_ms);
K_API int64_t k_os_proc_read_out(int64_t id, k_rref out, int64_t max);
K_API int64_t k_os_proc_read_err(int64_t id, k_rref out, int64_t max);
K_API int32_t k_os_proc_wait(int64_t id);
K_API uint8_t k_os_proc_kill(int64_t id, int32_t sig);
K_API void k_os_proc_close(int64_t id);
K_API void k_os_install_cancel_handlers(void);
K_API uint8_t k_os_is_cancelled(void);
K_API void k_os_request_cancel(void);
K_API void k_os_reset_cancel(void);
K_API uint8_t k_os_reload_requested(void);
K_API void k_os_clear_reload(void);
K_API int32_t k_os_last_signal(void);
K_API int32_t k_os_last_error(void);
K_API int32_t k_net_last_error(void);
K_API uint64_t k_os_cancel_wait_open(void);
K_API void k_os_cancel_wait_discard(uint64_t token);
K_API int64_t k_os_cancel_slot_alloc(void);
K_API void k_os_cancel_slot_set(int64_t slot);
K_API uint8_t k_os_cancel_slot_get(int64_t slot);
K_API void k_os_cancel_slot_free(int64_t slot);
K_API void k_os_stdout_lock(void);
K_API void k_os_stdout_unlock(void);
K_API int64_t k_net_connect_unix(sl_u8 path);
K_API int64_t k_net_connect_pipe(sl_u8 path, int32_t timeout_ms);
K_API int64_t k_net_connect_tcp(sl_u8 host, int32_t port, int32_t timeout_ms);
K_API int64_t k_net_listen_tcp(sl_u8 host, int32_t port);
K_API int64_t k_net_bind_udp(sl_u8 host, int32_t port);
K_API int64_t k_net_recvfrom(int64_t handle, k_rref out, int64_t max, k_rref peer_host, int32_t *peer_port, int32_t timeout_ms);
K_API int64_t k_net_recvfrom_some(int64_t handle, k_rref out, int64_t max, k_rref peer_host, int32_t *peer_port);
K_API int64_t k_net_sendto(int64_t handle, sl_u8 data, sl_u8 host, int32_t port);
K_API int64_t k_net_sendto_some(int64_t handle, sl_u8 data, sl_u8 host, int32_t port);
K_API int32_t k_net_local_port(int64_t handle);
K_API uint8_t k_net_local_addr(int64_t handle, k_rref host_out, int32_t *port_out);
K_API uint8_t k_net_peer_addr(int64_t handle, k_rref host_out, int32_t *port_out);
K_API uint8_t k_net_set_nodelay(int64_t handle, uint8_t on);
K_API uint8_t k_net_set_reuseport(int64_t handle, uint8_t on);
K_API int64_t k_net_accept(int64_t listener, int32_t timeout_ms);
K_API int64_t k_net_read(int64_t handle, k_rref out, int64_t max);
K_API int64_t k_net_read_some(int64_t handle, k_rref out, int64_t max);
K_API int64_t k_net_write(int64_t handle, sl_u8 data);
K_API int64_t k_net_write_some(int64_t handle, sl_u8 data);
K_API int32_t k_net_poll_read(int64_t handle, int32_t timeout_ms);
K_API uint8_t k_net_set_timeout(int64_t handle, int32_t read_ms, int32_t write_ms);
K_API uint8_t k_net_shutdown_write(int64_t handle);
K_API void k_net_close(int64_t handle);
K_API uint8_t k_net_outbound_ip(k_rref out);
/* Cancellable async TCP socket tasks (ABI v1 foreign task descriptors). */
K_API uint64_t k_net_accept_task_open(int64_t listener, int32_t timeout_ms);
K_API void k_net_accept_task_discard(uint64_t token);
K_API uint64_t k_net_connect_tcp_task_open(sl_u8 host, int32_t port, int32_t timeout_ms);
K_API void k_net_connect_tcp_task_discard(uint64_t token);
K_API uint64_t k_net_poll_task_open(int64_t handle, int32_t events, int32_t timeout_ms);
K_API void k_net_poll_task_discard(uint64_t token);
K_API uint8_t k_os_read_line(k_rref out);
K_API uint8_t k_os_read_line_noecho(k_rref out);
K_API void k_os_read_stdin(k_rref out);
K_API uint8_t k_os_read_stdin_max(k_rref out, int64_t max);
K_API int64_t k_os_arg_count(void);
K_API void k_os_arg(int64_t i, k_rref out);
K_API uint8_t k_os_getenv(sl_u8 name, k_rref out);
K_API uint8_t k_os_resource_dir(k_rref out);
K_API int64_t k_os_time_ns(void);
K_API int64_t k_os_clock_ns(void);
K_API void k_os_sleep_ms(int64_t ms);
/* Cancellable async timers, subprocesses, and file I/O (ABI v1 foreign tasks). */
K_API uint64_t k_os_timer_open(int64_t ms);
K_API void k_os_timer_discard(uint64_t token);
K_API uint64_t k_os_spawn_task_open(sl_u8 argv, sl_u8 out_path, sl_u8 err_path,
                                    int64_t timeout_ms);
K_API void k_os_spawn_task_discard(uint64_t token);
K_API uint64_t k_os_file_read_open(sl_u8 path);
K_API void k_os_file_read_discard(uint64_t token);
K_API uint8_t k_os_file_buf_take(uint64_t buf_id, k_rref out);
K_API void k_os_file_buf_free(uint64_t buf_id);
K_API uint64_t k_os_file_write_open(sl_u8 path, sl_u8 data, uint8_t atomic);
K_API void k_os_file_write_discard(uint64_t token);
/* Bounded async backpressure channels (stdlib/channel.k, ABI v1 foreign tasks). */
K_API uint64_t k_os_chan_open(int64_t capacity, int64_t max_chunk_bytes);
K_API void k_os_chan_close(uint64_t id);
K_API void k_os_chan_release(uint64_t id);
K_API uint8_t k_os_chan_is_closed(uint64_t id);
K_API int64_t k_os_chan_len(uint64_t id);
K_API int64_t k_os_chan_capacity(uint64_t id);
K_API int32_t k_os_chan_try_send(uint64_t id, sl_u8 data);
K_API int32_t k_os_chan_try_recv(uint64_t id, k_rref out);
K_API uint64_t k_os_chan_send_open(uint64_t id, sl_u8 data);
K_API void k_os_chan_send_discard(uint64_t token);
K_API uint64_t k_os_chan_wait_open(uint64_t id, int32_t kind);
K_API void k_os_chan_wait_discard(uint64_t token);
K_API uint64_t k_os_random_u64(void);
K_API uint8_t k_os_random_bytes(sl_u8 out);
/* os.trim_memory: discards unused complete pages of this thread program's
   data stacks. Defined with the region registry it walks (runtime_impl.h),
   but declared here like the other os primitives, so that no prototype is
   emitted for it. For generated code only, whose callers write back their
   cached tops first; C called from K must not call it. 0 means an OS
   request failed; a top outside its region panics. */
K_API uint8_t k_trim_memory(void);
/* The shortest digits of a finite double, by magnitude: the ones print
   writes (runtime_impl.h's k_float_digits), into dig, which holds at least
   17. Their count, and in *point the power of ten they are a fraction of:
   they spell 0.d1 d2 ... * 10^*point. 0 for zero, NaN and the infinities.
   Behind std's float_text::shortest_digits, for json's format_number. */
K_API int64_t k_f64_digits(double x, sl_u8 dig, int64_t *point);
/* std's slice_pool (stdlib/slice_pool_internal.k) keeps its freelist in
   a checked copy of the runtime's span tree (runtime_os.h): `nodes` is a
   node[>..] of K_SPAN_NODE-byte nodes, and `tree` its header, a field
   beside it. A corrupt tree is reported at `at`, where the program called
   slice_pool (SFunction::takesloc). */
K_API int64_t k_slice_pool_place(k_rref nodes, void *tree, int64_t len, int64_t cnt,
                                   const k_loc *at);
K_API void k_slice_pool_free(k_rref nodes, void *tree, int64_t idx, int64_t cnt,
                               const k_loc *at);
K_API int64_t k_slice_pool_regrow(k_rref nodes, void *tree, int64_t len, int64_t idx,
                                    int64_t ol, int64_t cnt, const k_loc *at);
/* slice_pool's trim: discards the complete pages inside every free span of
   `items`, elements of `elem` bytes; 0 means an OS request failed. */
K_API uint8_t k_slice_pool_trim(k_rref nodes, void *tree, sl_u8 items, int64_t elem,
                                  const k_loc *at);
/* Typed C -> K callback thread/re-entry gates and cross-thread bridge (stdlib/ffi.k). */
K_API void k_cb_bind_thread(void);
K_API uint8_t k_cb_is_owner_thread(void);
K_API uint64_t k_cb_host_api_ptr(void);
K_API uint64_t k_cb_gate_open(int32_t policy, int32_t max_depth);
K_API void k_cb_gate_close(uint64_t token);
K_API uint64_t k_cb_gate_id(uint64_t token);
K_API int32_t k_cb_gate_enter(uint64_t gate_id);
K_API void k_cb_gate_leave(uint64_t gate_id);
K_API int32_t k_cb_gate_depth(uint64_t token);
K_API int32_t k_cb_gate_rejected_thread(uint64_t token);
K_API int32_t k_cb_gate_rejected_reentry(uint64_t token);
K_API uint64_t k_cb_bridge_open(int64_t capacity);
K_API void k_cb_bridge_close(uint64_t id);
K_API void k_cb_bridge_release(uint64_t id);
K_API int32_t k_cb_bridge_post(uint64_t id, int32_t tag, const void *data, int64_t len);
K_API int32_t k_cb_bridge_try_recv(uint64_t id, int32_t *out_tag, k_rref out);
K_API uint64_t k_cb_bridge_wait_open(uint64_t id);
K_API void k_cb_bridge_wait_discard(uint64_t token);
/* Systems FFI: dynamic loading, mutex/cond, and atomics (stdlib/ffi.k). */
K_API uint64_t k_ffi_dlopen(sl_u8 path);
K_API uint64_t k_ffi_dlopen_global(sl_u8 path);
K_API uint64_t k_ffi_dlsym(uint64_t handle, sl_u8 sym);
K_API void k_ffi_dlclose(uint64_t handle);
K_API void k_ffi_dlerror(k_rref out);
K_API uint64_t k_ffi_mutex_new(void);
K_API void k_ffi_mutex_lock(uint64_t mu);
K_API void k_ffi_mutex_unlock(uint64_t mu);
K_API void k_ffi_mutex_free(uint64_t mu);
K_API uint64_t k_ffi_cond_new(void);
K_API void k_ffi_cond_wait(uint64_t cv, uint64_t mu);
K_API uint8_t k_ffi_cond_timedwait_ms(uint64_t cv, uint64_t mu, int64_t ms);
K_API void k_ffi_cond_signal(uint64_t cv);
K_API void k_ffi_cond_broadcast(uint64_t cv);
K_API void k_ffi_cond_free(uint64_t cv);
K_API int64_t k_ffi_atomic_load_i64(uint64_t p);
K_API void k_ffi_atomic_store_i64(uint64_t p, int64_t v);
K_API int64_t k_ffi_atomic_add_i64(uint64_t p, int64_t delta);
K_API uint8_t k_ffi_atomic_cas_i64(uint64_t p, int64_t expected, int64_t desired);
K_API uint64_t k_ffi_thread_spawn_raw(uint64_t fn_ptr, uint64_t arg);
K_API void k_ffi_thread_join_raw(uint64_t handle);
K_API void k_ffi_thread_detach_raw(uint64_t handle);
K_API uint64_t k_ffi_thread_id(void);
K_API uint64_t k_ffi_fs_type_magic(sl_u8 path);
/* Raw OS socket primitives for C-ABI networking providers (stdlib/net.k). */
K_API uint8_t k_net_raw_valid(uint64_t raw);
K_API uint8_t k_net_raw_open(uint64_t raw);
K_API void k_net_raw_close(uint64_t raw);
K_API void k_net_raw_shutdown_read(uint64_t raw);
K_API uint8_t k_net_raw_shutdown_write(uint64_t raw);
K_API uint8_t k_net_raw_set_nonblock(uint64_t raw, uint8_t on);
K_API uint8_t k_net_raw_set_nodelay(uint64_t raw, uint8_t on);
K_API uint8_t k_net_raw_set_abortive(uint64_t raw);
K_API uint64_t k_net_raw_listen_loopback(int32_t port, int32_t backlog, uint32_t *out_port);
K_API uint64_t k_net_raw_accept(uint64_t raw_listener, int32_t *out_retry);
K_API uint64_t k_net_raw_connect_loopback(int32_t port);
K_API int32_t k_net_raw_poll(uint64_t raw, int32_t events, int32_t timeout_ms, int32_t *out_eintr);
K_API int32_t k_net_raw_recv(uint64_t raw, uint64_t dst, int32_t cap, uint8_t peek, int32_t *out_err);
K_API int32_t k_net_raw_send(uint64_t raw, uint64_t src, int32_t len, int32_t *out_err);
K_API uint64_t k_net_cancelable_new(void);
K_API void k_net_cancelable_interrupt(uint64_t cr, uint64_t raw);
K_API int32_t k_net_cancelable_read(uint64_t cr, uint64_t raw, uint64_t dst, int32_t cap, int32_t *out_err);
K_API void k_net_cancelable_free(uint64_t cr);
K_API int32_t k_net_raw_errno(int32_t kind);
/* Hardware-accelerated SHA-256 block compression (stdlib/crypto.k). */
K_API void k_crypto_sha256_blocks(sl_u8 state32, sl_u8 data);
/* Native RFC 1951 / RFC 1952 Gzip / Deflate (stdlib/compress/gzip.k). */
K_API uint8_t k_gzip_compress(sl_u8 src, int32_t level, k_rref out);
K_API int64_t k_gzip_decompress(sl_u8 src, int64_t max_output, k_rref out);
/* Thread-safe atomics & wakeable cancellation tokens (stdlib/sync.k). */
K_API uint64_t k_sync_atomic_new(int64_t init);
K_API int64_t k_sync_atomic_load(uint64_t h);
K_API void k_sync_atomic_store(uint64_t h, int64_t v);
K_API int64_t k_sync_atomic_fetch_add(uint64_t h, int64_t delta);
K_API uint8_t k_sync_atomic_cas(uint64_t h, int64_t expected, int64_t desired);
K_API void k_sync_atomic_free(uint64_t h);
K_API uint64_t k_sync_cancel_new(void);
K_API uint64_t k_sync_cancel_clone(uint64_t tok);
K_API void k_sync_cancel_trigger(uint64_t tok);
K_API uint8_t k_sync_cancel_is_canceled(uint64_t tok);
K_API void k_sync_cancel_mark_done(uint64_t tok);
K_API uint8_t k_sync_cancel_wait_done(uint64_t tok, int64_t timeout_ms);
K_API int64_t k_sync_cancel_poll_fd(uint64_t tok);
K_API void k_sync_cancel_release(uint64_t tok);
/* System facts, non-following lstat/read_dir & Apple GPU probe (stdlib/os.k, stdlib/sys.k). */
K_API uint8_t k_os_uname_release(k_rref out);
K_API int64_t k_os_cpu_count(void);
K_API uint8_t k_os_cpu_brand(k_rref out);
K_API int64_t k_os_mem_total_bytes(void);
K_API int64_t k_os_mem_available_bytes(void);
K_API uint8_t k_os_disk_stats(sl_u8 path, int64_t *total_out, int64_t *avail_out);
K_API uint8_t k_os_host_uuid(k_rref out);
K_API uint8_t k_os_lstat(sl_u8 path, int32_t *kind_out, int32_t *mode_out, int64_t *size_out, int64_t *mtime_out);
K_API uint8_t k_os_read_dir_typed(sl_u8 path, k_rref out);
K_API uint8_t k_os_sysctl_u64(sl_u8 name, uint64_t *out_val);
K_API uint8_t k_os_sysctl_str(sl_u8 name, k_rref out);
K_API int64_t k_sys_apple_gpu_wired_limit_mb(void);
/* DNS-first IP resolution, numeric-IP connect, multi-fd cancel poll, abortive close (stdlib/net.k). */
K_API uint8_t k_net_resolve(sl_u8 host, k_rref out);
K_API int64_t k_net_connect_ip(sl_u8 ip, int32_t port, int32_t timeout_ms, int64_t cancel_fd);
K_API int32_t k_net_poll_multi(int64_t sock_h, int32_t events, int64_t cancel_h, int64_t peer_h, int32_t timeout_ms);
K_API void k_net_close_abort(int64_t handle);
/* Native TLS 1.2 / 1.3 client & server transport (stdlib/tls.k, stdlib/http/client.k). */
K_API uint64_t k_tls_client_open(int64_t sock_h, sl_u8 server_name, sl_u8 ca_file, sl_u8 cert_file, sl_u8 key_file, uint8_t verify_peer);
K_API uint64_t k_tls_server_open(int64_t sock_h, sl_u8 cert_file, sl_u8 key_file, sl_u8 client_ca_file, uint8_t require_client_cert);
K_API int32_t k_tls_handshake_step(uint64_t h);
K_API int64_t k_tls_read_some(uint64_t h, k_rref out, int64_t max);
K_API int64_t k_tls_write_some(uint64_t h, sl_u8 data);
K_API int32_t k_tls_pending(uint64_t h);
K_API void k_tls_last_error(uint64_t h, k_rref out);
K_API void k_tls_close(uint64_t h, uint8_t abortive);
/* GA-2/GA-3: OS root CA bundle loader, CPU sampling profiler, memory snapshot, backtrace. */
K_API uint8_t k_os_load_system_roots(k_rref out);
K_API uint8_t k_prof_start(int32_t hz);
K_API uint8_t k_prof_stop(k_rref out);
K_API uint8_t k_rt_mem_snapshot(k_rref out);
K_API uint8_t k_rt_backtrace(k_rref out);
