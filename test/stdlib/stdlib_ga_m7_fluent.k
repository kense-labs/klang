// Enterprise GA M7 (Wave 18) E2E test suite:
// Fluent UFCS chaining APIs + sticky-error monotonicity across
// `http.cors`, `encoding.multipart`, `cache`, `resilience`, and `errors`.

import std;
import http.cors;
import encoding.multipart;
import cache;
import resilience;
import errors;

fn test_cors_fluent() {
    var p = cors::CorsPolicy { .. };
    var d = cors::CorsDecision { .. };
    var hdrs: u8[>..] = [];

    assert(p.reset()
        .any_origin(false)
        .credentials(true)
        .max_age(300)
        .origin("https://ui.klang.dev")
        .method("GET")
        .method("POST")
        .header("Authorization")
        .expose("X-Trace-Id")
        .is_valid());

    assert(p.check("https://ui.klang.dev", "POST", "authorization", true, d));
    d.write_headers(hdrs);
    assert(hdrs[..] == "Access-Control-Allow-Origin: https://ui.klang.dev\r\nVary: Origin\r\nAccess-Control-Allow-Credentials: true\r\nAccess-Control-Allow-Methods: GET, POST\r\nAccess-Control-Allow-Headers: Authorization\r\nAccess-Control-Max-Age: 300\r\n");

    // Sticky-error monotonicity: an invalid mid-chain entry stays invalid even after valid steps!
    assert(!p.reset()
        .origin("https://bad\r\n.dev")
        .origin("https://good.dev")
        .method("GET")
        .is_valid());
    assert(!p.reset().method("").origin("https://good.dev").is_valid());
    assert(!p.reset().header("bad\n").origin("https://good.dev").is_valid());
    assert(!p.reset().expose("").origin("https://good.dev").is_valid());
    print("cors_fluent: ok");
}

fn test_multipart_fluent() {
    var w = multipart::Writer { .. };
    assert(w.init("FluentB99")
        .field("title", "hello")
        .file("att", "a.txt", "text/plain", "payload")
        .finish()
        .ok());

    var f = multipart::Form { .. };
    assert(multipart::parse_form(w.buf[..], "FluentB99", f));
    assert(f.parts.len == 2 && multipart::part_body(f, 0) == "hello" && multipart::part_body(f, 1) == "payload");

    // Sticky-error monotonicity: bad init / bad field / bad file keeps ok() == false through finish()
    assert(!w.init("").field("a", "b").finish().ok());
    assert(!w.init("B1").field("bad\n", "v").field("ok", "v").finish().ok());
    assert(!w.init("B1").file("f", "bad\r.txt", "", "x").finish().ok());
    print("multipart_fluent: ok");
}

fn test_cache_fluent() {
    var c = cache::TtlCache { .. };
    c.init(4, 128)
        .set("k1", "v1")
        .set("k2", "v2", 5000);
    assert(c.count() == 2 && c.bytes() == 8);
    var out: u8[>..] = [];
    assert(c.get("k1", out) && out[..] == "v1");
    assert(c.evict_expired() == 0);
    assert(c.del("k1") && c.count() == 1);
    assert(c.clear().count() == 0);
    print("cache_fluent: ok");
}

fn test_resilience_fluent() {
    var cb = resilience::CircuitBreaker { .. };
    cb.configure(2, 50, 1)
        .record_failure_at(1000)
        .record_failure_at(2000);
    assert(cb.state_at(2000) == resilience::CB_OPEN);
    assert(!cb.allow_at(3000));
    let t2 = 2000 + 50000000;
    assert(cb.allow_at(t2));
    assert(cb.record_success().state_at(t2) == resilience::CB_CLOSED);
    assert(cb.reset().allow());
    cb.record_failure().record_success();
    assert(cb.state() == resilience::CB_CLOSED);

    var rb = resilience::RetryBudget { .. };
    rb.configure(10, 2, 5);
    assert(rb.try_retry() && rb.tokens() == 5);
    assert(rb.deposit().deposit().tokens() == 9);
    print("resilience_fluent: ok");
}

fn test_errors_fluent() {
    var e = errors::Error { .. };
    e.set(errors::DEADLINE, "db.query", "timeout")
        .wrap("order.create", "checkout failed");
    assert(!e.ok() && e.has_code(errors::DEADLINE));
    assert(e.http_code() == 504 && e.grpc_code() == 4 && e.retryable());
    var msg: u8[>..] = [];
    e.write_chain(msg);
    assert(msg[..] == "order.create: checkout failed: db.query: timeout [DEADLINE]");
    assert(e.clear().ok());
    print("errors_fluent: ok");
}

fn main() {
    test_cors_fluent();
    test_multipart_fluent();
    test_cache_fluent();
    test_resilience_fluent();
    test_errors_fluent();
    print("stdlib_ga_m7_fluent: all ok");
}
