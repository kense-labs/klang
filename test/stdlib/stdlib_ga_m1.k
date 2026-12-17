import std;
import os;
import net;
import tls;
import sync;
import time;
import time.tz;
import fmt;
import context;
import http.pool;

fn test_condvar_and_sync_edges() {
    var mu = sync::mutex_new();
    var cv = sync::cond_new();
    sync::mutex_lock(mu);
    let woken = sync::cond_timedwait_ms(cv, mu, 2);
    assert(!woken);
    sync::cond_signal(cv);
    sync::cond_broadcast(cv);
    sync::mutex_unlock(mu);
    sync::cond_free(cv);
    sync::mutex_free(mu);

    var sem = sync::sem_new(0, 2);
    assert(!sync::sem_acquire(sem, 0));
    assert(!sync::sem_acquire(sem, 3));
    assert(sync::sem_release(sem));
    assert(sync::sem_acquire(sem, 100));
    sync::sem_free(sem);
    print("sync_condvar: ok");
}

fn test_exact_parse_f64() {
    let f1, ok1 = fmt::parse_f64("0.1");
    assert(ok1 && f1 == 0.1);
    let f2, ok2 = fmt::parse_f64("0.3");
    assert(ok2 && f2 == 0.3);
    let f3, ok3 = fmt::parse_f64("3.141592653589793");
    assert(ok3 && f3 == 3.141592653589793);
    let f4, ok4 = fmt::parse_f64("1.7976931348623157e308");
    assert(ok4 && f4 > 1.79e308);
    let f5, ok5 = fmt::parse_f64("2.2250738585072014e-308");
    assert(ok5 && f5 > 0.0 && f5 < 3e-308);
    let f6, ok6 = fmt::parse_f64("0.0");
    let f7, ok7 = fmt::parse_f64("-0.0");
    let f8, ok8 = fmt::parse_f64("1e-400");
    let f9, ok9 = fmt::parse_f64("-1e-400");
    assert(ok6 && f6 == 0.0 && ok7 && f7 == 0.0 && ok8 && f8 == 0.0 && ok9 && f9 == 0.0);
    // >19 significant digits (integer & fractional truncation paths) and large >22 exponent loops
    let f10, ok10 = fmt::parse_f64("12345678901234567890123.0");
    let f11, ok11 = fmt::parse_f64("0.00012345678901234567890123");
    let f12, ok12 = fmt::parse_f64("1.5e+50");
    let f13, ok13 = fmt::parse_f64("1.5e-50");
    assert(ok10 && f10 > 1.23e22 && ok11 && f11 > 1.23e-4 && ok12 && f12 > 1e50 && ok13 && f13 > 0.0);
    // Overflow rejection
    let _, ov = fmt::parse_f64("1e309");
    assert(!ov);
    print("parse_f64_exact: ok");
}

fn test_tz_builtin() {
    var loc = tz::Location { .. };
    assert(tz::lookup_builtin("Etc/UTC", loc) && tz::lookup_builtin("Etc/GMT", loc));
    assert(tz::lookup_builtin("Asia/Shanghai", loc));
    let o8, _ = tz::offset_at(loc, 0);
    assert(o8 == 8 * 3600);
    assert(tz::lookup_builtin("Asia/Hong_Kong", loc));
    assert(tz::lookup_builtin("Asia/Singapore", loc));
    assert(tz::lookup_builtin("Asia/Tokyo", loc));
    assert(tz::lookup_builtin("Asia/Seoul", loc));
    assert(tz::lookup_builtin("Asia/Kolkata", loc));
    let oi, _ = tz::offset_at(loc, 0);
    assert(oi == 5 * 3600 + 1800);
    assert(tz::lookup_builtin("Asia/Dubai", loc));
    assert(tz::lookup_builtin("Asia/Bangkok", loc));
    assert(tz::lookup_builtin("Europe/Moscow", loc));
    assert(tz::lookup_builtin("Africa/Johannesburg", loc));
    assert(tz::lookup_builtin("America/Sao_Paulo", loc));
    assert(tz::lookup_builtin("Pacific/Honolulu", loc));
    assert(!tz::lookup_builtin("Mars/Olympus", loc));
    print("tz_builtin: ok");
}

