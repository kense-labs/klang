import std;
import net.ip;
import encoding.base32;
import encoding.pem;
import encoding.cbor;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn test_net_ip() {
    var a = ip::IpAddr { .. };
    assert(ip::parse("127.0.0.1", a));
    assert(ip::eq(a, ip::v4(127, 0, 0, 1)));
    assert(!a.is_v6);
    assert(ip::is_loopback(a));
    assert(!ip::is_global_unicast(a));

    var s: u8[>..] = [];
    ip::format_ip(a, s);
    assert(str_eq(s[..], "127.0.0.1"));

    // Leading-zero octal SSRF bypass rejection & malformed IPv4 cases
    assert(!ip::parse("0177.0.0.1", a));
    assert(!ip::parse("256.0.0.1", a));
    assert(!ip::parse("1.2.3", a));
    assert(!ip::parse("1.2.3.4.5", a));
    assert(!ip::parse("1.2.3.4x", a));
    assert(!ip::parse("1..3.4", a));
    assert(!ip::parse("1.2-3.4", a));
    assert(!ip::parse("", a));

    // IPv6 parsing & RFC 5952 canonical compression
    var v6 = ip::IpAddr { .. };
    assert(ip::parse("::", v6));
    assert(v6.is_v6 && ip::is_unspecified(v6) && !ip::is_loopback(v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "::"));

    assert(ip::parse("::1", v6));
    assert(ip::is_loopback(v6) && !ip::is_unspecified(v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "::1"));

    assert(ip::parse("2001:0db8:0000:0000:0000:ff00:0042:8329", v6));
    assert(ip::is_documentation(v6) && !ip::is_global_unicast(v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "2001:db8::ff00:42:8329"));

    assert(ip::parse("fe80::", v6));
    assert(ip::is_link_local(v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "fe80::"));

    assert(ip::parse("1:2:3:4:5:6:7:8", v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "1:2:3:4:5:6:7:8"));

    assert(ip::parse("2001:0:0:1:0:0:0:1", v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "2001:0:0:1::1"));

    // IPv4-mapped IPv6 unwrapping for SSRF defense
    assert(ip::parse("::ffff:127.0.0.1", v6));
    assert(ip::is_v4_mapped(v6));
    assert(ip::is_loopback(v6) && !ip::is_global_unicast(v6));
    s.clear(); ip::format_ip(v6, s);
    assert(str_eq(s[..], "::ffff:127.0.0.1"));

    var v6_raw: u8[16] = [0x26, 0x06, 0x47, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x11, 0x11];
    let cf6 = ip::v6(v6_raw[..]);
    assert(ip::is_global_unicast(cf6));
    assert(!ip::is_v4_mapped(cf6));
    assert(!ip::is_v4_mapped(a));
    assert(!ip::eq(a, cf6));
    assert(!ip::eq(cf6, v6));

    // Malformed IPv6 cases
    assert(!ip::parse(":", v6));
    assert(!ip::parse(":1", v6));
    assert(!ip::parse("1::2::3", v6));
    assert(!ip::parse("1:2:3:4:5:6:7:8:9", v6));
    assert(!ip::parse("1:2:3:4:5:6:7", v6));
    assert(!ip::parse("12345::1", v6));
    assert(!ip::parse("1:2:3:4:5:6:7:1.2.3.4", v6));
    assert(!ip::parse("::ffff:999.0.0.1", v6));
    assert(!ip::parse("1::2:3:4:5:6:7:8", v6));
    assert(!ip::parse("1:g::", v6));
    assert(!ip::parse("1:2:", v6));
    assert(!ip::parse("1:2z:3", v6));

    // CIDR Prefixes & overlap / masking
    var p1 = ip::Prefix { .. };
    var p2 = ip::Prefix { .. };
    assert(ip::parse_prefix("10.1.2.3/8", p1));
    let m1 = ip::masked(p1);
    s.clear(); ip::format_prefix(m1, s);
    assert(str_eq(s[..], "10.0.0.0/8"));
    assert(ip::contains(m1, ip::v4(10, 99, 88, 77)));
    assert(!ip::contains(m1, ip::v4(11, 0, 0, 1)));
    assert(!ip::contains(m1, cf6));

    assert(ip::parse_prefix("10.1.2.3/12", p2));
    let m2 = ip::masked(p2);
    s.clear(); ip::format_prefix(m2, s);
    assert(str_eq(s[..], "10.0.0.0/12"));
    assert(ip::contains(m2, ip::v4(10, 15, 255, 255)));
    assert(!ip::contains(m2, ip::v4(10, 16, 0, 0)));
    assert(ip::overlaps(m1, m2));

    var p6 = ip::Prefix { .. };
    assert(ip::parse_prefix("fe80::1/10", p6));
    assert(ip::contains(ip::masked(p6), v6) == false);
    assert(!ip::overlaps(m1, p6));

    assert(!ip::parse_prefix("10.0.0.0", p1));
    assert(!ip::parse_prefix("/8", p1));
    assert(!ip::parse_prefix("10.0.0.0/", p1));
    assert(!ip::parse_prefix("bad/8", p1));
    assert(!ip::parse_prefix("10.0.0.0/08", p1));
    assert(!ip::parse_prefix("10.0.0.0/33", p1));
    assert(!ip::parse_prefix("10.0.0.0/8x", p1));

    // Security & SSRF predicates
    assert(ip::is_private(ip::v4(10, 0, 0, 1)));
    assert(ip::is_private(ip::v4(172, 16, 5, 1)));
    assert(ip::is_private(ip::v4(192, 168, 1, 1)));
    assert(ip::is_link_local(ip::v4(169, 254, 169, 254)));
    assert(ip::is_multicast(ip::v4(224, 0, 0, 1)));
    assert(ip::is_cgnat(ip::v4(100, 64, 0, 1)));
    assert(ip::is_documentation(ip::v4(192, 0, 2, 1)));
    assert(ip::is_documentation(ip::v4(198, 51, 100, 1)));
    assert(ip::is_documentation(ip::v4(203, 0, 113, 1)));
    assert(!ip::is_global_unicast(ip::v4(0, 1, 2, 3)));
    assert(!ip::is_global_unicast(ip::v4(255, 255, 255, 255)));
    assert(ip::is_global_unicast(ip::v4(1, 1, 1, 1)));
    assert(ip::is_global_unicast(ip::v4(8, 8, 8, 8)));

    assert(ip::parse("fc00::1", v6) && ip::is_private(v6));
    assert(ip::parse("ff02::1", v6) && ip::is_multicast(v6));
    let v6_two: u8[16] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2];
    assert(!ip::is_loopback(ip::v6(v6_two[..])));
}

