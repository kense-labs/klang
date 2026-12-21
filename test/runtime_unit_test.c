/* Comprehensive unit tests for src/runtime/{runtime,runtime_impl,runtime_threads,runtime_tasks,runtime_ext,runtime_os}.h */
#include <errno.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <fcntl.h>
#include <pthread.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __APPLE__
#include <util.h>
#endif
#else
#include <direct.h>
#include <fcntl.h>
#include <io.h>
#ifdef _MSC_VER
#include <crtdbg.h>
#endif
#endif

#define K_SEPARATE_RUNTIME 1
#define K_RUNTIME_OBJECT 1
#define K_RUNTIME_FAULT_INJECT 1
#define K_NEED_THREADS 1
#define K_NEED_TASK_LOANS 1
#define K_NEED_TASK_RESIZE_LOANS 1
#define K_NEED_TASK_HOLDER_GRAPHS 1
#define K_STACK_RESERVE (64u << 20)
#define K_STACK_GAP (64u << 10)
#include "../src/runtime/runtime.h"
#include "../src/runtime/runtime_impl.h"
#include "../src/runtime/runtime_threads.h"
#include "../src/runtime/runtime_tasks.h"
#include "../src/runtime/runtime_ext.h"
#include "../src/runtime/runtime_os.h"

extern void run_runtime_debug_tests(void);
extern void run_runtime_inline_tests(void);

static void chk(int ok, const char *what) {
    if (!ok) { fprintf(stderr, "runtime_unit_test failed: %s\n", what); exit(2); }
}

static sl_u8 sl_of(const char *s) {
    sl_u8 r = { (uint8_t *)s, (int64_t)strlen(s) };
    return r;
}

static sl_u8 sl_argv(const char *s) {
    sl_u8 r = { (uint8_t *)s, (int64_t)strlen(s) + 1 };
    return r;
}

typedef struct {
    k_rhdr hdr;
    k_stack stk;
    uint8_t buf[512];
} TestBuf;

static k_rref tb_reset(TestBuf *t) {
    t->hdr.base = t->buf;
    t->hdr.len = 0;
    t->stk.top = t->buf;
    k_rref r = { &t->hdr, &t->stk };
    return r;
}

/* ---- 3. runtime_impl.h + runtime_tasks.h + runtime_threads.h ---- */
static uint32_t g_wake_flags = 0;
static void rec_wake(void *ctx, uint32_t flags) { *(uint32_t *)ctx |= flags; }

static k_task_poll err_task_poll(void *f) { return *(k_task_poll *)f; }
static void err_task_cancel(void *f) { (void)f; }
static bool err_task_drain(void *f) { (void)f; return true; }
static void err_task_finish(void *f, k_task_state s, bool st) { (void)f; (void)s; (void)st; }
static bool parked_task_arm(void *f, const k_task_waker *w) { (void)f; (void)w; return true; }

static void dummy_run(void (*entry)(uint8_t *), uint8_t *arg) { entry(arg); }
static void dummy_release(void) {}
static void dummy_worker(uint8_t *arg) {
    int ms = 0;
    memcpy(&ms, arg, sizeof ms);
    k_os_sleep_ms(ms);
}

#ifdef __linux__
static void *signal_event_soon(void *arg) {
    k_os_sleep_ms(5);
    k_task_event_signal(arg, K_TASK_WAKE_READY);
    return NULL;
}
#endif
#ifndef _WIN32
static volatile sig_atomic_t g_usr1_hits = 0;
static void usr1_noop_handler(int sig) { (void)sig; g_usr1_hits++; }
static void *usr1_kick_thread(void *arg) {
    pthread_t target = *(pthread_t *)arg;
    k_os_sleep_ms(10);
    pthread_kill(target, SIGUSR1);
    return NULL;
}
#endif

static void test_impl_tasks_threads(void) {
    size_t rsz = 4096;
    chk(k_region_size_load(&rsz) == 4096, "region_size_load");
    chk(k_region_size_reduce(&rsz, 4096, 2048) == 1 && rsz == 2048, "region_size_reduce ok");
    chk(k_region_size_reduce(&rsz, 4096, 1024) == 0 && rsz == 2048, "region_size_reduce cas miss");
    chk(k_os_threads() >= 1, "k_os_threads >= 1");

    /* runtime_impl.h: k_overflow_text for worker + halved region, k_find_region */
    k_region_reserve = 64u << 20;
    k_region_usable = 64u << 20;
    k_current_thread_id = 3;
    k_region dummy_reg;
    memset(&dummy_reg, 0, sizeof dummy_reg);
    dummy_reg.base = (uint8_t *)0x1000000;
    dummy_reg.usable = 16u << 20;
    dummy_reg.size = (16u << 20) + 4096;
    char omsg[K_OVERFLOW_TEXT + 1];
    size_t olen = k_overflow_text(omsg, &dummy_reg);
    omsg[olen] = '\0';
    k_current_thread_id = -1;
    chk(olen > 0 && strstr(omsg, "worker 3") && strstr(omsg, "halved from"), "overflow_text worker+halved");

    /* k_find_region via k_task_regions */
    k_task_region tr;
    memset(&tr, 0, sizeof tr);
    tr.region.base = (uint8_t *)0x2000000;
    tr.region.usable = 4096;
    tr.region.size = 8192;
    tr.next = k_task_regions;
    k_task_regions = &tr;
    chk(k_find_region((void *)(uintptr_t)(0x2000000 + 4096)) == &tr.region, "find_region in task_regions");
    k_task_regions = tr.next;

    /* k_find_region fallback to k_main_regions for foreign threads (Windows export raw VEH). */
    k_region *saved_regions = k_regions;
    long saved_nregions = k_nregions;
    k_region *saved_main = k_main_regions;
    long saved_main_n = k_main_nregions;
    k_region main_reg;
    memset(&main_reg, 0, sizeof main_reg);
    main_reg.base = (uint8_t *)0x3000000;
    main_reg.usable = 8192;
    main_reg.size = 12288;
    k_regions = NULL;
    k_nregions = 0;
    k_main_regions = &main_reg;
    k_main_nregions = 1;
    chk(k_find_region((void *)(uintptr_t)(0x3000000 + 4096)) == &main_reg, "find_region foreign thread fallback");
    chk(k_find_region((void *)(uintptr_t)(0x3000000 + 16384)) == NULL, "find_region foreign thread miss");
    k_regions = saved_regions;
    k_nregions = saved_nregions;
    k_main_regions = saved_main;
    k_main_nregions = saved_main_n;

    /* runtime_impl.h L2071: k_fmt_quoted with '\t' */
    uint8_t qbuf[64];
    int64_t qn = k_fmt_quoted(qbuf, (const uint8_t *)"a\tb\nc", 5);
    chk(qn > 0 && memchr(qbuf, 't', (size_t)qn) != NULL, "fmt_quoted tab");

    /* runtime_tasks.h: k_task_request_shutdown, POLL_ERROR, invalid poll result, scope wait_for */
    g_wake_flags = 0;
    k_task_waker wk = { &g_wake_flags, rec_wake };
    k_task_request_shutdown(wk);
    chk(g_wake_flags == K_TASK_WAKE_CANCEL, "task_request_shutdown");

    k_task_wait_ops wait_ops = {
        k_task_event_open, k_task_event_close, k_task_event_signal,
        k_task_event_take, k_task_event_take_for
    };
    k_task_scope sc;
    memset(&sc, 0, sizeof sc);
    chk(k_task_scope_init(&sc, 4), "scope_init");
    chk(k_task_scope_use_waiter(&sc, &wait_ops), "scope_use_waiter");

    /* Direct k_task_event_take_for timeout & signaled */
    void *ev = k_task_event_open();
    chk(ev != NULL, "event_open");
    chk(k_task_event_take_for(ev, 0) == 0, "event_take_for 0");
    chk(k_task_event_take_for(ev, 3) == 0, "event_take_for 3ms timeout");
    k_task_event_signal(ev, K_TASK_WAKE_READY);
    chk(k_task_event_take_for(ev, 100) == K_TASK_WAKE_READY, "event_take_for signaled");
    k_task_event_close(ev);

#if K_HAVE_U128
    {
        uint8_t more = 0;
        uint64_t m = k_divu_gen(8, &more);
        chk(m == 0 && more == 3 && k_divu_q(40, m, more) == 5, "k_divu_gen power of 2");
    }
#endif

#ifdef __linux__
    {
        struct timespec ts_now;
        if (clock_gettime(CLOCK_MONOTONIC, &ts_now) == 0 && ts_now.tv_nsec < 10000000L)
            k_os_sleep_ms(12);
        void *ev2 = k_task_event_open();
        chk(ev2 != NULL, "event_open nsec wrap");
        pthread_t sig_thr;
        chk(pthread_create(&sig_thr, NULL, signal_event_soon, ev2) == 0, "pthread_create signal_event");
        uint32_t fl = k_task_event_take_for(ev2, 999);
        pthread_join(sig_thr, NULL);
        chk(fl == K_TASK_WAKE_READY, "event_take_for nsec wrap signaled");
        k_task_event_close(ev2);
    }
#endif

    /* Task returning K_TASK_POLL_ERROR */
    k_task_ops err_ops = { err_task_poll, err_task_cancel, err_task_drain, err_task_finish, NULL };
    k_task_poll err_mode = K_TASK_POLL_ERROR;
    k_task t_err;
    memset(&t_err, 0, sizeof t_err);
    chk(k_task_init(&t_err, &err_mode, &err_ops), "init err task");
    chk(k_task_scope_submit(&sc, &t_err), "submit err task");
    chk(k_task_scope_step(&sc) == K_TASK_STEP_FINISHED && t_err.state == K_TASK_FAILED, "POLL_ERROR -> FAILED");

    /* Task returning invalid poll enum (99) -> requests cancel & drains */
    k_task_poll bad_mode = (k_task_poll)99;
    k_task t_bad;
    memset(&t_bad, 0, sizeof t_bad);
    chk(k_task_init(&t_bad, &bad_mode, &err_ops), "init bad poll task");
    chk(k_task_scope_submit(&sc, &t_bad), "submit bad poll task");
    chk(k_task_scope_step(&sc) == K_TASK_STEP_PENDING && t_bad.cancel_requested, "invalid poll -> cancel_requested");
    chk(k_task_scope_step(&sc) == K_TASK_STEP_FINISHED && t_bad.state == K_TASK_CANCELLED, "invalid poll -> drained");

    /* Parked task + k_task_scope_wait_for (timeout + huge millis) */
    k_task_ops park_ops = { err_task_poll, err_task_cancel, err_task_drain, err_task_finish, parked_task_arm };
    k_task_poll pend_mode = K_TASK_POLL_PENDING;
    k_task t_park;
    memset(&t_park, 0, sizeof t_park);
    chk(k_task_init(&t_park, &pend_mode, &park_ops), "init park task");
    chk(k_task_scope_submit(&sc, &t_park), "submit park task");
    chk(k_task_scope_step(&sc) == K_TASK_STEP_PENDING && t_park.parked, "parked task");
    chk(k_task_scope_wait_for(&sc, 3) == K_TASK_STEP_WAITING, "scope wait_for timeout");
    k_task_scope_shutdown(&sc);
    while (k_task_scope_step(&sc) != K_TASK_STEP_IDLE) {}
    chk(k_task_scope_release(&sc), "scope_release");

    /* runtime_threads.h: out-of-order wait on 2 threads to hit head & non-head unlink */
    int ms1 = 30, ms2 = 1;
    int64_t t1 = k_thread_start(dummy_run, dummy_release, dummy_worker, &ms1, sizeof ms1, 1);
    int64_t t2 = k_thread_start(dummy_run, dummy_release, dummy_worker, &ms2, sizeof ms2, 1);
    chk(t1 >= 0 && t2 > t1, "spawn 2 threads");
    /* Wait t1 first (non-head because t2 was pushed onto k_threads head!) */
    uint8_t *msg1 = NULL, *msg2 = NULL;
    int64_t len1 = 0, len2 = 0;
    chk(k_thread_wait(t1, &msg1, &len1, "t.k", 1) == 1, "wait t1");
    chk(k_thread_wait(t2, &msg2, &len2, "t.k", 2) == 1, "wait t2");
}

typedef struct {
    uint32_t flags;
    unsigned polls, arms, cancels, finishes;
    k_task_state terminal;
} local_join_case;

static k_task_poll local_join_poll(void *frame) {
    local_join_case *state = (local_join_case *)frame;
    return ++state->polls == 1 ? K_TASK_POLL_PENDING : K_TASK_POLL_READY;
}

static bool local_join_arm(void *frame, const k_task_waker *waker) {
    local_join_case *state = (local_join_case *)frame;
    if (waker->signal) {
        ++state->arms;
        waker->signal(waker->context, state->flags);
    }
    return true;
}

static void local_join_cancel(void *frame) {
    ++((local_join_case *)frame)->cancels;
}

static void local_join_finish(void *frame, k_task_state terminal, bool started) {
    local_join_case *state = (local_join_case *)frame;
    chk(started, "the joined task has started");
    state->terminal = terminal;
    ++state->finishes;
}

static void test_local_join_wakes(void) {
    const k_task_ops ops = { local_join_poll, local_join_cancel, k_task_drain_local,
                             local_join_finish, local_join_arm };
    local_join_case ready = { .flags = K_TASK_WAKE_READY };
    chk(k_task_join_local(&ready, &ops) && ready.polls == 2 && ready.arms == 1 &&
        ready.finishes == 1 && ready.terminal == K_TASK_SUCCEEDED,
        "local join consumes a ready signal latched during arm");
    local_join_case cancelled = { .flags = K_TASK_WAKE_READY | K_TASK_WAKE_CANCEL };
    chk(!k_task_join_local(&cancelled, &ops) && cancelled.polls == 1 && cancelled.arms == 1 &&
        cancelled.cancels == 1 && cancelled.finishes == 1 && cancelled.terminal == K_TASK_CANCELLED,
        "local join drains a latched cancellation before polling again");
}

/* ---- 4. runtime_os.h: channels, async tasks, proc_spawn_ex, net, dlpack, tty, fifo ---- */
static void test_chan_deferred_send(void) {
    uint64_t id = k_os_chan_open(3, 64);
    chk(id != 0, "open channel for deferred send");
    uint64_t token = k_os_chan_send_open(id, sl_of("cancelled"));
    chk(token != 0, "create cancellable send");
    k_os_foreign_task *send = (k_os_foreign_task *)(uintptr_t)token;
    uint8_t result = 9;
    send->request_cancel(send->frame);
    chk(send->poll(send->frame, &result) == K_TASK_POLL_ERROR && k_os_chan_len(id) == 0,
        "cancellation before first poll leaves the buffer empty");
    k_os_chan_send_discard(token);

    token = k_os_chan_send_open(id, sl_of("stale"));
    chk(token != 0, "create send before releasing its channel");
    k_os_chan_release(id);
    uint64_t fresh = k_os_chan_open(3, 64);
    chk(fresh != 0 && fresh != id, "open replacement channel");
    send = (k_os_foreign_task *)(uintptr_t)token;
    chk(send->poll(send->frame, &result) == K_TASK_POLL_READY && result == 0 &&
        k_os_chan_len(fresh) == 0, "deferred send observes release");
    send->finish(send->frame, K_TASK_SUCCEEDED, true);
    k_os_chan_release(fresh);
}

#if K_CACHE_TASK_EVENT
typedef struct {
    k_task_poll poll;
    unsigned probes, armed;
} hosted_arm_case;

static bool count_hosted_arms(void *frame, const k_task_waker *waker) {
    hosted_arm_case *state = (hosted_arm_case *)frame;
    if (waker->signal) state->armed++;
    else state->probes++;
    return true;
}

static void test_task_event_reuse(void *(*open)(void)) {
    char *args[] = { (char *)"task-event-reuse", NULL };
    k_rt_start(1, args, 64u << 20, 65536, 512u << 20, 1, 0);
    void *first = open();
    chk(first != NULL, "open a hosted task event");
    k_task_event_signal(first, K_TASK_WAKE_READY | K_TASK_WAKE_CANCEL);
    k_task_event_close(first);
    chk(k_task_idle_event == first, "a managed thread retains one idle event");

    if (open == k_task_event_open_hosted) {
        hosted_arm_case state = { .poll = K_TASK_POLL_PENDING };
        k_task_ops ops = { .poll = err_task_poll, .drain = k_task_drain_local, .arm = count_hosted_arms };
        k_task task = {0};
        k_task_scope scope = {0};
        chk(k_task_scope_init(&scope, 1) && k_task_init(&task, &state, &ops) &&
            k_task_scope_submit(&scope, &task), "start hosted scope with a cached event");
        k_task_scope_hosted(&scope);
        chk(k_task_scope_step(&scope) == K_TASK_STEP_PENDING && task.parked &&
            scope.event == first && state.probes == 0 && state.armed == 1,
            "cached hosted event arms directly without a readiness probe");
        state.poll = K_TASK_POLL_READY;
        k_task_event_signal(first, K_TASK_WAKE_READY);
        chk(k_task_scope_wait_step(&scope) == K_TASK_STEP_FINISHED &&
            k_task_scope_release(&scope), "drive and release the rearmed scope");
    } else {
        chk(k_task_event_reuse_hosted() == NULL && k_task_idle_event == first,
            "hosted reuse leaves a generic cached event available");
    }

    void *reused = open();
    chk(reused == first && k_task_idle_event == NULL, "reopen the idle event");
    chk(k_task_event_take(reused, 0) == 0, "reuse clears unread ready and cancellation flags");
    void *nested = open();
    chk(nested && nested != reused, "nested hosted waits have separate active events");
    k_task_event_signal(nested, K_TASK_WAKE_READY);
    chk(k_task_event_take(reused, 0) == 0 && k_task_event_take(nested, 0) == K_TASK_WAKE_READY,
        "active events take only their own signals");
    k_task_event_close(reused);
    k_task_event_close(nested);
    chk(k_task_idle_event == reused, "closing a second event keeps only the first idle event");
    k_rt_stop();
    chk(k_task_idle_event == NULL, "runtime shutdown releases the cached event");
}
#endif

#if K_TASK_DISPATCH_EVENT
enum { TASK_EVENT_RACE_ROUNDS = 256 };

typedef struct {
    k_task_event *event;
    dispatch_semaphore_t start;
    dispatch_semaphore_t done;
} task_event_race;

static void *post_hosted_event(void *opaque) {
    task_event_race *race = (task_event_race *)opaque;
    for (unsigned i = 0; i < TASK_EVENT_RACE_ROUNDS; ++i) {
        dispatch_semaphore_wait(race->start, DISPATCH_TIME_FOREVER);
        if (i % 4) k_os_sleep_ms(i % 4);
        k_task_event_signal(race->event, 0);
        k_task_event_signal(race->event, K_TASK_WAKE_READY);
        k_task_event_signal(race->event, K_TASK_WAKE_CANCEL | UINT32_C(0x80000000));
        dispatch_semaphore_signal(race->done);
    }
    return NULL;
}

static void test_hosted_event_deadline(void) {
    task_event_race race = { k_task_event_open_hosted(), dispatch_semaphore_create(0),
                            dispatch_semaphore_create(0) };
    chk(race.event && race.event->semaphore && race.start && race.done, "open deadline race events");
    pthread_t poster;
    chk(pthread_create(&poster, NULL, post_hosted_event, &race) == 0, "start deadline race signaler");
    for (unsigned i = 0; i < TASK_EVENT_RACE_ROUNDS; ++i) {
        dispatch_semaphore_signal(race.start);
        uint32_t observed = k_task_event_take_for(race.event, 1);
        dispatch_semaphore_wait(race.done, DISPATCH_TIME_FOREVER);
        uint32_t pending = k_task_event_take(race.event, 0);
        chk((observed & pending) == 0, "take each raced signal once");
        chk((observed | pending) == (K_TASK_WAKE_READY | K_TASK_WAKE_CANCEL | UINT32_C(0x80000000)),
            "preserve flags across a timed wait");
        chk(dispatch_semaphore_wait(race.event->semaphore, DISPATCH_TIME_NOW) != 0,
            "a raced timeout leaves no semaphore post for the next wait");
    }
    chk(pthread_join(poster, NULL) == 0, "join deadline race signaler");
    k_task_event_close(race.event);
    dispatch_release(race.start);
    dispatch_release(race.done);
}
#endif

