// The K standard library: `net.mac`: IEEE 802 MAC-48 / EUI-48 hardware address
// parser (colon, hyphen, and Cisco dotted formats), formatter, and classifier.

namespace mac;

import std;

const HEX_LOWER: const u8[16] = "0123456789abcdef";
const HEX_UPPER: const u8[16] = "0123456789ABCDEF";

struct Mac {
    bytes: u8[6] = [0; 6],
}

fn hex_nib(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as! i32; }
    if c >= 'a' && c <= 'f' { return (10 + (c - 'a')) as! i32; }
    if c >= 'A' && c <= 'F' { return (10 + (c - 'A')) as! i32; }
    return -1;
}

fn parse_byte(s: const u8[:], off: i64, out: u8&) -> bool {
    let hi = hex_nib(s[off]);
    let lo = hex_nib(s[off + 1]);
    if hi < 0 || lo < 0 { return false; }
    out = ((hi << 4) | lo) as! u8;
    return true;
}

// Parse a MAC-48 address in colon (`aa:bb:cc:dd:ee:ff`), hyphen (`AA-BB-CC-DD-EE-FF`),
// or Cisco dotted (`aabb.ccdd.eeff`) notation.
fn parse(s: const u8[:]) -> Mac, bool {
    var m = Mac { .. };
    if s.len == 17 {
        let sep = s[2];
        if sep != ':' && sep != '-' { return m, false; }
        for i in 6 {
            if i > 0 && s[i * 3 - 1] != sep { return m, false; }
            if !parse_byte(s, i * 3, m.bytes[i]) { return m, false; }
        }
        return m, true;
    }
    if s.len == 14 {
        if s[4] != '.' || s[9] != '.' { return m, false; }
        let offs: i64[6] = [0, 2, 5, 7, 10, 12];
        for i in 6 {
            if !parse_byte(s, offs[i], m.bytes[i]) { return m, false; }
        }
        return m, true;
    }
    return m, false;
}

fn format_impl(m: Mac, sep: u8, upper: bool, out: u8[>..]&) {
    let tbl = if upper { HEX_UPPER[..] } else { HEX_LOWER[..] };
    for i in 6 {
        if i > 0 { out.push(sep); }
        let b = m.bytes[i];
        out.push(tbl[(b >> 4) & 0xf]);
        out.push(tbl[b & 0xf]);
    }
}

// Format as canonical lowercase colon-separated (`aa:bb:cc:dd:ee:ff`).
fn format(m: Mac, out: u8[>..]&) { format_impl(m, ':', false, out); }

// Format as IEEE uppercase hyphen-separated (`AA-BB-CC-DD-EE-FF`).
fn format_upper(m: Mac, out: u8[>..]&) { format_impl(m, '-', true, out); }

fn is_zero(m: Mac) -> bool {
    var acc: u8 = 0;
    for i in 6 { acc |= m.bytes[i]; }
    return acc == 0;
}

fn is_broadcast(m: Mac) -> bool {
    var acc: u8 = 0xff;
    for i in 6 { acc &= m.bytes[i]; }
    return acc == 0xff;
}

fn is_multicast(m: Mac) -> bool { return (m.bytes[0] & 0x01) != 0; }
fn is_unicast(m: Mac) -> bool { return (m.bytes[0] & 0x01) == 0; }
fn is_locally_administered(m: Mac) -> bool { return (m.bytes[0] & 0x02) != 0; }

fn eq(a: Mac, b: Mac) -> bool {
    for i in 6 {
        if a.bytes[i] != b.bytes[i] { return false; }
    }
    return true;
}

fn cmp(a: Mac, b: Mac) -> i32 {
    for i in 6 {
        if a.bytes[i] < b.bytes[i] { return -1; }
        if a.bytes[i] > b.bytes[i] { return 1; }
    }
    return 0;
}
