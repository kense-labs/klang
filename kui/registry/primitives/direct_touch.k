// Direct-touch drag & release velocity estimator shared by sliders, swipe actions, and drawers.
// Exact 1:1 port of KUI registry/src/primitives/direct_touch.rs.

namespace kui;

import engine.motion;

struct VelocityTracker {
    last_pos: f32 = 0.0,
    last_time: f64 = -1.0,
    velocity: f32 = 0.0,
    active: bool = false,
}

fn begin_drag(vt: VelocityTracker&, pos: f32) {
    vt.last_pos = pos;
    vt.last_time = kui_ui::now_secs();
    vt.velocity = 0.0;
    vt.active = true;
}

fn update_drag(vt: VelocityTracker&, pos: f32) {
    let now = kui_ui::now_secs();
    if vt.active && vt.last_time >= 0.0 {
        let dt = (now - vt.last_time) as f32;
        if dt > 0.001 {
            let inst = (pos - vt.last_pos) / dt;
            vt.velocity = vt.velocity * 0.4 + inst * 0.6;
        }
    }
    vt.last_pos = pos;
    vt.last_time = now;
}

fn end_drag(vt: VelocityTracker&) -> f32 {
    vt.active = false;
    let v = vt.velocity;
    vt.velocity = 0.0;
    v
}
