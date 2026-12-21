// Enterprise GA M8 (Wave 19) E2E test suite:
// 1. functional: zero-cost monomorphized slice combinators (all/any/none/count/find_index/
//    find_last_index/fold/each_indexed/zip_each/chunk_each/filter_into/map_into/partition_into)
// 2. crypto.crl: pure-K RFC 5280 X.509 v2 CRL DER/PEM parser, RSA/P256/Ed25519 CA signature
//    verification, freshness window, entry reason codes, and fail-closed revocation checking
// 3. http.signature: pure-K HMAC-SHA256 webhook signing, dual-secret rotation, overflow-safe
//    anti-replay clock-skew checking, fluent Verifier & RFC 9110 WWW-Authenticate ChallengeBuilder

import std;
import functional;
import crypto;
import crypto.x509;
import crypto.crl;
import crypto.ed25519;
import encoding.asn1;
import encoding.pem;
import http.signature;

fn test_functional() {
    let nums:  i64[6] = [2, 4, 6, 7, 8, 4];
    let evens: i64[3] = [2, 4, 6];
    let empty: i64[0] = [];

    assert(functional::all(evens[..]) { x => x % 2 == 0 });
    assert(!functional::all(nums[..]) { x => x % 2 == 0 });
    assert(functional::all(empty[..]) { x => x > 0 });

    assert(functional::any(nums[..]) { x => x == 7 });
    assert(!functional::any(evens[..]) { x => x == 7 });

    assert(functional::none(evens[..]) { x => x % 2 != 0 });
    assert(!functional::none(nums[..]) { x => x % 2 != 0 });

    assert(functional::count(nums[..]) { x => x == 4 } == 2);
    assert(functional::find_index(nums[..]) { x => x == 4 } == 1);
    assert(functional::find_index(nums[..]) { x => x == 99 } == -1);
    assert(functional::find_last_index(nums[..]) { x => x == 4 } == 5);
    assert(functional::find_last_index(nums[..]) { x => x == 99 } == -1);

    let sum = functional::fold(nums[..], 0) { acc, x => acc + x };
    assert(sum == 31);

    var idx_sum: i64 = 0;
    functional::each_indexed(evens[..]) { i, x => idx_sum += i * 10 + x; };
    assert(idx_sum == (0 + 2) + (10 + 4) + (20 + 6));

    let other: i64[2] = [10, 20];
    var dot: i64 = 0;
    assert(functional::zip_each(evens[..], other[..]) { a, b => dot += a * b; } == 2);
    assert(dot == 100);
    var dot2: i64 = 0;
    assert(functional::zip_each(other[..], evens[..]) { a, b => dot2 += a + b; } == 2);
    assert(dot2 == 36);

    assert(functional::chunk_each(nums[..], 0) { c => let _ = c; } == 0);
    assert(functional::chunk_each(empty[..], 2) { c => let _ = c; } == 0);
    var chunk_total: i64 = 0;
    let nc = functional::chunk_each(nums[..], 4) { c =>
        for j in c.len { chunk_total += c[j]; }
    };
    assert(nc == 2 && chunk_total == 31);

    var filtered: i64[>..] = [];
    assert(functional::filter_into(nums[..], filtered) { x => x >= 6 } == 3);
    assert(filtered.len == 3 && filtered[0] == 6 && filtered[1] == 7 && filtered[2] == 8);

    var mapped: i64[>..] = [];
    assert(functional::map_into(evens[..], mapped) { x => x * 3 } == 3);
    assert(mapped.len == 3 && mapped[0] == 6 && mapped[1] == 12 && mapped[2] == 18);

    var yes: i64[>..] = [];
    var no:  i64[>..] = [];
    let yn = functional::partition_into(nums[..], yes, no) { x => x % 2 == 0 };
    assert(yn == 5 && yes.len == 5 && no.len == 1 && yes.len + no.len == nums.len && no[0] == 7);
}

