import std;
import crypto;
import semver;
import jwt;
import dotenv;
import rate;
import base64;

fn test_semver() {
    let v1, ok1 = semver::parse("1.2.3-alpha.1+build.42");
    assert(ok1 && v1.major == 1 && v1.minor == 2 && v1.patch == 3);
    assert(v1.pre[..] == "alpha.1" && v1.build[..] == "build.42");
    var s: u8[>..] = [];
    semver::format(v1, s);
    assert(s[..] == "1.2.3-alpha.1+build.42");

    // SemVer 2.0.0 §11 precedence: 1.0.0-alpha < 1.0.0-alpha.1 < 1.0.0-alpha.beta < 1.0.0-beta < 1.0.0-beta.2 < 1.0.0-beta.11 < 1.0.0-rc.1 < 1.0.0
    let a, _ = semver::parse("1.0.0-alpha");
    let b, _ = semver::parse("1.0.0-alpha.1");
    let c, _ = semver::parse("1.0.0-alpha.beta");
    let d, _ = semver::parse("1.0.0-beta");
    let e, _ = semver::parse("1.0.0-beta.2");
    let f, _ = semver::parse("1.0.0-beta.11");
    let g, _ = semver::parse("1.0.0-rc.1");
    let h, _ = semver::parse("1.0.0");
    let h2, _ = semver::parse("1.0.0+meta");
    assert(semver::cmp(a, b) == -1 && semver::cmp(b, a) == 1);
    assert(semver::cmp(b, c) == -1 && semver::cmp(c, b) == 1);
    assert(semver::cmp(c, d) == -1 && semver::cmp(d, e) == -1);
    assert(semver::cmp(e, f) == -1 && semver::cmp(f, e) == 1);
    assert(semver::cmp(f, g) == -1 && semver::cmp(g, h) == -1 && semver::cmp(h, g) == 1);
    assert(semver::cmp(h, h2) == 0);
    let m2, _ = semver::parse("2.0.0");
    let mn2, _ = semver::parse("1.3.0");
    let mp2, _ = semver::parse("1.2.4");
    assert(semver::cmp(h, m2) == -1 && semver::cmp(m2, h) == 1);
    assert(semver::cmp(h, mn2) == -1 && semver::cmp(mn2, h) == 1);
    assert(semver::cmp(v1, mp2) == -1 && semver::cmp(mp2, v1) == 1);

    // Reject malformed SemVer
    let _, bad1 = semver::parse("01.2.3");
    let _, bad2 = semver::parse("1.2");
    let _, bad3 = semver::parse("1.2.3.4");
    let _, bad4 = semver::parse("1.2.3-01");
    let _, bad5 = semver::parse("1.2.3-");
    let _, bad6 = semver::parse("1.2.3+");
    let _, bad7 = semver::parse("1.2.3-a..b");
    let _, bad8 = semver::parse("1.2.3+bad!");
    let _, bad9 = semver::parse("1.2.x");
    assert(!bad1 && !bad2 && !bad3 && !bad4 && !bad5 && !bad6 && !bad7 && !bad8 && !bad9);

    // Constraint matching
    let cur, _ = semver::parse("1.4.2");
    let r1, ok_r1 = semver::matches(cur, ">=1.2.0, <2.0.0");
    let r2, ok_r2 = semver::matches(cur, "^1.2.0");
    let r3, ok_r3 = semver::matches(cur, "~1.4.0");
    let r4, ok_r4 = semver::matches(cur, "=1.4.2");
    let r5, ok_r5 = semver::matches(cur, "1.4.2");
    let r6, ok_r6 = semver::matches(cur, "*");
    let r7, ok_r7 = semver::matches(cur, "<=1.4.2, >1.4.0");
    let r8, ok_r8 = semver::matches(cur, "^2.0.0");
    let z1, _ = semver::parse("0.2.3");
    let rz1, _ = semver::matches(z1, "^0.2.0");
    let z2, _ = semver::parse("0.0.3");
    let rz2, _ = semver::matches(z2, "^0.0.3");
    assert(ok_r1 && r1 && ok_r2 && r2 && ok_r3 && r3 && ok_r4 && r4 && ok_r5 && r5 && ok_r6 && r6 && ok_r7 && r7 && ok_r8 && !r8);
    assert(rz1 && rz2);
    let _, bad_c1 = semver::matches(cur, "");
    let _, bad_c2 = semver::matches(cur, ">=bad");
    let _, bad_c3 = semver::matches(cur, "<=bad");
    let _, bad_c4 = semver::matches(cur, ">bad");
    let _, bad_c5 = semver::matches(cur, "<bad");
    let _, bad_c6 = semver::matches(cur, "=bad");
    let _, bad_c7 = semver::matches(cur, "^bad");
    let _, bad_c8 = semver::matches(cur, "~bad");
    let _, bad_c9 = semver::matches(cur, "bad");
    assert(!bad_c1 && !bad_c2 && !bad_c3 && !bad_c4 && !bad_c5 && !bad_c6 && !bad_c7 && !bad_c8 && !bad_c9);
    print("semver: ok");
}

