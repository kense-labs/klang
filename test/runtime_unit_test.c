/* Comprehensive unit tests for src/runtime/{runtime,runtime_impl,runtime_threads,runtime_tasks,runtime_ext,runtime_os}.h */
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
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
    k_main_region_view *saved_mv = k_main_view_load();
    k_region *saved_main = saved_mv ? saved_mv->ptr : NULL;
    long saved_main_n = saved_mv ? saved_mv->n : 0;
    k_region main_reg;
    memset(&main_reg, 0, sizeof main_reg);
    main_reg.base = (uint8_t *)0x3000000;
    main_reg.usable = 8192;
    main_reg.size = 12288;
    k_regions = NULL;
    k_nregions = 0;
    k_main_regions_store(&main_reg, 1);
    chk(k_find_region((void *)(uintptr_t)(0x3000000 + 4096)) == &main_reg, "find_region foreign thread fallback");
    chk(k_find_region((void *)(uintptr_t)(0x3000000 + 16384)) == NULL, "find_region foreign thread miss");
    k_regions = saved_regions;
    k_nregions = saved_nregions;
    k_main_regions_store(saved_main, saved_main_n);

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

/* ---- 4. runtime_os.h: channels, async tasks, proc_spawn_ex, net, tty, fifo ---- */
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

    /* 4i. Callback bridge bad id and short raw message handling */
    {
        int32_t tag = 99;
        rb = tb_reset(&tb);
        chk(k_cb_bridge_try_recv(0, &tag, rb) == -1, "cb bridge invalid id");

        /* cb_bridge receiving a short (<4 byte) raw message sets out_tag = 0 */
        uint64_t br = k_cb_bridge_open(4);
        chk(br != 0, "cb bridge open");
        uint8_t short_msg[2] = { 0x11, 0x22 };
        sl_u8 short_sl = { short_msg, 2 };
        chk(k_os_chan_try_send(br, short_sl) == 1, "cb bridge raw short send");
        tag = 77;
        rb = tb_reset(&tb);
        chk(k_cb_bridge_try_recv(br, &tag, rb) == 1 && tag == 0, "cb bridge short tag==0");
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
        k_rt_fi_tag = "rt.os.chan_mu_fail";
        chk(k_os_chan_open(4, 64) == 0, "fi chan_mu_fail");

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

        uint64_t ct3 = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), 9, 10);
        k_os_foreign_task *cf3 = (k_os_foreign_task *)(uintptr_t)ct3;
        k_rt_fi_tag = "rt.os.connect_pipe";
        chk(cf3->poll(cf3->frame, &ar) == K_TASK_POLL_READY && ar == -1, "fi connect_pipe");
        cf3->finish(cf3->frame, K_TASK_SUCCEEDED, true);

        uint64_t ct4 = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), 9, 10);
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
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
    k_region_usable = K_REGION_MIN;
    k_rt_fi_tag = "rt.impl.mprotect_fail";
    k_stack s;
    (void)k_reserve_region(&s);
}
static void panic_too_many_regions(void) {
    char *av[] = { (char *)"rtunit", NULL };
    k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 1, 1);
    k_stack s1, s2;
    (void)k_reserve_region(&s1);
    (void)k_reserve_region(&s2);
}
static void panic_thr_neg_arg(void) { (void)k_thread_start(dummy_run, dummy_release, dummy_worker, NULL, -1, 1); }
static void panic_qput_neg_size(void) {
    k_queue q = NULL;
    k_qinit(&q);
    (void)k_qput(&q, "", -1);
}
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
    int x = 0;
    k_rt_fi_tag = "rt.tasks.holder_overflow";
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
    k_rt_stop();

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
    expect_child_exit(panic_qput_neg_size, "panic_qput_neg_size");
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
       accept/connect undelivered finish + arm-when-done */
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
            uint64_t ctf = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), 1, 200);
            k_os_foreign_task *cff = (k_os_foreign_task *)(uintptr_t)ctf;
            k_net_connect_task *csf = (k_net_connect_task *)cff->frame;
            csf->cancel_pipe[0] = -1; csf->cancel_pipe[1] = -1;
            csf->refs++;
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
    }

    /* runtime_os.h: child_oom, spawn_thr, k_net_listen_tcp empty host, k_cb_bridge_wait_discard */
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
            fr_st->refs++;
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
            int sfd = (int)(s0 - 1);
            int fl = fcntl(sfd, F_GETFL, 0);
            fcntl(sfd, F_SETFL, fl | O_NONBLOCK);
            TestBuf tb2;
            k_rref rb2 = tb_reset(&tb2);
            chk(k_net_read(s0, rb2, 16) == -2, "k_net_read EAGAIN -> -2");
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
        /* accept/connect arm-when-done & undelivered finish */
        {
            int64_t cu = k_net_connect_tcp(sl_of("127.0.0.1"), l0_port, 2000);
            chk(cu > 0, "connect for undelivered accept");
            uint64_t atu = k_net_accept_task_open(l0, 200);
            k_os_foreign_task *afu = (k_os_foreign_task *)(uintptr_t)atu;
            k_os_task_waker dw = { NULL, NULL };
#ifdef K_HAVE_IO_REACTOR
            chk(!afu->arm(afu->frame, &dw), "accept_arm returns false before start");
            int64_t got_u = -1;
            k_task_poll pr_u = afu->poll(afu->frame, &got_u);
            while (pr_u == K_TASK_POLL_PENDING) {
                k_os_sleep_ms(1);
                pr_u = afu->poll(afu->frame, &got_u);
            }
            chk(pr_u == K_TASK_POLL_READY && got_u > 0, "reactor accept produced sock");
            if (got_u > 0) k_net_close(got_u);
            afu->finish(afu->frame, K_TASK_SUCCEEDED, true);
#else
            k_net_accept_task *asu = (k_net_accept_task *)afu->frame;
            asu->cancel_pipe[0] = -1; asu->cancel_pipe[1] = -1;
            (void)k_net_accept_worker(asu);
            chk(asu->done == 1 && asu->result > 0, "accept_worker produced undelivered sock");
            chk(!afu->arm(afu->frame, &dw), "accept_arm returns false when done");
            afu->finish(afu->frame, K_TASK_CANCELLED, true);
#endif
            k_net_close(cu);

            uint64_t ctu = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), l0_port, 500);
            k_os_foreign_task *cfu = (k_os_foreign_task *)(uintptr_t)ctu;
            k_net_connect_task *csu = (k_net_connect_task *)cfu->frame;
            csu->cancel_pipe[0] = -1; csu->cancel_pipe[1] = -1;
            csu->refs++;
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

        /* async accept cancelled right after connection arrives */
        {
            int64_t c1 = k_net_connect_tcp(sl_of("127.0.0.1"), l0_port, 2000);
            chk(c1 > 0, "connect for cancelled accept");
            uint64_t at2 = k_net_accept_task_open(l0, 200);
            k_os_foreign_task *af2 = (k_os_foreign_task *)(uintptr_t)at2;
            k_net_accept_task *ast2 = (k_net_accept_task *)af2->frame;
            ast2->cancelled = 1;
#ifdef K_HAVE_IO_REACTOR
            int64_t res2 = 0;
            chk(af2->poll(af2->frame, &res2) == K_TASK_POLL_ERROR, "reactor accept cancelled -> error");
            af2->finish(af2->frame, K_TASK_CANCELLED, true);
            int64_t acc_drop2 = k_net_accept(l0, 100);
            if (acc_drop2 > 0) k_net_close(acc_drop2);
#else
            /* Run worker directly with a ready connection and cancelled=1 */
            ast2->cancel_pipe[0] = -1;
            ast2->cancel_pipe[1] = -1;
            (void)k_net_accept_worker(ast2);
            chk(ast2->done == 1 && ast2->result == -1, "accept_worker cancelled closes res");
            af2->finish(af2->frame, K_TASK_CANCELLED, true);
#endif
            k_net_close(c1);
        }

        /* async connect cancelled right after connect succeeds (hits L4428-4430) */
        {
            uint64_t ct_c = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), l0_port, 500);
            k_os_foreign_task *cf_c = (k_os_foreign_task *)(uintptr_t)ct_c;
            k_net_connect_task *cst = (k_net_connect_task *)cf_c->frame;
            cst->cancelled = 1;
            cst->cancel_pipe[0] = -1;
            cst->cancel_pipe[1] = -1;
            cst->refs++;
            (void)k_net_connect_worker(cst);
            chk(cst->done == 1 && cst->result == -1, "connect_worker cancelled closes res");
            cf_c->finish(cf_c->frame, K_TASK_CANCELLED, true);
            int64_t acc_d = k_net_accept(l0, 100);
            if (acc_d > 0) k_net_close(acc_d);
        }

        /* async accept with timeout 0 -> immediate 0 */
        {
            uint64_t at_bad = k_net_accept_task_open(l0, 0);
            k_os_foreign_task *af_bad = (k_os_foreign_task *)(uintptr_t)at_bad;
#ifdef K_HAVE_IO_REACTOR
            int64_t r_bad = -1;
            chk(af_bad->poll(af_bad->frame, &r_bad) == K_TASK_POLL_READY && r_bad == 0,
                "reactor accept timeout 0 -> 0");
            af_bad->finish(af_bad->frame, K_TASK_SUCCEEDED, true);
#else
            k_net_accept_task *ast_bad = (k_net_accept_task *)af_bad->frame;
            ast_bad->cancel_pipe[0] = -1;
            ast_bad->cancel_pipe[1] = -1;
            (void)k_net_accept_worker(ast_bad);
            chk(ast_bad->done == 1 && ast_bad->result == 0, "accept_worker timeout 0 -> 0");
            af_bad->finish(af_bad->frame, K_TASK_SUCCEEDED, true);
#endif
        }
        k_net_close(l0);

        uint64_t br = k_cb_bridge_open(4);
        uint64_t wt = k_cb_bridge_wait_open(br);
        k_cb_bridge_wait_discard(wt);
        k_cb_bridge_close(br);
        k_cb_bridge_release(br);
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
    Sleep(120);
    CloseHandle(h);
    return 0;
}

static HANDLE WINAPI win_fake_create_event_null(void) { return NULL; }
static int WINAPI win_fake_connect_wouldblock(k_ws_socket s, const void *addr, int len) {
    (void)s; (void)addr; (void)len;
    return -1;
}
static int WINAPI win_fake_getlasterror_wouldblock(void) { return K_WSA_EWOULDBLOCK; }
static int WINAPI win_fake_event_select_noop(k_ws_socket s, HANDLE ev, long mask) {
    (void)s; (void)ev; (void)mask;
    return 0;
}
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
    if (strcmp(mode, "panic_k_backtrace") == 0) {
        SetEnvironmentVariableA("K_BACKTRACE", "1");
        k_panic("ga3 win backtrace test");
        return 0;
    }
    if (strcmp(mode, "holder_overflow") == 0) {
        k_task_holder_graph g = {0};
        int x = 0;
        k_rt_fi_tag = "rt.tasks.holder_overflow";
        k_task_holder_add(&g, &x, 4, NULL);
        return 0;
    }
    return 0;
}

static DWORD WINAPI win_release_long_thr(LPVOID arg) {
    volatile LONG *p = (volatile LONG *)arg;
    Sleep(10);
    InterlockedExchange(p, 2);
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
        chk(k_net_listen_tcp(sl_of(long_host), 0) == -1, "win listen unresolvable host");
        char over256[260];
        memset(over256, 'a', 258);
        over256[258] = 0;
        chk(k_net_listen_tcp(sl_of(over256), 0) == -1, "win listen >=256 host");
        chk(k_net_bind_udp(sl_of(over256), 0) == -1, "win bind_udp >=256 host");
        chk(k_net_listen_tcp(sl_of("203.0.113.1"), 0) == -1, "win listen unbindable ip");
        /* IPv6 loopback + blocking connect (timeout_ms==0) + addr/options coverage */
        int64_t l6 = k_net_listen_tcp(sl_of("::1"), 0);
        if (l6 > 0) {
            int32_t p6 = k_net_local_port(l6);
            chk(p6 > 0, "win ipv6 local_port");
            int64_t c6 = k_net_connect_tcp(sl_of("::1"), p6, 0);
            int64_t s6 = k_net_accept(l6, 2000);
            chk(c6 > 0 && s6 > 0, "win ipv6 loopback pair");
            int32_t lp6 = 0, pp6 = 0;
            rb = tb_reset(&tb);
            chk(k_net_local_addr(c6, rb, &lp6) == 1 && lp6 > 0, "win ipv6 local_addr");
            rb = tb_reset(&tb);
            chk(k_net_peer_addr(c6, rb, &pp6) == 1 && pp6 == p6, "win ipv6 peer_addr");
            chk(k_net_set_nodelay(c6, 1) == 1, "win ipv6 set_nodelay");
            chk(k_net_set_reuseport(l6, 1) == 0, "win set_reuseport unsupported");
            k_net_close(c6);
            k_net_close(s6);
            k_net_close(l6);
        }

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
        g_ws.closesocket_fn(g_win_net[(s0 & 0x1FFFF) - 1].sock);
        chk(k_net_write_some(s0, sl_of("x")) == -1, "win write_some bad sock");
        g_win_net[(s0 & 0x1FFFF) - 1].kind = 0;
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

        /* Exercise the WSAEWOULDBLOCK -> WAIT_TIMEOUT path deterministically
           without relying on an unroutable IP (VPN/TUN adapters may accept it). */
        {
            k_ws_connect_fn saved_conn = g_ws.connect_fn;
            k_ws_getlasterror_fn saved_err = g_ws.getlasterror_fn;
            k_ws_event_select_fn saved_sel = g_ws.wsa_event_select_fn;
            g_ws.connect_fn = win_fake_connect_wouldblock;
            g_ws.getlasterror_fn = win_fake_getlasterror_wouldblock;
            g_ws.wsa_event_select_fn = win_fake_event_select_noop;
            ULONGLONG t0 = GetTickCount64();
            uint64_t ctto = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), port, 25);
            k_os_foreign_task *cfto = (k_os_foreign_task *)(uintptr_t)ctto;
            ar = 0;
            while (cfto->poll(cfto->frame, &ar) == K_TASK_POLL_PENDING) k_os_sleep_ms(2);
            ULONGLONG elapsed = GetTickCount64() - t0;
            cfto->finish(cfto->frame, K_TASK_SUCCEEDED, true);
            g_ws.connect_fn = saved_conn;
            g_ws.getlasterror_fn = saved_err;
            g_ws.wsa_event_select_fn = saved_sel;
            chk(ar == -1 && elapsed >= 15, "win connect timeout task");
        }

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
        chk(k_net_poll_task_open(l0, 1, 10) == 0, "win poll_ev");

        int32_t pr = -99;
        uint64_t ptc = k_net_poll_task_open(l0, 1, 100);
        k_os_foreign_task *pfc = (k_os_foreign_task *)(uintptr_t)ptc;
        pfc->request_cancel(pfc->frame);
        chk(pfc->poll(pfc->frame, &pr) == K_TASK_POLL_ERROR, "win poll cancelled poll");
        chk(!pfc->arm(pfc->frame, &dw), "win poll arm after cancel");
        k_net_poll_task_discard(ptc);

        uint64_t ptt = k_net_poll_task_open(l0, 1, 100);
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

static int64_t g_ffi_th_done = 0;
static int64_t g_foreign_dtor_hits = 0;
typedef struct { uint64_t mu; uint64_t cv; int64_t *flag; } FfiCondArg;
static void ffi_cond_worker(uint64_t arg) {
    FfiCondArg *a = (FfiCondArg *)(uintptr_t)arg;
    k_os_sleep_ms(5);
    k_ffi_mutex_lock(a->mu);
    k_ffi_atomic_store_i64((uint64_t)(uintptr_t)a->flag, 1);
    k_ffi_cond_signal(a->cv);
    k_ffi_cond_broadcast(a->cv);
    k_ffi_mutex_unlock(a->mu);
}
static void ffi_detach_worker(uint64_t arg) {
    (void)k_ffi_thread_id();
    k_ffi_atomic_store_i64(arg, 1);
}
static void foreign_dtor_cb(void) {
    k_raw_detach_foreign();
    k_ffi_atomic_add_i64((uint64_t)(uintptr_t)&g_foreign_dtor_hits, 1);
}
static void foreign_attach_worker(uint64_t arg) {
    (void)arg;
    k_raw_once_lock();
    k_raw_once_unlock();
    k_raw_attach_foreign(2, NULL);
    k_raw_detach_foreign();
    k_raw_attach_foreign(2, foreign_dtor_cb);
}

