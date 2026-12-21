"""Small checked workloads against the actual editor protocol servers."""
import argparse
from pathlib import Path
import os
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "test"), str(ROOT / "scripts")]
from dap_protocol import DapClient
from lsp_protocol import Client


class LspClient(Client):
    def __init__(self, command, root):
        self.p = subprocess.Popen(command, cwd=root, stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.seq = 0
        self.pending = []
        self.requests = []
        self.published = {}
        self.deadline = threading.Timer(45, self.p.kill)
        self.deadline.daemon = True
        self.deadline.start()

    def close(self):
        self.deadline.cancel()
        if self.p.poll() is None:
            self.p.kill()
        self.p.communicate(timeout=5)


def lsp(command, file, language, requests):
    root = file.parent.parent if language == "rust" else file.parent
    uri = file.as_uri()
    text = file.read_text(encoding="utf-8")
    line = next(i for i, row in enumerate(text.splitlines()) if "target(7)" in row)
    column = text.splitlines()[line].index("target(7)") + 1
    at = {"textDocument": {"uri": uri}, "position": {"line": line, "character": column}}
    client = LspClient(command, root)
    try:
        result = client.request("initialize", {
            "processId": os.getpid(), "rootUri": root.as_uri(),
            "workspaceFolders": [{"uri": root.as_uri(), "name": "module-perf"}],
            "capabilities": {},
            "initializationOptions": {"entryFiles": [str(file)], "checkOnSave": False},
        })
        assert result["capabilities"]["definitionProvider"]
        client.send("initialized", {}, request=False)
        client.send("textDocument/didOpen", {
            "textDocument": {"uri": uri, "languageId": language, "version": 1, "text": text},
        }, request=False)
        start = time.perf_counter()
        while True:
            definition = client.request("textDocument/definition", at, raw=True).get("result")
            if definition:
                break
            if time.perf_counter() - start > 35:
                raise RuntimeError("language server never resolved target")
            time.sleep(.025)
        for i in range(requests):
            if i % 2 == 0:
                result = client.request("textDocument/definition", at)
                direct = result[0] if isinstance(result, list) and result else result
                assert direct and (direct.get("uri") or direct.get("targetUri")) == uri, direct
            else:
                result = client.request("textDocument/hover", at)
                assert result and "target" in str(result), result
        client.request("shutdown", None)
        client.send("exit", request=False)
        assert client.p.wait(timeout=5) == 0
    finally:
        client.close()
    print(requests)


def dap(command, file, binary, requests):
    line = next(i for i, row in enumerate(file.read_text(encoding="utf-8").splitlines(), 1)
                if "PERF_STOP" in row)
    client = DapClient(command)
    client.deadline.cancel()
    client.deadline = threading.Timer(30, client.proc.kill)
    client.deadline.daemon = True
    client.deadline.start()
    try:
        result = client.request("initialize", {"adapterID": "lldb", "linesStartAt1": True,
                                               "columnsStartAt1": True, "pathFormat": "path"})
        assert result["success"], result
        launch = client.send("launch", {"program": str(binary), "cwd": str(file.parent),
                                        "disableASLR": False, "stopOnEntry": False})
        client.wait_event("initialized", launch)
        result = client.request("setBreakpoints", {"source": {"path": str(file)},
                                                 "breakpoints": [{"line": line}]})
        assert result["success"], result
        result = client.request("configurationDone", {})
        assert result["success"], result
        result = client.wait_response(launch, "launch")
        assert result["success"], result
        stop = client.wait_event("stopped")
        thread = stop["body"]["threadId"]
        for _ in range(requests):
            stack = client.request("stackTrace", {"threadId": thread, "levels": 1})
            assert stack["success"] and stack["body"]["stackFrames"], stack
            frame = stack["body"]["stackFrames"][0]
            assert "main" in frame["name"] and frame["line"] == line, frame
            scopes = client.request("scopes", {"frameId": frame["id"]})
            assert scopes["success"], scopes
            local = next(s for s in scopes["body"]["scopes"] if "local" in s["name"].lower())
            values = client.request("variables", {"variablesReference": local["variablesReference"]})
            assert values["success"] and any(v["name"] == "value" and "41" in v["value"]
                                             for v in values["body"]["variables"]), values
        # A source line can map to multiple breakpoint locations in a print expression.
        result = client.request("setBreakpoints", {"source": {"path": str(file)}, "breakpoints": []})
        assert result["success"], result
        result = client.request("continue", {"threadId": thread})
        assert result["success"], result
        exited = client.wait_for(
            lambda event: event.get("type") == "event" and event.get("event") in {"exited", "stopped"},
            "debuggee exit",
        )
        assert exited["event"] == "exited", exited
        assert exited["body"]["exitCode"] == 0, exited
    finally:
        client.close()
    print(requests * 3)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("mode", choices=("lsp", "dap"))
    ap.add_argument("source", type=Path)
    ap.add_argument("language_or_binary")
    ap.add_argument("count", type=int)
    ap.add_argument("command", nargs=argparse.REMAINDER)
    args = ap.parse_args()
    if args.mode == "lsp":
        lsp(args.command, args.source.resolve(), args.language_or_binary, args.count)
    else:
        dap(args.command, args.source.resolve(), Path(args.language_or_binary).resolve(), args.count)


if __name__ == "__main__":
    main()