#if K_CHAN_CACHE_WAITERS
static void test_chan_waiter_reuse(void) {
    char *args[] = { (char *)"channel-reuse", NULL };
    k_rt_start(1, args, 64u << 20, 65536, 512u << 20, 1, 0);
    uint64_t id = k_os_chan_open(1, 64);
    chk(id != 0, "open channel for waiter reuse");

    uint64_t token = k_os_chan_send_open(id, sl_of("cancelled heap payload"));
    chk(token != 0, "create send with owned bytes");
    k_os_foreign_task *send = (k_os_foreign_task *)(uintptr_t)token;
    send->request_cancel(send->frame);
    k_os_chan_send_discard(token);

    uint64_t read_token = k_os_chan_wait_open(id, 2);
    chk(read_token == token && k_chan_idle_waiter == NULL, "readiness task reuses cancelled sender");
    k_os_foreign_task *reader = (k_os_foreign_task *)(uintptr_t)read_token;
    int32_t ready = -1;
    uint32_t flags = 0;
    k_os_task_waker waker = { &flags, rec_wake };
    chk(reader->poll(reader->frame, &ready) == K_TASK_POLL_PENDING && reader->arm(reader->frame, &waker),
        "reused record parks on empty queue");
    uint64_t second_token = k_os_chan_wait_open(id, 2);
    chk(second_token && second_token != read_token, "active waiters have separate records");
    k_os_foreign_task *second = (k_os_foreign_task *)(uintptr_t)second_token;
    uint32_t second_flags = 0;
    k_os_task_waker second_waker = { &second_flags, rec_wake };
    chk(second->poll(second->frame, &ready) == K_TASK_POLL_PENDING &&
        second->arm(second->frame, &second_waker), "second reader parks behind first reader");
    chk(k_os_chan_try_send(id, sl_of("wake")) == 1 && flags == K_OS_WAKE_READY &&
        reader->poll(reader->frame, &ready) == K_TASK_POLL_READY && ready == 1,
        "reused record wakes with its current callback");
    reader->finish(reader->frame, K_TASK_SUCCEEDED, true);

    uint64_t unstarted = k_os_chan_wait_open(id, 2);
    chk(unstarted == read_token, "unstarted reader reuses previously notified record");
    k_os_chan_wait_discard(unstarted);
    chk(second_flags == 0, "discard does not forward a notification from the old reader");

    TestBuf buf;
    chk(k_os_chan_try_recv(id, tb_reset(&buf)) == 1, "drain wake payload");
    uint64_t send_token = k_os_chan_send_open(id, sl_of("next"));
    chk(send_token == token && k_foreign_task_erasure_storage(k_foreign_task_get(send_token)),
        "readiness allocation also has space for an erased sender");
    send = (k_os_foreign_task *)(uintptr_t)send_token;
    uint8_t sent = 0;
    chk(send->poll(send->frame, &sent) == K_TASK_POLL_READY && sent == 1,
        "reused sender completes with fresh state");
    send->finish(send->frame, K_TASK_SUCCEEDED, true);
    chk(second_flags == K_OS_WAKE_READY && second->poll(second->frame, &ready) == K_TASK_POLL_READY &&
        ready == 1, "second reader wakes when the reused sender publishes");
    second->finish(second->frame, K_TASK_SUCCEEDED, true);
    chk(k_os_chan_try_recv(id, tb_reset(&buf)) == 1 && buf.hdr.len == 4 &&
        memcmp(buf.buf, "next", 4) == 0, "reused sender transfers only the new bytes");
    k_os_chan_release(id);
    chk(k_chan_idle_waiter != NULL, "managed thread retains an idle record");
    k_rt_stop();
    chk(k_chan_idle_waiter == NULL, "runtime shutdown frees the idle record");
}
#endif

#if K_CHAN_DARWIN_LOCKS
typedef struct {
    k_chan_mutex lock;
    int attempted;
    int value;
} chan_lock_case;

static void *chan_lock_contender(void *context) {
    chan_lock_case *state = (chan_lock_case *)context;
    chk(!os_unfair_lock_trylock(&state->lock.uncontended), "contender reaches the old lock while it is held");
    __atomic_add_fetch(&state->attempted, 1, __ATOMIC_RELEASE);
    k_chan_mutex_lock_contended(&state->lock);
    state->value++;
    k_chan_mutex_unlock(&state->lock);
    return NULL;
}

static void test_chan_lock_promotion(void) {
    enum { contenders = 4 };
    chan_lock_case state = { .lock = K_CHAN_MUTEX_INIT };
    pthread_t threads[contenders];
    k_chan_mutex_lock(&state.lock);
    for (int i = 0; i < contenders; i++)
        chk(pthread_create(&threads[i], NULL, chan_lock_contender, &state) == 0, "start channel lock contender");

    int64_t deadline = k_os_clock_ns() + 2000000000LL;
    while (__atomic_load_n(&state.attempted, __ATOMIC_ACQUIRE) < contenders && k_os_clock_ns() < deadline)
        k_os_sleep_ms(1);
    chk(__atomic_load_n(&state.attempted, __ATOMIC_ACQUIRE) == contenders, "all contenders started on the old lock");
    state.value = 42;
    k_chan_mutex_unlock(&state.lock);

    for (int i = 0; i < contenders; i++)
        chk(pthread_join(threads[i], NULL) == 0, "join channel lock contender");
    k_chan_mutex_lock(&state.lock);
    chk(state.lock.promoted && state.value == 42 + contenders, "promotion preserves the critical section");
    k_chan_mutex_unlock(&state.lock);
    chk(pthread_mutex_destroy(&state.lock.shared) == 0, "destroy promoted test lock");
}
#endif

static void test_chan_bucket_collisions(void) {
    enum { channels = 130 };
    uint64_t ids[channels];
    for (int i = 0; i < channels; i++) {
        ids[i] = k_os_chan_open(3, 64);
        chk(ids[i] != 0, "open channel in populated registry");
    }
    k_os_chan_release(ids[64]);
    chk(k_os_chan_try_send(ids[64], sl_of("released")) == -1, "released bucket entry stays absent");

    for (int round = 0; round < 4; round++) {
        for (int i = 0; i < channels; i++) {
            if (i == 64) continue;
            uint8_t value[] = { (uint8_t)i, (uint8_t)round };
            chk(k_os_chan_try_send(ids[i], (sl_u8){ value, sizeof value }) == 1 &&
                k_os_chan_try_send(ids[i], sl_of("a payload larger than the inline buffer")) == 1,
                "send small and large payloads to independent queues");
        }
        for (int i = channels - 1; i >= 0; i--) {
            if (i == 64) continue;
            TestBuf buf;
            chk(k_os_chan_try_recv(ids[i], tb_reset(&buf)) == 1 && buf.hdr.len == 2 &&
                buf.buf[0] == i && buf.buf[1] == round, "each ring preserves its own order and data");
            sl_u8 large = sl_of("a payload larger than the inline buffer");
            chk(k_os_chan_try_recv(ids[i], tb_reset(&buf)) == 1 && buf.hdr.len == large.len &&
                memcmp(buf.buf, large.data, (size_t)large.len) == 0 && k_os_chan_len(ids[i]) == 0,
                "large payload and ring wrap preserve the buffer");
        }
    }
    for (int i = 0; i < channels; i++) k_os_chan_release(ids[i]);
}

#ifndef _WIN32
typedef struct {
    uint64_t id;
    int held, released, received;
} chan_release_case;

static void *chan_release_reader(void *context) {
    chan_release_case *state = (chan_release_case *)context;
    k_os_chan *ch = k_os_chan_lookup_ref(state->id);
    chk(ch != NULL, "reader holds its channel reference");
    __sync_add_and_fetch(&state->held, 1);
    while (!__sync_fetch_and_add(&state->released, 0)) k_os_sleep_ms(1);

    k_os_chan_chunk item;
    k_os_chan_notification wake = {0};
    k_os_chan_bucket *bucket = k_os_chan_bucket_for(ch->id);
    K_CHAN_LOCK(&bucket->mu);
    int status = k_os_chan_take_locked(ch, &item, &wake);
    K_CHAN_UNLOCK(&bucket->mu);
    chk(!wake.waker.signal, "closed channel has no send waiters");
    chk(status == 1 || status == -1, "in-flight reader sees buffered data or closure");
    if (status == 1) {
        chk(item.len == 4 && memcmp(k_os_chan_chunk_bytes(&item), "item", 4) == 0,
            "in-flight reader gets the buffered item");
        k_os_chan_chunk_clear(&item);
        __sync_add_and_fetch(&state->received, 1);
    }
    k_os_chan_unref(ch);
    return NULL;
}

static void test_chan_release(void) {
    chan_release_case state = { .id = k_os_chan_open(3, 64) };
    chk(state.id && k_os_chan_try_send(state.id, sl_of("item")) == 1, "buffer item before release");
    enum { readers = 4 };
    pthread_t threads[readers];
    for (int i = 0; i < readers; i++)
        chk(pthread_create(&threads[i], NULL, chan_release_reader, &state) == 0, "start channel reader");
    int64_t deadline = k_os_clock_ns() + 2000000000LL;
    while (__sync_fetch_and_add(&state.held, 0) < readers && k_os_clock_ns() < deadline)
        k_os_sleep_ms(1);
    chk(__sync_fetch_and_add(&state.held, 0) == readers, "all readers hold channel references");

    k_os_chan_release(state.id);
    chk(k_os_chan_lookup_ref(state.id) == NULL, "released channel disappears from the table");
    __sync_add_and_fetch(&state.released, 1);
    for (int i = 0; i < readers; i++) pthread_join(threads[i], NULL);
    chk(state.received == 1, "one in-flight reader takes the item after release");
}

typedef struct {
    uint64_t id, token;
    int signaling, allow_return, finishing, finished;
    bool completed;
} chan_notify_case;

static void chan_blocked_signal(void *context, uint32_t flags) {
    chan_notify_case *state = (chan_notify_case *)context;
    chk(flags == K_OS_WAKE_READY && k_os_chan_len(state->id) == 1,
        "notification runs outside the channel lock");
    __sync_lock_test_and_set(&state->signaling, 1);
    while (!__sync_fetch_and_add(&state->allow_return, 0)) k_os_sleep_ms(1);
}

static void *chan_publish(void *context) {
    chan_notify_case *state = (chan_notify_case *)context;
    chk(k_os_chan_try_send(state->id, sl_of("wake")) == 1, "publish to waiting channel");
    return NULL;
}

static void *chan_finish_wait(void *context) {
    chan_notify_case *state = (chan_notify_case *)context;
    __sync_lock_test_and_set(&state->finishing, 1);
    if (state->completed) {
        k_os_foreign_task *wait = (k_os_foreign_task *)(uintptr_t)state->token;
        wait->finish(wait->frame, K_TASK_SUCCEEDED, true);
    } else {
        k_os_chan_wait_discard(state->token);
    }
    __sync_lock_test_and_set(&state->finished, 1);
    return NULL;
}

static void wait_chan_test_flag(int *flag, const char *message) {
    int64_t deadline = k_os_clock_ns() + 2000000000LL;
    while (!__sync_fetch_and_add(flag, 0) && k_os_clock_ns() < deadline) k_os_sleep_ms(1);
    chk(__sync_fetch_and_add(flag, 0) != 0, message);
}

static void test_chan_notification_lifetime(bool completed) {
    chan_notify_case state = { .id = k_os_chan_open(1, 64), .completed = completed };
    chk(state.id != 0, "open channel for concurrent notification");
    state.token = k_os_chan_wait_open(state.id, 2);
    k_os_foreign_task *wait = (k_os_foreign_task *)(uintptr_t)state.token;
    int32_t result;
    k_os_task_waker waker = { &state, chan_blocked_signal };
    chk(wait && wait->poll(wait->frame, &result) == K_TASK_POLL_PENDING && wait->arm(wait->frame, &waker),
        "arm a receiver on an empty queue");
    pthread_t publisher, finisher;
    chk(pthread_create(&publisher, NULL, chan_publish, &state) == 0, "start channel publisher");
    wait_chan_test_flag(&state.signaling, "publisher enters the callback");
    if (completed) {
        chk(wait->poll(wait->frame, &result) == K_TASK_POLL_READY && result == 1 &&
            ((k_os_chan_waiter *)wait->frame)->ch == NULL,
            "the completed poll detaches while the notification is still running");
    }
    chk(pthread_create(&finisher, NULL, chan_finish_wait, &state) == 0, "start concurrent finish");
    wait_chan_test_flag(&state.finishing, "finish starts during callback");
    k_os_sleep_ms(20);
    chk(!__sync_fetch_and_add(&state.finished, 0), "finish waits for the selected notification");
    __sync_lock_test_and_set(&state.allow_return, 1);
    pthread_join(finisher, NULL);
    pthread_join(publisher, NULL);
    k_os_chan_release(state.id);
}
#endif

static void reactor_wake(void *ctx, uint32_t flags) {
    if (!(flags & K_TASK_WAKE_READY)) return;
#ifdef _WIN32
    InterlockedIncrement((volatile LONG *)ctx);
#else
    __sync_fetch_and_add((unsigned *)ctx, 1);
#endif
}

static unsigned reactor_wake_count(unsigned *count) {
#ifdef _WIN32
    return (unsigned)InterlockedCompareExchange((volatile LONG *)count, 0, 0);
#else
    return __sync_fetch_and_add(count, 0);
#endif
}

static int32_t reactor_result(k_os_foreign_task *task) {
    int64_t deadline = k_os_clock_ns() + 2000000000LL;
    while (k_os_clock_ns() < deadline) {
        int32_t result;
        k_task_poll state = task->poll(task->frame, &result);
        if (state == K_TASK_POLL_READY) return result;
        chk(state == K_TASK_POLL_PENDING, "reactor wait state");
        k_os_sleep_ms(1);
    }
    chk(0, "reactor deadline");
    return -9;
}

#ifdef _WIN32
typedef struct { int64_t listener, result; } win_accept_case;

static DWORD WINAPI win_sync_accept(LPVOID opaque) {
    win_accept_case *state = (win_accept_case *)opaque;
    state->result = k_net_accept(state->listener, -1);
    return 0;
}
#endif

