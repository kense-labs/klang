// The K standard library: `crypto.pkcs8` — pure-K RFC 5958 PKCS#8 PrivateKeyInfo,
// RFC 5280 SubjectPublicKeyInfo (SPKI) for Ed25519 & P-256, and RFC 2986 PKCS#10
// Certificate Signing Request (CSR) fluent builder & Ed25519 self-signature verifier.

namespace pkcs8;

import std;
import encoding.asn1;
import encoding.pem;
import crypto.ed25519;

const KEY_ED25519: i32 = 1;
const KEY_P256:    i32 = 2;

const OID_ED25519:    const u8[:] = "1.3.101.112";
const OID_EC_PUBKEY:  const u8[:] = "1.2.840.10045.2.1";
const OID_PRIME256V1: const u8[:] = "1.2.840.10045.3.1.7";
const OID_CN:         const u8[:] = "2.5.4.3";
const OID_ORG:        const u8[:] = "2.5.4.10";
const OID_EXT_REQ:    const u8[:] = "1.2.840.113549.1.9.14";
const OID_SAN:        const u8[:] = "2.5.29.17";

fn encode_alg_ed25519(out: u8[>..]&) {
    var inner: u8[>..] = [];
    let _ = asn1::write_oid(OID_ED25519, inner);
    asn1::write_tlv(asn1::TAG_SEQ, inner[..], out);
}

fn encode_alg_p256(out: u8[>..]&) {
    var inner: u8[>..] = [];
    let _ = asn1::write_oid(OID_EC_PUBKEY, inner);
    let _ = asn1::write_oid(OID_PRIME256V1, inner);
    asn1::write_tlv(asn1::TAG_SEQ, inner[..], out);
}

fn parse_alg_id(seq_val: const u8[:], kind_out: i32&) -> bool {
    var oid_tlv = asn1::Tlv { .. };
    if !asn1::read_tlv(seq_val, 0, oid_tlv) || oid_tlv.tag != asn1::TAG_OID { return false; }
    var oid: u8[>..] = [];
    if !asn1::decode_oid(seq_val[oid_tlv.value_off..oid_tlv.next_off], oid) { return false; }
    if oid[..] == OID_ED25519 {
        if oid_tlv.next_off != seq_val.len { return false; }
        kind_out = KEY_ED25519;
        return true;
    }
    if oid[..] == OID_EC_PUBKEY {
        var curve_tlv = asn1::Tlv { .. };
        if !asn1::read_tlv(seq_val, oid_tlv.next_off, curve_tlv) ||
           curve_tlv.tag != asn1::TAG_OID || curve_tlv.next_off != seq_val.len {
            return false;
        }
        var curve: u8[>..] = [];
        if !asn1::decode_oid(seq_val[curve_tlv.value_off..curve_tlv.next_off], curve) { return false; }
        if curve[..] != OID_PRIME256V1 { return false; }
        kind_out = KEY_P256;
        return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// RFC 5958 PKCS#8 PrivateKeyInfo (Ed25519 & P-256)
// ---------------------------------------------------------------------------

fn encode_ed25519_private_der(seed32: const u8[:], out: u8[>..]&) -> bool {
    if seed32.len != 32 { return false; }
    var inner: u8[>..] = [];
    asn1::write_u64(0, inner);
    encode_alg_ed25519(inner);
    var curve_priv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_OCTET_STR, seed32, curve_priv);
    asn1::write_tlv(asn1::TAG_OCTET_STR, curve_priv[..], inner);
    asn1::write_tlv(asn1::TAG_SEQ, inner[..], out);
    return true;
}

fn encode_ed25519_private_pem(seed32: const u8[:], out: u8[>..]&) -> bool {
    var der: u8[>..] = [];
    if !encode_ed25519_private_der(seed32, der) { return false; }
    pem::encode("PRIVATE KEY", der[..], out);
    return true;
}

fn encode_p256_private_der(priv32: const u8[:], out: u8[>..]&) -> bool {
    if priv32.len != 32 { return false; }
    var ec_inner: u8[>..] = [];
    asn1::write_u64(1, ec_inner);
    asn1::write_tlv(asn1::TAG_OCTET_STR, priv32, ec_inner);
    var ec_seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, ec_inner[..], ec_seq);

    var inner: u8[>..] = [];
    asn1::write_u64(0, inner);
    encode_alg_p256(inner);
    asn1::write_tlv(asn1::TAG_OCTET_STR, ec_seq[..], inner);
    asn1::write_tlv(asn1::TAG_SEQ, inner[..], out);
    return true;
}

