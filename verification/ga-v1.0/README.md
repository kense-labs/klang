# Enterprise GA (`v1.0.0`) Verification & Sign-Off Evidence Ledger

This directory collects the auditable verification evidence required before tagging `v1.0.0`.

## Automated Engineering Gates (Verified In-Repo)

| Gate | Scope | Command / Artifact |
| :--- | :--- | :--- |
| **Phase 0: Baseline Hygiene** | 3-stage bit-identical self-hosting fixed point (`Stage-0 == Stage-1 == Stage-2`) + 100% repo formatting clean | `k format --check samples stdlib src/k extensions/cordis` + `cmp build/generated/stage1/k_selfhost.{c,h} bootstrap/k_selfhost.{c,h}` |
| **GA-1: DB & Middleware Production Drivers** | Pure-K TLS 1.3 + `context::Context` + `sql::Params`/`TxState`/`ConnPool` across `net.pg`, `net.mysql`, `net.redis`, `net.kafka` + live container CI (`postgres:16`, `mysql:8.4`, `redis:7`, `apache/kafka:3.8.0`) | `test/stdlib/stdlib_wave27_ga1_tls_ctx_drivers.k`, `test/ga1_live_containers.py`, `.github/workflows/ci.yml` (`ga1_db_interop`) |
| **GA-2a: Pure-K TLS Roots, Matrix Interop & CT Audit** | OS system root CA loader (`k_os_load_system_roots` + `tls::TrustStore`), CRL/OCSP `RevocationPolicy`, OpenSSL 3.x + Go `crypto/tls` bidirectional/mTLS matrix, static ASM zero-div + `dudect` Welch's t-test | `test/stdlib/stdlib_wave28_ga2_ga3_roots_prof.k`, `test/tls_matrix_interop.py`, `test/ct_sidechannel_test.py`, `docs/security_audit_brief.md` |
| **GA-3: Runtime Profiler, Symbolization & Continuous Fuzz** | `ITIMER_PROF` CPU sampler, memory/region JSON snapshot, crash `K_BACKTRACE=1`, `k symbolize` DWARF tool, nightly ASan+UBSan fuzz workflow | `stdlib/diag/pprof.k`, `k symbolize`, `.github/workflows/fuzz.yml` |
| **GA-4: v1.0 Freeze, Compat Lock & LTS** | 208 stdlib modules, Tier-1 API lock (`test/compat_v1/stdlib_api_v1.lock`), C ABI + JSON/SBOM schema lock, official LTS policy | `test/compat_v1_gate.py`, `docs/LTS.md`, `docs/zh/LTS.md` |
| **GA-5a & GA-5c: Supply Chain Security & Air-Gapped Drill** | Release CycloneDX 1.5 SBOM + Cosign OIDC keyless `.bundle`, `k update --verify-sig` Ed25519 verification, signed `k publish --sign-key --registry`, `k sbom`, TLA+ `SupplyChainInstall.tla` (1,716 states / 3 mutants killed), and air-gapped offline signed install + locked build drill | `.github/workflows/release.yml`, `specs/tla/SupplyChainInstall.tla`, `src/k/cli_update.k`, `src/k/project_cli.k`, `test/cli_commands_test.py` |
| **Native Formal Verification** | Pure-K built-in SMT prover across core stdlib (`484` obligations / `135` target groups, `0` counterexamples, `0` vacuous, `0` weak-spec, `0` unknown) | `python3 test/stdlib_verify_gate.py build/k` |
| **ASan + LSan + UBSan & 3-OS Coverage Audit** | Zero ASan/UBSan findings on macOS & **zero leaks under Linux LeakSanitizer (`detect_leaks=1`)** across `Wave 21/27/28` + `soak_service`; 100.00% LLVM diff coverage on `S3:runtime` (macOS Clang `178/178`, Linux Clang `22/22` root-CA path, Windows `clang-cl` `11/11` `k_ct_eq` + `100%` Win32 backtrace + `109/109` Win32 GA runtime), `S5:stdlib_k` (`511/511`), `S7:vscode` (`48/48`), and `S8:scripts` (`2,311/2,311`) | `.github/workflows/fuzz.yml`, `.github/workflows/coverage.yml` |
| **4-Platform Real-Toolchain Matrix & 60s Soak** | Verified live on **macOS ARM64** (Clang 21), **Ubuntu 24.04 Linux ARM64** (OrbStack, Clang 18 + LSan), **Windows 11 AMD64** (MSVC 19.44 + Clang-CL 22.1.8), and **`wasm32-wasip1` WASI** (WASI SDK 25.0 + Wasmtime 29.0.1: `wasi.py` + `wasi_header_abi.py`); 3-OS soak: **138.4M total iterations, 19.8M injected faults, 0 leaks (`taskRegions=0`)** | `verification/ga-v1.0/soak_macos_arm64_60s.json`, `soak_linux_arm64_60s.json`, `soak_windows_x64_60s.json` |

## External / Long-Duration Sign-Off Checklist (Required Before Tagging `v1.0.0`)

- [ ] **GA-2b**: External third-party cryptographic & TLS security audit report archived here (`security_audit_report.pdf` / `.md`) with 0 unresolved High/Critical issues.
- [ ] **GA-5b**: Full 7×24 (168h) multi-platform soak reports archived here (`soak_linux_arm64.json`, `soak_macos_arm64.json`, `soak_windows_x64.json`) — **currently running across macOS ARM64, OrbStack Linux ARM64, and Windows 11 AMD64 (ETA `2026-12-30 17:05 +08:00`)**; see [SOAK_168H_HANDOFF.md](SOAK_168H_HANDOFF.md) for live PIDs, verification, collection, and GA sign-off runbook.
- [x] **GA-5c**: Air-gapped offline installation, Ed25519 `SHA256SUMS.sig` verification (`KLANG_VERIFY_PUBKEY`), signed private registry publish, `--offline --locked` build, and CycloneDX 1.5 SBOM drill verified.
