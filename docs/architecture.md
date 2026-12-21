# K architecture

The Cordis microkernel is the organizing principle for K. The compiler owns
language semantics and checks resource contracts. A shared component kernel
lets each project choose the services required by its target. The current
compiler already has a C backend, checked references, address-stable data
stacks, isolated workers, and shared checking for its execution paths. The language server hosts
the first Cordis diagnostics service. An independent native host exercises
the same lifecycle with linked and dynamically loaded implementations of a
value service.
[Compiler implementation](implementation.md) ·
[Cordis diagnostics](design/cordis_microkernel.md#native-diagnostics-in-the-language-server)

## Domain boundaries in the code

The compiler's core domain is deciding whether a K program is valid and
what it means. The package resolver answers where the program's inputs come
from. The build and workspace have their own inputs and lifecycles. Keep
those vocabularies explicit at the points where they meet. This follows the
bounded contexts and context map of domain-driven design. [DDD Reference](https://www.domainlanguage.com/ddd/reference/)

| Context | Owns | Boundary |
| --- | --- | --- |
| Program loading | Import visibility, the source graph, and global initialization order | `ParseProgram` takes a root, standard-library search paths, executable location, package fetch mode, and an optional source overlay. It fills the caller's `Ast`. |
| Package resolution | Package source identity, checkout policy, sidecar configuration, and native declarations | `PackageRoot` resolves a local directory or cached Git checkout using the mode supplied by the request. Source inspection is shared by program loading and native builds. |
| Language semantics | Name resolution, types, lifetimes, and checked specializations | The compiler passes operate on one program's `Ast`. The AST and its derived nodes live for that analysis or build. |
| Build and execution | Generated C, toolchains, link inputs, caches, and process execution | The driver selects the build or JIT path. The native builder takes explicit options and materializes the artifacts for that path. |
| Editor workspace | Open buffers, analysis invalidation, cancellation, and published diagnostics | An editor buffer overlays disk text through `SourceProvider`. Each analysis uses offline package resolution and derives its indexes from the program that was checked. |
| Component lifecycle | Explicit selection, activation, replacement, and cleanup of an optional native provider | The pure-K Cordis host (`extensions/cordis/src/k/cordis_host.k`) checks the provider ABI, starts a candidate before publication, and keeps the selected generation alive through each request. The service adapter owns the request data and ABI-specific checks. |

The CLI and the workspace both call the program loader. The loader asks
package resolution for roots and uses the parser to read source. It has no
dependency on building native artifacts. The CLI selects package fetch mode
per invocation and passes its offline choice to the native builder. The
workspace selects offline mode per analysis, including when embedded in a
process that also runs CLI commands. An import that needs an uncached package
reports a diagnostic at the import. The self-hosted compiler implements these passes under `src/k/compiler/`.

## Start with the resource

Every workload needs answers to the same questions. Who owns a resource, who
can use it, how long must it remain valid, and what happens at the limit?
These questions apply to a file, a TCP queue slot, and a device buffer. K
expresses those obligations across ordinary calls, closures, `await`,
foreign calls, and component replacement.

Keep the checks that the compiler can prove in K's type and reference
system. Give the host authority over conditions that depend on the running
system, such as granted access, quota consumption, device completion, and
available storage. A component may select how to fulfil a contract. Its
selection carries the same obligations at the call site.

## Kernel and component boundaries

| Layer | Owns | Extension surface |
| --- | --- | --- |
| Compiler core | K grammar, type and lifetime rules, checked program representation, and validation of generated source | Read-only diagnostics and analysis first. Code generation later takes versioned, validated inputs. |
| Target runtime | Data-stack storage, failure hooks, typed handles and task frames | Startup and storage supplied by the target. Hosted executors and I/O providers are selected components. |
| Cordis component kernel | Context tree, service resolution, registered effects, activation, cancellation and teardown | Versioned service contracts. Static registration or dynamic loading through a versioned ABI. |
| Providers | Diagnostics, source transforms, and bounded TCP I/O | Typed interfaces, explicit ownership and capabilities, and a versioned C ABI or isolated service protocol. |

Keep typed closures, `async fn`/`await`, and typed decorators in the language.
A closure's capture environment follows K's reference rules. An async body
has a task frame with explicit suspension and cleanup. Decorators attach
typed metadata or wrap declarations under the same checker. Executors,
metadata consumers, and the services they call are selectable. [Functions](design/function_values.md#first-class-function-values) ·
[Async functions and decorators](design/async_and_decorators.md)

On hosted POSIX and Windows, TCP accepts and socket read and write waits
share a readiness thread. On POSIX, numeric-address connects use that thread
as well. The scheduler resumes tasks through their wake callbacks. Socket
handles carry generations so an operation can retain the underlying socket
while a concurrent close invalidates the handle.
[Standard library TCP contracts](stdlib.md#net)

## Composition and execution

1. **Resolve.** The project selects a target, components, and required
   service interfaces. Resolve dependencies within their context scopes and
   diagnose missing, incompatible, or ambiguous providers. Pin versions,
   content digests, and inputs in the lockfile. A missing provider is a
   configuration error with its dependency chain.
2. **Build.** Compile against the resolved graph. The cache identity covers
   sources, target, compiler and toolchain, enabled components, effective
   options, and tracked inputs. Bound cache size across workspaces and reuse
   results by content. Carry the resolved component graph with the artifact.
3. **Activate.** Check the component ABI and configuration before publishing
   services. The host grants resource access through typed handles. Trust
   determines where code runs. Native in-process components share host
   privileges. An isolated provider runs across a process or Wasm boundary
   with its own resource grants.
4. **Replace.** Prepare the new provider and affected dependents before
   exposing their registrations. Publish the new graph together. New calls
   use it while existing calls finish or cancel against the generation they
   started with. Handles, callbacks and tasks keep their generation live
   until cleanup completes. A failed activation leaves the previous graph
   serving requests. [Cordis microkernel design](design/cordis_microkernel.md)

For a compiler invocation, the resolved graph is stable for the entire
check or build. A language server can adopt a new graph between requests.
For a running service, a request's component references are fixed for the
duration of each retained operation, including foreign work that completes
after the request has been cancelled.

## Target configurations

| Target | First useful program | Runtime composition |
| --- | --- | --- |
| Native C | Build a command or hosted service | Address-stable data stacks, task frames, and native workers. |
| TinyCC | Run scripts and tests in process | Shared compiler checks and a JIT-specific runtime. |
| Apple Silicon direct backend | Emit a Mach-O executable | Experimental language subset for the machine-code backend. |
| WASI Preview 1 | Compile and run a K command as a `.wasm` module | 32-bit layout, fixed address-stable data stacks, cooperative tasks, and host-granted WASI resources. [WebAssembly target](design/wasm.md#wasi-command-target) |

The core toolchain installs once. A project declares the providers it needs
and each target links or loads that selection. Report core installation size,
selected components, dependency storage, and cache usage independently.

## Foreign code

Use the C ABI as the direct integration boundary. Define layout, alignment,
ownership, and callback threads explicitly. Validate C bindings against
their headers. For asynchronous calls, retaining a K value requires an
explicit handle or storage whose lifetime covers the completion event.

The optional Cordis source driver selects a transform from a verified lock.
It passes the emitted K modules to the regular compiler entry point.
[Source transforms](design/source_transforms.md)

## Engineering priorities

The hosted application adapter activates a TCP provider and its optional
queue policy from a lock. It publishes them together and keeps their
previous generations alive until in-flight requests finish. Use this path
to validate backpressure, cancellation, and provider replacement. Track
release reproducibility and the lifetime of cached native outputs.

[Development roadmap](roadmap.md)
