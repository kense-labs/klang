// The K standard library: `crypto.x509` — pure-K RFC 5280 X.509 v3 DER/PEM
// certificate parser, RFC 6125 wildcard hostname verifier, validity-window checker,
// and multi-algorithm issuer signature verification (RSA-SHA256, ECDSA-P256-SHA256, Ed25519).

namespace x509;

import std;
import encoding.asn1;
import encoding.pem;
import crypto;
import crypto.rsa;
import crypto.ed25519;

const SIG_UNKNOWN:           i32 = 0;
const SIG_RSA_SHA256:        i32 = 1;
const SIG_ECDSA_P256_SHA256: i32 = 2;
const SIG_ED25519:           i32 = 3;

const PUB_UNKNOWN: i32 = 0;
const PUB_RSA:     i32 = 1;
const PUB_P256:    i32 = 2;
const PUB_ED25519: i32 = 3;

root struct Certificate {
    version:         i32      = 1,
    sig_alg:         i32      = 0,
    pub_alg:         i32      = 0,
    is_ca:           bool     = false,
    not_before_unix: i64      = 0,
    not_after_unix:  i64      = 0,
    tbs:             u8[>..]  = [],
    serial:          u8[>..]  = [],
    subject_cn:      u8[>..]  = [],
    issuer_cn:       u8[>..]  = [],
    rsa_n:           u8[>..]  = [],
    rsa_e:           u8[>..]  = [],
    pub_raw:         u8[>..]  = [],
    signature:       u8[>..]  = [],
    san_pool:        u8[>..]  = [],
    san_offs:        i64[>..] = [],
    san_lens:        i64[>..] = [],
}

fn cert_clear(c: Certificate&) {
    c.version = 1;
    c.sig_alg = SIG_UNKNOWN;
    c.pub_alg = PUB_UNKNOWN;
    c.is_ca = false;
    c.not_before_unix = 0;
    c.not_after_unix = 0;
    c.tbs.clear();
    c.serial.clear();
    c.subject_cn.clear();
    c.issuer_cn.clear();
    c.rsa_n.clear();
    c.rsa_e.clear();
    c.pub_raw.clear();
    c.signature.clear();
    c.san_pool.clear();
    c.san_offs.clear();
    c.san_lens.clear();
}

fn san_count(c: Certificate&) -> i64 { return c.san_offs.len; }

fn san_dns(c: Certificate&, idx: i64) -> const u8[:] {
    let off = c.san_offs[idx];
    return c.san_pool[off..off + c.san_lens[idx]];
}

fn tlv_val(data: const u8[:], t: asn1::Tlv) -> const u8[:] {
    return data[t.value_off..t.value_off + t.value_len];
}

fn parse_2d(s: const u8[:], off: i64) -> i64, bool {
    let a = s[off];
    let b = s[off + 1];
    if a < '0' || a > '9' || b < '0' || b > '9' { return 0, false; }
    return ((a - '0') as i64) * 10 + (b - '0'), true;
}

