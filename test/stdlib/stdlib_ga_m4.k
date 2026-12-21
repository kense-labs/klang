// Enterprise GA M4 (Wave 15) E2E test suite:
// 1. crypto.rsa: CIOS Montgomery mod_exp, RFC 8017 RSASSA-PKCS1-v1_5 SHA-256 & RSASSA-PSS SHA-256
// 2. cache: bounded TTL + byte-quota LRU cache (with compaction) & Singleflight
// 3. encoding.multipart: RFC 7578 boundary parser, writer, and strict DoS-bounded form parser

import std;
import os;
import crypto.rsa;
import cache;
import encoding.multipart;

// Genuine OpenSSL-generated RSA-2048 (e = 65537) test vectors for "klang-enterprise-ga-rsa-2048-vector"
const RSA_MOD_HEX: const u8[:] = "c3c2356a377dad049000b9c85451d9505aff028a31b913d2ccef92de0add8e64eb8f055bda0f82a623874711fb9b8ab481e7c584d352582ce44125add7eec515ae74ffa11614b50ddf5ad09a89128d35d7c028bea3120b86eeb9a846e0797a83f26a28db5a80f6f0120654e044583bdeb115abc36413eae776f0ccecb286668a0b6553c18596aba2eec2ae13ef4cce203718056ebd6cc84eec5bdc21f2ecea5293a05d167e974fd506c6e861356ae123479fce0ea5e97a32acde514cc2c62c7bbdef495b3ba62b970b12fde23eac9a5ad252247df12424f3c35445a461e4c27b46560ba3c8e856fc8c632089fa4d77f697a6ba7164db84ac7e715cddd244b913";
const RSA_V15_HEX: const u8[:] = "0e58e158a55f4fea07fa69dd4bd8d63d610d8a664057bab9479037f1e3da18aa0541d13cc5448f88bdcceaf7ea5af5a649da5408900793b173a415271a63730cc747521859770d7b756e524f3c30b627993af0136a58530292173a2bef49f14cd7d72176fbea230d8d5f245199f5e29a7dd9fc9d587ea529d11470c7a62321e9fbbdc99f7b0489773ab1a363ad0d599a17e627a026bbf9f0716a53f1d213f5ea9b60c7ba51a9cdc9ada7dc2952ca6cb65c36cef9bf94f3647ff39d24928d72043d72ae397778ff6b5669bec1149ae5f0fa137b91f4fe9ab0df03c735af53ee3b4e129e3e7715c3604623b3b2b33800de9e85dd2dd71826f023f182d25c782d5d";
const RSA_PSS_HEX: const u8[:] = "596a0e8f0994a628bbf28f45bb2cee05fcf36997330fd96b6e6c31dd2857e50b1538579f637714c31fd210de2f6f793830a98e7b1251a00f3eb005feb15ef05b7c1501e6cd870f41c7bdb81a86fb9154af63703eda360800ccd455990f8bde7e53ebe635b960b3e9c7c924015b174c07338ee4af2879e5470a658b24e9a00a153954bf75ff1559ec1eaa376f2a6881cb08e4c1753b861a7212d7a1bc5a42524ac47829d5b5d7bd1b5782e86bb0787bc761e470886a05c6f8903e2f6c4b99ee7f0491accf500f0e8f6b2883a6b8d13331ca9e631b3d9785a61a828229662e26f2b631a035be68e3e0b4faf544edc290d3469196d3257ad0e1a3de46e34bd9cfe3";
const RSA_MSG:     const u8[:] = "klang-enterprise-ga-rsa-2048-vector";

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

