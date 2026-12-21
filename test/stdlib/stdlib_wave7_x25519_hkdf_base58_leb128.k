// Wave 7 stdlib tests: crypto.x25519, crypto.hkdf, encoding.base58, encoding.leb128.

import std;
import hex;
import crypto.x25519;
import crypto.hkdf;
import encoding.base58;
import encoding.leb128;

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

fn test_x25519() {
    // Official RFC 7748 §5.2 Vector 1.
    var s1:   u8[>..] = [];
    var u1:   u8[>..] = [];
    var exp1: u8[>..] = [];
    from_hex("a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4", s1);
    from_hex("e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c", u1);
    from_hex("c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552", exp1);
    var out1: u8[32] = [0; 32];
    assert(x25519::scalar_mult(s1[..], u1[..], out1[..]));
    assert(eq_bytes(out1[..], exp1[..]));

    // Official RFC 7748 §5.2 Vector 2.
    var s2:   u8[>..] = [];
    var u2:   u8[>..] = [];
    var exp2: u8[>..] = [];
    from_hex("4b66e9d4d1b4673c5ad22691957d6af5c11b6421e0ea01d42ca4169e7918ba0d", s2);
    from_hex("e5210f12786811d3f4b7959d0538ae2c31dbe7106fc03c3efc4cd549c715a493", u2);
    from_hex("95cbde9476e8907d7aade45cb4b873f88b595a68799fa152e6f8f7647aac7957", exp2);
    var out2: u8[32] = [0; 32];
    assert(x25519::scalar_mult(s2[..], u2[..], out2[..]));
    assert(eq_bytes(out2[..], exp2[..]));

    // Official RFC 7748 §6.1 Alice & Bob ECDH key exchange.
    var a_priv:     u8[>..] = [];
    var a_exp_pub:  u8[>..] = [];
    var b_priv:     u8[>..] = [];
    var b_exp_pub:  u8[>..] = [];
    var exp_shared: u8[>..] = [];
    from_hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a", a_priv);
    from_hex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a", a_exp_pub);
    from_hex("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb", b_priv);
    from_hex("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f", b_exp_pub);
    from_hex("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742", exp_shared);

    var a_pub: u8[32] = [0; 32];
    var b_pub: u8[32] = [0; 32];
    assert(x25519::public_key(a_priv[..], a_pub[..]));
    assert(x25519::public_key(b_priv[..], b_pub[..]));
    assert(eq_bytes(a_pub[..], a_exp_pub[..]));
    assert(eq_bytes(b_pub[..], b_exp_pub[..]));

    var sh_ab: u8[32] = [0; 32];
    var sh_ba: u8[32] = [0; 32];
    assert(x25519::scalar_mult(a_priv[..], b_pub[..], sh_ab[..]));
    assert(x25519::scalar_mult(b_priv[..], a_pub[..], sh_ba[..]));
    assert(eq_bytes(sh_ab[..], exp_shared[..]));
    assert(eq_bytes(sh_ba[..], exp_shared[..]));

    // Low-order all-zero point rejection & wrong-length rejections.
    let zero_pt: u8[32] = [0; 32];
    var sh_zero: u8[32] = [0; 32];
    assert(!x25519::scalar_mult(a_priv[..], zero_pt[..], sh_zero[..]));
    let short_buf: u8[16] = [0; 16];
    assert(!x25519::scalar_mult(short_buf[..], b_pub[..], sh_zero[..]));
    assert(!x25519::public_key(short_buf[..], a_pub[..]));
    print("x25519 ok");
}

