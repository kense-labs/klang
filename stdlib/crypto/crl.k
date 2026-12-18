// The K standard library: `crypto.crl` — pure-K RFC 5280 X.509 v2 Certificate
// Revocation List (DER/PEM) parser, multi-algorithm CA signature verifier,
// freshness checker, and fail-closed certificate revocation lookup.

namespace crl;

import std;
import encoding.asn1;
import encoding.pem;
import crypto;
import crypto.x509;
import crypto.rsa;
import crypto.ed25519;

const TAG_ENUMERATED: u8 = 0x0a;

const REASON_UNSPECIFIED:         i32 = 0;
const REASON_KEY_COMPROMISE:      i32 = 1;
const REASON_CA_COMPROMISE:       i32 = 2;
const REASON_AFFILIATION_CHANGED: i32 = 3;
const REASON_SUPERSEDED:          i32 = 4;
const REASON_CESSATION:           i32 = 5;
const REASON_CERT_HOLD:           i32 = 6;

const STATUS_GOOD:            i32 = 0;
const STATUS_REVOKED:         i32 = 1;
const STATUS_EXPIRED_CRL:     i32 = 2;
const STATUS_INVALID_SIG:     i32 = 3;
const STATUS_ISSUER_MISMATCH: i32 = 4;

root struct RevocationList {
    version:          i32      = 1,
    sig_alg:          i32      = 0,
    this_update_unix: i64      = 0,
    next_update_unix: i64      = 0,
    has_next_update:  bool     = false,
    tbs:              u8[>..]  = [],
    issuer_cn:        u8[>..]  = [],
    signature:        u8[>..]  = [],
    serial_pool:      u8[>..]  = [],
    serial_offs:      i64[>..] = [],
    serial_lens:      i64[>..] = [],
    revoked_at_unix:  i64[>..] = [],
    reason_codes:     i32[>..] = [],
}

fn clear_list(list: RevocationList&) {
    list.version = 1;
    list.sig_alg = x509::SIG_UNKNOWN;
    list.this_update_unix = 0;
    list.next_update_unix = 0;
    list.has_next_update = false;
    list.tbs.clear();
    list.issuer_cn.clear();
    list.signature.clear();
    list.serial_pool.clear();
    list.serial_offs.clear();
    list.serial_lens.clear();
    list.revoked_at_unix.clear();
    list.reason_codes.clear();
}

fn entry_count(list: RevocationList&) -> i64 {
    return list.serial_offs.len;
}

fn entry_serial(list: RevocationList&, idx: i64) -> const u8[:] {
    let off = list.serial_offs[idx];
    return list.serial_pool[off..off + list.serial_lens[idx]];
}

fn parse_entry_reason(ext_seq: const u8[:], reason_out: i32&) -> bool {
    var pos:   i64     = 0;
    var oid_s: u8[>..] = [];
    while pos < ext_seq.len {
        var ext = asn1::Tlv { .. };
        if !asn1::read_tlv(ext_seq, pos, ext) || ext.tag != asn1::TAG_SEQ { return false; }
        let ev = x509::tlv_val(ext_seq, ext);
        var ot = asn1::Tlv { .. };
        if !asn1::read_tlv(ev, 0, ot) || ot.tag != asn1::TAG_OID { return false; }
        oid_s.clear();
        if !asn1::decode_oid(x509::tlv_val(ev, ot), oid_s) { return false; }
        var cur = ot.next_off;
        var nt = asn1::Tlv { .. };
        if !asn1::read_tlv(ev, cur, nt) { return false; }
        if nt.tag == asn1::TAG_BOOL {
            cur = nt.next_off;
            if !asn1::read_tlv(ev, cur, nt) { return false; }
        }
        if nt.tag != asn1::TAG_OCTET_STR { return false; }
        if oid_s[..] == "2.5.29.21" {
            let oct = x509::tlv_val(ev, nt);
            var en = asn1::Tlv { .. };
            if !asn1::read_tlv(oct, 0, en) || en.tag != TAG_ENUMERATED || en.value_len != 1 { return false; }
            reason_out = oct[en.value_off];
        }
        pos = ext.next_off;
    }
    return true;
}

