/* Single-thread task driver. Each task and its frame have caller-supplied,
   stable storage. A scope has a bounded intrusive queue and allocates nothing. */
#ifndef K_RUNTIME_TASKS_H
#define K_RUNTIME_TASKS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifndef K_TASK_ABI_TYPES_DEFINED
#define K_TASK_ABI_TYPES_DEFINED
typedef enum k_task_state {
    K_TASK_EMPTY = 0,
    K_TASK_CREATED,
    K_TASK_PENDING,
    K_TASK_DRAINING,
    K_TASK_SUCCEEDED,
    K_TASK_FAILED,
    K_TASK_CANCELLED
} k_task_state;

typedef enum k_task_poll {
    K_TASK_POLL_PENDING = 0,
    K_TASK_POLL_READY = 1,
    K_TASK_POLL_ERROR = 2
} k_task_poll;

typedef struct k_task_waker {
    void *context;
    void (*signal)(void *context, uint32_t flags);
} k_task_waker;
#endif

typedef enum {
    K_TASK_STEP_IDLE,
    K_TASK_STEP_PENDING,
    K_TASK_STEP_FINISHED,
    K_TASK_STEP_BUSY,
    K_TASK_STEP_WAITING
} k_task_step;

enum { K_TASK_WAKE_READY = 1, K_TASK_WAKE_CANCEL = 2, K_TASK_WAKE_DIRECT = 4 };

/* These two helpers may be called from other threads. A waker stays valid
   through task finish, or until a host stops its external signal senders. */
static inline void k_task_wake(k_task_waker waker) {
    if (waker.signal) waker.signal(waker.context, K_TASK_WAKE_READY);
}

static inline void k_task_request_shutdown(k_task_waker waker) {
    if (waker.signal) waker.signal(waker.context, K_TASK_WAKE_CANCEL);
}

/* A host event latches signals until take consumes them. A blocking take
   waits for at least one flag. The task driver remains single-threaded. */
typedef struct {
    void *(*open)(void);
    void (*close)(void *event);
    void (*signal)(void *event, uint32_t flags);
    uint32_t (*take)(void *event, int block);
    uint32_t (*take_for)(void *event, uint32_t millis);
} k_task_wait_ops;

/* Callbacks run on the scope's driving thread and return to the driver.
   poll may start work. READY and ERROR both relinquish any foreign loans.
   After a cancellation request, request_cancel runs at most once. Subsequent
   drain calls can observe completion but cannot start more work. A true
   drain means no foreign operation can still access the frame or its resources.
   finish runs once, with started false if poll never ran, and quiesces its
   signal senders before returning. After pending or incomplete drain, arm
   atomically checks readiness and registers a waker. It returns true only
   when the task can park and the provider will signal its next progress.
   A waker with a null signal probes readiness without changing registration.
   Copy the waker before returning when registering it. */
typedef struct {
    k_task_poll (*poll)(void *frame);
    void (*request_cancel)(void *frame);
    bool (*drain)(void *frame);
    void (*finish)(void *frame, k_task_state terminal, bool started);
    bool (*arm)(void *frame, const k_task_waker *waker);
} k_task_ops;

/* Native operation transferred from C to K as an owned u64 token. The
   token is (uint64_t)(uintptr_t)descriptor. The descriptor and its frame
   stay live through finish, including cancellation before the first poll.
   A pending poll may retain the fixed result slot. READY, ERROR and a
   true drain relinquish that loan. */
#define K_FOREIGN_TASK_ABI_VERSION 1
typedef struct k_foreign_task {
    uint32_t abi_version;
    uint32_t struct_size;
    size_t result_size;
    void *frame;
    k_task_poll (*poll)(void *frame, void *result);
    void (*request_cancel)(void *frame);
    bool (*drain)(void *frame);
    void (*finish)(void *frame, k_task_state terminal, bool started);
} k_foreign_task;

/* Optional ABI v1 extension. Return &task.base with struct_size set to
   sizeof(k_foreign_task_ready). The v1 base layout is unchanged. */
typedef struct {
    k_foreign_task base;
    bool (*arm)(void *frame, const k_task_waker *waker);
} k_foreign_task_ready;

static inline const k_foreign_task *k_foreign_task_get(uint64_t token) {
    const k_foreign_task *op = (const k_foreign_task *)(uintptr_t)token;
    if (!op || op->abi_version != K_FOREIGN_TASK_ABI_VERSION || op->struct_size < sizeof(*op) ||
        !op->poll || !op->drain || !op->finish) return NULL;
    return op;
}

static inline bool k_foreign_task_arm(const k_foreign_task *op, const k_task_waker *waker) {
    if (!op || op->struct_size < sizeof(k_foreign_task_ready)) return false;
    const k_foreign_task_ready *extension = (const k_foreign_task_ready *)op;
    return extension->arm && extension->arm(op->frame, waker);
}

/* Type-erased K task descriptor backing explicit `task<...>` values.
   The token always points to a vtable header. The vtable owns cleanup. */
typedef struct k_erased_task_vtable {
    k_task_poll (*poll)(void *box, void *dst_frame, int64_t sp, const void *at);
    void (*request_cancel)(void *box);
    bool (*drain)(void *box, int64_t sp, const void *at);
    void (*finish)(void *box, k_task_state state, bool started, int64_t sp, const void *at);
    bool (*arm)(void *box, const k_task_waker *waker);
} k_erased_task_vtable;