static void test_net_reactor(void) {
    char *args[] = { (char *)"reactor", NULL };
    k_rt_start(1, args, 64u << 20, 65536, 512u << 20, 1, 0);
    enum { sockets = 16, waits = 128 };
#ifdef _WIN32
    int64_t peers[sockets];
    int64_t setup_listener = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
    int32_t setup_port = k_net_local_port(setup_listener);
    chk(setup_listener > 0 && setup_port > 0, "reactor fixture listener");
    const char *start_failures[] = { "rt.os.ready_pipe", "rt.os.ready_worker" };
    for (size_t i = 0; i < sizeof start_failures / sizeof start_failures[0]; i++) {
        uint64_t token = k_net_poll_task_open(setup_listener, 1, 100);
        k_rt_fi_tag = start_failures[i];
        chk(token && reactor_result((k_os_foreign_task *)(uintptr_t)token) == -1 &&
            !k_net_worker_started && k_net_change_socket == K_WS_BAD_SOCKET,
            "failed reactor startup leaves no worker or change channel");
        k_net_poll_task_discard(token);
    }
#else
    int peers[sockets];
#endif
    int64_t handles[sockets];
    k_os_foreign_task *tasks[waits];
    unsigned wakes[waits] = {0};
    for (int i = 0; i < sockets; i++) {
#ifdef _WIN32
        peers[i] = k_net_connect_tcp(sl_of("127.0.0.1"), setup_port, 1000);
        handles[i] = k_net_accept(setup_listener, 1000);
        chk(peers[i] > 0 && k_net_nonblocking_io(handles[i]), "nonblocking reactor TCP pair");
#else
        int pair[2];
        chk(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0, "reactor socketpair");
        handles[i] = k_net_stream_handle(pair[0]);
        peers[i] = pair[1];
        chk(handles[i] > 0, "managed reactor socket");
#endif
    }
    for (int i = 0; i < waits; i++) {
        tasks[i] = (k_os_foreign_task *)(uintptr_t)k_net_poll_task_open(handles[i % sockets], 1, -1);
        int32_t result;
        chk(tasks[i] && tasks[i]->poll(tasks[i]->frame, &result) == K_TASK_POLL_PENDING, "register idle socket");
        k_os_task_waker waker = { &wakes[i], reactor_wake };
        chk(tasks[i]->arm(tasks[i]->frame, &waker), "arm reactor wait");
    }
    k_mutex_lock(&k_net_mutex);
    chk(k_net_worker_started && k_net_pending_count == waits && k_net_change_pipe[0] != K_NET_BAD_FD,
        "128 active waits use the shared worker and change channel");
    k_mutex_unlock(&k_net_mutex);
    for (int i = 0; i < waits; i += 3) {
        tasks[i]->request_cancel(tasks[i]->frame);
        chk(tasks[i]->drain(tasks[i]->frame), "drain cancelled snapshot registration");
        k_net_poll_task_discard((uint64_t)(uintptr_t)tasks[i]);
    }
    for (int i = 0; i < sockets; i++) {
#ifdef _WIN32
        chk(k_net_write(peers[i], sl_of("n")) == 1, "wake all live sockets");
#else
        chk(write(peers[i], "n", 1) == 1, "wake all live sockets");
#endif
    }
    for (int i = 0; i < waits; i++) {
        if (i % 3 == 0) {
            chk(reactor_wake_count(&wakes[i]) == 0, "cancelled registration has no late notification");
            continue;
        }
        chk(reactor_result(tasks[i]) == 1, "reactor ready");
        int64_t deadline = k_os_clock_ns() + 2000000000LL;
        while (!reactor_wake_count(&wakes[i]) && k_os_clock_ns() < deadline) k_os_sleep_ms(1);
        tasks[i]->finish(tasks[i]->frame, K_TASK_SUCCEEDED, true);
        chk(reactor_wake_count(&wakes[i]) == 1, "ready registration sends one notification");
    }
    TestBuf buf;
    k_rref out = tb_reset(&buf);
    chk(k_net_read_some(handles[0], out, 1) == 1, "consume old ready byte");
#ifndef _WIN32
    int oldfd = k_net_hold(handles[0]);
    k_net_drop(handles[0]);
#endif
    k_os_foreign_task *closed = (k_os_foreign_task *)(uintptr_t)k_net_poll_task_open(handles[0], 1, -1);
    int32_t result;
    chk(closed && closed->poll(closed->frame, &result) == K_TASK_POLL_PENDING, "arm before socket close");
    k_net_close(handles[0]);
    chk(reactor_result(closed) == -1, "logical close ends an infinite wait");
    closed->finish(closed->frame, K_TASK_SUCCEEDED, true);
    for (int i = 1; i < sockets; i++) k_net_close(handles[i]);
#ifdef _WIN32
    for (int i = 0; i < sockets; i++) k_net_close(peers[i]);
    int64_t replacement_peer = k_net_connect_tcp(sl_of("127.0.0.1"), setup_port, 1000);
    int64_t fresh = k_net_accept(setup_listener, 1000);
    chk(replacement_peer > 0 && fresh > 0 && (uint32_t)fresh == (uint32_t)handles[0],
        "reuse the retired socket table slot");
    k_net_close(setup_listener);
#else
    for (int i = 0; i < sockets; i++) close(peers[i]);

    int next[2];
    chk(socketpair(AF_UNIX, SOCK_STREAM, 0, next) == 0, "replacement socketpair");
    if (next[1] == oldfd) { int tmp = next[0]; next[0] = next[1]; next[1] = tmp; }
    if (next[0] != oldfd) {
        chk(dup2(next[0], oldfd) == oldfd, "force numerical descriptor reuse");
        close(next[0]);
    }
    int64_t fresh = k_net_stream_handle(oldfd);
#endif
    chk(fresh > 0 && fresh != handles[0], "retired handle has a stale generation");
    k_net_close(handles[0]);
    chk(k_net_read_some(handles[0], tb_reset(&buf), 1) == -1 &&
        k_net_write_some(handles[0], sl_of("wrong")) == -1, "old handle cannot touch the new socket");
    uint64_t timeout = k_net_poll_task_open(fresh, 1, 12);
    chk(timeout && reactor_result((k_os_foreign_task *)(uintptr_t)timeout) == 0, "reactor timeout after reuse");
    k_net_poll_task_discard(timeout);
#ifdef _WIN32
    chk(k_net_set_timeout(fresh, 15, -1) && k_net_set_timeout(fresh, -1, 100), "configure timeouts separately");
    chk(k_net_read(fresh, tb_reset(&buf), 1) == -2, "managed sync read honors the configured deadline");
    chk(k_net_write(replacement_peer, sl_of("b")) == 1 && k_net_read(fresh, tb_reset(&buf), 1) == 1 &&
        buf.buf[0] == 'b', "replacement TCP socket survives the stale close");
    chk(k_net_shutdown_write(replacement_peer) && k_net_read(fresh, tb_reset(&buf), 1) == 0,
        "half-close preserves sync EOF");
    k_net_close(fresh);
    k_net_close(replacement_peer);
#else
    chk(write(next[1], "b", 1) == 1 && k_net_read_some(fresh, tb_reset(&buf), 1) == 1 &&
        buf.buf[0] == 'b', "replacement socket survives the stale close");
    k_net_close(fresh);
    close(next[1]);
#endif

    int64_t listener = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
    int32_t port = k_net_local_port(listener);
    chk(listener > 0 && port > 0, "reactor loopback listener");
    uint64_t connecting = k_net_connect_tcp_task_open((sl_u8){ NULL, 0 }, port, 500);
    k_os_foreign_task *c = (k_os_foreign_task *)(uintptr_t)connecting;
    chk(c != NULL, "open numeric connect task");
    int64_t client = -1;
    k_task_poll state = K_TASK_POLL_PENDING;
    int64_t deadline = k_os_clock_ns() + 2000000000LL;
    while (state == K_TASK_POLL_PENDING && k_os_clock_ns() < deadline) {
        state = c->poll(c->frame, &client);
        if (state == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
    }
    chk(state == K_TASK_POLL_READY && client > 0, "connect to the default numeric loopback");
    c->finish(c->frame, K_TASK_SUCCEEDED, true);
    int64_t accepted = k_net_accept(listener, 500);
    chk(accepted > 0, "accept numeric connect");
    k_net_close(accepted);
    k_net_close(client);

    uint64_t parked = k_net_poll_task_open(listener, 1, -1);
    k_os_foreign_task *l = (k_os_foreign_task *)(uintptr_t)parked;
    chk(listener > 0 && parked && l->poll(l->frame, &result) == K_TASK_POLL_PENDING, "wait on listener");
    k_net_close(listener);
    chk(reactor_result(l) == -1, "listener close wakes the shared reactor");
    k_net_poll_task_discard(parked);
#ifdef _WIN32
    win_accept_case blocking = { .listener = k_net_listen_tcp(sl_of("127.0.0.1"), 0), .result = 0 };
    chk(blocking.listener > 0, "open listener for synchronous close");
    HANDLE waiter = CreateThread(NULL, 0, win_sync_accept, &blocking, 0, NULL);
    chk(waiter != NULL, "start blocking accept");
    bool held = false;
    deadline = k_os_clock_ns() + 2000000000LL;
    while (!held && k_os_clock_ns() < deadline) {
        k_mutex_lock(&k_net_mutex);
        held = k_net_socket_locked(blocking.listener)->users > 0;
        k_mutex_unlock(&k_net_mutex);
        if (!held) k_os_sleep_ms(1);
    }
    chk(held, "blocking accept holds a socket lease");
    k_net_close(blocking.listener);
    chk(WaitForSingleObject(waiter, 2000) == WAIT_OBJECT_0 && blocking.result == -1,
        "closing a Windows listener also wakes a synchronous accept");
    CloseHandle(waiter);
#endif
    k_rt_stop();
#ifdef _WIN32
    chk(!k_net_worker_started && k_net_pending_count == 0 && k_net_change_socket == K_WS_BAD_SOCKET,
        "runtime releases the worker and its wake sockets");
#else
    chk(!k_net_worker_started && k_net_pending_count == 0 && k_net_change_fd < 0 &&
        !k_net_sockets, "runtime releases the worker, its descriptors and idle sockets");
#endif
}

#ifndef _WIN32
static void *fifo_writer(void *arg) {
    const char *path = (const char *)arg;
    int fd = open(path, O_WRONLY);
    if (fd >= 0) {
        const char msg[] = "fifo-payload-data";
        (void)write(fd, msg, sizeof(msg) - 1);
        close(fd);
    }
    return NULL;
}

static void test_runtime_os(void) {
    char tmpdir[256];
    snprintf(tmpdir, sizeof tmpdir, "/tmp/k_rt_unit_%d", (int)getpid());
    mkdir(tmpdir, 0755);

    /* 4a. write_file_atomic with bare filename in cwd (no '/' -> L123) */
    char oldcwd[512];
    chk(getcwd(oldcwd, sizeof oldcwd) != NULL, "getcwd");
    chk(chdir(tmpdir) == 0, "chdir tmpdir");
    chk(k_os_write_file_atomic(sl_of("bare.txt"), sl_of("ok")) == 1, "atomic bare filename");
    unlink("bare.txt");
    chk(chdir(oldcwd) == 0, "restore cwd");

    /* 4b. FIFO stat_kind == 4 + k_os_read_file on FIFO (st_size == 0 path) */
    char fifo_path[300];
    snprintf(fifo_path, sizeof fifo_path, "%s/pipe.fifo", tmpdir);
    chk(mkfifo(fifo_path, 0600) == 0, "mkfifo");
    chk(k_os_stat_kind(sl_of(fifo_path), 1) == 4, "stat_kind fifo == 4");
    pthread_t fw;
    chk(pthread_create(&fw, NULL, fifo_writer, fifo_path) == 0, "fifo writer thread");
    TestBuf tb;
    k_rref rb = tb_reset(&tb);
    chk(k_os_read_file(sl_of(fifo_path), rb) == 1 && tb.hdr.len == 17, "read_file from fifo");
    pthread_join(fw, NULL);
    unlink(fifo_path);

    /* 4c. k_os_read_line_noecho with both non-TTY pipe AND real PTY */
    {
        int saved0 = dup(0);
        int pfd[2];
        chk(pipe(pfd) == 0, "pipe");
        (void)write(pfd[1], "pipe-line\n", 10);
        close(pfd[1]);
        dup2(pfd[0], 0);
        close(pfd[0]);
        rb = tb_reset(&tb);
        chk(k_os_read_line_noecho(rb) == 1 && tb.hdr.len == 9 && memcmp(tb.buf, "pipe-line", 9) == 0, "noecho pipe");
        dup2(saved0, 0);
        close(saved0);
    }
#ifdef __APPLE__
    {
        int master = -1, slave = -1;
        if (openpty(&master, &slave, NULL, NULL, NULL) == 0) {
            int saved0 = dup(0);
            dup2(slave, 0);
            (void)write(master, "tty-secret\n", 11);
            rb = tb_reset(&tb);
            uint8_t got = k_os_read_line_noecho(rb);
            dup2(saved0, 0);
            close(saved0);
            close(slave);
            close(master);
            chk(got == 1 && tb.hdr.len >= 10, "noecho pty");
        }
    }
#endif

    /* 4d. k_os_file_buf_free + async file read/write edge cases (empty path, cancel before poll, arm after done) */
    k_os_file_buf_free(0);
    {
        uint64_t tok = k_os_file_read_open(sl_of(""));
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        uint64_t res = 99;
        chk(ft->poll(ft->frame, &res) == K_TASK_POLL_READY && res == 0, "file_read empty path");
        k_os_task_waker w = { &g_wake_flags, rec_wake };
        chk(ft->arm(ft->frame, &w) == false, "file_read arm after done");
        ft->finish(ft->frame, K_TASK_SUCCEEDED, true);
    }
    {
        uint64_t tok = k_os_file_read_open(sl_of("/etc/hosts"));
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        ft->request_cancel(ft->frame);
        uint64_t res = 0;
        chk(ft->poll(ft->frame, &res) == K_TASK_POLL_ERROR, "file_read cancelled poll");
        k_os_file_read_discard(tok);
    }
    {
        /* Read real file to completion, then finish WITHOUT polling done so finish destroys rt->buf */
        char fpath[300];
        snprintf(fpath, sizeof fpath, "%s/rtest.txt", tmpdir);
        chk(k_os_write_file(sl_of(fpath), sl_of("hello")) == 1, "write rtest");
        uint64_t tok = k_os_file_read_open(sl_of(fpath));
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        uint64_t res = 0;
        chk(ft->poll(ft->frame, &res) == K_TASK_POLL_PENDING, "file_read start");
        k_os_sleep_ms(30);
        ft->finish(ft->frame, K_TASK_CANCELLED, true);
        /* Also test k_os_file_buf_free on real delivered buffer */
        uint64_t tok2 = k_os_file_read_open(sl_of(fpath));
        k_os_foreign_task *ft2 = (k_os_foreign_task *)(uintptr_t)tok2;
        while (ft2->poll(ft2->frame, &res) == K_TASK_POLL_PENDING) k_os_sleep_ms(2);
        chk(res != 0, "file_read got buf");
        k_os_file_buf_free(res);
        ft2->finish(ft2->frame, K_TASK_SUCCEEDED, true);
        unlink(fpath);
    }
    {
        uint64_t tok = k_os_file_write_open(sl_of(""), sl_of("x"), 0);
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        int32_t ok = 99;
        chk(ft->poll(ft->frame, &ok) == K_TASK_POLL_READY && ok == 0, "file_write empty path");
        k_os_task_waker w = { &g_wake_flags, rec_wake };
        chk(ft->arm(ft->frame, &w) == false, "file_write arm after done");
        ft->finish(ft->frame, K_TASK_SUCCEEDED, true);
    }
    {
        uint64_t tok = k_os_file_write_open(sl_of("/tmp/k_unused_w"), sl_of("x"), 0);
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        ft->request_cancel(ft->frame);
        int32_t ok = 0;
        chk(ft->poll(ft->frame, &ok) == K_TASK_POLL_ERROR, "file_write cancelled poll");
        k_os_file_write_discard(tok);
    }

    /* 4e. Timer & spawn_task edge cases: cancel before poll, arm after done, spawn timeout kill */
    {
        uint64_t tok = k_os_timer_open(500);
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        ft->request_cancel(ft->frame);
        int32_t r = 0;
        chk(ft->poll(ft->frame, &r) == K_TASK_POLL_ERROR, "timer cancelled poll");
        k_os_task_waker w = { &g_wake_flags, rec_wake };
        chk(ft->arm(ft->frame, &w) == false, "timer arm after cancel");
        k_os_timer_discard(tok);
    }
    {
        uint8_t slp_argv[] = "/bin/sleep\0""5\0";
        sl_u8 av = { slp_argv, sizeof(slp_argv) };
        uint64_t tok = k_os_spawn_task_open(av, sl_of(""), sl_of(""), 30);
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        int32_t code = 0;
        while (ft->poll(ft->frame, &code) == K_TASK_POLL_PENDING) k_os_sleep_ms(5);
        chk(code != 0, "spawn_task timeout killed child");
        k_os_task_waker w = { &g_wake_flags, rec_wake };
        chk(ft->arm(ft->frame, &w) == false, "spawn_task arm after done");
        ft->finish(ft->frame, K_TASK_SUCCEEDED, true);

        uint64_t tok2 = k_os_spawn_task_open(av, sl_of(""), sl_of(""), 1000);
        k_os_foreign_task *ft2 = (k_os_foreign_task *)(uintptr_t)tok2;
        ft2->request_cancel(ft2->frame);
        chk(ft2->poll(ft2->frame, &code) == K_TASK_POLL_ERROR, "spawn_task cancel before poll");
        k_os_spawn_task_discard(tok2);
    }

    /* 4f. Channels: invalid id, send waiter (full/space/closed), oversized send, cancel cascade wake, non-empty release */
    {
        uint64_t wt0 = k_os_chan_wait_open(0, 2);
        k_os_foreign_task *ft0 = (k_os_foreign_task *)(uintptr_t)wt0;
        int32_t r0 = 0;
        chk(ft0->poll(ft0->frame, &r0) == K_TASK_POLL_READY && r0 == -1, "chan wait invalid id");
        ft0->finish(ft0->frame, K_TASK_SUCCEEDED, true);

        uint64_t st0 = k_os_chan_send_open(0, sl_of("x"));
        k_os_foreign_task *sft0 = (k_os_foreign_task *)(uintptr_t)st0;
        uint8_t sr0 = 1;
        chk(sft0->poll(sft0->frame, &sr0) == K_TASK_POLL_READY && sr0 == 0, "chan send invalid id");
        sft0->finish(sft0->frame, K_TASK_SUCCEEDED, true);

        uint64_t ch = k_os_chan_open(1, 4);
        chk(ch > 0, "chan open cap=1 max=4");
        /* Oversized send -> returns 0 */
        uint64_t sob = k_os_chan_send_open(ch, sl_of("too-long-data"));
        k_os_foreign_task *sftb = (k_os_foreign_task *)(uintptr_t)sob;
        uint8_t srb = 1;
        chk(sftb->poll(sftb->frame, &srb) == K_TASK_POLL_READY && srb == 0, "chan send oversized");
        sftb->finish(sftb->frame, K_TASK_SUCCEEDED, true);

        /* Send waiter kind=1 when space available -> ready 1 */
        uint64_t sw1 = k_os_chan_wait_open(ch, 1);
        k_os_foreign_task *swft1 = (k_os_foreign_task *)(uintptr_t)sw1;
        int32_t swr = 0;
        chk(swft1->poll(swft1->frame, &swr) == K_TASK_POLL_READY && swr == 1, "chan wait kind=1 ready");
        swft1->finish(swft1->frame, K_TASK_SUCCEEDED, true);

        /* Fill channel (cap=1), arm 2 send waiters, recv 1 item -> wakes waiter1, then cancel waiter1 -> cascades to waiter2! */
        chk(k_os_chan_try_send(ch, sl_of("a")) == 1, "fill cap=1");
        uint32_t w1f = 0, w2f = 0;
        k_os_task_waker wk1 = { &w1f, rec_wake }, wk2 = { &w2f, rec_wake };
        uint64_t s1 = k_os_chan_send_open(ch, sl_of("b"));
        uint64_t s2 = k_os_chan_send_open(ch, sl_of("c"));
        k_os_foreign_task *f1 = (k_os_foreign_task *)(uintptr_t)s1;
        k_os_foreign_task *f2 = (k_os_foreign_task *)(uintptr_t)s2;
        uint8_t dummy_r = 0;
        chk(f1->poll(f1->frame, &dummy_r) == K_TASK_POLL_PENDING && f1->arm(f1->frame, &wk1), "arm s1");
        chk(f2->poll(f2->frame, &dummy_r) == K_TASK_POLL_PENDING && f2->arm(f2->frame, &wk2), "arm s2");
        rb = tb_reset(&tb);
        chk(k_os_chan_try_recv(ch, rb) == 1 && w1f == K_OS_WAKE_READY, "recv wakes s1");
        /* Cancel s1 BEFORE polling -> cascades wake to s2! */
        f1->request_cancel(f1->frame);
        chk(w2f == K_OS_WAKE_READY, "cancel s1 cascades to s2");
        chk(f1->poll(f1->frame, &dummy_r) == K_TASK_POLL_ERROR, "cancelled send poll");
        chk(f1->arm(f1->frame, &wk1) == false, "cancelled send arm");
        f1->finish(f1->frame, K_TASK_CANCELLED, true);
        /* Finish s2 with K_TASK_CANCELLED while ready_notified -> exercises finish cascade branch */
        uint64_t s3 = k_os_chan_wait_open(ch, 1);
        k_os_foreign_task *f3 = (k_os_foreign_task *)(uintptr_t)s3;
        f2->finish(f2->frame, K_TASK_CANCELLED, true);
        /* Also test recv waiter cancel cascade + close waking send waiter */
        chk(k_os_chan_try_send(ch, sl_of("x")) == 1, "refill");
        uint32_t w3f = 0;
        k_os_task_waker wk3 = { &w3f, rec_wake };
        chk(f3->poll(f3->frame, &swr) == K_TASK_POLL_PENDING && f3->arm(f3->frame, &wk3), "arm send waiter f3");
        k_os_chan_close(ch);
        chk(w3f == K_OS_WAKE_READY, "close wakes send waiter");
        chk(f3->poll(f3->frame, &swr) == K_TASK_POLL_READY && swr == -1, "closed send waiter -> -1");
        f3->finish(f3->frame, K_TASK_SUCCEEDED, true);
        /* Release channel while "x" is still buffered -> exercises ring item cleanup */
        k_os_chan_release(ch);

        /* Recv waiter cancel cascade */
        uint64_t ch2 = k_os_chan_open(2, 16);
        uint32_t r1f = 0, r2f = 0;
        k_os_task_waker rwk1 = { &r1f, rec_wake }, rwk2 = { &r2f, rec_wake };
        uint64_t rw1 = k_os_chan_wait_open(ch2, 2);
        uint64_t rw2 = k_os_chan_wait_open(ch2, 2);
        k_os_foreign_task *rf1 = (k_os_foreign_task *)(uintptr_t)rw1;
        k_os_foreign_task *rf2 = (k_os_foreign_task *)(uintptr_t)rw2;
        chk(rf1->poll(rf1->frame, &swr) == K_TASK_POLL_PENDING && rf1->arm(rf1->frame, &rwk1), "arm r1");
        chk(rf2->poll(rf2->frame, &swr) == K_TASK_POLL_PENDING && rf2->arm(rf2->frame, &rwk2), "arm r2");
        chk(k_os_chan_try_send(ch2, sl_of("m")) == 1 && r1f == K_OS_WAKE_READY, "send wakes r1");
        rf1->request_cancel(rf1->frame);
        chk(r2f == K_OS_WAKE_READY, "cancel r1 cascades to r2");
        chk(rf1->poll(rf1->frame, &swr) == K_TASK_POLL_ERROR, "cancelled wait poll");
        rf1->finish(rf1->frame, K_TASK_CANCELLED, true);
        rf2->finish(rf2->frame, K_TASK_CANCELLED, true);
        k_os_chan_release(ch2);
    }

    /* 4g. proc_spawn_ex: >16 env vars (realloc vec + owned + replace PATH), bad argv, bad cwd, reap */
    {
        chk(k_os_proc_spawn_ex(sl_of(""), sl_of(""), sl_of(""), 1, sl_of(""), 0, 0) == -1, "empty argv");
        uint8_t av_ok[] = "/bin/echo\0hi\0";
        sl_u8 av = { av_ok, sizeof(av_ok) };
        uint8_t bad_cwd[4] = { 'a', 0, 'b', 0 };
        sl_u8 bc = { bad_cwd, 4 };
        chk(k_os_proc_spawn_ex(av, bc, sl_of(""), 1, sl_of(""), 0, 0) == -1, "NUL in cwd");

        /* Build 24 env entries including PATH override so both owned and vec grow & replace */
        char envbuf[1024];
        size_t pos = 0;
        pos += (size_t)snprintf(envbuf + pos, sizeof(envbuf) - pos, "PATH=/usr/bin:/bin") + 1;
        for (int i = 0; i < 24; ++i)
            pos += (size_t)snprintf(envbuf + pos, sizeof(envbuf) - pos, "K_UNIT_ENV_%d=v%d", i, i) + 1;
        sl_u8 esl = { (uint8_t *)envbuf, (int64_t)pos };
        int64_t pid = k_os_proc_spawn_ex(av, sl_of(tmpdir), esl, 1, sl_of(""), 1, 0);
        chk(pid > 0, "spawn_ex with 25 env vars");
        k_os_sleep_ms(30);
        (void)k_os_proc_poll(pid, 100); /* triggers k_os_proc_try_reap on already-exited child */
        chk(k_os_proc_wait(pid) == 0, "proc_wait == 0");
        k_os_proc_close(pid);
    }

    /* Process startup redirects streams and preserves process groups and shell fallback. */
    {
        uint8_t shell_args[] = "/bin/sh\0-c\0IFS= read -r line; printf '%s/%s' \"$K_UNIT_INPUT\" \"$line\"; printf err >&2";
        int64_t pid = k_os_proc_spawn_ex((sl_u8){ shell_args, sizeof shell_args }, sl_of(""),
                                         sl_argv("K_UNIT_INPUT=value"), 1, sl_of("input\n"), 1, 1);
        chk(pid > 0 && k_os_proc_wait(pid) == 0, "spawn with stdin and environment");
        TestBuf buf;
        chk(k_os_proc_read_out(pid, tb_reset(&buf), 32) == 11 &&
            memcmp(buf.buf, "value/input", 11) == 0, "spawn stdout");
        chk(k_os_proc_read_err(pid, tb_reset(&buf), 32) == 3 &&
            memcmp(buf.buf, "err", 3) == 0, "spawn stderr");
        k_os_proc_close(pid);

        uint8_t sleep_args[] = "sh\0-c\0printf ready; exec sleep 5";
        pid = k_os_proc_spawn_ex((sl_u8){ sleep_args, sizeof sleep_args }, sl_of(""),
                                 sl_of(""), 1, sl_of(""), 1, 0);
        chk(pid > 0, "spawn with inherited PATH");
        chk((k_os_proc_poll(pid, 1000) & 1) != 0, "spawn child started in process group");
        pid_t child = (*k_os_proc_ex_slot(pid))->pid;
        chk(getpgid(child) == child, "spawn process group");
        chk(k_os_proc_kill(pid, SIGTERM) && k_os_proc_wait(pid) == 128 + SIGTERM,
            "spawn process group cancellation");
        k_os_proc_close(pid);

        char script[] = "/tmp/k_spawn_script_XXXXXX";
        const char body[] = "exit 23\n";
        int fd = mkstemp(script);
        chk(fd >= 0, "spawn fallback fixture");
        chk(write(fd, body, sizeof body - 1) == sizeof body - 1 &&
            fchmod(fd, S_IRUSR | S_IXUSR) == 0 && close(fd) == 0, "write executable script");
        pid = k_os_proc_spawn_ex(sl_argv(script), sl_of(""), sl_of(""), 1, sl_of(""), 1, 0);
        int rc = k_os_proc_wait(pid);
        k_os_proc_close(pid);
        unlink(script);
        chk(pid > 0 && rc == 23, "spawn falls back to shell for text executable");

        pid = k_os_proc_spawn_ex(sl_argv(script), sl_of(""), sl_of(""), 1, sl_of(""), 1, 0);
        chk(pid > 0 && k_os_proc_wait(pid) == 127, "spawn missing executable reports child status");
        k_os_proc_close(pid);
    }

    /* 4h. Net: UNIX domain socket loopback + async task error/cancel paths */
    {
        char sock_path[100];
        snprintf(sock_path, sizeof sock_path, "/tmp/k_u_%d.sock", (int)getpid());
        unlink(sock_path);
        int lfd = socket(AF_UNIX, SOCK_STREAM, 0);
        chk(lfd >= 0, "unix socket");
        struct sockaddr_un addr;
        memset(&addr, 0, sizeof addr);
        addr.sun_family = AF_UNIX;
        strncpy(addr.sun_path, sock_path, sizeof(addr.sun_path) - 1);
        chk(bind(lfd, (struct sockaddr *)&addr, sizeof addr) == 0 && listen(lfd, 2) == 0, "unix bind/listen");
        int64_t ch = k_net_connect_unix(sl_of(sock_path));
        chk(ch > 0, "k_net_connect_unix ok");
        int afd = accept(lfd, NULL, NULL);
        chk(afd >= 0, "unix accept");
        chk(k_net_write(ch, sl_of("ux")) == 2, "unix write");
        char ux[4] = { 0 };
        chk(read(afd, ux, 2) == 2 && memcmp(ux, "ux", 2) == 0, "unix read");
        k_net_close(ch);
        close(afd);
        close(lfd);
        unlink(sock_path);

        /* Invalid handle & cancelled async net tasks */
        uint64_t at1 = k_net_accept_task_open(-1, 10);
        k_os_foreign_task *af1 = (k_os_foreign_task *)(uintptr_t)at1;
        int64_t ar = 0;
        chk(af1->poll(af1->frame, &ar) == K_TASK_POLL_READY && ar == -1, "accept invalid handle");
        af1->finish(af1->frame, K_TASK_SUCCEEDED, true);

        uint64_t at2 = k_net_accept_task_open(1, 10);
        k_os_foreign_task *af2 = (k_os_foreign_task *)(uintptr_t)at2;
        af2->request_cancel(af2->frame);
        chk(af2->poll(af2->frame, &ar) == K_TASK_POLL_ERROR, "accept cancelled");
        k_net_accept_task_discard(at2);

        uint64_t ct1 = k_net_connect_tcp_task_open(sl_of(""), -1, 10);
        k_os_foreign_task *cf1 = (k_os_foreign_task *)(uintptr_t)ct1;
        k_task_poll cp = K_TASK_POLL_PENDING;
        for (int i = 0; i < 200 && cp == K_TASK_POLL_PENDING; ++i) {
            cp = cf1->poll(cf1->frame, &ar);
            if (cp == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        }
        chk(cp == K_TASK_POLL_READY && ar == -1, "connect invalid");
        cf1->finish(cf1->frame, K_TASK_SUCCEEDED, true);

        uint64_t ct2 = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), 9, 10);
        k_os_foreign_task *cf2 = (k_os_foreign_task *)(uintptr_t)ct2;
        cf2->request_cancel(cf2->frame);
        chk(cf2->poll(cf2->frame, &ar) == K_TASK_POLL_ERROR, "connect cancelled");
        k_net_connect_tcp_task_discard(ct2);

        uint64_t pt1 = k_net_poll_task_open(-1, 1, 10);
        k_os_foreign_task *pf1 = (k_os_foreign_task *)(uintptr_t)pt1;
        int32_t pr = 0;
        k_task_poll pp = K_TASK_POLL_PENDING;
        for (int i = 0; i < 200 && pp == K_TASK_POLL_PENDING; ++i) {
            pp = pf1->poll(pf1->frame, &pr);
            if (pp == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        }
        chk(pp == K_TASK_POLL_READY && pr == -1, "poll invalid");
        pf1->finish(pf1->frame, K_TASK_SUCCEEDED, true);

        uint64_t pt2 = k_net_poll_task_open(1, 1, 10);
        k_os_foreign_task *pf2 = (k_os_foreign_task *)(uintptr_t)pt2;
        pf2->request_cancel(pf2->frame);
        chk(pf2->poll(pf2->frame, &pr) == K_TASK_POLL_ERROR, "poll cancelled");
        k_net_poll_task_discard(pt2);
    }

    /* 4i. DLPack v0 & v1 export + deleter callbacks + invalid byte_offset & callback bridge bad id */
    {
        int64_t sh[1] = { 4 };
        int64_t st[1] = { 1 };
        sl_u8 sh_sl = { (uint8_t *)sh, sizeof sh };
        sl_u8 st_sl = { (uint8_t *)st, sizeof st };
        uint64_t t = k_dlpack_alloc_cpu(2, 32, 1, 1, sh_sl);
        chk(t != 0, "dlpack alloc");
        uint8_t dummy[4] = { 0 };
        sl_u8 dsl = { dummy, 4 };
        chk(k_dlpack_cpu_write(t, 1024, dsl) == 0, "dlpack write oob");
        uint64_t v0 = k_dlpack_to_v0(t, 1, sh_sl, st_sl, 0);
        chk(v0 != 0, "dlpack export v0");
        k_dlpack_delete_v0(v0);

        uint64_t t2 = k_dlpack_alloc_cpu(2, 32, 1, 1, sh_sl);
        uint64_t v1 = k_dlpack_to_v1(t2, 1, sh_sl, st_sl, 0, 0);
        chk(v1 != 0, "dlpack export v1");
        k_dlpack_delete_v1(v1);

        int32_t tag = 99;
        rb = tb_reset(&tb);
        chk(k_cb_bridge_try_recv(0, &tag, rb) == -1, "cb bridge invalid id");

        /* DLPack 0-rank out-of-bounds byte_offset validation */
        uint64_t t3 = k_dlpack_alloc_cpu(2, 32, 1, 1, sh_sl);
        sl_u8 empty_sl = { NULL, 0 };
        chk(k_dlpack_to_v0(t3, 0, empty_sl, empty_sl, 9999) == 0, "dlpack 0-rank oob");

        /* cb_bridge receiving a short (<4 byte) raw message sets out_tag = 0 */
        uint64_t br = k_cb_bridge_open(4);
        chk(br != 0, "cb bridge open");
        uint8_t short_msg[2] = { 0x11, 0x22 };
        sl_u8 short_sl = { short_msg, 2 };
        chk(k_os_chan_try_send(br, short_sl) == 1, "cb bridge raw short send");
        tag = 77;
        rb = tb_reset(&tb);
        chk(k_cb_bridge_try_recv(br, &tag, rb) == 1 && tag == 0, "cb bridge short tag==0");
        uint8_t payload[13];
        for (size_t i = 0; i < sizeof payload; ++i) payload[i] = (uint8_t)(i * 17u);
        for (int64_t len = 11; len <= (int64_t)sizeof payload; ++len) {
            chk(k_cb_bridge_post(br, -127, payload, len) == 1, "cb bridge varied post");
            rb = tb_reset(&tb);
            chk(k_cb_bridge_try_recv(br, &tag, rb) == 1 && tag == -127 &&
                tb.hdr.len == len && memcmp(tb.buf, payload, (size_t)len) == 0,
                "cb bridge preserved tag and payload across inline boundary");
        }
        k_cb_bridge_release(br);
    }

    /* 4j. Large file bulk read (>64KB), random_urandom + fallback, proc_spawn_ex 20+ envs & child failure */
    {
        char big_path[300];
        snprintf(big_path, sizeof big_path, "%s/big.bin", tmpdir);
        size_t big_sz = 140000;
        uint8_t *big_data = (uint8_t *)malloc(big_sz);
        chk(big_data != NULL, "alloc big_data");
        memset(big_data, 'Z', big_sz);
        sl_u8 big_sl = { big_data, (int64_t)big_sz };
        chk(k_os_write_file(sl_of(big_path), big_sl) == 1, "write big file");

        /* Bulk read in k_os_read_file */
        k_rhdr bhdr = { NULL, 0 };
        k_stack bstk;
        memset(&bstk, 0, sizeof bstk);
        uint8_t *big_out = (uint8_t *)malloc(big_sz + 131072);
        chk(big_out != NULL, "alloc big_out");
        bhdr.base = big_out;
        bstk.top = big_out;
        k_rref brref = { &bhdr, &bstk };
        chk(k_os_read_file(sl_of(big_path), brref) == 1 && bhdr.len == (int64_t)big_sz, "read_file bulk");
        free(big_out);

        /* Async file read >64KB (buffer growth loop L1460-1462) */
        uint64_t fr = k_os_file_read_open(sl_of(big_path));
        chk(fr != 0, "file_read_open big");
        k_os_foreign_task *frt = (k_os_foreign_task *)(uintptr_t)fr;
        uint64_t bid = 0;
        k_task_poll fp = K_TASK_POLL_PENDING;
        for (int i = 0; i < 400 && fp == K_TASK_POLL_PENDING; ++i) {
            fp = frt->poll(frt->frame, &bid);
            if (fp == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        }
        chk(fp == K_TASK_POLL_READY && bid != 0, "file_read big ready");
        k_os_file_buf_free(bid);
        frt->finish(frt->frame, K_TASK_SUCCEEDED, true);

        /* Direct /dev/urandom fallback + splitmix64 fallback */
        uint8_t rbytes[16] = { 0 };
        k_rt_fi_tag = "rt.os.getentropy_fail";
        chk(k_os_entropy(rbytes, sizeof rbytes) == 1, "random urandom fallback");
        k_rt_fi_tag = "rt.os.entropy_fail";
        uint64_t fb1 = k_os_random_u64();
        k_rt_fi_tag = "rt.os.entropy_fail";
        uint64_t fb2 = k_os_random_u64();
        chk(fb1 != fb2, "random_fallback_u64");

        /* proc_spawn_ex_flags with 20+ env entries (exercises realloc loops in k_os_build_envp)
           AND non-existent binary with pipe_out|pipe_err|stdin|cwd (exercises child setup + _exit(127)) */
        char env_buf[1024];
        size_t epos = 0;
        for (int i = 0; i < 24; ++i) {
            int n = snprintf(env_buf + epos, sizeof(env_buf) - epos, "K_COV_ENV_%02d=val_%d", i, i);
            epos += (size_t)n + 1;
        }
        sl_u8 env_sl = { (uint8_t *)env_buf, (int64_t)epos };
        sl_u8 bad_cmd = { (uint8_t *)"/nonexistent_k_cov_binary_xyz\0arg1\0", 35 };
        int64_t pid1 = k_os_proc_spawn_ex_flags(bad_cmd, sl_of(tmpdir), env_sl, sl_of("stdin-data"), 7);
        chk(pid1 > 0, "proc_spawn_ex bad_cmd");
        int32_t rc1 = k_os_proc_wait(pid1);
        chk(rc1 == 127, "proc_spawn_ex execvp fail -> 127");
        k_os_proc_close(pid1);

        /* Bad cwd -> chdir fails -> _exit(127) */
        int64_t pid2 = k_os_proc_spawn_ex_flags(sl_argv("/bin/echo"), sl_of("/nonexistent_k_cov_dir_xyz"), sl_of(""), sl_of(""), 3);
        chk(pid2 > 0, "proc_spawn_ex bad_cwd");
        chk(k_os_proc_wait(pid2) == 127, "proc_spawn_ex bad cwd -> 127");
        k_os_proc_close(pid2);

        /* Negative data len in k_os_chan_send_open */
        uint64_t ch = k_os_chan_open(2, 64);
        sl_u8 neg_sl = { NULL, -1 };
        uint64_t st = k_os_chan_send_open(ch, neg_sl);
        chk(st != 0, "chan_send_open neg");
        k_os_chan_send_discard(st);
        k_os_chan_release(ch);

        unlink(big_path);
        free(big_data);
    }

    /* 4k. Fault-injected OS/OOM error & rollback paths in runtime_os.h */
    {
        char fpath[300];
        snprintf(fpath, sizeof fpath, "%s/fi.txt", tmpdir);
        chk(k_os_write_file(sl_of(fpath), sl_of("hello")) == 1, "fi seed file");

        k_rt_fi_tag = "rt.os.fullfsync";
        chk(k_os_write_file_atomic(sl_of(fpath), sl_of("fsync-fallback")) == 1, "fi fullfsync fallback");

        k_rt_fi_tag = "rt.os.reader_oom";
        chk(k_os_reader_open(sl_of(fpath)) == 0, "fi reader_oom");

        k_rt_fi_tag = "rt.os.writer_oom";
        chk(k_os_writer_open(sl_of(fpath)) == 0, "fi writer_oom");
        rb = tb_reset(&tb);
        chk(k_os_read_file(sl_of(fpath), rb) && rb.hdr->len == 14 &&
            memcmp(rb.hdr->base, "fsync-fallback", 14) == 0, "failed writer allocation preserves existing data");
#ifdef __linux__
        uint64_t full = k_os_writer_open(sl_of("/dev/full"));
        chk(full != 0, "open device that rejects writes");
        int accepted = k_os_writer_write(full, sl_of("buffered"));
        int closed = k_os_writer_close(full);
        chk((!accepted || !closed) && !k_os_writer_close(full), "writer reports flush failure and retires its ID");
#endif

        k_rt_fi_tag = "rt.os.child_oom";
        chk(k_os_spawn(sl_argv("/bin/true"), sl_of(""), sl_of(""), 0) == -1, "fi child_oom");

        k_rt_fi_tag = "rt.os.write_eintr";
        chk(k_os_write_file(sl_of(fpath), sl_of("after-eintr")) == 1, "fi write_eintr");
        k_rt_fi_tag = "rt.os.write_err";
        chk(k_os_write_file(sl_of(fpath), sl_of("fail")) == 0, "fi write_err");
        k_rt_fi_tag = "rt.os.write_zero";
        chk(k_os_write_file(sl_of(fpath), sl_of("fail")) == 0, "fi write_zero");

        k_rt_fi_tag = "rt.os.listdir_oom";
        rb = tb_reset(&tb);
        chk(k_os_list_dir(sl_of(tmpdir), rb) == 0, "fi listdir_oom");

        k_rt_fi_tag = "rt.os.atomic_open_eexist";
        chk(k_os_write_file_atomic(sl_of(fpath), sl_of("retry")) == 1, "fi atomic_open_eexist");
        k_rt_fi_tag = "rt.os.atomic_open_fail";
        chk(k_os_write_file_atomic(sl_of(fpath), sl_of("fail")) == 0, "fi atomic_open_fail");

        k_rt_fi_tag = "rt.os.read_cancel";
        chk(k_os_file_read_into_buf(sl_of(fpath), NULL, NULL) == NULL, "fi read_cancel");
        k_rt_fi_tag = "rt.os.read_oom";
        chk(k_os_file_read_into_buf(sl_of(fpath), NULL, NULL) == NULL, "fi read_oom");

        /* Async file write fault paths */
        k_rt_fi_tag = "rt.os.write_eintr";
        chk(k_os_file_write_from_buf(sl_of(fpath), sl_of("cw-eintr"), 0, NULL, NULL) == 1, "fi cancellable eintr");
        k_rt_fi_tag = "rt.os.write_err";
        chk(k_os_file_write_from_buf(sl_of(fpath), sl_of("cw-err"), 0, NULL, NULL) == 0, "fi cancellable err");
        k_rt_fi_tag = "rt.os.atomic_open_eexist";
        chk(k_os_file_write_from_buf(sl_of(fpath), sl_of("cwa-eexist"), 1, NULL, NULL) == 1, "fi cancellable atomic eexist");
        k_rt_fi_tag = "rt.os.atomic_open_fail";
        chk(k_os_file_write_from_buf(sl_of(fpath), sl_of("cwa-fail"), 1, NULL, NULL) == 0, "fi cancellable atomic fail");

        /* Async timer / spawn / fileread / filewrite pthread_create fail */
        uint64_t tm = k_os_timer_open(10);
        k_os_foreign_task *tmt = (k_os_foreign_task *)(uintptr_t)tm;
        int32_t dummy_i32 = 0;
        k_rt_fi_tag = "rt.os.timer_thr";
        chk(tmt->poll(tmt->frame, &dummy_i32) == K_TASK_POLL_ERROR, "fi timer_thr");
        tmt->finish(tmt->frame, K_TASK_FAILED, true);

        uint64_t sp = k_os_spawn_task_open(sl_argv("/bin/true"), sl_of(""), sl_of(""), 100);
        k_os_foreign_task *spt = (k_os_foreign_task *)(uintptr_t)sp;
        k_rt_fi_tag = "rt.os.spawn_thr";
        chk(spt->poll(spt->frame, &dummy_i32) == K_TASK_POLL_READY && dummy_i32 == -1, "fi spawn_thr");
        spt->finish(spt->frame, K_TASK_SUCCEEDED, true);

        uint64_t fr2 = k_os_file_read_open(sl_of(fpath));
        k_os_foreign_task *fr2t = (k_os_foreign_task *)(uintptr_t)fr2;
        uint64_t dummy_u64 = 99;
        k_rt_fi_tag = "rt.os.fileread_thr";
        chk(fr2t->poll(fr2t->frame, &dummy_u64) == K_TASK_POLL_READY && dummy_u64 == 0, "fi fileread_thr");
        fr2t->finish(fr2t->frame, K_TASK_SUCCEEDED, true);

        uint64_t fw2 = k_os_file_write_open(sl_of(fpath), sl_of("x"), 0);
        k_os_foreign_task *fw2t = (k_os_foreign_task *)(uintptr_t)fw2;
        dummy_i32 = 1;
        k_rt_fi_tag = "rt.os.filewrite_thr";
        chk(fw2t->poll(fw2t->frame, &dummy_i32) == K_TASK_POLL_READY && dummy_i32 == 0, "fi filewrite_thr");
        fw2t->finish(fw2t->frame, K_TASK_SUCCEEDED, true);

        /* Channel open fault paths */
        k_rt_fi_tag = "rt.os.chan_ring_oom";
        chk(k_os_chan_open(4, 64) == 0, "fi chan_ring_oom");

        /* proc_spawn_ex fault paths */
        k_rt_fi_tag = "rt.os.proc_env_oom";
        chk(k_os_proc_spawn_ex_flags(sl_argv("/bin/true"), sl_of(""), sl_of(""), sl_of(""), 7) == -1, "fi proc_env_oom");
        k_rt_fi_tag = "rt.os.proc_fork_fail";
        chk(k_os_proc_spawn_ex_flags(sl_argv("/bin/true"), sl_of(""), sl_of(""), sl_of(""), 7) == -1, "fi proc_fork_fail");
        k_rt_fi_tag = "rt.os.proc_alloc_oom";
        chk(k_os_proc_spawn_ex_flags(sl_argv("/bin/true"), sl_of(""), sl_of(""), sl_of(""), 7) == -1, "fi proc_alloc_oom");

        /* Net outbound_ip fallback + accept/connect/poll task pthread_create failures */
        k_rt_fi_tag = "rt.os.local_ip_fail";
        rb = tb_reset(&tb);
        chk(k_net_outbound_ip(rb) == 1 && tb.hdr.len == 9 && memcmp(tb.buf, "127.0.0.1", 9) == 0, "fi local_ip fallback");

        int64_t ar = 0;
        uint64_t at3 = k_net_accept_task_open(1, 0);
        k_os_foreign_task *af3 = (k_os_foreign_task *)(uintptr_t)at3;
        k_rt_fi_tag = "rt.os.accept_thr";
        chk(af3->poll(af3->frame, &ar) == K_TASK_POLL_READY && ar == -1, "fi accept_thr");
        af3->finish(af3->frame, K_TASK_SUCCEEDED, true);

        uint64_t ct3 = k_net_connect_tcp_task_open(sl_of("localhost"), 9, 10);
        k_os_foreign_task *cf3 = (k_os_foreign_task *)(uintptr_t)ct3;
        k_rt_fi_tag = "rt.os.connect_pipe";
        chk(cf3->poll(cf3->frame, &ar) == K_TASK_POLL_READY && ar == -1, "fi connect_pipe");
        cf3->finish(cf3->frame, K_TASK_SUCCEEDED, true);

        uint64_t ct4 = k_net_connect_tcp_task_open(sl_of("localhost"), 9, 10);
        k_os_foreign_task *cf4 = (k_os_foreign_task *)(uintptr_t)ct4;
        k_rt_fi_tag = "rt.os.connect_thr";
        chk(cf4->poll(cf4->frame, &ar) == K_TASK_POLL_READY && ar == -1, "fi connect_thr");
        cf4->finish(cf4->frame, K_TASK_SUCCEEDED, true);

        uint64_t pt3 = k_net_poll_task_open(1, 1, 10);
        k_os_foreign_task *pf3 = (k_os_foreign_task *)(uintptr_t)pt3;
        k_rt_fi_tag = "rt.os.poll_thr";
        chk(pf3->poll(pf3->frame, &dummy_i32) == K_TASK_POLL_READY && dummy_i32 == -1, "fi poll_thr");
        pf3->finish(pf3->frame, K_TASK_SUCCEEDED, true);

        unlink(fpath);
    }

    rmdir(tmpdir);
}

static void *waker_thread_fn(void *arg) {
    k_os_sleep_ms(5);
    k_task_event_signal(arg, K_TASK_WAKE_READY);
    return NULL;
}
static void *null_ev_open(void) { return NULL; }

static void expect_child_exit(void (*fn)(void), const char *what) {
    fflush(NULL);
    pid_t pid = fork();
    chk(pid >= 0, "fork");
    if (pid == 0) {
        freopen("/dev/null", "wb", stderr);
        fn();
        _exit(0);
    }
    int st = 0;
    chk(waitpid(pid, &st, 0) == pid, "waitpid");
    chk((WIFEXITED(st) && WEXITSTATUS(st) != 0) || WIFSIGNALED(st), what);
}

static void panic_stack_ovf_null(void) { k_stack_overflow(NULL); }
static void panic_abort_oom(void) { k_rt_fi_tag = "rt.impl.abort_oom"; k_abort(0, "t.k", 1); }
static void panic_abort_oom_nofile(void) { k_rt_fi_tag = "rt.impl.abort_oom"; k_fail("boom", 4, NULL, 0); }
static void panic_sigaction_segv(void) { k_rt_fi_tag = "rt.impl.sigaction_segv"; k_regions_init(); }
static void panic_sigaction_bus(void) { k_rt_fi_tag = "rt.impl.sigaction_bus"; k_regions_init(); }
static void panic_mprotect_fail(void) {
    k_page_size = 4096;
    k_rt_fi_tag = "rt.impl.mprotect_fail";
    (void)k_os_reserve(4096, 8192);
}
static void panic_too_many_regions(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 1, 1);
    k_stack s1, s2;
    (void)k_reserve_region(&s1);
    (void)k_reserve_region(&s2);
}
static void panic_thr_neg_arg(void) { (void)k_thread_start(dummy_run, dummy_release, dummy_worker, NULL, -1, 1); }
static void panic_thr_args_oom(void) {
    int x = 1;
    k_rt_fi_tag = "rt.thr.args_oom";
    (void)k_thread_start(dummy_run, dummy_release, dummy_worker, &x, sizeof x, 1);
}
static void panic_thr_create_fail(void) {
    int x = 1;
    k_rt_fi_tag = "rt.thr.create_fail";
    (void)k_thread_start(dummy_run, dummy_release, dummy_worker, &x, sizeof x, 1);
}
static void panic_rt_stop_running(void) {
    int ms = 200;
    (void)k_thread_start(dummy_run, dummy_release, dummy_worker, &ms, sizeof ms, 1);
    k_rt_stop();
}
static void panic_holder_overflow(void) {
    k_task_holder_graph g;
    memset(&g, 0, sizeof g);
    g.count = g.capacity = (size_t)-1;
    int x = 0;
    k_task_holder_add(&g, &x, 4, NULL);
}
static void panic_dl_bad_lib(void) {
    char longname[K_OS_PATH_MAX + 64];
    memset(longname, 'a', sizeof(longname) - 1);
    longname[sizeof(longname) - 1] = 0;
    k_dllib lib = { longname, NULL, NULL, NULL };
    k_dl_bind(&lib, 1, NULL, 0);
}
static void child_sig_cancel_twice(void) {
    g_k_cancel_flag = 1;
    k_os_sig_cancel_handler(SIGINT);
}

static void test_runtime_extra_seams(void) {
    /* runtime_tasks.h: k_task_in_drive, open_event fail, scope_wait_for signaled wake */
    chk(!k_task_in_drive(NULL), "k_task_in_drive false");
    k_task_wait_ops bad_wops = { null_ev_open, k_task_event_close, k_task_event_signal,
                                 k_task_event_take, k_task_event_take_for };
    k_task_scope sc;
    memset(&sc, 0, sizeof sc);
    chk(k_task_scope_init(&sc, 2), "extra scope init");
    chk(k_task_scope_use_waiter(&sc, &bad_wops), "extra use bad waiter");
    k_task_ops park_ops = { err_task_poll, err_task_cancel, err_task_drain, err_task_finish, parked_task_arm };
    k_task_poll pend = K_TASK_POLL_PENDING;
    k_task tp;
    memset(&tp, 0, sizeof tp);
    chk(k_task_init(&tp, &pend, &park_ops) && k_task_scope_submit(&sc, &tp), "extra park task");
    chk(k_task_scope_step(&sc) == K_TASK_STEP_PENDING, "step with null event open");
    chk(sc.wait == NULL, "null event open clears wait");
    k_task_scope_shutdown(&sc);
    while (k_task_scope_step(&sc) != K_TASK_STEP_IDLE) {}
    chk(k_task_scope_release(&sc), "extra release 1");

    /* scope_wait_for woken by another thread -> hits L601-602 */
    k_task_wait_ops good_wops = { k_task_event_open, k_task_event_close, k_task_event_signal,
                                  k_task_event_take, k_task_event_take_for };
    memset(&sc, 0, sizeof sc);
    chk(k_task_scope_init(&sc, 2) && k_task_scope_use_waiter(&sc, &good_wops), "wake scope");
    memset(&tp, 0, sizeof tp);
    chk(k_task_init(&tp, &pend, &park_ops) && k_task_scope_submit(&sc, &tp), "wake task");
    chk(k_task_scope_step(&sc) == K_TASK_STEP_PENDING && sc.event != NULL, "wake parked");
    pthread_t wt;
    chk(pthread_create(&wt, NULL, waker_thread_fn, sc.event) == 0, "spawn waker");
    (void)k_task_scope_wait_for(&sc, 500);
    pthread_join(wt, NULL);
    k_task_scope_shutdown(&sc);
    while (k_task_scope_step(&sc) != K_TASK_STEP_IDLE) {}
    chk(k_task_scope_release(&sc), "wake release");

    /* runtime_impl.h: task_region cleanup inside k_release_regions (L370-374) */
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
    k_stack *ts = NULL;
    k_task_stack_open(&ts);
    uint8_t *base = ts->top;
    size_t bound = 2u << 20;
    memset(base, 0xa5, bound);
    k_stack *other = NULL;
    k_task_stack_open(&other);
    other->top[0] = 0x37;
    chk(other->top != base, "simultaneous task stacks have independent storage");
    k_task_stack_close(&ts);
    chk(!ts && k_task_idle && k_task_idle->region.base == base,
        "an idle stack kept only its reservation after rewinding");
    chk(!k_find_region(base), "idle task stack removed from fault registry");
    k_task_stack_open(&ts);
    chk(ts->top == base && k_find_region(base), "open reuses and registers the idle task stack");
    for (size_t offset = 0; offset < bound; offset += k_page_size)
        chk(base[offset] == 0, "reused task stack released pages above its rewound top");
    chk(other->top[0] == 0x37, "reusing a task stack preserves live storage");
    k_stack *third = NULL;
    k_task_stack_open(&third);
    k_task_stack_close(&ts);
    k_task_stack_close(&other);
    chk(k_task_idle && k_task_idle->region.base == base,
        "closing another stack leaves the idle reservation count at one");
    uint8_t small_bytes[] = { 0, 91, 255 };
    k_stack *result = NULL;
    uint8_t *copied = k_task_copy_result(&result, small_bytes, sizeof small_bytes);
    chk(result->top == copied + sizeof small_bytes && !k_find_region(copied),
        "a small task result uses exact storage");
    chk(k_trim_memory() && memcmp(copied, small_bytes, sizeof small_bytes) == 0,
        "trimming preserves a live exact task result");
    k_task_stack_close(&result);
    chk(result == NULL, "exact result cleanup clears its slot");
    (void)k_task_copy_result(&result, small_bytes, sizeof small_bytes);
    k_rt_stop();
    chk(!k_task_idle && !k_task_regions, "runtime stop releases idle and active task stacks");

    /* runtime_threads.h: k_task_event_open mutex/cond init failures */
    k_rt_fi_tag = "rt.thr.ev_mu";
    chk(k_task_event_open() == NULL, "fi ev_mu");
    k_rt_fi_tag = "rt.thr.ev_cv";
    chk(k_task_event_open() == NULL, "fi ev_cv");

    /* Panic/exit paths in isolated child processes (flushes profraw via k_end) */
    expect_child_exit(panic_stack_ovf_null, "panic_stack_ovf_null");
    expect_child_exit(panic_abort_oom, "panic_abort_oom");
    expect_child_exit(panic_abort_oom_nofile, "panic_abort_oom_nofile");
    expect_child_exit(panic_sigaction_segv, "panic_sigaction_segv");
    expect_child_exit(panic_sigaction_bus, "panic_sigaction_bus");
    expect_child_exit(panic_mprotect_fail, "panic_mprotect_fail");
    expect_child_exit(panic_too_many_regions, "panic_too_many_regions");
    expect_child_exit(panic_thr_neg_arg, "panic_thr_neg_arg");
    expect_child_exit(panic_thr_args_oom, "panic_thr_args_oom");
    expect_child_exit(panic_thr_create_fail, "panic_thr_create_fail");
    expect_child_exit(panic_rt_stop_running, "panic_rt_stop_running");
    expect_child_exit(panic_holder_overflow, "panic_holder_overflow");
    expect_child_exit(panic_dl_bad_lib, "panic_dl_bad_lib");
    expect_child_exit(child_sig_cancel_twice, "child_sig_cancel_twice");
}

static void panic_rt_start_twice(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 1, 1);
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 1, 1);
}
static void panic_fault_region(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
    k_stack s;
    (void)k_reserve_region(&s);
    k_region *r = &k_regions[k_nregions - 1];
    siginfo_t si;
    memset(&si, 0, sizeof si);
    si.si_addr = r->base + r->usable;
    k_fault_handler(SIGSEGV, &si, NULL);
}
static void panic_fault_native(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
    k_native_lo = 0x10000;
    k_native_hi = 0x20000;
    siginfo_t si;
    memset(&si, 0, sizeof si);
    si.si_addr = (void *)0x10010;
    k_fault_handler(SIGSEGV, &si, NULL);
}
static void panic_trim_outside(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
    k_stack s;
    (void)k_reserve_region(&s);
    uint8_t dummy[16];
    s.top = dummy;
    (void)k_trim_memory();
}
static void panic_reserve_min(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
    /* First hit halving (2M -> 1M) and succeed, then fail at K_REGION_MIN (1M) -> panic! */
    k_region_usable = 2u << 20;
    k_rt_fi_tag = "rt.impl.mmap_fail";
    k_stack s1, s2;
    (void)k_reserve_region(&s1);
    k_rt_fi_tag = "rt.impl.mmap_fail";
    (void)k_reserve_region(&s2);
}

