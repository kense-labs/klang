# Test child arguments

Run `z3 verification/test-argv/check.smt2` for unsat then sat. The [Cordis framing argument](../cordis-argv/README.md) applies to any positive count here. The old final sentinel admits an extra Windows field. The JIT and native build commands end in the terminated source name. Native execution ends in the terminated binary name. All preceding bytes and capture calls are unchanged. The model assumes nonempty fields and does not model process creation or timeouts.

The Windows Release selfhost_k_test failed all 18 cases with "multiple input files given" before the change and passed afterwards.

The final implementation centralizes the correction in fs_child_argv_len for both capture and progress. The original builders retain the sentinel. Run `z3 verification/test-argv/shared.smt2` for unsat, sat and unsat. The prefix slice excludes at most the last byte. For k explicit empty arguments after a nonempty final field, the wire ending contains the terminator, k empty fields and a sentinel. Exactly k empty fields remain visible to Windows. A double NUL alone encodes a terminator and sentinel, just as on POSIX. Unsentineled single-NUL endings do not change.