typedef struct k_erased_task_hdr {
    const k_erased_task_vtable *vt;
} k_erased_task_hdr;

typedef struct {
    k_erased_task_hdr hdr;
    const k_foreign_task *op;
} k_erased_foreign_task;

/* A provider may reserve aligned, untyped storage of sizeof(k_erased_foreign_task)
   bytes. Its finish callback then owns both the descriptor and this storage.
   The base descriptor and readiness prefix keep their original layouts. */
typedef struct {
    k_foreign_task_ready ready;
    uint64_t cookie;
    void *storage;
} k_foreign_task_erasure;

static inline void *k_foreign_task_erasure_storage(const k_foreign_task *op) {
#ifdef K_FOREIGN_TASK_BOX_COOKIE
    if (op->struct_size >= offsetof(k_foreign_task_erasure, storage) + sizeof(void *)) {
        const unsigned char *bytes = (const unsigned char *)op;
        uint64_t cookie;
        memcpy(&cookie, bytes + offsetof(k_foreign_task_erasure, cookie), sizeof cookie);
        if (cookie == K_FOREIGN_TASK_BOX_COOKIE) {
            void *storage;
            memcpy(&storage, bytes + offsetof(k_foreign_task_erasure, storage), sizeof storage);
            return storage;
        }
    }
#else
    (void)op;
#endif
    return NULL;
}

static inline void k_erased_foreign_cancel(void *box) {
    const k_foreign_task *op = ((k_erased_foreign_task *)box)->op;
    if (op->request_cancel) op->request_cancel(op->frame);
}

static inline bool k_erased_foreign_drain(void *box, int64_t sp, const void *at) {
    (void)sp; (void)at;
    const k_foreign_task *op = ((k_erased_foreign_task *)box)->op;
    return op->drain(op->frame);
}

static inline void k_erased_foreign_finish(void *box, k_task_state state, bool started,
                                           int64_t sp, const void *at) {
    (void)sp; (void)at;
    const k_foreign_task *op = ((k_erased_foreign_task *)box)->op;
    op->finish(op->frame, state, started);
}

static inline void k_erased_foreign_free(void *box, k_task_state state, bool started,
                                         int64_t sp, const void *at) {
    k_erased_foreign_finish(box, state, started, sp, at);
    free(box);
}

static inline bool k_erased_foreign_arm(void *box, const k_task_waker *waker) {
    const k_foreign_task *op = ((k_erased_foreign_task *)box)->op;
    return k_foreign_task_arm(op, waker);
}

static inline void k_erased_task_cancel(uint64_t token, int64_t sp, const void *at) {
    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)token;
    if (h && h->vt && h->vt->finish) h->vt->finish(h, K_TASK_CANCELLED, false, sp, at);
}

typedef struct k_task_scope k_task_scope;
typedef struct k_task {
    const k_task_ops *ops;
    void *frame;
    k_task_scope *scope;
    k_task_scope *wake_scope;
    struct k_task *prev;
    struct k_task *next;
    struct k_task *ready_prev;
    struct k_task *ready_next;
    struct k_task *wake_next;
    volatile long wake_queued;
    k_task_state state;
    bool cancel_requested, parked, in_ready;
} k_task;

struct k_task_scope {
    k_task *head, *tail;
    k_task *ready_head, *ready_tail;
    k_task * volatile wake_stack;
    size_t count, capacity;
    bool closing, driving;
    const k_task_wait_ops *wait;
    void *event;
    int64_t cur_sp;
};

#if K_NEED_TASK_RESIZE_LOANS && !defined(K_NEED_TASK_LOANS)
#define K_NEED_TASK_LOANS 1
#endif

#if K_NEED_TASK_RESIZE_LOANS
/* A synchronous nested drive (an awaited child) keeps the authority of
   its caller. A peer polled after that caller returns starts a fresh chain. */
typedef struct k_task_drive {
    const k_task *task;
    const struct k_task_drive *parent;
} k_task_drive;
static K_TLS const k_task_drive *k_task_current_drive;

static inline bool k_task_in_drive(const k_task *task) {
    for (const k_task_drive *drive = k_task_current_drive; drive; drive = drive->parent)
        if (drive->task == task) return true;
    return false;
}
#endif

#if K_NEED_TASK_LOANS
#if K_NEED_TASK_HOLDER_GRAPHS
typedef struct k_task_holder_graph k_task_holder_graph;
typedef void (*k_task_holder_visit)(k_task_holder_graph *, const void *);
typedef struct {
    const void *start;
    size_t bytes;
    k_task_holder_visit visit;
} k_task_holder_range;

struct k_task_holder_graph {
    k_task_cleanup cleanup;
    k_task_holder_range *ranges;
    size_t count, capacity;
    size_t *seen;
};

static inline size_t k_task_holder_key(const k_task_holder_graph *graph, const void *start,
                                      size_t bytes, k_task_holder_visit visit) {
    uintptr_t address = (uintptr_t)start;
    size_t mask = 2 * graph->capacity - 1;
    size_t index = (size_t)((address >> 3) ^ (address >> 13)) & mask;
    while (graph->seen[index]) {
        const k_task_holder_range *range = &graph->ranges[graph->seen[index] - 1];
        if (range->start == start && range->bytes == bytes && range->visit == visit) break;
        index = (index + 1) & mask;
    }
    return index;
}