static int erased_cancel_hits = 0;
static void dummy_erased_finish(void *box, k_task_state st, bool started, int64_t sp, const void *at) {
    (void)box; (void)started; (void)sp; (void)at;
    if (st == K_TASK_CANCELLED) erased_cancel_hits++;
}

static void test_runtime_wave8(void) {
    /* runtime_threads.h L565-575: k_qfree (empty and non-empty queue) */
    {
        k_queue q = NULL;
        k_qfree(&q);
        k_qinit(&q);
        int64_t v1 = 42, v2 = 99;
        chk(k_qput(&q, &v1, (int64_t)sizeof v1) == 1, "qput 1");
        chk(k_qput(&q, &v2, (int64_t)sizeof v2) == 1, "qput 2");
        k_qfree(&q);
        chk(q == NULL, "k_qfree clears queue");
    }

    /* runtime_tasks.h: k_erased_task_cancel, k_task_in_drive true, holder_graph growth & collision,
       scope_step re-append, k_task_child_init/poll/cancel/drain/drain_local */
    {
        k_erased_task_vtable vt = { NULL, NULL, NULL, dummy_erased_finish, NULL };
        k_erased_task_hdr hdr = { &vt };
        erased_cancel_hits = 0;
        k_erased_task_cancel((uint64_t)(uintptr_t)&hdr, 0, NULL);
        chk(erased_cancel_hits == 1, "k_erased_task_cancel called finish");
        k_erased_task_cancel(0, 0, NULL);

        k_task dummy_t;
        memset(&dummy_t, 0, sizeof dummy_t);
        k_task_drive drv = { &dummy_t, k_task_current_drive };
        k_task_current_drive = &drv;
        chk(k_task_in_drive(&dummy_t), "k_task_in_drive true");
        k_task_current_drive = drv.parent;

        k_task_holder_graph hg;
        memset(&hg, 0, sizeof hg);
        int items[20];
        for (int i = 0; i < 20; i++) {
            items[i] = i;
            k_task_holder_add(&hg, &items[i], sizeof(int), NULL);
        }
        /* Duplicate add hits seen[index] match path */
        k_task_holder_add(&hg, &items[3], sizeof(int), NULL);
        chk(hg.count == 20 && hg.capacity >= 20, "holder graph grew past 8");
        k_task_holder_compact(&hg);
        free(hg.ranges);
        free(hg.seen);

        /* Two pending tasks in scope to hit k_task_scope_step re-append (L535-538) */
        k_task_scope sc;
        memset(&sc, 0, sizeof sc);
        chk(k_task_scope_init(&sc, 2), "w8 scope init");
        k_task_ops pend_ops = { err_task_poll, err_task_cancel, err_task_drain, err_task_finish, NULL };
        k_task_poll st1 = K_TASK_POLL_PENDING, st2 = K_TASK_POLL_PENDING;
        k_task t1, t2;
        memset(&t1, 0, sizeof t1);
        memset(&t2, 0, sizeof t2);
        chk(k_task_init(&t1, &st1, &pend_ops) && k_task_scope_submit(&sc, &t1), "w8 submit t1");
        chk(k_task_init(&t2, &st2, &pend_ops) && k_task_scope_submit(&sc, &t2), "w8 submit t2");
        chk(k_task_scope_step(&sc) == K_TASK_STEP_PENDING, "w8 step re-append");
        k_task_scope_shutdown(&sc);
        while (k_task_scope_step(&sc) != K_TASK_STEP_IDLE) {}
        chk(k_task_scope_release(&sc), "w8 scope release");

        /* k_task_child_* helpers + k_task_child_arm + k_task_join_local + k_task_drain_local */
        k_task_child ch;
        memset(&ch, 0, sizeof ch);
        k_task_poll cst = K_TASK_POLL_PENDING;
        k_task_ops arm_ops = { err_task_poll, err_task_cancel, err_task_drain, err_task_finish, parked_task_arm };
        chk(k_task_child_init(&ch, &cst, &arm_ops), "child init");
        chk(k_task_child_poll(&ch) == K_TASK_POLL_PENDING, "child poll pending");
        k_task_waker dummy_wk = { NULL, NULL };
        chk(k_task_child_arm(&ch, &dummy_wk), "child arm");
        chk(k_task_child_drain(&ch), "child drain cancels & finishes");
        chk(k_task_child_poll(&ch) == K_TASK_POLL_ERROR, "child poll terminal error");
        k_task_scope_release(&ch.scope);
        chk(k_task_drain_local(NULL), "k_task_drain_local");

        /* k_task_child_poll READY + k_task_join_local + k_task_scope_wait_step (L584-591, 620, 645-652) */
        k_task_poll ready_st = K_TASK_POLL_READY;
        chk(k_task_join_local(&ready_st, &pend_ops), "k_task_join_local ready");
        memset(&ch, 0, sizeof ch);
        chk(k_task_child_init(&ch, &ready_st, &pend_ops), "child ready init");
        chk(k_task_child_poll(&ch) == K_TASK_POLL_READY, "child poll ready");
        k_task_scope_release(&ch.scope);

        /* k_task_scope_wait_step while WAITING woken by waker thread (L587-589) */
        {
            k_task_wait_ops gw = { k_task_event_open, k_task_event_close, k_task_event_signal,
                                   k_task_event_take, k_task_event_take_for };
            k_task_scope wsc;
            memset(&wsc, 0, sizeof wsc);
            chk(k_task_scope_init(&wsc, 2) && k_task_scope_use_waiter(&wsc, &gw), "wait_step scope");
            k_task_poll wst = K_TASK_POLL_PENDING;
            k_task wt_task;
            memset(&wt_task, 0, sizeof wt_task);
            chk(k_task_init(&wt_task, &wst, &arm_ops) && k_task_scope_submit(&wsc, &wt_task), "wait_step submit");
            chk(k_task_scope_step(&wsc) == K_TASK_STEP_PENDING && wsc.event != NULL, "wait_step park");
            pthread_t wthr;
            chk(pthread_create(&wthr, NULL, waker_thread_fn, wsc.event) == 0, "wait_step waker");
            (void)k_task_scope_wait_step(&wsc);
            pthread_join(wthr, NULL);
            k_task_scope_shutdown(&wsc);
            while (k_task_scope_step(&wsc) != K_TASK_STEP_IDLE) {}
            chk(k_task_scope_release(&wsc), "wait_step release");
        }
        /* Two tasks where head is parked and tail is ready -> hits k_task_scope_run_ready L535-538 */
        {
            k_task_wait_ops gw2 = { k_task_event_open, k_task_event_close, k_task_event_signal,
                                    k_task_event_take, k_task_event_take_for };
            k_task_scope rsc;
            memset(&rsc, 0, sizeof rsc);
            chk(k_task_scope_init(&rsc, 2) && k_task_scope_use_waiter(&rsc, &gw2), "rot scope");
            k_task_poll rp1 = K_TASK_POLL_PENDING, rp2 = K_TASK_POLL_READY;
            k_task rt1, rt2;
            memset(&rt1, 0, sizeof rt1);
            memset(&rt2, 0, sizeof rt2);
            chk(k_task_init(&rt1, &rp1, &arm_ops) && k_task_scope_submit(&rsc, &rt1), "rot t1");
            chk(k_task_init(&rt2, &rp2, &pend_ops) && k_task_scope_submit(&rsc, &rt2), "rot t2");
            /* First step runs rt1 (parks it and rotates), second step hits parked head -> L535-538! */
            (void)k_task_scope_step(&rsc);
            (void)k_task_scope_step(&rsc);
            k_task_scope_shutdown(&rsc);
            while (k_task_scope_step(&rsc) != K_TASK_STEP_IDLE) {}
            chk(k_task_scope_release(&rsc), "rot release");
        }
    }

    /* runtime_impl.h L2067-2080: quoted string escaping (", \, \n, \r, \t) */
    {
        uint8_t qbuf[64];
        int64_t qn = k_fmt_quoted(qbuf, (const uint8_t *)"a\"b\\c\nd\re\tf", 11);
        chk(qn > 11, "k_fmt_quoted escaped quotes/backslash/nl/cr/tab");
    }

    /* runtime_os.h Wave 8B: sig_cancel_handler, envp realloc >128, proc_poll no-pipes, spawn timeout,
       blocking connect, IPv6 local_port, k_net_read EAGAIN/EBADF, k_net_write/write_some EBADF,
       accept/connect undelivered finish + arm-when-done, dlpack v1 error paths */
    {
        /* L3775-3782: signal cancel handler first trigger */
        g_k_cancel_flag = 0;
        k_os_sig_cancel_handler(SIGINT);
        chk(g_k_cancel_flag == 1, "sig_cancel_handler sets flag");
        g_k_cancel_flag = 0;

        /* L3443-3447, 3462-3466: k_os_build_envp with >140 environ + >140 new env entries triggers BOTH vec & owned realloc */
        {
            char big_env[8192];
            size_t epos = 0;
            for (int i = 0; i < 140; i++) {
                char kname[32];
                snprintf(kname, sizeof kname, "K_W8_INH_%03d", i);
                setenv(kname, "1", 1);
                int n = snprintf(big_env + epos, sizeof(big_env) - epos, "K_W8_ENV_%03d=v%d", i, i);
                epos += (size_t)n + 1;
            }
            sl_u8 esl = { (uint8_t *)big_env, (int64_t)epos };
            const char *tb = access("/usr/bin/true", X_OK) == 0 ? "/usr/bin/true" : "/bin/true";
            /* inherit_env=1, no pipes -> triggers vec & owned realloc (L3443-3466) and nfds==0 in proc_poll (L3673-3674) */
            int64_t pid_e = k_os_proc_spawn_ex(sl_argv(tb), sl_of(""), esl, 1, sl_of(""), 0, 0);
            if (pid_e > 0) {
                (void)k_os_proc_poll(pid_e, 5);
                /* Manually reap to also test waitpid ECHILD path (L3730-3731) */
                k_os_proc_ex *px = *k_os_proc_ex_slot(pid_e);
                if (px && !px->done) {
                    while (waitpid(px->pid, NULL, 0) < 0 && errno == EINTR) {}
                    chk(k_os_proc_wait(pid_e) == -1, "proc_wait ECHILD -> -1");
                }
                k_os_proc_close(pid_e);
            }
            for (int i = 0; i < 140; i++) {
                char kname[32];
                snprintf(kname, sizeof kname, "K_W8_INH_%03d", i);
                unsetenv(kname);
            }
            /* Also exercise k_os_resource_dir (L1048-1079) */
            TestBuf rdtb;
            k_rref rdrb = tb_reset(&rdtb);
            chk(k_os_resource_dir(rdrb) == 1 && rdtb.hdr.len > 0, "k_os_resource_dir non-empty");
        }

        /* L1601, L1605: k_os_write_file_atomic & k_os_file_write_from_buf rename fail on directory target -> unlink(t) */
        {
            char adir[256];
            snprintf(adir, sizeof adir, "/tmp/k_rt_atomic_dir_%d", (int)getpid());
            mkdir(adir, 0755);
            chk(k_os_write_file_atomic(sl_of(adir), sl_of("abc")) == 0, "write_file_atomic onto dir fails & unlinks temp");
            chk(k_os_file_write_from_buf(sl_of(adir), sl_of("abc"), 1, NULL, NULL) == 0, "file_write_from_buf atomic onto dir fails & unlinks temp");
            rmdir(adir);
        }

        /* L3924-3925: bind failure on already-bound port; L3940: AF_UNIX socket local_port -> -1; L3887: timed connect refused */
        {
            int64_t lb = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
            chk(lb > 0, "listen lb");
            int32_t bp = k_net_local_port(lb);
            chk(k_net_listen_tcp(sl_of("127.0.0.1"), bp) == -1, "bind duplicate port fails");
            /* Connect to a non-listening closed socket in timed mode -> L3887 */
            chk(k_net_connect_tcp(sl_of("127.0.0.1"), 1, 200) == -1, "timed connect refused");
            /* Non-listening socket passed to accept_worker -> accept EINVAL -> L4220-4221 */
            int usock = socket(AF_UNIX, SOCK_STREAM, 0);
            if (usock >= 0) {
                chk(k_net_local_port((int64_t)usock + 1) == -1, "AF_UNIX local_port -> -1");
                close(usock);
            }
            /* Connect worker refused port -> L4419-4421 */
            uint64_t ctf = k_net_connect_tcp_task_open(sl_of("localhost"), 1, 200);
            k_os_foreign_task *cff = (k_os_foreign_task *)(uintptr_t)ctf;
            k_net_connect_task *csf = (k_net_connect_task *)cff->frame;
            k_net_cancel_pipe_close(csf->cancel_pipe);
            (void)k_net_connect_worker(csf);
            chk(csf->done == 1 && csf->result == -1, "connect_worker refused -> -1");
            cff->finish(cff->frame, K_TASK_SUCCEEDED, true);
            k_net_close(lb);
        }

        /* L1872-1875: async spawn timeout kill */
        {
            const char *sleep_bin = access("/bin/sleep", X_OK) == 0 ? "/bin/sleep" : "/usr/bin/sleep";
            char sa[64];
            size_t sl1 = strlen(sleep_bin);
            memcpy(sa, sleep_bin, sl1 + 1);
            memcpy(sa + sl1 + 1, "2", 2);
            sl_u8 s_argv = { (uint8_t *)sa, (int64_t)(sl1 + 3) };
            uint64_t st_to = k_os_spawn_task_open(s_argv, sl_of(""), sl_of(""), 15);
            k_os_foreign_task *sft = (k_os_foreign_task *)(uintptr_t)st_to;
            int32_t ec = 0;
            while (sft->poll(sft->frame, &ec) == K_TASK_POLL_PENDING) k_os_sleep_ms(2);
            chk(ec != 0, "spawn_task timeout killed");
            sft->finish(sft->frame, K_TASK_SUCCEEDED, true);
        }

        /* L3938-3941: IPv6 local_port + invalid socket local_port */
        int64_t l6 = k_net_listen_tcp(sl_of("::1"), 0);
        if (l6 > 0) {
            chk(k_net_local_port(l6) > 0, "ipv6 local_port");
            k_net_close(l6);
        }
        chk(k_net_local_port(999999) == -1, "invalid fd local_port -> -1");

        /* L7163, 7215-7217: dlpack from_v1(0) & to_v1 bad shape */
        chk(k_dlpack_from_v1(0) == 0, "dlpack_from_v1(0)");
        int64_t sh1[1] = { 2 }, st1[1] = { 1 };
        uint64_t dv1 = k_dlpack_alloc_cpu(2, 32, 1, 1, (sl_u8){ (uint8_t *)sh1, sizeof sh1 });
        chk(dv1 != 0, "dlpack alloc for to_v1 err");
        chk(k_dlpack_to_v1(dv1, 2, (sl_u8){ (uint8_t *)sh1, sizeof sh1 },
                           (sl_u8){ (uint8_t *)st1, sizeof st1 }, 0, 0) == 0, "dlpack_to_v1 bad shape");
    }

    /* runtime_os.h: child_oom, spawn_thr, k_net_listen_tcp empty host, k_cb_bridge_wait_discard, dlpack negative stride & empty */
    {
        const char *true_bin = access("/usr/bin/true", X_OK) == 0 ? "/usr/bin/true" : "/bin/true";
        k_rt_fi_tag = "rt.os.child_oom";
        chk(k_os_spawn(sl_argv(true_bin), sl_of(""), sl_of(""), 100) == -1, "fi child_oom");
        k_rt_fi_tag = NULL;

        uint64_t st_tok = k_os_spawn_task_open(sl_argv(true_bin), sl_of(""), sl_of(""), 100);
        k_os_foreign_task *sf = (k_os_foreign_task *)(uintptr_t)st_tok;
        int32_t exit_code = 0;
        k_rt_fi_tag = "rt.os.spawn_thr";
        chk(sf->poll(sf->frame, &exit_code) == K_TASK_POLL_READY && exit_code == -1, "fi spawn_thr");
        sf->finish(sf->frame, K_TASK_SUCCEEDED, true);
        k_rt_fi_tag = NULL;

        /* Async file read cancelled during worker execution (hits L2097-2098) */
        {
            uint64_t fr_c = k_os_file_read_open(sl_of("/usr/bin/true"));
            k_os_foreign_task *frt = (k_os_foreign_task *)(uintptr_t)fr_c;
            uint64_t bid = 0;
            frt->request_cancel(frt->frame);
            /* Trigger worker with cancelled already set via direct poll */
            k_os_file_read_task *fr_st = (k_os_file_read_task *)frt->frame;
            fr_st->cancelled = 1;
            (void)k_os_file_read_worker(fr_st);
            fr_st->started = 1;
            chk(frt->poll(frt->frame, &bid) == K_TASK_POLL_READY && bid == 0, "file_read cancelled worker");
            frt->finish(frt->frame, K_TASK_CANCELLED, true);
        }

        int64_t l0 = k_net_listen_tcp(sl_of(""), 0);
        chk(l0 > 0, "listen_tcp empty host -> 0.0.0.0");
        int32_t l0_port = k_net_local_port(l0);
        /* k_net_read / k_net_read_some EAGAIN (-2) and EBADF (-1), k_net_write/write_some EBADF, blocking connect (L3887-3891, 3980-3982, 4022-4024, 4050-4052) */
        {
            int64_t c0 = k_net_connect_tcp(sl_of("127.0.0.1"), l0_port, 0);
            int64_t s0 = k_net_accept(l0, 2000);
            chk(c0 > 0 && s0 > 0, "loopback pair blocking connect");
            int sfd = k_net_hold(s0);
            chk(sfd >= 0 && (fcntl(sfd, F_GETFL, 0) & O_NONBLOCK), "stream socket is nonblocking");
            k_net_drop(s0);
            int64_t raw = (int64_t)sfd + 1;
            chk(k_net_nonblocking_io(s0) && !k_net_nonblocking_io(raw), "only managed handles wait in sync read");
            TestBuf tb2;
            k_rref rb2 = tb_reset(&tb2);
            chk(k_net_read(raw, rb2, 16) == -2, "raw k_net_read EAGAIN -> -2");
            chk(k_net_set_timeout(s0, 20, -1), "set receive timeout");
            chk(k_net_read(s0, rb2, 16) == -2, "managed k_net_read timeout -> -2");
            rb2 = tb_reset(&tb2);
            chk(k_net_read_some(s0, rb2, 16) == -2, "read_some EAGAIN -> -2");
            k_net_close(s0);
            k_net_close(c0);
            rb2 = tb_reset(&tb2);
            chk(k_net_read(s0, rb2, 16) == -1, "k_net_read EBADF -> -1");
            rb2 = tb_reset(&tb2);
            chk(k_net_read_some(s0, rb2, 16) == -1, "read_some EBADF -> -1");
            chk(k_net_write(s0, sl_of("x")) == -1, "k_net_write EBADF -> -1");
            chk(k_net_write_some(s0, sl_of("x")) == -1, "k_net_write_some EBADF -> -1");
            /* Blocking connect failure (L3890) */
            chk(k_net_connect_tcp(sl_of("127.0.0.1"), 1, 0) == -1, "blocking connect fail");
        }
        /* accept/connect arm-when-done (L4317-4319, 4517-4519) & undelivered finish (L4305-4307, 4504-4506) */
        {
            int64_t cu = k_net_connect_tcp(sl_of("127.0.0.1"), l0_port, 2000);
            chk(cu > 0, "connect for undelivered accept");
            uint64_t atu = k_net_accept_task_open(l0, 200);
            k_os_foreign_task *afu = (k_os_foreign_task *)(uintptr_t)atu;
            k_net_accept_task *asu = (k_net_accept_task *)afu->frame;
            asu->cancel_pipe[0] = -1; asu->cancel_pipe[1] = -1;
            (void)k_net_accept_worker(asu);
            chk(asu->done == 1 && asu->result > 0, "accept_worker produced undelivered sock");
            k_os_task_waker dw = { NULL, NULL };
            chk(!afu->arm(afu->frame, &dw), "accept_arm returns false when done");
            afu->finish(afu->frame, K_TASK_CANCELLED, true);
            k_net_close(cu);

            uint64_t ctu = k_net_connect_tcp_task_open(sl_of("localhost"), l0_port, 500);
            k_os_foreign_task *cfu = (k_os_foreign_task *)(uintptr_t)ctu;
            k_net_connect_task *csu = (k_net_connect_task *)cfu->frame;
            k_net_cancel_pipe_close(csu->cancel_pipe);
            (void)k_net_connect_worker(csu);
            chk(csu->done == 1 && csu->result > 0, "connect_worker produced undelivered sock");
            chk(!cfu->arm(cfu->frame, &dw), "connect_arm returns false when done");
            cfu->finish(cfu->frame, K_TASK_CANCELLED, true);
            int64_t ac_drop = k_net_accept(l0, 100);
            if (ac_drop > 0) k_net_close(ac_drop);
        }
        /* async accept on non-blocking listener with cancel before ready */
        uint64_t at_tok = k_net_accept_task_open(l0, 200);
        k_os_foreign_task *af = (k_os_foreign_task *)(uintptr_t)at_tok;
        int64_t acc_r = 0;
        chk(af->poll(af->frame, &acc_r) == K_TASK_POLL_PENDING, "accept_task pending");
        af->request_cancel(af->frame);
        while (af->poll(af->frame, &acc_r) == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        af->finish(af->frame, K_TASK_CANCELLED, true);

        /* async accept cancelled right after connection arrives (hits L4229-4231) */
        {
            int64_t c1 = k_net_connect_tcp(sl_of("127.0.0.1"), l0_port, 2000);
            chk(c1 > 0, "connect for cancelled accept");
            uint64_t at2 = k_net_accept_task_open(l0, 200);
            k_os_foreign_task *af2 = (k_os_foreign_task *)(uintptr_t)at2;
            k_net_accept_task *ast2 = (k_net_accept_task *)af2->frame;
            ast2->cancelled = 1;
            /* Run worker directly with a ready connection and cancelled=1 */
            ast2->cancel_pipe[0] = -1;
            ast2->cancel_pipe[1] = -1;
            (void)k_net_accept_worker(ast2);
            chk(ast2->done == 1 && ast2->result == -1, "accept_worker cancelled closes res");
            af2->finish(af2->frame, K_TASK_CANCELLED, true);
            k_net_close(c1);
        }

        /* async connect cancelled right after connect succeeds (hits L4428-4430) */
        {
            uint64_t ct_c = k_net_connect_tcp_task_open(sl_of("localhost"), l0_port, 500);
            k_os_foreign_task *cf_c = (k_os_foreign_task *)(uintptr_t)ct_c;
            k_net_connect_task *cst = (k_net_connect_task *)cf_c->frame;
            cst->cancelled = 1;
            k_net_cancel_pipe_close(cst->cancel_pipe);
            (void)k_net_connect_worker(cst);
            chk(cst->done == 1 && cst->result == -1, "connect_worker cancelled closes res");
            cf_c->finish(cf_c->frame, K_TASK_CANCELLED, true);
            int64_t acc_d = k_net_accept(l0, 100);
            if (acc_d > 0) k_net_close(acc_d);
        }

        /* async accept on closed fd (hits L4220-4221) */
        {
            uint64_t at_bad = k_net_accept_task_open(l0, 0);
            k_os_foreign_task *af_bad = (k_os_foreign_task *)(uintptr_t)at_bad;
            k_net_accept_task *ast_bad = (k_net_accept_task *)af_bad->frame;
            ast_bad->cancel_pipe[0] = -1;
            ast_bad->cancel_pipe[1] = -1;
            (void)k_net_accept_worker(ast_bad);
            chk(ast_bad->done == 1 && ast_bad->result == 0, "accept_worker timeout 0 -> 0");
            af_bad->finish(af_bad->frame, K_TASK_SUCCEEDED, true);
        }
        k_net_close(l0);

        uint64_t br = k_cb_bridge_open(4);
        uint64_t wt = k_cb_bridge_wait_open(br);
        k_cb_bridge_wait_discard(wt);
        k_cb_bridge_close(br);
        k_cb_bridge_release(br);

        /* DLPack empty shape export (L6973) & negative stride (L6999) & to_v0 invalid shape */
        int64_t shp0[1] = { 0 };
        int64_t str0[1] = { 1 };
        uint64_t d0 = k_dlpack_alloc_cpu(2, 32, 1, 1,
            (sl_u8){ (uint8_t *)shp0, sizeof shp0 });
        if (d0) {
            uint64_t v0_emp = k_dlpack_to_v0(d0, 1,
                (sl_u8){ (uint8_t *)shp0, sizeof shp0 },
                (sl_u8){ (uint8_t *)str0, sizeof str0 }, 0);
            if (v0_emp) k_dlpack_delete_v0(v0_emp);
        }
        int64_t shp2[1] = { 2 };
        int64_t str2[1] = { 1 };
        uint64_t d1 = k_dlpack_alloc_cpu(2, 32, 1, 1,
            (sl_u8){ (uint8_t *)shp2, sizeof shp2 });
        chk(d1 != 0, "dlpack alloc d1");
        int64_t neg_str[1] = { -1 };
        uint64_t v0_neg = k_dlpack_to_v0(d1, 1,
            (sl_u8){ (uint8_t *)shp2, sizeof shp2 },
            (sl_u8){ (uint8_t *)neg_str, sizeof neg_str }, 4);
        chk(v0_neg != 0, "dlpack_to_v0 negative stride valid");
        k_dlpack_delete_v0(v0_neg);
        uint64_t d2 = k_dlpack_alloc_cpu(2, 32, 1, 1,
            (sl_u8){ (uint8_t *)shp2, sizeof shp2 });
        chk(d2 != 0, "dlpack alloc d2");
        uint64_t v0_bad = k_dlpack_to_v0(d2, 2,
            (sl_u8){ (uint8_t *)shp2, sizeof shp2 },
            (sl_u8){ (uint8_t *)str2, sizeof str2 }, 0);
        chk(v0_bad == 0, "dlpack_to_v0 bad shape bytes rejected");
        uint64_t d3 = k_dlpack_alloc_cpu(2, 32, 1, 1,
            (sl_u8){ (uint8_t *)shp2, sizeof shp2 });
        chk(d3 != 0, "dlpack alloc d3");
        chk(k_dlpack_to_v0(d3, 1,
            (sl_u8){ (uint8_t *)shp2, sizeof shp2 },
            (sl_u8){ (uint8_t *)neg_str, sizeof neg_str }, 0) == 0, "dlpack_to_v0 negative stride underflow rejected");
    }

    /* runtime_os.h: spawn_worker ECHILD, proc_read_fd EBADF, sig_cancel_handler 2nd sig, poll EINTR, connect timeout */
    {
        const char *true_bin = access("/usr/bin/true", X_OK) == 0 ? "/usr/bin/true" : "/bin/true";
        uint64_t sp_tok = k_os_spawn_task_open(sl_argv(true_bin), sl_of(""), sl_of(""), 100);
        chk(sp_tok != 0, "spawn_task_open for ECHILD");
        k_os_foreign_task *sp_ft = (k_os_foreign_task *)(uintptr_t)sp_tok;
        k_os_spawn_task *sp_st = (k_os_spawn_task *)sp_ft->frame;
        int wst = 0;
        while (waitpid(sp_st->pid, &wst, 0) < 0 && errno == EINTR) {}
        (void)k_os_spawn_worker(sp_st);
        chk(sp_st->done == 1 && sp_st->reaped == 1 && sp_st->exit_code == -1, "spawn_worker ECHILD -> -1");
        sp_ft->finish(sp_ft->frame, K_TASK_SUCCEEDED, true);

        int pbad[2] = { -1, -1 };
        chk(pipe(pbad) == 0, "pipe for EBADF");
        int closed_fd = pbad[0];
        close(pbad[0]);
        close(pbad[1]);
        TestBuf ebb;
        k_rref ebr = tb_reset(&ebb);
        chk(k_os_proc_read_fd(&closed_fd, ebr, 16) == -1, "proc_read_fd EBADF -> -1");

        g_k_cancel_flag = 1;
        k_os_sig_cancel_handler(SIGURG);
        g_k_cancel_flag = 0;

        int pei[2] = { -1, -1 };
        chk(pipe(pei) == 0, "pipe for poll EINTR");
        struct sigaction sa_new, sa_old;
        memset(&sa_new, 0, sizeof sa_new);
        sa_new.sa_handler = usr1_noop_handler;
        sigemptyset(&sa_new.sa_mask);
        sa_new.sa_flags = 0;
        chk(sigaction(SIGUSR1, &sa_new, &sa_old) == 0, "sigaction SIGUSR1");
        g_usr1_hits = 0;
        pthread_t self_thr = pthread_self();
        pthread_t kick_thr;
        chk(pthread_create(&kick_thr, NULL, usr1_kick_thread, &self_thr) == 0, "pthread_create usr1 kick");
        short rev = 0;
        int pr_ei = k_net_poll_cancellable(pei[0], POLLIN, -1, 40,
                                           k_os_clock_ns() + 40LL * 1000000LL, &rev);
        pthread_join(kick_thr, NULL);
        sigaction(SIGUSR1, &sa_old, NULL);
        close(pei[0]);
        close(pei[1]);
        chk(pr_ei == 0 && g_usr1_hits >= 1, "poll_cancellable EINTR retry then timeout");

        uint64_t ct_to = k_net_connect_tcp_task_open(sl_of("192.0.2.1"), 81, 15);
        if (ct_to) {
            k_os_foreign_task *cf_to = (k_os_foreign_task *)(uintptr_t)ct_to;
            int64_t cr_to = 0;
            while (cf_to->poll(cf_to->frame, &cr_to) == K_OS_POLL_PENDING) k_os_sleep_ms(2);
            if (cr_to > 0) k_net_close(cr_to);
            cf_to->finish(cf_to->frame, K_TASK_SUCCEEDED, true);
        }
    }

    /* runtime_impl.h L103-107: contained k_fail captures message and longjmps */
    {
        k_contained cbox;
        memset(&cbox, 0, sizeof cbox);
        k_contained *prev = k_contain;
        k_contain = &cbox;
        if (k_setjmp(cbox.jump) == 0) {
            k_fail("contained", 9, "test.k", 7);
        }
        k_contain = prev;
        chk(cbox.msg != NULL && cbox.len > 0, "k_fail contained captured message");
        free(cbox.msg);
    }

    /* runtime_os.h L4215-4222: accept worker on readable non-socket pipe fd -> ENOTSOCK */
    {
        int pfd[2] = { -1, -1 };
        chk(pipe(pfd) == 0, "pipe for accept ENOTSOCK");
        char b = 'x';
        ssize_t nw = write(pfd[1], &b, 1);
        (void)nw;
        uint64_t tok = k_net_accept_task_open((int64_t)pfd[0] + 1, 500);
        chk(tok != 0, "accept task open on pipe fd");
        const k_foreign_task *ft = (const k_foreign_task *)(uintptr_t)tok;
        int64_t res = 123;
        int spins = 0;
        while (ft->poll(ft->frame, &res) == K_OS_POLL_PENDING && spins++ < 500)
            k_os_sleep_ms(1);
        chk(res == -1, "accept on pipe fd returns -1");
        ft->finish(ft->frame, K_TASK_SUCCEEDED, true);
        close(pfd[0]);
        close(pfd[1]);
    }

    expect_child_exit(panic_rt_start_twice, "panic_rt_start_twice");
    expect_child_exit(panic_fault_region, "panic_fault_region");
    expect_child_exit(panic_fault_native, "panic_fault_native");
    expect_child_exit(panic_trim_outside, "panic_trim_outside");
    expect_child_exit(panic_reserve_min, "panic_reserve_min");
}

static void test_macos_bundle_res(const char *self_exe) {
#ifdef __APPLE__
    char dir[] = "/tmp/k_rt_bundle_XXXXXX";
    if (!mkdtemp(dir)) return;
    char app[512], contents[512], macos[512], resources[512], dst[512];
    snprintf(app, sizeof app, "%s/T.app", dir);
    snprintf(contents, sizeof contents, "%s/Contents", app);
    snprintf(macos, sizeof macos, "%s/MacOS", contents);
    snprintf(resources, sizeof resources, "%s/Resources", contents);
    snprintf(dst, sizeof dst, "%s/rtunit", macos);
    if (mkdir(app, 0755) == 0 && mkdir(contents, 0755) == 0 &&
        mkdir(macos, 0755) == 0 && mkdir(resources, 0755) == 0) {
        FILE *in = fopen(self_exe, "rb");
        FILE *out = in ? fopen(dst, "wb") : NULL;
        if (in && out) {
            char buf[16384];
            size_t n;
            while ((n = fread(buf, 1, sizeof buf, in)) > 0) fwrite(buf, 1, n, out);
        }
        if (in) fclose(in);
        if (out) fclose(out);
        chmod(dst, 0755);
        pid_t pid = fork();
        if (pid == 0) {
            char *av[] = { dst, (char *)"--bundle-res", NULL };
            execv(dst, av);
            _exit(127);
        }
        if (pid > 0) {
            int st = 0;
            waitpid(pid, &st, 0);
            chk(WIFEXITED(st) && WEXITSTATUS(st) == 0, "macos .app bundle resource_dir");
        }
        unlink(dst);
        rmdir(resources);
        rmdir(macos);
        rmdir(contents);
        rmdir(app);
    }
    rmdir(dir);
#else
    (void)self_exe;
#endif
}
#else /* _WIN32 */

static DWORD WINAPI win_close_handle_later(LPVOID arg) {
    HANDLE h = (HANDLE)arg;
    Sleep(20);
    CloseHandle(h);
    return 0;
}

static HANDLE WINAPI win_fake_create_event_null(void) { return NULL; }
static int WINAPI win_pending_connect(k_ws_socket sock, const void *addr, int size) {
    (void)sock; (void)addr; (void)size;
    return -1;
}
static int WINAPI win_would_block(void) { return K_WSA_EWOULDBLOCK; }
static k_ws_close_event_fn g_real_close_event_fn = NULL;
static k_win_net_connect_task *g_win_cancel_conn = NULL;
static BOOL WINAPI win_cancelling_close_event(HANDLE ev) {
    if (g_win_cancel_conn) {
        EnterCriticalSection(&g_win_cancel_conn->mu);
        g_win_cancel_conn->cancelled = 1;
        LeaveCriticalSection(&g_win_cancel_conn->mu);
    }
    return g_real_close_event_fn ? g_real_close_event_fn(ev) : TRUE;
}

static DWORD WINAPI win_named_pipe_server(LPVOID arg) {
    HANDLE hp = (HANDLE)arg;
    BOOL conn = ConnectNamedPipe(hp, NULL) || GetLastError() == ERROR_PIPE_CONNECTED;
    if (conn) {
        char buf[8] = { 0 };
        DWORD total = 0;
        while (total < 4) {
            DWORD got = 0;
            if (!ReadFile(hp, buf + total, 4 - total, &got, NULL) || got == 0) break;
            total += got;
        }
        if (total == 4) {
            Sleep(15);
            DWORD put = 0;
            WriteFile(hp, "PONG", 4, &put, NULL);
            FlushFileBuffers(hp);
            Sleep(10);
        }
    }
    CloseHandle(hp);
    return 0;
}

static void expect_win_child_exit(const char *mode, const char *what) {
    char exe_path[MAX_PATH];
    DWORD elen = GetModuleFileNameA(NULL, exe_path, MAX_PATH);
    chk(elen > 0 && elen < MAX_PATH, "GetModuleFileNameA");
    char cmd[MAX_PATH + 128];
    snprintf(cmd, sizeof cmd, "\"%s\" --win-child %s", exe_path, mode);
    SECURITY_ATTRIBUTES sa;
    memset(&sa, 0, sizeof sa);
    sa.nLength = sizeof sa;
    sa.bInheritHandle = TRUE;
    HANDLE nul = CreateFileA("NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                             &sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    STARTUPINFOA si;
    PROCESS_INFORMATION pi;
    memset(&si, 0, sizeof si);
    memset(&pi, 0, sizeof pi);
    si.cb = sizeof si;
    if (nul != INVALID_HANDLE_VALUE) {
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
        si.hStdOutput = nul;
        si.hStdError = nul;
    }
    BOOL ok = CreateProcessA(NULL, cmd, NULL, NULL, nul != INVALID_HANDLE_VALUE, 0, NULL, NULL, &si, &pi);
    if (nul != INVALID_HANDLE_VALUE) CloseHandle(nul);
    chk(ok != 0, what);
    DWORD wr = WaitForSingleObject(pi.hProcess, 15000);
    DWORD code = 0;
    if (wr == WAIT_OBJECT_0) GetExitCodeProcess(pi.hProcess, &code);
    else TerminateProcess(pi.hProcess, 99);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    chk(wr == WAIT_OBJECT_0 && code != 0, what);
}

static int run_win_child_mode(const char *mode) {
    char *av[] = { (char *)"rtunit", NULL };
    if (strcmp(mode, "fault_stack") == 0) {
        EXCEPTION_RECORD er;
        memset(&er, 0, sizeof er);
        er.ExceptionCode = EXCEPTION_STACK_OVERFLOW;
        EXCEPTION_POINTERS ep = { &er, NULL };
        k_fault_filter(&ep);
        return 0;
    }
    if (strcmp(mode, "fault_oom") == 0) {
        k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
        k_stack s;
        (void)k_reserve_region(&s);
        k_region *r = &k_regions[k_nregions - 1];
        EXCEPTION_RECORD er;
        memset(&er, 0, sizeof er);
        er.ExceptionCode = STATUS_ACCESS_VIOLATION;
        er.NumberParameters = 2;
        er.ExceptionInformation[0] = 1;
        er.ExceptionInformation[1] = (ULONG_PTR)(r->base + r->usable - k_page_size);
        EXCEPTION_POINTERS ep = { &er, NULL };
        k_rt_fi_tag = "rt.impl.commit_fail";
        k_fault_filter(&ep);
        return 0;
    }
    if (strcmp(mode, "fault_gap") == 0) {
        k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
        k_stack s;
        (void)k_reserve_region(&s);
        k_region *r = &k_regions[k_nregions - 1];
        EXCEPTION_RECORD er;
        memset(&er, 0, sizeof er);
        er.ExceptionCode = STATUS_ACCESS_VIOLATION;
        er.NumberParameters = 2;
        er.ExceptionInformation[0] = 1;
        er.ExceptionInformation[1] = (ULONG_PTR)(r->base + r->usable);
        EXCEPTION_POINTERS ep = { &er, NULL };
        k_fault_filter(&ep);
        return 0;
    }
    if (strcmp(mode, "veh_fail") == 0) {
        k_rt_fi_tag = "rt.impl.veh_fail";
        k_regions_init();
        return 0;
    }
    if (strcmp(mode, "vfree_fail") == 0) {
        k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
        k_stack s;
        (void)k_reserve_region(&s);
        k_rt_fi_tag = "rt.impl.vfree_fail";
        k_release_region(&k_regions[k_nregions - 1]);
        return 0;
    }
    return 0;
}

static void test_runtime_win32(void) {
    char tbase[MAX_PATH];
    DWORD tlen = GetTempPathA(MAX_PATH, tbase);
    chk(tlen > 0 && tlen < MAX_PATH, "GetTempPathA");
    char tmpdir[512];
    snprintf(tmpdir, sizeof tmpdir, "%sk_rt_win_%lu", tbase, (unsigned long)GetCurrentProcessId());
    _mkdir(tmpdir);

    TestBuf tb;
    k_rref rb;

    /* 1. runtime_impl.h: k_fault_filter non-matching / non-region + child fault/OOM/gap/veh/vfree */
    {
        EXCEPTION_RECORD er;
        memset(&er, 0, sizeof er);
        er.ExceptionCode = EXCEPTION_INT_DIVIDE_BY_ZERO;
        EXCEPTION_POINTERS ep = { &er, NULL };
        chk(k_fault_filter(&ep) == EXCEPTION_CONTINUE_SEARCH, "fault_filter non-AV");
        er.ExceptionCode = STATUS_ACCESS_VIOLATION;
        er.NumberParameters = 2;
        er.ExceptionInformation[1] = (ULONG_PTR)0x1234;
        chk(k_fault_filter(&ep) == EXCEPTION_CONTINUE_SEARCH, "fault_filter non-region AV");

        expect_win_child_exit("fault_stack", "win fault_stack");
        expect_win_child_exit("fault_oom", "win fault_oom");
        expect_win_child_exit("fault_gap", "win fault_gap");
        expect_win_child_exit("veh_fail", "win veh_fail");
        expect_win_child_exit("vfree_fail", "win vfree_fail");
    }

    /* 2. k_os_replace sharing retry (L101-102) & atomic_open_eexist/fail (L773, L1556-1558) */
    {
        char rep_path[600];
        snprintf(rep_path, sizeof rep_path, "%s\\replace.txt", tmpdir);
        HANDLE held = CreateFileA(rep_path, GENERIC_READ | GENERIC_WRITE, 0, NULL,
                                  CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        if (held != INVALID_HANDLE_VALUE) {
            HANDLE thr = CreateThread(NULL, 0, win_close_handle_later, held, 0, NULL);
            chk(k_os_write_file_atomic(sl_of(rep_path), sl_of("replaced")) == 1, "win replace retry");
            if (thr) { WaitForSingleObject(thr, 5000); CloseHandle(thr); }
        }
        k_rt_fi_tag = "rt.os.atomic_open_eexist";
        chk(k_os_write_file_atomic(sl_of(rep_path), sl_of("retry")) == 1, "win atomic eexist");
        k_rt_fi_tag = "rt.os.atomic_open_fail";
        chk(k_os_write_file_atomic(sl_of(rep_path), sl_of("fail")) == 0, "win atomic fail");
        k_rt_fi_tag = "rt.os.atomic_open_eexist";
        chk(k_os_file_write_from_buf(sl_of(rep_path), sl_of("cwa-e"), 1, NULL, NULL) == 1, "win cwa eexist");
        k_rt_fi_tag = "rt.os.atomic_open_fail";
        chk(k_os_file_write_from_buf(sl_of(rep_path), sl_of("cwa-f"), 1, NULL, NULL) == 0, "win cwa fail");
        DeleteFileA(rep_path);
    }

    /* 3. k_os_getenv large value > 512 wchars (L1256-1260) */
    {
        wchar_t big_env[640];
        for (int i = 0; i < 600; i++) big_env[i] = L'A';
        big_env[600] = 0;
        chk(SetEnvironmentVariableW(L"K_RT_WIN_BIG_ENV", big_env) != 0, "set big env");
        uint8_t big_buf[1024];
        k_rhdr bhdr = { big_buf, 0 };
        k_stack bstk = { big_buf };
        k_rref brb = { &bhdr, &bstk };
        chk(k_os_getenv(sl_of("K_RT_WIN_BIG_ENV"), brb) == 1 && bhdr.len == 600, "win getenv >512");
        SetEnvironmentVariableW(L"K_RT_WIN_BIG_ENV", NULL);
    }

    /* 4. Large file read > 64KB (L1439-1441) + async timer/spawn/fileread/filewrite thread-fail & cancel */
    {
        char big_path[600];
        snprintf(big_path, sizeof big_path, "%s\\big.bin", tmpdir);
        size_t big_sz = 140000;
        uint8_t *big_data = (uint8_t *)malloc(big_sz);
        chk(big_data != NULL, "alloc big");
        memset(big_data, 'Z', big_sz);
        sl_u8 big_sl = { big_data, (int64_t)big_sz };
        chk(k_os_write_file(sl_of(big_path), big_sl) == 1, "write big");
        uint64_t fr = k_os_file_read_open(sl_of(big_path));
        k_os_foreign_task *frt = (k_os_foreign_task *)(uintptr_t)fr;
        uint64_t bid = 0;
        while (frt->poll(frt->frame, &bid) == K_TASK_POLL_PENDING) k_os_sleep_ms(2);
        chk(bid != 0, "win file_read big ready");
        k_os_file_buf_free(bid);
        frt->finish(frt->frame, K_TASK_SUCCEEDED, true);
        free(big_data);

        uint8_t cmd_ok[] = "cmd.exe\0/c\0exit\0""0\0";
        sl_u8 av_ok = { cmd_ok, (int64_t)(sizeof(cmd_ok) - 1) };

        /* k_os_spawn child_oom (L613-617) + k_os_wait WAIT_FAILED (L648-650) */
        k_rt_fi_tag = "rt.os.child_oom";
        chk(k_os_spawn(av_ok, sl_of(""), sl_of(""), 0) == -1, "win child_oom");
        int64_t cid = k_os_spawn(av_ok, sl_of(""), sl_of(""), 0);
        chk(cid > 0, "win spawn ok");
        k_os_child *ch = *k_os_child_slot((uint64_t)cid);
        chk(ch != NULL, "win child slot");
        WaitForSingleObject(ch->proc, 5000);
        CloseHandle(ch->proc);
        ch->proc = NULL;
        chk(k_os_wait((uint64_t)cid) == -1, "win wait failed -> -1");
        ch->proc = CreateEventW(NULL, TRUE, TRUE, NULL);
        k_os_child_close((uint64_t)cid);

        int32_t i32 = 0;
        uint64_t tm = k_os_timer_open(50);
        k_os_foreign_task *tmt = (k_os_foreign_task *)(uintptr_t)tm;
        k_rt_fi_tag = "rt.os.timer_thr";
        chk(tmt->poll(tmt->frame, &i32) == K_TASK_POLL_ERROR, "win timer_thr");
        tmt->finish(tmt->frame, K_TASK_FAILED, true);

        uint64_t sp = k_os_spawn_task_open(av_ok, sl_of(""), sl_of(""), 100);
        k_os_foreign_task *spt = (k_os_foreign_task *)(uintptr_t)sp;
        k_rt_fi_tag = "rt.os.spawn_thr";
        chk(spt->poll(spt->frame, &i32) == K_TASK_POLL_READY && i32 == -1, "win spawn_thr");
        spt->finish(spt->frame, K_TASK_SUCCEEDED, true);

        uint64_t fr2 = k_os_file_read_open(sl_of(big_path));
        k_os_foreign_task *fr2t = (k_os_foreign_task *)(uintptr_t)fr2;
        uint64_t u64 = 99;
        k_rt_fi_tag = "rt.os.fileread_thr";
        chk(fr2t->poll(fr2t->frame, &u64) == K_TASK_POLL_READY && u64 == 0, "win fileread_thr");
        fr2t->finish(fr2t->frame, K_TASK_SUCCEEDED, true);

        uint64_t fw2 = k_os_file_write_open(sl_of(big_path), sl_of("x"), 0);
        k_os_foreign_task *fw2t = (k_os_foreign_task *)(uintptr_t)fw2;
        i32 = 1;
        k_rt_fi_tag = "rt.os.filewrite_thr";
        chk(fw2t->poll(fw2t->frame, &i32) == K_TASK_POLL_READY && i32 == 0, "win filewrite_thr");
        fw2t->finish(fw2t->frame, K_TASK_SUCCEEDED, true);

        DeleteFileA(big_path);
    }

    /* 5. Entropy RtlGenRandom fallback (L3131-3146) + splitmix64 fallback (L3189-3200) */
    {
        uint8_t rbytes[16] = { 0 };
        k_rt_fi_tag = "rt.os.getentropy_fail";
        chk(k_os_entropy(rbytes, sizeof rbytes) == 1, "win rtlgenrandom fallback");
        k_rt_fi_tag = "rt.os.entropy_fail";
        uint64_t f1 = k_os_random_u64();
        k_rt_fi_tag = "rt.os.entropy_fail";
        uint64_t f2 = k_os_random_u64();
        chk(f1 != f2, "win random_u64 fallback");
    }

    /* 6. k_os_read_line_noecho (L4814-4822) & k_win_ctrl_handler (L4874-4883) */
    {
        int saved0 = _dup(0);
        int pfd[2] = { -1, -1 };
        chk(_pipe(pfd, 256, _O_BINARY) == 0, "win _pipe");
        (void)_write(pfd[1], "win-secret\n", 11);
        _close(pfd[1]);
        _dup2(pfd[0], 0);
        _close(pfd[0]);
        clearerr(stdin);
        rb = tb_reset(&tb);
        chk(k_os_read_line_noecho(rb) == 1 && tb.hdr.len == 10 &&
            memcmp(tb.buf, "win-secret", 10) == 0, "win noecho");
        _dup2(saved0, 0);
        _close(saved0);
        clearerr(stdin);

        g_k_win_cancel_flag = 0;
        chk(k_win_ctrl_handler(CTRL_C_EVENT) == TRUE && g_k_win_cancel_flag == 1, "win ctrl_c first");
        chk(k_win_ctrl_handler(CTRL_BREAK_EVENT) == FALSE, "win ctrl_break second");
        chk(k_win_ctrl_handler(99) == FALSE, "win ctrl unknown");
        g_k_win_cancel_flag = 0;
    }

    /* 7. proc_spawn_ex quoted backslash+quote (L4972-4976), err_pipe fail (L5068-5072),
          bad cmd cleanup (L5107-5110), proc_alloc_oom (L5129-5134) */
    {
        uint8_t av_q[] = "cmd.exe\0/c\0echo\0a\\\"b\\\\c\0";
        sl_u8 sq = { av_q, (int64_t)(sizeof(av_q) - 1) };
        int64_t pq = k_os_proc_spawn_ex(sq, sl_of(tmpdir), sl_of(""), 1, sl_of(""), 1, 1);
        chk(pq > 0, "win proc_spawn_ex quoted");
        chk(k_os_proc_wait(pq) == 0, "win proc_wait quoted");
        k_os_proc_close(pq);

        k_rt_fi_tag = "rt.os.proc_err_pipe";
        chk(k_os_proc_spawn_ex(sq, sl_of(""), sl_of(""), 1, sl_of(""), 1, 1) == -1, "win proc_err_pipe");

        uint8_t av_bad[] = "Z:\\no_such_klang_win_exe_xyz.exe\0";
        sl_u8 sb = { av_bad, (int64_t)(sizeof(av_bad) - 1) };
        chk(k_os_proc_spawn_ex(sb, sl_of(""), sl_of(""), 1, sl_of(""), 1, 1) == -1, "win proc bad exe");

        k_rt_fi_tag = "rt.os.proc_alloc_oom";
        chk(k_os_proc_spawn_ex(sq, sl_of(""), sl_of(""), 1, sl_of(""), 1, 1) == -1, "win proc_alloc_oom");
    }

    /* 8. Named pipe server + k_net_connect_pipe + pipe read/write/poll/shutdown (L5391-5604) */
    {
        wchar_t wpipe[128];
        char pipe_utf8[128];
        unsigned long pid = (unsigned long)GetCurrentProcessId();
        swprintf(wpipe, 128, L"\\\\.\\pipe\\k_rt_unit_%lu", pid);
        snprintf(pipe_utf8, sizeof pipe_utf8, "\\\\.\\pipe\\k_rt_unit_%lu", pid);
        HANDLE hpipe = CreateNamedPipeW(wpipe, PIPE_ACCESS_DUPLEX,
                                        PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
                                        1, 4096, 4096, 0, NULL);
        chk(hpipe != INVALID_HANDLE_VALUE, "CreateNamedPipeW");
        HANDLE sthr = CreateThread(NULL, 0, win_named_pipe_server, hpipe, 0, NULL);
        chk(sthr != NULL, "pipe server thread");

        int64_t ph = k_net_connect_pipe(sl_of(pipe_utf8), 2000);
        chk(ph > 0, "win k_net_connect_pipe");
        chk(k_net_poll_read(ph, 5) == 0, "win pipe poll empty");
        chk(k_net_write(ph, sl_of("PI")) == 2, "win pipe write");
        chk(k_net_write_some(ph, sl_of("NG")) == 2, "win pipe write_some");
        for (int i = 0; i < 40 && k_net_poll_read(ph, 10) == 0; ++i) {}
        chk(k_net_poll_read(ph, 0) == 1, "win pipe poll ready");
        rb = tb_reset(&tb);
        chk(k_net_read(ph, rb, 2) == 2 && memcmp(tb.buf, "PO", 2) == 0, "win pipe read");
        rb = tb_reset(&tb);
        chk(k_net_read_some(ph, rb, 2) == 2 && memcmp(tb.buf, "NG", 2) == 0, "win pipe read_some");
        WaitForSingleObject(sthr, 5000);
        CloseHandle(sthr);
        rb = tb_reset(&tb);
        chk(k_net_read(ph, rb, 4) == 0, "win pipe broken eof");
        chk(k_net_poll_read(ph, 0) == 1, "win pipe poll broken");
        chk(k_net_shutdown_write(ph) == 1, "win pipe shutdown_write");
        k_net_close(ph);
    }

    /* 9. Winsock2 sync + async edge cases (L5415-6197) */
    {
        /* Unused handle slot kind==0 -> -1 */
        rb = tb_reset(&tb);
        chk(k_net_read(900, rb, 4) == -1, "win unused net_read");
        chk(k_net_write(900, sl_of("x")) == -1, "win unused net_write");
        chk(k_net_poll_read(900, 0) == -1, "win unused net_poll_read");

        chk(k_net_connect_tcp(sl_of("127.0.0.1"), 1, 200) == -1, "win connect refused");
        int64_t l_any = k_net_listen_tcp(sl_of(""), 0);
        chk(l_any > 0, "win listen empty host");
        k_net_close(l_any);
        const char *long_host = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        int64_t l_long = k_net_listen_tcp(sl_of(long_host), 0);
        chk(l_long > 0, "win listen >64 host");
        k_net_close(l_long);
        chk(k_net_listen_tcp(sl_of("203.0.113.1"), 0) == -1, "win listen unbindable ip");

        k_rt_fi_tag = "rt.os.local_ip_fail";
        rb = tb_reset(&tb);
        chk(k_net_outbound_ip(rb) == 1 && tb.hdr.len == 9 &&
            memcmp(tb.buf, "127.0.0.1", 9) == 0, "win outbound_ip fallback");

        int64_t l0 = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        chk(l0 > 0, "win listen l0");
        int32_t port = k_net_local_port(l0);
        chk(port > 0, "win local_port");

        /* Non-blocking read_some WSAEWOULDBLOCK (-2) & write_some error (-1) */
        int64_t c0 = k_net_connect_tcp(sl_of("127.0.0.1"), port, 2000);
        int64_t s0 = k_net_accept(l0, 2000);
        chk(c0 > 0 && s0 > 0, "win loopback pair");
        rb = tb_reset(&tb);
        chk(k_net_read_some(s0, rb, 16) == -2, "win read_some wouldblock");
        k_net_close(s0);
        chk(k_net_write_some(s0, sl_of("x")) == -1, "win write_some closed socket");
        k_net_close(c0);

        /* Async accept: ev fail, timeout 0, cancel before poll, thr fail, direct cancelled & undelivered */
        k_rt_fi_tag = "rt.os.accept_ev";
        chk(k_net_accept_task_open(l0, 10) == 0, "win accept_ev");

        int64_t ar = -99;
        uint64_t at0 = k_net_accept_task_open(l0, 0);
        k_os_foreign_task *af0 = (k_os_foreign_task *)(uintptr_t)at0;
        while (af0->poll(af0->frame, &ar) == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        chk(ar == 0, "win accept timeout 0 -> 0");
        af0->finish(af0->frame, K_TASK_SUCCEEDED, true);

        uint64_t atc = k_net_accept_task_open(l0, 100);
        k_os_foreign_task *afc = (k_os_foreign_task *)(uintptr_t)atc;
        afc->request_cancel(afc->frame);
        chk(afc->poll(afc->frame, &ar) == K_TASK_POLL_ERROR, "win accept cancelled poll");
        k_os_task_waker dw = { NULL, NULL };
        chk(!afc->arm(afc->frame, &dw), "win accept arm after cancel");
        k_net_accept_task_discard(atc);

        uint64_t att = k_net_accept_task_open(l0, 100);
        k_os_foreign_task *aft = (k_os_foreign_task *)(uintptr_t)att;
        k_rt_fi_tag = "rt.os.accept_thr";
        chk(aft->poll(aft->frame, &ar) == K_TASK_POLL_READY && ar == -1, "win accept_thr");
        aft->finish(aft->frame, K_TASK_SUCCEEDED, true);

        int64_t c1 = k_net_connect_tcp(sl_of("127.0.0.1"), port, 2000);
        uint64_t atw1 = k_net_accept_task_open(l0, 200);
        k_os_foreign_task *afw1 = (k_os_foreign_task *)(uintptr_t)atw1;
        k_win_net_accept_task *asw1 = (k_win_net_accept_task *)afw1->frame;
        asw1->cancelled = 1;
        (void)k_win_net_accept_worker(asw1);
        chk(asw1->done == 1 && asw1->result == -1, "win accept_worker cancelled");
        afw1->finish(afw1->frame, K_TASK_CANCELLED, true);
        k_net_close(c1);

        int64_t c2 = k_net_connect_tcp(sl_of("127.0.0.1"), port, 2000);
        uint64_t atw2 = k_net_accept_task_open(l0, 200);
        k_os_foreign_task *afw2 = (k_os_foreign_task *)(uintptr_t)atw2;
        k_win_net_accept_task *asw2 = (k_win_net_accept_task *)afw2->frame;
        (void)k_win_net_accept_worker(asw2);
        chk(asw2->done == 1 && asw2->result > 0, "win accept_worker undelivered");
        chk(!afw2->arm(afw2->frame, &dw), "win accept arm when done");
        afw2->finish(afw2->frame, K_TASK_CANCELLED, true);
        k_net_close(c2);

        /* Accept worker fallback when ioctlsocket_fn is NULL (L5724-5725) */
        {
            int64_t c3 = k_net_connect_tcp(sl_of("127.0.0.1"), port, 2000);
            chk(c3 > 0, "win connect for null ioctlsocket");
            uint64_t at_ni = k_net_accept_task_open(l0, 200);
            k_os_foreign_task *af_ni = (k_os_foreign_task *)(uintptr_t)at_ni;
            k_win_net_accept_task *as_ni = (k_win_net_accept_task *)af_ni->frame;
            k_ws_ioctlsocket_fn saved_ioctl = g_ws.ioctlsocket_fn;
            g_ws.ioctlsocket_fn = NULL;
            (void)k_win_net_accept_worker(as_ni);
            g_ws.ioctlsocket_fn = saved_ioctl;
            chk(as_ni->done == 1 && as_ni->result > 0, "win accept_worker null ioctlsocket");
            af_ni->finish(af_ni->frame, K_TASK_CANCELLED, true);
            k_net_close(c3);
        }

        /* Async connect: ev fail, cancel before poll, thr fail, refused, timeout, undelivered */
        k_rt_fi_tag = "rt.os.connect_ev";
        chk(k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 10) == 0, "win connect_ev");

        uint64_t ctc = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 100);
        k_os_foreign_task *cfc = (k_os_foreign_task *)(uintptr_t)ctc;
        cfc->request_cancel(cfc->frame);
        chk(cfc->poll(cfc->frame, &ar) == K_TASK_POLL_ERROR, "win connect cancelled poll");
        chk(!cfc->arm(cfc->frame, &dw), "win connect arm after cancel");
        k_net_connect_tcp_task_discard(ctc);

        uint64_t ctt = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 100);
        k_os_foreign_task *cft = (k_os_foreign_task *)(uintptr_t)ctt;
        k_rt_fi_tag = "rt.os.connect_thr";
        chk(cft->poll(cft->frame, &ar) == K_TASK_POLL_READY && ar == -1, "win connect_thr");
        cft->finish(cft->frame, K_TASK_SUCCEEDED, true);

        uint64_t ctr = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), 1, 200);
        k_os_foreign_task *cfr = (k_os_foreign_task *)(uintptr_t)ctr;
        while (cfr->poll(cfr->frame, &ar) == K_TASK_POLL_PENDING) k_os_sleep_ms(2);
        chk(ar == -1, "win connect refused task");
        cfr->finish(cfr->frame, K_TASK_SUCCEEDED, true);

        uint64_t ctto = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 5);
        k_os_foreign_task *cfto = (k_os_foreign_task *)(uintptr_t)ctto;
        k_ws_connect_fn saved_connect = g_ws.connect_fn;
        k_ws_getlasterror_fn saved_error = g_ws.getlasterror_fn;
        g_ws.connect_fn = win_pending_connect;
        g_ws.getlasterror_fn = win_would_block;
        while (cfto->poll(cfto->frame, &ar) == K_TASK_POLL_PENDING) k_os_sleep_ms(2);
        chk(ar == -1, "win connect timeout task");
        cfto->finish(cfto->frame, K_TASK_SUCCEEDED, true);
        g_ws.connect_fn = saved_connect;
        g_ws.getlasterror_fn = saved_error;

        uint64_t ctu = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 500);
        k_os_foreign_task *cfu = (k_os_foreign_task *)(uintptr_t)ctu;
        k_win_net_connect_task *csu = (k_win_net_connect_task *)cfu->frame;
        (void)k_win_net_connect_worker(csu);
        chk(csu->done == 1 && csu->result > 0, "win connect_worker undelivered");
        chk(!cfu->arm(cfu->frame, &dw), "win connect arm when done");
        cfu->finish(cfu->frame, K_TASK_CANCELLED, true);
        int64_t drop_ac = k_net_accept(l0, 100);
        if (drop_ac > 0) k_net_close(drop_ac);

        /* Connect worker wsa_create_event_fn NULL (L5910-5912) & cancelled right after connect (L5944) */
        {
            uint64_t ct_ne = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 200);
            k_os_foreign_task *cf_ne = (k_os_foreign_task *)(uintptr_t)ct_ne;
            k_win_net_connect_task *cs_ne = (k_win_net_connect_task *)cf_ne->frame;
            k_ws_create_event_fn saved_ce = g_ws.wsa_create_event_fn;
            g_ws.wsa_create_event_fn = win_fake_create_event_null;
            (void)k_win_net_connect_worker(cs_ne);
            g_ws.wsa_create_event_fn = saved_ce;
            chk(cs_ne->done == 1 && cs_ne->result == -1, "win connect_worker null event");
            cf_ne->finish(cf_ne->frame, K_TASK_SUCCEEDED, true);

            uint64_t ct_cc = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 500);
            k_os_foreign_task *cf_cc = (k_os_foreign_task *)(uintptr_t)ct_cc;
            k_win_net_connect_task *cs_cc = (k_win_net_connect_task *)cf_cc->frame;
            g_real_close_event_fn = g_ws.wsa_close_event_fn;
            g_win_cancel_conn = cs_cc;
            g_ws.wsa_close_event_fn = win_cancelling_close_event;
            (void)k_win_net_connect_worker(cs_cc);
            g_ws.wsa_close_event_fn = g_real_close_event_fn;
            g_win_cancel_conn = NULL;
            chk(cs_cc->done == 1 && cs_cc->result == -1, "win connect_worker cancelled after connect");
            cf_cc->finish(cf_cc->frame, K_TASK_CANCELLED, true);
            int64_t drop_ac2 = k_net_accept(l0, 100);
            if (drop_ac2 > 0) k_net_close(drop_ac2);
        }

        /* Async poll: ev fail, cancel before poll, thr fail, timeout 0 */
        k_rt_fi_tag = "rt.os.poll_ev";
        chk(k_win_net_poll_legacy_open(l0, 1, 10) == 0, "win poll_ev");

        int32_t pr = -99;
        uint64_t ptc = k_net_poll_task_open(l0, 1, 100);
        k_os_foreign_task *pfc = (k_os_foreign_task *)(uintptr_t)ptc;
        pfc->request_cancel(pfc->frame);
        chk(pfc->poll(pfc->frame, &pr) == K_TASK_POLL_ERROR, "win poll cancelled poll");
        chk(!pfc->arm(pfc->frame, &dw), "win poll arm after cancel");
        k_net_poll_task_discard(ptc);

        uint64_t ptt = k_win_net_poll_legacy_open(l0, 1, 100);
        k_os_foreign_task *pft = (k_os_foreign_task *)(uintptr_t)ptt;
        k_rt_fi_tag = "rt.os.poll_thr";
        chk(pft->poll(pft->frame, &pr) == K_TASK_POLL_READY && pr == -1, "win poll_thr");
        pft->finish(pft->frame, K_TASK_SUCCEEDED, true);

        uint64_t pt0 = k_net_poll_task_open(l0, 1, 0);
        k_os_foreign_task *pf0 = (k_os_foreign_task *)(uintptr_t)pt0;
        while (pf0->poll(pf0->frame, &pr) == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        chk(pr == 0, "win poll timeout 0");
        pf0->finish(pf0->frame, K_TASK_SUCCEEDED, true);

        k_net_close(l0);
    }

    _rmdir(tmpdir);
}
#endif