fn test_base32() {
    var enc: u8[>..] = [];
    var dec: u8[>..] = [];

    // RFC 4648 §10 Standard Base32 vectors
    let ins: const u8[:][7] = ["", "f", "fo", "foo", "foob", "fooba", "foobar"];
    let outs: const u8[:][7] = [
        "",
        "MY======",
        "MZXQ====",
        "MZXW6===",
        "MZXW6YQ=",
        "MZXW6YTB",
        "MZXW6YTBOI======",
    ];
    for i in 7 {
        enc.clear();
        base32::encode(ins[i], enc);
        assert(str_eq(enc[..], outs[i]));
        dec.clear();
        assert(base32::decode(enc[..], dec));
        assert(str_eq(dec[..], ins[i]));
    }

    // No-pad + lowercase decode
    enc.clear();
    base32::encode_nopad("foobar", enc);
    assert(str_eq(enc[..], "MZXW6YTBOI"));
    dec.clear();
    assert(base32::decode("mzxw6ytboi", dec));
    assert(str_eq(dec[..], "foobar"));

    // Base32hex (RFC 4648 §7 & §10)
    enc.clear();
    base32::encode_hex("foobar", enc);
    assert(str_eq(enc[..], "CPNMUOJ1E8======"));
    dec.clear();
    assert(base32::decode_hex("cpnmuoj1e8======", dec));
    assert(str_eq(dec[..], "foobar"));

    // Reject invalid length, invalid padding, non-alphabet, non-zero trailing pad bits
    dec.clear();
    assert(!base32::decode("A", dec));
    assert(!base32::decode("AAA", dec));
    assert(!base32::decode("AAAAAA", dec));
    assert(!base32::decode("MY=", dec));
    assert(!base32::decode("M=======", dec));
    assert(!base32::decode("MZ======", dec));  // non-zero unused low bit
    assert(!base32::decode("M0======", dec));  // '0' invalid in standard Base32
    assert(!base32::decode_hex("MW======", dec));  // 'W' invalid in Base32hex
}

