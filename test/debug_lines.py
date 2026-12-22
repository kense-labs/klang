"""--debug source-line mapping (#line), default -O0, kept locals, and native
debugger verification (docs/design/debugging.md §3.1, §3.5, §6.6)."""
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import toolchain as tc


HELPER = """\
namespace helper;

fn step_add(v: i64, delta: i64) -> i64 {
    let bias = 2;
    let next = v + delta + bias;
    return next;
}
"""

MAIN = """\
import helper;

fn add_scaled(a: i64, b: i64) -> i64 {
    let factor = 3;
    var acc = a + b;
    while acc < 14 {
        acc = helper::step_add(acc, 1);
    }
    acc = acc * factor;
    return acc;
}

fn main() {
    let x = 8;
    let y = 3;
    let total = add_scaled(x, y);
    print(total);
}
"""


def run(argv, cwd, timeout=120):
    return subprocess.run([str(a) for a in argv], cwd=cwd, stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, errors="replace", timeout=timeout)


def check_debug_lines(exe, cc, base, jit=True):
    """Returns a short summary of what ran; raises RuntimeError on failure."""
    # Use the system temporary directory rather than `base`: on macOS, lldb's
    # debugserver can stall launching binaries located on external volumes.
    del base
    with tempfile.TemporaryDirectory(prefix="debug-lines-") as tmp:
        root = Path(tmp)
        helper = root / "helper.k"
        main = root / "dbg_main.k"
        tc.write_text(helper, HELPER)
        tc.write_text(main, MAIN)

        # 1. Release C emits no #line directives.
        rel_c = root / "rel.c"
        r = run([exe, "-o", rel_c, main], root)
        if r.returncode != 0:
            raise RuntimeError(f"release -o failed:\n{r.stdout}{r.stderr}")
        if "#line " in rel_c.read_text(encoding="utf-8"):
            raise RuntimeError("release C unexpectedly contains #line directives")

        # 2. --debug emits valid #line directives (>= 1), resets after user fns,
        #    defaults to -O0 (no inlining of add_scaled), and keeps local `factor`.
        dbg_c = root / "dbg.c"
        r = run([exe, "--debug", "-o", dbg_c, main], root)
        if r.returncode != 0:
            raise RuntimeError(f"--debug -o failed:\n{r.stdout}{r.stderr}")
        dbg_text = dbg_c.read_text(encoding="utf-8")
        line_dirs = re.findall(r'^#line (\d+) "([^"]+)"$', dbg_text, re.M)
        if not line_dirs:
            raise RuntimeError("--debug C emitted no #line directives")
        for num_s, path_s in line_dirs:
            if int(num_s) < 1:
                raise RuntimeError(f"invalid #line {num_s} in --debug C")
        files_seen = {p for _, p in line_dirs}
        if not any(p.endswith("/dbg_main.k") for p in files_seen):
            raise RuntimeError(f"--debug C missing dbg_main.k #line; saw {sorted(files_seen)}")
        if not any(p.endswith("/helper.k") for p in files_seen):
            raise RuntimeError(f"--debug C missing helper.k #line; saw {sorted(files_seen)}")
        if "<k-generated>" not in files_seen:
            raise RuntimeError("--debug C did not reset #line to <k-generated>")
        code_sec = dbg_text[dbg_text.find("/* ---- code ---- */"):]
        if "add_scaled_g(" not in code_sec or "helper_step_add_g" not in code_sec:
            raise RuntimeError("--debug alone inlined helper functions instead of implying -O0")
        if "factor_g = 3;" not in code_sec:
            raise RuntimeError("--debug dropped constant local `factor`")

        # Global fixed arrays emit several C operations per K initializer.
        # Check effective C line numbers, including number-only #line resets.
        table = root / "table.k"
        source = """struct Entry { value: i64 = 0 }
let rows: Entry[3] = [
    Entry { value: 101 },
    Entry { value: 102 },
    Entry { value: 103 },
];
fn main() { print(rows[1].value); }
"""
        tc.write_text(table, source)
        table_c = root / "table.c"
        r = run([exe, "--debug", "-o", table_c, table], root)
        if r.returncode:
            raise RuntimeError(r.stdout + r.stderr)
        filename, number = "", 0
        mapped = {}
        for line in table_c.read_text(encoding="utf-8").splitlines():
            directive = re.fullmatch(r'#line (\d+)(?: "([^"]+)")?', line)
            if directive:
                filename = directive[2] or filename
                number = int(directive[1])
                continue
            if filename.endswith("table.k") and line.strip() and line.strip() != "}":
                if number > len(source.splitlines()):
                    raise RuntimeError(f"global initializer exceeds table.k at {number}: {line}")
                match = re.search(r'\.e\[([012])\] = ', line)
                if match:
                    mapped[int(match[1])] = number
            number += 1
        if mapped != {0: 3, 1: 4, 2: 5}:
            raise RuntimeError(f"wrong array element line numbers: {mapped}")

        # 3. Explicit --debug -O2 still allows inlining when requested.
        dbg_o2 = root / "dbg_o2.c"
        r = run([exe, "--debug", "-O2", "--stats", "-o", dbg_o2, main], root)
        if r.returncode != 0:
            raise RuntimeError(f"--debug -O2 failed:\n{r.stdout}{r.stderr}")
        if "optimized -O2:" not in r.stdout + r.stderr:
            raise RuntimeError(f"--debug -O2 did not keep -O2:\n{r.stdout}{r.stderr}")

        # 3b. --debug --natvis generates valid Visual Studio Natvis XML for K types.
        import xml.etree.ElementTree as ET
        nv_src = root / "nv_types.k"
        tc.write_text(nv_src, """
struct Vec2 { x: i32, y: i32 }
enum Shape { Circle { r: f64 }, Dot }
fn main() {
    let p = Vec2 { 3, 4 };
    let msg: const u8[:] = "hello";
    let fixed: i32[3] = [1, 2, 3];
    var lim: i32[..4] = [10, 20];
    let s: Shape = Shape.Circle { 2.5 };
    print(p.x, msg.len, fixed[0], lim.len, match s { Circle c => c.r, Dot => 0.0 });
}
""")
        nv_c = root / "nv_types.c"
        nv_xml = root / "nv_types.natvis"
        r = run([exe, "--debug", "--natvis", nv_xml, "-o", nv_c, nv_src], root)
        if r.returncode != 0 or not nv_xml.exists():
            raise RuntimeError(f"--debug --natvis failed:\n{r.stdout}{r.stderr}")
        nv_root = ET.fromstring(nv_xml.read_text(encoding="utf-8"))
        ns = "{http://schemas.microsoft.com/vstudio/debugger/natvis/2010}"
        types_by_name = {el.attrib["Name"]: el for el in nv_root.findall(f"{ns}Type")}
        for expected_type in ("k_rhdr", "sl_u8", "Vec2_g", "Shape_g"):
            if expected_type not in types_by_name:
                raise RuntimeError(f"natvis missing {expected_type!r}: {sorted(types_by_name)}")
        shape_displays = [el.text for el in types_by_name["Shape_g"].findall(f"{ns}DisplayString")]
        if not any("Circle" in (d or "") for d in shape_displays) or not any(d == "Dot" for d in shape_displays):
            raise RuntimeError(f"natvis Shape_g display strings incomplete: {shape_displays}")
        vec_items = [el.attrib.get("Name") for el in types_by_name["Vec2_g"].findall(f".//{ns}Item")]
        if vec_items != ["x", "y"]:
            raise RuntimeError(f"natvis Vec2_g items unexpected: {vec_items}")

        # 4. TinyCC JIT compiles and runs --debug cleanly with #line, and prints
        #    K stack traces on runtime check failures and crashes (while keeping
        #    K's data-stack overflow handler in front and release runs unchanged).
        if jit:
            r = run([exe, "run", "--debug", main], root)
            if r.returncode != 0 or r.stdout.strip() != "42":
                raise RuntimeError(f"k run --debug: exit {r.returncode}, out={r.stdout!r}\n{r.stderr}")

            bt_helper = root / "bt_helper.k"
            bt_main = root / "bt_main.k"
            tc.write_text(bt_helper, """\
namespace bt_helper;
fn bad(xs: const i32[:], idx: i64) -> i32 {
    xs[idx]
}
""")
            tc.write_text(bt_main, """\
import bt_helper;
fn middle(xs: const i32[:]) -> i32 {
    let v = bt_helper::bad(xs, 5);
    v + 1
}
fn main() {
    let a: i32[2] = [10, 20];
    print(middle(a[..]));
}
""")
            # Release JIT run must NOT emit a backtrace.
            r_rel = run([exe, "run", bt_main], root)
            if r_rel.returncode == 0 or "out of bounds" not in r_rel.stderr or "stack backtrace:" in r_rel.stderr:
                raise RuntimeError(f"release JIT OOB unexpected (rc={r_rel.returncode}):\n{r_rel.stderr}")

            # Debug JIT run prints K stack frames across modules.
            r_dbg = run([exe, "run", "--debug", bt_main], root)
            if r_dbg.returncode == 0:
                raise RuntimeError("expected debug JIT OOB to fail")
            for needle in (
                "out of bounds",
                "stack backtrace:",
                "at bt_helper::bad",
                "bt_helper.k:3)",
                "by middle",
                "bt_main.k:3)",
                "by main",
                "bt_main.k:8)",
            ):
                if needle not in r_dbg.stderr:
                    raise RuntimeError(f"debug JIT OOB backtrace missing {needle!r}:\n{r_dbg.stderr}")

            # Debug JIT crash (SIGSEGV / access violation via included C) unwinds to K caller.
            crash_h = root / "crash.h"
            crash_k = root / "crash.k"
            tc.write_text(crash_h, "static void c_segv(void) { volatile int *p = (volatile int *)0; *p = 1; }\n")
            tc.write_text(crash_k, """\
extern fn c_segv();
fn boom() {
    c_segv();
}
fn main() {
    boom();
}
""")
            r_crash = run([exe, "run", "--debug", "--include", crash_h, crash_k], root)
            if r_crash.returncode == 0:
                raise RuntimeError("expected debug JIT crash to fail")
            for needle in (
                "invalid memory access",
                "stack backtrace:",
                "by boom",
                "crash.k:3)",
                "by main",
                "crash.k:6)",
            ):
                if needle not in r_crash.stderr:
                    raise RuntimeError(f"debug JIT crash backtrace missing {needle!r}:\n{r_crash.stderr}")

            # Data stack overflow under --debug still hits K's own fault handler first.
            ovf_k = root / "ovf.k"
            tc.write_text(ovf_k, """\
fn main() {
    var xs: i64[>..] = [];
    var i: i64 = 0;
    while i < 10000000 { xs.push(i); i += 1; }
}
""")
            r_ovf = run([exe, "run", "--debug", "--stack-reserve", "1M", ovf_k], root)
            if r_ovf.returncode == 0 or "data stack overflow" not in r_ovf.stderr:
                raise RuntimeError(f"debug JIT data stack overflow unexpected (rc={r_ovf.returncode}):\n{r_ovf.stderr}")

        # 5. Native build + batch LLDB check (breakpoints in main & imported module,
        #    un-inlined backtrace, kept locals, single stepping).
        ran_lldb = False
        if cc:
            app = root / ("dbg_main" + tc.EXE_SUFFIX)
            r = run([exe, "build", "--debug", "-o", app, main], root)
            if r.returncode != 0:
                raise RuntimeError(f"k build --debug failed:\n{r.stdout}{r.stderr}")
            r = run([app], root)
            if r.returncode != 0 or r.stdout.strip() != "42":
                raise RuntimeError(f"built --debug exe: exit {r.returncode}, out={r.stdout!r}\n{r.stderr}")

            lldb = shutil.which("lldb")
            if lldb and run([lldb, "--version"], root, timeout=90).returncode != 0:
                lldb = None
            if lldb:
                r = run([
                    lldb, "-b",
                    "-o", "b helper.k:5",
                    "-o", "b dbg_main.k:9",
                    "-o", "run",
                    "-o", "bt",
                    "-o", "frame variable",
                    "-o", "c",
                    "-o", "bt",
                    "-o", "frame variable",
                    "-o", "n",
                    "-o", "frame info",
                    "-o", "c",
                    app,
                ], root, timeout=90)
                out = r.stdout + "\n" + r.stderr
                if r.returncode != 0:
                    raise RuntimeError(f"lldb exited {r.returncode}:\n{out}")
                for needle in (
                    "helper.k:5",
                    "dbg_main.k:7",
                    "dbg_main.k:9",
                    "dbg_main.k:10",
                    "dbg_main.k:16",
                    "bias_g = 2",
                    "factor_g = 3",
                    "acc_g = 14",
                ):
                    if needle not in out:
                        raise RuntimeError(f"lldb output missing {needle!r}:\n{out}")
                ran_lldb = True
        return ran_lldb


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
    exe = Path(sys.argv[1]).resolve()
    ran_lldb = check_debug_lines(exe, True, Path("build/gen/manual"), jit=True)
    print(f"debug_lines ok (lldb={ran_lldb})")
