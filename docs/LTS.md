# K Language v1.0 Compatibility & LTS Support Policy

## 1. SemVer Compatibility Guarantee (`v1.x`)

Starting with **`v1.0.0`**, K strictly adheres to Semantic Versioning (`MAJOR.MINOR.PATCH`):

- **Language Syntax & Semantics (`docs/k_spec.md`)**: Valid K 1.0 programs continue to compile and preserve behavior across all `v1.x` releases.
- **Tier-1 Standard Library Modules**: Public functions, structs, constants, and error codes in Tier-1 modules (`test/compat_v1/stdlib_api_v1.lock`) are frozen and guarded automatically by `test/compat_v1_gate.py`.
- **C FFI ABI & Diagnostics**: `extern`/`export` C11 ABI layouts, `k.kcl` v1 schema, `k.lock` format, `--diagnostics json`, `k verify --json`, SARIF 2.1.0, and `k sbom` CycloneDX 1.5 outputs remain backwards compatible throughout `v1.x`.
- **Deprecated Compatibility Aliases**: Legacy syntax aliases (such as `reusable` / `reusable[]`, superseded by `slot_pool<T>` / `slice_pool<T>`) remain supported across `v1.x` and will only be removed in a future `v2.0.0`.

## 2. Stability Tiers

| Tier | Scope | Guarantee |
| :--- | :--- | :--- |
| **Stable v1.0 (GA)** | C11 backend (default), Tier-1 stdlib (`std`, `os`, `time`, `sync`, `context`, `net`, `tls`, `crypto*`, `sql`, `net.{pg,mysql,redis,kafka}`, `http*`, `json`, `hex`, `base64`, `binary`, `hash`, `diag.{pprof,sbom}`, `security.{secret,attest}`), `k verify --solver builtin`, `k.kcl`/`k.lock`/`k sbom`/`k symbolize`, LSP/DAP | Full `v1.x` backwards compatibility + security backports |
| **Tier-2 Evolving** | Remaining specialized pure-K stdlib modules (`stdlib/*` not in Tier-1 lock) | Additive-first evolution; minimum 2 minor releases deprecation notice before breaking change |
| **Preview / Experimental** | `--backend=native` (pure-K ARM64 & x86_64 machine-code backend) | Opt-in preview in `v1.0`; promoted to Stable in `v1.x` once parity gates complete |

## 3. Deprecation Window

No stable feature or Tier-1 stdlib API may be deprecated without:
1. A documented replacement and compiler/doc deprecation notice, AND
2. A deprecation window of **at least 2 minor releases AND 12 calendar months** (actual removal deferred to the next major version `v2.0.0`).

## 4. Long-Term Support (LTS) & Security SLA

- **LTS Cadence**: `v1.0` and every subsequent even minor release (`v1.2`, `v1.4`, ...) is designated **LTS** and receives **24 months** of backported security fixes and critical correctness/regression patches.
- **Standard Releases**: Odd minor releases (`v1.1`, `v1.3`, ...) receive patches until 6 months after the next minor release.
- **Security Response SLA**:
  - Critical / High CVEs (crypto, TLS, memory safety, supply-chain verification): acknowledgement within **24 hours**, patch + signed release within **72 hours**.
  - Medium / Low vulnerabilities: resolved in the next scheduled patch release (`<= 30 days`).
