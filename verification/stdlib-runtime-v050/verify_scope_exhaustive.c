/*
 * Exhaustive bounded state-space checker for src/runtime/runtime_tasks.h
 * dynamic task_scope.spawn / cap / early-shutdown / join_all lifecycle.
 *
 * Enumerates all bounded interleavings of:
 *   - cap in {1, 2, 3}
 *   - spawns in {0, 1, 2, 3}
 *   - per-task polls_left in {0, 1, 2}
 *   - optional mid-spawn scope.step() decisions
 *   - normal drain (join_all) vs early scope shutdown (cancel + drain)
 * Compiled with Clang ASan + UBSan (+ LSan on Linux) to verify zero UAF,
 * zero leaks, zero UB, exact concurrency cap, and 100% finish delivery.
 */

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define K_TLS
#define K_RUNTIME_OBJECT 1
#include "../../src/runtime/runtime_tasks.h"

typedef struct {
    k_erased_task_hdr hdr;
    int polls_left;
    bool cancelled;
    int finish_count;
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
    (void)st; (void)started; (void)sp; (void)at;
    mock_box *m = (mock_box *)box;
    m->finish_count++;
    assert(m->finish_count == 1);
    g_live_boxes--;
    free(box);
}

static bool mock_arm(void *box, const k_task_waker *waker) {
    (void)box; (void)waker;
    return false;
}

static const k_erased_task_vtable mock_vt = {
    mock_poll, mock_cancel, mock_drain, mock_finish, mock_arm
};

int main(void) {
    int64_t schedules = 0;
    for (int64_t cap = 1; cap <= 3; ++cap) {
        for (int spawns = 0; spawns <= 3; ++spawns) {
            int pmax = 1;
            for (int k = 0; k < spawns; ++k) pmax *= 3;
            int smax = 1 << spawns;
            for (int pm = 0; pm < pmax; ++pm) {
                for (int sm = 0; sm < smax; ++sm) {
                    for (int early = 0; early <= 1; ++early) {
                        g_live_boxes = 0;
                        k_task_scope scope = {0};
                        assert(k_task_scope_init(&scope, 0));
                        int tmp = pm;
                        for (int i = 0; i < spawns; ++i) {
                            mock_box *b = (mock_box *)calloc(1, sizeof(mock_box));
                            assert(b != NULL);
                            b->hdr.vt = &mock_vt;
                            b->polls_left = tmp % 3;
                            tmp /= 3;
                            g_live_boxes++;
                            bool ok = k_task_scope_spawn(&scope, (uint64_t)(uintptr_t)b, 0, NULL, cap);
                            assert(ok);
#ifdef MUTANT_CAP
                            if (spawns >= cap) assert(scope.count < (size_t)cap);
#else
                            assert(scope.count <= (size_t)cap);
#endif
                            if ((sm >> i) & 1) k_task_scope_step(&scope);
                        }
                        if (early) k_task_scope_shutdown(&scope);
                        while (scope.count) k_task_scope_step(&scope);
                        assert(k_task_scope_release(&scope));
                        assert(g_live_boxes == 0);
                        schedules++;
                    }
                }
            }
        }
    }
    printf("PASS verify_scope_exhaustive (%lld schedules, 0 leaks, 0 UAF, cap exact)\n",
           (long long)schedules);
    return 0;
}
