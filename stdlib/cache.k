// The K standard library: `cache` — bounded TTL + byte-quota LRU cache (`TtlCache`)
// and zero-latency OS Condvar-backed `Singleflight` request coalescing for stampede protection.

namespace cache;

import std;
import sync;
import time;

struct CacheEntry {
    k_off:      i64  = 0,
    k_len:      i64  = 0,
    v_off:      i64  = 0,
    v_len:      i64  = 0,
    expires_ns: i64  = 0,
    last_used:  i64  = 0,
    alive:      bool = false,
}

root struct TtlCache {
    max_entries: i64             = 256,
    max_bytes:   i64             = 1048576,
    active:      i64             = 0,
    bytes_used:  i64             = 0,
    clock_tick:  i64             = 0,
    hits:        i64             = 0,
    misses:      i64             = 0,
    evictions:   i64             = 0,
    pool:        u8[>..]         = [],
    entries:     CacheEntry[>..] = [],
}

fn cache_clamp_limit(n: i64) -> i64
    ensures at_least_one: result >= 1 && (n < 1 || result == n)
{
    return if n < 1 { 1 } else { n };
}

fn cache_init(c: TtlCache&, max_entries: i64 = 256, max_bytes: i64 = 1048576) {
    c.max_entries = cache_clamp_limit(max_entries);
    c.max_bytes = cache_clamp_limit(max_bytes);
    cache_clear(c);
}

fn cache_clear(c: TtlCache&) {
    c.active = 0;
    c.bytes_used = 0;
    c.clock_tick = 0;
    c.hits = 0;
    c.misses = 0;
    c.evictions = 0;
    c.pool.clear();
    c.entries.clear();
}

fn cache_fits_budget(key_len: i64, val_len: i64, max_bytes: i64) -> bool
    requires 0 <= key_len && key_len <= 1000000000 && 0 <= val_len && val_len <= 1000000000 && 1 <= max_bytes && max_bytes <= 1000000000
    ensures fits: result == (key_len > 0 && key_len + val_len <= max_bytes)
{
    return key_len > 0 && key_len + val_len <= max_bytes;
}

fn cache_need_evict(active: i64, max_entries: i64, bytes_used: i64, need: i64, max_bytes: i64) -> bool
    requires 0 <= bytes_used && bytes_used <= 1000000000 && 0 <= need && need <= 1000000000
    ensures exact: result == (active >= max_entries || bytes_used + need > max_bytes)
{
    return active >= max_entries || bytes_used + need > max_bytes;
}

fn cache_len(c: TtlCache&) -> i64 { return c.active; }
fn cache_bytes(c: TtlCache&) -> i64 { return c.bytes_used; }

fn find_key(c: TtlCache&, key: const u8[:]) -> i64 {
    for i in c.entries.len {
        let e = c.entries[i];
        if e.alive && c.pool[e.k_off..e.k_off + e.k_len] == key { return i; }
    }
    return -1;
}

fn drop_entry(c: TtlCache&, idx: i64) {
    let e = c.entries[idx];
    c.entries[idx].alive = false;
    c.active -= 1;
    c.bytes_used -= e.k_len + e.v_len;
    if c.active == 0 {
        c.entries.clear();
        c.pool.clear();
    }
}

fn compact_cache(c: TtlCache&) {
    var new_pool:    u8[>..]         = [];
    var new_entries: CacheEntry[>..] = [];
    for i in c.entries.len {
        let e = c.entries[i];
        if e.alive {
            let ko = new_pool.len;
            new_pool.append(c.pool[e.k_off..e.k_off + e.k_len]);
            let vo = new_pool.len;
            new_pool.append(c.pool[e.v_off..e.v_off + e.v_len]);
            new_entries.push(CacheEntry {
                k_off:      ko,
                k_len:      e.k_len,
                v_off:      vo,
                v_len:      e.v_len,
                expires_ns: e.expires_ns,
                last_used:  e.last_used,
                alive:      true,
            });
        }
    }
    c.pool.clear();
    c.pool.append(new_pool[..]);
    c.entries.clear();
    for i in new_entries.len { c.entries.push(new_entries[i]); }
}

// Evict all entries whose TTL has expired. Returns number of entries evicted.
fn cache_evict_expired(c: TtlCache&) -> i64 {
    let now = time::monotonic_ns();
    var removed: i64 = 0;
    for i in c.entries.len {
        if c.entries[i].alive && c.entries[i].expires_ns > 0 && now >= c.entries[i].expires_ns {
            drop_entry(c, i);
            removed += 1;
            if c.active == 0 { break; }
        }
    }
    return removed;
}

fn evict_one_lru(c: TtlCache&) {
    var best: i64 = -1;
    for i in c.entries.len {
        if c.entries[i].alive {
            if best < 0 || c.entries[i].last_used < c.entries[best].last_used { best = i; }
        }
    }
    if best >= 0 {
        drop_entry(c, best);
        c.evictions += 1;
    }
}

