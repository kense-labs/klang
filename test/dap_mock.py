#!/usr/bin/env python3
"""Deterministic mock-backend DAP protocol test suite for k dap.

Exercises `k dap` with a synthetic mock `lldb-dap` backend (`--lldb-dap`) and a
crafted `.debug.json` + synthetic guest memory map so every K value decoder,
every K watch expression operator/literal/escape/cast/postfix, and every DAP
request/event/error path is verified deterministically on all hosts without
depending on a local LLDB installation.
"""

from __future__ import annotations

import base64
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


MOCK_BACKEND_SCRIPT = r'''#!/usr/bin/env python3
import base64, json, os, struct, sys

if "--help" in sys.argv[1:]:
    print("mock lldb-dap")
    sys.exit(0)

MODE = os.environ.get("K_MOCK_DAP_MODE", "normal")
MEM_FILE = os.environ.get("K_MOCK_DAP_MEM", "")

mem_regions = []
if MEM_FILE and os.path.isfile(MEM_FILE):
    raw = json.loads(open(MEM_FILE, "r", encoding="utf-8").read())
    for item in raw.get("regions", []):
        mem_regions.append((int(item["addr"]), base64.b64decode(item["data"])))
    locals_map = raw.get("locals", [])
    fail_locals_map = raw.get("fail_locals", [])
    panic_locals_map = raw.get("panic_locals", [])
    globals_map = raw.get("globals", {})
    eval_map = raw.get("eval", {})
else:
    locals_map = []
    fail_locals_map = []
    panic_locals_map = []
    globals_map = {}
    eval_map = {}

seq = 1
stop_mode = "normal"

def send(obj):
    global seq
    obj = dict(obj)
    obj["seq"] = seq
    seq += 1
    body = json.dumps(obj).encode("utf-8")
    sys.stdout.buffer.write(f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body)
    sys.stdout.buffer.flush()

def recv():
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        if b":" in line:
            k, v = line.decode("ascii", "replace").split(":", 1)
            headers[k.strip().lower()] = v.strip()
    n = int(headers.get("content-length", "0"))
    if n <= 0:
        return None
    data = sys.stdin.buffer.read(n)
    if len(data) < n:
        return None
    return json.loads(data.decode("utf-8"))

def read_mem(addr, count):
    out = bytearray()
    for base, buf in mem_regions:
        if base <= addr < base + len(buf):
            off = addr - base
            chunk = buf[off:off + count]
            if len(chunk) == count:
                return bytes(chunk)
    return None

if MODE == "crash_init":
    req = recv()
    sys.stderr.write("mock crash during init\n")
    sys.stderr.flush()
    sys.exit(2)

launch_seq = None
while True:
    msg = recv()
    if msg is None:
        break
    if msg.get("type") != "request":
        continue
    rseq = msg["seq"]
    cmd = msg["command"]
    args = msg.get("arguments") or {}

    def ok(body=None):
        resp = {"type": "response", "request_seq": rseq, "success": True, "command": cmd}
        if body is not None:
            resp["body"] = body
        send(resp)

    def fail(message="mock error"):
        send({"type": "response", "request_seq": rseq, "success": False, "command": cmd, "message": message})

    if cmd == "initialize":
        ok({"supportsMemoryReferences": True, "supportsReadMemoryRequest": True})
        if MODE != "deferred_launch":
            send({"type": "event", "event": "initialized"})
    elif cmd == "launch":
        if MODE == "deferred_launch":
            launch_seq = rseq
            send({"type": "event", "event": "initialized"})
        else:
            ok()
            send({"type": "event", "event": "stopped", "body": {"reason": "breakpoint", "threadId": 1}})
    elif cmd == "setBreakpoints":
        ok({"breakpoints": [{"verified": True, "line": bp.get("line", 1)} for bp in args.get("breakpoints", [])]})
    elif cmd == "setFunctionBreakpoints":
        ok({"breakpoints": [{"verified": True} for _ in args.get("breakpoints", [])]})
    elif cmd == "configurationDone":
        ok()
        if launch_seq is not None:
            send({"type": "response", "request_seq": launch_seq, "success": True, "command": "launch"})
            launch_seq = None
    elif cmd == "threads":
        ok({"threads": [{"id": 1, "name": "main"}]})
    elif cmd == "stackTrace":
        if stop_mode == "k_fail":
            frames = [
                {"id": 99, "name": "k_fail", "line": 1, "column": 0, "source": {"name": "k_runtime.c", "path": ""}},
                {"id": 1, "name": "main_g", "line": 12, "column": 0, "source": {"name": "<k-generated>", "path": ""}},
            ]
        elif stop_mode == "k_panic":
            frames = [
                {"id": 98, "name": "k_panic", "line": 1, "column": 0, "source": {"name": "k_runtime.c", "path": ""}},
                {"id": 1, "name": "main_g", "line": 12, "column": 0, "source": {"name": "<k-generated>", "path": ""}},
            ]
        elif stop_mode == "step_glue_with_k":
            frames = [
                {"id": 50, "name": "k_glue_helper", "line": 1, "column": 0, "source": {"name": "<k-generated>", "path": ""}},
                {"id": 1, "name": "main_g", "line": 12, "column": 0, "source": {"name": "app.k", "path": "/tmp/app.k"}},
            ]
        elif stop_mode == "step_glue_no_k":
            frames = [
                {"id": 51, "name": "k_glue_top", "line": 1, "column": 0, "source": {"name": "<k-generated>", "path": ""}},
            ]
        elif stop_mode == "c_only":
            frames = [
                {"id": 77, "name": "external_c_fn", "line": 42, "column": 0, "source": {"name": "ext.c", "path": "/tmp/ext.c"}},
            ]
        elif stop_mode == "out_of_range_line":
            frames = [
                {"id": 1, "name": "main_g", "line": 999, "column": 0, "source": {"name": "<k-generated>", "path": ""}},
            ]
        else:
            frames = [
                {"id": 1, "name": "main_g", "line": 50, "column": 0, "source": {"name": "<k-generated>", "path": "", "sourceReference": 1}},
                {"id": 2, "name": "k_runtime_start", "line": 1, "column": 0, "source": {"name": "k_runtime.c", "path": ""}},
            ]
        ok({"stackFrames": frames, "totalFrames": len(frames)})
    elif cmd == "scopes":
        fid = args.get("frameId", 0)
        if fid == 1:
            ok({"scopes": [{"name": "Locals", "presentationHint": "locals", "variablesReference": 100}]})
        elif fid == 99:
            ok({"scopes": [{"name": "Locals", "presentationHint": "locals", "variablesReference": 199}]})
        elif fid == 98:
            ok({"scopes": [{"name": "Locals", "presentationHint": "locals", "variablesReference": 198}]})
        else:
            ok({"scopes": [{"name": "C Locals", "variablesReference": 200}]})
    elif cmd == "variables":
        vref = args.get("variablesReference", 0)
        if vref == 100:
            ok({"variables": locals_map})
        elif vref == 199:
            ok({"variables": fail_locals_map})
        elif vref == 198:
            ok({"variables": panic_locals_map})
        elif vref == 200:
            ok({"variables": [{"name": "c_var", "value": "7", "variablesReference": 0}]})
        else:
            ok({"variables": []})
    elif cmd == "readMemory":
        ref = args.get("memoryReference", "0")
        addr = int(ref, 16) if ref.startswith(("0x", "0X")) else int(ref)
        offset = int(args.get("offset", 0))
        count = int(args.get("count", 0))
        data = read_mem(addr + offset, count)
        if data is None:
            fail("unreadable memory")
        else:
            ok({"address": hex(addr + offset), "data": base64.b64encode(data).decode("ascii")})
    elif cmd == "evaluate":
        expr = args.get("expression", "")
        if expr == "__trigger_k_fail__":
            stop_mode = "k_fail"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "breakpoint", "threadId": 1}})
        elif expr == "__trigger_k_panic__":
            stop_mode = "k_panic"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "breakpoint", "threadId": 1}})
        elif expr == "__trigger_out_of_range__":
            stop_mode = "out_of_range_line"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "breakpoint", "threadId": 1}})
        elif expr == "__trigger_disconnect_now__":
            sys.exit(0)
        elif expr == "__trigger_step_glue_with_k__":
            stop_mode = "step_glue_with_k"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "step", "threadId": 1}})
        elif expr == "__trigger_step_glue_no_k__":
            stop_mode = "step_glue_no_k"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "step", "threadId": 1}})
        elif expr == "__trigger_c_only__":
            stop_mode = "c_only"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "pause", "threadId": 1}})
        elif expr == "__trigger_normal__":
            stop_mode = "normal"
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "stopped", "body": {"reason": "breakpoint", "threadId": 1}})
        elif expr == "__trigger_events__":
            ok({"result": "ok", "variablesReference": 0})
            send({"type": "event", "event": "output", "body": {"category": "stdout", "output": "hi\n"}})
            send({"type": "event", "event": "continued", "body": {"threadId": 1}})
        elif expr in eval_map:
            if eval_map[expr] is None:
                fail("not found")
            else:
                ok(eval_map[expr])
        elif expr in globals_map:
            ok(globals_map[expr])
        elif expr.startswith("&"):
            fail("unknown symbol")
        else:
            ok({"result": f"c_eval({expr})", "variablesReference": 0})
    elif cmd in ("stepOut", "continue", "next", "stepIn", "pause"):
        prev_mode = stop_mode
        stop_mode = "normal"
        ok()
        if prev_mode in ("step_glue_with_k", "step_glue_no_k"):
            send({"type": "event", "event": "output", "body": {"category": "console", "output": f"mock_{cmd}\n"}})
    elif cmd in ("terminate", "disconnect"):
        ok()
        if cmd == "disconnect":
            break
    else:
        ok()
'''