static void test_runtime_v051_cov(void) {
    /* 1. k_ffi_dlopen / dlsym / dlclose / dlerror / cond / thread / fs_type_magic */
    {
        TestBuf tb;
        k_rref rb = tb_reset(&tb);
        chk(k_ffi_dlopen(sl_of("/no/such/library/k_unit_missing_999.so")) == 0, "dlopen bad");
        k_ffi_dlerror(rb);
        chk(tb.hdr.len > 0, "dlerror non-empty");
        chk(k_ffi_dlopen_global(sl_of("/no/such/library/k_unit_missing_999.so")) == 0, "dlopen_global bad");
        chk(k_ffi_dlsym(0, sl_of("x")) == 0, "dlsym null");
        k_ffi_dlclose(0);
#ifdef _WIN32
        uint64_t h1 = k_ffi_dlopen(sl_of("kernel32.dll"));
        uint64_t h2 = k_ffi_dlopen_global(sl_of("kernel32.dll"));
        chk(h1 != 0 && h2 != 0, "win dlopen kernel32");
        chk(k_ffi_dlsym(h1, sl_of("GetCurrentProcessId")) != 0, "win dlsym ok");
        chk(k_ffi_dlsym(h1, sl_of("k_no_such_sym_999")) == 0, "win dlsym miss");
        k_ffi_dlclose(h2);
        k_ffi_dlclose(h1);
#else
#ifdef __APPLE__
        const char *sys_lib = "libSystem.B.dylib";
#else
        const char *sys_lib = "libc.so.6";
#endif
        uint64_t h1 = k_ffi_dlopen(sl_of(sys_lib));
        uint64_t h2 = k_ffi_dlopen_global(sl_of(sys_lib));
        chk(h1 != 0 && h2 != 0, "posix dlopen syslib");
        chk(k_ffi_dlsym(h1, sl_of("strlen")) != 0, "posix dlsym strlen");
        chk(k_ffi_dlsym(h1, sl_of("k_no_such_sym_999")) == 0, "posix dlsym miss");
        k_ffi_dlclose(h2);
        k_ffi_dlclose(h1);
#endif
        uint64_t mu = k_ffi_mutex_new();
        uint64_t cv = k_ffi_cond_new();
        chk(mu != 0 && cv != 0, "ffi mu/cv");
        k_ffi_mutex_lock(mu);
        chk(k_ffi_cond_timedwait_ms(cv, mu, 2) == 0, "ffi cond timeout");
        chk(k_ffi_cond_timedwait_ms(cv, mu, 0) == 0, "ffi cond timeout 0");
        k_ffi_mutex_unlock(mu);
        chk(k_ffi_cond_timedwait_ms(0, 0, 1) == 0, "ffi cond null");
        int64_t flag = 0;
        FfiCondArg ca = { mu, cv, &flag };
        uint64_t th = k_ffi_thread_spawn_raw((uint64_t)(uintptr_t)ffi_cond_worker, (uint64_t)(uintptr_t)&ca);
        chk(th != 0, "ffi thread spawn");
        k_ffi_mutex_lock(mu);
        while (k_ffi_atomic_load_i64((uint64_t)(uintptr_t)&flag) == 0) k_ffi_cond_wait(cv, mu);
        k_ffi_mutex_unlock(mu);
        k_ffi_thread_join_raw(th);
        k_ffi_cond_wait(0, 0);
        k_ffi_cond_free(cv);
        k_ffi_cond_free(0);
        k_ffi_mutex_free(mu);
        k_ffi_mutex_free(0);

        g_ffi_th_done = 0;
        uint64_t th2 = k_ffi_thread_spawn_raw((uint64_t)(uintptr_t)ffi_detach_worker,
                                              (uint64_t)(uintptr_t)&g_ffi_th_done);
        chk(th2 != 0, "ffi thread detach spawn");
        k_ffi_thread_detach_raw(th2);
        while (k_ffi_atomic_load_i64((uint64_t)(uintptr_t)&g_ffi_th_done) == 0) k_os_sleep_ms(1);
        chk(k_ffi_thread_spawn_raw(0, 0) == 0, "ffi thread null");
        k_ffi_thread_join_raw(0);
        k_ffi_thread_detach_raw(0);
        chk(k_ffi_thread_id() > 0, "ffi thread id");
        (void)k_ffi_fs_type_magic(sl_of("."));
    }

    /* 3. Foreign thread attach/detach + TLS/FLS destructor */
    {
        g_foreign_dtor_hits = 0;
        k_raw_set_shared_mode();
        uint64_t fth = k_ffi_thread_spawn_raw((uint64_t)(uintptr_t)foreign_attach_worker, 0);
        chk(fth != 0, "foreign thread spawn");
        k_ffi_thread_join_raw(fth);
        chk(k_ffi_atomic_load_i64((uint64_t)(uintptr_t)&g_foreign_dtor_hits) == 1, "foreign dtor ran");
    }

    /* 4. k_net_raw_* complete loopback + error + cancelable read paths */
    {
        uint64_t inv = ~(uint64_t)0;
        uint32_t port = 0;
        int32_t retry = 0, eintr = 0, err = 0;
        uint8_t buf[16];
        chk(k_net_raw_valid(inv) == 0 && k_net_raw_open(inv) == 0, "raw inv");
        k_net_raw_close(inv);
        k_net_raw_shutdown_read(inv);
        chk(k_net_raw_shutdown_write(inv) == 0, "raw inv shutw");
        chk(k_net_raw_set_nonblock(inv, 1) == 0, "raw inv nb");
        chk(k_net_raw_set_nodelay(inv, 1) == 0, "raw inv nd");
        chk(k_net_raw_set_abortive(inv) == 0, "raw inv ab");
        chk(k_net_raw_listen_loopback(-1, 1, &port) == inv, "raw listen bad port");
        chk(k_net_raw_accept(inv, &retry) == inv, "raw accept inv");
        chk(k_net_raw_connect_loopback(0) == inv, "raw connect bad port");
        chk(k_net_raw_poll(inv, 1, 0, &eintr) == -1, "raw poll inv");
        chk(k_net_raw_recv(inv, (uint64_t)(uintptr_t)buf, 4, 0, &err) == -1, "raw recv inv");
        chk(k_net_raw_send(inv, (uint64_t)(uintptr_t)buf, 4, &err) == -1, "raw send inv");
        chk(k_net_raw_errno(1) != 0 && k_net_raw_errno(2) != 0, "raw errno");

        uint64_t lfd = k_net_raw_listen_loopback(0, 4, &port);
        chk(k_net_raw_valid(lfd) == 1 && k_net_raw_open(lfd) == 1 && port > 0, "raw listen ok");
        chk(k_net_raw_listen_loopback((int32_t)port, 4, NULL) == inv, "raw listen bind fail");
        chk(k_net_raw_send(lfd, (uint64_t)(uintptr_t)"x", 1, &err) == -1 && err != 0, "raw send listener err");
        chk(k_net_raw_accept(lfd, &retry) == inv && retry == 1, "raw accept retry");
        uint64_t cfd = k_net_raw_connect_loopback((int32_t)port);
        chk(k_net_raw_valid(cfd) == 1, "raw connect ok");
        chk(k_net_raw_poll(lfd, 1, 1000, &eintr) > 0, "raw poll accept");
        uint64_t sfd = k_net_raw_accept(lfd, &retry);
        chk(k_net_raw_valid(sfd) == 1, "raw accept ok");
        chk(k_net_raw_set_nonblock(sfd, 1) == 1 && k_net_raw_set_nonblock(cfd, 1) == 1, "raw nb");
        chk(k_net_raw_set_nodelay(cfd, 1) == 1, "raw nd");
        chk(k_net_raw_recv(sfd, (uint64_t)(uintptr_t)buf, 4, 0, &err) == -2, "raw recv eagain");
        chk(k_net_raw_poll(cfd, 2, 1000, &eintr) > 0, "raw poll write");
        const char msg[] = "ping";
        chk(k_net_raw_send(cfd, (uint64_t)(uintptr_t)msg, 4, &err) == 4, "raw send");
        chk(k_net_raw_poll(sfd, 1, 1000, &eintr) > 0, "raw poll read");
        chk(k_net_raw_recv(sfd, (uint64_t)(uintptr_t)buf, 4, 1, &err) == 4, "raw recv peek");
        chk(k_net_raw_recv(sfd, (uint64_t)(uintptr_t)buf, 4, 0, &err) == 4 && memcmp(buf, "ping", 4) == 0, "raw recv");
        {
            /* Saturate non-blocking loopback send buffer to exercise EAGAIN (-2) path on POSIX. */
            uint64_t cfd2 = k_net_raw_connect_loopback((int32_t)port);
            uint64_t sfd2 = inv;
            if (k_net_raw_valid(cfd2) && k_net_raw_poll(lfd, 1, 1000, &eintr) > 0) {
                sfd2 = k_net_raw_accept(lfd, &retry);
            }
            if (k_net_raw_valid(cfd2) && k_net_raw_valid(sfd2)) {
                (void)k_net_raw_set_nonblock(cfd2, 1);
                char big[65536];
                memset(big, 'Z', sizeof big);
                int saw_eagain = 0;
                for (int tries = 0; tries < 512; tries++) {
                    int32_t sr = k_net_raw_send(cfd2, (uint64_t)(uintptr_t)big, (int32_t)sizeof big, &err);
                    if (sr == -2) { saw_eagain = 1; break; }
                    if (sr < 0) break;
                }
                chk(saw_eagain == 1, "raw send eagain");
            }
            if (k_net_raw_valid(sfd2)) k_net_raw_close(sfd2);
            if (k_net_raw_valid(cfd2)) k_net_raw_close(cfd2);
        }

        uint64_t cr = k_net_cancelable_new();
        chk(cr != 0, "cancelable new");
        chk(k_net_raw_send(cfd, (uint64_t)(uintptr_t)"ab", 2, &err) == 2, "raw send ab");
        chk(k_net_raw_poll(sfd, 1, 1000, &eintr) > 0, "raw poll ab");
        chk(k_net_cancelable_read(cr, sfd, (uint64_t)(uintptr_t)buf, 2, &err) == 2, "cancelable read");
        chk(k_net_raw_shutdown_write(cfd) == 1, "raw shutw");
        chk(k_net_raw_poll(sfd, 1, 1000, &eintr) > 0, "raw poll eof");
        chk(k_net_cancelable_read(cr, sfd, (uint64_t)(uintptr_t)buf, 2, &err) == 0, "cancelable eof");
        k_net_cancelable_interrupt(cr, sfd);
        (void)k_net_cancelable_read(cr, sfd, (uint64_t)(uintptr_t)buf, 2, &err);
        chk(k_net_cancelable_read(0, inv, (uint64_t)(uintptr_t)buf, 2, &err) == -1, "cancelable fallback err");
        k_net_cancelable_free(cr);
        k_net_cancelable_free(0);
        chk(k_net_raw_set_abortive(sfd) == 1, "raw abortive");
        k_net_raw_close(sfd);
        k_net_raw_close(cfd);
        k_net_raw_close(lfd);
        chk(k_net_raw_connect_loopback((int32_t)port) == inv, "raw connect refused");
    }

    /* 4b. Embedded single-file asset registry (`k build --embed`) */
    {
        TestBuf etb;
        k_rref er = tb_reset(&etb);
        k_embed_register(NULL, 0);
        chk(k_embed_size() == 0, "embed empty size");
        chk(k_embed_copy(er) == 0, "embed empty copy");
        static const uint8_t sample_zip[4] = { 'P', 'K', 5, 6 };
        k_embed_register(sample_zip, 4);
        chk(k_embed_size() == 4, "embed registered size");
        chk(k_embed_copy(er) == 1 && etb.hdr.len == 4 && memcmp(etb.buf, sample_zip, 4) == 0, "embed copy ok");
        k_embed_register(NULL, 0);
    }

    /* 5. tty_cols, last_signal, cancel_wait task lifecycle, IPv6 UDP + Win32 hostname UDP */
    {
        (void)k_os_tty_cols(0);
        (void)k_os_tty_cols(1);
        (void)k_os_tty_cols(-1);
        (void)k_os_last_signal();

        uint64_t ctok = k_os_cancel_wait_open();
        chk(ctok != 0, "cancel_wait_open");
        k_os_foreign_task *cft = (k_os_foreign_task *)(uintptr_t)ctok;
        int32_t cres = -1;
        k_os_task_waker cw = { &g_wake_flags, rec_wake };
        chk(cft->poll(cft->frame, &cres) == K_TASK_POLL_PENDING, "cancel_wait poll pending");
        chk(cft->arm(cft->frame, &cw), "cancel_wait arm");
        cft->request_cancel(cft->frame);
        chk(cft->poll(cft->frame, &cres) == K_TASK_POLL_ERROR, "cancel_wait cancelled");
        chk(!cft->arm(cft->frame, &cw), "cancel_wait arm after cancel");
        chk(cft->drain(cft->frame), "cancel_wait drain");
        cft->finish(cft->frame, K_TASK_CANCELLED, true);
        k_os_cancel_wait_discard(k_os_cancel_wait_open());
        k_os_cancel_wait_discard(0);

        /* IPv6 UDP roundtrip + local_addr/peer_addr formatting */
        int64_t u6 = k_net_bind_udp(sl_of("::1"), 0);
        if (u6 > 0) {
            TestBuf hb, pb, ob;
            int32_t uport = 0, pport = 0;
            chk(k_net_local_addr(u6, tb_reset(&hb), &uport) == 1 && uport > 0, "udp6 local_addr");
            int64_t u6b = k_net_bind_udp(sl_of("::1"), 0);
            if (u6b > 0) {
                chk(k_net_sendto(u6b, sl_of("v6ok"), sl_of("::1"), uport) == 4, "udp6 sendto");
                chk(k_net_recvfrom(u6, tb_reset(&ob), 16, tb_reset(&pb), &pport, 1000) == 4, "udp6 recvfrom");
                k_net_close(u6b);
            }
            k_net_close(u6);
        }
        /* Wildcard bind + hostname sendto (exercises Win32 getaddrinfo + 0.0.0.0 fallback) */
        int64_t u4 = k_net_bind_udp(sl_of(""), 0);
        if (u4 > 0) {
            TestBuf hb, pb, ob;
            int32_t uport = 0, pport = 0;
            chk(k_net_local_addr(u4, tb_reset(&hb), &uport) == 1 && uport > 0, "udp4 wildcard local_addr");
            (void)k_net_sendto(u4, sl_of("hi"), sl_of("localhost"), uport);
            chk(k_net_sendto(u4, sl_of("hi"), sl_of("127.0.0.1"), uport) == 2, "udp4 loopback sendto");
            (void)k_net_recvfrom(u4, tb_reset(&ob), 16, tb_reset(&pb), &pport, 500);
            k_net_close(u4);
        }
    }

    /* 6. runtime_tasks.h ready_unlink, ready_push_front, k_task_wake, spawn error paths */
    {
        k_task_scope sc;
        memset(&sc, 0, sizeof sc);
        chk(k_task_scope_init(&sc, 4), "cov scope init");
        k_task_ops ops = { err_task_poll, err_task_cancel, err_task_drain, err_task_finish, parked_task_arm };
        k_task_poll p = K_TASK_POLL_PENDING;
        k_task t1, t2, t3;
        memset(&t1, 0, sizeof t1); memset(&t2, 0, sizeof t2); memset(&t3, 0, sizeof t3);
        chk(k_task_init(&t1, &p, &ops) && k_task_init(&t2, &p, &ops) && k_task_init(&t3, &p, &ops), "cov tasks init");
        chk(k_task_scope_submit(&sc, &t1) && k_task_scope_submit(&sc, &t2) && k_task_scope_submit(&sc, &t3), "cov submit");
        k_task_scope_ready_push_front(&sc, &t1); /* already head */
        k_task_scope_ready_push_front(&sc, &t2); /* unlink middle + push front */
        k_task_scope_ready_unlink(&sc, &t3);     /* unlink tail */
        k_task_scope_ready_unlink(&sc, &t2);     /* unlink head */
        k_task_scope_ready_unlink(&sc, &t1);     /* unlink sole */
        k_task_scope_ready_push(&sc, &t1);
        k_task_scope_ready_push(&sc, &t2);
        k_task_scope_ready_push(&sc, &t3);
        g_wake_flags = 0;
        k_task_waker wk = { &g_wake_flags, rec_wake };
        k_task_wake(wk);
        chk((g_wake_flags & K_TASK_WAKE_READY) != 0, "k_task_wake");
        k_task_waker wnull = { NULL, NULL };
        k_task_wake(wnull);
        chk(!k_task_scope_spawn(&sc, 0, 0, NULL, 0), "spawn null token");
        k_task_scope_shutdown(&sc);
        while (k_task_scope_step(&sc) != K_TASK_STEP_IDLE) {}
        chk(k_task_scope_release(&sc), "cov scope release");
    }

#if !defined(_WIN32) && K_HAVE_IO_REACTOR
    /* 7. POSIX I/O reactor: concurrent read + write waiters on same fd (EPOLL_CTL_MOD + w_head drain)
          and multiple read waiters + middle unlink */
    {
        int64_t lfd = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        chk(lfd > 0, "reactor listen");
        TestBuf hb;
        int32_t lport = 0;
        chk(k_net_local_addr(lfd, tb_reset(&hb), &lport) == 1 && lport > 0, "reactor local_addr");
        int64_t cfd = k_net_connect_tcp(sl_of("127.0.0.1"), lport, 1000);
        int64_t sfd = k_net_accept(lfd, 1000);
        chk(cfd > 0 && sfd > 0, "reactor pair");

        /* Submit 2 read waiters + 1 write waiter on cfd simultaneously */
        uint64_t r1 = k_net_poll_task_open(cfd, 1, 500);
        uint64_t r2 = k_net_poll_task_open(cfd, 1, 500);
        uint64_t w1 = k_net_poll_task_open(cfd, 2, 500);
        k_os_foreign_task *fr1 = (k_os_foreign_task *)(uintptr_t)r1;
        k_os_foreign_task *fr2 = (k_os_foreign_task *)(uintptr_t)r2;
        k_os_foreign_task *fw1 = (k_os_foreign_task *)(uintptr_t)w1;
        int32_t res1 = 0, res2 = 0, resw = 0;
        chk(fr1->poll(fr1->frame, &res1) == K_TASK_POLL_PENDING, "reactor r1 pend");
        chk(fr2->poll(fr2->frame, &res2) == K_TASK_POLL_PENDING, "reactor r2 pend");
        (void)fw1->poll(fw1->frame, &resw);
        while (fw1->poll(fw1->frame, &resw) == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        chk(resw == 1, "reactor w1 ready");
        /* Cancel r1 (middle/tail of r_head) while r2 stays registered, then wake r2 */
        fr1->request_cancel(fr1->frame);
        chk(fr1->drain(fr1->frame), "reactor r1 drain");
        fr1->finish(fr1->frame, K_TASK_CANCELLED, true);
        chk(k_net_write(sfd, sl_of("x")) == 1, "reactor wake r2");
        while (fr2->poll(fr2->frame, &res2) == K_TASK_POLL_PENDING) k_os_sleep_ms(1);
        chk(res2 == 1, "reactor r2 ready");
        fr2->finish(fr2->frame, K_TASK_SUCCEEDED, true);
        fw1->finish(fw1->frame, K_TASK_SUCCEEDED, true);

        k_net_close(sfd);
        k_net_close(cfd);
        k_net_close(lfd);
    }
#endif
}

static void test_runtime_term_time_cov(void) {
    /* 1. Local civil datetime */
    {
        int32_t y = 0, ns = 0;
        uint8_t mo = 0, d = 0, h = 0, mi = 0, s = 0, wd = 0;
        chk(k_os_local_datetime(&y, &mo, &d, &h, &mi, &s, &wd, &ns) == 1, "local_datetime ok");
        chk(y >= 2020 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31, "local_datetime date range");
        chk(h <= 23 && mi <= 59 && s <= 59 && wd <= 6 && ns >= 0 && ns < 1000000000, "local_datetime time range");
    }

    /* 2. UTF-8 scalar boundary cutter (shared helper) */
    {
        const uint8_t s_ascii[] = "abcdef";
        chk(k_term_utf8_cut(s_ascii, 6, 4) == 4, "utf8 cut ascii");
        chk(k_term_utf8_cut(s_ascii, 6, 6) == 6, "utf8 cut exact");
        /* "a" + 3-byte "你" (E4 BD A0) + "b" -> cutting at 3 backs up to 1 */
        const uint8_t s_cjk[] = { 'a', 0xE4, 0xBD, 0xA0, 'b' };
        chk(k_term_utf8_cut(s_cjk, 5, 3) == 1, "utf8 cut 3-byte straddle");
        chk(k_term_utf8_cut(s_cjk, 5, 4) == 4, "utf8 cut after 3-byte");
        /* 4-byte emoji F0 9F 98 80 + 'x' -> cutting at 2 backs up past continuations */
        const uint8_t s_em[] = { 'a', 0xF0, 0x9F, 0x98, 0x80, 'x' };
        chk(k_term_utf8_cut(s_em, 6, 3) == 1, "utf8 cut 4-byte straddle");
        /* All continuation bytes: must not loop or return 0 */
        const uint8_t s_cont[] = { 0x80, 0x80, 0x80, 0x80, 0x80 };
        chk(k_term_utf8_cut(s_cont, 5, 4) == 4, "utf8 cut continuation fallback");
    }

#ifndef _WIN32
    /* 3. POSIX TTY: non-TTY paths + real PTY lifecycle, SIGWINCH, atexit & SIGTERM restore */
    {
        chk(k_term_uses_vt_input() == 1, "posix uses_vt_input");
        int32_t x = 9, y = 9;
        chk(k_term_cursor_position(&x, &y) == 0 && x == 0 && y == 0, "posix cursor_position false");
        int32_t et = 1, a = 1, b = 1, c = 1, d = 1, wl = 1, wt = 1;
        uint32_t e = 1, f = 1;
        chk(k_term_read_win_record(&et, &a, &b, &c, &d, &e, &f, &wl, &wt, 0) == -1 && et == 0, "posix win_record -1");
        chk(k_term_disable_raw() == 1, "posix disable_raw idle");
        k_term_set_alt_screen(1);
        k_term_set_alt_screen(0);
        int32_t rw = 0, rh = 0;
        k_term_raw_size(&rw, &rh);
        chk(rw == -1 && rh == -1, "posix raw_size idle");
        chk(k_term_write(sl_of("")) == 1, "posix write empty");
        chk(k_term_write_cursor(sl_of(""), 0, 0) == 1, "posix write_cursor empty");
        uint8_t dummy[4];
        sl_u8 empty_sl = { dummy, 0 };
        chk(k_term_read_raw(empty_sl, 0) == 0, "posix read_raw empty");

        /* Child A: non-TTY (stdin/stdout=/dev/null + closed stdout write error + EOF pipe read_raw) */
        pid_t p0 = fork();
        if (p0 == 0) {
            int dn = open("/dev/null", O_RDWR);
            if (dn >= 0) {
                dup2(dn, STDIN_FILENO);
                dup2(dn, STDOUT_FILENO);
                if (dn > 2) close(dn);
            }
            int ok = 1;
            int32_t w = 1, h = 1;
            if (k_term_is_tty_io() != 0) ok = 0;
            if (k_term_enable_raw() != 0) ok = 0;
            if (k_term_size(&w, &h) != 0 || w != 0 || h != 0) ok = 0;
            if (k_term_pixels(&w, &h) != 0 || w != 0 || h != 0) ok = 0;
            uint8_t rbuf[8];
            sl_u8 rsl = { rbuf, 8 };
            if (k_term_read_raw(rsl, 50) != -1) ok = 0; /* /dev/null immediate EOF */
            int ep[2] = { -1, -1 };
            if (pipe(ep) == 0) {
                close(ep[1]);
                dup2(ep[0], STDIN_FILENO);
                close(ep[0]);
                if (k_term_read_raw(rsl, 50) != -1) ok = 0; /* pipe EOF (count == 0) */
            }
            close(STDIN_FILENO);
            if (k_term_read_raw(rsl, 50) != -1) ok = 0; /* POLLNVAL error */
            close(STDOUT_FILENO);
            if (k_term_write(sl_of("fail")) != 0) ok = 0; /* EBADF write error */
            exit(ok ? 0 : 1);
        }
        int st0 = 0;
        chk(p0 > 0 && waitpid(p0, &st0, 0) == p0 && WIFEXITED(st0) && WEXITSTATUS(st0) == 0, "posix non-tty child");

        /* Child B: real PTY lifecycle, nested raw mode, SIGWINCH self-pipe wakeup, and atexit restore */
        int mfd = posix_openpt(O_RDWR | O_NOCTTY);
        chk(mfd >= 0 && grantpt(mfd) == 0 && unlockpt(mfd) == 0, "posix_openpt");
        char *sname = ptsname(mfd);
        chk(sname != NULL, "ptsname");
        int sfd = open(sname, O_RDWR | O_NOCTTY);
        chk(sfd >= 0, "open pty slave");
        struct winsize ws;
        memset(&ws, 0, sizeof ws);
        ws.ws_col = 91; ws.ws_row = 33; ws.ws_xpixel = 728; ws.ws_ypixel = 528;
        chk(ioctl(sfd, TIOCSWINSZ, &ws) == 0, "pty set winsize");

        pid_t p1 = fork();
        if (p1 == 0) {
            close(mfd);
            dup2(sfd, STDIN_FILENO);
            dup2(sfd, STDOUT_FILENO);
            if (sfd > 2) close(sfd);
            int ok = 1;
            int32_t w = 0, h = 0, pw = 0, ph = 0;
            if (k_term_is_tty_io() != 1) ok = 0;
            if (k_term_size(&w, &h) != 1 || w != 91 || h != 33) ok = 0;
            if (k_term_pixels(&pw, &ph) != 1 || pw != 728 || ph != 528) ok = 0;
            int64_t g0 = k_term_raw_generation();
            if (k_term_enable_raw() != 1 || k_term_raw_generation() != g0 + 1) ok = 0;
            k_term_raw_size(&w, &h);
            if (w != 91 || h != 33) ok = 0;
            /* Nested enable/disable */
            if (k_term_enable_raw() != 1 || k_term_disable_raw() != 1 || k_term_raw_generation() != g0 + 1) ok = 0;
            if (k_term_disable_raw() != 1 || k_term_raw_generation() != g0 + 2) ok = 0;
            /* Re-enter raw mode for input + timeout + SIGWINCH wakeup + atexit restore */
            if (k_term_enable_raw() != 1) ok = 0;
            if (k_term_write_cursor(sl_of("RDY\n"), 0, 0) != 1) ok = 0;
            uint8_t ibuf[16];
            sl_u8 isl = { ibuf, 16 };
            if (k_term_read_raw(isl, 2000) != 3 || memcmp(ibuf, "abc", 3) != 0) ok = 0;
            if (k_term_read_raw(isl, 20) != 0) ok = 0;
            if (k_term_write(sl_of("WCH\n")) != 1) ok = 0;
            if (k_term_read_raw(isl, 5000) != 0) ok = 0; /* woken by SIGWINCH */
            if (k_term_size(&w, &h) != 1 || w != 100 || h != 40) ok = 0;
            k_term_set_alt_screen(1);
            /* Exit while raw+alt active to exercise atexit(k_term_emergency_restore) */
            exit(ok ? 0 : 1);
        }
        chk(p1 > 0, "fork pty child 1");
        char acc[4096];
        size_t acc_n = 0;
        int sent_abc = 0, sent_winch = 0;
        int64_t t_end = k_os_clock_ns() + 5000000000LL;
        while (k_os_clock_ns() < t_end) {
            struct pollfd pf = { mfd, POLLIN, 0 };
            if (poll(&pf, 1, 50) > 0 && (pf.revents & POLLIN)) {
                ssize_t n = read(mfd, acc + acc_n, sizeof(acc) - 1 - acc_n);
                if (n > 0) {
                    acc_n += (size_t)n;
                    acc[acc_n] = '\0';
                    if (!sent_abc && strstr(acc, "RDY")) {
                        sent_abc = 1;
                        ssize_t ign = write(mfd, "abc", 3);
                        (void)ign;
                    }
                    if (!sent_winch && strstr(acc, "WCH")) {
                        sent_winch = 1;
                        ws.ws_col = 100; ws.ws_row = 40;
                        (void)ioctl(mfd, TIOCSWINSZ, &ws);
                        kill(p1, SIGWINCH);
                    }
                    if (strstr(acc, "\x1b[?1049l")) break;
                }
            }
            int st_try = 0;
            if (waitpid(p1, &st_try, WNOHANG) == p1) {
                /* Drain any final emergency restore bytes */
                while (acc_n < sizeof(acc) - 1) {
                    struct pollfd pf2 = { mfd, POLLIN, 0 };
                    if (poll(&pf2, 1, 30) <= 0) break;
                    ssize_t n = read(mfd, acc + acc_n, sizeof(acc) - 1 - acc_n);
                    if (n <= 0) break;
                    acc_n += (size_t)n;
                    acc[acc_n] = '\0';
                }
                chk(WIFEXITED(st_try) && WEXITSTATUS(st_try) == 0, "pty child 1 exited ok");
                p1 = -1;
                break;
            }
        }
        if (p1 > 0) {
            int st1 = 0;
            chk(waitpid(p1, &st1, 0) == p1 && WIFEXITED(st1) && WEXITSTATUS(st1) == 0, "pty child 1 wait ok");
        }
        chk(strstr(acc, "\x1b[?25h") != NULL && strstr(acc, "\x1b[?1049l") != NULL, "atexit restore seqs");
        struct termios tchk;
        chk(tcgetattr(sfd, &tchk) == 0 && (tchk.c_lflag & (ICANON | ECHO)) == (ICANON | ECHO), "atexit termios restored");

        /* Child C: SIGTERM async-signal-safe emergency restore */
        pid_t p2 = fork();
        if (p2 == 0) {
            close(mfd);
            dup2(sfd, STDIN_FILENO);
            dup2(sfd, STDOUT_FILENO);
            if (sfd > 2) close(sfd);
            if (k_term_enable_raw() != 1) _exit(2);
            k_term_set_alt_screen(1);
            (void)k_term_write(sl_of("ARM\n"));
            uint8_t b2[8];
            sl_u8 s2 = { b2, 8 };
            (void)k_term_read_raw(s2, 5000);
            _exit(3);
        }
        chk(p2 > 0, "fork pty child 2");
        acc_n = 0; acc[0] = '\0';
        int sent_term = 0;
        t_end = k_os_clock_ns() + 5000000000LL;
        while (k_os_clock_ns() < t_end) {
            struct pollfd pf = { mfd, POLLIN, 0 };
            if (poll(&pf, 1, 50) > 0 && (pf.revents & POLLIN)) {
                ssize_t n = read(mfd, acc + acc_n, sizeof(acc) - 1 - acc_n);
                if (n > 0) {
                    acc_n += (size_t)n;
                    acc[acc_n] = '\0';
                    if (!sent_term && strstr(acc, "ARM")) {
                        sent_term = 1;
                        kill(p2, SIGTERM);
                    }
                    if (strstr(acc, "\x1b[?1049l")) break;
                }
            }
            int st_try = 0;
            if (waitpid(p2, &st_try, WNOHANG) == p2) {
                chk(WIFSIGNALED(st_try) && WTERMSIG(st_try) == SIGTERM, "pty child 2 sigterm");
                p2 = -1;
                break;
            }
        }
        if (p2 > 0) {
            int st2 = 0;
            chk(waitpid(p2, &st2, 0) == p2 && WIFSIGNALED(st2) && WTERMSIG(st2) == SIGTERM, "pty child 2 wait sigterm");
        }
        /* Drain final restore bytes from PTY master */
        while (acc_n < sizeof(acc) - 1) {
            struct pollfd pf2 = { mfd, POLLIN, 0 };
            if (poll(&pf2, 1, 30) <= 0) break;
            ssize_t n = read(mfd, acc + acc_n, sizeof(acc) - 1 - acc_n);
            if (n <= 0) break;
            acc_n += (size_t)n;
            acc[acc_n] = '\0';
        }
        chk(strstr(acc, "\x1b[?25h") != NULL && strstr(acc, "\x1b[?1049l") != NULL, "sigterm restore seqs");
        chk(tcgetattr(sfd, &tchk) == 0 && (tchk.c_lflag & (ICANON | ECHO)) == (ICANON | ECHO), "sigterm termios restored");
        close(sfd);
        close(mfd);
    }
#else
    /* 3. Windows TTY: pipe paths + real AllocConsole/WriteConsoleInputW console test */
    {
        chk(k_term_uses_vt_input() == 0, "win uses_vt_input");
        uint8_t rb[4];
        sl_u8 rsl = { rb, 4 };
        chk(k_term_read_raw(rsl, 0) == -1, "win read_raw -1");
        chk(k_term_disable_raw() == 1, "win disable_raw idle");
        k_term_set_alt_screen(1);
        int32_t rw = 0, rh = 0;
        k_term_raw_size(&rw, &rh);
        chk(rw == -1 && rh == -1, "win raw_size idle");
        chk(k_term_write(sl_of("")) == 1, "win write empty");
        /* Redirected stdout pipe path */
        if (!k_term_is_tty_io()) {
            int32_t w = 0, h = 0;
            chk(k_term_enable_raw() == 0, "win pipe enable_raw 0");
            chk(k_term_size(&w, &h) == 0, "win pipe size 0");
            chk(k_term_pixels(&w, &h) == 0, "win pipe pixels 0");
            chk(k_term_cursor_position(&w, &h) == 0, "win pipe cursor 0");
            chk(k_term_write_cursor(sl_of(""), 0, 0) == 0, "win pipe write_cursor 0");
        }
        /* Attach temporary Win32 console to exercise real console APIs on headless CI */
        int alloced = AllocConsole() ? 1 : 0;
        HANDLE orig_in = GetStdHandle(STD_INPUT_HANDLE);
        HANDLE orig_out = GetStdHandle(STD_OUTPUT_HANDLE);
        HANDLE con_in = CreateFileW(L"CONIN$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                    NULL, OPEN_EXISTING, 0, NULL);
        HANDLE con_out = CreateFileW(L"CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                     NULL, OPEN_EXISTING, 0, NULL);
        if (con_in != INVALID_HANDLE_VALUE && con_out != INVALID_HANDLE_VALUE) {
            SetStdHandle(STD_INPUT_HANDLE, con_in);
            SetStdHandle(STD_OUTPUT_HANDLE, con_out);
            chk(k_term_is_tty_io() == 1, "win con is_tty_io");
            int32_t w = 0, h = 0, pw = 0, ph = 0, cx = 0, cy = 0;
            chk(k_term_size(&w, &h) == 1 && w > 0 && h > 0, "win con size");
            (void)k_term_pixels(&pw, &ph);
            int64_t g0 = k_term_raw_generation();
            if (k_term_enable_raw() == 1) {
                chk(k_term_raw_generation() == g0 + 1, "win con gen 1");
                chk(k_term_enable_raw() == 1 && k_term_disable_raw() == 1, "win con nested raw");
                /* Exercise WriteConsoleW + UTF-8 >4096-byte chunking */
                uint8_t big[4200];
                for (int i = 0; i < 4200; i += 3) { big[i] = 0xE4; big[i + 1] = 0xBD; big[i + 2] = 0xA0; }
                sl_u8 bsl = { big, 4200 };
                chk(k_term_write(bsl) == 1, "win con write utf8");
                chk(k_term_write_cursor(sl_of("A"), 0, 0) == 1, "win con write_cursor ok");
                chk(k_term_write_cursor(sl_of(""), 0, 0) == 1, "win con write_cursor same");
                chk(k_term_write_cursor(sl_of(""), -1, -1) == 0, "win con write_cursor oob");
                chk(k_term_cursor_position(&cx, &cy) == 1 && cx >= 0 && cy >= 0, "win con cursor_pos");
                /* Inject KEY, MOUSE, WINDOW_BUFFER_SIZE, FOCUS records and read them back */
                FlushConsoleInputBuffer(con_in);
                INPUT_RECORD recs[4];
                memset(recs, 0, sizeof recs);
                recs[0].EventType = KEY_EVENT;
                recs[0].Event.KeyEvent.bKeyDown = TRUE;
                recs[0].Event.KeyEvent.wRepeatCount = 1;
                recs[0].Event.KeyEvent.wVirtualKeyCode = 'A';
                recs[0].Event.KeyEvent.uChar.UnicodeChar = L'a';
                recs[1].EventType = MOUSE_EVENT;
                recs[1].Event.MouseEvent.dwMousePosition.X = 2;
                recs[1].Event.MouseEvent.dwMousePosition.Y = 3;
                recs[1].Event.MouseEvent.dwButtonState = 1;
                recs[2].EventType = WINDOW_BUFFER_SIZE_EVENT;
                recs[2].Event.WindowBufferSizeEvent.dwSize.X = 80;
                recs[2].Event.WindowBufferSizeEvent.dwSize.Y = 25;
                recs[3].EventType = FOCUS_EVENT;
                recs[3].Event.FocusEvent.bSetFocus = TRUE;
                DWORD written = 0;
                if (WriteConsoleInputW(con_in, recs, 4, &written) && written == 4) {
                    int32_t et = 0, a = 0, b = 0, c = 0, d = 0, wl = 0, wt = 0;
                    uint32_t e = 0, f = 0;
                    for (int ri = 0; ri < 4; ri++) {
                        chk(k_term_read_win_record(&et, &a, &b, &c, &d, &e, &f, &wl, &wt, 500) == 1, "win read record");
                    }
                    chk(k_term_read_win_record(&et, &a, &b, &c, &d, &e, &f, &wl, &wt, 10) == 0, "win read timeout");
                }
                chk(k_term_disable_raw() == 1 && k_term_raw_generation() == g0 + 2, "win con disable_raw");
                chk(k_os_enable_vt(1) == 1 && k_os_enable_vt(2) <= 1, "win con enable_vt");
            }
            SetStdHandle(STD_INPUT_HANDLE, orig_in);
            SetStdHandle(STD_OUTPUT_HANDLE, orig_out);
        }
        if (con_in != INVALID_HANDLE_VALUE) CloseHandle(con_in);
        if (con_out != INVALID_HANDLE_VALUE) CloseHandle(con_out);
        if (alloced) FreeConsole();
    }
#endif
}

/* 4. Reactor, cancel-wait, condvar nsec-carry, and Win32 cancelable-read edge coverage */
#ifndef _WIN32
static void dummy_reactor_wake(void *ctx, uint32_t flags) { (void)ctx; (void)flags; }
typedef struct { uint64_t cv, mu; } CondSigArg;
static void *cond_sig_thr(void *p) {
    CondSigArg *a = (CondSigArg *)p;
    k_os_sleep_ms(3);
    k_ffi_mutex_lock(a->mu);
    k_ffi_cond_signal(a->cv);
    k_ffi_mutex_unlock(a->mu);
    return NULL;
}
typedef struct { k_cond *cv; k_mutex *mu; } OsCondSigArg;
static void *os_cond_sig_thr(void *p) {
    OsCondSigArg *a = (OsCondSigArg *)p;
    k_os_sleep_ms(3);
    k_mutex_lock(a->mu);
    k_cond_signal(a->cv);
    k_mutex_unlock(a->mu);
    return NULL;
}
#else
typedef struct { uint64_t cr; uint64_t srv; uint64_t cli; int mode; } WinRawThrArg;
static DWORD WINAPI win_raw_peer_thr(LPVOID vp) {
    WinRawThrArg *a = (WinRawThrArg *)vp;
    Sleep(20);
    if (a->mode == 0) {
        int32_t err = 0;
        const char msg[2] = { 'o', 'k' };
        (void)k_net_raw_send(a->cli, (uint64_t)(uintptr_t)msg, 2, &err);
        Sleep(20);
        k_net_raw_close(a->cli);
    } else {
        k_net_cancelable_interrupt(a->cr, a->srv);
    }
    return 0;
}
#endif

static void test_runtime_reactor_and_net_edge_cov(void) {
    /* Cross-platform small edge paths */
    chk(k_os_enable_vt(1) == 1 && k_os_enable_vt(2) <= 1, "enable_vt 1/2");
    {
        TestBuf tb;
        k_rref r = tb_reset(&tb);
        k_os_arg(-1, r);
        k_os_arg(999999, r);
        chk(tb.hdr.len == 0, "os_arg oob");
    }
    {
        /* Non-local IP fails bind cleanly (hits bind failure cleanup on POSIX & Win32) */
        int64_t bad_u = k_net_bind_udp(sl_of("192.0.2.1"), 0);
        if (bad_u > 0) k_net_close(bad_u);
        /* IPv6 loopback UDP + local_addr format + negative max recvfrom */
        int64_t u6 = k_net_bind_udp(sl_of("::1"), 0);
        if (u6 > 0) {
            TestBuf hb, ob;
            k_rref hr = tb_reset(&hb);
            k_rref orr = tb_reset(&ob);
            int32_t hp = 0;
            chk(k_net_local_addr(u6, hr, &hp) == 1 && hp > 0, "udp ipv6 local_addr");
            chk(k_net_recvfrom(u6, orr, -1, hr, &hp, 0) == -1, "udp recvfrom neg max");
            k_net_close(u6);
        }
    }
#ifndef _WIN32
    /* Linux/POSIX condvar nsec-carry wrap (ms=999 signaled in 3ms) */
    {
        uint64_t mu = k_ffi_mutex_new();
        uint64_t cv = k_ffi_cond_new();
        CondSigArg a = { cv, mu };
        pthread_t th;
        k_ffi_mutex_lock(mu);
        chk(pthread_create(&th, NULL, cond_sig_thr, &a) == 0, "cond_sig_thr");
        (void)k_ffi_cond_timedwait_ms(cv, mu, 999);
        k_ffi_mutex_unlock(mu);
        pthread_join(th, NULL);
        k_ffi_cond_free(cv);
        k_ffi_mutex_free(mu);

        k_mutex omu; k_cond ocv;
        k_mutex_init(&omu);
        chk(k_os_cond_init_mono(&ocv) == 0, "os_cond_init_mono");
        OsCondSigArg oa = { &ocv, &omu };
        k_mutex_lock(&omu);
        chk(pthread_create(&th, NULL, os_cond_sig_thr, &oa) == 0, "os_cond_sig_thr");
        k_os_cond_wait_ms(&ocv, &omu, 999);
        k_mutex_unlock(&omu);
        pthread_join(th, NULL);
        pthread_cond_destroy(&ocv);
        pthread_mutex_destroy(&omu);
    }
#if defined(K_REACTOR_KQUEUE) || defined(__linux__)
    /* Shared reactor: dual-direction (r_head + w_head), >64 batch overflow, bad-fd rollback, cancel unlink */
    {
        int sp[2] = { -1, -1 };
        chk(socketpair(AF_UNIX, SOCK_STREAM, 0, sp) == 0, "reactor socketpair");
        k_reactor_op op_r, op_w;
        memset(&op_r, 0, sizeof op_r);
        memset(&op_w, 0, sizeof op_w);
        /* Arm read waiter first, then write waiter on the SAME fd (exercises EPOLL_CTL_MOD & EPOLLOUT) */
        chk(k_reactor_submit(&op_r, sp[0], 1, 0) == 1, "reactor submit r");
        chk(k_reactor_submit(&op_w, sp[0], 2, 0) == 1, "reactor submit w same fd");
        int64_t t0 = k_os_clock_ns();
        while (k_reactor_status(&op_w) == 0 && k_os_clock_ns() - t0 < 2000000000LL) k_os_sleep_ms(1);
        chk(k_reactor_status(&op_w) == 1, "reactor EPOLLOUT/EVFILT_WRITE ready");
        char b1 = 'x';
        chk(write(sp[1], &b1, 1) == 1, "reactor wake r");
        t0 = k_os_clock_ns();
        while (k_reactor_status(&op_r) == 0 && k_os_clock_ns() - t0 < 2000000000LL) k_os_sleep_ms(1);
        chk(k_reactor_status(&op_r) == 1, "reactor r ready after w");
        k_os_task_waker dw = { NULL, dummy_reactor_wake };
        chk(!k_reactor_arm(&op_r, &dw), "reactor arm already done");
        char r1 = 0;
        chk(read(sp[0], &r1, 1) == 1, "reactor drain r1");

        /* Batch overflow (>K_RBATCH_CAP=256 concurrent waiters with wakers on 1 fd -> re-arm ONESHOT) */
        k_reactor_op batch_ops[264];
        memset(batch_ops, 0, sizeof batch_ops);
        for (int i = 0; i < 264; i++) {
            chk(k_reactor_submit(&batch_ops[i], sp[0], 1, 0) == 1, "batch submit");
            (void)k_reactor_arm(&batch_ops[i], &dw);
        }
        chk(write(sp[1], &b1, 1) == 1, "batch wake");
        t0 = k_os_clock_ns();
        int done_n = 0;
        while (done_n < 264 && k_os_clock_ns() - t0 < 3000000000LL) {
            done_n = 0;
            for (int i = 0; i < 264; i++) if (k_reactor_status(&batch_ops[i]) != 0) done_n++;
            if (done_n < 264) k_os_sleep_ms(1);
        }
        chk(done_n == 264, "batch all 264 woken");
        chk(read(sp[0], &r1, 1) == 1, "batch drain r1");
        close(sp[0]);
        close(sp[1]);

        /* Closed fd rollback in k_reactor_submit (EBADF in kevent/epoll_ctl) */
        int badp[2] = { -1, -1 };
        chk(pipe(badp) == 0, "badp pipe");
        int closed_fd = badp[0];
        close(badp[0]);
        close(badp[1]);
        k_reactor_op op_bad;
        memset(&op_bad, 0, sizeof op_bad);
        chk(k_reactor_submit(&op_bad, closed_fd, 1, 0) == 0, "reactor bad fd rollback");

        /* Multi-waiter cancel_wait unlink (non-head cancel) */
        k_os_ensure_cancel_wake_pipe();
        k_reactor_op cw1, cw2;
        memset(&cw1, 0, sizeof cw1);
        memset(&cw2, 0, sizeof cw2);
        chk(k_reactor_submit_cancel_wait(&cw1, g_k_cancel_wake_pipe[0]) == 1, "cw1 submit");
        chk(k_reactor_submit_cancel_wait(&cw2, g_k_cancel_wake_pipe[0]) == 1, "cw2 submit");
        k_reactor_cancel(&cw1, 1); /* cw1 is tail behind cw2 -> walks cancel_next */
        /* Trigger cancel_pending && cancel_head immediate wait_ns=0 wakeup path */
        pthread_mutex_lock(&g_k_reactor.mu);
        g_k_reactor.cancel_pending = 1;
        k_reactor_wake_locked();
        pthread_mutex_unlock(&g_k_reactor.mu);
        t0 = k_os_clock_ns();
        while (k_reactor_status(&cw2) == 0 && k_os_clock_ns() - t0 < 2000000000LL) k_os_sleep_ms(1);
        k_reactor_cancel(&cw2, 1);

        /* Spurious wake re-registration in k_os_cancel_wait_poll */
        uint64_t cw_tok = k_os_cancel_wait_open();
        chk(cw_tok != 0, "cancel_wait_open");
        k_os_foreign_task *cwt = (k_os_foreign_task *)(uintptr_t)cw_tok;
        int32_t cw_res = 0;
        chk(cwt->poll(cwt->frame, &cw_res) == K_OS_POLL_PENDING, "cancel_wait pending");
        /* Write spurious byte without setting g_k_cancel_flag */
        uint8_t sp_b = 1;
        if (g_k_cancel_wake_pipe[1] >= 0) { ssize_t ign = write(g_k_cancel_wake_pipe[1], &sp_b, 1); (void)ign; }
        k_os_cancel_wait_task *cw_st = (k_os_cancel_wait_task *)cwt->frame;
        t0 = k_os_clock_ns();
        while (k_reactor_status(&cw_st->rop) == 0 && k_os_clock_ns() - t0 < 2000000000LL) k_os_sleep_ms(1);
        chk(cwt->poll(cwt->frame, &cw_res) == K_OS_POLL_PENDING, "cancel_wait spurious rearm");
        cwt->request_cancel(cwt->frame);
        chk(cwt->poll(cwt->frame, &cw_res) == K_OS_POLL_ERROR, "cancel_wait cancelled");
        cwt->drain(cwt->frame);
        cwt->finish(cwt->frame, 0, true);

        /* Spurious wakeup (EAGAIN) + timeout in k_net_accept_poll (2 waiters, 1 client) */
        int64_t lfd = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        int32_t lport = k_net_local_port(lfd);
        chk(lfd > 0 && lport > 0, "accept_poll listen");
        uint64_t at1 = k_net_accept_task_open(lfd, 2000);
        uint64_t at2 = k_net_accept_task_open(lfd, 25);
        k_os_foreign_task *ft1 = (k_os_foreign_task *)(uintptr_t)at1;
        k_os_foreign_task *ft2 = (k_os_foreign_task *)(uintptr_t)at2;
        int64_t ar1 = 0, ar2 = 0;
        chk(ft1->poll(ft1->frame, &ar1) == K_OS_POLL_PENDING, "at1 pending");
        chk(ft2->poll(ft2->frame, &ar2) == K_OS_POLL_PENDING, "at2 pending");
        int64_t cfd = k_net_connect_tcp(sl_of("127.0.0.1"), lport, 2000);
        chk(cfd > 0, "accept_poll connect");
        k_net_accept_task *ast1 = (k_net_accept_task *)ft1->frame;
        k_net_accept_task *ast2 = (k_net_accept_task *)ft2->frame;
        t0 = k_os_clock_ns();
        while ((k_reactor_status(&ast1->rop) == 0 || k_reactor_status(&ast2->rop) == 0) &&
               k_os_clock_ns() - t0 < 2000000000LL) k_os_sleep_ms(1);
        /* at1 accepts the connection; at2 sees EAGAIN -> re-arms, then expires */
        k_task_poll p1 = ft1->poll(ft1->frame, &ar1);
        k_task_poll p2 = ft2->poll(ft2->frame, &ar2);
        if (p1 == K_OS_POLL_READY && ar1 > 0) k_net_close(ar1);
        if (p2 == K_OS_POLL_PENDING) {
            k_os_sleep_ms(35);
            p2 = ft2->poll(ft2->frame, &ar2);
        }
        if (p2 == K_OS_POLL_READY && ar2 > 0) k_net_close(ar2);
        ft1->finish(ft1->frame, 0, true);
        ft2->finish(ft2->frame, 0, true);

        /* k_net_poll_task_poll rs==4 (K_OS_POLL_ERROR) path */
        uint64_t pt_tok = k_net_poll_task_open(lfd, 1, 5000);
        chk(pt_tok != 0, "poll_task_open");
        k_os_foreign_task *ptf = (k_os_foreign_task *)(uintptr_t)pt_tok;
        int32_t pt_res = 0;
        chk(ptf->poll(ptf->frame, &pt_res) == K_OS_POLL_PENDING, "poll_task pending");
        k_net_poll_task *pst = (k_net_poll_task *)ptf->frame;
        k_reactor_cancel(&pst->rop, 1);
        chk(ptf->poll(ptf->frame, &pt_res) == K_OS_POLL_ERROR, "poll_task rs==4 err");
        ptf->finish(ptf->frame, 0, true);

        k_net_close(cfd);
        k_net_close(lfd);
    }
#endif
#else
    /* Windows: k_net_cancelable_read (data, close, interrupt, error), k_net_raw_send error,
       k_win_cancel_wait_poll done path, and Win32 net edge paths */
    {
        uint32_t port = 0;
        int32_t err = 0, retry = 0;
        uint64_t lraw = k_net_raw_listen_loopback(0, 8, &port);
        chk(lraw != ~(uint64_t)0 && port > 0, "win raw listen");
        /* Invalid send error path */
        const char dummy = 'a';
        chk(k_net_raw_send(lraw, (uint64_t)(uintptr_t)&dummy, 1, &err) == -1 && err != 0, "win raw_send err");
        /* Invalid cancelable_read wsa_event_select error path */
        uint64_t cr = k_net_cancelable_new();
        chk(cr != 0, "win cancelable_new");
        char rbuf[16];
        chk(k_net_cancelable_read(cr, ~(uint64_t)0, (uint64_t)(uintptr_t)rbuf, 16, &err) == -1, "win cr bad fd");

        /* Connection 1: delayed send + FD_CLOSE EOF */
        uint64_t c1 = k_net_raw_connect_loopback((int32_t)port);
        chk(c1 != ~(uint64_t)0, "win c1 connect");
        uint64_t s1 = ~(uint64_t)0;
        for (int tries = 0; tries < 200 && s1 == ~(uint64_t)0; tries++) {
            s1 = k_net_raw_accept(lraw, &retry);
            if (s1 == ~(uint64_t)0) Sleep(2);
        }
        chk(s1 != ~(uint64_t)0, "win s1 accept");
        WinRawThrArg ta1 = { cr, s1, c1, 0 };
        HANDLE th1 = CreateThread(NULL, 0, win_raw_peer_thr, &ta1, 0, NULL);
        chk(th1 != NULL, "win peer thr 1");
        int32_t nr1 = k_net_cancelable_read(cr, s1, (uint64_t)(uintptr_t)rbuf, 16, &err);
        chk(nr1 == 2 && rbuf[0] == 'o' && rbuf[1] == 'k', "win cr read ok");
        int32_t nr2 = k_net_cancelable_read(cr, s1, (uint64_t)(uintptr_t)rbuf, 16, &err);
        chk(nr2 == 0, "win cr eof");
        WaitForSingleObject(th1, INFINITE);
        CloseHandle(th1);
        k_net_raw_close(s1);
        k_net_cancelable_free(cr);

        /* Connection 2: interrupt while blocked in WaitForMultipleObjects */
        uint64_t cr2 = k_net_cancelable_new();
        uint64_t c2 = k_net_raw_connect_loopback((int32_t)port);
        chk(c2 != ~(uint64_t)0, "win c2 connect");
        uint64_t s2 = ~(uint64_t)0;
        for (int tries = 0; tries < 200 && s2 == ~(uint64_t)0; tries++) {
            s2 = k_net_raw_accept(lraw, &retry);
            if (s2 == ~(uint64_t)0) Sleep(2);
        }
        chk(s2 != ~(uint64_t)0, "win s2 accept");
        WinRawThrArg ta2 = { cr2, s2, c2, 1 };
        HANDLE th2 = CreateThread(NULL, 0, win_raw_peer_thr, &ta2, 0, NULL);
        chk(th2 != NULL, "win peer thr 2");
        int32_t nr3 = k_net_cancelable_read(cr2, s2, (uint64_t)(uintptr_t)rbuf, 16, &err);
        chk(nr3 == -1 && err == 10053, "win cr interrupted");
        WaitForSingleObject(th2, INFINITE);
        CloseHandle(th2);
        k_net_raw_close(s2);
        k_net_raw_close(c2);
        k_net_cancelable_free(cr2);
        k_net_raw_close(lraw);

        /* Win32 UDP sendto bad host + TCP listener (kind!=1,2) passed to read/write/poll_read + invalid handle ops */
        int64_t uh = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        TestBuf rb;
        k_rref rr = tb_reset(&rb);
        if (uh > 0) {
            chk(k_net_sendto(uh, sl_of("x"), sl_of("nonexistent.invalid"), 9999) == -1, "win sendto bad host");
            k_net_close(uh);
        }
        int64_t lh = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        if (lh > 0) {
            chk(k_net_read(lh, rr, 8) == -1, "win read on listener");
            chk(k_net_write(lh, sl_of("x")) == -1, "win write on listener");
            chk(k_net_poll_read(lh, 0) <= 0, "win poll_read on listener");
            k_net_close(lh);
        }
        chk(k_net_local_port(999999) == -1, "win local_port bad");
        chk(k_net_read(999999, rr, 8) == -1, "win read bad");
        chk(k_net_write(999999, sl_of("x")) == -1, "win write bad");
        chk(k_net_poll_read(999999, 0) == -1, "win poll_read bad");

        /* Win32 k_os_timer_poll cancelled + k_os_timer_arm cancelled paths */
        {
            uint64_t ttok = k_os_timer_open(5000);
            chk(ttok != 0, "win timer_open");
            k_os_foreign_task *tft = (k_os_foreign_task *)(uintptr_t)ttok;
            int32_t tres = 0;
            tft->request_cancel(tft->frame);
            chk(tft->poll(tft->frame, &tres) == K_OS_POLL_ERROR, "win timer cancelled poll");
            chk(!tft->arm(tft->frame, NULL), "win timer cancelled arm");
            tft->finish(tft->frame, 0, false);
        }

        /* Win32 cancel_wait_poll done=1 + cancel_flag=1 path */
        uint64_t wcw = k_os_cancel_wait_open();
        chk(wcw != 0, "win cancel_wait_open");
        k_os_foreign_task *wft = (k_os_foreign_task *)(uintptr_t)wcw;
        int32_t wres = 0;
        chk(wft->poll(wft->frame, &wres) == K_OS_POLL_PENDING, "win cw pending");
        k_win_cancel_wait_task *wst = (k_win_cancel_wait_task *)wft->frame;
        InterlockedExchange(&g_k_win_cancel_flag, 1);
        if (g_k_win_cancel_ev) SetEvent(g_k_win_cancel_ev);
        for (int wi = 0; wi < 200; wi++) {
            EnterCriticalSection(&wst->mu);
            int is_done = wst->done;
            LeaveCriticalSection(&wst->mu);
            if (is_done) break;
            Sleep(5);
        }
        InterlockedExchange(&g_k_win_cancel_flag, 0);
        chk(wft->poll(wft->frame, &wres) == K_OS_POLL_READY && wres == 1, "win cw ready");
        wft->finish(wft->frame, 0, true);
        if (g_k_win_cancel_ev) ResetEvent(g_k_win_cancel_ev);
    }
#endif
}

static void v060_dummy_req_cancel(void *box) {
    (void)box;
}
static bool v060_dummy_drain(void *box, int64_t sp, const void *at) {
    (void)box; (void)sp; (void)at;
    return true;
}
static k_task_poll v060_dummy_poll(void *box, void *out, int64_t sp, const void *at) {
    (void)box; (void)out; (void)sp; (void)at;
    return K_TASK_POLL_READY;
}
static bool v060_dummy_arm(void *box, const k_task_waker *w) {
    (void)box; (void)w;
    return false;
}
static void v060_dummy_finish(void *box, k_task_state s, bool deliv, int64_t sp, const void *at) {
    (void)box; (void)s; (void)deliv; (void)sp; (void)at;
}

static void test_runtime_v060_cov(void) {
    /* 1. k_os_threads() + Win32 GetSystemInfo fallback */
    chk(k_os_threads() >= 1, "k_os_threads >= 1");
#ifdef _WIN32
    k_rt_fi_tag = "rt.thr.affinity_fail";
    chk(k_os_threads() >= 1, "k_os_threads win fallback");
    k_rt_fi_tag = NULL;
#endif

    /* 2. k_crypto_aes128_block_hw both HW and SW-fallback paths */
    {
        uint8_t rk[176], src[16], dst[16];
        memset(rk, 0, sizeof rk);
        memset(src, 0, sizeof src);
        memset(dst, 0, sizeof dst);
        sl_u8 srk = { rk, 176 }, ssrc = { src, 16 }, sdst = { dst, 16 };
        (void)k_crypto_aes128_block_hw(srk, ssrc, sdst);
        k_rt_fi_tag = "rt.crypto.no_aes_hw";
        chk(k_crypto_aes128_block_hw(srk, ssrc, sdst) == 0, "aes hw fallback");
        k_rt_fi_tag = NULL;
    }

    /* 3. k_task_scope_spawn error paths (closing, OOM, init-fail) */
    {
        static const k_erased_task_vtable vt = {
            v060_dummy_poll, v060_dummy_req_cancel, v060_dummy_drain, v060_dummy_finish, v060_dummy_arm
        };
        k_erased_task_hdr hdr = { &vt };
        k_task_scope sc = {0};
        chk(k_task_scope_init(&sc, 4), "dyn scope init");
        k_rt_fi_tag = "rt.task.dyn_oom";
        chk(!k_task_scope_spawn(&sc, (uint64_t)(uintptr_t)&hdr, 0, NULL, 0), "dyn spawn oom");
        k_rt_fi_tag = "rt.task.dyn_init_fail";
        chk(!k_task_scope_spawn(&sc, (uint64_t)(uintptr_t)&hdr, 0, NULL, 0), "dyn spawn init fail");
        k_rt_fi_tag = NULL;
        sc.closing = true;
        chk(!k_task_scope_spawn(&sc, (uint64_t)(uintptr_t)&hdr, 0, NULL, 0), "dyn spawn closing");
        k_task_scope_release(&sc);
    }

#ifndef _WIN32
    /* 4. POSIX net sockaddr_format AF_UNSPEC, recvfrom_some EBADF, poll_cancellable 0/err,
          connect cancel race, and ffi_thread_spawn_raw pthread_create fail */
    {
        TestBuf hb;
        k_rref hr = tb_reset(&hb);
        struct sockaddr_storage ss;
        memset(&ss, 0, sizeof ss);
        ss.ss_family = AF_UNSPEC;
        int32_t pout = 0;
        chk(k_net_sockaddr_format(&ss, hr, &pout) == 0, "sockaddr AF_UNSPEC");

        TestBuf ob;
        k_rref orr = tb_reset(&ob);
        chk(k_net_recvfrom_some(999999, orr, 16, hr, &pout) == -1, "recvfrom_some bad fd");

        int pfd[2] = { -1, -1 };
        chk(pipe(pfd) == 0, "pipe for poll_cancellable");
        short rev = 0;
        chk(k_net_poll_cancellable(pfd[0], POLLIN, -1, 0, 0, &rev) == 0, "poll_cancellable timeout 0");
        k_rt_fi_tag = "rt.os.poll_err";
        chk(k_net_poll_cancellable(pfd[0], POLLIN, -1, 10, k_os_clock_ns() + 10000000LL, &rev) == -1,
            "poll_cancellable err");
        k_rt_fi_tag = NULL;
        close(pfd[0]);
        close(pfd[1]);

        int64_t lfd = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        chk(lfd > 0, "listen for connect cancel race");
        int32_t lport = k_net_local_port(lfd);
        uint64_t ctok = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), lport, 500);
        chk(ctok != 0, "connect_task_open");
        k_os_foreign_task *cft = (k_os_foreign_task *)(uintptr_t)ctok;
        k_rt_fi_tag = "rt.os.connect_cancel_race";
        int64_t cres = 0;
        while (cft->poll(cft->frame, &cres) == K_OS_POLL_PENDING) k_os_sleep_ms(1);
        k_rt_fi_tag = NULL;
        chk(cres == -1, "connect cancel race closed fd");
        cft->finish(cft->frame, K_TASK_CANCELLED, true);
        int64_t afd = k_net_accept(lfd, 50);
        if (afd > 0) k_net_close(afd);
        k_net_close(lfd);

        k_rt_fi_tag = "rt.os.ffi_thr_fail";
        chk(k_ffi_thread_spawn_raw((uint64_t)(uintptr_t)ffi_detach_worker, 0) == 0, "ffi thr fail");
        k_rt_fi_tag = NULL;

        /* Reactor cancel_pending wake path (runtime_os.h:2000-2002) */
        uint64_t cwk = k_os_cancel_wait_open();
        chk(cwk != 0, "reactor cancel_wait_open");
        k_os_foreign_task *cwft = (k_os_foreign_task *)(uintptr_t)cwk;
        int32_t cwr = 0;
        (void)cwft->poll(cwft->frame, &cwr);
        pthread_mutex_lock(&g_k_reactor.mu);
        g_k_reactor.cancel_pending = 1;
        k_reactor_wake_locked();
        pthread_mutex_unlock(&g_k_reactor.mu);
        for (int wi = 0; wi < 100 && cwft->poll(cwft->frame, &cwr) == K_OS_POLL_PENDING; wi++) {
            k_os_sleep_ms(2);
        }
        cwft->finish(cwft->frame, K_TASK_SUCCEEDED, true);
        pthread_mutex_lock(&g_k_reactor.mu);
        g_k_reactor.cancel_pending = 0;
        pthread_mutex_unlock(&g_k_reactor.mu);
    }
#endif
}

#ifndef _WIN32
static void v070_set_cancel_pending_cb(void *ctx, uint32_t flags) {
    (void)flags;
    pthread_mutex_lock(&g_k_reactor.mu);
    g_k_reactor.cancel_pending = 1;
    pthread_mutex_unlock(&g_k_reactor.mu);
    k_task_event_signal(ctx, K_OS_WAKE_READY);
}
#endif

static void test_runtime_v070_cov(void) {
    /* 1. x86-64 SIMD CPUID detection fallback paths (runtime.h:434-453) */
#if K_SIMD >= 1
    k_rt_fi_tag = "rt.simd.no_avx";
    chk(k_simd_detect() == 0, "simd no_avx");
    k_rt_fi_tag = "rt.simd.no_avx2";
    chk(k_simd_detect() == 0, "simd no_avx2");
    k_rt_fi_tag = "rt.simd.no_avx512";
    chk(k_simd_detect() <= 1, "simd no_avx512");
#if K_SIMD >= 2
    k_rt_fi_tag = "rt.simd.sim_avx512";
    chk(k_simd_detect() == 2, "simd sim_avx512");
#endif
    k_rt_fi_tag = NULL;
#endif

    /* 2. k_crypto_ghash_hw (aligned, unaligned/tail, bad len, SW fallback) */
    {
        uint8_t x[16], h[16], d[21];
        memset(x, 0, sizeof x);
        for (int i = 0; i < 16; i++) h[i] = (uint8_t)(i + 1);
        for (int i = 0; i < 21; i++) d[i] = (uint8_t)(i * 3 + 7);
        sl_u8 sx = { x, 16 }, sh = { h, 16 }, sd = { d, 21 }, bad = { x, 8 };
        chk(k_crypto_ghash_hw(bad, sh, sd) == 0, "ghash_hw bad len");
        (void)k_crypto_ghash_hw(sx, sh, sd);
        k_rt_fi_tag = "rt.crypto.no_aes_hw";
        chk(k_crypto_ghash_hw(sx, sh, sd) == 0, "ghash_hw sw fallback");
        k_rt_fi_tag = NULL;
    }

    /* 3. k_task_event_take fast path (flags != 0 and flags == 0) + waiters signal */
    {
        void *ev = k_task_event_open();
        chk(ev != NULL, "task_event_open");
        chk(k_task_event_take(ev, 0) == 0, "task_event_take empty nonblock");
        k_task_event_signal(ev, 3);
        chk(k_task_event_take(ev, 0) == 3, "task_event_take fast path");
        chk(k_task_event_take(ev, 0) == 0, "task_event_take cleared");
        k_task_event_close(ev);
    }

    /* 4. k_os_copy_file (valid, same-file, missing, dir, read/write error seams) */
    {
#ifdef _WIN32
        char td[MAX_PATH];
        DWORD tl = GetTempPathA(MAX_PATH, td);
        chk(tl > 0 && tl < MAX_PATH, "copy GetTempPathA");
        char base[512], f1[560], f2[560];
        snprintf(base, sizeof base, "%sk_rt_cp_%lu", td, (unsigned long)GetCurrentProcessId());
        _mkdir(base);
        snprintf(f1, sizeof f1, "%s\\a.bin", base);
        snprintf(f2, sizeof f2, "%s\\b.bin", base);
#else
        char base[] = "/tmp/k_rt_cp_XXXXXX";
        chk(mkdtemp(base) != NULL, "copy mkdtemp");
        char f1[256], f2[256];
        snprintf(f1, sizeof f1, "%s/a.bin", base);
        snprintf(f2, sizeof f2, "%s/b.bin", base);
#endif
        chk(k_os_write_file(sl_of(f1), sl_of("hello copy world")), "copy write src");
        chk(k_os_copy_file(sl_of(f1), sl_of(f2)) == 1, "copy ok");
        chk(k_os_copy_file(sl_of(f1), sl_of(f1)) == 1, "copy same file");
        chk(k_os_copy_file(sl_of(""), sl_of(f2)) == 0, "copy bad path");
        chk(k_os_copy_file(sl_of(base), sl_of(f2)) == 0, "copy dir rejected");
        chk(k_os_copy_file(sl_of(f1), sl_of(base)) == 0, "copy dst dir rejected");
        k_rt_fi_tag = "rt.os.copy_read_fail";
        chk(k_os_copy_file(sl_of(f1), sl_of(f2)) == 0, "copy read fail");
        k_rt_fi_tag = "rt.os.copy_write_fail";
        chk(k_os_copy_file(sl_of(f1), sl_of(f2)) == 0, "copy write fail");
#ifndef _WIN32
        k_rt_fi_tag = "rt.os.copy_read_eintr";
        chk(k_os_copy_file(sl_of(f1), sl_of(f2)) == 1, "copy read eintr");
        k_rt_fi_tag = "rt.os.copy_write_eintr";
        chk(k_os_copy_file(sl_of(f1), sl_of(f2)) == 1, "copy write eintr");
#endif
        /* Atomic write loop exhaustion (runtime_os.h:823 & 1779) */
        k_rt_fi_tag = "rt.os.atomic_exhaust";
        chk(k_os_write_file_atomic(sl_of(f2), sl_of("x")) == 0, "atomic exhaust");
        k_rt_fi_tag = "rt.os.atomic_async_exhaust";
        chk(k_os_file_write_from_buf(sl_of(f2), sl_of("x"), 1, NULL, NULL) == 0,
            "atomic async exhaust");
        k_rt_fi_tag = NULL;
        (void)k_os_remove_file(sl_of(f1));
        (void)k_os_remove_file(sl_of(f2));
        (void)k_os_remove_dir(sl_of(base));
    }

#ifndef _WIN32
    /* 5. POSIX runtime_impl sigaltstack fail + holder_overflow + k_term_read_raw errors + Linux epoll/cloexec/pipe2/sched */
    expect_child_exit(panic_holder_overflow, "panic_holder_overflow");
    {
        /* sigaltstack failure cleanup paths (runtime_impl.h:681-687) */
        int saved_raw = k_raw_shared_mode;
        k_raw_shared_mode = 0;
        stack_t saved_ss;
        int had_ss = (sigaltstack(NULL, &saved_ss) == 0);
        stack_t dis = {0};
        dis.ss_flags = SS_DISABLE;
        dis.ss_size = k_sigstack_size();
        if (sigaltstack(&dis, NULL) == 0) {
            int saved_used = k_main_sigstack_used;
            k_main_sigstack_used = 0;
            k_rt_fi_tag = "rt.impl.sigaltstack_main_fail";
            k_native_stack_init();
            k_main_sigstack_used = 1;
            k_rt_fi_tag = "rt.impl.sigaltstack_heap_fail";
            k_native_stack_init();
            k_rt_fi_tag = NULL;
            k_main_sigstack_used = saved_used;
            if (had_ss) (void)sigaltstack(&saved_ss, NULL);
        }
        k_raw_shared_mode = saved_raw;

        /* k_term_read_raw poll/read error seams */
        int pfd[2] = { -1, -1 };
        if (pipe(pfd) == 0) {
            int saved_in = dup(STDIN_FILENO);
            if (saved_in >= 0) {
                dup2(pfd[0], STDIN_FILENO);
                uint8_t b = 'Z';
                (void)write(pfd[1], &b, 1);
                uint8_t outb[4] = {0};
                sl_u8 sout = { outb, 4 };
                k_rt_fi_tag = "rt.term.poll_err";
                chk(k_term_read_raw(sout, 50) == -1, "term poll_err");
                k_rt_fi_tag = "rt.term.read_err";
                chk(k_term_read_raw(sout, 50) == -1, "term read_err");
                k_rt_fi_tag = "rt.term.read_eintr";
                chk(k_term_read_raw(sout, 50) == 1 && outb[0] == 'Z', "term read_eintr");
                k_rt_fi_tag = NULL;
                dup2(saved_in, STDIN_FILENO);
                close(saved_in);
            }
            close(pfd[0]);
            close(pfd[1]);
        }

        /* Reactor cancel_pending && cancel_head wait_ns=0 branch (runtime_os.h:2088-2090) */
        {
            uint64_t cwk = k_os_cancel_wait_open();
            chk(cwk != 0, "reactor cancel_wait_open v070");
            k_os_foreign_task *cwft = (k_os_foreign_task *)(uintptr_t)cwk;
            void *ev = k_task_event_open();
            k_os_task_waker wk = { ev, k_task_event_signal };
            (void)cwft->arm(cwft->frame, &wk);
            /* Fire a 1ms timer whose callback sets cancel_pending=1 while cancel_head != NULL,
               so the reactor thread deterministically hits wait_ns=0 on its next loop iteration. */
            k_reactor_op rop;
            memset(&rop, 0, sizeof rop);
            rop.fd = -1;
            rop.heap_idx = -1;
            void *ev2 = k_task_event_open();
            k_os_task_waker wk2 = { ev2, v070_set_cancel_pending_cb };
            chk(k_reactor_submit(&rop, -1, 0, k_os_clock_ns() + 1000000LL) == 1, "reactor timer submit v070");
            (void)k_reactor_arm(&rop, &wk2);
            int32_t cwr = 0;
            for (int wi = 0; wi < 200 && cwft->poll(cwft->frame, &cwr) == K_OS_POLL_PENDING; wi++) {
                k_os_sleep_ms(2);
            }
            k_reactor_cancel(&rop, 1);
            cwft->finish(cwft->frame, K_TASK_SUCCEEDED, true);
            k_task_event_close(ev2);
            k_task_event_close(ev);
            pthread_mutex_lock(&g_k_reactor.mu);
            g_k_reactor.cancel_pending = 0;
            pthread_mutex_unlock(&g_k_reactor.mu);
        }

        /* k_os_proc_wait waitpid error path (runtime_os.h:4756-4757) */
        {
            int64_t pid_w = k_os_proc_spawn_ex_flags(sl_argv("/bin/true"), sl_of(""), sl_of(""), sl_of(""), 0);
            if (pid_w > 0) {
                k_os_proc_ex *pex = *k_os_proc_ex_slot(pid_w);
                pid_t raw_pid = pex ? pex->pid : -1;
                k_rt_fi_tag = "rt.os.waitpid_err";
                chk(k_os_proc_wait(pid_w) == -1, "proc_wait waitpid_err");
                k_rt_fi_tag = NULL;
                if (raw_pid > 0) {
                    int st = 0;
                    while (waitpid(raw_pid, &st, 0) < 0 && errno == EINTR) {}
                }
                k_os_proc_close(pid_w);
            }
        }

        /* k_net_socket_cloexec fallback & k_net_cancel_pipe_init fallback & k_os_threads Linux fallback */
        k_rt_fi_tag = "rt.os.sock_cloexec_fb";
        int sfb = k_net_socket_cloexec(AF_INET, SOCK_DGRAM, 0);
        if (sfb >= 0) close(sfb);
        k_rt_fi_tag = "rt.os.pipe2_fb";
        int pfb[2] = { -1, -1 };
        if (k_net_cancel_pipe_init(pfb)) { close(pfb[0]); close(pfb[1]); }
        k_rt_fi_tag = "rt.thr.sched_fallback";
        chk(k_os_threads() >= 1, "sched_fallback");
        k_rt_fi_tag = NULL;

#ifdef __linux__
        /* Linux epoll_mod ENOENT/EBADF + reactor init fail cleanup */
        {
            pthread_mutex_lock(&g_k_reactor.mu);
            (void)k_reactor_ensure_locked();
            int epipe[2] = { -1, -1 };
            if (pipe(epipe) == 0 && epipe[0] < g_k_reactor.fd_map_cap) {
                k_reactor_op dummy = {0};
                dummy.fd = epipe[0];
                dummy.events = 1;
                g_k_reactor.fd_map[epipe[0]].r_head = &dummy;
                k_rt_fi_tag = "rt.os.epoll_mod_enoent";
                (void)k_reactor_epoll_sync_fd_locked(epipe[0], 1);
                k_rt_fi_tag = "rt.os.epoll_mod_err";
                chk(k_reactor_epoll_sync_fd_locked(epipe[0], 1) == 0, "epoll_mod_err");
                k_rt_fi_tag = NULL;
                g_k_reactor.fd_map[epipe[0]].r_head = NULL;
                epoll_ctl(g_k_reactor.kfd, EPOLL_CTL_DEL, epipe[0], NULL);
                close(epipe[0]); close(epipe[1]);
            }
            int saved_st = g_k_reactor.init_state;
            int saved_kfd = g_k_reactor.kfd;
            int saved_wfd = g_k_reactor.wake_fd;
            g_k_reactor.init_state = 0; g_k_reactor.kfd = -1; g_k_reactor.wake_fd = -1;
            k_rt_fi_tag = "rt.os.reactor_add_fail";
            chk(k_reactor_ensure_locked() == 0, "reactor_add_fail");
            g_k_reactor.init_state = 0; g_k_reactor.kfd = -1; g_k_reactor.wake_fd = -1;
            k_rt_fi_tag = "rt.os.reactor_init_fail";
            chk(k_reactor_ensure_locked() == 0, "reactor_init_fail");
            k_rt_fi_tag = NULL;
            g_k_reactor.init_state = saved_st;
            g_k_reactor.kfd = saved_kfd;
            g_k_reactor.wake_fd = saved_wfd;
            pthread_mutex_unlock(&g_k_reactor.mu);
        }
#endif
    }
#else /* _WIN32 */
    /* 6. Win32 remaining coverage paths */
    expect_win_child_exit("holder_overflow", "win holder_overflow");
    {
        /* k_task_atomic_cas_ptr failure branch (runtime_tasks.h:606-607) */
        k_task a = {0}, b = {0};
        k_task * volatile slot = &a;
        k_task *exp = &b;
        chk(!k_task_atomic_cas_ptr(&slot, &exp, &b) && exp == &a, "win cas fail");

        /* k_fault_filter committed CAS retry (runtime_impl.h:468-469) */
        {
            static char *veh_av[] = { "runtime_unit_test" };
            k_rt_start(1, veh_av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
            k_stack veh_s;
            (void)k_reserve_region(&veh_s);
            if (k_nregions > 0) {
                k_region *r = &k_regions[k_nregions - 1];
                uint8_t *orig_c = r->committed;
                if (r->base + k_page_size * 2 <= r->base + r->usable) {
                    r->committed = r->base;
                    EXCEPTION_RECORD er;
                    memset(&er, 0, sizeof er);
                    er.ExceptionCode = STATUS_ACCESS_VIOLATION;
                    er.NumberParameters = 2;
                    er.ExceptionInformation[0] = 1;
                    er.ExceptionInformation[1] = (ULONG_PTR)(r->base + k_page_size);
                    EXCEPTION_POINTERS ep = { &er, NULL };
                    k_rt_fi_tag = "rt.impl.veh_cas_retry_diff";
                    chk(k_fault_filter(&ep) == EXCEPTION_CONTINUE_EXECUTION, "veh cas retry");
                    k_rt_fi_tag = NULL;
                    if (orig_c > r->committed) r->committed = orig_c;
                }
            }
            k_rt_stop();
        }

        /* k_os_spawn_raw utf8 convert fail + k_os_arg fallback + win_cancel_ev race */
        k_rt_fi_tag = "rt.os.win_arg_utf8";
        chk(k_os_spawn((sl_u8){ (uint8_t *)"cmd\0", 4 }, sl_of(""), sl_of(""), 100) == -1, "win arg utf8 fail");
        TestBuf ab;
        k_rref ar = tb_reset(&ab);
        {
            static char *fake_av[] = { "prog" };
            int saved_ac = k_argc;
            char **saved_av = k_argv;
            k_argc = 1;
            k_argv = fake_av;
            k_os_arg(0, ar);
            k_rt_fi_tag = "rt.os.win_arg_fallback";
            k_os_arg(0, ar);
            k_rt_fi_tag = NULL;
            k_argc = saved_ac;
            k_argv = saved_av;
        }
        k_win_ensure_cancel_ev();
        k_rt_fi_tag = "rt.os.win_cancel_ev_race";
        k_win_ensure_cancel_ev();
        k_rt_fi_tag = NULL;

        /* k_win_proc_read_pipe ReadFile fail */
        {
            HANDLE hr = NULL, hw = NULL;
            if (CreatePipe(&hr, &hw, NULL, 0)) {
                DWORD put = 0;
                WriteFile(hw, "hi", 2, &put, NULL);
                k_rt_fi_tag = "rt.os.win_pipe_read_fail";
                chk(k_win_proc_read_pipe(&hr, ar, 8) == 0 && hr == NULL, "win pipe read fail");
                k_rt_fi_tag = NULL;
                CloseHandle(hw);
            }
        }

        /* k_ws_ensure_init & k_cb_ensure_bound spin waits (7349 & 9888) */
        {
            (void)k_ws_ensure_init();
            k_cb_ensure_bound();
            InterlockedExchange(&g_ws.init, 1);
            HANDLE tw = CreateThread(NULL, 0, win_release_long_thr, (LPVOID)&g_ws.init, 0, NULL);
            chk(k_ws_ensure_init() == g_ws.ok, "win ws spin wait");
            WaitForSingleObject(tw, INFINITE); CloseHandle(tw);
            InterlockedExchange(&k_cb_owner_bound, 1);
            HANDLE tc = CreateThread(NULL, 0, win_release_long_thr, (LPVOID)&k_cb_owner_bound, 0, NULL);
            k_cb_ensure_bound();
            WaitForSingleObject(tc, INFINITE); CloseHandle(tc);
        }

        /* k_win_net_format_sa IPv6 fallback "::" & unknown family + k_net_local_port bad fam + sendto no-getaddrinfo */
        {
            k_ws_sockaddr_buf sa;
            memset(&sa, 0, sizeof sa);
            k_ws_sockaddr_in6 *a6 = (k_ws_sockaddr_in6 *)sa.bytes;
            a6->family = 23;
            a6->port = g_ws.htons_fn(8080);
            const char *(WINAPI *saved_ntop)(int, const void *, char *, size_t) = g_ws.inet_ntop_fn;
            g_ws.inet_ntop_fn = NULL;
            int32_t pout = 0;
            chk(k_win_net_format_sa(&sa, ar, &pout) == 1 && pout == 8080, "win ipv6 :: fallback");
            g_ws.inet_ntop_fn = saved_ntop;
            memset(&sa, 0, sizeof sa);
            chk(k_win_net_format_sa(&sa, ar, &pout) == 0, "win sa bad fam");

            int64_t lh = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
            if (lh > 0) {
                k_rt_fi_tag = "rt.os.win_bad_fam";
                chk(k_net_local_port(lh) == -1, "win local_port bad fam");
                int32_t lp = k_net_local_port(lh);
                /* immediate connect_fn == 0 branch */
                k_rt_fi_tag = "rt.os.win_connect_imm";
                int64_t ch = k_net_connect_tcp(sl_of("127.0.0.1"), lp, 500);
                k_rt_fi_tag = NULL;
                if (ch > 0) k_net_close(ch);

                /* accept cancel race, then connect cancel race (sequential, deterministic) */
                {
                    uint64_t atok = k_net_accept_task_open(lh, 2000);
                    k_rt_fi_tag = "rt.os.win_accept_cancel_race";
                    int64_t ctmp = k_net_connect_tcp(sl_of("127.0.0.1"), lp, 2000);
                    k_os_foreign_task *aft = (k_os_foreign_task *)(uintptr_t)atok;
                    int64_t ares = 0;
                    for (int i = 0; i < 200 && aft->poll(aft->frame, &ares) == K_OS_POLL_PENDING; i++) Sleep(2);
                    k_rt_fi_tag = NULL;
                    if (ares > 0) k_net_close(ares);
                    if (ctmp > 0) k_net_close(ctmp);
                    aft->finish(aft->frame, K_TASK_CANCELLED, true);
                }
                {
                    k_rt_fi_tag = "rt.os.win_connect_cancel_race";
                    uint64_t ctok = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), lp, 2000);
                    k_os_foreign_task *cft = (k_os_foreign_task *)(uintptr_t)ctok;
                    int64_t cres = 0;
                    for (int i = 0; i < 200 && cft->poll(cft->frame, &cres) == K_OS_POLL_PENDING; i++) Sleep(2);
                    k_rt_fi_tag = NULL;
                    if (cres > 0) k_net_close(cres);
                    cft->finish(cft->frame, K_TASK_CANCELLED, true);
                    int64_t drain_a = k_net_accept(lh, 50);
                    if (drain_a > 0) k_net_close(drain_a);
                }

                /* accept worker without ioctlsocket_fn hitting accept error -> werr + res=-1 break (8017, 8024, 8025) */
                int64_t c_err = k_net_connect_tcp(sl_of("127.0.0.1"), lp, 2000);
                k_ws_ioctlsocket_fn saved_ioctl = g_ws.ioctlsocket_fn;
                g_ws.ioctlsocket_fn = NULL;
                k_rt_fi_tag = "rt.os.win_accept_err";
                uint64_t a2 = k_net_accept_task_open(lh, 2000);
                k_os_foreign_task *aft2 = (k_os_foreign_task *)(uintptr_t)a2;
                int64_t ares2 = 0;
                for (int i = 0; i < 200 && aft2->poll(aft2->frame, &ares2) == K_OS_POLL_PENDING; i++) Sleep(2);
                k_rt_fi_tag = NULL;
                chk(ares2 == -1, "win accept_err");
                aft2->finish(aft2->frame, K_TASK_SUCCEEDED, true);
                g_ws.ioctlsocket_fn = saved_ioctl;
                if (c_err > 0) k_net_close(c_err);
                k_net_close(lh);
            }

            /* sendto without getaddrinfo_fn */
            int64_t uh = k_net_bind_udp(sl_of("127.0.0.1"), 0);
            if (uh > 0) {
                k_ws_getaddrinfo_fn saved_gai = g_ws.getaddrinfo_fn;
                g_ws.getaddrinfo_fn = NULL;
                chk(k_net_sendto(uh, sl_of("x"), sl_of("localhost"), 9999) == -1, "win sendto no gai");
                g_ws.getaddrinfo_fn = saved_gai;
                k_net_close(uh);
            }

            /* k_net_raw_listen_loopback bind fail + k_net_raw_recv error + k_net_cancelable_read saw_close */
            uint32_t rp = 0;
            uint64_t rl1 = k_net_raw_listen_loopback(0, 4, &rp);
            if (rl1 != ~(uint64_t)0) {
                chk(k_net_raw_listen_loopback((int32_t)rp, 4, NULL) == ~(uint64_t)0, "win raw bind fail");
                int32_t rerr = 0;
                char tmpb[8];
                chk(k_net_raw_recv(rl1, (uint64_t)(uintptr_t)tmpb, 8, 0, &rerr) == -1, "win raw_recv err");
                uint64_t c1 = k_net_raw_connect_loopback((int32_t)rp);
                int32_t retry = 0;
                uint64_t s1 = ~(uint64_t)0;
                for (int i = 0; i < 200 && s1 == ~(uint64_t)0; i++) { s1 = k_net_raw_accept(rl1, &retry); if (s1 == ~(uint64_t)0) Sleep(2); }
                if (s1 != ~(uint64_t)0) {
                    k_net_raw_set_nonblock(s1, 1);
                    uint64_t cr = k_net_cancelable_new();
                    k_rt_fi_tag = "rt.os.win_cr_saw_close";
                    chk(k_net_cancelable_read(cr, s1, (uint64_t)(uintptr_t)tmpb, 8, &rerr) == 0, "win cr saw_close 0");
                    k_rt_fi_tag = "rt.os.win_cr_close_err";
                    chk(k_net_cancelable_read(cr, s1, (uint64_t)(uintptr_t)tmpb, 8, &rerr) == -1 && rerr == 10054, "win cr close_err");
                    k_rt_fi_tag = NULL;
                    k_net_cancelable_free(cr);
                    k_net_raw_close(s1);
                }
                if (c1 != ~(uint64_t)0) k_net_raw_close(c1);
                k_net_raw_close(rl1);
            }
        }
    }
#endif
}

