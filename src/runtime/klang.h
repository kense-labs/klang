/* klang.h -- for C compiled on its own, a package's or a program's sidecar
   C (docs/packages.md): the K values an extern fn hands it that C
   cannot spell from the layouts alone (spec §7.10, C.2). A `T[>..]&`
   parameter arrives as a k_rref, the resizable's header and its data
   stack. C may write its elements and append whole ones at the stack's
   top, moving the top and the header's count together, as k_bld_append
   does for the bytes of a `u8[>..]&`; nothing else of it is C's to touch.

   The compiler writes this header beside every native part it builds and
   puts it on that part's include path, `#include "klang.h"`, and builds
   the part again whenever the header changes. The generated program
   defines all of it itself (runtime.h, runtime_ext.h), and K_H with
   it, so an --include header may include this one too. */

#ifndef K_H
#define K_H

#include <stdint.h>
#include <string.h>

typedef struct {
    uint8_t *top;
#ifdef __wasi__
    /* Bounds maintained by the K runtime. */
    uint8_t *base;
    size_t usable;
#endif
} k_stack;

#pragma pack(push, 1)
typedef struct { uint8_t *base; int64_t len; } k_rhdr;
typedef struct { k_rhdr *hdr; k_stack *stk; } k_rref;
#pragma pack(pop)

/* Appends n bytes to the u8[>..] a builder reference points at: the
   resizable's elements top its stack, so the bytes go at the stack top and
   the header's count grows. */
static inline void k_bld_append(k_rref b, const void *p, int64_t n) {
    if (n <= 0) return;
#ifdef _WIN32
    if (n > 16) {
        volatile uint8_t *d = (volatile uint8_t *)b.stk->top;
        for (int64_t i = 0; i < n; i += 4096) d[i] = d[i];
        d[n - 1] = d[n - 1];
    }
#endif
    memcpy(b.stk->top, p, (size_t)n);
    b.stk->top += n;
    b.hdr->len += n;
}

/* C -> K callback thread-affinity and re-entry policy (M1 callback ABI).
   K data stacks belong to the owning K host thread. Synchronous C -> K
   callbacks must run on that thread and honor the gate's re-entry policy;
   foreign OS threads marshal events via `bridge_post` into K's driving thread. */
enum {
    K_CB_OK = 0,
    K_CB_ERR_WRONG_THREAD = -1,
    K_CB_ERR_REENTRANT = -2,
    K_CB_ERR_DEPTH_LIMIT = -3,
    K_CB_ERR_INVALID = -4
};

enum {
    K_CB_POLICY_SAME_THREAD_NONREENTRANT = 0,
    K_CB_POLICY_SAME_THREAD_REENTRANT = 1
};

#define K_CB_HOST_API_VERSION 1
typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    int32_t (*gate_enter)(uint64_t gate_id);
    void    (*gate_leave)(uint64_t gate_id);
    uint8_t (*is_owner_thread)(void);
    int32_t (*bridge_post)(uint64_t bridge_id, int32_t tag, const void *data, int64_t len);
} k_cb_host_api;

#endif