static inline void k_task_holder_add(k_task_holder_graph *graph, const void *start,
                                     size_t bytes, k_task_holder_visit visit) {
    if (!start || (!bytes && !visit)) return;
    size_t key = graph->capacity ? k_task_holder_key(graph, start, bytes, visit) : 0;
    if (graph->capacity && graph->seen[key]) return;
    if (graph->count == graph->capacity) {
        if (k_rt_fi("rt.tasks.holder_overflow") ||
            graph->capacity > (size_t)-1 / (4 * sizeof(k_task_holder_range)))
            k_panic("task holder graph is too large");
        size_t capacity = graph->capacity ? graph->capacity * 2 : 8;
        k_task_holder_range *ranges = (k_task_holder_range *)realloc(graph->ranges, capacity * sizeof(*ranges));
        size_t *seen = (size_t *)calloc(capacity * 2, sizeof(*seen));
        if (!ranges || !seen) k_panic("out of memory sampling a task holder graph");
        free(graph->seen);
        graph->ranges = ranges;
        graph->capacity = capacity;
        graph->seen = seen;
        for (size_t i = 0; i < graph->count; ++i) {
            k_task_holder_range range = ranges[i];
            seen[k_task_holder_key(graph, range.start, range.bytes, range.visit)] = i + 1;
        }
        key = k_task_holder_key(graph, start, bytes, visit);
    }
    graph->ranges[graph->count] = (k_task_holder_range){start, bytes, visit};
    graph->seen[key] = ++graph->count;
}

static int k_task_holder_range_order(const void *a, const void *b) {
    uintptr_t first = (uintptr_t)((const k_task_holder_range *)a)->start;
    uintptr_t second = (uintptr_t)((const k_task_holder_range *)b)->start;
    return (first > second) - (first < second);
}

/* Merge adjacent and overlapping ranges once. Writes can then find the
   first possible conflict with a binary search. */
static inline void k_task_holder_compact(k_task_holder_graph *graph) {
    if (graph->count > 1)
        qsort(graph->ranges, graph->count, sizeof(*graph->ranges), k_task_holder_range_order);
    size_t count = 0;
    for (size_t i = 0; i < graph->count; ++i) {
        k_task_holder_range range = graph->ranges[i];
        if (!range.bytes) continue;
        if (count) {
            k_task_holder_range *previous = &graph->ranges[count - 1];
            size_t offset = (uintptr_t)range.start - (uintptr_t)previous->start;
            if (offset <= previous->bytes) {
                if (range.bytes > previous->bytes - offset) previous->bytes = offset + range.bytes;
                continue;
            }
        }
        graph->ranges[count++] = range;
    }
    graph->count = count;
}
#endif

/* A growable region has a stable stack identity. Inline array storage can
   also be overwritten through an enclosing aggregate, so lease its byte
   extent. The owning worker drives all tasks that can access these bytes. */
typedef struct k_task_loan {
    struct k_task_loan *next, **link;
    const k_stack *owner;
    uintptr_t start;
    size_t bytes;
    const k_task *task;
    bool resize;
#if K_NEED_TASK_HOLDER_GRAPHS
    k_task_holder_graph *graph;
#endif
} k_task_loan;

static K_TLS k_task_loan *k_task_loans;

static inline void k_task_loan_open(k_task_loan *loan, const k_stack *owner,
                                   const void *start, size_t bytes, const k_task *task, bool resize) {
    loan->owner = owner;
    loan->start = (uintptr_t)start;
    loan->bytes = bytes;
    loan->task = task;
    loan->resize = resize;
#if K_NEED_TASK_HOLDER_GRAPHS
    loan->graph = NULL;
#endif
    loan->link = &k_task_loans;
    loan->next = k_task_loans;
    if (loan->next) loan->next->link = &loan->next;
    k_task_loans = loan;
}

#if K_NEED_TASK_HOLDER_GRAPHS
static inline void k_task_holder_release(k_task_cleanup *entry) {
    k_task_holder_graph *graph = (k_task_holder_graph *)entry;
    free(graph->ranges);
    free(graph->seen);
    free(graph);
}

static inline void k_task_holder_open(k_task_loan *loan, const k_task *task, const void *root,
                                     size_t bytes, k_task_holder_visit visit) {
    k_task_loan_open(loan, NULL, NULL, 0, task, false);
    if (!root) return;
    k_task_holder_graph *graph = (k_task_holder_graph *)calloc(1, sizeof(*graph));
    if (!graph) k_panic("out of memory opening a task holder graph");
    k_task_cleanup_open(&graph->cleanup, k_task_holder_release);
    k_task_holder_add(graph, root, bytes, visit);
    for (size_t i = 0; i < graph->count; ++i) {
        k_task_holder_range range = graph->ranges[i];
        if (range.visit) range.visit(graph, range.start);
    }
    free(graph->seen);
    graph->seen = NULL;
    k_task_holder_compact(graph);
    loan->graph = graph;
}
#endif

static inline void k_task_loans_close(k_task_loan *loans, size_t count) {
    for (size_t i = 0; i < count; ++i) {
        k_task_loan *loan = &loans[i];
        *loan->link = loan->next;
        if (loan->next) loan->next->link = loan->link;
#if K_NEED_TASK_HOLDER_GRAPHS
        if (loan->graph) k_task_cleanup_close(&loan->graph->cleanup);
#endif
    }
}

static inline bool k_task_ranges_overlap(uintptr_t a, size_t n, uintptr_t b, size_t m) {
    return n && m && (a <= b ? b - a < n : a - b < m);
}

