#include "pkg_header_abi.h"
#include <stdlib.h>

static int32_t g_opened = 0;
static int32_t g_closed = 0;

abi_record_t abi_make_record(uint8_t tag, int32_t count, double weight) {
    abi_record_t r;
    r.tag = tag;
    r._pad0[0] = r._pad0[1] = r._pad0[2] = 0;
    r.count = count;
    r.weight = weight;
    return r;
}

int32_t abi_check_nested(abi_nested_t n, int64_t *out_sum) {
    int64_t sum = (int64_t)n.head.tag + (int64_t)n.head.count + (int64_t)n.flags;
    for (int i = 0; i < 3; i++) sum += n.values[i];
    if (out_sum) *out_sum = sum;
    return n.head.weight == 2.5 ? 1 : 0;
}

int32_t abi_check_record_ref(const abi_record_t *r) {
    return r ? (int32_t)r->tag + r->count : -1;
}

int64_t abi_transform_slice(abi_bytes_t label, abi_i32_slice_t items) {
    int64_t acc = label.len;
    for (int64_t i = 0; i < items.len; i++) {
        items.data[i] *= 2;
        acc += items.data[i];
    }
    return acc;
}

abi_handle_t abi_handle_open(int32_t value) {
    abi_handle_t h = { 0 };
    int32_t *p = (int32_t *)malloc(sizeof *p);
    if (p) {
        *p = value;
        h.token = (uint64_t)(uintptr_t)p;
        g_opened++;
    }
    return h;
}

int32_t abi_handle_read(abi_handle_t h) {
    return h.token ? *(int32_t *)(uintptr_t)h.token : -1;
}

void abi_handle_close(abi_handle_t h) {
    g_closed++;
    if (h.token) free((void *)(uintptr_t)h.token);
}

int32_t abi_handle_opened(void) { return g_opened; }
int32_t abi_handle_closed(void) { return g_closed; }
