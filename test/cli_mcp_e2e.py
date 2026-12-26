#!/usr/bin/env python3
"""E2E test suite for built-in pure-K `k mcp` stdio JSON-RPC server (v1.6)."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STDLIB = REPO / "stdlib"


class McpClient:
    def __init__(self, k_bin: Path, workspace: Path) -> None:
        self.proc = subprocess.Popen(
            [str(k_bin), "mcp", "--stdlib", str(STDLIB), "--workspace", str(workspace)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self._id = 0

    def send(self, method: str, params: dict | None = None, is_notif: bool = False) -> dict | None:
        msg: dict = {"jsonrpc": "2.0", "method": method}
        if not is_notif:
            self._id += 1
            msg["id"] = self._id
        if params is not None:
            msg["params"] = params
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()
        if is_notif:
            return None
        line = self.proc.stdout.readline()
        assert line, f"EOF waiting for response to {method}; stderr={self.proc.stderr.read()}"
        return json.loads(line)

    def call_tool(self, name: str, arguments: dict) -> tuple[str, bool]:
        resp = self.send("tools/call", {"name": name, "arguments": arguments})
        assert resp is not None and "result" in resp, f"tool {name} failed: {resp}"
        res = resp["result"]
        text = res["content"][0]["text"]
        return text, bool(res.get("isError", False))

    def close(self) -> None:
        try:
            self.send("shutdown")
        except Exception:
            pass
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=10)


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build" / "k").resolve()

    # 1. --probe
    pr = subprocess.run([str(k_bin), "mcp", "--probe"], capture_output=True, text=True, check=True)
    assert "k mcp 2025-03-26" in pr.stdout and "k_fix" in pr.stdout, pr.stdout

    with tempfile.TemporaryDirectory(prefix="k_mcp_e2e_") as td:
        ws = Path(td)
        app = ws / "app.k"
        app.write_text(
            "import std;\n"
            "import testing;\n\n"
            "pure fn inc(x: i64) -> i64\n"
            "    requires ok: 0 <= x && x < 100\n"
            "    ensures gt: result == x + 1\n"
            "{\n"
            "    return x + 1;\n"
            "}\n\n"
            "fn bad_spec(x: i64) -> i64\n"
            "    ensures impossible: result > 10\n"
            "{\n"
            "    return x;\n"
            "}\n\n"
            "fn main() {\n"
            "    print(inc(5));\n"
            "}\n",
            encoding="utf-8",
        )
        broken = ws / "broken.k"
        broken.write_text(
            "fn main() {\n"
            "    let count: i64 = 1;\n"
            "    count = 2;\n"
            "}\n",
            encoding="utf-8",
        )
        tfile = ws / "diff_test.k"
        tfile.write_text(
            "import testing;\n"
            "fn test_diff() {\n"
            "    testing::expect_eq_str(\"actual_val\", \"expected_val\");\n"
            "}\n",
            encoding="utf-8",
        )

        cli = McpClient(k_bin, ws)
        try:
            init = cli.send("initialize", {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "test", "version": "1.0"}})
            assert init and init["result"]["serverInfo"]["name"] == "klang-mcp", init
            cli.send("notifications/initialized", {}, is_notif=True)
            assert cli.send("ping")["result"] == {}

            tools = cli.send("tools/list")["result"]["tools"]
            names = {t["name"] for t in tools}
            expected_tools = {"k_api", "k_check", "k_fix", "k_verify", "k_ide", "k_query", "k_test", "k_claims", "k_format"}
            assert names == expected_tools, f"mismatch: {names}"

            # k_api
            txt, is_err = cli.call_tool("k_api", {"target": "app.k"})
            assert not is_err and "pure fn inc(" in txt, txt

            # k_check on broken.k -> immutable_binding + fix
            txt, is_err = cli.call_tool("k_check", {"target": "broken.k"})
            assert not is_err, txt
            diags = json.loads(txt)
            assert any(d.get("code") == "immutable_binding" and d.get("fixes") for d in diags), diags

            # k_fix dryRun then apply
            txt, _ = cli.call_tool("k_fix", {"target": "broken.k", "apply": False})
            fx_dry = json.loads(txt)
            assert fx_dry["dry_run"] is True and fx_dry["applied"] >= 1, fx_dry
            txt, _ = cli.call_tool("k_fix", {"target": "broken.k", "apply": True})
            fx_ap = json.loads(txt)
            assert fx_ap["dry_run"] is False and fx_ap["remaining_errors"] == 0, fx_ap
            assert "var count: i64 = 1;" in broken.read_text(encoding="utf-8")

            # k_verify on bad_spec -> Counterexample with repair "hint"
            txt, _ = cli.call_tool("k_verify", {"target": "app.k", "only": "bad_spec"})
            vj = json.loads(txt)
            assert vj["ok"] is False, vj
            obs = vj["functions"][0]["obligations"]
            assert any("hint" in ob and len(ob["hint"]) > 10 for ob in obs), obs

            # k_ide warm outline + hover + invalidation after edit
            txt1, err1 = cli.call_tool("k_ide", {"action": "outline", "target": "app.k"})
            assert not err1 and "inc" in txt1, txt1
            # Second call hits warm in-memory workspace
            txt2, err2 = cli.call_tool("k_ide", {"action": "def", "target": "app.k:18:11"})
            assert not err2 and "app.k" in txt2, txt2
            # Edit app.k on disk and confirm warm cache invalidates cleanly
            app.write_text(app.read_text(encoding="utf-8") + "\nfn added_after_edit() -> i64 { 99 }\n", encoding="utf-8")
            txt3, err3 = cli.call_tool("k_ide", {"action": "outline", "target": "app.k"})
            assert not err3 and "added_after_edit" in txt3, txt3

            # k_query + k_claims + k_format
            qtxt, qerr = cli.call_tool("k_query", {"subcmd": "list", "target": "app.k"})
            assert not qerr and "inc" in qtxt, qtxt
            ctxt, cerr = cli.call_tool("k_claims", {"target": "app.k", "only": "inc"})
            assert not cerr and "inc" in ctxt, ctxt
            ftxt, ferr = cli.call_tool("k_format", {"target": "app.k", "check": False})
            assert not ferr, ftxt

            # k_test on diff_test.k -> structured "diff" in JSON
            ttxt, _ = cli.call_tool("k_test", {"target": "diff_test.k"})
            tj = json.loads(ttxt)
            assert tj["failed"] == 1, tj
            c0 = tj["tests"][0]
            assert c0.get("diff", {}).get("expected") == "expected_val", c0
            assert c0.get("diff", {}).get("actual") == "actual_val", c0
        finally:
            cli.close()

    print("cli_mcp_e2e: ALL PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
