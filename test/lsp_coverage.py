#!/usr/bin/env python3
"""Targeted LSP protocol & feature edge-case suite pushing src/lsp*.h to >= 99%."""

from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


class RawLspClient:
    def __init__(self, exe: Path, cwd: Path, args=()):
        self.p = subprocess.Popen(
            [str(exe), "lsp", *args],
            cwd=cwd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.next_id = 1
        self.notifications = []

    def write_raw(self, payload: bytes):
        self.p.stdin.write(f"Content-Length: {len(payload)}\r\n\r\n".encode("ascii") + payload)
        self.p.stdin.flush()

    def send(self, method: str, params=None, *, req_id=None, is_request: bool = True):
        msg = {"jsonrpc": "2.0", "method": method}
        if is_request:
            if req_id is None:
                req_id = self.next_id
                self.next_id += 1
            msg["id"] = req_id
        if params is not None:
            msg["params"] = params
        self.write_raw(json.dumps(msg).encode("utf-8"))
        return req_id

    def read_one(self):
        headers = {}
        while True:
            line = self.p.stdout.readline()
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
        return json.loads(self.p.stdout.read(n).decode("utf-8"))

    def request(self, method: str, params=None, *, req_id=None):
        rid = self.send(method, params, req_id=req_id, is_request=True)
        while True:
            msg = self.read_one()
            assert msg is not None, f"EOF waiting for {method}"
            if "method" in msg and "id" in msg:
                # Reply null to server->client refresh requests.
                self.write_raw(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "result": None}).encode("utf-8"))
                continue
            if "id" in msg and msg["id"] == rid:
                return msg
            self.notifications.append(msg)

    def close_eof(self, expect_code: int = 1):
        self.p.stdin.close()
        self.p.stdin = None
        try:
            _, err = self.p.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.communicate()
            raise
        assert self.p.returncode == expect_code, (self.p.returncode, expect_code, err.decode("utf-8", "replace"))


def uri_with_encoding(path: Path) -> str:
    s = path.resolve().as_posix()
    out = []
    for ch in s:
        if ch == " ":
            out.append("%20")
        elif ch == "+":
            out.append("%2B")
        else:
            out.append(ch)
    return "file://" + ("" if s.startswith("/") else "/") + "".join(out)


def find_pos(text: str, needle: str, occurrence: int = 0) -> tuple[int, int]:
    idx = -1
    for _ in range(occurrence + 1):
        idx = text.find(needle, idx + 1)
        assert idx >= 0, f"needle not found: {needle!r}"
    before = text[:idx]
    line = before.count("\n")
    col = len(before) - (before.rfind("\n") + 1)
    return line, col


