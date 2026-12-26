import std;
import http.router;
import http.cookie;
import metrics;
import encoding.xml;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn test_router() {
    var r = router::Router { .. };
    router::add(r, "GET", "/", 1);
    router::add(r, "GET", "/users/:id", 2);
    router::add(r, "POST", "/users/:id", 3);
    router::add(r, "GET", "/users/me", 4); // exact must beat :id!
    router::add(r, "GET", "/users/:id/posts/:post_id", 5);
    router::add(r, "GET", "/static/*filepath", 6);
    router::add(r, "*", "/health", 7);

    var params = router::Params { .. };
    var allow: u8[>..] = [];
    var val:   u8[>..] = [];

    // Root & exact precedence over param
    let st0, h0 = router::dispatch(r, "GET", "/", params, allow);
    assert(st0 == router::MATCH_OK && h0 == 1 && router::param_count(params) == 0);

    let st1, h1 = router::dispatch(r, "GET", "/users/me?tab=profile", params, allow);
    assert(st1 == router::MATCH_OK && h1 == 4);

    // Named params & trailing slash normalization
    let st2, h2 = router::dispatch(r, "GET", "/users/42/posts/99/", params, allow);
    assert(st2 == router::MATCH_OK && h2 == 5 && router::param_count(params) == 2);
    assert(router::param_get(params, "id", val) && str_eq(val[..], "42"));
    assert(router::param_get(params, "post_id", val) && str_eq(val[..], "99"));
    assert(!router::param_get(params, "missing", val));

    // Wildcard catch-all
    let st3, h3 = router::dispatch(r, "GET", "/static/js/app/main.js", params, allow);
    assert(st3 == router::MATCH_OK && h3 == 6);
    assert(router::param_get(params, "filepath", val) && str_eq(val[..], "js/app/main.js"));

    // Method wildcard "*"
    let st4, h4 = router::dispatch(r, "HEAD", "/health", params, allow);
    assert(st4 == router::MATCH_OK && h4 == 7);

    // 405 Method Not Allowed with Allow list
    let st5, h5 = router::dispatch(r, "DELETE", "/users/42", params, allow);
    assert(st5 == router::MATCH_METHOD_NOT_ALLOWED && h5 == -1);
    assert(str_eq(allow[..], "GET, POST"));

    // 404 Not Found (too many segments, too few segments, mismatch)
    let st6, h6 = router::dispatch(r, "GET", "/users/42/extra", params, allow);
    assert(st6 == router::MATCH_NOT_FOUND && h6 == -1);
    let st7, h7 = router::dispatch(r, "GET", "/users", params, allow);
    assert(st7 == router::MATCH_NOT_FOUND && h7 == -1);
    let st8, h8 = router::dispatch(r, "GET", "/nope", params, allow);
    assert(st8 == router::MATCH_NOT_FOUND && h8 == -1);
}