fn test_jwt() {
    var tok: u8[>..] = [];
    assert(!jwt::sign_hs256("{}", "", tok));
    assert(jwt::sign_hs256("{\"sub\":\"u1\",\"nbf\":100,\"exp\":200}", "s3cr3t", tok));
    var pay: u8[>..] = [];
    var err: u8[>..] = [];
    assert(jwt::verify(tok[..], "s3cr3t", jwt::ALG_HS256, 150, pay, err));
    assert(pay[..] == "{\"sub\":\"u1\",\"nbf\":100,\"exp\":200}");

    // Exp & nbf checks
    pay.clear();
    assert(!jwt::verify(tok[..], "s3cr3t", jwt::ALG_HS256, 200, pay, err) && err[..] == "token expired");
    assert(!jwt::verify(tok[..], "s3cr3t", jwt::ALG_HS256, 99, pay, err) && err[..] == "token not yet valid");
    assert(jwt::verify(tok[..], "s3cr3t", jwt::ALG_HS256, -1, pay, err)); // skip time check

    // HS512 roundtrip & algorithm confusion rejection
    var tok512: u8[>..] = [];
    assert(jwt::sign_hs512("{\"sub\":\"admin\"}", "topkey", tok512));
    pay.clear();
    assert(jwt::verify(tok512[..], "topkey", jwt::ALG_HS512, -1, pay, err) && pay[..] == "{\"sub\":\"admin\"}");
    assert(!jwt::verify(tok512[..], "topkey", jwt::ALG_HS256, -1, pay, err) && err[..] == "algorithm mismatch");
    assert(!jwt::verify(tok[..], "wrong", jwt::ALG_HS256, 150, pay, err) && err[..] == "invalid signature");

    // Reject alg=none, empty secret, malformed segments, bad base64url, bad JSON
    assert(!jwt::verify(tok[..], "", jwt::ALG_HS256, 150, pay, err));
    assert(!jwt::verify("a.b.c.d", "k", jwt::ALG_HS256, 0, pay, err));
    assert(!jwt::verify("onlyone", "k", jwt::ALG_HS256, 0, pay, err));
    assert(!jwt::verify("!!!.b.c", "k", jwt::ALG_HS256, 0, pay, err));
    var bad_hdr: u8[>..] = [];
    base64::encode_url(bad_hdr, "not-json", false);
    bad_hdr.append(".e30.abc");
    assert(!jwt::verify(bad_hdr[..], "k", jwt::ALG_HS256, 0, pay, err));
    var bad_sig: u8[>..] = [];
    base64::encode_url(bad_sig, "{\"alg\":\"HS256\"}", false);
    bad_sig.append(".e30.!!!");
    assert(!jwt::verify(bad_sig[..], "k", jwt::ALG_HS256, 0, pay, err));
    var bad_pay_tok: u8[>..] = [];
    assert(jwt::sign_hs256("not-json", "k", bad_pay_tok));
    assert(!jwt::verify(bad_pay_tok[..], "k", jwt::ALG_HS256, 0, pay, err));
    // Valid HMAC over invalid base64url payload segment exercises payload base64url failure.
    var bad_b64_pay: u8[>..] = [];
    base64::encode_url(bad_b64_pay, "{\"alg\":\"HS256\"}", false);
    bad_b64_pay.append(".!!!");
    let bp_mac = crypto::hmac_sha256("k", bad_b64_pay[..]);
    bad_b64_pay.push('.');
    base64::encode_url(bad_b64_pay, bp_mac[..], false);
    assert(!jwt::verify(bad_b64_pay[..], "k", jwt::ALG_HS256, 0, pay, err) && err[..] == "invalid payload base64url");
    print("jwt: ok");
}

