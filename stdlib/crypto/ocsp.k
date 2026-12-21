// The K standard library: `crypto.ocsp` — pure-K RFC 6960 OCSP (Online
// Certificate Status Protocol) DER request builder, BasicOCSPResponse parser,
// and validity-window verifier with formally verified status & clock invariants.

namespace ocsp;

import std;
import crypto;
import encoding.asn1;

const RESP_SUCCESSFUL:        i64 = 0;
const RESP_MALFORMED_REQUEST: i64 = 1;
const RESP_INTERNAL_ERROR:    i64 = 2;
const RESP_TRY_LATER:         i64 = 3;
const RESP_SIG_REQUIRED:      i64 = 5;
const RESP_UNAUTHORIZED:      i64 = 6;

const CERT_GOOD:    i64 = 0;
const CERT_REVOKED: i64 = 1;
const CERT_UNKNOWN: i64 = 2;

const TAG_ENUMERATED: u8 = 0x0a;

root struct OcspResult {
    resp_status: i64     = -1,
    cert_status: i64     = CERT_UNKNOWN,
    serial:      u8[>..] = [],
    this_update: u8[>..] = [],
    next_update: u8[>..] = [],
}

fn ocsp_valid_resp_status(s: i64) -> bool
    ensures valid: result == (0 <= s && s <= 6)
{
    return 0 <= s && s <= 6;
}

fn ocsp_valid_cert_status(s: i64) -> bool
    ensures valid: result == (0 <= s && s <= 2)
{
    return 0 <= s && s <= 2;
}

fn ocsp_within_validity(now_sec: i64, this_update: i64, next_update: i64, skew_sec: i64) -> bool
    requires 0 <= skew_sec && skew_sec <= 86400
    requires 0 <= this_update && this_update <= 4000000000
    requires 0 <= next_update && next_update <= 4000000000
    requires 0 <= now_sec && now_sec <= 4000000000
    ensures exact: result == (this_update <= next_update && now_sec + skew_sec >= this_update && now_sec <= next_update + skew_sec)
{
    return this_update <= next_update && now_sec + skew_sec >= this_update && now_sec <= next_update + skew_sec;
}

fn encode_cert_id(issuer_name_der: const u8[:], issuer_key_bits: const u8[:], serial_bytes: const u8[:], out: u8[>..]&) -> bool {
    if issuer_name_der.len == 0 || issuer_key_bits.len == 0 || serial_bytes.len == 0 { return false; }
    let name_hash = crypto::sha256(issuer_name_der);
    let key_hash = crypto::sha256(issuer_key_bits);

    var alg_inner: u8[>..] = [];
    let _ = asn1::write_oid("2.16.840.1.101.3.4.2.1", alg_inner); // id-sha256
    asn1::write_null(alg_inner);
    var cid_inner: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, alg_inner[..], cid_inner);
    asn1::write_tlv(asn1::TAG_OCTET_STR, name_hash[..], cid_inner);
    asn1::write_tlv(asn1::TAG_OCTET_STR, key_hash[..], cid_inner);
    asn1::write_tlv(asn1::TAG_INT, serial_bytes, cid_inner);
    asn1::write_tlv(asn1::TAG_SEQ, cid_inner[..], out);
    return true;
}

// Build an RFC 6960 DER OCSPRequest for a single certificate (SHA-256 CertID).
fn encode_request(issuer_name_der: const u8[:], issuer_key_bits: const u8[:], serial_bytes: const u8[:], out: u8[>..]&) -> bool {
    var cert_id: u8[>..] = [];
    if !encode_cert_id(issuer_name_der, issuer_key_bits, serial_bytes, cert_id) { return false; }
    var req_one: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, cert_id[..], req_one); // Request ::= SEQUENCE { reqCert CertID }
    var req_list: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, req_one[..], req_list); // requestList SEQUENCE OF Request
    var tbs: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, req_list[..], tbs); // TBSRequest
    asn1::write_tlv(asn1::TAG_SEQ, tbs[..], out);      // OCSPRequest
    return true;
}

