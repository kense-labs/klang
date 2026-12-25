#!/usr/bin/env python3
"""E2E tests for v1.3 Track 1 (LSP @derive + refinements) & Track 3 (JSON fixes + LSP codeAction)."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def apply_1based_edit(text: str, line: int, col: int, end_line: int, end_col: int, repl: str) -> str:
    lines = text.splitlines(keepends=True)
    def offset_of(ln: int, cl: int) -> int:
        return sum(len(lines[i]) for i in range(ln - 1)) + (cl - 1)
    s = offset_of(line, col)
    e = offset_of(end_line, end_col)
    return text[:s] + repl + text[e:]


def send_lsp(proc, msg: dict) -> None:
    body = json.dumps(msg).encode("utf-8")
    header = f"Content-Length: {len(body)}\r\n\r\n".encode("ascii")
    proc.stdin.write(header + body)
    proc.stdin.flush()


def recv_lsp(proc) -> dict:
    headers = {}
    while True:
        line = proc.stdout.readline()
        if not line:
            raise RuntimeError("LSP EOF")
        s = line.decode("ascii").strip()
        if not s:
            break
        k, v = s.split(":", 1)
        headers[k.lower()] = v.strip()
    n = int(headers["content-length"])
    return json.loads(proc.stdout.read(n).decode("utf-8"))


def wait_response(proc, req_id: int):
    diags = []
    while True:
        msg = recv_lsp(proc)
        if msg.get("method") == "textDocument/publishDiagnostics":
            diags.append(msg["params"])
        if msg.get("id") == req_id:
            return msg, diags


def main() -> int:
    k_exe = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(prefix="klang_codeaction_") as td:
        tdir = Path(td)

        # 1. CLI `--diagnostics json` machine-applicable fix for `cap_missing`
        cap_src = (
            "import os;\n"
            "fn f() needs { Clock } {\n"
            "    let _ = file_exists(\"x\");\n"
            "}\n"
            "fn main() { f(); }\n"
        )
        cap_file = tdir / "cap_fix.k"
        cap_file.write_text(cap_src, encoding="utf-8")
        r = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(cap_file)],
                           capture_output=True, text=True)
        assert r.returncode != 0, f"expected cap_missing error, got rc=0"
        arr = json.loads(r.stdout)
        d0 = next(d for d in arr if d.get("code") == "cap_missing")
        assert d0.get("fixes"), f"missing fixes in cap_missing diag: {d0}"
        ed = d0["fixes"][0]["edits"][0]
        fixed_cap = apply_1based_edit(cap_src, ed["line"], ed["col"], ed["endLine"], ed["endCol"], ed["replacement"])
        cap_file.write_text(fixed_cap, encoding="utf-8")
        r2 = subprocess.run([str(k_exe), "check", str(cap_file)], capture_output=True, text=True)
        assert r2.returncode == 0, f"applying cap_missing JSON fix failed:\n{fixed_cap}\n{r2.stderr}"

        # 2. CLI `--diagnostics json` machine-applicable fix for `unhandled_failure` (`?` -> add fails clause)
        fail_src = (
            "enum MyErr { Bad }\n"
            "fn inner() -> i64 fails { MyErr } { return 1; }\n"
            "fn outer() -> i64 {\n"
            "    let v = inner()?;\n"
            "    return v;\n"
            "}\n"
            "fn main() { let _ = outer(); }\n"
        )
        fail_file = tdir / "fail_fix.k"
        fail_file.write_text(fail_src, encoding="utf-8")
        rf = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(fail_file)],
                            capture_output=True, text=True)
        assert rf.returncode != 0
        farr = json.loads(rf.stdout)
        fd0 = next(d for d in farr if d.get("code") == "unhandled_failure")
        assert fd0.get("fixes"), f"missing fixes in unhandled_failure diag: {fd0}"
        fed = fd0["fixes"][0]["edits"][0]
        assert "fails { MyErr }" in fed["replacement"], f"unexpected fails fix: {fed}"

        # 3. LSP: @derive produces 0 diagnostics + textDocument/codeAction returns Quick Fix for cap_missing
        derive_file = tdir / "derive_lsp.k"
        derive_src = (
            "import std;\n"
            "import json;\n"
            "@derive(Eq, Json, Debug, Hash)\n"
            "struct User { id: i64 = 0, name: u8[..32] = \"\" }\n"
            "fn main() {\n"
            "    var u = User { id: 1, name: \"Ada\" };\n"
            "    var out: u8[>..] = [];\n"
            "    let _ = User_to_json(u, out);\n"
            "    let _ = User_fmt(u, out);\n"
            "    let _ = User_hash(u);\n"
            "}\n"
        )
        derive_file.write_text(derive_src, encoding="utf-8")

        cap_lsp_file = tdir / "cap_lsp.k"
        cap_lsp_file.write_text(cap_src, encoding="utf-8")

        proc = subprocess.Popen(
            [str(k_exe), "lsp"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            send_lsp(proc, {
                "jsonrpc": "2.0", "id": 1, "method": "initialize",
                "params": {"rootUri": tdir.as_uri(), "capabilities": {}},
            })
            init_resp, _ = wait_response(proc, 1)
            assert init_resp["result"]["capabilities"].get("codeActionProvider") is True, init_resp
            send_lsp(proc, {"jsonrpc": "2.0", "method": "initialized", "params": {}})

            # Open @derive file -> hover on User_to_json must succeed and publish 0 errors
            d_uri = derive_file.as_uri()
            send_lsp(proc, {
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": {"textDocument": {"uri": d_uri, "languageId": "k", "version": 1, "text": derive_src}},
            })
            send_lsp(proc, {
                "jsonrpc": "2.0", "id": 2, "method": "textDocument/hover",
                "params": {"textDocument": {"uri": d_uri}, "position": {"line": 7, "character": 15}},
            })
            hov, diags = wait_response(proc, 2)
            for dp in diags:
                if dp.get("uri") == d_uri:
                    assert dp.get("diagnostics") == [], f"LSP false diagnostics on @derive: {dp}"
            assert hov.get("result") is not None, f"LSP hover missing on derived User_to_json: {hov}"

            # Open cap_missing file -> request textDocument/codeAction on line 2 (0-based)
            c_uri = cap_lsp_file.as_uri()
            send_lsp(proc, {
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": {"textDocument": {"uri": c_uri, "languageId": "k", "version": 1, "text": cap_src}},
            })
            send_lsp(proc, {
                "jsonrpc": "2.0", "id": 3, "method": "textDocument/codeAction",
                "params": {
                    "textDocument": {"uri": c_uri},
                    "range": {"start": {"line": 2, "character": 0}, "end": {"line": 2, "character": 30}},
                    "context": {"diagnostics": []},
                },
            })
            ca_resp, _ = wait_response(proc, 3)
            actions = ca_resp.get("result") or []
            assert len(actions) >= 1, f"expected LSP codeAction Quick Fix, got: {ca_resp}"
            assert actions[0]["kind"] == "quickfix"
            changes = actions[0]["edit"]["changes"][c_uri]
            assert len(changes) == 1 and "Fs" in changes[0]["newText"], f"unexpected LSP edit: {actions[0]}"

            send_lsp(proc, {"jsonrpc": "2.0", "id": 4, "method": "shutdown", "params": None})
            wait_response(proc, 4)
            send_lsp(proc, {"jsonrpc": "2.0", "method": "exit", "params": None})
            proc.wait(timeout=5)
        finally:
            if proc.poll() is None:
                proc.kill()

        # 4. Track 5: Native SMT verification of multi-error `fails`, payload errors & modular `?`
        #    (both positive proof AND negative counterexample rejection!)
        w37 = Path(__file__).resolve().parent / "stdlib" / "stdlib_wave37_verify_fails_modular_test.k"
        rv_ok = subprocess.run([str(k_exe), "verify", str(w37), "--solver", "builtin", "--no-cache", "--json"],
                               capture_output=True, text=True)
        assert rv_ok.returncode == 0, f"wave37 verify failed:\n{rv_ok.stdout}\n{rv_ok.stderr}"
        vdata = json.loads(rv_ok.stdout)
        assert vdata["summary"]["smt_verified"] == 2 and vdata["summary"]["unknown"] == 0, vdata

        neg_src = (
            "enum MathErr { DivZero }\n"
            "fn safe_div_n(a: i64, b: i64) -> i64 fails { MathErr }\n"
            "    requires nn: a >= 0 && b >= 0 && a <= 100\n"
            "    ensures ok: result >= 0 && result <= 100\n"
            "{ if b == 0 { fail MathErr.DivZero; } return a / b; }\n"
            "fn bad_caller(a: i64, b: i64) -> i64 fails { MathErr }\n"
            "    requires nn: a >= 0 && b >= 0 && a <= 100\n"
            "    ensures too_tight: result >= 5\n"
            "{ let q = safe_div_n(a, b)?; return q + 1; }\n"
            "fn main() { let _ = bad_caller(10, 2) catch |_e| { 0 }; }\n"
        )
        neg_file = tdir / "neg_modular_verify.k"
        neg_file.write_text(neg_src, encoding="utf-8")
        rv_bad = subprocess.run([str(k_exe), "verify", str(neg_file), "--solver", "builtin", "--no-cache", "--json"],
                                capture_output=True, text=True)
        assert rv_bad.returncode != 0, f"expected counterexample on bad_caller, got rc=0:\n{rv_bad.stdout}"
        bdata = json.loads(rv_bad.stdout)
        assert bdata["summary"]["counterexamples"] >= 1, f"expected counterexample in summary: {bdata}"

        # 5. Track 1: `@derive` fail-closed diagnostic on unsupported payload-enum field type
        bad_derive_file = tdir / "derive_unsupported_field.k"
        bad_derive_file.write_text(
            "enum PayloadErr { Code { n: i64 } }\n"
            "@derive(Eq, Json)\n"
            "struct BadDerived {\n"
            "    id: i64 = 0,\n"
            "    bad: PayloadErr = PayloadErr.Code { n: 0 },\n"
            "}\n"
            "fn main() { let _ = BadDerived {}; }\n",
            encoding="utf-8",
        )
        r_bd = subprocess.run([str(k_exe), "check", str(bad_derive_file)], capture_output=True, text=True)
        assert r_bd.returncode != 0 and "@derive does not support field type on 'bad'" in r_bd.stderr, (
            f"expected fail-closed @derive diagnostic, got rc={r_bd.returncode}\n{r_bd.stderr}"
        )

        # 6. v1.4 Track 5: machine-applicable quick fixes for `fail expr;` undeclared error & redundant `as T`
        fail_decl_src = (
            "enum ErrA { A }\n"
            "enum ErrB { B }\n"
            "fn bad_fail(flag: bool) -> i64 fails { ErrA } {\n"
            "    if flag { fail ErrB.B; }\n"
            "    return 1;\n"
            "}\n"
            "fn main() { let _ = bad_fail(false) catch |_e| { 0 }; }\n"
        )
        fail_decl_file = tdir / "fail_decl_fix.k"
        fail_decl_file.write_text(fail_decl_src, encoding="utf-8")
        r_fd = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(fail_decl_file)],
                              capture_output=True, text=True)
        assert r_fd.returncode != 0
        fd_arr = json.loads(r_fd.stdout)
        fd_diag = next(d for d in fd_arr if d.get("code") == "unhandled_failure")
        assert fd_diag.get("fixes"), f"missing fix on fail expr undeclared error: {fd_diag}"
        fd_ed = fd_diag["fixes"][0]["edits"][0]
        fixed_fail_decl = apply_1based_edit(
            fail_decl_src, fd_ed["line"], fd_ed["col"], fd_ed["endLine"], fd_ed["endCol"], fd_ed["replacement"]
        )
        fail_decl_file.write_text(fixed_fail_decl, encoding="utf-8")
        r_fd2 = subprocess.run([str(k_exe), "check", str(fail_decl_file)], capture_output=True, text=True)
        assert r_fd2.returncode == 0, f"applying fail_decl quick fix failed:\n{fixed_fail_decl}\n{r_fd2.stderr}"

        cast_src = (
            "fn main() {\n"
            "    let x: i64 = 7;\n"
            "    let y: i64 = x as i64;\n"
            "    assert(y == 7);\n"
            "}\n"
        )
        cast_file = tdir / "cast_fix.k"
        cast_file.write_text(cast_src, encoding="utf-8")
        r_cf = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(cast_file)],
                              capture_output=True, text=True)
        assert r_cf.returncode == 0
        cf_arr = json.loads(r_cf.stdout)
        cf_diag = next(d for d in cf_arr if "redundant `as i64`" in d.get("message", ""))
        assert cf_diag.get("fixes"), f"missing fix on redundant cast warning: {cf_diag}"
        cf_ed = cf_diag["fixes"][0]["edits"][0]
        fixed_cast = apply_1based_edit(
            cast_src, cf_ed["line"], cf_ed["col"], cf_ed["endLine"], cf_ed["endCol"], cf_ed["replacement"]
        )
        cast_file.write_text(fixed_cast, encoding="utf-8")
        r_cf2 = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(cast_file)],
                               capture_output=True, text=True)
        assert r_cf2.returncode == 0 and json.loads(r_cf2.stdout) == [], (
            f"applying redundant cast fix did not eliminate warning:\n{fixed_cast}\n{r_cf2.stdout}"
        )

        # 7. v1.4 Track 1 & 2: `--cross-check` (builtin+z3) parity on wave37 & wave38 when z3 is on PATH
        if shutil.which("z3"):
            w38 = Path(__file__).resolve().parent / "stdlib" / "stdlib_wave38_errdefer_fails_test.k"
            for wf in (w37, w38):
                rc_cc = subprocess.run(
                    [str(k_exe), "verify", str(wf), "--cross-check", "--no-cache", "--stats"],
                    capture_output=True, text=True,
                )
                assert rc_cc.returncode == 0 and "disagreements=0" in (rc_cc.stdout + rc_cc.stderr), (
                    f"--cross-check failed on {wf.name}:\n{rc_cc.stdout}\n{rc_cc.stderr}"
                )

    print("lsp_code_action_test ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
