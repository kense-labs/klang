// Wave 10 stdlib tests: crypto.blake3, encoding.qp, encoding.z85, net.mac.

import std;
import hex;
import crypto.blake3;
import encoding.qp;
import encoding.z85;
import net.mac;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn fill_b3_pattern(n: i64, out: u8[>..]&) {
    out.resize(0);
    for i in n { out.push((i % 251) as! u8); }
}

fn test_blake3() {
    // Official BLAKE3 test_vectors.json vectors (input[i] = i % 251).
    let d0 = blake3::sum256("");
    var h: u8[>..] = [];
    hex::encode(h, d0[..]);
    assert(eq_bytes(h[..], "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"));

    var inp: u8[>..] = [];
    fill_b3_pattern(1, inp);
    let d1 = blake3::sum256(inp[..]);
    h.resize(0);
    hex::encode(h, d1[..]);
    assert(eq_bytes(h[..], "2d3adedff11b61f14c886e35afa036736dcd87a74d27b5c1510225d0f592e213"));

    fill_b3_pattern(64, inp);
    let d64 = blake3::sum256(inp[..]);
    h.resize(0);
    hex::encode(h, d64[..]);
    assert(eq_bytes(h[..], "4eed7141ea4a5cd4b788606bd23f46e212af9cacebacdc7d1f4c6dc7f2511b98"));

    fill_b3_pattern(1024, inp);
    let d1024 = blake3::sum256(inp[..]);
    h.resize(0);
    hex::encode(h, d1024[..]);
    assert(eq_bytes(h[..], "42214739f095a406f3fc83deb889744ac00df831c10daa55189b5d121c855af7"));

    // 1025 bytes = 2 chunks -> exercises parent node merging.
    fill_b3_pattern(1025, inp);
    let d1025 = blake3::sum256(inp[..]);
    h.resize(0);
    hex::encode(h, d1025[..]);
    assert(eq_bytes(h[..], "d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444"));

    // 3073 bytes = 4 chunks -> exercises multi-level Merkle stack collapse + streaming chunks + XOF > 64B.
    fill_b3_pattern(3073, inp);
    var st = blake3::Hasher { .. };
    blake3::init(st);
    var pos: i64 = 0;
    while pos < inp.len {
        let end = if pos + 137 < inp.len { pos + 137 } else { inp.len };
        blake3::update(st, inp[pos..end]);
        pos = end;
    }
    var xof_stream: u8[>..] = [];
    blake3::finalize(st, 0, xof_stream);
    assert(xof_stream.len == 0);
    blake3::finalize(st, 96, xof_stream);
    let d3073 = blake3::sum256(inp[..]);
    assert(xof_stream.len == 96 && eq_bytes(xof_stream[0..32], d3073[..]));

    // Keyed hash (MAC) + derive_key + invalid argument rejections.
    let key32 = "whats the Elvish word for friend";
    var mac_out: u8[32] = [0; 32];
    assert(blake3::keyed_hash(key32, "", mac_out[..]));
    h.resize(0);
    hex::encode(h, mac_out[..]);
    assert(eq_bytes(h[..], "92b2b75604ed3c761f9d6f62392c8a9227ad0ea3f09573e783f1498a4ed60d26"));
    assert(!blake3::keyed_hash("short", "", mac_out[..]));
    var short_out: u8[16] = [0; 16];
    assert(!blake3::keyed_hash(key32, "", short_out[..]));

    var dk: u8[>..] = [];
    blake3::derive_key("BLAKE3 2019-12-27 16:29:52 test vectors context", "", 32, dk);
    h.resize(0);
    hex::encode(h, dk[..]);
    assert(eq_bytes(h[..], "2cc39783c223154fea8dfb7c1b1660f2ac2dcbd1c1de8277b0b0dd39b7e50d7d"));
    print("blake3 ok");
}

