// Wave 9 stdlib tests: crypto.xchacha20, crypto.sha3, encoding.html, http.headers.

import std;
import hex;
import crypto.xchacha20;
import crypto.sha3;
import encoding.html;
import http.headers;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn from_hex(s: const u8[:], out: u8[>..]&) {
    out.resize(0);
    assert(hex::decode(out, s));
}

fn test_xchacha20() {
    // Official draft-irtf-cfrg-xchacha Section 2.2.1 HChaCha20 vector.
    var hk:    u8[>..] = [];
    var hn:    u8[>..] = [];
    var exp_h: u8[>..] = [];
    from_hex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f", hk);
    from_hex("000000090000004a0000000031415927", hn);
    from_hex("82413b4227b27bfed30e42508a877d73a0f9e4d58a74a853c12ec41326d3ecdc", exp_h);
    var sub: u8[32] = [0; 32];
    assert(xchacha20::hchacha20(hk[..], hn[..], sub[..]));
    assert(eq_bytes(sub[..], exp_h[..]));
    assert(!xchacha20::hchacha20("short", hn[..], sub[..]));

    // Official draft-irtf-cfrg-xchacha Appendix A.3.1 XChaCha20-Poly1305 vector.
    var key:     u8[>..] = [];
    var nonce:   u8[>..] = [];
    var aad:     u8[>..] = [];
    var exp_ct:  u8[>..] = [];
    var exp_tag: u8[>..] = [];
    from_hex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f", key);
    from_hex("404142434445464748494a4b4c4d4e4f5051525354555657", nonce);
    from_hex("50515253c0c1c2c3c4c5c6c7", aad);
    let pt = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    from_hex("bd6d179d3e83d43b9576579493c0e939572a1700252bfaccbed2902c21396cbb731c7f1b0b4aa6440bf3a82f4eda7e39ae64c6708c54c216cb96b72e1213b4522f8c9ba40db5d945b11b69b982c1bb9e3f3fac2bc369488f76b2383565d3fff921f9664c97637da9768812f615c68b13b52e", exp_ct);
    from_hex("c0875924c1c7987947deafd8780acf49", exp_tag);

    var sealed: u8[>..] = [];
    assert(xchacha20::seal(key[..], nonce[..], aad[..], pt, sealed));
    assert(sealed.len == pt.len + 16);
    assert(eq_bytes(sealed[0..pt.len], exp_ct[..]));
    assert(eq_bytes(sealed[pt.len..], exp_tag[..]));

    var opened: u8[>..] = [];
    assert(xchacha20::open(key[..], nonce[..], aad[..], sealed[..], opened));
    assert(eq_bytes(opened[..], pt));

    // Tampered ciphertext/tag & invalid key/nonce length rejections.
    sealed[sealed.len - 1] ^= 0x01;
    var bad: u8[>..] = [];
    assert(!xchacha20::open(key[..], nonce[..], aad[..], sealed[..], bad));
    assert(bad.len == 0);
    assert(!xchacha20::seal("short", nonce[..], "", pt, bad));
    assert(!xchacha20::open("short", nonce[..], "", sealed[..], bad));
    print("xchacha20 ok");
}

