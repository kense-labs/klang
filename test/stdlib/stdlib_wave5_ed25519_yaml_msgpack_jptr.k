import std;
import hex;
import json;
import crypto.ed25519;
import encoding.yaml;
import encoding.msgpack;
import json.pointer;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn test_ed25519() {
    // Official RFC 8032 §7.1 Test Vector 1 (empty message)
    var seed1: u8[>..] = [];
    assert(hex::decode(seed1, "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"));
    var pub1: u8[32] = [0; 32];
    assert(ed25519::public_key(seed1[..], pub1[..]));
    var pub1_hex: u8[>..] = [];
    hex::encode(pub1_hex, pub1[..]);
    assert(str_eq(pub1_hex[..], "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"));

    var sig1: u8[64] = [0; 64];
    assert(ed25519::sign(seed1[..], "", sig1[..]));
    var sig1_hex: u8[>..] = [];
    hex::encode(sig1_hex, sig1[..]);
    assert(str_eq(
        sig1_hex[..],
        "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
    ));
    assert(ed25519::verify(pub1[..], "", sig1[..]));
    assert(!ed25519::verify(pub1[..], "tampered", sig1[..]));

    // Official RFC 8032 §7.1 Test Vector 2 (1-byte message 0x72)
    var seed2: u8[>..] = [];
    assert(hex::decode(seed2, "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb"));
    var pub2: u8[32] = [0; 32];
    assert(ed25519::public_key(seed2[..], pub2[..]));
    var pub2_hex: u8[>..] = [];
    hex::encode(pub2_hex, pub2[..]);
    assert(str_eq(pub2_hex[..], "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"));

    let msg2: u8[1] = [0x72];
    var sig2: u8[64] = [0; 64];
    assert(ed25519::sign(seed2[..], msg2[..], sig2[..]));
    var sig2_hex: u8[>..] = [];
    hex::encode(sig2_hex, sig2[..]);
    assert(str_eq(
        sig2_hex[..],
        "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00",
    ));
    assert(ed25519::verify(pub2[..], msg2[..], sig2[..]));

    // Edge cases: bad lengths, non-canonical S >= L, non-canonical y >= p, non-curve point, x=0 sign=1
    assert(!ed25519::public_key("short", pub1[..]));
    assert(!ed25519::sign("short", "", sig1[..]));
    assert(!ed25519::verify("short", "", sig1[..]));

    var bad_s = sig1;
    bad_s[63] = 0xff; // S >= L rejected
    assert(!ed25519::verify(pub1[..], "", bad_s[..]));

    var bad_y: u8[32] = [0xff; 32]; // y >= p rejected
    bad_y[31] = 0x7f;
    assert(!ed25519::verify(bad_y[..], "", sig1[..]));

    var bad_r = sig1;
    bad_r[0] = 2; for i in 31 { bad_r[i + 1] = 0; } // y = 2 has no square root x on Ed25519
    assert(!ed25519::verify(pub1[..], "", bad_r[..]));

    var bad_zero_neg: u8[32] = [0; 32];
    bad_zero_neg[0] = 1;
    bad_zero_neg[31] = 0x80; // y = 1 => x = 0, sign bit 1 rejected
    assert(!ed25519::verify(bad_zero_neg[..], "", sig1[..]));
}

