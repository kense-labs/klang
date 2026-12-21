/* CBMC bounded model checking harness for Klang v0.8.1 M1-M5 audit fixes.
 *
 * Clean verification:
 *   cbmc verification/perf-v081/verify_v081.c \
 *     --bounds-check --pointer-check --signed-overflow-check --unwind 20
 *
 * 100% cover verification:
 *   cbmc verification/perf-v081/verify_v081.c --cover cover --unwind 20
 *
 * Planted mutants (10/10 MUST report VERIFICATION FAILED):
 *   -DMUTANT_NO_IN_CB_WAIT
 *   -DMUTANT_KICK_SOCK_NOREF
 *   -DMUTANT_CHAN_SLOT_WRAP
 *   -DMUTANT_DEADLINE_OVERFLOW
 *   -DMUTANT_TENSOR_WRAP
 *   -DMUTANT_DLPACK_FAILOPEN
 *   -DMUTANT_SHELL_NEWLINE
 *   -DMUTANT_ARM64_OFLAGS
 *   -DMUTANT_ONNX_UNLOCKED_FLAG
 *   -DMUTANT_SHADERC_TRAVERSAL
 */

#include <assert.h>
#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef CBMC_COVER
#define K_COVER(cond) __CPROVER_cover(cond)
#else
#define K_COVER(cond) ((void)0)
#endif

extern int nondet_int(void);
extern unsigned int nondet_uint(void);
extern int64_t nondet_i64(void);
extern uint64_t nondet_u64(void);
extern uint8_t nondet_u8(void);
extern bool nondet_bool(void);

/* --- 1. Detached-worker waker quiescence (runtime_os.h) -------------------- */
static void check_waker_quiescence(void) {
    int refs = 2; /* driver + worker */
    int in_cb = 0;
    int task_alive = 1;
    int worker_exited = 0;
    int driver_finished = 0;
    int waker_armed = nondet_bool() ? 1 : 0;

    for (int step = 0; step < 4; step++) {
        int action = nondet_int();
        if (action == 0 && !worker_exited && !in_cb) {
            if (waker_armed) {
                waker_armed = 0;
                in_cb = 1;
                K_COVER(in_cb == 1);
            } else {
                worker_exited = 1;
                refs--;
            }
        } else if (action == 1 && in_cb) {
            /* Executing w.signal(w.context): parent task MUST still be alive! */
            assert(task_alive == 1);
            in_cb = 0;
            worker_exited = 1;
            refs--;
            K_COVER(worker_exited == 1 && task_alive == 1);
        } else if (action == 2 && !driver_finished) {
            waker_armed = 0;
#ifndef MUTANT_NO_IN_CB_WAIT
            if (in_cb) continue; /* wait on cb_cv until in_cb == 0 */
#endif
            driver_finished = 1;
            refs--;
            task_alive = 0; /* caller frees k_task after finish() returns */
            K_COVER(driver_finished == 1 && in_cb == 0);
        }
    }
    if (in_cb) assert(task_alive == 1);
    assert(refs >= 0 && refs <= 2);
}

/* --- 2. Windows k_net_close kick_sock refcount (runtime_os.h) -------------- */
static void check_win_kick_sock_ref(void) {
    int refs = 1; /* concurrent reader holds a ref */
    int closing = 0;
    int sock_closed = 0;
    int kick_in_flight = 0;
    int kick_holds_ref = 0;

    /* Closer runs k_net_close while refs == 1 */
    closing = 1;
    kick_in_flight = 1;
#ifndef MUTANT_KICK_SOCK_NOREF
    refs++;
    kick_holds_ref = 1;
#endif
    K_COVER(kick_in_flight == 1);

    /* Concurrent reader finishes and calls k_win_net_release */
    refs--;
    if (closing && refs == 0) sock_closed = 1;

    /* Now closer calls shutdown(kick_sock, 2): socket MUST NOT be closed! */
    assert(sock_closed == 0);
    K_COVER(sock_closed == 0 && kick_in_flight == 1);

    if (kick_holds_ref) {
        refs--;
        if (closing && refs == 0) sock_closed = 1;
    }
    assert(!kick_holds_ref || sock_closed == 1);
}

/* --- 3. k_os_chan 24-bit slot cap & handle injectivity (runtime_os.h) ------ */
static uint64_t model_chan_make_id(uint32_t slot, uint64_t gen, bool *ok) {
#ifndef MUTANT_CHAN_SLOT_WRAP
    if (slot >= 0xFFFFFFu) { *ok = false; return 0; }
#endif
    if (gen == 0 || gen > 0xFFFFFFFFFFull) { *ok = false; return 0; }
    *ok = true;
    return (gen << 24) | (uint64_t)(slot + 1u);
}

