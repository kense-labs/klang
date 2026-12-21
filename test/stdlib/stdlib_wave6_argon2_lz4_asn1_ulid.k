// Wave 6 stdlib tests: crypto.argon2, compress.lz4, encoding.asn1, encoding.ulid.

import std;
import hex;
import crypto.argon2;
import compress.lz4;
import encoding.asn1;
import encoding.ulid;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_argon2() {
    // Official RFC 9106 §5.1 (Argon2d), §5.2 (Argon2i), §5.3 (Argon2id) test vectors:
    // t=3, m=32, p=4, tag_len=32, P=32x0x01, S=16x0x02, K=8x0x03, X=12x0x04.
    let pw:     u8[32] = [0x01; 32];
    let salt:   u8[16] = [0x02; 16];
    let secret: u8[8]  = [0x03; 8];
    let ad:     u8[12] = [0x04; 12];

    var tag_id: u8[>..] = [];
    let p_id = argon2::Params {
        variant:     argon2::TYPE_ID,
        mem_kib:     32,
        iterations:  3,
        parallelism: 4,
        tag_len:     32,
    };
    assert(argon2::derive_ext(pw[..], salt[..], secret[..], ad[..], p_id, tag_id));
    var hex_id: u8[>..] = [];
    hex::encode(hex_id, tag_id[..]);
    assert(eq_bytes(hex_id[..], "0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659"));

    var tag_d: u8[>..] = [];
    let p_d = argon2::Params {
        variant:     argon2::TYPE_D,
        mem_kib:     32,
        iterations:  3,
        parallelism: 4,
        tag_len:     32,
    };
    assert(argon2::derive_ext(pw[..], salt[..], secret[..], ad[..], p_d, tag_d));
    var hex_d: u8[>..] = [];
    hex::encode(hex_d, tag_d[..]);
    assert(eq_bytes(hex_d[..], "512b391b6f1162975371d30919734294f868e3be3984f3c1a13a4db9fabe4acb"));

    var tag_i: u8[>..] = [];
    let p_i = argon2::Params {
        variant:     argon2::TYPE_I,
        mem_kib:     32,
        iterations:  3,
        parallelism: 4,
        tag_len:     32,
    };
    assert(argon2::derive_ext(pw[..], salt[..], secret[..], ad[..], p_i, tag_i));
    var hex_i: u8[>..] = [];
    hex::encode(hex_i, tag_i[..]);
    assert(eq_bytes(hex_i[..], "c814d9d1dc7f37aa13f0d77f2494bda1c8de6b016dd388d29952a4c4672b6ce8"));

    // Larger tag (>64 bytes) and seg_len > 128 (exercises H' multi-block + 2nd address block).
    var tag_big: u8[>..] = [];
    let p_big = argon2::Params {
        variant:     argon2::TYPE_I,
        mem_kib:     520,
        iterations:  1,
        parallelism: 1,
        tag_len:     96,
    };
    assert(argon2::derive("k-lang", "saltsalt", p_big, tag_big));
    assert(tag_big.len == 96);

    // PHC encode & verify across all 3 variants + salt lengths covering 0/1/2 padding bytes.
    let small_id = argon2::Params {
        variant:     argon2::TYPE_ID,
        mem_kib:     16,
        iterations:  1,
        parallelism: 1,
        tag_len:     16,
    };
    var phc_id: u8[>..] = [];
    assert(argon2::encode_phc("correct horse", "12345678", small_id, phc_id));
    assert(argon2::verify_phc("correct horse", phc_id[..]));
    assert(!argon2::verify_phc("wrong horse", phc_id[..]));

    let small_d = argon2::Params {
        variant:     argon2::TYPE_D,
        mem_kib:     16,
        iterations:  1,
        parallelism: 1,
        tag_len:     16,
    };
    var phc_d: u8[>..] = [];
    assert(argon2::encode_phc("pass", "123456789", small_d, phc_d));
    assert(argon2::verify_phc("pass", phc_d[..]));

    let small_i = argon2::Params {
        variant:     argon2::TYPE_I,
        mem_kib:     16,
        iterations:  1,
        parallelism: 1,
        tag_len:     16,
    };
    var phc_i: u8[>..] = [];
    assert(argon2::encode_phc("pass", "1234567890", small_i, phc_i));
    assert(argon2::verify_phc("pass", phc_i[..]));

    // Validation & error paths.
    var bad: u8[>..] = [];
    assert(!argon2::derive("pw", "12345678", argon2::Params { variant: 9, mem_kib: 16, iterations: 1, parallelism: 1, tag_len: 16 }, bad));
    assert(!argon2::derive("pw", "12345678", argon2::Params { variant: 2, mem_kib: 16, iterations: 0, parallelism: 1, tag_len: 16 }, bad));
    assert(!argon2::derive("pw", "12345678", argon2::Params { variant: 2, mem_kib: 16, iterations: 1, parallelism: 0, tag_len: 16 }, bad));
    assert(!argon2::derive("pw", "12345678", argon2::Params { variant: 2, mem_kib: 4, iterations: 1, parallelism: 1, tag_len: 16 }, bad));
    assert(!argon2::derive("pw", "12345678", argon2::Params { variant: 2, mem_kib: 16, iterations: 1, parallelism: 1, tag_len: 3 }, bad));
    assert(!argon2::derive("pw", "short", small_id, bad));
    assert(!argon2::encode_phc("pw", "short", small_id, bad));

    assert(!argon2::verify_phc("pw", "short"));
    assert(!argon2::verify_phc("pw", "no-dollar-prefix-at-all-here"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,p=1$s$h$extra"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,p=1$onlyfour"));
    assert(!argon2::verify_phc("pw", "$argon2x$v=19$m=16,t=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=18$m=16,t=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$x=16,t=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=ab,t=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=99999999999,t=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=,t=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,x=1,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=a,p=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,x=1$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,p=a$MTIzNDU2Nzg$AAAA"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,p=1$a$MTIzNDU2Nzg"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,p=1$MTIzNDU2Nzg$a"));
    assert(!argon2::verify_phc("pw", "$argon2id$v=19$m=16,t=1,p=1$MTIz$MTIzNDU2Nzg"));
    print("argon2 ok");
}

