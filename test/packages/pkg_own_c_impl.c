/* The C side of pkg_own_c.k, compiled from its sidecar. A slice crosses
   as a data pointer and a length (spec 7.10). */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct { const uint8_t *data; int64_t len; } own_c_bytes;

int32_t own_c_sum(int32_t a, int32_t b) { return (a + b) * OWN_C_SCALE; }

int64_t own_c_count(own_c_bytes s, uint8_t c) {
    int64_t n = 0;
    for (int64_t i = 0; i < s.len; i++) n += s.data[i] == c;
    return n;
}

typedef struct { uint64_t token; } own_c_task;

own_c_task own_c_task_roundtrip(own_c_task task) {
    /* An erased task token points to an aligned header whose first field
       is its vtable. C may hand the still-owned task back to K. */
    uintptr_t addr = (uintptr_t)task.token;
    if (!addr || addr % _Alignof(void *) != 0) abort();
    const void *vtable;
    memcpy(&vtable, (const void *)addr, sizeof vtable);
    if (!vtable) abort();
    return task;
}
