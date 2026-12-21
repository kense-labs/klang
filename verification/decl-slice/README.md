# Hoisted declaration slice

The scanner in src/k/compiler/cg_frames.k accepts nonempty identifiers separated by exactly one ASCII space. Let a be ts, b the end of the type, c be nm_e and n the line length. The suffix starts at c. Before this change, the emitter appended the type, pushed a space and appended the name. A single append of line[a..c] now covers those three writes. Indentation and the semicolon with newline are emitted separately as before.

The [frozen rule](rules.md) covers the local transformation. Run `z3 verification/decl-slice/check.smt2` from the repository root. Expect sat for a legal input, then unsat for any length, bound or byte mismatch. The array permits arbitrary integer values outside the separator, including every possible byte.

An external CBMC 6.11.0 harness used signed 64-bit offsets with 0 ≤ a < b < b+1 < c < n, and 0 ≤ j < c−a. It checked the length, bounds and original source index in each of the three regions with signed overflow checking enabled. All 17 checks passed. A separate run with a negated witness assertion for each region reached all three covers under dmoka bmc-run.sh. The model assumes scan acceptance and distinct source and destination buffers. It does not model the allocator or the host compiler.

On macOS ARM64 the stage-1 C and header matched the regenerated bootstrap. Before and after this change the standalone C and header for both mock_inference.k and tcp_read_fixture.k under extensions/cordis/test/cordis compared byte-for-byte at -O0 and -O2 with identical output paths. Windows MSVC previously reported malformed declarations in those fixtures. This comparison does not establish the cause of the Windows failure.