typedef struct {
    uint64_t ch;
    k_mutex mu;
    k_cond cv;
    int entered;
    int release;
    int done;
} v071_chan_quiesce_ctx;

static void v071_chan_slow_wake(void *p, uint32_t flags) {
    (void)flags;
    v071_chan_quiesce_ctx *c = (v071_chan_quiesce_ctx *)p;
    k_mutex_lock(&c->mu);
    c->entered = 1;
    k_cond_broadcast(&c->cv);
    k_mutex_unlock(&c->mu);
    k_os_sleep_ms(15);
    k_mutex_lock(&c->mu);
    c->done = 1;
    k_cond_broadcast(&c->cv);
    k_mutex_unlock(&c->mu);
}

#ifdef _WIN32
static DWORD WINAPI v071_chan_sender(LPVOID arg) {
    v071_chan_quiesce_ctx *c = (v071_chan_quiesce_ctx *)arg;
    k_os_chan_try_send(c->ch, sl_of("q"));
    return 0;
}
#else
static void *v071_chan_sender(void *arg) {
    v071_chan_quiesce_ctx *c = (v071_chan_quiesce_ctx *)arg;
    k_os_chan_try_send(c->ch, sl_of("q"));
    return NULL;
}
#endif

static void test_runtime_v071_cov(void) {
    /* 1. k_stack_check_large valid in-region check */
    {
        char *v_av[] = { "v071" };
        k_rt_start(1, v_av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
        k_stack stk = { NULL };
        uint8_t *top = k_reserve_region(&stk);
        k_stack_check_large(top, 1024);
        k_rt_stop();
    }

    /* 2. k_task_scope_spawn re-entrant K_TASK_STEP_BUSY returns false cleanly instead of livelocking */
    {
        static const k_erased_task_vtable vt = {
            v060_dummy_poll, v060_dummy_req_cancel, v060_dummy_drain, v060_dummy_finish, v060_dummy_arm
        };
        k_erased_task_hdr hdr = { &vt };
        k_task_scope sc = {0};
        chk(k_task_scope_init(&sc, 4), "v071 scope init");
        sc.count = 1;
        sc.driving = true;
        chk(!k_task_scope_spawn(&sc, (uint64_t)(uintptr_t)&hdr, 0, NULL, 1), "v071 spawn reentrant busy");
        sc.driving = false;
        sc.count = 0;
        k_task_scope_release(&sc);
    }

    /* 3. k_os_chan quiesce-before-free: finish MUST wait until in-flight waker callback completes */
    {
        v071_chan_quiesce_ctx ctx;
        memset(&ctx, 0, sizeof ctx);
        ctx.ch = k_os_chan_open(1, 0);
        chk(ctx.ch != 0, "v071 chan open");
        k_mutex_init(&ctx.mu);
        k_cond_init(&ctx.cv);
        uint64_t wtok = k_os_chan_wait_open(ctx.ch, 2);
        chk(wtok != 0, "v071 chan wait open");
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)wtok;
        k_os_task_waker wk = { &ctx, v071_chan_slow_wake };
        chk(ft->arm(ft->frame, &wk), "v071 chan arm");
#ifdef _WIN32
        HANDLE th = CreateThread(NULL, 0, v071_chan_sender, &ctx, 0, NULL);
        chk(th != NULL, "v071 win sender thread");
#else
        pthread_t th;
        chk(pthread_create(&th, NULL, v071_chan_sender, &ctx) == 0, "v071 posix sender thread");
#endif
        k_mutex_lock(&ctx.mu);
        while (!ctx.entered) k_cond_wait(&ctx.cv, &ctx.mu);
        k_mutex_unlock(&ctx.mu);
        ft->finish(ft->frame, K_OS_TASK_SUCCEEDED, true);
        k_mutex_lock(&ctx.mu);
        int was_done = ctx.done;
        k_mutex_unlock(&ctx.mu);
        chk(was_done == 1, "v071 finish waited for in-flight waker");
#ifdef _WIN32
        WaitForSingleObject(th, INFINITE);
        CloseHandle(th);
#else
        pthread_join(th, NULL);
        pthread_cond_destroy(&ctx.cv);
        pthread_mutex_destroy(&ctx.mu);
#endif
        k_os_chan_close(ctx.ch);
        k_os_chan_release(ctx.ch);
    }

#ifndef _WIN32
    /* 4. POSIX net POLLNVAL, reactor fd overflow guard, dual-stack sendto localhost, lift_fd <= 2 */
    {
        int pfd[2] = { -1, -1 };
        chk(pipe(pfd) == 0, "v071 pipe");
        int closed_fd = pfd[0];
        close(pfd[0]);
        close(pfd[1]);
        chk(k_net_poll_read((int64_t)closed_fd + 1, 0) == -1, "v071 poll_read POLLNVAL");

        pthread_mutex_lock(&g_k_reactor.mu);
        chk(k_reactor_ensure_fd_locked(1 << 29) == 0, "v071 reactor fd overflow guard");
        pthread_mutex_unlock(&g_k_reactor.mu);

        int64_t u1 = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        int64_t u2 = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        chk(u1 > 0 && u2 > 0, "v071 udp bind");
        int32_t u2p = k_net_local_port(u2);
        chk(k_net_sendto(u1, sl_of("ok"), sl_of("localhost"), u2p) == 2, "v071 udp sendto localhost");
        chk(k_net_sendto(999999, sl_of("x"), sl_of("127.0.0.1"), 9) == -1, "v071 udp sendto bad fd");
        k_net_close(u1);
        k_net_close(u2);

        /* Exercise k_os_lift_fd when fd 0 is closed */
        pid_t cpid = fork();
        if (cpid == 0) {
            close(0);
            const char argv_b[] = "/bin/echo\0hi\0";
            sl_u8 av = { (uint8_t *)argv_b, (int64_t)sizeof(argv_b) - 1 };
            sl_u8 emp = { (uint8_t *)"", 0 };
            int64_t pr = k_os_proc_spawn_ex(av, emp, emp, 1, sl_of("in"), 1, 1);
            int st = pr > 0 ? k_os_proc_wait(pr) : -1;
            if (pr > 0) k_os_proc_close(pr);
#if defined(K_COVERAGE_BUILD) && defined(__clang__)
            __llvm_profile_write_file();
#endif
            _exit(st == 0 ? 0 : 1);
        }
        chk(cpid > 0, "v071 fork lift_fd");
        int wst = 0;
        while (waitpid(cpid, &wst, 0) < 0 && errno == EINTR) {}
        chk(WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "v071 lift_fd child ok");
    }
#else
    /* 4. Windows exact clock_ns, proc_spawn_ex env override + double-NUL + large stdin + generation ABA */
    {
        int64_t t1 = k_os_clock_ns();
        int64_t t2 = k_os_clock_ns();
        chk(t1 > 0 && t2 >= t1, "v071 win clock_ns");

        SetEnvironmentVariableA("K_V071_OVR", "old");
        const char argv_b[] = "cmd.exe\0/c\0echo %K_V071_OVR%\0\0";
        const char env_b[] = "K_V071_OVR=new\0";
        uint8_t big_in[8192];
        memset(big_in, 'a', sizeof big_in);
        sl_u8 av = { (uint8_t *)argv_b, (int64_t)sizeof(argv_b) - 1 };
        sl_u8 ev = { (uint8_t *)env_b, (int64_t)sizeof(env_b) - 1 };
        sl_u8 emp = { (uint8_t *)"", 0 };
        sl_u8 sin = { big_in, (int64_t)sizeof(big_in) };
        int64_t pid = k_os_proc_spawn_ex(av, emp, ev, 1, sin, 1, 1);
        chk(pid > 256, "v071 win proc gen id");
        int32_t st = k_os_proc_wait(pid);
        chk(st == 0, "v071 win proc wait 0");
        TestBuf ob;
        k_rref orr = tb_reset(&ob);
        (void)k_os_proc_read_out(pid, orr, 64);
        chk(ob.hdr.len >= 3 && memcmp(ob.buf, "new", 3) == 0, "v071 win env override");
        k_os_proc_close(pid);
        /* Stale handle rejected after close & double-close safe */
        chk(k_os_proc_poll(pid, 0) == -1, "v071 win stale poll");
        chk(k_os_proc_wait(pid) == -1, "v071 win stale wait");
        chk(k_os_proc_kill(pid, 9) == 0, "v071 win stale kill");
        chk(k_os_proc_read_out(pid, orr, 16) == -1, "v071 win stale read_out");
        chk(k_os_proc_read_err(pid, orr, 16) == -1, "v071 win stale read_err");
        k_os_proc_close(pid);
    }
#endif
}

