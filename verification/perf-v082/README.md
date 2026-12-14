# Klang v0.8.2 Pass-2 Formal Verification Artifacts

This directory contains the Pass-2 bounded model checking (CBMC) and SMT (Z3)
verification suite accompanying the Pass-2 deep first-principles audit across
Modules M1–M5, paired with two new TLA+ specifications in `specs/tla/`:

- `verify_v082.c`: 10 CBMC properties (`P1..P10`), 100% `--cover cover`
  reachability, and 10 planted mutants (`-DMUTANT_1` .. `-DMUTANT_10`, 10/10
  killed).
- `v082_proofs.smt2`: 6 exact 64-bit / bitvector Z3 theorems (all `unsat`).
- `specs/tla/IoReactorFdReuse.{tla,cfg}`: POSIX kqueue/epoll FD close & kernel
  FD reuse ABA freedom + 2 planted mutants (`MutSkipOnFdClose`, `MutFreeInCb`).
- `specs/tla/CordisTcpStream.{tla,cfg}`: Cordis TCP stream ring-buffer wakeup &
  dual-owner destruction safety + 2 planted mutants (`MutWakeBeforeDec`,
  `MutRacyDestroy`).