int main(int argc, char **argv) {
#ifdef _MSC_VER
    _CrtSetReportMode(_CRT_WARN, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_WARN, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ERROR, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ERROR, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ASSERT, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ASSERT, _CRTDBG_FILE_STDERR);
    _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
#endif
#ifdef _WIN32
    if (argc == 3 && strcmp(argv[1], "--win-child") == 0) {
        return run_win_child_mode(argv[2]);
    }
#else
    if (argc == 2 && strcmp(argv[1], "--bundle-res") == 0) {
        TestBuf b;
        k_rref r = tb_reset(&b);
        return (k_os_resource_dir(r) == 1 && b.hdr.len > 0 &&
                strstr((const char *)b.buf, "/Resources/") != NULL) ? 0 : 1;
    }
#endif
    run_runtime_inline_tests();
    test_impl_tasks_threads();
    test_local_join_wakes();
    test_chan_deferred_send();
#if K_CACHE_TASK_EVENT
    test_task_event_reuse(k_task_event_open);
    test_task_event_reuse(k_task_event_open_hosted);
#endif
#if K_TASK_DISPATCH_EVENT
    test_hosted_event_deadline();
#endif
#if K_CHAN_CACHE_WAITERS
    test_chan_waiter_reuse();
#endif
    test_chan_bucket_collisions();
#if K_CHAN_DARWIN_LOCKS
    test_chan_lock_promotion();
#endif
#ifndef _WIN32
    test_runtime_os();
    test_runtime_extra_seams();
    test_runtime_wave8();
    test_macos_bundle_res(argc > 0 ? argv[0] : "");
    test_net_reactor();
    test_chan_release();
    test_chan_notification_lifetime(false);
    test_chan_notification_lifetime(true);
#else
    test_runtime_win32();
    test_net_reactor();
#endif
    run_runtime_debug_tests();
    printf("runtime_unit_test ok\n");
    return 0;
}