fn test_sha3() {
    // Official NIST FIPS 202 vectors.
    let d256_empty = sha3::sum256("");
    var h: u8[>..] = [];
    hex::encode(h, d256_empty[..]);
    assert(eq_bytes(h[..], "a7ffc6f8bf1ed76651c14756a061d662f580ff4de43b49fa82d80a4b80f8434a"));

    let d256_abc = sha3::sum256("abc");
    h.resize(0);
    hex::encode(h, d256_abc[..]);
    assert(eq_bytes(h[..], "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532"));

    let d512_empty = sha3::sum512("");
    h.resize(0);
    hex::encode(h, d512_empty[..]);
    assert(eq_bytes(h[..], "a69f73cca23a9ac5c8b567dc185a756e97c982164fe25859e0d1dcc1475c80a615b2123af1f5f94c11e3e9402c3ac558f500199d95b6d3e301758586281dcd26"));

    var sk128: u8[>..] = [];
    sha3::shake128("", 32, sk128);
    h.resize(0);
    hex::encode(h, sk128[..]);
    assert(eq_bytes(h[..], "7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26"));

    var sk256: u8[>..] = [];
    sha3::shake256("", 64, sk256);
    h.resize(0);
    hex::encode(h, sk256[..]);
    assert(eq_bytes(h[..], "46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762fd75dc4ddd8c0f200cb05019d67b592f6fc821c49479ab48640292eacb3b7c4be"));

    // Multi-block absorb (>136B) and multi-block XOF squeeze (>168B) + edge cases.
    var big_msg: u8[>..] = [];
    for i in 200 { big_msg.push('a'); }
    var st = sha3::State { .. };
    sha3::init_shake128(st);
    sha3::update(st, big_msg[0..100]);
    sha3::update(st, big_msg[100..200]);
    var xof_a: u8[>..] = [];
    sha3::squeeze(st, 0, xof_a);
    assert(xof_a.len == 0);
    sha3::squeeze(st, 200, xof_a);
    sha3::update(st, "ignored-after-finalize");
    var xof_b: u8[>..] = [];
    sha3::shake128(big_msg[..], 200, xof_b);
    assert(eq_bytes(xof_a[..], xof_b[..]));
    print("sha3 ok");
}

fn test_html() {
    var out: u8[>..] = [];
    html::escape("<script>alert(\"x\" & 'y')</script>", out);
    assert(eq_bytes(out[..], "&lt;script&gt;alert(&quot;x&quot; &amp; &#39;y&#39;)&lt;/script&gt;"));

    var dec: u8[>..] = [];
    html::unescape(out[..], dec);
    assert(eq_bytes(dec[..], "<script>alert(\"x\" & 'y')</script>"));

    // All named entities, decimal, lower/upper hex, and verbatim malformed/unknown sequences.
    dec.resize(0);
    html::unescape("&apos;&nbsp;&copy;&reg;&ndash;&mdash;&hellip;&#65;&#x62;&#X43;&#x1f600;", dec);
    assert(eq_bytes(dec[..], "'\xc2\xa0\xc2\xa9\xc2\xae\xe2\x80\x93\xe2\x80\x94\xe2\x80\xa6AbC\xf0\x9f\x98\x80"));

    dec.resize(0);
    let verbatim = "&unknown; &a&b; &#; &#x; &#xZZ; &#12a; &#0; &#x110000; &#x1234567; &#99999999; &unterminated";
    html::unescape(verbatim, dec);
    assert(eq_bytes(dec[..], verbatim));
    print("html ok");
}