fn encode_p256_private_pem(priv32: const u8[:], out: u8[>..]&) -> bool {
    var der: u8[>..] = [];
    if !encode_p256_private_der(priv32, der) { return false; }
    pem::encode("PRIVATE KEY", der[..], out);
    return true;
}

fn parse_private_der(der: const u8[:], kind_out: i32&, raw_key_out: u8[>..]&) -> bool {
    raw_key_out.clear();
    var top = asn1::Tlv { .. };
    if !asn1::read_tlv(der, 0, top) || top.tag != asn1::TAG_SEQ || top.next_off != der.len {
        return false;
    }
    let body = der[top.value_off..top.next_off];
    var ver_tlv = asn1::Tlv { .. };
    var ver: u64 = 0;
    if !asn1::read_tlv(body, 0, ver_tlv) || ver_tlv.tag != asn1::TAG_INT ||
       !asn1::decode_u64(body[ver_tlv.value_off..ver_tlv.next_off], ver) || ver != 0 {
        return false;
    }
    var alg_tlv = asn1::Tlv { .. };
    if !asn1::read_tlv(body, ver_tlv.next_off, alg_tlv) || alg_tlv.tag != asn1::TAG_SEQ {
        return false;
    }
    var kind: i32 = 0;
    if !parse_alg_id(body[alg_tlv.value_off..alg_tlv.next_off], kind) { return false; }

    var pk_tlv = asn1::Tlv { .. };
    if !asn1::read_tlv(body, alg_tlv.next_off, pk_tlv) || pk_tlv.tag != asn1::TAG_OCTET_STR {
        return false;
    }
    let pk_bytes = body[pk_tlv.value_off..pk_tlv.next_off];
    if kind == KEY_ED25519 {
        var inner_os = asn1::Tlv { .. };
        if !asn1::read_tlv(pk_bytes, 0, inner_os) || inner_os.tag != asn1::TAG_OCTET_STR ||
           inner_os.value_len != 32 || inner_os.next_off != pk_bytes.len {
            return false;
        }
        kind_out = KEY_ED25519;
        raw_key_out.append(pk_bytes[inner_os.value_off..inner_os.next_off]);
        return true;
    }
    // RFC 5915 ECPrivateKey inside PKCS#8 OCTET STRING
    var ec_top = asn1::Tlv { .. };
    if !asn1::read_tlv(pk_bytes, 0, ec_top) || ec_top.tag != asn1::TAG_SEQ ||
       ec_top.next_off != pk_bytes.len {
        return false;
    }
    let ec_body = pk_bytes[ec_top.value_off..ec_top.next_off];
    var ec_ver_tlv = asn1::Tlv { .. };
    var ec_ver: u64 = 0;
    if !asn1::read_tlv(ec_body, 0, ec_ver_tlv) || ec_ver_tlv.tag != asn1::TAG_INT ||
       !asn1::decode_u64(ec_body[ec_ver_tlv.value_off..ec_ver_tlv.next_off], ec_ver) || ec_ver != 1 {
        return false;
    }
    var ec_key = asn1::Tlv { .. };
    if !asn1::read_tlv(ec_body, ec_ver_tlv.next_off, ec_key) ||
       ec_key.tag != asn1::TAG_OCTET_STR || ec_key.value_len != 32 {
        return false;
    }
    kind_out = KEY_P256;
    raw_key_out.append(ec_body[ec_key.value_off..ec_key.next_off]);
    return true;
}

fn parse_private_pem(pem_src: const u8[:], kind_out: i32&, raw_key_out: u8[>..]&) -> bool {
    var label: u8[>..] = [];
    var der:   u8[>..] = [];
    if !pem::decode(pem_src, label, der) || label[..] != "PRIVATE KEY" { return false; }
    return parse_private_der(der[..], kind_out, raw_key_out);
}

