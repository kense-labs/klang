/* Imported C header ABI verification fixture.
   Verifies compile-time sizeof and offsetof parity between C structs and
   K's packed/padded records across native compilers and TinyCC JIT, while
   calling the C implementation directly across the C ABI boundary. */
#ifndef PKG_HEADER_ABI_H
#define PKG_HEADER_ABI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint8_t tag;
    uint8_t _pad0[3];
    int32_t count;
    double weight;
} abi_record_t;

typedef struct {
    abi_record_t head;
    int16_t flags;
    uint8_t _pad1[2];
    int32_t values[3];
} abi_nested_t;

typedef struct {
    uint64_t token;
} abi_handle_t;

typedef struct {
    uint8_t tag;
    const abi_record_t *ptr;
} abi_padded_ptr_t;

/* K packs slices { T *data; int64_t len; } with 1-byte alignment so
   32-bit WASI has sizeof == 12 (offsetof(len) == 4) and 64-bit native
   has sizeof == 16 (offsetof(len) == 8). */
#pragma pack(push, 1)
typedef struct {
    const uint8_t *data;
    int64_t len;
} abi_bytes_t;

typedef struct {
    int32_t *data;
    int64_t len;
} abi_i32_slice_t;

typedef struct {
    uint8_t tag;
    uint8_t _pad[sizeof(void *) - 1];
    abi_bytes_t view;
} abi_padded_slice_t;
#pragma pack(pop)

#ifndef K_API
abi_record_t abi_make_record(uint8_t tag, int32_t count, double weight);
int32_t abi_check_nested(abi_nested_t n, int64_t *out_sum);
int32_t abi_check_record_ref(const abi_record_t *r);
int64_t abi_transform_slice(abi_bytes_t label, abi_i32_slice_t items);
abi_handle_t abi_handle_open(int32_t value);
int32_t abi_handle_read(abi_handle_t h);
void abi_handle_close(abi_handle_t h);
int32_t abi_handle_opened(void);
int32_t abi_handle_closed(void);
#else
/* Inside K-generated C, verify exact byte layout parity against the C header
   across both 64-bit native targets and 32-bit WASI (wasm32-wasip1). */
#define ABI_STATIC_CHECK(name, cond) typedef char abi_check_##name[(cond) ? 1 : -1]
ABI_STATIC_CHECK(record_size, sizeof(Record_g) == sizeof(abi_record_t));
ABI_STATIC_CHECK(record_tag, offsetof(Record_g, tag_g) == offsetof(abi_record_t, tag));
ABI_STATIC_CHECK(record_count, offsetof(Record_g, count_g) == offsetof(abi_record_t, count));
ABI_STATIC_CHECK(record_weight, offsetof(Record_g, weight_g) == offsetof(abi_record_t, weight));
ABI_STATIC_CHECK(nested_size, sizeof(Nested_g) == sizeof(abi_nested_t));
ABI_STATIC_CHECK(nested_head, offsetof(Nested_g, head_g) == offsetof(abi_nested_t, head));
ABI_STATIC_CHECK(nested_flags, offsetof(Nested_g, flags_g) == offsetof(abi_nested_t, flags));
ABI_STATIC_CHECK(nested_values, offsetof(Nested_g, values_g) == offsetof(abi_nested_t, values));
ABI_STATIC_CHECK(handle_size, sizeof(AbiHandle_g) == sizeof(abi_handle_t));
ABI_STATIC_CHECK(handle_token, offsetof(AbiHandle_g, token_g) == offsetof(abi_handle_t, token));
ABI_STATIC_CHECK(bytes_size, sizeof(sl_u8) == sizeof(abi_bytes_t));
ABI_STATIC_CHECK(bytes_len_off, offsetof(sl_u8, len) == sizeof(void *));
ABI_STATIC_CHECK(bytes_packed, sizeof(sl_u8) == sizeof(void *) + sizeof(int64_t));
ABI_STATIC_CHECK(i32_slice_size, sizeof(sl_i32) == sizeof(abi_i32_slice_t));
ABI_STATIC_CHECK(i32_slice_len_off, offsetof(sl_i32, len) == sizeof(void *));
ABI_STATIC_CHECK(rref_size, sizeof(k_rref) == 2 * sizeof(void *));
ABI_STATIC_CHECK(rref_stk_off, offsetof(k_rref, stk) == sizeof(void *));
ABI_STATIC_CHECK(padded_ptr_size, sizeof(PaddedPtr_g) == sizeof(abi_padded_ptr_t));
ABI_STATIC_CHECK(padded_ptr_tag, offsetof(PaddedPtr_g, tag_g) == offsetof(abi_padded_ptr_t, tag));
ABI_STATIC_CHECK(padded_ptr_off, offsetof(PaddedPtr_g, ptr_g) == offsetof(abi_padded_ptr_t, ptr));
ABI_STATIC_CHECK(padded_slice_size, sizeof(PaddedSlice_g) == sizeof(abi_padded_slice_t));
ABI_STATIC_CHECK(padded_slice_tag, offsetof(PaddedSlice_g, tag_g) == offsetof(abi_padded_slice_t, tag));
ABI_STATIC_CHECK(padded_slice_view, offsetof(PaddedSlice_g, view_g) == offsetof(abi_padded_slice_t, view));
#ifdef __wasm32__
ABI_STATIC_CHECK(wasi_ptr_size, sizeof(void *) == 4);
ABI_STATIC_CHECK(wasi_bytes_size, sizeof(sl_u8) == 12);
ABI_STATIC_CHECK(wasi_bytes_len_off, offsetof(sl_u8, len) == 4);
ABI_STATIC_CHECK(wasi_i32_slice_size, sizeof(sl_i32) == 12);
ABI_STATIC_CHECK(wasi_rref_size, sizeof(k_rref) == 8);
ABI_STATIC_CHECK(wasi_padded_ptr_size, sizeof(PaddedPtr_g) == 8);
ABI_STATIC_CHECK(wasi_padded_ptr_off, offsetof(PaddedPtr_g, ptr_g) == 4);
ABI_STATIC_CHECK(wasi_padded_slice_size, sizeof(PaddedSlice_g) == 16);
ABI_STATIC_CHECK(wasi_padded_slice_off, offsetof(PaddedSlice_g, view_g) == 4);
#endif
#endif

#endif
