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

const CIPHER_AES_128_GCM_SHA256:       u16 = 0x1301;
const CIPHER_CHACHA20_POLY1305_SHA256: u16 = 0x1303;

struct Session {
    key:    u8[32] = [0; 32],
    iv:     u8[12] = [0; 12],
    seq:    u64    = 0,
    cipher: u16    = 0x1303,
    live:   bool   = false,
}

struct Channel {
    rx:     Session = Session { .. },
    tx:     Session = Session { .. },
    cipher: u16     = 0x1303,
}

fn close_session(s: Session&) {
    secure_zero(s.key[..]);
    secure_zero(s.iv[..]);
    s = Session { .. };
}

fn reset(ch: Channel&) {
    close_session(ch.rx);
    close_session(ch.tx);
    ch.cipher = CIPHER_CHACHA20_POLY1305_SHA256;
}

fn install_session(s: Session&, secret: const u8[:], cipher: u16) {
    close_session(s);
    let key_len: i64 = if cipher == CIPHER_AES_128_GCM_SHA256 { 16 } else { 32 };
    let k = crypto::hkdf_expand_label(secret, "key", "", key_len);
    let iv = crypto::hkdf_expand_label(secret, "iv", "", 12);
    for i in key_len { s.key[i] = k[i]; }
    for i in 12 { s.iv[i] = iv[i]; }
    s.seq = 0;
    s.cipher = cipher;
    s.live = true;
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
        return crypto::aes128_gcm_seal(s.key[..16], nonce, aad, plain, out);
    }
    return crypto::chacha20_poly1305_seal(s.key[..], nonce, aad, plain, out);
}

fn aead_open(s: const Session&, nonce: const u8[:], aad: const u8[:], ct_tag: const u8[:], out: u8[>..]&) -> bool {
    if s.cipher == CIPHER_AES_128_GCM_SHA256 {
        return crypto::aes128_gcm_open(s.key[..16], nonce, aad, ct_tag, out);
    }
    return crypto::chacha20_poly1305_open(s.key[..], nonce, aad, ct_tag, out);
}

