# Native Windows tools

Run `z3 verification/windows-tools/check.smt2` for unsat then sat. The model covers ASCII drive recognition, path length guards and the DAP capture selection with a terminated last argument and one sentinel. It assumes successful pipe creation and faithful directory operations. It does not verify kernel APIs or timing accuracy.

Windows 11 x64, MSVC 19.44, rustc 1.98.1. A mock help probe that inherited the active client input timed out after 10.2 seconds. Isolating stdin in the reproducer yielded the expected initialization error in 0.52 seconds. The K implementation requests a separate pipe using one newline followed by EOF. The real backend still uses its own protocol pipes. The existing runtime can fall back to inherited input on pipe allocation failure. The mock and debug-map tests passed. The system PATH lacked lldb-dap. A separate LLVM 22.1.8 run with the missing Python 3.11 dependency supplied in the test environment reached live initialization.

The [runner](../../bench/diagnostics/run-medium.md) rejected relative, D:relative, /root, 1:/bad and an existing directory. A fresh drive-rooted sum run checked three outputs and produced 90 verified measurements. This was a functional smoke test during other builds.

The live session built the debug target and started it. The adapter did not receive a launch response before a 100 s diagnostic deadline. A separate direct lldb-dap connection using the same executable also initialized but did not answer launch within 30 s. This leaves live stepping and breakpoint behavior unverified. Neither timeout is part of the shipped code.