fn test_context_and_trace() {
    var root = context::Context { .. };
    context::background(root);
    assert(!context::is_done(root) && context::err(root) == context::ERR_NONE);
    let _, has_dl0 = context::remaining_ms(root);
    assert(!has_dl0);

    // Value attachment, inheritance, and shadowing
    context::with_value(root, "tenant", "acme");
    context::with_value(root, "req_id", "r-1");
    var c1 = context::Context { .. };
    context::with_timeout(root, 5000, c1);
    context::with_value(c1, "req_id", "r-2");
    var out: u8[>..] = [];
    assert(context::get_value(c1, "tenant", out) && out[..] == "acme");
    out.clear();
    assert(context::get_value(c1, "req_id", out) && out[..] == "r-2");
    assert(!context::get_value(c1, "missing", out));
    let rem1, ok_r1 = context::remaining_ms(c1);
    assert(ok_r1 && rem1 > 0 && rem1 <= 5000);

    // Parent deadline tightening (looser child deadline must NOT override tighter parent deadline)
    var c2 = context::Context { .. };
    context::with_deadline(c1, c1.deadline_ns + 999999999, c2);
    assert(c2.deadline_ns == c1.deadline_ns);
    // Cascading cancel from c1 -> c2
    var c3 = context::Context { .. };
    context::with_cancel(c2, c3);
    assert(!context::is_done(c3));
    context::cancel_ctx(c1);
    assert(context::err(c1) == context::ERR_CANCELED);
    assert(context::err(c2) == context::ERR_CANCELED);
    assert(context::is_done(c3) && context::err(c3) == context::ERR_CANCELED);
    context::free_ctx(c3);
    context::free_ctx(c2);
    context::free_ctx(c1);

    // Deep nesting (> MAX_ANCESTORS = 8) to exercise ancestor cap safely
    var chain_a = context::Context { .. };
    var chain_b = context::Context { .. };
    context::with_cancel(root, chain_a);
    for _ in 10 {
        context::with_cancel(chain_a, chain_b);
        context::with_cancel(chain_b, chain_a);
    }
    assert(chain_a.anc_len == context::MAX_ANCESTORS);
    context::free_ctx(chain_b);
    context::free_ctx(chain_a);

    // Immediate/negative timeout expiration
    var c_exp = context::Context { .. };
    context::with_timeout(root, -5, c_exp);
    sleep_ms(1);
    assert(context::is_done(c_exp) && context::err(c_exp) == context::ERR_DEADLINE);
    let rem_exp, ok_re = context::remaining_ms(c_exp);
    assert(ok_re && rem_exp == 0);
    context::free_ctx(c_exp);
    context::free_ctx(root);

    // W3C Trace Context (`traceparent`)
    let tc_root, ok_tr = context::new_root_trace(true);
    assert(ok_tr && tc_root.flags == 1);
    let tc_uns, ok_tu = context::new_root_trace(false);
    assert(ok_tu && tc_uns.flags == 0);
    let tc_child, ok_ch = context::child_span(tc_root);
    assert(ok_ch && tc_child.trace_id[..] == tc_root.trace_id[..]);

    var tp: u8[>..] = [];
    context::format_traceparent(tc_root, tp);
    assert(tp.len == 55);
    var parsed = context::TraceContext { .. };
    assert(context::parse_traceparent(tp[..], parsed));
    assert(parsed.trace_id[..] == tc_root.trace_id[..] && parsed.span_id[..] == tc_root.span_id[..] && parsed.flags == 1);

    // Reject malformed W3C traceparents (bad length, version ff, bad hex, all-zero trace_id/span_id)
    assert(!context::parse_traceparent("short", parsed));
    assert(!context::parse_traceparent("ff-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01", parsed));
    assert(!context::parse_traceparent("00-4bf92f3577b34da6a3ce929d0e0e473Z-00f067aa0ba902b7-01", parsed));
    assert(!context::parse_traceparent("00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902bZ-01", parsed));
    assert(!context::parse_traceparent("00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-0Z", parsed));
    assert(!context::parse_traceparent("00-00000000000000000000000000000000-00f067aa0ba902b7-01", parsed));
    assert(!context::parse_traceparent("00-4bf92f3577b34da6a3ce929d0e0e4736-0000000000000000-01", parsed));
    print("context: ok");
}

