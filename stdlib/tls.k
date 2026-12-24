// Pure-K RFC 8446 TLS 1.3 & X.509v3 P-256 Standard Library (`stdlib/tls.k`).
//
// Zero external C dependencies (no OpenSSL): built purely in K on `stdlib/crypto.k`,
// `stdlib/net.k`, `stdlib/os.k`, `stdlib/time.k`, and `stdlib/hex.k`.
//
// Supported cipher suites:
//   - TLS_AES_128_GCM_SHA256       (0x1301)
//   - TLS_CHACHA20_POLY1305_SHA256 (0x1303)
// Key exchange: X25519 (0x001d)
// Signatures:   ECDSA P-256 SHA-256 (0x0403)
// Auth modes:   Server TLS and Mutual TLS (mTLS)

namespace tls;

import std;
import crypto;
import net;
import os;
import time;
import hex;
import encoding.pem;
import crypto.x509;
import crypto.crl;
import crypto.ocsp;

const REVOCATION_NONE:         i32 = 0;
const REVOCATION_CRL:          i32 = 1;
const REVOCATION_OCSP_STAPLED: i32 = 2;

extern fn raw_load_system_roots(out: u8[>..]&) -> bool = "k_os_load_system_roots";

root struct TrustStore {
    der_bundle: u8[>..] = [],
    cert_count: i64     = 0,
}

fn tls_valid_revocation_policy(policy: i32) -> bool
    ensures valid: result == (policy == REVOCATION_NONE || policy == REVOCATION_CRL || policy == REVOCATION_OCSP_STAPLED)
{
    return policy == REVOCATION_NONE || policy == REVOCATION_CRL || policy == REVOCATION_OCSP_STAPLED;
}

fn tls_trust_store_has_roots(cert_count: i64) -> bool
    ensures valid: result == (cert_count > 0)
{
    return cert_count > 0;
}

const CIPHER_AES_128_GCM_SHA256:       u16 = 0x1301;
const CIPHER_CHACHA20_POLY1305_SHA256: u16 = 0x1303;

const ALERT_UNEXPECTED_MESSAGE:   u8 = 10;
const ALERT_BAD_RECORD_MAC:       u8 = 20;
const ALERT_BAD_CERTIFICATE:      u8 = 42;
const ALERT_CERTIFICATE_EXPIRED:  u8 = 45;
const ALERT_UNKNOWN_CA:           u8 = 48;
const ALERT_DECODE_ERROR:         u8 = 50;
const ALERT_DECRYPT_ERROR:        u8 = 51;
const ALERT_PROTOCOL_VERSION:     u8 = 70;
const ALERT_CERTIFICATE_REQUIRED: u8 = 116;

struct Session {
    key:    u8[32]  = [0; 32],
    rk:     u8[176] = [0; 176],
    h:      u8[16]  = [0; 16],
    iv:     u8[12]  = [0; 12],
    secret: u8[32]  = [0; 32],
    seq:    u64     = 0,
    cipher: u16     = 0x1303,
    live:   bool    = false,
}

struct Channel {
    rx:     Session = Session { .. },
    tx:     Session = Session { .. },
    cipher: u16     = 0x1303,
    eof:    bool    = false,
}

fn close_session(s: Session&) {
    secure_zero(s.key[..]);
    secure_zero(s.rk[..]);
    secure_zero(s.h[..]);
    secure_zero(s.iv[..]);
    secure_zero(s.secret[..]);
    s = Session { .. };
}

fn reset(ch: Channel&) {
    close_session(ch.rx);
    close_session(ch.tx);
    ch.cipher = CIPHER_CHACHA20_POLY1305_SHA256;
    ch.eof = false;
}

fn cipher_seq_limit(cipher: u16) -> u64 {
    return if cipher == CIPHER_AES_128_GCM_SHA256 { 16777216 } else { 0xffffffffffffffff };
}

fn install_session(s: Session&, secret: const u8[:], cipher: u16) {
    close_session(s);
    let key_len: i64 = if cipher == CIPHER_AES_128_GCM_SHA256 { 16 } else { 32 };
    var k = crypto::hkdf_expand_label(secret, "key", "", key_len);
    var iv = crypto::hkdf_expand_label(secret, "iv", "", 12);
    for i in key_len { s.key[i] = k[i]; }
    if cipher == CIPHER_AES_128_GCM_SHA256 {
        crypto::aes128_expand_key(s.key[..16], s.rk[..]);
        let zeros16: u8[16] = [0; 16];
        crypto::aes128_encrypt_block_rk(s.rk[..], zeros16[..], s.h[..]);
    }
    for i in 12 { s.iv[i] = iv[i]; }
    let slen = if secret.len < 32 { secret.len } else { 32 };
    for i in slen { s.secret[i] = secret[i]; }
    secure_zero(k[..]);
    secure_zero(iv[..]);
    s.seq = 0;
    s.cipher = cipher;
    s.live = true;
}

// RFC 8446 §7.2 traffic key rotation: secret_{N+1} = HKDF-Expand-Label(secret_N, "traffic upd", "", 32).
fn update_session_key(s: Session&) {
    if !s.live { return; }
    var next_secret = crypto::hkdf_expand_label(s.secret[..], "traffic upd", "", 32);
    let c = s.cipher;
    install_session(s, next_secret[..], c);
    secure_zero(next_secret[..]);
}

fn big(s: const u8[:], at: i64, n: i64) -> i64 {
    if at < 0 || at + n > s.len { return -1; }
    var x: i64 = 0;
    for j in n { x = (x << 8) | s[at + j]; }
    return x;
}

fn put16(buf: u8[>..]&, v: i64) {
    buf.push(((v >> 8) & 0xff) as! u8);
    buf.push((v & 0xff) as! u8);
}

fn put24(buf: u8[>..]&, v: i64) {
    buf.push(((v >> 16) & 0xff) as! u8);
    buf.push(((v >> 8) & 0xff) as! u8);
    buf.push((v & 0xff) as! u8);
}

fn aead_seal(s: const Session&, nonce: const u8[:], aad: const u8[:], plain: const u8[:], out: u8[>..]&) -> bool {
    if s.cipher == CIPHER_AES_128_GCM_SHA256 {
        return crypto::aes128_gcm_seal_rkh(s.rk[..], s.h[..], nonce, aad, plain, out);
    }
    if s.cipher == CIPHER_CHACHA20_POLY1305_SHA256 {
        return crypto::chacha20_poly1305_seal(s.key[..], nonce, aad, plain, out);
    }
    return false;
}

fn aead_open(s: const Session&, nonce: const u8[:], aad: const u8[:], ct_tag: const u8[:], out: u8[>..]&) -> bool {
    if s.cipher == CIPHER_AES_128_GCM_SHA256 {
        return crypto::aes128_gcm_open_rkh(s.rk[..], s.h[..], nonce, aad, ct_tag, out);
    }
    if s.cipher == CIPHER_CHACHA20_POLY1305_SHA256 {
        return crypto::chacha20_poly1305_open(s.key[..], nonce, aad, ct_tag, out);
    }
    return false;
}

