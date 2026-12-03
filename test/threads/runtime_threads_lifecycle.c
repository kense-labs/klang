/* Direct runtime regression: bounded resource use under repeated worker
   creation, including workers nobody joins, concurrent/repeated waits and
   contained workers that abort, whose messages the runtime keeps until a
   wait takes them. Small limits make a region registry that leaks
   entries fail quickly. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#else
#include <sys/mman.h>
#include <unistd.h>
#endif

static volatile long live_allocations, live_regions;
static volatile long reservation_gate, reservation_arrivals;
/* The stale-size scenario: the first worker to reserve blocks inside the
   call holding the size it read, the main thread lowers k_region_usable
   meanwhile, and only then is the reservation refused. A plain write of
   the halved size would restore the stale, larger value; the CAS must not. */
static volatile long stale_hold, stale_held, stale_arrivals;
#ifdef _WIN32
static __declspec(thread) int reservation_injected;
#else
static __thread int reservation_injected;
#endif

static long counter_add(volatile long *p, long n) {
#ifdef _WIN32
    return InterlockedExchangeAdd(p, n);
#else
    return __sync_fetch_and_add(p, n);
#endif
}

static void check(int ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "runtime lifecycle check failed: %s\n", what);
        exit(2);
    }
}

static void *counted_malloc(size_t size) {
    void *p = malloc(size);
    if (p) counter_add(&live_allocations, 1);
    return p;
}

static void *counted_calloc(size_t n, size_t size) {
    void *p = calloc(n, size);
    if (p) counter_add(&live_allocations, 1);
    return p;
}

static void counted_free(void *p) {
    if (p) counter_add(&live_allocations, -1);
    free(p);
}

/* A block made from nothing is one more; a grown one is the same block. */
static void *counted_realloc(void *p, size_t size) {
    void *q = realloc(p, size);
    if (q && !p) counter_add(&live_allocations, 1);
    return q;
}

/* Both workers observe the old size before either failed reservation returns.
   That used to leave two concurrent plain writes to k_region_usable. */
static int reject_first_reservation(void) {
    if (counter_add(&stale_hold, 0)) {
        /* Stale-size scenario: the first arrival parks holding its size;
           the second arrival refuses so the main thread can lower the
           global in between, then the first is refused as well. */
        if (!reservation_injected) {
            reservation_injected = 1;
            counter_add(&stale_arrivals, 1);
            if (counter_add(&stale_arrivals, 0) == 1) {
                counter_add(&stale_held, 1);
                while (counter_add(&stale_hold, 0)) {
#ifdef _WIN32
                    Sleep(0);
#else
                    usleep(1000);
#endif
                }
            }
            return 1;
        }
        return 0;
    }
    if (counter_add(&reservation_gate, 0) == 0 || reservation_injected) return 0;
    reservation_injected = 1;
    counter_add(&reservation_arrivals, 1);
    while (counter_add(&reservation_arrivals, 0) < 2) {
#ifdef _WIN32
        Sleep(0);
#else
        usleep(1000);
#endif
    }
    return 1;
}

#ifdef _WIN32
static void *counted_virtual_alloc(void *base, SIZE_T size, DWORD kind, DWORD prot) {
    if ((kind & MEM_RESERVE) && reject_first_reservation()) return NULL;
    void *p = VirtualAlloc(base, size, kind, prot);
    if (p && (kind & MEM_RESERVE)) counter_add(&live_regions, 1);
    return p;
}

static BOOL counted_virtual_free(void *base, SIZE_T size, DWORD kind) {
    BOOL ok = VirtualFree(base, size, kind);
    if (ok && kind == MEM_RELEASE) counter_add(&live_regions, -1);
    return ok;
}
#define VirtualAlloc counted_virtual_alloc
#define VirtualFree counted_virtual_free
#else
static void *counted_mmap(void *base, size_t size, int prot, int flags, int fd, off_t off) {
    if (reject_first_reservation()) return MAP_FAILED;
    void *p = mmap(base, size, prot, flags, fd, off);
    if (p != MAP_FAILED) counter_add(&live_regions, 1);
    return p;
}

static int counted_munmap(void *base, size_t size) {
    int result = munmap(base, size);
    if (!result) counter_add(&live_regions, -1);
    return result;
}
#define mmap counted_mmap
#define munmap counted_munmap
#endif

