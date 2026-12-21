// Wave 24 E2E test (203 pure-K stdlib modules / 80 verified):
// `net.mysql` (v10 handshake, COM_QUERY/PING/QUIT, ERR_Packet, MySQL 8
// `caching_sha2_password` SHA-256 scramble), `diag.sbom` (CycloneDX 1.5 JSON),
// `diag.span` (OpenTelemetry OTLP/JSON), plus fuzzing MySQL packet decoder.

import std;
import net.mysql;
import diag.sbom;
import diag.span;
import diag.fuzz;

fn test_mysql() {
    assert(mysql::mysql_valid_payload_len(1024));
    assert(!mysql::mysql_valid_payload_len(-1));
    assert(mysql::mysql_valid_cmd(mysql::CMD_PING));
    assert(!mysql::mysql_valid_cmd(0x99));

    var wire: u8[>..] = [];
    assert(!mysql::encode_cmd(0x99, "", wire));
    assert(mysql::encode_cmd(mysql::CMD_PING, "", wire));
    assert(mysql::encode_cmd(mysql::CMD_QUERY, "SELECT 1", wire));
    assert(mysql::encode_cmd(mysql::CMD_QUIT, "", wire));

    var pos: i64 = 0;
    let p0 = mysql::decode_packet(wire[..], pos);
    assert(p0.ok && p0.seq_id == 0 && p0.payload_len == 1 && wire[p0.payload_off] == mysql::CMD_PING);
    pos = p0.next_pos;

    let p1 = mysql::decode_packet(wire[..], pos);
    assert(p1.ok && p1.payload_len == 9 && wire[p1.payload_off..p1.payload_off + 9] == "\x03SELECT 1");
    pos = p1.next_pos;

    let p2 = mysql::decode_packet(wire[..], pos);
    assert(p2.ok && p2.payload_len == 1 && wire[p2.payload_off] == mysql::CMD_QUIT && p2.next_pos == wire.len);

    // Malformed packets
    assert(!mysql::decode_packet("ab", 0).ok);
    assert(!mysql::decode_packet("\x10\x00\x00\x00abc", 0).ok);

    // InitialHandshakeV10 payload
    var hs_pl: u8[>..] = [];
    hs_pl.push(10); // protocol 10
    hs_pl.append("8.0.36"); hs_pl.push(0);
    // conn_id = 42 (LE u32)
    hs_pl.push(42); hs_pl.push(0); hs_pl.push(0); hs_pl.push(0);
    hs_pl.append("12345678"); // scramble part 1 (8 bytes)
    hs_pl.push(0);             // filler
    for _ in 18 { hs_pl.push(0); } // cap_lo(2)+charset(1)+status(2)+cap_hi(2)+auth_len(1)+reserved(10)
    hs_pl.append("abcdefghijkl"); hs_pl.push(0); // scramble part 2 (12 bytes + NUL)
    hs_pl.append("caching_sha2_password"); hs_pl.push(0);

    var hs = mysql::HandshakeV10 { .. };
    assert(mysql::parse_handshake_v10(hs_pl[..], hs));
    assert(hs.proto_ver == 10 && hs.server_ver[..] == "8.0.36" && hs.conn_id == 42);
    assert(hs.scramble[..] == "12345678abcdefghijkl" && hs.plugin_name[..] == "caching_sha2_password");

    // Malformed handshakes
    var bad_out = mysql::HandshakeV10 { .. };
    assert(!mysql::parse_handshake_v10("short", bad_out));
    var bad_hs: u8[>..] = [];
    bad_hs.push(10);
    for _ in 30 { bad_hs.push('a'); } // no NUL terminator
    assert(!mysql::parse_handshake_v10(bad_hs[..], bad_out));
    bad_hs.clear();
    bad_hs.push(10); bad_hs.append("8.0"); bad_hs.push(0);
    for _ in 22 { bad_hs.push(0); } // too short after server_ver
    assert(!mysql::parse_handshake_v10(bad_hs[..], bad_out));

    // ERR_Packet
    var err_pl: u8[>..] = [];
    err_pl.push(mysql::PKT_ERR);
    err_pl.push(0x16); err_pl.push(0x04); // error code 1046 (0x0416)
    err_pl.append("#3D000No database selected");
    var ep = mysql::ErrPacket { .. };
    assert(mysql::parse_err_packet(err_pl[..], ep));
    assert(ep.code == 1046 && ep.sqlstate[..] == "3D000" && ep.message[..] == "No database selected");
    assert(!mysql::parse_err_packet("\x00\x00\x00", ep));

    // MySQL 8 caching_sha2_password scramble
    var sc1: u8[>..] = [];
    var sc2: u8[>..] = [];
    assert(!mysql::caching_sha2_scramble("pw", "", sc1));
    assert(mysql::caching_sha2_scramble("secret", hs.scramble[..], sc1) && sc1.len == 32);
    assert(mysql::caching_sha2_scramble("secret", hs.scramble[..], sc2) && sc1[..] == sc2[..]);
    assert(mysql::caching_sha2_scramble("other", hs.scramble[..], sc2) && sc1[..] != sc2[..]);

    // Fuzz decode_packet
    var r = fuzz::rng_init(0x3306);
    var mbuf: u8[>..] = [];
    for _ in 80 {
        fuzz::mutate_bytes(wire[..], r, 64, mbuf);
        let _ = mysql::decode_packet(mbuf[..], 0);
    }
    print("net_mysql: ok");
}

