// Pure-K IPv4/IPv6 addresses, CIDR prefixes, and SSRF safety predicates
// (RFC 4291 / RFC 4632 / RFC 5952; inspired by Go's `net/netip`).
namespace ip;

import std;

// Compact value type representing an IPv4 or IPv6 address (zero heap allocation).
// When `is_v6 == false`, the 4 IPv4 octets are stored in `bytes[0..4]`.
struct IpAddr {
    bytes: u8[16] = [0; 16],
    is_v6: bool   = false,
}

struct Prefix {
    addr: IpAddr = IpAddr { .. },
    bits: u8     = 0,
}

fn v4(a: u8, b: u8, c: u8, d: u8) -> IpAddr {
    var out = IpAddr { is_v6: false, .. };
    out.bytes[0] = a;
    out.bytes[1] = b;
    out.bytes[2] = c;
    out.bytes[3] = d;
    return out;
}

fn v6(bytes: const u8[:]) -> IpAddr {
    var out = IpAddr { is_v6: true, .. };
    let n = if bytes.len < 16 { bytes.len } else { 16 };
    for i in n { out.bytes[i] = bytes[i]; }
    return out;
}

fn eq(a: IpAddr, b: IpAddr) -> bool {
    if a.is_v6 != b.is_v6 { return false; }
    let n: i64 = if a.is_v6 { 16 } else { 4 };
    for i in n {
        if a.bytes[i] != b.bytes[i] { return false; }
    }
    return true;
}

// True if `a` is an IPv4-mapped IPv6 address (`::ffff:a.b.c.d`).
fn is_v4_mapped(a: IpAddr) -> bool {
    if !a.is_v6 { return false; }
    for i in 10 { if a.bytes[i] != 0 { return false; } }
    return a.bytes[10] == 0xff && a.bytes[11] == 0xff;
}

// Unwrap `::ffff:a.b.c.d` to its IPv4 address; returns `a` unchanged otherwise.
fn unmap(a: IpAddr) -> IpAddr {
    if !is_v4_mapped(a) { return a; }
    return v4(a.bytes[12], a.bytes[13], a.bytes[14], a.bytes[15]);
}

// Parse strict dotted-quad IPv4 (rejects leading zeros like `0177.0.0.1` to prevent octal SSRF bypass).
fn parse_v4(s: const u8[:], out: IpAddr&) -> bool {
    var octs: u8[4] = [0; 4];
    var part: i64   = 0;
    var i:    i64   = 0;
    while part < 4 {
        if i >= s.len { return false; }
        let start = i;
        var val: i64 = 0;
        while i < s.len && s[i] >= '0' && s[i] <= '9' {
            val = val * 10 + (s[i] - '0');
            if val > 255 { return false; }
            i += 1;
        }
        let dlen = i - start;
        if dlen == 0 || (dlen > 1 && s[start] == '0') { return false; }
        octs[part] = val as! u8;
        part += 1;
        if part < 4 {
            if i >= s.len || s[i] != '.' { return false; }
            i += 1;
        }
    }
    if i != s.len { return false; }
    out = v4(octs[0], octs[1], octs[2], octs[3]);
    return true;
}

fn hex_val(c: u8) -> i64 {
    if c >= '0' && c <= '9' { return (c - '0') as i64; }
    if c >= 'a' && c <= 'f' { return (c - 'a') as i64 + 10; }
    if c >= 'A' && c <= 'F' { return (c - 'A') as i64 + 10; }
    return -1;
}