fn parse_revoked_entries(seq_bytes: const u8[:], out: RevocationList&) -> bool {
    var pos: i64 = 0;
    while pos < seq_bytes.len {
        var ent = asn1::Tlv { .. };
        if !asn1::read_tlv(seq_bytes, pos, ent) || ent.tag != asn1::TAG_SEQ { return false; }
        let ev = x509::tlv_val(seq_bytes, ent);
        var ser_t = asn1::Tlv { .. };
        var dt_t = asn1::Tlv { .. };
        if !asn1::read_tlv(ev, 0, ser_t) || ser_t.tag != asn1::TAG_INT || ser_t.value_len == 0 { return false; }
        if !asn1::read_tlv(ev, ser_t.next_off, dt_t) { return false; }
        let rev_unix, ok_dt = x509::parse_x509_time(dt_t, ev);
        if !ok_dt { return false; }
        var reason: i32 = REASON_UNSPECIFIED;
        if dt_t.next_off < ev.len {
            var ext_t = asn1::Tlv { .. };
            if !asn1::read_tlv(ev, dt_t.next_off, ext_t) || ext_t.tag != asn1::TAG_SEQ { return false; }
            if !parse_entry_reason(x509::tlv_val(ev, ext_t), reason) { return false; }
        }
        let s_off = out.serial_pool.len;
        let s_val = x509::tlv_val(ev, ser_t);
        out.serial_pool.append(s_val);
        out.serial_offs.push(s_off);
        out.serial_lens.push(s_val.len);
        out.revoked_at_unix.push(rev_unix);
        out.reason_codes.push(reason);
        pos = ent.next_off;
    }
    return true;
}

// Parse a strict DER-encoded RFC 5280 CertificateList (`TBSCertList`, `signatureAlgorithm`, `signatureValue`).
fn parse_der(der: const u8[:], out: RevocationList&) -> bool {
    clear_list(out);
    var root_t = asn1::Tlv { .. };
    if !asn1::read_tlv(der, 0, root_t) || root_t.tag != asn1::TAG_SEQ || root_t.next_off != der.len {
        return false;
    }
    let body = x509::tlv_val(der, root_t);
    var tbs_t = asn1::Tlv { .. };
    var alg_t = asn1::Tlv { .. };
    var sig_t = asn1::Tlv { .. };
    if !asn1::read_tlv(body, 0, tbs_t) || tbs_t.tag != asn1::TAG_SEQ { return false; }
    if !asn1::read_tlv(body, tbs_t.next_off, alg_t) || alg_t.tag != asn1::TAG_SEQ { return false; }
    if !asn1::read_tlv(body, alg_t.next_off, sig_t) || sig_t.tag != asn1::TAG_BIT_STR { return false; }
    if sig_t.next_off != body.len { return false; }

    // Preserve exact raw DER TBSCertList bytes for signature verification.
    out.tbs.append(body[0..tbs_t.next_off]);

    var outer_oid:   u8[>..] = [];
    var outer_param: u8[>..] = [];
    if !x509::parse_alg_oid(x509::tlv_val(body, alg_t), outer_oid, outer_param) { return false; }
    out.sig_alg = x509::sig_oid_to_alg(outer_oid[..]);

    let sig_v = x509::tlv_val(body, sig_t);
    if sig_v.len < 2 || sig_v[0] != 0 { return false; }
    out.signature.append(sig_v[1..]);

    // Walk TBSCertList fields.
    let tbs = x509::tlv_val(body, tbs_t);
    var pos: i64 = 0;
    var fld = asn1::Tlv { .. };
    if !asn1::read_tlv(tbs, pos, fld) { return false; }

    // Optional version INTEGER (v2 = 1)
    if fld.tag == asn1::TAG_INT {
        let vv = x509::tlv_val(tbs, fld);
        if vv.len != 1 || vv[0] != 1 { return false; }
        out.version = 2;
        pos = fld.next_off;
        if !asn1::read_tlv(tbs, pos, fld) { return false; }
    }

    // Inner signature AlgorithmIdentifier (must match outer OID per RFC 5280 §5.1.1.2)
    if fld.tag != asn1::TAG_SEQ { return false; }
    var inner_oid:   u8[>..] = [];
    var inner_param: u8[>..] = [];
    if !x509::parse_alg_oid(x509::tlv_val(tbs, fld), inner_oid, inner_param) || inner_oid[..] != outer_oid[..] {
        return false;
    }
    pos = fld.next_off;

    // Issuer Name
    if !asn1::read_tlv(tbs, pos, fld) || fld.tag != asn1::TAG_SEQ { return false; }
    if !x509::parse_name_cn(x509::tlv_val(tbs, fld), out.issuer_cn) { return false; }
    pos = fld.next_off;

    // thisUpdate Time
    if !asn1::read_tlv(tbs, pos, fld) { return false; }
    let tu, ok_tu = x509::parse_x509_time(fld, tbs);
    if !ok_tu { return false; }
    out.this_update_unix = tu;
    pos = fld.next_off;

    // Optional nextUpdate Time (must satisfy nextUpdate >= thisUpdate)
    if pos < tbs.len {
        if !asn1::read_tlv(tbs, pos, fld) { return false; }
        if fld.tag == asn1::TAG_UTC_TIME || fld.tag == asn1::TAG_GEN_TIME {
            let nu, ok_nu = x509::parse_x509_time(fld, tbs);
            if !ok_nu || nu < tu { return false; }
            out.next_update_unix = nu;
            out.has_next_update = true;
            pos = fld.next_off;
        }
    }

    // Optional revokedCertificates SEQUENCE OF
    if pos < tbs.len {
        if !asn1::read_tlv(tbs, pos, fld) { return false; }
        if fld.tag == asn1::TAG_SEQ {
            if !parse_revoked_entries(x509::tlv_val(tbs, fld), out) { return false; }
            pos = fld.next_off;
        }
    }

    // Optional [0] crlExtensions
    if pos < tbs.len {
        if !asn1::read_tlv(tbs, pos, fld) || fld.tag != 0xa0 || fld.next_off != tbs.len { return false; }
    }
    return true;
}

