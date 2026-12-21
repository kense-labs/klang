import std;
import path;
import url;
import uuid;
import hash;
import crypto;
import hex;

fn test_path() {
    assert(path::is_sep('/') && path::is_sep('\\') && !path::is_sep('a'));
    assert(path::is_abs("/a/b") && path::is_abs("C:/foo") && path::is_abs("d:\\bar"));
    assert(!path::is_abs("") && !path::is_abs("a/b") && !path::is_abs("C:rel"));

    var out: u8[>..] = [];
    path::clean("", out);
    assert(out[..] == ".");
    out.clear();
    path::clean("/a/b/../c/./d//e/", out);
    assert(out[..] == "/a/c/d/e");
    out.clear();
    path::clean("../../a/../b", out);
    assert(out[..] == "../../b");
    out.clear();
    path::clean("C:\\foo\\bar\\..\\baz", out);
    assert(out[..] == "C:/foo/baz");
    out.clear();
    path::clean("a/..", out);
    assert(out[..] == ".");
    out.clear();
    path::clean("/../../x", out);
    assert(out[..] == "/x");

    out.clear();
    path::join("/var/log", "app/out.log", out);
    assert(out[..] == "/var/log/app/out.log");
    out.clear();
    path::join("/var/log/", "", out);
    assert(out[..] == "/var/log");
    out.clear();
    path::join("/var/log", "/etc/hosts", out);
    assert(out[..] == "/etc/hosts");
    out.clear();
    path::join("", "a/b", out);
    assert(out[..] == "a/b");
    out.clear();
    path::join3("/srv", "www", "index.html", out);
    assert(out[..] == "/srv/www/index.html");

    // safe_join traversal protection
    out.clear();
    assert(path::safe_join("/srv/data", "sub/file.txt", out) && out[..] == "/srv/data/sub/file.txt");
    out.clear();
    assert(path::safe_join("/srv/data", ".", out) && out[..] == "/srv/data");
    out.clear();
    assert(path::safe_join("/", "a/b", out) && out[..] == "/a/b");
    out.clear();
    assert(!path::safe_join("", "a", out));
    assert(!path::safe_join("/srv", "../etc/passwd", out));
    assert(!path::safe_join("/srv", "a/../../etc/passwd", out));
    assert(!path::safe_join("/srv", "/etc/passwd", out));
    assert(!path::safe_join("/srv", "C:evil", out));
    var nul_path: u8[3] = ['a', 0, 'b'];
    assert(!path::safe_join("/srv", nul_path[..], out));
    assert(!path::safe_join(nul_path[..], "a", out));

    // base / dir / ext / stem / with_ext
    assert(path::base("/a/b/file.tar.gz") == "file.tar.gz");
    assert(path::base("/a/b/") == "b");
    assert(path::base("///") == "/");
    assert(path::base("") == ".");
    assert(path::dir("/a/b/file.txt") == "/a/b");
    assert(path::dir("file.txt") == ".");
    assert(path::dir("/file.txt") == "/");
    assert(path::dir("///") == "/");
    assert(path::dir("") == ".");
    assert(path::ext("a/b.tar.gz") == ".gz");
    assert(path::ext(".bashrc") == "");
    assert(path::ext("README") == "");
    assert(path::stem("a/b.txt") == "b");
    assert(path::stem(".bashrc") == ".bashrc");

    out.clear();
    path::with_ext("/a/b.txt", "md", out);
    assert(out[..] == "/a/b.md");
    out.clear();
    path::with_ext("/a/b.txt", ".json", out);
    assert(out[..] == "/a/b.json");
    out.clear();
    path::with_ext("/a/b.txt", "", out);
    assert(out[..] == "/a/b");

    // relative
    out.clear();
    assert(path::relative("/a/b/c", "/a/d/e", out) && out[..] == "../../d/e");
    out.clear();
    assert(path::relative("/a/b", "/a/b", out) && out[..] == ".");
    out.clear();
    assert(path::relative("C:/a/b", "C:/a/c", out) && out[..] == "../c");
    out.clear();
    assert(!path::relative("/a/b", "a/b", out));
    assert(!path::relative("C:/a", "D:/a", out));
    assert(!path::relative("C:/a", "/a", out));
    assert(!path::relative("../a", "b", out));

    // glob matching
    assert(path::match_glob("*.k", "main.k"));
    assert(!path::match_glob("*.k", "dir/main.k"));
    assert(path::match_glob("src/?a*.k", "src/main.k"));
    assert(path::match_glob("file[0-9].txt", "file7.txt"));
    assert(!path::match_glob("file[0-9].txt", "filea.txt"));
    assert(path::match_glob("file[!0-9].txt", "filea.txt"));
    assert(!path::match_glob("file[!0-9].txt", "file3.txt"));
    assert(path::match_glob("[abc]x", "bx"));
    assert(!path::match_glob("[abc", "a"));
    assert(path::match_glob("a***", "a"));
    print("path: ok");
}