fn test_rsa() {
    // 1. Small known mod_exp + boundary/error checks
    let b1: u8[1] = [4];
    let e1: u8[1] = [13];
    let m1: u8[2] = [0x01, 0xf1]; // 497
    var r1: u8[>..] = [];
    assert(rsa::mod_exp(b1[..], e1[..], m1[..], r1));
    // 4^13 mod 497 = 445 = 0x01bd
    assert(r1.len == 2 && r1[0] == 0x01 && r1[1] == 0xbd);

    // Invalid inputs: empty mod, even mod, empty exp, base.len > mod.len, base == mod (hits cmp_limbs == 0)
    let even_m: u8[1] = [10];
    let empty:  u8[0] = [];
    let big_b:  u8[3] = [1, 2, 3];
    assert(!rsa::mod_exp(b1[..], e1[..], empty[..], r1));
    assert(!rsa::mod_exp(b1[..], e1[..], even_m[..], r1));
    assert(!rsa::mod_exp(b1[..], empty[..], m1[..], r1));
    assert(!rsa::mod_exp(big_b[..], e1[..], m1[..], r1));
    assert(!rsa::mod_exp(m1[..], e1[..], m1[..], r1));

    // 2. Real OpenSSL RSA-2048 PKCS#1 v1.5 SHA-256 verification
    var mod_n:   u8[>..] = [];
    var sig_v15: u8[>..] = [];
    var sig_pss: u8[>..] = [];
    hex_bytes(RSA_MOD_HEX, mod_n);
    hex_bytes(RSA_V15_HEX, sig_v15);
    hex_bytes(RSA_PSS_HEX, sig_pss);
    let exp_e: u8[3] = [0x01, 0x00, 0x01]; // 65537

    // Also test leading-zero trimming on modulus and exponent
    var mod_padded: u8[>..] = [];
    mod_padded.push(0x00);
    mod_padded.append(mod_n[..]);
    let exp_padded: u8[4] = [0x00, 0x01, 0x00, 0x01];

    assert(rsa::verify_pkcs1_v15_sha256(mod_padded[..], exp_padded[..], RSA_MSG, sig_v15[..]));
    assert(!rsa::verify_pkcs1_v15_sha256(mod_n[..], exp_e[..], "tampered-message", sig_v15[..]));

    // 1-bit signature tamper
    sig_v15[0] ^= 0x01;
    assert(!rsa::verify_pkcs1_v15_sha256(mod_n[..], exp_e[..], RSA_MSG, sig_v15[..]));
    sig_v15[0] ^= 0x01;

    // Invalid PKCS#1 v1.5 args (short modulus / wrong sig len / sig >= mod)
    assert(!rsa::verify_pkcs1_v15_sha256(m1[..], exp_e[..], RSA_MSG, m1[..]));
    assert(!rsa::verify_pkcs1_v15_sha256(mod_n[..], exp_e[..], RSA_MSG, mod_n[..]));

    // 3. Real OpenSSL RSA-2048 RSASSA-PSS SHA-256 verification
    assert(rsa::verify_pss_sha256(mod_padded[..], exp_padded[..], RSA_MSG, sig_pss[..], 32));
    assert(!rsa::verify_pss_sha256(mod_n[..], exp_e[..], "tampered-message", sig_pss[..], 32));
    assert(!rsa::verify_pss_sha256(mod_n[..], exp_e[..], RSA_MSG, sig_pss[..], -1));
    assert(!rsa::verify_pss_sha256(mod_n[..], exp_e[..], RSA_MSG, mod_n[..], 32));

    // 1-bit PSS signature tamper (breaks trailer / padding)
    sig_pss[10] ^= 0x80;
    assert(!rsa::verify_pss_sha256(mod_n[..], exp_e[..], RSA_MSG, sig_pss[..], 32));
    sig_pss[10] ^= 0x80;

    // Deterministic PSS structural rejection checks (e = 1 so EM = sig)
    let e_one: u8[1] = [0x01];
    var synth_mod: u8[>..] = [];
    var synth_sig: u8[>..] = [];

    // 3a. em[k-1] != 0xbc
    synth_mod.resize(68, 0); synth_mod[0] = 0x80; synth_mod[1] = 0xff; synth_mod[67] = 0x01;
    synth_sig.resize(68, 0); synth_sig[67] = 0x02;
    assert(!rsa::verify_pss_sha256(synth_mod[..], e_one[..], RSA_MSG, synth_sig[..], 32));

    // 3b. em_off == 1 && em_len < 32 + salt_len + 2 (k = 66, mod[0] = 0x01 -> em_len = 65 < 66)
    synth_mod.clear(); synth_mod.resize(66, 0); synth_mod[0] = 0x01; synth_mod[1] = 0xff; synth_mod[65] = 0x01;
    synth_sig.clear(); synth_sig.resize(66, 0); synth_sig[65] = 0xbc;
    assert(!rsa::verify_pss_sha256(synth_mod[..], e_one[..], RSA_MSG, synth_sig[..], 32));

    // 3c. em_off == 1 && em[0] != 0 (k = 68, mod[0] = 0x01, sig[0] = 0x01 < mod)
    synth_mod.clear(); synth_mod.resize(68, 0); synth_mod[0] = 0x01; synth_mod[1] = 0xff; synth_mod[67] = 0x01;
    synth_sig.clear(); synth_sig.resize(68, 0); synth_sig[0] = 0x01; synth_sig[67] = 0xbc;
    assert(!rsa::verify_pss_sha256(synth_mod[..], e_one[..], RSA_MSG, synth_sig[..], 32));

    // 3d. (em_s[0] & top_mask) != 0 (k = 68, mod[0] = 0x80, sig[0] = 0x80 < mod)
    synth_mod.clear(); synth_mod.resize(68, 0); synth_mod[0] = 0x80; synth_mod[1] = 0xff; synth_mod[67] = 0x01;
    synth_sig.clear(); synth_sig.resize(68, 0); synth_sig[0] = 0x80; synth_sig[67] = 0xbc;
    assert(!rsa::verify_pss_sha256(synth_mod[..], e_one[..], RSA_MSG, synth_sig[..], 32));

    // 3e. db[i] != 0 in PS region (k = 68 -> db_len = 35, ps_len = 2; MGF1(0^32) != 0)
    synth_sig[0] = 0x00;
    assert(!rsa::verify_pss_sha256(synth_mod[..], e_one[..], RSA_MSG, synth_sig[..], 32));

    // 3f. db[ps_len] != 0x01 (k = 66, mod[0] = 0x80 -> db_len = 33, ps_len = 0 -> checks db[0] != 0x01)
    synth_mod.clear(); synth_mod.resize(66, 0); synth_mod[0] = 0x80; synth_mod[1] = 0xff; synth_mod[65] = 0x01;
    synth_sig.clear(); synth_sig.resize(66, 0); synth_sig[65] = 0xbc;
    assert(!rsa::verify_pss_sha256(synth_mod[..], e_one[..], RSA_MSG, synth_sig[..], 32));

    print("rsa: ok");
}

