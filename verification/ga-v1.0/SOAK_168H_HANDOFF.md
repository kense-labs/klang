# GA-5b 7×24h (168h) Multi-Platform Soak Handoff Runbook

> **For future agents resuming around or after `2026-12-30 20:35 (+08:00)`**:
> Read this file first to verify, collect, archive, clean up, and advance K `v1.0.0` Enterprise GA sign-off.

## 1. Snapshot & Timeline

- **Baseline Commits (local `main`, not yet pushed as of start)**:
  - `98c673c` `feat(ga): complete Enterprise GA v1.0.0-rc.1 gates (GA-1..GA-5), security fixes and 4-platform verification`
  - `9d2975f` / `ab6d673` / `cbd7101` Blood-inspired M1–M4 (definition-addressed store, modular `builtin-v6` proof cache, `fails`/`?`/`catch`/`??`, static capabilities `needs`/`provide`, refinement aliases, `testing::{Tape,FakeClock,MemFs,CaptureConsole}`, 10 Z3 soundness theorems)
  - `83bbd1f` `fix(ga): fix kv_store compaction leak & soak bounds, refresh 3-stage fixed point, wire 61 Z3 theorems` (fixed real `kv_store::compact_wal` in-memory pool leak + `soak_service.k` monotonic clock & SLO window caught during the initial 168h attempt!)
- **Verified Compiler/Runtime**: `k v0.9.3-10-g83bbd1f (runtime ec213ca8a1ab)` (`FIXED_POINT_IDENTICAL` on macOS ARM64 & Linux ARM64; MSVC 19.44 verified on Windows 11 AMD64)
- **168h Soak Restart (with fixed O(1)-memory `kv_store` + `soak_service`)**: `2026-12-23 20:30 (+08:00)` (`--duration-sec 604800`); **Linux ARM64 restarted** `2026-12-26 00:10 (+08:00)` after OrbStack VM reboot; **Windows 11 AMD64 restarted** `2026-12-26 12:06 (+08:00)` with direct file-backed stdout (`C:\Temp\soak_168h_win.out`) after original wrapper PID `44924` exited mid-run
- **Expected Completion**: macOS `2026-12-30 20:35 (+08:00)`; Linux `2027-01-02 00:15 (+08:00)`; Windows `2027-01-02 12:10 (+08:00)`

## 2. Active Detached 168h Soak Jobs

| Platform | Host / VM | Wrapper PID → Worker PID | Live Log | Output Report Path |
| :--- | :--- | :--- | :--- | :--- |
| **macOS ARM64** | Local Mac (`caffeinate -i -w 23533` attached, PID `23534`) | `23533` (`PPID=1`) → `23548` (`soak_service`, ~1.3 MB RSS) | `/tmp/klang_soak_168h_macos.log` | `verification/ga-v1.0/soak_macos_arm64.json` |
| **Linux ARM64** | OrbStack VM `klang-ga-linux` (Ubuntu 24.04, `setsid -f`) | `392` (`PPID=1`) → `401` (`soak_service`, ~1.8 MB RSS) | VM `/root/soak_168h_linux.log` | `verification/ga-v1.0/soak_linux_arm64.json` (mounted via `/mnt/mac/...`) |
| **Windows 11 AMD64** | SSH host `4090` (WMI `Win32_Process.Create` detached, file-backed `C:\Temp\soak_168h_win.out`) | `54796` (`python`) → `22432` (`soak_service_168h.exe`, ~5.0 MB WS) | `4090:C:\Temp\soak_168h_win.log` + `.out` | `4090:C:\Temp\soak_windows_x64.json` |

## 3. Mid-Run Health Check Commands

```sh
# macOS
ps -Ao pid,ppid,pcpu,rss,etime,command | grep -E "run_soak\.py|soak_service|caffeinate" | grep -v grep

# Linux (OrbStack)
orb -m klang-ga-linux -u root ps -eo pid,ppid,pcpu,rss,etime,args | grep -E "run_soak\.py|soak_service" | grep -v grep

# Windows (SSH 4090)
ssh -o BatchMode=yes 4090 'powershell -NoProfile -Command "Get-Process soak_service_168h -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,CPU,WorkingSet64; Get-Content C:\Temp\soak_168h_win.log -ErrorAction SilentlyContinue"'
```

## 4. Day-7 Completion & Sign-Off Procedure (`>= 2026-12-30 20:35 +08:00`)

### Step A — Pull Windows Report & Validate All 3 JSON Reports

