// Wave 34: Formal Verification Deepening — `fails { ... }` Native SMT Contracts
//          & Pure-K Bounded Finite-State Model Checker (`stdlib/verify/model.k`)
import std;
import verify.model;

enum MathErr {
    DivZero,
    InsufficientFunds,
}

fn safe_div_fails(a: i64, b: i64) -> i64 fails { MathErr }
requires non_neg: a >= 0 && b >= 0
ensures non_neg_ok: result >= 0
{
    if b == 0 { fail MathErr.DivZero; }
    return a / b;
}

fn bounded_withdraw_fails(balance: i64, amount: i64) -> i64 fails { MathErr }
requires valid_inputs: balance >= 0 && amount >= 0 && balance <= 1000000
ensures balance_stays_non_neg: result >= 0 && result <= balance
{
    if amount > balance { fail MathErr.InsufficientFunds; }
    return balance - amount;
}

// ---- Model 1: Bounded Queue (capacity = 3) ----
// State encoding: count in bits 0..7
fn queue_step_sound(st: u64, act: i32) -> verify::StepOut {
    if act == 0 && st < 3 { return verify::StepOut { next: st + 1, enabled: true }; }
    if act == 1 && st > 0 { return verify::StepOut { next: st - 1, enabled: true }; }
    return verify::StepOut { .. };
}

fn queue_step_buggy(st: u64, act: i32) -> verify::StepOut {
    if act == 0 && st <= 3 { return verify::StepOut { next: st + 1, enabled: true }; }
    if act == 1 && st > 0 { return verify::StepOut { next: st - 1, enabled: true }; }
    return verify::StepOut { .. };
}

fn queue_inv(st: u64) -> bool { return st <= 3; }
fn queue_never_term(st: u64) -> bool { return st == 999; }

// ---- Model 2: Two-Phase Payment State Machine ----
// Bits: 0..1 = phase (0=Init, 1=Authorized, 2=Captured, 3=Failed), 8..15 = charges count
fn pay_step_sound(st: u64, act: i32) -> verify::StepOut {
    let phase = st & 0xff;
    let charges = (st >> 8) & 0xff;
    if act == 0 && phase == 0 { return verify::StepOut { next: (charges << 8) | 1, enabled: true }; }
    if act == 1 && phase == 1 { return verify::StepOut { next: ((charges + 1) << 8) | 2, enabled: true }; }
    if act == 2 && phase == 0 { return verify::StepOut { next: (charges << 8) | 3, enabled: true }; }
    return verify::StepOut { .. };
}

fn pay_step_double_charge(st: u64, act: i32) -> verify::StepOut {
    let phase = st & 0xff;
    let charges = (st >> 8) & 0xff;
    if act == 0 && phase == 0 { return verify::StepOut { next: (charges << 8) | 1, enabled: true }; }
    if act == 1 && (phase == 1 || phase == 2) { return verify::StepOut { next: ((charges + 1) << 8) | 2, enabled: true }; }
    return verify::StepOut { .. };
}

fn pay_step_deadlock(st: u64, act: i32) -> verify::StepOut {
    let phase = st & 0xff;
    if act == 0 && phase == 0 { return verify::StepOut { next: 1, enabled: true }; }
    return verify::StepOut { .. };
}

fn pay_inv(st: u64) -> bool {
    let charges = (st >> 8) & 0xff;
    return charges <= 1;
}

fn pay_terminal(st: u64) -> bool {
    let phase = st & 0xff;
    return phase == 2 || phase == 3;
}

