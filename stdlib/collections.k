// The K standard library: `collections`: generic pure-K data structures:
//   - `Deque<T>`: O(1) amortized circular ring buffer (double-ended queue)
//   - `Set<K>`: generic open-addressed hash set backed by `dictionary<K, u8>`
//   - `BitSet`: compact packed `u64` bitset with hardware `popcount` / `ctz`
//   - `LruCache<K, V>`: O(1) bounded LRU cache using index-linked nodes (zero pointers)

namespace collections;

import std;
import dictionary;

// ============================================================================
// Deque<T>: O(1) amortized double-ended circular buffer
// ============================================================================

struct Deque<T> {
    head:  i64     = 0,
    count: i64     = 0,
    buf:   T[>..<] = [],
}

fn deque_len<T>(d: Deque<T>&) -> i64 { return d.count; }

fn deque_is_empty<T>(d: Deque<T>&) -> bool { return d.count == 0; }

fn deque_clear<T>(d: Deque<T>&) {
    d.head = 0;
    d.count = 0;
}

fn deque_grow<T>(d: Deque<T>&, min_cap: i64) {
    let old_cap = d.buf.len;
    var new_cap: i64 = if old_cap == 0 { 8 } else { old_cap * 2 };
    while new_cap < min_cap { new_cap *= 2; }
    var next: T[>..<] = [];
    next.resize(new_cap, default<T>());
    if old_cap > 0 {
        let mask = old_cap - 1;
        for i in d.count {
            next[i] = d.buf[(d.head + i) & mask];
        }
    }
    d.buf.resize(new_cap, default<T>());
    for i in d.count {
        d.buf[i] = next[i];
    }
    d.head = 0;
}

fn deque_push_back<T>(d: Deque<T>&, val: T) {
    if d.count == d.buf.len { deque_grow(d, d.count + 1); }
    let mask = d.buf.len - 1;
    d.buf[(d.head + d.count) & mask] = val;
    d.count += 1;
}

fn deque_push_front<T>(d: Deque<T>&, val: T) {
    if d.count == d.buf.len { deque_grow(d, d.count + 1); }
    let mask = d.buf.len - 1;
    d.head = (d.head - 1) & mask;
    d.buf[d.head] = val;
    d.count += 1;
}

fn deque_pop_front<T>(d: Deque<T>&) -> T, bool {
    if d.count == 0 { return default<T>(), false; }
    let v = d.buf[d.head];
    let mask = d.buf.len - 1;
    d.head = (d.head + 1) & mask;
    d.count -= 1;
    return v, true;
}

fn deque_pop_back<T>(d: Deque<T>&) -> T, bool {
    if d.count == 0 { return default<T>(), false; }
    let mask = d.buf.len - 1;
    d.count -= 1;
    return d.buf[(d.head + d.count) & mask], true;
}

fn deque_front<T>(d: Deque<T>&) -> T, bool {
    if d.count == 0 { return default<T>(), false; }
    return d.buf[d.head], true;
}

fn deque_back<T>(d: Deque<T>&) -> T, bool {
    if d.count == 0 { return default<T>(), false; }
    let mask = d.buf.len - 1;
    return d.buf[(d.head + d.count - 1) & mask], true;
}

fn deque_get<T>(d: Deque<T>&, idx: i64) -> T, bool {
    if idx < 0 || idx >= d.count { return default<T>(), false; }
    let mask = d.buf.len - 1;
    return d.buf[(d.head + idx) & mask], true;
}

// ============================================================================
// Set<K>: Generic open-addressed hash set (backed by CSPRNG-seeded dictionary)
// ============================================================================

struct Set<K> {
    inner: dictionary<K, u8> = dictionary<K, u8> { .. },
}

fn set_len<K>(s: Set<K>&) -> i64 { return s.inner.count; }

fn set_is_empty<K>(s: Set<K>&) -> bool { return s.inner.count == 0; }

// Inserts `key`; returns true if `key` was newly added, false if already present.
fn set_insert<K>(s: Set<K>&, key: K) -> bool {
    if s.inner.contains(key) { return false; }
    s.inner.insert(key, 1);
    return true;
}

fn set_contains<K>(s: Set<K>&, key: K) -> bool { return s.inner.contains(key); }

fn set_remove<K>(s: Set<K>&, key: K) -> bool { return s.inner.remove(key); }

fn set_clear<K>(s: Set<K>&) { s.inner.clear(); }

// ============================================================================
// BitSet: Compact packed u64 bitset with hardware popcount & ctz
// ============================================================================

struct BitSet {
    words: u64[>..<] = [],
}

fn bitset_set(bs: BitSet&, bit: i64) {
    assert(bit >= 0);
    let w = bit >> 6;
    if w >= bs.words.len { bs.words.resize(w + 1, 0); }
    bs.words[w] |= (1 as u64) << ((bit & 63) as u64);
}

fn bitset_unset(bs: BitSet&, bit: i64) {
    if bit < 0 { return; }
    let w = bit >> 6;
    if w >= bs.words.len { return; }
    bs.words[w] &= ~((1 as u64) << ((bit & 63) as u64));
}

fn bitset_test(bs: BitSet&, bit: i64) -> bool {
    if bit < 0 { return false; }
    let w = bit >> 6;
    if w >= bs.words.len { return false; }
    return (bs.words[w] & ((1 as u64) << ((bit & 63) as u64))) != 0;
}

fn bitset_toggle(bs: BitSet&, bit: i64) {
    assert(bit >= 0);
    let w = bit >> 6;
    if w >= bs.words.len { bs.words.resize(w + 1, 0); }
    bs.words[w] ^= (1 as u64) << ((bit & 63) as u64);
}

