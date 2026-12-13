/* CBMC bounded model check for K v0.6.0 optimizations:
 * 1. k_os_read_fd single-fstat bulk read loop bounds & pointer safety
 * 2. opt_promote_cycle_inline depth-1 acyclic DAG invariant over arbitrary 4-node graphs
 * Planted mutants (-DMUTANT_READ_OVERFLOW, -DMUTANT_CYCLE) prove assertions fire.
 */
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

extern unsigned int nondet_uint(void);
extern int nondet_int(void);
extern size_t nondet_size(void);
extern bool nondet_bool(void);

/* 1. Model k_os_read_fd (src/runtime/runtime_os.h) bounds safety */
static void check_k_os_read_fd(void) {
    enum { BLOCK = 4, INITIAL = 8, MAX_ROOM = 20 };
    size_t room = nondet_size();
    __CPROVER_assume(room <= MAX_ROOM);

    size_t init_room = room;
    size_t top = 0;
    size_t hdr_len = 0;
    size_t chunk = room >= INITIAL ? INITIAL : BLOCK;

    bool is_reg = nondet_bool();
    size_t st_size = nondet_size();
    __CPROVER_assume(st_size <= 64);

    if (room >= BLOCK && is_reg && st_size > 0) {
        chunk = st_size < 32 ? st_size : 32;
    }

    int first = 1;
    int steps = 0;
    while (room >= BLOCK && steps < 4) {
        steps++;
#ifdef MUTANT_READ_OVERFLOW
        size_t req = chunk; /* Planted mutant: omits room clamp! */
#else
        size_t req = room < chunk ? room : chunk;
#endif
        assert(top + req <= init_room);
        size_t n = nondet_size();
        __CPROVER_assume(n <= req);
        if (n == 0) break;
        top += n;
        hdr_len += n;
        room -= n;
        assert(top == hdr_len);
        assert(top + room == init_room);
        if (first) {
            first = 0;
            chunk = BLOCK;
        }
    }
    assert(top <= init_room);
    assert(hdr_len == top);
}

/* 2. Model opt_promote_cycle_inline (src/k/compiler/opt.k) depth-1 DAG acyclicity */
static void check_cycle_inline_acyclic(void) {
    enum { N = 4 };
    bool live[N], incycle[N], self_rec[N], cinline[N], pinned[N];
    int sole_caller[N];

    for (int i = 0; i < N; i++) {
        live[i] = nondet_bool();
        incycle[i] = nondet_bool();
        self_rec[i] = nondet_bool();
        cinline[i] = false;
        pinned[i] = false;
        sole_caller[i] = nondet_int();
        __CPROVER_assume(sole_caller[i] >= -1 && sole_caller[i] < N);
    }

    for (int si = 0; si < N; si++) {
        if (live[si] && incycle[si] && !cinline[si] && !self_rec[si]
#ifndef MUTANT_CYCLE
            && !pinned[si]
#endif
        ) {
            int caller = sole_caller[si];
            if (caller >= 0 && caller < N && caller != si && !cinline[caller]) {
                cinline[si] = true;
                pinned[caller] = true;
            }
        }
    }

    /* Theorem: NO inlined function can inline into another inlined function (depth <= 1, zero cycles!). */
    for (int i = 0; i < N; i++) {
        if (cinline[i]) {
            int c = sole_caller[i];
            assert(c >= 0 && c < N && c != i);
            assert(!cinline[c]);
        }
    }
}

int main(void) {
    check_k_os_read_fd();
    check_cycle_inline_acyclic();
    return 0;
}
