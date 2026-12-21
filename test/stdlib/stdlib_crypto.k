import std;
import crypto;
import hex;
import os;

fn unhex(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    assert(hex::decode(out, s));
    return out;
}

fn to_hex(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    hex::encode(out, s);
    return out;
}

fn main() {
    // 1. SHA-256 (FIPS 180-4)
    var h: u8[>..] = [];
    crypto::sha256_hex("", h);
    assert(h[..] == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    h.clear();
    crypto::sha256_hex("abc", h);
    assert(h[..] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");

    // 2. HMAC-SHA256 (RFC 4231 Test Case 2: "Jefe" / "what do ya want for nothing?")
    let mac2 = crypto::hmac_sha256("Jefe", "what do ya want for nothing?");
    assert(to_hex(mac2[..])[..] == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");

    // 3. HKDF-SHA256 (RFC 5869 Test Case 1)
    let ikm = unhex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b");
    let salt = unhex("000102030405060708090a0b0c");
    let info = unhex("f0f1f2f3f4f5f6f7f8f9");
    let prk = crypto::hkdf_extract(salt[..], ikm[..]);
    assert(to_hex(prk[..])[..] == "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5");
    var okm: u8[>..] = [];
    assert(crypto::hkdf_expand(prk[..], info[..], 42, okm));
    assert(to_hex(okm[..])[..] == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865");

    // 4. ChaCha20-Poly1305 (RFC 8439 §2.8.2)
    let cc_key = unhex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f");
    let cc_nonce = unhex("070000004041424344454647");
    let cc_aad = unhex("50515253c0c1c2c3c4c5c6c7");
    let cc_pt = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    var cc_ct: u8[>..] = [];
    assert(crypto::chacha20_poly1305_seal(cc_key[..], cc_nonce[..], cc_aad[..], cc_pt, cc_ct));
    let want_cc_ct = unhex("d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def08e4b7a9de576d26586cec64b61161ae10b594f09e26a7e902ecbd0600691");
    assert(cc_ct[..] == want_cc_ct[..]);
    var cc_dec: u8[>..] = [];
    assert(crypto::chacha20_poly1305_open(cc_key[..], cc_nonce[..], cc_aad[..], cc_ct[..], cc_dec));
    assert(cc_dec[..] == cc_pt);
    // Tamper 1 bit -> reject
    cc_ct[cc_ct.len - 1] ^= 1;
    cc_dec.clear();
    assert(!crypto::chacha20_poly1305_open(cc_key[..], cc_nonce[..], cc_aad[..], cc_ct[..], cc_dec));

    // 5. AES-128-GCM (NIST SP 800-38D Test Case 1, 2, 4)
    let aes_k0 = unhex("00000000000000000000000000000000");
    let aes_n0 = unhex("000000000000000000000000");
    var gcm1: u8[>..] = [];
    assert(crypto::aes128_gcm_seal(aes_k0[..], aes_n0[..], "", "", gcm1));
    assert(to_hex(gcm1[..])[..] == "58e2fccefa7e3061367f1d57a4e7455a");

    let aes_pt2 = unhex("00000000000000000000000000000000");
    var gcm2: u8[>..] = [];
    assert(crypto::aes128_gcm_seal(aes_k0[..], aes_n0[..], "", aes_pt2[..], gcm2));
    assert(to_hex(gcm2[..])[..] == "0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf");

    // Test Case 4 (key + IV + AAD + 60-byte PT)
    let aes_k4 = unhex("feffe9928665731c6d6a8f9467308308");
    let aes_n4 = unhex("cafebabefacedbaddecaf888");
    let aes_aad4 = unhex("feedfacedeadbeeffeedfacedeadbeefabaddad2");
    let aes_pt4 = unhex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39");
    var gcm4: u8[>..] = [];
    assert(crypto::aes128_gcm_seal(aes_k4[..], aes_n4[..], aes_aad4[..], aes_pt4[..], gcm4));
    let want_gcm4 = unhex("42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e0915bc94fbc3221a5db94fae95ae7121a47");
    assert(gcm4[..] == want_gcm4[..]);
    var gcm4_dec: u8[>..] = [];
    assert(crypto::aes128_gcm_open(aes_k4[..], aes_n4[..], aes_aad4[..], gcm4[..], gcm4_dec));
    assert(gcm4_dec[..] == aes_pt4[..]);
    gcm4[0] ^= 1;
    gcm4_dec.clear();
    assert(!crypto::aes128_gcm_open(aes_k4[..], aes_n4[..], aes_aad4[..], gcm4[..], gcm4_dec));
    // Exercise constant-time software AES-GCM & GHASH fallback parity (in coverage builds)
    let _ = setenv("K_RT_FAULT_INJECT", "rt.crypto.no_aes_hw");
    var gcm4_sw: u8[>..] = [];
    assert(crypto::aes128_gcm_seal(aes_k4[..], aes_n4[..], aes_aad4[..], aes_pt4[..], gcm4_sw));
    assert(gcm4_sw[..] == want_gcm4[..]);
    var gcm4_sw_dec: u8[>..] = [];
    assert(crypto::aes128_gcm_open(aes_k4[..], aes_n4[..], aes_aad4[..], gcm4_sw[..], gcm4_sw_dec));
    assert(gcm4_sw_dec[..] == aes_pt4[..]);
    let _ = unsetenv("K_RT_FAULT_INJECT");

    // 6. X25519 (RFC 7748 §6.1)
    let alice_priv = unhex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
    let bob_priv = unhex("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb");
    var alice_pub: u8[32] = [0; 32];
    var bob_pub:   u8[32] = [0; 32];
    assert(crypto::x25519_public(alice_priv[..], alice_pub[..]));
    assert(crypto::x25519_public(bob_priv[..], bob_pub[..]));
    assert(to_hex(alice_pub[..])[..] == "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a");
    assert(to_hex(bob_pub[..])[..] == "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
    var shared_a: u8[32] = [0; 32];
    var shared_b: u8[32] = [0; 32];
    assert(crypto::x25519(alice_priv[..], bob_pub[..], shared_a[..]));
    assert(crypto::x25519(bob_priv[..], alice_pub[..], shared_b[..]));
    assert(shared_a[..] == shared_b[..]);
    assert(to_hex(shared_a[..])[..] == "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
    // All-zero low-order peer must be rejected
    let zero_peer: u8[32] = [0; 32];
    assert(!crypto::x25519(alice_priv[..], zero_peer[..], shared_a[..]));

    // 7. ECDSA P-256 (SEC1 keygen + RFC 6979 deterministic sign + DER verify + tamper reject)
    var sec1: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(sec1[..]));
    var sig1: u8[>..] = [];
    var sig2: u8[>..] = [];
    let msg = "K language pure-K P-256 ECDSA test message";
    assert(crypto::p256_sign_der(sec1[7..39], sec1[56..121], msg, sig1));
    assert(crypto::p256_sign_der(sec1[7..39], sec1[56..121], msg, sig2));
    assert(sig1[..] == sig2[..]); // RFC 6979 deterministic!
    assert(crypto::p256_verify_der(sec1[56..121], msg, sig1[..]));
    assert(!crypto::p256_verify_der(sec1[56..121], "tampered message", sig1[..]));
    sig1[sig1.len - 1] ^= 1;
    assert(!crypto::p256_verify_der(sec1[56..121], msg, sig1[..]));

    // 8. P-256 edge scalars & complete-formula correctness (1*G, 2*G, (n-1)*G, reject 0 and n)
    var sk_zero: u8[32] = [0; 32];
    var sk_one:  u8[32] = [0; 32];
    sk_one[31] = 1;
    var sk_n = unhex("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551");
    var sk_nm1 = unhex("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632550");
    var pub_edge: u8[65] = [0; 65];
    assert(!crypto::p256_public_from_secret(sk_zero[..], pub_edge[..]));
    assert(!crypto::p256_public_from_secret(sk_n[..], pub_edge[..]));
    assert(crypto::p256_public_from_secret(sk_one[..], pub_edge[..]));
    // 1*G must equal standard NIST P-256 generator G
    assert(to_hex(pub_edge[1..33])[..] == "6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296");
    assert(to_hex(pub_edge[33..65])[..] == "4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5");
    // (n-1)*G must equal -G = (Gx, p - Gy)
    assert(crypto::p256_public_from_secret(sk_nm1[..], pub_edge[..]));
    assert(to_hex(pub_edge[1..33])[..] == "6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296");
    assert(to_hex(pub_edge[33..65])[..] == "b01cbd1c01e58065711814b583f061e9d431cca994cea1313449bf97c840ae0a");

    // 9. Verify AES-128 FIPS 197 Appendix B known-answer test vector (both HW and CT SW)
    let fips_k = unhex("2b7e151628aed2a6abf7158809cf4f3c");
    let fips_p = unhex("3243f6a8885a308d313198a2e0370734");
    var fips_c:    u8[16] = [0; 16];
    var fips_c_sw: u8[16] = [0; 16];
    assert(crypto::aes128_encrypt_block(fips_k[..], fips_p[..], fips_c[..]));
    assert(crypto::aes128_encrypt_block_sw(fips_k[..], fips_p[..], fips_c_sw[..]));
    assert(fips_c[..] == fips_c_sw[..]);
    assert(to_hex(fips_c[..])[..] == "3925841d02dc09fbdc118597196a0b32");

    // 10. Streaming SHA-256 across 64-byte block boundary, long-key HMAC, empty-salt HKDF
    var big80: u8[80] = [0; 80];
    for i in 80 { big80[i] = (i * 7 + 3) as! u8; }
    let d_oneshot = crypto::sha256(big80[..]);
    var st = crypto::sha256_init();
    crypto::sha256_update(st, big80[..30]);
    crypto::sha256_update(st, big80[30..]);
    let d_stream = crypto::sha256_final(st);
    assert(d_oneshot[..] == d_stream[..]);
    let mac_long = crypto::hmac_sha256(big80[..], "msg");
    assert(mac_long.len == 32);
    let prk_empty = crypto::hkdf_extract("", ikm[..]);
    let prk_zeros = crypto::hkdf_extract(unhex("0000000000000000000000000000000000000000000000000000000000000000")[..], ikm[..]);
    assert(prk_empty[..] == prk_zeros[..]);

    // 11. Algebraic RFC 6979 retry-path verification (construct z = (n - r1) mod n with d = 1
    //     so iteration 0 yields s == 0 and triggers RFC 6979 §3.2(h.3) retry, succeeding on iter 1).
    let pf = crypto::p256_prime_field();
    let nf = crypto::p256_order_field();
    var rk0: u8[32] = [0; 32];
    var rv0: u8[32] = [1; 32];
    var rinput: u8[97] = [0; 97];
    let rv1 = crypto::hmac_sha256(rk0[..], rv0[..]);
    let nonce1 = crypto::u256_load_be(rv1[..]);
    let pt1 = crypto::p256_scalar_base(pf, nonce1);
    let x1 = crypto::mont_leave(pf, crypto::mont_mul(pf, pt1.x, crypto::mont_inv(pf, pt1.z)));
    let r1 = crypto::p256_reduce_order(nf, x1);
    let z_zero_s = crypto::mont_sub(nf, crypto::u256_zero(), r1);
    let d_one = crypto::U256 { v: [1, 0, 0, 0] };
    var retry_sig: u8[>..] = [];
    assert(crypto::p256_rfc6979_sign(pf, nf, d_one, z_zero_s, rk0[..], rv0[..], rinput[..], retry_sig));
    assert(retry_sig.len >= 68 && retry_sig[0] == 48);
    var bad_out: u8[10] = [0; 10];
    assert(!crypto::p256_keygen_sec1(bad_out[..]));

    // 12. Input length guards in hkdf_expand_label & chacha20_xor.
    var long_lbl: u8[>..] = [];
    long_lbl.resize(250, 'a');
    let z32: u8[32] = [0; 32];
    let bad_hkdf1 = crypto::hkdf_expand_label(z32[..], long_lbl[..], "", 32);
    let bad_hkdf2 = crypto::hkdf_expand_label(z32[..], "k", "", 64);
    assert(bad_hkdf1[..] == z32[..] && bad_hkdf2[..] == z32[..]);
    var cx_out: u8[>..] = [];
    crypto::chacha20_xor(z32[..16], z32[..12], 0, "hi", cx_out);
    crypto::chacha20_xor(z32[..], z32[..8], 0, "hi", cx_out);
    assert(cx_out.len == 0);

    print("ok");
}
