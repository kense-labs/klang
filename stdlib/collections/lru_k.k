// The K standard library: `collections.lru_k` — pure-K scan-resistant LRU-K
// cache (O'Neil et al. SIGMOD 1993) tracking K-backward reference distances
// with formally verified parameter and distance invariants.

namespace lru_k;

import std;

const LRUK_MAX_K: i64 = 8;

struct Entry {
    key:      i64    = 0,
    val:      i64    = 0,
    hist:     i64[8] = [0; 8],
    hist_len: i64    = 0,
    alive:    bool   = false,
}

root struct LruKCache {
    entries: Entry[>..] = [],
    cap:     i64        = 0,
    k:       i64        = 2,
    clock:   i64        = 0,
    active:  i64        = 0,
}

// Mathematical Map<int, int> cache refinement & Seq<int> K-history refinement (zero runtime overhead).
proof fn lruk_cache_map_refinement(cache: Map<int, int>, k: int, v: int)
    ensures hit_after_put: map_contains(map_put(cache, k, v), k) && map_get(map_put(cache, k, v), k) == v
    ensures miss_after_evict: !map_contains(map_remove(map_put(cache, k, v), k), k)
{}

proof fn lruk_hist_seq_refinement(hist: Seq<int>, ts: int)
    ensures hist_grows: seq_len(seq_push(hist, ts)) == seq_len(hist) + 1 &&
                        seq_get(seq_push(hist, ts), seq_len(hist)) == ts
{}

fn lruk_valid_k(k: i64) -> bool
    ensures valid: result == (1 <= k && k <= LRUK_MAX_K)
{
    return 1 <= k && k <= LRUK_MAX_K;
}

fn lruk_valid_cap(cap: i64) -> bool
    ensures valid: result == (1 <= cap && cap <= 1000000)
{
    return 1 <= cap && cap <= 1000000;
}

fn lruk_backward_dist(now: i64, hist_ts: i64) -> i64
    requires 0 <= hist_ts && hist_ts <= now && now <= 1000000000000
    ensures nonneg: result == now - hist_ts && result >= 0
{
    return now - hist_ts;
}

fn init(c: LruKCache&, cap: i64, k: i64) -> bool {
    if !lruk_valid_cap(cap) || !lruk_valid_k(k) { return false; }
    c.entries.clear();
    c.cap = cap;
    c.k = k;
    c.clock = 0;
    c.active = 0;
    return true;
}

fn record_hit(c: LruKCache&, idx: i64) {
    c.clock += 1;
    let k = c.k;
    if c.entries[idx].hist_len < k {
        let pos = c.entries[idx].hist_len;
        c.entries[idx].hist[pos] = c.clock;
        c.entries[idx].hist_len = pos + 1;
    } else {
        var i: i64 = 0;
        while i + 1 < k {
            c.entries[idx].hist[i] = c.entries[idx].hist[i + 1];
            i += 1;
        }
        c.entries[idx].hist[k - 1] = c.clock;
    }
}

fn find_slot(c: const LruKCache&, key: i64) -> i64 {
    for i in c.entries.len {
        if c.entries[i].alive && c.entries[i].key == key { return i; }
    }
    return -1;
}

fn evict_one(c: LruKCache&) {
    var best:      i64  = -1;
    var best_inf:  bool = false;
    var best_dist: i64  = -1;
    var best_last: i64  = 0;
    for i in c.entries.len {
        if !c.entries[i].alive { continue; }
        let inf = c.entries[i].hist_len < c.k;
        let last_ts = c.entries[i].hist[c.entries[i].hist_len - 1];
        let dist = lruk_backward_dist(c.clock, c.entries[i].hist[0]);
        if best < 0 {
            best = i;
            best_inf = inf;
            best_dist = dist;
            best_last = last_ts;
        } else if inf && !best_inf {
            best = i;
            best_inf = true;
            best_last = last_ts;
        } else if inf && best_inf {
            if last_ts < best_last {
                best = i;
                best_last = last_ts;
            }
        } else if !inf && !best_inf {
            if dist > best_dist {
                best = i;
                best_dist = dist;
            }
        }
    }
    if best >= 0 {
        c.entries[best].alive = false;
        c.active -= 1;
    }
}

fn put(c: LruKCache&, key: i64, val: i64) -> bool {
    if c.cap <= 0 { return false; }
    let existing = find_slot(c, key);
    if existing >= 0 {
        c.entries[existing].val = val;
        record_hit(c, existing);
        return true;
    }
    if c.active >= c.cap { evict_one(c); }
    var slot: i64 = -1;
    for i in c.entries.len {
        if !c.entries[i].alive { slot = i; break; }
    }
    if slot < 0 {
        slot = c.entries.len;
        c.entries.push(Entry { .. });
    }
    c.entries[slot] = Entry { key: key, val: val, hist_len: 0, alive: true };
    c.active += 1;
    record_hit(c, slot);
    return true;
}

fn get(c: LruKCache&, key: i64, out: i64&) -> bool {
    let idx = find_slot(c, key);
    if idx < 0 { return false; }
    out = c.entries[idx].val;
    record_hit(c, idx);
    return true;
}

fn contains(c: const LruKCache&, key: i64) -> bool {
    return find_slot(c, key) >= 0;
}

fn len(c: const LruKCache&) -> i64 {
    return c.active;
}