// ---------------------------------------------------------------------------
// RFC 5280 SubjectPublicKeyInfo (SPKI)
// ---------------------------------------------------------------------------

fn encode_spki_bits(alg_ed: bool, pub_raw: const u8[:], out: u8[>..]&) {
    var inner: u8[>..] = [];
    if alg_ed { encode_alg_ed25519(inner); } else { encode_alg_p256(inner); }
    var bs: u8[>..] = [];
    bs.push(0); // 0 unused bits
    bs.append(pub_raw);
    asn1::write_tlv(asn1::TAG_BIT_STR, bs[..], inner);
    asn1::write_tlv(asn1::TAG_SEQ, inner[..], out);
}

fn encode_ed25519_public_der(pub32: const u8[:], out: u8[>..]&) -> bool {
    if pub32.len != 32 { return false; }
    encode_spki_bits(true, pub32, out);
    return true;
}

fn encode_ed25519_public_pem(pub32: const u8[:], out: u8[>..]&) -> bool {
    var der: u8[>..] = [];
    if !encode_ed25519_public_der(pub32, der) { return false; }
    pem::encode("PUBLIC KEY", der[..], out);
    return true;
}

fn encode_p256_public_der(pub65: const u8[:], out: u8[>..]&) -> bool {
    if pub65.len != 65 || pub65[0] != 0x04 { return false; }
    encode_spki_bits(false, pub65, out);
    return true;
}

fn encode_p256_public_pem(pub65: const u8[:], out: u8[>..]&) -> bool {
    var der: u8[>..] = [];
    if !encode_p256_public_der(pub65, der) { return false; }
    pem::encode("PUBLIC KEY", der[..], out);
    return true;
}

fn parse_public_der(der: const u8[:], kind_out: i32&, raw_pub_out: u8[>..]&) -> bool {
    raw_pub_out.clear();
    var top = asn1::Tlv { .. };
    if !asn1::read_tlv(der, 0, top) || top.tag != asn1::TAG_SEQ || top.next_off != der.len {
        return false;
    }
    let body = der[top.value_off..top.next_off];
    var alg_tlv = asn1::Tlv { .. };
    if !asn1::read_tlv(body, 0, alg_tlv) || alg_tlv.tag != asn1::TAG_SEQ { return false; }
    var kind: i32 = 0;
    if !parse_alg_id(body[alg_tlv.value_off..alg_tlv.next_off], kind) { return false; }

    var bs = asn1::Tlv { .. };
    if !asn1::read_tlv(body, alg_tlv.next_off, bs) || bs.tag != asn1::TAG_BIT_STR ||
       bs.next_off != body.len || bs.value_len < 2 || body[bs.value_off] != 0 {
        return false;
    }
    let key_bytes = body[bs.value_off + 1..bs.next_off];
    let want: i64 = if kind == KEY_ED25519 { 32 } else { 65 };
    if key_bytes.len != want { return false; }
    kind_out = kind;
    raw_pub_out.append(key_bytes);
    return true;
}

fn parse_public_pem(pem_src: const u8[:], kind_out: i32&, raw_pub_out: u8[>..]&) -> bool {
    var label: u8[>..] = [];
    var der:   u8[>..] = [];
    if !pem::decode(pem_src, label, der) || label[..] != "PUBLIC KEY" { return false; }
    return parse_public_der(der[..], kind_out, raw_pub_out);
}

// ---------------------------------------------------------------------------
// RFC 2986 PKCS#10 Certificate Signing Request (CSR) Builder & Verifier
// ---------------------------------------------------------------------------

root struct CsrBuilder {
    cn_val:   u8[>..]  = [],
    org_val:  u8[>..]  = [],
    san_pool: u8[>..]  = [],
    san_offs: i64[>..] = [],
    san_lens: i64[>..] = [],
    failed:   bool     = false,
}

fn cn(b: CsrBuilder&, name: const u8[:]) -> CsrBuilder& {
    if name.len == 0 || name.len > 64 {
        b.failed = true;
        return b;
    }
    b.cn_val.clear();
    b.cn_val.append(name);
    return b;
}

