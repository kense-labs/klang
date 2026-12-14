// KUI Engine — Animation physics backed directly by official kense-labs/KGPUI (`kgpui`).
// Delegates critically damped spring sampling (`Slide`) directly to official `kgpui::Slide.sample`
// and general spring stepping to official `kgpui::Spring.advance`.

namespace kui_ui;

import std;
import math;
import os;
import kgpui;

// Global monotonic clock with optional deterministic override for TestApp.
var test_clock_enabled: bool = false;
var test_clock_secs: f64 = 0.0;

fn now_secs() -> f64 {
    if test_clock_enabled { return test_clock_secs; }
    clock()
}

fn now_ms() -> i64 {
    (now_secs() * 1000.0) as! i64
}

fn set_test_clock(enabled: bool, secs: f64 = 0.0) {
    test_clock_enabled = enabled;
    test_clock_secs = secs;
}

fn advance_test_clock(delta_secs: f64) {
    test_clock_enabled = true;
    test_clock_secs += delta_secs;
}

// Critically damped spring backed by official `kgpui::Slide`.
struct Slide {
    inner: kgpui::Slide = kgpui::Slide { .. },
    to: f32 = 0.0,
    omega: f32 = 12.47,
    started: bool = false,
}

fn slide_new(v: f32) -> Slide {
    Slide { inner: kgpui::Slide { from: v, velocity: 0.0, at: -2000 }, to: v, omega: 12.47, started: false }
}

fn slide_snappy(v: f32) -> Slide {
    Slide { inner: kgpui::Slide { from: v, velocity: 0.0, at: -2000 }, to: v, omega: 20.14, started: false }
}

fn translate(s: Slide&, delta: f32) {
    s.inner.from += delta;
    s.to += delta;
}

fn reset(s: Slide&, v: f32) {
    s.inner = kgpui::Slide { from: v, velocity: 0.0, at: -2000 };
    s.to = v;
    s.started = false;
}

fn sample(s: Slide, now: f64) -> f32, f32, bool {
    if !s.started {
        return s.to, 0.0, false;
    }
    let ms = (now * 1000.0) as! i64;
    let res = s.inner.sample(s.to, s.omega, ms, false);
    return res.value, res.speed, res.active;
}

fn retarget(s: Slide&, v: f32, omega: f32, reduced_motion: bool) {
    if reduced_motion {
        s.reset(v);
        return;
    }
    if s.to == v { return; }
    let now = now_secs();
    let pos, vel, _ = s.sample(now);
    s.inner = kgpui::Slide { from: pos, velocity: vel, at: (now * 1000.0) as! i64 };
    s.omega = omega;
    s.to = v;
    s.started = true;
}

fn set(s: Slide&, v: f32, reduced_motion: bool) {
    s.retarget(v, s.omega, reduced_motion);
}

fn duration(s: Slide&, v: f32, visual_seconds: f32, reduced_motion: bool) {
    let dur = max(0.001, visual_seconds);
    s.retarget(v, 5.236 / dur, reduced_motion);
}

fn release(s: Slide&, target: f32, velocity: f32, seconds: f32, reduced_motion: bool) {
    if reduced_motion {
        s.reset(target);
        return;
    }
    let now = now_secs();
    let pos, _, _ = s.sample(now);
    s.inner = kgpui::Slide { from: pos, velocity: velocity, at: (now * 1000.0) as! i64 };
    s.to = target;
    s.omega = 5.236 / max(0.001, seconds);
    s.started = true;
}

fn delayed(s: Slide&, target: f32, seconds: f32, delay: f32, reduced_motion: bool) {
    if s.to == target { return; }
    s.duration(target, seconds, reduced_motion);
    if s.started && delay > 0.0 {
        s.inner.at += (delay * 1000.0) as! i64;
    }
}

fn value(s: Slide&, reduced_motion: bool) -> f32, bool {
    if reduced_motion {
        s.started = false;
        return s.to, false;
    }
    let pos, _, active = s.sample(now_secs());
    if !active { s.started = false; }
    return pos, active;
}

// Step a general physical spring via official `kgpui::Spring.advance`.
fn spring_step(stiffness: f64, damping: f64, mass: f64, state: kgpui::Motion&, target: f64, dt: f64, reduced_motion: bool = false) -> bool {
    let cfg = kgpui::Spring { stiffness: stiffness, damping: damping, mass: mass };
    cfg.advance(state, target, dt, reduced_motion)
}

// PhaseClock tracks elapsed seconds since an event began.
struct PhaseClock {
    start_secs: f64 = -1.0,
}

fn phase_clock_new() -> PhaseClock { PhaseClock { start_secs: -1.0 } }

fn restart(c: PhaseClock&, reduced_motion: bool) {
    if reduced_motion {
        c.start_secs = -1.0;
        return;
    }
    c.start_secs = now_secs();
}

fn stop(c: PhaseClock&) {
    c.start_secs = -1.0;
}

fn age(c: PhaseClock, reduced_motion: bool) -> f32 {
    if reduced_motion || c.start_secs < 0.0 { return 9999.0; }
    let dt = (now_secs() - c.start_secs) as f32;
    if dt < 0.0 { return 0.0; }
    dt
}

fn time(c: PhaseClock&, max_duration: f32, reduced_motion: bool) -> f32, bool {
    if reduced_motion || c.start_secs < 0.0 {
        c.start_secs = -1.0;
        return max_duration, false;
    }
    let dt = (now_secs() - c.start_secs) as f32;
    if dt >= max_duration {
        c.start_secs = -1.0;
        return max_duration, false;
    }
    if dt < 0.0 { return 0.0, true; }
    return dt, true;
}

// Evaluate cubic-bezier(x1, y1, x2, y2) with Newton-Raphson.
fn cubic_bezier(t_in: f32, x1: f32, y1: f32, x2: f32, y2: f32) -> f32 {
    var t = t_in;
    if t <= 0.0 { return 0.0; }
    if t >= 1.0 { return 1.0; }
    var u = t;
    for _ in 6 {
        let inv = 1.0 - u;
        let x = 3.0 * inv * inv * u * x1 + 3.0 * inv * u * u * x2 + u * u * u;
        let dx = 3.0 * inv * inv * x1 + 6.0 * inv * u * (x2 - x1) + 3.0 * u * u * (1.0 - x2);
        if abs(dx) < 0.00001 { break; }
        u = u - (x - t) / dx;
        if u < 0.0 { u = 0.0; } else if u > 1.0 { u = 1.0; }
    }
    let inv = 1.0 - u;
    3.0 * inv * inv * u * y1 + 3.0 * inv * u * u * y2 + u * u * u
}

// Both curves use the same 14-step cubic inversion as Rust family.rs.
fn standard_ease(t: f32) -> f32 {
    kgpui::cubic_out(t, 0.22, 0.36)
}

fn ease(t: f32) -> f32 {
    kgpui::cubic_out(t, 0.16, 0.30)
}

// KUI Pro screen ease: cubic-bezier(0.22, 1.0, 0.36, 1.0) via official `kgpui::cubic_out`.
fn pro_ease(t: f32) -> f32 {
    kgpui::cubic_out(t, 0.22, 0.36)
}

// Plot spring fraction: 1 - (1 + u) * exp(-u), u = 5.236 * t / duration.
fn spring_fraction(t: f32, dur: f32) -> f32 {
    if t <= 0.0 { return 0.0; }
    if t >= dur * 3.0 { return 1.0; }
    let u = 5.236 * t / max(0.001, dur);
    1.0 - (1.0 + u) * exp(-u)
}