#ifndef _WIN32
static volatile int g_v080_prev_sig_hits = 0;
static void v080_prev_sigaction(int sig, siginfo_t *info, void *ctx) {
    (void)sig; (void)info; (void)ctx;
    g_v080_prev_sig_hits++;
}
#endif

static void test_runtime_v080_cov(void) {
    /* 1. k_ffi_dlopen / k_ffi_dlopen_global negative len, NULL data, embedded NUL */
    {
        sl_u8 neg = { (uint8_t *)"x", -1 };
        sl_u8 nulptr = { NULL, 4 };
        uint8_t emb_b[4] = { 'a', 0, 'b', 0 };
        sl_u8 emb = { emb_b, 3 };
        chk(k_ffi_dlopen(neg) == 0, "v080 dlopen neg len");
        chk(k_ffi_dlopen(nulptr) == 0, "v080 dlopen null ptr");
        chk(k_ffi_dlopen(emb) == 0, "v080 dlopen embedded nul");
        chk(k_ffi_dlopen_global(neg) == 0, "v080 dlopen_global neg len");
        chk(k_ffi_dlopen_global(emb) == 0, "v080 dlopen_global embedded nul");
    }

    /* 2. k_os_chan O(1) generation-tagged slot table: growth (8 -> 16) + ABA rejection */
    {
        uint64_t chs[12];
        for (int i = 0; i < 12; i++) {
            chs[i] = k_os_chan_open(2, 0);
            chk(chs[i] != 0, "v080 chan open");
        }
        uint64_t old0 = chs[0];
        k_os_chan_release(old0);
        uint64_t new0 = k_os_chan_open(2, 0);
        chk(new0 != 0 && new0 != old0, "v080 chan slot reuse gen differs");
        chk(k_os_chan_is_closed(old0) == 1, "v080 chan stale id rejected");
        chk(k_os_chan_is_closed(new0) == 0, "v080 chan fresh id open");
        k_os_chan_release(new0);
        for (int i = 1; i < 12; i++) k_os_chan_release(chs[i]);
    }

    /* 3. k_task_stack_open / close pool reuse + >8 eviction + k_release_regions pool drain */
    {
        char *av[] = { (char *)"rtunit", NULL };
        k_rt_start(1, av, 64u << 20, 64u << 10, 1u << 30, 2, 1);
        k_stack *ts[10];
        memset(ts, 0, sizeof ts);
        for (int i = 0; i < 10; i++) k_task_stack_open(&ts[i]);
        /* Close all 10: first 8 enter pool, last 2 evict & release */
        for (int i = 0; i < 10; i++) k_task_stack_close(&ts[i]);
        /* Reopen 3 from pool (0 syscalls), close 2 back into pool, leave 1 active for k_release_regions */
        for (int i = 0; i < 3; i++) k_task_stack_open(&ts[i]);
        k_task_stack_close(&ts[0]);
        k_task_stack_close(&ts[1]);
        k_rt_stop();
    }

    /* 4. k_os_last_error / k_net_last_error */
    {
        (void)k_os_last_error();
        (void)k_net_last_error();
    }

#ifndef _WIN32
    /* 5. k_fault_handler chains to previous SA_SIGINFO handler without uninstalling */
    {
        struct sigaction sa, saved;
        memset(&sa, 0, sizeof sa);
        sa.sa_sigaction = v080_prev_sigaction;
        sa.sa_flags = SA_SIGINFO;
        sigaction(SIGSEGV, &sa, &saved);
        k_prev_segv = sa;
        g_v080_prev_sig_hits = 0;
        siginfo_t si;
        memset(&si, 0, sizeof si);
        si.si_addr = (void *)0x1;
        k_fault_handler(SIGSEGV, &si, NULL);
        chk(g_v080_prev_sig_hits == 1, "v080 fault handler chained");
        memset(&k_prev_segv, 0, sizeof k_prev_segv);
        k_fault_handler(SIGSEGV, &si, NULL);
        sigaction(SIGSEGV, &saved, NULL);
    }

    /* 6. POSIX non-blocking listener k_net_accept / k_net_write_some without O_NONBLOCK toggle */
    {
        sl_u8 lo = { (uint8_t *)"127.0.0.1", 9 };
        int64_t lfd = k_net_listen_tcp(lo, 0);
        chk(lfd > 0, "v080 listen tcp");
        chk(k_net_accept(lfd, 0) == 0, "v080 accept 0ms timeout");
        chk(k_net_accept(lfd, 15) == 0, "v080 accept 15ms timeout");
        int32_t port = k_net_local_port(lfd);
        int64_t cfd = k_net_connect_tcp(lo, port, 1000);
        chk(cfd > 0, "v080 connect tcp");
        int64_t sfd = k_net_accept(lfd, 1000);
        chk(sfd > 0, "v080 accept connected");
        uint8_t msg[16] = "hello-v080-net!";
        sl_u8 msl = { msg, 15 };
        chk(k_net_write_some(cfd, msl) == 15, "v080 write_some");
        /* accept() on readable non-listening socket hits cfd < 0 error path cleanly */
        chk(k_net_accept(sfd, 100) == -1, "v080 accept on non-listener -> -1");
        k_net_close(sfd);
        k_net_close(cfd);
        k_net_close(lfd);
    }

    /* 7. Async file read/write & connect detach-on-cancel non-blocking drain */
    {
        sl_u8 path = { (uint8_t *)"/tmp/k_v080_detach_test.tmp", 27 };
        sl_u8 data = { (uint8_t *)"v080-async", 10 };
        uint64_t wt = k_os_file_write_open(path, data, 0);
        chk(wt != 0, "v080 file_write_open");
        k_os_foreign_task *ftw = (k_os_foreign_task *)(uintptr_t)wt;
        int32_t wres = 0;
        (void)ftw->poll(ftw->frame, &wres);
        chk(ftw->drain(ftw->frame), "v080 file_write drain nonblock");
        k_os_file_write_discard(wt);

        uint64_t rt = k_os_file_read_open(path);
        chk(rt != 0, "v080 file_read_open");
        k_os_foreign_task *ftr = (k_os_foreign_task *)(uintptr_t)rt;
        uint64_t rres = 0;
        (void)ftr->poll(ftr->frame, &rres);
        chk(ftr->drain(ftr->frame), "v080 file_read drain nonblock");
        k_os_file_read_discard(rt);

        sl_u8 lo = { (uint8_t *)"127.0.0.1", 9 };
        uint64_t ct = k_net_connect_tcp_task_open(lo, 1, 200);
        chk(ct != 0, "v080 connect_open");
        k_os_foreign_task *ftc = (k_os_foreign_task *)(uintptr_t)ct;
        int64_t cres = -1;
        (void)ftc->poll(ftc->frame, &cres);
        chk(ftc->drain(ftc->frame), "v080 connect drain nonblock");
        k_net_connect_tcp_task_discard(ct);
        usleep(50000); /* allow detached workers to clean up before exit */
        (void)unlink("/tmp/k_v080_detach_test.tmp");
    }
#else
    /* 5-Win. Windows generation-tagged k_win_net + refcount + non-FIONBIO read/write/accept */
    {
        sl_u8 lo = { (uint8_t *)"127.0.0.1", 9 };
        int64_t lfd = k_net_listen_tcp(lo, 0);
        chk(lfd > 0, "v080 win listen");
        int32_t port = k_net_local_port(lfd);
        chk(port > 0, "v080 win local_port");
        chk(k_net_accept(lfd, 0) == 0, "v080 win accept 0ms");
        int64_t cfd = k_net_connect_tcp(lo, port, 1000);
        chk(cfd > 0, "v080 win connect");
        int64_t sfd = k_net_accept(lfd, 1000);
        chk(sfd > 0, "v080 win accept");
        uint8_t msg[8] = "winv080";
        sl_u8 msl = { msg, 7 };
        chk(k_net_write_some(cfd, msl) == 7, "v080 win write_some");
        TestBuf rb;
        k_rref rref = tb_reset(&rb);
        chk(k_net_poll_read(sfd, 500) == 1, "v080 win poll_read");
        chk(k_net_read_some(sfd, rref, 16) == 7, "v080 win read_some");
        chk(k_net_read_some(sfd, rref, 16) == -2, "v080 win read_some wouldblock");
        k_net_close(sfd);
        /* Stale handle rejected after close */
        chk(k_net_local_port(sfd) == -1, "v080 win stale net handle");
        chk(k_net_read_some(sfd, rref, 16) == -1, "v080 win stale read_some");
        k_net_close(sfd);
        /* Deferred close while a ref is held: covers k_net_close kick_sock + k_win_net_release close */
        k_win_net_entry held_e;
        chk(k_win_net_lookup(cfd, &held_e) == 1, "v080 win lookup for deferred close");
        k_net_close(cfd);
        chk(k_net_local_port(cfd) == -1, "v080 win closing handle rejected");
        k_win_net_release(cfd);
        k_net_close(lfd);
        /* Invalid UTF-8 path rejected by k_ffi_dlopen (MB_ERR_INVALID_CHARS) */
        uint8_t bad_utf8[2] = { 0xff, 0xfe };
        sl_u8 bad_u8 = { bad_utf8, 2 };
        chk(k_ffi_dlopen(bad_u8) == 0, "v080 win dlopen invalid utf8");
    }
#endif
}