// Build a DER RFC 6960 OCSPResponse containing a BasicOCSPResponse (useful for servers & tests).
fn encode_basic_response(resp_status: i64, cert_status: i64, issuer_name_der: const u8[:],
                         issuer_key_bits: const u8[:], serial_bytes: const u8[:],
                         this_update_gt: const u8[:], next_update_gt: const u8[:], out: u8[>..]&) -> bool {
    if !ocsp_valid_resp_status(resp_status) || !ocsp_valid_cert_status(cert_status) { return false; }
    var outer_inner: u8[>..] = [];
    var sb:          u8[1]   = [resp_status as! u8];
    asn1::write_tlv(TAG_ENUMERATED, sb[..], outer_inner);
    if resp_status == RESP_SUCCESSFUL {
        var cert_id: u8[>..] = [];
        if !encode_cert_id(issuer_name_der, issuer_key_bits, serial_bytes, cert_id) { return false; }
        var single_inner: u8[>..] = [];
        single_inner.append(cert_id[..]);
        if cert_status == CERT_GOOD {
            asn1::write_tlv(0x80, "", single_inner); // [0] IMPLICIT NULL
        } else if cert_status == CERT_REVOKED {
            var rev_inner: u8[>..] = [];
            asn1::write_tlv(asn1::TAG_GEN_TIME, this_update_gt, rev_inner);
            asn1::write_tlv(0xa1, rev_inner[..], single_inner); // [1] IMPLICIT RevokedInfo
        } else {
            asn1::write_tlv(0x82, "", single_inner); // [2] IMPLICIT NULL
        }
        asn1::write_tlv(asn1::TAG_GEN_TIME, this_update_gt, single_inner);
        if next_update_gt.len > 0 {
            var nu_tlv: u8[>..] = [];
            asn1::write_tlv(asn1::TAG_GEN_TIME, next_update_gt, nu_tlv);
            asn1::write_tlv(0xa0, nu_tlv[..], single_inner); // [0] EXPLICIT GeneralizedTime
        }
        var single_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, single_inner[..], single_seq);
        var responses: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, single_seq[..], responses);

        var resp_data_inner: u8[>..] = [];
        var rid:             u8[>..] = [];
        asn1::write_tlv(asn1::TAG_OCTET_STR, "keyid", rid);
        asn1::write_tlv(0xa2, rid[..], resp_data_inner); // ResponderID byKey [2]
        asn1::write_tlv(asn1::TAG_GEN_TIME, this_update_gt, resp_data_inner); // producedAt
        resp_data_inner.append(responses[..]);
        var resp_data: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, resp_data_inner[..], resp_data);

        var basic_inner: u8[>..] = [];
        basic_inner.append(resp_data[..]);
        var basic_der: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, basic_inner[..], basic_der);

        var rb_inner: u8[>..] = [];
        let _ = asn1::write_oid("1.3.6.1.5.5.7.48.1.1", rb_inner); // id-pkix-ocsp-basic
        asn1::write_tlv(asn1::TAG_OCTET_STR, basic_der[..], rb_inner);
        var rb_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, rb_inner[..], rb_seq);
        asn1::write_tlv(0xa0, rb_seq[..], outer_inner); // [0] EXPLICIT ResponseBytes
    }
    asn1::write_tlv(asn1::TAG_SEQ, outer_inner[..], out);
    return true;
}