fn test_hkdf() {
    // Official RFC 5869 Appendix A Test Case 1 (HKDF-SHA256).
    let ikm: u8[22] = [0x0b; 22];
    var salt:    u8[>..] = [];
    var info:    u8[>..] = [];
    var exp_prk: u8[>..] = [];
    var exp_okm: u8[>..] = [];
    from_hex("000102030405060708090a0b0c", salt);
    from_hex("f0f1f2f3f4f5f6f7f8f9", info);
    from_hex("077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5", exp_prk);
    from_hex("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865", exp_okm);

    let prk1 = hkdf::extract_sha256(salt[..], ikm[..]);
    assert(eq_bytes(prk1[..], exp_prk[..]));
    var okm1: u8[>..] = [];
    assert(hkdf::derive_sha256(salt[..], ikm[..], info[..], 42, okm1));
    assert(eq_bytes(okm1[..], exp_okm[..]));

    // Official RFC 5869 Appendix A Test Case 3 (empty salt, empty info).
    var exp_okm3: u8[>..] = [];
    from_hex("8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8", exp_okm3);
    var okm3: u8[>..] = [];
    assert(hkdf::derive_sha256("", ikm[..], "", 42, okm3));
    assert(eq_bytes(okm3[..], exp_okm3[..]));

    // Zero-length OKM and error bounds for SHA-256.
    var empty_out: u8[>..] = [];
    assert(hkdf::expand_sha256(prk1[..], "", 0, empty_out) && empty_out.len == 0);
    assert(!hkdf::expand_sha256("short", "", 16, empty_out));
    assert(!hkdf::expand_sha256(prk1[..], "", -1, empty_out));
    assert(!hkdf::expand_sha256(prk1[..], "", 255 * 32 + 1, empty_out));

    // HKDF-SHA512 (non-empty & empty salt, multi-block, zero-length, bounds).
    var okm512a: u8[>..] = [];
    var okm512b: u8[>..] = [];
    assert(hkdf::derive_sha512(salt[..], ikm[..], info[..], 100, okm512a));
    assert(okm512a.len == 100);
    assert(hkdf::derive_sha512("", ikm[..], "", 70, okm512b));
    assert(okm512b.len == 70);
    let prk512 = hkdf::extract_sha512(salt[..], ikm[..]);
    assert(hkdf::expand_sha512(prk512[..], "", 0, empty_out) && empty_out.len == 0);
    assert(!hkdf::expand_sha512("short", "", 16, empty_out));
    assert(!hkdf::expand_sha512(prk512[..], "", -1, empty_out));
    assert(!hkdf::expand_sha512(prk512[..], "", 255 * 64 + 1, empty_out));
    print("hkdf ok");
}

fn test_base58() {
    var enc: u8[>..] = [];
    var dec: u8[>..] = [];
    base58::encode("", enc);
    assert(enc.len == 0);
    assert(base58::decode("", dec) && dec.len == 0);

    base58::encode("Hello World!", enc);
    assert(eq_bytes(enc[..], "2NEpo7TZRRrLZSi2U"));
    assert(base58::decode(enc[..], dec));
    assert(eq_bytes(dec[..], "Hello World!"));

    // Leading zero bytes -> leading '1's.
    let lz: u8[6] = [0x00, 0x00, 0x28, 0x7f, 0xb4, 0xcd];
    enc.resize(0);
    dec.resize(0);
    base58::encode(lz[..], enc);
    assert(eq_bytes(enc[..], "11233QC4"));
    assert(base58::decode(enc[..], dec));
    assert(eq_bytes(dec[..], lz[..]));

    // Full alphabet roundtrip (exercises every range in decode_digit).
    let alpha = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";
    dec.resize(0);
    enc.resize(0);
    assert(base58::decode(alpha, dec));
    base58::encode(dec[..], enc);
    assert(eq_bytes(enc[..], alpha));

    // Invalid characters rejected.
    assert(!base58::decode("0abc", dec));
    assert(!base58::decode("Oabc", dec));
    assert(!base58::decode("Iabc", dec));
    assert(!base58::decode("labc", dec));
    assert(!base58::decode("!abc", dec));

    // Base58Check roundtrip (non-empty & empty payload) + tampering rejection.
    var chk:     u8[>..] = [];
    var out_chk: u8[>..] = [];
    base58::encode_check("k-lang-payload", chk);
    assert(base58::decode_check(chk[..], out_chk));
    assert(eq_bytes(out_chk[..], "k-lang-payload"));

    chk.resize(0);
    out_chk.resize(0);
    base58::encode_check("", chk);
    assert(base58::decode_check(chk[..], out_chk) && out_chk.len == 0);

    // Flip last character to corrupt checksum.
    chk[chk.len - 1] = if chk[chk.len - 1] == '1' { '2' } else { '1' };
    assert(!base58::decode_check(chk[..], out_chk));
    assert(!base58::decode_check("11", out_chk));     // decoded < 4 bytes
    assert(!base58::decode_check("00000", out_chk));  // invalid base58 char
    print("base58 ok");
}

