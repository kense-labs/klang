# Recursive call checking

For an ordinary call, overload selection and argument preparation now finish before recursive specialization starts. The call plan contains the winning function and scratch indexes. Direct results leave the winner unset. The caller owns the destination cleanup throughout. A second plan distinguishes a fresh body from cache hits, errors and extern declarations. It retains root and narrowing marks until after environment reads. Signature construction, result adaptation, task cleanup and cycle replay have separate frames.

## Verification boundary

Run `z3 plan.smt2` from this directory. Expected answers are unsat, unsat and sat. The first query compares marked stack truncation against conditional deferred cleanup for arbitrary nonnegative lengths, including already shortened stacks. The second compares evaluation and source order for implicit variants. The final query witnesses reverse inference with live marks.

A temporary CBMC 6.11.0 event model used arbitrary 32-bit targets excluding NO_ID, arbitrary 32-bit argument indexes, initial scratch depths 0 through 65535 and seven outcomes covering direct return, early errors, cache reuse and fresh bodies. It compared event order, diagnostics, body and environment-read counts, argument lifetime and cleanup. Unwind 18 with unwinding assertions passed 140 properties including generated safety checks. The coverage run reached direct, cache, fresh and body-error witnesses. These are control-flow models. Actual overload resolution and diagnostics are checked separately by differential compilation.

## Reproduction

Use the existing generators in test/run_tests.py. From the repository root with a Debug build in build, run the following in a fresh temporary directory via the indicated paths.

```sh
set -eu
d=$(mktemp -d)
PYTHONPATH=test:scripts python3 - "$d" <<'PY'
from pathlib import Path
from run_tests import call_chain, guard_runs
import sys
d = Path(sys.argv[1])
(d / "chain.k").write_text(call_chain(2000))
(d / "guards.k").write_text(guard_runs(300, 200))
(d / "reject.k").write_text(call_chain(6000, 32))
PY
for n in chain guards
do
    build/k -O0 --check "$d/$n.k"
    build/k -O0 --jit "$d/$n.k"
    build/k -O2 --standalone --stdlib stdlib -o "$d/$n.c" "$d/$n.k"
    cc -O2 "$d/$n.c" -lm -pthread -o "$d/$n"
    "$d/$n"
done
if build/k -O0 --check "$d/reject.k" 2>"$d/err"
then exit 1
fi
grep 'call path too deep' "$d/err"
```

On macOS ARM64 the Debug compiler produced 3 for the chain and 299 -1 5 3 for the guards in JIT and native runs. The nested rejection case reported a depth of 286. With the same host objects and Clang -O0 -fstack-usage, the call checker frame fell from 179104 to 3856 bytes, and the specialization lookup frame from 9744 to 208 bytes. These are individual frames on the recursive path. Large preparation frames still exist while resolving arguments. A 3000-call probe reached the existing safety check at 2185 calls, compared with 277 before the change.

Against a8dfd9e using identical host objects, compare status, stdout, stderr and generated C at identical output paths. All 257 test/codegen and 136 test/lifetimes top-level K fixtures produced identical -O2 output. All 2089 test/errors_tc fixtures failed identically under --check. The macOS format and deep expression suites passed, and the 10000-block dump matched the previous release compiler.

On Linux ARM64 with GCC -O0 for the self-hosted compiler, both accepted programs gave the same outputs via JIT and native execution. The nested rejection case stopped at 551 calls. The Linux stage 1 and stage 2 bootstrap files and macOS Debug stage 1 matched the checked-in bootstrap byte for byte.
