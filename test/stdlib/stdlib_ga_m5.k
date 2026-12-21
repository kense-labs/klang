// Enterprise GA M5 (Wave 16) E2E test suite:
// 1. crypto.x509: real OpenSSL RSA-2048, ECDSA P-256 & Ed25519 X.509 v3 certs,
//    UTCTime/GeneralizedTime, RFC 6125 wildcard hostname matching, signature verification
// 2. jwt: asymmetric OIDC/JWS RS256, PS256, ES256, EdDSA + HS256/HS512 regression
// 3. resilience: CircuitBreaker FSM, overflow-safe exponential backoff + jitter, RetryBudget

import std;
import crypto;
import crypto.x509;
import crypto.ed25519;
import encoding.asn1;
import jwt;
import resilience;

const RSA_CERT_PEM: const u8[:] = "-----BEGIN CERTIFICATE-----\nMIIC6TCCAdGgAwIBAgIJAKbEWNPMwBxNMA0GCSqGSIb3DQEBCwUAMBgxFjAUBgNV\nBAMMDWFwaS5rbGFuZy5kZXYwHhcNMjYxMjE4MDEyNDQzWhcNMzYxMjE1MDEyNDQz\nWjAYMRYwFAYDVQQDDA1hcGkua2xhbmcuZGV2MIIBIjANBgkqhkiG9w0BAQEFAAOC\nAQ8AMIIBCgKCAQEAqZu+WGlnZftRHQpyuLqoY/gyGPXjw542/q3a/cSRSBRbs4bT\nZKPycDtOUKkhVNnFcO7qKlPW+l7ahUjSwzjfkeclTgeDlqhYxl744XQ+smvlTejD\n7KxjyCdx8EP0P/5XAJPYvP4+Ji3JBM3hgBzN9yPaIbEylfxm+FuJNGwl9rm6+PUg\nk0lDr/OawkZi4BZX60gUl3QUIXwGUGBwubiHa+wwv5MFhE74u+ytv+SOUTVsnR+5\n8yi6mY3gLp+Rw07EsWSAmPCHPeQRsr0l0YAFpRnEGZO09BuBe3lwLj4OsrX5ZzJm\nzZT3v2c2qDQbxyvBdyWlN5VLqX3sI8c612r8pQIDAQABozYwNDAPBgNVHRMBAf8E\nBTADAQH/MCEGA1UdEQQaMBiCCyoua2xhbmcuZGV2gglrbGFuZy5kZXYwDQYJKoZI\nhvcNAQELBQADggEBAGUMGySQiznCEtJvnZ3kRuE6UmY4EY4SEOekhTwXQsrKXEoX\nHT/cdqf+wmqKMuvBvqZRtDZ+ZYfZ3AaJMvBmZHmGy4DJW7Zo5fnjjqSMxNplk+qh\nc1BL42sDI+CmHLqNpQogh1J8qsue9dgX8ck3pVJgGarBovoLfTUM8i9V7dmEsD/m\npDfgluH5QUU6Ox4tCVJzCk3hU0yrOP8qqO5vpp6B4SKf+udwWZeV4/MbSZcMLtXC\n1yolWkmC63ILLr88BMC1UpQ2YCcceDWsF6fySLGLGLPoUIJ0FpOE6A67UlKmwmwn\nyMbNSffGwceHS2knLwZyXHCZWANKlZpey+aTTlY=\n-----END CERTIFICATE-----\n";