fn test_pem() {
    var payload: u8[>..] = [];
    for i in 80 { payload.push((i * 3 + 7) as! u8); }

    var pem_buf: u8[>..] = [];
    pem_buf.append("Pre-encapsulation comment line\r\n");
    pem::encode("CERTIFICATE", payload[..], pem_buf);
    pem::encode("PRIVATE KEY", "secret-der-bytes", pem_buf);

    var lbl: u8[>..] = [];
    var der: u8[>..] = [];
    var pos: i64     = 0;
    assert(pem::decode_next(pem_buf[..], pos, lbl, der));
    assert(str_eq(lbl[..], "CERTIFICATE"));
    assert(str_eq(der[..], payload[..]));

    der.clear();
    assert(pem::decode_next(pem_buf[..], pos, lbl, der));
    assert(str_eq(lbl[..], "PRIVATE KEY"));
    assert(str_eq(der[..], "secret-der-bytes"));

    // No more blocks
    assert(!pem::decode_next(pem_buf[..], pos, lbl, der));

    // Convenience single-block decode + CRLF/whitespace tolerance
    der.clear();
    assert(pem::decode("-----BEGIN TEST-----\r\n SGVsbG8= \r\n-----END TEST-----", lbl, der));
    assert(str_eq(lbl[..], "TEST") && str_eq(der[..], "Hello"));

    // Error cases: missing END, mismatched label, invalid Base64
    assert(!pem::decode("-----BEGIN A-----\nSGVsbG8=\n-----END B-----\n", lbl, der));
    assert(!pem::decode("-----BEGIN A-----\n!!!bad!!!\n-----END A-----\n", lbl, der));
    assert(!pem::decode("plain text without pem", lbl, der));
}