fn test_http_headers() {
    // Basic Auth.
    var auth: u8[>..] = [];
    http_headers::format_basic_auth("aladdin", "open sesame", auth);
    assert(eq_bytes(auth[..], "Basic YWxhZGRpbjpvcGVuIHNlc2FtZQ=="));
    var user: u8[>..] = [];
    var pass: u8[>..] = [];
    assert(http_headers::parse_basic_auth("  basic  YWxhZGRpbjpvcGVuIHNlc2FtZQ==  ", user, pass));
    assert(eq_bytes(user[..], "aladdin") && eq_bytes(pass[..], "open sesame"));

    user.resize(0);
    pass.resize(0);
    auth.resize(0);
    http_headers::format_basic_auth("", "", auth);
    assert(http_headers::parse_basic_auth(auth[..], user, pass));
    assert(user.len == 0 && pass.len == 0);

    assert(!http_headers::parse_basic_auth("Bearer tok", user, pass));
    assert(!http_headers::parse_basic_auth("Basic !!!", user, pass));
    assert(!http_headers::parse_basic_auth("Basic bm9jb2xvbg==", user, pass)); // "nocolon"

    // Bearer token.
    let tok, ok_b = http_headers::parse_bearer_token("  BEARER   eyJhbGciOiJIUzI1NiJ9  ");
    assert(ok_b && eq_bytes(tok, "eyJhbGciOiJIUzI1NiJ9"));
    let _, bad_b1 = http_headers::parse_bearer_token("Basic abc");
    let _, bad_b2 = http_headers::parse_bearer_token("Bearer   ");
    let _, bad_b3 = http_headers::parse_bearer_token("Bearer a b");
    assert(!bad_b1 && !bad_b2 && !bad_b3);

    // Byte Range & Content-Range.
    var rs: i64 = 0;
    var re: i64 = 0;
    assert(http_headers::parse_range("bytes=0-499", 1000, rs, re) && rs == 0 && re == 499);
    assert(http_headers::parse_range("bytes=500-", 1000, rs, re) && rs == 500 && re == 999);
    assert(http_headers::parse_range("bytes=-200", 1000, rs, re) && rs == 800 && re == 999);
    assert(http_headers::parse_range("bytes=-9999", 1000, rs, re) && rs == 0 && re == 999);
    assert(http_headers::parse_range("bytes=0-9999", 1000, rs, re) && rs == 0 && re == 999);
    assert(!http_headers::parse_range("bytes=0-10", 0, rs, re));
    assert(!http_headers::parse_range("items=0-10", 100, rs, re));
    assert(!http_headers::parse_range("bytes=0-1,2-3", 100, rs, re));
    assert(!http_headers::parse_range("bytes=50", 100, rs, re));
    assert(!http_headers::parse_range("bytes=-0", 100, rs, re));
    assert(!http_headers::parse_range("bytes=100-", 100, rs, re));
    assert(!http_headers::parse_range("bytes=50-10", 100, rs, re));
    assert(!http_headers::parse_range("bytes=99999999999999999999-", 100, rs, re));
    assert(!http_headers::parse_range("bytes=ab-10", 100, rs, re));

    var cr: u8[>..] = [];
    assert(http_headers::format_content_range(0, 499, 1000, cr));
    assert(eq_bytes(cr[..], "bytes 0-499/1000"));
    assert(!http_headers::format_content_range(-1, 10, 100, cr));

    // Accept-Encoding q-value negotiation.
    assert(http_headers::accepts_encoding("gzip, deflate, br", "GZIP"));
    assert(!http_headers::accepts_encoding("gzip;q=0, *;q=1.0", "gzip"));
    assert(http_headers::accepts_encoding("gzip;q=0, *;q=1.0", "br"));
    assert(http_headers::accepts_encoding("zstd;foo=1;Q=0.75, br;q=1, def;q=1.000", "zstd"));
    assert(http_headers::accepts_encoding("br;q=1, def;q=1.000", "br"));
    assert(http_headers::accepts_encoding("br;q=1, def;q=1.000", "def"));
    assert(!http_headers::accepts_encoding("gzip;q=0.0", "gzip"));
    assert(!http_headers::accepts_encoding("gzip;q=", "gzip"));
    assert(!http_headers::accepts_encoding("gzip;q=1x", "gzip"));
    assert(!http_headers::accepts_encoding("gzip;q=1.5", "gzip"));
    assert(!http_headers::accepts_encoding("gzip;q=0x", "gzip"));
    assert(!http_headers::accepts_encoding("gzip;q=0.a", "gzip"));
    assert(!http_headers::accepts_encoding("gzip;q=2", "gzip"));
    assert(http_headers::accepts_encoding("gzip;level=5", "gzip"));
    assert(!http_headers::accepts_encoding("gzip", ""));
    print("http_headers ok");
}

fn main() {
    test_xchacha20();
    test_sha3();
    test_html();
    test_http_headers();
}
