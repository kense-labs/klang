// The K standard library: `net.socks5` — pure-K RFC 1928 SOCKS5 wire codec
// (greeting, method negotiation, IPv4/domain/IPv6 request & reply framing)
// with formally verified command and address wire-length invariants.

namespace socks5;

import std;

const VER:            u8 = 5;
const AUTH_NONE:      u8 = 0;
const AUTH_USERPASS:  u8 = 2;
const AUTH_NO_ACCEPT: u8 = 0xFF;

const CMD_CONNECT:   u8 = 1;
const CMD_BIND:      u8 = 2;
const CMD_UDP_ASSOC: u8 = 3;

const ATYP_IPV4:   u8 = 1;
const ATYP_DOMAIN: u8 = 3;
const ATYP_IPV6:   u8 = 4;

const REP_OK: u8 = 0;

root struct Request {
    cmd:  u8      = CMD_CONNECT,
    atyp: u8      = ATYP_IPV4,
    host: u8[>..] = [],
    port: u16     = 0,
}

fn socks5_valid_cmd(cmd: u8) -> bool
    ensures valid: result == (cmd >= CMD_CONNECT && cmd <= CMD_UDP_ASSOC)
{
    return cmd >= CMD_CONNECT && cmd <= CMD_UDP_ASSOC;
}

fn socks5_addr_wire_len(atyp: u8, domain_len: i64) -> i64
    requires 0 <= domain_len && domain_len <= 255
    ensures valid_len: (atyp == ATYP_IPV4 && result == 6) || (atyp == ATYP_IPV6 && result == 18) || (atyp == ATYP_DOMAIN && result == domain_len + 3) || result == -1
{
    if atyp == ATYP_IPV4 { return 6; }
    if atyp == ATYP_IPV6 { return 18; }
    if atyp == ATYP_DOMAIN { return domain_len + 3; }
    return -1;
}

fn socks5_request_wire_len(atyp: u8, domain_len: i64) -> i64
    requires 0 <= domain_len && domain_len <= 255
    ensures bounded: result == -1 || (result >= 7 && result <= 262)
{
    let alen = socks5_addr_wire_len(atyp, domain_len);
    if alen < 0 { return -1; }
    return 4 + alen;
}

fn encode_greeting(methods: const u8[:], out: u8[>..]&) -> bool {
    if methods.len == 0 || methods.len > 255 { return false; }
    out.push(VER);
    out.push(methods.len as! u8);
    out.append(methods);
    return true;
}

fn parse_method_reply(raw: const u8[:], method_out: u8&) -> bool {
    if raw.len < 2 || raw[0] != VER { return false; }
    method_out = raw[1];
    return raw[1] != AUTH_NO_ACCEPT;
}

fn push_u16_be(out: u8[>..]&, port: u16) {
    out.push(((port >> 8) & 0xFF) as! u8);
    out.push((port & 0xFF) as! u8);
}

fn encode_request_ipv4(cmd: u8, ip: const u8[:], port: u16, out: u8[>..]&) -> bool {
    if !socks5_valid_cmd(cmd) || ip.len != 4 { return false; }
    out.push(VER);
    out.push(cmd);
    out.push(0);
    out.push(ATYP_IPV4);
    out.append(ip);
    push_u16_be(out, port);
    return true;
}

fn encode_request_domain(cmd: u8, domain: const u8[:], port: u16, out: u8[>..]&) -> bool {
    if !socks5_valid_cmd(cmd) || domain.len == 0 || domain.len > 255 { return false; }
    out.push(VER);
    out.push(cmd);
    out.push(0);
    out.push(ATYP_DOMAIN);
    out.push(domain.len as! u8);
    out.append(domain);
    push_u16_be(out, port);
    return true;
}

fn encode_request_ipv6(cmd: u8, ip6: const u8[:], port: u16, out: u8[>..]&) -> bool {
    if !socks5_valid_cmd(cmd) || ip6.len != 16 { return false; }
    out.push(VER);
    out.push(cmd);
    out.push(0);
    out.push(ATYP_IPV6);
    out.append(ip6);
    push_u16_be(out, port);
    return true;
}

fn parse_request(raw: const u8[:], req: Request&) -> bool {
    req.host.clear();
    if raw.len < 7 || raw[0] != VER || raw[2] != 0 || !socks5_valid_cmd(raw[1]) { return false; }
    let atyp = raw[3];
    let dlen: i64 = if atyp == ATYP_DOMAIN { raw[4] } else { 0 };
    let need = socks5_request_wire_len(atyp, dlen);
    if need < 0 || raw.len < need { return false; }
    req.cmd = raw[1];
    req.atyp = atyp;
    if atyp == ATYP_IPV4 {
        req.host.append(raw[4..8]);
        req.port = ((raw[8] as u16) << 8) | raw[9];
    } else if atyp == ATYP_DOMAIN {
        if dlen == 0 { return false; }
        req.host.append(raw[5..5 + dlen]);
        let po = 5 + dlen;
        req.port = ((raw[po] as u16) << 8) | raw[po + 1];
    } else {
        req.host.append(raw[4..20]);
        req.port = ((raw[20] as u16) << 8) | raw[21];
    }
    return true;
}

fn encode_reply_ipv4(rep: u8, ip: const u8[:], port: u16, out: u8[>..]&) -> bool {
    if ip.len != 4 { return false; }
    out.push(VER);
    out.push(rep);
    out.push(0);
    out.push(ATYP_IPV4);
    out.append(ip);
    push_u16_be(out, port);
    return true;
}
