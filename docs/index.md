# K documentation

K is a memory-safe systems language with no heap allocator, garbage
collector, or lifetime annotations ([what it is and why](../README.md)). Start
with the language guides below, arranged from introduction to detailed
specification. The other documents cover the library, tools, and compiler.

## The language, in reading order

| Document | What it is | Read it when |
|---|---|---|
| [README](../README.md) | Project overview and a quick start. | You want to build the compiler and run your first program. |
| [Tutorial](tutorial.md) | The language by example, concentrating on what is different about K: data stacks, the array family, references that survive growth, enums in two sizes, `return … from`, `defer`/`errdefer`, structured `async`/`task_scope`, threads, and `k.kcl` projects. | You are new to K. It takes about an afternoon to read. |
| [Production Cookbook](cookbook.md) | Copy-pasteable, compiler-verified recipes for HTTP/TLS 1.3 servers, async `task_scope` + OTLP tracing, resilience/caching/fenced leases, SQL pools, PKCS#8/CSR PKI, functional pipelines, and CLIs. | You want idiomatic, production-ready patterns using K's pure-K standard library. |
| [Effective K](effective_k.md) | Idiomatic engineering guide covering caller-owned buffers, `slot_pool`, UFCS sticky-error builders, error-handling selection, `checkfree`/`abortfree`/`total`/`nowrap` proofs, structured concurrency, and security defaults. | You want to write clean, fast, idiomatic K code following best practices. |
| [Native Formal Verification](formal_verification.md) | Complete guide to K's zero-dependency built-in prover (`k verify` & `k claims`): `checkfree`/`abortfree`/`total`/`nowrap`, `requires`/`ensures`/`invariant`/`decreases`, nested `struct invariant`, inductive `recursive fn`, Zero-TCB Houdini, nullable `T&?`, multi-return & `as!`, sub-slices, payload `enum` ADTs, finite-float `Real` (`--solver z3`), `spec fn`/`forall`/`old`/`distinct`/`ghost`, race-free `par for`, `--freeze`, `--sarif`, `--proof-cert`, `--dir`, and C11 `--emit-bmc`. | You want compile-time mathematical proofs of safety, overflow freedom, termination, and correctness. |
| [Language reference](reference.md) | Every feature, topic by topic, with a compiling example for each (including `using`, `errdefer`, `?.` / `??`, `.Variant`, `..base`, destructuring, named arguments, `async`/`await`, and mainless scripts). It covers the whole language in a form meant for reading, and points into the specification for every rule. | You know the basics and want all of it, or want to look something up. |
| [Specification](k_spec.md) | The exact rules, in the language an implementor needs: size classes, construction, the lifetime and shrink rules, the compilation model, the representation. | You want to know why something did not compile, or are writing an implementation. |

## Library and tools