fn protect_record(tx: Session&, kind: u8, data: const u8[:], wire: u8[>..]&) -> bool {
    // RFC 8446 §5.5: AES-128-GCM confidentiality limit is 2^24 records per traffic key.
    if !tx.live || tx.seq >= cipher_seq_limit(tx.cipher) || data.len > 16384 { return false; }
    var nonce = tx.iv;
    for j in 8 { nonce[11 - j] ^= ((tx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
    var hdr:     u8[5]   = [23, 3, 3, (((data.len + 17) >> 8) & 0xff) as! u8, ((data.len + 17) & 0xff) as! u8];
    var content: u8[>..] = [];
    content.append(data);
    content.push(kind);
    let start = wire.len;
    wire.append(hdr[..]);
    let ok = aead_seal(tx, nonce[..], hdr[..], content[..], wire);
    secure_zero(content[..]);
    secure_zero(nonce[..]);
    if !ok {
        wire.resize(start);
        return false;
    }
    tx.seq += 1;
    return true;
}

fn decrypt_record(rx: Session&, wire: const u8[:], expected_kind: u8, out: u8[>..]&) -> bool {
    if !rx.live || wire.len < 22 || wire.len > 16645 || big(wire, 0, 3) != 0x170303 ||
       big(wire, 3, 2) != wire.len - 5 || rx.seq >= cipher_seq_limit(rx.cipher) {
        return false;
    }
    var nonce = rx.iv;
    for j in 8 { nonce[11 - j] ^= ((rx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
    var clear: u8[>..] = [];
    let ok = aead_open(rx, nonce[..], wire[..5], wire[5..], clear);
    secure_zero(nonce[..]);
    if !ok { secure_zero(clear[..]); return false; }
    var n = clear.len;
    while n > 0 && clear[n - 1] == 0 { n -= 1; }
    if n == 0 || clear[n - 1] != expected_kind || n > 16385 {
        secure_zero(clear[..]);
        return false;
    }
    out.append(clear[..n - 1]);
    secure_zero(clear[..]);
    rx.seq += 1;
    return true;
}

fn send_fatal_alert_sync(fd: i64, tx: Session&, desc: u8) {
    if fd < 0 { return; }
    var wire: u8[>..] = [];
    let alert: u8[2] = [2, desc];
    if tx.live {
        if protect_record(tx, 21, alert[..], wire) { let _ = net::write_all(fd, wire[..]); }
    } else {
        let plain_alert: u8[7] = [21, 3, 3, 0, 2, 2, desc];
        let _ = net::write_all(fd, plain_alert[..]);
    }
}

async fn send_fatal_alert_async(fd: i64, tx: Session&, desc: u8, timeout_ms: i32 = 1000) {
    if fd < 0 { return; }
    var wire: u8[>..] = [];
    let alert: u8[2] = [2, desc];
    if tx.live {
        if protect_record(tx, 21, alert[..], wire) {
            let _ = await net::write_all_async(fd, wire[..], timeout_ms);
        }
    } else {
        let plain_alert: u8[7] = [21, 3, 3, 0, 2, 2, desc];
        let _ = await net::write_all_async(fd, plain_alert[..], timeout_ms);
    }
}

// ============================================================================
// Minimal DER / X.509v3 P-256 Parsing, Verification, and Issuing
// ============================================================================

struct DerSpan { pos: i64 = 0, first: i64 = 0, end: i64 = 0 }

fn der_tlv(s: const u8[:], parent: DerSpan&, tag: u8, out: DerSpan&) -> bool {
    let i = parent.pos;
    if i < 0 || parent.end > s.len || i + 2 > parent.end || s[i] != tag { return false; }
    var n = s[i + 1] as i64;
    var start = i + 2;
    if n >= 128 {
        let count = n - 128;
        if count == 0 || count > 3 || start + count > parent.end || s[start] == 0 { return false; }
        n = 0;
        for j in count { n = (n << 8) | s[start + j]; }
        if n < 128 { return false; }
        start += count;
    }
    if start + n > parent.end { return false; }
    out = DerSpan { pos: start, first: start, end: start + n };
    parent.pos = start + n;
    return true;
}

fn der_wrap(tag: u8, body: const u8[:], out: u8[>..]&) {
    out.push(tag);
    let n = body.len;
    if n < 128 {
        out.push(n as! u8);
    } else if n < 256 {
        out.push(0x81);
        out.push(n as! u8);
    } else if n < 65536 {
        out.push(0x82);
        out.push(((n >> 8) & 0xff) as! u8);
        out.push((n & 0xff) as! u8);
    } else {
        out.push(0x83);
        out.push(((n >> 16) & 0xff) as! u8);
        out.push(((n >> 8) & 0xff) as! u8);
        out.push((n & 0xff) as! u8);
    }
    out.append(body);
}

fn der_encode_name(cn: const u8[:], org: const u8[:], out: u8[>..]&) {
    var seq: u8[>..] = [];
    if org.len > 0 {
        var atv: u8[>..] = [];
        let oid_o: u8[5] = [6, 3, 85, 4, 10];
        atv.append(oid_o[..]);
        der_wrap(12, org, atv); // UTF8String
        var atv_seq: u8[>..] = [];
        der_wrap(48, atv[..], atv_seq);
        der_wrap(49, atv_seq[..], seq);
    }
    if cn.len > 0 {
        var atv: u8[>..] = [];
        let oid_cn: u8[5] = [6, 3, 85, 4, 3];
        atv.append(oid_cn[..]);
        der_wrap(12, cn, atv);
        var atv_seq: u8[>..] = [];
        der_wrap(48, atv[..], atv_seq);
        der_wrap(49, atv_seq[..], seq);
    }
    der_wrap(48, seq[..], out);
}

struct X509Info {
    tbs_start:     i64  = 0,
    tbs_end:       i64  = 0,
    issuer_start:  i64  = 0,
    issuer_end:    i64  = 0,
    subject_start: i64  = 0,
    subject_end:   i64  = 0,
    not_before:    i64  = 0,
    not_after:     i64  = 0,
    is_ca:         bool = false,
    has_path_len:  bool = false,
    path_len:      i64  = 0,
    has_san:       bool = false,
    san_start:     i64  = 0,
    san_end:       i64  = 0,
    has_ku:        bool = false,
    ku_bits:       u8   = 0,
    has_eku:       bool = false,
    eku_server:    bool = false,
    eku_client:    bool = false,
}

fn parse_dec_digits(s: const u8[:], at: i64, n: i64) -> i64 {
    if at < 0 || at + n > s.len || n <= 0 { return -1; }
    var v: i64 = 0;
    for i in n {
        let c = s[at + i];
        if c < '0' || c > '9' { return -1; }
        v = v * 10 + (c - '0');
    }
    return v;
}

// Parse ASN.1 UTCTime (tag 23: YYMMDDHHMMSSZ) or GeneralizedTime (tag 24: YYYYMMDDHHMMSSZ).
fn der_parse_asn1_time(s: const u8[:], parent: DerSpan&, unix_out: i64&) -> bool {
    if parent.pos >= parent.end || parent.end > s.len { return false; }
    let tag = s[parent.pos];
    var sp = DerSpan { .. };
    var year: i64 = 0;
    var off:  i64 = 0;
    if tag == 23 {
        if !der_tlv(s, parent, 23, sp) || sp.end - sp.first != 13 || s[sp.end - 1] != 'Z' { return false; }
        let yy = parse_dec_digits(s, sp.first, 2);
        if yy < 0 { return false; }
        year = if yy >= 50 { 1900 + yy } else { 2000 + yy };
        off = sp.first + 2;
    } else if tag == 24 {
        if !der_tlv(s, parent, 24, sp) || sp.end - sp.first != 15 || s[sp.end - 1] != 'Z' { return false; }
        year = parse_dec_digits(s, sp.first, 4);
        if year < 1900 { return false; }
        off = sp.first + 4;
    } else {
        return false;
    }
    let mon = parse_dec_digits(s, off, 2);
    let day = parse_dec_digits(s, off + 2, 2);
    let hr = parse_dec_digits(s, off + 4, 2);
    let min = parse_dec_digits(s, off + 6, 2);
    let sec = parse_dec_digits(s, off + 8, 2);
    if mon < 1 || mon > 12 || hr < 0 || hr > 23 || min < 0 || min > 59 || sec < 0 || sec > 59 { return false; }
    let max_d = time::days_in_month(year as! i32, mon as! u8) as i64;
    if day < 1 || day > max_d { return false; }
    unix_out = time::utc_to_unix(time::UtcDateTime {
        year:   year as! i32,
        month:  mon as! u8,
        day:    day as! u8,
        hour:   hr as! u8,
        minute: min as! u8,
        second: sec as! u8,
    });
    return true;
}

fn ascii_lower(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if ascii_lower(a[i]) != ascii_lower(b[i]) { return false; }
    }
    return true;
}

fn parse_ipv4_literal(s: const u8[:], ip4: u8[:]) -> bool {
    if s.len < 7 || s.len > 15 || ip4.len != 4 { return false; }
    var pos: i64 = 0;
    for oct in 4 {
        if pos >= s.len { return false; }
        let start = pos;
        var val: i64 = 0;
        while pos < s.len && s[pos] != '.' {
            let c = s[pos];
            if c < '0' || c > '9' { return false; }
            val = val * 10 + (c - '0');
            if val > 255 { return false; }
            pos += 1;
        }
        let dlen = pos - start;
        if dlen == 0 || dlen > 3 || (dlen > 1 && s[start] == '0') { return false; }
        ip4[oct] = val as! u8;
        if oct < 3 {
            if pos >= s.len || s[pos] != '.' { return false; }
            pos += 1;
        }
    }
    return pos == s.len;
}

fn parse_ipv6_literal(s: const u8[:], ip6: u8[:]) -> bool {
    if s.len < 2 || s.len > 39 || ip6.len != 16 { return false; }
    var head: u16[8] = [0; 8];
    var tail: u16[8] = [0; 8];
    var nh:   i64    = 0;
    var nt:   i64    = 0;
    var has_dc = false;
    var pos: i64 = 0;
    if s[0] == ':' {
        if s[1] != ':' { return false; }
        has_dc = true;
        pos = 2;
    }
    while pos < s.len {
        let start = pos;
        var val: u32 = 0;
        while pos < s.len && s[pos] != ':' {
            let d = ascii::hex_value(s[pos]);
            if d < 0 || pos - start >= 4 { return false; }
            val = (val << 4) | (d as u32);
            pos += 1;
        }
        if pos == start || nh + nt >= 8 { return false; }
        if !has_dc { head[nh] = val as! u16; nh += 1; } else { tail[nt] = val as! u16; nt += 1; }
        if pos < s.len {
            pos += 1;
            if pos >= s.len { return false; }
            if s[pos] == ':' {
                if has_dc { return false; }
                has_dc = true;
                pos += 1;
            }
        }
    }
    if (!has_dc && nh != 8) || (has_dc && nh + nt >= 8) { return false; }
    for i in 16 { ip6[i] = 0; }
    for i in nh { ip6[i * 2] = (head[i] >> 8) as! u8; ip6[i * 2 + 1] = (head[i] & 0xff) as! u8; }
    let base = 8 - nt;
    for i in nt { ip6[(base + i) * 2] = (tail[i] >> 8) as! u8; ip6[(base + i) * 2 + 1] = (tail[i] & 0xff) as! u8; }
    return true;
}

// RFC 6125 §6.4.3 DNS hostname match (case-insensitive exact or single leftmost label wildcard `*.a.b`).
fn dns_match_rfc6125(pattern: const u8[:], host: const u8[:]) -> bool {
    if pattern.len == 0 || host.len == 0 { return false; }
    for i in pattern.len { if pattern[i] == 0 { return false; } }
    for i in host.len { if host[i] == 0 { return false; } }
    var has_star = false;
    for i in pattern.len { if pattern[i] == '*' { has_star = true; break; } }
    if !has_star { return eq_ascii_ci(pattern, host); }
    // Never match IPv4/IPv6 literals or strings containing ':' against DNS wildcards.
    var tmp4: u8[4]  = [0; 4];
    var tmp6: u8[16] = [0; 16];
    if parse_ipv4_literal(host, tmp4[..]) || parse_ipv6_literal(host, tmp6[..]) { return false; }
    for i in host.len { if host[i] == ':' { return false; } }
    if pattern.len < 4 || pattern[0] != '*' || pattern[1] != '.' { return false; }
    let suffix = pattern[2..];
    var suffix_dots: i64 = 0;
    for i in suffix.len {
        if suffix[i] == '*' { return false; }
        if suffix[i] == '.' { suffix_dots += 1; }
    }
    // Require at least two labels in the suffix (e.g. `*.example.com`, rejecting `*.com`).
    if suffix_dots < 1 || suffix[0] == '.' || suffix[suffix.len - 1] == '.' { return false; }
    var first_dot: i64 = -1;
    for i in host.len {
        if host[i] == '.' { first_dot = i; break; }
    }
    if first_dot <= 0 || first_dot + 1 >= host.len { return false; }
    // Validate leftmost wildcard-matched label contains only valid DNS label chars.
    for i in first_dot {
        let c = host[i];
        let ok_ch = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                    (c >= '0' && c <= '9') || c == '-' || c == '_';
        if !ok_ch { return false; }
    }
    return eq_ascii_ci(suffix, host[first_dot + 1..]);
}

// Creates a DER-encoded X.509v3 P-256 certificate with optional DNS SAN and IPv4 SAN.
fn x509_create_cert_p256_san(subject_cn: const u8[:], subject_org: const u8[:],
                             issuer_cn:     const u8[:], issuer_org: const u8[:],
                             subject_pub65: const u8[:], signer_sec1: const u8[:],
                             is_ca:         bool, not_before_unix: i64, not_after_unix: i64,
                             san_dns:       const u8[:], san_ipv4: const u8[:],
                             der_out: u8[>..]&, path_len: i32 = -1) -> bool {
    if subject_pub65.len != 65 || subject_pub65[0] != 4 || signer_sec1.len != 121 { return false; }
    var tbs_body: u8[>..] = [];
    // [0] EXPLICIT v3 (2)
    let v3: u8[5] = [0xa0, 3, 2, 1, 2];
    tbs_body.append(v3[..]);
    // Serial number (random positive 8-byte integer)
    var ser: u8[8] = [0; 8];
    if !random_bytes(ser[..]) { return false; }
    ser[0] = (ser[0] & 0x7f) | 0x01;
    der_wrap(2, ser[..], tbs_body);
    // SignatureAlgorithm: ecdsa-with-SHA256 (1.2.840.10045.4.3.2)
    let sig_alg: u8[12] = [48, 10, 6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2];
    tbs_body.append(sig_alg[..]);
    // Issuer
    der_encode_name(issuer_cn, issuer_org, tbs_body);
    // Validity (UTCTime for 1950..2049, GeneralizedTime otherwise)
    var val_body: u8[>..] = [];
    var nb:       u8[>..] = [];
    if time::format_asn1_utc(not_before_unix, nb) {
        der_wrap(23, nb[..], val_body);
    } else if time::format_asn1_gen(not_before_unix, nb) {
        der_wrap(24, nb[..], val_body);
    } else { return false; }
    var na: u8[>..] = [];
    if time::format_asn1_utc(not_after_unix, na) {
        der_wrap(23, na[..], val_body);
    } else if time::format_asn1_gen(not_after_unix, na) {
        der_wrap(24, na[..], val_body);
    } else { return false; }
    der_wrap(48, val_body[..], tbs_body);
    // Subject
    der_encode_name(subject_cn, subject_org, tbs_body);
    // SubjectPublicKeyInfo (id-ecPublicKey + secp256r1)
    var spki: u8[>..] = [];
    let alg_ec: u8[21] = [48, 19, 6, 7, 0x2a, 0x86, 0x48, 0xce, 0x3d, 2, 1, 6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7];
    spki.append(alg_ec[..]);
    var pub_bits: u8[>..] = [];
    pub_bits.push(0);
    pub_bits.append(subject_pub65);
    der_wrap(3, pub_bits[..], spki);
    der_wrap(48, spki[..], tbs_body);
    // Optional [3] Extensions (BasicConstraints + SubjectAltName)
    var exts_seq: u8[>..] = [];
    if is_ca {
        if path_len >= 0 && path_len <= 127 {
            let bc_ext: u8[20] = [48, 18, 6, 3, 85, 29, 19, 1, 1, 0xff, 4, 8, 48, 6, 1, 1, 0xff, 2, 1, path_len as! u8];
            exts_seq.append(bc_ext[..]);
        } else {
            let bc_ext: u8[17] = [48, 15, 6, 3, 85, 29, 19, 1, 1, 0xff, 4, 5, 48, 3, 1, 1, 0xff];
            exts_seq.append(bc_ext[..]);
        }
    }
    var gn_body: u8[>..] = [];
    if san_dns.len > 0 { der_wrap(0x82, san_dns, gn_body); }
    if san_ipv4.len > 0 {
        var ip4: u8[4] = [0; 4];
        if !parse_ipv4_literal(san_ipv4, ip4[..]) { return false; }
        der_wrap(0x87, ip4[..], gn_body);
    }
    if gn_body.len > 0 {
        var gn_seq: u8[>..] = [];
        der_wrap(48, gn_body[..], gn_seq);
        var san_ext_body: u8[>..] = [];
        let oid_san: u8[5] = [6, 3, 85, 29, 17];
        san_ext_body.append(oid_san[..]);
        der_wrap(4, gn_seq[..], san_ext_body);
        der_wrap(48, san_ext_body[..], exts_seq);
    }
    if exts_seq.len > 0 {
        var exts_wrap: u8[>..] = [];
        der_wrap(48, exts_seq[..], exts_wrap);
        der_wrap(0xa3, exts_wrap[..], tbs_body);
    }

    var tbs_der: u8[>..] = [];
    der_wrap(48, tbs_body[..], tbs_der);

    var sig_der: u8[>..] = [];
    if !crypto::p256_sign_der(signer_sec1[7..39], signer_sec1[56..121], tbs_der[..], sig_der) {
        return false;
    }

    var cert_body: u8[>..] = [];
    cert_body.append(tbs_der[..]);
    cert_body.append(sig_alg[..]);
    var sig_bits: u8[>..] = [];
    sig_bits.push(0);
    sig_bits.append(sig_der[..]);
    der_wrap(3, sig_bits[..], cert_body);
    der_wrap(48, cert_body[..], der_out);
    return true;
}

// Creates a DER-encoded X.509v3 P-256 certificate signed by `signer_sec1` (121-byte SEC1 key).
fn x509_create_cert_p256(subject_cn: const u8[:], subject_org: const u8[:],
                         issuer_cn:     const u8[:], issuer_org: const u8[:],
                         subject_pub65: const u8[:], signer_sec1: const u8[:],
                         is_ca:         bool, not_before_unix: i64, not_after_unix: i64,
                         der_out: u8[>..]&) -> bool {
    return x509_create_cert_p256_san(subject_cn, subject_org, issuer_cn, issuer_org,
                                     subject_pub65, signer_sec1, is_ca, not_before_unix,
                                     not_after_unix, "", "", der_out);
}

fn x509_parse_full(der: const u8[:], info: X509Info&,
                   sig_out: u8[>..]&, pub_out: u8[>..]&, serial_hex: u8[>..]&,
                   cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    info = X509Info { .. };
    var doc = DerSpan { pos: 0, first: 0, end: der.len };
    var outer = DerSpan { .. };
    if !der_tlv(der, doc, 48, outer) || doc.pos != doc.end { return false; }
    let t0 = outer.pos;
    var tbs = DerSpan { .. };
    var sigalg = DerSpan { .. };
    var sigbit = DerSpan { .. };
    if !der_tlv(der, outer, 48, tbs) || !der_tlv(der, outer, 48, sigalg) || !der_tlv(der, outer, 3, sigbit) {
        return false;
    }
    // Reject trailing bytes inside Certificate SEQUENCE.
    if outer.pos != outer.end { return false; }
    if sigbit.end - sigbit.first < 9 || der[sigbit.first] != 0 { return false; }

    // Outer SignatureAlgorithm must be ecdsa-with-SHA256 (1.2.840.10045.4.3.2).
    let oid_ecdsa_sha256: u8[8] = [0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2];
    var outer_oid = DerSpan { .. };
    if !der_tlv(der, sigalg, 6, outer_oid) || sigalg.pos != sigalg.end ||
       der[outer_oid.first..outer_oid.end] != oid_ecdsa_sha256[..] {
        return false;
    }

    info.tbs_start = t0;
    info.tbs_end = tbs.end;
    sig_out.clear();
    sig_out.append(der[sigbit.first + 1..sigbit.end]);

    var ver_num: u8 = 0;
    var is_v3 = false;
    var part = DerSpan { .. };
    if tbs.pos < tbs.end && der[tbs.pos] == 160 {
        if !der_tlv(der, tbs, 160, part) { return false; }
        var ver = DerSpan { .. };
        if !der_tlv(der, part, 2, ver) || part.pos != part.end || ver.end - ver.first != 1 { return false; }
        let vv = der[ver.first];
        // DER forbids encoding DEFAULT v1 (0); only v2 (1) or v3 (2) may be explicitly encoded.
        if vv != 1 && vv != 2 { return false; }
        ver_num = vv;
        is_v3 = vv == 2;
    }
    var ser = DerSpan { .. };
    var tbs_sigalg = DerSpan { .. };
    var issuer = DerSpan { .. };
    var validity = DerSpan { .. };
    var subject = DerSpan { .. };
    var spki = DerSpan { .. };
    if !der_tlv(der, tbs, 2, ser) { return false; }
    if !der_tlv(der, tbs, 48, tbs_sigalg) { return false; }
    // Inner TBSCertificate.signature must match outer Certificate.signatureAlgorithm.
    if der[tbs_sigalg.first..tbs_sigalg.end] != der[sigalg.first..sigalg.end] { return false; }

    let iss_start = tbs.pos;
    if !der_tlv(der, tbs, 48, issuer) { return false; }
    info.issuer_start = iss_start;
    info.issuer_end = issuer.end;

    if !der_tlv(der, tbs, 48, validity) { return false; }
    if !der_parse_asn1_time(der, validity, info.not_before) ||
       !der_parse_asn1_time(der, validity, info.not_after) ||
       validity.pos != validity.end || info.not_before > info.not_after {
        return false;
    }

    let sub_start = tbs.pos;
    if !der_tlv(der, tbs, 48, subject) { return false; }
    info.subject_start = sub_start;
    info.subject_end = subject.end;

    if !der_tlv(der, tbs, 48, spki) { return false; }

    serial_hex.clear();
    hex::encode(serial_hex, der[ser.first..ser.end]);

    var spki_alg = DerSpan { .. };
    var spki_key = DerSpan { .. };
    if !der_tlv(der, spki, 48, spki_alg) || !der_tlv(der, spki, 3, spki_key) || spki.pos != spki.end {
        return false;
    }
    // Verify SPKI algorithm OIDs: id-ecPublicKey (1.2.840.10045.2.1) + secp256r1 (1.2.840.10045.3.1.7).
    let oid_ec_pub: u8[7] = [0x2a, 0x86, 0x48, 0xce, 0x3d, 2, 1];
    let oid_p256:   u8[8] = [0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7];
    var spki_o1 = DerSpan { .. };
    var spki_o2 = DerSpan { .. };
    if !der_tlv(der, spki_alg, 6, spki_o1) || !der_tlv(der, spki_alg, 6, spki_o2) ||
       spki_alg.pos != spki_alg.end ||
       der[spki_o1.first..spki_o1.end] != oid_ec_pub[..] ||
       der[spki_o2.first..spki_o2.end] != oid_p256[..] {
        return false;
    }
    if spki_key.end - spki_key.first != 66 || der[spki_key.first] != 0 || der[spki_key.first + 1] != 4 {
        return false;
    }
    pub_out.clear();
    pub_out.append(der[spki_key.first + 1..spki_key.end]);

    // Optional issuerUniqueID [1], subjectUniqueID [2] (v2/v3 only), extensions [3] (v3 only).
    if tbs.pos < tbs.end && der[tbs.pos] == 0x81 {
        if ver_num == 0 || !der_tlv(der, tbs, 0x81, part) { return false; }
    }
    if tbs.pos < tbs.end && der[tbs.pos] == 0x82 {
        if ver_num == 0 || !der_tlv(der, tbs, 0x82, part) { return false; }
    }
    if tbs.pos < tbs.end && der[tbs.pos] == 0xa3 {
        if !is_v3 { return false; }
        var ext_wrap = DerSpan { .. };
        var exts = DerSpan { .. };
        if !der_tlv(der, tbs, 0xa3, ext_wrap) || !der_tlv(der, ext_wrap, 48, exts) || ext_wrap.pos != ext_wrap.end {
            return false;
        }
        let oid_bc:  u8[3] = [85, 29, 19];
        let oid_san: u8[3] = [85, 29, 17];
        let oid_ku:  u8[3] = [85, 29, 15];
        let oid_eku: u8[3] = [85, 29, 37];
        let eku_srv: u8[8] = [43, 6, 1, 5, 5, 7, 3, 1];
        let eku_cli: u8[8] = [43, 6, 1, 5, 5, 7, 3, 2];
        let eku_any: u8[4] = [85, 29, 37, 0];
        var seen_bc = false;
        var seen_san = false;
        var seen_ku = false;
        var seen_eku = false;
        while exts.pos < exts.end {
            var ext = DerSpan { .. };
            var eoid = DerSpan { .. };
            var eval = DerSpan { .. };
            if !der_tlv(der, exts, 48, ext) || !der_tlv(der, ext, 6, eoid) { return false; }
            var is_crit = false;
            if ext.pos < ext.end && der[ext.pos] == 1 {
                var crit = DerSpan { .. };
                // DER forbids encoding DEFAULT FALSE; canonical TRUE is 0xff.
                if !der_tlv(der, ext, 1, crit) || crit.end - crit.first != 1 || der[crit.first] != 0xff {
                    return false;
                }
                is_crit = true;
            }
            if !der_tlv(der, ext, 4, eval) || ext.pos != ext.end { return false; }
            if der[eoid.first..eoid.end] == oid_bc[..] {
                if seen_bc { return false; }
                seen_bc = true;
                var bc = DerSpan { .. };
                if !der_tlv(der, eval, 48, bc) || eval.pos != eval.end { return false; }
                if bc.pos < bc.end && der[bc.pos] == 1 {
                    var ca_b = DerSpan { .. };
                    if !der_tlv(der, bc, 1, ca_b) || ca_b.end - ca_b.first != 1 || der[ca_b.first] != 0xff {
                        return false;
                    }
                    info.is_ca = true;
                }
                if bc.pos < bc.end && der[bc.pos] == 2 {
                    if !info.is_ca { return false; }
                    var pl = DerSpan { .. };
                    if !der_tlv(der, bc, 2, pl) || pl.end - pl.first < 1 || pl.end - pl.first > 4 ||
                       der[pl.first] >= 128 ||
                       (pl.end - pl.first > 1 && der[pl.first] == 0 && der[pl.first + 1] < 128) {
                        return false;
                    }
                    var pv: i64 = 0;
                    for pi in pl.first..pl.end { pv = (pv << 8) | der[pi]; }
                    info.has_path_len = true;
                    info.path_len = pv;
                }
                if bc.pos != bc.end { return false; }
            } else if der[eoid.first..eoid.end] == oid_san[..] {
                if seen_san { return false; }
                seen_san = true;
                var san_seq = DerSpan { .. };
                if !der_tlv(der, eval, 48, san_seq) || eval.pos != eval.end { return false; }
                info.has_san = true;
                info.san_start = san_seq.first;
                info.san_end = san_seq.end;
            } else if der[eoid.first..eoid.end] == oid_ku[..] {
                if seen_ku { return false; }
                seen_ku = true;
                var ku_bs = DerSpan { .. };
                if !der_tlv(der, eval, 3, ku_bs) || eval.pos != eval.end ||
                   ku_bs.end - ku_bs.first < 2 || der[ku_bs.first] > 7 {
                    return false;
                }
                let ku_unused = der[ku_bs.first];
                if ku_unused > 0 && (der[ku_bs.end - 1] & (((1 as u8) << ku_unused) - 1)) != 0 {
                    return false;
                }
                info.has_ku = true;
                info.ku_bits = der[ku_bs.first + 1];
            } else if der[eoid.first..eoid.end] == oid_eku[..] {
                if seen_eku { return false; }
                seen_eku = true;
                var eku_seq = DerSpan { .. };
                if !der_tlv(der, eval, 48, eku_seq) || eval.pos != eval.end { return false; }
                info.has_eku = true;
                while eku_seq.pos < eku_seq.end {
                    var kp = DerSpan { .. };
                    if !der_tlv(der, eku_seq, 6, kp) { return false; }
                    let oid_s = der[kp.first..kp.end];
                    if oid_s == eku_srv[..] || oid_s == eku_any[..] { info.eku_server = true; }
                    if oid_s == eku_cli[..] || oid_s == eku_any[..] { info.eku_client = true; }
                }
            } else if is_crit {
                // RFC 5280 §4.2: fail closed on unrecognized critical extensions.
                return false;
            }
        }
    }
    if tbs.pos != tbs.end { return false; }

    cn_out.clear();
    org_out.clear();
    let oid_cn: u8[3] = [85, 4, 3];
    let oid_o:  u8[3] = [85, 4, 10];
    while subject.pos < subject.end {
        var rdn = DerSpan { .. };
        if !der_tlv(der, subject, 49, rdn) { return false; }
        while rdn.pos < rdn.end {
            var atv = DerSpan { .. };
            if !der_tlv(der, rdn, 48, atv) { return false; }
            var oid = DerSpan { .. };
            if !der_tlv(der, atv, 6, oid) { return false; }
            if atv.pos + 2 > atv.end { return false; }
            let vtag = der[atv.pos];
            var val = DerSpan { .. };
            if !der_tlv(der, atv, vtag, val) || atv.pos != atv.end { return false; }
            if der[oid.first..oid.end] == oid_cn[..] && cn_out.len == 0 {
                if vtag != 12 && vtag != 19 && vtag != 22 { return false; }
                for ci in val.first..val.end { if der[ci] == 0 { return false; } }
                cn_out.append(der[val.first..val.end]);
            } else if der[oid.first..oid.end] == oid_o[..] && org_out.len == 0 {
                if vtag != 12 && vtag != 19 && vtag != 22 { return false; }
                for ci in val.first..val.end { if der[ci] == 0 { return false; } }
                org_out.append(der[val.first..val.end]);
            }
        }
    }
    return true;
}

fn x509_parse_p256(der: const u8[:], tbs_start: i64&, tbs_end: i64&,
                   sig_out: u8[>..]&, pub_out: u8[>..]&, serial_hex: u8[>..]&,
                   cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    var info = X509Info { .. };
    if !x509_parse_full(der, info, sig_out, pub_out, serial_hex, cn_out, org_out) { return false; }
    tbs_start = info.tbs_start;
    tbs_end = info.tbs_end;
    return true;
}

// Match target host against certificate SAN (RFC 6125; DNS + IPv4 + IPv6) or Subject CN if no SAN present.
fn x509_match_host(der: const u8[:], info: const X509Info&, cn: const u8[:], host: const u8[:]) -> bool {
    if host.len == 0 { return false; }
    var host_ip4: u8[4]  = [0; 4];
    var host_ip6: u8[16] = [0; 16];
    let is_ip4 = parse_ipv4_literal(host, host_ip4[..]);
    let is_ip6 = !is_ip4 && parse_ipv6_literal(host, host_ip6[..]);
    let is_ip = is_ip4 || is_ip6;
    if info.has_san {
        var sp = DerSpan { pos: info.san_start, first: info.san_start, end: info.san_end };
        while sp.pos < sp.end {
            let tag = der[sp.pos];
            var gn = DerSpan { .. };
            if !der_tlv(der, sp, tag, gn) { return false; }
            if tag == 0x82 && !is_ip {
                if dns_match_rfc6125(der[gn.first..gn.end], host) { return true; }
            } else if tag == 0x87 && is_ip4 {
                if gn.end - gn.first == 4 && der[gn.first..gn.end] == host_ip4[..] { return true; }
            } else if tag == 0x87 && is_ip6 {
                if gn.end - gn.first == 16 && der[gn.first..gn.end] == host_ip6[..] { return true; }
            }
        }
        // RFC 6125 §6.4.4: when SAN is present, never fall back to CN.
        return false;
    }
    if is_ip { return cn == host; }
    return dns_match_rfc6125(cn, host);
}

fn x509_verify_signed_by_ca_at(leaf_der: const u8[:], ca_der: const u8[:], now_unix: i64,
                               leaf_pub_out: u8[>..]&, cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    var ca_info = X509Info { .. };
    var ca_sig: u8[>..] = []; var ca_pub: u8[>..] = []; var ca_ser: u8[>..] = [];
    var ca_cn:  u8[>..] = []; var ca_org: u8[>..] = [];
    if !x509_parse_full(ca_der, ca_info, ca_sig, ca_pub, ca_ser, ca_cn, ca_org) { return false; }
    if !ca_info.is_ca || (ca_info.has_ku && (ca_info.ku_bits & 0x04) == 0) { return false; }
    if now_unix < ca_info.not_before || now_unix > ca_info.not_after { return false; }

    var lf_info = X509Info { .. };
    var lf_sig: u8[>..] = []; var lf_ser: u8[>..] = [];
    if !x509_parse_full(leaf_der, lf_info, lf_sig, leaf_pub_out, lf_ser, cn_out, org_out) ||
       now_unix < lf_info.not_before || now_unix > lf_info.not_after ||
       leaf_der[lf_info.issuer_start..lf_info.issuer_end] != ca_der[ca_info.subject_start..ca_info.subject_end] ||
       !crypto::p256_verify_der(ca_pub[..], leaf_der[lf_info.tbs_start..lf_info.tbs_end], lf_sig[..]) {
        leaf_pub_out.clear(); cn_out.clear(); org_out.clear();
        return false;
    }
    return true;
}

fn x509_verify_signed_by_ca(leaf_der: const u8[:], ca_der: const u8[:],
                            leaf_pub_out: u8[>..]&, cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    return x509_verify_signed_by_ca_at(leaf_der, ca_der, time::now_unix(), leaf_pub_out, cn_out, org_out);
}

// Verify a TLS Certificate message's certificate_list (up to depth 8) against trust anchor `ca_der`.
// Enforces BasicConstraints cA, pathLenConstraint, Validity timestamps, Issuer==Subject, and P-256 signatures.
// If `host.len > 0`, also verifies RFC 6125 SAN/CN hostname match on the leaf certificate.
fn x509_verify_tls_cert_list(cert_list: const u8[:], ca_der: const u8[:], host: const u8[:],
                             now_unix: i64, leaf_pub_out: u8[>..]&, cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    if cert_list.len == 0 || ca_der.len == 0 { return false; }
    var starts: i64[8] = [0; 8];
    var ends:   i64[8] = [0; 8];
    var count:  i64    = 0;
    var off:    i64    = 0;
    while off < cert_list.len {
        if count >= 8 || off + 3 > cert_list.len { return false; }
        let clen = big(cert_list, off, 3);
        off += 3;
        if clen < 64 || off + clen + 2 > cert_list.len { return false; }
        starts[count] = off;
        ends[count] = off + clen;
        off += clen;
        let ext_len = big(cert_list, off, 2);
        off += 2;
        if ext_len < 0 || off + ext_len > cert_list.len { return false; }
        off += ext_len;
        count += 1;
    }
    if count == 0 || off != cert_list.len { return false; }

    // Parse one or more concatenated DER trust anchors in `ca_der` (supports full OS root stores up to 512 roots).
    var ca_starts: i64[>..] = [];
    var ca_ends:   i64[>..] = [];
    var ca_sp = DerSpan { pos: 0, first: 0, end: ca_der.len };
    while ca_sp.pos < ca_sp.end {
        if ca_starts.len >= 512 { return false; }
        let cstart = ca_sp.pos;
        var cseq = DerSpan { .. };
        if !der_tlv(ca_der, ca_sp, 48, cseq) { return false; }
        ca_starts.push(cstart);
        ca_ends.push(ca_sp.pos);
    }
    let ca_count = ca_starts.len;
    if ca_count == 0 { return false; }

    // Parse leaf certificate first.
    let leaf_der = cert_list[starts[0]..ends[0]];
    var cur_info = X509Info { .. };
    var cur_sig: u8[>..] = []; var cur_ser: u8[>..] = [];
    if !x509_parse_full(leaf_der, cur_info, cur_sig, leaf_pub_out, cur_ser, cn_out, org_out) ||
       now_unix < cur_info.not_before || now_unix > cur_info.not_after ||
       (cur_info.has_ku && (cur_info.ku_bits & 0x80) == 0) ||
       (cur_info.has_eku && (if host.len > 0 { !cur_info.eku_server } else { !cur_info.eku_client })) ||
       (host.len > 0 && !x509_match_host(leaf_der, cur_info, cn_out[..], host)) {
        leaf_pub_out.clear(); cn_out.clear(); org_out.clear();
        return false;
    }

    // Walk intermediates [1..count-1] until signed by any valid trust anchor in `ca_der`.
    var cur_idx:     i64 = 0;
    var depth_below: i64 = 0;
    loop {
        let cur_der = cert_list[starts[cur_idx]..ends[cur_idx]];
        for ci in ca_count {
            let anc_der = ca_der[ca_starts[ci]..ca_ends[ci]];
            var ca_info = X509Info { .. };
            var ca_sig: u8[>..] = []; var ca_pub: u8[>..] = []; var ca_ser: u8[>..] = [];
            var ca_cn:  u8[>..] = []; var ca_org: u8[>..] = [];
            if !x509_parse_full(anc_der, ca_info, ca_sig, ca_pub, ca_ser, ca_cn, ca_org) { continue; }
            if !ca_info.is_ca || (ca_info.has_ku && (ca_info.ku_bits & 0x04) == 0) ||
               now_unix < ca_info.not_before || now_unix > ca_info.not_after { continue; }
            if cur_der[cur_info.issuer_start..cur_info.issuer_end] == anc_der[ca_info.subject_start..ca_info.subject_end] &&
               (!ca_info.has_path_len || depth_below <= ca_info.path_len) &&
               crypto::p256_verify_der(ca_pub[..], cur_der[cur_info.tbs_start..cur_info.tbs_end], cur_sig[..]) {
                return true;
            }
        }
        // Otherwise must chain to next intermediate certificate in `cert_list`.
        if cur_idx + 1 >= count { leaf_pub_out.clear(); cn_out.clear(); org_out.clear(); return false; }
        let next_der = cert_list[starts[cur_idx + 1]..ends[cur_idx + 1]];
        var next_info = X509Info { .. };
        var next_sig: u8[>..] = []; var next_pub: u8[>..] = []; var next_ser: u8[>..] = [];
        var next_cn:  u8[>..] = []; var next_org: u8[>..] = [];
        if !x509_parse_full(next_der, next_info, next_sig, next_pub, next_ser, next_cn, next_org) ||
           !next_info.is_ca || (next_info.has_ku && (next_info.ku_bits & 0x04) == 0) ||
           now_unix < next_info.not_before || now_unix > next_info.not_after ||
           (next_info.has_eku && (if host.len > 0 { !next_info.eku_server } else { !next_info.eku_client })) ||
           (next_info.has_path_len && depth_below > next_info.path_len) ||
           cur_der[cur_info.issuer_start..cur_info.issuer_end] != next_der[next_info.subject_start..next_info.subject_end] ||
           !crypto::p256_verify_der(next_pub[..], cur_der[cur_info.tbs_start..cur_info.tbs_end], cur_sig[..]) {
            leaf_pub_out.clear(); cn_out.clear(); org_out.clear();
            return false;
        }
        cur_info = next_info;
        cur_sig.clear(); cur_sig.append(next_sig[..]);
        cur_idx += 1;
        depth_below += 1;
    }
}

// ============================================================================
// Record Transport (Sync & Async)
// ============================================================================

fn receive_record_sync(fd: i64, wire: u8[>..]&) -> bool {
    wire.clear();
    while wire.len < 5 {
        if net::read(fd, wire, 5 - wire.len) <= 0 { return false; }
    }
    let end = 5 + big(wire, 3, 2);
    if end <= 5 || end > 16645 || wire[1] != 3 { return false; }
    while wire.len < end {
        if net::read(fd, wire, end - wire.len) <= 0 { return false; }
    }
    return true;
}

fn rem_timeout_ms(timeout_ms: i32, deadline: i64) -> i32 {
    if timeout_ms <= 0 { return timeout_ms; }
    let rem = (deadline - clock_ns() + 999999) / 1000000;
    if rem <= 0 { return 0; }
    return if rem > 2147483647 { 2147483647 } else { rem as! i32 };
}

async fn receive_record_async(fd: i64, wire: u8[>..]&, timeout_ms: i32) -> bool {
    let deadline: i64 = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    wire.clear();
    while wire.len < 5 {
        let wait_ms = rem_timeout_ms(timeout_ms, deadline);
        if timeout_ms > 0 && wait_ms <= 0 { return false; }
        let n = await net::read_async(fd, wire, 5 - wire.len, wait_ms);
        if n <= 0 { return false; }
    }
    let end = 5 + big(wire, 3, 2);
    if end <= 5 || end > 16645 || wire[1] != 3 { return false; }
    while wire.len < end {
        let wait_ms = rem_timeout_ms(timeout_ms, deadline);
        if timeout_ms > 0 && wait_ms <= 0 { return false; }
        let n = await net::read_async(fd, wire, end - wire.len, wait_ms);
        if n <= 0 { return false; }
    }
    return true;
}

fn send(fd: i64, ch: Channel&, data: const u8[:]) -> bool {
    var off:    i64     = 0;
    var packet: u8[>..] = [];
    while off < data.len {
        packet.clear();
        let chunk = if data.len - off > 16384 { 16384 } else { data.len - off };
        if !protect_record(ch.tx, 23, data[off..off + chunk], packet) || !net::write_all(fd, packet[..]) {
            reset(ch);
            return false;
        }
        off += chunk;
    }
    return true;
}

fn key_update(fd: i64, ch: Channel&, request_peer_update: bool = false) -> bool {
    if !ch.tx.live { return false; }
    var ku:   u8[5]   = [24, 0, 0, 1, if request_peer_update { 1 } else { 0 }];
    var wire: u8[>..] = [];
    if !protect_record(ch.tx, 22, ku[..], wire) || !net::write_all(fd, wire[..]) {
        reset(ch);
        return false;
    }
    update_session_key(ch.tx);
    return true;
}

async fn key_update_async(fd: i64, ch: Channel&, request_peer_update: bool = false, timeout_ms: i32 = 10000) -> bool {
    if !ch.tx.live { return false; }
    var ku:   u8[5]   = [24, 0, 0, 1, if request_peer_update { 1 } else { 0 }];
    var wire: u8[>..] = [];
    if !protect_record(ch.tx, 22, ku[..], wire) || !(await net::write_all_async(fd, wire[..], timeout_ms)) {
        reset(ch);
        return false;
    }
    update_session_key(ch.tx);
    return true;
}

// Parse post-handshake TLS 1.3 handshake record (RFC 8446 §4.6).
// Returns: 0 = invalid, 1 = ok (no reply needed), 2 = ok (send KeyUpdate(0) and rotate tx).
fn handle_post_handshake(msg_bytes: const u8[:], ch: Channel&) -> i32 {
    if msg_bytes.len == 0 { return 0; }
    var pos: i64 = 0;
    var need_reply = false;
    while pos < msg_bytes.len {
        if pos + 4 > msg_bytes.len { return 0; }
        let mtype = msg_bytes[pos];
        let mlen = big(msg_bytes, pos + 1, 3);
        if mlen < 0 || pos + 4 + mlen > msg_bytes.len { return 0; }
        if mtype == 4 {
            // NewSessionTicket: safely ignored (RFC 8446 §4.6.1).
        } else if mtype == 24 {
            // KeyUpdate (RFC 8446 §4.6.3): must be the final message in its record (key boundary).
            if mlen != 1 || pos + 5 != msg_bytes.len { return 0; }
            let req = msg_bytes[pos + 4];
            if req > 1 { return 0; }
            update_session_key(ch.rx);
            if req == 1 { need_reply = true; }
        } else {
            return 0;
        }
        pos += 4 + mlen;
    }
    return if need_reply { 2 } else { 1 };
}

fn receive(fd: i64, ch: Channel&, out: u8[>..]&) -> bool {
    var packet: u8[>..] = [];
    for _ in 32 {
        if !ch.rx.live { return false; }
        if !receive_record_sync(fd, packet) { reset(ch); return false; }
        // RFC 8446 §5: unencrypted ChangeCipherSpec is forbidden after handshake completes.
        if packet[0] == 21 { reset(ch); return false; }
        if packet[0] != 23 || packet.len < 22 || big(packet, 3, 2) != packet.len - 5 {
            send_fatal_alert_sync(fd, ch.tx, ALERT_UNEXPECTED_MESSAGE);
            reset(ch);
            return false;
        }
        if ch.rx.seq >= cipher_seq_limit(ch.rx.cipher) {
            send_fatal_alert_sync(fd, ch.tx, ALERT_UNEXPECTED_MESSAGE);
            reset(ch);
            return false;
        }
        var nonce = ch.rx.iv;
        for j in 8 { nonce[11 - j] ^= ((ch.rx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
        let out_start = out.len;
        let dec_ok = aead_open(ch.rx, nonce[..], packet[..5], packet[5..], out);
        secure_zero(nonce[..]);
        if !dec_ok {
            secure_zero(out[out_start..]);
            out.resize(out_start);
            send_fatal_alert_sync(fd, ch.tx, ALERT_BAD_RECORD_MAC);
            reset(ch);
            return false;
        }
        var n = out.len - out_start;
        while n > 0 && out[out_start + n - 1] == 0 { n -= 1; }
        if n == 0 || n > 16385 {
            secure_zero(out[out_start..]);
            out.resize(out_start);
            send_fatal_alert_sync(fd, ch.tx, ALERT_UNEXPECTED_MESSAGE);
            reset(ch);
            return false;
        }
        let kind = out[out_start + n - 1];
        ch.rx.seq += 1;
        if kind == 23 {
            out.resize(out_start + n - 1);
            return true;
        }
        if kind == 22 {
            let act = handle_post_handshake(out[out_start..out_start + n - 1], ch);
            secure_zero(out[out_start..]);
            out.resize(out_start);
            if act == 0 {
                send_fatal_alert_sync(fd, ch.tx, ALERT_UNEXPECTED_MESSAGE);
                reset(ch);
                return false;
            }
            if act == 2 && !key_update(fd, ch, false) { return false; }
            continue;
        }
        let is_eof = kind == 21 && n == 3 && out[out_start] == 1 && out[out_start + 1] == 0;
        secure_zero(out[out_start..]);
        out.resize(out_start);
        if is_eof {
            close_session(ch.rx);
            ch.eof = true;
            return false;
        }
        if kind != 21 { send_fatal_alert_sync(fd, ch.tx, ALERT_UNEXPECTED_MESSAGE); }
        reset(ch);
        return false;
    }
    reset(ch);
    return false;
}

fn shutdown(fd: i64, ch: Channel&) -> bool {
    var packet: u8[>..] = [];
    let alert: u8[2] = [1, 0];
    let ok = protect_record(ch.tx, 21, alert[..], packet) && net::write_all(fd, packet[..]);
    reset(ch);
    return ok;
}

async fn send_async(fd: i64, ch: Channel&, data: const u8[:], timeout_ms: i32 = 10000) -> bool {
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    var off:    i64     = 0;
    var packet: u8[>..] = [];
    while off < data.len {
        packet.clear();
        let chunk = if data.len - off > 16384 { 16384 } else { data.len - off };
        let wait_ms = rem_timeout_ms(timeout_ms, deadline);
        if (timeout_ms > 0 && wait_ms <= 0) ||
           !protect_record(ch.tx, 23, data[off..off + chunk], packet) ||
           !(await net::write_all_async(fd, packet[..], wait_ms)) {
            reset(ch);
            return false;
        }
        off += chunk;
    }
    return true;
}

async fn fail_rx_async(fd: i64, ch: Channel&, alert: u8) -> bool {
    await send_fatal_alert_async(fd, ch.tx, alert, 1000);
    reset(ch);
    return false;
}

async fn receive_async(fd: i64, ch: Channel&, out: u8[>..]&, timeout_ms: i32 = 10000) -> bool {
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    var packet: u8[>..] = [];
    for _ in 32 {
        if !ch.rx.live { return false; }
        let wait_ms = rem_timeout_ms(timeout_ms, deadline);
        if (timeout_ms > 0 && wait_ms <= 0) || !(await receive_record_async(fd, packet, wait_ms)) {
            reset(ch);
            return false;
        }
        if packet[0] == 21 { reset(ch); return false; }
        if packet[0] != 23 || packet.len < 22 || big(packet, 3, 2) != packet.len - 5 ||
           ch.rx.seq >= cipher_seq_limit(ch.rx.cipher) {
            return await fail_rx_async(fd, ch, ALERT_UNEXPECTED_MESSAGE);
        }
        var nonce = ch.rx.iv;
        for j in 8 { nonce[11 - j] ^= ((ch.rx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
        let out_start = out.len;
        let dec_ok = aead_open(ch.rx, nonce[..], packet[..5], packet[5..], out);
        secure_zero(nonce[..]);
        if !dec_ok {
            secure_zero(out[out_start..]);
            out.resize(out_start);
            return await fail_rx_async(fd, ch, ALERT_BAD_RECORD_MAC);
        }
        var n = out.len - out_start;
        while n > 0 && out[out_start + n - 1] == 0 { n -= 1; }
        if n == 0 || n > 16385 {
            secure_zero(out[out_start..]);
            out.resize(out_start);
            return await fail_rx_async(fd, ch, ALERT_UNEXPECTED_MESSAGE);
        }
        let kind = out[out_start + n - 1];
        ch.rx.seq += 1;
        if kind == 23 {
            out.resize(out_start + n - 1);
            return true;
        }
        if kind == 22 {
            let act = handle_post_handshake(out[out_start..out_start + n - 1], ch);
            secure_zero(out[out_start..]);
            out.resize(out_start);
            if act == 0 { return await fail_rx_async(fd, ch, ALERT_UNEXPECTED_MESSAGE); }
            let ku_ms = rem_timeout_ms(timeout_ms, deadline);
            if act == 2 && ((timeout_ms > 0 && ku_ms <= 0) || !(await key_update_async(fd, ch, false, ku_ms))) {
                return false;
            }
            continue;
        }
        let is_eof = kind == 21 && n == 3 && out[out_start] == 1 && out[out_start + 1] == 0;
        secure_zero(out[out_start..]);
        out.resize(out_start);
        if is_eof {
            close_session(ch.rx);
            ch.eof = true;
            return false;
        }
        if kind != 21 { return await fail_rx_async(fd, ch, ALERT_UNEXPECTED_MESSAGE); }
        reset(ch);
        return false;
    }
    reset(ch);
    return false;
}

async fn shutdown_async(fd: i64, ch: Channel&, timeout_ms: i32 = 2000) {
    if !ch.tx.live { return; }
    var packet: u8[>..] = [];
    let alert: u8[2] = [1, 0];
    if protect_record(ch.tx, 21, alert[..], packet) {
        let _ = await net::write_all_async(fd, packet[..], timeout_ms);
    }
    reset(ch);
}

async fn abort_hs_async(fd: i64, hs_tx: Session&, hs_rx: Session&, alert: u8,
                        s1: u8[:], s2: u8[:], s3: u8[:]) -> bool {
    if alert != 0 { await send_fatal_alert_async(fd, hs_tx, alert, 1000); }
    close_session(hs_tx);
    close_session(hs_rx);
    if s1.len > 0 { secure_zero(s1); }
    if s2.len > 0 { secure_zero(s2); }
    if s3.len > 0 { secure_zero(s3); }
    return false;
}

// ============================================================================
// RFC 8446 TLS 1.3 Handshake (Dual Cipher Suites 0x1301 + 0x1303 & mTLS)
// ============================================================================

fn parse_client_hello_ex(ch: const u8[:], sid_out: u8[>..]&, peer_key_out: u8[>..]&,
                         group_out: u16&, selected_cipher: u16&, want_http11: bool&,
                         want_ocsp: bool&) -> bool {
    peer_key_out.clear();
    group_out = 0;
    want_ocsp = false;
    if ch.len < 42 || ch[0] != 1 || ch[4] != 3 || ch[5] != 3 { return false; }
    if 4 + big(ch, 1, 3) != ch.len { return false; }
    var off: i64 = 38;
    let sid_len = ch[off] as i64;
    off += 1;
    if sid_len > 32 || off + sid_len + 2 > ch.len { return false; }
    sid_out.clear();
    sid_out.append(ch[off..off + sid_len]);
    off += sid_len;

    let cs_len = big(ch, off, 2);
    off += 2;
    if cs_len < 2 || cs_len % 2 != 0 || off + cs_len + 1 > ch.len { return false; }
    selected_cipher = 0;
    var ci: i64 = 0;
    while ci < cs_len {
        let cs = big(ch, off + ci, 2);
        if cs == CIPHER_CHACHA20_POLY1305_SHA256 || cs == CIPHER_AES_128_GCM_SHA256 {
            selected_cipher = cs as! u16;
            break;
        }
        ci += 2;
    }
    if selected_cipher == 0 { return false; }
    off += cs_len;

    let comp_len = ch[off] as i64;
    if comp_len != 1 || off + 2 > ch.len || ch[off + 1] != 0 { return false; }
    off += 2;
    if off + 2 > ch.len { return false; }
    let ext_len = big(ch, off, 2);
    off += 2;
    let ext_end = off + ext_len;
    if ext_end != ch.len { return false; }

    var has_tls13 = false;
    var has_x25519 = false;
    var has_p256 = false;
    var sup_x25519 = false;
    var sup_p256 = false;
    var x25519_key: u8[32] = [0; 32];
    var p256_key:   u8[65] = [0; 65];
    var seen_sv = false;
    var seen_ks = false;
    var seen_alpn = false;
    want_http11 = false;
    while off < ext_end {
        if off + 4 > ext_end { return false; }
        let etype = big(ch, off, 2);
        let elen = big(ch, off + 2, 2);
        off += 4;
        if off + elen > ext_end { return false; }
        if etype == 0x002b {
            if seen_sv || elen < 3 { return false; }
            seen_sv = true;
            let vlen = ch[off] as i64;
            if vlen < 2 || vlen % 2 != 0 || 1 + vlen != elen { return false; }
            var vi: i64 = 0;
            while vi + 2 <= vlen {
                if big(ch, off + 1 + vi, 2) == 0x0304 { has_tls13 = true; break; }
                vi += 2;
            }
        } else if etype == 0x0033 {
            if seen_ks || elen < 2 { return false; }
            seen_ks = true;
            let ks_len = big(ch, off, 2);
            if 2 + ks_len != elen { return false; }
            var ko = off + 2;
            let ks_end = off + elen;
            while ko < ks_end {
                if ko + 4 > ks_end { return false; }
                let grp = big(ch, ko, 2);
                let klen = big(ch, ko + 2, 2);
                ko += 4;
                if ko + klen > ks_end { return false; }
                if grp == 0x001d {
                    if has_x25519 || klen != 32 { return false; }
                    for i in 32 { x25519_key[i] = ch[ko + i]; }
                    has_x25519 = true;
                } else if grp == 0x0017 {
                    if has_p256 || klen != 65 { return false; }
                    for i in 65 { p256_key[i] = ch[ko + i]; }
                    has_p256 = true;
                }
                ko += klen;
            }
        } else if etype == 0x0010 {
            if seen_alpn || elen < 2 { return false; }
            seen_alpn = true;
            let alen = big(ch, off, 2);
            if 2 + alen != elen { return false; }
            var ao = off + 2;
            let aend = off + elen;
            while ao < aend {
                let plen = ch[ao] as i64;
                ao += 1;
                if plen <= 0 || ao + plen > aend { return false; }
                if ch[ao..ao + plen] == "http/1.1" { want_http11 = true; }
                ao += plen;
            }
        } else if etype == 0x000a && elen >= 2 && 2 + big(ch, off, 2) == elen {
            var gi: i64 = 2;
            while gi + 2 <= elen {
                let sg = big(ch, off + gi, 2);
                if sg == 0x001d { sup_x25519 = true; }
                if sg == 0x0017 { sup_p256 = true; }
                gi += 2;
            }
        } else if etype == 0x0005 {
            if elen >= 1 && ch[off] == 1 { want_ocsp = true; }
        }
        off += elen;
    }
    if !has_tls13 { return false; }
    if has_x25519 {
        group_out = 0x001d;
        peer_key_out.append(x25519_key[..]);
        return true;
    }
    if has_p256 {
        group_out = 0x0017;
        peer_key_out.append(p256_key[..]);
        return true;
    }
    if sup_x25519 { group_out = 0x001d; return true; }
    if sup_p256 { group_out = 0x0017; return true; }
    return false;
}

fn parse_client_hello(ch: const u8[:], sid_out: u8[>..]&, peer_x25519: u8[:],
                      selected_cipher: u16&, want_http11: bool&) -> bool {
    if peer_x25519.len != 32 { return false; }
    var pk:  u8[>..] = [];
    var grp: u16     = 0;
    var ocsp = false;
    if !parse_client_hello_ex(ch, sid_out, pk, grp, selected_cipher, want_http11, ocsp) || grp != 0x001d || pk.len != 32 {
        return false;
    }
    for i in 32 { peer_x25519[i] = pk[i]; }
    return true;
}

fn tls_ocsp_status_ext_len(resp_len: i64) -> i64
    requires 1 <= resp_len && resp_len <= 65527
    ensures exact: result == 8 + resp_len && result <= 65535
{
    return 8 + resp_len;
}

// Encode one or more concatenated DER certificates as a TLS 1.3 Certificate message,
// optionally attaching a RFC 8446 §4.4.2.1 stapled OCSP `status_request` (0x0005)
// extension to the leaf certificate entry.
fn append_certificate_msg_ocsp(dst: u8[>..]&, ctx: const u8[:], certs_der: const u8[:],
                               stapled_ocsp: const u8[:]) -> bool {
    if stapled_ocsp.len > 65527 { return false; }
    var entries: u8[>..] = [];
    var sp = DerSpan { pos: 0, first: 0, end: certs_der.len };
    var idx: i64 = 0;
    while sp.pos < sp.end {
        let start = sp.pos;
        var seq = DerSpan { .. };
        if !der_tlv(certs_der, sp, 48, seq) { return false; }
        let clen = sp.pos - start;
        put24(entries, clen);
        entries.append(certs_der[start..sp.pos]);
        if idx == 0 && stapled_ocsp.len > 0 {
            put16(entries, tls_ocsp_status_ext_len(stapled_ocsp.len));
            put16(entries, 0x0005);
            put16(entries, 4 + stapled_ocsp.len);
            entries.push(1); // CertificateStatusType.ocsp
            put24(entries, stapled_ocsp.len);
            entries.append(stapled_ocsp);
        } else {
            put16(entries, 0);
        }
        idx += 1;
    }
    if entries.len == 0 { return false; }
    dst.push(11);
    put24(dst, 1 + ctx.len + 3 + entries.len);
    dst.push(ctx.len as! u8);
    dst.append(ctx);
    put24(dst, entries.len);
    dst.append(entries[..]);
    return true;
}

// Encode one or more concatenated DER certificates as a TLS 1.3 Certificate message.
fn append_certificate_msg(dst: u8[>..]&, ctx: const u8[:], certs_der: const u8[:]) -> bool {
    return append_certificate_msg_ocsp(dst, ctx, certs_der, "");
}

// Extract a stapled OCSP response (extension 0x0005, status_type=1) from the leaf
// entry of a TLS 1.3 `Certificate.certificate_list` payload.
fn extract_stapled_ocsp(cert_list: const u8[:], ocsp_out: u8[>..]&) -> bool {
    ocsp_out.clear();
    if cert_list.len < 5 { return false; }
    let leaf_len = big(cert_list, 0, 3);
    if leaf_len <= 0 || 3 + leaf_len + 2 > cert_list.len { return false; }
    let ext_len = big(cert_list, 3 + leaf_len, 2);
    var off = 3 + leaf_len + 2;
    let end = off + ext_len;
    if end > cert_list.len { return false; }
    while off + 4 <= end {
        let etype = big(cert_list, off, 2);
        let elen = big(cert_list, off + 2, 2);
        off += 4;
        if off + elen > end { return false; }
        if etype == 0x0005 && elen >= 5 && cert_list[off] == 1 {
            let rlen = big(cert_list, off + 1, 3);
            if rlen > 0 && 4 + rlen == elen {
                ocsp_out.append(cert_list[off + 4..off + 4 + rlen]);
                return true;
            }
        }
        off += elen;
    }
    return false;
}

fn validate_encrypted_extensions(msg: const u8[:]) -> bool {
    if msg.len < 6 { return false; }
    let ext_len = big(msg, 4, 2);
    if 6 + ext_len != msg.len { return false; }
    var off: i64 = 6;
    while off < msg.len {
        if off + 4 > msg.len { return false; }
        let elen = big(msg, off + 2, 2);
        off += 4;
        if off + elen > msg.len { return false; }
        off += elen;
    }
    return true;
}

async fn receive_client_hello_async(fd: i64, ch_msg: u8[>..]&, timeout_ms: i32,
                                    hs_deadline: i64, allow_ccs: bool) -> bool {
    ch_msg.clear();
    var rec: u8[>..] = [];
    let w0 = rem_timeout_ms(timeout_ms, hs_deadline);
    if (timeout_ms > 0 && w0 <= 0) || !(await receive_record_async(fd, rec, w0)) { return false; }
    if allow_ccs && rec[0] == 20 {
        let w1 = rem_timeout_ms(timeout_ms, hs_deadline);
        if rec.len != 6 || rec[5] != 1 || (timeout_ms > 0 && w1 <= 0) || !(await receive_record_async(fd, rec, w1)) { return false; }
    }
    if rec[0] != 22 { return false; }
    ch_msg.append(rec[5..]);
    if ch_msg.len < 4 || ch_msg[0] != 1 { return false; }
    let ch_total = 4 + big(ch_msg, 1, 3);
    // Cap ClientHello at 64 KiB & 16 records to prevent unauthenticated memory exhaustion DoS.
    if ch_total < 42 || ch_total > 65536 {
        var no_tx = Session { .. };
        await send_fatal_alert_async(fd, no_tx, ALERT_DECODE_ERROR, 1000);
        return false;
    }
    var ch_recs: i64 = 1;
    while ch_msg.len < ch_total {
        let wms = rem_timeout_ms(timeout_ms, hs_deadline);
        if ch_recs >= 16 || (timeout_ms > 0 && wms <= 0) { return false; }
        if !(await receive_record_async(fd, rec, wms)) || rec[0] != 22 { return false; }
        if ch_msg.len + (rec.len - 5) > ch_total { return false; }
        ch_msg.append(rec[5..]);
        ch_recs += 1;
    }
    return ch_msg.len == ch_total;
}

// Pure-K RFC 8446 TLS 1.3 Server Handshake (0x1303 + 0x1301, X25519 + secp256r1 + HRR, ECDSA P-256, optional mTLS & OCSP Stapling).
async fn server_handshake_async(fd: i64, srv_cert_der: const u8[:], srv_sec1_key: const u8[:],
                                ca_cert_der: const u8[:], ch: Channel&,
                                client_cn:   u8[>..]&, client_org: u8[>..]&, timeout_ms: i32 = 10000,
                                stapled_ocsp: const u8[:] = "") -> bool {
    reset(ch);
    if srv_cert_der.len < 64 || srv_sec1_key.len != 121 { return false; }

    let hs_deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    var ch_msg: u8[>..] = [];
    if !(await receive_client_hello_async(fd, ch_msg, timeout_ms, hs_deadline, false)) { return false; }

    var sid:      u8[>..] = [];
    var peer_key: u8[>..] = [];
    var grp:      u16     = 0;
    var cipher:   u16     = 0;
    var want_http11 = false;
    var want_ocsp = false;
    if !parse_client_hello_ex(ch_msg[..], sid, peer_key, grp, cipher, want_http11, want_ocsp) { return false; }

    var transcript: u8[>..] = [];
    var did_hrr = false;
    if peer_key.len == 0 {
        // RFC 8446 §4.1.4 + §4.4.1: emit HelloRetryRequest when ClientHello1 lacks an X25519/P-256 key_share.
        let hrr_magic: u8[32] = [
            0xcf, 0x21, 0xad, 0x74, 0xe5, 0x9a, 0x61, 0x11,
            0xbe, 0x1d, 0x8c, 0x02, 0x1e, 0x65, 0xb8, 0x91,
            0xc2, 0xa2, 0x11, 0x16, 0x7a, 0xbb, 0x8c, 0x5e,
            0x07, 0x9e, 0x09, 0xe2, 0xc8, 0xa8, 0x33, 0x9c,
        ];
        var hrr_body: u8[>..] = [];
        put16(hrr_body, 0x0303);
        hrr_body.append(hrr_magic[..]);
        hrr_body.push(sid.len as! u8);
        hrr_body.append(sid[..]);
        put16(hrr_body, cipher);
        hrr_body.push(0);
        put16(hrr_body, 12);
        put16(hrr_body, 0x002b); put16(hrr_body, 2); put16(hrr_body, 0x0304);
        put16(hrr_body, 0x0033); put16(hrr_body, 2); put16(hrr_body, grp);

        var hrr: u8[>..] = [];
        hrr.push(2);
        put24(hrr, hrr_body.len);
        hrr.append(hrr_body[..]);

        var hrr_wire: u8[>..] = [];
        hrr_wire.push(22); put16(hrr_wire, 0x0303); put16(hrr_wire, hrr.len);
        hrr_wire.append(hrr[..]);
        if sid.len > 0 {
            let ccs: u8[6] = [20, 3, 3, 0, 1, 1];
            hrr_wire.append(ccs[..]);
        }
        let hw_ms = rem_timeout_ms(timeout_ms, hs_deadline);
        if (timeout_ms > 0 && hw_ms <= 0) || !(await net::write_all_async(fd, hrr_wire[..], hw_ms)) { return false; }

        let ch1_hash = crypto::sha256(ch_msg[..]);
        transcript.push(254);
        put24(transcript, 32);
        transcript.append(ch1_hash[..]);
        transcript.append(hrr[..]);
        did_hrr = true;

        let req_grp = grp;
        let req_cipher = cipher;
        if !(await receive_client_hello_async(fd, ch_msg, timeout_ms, hs_deadline, true)) { return false; }
        if !parse_client_hello_ex(ch_msg[..], sid, peer_key, grp, cipher, want_http11, want_ocsp) { return false; }
        if peer_key.len == 0 || grp != req_grp || cipher != req_cipher { return false; }
    }

    var ent: u8[64] = [0; 64];
    if !random_bytes(ent[..]) { return false; }
    var srv_key: u8[>..] = [];
    var shared:  u8[32]  = [0; 32];
    var xok = false;
    if grp == 0x001d {
        var srv_x25519: u8[32] = [0; 32];
        xok = crypto::x25519_public(ent[32..], srv_x25519[..]) && crypto::x25519(ent[32..], peer_key[..], shared[..]);
        srv_key.append(srv_x25519[..]);
    } else {
        ent[32] &= 0x0f;
        if ent[63] == 0 { ent[63] = 1; }
        var srv_p256: u8[65] = [0; 65];
        xok = crypto::p256_public_from_secret(ent[32..], srv_p256[..]) && crypto::p256_ecdh(ent[32..], peer_key[..], shared[..]);
        srv_key.append(srv_p256[..]);
    }
    secure_zero(ent[32..]);
    if !xok { return false; }

    // ServerHello
    var sh_body: u8[>..] = [];
    put16(sh_body, 0x0303);
    sh_body.append(ent[..32]);
    sh_body.push(sid.len as! u8);
    sh_body.append(sid[..]);
    put16(sh_body, cipher);
    sh_body.push(0);
    put16(sh_body, 14 + srv_key.len);
    put16(sh_body, 0x002b); put16(sh_body, 2); put16(sh_body, 0x0304);
    put16(sh_body, 0x0033); put16(sh_body, 4 + srv_key.len); put16(sh_body, grp); put16(sh_body, srv_key.len);
    sh_body.append(srv_key[..]);

    var sh: u8[>..] = [];
    sh.push(2);
    put24(sh, sh_body.len);
    sh.append(sh_body[..]);

    var out_wire: u8[>..] = [];
    out_wire.push(22); put16(out_wire, 0x0303); put16(out_wire, sh.len);
    out_wire.append(sh[..]);
    if sid.len > 0 && !did_hrr {
        let ccs: u8[6] = [20, 3, 3, 0, 1, 1];
        out_wire.append(ccs[..]);
    }

    transcript.append(ch_msg[..]);
    transcript.append(sh[..]);

    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    var early = crypto::hmac_sha256(zeros[..], zeros[..]);
    var salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    secure_zero(early[..]);
    var hand = crypto::hmac_sha256(salt[..], shared[..]);
    secure_zero(salt[..]);
    secure_zero(shared[..]);
    let hh = crypto::sha256(transcript[..]);
    var s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    var c_hs = crypto::hkdf_expand_label(hand[..], "c hs traffic", hh[..], 32);

    var hs_tx = Session { .. };
    var hs_rx = Session { .. };
    install_session(hs_tx, s_hs[..], cipher);
    install_session(hs_rx, c_hs[..], cipher);

    var sflight: u8[>..] = [];
    if want_http11 {
        let ee_alpn: u8[21] = [8, 0, 0, 17, 0, 15, 0, 16, 0, 11, 0, 9, 8, 'h', 't', 't', 'p', '/', '1', '.', '1'];
        sflight.append(ee_alpn[..]);
    } else {
        let ee_empty: u8[6] = [8, 0, 0, 2, 0, 0];
        sflight.append(ee_empty[..]);
    }
    let want_mtls = ca_cert_der.len > 0;
    if want_mtls {
        let cr: u8[15] = [13, 0, 0, 11, 0, 0, 8, 0, 13, 0, 4, 0, 2, 4, 3];
        sflight.append(cr[..]);
    }
    // Certificate (supports single DER cert or concatenated leaf+intermediate chain + optional OCSP staple)
    let use_ocsp = if want_ocsp && stapled_ocsp.len > 0 { stapled_ocsp } else { "" };
    if !append_certificate_msg_ocsp(sflight, "", srv_cert_der, use_ocsp) {
        return await abort_hs_async(fd, hs_tx, hs_rx, 0, hand[..], s_hs[..], c_hs[..]);
    }

    // CertificateVerify (0x0403)
    var tr_cv: u8[>..] = [];
    tr_cv.append(transcript[..]);
    tr_cv.append(sflight[..]);
    let cv_hash = crypto::sha256(tr_cv[..]);
    var signed_srv: u8[>..] = [];
    for _ in 64 { signed_srv.push(32); }
    signed_srv.append("TLS 1.3, server CertificateVerify");
    signed_srv.push(0);
    signed_srv.append(cv_hash[..]);
    var ez:      u8[0]   = [];
    var sig_srv: u8[>..] = [];
    if !crypto::p256_sign_der(srv_sec1_key[7..39], srv_sec1_key[56..121], signed_srv[..], sig_srv) {
        return await abort_hs_async(fd, hs_tx, hs_rx, 0, hand[..], s_hs[..], c_hs[..]);
    }
    sflight.push(15);
    put24(sflight, 4 + sig_srv.len);
    put16(sflight, 0x0403);
    put16(sflight, sig_srv.len);
    sflight.append(sig_srv[..]);

    // Server Finished
    var tr_fin: u8[>..] = [];
    tr_fin.append(transcript[..]);
    tr_fin.append(sflight[..]);
    var fin_key = crypto::hkdf_expand_label(s_hs[..], "finished", "", 32);
    let srv_fin_hash = crypto::sha256(tr_fin[..]);
    let srv_vd = crypto::hmac_sha256(fin_key[..], srv_fin_hash[..]);
    secure_zero(fin_key[..]);
    secure_zero(s_hs[..]);
    sflight.push(20);
    put24(sflight, 32);
    sflight.append(srv_vd[..]);

    var soff: i64 = 0;
    while soff < sflight.len {
        let take = if sflight.len - soff > 16384 { 16384 } else { sflight.len - soff };
        let _ = protect_record(hs_tx, 22, sflight[soff..soff + take], out_wire);
        soff += take;
    }
    let sw_ms = rem_timeout_ms(timeout_ms, hs_deadline);
    if (timeout_ms > 0 && sw_ms <= 0) || !(await net::write_all_async(fd, out_wire[..], sw_ms)) {
        return await abort_hs_async(fd, hs_tx, hs_rx, 0, hand[..], c_hs[..], ez[..]);
    }

    transcript.append(sflight[..]);
    let full_srv = crypto::sha256(transcript[..]);
    var master_salt = crypto::hkdf_expand_label(hand[..], "derived", empty_h[..], 32);
    var master = crypto::hmac_sha256(master_salt[..], zeros[..]);
    secure_zero(master_salt[..]);
    secure_zero(hand[..]);
    var s_ap = crypto::hkdf_expand_label(master[..], "s ap traffic", full_srv[..], 32);
    var c_ap = crypto::hkdf_expand_label(master[..], "c ap traffic", full_srv[..], 32);
    secure_zero(master[..]);

    // Client handshake flight
    var rec:    u8[>..] = [];
    var cplain: u8[>..] = [];
    var cpos:   i64     = 0;
    var got_cert = !want_mtls;
    var got_cv = !want_mtls;
    var cli_pub:  u8[>..] = [];
    var cand_cn:  u8[>..] = [];
    var cand_org: u8[>..] = [];
    var mtls_ok = false;

    for _ in 32 {
        let rw_ms = rem_timeout_ms(timeout_ms, hs_deadline);
        if (timeout_ms > 0 && rw_ms <= 0) || !(await receive_record_async(fd, rec, rw_ms)) { break; }
        if rec[0] == 20 { if rec.len != 6 || rec[5] != 1 { break; } continue; }
        if rec[0] != 23 { break; }
        if !decrypt_record(hs_rx, rec[..], 22, cplain) {
            await send_fatal_alert_async(fd, hs_tx, ALERT_BAD_RECORD_MAC, 1000);
            break;
        }

        while cpos + 4 <= cplain.len {
            let mtype = cplain[cpos];
            let mlen = big(cplain, cpos + 1, 3);
            if mlen < 0 || cpos + 4 + mlen > cplain.len { break; }
            let msg = cplain[cpos..cpos + 4 + mlen];
            cpos += 4 + mlen;

            if !got_cert {
                if mtype != 11 || mlen < 4 {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, c_hs[..], s_ap[..], c_ap[..]);
                }
                let ctx_len = msg[4] as i64;
                if ctx_len != 0 || 5 + ctx_len + 3 > msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECODE_ERROR, c_hs[..], s_ap[..], c_ap[..]);
                }
                let clist_len = big(msg, 5 + ctx_len, 3);
                let clist_off = 5 + ctx_len + 3;
                // When mTLS is enabled (ca_cert_der non-empty), client MUST present a valid certificate chain!
                if clist_len <= 0 || clist_off + clist_len != msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_CERTIFICATE_REQUIRED, c_hs[..], s_ap[..], c_ap[..]);
                }
                if !x509_verify_tls_cert_list(msg[clist_off..clist_off + clist_len], ca_cert_der, "",
                                              time::now_unix(), cli_pub, cand_cn, cand_org) {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_BAD_CERTIFICATE, c_hs[..], s_ap[..], c_ap[..]);
                }
                transcript.append(msg);
                got_cert = true;
            } else if !got_cv {
                if mtype != 15 || mlen < 6 {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, c_hs[..], s_ap[..], c_ap[..]);
                }
                let scheme = big(msg, 4, 2);
                let slen = big(msg, 6, 2);
                if scheme != 0x0403 || 8 + slen != msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECRYPT_ERROR, c_hs[..], s_ap[..], c_ap[..]);
                }
                let cv_h = crypto::sha256(transcript[..]);
                var signed_cli: u8[>..] = [];
                for _ in 64 { signed_cli.push(32); }
                signed_cli.append("TLS 1.3, client CertificateVerify");
                signed_cli.push(0);
                signed_cli.append(cv_h[..]);
                if !crypto::p256_verify_der(cli_pub[..], signed_cli[..], msg[8..8 + slen]) {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECRYPT_ERROR, c_hs[..], s_ap[..], c_ap[..]);
                }
                transcript.append(msg);
                got_cv = true;
                mtls_ok = true;
            } else {
                // RFC 8446 §5.1: Finished must not share a record with trailing bytes.
                if mtype != 20 || mlen != 32 || cpos != cplain.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, c_hs[..], s_ap[..], c_ap[..]);
                }
                var c_fin_key = crypto::hkdf_expand_label(c_hs[..], "finished", "", 32);
                let c_fin_h = crypto::sha256(transcript[..]);
                let exp_vd = crypto::hmac_sha256(c_fin_key[..], c_fin_h[..]);
                secure_zero(c_fin_key[..]);
                secure_zero(c_hs[..]);
                if !ct_eq(exp_vd[..], msg[4..36]) {
                    var empty_z: u8[0] = [];
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECRYPT_ERROR, empty_z[..], s_ap[..], c_ap[..]);
                }
                close_session(hs_tx);
                close_session(hs_rx);
                install_session(ch.tx, s_ap[..], cipher);
                install_session(ch.rx, c_ap[..], cipher);
                secure_zero(s_ap[..]);
                secure_zero(c_ap[..]);
                ch.cipher = cipher;
                client_cn.clear();
                client_org.clear();
                if mtls_ok {
                    client_cn.append(cand_cn[..]);
                    client_org.append(cand_org[..]);
                }
                return true;
            }
        }
    }
    close_session(hs_tx);
    close_session(hs_rx);
    secure_zero(c_hs[..]);
    secure_zero(s_ap[..]);
    secure_zero(c_ap[..]);
    return false;
}