// Insert or update `(key, val)` with `ttl_ms` (`<= 0` means no TTL expiration).
// Enforces `max_entries` and `max_bytes` strictly by evicting expired then LRU entries.
fn cache_put(c: TtlCache&, key: const u8[:], val: const u8[:], ttl_ms: i64 = 0) -> bool {
    let need = key.len + val.len;
    if !cache_fits_budget(key.len, val.len, c.max_bytes) { return false; }
    let _ = cache_evict_expired(c);
    let existing = find_key(c, key);
    if existing >= 0 { drop_entry(c, existing); }
    while cache_need_evict(c.active, c.max_entries, c.bytes_used, need, c.max_bytes) {
        evict_one_lru(c);
    }
    if c.pool.len > c.max_bytes * 2 || c.entries.len > c.max_entries * 2 {
        compact_cache(c);
    }
    c.clock_tick += 1;
    let exp = if ttl_ms > 0 { time::monotonic_ns() + ttl_ms * 1000000 } else { 0 };
    let ko = c.pool.len;
    c.pool.append(key);
    let vo = c.pool.len;
    c.pool.append(val);
    c.entries.push(CacheEntry {
        k_off:      ko,
        k_len:      key.len,
        v_off:      vo,
        v_len:      val.len,
        expires_ns: exp,
        last_used:  c.clock_tick,
        alive:      true,
    });
    c.active += 1;
    c.bytes_used += need;
    return true;
}

// Look up `key`; appends cached value to `out`, refreshes LRU recency, and tracks hits/misses.
fn cache_get(c: TtlCache&, key: const u8[:], out: u8[>..]&) -> bool {
    let idx = find_key(c, key);
    if idx < 0 {
        c.misses += 1;
        return false;
    }
    let e = c.entries[idx];
    if e.expires_ns > 0 && time::monotonic_ns() >= e.expires_ns {
        drop_entry(c, idx);
        c.misses += 1;
        return false;
    }
    c.clock_tick += 1;
    c.entries[idx].last_used = c.clock_tick;
    c.hits += 1;
    out.append(c.pool[e.v_off..e.v_off + e.v_len]);
    return true;
}

fn cache_delete(c: TtlCache&, key: const u8[:]) -> bool {
    let idx = find_key(c, key);
    if idx < 0 { return false; }
    drop_entry(c, idx);
    return true;
}

// Fluent UFCS API on `TtlCache&`
fn init(c: TtlCache&, max_entries: i64 = 256, max_bytes: i64 = 1048576) -> TtlCache& {
    cache_init(c, max_entries, max_bytes);
    return c;
}

fn clear(c: TtlCache&) -> TtlCache& {
    cache_clear(c);
    return c;
}

fn set(c: TtlCache&, key: const u8[:], val: const u8[:], ttl_ms: i64 = 0) -> TtlCache& {
    let _ = cache_put(c, key, val, ttl_ms);
    return c;
}

fn get(c: TtlCache&, key: const u8[:], out: u8[>..]&) -> bool { return cache_get(c, key, out); }
fn del(c: TtlCache&, key: const u8[:]) -> bool { return cache_delete(c, key); }
fn evict_expired(c: TtlCache&) -> i64 { return cache_evict_expired(c); }
fn count(c: TtlCache&) -> i64 { return cache_len(c); }
fn bytes(c: TtlCache&) -> i64 { return cache_bytes(c); }

// ============================================================================
// Singleflight — Zero-Latency OS Condvar Request Coalescer (Cache-Stampede Guard)
// ============================================================================
// State machine: 0=idle, 1=in_flight, 2=done.
// Exactly ONE concurrent caller becomes leader (`sf_enter` returns true), performs the
// upstream load, and calls `sf_complete(sf, ok)` to wake all coalesced followers via broadcast.
struct Singleflight {
    mu:    sync::Mutex     = sync::Mutex { .. },
    cv:    sync::Condvar   = sync::Condvar { .. },
    state: sync::AtomicI64 = sync::AtomicI64 { .. },
    ok:    sync::AtomicI64 = sync::AtomicI64 { .. },
}

fn sf_new() -> Singleflight {
    return Singleflight {
        mu:    sync::mutex_new(),
        cv:    sync::cond_new(),
        state: sync::atomic_i64_new(0),
        ok:    sync::atomic_i64_new(0),
    };
}

// Enter a coalesced flight. Returns `true` for the single leader that must call `sf_complete`.
// Followers block with zero polling on OS Condvar until the leader completes and then return `false`.
fn sf_enter(sf: Singleflight) -> bool {
    sync::mutex_lock(sf.mu);
    let cur = sync::atomic_i64_load(sf.state);
    if cur == 0 {
        sync::atomic_i64_store(sf.state, 1);
        sync::mutex_unlock(sf.mu);
        return true;
    }
    while sync::atomic_i64_load(sf.state) == 1 {
        sync::cond_wait(sf.cv, sf.mu);
    }
    sync::mutex_unlock(sf.mu);
    return false;
}

fn sf_complete(sf: Singleflight, succeeded: bool) {
    sync::mutex_lock(sf.mu);
    sync::atomic_i64_store(sf.ok, if succeeded { 1 } else { 0 });
    sync::atomic_i64_store(sf.state, 2);
    sync::cond_broadcast(sf.cv);
    sync::mutex_unlock(sf.mu);
}

fn sf_last_ok(sf: Singleflight) -> bool {
    return sync::atomic_i64_load(sf.ok) != 0;
}

fn sf_reset(sf: Singleflight) {
    sync::mutex_lock(sf.mu);
    sync::atomic_i64_store(sf.state, 0);
    sync::atomic_i64_store(sf.ok, 0);
    sync::mutex_unlock(sf.mu);
}

fn sf_free(sf: Singleflight&) {
    sync::cond_free(sf.cv);
    sync::mutex_free(sf.mu);
    sync::atomic_i64_free(sf.state);
    sync::atomic_i64_free(sf.ok);
}