fn org(b: CsrBuilder&, name: const u8[:]) -> CsrBuilder& {
    if name.len == 0 || name.len > 64 {
        b.failed = true;
        return b;
    }
    b.org_val.clear();
    b.org_val.append(name);
    return b;
}

fn san_dns(b: CsrBuilder&, dns: const u8[:]) -> CsrBuilder& {
    if dns.len == 0 || dns.len > 253 {
        b.failed = true;
        return b;
    }
    let off = b.san_pool.len;
    b.san_pool.append(dns);
    b.san_offs.push(off);
    b.san_lens.push(dns.len);
    return b;
}

fn encode_rdn(oid: const u8[:], val: const u8[:], out: u8[>..]&) {
    var atv: u8[>..] = [];
    let _ = asn1::write_oid(oid, atv);
    asn1::write_tlv(asn1::TAG_UTF8_STR, val, atv);
    var seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, atv[..], seq);
    asn1::write_tlv(asn1::TAG_SET, seq[..], out);
}

fn sign_ed25519_der(b: CsrBuilder&, seed32: const u8[:], out: u8[>..]&) -> bool {
    if b.failed || b.cn_val.len == 0 || seed32.len != 32 { return false; }
    var pub32: u8[32] = [0; 32];
    if !ed25519::public_key(seed32, pub32[..]) { return false; }

    // CertificationRequestInfo ::= SEQUENCE { version(0), subject, subjectPKInfo, attributes[0] }
    var cri_body: u8[>..] = [];
    asn1::write_u64(0, cri_body);

    var subj_inner: u8[>..] = [];
    if b.org_val.len > 0 { encode_rdn(OID_ORG, b.org_val[..], subj_inner); }
    encode_rdn(OID_CN, b.cn_val[..], subj_inner);
    asn1::write_tlv(asn1::TAG_SEQ, subj_inner[..], cri_body);

    encode_spki_bits(true, pub32[..], cri_body);

    var attrs_inner: u8[>..] = [];
    if b.san_offs.len > 0 {
        var gn_inner: u8[>..] = [];
        for i in b.san_offs.len {
            let off = b.san_offs[i];
            asn1::write_tlv(0x82, b.san_pool[off..off + b.san_lens[i]], gn_inner);
        }
        var san_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, gn_inner[..], san_seq);

        var ext_inner: u8[>..] = [];
        let _ = asn1::write_oid(OID_SAN, ext_inner);
        asn1::write_tlv(asn1::TAG_OCTET_STR, san_seq[..], ext_inner);
        var ext_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, ext_inner[..], ext_seq);
        var exts_seq: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SEQ, ext_seq[..], exts_seq);

        var attr_set: u8[>..] = [];
        asn1::write_tlv(asn1::TAG_SET, exts_seq[..], attr_set);
        var attr_inner: u8[>..] = [];
        let _ = asn1::write_oid(OID_EXT_REQ, attr_inner);
        attr_inner.append(attr_set[..]);
        asn1::write_tlv(asn1::TAG_SEQ, attr_inner[..], attrs_inner);
    }
    asn1::write_tlv(0xa0, attrs_inner[..], cri_body);

    var cri_der: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, cri_body[..], cri_der);

    var sig: u8[64] = [0; 64];
    if !ed25519::sign(seed32, cri_der[..], sig[..]) { return false; }

    var csr_body: u8[>..] = [];
    csr_body.append(cri_der[..]);
    encode_alg_ed25519(csr_body);
    var sig_bs: u8[>..] = [];
    sig_bs.push(0);
    sig_bs.append(sig[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, sig_bs[..], csr_body);
    asn1::write_tlv(asn1::TAG_SEQ, csr_body[..], out);
    return true;
}

fn sign_ed25519_pem(b: CsrBuilder&, seed32: const u8[:], out: u8[>..]&) -> bool {
    var der: u8[>..] = [];
    if !sign_ed25519_der(b, seed32, der) { return false; }
    pem::encode("CERTIFICATE REQUEST", der[..], out);
    return true;
}

root struct ParsedCsr {
    cn:       u8[>..]  = [],
    org:      u8[>..]  = [],
    pub_key:  u8[>..]  = [],
    san_pool: u8[>..]  = [],
    san_offs: i64[>..] = [],
    san_lens: i64[>..] = [],
}

