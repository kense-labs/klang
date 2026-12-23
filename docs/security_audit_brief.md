# K Language Enterprise GA Security Audit Brief (`v1.0.0`)

This document defines the Trusted Computing Base (TCB), threat model, cryptographic inventory, and formal verification evidence package prepared for independent third-party security auditing (**GA-2b**).

## 1. Scope & Trusted Computing Base (TCB)

| Component | Location | Language | Audit Focus |
| :--- | :--- | :--- | :--- |
| Pure-K TLS 1.3 & X.509v3 | `stdlib/tls.k` | Pure K | RFC 8446 state machine, X25519 (`0x001d`) + NIST P-256 (`0x0017`) dual ECDHE `key_share`, transcript hashing, key schedule zeroization (`secure_zero`), X.509v3 chain & RFC 6125 SAN/CN verification, `TrustStore` & `RevocationPolicy` |
| Pure-K Cryptographic Primitives | `stdlib/crypto.k`, `stdlib/crypto/{aes256,xchacha20,ed25519,rsa,x509,crl,ocsp,pkcs8,jwks,jwt,totp}.k` | Pure K | Constant-time scalar/field arithmetic (`ct_eq`, `ct_select_u64`), RFC 7748 X25519, NIST P-256 ECDH (`p256_scalar_mul`/`p256_ecdh`), RFC 8032 Ed25519, RFC 8439 ChaCha20-Poly1305, AES-GCM, ECDSA P-256, PKCS#1 v1.5 / PSS, PBKDF2 / HKDF |
| Security & Attestation Modules | `stdlib/security/{secret,attest,policy,oauth2,rbac}.k` | Pure K | Zero-leak secret redaction & wiping, Ed25519 SLSA attestation, deny-overrides-allow ABAC |
| C11 Embedded Runtime | `src/runtime/runtime*.h` | C11 | Virtual-memory demand-committed data stack guard pages, OS CSPRNG (`getrandom` / `BCryptGenRandom`), `k_os_load_system_roots` (read-only root CA extraction), constant-time memory zeroization |
| Compiler & Supply Chain | `src/k/cli_update.k`, `src/k/project_cli.k`, `scripts/package_release.py` | Pure K / Python | Fail-closed SHA-256 + Ed25519 release/package signature verification, CycloneDX 1.5 SBOM, 3-stage bit-identical self-hosting bootstrap |

## 2. Threat Model

1. **Network Adversary (Dolev-Yao)**: Active MITM against TLS 1.3 handshakes, record framing, post-handshake `KeyUpdate`, certificate chains, CRL/OCSP revocation proofs, and database/middleware TLS upgrades (`net.pg`, `net.mysql`, `net.redis`).
2. **Untrusted Parser Inputs**: Malformed ASN.1/DER, X.509, CRL, OCSP, PEM, HTTP/1.1, HTTP/2, JSON, TOML, YAML, CBOR, Protobuf, and PostgreSQL/MySQL/RESP/Kafka wire frames — must never trigger out-of-bounds access, integer overflow, unbounded memory allocation, or crash.
3. **Timing Side-Channels**: Secret-dependent branches, table lookups, or variable-time division on private keys, nonces, MAC tags, and password proofs.
4. **Supply Chain Tampering**: Tampered release archives, downgraded `SHA256SUMS`, forged `k.lock` entries, or poisoned registry mirrors.

## 3. Existing Verification Evidence

- **Native Formal Verification (`k verify --solver builtin --stats`)**: 480+ stdlib contract obligations proved overflow-free and postcondition-valid with witness SAT and mutant-caught checks (`test/stdlib_verify_gate.py`).
- **TLA+ / TLC Protocol & Concurrency Models**: `verification/verify_all.py` + `specs/tla/` (including `SupplyChainInstall.tla`).
- **Cross-Implementation TLS 1.3 Interop Matrix**: `test/tls_matrix_interop.py` (OpenSSL 3.x + Go `crypto/tls` bidirectional + mTLS + BoringSSL hook).
- **Automated Constant-Time Audit**: `test/ct_sidechannel_test.py` (static `-O2` ASM zero-division audit + Welch's t-test timing verification).
- **Continuous Nightly Fuzzing**: `.github/workflows/fuzz.yml` (ASan + UBSan across compiler frontend, PKI/TLS decoders, and network/format parsers).
- **4-OS Merged 100.00% Line Coverage**: `.github/workflows/coverage.yml` (`S1..S8` across Linux, macOS, Windows, WASI).

## 4. External Audit Sign-Off Criteria (GA-2b)

- [ ] Independent cryptographic review of `stdlib/crypto/` & `stdlib/tls.k` completed.
- [ ] Zero unresolved Critical or High findings; all Medium findings fixed or documented with mitigating controls.
- [ ] Final signed audit report archived under `verification/ga-v1.0/security_audit_report.pdf` (or `.md`).