```sh
cd /Volumes/GXF-Q-8T/kense/klang

# 1. Fetch Windows 168h report
scp 4090:C:/Temp/soak_windows_x64.json verification/ga-v1.0/soak_windows_x64.json
chmod 644 verification/ga-v1.0/soak_windows_x64.json

# 2. Verify all 3 reports exist, passed, ran >= 604800s, and leaked 0 taskRegions
python3 - <<'PY'
import json
from pathlib import Path
for name in ("soak_macos_arm64.json", "soak_linux_arm64.json", "soak_windows_x64.json"):
    p = Path("verification/ga-v1.0") / name
    assert p.is_file(), f"MISSING: {p}"
    d = json.loads(p.read_text(encoding="utf-8"))
    print(name, d["platform"], f"elapsed={d['elapsed_sec']}s",
          f"iters={d['iterations']:,}", f"faults={d['fault_ops']:,}",
          f"taskRegions={d['runtime_mem_snapshot']['taskRegions']}", d["status"])
    assert d["status"] == "PASS"
    assert d["duration_target_sec"] >= 604800
    assert d["elapsed_sec"] >= 604000
    assert d["runtime_mem_snapshot"]["taskRegions"] == 0
print("GA-5b 3-OS 168H SOAK VALIDATION: PASS")
PY
```

### Step B — Mark GA-5b Complete & Update Docs

1. Check off **GA-5b** in `verification/ga-v1.0/README.md` (`- [x] **GA-5b**`) and record the exact 168h iteration/fault/RSS totals for all 3 platforms.
2. Update `docs/roadmap.md`, `docs/zh/roadmap.md`, and `CHANGELOG.md` to mark **GA-5** 100% Complete (`GA-5a/5b/5c`).
3. Verify docs site links still pass:
   ```sh
   python3 docs/site/build.py --out /tmp/klang_site_check --check && rm -rf /tmp/klang_site_check
   ```
4. Commit the 3 archived 168h reports and doc updates locally:
   ```sh
   git add verification/ga-v1.0/soak_{macos_arm64,linux_arm64,windows_x64}.json \
           verification/ga-v1.0/README.md docs/roadmap.md docs/zh/roadmap.md CHANGELOG.md
   git commit -m "chore(ga): archive GA-5b 168h multi-platform soak reports (macOS, Linux, Windows)"
   ```

### Step C — Optional Cleanup of Ephemeral Soak Environments (Ask User First)

- OrbStack Linux VM: `orb delete -f klang-ga-linux`
- Windows 4090 scratch files:
  ```sh
  ssh -o BatchMode=yes 4090 'powershell -NoProfile -Command "Remove-Item -Recurse -Force C:\Temp\klang-ga,C:\Temp\soak_service_168h.exe,C:\Temp\run_soak_168h_win.py,C:\Temp\soak_168h_win.log,C:\Temp\soak_windows_x64.json -ErrorAction SilentlyContinue"'
  ```
- macOS log: `rm -f /tmp/klang_soak_168h_macos.log`

### Step D — Remaining Final Steps Before Tagging `v1.0.0`

1. **Push & verify GitHub Actions 4-OS CI green** (only push with user confirmation): `ci.yml`, `coverage.yml` (merged 100.00% across macOS/Linux/Windows/WASI), `ga1_db_interop`, `fuzz.yml`.
2. **GA-2b External Security Audit**: Archive signed third-party audit report under `verification/ga-v1.0/security_audit_report.md` (or `.pdf`) per `docs/security_audit_brief.md` with 0 unresolved High/Critical findings.
3. **Cut `v1.0.0` Enterprise GA LTS Tag**: Update `CHANGELOG.md` release date, tag `v1.0.0`, and publish via `.github/workflows/release.yml` (CycloneDX 1.5 SBOM + Sigstore Cosign OIDC `.bundle`).

## 5. Recovery If Any Host Rebooted / Slept Mid-Run

If a platform's process stopped before producing its `soak_*.json`, inspect its log (`Section 2`) and relaunch only the interrupted platform:
- **macOS**: `python3 test/soak/run_soak.py build/k --duration-sec 604800 --report verification/ga-v1.0/soak_macos_arm64.json` (detached + `caffeinate -i -w <pid>`)
- **Linux**: `orb -m klang-ga-linux -u root` -> `cd /root/klang-ga && python3 test/soak/run_soak.py build/k --duration-sec 604800 --report /mnt/mac/Volumes/GXF-Q-8T/kense/klang/verification/ga-v1.0/soak_linux_arm64.json`
- **Windows (`4090`)**: relaunch `python C:\Temp\run_soak_168h_win.py` via `Invoke-CimMethod -ClassName Win32_Process -MethodName Create`.
