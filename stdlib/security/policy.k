// The K standard library: `security.policy` — pure-K Zero-Trust ABAC request
// policy engine (tenant isolation, action matching, risk-score ceiling, time
// windows, and formally verified deny-overrides-allow evaluation semantics).

namespace policy;

import std;

const EFFECT_NONE:  i64 = 0;
const EFFECT_ALLOW: i64 = 1;
const EFFECT_DENY:  i64 = 2;

struct RequestCtx {
    tenant_id:  i64  = 0,
    action_id:  i64  = 0,
    risk_score: i64  = 0, // 0..100
    hour_utc:   i64  = 0, // 0..23
    mfa_ok:     bool = false,
}

struct Rule {
    effect:      i64  = EFFECT_ALLOW,
    tenant_id:   i64  = -1, // -1 = wildcard
    action_id:   i64  = -1, // -1 = wildcard
    max_risk:    i64  = 100,
    min_hour:    i64  = 0,
    max_hour:    i64  = 23,
    require_mfa: bool = false,
}

root struct Engine {
    rules: Rule[>..] = [],
}

fn policy_valid_effect(e: i64) -> bool
    ensures valid: result == (EFFECT_NONE <= e && e <= EFFECT_DENY)
{
    return EFFECT_NONE <= e && e <= EFFECT_DENY;
}

fn policy_valid_risk(r: i64) -> bool
    ensures valid: result == (0 <= r && r <= 100)
{
    return 0 <= r && r <= 100;
}

// Deny-overrides-allow semilattice: DENY beats ALLOW beats NONE.
fn policy_combine_effects(a: i64, b: i64) -> i64
    requires EFFECT_NONE <= a && a <= EFFECT_DENY
    requires EFFECT_NONE <= b && b <= EFFECT_DENY
    ensures deny_wins: (a == EFFECT_DENY || b == EFFECT_DENY) == (result == EFFECT_DENY)
    ensures monotone: result >= a && result >= b
{
    if a >= b { return a; }
    return b;
}

fn add_rule(eng: Engine&, r: Rule) -> bool {
    if (r.effect != EFFECT_ALLOW && r.effect != EFFECT_DENY) || !policy_valid_risk(r.max_risk) {
        return false;
    }
    if r.min_hour < 0 || r.max_hour > 23 || r.min_hour > r.max_hour { return false; }
    eng.rules.push(r);
    return true;
}

fn rule_count(eng: const Engine&) -> i64 {
    return eng.rules.len;
}

fn rule_matches(r: Rule, req: RequestCtx) -> bool {
    if r.tenant_id >= 0 && r.tenant_id != req.tenant_id { return false; }
    if r.action_id >= 0 && r.action_id != req.action_id { return false; }
    if req.hour_utc < r.min_hour || req.hour_utc > r.max_hour { return false; }
    if r.effect == EFFECT_ALLOW {
        if req.risk_score > r.max_risk { return false; }
        if r.require_mfa && !req.mfa_ok { return false; }
    } else {
        // Explicit DENY rule triggers when risk >= max_risk (e.g. high-risk blocklist)
        if req.risk_score < r.max_risk { return false; }
    }
    return true;
}

// Default-deny evaluation: returns EFFECT_ALLOW only if >=1 ALLOW matched and 0 DENY matched.
fn evaluate(eng: const Engine&, req: RequestCtx) -> i64 {
    if !policy_valid_risk(req.risk_score) || req.hour_utc < 0 || req.hour_utc > 23 {
        return EFFECT_DENY;
    }
    var acc = EFFECT_NONE;
    for i in eng.rules.len {
        let r = eng.rules[i];
        if rule_matches(r, req) {
            acc = policy_combine_effects(acc, r.effect);
        }
    }
    return acc;
}

fn is_allowed(eng: const Engine&, req: RequestCtx) -> bool {
    return evaluate(eng, req) == EFFECT_ALLOW;
}
