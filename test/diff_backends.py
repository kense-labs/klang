#!/usr/bin/env python3
"""End-to-end differential, claims, `prove()`, `abortfree`, LSP Code Lens, and cache-invalidation test suite."""

import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def run(cmd, cwd=ROOT, env=None, input_bytes=None):
    return subprocess.run(cmd, cwd=cwd, env=env, input=input_bytes, capture_output=True)


def run_text(cmd, cwd=ROOT, env=None):
    return subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")


def lsp_frame(obj) -> bytes:
    body = json.dumps(obj).encode("utf-8")
    return f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body


def parse_lsp_frames(raw: bytes):
    msgs = []
    pos = 0
    while pos < len(raw):
        hdr_end = raw.find(b"\r\n\r\n", pos)
        if hdr_end < 0:
            break
        hdr = raw[pos:hdr_end].decode("ascii", errors="replace")
        clen = 0
        for ln in hdr.split("\r\n"):
            if ln.lower().startswith("content-length:"):
                clen = int(ln.split(":", 1)[1].strip())
        start = hdr_end + 4
        if clen <= 0 or start + clen > len(raw):
            break
        msgs.append(json.loads(raw[start : start + clen].decode("utf-8")))
        pos = start + clen
    return msgs


def verify_multi_backend(exe: Path, src_path: Path, expected_out: str, check_native: bool = True):
    """Run the same program across TinyCC JIT, C -O0, C -O2, C -O2 --no-restrict, and Native ARM64."""
    with tempfile.TemporaryDirectory(prefix="klang_diff_") as td:
        tdp = Path(td)

        # 1. TinyCC JIT
        r_jit = run_text([str(exe), "run", str(src_path)])
        assert r_jit.returncode == 0, f"JIT failed on {src_path.name}:\n{r_jit.stderr}"
        assert r_jit.stdout.strip() == expected_out, f"JIT mismatch: {r_jit.stdout!r} != {expected_out!r}"

        _ext = ".exe" if sys.platform == "win32" else ""
        # 2. C -O0
        exe_o0 = tdp / ("out_o0" + _ext)
        r = run_text([str(exe), "build", "-O0", str(src_path), "-o", str(exe_o0)])
        assert r.returncode == 0, f"C -O0 build failed:\n{r.stderr}"
        o0 = run_text([str(exe_o0)])
        assert o0.returncode == 0 and o0.stdout.strip() == expected_out, f"C -O0 mismatch: {o0.stdout!r}"

        # 3. C -O2 (with __restrict)
        exe_o2 = tdp / ("out_o2" + _ext)
        r = run_text([str(exe), "build", "-O2", str(src_path), "-o", str(exe_o2)])
        assert r.returncode == 0, f"C -O2 build failed:\n{r.stderr}"
        o2 = run_text([str(exe_o2)])
        assert o2.returncode == 0 and o2.stdout.strip() == expected_out, f"C -O2 mismatch: {o2.stdout!r}"

        # 4. C -O2 --no-restrict
        exe_nr = tdp / ("out_nr" + _ext)
        r = run_text([str(exe), "build", "-O2", "--no-restrict", str(src_path), "-o", str(exe_nr)])
        assert r.returncode == 0, f"C -O2 --no-restrict build failed:\n{r.stderr}"
        onr = run_text([str(exe_nr)])
        assert onr.returncode == 0 and onr.stdout.strip() == expected_out, f"C -O2 --no-restrict mismatch: {onr.stdout!r}"

        # 5. Native machine-code backend (macOS ARM64, Linux ARM64/x86_64, Windows x86_64)
        _arch = platform.machine().lower()
        _nat_ok = ((sys.platform == "darwin" and _arch in ("arm64", "aarch64")) or
                   (sys.platform.startswith("linux") and _arch in ("x86_64", "amd64", "arm64", "aarch64")) or
                   (sys.platform == "win32" and _arch in ("x86_64", "amd64")))
        if check_native and _nat_ok:
            exe_nat = tdp / ("out_native.exe" if sys.platform == "win32" else "out_native")
            r = run_text([str(exe), "build", "--backend=native", str(src_path), "-o", str(exe_nat)])
            assert r.returncode == 0, f"Native build failed on {src_path.name}:\n{r.stderr}"
            onat = run_text([str(exe_nat)])
            assert onat.returncode == 0 and onat.stdout.strip() == expected_out, (
                f"Native mismatch: {onat.stdout!r} != {expected_out!r}"
            )


