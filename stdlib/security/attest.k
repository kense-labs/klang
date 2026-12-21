// The K standard library: `security.attest` — pure-K SLSA / in-toto Ed25519
// signed artifact attestation (`sign_artifact`, `verify_artifact`, canonical
// JSON export) with formally verified digest, signature, and timestamp bounds.

namespace attest;

import std;
import crypto.ed25519;
import hex;

root struct Envelope {
    artifact:   u8[>..] = [],
    version:    u8[>..] = [],
    sha256_hex: u8[>..] = [],
    builder_id: u8[>..] = [],
    built_sec:  i64     = 0,
    sig_hex:    u8[>..] = [],
}

fn attest_valid_built_sec(ts: i64) -> bool
    ensures valid: result == (0 <= ts && ts <= 4000000000)
{
    return 0 <= ts && ts <= 4000000000;
}

fn attest_valid_sha256_len(n: i64) -> bool
    ensures valid: result == (n == 64)
{
    return n == 64;
}

fn attest_valid_sig_hex_len(n: i64) -> bool
    ensures valid: result == (n == 128)
{
    return n == 128;
}

fn is_hex_str(s: const u8[:]) -> bool {
    for c in s {
        let ok = ('0' <= c && c <= '9') || ('a' <= c && c <= 'f') || ('A' <= c && c <= 'F');
        if !ok { return false; }
    }
    return true;
}

fn append_dec(v: i64, out: u8[>..]&) {
    var n = v;
    if n == 0 { out.push('0'); return; }
    var tmp: u8[24] = [0; 24];
    var k:   i64    = 0;
    while n > 0 {
        tmp[k] = ('0' + (n % 10)) as! u8;
        n /= 10;
        k += 1;
    }
    while k > 0 { k -= 1; out.push(tmp[k]); }
}

// Canonical domain-separated signing input:
// "k-attest-v1\0" || artifact || "\0" || version || "\0" || sha256_hex || "\0" || builder_id || "\0" || built_sec
fn canonical_payload(artifact: const u8[:], version: const u8[:], sha256_hex: const u8[:],
                     builder_id: const u8[:], built_sec: i64, out: u8[>..]&) {
    out.clear();
    out.append("k-attest-v1"); out.push(0);
    out.append(artifact); out.push(0);
    out.append(version); out.push(0);
    out.append(sha256_hex); out.push(0);
    out.append(builder_id); out.push(0);
    append_dec(built_sec, out);
}

// Sign a release/package artifact attestation with a 32-byte Ed25519 seed.
fn sign_artifact(seed32: const u8[:], artifact: const u8[:], version: const u8[:],
                 sha256_hex: const u8[:], builder_id: const u8[:], built_sec: i64,
                 env_out: Envelope&) -> bool {
    if seed32.len != 32 || artifact.len == 0 || version.len == 0 || builder_id.len == 0 {
        return false;
    }
    if !attest_valid_sha256_len(sha256_hex.len) || !is_hex_str(sha256_hex) || !attest_valid_built_sec(built_sec) {
        return false;
    }
    var msg: u8[>..] = [];
    canonical_payload(artifact, version, sha256_hex, builder_id, built_sec, msg);
    var sig64: u8[64] = [0; 64];
    if !ed25519::sign(seed32, msg[..], sig64[..]) { return false; }

    env_out.artifact.clear(); env_out.artifact.append(artifact);
    env_out.version.clear(); env_out.version.append(version);
    env_out.sha256_hex.clear(); env_out.sha256_hex.append(sha256_hex);
    env_out.builder_id.clear(); env_out.builder_id.append(builder_id);
    env_out.built_sec = built_sec;
    env_out.sig_hex.clear();
    hex::encode(env_out.sig_hex, sig64[..]);
    return true;
}

// Verify an Ed25519 signed attestation envelope against a 32-byte Ed25519 public key.
fn verify_artifact(pub32: const u8[:], env: const Envelope&) -> bool {
    if pub32.len != 32 || env.artifact.len == 0 || env.version.len == 0 || env.builder_id.len == 0 {
        return false;
    }
    if !attest_valid_sha256_len(env.sha256_hex.len) || !is_hex_str(env.sha256_hex[..]) { return false; }
    if !attest_valid_sig_hex_len(env.sig_hex.len) || !attest_valid_built_sec(env.built_sec) { return false; }
    var sig_raw: u8[>..] = [];
    if !hex::decode(sig_raw, env.sig_hex[..]) || sig_raw.len != 64 { return false; }
    var msg: u8[>..] = [];
    canonical_payload(env.artifact[..], env.version[..], env.sha256_hex[..], env.builder_id[..], env.built_sec, msg);
    return ed25519::verify(pub32, msg[..], sig_raw[..]);
}

fn format_json(env: const Envelope&, out: u8[>..]&) {
    out.append("{\"predicateType\":\"https://slsa.dev/provenance/v1\",\"artifact\":\"");
    out.append(env.artifact[..]);
    out.append("\",\"version\":\"");
    out.append(env.version[..]);
    out.append("\",\"sha256\":\"");
    out.append(env.sha256_hex[..]);
    out.append("\",\"builder\":\"");
    out.append(env.builder_id[..]);
    out.append("\",\"builtAt\":");
    append_dec(env.built_sec, out);
    out.append(",\"sigAlg\":\"Ed25519\",\"signature\":\"");
    out.append(env.sig_hex[..]);
    out.append("\"}");
}