fn test_dotenv() {
    let src = "# comment\nHOST = localhost # inline\nexport PORT=8080\nURL=\"http://${HOST}:${PORT}/api\"\nLIT='no ${HOST} expand'\nESC=\"a\\nb\\rc\\t\\\"\\\\\\x\"\nHOST=127.0.0.1\nUNDEF=${NOPE}\n";
    var doc = dotenv::EnvDoc { .. };
    assert(dotenv::parse(src, doc));
    assert(dotenv::count(doc) == 6 && dotenv::has(doc, "HOST") && !dotenv::has(doc, "MISSING"));
    var v: u8[>..] = [];
    assert(dotenv::get(doc, "HOST", v) && v[..] == "127.0.0.1");
    v.clear();
    assert(dotenv::get(doc, "URL", v) && v[..] == "http://localhost:8080/api");
    v.clear();
    assert(dotenv::get(doc, "LIT", v) && v[..] == "no ${HOST} expand");
    v.clear();
    assert(dotenv::get(doc, "ESC", v) && v[..] == "a\nb\rc\t\"\\x");
    assert(!dotenv::get(doc, "MISSING", v));
    assert(dotenv::key_at(doc, 0) == "HOST" && dotenv::val_at(doc, 0) == "127.0.0.1");

    // Quoted inline comments & multiline quoted values
    assert(dotenv::parse("A='x\ny' # c\nB=\"p\nq\" # c2\n", doc));
    // Error paths
    assert(!dotenv::parse("BADLINE\n", doc) && doc.err_line == 1);
    assert(!dotenv::parse("1BAD=x\n", doc));
    assert(!dotenv::parse("A='unclosed\n", doc));
    assert(!dotenv::parse("A='ok' junk\n", doc));
    assert(!dotenv::parse("A=\"unclosed\n", doc));
    assert(!dotenv::parse("A=\"ok\" junk\n", doc));
    print("dotenv: ok");
}

fn test_rate() {
    // TokenBucket
    var tb = rate::bucket_init(10.0, 2.0, 1000000000);
    assert(rate::bucket_allow_n(tb, 0.0, 1000000000));
    assert(rate::bucket_allow(tb, 1000000000));
    assert(rate::bucket_allow(tb, 1000000000));
    assert(!rate::bucket_allow(tb, 1000000000));
    assert(rate::bucket_wait_ns(tb, 3.0, 1000000000) == -1);
    assert(rate::bucket_wait_ns(tb, 1.0, 1000000000) >= 100000000);
    // Advance 200ms -> +2 tokens refilled
    assert(rate::bucket_tokens(tb, 1200000000) >= 1.99);
    assert(rate::bucket_wait_ns(tb, 1.0, 1200000000) == 0);

    // Backoff & Full Jitter
    assert(rate::backoff_delay_ms(0, 0, 1000) == 0);
    assert(rate::backoff_delay_ms(0, 100, 1000) == 100);
    assert(rate::backoff_delay_ms(1, 100, 1000) == 200);
    assert(rate::backoff_delay_ms(2, 100, 1000) == 400);
    assert(rate::backoff_delay_ms(100, 100, 1000) == 1000); // overflow-safe cap
    var r = rng { s: 42 };
    assert(rate::backoff_jitter_ms(0, 0, 100, r) == 0);
    let j = rate::backoff_jitter_ms(3, 100, 1000, r);
    assert(j >= 0 && j <= 800);

    // CircuitBreaker
    var cb = rate::cb_init(2, 2, 5000000000);
    assert(rate::cb_state(cb) == rate::CB_CLOSED && rate::cb_allow(cb, 0));
    rate::cb_on_failure(cb, 1000);
    assert(rate::cb_state(cb) == rate::CB_CLOSED);
    rate::cb_on_failure(cb, 2000);
    assert(rate::cb_state(cb) == rate::CB_OPEN);
    assert(!rate::cb_allow(cb, 1000000000));
    // After cooldown -> HALF_OPEN
    assert(rate::cb_allow(cb, 6000000000) && rate::cb_state(cb) == rate::CB_HALF_OPEN);
    // Failure in HALF_OPEN -> immediately re-opens
    rate::cb_on_failure(cb, 6000000000);
    assert(rate::cb_state(cb) == rate::CB_OPEN);
    // Second cooldown -> HALF_OPEN -> 2 successes -> CLOSED
    assert(rate::cb_allow(cb, 12000000000) && rate::cb_state(cb) == rate::CB_HALF_OPEN);
    rate::cb_on_success(cb);
    assert(rate::cb_state(cb) == rate::CB_HALF_OPEN);
    rate::cb_on_success(cb);
    assert(rate::cb_state(cb) == rate::CB_CLOSED);
    print("rate: ok");
}

fn main() {
    test_semver();
    test_jwt();
    test_dotenv();
    test_rate();
}