// Decode a PEM-armored `X509 CRL` block and parse its DER CertificateList.
fn parse_pem(pem_src: const u8[:], out: RevocationList&) -> bool {
    var lbl: u8[>..] = [];
    var der: u8[>..] = [];
    if !pem::decode(pem_src, lbl, der) || lbl[..] != "X509 CRL" { return false; }
    return parse_der(der[..], out);
}

// Return true iff `now_unix` falls in `[this_update, next_update)` (or `>= this_update` when unbounded).
fn is_fresh(list: RevocationList&, now_unix: i64) -> bool {
    if now_unix < list.this_update_unix { return false; }
    if list.has_next_update && now_unix >= list.next_update_unix { return false; }
    return true;
}

// Verify CRL cryptographic signature using `ca`'s public key (requires `ca.is_ca`).
fn verify_signature(list: RevocationList&, ca: x509::Certificate&) -> bool {
    if !ca.is_ca { return false; }
    if list.sig_alg == x509::SIG_RSA_SHA256 && ca.pub_alg == x509::PUB_RSA {
        return rsa::verify_pkcs1_v15_sha256(ca.rsa_n[..], ca.rsa_e[..], list.tbs[..], list.signature[..]);
    }
    if list.sig_alg == x509::SIG_ECDSA_P256_SHA256 && ca.pub_alg == x509::PUB_P256 {
        return crypto::p256_verify_der(ca.pub_raw[..], list.tbs[..], list.signature[..]);
    }
    if list.sig_alg == x509::SIG_ED25519 && ca.pub_alg == x509::PUB_ED25519 {
        return ed25519::verify(ca.pub_raw[..], list.tbs[..], list.signature[..]);
    }
    return false;
}

// Return true iff `serial` matches any revoked entry in `list`.
fn is_serial_revoked(list: RevocationList&, serial: const u8[:]) -> bool {
    if serial.len == 0 { return false; }
    for i in list.serial_offs.len {
        if entry_serial(list, i) == serial { return true; }
    }
    return false;
}

// Fail-closed certificate revocation check combining CA signature, issuer match, CRL freshness, and serial lookup.
fn check_cert(list: RevocationList&, cert: x509::Certificate&, ca: x509::Certificate&, now_unix: i64) -> i32 {
    if !verify_signature(list, ca) { return STATUS_INVALID_SIG; }
    if list.issuer_cn.len == 0 || list.issuer_cn[..] != ca.subject_cn[..] || cert.issuer_cn[..] != ca.subject_cn[..] {
        return STATUS_ISSUER_MISMATCH;
    }
    if !is_fresh(list, now_unix) { return STATUS_EXPIRED_CRL; }
    if is_serial_revoked(list, cert.serial[..]) { return STATUS_REVOKED; }
    return STATUS_GOOD;
}