fn build_client_hello(host: const u8[:], random: const u8[:], pub_x25519: const u8[:],
                      prefer_cipher: u16, out: u8[>..]&, pub_p256: const u8[:] = "") -> bool {
    if random.len != 32 || pub_x25519.len != 32 || host.len > 253 { return false; }
    if pub_p256.len != 0 && pub_p256.len != 65 { return false; }
    var ext:     u8[>..] = [];
    var tmp_ip4: u8[4]   = [0; 4];
    var tmp_ip6: u8[16]  = [0; 16];
    let sni_is_ip = parse_ipv4_literal(host, tmp_ip4[..]) || parse_ipv6_literal(host, tmp_ip6[..]);
    if host.len > 0 && !sni_is_ip {
        put16(ext, 0);
        put16(ext, host.len + 5);
        put16(ext, host.len + 3);
        ext.push(0);
        put16(ext, host.len);
        ext.append(host);
    }
    // supported_versions (0x002b): TLS 1.3 (0x0304)
    put16(ext, 0x002b); put16(ext, 3); ext.push(2); put16(ext, 0x0304);
    // supported_groups (0x000a): x25519 (0x001d) + optional secp256r1 (0x0017)
    if pub_p256.len == 65 {
        put16(ext, 0x000a); put16(ext, 6); put16(ext, 4); put16(ext, 0x001d); put16(ext, 0x0017);
    } else {
        put16(ext, 0x000a); put16(ext, 4); put16(ext, 2); put16(ext, 0x001d);
    }
    // signature_algorithms (0x000d): ecdsa_secp256r1_sha256 (0x0403)
    put16(ext, 0x000d); put16(ext, 4); put16(ext, 2); put16(ext, 0x0403);
    // key_share (0x0033): x25519 (36B entry) + optional secp256r1 (69B entry)
    let ks_entries_len: i64 = if pub_p256.len == 65 { 36 + 69 } else { 36 };
    put16(ext, 0x0033); put16(ext, ks_entries_len + 2); put16(ext, ks_entries_len);
    put16(ext, 0x001d); put16(ext, 32); ext.append(pub_x25519);
    if pub_p256.len == 65 {
        put16(ext, 0x0017); put16(ext, 65); ext.append(pub_p256);
    }
    // status_request (0x0005, RFC 6066 / RFC 8446 §4.4.2.1): request OCSP stapling
    put16(ext, 0x0005); put16(ext, 5); ext.push(1); put16(ext, 0); put16(ext, 0);

    var suites: u8[>..] = [];
    if prefer_cipher == CIPHER_AES_128_GCM_SHA256 {
        put16(suites, 2);
        put16(suites, CIPHER_AES_128_GCM_SHA256);
    } else if prefer_cipher == CIPHER_CHACHA20_POLY1305_SHA256 {
        put16(suites, 2);
        put16(suites, CIPHER_CHACHA20_POLY1305_SHA256);
    } else {
        put16(suites, 4);
        put16(suites, CIPHER_CHACHA20_POLY1305_SHA256);
        put16(suites, CIPHER_AES_128_GCM_SHA256);
    }

    var body: u8[>..] = [];
    put16(body, 0x0303);
    body.append(random);
    body.push(0); // empty legacy session_id
    body.append(suites[..]);
    body.push(1); body.push(0); // compression null
    put16(body, ext.len);
    body.append(ext[..]);

    out.push(1);
    put24(out, body.len);
    out.append(body[..]);
    return true;
}