fn test_lz4() {
    // Empty & short (<12B).
    var c0: u8[>..] = [];
    var d0: u8[>..] = [];
    lz4::compress_block("", c0);
    assert(c0.len == 0);
    assert(lz4::decompress_block(c0[..], 16, d0) == 0);

    var c1: u8[>..] = [];
    var d1: u8[>..] = [];
    lz4::compress_block("hello!", c1);
    assert(lz4::decompress_block(c1[..], 64, d1) == 6);
    assert(eq_bytes(d1[..], "hello!"));

    // Long incompressible run (>280 bytes) -> triggers extended literal length >= 255.
    var raw_lit: u8[>..] = [];
    for i in 300 { raw_lit.push(((i * 37 + 13) & 0xff) as! u8); }
    var c_lit: u8[>..] = [];
    var d_lit: u8[>..] = [];
    lz4::compress_block(raw_lit[..], c_lit);
    assert(lz4::decompress_block(c_lit[..], 1024, d_lit) == 300);
    assert(eq_bytes(d_lit[..], raw_lit[..]));

    // Highly repetitive RLE + mixed text -> triggers extended match length >= 255 and overlapping copy.
    var raw_rle: u8[>..] = [];
    for i in 600 { raw_rle.push('A'); }
    raw_rle.append("the quick brown fox jumps over the lazy dog; ");
    raw_rle.append("the quick brown fox jumps over the lazy dog; ");
    for i in 20 { raw_rle.push((65 + (i % 26)) as! u8); }
    raw_rle.append("the quick brown fox jumps over the lazy dog; ");
    var c_rle: u8[>..] = [];
    var d_rle: u8[>..] = [];
    lz4::compress_block(raw_rle[..], c_rle);
    assert(c_rle.len < raw_rle.len / 3);
    let n_rle = lz4::decompress_block(c_rle[..], 2048, d_rle);
    assert(n_rle == raw_rle.len);
    assert(eq_bytes(d_rle[..], raw_rle[..]));

    // Zip-bomb & malformed stream rejection.
    var guard_out: u8[>..] = [];
    guard_out.append("keep");
    assert(lz4::decompress_block(c_rle[..], -1, guard_out) == -1);
    assert(lz4::decompress_block(c_rle[..], 100, guard_out) == -1);
    assert(eq_bytes(guard_out[..], "keep"));

    let trunc_lit_len: u8[2] = [0xf0, 0xff];
    assert(lz4::decompress_block(trunc_lit_len[..], 1024, guard_out) == -1);
    let big_lit_len: u8[3] = [0xf0, 0xff, 0x00];
    assert(lz4::decompress_block(big_lit_len[..], 100, guard_out) == -1);
    let trunc_lits: u8[3] = [0x40, 'a', 'b'];
    assert(lz4::decompress_block(trunc_lits[..], 100, guard_out) == -1);
    let trunc_off: u8[3] = [0x10, 'a', 0x01];
    assert(lz4::decompress_block(trunc_off[..], 100, guard_out) == -1);
    let zero_off: u8[4] = [0x10, 'a', 0x00, 0x00];
    assert(lz4::decompress_block(zero_off[..], 100, guard_out) == -1);
    let bad_off: u8[4] = [0x10, 'a', 0x05, 0x00];
    assert(lz4::decompress_block(bad_off[..], 100, guard_out) == -1);
    let trunc_mlen: u8[5] = [0x1f, 'a', 0x01, 0x00, 0xff];
    assert(lz4::decompress_block(trunc_mlen[..], 1024, guard_out) == -1);
    let bomb_mlen: u8[6] = [0x1f, 'a', 0x01, 0x00, 0xff, 0x00];
    assert(lz4::decompress_block(bomb_mlen[..], 50, guard_out) == -1);
    let tight_mlen: u8[4] = [0x15, 'a', 0x01, 0x00];
    assert(lz4::decompress_block(tight_mlen[..], 5, guard_out) == -1);
    assert(eq_bytes(guard_out[..], "keep"));
    print("lz4 ok");
}