#if K_NEED_TASK_HOLDER_GRAPHS
static inline bool k_task_holder_overlaps(const k_task_holder_graph *graph, uintptr_t address, size_t bytes) {
    size_t first = 0, last = graph->count;
    while (first < last) {
        size_t middle = first + (last - first) / 2;
        k_task_holder_range range = graph->ranges[middle];
        uintptr_t start = (uintptr_t)range.start;
        if (start <= address && address - start >= range.bytes) first = middle + 1;
        else last = middle;
    }
    if (first == graph->count) return false;
    k_task_holder_range range = graph->ranges[first];
    return k_task_ranges_overlap(address, bytes, (uintptr_t)range.start, range.bytes);
}
#endif

/* A scope input is protected from construction through finish.
   Detachment follows finish, and the scope owns the token itself. */
static inline bool k_task_loan_conflicts(const k_stack *owner, const void *start, size_t bytes,
                                        bool reserve) {
    uintptr_t address = (uintptr_t)start;
    for (const k_task_loan *loan = k_task_loans; loan; loan = loan->next) {
        if (loan->task && !loan->task->scope && loan->task->state != K_TASK_EMPTY) continue;
        bool overlaps = k_task_ranges_overlap(address, bytes, loan->start, loan->bytes);
#if K_NEED_TASK_HOLDER_GRAPHS
        if (!overlaps && bytes && loan->graph)
            overlaps = k_task_holder_overlaps(loan->graph, address, bytes);
#endif
        if (!(owner && loan->owner == owner) && !overlaps) continue;
        if (!reserve && loan->resize) {
#if K_NEED_TASK_RESIZE_LOANS
            if (k_task_in_drive(loan->task)) continue;
#endif
        }
        return true;
    }
    return false;
}

static inline void k_task_check_shrink(const k_stack *owner, const void *start, size_t bytes,
                                       const char *file, int line) {
    static const uint8_t message[] = "cannot shrink an array borrowed by a task";
    if (k_task_loan_conflicts(owner, start, bytes, false))
        k_abort_msg(message, sizeof message - 1, file, line);
}

#if K_NEED_TASK_HOLDER_LOANS
static inline void k_task_check_holder_write(const void *start, size_t bytes,
                                             const char *file, int line) {
    static const uint8_t message[] = "cannot replace reference slots borrowed by a task";
    if (k_task_loan_conflicts(NULL, start, bytes, false))
        k_abort_msg(message, sizeof message - 1, file, line);
}
#endif

#if K_NEED_TASK_RESIZE_LOANS
static inline void k_task_check_resize_loan(const k_stack *owner, const void *start, size_t bytes,
                                           const char *file, int line) {
    static const uint8_t message[] = "cannot exclusively borrow an array already borrowed by a task";
    if (k_task_loan_conflicts(owner, start, bytes, true))
        k_abort_msg(message, sizeof message - 1, file, line);
}
#endif
#endif

static inline bool k_task_terminal(k_task_state state) {
    return state == K_TASK_SUCCEEDED || state == K_TASK_FAILED || state == K_TASK_CANCELLED;
}

/* Initialize zeroed storage, or reuse a detached terminal task. The task,
   frame, scope and operations table must stay valid until the step detaches
   the task. finish releases payloads and leaves that storage to its caller. */
static inline bool k_task_init(k_task *task, void *frame, const k_task_ops *ops) {
    if (task->scope || (task->state != K_TASK_EMPTY && !k_task_terminal(task->state)) ||
        !ops || !ops->poll || !ops->drain) return false;
    task->ops = ops;
    task->frame = frame;
    task->wake_scope = NULL;
    task->prev = NULL;
    task->next = NULL;
    task->ready_prev = NULL;
    task->ready_next = NULL;
    task->wake_next = NULL;
    task->wake_queued = 0;
    task->state = K_TASK_CREATED;
    task->cancel_requested = false;
    task->parked = false;
    task->in_ready = false;
    return true;
}

/* Initialize zeroed or fully drained scope storage. */
static inline bool k_task_scope_init(k_task_scope *scope, size_t capacity) {
    if (scope->count || scope->driving || scope->event) return false;
    scope->head = scope->tail = NULL;
    scope->ready_head = scope->ready_tail = NULL;
    scope->wake_stack = NULL;
    scope->capacity = capacity;
    scope->closing = false;
    scope->wait = NULL;
    return true;
}

static inline bool k_task_scope_use_waiter(k_task_scope *scope, const k_task_wait_ops *wait) {
    if (scope->wait || scope->closing || scope->driving ||
        !wait || !wait->open || !wait->close || !wait->signal || !wait->take) return false;
    scope->wait = wait;
    return true;
}

static inline void k_task_scope_hosted(k_task_scope *scope) {
#if K_NEED_TASK_WAIT
    static const k_task_wait_ops host = {
#if K_TASK_DISPATCH_EVENT
        k_task_event_open_hosted,
#else
        k_task_event_open,
#endif
        k_task_event_close, k_task_event_signal, k_task_event_take, k_task_event_take_for
    };
    k_task_scope_use_waiter(scope, &host);
#else
    (void)scope;
#endif
}

/* May also be acquired on the driving thread before handing a shutdown
   signal to an external owner. Ordinary cooperative tasks allocate no event. */