fn parse_server_hello_ex(sh: const u8[:], peer_key_out: u8[>..]&, group_out: u16&, cipher_out: u16&) -> bool {
    peer_key_out.clear();
    group_out = 0;
    if sh.len < 44 || sh[0] != 2 { return false; }
    if 4 + big(sh, 1, 3) != sh.len { return false; }
    // RFC 8446 §4.1.3: legacy_version must be 0x0303 (TLS 1.2).
    if sh[4] != 3 || sh[5] != 3 { return false; }
    // Reject HelloRetryRequest magic random (RFC 8446 §4.1.3).
    let hrr_magic: u8[32] = [
        0xcf, 0x21, 0xad, 0x74, 0xe5, 0x9a, 0x61, 0x11, 0xbe, 0x1d, 0x8c, 0x02, 0x1e, 0x65, 0xb8, 0x91,
        0xc2, 0xa2, 0x11, 0x16, 0x7a, 0xbb, 0x8c, 0x5e, 0x07, 0x9e, 0x09, 0xe2, 0xc8, 0xa8, 0x33, 0x9c,
    ];
    if sh[6..38] == hrr_magic[..] { return false; }
    var off: i64 = 38;
    let sid_len = sh[off] as i64;
    if sid_len != 0 { return false; }
    off += 1;
    if off + 5 > sh.len { return false; }
    let cs = big(sh, off, 2);
    if (cs != CIPHER_CHACHA20_POLY1305_SHA256 && cs != CIPHER_AES_128_GCM_SHA256) || sh[off + 2] != 0 {
        return false;
    }
    cipher_out = cs as! u16;
    off += 3;
    let ext_len = big(sh, off, 2);
    off += 2;
    let ext_end = off + ext_len;
    if ext_end != sh.len { return false; }
    var has_v = false;
    var has_ks = false;
    while off < ext_end {
        if off + 4 > ext_end { return false; }
        let et = big(sh, off, 2);
        let el = big(sh, off + 2, 2);
        off += 4;
        if off + el > ext_end { return false; }
        if et == 0x002b {
            if has_v || el != 2 || big(sh, off, 2) != 0x0304 { return false; }
            has_v = true;
        } else if et == 0x0033 {
            if has_ks || el < 4 { return false; }
            let grp = big(sh, off, 2);
            let klen = big(sh, off + 2, 2);
            if 4 + klen != el { return false; }
            if (grp == 0x001d && klen == 32) || (grp == 0x0017 && klen == 65) {
                group_out = grp as! u16;
                peer_key_out.append(sh[off + 4..off + 4 + klen]);
                has_ks = true;
            } else {
                return false;
            }
        } else {
            return false;
        }
        off += el;
    }
    return has_v && has_ks;
}