#define malloc counted_malloc
#define calloc counted_calloc
#define free counted_free
#define realloc counted_realloc
#define K_NEED_THREADS 1
#define K_MAX_STACKS 8
#define K_STACK_RESERVE (256u << 10)
#define K_STACK_GAP (64u << 10)
#include "../../src/runtime/runtime.h"
#include "../../src/runtime/runtime_impl.h"
#ifdef _WIN32
/* Count the handles owned by the worker launcher independently of handles
   created by the C runtime and the host process environment. */
static volatile long live_thread_handles;

static HANDLE WINAPI counted_create_thread(LPSECURITY_ATTRIBUTES attrs, SIZE_T stack_size,
                                           LPTHREAD_START_ROUTINE entry, LPVOID arg,
                                           DWORD flags, LPDWORD id) {
    HANDLE handle = CreateThread(attrs, stack_size, entry, arg, flags, id);
    if (handle) counter_add(&live_thread_handles, 1);
    return handle;
}

static BOOL WINAPI counted_close_thread_handle(HANDLE handle) {
    BOOL closed = CloseHandle(handle);
    if (closed) counter_add(&live_thread_handles, -1);
    return closed;
}

#define CreateThread counted_create_thread
#define CloseHandle counted_close_thread_handle
#endif
#include "../../src/runtime/runtime_threads.h"
#ifdef _WIN32
#undef CreateThread
#undef CloseHandle
#endif

static k_mutex test_mutex = K_MUTEX_INIT;
static k_cond test_cond = K_COND_INIT;
static int gate_open, waiters_ready;
static int64_t descendant_id;

/* A stack's region: the one its init reserved, whose page-aligned base the
   stack's top starts colored from. */
static k_region *stack_region(k_stack *s) {
    for (long i = 0; i < k_nregions; i++)
        if (k_regions[i].stack == s) return &k_regions[i];
    return NULL;
}

static void exercise_stacks(uint8_t *args) {
    int64_t stamp;
    memcpy(&stamp, args, sizeof(stamp));
    check(k_nregions == 0, "worker starts without old mappings");
    k_stack_block(K_MAX_STACKS);
    check(k_nregions == K_MAX_STACKS, "worker owns its region registry");
    for (int i = 0; i < K_MAX_STACKS; ++i) {
        k_region *r = stack_region(K_STACK(i));
        check(r && K_STACK(i)->top >= r->base && K_STACK(i)->top - r->base < 4096,
              "a stack's top starts at its region's colored offset");
        K_STACK(i)->top[0] = (uint8_t)stamp;
        r->base[r->usable - 1] = (uint8_t)(stamp + i);
    }
    for (int i = 0; i < K_MAX_STACKS; ++i) {
        k_region *r = stack_region(K_STACK(i));
        check(K_STACK(i)->top[0] == (uint8_t)stamp, "concurrent mappings are disjoint");
        check(r->base[r->usable - 1] == (uint8_t)(stamp + i),
              "last usable page is accessible");
    }
}

static void gated_worker(uint8_t *args) {
    exercise_stacks(args);
    k_mutex_lock(&test_mutex);
    while (!gate_open) k_cond_wait(&test_cond, &test_mutex);
    k_mutex_unlock(&test_mutex);
    int64_t stamp;
    memcpy(&stamp, args, sizeof(stamp));
    check(K_STACK(0)->top[0] == (uint8_t)stamp, "other workers' exits preserve this storage");
}

static void spawning_worker(uint8_t *args) {
    exercise_stacks(args);
    int64_t child = k_thread_spawn(gated_worker, args, sizeof(int64_t), 0);
    k_mutex_lock(&test_mutex);
    descendant_id = child;
    k_mutex_unlock(&test_mutex);
}

static void waiting_worker(uint8_t *args) {
    int64_t target;
    memcpy(&target, args, sizeof(target));
    k_mutex_lock(&test_mutex);
    ++waiters_ready;
    k_cond_broadcast(&test_cond);
    k_mutex_unlock(&test_mutex);
    k_thread_wait(target, NULL, NULL, __FILE__, __LINE__);
    k_thread_wait(target, NULL, NULL, __FILE__, __LINE__);
}

/* As a thunk does, a globals instance, then an abort past it: the contained
   worker's storage is released as on a return. */
static void aborting_worker(uint8_t *args) {
    exercise_stacks(args);
    k_gl = calloc(1, 64);
    check(k_gl != NULL, "allocate a globals instance");
    k_abort(K_E_ASSERT, __FILE__, __LINE__);
}