fn san_count(c: ParsedCsr&) -> i64 { return c.san_offs.len; }

fn san_at(c: ParsedCsr&, idx: i64) -> const u8[:] {
    let off = c.san_offs[idx];
    return c.san_pool[off..off + c.san_lens[idx]];
}

fn parse_subject_rdns(subj: const u8[:], out: ParsedCsr&) -> bool {
    var pos: i64 = 0;
    while pos < subj.len {
        var rdn = asn1::Tlv { .. };
        if !asn1::read_tlv(subj, pos, rdn) || rdn.tag != asn1::TAG_SET { return false; }
        let set_bytes = subj[rdn.value_off..rdn.next_off];
        var atv = asn1::Tlv { .. };
        if !asn1::read_tlv(set_bytes, 0, atv) || atv.tag != asn1::TAG_SEQ { return false; }
        let atv_b = set_bytes[atv.value_off..atv.next_off];
        var o_tlv = asn1::Tlv { .. };
        var v_tlv = asn1::Tlv { .. };
        if !asn1::read_tlv(atv_b, 0, o_tlv) || o_tlv.tag != asn1::TAG_OID ||
           !asn1::read_tlv(atv_b, o_tlv.next_off, v_tlv) {
            return false;
        }
        var oid: u8[>..] = [];
        if !asn1::decode_oid(atv_b[o_tlv.value_off..o_tlv.next_off], oid) { return false; }
        let v_bytes = atv_b[v_tlv.value_off..v_tlv.next_off];
        if oid[..] == OID_CN {
            out.cn.clear();
            out.cn.append(v_bytes);
        } else if oid[..] == OID_ORG {
            out.org.clear();
            out.org.append(v_bytes);
        }
        pos = rdn.next_off;
    }
    return true;
}

fn parse_csr_attrs(attrs: const u8[:], out: ParsedCsr&) -> bool {
    var pos: i64 = 0;
    while pos < attrs.len {
        var attr = asn1::Tlv { .. };
        if !asn1::read_tlv(attrs, pos, attr) || attr.tag != asn1::TAG_SEQ { return false; }
        let ab = attrs[attr.value_off..attr.next_off];
        var ao = asn1::Tlv { .. };
        var aset = asn1::Tlv { .. };
        if !asn1::read_tlv(ab, 0, ao) || ao.tag != asn1::TAG_OID ||
           !asn1::read_tlv(ab, ao.next_off, aset) || aset.tag != asn1::TAG_SET {
            return false;
        }
        var oid: u8[>..] = [];
        if !asn1::decode_oid(ab[ao.value_off..ao.next_off], oid) { return false; }
        if oid[..] == OID_EXT_REQ {
            let sb = ab[aset.value_off..aset.next_off];
            var exts = asn1::Tlv { .. };
            if !asn1::read_tlv(sb, 0, exts) || exts.tag != asn1::TAG_SEQ { return false; }
            let eb = sb[exts.value_off..exts.next_off];
            var ep: i64 = 0;
            while ep < eb.len {
                var ext = asn1::Tlv { .. };
                if !asn1::read_tlv(eb, ep, ext) || ext.tag != asn1::TAG_SEQ { return false; }
                let exb = eb[ext.value_off..ext.next_off];
                var eo = asn1::Tlv { .. };
                var ev = asn1::Tlv { .. };
                if !asn1::read_tlv(exb, 0, eo) || eo.tag != asn1::TAG_OID ||
                   !asn1::read_tlv(exb, eo.next_off, ev) || ev.tag != asn1::TAG_OCTET_STR {
                    return false;
                }
                var eoid: u8[>..] = [];
                if !asn1::decode_oid(exb[eo.value_off..eo.next_off], eoid) { return false; }
                if eoid[..] == OID_SAN {
                    let san_raw = exb[ev.value_off..ev.next_off];
                    var gn_seq = asn1::Tlv { .. };
                    if !asn1::read_tlv(san_raw, 0, gn_seq) || gn_seq.tag != asn1::TAG_SEQ {
                        return false;
                    }
                    let gnb = san_raw[gn_seq.value_off..gn_seq.next_off];
                    var gp: i64 = 0;
                    while gp < gnb.len {
                        var gn = asn1::Tlv { .. };
                        if !asn1::read_tlv(gnb, gp, gn) { return false; }
                        if gn.tag == 0x82 {
                            let off = out.san_pool.len;
                            out.san_pool.append(gnb[gn.value_off..gn.next_off]);
                            out.san_offs.push(off);
                            out.san_lens.push(gn.value_len);
                        }
                        gp = gn.next_off;
                    }
                }
                ep = ext.next_off;
            }
        }
        pos = attr.next_off;
    }
    return true;
}