fn parse_server_hello(sh: const u8[:], peer_x25519: u8[:], cipher_out: u16&) -> bool {
    if peer_x25519.len != 32 { return false; }
    var pk:  u8[>..] = [];
    var grp: u16     = 0;
    if !parse_server_hello_ex(sh, pk, grp, cipher_out) || grp != 0x001d || pk.len != 32 { return false; }
    for i in 32 { peer_x25519[i] = pk[i]; }
    return true;
}

// Pure-K RFC 8446 TLS 1.3 Async Client Handshake with OCSP Stapling & RevocationPolicy enforcement.
async fn client_handshake_ocsp_async(fd: i64, host: const u8[:], ca_cert_der: const u8[:], ch: Channel&,
                                     stapled_ocsp_out: u8[>..]&, revocation_policy: i32 = REVOCATION_NONE,
                                     crl_der:          const u8[:]                      = "", client_cert_der: const u8[:] = "",
                                     client_sec1_key:  const u8[:]                      = "", prefer_cipher: u16 = 0,
                                     timeout_ms: i32 = 10000) -> bool {
    var stapled_ocsp: u8[>..] = [];
    reset(ch);
    // Fail closed: require trust anchor CA and non-empty target hostname.
    if fd < 0 || ca_cert_der.len == 0 || host.len == 0 { return false; }
    var ent: u8[96] = [0; 96];
    if !random_bytes(ent[..]) { return false; }
    var cli_pub:  u8[32] = [0; 32];
    var cli_p256: u8[65] = [0; 65];
    // Ensure valid P-256 scalar in [1, n-1] by clearing MSB nibble of ent[64..96].
    ent[64] &= 0x0f;
    if ent[95] == 0 { ent[95] = 1; }
    var hello: u8[>..] = [];
    if !crypto::x25519_public(ent[32..64], cli_pub[..]) ||
       !crypto::p256_public_from_secret(ent[64..96], cli_p256[..]) ||
       !build_client_hello(host, ent[..32], cli_pub[..], prefer_cipher, hello, cli_p256[..]) {
        secure_zero(ent[..]);
        return false;
    }

    let hs_deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    var pkt: u8[>..] = [];
    pkt.push(22); put16(pkt, 0x0301); put16(pkt, hello.len);
    pkt.append(hello[..]);
    if !(await net::write_all_async(fd, pkt[..], rem_timeout_ms(timeout_ms, hs_deadline))) {
        secure_zero(ent[..]);
        return false;
    }

    var sh_buf:   u8[>..] = [];
    var sh_recs:  i64     = 0;
    var sh_total: i64     = 0;
    while sh_recs < 16 {
        let sh_ms = rem_timeout_ms(timeout_ms, hs_deadline);
        if (timeout_ms > 0 && sh_ms <= 0) || !(await receive_record_async(fd, pkt, sh_ms)) || pkt[0] != 22 {
            secure_zero(ent[..]);
            return false;
        }
        sh_buf.append(pkt[5..]);
        sh_recs += 1;
        if sh_buf.len >= 4 {
            sh_total = 4 + big(sh_buf, 1, 3);
            if sh_total < 44 || sh_total > 16384 { secure_zero(ent[..]); return false; }
            if sh_buf.len >= sh_total { break; }
        }
    }
    if sh_total == 0 || sh_buf.len != sh_total { secure_zero(ent[..]); return false; }
    var srv_key: u8[>..] = [];
    var srv_grp: u16     = 0;
    var cipher:  u16     = 0;
    if !parse_server_hello_ex(sh_buf[..], srv_key, srv_grp, cipher) { secure_zero(ent[..]); return false; }
    if prefer_cipher != 0 && cipher != prefer_cipher { secure_zero(ent[..]); return false; }
    var shared: u8[32] = [0; 32];
    let xok = if srv_grp == 0x001d {
        crypto::x25519(ent[32..64], srv_key[..], shared[..])
    } else {
        crypto::p256_ecdh(ent[64..96], srv_key[..], shared[..])
    };
    secure_zero(ent[..]);
    if !xok { return false; }

    var transcript: u8[>..] = [];
    transcript.append(hello[..]);
    transcript.append(sh_buf[..]);

    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    var early = crypto::hmac_sha256(zeros[..], zeros[..]);
    var salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    secure_zero(early[..]);
    var hand = crypto::hmac_sha256(salt[..], shared[..]);
    secure_zero(salt[..]);
    secure_zero(shared[..]);
    let hh = crypto::sha256(transcript[..]);
    var s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    var c_hs = crypto::hkdf_expand_label(hand[..], "c hs traffic", hh[..], 32);

    var hs_rx = Session { .. };
    var hs_tx = Session { .. };
    install_session(hs_rx, s_hs[..], cipher);
    install_session(hs_tx, c_hs[..], cipher);

    var plain: u8[>..] = [];
    var pos:   i64     = 0;
    var got_ee = false;
    var got_cert = false;
    var got_cv = false;
    var saw_cert_req = false;
    var cert_req_ctx: u8[>..] = [];
    var srv_cert_pub: u8[>..] = [];

    for _ in 32 {
        let cf_ms = rem_timeout_ms(timeout_ms, hs_deadline);
        if (timeout_ms > 0 && cf_ms <= 0) || !(await receive_record_async(fd, pkt, cf_ms)) { break; }
        if pkt[0] == 20 { if pkt.len != 6 || pkt[5] != 1 { break; } continue; }
        if pkt[0] != 23 { break; }
        if !decrypt_record(hs_rx, pkt[..], 22, plain) {
            await send_fatal_alert_async(fd, hs_tx, ALERT_BAD_RECORD_MAC, 1000);
            break;
        }

        while pos + 4 <= plain.len {
            let mtype = plain[pos];
            let mlen = big(plain, pos + 1, 3);
            if mlen < 0 || pos + 4 + mlen > plain.len { break; }
            let msg = plain[pos..pos + 4 + mlen];
            pos += 4 + mlen;

            if !got_ee {
                if mtype != 8 {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, hand[..], s_hs[..], c_hs[..]);
                }
                if !validate_encrypted_extensions(msg) {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECODE_ERROR, hand[..], s_hs[..], c_hs[..]);
                }
                transcript.append(msg);
                got_ee = true;
            } else if !got_cert && !saw_cert_req && mtype == 13 {
                let rctx_l = if msg.len >= 5 { msg[4] as i64 } else { -1 };
                if rctx_l < 0 || 5 + rctx_l + 2 > msg.len ||
                   5 + rctx_l + 2 + big(msg, 5 + rctx_l, 2) != msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECODE_ERROR, hand[..], s_hs[..], c_hs[..]);
                }
                cert_req_ctx.append(msg[5..5 + rctx_l]);
                saw_cert_req = true;
                transcript.append(msg);
            } else if !got_cert {
                if mtype != 11 || mlen < 7 {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, hand[..], s_hs[..], c_hs[..]);
                }
                let ctx_l = msg[4] as i64;
                if ctx_l != 0 || 5 + ctx_l + 3 > msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECODE_ERROR, hand[..], s_hs[..], c_hs[..]);
                }
                let clist_len = big(msg, 5 + ctx_l, 3);
                let clist_off = 5 + ctx_l + 3;
                if clist_len <= 0 || clist_off + clist_len != msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_BAD_CERTIFICATE, hand[..], s_hs[..], c_hs[..]);
                }
                var scn: u8[>..] = []; var sorg: u8[>..] = [];
                let clist_slice = msg[clist_off..clist_off + clist_len];
                if !x509_verify_tls_cert_list(clist_slice, ca_cert_der, host,
                                              time::now_unix(), srv_cert_pub, scn, sorg) {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_BAD_CERTIFICATE, hand[..], s_hs[..], c_hs[..]);
                }
                let _ = extract_stapled_ocsp(clist_slice, stapled_ocsp);
                if revocation_policy != REVOCATION_NONE {
                    let leaf_len = big(clist_slice, 0, 3);
                    let leaf_der = clist_slice[3..3 + leaf_len];
                    if !verify_cert_revocation(leaf_der, ca_cert_der, revocation_policy, crl_der,
                                               stapled_ocsp[..], time::now_unix()) {
                        return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_BAD_CERTIFICATE, hand[..], s_hs[..], c_hs[..]);
                    }
                }
                transcript.append(msg);
                got_cert = true;
            } else if !got_cv {
                if mtype != 15 || mlen < 6 {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, hand[..], s_hs[..], c_hs[..]);
                }
                let scheme = big(msg, 4, 2);
                let slen = big(msg, 6, 2);
                if scheme != 0x0403 || 8 + slen != msg.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECRYPT_ERROR, hand[..], s_hs[..], c_hs[..]);
                }
                let cv_h = crypto::sha256(transcript[..]);
                var signed_srv: u8[>..] = [];
                for _ in 64 { signed_srv.push(32); }
                signed_srv.append("TLS 1.3, server CertificateVerify");
                signed_srv.push(0);
                signed_srv.append(cv_h[..]);
                if !crypto::p256_verify_der(srv_cert_pub[..], signed_srv[..], msg[8..8 + slen]) {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECRYPT_ERROR, hand[..], s_hs[..], c_hs[..]);
                }
                transcript.append(msg);
                got_cv = true;
            } else {
                // RFC 8446 §5.1: Server Finished must end cleanly on record boundary.
                if mtype != 20 || mlen != 32 || pos != plain.len {
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_UNEXPECTED_MESSAGE, hand[..], s_hs[..], c_hs[..]);
                }
                var s_fk = crypto::hkdf_expand_label(s_hs[..], "finished", "", 32);
                let s_fh = crypto::sha256(transcript[..]);
                let exp_vd = crypto::hmac_sha256(s_fk[..], s_fh[..]);
                secure_zero(s_fk[..]);
                secure_zero(s_hs[..]);
                if !ct_eq(exp_vd[..], msg[4..36]) {
                    var empty_z: u8[0] = [];
                    return await abort_hs_async(fd, hs_tx, hs_rx, ALERT_DECRYPT_ERROR, hand[..], empty_z[..], c_hs[..]);
                }
                transcript.append(msg);

                let full_srv = crypto::sha256(transcript[..]);
                var msalt = crypto::hkdf_expand_label(hand[..], "derived", empty_h[..], 32);
                var master = crypto::hmac_sha256(msalt[..], zeros[..]);
                secure_zero(msalt[..]);
                secure_zero(hand[..]);
                var c_ap = crypto::hkdf_expand_label(master[..], "c ap traffic", full_srv[..], 32);
                var s_ap = crypto::hkdf_expand_label(master[..], "s ap traffic", full_srv[..], 32);
                secure_zero(master[..]);

                var cflight: u8[>..] = [];
                if saw_cert_req {
                    if client_cert_der.len > 0 && client_sec1_key.len == 121 {
                        // Client Certificate (RFC 8446 §4.4.2: echo certificate_request_context, supports chains)
                        let cert_start = cflight.len;
                        if !append_certificate_msg(cflight, cert_req_ctx[..], client_cert_der) {
                            return await abort_hs_async(fd, hs_tx, hs_rx, 0, c_ap[..], s_ap[..], c_hs[..]);
                        }
                        transcript.append(cflight[cert_start..]);

                        // Client CertificateVerify (0x0403)
                        let ccv_h = crypto::sha256(transcript[..]);
                        var signed_cli: u8[>..] = [];
                        for _ in 64 { signed_cli.push(32); }
                        signed_cli.append("TLS 1.3, client CertificateVerify");
                        signed_cli.push(0);
                        signed_cli.append(ccv_h[..]);
                        var sig_cli: u8[>..] = [];
                        if !crypto::p256_sign_der(client_sec1_key[7..39], client_sec1_key[56..121], signed_cli[..], sig_cli) {
                            return await abort_hs_async(fd, hs_tx, hs_rx, 0, c_hs[..], c_ap[..], s_ap[..]);
                        }
                        let cv_start = cflight.len;
                        cflight.push(15);
                        put24(cflight, 4 + sig_cli.len);
                        put16(cflight, 0x0403);
                        put16(cflight, sig_cli.len);
                        cflight.append(sig_cli[..]);
                        transcript.append(cflight[cv_start..]);
                    } else {
                        let empty_start = cflight.len;
                        cflight.push(11);
                        put24(cflight, 1 + cert_req_ctx.len + 3);
                        cflight.push(cert_req_ctx.len as! u8);
                        cflight.append(cert_req_ctx[..]);
                        put24(cflight, 0);
                        transcript.append(cflight[empty_start..]);
                    }
                }
                var c_fk = crypto::hkdf_expand_label(c_hs[..], "finished", "", 32);
                let c_fh = crypto::sha256(transcript[..]);
                let c_vd = crypto::hmac_sha256(c_fk[..], c_fh[..]);
                secure_zero(c_fk[..]);
                secure_zero(c_hs[..]);
                cflight.push(20); put24(cflight, 32); cflight.append(c_vd[..]);

                // Chunk client flight at 16 KiB per TLS 1.3 record.
                var ez:         u8[0]   = [];
                var reply_wire: u8[>..] = [];
                var coff:       i64     = 0;
                while coff < cflight.len {
                    let take = if cflight.len - coff > 16384 { 16384 } else { cflight.len - coff };
                    let _ = protect_record(hs_tx, 22, cflight[coff..coff + take], reply_wire);
                    coff += take;
                }
                let cw_ms = rem_timeout_ms(timeout_ms, hs_deadline);
                if (timeout_ms > 0 && cw_ms <= 0) || !(await net::write_all_async(fd, reply_wire[..], cw_ms)) {
                    return await abort_hs_async(fd, hs_tx, hs_rx, 0, c_ap[..], s_ap[..], ez[..]);
                }
                close_session(hs_rx);
                close_session(hs_tx);
                install_session(ch.tx, c_ap[..], cipher);
                install_session(ch.rx, s_ap[..], cipher);
                secure_zero(c_ap[..]);
                secure_zero(s_ap[..]);
                ch.cipher = cipher;
                stapled_ocsp_out.clear();
                stapled_ocsp_out.append(stapled_ocsp[..]);
                return true;
            }
        }
    }
    return await abort_hs_async(fd, hs_tx, hs_rx, 0, hand[..], s_hs[..], c_hs[..]);
}