fn test_cache() {
    var c = cache::TtlCache { .. };
    // Clamping max_entries/max_bytes <= 0 to 1
    cache::cache_init(c, 0, 0);
    assert(c.max_entries == 1 && c.max_bytes == 1);

    // Bounded LRU: max_entries = 2, max_bytes = 20
    cache::cache_init(c, 2, 20);
    assert(!cache::cache_put(c, "", "v", 0));
    assert(!cache::cache_put(c, "oversized_key", "oversized_value_12345", 0));
    assert(cache::cache_put(c, "k1", "val1", 0));
    assert(cache::cache_put(c, "k2", "val2", 0));
    assert(cache::cache_len(c) == 2 && cache::cache_bytes(c) == 12);

    // Touch k1 so k2 becomes LRU
    var out: u8[>..] = [];
    assert(cache::cache_get(c, "k1", out) && out[..] == "val1");
    assert(c.hits == 1);

    // Put k3 -> evicts k2 (LRU by max_entries)
    assert(cache::cache_put(c, "k3", "val3", 0));
    assert(cache::cache_len(c) == 2 && c.evictions == 1);
    out.clear();
    assert(!cache::cache_get(c, "k2", out) && c.misses == 1);

    // Update existing k1 and repeatedly churn to trigger compact_cache (> 2 * max_entries)
    assert(cache::cache_put(c, "k1", "v1_a", 0));
    assert(cache::cache_put(c, "k1", "v1_b", 0));
    assert(cache::cache_put(c, "k1", "v1_c", 0));
    assert(cache::cache_put(c, "k1", "v1_d", 0));
    assert(cache::cache_put(c, "k1", "v1_e", 0));
    out.clear();
    assert(cache::cache_get(c, "k1", out) && out[..] == "v1_e");

    // Byte-quota eviction: insert 18-byte entry when max_bytes=20 -> evicts both k3 and k1
    assert(cache::cache_put(c, "big", "0123456789abcde", 0));
    assert(cache::cache_len(c) == 1 && cache::cache_bytes(c) == 18);

    // Delete hit & miss
    assert(!cache::cache_delete(c, "missing"));
    assert(cache::cache_delete(c, "big") && cache::cache_len(c) == 0 && cache::cache_bytes(c) == 0);

    // TTL expiration: lazy expiry in cache_get + active sweep in cache_evict_expired (incl. active == 0 break)
    assert(cache::cache_put(c, "short1", "a", 5));
    assert(cache::cache_put(c, "short2", "b", 5));
    sleep_ms(18);
    out.clear();
    assert(!cache::cache_get(c, "short1", out));
    assert(cache::cache_evict_expired(c) == 1);
    assert(cache::cache_len(c) == 0);

    // Single-threaded Singleflight lifecycle
    var sf = cache::sf_new();
    assert(cache::sf_enter(sf));
    cache::sf_complete(sf, true);
    assert(!cache::sf_enter(sf));
    assert(cache::sf_last_ok(sf));
    cache::sf_reset(sf);
    assert(cache::sf_enter(sf));
    cache::sf_complete(sf, false);
    assert(!cache::sf_last_ok(sf));
    cache::sf_free(sf);

    print("cache: ok");
}

