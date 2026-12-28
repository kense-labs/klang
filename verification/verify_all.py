#!/usr/bin/env python3
"""Fail-closed formal verification runner for K compiler (Z3 SMT2 + TLA+ TLC + planted mutants)."""

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERIF = ROOT / "verification"
TLA_JAR_CANDIDATES = [
    ROOT.parent / "kact" / "build" / "tla2tools.jar",
    ROOT.parent.parent / "kact" / "build" / "tla2tools.jar",
    ROOT.parent / "kpm" / ".bmc" / "tla2tools.jar",
    ROOT.parent.parent / "kpm" / ".bmc" / "tla2tools.jar",
]


def find_tla_jar():
    env_jar = os.environ.get("TLA2TOOLS_JAR")
    if env_jar and Path(env_jar).exists():
        return Path(env_jar)
    for p in TLA_JAR_CANDIDATES:
        if p.exists():
            return p
    return None


def find_z3() -> str:
    z = os.environ.get("Z3") or shutil.which("z3")
    if z:
        return z
    for p in ("/opt/homebrew/bin/z3", "/usr/local/bin/z3", "/usr/bin/z3"):
        if Path(p).exists():
            return p
    raise SystemExit("ERROR: z3 not found")


def run_z3() -> None:
    smt = VERIF / "bce_and_restrict.smt2"
    r = subprocess.run([find_z3(), str(smt)], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"Z3 FAILED (rc={r.returncode}):\n{r.stdout}\n{r.stderr}")
    lines = [ln.strip() for ln in r.stdout.splitlines() if ln.strip()]
    expected = [
        ("THEOREM_1_INDEX_SOUNDNESS", "unsat"),
        ("THEOREM_2_SLICE_SOUNDNESS", "unsat"),
        ("THEOREM_3_SIGNED_DIV_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_DIV_ONLY_NONZERO", "sat"),
        ("THEOREM_4_RESTRICT_DISJOINTNESS", "unsat"),
        ("THEOREM_5_SHIFT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SHIFT_NEG", "sat"),
        ("THEOREM_6_MOVE_FROM_EQ_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_MISSING_CONCRETE_ALIAS", "sat"),
        ("THEOREM_7_REQUIRES_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_REQUIRES_NO_RUNTIME_GUARD", "sat"),
        ("THEOREM_8_OCTAGON_MIDPOINT_SOUNDNESS", "unsat"),
        ("THEOREM_9_SUM_CONGRUENCE_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SUM_NO_OVERFLOW_GUARD", "sat"),
        ("THEOREM_10_DECREASES_TERMINATION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_DECREASES_NO_LOWER_BOUND", "sat"),
        ("THEOREM_11_SELF_CLOSING_NO_VACUOUS_OR_WEAK", "unsat"),
        ("MUTANT_CHECK_NO_WITNESS_GATE", "sat"),
        ("THEOREM_12_QUANT_SLICE_SOUNDNESS", "unsat"),
        ("THEOREM_13_LOOP_HOARE_INDUCTION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_LOOP_DROP_BASE_CASE", "sat"),
        ("THEOREM_14_MODULAR_CALL_CONTRACT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_CALL_DROP_REQUIRES", "sat"),
        ("THEOREM_15_MCCARTHY_STORE_LOOP_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_LOOP_SKIP_SLICE_HAVOC", "sat"),
        ("THEOREM_16_BITWISE_EUCLIDEAN_DIVMOD_SOUNDNESS", "unsat"),
        ("THEOREM_17_PAR_FOR_DISJOINT_WRITES_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_PAR_FOR_ZERO_STRIDE", "sat"),
        ("THEOREM_18_LOOP_EARLY_RETURN_SOUNDNESS", "unsat"),
        ("THEOREM_19_INDUCTIVE_RECURSION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_RECURSION_DROP_DECREASES", "sat"),
        ("THEOREM_20_MUTUAL_RECURSION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_MUTUAL_REC_DROP_DECREASES", "sat"),
        ("THEOREM_21_MUTABLE_CALL_HAVOC_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_CALL_SKIP_REF_HAVOC", "sat"),
        ("THEOREM_22_GENERIC_ALL_SPECS_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_GENERIC_PRIMARY_ONLY", "sat"),
        ("THEOREM_23_MUTABLE_ALIASING_DISTINCT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SKIP_ALIAS_DISTINCT_GATE", "sat"),
        ("THEOREM_24_PURE_FN_SAFETY_OBLIGATION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_PURE_FN_DROP_SAFETY_OK", "sat"),
        ("THEOREM_25_NULLABLE_REF_NULL_SAFETY_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_NULLABLE_DROP_DEREF_GUARD", "sat"),
        ("THEOREM_26_MULTIRET_AND_WRAP_CAST_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_WRAP_CAST_IDENTITY", "sat"),
        ("THEOREM_27_SUBSLICE_DISJOINT_AND_HOUDINI_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_OVERLAPPING_SUBSLICE", "sat"),
        ("THEOREM_28_FINITE_FLOAT_AND_CERT_BINDING_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_FLOAT_DROP_DIVZERO", "sat"),
        ("THEOREM_29_BUILTIN_REAL_FM_NO_INT_ROUNDING", "unsat"),
        ("MUTANT_CHECK_REAL_INT_ROUNDING_UNSOUND", "sat"),
        ("THEOREM_30_MCCORMICK_BILINEAR_ENVELOPE_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_MCCORMICK_FLIP_SIGN", "sat"),
        ("THEOREM_31_GROWABLE_LIMITED_CONTAINER_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_LIMITED_DROP_CAP_CHECK", "sat"),
        ("THEOREM_32_SOA_STRUCT_SLICE_INVARIANT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SOA_SKIP_WRITE_INVARIANT", "sat"),
        ("THEOREM_33_WHILE_HOUDINI_ZERO_TCB_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_WHILE_HOUDINI_DROP_TERM", "sat"),
        ("THEOREM_34_BITWISE_AND_VAR_SHIFT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_VAR_SHIFT_DROP_BOUND", "sat"),
        ("THEOREM_35_OFFLINE_CERT_CRYPTO_BINDING_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_CERT_SKIP_SOURCE_HASH", "sat"),
        ("THEOREM_36_EMIT_SMT2_AUDIT_EQUIVALENCE_SOUNDNESS", "unsat"),
        ("THEOREM_37_DEFER_LIFO_AND_VOID_EARLY_RET_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_DEFER_FIFO_ORDER", "sat"),
        ("THEOREM_38_SNAP_RESTORE_BEFORE_POP_AND_OPT_MUT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SNAP_POP_BEFORE_RESTORE", "sat"),
        ("THEOREM_39_NESTED_QUANT_BINARY_SEARCH_ABSENCE_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_BSEARCH_DROP_SORTED_PRE", "sat"),
        ("THEOREM_40_SWAP_FRAME_AND_SUBSLICE_SPEC_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SWAP_CLOBBER_NO_TMP", "sat"),
        ("THEOREM_41_INT_DIV_SCALED_RATIO_AND_BITNOT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SCALED_RATIO_DROP_P_LE_T", "sat"),
        ("THEOREM_42_KALMAN_GAIN_AND_SMOOTHSTEP_SOS_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_KALMAN_DROP_R_POS", "sat"),
        ("THEOREM_43_CROSS_CHECK_DISAGREEMENT_FAILS_CLOSED", "unsat"),
        ("MUTANT_CHECK_CROSS_CHECK_OR_INSTEAD_OF_AND", "sat"),
        ("THEOREM_44_SARIF_WITNESS_AND_FIXED_POINT_SOUNDNESS", "unsat"),
        ("THEOREM_45_SYMBOLIC_MOD_BOUNDS_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_SYMBOLIC_MOD_DROP_A_NONNEG", "sat"),
        ("THEOREM_46_PROOF_FN_MODULAR_LEMMA_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_PROOF_FN_DROP_REQUIRES", "sat"),
        ("THEOREM_47_PROVE_BY_ISOLATION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_PROVE_BY_LEAK_LOCAL", "sat"),
        ("THEOREM_48_OPAQUE_UF_AND_MATH_NAT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_NAT_CAST_DROP_NONNEG", "sat"),
        ("THEOREM_49_BITVECTOR_ISOLATION_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_BV_SIGNED_MASK_SIGNBIT", "sat"),
        ("THEOREM_50_SEQ_MAP_MCCARTHY_REFINEMENT_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_MAP_FRAME_DROP_NEQ", "sat"),
        ("THEOREM_51_FUZZ_EDGEMAP_MONOTONICITY_SOUNDNESS", "unsat"),
        ("MUTANT_CHECK_EDGEMAP_XOR_LOSES_COVERAGE", "sat"),
    ]
    idx = 0
    for name, want in expected:
        assert idx + 1 < len(lines), f"Missing Z3 output for {name}: {lines}"
        assert name in lines[idx], f"Expected header {name}, got {lines[idx]}"
        got = lines[idx + 1]
        assert got == want, f"Z3 {name}: expected {want}, got {got}"
        print(f"  [Z3 PASS] {name} -> {got}")
        idx += 2


