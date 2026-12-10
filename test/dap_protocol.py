"""End-to-end test for `k build --debug` debug maps and `k dap` (DAP proxy).

Verifies:
1. `<exe>.debug.json` and `--debug-map` generation (and absence in release).
2. Live `k dap` session against `lldb-dap` (when available via `k dap --probe`):
   - Direct `.k` launch with auto-build (`--debug`).
   - Multi-module breakpoints (`helper.k` + `main.k`).
   - K stack trace names (`helper::step_add`, `main`) with C glue hidden.
   - K locals & globals decoding (scalars, UTF-8 strings, slices, fixed/limited/
     resizable arrays, structs, unit + payload ADTs, optionals/refs, globals)
     without compiler temporaries (`t0`..).
   - Expandable struct/ADT/array children via `variables`.
   - K path and expression evaluation (`pt.x`, `dyn.len`, `dyn[1]`, `sh2.r`,
     `acc + delta`).
   - Clean `next` stepping and exit.
   - Automatic pause as an `"exception"` on a failing K bounds check, with
     `exceptionInfo` and K stack frame at the failing line.
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import threading


class DapClient:
    def __init__(self, cmd, env=None):
        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            env=env,
        )
        self.seq = 1
        self.pending = []
        self.deadline = threading.Timer(120, self.proc.kill)
        self.deadline.daemon = True
        self.deadline.start()

    def send(self, command, arguments=None):
        s = self.seq
        self.seq += 1
        msg = {"seq": s, "type": "request", "command": command}
        if arguments is not None:
            msg["arguments"] = arguments
        body = json.dumps(msg).encode("utf-8")
        hdr = f"Content-Length: {len(body)}\r\n\r\n".encode("ascii")
        self.proc.stdin.write(hdr + body)
        self.proc.stdin.flush()
        return s

    def recv(self):
        headers = {}
        while True:
            line = self.proc.stdout.readline()
            if not line:
                return None
            if line in (b"\r\n", b"\n"):
                break
            k, v = line.decode("ascii").split(":", 1)
            headers[k.strip().lower()] = v.strip()
        n = int(headers["content-length"])
        data = self.proc.stdout.read(n)
        if len(data) != n:
            return None
        return json.loads(data.decode("utf-8"))

    def request(self, command, arguments=None):
        return self.wait_response(self.send(command, arguments), command)

    def wait_response(self, seq, command):
        return self.wait_for(lambda msg: msg.get("type") == "response" and msg.get("request_seq") == seq,
                             command)

    def wait_event(self, event_name, launch_seq=None):
        def matches(msg):
            if launch_seq is not None and msg.get("request_seq") == launch_seq:
                assert msg.get("success"), f"launch failed: {msg}"
            return msg.get("type") == "event" and msg.get("event") == event_name

        return self.wait_for(matches, f"event {event_name}")

    def wait_for(self, matches, description):
        for i, msg in enumerate(self.pending):
            if matches(msg):
                return self.pending.pop(i)
        while True:
            msg = self.recv()
            if msg is None:
                err = self.proc.stderr.read().decode("utf-8", errors="replace")
                raise AssertionError(f"DAP EOF waiting for {description} (stderr: {err})")
            if matches(msg):
                return msg
            self.pending.append(msg)

    def close(self):
        try:
            self.request("disconnect", {"terminateDebuggee": True})
        except Exception:
            pass
        try:
            self.proc.stdin.close()
        except Exception:
            pass
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=5)
        finally:
            self.deadline.cancel()


def check_dap_protocol(exe, cc, base):
    exe = pathlib.Path(exe)
    base = pathlib.Path(base)

    # 0. Deterministic mock-backend DAP protocol & K watch evaluator suite.
    from dap_mock import run_mock_dap_suite
    run_mock_dap_suite(exe)

    # 1. Verify debug map generation (--debug-map and k build --debug).
    with tempfile.TemporaryDirectory(prefix="dap-test-") as td:
        tdp = pathlib.Path(td)
        helper_k = tdp / "helper.k"
        main_k = tdp / "main.k"
        helper_k.write_text(
            "namespace helper;\n"
            "fn step_add(acc: i32, delta: i32) -> i32 {\n"
            "    let sum = acc + delta;\n"
            "    sum\n"
            "}\n",
            encoding="utf-8",
        )
        main_k.write_text(
            "import helper;\n"
            "\n"
            "var counter: i32 = 41;\n"
            "const LABEL: u8[3] = \"hi!\";\n"
            "\n"
            "struct Pt { x: i32, y: i32 }\n"
            "enum Shape { Unit, Circle { r: i32 } }\n"
            "\n"
            "fn main() {\n"
            "    let pt = Pt { x: 10, y: 20 };\n"
            "    let msg: const u8[:] = \"hello K\";\n"
            "    let fixed: i32[3] = [1, 2, 3];\n"
            "    var lim: i32[..4] = [7, 8];\n"
            "    var dyn: i32[>..] = [100, 200];\n"
            "    var sbuf: u8[>..] = \"abc\";\n"
            "    let sh1: Shape = .Unit;\n"
            "    let sh2: Shape = .Circle { r: 9 };\n"
            "    let opt_some: const Pt? = pt;\n"
            "    let opt_none: const Pt? = null;\n"
            "    let ref_pt: const Pt& = pt;\n"
            "    let sl: i32[:] = dyn[..];\n"
            "    let idx: i64 = 1;\n"
            "    let flag = false;\n"
            "    let scale: f64 = 2.5;\n"
            "    counter += 1;\n"
            "    let res = helper::step_add(pt.x, pt.y);\n"
            "    let done = res + lim[0] + fixed[0] + sl[0] + sbuf.len as i32;\n"
            "    assert(done > 0 && msg.len == 7 && idx == 1 && !flag && scale > 2.0);\n"
            "}\n",
            encoding="utf-8",
        )

        # Standalone C + --debug-map check.
        out_c = tdp / "out.c"
        out_map = tdp / "out.debug.json"
        r = subprocess.run(
            [str(exe), "--debug", "--debug-map", str(out_map), "-o", str(out_c), str(main_k)],
            capture_output=True, text=True,
        )
        assert r.returncode == 0, f"debug C gen failed:\n{r.stdout}\n{r.stderr}"
        assert out_map.exists(), "expected --debug-map output file"
        dmap = json.loads(out_map.read_text(encoding="utf-8"))
        assert dmap["version"] == 1
        assert "main_g" in dmap["functions"], f"missing main_g in {list(dmap['functions'])}"
        assert any(fn["kname"] == "helper::step_add" for fn in dmap["functions"].values())
        assert any(g["kname"] == "counter" for g in dmap["globals"])

        # Release build must NOT emit .debug.json; debug build MUST emit <exe>.debug.json.
        if cc:
            rel_bin = tdp / ("rel_prog.exe" if os.name == "nt" else "rel_prog")
            r = subprocess.run(
                [str(exe), "build", "-o", str(rel_bin), str(main_k)],
                capture_output=True, text=True,
            )
            assert r.returncode == 0, f"release build failed:\n{r.stdout}\n{r.stderr}"
            assert not pathlib.Path(str(rel_bin) + ".debug.json").exists(), "release build should not emit debug map"

            dbg_bin = tdp / ("dbg_prog.exe" if os.name == "nt" else "dbg_prog")
            r = subprocess.run(
                [str(exe), "build", "--debug", "-o", str(dbg_bin), str(main_k)],
                capture_output=True, text=True,
            )
            assert r.returncode == 0, f"debug build failed:\n{r.stdout}\n{r.stderr}"
            assert pathlib.Path(str(dbg_bin) + ".debug.json").exists(), "debug build must emit <exe>.debug.json"

        # 2. Probe for lldb-dap; skip live DAP session cleanly if absent on this host.
        if os.environ.get("K_SKIP_LIVE_DAP") == "1":
            return False
        probe = subprocess.run([str(exe), "dap", "--probe"], capture_output=True, text=True)
        if not cc or probe.returncode != 0:
            return False

        # Keep K_HOME on the system temp volume so macOS debugserver never stalls
        # launching binaries located on external volumes.
        dap_env = dict(os.environ, K_HOME=str(tdp / "k_home"))

        # 3. Live Session 1: launch `.k` directly, breakpoints, locals, globals, children, evaluate, step.
        client = DapClient([str(exe), "dap"], env=dap_env)
        try:
            r_init = client.request("initialize", {
                "adapterID": "klang",
                "pathFormat": "path",
                "linesStartAt1": True,
                "columnsStartAt1": True,
            })
            assert r_init["success"], f"initialize failed: {r_init}"
            assert r_init["body"].get("supportsExceptionInfoRequest") is True

            launch_seq = client.send("launch", {
                "program": str(main_k),
                "stopOnEntry": False,
                "disableASLR": False,
            })
            client.wait_event("initialized", launch_seq)

            # Breakpoint in helper.k line 4 (`sum`) and main.k line 27 (`let done = ...`).
            r_bp1 = client.request("setBreakpoints", {
                "source": {"path": str(helper_k)},
                "breakpoints": [{"line": 4}],
            })
            assert r_bp1["success"] and r_bp1["body"]["breakpoints"][0]["verified"], f"bp1 failed: {r_bp1}"

            r_bp2 = client.request("setBreakpoints", {
                "source": {"path": str(main_k)},
                "breakpoints": [{"line": 27}],
            })
            assert r_bp2["success"] and r_bp2["body"]["breakpoints"][0]["verified"], f"bp2 failed: {r_bp2}"

            r_cd = client.request("configurationDone", {})
            assert r_cd["success"], f"configurationDone failed: {r_cd}"
            r_launch = client.wait_response(launch_seq, "launch")
            assert r_launch["success"], f"launch failed: {r_launch}"

            # Stop 1: inside helper::step_add at helper.k:4.
            ev = client.wait_event("stopped")
            assert ev["body"]["reason"] == "breakpoint", f"unexpected stop1: {ev}"
            tid = ev["body"]["threadId"]

            r_st = client.request("stackTrace", {"threadId": tid})
            assert r_st["success"]
            frames = r_st["body"]["stackFrames"]
            frame_names = [f["name"] for f in frames]
            assert frame_names == ["helper::step_add", "main"], f"unexpected stack frames: {frames}"
            assert frames[0]["line"] == 4
            assert frames[1]["line"] == 26

            # Frame 0 locals (helper::step_add).
            r_sc0 = client.request("scopes", {"frameId": frames[0]["id"]})
            assert r_sc0["success"]
            sc0 = {s["name"]: s["variablesReference"] for s in r_sc0["body"]["scopes"]}
            assert "Locals" in sc0 and "Globals" in sc0
            r_v0 = client.request("variables", {"variablesReference": sc0["Locals"]})
            v0 = {v["name"]: v for v in r_v0["body"]["variables"]}
            assert set(v0.keys()) == {"acc", "delta", "sum"}, f"unexpected frame0 locals: {v0}"
            assert v0["acc"]["value"] == "10"
            assert v0["delta"]["value"] == "20"
            assert v0["sum"]["value"] == "30"

            # Frame 0 expression evaluation fallback (`acc + delta`).
            r_ev_expr = client.request("evaluate", {
                "frameId": frames[0]["id"],
                "expression": "acc + delta",
                "context": "watch",
            })
            assert r_ev_expr["success"], f"eval acc+delta failed: {r_ev_expr}"
            assert "30" in r_ev_expr["body"]["result"], f"bad acc+delta: {r_ev_expr}"

            # Frame 1 locals (main) — rich K type decoding.
            r_sc1 = client.request("scopes", {"frameId": frames[1]["id"]})
            sc1 = {s["name"]: s["variablesReference"] for s in r_sc1["body"]["scopes"]}
            r_v1 = client.request("variables", {"variablesReference": sc1["Locals"]})
            v1 = {v["name"]: v for v in r_v1["body"]["variables"]}
            assert "res" not in v1, f"uninitialized `res` should be hidden at line 23: {v1}"
            assert not any(k.startswith("t") and k[1:].isdigit() for k in v1), f"temp leaked: {v1}"

            assert v1["pt"]["value"] == "Pt { x: 10, y: 20 }", f"pt={v1['pt']}"
            assert v1["msg"]["value"] == '"hello K"', f"msg={v1['msg']}"
            assert v1["fixed"]["value"] == "[1, 2, 3]", f"fixed={v1['fixed']}"
            assert v1["lim"]["value"] == "[7, 8]", f"lim={v1['lim']}"
            assert v1["dyn"]["value"] == "[100, 200]", f"dyn={v1['dyn']}"
            assert v1["sbuf"]["value"] == '"abc"', f"sbuf={v1['sbuf']}"
            assert v1["sh1"]["value"] == "Shape.Unit", f"sh1={v1['sh1']}"
            assert v1["sh2"]["value"] == "Shape.Circle { r: 9 }", f"sh2={v1['sh2']}"
            assert v1["opt_some"]["value"] == "Pt { x: 10, y: 20 }", f"opt_some={v1['opt_some']}"
            assert v1["opt_none"]["value"] == "null", f"opt_none={v1['opt_none']}"
            assert v1["ref_pt"]["value"] == "&Pt { x: 10, y: 20 }", f"ref_pt={v1['ref_pt']}"
            assert v1["sl"]["value"] == "[100, 200]", f"sl={v1['sl']}"

            # Expand struct (`pt`), ADT payload (`sh2`), and resizable array (`dyn`).
            r_pt_ch = client.request("variables", {"variablesReference": v1["pt"]["variablesReference"]})
            pt_ch = {v["name"]: v["value"] for v in r_pt_ch["body"]["variables"]}
            assert pt_ch == {"x": "10", "y": "20"}, f"pt children={pt_ch}"

            r_sh2_ch = client.request("variables", {"variablesReference": v1["sh2"]["variablesReference"]})
            sh2_ch = {v["name"]: v["value"] for v in r_sh2_ch["body"]["variables"]}
            assert sh2_ch == {"r": "9"}, f"sh2 children={sh2_ch}"

            r_dyn_ch = client.request("variables", {"variablesReference": v1["dyn"]["variablesReference"]})
            dyn_ch = {v["name"]: v["value"] for v in r_dyn_ch["body"]["variables"]}
            assert dyn_ch == {"[0]": "100", "[1]": "200"}, f"dyn children={dyn_ch}"

            # Globals scope.
            r_gl = client.request("variables", {"variablesReference": sc1["Globals"]})
            gl = {v["name"]: v["value"] for v in r_gl["body"]["variables"]}
            assert gl.get("counter") == "42", f"globals={gl}"
            assert gl.get("LABEL") == '"hi!"', f"globals={gl}"

            # K path and extended watch/hover expression evaluation on frame 1.
            for expr, expected in [
                ("pt.x", "10"),
                ("dyn.len", "2"),
                ("dyn[1]", "200"),
                ("sh2.r", "9"),
                ("counter", "42"),
                # Dynamic indexing (local vars & arithmetic expressions)
                ("dyn[idx]", "200"),
                ("fixed[idx + 1]", "3"),
                ("dyn[dyn.len - 1]", "200"),
                ("msg[0] == 'h'", "true"),
                # Arithmetic, floats, unary, bitwise, shifts, literals, casts
                ("pt.x + pt.y", "30"),
                ("(pt.x + pt.y) * 2", "60"),
                ("dyn[0] + dyn[1] - sh2.r", "291"),
                ("sh2.r * scale", "22.5"),
                ("counter / 6", "7"),
                ("counter % 5", "2"),
                ("-(pt.x + 1)", "-11"),
                ("0x10 + 0b101", "21"),
                ("(1 << 4) | 3", "19"),
                ("(0xff & 0x0f) ^ 0x05", "10"),
                ("sbuf.len as i32 + pt.x", "13"),
                ("pt.x as f64 / 4", "2.5"),
                # Strings, optionals, refs, deref, short-circuiting, enum tags
                ('msg == "hello K"', "true"),
                ('msg != "other"', "true"),
                ('LABEL == "hi!"', "true"),
                ('sbuf == "abc"', "true"),
                ("opt_some != null", "true"),
                ("opt_none == null", "true"),
                ("opt_some == ref_pt", "true"),
                ("(*ref_pt).y", "20"),
                ("opt_none != null && opt_none.x == 10", "false"),
                ("opt_some != null && opt_some.x == 10", "true"),
                ("dyn.len > 10 && dyn[10] == 0", "false"),
                ("flag || pt.x < pt.y", "true"),
                ("!flag && dyn.len == 2", "true"),
                ("sh1 == .Unit", "true"),
                ("sh1 == Shape.Unit", "true"),
                ("sh2 == .Circle", "true"),
                ("sh2 != .Unit", "true"),
            ]:
                r_ev = client.request("evaluate", {
                    "frameId": frames[1]["id"],
                    "expression": expr,
                    "context": "watch",
                })
                assert r_ev["success"] and r_ev["body"]["result"] == expected, (
                    f"eval {expr!r} expected {expected!r}, got {r_ev}"
                )

            # Dereferenced K ref place remains expandable via variablesReference.
            r_deref = client.request("evaluate", {
                "frameId": frames[1]["id"],
                "expression": "*ref_pt",
                "context": "watch",
            })
            assert r_deref["success"] and r_deref["body"]["result"] == "Pt { x: 10, y: 20 }", f"*ref_pt={r_deref}"
            assert r_deref["body"]["variablesReference"] > 0, f"*ref_pt should be expandable: {r_deref}"
            r_deref_ch = client.request("variables", {"variablesReference": r_deref["body"]["variablesReference"]})
            deref_ch = {v["name"]: v["value"] for v in r_deref_ch["body"]["variables"]}
            assert deref_ch == {"x": "10", "y": "20"}, f"*ref_pt children={deref_ch}"

            # Continue to breakpoint 2 (`main.k:27`).
            assert client.request("continue", {"threadId": tid})["success"]
            ev2 = client.wait_event("stopped")
            tid = ev2["body"]["threadId"]
            r_st2 = client.request("stackTrace", {"threadId": tid})
            assert r_st2["body"]["stackFrames"][0]["name"] == "main"
            assert r_st2["body"]["stackFrames"][0]["line"] == 27
            r_ev_res = client.request("evaluate", {
                "frameId": r_st2["body"]["stackFrames"][0]["id"],
                "expression": "res",
                "context": "watch",
            })
            assert r_ev_res["success"] and r_ev_res["body"]["result"] == "30", f"res={r_ev_res}"

            # Step over (`next`) to line 28 (`assert(...)`).
            assert client.request("next", {"threadId": tid})["success"]
            ev3 = client.wait_event("stopped")
            assert ev3["body"]["reason"] == "step"
            r_st3 = client.request("stackTrace", {"threadId": ev3["body"]["threadId"]})
            assert r_st3["body"]["stackFrames"][0]["line"] == 28

            # Continue to clean exit.
            assert client.request("continue", {"threadId": ev3["body"]["threadId"]})["success"]
            ex = client.wait_event("exited")
            assert ex["body"]["exitCode"] == 0, f"expected exit 0, got {ex}"
        finally:
            client.close()

        # 4. Live Session 2: K runtime check failure -> exception stop + exceptionInfo.
        fail_k = tdp / "fail.k"
        fail_k.write_text(
            "fn bad(xs: const i32[:], idx: i64) -> i32 {\n"
            "    xs[idx]\n"
            "}\n"
            "fn main() {\n"
            "    let a: i32[2] = [10, 20];\n"
            "    let v = bad(a[..], 5);\n"
            "    assert(v == 0);\n"
            "}\n",
            encoding="utf-8",
        )
        client2 = DapClient([str(exe), "dap"], env=dap_env)
        try:
            assert client2.request("initialize", {"adapterID": "klang"})["success"]
            launch_seq = client2.send("launch", {
                "program": str(fail_k),
                "stopOnEntry": False,
                "disableASLR": False,
            })
            client2.wait_event("initialized", launch_seq)
            assert client2.request("configurationDone", {})["success"]
            assert client2.wait_response(launch_seq, "launch")["success"]

            ev = client2.wait_event("stopped")
            assert ev["body"]["reason"] == "exception", f"expected exception stop, got {ev}"
            assert "out of bounds" in ev["body"].get("text", ""), f"expected OOB text, got {ev}"
            tid = ev["body"]["threadId"]

            r_ei = client2.request("exceptionInfo", {"threadId": tid})
            assert r_ei["success"] and "out of bounds" in r_ei["body"]["description"], f"exceptionInfo={r_ei}"

            r_st = client2.request("stackTrace", {"threadId": tid})
            fnames = [f["name"] for f in r_st["body"]["stackFrames"]]
            assert fnames == ["bad", "main"], f"expected K frames on check fail, got {r_st}"
            assert r_st["body"]["stackFrames"][0]["line"] == 2
        finally:
            client2.close()

        return True


if __name__ == "__main__":
    exe = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path("build/k")
    ran_dap = check_dap_protocol(exe, True, pathlib.Path("build/gen/manual"))
    print(f"dap_protocol ok (dap={ran_dap})")