fn build_cn_name(cn: const u8[:], out: u8[>..]&) {
    var atv_body: u8[>..] = [];
    let _ = asn1::write_oid("2.5.4.3", atv_body);
    asn1::write_tlv(asn1::TAG_UTF8_STR, cn, atv_body);
    var atv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, atv_body[..], atv);
    var rdn: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SET, atv[..], rdn);
    asn1::write_tlv(asn1::TAG_SEQ, rdn[..], out);
}

fn build_alg_seq(oid: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    let _ = asn1::write_oid(oid, body);
    asn1::write_tlv(asn1::TAG_SEQ, body[..], out);
}

fn build_crl_entry(serial: u64, rev_time: const u8[:], add_reason: bool, critical: bool, reason_code: u8, out: u8[>..]&) {
    var body: u8[>..] = [];
    asn1::write_u64(serial, body);
    asn1::write_tlv(asn1::TAG_UTC_TIME, rev_time, body);
    if add_reason {
        var en: u8[>..] = [];
        let rb: u8[1] = [reason_code];
        asn1::write_tlv(crl::TAG_ENUMERATED, rb[..], en);
        var ext_body: u8[>..] = [];
        let _ = asn1::write_oid("2.5.29.21", ext_body);
        if critical {
            let tr: u8[1] = [0xff];
            asn1::write_tlv(asn1::TAG_BOOL, tr[..], ext_body);
        }
        asn1::write_tlv(asn1::TAG_OCTET_STR, en[..], ext_body);
        var ext: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, ext_body[..], ext);
        // Also add a harmless non-reason extension to cover the skip branch
        var ext2_body: u8[>..] = [];
        let _ = asn1::write_oid("2.5.29.24", ext2_body);
        asn1::write_tlv(asn1::TAG_OCTET_STR, "ok", ext2_body);
        asn1::write_tlv(asn1::TAG_SEQ, ext2_body[..], ext);
        asn1::write_tlv(asn1::TAG_SEQ, ext[..], body);
    }
    asn1::write_tlv(asn1::TAG_SEQ, body[..], out);
}

fn build_crl_der(ver_present: bool, outer_oid: const u8[:], inner_oid: const u8[:],
                 issuer_cn: const u8[:], this_u: const u8[:], next_u: const u8[:],
                 entries: const u8[:], add_crl_ext: bool, sig: const u8[:], out: u8[>..]&) {
    out.clear();
    var tbs_body: u8[>..] = [];
    if ver_present { asn1::write_u64(1, tbs_body); }
    build_alg_seq(inner_oid, tbs_body);
    build_cn_name(issuer_cn, tbs_body);
    asn1::write_tlv(asn1::TAG_UTC_TIME, this_u, tbs_body);
    if next_u.len > 0 {
        asn1::write_tlv(asn1::TAG_UTC_TIME, next_u, tbs_body);
    }
    if entries.len > 0 {
        asn1::write_tlv(asn1::TAG_SEQ, entries, tbs_body);
    }
    if add_crl_ext {
        var ext_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, "", ext_seq);
        asn1::write_tlv(0xa0, ext_seq[..], tbs_body);
    }
    var crl_body: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, tbs_body[..], crl_body);
    build_alg_seq(outer_oid, crl_body);
    var bs: u8[>..] = [];
    bs.push(0);
    bs.append(sig);
    asn1::write_tlv(asn1::TAG_BIT_STR, bs[..], crl_body);
    asn1::write_tlv(asn1::TAG_SEQ, crl_body[..], out);
}

