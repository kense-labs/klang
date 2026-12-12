# Host byte callbacks

The host table stores function addresses as u64. The argument at each buffer position must still be a byte pointer. An integer of the same width gives the wrong indirect call type. Read-only input uses a const byte reference. Writable output uses a mutable byte reference. The K emitter preserves the pointed-to qualifier in both the public export and the indirect call, while K checks writes inside the function. The C header for an existing export taking a const byte reference therefore gains the qualifier. Regenerate matching declarations for C callers.

Empty input uses a stable byte with length zero so operations such as clearing a reply still run. An empty output copy does nothing. DAP uses thread-local fixed arrays, passes the actual length to the host and rejects invalid read counts before consuming the buffer. The three DAP thread entries now return void as required by the runtime trampoline.

## Checks

Run `z3 buffers.smt2` here. Expected results are unsat for the pointer selection and copy bounds queries and sat for a partial stderr copy. A temporary CBMC 6.11.0 model with arbitrary 0 through 4096 byte lengths, signed 64-bit read counts and offsets into a 16384-byte stderr buffer passed eight properties. Empty input, full read and oversized read witnesses were all reachable. Both models assume a valid host table and allocation. They do not model the host implementation or establish C function type compatibility.

From the repository root, use a rebuilt compiler and Clang with function type instrumentation enabled. The following checks exercise the actual callback types and write destinations.

```sh
set -eu
d=$(mktemp -d)
for f in verification/host-hooks/check.k test/codegen/ffi_byte_callbacks.k test/codegen/ffi_raw_systems.k
do
    for opt in -O0 -O2
    do
        build/k "$opt" --jit "$f" >"$d/jit"
        build/k "$opt" --standalone --stdlib stdlib -o "$d/out.c" "$f"
        clang "$opt" -fsanitize=address,undefined -fno-sanitize-recover=all "$d/out.c" -lm -pthread -o "$d/out"
        "$d/out" >"$d/native"
        cmp "$d/jit" "$d/native"
    done
done
```

Linux ARM64 Clang 21 passed native ASan and UBSan for all three programs at both levels. On macOS ARM64, LLVM 21 with -fsanitize=function on both the compiler bootstrap and host reproduced the previous k_hh_reply_copy failure at startup. The rebuilt compiler passed startup, the mock DAP suite and the K host table check. The two codegen fixtures passed UBSan and JIT at both levels. The macOS ASan runtime stalled during its own initialization, so the combined sanitizer results above are from Linux.