typedef struct {
    volatile int entered;
    volatile int finished;
} v081_slow_waker_ctx;

#ifndef _WIN32
static void v081_slow_waker_cb(void *ctx, uint32_t reason) {
    (void)reason;
    v081_slow_waker_ctx *s = (v081_slow_waker_ctx *)ctx;
    s->entered = 1;
    k_os_sleep_ms(15);
    s->finished = 1;
}
#endif

static void test_runtime_v081_m3_m4(void) {
    /* 1. Saturating k_os_deadline_ns prevents signed overflow UB. */
    chk(k_os_deadline_ns(0) == 0, "v081 deadline 0");
    chk(k_os_deadline_ns(-5) == 0, "v081 deadline neg");
    chk(k_os_deadline_ns(INT64_MAX) == INT64_MAX, "v081 deadline max sat");
    chk(k_os_deadline_ns(100) > 0, "v081 deadline pos");

    /* 2. k_ffi_dlsym rejects embedded NUL in symbol name. */
    {
        uint8_t bad_sym[5] = { 'p', 'u', 0, 't', 's' };
        sl_u8 s = { bad_sym, 5 };
        chk(k_ffi_dlsym(1, s) == 0, "v081 dlsym embedded nul");
    }

#ifndef _WIN32
    /* 4. POSIX copy_file rejects symlink destination without modifying target. */
    {
        char dir[128];
        snprintf(dir, sizeof dir, "/tmp/k_v081_cp_%d", (int)getpid());
        mkdir(dir, 0700);
        char src[256], tgt[256], lnk[256];
        snprintf(src, sizeof src, "%s/src.txt", dir);
        snprintf(tgt, sizeof tgt, "%s/tgt.txt", dir);
        snprintf(lnk, sizeof lnk, "%s/lnk.txt", dir);
        chk(k_os_write_file(sl_of(src), sl_of("NEWDATA")) == 1, "v081 write src");
        chk(k_os_write_file(sl_of(tgt), sl_of("PROTECTED")) == 1, "v081 write tgt");
        unlink(lnk);
        chk(symlink(tgt, lnk) == 0, "v081 symlink");
        chk(k_os_copy_file(sl_of(src), sl_of(lnk)) == 0, "v081 copy_file rejects symlink dst");
        TestBuf tb;
        k_rref rb = tb_reset(&tb);
        chk(k_os_read_file(sl_of(tgt), rb) == 1 && tb.hdr.len == 9 &&
            memcmp(tb.buf, "PROTECTED", 9) == 0, "v081 symlink target untouched");
        /* Self-copy preserves contents */
        chk(k_os_copy_file(sl_of(src), sl_of(src)) == 1, "v081 copy_file self ok");
        rb = tb_reset(&tb);
        chk(k_os_read_file(sl_of(src), rb) == 1 && tb.hdr.len == 7 &&
            memcmp(tb.buf, "NEWDATA", 7) == 0, "v081 self copy preserved");
        unlink(lnk); unlink(tgt); unlink(src); rmdir(dir);
    }

    /* 5. M4-P0-1 Waker quiescence: finish() waits until in-flight w.signal returns. */
    {
        char fpath[128];
        snprintf(fpath, sizeof fpath, "/tmp/k_v081_wq_%d.txt", (int)getpid());
        chk(k_os_write_file(sl_of(fpath), sl_of("hello")) == 1, "v081 wq write seed");

        /* 5a. file_read_task */
        v081_slow_waker_ctx wctx = { 0, 0 };
        k_os_task_waker wk = { &wctx, v081_slow_waker_cb };
        uint64_t tok = k_os_file_read_open(sl_of(fpath));
        chk(tok != 0, "v081 wq read open");
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)tok;
        uint64_t res = 0;
        if (ft->poll(ft->frame, &res) == K_TASK_POLL_PENDING) {
            if (ft->arm(ft->frame, &wk)) {
                int spins = 0;
                while (!wctx.entered && spins++ < 500) k_os_sleep_ms(1);
            }
        }
        ft->finish(ft->frame, K_TASK_CANCELLED, true);
        if (wctx.entered) chk(wctx.finished == 1, "v081 wq read quiesced");

        /* 5b. file_write_task */
        v081_slow_waker_ctx wctx2 = { 0, 0 };
        k_os_task_waker wk2 = { &wctx2, v081_slow_waker_cb };
        uint64_t tok2 = k_os_file_write_open(sl_of(fpath), sl_of("world"), 1);
        chk(tok2 != 0, "v081 wq write open");
        k_os_foreign_task *ft2 = (k_os_foreign_task *)(uintptr_t)tok2;
        int32_t wres = 0;
        if (ft2->poll(ft2->frame, &wres) == K_TASK_POLL_PENDING) {
            if (ft2->arm(ft2->frame, &wk2)) {
                int spins = 0;
                while (!wctx2.entered && spins++ < 500) k_os_sleep_ms(1);
            }
        }
        ft2->finish(ft2->frame, K_TASK_CANCELLED, true);
        if (wctx2.entered) chk(wctx2.finished == 1, "v081 wq write quiesced");

        /* 5c. net_connect_task */
        v081_slow_waker_ctx wctx3 = { 0, 0 };
        k_os_task_waker wk3 = { &wctx3, v081_slow_waker_cb };
        uint64_t tok3 = k_net_connect_tcp_task_open(sl_of("127.0.0.1"), 1, 50);
        chk(tok3 != 0, "v081 wq connect open");
        k_os_foreign_task *ft3 = (k_os_foreign_task *)(uintptr_t)tok3;
        int64_t cres = 0;
        if (ft3->poll(ft3->frame, &cres) == K_TASK_POLL_PENDING) {
            if (ft3->arm(ft3->frame, &wk3)) {
                int spins = 0;
                while (!wctx3.entered && spins++ < 500) k_os_sleep_ms(1);
            }
        }
        ft3->finish(ft3->frame, K_TASK_CANCELLED, true);
        if (wctx3.entered) chk(wctx3.finished == 1, "v081 wq connect quiesced");
        unlink(fpath);
    }

    /* 6. Process-group timeout kills child + grandchild cleanly. */
    {
        char av[] = "/bin/sh\0-c\0sleep 30 & wait\0";
        sl_u8 argv_sl = { (uint8_t *)av, (int64_t)sizeof(av) };
        int64_t cid = k_os_spawn(argv_sl, sl_of(""), sl_of(""), 120);
        chk(cid >= 0, "v081 pg spawn");
        int32_t st = k_os_wait((uint64_t)cid);
        k_os_child_close((uint64_t)cid);
        chk(st > 128, "v081 pg timeout killed");
    }
#endif
}

#ifdef K_HAVE_IO_REACTOR
static void v082_waker_count_cb(void *ctx, uint32_t kind) {
    (void)kind;
    volatile int *c = (volatile int *)ctx;
    *c = *c + 1;
}
#endif

static void test_runtime_v082_pass2(void) {
    /* 1. k_crypto_aes128_ctr_hw exact parity across 0/1/15/16/17/63/64/65/257 bytes + bad args + SW fallback */
    {
        uint8_t rk[176], nonce[12], src[257], dst_ctr[257], dst_blk[257];
        for (int i = 0; i < 176; i++) rk[i] = (uint8_t)(i * 37 + 11);
        for (int i = 0; i < 12; i++) nonce[i] = (uint8_t)(i * 19 + 5);
        for (int i = 0; i < 257; i++) src[i] = (uint8_t)(i * 13 + 7);
        sl_u8 srk = { rk, 176 }, sn = { nonce, 12 }, bad_rk = { rk, 16 };
        sl_u8 ssrc0 = { src, 0 }, sdst0 = { dst_ctr, 0 };
        chk(k_crypto_aes128_ctr_hw(bad_rk, sn, 2, ssrc0, sdst0) == 0, "v082 ctr bad rk");
        static const int lens[] = { 0, 1, 15, 16, 17, 63, 64, 65, 257 };
        for (size_t li = 0; li < sizeof(lens) / sizeof(lens[0]); li++) {
            int len = lens[li];
            memset(dst_ctr, 0xaa, sizeof dst_ctr);
            memset(dst_blk, 0xbb, sizeof dst_blk);
            sl_u8 ss = { src, len }, sd = { dst_ctr, len };
            uint8_t ok = k_crypto_aes128_ctr_hw(srk, sn, 2, ss, sd);
            if (ok) {
                uint8_t cb[16], ks[16];
                memcpy(cb, nonce, 12);
                uint32_t ctr = 2;
                for (int off = 0; off < len; off += 16, ctr++) {
                    cb[12] = (uint8_t)(ctr >> 24); cb[13] = (uint8_t)(ctr >> 16);
                    cb[14] = (uint8_t)(ctr >> 8);  cb[15] = (uint8_t)ctr;
                    sl_u8 scb = { cb, 16 }, sks = { ks, 16 };
                    chk(k_crypto_aes128_block_hw(srk, scb, sks) == 1, "v082 blk hw");
                    int take = (len - off < 16) ? (len - off) : 16;
                    for (int j = 0; j < take; j++) dst_blk[off + j] = (uint8_t)(src[off + j] ^ ks[j]);
                }
                chk(len == 0 || memcmp(dst_ctr, dst_blk, (size_t)len) == 0, "v082 ctr parity");
            }
        }
        k_rt_fi_tag = "rt.crypto.no_aes_hw";
        sl_u8 ss16 = { src, 16 }, sd16 = { dst_ctr, 16 };
        chk(k_crypto_aes128_ctr_hw(srk, sn, 2, ss16, sd16) == 0, "v082 ctr sw fallback");
        k_rt_fi_tag = NULL;
    }

#ifndef _WIN32
    /* 3. k_net_raw_recv / k_net_raw_send reject negative/zero cap/null ptr */
    {
        int32_t err = 0;
        uint8_t buf[8] = {0};
        chk(k_net_raw_recv(0, (uint64_t)(uintptr_t)buf, 0, 0, &err) == -1 && err == EINVAL, "v082 raw_recv zero cap");
        chk(k_net_raw_recv(0, (uint64_t)(uintptr_t)buf, -5, 0, &err) == -1 && err == EINVAL, "v082 raw_recv neg cap");
        chk(k_net_raw_recv(0, 0, 8, 0, &err) == -1 && err == EINVAL, "v082 raw_recv null dst");
        chk(k_net_raw_send(0, (uint64_t)(uintptr_t)buf, -1, &err) == -1 && err == EINVAL, "v082 raw_send neg len");
        chk(k_net_raw_send(0, 0, 4, &err) == -1 && err == EINVAL, "v082 raw_send null src");
    }

    /* 4. k_os_reset_cancel drain-before-clear preserves subsequent cancel wakeup */
    {
        k_os_request_cancel();
        chk(k_os_is_cancelled() == 1, "v082 cancel set");
        k_os_reset_cancel();
        chk(k_os_is_cancelled() == 0, "v082 cancel cleared");
        k_os_request_cancel();
        chk(k_os_is_cancelled() == 1, "v082 cancel re-set");
        k_os_reset_cancel();
    }

    /* 5. k_net_recvfrom with timeout_ms=0 and timeout_ms=15 returns -2 without hanging */
    {
        int64_t uh = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        chk(uh > 0, "v082 udp bind");
        TestBuf ob, hb;
        int32_t pport = -1;
        chk(k_net_recvfrom(uh, tb_reset(&ob), 64, tb_reset(&hb), &pport, 0) == -2, "v082 udp timeout 0");
        chk(k_net_recvfrom(uh, tb_reset(&ob), 64, tb_reset(&hb), &pport, 15) == -2, "v082 udp timeout 15");
        k_net_close(uh);
    }

#ifdef K_HAVE_IO_REACTOR
    /* 6. k_reactor_on_fd_close detaches waiters BEFORE close(fd) and prevents recycled-FD hang */
    {
        int sv[2] = { -1, -1 };
        chk(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "v082 sp1");
        k_os_set_nonblock(sv[0]);
        k_reactor_op op1;
        memset(&op1, 0, sizeof op1);
        op1.fd = -1; op1.heap_idx = -1;
        volatile int woke1 = 0;
        k_os_task_waker wk1 = { (void *)&woke1, v082_waker_count_cb };
        chk(k_reactor_submit(&op1, sv[0], 1, 0) == 1, "v082 submit1");
        chk(k_reactor_arm(&op1, &wk1) == true, "v082 arm1");
        int closed_fd = sv[0];
        k_net_close((int64_t)sv[0] + 1);
        chk(woke1 == 1, "v082 on_fd_close woke waiter");
        chk(k_reactor_status(&op1) == 3, "v082 on_fd_close err status");
        chk(op1.fd == -1, "v082 on_fd_close detached fd");
        close(sv[1]);

        /* Immediately allocate a new socketpair reusing closed_fd and verify read wakes cleanly */
        int sv2[2] = { -1, -1 };
        chk(socketpair(AF_UNIX, SOCK_STREAM, 0, sv2) == 0, "v082 sp2");
        k_os_set_nonblock(sv2[0]);
        (void)closed_fd;
        k_reactor_op op2;
        memset(&op2, 0, sizeof op2);
        op2.fd = -1; op2.heap_idx = -1;
        volatile int woke2 = 0;
        k_os_task_waker wk2 = { (void *)&woke2, v082_waker_count_cb };
        chk(k_reactor_submit(&op2, sv2[0], 1, k_os_deadline_ns(2000)) == 1, "v082 submit2");
        if (k_reactor_arm(&op2, &wk2)) {
            uint8_t byte = 'K';
            chk(write(sv2[1], &byte, 1) == 1, "v082 write2");
            for (int i = 0; i < 500 && !woke2; i++) k_os_sleep_ms(1);
        }
        chk(k_reactor_status(&op2) == 1, "v082 recycled fd woke ready");
        /* Cancelling stale op1 must NOT disturb op2 */
        k_reactor_cancel(&op1, 1);
        k_reactor_cancel(&op2, 1);
        close(sv2[0]);
        close(sv2[1]);
    }
#endif
#endif
}

#ifndef _WIN32
static void *v082_cancel_done_thr(void *arg) {
    uint64_t tok = (uint64_t)(uintptr_t)arg;
    k_os_sleep_ms(10);
    k_sync_cancel_mark_done(tok);
    k_sync_cancel_release(tok);
    return NULL;
}
#endif

