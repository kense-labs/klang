// Pure-K Binary Heap algorithms and deterministic Priority Queue (`MinHeap<T>`).
// Inspired by Go's `container/heap` and Rust's `BinaryHeap`.
namespace heap;

import std;

// Overflow-free binary heap parent/left-child index helpers proved by `k verify --solver builtin`.
fn heap_parent(idx: i64) -> i64
    requires idx > 0
    ensures parent_lt: 0 <= result && result < idx && result == (idx - 1) / 2
{
    return (idx - 1) / 2;
}

fn heap_left(idx: i64) -> i64
    requires 0 <= idx && idx <= 4611686018427387902
    ensures left_gt: result > idx && result == idx * 2 + 1
{
    return idx * 2 + 1;
}

fn entry_before_keys(p1: i64, s1: i64, p2: i64, s2: i64) -> bool
    ensures lex_order: result == (p1 < p2 || (p1 == p2 && s1 < s2))
{
    if p1 != p2 { return p1 < p2; }
    return s1 < s2;
}

// ---- Generic slice/array binary min-heap primitives (trailing-block `<Less>`) ----

fn sift_up<T, Less>(arr: T[:], start: i64) {
    var idx = start;
    while idx > 0 {
        let parent = heap_parent(idx);
        if !Less(arr[idx], arr[parent]) { break; }
        let tmp = arr[idx];
        arr[idx] = arr[parent];
        arr[parent] = tmp;
        idx = parent;
    }
}

fn sift_down<T, Less>(arr: T[:], start: i64, n: i64) {
    var idx = start;
    while true {
        let left = heap_left(idx);
        if left >= n { break; }
        var best = left;
        let right = left + 1;
        if right < n && Less(arr[right], arr[left]) { best = right; }
        if !Less(arr[best], arr[idx]) { break; }
        let tmp = arr[idx];
        arr[idx] = arr[best];
        arr[best] = tmp;
        idx = best;
    }
}

// Floyd's O(n) in-place bottom-up heapify.
fn heapify<T, Less>(arr: T[:]) {
    if arr.len <= 1 { return; }
    var i = (arr.len / 2) - 1;
    while i >= 0 {
        sift_down(arr, i, arr.len) { a, b => Less(a, b) };
        i -= 1;
    }
}

// Push `item` onto a resizable min-heap in O(log n).
fn push<T, Less>(arr: T[>..]&, item: T) {
    arr.push(item);
    sift_up(arr[..], arr.len - 1) { a, b => Less(a, b) };
}

// Pop and return the minimum element from a non-empty resizable heap in O(log n).
fn pop<T, Less>(arr: T[>..]&) -> T {
    assert(arr.len > 0);
    let top = arr[0];
    let last_idx = arr.len - 1;
    if last_idx > 0 {
        arr[0] = arr[last_idx];
        arr.pop();
        sift_down(arr[..], 0, arr.len) { a, b => Less(a, b) };
    } else {
        arr.pop();
    }
    return top;
}

// ---- Ergonomic priority-keyed MinHeap<T> with deterministic FIFO tie-breaking ----

struct Entry<T> {
    priority: i64 = 0,
    seq:      i64 = 0,
    value:    T,
}

struct PriorityQueue<T> {
    next_seq: i64 = 0,
    items:    Entry<T>[>..],
}

fn entry_before<T>(a: Entry<T>, b: Entry<T>) -> bool {
    return entry_before_keys(a.priority, a.seq, b.priority, b.seq);
}

fn pq_push<T>(pq: PriorityQueue<T>&, priority: i64, value: T) {
    let e = Entry<T> { priority: priority, seq: pq.next_seq, value: value };
    pq.next_seq += 1;
    pq.items.push(e);
    var idx = pq.items.len - 1;
    while idx > 0 {
        let parent = heap_parent(idx);
        if !entry_before<T>(pq.items[idx], pq.items[parent]) { break; }
        let tmp = pq.items[idx];
        pq.items[idx] = pq.items[parent];
        pq.items[parent] = tmp;
        idx = parent;
    }
}

fn pq_len<T>(pq: const PriorityQueue<T>&) -> i64 { return pq.items.len; }
fn pq_is_empty<T>(pq: const PriorityQueue<T>&) -> bool { return pq.items.len == 0; }
fn pq_peek_priority<T>(pq: const PriorityQueue<T>&) -> i64 { assert(pq.items.len > 0); return pq.items[0].priority; }

fn pq_pop<T>(pq: PriorityQueue<T>&) -> Entry<T> {
    assert(pq.items.len > 0);
    let top = pq.items[0];
    let last = pq.items.len - 1;
    if last > 0 {
        pq.items[0] = pq.items[last];
        pq.items.pop();
        var idx: i64 = 0;
        let n = pq.items.len;
        while true {
            let left = heap_left(idx);
            if left >= n { break; }
            var best = left;
            let right = left + 1;
            if right < n && entry_before<T>(pq.items[right], pq.items[left]) { best = right; }
            if !entry_before<T>(pq.items[best], pq.items[idx]) { break; }
            let tmp = pq.items[idx];
            pq.items[idx] = pq.items[best];
            pq.items[best] = tmp;
            idx = best;
        }
    } else {
        pq.items.pop();
    }
    return top;
}

fn pq_clear<T>(pq: PriorityQueue<T>&) {
    pq.items.clear();
    pq.next_seq = 0;
}