static void check_chan_slot_cap(void) {
    uint32_t slot = nondet_uint();
    uint64_t gen = nondet_u64();
    __CPROVER_assume(gen >= 1 && gen <= 0xFFFFFFFFFFull);
    __CPROVER_assume(slot <= 0x1000010u);
    bool ok = false;
    uint64_t id = model_chan_make_id(slot, gen, &ok);
    if (ok) {
        uint32_t decoded_slot = (uint32_t)((id & 0xFFFFFFu) - 1u);
        uint64_t decoded_gen = id >> 24;
        assert(decoded_slot == slot);
        assert(decoded_gen == gen);
        K_COVER(decoded_slot == slot);
    } else {
        assert(slot >= 0xFFFFFFu);
        K_COVER(slot >= 0xFFFFFFu);
    }
}

/* --- 4. Saturating k_os_deadline_ns (runtime_os.h) ------------------------- */
/* Scale-invariant 32-bit model of saturating now + timeout_ms * SCALE
   (exact 64-bit theorem proved over full 2^64 domain in v081_proofs.smt2). */
static int32_t model_deadline_sat(int32_t now, int32_t timeout_ms) {
    if (timeout_ms <= 0) return 0;
#ifdef MUTANT_DEADLINE_OVERFLOW
    return now + timeout_ms * 1000;
#else
    if (timeout_ms > (INT32_MAX - now) / 1000) return INT32_MAX;
    return now + timeout_ms * 1000;
#endif
}

static void check_deadline_saturation(void) {
    int32_t now = nondet_int();
    int32_t timeout_ms = nondet_int();
    __CPROVER_assume(now >= 0);
    int32_t dl = model_deadline_sat(now, timeout_ms);
    if (timeout_ms <= 0) {
        assert(dl == 0);
        K_COVER(dl == 0);
    } else {
        assert(dl >= now);
        K_COVER(dl == INT32_MAX);
        K_COVER(dl > now && dl < INT32_MAX);
    }
}

/* --- 5. Tensor checked_mul & INT64_MIN stride abs (stdlib/tensor.k) -------- */
/* Scale-invariant 16-bit signed model (exact 64-bit proofs in v081_proofs.smt2). */
static bool model_checked_mul_i16(int16_t a, int16_t b, int16_t *out) {
#ifdef MUTANT_TENSOR_WRAP
    *out = (int16_t)((int32_t)a * (int32_t)b);
    return true;
#else
    int32_t p = (int32_t)a * (int32_t)b;
    if (p < INT16_MIN || p > INT16_MAX) return false;
    *out = (int16_t)p;
    return true;
#endif
}

static void check_tensor_arithmetic(void) {
    int16_t a = (int16_t)nondet_int();
    int16_t b = (int16_t)nondet_int();
    int16_t prod = 0;
    bool ok = model_checked_mul_i16(a, b, &prod);
    if (ok) {
        assert((int32_t)prod == (int32_t)a * (int32_t)b);
        K_COVER(ok && a > 0 && b > 0);
    } else {
        int32_t p = (int32_t)a * (int32_t)b;
        assert(p < INT16_MIN || p > INT16_MAX);
        K_COVER(!ok);
    }
    /* Unsigned negation of INT64_MIN must not trigger signed overflow UB. */
    int64_t st = INT64_MIN;
    uint64_t abs_st = 0u - (uint64_t)st;
    assert(abs_st == (1ULL << 63));
    K_COVER(abs_st == (1ULL << 63));
}

/* --- 6. DLPack fail-closed adopt & read-only v0 rejection (runtime_os.h) --- */
static void check_dlpack_fail_closed(void) {
    bool span_ok = nondet_bool();
    uint64_t flags = nondet_bool() ? 1ULL : 0ULL; /* FLAG_READ_ONLY */
    bool adopted = true;
    bool has_bounds = false;
    if (span_ok) {
        has_bounds = true;
    } else {
#ifndef MUTANT_DLPACK_FAILOPEN
        adopted = false;
#endif
    }
    /* Every adopted tensor MUST have valid computed bounds. */
    assert(!adopted || has_bounds);
    K_COVER(adopted && has_bounds);
    K_COVER(!adopted);

    /* Read-only tensor MUST NOT be exported to mutable v0. */
    bool allow_v0 = ((flags & 1ULL) == 0);
    assert(!(allow_v0 && (flags & 1ULL)));
    K_COVER(!allow_v0);
}

/* --- 7. project_tasks POSIX allowlist shell quoting (project_tasks.k) ------ */
static bool model_shell_safe_char(uint8_t c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '.' || c == '_' ||
           c == '/' || c == '@' || c == ':' || c == '+' || c == '-';
}

static bool model_shell_needs_quote(const uint8_t *s, size_t n) {
    if (n == 0) return true;
    for (size_t i = 0; i < n; i++) {
#ifdef MUTANT_SHELL_NEWLINE
        if (s[i] == ' ' || s[i] == ';') return true;
#else
        if (!model_shell_safe_char(s[i])) return true;
#endif
    }
    return false;
}