const EC_CERT_PEM: const u8[:] = "-----BEGIN CERTIFICATE-----\nMIIBbDCCARGgAwIBAgIUaVooKlAUUyVViiIY/IaRC8HpkicwCgYIKoZIzj0EAwIw\nHTEbMBkGA1UEAwwScDI1Ni5zZXJ2aWNlLmxvY2FsMB4XDTI2MTIxODAxMjQ1NloX\nDTM2MTIxNTAxMjQ1NlowHTEbMBkGA1UEAwwScDI1Ni5zZXJ2aWNlLmxvY2FsMFkw\nEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE+pZu4Kq0tTqyfuq7QQrenS8SyKoEMH9I\nWqs4PTVMUEx1NriZzjhf6J0xzICuvh6sYRGUxLr8RbB4DDXlwKVb5KMvMC0wDAYD\nVR0TAQH/BAIwADAdBgNVHQ4EFgQUQQgt4NejqQStT7I/yIc778O33RowCgYIKoZI\nzj0EAwIDSQAwRgIhAI6UWyGuvZzFLu+sy5npxA+tOHSXKkaX4KfzeiU9sNAIAiEA\nhtiuQxJa5MpANHupWaneL/SxYLXCLouEpRlQOcwLL6Q=\n-----END CERTIFICATE-----\n";

const ED_CERT_PEM: const u8[:] = "-----BEGIN CERTIFICATE-----\nMIIBRDCB96ADAgECAhR41ZS4RBmuJo/uo6x+tED/oDLS5zAFBgMrZXAwFzEVMBMG\nA1UEAwwMZWQua2xhbmcuZGV2MCAXDTI2MTIxODAxMjQ1NloYDzIwNTkxMDI2MDEy\nNDU2WjAXMRUwEwYDVQQDDAxlZC5rbGFuZy5kZXYwKjAFBgMrZXADIQBj/v/u1PJW\nXAM6FDfNJZWzTpBJDehwYeB222vGwJxNxaNTMFEwHQYDVR0OBBYEFLaBYvnXHYms\nE1XkeiNySAQC7vPzMB8GA1UdIwQYMBaAFLaBYvnXHYmsE1XkeiNySAQC7vPzMA8G\nA1UdEwEB/wQFMAMBAf8wBQYDK2VwA0EACYcpW+tKmw+G5TMrGfWQfnkqX89YENVB\nRs2cz5Tkpx3UfFwpb88XcZ2pu9SnhkB4jKiUW+OsSJqEDHAeZr+FBA==\n-----END CERTIFICATE-----\n";

const JWT_RSA_MOD_HEX: const u8[:] = "a298f8aa5566309547b3feea628d13a0ada7c5e8b89a62242a473265825360949a1b88d588209701a16087795907fb0f8661d5acc7be4c1f64d58b08ba40219eca98c81230b10e59b369c2c40cab9a63b97530a11f0a6b497a23d72717d5031a3a35c04cfcf4a5951705f2000075428a30401ad1102f53ad3aef96af967eea96c8848cf052994b49fbbecaa83f90b03015aa7b47357199d44e48baf5d4a1a97776de042266a85ff361b2667421cd3e940bdab3a8c38e501b930e145626e23d0084bfc7c74ffa2b8213697695656ad46f67156ae9131fe052711fdef39e66a77489dc8f6512b17d1eff36986d8b777a0c1b89ab0457c304770a80f9d593372155";
const JWT_RS256_TOK:   const u8[:] = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1c3JfNDIiLCJleHAiOjIwMDAwMDAwMDAsIm5iZiI6MTcwMDAwMDAwMH0.D-0G4fST1ZsKfDqdgWDJVSfR1dAcjZP3DTvUz13IxLZ349Ex27KI2iXO3xnxNvMw8DY-wGvzyNzF6Po96lT-W-au3X7X77Qf1W4Dr7OEuxNvkXCrGg9TMxUwpPoLajOWY12yFexbMh-sL9dQT707RMMDg4ppQA1xDI-4fSrz-nSbw73qYjqP9U4s51TYPtaYm7Fzkc5L6yZMb__l8iGJzXfrob0pXv4YgBSvR42CYa-IPxfWRzsmfZ1yzgnxoN7Vvypu2MBDEikMiQwta1uAEkKXzszidB_Zrh9ayAhWoBW4_Ih1Ik5CtFdWRxG2sA-16p3rCNZGP7ykfxlyWiN9mg";
const JWT_PS256_TOK:   const u8[:] = "eyJhbGciOiJQUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1c3JfNDIiLCJleHAiOjIwMDAwMDAwMDAsIm5iZiI6MTcwMDAwMDAwMH0.WyC92b2peBZUNv6OjntGfwkRBksgps_OJti05ajVPHe76LrIli6ffwrcfjLPd-W-3aqr7jU-iEZQvWQcYBrQBwon3gyi_k-Svt37tbeOy783aqz8jlpXDLJh4V_vqanGwLOAcE3jwBPq9zAXJFMmPKNv-ukdfLq2SILKs7ypIuBwlgrKCy4fBtAW502JeaoI2MwfThskDGzPoT2VBHe6EAijxkEyfedxaBTvg_c0ZntwJyOYMgrwfEOBjTlFg12qeAZMvmHHpXqjMjh27qKQ7OXn98izWv8GX8N5asztkNOg4KRPgPKd-dorm6RkvC8vHCD_9RWByz7Lz3G3A56jGQ";