fn test_cookie() {
    var val: u8[>..] = [];
    let hdr = "theme=dark; session=\"abc123\"; bare_no_eq; lang=en";
    assert(cookie::get_request_cookie(hdr, "theme", val) && str_eq(val[..], "dark"));
    assert(cookie::get_request_cookie(hdr, "session", val) && str_eq(val[..], "abc123"));
    assert(cookie::get_request_cookie(hdr, "lang", val) && str_eq(val[..], "en"));
    assert(!cookie::get_request_cookie(hdr, "missing", val));
    assert(!cookie::get_request_cookie(hdr, "", val));
    // Also verify non-empty val_out overwrite when extracting a quoted cookie value.
    val.clear();
    val.append("previous-value");
    assert(cookie::get_request_cookie(hdr, "session", val) && str_eq(val[..], "abc123"));

    var c = cookie::SetCookie {
        max_age:   3600,
        http_only: true,
        secure:    true,
        same_site: cookie::SAME_SITE_STRICT,
        ..
    };
    c.name.append("sid");
    c.value.append("tok_42");
    c.path.append("/");
    c.domain.append("example.com");

    var out: u8[>..] = [];
    assert(cookie::format_set_cookie(c, out));
    assert(str_eq(out[..], "sid=tok_42; Path=/; Domain=example.com; Max-Age=3600; HttpOnly; Secure; SameSite=Strict"));

    // Lax / None / Unset
    c.same_site = cookie::SAME_SITE_LAX;
    c.path.clear(); c.domain.clear(); c.max_age = -1; c.http_only = false; c.secure = false;
    out.clear(); assert(cookie::format_set_cookie(c, out));
    assert(str_eq(out[..], "sid=tok_42; SameSite=Lax"));

    c.same_site = cookie::SAME_SITE_NONE;
    out.clear(); assert(cookie::format_set_cookie(c, out));
    assert(str_eq(out[..], "sid=tok_42; SameSite=None"));

    c.same_site = cookie::SAME_SITE_UNSET;
    out.clear(); assert(cookie::format_set_cookie(c, out));
    assert(str_eq(out[..], "sid=tok_42"));

    // Hardened injection rejection
    var bad = cookie::SetCookie { .. };
    assert(!cookie::format_set_cookie(bad, out)); // empty name
    bad.name.append("bad;name");
    assert(!cookie::format_set_cookie(bad, out));
    bad.name.clear(); bad.name.append("bad\x01name");
    assert(!cookie::format_set_cookie(bad, out));
    bad.name.clear(); bad.name.append("ok");
    bad.value.append("val;inject");
    assert(!cookie::format_set_cookie(bad, out));
    bad.value.clear(); bad.value.append("val\r\n");
    assert(!cookie::format_set_cookie(bad, out));
    bad.value.clear(); bad.value.append("good");
    bad.path.append("/a;b");
    assert(!cookie::format_set_cookie(bad, out));
    bad.path.clear(); bad.domain.append("a\nb");
    assert(!cookie::format_set_cookie(bad, out));
}

fn test_metrics() {
    var ctr = metrics::Counter { .. };
    metrics::counter_inc(ctr);
    metrics::counter_add(ctr, 4);
    assert(metrics::counter_get(ctr) == 5);

    var g = metrics::Gauge { .. };
    metrics::gauge_set(g, 10.5);
    metrics::gauge_add(g, 2.5);
    metrics::gauge_sub(g, 1.0);
    assert(metrics::gauge_get(g) > 11.99 && metrics::gauge_get(g) < 12.01);

    var h = metrics::Histogram { .. };
    let b: f64[3] = [0.1, 0.5, 1.0];
    metrics::histogram_init(h, b[..]);
    metrics::histogram_observe(h, 0.05);
    metrics::histogram_observe(h, 0.3);
    metrics::histogram_observe(h, 2.5);
    assert(metrics::histogram_count(h) == 3);
    assert(metrics::histogram_sum(h) > 2.84 && metrics::histogram_sum(h) < 2.86);
    assert(h.counts[0] == 1 && h.counts[1] == 2 && h.counts[2] == 2 && h.counts[3] == 3);

    var out: u8[>..] = [];
    metrics::format_counter("http_req_total", "Total\\reqs\nline2", "path", "/a\"b\\c\nd", ctr, out);
    assert(out.len > 0);
    var out2: u8[>..] = [];
    metrics::format_counter("plain_cnt", "", "", "", ctr, out2);
    assert(str_eq(out2[..], "# TYPE plain_cnt counter\nplain_cnt 5\n"));

    var gout: u8[>..] = [];
    metrics::format_gauge("mem_mb", "Memory MB", g, gout);
    assert(gout.len > 0);

    var hout: u8[>..] = [];
    metrics::format_histogram("req_sec", "Latency", h, hout);
    assert(hout.len > 0);
}

