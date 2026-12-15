import std;
import text.markdown;
import text.shell;
import stats;
import net.dns;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn test_markdown() {
    let md = "# Title & <tag>\r\n\r\nPara with **bold**, *em*, `code`, [ok](https://example.com), [rel](/a/b), [bare](page), [xss](javascript:alert(1)), [empty]( ) and unclosed ` * [a](b\n\n> quoted\n>tight\n\n---\n\n- item 1\n* item 2\n1. first\n2. second\n- back to ul\n```\n<raw & code>\n```\n\n1. trailing ol\n";
    var html: u8[>..] = [];
    markdown::to_html(md, html);
    assert(find(html[..], "<h1>Title &amp; &lt;tag&gt;</h1>\n") >= 0);
    assert(find(html[..], "<strong>bold</strong>") >= 0);
    assert(find(html[..], "<em>em</em>") >= 0);
    assert(find(html[..], "<code>code</code>") >= 0);
    assert(find(html[..], "<a href=\"https://example.com\">ok</a>") >= 0);
    assert(find(html[..], "<a href=\"/a/b\">rel</a>") >= 0);
    assert(find(html[..], "<a href=\"page\">bare</a>") >= 0);
    assert(find(html[..], "javascript:") < 0); // XSS blocked!
    assert(find(html[..], "<blockquote>quoted</blockquote>\n") >= 0);
    assert(find(html[..], "<hr/>\n") >= 0);
    assert(find(html[..], "<pre><code>&lt;raw &amp; code&gt;\n</code></pre>\n") >= 0);
    assert(find(html[..], "</ol>\n") >= 0);

    // Unclosed code fence, unclosed ul, list-to-paragraph transition, non-HR `--x`, non-heading `#nospace`, `"quote"` escape
    html.clear();
    markdown::to_html("- a\n#nospace \"q\"\n--x\n1. b\npara\n```\ncode", html);
    assert(find(html[..], "</ul>\n") >= 0 && find(html[..], "</ol>\n") >= 0 && find(html[..], "&quot;q&quot;") >= 0);
    assert(find(html[..], "</code></pre>\n") >= 0);

    html.clear();
    markdown::to_html("- a\n```\nx\n```\n1. b\n```\ny\n```\n- end", html);
    assert(find(html[..], "</ul>\n") >= 0);
}

fn test_shell() {
    var w = shell::Words { .. };
    assert(shell::split("  git commit -m 'hello world' \"a\\\"b\\c\\$d\" foo\\ bar  ", w));
    assert(shell::word_count(w) == 6);
    var s: u8[>..] = [];
    assert(shell::word_get(w, 0, s) && str_eq(s[..], "git"));
    assert(shell::word_get(w, 3, s) && str_eq(s[..], "hello world"));
    assert(shell::word_get(w, 4, s) && str_eq(s[..], "a\"b\\c$d"));
    assert(shell::word_get(w, 5, s) && str_eq(s[..], "foo bar"));
    assert(!shell::word_get(w, -1, s) && !shell::word_get(w, 6, s));

    // Quoting & join roundtrip (including empty string & embedded single quotes)
    var q: u8[>..] = [];
    shell::quote("", q); assert(str_eq(q[..], "''"));
    q.clear(); shell::quote("safe_path-1.0/a:b@c+d=e", q); assert(str_eq(q[..], "safe_path-1.0/a:b@c+d=e"));
    q.clear(); shell::quote("it's a test", q); assert(str_eq(q[..], "'it'\\''s a test'"));

    var joined: u8[>..] = [];
    shell::join(w, joined);
    var w2 = shell::Words { .. };
    assert(shell::split(joined[..], w2) && shell::word_count(w2) == shell::word_count(w));
    for i in shell::word_count(w) {
        var a: u8[>..] = []; var b: u8[>..] = [];
        assert(shell::word_get(w, i, a) && shell::word_get(w2, i, b) && str_eq(a[..], b[..]));
    }

    // Error cases: unclosed quotes & trailing backslash
    assert(!shell::split("echo 'unclosed", w));
    assert(!shell::split("echo \"unclosed", w));
    assert(!shell::split("echo \"bad\\", w));
    assert(!shell::split("echo \\", w));
}