fn test_crl() {
    // 1. Real Ed25519 CA + signed v2 CRL (DER + PEM roundtrip)
    let ed_seed: u8[32] = [7; 32];
    var ed_pub: u8[32] = [0; 32];
    ed25519::public_key(ed_seed[..], ed_pub[..]);

    var ed_ca = x509::Certificate { is_ca: true, pub_alg: x509::PUB_ED25519, .. };
    ed_ca.subject_cn.append("Kense Root CA");
    ed_ca.pub_raw.append(ed_pub[..]);

    var entries: u8[>..] = [];
    build_crl_entry(0x2a, "260101000000Z", true, true, crl::REASON_KEY_COMPROMISE as! u8, entries);
    build_crl_entry(0x99, "260102000000Z", false, false, 0, entries);

    // Build TBS first to sign with Ed25519
    var dummy_sig: u8[64]  = [0; 64];
    var pre_der:   u8[>..] = [];
    build_crl_der(true, "1.3.101.112", "1.3.101.112", "Kense Root CA",
                  "260101000000Z", "270101000000Z", entries[..], true, dummy_sig[..], pre_der);
    var tmp_list = crl::RevocationList { .. };
    assert(crl::parse_der(pre_der[..], tmp_list));
    var real_sig: u8[64] = [0; 64];
    ed25519::sign(ed_seed[..], tmp_list.tbs[..], real_sig[..]);

    var signed_der: u8[>..] = [];
    build_crl_der(true, "1.3.101.112", "1.3.101.112", "Kense Root CA",
                  "260101000000Z", "270101000000Z", entries[..], true, real_sig[..], signed_der);

    var pem_buf: u8[>..] = [];
    pem::encode("X509 CRL", signed_der[..], pem_buf);

    var list = crl::RevocationList { .. };
    assert(crl::parse_pem(pem_buf[..], list));
    assert(list.version == 2 && list.sig_alg == x509::SIG_ED25519);
    assert(list.issuer_cn[..] == "Kense Root CA");
    assert(list.entry_count() == 2);
    assert(list.reason_codes[0] == crl::REASON_KEY_COMPROMISE);
    assert(list.reason_codes[1] == crl::REASON_UNSPECIFIED);
    assert(list.verify_signature(ed_ca));

    let mid_time = list.this_update_unix + 3600;
    assert(list.is_fresh(mid_time));
    assert(!list.is_fresh(list.this_update_unix - 1));
    assert(!list.is_fresh(list.next_update_unix));

    // Check certificates: good, revoked, expired CRL, issuer mismatch, invalid sig
    var good_cert = x509::Certificate { .. };
    good_cert.issuer_cn.append("Kense Root CA");
    good_cert.serial.push(0x07);
    assert(list.check_cert(good_cert, ed_ca, mid_time) == crl::STATUS_GOOD);
    assert(!list.is_serial_revoked(""));

    var rev_cert = x509::Certificate { .. };
    rev_cert.issuer_cn.append("Kense Root CA");
    rev_cert.serial.push(0x2a);
    assert(list.check_cert(rev_cert, ed_ca, mid_time) == crl::STATUS_REVOKED);
    assert(list.check_cert(good_cert, ed_ca, list.next_update_unix) == crl::STATUS_EXPIRED_CRL);

    var other_cert = x509::Certificate { .. };
    other_cert.issuer_cn.append("Other CA");
    other_cert.serial.push(0x07);
    assert(list.check_cert(other_cert, ed_ca, mid_time) == crl::STATUS_ISSUER_MISMATCH);

    ed_ca.is_ca = false;
    assert(list.check_cert(good_cert, ed_ca, mid_time) == crl::STATUS_INVALID_SIG);
    ed_ca.is_ca = true;

    // 2. Real ECDSA P-256 CA + signed v1 CRL (no version, no nextUpdate, no extensions)
    let p256_sec: u8[32] = [
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x01,
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
        0x90, 0xa0, 0xb0, 0xc0, 0xd0, 0xe0, 0xf0, 0x02,
    ];
    var p256_pub: u8[65] = [0; 65];
    assert(crypto::p256_public_from_secret(p256_sec[..], p256_pub[..]));
    var ec_ca = x509::Certificate { is_ca: true, pub_alg: x509::PUB_P256, .. };
    ec_ca.subject_cn.append("EC Root");
    ec_ca.pub_raw.append(p256_pub[..]);

    var ec_pre: u8[>..] = [];
    build_crl_der(false, "1.2.840.10045.4.3.2", "1.2.840.10045.4.3.2", "EC Root",
                  "260101000000Z", "", "", false, dummy_sig[..], ec_pre);
    assert(crl::parse_der(ec_pre[..], tmp_list));
    var ec_sig: u8[>..] = [];
    assert(crypto::p256_sign_der(p256_sec[..], p256_pub[..], tmp_list.tbs[..], ec_sig));
    var ec_der: u8[>..] = [];
    build_crl_der(false, "1.2.840.10045.4.3.2", "1.2.840.10045.4.3.2", "EC Root",
                  "260101000000Z", "", "", false, ec_sig[..], ec_der);
    var ec_list = crl::RevocationList { .. };
    assert(crl::parse_der(ec_der[..], ec_list));
    assert(ec_list.version == 1 && !ec_list.has_next_update);
    assert(ec_list.verify_signature(ec_ca));
    assert(ec_list.is_fresh(ec_list.this_update_unix + 999999));

    // 3. RSA branch & mismatched algorithm branch
    var rsa_ca = x509::Certificate { is_ca: true, pub_alg: x509::PUB_RSA, .. };
    rsa_ca.rsa_n.push(0x01); rsa_ca.rsa_e.push(0x03);
    var rsa_der: u8[>..] = [];
    build_crl_der(true, "1.2.840.113549.1.1.11", "1.2.840.113549.1.1.11", "RSA Root",
                  "260101000000Z", "270101000000Z", "", false, dummy_sig[..], rsa_der);
    var rsa_list = crl::RevocationList { .. };
    assert(crl::parse_der(rsa_der[..], rsa_list));
    assert(!rsa_list.verify_signature(rsa_ca)); // invalid RSA sig rejected
    assert(!rsa_list.verify_signature(ed_ca));  // mismatched pub_alg rejected

    // 4. Malformed PEM / DER rejection coverage
    var bad = crl::RevocationList { .. };
    var wrong_pem: u8[>..] = [];
    pem::encode("CERTIFICATE", signed_der[..], wrong_pem);
    assert(!crl::parse_pem(wrong_pem[..], bad));
    assert(!crl::parse_der("", bad));
    assert(!crl::parse_der("\x30\x00\x00", bad)); // trailing byte
    assert(!crl::parse_der("\x30\x02\x05\x00", bad)); // non-SEQ TBS
    assert(!crl::parse_der("\x30\x04\x30\x00\x05\x00", bad)); // non-SEQ alg
    assert(!crl::parse_der("\x30\x06\x30\x00\x30\x00\x05\x00", bad)); // non-BITSTR sig
    assert(!crl::parse_der("\x30\x0a\x30\x00\x30\x00\x03\x02\x00\x01\x05\x00", bad)); // trailing inside root
    assert(!crl::parse_der("\x30\x08\x30\x00\x30\x00\x03\x02\x00\x01", bad)); // bad outer alg OID
    // Unused bits != 0 in signature BIT STRING
    var bad_bs:    u8[>..] = [];
    var outer_alg: u8[>..] = [];
    build_alg_seq("1.3.101.112", outer_alg);
    var b_body: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, "", b_body);
    b_body.append(outer_alg[..]);
    let nonz_bs: u8[2] = [0x01, 0xaa];
    asn1::write_tlv(asn1::TAG_BIT_STR, nonz_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_bs);
    assert(!crl::parse_der(bad_bs[..], bad));
    // Empty TBS
    var emp_tbs: u8[>..] = [];
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, "", b_body);
    b_body.append(outer_alg[..]);
    let z_bs: u8[2] = [0x00, 0xaa];
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], emp_tbs);
    assert(!crl::parse_der(emp_tbs[..], bad));
    // Bad version (version = 2 -> v3 invalid for CRL)
    var bad_v:  u8[>..] = [];
    var tbs_bv: u8[>..] = [];
    asn1::write_u64(2, tbs_bv);
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_v);
    assert(!crl::parse_der(bad_v[..], bad));
    // Version = 1 with truncated TBS after version
    var trunc_v: u8[>..] = [];
    tbs_bv.clear();
    asn1::write_u64(1, tbs_bv);
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], trunc_v);
    assert(!crl::parse_der(trunc_v[..], bad));
    // Non-SEQ inner alg
    var bad_ia: u8[>..] = [];
    tbs_bv.clear();
    asn1::write_tlv(asn1::TAG_NULL, "", tbs_bv);
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_ia);
    assert(!crl::parse_der(bad_ia[..], bad));
    // Mismatched inner vs outer alg OID
    var mis_oid: u8[>..] = [];
    build_crl_der(true, "1.3.101.112", "1.2.840.10045.4.3.2", "CA", "260101000000Z", "", "", false, z_bs[..], mis_oid);
    assert(!crl::parse_der(mis_oid[..], bad));
    // Missing/non-SEQ issuer & bad issuer CN
    var bad_iss: u8[>..] = [];
    tbs_bv.clear();
    build_alg_seq("1.3.101.112", tbs_bv);
    asn1::write_tlv(asn1::TAG_NULL, "", tbs_bv);
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_iss);
    assert(!crl::parse_der(bad_iss[..], bad));
    var bad_iss2: u8[>..] = [];
    tbs_bv.clear();
    build_alg_seq("1.3.101.112", tbs_bv);
    asn1::write_tlv(asn1::TAG_SEQ, "\x05\x00", tbs_bv);
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_iss2);
    assert(!crl::parse_der(bad_iss2[..], bad));
    // Missing thisUpdate & bad thisUpdate
    var bad_tu1: u8[>..] = [];
    tbs_bv.clear();
    build_alg_seq("1.3.101.112", tbs_bv);
    build_cn_name("CA", tbs_bv);
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_tu1);
    assert(!crl::parse_der(bad_tu1[..], bad));
    var bad_tu2: u8[>..] = [];
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "BADTIME", "", "", false, z_bs[..], bad_tu2);
    assert(!crl::parse_der(bad_tu2[..], bad));
    // nextUpdate < thisUpdate & corrupt TLV after thisUpdate
    var bad_nu: u8[>..] = [];
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "270101000000Z", "260101000000Z", "", false, z_bs[..], bad_nu);
    assert(!crl::parse_der(bad_nu[..], bad));
    var bad_after_tu: u8[>..] = [];
    tbs_bv.clear();
    build_alg_seq("1.3.101.112", tbs_bv);
    build_cn_name("CA", tbs_bv);
    asn1::write_tlv(asn1::TAG_UTC_TIME, "260101000000Z", tbs_bv);
    tbs_bv.push(0x30); // truncated TLV
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_after_tu);
    assert(!crl::parse_der(bad_after_tu[..], bad));
    // Corrupt TLV after nextUpdate & bad crlExtensions tag
    var bad_after_nu: u8[>..] = [];
    tbs_bv.clear();
    build_alg_seq("1.3.101.112", tbs_bv);
    build_cn_name("CA", tbs_bv);
    asn1::write_tlv(asn1::TAG_UTC_TIME, "260101000000Z", tbs_bv);
    asn1::write_tlv(asn1::TAG_UTC_TIME, "270101000000Z", tbs_bv);
    tbs_bv.push(0x30); // truncated TLV
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_after_nu);
    assert(!crl::parse_der(bad_after_nu[..], bad));
    var bad_ext_tag: u8[>..] = [];
    tbs_bv.clear();
    build_alg_seq("1.3.101.112", tbs_bv);
    build_cn_name("CA", tbs_bv);
    asn1::write_tlv(asn1::TAG_UTC_TIME, "260101000000Z", tbs_bv);
    asn1::write_tlv(asn1::TAG_UTC_TIME, "270101000000Z", tbs_bv);
    asn1::write_tlv(0xa1, "", tbs_bv); // wrong tag (not 0xa0)
    b_body.clear();
    asn1::write_tlv(asn1::TAG_SEQ, tbs_bv[..], b_body);
    b_body.append(outer_alg[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, z_bs[..], b_body);
    asn1::write_tlv(asn1::TAG_SEQ, b_body[..], bad_ext_tag);
    assert(!crl::parse_der(bad_ext_tag[..], bad));
    // Malformed revokedCertificates entries & entry extensions
    var bad_ent_der: u8[>..] = [];
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "260101000000Z", "", "\x05\x00", false, z_bs[..], bad_ent_der);
    assert(!crl::parse_der(bad_ent_der[..], bad));
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "260101000000Z", "", "\x30\x02\x05\x00", false, z_bs[..], bad_ent_der);
    assert(!crl::parse_der(bad_ent_der[..], bad));
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "260101000000Z", "", "\x30\x03\x02\x01\x01", false, z_bs[..], bad_ent_der);
    assert(!crl::parse_der(bad_ent_der[..], bad));
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "260101000000Z", "", "\x30\x05\x02\x01\x01\x05\x00", false, z_bs[..], bad_ent_der);
    assert(!crl::parse_der(bad_ent_der[..], bad));
    // Bad entry extensions wrapper & bad extension inner TLVs
    var bad_eext: u8[>..] = [];
    asn1::write_u64(5, bad_eext);
    asn1::write_tlv(asn1::TAG_UTC_TIME, "260101000000Z", bad_eext);
    asn1::write_tlv(asn1::TAG_NULL, "", bad_eext);
    var bad_e_seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, bad_eext[..], bad_e_seq);
    build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "260101000000Z", "", bad_e_seq[..], false, z_bs[..], bad_ent_der);
    assert(!crl::parse_der(bad_ent_der[..], bad));
    // Entry extension errors: non-SEQ ext, non-OID, bad OID, missing val, missing after BOOL, non-OCTET, bad ENUM
    for bad_inner in [
        "\x05\x00",
        "\x30\x02\x05\x00",
        "\x30\x02\x06\x00",
        "\x30\x05\x06\x03\x55\x1d\x15",
        "\x30\x08\x06\x03\x55\x1d\x15\x01\x01\xff",
        "\x30\x07\x06\x03\x55\x1d\x15\x05\x00",
        "\x30\x09\x06\x03\x55\x1d\x15\x04\x02\x05\x00",
    ] {
        var b_ext: u8[>..] = [];
        asn1::write_u64(5, b_ext);
        asn1::write_tlv(asn1::TAG_UTC_TIME, "260101000000Z", b_ext);
        asn1::write_tlv(asn1::TAG_SEQ, bad_inner, b_ext);
        var b_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, b_ext[..], b_seq);
        var b_der: u8[>..] = [];
        build_crl_der(false, "1.3.101.112", "1.3.101.112", "CA", "260101000000Z", "", b_seq[..], false, z_bs[..], b_der);
        var b_list = crl::RevocationList { .. };
        assert(!crl::parse_der(b_der[..], b_list));
    }
}

