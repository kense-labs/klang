"""Run actual embedded TinyCC TLS and raw callback tests on each CI host."""
from pathlib import Path
import subprocess
import sys
import tempfile

HEADER = r"""
typedef struct { int64_t seq; int64_t words[2]; } CallbackState;
static _Thread_local CallbackState state = { 7, { 20, 22 } };
static __thread int64_t zero;
static _Thread_local int64_t aligned __attribute__((aligned(64))) = 3;
#ifdef _WIN32
static __declspec(thread) int64_t platform_count = 2;
#else
static _Thread_local int64_t platform_count = 2;
#endif
static int64_t *address(void) { return &state.seq; }
static int64_t step(int64_t index) {
    static _Thread_local int64_t calls = 10;
    if ((uintptr_t)&aligned % 64 || aligned != 3 || sizeof(state) != 24) return -1;
    if (address() != &state.seq || *address() != 7 + index) return -2;
    if (zero++ != index || calls++ != 10 + index || platform_count++ != 2 + index) return -3;
    ++*address();
    return state.words[index % 2];
}
"""

PROGRAM = """
extern fn step(index: i64) -> i64;
thread_fn worker() {
    for i in 0..100 {
        assert(step(i) == 20 + (i % 2) * 2);
    }
}
fn main() {
    assert(step(0) == 20);
    let a = thread_spawn(worker);
    let b = thread_spawn(worker);
    thread_wait(a);
    thread_wait(b);
    print(step(1));
}
"""

# Accessing C TLS before the first raw callback installs a TLS-only destructor.
# Attaching K must preserve that storage and upgrade cleanup on this thread.
FOREIGN_HEADER = """
static _Thread_local int64_t sequence = 39;
static int64_t advance(void) { return ++sequence; }
static void enter_raw(uint64_t address) {
    void (*callback)(int64_t) = (void (*)(int64_t))(uintptr_t)address;
    callback(advance());
    callback(advance());
}
static uint64_t raw_entry(void) { return (uint64_t)(uintptr_t)enter_raw; }
"""

FOREIGN_PROGRAM = """
import ffi;
extern fn advance() -> i64;
extern fn raw_entry() -> u64;
export raw "k_sequence" fn on_sequence(value: i64) {
    var data: i64[>..] = [value];
    assert(advance() == data[0] + 1);
    print(data[0]);
}
fn main() {
    for i in 0..2 {
        let handle = ffi::thread_spawn_raw(raw_entry(), c_fn_ptr(on_sequence));
        assert(handle != 0);
        ffi::thread_join_raw(handle);
    }
    print(advance());
}
"""

FINALIZER = """
extern int atexit(void (*fn)(void));
static _Thread_local int64_t count = 40;
static void (*notify)(int64_t);
static void finish(void) { notify(++count); }
static int32_t retain(uint64_t fn) {
    notify = (void (*)(int64_t))(uintptr_t)fn;
    ++count;
    return atexit(finish);
}
"""

CALLBACK = """
extern fn retain(callback: u64) -> i32;
export raw "k_notify" fn notify_exit(value: i64) {
    var values: i64[>..] = [value];
    print(values[0]);
}
fn main() {
    assert(retain(c_fn_ptr(notify_exit)) == 0);
    print("returning");
}
"""


def check(exe):
    with tempfile.TemporaryDirectory(prefix="k-tls-") as tmp:
        root = Path(tmp)
        header = root / "tls.h"
        program = root / "main.k"

        def run(level, c, k, expected, status=0, diagnostic=""):
            header.write_text(c, encoding="utf-8")
            program.write_text(k, encoding="utf-8")
            result = subprocess.run([str(exe), level, "--jit", "--include", header.name, program.name],
                                    cwd=root, capture_output=True, text=True, timeout=40)
            if (result.returncode != status or result.stdout != expected or
                    diagnostic not in result.stderr):
                raise RuntimeError(f"{level} expected {status}, {expected!r}, {diagnostic!r}: {result}")

        for level in ("-O0", "-O2"):
            run(level, HEADER, PROGRAM, "22\n")
            run(level, FOREIGN_HEADER, FOREIGN_PROGRAM, "40\n42\n40\n42\n40\n")
            run(level, FINALIZER, CALLBACK, "returning\n42\n")
            run(level, FINALIZER, CALLBACK.replace('print("returning");', 'exit(9);'), "42\n", 9)
            run(level, "extern _Thread_local int64_t missing;\n"
                       "static int64_t step(int64_t n) { return missing + n; }",
                PROGRAM, "", 1, "complete definition")
            run(level, "static _Thread_local int64_t value;\nstatic int64_t *bad = &value;\n"
                       "static int64_t step(int64_t n) { return *bad + n; }",
                PROGRAM, "", 1, "static initializer")
            for fixture, stdout in (("thread_raw_tls", "512\n"),
                                    ("thread_callback_stack", "42\n"),
                                    ("thread_tls_channels", "10 23\n")):
                source = Path(__file__).resolve().parent / "threads" / (fixture + ".k")
                run(level, "", source.read_text(encoding="utf-8"), stdout)
            print(f"{level} native TLS and retained callbacks passed", flush=True)


if __name__ == "__main__":
    check(Path(sys.argv[1]).resolve())
