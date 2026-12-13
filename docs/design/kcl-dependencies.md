# Project dependency resolution

A program has one namespace per package. A successful build therefore needs one source identity and one version satisfying every incoming requirement. The source belongs to the project contract. A selected revision belongs to the build record. Cache contents are disposable.

## Implementation sequence and gates

1. Parse the declarative KCL subset without executing expressions, commands or environment lookups. Reject ambiguous sources, unknown keys, duplicate names, invalid identifiers and malformed versions. Keep the existing no-manifest path intact.
2. Resolve the complete graph from the selected project or workspace. Local paths are relative to their declaring file. Match every incoming constraint and backtrack on incompatible releases. Development dependencies must not become runtime imports.
3. Serialize a canonical lock with resolved Git commits and SHA-256 content hashes. Serialize writers and atomically replace a lock only after validating the whole graph. An offline operation cannot resolve a new remote revision. A strict reader must reject a changed input or dependency.
4. Route CLI and loader through the same resolver. Preserve the existing compiler updater. Exercise package editing, immutable replay, workspaces, tests, vendoring, verification, local publication and migration.
5. Exercise the built compiler on local projects and Git fixtures. Check solver properties against independent enumeration. Model publication, stale inputs, concurrent writers, crashes and offline consumers with TLC at two sizes. Plant counterexamples and retain the actual coverage and limits.

## Project files

The compiler historically learned package sources from import statements. That works for one entry file. A build, its tests and independent verification programs need a common set of choices. This design gives those programs the same manifest and the same reviewed lock.

A small example with a tagged Git package and a local development helper follows. The tag example assumes the repository has a matching release.

~~~kcl
package {
    name = "demo"
    version = "0.1.0"
    license = "MIT"
    edition = "2026"
}
toolchain { version = ">=0.2.2" }
dependencies {
    io_buffer = { git = "kense-labs/k-io-buffer" ref = "main" }
    math = { git = "example/math" version = "^1.2.3" }
}
dev_dependencies {
    fixtures = { path = "../fixtures" }
}
build { entry = "src/main.k" output = "build" }
test { directory = "tests" }
verification { directory = "verification" }
~~~

This is a declarative KCL subset. It accepts double-quoted strings without escapes, optional comma or semicolon separators, # and // line comments and a list of workspace members. No evaluation, interpolation or external programs are allowed in the manifest. License, description and edition are metadata. Toolchain constraints check the running version. A manifest is limited to 1 MiB. Package names use ASCII letters, digits, underscores and interior hyphens. Project entry, output, test and verification paths must be relative and cannot contain parent components. This restriction does not apply to local dependency paths. Dependency keys must be ASCII module identifiers. An imported module x must have x.k at its package root. The compiler preserves source imports in standalone files. In managed projects declare external packages here. Tests may still use a path import of their own project root.

Use a relative path or one Git source with either ref or version. Versions support a single complete SemVer with optional =, >, >=, <, <=, ^ or ~, or *. Prereleases need a prerelease comparator with the same numeric core. Release tags may have a v prefix. Resolution starts with the highest matching tag and can backtrack on later requirements. The graph and the search each have a limit of 4,096 nodes or attempts. Conflicts fail the command. Use a full commit ID for immutable input. The first 150 experimental packages can be fetched on main without release tags.

## Command sequence

~~~sh
k new demo
cd demo
k add kense-labs/k-io-buffer
k lock
k tree
k vendor
k audit
k install --offline --locked
k build --offline --locked
k test --offline --locked
~~~

Use import io_buffer; in main.k. An existing directory can use k init. The add and remove commands edit only the selected manifest. Run k lock after editing. Use k add --dev --path ../fixtures or k remove fixtures for test-only packages. An explicit --name overrides inference. The default branch is main. Numeric Git refs that look like versions have a distinct lock key. A ref beginning with @ is escaped with another @. After upgrading an old lock containing such a ref, run k lock online and review the selected commit. Use --ref for another branch, tag or full commit, or --version for a range. k install creates a missing lock by default and otherwise replays the existing one. k update --deps refreshes Git pins. Bare k update retains compiler update behavior. A malformed lock fails closed. Locked test selection validates the project even when no tests match. Review or restore it before proceeding.

A workspace root may contain just the following block.

~~~kcl
workspace { members = ["client", "shared"] }
~~~

Place a separate manifest in each member directory and declare a path edge where needed. Resolve the whole workspace from its root, then run application commands in individual members. Discovery stops at a Git boundary. Nested workspaces are rejected. Development edges of external dependencies are skipped. The lock covers development inputs even for ordinary builds, while module visibility follows the selected entry point.

## Artifacts and trust

Commit k.kcl and k.lock together. The tab-separated KLOCK 1 file records workspace manifest hashes, resolved Git sources and commits, directory hashes and ordered edges. A final SHA-256 covers the preceding bytes. Directory hashes use sorted breadth-first traversal, byte lengths and relative names. The traversal skips .git, .k-state, k.lock, build and .DS_Store. Links and unreadable entries fail. Use build as the artifact directory for packages. Keep local paths portable and source trees free from unrelated files. The checksum detects damage. Review commits and hashes from a trusted source before running code.

k audit validates integrity and requirements offline. It does not consult a vulnerability database. k vendor stages and checks Git source copies under vendor. Existing mismatching copies are rejected. k verify runs the project's e2e.k and model.k offline with a lock. Each model line must contain the next zero-based integer, expected and actual bits and a true postcondition bit. Run the separate model checker for temporal properties.

Application builds produce native executables. The default library scaffold uses a namespace in name.k and output build. Its implicit build type-checks the source and stages a source artifact in build/name/version-hash. k publish --dry-run checks the library and prints its digest. k publish writes one immutable source version under K_HOME/registry/name/version on this machine. It never creates a Git tag or uploads to a remote registry. The source copy omits k.lock. Consumers resolve the package's declared dependencies. Local path dependencies need the same relative layout.

## Declarative tasks (`tasks { ... }`)

A manifest (including a workspace root or a standalone tasks-only `k.kcl`) may declare a `tasks { ... }` block providing `justfile`-style project recipes while preserving strict declarative parsing (zero command execution or environment lookup during `k lock`/`k audit`):

~~~kcl
tasks {
    fmt = "k format ."
    ci  = ["k lock --offline", "k audit", "k test --locked"]
    build = {
        desc = "Build optimized binary"
        deps = ["fmt"]
        args = ["profile=O3", "out=build/demo"]
        env  = { K_PROGRESS = "plain" }
        cwd  = "."
        run  = "\"{{K}}\" build main.k -{{profile}} -o {{out}}"
    }
}
~~~

Run `k task --list` to inspect recipes, `k task --show <name>` to view details, `k task --dry-run <name>` to preview commands, or invoke `k task <name> [args...]` (and bare `k <name> [args...]` when `<name>` does not collide with a built-in verb or file). Supports topological dependency resolution with cycle detection and diamond deduplication, named/positional arguments with defaults, `{{K}}`/`{{DIR}}`/`{{ROOT}}`/`{{OS}}`/`{{ARCH}}`/`{{ARGS}}`/`{{env.VAR|default}}` interpolation, `dotenv`, `os` guards, and `@` (silent) / `-` (ignore error) step prefixes.

See [the verification report](https://github.com/kense-labs/klang/blob/main/verification/kcl/README.md) for check boundaries and counterexamples.
