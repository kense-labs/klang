// The K standard library: `diag.watchdog` — pure-K worker & reactor liveness
// watchdog (`Watchdog`, heartbeat registration/refresh, expired stall detection)
// with formally verified timeout and remaining-budget invariants.

namespace watchdog;

import std;

root struct Watchdog {
    name_pool:  u8[>..]  = [],
    name_offs:  i64[>..] = [],
    name_lens:  i64[>..] = [],
    timeout_ms: i64[>..] = [],
    last_beat:  i64[>..] = [],
}

fn wd_valid_timeout(ms: i64) -> bool
    ensures valid: result == (1 <= ms && ms <= 86400000)
{
    return 1 <= ms && ms <= 86400000;
}

fn wd_is_expired(now_ms: i64, last_beat_ms: i64, timeout_ms: i64) -> bool
    requires 0 <= now_ms && now_ms <= 4000000000000
    requires 0 <= last_beat_ms && last_beat_ms <= 4000000000000
    requires 1 <= timeout_ms && timeout_ms <= 86400000
    ensures exact: result == (now_ms > last_beat_ms + timeout_ms)
{
    return now_ms > last_beat_ms + timeout_ms;
}

fn wd_remaining_ms(now_ms: i64, last_beat_ms: i64, timeout_ms: i64) -> i64
    requires 0 <= now_ms && now_ms <= 4000000000000
    requires 0 <= last_beat_ms && last_beat_ms <= now_ms
    requires 1 <= timeout_ms && timeout_ms <= 86400000
    ensures bounded: 0 <= result && result <= timeout_ms
{
    let deadline = last_beat_ms + timeout_ms;
    if now_ms >= deadline { return 0; }
    return deadline - now_ms;
}

fn find_task(w: const Watchdog&, name: const u8[:]) -> i64 {
    for i in w.name_offs.len {
        let o = w.name_offs[i];
        if w.name_pool[o..o + w.name_lens[i]] == name { return i; }
    }
    return -1;
}

fn register(w: Watchdog&, name: const u8[:], timeout_ms: i64, now_ms: i64) -> bool {
    if name.len == 0 || !wd_valid_timeout(timeout_ms) || now_ms < 0 || now_ms > 4000000000000 {
        return false;
    }
    let idx = find_task(w, name);
    if idx >= 0 {
        w.timeout_ms[idx] = timeout_ms;
        w.last_beat[idx] = now_ms;
        return true;
    }
    let off = w.name_pool.len;
    w.name_pool.append(name);
    w.name_offs.push(off);
    w.name_lens.push(name.len);
    w.timeout_ms.push(timeout_ms);
    w.last_beat.push(now_ms);
    return true;
}

fn heartbeat(w: Watchdog&, name: const u8[:], now_ms: i64) -> bool {
    if now_ms < 0 || now_ms > 4000000000000 { return false; }
    let idx = find_task(w, name);
    if idx < 0 { return false; }
    w.last_beat[idx] = now_ms;
    return true;
}

fn expired_count(w: const Watchdog&, now_ms: i64) -> i64 {
    if now_ms < 0 || now_ms > 4000000000000 { return 0; }
    var n: i64 = 0;
    for i in w.timeout_ms.len {
        if wd_is_expired(now_ms, w.last_beat[i], w.timeout_ms[i]) { n += 1; }
    }
    return n;
}

fn task_count(w: const Watchdog&) -> i64 {
    return w.timeout_ms.len;
}
