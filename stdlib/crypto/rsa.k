// The K standard library: `crypto.rsa` — pure-K RFC 8017 RSA-2048/3072/4096
// modular exponentiation (CIOS Montgomery multiplication), RSASSA-PKCS1-v1_5
// SHA-256 verification, and RSASSA-PSS SHA-256 verification (TLS 1.3 / OIDC).

namespace rsa;

import std;
import crypto;

const MAX_LIMBS: i64 = 128; // 128 * 32 = 4096 bits
const MAX_BYTES: i64 = 512;

// ASN.1 DER DigestInfo prefix for SHA-256 (RFC 8017 §9.2 Notes 1, 19 bytes).
const SHA256_DER_PREFIX: u8[19] = [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86,
    0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05,
    0x00, 0x04, 0x20,
];

// Compute `-n0^(-1) mod 2^32` for odd `n0` via 5 Newton-Raphson iterations.
fn mont_n0inv(n0: u32) -> u32 {
    var inv: u32 = 1;
    let two: u32 = 2;
    for _ in 5 { inv = inv * (two - n0 * inv); }
    let zero: u32 = 0;
    return zero - inv;
}

fn be_to_limbs(src: const u8[:], out: u32[:], k: i64) {
    for i in k { out[i] = 0; }
    var bi = src.len;
    var li: i64 = 0;
    while bi > 0 && li < k {
        var w:  u32 = 0;
        var sh: u32 = 0;
        while bi > 0 && sh < 32 {
            bi -= 1;
            w |= (src[bi] as u32) << sh;
            sh += 8;
        }
        out[li] = w;
        li += 1;
    }
}

fn limbs_to_be(limbs: const u32[:], out: u8[>..]&, nbytes: i64) {
    let start = out.len;
    for _ in nbytes { out.push(0); }
    for i in nbytes {
        let li = i / 4;
        let sh = ((i % 4) * 8) as! u32;
        out[start + nbytes - 1 - i] = ((limbs[li] >> sh) & 0xff) as! u8;
    }
}

