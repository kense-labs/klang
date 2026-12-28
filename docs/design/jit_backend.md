# The in-process C backend (JIT mode)

<details>
<summary>Table of contents</summary>

- [What it is](#what-it-is)
- [How it is built](#how-it-is-built)
- [Testing](#testing)
- [Follow-up work](#follow-up-work)

</details>

This note describes how the TinyCC backend works and its remaining
limitations.

## What it is

The compiler's normal output is C, written to a file for another compiler to
build. The compiler also embeds TinyCC. Without `-o`, it compiles that same C
into its own process and calls the program's `main` there. No file is written
and no C toolchain has to be installed.

    k 01_tour.k            # compiled and run in one process
    k -o tour.c 01_tour.k  # the C file, as before
    k --jit prog.k         # the same, asked for explicitly

A program whose only C is a shared library bound by name (an
`extern "SDL2" { ... }` block, spec §7.10) needs no toolchain either: the
runtime opens the library when the program starts, under this backend as in
a built program. Only a package or program with C of its own to compile
needs one.

Both modes generate identical C for the program. JIT and default `-o` output
declare most of the runtime extern, keeping the inline helpers in the
generated unit. AOT links the runtime object produced by `--emit-runtime`
(`docs/implementation.md` §7); JIT binds those functions to the runtime built
into K. `--standalone` still writes the whole runtime into an AOT unit.
`-D` writes a define into the generated C source. `--` passes the remaining
arguments to the program.

The program shares the process: its exit status becomes the compiler's, its
output goes to the same streams, and the compiler's own progress lines move
to stderr so that stdout carries only the program's output. It does not
share the compiler's stack: the compile runs on a thread of its own with a
64 MB stack, and so does TinyCC's compile of the C, whose parser recurses as
deep as the C nests; the program runs on the main thread. On Windows and
macOS the compiler is linked to
reserve 64 MB for the main thread's stack, as much as the compile gets,
whereas an executable built from the same C starts with 1 MB on Windows and
8 MB on macOS. On Linux both have the stack limit the process started with
(`ulimit -s`).

## How it is built

TinyCC's sources are vendored under `third_party/tinycc`, whose `README.md`
records the upstream commit; every build of the compiler includes them.
TinyCC has a configure script and a makefile, and CMake can use neither of
them on all three platforms, so `cmake/libtcc.cmake` produces what they would
have produced:

* a `config.h` with the version and paths within the bundled directory;
* the library itself, as the single translation unit TinyCC's `ONE_SOURCE`
  build uses;
* the `tcc` driver, which is used here only to build the next item, because
  parts of the support library are written in TinyCC assembly, which only
  TinyCC can assemble;
* `libtcc1.a`, the compiler support routines every TinyCC-compiled program
  links against, built by that driver from TinyCC's own per-target object
  list, leaving out the pieces that only a standalone executable or DLL
  needs.

These, TinyCC's runtime headers and, on Windows, its import definitions are
staged into one directory. Packagers can set `K_TCC_LIB_PATH` in CMake
to their installation directory. `K_TCCLIB` overrides it at run time,
and a `tcclib` directory beside the compiler binary takes precedence over
the configured path. Ordinary JIT programs use only the bundled `tccdefs.h` and
`libtcc1.a`; their small C declaration surface is embedded. Explicitly
included C can use the additional staged headers.

`RunJit` disables default include and library paths, registers the host
runtime's symbols, explicitly loads the bundled support archive, relocates
the generated unit, and calls its entry point through the hosted runtime.
System headers, SDKs, and the platform's dynamic-loading interfaces are
resolved when K itself is built. Runtime startup supplies the program's
arguments and resource root; teardown releases its regions and restores the
host's fault handlers.

## Testing

`test/run_tests.py` and `samples/run_samples.py` run every program a second
time, through this backend, and compare its output against the same expected
output. The benchmark harness also measures every K row through this
backend and reports those results in a table of their own. See
`docs/testing.md`.

TinyCC provides a third C implementation for testing the generated code. It can
expose accidental dependencies on another compiler or C library. The first run
found two runtime bugs. The wall clock used C11's `timespec_get`, which
TinyCC's Windows C library does not have and which glibc hides from a
compiler that announces C99. And floats printed as `1e+016` under the older
Microsoft C runtime that TinyCC links against, whereas C99 asks for two
exponent digits. Both bugs made a K value's text representation depend on
the backend, contrary to the language's requirements.

## Follow-up work

Remaining limitations and possible improvements, roughly ordered by their
impact on the project.

### Included C

The hosted runtime calls the relocated entry point directly. Included C
constructor and destructor attributes still need integration with this
entry/exit path. Its staged standard-header aliases expose only the C
declarations used by K, so arbitrary C depending on additional libc
functions or SDK headers needs an explicit interface.

### Threads

K workers and typed queues use the same native runtime as a build.
TinyCC cannot relocate `SHF_TLS` sections in memory. For threaded programs
the generated code calls `k_jit_tls()` for the current stack block, globals
pointer and entry/return state. Task state and non-local return channels use
zero-initialized host TLS slots keyed by the addresses of their declarations.
The native fault handler continues to use its own compiler-provided TLS.

A worker releases its slots even after a contained abort. If main exits with
workers still running, the process exits without unloading their code or
waiting for blocked queue reads. Each K worker reserves space for two
nested raw callbacks beyond its own data stacks. The POSIX thread key or
Windows FLS destructor releases a foreign thread's stacks and TLS slots.

A library can retain a raw callback. The CLI keeps the code, arguments and
main thread state valid through normal CRT finalization for raw exports and
registered `atexit` handlers. The host owns foreign-thread cleanup, so OS
destructors never need to jump into generated code. The host counts raw
thread launches before handing them to the OS, including detached threads.
When workers or attached foreign threads remain, the CLI flushes stdout and
stderr and uses `_Exit` to avoid waiting on locks. Join threads explicitly
when their cleanup, finalizers or output must complete.

A thread launched by `ffi::thread_spawn_raw` hands its launch reservation
to the host destructor before running user code. A library-created thread
registers on first use of JIT C TLS or entry into K. Repeated callbacks
and callbacks after C TLS access share one registration. Normal return,
`pthread_exit` and `ExitThread` all release it, even if the thread never
entered K. Forced thread termination can bypass OS destructors.

### TLS in included C

A header passed with `--include` can define C11 `_Thread_local` or GNU
`__thread` objects. On Windows it can also use `__declspec(thread)`.

```c
static _Thread_local int64_t counter = 40;
static int64_t next_value(void) { return ++counter; }
```

The memory backend stores the relocated initializer as a template. On
first use each thread receives its own aligned copy. Subsequent accesses
and address-taking refer to that same copy until thread exit. The older
`K_C_TLS(int64_t, counter)` accessor with `*counter()` remains available
for zero-initialized values.

Define the complete object before its first evaluated use. A TLS address
cannot initialize a static pointer. To access native TLS in a separately
compiled library, export a function that looks up the value on the calling
thread. The JIT does not import another module's native TLS relocations.

ELF TLS offsets, Mach-O thread-local variable descriptors and Windows
module TLS indices all require resolution on the current thread. Never
cache a resolved address across threads. The JIT rejects evaluated uses
of TLS objects with only an `extern` declaration.

### Native math

The embedded JIT binds math functions from the host C runtime, including
`log2` on Windows. `test/stdlib/stdlib_math.k` allows small rounding
differences in transcendental results across platforms and runs on both
native and JIT backends without a `no-jit` marker.

### The sanitizer profile

The JIT runs are skipped under ASan/UBSan. The program itself is not
instrumented. The hosted runtime releases its regions and generated
stack-pointer array after normal return or K exit/abort, but this path
has not been validated under sanitizers. The compiled path has sanitizer
coverage.

### Backtraces and bounds checking

`config.h` enables `CONFIG_RUNMEM_RO 1` on all desktop platforms (separating
RX executable code pages from RW data/bss pages instead of leaving Linux and
Windows JIT memory RWX) and enables `CONFIG_TCC_BACKTRACE` for in-memory runs
without `bt-exe.o` or `bt-log.o` (so no Windows SDK headers are needed in the
staged TinyCC tree), while bounds checking (`CONFIG_TCC_BCHECK`) stays off. On
Windows x64, `tccrun.c` retains the registered VEH handle and removes it via
`RemoveVectoredExceptionHandler` once the last backtrace context unlinks.
In the hosted runtime (`src/jit_runtime.c`), per-thread JIT TLS slots use a
pointer-stable open-addressing hash table with an irreversible
`k_jit_torn_down` flag to prevent re-registration after thread destructor
teardown. Under `k run --debug`,
TinyCC records in-memory line and function tables following `#line` and prints
K stack backtraces on both K runtime check failures (`k_fail`/`k_panic`) and
native crashes, with K's own data-stack fault handler remaining in front;
release `k run` leaves `-bt` disabled with zero overhead.

### macOS

The build follows TinyCC's per-target object lists and CI builds it on all
three platforms, but the macOS path has not been run here. Apple silicon is
the least exercised of the three: it needs Mach-O output, and a JIT that has
to ask the kernel for writable-then-executable memory.

### Compilation is not cached

Every JIT run recompiles the generated program and inline runtime helpers.
The rest of the runtime is already compiled into K. TinyCC has no
serialized form for an in-memory result, so caching would require
substantial work.
