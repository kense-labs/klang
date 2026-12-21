// The K standard library: `math.kalman` — pure-K 1D discrete Kalman filter
// with V23 formally verified unit-interval Kalman gain (`0 <= K <= 1`),
// posterior variance contraction (`0 <= P_post <= P_pred`), and prediction
// variance non-negativity invariants.

namespace kalman;

import std;

struct Kalman1D {
    x: f64 = 0.0,
    p: f64 = 1.0,
    q: f64 = 0.01,
    r: f64 = 0.1,
}

fn kalman_gain(p_pred: f64, r_meas: f64) -> f64
    requires 0.0 <= p_pred && p_pred <= 1000000.0 && 0.0001 <= r_meas && r_meas <= 1000000.0
    ensures unit_gain: 0.0 <= result && result <= 1.0
{
    return p_pred / (p_pred + r_meas);
}

fn kalman_post_var(p_pred: f64, k_gain: f64) -> f64
    requires 0.0 <= p_pred && p_pred <= 1000000.0 && 0.0 <= k_gain && k_gain <= 1.0
    ensures contraction: 0.0 <= result && result <= p_pred
{
    return (1.0 - k_gain) * p_pred;
}

fn kalman_pred_var(p_prev: f64, q_proc: f64) -> f64
    requires 0.0 <= p_prev && p_prev <= 1000000.0 && 0.0 <= q_proc && q_proc <= 1000000.0
    ensures nonneg_inc: result >= p_prev && result >= 0.0
{
    return p_prev + q_proc;
}

fn init(kf: Kalman1D&, x0: f64, p0: f64, q: f64, r: f64) -> bool {
    if p0 < 0.0 || q < 0.0 || r <= 0.0 { return false; }
    kf.x = x0;
    kf.p = p0;
    kf.q = q;
    kf.r = r;
    return true;
}

fn predict(kf: Kalman1D&, control_delta: f64 = 0.0) {
    kf.x += control_delta;
    kf.p = kalman_pred_var(kf.p, kf.q);
}

fn update(kf: Kalman1D&, measurement: f64) -> f64 {
    let k = kalman_gain(kf.p, kf.r);
    kf.x += k * (measurement - kf.x);
    kf.p = kalman_post_var(kf.p, k);
    return k;
}

fn estimate(kf: const Kalman1D&) -> f64 {
    return kf.x;
}

fn variance(kf: const Kalman1D&) -> f64 {
    return kf.p;
}