// Parse RFC 4291 IPv6 address (supports `::` compression and trailing embedded IPv4 `::ffff:1.2.3.4`).
fn parse_v6(s: const u8[:], out: IpAddr&) -> bool {
    if s.len < 2 { return false; }
    var groups: u16[8] = [0; 8];
    var ng:     i64    = 0;
    var dbl:    i64    = -1;
    var i:      i64    = 0;
    if s[0] == ':' {
        if s[1] != ':' { return false; }
        dbl = 0;
        i = 2;
        if i == s.len {
            out = IpAddr { is_v6: true, .. };
            return true;
        }
    }
    while i < s.len {
        if ng >= 8 { return false; }
        // Check for embedded IPv4 tail (contains '.' before any ':')
        var has_dot = false;
        var scan = i;
        while scan < s.len && s[scan] != ':' {
            if s[scan] == '.' { has_dot = true; break; }
            scan += 1;
        }
        if has_dot {
            if ng > 6 { return false; }
            var ipv4 = IpAddr { .. };
            if !parse_v4(s[i..], ipv4) { return false; }
            groups[ng] = ((ipv4.bytes[0] as u16) << 8) | ipv4.bytes[1];
            groups[ng + 1] = ((ipv4.bytes[2] as u16) << 8) | ipv4.bytes[3];
            ng += 2;
            i = s.len;
            break;
        }
        let gstart = i;
        var val: i64 = 0;
        while i < s.len {
            let hv = hex_val(s[i]);
            if hv < 0 { break; }
            val = (val << 4) | hv;
            i += 1;
            if i - gstart > 4 { return false; }
        }
        if i == gstart { return false; }
        groups[ng] = val as! u16;
        ng += 1;
        if i == s.len { break; }
        if s[i] != ':' { return false; }
        i += 1;
        if i == s.len { return false; }
        if s[i] == ':' {
            if dbl >= 0 { return false; }
            dbl = ng;
            i += 1;
            if i == s.len { break; }
        }
    }
    var full: u16[8] = [0; 8];
    if dbl >= 0 {
        if ng >= 8 { return false; }
        let zeros = 8 - ng;
        for k in dbl { full[k] = groups[k]; }
        for k in ng - dbl { full[dbl + zeros + k] = groups[dbl + k]; }
    } else {
        if ng != 8 { return false; }
        for k in 8 { full[k] = groups[k]; }
    }
    var res = IpAddr { is_v6: true, .. };
    for k in 8 {
        res.bytes[k * 2] = (full[k] >> 8) as! u8;
        res.bytes[k * 2 + 1] = (full[k] & 0xff) as! u8;
    }
    out = res;
    return true;
}

// Parse either an IPv4 or IPv6 literal.
fn parse(s: const u8[:], out: IpAddr&) -> bool {
    for i in s.len {
        if s[i] == ':' { return parse_v6(s, out); }
    }
    return parse_v4(s, out);
}

fn push_hex_u16(out: u8[>..]&, v: u16) {
    let hex_chars = "0123456789abcdef";
    var started = false;
    for shift_i in 4 {
        let sh = ((3 - shift_i) * 4) as! u16;
        let nib = ((v >> sh) & 0xf) as i64;
        if nib != 0 || started || shift_i == 3 {
            out.push(hex_chars[nib]);
            started = true;
        }
    }
}

fn format_v4(a: IpAddr, out: u8[>..]&) {
    format(out, a.bytes[0]);
    out.push('.');
    format(out, a.bytes[1]);
    out.push('.');
    format(out, a.bytes[2]);
    out.push('.');
    format(out, a.bytes[3]);
}

// Format in canonical dotted-quad (IPv4) or RFC 5952 compressed IPv6 form.
fn format_ip(a: IpAddr, out: u8[>..]&) {
    if !a.is_v6 {
        format_v4(a, out);
        return;
    }
    if is_v4_mapped(a) {
        out.append("::ffff:");
        format_v4(unmap(a), out);
        return;
    }
    var g: u16[8] = [0; 8];
    for k in 8 { g[k] = ((a.bytes[k * 2] as u16) << 8) | a.bytes[k * 2 + 1]; }
    // RFC 5952 §4.2: compress the longest run of >= 2 consecutive zero groups (first wins ties).
    var best_start: i64 = -1;
    var best_len:   i64 = 1;
    var cur_start:  i64 = -1;
    var cur_len:    i64 = 0;
    for k in 8 {
        if g[k] == 0 {
            if cur_start < 0 { cur_start = k; cur_len = 1; }
            else { cur_len += 1; }
            if cur_len > best_len { best_start = cur_start; best_len = cur_len; }
        } else {
            cur_start = -1;
            cur_len = 0;
        }
    }
    var k: i64 = 0;
    while k < 8 {
        if k == best_start {
            out.append("::");
            k += best_len;
            continue;
        }
        if k > 0 && k != best_start + best_len { out.push(':'); }
        push_hex_u16(out, g[k]);
        k += 1;
    }
}

// Parse CIDR prefix (`10.0.0.0/8`, `fe80::/10`).
fn parse_prefix(s: const u8[:], out: Prefix&) -> bool {
    var slash: i64 = -1;
    for i in s.len {
        if s[i] == '/' { slash = i; break; }
    }
    if slash <= 0 || slash + 1 >= s.len { return false; }
    var addr = IpAddr { .. };
    if !parse(s[..slash], addr) { return false; }
    let max_bits: i64 = if addr.is_v6 { 128 } else { 32 };
    let bslice = s[slash + 1..];
    if bslice.len > 1 && bslice[0] == '0' { return false; }
    var bits: i64 = 0;
    for i in bslice.len {
        let c = bslice[i];
        if c < '0' || c > '9' { return false; }
        bits = bits * 10 + (c - '0');
        if bits > max_bits { return false; }
    }
    out = Prefix { addr: addr, bits: bits as! u8 };
    return true;
}

