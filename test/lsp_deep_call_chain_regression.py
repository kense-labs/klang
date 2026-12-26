#!/usr/bin/env python3
"""Regression test for GitHub Issue #1: k lsp 2 GB data stack overflow in lsp_mark_clone.

Deeply nested call / UFCS builder chains (e.g. KGPUI widget trees) previously caused
O(2^D) duplicate visits in `lsp_mark_clone` because `NK_CALL` walked both `ci.val_args`
and `cd.args`/`n.a` without a per-node visited guard, exploding `g_lb_clones` past 2 GB.
"""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STDLIB = REPO / "stdlib"


def rpc(proc: subprocess.Popen, method: str, params, rid=None):
    msg = {"jsonrpc": "2.0", "method": method, "params": params}
    if rid is not None:
        msg["id"] = rid
    body = json.dumps(msg, ensure_ascii=False).encode("utf-8")
    proc.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body)
    proc.stdin.flush()
    while rid is not None:
        headers = {}
        while True:
            line = proc.stdout.readline()
            if not line or not line.strip():
                break
            k, v = line.split(b":", 1)
            headers[k.lower()] = v.strip()
        if not line:
            rc = proc.wait(timeout=5)
            err = proc.stderr.read().decode("utf-8", "replace")
            raise AssertionError(f"k lsp exited {rc} before reply to {method}: {err}")
        n = int(headers[b"content-length"])
        reply = json.loads(proc.stdout.read(n).decode("utf-8"))
        if reply.get("id") == rid:
            return reply["result"]
    return None


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build" / "k").resolve()
    with tempfile.TemporaryDirectory(prefix="klang_issue1_repro_") as td:
        root = Path(td).resolve()
        # 32-level fluent UFCS chain + nested call chain (2^32 visits without deduplication).
        ufcs_chain = "b" + ".step(1)" * 32
        nested_chain = "inc(" * 28 + "0" + ")" * 28
        src = (
            "enum Wrap<T> { Empty, Full { v: T } }\n"
            "enum Color { Red, Green, Blue }\n"
            "struct Box { v: i64 = 0 }\n"
            "fn step(b: Box, d: i64) -> Box { return Box { v: b.v + d }; }\n"
            "fn inc(x: i64) -> i64 { return x + 1; }\n"
            "fn build_ui() -> i64 {\n"
            "    let w1: Wrap<i64> = Wrap<i64>.Empty;\n"
            "    let w2: Wrap<u8> = Wrap<u8>.Empty;\n"
            "    let w3: Wrap<bool> = Wrap<bool>.Empty;\n"
            "    let c = Color.Blue;\n"
            "    let b = Box { v: 0 };\n"
            f"    let r1 = {ufcs_chain};\n"
            f"    let r2 = {nested_chain};\n"
            "    let _ = (w1, w2, w3, c);\n"
            "    return r1.v + r2;\n"
            "}\n"
            "fn main() {\n"
            "    let _ = build_ui();\n"
            "}\n"
        )
        main_k = root / "main.k"
        main_k.write_text(src, encoding="utf-8")
        doc = {"uri": main_k.as_uri()}

        proc = subprocess.Popen(
            [str(k_bin), "lsp", "--stdlib", str(STDLIB)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            rpc(
                proc,
                "initialize",
                {
                    "rootUri": root.as_uri(),
                    "processId": None,
                    "capabilities": {},
                    "initializationOptions": {"entryFiles": [str(main_k)]},
                },
                rid=1,
            )
            rpc(proc, "initialized", {})
            rpc(
                proc,
                "textDocument/didOpen",
                {"textDocument": {**doc, "languageId": "k", "version": 1, "text": src}},
            )
            syms = rpc(proc, "textDocument/documentSymbol", {"textDocument": doc}, rid=2)
            assert isinstance(syms, list) and len(syms) >= 6, f"expected >=6 symbols, got {syms}"
            # Verify hover on `Color.Blue` resolves to Color.Blue (not an EnumInstId out-of-bounds crash)
            hov = rpc(
                proc,
                "textDocument/hover",
                {"textDocument": doc, "position": {"line": 9, "character": 19}},
                rid=3,
            )
            assert hov and "Color.Blue" in str(hov), f"expected Color.Blue hover, got {hov}"
            rpc(proc, "shutdown", None, rid=4)
            rpc(proc, "exit", None)
            rc = proc.wait(timeout=10)
            assert rc == 0, f"expected clean exit 0, got {rc}"
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
    print("lsp_deep_call_chain_regression: PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
