// The K standard library: `diag.slo` — pure-K SRE Service Level Objective
// (SLO) error-budget & multi-burn-rate alert evaluator (Google SRE Workbook)
// with formally verified basis-point, budget, and burn-rate invariants.

namespace slo;

import std;

const ALERT_NONE: i64 = 0;
const ALERT_WARN: i64 = 1;
const ALERT_PAGE: i64 = 2;

struct Tracker {
    target_bps: i64 = 9990, // 99.90% in basis points (10000 = 100.00%)
    good:       i64 = 0,
    bad:        i64 = 0,
}

// Target SLO in basis points: 1..9999 (0.01% .. 99.99%, leaving >= 1 bps error budget).
fn slo_valid_target_bps(bps: i64) -> bool
    ensures valid: result == (1 <= bps && bps <= 9999)
{
    return 1 <= bps && bps <= 9999;
}

// Allowed error-budget fraction in basis points (10000 - target_bps).
fn slo_error_budget_bps(target_bps: i64) -> i64
    requires 1 <= target_bps && target_bps <= 9999
    ensures exact: result == 10000 - target_bps && 1 <= result && result <= 9999
{
    return 10000 - target_bps;
}

// Empirical error rate in basis points (0..10000), using V23 scaled-ratio division.
fn slo_error_rate_bps(bad: i64, total: i64) -> i64
    requires 0 <= bad && bad <= total && 1 <= total && total <= 1000000000
    ensures bounded: 0 <= result && result <= 10000
{
    return (bad * 10000) / total;
}

// Alert severity classifier from burn-rate * 100 (e.g. 1440 = 14.4x page, 200 = 2.0x warn).
fn slo_alert_level(burn_x100: i64, warn_x100: i64, page_x100: i64) -> i64
    requires 0 <= burn_x100 && 1 <= warn_x100 && warn_x100 <= page_x100
    ensures valid: ALERT_NONE <= result && result <= ALERT_PAGE
{
    if burn_x100 >= page_x100 { return ALERT_PAGE; }
    if burn_x100 >= warn_x100 { return ALERT_WARN; }
    return ALERT_NONE;
}

fn init(target_bps: i64) -> Tracker {
    let t = if slo_valid_target_bps(target_bps) { target_bps } else { 9990 };
    return Tracker { target_bps: t, good: 0, bad: 0 };
}

fn record_good(t: Tracker&, n: i64 = 1) {
    if n > 0 && t.good <= 1000000000 - n { t.good += n; }
}

fn record_bad(t: Tracker&, n: i64 = 1) {
    if n > 0 && t.bad <= 1000000000 - n { t.bad += n; }
}

fn total_events(t: const Tracker&) -> i64 {
    return t.good + t.bad;
}

// Burn rate * 100 = (error_rate_bps * 100) / error_budget_bps (100 = 1.00x normal burn).
fn burn_rate_x100(t: const Tracker&) -> i64 {
    let tot = total_events(t);
    if tot <= 0 || tot > 1000000000 || t.bad > tot { return 0; }
    let err_bps = slo_error_rate_bps(t.bad, tot);
    let bud_bps = slo_error_budget_bps(t.target_bps);
    return (err_bps * 100) / bud_bps;
}

fn remaining_budget_bps(t: const Tracker&) -> i64 {
    let bud = slo_error_budget_bps(t.target_bps);
    let tot = total_events(t);
    if tot <= 0 || tot > 1000000000 || t.bad > tot { return bud; }
    let err = slo_error_rate_bps(t.bad, tot);
    if err >= bud { return 0; }
    return bud - err;
}

fn evaluate_alert(t: const Tracker&, warn_x100: i64 = 200, page_x100: i64 = 1440) -> i64 {
    if warn_x100 < 1 || page_x100 < warn_x100 { return ALERT_NONE; }
    return slo_alert_level(burn_rate_x100(t), warn_x100, page_x100);
}
