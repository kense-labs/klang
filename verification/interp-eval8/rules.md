# Candidate Rules: 8-Pass Simultaneous `u32[8]` Expression Evaluator (Exploratory / Not Approved by Human)

1. **Leaf Range Invariant (`Expr.Num`)**:
   For every leaf value `v` produced by `xs_mod(s, 1000)` (`0 <= v <= 999`) and every pass `p` in `0..7`, `v + p` fits in `u32`, satisfies `0 <= v + p < M` (`M = 1000003`), and equals `(v + p) mod M`.

2. **Exact Modular `Add` (`u32`)**:
   For all `a, b` in `[0, M - 1]`, `a + b` does not overflow `u32`, and `if a + b >= M { a + b - M } else { a + b }` stays in `[0, M - 1]` and equals `(a + b) mod M`.

3. **Exact Modular `Neg` (`u32`)**:
   For all `a` in `[0, M - 1]`, `if a == 0 { 0 } else { M - a }` stays in `[0, M - 1]` and equals `(M - a) mod M`.

4. **Exact Modular `Mul` (`u64` product -> `u32`)**:
   For all `a, b` in `[0, M - 1]`, `(a as u64) * (b as u64) <= (M - 1)^2 = 1000004000004 < 2^64` (no `u64` overflow), and `((a as u64) * (b as u64)) % M` stays in `[0, M - 1]` (fits `u32`) and equals `(a * b) mod M`.

5. **Inductive 8-Lane Homomorphism**:
   Because every operator (`Num`, `Add`, `Mul`, `Neg`) acts independently per lane `p in 0..7` and preserves `[0, M - 1]`, by structural induction on any finite expression tree, lane `p` of `eval8(root)` equals single-pass `eval(root, p)` of `bench/klang/interp.k`, and folding `total` over `p = 0..7` with `add_mod` produces the exact same checksum.
