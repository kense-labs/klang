import std;
import hex;
import time;
import encoding.protobuf;
import text.unicode;
import text.cron;
import crypto.blake2b;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn test_protobuf() {
    // ZigZag roundtrips
    assert(protobuf::zigzag_encode(0) == 0 && protobuf::zigzag_decode(0) == 0);
    assert(protobuf::zigzag_encode(-1) == 1 && protobuf::zigzag_decode(1) == -1);
    assert(protobuf::zigzag_encode(1) == 2 && protobuf::zigzag_decode(2) == 1);
    assert(protobuf::zigzag_encode(-2) == 3 && protobuf::zigzag_decode(3) == -2);
    assert(protobuf::zigzag_decode(protobuf::zigzag_encode(-123456789)) == -123456789);

    var buf: u8[>..] = [];
    protobuf::write_u64_field(1, 150, buf);
    protobuf::write_sint64_field(2, -42, buf);
    protobuf::write_bool_field(3, true, buf);
    protobuf::write_bool_field(4, false, buf);
    protobuf::write_f32_field(5, 3.5, buf);
    protobuf::write_f64_field(6, 2.75, buf);
    protobuf::write_bytes_field(7, "hello", buf);

    // Official protobuf docs check: field 1 = 150 -> 08 96 01
    assert(buf[0] == 0x08 && buf[1] == 0x96 && buf[2] == 0x01);

    var r = protobuf::reader_new(buf[..]);
    var fnum: u32 = 0;
    var wt:   u8  = 0;

    assert(protobuf::has_more(r));
    assert(protobuf::read_tag(r, fnum, wt) && fnum == 1 && wt == protobuf::WIRE_VARINT);
    var uv: u64 = 0;
    assert(protobuf::read_varint(r, uv) && uv == 150);

    assert(protobuf::read_tag(r, fnum, wt) && fnum == 2 && wt == protobuf::WIRE_VARINT);
    var sv: i64 = 0;
    assert(protobuf::read_sint64(r, sv) && sv == -42);

    assert(protobuf::read_tag(r, fnum, wt) && fnum == 3 && wt == protobuf::WIRE_VARINT);
    assert(protobuf::read_varint(r, uv) && uv == 1);

    assert(protobuf::read_tag(r, fnum, wt) && fnum == 4 && wt == protobuf::WIRE_VARINT);
    assert(protobuf::read_varint(r, uv) && uv == 0);

    assert(protobuf::read_tag(r, fnum, wt) && fnum == 5 && wt == protobuf::WIRE_I32);
    var f32v: f32 = 0.0;
    assert(protobuf::read_f32(r, f32v) && f32v > 3.49 && f32v < 3.51);

    assert(protobuf::read_tag(r, fnum, wt) && fnum == 6 && wt == protobuf::WIRE_I64);
    var f64v: f64 = 0.0;
    assert(protobuf::read_f64(r, f64v) && f64v > 2.74 && f64v < 2.76);

    assert(protobuf::read_tag(r, fnum, wt) && fnum == 7 && wt == protobuf::WIRE_LEN);
    var bval: u8[>..] = [];
    assert(protobuf::read_bytes(r, bval) && str_eq(bval[..], "hello"));
    assert(!protobuf::has_more(r));

    // Skip every field type cleanly
    var sr = protobuf::reader_new(buf[..]);
    while protobuf::has_more(sr) {
        assert(protobuf::read_tag(sr, fnum, wt));
        assert(protobuf::skip_field(sr, wt));
    }

    // Malformed / overflow / truncated checks
    var er = protobuf::reader_new("");
    assert(!protobuf::read_tag(er, fnum, wt));
    assert(!protobuf::read_sint64(er, sv));
    assert(!protobuf::read_f32(er, f32v));
    assert(!protobuf::read_f64(er, f64v));
    assert(!protobuf::read_bytes(er, bval));
    assert(!protobuf::skip_field(er, 3)); // invalid wire type

    // 10-byte overflowing varint (10th byte > 1) and 11-byte unterminated varint
    let ovf: u8[10] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02];
    var rov = protobuf::reader_new(ovf[..]);
    assert(!protobuf::read_varint(rov, uv) && rov.pos == 0);

    let unterm: u8[11] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x01, 0x00];
    var run = protobuf::reader_new(unterm[..]);
    assert(protobuf::read_varint(run, uv)); // valid max 64-bit varint
    let unterm10: u8[10] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80];
    var r10 = protobuf::reader_new(unterm10[..]);
    assert(!protobuf::read_varint(r10, uv));
    let unterm_cont: u8[10] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x81];
    var r10b = protobuf::reader_new(unterm_cont[..]);
    assert(!protobuf::read_varint(r10b, uv));

    // Invalid tags: field 0, invalid wire type 3, oversized length-delimited
    let tag0: u8[1] = [0x00];
    var rt0 = protobuf::reader_new(tag0[..]);
    assert(!protobuf::read_tag(rt0, fnum, wt));

    let tag_wt3: u8[1] = [0x0b]; // field 1, wire 3
    var rwt = protobuf::reader_new(tag_wt3[..]);
    assert(!protobuf::read_tag(rwt, fnum, wt));

    let trunc_len: u8[2] = [0x05, 'a'];
    var rtl = protobuf::reader_new(trunc_len[..]);
    assert(!protobuf::read_bytes(rtl, bval) && rtl.pos == 0);
}

