// Enterprise GA M9 (Wave 20) E2E test suite:
// 1. trace: W3C Trace Context Level 2 `tracestate` parser/mutator (move-to-front, 32-entry cap,
//    multi-tenant keys), OpenTelemetry Span fluent builder, bounded SpanBatch & OTLP/JSON export
// 2. http.cache: RFC 9110 ETag strong/weak comparison, If-Match / If-None-Match evaluation,
//    RFC 9111 Cache-Control parser, fluent builder & shared/private freshness lifetime
// 3. sync.lease: Kleppmann fenced LeaseTable (acquire/renew/release/verify/reclaim,
//    monotonic fencing tokens, saturating overflow-safe expiry, stale-holder rejection)

import std;
import context;
import trace;
import http.cache;
import sync.lease;

fn test_trace() {
    // 1. W3C tracestate validation & parsing
    assert(trace::is_valid_ts_key("rojo"));
    assert(trace::is_valid_ts_key("tenant_1@kense"));
    assert(!trace::is_valid_ts_key(""));
    assert(!trace::is_valid_ts_key("A_upper"));
    assert(!trace::is_valid_ts_key("bad$char"));
    assert(!trace::is_valid_ts_key("a@b@c"));
    assert(!trace::is_valid_ts_key("@vendor"));
    assert(!trace::is_valid_ts_key("a@"));
    assert(!trace::is_valid_ts_key("_bad@vendor"));
    assert(!trace::is_valid_ts_key("a@1vendor"));
    assert(!trace::is_valid_ts_key("a$b@vendor"));
    assert(!trace::is_valid_ts_key("a@ven$dor"));
    assert(!trace::is_valid_ts_value(""));
    assert(!trace::is_valid_ts_value("trailing "));
    assert(!trace::is_valid_ts_value("bad,val"));
    assert(!trace::is_valid_ts_value("bad=val"));

    var ts = trace::TraceState { .. };
    assert(trace::parse_tracestate("  rojo=00f067aa0ba902b7 , , congo=t61rcWkgMzE \t ", ts));
    assert(ts.ts_count() == 2);
    var v: u8[>..] = [];
    assert(ts.get("rojo", v) && v[..] == "00f067aa0ba902b7");
    assert(!ts.get("missing", v));

    // Fluent set moves updated key to head, adds new key at head, del removes
    let _ = ts.set("congo", "updated_v2").set("tenant1@kense", "abc");
    var hdr: u8[>..] = [];
    assert(ts.format_header(hdr));
    assert(hdr[..] == "tenant1@kense=abc,congo=updated_v2,rojo=00f067aa0ba902b7");

    let _ = ts.del("congo").del("not_there");
    hdr.clear();
    assert(ts.format_header(hdr));
    assert(hdr[..] == "tenant1@kense=abc,rojo=00f067aa0ba902b7");

    // 32-entry cap: parsing 33 fails; fluent set evicts oldest at 32
    var big_hdr: u8[>..] = [];
    for i in 33 {
        if i > 0 { big_hdr.push(','); }
        format(big_hdr, "k", i, "=v", i);
    }
    var bad_ts = trace::TraceState { .. };
    assert(!trace::parse_tracestate(big_hdr[..], bad_ts));
    assert(!trace::parse_tracestate("noequals", bad_ts));
    assert(!trace::parse_tracestate("BadKey=1", bad_ts));
    assert(!trace::parse_tracestate("rojo=1,rojo=2", bad_ts));

    var cap_ts = trace::TraceState { .. };
    for i in 34 {
        var k: u8[>..] = [];
        format(k, "k", i);
        let _ = cap_ts.set(k[..], "ok");
    }
    assert(cap_ts.ts_count() == 32);

    // Sticky-error on invalid set
    var err_ts = trace::TraceState { .. };
    let _ = err_ts.set("INVALID", "v");
    var dummy: u8[>..] = [];
    assert(!err_ts.format_header(dummy));

    // 2. OpenTelemetry Span + bounded SpanBatch + OTLP/JSON export
    let tc, ok_tc = context::new_root_trace(true);
    assert(ok_tc);
    let child_tc, ok_ch = context::child_span(tc);
    assert(ok_ch);

    var sp1 = trace::Span { .. };
    let _ = sp1.start_span(tc, "http \"GET\"\\\n\x01", 1000)
        .attr_str("http.method", "GET")
        .attr_i64("http.status_code", 200)
        .attr_bool("cache.hit", true)
        .attr_bool("cache.miss", false)
        .set_status(trace::SPAN_STATUS_OK, "ok")
        .end_span(2500);
    assert(sp1.duration_ns() == 1500);

    var sp2 = trace::Span { .. };
    let _ = sp2.start_span(child_tc, "db.query", 3000)
        .with_parent(tc.span_id)
        .end_span(2000); // clock regression clamps to start_ns -> duration 0
    assert(sp2.duration_ns() == 0);
    // Direct check of duration_ns negative guard
    sp2.end_ns = 1000;
    assert(sp2.duration_ns() == 0);
    sp2.end_ns = 3000;

    var batch = trace::SpanBatch { .. };
    let _ = batch.batch_init(2);
    assert(batch.record(sp1));
    assert(batch.record(sp2));
    assert(!batch.record(sp2) && batch.dropped == 1);
    var zero_batch = trace::SpanBatch { .. };
    let _ = zero_batch.batch_init(0);
    assert(!zero_batch.record(sp1));

    var otlp: u8[>..] = [];
    batch.export_otlp_json("kense-gateway", otlp);
    assert(find(otlp[..], "\"resourceSpans\"") >= 0);
    assert(find(otlp[..], "\"parentSpanId\"") >= 0);
    assert(find(otlp[..], "\"service.name\"") >= 0);
}