fn test_qp() {
    // Roundtrip with CRLF, LF, '=', trailing spaces, UTF-8 high bytes, and >76-col wrapping.
    let src = "Hello = world! \r\nLine2 with café and a very long sentence that definitely exceeds seventy six characters on a single line!\nNext\t";
    var enc: u8[>..] = [];
    qp::encode(src, enc);
    var dec: u8[>..] = [];
    assert(qp::decode(enc[..], dec));
    // Note: bare LF becomes CRLF per RFC 2045 §6.7 canonical line breaks.
    let exp = "Hello = world! \r\nLine2 with café and a very long sentence that definitely exceeds seventy six characters on a single line!\r\nNext\t";
    assert(eq_bytes(dec[..], exp));

    // Wrap triggered inside emit_hex + lowercase hex decode + LF soft line break.
    var long_hi: u8[>..] = [];
    for _ in 30 { long_hi.push(0xe9); }
    enc.resize(0);
    dec.resize(0);
    qp::encode(long_hi[..], enc);
    assert(qp::decode(enc[..], dec) && eq_bytes(dec[..], long_hi[..]));

    dec.resize(0);
    assert(qp::decode("ab=\ncd=3d=4a", dec) && eq_bytes(dec[..], "abcd=J"));

    // Malformed escape rejections restore `out`.
    var guard_out: u8[>..] = [];
    guard_out.append("ok");
    assert(!qp::decode("abc=", guard_out));
    assert(!qp::decode("abc=A", guard_out));
    assert(!qp::decode("abc=ZZ", guard_out));
    assert(eq_bytes(guard_out[..], "ok"));
    print("qp ok");
}

fn test_z85() {
    // Official ZeroMQ RFC 32 vector: 864FD26FB559F75B <-> "HelloWorld".
    let raw: u8[8] = [0x86, 0x4f, 0xd2, 0x6f, 0xb5, 0x59, 0xf7, 0x5b];
    var enc: u8[>..] = [];
    assert(z85::encode(raw[..], enc));
    assert(eq_bytes(enc[..], "HelloWorld"));
    var dec: u8[>..] = [];
    assert(z85::decode(enc[..], dec));
    assert(eq_bytes(dec[..], raw[..]));

    // Edge frames: 0x00000000 and 0xffffffff.
    let edges: u8[8] = [0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff];
    enc.resize(0);
    dec.resize(0);
    assert(z85::encode(edges[..], enc));
    assert(eq_bytes(enc[..], "00000%nSc0"));
    assert(z85::decode(enc[..], dec) && eq_bytes(dec[..], edges[..]));

    // Error paths.
    var guard_out: u8[>..] = [];
    guard_out.append("keep");
    assert(!z85::encode("abc", guard_out));
    assert(!z85::decode("abcd", guard_out));
    assert(!z85::decode("~~~~!", guard_out));
    assert(!z85::decode("#####", guard_out)); // > 0xffffffff
    assert(eq_bytes(guard_out[..], "keep"));
    print("z85 ok");
}

fn test_mac() {
    let m1, ok1 = mac::parse("02:1a:2b:3c:4d:5e");
    let m2, ok2 = mac::parse("FF-FF-FF-FF-FF-FF");
    let m3, ok3 = mac::parse("0100.5e00.0001");
    let m0, ok0 = mac::parse("00:00:00:00:00:00");
    assert(ok1 && ok2 && ok3 && ok0);

    var s: u8[>..] = [];
    mac::format(m1, s);
    assert(eq_bytes(s[..], "02:1a:2b:3c:4d:5e"));
    s.resize(0);
    mac::format_upper(m1, s);
    assert(eq_bytes(s[..], "02-1A-2B-3C-4D-5E"));

    assert(mac::is_zero(m0) && !mac::is_zero(m1));
    assert(mac::is_broadcast(m2) && !mac::is_broadcast(m1));
    assert(mac::is_unicast(m1) && !mac::is_multicast(m1));
    assert(mac::is_multicast(m3) && !mac::is_unicast(m3));
    assert(mac::is_locally_administered(m1) && !mac::is_locally_administered(m3));

    assert(mac::eq(m1, m1) && !mac::eq(m1, m2));
    assert(mac::cmp(m0, m1) < 0 && mac::cmp(m2, m1) > 0 && mac::cmp(m1, m1) == 0);

    // Invalid parse rejections.
    let _, b1 = mac::parse("short");
    let _, b2 = mac::parse("00_11_22_33_44_55");
    let _, b3 = mac::parse("00:11-22:33:44:55");
    let _, b4 = mac::parse("00:11:22:33:44:GG");
    let _, b5 = mac::parse("0100:5e00:0001");
    let _, b6 = mac::parse("0100.5e00.00ZZ");
    assert(!b1 && !b2 && !b3 && !b4 && !b5 && !b6);
    print("mac ok");
}

fn main() {
    test_blake3();
    test_qp();
    test_z85();
    test_mac();
}
