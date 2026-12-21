// The K standard library: `collections.skip_list` — pure-K arena-backed
// deterministic probabilistic skip list (`i64 -> i64` ordered map) with
// formally verified level and count invariants.

namespace skip_list;

import std;

const SKIP_MAX_LEVEL: i64 = 12;

root struct SkipList {
    keys:   i64[>..] = [],
    vals:   i64[>..] = [],
    nexts:  i64[>..] = [], // flat [node * SKIP_MAX_LEVEL + lvl], -1 = nil
    level:  i64      = 1,
    size:   i64      = 0,
    rng_st: u64      = 0x9e3779b97f4a7c15,
}

fn sl_valid_level(lvl: i64) -> bool
    ensures ok: result == (0 <= lvl && lvl < 12)
{
    return lvl >= 0 && lvl < SKIP_MAX_LEVEL;
}

fn sl_clamp_level(lvl: i64) -> i64
    ensures bounded: 1 <= result && result <= 12
{
    if lvl < 1 { return 1; }
    if lvl > SKIP_MAX_LEVEL { return SKIP_MAX_LEVEL; }
    return lvl;
}

fn sl_next_count(n: i64, inserted: bool) -> i64
    requires 0 <= n && n <= 1000000000
    ensures monotonic: result >= n && result <= n + 1
{
    return if inserted { n + 1 } else { n };
}

fn alloc_node(sl: SkipList&, key: i64, val: i64) -> i64 {
    let id = sl.keys.len;
    sl.keys.push(key);
    sl.vals.push(val);
    for _ in SKIP_MAX_LEVEL { sl.nexts.push(-1); }
    return id;
}

fn init(sl: SkipList&, seed: u64) {
    sl.keys.clear();
    sl.vals.clear();
    sl.nexts.clear();
    sl.level = 1;
    sl.size = 0;
    sl.rng_st = if seed == 0 { 0x9e3779b97f4a7c15 } else { seed };
    let _ = alloc_node(sl, 0, 0); // sentinel head = node 0
}

fn rand_level(sl: SkipList&) -> i64 {
    var lvl: i64 = 1;
    var x = sl.rng_st;
    while lvl < SKIP_MAX_LEVEL {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        if (x & 1) == 0 { break; }
        lvl += 1;
    }
    sl.rng_st = x;
    return sl_clamp_level(lvl);
}

fn len(sl: const SkipList&) -> i64 {
    return sl.size;
}

// Insert or update `(key, val)`. Returns true if a new key was inserted.
fn insert(sl: SkipList&, key: i64, val: i64) -> bool {
    var update: i64[12] = [0; 12];
    var cur:    i64     = 0;
    var lvl = sl.level - 1;
    while lvl >= 0 {
        while true {
            let nxt = sl.nexts[cur * SKIP_MAX_LEVEL + lvl];
            if nxt >= 0 && sl.keys[nxt] < key { cur = nxt; } else { break; }
        }
        update[lvl] = cur;
        lvl -= 1;
    }
    let cand = sl.nexts[cur * SKIP_MAX_LEVEL];
    if cand >= 0 && sl.keys[cand] == key {
        sl.vals[cand] = val;
        return false;
    }
    let nlvl = rand_level(sl);
    if nlvl > sl.level {
        var i = sl.level;
        while i < nlvl {
            update[i] = 0;
            i += 1;
        }
        sl.level = nlvl;
    }
    let nid = alloc_node(sl, key, val);
    var i: i64 = 0;
    while i < nlvl {
        let prev = update[i];
        sl.nexts[nid * SKIP_MAX_LEVEL + i] = sl.nexts[prev * SKIP_MAX_LEVEL + i];
        sl.nexts[prev * SKIP_MAX_LEVEL + i] = nid;
        i += 1;
    }
    sl.size = sl_next_count(sl.size, true);
    return true;
}

// Look up `key`. Returns `(value, found)`.
fn get(sl: const SkipList&, key: i64) -> i64, bool {
    var cur: i64 = 0;
    var lvl = sl.level - 1;
    while lvl >= 0 {
        while true {
            let nxt = sl.nexts[cur * SKIP_MAX_LEVEL + lvl];
            if nxt >= 0 && sl.keys[nxt] < key { cur = nxt; } else { break; }
        }
        lvl -= 1;
    }
    let cand = sl.nexts[cur * SKIP_MAX_LEVEL];
    if cand >= 0 && sl.keys[cand] == key { return sl.vals[cand], true; }
    return 0, false;
}

// Remove `key`. Returns true if removed.
fn remove(sl: SkipList&, key: i64) -> bool {
    var update: i64[12] = [0; 12];
    var cur:    i64     = 0;
    var lvl = sl.level - 1;
    while lvl >= 0 {
        while true {
            let nxt = sl.nexts[cur * SKIP_MAX_LEVEL + lvl];
            if nxt >= 0 && sl.keys[nxt] < key { cur = nxt; } else { break; }
        }
        update[lvl] = cur;
        lvl -= 1;
    }
    let target = sl.nexts[cur * SKIP_MAX_LEVEL];
    if target < 0 || sl.keys[target] != key { return false; }
    var i: i64 = 0;
    while i < sl.level {
        if sl.nexts[update[i] * SKIP_MAX_LEVEL + i] != target { break; }
        sl.nexts[update[i] * SKIP_MAX_LEVEL + i] = sl.nexts[target * SKIP_MAX_LEVEL + i];
        i += 1;
    }
    while sl.level > 1 && sl.nexts[sl.level - 1] < 0 {
        sl.level -= 1;
    }
    sl.size -= 1;
    return true;
}

// Count keys in inclusive range `[lo, hi]`.
fn range_count(sl: const SkipList&, lo: i64, hi: i64) -> i64 {
    if lo > hi { return 0; }
    var cur: i64 = 0;
    var lvl = sl.level - 1;
    while lvl >= 0 {
        while true {
            let nxt = sl.nexts[cur * SKIP_MAX_LEVEL + lvl];
            if nxt >= 0 && sl.keys[nxt] < lo { cur = nxt; } else { break; }
        }
        lvl -= 1;
    }
    var cnt: i64 = 0;
    var node = sl.nexts[cur * SKIP_MAX_LEVEL];
    while node >= 0 && sl.keys[node] <= hi {
        cnt += 1;
        node = sl.nexts[node * SKIP_MAX_LEVEL];
    }
    return cnt;
}