// Parse a strict DER RFC 6960 OCSPResponse.
fn parse_response(der: const u8[:], out: OcspResult&) -> bool {
    out.resp_status = -1;
    out.cert_status = CERT_UNKNOWN;
    out.serial.clear();
    out.this_update.clear();
    out.next_update.clear();

    var top = asn1::Tlv { .. };
    if !asn1::read_tlv(der, 0, top) || top.tag != asn1::TAG_SEQ { return false; }
    let body = der[top.value_off..top.value_off + top.value_len];

    var st = asn1::Tlv { .. };
    if !asn1::read_tlv(body, 0, st) || st.tag != TAG_ENUMERATED || st.value_len != 1 { return false; }
    let rstat: i64 = body[st.value_off];
    if !ocsp_valid_resp_status(rstat) { return false; }
    out.resp_status = rstat;
    if rstat != RESP_SUCCESSFUL { return true; }

    var ctx0 = asn1::Tlv { .. };
    if !asn1::read_tlv(body, st.next_off, ctx0) || ctx0.tag != 0xa0 { return false; }
    let rb_wrap = body[ctx0.value_off..ctx0.value_off + ctx0.value_len];

    var rb_seq = asn1::Tlv { .. };
    if !asn1::read_tlv(rb_wrap, 0, rb_seq) || rb_seq.tag != asn1::TAG_SEQ { return false; }
    let rb_in = rb_wrap[rb_seq.value_off..rb_seq.value_off + rb_seq.value_len];

    var oid_tlv = asn1::Tlv { .. };
    if !asn1::read_tlv(rb_in, 0, oid_tlv) || oid_tlv.tag != asn1::TAG_OID { return false; }
    var oid_str: u8[>..] = [];
    if !asn1::decode_oid(rb_in[oid_tlv.value_off..oid_tlv.value_off + oid_tlv.value_len], oid_str) { return false; }
    if oid_str[..] != "1.3.6.1.5.5.7.48.1.1" { return false; }

    var oct = asn1::Tlv { .. };
    if !asn1::read_tlv(rb_in, oid_tlv.next_off, oct) || oct.tag != asn1::TAG_OCTET_STR { return false; }
    let basic_bytes = rb_in[oct.value_off..oct.value_off + oct.value_len];

    var basic = asn1::Tlv { .. };
    if !asn1::read_tlv(basic_bytes, 0, basic) || basic.tag != asn1::TAG_SEQ { return false; }
    let basic_in = basic_bytes[basic.value_off..basic.value_off + basic.value_len];

    var rdata = asn1::Tlv { .. };
    if !asn1::read_tlv(basic_in, 0, rdata) || rdata.tag != asn1::TAG_SEQ { return false; }
    let rd_in = basic_in[rdata.value_off..rdata.value_off + rdata.value_len];

    // Skip optional [0] version, responderID, producedAt -> responses SEQUENCE
    var rpos: i64 = 0;
    var t = asn1::Tlv { .. };
    if !asn1::read_tlv(rd_in, rpos, t) { return false; }
    if t.tag == 0xa0 { rpos = t.next_off; if !asn1::read_tlv(rd_in, rpos, t) { return false; } }
    rpos = t.next_off; // skip responderID
    if !asn1::read_tlv(rd_in, rpos, t) || t.tag != asn1::TAG_GEN_TIME { return false; }
    rpos = t.next_off; // skip producedAt
    if !asn1::read_tlv(rd_in, rpos, t) || t.tag != asn1::TAG_SEQ { return false; }
    let resps = rd_in[t.value_off..t.value_off + t.value_len];

    var single = asn1::Tlv { .. };
    if !asn1::read_tlv(resps, 0, single) || single.tag != asn1::TAG_SEQ { return false; }
    let s_in = resps[single.value_off..single.value_off + single.value_len];

    // CertID: SEQ { alg, issuerNameHash, issuerKeyHash, serialNumber }
    var cid = asn1::Tlv { .. };
    if !asn1::read_tlv(s_in, 0, cid) || cid.tag != asn1::TAG_SEQ { return false; }
    let c_in = s_in[cid.value_off..cid.value_off + cid.value_len];
    var c0 = asn1::Tlv { .. };
    var c1 = asn1::Tlv { .. };
    var c2 = asn1::Tlv { .. };
    var c3 = asn1::Tlv { .. };
    if !asn1::read_tlv(c_in, 0, c0) || !asn1::read_tlv(c_in, c0.next_off, c1) ||
       !asn1::read_tlv(c_in, c1.next_off, c2) || !asn1::read_tlv(c_in, c2.next_off, c3) ||
       c3.tag != asn1::TAG_INT { return false; }
    out.serial.append(c_in[c3.value_off..c3.value_off + c3.value_len]);

    // certStatus: [0]=0x80 good, [1]=0xa1 revoked, [2]=0x82 unknown
    var cs = asn1::Tlv { .. };
    if !asn1::read_tlv(s_in, cid.next_off, cs) { return false; }
    if cs.tag == 0x80 { out.cert_status = CERT_GOOD; }
    else if cs.tag == 0xa1 { out.cert_status = CERT_REVOKED; }
    else if cs.tag == 0x82 { out.cert_status = CERT_UNKNOWN; }
    else { return false; }

    var tu = asn1::Tlv { .. };
    if !asn1::read_tlv(s_in, cs.next_off, tu) || tu.tag != asn1::TAG_GEN_TIME { return false; }
    out.this_update.append(s_in[tu.value_off..tu.value_off + tu.value_len]);

    if tu.next_off < s_in.len {
        var nu_wrap = asn1::Tlv { .. };
        if asn1::read_tlv(s_in, tu.next_off, nu_wrap) && nu_wrap.tag == 0xa0 {
            let nw = s_in[nu_wrap.value_off..nu_wrap.value_off + nu_wrap.value_len];
            var nu = asn1::Tlv { .. };
            if asn1::read_tlv(nw, 0, nu) && nu.tag == asn1::TAG_GEN_TIME {
                out.next_update.append(nw[nu.value_off..nu.value_off + nu.value_len]);
            }
        }
    }
    return true;
}