def find_java() -> str:
    env_java = os.environ.get("JAVA")
    if env_java and Path(env_java).exists():
        return env_java
    for p in [
        Path("/opt/homebrew/opt/openjdk@21/bin/java"),
        Path("/opt/homebrew/opt/openjdk/bin/java"),
        Path("/usr/local/opt/openjdk@21/bin/java"),
    ]:
        if p.exists():
            return str(p)
    return "java"


def run_tlc(tla_jar: Path, cfg_path: Path, expect_pass: bool, label: str, tla=None) -> None:
    tla_file = tla if tla is not None else (VERIF / "ClaimsCacheProtocol.tla")
    with tempfile.TemporaryDirectory(prefix="klang_tlc_") as td:
        cmd = [
            find_java(),
            "-XX:+UseParallelGC",
            "-cp",
            str(tla_jar),
            "tlc2.TLC",
            "-deadlock",
            "-workers",
            "auto",
            "-metadir",
            td,
            "-config",
            str(cfg_path),
            str(tla_file),
        ]
        r = subprocess.run(cmd, cwd=tla_file.parent, capture_output=True, text=True)
        out = r.stdout + "\n" + r.stderr
        if expect_pass:
            if r.returncode != 0 or "Model checking completed. No error has been found." not in out:
                raise SystemExit(f"TLC {label} FAILED (rc={r.returncode}):\n{out}")
            m = re.search(r"(\d+) states generated, (\d+) distinct states found, (\d+) states left on queue", out)
            assert m, f"Could not parse TLC state counts:\n{out}"
            gen, dist, left = int(m.group(1)), int(m.group(2)), int(m.group(3))
            assert gen > 0 and dist > 0 and left == 0, f"TLC fail-closed check failed: {gen}, {dist}, {left}"
            print(f"  [TLC PASS] {label}: {gen} states generated, {dist} distinct, queue=0")
        else:
            if r.returncode == 0 or "Invariant" not in out:
                raise SystemExit(f"TLC {label} MUTANT ESCAPED (expected invariant violation):\n{out}")
            m = re.search(r"Invariant (\w+) is violated", out)
            viol = m.group(1) if m else "unknown"
            print(f"  [TLC MUTANT CAUGHT] {label}: violated {viol} as expected")


