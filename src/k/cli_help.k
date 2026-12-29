// Self-hosted CLI help text, command typo edit distance, and numeric size /
// runtime config value parsers (migrated from src/main.cpp).

import std;

const SH_MULTIMARK = "==== k --multi-test: exit";

fn sh_append_compile_options(out: u8[>..]&) {
    out.append("""
          --stats               Print what the compile did: the declarations parsed,
                                the specializations, the optimizations, the bounds
                                checks removed and the files written.
          --color when          Color errors and warnings: auto (on a terminal, unless
                                NO_COLOR is set), always or never.
          --diagnostics json    Print errors and warnings as JSON (stderr for k run,
                                stdout otherwise); print stats on stderr.
          --diagnostics-file file
                                Write JSON diagnostics to a separate file.
          --locked              Require an exact k.lock for k.kcl.
          --project-test        Include dev dependencies of the root project.
          --offline             Fetch nothing: a package that is not fetched is an
                                error at its import, which k fetch resolves.
          -D NAME[=VALUE]       Define a C macro in the generated program (or -DNAME).
          --stdlib dir          The standard library's directory (or K_STDLIB);
                                found from where k is by default.
          --update              Fetch packages at a tag or branch again (a commit is
                                never fetched again).
          --stack-reserve size  Address space reserved per data stack, from 64K, with a
                                K, M, G or T suffix (default 2G).
          --stacks              Report the data stacks the program and each worker can
                                take, and the cap that puts on hardware_threads().
          --no-bce              Keep every bounds check.
          --bce-lines           Report the bounds checks elided and kept on each line.
          --specs               Print the specializations of each function.
        """);
    out.push('\n');
}

fn sh_append_debug_option(out: u8[>..]&) {
    out.append("""
          --debug               Overflow, range and tag checks that name the source
                                line they fail on, #line mapping, kept locals, and
                                -O0 unless -O1/-O2/-O3 is also passed.
        """);
    out.push('\n');
}

// Suggestions accept at most two edits. A single adjacent swap is one
// typing mistake, even though its Levenshtein distance is two.
fn sh_command_score(a: const u8[:], b: const u8[:]) -> i64 {
    if a.len - b.len > 2 || b.len - a.len > 2 { return 3; }
    if a.len == b.len {
        var i = 0;
        while i < a.len && a[i] == b[i] { i++; }
        if i == a.len { return 0; }
        if i + 1 < a.len && a[i] == b[i + 1] && a[i + 1] == b[i] &&
           a[i + 2..] == b[i + 2..] { return 1; }
    }
    return sh_edit_distance(a, b);
}

// Levenshtein edit distance between two ASCII command words.
fn sh_edit_distance(a: const u8[:], b: const u8[:]) -> i64 {
    var row: i64[>..] = [];
    row.resize(b.len + 1, 0);
    for j in 0..(b.len + 1) {
        row[j] = j;
    }
    for i in 1..(a.len + 1) {
        var diag = row[0];
        row[0] = i;
        for j in 1..(b.len + 1) {
            let up = row[j];
            var best = row[j] + 1;
            let left = row[j - 1] + 1;
            if left < best { best = left; }
            var sub = diag;
            if a[i - 1] != b[j - 1] { sub += 1; }
            if sub < best { best = sub; }
            row[j] = best;
            diag = up;
        }
    }
    row[b.len]
}