// Pure-K RFC 8446 TLS 1.3 Async Client Handshake (0x1301 + 0x1303, X25519 + secp256r1 ECDHE, optional mTLS).
async fn client_handshake_async(fd: i64, host: const u8[:], ca_cert_der: const u8[:], ch: Channel&,
                                client_cert_der: const u8[:] = "", client_sec1_key: const u8[:] = "",
                                prefer_cipher: u16 = 0, timeout_ms: i32 = 10000) -> bool {
    var ocsp_ignored: u8[>..] = [];
    return await client_handshake_ocsp_async(fd, host, ca_cert_der, ch, ocsp_ignored,
                                             REVOCATION_NONE, "", client_cert_der, client_sec1_key,
                                             prefer_cipher, timeout_ms);
}

// Add one DER-encoded X.509 trust anchor to `store` after structural validation.
fn trust_store_add_der(store: TrustStore&, cert_der: const u8[:]) -> bool {
    var sp = DerSpan { pos: 0, first: 0, end: cert_der.len };
    var seq = DerSpan { .. };
    if cert_der.len < 64 || !der_tlv(cert_der, sp, 48, seq) || sp.pos != cert_der.len {
        return false;
    }
    store.der_bundle.append(cert_der);
    store.cert_count += 1;
    return true;
}

