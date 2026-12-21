// The K standard library: `security.oauth2` — pure-K RFC 7636 OAuth 2.0 PKCE
// (`S256` SHA-256 + Base64URL without padding, verifier validation, constant-time
// challenge check, authorization URL builder, and token expiration check).

namespace oauth2;

import std;
import crypto.sha256;
import base64;

fn pkce_valid_verifier_len(n: i64) -> bool
    ensures rfc7636: result == (43 <= n && n <= 128)
{
    return n >= 43 && n <= 128;
}

fn pkce_is_unreserved(c: u8) -> bool
    ensures ascii_ok: !result || (c >= '-' && c <= '~')
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~';
}

fn oauth_token_expired(now_s: i64, issued_s: i64, expires_in: i64) -> bool
    requires 0 <= now_s && now_s <= 1000000000000 &&
             0 <= issued_s && issued_s <= 1000000000000 &&
             0 <= expires_in && expires_in <= 1000000000
    ensures exact: result == (now_s >= issued_s + expires_in)
{
    return now_s >= issued_s + expires_in;
}

// Validate an RFC 7636 §4.1 PKCE code_verifier (43..128 unreserved URI chars).
fn validate_verifier(verifier: const u8[:]) -> bool {
    if !pkce_valid_verifier_len(verifier.len) { return false; }
    for i in verifier.len {
        if !pkce_is_unreserved(verifier[i]) { return false; }
    }
    return true;
}

// Compute RFC 7636 §4.2 `S256` code_challenge = BASE64URL-ENCODE(SHA256(ASCII(verifier))) (no padding).
fn pkce_s256_challenge(verifier: const u8[:], out: u8[>..]&) -> bool {
    if !validate_verifier(verifier) { return false; }
    let digest = sha256::digest(verifier);
    base64::encode_url(out, digest[..], false);
    return true;
}

// Constant-time comparison of `pkce_s256_challenge(verifier)` against `expected_challenge`.
fn pkce_verify_s256(verifier: const u8[:], expected_challenge: const u8[:]) -> bool {
    var calc: u8[>..] = [];
    if !pkce_s256_challenge(verifier, calc) { return false; }
    if calc.len != expected_challenge.len { return false; }
    var diff: u8 = 0;
    for i in calc.len { diff |= calc[i] ^ expected_challenge[i]; }
    return diff == 0;
}

fn append_url_encoded(s: const u8[:], out: u8[>..]&) {
    const HEX: u8[16] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F'];
    for i in s.len {
        let c = s[i];
        if pkce_is_unreserved(c) {
            out.push(c);
        } else {
            out.push('%');
            out.push(HEX[((c >> 4) & 0x0f) as i64]);
            out.push(HEX[(c & 0x0f) as i64]);
        }
    }
}

// Build an OAuth 2.0 Authorization Code + PKCE (S256) request URL.
fn build_auth_url(auth_endpoint: const u8[:], client_id: const u8[:], redirect_uri: const u8[:],
                  scope: const u8[:], state: const u8[:], code_challenge: const u8[:], out: u8[>..]&) {
    out.append(auth_endpoint);
    out.append("?response_type=code&client_id=");
    append_url_encoded(client_id, out);
    out.append("&redirect_uri=");
    append_url_encoded(redirect_uri, out);
    out.append("&scope=");
    append_url_encoded(scope, out);
    out.append("&state=");
    append_url_encoded(state, out);
    out.append("&code_challenge=");
    append_url_encoded(code_challenge, out);
    out.append("&code_challenge_method=S256");
}