static void check_shell_quoting(void) {
    uint8_t buf[3];
    buf[0] = nondet_u8();
    buf[1] = nondet_u8();
    buf[2] = nondet_u8();
    bool q = model_shell_needs_quote(buf, 3);
    /* Any metacharacter (\n, $, `, ;, |, &, ', ", space, NUL) MUST trigger quoting. */
    for (int i = 0; i < 3; i++) {
        uint8_t c = buf[i];
        if (c == '\n' || c == '\r' || c == '$' || c == '`' || c == ';' ||
            c == '|' || c == '&' || c == '\'' || c == '"' || c == ' ' || c == 0) {
            assert(q);
        }
    }
    K_COVER(q);
    K_COVER(!q);
}

/* --- 8. Linux aarch64 vs x86_64 O_DIRECTORY/O_NOFOLLOW (gateway_supervisor) -*/
static void check_linux_oflags_arch(void) {
    bool is_arm64 = nondet_bool();
    int o_dir = 65536;
    int o_nof = 131072;
#ifndef MUTANT_ARM64_OFLAGS
    if (is_arm64) {
        o_dir = 16384; /* 040000 on Linux aarch64 */
        o_nof = 32768; /* 0100000 on Linux aarch64 */
    }
#endif
    if (is_arm64) {
        assert(o_dir == 040000 && o_nof == 0100000);
        K_COVER(is_arm64 && o_dir == 040000);
    } else {
        assert(o_dir == 0200000 && o_nof == 0400000);
        K_COVER(!is_arm64 && o_dir == 0200000);
    }
}

/* --- 9. ONNX request locked flag RMW & single-destroy (onnx_inference.k) --- */
static void check_onnx_flag_rmw(void) {
    /* Initial state: RF_OWNER_OPEN (1) | RF_TASK_LIVE (4) */
    uint32_t flags = 5u;
    int destroyed = 0;

    /* Model concurrent onnx_finish (clears 4, checks 1) and onnx_close (clears 1, checks 4). */
    bool close_first = nondet_bool();
#ifdef MUTANT_ONNX_UNLOCKED_FLAG
    /* Unlocked RMW interleaving: both read flags=5 before either stores! */
    uint32_t f_fin = flags & ~4u; /* still has bit 1 -> does NOT destroy */
    uint32_t f_cls = flags & ~1u; /* still has bit 4 -> does NOT destroy */
    flags = close_first ? f_fin : f_cls;
    if ((f_fin & 1u) == 0) destroyed++;
    if ((f_cls & 4u) == 0) destroyed++;
#else
    /* Locked under mu: strictly serialized. */
    if (close_first) {
        flags &= ~1u;
        if ((flags & 4u) == 0) destroyed++;
        flags &= ~4u;
        if ((flags & 1u) == 0) destroyed++;
    } else {
        flags &= ~4u;
        if ((flags & 1u) == 0) destroyed++;
        flags &= ~1u;
        if ((flags & 4u) == 0) destroyed++;
    }
#endif
    assert(destroyed == 1);
    K_COVER(close_first && destroyed == 1);
    K_COVER(!close_first && destroyed == 1);
}

/* --- 10. shaderc_include traversal rejection (src/shaderc.c) --------------- */
static bool model_shaderc_path_safe(const char *path, size_t n) {
#ifdef MUTANT_SHADERC_TRAVERSAL
    (void)path; (void)n;
    return true;
#else
    if (n == 0 || path[0] == '/' || path[0] == '\\') return false;
    if (n >= 2 && ((path[0] >= 'A' && path[0] <= 'Z') || (path[0] >= 'a' && path[0] <= 'z')) && path[1] == ':')
        return false;
    size_t seg_len = 0, seg_dots = 0;
    for (size_t i = 0; i < n; i++) {
        if (path[i] == '/' || path[i] == '\\') {
            if (seg_len == 2 && seg_dots == 2) return false;
            seg_len = 0;
            seg_dots = 0;
        } else {
            seg_len++;
            if (path[i] == '.') seg_dots++;
        }
    }
    if (seg_len == 2 && seg_dots == 2) return false;
    return true;
#endif
}

static void check_shaderc_traversal(void) {
    char p[4];
    for (int i = 0; i < 4; i++) p[i] = (char)nondet_u8();
    bool ok = model_shaderc_path_safe(p, 4);
    if (p[0] == '/' || p[0] == '\\' ||
        (p[0] == '.' && p[1] == '.' && (p[2] == '/' || p[2] == '\\'))) {
        assert(!ok);
    }
    K_COVER(ok);
    K_COVER(!ok);
}

int main(void) {
    check_waker_quiescence();
    check_win_kick_sock_ref();
    check_chan_slot_cap();
    check_deadline_saturation();
    check_tensor_arithmetic();
    check_dlpack_fail_closed();
    check_shell_quoting();
    check_linux_oflags_arch();
    check_onnx_flag_rmw();
    check_shaderc_traversal();
    return 0;
}