fn hex_nib(c: u8) -> u8 {
    if c >= '0' && c <= '9' { return c - '0'; }
    return c - 'a' + 10;
}

fn hex_bytes(h: const u8[:], out: u8[>..]&) {
    out.clear();
    var i: i64 = 0;
    while i + 1 < h.len {
        out.push((hex_nib(h[i]) << 4) | hex_nib(h[i + 1]));
        i += 2;
    }
}

fn build_synthetic_cert(oid_sig: const u8[:], inner_oid: const u8[:], spki_oid: const u8[:],
                        nb_tag: u8, nb_val: const u8[:], na_tag: u8, na_val: const u8[:],
                        out: u8[>..]&) {
    out.clear();
    var alg_in: u8[>..] = [];
    let _ = asn1::write_oid(inner_oid, alg_in);
    var alg_in_tlv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, alg_in[..], alg_in_tlv);

    var alg_out: u8[>..] = [];
    let _ = asn1::write_oid(oid_sig, alg_out);
    var alg_out_tlv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, alg_out[..], alg_out_tlv);

    var name_tlv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, "", name_tlv);

    var val_body: u8[>..] = [];
    asn1::write_tlv(nb_tag, nb_val, val_body);
    asn1::write_tlv(na_tag, na_val, val_body);
    var val_tlv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, val_body[..], val_tlv);

    var spki_alg_in: u8[>..] = [];
    let _ = asn1::write_oid(spki_oid, spki_alg_in);
    var spki_body: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, spki_alg_in[..], spki_body);
    let bs_pay: u8[4] = [0x00, 0x01, 0x02, 0x03];
    asn1::write_tlv(asn1::TAG_BIT_STR, bs_pay[..], spki_body);
    var spki_tlv: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, spki_body[..], spki_tlv);

    var tbs_body: u8[>..] = [];
    asn1::write_u64(1, tbs_body);
    tbs_body.append(alg_in_tlv[..]);
    tbs_body.append(name_tlv[..]);
    tbs_body.append(val_tlv[..]);
    tbs_body.append(name_tlv[..]);
    tbs_body.append(spki_tlv[..]);

    var cert_body: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, tbs_body[..], cert_body);
    cert_body.append(alg_out_tlv[..]);
    asn1::write_tlv(asn1::TAG_BIT_STR, bs_pay[..], cert_body);
    asn1::write_tlv(asn1::TAG_SEQ, cert_body[..], out);
}

