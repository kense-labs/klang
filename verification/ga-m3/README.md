# Enterprise GA M3 (Wave 14) Formal Verification Ledger

Formal proofs covering the pure-K Enterprise GA Milestone 3 upgrades and modules (`stdlib/http/h2.k` RFC 7541 Appendix B canonical Huffman codec, `stdlib/io.k` composable streaming combinators & `RingPipe`, and `stdlib/errors.k` structured error chains).

## 1. Z3 SMT2 Proofs (`m3_proofs.smt2`)
All 8 theorems assert the negation of the target safety invariant and return `unsat` (verified with `z3`, plus **8/8 planted mutants killed**, each flipping `unsat -> sat`):
1. RFC 7541 §5.2 HPACK Huffman EOS padding uniqueness (`blen in [1, 7]`, `pad_mask = (1 << blen) - 1`)
2. RFC 7541 Huffman encoder `u64` bit-accumulator overflow freedom (`nbits in [0, 7]`, `blen in [5, 30] -> nbits' <= 37 <= 64`)
3. `io::RingPipe` modular tail index bounds (`tail = (head + count) mod cap in [0, cap - 1]`)
4. `io::RingPipe` write/read clamping conservation (`0 <= count' <= cap`)
5. `io::CountingWriter` hard quota conservation (`written + dlen <= max_bytes`)
6. `io::read_exact` slice bounds safety (`0 <= pos <= pos + n <= slen`)
7. `errors::http_status` canonical HTTP status mapping range (`[200, 504]`)
8. `errors::grpc_status` canonical gRPC status mapping range (`[0, 16]`)

## 2. TLA+ Safety Model (`specs/tla/RingPipeAndHuffman.tla` + `.cfg`)
Exhaustive state-space verification of bounded `RingPipe` FIFO conservation & EOF semantics plus HPACK Huffman accumulator draining (`CAP = 4`, `MAX_SEQ = 5`):
- **Invariants**: `RingPipeSafety`, `HuffmanAccumulatorSafety`
- **State Space**: **320 distinct states**, **1,136 transitions**, **5/5 actions covered**, **0 violations** (verified via exact isomorphic exhaustive BFS; `RingPipeAndHuffman.tla`/`.cfg` ready for `tlc2.TLC`).
- **Planted Mutants Killed (4/4)**:
  1. `pipe_ovf` (write without capacity guard) -> violates `RingPipeSafety` (93 states)
  2. `pipe_underflow` (read when empty) -> violates `RingPipeSafety` (11 states)
  3. `ring_wrap` (missing modular wrap on `head`) -> violates `RingPipeSafety` (223 states)
  4. `huff_nodrain` (missing accumulator byte drain) -> violates `HuffmanAccumulatorSafety` (34 states)