class DapClient:
    def __init__(self, cmd, env=None):
        self.proc = subprocess.Popen(
            cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env
        )
        self.seq = 1
        self.events = []

    def send(self, command, arguments=None):
        seq = self.seq
        self.seq += 1
        msg = {"seq": seq, "type": "request", "command": command}
        if arguments is not None:
            msg["arguments"] = arguments
        body = json.dumps(msg).encode("utf-8")
        self.proc.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body)
        self.proc.stdin.flush()
        return seq

    def _read_one(self):
        headers = {}
        while True:
            line = self.proc.stdout.readline()
            if not line:
                return None
            if line in (b"\r\n", b"\n"):
                break
            if b":" in line:
                k, v = line.decode("ascii", "replace").split(":", 1)
                headers[k.strip().lower()] = v.strip()
        n = int(headers.get("content-length", "0"))
        data = self.proc.stdout.read(n)
        return json.loads(data.decode("utf-8"))

    def request(self, command, arguments=None):
        seq = self.send(command, arguments)
        while True:
            msg = self._read_one()
            assert msg is not None, f"EOF waiting for {command} (status {self.proc.poll()}): {self.proc.stderr.read()!r}"
            if msg.get("type") == "response" and msg.get("request_seq") == seq:
                return msg
            if msg.get("type") == "event":
                self.events.append(msg)

    def wait_event(self, event_name):
        for i, ev in enumerate(self.events):
            if ev.get("event") == event_name:
                return self.events.pop(i)
        while True:
            msg = self._read_one()
            assert msg is not None, f"EOF waiting for event {event_name}"
            if msg.get("type") == "event":
                if msg.get("event") == event_name:
                    return msg
                self.events.append(msg)

    def close(self):
        try:
            self.proc.stdin.close()
        except Exception:
            pass
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=5)