def main() -> None:
    print("== 1. Z3 SMT Formal Soundness Proofs (BCE + abortfree + restrict) ==")
    run_z3()

    print("== 2. TLA+ TLC Model Checking (Claims + FFI + Cache Soundness) ==")
    tla_jar = find_tla_jar()
    require_tlc = (os.environ.get("REQUIRE_TLC") == "1") or ("--require-tlc" in sys.argv[1:])
    if tla_jar is None:
        if require_tlc:
            raise SystemExit("ERROR: tla2tools.jar not found")
        print("  [TLC SKIP] tla2tools.jar not installed (Z3 proofs passed)")
        return
    run_tlc(tla_jar, VERIF / "ClaimsCacheProtocol.cfg", expect_pass=True, label="sound_model")

    # Planted mutant: drop strictness from cache key -> must violate NoStaleCacheHit!
    mut_cfg = VERIF / "_mutant_tmp.cfg"
    mut_cfg.write_text(
        "SPECIFICATION Spec\n"
        "CONSTANTS\n"
        "    MaxVer = 1\n"
        '    CacheKeyMode = "mutant_drop_flags"\n'
        "INVARIANTS\n"
        "    NoStaleCacheHit\n"
        "    NoSilentFFIBypass\n"
        "    AbortFreeImpliesNoKept\n"
        "    ReportingNeverHitsCache\n"
        "    CertBindsAllSpecs\n"
        "    VerifyCertDetectsTampering\n"
        "    CrossCheckDisagreementFailsClosed\n",
        encoding="utf-8",
    )
    try:
        run_tlc(tla_jar, mut_cfg, expect_pass=False, label="mutant_drop_strictness_from_cache_key")
    finally:
        mut_cfg.unlink(missing_ok=True)

    # Planted mutant 2: issue proof certificate without checking specs -> must violate CertBindsAllSpecs!
    mut_cfg2 = VERIF / "_mutant_cert_tmp.cfg"
    mut_cfg2.write_text(
        "SPECIFICATION Spec\n"
        "CONSTANTS\n"
        "    MaxVer = 1\n"
        '    CacheKeyMode = "mutant_cert_skip_check"\n'
        "INVARIANTS\n"
        "    NoStaleCacheHit\n"
        "    NoSilentFFIBypass\n"
        "    AbortFreeImpliesNoKept\n"
        "    ReportingNeverHitsCache\n"
        "    CertBindsAllSpecs\n"
        "    VerifyCertDetectsTampering\n"
        "    CrossCheckDisagreementFailsClosed\n",
        encoding="utf-8",
    )
    try:
        run_tlc(tla_jar, mut_cfg2, expect_pass=False, label="mutant_issue_cert_without_spec_check")
    finally:
        mut_cfg2.unlink(missing_ok=True)

    # Planted mutant 3: offline --verify-cert skips hash check -> must violate VerifyCertDetectsTampering!
    mut_cfg3 = VERIF / "_mutant_check_cert_tmp.cfg"
    mut_cfg3.write_text(
        "SPECIFICATION Spec\n"
        "CONSTANTS\n"
        "    MaxVer = 1\n"
        '    CacheKeyMode = "mutant_verify_cert_skip_hash"\n'
        "INVARIANTS\n"
        "    NoStaleCacheHit\n"
        "    NoSilentFFIBypass\n"
        "    AbortFreeImpliesNoKept\n"
        "    ReportingNeverHitsCache\n"
        "    CertBindsAllSpecs\n"
        "    VerifyCertDetectsTampering\n"
        "    CrossCheckDisagreementFailsClosed\n",
        encoding="utf-8",
    )
    try:
        run_tlc(tla_jar, mut_cfg3, expect_pass=False, label="mutant_verify_cert_skip_hash")
    finally:
        mut_cfg3.unlink(missing_ok=True)

    # Planted mutant 4: --cross-check accepts disagreement (OR instead of AND) -> violates CrossCheckDisagreementFailsClosed!
    mut_cfg4 = VERIF / "_mutant_cross_check_tmp.cfg"
    mut_cfg4.write_text(
        "SPECIFICATION Spec\n"
        "CONSTANTS\n"
        "    MaxVer = 1\n"
        '    CacheKeyMode = "mutant_cross_check_accept_disagree"\n'
        "INVARIANTS\n"
        "    NoStaleCacheHit\n"
        "    NoSilentFFIBypass\n"
        "    AbortFreeImpliesNoKept\n"
        "    ReportingNeverHitsCache\n"
        "    CertBindsAllSpecs\n"
        "    VerifyCertDetectsTampering\n"
        "    CrossCheckDisagreementFailsClosed\n",
        encoding="utf-8",
    )
    try:
        run_tlc(tla_jar, mut_cfg4, expect_pass=False, label="mutant_cross_check_accept_disagree")
    finally:
        mut_cfg4.unlink(missing_ok=True)

    print("== 3. TLA+ TLC Model Checking (GA-5a SupplyChainInstall) ==")
    sc_tla = ROOT / "specs" / "tla" / "SupplyChainInstall.tla"
    sc_cfg = ROOT / "specs" / "tla" / "SupplyChainInstall.cfg"
    run_tlc(tla_jar, sc_cfg, expect_pass=True, label="supply_chain_sound", tla=sc_tla)
    for m_mode, m_label in [
        ("mutant_skip_sha", "supply_chain_mutant_skip_sha"),
        ("mutant_skip_sig", "supply_chain_mutant_skip_sig"),
        ("mutant_skip_downgrade", "supply_chain_mutant_skip_downgrade"),
    ]:
        sc_mut = sc_tla.parent / f"_{m_label}.cfg"
        sc_mut.write_text(
            "SPECIFICATION Spec\n"
            "CONSTANTS\n"
            "    MaxVer = 3\n"
            f'    Mode = "{m_mode}"\n'
            "INVARIANTS\n"
            "    TypeOK\n"
            "    SafetyNoTamperedInstall\n"
            "    SafetyFailClosedOnSignature\n"
            "    SafetyNoUnauthorizedDowngrade\n",
            encoding="utf-8",
        )
        try:
            run_tlc(tla_jar, sc_mut, expect_pass=False, label=m_label, tla=sc_tla)
        finally:
            sc_mut.unlink(missing_ok=True)

    print("== 3b. TLA+ TLC Model Checking (Track 1 Deterministic Provide Virtual Timer Wheel) ==")
    pd_tla = VERIF / "provide_det_async.tla"
    pd_cfg = VERIF / "provide_det_async.cfg"
    run_tlc(tla_jar, pd_cfg, expect_pass=True, label="provide_det_async_sound", tla=pd_tla)
    for m_mode, m_label in [
        ("mutant_advance_max", "provide_det_async_mutant_advance_max"),
        ("mutant_skip_cancel", "provide_det_async_mutant_skip_cancel"),
        ("mutant_leak_clock", "provide_det_async_mutant_leak_clock"),
        ("mutant_worker_escape", "provide_det_async_mutant_worker_escape"),
        ("mutant_forget_refcount", "provide_det_async_mutant_forget_refcount"),
        ("mutant_drop_net_console", "provide_det_async_mutant_drop_net_console"),
    ]:
        pd_mut = VERIF / f"_{m_label}.cfg"
        pd_mut.write_text(
            "SPECIFICATION Spec\n"
            "CONSTANTS\n"
            f'    Mode = "{m_mode}"\n'
            "INVARIANTS\n"
            "    TypeOK\n"
            "    MonotonicVirtualClock\n"
            "    EarliestDeadlineWins\n"
            "    WinnerCancelsLoser\n"
            "    ScopeExitRestoresClock\n"
            "    WorkerNeverEscapesHost\n"
            "    ProviderRefcountSafe\n",
            encoding="utf-8",
        )
        try:
            run_tlc(tla_jar, pd_mut, expect_pass=False, label=m_label, tla=pd_tla)
        finally:
            pd_mut.unlink(missing_ok=True)

    print("== 4. Z3 SMT Soundness Proofs (Blood-Inspired M1-M4: Store/Fails/Caps/Refinement) ==")
    blood_z3 = ROOT / "test" / "formal" / "blood_optimization_soundness.py"
    rb = subprocess.run([sys.executable, str(blood_z3)], capture_output=True, text=True)
    if rb.returncode != 0:
        raise SystemExit(f"Blood M1-M4 Z3 FAILED (rc={rb.returncode}):\n{rb.stdout}\n{rb.stderr}")
    for ln in rb.stdout.splitlines():
        if ln.strip():
            print(f"  {ln}")

    print("ALL FORMAL VERIFICATION CHECKS PASSED (fail-closed + mutants caught)")


if __name__ == "__main__":
    main()