// Renders `k help [topic]` into `out`. Returns true if the topic was known.
fn sh_build_help_text(out: u8[>..]&, topic: const u8[:],
                      ext_overview:     const u8[:],
                      ext_compile_opts: const u8[:],
                      ext_lsp_usage:    const u8[:],
                      ext_lsp_opts:     const u8[:],
                      ext_help_kv: const u8[:]) -> bool {
    for cmd in ["add", "remove", "install", "lock", "tree", "audit", "vendor", "publish", "sbom"] {
        if cmd == topic {
            out.append("k add [--dev] [--name module] (owner/repo | --path dir) [--version range | --ref ref]\nk remove module\nk lock | install | tree | vendor [--offline] [--locked]\nk update --deps    Refresh dependency pins\nk audit            Check offline integrity and constraints\nk verify           Run tests/e2e.k and check verification/model.k rows\nk sbom [-o file]   Export CycloneDX 1.5 SBOM JSON for this project\nk publish [--dry-run] [--registry dir] [--sign-key file]  Stage a signed release\n"); return true;
        }
    }
    if topic.len == 0 || sh_bytes_eq(topic, "help") {
        out.append("""
            usage: k <command> [args] [options]
                   k file.k [options] [-- program args...]

            Commands:
              add, remove, lock, install, tree, audit, vendor, verify, publish, sbom
                         Manage k.kcl projects and CycloneDX SBOMs (see k help lock).
              task       Run or list declarative justfile-style tasks in k.kcl.
              init       Initialize a K project or library in an existing directory.
              new        Create a new K project or library directory.
              run        Compile a program and run it in this process, which k
                         file.k does too.
              build      Build an executable or shared library with a C compiler.
              test       Discover and run K tests (*_test.k, test_*.k, fn test_*).
              check      Parse and typecheck a program, and run nothing.
              claims     Print per-function compiler claims, bounds proofs, and FFI assumptions.
              verify     Discharge contracts via pure-K built-in theorem prover (or optional --solver z3).
              query      Query definition-addressed call graph, hashes, and test impact (.k/store).
              api        Emit or check package contract interface summaries (.ki) for review and AI agents.
              ide        Run stateless CLI semantic queries (outline, def, refs, hover, symbols).
              fix        Apply machine-applicable compiler quick fixes (let->var, typos, imports, ?/fails/needs).
              mcp        Serve AI coding agents over the Model Context Protocol (MCP stdio JSON-RPC).
              doc        Show or export documentation for K files and symbols.
              fetch      Fetch the packages a program declares.
              cache      Report, prune, or clean K_HOME build artifacts.
            """);
        out.push('\n');
        out.append(ext_overview);
        out.append("""
              format     Rewrite K files in the standard layout.
              symbolize  Symbolize raw PC backtraces or folded CPU profiles using DWARF.
              doctor     Diagnose the local K compiler, runtime, and toolchain setup.
              toolchain  Report the C compiler, cmake and git found, and K_HOME.
              update     Check for or install a newer release of k.
              version    Print the compiler's version (or --version).
              lsp        Serve an editor over the Language Server Protocol.
              dap        Serve an editor over the Debug Adapter Protocol (via lldb-dap).
              completion Print a shell's completion script for k.
              help       Print this (or --help, -h); with a command, that command's help.

            Common options:
              -O0, -O1, -O2, -O3
                              Inlining level (default -O2).
              --debug         Overflow, range and tag checks that name the source line
                              they fail on.
              --stats         Print what the compile did (declarations, bounds checks
                              removed, files written).
              --color when    Color errors and warnings: auto (on a terminal, unless
                              NO_COLOR is set), always or never.
              -- args...      What follows is the program's arguments.

            Environment:
              K_HOME      Fetched packages, build intermediates and settings
                              (default ~/.klang).
              K_CC        The C compiler, where --cc is not given.
              K_STDLIB    The standard library, where --stdlib is not given.
              K_PROGRESS  plain or live: how progress shows on stderr.

            k <command> --help, or k help <command>, lists a command's options.
            k help c covers writing the C yourself (k -o out.c), and k help
            internals the options for looking into the compiler and testing it. k
            help --man prints all of the help as a man page.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "task") {
        out.append("""
            usage: k task [options] [name] [args...] [-- extra...]
                   k <task-name> [args...] [-- extra...]

            Runs declarative justfile-style recipes declared in the `tasks { ... }`
            block of k.kcl. Walks upward from the current directory (with workspace
            fallback) and executes recipes from the manifest directory.

            Options:
              -l, --list            List public tasks with arguments and descriptions.
              -a, --all             With --list: also show private (`_`-prefixed) tasks.
              --show name           Show a task's full definition (deps, args, env, run).
              -n, --dry-run         Print resolved commands without executing them.
              -q, --quiet           Do not echo commands before running them.
              -f, --manifest path   Use a specific k.kcl file or directory.
              -- args...            Pass remaining arguments into {{ARGS}}.

            Template variables:
              {{param}}             Named recipe parameter (positional or key=val).
              {{K}}                 Current k compiler executable path.
              {{DIR}}               Directory containing the defining k.kcl.
              {{ROOT}}              Workspace root directory (or {{DIR}}).
              {{OS}}, {{ARCH}}      Host OS (macos/linux/windows) and CPU architecture.
              {{ARGS}}              Extra trailing arguments (shell-quoted).
              {{env.VAR[|default]}} Environment variable lookup with optional fallback.

            Step prefixes:
              @cmd                  Silence echoing for this step.
              -cmd                  Ignore non-zero exit status for this step.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "run") {
        out.append("""
            usage: k run file.k [options] [-- program args...]
                   k file.k [options] [-- program args...]

            Compiles the program and runs it in this process with TinyCC, and exits with
            its exit code. What follows -- is the program's arguments. A program that
            starts threads needs k build.

            Options:
              -O0, -O1, -O2, -O3    Inlining level (default -O2).
            """);
        out.push('\n');
        sh_append_debug_option(out);
        sh_append_compile_options(out);
        out.append("""
              --cc name|path        The C compiler for packages' native parts: msvc,
                                    clang-cl, clang, gcc, cc or a path (or K_CC).
              -v                    Print each command that builds a native part, and
                                    what it prints.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "build") {
        out.append("""
            usage: k build file.k [options]

            Builds an executable beside the source with a C compiler on this machine,
            or a shared library with --shared (k toolchain says which), linking the
            runtime and the native parts of the packages the program uses. Intermediates
            go under K_HOME.

            Options:
              -o exe                Where the executable goes.
              --target wasm32-wasip1
                                    Build a WASI command module (.wasm). Set WASI_SDK_PATH
                                    or pass --cc with the WASI SDK clang path.
              --target ape          Build a cross-OS Fat APE executable (.com) via
                                    Cosmopolitan cosmocc (set COSMOCC_PATH or --cc).
              --embed dir           Pack a directory into a deterministic PKZIP section
                                    inside the binary (readable via stdlib `embed`).
              -O0, -O1, -O2, -O3    Inlining level (default -O2). The C compiler
                                    optimizes at every level, unless --debug (-O3 uses -O3).
              --lto                 Enable link-time optimization across the program and runtime.
              --cpu=native          Tune native code generation for the host CPU.
              --debug               Overflow, range and tag checks that name the source
                                    line they fail on, #line mapping, kept locals, -O0
                                    by default, and the C built for a debugger.
              --coverage            Emit #line mappings and Clang source-based coverage
                                    instrumentation (-fprofile-instr-generate -fcoverage-mapping).
            """);
        out.push('\n');
        sh_append_compile_options(out);
        out.append(ext_compile_opts);
        out.append("""
              --cc name|path        The C compiler: msvc, clang-cl, clang, gcc, cc or a
                                    path (or K_CC; by default the first one found).
              --backend native|c    Codegen backend: c (default) or native (direct
                                    pure-K AArch64 Mach-O without a C compiler).
              --split-c N           Split generated C into N shards (1..64), compiled in
                                    parallel with per-shard content-hashed object caching.
              -j, --jobs N|auto     Parallel C compile workers for --split-c (default: auto).
              --standalone          Compile the runtime into the program rather than link
                                    the runtime object built once per C compiler.
              --shared              Build a self-contained shared library (.dll, .dylib or
                                    .so). Its export fns and k_init/k_exit are the
                                    host entry points; implies --standalone.
              --header out.h        With --shared: also write the host's header, declaring
                                    the export fns and k_init/k_exit.
              -v                    Print each command the build runs and what it prints.
              --dry-run             Preview build commands without fetching or writing artifacts.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "check") {
        out.append("""
            usage: k check file.k [options]

            Parses and typechecks the program and what it imports, offline by default.

            Options:
            """);
        out.push('\n');
        sh_append_compile_options(out);
        out.append(ext_compile_opts);
        return true;
    }
    if sh_bytes_eq(topic, "api") {
        out.append("""
            usage: k api [file.k|dir] [options]

            Emits a deterministic contract interface summary (.ki) of types, structs
            (including readonly and invariants), enums, globals, and function signatures
            (including pure/checkfree/abortfree/total/nowrap, fails, needs, requires/ensures).

            Options:
              --write file.ki       Write the generated interface summary to a file.
              --check file.ki       Fail (exit 1) with diff if the API drifted from file.ki.
              --only prefix         Include only symbols whose qualified name starts with prefix.
              --include-docs        Include /// doc comments in text and JSON output.
              --json                Emit machine-readable JSON on stdout.
              --stdlib dir          Override the standard library directory.
              --offline             Do not fetch remote dependencies.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "ide") {
        out.append("""
            usage: k ide <subcmd> <target> [options]

            Stateless CLI semantic code navigation powered by the pure-K LSP analyzer.

            Subcommands:
              outline <file.k>              List top-level and nested symbols with line ranges.
              def <file.k>:<line>:<col>     Jump to the semantic definition (1-based line:col).
              refs <file.k>:<line>:<col>    Find all semantic references across the workspace.
              hover <file.k>:<line>:<col>   Print inferred type, contracts, and documentation.
              symbols <query> <file.k>      Search workspace symbols by substring.

            Options:
              --json                Emit raw LSP JSON results on stdout.
              --stdlib dir          Override the standard library directory.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "fix") {
        out.append("""
            usage: k fix [file.k|dir] [options]

            Apply machine-applicable compiler quick fixes atomically with cascading convergence.

            Options:
              --dry-run             Preview fixes without modifying files on disk.
              --json                Emit structured JSON fix summary on stdout.
              --max-passes <1..8>   Maximum cascading fix passes (default: 4).
              --stdlib dir          Override the standard library directory.
              --offline             Do not fetch remote dependencies.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "mcp") {
        out.append("""
            usage: k mcp [options]

            Start the built-in pure-K Model Context Protocol (MCP) stdio JSON-RPC server
            exposing 9 tools (k_api, k_check, k_fix, k_verify, k_ide, k_query, k_test,
            k_claims, k_format) with a warm in-memory LSP workspace.

            Options:
              --workspace dir       Default workspace root for relative tool targets.
              --stdlib dir          Override the standard library directory.
              --probe               Print MCP protocol version and tool list, then exit.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "query") {
        out.append("""
            usage: k query <subcmd> [target] <file.k> [--json] [--store <dir>]

            Subcommands:
              list        List all indexed definitions with canonical sig_hash & body_hash
              def         Show full definition metadata, hashes, direct callers & callees
              callers     List direct callers of a function
              callees     List direct callees of a function
              impact      Compute reverse-impact closure (affected defs & test_* functions)
              caps        Inspect static capability requirements (needs { ... }) per function
              store-sync  Update .k/store/v1 snapshot and report changed/affected items
              store-diff  Diff against .k/store/v1 snapshot without writing
            """);
        return true;
    }
    if sh_bytes_eq(topic, "claims") {
        out.append("""
            usage: k claims file.k [options]

            Runs typechecking, optimization, and bounds-check elimination offline and
            prints a per-function certificate: checkfree status, proven and kept bounds
            checks with reasons, distinct exact roots, effects, and assumed FFI externs.

            Options:
              --only prefix         Show only functions whose qualified name starts with prefix.
              --json                Emit the certificate as machine-readable JSON on stdout.
              --fail-on-assumed-ffi Exit with status 1 if any reachable extern/FFI is assumed.
            """);
        out.push('\n');
        sh_append_compile_options(out);
        return true;
    }
    if sh_bytes_eq(topic, "verify") {
        out.append("""
            usage: k verify file.k [options]
                   k verify                 (inside a k.kcl project: runs tests/e2e.k)

            Runs modular BCE proofs plus K's built-in pure-K mathematical theorem prover
            (default: builtin, zero external dependencies; optional external SMT via --solver z3)
            with vacuity (witness) checks, planted-mutant able-to-fail checks, spec fn twin
            oracles, quantifiers (forall/exists), SHA-256 proof caching, contract freeze /
            escape-hatch guards, and executable counterexample replay:
              Compiler-Proved | SMT-Verified | Counterexample | Vacuous | Weak-Spec | Unknown | Assumed (FFI)

            Options:
              --only prefix         Verify only functions whose qualified name starts with prefix.
              --only @file          Batch builtin --json verification, one prefix per line.
                                    --check-freeze DIR reads mod_0.lock, mod_1.lock, ...
              --solver path         Prover backend: builtin (default, pure K) or external solver (e.g. z3).
              --timeout ms          Per-obligation solver timeout in milliseconds (default: 5000).
              --no-cache            Bypass the SHA-256 proof cache under K_HOME/verify-cache.
              --freeze path         Write a SHA-256 contract lockfile after verification passes.
              --check-freeze path   Fail closed (ESCAPE_HATCH) if contracts/flags/FFI weakened.
              --emit-repro dir      Write runnable .k counterexample repro files into dir.
              --replay              Execute emitted counterexample repro(s) via k run --no-bce.
              --emit-bmc path       Emit a standalone CBMC/ESBMC C11 verification harness to path.
              --bmc                 Run bounded model checking via cbmc (requires cbmc on PATH).
              --unwind N            Loop unwind bound for --bmc / --emit-bmc (default: 16).
              --sarif path          Write a SARIF 2.1.0 verification report to path.
              --proof-cert path     Write a tamper-evident SHA-256 proof certificate on success.
              --verify-cert path    Verify a proof certificate offline against current source & contracts.
              --emit-smt2 dir       Export reproducible SMT-LIB2 audit files for every ensures into dir.
              --dir dir             Recursively verify every .k file under dir (fail-closed).
              --no-mutant-check     Skip planted-mutant able-to-fail check on ensures clauses.
              --cross-check         Differentially run both builtin and z3 provers (fail closed on any disagreement).
              --stats               Print verification statistics (functions, obligations, solver breakdown).
              --profile             Print per-obligation proof timing, solver hotspots, and slow-assertion diagnostics.
              --json                Emit the tiered verification certificate as JSON on stdout.
            """);
        out.push('\n');
        sh_append_compile_options(out);
        return true;
    }
    if sh_bytes_eq(topic, "fetch") {
        out.append("""
            usage: k fetch [--update] file.k

            Fetches the packages the program declares from git into K_HOME, and
            compiles nothing. A run or a build fetches what is missing as well.

            Options:
              --update              Fetch packages at a tag or branch again (a commit is
                                    never fetched again).
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "format") {
        out.append("""
            usage: k format [--check] file.k|dir...
                   k format [-]

            Rewrites each file in the standard layout, in place: indentation, the
            spaces between tokens, blank lines and trailing commas, with the types
            and =s of a run of declarations lined up in columns. Line breaks stay
            where they are. A directory stands for the .k files under it, less
            those in directories whose names start with a dot and in build trees. With
            no files, or -, it formats standard input to standard output. A file that
            does not parse is left as it is, with its errors.

            Options:
              --check               Write nothing: list the files that are not formatted.

            Exit status:
              0                     Every file is formatted (or now is).
              1                     --check found a file that is not.
              2                     A file does not parse or cannot be read or written,
                                    or an option is wrong.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "lsp") {
        out.append("usage: k lsp [--stdio] [--stdlib dir]");
        out.append(ext_lsp_usage);
        out.push('\n');
        out.append("""
                   k lsp --probe

            Serves an editor over the Language Server Protocol, on stdin and stdout:
            diagnostics as files change, hover, go to definition, references and
            rename, document and workspace symbols, semantic highlighting, signature
            help, completion, inlay hints, folding and selection ranges, code
            lenses, and formatting as k format does. It analyzes the programs whose entry files the editor configures
            (the initializationOptions' entryFiles, with the standard library's
            directory as stdlib) and every open file none of them imports; the
            initializationOptions' commands are the client's own commands a code lens
            may name (klang.run, klang.showInstantiations). It fetches nothing: a
            package not fetched is an error at its import, which k fetch resolves.

            Options:
              --probe               Print the protocol version and exit.
              --stdio               Serve on stdin and stdout, as it does anyway.
              --stdlib dir          The standard library's directory (or K_STDLIB).
            """);
        out.push('\n');
        out.append(ext_lsp_opts);
        return true;
    }
    if sh_bytes_eq(topic, "dap") {
        out.append("""
            usage: k dap [--lldb-dap path] [--stdlib dir] [--cc name|path]
                   k dap --probe

            Serves an editor over the Debug Adapter Protocol on stdin and stdout, driving
            lldb-dap underneath. Launching a .k source file builds it with --debug and uses
            the generated .debug.json layout map to show K frames, K locals and globals,
            decoded K values, clean stepping, and runtime check failure stops.
            The adapter must advertise readMemory support during initialization.

            Options:
              --probe               Find lldb-dap only, without checking its capabilities.
                                    Print its path and exit (1 if not found).
              --lldb-dap path       Path to lldb-dap (or K_LLDB_DAP).
              --stdlib dir          The standard library's directory (or K_STDLIB).
              --cc name|path        The C compiler used when building .k files on launch.
            """);
        out.push('\n');
        return true;
    }
    let ext_found, ext_a, ext_b = sh_kv_lookup(ext_help_kv, topic);
    if ext_found {
        out.append(ext_help_kv[ext_a..ext_b]);
        return true;
    }
    if sh_bytes_eq(topic, "init") {
        out.append("""
            usage: k init [dir] [options]

            Initializes a K project (main.k, main_test.k, .gitignore) or library module
            (<name>.k, <name>_test.k, .gitignore) in dir (default: current directory).

            Options:
              --lib                 Create a reusable library module instead of an executable.
              --name name           Module or project name (default: directory name).
              --force               Overwrite existing scaffold files.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "new") {
        out.append("""
            usage: k new <dir> [options]

            Creates a new K project or library in <dir>. Refuses to overwrite a non-empty
            directory unless --force is given.

            Options:
              --lib                 Create a reusable library module instead of an executable.
              --name name           Module or project name (default: directory name).
              --force               Overwrite existing files in <dir>.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "test") {
        out.append("""
            usage: k test [file.k|dir...] [options]

            Discovers *_test.k and test_*.k files (or explicit .k files) and runs each
            zero-argument fn test_*() (and async fn test_*()) in an isolated child process.
            Files with fn main() run directly as a test case.

            Options:
              --filter pattern      Only run tests whose name contains pattern.
              --affected            Only run tests impacted by changes since the .k/store snapshot.
              --store dir           Directory for the definition-addressed store (default .k/store).
              --seed u64            Set deterministic K_TEST_SEED for testing::Tape tests.
              --replay spec         Replay a shrunk property-test counterexample (K_TEST_REPLAY).
              --prop-iters n        Override property-test iteration budget (K_TEST_PROP_ITERS).
              --list                List discovered tests without running them.
              --require-tests       Fail if no test matches the selection.
              --build               Build each test with the native C compiler instead of TinyCC.
              -u, --update          Accept and rewrite mismatched testing::expect_snapshot() literals.
              --doc                 Extract and execute /// ```k fenced doc-test code blocks.
              -j, --jobs n|auto     Run up to n tests in parallel (default 1; auto uses host cores).
              --coverage            Build with LLVM source coverage and report line coverage summary.
              --timeout seconds     Time limit per test, including compilation (120; 0 disables).
              --max-output bytes    Limit captured output per test (1048576).
              --fail-fast           Stop after the first failing test.
              --json                Report test results as JSON on stdout.
              -O0, -O1, -O2, -O3    Inlining level (default -O2).
              --debug               Enable line-numbered runtime checks and debug info.
              --cc name|path        The C compiler (with --build or native packages).
              --stdlib dir          The standard library's directory (or K_STDLIB).
              --offline             Fetch no remote packages.
              -v                    Print output of passing tests as well as failures.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "doc") {
        out.append("""
            usage: k doc [file.k|dir...] [options]

            Extracts top-level declarations, signatures, fields, variants, and doc comments
            from K source files and prints or writes them as text, Markdown, or JSON.

            Options:
              --symbol name         Filter to declarations matching name or namespace prefix.
              --format fmt          Output format: text (default), markdown, or json.
              -o file               Write output to file instead of stdout.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "symbolize") {
        out.append("""
            usage: k symbolize <binary> <trace-or-folded-file>

            Resolves raw 0x<hex> instruction addresses in crash backtraces or folded
            pprof profiles against <binary> using the platform DWARF symbolizer
            (atos on macOS, llvm-symbolizer or addr2line on Linux/POSIX).
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "doctor") {
        out.append("""
            usage: k doctor [options]

            Checks the local K compiler, standard library, TinyCC JIT runtime, C compiler,
            cmake, git, builtin packages, optional WASI SDK/wasmtime, lldb-dap, and K_HOME.
            Exits with 1 if a required core component is missing.

            Options:
              --cc name|path        Check this C compiler (or K_CC).
              --stdlib dir          Check this standard library directory (or K_STDLIB).
              --lldb-dap path       Check this lldb-dap binary (or K_LLDB_DAP).
              --json                Report results as JSON.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "update") {
        out.append("""
            usage: k update [options]

            Checks for or installs a newer K release from GitHub Releases (or a custom
            mirror via --base-url). Verifies SHA256SUMS in-process, smoke-tests the new
            binary, and atomically swaps the installation directory with rollback on error.

            Options:
              --check               Check whether an update is available without installing.
              --version tag         Install a specific release tag (or KLANG_VERSION).
              --profile name        Release archive profile: default or core.
              --prerelease          Include pre-releases when resolving the newest tag.
              --dir path            Target installation directory (or KLANG_INSTALL_DIR).
              --base-url url        Override release download base URL (https, http, or file://).
              --api-url url         Override GitHub Releases API base URL.
              --verify-sig key|file Verify Ed25519 signature of SHA256SUMS (64-hex key or file).
              --force               Reinstall even if already on the target version.
              --json                Report status as JSON.
              -v                    Print detailed download and extraction output.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "cache") {
        out.append("""
            usage: k cache stats [--json]
                   k cache prune --budget bytes [--json]
                   k cache clean [--all] [--json]

            Reports cache sizes under K_HOME. Prune applies a byte budget to managed
            runtime and locked native package outputs, removing idle entries oldest first.
            Clean removes all idle managed artifacts (or all K_HOME/build intermediates
            with --all).

            Options:
              --budget bytes        Maximum managed artifact bytes after pruning.
              --all                 With clean: also remove K_HOME/build intermediates.
              --json                Report as JSON.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "toolchain") {
        out.append("""
            usage: k toolchain [--cc name|path] [--json] [--refresh]

            Reports the C compiler a build would use, cmake, git, K_HOME and the
            modules compiled into k. Exits with 1 when there is no C compiler.

            Options:
              --cc name|path        Look for this C compiler: msvc, clang-cl, clang, gcc,
                                    cc or a path (or K_CC).
              --json                Report as JSON.
              --refresh             Set up Visual Studio's environment again rather than
                                    take the one kept from last time.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "version") {
        out.append("""
            usage: k version
                   k --version

            Prints the compiler's version and the runtime's: a hash of the runtime's
            text, which the runtime that k --emit-runtime writes has to match.
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "completion") {
        out.append("""
            usage: k completion bash|zsh|fish|powershell

            Prints the script that completes k's commands, options and .k
            files in that shell. To have it in every shell:

              bash        k completion bash > ~/.local/share/bash-completion/completions/k
              zsh         k completion zsh > "${fpath[1]}/_k"
              fish        k completion fish > ~/.config/fish/completions/k.fish
              powershell  k completion powershell >> $PROFILE

            or, for the shell at hand, source <(k completion bash) (or zsh).
            """);
        out.push('\n');
        return true;
    }
    if sh_bytes_eq(topic, "c") {
        out.append("""
            usage: k -o out.c file.k [options]
                   k --emit-runtime runtime.c
                   k --<package>-link msvc|cc

            Writes the program's C, for a build of your own or a C host. It links with
            the runtime that --emit-runtime writes, compiled once with the C compiler
            and flags the programs use. k build --dry-run prints the commands for
            the program at hand.

            Options:
              -o out.c              Write the program's C rather than run it.
              --split-c N           Split C output into out_common.h + N shards (1..64)
                                    for parallel C builds and smaller translation units.
              --standalone          Write C that holds the whole runtime and builds alone.
              --header out.h        Also write a header for a C host, which supplies main,
                                    starts the program through k_init and may end it
                                    through k_exit.
              --debug-map out.json  With --debug: write the JSON layout and symbol map
                                    consumed by k dap.
              --natvis out.natvis   With --debug: write a Visual Studio Natvis visualizer
                                    for the program's K types.
              --include header.h    Have the C include this header (may be repeated).
              --jit                 Also run the program in this process.
              --emit-runtime out.c  Write the runtime's C.
              --<package>-link msvc|cc
                                    Print the response file that links the native part of
                                    a package compiled into k (--gfx-link cc).
              -O0, -O1, -O2, -O3    Inlining level (default -O2).
            """);
        out.push('\n');
        sh_append_debug_option(out);
        sh_append_compile_options(out);
        return true;
    }
    if sh_bytes_eq(topic, "internals") {
        out.append("""
            usage: k [options] file.k

            Options for looking into what the compiler does, and for its test suite.

            Options:
              --tokens              Print the file's tokens.
              --parse               Stop after parsing.
              --check               Stop after typechecking, as k check does.
              --dump                Print the parsed program back as source.
              --dump-docs           Print the documentation comments of the program's
                                    declarations, fields and variants.
              --dump-file out       Write that dump to a file, and go on.
              --roundtrip           Check that the dump parses and dumps back to itself.
              --multi-test file...  Compile each file as a run of its own would, ending what
                                    each printed with a line on stdout and on stderr:
            """);
        out.append("\n                        `");
        out.append(SH_MULTIMARK);
        out.append(" <code> <file>`.\n");
        out.append("""
                                    A % in -o stands for each file's name.
              --bce-test            Verify the `// bce:elide` and `// bce:keep` annotations.
              --unsafe-no-rf-check  Leave out the checks after calls that a `return ...
                                    from` can pass through: unsound, for pricing them only.
              --no-copy-elision     Copy every argument and result of a fixed struct over
                                    256 bytes, which the C otherwise often shares: a
                                    reference the same program must print the same with.
              --no-restrict         Disable C __restrict qualifiers derived from distinct
                                    exact concrete roots (for A/B testing and debugging).
              --native-fallback-report
                                    Audit all live specializations for the native ARM64
                                    backend and report functions that require fallback
                                    (use --native-fallback-report=json for JSON).
              --gen-runtime-header  Regenerate src/runtime_inline.h from src/runtime/.

            k format --verify file.k|dir... formats each file in memory and
            writes nothing: it checks the result as a format does, and that formatting
            it again changes nothing, and skips a file that does not parse.
            """);
        out.push('\n');
        return true;
    }
    false
}

// Parses a byte size with an optional K, M, G, or T (and trailing B) suffix.
fn sh_parse_size(raw: const u8[:]) -> bool, u64 {
    var end = raw.len;
    if end > 0 && sh_to_upper(raw[end - 1]) == 'B' {
        end -= 1;
    }
    if end == 0 { return false, 0; }
    var mult: u64 = 1;
    let last = sh_to_upper(raw[end - 1]);
    if last == 'K' {
        mult = 1024;
        end -= 1;
    } else if last == 'M' {
        mult = 1048576;
        end -= 1;
    } else if last == 'G' {
        mult = 1073741824;
        end -= 1;
    } else if last == 'T' {
        mult = 1099511627776;
        end -= 1;
    }
    if end == 0 || end > 18 { return false, 0; }
    let ok, n = sh_parse_u64_dec(raw[0..end]);
    if !ok { return false, 0; }
    let max_u64: u64 = 18446744073709551615;
    if n > max_u64 / mult { return false, 0; }
    return true, n * mult;
}

fn sh_parse_c_uint(raw: const u8[:]) -> bool, u64 {
    let a, b0 = sh_trim_bounds(raw);
    var b = b0;
    while b > a {
        let ch = sh_to_lower(raw[b - 1]);
        if ch == 'u' || ch == 'l' {
            b -= 1;
        } else {
            break;
        }
    }
    if b <= a || (b - a) > 19 { return false, 0; }
    return sh_parse_u64_dec(raw[a..b]);
}

// Parses a C runtime macro value: integer with C suffixes or `(N << M)`.
fn sh_parse_config_value(raw: const u8[:]) -> bool, u64 {
    var a, b = sh_trim_bounds(raw);
    while b - a >= 2 && raw[a] == '(' && raw[b - 1] == ')' {
        a += 1;
        b -= 1;
        let na, nb = sh_trim_bounds(raw[a..b]);
        let base = a;
        a = base + na;
        b = base + nb;
    }
    let slice = raw[a..b];
    let sh = sh_find_sub(slice, 0, "<<");
    if sh >= 0 {
        let ok1, lhs = sh_parse_c_uint(slice[0..sh]);
        let ok2, rhs = sh_parse_c_uint(slice[(sh + 2)..slice.len]);
        if !ok1 || !ok2 || rhs > 63 { return false, 0; }
        return true, lhs << rhs;
    }
    return sh_parse_c_uint(slice);
}

fn sh_takes_value(verb: const u8[:], arg: const u8[:]) -> bool {
    if sh_bytes_eq(arg, "--stdlib") || sh_bytes_eq(arg, "--cc") || sh_bytes_eq(arg, "--color") ||
       sh_bytes_eq(arg, "-o") || sh_bytes_eq(arg, "--cordis-manifest") || sh_bytes_eq(arg, "--backend") {
        return true;
    }
    if sh_bytes_eq(verb, "task") {
        return sh_bytes_eq(arg, "--show") || sh_bytes_eq(arg, "--manifest") || sh_bytes_eq(arg, "-f");
    }
    if sh_bytes_eq(verb, "test") {
        return sh_bytes_eq(arg, "--filter") || sh_bytes_eq(arg, "--timeout") ||
               sh_bytes_eq(arg, "--max-output") || sh_bytes_eq(arg, "--store") ||
               sh_bytes_eq(arg, "--seed") || sh_bytes_eq(arg, "--replay") ||
               sh_bytes_eq(arg, "--prop-iters") || sh_bytes_eq(arg, "-j") ||
               sh_bytes_eq(arg, "--jobs");
    }
    if sh_bytes_eq(verb, "query") {
        return sh_bytes_eq(arg, "--store");
    }
    if sh_bytes_eq(verb, "doc") {
        return sh_bytes_eq(arg, "--symbol") || sh_bytes_eq(arg, "--format");
    }
    if sh_bytes_eq(verb, "new") || sh_bytes_eq(verb, "init") {
        return sh_bytes_eq(arg, "--name");
    }
    if sh_bytes_eq(verb, "cache") {
        return sh_bytes_eq(arg, "--budget");
    }
    if sh_bytes_eq(verb, "dap") || sh_bytes_eq(verb, "doctor") {
        return sh_bytes_eq(arg, "--lldb-dap");
    }
    if sh_bytes_eq(verb, "update") {
        return sh_bytes_eq(arg, "--version") || sh_bytes_eq(arg, "--dir") ||
               sh_bytes_eq(arg, "--profile") || sh_bytes_eq(arg, "--base-url") ||
               sh_bytes_eq(arg, "--api-url") || sh_bytes_eq(arg, "--verify-sig");
    }
    if sh_bytes_eq(verb, "publish") {
        return sh_bytes_eq(arg, "--registry") || sh_bytes_eq(arg, "--sign-key");
    }
    if sh_bytes_eq(verb, "sbom") {
        return sh_bytes_eq(arg, "-o");
    }
    if sh_bytes_eq(verb, "api") {
        return sh_bytes_eq(arg, "--write") || sh_bytes_eq(arg, "--check") ||
               sh_bytes_eq(arg, "--only") || sh_bytes_eq(arg, "--stdlib");
    }
    if sh_bytes_eq(verb, "ide") {
        return sh_bytes_eq(arg, "--stdlib");
    }
    if sh_bytes_eq(verb, "fix") {
        return sh_bytes_eq(arg, "--stdlib") || sh_bytes_eq(arg, "--max-passes");
    }
    if sh_bytes_eq(verb, "mcp") {
        return sh_bytes_eq(arg, "--stdlib") || sh_bytes_eq(arg, "--workspace");
    }
    if sh_bytes_eq(verb, "claims") {
        return sh_bytes_eq(arg, "--only") || sh_bytes_eq(arg, "--diagnostics") ||
               sh_bytes_eq(arg, "--diagnostics-file") || sh_bytes_eq(arg, "-D");
    }
    if sh_bytes_eq(verb, "verify") {
        return sh_bytes_eq(arg, "--only") || sh_bytes_eq(arg, "--solver") ||
               sh_bytes_eq(arg, "--timeout") || sh_bytes_eq(arg, "--freeze") ||
               sh_bytes_eq(arg, "--check-freeze") || sh_bytes_eq(arg, "--emit-repro") ||
               sh_bytes_eq(arg, "--emit-bmc") || sh_bytes_eq(arg, "--unwind") ||
               sh_bytes_eq(arg, "--sarif") || sh_bytes_eq(arg, "--proof-cert") ||
               sh_bytes_eq(arg, "--verify-cert") || sh_bytes_eq(arg, "--emit-smt2") ||
               sh_bytes_eq(arg, "--dir") ||
               sh_bytes_eq(arg, "--diagnostics") ||
               sh_bytes_eq(arg, "--diagnostics-file") || sh_bytes_eq(arg, "-D");
    }
    if verb.len > 0 && !sh_bytes_eq(verb, "run") && !sh_bytes_eq(verb, "check") &&
       !sh_bytes_eq(verb, "build") && !sh_bytes_eq(verb, "fetch") {
        return false;
    }
    if sh_bytes_eq(arg, "--dump-file") || sh_bytes_eq(arg, "--stack-reserve") ||
       sh_bytes_eq(arg, "--diagnostics") || sh_bytes_eq(arg, "--diagnostics-file") ||
       sh_bytes_eq(arg, "--emit-runtime") || sh_bytes_eq(arg, "--compile-shader") ||
       sh_bytes_eq(arg, "--shader-source") || sh_bytes_eq(arg, "--header") ||
       sh_bytes_eq(arg, "--debug-map") || sh_bytes_eq(arg, "--natvis") ||
       sh_bytes_eq(arg, "--include") || sh_bytes_eq(arg, "--target") ||
       sh_bytes_eq(arg, "--embed") ||
       sh_bytes_eq(arg, "-D") || sh_bytes_eq(arg, "--cordis-lock") {
        return true;
    }
    sh_starts_with(arg, "--") && sh_ends_with(arg, "-link")
}

fn sh_stack_cfg_val(runtime_h: const u8[:], cdefines_nul: const u8[:],
                    name: const u8[:], default_macro: const u8[:]) -> u64 {
    var out: u64     = 0;
    var key: u8[>..] = [];
    key.append("#define ");
    key.append(if default_macro.len > 0 { default_macro } else { name });
    key.push(' ');
    let at = sh_find_sub(runtime_h, 0, key[..]);
    if at >= 0 {
        let start = at + key.len;
        var end = sh_find_byte(runtime_h, start, '\n');
        if end < 0 { end = runtime_h.len; }
        let c = sh_find_sub(runtime_h[start..end], 0, "/*");
        if c >= 0 { end = start + c; }
        let ok, v = sh_parse_config_value(runtime_h[start..end]);
        if ok { out = v; }
    }
    var pos: i64 = 0;
    while pos < cdefines_nul.len {
        let nul = sh_find_byte(cdefines_nul, pos, 0);
        if nul < 0 { break; }
        let d = cdefines_nul[pos..nul];
        pos = nul + 1;
        let eq = sh_find_byte(d, 0, '=');
        let dname = if eq < 0 { d } else { d[0..eq] };
        if sh_bytes_eq(dname, name) {
            let val_s: const u8[:] = if eq < 0 { "1" } else { d[(eq + 1)..d.len] };
            let ok, v = sh_parse_config_value(val_s);
            if ok { out = v; }
        }
    }
    out
}

fn sh_stack_config_of(runtime_h: const u8[:], cdefines_nul: const u8[:], wasi: bool, out: u8[>..]&) {
    let reserve = sh_stack_cfg_val(runtime_h, cdefines_nul, "K_STACK_RESERVE",
                                   if wasi { "K_WASI_STACK_RESERVE" } else { "" });
    let gap: u64 = if wasi { 1 } else { sh_stack_cfg_val(runtime_h, cdefines_nul, "K_STACK_GAP", "") };
    let budget = sh_stack_cfg_val(runtime_h, cdefines_nul, "K_STACK_BUDGET",
                                  if wasi { "K_WASI_STACK_BUDGET" } else { "" });
    let maxstacks = sh_stack_cfg_val(runtime_h, cdefines_nul, "K_MAX_STACKS", "");
    format(out, reserve); out.push(0);
    format(out, gap); out.push(0);
    format(out, budget); out.push(0);
    format(out, maxstacks); out.push(0);
}