fn test_leb128() {
    // ZigZag roundtrip.
    assert(leb128::zigzag_encode(0) == 0);
    assert(leb128::zigzag_encode(-1) == 1);
    assert(leb128::zigzag_encode(1) == 2);
    assert(leb128::zigzag_encode(-2) == 3);
    assert(leb128::zigzag_decode(0) == 0);
    assert(leb128::zigzag_decode(1) == -1);
    assert(leb128::zigzag_decode(2) == 1);
    assert(leb128::zigzag_decode(3) == -2);

    // Official DWARF/Wasm unsigned LEB128 vector: 624485 -> 0xe5 0x8e 0x26.
    var buf: u8[>..] = [];
    leb128::encode_u64(624485, buf);
    let exp_u: u8[3] = [0xe5, 0x8e, 0x26];
    assert(eq_bytes(buf[..], exp_u[..]));
    var pos: i64 = 0;
    var uv:  u64 = 0;
    assert(leb128::decode_u64(buf[..], pos, uv) && uv == 624485 && pos == 3);

    // Boundary u64 values.
    let uvals: u64[4] = [0, 127, 128, 0xffffffffffffffff];
    buf.resize(0);
    for i in 4 { leb128::encode_u64(uvals[i], buf); }
    pos = 0;
    for i in 4 {
        assert(leb128::decode_u64(buf[..], pos, uv) && uv == uvals[i]);
    }
    assert(pos == buf.len);

    // Unsigned decode errors: truncated & 10th-byte overflow.
    let trunc: u8[2] = [0x80, 0x80];
    pos = 0;
    assert(!leb128::decode_u64(trunc[..], pos, uv) && pos == 0);
    let ovf_u: u8[10] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02];
    pos = 0;
    assert(!leb128::decode_u64(ovf_u[..], pos, uv) && pos == 0);

    // Official DWARF/Wasm signed LEB128 vector: -123456 -> 0xc0 0xbb 0x78.
    buf.resize(0);
    leb128::encode_i64(-123456, buf);
    let exp_s: u8[3] = [0xc0, 0xbb, 0x78];
    assert(eq_bytes(buf[..], exp_s[..]));
    pos = 0;
    var sv: i64 = 0;
    assert(leb128::decode_i64(buf[..], pos, sv) && sv == -123456 && pos == 3);

    // Boundary i64 values including MIN_I64 and MAX_I64.
    let min_i64: i64    = -9223372036854775807 - 1;
    let svals:   i64[6] = [0, 63, -64, 64, 9223372036854775807, min_i64];
    buf.resize(0);
    for i in 6 { leb128::encode_i64(svals[i], buf); }
    pos = 0;
    for i in 6 {
        assert(leb128::decode_i64(buf[..], pos, sv) && sv == svals[i]);
    }
    assert(pos == buf.len);

    // Signed decode errors: truncated & 10th-byte overflow.
    pos = 0;
    assert(!leb128::decode_i64(trunc[..], pos, sv) && pos == 0);
    let ovf_s: u8[10] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x01];
    pos = 0;
    assert(!leb128::decode_i64(ovf_s[..], pos, sv) && pos == 0);

    // ZigZag stream encode/decode + error.
    buf.resize(0);
    leb128::encode_zigzag(-42, buf);
    leb128::encode_zigzag(999999, buf);
    pos = 0;
    assert(leb128::decode_zigzag(buf[..], pos, sv) && sv == -42);
    assert(leb128::decode_zigzag(buf[..], pos, sv) && sv == 999999);
    pos = 0;
    assert(!leb128::decode_zigzag(trunc[..], pos, sv));
    print("leb128 ok");
}

fn main() {
    test_x25519();
    test_hkdf();
    test_base58();
    test_leb128();
}