fn test_http_pool() {
    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let port = net::local_port(lst);
    assert(port > 0);

    var p = http_pool::Pool { .. };
    // Clamping defaults
    http_pool::pool_init(p, 0, 99, 0);
    assert(p.max_total == 1 && p.max_per_host == 1 && p.idle_ttl_ms == 1);
    http_pool::pool_init(p, 3, 2, 5000);

    // Reject invalid release (sock <= 0)
    var bad_s: i64 = 0;
    var tc = tls::Conn { .. };
    assert(!http_pool::pool_release(p, false, "127.0.0.1", port, bad_s, tc));

    // Open 3 real loopback pairs; pool max_per_host=2 accepts 2 and closes the 3rd
    var c1 = net::connect_tcp("127.0.0.1", port, 2000);
    let s1 = net::accept(lst, 2000);
    var c2 = net::connect_tcp("127.0.0.1", port, 2000);
    let s2 = net::accept(lst, 2000);
    var c3 = net::connect_tcp("127.0.0.1", port, 2000);
    let s3 = net::accept(lst, 2000);
    assert(c1 > 0 && s1 > 0 && c2 > 0 && s2 > 0 && c3 > 0 && s3 > 0);

    let orig_c1 = c1;
    let orig_c2 = c2;
    assert(http_pool::pool_release(p, false, "127.0.0.1", port, c1, tc));
    assert(c1 == 0 && http_pool::pool_len(p) == 1);
    assert(http_pool::pool_release(p, false, "127.0.0.1", port, c2, tc));
    assert(http_pool::pool_host_len(p, false, "127.0.0.1", port) == 2);
    // 3rd exceeds max_per_host=2 -> rejected & closed
    assert(!http_pool::pool_release(p, false, "127.0.0.1", port, c3, tc));
    assert(c3 == 0 && http_pool::pool_len(p) == 2);

    // Miss on different host/port
    var acq: i64 = 0;
    assert(!http_pool::pool_acquire(p, false, "other.local", port, acq, tc));

    // Close server side s2 so pooled c2 becomes peer-EOF (poll_read != 0) -> LIFO skips dead c2, returns live c1!
    net::close(s2);
    sleep_ms(5);
    assert(http_pool::pool_acquire(p, false, "127.0.0.1", port, acq, tc));
    assert(acq == orig_c1 && http_pool::pool_len(p) == 0);
    // Verify reused socket works end-to-end
    assert(net::write(acq, "ping") == 4);
    var rbuf: u8[>..] = [];
    assert(net::read(s1, rbuf, 4) == 4 && rbuf[..] == "ping");

    // Test idle TTL expiration inside pool_acquire and pool_evict_expired
    http_pool::pool_init(p, 4, 4, 8);
    assert(http_pool::pool_release(p, false, "127.0.0.1", port, acq, tc));
    sleep_ms(15);
    assert(!http_pool::pool_acquire(p, false, "127.0.0.1", port, acq, tc));

    // Open fresh pair for pool_evict_expired + pool_close_all
    var c4 = net::connect_tcp("127.0.0.1", port, 2000);
    let s4 = net::accept(lst, 2000);
    assert(http_pool::pool_release(p, false, "127.0.0.1", port, c4, tc));
    assert(http_pool::pool_evict_expired(p) == 0);
    sleep_ms(15);
    assert(http_pool::pool_evict_expired(p) == 1 && http_pool::pool_len(p) == 0);

    var c5 = net::connect_tcp("127.0.0.1", port, 2000);
    let s5 = net::accept(lst, 2000);
    var tc5 = tls::client_open(c5, "localhost", "", "", "", false);
    http_pool::pool_init(p, 4, 4, 5000);
    if tls::conn_valid(tc5) {
        assert(http_pool::pool_release(p, true, "127.0.0.1", port, c5, tc5));
        assert(http_pool::pool_host_len(p, true, "127.0.0.1", port) == 1);
    } else {
        assert(http_pool::pool_release(p, false, "127.0.0.1", port, c5, tc5));
    }
    http_pool::pool_close_all(p);
    assert(http_pool::pool_len(p) == 0);

    net::close(s1);
    net::close(s3);
    net::close(s4);
    net::close(s5);
    net::close(lst);
    print("http_pool: ok");
}

fn main() {
    test_condvar_and_sync_edges();
    test_exact_parse_f64();
    test_tz_builtin();
    test_context_and_trace();
    test_http_pool();
}