// Parse all `CERTIFICATE` PEM blocks in `pem_bundle` and append their DER bytes to `store`.
fn trust_store_add_pem(store: TrustStore&, pem_bundle: const u8[:]) -> i64 {
    var pos:   i64     = 0;
    var added: i64     = 0;
    var lbl:   u8[>..] = [];
    var der:   u8[>..] = [];
    while pos < pem_bundle.len {
        lbl.clear();
        der.clear();
        if !pem::decode_next(pem_bundle, pos, lbl, der) { break; }
        if lbl[..] == "CERTIFICATE" && trust_store_add_der(store, der[..]) {
            added += 1;
        }
    }
    return added;
}

// Load OS root CA certificates (`SSL_CERT_FILE`, Linux `/etc/ssl/...`, macOS Security.framework,
// Windows `ROOT` store) into `store`. All parsing & verification stays 100% pure-K.
fn load_system_roots(store: TrustStore&) -> bool {
    store.der_bundle.clear();
    store.cert_count = 0;
    var raw: u8[>..] = [];
    if !raw_load_system_roots(raw) || raw.len == 0 { return false; }
    // Auto-detect PEM vs concatenated DER bundle.
    if raw[0] == 0x30 {
        var sp = DerSpan { pos: 0, first: 0, end: raw.len };
        while sp.pos < sp.end {
            let start = sp.pos;
            var seq = DerSpan { .. };
            if !der_tlv(raw[..], sp, 48, seq) { break; }
            let _ = trust_store_add_der(store, raw[start..sp.pos]);
        }
    } else {
        let _ = trust_store_add_pem(store, raw[..]);
    }
    return tls_trust_store_has_roots(store.cert_count);
}