fn test_xml() {
    let doc = "<?xml version=\"1.0\"?><!-- note --><root a=\"1&amp;2\" b='x&lt;y'><item><![CDATA[<raw>]]></item><empty k=\"&quot;&apos;&gt;&#65;&#xE9;&#x4e2d;&#x1F600;\"/></root>";
    var p = xml::parser_new(doc);

    let t0 = xml::next_token(p); assert(t0.kind == xml::TOK_PI);
    let t1 = xml::next_token(p); assert(t1.kind == xml::TOK_COMMENT);
    assert(str_eq(doc[t1.data_start..t1.data_start + t1.data_len], " note "));

    let t2 = xml::next_token(p);
    assert(t2.kind == xml::TOK_START_ELEM);
    assert(str_eq(doc[t2.name_start..t2.name_start + t2.name_len], "root"));
    let attrs2 = doc[t2.data_start..t2.data_start + t2.data_len];
    var apos: i64     = 0;
    var an:   u8[>..] = [];
    var av:   u8[>..] = [];
    assert(xml::next_attr(attrs2, apos, an, av) && str_eq(an[..], "a") && str_eq(av[..], "1&2"));
    assert(xml::next_attr(attrs2, apos, an, av) && str_eq(an[..], "b") && str_eq(av[..], "x<y"));
    assert(!xml::next_attr(attrs2, apos, an, av));

    let t3 = xml::next_token(p); assert(t3.kind == xml::TOK_START_ELEM);
    let t4 = xml::next_token(p); assert(t4.kind == xml::TOK_CDATA);
    assert(str_eq(doc[t4.data_start..t4.data_start + t4.data_len], "<raw>"));
    let t5 = xml::next_token(p); assert(t5.kind == xml::TOK_END_ELEM);

    let t6 = xml::next_token(p); assert(t6.kind == xml::TOK_SELF_CLOSE);
    let attrs6 = doc[t6.data_start..t6.data_start + t6.data_len];
    apos = 0;
    assert(xml::next_attr(attrs6, apos, an, av) && str_eq(an[..], "k"));
    // Verify decoded entities: "'>A + U+00E9 (2B) + U+4E2D (3B) + U+1F600 (4B) = 4 + 2 + 3 + 4 = 13 bytes
    assert(av.len == 13 && av[0] == '"' && av[1] == '\'' && av[2] == '>' && av[3] == 'A');

    let t7 = xml::next_token(p); assert(t7.kind == xml::TOK_END_ELEM);
    let t8 = xml::next_token(p); assert(t8.kind == xml::TOK_EOF);

    // Text node + escape helpers
    var pt = xml::parser_new("hello <x/>");
    let tx = xml::next_token(pt); assert(tx.kind == xml::TOK_TEXT);
    var esc: u8[>..] = [];
    xml::escape_text("a&b<c>d", esc);
    assert(str_eq(esc[..], "a&amp;b&lt;c&gt;d"));
    esc.clear();
    xml::escape_attr("a&b<c>d\"e'f", esc);
    assert(str_eq(esc[..], "a&amp;b&lt;c&gt;d&quot;e&apos;f"));

    // Malformed XML & invalid attributes / entities
    var pe1 = xml::parser_new("<!-- unclosed"); assert(xml::next_token(pe1).kind == xml::TOK_ERR);
    var pe2 = xml::parser_new("<![CDATA[ unclosed"); assert(xml::next_token(pe2).kind == xml::TOK_ERR);
    var pe3 = xml::parser_new("<?pi unclosed"); assert(xml::next_token(pe3).kind == xml::TOK_ERR);
    var pe4 = xml::parser_new("</>"); assert(xml::next_token(pe4).kind == xml::TOK_ERR);
    var pe5 = xml::parser_new("</foo bad>"); assert(xml::next_token(pe5).kind == xml::TOK_ERR);
    var pe6 = xml::parser_new("<>"); assert(xml::next_token(pe6).kind == xml::TOK_ERR);
    var pe7 = xml::parser_new("<foo a=\"unterminated>"); assert(xml::next_token(pe7).kind == xml::TOK_ERR);

    apos = 0; assert(!xml::next_attr("=1", apos, an, av));
    apos = 0; assert(!xml::next_attr("a 1", apos, an, av));
    apos = 0; assert(!xml::next_attr("a=1", apos, an, av));
    apos = 0; assert(!xml::next_attr("a=\"unclosed", apos, an, av));

    var u: u8[>..] = [];
    assert(!xml::unescape("&unterminated", u));
    assert(!xml::unescape("&unknown;", u));
    assert(!xml::unescape("&#x;", u));
    assert(!xml::unescape("&#xZZ;", u));
    assert(!xml::unescape("&#abc;", u));
    assert(!xml::unescape("&#0;", u));
    assert(!xml::unescape("&#xD800;", u));
    assert(!xml::unescape("&#x110000;", u));
}

fn main() {
    test_router();
    test_cookie();
    test_metrics();
    test_xml();
    print("wave4_http_metrics_xml ok");
}