// Zero host bits beyond `p.bits`.
fn masked(p: Prefix) -> Prefix {
    var a = p.addr;
    let total: i64 = if a.is_v6 { 16 } else { 4 };
    let full_bytes = (p.bits as i64) / 8;
    let rem_bits = (p.bits as i64) % 8;
    for i in total {
        if i > full_bytes {
            a.bytes[i] = 0;
        } else if i == full_bytes && rem_bits > 0 {
            let mask = (0xff << (8 - rem_bits)) as! u8;
            a.bytes[i] = a.bytes[i] & mask;
        } else if i == full_bytes {
            a.bytes[i] = 0;
        }
    }
    return Prefix { addr: a, bits: p.bits };
}

fn contains(p: Prefix, a: IpAddr) -> bool {
    if p.addr.is_v6 != a.is_v6 { return false; }
    let full_bytes = (p.bits as i64) / 8;
    let rem_bits = (p.bits as i64) % 8;
    for i in full_bytes {
        if p.addr.bytes[i] != a.bytes[i] { return false; }
    }
    if rem_bits > 0 {
        let mask = (0xff << (8 - rem_bits)) as! u8;
        if (p.addr.bytes[full_bytes] & mask) != (a.bytes[full_bytes] & mask) { return false; }
    }
    return true;
}

fn overlaps(a: Prefix, b: Prefix) -> bool {
    if a.addr.is_v6 != b.addr.is_v6 { return false; }
    return contains(a, b.addr) || contains(b, a.addr);
}

fn format_prefix(p: Prefix, out: u8[>..]&) {
    format_ip(p.addr, out);
    out.push('/');
    format(out, p.bits);
}

// ---- Security & SSRF predicates (automatically unwrap `::ffff:a.b.c.d`) ----

fn is_unspecified(raw: IpAddr) -> bool {
    let a = unmap(raw);
    let n: i64 = if a.is_v6 { 16 } else { 4 };
    for i in n { if a.bytes[i] != 0 { return false; } }
    return true;
}

fn is_loopback(raw: IpAddr) -> bool {
    let a = unmap(raw);
    if !a.is_v6 { return a.bytes[0] == 127; }
    for i in 15 { if a.bytes[i] != 0 { return false; } }
    return a.bytes[15] == 1;
}

fn is_private(raw: IpAddr) -> bool {
    let a = unmap(raw);
    if !a.is_v6 {
        let b0 = a.bytes[0];
        let b1 = a.bytes[1];
        return b0 == 10 || (b0 == 172 && b1 >= 16 && b1 <= 31) || (b0 == 192 && b1 == 168);
    }
    // RFC 4193 Unique Local Addresses: fc00::/7
    return (a.bytes[0] & 0xfe) == 0xfc;
}

fn is_link_local(raw: IpAddr) -> bool {
    let a = unmap(raw);
    if !a.is_v6 { return a.bytes[0] == 169 && a.bytes[1] == 254; }
    // RFC 4291 Link-Local Unicast: fe80::/10
    return a.bytes[0] == 0xfe && (a.bytes[1] & 0xc0) == 0x80;
}

fn is_multicast(raw: IpAddr) -> bool {
    let a = unmap(raw);
    if !a.is_v6 { return (a.bytes[0] & 0xf0) == 0xe0; }
    return a.bytes[0] == 0xff;
}

// RFC 6598 Shared Address Space (CGNAT): 100.64.0.0/10
fn is_cgnat(raw: IpAddr) -> bool {
    let a = unmap(raw);
    return !a.is_v6 && a.bytes[0] == 100 && (a.bytes[1] & 0xc0) == 64;
}

// RFC 5737 / RFC 3849 Documentation ranges (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`, `2001:db8::/32`).
fn is_documentation(raw: IpAddr) -> bool {
    let a = unmap(raw);
    if !a.is_v6 {
        return (a.bytes[0] == 192 && a.bytes[1] == 0 && a.bytes[2] == 2) ||
               (a.bytes[0] == 198 && a.bytes[1] == 51 && a.bytes[2] == 100) ||
               (a.bytes[0] == 203 && a.bytes[1] == 0 && a.bytes[2] == 113);
    }
    return a.bytes[0] == 0x20 && a.bytes[1] == 0x01 && a.bytes[2] == 0x0d && a.bytes[3] == 0xb8;
}

// True if `raw` is a globally routable unicast address (safe default for SSRF allow-checks).
fn is_global_unicast(raw: IpAddr) -> bool {
    let a = unmap(raw);
    if is_unspecified(a) || is_loopback(a) || is_private(a) ||
       is_link_local(a) || is_multicast(a) || is_cgnat(a) || is_documentation(a) {
        return false;
    }
    if !a.is_v6 {
        // Reject 0.0.0.0/8 ("this network") and 240.0.0.0/4 (reserved + broadcast 255.255.255.255).
        if a.bytes[0] == 0 || a.bytes[0] >= 240 { return false; }
    }
    return true;
}