// Parse an RFC 2986 DER CSR and cryptographically verify its Ed25519 self-signature.
fn parse_and_verify_csr_der(der: const u8[:], out: ParsedCsr&) -> bool {
    out.cn.clear();
    out.org.clear();
    out.pub_key.clear();
    out.san_pool.clear();
    out.san_offs.clear();
    out.san_lens.clear();

    var top = asn1::Tlv { .. };
    if !asn1::read_tlv(der, 0, top) || top.tag != asn1::TAG_SEQ || top.next_off != der.len {
        return false;
    }
    let body = der[top.value_off..top.next_off];
    var cri = asn1::Tlv { .. };
    if !asn1::read_tlv(body, 0, cri) || cri.tag != asn1::TAG_SEQ { return false; }
    let cri_der = body[0..cri.next_off];
    let cri_body = body[cri.value_off..cri.next_off];

    var alg = asn1::Tlv { .. };
    if !asn1::read_tlv(body, cri.next_off, alg) || alg.tag != asn1::TAG_SEQ { return false; }
    var sig_kind: i32 = 0;
    if !parse_alg_id(body[alg.value_off..alg.next_off], sig_kind) || sig_kind != KEY_ED25519 {
        return false;
    }

    var sig_bs = asn1::Tlv { .. };
    if !asn1::read_tlv(body, alg.next_off, sig_bs) || sig_bs.tag != asn1::TAG_BIT_STR ||
       sig_bs.next_off != body.len || sig_bs.value_len != 65 || body[sig_bs.value_off] != 0 {
        return false;
    }
    let sig_bytes = body[sig_bs.value_off + 1..sig_bs.next_off];

    // Parse CertificationRequestInfo
    var ver_tlv = asn1::Tlv { .. };
    var ver: u64 = 0;
    if !asn1::read_tlv(cri_body, 0, ver_tlv) || ver_tlv.tag != asn1::TAG_INT ||
       !asn1::decode_u64(cri_body[ver_tlv.value_off..ver_tlv.next_off], ver) || ver != 0 {
        return false;
    }
    var subj = asn1::Tlv { .. };
    if !asn1::read_tlv(cri_body, ver_tlv.next_off, subj) || subj.tag != asn1::TAG_SEQ {
        return false;
    }
    if !parse_subject_rdns(cri_body[subj.value_off..subj.next_off], out) { return false; }

    var spki = asn1::Tlv { .. };
    if !asn1::read_tlv(cri_body, subj.next_off, spki) || spki.tag != asn1::TAG_SEQ {
        return false;
    }
    var pk_kind: i32 = 0;
    if !parse_public_der(cri_body[subj.next_off..spki.next_off], pk_kind, out.pub_key) ||
       pk_kind != KEY_ED25519 {
        return false;
    }

    var attrs = asn1::Tlv { .. };
    if !asn1::read_tlv(cri_body, spki.next_off, attrs) || attrs.tag != 0xa0 ||
       attrs.next_off != cri_body.len {
        return false;
    }
    if !parse_csr_attrs(cri_body[attrs.value_off..attrs.next_off], out) { return false; }

    return ed25519::verify(out.pub_key[..], cri_der, sig_bytes);
}

fn parse_and_verify_csr_pem(pem_src: const u8[:], out: ParsedCsr&) -> bool {
    var label: u8[>..] = [];
    var der:   u8[>..] = [];
    if !pem::decode(pem_src, label, der) || label[..] != "CERTIFICATE REQUEST" { return false; }
    return parse_and_verify_csr_der(der[..], out);
}
