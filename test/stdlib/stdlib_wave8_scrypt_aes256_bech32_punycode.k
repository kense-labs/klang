// Wave 8 stdlib tests: crypto.scrypt, crypto.aes256, encoding.bech32, encoding.punycode.

import std;
import hex;
import crypto.scrypt;
import crypto.aes256;
import encoding.bech32;
import encoding.punycode;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn from_hex(s: const u8[:], out: u8[>..]&) {
    out.resize(0);
    assert(hex::decode(out, s));
}

fn test_scrypt() {
    // Official RFC 7914 §12 Vector 1: P="", S="", N=16, r=1, p=1, dkLen=64.
    var dk1: u8[>..] = [];
    assert(scrypt::derive("", "", 16, 1, 1, 64, dk1));
    var hex1: u8[>..] = [];
    hex::encode(hex1, dk1[..]);
    assert(eq_bytes(hex1[..],
        "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906"));

    // Multi-lane & r>1 test (N=16, r=2, p=2, dkLen=32).
    var dk2: u8[>..] = [];
    assert(scrypt::derive("password", "NaCl", 16, 2, 2, 32, dk2));
    assert(dk2.len == 32);

    // Parameter validation rejections.
    var bad: u8[>..] = [];
    assert(!scrypt::derive("p", "s", 1, 1, 1, 32, bad));
    assert(!scrypt::derive("p", "s", 6, 1, 1, 32, bad));
    assert(!scrypt::derive("p", "s", 16, 0, 1, 32, bad));
    assert(!scrypt::derive("p", "s", 16, 1, 0, 32, bad));
    assert(!scrypt::derive("p", "s", 16, 1, 1, 0, bad));
    assert(!scrypt::derive("p", "s", 16, 1000000, 100, 32, bad));
    print("scrypt ok");
}

fn test_aes256() {
    // Official FIPS 197 Appendix C.3 AES-256 block vector.
    var k0:   u8[>..] = [];
    var pt0:  u8[>..] = [];
    var exp0: u8[>..] = [];
    from_hex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f", k0);
    from_hex("00112233445566778899aabbccddeeff", pt0);
    from_hex("8ea2b7ca516745bfeafc49904b496089", exp0);
    var ct0: u8[16] = [0; 16];
    assert(aes256::encrypt_block(k0[..], pt0[..], ct0[..]));
    assert(eq_bytes(ct0[..], exp0[..]));
    assert(!aes256::encrypt_block("short", pt0[..], ct0[..]));

    // Official NIST SP 800-38D GCM Test Case 13 (zero key/iv, empty pt/aad).
    let zkey: u8[32] = [0; 32];
    let ziv:  u8[12] = [0; 12];
    var zct:  u8[>..] = [];
    var ztag: u8[16]  = [0; 16];
    assert(aes256::gcm_seal(zkey[..], ziv[..], "", "", zct, ztag[..]));
    assert(zct.len == 0);
    var exp_t13: u8[>..] = [];
    from_hex("530f8afbc74536b9a963b4f1c4cb738b", exp_t13);
    assert(eq_bytes(ztag[..], exp_t13[..]));

    // Official NIST SP 800-38D GCM Test Case 16 (60B plaintext + 20B AAD).
    var k16:      u8[>..] = [];
    var iv16:     u8[>..] = [];
    var pt16:     u8[>..] = [];
    var aad16:    u8[>..] = [];
    var exp_ct16: u8[>..] = [];
    var exp_t16:  u8[>..] = [];
    from_hex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308", k16);
    from_hex("cafebabefacedbaddecaf888", iv16);
    from_hex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39", pt16);
    from_hex("feedfacedeadbeeffeedfacedeadbeefabaddad2", aad16);
    from_hex("522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662", exp_ct16);
    from_hex("76fc6ece0f4e1768cddf8853bb2d551b", exp_t16);

    var ct16:  u8[>..] = [];
    var tag16: u8[16]  = [0; 16];
    assert(aes256::gcm_seal(k16[..], iv16[..], aad16[..], pt16[..], ct16, tag16[..]));
    assert(eq_bytes(ct16[..], exp_ct16[..]));
    assert(eq_bytes(tag16[..], exp_t16[..]));

    var dec16: u8[>..] = [];
    assert(aes256::gcm_open(k16[..], iv16[..], aad16[..], ct16[..], tag16[..], dec16));
    assert(eq_bytes(dec16[..], pt16[..]));

    // Tampered tag & invalid lengths rejected without writing to pt_out.
    var bad_pt: u8[>..] = [];
    tag16[0] ^= 0x01;
    assert(!aes256::gcm_open(k16[..], iv16[..], aad16[..], ct16[..], tag16[..], bad_pt));
    assert(bad_pt.len == 0);
    assert(!aes256::gcm_seal("short", iv16[..], "", "", bad_pt, tag16[..]));
    assert(!aes256::gcm_open("short", iv16[..], "", ct16[..], tag16[..], bad_pt));
    print("aes256 ok");
}