fn main() {
    // 1. Verified `fails { ... }` functions
    assert((safe_div_fails(20, 4) ?? -1) == 5);
    assert((safe_div_fails(20, 0) ?? -1) == -1);
    assert((bounded_withdraw_fails(100, 40) ?? -1) == 60);
    assert((bounded_withdraw_fails(100, 150) ?? -1) == -1);

    // 2. Model helper contract checks + hash table collision/duplicate/full-table coverage
    assert(verify::model_config_valid(64, 16));
    assert(!verify::model_config_valid(0, 16));
    assert(verify::model_next_depth(0, 5) == 1);
    var hkeys: u64[2] = [0, 0];
    var hused: u8[2]  = [0, 0];
    assert(verify::model_insert_seen(hkeys[..], hused[..], 1, 10));
    assert(!verify::model_insert_seen(hkeys[..], hused[..], 1, 10));
    assert(verify::model_insert_seen(hkeys[..], hused[..], 1, 20));
    assert(!verify::model_insert_seen(hkeys[..], hused[..], 1, 30));
    assert(verify::model_find_seen(hkeys[..], hused[..], 1, 10));
    assert(verify::model_find_seen(hkeys[..], hused[..], 1, 20));
    assert(!verify::model_find_seen(hkeys[..], hused[..], 1, 30));

    // 3. Sound bounded queue: all 4 reachable states (0,1,2,3) pass!
    var res = verify::ModelResult { .. };
    let cfg = verify::ModelConfig { max_states: 64, max_depth: 16, check_deadlock: true };
    let q_inv = fn(s: u64) -> bool { return queue_inv(s); };
    let q_term = fn(s: u64) -> bool { return queue_never_term(s); };
    let p_inv = fn(s: u64) -> bool { return pay_inv(s); };
    let p_term = fn(s: u64) -> bool { return pay_terminal(s); };

    let ok_q = verify::check_model(0, 2, cfg, q_inv, q_term, res) { s, a => queue_step_sound(s, a) };
    assert(ok_q && res.status == verify::MODEL_OK && res.explored == 4);

    // 4. Buggy bounded queue: catches exact shortest 4-step counterexample trace (0->1->2->3->4)!
    let ok_qb = verify::check_model(0, 2, cfg, q_inv, q_term, res) { s, a => queue_step_buggy(s, a) };
    assert(!ok_qb && res.status == verify::MODEL_INVARIANT && res.violating_state == 4);
    assert(res.trace_actions.len == 4 && res.trace_states.len == 5);
    assert(res.trace_states[0] == 0 && res.trace_states[4] == 4);

    // 5. Sound 2-phase payment state machine passes (no double charge, no deadlock)
    let ok_p = verify::check_model(0, 3, cfg, p_inv, p_term, res) { s, a => pay_step_sound(s, a) };
    assert(ok_p && res.status == verify::MODEL_OK && res.explored == 4);

    // 6. Double-charge race bug caught in shortest 3-step trace (Auth -> Capture -> Capture)
    let ok_pb = verify::check_model(0, 2, cfg, p_inv, p_term, res) { s, a => pay_step_double_charge(s, a) };
    assert(!ok_pb && res.status == verify::MODEL_INVARIANT && res.trace_actions.len == 3);

    // 7. Deadlock caught at state 1 (Authorized)
    let ok_dl = verify::check_model(0, 1, cfg, p_inv, p_term, res) { s, a => pay_step_deadlock(s, a) };
    assert(!ok_dl && res.status == verify::MODEL_DEADLOCK && res.violating_state == 1);

    // 8. Budget exhaustion & bad config fail closed
    let tiny = verify::ModelConfig { max_states: 2, max_depth: 16, check_deadlock: true };
    let ok_bg = verify::check_model(0, 2, tiny, q_inv, q_term, res) { s, a => queue_step_sound(s, a) };
    assert(!ok_bg && res.status == verify::MODEL_BUDGET_HIT);

    let bad = verify::ModelConfig { max_states: 0, max_depth: 5, check_deadlock: true };
    let ok_bc = verify::check_model(0, 2, bad, q_inv, q_term, res) { s, a => queue_step_sound(s, a) };
    assert(!ok_bc && res.status == verify::MODEL_BAD_CONFIG);

    print("stdlib_wave34_verify_model_test ok");
}