fn test_yaml() {
    let src = "---\n# Top comment\napp:\n  name: \"kstack\\n\\t\\r\\\"\\\\\"\n  port: 8080 # inline\n  enabled: true\n  debug: false\n  tag: 'v1.0'\n  hosts:\n    - alpha\n    - 'beta'\n  ports: [80, \"443\", '8443']\n...\n";
    var doc = yaml::Doc { .. };
    assert(yaml::parse(src, doc));
    assert(yaml::has(doc, "app.name") && !yaml::has(doc, "missing"));

    var s: u8[>..] = [];
    assert(yaml::get_str(doc, "app.name", s) && str_eq(s[..], "kstack\n\t\r\"\\"));
    assert(yaml::get_str(doc, "app.tag", s) && str_eq(s[..], "v1.0"));
    assert(!yaml::get_str(doc, "app.hosts", s));

    var iv: i64 = 0;
    assert(yaml::get_i64(doc, "app.port", iv) && iv == 8080);
    assert(!yaml::get_i64(doc, "app.tag", iv));
    assert(!yaml::get_i64(doc, "missing", iv));

    var bv = false;
    assert(yaml::get_bool(doc, "app.enabled", bv) && bv == true);
    assert(yaml::get_bool(doc, "app.debug", bv) && bv == false);
    assert(!yaml::get_bool(doc, "app.tag", bv));
    assert(!yaml::get_bool(doc, "missing", bv));

    assert(yaml::list_len(doc, "app.hosts") == 2);
    assert(yaml::list_get(doc, "app.hosts", 0, s) && str_eq(s[..], "alpha"));
    assert(yaml::list_get(doc, "app.hosts", 1, s) && str_eq(s[..], "beta"));
    assert(!yaml::list_get(doc, "app.hosts", 2, s));
    assert(!yaml::list_get(doc, "app.name", 0, s));
    assert(yaml::list_len(doc, "app.name") == -1);

    assert(yaml::list_len(doc, "app.ports") == 3);
    assert(yaml::list_get(doc, "app.ports", 1, s) && str_eq(s[..], "443"));

    // Error handling
    assert(!yaml::parse("\tbad: 1\n", doc) && doc.error_line == 1);
    assert(!yaml::parse("- orphan\n", doc));
    assert(!yaml::parse("a:\n  - \"bad\n", doc));
    assert(!yaml::parse("no_colon_here\n", doc));
    assert(!yaml::parse("a: [1, 2\n", doc));
    assert(!yaml::parse("a: [\"bad]\n", doc));
    assert(!yaml::parse("a: \"bad\\q\"\n", doc));
    assert(!yaml::parse("a: \"bad\\\n", doc));
    assert(!yaml::parse("a: \"unclosed\n", doc));
    assert(!yaml::parse("a: 'unclosed\n", doc));
    assert(!yaml::parse("a: \"\n", doc));

    // Nesting depth > 16
    var deep: u8[>..] = [];
    for d in 18 {
        for _ in d * 2 { deep.push(' '); }
        deep.append("k:\n");
    }
    assert(!yaml::parse(deep[..], doc));
}

