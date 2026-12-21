import std;
import math.interp;
import math.fixed;
import math.kalman;
import security.rbac;
import diag.histogram;

fn main() {
    // 1. math.interp (V23 smoothstep SOS + convex lerp)
    assert(interp::interp_clamp01(-1.0) == 0.0);
    assert(interp::interp_clamp01(2.0) == 1.0);
    assert(interp::interp_clamp01(0.5) == 0.5);
    assert(interp::interp_smoothstep(0.0) == 0.0);
    assert(interp::interp_smoothstep(0.5) == 0.5);
    assert(interp::interp_smoothstep(1.0) == 1.0);
    assert(interp::interp_lerp(10.0, 20.0, 0.25) == 12.5);
    assert(interp::smoothstep_range(0.0, 10.0, 5.0) == 0.5);
    assert(interp::smoothstep_range(10.0, 10.0, 5.0) == 0.0);
    assert(interp::smoothstep_range(10.0, 10.0, 12.0) == 1.0);
    assert(interp::inverse_lerp(10.0, 20.0, 15.0) == 0.5);
    assert(interp::inverse_lerp(5.0, 5.0, 5.0) == 0.0);

    var xs: f64[4] = [0.0, 1.0, 3.0, 7.0];
    var ys: f64[4] = [0.0, 10.0, 20.0, 60.0];
    assert(interp::piecewise_linear(xs[..], ys[..], -1.0) == 0.0);
    assert(interp::piecewise_linear(xs[..], ys[..], 9.0) == 60.0);
    assert(interp::piecewise_linear(xs[..], ys[..], 2.0) == 15.0);
    assert(interp::piecewise_linear(xs[..], ys[..], 5.0) == 40.0);
    assert(interp::piecewise_linear(xs[0..0], ys[0..0], 1.0) == 0.0);
    var dup_x: f64[3] = [0.0, 1.0, 1.0];
    var dup_y: f64[3] = [0.0, 5.0, 9.0];
    assert(interp::piecewise_linear(dup_x[..], dup_y[..], 1.0) == 9.0);
    var dup_x2: f64[4] = [0.0, 1.0, 1.0, 2.0];
    var dup_y2: f64[4] = [0.0, 5.0, 9.0, 20.0];
    assert(interp::piecewise_linear(dup_x2[..], dup_y2[..], 1.0) == 9.0);
    var flat_x: f64[3] = [0.0, 0.0, 2.0];
    var flat_y: f64[3] = [1.0, 2.0, 6.0];
    assert(interp::piecewise_linear(flat_x[..], flat_y[..], 1.0) == 4.0);
    var bad_x: f64[3] = [0.0, 2.0, 1.0];
    var bad_y: f64[3] = [0.0, 4.0, 8.0];
    assert(interp::piecewise_linear(bad_x[..], bad_y[..], 0.5) == 1.0);

    // 2. math.fixed (Q47.16)
    let f3 = fixed::fixed_from_int(3);
    let f5 = fixed::fixed_from_int(5);
    assert(fixed::to_int(fixed::fixed_add(f3, f5)) == 8);
    assert(fixed::to_int(fixed::sub(f5, f3)) == 2);
    assert(fixed::fixed_clamp(100, 0, 50) == 50);
    assert(fixed::fixed_abs(-42) == 42);
    let half = fixed::from_f64(0.5);
    assert(fixed::to_f64(half) == 0.5);
    assert(fixed::to_int(fixed::mul(fixed::fixed_from_int(6), half)) == 3);
    var ok_d = false;
    var q_d: i64 = 0;
    ok_d, q_d = fixed::div(fixed::fixed_from_int(9), fixed::fixed_from_int(2));
    assert(ok_d && fixed::to_f64(q_d) == 4.5);
    ok_d, q_d = fixed::div(f3, 0);
    assert(!ok_d);
    assert(fixed::to_int(fixed::lerp(fixed::fixed_from_int(10), fixed::fixed_from_int(20), half)) == 15);

    // 3. math.kalman (V23 unit gain + posterior variance contraction)
    var kf = kalman::Kalman1D { .. };
    assert(!kalman::init(kf, 0.0, -1.0, 0.01, 0.1));
    assert(kalman::init(kf, 0.0, 1.0, 0.01, 0.25));
    kalman::predict(kf, 0.0);
    let p_pred = kalman::variance(kf);
    assert(p_pred > 1.0);
    let kg = kalman::update(kf, 10.0);
    assert(kg > 0.0 && kg < 1.0);
    assert(kalman::variance(kf) < p_pred);
    assert(kalman::estimate(kf) > 5.0);

    // 4. security.rbac (V23 ~x + bitmask)
    assert(rbac::rbac_valid_perm(0) && !rbac::rbac_valid_perm(64));
    assert(rbac::rbac_mask_bounded(0xFFFF, 0x0F) == 0x0F);
    assert(rbac::rbac_complement_u8(0x0F) == 0xF0);
    assert(rbac::rbac_revoke_mask_u8(0x0F, 0x03) == 0x0C);
    assert(rbac::rbac_has_all(0x7, 0x5) && !rbac::rbac_has_all(0x4, 0x5));

    var pol = rbac::RbacPolicy { .. };
    assert(!rbac::init(pol, 0, 4));
    assert(rbac::init(pol, 4, 4));
    assert(!rbac::grant_perm(pol, -1, 0));
    assert(!rbac::revoke_perm(pol, 9, 0));
    assert(!rbac::assign_role(pol, 9, 0));
    assert(!rbac::revoke_role(pol, 9, 0));
    assert(rbac::effective_perms(pol, -1) == 0);

    assert(rbac::grant_perm(pol, 0, 0)); // read
    assert(rbac::grant_perm(pol, 0, 1)); // write
    assert(rbac::grant_perm(pol, 1, 2)); // admin
    assert(rbac::assign_role(pol, 0, 0));
    assert(rbac::assign_role(pol, 0, 1));
    assert(rbac::check(pol, 0, 0x7));
    assert(rbac::revoke_perm(pol, 0, 1));
    assert(!rbac::check(pol, 0, 0x2));
    assert(rbac::check(pol, 0, 0x5));
    assert(rbac::revoke_role(pol, 0, 1));
    assert(!rbac::check(pol, 0, 0x4));
    assert(rbac::check(pol, 0, 0x1));

    // 5. diag.histogram (V23 scaled-ratio HDR)
    assert(histogram::hdr_valid_bucket(0) && !histogram::hdr_valid_bucket(64));
    assert(histogram::hdr_share_bps(25, 100) == 2500);
    assert(histogram::hdr_target_rank(100, 9500) == 95);

    var h = histogram::Histogram { .. };
    histogram::init(h);
    assert(histogram::total_count(h) == 0 && histogram::mean(h) == 0.0 && histogram::percentile(h, 5000) == 0);
    assert(!histogram::record(h, -1));
    assert(histogram::record(h, 0));
    assert(histogram::record(h, 10));
    assert(histogram::record(h, 5));
    assert(histogram::record(h, 100));
    assert(histogram::record(h, 50));
    assert(histogram::total_count(h) == 5 && histogram::mean(h) == 33.0);
    assert(histogram::bucket_upper(63) == 0x3FFFFFFFFFFFFFFF);
    assert(histogram::bucket_upper(-1) == 0);
    assert(histogram::percentile(h, 0) == 0);
    assert(histogram::percentile(h, 5000) == 7);
    assert(histogram::percentile(h, 10000) == 127);

    print("wave20 ok");
}