fn protect_record(tx: Session&, kind: u8, data: const u8[:], wire: u8[>..]&) -> bool {
    if !tx.live || tx.seq == 0xffffffffffffffff || data.len > 16384 { return false; }
    var nonce = tx.iv;
    for j in 8 { nonce[11 - j] ^= ((tx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
    var hdr: u8[5] = [23, 3, 3, (((data.len + 17) >> 8) & 0xff) as! u8, ((data.len + 17) & 0xff) as! u8];
    var content: u8[>..] = [];
    content.append(data);
    content.push(kind);
    let start = wire.len;
    wire.append(hdr[..]);
    if !aead_seal(tx, nonce[..], hdr[..], content[..], wire) {
        wire.resize(start);
        return false;
    }
    tx.seq += 1;
    return true;
}

fn decrypt_record(rx: Session&, wire: const u8[:], expected_kind: u8, out: u8[>..]&) -> bool {
    if !rx.live || wire.len < 22 || wire.len > 16645 || big(wire, 0, 3) != 0x170303 ||
       big(wire, 3, 2) != wire.len - 5 || rx.seq == 0xffffffffffffffff {
        return false;
    }
    var nonce = rx.iv;
    for j in 8 { nonce[11 - j] ^= ((rx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
    var clear: u8[>..] = [];
    if !aead_open(rx, nonce[..], wire[..5], wire[5..], clear) { return false; }
    var n = clear.len;
    while n > 0 && clear[n - 1] == 0 { n -= 1; }
    if n == 0 || clear[n - 1] != expected_kind || n > 16385 { return false; }
    out.append(clear[..n - 1]);
    rx.seq += 1;
    return true;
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
    } else if n < 16777216 {
        out.push(0x83);
        out.push(((n >> 16) & 0xff) as! u8);
        out.push(((n >> 8) & 0xff) as! u8);
        out.push((n & 0xff) as! u8);
    } else {
        out.push(0x84);
        out.push(((n >> 24) & 0xff) as! u8);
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

// Creates a DER-encoded X.509v3 P-256 certificate signed by `signer_sec1` (121-byte SEC1 key).
fn x509_create_cert_p256(subject_cn: const u8[:], subject_org: const u8[:],
                         issuer_cn: const u8[:], issuer_org: const u8[:],
                         subject_pub65: const u8[:], signer_sec1: const u8[:],
                         is_ca: bool, not_before_unix: i64, not_after_unix: i64,
                         der_out: u8[>..]&) -> bool {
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
    var nb: u8[>..] = [];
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
    // Optional [3] BasicConstraints extension for CA
    if is_ca {
        let bc_ext: u8[21] = [0xa3, 19, 48, 17, 48, 15, 6, 3, 85, 29, 19, 1, 1, 0xff, 4, 5, 48, 3, 1, 1, 0xff];
        tbs_body.append(bc_ext[..]);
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

struct X509Meta {
    issuer_first:  i64  = 0,
    issuer_end:    i64  = 0,
    subject_first: i64  = 0,
    subject_end:   i64  = 0,
    not_before:    i64  = 0,
    not_after:     i64  = 0,
    is_ca:         bool = false,
    has_san:       bool = false,
}

fn x509_dec2(s: const u8[:], off: i64) -> i64 {
    let a = s[off]; let b = s[off + 1];
    if a < '0' || a > '9' || b < '0' || b > '9' { return -1; }
    return (a - '0') * 10 + (b - '0');
}

fn x509_parse_time(der: const u8[:], parent: DerSpan&, unix_out: i64&) -> bool {
    if parent.pos >= parent.end { return false; }
    let tag = der[parent.pos];
    var sp = DerSpan { .. };
    if (tag != 23 && tag != 24) || !der_tlv(der, parent, tag, sp) { return false; }
    let s = der[sp.first..sp.end];
    var year: i64 = 0;
    var off: i64 = 0;
    if tag == 23 {
        if s.len != 13 || s[12] != 'Z' { return false; }
        let yy = x509_dec2(s, 0);
        if yy < 0 { return false; }
        year = if yy >= 50 { 1900 + yy } else { 2000 + yy };
        off = 2;
    } else {
        if s.len != 15 || s[14] != 'Z' { return false; }
        let y0 = x509_dec2(s, 0); let y1 = x509_dec2(s, 2);
        if y0 < 0 || y1 < 0 { return false; }
        year = y0 * 100 + y1;
        off = 4;
    }
    let mon = x509_dec2(s, off);
    let day = x509_dec2(s, off + 2);
    let hour = x509_dec2(s, off + 4);
    let min = x509_dec2(s, off + 6);
    let sec = x509_dec2(s, off + 8);
    if mon < 1 || mon > 12 || hour < 0 || hour > 23 || min < 0 || min > 59 || sec < 0 || sec > 59 { return false; }
    let dim = time::days_in_month(year as! i32, mon as! u8) as i64;
    if day < 1 || day > dim { return false; }
    unix_out = time::utc_to_unix(time::UtcDateTime {
        year: year as! i32, month: mon as! u8, day: day as! u8,
        hour: hour as! u8, minute: min as! u8, second: sec as! u8,
    });
    return true;
}

fn x509_eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        var ca = a[i]; var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    return true;
}

fn x509_dns_match(pattern: const u8[:], host: const u8[:]) -> bool {
    if pattern.len == 0 || host.len == 0 { return false; }
    if x509_eq_ascii_ci(pattern, host) { return true; }
    if pattern.len > 2 && pattern[0] == '*' && pattern[1] == '.' {
        let suffix = pattern[1..]; // ".example.com"
        if host.len > suffix.len {
            let dot = host.len - suffix.len;
            if x509_eq_ascii_ci(host[dot..], suffix) {
                // Single-label wildcard: no '.' in the matched prefix.
                for i in dot { if host[i] == '.' { return false; } }
                return true;
            }
        }
    }
    return false;
}

fn x509_host_matches(host: const u8[:], cn: const u8[:], meta: const X509Meta&, san_nul: const u8[:]) -> bool {
    if host.len == 0 { return true; }
    if meta.has_san {
        var p: i64 = 0;
        while p < san_nul.len {
            var e = p;
            while e < san_nul.len && san_nul[e] != 0 { e += 1; }
            if x509_dns_match(san_nul[p..e], host) { return true; }
            p = e + 1;
        }
        return false;
    }
    return x509_dns_match(cn, host);
}

fn x509_parse_p256_full(der: const u8[:], tbs_start: i64&, tbs_end: i64&,
                        sig_out: u8[>..]&, pub_out: u8[>..]&, serial_hex: u8[>..]&,
                        cn_out: u8[>..]&, org_out: u8[>..]&, meta: X509Meta&, san_nul: u8[>..]&) -> bool {
    meta = X509Meta { .. };
    san_nul.clear();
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
    if outer.pos != outer.end { return false; }
    if sigbit.end - sigbit.first < 9 || der[sigbit.first] != 0 { return false; }
    let want_sigalg: u8[10] = [6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2];
    if der[sigalg.first..sigalg.end] != want_sigalg[..] { return false; }
    tbs_start = t0;
    tbs_end = tbs.end;
    sig_out.clear();
    sig_out.append(der[sigbit.first + 1..sigbit.end]);

    var part = DerSpan { .. };
    if tbs.pos < tbs.end && der[tbs.pos] == 160 {
        if !der_tlv(der, tbs, 160, part) { return false; }
    }
    var ser = DerSpan { .. };
    var tbs_sigalg = DerSpan { .. };
    var issuer = DerSpan { .. };
    var validity = DerSpan { .. };
    var subject = DerSpan { .. };
    var spki = DerSpan { .. };
    if !der_tlv(der, tbs, 2, ser) { return false; }
    if !der_tlv(der, tbs, 48, tbs_sigalg) { return false; }
    if der[tbs_sigalg.first..tbs_sigalg.end] != want_sigalg[..] { return false; }
    let iss_t0 = tbs.pos;
    if !der_tlv(der, tbs, 48, issuer) { return false; }
    meta.issuer_first = iss_t0;
    meta.issuer_end = issuer.end;
    if !der_tlv(der, tbs, 48, validity) { return false; }
    if !x509_parse_time(der, validity, meta.not_before) ||
       !x509_parse_time(der, validity, meta.not_after) || validity.pos != validity.end {
        return false;
    }
    let sub_t0 = tbs.pos;
    if !der_tlv(der, tbs, 48, subject) { return false; }
    meta.subject_first = sub_t0;
    meta.subject_end = subject.end;
    if !der_tlv(der, tbs, 48, spki) { return false; }

    serial_hex.clear();
    hex::encode(serial_hex, der[ser.first..ser.end]);

    var spki_alg = DerSpan { .. };
    var spki_key = DerSpan { .. };
    if !der_tlv(der, spki, 48, spki_alg) || !der_tlv(der, spki, 3, spki_key) || spki.pos != spki.end {
        return false;
    }
    let want_ec_alg: u8[19] = [6, 7, 0x2a, 0x86, 0x48, 0xce, 0x3d, 2, 1, 6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7];
    if der[spki_alg.first..spki_alg.end] != want_ec_alg[..] { return false; }
    if spki_key.end - spki_key.first != 66 || der[spki_key.first] != 0 || der[spki_key.first + 1] != 4 {
        return false;
    }
    pub_out.clear();
    pub_out.append(der[spki_key.first + 1..spki_key.end]);

    // Optional issuerUniqueID [1], subjectUniqueID [2], extensions [3].
    if tbs.pos < tbs.end && der[tbs.pos] == 0x81 { if !der_tlv(der, tbs, 0x81, part) { return false; } }
    if tbs.pos < tbs.end && der[tbs.pos] == 0x82 { if !der_tlv(der, tbs, 0x82, part) { return false; } }
    if tbs.pos < tbs.end && der[tbs.pos] == 0xa3 {
        var exts_wrap = DerSpan { .. };
        var exts = DerSpan { .. };
        if !der_tlv(der, tbs, 0xa3, exts_wrap) || !der_tlv(der, exts_wrap, 48, exts) || exts_wrap.pos != exts_wrap.end {
            return false;
        }
        let oid_bc: u8[3] = [85, 29, 19];
        let oid_san: u8[3] = [85, 29, 17];
        while exts.pos < exts.end {
            var ext = DerSpan { .. };
            var oid = DerSpan { .. };
            if !der_tlv(der, exts, 48, ext) || !der_tlv(der, ext, 6, oid) { return false; }
            if ext.pos < ext.end && der[ext.pos] == 1 {
                var crit = DerSpan { .. };
                if !der_tlv(der, ext, 1, crit) { return false; }
            }
            var ev = DerSpan { .. };
            if !der_tlv(der, ext, 4, ev) || ext.pos != ext.end { return false; }
            if der[oid.first..oid.end] == oid_bc[..] {
                var bc_seq = DerSpan { .. };
                if !der_tlv(der, ev, 48, bc_seq) { return false; }
                if bc_seq.pos < bc_seq.end && der[bc_seq.pos] == 1 {
                    var ca_b = DerSpan { .. };
                    if !der_tlv(der, bc_seq, 1, ca_b) { return false; }
                    if ca_b.end - ca_b.first == 1 && der[ca_b.first] != 0 { meta.is_ca = true; }
                }
            } else if der[oid.first..oid.end] == oid_san[..] {
                var san_seq = DerSpan { .. };
                if !der_tlv(der, ev, 48, san_seq) { return false; }
                meta.has_san = true;
                while san_seq.pos < san_seq.end {
                    let gtag = der[san_seq.pos];
                    var gn = DerSpan { .. };
                    if !der_tlv(der, san_seq, gtag, gn) { return false; }
                    if gtag == 0x82 { // dNSName
                        san_nul.append(der[gn.first..gn.end]);
                        san_nul.push(0);
                    }
                }
            }
        }
    }
    if tbs.pos != tbs.end { return false; }

    cn_out.clear();
    org_out.clear();
    let oid_cn: u8[3] = [85, 4, 3];
    let oid_o: u8[3] = [85, 4, 10];
    while subject.pos < subject.end {
        var rdn = DerSpan { .. };
        if !der_tlv(der, subject, 49, rdn) { break; }
        while rdn.pos < rdn.end {
            var atv = DerSpan { .. };
            if !der_tlv(der, rdn, 48, atv) { break; }
            var oid = DerSpan { .. };
            if !der_tlv(der, atv, 6, oid) { break; }
            if atv.pos + 2 > atv.end { break; }
            let vtag = der[atv.pos];
            var val = DerSpan { .. };
            if !der_tlv(der, atv, vtag, val) { break; }
            if der[oid.first..oid.end] == oid_cn[..] && cn_out.len == 0 {
                cn_out.append(der[val.first..val.end]);
            } else if der[oid.first..oid.end] == oid_o[..] && org_out.len == 0 {
                org_out.append(der[val.first..val.end]);
            }
        }
    }
    return true;
}

fn x509_parse_p256(der: const u8[:], tbs_start: i64&, tbs_end: i64&,
                   sig_out: u8[>..]&, pub_out: u8[>..]&, serial_hex: u8[>..]&,
                   cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    var meta = X509Meta { .. };
    var san: u8[>..] = [];
    return x509_parse_p256_full(der, tbs_start, tbs_end, sig_out, pub_out, serial_hex, cn_out, org_out, meta, san);
}

fn x509_verify_signed_by_ca_host(leaf_der: const u8[:], ca_der: const u8[:], host: const u8[:],
                                 leaf_pub_out: u8[>..]&, cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    var ca_t0: i64 = 0; var ca_t1: i64 = 0;
    var ca_sig: u8[>..] = []; var ca_pub: u8[>..] = []; var ca_ser: u8[>..] = [];
    var ca_cn: u8[>..] = []; var ca_org: u8[>..] = [];
    var ca_meta = X509Meta { .. }; var ca_san: u8[>..] = [];
    if !x509_parse_p256_full(ca_der, ca_t0, ca_t1, ca_sig, ca_pub, ca_ser, ca_cn, ca_org, ca_meta, ca_san) {
        return false;
    }
    if !ca_meta.is_ca { return false; }

    var lf_t0: i64 = 0; var lf_t1: i64 = 0;
    var lf_sig: u8[>..] = []; var lf_ser: u8[>..] = [];
    var lf_meta = X509Meta { .. }; var lf_san: u8[>..] = [];
    if !x509_parse_p256_full(leaf_der, lf_t0, lf_t1, lf_sig, leaf_pub_out, lf_ser, cn_out, org_out, lf_meta, lf_san) {
        return false;
    }
    // Check issuer matches CA subject, validity period covers current UTC time, and optional host match.
    if leaf_der[lf_meta.issuer_first..lf_meta.issuer_end] != ca_der[ca_meta.subject_first..ca_meta.subject_end] {
        return false;
    }
    let now = time::now_unix();
    if now < ca_meta.not_before || now > ca_meta.not_after || now < lf_meta.not_before || now > lf_meta.not_after {
        return false;
    }
    if host.len > 0 && !x509_host_matches(host, cn_out[..], lf_meta, lf_san[..]) {
        return false;
    }
    return crypto::p256_verify_der(ca_pub[..], leaf_der[lf_t0..lf_t1], lf_sig[..]);
}

fn x509_verify_signed_by_ca(leaf_der: const u8[:], ca_der: const u8[:],
                            leaf_pub_out: u8[>..]&, cn_out: u8[>..]&, org_out: u8[>..]&) -> bool {
    return x509_verify_signed_by_ca_host(leaf_der, ca_der, "", leaf_pub_out, cn_out, org_out);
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

async fn receive_record_async(fd: i64, wire: u8[>..]&, timeout_ms: i32) -> bool {
    wire.clear();
    while wire.len < 5 {
        let n = await net::read_async(fd, wire, 5 - wire.len, timeout_ms);
        if n <= 0 { return false; }
    }
    let end = 5 + big(wire, 3, 2);
    if end <= 5 || end > 16645 || wire[1] != 3 { return false; }
    while wire.len < end {
        let n = await net::read_async(fd, wire, end - wire.len, timeout_ms);
        if n <= 0 { return false; }
    }
    return true;
}

fn send(fd: i64, ch: Channel&, data: const u8[:]) -> bool {
    var off: i64 = 0;
    var packet: u8[>..] = [];
    while off < data.len {
        let chunk = if data.len - off > 16384 { 16384 } else { data.len - off };
        if !protect_record(ch.tx, 23, data[off..off + chunk], packet) { reset(ch); return false; }
        off += chunk;
    }
    if packet.len > 0 && !net::write_all(fd, packet[..]) { reset(ch); return false; }
    return true;
}

fn receive(fd: i64, ch: Channel&, out: u8[>..]&) -> bool {
    var packet: u8[>..] = [];
    for _ in 32 {
        if !ch.rx.live { return false; }
        if !receive_record_sync(fd, packet) { reset(ch); return false; }
        if packet[0] == 21 { reset(ch); return false; }
        if packet[0] != 23 || packet[1] != 3 || packet[2] != 3 || packet.len < 22 || big(packet, 3, 2) != packet.len - 5 {
            reset(ch);
            return false;
        }
        if ch.rx.seq == 0xffffffffffffffff { reset(ch); return false; }
        var nonce = ch.rx.iv;
        for j in 8 { nonce[11 - j] ^= ((ch.rx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
        var clear: u8[>..] = [];
        if !aead_open(ch.rx, nonce[..], packet[..5], packet[5..], clear) { reset(ch); return false; }
        var n = clear.len;
        while n > 0 && clear[n - 1] == 0 { n -= 1; }
        if n == 0 || n > 16385 { reset(ch); return false; }
        let kind = clear[n - 1];
        ch.rx.seq += 1;
        if kind == 23 {
            if n == 1 { continue; }
            out.append(clear[..n - 1]);
            return true;
        }
        if kind == 22 && n > 1 && clear[0] != 24 { continue; }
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
    var off: i64 = 0;
    var packet: u8[>..] = [];
    while off < data.len {
        let chunk = if data.len - off > 16384 { 16384 } else { data.len - off };
        if !protect_record(ch.tx, 23, data[off..off + chunk], packet) { reset(ch); return false; }
        off += chunk;
    }
    if packet.len > 0 && !(await net::write_all_async(fd, packet[..], timeout_ms)) { reset(ch); return false; }
    return true;
}

async fn receive_async(fd: i64, ch: Channel&, out: u8[>..]&, timeout_ms: i32 = 10000) -> bool {
    var packet: u8[>..] = [];
    for _ in 32 {
        if !ch.rx.live { return false; }
        if !(await receive_record_async(fd, packet, timeout_ms)) { reset(ch); return false; }
        if packet[0] == 21 { reset(ch); return false; }
        if packet[0] != 23 || packet[1] != 3 || packet[2] != 3 || packet.len < 22 || big(packet, 3, 2) != packet.len - 5 {
            reset(ch);
            return false;
        }
        if ch.rx.seq == 0xffffffffffffffff { reset(ch); return false; }
        var nonce = ch.rx.iv;
        for j in 8 { nonce[11 - j] ^= ((ch.rx.seq >> ((8 * j) as u64)) & 0xff) as! u8; }
        var clear: u8[>..] = [];
        if !aead_open(ch.rx, nonce[..], packet[..5], packet[5..], clear) { reset(ch); return false; }
        var n = clear.len;
        while n > 0 && clear[n - 1] == 0 { n -= 1; }
        if n == 0 || n > 16385 { reset(ch); return false; }
        let kind = clear[n - 1];
        ch.rx.seq += 1;
        if kind == 23 {
            if n == 1 { continue; }
            out.append(clear[..n - 1]);
            return true;
        }
        if kind == 22 && n > 1 && clear[0] != 24 { continue; }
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

// ============================================================================
// RFC 8446 TLS 1.3 Handshake (Dual Cipher Suites 0x1301 + 0x1303 & mTLS)
// ============================================================================

fn parse_client_hello(ch: const u8[:], sid_out: u8[>..]&, peer_x25519: u8[:],
                      selected_cipher: u16&, want_http11: bool&) -> bool {
    if ch.len < 42 || ch[0] != 1 || peer_x25519.len != 32 { return false; }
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
    off += 1 + comp_len;
    if off + 2 > ch.len { return false; }
    let ext_len = big(ch, off, 2);
    off += 2;
    let ext_end = off + ext_len;
    if ext_end > ch.len { return false; }

    var has_tls13 = false;
    var has_x25519 = false;
    want_http11 = false;
    while off + 4 <= ext_end {
        let etype = big(ch, off, 2);
        let elen = big(ch, off + 2, 2);
        off += 4;
        if off + elen > ext_end { return false; }
        if etype == 0x002b && elen >= 3 {
            let vlen = ch[off] as i64;
            var vi: i64 = 0;
            while vi + 2 <= vlen && off + 1 + vi + 2 <= off + elen {
                if big(ch, off + 1 + vi, 2) == 0x0304 { has_tls13 = true; break; }
                vi += 2;
            }
        } else if etype == 0x0033 && elen >= 2 {
            let ks_len = big(ch, off, 2);
            var ko = off + 2;
            let ks_end = off + 2 + ks_len;
            while ko + 4 <= ks_end && ko + 4 <= off + elen {
                let grp = big(ch, ko, 2);
                let klen = big(ch, ko + 2, 2);
                ko += 4;
                if ko + klen > off + elen { break; }
                if grp == 0x001d && klen == 32 {
                    for i in 32 { peer_x25519[i] = ch[ko + i]; }
                    has_x25519 = true;
                }
                ko += klen;
            }
        } else if etype == 0x0010 && elen >= 2 {
            let alen = big(ch, off, 2);
            var ao = off + 2;
            let aend = off + 2 + alen;
            while ao + 1 <= aend && ao + 1 <= off + elen {
                let plen = ch[ao] as i64;
                ao += 1;
                if ao + plen > off + elen { break; }
                if ch[ao..ao + plen] == "http/1.1" { want_http11 = true; }
                ao += plen;
            }
        }
        off += elen;
    }
    return has_tls13 && has_x25519;
}

// Pure-K RFC 8446 TLS 1.3 Server Handshake (0x1303 + 0x1301, X25519, ECDSA P-256, optional mTLS).
async fn server_handshake_async(fd: i64, srv_cert_der: const u8[:], srv_sec1_key: const u8[:],
                                ca_cert_der: const u8[:], ch: Channel&,
                                client_cn: u8[>..]&, client_org: u8[>..]&, timeout_ms: i32 = 10000) -> bool {
    reset(ch);
    if srv_cert_der.len < 64 || srv_sec1_key.len != 121 { return false; }

    var rec: u8[>..] = [];
    if !(await receive_record_async(fd, rec, timeout_ms)) || rec[0] != 22 { return false; }
    var ch_msg: u8[>..] = [];
    ch_msg.append(rec[5..]);
    if ch_msg.len < 4 || ch_msg[0] != 1 { return false; }
    let ch_total = 4 + big(ch_msg, 1, 3);
    if ch_total < 42 || ch_total > 65536 { return false; }
    let hs_deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    var ch_recs: i64 = 1;
    while ch_msg.len < ch_total {
        if ch_recs >= 16 { return false; }
        var rem_ms = timeout_ms;
        if timeout_ms > 0 {
            let rem_ns = hs_deadline - clock_ns();
            if rem_ns <= 0 { return false; }
            rem_ms = ((rem_ns + 999999) / 1000000) as! i32;
        }
        if !(await receive_record_async(fd, rec, rem_ms)) || rec[0] != 22 { return false; }
        ch_msg.append(rec[5..]);
        ch_recs += 1;
    }
    if ch_msg.len != ch_total { return false; }

    var sid: u8[>..] = [];
    var peer_pub: u8[32] = [0; 32];
    var cipher: u16 = 0;
    var want_http11 = false;
    if !parse_client_hello(ch_msg[..], sid, peer_pub[..], cipher, want_http11) { return false; }

    var ent: u8[64] = [0; 64];
    if !random_bytes(ent[..]) { return false; }
    var srv_pub: u8[32] = [0; 32];
    var shared: u8[32] = [0; 32];
    let xok = crypto::x25519_public(ent[32..], srv_pub[..]) && crypto::x25519(ent[32..], peer_pub[..], shared[..]);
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
    put16(sh_body, 46);
    put16(sh_body, 0x002b); put16(sh_body, 2); put16(sh_body, 0x0304);
    put16(sh_body, 0x0033); put16(sh_body, 36); put16(sh_body, 0x001d); put16(sh_body, 32);
    sh_body.append(srv_pub[..]);

    var sh: u8[>..] = [];
    sh.push(2);
    put24(sh, sh_body.len);
    sh.append(sh_body[..]);

    var out_wire: u8[>..] = [];
    out_wire.push(22); put16(out_wire, 0x0303); put16(out_wire, sh.len);
    out_wire.append(sh[..]);
    if sid.len > 0 {
        let ccs: u8[6] = [20, 3, 3, 0, 1, 1];
        out_wire.append(ccs[..]);
    }

    var tr = crypto::sha256_init();
    crypto::sha256_update(tr, ch_msg[..]);
    crypto::sha256_update(tr, sh[..]);

    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    var early = crypto::hmac_sha256(zeros[..], zeros[..]);
    var salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    secure_zero(early[..]);
    var hand = crypto::hmac_sha256(salt[..], shared[..]);
    secure_zero(salt[..]);
    secure_zero(shared[..]);
    var tr_hh = tr;
    let hh = crypto::sha256_final(tr_hh);
    var s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    var c_hs = crypto::hkdf_expand_label(hand[..], "c hs traffic", hh[..], 32);
    defer secure_zero(s_hs[..]);
    defer secure_zero(c_hs[..]);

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
        // Advertise only ecdsa_secp256r1_sha256 (0x0403), the implemented scheme.
        let cr: u8[15] = [13, 0, 0, 11, 0, 0, 8, 0, 13, 0, 4, 0, 2, 4, 3];
        sflight.append(cr[..]);
    }
    // Certificate
    let entry_total = 3 + srv_cert_der.len + 2;
    sflight.push(11);
    put24(sflight, 1 + 3 + entry_total);
    sflight.push(0);
    put24(sflight, entry_total);
    put24(sflight, srv_cert_der.len);
    sflight.append(srv_cert_der);
    put16(sflight, 0);

    // CertificateVerify (0x0403)
    crypto::sha256_update(tr, sflight[..]);
    var tr_cv = tr;
    let cv_hash = crypto::sha256_final(tr_cv);
    var signed_srv: u8[>..] = [];
    for _ in 64 { signed_srv.push(32); }
    signed_srv.append("TLS 1.3, server CertificateVerify");
    signed_srv.push(0);
    signed_srv.append(cv_hash[..]);
    var sig_srv: u8[>..] = [];
    if !crypto::p256_sign_der(srv_sec1_key[7..39], srv_sec1_key[56..121], signed_srv[..], sig_srv) {
        close_session(hs_tx); close_session(hs_rx); secure_zero(hand[..]);
        return false;
    }
    let cv_off = sflight.len;
    sflight.push(15);
    put24(sflight, 4 + sig_srv.len);
    put16(sflight, 0x0403);
    put16(sflight, sig_srv.len);
    sflight.append(sig_srv[..]);
    crypto::sha256_update(tr, sflight[cv_off..]);

    // Server Finished
    var fin_key = crypto::hkdf_expand_label(s_hs[..], "finished", "", 32);
    var tr_fin = tr;
    let srv_fin_hash = crypto::sha256_final(tr_fin);
    let srv_vd = crypto::hmac_sha256(fin_key[..], srv_fin_hash[..]);
    secure_zero(fin_key[..]);
    let fin_off = sflight.len;
    sflight.push(20);
    put24(sflight, 32);
    sflight.append(srv_vd[..]);
    crypto::sha256_update(tr, sflight[fin_off..]);

    var soff: i64 = 0;
    while soff < sflight.len {
        let take = if sflight.len - soff > 16384 { 16384 } else { sflight.len - soff };
        if !protect_record(hs_tx, 22, sflight[soff..soff + take], out_wire) {
            close_session(hs_tx); close_session(hs_rx); secure_zero(hand[..]);
            return false;
        }
        soff += take;
    }
    if !(await net::write_all_async(fd, out_wire[..], timeout_ms)) {
        close_session(hs_tx); close_session(hs_rx); secure_zero(hand[..]);
        return false;
    }

    var tr_srv = tr;
    let full_srv = crypto::sha256_final(tr_srv);
    var master_salt = crypto::hkdf_expand_label(hand[..], "derived", empty_h[..], 32);
    var master = crypto::hmac_sha256(master_salt[..], zeros[..]);
    secure_zero(master_salt[..]);
    secure_zero(hand[..]);
    var s_ap = crypto::hkdf_expand_label(master[..], "s ap traffic", full_srv[..], 32);
    var c_ap = crypto::hkdf_expand_label(master[..], "c ap traffic", full_srv[..], 32);
    secure_zero(master[..]);
    defer secure_zero(s_ap[..]);
    defer secure_zero(c_ap[..]);

    // Client handshake flight
    var cplain: u8[>..] = [];
    var cpos: i64 = 0;
    var got_cert = !want_mtls;
    var got_cv = !want_mtls;
    var cli_pub: u8[>..] = [];
    var cand_cn: u8[>..] = [];
    var cand_org: u8[>..] = [];
    var mtls_ok = false;

    for _ in 32 {
        if !(await receive_record_async(fd, rec, timeout_ms)) { break; }
        if rec[0] == 20 { continue; }
        if rec[0] != 23 { break; }
        if !decrypt_record(hs_rx, rec[..], 22, cplain) { break; }

        while cpos + 4 <= cplain.len {
            let mtype = cplain[cpos];
            let mlen = big(cplain, cpos + 1, 3);
            if cpos + 4 + mlen > cplain.len { break; }
            let msg = cplain[cpos..cpos + 4 + mlen];
            cpos += 4 + mlen;

            if !got_cert {
                if mtype != 11 || mlen < 4 { close_session(hs_tx); close_session(hs_rx); return false; }
                let ctx_len = msg[4] as i64;
                if ctx_len != 0 || 5 + ctx_len + 3 > msg.len { close_session(hs_tx); close_session(hs_rx); return false; }
                let clist_len = big(msg, 5 + ctx_len, 3);
                // When mTLS is required (ca_cert_der non-empty), reject an empty client Certificate.
                if clist_len == 0 || 5 + ctx_len + 3 + clist_len != msg.len {
                    close_session(hs_tx); close_session(hs_rx); return false;
                }
                let e_off = 5 + ctx_len + 3;
                if e_off + 3 > msg.len { close_session(hs_tx); close_session(hs_rx); return false; }
                let cert_len = big(msg, e_off, 3);
                if cert_len == 0 || e_off + 3 + cert_len + 2 > msg.len {
                    close_session(hs_tx); close_session(hs_rx); return false;
                }
                let cli_der = msg[e_off + 3..e_off + 3 + cert_len];
                if !x509_verify_signed_by_ca(cli_der, ca_cert_der, cli_pub, cand_cn, cand_org) {
                    close_session(hs_tx); close_session(hs_rx); return false;
                }
                crypto::sha256_update(tr, msg);
                got_cert = true;
            } else if !got_cv {
                if mtype != 15 || mlen < 6 { close_session(hs_tx); close_session(hs_rx); return false; }
                let scheme = big(msg, 4, 2);
                let slen = big(msg, 6, 2);
                if scheme != 0x0403 || 8 + slen != msg.len { close_session(hs_tx); close_session(hs_rx); return false; }
                var tr_ccv = tr;
                let cv_h = crypto::sha256_final(tr_ccv);
                var signed_cli: u8[>..] = [];
                for _ in 64 { signed_cli.push(32); }
                signed_cli.append("TLS 1.3, client CertificateVerify");
                signed_cli.push(0);
                signed_cli.append(cv_h[..]);
                if !crypto::p256_verify_der(cli_pub[..], signed_cli[..], msg[8..8 + slen]) {
                    close_session(hs_tx); close_session(hs_rx); return false;
                }
                crypto::sha256_update(tr, msg);
                got_cv = true;
                mtls_ok = true;
            } else {
                if mtype != 20 || mlen != 32 || cpos != cplain.len { close_session(hs_tx); close_session(hs_rx); return false; }
                var c_fin_key = crypto::hkdf_expand_label(c_hs[..], "finished", "", 32);
                var tr_cfin = tr;
                let c_fin_h = crypto::sha256_final(tr_cfin);
                let exp_vd = crypto::hmac_sha256(c_fin_key[..], c_fin_h[..]);
                secure_zero(c_fin_key[..]);
                if !ct_eq(exp_vd[..], msg[4..36]) { close_session(hs_tx); close_session(hs_rx); return false; }
                close_session(hs_tx);
                close_session(hs_rx);
                install_session(ch.tx, s_ap[..], cipher);
                install_session(ch.rx, c_ap[..], cipher);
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
    return false;
}

fn build_client_hello(host: const u8[:], random: const u8[:], pub_x25519: const u8[:],
                      prefer_cipher: u16, out: u8[>..]&) -> bool {
    if random.len != 32 || pub_x25519.len != 32 || host.len > 253 { return false; }
    var ext: u8[>..] = [];
    if host.len > 0 {
        put16(ext, 0);
        put16(ext, host.len + 5);
        put16(ext, host.len + 3);
        ext.push(0);
        put16(ext, host.len);
        ext.append(host);
    }
    // Advertise only ecdsa_secp256r1_sha256 (0x0403), the implemented signature scheme.
    let offers: u8[33] = [0, 43, 0, 3, 2, 3, 4, 0, 10, 0, 4, 0, 2, 0, 29, 0, 13, 0, 4, 0, 2, 4, 3, 0, 51, 0, 38, 0, 36, 0, 29, 0, 32];
    ext.append(offers[..]);
    ext.append(pub_x25519);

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

fn parse_server_hello(sh: const u8[:], peer_x25519: u8[:], cipher_out: u16&) -> bool {
    if sh.len < 44 || sh[0] != 2 || peer_x25519.len != 32 { return false; }
    if 4 + big(sh, 1, 3) != sh.len { return false; }
    var off: i64 = 38;
    let sid_len = sh[off] as i64;
    if sid_len != 0 { return false; }
    off += 1 + sid_len;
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
    while off + 4 <= ext_end {
        let et = big(sh, off, 2);
        let el = big(sh, off + 2, 2);
        off += 4;
        if off + el > ext_end { return false; }
        if et == 0x002b && el == 2 && big(sh, off, 2) == 0x0304 { has_v = true; }
        else if et == 0x0033 && el == 36 && big(sh, off, 2) == 0x001d && big(sh, off + 2, 2) == 32 {
            for i in 32 { peer_x25519[i] = sh[off + 4 + i]; }
            has_ks = true;
        }
        off += el;
    }
    return has_v && has_ks;
}

// Pure-K RFC 8446 TLS 1.3 Async Client Handshake (supports 0x1301 + 0x1303 and optional mTLS).
async fn client_handshake_async(fd: i64, host: const u8[:], ca_cert_der: const u8[:], ch: Channel&,
                                client_cert_der: const u8[:] = "", client_sec1_key: const u8[:] = "",
                                prefer_cipher: u16 = 0, timeout_ms: i32 = 10000) -> bool {
    reset(ch);
    var ent: u8[64] = [0; 64];
    if fd <= 0 || !random_bytes(ent[..]) { return false; }
    var cli_pub: u8[32] = [0; 32];
    var hello: u8[>..] = [];
    if !crypto::x25519_public(ent[32..], cli_pub[..]) ||
       !build_client_hello(host, ent[..32], cli_pub[..], prefer_cipher, hello) {
        secure_zero(ent[..]);
        return false;
    }

    var pkt: u8[>..] = [];
    pkt.push(22); put16(pkt, 0x0301); put16(pkt, hello.len);
    pkt.append(hello[..]);
    if !(await net::write_all_async(fd, pkt[..], timeout_ms)) { secure_zero(ent[..]); return false; }

    if !(await receive_record_async(fd, pkt, timeout_ms)) || pkt[0] != 22 { secure_zero(ent[..]); return false; }
    var srv_pub: u8[32] = [0; 32];
    var cipher: u16 = 0;
    if !parse_server_hello(pkt[5..], srv_pub[..], cipher) { secure_zero(ent[..]); return false; }
    if prefer_cipher != 0 && cipher != prefer_cipher { secure_zero(ent[..]); return false; }
    var shared: u8[32] = [0; 32];
    let xok = crypto::x25519(ent[32..], srv_pub[..], shared[..]);
    secure_zero(ent[..]);
    if !xok { return false; }

    var tr = crypto::sha256_init();
    crypto::sha256_update(tr, hello[..]);
    crypto::sha256_update(tr, pkt[5..]);

    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    var early = crypto::hmac_sha256(zeros[..], zeros[..]);
    var salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    secure_zero(early[..]);
    var hand = crypto::hmac_sha256(salt[..], shared[..]);
    secure_zero(salt[..]);
    secure_zero(shared[..]);
    var tr_hh = tr;
    let hh = crypto::sha256_final(tr_hh);
    var s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    var c_hs = crypto::hkdf_expand_label(hand[..], "c hs traffic", hh[..], 32);
    defer secure_zero(s_hs[..]);
    defer secure_zero(c_hs[..]);

    var hs_rx = Session { .. };
    var hs_tx = Session { .. };
    install_session(hs_rx, s_hs[..], cipher);
    install_session(hs_tx, c_hs[..], cipher);

    var plain: u8[>..] = [];
    var pos: i64 = 0;
    var got_ee = false;
    var got_cert = false;
    var got_cv = false;
    var saw_cert_req = false;
    var cert_req_ctx: u8[>..] = [];
    var srv_cert_pub: u8[>..] = [];

    for _ in 32 {
        if !(await receive_record_async(fd, pkt, timeout_ms)) { break; }
        if pkt[0] == 20 { continue; }
        if pkt[0] != 23 { break; }
        if !decrypt_record(hs_rx, pkt[..], 22, plain) { break; }

        while pos + 4 <= plain.len {
            let mtype = plain[pos];
            let mlen = big(plain, pos + 1, 3);
            if pos + 4 + mlen > plain.len { break; }
            let msg = plain[pos..pos + 4 + mlen];
            pos += 4 + mlen;

            if !got_ee {
                if mtype != 8 { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                crypto::sha256_update(tr, msg);
                got_ee = true;
            } else if !got_cert && !saw_cert_req && mtype == 13 {
                if mlen < 1 { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                let ctx_l = msg[4] as i64;
                if 5 + ctx_l > msg.len { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                cert_req_ctx.clear();
                cert_req_ctx.append(msg[5..5 + ctx_l]);
                saw_cert_req = true;
                crypto::sha256_update(tr, msg);
            } else if !got_cert {
                if mtype != 11 || mlen < 7 { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                let ctx_l = msg[4] as i64;
                if 5 + ctx_l + 3 > msg.len { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                let clist_len = big(msg, 5 + ctx_l, 3);
                if clist_len == 0 || 5 + ctx_l + 3 + clist_len != msg.len {
                    close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false;
                }
                let elen_off = 5 + ctx_l + 3;
                if elen_off + 3 > msg.len { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                let clen = big(msg, elen_off, 3);
                if clen == 0 || elen_off + 3 + clen + 2 > msg.len {
                    close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false;
                }
                let srv_der = msg[elen_off + 3..elen_off + 3 + clen];
                var scn: u8[>..] = []; var sorg: u8[>..] = [];
                if ca_cert_der.len > 0 {
                    if !x509_verify_signed_by_ca_host(srv_der, ca_cert_der, host, srv_cert_pub, scn, sorg) {
                        close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false;
                    }
                } else {
                    var t0: i64 = 0; var t1: i64 = 0; var s1: u8[>..] = []; var s2: u8[>..] = [];
                    if !x509_parse_p256(srv_der, t0, t1, s1, srv_cert_pub, s2, scn, sorg) {
                        close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false;
                    }
                }
                crypto::sha256_update(tr, msg);
                got_cert = true;
            } else if !got_cv {
                if mtype != 15 || mlen < 6 { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                let scheme = big(msg, 4, 2);
                let slen = big(msg, 6, 2);
                if scheme != 0x0403 || 8 + slen != msg.len { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                var tr_scv = tr;
                let cv_h = crypto::sha256_final(tr_scv);
                var signed_srv: u8[>..] = [];
                for _ in 64 { signed_srv.push(32); }
                signed_srv.append("TLS 1.3, server CertificateVerify");
                signed_srv.push(0);
                signed_srv.append(cv_h[..]);
                if !crypto::p256_verify_der(srv_cert_pub[..], signed_srv[..], msg[8..8 + slen]) {
                    close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false;
                }
                crypto::sha256_update(tr, msg);
                got_cv = true;
            } else {
                if mtype != 20 || mlen != 32 || pos != plain.len { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                var s_fk = crypto::hkdf_expand_label(s_hs[..], "finished", "", 32);
                var tr_sfin = tr;
                let s_fh = crypto::sha256_final(tr_sfin);
                let exp_vd = crypto::hmac_sha256(s_fk[..], s_fh[..]);
                secure_zero(s_fk[..]);
                if !ct_eq(exp_vd[..], msg[4..36]) { close_session(hs_rx); close_session(hs_tx); secure_zero(hand[..]); return false; }
                crypto::sha256_update(tr, msg);

                var tr_full = tr;
                let full_srv = crypto::sha256_final(tr_full);
                var msalt = crypto::hkdf_expand_label(hand[..], "derived", empty_h[..], 32);
                var master = crypto::hmac_sha256(msalt[..], zeros[..]);
                secure_zero(msalt[..]);
                secure_zero(hand[..]);
                var c_ap = crypto::hkdf_expand_label(master[..], "c ap traffic", full_srv[..], 32);
                var s_ap = crypto::hkdf_expand_label(master[..], "s ap traffic", full_srv[..], 32);
                secure_zero(master[..]);
                defer secure_zero(c_ap[..]);
                defer secure_zero(s_ap[..]);

                var cflight: u8[>..] = [];
                if saw_cert_req {
                    if client_cert_der.len > 0 && client_sec1_key.len == 121 {
                        // Client Certificate
                        let cert_start = cflight.len;
                        let etot = 3 + client_cert_der.len + 2;
                        cflight.push(11);
                        put24(cflight, 1 + cert_req_ctx.len + 3 + etot);
                        cflight.push(cert_req_ctx.len as! u8);
                        cflight.append(cert_req_ctx[..]);
                        put24(cflight, etot);
                        put24(cflight, client_cert_der.len);
                        cflight.append(client_cert_der);
                        put16(cflight, 0);
                        crypto::sha256_update(tr, cflight[cert_start..]);

                        // Client CertificateVerify (0x0403)
                        var tr_ccv = tr;
                        let ccv_h = crypto::sha256_final(tr_ccv);
                        var signed_cli: u8[>..] = [];
                        for _ in 64 { signed_cli.push(32); }
                        signed_cli.append("TLS 1.3, client CertificateVerify");
                        signed_cli.push(0);
                        signed_cli.append(ccv_h[..]);
                        var sig_cli: u8[>..] = [];
                        if !crypto::p256_sign_der(client_sec1_key[7..39], client_sec1_key[56..121], signed_cli[..], sig_cli) {
                            close_session(hs_rx); close_session(hs_tx); return false;
                        }
                        let cv_start = cflight.len;
                        cflight.push(15);
                        put24(cflight, 4 + sig_cli.len);
                        put16(cflight, 0x0403);
                        put16(cflight, sig_cli.len);
                        cflight.append(sig_cli[..]);
                        crypto::sha256_update(tr, cflight[cv_start..]);
                    } else {
                        let empty_start = cflight.len;
                        cflight.push(11);
                        put24(cflight, 1 + cert_req_ctx.len + 3);
                        cflight.push(cert_req_ctx.len as! u8);
                        cflight.append(cert_req_ctx[..]);
                        put24(cflight, 0);
                        crypto::sha256_update(tr, cflight[empty_start..]);
                    }
                }
                var c_fk = crypto::hkdf_expand_label(c_hs[..], "finished", "", 32);
                var tr_cfin = tr;
                let c_fh = crypto::sha256_final(tr_cfin);
                let c_vd = crypto::hmac_sha256(c_fk[..], c_fh[..]);
                secure_zero(c_fk[..]);
                cflight.push(20); put24(cflight, 32); cflight.append(c_vd[..]);

                var reply_wire: u8[>..] = [];
                var coff: i64 = 0;
                while coff < cflight.len {
                    let take = if cflight.len - coff > 16384 { 16384 } else { cflight.len - coff };
                    if !protect_record(hs_tx, 22, cflight[coff..coff + take], reply_wire) {
                        close_session(hs_rx); close_session(hs_tx); return false;
                    }
                    coff += take;
                }
                if !(await net::write_all_async(fd, reply_wire[..], timeout_ms)) {
                    close_session(hs_rx); close_session(hs_tx); return false;
                }
                close_session(hs_rx);
                close_session(hs_tx);
                install_session(ch.tx, c_ap[..], cipher);
                install_session(ch.rx, s_ap[..], cipher);
                ch.cipher = cipher;
                return true;
            }
        }
    }
    close_session(hs_rx);
    close_session(hs_tx);
    secure_zero(hand[..]);
    return false;
}

// Synchronous convenience wrapper around `client_handshake_async`.
fn client_handshake(fd: i64, host: const u8[:], ca_cert_der: const u8[:], ch: Channel&,
                    client_cert_der: const u8[:] = "", client_sec1_key: const u8[:] = "",
                    prefer_cipher: u16 = 0) -> bool {
    var h_buf: u8[>..] = []; h_buf.append(host);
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
    while true {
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
        if pr == 0 { return 0; }
        if pr < 0 { return 0; }
        if (pr & 6) != 0 { return -1; }
    }
    return 0;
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