fn test_multipart() {
    var b: u8[>..] = [];
    // parse_boundary: quoted, unquoted, trailing param, case-insensitive
    assert(multipart::parse_boundary("multipart/form-data; BOUNDARY=\"abc-123\"", b) && b[..] == "abc-123");
    assert(multipart::parse_boundary("multipart/form-data; boundary=xyz_789; charset=utf-8", b) && b[..] == "xyz_789");
    assert(!multipart::parse_boundary("text/plain", b));
    assert(!multipart::parse_boundary("multipart/form-data; boundary=", b));
    assert(!multipart::parse_boundary("multipart/form-data; boundary=\"unclosed", b));
    assert(!multipart::parse_boundary("multipart/form-data; boundary=\"bad\r\n\"", b));
    assert(!multipart::parse_boundary("multipart/form-data; boundary=", b));

    // Writer valid & invalid paths
    var w = multipart::Writer { .. };
    assert(!multipart::writer_init(w, ""));
    assert(!multipart::writer_init(w, "bad\nline"));
    assert(multipart::writer_init(w, "KBound42"));
    assert(!multipart::write_field(w, "", "x"));
    assert(!multipart::write_field(w, "a\r\nb", "x"));
    assert(multipart::write_field(w, "user", "alice"));
    assert(!multipart::write_file(w, "f", "bad\n.txt", "text/plain", "hi"));
    assert(multipart::write_file(w, "doc", "notes.txt", "text/plain", "hello world"));
    assert(multipart::write_file(w, "bin", "raw.bin", "", "0123"));
    multipart::writer_finish(w);
    multipart::writer_finish(w); // idempotent
    assert(!multipart::write_field(w, "late", "v"));
    assert(!multipart::write_file(w, "late", "a", "", "v"));

    // Roundtrip parse_form
    var f = multipart::Form { .. };
    assert(multipart::parse_form(w.buf[..], "KBound42", f, 16, 4096));
    assert(f.parts.len == 3);
    assert(multipart::part_name(f, 0) == "user" && multipart::part_body(f, 0) == "alice");
    assert(multipart::part_name(f, 1) == "doc" && multipart::part_filename(f, 1) == "notes.txt");
    assert(multipart::part_content_type(f, 1) == "text/plain" && multipart::part_body(f, 1) == "hello world");
    assert(multipart::part_name(f, 2) == "bin" && multipart::part_content_type(f, 2) == "application/octet-stream");
    assert(multipart::part_body(f, 2) == "0123");

    // Word-boundary check: `filename="..."` BEFORE `name="..."` must NOT confuse `name=` with `filename=`
    let reordered = "--B\r\nContent-Disposition: form-data; filename=\"x.txt\"; name=\"real_name\"\r\n\r\npayload\r\n--B--\r\n";
    assert(multipart::parse_form(reordered, "B", f, 4, 1024));
    assert(f.parts.len == 1 && multipart::part_name(f, 0) == "real_name" && multipart::part_filename(f, 0) == "x.txt");

    // DoS caps & malformed payload rejections
    assert(!multipart::parse_form(w.buf[..], "KBound42", f, 2, 4096));    // max_parts exceeded
    assert(!multipart::parse_form(w.buf[..], "KBound42", f, 16, 10));     // max_total_bytes exceeded
    assert(!multipart::parse_form(w.buf[..], "", f, 16, 4096));           // bad boundary
    assert(!multipart::parse_form(w.buf[..], "KBound42", f, 0, 4096));    // bad max_parts
    assert(!multipart::parse_form("no delim here", "B", f, 4, 1024));     // missing opening delim
    assert(!multipart::parse_form("--B", "B", f, 4, 1024));               // truncated after delim
    assert(!multipart::parse_form("--B\r\nno-hdr-end", "B", f, 4, 1024)); // missing \r\n\r\n
    assert(!multipart::parse_form("--B\r\nX: 1\r\n\r\nbody", "B", f, 4, 1024)); // missing next delim
    assert(!multipart::parse_form("--B\r\nX: 1\r\n\r\nbody\r\n--B--\r\n", "B", f, 4, 1024)); // missing name=
    assert(!multipart::parse_form("--B\r\nContent-Disposition: form-data; name=\"unclosed\r\n\r\nb\r\n--B--\r\n", "B", f, 4, 1024)); // unclosed quote
    assert(!multipart::parse_form("--B\r\na\r\n\r\nb\r\n--B--\r\n", "B", f, 4, 1024)); // key.len > hdr.len

    print("multipart: ok");
}

fn main() {
    test_rsa();
    test_cache();
    test_multipart();
    print("stdlib_ga_m4: all ok");
}