fn test_stats() {
    let empty: f64[>..] = [];
    assert(stats::mean(empty[..]) == 0.0);
    assert(stats::variance(empty[..], true) == 0.0);
    let _, _, ok_mm0 = stats::min_max(empty[..]);
    assert(!ok_mm0);
    let _, ok_p0 = stats::percentile(empty[..], 50.0);
    assert(!ok_p0);

    let one: f64[1] = [7.0];
    let p_one, ok_p1 = stats::percentile(one[..], 50.0);
    assert(ok_p1 && p_one == 7.0);

    let xs: f64[5] = [10.0, 2.0, 8.0, 4.0, 6.0];
    assert(stats::mean(xs[..]) > 5.999 && stats::mean(xs[..]) < 6.001);
    assert(stats::variance(xs[..], false) > 7.999 && stats::variance(xs[..], false) < 8.001);
    assert(stats::variance(xs[..], true) > 9.999 && stats::variance(xs[..], true) < 10.001);
    assert(stats::stddev(xs[..], false) > 2.828 && stats::stddev(xs[..], false) < 2.829);

    let lo, hi, ok_mm = stats::min_max(xs[..]);
    assert(ok_mm && lo == 2.0 && hi == 10.0);

    let med, ok_m = stats::median(xs[..]);
    assert(ok_m && med == 6.0);
    let p100, ok_p100 = stats::percentile(xs[..], 100.0);
    assert(ok_p100 && p100 == 10.0);
    let p75, ok_p75 = stats::percentile(xs[..], 75.0);
    assert(ok_p75 && p75 == 8.0);
    let _, ok_badp = stats::percentile(xs[..], 101.0);
    assert(!ok_badp);

    // Covariance, Pearson correlation, Linear regression (y = 2x + 1)
    let rx: f64[4] = [1.0, 2.0, 3.0, 4.0];
    let ry: f64[4] = [3.0, 5.0, 7.0, 9.0];
    let r, ok_r = stats::pearson_corr(rx[..], ry[..]);
    assert(ok_r && r > 0.9999 && r < 1.0001);

    var lr = stats::LinReg { .. };
    assert(stats::linear_regression(rx[..], ry[..], lr));
    assert(lr.slope > 1.999 && lr.slope < 2.001);
    assert(lr.intercept > 0.999 && lr.intercept < 1.001);
    assert(lr.r2 > 0.999 && lr.r2 < 1.001);

    // Degenerate constant y (r2 == 1.0) and constant x (fails) & length mismatch
    let cy: f64[4] = [5.0, 5.0, 5.0, 5.0];
    assert(stats::linear_regression(rx[..], cy[..], lr) && lr.r2 == 1.0);
    assert(!stats::linear_regression(cy[..], ry[..], lr));
    assert(!stats::linear_regression(rx[..], xs[..], lr));
    let _, ok_cr1 = stats::pearson_corr(rx[..], cy[..]);
    assert(!ok_cr1);
    let _, ok_cr2 = stats::pearson_corr(rx[..], xs[..]);
    assert(!ok_cr2);

    // Welford online RunningStats + Chan parallel merge
    var rs1 = stats::RunningStats { .. };
    var rs2 = stats::RunningStats { .. };
    assert(stats::rs_variance(rs1, true) == 0.0);
    stats::rs_push(rs1, 10.0);
    stats::rs_push(rs1, 2.0);
    stats::rs_push(rs1, 8.0);
    stats::rs_push(rs2, 4.0);
    stats::rs_push(rs2, 6.0);

    var empty_rs = stats::RunningStats { .. };
    assert(stats::rs_merge(empty_rs, rs1).count == 3);
    assert(stats::rs_merge(rs1, empty_rs).count == 3);

    let merged = stats::rs_merge(rs1, rs2);
    assert(merged.count == 5 && merged.min_v == 2.0 && merged.max_v == 10.0);
    assert(merged.mean_v > 5.999 && merged.mean_v < 6.001);
    assert(stats::rs_variance(merged, true) > 9.999 && stats::rs_variance(merged, true) < 10.001);
    assert(stats::rs_stddev(merged, false) > 2.828 && stats::rs_stddev(merged, false) < 2.829);
}

