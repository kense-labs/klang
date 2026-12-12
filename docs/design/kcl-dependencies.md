# Project dependency resolution

A program has one namespace per package. A successful build therefore needs one source identity and one version satisfying every incoming requirement. The source belongs to the project contract. A selected revision belongs to the build record. Cache contents are disposable.

## Implementation sequence and gates

1. Parse the declarative KCL subset without executing expressions, commands or environment lookups. Reject ambiguous sources, unknown keys, duplicate names, invalid identifiers and malformed versions. Keep the existing no-manifest path intact.
2. Resolve the complete graph from the selected project or workspace. Local paths are relative to their declaring file. Match every incoming constraint and backtrack on incompatible releases. Development dependencies must not become runtime imports.
3. Serialize a canonical lock with resolved Git commits and SHA-256 content hashes. Serialize writers and atomically replace a lock only after validating the whole graph. An offline operation cannot resolve a new remote revision. A strict reader must reject a changed input or dependency.
4. Route CLI and loader through the same resolver. Preserve the existing compiler updater. Exercise package editing, immutable replay, workspaces, tests, vendoring, verification, local publication and migration.
5. Exercise the built compiler on local projects and Git fixtures. Check solver properties against independent enumeration. Model publication, stale inputs, concurrent writers, crashes and offline consumers with TLC at two sizes. Plant counterexamples and retain the actual coverage and limits.
