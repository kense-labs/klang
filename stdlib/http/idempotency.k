// The K standard library: `http.idempotency` — pure-K HTTP Idempotency-Key
// store (RFC draft-ietf-httpapi-idempotency-key-header) with SHA-256 request
// fingerprinting, in-flight lock detection, conflict rejection, and TTL expiry.

namespace idempotency;

import std;
import crypto;

const STATE_MISS:      i64 = 0;
const STATE_IN_FLIGHT: i64 = 1;
const STATE_COMPLETED: i64 = 2;
const STATE_CONFLICT:  i64 = 3;

root struct Store {
    key_pool:   u8[>..]  = [],
    key_offs:   i64[>..] = [],
    key_lens:   i64[>..] = [],
    req_hashes: u8[>..]  = [], // 32 bytes per entry
    resp_pool:  u8[>..]  = [],
    resp_offs:  i64[>..] = [],
    resp_lens:  i64[>..] = [],
    statuses:   i32[>..] = [],
    states:     i64[>..] = [],
    expires_at: i64[>..] = [],
}

fn idem_valid_state(s: i64) -> bool
    ensures valid: result == (STATE_MISS <= s && s <= STATE_CONFLICT)
{
    return STATE_MISS <= s && s <= STATE_CONFLICT;
}

fn idem_key_len_ok(n: i64) -> bool
    ensures valid: result == (1 <= n && n <= 255)
{
    return 1 <= n && n <= 255;
}

fn idem_is_expired(now_sec: i64, expires_at: i64) -> bool
    requires 0 <= now_sec && now_sec <= 4000000000
    requires 0 <= expires_at && expires_at <= 4000000000
    ensures exact: result == (now_sec >= expires_at)
{
    return now_sec >= expires_at;
}

fn find_key(s: const Store&, key: const u8[:]) -> i64 {
    for i in s.key_offs.len {
        let o = s.key_offs[i];
        if s.key_pool[o..o + s.key_lens[i]] == key { return i; }
    }
    return -1;
}

// Begin an idempotent operation.
// Returns STATE_MISS (acquired in-flight lock), STATE_IN_FLIGHT (concurrent duplicate),
// STATE_COMPLETED (replays cached status & body), or STATE_CONFLICT (same key, different payload).
fn begin(s: Store&, key: const u8[:], req_body: const u8[:], now_sec: i64, ttl_sec: i64,
         cached_status_out: i32&, cached_body_out: u8[>..]&) -> i64 {
    cached_status_out = 0;
    cached_body_out.clear();
    if !idem_key_len_ok(key.len) || ttl_sec <= 0 || now_sec < 0 || now_sec > 3900000000 || ttl_sec > 86400000 {
        return STATE_CONFLICT;
    }
    let fp = crypto::sha256(req_body);
    let idx = find_key(s, key);
    if idx >= 0 {
        if !idem_is_expired(now_sec, s.expires_at[idx]) {
            let hoff = idx * 32;
            if !ct_eq(fp[..], s.req_hashes[hoff..hoff + 32]) { return STATE_CONFLICT; }
            if s.states[idx] == STATE_IN_FLIGHT { return STATE_IN_FLIGHT; }
            cached_status_out = s.statuses[idx];
            let ro = s.resp_offs[idx];
            let rl = s.resp_lens[idx];
            if rl > 0 { cached_body_out.append(s.resp_pool[ro..ro + rl]); }
            return STATE_COMPLETED;
        }
        // Expired slot: recycle in place (preserving resp_offs/resp_lens for in-place reuse)
        let hoff = idx * 32;
        for i in 32 { s.req_hashes[hoff + i] = fp[i]; }
        s.states[idx] = STATE_IN_FLIGHT;
        s.expires_at[idx] = now_sec + ttl_sec;
        s.statuses[idx] = 0;
        return STATE_MISS;
    }
    let koff = s.key_pool.len;
    s.key_pool.append(key);
    s.key_offs.push(koff);
    s.key_lens.push(key.len);
    s.req_hashes.append(fp[..]);
    s.resp_offs.push(0);
    s.resp_lens.push(0);
    s.statuses.push(0);
    s.states.push(STATE_IN_FLIGHT);
    s.expires_at.push(now_sec + ttl_sec);
    return STATE_MISS;
}

fn complete(s: Store&, key: const u8[:], http_status: i32, resp_body: const u8[:]) -> bool {
    let idx = find_key(s, key);
    if idx < 0 || s.states[idx] != STATE_IN_FLIGHT { return false; }
    if resp_body.len <= s.resp_lens[idx] {
        let ro = s.resp_offs[idx];
        for j in resp_body.len { s.resp_pool[ro + j] = resp_body[j]; }
        s.resp_lens[idx] = resp_body.len;
    } else {
        let ro = s.resp_pool.len;
        s.resp_pool.append(resp_body);
        s.resp_offs[idx] = ro;
        s.resp_lens[idx] = resp_body.len;
    }
    s.statuses[idx] = http_status;
    s.states[idx] = STATE_COMPLETED;
    return true;
}

fn entry_count(s: const Store&) -> i64 {
    return s.key_offs.len;
}