fn test_http_cache() {
    // 1. ETag parsing, formatting, strong vs weak comparison
    var strong1 = http_cache::ETag { .. };
    var strong2 = http_cache::ETag { .. };
    var weak1 = http_cache::ETag { .. };
    assert(http_cache::parse_etag("  \"v1-abc\" \t ", strong1) && !strong1.weak && strong1.tag[..] == "v1-abc");
    assert(http_cache::parse_etag("\"v1-abc\"", strong2));
    assert(http_cache::parse_etag("W/\"v1-abc\"", weak1) && weak1.weak && weak1.tag[..] == "v1-abc");
    var bad_et = http_cache::ETag { .. };
    assert(!http_cache::parse_etag("w/\"v1-abc\"", bad_et)); // lowercase w/ rejected per RFC 9110
    assert(!http_cache::parse_etag("\"bad space\"", bad_et));
    assert(!http_cache::parse_etag("unquoted", bad_et));

    var fmt_buf: u8[>..] = [];
    strong1.format_etag(fmt_buf);
    assert(fmt_buf[..] == "\"v1-abc\"");
    fmt_buf.clear();
    weak1.format_etag(fmt_buf);
    assert(fmt_buf[..] == "W/\"v1-abc\"");

    assert(http_cache::strong_match(strong1, strong2));
    assert(!http_cache::strong_match(weak1, strong1));
    assert(!http_cache::strong_match(weak1, weak1));
    assert(http_cache::weak_match(weak1, strong1));
    assert(http_cache::weak_match(weak1, weak1));

    // 2. If-Match (strong) vs If-None-Match (weak)
    assert(http_cache::match_if_match("*", strong1));
    assert(http_cache::match_if_match("\"other\", \"v1-abc\"", strong1));
    assert(!http_cache::match_if_match("W/\"v1-abc\"", strong1)); // weak fails If-Match
    assert(!http_cache::match_if_match("", strong1));
    assert(http_cache::match_if_none_match("W/\"v1-abc\"", strong1)); // weak matches If-None-Match
    assert(http_cache::match_if_none_match("\"x\", \"y\", \"v1-abc\"", weak1));
    assert(!http_cache::match_if_none_match("\"x\", \"y\"", weak1));

    // 3. Cache-Control parser, fluent builder & freshness lifetime
    var cc = http_cache::CacheControl { .. };
    assert(http_cache::parse_cache_control("Public, Max-Age=\"60\", S-MaxAge=300, stale-while-revalidate=30, must-revalidate, immutable, ,", cc));
    assert(cc.is_public && cc.has_max_age && cc.max_age == 60 && cc.has_s_maxage && cc.s_maxage == 300);
    assert(cc.has_swr && cc.stale_while_revalidate == 30 && cc.must_revalidate && cc.immutable);
    assert(cc.freshness_lifetime(true) == 300);
    assert(cc.freshness_lifetime(false) == 60);

    var cc_priv = http_cache::CacheControl { .. };
    assert(http_cache::parse_cache_control("private, max-age=120", cc_priv));
    assert(cc_priv.freshness_lifetime(true) == 0);
    assert(cc_priv.freshness_lifetime(false) == 120);

    var cc_ns = http_cache::CacheControl { .. };
    assert(http_cache::parse_cache_control("no-store, no-cache", cc_ns));
    assert(cc_ns.freshness_lifetime(false) == 0 && cc_ns.freshness_lifetime(true) == 0);

    var cc_empty = http_cache::CacheControl { .. };
    assert(cc_empty.freshness_lifetime(false) == 0);

    // Invalid Cache-Control directives
    var cc_bad = http_cache::CacheControl { .. };
    assert(!http_cache::parse_cache_control("", cc_bad));
    assert(!http_cache::parse_cache_control("max-age=abc", cc_bad));
    assert(!http_cache::parse_cache_control("max-age=9999999999999999999", cc_bad));
    assert(!http_cache::parse_cache_control("max-age=", cc_bad));
    assert(!http_cache::parse_cache_control("s-maxage=-1", cc_bad));
    assert(!http_cache::parse_cache_control("stale-while-revalidate=xyz", cc_bad));

    // Fluent builder + format_header
    var fb = http_cache::CacheControl { .. };
    let _ = fb.set_private().set_public().set_no_store().set_no_cache()
        .set_max_age(60).set_s_maxage(120).set_swr(15).set_must_revalidate().set_immutable();
    var cch: u8[>..] = [];
    fb.format_header(cch);
    assert(cch[..] == "no-store, no-cache, public, max-age=60, s-maxage=120, stale-while-revalidate=15, must-revalidate, immutable");
    var fb2 = http_cache::CacheControl { .. };
    let _ = fb2.set_max_age(10);
    cch.clear();
    fb2.format_header(cch);
    assert(cch[..] == "max-age=10");
    var fb3 = http_cache::CacheControl { .. };
    let _ = fb3.set_s_maxage(20);
    cch.clear();
    fb3.format_header(cch);
    assert(cch[..] == "s-maxage=20");
    var fb4 = http_cache::CacheControl { .. };
    let _ = fb4.set_swr(5);
    cch.clear();
    fb4.format_header(cch);
    assert(cch[..] == "stale-while-revalidate=5");
    assert(!http_cache::eq_ci("ab", "abc"));
}