fn test_x509() {
    // 1. Real OpenSSL RSA-2048 X.509 v3 CA cert with SAN wildcards
    var rsa_c = x509::Certificate { .. };
    assert(x509::parse_pem(RSA_CERT_PEM, rsa_c));
    assert(rsa_c.version == 3);
    assert(rsa_c.sig_alg == x509::SIG_RSA_SHA256 && rsa_c.pub_alg == x509::PUB_RSA);
    assert(rsa_c.is_ca);
    assert(rsa_c.subject_cn[..] == "api.klang.dev" && rsa_c.issuer_cn[..] == "api.klang.dev");
    assert(x509::san_count(rsa_c) == 2);
    assert(x509::san_dns(rsa_c, 0) == "*.klang.dev" && x509::san_dns(rsa_c, 1) == "klang.dev");
    assert(x509::is_valid_at(rsa_c, 1850000000));
    assert(!x509::is_valid_at(rsa_c, 1000000000));
    assert(!x509::is_valid_at(rsa_c, 2500000000));
    assert(x509::match_hostname(rsa_c, "edge.klang.dev"));
    assert(x509::match_hostname(rsa_c, "KLANG.DEV"));
    assert(!x509::match_hostname(rsa_c, "a.b.klang.dev"));
    assert(!x509::match_hostname(rsa_c, "klang.org"));
    assert(x509::verify_signature(rsa_c, rsa_c));

    // Tamper signature bit -> reject
    rsa_c.signature[0] ^= 0x01;
    assert(!x509::verify_signature(rsa_c, rsa_c));
    rsa_c.signature[0] ^= 0x01;

    // 2. Real OpenSSL ECDSA P-256 X.509 v3 non-CA leaf (CN fallback, no SAN)
    var ec_c = x509::Certificate { .. };
    assert(x509::parse_pem(EC_CERT_PEM, ec_c));
    assert(ec_c.version == 3 && !ec_c.is_ca);
    assert(ec_c.sig_alg == x509::SIG_ECDSA_P256_SHA256 && ec_c.pub_alg == x509::PUB_P256);
    assert(x509::san_count(ec_c) == 0 && ec_c.subject_cn[..] == "p256.service.local");
    assert(x509::match_hostname(ec_c, "P256.SERVICE.LOCAL"));
    assert(!x509::match_hostname(ec_c, "other.local"));
    assert(x509::verify_signature(ec_c, ec_c));
    assert(!x509::verify_signature(ec_c, rsa_c)); // algorithm mismatch

    // 3. Real OpenSSL Ed25519 X.509 v3 cert (UTCTime notBefore + GeneralizedTime 2059 notAfter!)
    var ed_c = x509::Certificate { .. };
    assert(x509::parse_pem(ED_CERT_PEM, ed_c));
    assert(ed_c.sig_alg == x509::SIG_ED25519 && ed_c.pub_alg == x509::PUB_ED25519);
    assert(ed_c.not_after_unix > 2800000000);
    assert(x509::verify_signature(ed_c, ed_c));

    // 4. Synthetic v1 cert: UTCTime YY>=50 (1999-01-15, month<=2) + unknown OIDs
    var syn: u8[>..] = [];
    var syn_c = x509::Certificate { .. };
    build_synthetic_cert("1.2.3.4", "1.2.3.4", "1.2.3.5",
                         asn1::TAG_UTC_TIME, "990115000000Z",
                         asn1::TAG_GEN_TIME, "20200201000000Z", syn);
    assert(x509::parse_der(syn[..], syn_c));
    assert(syn_c.version == 1 && syn_c.sig_alg == x509::SIG_UNKNOWN && syn_c.pub_alg == x509::PUB_UNKNOWN);
    assert(!x509::verify_signature(syn_c, syn_c));

    // 5. Rejections: bad PEM, bad DER, mismatched OIDs, bad time tag/digits/range, RFC 6125 edge cases
    assert(!x509::parse_pem("-----BEGIN PUBLIC KEY-----\nAA==\n-----END PUBLIC KEY-----\n", syn_c));
    let bad_der: u8[3] = [0x30, 0x01, 0x00];
    assert(!x509::parse_der(bad_der[..], syn_c));
    build_synthetic_cert("1.2.3.4", "1.2.3.9", "1.2.3.5",
                         asn1::TAG_UTC_TIME, "250101000000Z",
                         asn1::TAG_UTC_TIME, "260101000000Z", syn);
    assert(!x509::parse_der(syn[..], syn_c));
    build_synthetic_cert("1.2.3.4", "1.2.3.4", "1.2.3.5",
                         asn1::TAG_OCTET_STR, "250101000000Z",
                         asn1::TAG_UTC_TIME, "260101000000Z", syn);
    assert(!x509::parse_der(syn[..], syn_c));
    build_synthetic_cert("1.2.3.4", "1.2.3.4", "1.2.3.5",
                         asn1::TAG_UTC_TIME, "25XX01000000Z",
                         asn1::TAG_UTC_TIME, "260101000000Z", syn);
    assert(!x509::parse_der(syn[..], syn_c));
    build_synthetic_cert("1.2.3.4", "1.2.3.4", "1.2.3.5",
                         asn1::TAG_UTC_TIME, "251301000000Z",
                         asn1::TAG_UTC_TIME, "260101000000Z", syn);
    assert(!x509::parse_der(syn[..], syn_c));

    // RFC 6125 pattern edge cases
    assert(!x509::match_dns_pattern("", "a.com"));
    assert(!x509::match_dns_pattern("*.com", "a.com"));
    assert(!x509::match_dns_pattern("*.a*b.com", "x.aab.com"));
    assert(!x509::match_dns_pattern("*.example.com", "nodot"));
    assert(!x509::match_dns_pattern("a*.example.com", "ab.example.com"));
    assert(x509::match_dns_pattern("*.example.com", "sub.EXAMPLE.com"));
    assert(!x509::match_dns_pattern("foo.com", "bar.com"));

    print("x509: ok");
}