* [Standard library](stdlib.md): **210 zero-dependency pure-K modules** under `stdlib/` (including 100 formally verified core modules / 502 `SMT-Verified` obligations proved by `k verify --solver builtin`, `embed` single-file assets, `verify.model` pure-K BFS finite-state model checker, HTTP/1.1/H2/TLS 1.3 with HRR & OCSP Stapling/health/idempotency/webhooks/gRPC/SOCKS5/STOMP/CIDR/RESP/Redis Cluster & Sentinel/PGWire/PostgreSQL `COPY`/MySQL/pool_mgr/MQTT/AMQP/Kafka, B-Tree page/Cuckoo/WAL/LSM/KV storage, Raft/GCRA/CRDTs/backoff, FFT/geom2d/interp/Kalman, OAuth2 PKCE/RBAC/zero-leak secrets/ABAC policy/SLSA attestation, modern cryptography & PKI/OCSP, pure-K fuzzer/audit logs/SLO/CycloneDX SBOM/OTLP spans/watchdog, SQL/cache/resilience/leases/trace/context, functional combinators, encodings, collections, text/CLI/testing with `ShrinkTape`, snapshots & hermetic fakes), plus four optional native packages (`gfx`, `audio`, `physics`, `ui`).
* [The command line](command_line.md): every command and option of `k`: `new`, `run`, `build` (incl. `--embed`, `--target ape`, `--backend=native` on 4 targets), `check` (with machine-applicable JSON `"fixes"`), `api`, `ide`, `claims`, `verify`, `query`, `test` (`-j`, `--coverage`, `-u`/`--update` snapshots, `--doc`, `prop_*` shrinking), `task`, `add`/`lock`/`vendor`/`publish`/`sbom`, `symbolize`, `format`, `doctor`, `update`, `lsp`, and `dap`.
* [Building programs and using packages](packages.md): libraries from git repositories or directories, a program's own C, and how to make a package.
* [Samples](../samples/README.md): **35 complete programs** in reading order, from a language tour, algorithms, and JSON parser to HTTP/1.1 APIs, CLI pipelines, async SQL/PKI services, and GPU games.
* [Editors, KStudio IDE & LSP](editors.md) · [VS Code extension](../vscode/README.md): **[KStudio](https://github.com/kense-labs/kstudio)** native desktop IDE, VS Code, Neovim, Helix, Emacs, and `k format`.

## Benchmarks

* [Summary](../bench/summary.md): what the sixteen benchmarks show, gains
  and losses, and why.
* [Results](../bench/results.md): every measurement, against idiomatic and
  expert C++ and against safe Rust.
* [Design](../bench/design.md): what the suite tests and how it is run.

## The compiler

* [Architecture](architecture.md): microkernel boundaries, resource contracts,
  and how each target selects and runs components.
* [Architecture & Kense OS diagrams](diagrams.md): visual maps of data stacks,
  bounds-check elimination, structured async, benchmarks, targets, and Cordis.
* [Development roadmap](roadmap.md): milestones and acceptance criteria for
  the language, toolchain, and runtimes.
* [Implementation notes](implementation.md): how the compiler works, pass
  by pass: the typechecker's roots and provenance, the shrink rules, the
  optimizer, bounds-check elimination, code generation and the runtime.
* [Testing](testing.md): the test suite, its fixtures and how to run it.
* [Soundness Record](SOUNDNESS_RECORD.md): complete ledger of compiler soundness invariants, resolved findings (`S-001`–`S-046`), and the **61 Z3 theorem + 42 mutant + 2 TLA+ TLC** verification suite.
* [LTS & Compatibility Policy](LTS.md) · [Security Audit Brief](security_audit_brief.md): v1.0 SemVer freeze guarantees, LTS security patch windows, threat model, and cryptographic TCB inventory.

### Design notes

The reasoning behind features, kept as it was written. The specification
and the reference describe what was built; these say why.

* [Index types and `checkfree` functions](design/index_types.md): bounds
  checks moved to where data enters the program, and functions the
  compiler proves check-free.
* [`const for`](design/const_for.md): specialization-time expansion over
  a struct's fields, an enum's variants, a list of types or a list of
  constants.
* [Relative references](design/relative_references.md): a measured
  comparison of self-relative and pool-relative links.
* [Serialization](design/serialization.md): the verified loader for
  structures of relative references.
* [Namespaces](design/namespaces.md): minimal namespaces and qualified
  names.
* [Call location](design/call_location.md): `src_file()` and `src_line()`, and why
  a default takes the line of the call that left it out.
* [Builds and packages](design/packages.md): the design behind `klang
  build` and packages from git.
* [The in-process backend](design/jit_backend.md): how TinyCC runs a
  program inside the compiler, and what it cannot do.
* [String constants, writability and threads](design/string_constants.md):
  why read-only data cannot be laundered into writable data.
* [Independently owned dynamic data](design/owning_dynamic_data.md): an
  editor's open documents as a worked example of slice pools.
* [Cleanup at scope exit](design/scope_exit_cleanup.md): `defer`,
  destructor types and pool finalizers compared against the compiler's
  exit paths and `return … from`; a proposal.
* [Nested growth](design/nested_growth.md): building a recursive tree
  (a JSON tape) in place on one stack by growing a container on the open
  path; the type relaxations, append handles with a checked push, the
  static proofs that elide the check, and how the result is stepped
  through without re-walking subtrees, compared.
* [Standard library design](design/stdlib_design.md): the library's
  original scope and conventions.
* [Compiler analyses](design/analysis_inventory.md): an inventory of the
  checker's analyses and options for simplifying them.
* [Column arrays](design/soa.md): a struct-of-arrays storage proposal, not
  implemented.
* [WebAssembly](design/wasm.md): running without address-space reservation,
  comparing fixed partitions with relocating stacks; a proposal.
* [Prior art](design/prior_art.md): the languages, libraries and papers
  nearest K's memory model, ranked, and what has no precedent.
* [Dynamic externs](design/dynamic_externs.md): `extern "lib" { ... }`,
  an extern fn bound from a shared library by name at program start; a
  proposal.
* [First-class async functions and decorators](design/async_and_decorators.md):
  `async fn`, `await`, typed tasks and cancellation, and user-defined
  decorators with metadata and static wrappers; a design proposal.
* [First-class functions and a TypeScript runtime](design/functions_and_typescript_runtime.md):
  storable and returnable closures, and milestones for Node.js compatibility.
* [Cordis microkernel](design/cordis_microkernel.md): scoped services and
  dynamic components for the compiler, native runtime, and TypeScript runtime.
* [Embedded language blocks](design/embedded_languages.md): typed guest code
  through user-selected language adapters.
* [Coroutines](design/coroutines.md): stackless coroutines whose frame is
  an ordinary fixed-size value, driven by `resume` and scheduled by
  libraries; what Rust, C++, Kotlin, Go and Zig learned; a proposal.
* [Claims the compiler checks and spends](design/llm_frontier.md): where
  the next frontier lies for code written by language models and reviewed
  by people: contracts in the prover's own fact language, `abortfree`,
  `pure`, a race-free `par for` by proof, owning pool handles, and what
  each costs; a research note.
* [Debugging](design/debugging.md): K source lines, names and values
  in a debugger, through `#line` and a compiler-written map read by a
  `k dap` adapter in front of `lldb-dap`, compared with visualizers in
  the native debuggers and with a debugger built into the compiler; a
  proposal.
* [Ownership without destructors](design/ownership.md): an `own`
  qualifier that is an obligation the checker discharges, never a release
  the compiler writes; what that costs against the existing non-copyable
  class, how pools and coroutine frames would use it, and what it leaves
  untouched; a research note.
* [Child threads](design/child_threads.md): fork-join over shared memory
  inside one program, with the parent dormant: `par for` as one claim with
  a thread level and a lane level, what a body may touch, structural and
  proven disjointness, a pool measured against today's spawn, and what
  ISPC, Halide, OpenMP, rayon and the rest built; a research note.

## Getting the compiler

Follow the [build instructions](../README.md#build-from-source) to compile
`k` and the [quick start](../README.md#run-a-program) to run a program.
The [GitHub repository](https://github.com/kense-labs/klang) hosts the project.

## Interactive memory guide

* [K, Byte by Byte](byte_by_byte.html): interactive byte-by-byte animations of
  K's data stacks, array family, inline nested records, relative links,
  variable-length enums, static root safety, and benchmark numbers.

---

These pages are built from the repository's markdown by
[`docs/site/build.py`](site/README.md), so the same files can be read on
GitHub and here.