static inline k_task_waker k_task_scope_waker(k_task_scope *scope) {
    k_task_waker waker = { NULL, NULL };
    if (scope->wait) {
        if (!scope->event) scope->event = scope->wait->open();
        if (scope->event) {
            waker.context = scope->event;
            waker.signal = scope->wait->signal;
        } else {
            scope->wait = NULL;
        }
    }
    return waker;
}

static inline bool k_task_scope_release(k_task_scope *scope) {
    if (scope->count || scope->driving) return false;
    if (scope->event) scope->wait->close(scope->event);
    scope->wait = NULL;
    scope->event = NULL;
    return true;
}

static inline void k_task_scope_ready_unlink(k_task_scope *scope, k_task *task) {
    if (!task->in_ready) return;
    if (task->ready_prev) task->ready_prev->ready_next = task->ready_next;
    else scope->ready_head = task->ready_next;
    if (task->ready_next) task->ready_next->ready_prev = task->ready_prev;
    else scope->ready_tail = task->ready_prev;
    task->ready_prev = NULL;
    task->ready_next = NULL;
    task->in_ready = false;
}

static inline void k_task_scope_ready_push(k_task_scope *scope, k_task *task) {
    if (!scope || !task || task->in_ready || task->scope != scope) return;
    task->in_ready = true;
    task->ready_prev = scope->ready_tail;
    task->ready_next = NULL;
    if (scope->ready_tail) scope->ready_tail->ready_next = task;
    else scope->ready_head = task;
    scope->ready_tail = task;
}

static inline void k_task_scope_ready_push_front(k_task_scope *scope, k_task *task) {
    if (!scope || !task || task->scope != scope) return;
    if (task->in_ready) {
        if (scope->ready_head == task) return;
        k_task_scope_ready_unlink(scope, task);
    }
    task->in_ready = true;
    task->ready_prev = NULL;
    task->ready_next = scope->ready_head;
    if (scope->ready_head) scope->ready_head->ready_prev = task;
    else scope->ready_tail = task;
    scope->ready_head = task;
}

static inline k_task *k_task_scope_ready_pop(k_task_scope *scope) {
    k_task *task = scope->ready_head;
    if (!task) return NULL;
    scope->ready_head = task->ready_next;
    if (scope->ready_head) scope->ready_head->ready_prev = NULL;
    else scope->ready_tail = NULL;
    task->ready_prev = NULL;
    task->ready_next = NULL;
    task->in_ready = false;
    return task;
}

static inline void k_task_scope_append(k_task_scope *scope, k_task *task) {
    task->prev = scope->tail;
    task->next = NULL;
    if (scope->tail) scope->tail->next = task;
    else scope->head = task;
    scope->tail = task;
}

static inline void k_task_scope_unlink(k_task_scope *scope, k_task *task) {
    k_task_scope_ready_unlink(scope, task);
    if (task->prev) task->prev->next = task->next;
    else scope->head = task->next;
    if (task->next) task->next->prev = task->prev;
    else scope->tail = task->prev;
    task->prev = NULL;
    task->next = NULL;
}

