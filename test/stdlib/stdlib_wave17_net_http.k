import std;
import net.socks5;
import net.stomp;
import net.cidr;
import http.etag;
import http.problem;

fn main() {
    // 1. net.socks5 (RFC 1928)
    assert(socks5::socks5_valid_cmd(socks5::CMD_CONNECT));
    assert(!socks5::socks5_valid_cmd(9));
    assert(socks5::socks5_addr_wire_len(socks5::ATYP_IPV4, 0) == 6);
    assert(socks5::socks5_addr_wire_len(socks5::ATYP_IPV6, 0) == 18);
    assert(socks5::socks5_addr_wire_len(socks5::ATYP_DOMAIN, 11) == 14);
    assert(socks5::socks5_addr_wire_len(99, 0) == -1);
    assert(socks5::socks5_request_wire_len(socks5::ATYP_IPV4, 0) == 10);
    assert(socks5::socks5_request_wire_len(99, 0) == -1);

    var g:       u8[>..] = [];
    var empty_m: u8[>..] = [];
    assert(!socks5::encode_greeting(empty_m[..], g));
    var ms: u8[2] = [socks5::AUTH_NONE, socks5::AUTH_USERPASS];
    assert(socks5::encode_greeting(ms[..], g) && g.len == 4 && g[0] == 5 && g[1] == 2);
    var chosen:    u8    = 0;
    var ok_rep:    u8[2] = [5, 0];
    var bad_rep:   u8[2] = [5, 0xFF];
    var short_rep: u8[1] = [5];
    assert(socks5::parse_method_reply(ok_rep[..], chosen) && chosen == 0);
    assert(!socks5::parse_method_reply(bad_rep[..], chosen));
    assert(!socks5::parse_method_reply(short_rep[..], chosen));

    var wire4: u8[>..] = [];
    var ip4:   u8[4]   = [127, 0, 0, 1];
    assert(!socks5::encode_request_ipv4(9, ip4[..], 80, wire4));
    assert(socks5::encode_request_ipv4(socks5::CMD_CONNECT, ip4[..], 8080, wire4));
    var req = socks5::Request { .. };
    assert(socks5::parse_request(wire4[..], req) && req.atyp == socks5::ATYP_IPV4 && req.port == 8080 && req.host.len == 4);

    var wired: u8[>..] = [];
    assert(!socks5::encode_request_domain(socks5::CMD_CONNECT, "", 443, wired));
    assert(socks5::encode_request_domain(socks5::CMD_BIND, "example.com", 443, wired));
    assert(socks5::parse_request(wired[..], req) && req.atyp == socks5::ATYP_DOMAIN && req.host[..] == "example.com" && req.port == 443);

    var wire6: u8[>..] = [];
    var ip6:   u8[16]  = [0; 16];
    ip6[15] = 1;
    assert(!socks5::encode_request_ipv6(socks5::CMD_UDP_ASSOC, ip4[..], 53, wire6));
    assert(socks5::encode_request_ipv6(socks5::CMD_UDP_ASSOC, ip6[..], 53, wire6));
    assert(socks5::parse_request(wire6[..], req) && req.atyp == socks5::ATYP_IPV6 && req.port == 53 && req.host[15] == 1);

    // Negative parse_request paths
    var bad_ver: u8[7] = [4, 1, 0, 1, 0, 0, 0];
    assert(!socks5::parse_request(bad_ver[..], req));
    var bad_atyp: u8[7] = [5, 1, 0, 9, 0, 0, 0];
    assert(!socks5::parse_request(bad_atyp[..], req));
    var empty_dom: u8[7] = [5, 1, 0, 3, 0, 0, 80];
    assert(!socks5::parse_request(empty_dom[..], req));

    var rep4: u8[>..] = [];
    assert(!socks5::encode_reply_ipv4(socks5::REP_OK, "", 80, rep4));
    assert(socks5::encode_reply_ipv4(socks5::REP_OK, ip4[..], 8080, rep4) && rep4.len == 10);

    // 2. net.stomp (STOMP 1.2)
    assert(stomp::stomp_valid_cmd_id(stomp::STOMP_SEND));
    assert(!stomp::stomp_valid_cmd_id(99));
    assert(stomp::stomp_frame_body_len(20, 12) == 8);
    assert(stomp::stomp_escape_worst_len(10) == 20);

    var sf = stomp::Frame { .. };
    var enc: u8[>..] = [];
    assert(!stomp::encode_frame(sf, enc));
    stomp::set_command(sf, "SEND");
    stomp::add_header(sf, "destination", "/queue/a:b");
    stomp::add_header(sf, "meta", "x\ry\nz\\w");
    stomp::set_body(sf, "hello");
    assert(stomp::encode_frame(sf, enc));

    var df = stomp::Frame { .. };
    assert(stomp::decode_frame(enc[..], df));
    assert(df.cmd[..] == "SEND" && df.body[..] == "hello");
    var hv: u8[>..] = [];
    assert(stomp::get_header(df, "destination", hv) && hv[..] == "/queue/a:b");
    hv.clear();
    assert(stomp::get_header(df, "meta", hv) && hv[..] == "x\ry\nz\\w");
    assert(!stomp::get_header(df, "missing", hv));

    // CRLF + negative decode/unescape paths
    var crlf_f: u8[>..] = [];
    crlf_f.append("ACK\r\nid:1\r\n\n");
    crlf_f.push(0);
    assert(stomp::decode_frame(crlf_f[..], df) && df.cmd[..] == "ACK");
    assert(!stomp::decode_frame("NO_NUL", df));
    var bad_no_eol: u8[>..] = [];
    bad_no_eol.append("CMD");
    bad_no_eol.push(0);
    assert(!stomp::decode_frame(bad_no_eol[..], df));
    var bad_hdr_no_eol: u8[>..] = [];
    bad_hdr_no_eol.append("SEND\nk:v");
    bad_hdr_no_eol.push(0);
    assert(!stomp::decode_frame(bad_hdr_no_eol[..], df));
    var bad_hdr_no_col: u8[>..] = [];
    bad_hdr_no_col.append("SEND\nbad\n\n");
    bad_hdr_no_col.push(0);
    assert(!stomp::decode_frame(bad_hdr_no_col[..], df));
    var bad_esc_k: u8[>..] = [];
    bad_esc_k.append("SEND\na\\q:b\n\n");
    bad_esc_k.push(0);
    assert(!stomp::decode_frame(bad_esc_k[..], df));
    var bad_esc_v: u8[>..] = [];
    bad_esc_v.append("SEND\na:b\\\n\n");
    bad_esc_v.push(0);
    assert(!stomp::decode_frame(bad_esc_v[..], df));

    // 3. net.cidr (IPv4 & IPv6)
    assert(cidr::cidr_valid_v4_prefix(24) && !cidr::cidr_valid_v4_prefix(33));
    assert(cidr::cidr_valid_v6_prefix(64) && !cidr::cidr_valid_v6_prefix(129));
    assert(cidr::cidr_v4_host_bits(24) == 8);
    assert(cidr::cidr_is_subnet_prefix(24, 16) && !cidr::cidr_is_subnet_prefix(8, 16));
    assert(cidr::v4_mask(0) == 0 && cidr::v4_mask(32) == 0xFFFFFFFF);

    var net16 = cidr::CidrV4 { .. };
    var net24 = cidr::CidrV4 { .. };
    assert(cidr::parse_v4_cidr("10.20.0.5/16", net16));
    assert(cidr::parse_v4_cidr("10.20.3.1/24", net24));
    assert(cidr::v4_network(net24) == 0x0A140300);
    assert(cidr::v4_broadcast(net24) == 0x0A1403FF);
    var ip_in: u32 = 0;
    assert(cidr::parse_v4_addr("10.20.3.42", ip_in));
    assert(cidr::v4_contains(net24, ip_in));
    assert(cidr::v4_is_subnet(net24, net16));
    assert(!cidr::v4_is_subnet(net16, net24));
    assert(!cidr::v4_is_subnet(cidr::CidrV4 { addr: 0, prefix: 99 }, net16));

    var fmt_c: u8[>..] = [];
    cidr::format_v4_cidr(net24, fmt_c);
    assert(fmt_c[..] == "10.20.3.0/24");

    // Negative parse_v4 paths
    var dummy_u32: u32 = 0;
    assert(!cidr::parse_v4_cidr("10.0.0.1", net16));
    assert(!cidr::parse_v4_cidr("bad/24", net16));
    assert(!cidr::parse_v4_cidr("10.0.0.1/xx", net16));
    assert(!cidr::parse_v4_cidr("10.0.0.1/33", net16));
    assert(!cidr::parse_v4_addr("10.0.0", dummy_u32));
    assert(!cidr::parse_v4_addr("10.0.0.1.2", dummy_u32));
    assert(!cidr::parse_v4_addr("10.0.0.256", dummy_u32));
    assert(!cidr::parse_v4_addr("10.0.0.", dummy_u32));
    assert(!cidr::parse_v4_addr("10.0.0.a", dummy_u32));

    let v6_a = cidr::CidrV6 { hi: 0x20010db800000000, lo: 0, prefix: 32 };
    let v6_b = cidr::CidrV6 { hi: 0x20010db800000000, lo: 0x1234000000000000, prefix: 80 };
    assert(cidr::v6_contains(v6_a, 0x20010db812345678, 99));
    assert(cidr::v6_contains(v6_b, 0x20010db800000000, 0x1234000000000099));
    assert(!cidr::v6_contains(cidr::CidrV6 { hi: 0, lo: 0, prefix: 200 }, 0, 0));

    // 4. http.etag (RFC 9110)
    assert(etag::etag_strong_eq_flags(false, false, true));
    assert(!etag::etag_strong_eq_flags(true, false, true));
    assert(etag::etag_weak_eq_flags(true));
    assert(etag::etag_wire_len(4, false) == 6 && etag::etag_wire_len(4, true) == 8);
    assert(etag::etag_is_valid_byte('!') && !etag::etag_is_valid_byte('"'));

    var e1 = etag::ETag { .. };
    var e2 = etag::ETag { .. };
    etag::generate_from_bytes("payload", false, e1);
    etag::generate_from_bytes("payload", true, e2);
    assert(!etag::strong_eq(e1, e2) && etag::weak_eq(e1, e2));
    var f1: u8[>..] = [];
    var f2: u8[>..] = [];
    let l1 = etag::format_etag(e1, f1);
    let l2 = etag::format_etag(e2, f2);
    assert(l1 == f1.len && l2 == f2.len);

    var ep = etag::ETag { .. };
    assert(etag::parse(f2[..], ep) && ep.weak && etag::weak_eq(ep, e1));
    assert(!etag::parse("bad", ep));
    assert(!etag::parse("\"bad space\"", ep));
    assert(etag::if_match("*", e1));
    assert(!etag::if_match("   ", e1));
    assert(etag::if_none_match(" \"other\" , W/\"nope\" , ", e1) == false);
    var hdr_list: u8[>..] = [];
    hdr_list.append("\"other\", ");
    hdr_list.append(f1[..]);
    assert(etag::if_match(hdr_list[..], e1));
    var hdr_weak: u8[>..] = [];
    hdr_weak.append("\"other\", ");
    hdr_weak.append(f2[..]);
    assert(etag::if_none_match(hdr_weak[..], e1));
    assert(!etag::if_match(hdr_weak[..], e1));

    // 5. http.problem (RFC 9457)
    assert(problem::problem_valid_status(404) && !problem::problem_valid_status(99));
    assert(problem::problem_is_error_status(503) && !problem::problem_is_error_status(200));
    assert(problem::problem_clamp_status(50) == 100);
    assert(problem::problem_clamp_status(999) == 599);
    assert(problem::problem_clamp_status(422) == 422);
    assert(problem::content_type() == "application/problem+json");

    var pd = problem::ProblemDetail { .. };
    problem::init(pd, "", "Bad \"Input\"\\\nLine", 422);
    problem::set_detail(pd, "field missing");
    problem::set_instance(pd, "/orders/42");
    problem::add_ext(pd, "traceId", "abc123");
    var pj: u8[>..] = [];
    problem::to_json(pd, pj);
    assert(pj[..] == "{\"type\":\"about:blank\",\"title\":\"Bad \\\"Input\\\"\\\\\\nLine\",\"status\":422,\"detail\":\"field missing\",\"instance\":\"/orders/42\",\"traceId\":\"abc123\"}");

    print("wave17 ok");
}