fn test_lease() {
    var tbl = lease::LeaseTable { .. };
    let _ = tbl.init(2);

    // Invalid acquire args
    assert(tbl.acquire("", "w1", 1000, 100) == 0);
    assert(tbl.acquire("k1", "", 1000, 100) == 0);
    assert(tbl.acquire("k1", "w1", 0, 100) == 0);
    assert(tbl.acquire("k1", "w1", 1000, -1) == 0);

    // Acquire k1 & k2, table now full
    let t1 = tbl.acquire("k1", "w1", 1000, 100);
    let t2 = tbl.acquire("k2", "w2", 1000, 100);
    assert(t1 == 1 && t2 == 2 && tbl.active_count() == 2);
    assert(tbl.acquire("k1", "w2", 1000, 500) == 0); // already held
    assert(tbl.acquire("k3", "w3", 1000, 500) == 0); // table full

    // Verify & renew
    assert(tbl.verify("k1", "w1", t1, 500));
    assert(!tbl.verify("k1", "w2", t1, 500));
    assert(!tbl.verify("k1", "w1", 0, 500));
    assert(!tbl.verify("missing", "w1", t1, 500));
    assert(tbl.renew("k1", "w1", t1, 1000, 500)); // new expiry = 1500
    assert(!tbl.renew("k1", "w1", 0, 1000, 500));
    assert(!tbl.renew("missing", "w1", t1, 1000, 500));
    assert(!tbl.renew("k1", "w2", t1, 1000, 500)); // wrong owner

    // Saturating expiry overflow safety
    assert(tbl.renew("k1", "w1", t1, lease::I64_MAX_VAL, 1000));
    assert(tbl.verify("k1", "w1", t1, lease::I64_MAX_VAL - 1));

    // Expire k2 at t=1100 -> w3 takes over k2 with strictly higher fencing token
    let t3 = tbl.acquire("k2", "w3", 500, 1100);
    assert(t3 > t2);
    // Stale holder w2 with t2 CANNOT release or renew w3's lease!
    assert(!tbl.release("k2", "w2", t2));
    assert(!tbl.release("k2", "w2", 0));
    assert(!tbl.renew("k2", "w2", t2, 500, 1200));
    assert(tbl.verify("k2", "w3", t3, 1200));

    // Release k2 cleanly -> slot is reused by k3
    assert(tbl.release("k2", "w3", t3));
    assert(tbl.active_count() == 1);
    let t4 = tbl.acquire("k3", "w4", 500, 1200);
    assert(t4 > t3 && tbl.active_count() == 2);

    // Reclaim expired k3 at t=2000
    assert(tbl.reclaim_expired(2000) == 1 && tbl.active_count() == 1);

    // Zero-capacity init branch
    var ztbl = lease::LeaseTable { .. };
    let _ = ztbl.init(0);
    assert(ztbl.acquire("k", "w", 10, 0) == 0);
}

fn main() {
    test_trace();
    test_http_cache();
    test_lease();
    print("stdlib_ga_m9 ok");
}