fn test_url() {
    var enc: u8[>..] = [];
    url::percent_encode("hello world/a~b_c-1.2", enc);
    assert(enc[..] == "hello%20world%2Fa~b_c-1.2");
    var dec: u8[>..] = [];
    assert(url::percent_decode(enc[..], dec) && dec[..] == "hello world/a~b_c-1.2");
    var bad: u8[>..] = [];
    bad.append("keep");
    assert(!url::percent_decode("abc%2", bad) && bad[..] == "keep");
    assert(!url::percent_decode("abc%ZZ", bad) && bad[..] == "keep");

    enc.clear();
    url::percent_encode_query("a b+c=1", enc);
    assert(enc[..] == "a+b%2Bc%3D1");
    dec.clear();
    assert(url::percent_decode_query(enc[..], dec) && dec[..] == "a b+c=1");

    var u = url::Url { .. };
    assert(url::parse("HTTPS://user:pw@Example.COM:8443/v1/items?a=1&b=hello+world#top", u));
    assert(u.scheme[..] == "https");
    assert(u.userinfo[..] == "user:pw");
    assert(u.host[..] == "example.com");
    assert(u.has_port && u.port == 8443);
    assert(u.path[..] == "/v1/items");
    assert(u.query[..] == "a=1&b=hello+world");
    assert(u.fragment[..] == "top");
    var ser: u8[>..] = [];
    url::format(u, ser);
    assert(ser[..] == "https://user:pw@example.com:8443/v1/items?a=1&b=hello+world#top");

    // IPv6 URL roundtrip
    assert(url::parse("http://[::1]:8080/health", u));
    assert(u.host[..] == "::1" && u.has_port && u.port == 8080 && u.path[..] == "/health");
    ser.clear();
    url::format(u, ser);
    assert(ser[..] == "http://[::1]:8080/health");

    // Reject malformed URLs
    assert(!url::parse("", u));
    assert(!url::parse("http://bad host/", u));
    assert(!url::parse("http:///nohost", u));
    assert(!url::parse("http://[::1/bad", u));
    assert(!url::parse("http://[::1]x", u));
    assert(!url::parse("http://[::1]:", u));
    assert(!url::parse("http://[::1]:99999", u));
    assert(!url::parse("http://[::1]:ab", u));
    assert(!url::parse("http://host:", u));
    assert(!url::parse("http://host:99999", u));
    assert(!url::parse("http://host:ab", u));
    assert(!url::parse("http://:80/", u));

    // RFC 3986 §5.2 relative resolution
    var r: u8[>..] = [];
    assert(url::resolve("https://a.com/b/c/d;p?q", "g", r) && r[..] == "https://a.com/b/c/g");
    r.clear();
    assert(url::resolve("https://a.com/b/c/d;p?q", "../g", r) && r[..] == "https://a.com/b/g");
    r.clear();
    assert(url::resolve("https://a.com/b/c/d", "/root/./x/../y/", r) && r[..] == "https://a.com/root/y/");
    r.clear();
    assert(url::resolve("https://a.com/b/c?q=1", "?y=2#s", r) && r[..] == "https://a.com/b/c?y=2#s");
    r.clear();
    assert(url::resolve("https://a.com/b/c?q=1", "#frag", r) && r[..] == "https://a.com/b/c?q=1#frag");
    r.clear();
    assert(url::resolve("https://a.com/b", "//cdn.example.com/app.js", r) && r[..] == "https://cdn.example.com/app.js");
    r.clear();
    assert(url::resolve("https://a.com", "rel", r) && r[..] == "https://a.com/rel");
    r.clear();
    assert(url::resolve("https://a.com/b", "http://other.org/z", r) && r[..] == "http://other.org/z");
    r.clear();
    assert(!url::resolve("", "g", r));

    // Query build & lookup
    var qs: u8[>..] = [];
    url::query_append(qs, "q", "k lang");
    url::query_append(qs, "page", "2");
    assert(qs[..] == "q=k+lang&page=2");
    var val: u8[>..] = [];
    assert(url::query_get(qs[..], "q", val) && val[..] == "k lang");
    val.clear();
    assert(url::query_get("flag&k=v", "flag", val) && val.len == 0);
    assert(!url::query_get(qs[..], "missing", val));
    print("url: ok");
}

