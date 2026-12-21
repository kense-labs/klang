# Fixed payloads in variable-layout matches

The enum storage cache deliberately removes the variable-layout flag. A reference binder can retain it. For a fixed payload inside a variable-layout match, the old declaration therefore named a different C struct from the one used in the equality helper. The new declaration uses the type of the checked binding after confirming the instance and variant. No payload is copied and relative offsets still use the original field addresses.

Run `z3 select.smt2` here. Expected results are unsat for disagreement with the rule, then sat for each branch. A separate CBMC 6.11.0 model of the nested guards passed the equivalence assertion and reached both branch witnesses. Both models check the decision given type metadata. They do not prove the type checker or the generated C.

On Linux ARM64 the previous compiler failed GCC 15.2 with `-Werror=incompatible-pointer-types` on both operands of the Link comparison. Reproduce the fixed case from the repository root with a rebuilt compiler on PATH.

```sh
set -eu
tmp=$(mktemp -d)
f=test/codegen/relative_bytes_equality.k
for opt in -O0 -O2
do
    k "$opt" --standalone --stdlib stdlib -o "$tmp/eq.c" "$f"
    gcc "$opt" -Werror=incompatible-pointer-types "$tmp/eq.c" -lm -pthread -o "$tmp/eq"
    "$tmp/eq" > "$tmp/native"
    k "$opt" --jit --stdlib stdlib "$f" > "$tmp/jit"
    cmp "$tmp/native" test/expected/relative_bytes_equality.out
    cmp "$tmp/jit" "$tmp/native"
done
```

Both levels passed, also with K_DEBUG=1. The 12 relative codegen fixtures were exercised at both levels with native and JIT execution, including the expected offset overflow diagnostics for relative_results and relative_declarations.