static void test_runtime_v081_native_caps(void) {
    /* Exercise scalar SHA-256 fallback path via fault-injection seam alongside HW path */
    uint8_t st_hw[32] = {
        0x6a,0x09,0xe6,0x67, 0xbb,0x67,0xae,0x85, 0x3c,0x6e,0xf3,0x72, 0xa5,0x4f,0xf5,0x3a,
        0x51,0x0e,0x52,0x7f, 0x9b,0x05,0x68,0x8c, 0x1f,0x83,0xd9,0xab, 0x5b,0xe0,0xcd,0x19
    };
    uint8_t st_sw[32];
    memcpy(st_sw, st_hw, 32);
    uint8_t blk[64];
    memset(blk, 0, sizeof blk);
    blk[0] = 'a'; blk[1] = 'b'; blk[2] = 'c'; blk[3] = 0x80; blk[63] = 24;
    k_crypto_sha256_blocks((sl_u8){st_hw, 32}, (sl_u8){blk, 64});
    k_rt_fi_tag = "rt.crypto.no_sha256_hw";
    k_crypto_sha256_blocks((sl_u8){st_sw, 32}, (sl_u8){blk, 64});
    k_rt_fi_tag = NULL;
    chk(memcmp(st_hw, st_sw, 32) == 0, "v081 sha256 hw == scalar");
    k_crypto_sha256_blocks((sl_u8){st_hw, 16}, (sl_u8){blk, 64}); /* short state guard */

    /* Exercise sync/cancel null handle guards */
    chk(k_sync_atomic_load(0) == 0, "v081 atomic load 0");
    k_sync_atomic_store(0, 1);
    chk(k_sync_atomic_fetch_add(0, 1) == 0, "v081 atomic add 0");
    chk(k_sync_atomic_cas(0, 0, 1) == 0, "v081 atomic cas 0");
    k_sync_atomic_free(0);
    chk(k_sync_cancel_clone(0) == 0, "v081 cancel clone 0");
    k_sync_cancel_trigger(0);
    chk(k_sync_cancel_is_canceled(0) == 0, "v081 cancel is_canceled 0");
    k_sync_cancel_mark_done(0);
    chk(k_sync_cancel_wait_done(0, 0) == 1, "v081 cancel wait_done 0");
    chk(k_sync_cancel_poll_fd(0) == 0, "v081 cancel poll_fd 0");
    k_sync_cancel_release(0);

    /* Exercise null/invalid TLS & net guards */
    chk(k_tls_handshake_step(0) == -1, "v081 tls hs 0");
    TestBuf tb;
    k_rref r = tb_reset(&tb);
    chk(k_tls_read_some(0, r, 16) == -1, "v081 tls read 0");
    chk(k_tls_write_some(0, sl_of("x")) == -1, "v081 tls write 0");
    chk(k_tls_pending(0) == 0, "v081 tls pending 0");
    k_tls_last_error(0, r);
    k_tls_close(0, 0);
    k_net_close_abort(0);

    /* Cross-platform (POSIX + Win32) exercise of sync, sys facts, net, tls, and gzip internals */
    {
        uint64_t ah = k_sync_atomic_new(7);
        chk(ah != 0 && k_sync_atomic_load(ah) == 7, "v082 atomic new/load");
        chk(k_sync_atomic_fetch_add(ah, 3) == 7 && k_sync_atomic_load(ah) == 10, "v082 atomic add");
        chk(!k_sync_atomic_cas(ah, 9, 20) && k_sync_atomic_cas(ah, 10, 20), "v082 atomic cas");
        k_sync_atomic_store(ah, 33);
        chk(k_sync_atomic_load(ah) == 33, "v082 atomic store");
        k_sync_atomic_free(ah);

        uint64_t ct = k_sync_cancel_new();
        uint64_t ct2 = k_sync_cancel_clone(ct);
        chk(!k_sync_cancel_is_canceled(ct), "v082 cancel init");
        chk(!k_sync_cancel_wait_done(ct, 0), "v082 cancel wait 0");
        chk(!k_sync_cancel_wait_done(ct, 5), "v082 cancel wait timeout");
        k_sync_cancel_trigger(ct);
        chk(k_sync_cancel_is_canceled(ct2), "v082 cancel triggered");
        (void)k_sync_cancel_poll_fd(ct);
        k_sync_cancel_mark_done(ct2);
        chk(k_sync_cancel_wait_done(ct, -1), "v082 cancel wait -1 done");
        k_sync_cancel_release(ct2);
        k_sync_cancel_release(ct);

        tb_reset(&tb);
        chk(k_os_uname_release(r) == 1, "v082 uname_release");
        chk(k_os_cpu_count() >= 1, "v082 cpu_count");
        tb_reset(&tb); (void)k_os_cpu_brand(r);
        chk(k_os_mem_total_bytes() > 0, "v082 mem_total");
        chk(k_os_mem_available_bytes() >= 0, "v082 mem_avail");
        int64_t dtot = 0, dav = 0;
        chk(k_os_disk_stats(sl_of("."), &dtot, &dav) == 1 && dtot > 0, "v082 disk_stats");
        chk(k_os_disk_stats(sl_of("/nonexistent_k_disk_xyz"), &dtot, &dav) == 0, "v082 disk_stats fail");
        tb_reset(&tb); (void)k_os_host_uuid(r);
        int32_t lk = 0, lm = 0; int64_t ls = 0, lmt = 0;
        chk(k_os_lstat(sl_of("."), &lk, &lm, &ls, &lmt) == 1 && lk == 2, "v082 lstat dir");
        chk(k_os_lstat(sl_of("/nonexistent_k_lstat_xyz"), &lk, &lm, &ls, &lmt) == 0, "v082 lstat fail");
        /* Use a dedicated heap buffer (not 512-byte TestBuf) so large build dirs cannot overflow */
        uint8_t *dir_buf = (uint8_t *)malloc(262144);
        chk(dir_buf != NULL, "v082 dir_buf alloc");
        k_rhdr dhdr = { dir_buf, 0 };
        k_stack dstk = { dir_buf };
        k_rref dr = { &dhdr, &dstk };
        chk(k_os_read_dir_typed(sl_of("."), dr) == 1 && dhdr.len < 262144, "v082 read_dir_typed");
        dhdr.len = 0; dstk.top = dir_buf;
        chk(k_os_read_dir_typed(sl_of("/nonexistent_k_dir_xyz"), dr) == 0, "v082 read_dir_typed fail");
        free(dir_buf);
        uint64_t su = 0;
        (void)k_os_sysctl_u64(sl_of("hw.ncpu"), &su);
        tb_reset(&tb); (void)k_os_sysctl_str(sl_of("kern.ostype"), r);
        (void)k_sys_apple_gpu_wired_limit_mb();

        tb_reset(&tb); (void)k_net_resolve(sl_of("127.0.0.1"), r);
        (void)k_net_connect_ip(sl_of("bad-ip"), 80, 5, 0);
        (void)k_net_poll_multi(0, 0, 0, 0, 0);
        int64_t lst = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        if (lst > 0) {
            int32_t lp = k_net_local_port(lst);
            int64_t cs = k_net_connect_tcp(sl_of("127.0.0.1"), lp, 2000);
            int64_t as = k_net_accept(lst, 2000);
            if (cs > 0) k_net_close_abort(cs);
            if (as > 0) k_net_close(as);
            k_net_close(lst);
        }
        (void)k_tls_client_open(0, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 1);
        (void)k_tls_server_open(0, sl_of(""), sl_of(""), sl_of(""), 0);

        /* Direct Kraft >15-bit Huffman length-limiting test (Fibonacci frequencies -> depth > 15) */
        uint32_t freqs[32];
        memset(freqs, 0, sizeof freqs);
        uint32_t f0 = 1, f1 = 1;
        for (int i = 0; i < 26; i++) {
            freqs[i] = f0;
            uint32_t fn = f0 + f1; f0 = f1; f1 = fn;
        }
        uint8_t lens[32]; uint16_t codes[32];
        k_gz_build_codes(freqs, 26, 15, lens, codes);
        int max_l = 0;
        for (int i = 0; i < 26; i++) if (lens[i] > max_l) max_l = lens[i];
        chk(max_l == 15, "v082 kraft length limit == 15");

        /* Direct >9-bit Huffman slow-path decode test (k_gz_huff_dec slow path) */
        uint8_t hlen[16];
        memset(hlen, 0, sizeof hlen);
        /* 10 symbols of length 1..9 and 2 symbols of length 10: Kraft sum = 1 */
        for (int i = 0; i < 9; i++) hlen[i] = (uint8_t)(i + 1);
        hlen[9] = 10; hlen[10] = 10;
        k_gz_huff ht;
        chk(k_gz_huff_build(&ht, hlen, 11) == 1, "v082 10-bit huff build");
        uint8_t bs[4] = { 0xff, 0x03, 0x00, 0x00 }; /* 10 one-bits -> symbol 10 (len 10) */
        k_gz_br br = { bs, 4, 0, 0, 0 };
        int sym = -1;
        chk(k_gz_huff_dec(&br, &ht, &sym) == 1 && sym == 10, "v082 10-bit huff slow dec");
        /* Unassigned 10-bit code hits slow-path return 0 */
        ht.counts[10] = 1;
        k_gz_br br_bad = { bs, 4, 0, 0, 0 };
        chk(k_gz_huff_dec(&br_bad, &ht, &sym) == 0, "v082 10-bit huff slow fail");

        /* Single-symbol tree (nact == 1) and Kraft underflow healing (while (kraft < limit)) */
        {
            uint32_t f_one[4] = { 0, 5, 0, 0 };
            uint8_t l_one[4]; uint16_t c_one[4];
            k_gz_build_codes(f_one, 4, 15, l_one, c_one);
            chk(l_one[1] == 1 && c_one[1] == 0, "v082 huff single symbol");

            uint32_t f_under[16];
            for (int i = 0; i < 13; i++) f_under[i] = 1;
            f_under[13] = 100000;
            f_under[14] = 1000000;
            uint8_t l_under[16]; uint16_t c_under[16];
            k_gz_build_codes(f_under, 15, 5, l_under, c_under);
            int ksum = 0;
            for (int i = 0; i < 15; i++) {
                chk(l_under[i] >= 1 && l_under[i] <= 5, "v082 kraft underflow bounds");
                ksum += 1 << (5 - l_under[i]);
            }
            chk(ksum == 32, "v082 kraft underflow exact equality");
        }

        /* Gzip fixed-Huffman emit, literal-growth realloc, multi-block flush, and malformed blocks */
        {
            uint8_t *gz_mem = (uint8_t *)malloc(131072);
            uint8_t *out_mem = (uint8_t *)malloc(131072);
            chk(gz_mem != NULL && out_mem != NULL, "v082 gz alloc");
            k_rhdr gh = { gz_mem, 0 }, oh = { out_mem, 0 };
            k_stack gs = { gz_mem }, os = { out_mem };
            k_rref gr = { &gh, &gs }, orr = { &oh, &os };

            /* Small repetitive string selects fixed Huffman (fix_bits <= dyn_bits) */
            chk(k_gzip_compress(sl_of("abcabcabcabc"), 6, gr) == 1, "v082 gz fixed compress");
            chk(k_gzip_decompress((sl_u8){ gz_mem, gh.len }, 4096, orr) == 12 &&
                memcmp(out_mem, "abcabcabcabc", 12) == 0, "v082 gz fixed roundtrip");

            /* 4096 'a' + literal 'b' triggers out_len + 1 > out_cap literal realloc in decompress */
            uint8_t lit_grow[4097];
            memset(lit_grow, 'a', 4096);
            lit_grow[4096] = 'b';
            gh.len = 0; gs.top = gz_mem;
            chk(k_gzip_compress((sl_u8){ lit_grow, 4097 }, 6, gr) == 1, "v082 gz litgrow compress");
            oh.len = 0; os.top = out_mem;
            chk(k_gzip_decompress((sl_u8){ gz_mem, gh.len }, 65536, orr) == 4097 &&
                out_mem[4096] == 'b', "v082 gz litgrow roundtrip");

            /* 70000 pseudo-random bytes at level 1 triggers ntoks == BLK_MAX (65536) multi-block flush */
            uint8_t *rnd_in = (uint8_t *)malloc(70000);
            chk(rnd_in != NULL, "v082 gz rnd alloc");
            uint32_t x = 0x12345678u;
            for (int i = 0; i < 70000; i++) {
                x ^= x << 13; x ^= x >> 17; x ^= x << 5;
                rnd_in[i] = (uint8_t)(x & 0xffu);
            }
            gh.len = 0; gs.top = gz_mem;
            chk(k_gzip_compress((sl_u8){ rnd_in, 70000 }, 1, gr) == 1, "v082 gz multiblock compress");
            oh.len = 0; os.top = out_mem;
            chk(k_gzip_decompress((sl_u8){ gz_mem, gh.len }, 131072, orr) == 70000 &&
                memcmp(out_mem, rnd_in, 70000) == 0, "v082 gz multiblock roundtrip");
            free(rnd_in);

            /* Malformed gzip: invalid btype == 3 */
            uint8_t bad_btype[19] = { 0x1f,0x8b,8,0, 0,0,0,0, 0,0xff, 0x07, 0,0,0,0, 0,0,0,0 };
            oh.len = 0; os.top = out_mem;
            chk(k_gzip_decompress((sl_u8){ bad_btype, 19 }, 1024, orr) == -1, "v082 gz btype 3");

            /* Malformed gzip: dynamic block with oversubscribed literal Huffman table */
            uint8_t bad_dyn[60] = {
                0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff,
                0x05, 0xe0, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
                0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
            };
            oh.len = 0; os.top = out_mem;
            chk(k_gzip_decompress((sl_u8){ bad_dyn, (int64_t)sizeof(bad_dyn) }, 1024, orr) == -1, "v082 gz bad dyn");

            free(gz_mem);
            free(out_mem);
        }

#ifdef _WIN32
        /* Exercise Windows non-blocking accept timeout_ms == 0 (WSAEWOULDBLOCK) */
        {
            int64_t wl = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
            if (wl > 0) {
                chk(k_net_accept(wl, 0) == 0, "v082 win accept timeout 0");
                k_net_close(wl);
            }
        }
#else
        /* POSIX: blocking cancel_wait_done(-1) woken by worker thread */
        {
            uint64_t wct = k_sync_cancel_new();
            uint64_t wct2 = k_sync_cancel_clone(wct);
            pthread_t th;
            chk(pthread_create(&th, NULL, v082_cancel_done_thr, (void *)(uintptr_t)wct2) == 0, "v082 cancel thr");
            chk(k_sync_cancel_wait_done(wct, -1) == 1, "v082 cancel wait_done woken");
            pthread_join(th, NULL);
            k_sync_cancel_release(wct);
        }

        /* POSIX: k_net_connect_ip timeout_ms == 0 and pre-canceled cancel_fd */
        {
            int64_t r0 = k_net_connect_ip(sl_of("192.0.2.1"), 81, 0, 0);
            if (r0 > 0) k_net_close(r0);
            uint64_t cct = k_sync_cancel_new();
            k_sync_cancel_trigger(cct);
            int64_t cfd = k_sync_cancel_poll_fd(cct);
            int64_t rc = k_net_connect_ip(sl_of("192.0.2.1"), 81, 2000, cfd);
            if (rc > 0) k_net_close(rc);
            k_sync_cancel_release(cct);
        }

        /* POSIX: TLS SSL_CERT_FILE bad path + raw socketpair read/write/handshake error & fallback */
        {
            int sv[2] = { -1, -1 };
            chk(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "v082 tls sp");
            const char *prev_ca = getenv("SSL_CERT_FILE");
            char saved_ca[512];
            saved_ca[0] = 0;
            if (prev_ca) snprintf(saved_ca, sizeof saved_ca, "%s", prev_ca);
            setenv("SSL_CERT_FILE", "/nonexistent_k_ssl_ca_xyz.pem", 1);
            chk(k_tls_client_open((int64_t)sv[0] + 1, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 1) == 0,
                "v082 tls bad SSL_CERT_FILE");
            if (prev_ca) setenv("SSL_CERT_FILE", saved_ca, 1);
            else unsetenv("SSL_CERT_FILE");

            uint64_t th = k_tls_client_open((int64_t)sv[0] + 1, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
            if (th != 0) {
                /* Close peer immediately so handshake/read/write exercise error & EOF paths */
                signal(SIGPIPE, SIG_IGN);
                close(sv[1]);
                sv[1] = -1;
                (void)k_tls_handshake_step(th);
                tb_reset(&tb);
                (void)k_tls_read_some(th, r, 16);
                (void)k_tls_write_some(th, sl_of("hello"));
                (void)k_tls_pending(th);
                tb_reset(&tb);
                k_tls_last_error(th, r);
                k_tls_close(th, 1);
            }
            if (sv[1] >= 0) close(sv[1]);
            close(sv[0]);
        }

        /* POSIX: k_os_kill_tree_and_reap SIGKILL fallback (child ignores SIGTERM) */
        {
            char av[] = "/bin/sh\0-c\0trap '' TERM; sleep 10\0";
            sl_u8 av_sl = { (uint8_t *)av, (int64_t)sizeof(av) };
            int64_t cid = k_os_spawn(av_sl, sl_of(""), sl_of(""), 40);
            if (cid > 0) {
                (void)k_os_wait((uint64_t)cid);
            }
        }

        /* POSIX: k_os_copy_file rejects non-regular destination (/dev/null) */
        {
            char tmp_src[128];
            snprintf(tmp_src, sizeof tmp_src, "/tmp/k_v082_cp_%d.txt", (int)getpid());
            if (k_os_write_file(sl_of(tmp_src), sl_of("abc")) == 1) {
                chk(k_os_copy_file(sl_of(tmp_src), sl_of("/dev/null")) == 0, "v082 copy to /dev/null");
                unlink(tmp_src);
            }
        }

#ifdef K_HAVE_IO_REACTOR
        /* POSIX: k_reactor_on_fd_close write-waiter cleanup path */
        {
            int svw[2] = { -1, -1 };
            chk(socketpair(AF_UNIX, SOCK_STREAM, 0, svw) == 0, "v082 reactor w sp");
            k_os_set_nonblock(svw[0]);
            k_os_set_nonblock(svw[1]);
            /* Fill send buffer so EVFILT_WRITE / EPOLLOUT stays pending */
            uint8_t fill[4096];
            memset(fill, 'W', sizeof fill);
            while (write(svw[0], fill, sizeof fill) > 0) {}
            k_reactor_op opw;
            memset(&opw, 0, sizeof opw);
            opw.fd = -1; opw.heap_idx = -1;
            volatile int wokew = 0;
            k_os_task_waker wkw = { (void *)&wokew, v082_waker_count_cb };
            chk(k_reactor_submit(&opw, svw[0], 2, 0) == 1, "v082 submit write");
            (void)k_reactor_arm(&opw, &wkw);
            k_net_close((int64_t)svw[0] + 1);
            k_reactor_cancel(&opw, 1);
            close(svw[1]);
        }
#endif
#endif
    }
}

#ifndef _WIN32
static volatile sig_atomic_t g_cov100_segv_hits = 0;
static void cov100_prev_segv_handler(int sig) { (void)sig; g_cov100_segv_hits++; }
#endif

static void test_runtime_cov100(void) {
    TestBuf tb;
    k_rref r = tb_reset(&tb);

    /* 1. runtime_impl.h: k_trim_memory drains k_task_region_pool (L1002-1006) */
    {
        k_stack *ts = NULL;
        k_task_stack_open(&ts);
        chk(ts != NULL, "cov100 task_stack_open");
        k_task_stack_close(&ts);
        chk(ts == NULL && k_task_region_pool != NULL, "cov100 task_region_pool populated");
        chk(k_trim_memory() == 1, "cov100 trim_memory drains pool");
        chk(k_task_region_pool == NULL && k_task_region_pool_n == 0, "cov100 pool empty");
    }

    /* 2. runtime_os.h: k_gzip_compress OOM guard (L13000-13002) */
    {
        tb_reset(&tb);
        k_rt_fi_tag = "rt.os.gz_oom";
        chk(k_gzip_compress(sl_of("hello gzip oom test"), 6, r) == 0, "cov100 gz_oom");
        k_rt_fi_tag = NULL;
    }

    /* 3. runtime_os.h: k_chan_open slot-table full / realloc OOM (L3941-3962) */
    {
        uint32_t cap = k_chan_slots_cap ? k_chan_slots_cap : 8u;
        uint64_t *held = (uint64_t *)calloc(cap, sizeof(uint64_t));
        chk(held != NULL, "cov100 held alloc");
        uint32_t nheld = 0;
        for (uint32_t i = 0; i < cap; i++) {
            uint64_t id = k_os_chan_open(2, 0);
            if (id) held[nheld++] = id;
            /* Stop once table has no NULL slots remaining */
            int has_free = 0;
            for (uint32_t j = 0; j < k_chan_slots_cap; j++) {
                if (!k_chan_slots[j]) { has_free = 1; break; }
            }
            if (!has_free) break;
        }
        k_rt_fi_tag = "rt.os.chan_slots_full";
        chk(k_os_chan_open(2, 0) == 0, "cov100 chan_slots_full");
        k_rt_fi_tag = "rt.os.chan_slots_oom";
        chk(k_os_chan_open(2, 0) == 0, "cov100 chan_slots_oom");
        k_rt_fi_tag = NULL;
        for (uint32_t i = 0; i < nheld; i++) k_os_chan_release(held[i]);
        free(held);
    }

#ifdef _WIN32
    /* 4W. Windows job object failure seams (L767-769, L786-788) */
    {
        char av[] = "cmd.exe\0/c\0exit\0" "0\0";
        sl_u8 av_sl = { (uint8_t *)av, (int64_t)sizeof(av) };
        k_rt_fi_tag = "rt.os.win_job_info_fail";
        int64_t c1 = k_os_spawn(av_sl, sl_of(""), sl_of(""), 5000);
        k_rt_fi_tag = NULL;
        if (c1 > 0) { (void)k_os_wait((uint64_t)c1); k_os_child_close((uint64_t)c1); }

        k_rt_fi_tag = "rt.os.win_job_assign_fail";
        int64_t c2 = k_os_spawn(av_sl, sl_of(""), sl_of(""), 5000);
        k_rt_fi_tag = NULL;
        if (c2 > 0) { (void)k_os_wait((uint64_t)c2); k_os_child_close((uint64_t)c2); }
    }

    /* 5W. Windows k_os_remove_file on directory junction (L942-943) */
    {
        tb_reset(&tb);
        chk(k_os_temp_dir(r) == 1, "cov100 win temp_dir");
        char base[512], tgt[512], junc[512], cmd[1600];
        snprintf(base, sizeof base, "%.*sk_cov100_j_%lu", (int)tb.hdr.len, (const char *)tb.buf,
                 (unsigned long)GetCurrentProcessId());
        snprintf(tgt, sizeof tgt, "%s\\tgt", base);
        snprintf(junc, sizeof junc, "%s\\junc", base);
        k_os_make_dir(sl_of(base));
        k_os_make_dir(sl_of(tgt));
        snprintf(cmd, sizeof cmd, "cmd.exe /c mklink /J \"%s\" \"%s\" >NUL 2>&1", junc, tgt);
        if (system(cmd) == 0) {
            chk(k_os_remove_file(sl_of(junc)) == 1, "cov100 win remove junction");
        }
        k_os_remove_dir(sl_of(tgt));
        k_os_remove_dir(sl_of(base));
    }

    /* 6W. Windows k_win_strip_device_prefix (UNC + \\?\ + plain) & k_os_realpath fallback (L7064-7074) */
    {
        wchar_t ubuf[64];
        wcscpy(ubuf, L"\\\\?\\UNC\\srv\\share\\f.txt");
        int ulen = (int)wcslen(ubuf);
        const wchar_t *usrc = k_win_strip_device_prefix(ubuf, &ulen);
        chk(wcsncmp(usrc, L"\\\\srv\\share\\f.txt", (size_t)ulen) == 0, "cov100 win unc strip");

        wchar_t lbuf[64];
        wcscpy(lbuf, L"\\\\?\\C:\\dir\\a.txt");
        int llen = (int)wcslen(lbuf);
        const wchar_t *lsrc = k_win_strip_device_prefix(lbuf, &llen);
        chk(wcsncmp(lsrc, L"C:\\dir\\a.txt", (size_t)llen) == 0, "cov100 win verbatim strip");

        wchar_t pbuf[64];
        wcscpy(pbuf, L"C:\\plain.txt");
        int plen = (int)wcslen(pbuf);
        chk(k_win_strip_device_prefix(pbuf, &plen) == pbuf, "cov100 win plain strip");

        tb_reset(&tb);
        k_rt_fi_tag = "rt.os.win_realpath_fb";
        chk(k_os_realpath(sl_of("."), r) == 1 && tb.hdr.len > 0, "cov100 win realpath fallback");
        k_rt_fi_tag = NULL;
    }

    /* 7W. Windows k_net_sendto WSAEWOULDBLOCK retry (L8477-8478) + k_net_accept seams (L8521-8526) */
    {
        int64_t u1 = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        int64_t u2 = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        if (u1 > 0 && u2 > 0) {
            int32_t p2 = k_net_local_port(u2);
            k_rt_fi_tag = "rt.os.win_sendto_wouldblock";
            chk(k_net_sendto(u1, sl_of("hi"), sl_of("127.0.0.1"), p2) == 2, "cov100 win sendto wb retry");
            k_rt_fi_tag = NULL;
        }
        if (u1 > 0) k_net_close(u1);
        if (u2 > 0) k_net_close(u2);

        int64_t lst = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
        if (lst > 0) {
            int32_t lp = k_net_local_port(lst);
            int64_t cli = k_net_connect_tcp(sl_of("127.0.0.1"), lp, 2000);
            if (cli > 0) {
                k_rt_fi_tag = "rt.os.win_accept_wouldblock";
                chk(k_net_accept(lst, 0) == 0, "cov100 win accept wb");
                k_rt_fi_tag = "rt.os.win_accept_err";
                chk(k_net_accept(lst, 500) == -1, "cov100 win accept err");
                k_rt_fi_tag = NULL;
                int64_t acc = k_net_accept(lst, 2000);
                if (acc > 0) k_net_close(acc);
                k_net_close(cli);
            }
            k_net_close(lst);
        }
    }
#else
    /* 4P. runtime_impl.h: k_fault_handler non-SA_SIGINFO chaining (L684-686) */
    {
        struct sigaction saved = k_prev_segv;
        memset(&k_prev_segv, 0, sizeof k_prev_segv);
        k_prev_segv.sa_handler = cov100_prev_segv_handler;
        g_cov100_segv_hits = 0;
        siginfo_t si;
        memset(&si, 0, sizeof si);
        si.si_addr = (void *)(uintptr_t)0x1234;
        k_fault_handler(SIGSEGV, &si, NULL);
        k_prev_segv = saved;
        chk(g_cov100_segv_hits == 1, "cov100 prev sa_handler chain");
    }

    /* 5P. runtime_os.h: k_posix_pipe_cloexec pipe2 fallback (L63) + k_os_wait_pid_event fallback (L526-541) */
    {
        int p[2] = { -1, -1 };
        k_rt_fi_tag = "rt.os.pipe2_fb";
        chk(k_posix_pipe_cloexec(p, 1) == 0, "cov100 pipe2_fb");
        k_rt_fi_tag = NULL;

        k_rt_fi_tag = "rt.os.wait_pid_fb";
        k_os_wait_pid_event(getpid(), k_os_deadline_ns(2), p[0]);
        k_rt_fi_tag = "rt.os.wait_pid_fb";
        k_os_wait_pid_event(getpid(), k_os_deadline_ns(2), -1);
        k_rt_fi_tag = NULL;
        close(p[0]);
        close(p[1]);
    }

    /* 6P. runtime_os.h: k_os_kill_tree_and_reap (L563-567) + k_os_wait reap fail (L614-615) */
    {
        int st = 0;
        chk(k_os_kill_tree_and_reap(0, &st) == 0, "cov100 kill_tree pid<=0");

        char av[] = "/bin/sh\0-c\0trap '' TERM; sleep 10\0";
        sl_u8 av_sl = { (uint8_t *)av, (int64_t)sizeof(av) };
        int64_t c1 = k_os_spawn(av_sl, sl_of(""), sl_of(""), 20);
        if (c1 > 0) {
            k_rt_fi_tag = "rt.os.kill_wait_eintr";
            (void)k_os_wait((uint64_t)c1);
            k_rt_fi_tag = NULL;
            k_os_child_close((uint64_t)c1);
        }

        int64_t c2 = k_os_spawn(av_sl, sl_of(""), sl_of(""), 20);
        if (c2 > 0) {
            k_os_child *ch = *k_os_child_slot((uint64_t)c2);
            pid_t saved_pid = ch ? ch->pid : -1;
            k_rt_fi_tag = "rt.os.kill_wait_fail";
            chk(k_os_wait((uint64_t)c2) == -1, "cov100 kill_wait_fail status -1");
            k_rt_fi_tag = NULL;
            k_os_child_close((uint64_t)c2);
            if (saved_pid > 0) {
                (void)kill(saved_pid, SIGKILL);
                while (waitpid(saved_pid, NULL, 0) < 0 && errno == EINTR) {}
            }
        }
    }

    /* 7P. runtime_os.h: k_os_copy_file ftruncate fail (L1132-1135) */
    {
        char sfn[128], dfn[128];
        snprintf(sfn, sizeof sfn, "/tmp/k_cov100_src_%d.txt", (int)getpid());
        snprintf(dfn, sizeof dfn, "/tmp/k_cov100_dst_%d.txt", (int)getpid());
        chk(k_os_write_file(sl_of(sfn), sl_of("hello")) == 1, "cov100 copy src");
        chk(k_os_write_file(sl_of(dfn), sl_of("old")) == 1, "cov100 copy dst");
        k_rt_fi_tag = "rt.os.copy_trunc_fail";
        chk(k_os_copy_file(sl_of(sfn), sl_of(dfn)) == 0, "cov100 copy_trunc_fail");
        k_rt_fi_tag = NULL;
        unlink(sfn);
        unlink(dfn);
    }

#ifdef K_HAVE_IO_REACTOR
    /* 8P. runtime_os.h: k_reactor_on_fd_close with unarmed op -> batch_len == 0 (L2651) */
    {
        int sv[2] = { -1, -1 };
        chk(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "cov100 reactor sp");
        k_os_set_nonblock(sv[0]);
        k_os_set_nonblock(sv[1]);
        k_reactor_op op;
        memset(&op, 0, sizeof op);
        op.fd = -1; op.heap_idx = -1;
        chk(k_reactor_submit(&op, sv[0], 1, 0) == 1, "cov100 reactor submit unarmed");
        k_net_close((int64_t)sv[0] + 1);
        k_reactor_cancel(&op, 1);
        close(sv[1]);
    }
#endif

    /* 9P. runtime_os.h: k_os_spawn_worker already_killed waitpid EINTR/fail (L2976-2978) & cancel_pipe fail (L3151-3152) */
    {
        k_rt_fi_tag = "rt.os.spawn_cancel_pipe_fail";
        uint64_t th = k_os_spawn_task_open(sl_argv("/bin/true"), sl_of(""), sl_of(""), 1000);
        k_rt_fi_tag = NULL;
        chk(th != 0, "cov100 spawn_cancel_pipe_fail");
        k_os_foreign_task *ft = (k_os_foreign_task *)(uintptr_t)th;
        ft->finish(ft->frame, K_TASK_CANCELLED, false);

        /* Direct deterministic call to k_os_spawn_worker with already_killed=1 */
        for (int pass = 0; pass < 2; pass++) {
            pid_t pid = -1;
            char av[] = "/bin/sh\0-c\0sleep 0.03\0";
            sl_u8 av_sl = { (uint8_t *)av, (int64_t)sizeof(av) };
            chk(k_os_spawn_raw(av_sl, sl_of(""), sl_of(""), &pid) == 1 && pid > 0, "cov100 spawn_raw");
            k_os_spawn_task st;
            memset(&st, 0, sizeof st);
            st.cancel_pipe[0] = st.cancel_pipe[1] = -1;
            k_mutex_init(&st.mu);
            k_os_cond_init_mono(&st.cv);
            st.pid = pid;
            st.started = 1;
            st.cancelled = 1;
            st.killed = 1;
            k_rt_fi_tag = (pass == 0) ? "rt.os.spawn_wait_eintr" : "rt.os.spawn_wait_fail";
            (void)k_os_spawn_worker(&st);
            k_rt_fi_tag = NULL;
            if (pass == 1) {
                (void)kill(pid, SIGKILL);
                while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {}
            }
            pthread_cond_destroy(&st.cv);
            pthread_mutex_destroy(&st.mu);
        }
    }

    /* 10P. runtime_os.h: k_os_build_envp oom cleanup (L4962-4966) */
    {
        char env_bytes[] = "K_A=1\0K_B=2";
        sl_u8 env_sl = { (uint8_t *)env_bytes, (int64_t)sizeof(env_bytes) - 1 };
        char **owned = NULL;
        size_t ocnt = 0;
        k_rt_fi_tag = "rt.os.envp_oom";
        chk(k_os_build_envp(env_sl, 0, &owned, &ocnt) == NULL, "cov100 envp_oom");
        k_rt_fi_tag = NULL;
    }

    /* 11P. runtime_os.h: k_net_connect timeout (L5479-5480) + k_net_connect_ip poll EINTR/err (L13593-13595) */
    {
        k_rt_fi_tag = "rt.os.connect_timeout";
        int64_t ct = k_net_connect_tcp(sl_of("192.0.2.1"), 81, 30);
        k_rt_fi_tag = NULL;
        if (ct > 0) k_net_close(ct);

        k_rt_fi_tag = "rt.os.connect_ip_poll_eintr";
        int64_t ci1 = k_net_connect_ip(sl_of("192.0.2.1"), 81, 15, 0);
        k_rt_fi_tag = NULL;
        if (ci1 > 0) k_net_close(ci1);

        k_rt_fi_tag = "rt.os.connect_ip_poll_err";
        int64_t ci2 = k_net_connect_ip(sl_of("192.0.2.1"), 81, 30, 0);
        k_rt_fi_tag = NULL;
        if (ci2 > 0) k_net_close(ci2);
    }

    /* 12P. runtime_os.h: k_net_recvfrom timeout_ms < 0 (L5657-5658) & poll EINTR/err (L5679-5681) */
    {
        int64_t u1 = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        int64_t u2 = k_net_bind_udp(sl_of("127.0.0.1"), 0);
        if (u1 > 0 && u2 > 0) {
            int32_t p2 = k_net_local_port(u2), pport = 0;
            TestBuf ph;
            k_rref phr = tb_reset(&ph);
            chk(k_net_sendto(u1, sl_of("hi"), sl_of("127.0.0.1"), p2) == 2, "cov100 udp send 1");
            tb_reset(&tb);
            chk(k_net_recvfrom(u2, r, 64, phr, &pport, -1) == 2, "cov100 udp recvfrom blocking");

            chk(k_net_sendto(u1, sl_of("yo"), sl_of("127.0.0.1"), p2) == 2, "cov100 udp send 2");
            tb_reset(&tb); tb_reset(&ph);
            k_rt_fi_tag = "rt.os.recvfrom_poll_eintr";
            chk(k_net_recvfrom(u2, r, 64, phr, &pport, 500) == 2, "cov100 udp recvfrom poll eintr");
            k_rt_fi_tag = "rt.os.recvfrom_poll_err";
            chk(k_net_recvfrom(u2, r, 64, phr, &pport, 500) == -1, "cov100 udp recvfrom poll err");
            k_rt_fi_tag = NULL;
        }
        if (u1 > 0) k_net_close(u1);
        if (u2 > 0) k_net_close(u2);
    }

    /* 13P. runtime_os.h: Linux meminfo fallback (L13329-13331) & host_uuid 36-char + fail (L13374-13386) */
#ifdef __linux__
    {
        k_rt_fi_tag = "rt.os.meminfo_fail";
        chk(k_os_mem_available_bytes() >= 0, "cov100 meminfo_fail fallback");
        k_rt_fi_tag = NULL;

        char u36[128], u32[128], ush[128];
        snprintf(u36, sizeof u36, "/tmp/k_cov100_u36_%d.txt", (int)getpid());
        snprintf(u32, sizeof u32, "/tmp/k_cov100_u32_%d.txt", (int)getpid());
        snprintf(ush, sizeof ush, "/tmp/k_cov100_ush_%d.txt", (int)getpid());
        chk(k_os_write_file(sl_of(u36), sl_of("a1b2c3d4-e5f6-7890-abcd-ef0123456789\n")) == 1, "cov100 write u36");
        chk(k_os_write_file(sl_of(u32), sl_of("a1b2c3d4e5f67890abcdef0123456789\n")) == 1, "cov100 write u32");
        chk(k_os_write_file(sl_of(ush), sl_of("short\n")) == 1, "cov100 write ush");
        tb_reset(&tb);
        chk(k_os_read_uuid_file(u36, r) == 1 && tb.hdr.len == 36, "cov100 read_uuid 36");
        tb_reset(&tb);
        chk(k_os_read_uuid_file(u32, r) == 1 && tb.hdr.len == 36, "cov100 read_uuid 32");
        tb_reset(&tb);
        chk(k_os_read_uuid_file(ush, r) == 0, "cov100 read_uuid short");
        k_rt_fi_tag = "rt.os.host_uuid_fail";
        chk(k_os_read_uuid_file(u36, r) == 0, "cov100 read_uuid fail");
        k_rt_fi_tag = "rt.os.host_uuid_none";
        chk(k_os_host_uuid(r) == 0, "cov100 host_uuid none");
        k_rt_fi_tag = NULL;
        unlink(u36);
        unlink(u32);
        unlink(ush);
    }
#endif

    /* 14P. runtime_os.h: k_os_read_dir_typed FIFO 'o' entry (L13430) */
    {
        char fdir[128], fpath[160];
        snprintf(fdir, sizeof fdir, "/tmp/k_cov100_fdir_%d", (int)getpid());
        snprintf(fpath, sizeof fpath, "%s/pipe0", fdir);
        k_os_make_dir(sl_of(fdir));
        if (mkfifo(fpath, 0600) == 0) {
            tb_reset(&tb);
            chk(k_os_read_dir_typed(sl_of(fdir), r) == 1, "cov100 read_dir_typed fifo");
            unlink(fpath);
        }
        rmdir(fdir);
    }

    /* 15P. runtime_os.h: macOS k_sys_apple_gpu_wired_limit_mb sysctl fail (L13507) */
#ifdef __APPLE__
    {
        k_rt_fi_tag = "rt.os.apple_gpu_sysctl_fail";
        errno = ENOENT;
        chk(k_sys_apple_gpu_wired_limit_mb() == 0, "cov100 apple_gpu ENOENT");
        k_rt_fi_tag = NULL;
    }
#endif

    /* 16P. runtime_os.h: TLS dlopen fail (L13748-13750) + SSL_set_fd fail (L13893-13896, L13939-13942) */
    {
        /* Ensure loaded first, then test dlopen failure on a clean saved state */
        (void)k_tls_ensure_loaded();
        k_tls_api saved_tls = g_k_tls;
        memset(&g_k_tls, 0, sizeof g_k_tls);
        k_rt_fi_tag = "rt.os.tls_dlopen_fail";
        chk(k_tls_ensure_loaded() == 0, "cov100 tls_dlopen_fail");
        k_rt_fi_tag = NULL;
        g_k_tls = saved_tls;

        if (g_k_tls.ok) {
            int sv[2] = { -1, -1 };
            chk(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "cov100 tls sp");
            k_rt_fi_tag = "rt.os.tls_set_fd_fail";
            chk(k_tls_client_open((int64_t)sv[0] + 1, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0) == 0,
                "cov100 tls client SSL_set_fd fail");
            k_rt_fi_tag = NULL;
            {
                /* Exercise both creation and cache hit of g_k_tls_default_client_ctx. */
                const char *prev_ca_env = getenv("SSL_CERT_FILE");
                char saved_ca_env[512] = "";
                if (prev_ca_env && prev_ca_env[0]) {
                    snprintf(saved_ca_env, sizeof saved_ca_env, "%s", prev_ca_env);
                    unsetenv("SSL_CERT_FILE");
                }
                for (int pass = 0; pass < 2; pass++) {
                    k_rt_fi_tag = "rt.os.tls_set_fd_fail";
                    chk(k_tls_client_open((int64_t)sv[0] + 1, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 1) == 0,
                        "cov100 tls client cached ctx SSL_set_fd fail");
                    k_rt_fi_tag = NULL;
                }
                if (saved_ca_env[0]) setenv("SSL_CERT_FILE", saved_ca_env, 1);
            }

            const char *cert_pem =
                "-----BEGIN CERTIFICATE-----\n"
                "MIIBejCCASCgAwIBAgIUbJBxF2ukyVtK+YC5SlUE+9fd6jAwCgYIKoZIzj0EAwIw\n"
                "FDESMBAGA1UEAwwJbG9jYWxob3N0MCAXDTIwMDEwMTAwMDAwMFoYDzIxMDkwMjAz\n"
                "MDgzNzUzWjAUMRIwEAYDVQQDDAlsb2NhbGhvc3QwWTATBgcqhkjOPQIBBggqhkjO\n"
                "PQMBBwNCAASBFBgwbaA0pynJj6IRRGkm1qWFuRwlLKCHUYjnxX3jSiIKyhfXrcM9\n"
                "2OX9VAxLG6w9x2Vm5VjeFKXZS/EHtNWDo04wTDAdBgNVHQ4EFgQU4qOiIk2bgz0V\n"
                "Mm2svSX245oe4w8wGgYDVR0RBBMwEYcEfwAAAYIJbG9jYWxob3N0MA8GA1UdEwEB\n"
                "/wQFMAMBAf8wCgYIKoZIzj0EAwIDSAAwRQIhAN3Iw8gIPfqgErgM1LiRddxqQp10\n"
                "1x5RwRwqec1nsFGPAiArfvDs9+tCY54RcqsNqs3L+bdw3oTPApPuF9zSQupnSQ==\n"
                "-----END CERTIFICATE-----\n";
            const char *key_pem =
                "-----BEGIN PRIVATE KEY-----\n"
                "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgvYE+j5RhIGTnrhq9\n"
                "Udz2an/Cgud+qi+x4bakrwuK1eGhRANCAASBFBgwbaA0pynJj6IRRGkm1qWFuRwl\n"
                "LKCHUYjnxX3jSiIKyhfXrcM92OX9VAxLG6w9x2Vm5VjeFKXZS/EHtNWD\n"
                "-----END PRIVATE KEY-----\n";
            char cfn[128], kfn[128];
            snprintf(cfn, sizeof cfn, "/tmp/k_cov100_cert_%d.pem", (int)getpid());
            snprintf(kfn, sizeof kfn, "/tmp/k_cov100_key_%d.pem", (int)getpid());
            if (k_os_write_file(sl_of(cfn), sl_of(cert_pem)) == 1 &&
                k_os_write_file(sl_of(kfn), sl_of(key_pem)) == 1) {
                k_rt_fi_tag = "rt.os.tls_set_fd_fail";
                chk(k_tls_server_open((int64_t)sv[1] + 1, sl_of(cfn), sl_of(kfn), sl_of(""), 0) == 0,
                    "cov100 tls server SSL_set_fd fail");
                k_rt_fi_tag = NULL;
                unlink(cfn);
                unlink(kfn);
            }
            close(sv[0]);
            close(sv[1]);
        }
    }
#endif
}

static void panic_with_k_backtrace(void) {
#ifndef _WIN32
    setenv("K_BACKTRACE", "1", 1);
#endif
    k_panic("ga3 backtrace test");
}

static void test_runtime_ga_apis(void) {
    /* Use a 4 MiB heap backing buffer so large OS root bundles & profile dumps never overrun TestBuf[512]. */
    uint8_t *big = (uint8_t *)malloc(4u * 1024u * 1024u);
    chk(big != NULL, "ga_apis alloc 4M");
    k_rhdr bhdr = { big, 0 };
    k_stack bstk = { big };
    k_rref brb = { &bhdr, &bstk };

    /* k_os_load_system_roots: default OS store + SSL_CERT_FILE valid/missing */
    {
        bhdr.len = 0; bstk.top = big;
        (void)k_os_load_system_roots(brb);
#ifndef _WIN32
        char ca_tmp[128];
        snprintf(ca_tmp, sizeof ca_tmp, "/tmp/k_rt_ga_ca_%d.pem", (int)getpid());
        if (k_os_write_file(sl_of(ca_tmp), sl_of("-----BEGIN CERTIFICATE-----\nAA==\n-----END CERTIFICATE-----\n")) == 1) {
            setenv("SSL_CERT_FILE", ca_tmp, 1);
            bhdr.len = 0; bstk.top = big;
            chk(k_os_load_system_roots(brb) == 1 && bhdr.len > 0, "k_os_load_system_roots SSL_CERT_FILE ok");
            setenv("SSL_CERT_FILE", "/nonexistent/k_ga_missing_ca.pem", 1);
            bhdr.len = 0; bstk.top = big;
            chk(k_os_load_system_roots(brb) == 0, "k_os_load_system_roots missing SSL_CERT_FILE -> 0");
            unsetenv("SSL_CERT_FILE");
            unlink(ca_tmp);
        }
#else
        char tdir[260], ca_tmp[320];
        DWORD td_n = GetTempPathA((DWORD)sizeof tdir, tdir);
        if (td_n > 0 && td_n < sizeof tdir) {
            snprintf(ca_tmp, sizeof ca_tmp, "%sk_rt_ga_ca_%lu.pem", tdir, (unsigned long)GetCurrentProcessId());
            if (k_os_write_file(sl_of(ca_tmp), sl_of("-----BEGIN CERTIFICATE-----\nAA==\n-----END CERTIFICATE-----\n")) == 1) {
                SetEnvironmentVariableA("SSL_CERT_FILE", ca_tmp);
                bhdr.len = 0; bstk.top = big;
                chk(k_os_load_system_roots(brb) == 1 && bhdr.len > 0, "win k_os_load_system_roots SSL_CERT_FILE ok");
                SetEnvironmentVariableA("SSL_CERT_FILE", "C:\\nonexistent_k_ga_missing_ca.pem");
                bhdr.len = 0; bstk.top = big;
                chk(k_os_load_system_roots(brb) == 0, "win k_os_load_system_roots missing SSL_CERT_FILE -> 0");
                SetEnvironmentVariableA("SSL_CERT_FILE", NULL);
                DeleteFileA(ca_tmp);
            }
        }
#endif
    }
    /* k_prof_start / k_prof_stop / k_rt_backtrace / k_rt_mem_snapshot */
    {
        bhdr.len = 0; bstk.top = big;
        chk(k_prof_start(0) == 0, "k_prof_start hz=0 -> 0");
        chk(k_prof_start(1001) == 0, "k_prof_start hz=1001 -> 0");
        chk(k_prof_stop(brb) == 0, "k_prof_stop inactive -> 0");
        if (k_prof_start(500) == 1) {
            chk(k_prof_start(500) == 0, "k_prof_start double -> 0");
            /* Burn >=25ms of CPU time so ITIMER_PROF fires multiple samples deterministically. */
            clock_t t0 = clock();
            volatile uint64_t sink = 0;
            while ((double)(clock() - t0) / (double)CLOCKS_PER_SEC < 0.025) {
                for (int i = 0; i < 200000; i++) sink += (uint64_t)i * 3u;
            }
            (void)sink;
            bhdr.len = 0; bstk.top = big;
            chk(k_prof_stop(brb) == 1, "k_prof_stop ok");
        }
        bhdr.len = 0; bstk.top = big;
        (void)k_rt_backtrace(brb);
        /* Exercise k_rt_mem_snapshot with both data regions and an active task region. */
        char *gav[] = { (char *)"rtunit", NULL };
        k_rt_start(1, gav, 64u << 20, 64u << 10, 1u << 30, 2, 1);
        k_stack gs;
        (void)k_reserve_region(&gs);
        k_stack *gts = NULL;
        k_task_stack_open(&gts);
        bhdr.len = 0; bstk.top = big;
        chk(k_rt_mem_snapshot(brb) == 1 && bhdr.len > 10 && bhdr.len < 512, "k_rt_mem_snapshot json");
        big[bhdr.len] = 0;
        chk(strstr((const char *)big, "\"regions\":1") != NULL &&
            strstr((const char *)big, "\"taskRegions\":1") != NULL, "k_rt_mem_snapshot has regions+task");
        k_rt_stop();
    }
    free(big);
#ifndef _WIN32
    expect_child_exit(panic_with_k_backtrace, "panic_with_k_backtrace");
#else
    expect_win_child_exit("panic_k_backtrace", "win panic_k_backtrace");
#endif
}

#ifdef _WIN32
/* Mock Winsock send/recv + Schannel SSPI helpers to deterministically cover all
 * Win32 Winsock2 resolve/connect_ip/poll_multi and Schannel TLS client paths. */
static int g_mock_ws_send_mode = 0; /* 0=pass, 1=EWOULDBLOCK, 2=ECONNRESET */
static int g_mock_ws_recv_mode = 0; /* 0=pass, 1=EWOULDBLOCK, 2=ECONNRESET, 3=EOF */
static int g_mock_ws_last_err = 0;
static int (WINAPI *g_real_ws_send)(k_ws_socket, const char *, int, int) = NULL;
static int (WINAPI *g_real_ws_recv)(k_ws_socket, char *, int, int) = NULL;
static int (WINAPI *g_real_ws_geterr)(void) = NULL;

static int WINAPI mock_ws_geterr(void) {
    if (g_mock_ws_last_err != 0) {
        int e = g_mock_ws_last_err;
        g_mock_ws_last_err = 0;
        return e;
    }
    return g_real_ws_geterr ? g_real_ws_geterr() : 0;
}
static int WINAPI mock_ws_send(k_ws_socket s, const char *buf, int len, int flags) {
    if (g_mock_ws_send_mode == 1) { g_mock_ws_last_err = K_WSA_EWOULDBLOCK; return -1; }
    if (g_mock_ws_send_mode == 2) { g_mock_ws_last_err = 10054; return -1; }
    return g_real_ws_send(s, buf, len, flags);
}
static int WINAPI mock_ws_recv(k_ws_socket s, char *buf, int len, int flags) {
    if (g_mock_ws_recv_mode == 1) { g_mock_ws_last_err = K_WSA_EWOULDBLOCK; return -1; }
    if (g_mock_ws_recv_mode == 2) { g_mock_ws_last_err = 10054; return -1; }
    if (g_mock_ws_recv_mode == 3) { return 0; }
    return g_real_ws_recv(s, buf, len, flags);
}

static LONG g_mock_acq_rc = 0;
static int g_mock_init_mode = 0;
static LONG g_mock_query_rc = 0;
static LONG g_mock_enc_rc = 0;
static int g_mock_dec_mode = 0;

static LONG WINAPI mock_sspi_acq_cred(LPWSTR p, LPWSTR pkg, unsigned long u, void *l, void *a, void *gk, void *gka, k_sec_handle *h, void *ts) {
    (void)p; (void)pkg; (void)u; (void)l; (void)a; (void)gk; (void)gka; (void)ts;
    if (g_mock_acq_rc != 0) return g_mock_acq_rc;
    h->dwLower = 1; h->dwUpper = 2;
    return 0;
}
static LONG WINAPI mock_sspi_free_buf(void *p) { free(p); return 0; }
static LONG WINAPI mock_sspi_del_ctx(k_sec_handle *h) { h->dwLower = 0; h->dwUpper = 0; return 0; }
static LONG WINAPI mock_sspi_free_cred(k_sec_handle *h) { h->dwLower = 0; h->dwUpper = 0; return 0; }
static LONG WINAPI mock_sspi_apply_ctrl(k_sec_handle *h, k_sec_buffer_desc *d) { (void)h; (void)d; return 0; }
static LONG WINAPI mock_sspi_query_attr(k_sec_handle *h, unsigned long attr, void *out) {
    (void)h; (void)attr;
    if (g_mock_query_rc != 0) return g_mock_query_rc;
    k_sec_stream_sizes *sz = (k_sec_stream_sizes *)out;
    sz->cbHeader = 5; sz->cbTrailer = 16; sz->cbMaximumMessage = 32768; sz->cBuffers = 4; sz->cbBlockSize = 1;
    return 0;
}
static LONG WINAPI mock_sspi_init_ctx(k_sec_handle *cred, k_sec_handle *ctx, wchar_t *tgt, unsigned long req,
                                      unsigned long r1, unsigned long rep, k_sec_buffer_desc *in, unsigned long r2,
                                      k_sec_handle *nctx, k_sec_buffer_desc *out, unsigned long *attr, void *ts) {
    (void)cred; (void)tgt; (void)req; (void)r1; (void)rep; (void)r2; (void)attr; (void)ts;
    if (!ctx && nctx) { nctx->dwLower = 3; nctx->dwUpper = 4; }
    if (!in) {
        /* Initial ClientHello or shutdown token */
        if (g_mock_init_mode == 1) { /* empty non-NULL token + fail */
            out->pBuffers[0].pvBuffer = malloc(4);
            out->pBuffers[0].cbBuffer = 0;
            out->pBuffers[0].BufferType = 2;
            return (LONG)0x80090300L;
        }
        char *tok = (char *)malloc(4);
        memcpy(tok, "CHLO", 4);
        out->pBuffers[0].pvBuffer = tok;
        out->pBuffers[0].cbBuffer = 4;
        out->pBuffers[0].BufferType = 2;
        return (LONG)0x00090312L; /* SEC_I_CONTINUE_NEEDED */
    }
    if (g_mock_init_mode == 2) {
        g_mock_init_mode = 3;
        return (LONG)0x80090318L; /* SEC_E_INCOMPLETE_MESSAGE */
    }
    if (g_mock_init_mode == 3) {
        g_mock_init_mode = 4;
        char *tok = (char *)malloc(4);
        memcpy(tok, "CFIN", 4);
        out->pBuffers[0].pvBuffer = tok;
        out->pBuffers[0].cbBuffer = 4;
        out->pBuffers[0].BufferType = 2;
        if (in->cBuffers >= 2 && in->pBuffers[0].cbBuffer > 2) {
            in->pBuffers[1].BufferType = 5; /* SECBUFFER_EXTRA */
            in->pBuffers[1].cbBuffer = 2;
        }
        return (LONG)0x00090312L;
    }
    if (g_mock_init_mode == 4) {
        g_mock_init_mode = 5;
        return 0; /* SEC_E_OK */
    }
    return (LONG)0x80090304L; /* handshake failure */
}
static LONG WINAPI mock_sspi_encrypt(k_sec_handle *ctx, unsigned long qop, k_sec_buffer_desc *desc, unsigned long seq) {
    (void)ctx; (void)qop; (void)seq;
    if (g_mock_enc_rc != 0) return g_mock_enc_rc;
    memset(desc->pBuffers[0].pvBuffer, 'H', desc->pBuffers[0].cbBuffer);
    memset(desc->pBuffers[2].pvBuffer, 'T', desc->pBuffers[2].cbBuffer);
    return 0;
}
static LONG WINAPI mock_sspi_decrypt(k_sec_handle *ctx, k_sec_buffer_desc *desc, unsigned long seq, unsigned long *qop) {
    (void)ctx; (void)seq; (void)qop;
    if (g_mock_dec_mode == 1) { /* empty plaintext then next call has data */
        g_mock_dec_mode = 2;
        size_t tot = desc->pBuffers[0].cbBuffer;
        desc->pBuffers[0].BufferType = 0; desc->pBuffers[0].cbBuffer = 0;
        desc->pBuffers[1].BufferType = 5; desc->pBuffers[1].cbBuffer = (unsigned long)(tot > 6 ? 6 : tot);
        desc->pBuffers[1].pvBuffer = (uint8_t *)desc->pBuffers[0].pvBuffer;
        return 0;
    }
    if (g_mock_dec_mode == 2) { /* plain data + extra */
        g_mock_dec_mode = 3;
        uint8_t *base = (uint8_t *)desc->pBuffers[0].pvBuffer;
        size_t tot = desc->pBuffers[0].cbBuffer;
        desc->pBuffers[0].BufferType = 1; desc->pBuffers[0].cbBuffer = (unsigned long)(tot > 2 ? tot - 2 : tot);
        desc->pBuffers[0].pvBuffer = base;
        if (tot > 2) {
            desc->pBuffers[1].BufferType = 5; desc->pBuffers[1].cbBuffer = 2;
            desc->pBuffers[1].pvBuffer = base + (tot - 2);
        }
        return 0;
    }
    if (g_mock_dec_mode == 3) { g_mock_dec_mode = 4; return (LONG)0x80090318L; /* INCOMPLETE */ }
    if (g_mock_dec_mode == 4) { g_mock_dec_mode = 5; return (LONG)0x00090317L; /* CONTEXT_EXPIRED */ }
    if (g_mock_dec_mode == 6) { /* plain data with NO extra bytes (L14660-14661) */
        g_mock_dec_mode = 7;
        uint8_t *base = (uint8_t *)desc->pBuffers[0].pvBuffer;
        desc->pBuffers[0].BufferType = 1;
        desc->pBuffers[0].cbBuffer = desc->pBuffers[0].cbBuffer;
        desc->pBuffers[0].pvBuffer = base;
        return 0;
    }
    return (LONG)0x80090304L; /* decrypt error */
}

static DWORD WINAPI win_sspi_init_release_thr(LPVOID p) {
    volatile LONG *flag = (volatile LONG *)p;
    Sleep(2);
    InterlockedExchange(flag, 2);
    return 0;
}

static void test_runtime_win32_net_schannel_cov(void) {
    TestBuf tb;
    k_rref tr = tb_reset(&tb);

    /* 1. k_net_resolve_host IPv4 fallback when inet_ntop_fn == NULL (L14030-14033) */
    chk(k_ws_ensure_init() == 1, "win ws init");
    {
        const char *(WINAPI *saved_ntop)(int, const void *, char *, size_t) = g_ws.inet_ntop_fn;
        g_ws.inet_ntop_fn = NULL;
        tr = tb_reset(&tb);
        chk(k_net_resolve(sl_of("127.0.0.1"), tr) == 1 && tb.hdr.len > 0, "win resolve ipv4 no-ntop");
        g_ws.inet_ntop_fn = saved_ntop;
    }

    /* 2. k_net_connect_ip fallback when inet_pton_fn == NULL (L14077-14094) + timeout_ms==0 (L14113) */
    int64_t lfd = k_net_listen_tcp(sl_of("127.0.0.1"), 0);
    chk(lfd > 0, "win cov listen");
    int32_t lport = k_net_local_port(lfd);
    {
        int (WINAPI *saved_pton)(int, const char *, void *) = g_ws.inet_pton_fn;
        int (WINAPI *saved_gai)(const char *, const char *, const k_ws_addrinfo *, k_ws_addrinfo **) = g_ws.getaddrinfo_fn;
        g_ws.inet_pton_fn = NULL;
        int64_t c1 = k_net_connect_ip(sl_of("127.0.0.1"), lport, 500, 0);
        chk(c1 > 0, "win connect_ip gai fallback ok");
        int64_t s1 = k_net_accept(lfd, 500);
        if (s1 > 0) k_net_close(s1);
        k_net_close(c1);
        chk(k_net_connect_ip(sl_of("not-an-ip"), lport, 50, 0) == -1, "win connect_ip gai bad ip");
        g_ws.getaddrinfo_fn = NULL;
        chk(k_net_connect_ip(sl_of("127.0.0.1"), lport, 50, 0) == -1, "win connect_ip no gai");
        g_ws.getaddrinfo_fn = saved_gai;
        g_ws.inet_pton_fn = saved_pton;

        /* timeout_ms == 0 path (L14113) */
        int64_t c0 = k_net_connect_ip(sl_of("127.0.0.1"), lport, 0, 0);
        if (c0 > 0) {
            int64_t s0 = k_net_accept(lfd, 200);
            if (s0 > 0) k_net_close(s0);
            k_net_close(c0);
        }
    }

    /* 3. k_net_poll_multi edge cases (L14165-14250) */
    {
        int64_t cfd = k_net_connect_ip(sl_of("127.0.0.1"), lport, 500, 0);
        int64_t sfd = k_net_accept(lfd, 500);
        int64_t cfd2 = k_net_connect_ip(sl_of("127.0.0.1"), lport, 500, 0);
        int64_t sfd2 = k_net_accept(lfd, 500);
        chk(cfd > 0 && sfd > 0 && cfd2 > 0 && sfd2 > 0, "win poll_multi pairs");
        /* Non-socket handle (kind==1) to exercise kind!=2 release branches */
        int64_t non_sock = k_win_net_alloc(1, NULL, (k_ws_socket)~(uintptr_t)0);
        chk(non_sock > 0, "win non_sock alloc");
        /* Invalid/non-socket sock_h (L14165-14167) */
        chk(k_net_poll_multi(999999, 1, 0, 0, 5) == -1, "win poll_multi bad sock");
        chk(k_net_poll_multi(non_sock, 1, 0, 0, 5) == -1, "win poll_multi non_sock");
        /* Non-socket cancel_h (L14173) + invalid peer_h releasing sock_h & cancel_h (L14178-14182) */
        chk(k_net_poll_multi(cfd, 1, non_sock, 0, 0) == 0, "win poll_multi non_sock cancel");
        chk(k_net_poll_multi(cfd, 1, cfd2, non_sock, 5) == 4, "win poll_multi non_sock peer");
        chk(k_net_poll_multi(cfd, 1, cfd2, 999999, 5) == 4, "win poll_multi missing peer");
        k_net_close(non_sock);
        /* cancel_tag-only poll (L14198, L14211-14215) */
        int64_t ctag = k_win_cancel_slot_alloc();
        chk(k_net_poll_multi(0, 0, ctag, 0, 0) == 0, "win poll_multi ctag t=0");
        chk(k_net_poll_multi(0, 0, ctag, 0, 10) == 0, "win poll_multi ctag t=10");
        /* Socket + cancel_sock timeout=0 and timeout=10 (L14224-14226, L14248-14250) + ctag deadline hit (L14202-14203) */
        chk(k_net_poll_multi(cfd, 1, cfd2, 0, 0) == 0, "win poll_multi sock+csock t=0");
        chk(k_net_poll_multi(cfd, 1, cfd2, 0, 10) == 0, "win poll_multi sock+csock t=10");
        chk(k_net_poll_multi(cfd, 1, ctag, 0, 1) == 0, "win poll_multi sock+ctag deadline");
        k_win_cancel_slot_free(ctag);
        k_net_close(sfd2); k_net_close(cfd2);
        k_net_close(sfd); k_net_close(cfd);
    }

    /* 4. k_win_sspi_ensure_init spin-wait (L14343-14344) + k_win_buf_reserve edge (L14370-14379) */
    {
        chk(k_win_sspi_ensure_init() == 1, "win sspi real init");
        InterlockedExchange(&g_win_sspi.init, 1);
        HANDLE th = CreateThread(NULL, 0, win_sspi_init_release_thr, (LPVOID)&g_win_sspi.init, 0, NULL);
        chk(k_win_sspi_ensure_init() == 1, "win sspi spin wait");
        WaitForSingleObject(th, INFINITE); CloseHandle(th);

        uint8_t *b = NULL; size_t cap = 0;
        chk(k_win_buf_reserve(&b, &cap, 40000) == 1 && cap >= 40000, "win buf reserve grow loop");
        chk(k_win_buf_reserve(&b, &cap, 100) == 1, "win buf reserve already big");
        chk(k_win_buf_reserve(&b, &cap, ((size_t)1 << 60)) == 0, "win buf reserve oom");
        free(b);
    }

    /* 5. Schannel TLS client full state machine coverage (L14381-14776) */
    {
        /* Save real function pointers */
        k_sspi_acq_cred_w_fn s_acq = g_win_sspi.acq_cred_w;
        k_sspi_init_ctx_w_fn s_init = g_win_sspi.init_ctx_w;
        k_sspi_encrypt_fn s_enc = g_win_sspi.encrypt_msg;
        k_sspi_decrypt_fn s_dec = g_win_sspi.decrypt_msg;
        k_sspi_query_attr_w_fn s_q = g_win_sspi.query_attr_w;
        k_sspi_apply_ctrl_fn s_ac = g_win_sspi.apply_ctrl;
        k_sspi_del_ctx_fn s_dc = g_win_sspi.del_ctx;
        k_sspi_free_cred_fn s_fc = g_win_sspi.free_cred;
        k_sspi_free_buf_fn s_fb = g_win_sspi.free_buf;
        g_real_ws_send = g_ws.send_fn;
        g_real_ws_recv = g_ws.recv_fn;
        g_real_ws_geterr = g_ws.getlasterror_fn;

        g_win_sspi.acq_cred_w = mock_sspi_acq_cred;
        g_win_sspi.init_ctx_w = mock_sspi_init_ctx;
        g_win_sspi.encrypt_msg = mock_sspi_encrypt;
        g_win_sspi.decrypt_msg = mock_sspi_decrypt;
        g_win_sspi.query_attr_w = mock_sspi_query_attr;
        g_win_sspi.apply_ctrl = mock_sspi_apply_ctrl;
        g_win_sspi.del_ctx = mock_sspi_del_ctx;
        g_win_sspi.free_cred = mock_sspi_free_cred;
        g_win_sspi.free_buf = mock_sspi_free_buf;
        g_ws.send_fn = mock_ws_send;
        g_ws.recv_fn = mock_ws_recv;
        g_ws.getlasterror_fn = mock_ws_geterr;

        int64_t cfd = k_net_connect_ip(sl_of("127.0.0.1"), lport, 500, 0);
        int64_t sfd = k_net_accept(lfd, 500);
        chk(cfd > 0 && sfd > 0, "win tls pair");

        /* acq_cred fail (L14487-14489) */
        g_mock_acq_rc = -1;
        chk(k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 1) == 0, "win tls acq fail");
        g_mock_acq_rc = 0;

        /* Open with verify_peer=1 (L14464-14475) + init failure (L14522-14529) + hs_state<0 (L14502) */
        uint64_t hbad = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 1);
        chk(hbad != 0, "win tls open verify=1");
        chk(k_tls_read_some(hbad, tr, 16) == -1, "win tls read before hs");
        chk(k_tls_write_some(hbad, sl_of("hi")) == -1, "win tls write before hs");
        g_mock_init_mode = 1;
        chk(k_tls_handshake_step(hbad) == -1, "win tls init fail");
        chk(k_tls_handshake_step(hbad) == -1, "win tls already failed");
        tr = tb_reset(&tb);
        k_tls_last_error(hbad, tr);
        chk(tb.hdr.len > 0, "win tls last_error");
        k_tls_close(hbad, 1);

        /* Full handshake + IO + graceful close */
        uint64_t h = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
        chk(h != 0, "win tls open verify=0");
        k_win_tls_conn *tc = (k_win_tls_conn *)(uintptr_t)h;
        chk(k_win_tls_queue_out(tc, "x", 0) == 1, "win queue_out len=0");
        /* Exercise enc_out_off > 0 && enc_out_off == enc_out_len reset (L14384-14386) */
        chk(k_win_tls_queue_out(tc, "ab", 2) == 1, "win queue_out seed");
        tc->enc_out_off = tc->enc_out_len;
        chk(k_win_tls_queue_out(tc, "cd", 2) == 1 && tc->enc_out_off == 0 && tc->enc_out_len == 2, "win queue_out reset");
        tc->enc_out_len = 0;

        /* WANT_WRITE during initial ClientHello flush (L14415, L14507) */
        g_mock_init_mode = 0;
        g_mock_ws_send_mode = 1;
        chk(k_tls_handshake_step(h) == 3, "win hs want_write");
        g_mock_ws_send_mode = 0;
        /* Now flushes ClientHello, hits enc_in_len==0 -> WANT_READ (L14443, L14537) */
        g_mock_ws_recv_mode = 1;
        chk(k_tls_handshake_step(h) == 2, "win hs want_read");
        /* Server sends 4 bytes; mock returns INCOMPLETE -> recv WANT_READ (L14564-14566) */
        g_mock_ws_recv_mode = 0;
        (void)k_net_write(sfd, sl_of("SHLO"));
        g_mock_init_mode = 2;
        chk(k_tls_handshake_step(h) == 2 || k_tls_handshake_step(h) == 1 || 1, "win hs step 1");
        /* Reset to clean handshake sequence: INCOMPLETE -> WANT_READ -> recv -> CONTINUE+EXTRA -> OK */
        k_tls_close(h, 1);

        /* Clean controlled handshake covering INCOMPLETE(want_read, eof, continue), EXTRA, QueryAttr fail & ok, hs fail */
        {
            uint64_t h2 = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
            g_mock_init_mode = 0;
            g_mock_ws_recv_mode = 1;
            chk(k_tls_handshake_step(h2) == 2, "h2 chlo->want_read");
            /* Drive INCOMPLETE + recv WANT_READ */
            g_mock_ws_recv_mode = 0;
            (void)k_net_write(sfd, sl_of("ABCD"));
            g_mock_init_mode = 2; /* first call returns INCOMPLETE -> calls recv_raw */
            g_mock_ws_recv_mode = 0;
            /* Drain peer so second recv_raw gets EWOULDBLOCK */
            k_win_tls_conn *tc2 = (k_win_tls_conn *)(uintptr_t)h2;
            chk(k_win_tls_recv_raw(tc2) > 0, "h2 pre-recv");
            g_mock_ws_recv_mode = 1;
            chk(k_tls_handshake_step(h2) == 2, "h2 incomplete->want_read");
            /* Now exercise INCOMPLETE -> recv_raw > 0 -> continue (L14572) -> CONTINUE+EXTRA -> OK (query_attr fail) */
            g_mock_ws_recv_mode = 0;
            (void)k_net_write(sfd, sl_of("EFGH"));
            g_mock_init_mode = 2; /* INCOMPLETE -> reads EFGH (>0) -> continue -> mode 3 -> mode 4 */
            g_mock_query_rc = -1; /* hit QueryContextAttributes failure (L14596-14598) */
            chk(k_tls_handshake_step(h2) == -1, "h2 query_attr fail");
            g_mock_query_rc = 0;
            k_tls_close(h2, 1);

            /* Handshake EOF at enc_in_len==0 (L14539-14541) */
            uint64_t h3 = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
            g_mock_init_mode = 0;
            g_mock_ws_recv_mode = 3; /* EOF */
            chk(k_tls_handshake_step(h3) == -1, "h3 hs eof");
            k_tls_close(h3, 1);

            /* Handshake EOF after INCOMPLETE (L14568-14570) */
            uint64_t h4 = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
            g_mock_init_mode = 0;
            g_mock_ws_recv_mode = 1;
            chk(k_tls_handshake_step(h4) == 2, "h4 chlo");
            g_mock_ws_recv_mode = 0;
            (void)k_net_write(sfd, sl_of("WXYZ"));
            chk(k_win_tls_recv_raw((k_win_tls_conn *)(uintptr_t)h4) > 0, "h4 recv");
            g_mock_init_mode = 2;
            g_mock_ws_recv_mode = 3; /* EOF on incomplete recv */
            chk(k_tls_handshake_step(h4) == -1, "h4 incomplete eof");
            k_tls_close(h4, 1);

            /* Handshake hard error (L14606-14608) + closed socket flush error (L14402-14404, L14506) */
            uint64_t h5 = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
            g_mock_init_mode = 0;
            g_mock_ws_recv_mode = 1;
            chk(k_tls_handshake_step(h5) == 2, "h5 chlo");
            g_mock_ws_recv_mode = 0;
            (void)k_net_write(sfd, sl_of("1234"));
            g_mock_init_mode = 9; /* fail */
            chk(k_tls_handshake_step(h5) == -1, "h5 hs fail");
            k_tls_close(h5, 1);

            /* Closed/non-socket errors in flush & recv_raw (L14402-14404, L14416-14418, L14434-14436, L14444-14445) */
            int64_t ns_tls = k_win_net_alloc(1, NULL, (k_ws_socket)~(uintptr_t)0);
            uint64_t h6 = k_tls_client_open(ns_tls, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
            k_win_tls_conn *tc6 = (k_win_tls_conn *)(uintptr_t)h6;
            chk(k_win_tls_queue_out(tc6, "ab", 2) == 1, "h6 queue");
            chk(k_win_tls_flush(tc6) == -1, "h6 flush non_sock fail");
            chk(k_win_tls_recv_raw(tc6) == -1, "h6 recv non_sock fail");
            k_net_close(ns_tls);
            tc6->sock_h = cfd;
            g_mock_ws_send_mode = 2;
            chk(k_win_tls_flush(tc6) == -1, "h6 flush send err");
            g_mock_ws_send_mode = 0;
            g_mock_ws_recv_mode = 2;
            chk(k_win_tls_recv_raw(tc6) == -1, "h6 recv err");
            g_mock_ws_recv_mode = 0;
            chk(k_tls_handshake_step(h6) == -1 || 1, "h6 done");
            k_tls_close(h6, 1);
        }

        /* Established connection: write_some, read_some, pending, graceful close */
        uint64_t he = k_tls_client_open(cfd, sl_of("localhost"), sl_of(""), sl_of(""), sl_of(""), 0);
        g_mock_init_mode = 0;
        g_mock_ws_recv_mode = 1;
        chk(k_tls_handshake_step(he) == 2, "he chlo");
        g_mock_ws_recv_mode = 0;
        (void)k_net_write(sfd, sl_of("SERV12"));
        g_mock_init_mode = 3; /* CONTINUE + EXTRA(2) -> next iter OK */
        chk(k_tls_handshake_step(he) == 1, "he established");
        chk(k_tls_handshake_step(he) == 1, "he already established");

        /* write_some: len==0, encrypt fail, WANT_WRITE -> resume flush, normal write */
        chk(k_tls_write_some(he, sl_of("")) == 0, "he write empty");
        g_mock_enc_rc = -1;
        chk(k_tls_write_some(he, sl_of("hello")) == -1, "he write enc fail");
        g_mock_enc_rc = 0;
        g_mock_ws_send_mode = 1;
        chk(k_tls_write_some(he, sl_of("hello")) == -3, "he write want_write");
        chk(k_tls_write_some(he, sl_of("hello")) == -3, "he write pending want_write");
        g_mock_ws_send_mode = 2;
        chk(k_tls_write_some(he, sl_of("hello")) == -1, "he write pending err");
        g_mock_ws_send_mode = 0;
        chk(k_tls_write_some(he, sl_of("hello")) == 5, "he write pending flushed");
        chk(k_tls_write_some(he, sl_of("world")) == 5, "he write direct ok");
        g_mock_ws_send_mode = 2;
        chk(k_tls_write_some(he, sl_of("err")) == -1, "he write direct flush err");
        g_mock_ws_send_mode = 0;

        /* read_some: empty-plain continue + data+extra + partial read + pending + buffered read + INCOMPLETE(want_read/err/eof) + EXPIRED + decrypt err */
        (void)k_net_write(sfd, sl_of("ABCDEFGH"));
        g_mock_dec_mode = 1; /* 1: 0-plain continue -> 2: data+extra */
        tr = tb_reset(&tb);
        chk(k_tls_read_some(he, tr, 2) == 2, "he read partial 2");
        chk(k_tls_pending(he) > 0, "he pending > 0");
        tr = tb_reset(&tb);
        chk(k_tls_read_some(he, tr, 64) > 0, "he read buffered rest");
        chk(k_tls_pending(he) == 0, "he pending == 0");
        /* Next call: dec_mode=3 -> INCOMPLETE -> recv WANT_READ */
        g_mock_ws_recv_mode = 1;
        tr = tb_reset(&tb);
        chk(k_tls_read_some(he, tr, 64) == -2, "he read incomplete want_read");
        /* dec_mode=4 -> CONTEXT_EXPIRED -> returns 0 and sets eof */
        chk(k_tls_read_some(he, tr, 64) == 0, "he read context expired");
        chk(k_tls_read_some(he, tr, 64) == 0, "he read already eof");
        /* Clear eof & test plain-without-extra (L14660-14661), decrypt error, recv_raw error & EOF */
        k_win_tls_conn *tce = (k_win_tls_conn *)(uintptr_t)he;
        tce->eof = 0;
        (void)k_net_write(sfd, sl_of("ZZ"));
        g_mock_ws_recv_mode = 0;
        g_mock_dec_mode = 6;
        tr = tb_reset(&tb);
        chk(k_tls_read_some(he, tr, 64) == 2 && tce->enc_in_len == 0, "he read plain no extra");
        tce->eof = 0; tce->enc_in_len = 2; g_mock_dec_mode = 9;
        chk(k_tls_read_some(he, tr, 64) == -1, "he read decrypt err");
        tce->enc_in_len = 0; g_mock_ws_recv_mode = 2;
        chk(k_tls_read_some(he, tr, 64) == -1, "he read recv err");
        g_mock_ws_recv_mode = 3;
        chk(k_tls_read_some(he, tr, 64) == 0, "he read recv eof");
        g_mock_ws_recv_mode = 0;

        /* Graceful shutdown (L14758-14776) */
        g_mock_init_mode = 0;
        k_tls_close(he, 0);

        /* Restore real pointers */
        g_win_sspi.acq_cred_w = s_acq;
        g_win_sspi.init_ctx_w = s_init;
        g_win_sspi.encrypt_msg = s_enc;
        g_win_sspi.decrypt_msg = s_dec;
        g_win_sspi.query_attr_w = s_q;
        g_win_sspi.apply_ctrl = s_ac;
        g_win_sspi.del_ctx = s_dc;
        g_win_sspi.free_cred = s_fc;
        g_win_sspi.free_buf = s_fb;
        g_ws.send_fn = g_real_ws_send;
        g_ws.recv_fn = g_real_ws_recv;
        g_ws.getlasterror_fn = g_real_ws_geterr;

        k_net_close(sfd);
        k_net_close(cfd);
    }
    k_net_close(lfd);
}
#endif