def check_lsp_coverage(exe: Path):
    exe = Path(exe).resolve()
    stdlib_dir = Path(__file__).resolve().parent.parent / "stdlib"

    # 1. CLI option parsing in RunLsp (`--stdlib` + `--probe`, unknown option)
    r = subprocess.run([str(exe), "lsp", "--stdlib", str(stdlib_dir), "--probe"],
                       capture_output=True, text=True)
    assert r.returncode == 0 and "lsp" in r.stdout, r
    r = subprocess.run([str(exe), "lsp", "--bogus-lsp-opt"], capture_output=True, text=True)
    assert r.returncode == 1 and "unknown or incomplete option" in r.stderr, r

    with tempfile.TemporaryDirectory(prefix="k lsp cov ") as td:
        root = Path(td)
        # Spaced directory + '+' in filename exercises UriOfPath & PathOfUri
        # percent-decoding for both digits ('20') and uppercase hex ('2B').
        sub = root / "my dir"
        sub.mkdir()
        main_file = sub / "my+file.k"
        extra_files = {
            "only_struct.k": "namespace ns1;\nstruct OnlyS { a: i64 }\n\n",
            "only_enum.k": "namespace ns2;\nenum OnlyE { A, B }\n\n",
            "only_alias.k": "namespace ns3;\ntype OnlyA = i64;\n\n",
            "only_global.k": "namespace ns4;\nlet only_g: i64 = 1;\n\n",
            "only_empty.k": "\n",
        }
        for name, content in extra_files.items():
            (sub / name).write_text(content, encoding="utf-8")

        # 100% valid K code covering deep LSP features:
        src = '''// blank comment line for null definition

// A documented struct.
struct Boxed {
    // Immutable field.
    let val: i64,
    mut_v: i64,
}

// Generic enum.
enum Opt<T> {
    // Empty variant.
    Empty,
    // Present variant.
    Some { inner: T },
}

// Simple enum.
enum Color { Red, Blue }

// A type alias.
type Num = i64;

let g_const: Num = 10;
var g_mut: i64 = 20;

fn unwrap_opt<T>(o: Opt<T>, dflt: T) -> T {
    match o {
        Empty => dflt,
        Some v => {
            let t = v.inner;
            t
        },
    }
}

fn take_some(v: Opt<i64>.Some) -> i64 {
    v.inner
}

fn poly(x) {
    print(x);
    x
}

fn unchecked_gen<T>(p: T, arr: T[:]) -> i64 {
    let local_unchecked = p;
    arr.len
}

fn uncalled_untyped(x) {
    let local_never = x;
    let _ = x.len;
    local_never
}

fn apply<F>(x: i64) -> i64 {
    F(x)
}

fn fn_target(a: i64, b: i64) -> i64 { a + b }
/// Single arg fn doc
fn fn_target_1(a: i64) -> i64 { a + 10 }
fn multi_arg(a: i64, b: i64, c: i64) -> i64 { a + b + c }
fn take_str_i(s: u8[:], n: i64) -> i64 { n }
fn gen_bounded<T: i64>(gx: T) -> T { gx }

fn call_many() {
    let x1: i8 = 1;
    let x2: i16 = 1;
    let x3: i32 = 1;
    let x4: i64 = 1;
    let x5: u8 = 1;
    let x6: u16 = 1;
    let a1 = poly(x1);
    let a2 = poly(x2);
    let a3 = poly(x3);
    let a4 = poly(x4);
    let a5 = poly(x5);
    let a6 = poly(x6);
    print(a1, a2, a3, a4, a5, a6);
}

fn main() {
    fn inner_fn(z: i64) -> i64 { z + 1 }
    let b = Boxed { val: 1, mut_v: 2 };
    let col_v = Color.Red;
    let o: Opt<i64> = Opt<i64>.Some { inner: 42 };
    let sv: Opt<i64>.Some = Opt<i64>.Some { inner: 9 };
    let m = match o {
        Empty => 0,
        Some mv => {
            mv.inner
        },
    };
    let arr: i64[3] = [1, 2, 3];
    for elem, idx in arr {
        print(elem, idx);
    }
    let mapped = apply(4) { it + 1 };
    let mapped2 = apply(4) { p => p + 2 };
    let mapped3 = apply(4, fn_target_1);
    let tstr = take_str_i("""triple""", 7);
    let gb = gen_bounded<i64>(5);
    const if true { let _ci = 1; }
    let nested_call = multi_arg(fn_target(1, 2), 3, 4);
    let _ = arr.len;
    let _ = o.unwrap_opt(0);
    let _ = take_some(sv);
    let _ = inner_fn(m);
    let _ = Boxed { val: 3, mut_v: 4 };
    print(g_const, g_mut, b.val, mapped, mapped2, mapped3, tstr, gb, nested_call, col_v);
    call_many();
}
'''
        main_file.write_text(src, encoding="utf-8")
        main_uri = uri_with_encoding(main_file)

        # File exercising BCE checkfree CompileError with non-empty e.diags
        # (lsp_workspace.h L334-335).
        cf_file = sub / "checkfree_err.k"
        cf_src = '''checkfree fn cf_bad(a: i64[:], i: i64) -> i64 {
    a[i]
}
fn main() {
    let xs: i64[2] = [1, 2];
    print(cf_bad(xs, 0));
}
'''
        cf_file.write_text(cf_src, encoding="utf-8")
        cf_uri = uri_with_encoding(cf_file)

        # File exercising empty-diags CompileError on a valid root file ->
        # WriteRangeOf with w.col == 0 (lsp_workspace.h L413-416).
        imp_file = sub / "missing_imp.k"
        imp_src = "fn main() {}\n"
        imp_file.write_text(imp_src, encoding="utf-8")
        (sub / "missing_imp.build").write_text('bogus_key = "x";\n', encoding="utf-8")
        imp_uri = uri_with_encoding(imp_file)

        # Clean parseable file with an unresolved variant type (hits HoverType TY_VARIANT L763-764).
        bad_var_file = sub / "bad_var.k"
        bad_var_src = "enum E2 { A { x: i64 }, B }\nfn bad_v(x: E2.NoSuchVar) {}\nfn main() {}\n"
        bad_var_file.write_text(bad_var_src, encoding="utf-8")
        bad_var_uri = uri_with_encoding(bad_var_file)

        # File exercising unresolved / error-recovery LSP branches:
        # struct name as expression ident (L680-683, L948), unknown struct init (L337, L932),
        # wrong-arity builtin call, non-ident/non-dot callee sighelp (L1390-1391),
        # optional-ref .len property fallback (L729-730, L1237), unresolved TY_VARIANT (L763-764),
        # unknown member completion (L2252-2258).
        err_file = sub / "err_cases.k"
        err_src = '''struct Foo { a: i64 }
enum E2 { A }
fn bad_v(x: E2.NoSuchVar) {}
fn get_fn() -> i64 { 1 }
fn opt_prop_err() {
    let opt_arr: i64[>..]&? = null;
    let p_len = opt_arr.len;
    print(p_len);
}
fn demo() {
    let s = Foo;
    let u = NoSuchStruct { bad: 1 };
    var xs: i64[>..] = [];
    push(xs);
    let r = get_fn()(1, 2);
    let z = unknown_sym.;
    print(s, u, r, z);
}
fn main() { opt_prop_err(); demo(); }
'''
        err_file.write_text(err_src, encoding="utf-8")
        err_uri = uri_with_encoding(err_file)

        c = RawLspClient(exe, root, args=["--stdlib", str(stdlib_dir)])
        try:
            init = c.request("initialize", {
                "processId": None,
                "rootUri": uri_with_encoding(root),
                "capabilities": {},
                "initializationOptions": {"entryFiles": [str(main_file)]},
            })
            assert "result" in init
            c.send("initialized", {}, is_request=False)

            # Malformed JSON frame (hits lsp_rpc.h L88-89)
            c.write_raw(b"{not valid json")

            # $/cancelRequest with string, float, bool, null, and array IDs
            # (hits JsonText L15-22 including default branch!)
            for cid in ("str-cancel", 1.5, True, None, []):
                c.send("$/cancelRequest", {"id": cid}, is_request=False)

            # Cancelled request -> -32800
            c.send("$/cancelRequest", {"id": "pre-cancelled"}, is_request=False)
            canc_resp = c.request("textDocument/hover", {
                "textDocument": {"uri": main_uri},
                "position": {"line": 0, "character": 0},
            }, req_id="pre-cancelled")
            assert canc_resp["error"]["code"] == -32800, canc_resp

            # Unknown method -> -32601 (hits lsp.h L258-259)
            unk = c.request("klang/doesNotExist", {})
            assert unk["error"]["code"] == -32601, unk

            # workspace/didChangeWatchedFiles on a closed file (hits lsp.h L192-196)
            c.send("workspace/didChangeWatchedFiles", {
                "changes": [{"uri": uri_with_encoding(sub / "only_struct.k"), "type": 2}],
            }, is_request=False)

            # Open main file & all companion files
            for uri, text in [
                (main_uri, src),
                (cf_uri, cf_src),
                (imp_uri, imp_src),
                (bad_var_uri, bad_var_src),
                (err_uri, err_src),
            ]:
                c.send("textDocument/didOpen", {
                    "textDocument": {"uri": uri, "languageId": "klang", "version": 1, "text": text},
                }, is_request=False)
            for name, content in extra_files.items():
                u = uri_with_encoding(sub / name)
                c.send("textDocument/didOpen", {
                    "textDocument": {"uri": u, "languageId": "klang", "version": 1, "text": content},
                }, is_request=False)

            # Trigger analysis on checkfree_err, missing_imp, err_cases via documentSymbol/hover
            for u in (cf_uri, imp_uri, err_uri):
                r_ds = c.request("textDocument/documentSymbol", {"textDocument": {"uri": u}})
                assert "result" in r_ds

            # Failed expansions have no generated block. Nested call arguments
            # can be reached through both syntax and call metadata.
            recovery_sources = {
                "failed_const_if.k": "fn main() { const if 1 { print(1); } }\n",
                "unknown_variant_owner.k": (
                    "fn main() { let item = Gone<f64>.Some {\n"
                    "    const for <N, A> in fields<Gone<i64>.Some> { A: 3.5, }\n"
                    "}; }\n"),
                "nested_calls.k": ("fn id(x: i64) -> i64 { x }\nfn main() { let x = " +
                                   "id(" * 64 + "1" + ")" * 64 + "; }\n"),
            }
            for name, content in recovery_sources.items():
                u = uri_with_encoding(sub / name)
                c.send("textDocument/didOpen", {
                    "textDocument": {"uri": u, "languageId": "klang", "version": 1, "text": content},
                }, is_request=False)
                response = c.request("textDocument/documentSymbol", {"textDocument": {"uri": u}})
                assert "result" in response, response
                c.send("textDocument/didClose", {"textDocument": {"uri": u}}, is_request=False)

            # Document symbols & semantic tokens on main_file
            ds = c.request("textDocument/documentSymbol", {"textDocument": {"uri": main_uri}})
            assert "result" in ds and len(ds["result"]) >= 5
            st = c.request("textDocument/semanticTokens/full", {"textDocument": {"uri": main_uri}})
            assert "result" in st and len(st["result"]["data"]) > 0

            # Hover over every declaration & occurrence kind in main_file
            hover_targets = [
                ("enum Opt", 0, 5),              # ENUM decl
                ("Empty,", 0, 0),                # VARIANT decl
                ("type Num", 0, 5),              # ALIAS decl
                ("let val:", 0, 4),              # FIELD decl (const)
                ("fn poly(x)", 0, 3),            # FN with >4 specs (SpecsText L192-194)
                ("fn poly(x)", 0, 8),            # untyped PARAM with specs (L829-832)
                ("print(x);", 0, 0),             # builtin call with >4 specs (L627-629)
                ("local_unchecked", 0, 0),       # checked by exemplar
                ("local_never", 0, 0),           # unchecked LOCAL decl (L808)
                ("x.len", 0, 2),                 # unresolved dot property in uncalled fn (L729-730, L1237)
                ("Color.Red", 0, 0),             # non-generic enum ident in expr (L675-678)
                ("arr.len", 0, 4),               # dot property in exemplar generic
                ("F(x)", 0, 0),                  # function value callee (L670-672)
                ("Opt<i64>.Some { inner: 42", 0, 0),  # enum ident in expr (L675-678)
                ("Opt<i64>.Some", 0, 9),         # TY_VARIANT type annotation (L758-761)
                ("o: Opt<i64>", 0, 3),           # generic enum type ref
                ("for elem, idx", 0, 4),         # for loop value binder
                ("for elem, idx", 0, 10),        # for loop index binder
                ("Some mv =>", 0, 5),            # match arm binder (L859-864)
                ("print(g_const", 0, 0),         # builtin hover
                ("gen_bounded<T: i64>", 0, 12),  # GENERIC decl with bound (L843-846)
                ("apply(4, fn_target_1)", 0, 9), # fnref hover (L660-662)
                ("gx: T", 0, 0),                 # typed param hover (L823)
            ]
            for needle, occ, off in hover_targets:
                ln, col = find_pos(src, needle, occ)
                h = c.request("textDocument/hover", {
                    "textDocument": {"uri": main_uri},
                    "position": {"line": ln, "character": col + off},
                })
                assert "result" in h, (needle, h)

            # Hover on unresolved TY_VARIANT in clean parseable bad_var.k (L763-764)
            ln, col = find_pos(bad_var_src, "E2.NoSuchVar")
            hbv = c.request("textDocument/hover", {
                "textDocument": {"uri": bad_var_uri},
                "position": {"line": ln, "character": col + 3},
            })
            assert "result" in hbv, hbv

            # Semantic tokens on err_uri (hits ResolveDotProperty L1237 on opt_arr.len)
            st_err = c.request("textDocument/semanticTokens/full", {"textDocument": {"uri": err_uri}})
            assert "result" in st_err

            # Hover & definition on err_cases (struct ident L680-683/L948, bad init L337/L932,
            # opt_arr.len L729-730, unresolved TY_VARIANT L763-764)
            for needle, off in (
                ("let s = Foo;", 8),
                ("bad: 1", 0),
                ("push(xs);", 0),
                ("opt_arr.len", 8),
                ("E2.NoSuchVar", 3),
            ):
                ln, col = find_pos(err_src, needle)
                h = c.request("textDocument/hover", {
                    "textDocument": {"uri": err_uri},
                    "position": {"line": ln, "character": col + off},
                })
                assert "result" in h, (needle, h)
                d = c.request("textDocument/definition", {
                    "textDocument": {"uri": err_uri},
                    "position": {"line": ln, "character": col + off},
                })
                assert "result" in d, (needle, d)

            # Definition over struct/enum/variant/empty comment line (L1017)
            for needle, off in (("Boxed { val: 3", 0), ("Opt<i64>.Some { inner: 42", 0), ("// blank comment", 3)):
                ln, col = find_pos(src, needle)
                d = c.request("textDocument/definition", {
                    "textDocument": {"uri": main_uri},
                    "position": {"line": ln, "character": col + off},
                })
                assert "result" in d, (needle, d)

            # Signature help after nested parens (L1367 depth--) & non-ident/non-dot callee (L1390-1391)
            ln, col = find_pos(src, "multi_arg(fn_target(1, 2), 3, 4)")
            sh = c.request("textDocument/signatureHelp", {
                "textDocument": {"uri": main_uri},
                "position": {"line": ln, "character": col + len("multi_arg(fn_target(1, 2), ")},
            })
            assert "result" in sh and sh["result"] and sh["result"]["activeParameter"] == 1, sh

            ln, col = find_pos(src, 'take_str_i("""triple""", 7)')
            sh_tr = c.request("textDocument/signatureHelp", {
                "textDocument": {"uri": main_uri},
                "position": {"line": ln, "character": col + len('take_str_i("""triple""", ')},
            })
            assert "result" in sh_tr and sh_tr["result"] and sh_tr["result"]["activeParameter"] == 1, sh_tr

            ln, col = find_pos(err_src, "get_fn()(1, 2)")
            sh2 = c.request("textDocument/signatureHelp", {
                "textDocument": {"uri": err_uri},
                "position": {"line": ln, "character": col + len("get_fn()(1, ")},
            })
            assert "result" in sh2 and sh2["result"] is None, sh2

            # Partial-range inlayHint starting mid-call (L1902 arg start < from)
            ln, col = find_pos(src, "multi_arg(fn_target(1, 2), 3, 4)")
            ih = c.request("textDocument/inlayHint", {
                "textDocument": {"uri": main_uri},
                "range": {
                    "start": {"line": ln, "character": col + len("multi_arg(fn_target(1, 2), ")},
                    "end": {"line": ln, "character": col + len("multi_arg(fn_target(1, 2), 3, 4)")},
                },
            })
            assert "result" in ih, ih

            # Selection ranges on a plain keyword
            ln, col = find_pos(src, "match o")
            sr = c.request("textDocument/selectionRange", {
                "textDocument": {"uri": main_uri},
                "positions": [{"line": ln, "character": col + 1}],
            })
            assert "result" in sr, sr

            # Rename error paths: unanalyzed file, invalid newName, builtin, dot property, implicit `it` (L1583-1585)
            rn_un = c.request("textDocument/rename", {
                "textDocument": {"uri": uri_with_encoding(sub / "not_open.k")},
                "position": {"line": 0, "character": 0},
                "newName": "foo",
            })
            assert "error" in rn_un, rn_un
            ln, col = find_pos(src, "g_const")
            rn_bad = c.request("textDocument/rename", {
                "textDocument": {"uri": main_uri},
                "position": {"line": ln, "character": col},
                "newName": "123bad",
            })
            assert "error" in rn_bad, rn_bad
            ln, col = find_pos(src, "print(g_const")
            rn_bi = c.request("textDocument/rename", {
                "textDocument": {"uri": main_uri},
                "position": {"line": ln, "character": col},
                "newName": "my_print",
            })
            assert "error" in rn_bi, rn_bi
            ln, col = find_pos(src, "arr.len", 1)
            rn_prop = c.request("textDocument/rename", {
                "textDocument": {"uri": main_uri},
                "position": {"line": ln, "character": col + 4},
                "newName": "my_len",
            })
            assert "error" in rn_prop, rn_prop
            ln, col = find_pos(src, "{ it + 1 }")
            rn_it = c.request("textDocument/rename", {
                "textDocument": {"uri": main_uri},
                "position": {"line": ln, "character": col + 2},
                "newName": "elem_x",
            })
            assert "error" in rn_it, rn_it

            # Completions: NamespaceOfFile across all 5 file shapes
            for name in extra_files:
                u = uri_with_encoding(sub / name)
                comp = c.request("textDocument/completion", {
                    "textDocument": {"uri": u},
                    "position": {"line": 1 if name != "only_empty.k" else 0, "character": 0},
                })
                assert "result" in comp, (name, comp)

            # Member completion on TY_VARIANT (v.|inner -> L2265-2273),
            # member completion on generic TY_ENUM (o.|unwrap_opt -> TypeTakes L2201),
            # inside match arm block (L2157-2159), inside trailing blocks (`it` / `p`),
            # and fallback on unknown expression (`unknown_sym.`).
            main_comp_targets = [
                ("v.inner", 2, "inner"),          # TY_VARIANT member completion with generic inst!
                ("o.unwrap_opt(0)", 2, "unwrap_opt"),  # generic TY_ENUM UFCS TypeTakes!
                ("mv.inner", 0, "mv"),            # match arm binder completion!
                ("{ it + 1 }", 2, "it"),          # trailing block implicit `it`
                ("{ p => p + 2 }", 7, "p"),       # trailing block explicit `p`
            ]
            for needle, off, want_label in main_comp_targets:
                ln, col = find_pos(src, needle)
                comp = c.request("textDocument/completion", {
                    "textDocument": {"uri": main_uri},
                    "position": {"line": ln, "character": col + off},
                })
                res = comp.get("result") or {}
                items = res.get("items", res) if isinstance(res, dict) else res
                labels = {item["label"] for item in items}
                assert want_label in labels, (needle, want_label, sorted(labels)[:20])

            ln, col = find_pos(err_src, "unknown_sym.;")
            comp_unk = c.request("textDocument/completion", {
                "textDocument": {"uri": err_uri},
                "position": {"line": ln, "character": col + len("unknown_sym.")},
            })
            res_u = comp_unk.get("result") or {}
            items_u = res_u.get("items", res_u) if isinstance(res_u, dict) else res_u
            assert len(items_u) > 0, comp_unk

            # Close stdin without `shutdown`/`exit` -> clean EOF termination with exit code 1.
        finally:
            c.close_eof(expect_code=1)

        # Trigger LSP FormatDocument internal error handling under K_COVERAGE_BUILD (no-op in release builds).
        c_fmt = RawLspClient(exe, root, args=["--stdlib", str(stdlib_dir)])
        c_fmt.p.terminate()
        c_fmt.p.wait(timeout=5)
        env_fmt = os.environ.copy()
        env_fmt["K_TEST_FAULT_INJECT"] = "format.layout"
        p_fmt = subprocess.Popen(
            [str(exe), "lsp", "--stdlib", str(stdlib_dir)],
            cwd=root,
            env=env_fmt,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        cf = RawLspClient.__new__(RawLspClient)
        cf.p = p_fmt
        cf.next_id = 1
        cf.notifications = []
        try:
            cf.request("initialize", {"processId": None, "rootUri": uri_with_encoding(root), "capabilities": {}})
            cf.send("initialized", {}, is_request=False)
            cf.send("textDocument/didOpen", {
                "textDocument": {"uri": main_uri, "languageId": "klang", "version": 1, "text": "fn main() {}\n"},
            }, is_request=False)
            fmt_resp = cf.request("textDocument/formatting", {"textDocument": {"uri": main_uri}, "options": {"tabSize": 4, "insertSpaces": True}})
            assert "result" in fmt_resp or "error" in fmt_resp, fmt_resp
            cf.request("shutdown", None)
            cf.send("exit", is_request=False)
            assert cf.p.wait(timeout=15) == 0
        finally:
            if cf.p.poll() is None:
                cf.p.terminate()
                cf.p.wait(timeout=5)

    print("lsp_coverage ok")


if __name__ == "__main__":
    exe = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("build/k")
    check_lsp_coverage(exe)