fn test_msgpack() {
    var buf: u8[>..] = [];
    msgpack::encode_nil(buf);
    msgpack::encode_bool(true, buf);
    msgpack::encode_bool(false, buf);
    msgpack::encode_uint(42, buf);
    msgpack::encode_uint(200, buf);
    msgpack::encode_uint(50000, buf);
    msgpack::encode_uint(1000000, buf);
    msgpack::encode_uint(1000000000000, buf);
    msgpack::encode_int(7, buf);
    msgpack::encode_int(-5, buf);
    msgpack::encode_int(-100, buf);
    msgpack::encode_int(-10000, buf);
    msgpack::encode_int(-1000000, buf);
    msgpack::encode_int(-1000000000000, buf);
    msgpack::encode_f32(1.5, buf);
    msgpack::encode_f64(2.25, buf);
    msgpack::encode_str("hi", buf);
    var s40: u8[>..] = []; for _ in 40 { s40.push('a'); }
    msgpack::encode_str(s40[..], buf);
    var s300: u8[>..] = []; for _ in 300 { s300.push('b'); }
    msgpack::encode_str(s300[..], buf);
    msgpack::encode_bin("raw", buf);
    msgpack::encode_bin(s300[..], buf);
    msgpack::encode_array_hdr(2, buf);
    msgpack::encode_int(1, buf);
    msgpack::encode_int(2, buf);
    msgpack::encode_map_hdr(1, buf);
    msgpack::encode_str("k", buf);
    msgpack::encode_bool(true, buf);

    var dec = msgpack::decoder_new(buf[..]);
    assert(msgpack::decode_nil(dec));
    var bv = false;
    assert(msgpack::decode_bool(dec, bv) && bv == true);
    assert(msgpack::decode_bool(dec, bv) && bv == false);
    var uv: u64 = 0;
    assert(msgpack::decode_uint(dec, uv) && uv == 42);
    assert(msgpack::decode_uint(dec, uv) && uv == 200);
    assert(msgpack::decode_uint(dec, uv) && uv == 50000);
    assert(msgpack::decode_uint(dec, uv) && uv == 1000000);
    assert(msgpack::decode_uint(dec, uv) && uv == 1000000000000);
    var iv: i64 = 0;
    assert(msgpack::decode_int(dec, iv) && iv == 7);
    assert(msgpack::decode_int(dec, iv) && iv == -5);
    assert(msgpack::decode_int(dec, iv) && iv == -100);
    assert(msgpack::decode_int(dec, iv) && iv == -10000);
    assert(msgpack::decode_int(dec, iv) && iv == -1000000);
    assert(msgpack::decode_int(dec, iv) && iv == -1000000000000);
    var f32v: f32 = 0.0;
    assert(msgpack::decode_f32(dec, f32v) && f32v > 1.49 && f32v < 1.51);
    var f64v: f64 = 0.0;
    assert(msgpack::decode_f64(dec, f64v) && f64v > 2.24 && f64v < 2.26);
    var s: u8[>..] = [];
    assert(msgpack::decode_str(dec, s) && str_eq(s[..], "hi"));
    s.clear(); assert(msgpack::decode_str(dec, s) && s.len == 40);
    s.clear(); assert(msgpack::decode_str(dec, s) && s.len == 300);
    s.clear(); assert(msgpack::decode_bin(dec, s) && str_eq(s[..], "raw"));
    s.clear(); assert(msgpack::decode_bin(dec, s) && s.len == 300);
    var cnt: u32 = 0;
    assert(msgpack::decode_array_hdr(dec, cnt) && cnt == 2);
    assert(msgpack::decode_int(dec, iv) && iv == 1);
    assert(msgpack::decode_int(dec, iv) && iv == 2);
    assert(msgpack::decode_map_hdr(dec, cnt) && cnt == 1);
    s.clear(); assert(msgpack::decode_str(dec, s) && str_eq(s[..], "k"));
    assert(msgpack::decode_bool(dec, bv) && bv == true);
    assert(dec.pos == buf.len);

    // Also test uint->int promotion, array16/array32/map16/map32/str32/bin32 headers & skip_value
    var extra: u8[>..] = [];
    msgpack::encode_uint(200, extra); // decoded via decode_int
    msgpack::encode_array_hdr(20, extra); for _ in 20 { msgpack::encode_nil(extra); }
    msgpack::encode_map_hdr(20, extra); for _ in 20 { msgpack::encode_int(1, extra); msgpack::encode_int(2, extra); }
    var ed = msgpack::decoder_new(extra[..]);
    assert(msgpack::decode_int(ed, iv) && iv == 200);
    assert(msgpack::skip_value(ed));
    assert(msgpack::skip_value(ed));
    assert(ed.pos == extra.len);

    // Skip over entire first buffer
    var sd = msgpack::decoder_new(buf[..]);
    while sd.pos < buf.len { assert(msgpack::skip_value(sd)); }

    // Header 32-bit variants + error/DoS checks
    var h32: u8[>..] = [];
    msgpack::encode_array_hdr(70000, h32);
    var d_a32 = msgpack::decoder_new(h32[..]);
    assert(msgpack::decode_array_hdr(d_a32, cnt) && cnt == 70000);
    var d_a32s = msgpack::decoder_new(h32[..]);
    assert(!msgpack::skip_value(d_a32s));

    h32.clear(); msgpack::encode_map_hdr(70000, h32);
    var d_m32 = msgpack::decoder_new(h32[..]);
    assert(msgpack::decode_map_hdr(d_m32, cnt) && cnt == 70000);
    var d_m32s = msgpack::decoder_new(h32[..]);
    assert(!msgpack::skip_value(d_m32s));

    let str32_hdr: u8[6] = [0xdb, 0, 0, 0, 1, 'z'];
    var ds32 = msgpack::decoder_new(str32_hdr[..]);
    s.clear(); assert(msgpack::decode_str(ds32, s) && str_eq(s[..], "z"));

    let bin32_hdr: u8[6] = [0xc6, 0, 0, 0, 1, 0x7f];
    var db32 = msgpack::decoder_new(bin32_hdr[..]);
    s.clear(); assert(msgpack::decode_bin(db32, s) && s.len == 1);

    // Big uint > i64.max rejected by decode_int, accepted by skip_value
    let umax: u8[9] = [0xcf, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff];
    var du = msgpack::decoder_new(umax[..]);
    assert(!msgpack::decode_int(du, iv) && du.pos == 0);
    assert(msgpack::skip_value(du));

    // Empty / invalid / truncated / depth bomb
    var em = msgpack::decoder_new("");
    assert(!msgpack::decode_nil(em));
    assert(!msgpack::decode_bool(em, bv));
    assert(!msgpack::decode_uint(em, uv));
    assert(!msgpack::decode_int(em, iv));
    assert(!msgpack::decode_f32(em, f32v));
    assert(!msgpack::decode_f64(em, f64v));
    assert(!msgpack::decode_str(em, s));
    assert(!msgpack::decode_bin(em, s));
    assert(!msgpack::decode_array_hdr(em, cnt));
    assert(!msgpack::decode_map_hdr(em, cnt));
    assert(!msgpack::skip_value(em));

    let bad_c1: u8[1] = [0xc1]; // reserved/never-used byte
    var dc1 = msgpack::decoder_new(bad_c1[..]);
    assert(!msgpack::decode_bool(dc1, bv));
    assert(!msgpack::decode_uint(dc1, uv));
    assert(!msgpack::decode_str(dc1, s));
    assert(!msgpack::decode_bin(dc1, s));
    assert(!msgpack::decode_array_hdr(dc1, cnt));
    assert(!msgpack::decode_map_hdr(dc1, cnt));
    assert(!msgpack::skip_value(dc1));

    let trunc_str: u8[2] = [0xa5, 'a'];
    var dts = msgpack::decoder_new(trunc_str[..]);
    assert(!msgpack::skip_value(dts) && dts.pos == 0);

    let bad_arr_el: u8[2] = [0x91, 0xc1];
    var dae = msgpack::decoder_new(bad_arr_el[..]);
    assert(!msgpack::skip_value(dae));

    let bad_map_el: u8[3] = [0x81, 0x01, 0xc1];
    var dme = msgpack::decoder_new(bad_map_el[..]);
    assert(!msgpack::skip_value(dme));

    var bomb: u8[>..] = [];
    for _ in 70 { bomb.push(0x91); }
    bomb.push(0xc0);
    var dbomb = msgpack::decoder_new(bomb[..]);
    assert(!msgpack::skip_value(dbomb));

    // Also cover encode_str > 65535 and encode_bin > 65535 without huge test time? Use 65536 bytes!
    var b64k: u8[>..] = [];
    b64k.resize(65536, 'x');
    var big_enc: u8[>..] = [];
    msgpack::encode_str(b64k[..], big_enc);
    msgpack::encode_bin(b64k[..], big_enc);
    var dbig = msgpack::decoder_new(big_enc[..]);
    assert(msgpack::skip_value(dbig) && msgpack::skip_value(dbig));
}