fn test_jwt_asymmetric() {
    var pay: u8[>..] = [];
    var err: u8[>..] = [];

    // 1. Real OpenSSL RS256 & PS256 JWTs
    var mod_n: u8[>..] = [];
    hex_bytes(JWT_RSA_MOD_HEX, mod_n);
    let exp_e: u8[3] = [0x01, 0x00, 0x01];

    assert(jwt::verify_rs256(JWT_RS256_TOK, mod_n[..], exp_e[..], 1800000000, pay, err));
    assert(pay[..] == "{\"sub\":\"usr_42\",\"exp\":2000000000,\"nbf\":1700000000}");
    // Algorithm confusion rejection (PS256 token rejected by verify_rs256, and vice versa)
    pay.clear();
    assert(!jwt::verify_rs256(JWT_PS256_TOK, mod_n[..], exp_e[..], 1800000000, pay, err));
    assert(!jwt::verify_ps256(JWT_RS256_TOK, mod_n[..], exp_e[..], 1800000000, pay, err));
    // Valid PS256
    assert(jwt::verify_ps256(JWT_PS256_TOK, mod_n[..], exp_e[..], 1800000000, pay, err));
    // Bad key / tampered sig
    var bad_n: u8[>..] = [];
    bad_n.append(mod_n[..]);
    bad_n[0] ^= 0x01;
    assert(!jwt::verify_rs256(JWT_RS256_TOK, bad_n[..], exp_e[..], 1800000000, pay, err));
    assert(!jwt::verify_ps256(JWT_PS256_TOK, bad_n[..], exp_e[..], 1800000000, pay, err));

    // 2. ES256 sign & verify (RFC 6979 deterministic P-256 + RFC 7518 64B R||S)
    let ec_priv: u8[32] = [
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x01,
        0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0x10,
        0x32, 0x54, 0x76, 0x98, 0xba, 0xdc, 0xfe, 0x09,
    ];
    var ec_pub: u8[65] = [0; 65];
    assert(crypto::p256_public_from_secret(ec_priv[..], ec_pub[..]));
    var es_tok: u8[>..] = [];
    let claims = "{\"sub\":\"es_user\",\"exp\":2000000000}";
    assert(jwt::sign_es256(claims, ec_priv[..], ec_pub[..], es_tok));
    pay.clear();
    assert(jwt::verify_es256(es_tok[..], ec_pub[..], 1800000000, pay, err) && pay[..] == claims);
    // Reject wrong key, wrong alg, and bad signing key
    var bad_pub: u8[65] = [0; 65];
    assert(!jwt::sign_es256(claims, ec_priv[..], bad_pub[..], es_tok));
    assert(!jwt::verify_es256(es_tok[..], bad_pub[..], 1800000000, pay, err));
    assert(!jwt::verify_es256(JWT_RS256_TOK, ec_pub[..], 1800000000, pay, err));

    // der_ecdsa_to_raw64 error coverage
    var raw64: u8[64] = [0; 64];
    let bad_der1: u8[4] = [0x30, 0x02, 0x02, 0x00];
    let bad_der2: u8[8] = [0x30, 0x06, 0x05, 0x01, 0x01, 0x02, 0x01, 0x01];
    let bad_der3: u8[8] = [0x30, 0x06, 0x02, 0x20, 0x01, 0x02, 0x01, 0x01];
    var over33: u8[40] = [0; 40];
    over33[0] = 0x30; over33[1] = 38; over33[2] = 0x02; over33[3] = 34; over33[4] = 1;
    assert(!jwt::der_ecdsa_to_raw64(bad_der1[..], raw64[..]));
    assert(!jwt::der_ecdsa_to_raw64(bad_der2[..], raw64[..]));
    assert(!jwt::der_ecdsa_to_raw64(bad_der3[..], raw64[..]));
    assert(!jwt::der_ecdsa_to_raw64(over33[..], raw64[..]));

    // 3. EdDSA sign & verify (RFC 8032 Ed25519)
    let ed_seed: u8[32] = [
        0x9d, 0x61, 0xb1, 0x9d, 0xef, 0xfd, 0x5a, 0x60,
        0xba, 0x84, 0x4a, 0xf4, 0x92, 0xec, 0x2c, 0xc4,
        0x44, 0x49, 0xc5, 0x69, 0x7b, 0x32, 0x69, 0x19,
        0x70, 0x3b, 0xac, 0x03, 0x1c, 0xae, 0x7f, 0x60,
    ];
    var ed_pub: u8[32] = [0; 32];
    assert(ed25519::public_key(ed_seed[..], ed_pub[..]));
    var ed_tok: u8[>..] = [];
    assert(jwt::sign_eddsa(claims, ed_seed[..], ed_tok));
    pay.clear();
    assert(jwt::verify_eddsa(ed_tok[..], ed_pub[..], 1800000000, pay, err) && pay[..] == claims);
    // Reject bad seed len, wrong alg, wrong pubkey
    let short_seed: u8[4] = [1, 2, 3, 4];
    assert(!jwt::sign_eddsa(claims, short_seed[..], ed_tok));
    assert(!jwt::verify_eddsa(JWT_RS256_TOK, ed_pub[..], 1800000000, pay, err));
    ed_pub[0] ^= 0x01;
    assert(!jwt::verify_eddsa(ed_tok[..], ed_pub[..], 1800000000, pay, err));

    print("jwt_asym: ok");
}

