# Recursive compiler frames

The type checker finishes statement work before descending into a block tail and checks result provenance after returning. Block dispatch bypasses the other expression handlers. Binary operand traversal no longer retains branch-flow and result-checking locals. The optimizer dispatches blocks separately and the emitter isolates binary operations. Native stack limits, checks and compiler flags are unchanged.

## Models

Run `z3 dispatch.smt2` here. Expected answers are unsat, unsat and sat. The first query checks a single block's bookkeeping and child input equivalence, treating type and diagnostic computation as shared opaque functions. The second compares dispatch under all five operator classes and both implicit-variant flags. The third witnesses a right-first comparison with an active tail.

A temporary CBMC 6.11.0 model checked zero to four nested scopes, symbolic return and argument contexts, operand events, arbitrary result tags and an injected failure at an event. With unwind 14 and unwinding assertions, all 176 checks passed, including generated safety checks. Reverse inference and an operand failure were reachable. Omitting statement context restoration failed the final context assertion. These models abstract the branch handlers and do not prove the compiler implementation. The checks below exercise the implementation.

## Implementation checks

On macOS ARM64, compile the standalone bootstrap translation unit for d487bb1 and the new version with Clang -O0 -fstack-usage, linking the same host objects. Sum the reported static frame sizes along each repeated path. Sizes exclude other transient calls.

|Path|Before, bytes|After, bytes|
|---|---:|---:|
|Block type checking|31872|5984|
|Binary type checking|75312|13824|
|Block optimization|7488|800|
|Node emitter dispatch and binary handler|38240|13728|

The macOS format suite and test/deep_expressions.py passed with the rebuilt compiler, including the native build and division-by-zero ordering case. Explicit JIT execution printed 6001, 6001, 5001.0, false and -1999. The 10000-block dump was 5143886 bytes and matched the optimized reference compiler. Both deep inputs previously overflowed the native stack.

For each top-level .k file in test/codegen and test/lifetimes, compare -O2 output at the same file path, status and both diagnostic streams. For test/errors_tc compare --check status and both streams. All 257 code generation and 136 lifetime fixtures compiled identically, and all 2089 error fixtures failed identically.

Linux ARM64 GCC -O0 passed the dump and JIT checks, both bootstrap stages matched, and all seven CTests passed. The guard_runs(300, 200) fixture from test/run_tests.py compiled and ran with output 299 -1 5 3. The 6000-call rejection fixture with 32 blocks per call produced the depth diagnostic on both platforms.

The 2000-call acceptance fixture remains unresolved. The reported depth moved from 201 to 277 on macOS and from 790 to 895 on Linux. macOS guard_runs still stops at 124 calls, up from 91.