fn test_asn1() {
    var der: u8[>..] = [];
    asn1::write_null(der);
    asn1::write_bool(true, der);
    asn1::write_bool(false, der);
    asn1::write_u64(0, der);
    asn1::write_u64(127, der);
    asn1::write_u64(128, der);
    asn1::write_u64(0x123456789abcdef0, der);
    assert(asn1::write_oid("1.2.840.113549.1.1.11", der));
    assert(asn1::write_oid("1.3.101.112", der));
    assert(asn1::write_oid("0.0", der));
    assert(asn1::write_oid("2.999.0.42", der));

    // Wrap into a DER SEQUENCE with long-form length (>=128 and >=256).
    var big_payload: u8[>..] = [];
    for i in 260 { big_payload.push((i & 0xff) as! u8); }
    asn1::write_tlv(asn1::TAG_OCTET_STR, big_payload[..], der);
    var seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, der[..], seq);

    var t = asn1::Tlv { .. };
    assert(asn1::read_tlv(seq[..], 0, t));
    assert(t.tag == asn1::TAG_SEQ && t.next_off == seq.len);

    var pos = t.value_off;
    let end = t.next_off;

    // NULL
    assert(asn1::read_tlv(seq[..], pos, t));
    assert(t.tag == asn1::TAG_NULL && t.value_len == 0);
    pos = t.next_off;

    // BOOL true & false
    var bv = false;
    assert(asn1::read_tlv(seq[..], pos, t));
    assert(t.tag == asn1::TAG_BOOL && asn1::decode_bool(seq[t.value_off..t.next_off], bv) && bv);
    pos = t.next_off;
    assert(asn1::read_tlv(seq[..], pos, t));
    assert(t.tag == asn1::TAG_BOOL && asn1::decode_bool(seq[t.value_off..t.next_off], bv) && !bv);
    pos = t.next_off;

    // Integers
    var uv: u64 = 99;
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_u64(seq[t.value_off..t.next_off], uv) && uv == 0);
    pos = t.next_off;
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_u64(seq[t.value_off..t.next_off], uv) && uv == 127);
    pos = t.next_off;
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_u64(seq[t.value_off..t.next_off], uv) && uv == 128);
    pos = t.next_off;
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_u64(seq[t.value_off..t.next_off], uv) && uv == 0x123456789abcdef0);
    pos = t.next_off;

    // OIDs
    var oid_s: u8[>..] = [];
    assert(asn1::read_tlv(seq[..], pos, t) && t.tag == asn1::TAG_OID);
    assert(asn1::decode_oid(seq[t.value_off..t.next_off], oid_s));
    assert(eq_bytes(oid_s[..], "1.2.840.113549.1.1.11"));
    pos = t.next_off;

    oid_s.resize(0);
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_oid(seq[t.value_off..t.next_off], oid_s));
    assert(eq_bytes(oid_s[..], "1.3.101.112"));
    pos = t.next_off;

    oid_s.resize(0);
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_oid(seq[t.value_off..t.next_off], oid_s));
    assert(eq_bytes(oid_s[..], "0.0"));
    pos = t.next_off;

    oid_s.resize(0);
    assert(asn1::read_tlv(seq[..], pos, t) && asn1::decode_oid(seq[t.value_off..t.next_off], oid_s));
    assert(eq_bytes(oid_s[..], "2.999.0.42"));
    pos = t.next_off;

    // Long-form OCTET STRING
    assert(asn1::read_tlv(seq[..], pos, t) && t.tag == asn1::TAG_OCTET_STR && t.value_len == 260);
    assert(t.next_off == end);

    // Strict DER rejection checks.
    assert(!asn1::read_tlv(seq[..], -1, t));
    let indef: u8[2] = [0x30, 0x80];
    assert(!asn1::read_tlv(indef[..], 0, t));
    let len_too_wide: u8[7] = [0x04, 0x85, 1, 2, 3, 4, 5];
    assert(!asn1::read_tlv(len_too_wide[..], 0, t));
    let len_leading_zero: u8[4] = [0x04, 0x82, 0x00, 0x80];
    assert(!asn1::read_tlv(len_leading_zero[..], 0, t));
    let len_non_min: u8[3] = [0x04, 0x81, 0x05];
    assert(!asn1::read_tlv(len_non_min[..], 0, t));
    let len_oob: u8[3] = [0x04, 0x05, 0xaa];
    assert(!asn1::read_tlv(len_oob[..], 0, t));

    let bad_b1: u8[0] = [];
    let bad_b2: u8[1] = [0x01];
    assert(!asn1::decode_bool(bad_b1[..], bv));
    assert(!asn1::decode_bool(bad_b2[..], bv));

    let bad_i_empty:  u8[0] = [];
    let bad_i_neg:    u8[1] = [0x80];
    let bad_i_nonmin: u8[2] = [0x00, 0x01];
    let bad_i_wide:   u8[9] = [0x01, 2, 3, 4, 5, 6, 7, 8, 9];
    assert(!asn1::decode_u64(bad_i_empty[..], uv));
    assert(!asn1::decode_u64(bad_i_neg[..], uv));
    assert(!asn1::decode_u64(bad_i_nonmin[..], uv));
    assert(!asn1::decode_u64(bad_i_wide[..], uv));

    var tmp: u8[>..] = [];
    assert(!asn1::write_oid("1", tmp));
    assert(!asn1::encode_oid("1.a", tmp));
    assert(!asn1::encode_oid("1.02", tmp));
    assert(!asn1::encode_oid("1..2", tmp));
    assert(!asn1::encode_oid("1.2.", tmp));
    assert(!asn1::encode_oid("123", tmp));
    assert(!asn1::encode_oid("3.1", tmp));
    assert(!asn1::encode_oid("1.40", tmp));

    let empty_oid:  u8[0]  = [];
    let lead80_oid: u8[2]  = [0x80, 0x01];
    let trunc_oid:  u8[2]  = [0x2a, 0x81];
    let wide_oid:   u8[11] = [0x2a, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x01];
    assert(!asn1::decode_oid(empty_oid[..], tmp));
    assert(!asn1::decode_oid(lead80_oid[..], tmp));
    assert(!asn1::decode_oid(trunc_oid[..], tmp));
    assert(!asn1::decode_oid(wide_oid[..], tmp));
    print("asn1 ok");
}

