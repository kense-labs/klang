"""Verify K's WASI command target with WASI SDK and Wasmtime."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory


def verify(k, clang, wasmtime, native):
    repository = Path(__file__).resolve().parent.parent
    assert native, "a native C compiler is required; pass --native-cc"
    with TemporaryDirectory(prefix="k-wasi-") as temp:
        root = Path(temp)
        tools = {**os.environ, "K_HOME": str(root / "home")}

        def build(source, *args, target="wasm32-wasip1", cc=clang):
            return subprocess.run([k, "build", "--offline", "--target", target, "--cc", cc,
                                   source, *args], cwd=root, env=tools, capture_output=True, timeout=90)

        def run(module, *args, preopen=False, memory_limit=None, trap_on_grow_failure=True):
            options = ["--dir", "."] if preopen else []
            if memory_limit is not None:
                trap = "y" if trap_on_grow_failure else "n"
                options += ["-W", f"max-memory-size={memory_limit}", "-W", f"trap-on-grow-failure={trap}"]
            return subprocess.run([wasmtime, "run", *options, module, *args], cwd=root,
                                  capture_output=True, timeout=25)

        def success(source, expected, *, preopen=False):
            module = root / f"{source.stem}.wasm"
            result = build(source, "-o", module)
            assert result.returncode == 0, result
            assert module.read_bytes()[:8] == b"\0asm\x01\0\0\0", module
            result = run(module, preopen=preopen)
            assert result.returncode == 0 and result.stdout == expected, result

        entry = root / "hello.k"
        entry.write_text('import os;\nfn main() { print("WASM ", args()[1]); }\n', encoding="utf-8")
        result = build(entry, target="wasm32-wasi")
        assert result.returncode == 0, result
        module = entry.with_suffix(".wasm")
        original = module.read_bytes()
        assert original.startswith(b"\0asm\x01\0\0\0")
        result = run(module, "hello")
        assert result.returncode == 0 and result.stdout == b"WASM hello\n", result
        failed = build(entry, "--include", "missing-wasi-header.h")
        assert failed.returncode and module.read_bytes() == original, failed

        for directory, name in (
            ("codegen", "packed_call_abi"), ("codegen", "owned_callables"),
            ("codegen", "relative_composite_equality"), ("codegen", "async_scope_resize"),
            ("codegen", "pure_functions"), ("codegen", "async_task_type"),
            ("codegen", "async_combinators"), ("codegen", "tensor_views"),
            ("codegen", "rendered_temporaries"), ("codegen", "rendered_properties_by_ref"),
            ("stdlib", "stdlib_slice_pool_model"), ("stdlib", "stdlib_os_dirs"),
            ("stdlib", "stdlib_os_replace"), ("stdlib", "stdlib_time"),
            ("stdlib", "stdlib_term"), ("stdlib", "stdlib_crypto"),
            ("packages", "pkg_header_abi"),
        ):
            source = repository / "test" / directory / f"{name}.k"
            expected = (repository / "test" / "expected" / f"{name}.out").read_bytes()
            success(source, expected, preopen=name.startswith("stdlib_os_"))

        short_print = root / "short_print.k"
        short_print.write_text(r'''fn mark(n: i64) -> i64 {
    print("arg=", n);
    return n;
}

fn main() {
    var data: i64[>..] = [5];
    let first = &data[0];
    data.push(31);
    let min: i64 = -9223372036854775807 - 1;
    let max: u64 = 18446744073709551615;
    let small: f32 = 0.1;
    let zero: f64 = -0.0;
    print("", "µ\0[", mark(first), "/", mark(data[1]), "] ", min, " ", max,
          " ", small, " ", zero, " ", true);
    assert(first == 5);
    print();
}
''', encoding="utf-8")
        result = build(short_print, "--stack-reserve", "1M")
        assert result.returncode == 0, result
        # Room for one reserved data stack and the module's C runtime.
        result = run(short_print.with_suffix(".wasm"), memory_limit=60 * 65_536)
        expected = "arg=5\narg=31\nµ\0[5/31] -9223372036854775808 18446744073709551615 0.1 -0.0 true\n\n"
        assert result.returncode == 0 and result.stdout == expected.encode(), result

        abort_print = root / "abort_print.k"
        abort_print.write_text('''fn fail() -> i64 { abort("argument failure"); return 0; }
fn main() { print("before"); print("incomplete ", fail()); }
''', encoding="utf-8")
        result = build(abort_print)
        assert result.returncode == 0, result
        result = run(abort_print.with_suffix(".wasm"))
        assert result.returncode == 1 and result.stdout == b"before\n", result
        assert b"argument failure" in result.stderr, result

        region = root / "capacity.k"
        region.write_text('''fn main() {
    var values: i64[>..] = [5];
    let first = &values[0];
    for i in 1..4096 { values.push(i); }
    assert(first == 5);
    print(values.len);
    values.resize(1152921504606846976, 1);
}
''', encoding="utf-8")
        result = build(region, "--stack-reserve", "64K")
        assert result.returncode == 0, result
        result = run(region.with_suffix(".wasm"))
        assert result.returncode == 1 and result.stdout == b"4096\n", result
        assert b"data stack overflow" in result.stderr, result

        append_limit = root / "append_limit.k"
        append_limit.write_text('''import os;

fn append_tail(out: u8[>..]&) {
    assert(read_file("tail.bin", out));
}

fn main() {
    var data: u8[>..] = [];
    data.resize(65535, 97);
    let first = &data[0];
    append_tail(data);
    assert(first == 97 && data[65535] == 122);
    print("filled ", data.len);
    data.append("");
    append_tail(data);
}
''', encoding="utf-8")
        (root / "tail.bin").write_bytes(b"z")
        result = build(append_limit, "--stack-reserve", "64K")
        assert result.returncode == 0, result
        result = run(append_limit.with_suffix(".wasm"), preopen=True)
        assert result.returncode == 1 and result.stdout == b"filled 65536\n", result
        assert b"data stack overflow" in result.stderr, result

        reduced_region = root / "reduced_region.k"
        reduced_region.write_text('''fn main() {
    var a: u8[>..] = [];
    var b: u8[>..] = [];
    a.resize(1600000, 31);
    let first = &a[0];
    b.resize(980000, 47);
    assert(first == 31 && b[979999] == 47);
    print(a.len, "/", b.len);
    b.resize(1200000, 49);
}
''', encoding="utf-8")
        result = build(reduced_region, "--stack-reserve", "2M")
        assert result.returncode == 0, result
        # The host fits the first 2 MiB region and only a 1 MiB second region.
        result = run(reduced_region.with_suffix(".wasm"), memory_limit=91 * 65_536,
                     trap_on_grow_failure=False)
        assert result.returncode == 1 and result.stdout == b"1600000/980000\n", result
        assert b"data stack overflow" in result.stderr and b"halved from 2 MB" in result.stderr, result

        buffered_streams = root / "buffered_streams.k"
        buffered_streams.write_text('''import os;

fn main() {
    let first = os_writer::open("first.bin");
    let second = os_writer::open("second.bin");
    assert(first != 0 && second != 0 && first != second);

    var data: u8[>..] = [];
    data.resize(65535, 37);
    data[8191] = 0;
    assert(os_writer::write(first, data[..]));
    assert(os_writer::write(second, "second\\0"));
    assert(os_writer::write(first, "A\\0B"));
    assert(os_writer::write(first, data[..]));
    assert(os_writer::close(first) && !os_writer::close(first));
    assert(os_writer::write(second, "tail") && os_writer::close(second));
}
''', encoding="utf-8")
        success(buffered_streams, b"", preopen=True)
        payload = b"%" * 8191 + b"\0" + b"%" * 57343
        assert (root / "first.bin").read_bytes() == payload + b"A\0B" + payload
        assert (root / "second.bin").read_bytes() == b"second\0tail"

        workers = repository / "test" / "threads" / "thread_cap.k"
        failed = build(workers, "-o", root / "unsupported.wasm")
        assert failed.returncode and b"does not support worker threads" in failed.stderr, failed
        assert not (root / "unsupported.wasm").exists()

        # Use a real sidecar-declared package. Its scalar call and packed
        # { 32-bit data pointer, i64 length } slices exercise the C ABI.
        package = root / "cmath2"
        shutil.copytree(repository / "test" / "packages" / "pkgs" / "cmath2", package)
        interop = root / "interop.k"
        interop.write_text('''import cmath2 from "./cmath2";
fn main() {
    print(cmath2::square(7));
    let a: i32[3] = [1, 2, 3];
    let b: i32[3] = [4, 5, 6];
    print(cmath2::dot(a, b));
}
''', encoding="utf-8")
        module = root / "interop.wasm"
        binary = root / "interop-native"

        def expect_interop(square):
            expected = f"{square}\n32\n".encode()
            result = build(interop, "-o", module)
            assert result.returncode == 0, result
            result = run(module)
            assert result.returncode == 0 and result.stdout == expected, result
            result = build(interop, "-o", binary, target="native", cc=native)
            assert result.returncode == 0, result
            result = subprocess.run([binary], cwd=root, env=tools, capture_output=True, timeout=25)
            assert result.returncode == 0 and result.stdout == expected, result

        # Alternate targets in one K_HOME, then confirm that a warm rebuild
        # reuses each target's own package objects rather than recompiling them.
        expect_interop(49)
        objects = sorted((root / "home").glob("build/pkg/local/*/*/cmath2-*.o"))
        wasm_objects = [p for p in objects if p.read_bytes()[:4] == b"\0asm"]
        native_objects = [p for p in objects if p.read_bytes()[:4] != b"\0asm"]
        assert len(wasm_objects) == 1 and len(native_objects) == 1, objects
        assert any("wasm32-wasip1" in p.name for p in wasm_objects[0].parents), wasm_objects[0]
        mtimes = {p: p.stat().st_mtime_ns for p in objects}
        expect_interop(49)
        assert all(p.stat().st_mtime_ns == mtimes[p] for p in objects), objects

        c_source = package / "src" / "cmath2.c"
        changed = c_source.read_text(encoding="utf-8").replace("x * x;", "x * x + 1;", 1)
        assert changed != c_source.read_text(encoding="utf-8")
        c_source.write_text(changed, encoding="utf-8")
        expect_interop(50)

        # A failed final link publishes nothing over the previous module.
        before = module.read_bytes()
        broken = interop.read_text(encoding="utf-8").replace(
            "fn main()", "extern fn wasi_missing_symbol() -> i32;\nfn main()", 1).replace(
            "print(cmath2::square(7));", "print(wasi_missing_symbol());", 1)
        interop.write_text(broken, encoding="utf-8")
        failed = build(interop, "-o", module)
        assert failed.returncode and module.read_bytes() == before, failed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--k", required=True, type=Path)
    parser.add_argument("--clang", required=True, type=Path)
    parser.add_argument("--wasmtime", required=True, type=Path)
    parser.add_argument("--native-cc", help="native C compiler (default: cc, clang or cl on PATH)")
    options = parser.parse_args()
    native = options.native_cc or shutil.which("cc") or shutil.which("clang") or shutil.which("cl")
    verify(options.k.resolve(), options.clang.resolve(), options.wasmtime.resolve(), native)
    print("WASI command target and static C package interoperability passed")