// Howard Hinnant civil-from-days conversion -> exact days since 1970-01-01 (year >= 1).
fn days_from_civil(year: i64, month: i64, day: i64) -> i64 {
    let y = year - (if month <= 2 { 1 } else { 0 });
    let era = y / 400;
    let yoe = y - era * 400;
    let m_adj = month + (if month > 2 { -3 } else { 9 });
    let doy = (153 * m_adj + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

fn parse_x509_time(t: asn1::Tlv, data: const u8[:]) -> i64, bool {
    let v = tlv_val(data, t);
    var year: i64 = 0;
    var off:  i64 = 0;
    if t.tag == asn1::TAG_UTC_TIME {
        if v.len != 13 || v[12] != 'Z' { return 0, false; }
        let yy, ok_y = parse_2d(v, 0);
        if !ok_y { return 0, false; }
        year = if yy >= 50 { 1900 + yy } else { 2000 + yy };
        off = 2;
    } else if t.tag == asn1::TAG_GEN_TIME {
        if v.len != 15 || v[14] != 'Z' { return 0, false; }
        let c1, ok1 = parse_2d(v, 0);
        let c2, ok2 = parse_2d(v, 2);
        if !ok1 || !ok2 { return 0, false; }
        year = c1 * 100 + c2;
        off = 4;
    } else {
        return 0, false;
    }
    let mon, ok_m = parse_2d(v, off);
    let day, ok_d = parse_2d(v, off + 2);
    let hh, ok_h = parse_2d(v, off + 4);
    let mm, ok_n = parse_2d(v, off + 6);
    let ss, ok_s = parse_2d(v, off + 8);
    if !ok_m || !ok_d || !ok_h || !ok_n || !ok_s { return 0, false; }
    if mon < 1 || mon > 12 || day < 1 || day > 31 || hh > 23 || mm > 59 || ss > 59 { return 0, false; }
    return days_from_civil(year, mon, day) * 86400 + hh * 3600 + mm * 60 + ss, true;
}

fn sig_oid_to_alg(oid: const u8[:]) -> i32 {
    if oid == "1.2.840.113549.1.1.11" { return SIG_RSA_SHA256; }
    if oid == "1.2.840.10045.4.3.2" { return SIG_ECDSA_P256_SHA256; }
    if oid == "1.3.101.112" { return SIG_ED25519; }
    return SIG_UNKNOWN;
}

fn parse_alg_oid(seq_bytes: const u8[:], oid_out: u8[>..]&, param_oid_out: u8[>..]&) -> bool {
    oid_out.clear();
    param_oid_out.clear();
    var oid_t = asn1::Tlv { .. };
    if !asn1::read_tlv(seq_bytes, 0, oid_t) || oid_t.tag != asn1::TAG_OID { return false; }
    if !asn1::decode_oid(tlv_val(seq_bytes, oid_t), oid_out) { return false; }
    if oid_t.next_off < seq_bytes.len {
        var pt = asn1::Tlv { .. };
        if !asn1::read_tlv(seq_bytes, oid_t.next_off, pt) { return false; }
        if pt.tag == asn1::TAG_OID {
            if !asn1::decode_oid(tlv_val(seq_bytes, pt), param_oid_out) { return false; }
        }
    }
    return true;
}

fn parse_name_cn(name_bytes: const u8[:], cn_out: u8[>..]&) -> bool {
    var pos:   i64     = 0;
    var oid_s: u8[>..] = [];
    while pos < name_bytes.len {
        var rdn = asn1::Tlv { .. };
        if !asn1::read_tlv(name_bytes, pos, rdn) || rdn.tag != asn1::TAG_SET { return false; }
        let rdn_v = tlv_val(name_bytes, rdn);
        var rpos: i64 = 0;
        while rpos < rdn_v.len {
            var atv = asn1::Tlv { .. };
            if !asn1::read_tlv(rdn_v, rpos, atv) || atv.tag != asn1::TAG_SEQ { return false; }
            let atv_v = tlv_val(rdn_v, atv);
            var ot = asn1::Tlv { .. };
            var vt = asn1::Tlv { .. };
            if !asn1::read_tlv(atv_v, 0, ot) || ot.tag != asn1::TAG_OID { return false; }
            if !asn1::read_tlv(atv_v, ot.next_off, vt) { return false; }
            oid_s.clear();
            if !asn1::decode_oid(tlv_val(atv_v, ot), oid_s) { return false; }
            if oid_s[..] == "2.5.4.3" {
                cn_out.clear();
                cn_out.append(tlv_val(atv_v, vt));
            }
            rpos = atv.next_off;
        }
        pos = rdn.next_off;
    }
    return true;
}

fn parse_spki(spki_bytes: const u8[:], out: Certificate&) -> bool {
    var alg_t = asn1::Tlv { .. };
    var pk_t = asn1::Tlv { .. };
    if !asn1::read_tlv(spki_bytes, 0, alg_t) || alg_t.tag != asn1::TAG_SEQ { return false; }
    if !asn1::read_tlv(spki_bytes, alg_t.next_off, pk_t) || pk_t.tag != asn1::TAG_BIT_STR { return false; }
    let pk_v = tlv_val(spki_bytes, pk_t);
    if pk_v.len < 2 || pk_v[0] != 0 { return false; }
    let key_bytes = pk_v[1..];

    var alg_oid:   u8[>..] = [];
    var param_oid: u8[>..] = [];
    if !parse_alg_oid(tlv_val(spki_bytes, alg_t), alg_oid, param_oid) { return false; }

    if alg_oid[..] == "1.2.840.113549.1.1.1" {
        var rseq = asn1::Tlv { .. };
        if !asn1::read_tlv(key_bytes, 0, rseq) || rseq.tag != asn1::TAG_SEQ { return false; }
        let rv = tlv_val(key_bytes, rseq);
        var nt = asn1::Tlv { .. };
        var et = asn1::Tlv { .. };
        if !asn1::read_tlv(rv, 0, nt) || nt.tag != asn1::TAG_INT { return false; }
        if !asn1::read_tlv(rv, nt.next_off, et) || et.tag != asn1::TAG_INT { return false; }
        out.pub_alg = PUB_RSA;
        out.rsa_n.append(tlv_val(rv, nt));
        out.rsa_e.append(tlv_val(rv, et));
        return true;
    }
    if alg_oid[..] == "1.2.840.10045.2.1" && param_oid[..] == "1.2.840.10045.3.1.7" && key_bytes.len == 65 {
        out.pub_alg = PUB_P256;
        out.pub_raw.append(key_bytes);
        return true;
    }
    if alg_oid[..] == "1.3.101.112" && key_bytes.len == 32 {
        out.pub_alg = PUB_ED25519;
        out.pub_raw.append(key_bytes);
        return true;
    }
    out.pub_alg = PUB_UNKNOWN;
    return true;
}

fn parse_extensions(ext_seq: const u8[:], out: Certificate&) -> bool {
    var pos:   i64     = 0;
    var oid_s: u8[>..] = [];
    while pos < ext_seq.len {
        var ext = asn1::Tlv { .. };
        if !asn1::read_tlv(ext_seq, pos, ext) || ext.tag != asn1::TAG_SEQ { return false; }
        let ev = tlv_val(ext_seq, ext);
        var ot = asn1::Tlv { .. };
        if !asn1::read_tlv(ev, 0, ot) || ot.tag != asn1::TAG_OID { return false; }
        oid_s.clear();
        if !asn1::decode_oid(tlv_val(ev, ot), oid_s) { return false; }

        var cur = ot.next_off;
        var nt = asn1::Tlv { .. };
        if !asn1::read_tlv(ev, cur, nt) { return false; }
        if nt.tag == asn1::TAG_BOOL {
            cur = nt.next_off;
            if !asn1::read_tlv(ev, cur, nt) { return false; }
        }
        if nt.tag != asn1::TAG_OCTET_STR { return false; }
        let oct = tlv_val(ev, nt);

        if oid_s[..] == "2.5.29.19" {
            var bc = asn1::Tlv { .. };
            if !asn1::read_tlv(oct, 0, bc) || bc.tag != asn1::TAG_SEQ { return false; }
            let bcv = tlv_val(oct, bc);
            if bcv.len > 0 {
                var bt = asn1::Tlv { .. };
                if !asn1::read_tlv(bcv, 0, bt) { return false; }
                if bt.tag == asn1::TAG_BOOL {
                    var ca_val = false;
                    if !asn1::decode_bool(tlv_val(bcv, bt), ca_val) { return false; }
                    out.is_ca = ca_val;
                }
            }
        } else if oid_s[..] == "2.5.29.17" {
            var san = asn1::Tlv { .. };
            if !asn1::read_tlv(oct, 0, san) || san.tag != asn1::TAG_SEQ { return false; }
            let sv = tlv_val(oct, san);
            var sp: i64 = 0;
            while sp < sv.len {
                var gn = asn1::Tlv { .. };
                if !asn1::read_tlv(sv, sp, gn) { return false; }
                if gn.tag == 0x82 {
                    let off = out.san_pool.len;
                    out.san_pool.append(tlv_val(sv, gn));
                    out.san_offs.push(off);
                    out.san_lens.push(gn.value_len);
                }
                sp = gn.next_off;
            }
        }
        pos = ext.next_off;
    }
    return true;
}

// Strictly parse an RFC 5280 DER-encoded X.509 certificate.
fn parse_der(der: const u8[:], out: Certificate&) -> bool {
    cert_clear(out);
    var root_t = asn1::Tlv { .. };
    if !asn1::read_tlv(der, 0, root_t) || root_t.tag != asn1::TAG_SEQ || root_t.next_off != der.len {
        return false;
    }
    let body = tlv_val(der, root_t);
    var tbs_t = asn1::Tlv { .. };
    var alg_t = asn1::Tlv { .. };
    var sig_t = asn1::Tlv { .. };
    if !asn1::read_tlv(body, 0, tbs_t) || tbs_t.tag != asn1::TAG_SEQ { return false; }
    if !asn1::read_tlv(body, tbs_t.next_off, alg_t) || alg_t.tag != asn1::TAG_SEQ { return false; }
    if !asn1::read_tlv(body, alg_t.next_off, sig_t) || sig_t.tag != asn1::TAG_BIT_STR { return false; }
    if sig_t.next_off != body.len { return false; }

    let sig_v = tlv_val(body, sig_t);
    if sig_v.len < 2 || sig_v[0] != 0 { return false; }
    out.tbs.append(body[0..tbs_t.next_off]);
    out.signature.append(sig_v[1..]);

    var outer_oid:   u8[>..] = [];
    var outer_param: u8[>..] = [];
    if !parse_alg_oid(tlv_val(body, alg_t), outer_oid, outer_param) { return false; }
    out.sig_alg = sig_oid_to_alg(outer_oid[..]);

    let tbs = tlv_val(body, tbs_t);
    var pos: i64 = 0;
    var fld = asn1::Tlv { .. };
    if !asn1::read_tlv(tbs, pos, fld) { return false; }
    if fld.tag == 0xa0 {
        let vv = tlv_val(tbs, fld);
        var vt = asn1::Tlv { .. };
        var ver_u: u64 = 0;
        if !asn1::read_tlv(vv, 0, vt) || vt.tag != asn1::TAG_INT { return false; }
        if !asn1::decode_u64(tlv_val(vv, vt), ver_u) || ver_u > 2 { return false; }
        out.version = (ver_u + 1) as! i32;
        pos = fld.next_off;
        if !asn1::read_tlv(tbs, pos, fld) { return false; }
    }

    // serialNumber
    if fld.tag != asn1::TAG_INT { return false; }
    out.serial.append(tlv_val(tbs, fld));
    pos = fld.next_off;

    // inner signature AlgorithmIdentifier (must match outer OID per RFC 5280 §4.1.1.2)
    if !asn1::read_tlv(tbs, pos, fld) || fld.tag != asn1::TAG_SEQ { return false; }
    var inner_oid:   u8[>..] = [];
    var inner_param: u8[>..] = [];
    if !parse_alg_oid(tlv_val(tbs, fld), inner_oid, inner_param) || inner_oid[..] != outer_oid[..] {
        return false;
    }
    pos = fld.next_off;

    // issuer Name
    if !asn1::read_tlv(tbs, pos, fld) || fld.tag != asn1::TAG_SEQ { return false; }
    if !parse_name_cn(tlv_val(tbs, fld), out.issuer_cn) { return false; }
    pos = fld.next_off;

    // Validity SEQUENCE { notBefore, notAfter }
    if !asn1::read_tlv(tbs, pos, fld) || fld.tag != asn1::TAG_SEQ { return false; }
    let val_b = tlv_val(tbs, fld);
    var nb_t = asn1::Tlv { .. };
    var na_t = asn1::Tlv { .. };
    if !asn1::read_tlv(val_b, 0, nb_t) || !asn1::read_tlv(val_b, nb_t.next_off, na_t) { return false; }
    let nb, ok_nb = parse_x509_time(nb_t, val_b);
    let na, ok_na = parse_x509_time(na_t, val_b);
    if !ok_nb || !ok_na || na < nb { return false; }
    out.not_before_unix = nb;
    out.not_after_unix = na;
    pos = fld.next_off;

    // subject Name
    if !asn1::read_tlv(tbs, pos, fld) || fld.tag != asn1::TAG_SEQ { return false; }
    if !parse_name_cn(tlv_val(tbs, fld), out.subject_cn) { return false; }
    pos = fld.next_off;

    // SubjectPublicKeyInfo
    if !asn1::read_tlv(tbs, pos, fld) || fld.tag != asn1::TAG_SEQ { return false; }
    if !parse_spki(tlv_val(tbs, fld), out) { return false; }
    pos = fld.next_off;

    // Optional v2/v3 tagged fields ([1], [2], [3] extensions)
    while pos < tbs.len {
        if !asn1::read_tlv(tbs, pos, fld) { return false; }
        if fld.tag == 0xa3 {
            let ex_wrap = tlv_val(tbs, fld);
            var ex_seq = asn1::Tlv { .. };
            if !asn1::read_tlv(ex_wrap, 0, ex_seq) || ex_seq.tag != asn1::TAG_SEQ { return false; }
            if !parse_extensions(tlv_val(ex_wrap, ex_seq), out) { return false; }
        }
        pos = fld.next_off;
    }
    return true;
}

// Decode a PEM-armored `CERTIFICATE` block and parse its DER X.509 certificate.
fn parse_pem(pem_src: const u8[:], out: Certificate&) -> bool {
    var lbl: u8[>..] = [];
    var der: u8[>..] = [];
    if !pem::decode(pem_src, lbl, der) || lbl[..] != "CERTIFICATE" { return false; }
    return parse_der(der[..], out);
}

fn is_valid_at(cert: Certificate&, now_unix: i64) -> bool {
    return now_unix >= cert.not_before_unix && now_unix <= cert.not_after_unix;
}

fn ascii_lo(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if ascii_lo(a[i]) != ascii_lo(b[i]) { return false; }
    }
    return true;
}

// Strict RFC 6125 DNS pattern matching (left-most single-label wildcard `*.example.com` only).
fn match_dns_pattern(pat: const u8[:], host: const u8[:]) -> bool {
    if pat.len == 0 || host.len == 0 { return false; }
    if pat.len >= 2 && pat[0] == '*' && pat[1] == '.' {
        let suf = pat[1..]; // starts with '.'
        // Reject single-label wildcard suffixes like `*.com` (RFC 6125 §6.4.3).
        var has_inner_dot = false;
        for i in 1..suf.len {
            if suf[i] == '*' { return false; }
            if suf[i] == '.' && i > 1 && i + 1 < suf.len { has_inner_dot = true; }
        }
        if !has_inner_dot { return false; }
        var dot: i64 = -1;
        for i in host.len {
            if host[i] == '.' { dot = i; break; }
        }
        if dot <= 0 { return false; }
        return eq_ci(host[dot..], suf);
    }
    for i in pat.len { if pat[i] == '*' { return false; } }
    return eq_ci(pat, host);
}

// Verify `host` against SAN `dNSName` entries (or Subject CN only if no SAN DNS entries exist).
fn match_hostname(cert: Certificate&, host: const u8[:]) -> bool {
    if cert.san_offs.len > 0 {
        for i in cert.san_offs.len {
            if match_dns_pattern(san_dns(cert, i), host) { return true; }
        }
        return false;
    }
    return match_dns_pattern(cert.subject_cn[..], host);
}

// Cryptographically verify `cert`'s signature over `cert.tbs` using `issuer`'s public key.
fn verify_signature(cert: Certificate&, issuer: Certificate&) -> bool {
    if cert.sig_alg == SIG_RSA_SHA256 && issuer.pub_alg == PUB_RSA {
        return rsa::verify_pkcs1_v15_sha256(issuer.rsa_n[..], issuer.rsa_e[..], cert.tbs[..], cert.signature[..]);
    }
    if cert.sig_alg == SIG_ECDSA_P256_SHA256 && issuer.pub_alg == PUB_P256 {
        return crypto::p256_verify_der(issuer.pub_raw[..], cert.tbs[..], cert.signature[..]);
    }
    if cert.sig_alg == SIG_ED25519 && issuer.pub_alg == PUB_ED25519 {
        return ed25519::verify(issuer.pub_raw[..], cert.tbs[..], cert.signature[..]);
    }
    return false;
}