def main():
    exe = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "k"
    assert exe.exists(), f"compiler not found: {exe}"

    with tempfile.TemporaryDirectory(prefix="klang_e2e_") as td:
        tdp = Path(td)

        # ---- E2E 1: Twin reference vs optimized RLE codec with `abortfree` + `prove()` ----
        rle_k = tdp / "rle_twin.k"
        rle_k.write_text(
            """// Twin reference vs optimized RLE round-trip verified with abortfree + prove()
abortfree fn rle_encode(src: u8[>..]&, out: u8[>..]&) {
    var i: i64 = 0;
    while i < src.len {
        if i < 0 { return; }
        prove(i >= 0 && i < src.len);
        let b = src[i];
        var j = i + 1;
        while j < src.len && j - i < 255 && src[j] == b {
            j += 1;
        }
        out.push((j - i) as! u8);
        out.push(b);
        i = j;
    }
}

abortfree fn rle_decode(enc: u8[>..]&, out: u8[>..]&) {
    var i: i64 = 0;
    while i + 1 < enc.len {
        prove(i >= 0 && i + 1 < enc.len);
        let cnt = enc[i] as i64;
        let b = enc[i + 1];
        for _ in 0..cnt {
            out.push(b);
        }
        i += 2;
    }
}

abortfree fn checksum(xs: u8[>..]&, div: i64) -> i64 {
    if div <= 0 { return 0; }
    prove(div > 0);
    var acc: i64 = 0;
    for i in 0..xs.len {
        acc += xs[i];
    }
    acc / div
}

fn main() {
    var raw: u8[>..] = [7, 7, 7, 9, 9, 42, 42, 42, 42, 1];
    var enc: u8[>..] = [];
    var dec: u8[>..] = [];
    rle_encode(raw, enc);
    rle_decode(enc, dec);
    var eq: i64 = 0;
    if dec.len == raw.len {
        eq = 1;
        for i in 0..raw.len {
            if dec[i] != raw[i] { eq = 0; }
        }
    }
    print(eq);
    print(enc.len);
    print(checksum(dec, 5));
}
""",
            encoding="utf-8",
        )
        # Claims check: abortfree + 0 kept + 0 FFI + distinct roots
        rc = run_text([str(exe), "claims", "--json", "--fail-on-assumed-ffi", str(rle_k)])
        assert rc.returncode == 0, f"rle_twin claims failed:\n{rc.stdout}\n{rc.stderr}"
        dc = json.loads(rc.stdout)
        assert dc["ok"] is True
        assert dc["summary"]["kept_checks"] == 0
        assert dc["summary"]["assumed_ffi"] == 0
        fns_by_name = {f["name"]: f for f in dc["functions"]}
        assert fns_by_name["rle_encode"]["abortfree"] is True
        assert fns_by_name["rle_decode"]["abortfree"] is True
        assert fns_by_name["checksum"]["abortfree"] is True
        assert fns_by_name["rle_encode"]["distinct_roots"] == [["src", "out"]]
        # Verify prove() emits ZERO C code!
        rle_c = tdp / "rle_twin.c"
        assert run_text([str(exe), "-o", str(rle_c), str(rle_k)]).returncode == 0
        assert "k_abort(K_E_ASSERT" not in rle_c.read_text(encoding="utf-8"), "prove() must emit zero runtime checks"
        # Differential execution across ALL 5 backends (JIT, C-O0, C-O2, C-O2 no-restrict, Native ARM64)
        verify_multi_backend(exe, rle_k, "1\n8\n41", check_native=True)
        print("  [E2E PASS] Twin RLE codec (abortfree + prove + 5 backends identical)")

        # ---- E2E 2: Negative soundness tests for `prove()` and `abortfree` ----
        neg_cases = [
            (
                "unproved_prove",
                "fn f(xs: const i64[:], i: i64) -> i64 { prove(i < xs.len); 0 }\n"
                "fn main() { var a: i64[>..] = [1]; var k: i64 = 0; while k < 3 { k += 1; } print(f(a[..], k)); }\n",
                "prove(...) failed",
            ),
            (
                "abortfree_div0",
                "abortfree fn bad_div(a: i64, b: i64) -> i64 { a / b }\n"
                "fn main() { var xs: i64[>..] = [2]; print(bad_div(10, xs[0])); }\n",
                "abortfree fn bad_div may abort",
            ),
            (
                "abortfree_unproved_assert",
                "abortfree fn bad_asrt(x: i64) -> i64 { assert(x > 0); x }\n"
                "fn main() { var xs: i64[>..] = [2]; print(bad_asrt(xs[0])); }\n",
                "unproved assert",
            ),
            (
                "abortfree_abort_call",
                'abortfree fn bad_ab() { abort("boom"); }\n'
                "fn main() { bad_ab(); }\n",
                "calls abort()",
            ),
            (
                "abortfree_unproved_pop",
                "abortfree fn bad_pop(xs: i64[>..<]&) -> i64 { xs.pop() }\n"
                "fn main() { var a: i64[>..<] = []; if a.len == 0 { a.push(1); } print(bad_pop(a)); }\n",
                "pop() requires proving len >= 1",
            ),
            (
                "abortfree_signed_div_minus1",
                "abortfree fn bad_div_neg1(a: i64) -> i64 { a / -1 }\n"
                "fn main() { var xs: i64[>..] = [5]; print(bad_div_neg1(xs[0])); }\n",
                "nonzero and overflow-free",
            ),
            (
                "abortfree_limited_push",
                "abortfree fn bad_lpush(xs: i64[..4]&) { xs.push(1); }\n"
                "fn main() { var a: i64[..4] = []; bad_lpush(a); bad_lpush(a); bad_lpush(a); bad_lpush(a); print(a.len); }\n",
                "push() on limited array requires proving len < cap",
            ),
            (
                "abortfree_resize_neg",
                "abortfree fn bad_resize(xs: i64[>..<]&, n: i64) { xs.resize(n, 0); }\n"
                "fn main() { var a: i64[>..<] = []; var ns: i64[>..] = [1]; bad_resize(a, ns[0]); print(a.len); }\n",
                "resize() requires proving n >= 0",
            ),
            (
                "abortfree_transitive_callee_O0",
                "fn helper_abort() { abort(\"nested\"); }\n"
                "abortfree fn top_af() { helper_abort(); }\n"
                "fn main() { top_af(); }\n",
                "abortfree fn top_af may abort",
            ),
            (
                "abortfree_shift_oob",
                "abortfree fn bad_shl(x: u32, s: i64) -> u32 { x << s }\n"
                "fn main() { var ss: i64[>..] = [4]; print(bad_shl(1, ss[0])); }\n",
                "is in 0..bit_width",
            ),
            (
                "abortfree_move_from_mismatch",
                "abortfree fn bad_mv(dst: u8[:], src: const u8[:]) { dst.move_from(src); }\n"
                "fn main() { var a: u8[>..] = [1, 2]; var b: u8[>..] = [3]; bad_mv(a[..], b[..]); }\n",
                "move_from() requires proving dst.len == src.len",
            ),
            (
                "abortfree_resize_nofill_grow",
                "abortfree fn bad_rsz2(xs: i64[>..<]&, n: i64) { if n >= 0 { xs.resize(n); } }\n"
                "fn main() { var a: i64[>..<] = [1]; var ns: i64[>..] = [3]; bad_rsz2(a, ns[0]); }\n",
                "resize(a, n) without fill requires proving n <= a.len",
            ),
        ]
        for name, code, expect_sub in neg_cases:
            p = tdp / f"{name}.k"
            p.write_text(code, encoding="utf-8")
            extra = ["-O0"] if name.endswith("_O0") else []
            r = run_text([str(exe), "check", *extra, str(p)])
            assert r.returncode != 0, f"Negative test {name} unexpectedly succeeded!"
            combined = r.stdout + r.stderr
            assert expect_sub in combined, f"Negative test {name} missing {expect_sub!r}, got:\n{combined}"
        # Positive check: guarded limited push + signed div with b <= -2 or a >= 0 && b < 0 MUST pass abortfree!
        pos_af = tdp / "pos_af_guards.k"
        pos_af.write_text(
            "abortfree fn safe_ops(xs: i64[..4]&, dst: u8[:], src: const u8[:], a: i64, b: i64, s: i64) -> i64 {\n"
            "    if xs.len < 4 { xs.push(7); }\n"
            "    if dst.len == src.len { dst.move_from(src); }\n"
            "    var r: i64 = 0;\n"
            "    if b <= -2 { r += a / b; }\n"
            "    if a >= 0 && b < 0 { r += a / b; }\n"
            "    if s >= 0 && s < 64 { r += (1 << s); }\n"
            "    r\n"
            "}\n"
            "fn main() {\n"
            "    var buf: i64[..4] = [];\n"
            "    var d: u8[>..] = [0, 0];\n"
            "    var src: u8[>..] = [1, 2];\n"
            "    print(safe_ops(buf, d[..], src[..], 10, -2, 3));\n"
            "    print(buf.len);\n"
            "}\n",
            encoding="utf-8",
        )
        r_pos = run_text([str(exe), "check", "-O0", str(pos_af)])
        assert r_pos.returncode == 0, f"Positive abortfree guard test failed:\n{r_pos.stderr}"
        print(f"  [E2E PASS] All {len(neg_cases)} negative + positive guarded abortfree soundness tests verified")

        # ---- E2E 3: Cache-invalidation soundness test (modifying strictness/code must NOT hit stale cache) ----
        khome = tdp / "khome"
        khome.mkdir()
        env = dict(os.environ)
        env["K_HOME"] = str(khome)
        cache_k = tdp / "cache_sound.k"
        cache_bin = tdp / "cache_bin"
        cache_k.write_text(
            "fn f(a: i64, b: i64) -> i64 { a / b }\n"
            "fn main() { var xs: i64[>..] = [2]; print(f(10, xs[0])); }\n",
            encoding="utf-8",
        )
        r1 = run_text([str(exe), "build", str(cache_k), "-o", str(cache_bin)], env=env)
        assert r1.returncode == 0, f"initial cached build failed:\n{r1.stderr}"
        # Now tighten `f` to `abortfree` without proving `b != 0` -> MUST miss cache and FAIL!
        cache_k.write_text(
            "abortfree fn f(a: i64, b: i64) -> i64 { a / b }\n"
            "fn main() { var xs: i64[>..] = [2]; print(f(10, xs[0])); }\n",
            encoding="utf-8",
        )
        r2 = run_text([str(exe), "build", str(cache_k), "-o", str(cache_bin)], env=env)
        assert r2.returncode != 0, "STALE CACHE BUG: abortfree violation was masked by cached binary!"
        assert "abortfree fn f may abort" in (r2.stdout + r2.stderr)
        print("  [E2E PASS] Cache invalidation rejects tightened abortfree contract (no stale hit)")

        # ---- E2E 4: LSP Code Lens surfaces `abortfree` / `checkfree` / `pure` claims ----
        lsp_file = tdp / "lsp_claims.k"
        lsp_src = (
            "abortfree fn af_fn(x: i64) -> i64 { prove(x == x); x + 1 }\n"
            "checkfree fn cf_fn(x: i64) -> i64 { x + 2 }\n"
            "fn main() { print(af_fn(1) + cf_fn(2)); }\n"
        )
        lsp_file.write_text(lsp_src, encoding="utf-8")
        uri = lsp_file.as_uri()
        payload = b"".join(
            [
                lsp_frame(
                    {
                        "jsonrpc": "2.0",
                        "id": 1,
                        "method": "initialize",
                        "params": {"processId": None, "rootUri": tdp.as_uri(), "capabilities": {}},
                    }
                ),
                lsp_frame({"jsonrpc": "2.0", "method": "initialized", "params": {}}),
                lsp_frame(
                    {
                        "jsonrpc": "2.0",
                        "method": "textDocument/didOpen",
                        "params": {
                            "textDocument": {"uri": uri, "languageId": "k", "version": 1, "text": lsp_src}
                        },
                    }
                ),
                lsp_frame(
                    {
                        "jsonrpc": "2.0",
                        "id": 2,
                        "method": "textDocument/codeLens",
                        "params": {"textDocument": {"uri": uri}},
                    }
                ),
                lsp_frame(
                    {
                        "jsonrpc": "2.0",
                        "id": 4,
                        "method": "textDocument/hover",
                        "params": {"textDocument": {"uri": uri}, "position": {"line": 0, "character": 14}},
                    }
                ),
                lsp_frame(
                    {
                        "jsonrpc": "2.0",
                        "id": 5,
                        "method": "textDocument/hover",
                        "params": {"textDocument": {"uri": uri}, "position": {"line": 0, "character": 37}},
                    }
                ),
                lsp_frame({"jsonrpc": "2.0", "id": 3, "method": "shutdown", "params": None}),
                lsp_frame({"jsonrpc": "2.0", "method": "exit", "params": None}),
            ]
        )
        r_lsp = run([str(exe), "lsp"], input_bytes=payload)
        assert r_lsp.returncode == 0, f"k lsp exited {r_lsp.returncode}: {r_lsp.stderr.decode()}"
        msgs = parse_lsp_frames(r_lsp.stdout)
        lens_resp = [m for m in msgs if m.get("id") == 2]
        assert lens_resp, f"No codeLens response from k lsp: {msgs}"
        titles = [item["command"]["title"] for item in lens_resp[0]["result"]]
        assert any("claims: abortfree" in t for t in titles), f"Missing abortfree code lens: {titles}"
        assert any("claims: checkfree" in t for t in titles), f"Missing checkfree code lens: {titles}"
        hov_af = [m for m in msgs if m.get("id") == 4][0]["result"]["contents"]["value"]
        assert "abortfree fn af_fn" in hov_af, f"Hover on abortfree fn wrong: {hov_af!r}"
        hov_prove = [m for m in msgs if m.get("id") == 5][0]["result"]["contents"]["value"]
        assert "prove(c)" in hov_prove, f"Hover on prove() wrong: {hov_prove!r}"
        print(f"  [E2E PASS] LSP Code Lens & Hover verified: {titles}")

        # 6. V2 Contracts (`requires` / named `ensures` / out-of-line propagation / `default abortfree;` / `may_abort`)
        v2_src = """
fn clamp(x: i64, hi: i64) -> i64
    requires hi_nonneg: hi >= 0
    ensures non_neg: result >= 0
    ensures bounded: result <= hi
{
    if x < 0 { return 0; }
    if x > hi { return hi; }
    return x;
}

abortfree fn safe_lookup(xs: const i64[:], x: i64) -> i64
    requires nonempty: xs.len > 0
{
    let idx = clamp(x, xs.len - 1);
    return xs[idx];
}

fn main() {
    let a: i64[4] = [10, 20, 30, 40];
    print(safe_lookup(a, -5), " ", safe_lookup(a, 2), " ", safe_lookup(a, 99));
}
"""
        v2_k = tdp / "v2_contracts.k"
        v2_k.write_text(v2_src, encoding="utf-8")
        want_v2 = "10 30 40"
        # Test across all 5 backends: JIT, C -O0 (tests out-of-line ensures!), C -O2, C -O2 --no-restrict, Native ARM64
        r_v2_jit = run_text([str(exe), "run", str(v2_k)])
        assert r_v2_jit.returncode == 0 and r_v2_jit.stdout.strip() == want_v2, f"V2 JIT failed: {r_v2_jit.stdout} {r_v2_jit.stderr}"

        for label, extra in [("C -O0", ["-O0"]), ("C -O2", ["-O2"]), ("C -O2 --no-restrict", ["-O2", "--no-restrict"])]:
            out_bin = tdp / f"v2_{label.replace(' ', '_').replace('-', '')}"
            rb = run_text([str(exe), "build", *extra, str(v2_k), "-o", str(out_bin)])
            assert rb.returncode == 0, f"V2 {label} build failed:\n{rb.stderr}"
            rr = run_text([str(out_bin)])
            assert rr.returncode == 0 and rr.stdout.strip() == want_v2, f"V2 {label} run mismatch: {rr.stdout!r}"

        if ((platform.system() == "Darwin" and platform.machine().lower() in ("arm64", "aarch64")) or
            (platform.system() in ("Linux", "Windows") and platform.machine().lower() in ("x86_64", "amd64"))):
            out_nat = tdp / ("v2_native.exe" if sys.platform == "win32" else "v2_native")
            rb = run_text([str(exe), "build", "--backend=native", str(v2_k), "-o", str(out_nat)])
            assert rb.returncode == 0, f"V2 native build failed:\n{rb.stderr}"
            rr = run_text([str(out_nat)])
            assert rr.returncode == 0 and rr.stdout.strip() == want_v2, f"V2 native run mismatch: {rr.stdout!r}"

        # Verify zero runtime assert checks emitted in C -O2 when all requires are proved!
        v2_c = tdp / "v2_contracts.c"
        rc_c = run_text([str(exe), "-O2", "-o", str(v2_c), str(v2_k)])
        assert rc_c.returncode == 0, f"V2 emit C failed: {rc_c.stderr}"
        c_txt = v2_c.read_text(encoding="utf-8")
        assert "k_abort(K_E_ASSERT" not in c_txt, "Proved requires emitted unexpected runtime assert in C!"

        # Verify k claims --json includes proven requires and ensures
        r_cl = run_text([str(exe), "claims", "--json", str(v2_k)])
        assert r_cl.returncode == 0, f"V2 k claims failed: {r_cl.stderr}"
        cl_doc = json.loads(r_cl.stdout)
        kinds = {chk["kind"] for fn_d in cl_doc["functions"] for chk in fn_d["proven_checks"]}
        assert "requires" in kinds and "ensures" in kinds, f"Expected proven requires+ensures in claims, got {kinds}"

        # Unproved requires in normal (non-abortfree) fn: compiles + traps at runtime when violated
        v2_trap_k = tdp / "v2_req_trap.k"
        v2_trap_k.write_text(
            "fn need_pos(x: i64) -> i64 requires pos: x > 0 { return x; }\n"
            "fn main() { var v: i64 = -3; print(need_pos(v)); }\n",
            encoding="utf-8",
        )
        v2_trap_bin = tdp / "v2_req_trap"
        rb = run_text([str(exe), "build", "-O0", str(v2_trap_k), "-o", str(v2_trap_bin)])
        assert rb.returncode == 0, f"Unproved requires in plain fn should compile with runtime guard: {rb.stderr}"
        rt = run_text([str(v2_trap_bin)])
        assert rt.returncode != 0, "Unproved requires runtime guard did not trap on violated precondition!"

        # Unproved requires in abortfree fn: MUST fail compile time
        v2_af_req_k = tdp / "v2_af_req.k"
        v2_af_req_k.write_text(
            "abortfree fn need_pos(x: i64) -> i64 requires pos: x > 0 { return x; }\n"
            "fn main() { var v: i64 = -3; print(need_pos(v)); }\n",
            encoding="utf-8",
        )
        r_af = run_text([str(exe), "check", str(v2_af_req_k)])
        assert r_af.returncode != 0 and "requires" in r_af.stderr and "pos" in r_af.stderr, (
            f"abortfree unproved requires should fail with clause name: rc={r_af.returncode} stderr={r_af.stderr}"
        )

        # Failing named ensures: MUST fail compile time with clause name
        v2_bad_ens_k = tdp / "v2_bad_ens.k"
        v2_bad_ens_k.write_text(
            "export fn bad_id(x: i64) -> i64 ensures always_pos: result > 0 { return x; }\n"
            "fn main() { print(bad_id(1)); }\n",
            encoding="utf-8",
        )
        r_ens = run_text([str(exe), "check", str(v2_bad_ens_k)])
        assert r_ens.returncode != 0 and "ensures always_pos failed" in r_ens.stderr, (
            f"Failing ensures should mention clause name: rc={r_ens.returncode} stderr={r_ens.stderr}"
        )

        # default abortfree; + may_abort fn module strictness profile
        v2_def_bad_k = tdp / "v2_def_bad.k"
        v2_def_bad_k.write_text(
            "default abortfree;\n"
            "fn div_raw(a: i64, b: i64) -> i64 { return a / b; }\n"
            "may_abort fn main() { var b: i64 = 0; print(div_raw(10, b)); }\n",
            encoding="utf-8",
        )
        r_db = run_text([str(exe), "check", str(v2_def_bad_k)])
        assert r_db.returncode != 0, f"default abortfree; should reject unproved div in plain fn: {r_db.stderr}"

        v2_def_ok_k = tdp / "v2_def_ok.k"
        v2_def_ok_k.write_text(
            "default abortfree;\n"
            "fn safe_div(a: i64, b: i64) -> i64 requires pos_b: b > 0 { return a / b; }\n"
            "may_abort export fn risky_div(a: i64, b: i64) -> i64 { return a / b; }\n"
            "may_abort fn main() { print(safe_div(10, 2), \" \", risky_div(10, 2)); }\n",
            encoding="utf-8",
        )
        r_do = run_text([str(exe), "run", str(v2_def_ok_k)])
        assert r_do.returncode == 0 and r_do.stdout.strip() == "5 5", f"default abortfree + may_abort failed: {r_do.stdout} {r_do.stderr}"

        # k format roundtrip on contracts + default abortfree + may_abort
        r_fmt = subprocess.run([str(exe), "format", "-"], input=v2_src, text=True, encoding="utf-8", errors="replace", capture_output=True)
        assert r_fmt.returncode == 0 and "requires hi_nonneg:" in r_fmt.stdout and "ensures non_neg:" in r_fmt.stdout, (
            f"k format failed on V2 contracts: rc={r_fmt.returncode} err={r_fmt.stderr}"
        )
        print("  [E2E PASS] V2 contracts (requires/ensures/out-of-line/default abortfree/may_abort/format) verified across all backends")

        # 7. V4.1 Octagon / Sum-Diff + Houdini Inductive Invariants & V4.2 `struct invariant`
        v4_src = """
struct SliceWindow {
    lo: i64,
    hi: i64,
    cap: i64,
    invariant ordered: 0 <= lo && lo <= hi && hi <= cap,
}

export abortfree fn bin_search(xs: const i64[:], target: i64) -> i64 {
    var lo: i64 = 0;
    var hi: i64 = xs.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let v = xs[mid];
        if v == target { return mid; }
        if v < target { lo = mid + 1; }
        else { hi = mid; }
    }
    return -1;
}

abortfree fn sum_run(src: const i64[:], i: i64, run: i64) -> i64
    requires valid_i: i >= 0 && i <= src.len
    requires valid_run: run >= 0 && run <= src.len
    requires in_range: i + run <= src.len
{
    var acc: i64 = 0;
    for k in 0..run {
        acc += src[i + k];
    }
    return acc;
}

abortfree fn heap_left(heap: const i64[:], i: i64) -> i64
    requires valid_child: i >= 0 && 2 * i + 1 < heap.len
{
    return heap[2 * i + 1];
}

export abortfree fn window_sum(xs: const i64[:], w: SliceWindow) -> i64 {
    if w.cap > xs.len { return 0; }
    var acc: i64 = 0;
    var i: i64 = w.lo;
    while i < w.hi {
        acc += xs[i];
        i += 1;
    }
    return acc;
}

fn main() {
    let a: i64[6] = [2, 5, 8, 12, 16, 23];
    var i: i64 = 2;
    var r: i64 = 3;
    if i == 99 { i = 1; r = 2; }
    var w = SliceWindow { lo: 1, hi: 4, cap: 6 };
    if w.lo < w.hi {
        w.lo = 2;
    }
    print(bin_search(a, 12), " ", bin_search(a, 7), " ", sum_run(a, i, r), " ", heap_left(a, i), " ", window_sum(a, w));
}
"""
        v4_k = tdp / "v4_octagon_inv.k"
        v4_k.write_text(v4_src, encoding="utf-8")
        want_v4 = "3 -1 36 23 20"

        r_v4_jit = run_text([str(exe), "run", str(v4_k)])
        assert r_v4_jit.returncode == 0 and r_v4_jit.stdout.strip() == want_v4, f"V4 JIT failed: {r_v4_jit.stdout} {r_v4_jit.stderr}"

        for label, extra in [("C -O0", ["-O0"]), ("C -O2", ["-O2"]), ("C -O2 --no-restrict", ["-O2", "--no-restrict"])]:
            out_bin = tdp / f"v4_{label.replace(' ', '_').replace('-', '')}"
            rb = run_text([str(exe), "build", *extra, str(v4_k), "-o", str(out_bin)])
            assert rb.returncode == 0, f"V4 {label} build failed:\n{rb.stderr}"
            rr = run_text([str(out_bin)])
            assert rr.returncode == 0 and rr.stdout.strip() == want_v4, f"V4 {label} run mismatch: {rr.stdout!r}"

        if ((platform.system() == "Darwin" and platform.machine().lower() in ("arm64", "aarch64")) or
            (platform.system() in ("Linux", "Windows") and platform.machine().lower() in ("x86_64", "amd64"))):
            out_nat = tdp / ("v4_native.exe" if sys.platform == "win32" else "v4_native")
            rb = run_text([str(exe), "build", "--backend=native", str(v4_k), "-o", str(out_nat)])
            assert rb.returncode == 0, f"V4 native build failed:\n{rb.stderr}"
            rr = run_text([str(out_nat)])
            assert rr.returncode == 0 and rr.stdout.strip() == want_v4, f"V4 native run mismatch: {rr.stdout!r}"

        r_v4_cl = run_text([str(exe), "claims", "--json", str(v4_k)])
        assert r_v4_cl.returncode == 0, f"V4 claims failed: {r_v4_cl.stderr}"
        v4_doc = json.loads(r_v4_cl.stdout)
        assert v4_doc["summary"]["kept_checks"] == 0, f"V4 expected 0 kept checks: {v4_doc['summary']}"
        v4_kinds = {chk["kind"] for fn_d in v4_doc["functions"] for chk in fn_d["proven_checks"]}
        assert "invariant" in v4_kinds, f"Expected proven invariant in claims, got {v4_kinds}"

        # V4.1 & V4.2 negative soundness tests
        v4_neg_cases = [
            ("v4_bad_hi_inc", "abortfree fn f(xs: const i64[:]) -> i64 { var lo: i64 = 0; var hi: i64 = xs.len; while lo < hi { let m = lo + (hi - lo) / 2; if xs[m] == 0 { return m; } hi = hi + 1; } return -1; }\nfn main() { let a: i64[2] = [1,2]; print(f(a)); }\n", ""),
            ("v4_bad_lo_dec", "abortfree fn f(xs: const i64[:]) -> i64 { var lo: i64 = 0; var hi: i64 = xs.len; while lo < hi { let m = lo + (hi - lo) / 2; if xs[m] == 0 { return m; } lo = lo - 1; } return -1; }\nfn main() { let a: i64[2] = [1,2]; print(f(a)); }\n", ""),
            ("v4_bad_overflow_sum", "export abortfree fn f(xs: const i64[:], i: i64, r: i64) -> i64 requires i >= 0 && r >= 0 && i + r < xs.len { return xs[i + r]; }\nfn main() {}\n", ""),
            ("v4_bad_inv_ctor", "struct W { lo: i64, hi: i64, invariant ord: 0 <= lo && lo <= hi, }\nfn main() { let w = W { lo: 5, hi: 2 }; print(w.lo); }\n", "invariant ord failed"),
            ("v4_bad_inv_mut", "struct W { lo: i64, hi: i64, invariant ord: 0 <= lo && lo <= hi, }\nfn main() { var w = W { lo: 1, hi: 2 }; w.lo = 5; print(w.lo); }\n", "invariant ord failed"),
            ("v4_bad_inv_ref_mut", "struct W { lo: i64, hi: i64, invariant ord: 0 <= lo && lo <= hi, }\nfn mut_w(w: W&) { w.lo = 100; }\nfn main() { var w = W { lo: 1, hi: 2 }; mut_w(w); print(w.lo); }\n", "cannot mutate field through untracked reference"),
            ("v4_bad_inv_default", "struct Pos { n: i64, invariant pos: n > 0, }\nfn main() { let p = default<Pos>(); print(p.n); }\n", "invariant pos failed"),
        ]
        for cname, csrc, expect_sub in v4_neg_cases:
            cf = tdp / f"{cname}.k"
            cf.write_text(csrc, encoding="utf-8")
            rc = run_text([str(exe), "check", str(cf)])
            assert rc.returncode != 0 and (not expect_sub or expect_sub in rc.stderr), (
                f"{cname} should fail with {expect_sub!r}: rc={rc.returncode} stderr={rc.stderr}"
            )

        r_v4_fmt = subprocess.run([str(exe), "format", "-"], input=v4_src, text=True, encoding="utf-8", errors="replace", capture_output=True)
        assert r_v4_fmt.returncode == 0 and "invariant ordered:" in r_v4_fmt.stdout, (
            f"k format failed on V4 struct invariant: rc={r_v4_fmt.returncode} err={r_v4_fmt.stderr}"
        )
        print("  [E2E PASS] V4.1 (Octagon/BceSum + Houdini bsearch) & V4.2 (struct invariant) verified across all backends + 7 negative tests")

        # 8. V3 `total fn` + `decreases` termination + C `__attribute__((const/pure))`
        v3_src = """
pure total recursive fn fact(n: i64) -> i64
    requires non_neg: n >= 0
    decreases n
{
    if n <= 1 { return 1; }
    return n * fact(n - 1);
}

pure total fn sum_slice(xs: const i64[:]) -> i64 {
    var acc: i64 = 0;
    var i: i64 = 0;
    while i < xs.len {
        acc += xs[i];
        i += 1;
    }
    return acc;
}

total fn total_bsearch(xs: const i64[:], target: i64) -> i64 {
    var lo: i64 = 0;
    var hi: i64 = xs.len;
    while lo < hi decreases hi - lo {
        let mid = lo + (hi - lo) / 2;
        let v = xs[mid];
        if v == target { return mid; }
        if v < target { lo = mid + 1; }
        else { hi = mid; }
    }
    return -1;
}

fn main() {
    let a: i64[5] = [1, 3, 5, 7, 9];
    print(fact(6), " ", sum_slice(a), " ", total_bsearch(a, 7));
}
"""
        v3_k = tdp / "v3_total.k"
        v3_k.write_text(v3_src, encoding="utf-8")
        want_v3 = "720 25 3"

        r_v3_jit = run_text([str(exe), "run", str(v3_k)])
        assert r_v3_jit.returncode == 0 and r_v3_jit.stdout.strip() == want_v3, f"V3 JIT failed: {r_v3_jit.stdout} {r_v3_jit.stderr}"

        for label, extra in [("C -O0", ["-O0"]), ("C -O2", ["-O2"]), ("C -O2 --no-restrict", ["-O2", "--no-restrict"])]:
            out_bin = tdp / f"v3_{label.replace(' ', '_').replace('-', '')}"
            rb = run_text([str(exe), "build", *extra, str(v3_k), "-o", str(out_bin)])
            assert rb.returncode == 0, f"V3 {label} build failed:\n{rb.stderr}"
            rr = run_text([str(out_bin)])
            assert rr.returncode == 0 and rr.stdout.strip() == want_v3, f"V3 {label} run mismatch: {rr.stdout!r}"

        if ((platform.system() == "Darwin" and platform.machine().lower() in ("arm64", "aarch64")) or
            (platform.system() in ("Linux", "Windows") and platform.machine().lower() in ("x86_64", "amd64"))):
            out_nat = tdp / ("v3_native.exe" if sys.platform == "win32" else "v3_native")
            rb = run_text([str(exe), "build", "--backend=native", str(v3_k), "-o", str(out_nat)])
            assert rb.returncode == 0, f"V3 native build failed:\n{rb.stderr}"
            rr = run_text([str(out_nat)])
            assert rr.returncode == 0 and rr.stdout.strip() == want_v3, f"V3 native run mismatch: {rr.stdout!r}"

        # Verify K_ATTR_CONST (for fact) and K_ATTR_PURE (for sum_slice) emitted in C -O0!
        v3_c = tdp / "v3_total.c"
        rc_v3c = run_text([str(exe), "-O0", "-o", str(v3_c), str(v3_k)])
        assert rc_v3c.returncode == 0, f"V3 emit C failed: {rc_v3c.stderr}"
        v3_ctxt = v3_c.read_text(encoding="utf-8")
        assert "K_ATTR_CONST " in v3_ctxt, "Expected K_ATTR_CONST for pure total scalar fn fact!"
        assert "K_ATTR_PURE " in v3_ctxt, "Expected K_ATTR_PURE for pure total const-slice fn sum_slice!"

        # Verify k claims --json reports total=true and proven decreases checks
        r_v3_cl = run_text([str(exe), "claims", "--json", str(v3_k)])
        assert r_v3_cl.returncode == 0, f"V3 claims failed: {r_v3_cl.stderr}"
        v3_doc = json.loads(r_v3_cl.stdout)
        v3_fns = {f["name"]: f for f in v3_doc["functions"]}
        assert v3_fns["fact"]["total"] is True and v3_fns["sum_slice"]["total"] is True and v3_fns["total_bsearch"]["total"] is True
        v3_kinds = {chk["kind"] for fn_d in v3_doc["functions"] for chk in fn_d["proven_checks"]}
        assert "decreases" in v3_kinds, f"Expected proven decreases in claims, got {v3_kinds}"

        # V3 negative soundness tests (6 cases)
        v3_neg_cases = [
            ("v3_bad_loop", "total fn f() { loop { break; } }\nfn main() { f(); }\n", "unbounded loop"),
            ("v3_bad_while_nodec", "total fn f(n: i64) -> i64 requires n >= 0 { var x: i64 = n; while x > 0 decreases x { x = x; } return x; }\nfn main() { print(f(3)); }\n", "not proved non-negative and strictly decreasing"),
            ("v3_bad_rec_no_dec", "total recursive fn f(n: i64) -> i64 { if n <= 0 { return 0; } return f(n - 1); }\nfn main() { print(f(3)); }\n", "requires a decreases"),
            ("v3_bad_rec_same", "total recursive fn f(n: i64) -> i64 requires n >= 0 decreases n { if n <= 0 { return 0; } return f(n); }\nfn main() { print(f(3)); }\n", "does not prove 0 <= next < cur"),
            ("v3_bad_mutual", "total recursive fn a(n: i64) -> i64 { if n <= 0 { return 0; } return b(n - 1); }\ntotal recursive fn b(n: i64) -> i64 { if n <= 0 { return 0; } return a(n - 1); }\nfn main() { print(a(3)); }\n", "mutual recursion cycle"),
            ("v3_bad_extern", "extern fn abs(x: i32) -> i32;\ntotal fn f(x: i32) -> i32 { return abs(x); }\nfn main() { print(f(1)); }\n", "cannot call extern fn"),
        ]
        for cname, csrc, expect_sub in v3_neg_cases:
            cf = tdp / f"{cname}.k"
            cf.write_text(csrc, encoding="utf-8")
            rc = run_text([str(exe), "check", str(cf)])
            assert rc.returncode != 0 and expect_sub in rc.stderr, (
                f"{cname} should fail with {expect_sub!r}: rc={rc.returncode} stderr={rc.stderr}"
            )

        r_v3_fmt = subprocess.run([str(exe), "format", "-"], input=v3_src, text=True, encoding="utf-8", errors="replace", capture_output=True)
        assert r_v3_fmt.returncode == 0 and "decreases hi - lo" in r_v3_fmt.stdout and "decreases n" in r_v3_fmt.stdout, (
            f"k format failed on V3 total/decreases: rc={r_v3_fmt.returncode} err={r_v3_fmt.stderr}"
        )
        print("  [E2E PASS] V3 total/decreases + K_ATTR_CONST/K_ATTR_PURE + 6 negative tests verified across all backends")

        # 9. V5 `k verify` (Optional Platinum SMT-LIB2 / Z3 layer + counterexamples + tiered certificates)
        v5_ok_src = """
fn sq_nonneg(x: i64) -> i64
    requires bound: -1000000 <= x && x <= 1000000
    ensures non_neg: result >= 0
{
    return x * x;
}

fn diff_sq(a: i64, b: i64) -> i64
    requires bound: -1000000 <= a && a <= 1000000 && -1000000 <= b && b <= 1000000
    ensures identity: result == a * a - b * b
{
    return (a + b) * (a - b);
}

fn abs_safe(x: i64) -> i64
    requires no_min: x > -9223372036854775807
    ensures non_neg: result >= 0
{
    if x < 0 { return -x; }
    return x;
}

fn main() {
    print(sq_nonneg(5), " ", diff_sq(7, 3), " ", abs_safe(-9));
}
"""
        v5_ok_k = tdp / "v5_ok.k"
        v5_ok_k.write_text(v5_ok_src, encoding="utf-8")
        # Default `k verify` uses the zero-dependency pure-K built-in prover (`builtin`)!
        r_v5_ok = run_text([str(exe), "verify", "--json", str(v5_ok_k)])
        assert r_v5_ok.returncode == 0, f"V5 k verify --json failed: rc={r_v5_ok.returncode} out={r_v5_ok.stdout} err={r_v5_ok.stderr}"
        v5_doc = json.loads(r_v5_ok.stdout)
        assert v5_doc["ok"] is True and v5_doc["solver"] == "builtin" and v5_doc["summary"]["smt_verified"] == 3 and v5_doc["summary"]["counterexamples"] == 0, (
            f"Unexpected V5 verify summary: {v5_doc}"
        )
        v5_tiers = {ob["tier"] for fn_d in v5_doc["functions"] for ob in fn_d["obligations"]}
        assert "SMT-Verified" in v5_tiers and "Compiler-Proved" in v5_tiers, f"Missing tiers: {v5_tiers}"

        # V5 negative test 1: modular logic counterexample (`x * x > 0` fails at `x = 0` even though main calls with 5!)
        v5_bad_pos = tdp / "v5_bad_pos.k"
        v5_bad_pos.write_text(
            "fn sq_pos(x: i64) -> i64 requires -1000 <= x && x <= 1000 ensures pos: result > 0 { return x * x; }\n"
            "fn main() { print(sq_pos(5)); }\n",
            encoding="utf-8",
        )
        r_v5_pos = run_text([str(exe), "verify", str(v5_bad_pos)])
        assert r_v5_pos.returncode != 0 and "[Counterexample (builtin)]" in r_v5_pos.stdout and "x = 0" in r_v5_pos.stdout, (
            f"Expected V5 counterexample x = 0: rc={r_v5_pos.returncode} out={r_v5_pos.stdout} err={r_v5_pos.stderr}"
        )

        # V5 negative test 2: missing overflow precondition caught by native prover overflow check!
        v5_bad_ovf = tdp / "v5_bad_ovf.k"
        v5_bad_ovf.write_text(
            "fn sq_ovf(x: i64) -> i64 ensures non_neg: result >= 0 { return x * x; }\n"
            "fn main() { print(sq_ovf(5)); }\n",
            encoding="utf-8",
        )
        r_v5_ovf = run_text([str(exe), "verify", "--json", str(v5_bad_ovf)])
        v5_ovf_doc = json.loads(r_v5_ovf.stdout)
        assert r_v5_ovf.returncode != 0 and v5_ovf_doc["ok"] is False and v5_ovf_doc["summary"]["counterexamples"] == 1, (
            f"Expected V5 overflow counterexample: rc={r_v5_ovf.returncode} out={r_v5_ovf.stdout}"
        )
        # Optional external `--solver z3` backend smoke check if z3 is installed on this host
        has_z3 = bool(
            shutil.which("z3")
            or Path("/opt/homebrew/bin/z3").exists()
            or Path("/usr/local/bin/z3").exists()
            or Path("/usr/bin/z3").exists()
        )
        if has_z3:
            r_z3 = run_text([str(exe), "verify", "--solver", "z3", "--json", str(v5_ok_k)])
            j_z3 = json.loads(r_z3.stdout)
            assert r_z3.returncode == 0 and j_z3["ok"] is True and j_z3["solver"] == "z3" and j_z3["summary"]["smt_verified"] == 3, j_z3
        print("  [E2E PASS] V5 k verify (zero-dependency pure-K builtin prover + optional z3 + overflow check + counterexamples) verified")

        # 10. V6 Self-Closing Native Formal Verification (Rattle specs + dmoka fail-closed loops)
        env_v6 = dict(os.environ)
        env_v6["K_HOME"] = str(tdp / "v6_khome")

        # 10a. Vacuous `requires` MUST fail closed as `Vacuous` (never `SMT-Verified`)
        v6_vac = tdp / "v6_vac.k"
        v6_vac.write_text(
            "fn impossible(x: i64) -> i64\n"
            "    requires x > 10 && x < 5\n"
            "    ensures absurd: result == 999\n"
            "{ return x; }\n"
            "fn main() { let _ = impossible(0); }\n",
            encoding="utf-8",
        )
        r_vac = subprocess.run([str(exe), "verify", "--json", str(v6_vac)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_vac = json.loads(r_vac.stdout)
        assert r_vac.returncode == 1 and j_vac["ok"] is False and j_vac["summary"]["vacuous"] == 1, f"Vacuous gate failed: {j_vac}"

        # 10b. Tautological `ensures` MUST fail closed via planted mutant as `Weak-Spec`
        v6_weak = tdp / "v6_weak.k"
        v6_weak.write_text(
            "fn taut(x: i64) -> i64\n"
            "    requires -100 <= x && x <= 100\n"
            "    ensures trivial: result == result\n"
            "{ return x; }\n"
            "fn main() { let _ = taut(1); }\n",
            encoding="utf-8",
        )
        r_weak = subprocess.run([str(exe), "verify", "--json", str(v6_weak)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_weak = json.loads(r_weak.stdout)
        assert r_weak.returncode == 1 and j_weak["ok"] is False and j_weak["summary"]["weak_spec"] == 1, f"Weak-Spec gate failed: {j_weak}"

        # 10c. `spec fn` Twin proof + `old(x)` + SHA-256 proof cache + `--no-cache` + runtime erasure
        v6_twin = tdp / "v6_twin.k"
        v6_twin.write_text(
            "spec fn math_diff_sq(a: i64, b: i64) -> i64 { return a * a - b * b; }\n"
            "abortfree fn fast_diff_sq(a: i64, b: i64) -> i64\n"
            "    requires -1000 <= a && a <= 1000\n"
            "    requires -1000 <= b && b <= 1000\n"
            "    ensures twin: result == math_diff_sq(a, b)\n"
            "{ return (a - b) * (a + b); }\n"
            "fn bump(var x: i64) -> i64\n"
            "    requires 0 <= x && x <= 1000\n"
            "    ensures grew: result == old(x) + 1\n"
            "{ x += 1; return x; }\n"
            "fn main() { print(fast_diff_sq(5, 3), \" \", bump(4)); }\n",
            encoding="utf-8",
        )
        r_t1 = subprocess.run([str(exe), "verify", "--json", str(v6_twin)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_t1 = json.loads(r_t1.stdout)
        assert r_t1.returncode == 0 and j_t1["ok"] is True and j_t1["summary"]["smt_verified"] == 2 and j_t1["summary"]["cached_hits"] == 0, j_t1
        r_t2 = subprocess.run([str(exe), "verify", "--json", str(v6_twin)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_t2.returncode == 0 and json.loads(r_t2.stdout)["summary"]["cached_hits"] == 2, r_t2.stdout
        r_t3 = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v6_twin)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_t3.returncode == 0 and json.loads(r_t3.stdout)["summary"]["cached_hits"] == 0, r_t3.stdout
        r_trun = subprocess.run([str(exe), "run", str(v6_twin)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_trun.returncode == 0 and r_trun.stdout.strip() == "16 5", f"spec fn runtime run failed: {r_trun}"

        # Runtime call to `spec fn` MUST be rejected at compile time
        v6_bad_spec = tdp / "v6_bad_spec.k"
        v6_bad_spec.write_text("spec fn oracle(x: i64) -> i64 { return x + 1; }\nfn main() { let _ = oracle(1); }\n", encoding="utf-8")
        r_bs = subprocess.run([str(exe), "check", str(v6_bad_spec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_bs.returncode != 0 and "spec fn" in r_bs.stderr, f"Expected spec fn isolation error: {r_bs}"

        # 10d. Contract Freeze & Escape-Hatch Guard (`--freeze` / `--check-freeze`)
        v6_lock = tdp / "v6_twin.proof.lock"
        r_frz = subprocess.run([str(exe), "verify", "--freeze", str(v6_lock), "--json", str(v6_twin)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_frz.returncode == 0 and v6_lock.exists(), f"Freeze failed: {r_frz.stdout} {r_frz.stderr}"
        r_chk_ok = subprocess.run([str(exe), "verify", "--check-freeze", str(v6_lock), "--json", str(v6_twin)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_chk_ok.returncode == 0 and json.loads(r_chk_ok.stdout)["summary"]["freeze_ok"] is True, r_chk_ok.stdout
        v6_twin_weak = tdp / "v6_twin_weak.k"
        v6_twin_weak.write_text(v6_twin.read_text(encoding="utf-8").replace("abortfree fn fast_diff_sq", "fn fast_diff_sq"), encoding="utf-8")
        r_chk_eh = subprocess.run([str(exe), "verify", "--check-freeze", str(v6_lock), "--json", str(v6_twin_weak)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_eh = json.loads(r_chk_eh.stdout)
        assert r_chk_eh.returncode == 1 and j_eh["ok"] is False and "ESCAPE_HATCH" in j_eh["escape_hatches"], j_eh

        # 10e. Counterexample -> Executable K Repro & Runtime Replay (`--emit-repro` + `--replay`)
        repro_dir = tdp / "v6_repros"
        r_rep = subprocess.run([str(exe), "verify", "--emit-repro", str(repro_dir), "--replay", "--json", str(v5_bad_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_rep = json.loads(r_rep.stdout)
        rep_obs = [ob for ob in j_rep["functions"][0]["obligations"] if ob["tier"] == "Counterexample"]
        assert r_rep.returncode == 1 and len(rep_obs) == 1 and rep_obs[0].get("replay_confirmed") is True and Path(rep_obs[0]["repro"]).exists(), j_rep

        # 10f. `forall` & `exists` over Slice Array Theory
        v6_quant = tdp / "v6_quant.k"
        v6_quant.write_text(
            "fn first_nonneg(xs: const i64[:]) -> i64\n"
            "    requires xs.len > 0\n"
            "    requires forall(i in 0..xs.len) xs[i] >= 0\n"
            "    ensures non_neg: result >= 0\n"
            "    ensures has_elem: exists(i in 0..xs.len) xs[i] == result\n"
            "{ return xs[0]; }\n"
            "fn main() { let a: i64[3] = [1, 2, 3]; print(first_nonneg(a[..])); }\n",
            encoding="utf-8",
        )
        r_q = subprocess.run([str(exe), "verify", "--json", str(v6_quant)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_q = json.loads(r_q.stdout)
        assert r_q.returncode == 0 and j_q["ok"] is True and j_q["summary"]["smt_verified"] == 2, j_q

        # 10g. `requires distinct(a, b)` disjoint pass + alias rejection
        v6_dist_ok = tdp / "v6_dist_ok.k"
        v6_dist_ok.write_text(
            "fn add_first(a: const i64[:], b: const i64[:]) -> i64\n"
            "    requires distinct(a, b)\n"
            "    requires a.len > 0 && b.len > 0\n"
            "{ return a[0] + b[0]; }\n"
            "fn main() { let x: i64[2] = [1, 2]; let y: i64[2] = [3, 4]; print(add_first(x[..], y[..])); }\n",
            encoding="utf-8",
        )
        r_dok = subprocess.run([str(exe), "run", str(v6_dist_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_dok.returncode == 0 and r_dok.stdout.strip() == "4", r_dok
        v6_dist_bad = tdp / "v6_dist_bad.k"
        v6_dist_bad.write_text(
            "fn add_first(a: const i64[:], b: const i64[:]) -> i64\n"
            "    requires distinct(a, b)\n"
            "    requires a.len > 0 && b.len > 0\n"
            "{ return a[0] + b[0]; }\n"
            "fn main() { let x: i64[2] = [1, 2]; print(add_first(x[..], x[..])); }\n",
            encoding="utf-8",
        )
        r_dbad = subprocess.run([str(exe), "check", str(v6_dist_bad)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_dbad.returncode != 0 and "aliases" in r_dbad.stderr, f"Expected alias error for distinct(a, b): {r_dbad}"
        print("  [E2E PASS] V6 self-closing proofs (Vacuous/Weak-Spec/spec fn/old/cache/freeze/replay/forall+exists/distinct) verified")

        # 11. V7 Inductive Loop Verification (`while`/`for` + `invariant` + `decreases` + `forall`, builtin & z3)
        v7_pos = tdp / "v7_loop_pos.k"
        v7_pos.write_text(
            "fn mul_by_add(a: i64, n: i64) -> i64\n"
            "    requires 0 <= a && a <= 1000 && 0 <= n && n <= 1000\n"
            "    ensures mul_ok: result == a * n\n"
            "{\n"
            "    var i: i64 = 0;\n"
            "    var acc: i64 = 0;\n"
            "    while i < n\n"
            "        invariant 0 <= i && i <= n\n"
            "        invariant acc == a * i\n"
            "        decreases n - i\n"
            "    {\n"
            "        acc += a;\n"
            "        i += 1;\n"
            "    }\n"
            "    return acc;\n"
            "}\n"
            "fn sum_2x(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 10000\n"
            "    ensures gauss: result == n * (n + 1)\n"
            "{\n"
            "    var i: i64 = 0;\n"
            "    var acc: i64 = 0;\n"
            "    while i < n\n"
            "        invariant 0 <= i && i <= n\n"
            "        invariant acc == i * (i + 1)\n"
            "        decreases n - i\n"
            "    {\n"
            "        i++;\n"
            "        acc += 2 * i;\n"
            "    }\n"
            "    return acc;\n"
            "}\n"
            "fn find_max_nonneg(xs: const i64[:]) -> i64\n"
            "    requires xs.len > 0 && xs.len <= 1000\n"
            "    requires forall(k in 0..xs.len) (0 <= xs[k] && xs[k] <= 1000000)\n"
            "    ensures nonneg: result >= 0\n"
            "    ensures upper: forall(k in 0..xs.len) (result >= xs[k])\n"
            "{\n"
            "    var best: i64 = xs[0];\n"
            "    for i in 1..xs.len\n"
            "        invariant 0 <= best && best <= 1000000\n"
            "        invariant forall(k in 0..i) (best >= xs[k])\n"
            "    {\n"
            "        if xs[i] > best { best = xs[i]; }\n"
            "    }\n"
            "    return best;\n"
            "}\n"
            "fn main() {\n"
            "    let a: i64[4] = [3, 9, 2, 7];\n"
            "    print(mul_by_add(7, 6), sum_2x(10), find_max_nonneg(a[..]));\n"
            "}\n",
            encoding="utf-8",
        )
        # Positive: zero-dependency pure-K built-in prover
        r_v7_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v7_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v7_bi = json.loads(r_v7_bi.stdout)
        assert r_v7_bi.returncode == 0 and j_v7_bi["ok"] is True and j_v7_bi["summary"]["smt_verified"] == 4 and j_v7_bi["solver"] == "builtin", j_v7_bi
        # Dump roundtrip check preserves `invariant` syntax
        r_v7_dump = subprocess.run([str(exe), "--dump", str(v7_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_v7_dump.returncode == 0 and "invariant " in r_v7_dump.stdout, r_v7_dump
        # Optional Z3 solver parity check (when z3 is installed)
        if shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists():
            r_v7_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v7_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
            j_v7_z3 = json.loads(r_v7_z3.stdout)
            assert r_v7_z3.returncode == 0 and j_v7_z3["ok"] is True and j_v7_z3["summary"]["smt_verified"] == 4, j_v7_z3

        # Negative: broken base case, broken inductive step, broken termination, missing invariant, weak spec
        v7_neg = tdp / "v7_loop_neg.k"
        v7_neg.write_text(
            "fn bad_base(a: i64, n: i64) -> i64\n"
            "    requires 0 <= a && a <= 100 && n <= 100\n"
            "    ensures mul_ok: result == a * n\n"
            "{\n"
            "    var i: i64 = 0; var acc: i64 = 0;\n"
            "    while i < n invariant 0 <= i && i <= n invariant acc == a * i decreases n - i {\n"
            "        acc += a; i += 1;\n"
            "    }\n"
            "    return acc;\n"
            "}\n"
            "fn bad_step(a: i64, n: i64) -> i64\n"
            "    requires 0 <= a && a <= 100 && 0 <= n && n <= 100\n"
            "    ensures mul_ok: result == a * n\n"
            "{\n"
            "    var i: i64 = 0; var acc: i64 = 0;\n"
            "    while i < n invariant 0 <= i && i <= n invariant acc == a * i decreases n - i {\n"
            "        acc += a + 1; i += 1;\n"
            "    }\n"
            "    return acc;\n"
            "}\n"
            "fn bad_term(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 100\n"
            "    ensures ok: result == n\n"
            "{\n"
            "    var i: i64 = 0;\n"
            "    while i < n invariant 0 <= i && i <= n decreases i { i += 1; }\n"
            "    return i;\n"
            "}\n"
            "fn weak_loop_spec(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 100\n"
            "    ensures taut: result == result\n"
            "{\n"
            "    var i: i64 = 0;\n"
            "    while i < n invariant 0 <= i && i <= n decreases n - i { i += 1; }\n"
            "    return i;\n"
            "}\n"
            "fn main() { print(bad_base(2, 3), bad_step(2, 3), bad_term(3), weak_loop_spec(3)); }\n",
            encoding="utf-8",
        )
        r_v7_neg = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v7_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v7_neg = json.loads(r_v7_neg.stdout)
        assert r_v7_neg.returncode == 1 and j_v7_neg["ok"] is False, j_v7_neg
        assert j_v7_neg["summary"]["counterexamples"] == 3 and j_v7_neg["summary"]["weak_spec"] == 1, j_v7_neg
        print("  [E2E PASS] V7 inductive loop verification (while/for + invariant + decreases + forall, builtin & z3 + negative fail-closed) verified")

        # 12. V8 Complete Self-Closing Native Formal Verification (modular calls, nested loops,
        #     mutable slice select/store + old(xs[k]) + void ensures, bitwise/shift/div/mod,
        #     assert obligations, seamless k run native fallback, may_abort freeze, --emit-bmc)
        v8_pos = tdp / "v8_complete_pos.k"
        v8_pos.write_text(
            "fn double_pos(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 1000\n"
            "    ensures dbl: result == 2 * x\n"
            "{ return x + x; }\n"
            "fn quad_via_call(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 500\n"
            "    ensures quad: result == 4 * x\n"
            "{\n"
            "    let d = double_pos(x);\n"
            "    assert(d >= 0 && d <= 1000);\n"
            "    return double_pos(d);\n"
            "}\n"
            "fn bit_roundtrip(x: i64) -> i64\n"
            "    requires -10000 <= x && x <= 10000\n"
            "    ensures exact: result == x\n"
            "{\n"
            "    let hi = x >> 2;\n"
            "    let lo = x & 3;\n"
            "    return (hi << 2) + lo;\n"
            "}\n"
            "fn divmod_ok(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 10000\n"
            "    ensures recon: result == x\n"
            "{\n"
            "    let q = x / 4;\n"
            "    let r = x % 4;\n"
            "    assert(0 <= r && r < 4);\n"
            "    return q * 4 + r;\n"
            "}\n"
            "fn nested_rect_area(r: i64, c: i64) -> i64\n"
            "    requires 0 <= r && r <= 100 && 0 <= c && c <= 100\n"
            "    ensures area: result == r * c\n"
            "{\n"
            "    var acc: i64 = 0;\n"
            "    for i in 0..r\n"
            "        invariant 0 <= i && i <= r\n"
            "        invariant acc == i * c\n"
            "    {\n"
            "        var row: i64 = 0;\n"
            "        for j in 0..c\n"
            "            invariant 0 <= j && j <= c\n"
            "            invariant row == j\n"
            "        {\n"
            "            row += 1;\n"
            "        }\n"
            "        acc += row;\n"
            "    }\n"
            "    return acc;\n"
            "}\n"
            "fn fill_slice(xs: i64[:], v: i64)\n"
            "    requires xs.len > 0 && xs.len <= 1000\n"
            "    requires -1000 <= v && v <= 1000\n"
            "    ensures filled: forall(k in 0..xs.len) xs[k] == v\n"
            "{\n"
            "    for i in 0..xs.len\n"
            "        invariant forall(k in 0..i) xs[k] == v\n"
            "    {\n"
            "        xs[i] = v;\n"
            "    }\n"
            "}\n"
            "fn inc_first(xs: i64[:])\n"
            "    requires xs.len > 0 && xs.len <= 1000\n"
            "    requires -1000 <= xs[0] && xs[0] <= 1000\n"
            "    ensures bumped: xs[0] == old(xs[0]) + 1\n"
            "{\n"
            "    xs[0] += 1;\n"
            "}\n"
            "fn main() {\n"
            "    var a: i64[3] = [1, 2, 3];\n"
            "    fill_slice(a[..], 7);\n"
            "    inc_first(a[..]);\n"
            "    print(quad_via_call(5), \" \", bit_roundtrip(-13), \" \", divmod_ok(37), \" \", nested_rect_area(3, 4), \" \", a[0], \" \", a[2]);\n"
            "}\n",
            encoding="utf-8",
        )
        # Positive: pure-K zero-dependency builtin prover + seamless `k run` native fallback!
        r_v8_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v8_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v8_bi = json.loads(r_v8_bi.stdout)
        assert r_v8_bi.returncode == 0 and j_v8_bi["ok"] is True and j_v8_bi["summary"]["smt_verified"] == 7 and j_v8_bi["solver"] == "builtin", j_v8_bi
        r_v8_run = subprocess.run([str(exe), "run", str(v8_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_v8_run.returncode == 0 and r_v8_run.stdout.strip() == "20 -13 37 12 8 7", f"V8 k run failed: {r_v8_run}"
        if shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists():
            r_v8_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v8_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
            j_v8_z3 = json.loads(r_v8_z3.stdout)
            assert r_v8_z3.returncode == 0 and j_v8_z3["ok"] is True and j_v8_z3["summary"]["smt_verified"] == 7, j_v8_z3

        # Negative: bad modular call requires, bad assert, bad slice fill, bad shift bounds, weak void spec
        v8_neg = tdp / "v8_complete_neg.k"
        v8_neg.write_text(
            "fn needs_pos(x: i64) -> i64 requires x > 0 && x <= 1000 ensures gt0: result > 0 { return x; }\n"
            "fn bad_caller(x: i64) -> i64 requires -10 <= x && x <= 100 ensures ok: result > 0 { return needs_pos(x); }\n"
            "fn bad_assert(x: i64) -> i64 requires -10 <= x && x <= 10 ensures ok: result == x { assert(x >= 0); return x; }\n"
            "fn bad_fill(xs: i64[:], v: i64)\n"
            "    requires xs.len > 0 && xs.len <= 100 && -100 <= v && v <= 100\n"
            "    ensures filled: forall(k in 0..xs.len) xs[k] == v\n"
            "{ for i in 0..xs.len invariant forall(k in 0..i) xs[k] == v { xs[i] = v + 1; } }\n"
            "fn bad_shift(x: i64, s: i64) -> i64 requires 0 <= x && x <= 10 && 0 <= s && s <= 64 ensures ok: result >= 0 { return x >> s; }\n"
            "fn weak_void(xs: i64[:], v: i64) requires xs.len > 0 && xs.len <= 100 ensures taut: forall(k in 0..xs.len) xs[k] == xs[k] { xs[0] = v; }\n"
            "fn main() { var a: i64[2] = [1, 2]; bad_fill(a[..], 3); weak_void(a[..], 3); print(bad_caller(1), bad_assert(1), bad_shift(1, 1)); }\n",
            encoding="utf-8",
        )
        r_v8_neg = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v8_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v8_neg = json.loads(r_v8_neg.stdout)
        assert r_v8_neg.returncode == 1 and j_v8_neg["ok"] is False, j_v8_neg
        assert j_v8_neg["summary"]["counterexamples"] == 4 and j_v8_neg["summary"]["weak_spec"] == 1, j_v8_neg

        # Freeze lock catches adding `may_abort` + `--emit-bmc` generates valid CBMC C11 harness
        v8_bmc = tdp / "v8_bmc.c"
        v8_lock = tdp / "v8_pos.proof.lock"
        r_v8_bmc = subprocess.run([str(exe), "verify", "--no-cache", "--freeze", str(v8_lock), "--emit-bmc", str(v8_bmc), "--unwind", "8", "--json", str(v8_pos)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v8_bmc = json.loads(r_v8_bmc.stdout)
        assert r_v8_bmc.returncode == 0 and v8_bmc.exists() and "__CPROVER_assume" in v8_bmc.read_text(encoding="utf-8"), j_v8_bmc
        assert j_v8_bmc["summary"]["bmc_harnesses"] >= 5 and j_v8_bmc["summary"]["bmc_unwind"] == 8, j_v8_bmc
        v8_ma_weak = tdp / "v8_ma_weak.k"
        v8_ma_weak.write_text(v8_pos.read_text(encoding="utf-8").replace("fn double_pos", "may_abort fn double_pos"), encoding="utf-8")
        r_v8_eh = subprocess.run([str(exe), "verify", "--no-cache", "--check-freeze", str(v8_lock), "--json", str(v8_ma_weak)],
                                 capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v8_eh = json.loads(r_v8_eh.stdout)
        assert r_v8_eh.returncode == 1 and "ESCAPE_HATCH" in j_v8_eh["escape_hatches"], j_v8_eh
        print("  [E2E PASS] V8 complete native formal verification (modular calls/nested loops/mutable slices/bitwise+divmod/assert/k run fallback/may_abort freeze/--emit-bmc) verified")

        # 13. V9 100% Formal Verification Self-Closure:
        #     - Loop early `return` (real `binary_search`!), `break`, `continue`
        #     - `struct` params/fields/literals/returns + automatic `struct invariant` injection
        #     - `match` expressions (literal + range + wildcard arms)
        #     - Runtime-erased `ghost let`/`ghost var`/`ghost { ... }` (verified + compile-time isolation)
        #     - Proven race-free `par for` (disjoint/injective accepted; aliasing/zero-stride/outer-write rejected)
        #     - Real C11 `--emit-bmc` harness (no `|| 1` stub, passes `clang -std=c11 -Wall -Wextra -Werror -fsyntax-only`)
        v9_pos = tdp / "v9_complete_pos.k"
        v9_pos.write_text(
            "struct Window {\n"
            "    lo: i64 = 0,\n"
            "    hi: i64 = 0,\n"
            "    invariant ord: 0 <= lo && lo <= hi && hi <= 10000,\n"
            "}\n"
            "fn window_len(w: Window) -> i64\n"
            "    ensures nonneg: result >= 0 && result <= 10000\n"
            "{ return w.hi - w.lo; }\n"
            "fn shift_window(w: Window, d: i64) -> Window\n"
            "    requires 0 <= d && w.hi + d <= 10000\n"
            "    ensures kept_len: result.hi - result.lo == w.hi - w.lo\n"
            "{\n"
            "    return Window { lo: w.lo + d, hi: w.hi + d };\n"
            "}\n"
            "fn classify(x: i64) -> i64\n"
            "    requires -100 <= x && x <= 100\n"
            "    ensures bounded: 0 <= result && result <= 3\n"
            "{\n"
            "    return match x {\n"
            "        0 => 0,\n"
            "        1..5 => 1,\n"
            "        10 => 2,\n"
            "        _ => 3,\n"
            "    };\n"
            "}\n"
            "fn binary_search(xs: const i64[:], key: i64) -> i64\n"
            "    requires bounded: xs.len <= 1000000\n"
            "    ensures found_ok: result < 0 || (0 <= result && result < xs.len && xs[result] == key)\n"
            "{\n"
            "    var lo: i64 = 0;\n"
            "    var hi: i64 = xs.len;\n"
            "    while lo < hi\n"
            "        invariant bounds: 0 <= lo && lo <= hi && hi <= xs.len\n"
            "        decreases hi - lo\n"
            "    {\n"
            "        let mid = lo + (hi - lo) / 2;\n"
            "        if xs[mid] == key {\n"
            "            return mid;\n"
            "        }\n"
            "        if xs[mid] < key {\n"
            "            lo = mid + 1;\n"
            "        } else {\n"
            "            hi = mid;\n"
            "        }\n"
            "    }\n"
            "    return -1;\n"
            "}\n"
            "fn find_or_break(n: i64, stop: i64) -> i64\n"
            "    requires 0 <= n && n <= 1000 && 0 <= stop && stop <= 1000\n"
            "    ensures in_rng: 0 <= result && result <= n\n"
            "{\n"
            "    var i: i64 = 0;\n"
            "    while i < n\n"
            "        invariant 0 <= i && i <= n\n"
            "        decreases n - i\n"
            "    {\n"
            "        if i == stop { break; }\n"
            "        i += 1;\n"
            "    }\n"
            "    return i;\n"
            "}\n"
            "fn count_non_skip(n: i64, skip: i64) -> i64\n"
            "    requires 0 <= n && n <= 1000\n"
            "    ensures bounded: 0 <= result && result <= n\n"
            "{\n"
            "    var acc: i64 = 0;\n"
            "    ghost var steps: i64 = 0;\n"
            "    for i in 0..n\n"
            "        invariant 0 <= i && i <= n && 0 <= acc && acc <= i && steps == i\n"
            "    {\n"
            "        ghost { steps += 1; }\n"
            "        if i == skip { continue; }\n"
            "        acc += 1;\n"
            "    }\n"
            "    return acc;\n"
            "}\n"
            "fn par_add1(dst: i64[:], src: const i64[:])\n"
            "    requires dst.len == src.len\n"
            "{\n"
            "    par for i in 0..dst.len {\n"
            "        dst[i] = src[i] + 1;\n"
            "    }\n"
            "}\n"
            "fn main() {\n"
            "    let arr: i64[5] = [2, 5, 9, 14, 21];\n"
            "    let idx = binary_search(arr[..], 14);\n"
            "    let w = shift_window(Window { lo: 2, hi: 7 }, 10);\n"
            "    var out: i64[5] = [0; 5];\n"
            "    par_add1(out[..], arr[..]);\n"
            "    print(idx, \" \", window_len(w), \" \", classify(3), \" \", find_or_break(10, 4), \" \", count_non_skip(5, 2), \" \", out[4]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v9_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v9_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v9_bi = json.loads(r_v9_bi.stdout)
        assert r_v9_bi.returncode == 0 and j_v9_bi["ok"] is True and j_v9_bi["summary"]["smt_verified"] == 6 and j_v9_bi["solver"] == "builtin", j_v9_bi
        r_v9_run = subprocess.run([str(exe), "run", str(v9_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_v9_run.returncode == 0 and r_v9_run.stdout.strip() == "3 5 1 4 4 22", f"V9 k run failed: {r_v9_run}"
        r_v9_cl = subprocess.run([str(exe), "claims", "--only", "par_add1", "--json", str(v9_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_v9_cl.returncode == 0 and "par for proven race-free" in r_v9_cl.stdout, r_v9_cl.stdout
        if shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists():
            r_v9_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v9_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
            j_v9_z3 = json.loads(r_v9_z3.stdout)
            assert r_v9_z3.returncode == 0 and j_v9_z3["ok"] is True and j_v9_z3["summary"]["smt_verified"] == 6, j_v9_z3

        # V9.6 Real C11 `--emit-bmc` harness (NO `|| 1` stub!) + compile-check with clang/cc -std=c11!
        v9_bmc = tdp / "v9_bmc.c"
        r_v9_bmc = subprocess.run([str(exe), "verify", "--no-cache", "--emit-bmc", str(v9_bmc), "--unwind", "8", "--json", str(v9_pos)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v9_bmc = json.loads(r_v9_bmc.stdout)
        bmc_txt = v9_bmc.read_text(encoding="utf-8") if v9_bmc.exists() else ""
        assert r_v9_bmc.returncode == 0 and "k_bmc_fn_" in bmc_txt and "|| 1" not in bmc_txt and "__CPROVER_assert(" in bmc_txt, (j_v9_bmc, bmc_txt)
        c_cc = shutil.which("clang") or shutil.which("cc") or shutil.which("gcc")
        if c_cc:
            r_cc_bmc = subprocess.run([c_cc, "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsyntax-only", str(v9_bmc)],
                                      capture_output=True, text=True, encoding="utf-8", errors="replace")
            assert r_cc_bmc.returncode == 0, f"Generated BMC C11 harness failed syntax check:\n{r_cc_bmc.stderr}\n{bmc_txt}"

        # V9 Negative tests: buggy binary_search early return, bad struct invariant literal, ghost runtime leak, racy par for
        v9_neg = tdp / "v9_neg_verify.k"
        v9_neg.write_text(
            "struct Window { lo: i64 = 0, hi: i64 = 0, invariant ord: 0 <= lo && lo <= hi && hi <= 10000, }\n"
            "fn bad_bsearch(xs: const i64[:], key: i64) -> i64\n"
            "    requires xs.len <= 1000\n"
            "    ensures found_ok: result < 0 || (0 <= result && result < xs.len && xs[result] == key)\n"
            "{\n"
            "    var lo: i64 = 0;\n"
            "    var hi: i64 = xs.len;\n"
            "    while lo < hi invariant 0 <= lo && lo <= hi && hi <= xs.len decreases hi - lo {\n"
            "        let mid = lo + (hi - lo) / 2;\n"
            "        if xs[mid] != key { return mid; }\n"
            "        lo = mid + 1;\n"
            "    }\n"
            "    return -1;\n"
            "}\n"
            "fn bad_window(a: i64, b: i64) -> Window\n"
            "    requires 0 <= a && a <= 100 && 0 <= b && b <= 100\n"
            "    ensures ok: result.hi >= result.lo\n"
            "{ return Window { lo: a, hi: b }; }\n"
            "fn main() { let arr: i64[2] = [1, 2]; let _ = bad_bsearch(arr[..], 1); let _ = bad_window(1, 2); }\n",
            encoding="utf-8",
        )
        r_v9_neg = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v9_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v9_neg = json.loads(r_v9_neg.stdout)
        assert r_v9_neg.returncode == 1 and j_v9_neg["ok"] is False and j_v9_neg["summary"]["counterexamples"] == 2, j_v9_neg

        # Ghost compile-time isolation: runtime code cannot read ghost var; ghost code cannot mutate runtime var
        v9_g1 = tdp / "v9_ghost_leak.k"
        v9_g1.write_text("fn main() { ghost let g: i64 = 1; print(g); }\n", encoding="utf-8")
        r_g1 = subprocess.run([str(exe), "check", str(v9_g1)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_g1.returncode != 0 and "ghost variable" in (r_g1.stdout + r_g1.stderr), r_g1.stderr
        v9_g2 = tdp / "v9_ghost_mut.k"
        v9_g2.write_text("fn main() { var x: i64 = 0; ghost { x = 1; } print(x); }\n", encoding="utf-8")
        r_g2 = subprocess.run([str(exe), "check", str(v9_g2)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_g2.returncode != 0 and "ghost code cannot mutate" in (r_g2.stdout + r_g2.stderr), r_g2.stderr

        # Racy `par for` rejections: outer scalar mutation, zero-stride write, aliasing slice read/write
        v9_p1 = tdp / "v9_par_outer.k"
        v9_p1.write_text("fn main() { var s: i64 = 0; par for i in 0..8 { s += i; } print(s); }\n", encoding="utf-8")
        r_p1 = subprocess.run([str(exe), "check", str(v9_p1)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_p1.returncode != 0 and "cannot mutate outer variable" in (r_p1.stdout + r_p1.stderr), r_p1.stderr
        v9_p2 = tdp / "v9_par_stride0.k"
        v9_p2.write_text("fn main() { var a: i64[8] = [0; 8]; par for i in 0..8 { a[0] = i; } print(a[0]); }\n", encoding="utf-8")
        r_p2 = subprocess.run([str(exe), "check", str(v9_p2)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_p2.returncode != 0 and "not provably injective" in (r_p2.stdout + r_p2.stderr), r_p2.stderr
        v9_p3 = tdp / "v9_par_alias.k"
        v9_p3.write_text(
            "fn bad_alias(dst: i64[:], src: const i64[:]) requires dst.len == src.len {\n"
            "    par for i in 0..dst.len { dst[i] = src[i] + 1; }\n"
            "}\n"
            "fn main() { var a: i64[4] = [1, 2, 3, 4]; bad_alias(a[..], a[..]); print(a[0]); }\n",
            encoding="utf-8",
        )
        r_p3 = subprocess.run([str(exe), "check", str(v9_p3)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_p3.returncode != 0 and "may alias" in (r_p3.stdout + r_p3.stderr), r_p3.stderr
        print("  [E2E PASS] V9 100% formal verification closure (binary_search/break/continue, struct+invariant, match, ghost erasure, race-free par for, real C11 --emit-bmc) verified")

        # 14. V10 Ultimate Closure: `par for` C pragma, `nowrap fn` + `default nowrap;`,
        #     sound inductive `recursive fn` + `decreases`, fieldless `enum` state machines,
        #     struct+slice+enum real C11 `--emit-bmc`, and `export fn` C ABI `requires` guard.
        # V10.1 Real C parallel/SIMD pragma emission for proven race-free `par for`
        v10_par_c = tdp / "v10_par.c"
        r_par_c = subprocess.run([str(exe), "-o", str(v10_par_c), "--standalone", str(v9_pos)],
                                 capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        par_c_txt = v10_par_c.read_text(encoding="utf-8") if v10_par_c.exists() else ""
        assert r_par_c.returncode == 0 and "#pragma omp parallel for schedule(static)" in par_c_txt and "#pragma clang loop vectorize(enable)" in par_c_txt, (r_par_c.stderr, par_c_txt[:400])

        # V10.2 `nowrap fn` & `default nowrap;` + freeze lock escape-hatch
        v10_nw_pos = tdp / "v10_nowrap_pos.k"
        v10_nw_pos.write_text(
            "nowrap fn sq_plus1(x: i64) -> i64\n"
            "    requires -1000 <= x && x <= 1000\n"
            "{ return x * x + 1; }\n"
            "fn main() { print(sq_plus1(7)); }\n",
            encoding="utf-8",
        )
        r_nw_chk = subprocess.run([str(exe), "check", str(v10_nw_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_nw_chk.returncode == 0, f"V10 nowrap check failed: {r_nw_chk.stdout}\n{r_nw_chk.stderr}"
        r_nw_run = subprocess.run([str(exe), "run", str(v10_nw_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_nw_run.returncode == 0 and r_nw_run.stdout.strip() == "50", r_nw_run
        r_nw_cl = subprocess.run([str(exe), "claims", "--only", "sq_plus1", "--json", str(v10_nw_pos)],
                                 capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_nw_cl = json.loads(r_nw_cl.stdout)
        assert r_nw_cl.returncode == 0 and j_nw_cl["functions"][0]["nowrap"] is True and "nowrap proven overflow-free" in r_nw_cl.stdout, j_nw_cl
        # Freeze lock catches removing `nowrap` qualifier
        v10_nw_lock = tdp / "v10_nowrap.lock"
        r_nw_frz = subprocess.run([str(exe), "verify", "--no-cache", "--freeze", str(v10_nw_lock), "--json", str(v10_nw_pos)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_nw_frz.returncode == 0 and "nowrap," in v10_nw_lock.read_text(encoding="utf-8"), r_nw_frz.stdout
        v10_nw_drop = tdp / "v10_nowrap_drop.k"
        v10_nw_drop.write_text(
            "fn sq_plus1(x: i64) -> i64\n"
            "    requires -1000 <= x && x <= 1000\n"
            "{ return x * x + 1; }\n"
            "fn main() { print(sq_plus1(7)); }\n",
            encoding="utf-8",
        )
        r_nw_esc = subprocess.run([str(exe), "verify", "--no-cache", "--check-freeze", str(v10_nw_lock), "--json", str(v10_nw_drop)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_nw_esc.returncode == 1 and "ESCAPE_HATCH" in r_nw_esc.stdout, r_nw_esc.stdout
        # Negative `nowrap fn`: unbounded `a + b` must fail closed in `k check`
        v10_nw_neg = tdp / "v10_nowrap_neg.k"
        v10_nw_neg.write_text(
            "nowrap fn bad_add(a: i64, b: i64) -> i64 { return a + b; }\n"
            "fn main() { print(bad_add(1, 2)); }\n",
            encoding="utf-8",
        )
        r_nw_neg = subprocess.run([str(exe), "check", str(v10_nw_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_nw_neg.returncode != 0 and "nowrap" in (r_nw_neg.stdout + r_nw_neg.stderr), (r_nw_neg.stdout, r_nw_neg.stderr)
        # `default nowrap;` file-level directive
        v10_dnw_neg = tdp / "v10_default_nowrap_neg.k"
        v10_dnw_neg.write_text(
            "default nowrap;\n"
            "fn bad_mul(x: i64) -> i64 { return x * x; }\n"
            "fn main() { print(bad_mul(3)); }\n",
            encoding="utf-8",
        )
        r_dnw_neg = subprocess.run([str(exe), "check", str(v10_dnw_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_dnw_neg.returncode != 0 and "nowrap" in (r_dnw_neg.stdout + r_dnw_neg.stderr), (r_dnw_neg.stdout, r_dnw_neg.stderr)

        # V10.3 Sound Inductive `recursive fn` + V10.4 Fieldless `enum` state machine
        v10_pos = tdp / "v10_pos_verify.k"
        v10_pos.write_text(
            "enum Conn { Idle, Open, Closed }\n"
            "recursive fn tri_sum(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 1000\n"
            "    ensures closed: 2 * result == n * (n + 1)\n"
            "    decreases n\n"
            "{\n"
            "    if n == 0 { return 0; }\n"
            "    return n + tri_sum(n - 1);\n"
            "}\n"
            "fn conn_step(s: Conn, close: bool) -> Conn\n"
            "    ensures not_idle: result != Conn.Idle\n"
            "{\n"
            "    return match s {\n"
            "        Idle => if close { Conn.Closed } else { Conn.Open },\n"
            "        Open => if close { Conn.Closed } else { Conn.Open },\n"
            "        Closed => Conn.Closed,\n"
            "    };\n"
            "}\n"
            "fn main() {\n"
            "    let s = conn_step(Conn.Idle, false);\n"
            "    let tag = match s { Idle => 0, Open => 1, Closed => 2 };\n"
            "    print(tri_sum(10), \" \", tag);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v10_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v10_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v10_bi = json.loads(r_v10_bi.stdout)
        assert r_v10_bi.returncode == 0 and j_v10_bi["ok"] is True and j_v10_bi["summary"]["smt_verified"] == 2 and j_v10_bi["solver"] == "builtin", j_v10_bi
        r_v10_run = subprocess.run([str(exe), "run", str(v10_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        assert r_v10_run.returncode == 0 and r_v10_run.stdout.strip() == "55 1", r_v10_run
        if shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists():
            r_v10_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v10_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
            j_v10_z3 = json.loads(r_v10_z3.stdout)
            assert r_v10_z3.returncode == 0 and j_v10_z3["ok"] is True and j_v10_z3["summary"]["smt_verified"] == 2, j_v10_z3

        # V10.3 Negative 1: circular self-recursion WITHOUT `decreases` must FAIL CLOSED on BOTH builtin & z3!
        v10_rec_nodec = tdp / "v10_rec_nodec.k"
        v10_rec_nodec.write_text(
            "recursive fn inf_no_dec(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 100\n"
            "    ensures bogus: result == 42\n"
            "{ return inf_no_dec(x); }\n"
            "fn main() { print(0); }\n",
            encoding="utf-8",
        )
        r_rnd_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v10_rec_nodec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_rnd_bi = json.loads(r_rnd_bi.stdout)
        assert r_rnd_bi.returncode == 1 and j_rnd_bi["ok"] is False and j_rnd_bi["summary"]["smt_verified"] == 0, j_rnd_bi
        if shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists():
            r_rnd_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v10_rec_nodec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
            j_rnd_z3 = json.loads(r_rnd_z3.stdout)
            assert r_rnd_z3.returncode == 1 and j_rnd_z3["ok"] is False and j_rnd_z3["summary"]["smt_verified"] == 0, j_rnd_z3

        # V10.3 Negative 2 + V10.4 Negative: non-decreasing recursion & buggy enum transition -> Counterexample on BOTH!
        v10_neg = tdp / "v10_neg_verify.k"
        v10_neg.write_text(
            "enum Conn { Idle, Open, Closed }\n"
            "recursive fn bad_dec(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 100\n"
            "    ensures ok: result >= 0\n"
            "    decreases x\n"
            "{\n"
            "    if x == 0 { return 0; }\n"
            "    return bad_dec(x);\n"
            "}\n"
            "fn bad_step(s: Conn) -> Conn\n"
            "    ensures not_idle: result != Conn.Idle\n"
            "{\n"
            "    return match s { Idle => Conn.Open, Open => Conn.Idle, Closed => Conn.Closed };\n"
            "}\n"
            "fn main() { print(0); }\n",
            encoding="utf-8",
        )
        r_v10_neg_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v10_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        j_v10_neg_bi = json.loads(r_v10_neg_bi.stdout)
        assert r_v10_neg_bi.returncode == 1 and j_v10_neg_bi["ok"] is False and j_v10_neg_bi["summary"]["counterexamples"] == 2, j_v10_neg_bi
        if shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists():
            r_v10_neg_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v10_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
            j_v10_neg_z3 = json.loads(r_v10_neg_z3.stdout)
            assert r_v10_neg_z3.returncode == 1 and j_v10_neg_z3["ok"] is False and j_v10_neg_z3["summary"]["counterexamples"] == 2, j_v10_neg_z3

        # V10.5 Real C11 `--emit-bmc` now covers structs (`typedef struct`), slices (`K_BMC_UNWIND`), AND enums!
        assert "typedef struct {" in bmc_txt and "K_BMC_UNWIND" in bmc_txt and "/* fn binary_search */" in bmc_txt and "/* fn shift_window */" in bmc_txt, bmc_txt
        v10_bmc = tdp / "v10_bmc.c"
        r_v10_bmc = subprocess.run([str(exe), "verify", "--no-cache", "--emit-bmc", str(v10_bmc), "--unwind", "8", "--json", str(v10_pos)],
                                   capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        v10_bmc_txt = v10_bmc.read_text(encoding="utf-8") if v10_bmc.exists() else ""
        assert r_v10_bmc.returncode == 0 and "/* fn tri_sum */" in v10_bmc_txt and "/* fn conn_step */" in v10_bmc_txt, v10_bmc_txt
        if c_cc:
            r_cc_v10 = subprocess.run([c_cc, "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsyntax-only", str(v10_bmc)],
                                      capture_output=True, text=True, encoding="utf-8", errors="replace")
            assert r_cc_v10.returncode == 0, f"V10 BMC C11 failed syntax check:\n{r_cc_v10.stderr}\n{v10_bmc_txt}"

        # V10.6 `export fn` C ABI boundary MUST preserve runtime `requires` guard even when all internal K callers satisfy it!
        v10_exp = tdp / "v10_export_req.k"
        v10_exp.write_text(
            "export fn safe_div(a: i64, b: i64) -> i64\n"
            "    requires pos_b: b > 0\n"
            "{ return a / b; }\n"
            "fn main() { print(safe_div(10, 2)); }\n",
            encoding="utf-8",
        )
        v10_exp_c = tdp / "v10_export_req.c"
        r_exp_c = subprocess.run([str(exe), "-o", str(v10_exp_c), "--standalone", str(v10_exp)],
                                 capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v6)
        exp_c_txt = v10_exp_c.read_text(encoding="utf-8") if v10_exp_c.exists() else ""
        assert r_exp_c.returncode == 0 and "requires" in exp_c_txt and "safe_div" in exp_c_txt, (r_exp_c.stderr, exp_c_txt[:600])
        print("  [E2E PASS] V10 ultimate closure (par for C pragma, nowrap fn + default nowrap, sound inductive recursion + decreases, enum state machines, struct+slice+enum C11 --emit-bmc, export fn ABI requires guard) verified")

        # 15. V11 100% Native Formal Verification Self-Closure:
        #     (a) S-016 Sound Mutual Recursion (`is_even` <-> `is_odd` with `decreases`, reject cycles without `decreases`)
        #     (b) Mutable Reference Params (`x: i64&`, `w: Window&`) + `old(x)` + Post-State Struct Invariant Check
        #     (c) Payload `enum` (ADT) construction, match payload binders, equality & contracts
        #     (d) Modular Interprocedural Calls with Scalar `struct` & Payload `enum` Returns
        #     (e) Zero-Dependency Built-in Pure-K Bounded Model Checker (`k verify --bmc --unwind 8`) on invariant-free loops
        #     (f) LSP Code Lens badges (`total`, `nowrap`, `contracts`)
        has_z3 = bool(shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists())
        env_v11 = env_v6.copy()
        if Path("/opt/homebrew/bin").exists():
            env_v11["PATH"] = "/opt/homebrew/bin:" + env_v11.get("PATH", "")

        # V11.1 Mutual Recursion Positive
        v11_mut_pos = tdp / "v11_mut_pos.k"
        v11_mut_pos.write_text(
            "recursive fn is_even(n: i64) -> bool\n"
            "    requires 0 <= n && n <= 100\n"
            "    ensures ok: result == (n % 2 == 0)\n"
            "    decreases n\n"
            "{\n"
            "    if n == 0 { return true; }\n"
            "    return is_odd(n - 1);\n"
            "}\n"
            "recursive fn is_odd(n: i64) -> bool\n"
            "    requires 0 <= n && n <= 100\n"
            "    ensures ok: result == (n % 2 == 1)\n"
            "    decreases n\n"
            "{\n"
            "    if n == 0 { return false; }\n"
            "    return is_even(n - 1);\n"
            "}\n"
            "fn main() { print(is_even(10), \" \", is_odd(10)); }\n",
            encoding="utf-8",
        )
        r_mpos_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_mut_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_mpos_bi = json.loads(r_mpos_bi.stdout)
        assert r_mpos_bi.returncode == 0 and j_mpos_bi["ok"] is True and j_mpos_bi["summary"]["smt_verified"] == 2, j_mpos_bi
        r_mpos_run = subprocess.run([str(exe), "run", str(v11_mut_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        assert r_mpos_run.returncode == 0 and r_mpos_run.stdout.strip() == "true false", r_mpos_run
        if has_z3:
            r_mpos_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_mut_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_mpos_z3 = json.loads(r_mpos_z3.stdout)
            assert r_mpos_z3.returncode == 0 and j_mpos_z3["ok"] is True and j_mpos_z3["summary"]["smt_verified"] == 2, j_mpos_z3

        # V11.1 Negative 1 (S-016): Circular mutual recursion WITHOUT `decreases` MUST FAIL CLOSED!
        v11_mut_nodec = tdp / "v11_mut_nodec.k"
        v11_mut_nodec.write_text(
            "recursive fn mut_a(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 100\n"
            "    ensures bogus: result == 42\n"
            "{ return mut_b(x); }\n"
            "recursive fn mut_b(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 100\n"
            "    ensures bogus: result == 42\n"
            "{ return mut_a(x); }\n"
            "fn main() { print(0); }\n",
            encoding="utf-8",
        )
        r_mnd_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_mut_nodec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_mnd_bi = json.loads(r_mnd_bi.stdout)
        assert r_mnd_bi.returncode == 1 and j_mnd_bi["ok"] is False and j_mnd_bi["summary"]["smt_verified"] == 0, j_mnd_bi
        if has_z3:
            r_mnd_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_mut_nodec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_mnd_z3 = json.loads(r_mnd_z3.stdout)
            assert r_mnd_z3.returncode == 1 and j_mnd_z3["ok"] is False and j_mnd_z3["summary"]["smt_verified"] == 0, j_mnd_z3

        # V11.1 Negative 2: Mutual recursion with non-decreasing `decreases n` -> Counterexample!
        v11_mut_baddec = tdp / "v11_mut_baddec.k"
        v11_mut_baddec.write_text(
            "recursive fn bad_a(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 10\n"
            "    ensures ok: result >= 0\n"
            "    decreases n\n"
            "{ if n == 0 { return 0; } return bad_b(n); }\n"
            "recursive fn bad_b(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 10\n"
            "    ensures ok: result >= 0\n"
            "    decreases n\n"
            "{ if n == 0 { return 0; } return bad_a(n - 1); }\n"
            "fn main() { print(0); }\n",
            encoding="utf-8",
        )
        r_mbd_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_mut_baddec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_mbd_bi = json.loads(r_mbd_bi.stdout)
        assert r_mbd_bi.returncode == 1 and j_mbd_bi["ok"] is False and j_mbd_bi["summary"]["counterexamples"] >= 1, j_mbd_bi
        if has_z3:
            r_mbd_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_mut_baddec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_mbd_z3 = json.loads(r_mbd_z3.stdout)
            assert r_mbd_z3.returncode == 1 and j_mbd_z3["ok"] is False and j_mbd_z3["summary"]["counterexamples"] >= 1, j_mbd_z3

        # V11.2 Mutable Reference Params + `old(x)` + Post-State Struct Invariant Check
        v11_ref_pos = tdp / "v11_ref_pos.k"
        v11_ref_pos.write_text(
            "struct Pair { lo: i64, hi: i64 }\n"
            "struct Window {\n"
            "    lo: i64 = 0,\n"
            "    hi: i64 = 0,\n"
            "    invariant ordered: 0 <= lo && lo <= hi && hi <= 10000,\n"
            "}\n"
            "fn bump_all(x: i64&, p: Pair&, w: Window&)\n"
            "    requires distinct(x, p) && distinct(x, w) && x < 1000 && p.hi < 9000 && w.hi < 9000\n"
            "    ensures inc_x: x == old(x) + 1\n"
            "    ensures inc_p: p.hi == old(p.hi) + 1\n"
            "    ensures inc_w: w.hi == old(w.hi) + 1\n"
            "{\n"
            "    x += 1;\n"
            "    p.hi += 1;\n"
            "    let lo0 = w.lo;\n"
            "    let hi0 = w.hi;\n"
            "    assert(0 <= lo0 && lo0 <= hi0 && hi0 < 9000);\n"
            "    w = Window { lo: lo0, hi: hi0 + 1 };\n"
            "}\n"
            "fn main() {\n"
            "    var x: i64 = 10;\n"
            "    var p = Pair { lo: 1, hi: 3 };\n"
            "    var w = Window { lo: 2, hi: 5 };\n"
            "    bump_all(x, p, w);\n"
            "    print(x, \" \", p.hi, \" \", w.hi);\n"
            "}\n",
            encoding="utf-8",
        )
        r_ref_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_ref_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_ref_bi = json.loads(r_ref_bi.stdout)
        assert r_ref_bi.returncode == 0 and j_ref_bi["ok"] is True and j_ref_bi["summary"]["smt_verified"] == 3, j_ref_bi
        r_ref_run = subprocess.run([str(exe), "run", str(v11_ref_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        assert r_ref_run.returncode == 0 and r_ref_run.stdout.strip() == "11 4 6", r_ref_run
        if has_z3:
            r_ref_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_ref_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_ref_z3 = json.loads(r_ref_z3.stdout)
            assert r_ref_z3.returncode == 0 and j_ref_z3["ok"] is True and j_ref_z3["summary"]["smt_verified"] == 3, j_ref_z3

        # V11.2 Negative: Counterexample, Weak-Spec tautology on `i64&`, AND post-state struct invariant violation on `Window&`!
        v11_ref_neg = tdp / "v11_ref_neg.k"
        v11_ref_neg.write_text(
            "struct Window {\n"
            "    lo: i64,\n"
            "    hi: i64,\n"
            "    invariant ordered: lo <= hi,\n"
            "}\n"
            "fn bad_bump(x: i64&)\n"
            "    requires x < 1000\n"
            "    ensures inc: x == old(x) + 1\n"
            "{ x += 2; }\n"
            "fn weak_bump(x: i64&)\n"
            "    requires x < 1000\n"
            "    ensures taut: x == x\n"
            "{ x += 1; }\n"
            "fn break_inv(w: Window&)\n"
            "    requires w.lo > -1000 && w.hi < 1000\n"
            "    ensures changed: w.hi == w.lo - 1\n"
            "{ w.hi = w.lo - 1; }\n"
            "fn main() { print(0); }\n",
            encoding="utf-8",
        )
        r_rneg_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_ref_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_rneg_bi = json.loads(r_rneg_bi.stdout)
        assert r_rneg_bi.returncode == 1 and j_rneg_bi["summary"]["counterexamples"] == 2 and j_rneg_bi["summary"]["weak_spec"] == 1, j_rneg_bi
        if has_z3:
            r_rneg_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_ref_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_rneg_z3 = json.loads(r_rneg_z3.stdout)
            assert r_rneg_z3.returncode == 1 and j_rneg_z3["summary"]["counterexamples"] == 2 and j_rneg_z3["summary"]["weak_spec"] == 1, j_rneg_z3

        # V11.3 Payload `enum` (ADT) + V11.4 Modular Struct & ADT Interprocedural Calls
        v11_adt_pos = tdp / "v11_adt_pos.k"
        v11_adt_pos.write_text(
            "enum Opt { None, Some { val: i64 } }\n"
            "struct Window {\n"
            "    lo: i64 = 0,\n"
            "    hi: i64 = 0,\n"
            "    invariant ordered: 0 <= lo && lo <= hi && hi <= 10000,\n"
            "}\n"
            "fn mk_nonneg(x: i64) -> Opt\n"
            "    requires -100 <= x && x <= 100\n"
            "    ensures ok: match result { None => x < 0, Some s => s.val == x && s.val >= 0 }\n"
            "{\n"
            "    if x < 0 { return Opt.None; }\n"
            "    return Opt.Some { val: x };\n"
            "}\n"
            "fn unwrap_or_zero(o: Opt) -> i64\n"
            "    requires match o { None => true, Some s => s.val >= 0 && s.val <= 1000 }\n"
            "    ensures nonneg: result >= 0\n"
            "{\n"
            "    return match o { None => 0, Some s => s.val };\n"
            "}\n"
            "fn clamp_via_opt(x: i64) -> i64\n"
            "    requires -100 <= x && x <= 100\n"
            "    ensures nonneg: result >= 0\n"
            "{\n"
            "    let o = mk_nonneg(x);\n"
            "    return unwrap_or_zero(o);\n"
            "}\n"
            "fn shift_w(w: Window, d: i64) -> Window\n"
            "    requires 0 <= d && d <= 100 && w.hi <= 9000\n"
            "    ensures same_span: result.hi - result.lo == w.hi - w.lo\n"
            "    ensures moved_hi: result.hi == w.hi + d\n"
            "{\n"
            "    return Window { lo: w.lo + d, hi: w.hi + d };\n"
            "}\n"
            "fn double_shift(w: Window) -> Window\n"
            "    requires w.hi <= 8000\n"
            "    ensures same_span: result.hi - result.lo == w.hi - w.lo\n"
            "{\n"
            "    let w1 = shift_w(w, 5);\n"
            "    return shift_w(w1, 5);\n"
            "}\n"
            "fn main() {\n"
            "    let w = double_shift(Window { lo: 1, hi: 4 });\n"
            "    print(clamp_via_opt(-3), \" \", clamp_via_opt(7), \" \", w.hi - w.lo);\n"
            "}\n",
            encoding="utf-8",
        )
        r_adt_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_adt_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_adt_bi = json.loads(r_adt_bi.stdout)
        assert r_adt_bi.returncode == 0 and j_adt_bi["ok"] is True and j_adt_bi["summary"]["smt_verified"] == 6, j_adt_bi
        r_adt_run = subprocess.run([str(exe), "run", str(v11_adt_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        assert r_adt_run.returncode == 0 and r_adt_run.stdout.strip() == "0 7 3", r_adt_run
        if has_z3:
            r_adt_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_adt_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_adt_z3 = json.loads(r_adt_z3.stdout)
            assert r_adt_z3.returncode == 0 and j_adt_z3["ok"] is True and j_adt_z3["summary"]["smt_verified"] == 6, j_adt_z3

        # V11.3 Negative: buggy payload enum function -> Counterexample on BOTH!
        v11_adt_neg = tdp / "v11_adt_neg.k"
        v11_adt_neg.write_text(
            "enum Opt { None, Some { val: i64 } }\n"
            "fn bad_mk(x: i64) -> Opt\n"
            "    requires -10 <= x && x <= 10\n"
            "    ensures ok: match result { None => true, Some s => s.val >= 0 }\n"
            "{ return Opt.Some { val: x }; }\n"
            "fn main() { print(0); }\n",
            encoding="utf-8",
        )
        r_aneg_bi = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_adt_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_aneg_bi = json.loads(r_aneg_bi.stdout)
        assert r_aneg_bi.returncode == 1 and j_aneg_bi["summary"]["counterexamples"] == 1, j_aneg_bi
        if has_z3:
            r_aneg_z3 = subprocess.run([str(exe), "verify", "--no-cache", "--solver", "z3", "--json", str(v11_adt_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
            j_aneg_z3 = json.loads(r_aneg_z3.stdout)
            assert r_aneg_z3.returncode == 1 and j_aneg_z3["summary"]["counterexamples"] == 1, j_aneg_z3

        # V11.5 Zero-Dependency Built-in Pure-K Bounded Model Checker (`--bmc --unwind 8`) on invariant-free loops!
        v11_bmc_pos = tdp / "v11_bmc_pos.k"
        v11_bmc_pos.write_text(
            "fn sum_no_inv(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 6\n"
            "    ensures closed: 2 * result == n * (n + 1)\n"
            "{\n"
            "    var s: i64 = 0;\n"
            "    for i in 1..(n + 1) {\n"
            "        s += i;\n"
            "    }\n"
            "    return s;\n"
            "}\n"
            "fn main() { print(sum_no_inv(5)); }\n",
            encoding="utf-8",
        )
        # Unbounded `k verify` MUST refuse loop without invariant (Unknown)
        r_bmc_unb = subprocess.run([str(exe), "verify", "--no-cache", "--json", str(v11_bmc_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_bmc_unb = json.loads(r_bmc_unb.stdout)
        assert r_bmc_unb.returncode == 1 and j_bmc_unb["ok"] is False and j_bmc_unb["summary"]["unknown"] == 1, j_bmc_unb
        # Built-in pure-K `--bmc --unwind 8` MUST pass with strictly separated `Bounded-Checked` tier!
        r_bmc_ok = subprocess.run([str(exe), "verify", "--no-cache", "--bmc", "--unwind", "8", "--json", str(v11_bmc_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_bmc_ok = json.loads(r_bmc_ok.stdout)
        assert (
            r_bmc_ok.returncode == 0
            and j_bmc_ok["ok"] is True
            and j_bmc_ok["summary"]["bounded_checked"] == 1
            and j_bmc_ok["summary"]["smt_verified"] == 0
            and j_bmc_ok["summary"]["bmc_tier"] == "Bounded-Checked"
            and j_bmc_ok["summary"]["bmc_engine"] == "builtin-bmc"
        ), j_bmc_ok
        # Negative BMC: buggy invariant-free loop MUST report Counterexample!
        v11_bmc_neg = tdp / "v11_bmc_neg.k"
        v11_bmc_neg.write_text(
            "fn bad_sum_no_inv(n: i64) -> i64\n"
            "    requires 1 <= n && n <= 6\n"
            "    ensures closed: 2 * result == n * (n + 1)\n"
            "{\n"
            "    var s: i64 = 0;\n"
            "    for i in 1..(n + 1) {\n"
            "        s += i + 1;\n"
            "    }\n"
            "    return s;\n"
            "}\n"
            "fn main() { print(bad_sum_no_inv(3)); }\n",
            encoding="utf-8",
        )
        r_bmc_neg = subprocess.run([str(exe), "verify", "--no-cache", "--bmc", "--unwind", "8", "--json", str(v11_bmc_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v11)
        j_bmc_neg = json.loads(r_bmc_neg.stdout)
        assert r_bmc_neg.returncode == 1 and j_bmc_neg["ok"] is False and j_bmc_neg["summary"]["counterexamples"] == 1, j_bmc_neg

        # V11.6 LSP Code Lens (`total`, `nowrap`, `contracts`)
        v11_lsp_src = (
            "total nowrap fn safe_inc(x: i64) -> i64\n"
            "    requires x < 1000\n"
            "    ensures ok: result == x + 1\n"
            "{ return x + 1; }\n"
            "fn main() { print(safe_inc(1)); }\n"
        )
        v11_uri = (tdp / "v11_lsp.k").as_uri()
        v11_payload = b"".join([
            lsp_frame({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"capabilities": {}}}),
            lsp_frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": v11_uri, "languageId": "k", "version": 1, "text": v11_lsp_src}}}),
            lsp_frame({"jsonrpc": "2.0", "id": 2, "method": "textDocument/codeLens", "params": {"textDocument": {"uri": v11_uri}}}),
            lsp_frame({"jsonrpc": "2.0", "id": 3, "method": "shutdown", "params": None}),
            lsp_frame({"jsonrpc": "2.0", "method": "exit", "params": None}),
        ])
        r_v11_lsp = run([str(exe), "lsp"], input_bytes=v11_payload)
        assert r_v11_lsp.returncode == 0, r_v11_lsp.stderr.decode()
        v11_msgs = parse_lsp_frames(r_v11_lsp.stdout)
        v11_lens = [m for m in v11_msgs if m.get("id") == 2]
        v11_titles = [item["command"]["title"] for item in v11_lens[0]["result"]]
        assert any("claims: total · nowrap · 2 contracts" in t for t in v11_titles), f"Missing V11 total/nowrap codeLens: {v11_titles}"
        print("  [E2E PASS] V11 100% self-closure (S-016 mutual recursion, TY_REF+old()+post-invariant, payload enum ADT, modular struct/ADT calls, zero-dep builtin --bmc, LSP total/nowrap codeLens) verified")

        # 16. V12 Deep Soundness & Expressiveness Closure:
        #     - V12.1 (S-017) Mutable TY_REF & mutable slice modular call havoc + void calls + UFCS struct methods
        #     - V12.2 (S-018) All-specializations verification for generic `fn f<T>` & `nowrap fn f<T>`
        #     - V12.3 Module-level `const` constants (`i64`, `bool`)
        #     - V12.4 Fieldless `enum` fields inside `struct`s (including `struct invariant`)
        #     - V12.5 Fixed-size array parameters (`const i64[4]`, `i64[4]&`)
        env_v12 = os.environ.copy()
        env_v12["PATH"] = "/opt/homebrew/bin:" + env_v12.get("PATH", "")
        v12_solvers = ("builtin", "z3") if has_z3 else ("builtin",)

        # V12.1 Positive: void ref calls, mutable slice calls, UFCS struct method calls
        v12_mut_pos = tdp / "v12_mut_pos.k"
        v12_mut_pos.write_text(
            "struct Counter { val: i64 = 0 }\n"
            "fn inc_ref(x: i64&)\n"
            "    requires x < 1000\n"
            "    ensures inc_ok: x == old(x) + 1\n"
            "{ x += 1; }\n"
            "fn inc_twice(x: i64&)\n"
            "    requires x < 500\n"
            "    ensures twice_ok: x == old(x) + 2\n"
            "{ inc_ref(x); inc_ref(x); }\n"
            "fn zero_first(xs: i64[:])\n"
            "    requires xs.len > 0\n"
            "    ensures z0: xs[0] == 0\n"
            "{ xs[0] = 0; }\n"
            "fn zero_and_read(xs: i64[:]) -> i64\n"
            "    requires xs.len > 0\n"
            "    ensures zr: result == 0 && xs[0] == 0\n"
            "{ zero_first(xs); return xs[0]; }\n"
            "fn inc_counter(c: Counter&)\n"
            "    requires c.val < 1000\n"
            "    ensures ok: c.val == old(c.val) + 1\n"
            "{ c.val += 1; }\n"
            "fn bump_counter(c: Counter&)\n"
            "    requires c.val < 500\n"
            "    ensures ok: c.val == old(c.val) + 2\n"
            "{ c.inc_counter(); c.inc_counter(); }\n"
            "fn main() {\n"
            "    var a: i64 = 10;\n"
            "    inc_twice(a);\n"
            "    var buf: i64[2] = [7, 8];\n"
            "    let z = zero_and_read(buf[..]);\n"
            "    var c = Counter { val: 5 };\n"
            "    bump_counter(c);\n"
            "    print(a, \" \", z, \" \", c.val);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v12_mut_run = run([str(exe), "run", str(v12_mut_pos)])
        assert r_v12_mut_run.returncode == 0 and r_v12_mut_run.stdout.decode().strip() == "12 0 7", (r_v12_mut_run.stdout, r_v12_mut_run.stderr)
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_mut_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 6 and j_v["summary"]["counterexamples"] == 0, (slv, j_v)

        # V12.1 Negative (S-017 soundness regression): caller MUST NOT assume x == old(x) or xs[0] == old(xs[0]) across mutating call!
        v12_mut_neg = tdp / "v12_mut_neg.k"
        v12_mut_neg.write_text(
            "fn corrupt_ref(x: i64&) -> i64\n"
            "    requires x < 1000\n"
            "    ensures ok: result == 0\n"
            "{ x += 1; return 0; }\n"
            "fn bogus_preserve_ref(x: i64&) -> i64\n"
            "    requires x < 500\n"
            "    ensures bogus: x == old(x)\n"
            "{ return corrupt_ref(x); }\n"
            "fn corrupt_slice(xs: i64[:]) -> i64\n"
            "    requires xs.len > 0\n"
            "    ensures ok: result == 0\n"
            "{ xs[0] = 99; return 0; }\n"
            "fn bogus_preserve_slice(xs: i64[:]) -> i64\n"
            "    requires xs.len > 0\n"
            "    ensures bogus: xs[0] == old(xs[0])\n"
            "{ return corrupt_slice(xs); }\n"
            "fn main() {\n"
            "    var a: i64 = 1;\n"
            "    var b: i64[2] = [1, 2];\n"
            "    print(bogus_preserve_ref(a) + bogus_preserve_slice(b[..]));\n"
            "}\n",
            encoding="utf-8",
        )
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--only", "bogus_", "--json", str(v12_mut_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 2 and j_v["summary"]["smt_verified"] == 0, (slv, j_v)

        # V12.2 (S-018) Generic All-Specializations Verification (positive + negative + nowrap negative)
        v12_gen_pos = tdp / "v12_gen_pos.k"
        v12_gen_pos.write_text(
            "fn clamp_hi<T>(x: T, hi: T) -> T\n"
            "    requires x >= 0 && hi >= 0\n"
            "    ensures ok: result <= hi\n"
            "{\n"
            "    if x > hi { return hi; }\n"
            "    return x;\n"
            "}\n"
            "fn main() {\n"
            "    let a = clamp_hi(1000, 500);\n"
            "    let b = clamp_hi(200 as u8, 100 as u8);\n"
            "    print(a, \" \", b);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v12_gen_run = run([str(exe), "run", str(v12_gen_pos)])
        assert r_v12_gen_run.returncode == 0 and r_v12_gen_run.stdout.decode().strip() == "500 100", (r_v12_gen_run.stdout, r_v12_gen_run.stderr)
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_gen_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 1, (slv, j_v)

        v12_gen_neg = tdp / "v12_gen_neg.k"
        v12_gen_neg.write_text(
            "fn add_ten<T>(x: T) -> T\n"
            "    requires 0 <= x && x <= 250\n"
            "    ensures ok: result == x + 10\n"
            "{ return x + 10; }\n"
            "fn main() {\n"
            "    let a = add_ten(10);\n"
            "    let b = add_ten(200 as u8);\n"
            "    print(a, \" \", b);\n"
            "}\n",
            encoding="utf-8",
        )
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_gen_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1 and j_v["summary"]["smt_verified"] == 0, (slv, j_v)

        v12_gen_nw_neg = tdp / "v12_gen_nw_neg.k"
        v12_gen_nw_neg.write_text(
            "nowrap fn nw_add_ten<T>(x: T) -> T\n"
            "    requires 0 <= x && x <= 250\n"
            "{ return x + 10; }\n"
            "fn main() {\n"
            "    let a = nw_add_ten(10);\n"
            "    let b = nw_add_ten(200 as u8);\n"
            "    print(a, \" \", b);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v12_nw_neg = run([str(exe), "check", str(v12_gen_nw_neg)])
        assert r_v12_nw_neg.returncode != 0, f"S-018 regression: nowrap generic u8 overflow passed check: {r_v12_nw_neg.stdout} {r_v12_nw_neg.stderr}"

        # V12.3 Module-level `const` constants (`i64`, `bool`)
        v12_const = tdp / "v12_const.k"
        v12_const.write_text(
            "const MAX_LIMIT: i64 = 500;\n"
            "const SCALE_ON: bool = true;\n"
            "fn scaled_cap(x: i64) -> i64\n"
            "    requires 0 <= x && x <= MAX_LIMIT\n"
            "    ensures ok: 0 <= result && result <= 2 * MAX_LIMIT\n"
            "{\n"
            "    if SCALE_ON { return x + x; }\n"
            "    return x;\n"
            "}\n"
            "fn main() { print(scaled_cap(100)); }\n",
            encoding="utf-8",
        )
        r_v12_c_run = run([str(exe), "run", str(v12_const)])
        assert r_v12_c_run.returncode == 0 and r_v12_c_run.stdout.decode().strip() == "200", (r_v12_c_run.stdout, r_v12_c_run.stderr)
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_const)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 1, (slv, j_v)

        # V12.4 Fieldless `enum` fields inside `struct`s (positive + negative)
        v12_st_enum = tdp / "v12_st_enum.k"
        v12_st_enum.write_text(
            "enum Phase { Init, Active, Done }\n"
            "struct Session {\n"
            "    phase: Phase = Phase.Init,\n"
            "    retries: i64 = 0,\n"
            "    invariant ok: 0 <= retries && retries <= 10,\n"
            "}\n"
            "fn advance_session(s: Session) -> Session\n"
            "    requires s.retries < 10\n"
            "    ensures moved: result.retries == s.retries + 1 && result.phase != Phase.Init\n"
            "{\n"
            "    return Session { phase: Phase.Active, retries: s.retries + 1 };\n"
            "}\n"
            "fn main() {\n"
            "    let s = advance_session(Session { phase: Phase.Init, retries: 0 });\n"
            "    print(s.retries);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v12_se_run = run([str(exe), "run", str(v12_st_enum)])
        assert r_v12_se_run.returncode == 0 and r_v12_se_run.stdout.decode().strip() == "1", (r_v12_se_run.stdout, r_v12_se_run.stderr)
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_st_enum)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 1, (slv, j_v)

        v12_st_enum_neg = tdp / "v12_st_enum_neg.k"
        v12_st_enum_neg.write_text(
            "enum Phase { Init, Active, Done }\n"
            "struct Session { phase: Phase = Phase.Init, retries: i64 = 0 }\n"
            "fn bad_advance(s: Session) -> Session\n"
            "    requires s.retries < 10\n"
            "    ensures wrong: result.phase == Phase.Done\n"
            "{ return Session { phase: Phase.Active, retries: s.retries }; }\n"
            "fn main() { let s = bad_advance(Session {}); print(s.retries); }\n",
            encoding="utf-8",
        )
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_st_enum_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1, (slv, j_v)

        # V12.5 Fixed-size array parameters (`const i64[4]`, `i64[4]&`) (positive + negative)
        v12_fixed = tdp / "v12_fixed.k"
        v12_fixed.write_text(
            "fn sum4(a: const i64[4]) -> i64\n"
            "    requires forall(i in 0..a.len) (0 <= a[i] && a[i] <= 100)\n"
            "    ensures ok: 0 <= result && result <= 400\n"
            "{ return a[0] + a[1] + a[2] + a[3]; }\n"
            "fn bump0(a: i64[4]&)\n"
            "    requires a[0] < 1000\n"
            "    ensures ok: a[0] == old(a[0]) + 1\n"
            "{ a[0] = a[0] + 1; }\n"
            "fn main() {\n"
            "    var xs: i64[4] = [1, 2, 3, 4];\n"
            "    let s = sum4(xs);\n"
            "    bump0(xs);\n"
            "    print(s, \" \", xs[0]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v12_fx_run = run([str(exe), "run", str(v12_fixed)])
        assert r_v12_fx_run.returncode == 0 and r_v12_fx_run.stdout.decode().strip() == "10 2", (r_v12_fx_run.stdout, r_v12_fx_run.stderr)
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_fixed)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 2, (slv, j_v)

        v12_fixed_neg = tdp / "v12_fixed_neg.k"
        v12_fixed_neg.write_text(
            "fn oob4(a: const i64[4], idx: i64) -> i64\n"
            "    requires 0 <= idx && idx <= 4\n"
            "    ensures ok: result == a[idx]\n"
            "{ return a[idx]; }\n"
            "fn main() { let xs: i64[4] = [1, 2, 3, 4]; print(oob4(xs, 0)); }\n",
            encoding="utf-8",
        )
        for slv in v12_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v12_fixed_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v12)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1, (slv, j_v)

        print("  [E2E PASS] V12 deep soundness & expressiveness closure (S-017 mutable call havoc + void/UFCS calls, S-018 all-specs generics + nowrap generics, module consts, enum fields in structs, fixed-size arrays) verified")

        # 17. V13 Deep Soundness & Expressiveness Closure:
        #     - V13.1 (S-019) Fail-closed mutable param aliasing gate + real call-site `distinct(a, b)`
        #     - V13.2 (S-020) Contractless `pure fn` runtime safety (`spec_ok`) in `k verify`
        #     - V13.3 (S-021) Optional `TY_REF` (`T&?`) fail-closed + compound `/=` & `%=`
        #     - V13.4 Local fixed-size arrays (`[x, y]`, `[v; N]`) + `distinct` local-vs-param calls
        env_v13 = os.environ.copy()
        env_v13["PATH"] = "/opt/homebrew/bin:" + env_v13.get("PATH", "")
        v13_solvers = ("builtin", "z3") if has_z3 else ("builtin",)

        # V13.1 Negative (S-019): Mutating slice/ref without `requires distinct(a, b)` MUST fail closed!
        v13_alias_neg = tdp / "v13_alias_neg.k"
        v13_alias_neg.write_text(
            "fn rw_alias(a: const i64[:], b: i64[:]) -> i64\n"
            "    requires a.len > 0 && b.len > 0 && a[0] == 10\n"
            "    ensures ok: result == 10\n"
            "{ b[0] = 99; return a[0]; }\n"
            "fn ref_alias(a: i64&, b: i64&)\n"
            "    requires a < 100 && b < 100\n"
            "    ensures ok: a == old(a) + 1\n"
            "{ a += 1; b += 1; }\n"
            "fn main() {\n"
            "    var xs: i64[2] = [10, 0];\n"
            "    var v: i64 = 1;\n"
            "    print(rw_alias(xs[..], xs[..]));\n"
            "    ref_alias(v, v);\n"
            "}\n",
            encoding="utf-8",
        )
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v13_alias_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["unknown"] == 2 and j_v["summary"]["smt_verified"] == 0, (slv, j_v)
            assert "requires distinct" in r_v.stdout, (slv, r_v.stdout)

        # V13.1 Positive + V13.4 Local fixed-size arrays + local-vs-param `distinct`
        v13_distinct_pos = tdp / "v13_distinct_pos.k"
        v13_distinct_pos.write_text(
            "fn rw_distinct(a: const i64[:], b: i64[:]) -> i64\n"
            "    requires distinct(a, b) && a.len > 0 && b.len > 0 && a[0] == 10\n"
            "    ensures ok: result == 10\n"
            "{ b[0] = 99; return a[0]; }\n"
            "fn ref_distinct(a: i64&, b: i64&)\n"
            "    requires distinct(a, b) && a < 100 && b < 100\n"
            "    ensures ok: a == old(a) + 1 && b == old(b) + 1\n"
            "{ a += 1; b += 1; }\n"
            "fn forward_distinct(p: i64&, q: i64&)\n"
            "    requires distinct(p, q) && p < 50 && q < 50\n"
            "    ensures ok: p == old(p) + 1 && q == old(q) + 1\n"
            "{ ref_distinct(p, q); }\n"
            "fn local_arr_sum(x: i64, y: i64) -> i64\n"
            "    requires 0 <= x && x <= 100 && 0 <= y && y <= 100\n"
            "    ensures ok: result == x + y\n"
            "{\n"
            "    var a: i64[2] = [x, y];\n"
            "    a[0] += a[1];\n"
            "    return a[0];\n"
            "}\n"
            "fn local_rep_arr(v: i64) -> i64\n"
            "    requires 0 <= v && v <= 50\n"
            "    ensures ok: result == 3 * v\n"
            "{\n"
            "    var b: i64[3] = [v; 3];\n"
            "    return b[0] + b[1] + b[2];\n"
            "}\n"
            "fn local_distinct_call(xs: const i64[:]) -> i64\n"
            "    requires xs.len > 0 && xs[0] == 10\n"
            "    ensures ok: result == 10\n"
            "{\n"
            "    var tmp: i64[2] = [0, 0];\n"
            "    return rw_distinct(xs, tmp[..]);\n"
            "}\n"
            "fn main() {\n"
            "    var p: i64 = 1;\n"
            "    var q: i64 = 2;\n"
            "    forward_distinct(p, q);\n"
            "    var xs: i64[2] = [10, 20];\n"
            "    print(p, \" \", q, \" \", local_arr_sum(3, 4), \" \", local_rep_arr(5), \" \", local_distinct_call(xs[..]));\n"
            "}\n",
            encoding="utf-8",
        )
        r_v13_run = run([str(exe), "run", str(v13_distinct_pos)])
        assert r_v13_run.returncode == 0 and r_v13_run.stdout.decode().strip() == "2 3 7 15 10", (r_v13_run.stdout, r_v13_run.stderr)
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v13_distinct_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 6, (slv, j_v)

        # V13.1 Negative (call-site `distinct` violation): `ref_distinct(x, x)` & `bump(p.hi, p)` MUST fail!
        v13_self_alias = tdp / "v13_self_alias.k"
        v13_self_alias.write_text(
            "fn ref_distinct(a: i64&, b: i64&)\n"
            "    requires distinct(a, b) && a < 100 && b < 100\n"
            "    ensures ok: a == old(a) + 1 && b == old(b) + 1\n"
            "{ a += 1; b += 1; }\n"
            "fn bad_self_alias(x: i64&)\n"
            "    requires x < 50\n"
            "    ensures ok: x == old(x) + 1\n"
            "{ ref_distinct(x, x); }\n"
            "fn main() { var x: i64 = 1; bad_self_alias(x); }\n",
            encoding="utf-8",
        )
        r_v13_sa_chk = run([str(exe), "check", str(v13_self_alias)])
        assert r_v13_sa_chk.returncode != 0, f"S-019 BCE failed to reject ref_distinct(x, x): {r_v13_sa_chk.stdout} {r_v13_sa_chk.stderr}"
        v13_field_alias = tdp / "v13_field_alias.k"
        v13_field_alias.write_text(
            "struct Pair { lo: i64 = 0, hi: i64 = 0 }\n"
            "fn bump_pair(x: i64&, p: Pair&)\n"
            "    requires distinct(x, p) && x < 100 && p.hi < 100\n"
            "    ensures ok: x == old(x) + 1 && p.hi == old(p.hi) + 1\n"
            "{ x += 1; p.hi += 1; }\n"
            "fn main() { var p = Pair { lo: 1, hi: 2 }; bump_pair(p.hi, p); }\n",
            encoding="utf-8",
        )
        r_v13_fa_chk = run([str(exe), "check", str(v13_field_alias)])
        assert r_v13_fa_chk.returncode != 0, f"S-019 BCE failed to reject bump_pair(p.hi, p): {r_v13_fa_chk.stdout} {r_v13_fa_chk.stderr}"

        # V13.2 (S-020): Contractless `pure fn` runtime safety (`spec_ok`) — catch div-by-zero & overflow!
        v13_pure_neg = tdp / "v13_pure_neg.k"
        v13_pure_neg.write_text(
            "pure fn raw_div(x: i64) -> i64 { return 10 / x; }\n"
            "pure fn raw_inc(x: i64) -> i64 { return x + 1; }\n"
            "fn call_bad_div(x: i64) -> i64\n"
            "    requires x >= 0\n"
            "    ensures ok: result >= 0\n"
            "{ return raw_div(x); }\n"
            "fn call_bad_inc(x: i64) -> i64\n"
            "    requires x >= 0\n"
            "    ensures ok: result == x + 1\n"
            "{ return raw_inc(x); }\n"
            "fn main() { print(call_bad_div(2) + call_bad_inc(3)); }\n",
            encoding="utf-8",
        )
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--only", "call_bad_", "--json", str(v13_pure_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 2 and j_v["summary"]["smt_verified"] == 0, (slv, j_v)

        v13_pure_pos = tdp / "v13_pure_pos.k"
        v13_pure_pos.write_text(
            "pure fn raw_div(x: i64) -> i64 { return 10 / x; }\n"
            "fn call_safe_div(x: i64) -> i64\n"
            "    requires 1 <= x && x <= 10\n"
            "    ensures ok: 1 <= result && result <= 10\n"
            "{ return raw_div(x); }\n"
            "fn main() { print(call_safe_div(2)); }\n",
            encoding="utf-8",
        )
        r_v13_p_run = run([str(exe), "run", str(v13_pure_pos)])
        assert r_v13_p_run.returncode == 0 and r_v13_p_run.stdout.decode().strip() == "5", (r_v13_p_run.stdout, r_v13_p_run.stderr)
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v13_pure_pos)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 1, (slv, j_v)

        # V13.3 (S-021): Compound `/=` & `%=` (positive + negative) + nullable `T&?` fail-closed
        v13_divmod = tdp / "v13_divmod.k"
        v13_divmod.write_text(
            "fn half_ref(x: i64&)\n"
            "    requires 0 <= x && x <= 100\n"
            "    ensures ok: x == old(x) / 2\n"
            "{ x /= 2; }\n"
            "fn mod_slice(xs: i64[:])\n"
            "    requires xs.len > 0 && xs[0] >= 0\n"
            "    ensures ok: 0 <= xs[0] && xs[0] < 4\n"
            "{ xs[0] %= 4; }\n"
            "fn main() {\n"
            "    var a: i64 = 9;\n"
            "    half_ref(a);\n"
            "    var bs: i64[2] = [11, 2];\n"
            "    mod_slice(bs[..]);\n"
            "    print(a, \" \", bs[0]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v13_dm_run = run([str(exe), "run", str(v13_divmod)])
        assert r_v13_dm_run.returncode == 0 and r_v13_dm_run.stdout.decode().strip() == "4 3", (r_v13_dm_run.stdout, r_v13_dm_run.stderr)
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v13_divmod)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 2, (slv, j_v)

        v13_divmod_neg = tdp / "v13_divmod_neg.k"
        v13_divmod_neg.write_text(
            "fn bad_diveq(x: i64&, d: i64)\n"
            "    requires 0 <= x && x <= 100 && 0 <= d && d <= 10\n"
            "    ensures ok: x >= 0\n"
            "{ x /= d; }\n"
            "fn main() { var a: i64 = 10; bad_diveq(a, 2); }\n",
            encoding="utf-8",
        )
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v13_divmod_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1, (slv, j_v)

        v13_optref_neg = tdp / "v13_optref_neg.k"
        v13_optref_neg.write_text(
            "fn opt_ref_unsup(x: u8[>..]&?) -> i64\n"
            "    ensures ok: result >= 0\n"
            "{ if x != null { return 1; } return 0; }\n"
            "fn main() { var a: u8[>..] = []; print(opt_ref_unsup(a)); }\n",
            encoding="utf-8",
        )
        for slv in v13_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v13_optref_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v13)
            j_v = json.loads(r_v.stdout)
            assert j_v["summary"]["smt_verified"] == 0, (slv, j_v)

        print("  [E2E PASS] V13 deep soundness & expressiveness closure (S-019 mutable aliasing distinct gate + call-site distinct, S-020 pure fn spec_ok safety, S-021 optional ref fail-closed + /= %=, local fixed-size arrays) verified")

    # ------------------------------------------------------------------
    # 18. V14 Formal Verification: Nullable `T&?` (S-022), Multi-Return
    #     Contracts `result_0`..`result_7` (S-023), & Wrapping `as!` Cast
    # ------------------------------------------------------------------
    print("[18/18] V14 formal verification: T&? null safety, multi-return contracts, and wrapping as!...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v14_") as td:
        tdp = Path(td)
        env_v14 = os.environ.copy()
        v14_solvers = ("builtin", "z3") if has_z3 else ("builtin",)

        # V14.1 (S-022): Nullable `T&?` flow-sensitive null-safety (`!= null`, truthy `if p`, `??`)
        v14_opt = tdp / "v14_opt.k"
        v14_opt.write_text(
            "struct Pair { a: i64, b: i64 }\n"
            "fn read_opt(p: const i64&?, d: i64) -> i64\n"
            "    requires d >= 0 && (p == null || (p >= 0 && p <= 1000))\n"
            "    ensures nonneg: result >= 0\n"
            "    ensures exact: (p != null && result == p) || (p == null && result == d)\n"
            "{ return p ?? d; }\n"
            "fn inc_opt(p: const i64&?) -> i64\n"
            "    requires p == null || (p >= 0 && p <= 100)\n"
            "    ensures ok: result >= -1\n"
            "{\n"
            "    if p != null { return p + 1; }\n"
            "    return -1;\n"
            "}\n"
            "fn pair_sum_opt(p: const Pair&?) -> i64\n"
            "    requires p == null || (p.a >= 0 && p.a <= 100 && p.b >= 0 && p.b <= 100)\n"
            "    ensures ok: result >= 0\n"
            "{\n"
            "    if p { return p.a + p.b; }\n"
            "    return 0;\n"
            "}\n"
            "fn main() {\n"
            "    let x: i64 = 41;\n"
            "    let pr = Pair { a: 3, b: 4 };\n"
            "    print(read_opt(x, 7), \" \", read_opt(null, 7), \" \", inc_opt(x), \" \", pair_sum_opt(pr));\n"
            "}\n",
            encoding="utf-8",
        )
        r_v14_opt_run = run([str(exe), "run", str(v14_opt)])
        assert r_v14_opt_run.returncode == 0 and r_v14_opt_run.stdout.decode().strip() == "41 7 42 7", (r_v14_opt_run.stdout, r_v14_opt_run.stderr)
        for slv in v14_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v14_opt)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v14)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 4, (slv, j_v)

        # V14.1 negative: buggy contract on `T&?` caught with counterexample
        v14_opt_neg = tdp / "v14_opt_neg.k"
        v14_opt_neg.write_text(
            "fn bad_opt(p: const i64&?) -> i64\n"
            "    ensures wrong: result > 0\n"
            "{ return p ?? 0; }\n"
            "fn main() { print(bad_opt(null)); }\n",
            encoding="utf-8",
        )
        for slv in v14_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v14_opt_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v14)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1, (slv, j_v)

        # V14.2 (S-023): Multi-return contracts (`result_0`, `result_1`) + modular caller destructuring
        v14_mret = tdp / "v14_mret.k"
        v14_mret.write_text(
            "fn checked_div(a: i64, b: i64) -> i64, bool\n"
            "    requires 0 <= a && a <= 1000 && 0 <= b && b <= 1000\n"
            "    ensures ok_div: (!result_1 && b == 0 && result_0 == 0) || (result_1 && b > 0 && result_0 == a / b && result_0 >= 0)\n"
            "{\n"
            "    if b == 0 { return 0, false; }\n"
            "    return a / b, true;\n"
            "}\n"
            "fn div_or_zero(a: i64, b: i64) -> i64\n"
            "    requires 0 <= a && a <= 1000 && 0 <= b && b <= 1000\n"
            "    ensures nonneg: result >= 0\n"
            "{\n"
            "    let q, ok = checked_div(a, b);\n"
            "    if ok { return q; }\n"
            "    return 0;\n"
            "}\n"
            "fn main() {\n"
            "    let q1, ok1 = checked_div(42, 6);\n"
            "    let q2, ok2 = checked_div(42, 0);\n"
            "    print(q1, \" \", ok1, \" \", q2, \" \", ok2, \" \", div_or_zero(15, 3));\n"
            "}\n",
            encoding="utf-8",
        )
        r_v14_mr_run = run([str(exe), "run", str(v14_mret)])
        assert r_v14_mr_run.returncode == 0 and r_v14_mr_run.stdout.decode().strip() == "7 true 0 false 5", (r_v14_mr_run.stdout, r_v14_mr_run.stderr)
        for slv in v14_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v14_mret)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v14)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 2, (slv, j_v)

        # V14.2 negative: wrong multi-return contract caught
        v14_mret_neg = tdp / "v14_mret_neg.k"
        v14_mret_neg.write_text(
            "fn bad_mret(a: i64, b: i64) -> i64, bool\n"
            "    requires 0 <= a && a <= 100 && 0 <= b && b <= 100\n"
            "    ensures always_ok: result_1\n"
            "{\n"
            "    if b == 0 { return 0, false; }\n"
            "    return a / b, true;\n"
            "}\n"
            "fn main() { let q, ok = bad_mret(10, 2); print(q, ok); }\n",
            encoding="utf-8",
        )
        for slv in v14_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v14_mret_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v14)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1, (slv, j_v)

        # V14.3: Wrapping / bit-reinterpret cast `as!` (`binary::range_ok` exact bit-twiddling proof + u8 wrap)
        v14_wrap = tdp / "v14_wrap.k"
        v14_wrap.write_text(
            "fn range_ok(off: i64, need: i64, total: i64) -> bool\n"
            "    requires total >= 0\n"
            "    ensures exact: result == (off >= 0 && need >= 0 && off <= total && need <= total - off)\n"
            "{\n"
            "    let uoff = off as! u64;\n"
            "    let utot = total as! u64;\n"
            "    if uoff > utot { return false; }\n"
            "    return (need as! u64) <= utot - uoff;\n"
            "}\n"
            "fn low_byte(x: u64) -> u8\n"
            "    requires x <= 1000\n"
            "    ensures exact: result == x % 256\n"
            "{ return x as! u8; }\n"
            "fn main() {\n"
            "    print(range_ok(2, 3, 5), \" \", range_ok(-1, 0, 5), \" \", range_ok(4, 2, 5), \" \", low_byte(257) as i64);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v14_w_run = run([str(exe), "run", str(v14_wrap)])
        assert r_v14_w_run.returncode == 0 and r_v14_w_run.stdout.decode().strip() == "true false false 1", (r_v14_w_run.stdout, r_v14_w_run.stderr)
        for slv in v14_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v14_wrap)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v14)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 2, (slv, j_v)

        print("  [E2E PASS] V14 formal verification (S-022 T&? null safety, S-023 multi-return contracts + destructuring, as! wrapping casts) verified")

    # ------------------------------------------------------------------
    # 19. V15 Formal Verification: Nested Scalar Structs, Sub-Slices
    #     `xs[lo..hi]` + Disjoint `distinct`, & Zero-TCB Houdini (S-024)
    # ------------------------------------------------------------------
    print("[19/19] V15 formal verification: nested structs, sub-slices xs[lo..hi], and Zero-TCB Houdini...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v15_") as td:
        tdp = Path(td)
        env_v15 = os.environ.copy()
        v15_solvers = ("builtin", "z3") if has_z3 else ("builtin",)

        # V15.1: Nested scalar structs + nested struct invariants + chained field mutation
        v15_nested = tdp / "v15_nested.k"
        v15_nested.write_text(
            "struct Point {\n"
            "    x: i64,\n"
            "    y: i64,\n"
            "    invariant nonneg: 0 <= x && x <= 1000 && 0 <= y && y <= 1000,\n"
            "}\n"
            "struct Rect {\n"
            "    origin: Point,\n"
            "    w: i64,\n"
            "    h: i64,\n"
            "    invariant dim: 1 <= w && w <= 1000 && 1 <= h && h <= 1000,\n"
            "}\n"
            "struct Vec2 { x: i64, y: i64 }\n"
            "struct Body { pos: Vec2, mass: i64 }\n"
            "fn rect_right(r: Rect) -> i64\n"
            "    ensures ok: result >= 1 && result == r.origin.x + r.w\n"
            "{ return r.origin.x + r.w; }\n"
            "fn shift_rect(r: Rect&, dx: i64)\n"
            "    requires 0 <= dx && dx <= 500 && r.origin.x + dx <= 1000\n"
            "    ensures moved: r.origin.x == old(r.origin.x) + dx\n"
            "{ r = Rect { origin: Point { x: r.origin.x + dx, y: r.origin.y }, w: r.w, h: r.h }; }\n"
            "fn move_body(b: Body&, dx: i64)\n"
            "    requires 0 <= b.pos.x && b.pos.x <= 1000 && 0 <= dx && dx <= 500\n"
            "    ensures moved: b.pos.x == old(b.pos.x) + dx\n"
            "{ b.pos.x += dx; }\n"
            "fn make_rect(x: i64, y: i64, w: i64, h: i64) -> Rect\n"
            "    requires 0 <= x && x <= 1000 && 0 <= y && y <= 1000 && 1 <= w && w <= 1000 && 1 <= h && h <= 1000\n"
            "    ensures ok: result.origin.x == x && result.w == w\n"
            "{ return Rect { origin: Point { x: x, y: y }, w: w, h: h }; }\n"
            "fn main() {\n"
            "    var r = make_rect(10, 20, 30, 40);\n"
            "    shift_rect(r, 5);\n"
            "    var b = Body { pos: Vec2 { x: 2, y: 3 }, mass: 10 };\n"
            "    move_body(b, 7);\n"
            "    print(r.origin.x, \" \", rect_right(r), \" \", b.pos.x);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v15_n_run = run([str(exe), "run", str(v15_nested)])
        assert r_v15_n_run.returncode == 0 and r_v15_n_run.stdout.decode().strip() == "15 45 9", (r_v15_n_run.stdout, r_v15_n_run.stderr)
        for slv in v15_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v15_nested)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v15)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 4, (slv, j_v)

        # V15.1 negative: violating inner nested struct invariant on construction fails closed
        v15_nested_neg = tdp / "v15_nested_neg.k"
        v15_nested_neg.write_text(
            "struct Point { x: i64, invariant nonneg: x >= 0, }\n"
            "struct Box { p: Point, }\n"
            "fn bad_shift(b: Box) -> Box\n"
            "    ensures ok: result.p.x == b.p.x - 1\n"
            "{ return Box { p: Point { x: b.p.x - 1 } }; }\n"
            "fn main() { let b = Box { p: Point { x: 1 } }; let b2 = bad_shift(b); print(b2.p.x); }\n",
            encoding="utf-8",
        )
        for slv in v15_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v15_nested_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v15)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] == 1, (slv, j_v)

        # V15.2: Sub-slices `xs[lo..hi]` + offset-shifted indexing + disjoint sub-slice `distinct`
        v15_sub = tdp / "v15_sub.k"
        v15_sub.write_text(
            "fn read_mid(xs: const i64[:], lo: i64, hi: i64) -> i64\n"
            "    requires 0 <= lo && lo < hi && hi <= xs.len\n"
            "    ensures same: result == xs[lo]\n"
            "{\n"
            "    let sub = xs[lo..hi];\n"
            "    return sub[0];\n"
            "}\n"
            "fn write_two(a: i64[:], b: i64[:])\n"
            "    requires distinct(a, b) && a.len > 0 && b.len > 0\n"
            "    ensures ok: a[0] == 11 && b[0] == 22\n"
            "{\n"
            "    a[0] = 11;\n"
            "    b[0] = 22;\n"
            "}\n"
            "fn split_write(xs: i64[:], mid: i64)\n"
            "    requires 1 <= mid && mid < xs.len\n"
            "    ensures ok: xs[0] == 11 && xs[mid] == 22\n"
            "{\n"
            "    write_two(xs[0..mid], xs[mid..xs.len]);\n"
            "}\n"
            "fn main() {\n"
            "    var arr: i64[4] = [1, 2, 3, 4];\n"
            "    let m = read_mid(arr[..], 1, 3);\n"
            "    split_write(arr[..], 2);\n"
            "    print(m, \" \", arr[0], \" \", arr[2]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v15_s_run = run([str(exe), "run", str(v15_sub)])
        assert r_v15_s_run.returncode == 0 and r_v15_s_run.stdout.decode().strip() == "2 11 22", (r_v15_s_run.stdout, r_v15_s_run.stderr)
        for slv in v15_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v15_sub)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v15)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 3, (slv, j_v)

        # V15.2 negative: overlapping sub-slices rejected by `distinct`
        v15_sub_neg = tdp / "v15_sub_neg.k"
        v15_sub_neg.write_text(
            "fn write_two(a: i64[:], b: i64[:])\n"
            "    requires distinct(a, b) && a.len > 0 && b.len > 0\n"
            "    ensures ok: a[0] == 1 && b[0] == 2\n"
            "{ a[0] = 1; b[0] = 2; }\n"
            "fn bad_split(xs: i64[:], mid: i64)\n"
            "    requires 1 <= mid && mid + 1 < xs.len\n"
            "    ensures ok: xs[0] == 1\n"
            "{ write_two(xs[0..mid + 1], xs[mid..xs.len]); }\n"
            "fn main() { var a: i64[4] = [0; 4]; bad_split(a[..], 1); }\n",
            encoding="utf-8",
        )
        for slv in v15_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v15_sub_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v15)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 1 and j_v["ok"] is False and j_v["summary"]["counterexamples"] >= 1, (slv, j_v)

        # V15.3 (S-024): Zero-TCB Template Houdini automatic loop invariant synthesis (ZERO manual `invariant`!)
        v15_houdini = tdp / "v15_houdini.k"
        v15_houdini.write_text(
            "fn count_pos(xs: const i64[:]) -> i64\n"
            "    requires xs.len <= 1000\n"
            "    ensures bounded: 0 <= result && result <= xs.len\n"
            "{\n"
            "    var cnt: i64 = 0;\n"
            "    for i in 0..xs.len {\n"
            "        if xs[i] > 0 { cnt += 1; }\n"
            "    }\n"
            "    return cnt;\n"
            "}\n"
            "fn auto_fill(xs: i64[:], v: i64)\n"
            "    requires xs.len <= 1000\n"
            "    ensures filled: forall(k in 0..xs.len) xs[k] == v\n"
            "{\n"
            "    for i in 0..xs.len {\n"
            "        xs[i] = v;\n"
            "    }\n"
            "}\n"
            "fn main() {\n"
            "    var a: i64[3] = [-1, 5, 7];\n"
            "    let c = count_pos(a[..]);\n"
            "    auto_fill(a[..], 9);\n"
            "    print(c, \" \", a[0], \" \", a[2]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v15_h_run = run([str(exe), "run", str(v15_houdini)])
        assert r_v15_h_run.returncode == 0 and r_v15_h_run.stdout.decode().strip() == "2 9 9", (r_v15_h_run.stdout, r_v15_h_run.stderr)
        r_v15_h = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v15_houdini)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v15)
        j_v15_h = json.loads(r_v15_h.stdout)
        assert r_v15_h.returncode == 0 and j_v15_h["ok"] is True and j_v15_h["summary"]["smt_verified"] == 2, j_v15_h

        print("  [E2E PASS] V15 formal verification (nested structs + invariants, sub-slices xs[lo..hi] + distinct, Zero-TCB Houdini S-024) verified")

    print("[20/24] V16 formal verification: finite-float (S-025/S-026), --sarif, --proof-cert, and --dir...")
    import hashlib
    with tempfile.TemporaryDirectory(prefix="k_diff_v16_") as td:
        tdp = Path(td)
        env_v16 = dict(os.environ)
        env_v16["K_HOME"] = str(tdp / "khome")
        has_z3_v16 = shutil.which("z3") is not None

        # V16.1 / V17 (S-025/S-026): Finite-float contracts proved on BOTH --solver builtin AND --solver z3!
        v16_flt = tdp / "v16_float.k"
        v16_flt.write_text(
            "fn lerp(a: f64, b: f64, t: f64) -> f64\n"
            "    requires -1000.0 <= a && a <= 1000.0 && -1000.0 <= b && b <= 1000.0 && 0.0 <= t && t <= 1.0 && a <= b\n"
            "    ensures in_range: a <= result && result <= b\n"
            "{ return a + (b - a) * t; }\n"
            "fn safe_div_f64(a: f64, b: f64) -> f64\n"
            "    requires -1000.0 <= a && a <= 1000.0 && 1.0 <= b && b <= 1000.0\n"
            "    ensures bounded: -1000.0 <= result && result <= 1000.0\n"
            "{ return a / b; }\n"
            "fn main() { print(lerp(2.0, 10.0, 0.5), \" \", safe_div_f64(10.0, 2.0)); }\n",
            encoding="utf-8",
        )
        r_f_run = run([str(exe), "run", "--no-bce", str(v16_flt)])
        assert r_f_run.returncode == 0 and r_f_run.stdout.decode().strip() == "6.0 5.0", (r_f_run.stdout, r_f_run.stderr)
        v16_flt_unb = tdp / "v16_float_unbounded.k"
        v16_flt_unb.write_text(
            "fn bad_unbounded(x: f64) -> f64\n"
            "    ensures eq: result == x\n"
            "{ return x; }\n"
            "fn main() { let _ = bad_unbounded(1.0); }\n",
            encoding="utf-8",
        )
        v16_flt_div0 = tdp / "v16_float_div0.k"
        v16_flt_div0.write_text(
            "fn bad_div(a: f64, b: f64) -> f64\n"
            "    requires 0.0 <= a && a <= 10.0 && -1.0 <= b && b <= 1.0\n"
            "    ensures ok: result == a / b\n"
            "{ return a / b; }\n"
            "fn main() { let _ = bad_div(1.0, 1.0); }\n",
            encoding="utf-8",
        )
        for slv in (("builtin", "z3") if has_z3_v16 else ("builtin",)):
            r_f = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v16_flt)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
            j_f = json.loads(r_f.stdout)
            assert r_f.returncode == 0 and j_f["ok"] is True and j_f["summary"]["smt_verified"] == 2, (slv, j_f)
            # Negative S-025a: unguarded float param (missing finite bounds -> NaN/Inf risk) must fail closed Unknown!
            r_u = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v16_flt_unb)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
            j_u = json.loads(r_u.stdout)
            assert r_u.returncode == 1 and j_u["ok"] is False and j_u["summary"]["unknown"] >= 1, (slv, j_u)
            # Negative S-025b: float division by zero must be caught as Counterexample!
            r_d0 = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v16_flt_div0)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
            j_d0 = json.loads(r_d0.stdout)
            assert r_d0.returncode == 1 and j_d0["ok"] is False and j_d0["summary"]["counterexamples"] >= 1, (slv, j_d0)

        # V16.2 + V16.3: `--sarif` (SARIF 2.1.0) & `--proof-cert` (tamper-evident SHA-256 certificate)
        v16_ok = tdp / "v16_ok.k"
        v16_ok.write_text(
            "fn clamp_pos(x: i64, hi: i64) -> i64\n"
            "    requires 0 <= hi && hi <= 1000\n"
            "    ensures ok: 0 <= result && result <= hi\n"
            "{ if x < 0 { return 0; } if x > hi { return hi; } return x; }\n"
            "fn main() { print(clamp_pos(5, 10)); }\n",
            encoding="utf-8",
        )
        sarif_ok = tdp / "ok.sarif.json"
        cert_ok = tdp / "ok.cert.json"
        r_sc = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", "--sarif", str(sarif_ok), "--proof-cert", str(cert_ok), str(v16_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
        j_sc = json.loads(r_sc.stdout)
        assert r_sc.returncode == 0 and j_sc["ok"] is True and j_sc["summary"]["sarif_written"] == str(sarif_ok) and j_sc["summary"]["proof_cert_written"] == str(cert_ok), j_sc
        sarif_doc = json.loads(sarif_ok.read_text(encoding="utf-8"))
        assert sarif_doc["version"] == "2.1.0" and sarif_doc["runs"][0]["results"] == [], sarif_doc
        cert_raw = cert_ok.read_text(encoding="utf-8")
        cert_doc = json.loads(cert_raw)
        assert cert_doc["schema"] == "klang-proof-cert-v1" and len(cert_doc["certificate_sha256"]) == 64, cert_doc
        # Verify exact cryptographic binding of `payload` bytes -> `certificate_sha256`
        p_start = cert_raw.index('"payload":') + len('"payload":')
        p_end = cert_raw.rindex(',"certificate_sha256":')
        payload_bytes = cert_raw[p_start:p_end].encode("utf-8")
        assert hashlib.sha256(payload_bytes).hexdigest() == cert_doc["certificate_sha256"], cert_doc
        assert hashlib.sha256(payload_bytes + b" ").hexdigest() != cert_doc["certificate_sha256"]

        # Failing file: SARIF reports error finding, AND proof certificate MUST NOT be issued!
        v16_bad = tdp / "v16_bad.k"
        v16_bad.write_text(
            "fn bad_inc(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 100\n"
            "    ensures wrong: result > x + 1\n"
            "{ return x + 1; }\n"
            "fn main() { let _ = bad_inc(1); }\n",
            encoding="utf-8",
        )
        sarif_bad = tdp / "bad.sarif.json"
        cert_bad = tdp / "bad.cert.json"
        r_sb = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", "--sarif", str(sarif_bad), "--proof-cert", str(cert_bad), str(v16_bad)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
        assert r_sb.returncode == 1 and not cert_bad.exists(), (r_sb.stdout, cert_bad.exists())
        sarif_bdoc = json.loads(sarif_bad.read_text(encoding="utf-8"))
        assert sarif_bdoc["version"] == "2.1.0" and len(sarif_bdoc["runs"][0]["results"]) >= 1, sarif_bdoc
        assert sarif_bdoc["runs"][0]["results"][0]["ruleId"] == "K-VERIFY/counterexample", sarif_bdoc

        # V16.4: `--dir` batch directory verification (fail-closed)
        bdir = tdp / "batch_ok"
        bdir.mkdir()
        (bdir / "a.k").write_text(v16_ok.read_text(encoding="utf-8"), encoding="utf-8")
        (bdir / "b.k").write_text(
            "fn double_pos(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 1000\n"
            "    ensures ok: result == x + x && result >= 0\n"
            "{ return x + x; }\n"
            "fn main() { let _ = double_pos(3); }\n",
            encoding="utf-8",
        )
        r_dir_ok = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--dir", str(bdir)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
        assert r_dir_ok.returncode == 0, (r_dir_ok.stdout, r_dir_ok.stderr)
        (bdir / "c_bad.k").write_text(v16_bad.read_text(encoding="utf-8"), encoding="utf-8")
        r_dir_bad = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--dir", str(bdir)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v16)
        assert r_dir_bad.returncode == 1, (r_dir_bad.stdout, r_dir_bad.stderr)

        print("  [E2E PASS] V16 formal verification (S-025/S-026 finite-float, --sarif 2.1.0, --proof-cert SHA-256, --dir batch) verified")

    # 21. V17 Pure-K Zero-Dependency Builtin Finite-Float Prover (S-026)
    print("[21/24] V17 formal verification: pure-K builtin finite-float, McCormick envelopes, and float struct invariants...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v17_") as td:
        tdp = Path(td)
        env_v17 = dict(os.environ)
        env_v17["K_HOME"] = str(tdp / "khome")
        v17_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        v17_ok = tdp / "v17_float_ok.k"
        v17_ok.write_text(
            "struct AABB2 {\n"
            "    min_x: f64,\n"
            "    max_x: f64,\n"
            "    invariant ordered: -1000.0 <= min_x && min_x <= max_x && max_x <= 1000.0,\n"
            "}\n"
            "fn make_aabb(lo: f64, hi: f64) -> AABB2\n"
            "    requires -1000.0 <= lo && lo <= hi && lo <= 1000.0 && -1000.0 <= hi && hi <= 1000.0\n"
            "    ensures ok: result.min_x == lo && result.max_x == hi\n"
            "{ return AABB2 { min_x: lo, max_x: hi }; }\n"
            "fn lerp_clamped(a: f64, b: f64, t: f64) -> f64\n"
            "    requires -1000.0 <= a && a <= 1000.0 && -1000.0 <= b && b <= 1000.0 && a <= b && 0.0 <= t && t <= 1.0\n"
            "    ensures in_bounds: a <= result && result <= b\n"
            "{ return a + (b - a) * t; }\n"
            "fn half_sum(a: f64, b: f64) -> f64\n"
            "    requires -500.0 <= a && a <= 500.0 && -500.0 <= b && b <= 500.0\n"
            "    ensures exact: result == (a + b) / 2.0\n"
            "{ return (a + b) / 2.0; }\n"
            "fn aabb_width(b: AABB2) -> f64\n"
            "    ensures nonneg: result >= 0.0 && result <= 2000.0\n"
            "{ return b.max_x - b.min_x; }\n"
            "fn aabb_expand(b: AABB2, pad_x: f64) -> AABB2\n"
            "    requires 0.0 <= pad_x && pad_x <= 100.0 && b.min_x - pad_x >= -1000.0 && b.max_x + pad_x <= 1000.0\n"
            "    ensures wider: result.max_x - result.min_x >= b.max_x - b.min_x\n"
            "{ return AABB2 { min_x: b.min_x - pad_x, max_x: b.max_x + pad_x }; }\n"
            "fn main() {\n"
            "    let box0 = make_aabb(1.0, 5.0);\n"
            "    let box1 = aabb_expand(box0, 2.0);\n"
            "    print(lerp_clamped(2.0, 10.0, 0.25), \" \", half_sum(3.0, 7.0), \" \", aabb_width(box1));\n"
            "}\n",
            encoding="utf-8",
        )
        r_v17_run = run([str(exe), "run", "--no-bce", str(v17_ok)])
        assert r_v17_run.returncode == 0 and r_v17_run.stdout.decode().strip() == "4.0 5.0 8.0", (r_v17_run.stdout, r_v17_run.stderr)
        for slv in v17_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v17_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v17)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 5, (slv, j_v)
        print("  [E2E PASS] V17 pure-K zero-dependency builtin finite-float + float struct invariants verified")

    # 22. V18 Growable/Bounded Containers, Fixed-Array Struct Fields & SoA Struct Slices (S-027)
    print("[22/24] V18 formal verification: T[>..]/T[..N] containers, struct array fields, and SoA struct slices...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v18_") as td:
        tdp = Path(td)
        env_v18 = dict(os.environ)
        env_v18["K_HOME"] = str(tdp / "khome")
        v18_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        v18_ok = tdp / "v18_ok.k"
        v18_ok.write_text(
            "struct Ring8 { data: i64[8], head: i64 }\n"
            "struct Point { x: i64, y: i64, invariant nonneg: x >= 0 && y >= 0, }\n"
            "fn push_two(buf: i64[>..]&)\n"
            "    requires buf.len <= 100\n"
            "    ensures grew: buf.len == old(buf.len) + 2\n"
            "{ buf.push(10); buf.push(20); }\n"
            "fn limited_push_pop(buf: i64[..8]&)\n"
            "    requires buf.len <= 6\n"
            "    ensures same: buf.len == old(buf.len)\n"
            "{ buf.push(1); buf.push(2); buf.pop_n(2); }\n"
            "fn ring_set_get(r: Ring8&, idx: i64, v: i64) -> i64\n"
            "    requires 0 <= idx && idx < 8 && -100 <= v && v <= 100\n"
            "    ensures exact: result == v\n"
            "{ r.data[idx] = v; return r.data[idx]; }\n"
            "fn bump_point(pts: Point[:], idx: i64) -> i64\n"
            "    requires 0 <= idx && idx < pts.len && pts[idx].x <= 1000\n"
            "    ensures nonneg: result >= 1\n"
            "{ pts[idx].x = pts[idx].x + 1; return pts[idx].x; }\n"
            "fn main() {\n"
            "    var g: i64[>..] = []; push_two(g);\n"
            "    var b: i64[..8] = []; limited_push_pop(b);\n"
            "    var r = Ring8 { data: [0, 0, 0, 0, 0, 0, 0, 0], head: 0 };\n"
            "    let rv = ring_set_get(r, 3, 42);\n"
            "    var pts: Point[2] = [Point { x: 1, y: 2 }, Point { x: 3, y: 4 }];\n"
            "    let pv = bump_point(pts[..], 0);\n"
            "    print(g.len, \" \", b.len, \" \", rv, \" \", pv);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v18_run = run([str(exe), "run", str(v18_ok)])
        assert r_v18_run.returncode == 0 and r_v18_run.stdout.decode().strip() == "2 0 42 2", (r_v18_run.stdout, r_v18_run.stderr)
        for slv in v18_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v18_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v18)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 4, (slv, j_v)

        # V18 negative: bounded capacity overflow + ring array OOB caught as Counterexample
        v18_neg = tdp / "v18_neg.k"
        v18_neg.write_text(
            "struct Ring4 { data: i64[4], }\n"
            "fn bad_cap(buf: i64[..4]&)\n"
            "    requires buf.len <= 4\n"
            "    ensures grew: buf.len == old(buf.len) + 1\n"
            "{ buf.push(1); }\n"
            "fn bad_ring_oob(r: Ring4, idx: i64) -> i64\n"
            "    requires 0 <= idx && idx <= 4\n"
            "    ensures ok: result == r.data[idx]\n"
            "{ return r.data[idx]; }\n"
            "fn main() { var b: i64[..4] = []; bad_cap(b); let r = Ring4 { data: [1, 2, 3, 4] }; let _ = bad_ring_oob(r, 0); }\n",
            encoding="utf-8",
        )
        for slv in v18_solvers:
            r_vn = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(v18_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v18)
            j_vn = json.loads(r_vn.stdout)
            assert r_vn.returncode == 1 and j_vn["ok"] is False and j_vn["summary"]["counterexamples"] == 2, (slv, j_vn)
        print("  [E2E PASS] V18 growable/bounded containers, fixed-array struct fields, and SoA struct slices verified")

    # 23. V19 While-Loop Houdini, Variable Shifts, Bitwise Range Axioms & 64-Var Builtin Prover (S-028)
    print("[23/24] V19 formal verification: while-Houdini, variable shifts/bitwise, struct eq, and 64-var capacity...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v19_") as td:
        tdp = Path(td)
        env_v19 = dict(os.environ)
        env_v19["K_HOME"] = str(tdp / "khome")
        v19_ok = tdp / "v19_ok.k"
        v19_ok.write_text(
            "struct Pair { a: i64, b: i64 }\n"
            "fn while_houdini_transfer(a0: i64, b0: i64) -> i64\n"
            "    requires 0 <= a0 && a0 <= 100 && 0 <= b0 && b0 <= 100\n"
            "    ensures conserved: result == a0 + b0\n"
            "{\n"
            "    var a = a0; var b = b0;\n"
            "    while a > 0 { a -= 1; b += 1; }\n"
            "    return b;\n"
            "}\n"
            "fn var_shift_and_bits(x: i64, y: i64, k: i64) -> i64\n"
            "    requires 0 <= x && x <= 1000 && 0 <= y && y <= 500 && 0 <= k && k < 8\n"
            "    ensures bounded: 0 <= result && result <= 500\n"
            "{ return (x & y) >> k; }\n"
            "fn xor_self_zero(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 1000\n"
            "    ensures zero: result == 0\n"
            "{ return x ^ x; }\n"
            "fn struct_eq_refl(p: Pair) -> bool\n"
            "    requires 0 <= p.a && p.a <= 100 && 0 <= p.b && p.b <= 100\n"
            "    ensures same: result == true\n"
            "{ let q = Pair { a: p.a, b: p.b }; return p == q; }\n"
            "fn main() {\n"
            "    let p = Pair { a: 3, b: 4 };\n"
            "    print(while_houdini_transfer(7, 5), \" \", var_shift_and_bits(12, 10, 1), \" \", xor_self_zero(9), \" \", struct_eq_refl(p));\n"
            "}\n",
            encoding="utf-8",
        )
        r_v19_run = run([str(exe), "run", str(v19_ok)])
        assert r_v19_run.returncode == 0 and r_v19_run.stdout.decode().strip() == "12 4 0 true", (r_v19_run.stdout, r_v19_run.stderr)
        r_v19_bi = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v19_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v19)
        j_v19_bi = json.loads(r_v19_bi.stdout)
        assert r_v19_bi.returncode == 0 and j_v19_bi["ok"] is True and j_v19_bi["summary"]["smt_verified"] == 4, j_v19_bi

        # V19 negative: non-terminating while loop & negative shift count caught fail-closed
        v19_neg = tdp / "v19_neg.k"
        v19_neg.write_text(
            "fn nonterm_while(n: i64) -> i64\n"
            "    requires 0 <= n && n <= 10\n"
            "    ensures ok: result >= 0\n"
            "{ var x = n; while x >= 0 { x = x; } return x; }\n"
            "fn bad_shift(x: i64, k: i64) -> i64\n"
            "    requires 0 <= x && x <= 100 && -1 <= k && k < 8\n"
            "    ensures ok: result >= 0\n"
            "{ return x >> k; }\n"
            "fn main() { let _ = bad_shift(4, 1); if false { let _ = nonterm_while(1); } }\n",
            encoding="utf-8",
        )
        r_v19_neg = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v19_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v19)
        j_v19_neg = json.loads(r_v19_neg.stdout)
        assert r_v19_neg.returncode == 1 and j_v19_neg["ok"] is False and j_v19_neg["summary"]["counterexamples"] == 2, j_v19_neg
        print("  [E2E PASS] V19 while-Houdini, variable shifts/bitwise, composite struct eq, and negative fail-closed verified")

    # 24. V20 Offline Cryptographic `--verify-cert` & Reproducible `--emit-smt2` Audit Export (S-029/S-030)
    print("[24/28] V20 formal verification: offline --verify-cert and reproducible --emit-smt2 audit export...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v20_") as td:
        tdp = Path(td)
        env_v20 = dict(os.environ)
        env_v20["K_HOME"] = str(tdp / "khome")
        v20_src = tdp / "v20_audit.k"
        v20_src.write_text(
            "fn clamp_u(x: i64, hi: i64) -> i64\n"
            "    requires 0 <= hi && hi <= 1000\n"
            "    ensures ok: 0 <= result && result <= hi\n"
            "{ if x < 0 { return 0; } if x > hi { return hi; } return x; }\n"
            "fn main() { print(clamp_u(5, 10)); }\n",
            encoding="utf-8",
        )
        cert_path = tdp / "v20.cert.json"
        smt2_dir = tdp / "v20_smt2"
        r_emit = subprocess.run(
            [str(exe), "verify", "--solver", "builtin", "--no-cache", "--proof-cert", str(cert_path), "--emit-smt2", str(smt2_dir), "--json", str(v20_src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v20,
        )
        j_emit = json.loads(r_emit.stdout)
        smt2_files = sorted(smt2_dir.glob("*.smt2"))
        assert r_emit.returncode == 0 and j_emit["ok"] is True and cert_path.exists() and len(smt2_files) >= 1 and j_emit["summary"]["smt2_emitted"] >= 1, (j_emit, smt2_files)
        # Offline verification succeeds with zero solver invocation
        r_chk_ok = subprocess.run([str(exe), "verify", "--verify-cert", str(cert_path), "--json", str(v20_src)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v20)
        j_chk_ok = json.loads(r_chk_ok.stdout)
        assert r_chk_ok.returncode == 0 and j_chk_ok["ok"] is True and j_chk_ok["cert_verified"] is True, j_chk_ok
        # Tampered certificate JSON MUST fail closed
        bad_cert = tdp / "v20_bad.cert.json"
        bad_cert.write_text(cert_path.read_text(encoding="utf-8").replace('"smt_verified":1', '"smt_verified":2'), encoding="utf-8")
        r_chk_bad = subprocess.run([str(exe), "verify", "--verify-cert", str(bad_cert), "--json", str(v20_src)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v20)
        j_chk_bad = json.loads(r_chk_bad.stdout)
        assert r_chk_bad.returncode == 1 and j_chk_bad["ok"] is False and j_chk_bad["cert_verified"] is False, j_chk_bad
        # Tampered source file MUST fail closed
        bad_src = tdp / "v20_tampered.k"
        bad_src.write_text(v20_src.read_text(encoding="utf-8") + "\n// tampered\n", encoding="utf-8")
        r_chk_src = subprocess.run([str(exe), "verify", "--verify-cert", str(cert_path), "--json", str(bad_src)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v20)
        j_chk_src = json.loads(r_chk_src.stdout)
        assert r_chk_src.returncode == 1 and j_chk_src["ok"] is False and j_chk_src["cert_verified"] is False, j_chk_src
        # External audit: if z3 is on PATH, every emitted .smt2 script must independently reproduce
        # K_WITNESS -> sat, K_MUTANT -> sat, K_PROOF -> unsat!
        z3_on_path = shutil.which("z3")
        if z3_on_path:
            for sf in smt2_files:
                rz = subprocess.run([z3_on_path, str(sf)], capture_output=True, text=True, encoding="utf-8", errors="replace")
                assert "K_WITNESS\nsat\n" in rz.stdout and "K_MUTANT\nsat\n" in rz.stdout and "K_PROOF\nunsat\n" in rz.stdout, (sf, rz.stdout, rz.stderr)
        print("  [E2E PASS] V20 offline --verify-cert (valid + tamper/source-drift detection) and --emit-smt2 audit export verified")

    # 25. V21 Control-Flow & Mutation Completeness (`defer` LIFO, void early return, `guard`, value blocks, `++`/`--` on arrays/SoA/opt refs)
    print("[25/28] V21 formal verification: defer LIFO, void early return, guard, value blocks, and incdec/compound targets...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v21_") as td:
        tdp = Path(td)
        env_v21 = dict(os.environ)
        env_v21["K_HOME"] = str(tdp / "khome")
        v21_ok = tdp / "v21_ok.k"
        v21_ok.write_text(
            "struct Counter { val: i64 = 0, arr: i64[4] = [0; 4] }\n"
            "struct Pair { a: i64 = 0, b: i64 = 0 }\n"
            "fn void_early_ret(c: Counter&, flag: bool, flag2: bool)\n"
            "    requires 0 <= c.val && c.val <= 1000\n"
            "    ensures ok: c.val >= 0 && c.val <= 1010\n"
            "{\n"
            "    if flag {\n"
            "        if flag2 { c.val = 5; return; }\n"
            "        c.val += 1;\n"
            "    }\n"
            "    c.val += 2;\n"
            "}\n"
            "fn defer_lifo(c: Counter&, early: bool) -> i64\n"
            "    requires 0 <= c.val && c.val <= 100\n"
            "    ensures e_path: !early || (c.val == old(c.val) * 2 + 1 && result == old(c.val))\n"
            "    ensures n_path: early || (c.val == (old(c.val) + 10) * 2 + 1 && result == old(c.val) + 10)\n"
            "{\n"
            "    defer { c.val += 1; }\n"
            "    defer { c.val *= 2; }\n"
            "    if early { return c.val; }\n"
            "    c.val += 10;\n"
            "    return c.val;\n"
            "}\n"
            "fn guard_and_block(c: Counter&, x: i64) -> i64\n"
            "    requires 0 <= c.val && c.val <= 100 && -100 <= x && x <= 100\n"
            "    ensures ok: result >= -1\n"
            "{\n"
            "    guard x > 0 else { c.val = 0; return -1; }\n"
            "    c.val++;\n"
            "    let v = { var t = x; if t < 0 { t = -t; } t + 1 };\n"
            "    return v;\n"
            "}\n"
            "fn incdec_all(c: Counter&, ps: Pair[:], p: i64&?, idx: i64)\n"
            "    requires 0 <= idx && idx < 4 && ps.len == 4\n"
            "    requires 0 <= c.arr[idx] && c.arr[idx] <= 100 && 0 <= ps[idx].a && ps[idx].a <= 100\n"
            "    requires p == null || (0 <= p && p <= 100)\n"
            "    ensures fa_ok: c.arr[idx] == old(c.arr[idx]) + 2\n"
            "    ensures soa_ok: ps[idx].a == old(ps[idx].a) + 1\n"
            "    ensures opt_ok: p == null || p == old(p) + 1\n"
            "{\n"
            "    c.arr[idx]++;\n"
            "    c.arr[idx] += 1;\n"
            "    ps[idx].a++;\n"
            "    if p != null { p++; }\n"
            "}\n"
            "fn main() {\n"
            "    var c = Counter { val: 5 };\n"
            "    let r = defer_lifo(c, true);\n"
            "    var ps: Pair[4] = [Pair {}; 4];\n"
            "    var pv: i64 = 10;\n"
            "    incdec_all(c, ps[..], pv, 1);\n"
            "    print(r, \" \", c.val, \" \", c.arr[1], \" \", ps[1].a, \" \", pv);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v21_run = run([str(exe), "run", str(v21_ok)])
        assert r_v21_run.returncode == 0 and r_v21_run.stdout.decode().strip() == "5 11 2 1 11", (r_v21_run.stdout, r_v21_run.stderr)
        r_v21_bi = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v21_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v21)
        j_v21_bi = json.loads(r_v21_bi.stdout)
        assert r_v21_bi.returncode == 0 and j_v21_bi["ok"] is True and j_v21_bi["summary"]["smt_verified"] == 7, j_v21_bi
        v21_neg = tdp / "v21_neg.k"
        v21_neg.write_text(
            "struct C { v: i64 = 0 }\n"
            "fn bad_defer(c: C&) requires c.v == 5 ensures bad: c.v == 12 { defer { c.v += 1; } defer { c.v *= 2; } }\n"
            "fn main() { var c = C { v: 5 }; bad_defer(c); }\n",
            encoding="utf-8",
        )
        r_v21_neg = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v21_neg)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v21)
        j_v21_neg = json.loads(r_v21_neg.stdout)
        assert r_v21_neg.returncode == 1 and j_v21_neg["ok"] is False, j_v21_neg
        print("  [E2E PASS] V21 defer LIFO, void early return, guard, value blocks, and incdec targets verified")

    # 26. V22 Relational Quantifiers, Binary-Search Exact Absence, Swap Frame, and Sub-Slice/Struct Spec Fn (S-032)
    print("[26/28] V22 formal verification: 2-var nested quantifiers, exact binary-search absence, swap frame, and spec fn...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v22_") as td:
        tdp = Path(td)
        env_v22 = dict(os.environ)
        env_v22["K_HOME"] = str(tdp / "khome")
        v22_ok = tdp / "v22_ok.k"
        v22_ok.write_text(
            "struct Box2 { lo: i64 = 0, hi: i64 = 0 }\n"
            "spec fn box_span(b: Box2) -> i64 { return b.hi - b.lo; }\n"
            "spec fn head_pos(s: const i64[:]) -> bool { return s.len > 0 && s[0] > 0; }\n"
            "fn spec_subslice_struct(xs: const i64[:], b: Box2) -> i64\n"
            "    requires xs.len >= 4 && xs[1] > 0 && 0 <= b.lo && b.lo <= b.hi && b.hi <= 100\n"
            "    ensures ok: head_pos(xs[1..3]) && result == box_span(b) && result >= 0\n"
            "{ return b.hi - b.lo; }\n"
            "fn swap_frame(xs: i64[:], i: i64, j: i64)\n"
            "    requires 0 <= i && i < xs.len && 0 <= j && j < xs.len\n"
            "    ensures swapped: xs[i] == old(xs[j]) && xs[j] == old(xs[i])\n"
            "    ensures frame: forall(k in 0..xs.len) (k == i || k == j || xs[k] == old(xs[k]))\n"
            "{ let tmp = xs[i]; xs[i] = xs[j]; xs[j] = tmp; }\n"
            "fn bsearch_exact(xs: const i64[:], key: i64) -> i64\n"
            "    requires 0 <= xs.len && xs.len <= 1000000\n"
            "    requires forall(i in 0..xs.len) forall(j in i + 1..xs.len) xs[i] <= xs[j]\n"
            "    ensures bounds: result >= -1 && result < xs.len\n"
            "    ensures exact: (result >= 0 && xs[result] == key) || (result == -1 && forall(k in 0..xs.len) xs[k] != key)\n"
            "{\n"
            "    var lo: i64 = 0;\n"
            "    var hi: i64 = xs.len;\n"
            "    while lo < hi\n"
            "        invariant 0 <= lo && lo <= hi && hi <= xs.len\n"
            "        invariant forall(k in 0..lo) xs[k] < key\n"
            "        invariant forall(k in hi..xs.len) xs[k] > key\n"
            "        decreases hi - lo\n"
            "    {\n"
            "        let mid = lo + (hi - lo) / 2;\n"
            "        if xs[mid] == key { return mid; }\n"
            "        if xs[mid] < key { lo = mid + 1; } else { hi = mid; }\n"
            "    }\n"
            "    return -1;\n"
            "}\n"
            "fn main() {\n"
            "    var xs: i64[4] = [1, 3, 5, 7];\n"
            "    let f1 = bsearch_exact(xs[..], 5);\n"
            "    let f2 = bsearch_exact(xs[..], 4);\n"
            "    let sp = spec_subslice_struct(xs[..], Box2 { lo: 2, hi: 9 });\n"
            "    swap_frame(xs[..], 0, 3);\n"
            "    print(f1, \" \", f2, \" \", sp, \" \", xs[0], \" \", xs[3]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v22_run = run([str(exe), "run", str(v22_ok)])
        assert r_v22_run.returncode == 0 and r_v22_run.stdout.decode().strip() == "2 -1 7 7 1", (r_v22_run.stdout, r_v22_run.stderr)
        r_v22_bi = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v22_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v22)
        j_v22_bi = json.loads(r_v22_bi.stdout)
        assert r_v22_bi.returncode == 0 and j_v22_bi["ok"] is True and j_v22_bi["summary"]["smt_verified"] == 5, j_v22_bi
        print("  [E2E PASS] V22 2-var nested sortedness, binary-search exact absence, swap frame, and spec fn verified")

    # 27. V23 Nonlinear Arith, Kalman Gain, Smoothstep SOS, Native min/max/abs/clamp, and Bitwise ~x (S-033)
    print("[27/28] V23 formal verification: scaled-ratio div, Kalman gain, smoothstep SOS, min/max/abs/clamp, and ~x...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v23_") as td:
        tdp = Path(td)
        env_v23 = dict(os.environ)
        env_v23["K_HOME"] = str(tdp / "khome")
        v23_ok = tdp / "v23_ok.k"
        v23_ok.write_text(
            "import std;\n"
            "fn pct_x100(part: i64, total: i64) -> i64\n"
            "    requires 0 <= part && part <= total && total >= 1 && total <= 1000000000\n"
            "    ensures pct_ok: 0 <= result && result <= 10000\n"
            "{ return (part * 10000) / total; }\n"
            "fn math_ops(a: i64, b: i64, x: i64) -> i64\n"
            "    requires -1000 <= a && a <= 1000 && -1000 <= b && b <= 1000 && -1000 <= x && x <= 1000\n"
            "    ensures bounded: 0 <= result && result <= 1000\n"
            "{ return abs(clamp(x, min(a, b), max(a, b))); }\n"
            "fn kalman_step(p: f64, r: f64) -> f64, f64\n"
            "    requires 0.0 <= p && p <= 1000.0 && 0.01 <= r && r <= 1000.0\n"
            "    ensures contract: 0.0 <= result_0 && result_0 <= 1.0 && 0.0 <= result_1 && result_1 <= p\n"
            "{ let k = p / (p + r); return k, (1.0 - k) * p; }\n"
            "fn smoothstep_u(t: f64) -> f64\n"
            "    requires 0.0 <= t && t <= 1.0\n"
            "    ensures unit: 0.0 <= result && result <= 1.0\n"
            "{ return (t * t) * (3.0 - 2.0 * t); }\n"
            "fn bitnot_mask(x: i64, m: i64) -> i64, i64\n"
            "    requires -1000 <= x && x <= 1000 && 0 <= m && m <= 255\n"
            "    ensures exact: result_0 == -x - 1 && 0 <= result_1 && result_1 <= m\n"
            "{ return ~x, x & m; }\n"
            "fn main() {\n"
            "    let _, pn = kalman_step(1.0, 1.0);\n"
            "    let bn, bm = bitnot_mask(5, 3);\n"
            "    print(pct_x100(3, 4), \" \", math_ops(-10, 20, -5), \" \", bn, \" \", bm, \" \", pn >= 0.0 && smoothstep_u(0.5) >= 0.0);\n"
            "}\n",
            encoding="utf-8",
        )
        r_v23_run = run([str(exe), "run", str(v23_ok)])
        assert r_v23_run.returncode == 0 and r_v23_run.stdout.decode().strip() == "7500 5 -6 1 true", (r_v23_run.stdout, r_v23_run.stderr)
        r_v23_bi = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(v23_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v23)
        j_v23_bi = json.loads(r_v23_bi.stdout)
        assert r_v23_bi.returncode == 0 and j_v23_bi["ok"] is True and j_v23_bi["summary"]["smt_verified"] == 5, j_v23_bi
        print("  [E2E PASS] V23 scaled-ratio div, Kalman gain, smoothstep SOS, min/max/abs/clamp, and ~x verified")

    # 28. V24 Differential `--cross-check`, Rich SARIF 2.1.0 Witness Traces, and `--stats` (S-034/S-035)
    print("[28/28] V24 formal verification: --cross-check, rich SARIF 2.1.0 witness traces, and --stats...")
    with tempfile.TemporaryDirectory(prefix="k_diff_v24_") as td:
        tdp = Path(td)
        env_v24 = dict(os.environ)
        env_v24["K_HOME"] = str(tdp / "khome")
        v24_ok = tdp / "v24_ok.k"
        v24_ok.write_text(
            "fn add_nonneg(a: i64, b: i64) -> i64\n"
            "    requires 0 <= a && a <= 100 && 0 <= b && b <= 100\n"
            "    ensures ok: result >= a && result >= b\n"
            "{ return a + b; }\n"
            "fn main() { print(add_nonneg(3, 4)); }\n",
            encoding="utf-8",
        )
        v24_bad = tdp / "v24_bad.k"
        v24_bad.write_text(
            "fn wrong_sub(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 10\n"
            "    ensures ok: result >= 0\n"
            "{ return x - 1; }\n"
            "fn main() { print(wrong_sub(1)); }\n",
            encoding="utf-8",
        )
        sarif_p = tdp / "v24.sarif"
        r_v24_bad = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--sarif", str(sarif_p), "--stats", "--json", str(v24_bad)],
                                   capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v24)
        j_v24_bad = json.loads(r_v24_bad.stdout)
        assert r_v24_bad.returncode == 1 and j_v24_bad["ok"] is False and j_v24_bad["summary"]["stats"]["total_obligations"] == 2, j_v24_bad
        s_doc = json.loads(sarif_p.read_text(encoding="utf-8"))
        assert len(s_doc["runs"][0]["tool"]["driver"]["rules"]) == 5 and len(s_doc["runs"][0]["results"]) == 1, s_doc
        assert "clauseExpr" in s_doc["runs"][0]["results"][0]["properties"], s_doc
        z3_on_path = shutil.which("z3")
        if z3_on_path:
            r_cc = subprocess.run([str(exe), "verify", "--cross-check", "--stats", "--no-cache", "--json", str(v24_ok)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v24)
            j_cc = json.loads(r_cc.stdout)
            assert r_cc.returncode == 0 and j_cc["ok"] is True and j_cc["summary"]["cross_checked"] == 1 and j_cc["summary"]["cross_disagreements"] == 0, j_cc
            r_cc_bad = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(v24_bad)],
                                      capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_v24)
            j_cc_bad = json.loads(r_cc_bad.stdout)
            assert r_cc_bad.returncode == 1 and j_cc_bad["ok"] is False and j_cc_bad["summary"]["counterexamples"] == 1, j_cc_bad
        print("  [E2E PASS] V24 --cross-check, rich SARIF 2.1.0 witness traces, and --stats verified")

    # 29. S-036 Symbolic Positive-Divisor Remainder Bounds (VN_MOD, builtin & z3)
    print("[29/29] S-036 formal verification: symbolic positive-divisor remainder bounds (VN_MOD)...")
    with tempfile.TemporaryDirectory(prefix="k_diff_s036_") as td:
        tdp = Path(td)
        env_s36 = dict(os.environ)
        env_s36["K_HOME"] = str(tdp / "khome")
        s36_ok = tdp / "s36_ok.k"
        s36_ok.write_text(
            "fn mod_bounds(a: i64, b: i64) -> i64\n"
            "    requires 0 <= a && a <= 1000000 && 1 <= b && b <= 1000\n"
            "    ensures in_range: 0 <= result && result < b && result <= a\n"
            "{ return a % b; }\n"
            "fn mod_small(a: i64, b: i64) -> i64\n"
            "    requires 0 <= a && a < b && b <= 1000\n"
            "    ensures exact_id: result == a\n"
            "{ return a % b; }\n"
            "fn mod_neq(a: i64, b: i64) -> i64\n"
            "    requires 0 <= a && a <= 1000 && 1 <= b && b <= 5\n"
            "    ensures not_nine: result != 9\n"
            "{ return a % b; }\n"
            "fn main() { print(mod_bounds(17, 5), \" \", mod_small(3, 7), \" \", mod_neq(14, 5)); }\n",
            encoding="utf-8",
        )
        r_s36_run = run([str(exe), "run", str(s36_ok)])
        assert r_s36_run.returncode == 0 and r_s36_run.stdout.decode().strip() == "2 3 4", (r_s36_run.stdout, r_s36_run.stderr)
        r_s36_bi = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(s36_ok)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s36)
        j_s36_bi = json.loads(r_s36_bi.stdout)
        assert r_s36_bi.returncode == 0 and j_s36_bi["ok"] is True and j_s36_bi["summary"]["smt_verified"] == 3, j_s36_bi
        # Under K's Euclidean `%` (`docs/k_spec.md`), `0 <= a % b < b` holds even when `a < 0`,
        # whereas `a % b <= a` fails when `a < 0` (e.g. `-1 % 3 == 2 > -1`).
        s36_neg_ok = tdp / "s36_neg_ok.k"
        s36_neg_ok.write_text(
            "fn mod_neg_euclid(a: i64, b: i64) -> i64\n"
            "    requires -10 <= a && a <= 10 && 1 <= b && b <= 5\n"
            "    ensures nonneg: 0 <= result && result < b\n"
            "{ return a % b; }\n"
            "fn main() { print(mod_neg_euclid(-1, 3)); }\n",
            encoding="utf-8",
        )
        r_s36_nok_run = run([str(exe), "run", str(s36_neg_ok)])
        assert r_s36_nok_run.returncode == 0 and r_s36_nok_run.stdout.decode().strip() == "2", r_s36_nok_run
        r_s36_nok = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(s36_neg_ok)],
                                   capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s36)
        j_s36_nok = json.loads(r_s36_nok.stdout)
        assert r_s36_nok.returncode == 0 and j_s36_nok["ok"] is True and j_s36_nok["summary"]["smt_verified"] == 1, j_s36_nok
        s36_bad = tdp / "s36_bad.k"
        s36_bad.write_text(
            "fn mod_neg_unsound(a: i64, b: i64) -> i64\n"
            "    requires -10 <= a && a <= 10 && 1 <= b && b <= 5\n"
            "    ensures le_a: result <= a\n"
            "{ return a % b; }\n"
            "fn main() { print(mod_neg_unsound(-1, 3)); }\n",
            encoding="utf-8",
        )
        r_s36_bad = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--json", str(s36_bad)],
                                   capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s36)
        j_s36_bad = json.loads(r_s36_bad.stdout)
        assert r_s36_bad.returncode == 1 and j_s36_bad["ok"] is False and j_s36_bad["summary"]["counterexamples"] == 1, j_s36_bad
        if shutil.which("z3"):
            r_s36_cc = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(s36_ok)],
                                      capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s36)
            j_s36_cc = json.loads(r_s36_cc.stdout)
            assert r_s36_cc.returncode == 0 and j_s36_cc["ok"] is True and j_s36_cc["summary"]["cross_checked"] == 3 and j_s36_cc["summary"]["cross_disagreements"] == 0, j_s36_cc
            r_s36_cc2 = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(s36_neg_ok)],
                                       capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s36)
            j_s36_cc2 = json.loads(r_s36_cc2.stdout)
            assert r_s36_cc2.returncode == 0 and j_s36_cc2["ok"] is True and j_s36_cc2["summary"]["cross_disagreements"] == 0, j_s36_cc2
        print("  [E2E PASS] S-036 symbolic positive-divisor remainder bounds (VN_MOD) verified on builtin & z3")

    # 30. S-037 Modular Lemmas (`proof fn` & inductive `recursive proof fn` + zero runtime overhead)
    print("[30/35] S-037 formal verification: proof fn lemmas, induction, weak-spec & runtime rejection...")
    with tempfile.TemporaryDirectory(prefix="k_diff_s037_") as td:
        tdp = Path(td)
        env_s37 = dict(os.environ)
        env_s37["K_HOME"] = str(tdp / "khome")
        s37_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        s37_ok = tdp / "s37_ok.k"
        s37_ok.write_text(
            "proof fn lemma_sq_nonneg(x: int)\n"
            "    ensures sq_ge0: x * x >= 0\n"
            "{\n"
            "    if x >= 0 { assert(x * x >= 0); } else { assert(x * x >= 0); }\n"
            "}\n"
            "recursive proof fn lemma_nat_add_ge(a: nat, b: nat)\n"
            "    decreases b\n"
            "    ensures sum_ge: a + b >= a\n"
            "{\n"
            "    if b > 0 { lemma_nat_add_ge(a, b - 1); }\n"
            "}\n"
            "fn add_with_lemmas(a: i64, b: i64) -> i64\n"
            "    requires a >= 0 && b >= 0 && a <= 1000 && b <= 1000\n"
            "    ensures ok: result >= a && result >= b\n"
            "{\n"
            "    ghost {\n"
            "        lemma_sq_nonneg(a);\n"
            "        lemma_nat_add_ge(a as nat, b as nat);\n"
            "    }\n"
            "    return a + b;\n"
            "}\n"
            "fn main() { print(add_with_lemmas(15, 27)); }\n",
            encoding="utf-8",
        )
        r_s37_run = run([str(exe), "run", str(s37_ok)])
        assert r_s37_run.returncode == 0 and r_s37_run.stdout.decode().strip() == "42", (r_s37_run.stdout, r_s37_run.stderr)
        for slv in s37_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s37_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s37)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 3, (slv, j_v)
        if has_z3:
            r_cc = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(s37_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s37)
            j_cc = json.loads(r_cc.stdout)
            assert r_cc.returncode == 0 and j_cc["summary"]["cross_checked"] == 3 and j_cc["summary"]["cross_disagreements"] == 0, j_cc

        # Negative 1: tautological `proof fn` fails closed as Weak-Spec
        s37_weak = tdp / "s37_weak.k"
        s37_weak.write_text("proof fn taut(x: int) ensures t: x == x {}\nfn main() {}\n", encoding="utf-8")
        for slv in s37_solvers:
            r_w = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s37_weak)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s37)
            j_w = json.loads(r_w.stdout)
            assert r_w.returncode == 1 and j_w["summary"]["weak_spec"] == 1, (slv, j_w)

        # Negative 2: calling `proof fn` from runtime code fails compilation
        s37_rt = tdp / "s37_rt.k"
        s37_rt.write_text("proof fn lem(x: int) ensures ok: x * x >= 0 {}\nfn main() { lem(3); }\n", encoding="utf-8")
        r_rt = subprocess.run([str(exe), "check", str(s37_rt)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s37)
        assert r_rt.returncode != 0 and "proof fn" in (r_rt.stdout + r_rt.stderr), (r_rt.returncode, r_rt.stderr)

        # Negative 3: missing `decreases` on `recursive proof fn` fails closed
        s37_nodec = tdp / "s37_nodec.k"
        s37_nodec.write_text(
            "recursive proof fn cycle_lem(n: nat)\n"
            "    ensures absurd: n < 0\n"
            "{ cycle_lem(n); }\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s37_solvers:
            r_nd = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s37_nodec)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s37)
            j_nd = json.loads(r_nd.stdout)
            assert r_nd.returncode == 1 and j_nd["ok"] is False, (slv, j_nd)
        print("  [E2E PASS] S-037 proof fn lemmas, induction, Weak-Spec & runtime rejection verified")

    # 31. S-038 Isolated `prove(P) by { ... }` + `opaque spec fn` + `reveal(f)` + `broadcast proof fn`/`broadcast use`
    print("[31/35] S-038 formal verification: prove(...) by isolation, opaque/reveal & broadcast use...")
    with tempfile.TemporaryDirectory(prefix="k_diff_s038_") as td:
        tdp = Path(td)
        env_s38 = dict(os.environ)
        env_s38["K_HOME"] = str(tdp / "khome")
        s38_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        s38_ok = tdp / "s38_ok.k"
        s38_ok.write_text(
            "opaque spec fn hidden_dbl(x: int) -> int { return x + x; }\n"
            "broadcast proof fn lemma_hidden_dbl_nonneg(x: int)\n"
            "    requires x >= 0\n"
            "    ensures dbl_ge0: hidden_dbl(x) >= 0\n"
            "{ reveal(hidden_dbl); }\n"
            "fn scoped_and_broadcast(a: i64, b: i64) -> i64\n"
            "    requires a >= 0 && b >= 0 && a <= 1000 && b <= 1000\n"
            "    ensures ok: result >= a && hidden_dbl(result) >= 0\n"
            "{\n"
            "    ghost {\n"
            "        prove(hidden_dbl(a) == (a as int) + (a as int)) by {\n"
            "            reveal(hidden_dbl);\n"
            "        }\n"
            "        broadcast use lemma_hidden_dbl_nonneg;\n"
            "    }\n"
            "    return a + b;\n"
            "}\n"
            "fn main() { print(scoped_and_broadcast(20, 22)); }\n",
            encoding="utf-8",
        )
        r_s38_run = run([str(exe), "run", str(s38_ok)])
        assert r_s38_run.returncode == 0 and r_s38_run.stdout.decode().strip() == "42", (r_s38_run.stdout, r_s38_run.stderr)
        for slv in s38_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s38_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s38)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 2, (slv, j_v)
        if has_z3:
            r_cc = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(s38_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s38)
            j_cc = json.loads(r_cc.stdout)
            assert r_cc.returncode == 0 and j_cc["summary"]["cross_checked"] == 2 and j_cc["summary"]["cross_disagreements"] == 0, j_cc

        # Negative 1: unrevealed `opaque spec fn` cannot expose its body
        s38_hidden = tdp / "s38_hidden.k"
        s38_hidden.write_text(
            "opaque spec fn secret(x: int) -> int { return x + x; }\n"
            "proof fn peek(x: int) ensures bad: secret(x) == x + x {}\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s38_solvers:
            r_h = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s38_hidden)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s38)
            j_h = json.loads(r_h.stdout)
            assert r_h.returncode == 1 and j_h["summary"]["counterexamples"] == 1, (slv, j_h)

        # Negative 2: `reveal` inside `prove(P) by { reveal(f); }` does NOT leak outside
        s38_leak = tdp / "s38_leak.k"
        s38_leak.write_text(
            "opaque spec fn secret(x: int) -> int { return x + x; }\n"
            "proof fn try_leak(x: int, y: int)\n"
            "    ensures leaked: secret(y) == y + y\n"
            "{\n"
            "    prove(secret(x) == x + x) by {\n"
            "        reveal(secret);\n"
            "    }\n"
            "}\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s38_solvers:
            r_l = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s38_leak)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s38)
            j_l = json.loads(r_l.stdout)
            assert r_l.returncode == 1 and j_l["summary"]["counterexamples"] == 1, (slv, j_l)
        print("  [E2E PASS] S-038 prove(...) by isolation, opaque/reveal & broadcast use verified")

    # 32. S-039 Unbounded Mathematical `int`/`nat` + `--freeze`/`--check-freeze` Spec-Modifier Locking
    print("[32/35] S-039 formal verification: unbounded int/nat, checked nat cast, runtime rejection & freeze lock...")
    with tempfile.TemporaryDirectory(prefix="k_diff_s039_") as td:
        tdp = Path(td)
        env_s39 = dict(os.environ)
        env_s39["K_HOME"] = str(tdp / "khome")
        s39_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        s39_ok = tdp / "s39_ok.k"
        s39_ok.write_text(
            "spec fn big_sum(a: int, b: int) -> int { return a + b; }\n"
            "proof fn no_overflow_math(a: i64, b: i64)\n"
            "    requires a >= 0 && b >= 0\n"
            "    ensures sum_ge: big_sum(a, b) >= (a as int) && ((a as int) + (b as int)) >= 0\n"
            "{}\n"
            "fn main() { print(42); }\n",
            encoding="utf-8",
        )
        for slv in s39_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s39_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s39)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 1, (slv, j_v)

        # Negative 1: unchecked negative `int as nat` cast fails closed on both solvers
        s39_bad_nat = tdp / "s39_bad_nat.k"
        s39_bad_nat.write_text(
            "proof fn bad_nat(x: int) ensures ok: (x as nat) >= 0 {}\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s39_solvers:
            r_bn = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s39_bad_nat)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s39)
            j_bn = json.loads(r_bn.stdout)
            assert r_bn.returncode == 1 and j_bn["summary"]["counterexamples"] == 1, (slv, j_bn)

        # Negative 2: runtime use of `int` or `nat` rejected at compile time
        for mty in ("int", "nat"):
            s39_rt = tdp / f"s39_rt_{mty}.k"
            s39_rt.write_text(f"fn bad_rt(x: {mty}) -> i64 {{ return 0; }}\nfn main() {{}}\n", encoding="utf-8")
            r_rt = subprocess.run([str(exe), "check", str(s39_rt)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s39)
            assert r_rt.returncode != 0, (mty, r_rt.returncode, r_rt.stderr)

        # Freeze lock detects modifier tampering (`opaque` removed or `proof` changed)
        s39_lock = tdp / "s39.lock"
        s39_frz = tdp / "s39_frz.k"
        s39_frz.write_text(
            "opaque spec fn f(x: int) -> int { return x + 1; }\n"
            "proof fn lem(x: int) ensures ok: f(x) == x + 1 { reveal(f); }\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        r_f1 = subprocess.run([str(exe), "verify", "--solver", "builtin", "--freeze", str(s39_lock), str(s39_frz)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s39)
        assert r_f1.returncode == 0, (r_f1.stdout, r_f1.stderr)
        r_f2 = subprocess.run([str(exe), "verify", "--solver", "builtin", "--check-freeze", str(s39_lock), str(s39_frz)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s39)
        assert r_f2.returncode == 0, (r_f2.stdout, r_f2.stderr)
        s39_frz.write_text(
            "spec fn f(x: int) -> int { return x + 1; }\n"
            "proof fn lem(x: int) ensures ok: f(x) == x + 1 {}\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        r_f3 = subprocess.run([str(exe), "verify", "--solver", "builtin", "--check-freeze", str(s39_lock), str(s39_frz)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s39)
        assert r_f3.returncode != 0, "freeze check must catch removal of opaque modifier"
        print("  [E2E PASS] S-039 unbounded int/nat, checked nat cast, runtime rejection & freeze lock verified")

    # 33. S-040/S-041 `prove(P) by(compute);` & `prove(P) by(bit_vector);`
    print("[33/35] S-040/S-041 formal verification: prove(...) by(compute) and by(bit_vector)...")
    with tempfile.TemporaryDirectory(prefix="k_diff_s040_") as td:
        tdp = Path(td)
        env_s40 = dict(os.environ)
        env_s40["K_HOME"] = str(tdp / "khome")
        s40_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        s40_ok = tdp / "s40_ok.k"
        s40_ok.write_text(
            "recursive spec fn fact(n: int) -> int {\n"
            "    if n <= 1 { return 1; }\n"
            "    return n * fact(n - 1);\n"
            "}\n"
            "proof fn fact_5_compute()\n"
            "    ensures ok: fact(5) == 120\n"
            "{\n"
            "    prove(fact(5) == 120) by(compute);\n"
            "}\n"
            "proof fn bv_identities(x: u32, y: u32)\n"
            "    ensures mask_bound: (x & 31) <= 31\n"
            "    ensures shift_bound: (x >> 24) <= 255\n"
            "{\n"
            "    prove(((x ^ y) ^ y) == x) by(bit_vector);\n"
            "    prove((~(x & y)) == ((~x) | (~y))) by(bit_vector);\n"
            "    prove((x & 31) <= 31) by(bit_vector);\n"
            "    prove((x >> 24) <= 255) by(bit_vector);\n"
            "}\n"
            "fn main() { print(120); }\n",
            encoding="utf-8",
        )
        for slv in s40_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s40_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s40)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 3, (slv, j_v)
        if has_z3:
            r_cc = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(s40_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s40)
            j_cc = json.loads(r_cc.stdout)
            assert r_cc.returncode == 0 and j_cc["summary"]["cross_checked"] == 3 and j_cc["summary"]["cross_disagreements"] == 0, j_cc

        # Negative 1: false by(compute) fails closed on both solvers
        s40_bad_c = tdp / "s40_bad_c.k"
        s40_bad_c.write_text(
            "recursive spec fn fact(n: int) -> int { if n <= 1 { return 1; } return n * fact(n - 1); }\n"
            "proof fn bad_c() ensures bad: fact(5) == 121 { prove(fact(5) == 121) by(compute); }\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s40_solvers:
            r_bc = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s40_bad_c)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s40)
            j_bc = json.loads(r_bc.stdout)
            assert r_bc.returncode == 1 and j_bc["ok"] is False, (slv, j_bc)

        # Negative 2: false by(bit_vector) fails closed with counterexample on both solvers
        s40_bad_bv = tdp / "s40_bad_bv.k"
        s40_bad_bv.write_text(
            "proof fn bad_bv(x: u8) ensures bad: (x & 31) <= 15 { prove((x & 31) <= 15) by(bit_vector); }\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s40_solvers:
            r_bb = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s40_bad_bv)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s40)
            j_bb = json.loads(r_bb.stdout)
            assert r_bb.returncode == 1 and j_bb["summary"]["counterexamples"] >= 1, (slv, j_bb)
        # Compare signed operands at a common width, and evaluate nested
        # integer comparisons as a whole even when the outer operands are bool.
        widths = tdp / "bv_widths.k"
        widths.write_text("""
const NEG_ONE: i16 = -1;
proof fn widen(x: i8) ensures wide: x == (x as i16) {
    prove(x == (x as i16)) by(bit_vector);
}
proof fn nested(b: bool) ensures whole: (b && (2 != 0)) == b {
    prove((b && (2 != 0)) == b) by(bit_vector);
}
fn main() {
    let x: i8 = -1;
    let b = true;
    print(x == (x as i16), " ", x != -1, " ", -1 != x, " ", x != NEG_ONE);
    print((b && (2 == 0)) == b, " ", (b && (2 != 0)) == b);
}
""", encoding="utf-8")
        verify_multi_backend(exe, widths, "true false false false\nfalse true")
        invalid = tdp / "bv_false.k"
        invalid.write_text("""
const NEG_ONE: i16 = -1;
proof fn right(x: i8) ensures bad: x != -1 { prove(x != -1) by(bit_vector); }
proof fn left(x: i8) ensures bad: -1 != x { prove(-1 != x) by(bit_vector); }
proof fn wider(x: i8) ensures bad: x != NEG_ONE { prove(x != NEG_ONE) by(bit_vector); }
proof fn inner(b: bool) ensures bad: (b && (2 == 0)) == b {
    prove((b && (2 == 0)) == b) by(bit_vector);
}
fn main() {}
""", encoding="utf-8")
        for src, good, bad in ((widths, 2, 0), (invalid, 0, 4)):
            for solver in s40_solvers:
                cmd = [str(exe), "verify", "--solver", solver, "--no-cache", "--json", str(src)]
                result = run_text(cmd, env=env_s40)
                report = json.loads(result.stdout)
                assert result.returncode == int(bad > 0) and report["ok"] == (bad == 0), report
                assert report["summary"]["smt_verified"] == good, report
                assert report["summary"]["counterexamples"] == bad, report
        # Partial bit-vector operations (/, %, signed MIN/-1, shifts) must prove
        # domain validity on every reachable evaluation path rather than letting
        # total SMT BV operations prove unsafe expressions.
        bv_unsafe = tdp / "bv_unsafe_ops.k"
        bv_unsafe.write_text("""
proof fn divzero(x: u8) ensures bad: x / x == x / x { prove(x / x == x / x) by(bit_vector); }
proof fn modzero(x: u8) ensures bad: x % x == x % x { prove(x % x == x % x) by(bit_vector); }
proof fn shiftbad(x: u8) ensures bad: x >> x == x >> x { prove(x >> x == x >> x) by(bit_vector); }
proof fn shlbad(x: u8) ensures bad: x << x == x << x { prove(x << x == x << x) by(bit_vector); }
proof fn shl_wide_const(x: u8) ensures bad: (x >> 8) == x { prove((x >> 8) == x) by(bit_vector); }
proof fn shl_neg(x: u8, n: i8) ensures bad: (x >> n) == (x >> n) { prove((x >> n) == (x >> n)) by(bit_vector); }
proof fn shl_trunc(x: u8, n: u32) ensures bad: (x << n) == (x << n) { prove((x << n) == (x << n)) by(bit_vector); }
proof fn signedbad(x: i8) ensures bad: x / -1 == x / -1 { prove(x / -1 == x / -1) by(bit_vector); }
proof fn signedmodbad(x: i8) ensures bad: x % -1 == 0 { prove(x % -1 == 0) by(bit_vector); }
proof fn divzero64(x: u64) ensures bad: x / x == x / x { prove(x / x == x / x) by(bit_vector); }
proof fn shiftbad64(x: u64) ensures bad: x >> x == x >> x { prove(x >> x == x >> x) by(bit_vector); }
proof fn signedbad64(x: i64) ensures bad: x / -1 == x / -1 { prove(x / -1 == x / -1) by(bit_vector); }
proof fn sc_and_bad(x: u8) ensures bad: (x == 0) && ((x / x) == 1) { prove((x == 0) && ((x / x) == 1)) by(bit_vector); }
proof fn sc_or_bad(x: u8) ensures bad: (x != 0) || ((x / x) == 1) { prove((x != 0) || ((x / x) == 1)) by(bit_vector); }
proof fn if_cond_bad(x: u8) ensures bad: (if (x / x) == 1 { 1 } else { 0 }) == 1 {
    prove((if (x / x) == 1 { 1 } else { 0 }) == 1) by(bit_vector);
}
fn main() {}
""", encoding="utf-8")
        bv_safe = tdp / "bv_safe_ops.k"
        bv_safe.write_text("""
proof fn div_or_zero(x: u8) ensures ok: (x == 0) || ((x / x) == 1) {
    prove((x == 0) || ((x / x) == 1)) by(bit_vector);
}
proof fn div_and_guard(x: u8) ensures ok: ((x != 0) && ((x / x) == 1)) || (x == 0) {
    prove(((x != 0) && ((x / x) == 1)) || (x == 0)) by(bit_vector);
}
proof fn div_if_guard(x: u8) ensures ok: (if x != 0 { x / x } else { 1 }) == 1 {
    prove((if x != 0 { x / x } else { 1 }) == 1) by(bit_vector);
}
proof fn dead_branch(x: u8) ensures ok: (if false { x / 0 } else { 42 }) == 42 {
    prove((if false { x / 0 } else { 42 }) == 42) by(bit_vector);
}
proof fn shift_guarded(x: u8, n: u8) ensures ok: (n >= 8) || ((x >> n) <= x) {
    prove((n >= 8) || ((x >> n) <= x)) by(bit_vector);
}
proof fn euclid_mod(x: i8) ensures ok: ((x % 3) >= 0) && ((x % 3) < 3) {
    prove(((x % 3) >= 0) && ((x % 3) < 3)) by(bit_vector);
}
fn div_zero_runtime(x: u8) -> u8 { x / x }
fn main() {
    let neg: i8 = -7;
    let sh: u8 = 8;
    let sh_n: u8 = 9;
    let sneg: i8 = -8;
    print(neg % 3, " ", neg % (-3), " ", (7 as i8) % (-3), " ", sh >> sh, " ", (5 as u8) << sh, " ", (5 as u8) >> sh_n, " ", sneg >> (-1));
}
""", encoding="utf-8")
        verify_multi_backend(exe, bv_safe, "2 2 1 8 5 2 -1")
        for src, good, bad in ((bv_safe, 6, 0), (bv_unsafe, 0, 15)):
            for solver in s40_solvers:
                cmd = [str(exe), "verify", "--solver", solver, "--no-cache", "--json", str(src)]
                result = run_text(cmd, env=env_s40)
                report = json.loads(result.stdout)
                assert result.returncode == int(bad > 0) and report["ok"] == (bad == 0), (solver, src.name, report)
                assert report["summary"]["smt_verified"] == good, (solver, src.name, report)
                assert report["summary"]["counterexamples"] == bad, (solver, src.name, report)
                assert report["summary"]["unknown"] == 0, (solver, src.name, report)
        # Runtime division-by-zero must still abort across backends.
        bv_div0_run = tdp / "bv_div0_run.k"
        bv_div0_run.write_text("fn main() { var x: u8 = 0; print(x / x); }\n", encoding="utf-8")
        r_div0 = run_text([str(exe), "run", str(bv_div0_run)], env=env_s40)
        assert r_div0.returncode != 0 and "division by zero" in r_div0.stderr, r_div0

        # P0 soundness regressions: Euclidean `%` parity (main provers + by(compute) + runtime),
        # `proof fn` partial-op domain checks, and BV algebraic subexpression domain checks.
        euclid_src = tdp / "euclid_mod_parity.k"
        euclid_src.write_text("""
fn mod_neg_pos(x: i64) -> i64 requires x == -7 ensures result == 2 { return x % 3; }
fn mod_neg_neg(x: i64) -> i64 requires x == -7 ensures result == 2 { return x % -3; }
fn mod_pos_neg(x: i64) -> i64 requires x == 7 ensures result == 1 { return x % -3; }
fn mod_range(x: i64, d: i64) -> i64 requires d == 3 ensures result >= 0 && result < 3 { return x % d; }
proof fn mod_compute() ensures ok: ((-7 as i64) % 3) == 2 { prove(((-7 as i64) % 3) == 2) by(compute); }
fn main() { print((-7 as i64) % 3, " ", (-7 as i64) % (-3), " ", (7 as i64) % (-3)); }
""", encoding="utf-8")
        verify_multi_backend(exe, euclid_src, "2 2 1")
        for solver in s40_solvers:
            r_eu = run_text([str(exe), "verify", "--solver", solver, "--no-cache", "--json", str(euclid_src)], env=env_s40)
            rep_eu = json.loads(r_eu.stdout)
            assert r_eu.returncode == 0 and rep_eu["ok"], (solver, rep_eu)
            assert rep_eu["summary"]["smt_verified"] == 5 and rep_eu["summary"]["unknown"] == 0, (solver, rep_eu)

        p0_neg = tdp / "p0_verifier_neg.k"
        p0_neg.write_text("""
fn bad_trunc_mod(x: i64) -> i64 requires x == -7 ensures result == -1 { return x % 3; }
proof fn bad_proof_div0(x: i64) -> i64 ensures result == 0 { return x / 0; }
proof fn bad_bv_alg_sub(a: u32, x: u32)
    ensures ok: (((if x == 123456789 { a / 0 } else { a }) & 7) <= 7)
{
    prove((((if x == 123456789 { a / 0 } else { a }) & 7) <= 7)) by(bit_vector);
}
fn main() {}
""", encoding="utf-8")
        for solver in s40_solvers:
            r_pn = run_text([str(exe), "verify", "--solver", solver, "--no-cache", "--json", str(p0_neg)], env=env_s40)
            rep_pn = json.loads(r_pn.stdout)
            assert r_pn.returncode != 0 and not rep_pn["ok"], (solver, rep_pn)
            assert rep_pn["summary"]["smt_verified"] == 0, (solver, rep_pn)
            assert rep_pn["summary"]["counterexamples"] >= 2, (solver, rep_pn)

        print("  [E2E PASS] S-040/S-041 prove(...) by(compute) and by(bit_vector) verified")

    # 34. S-042 Specification Collections `Seq<T>` / `Map<K, V>` & `spec fn view` UFCS Refinement
    print("[34/35] S-042 formal verification: Seq<T>, Map<K, V> & spec fn view UFCS refinement...")
    with tempfile.TemporaryDirectory(prefix="k_diff_s042_") as td:
        tdp = Path(td)
        env_s42 = dict(os.environ)
        env_s42["K_HOME"] = str(tdp / "khome")
        s42_solvers = ("builtin", "z3") if has_z3 else ("builtin",)
        s42_ok = tdp / "s42_ok.k"
        s42_ok.write_text(
            "struct Counter { n: i64 = 0 }\n"
            "spec fn view(c: Counter) -> int { return c.n; }\n"
            "spec fn step_inc(c: Counter) -> Counter { return Counter { n: c.n + 1 }; }\n"
            "proof fn seq_map_view_ok(s: Seq<int>, m: Map<int, int>, c: Counter, k: int, v: int, other: int)\n"
            "    requires 0 <= c.n && c.n < 1000\n"
            "    ensures seq_ok: seq_len(seq_push(s, v)) == seq_len(s) + 1 && seq_get(seq_push(s, v), seq_len(s)) == v && seq_pop(seq_push(s, v)) == s\n"
            "    ensures map_ok: map_contains(map_put(m, k, v), k) && map_get(map_put(m, k, v), k) == v && !map_contains(map_remove(map_put(m, k, v), k), k)\n"
            "    ensures frame_ok: other == k || map_contains(map_put(m, k, v), other) == map_contains(m, other)\n"
            "    ensures view_ok: step_inc(c).view() == c.view() + 1\n"
            "{}\n"
            "fn main() { print(42); }\n",
            encoding="utf-8",
        )
        for slv in s42_solvers:
            r_v = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s42_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s42)
            j_v = json.loads(r_v.stdout)
            assert r_v.returncode == 0 and j_v["ok"] is True and j_v["summary"]["smt_verified"] == 4, (slv, j_v)
        if has_z3:
            r_cc = subprocess.run([str(exe), "verify", "--cross-check", "--no-cache", "--json", str(s42_ok)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s42)
            j_cc = json.loads(r_cc.stdout)
            assert r_cc.returncode == 0 and j_cc["summary"]["cross_checked"] == 4 and j_cc["summary"]["cross_disagreements"] == 0, j_cc

        # Negative 1: false Seq/Map claim fails closed on both solvers
        s42_bad = tdp / "s42_bad.k"
        s42_bad.write_text(
            "proof fn bad_map(m: Map<int, int>, k: int) ensures bad: map_contains(map_remove(m, k), k) {}\n"
            "fn main() {}\n",
            encoding="utf-8",
        )
        for slv in s42_solvers:
            r_b = subprocess.run([str(exe), "verify", "--solver", slv, "--no-cache", "--json", str(s42_bad)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s42)
            j_b = json.loads(r_b.stdout)
            assert r_b.returncode == 1 and j_b["summary"]["counterexamples"] == 1, (slv, j_b)

        # Negative 2: runtime use of Seq<int> or Map<int, int> rejected at compile time
        for sty in ("Seq<int>", "Map<int, int>"):
            s42_rt = tdp / f"s42_rt_{sty[:3]}.k"
            s42_rt.write_text(f"fn bad_rt(x: {sty}) -> i64 {{ return 0; }}\nfn main() {{}}\n", encoding="utf-8")
            r_rt = subprocess.run([str(exe), "check", str(s42_rt)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s42)
            assert r_rt.returncode != 0, (sty, r_rt.returncode, r_rt.stderr)
        print("  [E2E PASS] S-042 Seq<T>, Map<K, V> & spec fn view UFCS refinement verified")

    # 35. M2.3/M2.4 `k verify --profile`, LSP proof/spec hover & CodeLens, and fuzz corpus gate
    print("[35/35] M2.3/M2.4 verification profiler, LSP proof/spec hover/CodeLens & fuzz corpus gate...")
    with tempfile.TemporaryDirectory(prefix="k_diff_m23_") as td:
        tdp = Path(td)
        env_m23 = dict(os.environ)
        env_m23["K_HOME"] = str(tdp / "khome")
        prof_src = tdp / "prof.k"
        prof_src.write_text(
            "opaque spec fn hid(x: int) -> int { return x + 1; }\n"
            "broadcast proof fn lem_hid(x: int)\n"
            "    requires x >= 0\n"
            "    ensures pos: hid(x) >= 1\n"
            "{ reveal(hid); }\n"
            "fn main() { print(1); }\n",
            encoding="utf-8",
        )
        r_pj = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--profile", "--json", str(prof_src)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_m23)
        j_pj = json.loads(r_pj.stdout)
        assert r_pj.returncode == 0 and j_pj["ok"] is True, j_pj
        prof_obj = j_pj["summary"]["profile"]
        assert len(prof_obj["obligations"]) == 1 and prof_obj["obligations"][0]["elapsed_us"] >= 0, j_pj
        r_pt = subprocess.run([str(exe), "verify", "--solver", "builtin", "--no-cache", "--profile", str(prof_src)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_m23)
        assert r_pt.returncode == 0 and "profile:" in r_pt.stdout, (r_pt.stdout, r_pt.stderr)

        # LSP hover + CodeLens check for opaque spec fn & broadcast proof fn
        uri = prof_src.resolve().as_uri()
        msgs = b"".join([
            lsp_frame({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"processId": os.getpid(), "rootUri": tdp.resolve().as_uri(), "capabilities": {}, "initializationOptions": {"entryFiles": [str(prof_src)], "stdlib": ""}}}),
            lsp_frame({"jsonrpc": "2.0", "method": "initialized", "params": {}}),
            lsp_frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": uri, "languageId": "klang", "version": 1, "text": prof_src.read_text(encoding="utf-8")}}}),
            lsp_frame({"jsonrpc": "2.0", "id": 2, "method": "textDocument/codeLens", "params": {"textDocument": {"uri": uri}}}),
            lsp_frame({"jsonrpc": "2.0", "id": 3, "method": "textDocument/hover", "params": {"textDocument": {"uri": uri}, "position": {"line": 0, "character": 16}}}),
            lsp_frame({"jsonrpc": "2.0", "id": 4, "method": "shutdown", "params": None}),
            lsp_frame({"jsonrpc": "2.0", "method": "exit"}),
        ])
        r_lsp = subprocess.run([str(exe), "lsp"], input=msgs, capture_output=True, timeout=30)
        assert r_lsp.returncode == 0, r_lsp.stderr
        replies = {m["id"]: m for m in parse_lsp_frames(r_lsp.stdout) if "id" in m}
        lens_titles = [c["command"]["title"] for c in (replies[2].get("result") or []) if "command" in c]
        assert any("opaque spec" in t for t in lens_titles) and any("broadcast proof" in t for t in lens_titles), lens_titles
        hover_val = replies[3]["result"]["contents"]["value"]
        assert "opaque spec pure fn hid" in hover_val, hover_val

        # Run fuzz corpus regression gate
        r_fg = subprocess.run([sys.executable, str(ROOT / "test" / "fuzz_corpus_gate.py"), str(exe)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_fg.returncode == 0 and "fuzz_corpus_gate: OK" in r_fg.stdout, (r_fg.stdout, r_fg.stderr)
        print("  [E2E PASS] M2.3/M2.4 profiler, LSP verification badges & fuzz corpus gate verified")

    # 36. v1.3 Track 6: Pure-K native backend parity for fieldless enum ==, nested composite struct ==, and fixed root struct
    with tempfile.TemporaryDirectory(prefix="klang_v13_nat_") as td_nat:
        nat_src = Path(td_nat) / "v13_native_parity.k"
        nat_src.write_text(
            "enum Color { Red, Green, Blue }\n"
            "struct Inner { x: i32 = 0, c: Color = .Red }\n"
            "struct Outer { id: i64 = 0, a: Inner = Inner { .. }, b: Inner = Inner { .. } }\n"
            "root struct FixedCfg { port: i32 = 8080, active: bool = true }\n"
            "fn main() {\n"
            "    let c1: Color = .Green;\n"
            "    let c2: Color = .Green;\n"
            "    let c3: Color = .Blue;\n"
            "    var o1 = Outer { id: 7, a: Inner { x: 10, c: .Red }, b: Inner { x: 20, c: .Blue } };\n"
            "    var o2 = Outer { id: 7, a: Inner { x: 10, c: .Red }, b: Inner { x: 20, c: .Blue } };\n"
            "    var o3 = Outer { id: 7, a: Inner { x: 10, c: .Red }, b: Inner { x: 20, c: .Green } };\n"
            "    var cfg = FixedCfg { port: 9090, active: true };\n"
            "    print(if c1 == c2 { 1 } else { 0 });\n"
            "    print(if c1 != c3 { 1 } else { 0 });\n"
            "    print(if o1 == o2 { 1 } else { 0 });\n"
            "    print(if o1 != o3 && cfg.port == 9090 && cfg.active { 1 } else { 0 });\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(exe, nat_src, "1\n1\n1\n1", check_native=True)
        print("  [E2E PASS] v1.3 Track 6 native backend (enum ==, nested struct ==, fixed root struct) verified across all 5 backends")

    # 37. v1.4 Track 6: Native backend parity for payload enum ==, composite slice ==, errdefer+fails,
    #     AND cross-compiling Linux ARM64 ELF64 PIE (`--target aarch64-unknown-linux-gnu`)!
    with tempfile.TemporaryDirectory(prefix="klang_v14_nat_") as td_v14:
        v14_src = Path(td_v14) / "v14_native_parity.k"
        v14_src.write_text(
            "enum Val { Empty, Num { n: i64 = 0 }, Pair { a: i32 = 0, b: f64 = 0.0 } }\n"
            "struct Item { id: i32 = 0, v: Val = Val.Empty {} }\n"
            "enum CalcErr { Neg }\n"
            "fn run_errdefer(x: i64, log: i64&) -> i64 fails { CalcErr } {\n"
            "    errdefer { log += 100; }\n"
            "    if x < 0 { fail CalcErr.Neg; }\n"
            "    return x + 1;\n"
            "}\n"
            "fn main() {\n"
            "    let e1: Val = Val.Pair { a: 3, b: 1.5 };\n"
            "    let e2: Val = Val.Pair { a: 3, b: 1.5 };\n"
            "    let e3: Val = Val.Pair { a: 3, b: 2.5 };\n"
            "    let e4: Val = Val.Num { n: 3 };\n"
            "    let s1: Item[2] = [Item { id: 1, v: e1 }, Item { id: 2, v: e4 }];\n"
            "    let s2: Item[2] = [Item { id: 1, v: e2 }, Item { id: 2, v: Val.Num { n: 3 } }];\n"
            "    let s3: Item[2] = [Item { id: 1, v: e3 }, Item { id: 2, v: e4 }];\n"
            "    var log: i64 = 0;\n"
            "    let r_ok = run_errdefer(5, log) catch |_e| { -1 };\n"
            "    let r_bad = run_errdefer(-1, log) catch |_e| { -9 };\n"
            "    print(if e1 == e2 && e1 != e3 && e1 != e4 { 1 } else { 0 });\n"
            "    print(if s1[..] == s2[..] && s1[..] != s3[..] { 1 } else { 0 });\n"
            "    print(if r_ok == 6 && r_bad == -9 && log == 100 { 1 } else { 0 });\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(exe, v14_src, "1\n1\n1", check_native=True)
        # Cross-emit Linux ARM64 ELF64 PIE and validate ELF header (ET_DYN, EM_AARCH64=183, ld-linux-aarch64)
        elf_a64 = Path(td_v14) / "v14_linux_arm64"
        r_a64 = subprocess.run(
            [str(exe), "build", "--backend=native", "--target", "aarch64-unknown-linux-gnu", str(v14_src), "-o", str(elf_a64)],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        assert r_a64.returncode == 0 and elf_a64.exists(), f"Linux ARM64 ELF64 build failed:\n{r_a64.stdout}\n{r_a64.stderr}"
        raw_elf = elf_a64.read_bytes()
        assert raw_elf[:4] == b"\x7fELF" and raw_elf[4] == 2 and raw_elf[5] == 1, "bad ELF64 ident"
        e_type = int.from_bytes(raw_elf[16:18], "little")
        e_mach = int.from_bytes(raw_elf[18:20], "little")
        assert e_type == 3 and e_mach == 183, f"expected ET_DYN(3)+EM_AARCH64(183), got {e_type}/{e_mach}"
        assert b"/lib/ld-linux-aarch64.so.1\x00" in raw_elf, "missing AArch64 dynamic linker"
        print("  [E2E PASS] v1.4 Track 6 native backend (payload enum ==, composite slice ==, errdefer+fails, Linux ARM64 ELF64) verified")

    # 38. v1.5 Track 5 + Track 6: `readonly` struct/field + byte-slice `match` across all 5 backends (including native!)
    with tempfile.TemporaryDirectory(prefix="klang_v15_nat_") as td_v15:
        v15_src = Path(td_v15) / "v15_slice_match_readonly.k"
        v15_src.write_text(
            "readonly struct Tag { kind: i64 = 0, len: i64 = 0 }\n"
            "checkfree fn classify(buf: const u8[:]) -> Tag {\n"
            "    return match buf {\n"
            "        \"GET\", \"HEAD\" => Tag { kind: 1, len: buf.len },\n"
            "        \"PUT \", ..rest => Tag { kind: 2, len: rest.len },\n"
            "        [0x16, 0x03, ver, ..body] => Tag { kind: ver as i64, len: body.len },\n"
            "        ['O', 'K'] => Tag { kind: 200, len: 2 },\n"
            "        _ => Tag { kind: -1, len: 0 },\n"
            "    };\n"
            "}\n"
            "fn main() {\n"
            "    let a = classify(\"GET\");\n"
            "    let b = classify(\"PUT /v1\");\n"
            "    let raw: u8[5] = [0x16, 0x03, 0x04, 0xAA, 0xBB];\n"
            "    let c = classify(raw[..]);\n"
            "    let d = classify(\"OK\");\n"
            "    let e = classify(\"NOPE\");\n"
            "    print(if a.kind == 1 && a.len == 3 && b.kind == 2 && b.len == 3 { 1 } else { 0 });\n"
            "    print(if c.kind == 4 && c.len == 2 && d.kind == 200 && e.kind == -1 { 1 } else { 0 });\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(exe, v15_src, "1\n1", check_native=True)
        print("  [E2E PASS] v1.5 Track 5+6 (readonly struct + checkfree byte-slice match) verified across all 5 backends")

    # 39. v1.6 Vibe-Native K: match guards & inclusive `..=` ranges + @derive(Default) (5 backends) + f"..." interpolation
    with tempfile.TemporaryDirectory(prefix="klang_v16_nat_") as td_v16:
        v16_nat = Path(td_v16) / "v16_match_guards_default.k"
        v16_nat.write_text(
            "@derive(Eq, Default)\n"
            "struct Cfg { port: i64 = 8080, retries: i64 = 3 }\n"
            "enum Res { Ok { v: i64 }, Err { c: i64 } }\n"
            "checkfree fn kind_of(b: u8) -> i64 {\n"
            "    return match b {\n"
            "        '0'..='9' => 1,\n"
            "        'a'..='z' => 2,\n"
            "        c if c == '_' || c == '-' => 3,\n"
            "        _ => 0,\n"
            "    };\n"
            "}\n"
            "fn score(r: Res) -> i64 {\n"
            "    return match r {\n"
            "        Ok x if x.v > 10 => 10,\n"
            "        Ok x if x.v >= 0 => x.v,\n"
            "        Ok _ => 0,\n"
            "        _ => -1,\n"
            "    };\n"
            "}\n"
            "fn main() {\n"
            "    let c = Cfg_default();\n"
            "    let ok1 = c.port == 8080 && c.retries == 3 && Cfg_eq(c, Cfg { port: 8080, retries: 3 });\n"
            "    let ok2 = kind_of('0') == 1 && kind_of('9') == 1 && kind_of('m') == 2 && kind_of('_') == 3 && kind_of('!') == 0;\n"
            "    let ok3 = score(Res.Ok { v: 25 }) == 10 && score(Res.Ok { v: 7 }) == 7 && score(Res.Err { c: 1 }) == -1;\n"
            "    print(if ok1 && ok2 && ok3 { 1 } else { 0 });\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(exe, v16_nat, "1", check_native=True)

        v16_fstr = Path(td_v16) / "v16_fstring.k"
        v16_fstr.write_text(
            "fn main() {\n"
            "    let who: const u8[:] = \"K\";\n"
            "    let x: i64 = 21;\n"
            "    let neg: i64 = -7;\n"
            "    let u: u64 = 9;\n"
            "    let b: bool = true;\n"
            "    let f: f64 = 2.5;\n"
            "    let s = f\"hi {who} {{v={x * 2}}} {neg} {u} {b} {f}\";\n"
            "    print(s);\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(exe, v16_fstr, "hi K {v=42} -7 9 true 2.5", check_native=True)
        print("  [E2E PASS] v1.6 (match guards/..= + @derive(Default) + f-string interpolation across all 5 backends) verified")

    # 40. Native backend parity: format(), resize(), pop_n(), and print() of arrays, structs & enums across all 5 backends
    with tempfile.TemporaryDirectory(prefix="klang_nat_parity_") as td_np:
        np_src = Path(td_np) / "native_parity.k"
        np_src.write_text(
            "struct Pt { x: i64, y: i64 }\n"
            "enum Shape { Unit, Circle { r: i64 }, Rect { w: i64, h: i64 } }\n"
            "fn main() {\n"
            "    var buf: u8[>..] = [];\n"
            "    format(buf, \"n=\", 42, \" ok=\", true, \" f=\", 2.5);\n"
            "    print(buf);\n"
            "    var g: i64[>..] = [];\n"
            "    g.resize(5, 7);\n"
            "    g[1] = 9;\n"
            "    g.resize(3);\n"
            "    g.pop_n(1);\n"
            "    var lim: i32[..4] = [1, 2];\n"
            "    lim.resize(4, 8);\n"
            "    lim.pop_n(1);\n"
            "    let fix: i64[3] = [10, 20, 30];\n"
            "    let sl: const i64[:] = fix[1..3];\n"
            "    print(g, \" \", lim, \" \", fix, \" \", sl);\n"
            "    let p = Pt { x: 3, y: 4 };\n"
            "    let s0 = Shape.Unit;\n"
            "    let s1 = Shape.Circle { r: 5 };\n"
            "    let s2 = Shape.Rect { w: 2, h: 6 };\n"
            "    print(p, \" \", s0, \" \", s1, \" \", s2);\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(
            exe,
            np_src,
            "n=42 ok=true f=2.5\n"
            "[7, 9] [1, 2, 8] [10, 20, 30] [20, 30]\n"
            "Pt { 3, 4 } Shape.Unit Circle { 5 } Rect { 2, 6 }",
            check_native=True,
        )
        print("  [E2E PASS] Native backend parity (format, resize, pop_n, array/struct/enum print across all 5 backends) verified")

    # 41. Native backend Wave 2 parity: elementwise struct ops, positional struct/variant inits, nested quoted print,
    #     .== / index_of / bytes_of, function-value F(...) calls, enum multi-dispatch, bit/math intrinsics & relref fail-closed
    with tempfile.TemporaryDirectory(prefix="klang_nat_wave2_") as td_nw2:
        nw2_src = Path(td_nw2) / "native_wave2.k"
        nw2_src.write_text(
            "import std;\n"
            "import math;\n"
            "struct Pt { x: f64, y: f64 }\n"
            "struct Player { name: u8[..16], pos: Pt }\n"
            "enum Shape { Dot, Circle { r: f64 }, Rect { w: f64, h: f64 } }\n"
            "fn label(c: Shape.Circle) -> const u8[:] { return \"circle\"; }\n"
            "fn label(r: Shape.Rect) -> const u8[:] { return \"rect\"; }\n"
            "fn label(d: Shape.Dot) -> const u8[:] { return \"other\"; }\n"
            "fn area(c: Shape.Circle) -> f64 { return c.r * c.r; }\n"
            "fn area(r: Shape.Rect) -> f64 { return r.w * r.h; }\n"
            "fn area(d: Shape.Dot) -> f64 { return 0.0; }\n"
            "fn each_item<T, F>(xs: const T[:]) { for x in xs { F(x); } }\n"
            "fn main() {\n"
            "    var p = Player { name: \"a\\\"b\", pos: Pt { 1.0, 2.0 } };\n"
            "    p.pos = p.pos + Pt { 0.5, 1.5 };\n"
            "    p.pos += Pt { 1.0, 0.5 };\n"
            "    let q = -p.pos * 2.0;\n"
            "    print(p, \" \", q);\n"
            "    let parts: const u8[:][3] = [\"hi\", \"x\\ty\", \"\"];\n"
            "    print(parts);\n"
            "    var xs: i64[>..] = [10, 20, 30];\n"
            "    var r .= xs[1];\n"
            "    print(xs.index_of(r), \" \", r .== xs[1], \" \", r .!= xs[0], \" \", xs.bytes_of().len);\n"
            "    var sum: i64 = 0;\n"
            "    each_item(xs[..]) { sum += it; };\n"
            "    let sh: Shape[3] = [Shape.Circle { 3.0 }, Shape.Rect { 2.0, 4.0 }, Shape.Dot];\n"
            "    print(sum, \" \", label(sh[0]), \":\", area(sh[0]), \" \", label(sh[1]), \":\", area(sh[1]), \" \", label(sh[2]), \":\", area(sh[2]));\n"
            "    print(clz(0), \" \", clz(16), \" \", ctz(0), \" \", ctz(24), \" \", popcount(0x55), \" \", sqrt(9.0), \" \", mul_add(2.0, 3.0, 4.0));\n"
            "    print(rotl(0x12345678 as u32, 8), \" \", rotr(0x12345678 as u32, 8), \" \", byte_swap(0x1234 as u16), \" \", byte_swap(0x12345678 as u32), \" \", bits_detail::f64_to_bits(1.0));\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(
            exe,
            nw2_src,
            "Player { \"a\\\"b\", Pt { 2.5, 4.0 } } Pt { -5.0, -8.0 }\n"
            "[\"hi\", \"x\\ty\", \"\"]\n"
            "1 true true 24\n"
            "60 circle:9.0 rect:8.0 other:0.0\n"
            "64 59 64 3 4 3.0 10.0\n"
            "878082066 2014458966 13330 2018915346 4607182418800017408",
            check_native=True,
        )
        # Fail-closed guard: relative references (&<u32>) must reject cleanly under --backend=native (no silent miscompile).
        rel_src = Path(td_nw2) / "relref_guard.k"
        rel_src.write_text(
            "struct N { v: i32, next: N&<u32>? }\n"
            "fn main() { var xs: N[>..] = []; xs.push(N { v: 1 }); print(xs[0].v); }\n",
            encoding="utf-8",
        )
        r_rel = subprocess.run([str(exe), "build", "--backend=native", str(rel_src), "-o", str(Path(td_nw2) / "rel_out")],
                               capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert r_rel.returncode != 0 and "relative references" in (r_rel.stdout + r_rel.stderr), (r_rel.returncode, r_rel.stdout, r_rel.stderr)
        print("  [E2E PASS] Native backend Wave 2 (struct arith, positional init, quoted print, .==/index_of/bytes_of, F-calls, enum dispatch, bit/math intrinsics & relref guard) verified across all 5 backends")

    # 42. Sprint 4 closure: (a) verifier cast soundness & contract-spec cast typing, (b) builtin signed/negative div/mod parity,
    #     (c) par-for non-lossless cast race guard, (d) native backend custom format() hook in print/format/str & 08_bignum parity
    with tempfile.TemporaryDirectory(prefix="klang_sprint4_") as td_s4:
        td4 = Path(td_s4)
        has_z3_s4 = bool(shutil.which("z3") or Path("/opt/homebrew/bin/z3").exists())
        env_s4 = os.environ.copy()
        if Path("/opt/homebrew/bin").exists():
            env_s4["PATH"] = "/opt/homebrew/bin:" + env_s4.get("PATH", "")

        # 42a. Narrowing cast body abort MUST be caught even when ensures uses explicit `(result as i64)`;
        #      valid widening cast in ensures verifies; narrowing cast inside spec fails closed.
        cast_bad = td4 / "cast_bad.k"
        cast_bad.write_text(
            "fn f(x: i64) -> u8\n"
            "    requires 0 <= x && x <= 300\n"
            "    ensures bad: (result as i64) == x\n"
            "{ return x as u8; }\n"
            "fn main() { print(f(10)); }\n",
            encoding="utf-8",
        )
        cast_ok = td4 / "cast_ok.k"
        cast_ok.write_text(
            "fn f(x: i64) -> u8\n"
            "    requires 0 <= x && x <= 255\n"
            "    ensures ok: (result as i64) == x\n"
            "{ return x as u8; }\n"
            "fn main() { print(f(10)); }\n",
            encoding="utf-8",
        )
        cast_spec_bad = td4 / "cast_spec_bad.k"
        cast_spec_bad.write_text(
            "fn f(x: i64) -> i64\n"
            "    requires 0 <= x && x <= 300\n"
            "    ensures bad: (x as u8) == 0 || (x as u8) != 0\n"
            "{ return x; }\n"
            "fn main() { print(f(10)); }\n",
            encoding="utf-8",
        )
        solvers_s4 = ["builtin", "z3"] if has_z3_s4 else ["builtin"]
        for slv in solvers_s4:
            r_cb = subprocess.run([str(exe), "verify", "--no-cache", "--solver", slv, "--json", str(cast_bad)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s4)
            j_cb = json.loads(r_cb.stdout)
            assert r_cb.returncode == 1 and j_cb["summary"]["counterexamples"] == 1, (slv, j_cb)
            r_co = subprocess.run([str(exe), "verify", "--no-cache", "--solver", slv, "--json", str(cast_ok)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s4)
            j_co = json.loads(r_co.stdout)
            assert r_co.returncode == 0 and j_co["summary"]["smt_verified"] == 1, (slv, j_co)
            r_cs = subprocess.run([str(exe), "verify", "--no-cache", "--solver", slv, "--json", str(cast_spec_bad)],
                                  capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s4)
            j_cs = json.loads(r_cs.stdout)
            assert r_cs.returncode == 1 and j_cs["ok"] is False and j_cs["summary"]["unknown"] == 1, (slv, j_cs)

        # 42b. Signed & negative divisor truncating division / Euclidean modulo completeness on builtin (and cross-check with z3)
        neg_div_k = td4 / "neg_div_mod.k"
        neg_div_k.write_text(
            "fn nd1(a: i64, b: i64) -> i64 requires a == 7 && b == -2 ensures ok: result == -3 { return a / b; }\n"
            "fn nm1(a: i64, b: i64) -> i64 requires a == 7 && b == -2 ensures ok: result == 1 { return a % b; }\n"
            "fn nd2(a: i64, b: i64) -> i64 requires a == -7 && b == -2 ensures ok: result == 3 { return a / b; }\n"
            "fn nm2(a: i64, b: i64) -> i64 requires a == -7 && b == -2 ensures ok: result == 1 { return a % b; }\n"
            "fn cnd(a: i64) -> i64 requires 0 <= a && a <= 100 ensures ok: result <= 0 && result >= -50 { return a / -2; }\n"
            "fn snd(a: i64, b: i64) -> i64 requires 0 <= a && a <= 1000 && -100 <= b && b <= -1 ensures ok: result <= 0 && result >= -a { return a / b; }\n"
            "fn snm(a: i64, b: i64) -> i64 requires 0 <= a && a <= 1000 && -100 <= b && b <= -1 ensures ok: 0 <= result && result < -b && result <= a { return a % b; }\n"
            "fn main() { print(nd1(7, -2), nm1(7, -2), nd2(-7, -2), nm2(-7, -2), cnd(7), snd(10, -3), snm(10, -3)); }\n",
            encoding="utf-8",
        )
        verify_multi_backend(exe, neg_div_k, "-3131-3-31")
        v_args_s4 = [str(exe), "verify", "--no-cache", "--json", str(neg_div_k)]
        if has_z3_s4:
            v_args_s4.insert(3, "--cross-check")
        r_nd = subprocess.run(v_args_s4, capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s4)
        j_nd = json.loads(r_nd.stdout)
        assert r_nd.returncode == 0 and j_nd["ok"] is True and j_nd["summary"]["smt_verified"] == 7, j_nd

        # 42c. par for wrapping cast (`buf[i as! u8] = i`) MUST be rejected (non-injective race guard)
        pf_race = td4 / "pf_wrap_race.k"
        pf_race.write_text(
            "fn main() {\n"
            "    var buf: i64[256] = [0; 256];\n"
            "    par for i in 0..300 { buf[i as! u8] = i; }\n"
            "    print(buf[0]);\n"
            "}\n",
            encoding="utf-8",
        )
        r_pfr = subprocess.run([str(exe), "check", str(pf_race)], capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_s4)
        assert r_pfr.returncode != 0, f"expected par for wrapping cast race rejection:\n{r_pfr.stdout}\n{r_pfr.stderr}"

        # 42d. Native backend Wave 3: custom format(out, val) hooks in print(), format(), str() across all 5 backends
        cfmt_src = td4 / "custom_fmt_wave3.k"
        cfmt_src.write_text(
            "struct Pair { a: i64, b: i64 }\n"
            "fn format(out: u8[>..]&, p: Pair) { format(out, \"(\", p.a, \":\", p.b, \")\"); }\n"
            "fn format(out: u8[>..]&, xs: u32[>..]&) {\n"
            "    out.append(\"<\");\n"
            "    var i: i64 = 0;\n"
            "    while i < xs.len {\n"
            "        if i > 0 { out.append(\",\"); }\n"
            "        format(out, xs[i]);\n"
            "        i += 1;\n"
            "    }\n"
            "    out.append(\">\");\n"
            "}\n"
            "fn main() {\n"
            "    let p = Pair { a: 7, b: 9 };\n"
            "    let xs: u32[>..] = [10, 20, 30];\n"
            "    print(p);\n"
            "    print(\"p=\", p, \" xs=\", xs);\n"
            "    var buf: u8[>..] = [];\n"
            "    format(buf, \"F:\", p, \"/\", xs);\n"
            "    print(buf);\n"
            "    print(\"S:\", str(p), \"|\", str(xs));\n"
            "}\n",
            encoding="utf-8",
        )
        verify_multi_backend(
            exe,
            cfmt_src,
            "(7:9)\n"
            "p=(7:9) xs=<10,20,30>\n"
            "F:(7:9)/<10,20,30>\n"
            "S:(7:9)|<10,20,30>",
            check_native=True,
        )
        # Also verify samples/08_bignum.k native == C exact match on supported host targets!
        bignum_k = ROOT / "samples" / "08_bignum.k"
        if bignum_k.exists():
            _s4_ext = ".exe" if sys.platform == "win32" else ""
            bn_c = td4 / f"bn_c{_s4_ext}"
            bn_n = td4 / f"bn_n{_s4_ext}"
            assert subprocess.run([str(exe), "build", "--backend=c", str(bignum_k), "-o", str(bn_c)], capture_output=True, text=True, encoding="utf-8", errors="replace").returncode == 0
            r_bnn = subprocess.run([str(exe), "build", "--backend=native", str(bignum_k), "-o", str(bn_n)], capture_output=True, text=True, encoding="utf-8", errors="replace")
            assert r_bnn.returncode == 0, r_bnn.stderr
            o_bnc = subprocess.run([str(bn_c)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout
            o_bnn = subprocess.run([str(bn_n)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout
            assert o_bnc == o_bnn and "100! / 9900 == 98!: true" in o_bnn, (o_bnc, o_bnn)
        print("  [E2E PASS] Sprint 4 (verifier cast soundness, signed/neg div/mod parity, par-for cast race guard, native custom format() & 08_bignum) verified")

        # Include high bits, a non-contiguous constant mask and compound assignments.
        u64_src = td4 / "u64_bitops.k"
        u64_src.write_text("""
fn bitand_u64(x: u64, y: u64) -> u64 ensures result == (x & y) { return x & y; }
fn bitor_u64(x: u64, y: u64) -> u64 ensures result == (x | y) { return x | y; }
fn bitxor_u64(x: u64, y: u64) -> u64 ensures result == (x ^ y) { return x ^ y; }
fn bitnot_u64(x: u64) -> u64 ensures result == ~x { return ~x; }
fn shl_u64(x: u64, s: u64) -> u64
    requires x <= 100 && s < 4
    ensures result == (x << s)
{ return x << s; }
fn shr_u64(x: u64, s: u64) -> u64
    requires s < 64
    ensures result == (x >> s)
{ var a = x; a >>= s; return a; }
fn mix(x: u64, y: u64) -> u64
    ensures result == (((x & y) | x) ^ y)
{ var a = x; a &= y; a |= x; a ^= y; return a; }
fn mask(x: u64) -> u64 ensures result == (x & 42) { return x & 42; }
fn top(x: u64) -> u64 requires x <= 1 ensures result == (x << 63)
{ var a = x; a <<= 63; return a; }
fn main() {
    let a: u64 = 0xF0F0F0F0F0F0F0F0;
    let b: u64 = 0x0F0F0F0F12345678;
    print(bitand_u64(a, b)); print(bitor_u64(a, b)); print(bitxor_u64(a, b));
    print(bitnot_u64(a)); print(shl_u64(13, 2)); print(shr_u64(a, 63));
    print(mix(a, b)); print(mask(a)); print(top(1));
}
""", encoding="utf-8")
        a, b = 0xF0F0F0F0F0F0F0F0, 0x0F0F0F0F12345678
        expected = (a & b, a | b, a ^ b, ~a & ((1 << 64) - 1), 52, 1, a ^ b, a & 42, 1 << 63)
        verify_multi_backend(exe, u64_src, "\n".join(map(str, expected)))

        bad_u64 = td4 / "bad_u64.k"
        bad_u64.write_text("""
fn wrong_mask(x: u64, s: u64, t: u64) -> u64
    requires x == 0x8000000000000000 && s == 0 && t == 1
    ensures result == ((x & (0xffffffffffffffff >> s)) << t)
{ return (x & (0xffffffffffffffff >> s)) << t; }
fn high_lost(x: u64, y: u64) -> u64 requires x == 0x8000000000000000 && y == 1
    ensures result <= 9223372036854775807 { return x | y; }
fn wrong(x: u64) -> u64 requires x == 0x8000000000000000
    ensures result == (x & 0x8000000000000000) { return 0; }
fn invalid(x: u64, s: u64) -> u64 requires s == 64 ensures result == (x >> s) { return x >> s; }
fn overflow_shift(x: u64) -> u64 requires x == 2
    ensures result == (x << 63) { var a = x; a <<= 63; return a; }
fn main() {}
""", encoding="utf-8")
        for src, good, bad in ((u64_src, 9, 0), (bad_u64, 0, 5)):
            args = [str(exe), "verify", "--solver", "builtin", "--no-cache", "--timeout", "30000", "--json"]
            if has_z3_s4:
                args.append("--cross-check")
            result = run_text([*args, str(src)], env=env_s4)
            report = json.loads(result.stdout)
            summary = report["summary"]
            assert result.returncode == int(bool(bad)) and report["ok"] == (bad == 0), report
            assert summary["smt_verified"] == good and summary["counterexamples"] == bad, report
            assert summary["unknown"] == 0, report
            if has_z3_s4:
                assert summary["cross_checked"] == good + bad and summary["cross_disagreements"] == 0, report
                assert all("agree" in obligation["detail"] for fn in report["functions"]
                           for obligation in fn["obligations"] if obligation["kind"] == "ensures"), report

        print("  [E2E PASS] U64 bitwise and shift contracts, counterexamples and runtime parity")

        jit_thread_fixtures = (
            ROOT / "test" / "threads" / "thread_tls_channels.k",
            ROOT / "test" / "threads" / "thread_raw_tls.k",
            ROOT / "test" / "threads" / "thread_callback_stack.k",
            ROOT / "test" / "threads" / "thread_contained.k",
            ROOT / "test" / "threads" / "thread_cap.k",
            ROOT / "test" / "threads" / "queue_bounds.k",
            ROOT / "test" / "codegen" / "append_limited_queue.k",
            ROOT / "test" / "typing" / "const_types.k",
            ROOT / "test" / "syntax" / "namespaces.k",
            ROOT / "test" / "stdlib" / "stdlib_native_caps.k",
        )
        for fixture in jit_thread_fixtures:
            expected = (ROOT / "test" / "expected" / (fixture.stem + ".out")).read_text(encoding="utf-8")
            first_line = fixture.read_text(encoding="utf-8").splitlines()[0]
            defines = ["-D" + first_line.split()[-1]] if first_line.startswith("// runtime-define: ") else []
            for level in ("-O0", "-O2"):
                result = subprocess.run([str(exe), level, *defines, "--jit", str(fixture)],
                                        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
                assert result.returncode == 0 and result.stdout == expected, (
                    fixture.name, level, result.returncode, result.stdout, result.stderr
                )

        # An included C header can use host-backed TLS without SHF_TLS.
        tls_header = td4 / "external_tls.h"
        tls_program = td4 / "external_tls.k"
        tls_header.write_text("""
typedef struct { int64_t value; } State;
K_C_TLS(State, local_state)
K_C_TLS(int64_t, local_count)
static int64_t tick(int64_t n) {
    local_state()->value += n;
    return local_state()->value + ++*local_count();
}
""")
        tls_program.write_text("""
extern fn tick(n: i64) -> i64;
thread_fn run_tick() {
    assert(tick(20) == 21);
    assert(tick(20) == 42);
}
fn main() {
    print(tick(1));
    let a = thread_spawn(run_tick);
    let b = thread_spawn(run_tick);
    thread_wait(a);
    thread_wait(b);
    print(tick(1));
}
""")
        for level in ("-O0", "-O2"):
            cmd = [str(exe), level, "--include", str(tls_header), str(tls_program)]
            result = subprocess.run([cmd[0], "--jit", *cmd[1:]], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
            assert result.returncode == 0 and result.stdout == "2\n4\n", result
            binary = td4 / ("external_tls.exe" if sys.platform == "win32" else "external_tls")
            built = run_text([cmd[0], "build", "-o", str(binary), *cmd[1:]])
            assert built.returncode == 0, built
            result = subprocess.run([str(binary)], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=30)
            assert result.returncode == 0 and result.stdout == "2\n4\n", result

        # Both C TLS spellings and the runtime alias must isolate workers.
        for specifier in ("K_TLS", "_Thread_local", "__thread"):
            tls_header.write_text(f"static {specifier} int64_t value, count;\n"
                                  "static int64_t tick(int64_t n) { value += n; return value + ++count; }\n")
            result = run_text([str(exe), "--jit", "--include", str(tls_header), str(tls_program)])
            assert result.returncode == 0 and result.stdout == "2\n4\n", result

        # A blocked worker must neither hold up process exit nor run in unloaded code.
        parked = td4 / "parked.k"
        parked.write_text("""thread_fn park() { qput(true); qget<i64>(); }
fn main() { thread_spawn(park); print(qget<bool>()); }
""")
        result = subprocess.run([str(exe), "--jit", str(parked)], cwd=ROOT,
                                capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=30)
        assert result.returncode == 0 and result.stdout == "true\n", result
        # Neither exiting on a foreign stack nor returning with a detached
        # callback may unwind through the main thread's setjmp target.
        foreign = td4 / "foreign_exit.k"
        for body, finish, expected_code in (
            ('print("worker"); exit(23);', 'ffi::thread_join_raw(handle);', 23),
            ('qput(true); qget<i64>();', 'ffi::thread_detach_raw(handle); assert(qget<bool>()); print("worker"); exit(17);', 17),
        ):
            foreign.write_text(f"""
import ffi;
export raw "k_test_foreign_exit" fn foreign_exit(arg: u64) {{
    assert(arg == 42);
    {body}
}}
fn main() {{
    let handle = ffi::thread_spawn_raw(c_fn_ptr(foreign_exit), 42);
    assert(handle != 0);
    {finish}
}}
""")
            result = subprocess.run([str(exe), "--jit", str(foreign)], cwd=ROOT,
                                    capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=30)
            assert result.returncode == expected_code and result.stdout == "worker\n", result

        print("  [E2E PASS] TinyCC worker TLS, queues, abort containment and process exit")

    print("diff_backends.py: ALL E2E TESTS PASSED")


if __name__ == "__main__":
    main()
