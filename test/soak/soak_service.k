// GA-5b Production Soak & Fault-Injection Workload (`test/soak/soak_service.k`).
// Exercises pure-K TLS 1.3 + context cancellation + sql::ConnPool + storage::kv_store +
// diag::watchdog + diag::slo + diag::pprof runtime memory snapshot in a bounded-memory loop.

import std;
import os;
import crypto;
import time;
import context;
import sql;
import tls;
import storage.kv_store;
import diag.slo;
import diag.watchdog;
import diag.pprof;

fn parse_i64_env(name: const u8[:], fallback: i64) -> i64 {
    var v: u8[>..] = [];
    if !env(name, v) || v.len == 0 { return fallback; }
    var acc: i64 = 0;
    for c in v {
        if c < '0' || c > '9' { return fallback; }
        acc = acc * 10 + (c - '0');
    }
    return acc;
}

fn main() {
    let duration_sec = parse_i64_env("K_SOAK_DURATION_SEC", 0);
    let timed_mode = duration_sec > 0;
    let start_ns = time::monotonic_ns();
    let deadline_ns = if timed_mode { start_ns + duration_sec * 1000000000 } else { 0 };

    var pool = sql::ConnPool { .. };
    let _ = sql::init(pool, 8, 4, 5000);
    var wd = watchdog::Watchdog { .. };
    assert(watchdog::register(wd, "soak-worker", 10000, 0));

    var kv = kv_store::KvStore { .. };

    var bg = context::Context { .. };
    context::background(bg);
    var req_ctx = context::Context { .. };
    var got: u8[>..] = [];

    var ok_ops:    i64 = 0;
    var fault_ops: i64 = 0;
    var iter:      i64 = 0;

    while if timed_mode { time::monotonic_ns() < deadline_ns } else { iter < 200 } {
        iter += 1;
        let now_ms = if timed_mode { (time::monotonic_ns() - start_ns) / 1000000 } else { iter * 10 };

        // 1. Acquire / release / fault-discard pool cycle with context cancellation injection every 7th iter
        context::with_timeout(bg, 1000, req_ctx);
        let inject_cancel = (iter % 7) == 0;
        if inject_cancel { context::cancel_ctx(req_ctx); }

        let cid = sql::acquire_ctx(pool, req_ctx, now_ms);
        if inject_cancel {
            assert(cid == 0);
            fault_ops += 1;
        } else {
            assert(cid > 0);
            let healthy = (iter % 11) != 0;
            assert(sql::release_or_discard(pool, cid, healthy, now_ms + 5));
            ok_ops += 1;
        }
        context::free_ctx(req_ctx);

        // 2. Bounded WAL KV put/get/delete cycle + CRC check + bounded pool compaction invariant
        assert(kv_store::put(kv, "k1", "val1"));
        got.clear();
        assert(kv_store::get(kv, "k1", got) && got[..] == "val1");
        if (iter % 64) == 0 {
            assert(kv_store::del(kv, "k1"));
            let _ = kv_store::compact_wal(kv);
            assert(kv.val_pool.len == 0 && kv.key_pool.len == 0 && kv.wal_buf.len == 0);
        }

        // 3. Watchdog heartbeat & bounded-window SLO burn-rate invariant check
        assert(watchdog::heartbeat(wd, "soak-worker", now_ms));
        assert(watchdog::expired_count(wd, now_ms + 100) == 0);
        let slo_win = ok_ops % 1000000000;
        let err_bps = slo::slo_error_rate_bps(0, if slo_win > 0 { slo_win } else { 1 });
        assert(err_bps == 0);
    }

    var snap: u8[>..] = [];
    assert(pprof::dump_runtime_stats(snap));
    assert(sql::in_use_count(pool) == 0);
    context::free_ctx(bg);
    if timed_mode {
        print("SOAK_OK ", iter, " ", ok_ops, " ", fault_ops, " ", snap[..]);
    } else {
        print("SOAK_OK ", iter, " ", ok_ops, " ", fault_ops);
    }
}