fn test_resilience() {
    // 1. CircuitBreaker FSM: Closed -> Open -> Half-Open -> Open -> Half-Open -> Closed
    var cb = resilience::CircuitBreaker { .. };
    resilience::cb_init(cb, 0, 0, 0);
    assert(cb.fail_threshold == 1 && cb.half_open_max == 1);

    resilience::cb_init(cb, 2, 50, 1); // 50ms cooldown = 50_000_000 ns
    assert(resilience::cb_state_at(cb, 1000) == resilience::CB_CLOSED);
    assert(resilience::cb_allow_at(cb, 1000));
    resilience::cb_record_failure_at(cb, 1000);
    assert(resilience::cb_state_at(cb, 1000) == resilience::CB_CLOSED);
    resilience::cb_record_failure_at(cb, 2000);
    assert(resilience::cb_state_at(cb, 2000) == resilience::CB_OPEN);
    assert(!resilience::cb_allow_at(cb, 3000)); // still inside cooldown

    // Cooldown elapsed -> Half-Open allows exactly 1 probe
    let t_after = 2000 + 50000000;
    assert(resilience::cb_state_at(cb, t_after) == resilience::CB_HALF_OPEN);
    assert(resilience::cb_allow_at(cb, t_after));
    assert(!resilience::cb_allow_at(cb, t_after + 1)); // half_open_max == 1 reached

    // Half-Open probe fails -> immediately re-opens!
    resilience::cb_record_failure_at(cb, t_after + 10);
    assert(resilience::cb_state_at(cb, t_after + 10) == resilience::CB_OPEN);
    assert(!resilience::cb_allow_at(cb, t_after + 100));

    // Cooldown elapses again -> Half-Open probe succeeds -> Closed!
    let t_after2 = t_after + 10 + 50000000;
    assert(resilience::cb_allow_at(cb, t_after2));
    resilience::cb_record_success(cb);
    assert(resilience::cb_state_at(cb, t_after2) == resilience::CB_CLOSED);

    // Real monotonic clock wrapper smoke check
    assert(resilience::cb_state(cb) == resilience::CB_CLOSED);
    assert(resilience::cb_allow(cb));
    resilience::cb_record_failure(cb);
    resilience::cb_record_success(cb);
    resilience::cb_reset(cb);

    // 2. Overflow-safe exponential backoff + deterministic full jitter
    assert(resilience::backoff_delay_ms(0, 1000, 0, 0) == 0);
    assert(resilience::backoff_delay_ms(100, 1000, -1, 0) == 100);
    assert(resilience::backoff_delay_ms(100, 1000, 0, 0) == 100);
    assert(resilience::backoff_delay_ms(100, 1000, 1, 0) == 200);
    assert(resilience::backoff_delay_ms(100, 1000, 3, 0) == 800);
    assert(resilience::backoff_delay_ms(100, 1000, 4, 0) == 1000);
    assert(resilience::backoff_delay_ms(100, 1000, 1000, 0) == 1000); // zero overflow!
    assert(resilience::backoff_delay_ms(5000, 1000, 0, 0) == 1000);
    let j1 = resilience::backoff_delay_ms(100, 1000, 3, 42);
    let j2 = resilience::backoff_delay_ms(100, 1000, 3, 42);
    assert(j1 == j2 && j1 >= 0 && j1 <= 800);

    // 3. RetryBudget token conservation & storm protection
    var rb = resilience::RetryBudget { .. };
    resilience::budget_init(rb, 0, 0, 0);
    assert(rb.max_tokens == 1 && resilience::budget_tokens(rb) == 1);
    resilience::budget_init(rb, 10, 2, 5);
    assert(resilience::budget_try_retry(rb) && resilience::budget_tokens(rb) == 5);
    assert(resilience::budget_try_retry(rb) && resilience::budget_tokens(rb) == 0);
    assert(!resilience::budget_try_retry(rb)); // storm blocked!
    resilience::budget_deposit(rb);
    resilience::budget_deposit(rb);
    resilience::budget_deposit(rb);
    assert(resilience::budget_tokens(rb) == 6);
    assert(resilience::budget_try_retry(rb) && resilience::budget_tokens(rb) == 1);
    for _ in 10 { resilience::budget_deposit(rb); }
    assert(resilience::budget_tokens(rb) == 10); // clamped at max_tokens

    print("resilience: ok");
}

fn main() {
    test_x509();
    test_jwt_asymmetric();
    test_resilience();
    print("stdlib_ga_m5: all ok");
}