fn test_json_pointer() {
    var esc: u8[>..] = [];
    json_pointer::escape_token("a/b~c", esc);
    assert(str_eq(esc[..], "a~1b~0c"));

    var un: u8[>..] = [];
    assert(json_pointer::unescape_token("a~1b~0c", un) && str_eq(un[..], "a/b~c"));
    assert(!json_pointer::unescape_token("bad~", un));
    assert(!json_pointer::unescape_token("bad~2", un));

    let txt = "{\"users\":[{\"name\":\"alice\",\"age\":30},{\"name\":\"bob\"}],\"a/b\":1,\"m~n\":2}";
    var nodes:   json::Node[>..] = [];
    var decoded: u8[>..]         = [];
    let root, _ = json::parse(txt, nodes, decoded);
    assert(root != null);

    // Root pointer ""
    assert(json_pointer::resolve(root, "") != null);
    assert(json_pointer::resolve(null, "") == null);
    assert(json_pointer::resolve(root, "noslash") == null);
    assert(json_pointer::resolve(root, "/bad~9") == null);

    // Object + array traversal
    let n_name = json_pointer::resolve(root, "/users/0/name");
    let sv, sok = json::as_string(n_name);
    assert(sok && str_eq(sv, "alice"));

    let n_age = json_pointer::resolve(root, "/users/0/age");
    let iv, iok = json::as_i64(n_age);
    assert(iok && iv == 30);

    let n_bob = json_pointer::resolve(root, "/users/1/name");
    let bv, bok = json::as_string(n_bob);
    assert(bok && str_eq(bv, "bob"));

    // Escaped keys `a/b` -> `/a~1b`, `m~n` -> `/m~0n`
    let ab, abok = json::as_i64(json_pointer::resolve(root, "/a~1b"));
    assert(abok && ab == 1);
    let mn, mnok = json::as_i64(json_pointer::resolve(root, "/m~0n"));
    assert(mnok && mn == 2);

    // Invalid array indices, out-of-bounds, descending through scalar
    assert(json_pointer::resolve(root, "/users/") == null);
    assert(json_pointer::resolve(root, "/users/01") == null);
    assert(json_pointer::resolve(root, "/users/abc") == null);
    assert(json_pointer::resolve(root, "/users/9999999999") == null);
    assert(json_pointer::resolve(root, "/users/9/name") == null);
    assert(json_pointer::resolve(root, "/a~1b/deep") == null);
}

fn main() {
    test_ed25519();
    test_yaml();
    test_msgpack();
    test_json_pointer();
    print("wave5_ed25519_yaml_msgpack_jptr ok");
}