fn cmp_limbs(a: const u32[:], b: const u32[:], k: i64) -> i32 {
    var i = k;
    while i > 0 {
        i -= 1;
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    return 0;
}

fn sub_limbs_inplace(a: u32[:], b: const u32[:], k: i64) {
    var borrow: u64 = 0;
    for i in k {
        let av: u64 = a[i];
        let bv: u64 = b[i] + borrow;
        if av >= bv {
            a[i] = (av - bv) as! u32;
            borrow = 0;
        } else {
            a[i] = ((av + 0x100000000) - bv) as! u32;
            borrow = 1;
        }
    }
}

// CIOS Montgomery multiplication: `out = a * b * R^(-1) mod n` (`R = 2^(32*k)`).
fn mont_mul(a: const u32[:], b: const u32[:], n: const u32[:], n0inv: u32, k: i64, out: u32[:]) {
    var t: u32[130] = [0; 130];
    for i in k {
        let ai: u64 = a[i];
        var carry: u64 = 0;
        for j in k {
            let prod = ai * b[j] + t[j] + carry;
            t[j] = (prod & 0xffffffff) as! u32;
            carry = prod >> 32;
        }
        let s1 = t[k] + carry;
        t[k] = (s1 & 0xffffffff) as! u32;
        t[k + 1] = (s1 >> 32) as! u32;

        let m: u64 = (t[0] * n0inv);
        var c2: u64 = (m * n[0] + t[0]) >> 32;
        for j in 1..k {
            let prod = m * n[j] + t[j] + c2;
            t[j - 1] = (prod & 0xffffffff) as! u32;
            c2 = prod >> 32;
        }
        let s2 = t[k] + c2;
        t[k - 1] = (s2 & 0xffffffff) as! u32;
        t[k] = (t[k + 1] + (s2 >> 32)) as! u32;
    }
    for i in k { out[i] = t[i]; }
    if t[k] != 0 || cmp_limbs(out, n, k) >= 0 {
        sub_limbs_inplace(out, n, k);
    }
}

// Compute `R^2 mod n` (`R = 2^(32*k)`) via modular doubling from `1`.
fn compute_r2(n: const u32[:], k: i64, r2: u32[:]) {
    for i in k { r2[i] = 0; }
    r2[0] = 1;
    let total_bits = k * 64;
    for _ in total_bits {
        var carry: u32 = 0;
        for i in k {
            let next_c = r2[i] >> 31;
            r2[i] = (r2[i] << 1) | carry;
            carry = next_c;
        }
        if carry != 0 || cmp_limbs(r2, n, k) >= 0 {
            sub_limbs_inplace(r2, n, k);
        }
    }
}

// Compute `base^exp mod modulus` (big-endian unsigned byte slices, odd modulus up to 4096 bits, `base < mod`).
// Appends exact `mod_be.len`-byte big-endian result to `out`.
fn mod_exp(base_be: const u8[:], exp_be: const u8[:], mod_be: const u8[:], out: u8[>..]&) -> bool {
    if mod_be.len == 0 || mod_be.len > MAX_BYTES || exp_be.len == 0 { return false; }
    if (mod_be[mod_be.len - 1] & 1) == 0 { return false; }
    if base_be.len > mod_be.len { return false; }

    let k = (mod_be.len + 3) / 4;
    var n:    u32[128] = [0; 128];
    var base: u32[128] = [0; 128];
    be_to_limbs(mod_be, n[..], k);
    be_to_limbs(base_be, base[..], k);
    if cmp_limbs(base[..], n[..], k) >= 0 { return false; }

    let n0inv = mont_n0inv(n[0]);
    var r2:  u32[128] = [0; 128];
    var one: u32[128] = [0; 128];
    var acc: u32[128] = [0; 128];
    var cur: u32[128] = [0; 128];
    var tmp: u32[128] = [0; 128];
    one[0] = 1;
    compute_r2(n[..], k, r2[..]);
    mont_mul(one[..], r2[..], n[..], n0inv, k, acc[..]);
    mont_mul(base[..], r2[..], n[..], n0inv, k, cur[..]);

    for bi in exp_be.len {
        let eb = exp_be[bi];
        var bit: i32 = 7;
        while bit >= 0 {
            mont_mul(acc[..], acc[..], n[..], n0inv, k, tmp[..]);
            for j in k { acc[j] = tmp[j]; }
            if ((eb >> (bit as! u8)) & 1) != 0 {
                mont_mul(acc[..], cur[..], n[..], n0inv, k, tmp[..]);
                for j in k { acc[j] = tmp[j]; }
            }
            bit -= 1;
        }
    }
    mont_mul(acc[..], one[..], n[..], n0inv, k, tmp[..]);
    limbs_to_be(tmp[..], out, mod_be.len);
    return true;
}

// RFC 8017 Appendix B.2.1 MGF1 with SHA-256.
fn mgf1_sha256(seed: const u8[:], mask_len: i64, out: u8[>..]&) {
    var ctr:     u32   = 0;
    var emitted: i64   = 0;
    var ctr_be:  u8[4] = [0; 4];
    while emitted < mask_len {
        ctr_be[0] = ((ctr >> 24) & 0xff) as! u8;
        ctr_be[1] = ((ctr >> 16) & 0xff) as! u8;
        ctr_be[2] = ((ctr >> 8) & 0xff) as! u8;
        ctr_be[3] = (ctr & 0xff) as! u8;
        var st = crypto::sha256_init();
        crypto::sha256_update(st, seed);
        crypto::sha256_update(st, ctr_be[..]);
        let h = crypto::sha256_final(st);
        let rem = mask_len - emitted;
        let take = if rem < 32 { rem } else { 32 };
        out.append(h[..take]);
        emitted += take;
        ctr += 1;
    }
}

fn trim_leading_zeros(b: const u8[:]) -> const u8[:] {
    var i: i64 = 0;
    while i < b.len && b[i] == 0 { i += 1; }
    return b[i..];
}

// RFC 8017 §8.2.2 RSASSA-PKCS1-v1_5 SHA-256 verification (constant-time full-EM match).
fn verify_pkcs1_v15_sha256(n_be: const u8[:], e_be: const u8[:], msg: const u8[:], sig_be: const u8[:]) -> bool {
    let mod_n = trim_leading_zeros(n_be);
    let exp_e = trim_leading_zeros(e_be);
    let k = mod_n.len;
    if k < 62 || k > MAX_BYTES || sig_be.len != k || exp_e.len == 0 { return false; }

    var em: u8[>..] = [];
    if !mod_exp(sig_be, exp_e, mod_n, em) { return false; }

    let digest = crypto::sha256(msg);
    var expected: u8[>..] = [];
    expected.push(0x00);
    expected.push(0x01);
    let ps_len = k - 3 - 19 - 32;
    for _ in ps_len { expected.push(0xff); }
    expected.push(0x00);
    expected.append(SHA256_DER_PREFIX[..]);
    expected.append(digest[..]);
    return ct_eq(em[..], expected[..]);
}

// RFC 8017 §8.1.2 / §9.1.2 RSASSA-PSS SHA-256 verification (TLS 1.3 `rsa_pss_rsae_sha256` / OIDC `PS256`).
fn verify_pss_sha256(n_be: const u8[:], e_be: const u8[:], msg: const u8[:],
                     sig_be: const u8[:], salt_len: i64 = 32) -> bool {
    let mod_n = trim_leading_zeros(n_be);
    let exp_e = trim_leading_zeros(e_be);
    let k = mod_n.len;
    if salt_len < 0 || k < 32 + salt_len + 2 || k > MAX_BYTES || sig_be.len != k || exp_e.len == 0 {
        return false;
    }

    var em: u8[>..] = [];
    if !mod_exp(sig_be, exp_e, mod_n, em) { return false; }
    if em[k - 1] != 0xbc { return false; }

    // Count exact modulus bit length so top unused bits of EM[0] are checked per RFC 8017 §9.1.2 step 4.
    var top_bits: i32 = 0;
    var fb = mod_n[0];
    while fb > 0 {
        top_bits += 1;
        fb >>= 1;
    }
    let em_bits = (k - 1) * 8 + top_bits - 1;
    let em_len = (em_bits + 7) / 8;
    let em_off = k - em_len;
    if em_len < 32 + salt_len + 2 { return false; }
    if em_off == 1 && em[0] != 0 { return false; }
    let em_s = em[em_off..k];

    let unused_bits: u32 = ((em_len * 8) - em_bits) as! u32;
    let top_mask:    u8  = ((0xff00 >> unused_bits) & 0xff) as! u8;
    if (em_s[0] & top_mask) != 0 { return false; }

    let db_len = em_len - 32 - 1;
    let h_slice = em_s[db_len..db_len + 32];
    var db_mask: u8[>..] = [];
    mgf1_sha256(h_slice, db_len, db_mask);

    var db: u8[>..] = [];
    for i in db_len { db.push(em_s[i] ^ db_mask[i]); }
    db[0] &= (top_mask ^ 0xff);

    let ps_len = db_len - salt_len - 1;
    for i in ps_len {
        if db[i] != 0 { return false; }
    }
    if db[ps_len] != 0x01 { return false; }

    let m_hash = crypto::sha256(msg);
    let zeros8: u8[8] = [0; 8];
    var st = crypto::sha256_init();
    crypto::sha256_update(st, zeros8[..]);
    crypto::sha256_update(st, m_hash[..]);
    crypto::sha256_update(st, db[ps_len + 1..db_len]);
    let h_prime = crypto::sha256_final(st);
    return ct_eq(h_prime[..], h_slice);
}
