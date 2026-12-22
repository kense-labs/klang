#!/usr/bin/env python3
"""CI coverage-guided fuzz corpus regression gate (M2.4 / GA-3).

1. Compiles and runs `test/stdlib/stdlib_fuzz_guided.k` (pure-K AFL-style edge-bitmap
   coverage-guided fuzzer targeting CBOR, ASN.1 DER, LEB128, RLE, LZ4, Base58,
   Bech32, and POSIX USTAR tar decoders, plus `diag.pprof` contention dump).
2. Deterministically mutates a seed corpus of K source files (contracts, `proof fn`,
   `prove(...) by(...)`, `Seq`/`Map`, generics, structs, enums, async) and feeds
   64 mutated programs into `k parse`, asserting zero crashes (signal/segfault/abort)
   and zero timeouts.
"""

from __future__ import annotations

import os
import random
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

K_SEEDS = [
    "fn main() { let x: i64 = 1 + 2; print(x); }\n",
    "spec fn f(x: int) -> nat { return if x >= 0 { x as nat } else { 0 }; }\nfn main() {}\n",
    "proof fn lem(s: Seq<int>, v: int) ensures seq_len(seq_push(s, v)) == seq_len(s) + 1 {}\nfn main() {}\n",
    "fn bv(x: u8) -> u8 ensures result <= 127 { ghost { prove((x & 127) <= 127) by(bit_vector); } return x & 127; }\nfn main() {}\n",
    "opaque spec fn h(n: nat) -> nat { return n + 1; }\nfn main() { ghost { prove(h(2) == 3) by { reveal(h); } } }\n",
    "struct Pair { a: i64 = 0, b: i64 = 0 } invariant self.a <= self.b\nfn main() { let p = Pair { a: 1, b: 2 }; print(p.a); }\n",
    "enum Msg { Ping, Data { v: i64 } }\nfn main() { let m = Msg.Ping {}; match m { Ping => {}, Data d => { print(d.v); } } }\n",
    "async fn work(n: i64) -> i64 { return n * 2; }\nasync fn main() { let x = await work(21); print(x); }\n",
]

TOKENS = [
    b" ", b"\n", b";", b"{", b"}", b"(", b")", b"[", b"]", b"<", b">",
    b"fn ", b"spec ", b"proof ", b"opaque ", b"broadcast ", b"ghost ",
    b"prove(", b") by(compute);", b") by(bit_vector);", b"Seq<int>", b"Map<int, int>",
    b"requires ", b"ensures ", b"invariant ", b"decreases ", b"as! ", b"::",
    b"\x00", b"\xff", b"\"unterminated", b"/*", b"//",
]


def mutate_k_source(rng: random.Random, seed: bytes) -> bytes:
    buf = bytearray(seed)
    steps = rng.randint(1, 5)
    for _ in range(steps):
        op = rng.randint(0, 4)
        if op == 0 and buf:
            idx = rng.randrange(len(buf))
            buf[idx] ^= 1 << rng.randrange(8)
        elif op == 1:
            idx = rng.randrange(len(buf) + 1)
            tok = rng.choice(TOKENS)
            buf[idx:idx] = tok
        elif op == 2 and len(buf) > 2:
            a = rng.randrange(len(buf))
            b = min(len(buf), a + rng.randint(1, 16))
            del buf[a:b]
        elif op == 3 and len(buf) > 1:
            buf = buf[: rng.randrange(1, len(buf))]
        else:
            other = rng.choice(K_SEEDS).encode("utf-8")
            cut_a = rng.randrange(len(buf) + 1)
            cut_b = rng.randrange(len(other) + 1)
            buf = bytearray(buf[:cut_a] + other[cut_b:])
        if len(buf) > 2048:
            del buf[2048:]
    return bytes(buf)


def main() -> int:
    k_bin = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("K_BIN", str(ROOT / "build" / "k"))
    if not Path(k_bin).exists():
        print(f"ERROR: k binary not found at {k_bin}", file=sys.stderr)
        return 2

    # 1. Run pure-K coverage-guided stdlib decoder fuzzer
    guided = ROOT / "test" / "stdlib" / "stdlib_fuzz_guided.k"
    r1 = subprocess.run([k_bin, "run", str(guided)], cwd=str(ROOT), capture_output=True, text=True, timeout=60)
    if r1.returncode != 0 or "stdlib_fuzz_guided ok" not in r1.stdout:
        print("FAIL: stdlib_fuzz_guided.k failed:", r1.returncode, r1.stdout, r1.stderr, file=sys.stderr)
        return 1

    # 2. Fuzz K's own lexer & parser with 64 deterministic mutated K inputs
    rng = random.Random(20260903)
    accepted = 0
    rejected = 0
    with tempfile.TemporaryDirectory(prefix="k_fuzz_parse_") as td:
        p = Path(td) / "fuzz.k"
        for i in range(64):
            seed = K_SEEDS[i % len(K_SEEDS)].encode("utf-8")
            mutated = mutate_k_source(rng, seed)
            p.write_bytes(mutated)
            r = subprocess.run([k_bin, "parse", str(p)], cwd=str(ROOT), capture_output=True, timeout=15)
            # Negative exit code (POSIX signal) or >=128 indicates a crash/abort!
            if r.returncode < 0 or r.returncode >= 128:
                print(f"CRASH on fuzz input #{i}: rc={r.returncode}, bytes={mutated!r}", file=sys.stderr)
                return 1
            if r.returncode == 0:
                accepted += 1
            else:
                rejected += 1

    print(f"fuzz_corpus_gate: OK (stdlib_fuzz_guided + 64 parser fuzz inputs: {accepted} parsed, {rejected} cleanly rejected, 0 crashes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