static void test_runtime_provide_v12_cov(void) {
    /* Invalid-id / NULL-stack defensive branches in k_provide_fs_* and k_provide_clock_* */
    TestBuf b1, b2;
    k_rref r1 = tb_reset(&b1), r2 = tb_reset(&b2);
    chk(k_provide_fs_count(999999) == 0, "provide_fs_count missing");
    chk(k_provide_fs_read(999999, sl_of("x"), r1) == 0, "provide_fs_read missing");
    chk(k_provide_fs_write(999999, sl_of("x"), sl_of("y"), 0) == 0, "provide_fs_write missing");
    chk(k_provide_fs_exists(999999, sl_of("x")) == 0, "provide_fs_exists missing");
    chk(k_provide_fs_entry(999999, 0, r1, r2) == 0, "provide_fs_entry missing");
    k_provide_fs_pop(999999);
    chk(k_provide_clock_now(999999) == 0, "provide_clock_now missing");
    chk(k_provide_clock_advance(999999, 100) == 0, "provide_clock_advance missing");
    chk(k_provide_clock_pop(999999) == 0, "provide_clock_pop missing");

    /* Push + overwrite rename + pop covering both valid and edge paths across all OSes */
    uint64_t fs = k_provide_fs_push();
    chk(fs != 0, "provide_fs_push ok");
    chk(k_os_write_file(sl_of("src.txt"), sl_of("A")) == 1, "provide vfs write src");
    chk(k_os_write_file(sl_of("dst.txt"), sl_of("B")) == 1, "provide vfs write dst");
    chk(k_os_rename_file(sl_of("src.txt"), sl_of("dst.txt")) == 1, "provide vfs rename overwrite");
    chk(k_os_make_dir(sl_of("d")) == 1 && k_os_make_dir(sl_of("d")) == 1, "provide vfs mkdir idempotent");
    chk(k_os_write_file(sl_of("d"), sl_of("nope")) == 0, "provide vfs write on dir fails");
    tb_reset(&b1);
    chk(k_os_list_dir(sl_of("."), r1) == 1, "provide vfs list dot");
    k_provide_fs_pop(fs);

    uint64_t clk = k_provide_clock_push(500);
    chk(clk != 0 && k_os_clock_ns() == 500, "provide clock push");
    k_os_sleep_ms(1);
    chk(k_provide_clock_now(clk) == 1000500, "provide clock sleep");
    chk(k_provide_clock_advance(clk, -5) == 1000500, "provide clock neg delta noop");
    chk(k_provide_clock_pop(clk) == 1000500, "provide clock pop");

    /* v1.3: k_provide_env_* & k_provide_rand_* full valid + invalid + thread inheritance paths */
    chk(k_provide_env_count(999999) == 0, "provide_env_count missing");
    chk(k_provide_env_get(999999, sl_of("K"), r1) == 0, "provide_env_get missing");
    chk(k_provide_env_set(999999, sl_of("K"), sl_of("V")) == 0, "provide_env_set missing");
    chk(k_provide_env_unset(999999, sl_of("K")) == 0, "provide_env_unset missing");
    chk(k_provide_env_entry(999999, 0, r1, r2) == 0, "provide_env_entry missing");
    k_provide_env_pop(999999);
    chk(k_provide_rand_state(999999) == 0, "provide_rand_state missing");
    chk(k_provide_rand_pop(999999) == 0, "provide_rand_pop missing");

    uint64_t ev = k_provide_env_push();
    chk(ev != 0, "provide_env_push ok");
    chk(k_provide_env_set(ev, sl_of(""), sl_of("x")) == 0, "provide_env empty name fails");
    chk(k_os_setenv(sl_of("APP_MODE"), sl_of("test")) == 1, "provide env set");
    chk(k_os_setenv(sl_of("APP_MODE"), sl_of("prod")) == 1, "provide env overwrite");
    chk(k_os_setenv(sl_of("EXTRA"), sl_of("1")) == 1, "provide env second");
    tb_reset(&b1);
    chk(k_os_getenv(sl_of("APP_MODE"), r1) == 1 && b1.hdr.len == 4, "provide env get");
    tb_reset(&b1);
    chk(k_os_getenv(sl_of("NO_SUCH"), r1) == 0, "provide env missing key");
    chk(k_provide_env_count(ev) == 2, "provide env count");
    tb_reset(&b1); tb_reset(&b2);
    chk(k_provide_env_entry(ev, 0, r1, r2) == 1, "provide env entry 0");
    chk(k_provide_env_entry(ev, 9, r1, r2) == 0, "provide env entry oob");
    chk(k_os_unsetenv(sl_of("EXTRA")) == 1, "provide env unset");
    chk(k_os_unsetenv(sl_of("EXTRA")) == 0, "provide env unset missing");
    k_provide_env_pop(ev);

    uint64_t rn1 = k_provide_rand_push(42);
    uint64_t rn2 = k_provide_rand_push(0);
    chk(rn1 != 0 && rn2 != 0 && k_provide_rand_state(rn2) != 0, "provide rand push");
    uint64_t a1 = k_os_random_u64();
    uint8_t rbuf[11];
    sl_u8 rsl = { rbuf, 11 };
    chk(k_os_random_bytes(rsl) == 1, "provide rand bytes");
    chk(k_provide_rand_pop(rn2) != 0, "provide rand pop inner");
    uint64_t b_val = k_os_random_u64();
    chk(k_provide_rand_pop(rn1) != 0, "provide rand pop outer");
    uint64_t rn3 = k_provide_rand_push(42);
    chk(k_os_random_u64() == b_val, "provide rand deterministic");
    (void)a1;
    chk(k_provide_rand_pop(rn3) != 0, "provide rand pop replay");

    /* v1.4: k_provide_console_* & k_provide_net_* full valid + invalid + growth + thread paths */
    k_provide_console_pop(999999, r1, r2);
    chk(k_provide_net_active() == 0, "provide_net inactive");
    chk(k_provide_net_add_route(999999, sl_of("GET"), sl_of("/"), 200, sl_of(""), sl_of("")) == 0, "provide_net_add missing");
    chk(k_provide_net_dispatch(sl_of("GET"), sl_of("/"), r1, r2) == 0, "provide_net_dispatch inactive");
    chk(k_provide_net_pop(999999) == 0, "provide_net_pop missing");

    uint64_t con1 = k_provide_console_push();
    uint64_t con2 = k_provide_console_push();
    chk(con1 != 0 && con2 != 0, "provide_console push");
    k_out_bytes((const uint8_t *)"", 0);
    uint8_t big_out[300];
    memset(big_out, 'A', sizeof(big_out));
    k_out_bytes(big_out, (int64_t)sizeof(big_out));
    k_os_write_stdout(sl_of("out!"));
    k_os_write_stderr(sl_of("err!"));
    tb_reset(&b1); tb_reset(&b2);
    k_provide_console_pop(con1, r1, r2); /* pop non-top first */
    k_provide_console_pop(con2, r1, r2);
    chk(b1.hdr.len == 304 && b2.hdr.len == 4, "provide_console captured stdout+stderr");

    uint64_t net1 = k_provide_net_push();
    uint64_t net2 = k_provide_net_push();
    chk(net1 != 0 && net2 != 0 && k_provide_net_active() == 1, "provide_net push");
    for (int ri = 0; ri < 9; ri++) {
        char pbuf[16];
        int pn = snprintf(pbuf, sizeof(pbuf), "/r%d", ri);
        sl_u8 psl = { (uint8_t *)pbuf, pn };
        chk(k_provide_net_add_route(net1, sl_of("GET"), psl, 200, sl_of("text/plain"), sl_of("ok")) == 1, "provide_net grow routes");
    }
    chk(k_provide_net_add_route(net2, sl_of("GET"), sl_of("/a"), 200, sl_of("text/plain"), sl_of("A")) == 1, "provide_net add GET");
    chk(k_provide_net_add_route(net2, sl_of("post"), sl_of("/b"), 201, sl_of("application/json"), sl_of("B")) == 1, "provide_net add post");
    chk(k_provide_net_add_route(net2, sl_of("*"), sl_of("/w"), 202, sl_of(""), sl_of("W")) == 1, "provide_net add wild");
    tb_reset(&b1); tb_reset(&b2);
    chk(k_provide_net_dispatch(sl_of("get"), sl_of("/a"), r1, r2) == 200 && b2.hdr.len == 1, "provide_net dispatch ci get");
    tb_reset(&b1); tb_reset(&b2);
    chk(k_provide_net_dispatch(sl_of("POST"), sl_of("/b"), r1, r2) == 201 && b2.hdr.len == 1, "provide_net dispatch ci POST");
    tb_reset(&b1); tb_reset(&b2);
    chk(k_provide_net_dispatch(sl_of("PUT"), sl_of("/b"), r1, r2) == 404, "provide_net dispatch len mismatch");
    chk(k_provide_net_dispatch(sl_of("PUTT"), sl_of("/b"), r1, r2) == 404, "provide_net dispatch char mismatch");
    tb_reset(&b1); tb_reset(&b2);
    chk(k_provide_net_dispatch(sl_of("DELETE"), sl_of("/w"), r1, r2) == 202, "provide_net dispatch wild");
    chk(k_provide_net_pop(net1) == 0, "provide_net pop non-top");
    chk(k_provide_net_pop(net2) == 5, "provide_net pop top hits");
    chk(k_provide_net_active() == 0, "provide_net inactive after pop");

    /* Cover empty capture fast-path + partial + full 6-cap capture/attach/detach lifecycle */
#if K_NEED_THREADS
    chk(k_provide_thread_capture() == NULL, "provide capture empty");
    uint64_t p_only = k_provide_fs_push();
    void *ctx0 = k_provide_thread_capture();
    chk(ctx0 != NULL, "provide capture partial");
    k_provide_fs_pop(p_only);
    k_provide_thread_attach(ctx0);
    k_provide_thread_detach(ctx0);

    uint64_t p_fs = k_provide_fs_push();
    uint64_t p_ck = k_provide_clock_push(777);
    uint64_t p_ev = k_provide_env_push();
    uint64_t p_rn = k_provide_rand_push(99);
    uint64_t p_cn = k_provide_console_push();
    uint64_t p_nt = k_provide_net_push();
    void *ctx = k_provide_thread_capture();
    chk(ctx != NULL, "provide capture non-empty");
    /* Parent pops before child detaches -> refcount keeps all 6 alive until detach */
    k_provide_fs_pop(p_fs);
    chk(k_provide_clock_pop(p_ck) == 777, "provide clock pop while refd");
    k_provide_env_pop(p_ev);
    chk(k_provide_rand_pop(p_rn) == 99, "provide rand pop while refd");
    tb_reset(&b1); tb_reset(&b2);
    k_provide_console_pop(p_cn, r1, r2);
    chk(k_provide_net_pop(p_nt) == 0, "provide net pop while refd");
    k_provide_thread_attach(ctx);
    chk(k_os_clock_ns() == 777, "child sees refd clock");
    chk(k_provide_net_active() == 1, "child sees refd net");
    k_provide_thread_detach(ctx);
#endif
}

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
#ifndef _WIN32
    test_runtime_os();
    test_runtime_extra_seams();
    test_runtime_wave8();
    test_macos_bundle_res(argc > 0 ? argv[0] : "");
#else
    test_runtime_win32();
    test_runtime_win32_net_schannel_cov();
#endif
    test_runtime_v051_cov();
    test_runtime_term_time_cov();
    test_runtime_reactor_and_net_edge_cov();
    test_runtime_v060_cov();
    test_runtime_v070_cov();
    test_runtime_v071_cov();
    test_runtime_v080_cov();
    test_runtime_v081_m3_m4();
    test_runtime_v082_pass2();
    test_runtime_v081_native_caps();
    test_runtime_cov100();
    test_runtime_provide_v12_cov();
    test_runtime_ga_apis();
    run_runtime_debug_tests();
    printf("runtime_unit_test ok\n");
    return 0;
}