/* An abort raised under the worker registry's lock, which must be free
   again once the worker has ended. */
static void bad_waiting_worker(uint8_t *args) {
    (void)args;
    k_thread_wait(-1, NULL, NULL, __FILE__, __LINE__);
}

/* Observe exit without calling thread_wait: cleanup must not depend on join. */
static void wait_quiescent(void) {
    k_mutex_lock(&k_threads_mutex);
    while (k_threads) k_cond_wait(&k_threads_done, &k_threads_mutex);
    k_mutex_unlock(&k_threads_mutex);
}

static void check_baseline(long allocations, long regions) {
    check(counter_add(&live_allocations, 0) == allocations,
          "all worker records, arguments and stack blocks released");
    check(counter_add(&live_regions, 0) == regions, "all worker reservations released");
    check(k_nregions == 1 && K_STACK(0)->top[0] == 99, "main storage survives worker exit");
}

int main(void) {
#ifndef _WIN32
    struct sigaction before;
    check(!sigaction(SIGSEGV, NULL, &before), "read the fault handling the runtime will find");
#endif
    /* Main's one stack, in its one region; a worker's K_MAX_STACKS. */
    k_rt_init(0, NULL, 1, 1, K_MAX_STACKS);
    check(k_hardware_threads() >= 1, "hardware_threads() reports at least one worker");
    K_STACK(0)->top[0] = 99;
    long allocations = counter_add(&live_allocations, 0);
    long regions = counter_add(&live_regions, 0);

    counter_add(&reservation_gate, 1);
    k_region_usable = 2u << 20;
    int64_t reducing_a = k_thread_spawn(exercise_stacks, &allocations, sizeof allocations, 0);
    int64_t reducing_b = k_thread_spawn(exercise_stacks, &allocations, sizeof allocations, 0);
    k_thread_wait(reducing_a, NULL, NULL, __FILE__, __LINE__);
    k_thread_wait(reducing_b, NULL, NULL, __FILE__, __LINE__);
    check(counter_add(&reservation_arrivals, 0) >= 2 && k_region_usable == (1u << 20),
          "concurrent reservation failures reduce the size once without restoring a stale value");
    counter_add(&reservation_gate, -1);

    /* A stale reader must not undo a reduction made while it waited. */
    counter_add(&stale_hold, 1);
    k_region_usable = 4u << 20;
    int64_t stale_a = k_thread_spawn(exercise_stacks, &allocations, sizeof allocations, 0);
    while (counter_add(&stale_held, 0) == 0) {
#ifdef _WIN32
        Sleep(0);
#else
        usleep(1000);
#endif
    }
    k_region_usable = 1u << 20;   /* lowered while stale_a holds 4 MiB */
    counter_add(&stale_hold, -1);
    k_thread_wait(stale_a, NULL, NULL, __FILE__, __LINE__);
    check(k_region_usable == (1u << 20),
          "a stale reservation failure does not restore a larger region size");
    k_region_usable = 256u << 10;
    check_baseline(allocations, regions);
    int64_t oldest = -1, previous = -1;
    for (int round = 0; round < 64; ++round) {
        int64_t ids[8];
        for (int i = 0; i < 8; ++i) {
            int64_t stamp = round * 8 + i;
            ids[i] = k_thread_spawn(exercise_stacks, &stamp, sizeof(stamp), 0);
            check(ids[i] > previous, "thread IDs are never reused");
            previous = ids[i];
            if (oldest < 0) oldest = ids[i];
        }
        if (round % 2 == 0) {
            for (int i = 7; i >= 0; --i) k_thread_wait(ids[i], NULL, NULL, __FILE__, __LINE__);
        } else {
            wait_quiescent();
        }
        check_baseline(allocations, regions);
        k_thread_wait(oldest, NULL, NULL, __FILE__, __LINE__);
    }

    int64_t stamp = 42;
    int64_t parent = k_thread_spawn(spawning_worker, &stamp, sizeof(stamp), 0);
    k_thread_wait(parent, NULL, NULL, __FILE__, __LINE__);
    k_mutex_lock(&test_mutex);
    int64_t child = descendant_id;
    gate_open = 1;
    k_cond_broadcast(&test_cond);
    k_mutex_unlock(&test_mutex);
    k_thread_wait(child, NULL, NULL, __FILE__, __LINE__);
    check_baseline(allocations, regions);
    gate_open = 0;

    int64_t target = k_thread_spawn(gated_worker, &stamp, sizeof(stamp), 0);
    int64_t waiter_a = k_thread_spawn(waiting_worker, &target, sizeof(target), 0);
    int64_t waiter_b = k_thread_spawn(waiting_worker, &target, sizeof(target), 0);
    k_mutex_lock(&test_mutex);
    while (waiters_ready != 2) k_cond_wait(&test_cond, &test_mutex);
    gate_open = 1;
    k_cond_broadcast(&test_cond);
    k_mutex_unlock(&test_mutex);
    k_thread_wait(target, NULL, NULL, __FILE__, __LINE__);
    k_thread_wait(waiter_a, NULL, NULL, __FILE__, __LINE__);
    k_thread_wait(waiter_b, NULL, NULL, __FILE__, __LINE__);
    check_baseline(allocations, regions);

    for (int round = 0; round < 16; ++round) {
        int64_t ids[8];
        for (int i = 0; i < 8; ++i) {
            int64_t seed = round * 8 + i;
            ids[i] = k_thread_spawn(i % 4 == 3 ? exercise_stacks : aborting_worker, &seed,
                                     sizeof(seed), 1);
        }
        if (round % 2 == 0) wait_quiescent();
        for (int i = 0; i < 8; ++i) {
            check(k_thread_wait(ids[i], NULL, NULL, __FILE__, __LINE__) == (i % 4 == 3),
                  "thread_wait tells an aborted contained worker from a returned one");
            uint8_t *msg;
            int64_t len;
            static const char want[] = "assert failed (";
            check(k_thread_wait(ids[i], &msg, &len, __FILE__, __LINE__) == (i % 4 == 3),
                  "a repeated wait gives the same answer");
            check(i % 4 == 3 ? !msg && len == 0
                             : msg && len > (int64_t)sizeof want &&
                               !memcmp(msg, want, sizeof want - 1) && msg[len - 1] == ')',
                  "the first wait to ask takes the abort's message, and a return has none");
            k_free_msg(msg);
            check(k_thread_wait(ids[i], &msg, &len, __FILE__, __LINE__) == (i % 4 == 3) &&
                  !msg && len == 0, "a later wait still answers, but gets no message");
        }
        /* The two records of which workers aborted (k_aborted_add) stay
           for the program's lifetime. */
        check_baseline(allocations + 2, regions);
    }
    /* A message no wait takes stays until the program ends. */
    int64_t bad = k_thread_spawn(bad_waiting_worker, &stamp, sizeof(stamp), 1);
    check(!k_thread_wait(bad, NULL, NULL, __FILE__, __LINE__), "a contained worker aborts in thread_wait");
    check(k_thread_wait(target, NULL, NULL, __FILE__, __LINE__), "a plain worker that returned waits true");
    check_baseline(allocations + 3, regions);
#ifdef _WIN32
    check(counter_add(&live_thread_handles, 0) == 0, "native thread handles released");
#endif
    /* The main program's end (k_exit): its stack block and globals
       instance (main has none here) as a worker's end releases them, then
       k_rt_stop, which takes the aborted workers' records (the message
       above among them), main's regions and the fault handling, so that a
       program can start again in the process and end as cleanly. */
    k_thread_release();
    k_rt_stop();
    check(counter_add(&live_allocations, 0) == 0,
          "stopping releases main's stack block and the abort records");
    check(counter_add(&live_regions, 0) == 0, "stopping releases main's reservation");
#ifndef _WIN32
    struct sigaction after;
    check(!sigaction(SIGSEGV, NULL, &after) && after.sa_sigaction == before.sa_sigaction,
          "stopping restores the fault handling the runtime found");
#endif
    k_rt_init(0, NULL, 1, 1, K_MAX_STACKS);
    check(k_nregions == 1, "a program starts again after a stop");
    K_STACK(0)->top[0] = 99;
    allocations = counter_add(&live_allocations, 0);
    regions = counter_add(&live_regions, 0);
    int64_t again = k_thread_spawn(aborting_worker, &stamp, sizeof(stamp), 1);
    check(!k_thread_wait(again, NULL, NULL, __FILE__, __LINE__),
          "a worker of the program started again runs, and its abort is recorded");
    check_baseline(allocations + 3, regions);
    k_thread_release();
    k_rt_stop();
    check(counter_add(&live_allocations, 0) == 0 && counter_add(&live_regions, 0) == 0,
          "the program started again ends as cleanly");
    puts("runtime thread cleanup and atomic reservation reduction ok");
    return 0;
}