fn test_uuid() {
    let z = uuid::nil();
    let m = uuid::max();
    assert(uuid::is_nil(z) && !uuid::is_nil(m));
    assert(uuid::variant(z) == 0 && uuid::variant(m) == 3);
    assert(uuid::timestamp_ms(z) == -1);

    let u4 = uuid::v4();
    assert(uuid::version(u4) == 4 && uuid::variant(u4) == 2 && !uuid::is_nil(u4));

    let u7a = uuid::v7_at_ms(1700000000000);
    let u7b = uuid::v7_at_ms(1700000000001);
    let u7_now = uuid::v7();
    let u7_zero = uuid::v7_at_ms(-5);
    assert(uuid::version(u7a) == 7 && uuid::variant(u7a) == 2);
    assert(uuid::timestamp_ms(u7a) == 1700000000000);
    assert(uuid::timestamp_ms(u7_zero) == 0);
    assert(uuid::timestamp_ms(u7_now) > 0);
    assert(uuid::cmp(u7a, u7b) == -1 && uuid::cmp(u7b, u7a) == 1 && uuid::cmp(u7a, u7a) == 0);

    let d1 = uuid::v8_sha256(z, "kense-labs/klang");
    let d2 = uuid::v8_sha256(z, "kense-labs/klang");
    let d3 = uuid::v8_sha256(z, "other");
    assert(uuid::version(d1) == 8 && uuid::variant(d1) == 2);
    assert(uuid::eq(d1, d2) && !uuid::eq(d1, d3));

    var s: u8[>..] = [];
    uuid::format(u4, s);
    assert(s.len == 36);
    let p1, ok1 = uuid::parse(s[..]);
    assert(ok1 && uuid::eq(p1, u4));

    var su: u8[>..] = [];
    uuid::format_upper(u4, su);
    let p2, ok2 = uuid::parse(su[..]);
    assert(ok2 && uuid::eq(p2, u4));

    var urn: u8[>..] = [];
    uuid::format_urn(u4, urn);
    let p3, ok3 = uuid::parse(urn[..]);
    assert(ok3 && uuid::eq(p3, u4));

    let p4, ok4 = uuid::parse("{01234567-89ab-cdef-0123-456789abcdef}");
    assert(ok4 && p4.bytes[0] == 0x01 && p4.bytes[15] == 0xef);
    let p5, ok5 = uuid::parse("0123456789abcdef0123456789abcdef");
    assert(ok5 && uuid::eq(p4, p5));

    let _, bad1 = uuid::parse("short");
    let _, bad2 = uuid::parse("01234567X89ab-cdef-0123-456789abcdef");
    let _, bad3 = uuid::parse("01234567-89ab-cdef-0123-456789abcdeZ");
    let _, bad4 = uuid::parse("0123456789abcdef0123456789abcdeZ");
    assert(!bad1 && !bad2 && !bad3 && !bad4);
    print("uuid: ok");
}

fn test_hash_and_crypto() {
    // CRC-32 IEEE, CRC-32C Castagnoli, Adler-32, FNV-1a 64-bit
    assert(hash::crc32("123456789") == 0xcbf43926);
    assert(hash::crc32c("123456789") == 0xe3069283);
    assert(hash::adler32("123456789") == 0x091e01de);
    assert(hash::adler32("Wikipedia") == 0x11e60398);
    // Test Adler-32 > 5552 byte NMAX boundary
    var big: u8[>..] = [];
    big.resize(6000, 'A');
    assert(hash::adler32(big[..]) != 0);
    assert(hash::fnv1a_64("") == 0xcbf29ce484222325);
    assert(hash::fnv1a_64("foobar") == 0x85944171f73967e8);

    // Official SipHash-2-4 test vectors (k = 00..0f)
    let k0: u64 = 0x0706050403020100;
    let k1: u64 = 0x0f0e0d0c0b0a0908;
    assert(hash::siphash24(k0, k1, "") == 0x726fdb47dd0e0e31);
    var v15: u8[15] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14];
    assert(hash::siphash24(k0, k1, v15[..]) == 0xa129ca6149be45e5);

    // FIPS 180-4 SHA-512
    var h512: u8[>..] = [];
    crypto::sha512_hex("", h512);
    assert(h512[..] == "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e");
    h512.clear();
    crypto::sha512_hex("abc", h512);
    assert(h512[..] == "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f");
    // Multi-block + >=112-byte padding branch
    var st = crypto::sha512_init();
    var m120: u8[>..] = [];
    m120.resize(120, 'x');
    crypto::sha512_update(st, m120[..]);
    crypto::sha512_update(st, m120[..]);
    let _ = crypto::sha512_final(st);

    // RFC 4231 HMAC-SHA512 TC2 + long key (>128 bytes)
    let mac = crypto::hmac_sha512("Jefe", "what do ya want for nothing?");
    var mac_hex: u8[>..] = [];
    hex::encode(mac_hex, mac[..]);
    assert(mac_hex[..] == "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737");
    var long_key: u8[>..] = [];
    long_key.resize(140, 0xaa);
    let _ = crypto::hmac_sha512(long_key[..], "msg");

    // RFC 6070 PBKDF2-HMAC-SHA256
    var dk: u8[>..] = [];
    assert(!crypto::pbkdf2_hmac_sha256("p", "s", 0, 32, dk));
    assert(crypto::pbkdf2_hmac_sha256("p", "s", 1, 0, dk) && dk.len == 0);
    assert(crypto::pbkdf2_hmac_sha256("password", "salt", 1, 32, dk));
    var dk_hex: u8[>..] = [];
    hex::encode(dk_hex, dk[..]);
    assert(dk_hex[..] == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b");
    dk.clear();
    dk_hex.clear();
    assert(crypto::pbkdf2_hmac_sha256("password", "salt", 2, 32, dk));
    hex::encode(dk_hex, dk[..]);
    assert(dk_hex[..] == "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43");
    print("hash_crypto: ok");
}

fn main() {
    test_path();
    test_url();
    test_uuid();
    test_hash_and_crypto();
}