fn bitset_count(bs: BitSet&) -> i64 {
    var total: i64 = 0;
    for i in bs.words.len { total += popcount(bs.words[i]); }
    return total;
}

fn bitset_clear(bs: BitSet&) {
    for i in bs.words.len { bs.words[i] = 0; }
}

// Sets `dst = dst | other`.
fn bitset_union(dst: BitSet&, other: BitSet&) {
    if other.words.len > dst.words.len { dst.words.resize(other.words.len, 0); }
    for i in other.words.len { dst.words[i] |= other.words[i]; }
}

// Sets `dst = dst & other`.
fn bitset_intersect(dst: BitSet&, other: BitSet&) {
    let n = min(dst.words.len, other.words.len);
    for i in n { dst.words[i] &= other.words[i]; }
    for i in n..dst.words.len { dst.words[i] = 0; }
}

// Returns the smallest set bit >= `from`, or -1 if none exists.
fn bitset_next_set(bs: BitSet&, from: i64) -> i64 {
    let start = if from < 0 { 0 } else { from };
    var w = start >> 6;
    if w >= bs.words.len { return -1; }
    let first_word = bs.words[w] & (~(0 as u64) << ((start & 63) as u64));
    if first_word != 0 { return (w << 6) + ctz(first_word); }
    w += 1;
    while w < bs.words.len {
        if bs.words[w] != 0 { return (w << 6) + ctz(bs.words[w]); }
        w += 1;
    }
    return -1;
}

// ============================================================================
// LruCache<K, V>: O(1) bounded LRU cache (index-linked doubly-linked list)
// ============================================================================

struct LruNode<K, V> {
    key:   K,
    val:   V,
    prev:  i64  = -1,
    next:  i64  = -1,
    alive: bool = false,
}

root struct LruCache<K, V> {
    cap:       i64                 = 0,
    head:      i64                 = -1,
    tail:      i64                 = -1,
    index:     dictionary<K, i64>  = dictionary<K, i64> { .. },
    nodes:     LruNode<K, V>[>..<] = [],
    free_list: i64[>..<]           = [],
}

fn lru_init<K, V>(c: LruCache<K, V>&, capacity: i64) {
    assert(capacity > 0);
    c.cap = capacity;
    c.head = -1;
    c.tail = -1;
    c.index.clear();
    c.nodes.clear();
    c.free_list.clear();
}

fn lru_len<K, V>(c: LruCache<K, V>&) -> i64 { return c.index.count; }

fn lru_capacity<K, V>(c: LruCache<K, V>&) -> i64 { return c.cap; }

fn lru_unlink<K, V>(c: LruCache<K, V>&, idx: i64) {
    let p = c.nodes[idx].prev;
    let n = c.nodes[idx].next;
    if p >= 0 { c.nodes[p].next = n; } else { c.head = n; }
    if n >= 0 { c.nodes[n].prev = p; } else { c.tail = p; }
    c.nodes[idx].prev = -1;
    c.nodes[idx].next = -1;
}

fn lru_push_front<K, V>(c: LruCache<K, V>&, idx: i64) {
    c.nodes[idx].prev = -1;
    c.nodes[idx].next = c.head;
    if c.head >= 0 { c.nodes[c.head].prev = idx; } else { c.tail = idx; }
    c.head = idx;
}

fn lru_contains<K, V>(c: LruCache<K, V>&, key: K) -> bool {
    return c.index.contains(key);
}

// Look up `key` and promote it to most-recently-used.
fn lru_get<K, V>(c: LruCache<K, V>&, key: K) -> V, bool {
    var idx: i64 = -1;
    let p = c.index.get(key);
    if p != null {
        idx = p;
    } else {
        return default<V>(), false;
    }
    if idx != c.head {
        lru_unlink(c, idx);
        lru_push_front(c, idx);
    }
    return c.nodes[idx].val, true;
}

// Insert or update `key -> val`, evicting the least-recently-used entry if at capacity.
fn lru_put<K, V>(c: LruCache<K, V>&, key: K, val: V) {
    assert(c.cap > 0);
    var existing: i64 = -1;
    let p = c.index.get(key);
    if p != null { existing = p; }
    if existing >= 0 {
        c.nodes[existing].val = val;
        if existing != c.head {
            lru_unlink(c, existing);
            lru_push_front(c, existing);
        }
        return;
    }
    var idx: i64 = -1;
    if c.index.count >= c.cap && c.tail >= 0 {
        idx = c.tail;
        let old_key = c.nodes[idx].key;
        lru_unlink(c, idx);
        let _ = c.index.remove(old_key);
    } else if c.free_list.len > 0 {
        idx = c.free_list[c.free_list.len - 1];
        c.free_list.pop();
    } else {
        idx = c.nodes.len;
        c.nodes.push(LruNode<K, V> { key: key, val: val, prev: -1, next: -1, alive: true });
    }
    c.nodes[idx].key = key;
    c.nodes[idx].val = val;
    c.nodes[idx].alive = true;
    lru_push_front(c, idx);
    c.index.insert(key, idx);
}

fn lru_remove<K, V>(c: LruCache<K, V>&, key: K) -> bool {
    var idx: i64 = -1;
    let p = c.index.get(key);
    if p != null { idx = p; }
    if idx < 0 { return false; }
    lru_unlink(c, idx);
    c.nodes[idx].alive = false;
    c.free_list.push(idx);
    return c.index.remove(key);
}

fn lru_clear<K, V>(c: LruCache<K, V>&) {
    c.head = -1;
    c.tail = -1;
    c.index.clear();
    c.nodes.clear();
    c.free_list.clear();
}
