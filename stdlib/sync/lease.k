// The K standard library: `sync.lease` — pure-K Kleppmann fenced lease manager
// with strictly monotonic 64-bit fencing tokens, overflow-safe saturating expirations,
// bounded table capacity, and stale-holder isolation.

namespace lease;

import std;

const I64_MAX_VAL: i64 = 0x7fffffffffffffff;

fn sat_add_ms(now_ms: i64, ttl_ms: i64) -> i64
    requires now_ms >= 0 && ttl_ms >= 0
    ensures non_decreasing: result >= now_ms && result >= ttl_ms
{
    if ttl_ms > I64_MAX_VAL - now_ms { return I64_MAX_VAL; }
    return now_ms + ttl_ms;
}

root struct LeaseTable {
    max_leases: i64       = 0,
    next_token: i64       = 1,
    pool:       u8[>..]   = [],
    k_offs:     i64[>..]  = [],
    k_lens:     i64[>..]  = [],
    o_offs:     i64[>..]  = [],
    o_lens:     i64[>..]  = [],
    tokens:     i64[>..]  = [],
    expires_ms: i64[>..]  = [],
    live:       bool[>..] = [],
    live_count: i64       = 0,
}

fn init(tbl: LeaseTable&, max_leases: i64) -> LeaseTable& {
    tbl.max_leases = if max_leases > 0 { max_leases } else { 0 };
    tbl.next_token = 1;
    tbl.pool.clear();
    tbl.k_offs.clear();
    tbl.k_lens.clear();
    tbl.o_offs.clear();
    tbl.o_lens.clear();
    tbl.tokens.clear();
    tbl.expires_ms.clear();
    tbl.live.clear();
    tbl.live_count = 0;
    return tbl;
}

fn slot_key(tbl: LeaseTable&, i: i64) -> const u8[:] {
    let off = tbl.k_offs[i];
    return tbl.pool[off..off + tbl.k_lens[i]];
}

fn slot_owner(tbl: LeaseTable&, i: i64) -> const u8[:] {
    let off = tbl.o_offs[i];
    return tbl.pool[off..off + tbl.o_lens[i]];
}

fn find_key(tbl: LeaseTable&, key: const u8[:]) -> i64 {
    for i in tbl.live.len {
        if tbl.live[i] && slot_key(tbl, i) == key { return i; }
    }
    return -1;
}

fn alloc_token(tbl: LeaseTable&) -> i64 {
    let tok = tbl.next_token;
    tbl.next_token += 1;
    return tok;
}

// Acquire an exclusive fenced lease on `key` for `owner` with `ttl_ms > 0` at `now_ms >= 0`.
// Returns a strictly increasing fencing token (> 0), or 0 if already held by an unexpired owner or full.
fn acquire(tbl: LeaseTable&, key: const u8[:], owner: const u8[:], ttl_ms: i64, now_ms: i64) -> i64 {
    if key.len == 0 || owner.len == 0 || ttl_ms <= 0 || now_ms < 0 { return 0; }
    let idx = find_key(tbl, key);
    if idx >= 0 {
        if now_ms < tbl.expires_ms[idx] { return 0; }
        // Expired lease: overwrite holder and strictly advance fencing token.
        let tok = alloc_token(tbl);
        let oo = tbl.pool.len;
        tbl.pool.append(owner);
        tbl.o_offs[idx] = oo;
        tbl.o_lens[idx] = owner.len;
        tbl.tokens[idx] = tok;
        tbl.expires_ms[idx] = sat_add_ms(now_ms, ttl_ms);
        return tok;
    }
    // Reclaim any expired slot before enforcing max_leases.
    let _ = reclaim_expired(tbl, now_ms);
    if tbl.live_count >= tbl.max_leases { return 0; }

    let tok = alloc_token(tbl);
    let ko = tbl.pool.len;
    tbl.pool.append(key);
    let oo = tbl.pool.len;
    tbl.pool.append(owner);
    let exp = sat_add_ms(now_ms, ttl_ms);

    for i in tbl.live.len {
        if !tbl.live[i] {
            tbl.k_offs[i] = ko;
            tbl.k_lens[i] = key.len;
            tbl.o_offs[i] = oo;
            tbl.o_lens[i] = owner.len;
            tbl.tokens[i] = tok;
            tbl.expires_ms[i] = exp;
            tbl.live[i] = true;
            tbl.live_count += 1;
            return tok;
        }
    }
    tbl.k_offs.push(ko);
    tbl.k_lens.push(key.len);
    tbl.o_offs.push(oo);
    tbl.o_lens.push(owner.len);
    tbl.tokens.push(tok);
    tbl.expires_ms.push(exp);
    tbl.live.push(true);
    tbl.live_count += 1;
    return tok;
}

// Renew an active lease iff `(owner, token)` matches and the lease has not yet expired.
fn renew(tbl: LeaseTable&, key: const u8[:], owner: const u8[:], token: i64, ttl_ms: i64, now_ms: i64) -> bool {
    if ttl_ms <= 0 || now_ms < 0 || token <= 0 { return false; }
    let idx = find_key(tbl, key);
    if idx < 0 { return false; }
    if now_ms >= tbl.expires_ms[idx] || tbl.tokens[idx] != token || slot_owner(tbl, idx) != owner {
        return false;
    }
    tbl.expires_ms[idx] = sat_add_ms(now_ms, ttl_ms);
    return true;
}

// Release a lease ONLY if `(owner, token)` matches the current holder (fences stale releases).
fn release(tbl: LeaseTable&, key: const u8[:], owner: const u8[:], token: i64) -> bool {
    if token <= 0 { return false; }
    let idx = find_key(tbl, key);
    if idx < 0 || tbl.tokens[idx] != token || slot_owner(tbl, idx) != owner { return false; }
    tbl.live[idx] = false;
    tbl.live_count -= 1;
    return true;
}

// Verify whether `(owner, token)` still holds an unexpired lease on `key` at `now_ms`.
fn verify(tbl: LeaseTable&, key: const u8[:], owner: const u8[:], token: i64, now_ms: i64) -> bool {
    if now_ms < 0 || token <= 0 { return false; }
    let idx = find_key(tbl, key);
    if idx < 0 { return false; }
    return now_ms < tbl.expires_ms[idx] && tbl.tokens[idx] == token && slot_owner(tbl, idx) == owner;
}

// Evict all leases with `now_ms >= expires_ms`. Returns count reclaimed.
fn reclaim_expired(tbl: LeaseTable&, now_ms: i64) -> i64 {
    var n: i64 = 0;
    for i in tbl.live.len {
        if tbl.live[i] && now_ms >= tbl.expires_ms[i] {
            tbl.live[i] = false;
            tbl.live_count -= 1;
            n += 1;
        }
    }
    return n;
}

fn active_count(tbl: LeaseTable&) -> i64 {
    return tbl.live_count;
}