fn test_ulid() {
    let z = ulid::nil();
    var zs: u8[>..] = [];
    ulid::encode(z, zs);
    assert(eq_bytes(zs[..], "00000000000000000000000000"));
    assert(ulid::timestamp_ms(z) == 0);

    let u1 = ulid::generate_at(1700000000000);
    let u2 = ulid::generate_at(1700000000001);
    let u_neg = ulid::generate_at(-5);
    assert(ulid::timestamp_ms(u1) == 1700000000000);
    assert(ulid::timestamp_ms(u_neg) == 0);
    assert(ulid::cmp(u1, u2) < 0);
    assert(ulid::cmp(u2, u1) > 0);
    assert(ulid::cmp(u1, u1) == 0);
    assert(ulid::eq(u1, u1));
    assert(!ulid::eq(u1, u2));

    var s1: u8[>..] = [];
    ulid::encode(u1, s1);
    assert(s1.len == 26);
    let dec1, ok1 = ulid::decode(s1[..]);
    assert(ok1 && ulid::eq(u1, dec1));

    // Wall-clock generation.
    let now_u = ulid::generate();
    assert(ulid::timestamp_ms(now_u) > 0);

    // Case-insensitive + Crockford I/L->1, O->0 + max 128-bit value + full alphabet coverage.
    let dec_amb, ok_amb = ulid::decode("01arZ3ndektsV4rrffq69g5fav");
    assert(ok_amb);
    var s_amb: u8[>..] = [];
    ulid::encode(dec_amb, s_amb);
    assert(eq_bytes(s_amb[..], "01ARZ3NDEKTSV4RRFFQ69G5FAV"));

    let dec_sub, ok_sub = ulid::decode("oiL00000000000000000000000");
    assert(ok_sub);
    var s_sub: u8[>..] = [];
    ulid::encode(dec_sub, s_sub);
    assert(eq_bytes(s_sub[..], "01100000000000000000000000"));

    let dec_max, ok_max = ulid::decode("7ZZZZZZZZZZZZZZZZZZZZZZZZZ");
    assert(ok_max);
    for i in 16 { assert(dec_max.bytes[i] == 0xff); }

    let _, ok_short = ulid::decode("01ARZ3NDEK");
    assert(!ok_short);
    let _, ok_bad = ulid::decode("01ARZ3NDEKTSV4RRFFQ69G5FAU");
    assert(!ok_bad);
    let _, ok_ovf = ulid::decode("80000000000000000000000000");
    assert(!ok_ovf);
    print("ulid ok");
}

fn main() {
    test_argon2();
    test_lz4();
    test_asn1();
    test_ulid();
}