fn test_dns() {
    var q: u8[>..] = [];
    assert(dns::encode_query(0x1234, "example.com.", dns::TYPE_A, true, q));
    assert(q.len == 12 + 13 + 4);

    var h = dns::Header { .. };
    assert(dns::parse_header(q[..], h));
    assert(h.id == 0x1234 && h.qdcount == 1 && !dns::is_response(h) && dns::rcode(h) == 0);

    // Root domain "." & non-RD flag
    var qroot: u8[>..] = [];
    assert(dns::encode_query(1, ".", dns::TYPE_AAAA, false, qroot));
    assert(qroot[2] == 0);

    // Reject invalid domains (empty label `a..b`, >63 label, >253 total)
    var badq: u8[>..] = [];
    assert(!dns::encode_query(1, "a..b", dns::TYPE_A, true, badq));
    var long_lbl: u8[>..] = [];
    for _ in 64 { long_lbl.push('a'); }
    assert(!dns::encode_query(1, long_lbl[..], dns::TYPE_A, true, badq));
    var long_dom: u8[>..] = [];
    for _ in 130 { long_dom.append("a."); }
    assert(!dns::encode_query(1, long_dom[..], dns::TYPE_A, true, badq));

    // Build synthetic RFC 1035 response with 1 question + 2 answers (CNAME + A using compression pointers!)
    var pkt: u8[>..] = [];
    // Header: id=0x1234, flags=0x8180 (response, noerror), qd=1, an=2, ns=0, ar=0
    pkt.push(0x12); pkt.push(0x34);
    pkt.push(0x81); pkt.push(0x80);
    pkt.push(0x00); pkt.push(0x01);
    pkt.push(0x00); pkt.push(0x02);
    pkt.push(0x00); pkt.push(0x00);
    pkt.push(0x00); pkt.push(0x00);
    // Question at offset 12: www.example.com (A, IN)
    assert(dns::encode_name("www.example.com", pkt));
    pkt.push(0x00); pkt.push(0x01); pkt.push(0x00); pkt.push(0x01);
    // Answer 1: pointer to offset 12 (0xc0 0x0c), CNAME (5), IN (1), TTL=300, RDATA = "cdn." + pointer to "example.com" (offset 16)
    pkt.push(0xc0); pkt.push(0x0c);
    pkt.push(0x00); pkt.push(0x05); pkt.push(0x00); pkt.push(0x01);
    pkt.push(0x00); pkt.push(0x00); pkt.push(0x01); pkt.push(0x2c);
    pkt.push(0x00); pkt.push(0x06); // rdlen = 6 (`\x03cdn\xc0\x10`)
    pkt.push(3); pkt.append("cdn"); pkt.push(0xc0); pkt.push(0x10);
    // Answer 2: pointer to offset 12, A (1), IN (1), TTL=60, RDATA = 93.184.216.34
    pkt.push(0xc0); pkt.push(0x0c);
    pkt.push(0x00); pkt.push(0x01); pkt.push(0x00); pkt.push(0x01);
    pkt.push(0x00); pkt.push(0x00); pkt.push(0x00); pkt.push(0x3c);
    pkt.push(0x00); pkt.push(0x04);
    pkt.push(93); pkt.push(184); pkt.push(216); pkt.push(34);

    var resp = dns::Response { .. };
    assert(dns::parse_response(pkt[..], resp));
    assert(dns::is_response(resp.header) && resp.answers.len == 2);
    let r0 = resp.answers[0];
    assert(r0.rtype == dns::TYPE_CNAME && r0.ttl == 300);
    assert(str_eq(resp.buf[r0.name_start..r0.name_start + r0.name_len], "www.example.com"));
    assert(str_eq(resp.buf[r0.rdata_start..r0.rdata_start + r0.rdata_len], "cdn.example.com"));
    let r1 = resp.answers[1];
    assert(r1.rtype == dns::TYPE_A && r1.rdata_len == 4 && resp.buf[r1.rdata_start] == 93);

    // Malformed / DoS compression-loop protection checks
    assert(!dns::parse_response("short", resp));
    // Self-loop compression pointer at offset 12 (`0xc0 0x0c`) -> rejected by MAX_JUMPS!
    var loop_pkt: u8[>..] = [];
    for i in 12 { loop_pkt.push(pkt[i]); }
    loop_pkt.push(0xc0); loop_pkt.push(0x0c);
    assert(!dns::parse_response(loop_pkt[..], resp));

    // Truncated pointer, OOB pointer, invalid label type (0x40), truncated label, >255 name, truncated question/answer/rdata/cname
    var p_tr_ptr: u8[>..] = []; for i in 12 { p_tr_ptr.push(pkt[i]); } p_tr_ptr.push(0xc0);
    assert(!dns::parse_response(p_tr_ptr[..], resp));

    var p_oob_ptr: u8[>..] = []; for i in 12 { p_oob_ptr.push(pkt[i]); } p_oob_ptr.push(0xc0); p_oob_ptr.push(0xff);
    assert(!dns::parse_response(p_oob_ptr[..], resp));

    var p_bad_lt: u8[>..] = []; for i in 12 { p_bad_lt.push(pkt[i]); } p_bad_lt.push(0x40);
    assert(!dns::parse_response(p_bad_lt[..], resp));

    var p_tr_lbl: u8[>..] = []; for i in 12 { p_tr_lbl.push(pkt[i]); } p_tr_lbl.push(10); p_tr_lbl.push('a');
    assert(!dns::parse_response(p_tr_lbl[..], resp));

    // Over-255-byte name
    var p_big_name: u8[>..] = []; for i in 12 { p_big_name.push(pkt[i]); }
    for _ in 5 { p_big_name.push(60); for _ in 60 { p_big_name.push('a'); } }
    p_big_name.push(0);
    assert(!dns::parse_response(p_big_name[..], resp));

    // Unterminated name (empty after header)
    assert(!dns::parse_response(pkt[..12], resp));
    // Truncated question qtype/qclass
    assert(!dns::parse_response(pkt[..29], resp));
    // Truncated answer name / header / rdata / bad CNAME
    assert(!dns::parse_response(pkt[..33], resp));
    assert(!dns::parse_response(pkt[..36], resp));
    assert(!dns::parse_response(pkt[..47], resp));

    var bad_cname = copy(pkt);
    bad_cname[45] = 0xc0; bad_cname[46] = 0xff; // corrupt CNAME rdata pointer
    assert(!dns::parse_response(bad_cname[..], resp));
}

fn main() {
    test_markdown();
    test_shell();
    test_stats();
    test_dns();
    print("wave5_md_shell_stats_dns ok");
}