fn test_unicode() {
    var out: u8[>..] = [];
    // Encode 1, 2, 3, 4 byte UTF-8 runes: 'A', U+00E9, U+4E2D, U+1F600
    assert(unicode::encode_rune(0x41, out));
    assert(unicode::encode_rune(0xe9, out));
    assert(unicode::encode_rune(0x4e2d, out));
    assert(unicode::encode_rune(0x1f600, out));
    assert(out.len == 10);
    assert(unicode::valid_utf8(out[..]));
    assert(unicode::rune_count(out[..]) == 4);

    // Reject surrogates and > U+10FFFF
    assert(!unicode::encode_rune(0xd800, out));
    assert(!unicode::encode_rune(0x110000, out));

    // Boundary-safe truncation
    assert(unicode::truncate_utf8(out[..], 0).len == 0);
    assert(unicode::truncate_utf8(out[..], 100).len == 10);
    assert(unicode::truncate_utf8(out[..], 2).len == 1);  // cannot split 2-byte U+00E9
    assert(unicode::truncate_utf8(out[..], 5).len == 3);  // cannot split 3-byte U+4E2D
    assert(unicode::truncate_utf8(out[..], 9).len == 6);  // cannot split 4-byte U+1F600

    // Invalid UTF-8 detection (overlong, surrogate, > U+10FFFF, truncated, bad cont, stray cont)
    let bads_len: i64[10] = [2, 1, 2, 3, 3, 3, 3, 4, 4, 4];
    let b0:       u8[2]   = [0xc0, 0xaf];             // overlong '/'
    let b1:       u8[1]   = [0x80];                   // stray continuation
    let b2:       u8[2]   = [0xc2, 0x41];             // bad 2B cont
    let b3:       u8[2]   = [0xe0, 0xa0];             // truncated 3B
    let b4:       u8[3]   = [0xe0, 0x80, 0x80];       // overlong 3B
    let b5:       u8[3]   = [0xed, 0xa0, 0x80];       // UTF-16 surrogate U+D800
    let b6:       u8[3]   = [0xe2, 0x80, 0x41];       // bad 3B cont
    let b7:       u8[3]   = [0xf0, 0x90, 0x80];       // truncated 4B
    let b8:       u8[4]   = [0xf0, 0x80, 0x80, 0x80]; // overlong 4B
    let b9:       u8[4]   = [0xf4, 0x90, 0x80, 0x80]; // > U+10FFFF
    let b10:      u8[4]   = [0xf0, 0x9f, 0x98, 0x41]; // bad 4B cont
    let b11:      u8[1]   = [0xc2];                   // truncated 2B
    let _ = bads_len[0];

    assert(!unicode::valid_utf8(b0[..]) && unicode::rune_count(b0[..]) == -1);
    assert(!unicode::valid_utf8(b1[..]));
    assert(!unicode::valid_utf8(b2[..]));
    assert(!unicode::valid_utf8(b3[..]));
    assert(!unicode::valid_utf8(b4[..]));
    assert(!unicode::valid_utf8(b5[..]));
    assert(!unicode::valid_utf8(b6[..]));
    assert(!unicode::valid_utf8(b7[..]));
    assert(!unicode::valid_utf8(b8[..]));
    assert(!unicode::valid_utf8(b9[..]));
    assert(!unicode::valid_utf8(b10[..]));
    assert(!unicode::valid_utf8(b11[..]));

    var cp: u32 = 0;
    var w:  i64 = 0;
    assert(!unicode::decode_rune("", 0, cp, w));
    assert(unicode::truncate_utf8(b0[..], 1).len == 0);

    // Sanitize replaces invalid bytes with U+FFFD
    let mix: u8[3] = ['A', 0xff, 'B'];
    var san: u8[>..] = [];
    unicode::sanitize_utf8(mix[..], san);
    assert(unicode::valid_utf8(san[..]) && unicode::rune_count(san[..]) == 3);
    assert(san.len == 5 && san[0] == 'A' && san[4] == 'B');
}