// Verify certificate revocation status under `RevocationPolicy` using pure-K `crypto.crl` / `crypto.ocsp`.
// Fail-closed: returns false if policy is invalid, proof is missing/malformed, or certificate is revoked.
fn verify_cert_revocation(leaf_der: const u8[:], ca_der: const u8[:], policy: i32,
                          crl_der: const u8[:], ocsp_der: const u8[:], now_unix: i64) -> bool {
    if !tls_valid_revocation_policy(policy) { return false; }
    if policy == REVOCATION_NONE { return true; }
    var leaf = x509::Certificate { .. };
    var ca = x509::Certificate { .. };
    if !x509::parse_der(leaf_der, leaf) || !x509::parse_der(ca_der, ca) { return false; }
    if policy == REVOCATION_CRL {
        if crl_der.len == 0 { return false; }
        var list = crl::RevocationList { .. };
        if !crl::parse_der(crl_der, list) { return false; }
        return crl::check_cert(list, leaf, ca, now_unix) == crl::STATUS_GOOD;
    }
    // REVOCATION_OCSP_STAPLED
    if ocsp_der.len == 0 { return false; }
    var res = ocsp::OcspResult { .. };
    if !ocsp::parse_response(ocsp_der, res) { return false; }
    return res.resp_status == ocsp::RESP_SUCCESSFUL &&
           res.cert_status == ocsp::CERT_GOOD &&
           res.serial[..] == leaf.serial[..];
}

// Synchronous convenience wrapper around `client_handshake_async`.
fn client_handshake(fd: i64, host: const u8[:], ca_cert_der: const u8[:], ch: Channel&,
                    client_cert_der: const u8[:] = "", client_sec1_key: const u8[:] = "",
                    prefer_cipher: u16 = 0) -> bool {
    var h_buf:  u8[>..] = []; h_buf.append(host);
    var ca_buf: u8[>..] = []; ca_buf.append(ca_cert_der);
    var cc_buf: u8[>..] = []; cc_buf.append(client_cert_der);
    var ck_buf: u8[>..] = []; ck_buf.append(client_sec1_key);
    var local_ch = Channel { .. };
    var ok = false;
    task_scope(client_handshake_async(fd, h_buf[..], ca_buf[..], local_ch, cc_buf[..], ck_buf[..], prefer_cipher, 10000)) { scope =>
        ok = scope.join(0);
    }
    secure_zero(ck_buf[..]);
    if ok { ch = local_ch; } else { reset(ch); }
    reset(local_ch);
    return ok;
}

// ============================================================================
// Native TLS 1.2 / 1.3 Client & Server Transport (System Roots, SSL_CERT_FILE,
// SNI, Hostname/IP Verification, mTLS, Non-Blocking Pollable I/O)
// ============================================================================

extern fn raw_client_open(sock_h: i64, server_name: const u8[:], ca_file: const u8[:],
                          cert_file: const u8[:], key_file: const u8[:], verify_peer: bool) -> u64 = "k_tls_client_open";
extern fn raw_server_open(sock_h: i64, cert_file: const u8[:], key_file: const u8[:],
                          client_ca_file: const u8[:], require_client_cert: bool) -> u64 = "k_tls_server_open";
extern fn raw_handshake_step(h: u64) -> i32 = "k_tls_handshake_step";
extern fn raw_read_some(h: u64, out: u8[>..]&, max: i64) -> i64 = "k_tls_read_some";
extern fn raw_write_some(h: u64, data: const u8[:]) -> i64 = "k_tls_write_some";
extern fn raw_pending(h: u64) -> i32 = "k_tls_pending";
extern fn raw_last_error(h: u64, out: u8[>..]&) = "k_tls_last_error";
extern fn raw_close(h: u64, abortive: bool) = "k_tls_close";

struct Conn {
    h:    u64 = 0,
    sock: i64 = 0,
}

fn conn_valid(c: Conn) -> bool { return c.h != 0; }

// Open a non-blocking TLS 1.2/1.3 client over an existing connected `net` socket handle.
// Empty `ca_file` uses `SSL_CERT_FILE` if set, otherwise the system root CA store.
fn client_open(sock: i64, server_name: const u8[:], ca_file: const u8[:] = "",
               cert_file: const u8[:] = "", key_file: const u8[:] = "",
               verify_peer: bool = true) -> Conn {
    let h = raw_client_open(sock, server_name, ca_file, cert_file, key_file, verify_peer);
    if h == 0 { return Conn { .. }; }
    return Conn { h: h, sock: sock };
}

// Open a non-blocking TLS 1.2/1.3 server over an accepted `net` socket handle.
fn server_open(sock: i64, cert_file: const u8[:], key_file: const u8[:],
               client_ca_file: const u8[:] = "", require_client_cert: bool = false) -> Conn {
    let h = raw_server_open(sock, cert_file, key_file, client_ca_file, require_client_cert);
    if h == 0 { return Conn { .. }; }
    return Conn { h: h, sock: sock };
}

// Drive TLS 1.2/1.3 handshake to completion with timeout and optional cancel/peer handles.
// Returns 1 on success, 0 on timeout/error, -1 on cancellation/peer disconnect.
fn handshake(c: Conn, timeout_ms: i32 = 15000, cancel_fd: i64 = 0, peer_fd: i64 = 0) -> i32 {
    if c.h == 0 { return 0; }
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    loop {
        let st = raw_handshake_step(c.h);
        if st == 1 { return 1; }
        if st < 0 { return 0; }
        let ev: i32 = if st == 3 { 2 } else { 1 };
        var wait_ms: i32 = timeout_ms;
        if timeout_ms > 0 {
            let rem = deadline - clock_ns();
            if rem <= 0 { return 0; }
            let ms = (rem + 999999) / 1000000;
            wait_ms = if ms > 2147483647 { 2147483647 } else { ms as! i32 };
        }
        let pr = net::poll_multi(c.sock, ev, cancel_fd, peer_fd, wait_ms);
        if pr <= 0 { return 0; }
        if (pr & 6) != 0 { return -1; }
    }
}

// Non-blocking read into `out`: >0 bytes, 0 EOF, -2 want_read, -3 want_write, -1 error.
fn read_some(c: Conn, out: u8[>..]&, max: i64) -> i64 { return raw_read_some(c.h, out, max); }

// Non-blocking write: >0 bytes, -2 want_read, -3 want_write, -1 error.
fn write_some(c: Conn, data: const u8[:]) -> i64 { return raw_write_some(c.h, data); }

// Bytes already decrypted in the TLS buffer waiting to be read without polling the socket.
fn pending(c: Conn) -> i32 { return raw_pending(c.h); }

// Append last TLS error string to `out`.
fn last_error(c: Conn, out: u8[>..]&) { raw_last_error(c.h, out); }

// Close the TLS state (does not close the underlying `net` socket handle).
fn conn_close(c: Conn&, abortive: bool = false) {
    if c.h != 0 {
        raw_close(c.h, abortive);
        c.h = 0;
    }
}