#if !defined(__TINYC__) && !defined(__wasi__) && (defined(__GNUC__) || defined(__clang__) || defined(_MSC_VER))
#define K_TASK_DIRECT_WAKER 1
#ifdef _MSC_VER
#include <intrin.h>
#endif
static inline long k_task_atomic_xchg_long(volatile long *p, long v) {
#if defined(_MSC_VER)
    return _InterlockedExchange(p, v);
#else
    return __atomic_exchange_n(p, v, __ATOMIC_SEQ_CST);
#endif
}
static inline k_task *k_task_atomic_load_ptr(k_task * volatile *p) {
#if defined(_MSC_VER)
#if defined(_WIN64)
    return (k_task *)(uintptr_t)_InterlockedCompareExchange64((volatile __int64 *)p, 0, 0);
#else
    return (k_task *)(uintptr_t)_InterlockedCompareExchange((volatile long *)p, 0, 0);
#endif
#else
    return __atomic_load_n(p, __ATOMIC_ACQUIRE);
#endif
}
static inline k_task *k_task_atomic_xchg_ptr(k_task * volatile *p, k_task *v) {
#if defined(_MSC_VER)
#if defined(_WIN64)
    return (k_task *)(uintptr_t)_InterlockedExchange64((volatile __int64 *)p, (__int64)(uintptr_t)v);
#else
    return (k_task *)(uintptr_t)_InterlockedExchange((volatile long *)p, (long)(uintptr_t)v);
#endif
#else
    return __atomic_exchange_n(p, v, __ATOMIC_SEQ_CST);
#endif
}
static inline bool k_task_atomic_cas_ptr(k_task * volatile *p, k_task **expected, k_task *desired) {
#if defined(_MSC_VER)
    uintptr_t exp = (uintptr_t)*expected;
#if defined(_WIN64)
    uintptr_t prev = (uintptr_t)_InterlockedCompareExchange64((volatile __int64 *)p, (__int64)(uintptr_t)desired, (__int64)exp);
#else
    uintptr_t prev = (uintptr_t)_InterlockedCompareExchange((volatile long *)p, (long)(uintptr_t)desired, (long)exp);
#endif
    if (prev == exp) return true;
    *expected = (k_task *)prev;
    return false;
#else
    return __atomic_compare_exchange_n(p, expected, desired, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
#endif
}
static void k_task_directed_signal(void *ctx, uint32_t flags) {
    k_task *task = (k_task *)ctx;
    k_task_scope *scope = task ? task->wake_scope : NULL;
    if (!scope || !scope->wait || !scope->event) return;
    if (flags & K_TASK_WAKE_READY) {
        if (k_task_atomic_xchg_long(&task->wake_queued, 1) == 0) {
            k_task *old_head = k_task_atomic_load_ptr(&scope->wake_stack);
            for (;;) {
                task->wake_next = old_head;
                if (k_task_atomic_cas_ptr(&scope->wake_stack, &old_head, task)) break;
            }
        }
    }
    scope->wait->signal(scope->event, (flags & K_TASK_WAKE_CANCEL) | K_TASK_WAKE_DIRECT);
}
static inline void k_task_scope_drain_wakes(k_task_scope *scope) {
    if (!k_task_atomic_load_ptr(&scope->wake_stack)) return;
    k_task *rev = k_task_atomic_xchg_ptr(&scope->wake_stack, NULL);
    /* Reverse LIFO wake stack so tasks resume in FIFO wake order. */
    k_task *list = NULL;
    while (rev) {
        k_task *next = rev->wake_next;
        rev->wake_next = list;
        list = rev;
        rev = next;
    }
    while (list) {
        k_task *t = list;
        list = t->wake_next;
        t->wake_next = NULL;
        k_task_atomic_xchg_long(&t->wake_queued, 0);
        if (t->scope == scope && !k_task_terminal(t->state)) {
            t->parked = false;
            k_task_scope_ready_push(scope, t);
        }
    }
}
static inline k_task_waker k_task_for_waker(k_task_scope *scope, k_task *task) {
    k_task_waker sw = k_task_scope_waker(scope);
    if (!sw.signal) return sw;
    k_task_waker w = { task, k_task_directed_signal };
    return w;
}
#else
#define K_TASK_DIRECT_WAKER 0
static inline void k_task_scope_drain_wakes(k_task_scope *scope) { (void)scope; }
static inline k_task_waker k_task_for_waker(k_task_scope *scope, k_task *task) {
    (void)task;
    return k_task_scope_waker(scope);
}
#endif

static inline bool k_task_scope_submit(k_task_scope *scope, k_task *task) {
    if (scope->closing || scope->count == scope->capacity || task->scope ||
        task->state != K_TASK_CREATED) return false;
    task->scope = scope;
    task->wake_scope = scope;
    k_task_scope_append(scope, task);
    k_task_scope_ready_push(scope, task);
    ++scope->count;
    return true;
}

/* Requests are idempotent. Work already inside a poll runs to its boundary.
   A terminal result from that poll settles it. A pending result enters the
   cancellation path on the next step and never runs poll again. */
static inline void k_task_cancel(k_task *task) {
    if (task->state != K_TASK_EMPTY && !k_task_terminal(task->state) && !task->cancel_requested) {
        bool was_parked = task->parked;
        task->cancel_requested = true;
        task->parked = false;
        if (task->scope && was_parked) k_task_scope_ready_push_front(task->scope, task);
    }
}

/* Close submissions and request cancellation of all outstanding tasks. Drive
   steps until the scope has no tasks before releasing its storage. */
static inline void k_task_scope_shutdown(k_task_scope *scope) {
    scope->closing = true;
    for (k_task *task = scope->tail; task; task = task->prev) k_task_cancel(task);
}

static inline k_task_state k_task_advance(k_task *task) {
    if (task->cancel_requested) {
        if (task->state == K_TASK_CREATED) return K_TASK_CANCELLED;
        if (task->state != K_TASK_DRAINING) {
            task->state = K_TASK_DRAINING;
            if (task->ops->request_cancel) task->ops->request_cancel(task->frame);
        }
        return task->ops->drain(task->frame) ? K_TASK_CANCELLED : K_TASK_DRAINING;
    }

    // Publish the active state before poll, which may submit or cancel tasks.
    task->state = K_TASK_PENDING;
    switch (task->ops->poll(task->frame)) {
        case K_TASK_POLL_PENDING: return K_TASK_PENDING;
        case K_TASK_POLL_READY: return K_TASK_SUCCEEDED;
        case K_TASK_POLL_ERROR: return K_TASK_FAILED;
    }
    // An invalid provider result cannot certify that its loans have ended.
    task->cancel_requested = true;
    return K_TASK_PENDING;
}

static inline bool k_task_advance_and_finish(k_task *task) {
    bool started = task->state != K_TASK_CREATED || !task->cancel_requested;
    task->state = k_task_advance(task);
    bool terminal = k_task_terminal(task->state);
    if (terminal && task->ops->finish) task->ops->finish(task->frame, task->state, started);
    return terminal;
}

static inline void k_task_scope_signals(k_task_scope *scope, uint32_t flags) {
    k_task_scope_drain_wakes(scope);
    if (flags & K_TASK_WAKE_CANCEL) k_task_scope_shutdown(scope);
    if (flags & K_TASK_WAKE_READY) {
        for (k_task *task = scope->head; task; task = task->next) {
            task->parked = false;
            k_task_scope_ready_push(scope, task);
        }
    }
}

static inline k_task_step k_task_scope_run_ready(k_task_scope *scope) {
    if (!scope->count) return K_TASK_STEP_IDLE;
    k_task_scope_drain_wakes(scope);
    k_task *task = NULL;
    while ((task = k_task_scope_ready_pop(scope)) != NULL) {
        if (!task->parked || task->cancel_requested) break;
    }
    if (!task) return K_TASK_STEP_WAITING;
    scope->driving = true;
#if K_NEED_TASK_RESIZE_LOANS
    k_task_drive drive = { task, k_task_current_drive };
    k_task_current_drive = &drive;
#endif
    bool terminal = k_task_advance_and_finish(task);
    if (!terminal && scope->wait && task->ops->arm &&
        (!task->cancel_requested || st == K_TASK_DRAINING)) {
        k_task_waker probe = { NULL, NULL };
        /* A cached event can arm a pending task directly. A scope that
           needs an allocation first checks whether the task can park. */
        if (scope->event ||
#if K_TASK_DISPATCH_EVENT
            (scope->wait->open == k_task_event_open_hosted &&
             (scope->event = k_task_event_reuse_hosted()) != NULL) ||
#endif
            task->ops->arm(task->frame, &probe)) {
            k_task_waker waker = k_task_scope_waker(scope);
            if (waker.signal) task->parked = task->ops->arm(task->frame, &waker);
        }
    }
    if (terminal) {
        void (*finish_fn)(void *, k_task_state, bool) = task->ops->finish;
        void *frame = task->frame;
        k_task_scope_unlink(scope, task);
        task->scope = NULL;
        --scope->count;
        if (finish_fn) finish_fn(frame, st, started);
        k_task_scope_drain_wakes(scope);
    } else if (!task->parked) {
        k_task_scope_ready_push(scope, task);
    } else {
        /* Re-drain in case a directed wake raced during arm() before task->parked was set. */
        k_task_scope_drain_wakes(scope);
    }
#if K_NEED_TASK_RESIZE_LOANS
    k_task_current_drive = drive.parent;
#endif
    scope->driving = false;
    return terminal ? K_TASK_STEP_FINISHED : K_TASK_STEP_PENDING;
}

/* One nonblocking round-robin step. A parked task waits for a signal.
   Return BUSY for re-entry from a callback into this scope. */
static inline k_task_step k_task_scope_step(k_task_scope *scope) {
    if (scope->driving) return K_TASK_STEP_BUSY;
    if (scope->event) k_task_scope_signals(scope, scope->wait->take(scope->event, 0));
    return k_task_scope_run_ready(scope);
}

/* When no task can run, take the latched event and check the queue again.
   Signals racing the transition to waiting remain latched. */
static inline k_task_step k_task_scope_wait_step(k_task_scope *scope) {
    k_task_step step = k_task_scope_step(scope);
    while (step == K_TASK_STEP_WAITING) {
        k_task_scope_signals(scope, scope->wait->take(scope->event, 1));
        step = k_task_scope_run_ready(scope);
    }
    return step;
}

/* Drive one task, allowing the host to park until a wake or the time budget.
   The caller can recheck its own deadline after a timeout or spurious wake. */
static inline k_task_step k_task_scope_wait_for(k_task_scope *scope, int64_t millis) {
    k_task_step step = k_task_scope_step(scope);
    if (step != K_TASK_STEP_WAITING || millis <= 0 || !scope->wait->take_for) return step;
    uint32_t timeout = millis > INT32_MAX ? INT32_MAX : (uint32_t)millis;
    uint32_t flags = scope->wait->take_for(scope->event, timeout);
    if (!flags) return step;
    k_task_scope_signals(scope, flags);
    return k_task_scope_run_ready(scope);
}

/* An embedded child has one stable record. Its parent advances it at most
   once per poll, and waits for terminal drain before dropping its storage. */
typedef struct {
    k_task task;
    k_task_scope scope;
} k_task_child;

static inline k_task_poll k_task_poll_state(k_task_state state) {
    switch (state) {
        case K_TASK_SUCCEEDED: return K_TASK_POLL_READY;
        case K_TASK_FAILED: case K_TASK_CANCELLED: case K_TASK_EMPTY: return K_TASK_POLL_ERROR;
        default: return K_TASK_POLL_PENDING;
    }
}

static inline bool k_task_child_init(k_task_child *child, void *frame, const k_task_ops *ops) {
    return k_task_scope_init(&child->scope, 1) && k_task_init(&child->task, frame, ops) &&
           k_task_scope_submit(&child->scope, &child->task);
}

static inline k_task_poll k_task_child_poll(k_task_child *child) {
    if (!k_task_terminal(child->task.state)) k_task_scope_step(&child->scope);
    return k_task_poll_state(child->task.state);
}

static inline void k_task_child_cancel(k_task_child *child) {
    k_task_cancel(&child->task);
}

static inline bool k_task_child_drain(k_task_child *child) {
    k_task_child_cancel(child);
    return k_task_child_poll(child) != K_TASK_POLL_PENDING;
}

static inline bool k_task_child_arm(k_task_child *child, const k_task_waker *waker) {
    k_task *task = &child->task;
    return task->scope && task->ops->arm && task->ops->arm(task->frame, waker);
}

/* Generated await, join and select children are polled by their parent.
   They have stable task identities and use the parent's waker. */
typedef struct {
    k_task task;
    bool driving;
} k_task_embedded;

static inline bool k_task_embedded_init(k_task_embedded *child, void *frame, const k_task_ops *ops) {
    return !child->driving && k_task_init(&child->task, frame, ops);
}

static inline k_task_poll k_task_embedded_poll(k_task_embedded *child) {
    k_task *task = &child->task;
    if (!child->driving && task->state != K_TASK_EMPTY && !k_task_terminal(task->state)) {
        child->driving = true;
#if K_NEED_TASK_RESIZE_LOANS
        k_task_drive drive = { task, k_task_current_drive };
        k_task_current_drive = &drive;
#endif
        k_task_advance_and_finish(task);
#if K_NEED_TASK_RESIZE_LOANS
        k_task_current_drive = drive.parent;
#endif
        child->driving = false;
    }
    return k_task_poll_state(task->state);
}

static inline void k_task_embedded_cancel(k_task_embedded *child) {
    k_task_cancel(&child->task);
}

static inline bool k_task_embedded_drain(k_task_embedded *child) {
    k_task_embedded_cancel(child);
    return k_task_embedded_poll(child) != K_TASK_POLL_PENDING;
}

static inline bool k_task_embedded_arm(k_task_embedded *child, const k_task_waker *waker) {
    k_task *task = &child->task;
    return task->state != K_TASK_EMPTY && !k_task_terminal(task->state) &&
           task->ops->arm && task->ops->arm(task->frame, waker);
}

static inline bool k_task_drain_local(void *frame) {
    (void)frame;
    return true;
}

/* Dynamically spawned erased void task attached to a task_scope. */
typedef struct k_task_dyn {
    k_task task;
    k_erased_task_hdr *box;
    k_task_scope *owner_scope;
    int64_t sp;
    const void *at;
} k_task_dyn;

static inline k_task_poll k_task_dyn_poll(void *frame) {
    k_task_dyn *d = (k_task_dyn *)frame;
    int64_t sp = d->task.scope ? d->task.scope->cur_sp : d->sp;
    d->sp = sp;
    return d->box->vt->poll(d->box, NULL, sp, d->at);
}

static inline void k_task_dyn_cancel(void *frame) {
    k_task_dyn *d = (k_task_dyn *)frame;
    if (d->box && d->box->vt && d->box->vt->request_cancel)
        d->box->vt->request_cancel(d->box);
}

static inline bool k_task_dyn_drain(void *frame) {
    k_task_dyn *d = (k_task_dyn *)frame;
    int64_t sp = d->task.scope ? d->task.scope->cur_sp : d->sp;
    d->sp = sp;
    return !d->box || !d->box->vt || !d->box->vt->drain || d->box->vt->drain(d->box, sp, d->at);
}

static inline void k_task_dyn_finish(void *frame, k_task_state terminal, bool started) {
    k_task_dyn *d = (k_task_dyn *)frame;
    if (d->box && d->box->vt && d->box->vt->finish)
        d->box->vt->finish(d->box, terminal, started, d->sp, d->at);
    d->box = NULL;
    if (d->owner_scope) k_task_scope_drain_wakes(d->owner_scope);
    free(d);
}

static inline bool k_task_dyn_arm(void *frame, const k_task_waker *waker) {
    k_task_dyn *d = (k_task_dyn *)frame;
    return d->box && d->box->vt && d->box->vt->arm && d->box->vt->arm(d->box, waker);
}

static inline bool k_task_scope_spawn(k_task_scope *scope, uint64_t token,
                                      int64_t sp, const void *at, int64_t max_concurrent) {
    static const k_task_ops dyn_ops = {
        k_task_dyn_poll, k_task_dyn_cancel, k_task_dyn_drain, k_task_dyn_finish, k_task_dyn_arm
    };
    scope->cur_sp = sp;
    if (max_concurrent > 0) {
        while (!scope->closing && scope->count >= (size_t)max_concurrent) {
            if (k_task_scope_wait_step(scope) == K_TASK_STEP_BUSY) {
                if (token) k_erased_task_cancel(token, sp, at);
                return false;
            }
        }
    }
    if (scope->closing || !token) {
        if (token) k_erased_task_cancel(token, sp, at);
        return false;
    }
    k_task_dyn *d = k_rt_fi("rt.task.dyn_oom") ? NULL : (k_task_dyn *)calloc(1, sizeof(k_task_dyn));
    if (!d) {
        k_erased_task_cancel(token, sp, at);
        return false;
    }
    d->box = (k_erased_task_hdr *)(uintptr_t)token;
    d->owner_scope = scope;
    d->sp = sp;
    d->at = at;
    if (scope->count >= scope->capacity) {
        scope->capacity = scope->capacity ? scope->capacity * 2 : 16;
    }
    if (k_rt_fi("rt.task.dyn_init_fail") || !k_task_init(&d->task, d, &dyn_ops) || !k_task_scope_submit(scope, &d->task)) {
        k_erased_task_cancel(token, sp, at);
        free(d);
        return false;
    }
    return true;
}

static inline bool k_task_join_local(void *frame, const k_task_ops *ops) {
    k_task_child root = {0};
    if (!k_task_child_init(&root, frame, ops)) return false;
    k_task_scope_hosted(&root.scope);
#if K_TASK_DISPATCH_EVENT
    while (root.scope.count) {
        if (root.scope.event) {
            /* A parked root has no peer to drive. Take any latched flags or
               wait for the next ones in a single call. */
            uint32_t flags = root.scope.wait->take(root.scope.event, root.task.parked);
            k_task_scope_signals(&root.scope, flags);
            if (root.task.parked) continue;
        }
        k_task_scope_run_ready(&root.scope);
    }
#else
    while (root.scope.count) k_task_scope_wait_step(&root.scope);
#endif
    k_task_scope_release(&root.scope);
    return root.task.state == K_TASK_SUCCEEDED;
}

#endif