fn test_cron() {
    var s = cron::Schedule { .. };
    // Every 15 minutes during business hours Mon-Fri
    assert(cron::parse("*/15 9-17 * * 1-5", s));
    // 2026-12-14 is Monday (weekday=1). 09:15:00Z matches; 09:16:00Z does not.
    let mon_0915 = time::utc_to_unix(time::UtcDateTime { year: 2026, month: 12, day: 14, hour: 9, minute: 15, .. });
    assert(cron::matches(s, mon_0915));
    assert(!cron::matches(s, mon_0915 + 60));
    assert(!cron::matches(s, mon_0915 - 3600)); // 08:15 outside 9-17

    var nxt: i64 = 0;
    assert(cron::next_after(s, mon_0915, nxt));
    assert(nxt == mon_0915 + 900); // 09:30
    // Hour-jump path: 08:15 -> 09:00
    assert(cron::next_after(s, mon_0915 - 3600, nxt));
    assert(nxt == mon_0915 - 900); // 09:00

    // Aliases + Sunday=7 normalization + Vixie OR semantics (both dom & dow restricted)
    assert(cron::parse("@hourly", s));
    assert(cron::parse("@daily", s));
    assert(cron::parse("@weekly", s));
    assert(cron::parse("@monthly", s));
    assert(cron::parse("@yearly", s));
    assert(cron::parse("0 0 15 1,6 7", s)); // Jan or Jun, 15th OR Sunday
    let jan_15 = time::utc_to_unix(time::UtcDateTime { year: 2026, month: 1, day: 15, .. });
    assert(cron::matches(s, jan_15));
    let feb_15 = time::utc_to_unix(time::UtcDateTime { year: 2026, month: 2, day: 15, .. });
    assert(!cron::matches(s, feb_15));

    // Jump across year boundary: Feb 29 (leap day 2028-02-29T00:00:00Z)
    assert(cron::parse("0 0 29 2 *", s));
    let dec_2026 = time::utc_to_unix(time::UtcDateTime { year: 2026, month: 12, day: 1, .. });
    assert(cron::next_after(s, dec_2026, nxt));
    let leap_2028 = time::utc_to_unix(time::UtcDateTime { year: 2028, month: 2, day: 29, .. });
    assert(nxt == leap_2028);

    // Impossible date (Feb 31) returns false from next_after
    assert(cron::parse("0 0 31 2 *", s));
    assert(!cron::next_after(s, dec_2026, nxt));

    // Step from single start value `5/20` -> 5, 25, 45
    assert(cron::parse("5/20 0 * * *", s));
    assert(cron::matches(s, time::utc_to_unix(time::UtcDateTime { year: 2026, month: 1, day: 1, minute: 45, .. })));

    // Malformed expressions
    assert(!cron::parse("", s));
    assert(!cron::parse("* * * *", s));
    assert(!cron::parse("* * * * * *", s));
    assert(!cron::parse("60 * * * *", s));
    assert(!cron::parse("* 24 * * *", s));
    assert(!cron::parse("* * 0 * *", s));
    assert(!cron::parse("* * * 13 *", s));
    assert(!cron::parse("* * * * 8", s));
    assert(!cron::parse("*/0 * * * *", s));
    assert(!cron::parse("10-5 * * * *", s));
    assert(!cron::parse("1, * * * *", s));
    assert(!cron::parse(",1 * * * *", s));
    assert(!cron::parse("1x * * * *", s));
    assert(!cron::parse("1-x * * * *", s));
    assert(!cron::parse("9999 * * * *", s));
    assert(!cron::parse("a * * * *", s));
}

fn test_blake2b() {
    // Official RFC 7693 Appendix A: BLAKE2b-512("abc")
    let d512 = blake2b::sum512("abc");
    var h512: u8[>..] = [];
    hex::encode(h512, d512[..]);
    assert(str_eq(
        h512[..],
        "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923",
    ));

    // Official BLAKE2b-256("") and BLAKE2b-256("abc")
    let d256_empty = blake2b::sum256("");
    var h256: u8[>..] = [];
    hex::encode(h256, d256_empty[..]);
    assert(str_eq(h256[..], "0e5751c026e543b2e8ab2eb06099daa1d1e5df47778f7787faab45cdf12fe3a8"));

    let d256_abc = blake2b::sum256("abc");
    h256.clear();
    hex::encode(h256, d256_abc[..]);
    assert(str_eq(h256[..], "bddd813c634239723171ef3fee98579b94964e3bb1cb3e427262c8c068d52319"));

    // Multi-block streaming (> 128 bytes) matches one-shot exactly + keyed MAC
    var big: u8[>..] = [];
    for i in 300 { big.push((i & 0xff) as! u8); }
    var mac1: u8[>..] = [];
    assert(blake2b::hash(big[..], "secret-key", 32, mac1));
    var st = blake2b::State { .. };
    assert(blake2b::init(st, 32, "secret-key"));
    blake2b::update(st, big[..100]);
    blake2b::update(st, big[100..250]);
    blake2b::update(st, big[250..]);
    var mac2: u8[>..] = [];
    blake2b::final(st, mac2);
    assert(mac1.len == 32 && str_eq(mac1[..], mac2[..]));

    // 128-bit counter carry check (t0 wrap increments t1)
    assert(blake2b::init(st, 16, ""));
    st.t0 = 0xfffffffffffffffe;
    blake2b::update(st, big[..200]);
    assert(st.t1 == 1);

    // Invalid parameters
    var bad: u8[>..] = [];
    assert(!blake2b::hash("x", "", 0, bad));
    assert(!blake2b::hash("x", "", 65, bad));
    var k65: u8[65] = [0; 65];
    assert(!blake2b::hash("x", k65[..], 32, bad));
}

fn main() {
    test_protobuf();
    test_unicode();
    test_cron();
    test_blake2b();
    print("wave4_pb_utf8_cron_blake2b ok");
}