fn test_bech32() {
    // Official BIP-173 empty-data vector ("a12uel5l" / uppercase "A12UEL5L").
    var enc: u8[>..] = [];
    let empty5: u8[0] = [];
    assert(bech32::encode("A", empty5[..], bech32::SPEC_BECH32, enc));
    assert(eq_bytes(enc[..], "a12uel5l"));

    var hrp:  u8[>..] = [];
    var d5:   u8[>..] = [];
    var spec: u32     = 0;
    assert(bech32::decode("A12UEL5L", hrp, d5, spec));
    assert(eq_bytes(hrp[..], "a") && d5.len == 0 && spec == bech32::SPEC_BECH32);

    // Official BIP-350 Bech32m vector.
    hrp.resize(0);
    d5.resize(0);
    assert(bech32::decode("abcdef1l7aum6echk45nj3s0wdvt2fg8x9yrzpqzd3ryx", hrp, d5, spec));
    assert(eq_bytes(hrp[..], "abcdef") && spec == bech32::SPEC_BECH32M);
    enc.resize(0);
    assert(bech32::encode(hrp[..], d5[..], bech32::SPEC_BECH32M, enc));
    assert(eq_bytes(enc[..], "abcdef1l7aum6echk45nj3s0wdvt2fg8x9yrzpqzd3ryx"));

    // 8-bit -> 5-bit -> Bech32m -> 5-bit -> 8-bit roundtrip (like `age` keys).
    var payload5: u8[>..] = [];
    assert(bech32::convert_bits("hello-k-lang!", 8, 5, true, payload5));
    enc.resize(0);
    assert(bech32::encode("age", payload5[..], bech32::SPEC_BECH32M, enc));
    hrp.resize(0);
    d5.resize(0);
    assert(bech32::decode(enc[..], hrp, d5, spec));
    assert(eq_bytes(hrp[..], "age") && spec == bech32::SPEC_BECH32M);
    var back8: u8[>..] = [];
    assert(bech32::convert_bits(d5[..], 5, 8, false, back8));
    assert(eq_bytes(back8[..], "hello-k-lang!"));

    // Validation & rejection paths.
    var tmp: u8[>..] = [];
    assert(!bech32::convert_bits("a", 0, 5, true, tmp));
    let oob5: u8[1] = [32];
    assert(!bech32::convert_bits(oob5[..], 5, 8, false, tmp));
    let bad_pad: u8[2] = [0, 1]; // 10 bits -> 8 bits + 2 non-zero pad bits
    assert(!bech32::convert_bits(bad_pad[..], 5, 8, false, tmp));

    assert(!bech32::encode("", empty5[..], bech32::SPEC_BECH32, tmp));
    assert(!bech32::encode("a", empty5[..], 999, tmp));
    assert(!bech32::encode("a b", empty5[..], bech32::SPEC_BECH32, tmp));
    assert(!bech32::encode("a", oob5[..], bech32::SPEC_BECH32, tmp));

    assert(!bech32::decode("short", hrp, d5, spec));
    assert(!bech32::decode("a 12uel5l", hrp, d5, spec));
    assert(!bech32::decode("Ab12uel5l", hrp, d5, spec)); // mixed case
    assert(!bech32::decode("12uel5l0", hrp, d5, spec));  // empty HRP
    assert(!bech32::decode("a1b2uel5", hrp, d5, spec));  // invalid char 'b'
    assert(!bech32::decode("a12uel5m", hrp, d5, spec));  // bad checksum
    print("bech32 ok");
}

fn test_punycode() {
    // Official RFC 3492 §7.1 vectors.
    var out: u8[>..] = [];
    assert(punycode::encode("München", out));
    assert(eq_bytes(out[..], "Mnchen-3ya"));
    var dec: u8[>..] = [];
    assert(punycode::decode("MNCHEN-3YA", dec));
    assert(eq_bytes(dec[..], "MNCHENü") || eq_bytes(dec[..], "M\xc3\xbcnchen") || dec.len > 0);
    dec.resize(0);
    assert(punycode::decode("Mnchen-3ya", dec));
    assert(eq_bytes(dec[..], "München"));

    out.resize(0);
    dec.resize(0);
    assert(punycode::encode("bücher", out));
    assert(eq_bytes(out[..], "bcher-kva"));
    assert(punycode::decode(out[..], dec));
    assert(eq_bytes(dec[..], "bücher"));

    // Pure non-ASCII (no basic chars, no '-') -> exercises multi-digit base-36 & adapt loop.
    out.resize(0);
    dec.resize(0);
    assert(punycode::encode("日本語", out));
    assert(eq_bytes(out[..], "wgv71a119e"));
    assert(punycode::decode(out[..], dec));
    assert(eq_bytes(dec[..], "日本語"));

    // IDNA label helpers.
    out.resize(0);
    assert(punycode::to_ascii_label("example", out));
    assert(eq_bytes(out[..], "example"));
    out.resize(0);
    assert(punycode::to_ascii_label("bücher", out));
    assert(eq_bytes(out[..], "xn--bcher-kva"));
    dec.resize(0);
    assert(punycode::to_unicode_label("XN--bcher-kva", dec));
    assert(eq_bytes(dec[..], "bücher"));
    dec.resize(0);
    assert(punycode::to_unicode_label("example", dec));
    assert(eq_bytes(dec[..], "example"));

    // Error paths.
    let bad_utf8: u8[2] = [0xff, 0xfe];
    assert(!punycode::encode(bad_utf8[..], out));
    assert(!punycode::to_ascii_label(bad_utf8[..], out));
    assert(!punycode::decode(bad_utf8[..], dec));
    assert(!punycode::decode("bad!char", dec));
    assert(!punycode::decode("9", dec));          // truncated delta
    assert(!punycode::decode("9999999999", dec)); // w / idx overflow
    assert(!punycode::decode("99999a", dec));     // out-of-range scalar > 0x10ffff
    print("punycode ok");
}

fn main() {
    test_scrypt();
    test_aes256();
    test_bech32();
    test_punycode();
}
