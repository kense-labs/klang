// The K standard library: `security.secret` — pure-K zero-leak secret buffers,
// constant-time comparison, bounded log redaction, domain-separated HKDF-style
// subkey derivation, and epoch-based key rotation with formally verified bounds.

namespace secret;

import std;
import crypto;

root struct SecretBuf {
    data:  u8[>..] = [],
    epoch: i64     = 0,
}

root struct KeyRing {
    active_key:   u8[>..] = [],
    prev_key:     u8[>..] = [],
    active_epoch: i64     = 0,
    has_prev:     bool    = false,
}

fn secret_valid_len(n: i64) -> bool
    ensures valid: result == (1 <= n && n <= 65536)
{
    return 1 <= n && n <= 65536;
}

// Guarantee log redaction never exposes more than `head` chars OR >25% of a secret.
fn secret_redact_visible(len: i64, head: i64) -> i64
    requires 0 <= len && len <= 65536 && 0 <= head && head <= 8
    ensures bounded: 0 <= result && result <= head && result * 4 <= len
{
    let cap = len / 4;
    if cap < head { return cap; }
    return head;
}

fn secret_epoch_valid(epoch: i64, min_epoch: i64, max_epoch: i64) -> bool
    requires 0 <= min_epoch && min_epoch <= max_epoch && max_epoch <= 1000000
    ensures exact: result == (min_epoch <= epoch && epoch <= max_epoch)
{
    return min_epoch <= epoch && epoch <= max_epoch;
}

fn init(s: SecretBuf&, raw: const u8[:], epoch: i64 = 1) -> bool {
    if !secret_valid_len(raw.len) || !secret_epoch_valid(epoch, 1, 1000000) { return false; }
    wipe(s);
    s.data.append(raw);
    s.epoch = epoch;
    return true;
}

fn len(s: const SecretBuf&) -> i64 {
    return s.data.len;
}

fn is_empty(s: const SecretBuf&) -> bool {
    return s.data.len == 0;
}

fn wipe(s: SecretBuf&) {
    if s.data.len > 0 {
        secure_zero(s.data[..]);
        s.data.clear();
    }
    s.epoch = 0;
}

fn ct_equals(s: const SecretBuf&, other: const u8[:]) -> bool {
    if s.data.len == 0 { return false; }
    return ct_eq(s.data[..], other);
}

// Render a log-safe redacted preview (e.g. `sk_l***[16B]` or `***[4B]`).
fn redact(s: const SecretBuf&, out: u8[>..]&, max_head: i64 = 4) {
    let clamped_head = if max_head < 0 { 0 } else if max_head > 8 { 8 } else { max_head };
    let vis = if s.data.len <= 65536 { secret_redact_visible(s.data.len, clamped_head) } else { clamped_head };
    if vis > 0 { out.append(s.data[0..vis]); }
    out.append("***[");
    // Append decimal byte length
    var n = s.data.len;
    if n == 0 {
        out.push('0');
    } else {
        var tmp: u8[24] = [0; 24];
        var k:   i64    = 0;
        while n > 0 {
            tmp[k] = ('0' + (n % 10)) as! u8;
            n /= 10;
            k += 1;
        }
        while k > 0 {
            k -= 1;
            out.push(tmp[k]);
        }
    }
    out.append("B]");
}

// Derive a 32-byte domain-separated subkey using HMAC-SHA256(master, "k-subkey\0" || purpose || "\0" || epoch_be64).
fn derive_subkey(master: const SecretBuf&, purpose: const u8[:], epoch: i64, out32: u8[>..]&) -> bool {
    if master.data.len == 0 || purpose.len == 0 || !secret_epoch_valid(epoch, 0, 1000000) { return false; }
    var info: u8[>..] = [];
    info.append("k-subkey");
    info.push(0);
    info.append(purpose);
    info.push(0);
    let ep = epoch as! u64;
    for i in 8 {
        let shift: u64 = ((7 - i) * 8) as! u64;
        info.push(((ep >> shift) & 0xff) as! u8);
    }
    let dk = crypto::hmac_sha256(master.data[..], info[..]);
    out32.clear();
    out32.append(dk[..]);
    return true;
}

fn keyring_rotate(kr: KeyRing&, new_key: const u8[:]) -> bool {
    if !secret_valid_len(new_key.len) || kr.active_epoch >= 1000000 { return false; }
    if kr.active_key.len > 0 {
        if kr.prev_key.len > 0 { secure_zero(kr.prev_key[..]); kr.prev_key.clear(); }
        kr.prev_key.append(kr.active_key[..]);
        kr.has_prev = true;
        secure_zero(kr.active_key[..]);
        kr.active_key.clear();
    }
    kr.active_key.append(new_key);
    kr.active_epoch += 1;
    return true;
}

fn keyring_verify_mac(kr: const KeyRing&, epoch: i64, msg: const u8[:], mac32: const u8[:]) -> bool {
    if kr.active_epoch <= 0 || mac32.len != 32 { return false; }
    if epoch == kr.active_epoch {
        let expected = crypto::hmac_sha256(kr.active_key[..], msg);
        return ct_eq(expected[..], mac32);
    }
    if kr.has_prev && epoch == kr.active_epoch - 1 {
        let expected = crypto::hmac_sha256(kr.prev_key[..], msg);
        return ct_eq(expected[..], mac32);
    }
    return false;
}

fn keyring_wipe_all(kr: KeyRing&) {
    if kr.active_key.len > 0 { secure_zero(kr.active_key[..]); kr.active_key.clear(); }
    if kr.prev_key.len > 0 { secure_zero(kr.prev_key[..]); kr.prev_key.clear(); }
    kr.active_epoch = 0;
    kr.has_prev = false;
}