def build_synthetic_fixture(root: Path):
    """Build a synthetic `.debug.json` and matching guest memory image covering
    all K types, layouts, refs, pools, structs, enums, arrays, and watch cases."""
    base = 0x10000
    mem = bytearray(0x4000)

    def put(off, data):
        mem[off:off + len(data)] = data
        return base + off

    # Scalars & strings
    addr_i8 = put(0x000, struct.pack("<b", -7))
    addr_i64 = put(0x008, struct.pack("<q", -42))
    addr_u64 = put(0x010, struct.pack("<Q", 100))
    addr_u64_big = put(0x018, struct.pack("<Q", (1 << 63) + 5))
    addr_i64_min = put(0x020, struct.pack("<q", -(1 << 63)))
    addr_f32 = put(0x028, struct.pack("<f", 1.5))
    addr_f64 = put(0x030, struct.pack("<d", 2.25))
    addr_bool_t = put(0x038, b"\x01")
    addr_bool_f = put(0x039, b"\x00")
    addr_uleb = put(0x040, bytes([0xAC, 0x02]))  # 300 in ULEB128
    addr_uleb_bad = put(0x044, bytes([0x80] * 10))  # 10 continuation bytes -> ReadUleb false
    addr_u64_zero = put(0x058, struct.pack("<Q", 0))
    addr_callable = put(0x050, struct.pack("<QQ", 0x1234, 0))

    # Strings & slices: escaped UTF-8, invalid UTF-8, long >64 byte string, empty, negative len, null data
    str_esc_data = put(0x100, b'hi\n\r\t\\"\xc3\xa9')
    addr_str_esc = put(0x140, struct.pack("<QQ", str_esc_data, 10))
    str_bad_data = put(0x160, bytes([0xFF, 0xFE, 0x41]))
    addr_str_bad = put(0x180, struct.pack("<QQ", str_bad_data, 3))
    str_long_data = put(0x200, b"A" * 80)
    addr_str_long = put(0x280, struct.pack("<QQ", str_long_data, 80))
    addr_str_empty = put(0x290, struct.pack("<QQ", str_esc_data, 0))
    addr_str_neg = put(0x2A0, struct.pack("<Qq", str_esc_data, -5))
    addr_str_null = put(0x2B0, struct.pack("<QQ", 0, 4))
    addr_arr_empty = put(0x2C0, struct.pack("<QQ", resiz_data if False else base + 0x380, 0))

    # Arrays: fixed i64[3], limited non-bytes, limited bytes, resizable, var (varint + fixed len, elem_bytes)
    addr_arr_fixed = put(0x300, struct.pack("<qqq", 10, 20, 30))
    addr_arr_lim_nb = put(0x320, struct.pack("<qii", 2, 11, 22))
    # limited bytes: u32 cap + u32 len + elements, held via uint8_t* local
    lim_b_buf = put(0x340, struct.pack("<IIii", 4, 2, 33, 44))
    addr_arr_lim_b_ptr = put(0x360, struct.pack("<Q", lim_b_buf))
    addr_arr_lim_b_null = put(0x368, struct.pack("<Q", 0))
    addr_arr_lim_b_bad = put(0x370, struct.pack("<Q", 0xDEAD0000))
    addr_wide_struct = put(0x460, struct.pack("<8q", 1, 2, 3, 4, 5, 6, 7, 8))
    resiz_data = put(0x380, struct.pack("<qq", 7, 8))
    addr_arr_resiz = put(0x3A0, struct.pack("<QQ", resiz_data, 2))
    # var array (varint len=2 of varint elems: 5, 300)
    var_v_buf = put(0x3C0, bytes([0x02, 0x05, 0xAC, 0x02]))
    addr_arr_var_v = put(0x3E0, struct.pack("<Q", var_v_buf))
    # var array (fixed u16 len=2 of i32 elems: 9, 10)
    var_f_buf = put(0x400, struct.pack("<Hii", 2, 9, 10))
    addr_arr_var_f = put(0x420, struct.pack("<Q", var_f_buf))

    # Structs: fixed Point, bytes struct with pad_before, root struct with root_ref (valid + null), recursive depth > 6
    addr_point = put(0x500, struct.pack("<qq", 3, 4))
    bstruct_buf = put(0x520, bytes([0x05, 0x00, 0x00, 0x00]) + struct.pack("<i", 99))
    addr_bstruct_ptr = put(0x540, struct.pack("<Q", bstruct_buf))
    root_target = put(0x550, struct.pack("<q", 777))
    addr_root = put(0x560, struct.pack("<QQ", root_target, 0))
    # Deep chain of 8 nodes for depth > 6 truncation
    chain_addrs = []
    prev_ptr = 0
    for i in range(8):
        a = put(0x600 + i * 16, struct.pack("<qQ", i, prev_ptr))
        chain_addrs.append(a)
        prev_ptr = a
    addr_deep = chain_addrs[-1]

    # Enums: fixed unit (tag=0), fixed payload (tag=1, val=55), invalid tag (tag=99), bytes enum (tag=1, uleb=300, uleb=42)
    addr_enum_unit = put(0x700, struct.pack("<B7xQ", 0, 0))
    addr_enum_pay = put(0x720, struct.pack("<B7xq", 1, 55))
    addr_enum_bad = put(0x740, struct.pack("<B7xq", 99, 0))
    benum_buf = put(0x760, bytes([1, 0xAC, 0x02, 42]))
    addr_benum_ptr = put(0x780, struct.pack("<Q", benum_buf))

    # Refs: plain non-null, plain optional null, rel_bits self-relative, rel_bits pool, rel_bits optional null,
    # rel_varint self-relative (zigzag), rel_varint pool, rel_varint optional null
    addr_ref_ptr = put(0x800, struct.pack("<Q", addr_point))
    addr_ref_null = put(0x808, struct.pack("<Q", 0))
    # self-relative i32 offset from 0x10810 -> 0x10820 (+16)
    rel_target = put(0x820, struct.pack("<q", 1234))
    addr_rel_self = put(0x810, struct.pack("<i", 16))
    addr_rel_null = put(0x814, struct.pack("<i", 0))
    # pool buffer at 0x10900; pool global holds pointer 0x10900; rel=1 -> pbase - 1 + 1 = 0x10900
    pool_buf = put(0x900, struct.pack("<q", 888))
    addr_pool_global = put(0x910, struct.pack("<Q", pool_buf))
    addr_rel_pool = put(0x918, struct.pack("<I", 1))
    # rel_varint self-relative from 0x10920 -> 0x10928 (+8 -> zigzag 16 = 0x10)
    put(0x928, struct.pack("<q", 4321))
    addr_rv_self = put(0x920, bytes([0x10]))
    addr_rv_null = put(0x922, bytes([0x00]))
    addr_rv_pool = put(0x924, bytes([0x01]))
    # indirect local (pointer to i64)
    addr_indirect_holder = put(0x940, struct.pack("<Q", addr_i64))
    # k_fail & k_panic message buffers
    addr_fail_msg = put(0xA00, b"bounds check failed at mock.k:9\x00")
    addr_fail_file = put(0xA40, b"mock.k\x00")
    addr_panic_msg = put(0xA60, b"explicit panic cstr\x00")
    # Global value + pool global
    addr_g_val = put(0xB00, struct.pack("<q", 500))
    # Big 5000-byte chunk for ReadMemExact loop
    big_chunk = put(0x1000, b"Z" * 5000)
    addr_str_huge = put(0x2500, struct.pack("<QQ", big_chunk, 5000))

    dmap = {
        "pointer_bytes": 8,
        "types": {
            "t_i8": {"kind": "int", "kname": "i8", "bits": 8, "signed": True, "size": 1},
            "t_i32": {"kind": "int", "kname": "i32", "bits": 32, "signed": True, "size": 4},
            "t_i64": {"kind": "int", "kname": "i64", "bits": 64, "signed": True, "size": 8},
            "t_u8": {"kind": "int", "kname": "u8", "bits": 8, "signed": False, "size": 1},
            "t_u64": {"kind": "int", "kname": "u64", "bits": 64, "signed": False, "size": 8},
            "t_f32": {"kind": "float", "kname": "f32", "bits": 32, "size": 4},
            "t_f64": {"kind": "float", "kname": "f64", "bits": 64, "size": 8},
            "t_bool": {"kind": "bool", "kname": "bool", "size": 1},
            "t_varint": {"kind": "varint", "kname": "uint", "size": -1},
            "t_callable": {"kind": "callable", "kname": "fn&(i64)->i64", "size": 16},
            "t_other": {"kind": "opaque", "kname": "opaque", "size": 8},
            "t_str": {"kind": "slice", "kname": "const u8[:]", "elem": "t_u8", "elem_size": 1, "is_u8": True, "size": 16},
            "t_arr_fixed": {"kind": "array", "akind": "fixed", "kname": "i64[3]", "elem": "t_i64", "elem_size": 8, "count": 3, "size": 24},
            "t_arr_lim_nb": {"kind": "array", "akind": "limited", "kname": "i32[<4]", "elem": "t_i32", "elem_size": 4, "len_bits": 64, "data_offset": 8, "size": 24},
            "t_arr_lim_b": {"kind": "array", "akind": "limited", "kname": "i32[<4]b", "elem": "t_i32", "elem_size": 4, "bytes": True, "size": -1},
            "t_arr_resiz": {"kind": "array", "akind": "resizable", "kname": "i64[>..]", "elem": "t_i64", "elem_size": 8, "size": 16},
            "t_arr_var_v": {"kind": "array", "akind": "var", "kname": "uint[]", "elem": "t_varint", "elem_bytes": True, "bytes": True, "len_varint": True, "size": -1},
            "t_arr_var_f": {"kind": "array", "akind": "var", "kname": "i32[]", "elem": "t_i32", "elem_size": 4, "bytes": True, "len_varint": False, "len_bits": 16, "size": -1},
            "t_point": {
                "kind": "struct", "kname": "Point", "sname": "Point", "size": 16,
                "fields": [
                    {"name": "x", "type": "t_i64", "offset": 0},
                    {"name": "y", "type": "t_i64", "offset": 8},
                ],
            },
            "t_wide": {
                "kind": "struct", "kname": "Wide", "sname": "Wide", "size": 64,
                "fields": [{"name": f"f{i}", "type": "t_i64", "offset": i * 8} for i in range(8)],
            },
            "t_bstruct": {
                "kind": "struct", "kname": "BStruct", "sname": "BStruct", "bytes": True, "size": -1,
                "fields": [
                    {"name": "a", "type": "t_u8", "pad_before": 0},
                    {"name": "b", "type": "t_i32", "pad_before": 3},
                ],
            },
            "t_root": {
                "kind": "struct", "kname": "RootBox", "sname": "RootBox", "root": True, "size": 16,
                "fields": [
                    {"name": "val", "type": "t_i64", "offset": 0, "root_ref": True},
                    {"name": "empty", "type": "t_i64", "offset": 8, "root_ref": True},
                ],
            },
            "t_node": {
                "kind": "struct", "kname": "Node", "sname": "Node", "size": 16,
                "fields": [
                    {"name": "id", "type": "t_i64", "offset": 0},
                    {"name": "next", "type": "t_ref_node_opt", "offset": 8},
                ],
            },
            "t_ref_node_opt": {"kind": "ref", "kname": "Node&?", "target": "t_node", "optional": True, "size": 8},
            "t_enum": {
                "kind": "enum", "kname": "geo::Shape", "ename": "geo::Shape", "tag_size": 1, "size": 16,
                "variants": [
                    {"name": "None", "tag": 0, "fields": []},
                    {"name": "Circle", "tag": 1, "fields": [{"name": "r", "type": "t_i64", "offset": 7}]},
                ],
            },
            "t_benum": {
                "kind": "enum", "kname": "BEnum", "ename": "BEnum", "tag_size": 1, "bytes": True, "size": -1,
                "variants": [
                    {"name": "Empty", "tag": 0, "fields": []},
                    {"name": "Val", "tag": 1, "fields": [
                        {"name": "v", "type": "t_varint", "pad_before": 0},
                        {"name": "v2", "type": "t_varint", "pad_before": 0},
                    ]},
                ],
            },
            "t_ref_point": {"kind": "ref", "kname": "Point&", "target": "t_point", "size": 8},
            "t_ref_point_opt": {"kind": "ref", "kname": "Point&?", "target": "t_point", "optional": True, "size": 8},
            "t_rel_self": {"kind": "ref", "kname": "i64&rel", "target": "t_i64", "rel_bits": 32, "optional": True, "size": 4},
            "t_rel_pool": {"kind": "ref", "kname": "i64&pool", "target": "t_i64", "rel_bits": 32, "pool": "g_pool", "pool_storage": "global", "optional": True, "size": 4},
            "t_rel_badpool": {"kind": "ref", "kname": "i64&badpool", "target": "t_i64", "rel_bits": 32, "pool": "missing_pool", "pool_storage": "global", "size": 4},
            "t_rv_self": {"kind": "ref", "kname": "i64&rv", "target": "t_i64", "rel_varint": True, "optional": True, "size": -1},
            "t_rv_pool": {"kind": "ref", "kname": "i64&rvpool", "target": "t_i64", "rel_varint": True, "pool": "g_pool", "pool_storage": "global", "optional": True, "size": -1},
            "t_rv_badpool": {"kind": "ref", "kname": "i64&rvbad", "target": "t_i64", "rel_varint": True, "pool": "missing_pool", "pool_storage": "global", "size": -1},
        },
        "functions": {
            "main_g": {
                "kname": "main",
                "file": "/tmp/app.k",
                "line": 10,
                "end": 90,
                "locals": [
                    {"kname": "v_i8", "cname": "v_i8", "type": "t_i8", "param": True},
                    {"kname": "x", "cname": "x_g", "type": "t_i64", "param": True},
                    {"kname": "u", "cname": "u_g", "type": "t_u64", "param": True},
                    {"kname": "u_big", "cname": "u_big", "type": "t_u64", "param": True},
                    {"kname": "i_min", "cname": "i_min", "type": "t_i64", "param": True},
                    {"kname": "f32v", "cname": "f32v", "type": "t_f32", "param": True},
                    {"kname": "f64v", "cname": "f64v", "type": "t_f64", "param": True},
                    {"kname": "bt", "cname": "bt", "type": "t_bool", "param": True},
                    {"kname": "bf", "cname": "bf", "type": "t_bool", "param": True},
                    {"kname": "uv", "cname": "uv", "type": "t_varint", "param": True},
                    {"kname": "uv_bad", "cname": "uv_bad", "type": "t_varint", "param": True},
                    {"kname": "u_zero", "cname": "u_zero", "type": "t_u64", "param": True},
                    {"kname": "cb", "cname": "cb", "type": "t_callable", "param": True},
                    {"kname": "oth", "cname": "oth", "type": "t_other", "param": True},
                    {"kname": "unk", "cname": "unk", "type": "t_nonexistent", "param": True},
                    {"kname": "s_esc", "cname": "s_esc", "type": "t_str", "param": True},
                    {"kname": "s_bad", "cname": "s_bad", "type": "t_str", "param": True},
                    {"kname": "s_long", "cname": "s_long", "type": "t_str", "param": True},
                    {"kname": "s_huge", "cname": "s_huge", "type": "t_str", "param": True},
                    {"kname": "s_empty", "cname": "s_empty", "type": "t_str", "param": True},
                    {"kname": "s_neg", "cname": "s_neg", "type": "t_str", "param": True},
                    {"kname": "s_null", "cname": "s_null", "type": "t_str", "param": True},
                    {"kname": "a_empty", "cname": "a_empty", "type": "t_arr_resiz", "param": True},
                    {"kname": "afix", "cname": "afix", "type": "t_arr_fixed", "param": True},
                    {"kname": "alim_nb", "cname": "alim_nb", "type": "t_arr_lim_nb", "param": True},
                    {"kname": "alim_b", "cname": "alim_b", "type": "t_arr_lim_b", "param": True},
                    {"kname": "alim_null", "cname": "alim_null", "type": "t_arr_lim_b", "param": True},
                    {"kname": "alim_bad", "cname": "alim_bad", "type": "t_arr_lim_b", "param": True},
                    {"kname": "wide", "cname": "wide", "type": "t_wide", "param": True},
                    {"kname": "aresiz", "cname": "aresiz", "type": "t_arr_resiz", "param": True},
                    {"kname": "avar_v", "cname": "avar_v", "type": "t_arr_var_v", "param": True},
                    {"kname": "avar_f", "cname": "avar_f", "type": "t_arr_var_f", "param": True},
                    {"kname": "pt", "cname": "pt", "type": "t_point", "param": True},
                    {"kname": "bs", "cname": "bs", "type": "t_bstruct", "param": True},
                    {"kname": "rb", "cname": "rb", "type": "t_root", "param": True},
                    {"kname": "deep", "cname": "deep", "type": "t_node", "param": True},
                    {"kname": "e_unit", "cname": "e_unit", "type": "t_enum", "param": True},
                    {"kname": "e_pay", "cname": "e_pay", "type": "t_enum", "param": True},
                    {"kname": "e_bad", "cname": "e_bad", "type": "t_enum", "param": True},
                    {"kname": "be_val", "cname": "be_val", "type": "t_benum", "param": True},
                    {"kname": "rp", "cname": "rp", "type": "t_ref_point", "param": True},
                    {"kname": "rp_null", "cname": "rp_null", "type": "t_ref_point_opt", "param": True},
                    {"kname": "rel_s", "cname": "rel_s", "type": "t_rel_self", "param": True},
                    {"kname": "rel_n", "cname": "rel_n", "type": "t_rel_self", "param": True},
                    {"kname": "rel_p", "cname": "rel_p", "type": "t_rel_pool", "param": True},
                    {"kname": "rel_bp", "cname": "rel_bp", "type": "t_rel_badpool", "param": True},
                    {"kname": "rv_s", "cname": "rv_s", "type": "t_rv_self", "param": True},
                    {"kname": "rv_n", "cname": "rv_n", "type": "t_rv_self", "param": True},
                    {"kname": "rv_p", "cname": "rv_p", "type": "t_rv_pool", "param": True},
                    {"kname": "rv_bp", "cname": "rv_bp", "type": "t_rv_badpool", "param": True},
                    {"kname": "ind_x", "cname": "ind_x", "type": "t_i64", "indirect": True, "param": True},
                    {"kname": "dp_pt", "cname": "dp_pt", "type": "t_ref_point", "direct_pointee": True, "param": True},
                    {"kname": "alias_g", "cname": "", "alias_global": "g_val", "alias_global_storage": "global_block", "type": "t_i64", "param": True},
                    {"kname": "unavail", "cname": "no_such_c", "type": "t_i64", "param": True},
                    {"kname": "unread", "cname": "unread_c", "type": "t_i64", "param": True},
                    {"kname": "unread_var", "cname": "unread_c", "type": "t_varint", "param": True},
                    {"kname": "unread_f32", "cname": "unread_c", "type": "t_f32", "param": True},
                    {"kname": "unread_f64", "cname": "unread_c", "type": "t_f64", "param": True},
                    {"kname": "unread_b", "cname": "unread_c", "type": "t_bool", "param": True},
                    {"kname": "unread_sl", "cname": "unread_c", "type": "t_str", "param": True},
                    {"kname": "unread_lim", "cname": "unread_c", "type": "t_arr_lim_nb", "param": True},
                    {"kname": "unread_res", "cname": "unread_c", "type": "t_arr_resiz", "param": True},
                    {"kname": "unread_en", "cname": "unread_c", "type": "t_enum", "param": True},
                    {"kname": "unread_ref", "cname": "unread_c", "type": "t_ref_point", "param": True},
                    {"kname": "unread_rel", "cname": "unread_c", "type": "t_rel_self", "param": True},
                    {"kname": "unread_rv", "cname": "unread_c", "type": "t_rv_self", "param": True},
                    {"kname": "unread_bs", "cname": "unread_c", "type": "t_bstruct", "param": True},
                    {"kname": "loop_i", "cname": "x_g", "type": "t_i64", "for_binder": True, "decl_line": 50, "end_line": 60},
                    {"kname": "loop_i", "cname": "u_g", "type": "t_u64", "for_binder": True, "decl_line": 50, "end_line": 60},
                    {"kname": "part_v", "cname": "part_v", "type": "t_i64", "param": True},
                    {"kname": "zero_v", "cname": "zero_v", "type": "t_i64", "param": True},
                ],
            }
        },
        "globals": [
            {"kname": "g_val", "cname": "g_val", "storage": "global_block", "type": "t_i64"},
            {"kname": "g_missing", "cname": "g_missing", "storage": "global", "type": "t_i64"},
        ],
    }

    local_addrs = {
        "v_i8": addr_i8, "x_g": addr_i64, "u_g": addr_u64, "u_big": addr_u64_big,
        "i_min": addr_i64_min, "f32v": addr_f32, "f64v": addr_f64,
        "bt": addr_bool_t, "bf": addr_bool_f, "uv": addr_uleb, "uv_bad": addr_uleb_bad, "u_zero": addr_u64_zero,
        "cb": addr_callable, "oth": addr_i64, "unk": addr_i64,
        "s_esc": addr_str_esc, "s_bad": addr_str_bad, "s_long": addr_str_long, "s_huge": addr_str_huge,
        "s_empty": addr_str_empty, "s_neg": addr_str_neg, "s_null": addr_str_null, "a_empty": addr_arr_empty,
        "afix": addr_arr_fixed, "alim_nb": addr_arr_lim_nb, "alim_b": addr_arr_lim_b_ptr,
        "alim_null": addr_arr_lim_b_null, "alim_bad": addr_arr_lim_b_bad, "wide": addr_wide_struct, "aresiz": addr_arr_resiz,
        "avar_v": addr_arr_var_v, "avar_f": addr_arr_var_f,
        "pt": addr_point, "bs": addr_bstruct_ptr, "rb": addr_root, "deep": addr_deep,
        "e_unit": addr_enum_unit, "e_pay": addr_enum_pay, "e_bad": addr_enum_bad, "be_val": addr_benum_ptr,
        "rp": addr_ref_ptr, "rp_null": addr_ref_null,
        "rel_s": addr_rel_self, "rel_n": addr_rel_null, "rel_p": addr_rel_pool, "rel_bp": addr_rel_pool,
        "rv_s": addr_rv_self, "rv_n": addr_rv_null, "rv_p": addr_rv_pool, "rv_bp": addr_rv_pool,
        "ind_x": addr_indirect_holder, "dp_pt": addr_point, "unread_c": 0xDEAD0000,
        "part_v": 0x40010, "zero_v": 0,
    }
    locals_list = [
        {"name": name, "value": "0", "memoryReference": hex(addr), "variablesReference": 0}
        for name, addr in local_addrs.items()
    ]
    eval_map = {
        "&k_globals_main.g_val": {"result": hex(addr_g_val), "memoryReference": hex(addr_g_val), "variablesReference": 0},
        "&g_pool": {"result": hex(addr_pool_global), "memoryReference": hex(addr_pool_global), "variablesReference": 0},
        "&g_missing": {"result": "0x0", "variablesReference": 0},
        "&missing_pool": {"result": "0x0", "variablesReference": 0},
        "&zero_v": {"result": "0x400A0 ", "variablesReference": 0},
        "msg": {"result": hex(addr_fail_msg), "memoryReference": hex(addr_fail_msg), "variablesReference": 0},
        "len": {"result": "31", "variablesReference": 0},
        "file": {"result": hex(addr_fail_file), "memoryReference": hex(addr_fail_file), "variablesReference": 0},
        "line": {"result": "9", "variablesReference": 0},
    }

    fail_locals = [
        {"name": "file", "value": hex(addr_fail_file), "variablesReference": 0},
        {"name": "line", "value": "9", "variablesReference": 0},
        {"name": "msg", "value": hex(addr_fail_msg), "variablesReference": 0},
        {"name": "len", "value": "31", "variablesReference": 0},
    ]
    panic_locals = [
        {"name": "msg", "value": hex(addr_panic_msg), "variablesReference": 0},
    ]

    dmap_path = root / "synthetic.debug.json"
    dmap_path.write_text(json.dumps(dmap), encoding="utf-8")
    mem_path = root / "mem.json"
    mem_path.write_text(json.dumps({
        "regions": [
            {"addr": base, "data": base64.b64encode(bytes(mem)).decode("ascii")},
            {"addr": 0x40010, "data": base64.b64encode(struct.pack("<qq", 777, 888)).decode("ascii")},
            {"addr": 0x400A0, "data": base64.b64encode(struct.pack("<q", 42)).decode("ascii")},
        ],
        "locals": locals_list,
        "fail_locals": fail_locals,
        "panic_locals": panic_locals,
        "eval": eval_map,
    }), encoding="utf-8")
    return dmap_path, mem_path