fn test_http_signature() {
    let payload = "{\"event\":\"invoice.paid\",\"amount\":4200}";
    var hdr: u8[>..] = [];
    assert(!http_signature::sign_header("", 1000, payload, hdr));
    assert(!http_signature::sign_header("sec_1", -1, payload, hdr));
    assert(http_signature::sign_header("sec_1", 1700000000, payload, hdr));
    assert(http_signature::verify_header("sec_1", hdr[..], payload, 1700000100, 300) == http_signature::VERIFY_OK);
    // Future skew within window
    assert(http_signature::verify_header("sec_1", hdr[..], payload, 1699999800, 300) == http_signature::VERIFY_OK);
    // Skew exceeded (past and future)
    assert(http_signature::verify_header("sec_1", hdr[..], payload, 1700000301, 300) == http_signature::VERIFY_SKEW_EXCEEDED);
    assert(http_signature::verify_header("sec_1", hdr[..], payload, 1699999699, 300) == http_signature::VERIFY_SKEW_EXCEEDED);
    // Tampered payload or wrong secret
    assert(http_signature::verify_header("sec_1", hdr[..], "{\"event\":\"tampered\"}", 1700000000, 300) == http_signature::VERIFY_INVALID_SIG);
    assert(http_signature::verify_header("wrong", hdr[..], payload, 1700000000, 300) == http_signature::VERIFY_INVALID_SIG);
    // Empty payload signing
    var empty_hdr: u8[>..] = [];
    assert(http_signature::sign_header("sec_1", 1700000000, "", empty_hdr));
    assert(http_signature::verify_header("sec_1", empty_hdr[..], "", 1700000000, 300) == http_signature::VERIFY_OK);

    // Dual-signature header during rotation (`t=...,v1=<old>,v1=<new>`)
    var hdr_new: u8[>..] = [];
    assert(http_signature::sign_header("sec_2", 1700000000, payload, hdr_new));
    let v1_pos = find(hdr_new[..], ",v1=");
    var dual: u8[>..] = [];
    format(dual, hdr[..], hdr_new[v1_pos..]);
    assert(http_signature::verify_header("sec_2", dual[..], payload, 1700000010, 300) == http_signature::VERIFY_OK);

    // Fluent Verifier + dual-secret rotation
    var ver = http_signature::Verifier { .. };
    let _ = ver.with_active("sec_2").with_previous("sec_1").with_max_skew(300);
    assert(ver.verify(hdr[..], payload, 1700000010) == http_signature::VERIFY_OK);
    assert(ver.verify(hdr_new[..], payload, 1700000010) == http_signature::VERIFY_OK);
    assert(ver.verify(hdr[..], payload, 1700000900) == http_signature::VERIFY_SKEW_EXCEEDED);
    assert(http_signature::verify_rotating("sec_2", "", hdr[..], payload, 1700000010, 300) == http_signature::VERIFY_INVALID_SIG);

    // Malformed headers & edge cases (100% branch coverage)
    assert(!http_signature::within_skew(-1, 10, 5));
    assert(!http_signature::ct_eq_bytes("ab", "abc"));
    assert(http_signature::verify_header("", hdr[..], payload, 10, 5) == http_signature::VERIFY_MALFORMED);
    for bad_h in [
        "",
        "t=10,,v1=0000000000000000000000000000000000000000000000000000000000000000",
        "noequals",
        "t=",
        "t=abc,v1=0000000000000000000000000000000000000000000000000000000000000000",
        "t=9999999999999999999,v1=0000000000000000000000000000000000000000000000000000000000000000",
        "t=12345678901234567890,v1=0000000000000000000000000000000000000000000000000000000000000000",
        "t=10,t=10,v1=0000000000000000000000000000000000000000000000000000000000000000",
        "t=10,v1=short",
        "t=10,v1=ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ",
        "t=10,v2=0000000000000000000000000000000000000000000000000000000000000000",
        "t=10",
    ] {
        assert(http_signature::verify_header("sec_1", bad_h, payload, 10, 300) == http_signature::VERIFY_MALFORMED);
    }

    // Fluent RFC 9110 WWW-Authenticate ChallengeBuilder + sticky-error safety
    var cb = http_signature::ChallengeBuilder { .. };
    var ch: u8[>..] = [];
    assert(cb.scheme("Bearer").param("realm", "kense").param("error", "invalid_token").build(ch));
    assert(ch[..] == "Bearer realm=\"kense\", error=\"invalid_token\"");

    var cb_bad1 = http_signature::ChallengeBuilder { .. };
    var out_bad: u8[>..] = [];
    assert(!cb_bad1.scheme("").build(out_bad));
    var cb_bad2 = http_signature::ChallengeBuilder { .. };
    assert(!cb_bad2.scheme("Bad Scheme").build(out_bad));
    var cb_bad3 = http_signature::ChallengeBuilder { .. };
    assert(!cb_bad3.param("realm", "x").build(out_bad));
    var cb_bad4 = http_signature::ChallengeBuilder { .. };
    assert(!cb_bad4.scheme("Bearer").param("bad key", "x").build(out_bad));
    var cb_bad5 = http_signature::ChallengeBuilder { .. };
    assert(!cb_bad5.scheme("Bearer").param("realm", "a\"b").build(out_bad));
}

fn main() {
    test_functional();
    test_crl();
    test_http_signature();
    print("stdlib_ga_m8 ok");
}