fn test_cbor() {
    var buf: u8[>..] = [];
    // RFC 8949 Appendix A vectors
    cbor::encode_uint(0, buf);
    cbor::encode_uint(23, buf);
    cbor::encode_uint(24, buf);
    cbor::encode_uint(1000, buf);
    cbor::encode_uint(1000000, buf);
    cbor::encode_uint(1000000000000, buf);
    cbor::encode_int(42, buf);
    cbor::encode_int(-1, buf);
    cbor::encode_int(-100, buf);
    cbor::encode_int(-1000, buf);
    cbor::encode_bytes("bin", buf);
    cbor::encode_text("hello", buf);
    cbor::encode_array_hdr(2, buf);
    cbor::encode_bool(true, buf);
    cbor::encode_bool(false, buf);
    cbor::encode_map_hdr(1, buf);
    cbor::encode_text("k", buf);
    cbor::encode_tag(1, buf);
    cbor::encode_f64(1.1, buf);
    cbor::encode_null(buf);

    // Check exact RFC prefix bytes for 0, 23, 24, 1000
    assert(buf[0] == 0x00 && buf[1] == 0x17 && buf[2] == 0x18 && buf[3] == 0x18);
    assert(buf[4] == 0x19 && buf[5] == 0x03 && buf[6] == 0xe8);

    var dec = cbor::decoder_new(buf[..]);
    var mt: u8 = 0;
    assert(cbor::peek_major(dec, mt) && mt == cbor::MAJOR_UINT);

    var u: u64 = 0;
    assert(cbor::decode_uint(dec, u) && u == 0);
    assert(cbor::decode_uint(dec, u) && u == 23);
    assert(cbor::decode_uint(dec, u) && u == 24);
    assert(cbor::decode_uint(dec, u) && u == 1000);
    assert(cbor::decode_uint(dec, u) && u == 1000000);
    assert(cbor::decode_uint(dec, u) && u == 1000000000000);

    var iv: i64 = 0;
    assert(cbor::decode_int(dec, iv) && iv == 42);
    assert(cbor::decode_int(dec, iv) && iv == -1);
    assert(cbor::decode_int(dec, iv) && iv == -100);
    assert(cbor::decode_int(dec, iv) && iv == -1000);

    var out: u8[>..] = [];
    assert(cbor::decode_bytes(dec, out) && str_eq(out[..], "bin"));
    out.clear();
    assert(cbor::decode_text(dec, out) && str_eq(out[..], "hello"));

    var n: u64 = 0;
    assert(cbor::decode_array_hdr(dec, n) && n == 2);
    var bv = false;
    assert(cbor::decode_bool(dec, bv) && bv == true);
    assert(cbor::decode_bool(dec, bv) && bv == false);

    assert(cbor::decode_map_hdr(dec, n) && n == 1);
    out.clear();
    assert(cbor::decode_text(dec, out) && str_eq(out[..], "k"));
    assert(cbor::decode_tag(dec, n) && n == 1);
    var fv: f64 = 0.0;
    assert(cbor::decode_f64(dec, fv) && fv > 1.0999 && fv < 1.1001);
    assert(cbor::decode_null(dec));
    assert(dec.pos == buf.len);
    assert(!cbor::peek_major(dec, mt));

    // skip_value over nested map/array/tag/bytes/text/ints/simple
    var sdec = cbor::decoder_new(buf[..]);
    while sdec.pos < buf.len {
        assert(cbor::skip_value(sdec));
    }

    // Error & DoS protection checks
    var edec = cbor::decoder_new("");
    assert(!cbor::decode_uint(edec, u));
    assert(!cbor::decode_int(edec, iv));
    assert(!cbor::decode_bytes(edec, out));
    assert(!cbor::decode_text(edec, out));
    assert(!cbor::decode_array_hdr(edec, n));
    assert(!cbor::decode_map_hdr(edec, n));
    assert(!cbor::decode_tag(edec, n));
    assert(!cbor::decode_bool(edec, bv));
    assert(!cbor::decode_null(edec));
    assert(!cbor::decode_f64(edec, fv));
    assert(!cbor::skip_value(edec));

    // Truncated heads (ai 24/25/26/27/31) and mismatched types
    let bad_ai24: u8[1] = [0x18];
    let bad_ai25: u8[2] = [0x19, 0x01];
    let bad_ai26: u8[3] = [0x1a, 0x01, 0x02];
    let bad_ai27: u8[4] = [0x1b, 0x01, 0x02, 0x03];
    let bad_ai31: u8[1] = [0x1f];
    var d1 = cbor::decoder_new(bad_ai24[..]); assert(!cbor::skip_value(d1));
    var d2 = cbor::decoder_new(bad_ai25[..]); assert(!cbor::skip_value(d2));
    var d3 = cbor::decoder_new(bad_ai26[..]); assert(!cbor::skip_value(d3));
    var d4 = cbor::decoder_new(bad_ai27[..]); assert(!cbor::skip_value(d4));
    var d5 = cbor::decoder_new(bad_ai31[..]); assert(!cbor::skip_value(d5));

    // Wrong type restores cursor position; oversized payloads & depth bomb rejected
    let text_hdr: u8[2] = [0x65, 'a']; // claims 5 bytes, only 1 present
    var dt = cbor::decoder_new(text_hdr[..]);
    assert(!cbor::decode_int(dt, iv) && dt.pos == 0);
    assert(!cbor::decode_bool(dt, bv));
    assert(!cbor::skip_value(dt) && dt.pos == 0);

    let big_arr: u8[1] = [0x85]; // array(5) with 0 elements
    var da = cbor::decoder_new(big_arr[..]);
    assert(!cbor::skip_value(da));

    let big_map: u8[1] = [0xa5]; // map(5) with 0 elements
    var dm = cbor::decoder_new(big_map[..]);
    assert(!cbor::skip_value(dm));

    let bad_map_val: u8[3] = [0xa1, 0x00, 0x18]; // map(1) with key=0 and truncated value
    var dmv = cbor::decoder_new(bad_map_val[..]);
    assert(!cbor::skip_value(dmv));

    let bad_arr_elem: u8[2] = [0x81, 0x18]; // array(1) with truncated element
    var dae = cbor::decoder_new(bad_arr_elem[..]);
    assert(!cbor::skip_value(dae));

    let bad_tag: u8[1] = [0xc1]; // tag(1) with missing inner item
    var dtag = cbor::decoder_new(bad_tag[..]);
    assert(!cbor::skip_value(dtag));

    // Depth bomb (70 nested 1-element arrays > MAX_DEPTH 64)
    var bomb: u8[>..] = [];
    for _ in 70 { bomb.push(0x81); }
    bomb.push(0x00);
    var db = cbor::decoder_new(bomb[..]);
    assert(!cbor::skip_value(db));
}

fn main() {
    test_net_ip();
    test_base32();
    test_pem();
    test_cbor();
    print("wave3_net_enc ok");
}
