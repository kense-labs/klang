// Pure-K RFC 1035 DNS wire packet encoder and compression-pointer-safe response decoder.
// Ready for UDP (`stdlib/net.k`) and DNS-over-HTTPS (`stdlib/http/client.k` `application/dns-message`).
namespace dns;

import std;
import binary;

const TYPE_A:     u16 = 1;
const TYPE_CNAME: u16 = 5;
const TYPE_MX:    u16 = 15;
const TYPE_TXT:   u16 = 16;
const TYPE_AAAA:  u16 = 28;
const CLASS_IN:   u16 = 1;

const MAX_JUMPS: i32 = 16;

struct Header {
    id:      u16 = 0,
    flags:   u16 = 0,
    qdcount: u16 = 0,
    ancount: u16 = 0,
    nscount: u16 = 0,
    arcount: u16 = 0,
}

struct Record {
    name_start:  i64 = 0,
    name_len:    i64 = 0,
    rtype:       u16 = 0,
    rclass:      u16 = 0,
    ttl:         u32 = 0,
    rdata_start: i64 = 0,
    rdata_len:   i64 = 0,
}

root struct Response {
    header:  Header = Header { .. },
    buf:     u8[>..],
    answers: Record[>..],
}

fn push_u16be(v: u16, out: u8[>..]&) {
    out.push((v >> 8) as! u8);
    out.push((v & 0xff) as! u8);
}

// Encode a domain name as RFC 1035 length-prefixed labels ending with 0x00.
fn encode_name(domain: const u8[:], out: u8[>..]&) -> bool {
    var d = domain;
    if d.len > 0 && d[d.len - 1] == '.' { d = d[..d.len - 1]; }
    if d.len == 0 {
        out.push(0);
        return true;
    }
    if d.len > 253 { return false; }
    var i: i64 = 0;
    while i < d.len {
        var end = i;
        while end < d.len && d[end] != '.' { end += 1; }
        let llen = end - i;
        if llen == 0 || llen > 63 { return false; }
        out.push(llen as! u8);
        out.append(d[i..end]);
        i = if end < d.len { end + 1 } else { end };
    }
    out.push(0);
    return true;
}

// Build a standard RFC 1035 DNS query packet (1 question, CLASS_IN).
fn encode_query(id: u16, domain: const u8[:], qtype: u16, recursion_desired: bool, out: u8[>..]&) -> bool {
    let start = out.len;
    push_u16be(id, out);
    let flags: u16 = if recursion_desired { 0x0100 } else { 0x0000 };
    push_u16be(flags, out);
    push_u16be(1, out); // QDCOUNT
    push_u16be(0, out); // ANCOUNT
    push_u16be(0, out); // NSCOUNT
    push_u16be(0, out); // ARCOUNT
    if !encode_name(domain, out) {
        out.resize(start);
        return false;
    }
    push_u16be(qtype, out);
    push_u16be(CLASS_IN, out);
    return true;
}

fn parse_header(pkt: const u8[:], out: Header&) -> bool {
    if pkt.len < 12 { return false; }
    out = Header {
        id:      binary::u16be(pkt, 0),
        flags:   binary::u16be(pkt, 2),
        qdcount: binary::u16be(pkt, 4),
        ancount: binary::u16be(pkt, 6),
        nscount: binary::u16be(pkt, 8),
        arcount: binary::u16be(pkt, 10),
    };
    return true;
}

// Decode a DNS name at `pos`, safely following RFC 1035 §4.1.4 compression pointers
// with strict hop limit (`MAX_JUMPS = 16`) and total length cap (255 bytes).
// Advances `pos` past the name in the original stream.
fn decode_name(pkt: const u8[:], pos: i64&, name_out: u8[>..]&) -> bool {
    var cur = pos;
    var jumped = false;
    var end_pos = pos;
    var jumps: i32 = 0;
    let out_start = name_out.len;

    while cur < pkt.len {
        let b = pkt[cur];
        if b == 0 {
            if !jumped { end_pos = cur + 1; }
            pos = end_pos;
            return true;
        }
        if (b & 0xc0) == 0xc0 {
            if cur + 1 >= pkt.len { return false; }
            jumps += 1;
            if jumps > MAX_JUMPS { return false; }
            let off = ((((b & 0x3f) as u16) << 8) | pkt[cur + 1]) as i64;
            if off >= pkt.len { return false; }
            if !jumped {
                end_pos = cur + 2;
                jumped = true;
            }
            cur = off;
            continue;
        }
        if (b & 0xc0) != 0 { return false; } // invalid label type
        let llen = b as i64;
        if cur + 1 + llen > pkt.len { return false; }
        if name_out.len > out_start { name_out.push('.'); }
        if (name_out.len - out_start) + llen > 255 { return false; }
        name_out.append(pkt[cur + 1..cur + 1 + llen]);
        cur += 1 + llen;
    }
    return false;
}

// Parse an RFC 1035 DNS response packet, decoding header, skipping questions, and extracting all answer records.
// For CNAME records, `rdata` is decoded into the target domain name; for A/AAAA/TXT/MX, raw rdata bytes are stored.
fn parse_response(pkt: const u8[:], resp: Response&) -> bool {
    resp.buf.clear();
    resp.answers.clear();
    if !parse_header(pkt, resp.header) { return false; }
    var pos: i64 = 12;

    // Skip Question section
    var qname: u8[>..] = [];
    for _ in resp.header.qdcount as i64 {
        qname.clear();
        if !decode_name(pkt, pos, qname) { return false; }
        if pos + 4 > pkt.len { return false; }
        pos += 4;
    }

    // Parse Answer section
    for _ in resp.header.ancount as i64 {
        let ns = resp.buf.len;
        if !decode_name(pkt, pos, resp.buf) { return false; }
        let nl = resp.buf.len - ns;
        if pos + 10 > pkt.len { return false; }
        let rtype = binary::u16be(pkt, pos);
        let rclass = binary::u16be(pkt, pos + 2);
        let ttl = binary::u32be(pkt, pos + 4);
        let rdlen = binary::u16be(pkt, pos + 8) as i64;
        pos += 10;
        if pos + rdlen > pkt.len { return false; }

        let rs = resp.buf.len;
        if rtype == TYPE_CNAME {
            var cname_pos = pos;
            if !decode_name(pkt, cname_pos, resp.buf) { return false; }
        } else {
            resp.buf.append(pkt[pos..pos + rdlen]);
        }
        let rl = resp.buf.len - rs;
        pos += rdlen;

        resp.answers.push(Record {
            name_start:  ns,
            name_len:    nl,
            rtype:       rtype,
            rclass:      rclass,
            ttl:         ttl,
            rdata_start: rs,
            rdata_len:   rl,
        });
    }
    return true;
}

fn rcode(h: Header) -> u8 { return (h.flags & 0x0f) as! u8; }
fn is_response(h: Header) -> bool { return (h.flags & 0x8000) != 0; }
