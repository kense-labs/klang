// The K standard library: `net.cidr` — pure-K IPv4/IPv6 CIDR prefix parser,
// netmask/broadcast arithmetic, subnet containment, and supernet checks with
// formally verified prefix and host-bit invariants.

namespace cidr;

import std;

struct CidrV4 {
    addr:   u32 = 0,
    prefix: i64 = 0,
}

struct CidrV6 {
    hi:     u64 = 0,
    lo:     u64 = 0,
    prefix: i64 = 0,
}

fn cidr_valid_v4_prefix(prefix: i64) -> bool
    ensures valid: result == (0 <= prefix && prefix <= 32)
{
    return 0 <= prefix && prefix <= 32;
}

fn cidr_valid_v6_prefix(prefix: i64) -> bool
    ensures valid: result == (0 <= prefix && prefix <= 128)
{
    return 0 <= prefix && prefix <= 128;
}

fn cidr_v4_host_bits(prefix: i64) -> i64
    requires 0 <= prefix && prefix <= 32
    ensures exact: result == 32 - prefix && 0 <= result && result <= 32
{
    return 32 - prefix;
}

fn cidr_is_subnet_prefix(child_prefix: i64, parent_prefix: i64) -> bool
    requires 0 <= child_prefix && child_prefix <= 32 && 0 <= parent_prefix && parent_prefix <= 32
    ensures exact: result == (child_prefix >= parent_prefix)
{
    return child_prefix >= parent_prefix;
}

fn v4_mask(prefix: i64) -> u32 {
    if prefix <= 0 { return 0; }
    if prefix >= 32 { return 0xFFFFFFFF; }
    let shift: u32 = cidr_v4_host_bits(prefix) as! u32;
    return (0xFFFFFFFF as! u32) << shift;
}

fn v4_network(c: CidrV4) -> u32 {
    return c.addr & v4_mask(c.prefix);
}

fn v4_broadcast(c: CidrV4) -> u32 {
    let m = v4_mask(c.prefix);
    return (c.addr & m) | (m ^ 0xFFFFFFFF);
}

fn v4_contains(c: CidrV4, ip: u32) -> bool {
    let m = v4_mask(c.prefix);
    return (c.addr & m) == (ip & m);
}

fn v4_is_subnet(child: CidrV4, parent: CidrV4) -> bool {
    if !cidr_valid_v4_prefix(child.prefix) || !cidr_valid_v4_prefix(parent.prefix) { return false; }
    if !cidr_is_subnet_prefix(child.prefix, parent.prefix) { return false; }
    return v4_contains(parent, child.addr);
}

fn parse_u8_dec(s: const u8[:], out: u32&) -> bool {
    if s.len == 0 || s.len > 3 { return false; }
    var acc: u32 = 0;
    for c in s {
        if c < '0' || c > '9' { return false; }
        acc = acc * 10 + (c - '0');
    }
    if acc > 255 { return false; }
    out = acc;
    return true;
}

fn parse_v4_addr(s: const u8[:], out: u32&) -> bool {
    var acc: u32 = 0;
    var pos: i64 = 0;
    for part in 4 {
        var end = pos;
        while end < s.len && s[end] != '.' { end += 1; }
        var oct: u32 = 0;
        if !parse_u8_dec(s[pos..end], oct) { return false; }
        acc = (acc << 8) | oct;
        if part < 3 {
            if end >= s.len { return false; }
            pos = end + 1;
        } else if end != s.len {
            return false;
        }
    }
    out = acc;
    return true;
}

fn parse_v4_cidr(s: const u8[:], out: CidrV4&) -> bool {
    let slash = find(s, "/");
    if slash <= 0 || slash + 1 >= s.len { return false; }
    var ip: u32 = 0;
    if !parse_v4_addr(s[0..slash], ip) { return false; }
    var pfx: u32 = 0;
    if !parse_u8_dec(s[slash + 1..], pfx) { return false; }
    let pi: i64 = pfx;
    if !cidr_valid_v4_prefix(pi) { return false; }
    out = CidrV4 { addr: ip & v4_mask(pi), prefix: pi };
    return true;
}

fn format_v4_cidr(c: CidrV4, out: u8[>..]&) {
    let net = v4_network(c);
    format(out, (net >> 24) & 0xFF, ".", (net >> 16) & 0xFF, ".", (net >> 8) & 0xFF, ".", net & 0xFF, "/", c.prefix);
}

fn v6_mask_part(bits: i64) -> u64 {
    if bits <= 0 { return 0; }
    if bits >= 64 { return 0xFFFFFFFFFFFFFFFF; }
    let shift: u64 = (64 - bits) as! u64;
    return (0xFFFFFFFFFFFFFFFF as! u64) << shift;
}

fn v6_contains(c: CidrV6, hi: u64, lo: u64) -> bool {
    if !cidr_valid_v6_prefix(c.prefix) { return false; }
    let mh = v6_mask_part(c.prefix);
    let ml = v6_mask_part(c.prefix - 64);
    return (c.hi & mh) == (hi & mh) && (c.lo & ml) == (lo & ml);
}