def run_mock_dap_suite(exe: Path):
    exe = Path(exe).resolve()
    with tempfile.TemporaryDirectory(prefix="k-dap-mock-") as td:
        root = Path(td)
        mock_py = root / "mock_lldb_dap.py"
        mock_py.write_text(MOCK_BACKEND_SCRIPT, encoding="utf-8")
        mock_env = dict(os.environ)
        if os.name == "nt":
            scripts = str(Path(__file__).resolve().parents[1] / "scripts")
            if scripts not in sys.path:
                sys.path.insert(0, scripts)
            import toolchain as tc

            clang = tc.find_clang_c()
            if clang is None:
                raise RuntimeError("clang is required to build the Windows DAP mock launcher")
            mock_bin = root / "mock_lldb_dap.exe"
            source = Path(__file__).with_name("dap_mock_launcher.c")
            build = subprocess.run([clang.cc, str(source), "-o", str(mock_bin)],
                                   capture_output=True, text=True)
            if build.returncode != 0:
                raise RuntimeError(f"could not build the Windows DAP mock launcher\n{build.stderr}")
            mock_env.update(K_MOCK_DAP_PYTHON=sys.executable, K_MOCK_DAP_SCRIPT=str(mock_py))
        else:
            mock_bin = root / "mock_lldb_dap"
            mock_bin.write_text(f"#!/bin/sh\nexec \"{sys.executable}\" \"{mock_py}\" \"$@\"\n", encoding="utf-8")
            mock_bin.chmod(0o755)

        # 1. CLI option & probe coverage
        r = subprocess.run([str(exe), "dap", "--bogus-opt"], capture_output=True, text=True)
        assert r.returncode == 1 and "unknown option" in r.stderr, r.stderr

        r = subprocess.run([str(exe), "dap", "--probe", "--lldb-dap", str(root / "no-such-bin")],
                           capture_output=True, text=True)
        # On hosts with system lldb-dap installed, nonexistent override falls through to discovery.
        assert r.returncode in (0, 1), r

        r = subprocess.run([str(exe), "dap", "--probe", "--lldb-dap", str(mock_bin)],
                           capture_output=True, text=True)
        assert r.returncode == 0 and str(mock_bin) in r.stdout, r

        r = subprocess.run([str(exe), "dap", "--probe"],
                           env=dict(os.environ, K_LLDB_DAP=str(mock_bin)),
                           capture_output=True, text=True)
        assert r.returncode == 0 and str(mock_bin) in r.stdout, r

        # Relative name resolved via PATH
        r = subprocess.run([str(exe), "dap", "--probe", "--lldb-dap", mock_bin.name],
                           env=dict(os.environ, PATH=str(root) + os.pathsep + os.environ.get("PATH", "")),
                           capture_output=True, text=True)
        assert r.returncode == 0 and Path(r.stdout.strip()).samefile(mock_bin), r

        # 2. Initialize failure: backend exits during init
        c_crash = DapClient([str(exe), "dap", "--lldb-dap", str(mock_bin)],
                            env=dict(mock_env, K_MOCK_DAP_MODE="crash_init"))
        try:
            resp = c_crash.request("initialize", {"adapterID": "klang"})
            assert not resp["success"] and "exited during initialize" in resp.get("message", ""), resp
        finally:
            c_crash.close()

        # 4. Full rich mock session
        dmap_path, mem_path = build_synthetic_fixture(root)
        bad_k = root / "broken.k"
        bad_k.write_text("fn main() { let x: i32 = \"nope\"; }\n", encoding="utf-8")
        fake_exe = root / "fake_app"
        fake_exe.write_text("dummy", encoding="utf-8")

        env = dict(mock_env, K_MOCK_DAP_MEM=str(mem_path), K_MOCK_DAP_MODE="normal")
        stdlib_dir = str(Path(__file__).resolve().parent.parent / "stdlib")
        c = DapClient([str(exe), "dap", "--lldb-dap", str(mock_bin), "--stdlib", stdlib_dir, "--cc", "clang"], env=env)
        try:
            init = c.request("initialize", {"adapterID": "klang"})
            assert init["success"]
            c.wait_event("initialized")

            # Launch without program -> error; launch with corrupt debugMap -> LoadFile false + stackTrace passthrough
            assert not c.request("launch", {})["success"]
            bad_dmap = root / "corrupt.debug.json"
            bad_dmap.write_text("{invalid json", encoding="utf-8")
            assert c.request("launch", {"program": str(fake_exe), "debugMap": str(bad_dmap), "nullField": None})["success"]
            c.wait_event("stopped")
            assert c.request("stackTrace", {"threadId": 1})["success"]

            # Launch broken .k -> K build failed (also hits --stdlib & --cc forwarding)
            br = c.request("launch", {"program": str(bad_k), "buildArgs": ["-O0"]})
            assert not br["success"] and "K build failed" in br.get("message", ""), br

            # Launch prebuilt exe using implicit `<prog>.debug.json` (L2711)
            implicit_exe = root / "implicit_app"
            implicit_exe.write_text("dummy", encoding="utf-8")
            (root / "implicit_app.debug.json").write_text(dmap_path.read_text(encoding="utf-8"), encoding="utf-8")
            lr = c.request("launch", {"program": str(implicit_exe), "ratio": 1.5, "nullOpt": None})
            assert lr["success"]
            c.wait_event("stopped")

            # Breakpoints (with source + without source to hit GetMut nullptr) + function breakpoints + configurationDone
            assert c.request("setBreakpoints", {"breakpoints": [{"line": 1}]})["success"]
            assert c.request("setBreakpoints", {"source": {"path": str(bad_k)}, "breakpoints": [{"line": 1}]})["success"]
            fb = c.request("setFunctionBreakpoints", {"breakpoints": [{"name": "user_fn"}]})
            assert fb["success"] and len(fb["body"]["breakpoints"]) == 1
            assert c.request("configurationDone")["success"]

            # stackTrace + scopes + variables (Locals + Globals + child Fields + paged Elements + passthrough)
            st = c.request("stackTrace", {"threadId": 1, "startFrame": 0, "levels": 10})
            assert st["success"] and st["body"]["stackFrames"][0]["name"] == "main"
            fid = st["body"]["stackFrames"][0]["id"]

            sc = c.request("scopes", {"frameId": fid})
            assert sc["success"] and len(sc["body"]["scopes"]) == 2
            locals_ref = sc["body"]["scopes"][0]["variablesReference"]
            globals_ref = sc["body"]["scopes"][1]["variablesReference"]

            # Unknown frame scopes & unknown variable ref passthrough
            assert c.request("scopes", {"frameId": 999})["success"]
            assert c.request("variables", {"variablesReference": 200})["success"]

            lvars = c.request("variables", {"variablesReference": locals_ref})
            assert lvars["success"]
            vmap = {v["name"]: v for v in lvars["body"]["variables"]}
            assert vmap["x"]["value"] == "-42"
            assert vmap["u"]["value"] == "100"
            assert vmap["uv"]["value"] == "300"
            assert vmap["bt"]["value"] == "true" and vmap["bf"]["value"] == "false"
            assert vmap["e_unit"]["value"] == "geo::Shape.None"
            assert "geo::Shape.Circle" in vmap["e_pay"]["value"]
            assert "invalid tag 99" in vmap["e_bad"]["value"]
            assert vmap["s_empty"]["value"] == '""'
            assert vmap["s_neg"]["value"] == "<invalid length>"
            assert vmap["s_null"]["value"] == "<null data>"
            assert vmap["a_empty"]["value"] == "[]"
            assert vmap["rp_null"]["value"] == "null"
            assert vmap["rel_n"]["value"] == "null"
            assert vmap["rv_n"]["value"] == "null"
            assert vmap["rel_p"]["value"] == "888"
            assert vmap["rv_p"]["value"] == "888"
            assert vmap["rel_s"]["value"] == "1234"
            assert vmap["rv_s"]["value"] == "4321"
            assert vmap["unavail"]["value"] == "<unavailable>"
            assert vmap["unread"]["value"] == "<unreadable>"
            assert "..." in vmap["deep"]["value"]

            # Expand struct fields, root struct fields, enum fields, fixed/var array elements with paging
            for key in ("pt", "bs", "rb", "e_pay", "be_val", "afix", "alim_nb", "alim_b", "aresiz", "avar_v", "avar_f", "s_long"):
                ref = vmap[key]["variablesReference"]
                if ref > 0:
                    ch = c.request("variables", {"variablesReference": ref, "start": 0, "count": 4})
                    assert ch["success"], (key, ch)

            # Globals (valid + <unavailable>)
            gvars = c.request("variables", {"variablesReference": globals_ref})
            assert gvars["success"]
            gmap = {v["name"]: v for v in gvars["body"]["variables"]}
            assert gmap["g_val"]["value"] == "500"
            assert gmap["g_missing"]["value"] == "<unavailable>"

            # Exhaustive KWatchParser expression tests
            watch_cases = [
                # Literals & escapes
                ("true", "true"), ("false", "false"), ("null", "null"),
                ("0x1A_2b", "6699"), ("0b1010_0101", "165"), ("3.5", "3.5"),
                ("'z'", "122"), ("'\\n'", "10"), ("'\\r'", "13"), ("'\\t'", "9"),
                ("'\\0'", "0"), ("'\\\\'", "92"), ("'\\''", "39"), ("'\\\"'", "34"),
                ("'\\x41'", "65"), ("'\\x6f'", "111"), ("'\\x4F'", "79"),
                ('"a\\n\\r\\t\\0\\\\\\"\\\'\\x41"', None),
                # Unary ops
                ("-x", "42"), ("+x", "-42"), ("-u", "-100"), ("-f64v", "-2.25"),
                ("!bt", "false"), ("!bf", "true"), ("~x", "41"), ("~u", None),
                ("*rp", None),
                # Casts across every primitive type
                ("x as i8", "-42"), ("x as i16", "-42"), ("x as i32", "-42"), ("x as i64", "-42"),
                ("u as u8", "100"), ("u as u16", "100"), ("u as u32", "100"), ("u as u64", "100"),
                ("x as f32", "-42"), ("x as f64", "-42"), ("f64v as i64", "2"), ("f64v as u64", "2"),
                ("bt as i64", "1"), ("bf as u8", "0"), ("x as bool", "true"), ("f64v as bool", "true"),
                # Int / UInt / Float binary arithmetic, bitwise, shifts
                ("x + 10", "-32"), ("x - 10", "-52"), ("x * 2", "-84"), ("x / 2", "-21"), ("x % 5", "-2"),
                ("u + 5", "105"), ("u - 5", "95"), ("u * 2", "200"), ("u / 4", "25"), ("u % 7", "2"),
                ("u & 15", "4"), ("u | 3", "103"), ("u ^ 15", "107"),
                ("x & 15", "6"), ("x | 1", "-41"), ("x ^ 1", "-41"),
                ("u << 2", "400"), ("u >> 2", "25"), ("x << 1", "-84"), ("x >> 1", "-21"),
                ("u_big + 1", None), ("u_big - 1", None),
                ("f64v + 1.25", "3.5"), ("f64v - 0.25", "2"), ("f64v * 2.0", "4.5"), ("f64v / 2.0", "1.125"),
                # Relational & equality (int, uint, float, str, bool, optional/null, enum)
                ("x < 0", "true"), ("x <= -42", "true"), ("x > 0", "false"), ("x >= -42", "true"),
                ("x < u", "true"), ("u < u_big", "true"), ("u_big > x", "true"), ("u > x", "true"),
                ("u < 200", "true"), ("u > 50", "true"), ("u == 100", "true"), ("x == -42", "true"),
                ("rp == rp", "true"), ("rp == rp_null", "false"), ("rp_null == rp_null", "true"),
                ("f64v < 3.0", "true"), ("f64v <= 2.25", "true"), ("f64v > 1.0", "true"), ("f64v >= 2.25", "true"),
                ("f64v == 2.25", "true"), ("f32v + 1.0", "2.5"),
                ("1.5e+2", "150"), ("2.5e-1", "0.25"), ("18446744073709551615", "18446744073709551615"),
                ("u + u", "200"), ("u - u", "0"), ("u * u", "10000"), ("u / u", "1"), ("u % u", "0"),
                ("u & u", "100"), ("u | u", "100"), ("u ^ u", "0"),
                ("uv + 1", "301"),
                ("*rel_s", "1234"), ("*rel_p", "888"), ("rel_n == null", "true"), ("rel_s + 1", "1235"),
                ("*rv_s", "4321"), ("*rv_p", "888"), ("rv_n == null", "true"), ("rv_s + 1", "4322"),
                ("*rel_bp", None), ("*rv_bp", None), ("dp_pt", None), ("be_val.v2", "42"),
                ('"abc" < "abd"', "true"), ('"abc" <= "abc"', "true"), ('"abd" > "abc"', "true"), ('"abc" >= "abc"', "true"),
                ('"abc" == "abc"', "true"), ('"abc" != "xyz"', "true"),
                ("bt == true", "true"), ("bt != bf", "true"),
                ("rp_null == null", "true"), ("rp != null", "true"),
                ("e_unit == .None", "true"), (".None == e_unit", "true"),
                ("e_pay == Shape.Circle", "true"), ("e_pay != .None", "true"),
                ("5 < u", "true"), ('s_huge == "nope"', "false"),
                ("afix[u_zero]", "10"),
                ("0x8000000000000000", "9223372036854775808"),
                ("0b1000000000000000000000000000000000000000000000000000000000000000", "9223372036854775808"),
                # Logical short-circuit
                ("false && (1 / 0 == 0)", "false"), ("true || (1 / 0 == 0)", "true"),
                ("false && x == 1", "false"), ("true || x == 1", "true"),
                ("true && bt", "true"), ("false || bf", "false"),
                ("true && unread", None), ("false || unread", None),
                ("zero_v", "42"), ("x as 1", None), ("no_such_ident", None),
                # Postfix: .len, struct/bytes/root/enum fields, indexing fixed/var arrays, parens
                ("afix.len", "3"), ("alim_nb.len", "2"), ("alim_b.len", "2"),
                ("aresiz.len", "2"), ("avar_v.len", "2"), ("avar_f.len", "2"), ("s_esc.len", "10"),
                ("afix[1]", "20"), ("avar_v[1]", "300"), ("avar_f[0]", "9"),
                ("pt.x + pt.y", "7"), ("rp.x", "3"), ("bs.b", "99"), ("rb.val", "777"),
                ("e_pay.r", "55"), ("be_val.v", "300"), ("(x + 50) * 2", "16"),
                ("g_val", "500"), ("alias_g", "500"), ("ind_x", "-42"), ("dp_pt.y", "4"),
                # Error/fallback expressions (exercise parser error paths + C identifier rewrite L2959)
                ("rp_null + 1", None), ('afix["bad"]', None), ("x.foo", None), ('-"hi"', None),
                ("bt < bf", None), ('1 < "a"', None), ("bt + 1", None), ('f64v + "a"', None),
                ('1 == "a"', None), ("unread_sl.len", None), ("x.len", None), ("1 + 2 extra_tok", None),
                ("e_unit == 1", None), ("unread + 1", None), ("unread == 1", None),
                ("1 / 0", None), ("1 % 0", None), ("u / 0", None), ("u % 0", None),
                ("i_min / -1", None), ("i_min % -1", None), ("1 << 65", None), ("f64v % 2.0", None),
                ("afix[-1]", None), ("afix[99]", None), ("*rp_null", None), ("!x", None), ("~f64v", None),
                ('"\\q"', None), ('"\\xZZ"', None), ('"\\x1"', None), ("x as bogus", None), ('"hi" as i64', None),
                ("x + c_unknown_sym + g_val + ind_x + pt.x", None),
            ]
            for expr, expected in watch_cases:
                ev = c.request("evaluate", {"frameId": fid, "expression": expr, "context": "watch"})
                assert ev["success"], (expr, ev)
                if expected is not None:
                    assert ev["body"]["result"] == expected, (expr, ev["body"]["result"], expected)

            # Backend events: auto-step-out past <k-generated>, auto-continue past <k-generated>, k_fail exception, C-only stack
            def wait_output(want: str):
                while True:
                    oev = c.wait_event("output")
                    if want in oev["body"].get("output", ""):
                        return oev

            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_step_glue_with_k__"})["success"]
            wait_output("mock_stepOut")
            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_step_glue_no_k__"})["success"]
            wait_output("mock_continue")
            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_events__"})["success"]
            wait_output("hi\n")
            c.wait_event("continued")

            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_k_fail__"})["success"]
            sev = c.wait_event("stopped")
            assert sev["body"]["reason"] == "exception", sev
            assert "bounds check failed" in sev["body"].get("text", ""), sev
            ei = c.request("exceptionInfo", {"threadId": 1})
            assert ei["success"] and ei["body"]["exceptionId"] == "klang_runtime_error"
            st_ex = c.request("stackTrace", {"threadId": 1})
            assert st_ex["success"] and st_ex["body"]["stackFrames"]

            # k_panic C-string message path
            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_k_panic__"})["success"]
            pev = c.wait_event("stopped")
            assert pev["body"]["reason"] == "exception" and "explicit panic cstr" in pev["body"].get("text", ""), pev

            # Out-of-range synthetic line clamping (L2826-2828)
            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_out_of_range__"})["success"]
            c.wait_event("stopped")
            st_clamp = c.request("stackTrace", {"threadId": 1})
            assert st_clamp["success"] and st_clamp["body"]["stackFrames"][0]["line"] == 10

            # C-only fallback stackTrace
            assert c.request("evaluate", {"frameId": 0, "expression": "__trigger_c_only__"})["success"]
            c.wait_event("stopped")
            st_c = c.request("stackTrace", {"threadId": 1})
            assert st_c["success"] and st_c["body"]["stackFrames"][0]["name"] == "external_c_fn"

            # Passthrough commands + terminate + disconnect
            assert c.request("threads")["success"]
            assert c.request("next", {"threadId": 1})["success"]
            assert c.request("terminate")["success"]
            assert c.request("disconnect", {"terminateDebuggee": True})["success"]
        finally:
            c.close()

        # 5. Clean ClientEof shutdown & BackendEof mid-request disconnect on all handlers
        c_eof = DapClient([str(exe), "dap", "--lldb-dap", str(mock_bin)], env=env)
        try:
            assert c_eof.request("initialize", {"adapterID": "klang"})["success"]
            disc = c_eof.request("evaluate", {"frameId": 0, "expression": "__trigger_disconnect_now__"})
            assert not disc["success"] and "backend disconnected" in disc.get("message", "")
            # Exercise backend-disconnected branches on every remaining handler
            assert not c_eof.request("launch", {"program": str(fake_exe)})["success"]
            assert not c_eof.request("setBreakpoints", {"breakpoints": []})["success"]
            assert not c_eof.request("setFunctionBreakpoints", {"breakpoints": []})["success"]
            assert not c_eof.request("configurationDone")["success"]
            assert not c_eof.request("stackTrace", {"threadId": 1})["success"]
            assert not c_eof.request("scopes", {"frameId": 1})["success"]
            assert not c_eof.request("variables", {"variablesReference": 200})["success"]
            assert not c_eof.request("threads")["success"]
        finally:
            c_eof.close()

        # 5b. Disconnect before initialize (!backend_started branch L3019)
        c_pre = DapClient([str(exe), "dap", "--lldb-dap", str(mock_bin)], env=env)
        try:
            assert c_pre.request("disconnect")["success"]
        finally:
            c_pre.close()

        # 5c. Launch a `.k` source file directly (auto-build + InstallFailureBreakpoints on configurationDone)
        k_auto = Path(td) / "auto_launch.k"
        k_auto.write_text("fn main() { let v = 1 + 2; assert(v == 3); }\n", encoding="utf-8")
        c_auto = DapClient([str(exe), "dap", "--lldb-dap", str(mock_bin)], env=env)
        try:
            assert c_auto.request("initialize", {"adapterID": "klang"})["success"]
            launch = c_auto.request("launch", {"program": str(k_auto)})
            assert launch["success"], launch
            c_auto.wait_event("initialized")
            assert c_auto.request("configurationDone")["success"]
            assert c_auto.request("disconnect")["success"]
        finally:
            c_auto.close()

        # Some adapters acknowledge launch only after configurationDone.
        from dap_protocol import DapClient as ProtocolClient

        c_deferred = ProtocolClient([str(exe), "dap", "--lldb-dap", str(mock_bin)],
                                    env=dict(mock_env, K_MOCK_DAP_MODE="deferred_launch"))
        try:
            assert c_deferred.request("initialize", {"adapterID": "klang"})["success"]
            launch_seq = c_deferred.send("launch", {"program": str(fake_exe)})
            c_deferred.wait_event("initialized", launch_seq)
            assert c_deferred.request("configurationDone")["success"]
            assert c_deferred.wait_response(launch_seq, "launch")["success"]
        finally:
            c_deferred.close()

        # 6. Fault-injected FindLldbDap not-found path (active in K_COVERAGE_BUILD)
        c_nofind = DapClient([str(exe), "dap"], env=dict(os.environ, K_TEST_FAULT_INJECT="dap.no_lldb_dap"))
        try:
            resp = c_nofind.request("initialize", {"adapterID": "klang"})
            if not resp["success"]:
                assert "cannot find lldb-dap" in resp.get("message", "")
        finally:
            c_nofind.close()
        subprocess.run([str(exe), "dap", "--probe"],
                       env=dict(os.environ, K_TEST_FAULT_INJECT="dap.no_lldb_dap"),
                       capture_output=True, text=True)
        subprocess.run([str(exe), "dap", "--probe"],
                       env=dict(os.environ, K_TEST_FAULT_INJECT="dap.no_xcrun", PATH=""),
                       capture_output=True, text=True)

    print("dap_mock ok")
    return True


if __name__ == "__main__":
    exe = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("build/k")
    run_mock_dap_suite(exe)