fn test_sbom() {
    assert(sbom::sbom_valid_spec_minor(5));
    assert(!sbom::sbom_valid_spec_minor(2));
    var b = sbom::Bom { .. };
    assert(!sbom::init(b, "", "1.0.0"));
    assert(sbom::init(b, "kense-api", "0.9.1"));

    let good_sha = "0123456789abcdef0123456789ABCDEF0123456789abcdef0123456789abcdef";
    let bad_sha = "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz";
    assert(!sbom::add_component(b, "", "1.0", "", good_sha));
    assert(!sbom::add_component(b, "k-io", "1.0", "", "short"));
    assert(!sbom::add_component(b, "k-io", "1.0", "", bad_sha));

    assert(sbom::add_component(b, "k-io", "1.2.0", "pkg:github/kense-labs/k-io@1.2.0", good_sha));
    assert(sbom::add_component(b, "k-\"quote\"\\esc", "0.1.0", "", good_sha));
    assert(sbom::component_count(b) == 2);

    var out: u8[>..] = [];
    sbom::to_cyclonedx_json(b, out);
    assert(out[..] == "{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.5\",\"version\":1,\"metadata\":{\"component\":{\"type\":\"application\",\"name\":\"kense-api\",\"version\":\"0.9.1\"}},\"components\":[{\"type\":\"library\",\"name\":\"k-io\",\"version\":\"1.2.0\",\"purl\":\"pkg:github/kense-labs/k-io@1.2.0\",\"hashes\":[{\"alg\":\"SHA-256\",\"content\":\"0123456789abcdef0123456789ABCDEF0123456789abcdef0123456789abcdef\"}]},{\"type\":\"library\",\"name\":\"k-\\\"quote\\\"\\\\esc\",\"version\":\"0.1.0\",\"hashes\":[{\"alg\":\"SHA-256\",\"content\":\"0123456789abcdef0123456789ABCDEF0123456789abcdef0123456789abcdef\"}]}]}");
    print("diag_sbom: ok");
}

fn test_span() {
    assert(span::span_duration_ns(100, 250) == 150);
    var log = span::SpanLog { .. };
    assert(!span::init(log, ""));
    assert(span::init(log, "checkout-svc"));

    let tid = "4bf92f3577b34da6a3ce929d0e0e4736";
    let sid1 = "00f067aa0ba902b7";
    let sid2 = "b7ad6b7169203331";
    assert(!span::record_span(log, "short", sid1, "", "op", 0, 10));
    assert(!span::record_span(log, tid, sid1, "", "op", 20, 10));
    assert(!span::record_span(log, tid, sid1, "", "op", 0, 10, 9));

    assert(span::record_span(log, tid, sid1, "", "POST /pay", 0, 1500000, span::STATUS_OK));
    assert(span::record_span(log, tid, sid2, sid1, "db.\"insert\"\\1", 1000, 900000, span::STATUS_ERROR));
    assert(span::span_count(log) == 2);

    var js: u8[>..] = [];
    span::export_otlp_json(log, js);
    assert(js[..] == "{\"resourceSpans\":[{\"resource\":{\"attributes\":[{\"key\":\"service.name\",\"value\":{\"stringValue\":\"checkout-svc\"}}]},\"scopeSpans\":[{\"spans\":[{\"traceId\":\"4bf92f3577b34da6a3ce929d0e0e4736\",\"spanId\":\"00f067aa0ba902b7\",\"name\":\"POST /pay\",\"startTimeUnixNano\":\"0\",\"endTimeUnixNano\":\"1500000\",\"status\":{\"code\":1}},{\"traceId\":\"4bf92f3577b34da6a3ce929d0e0e4736\",\"spanId\":\"b7ad6b7169203331\",\"parentSpanId\":\"00f067aa0ba902b7\",\"name\":\"db.\\\"insert\\\"\\\\1\",\"startTimeUnixNano\":\"1000\",\"endTimeUnixNano\":\"900000\",\"status\":{\"code\":2}}]}]}]}");
    print("diag_span: ok");
}

fn main() {
    test_mysql();
    test_sbom();
    test_span();
}
