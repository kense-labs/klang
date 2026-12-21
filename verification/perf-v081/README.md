# Klang v0.8.1 Bottom-Up Module Audit Formal Verification

Machine-checked formal proofs (TLA+/TLC temporal model checking, CBMC bounded model checking with 100% `--cover cover` reachability and 10/10 planted mutants, and Z3 SMT2 bit-vector proofs) for the M1–M5 first-principles remediation pass.

## 1. TLA+ / TLC Temporal Verification (`specs/tla/ForeignTaskQuiesce.tla`)
- Models detached-worker foreign tasks (`k_os_file_read_task`, `k_os_file_write_task`, POSIX `k_net_connect_task`) with `in_cb`/`cb_cv` waker quiescence and refcounted destruction.
- Invariants: `TypeOK`, `NoWakerUAF`, `NoStructUAF`, `RefcountExact`, `NoLeak`.
- Verified: 0 deadlocks, empty queue, all invariants hold, and planted mutant omitting `~inCb` breaks `NoWakerUAF`.

## 2. CBMC Bounded Model Checking & 100% Cover (`verify_v081.c`)
- 10 properties covering M1–M5:
  1. Detached-worker `in_cb` waker quiescence (`MUTANT_NO_IN_CB_WAIT`)
  2. Windows `k_net_close` `kick_sock` refcount (`MUTANT_KICK_SOCK_NOREF`)
  3. `k_os_chan` 24-bit slot cap & generation injectivity (`MUTANT_CHAN_SLOT_WRAP`)
  4. Saturating `k_os_deadline_ns` (`MUTANT_DEADLINE_OVERFLOW`)
  5. `tensor` `checked_mul_i64` & `INT64_MIN` unsigned abs (`MUTANT_TENSOR_WRAP`)
  6. DLPack fail-closed adopt & read-only v0 rejection (`MUTANT_DLPACK_FAILOPEN`)
  7. `project_tasks` POSIX allowlist shell quoting (`MUTANT_SHELL_NEWLINE`)
  8. Linux `aarch64` vs `x86_64` `O_DIRECTORY`/`O_NOFOLLOW` (`MUTANT_ARM64_OFLAGS`)
  9. `onnx_inference` locked flag RMW & single-destroy (`MUTANT_ONNX_UNLOCKED_FLAG`)
  10. `shaderc_include` traversal rejection (`MUTANT_SHADERC_TRAVERSAL`)

## 3. Z3 SMT2 Proofs (`v081_proofs.smt2`)
- 6 bit-vector/logic theorems, all returning `unsat`.
