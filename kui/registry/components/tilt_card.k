// TiltCard — Three-dimensional perspective card with pointer-tracking glare, metallic EMV chip,
// finish switching, angle locking, and underdamped spring recovery.
// Source-to-source pure-K port of KUI registry/src/components/tilt_card.rs
// and apps/story/src/extra_story/affect_pro.rs.

namespace kui_tilt_card;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import components.pro_chrome;

let DEFAULT_WIDTH: f32 = 340.0;
let DEFAULT_HEIGHT: f32 = 214.0;
let DEFAULT_MAX_TILT: f32 = 10.0;
let DEFAULT_SCALE: f32 = 1.02;
let DEFAULT_PERSPECTIVE: f32 = 900.0;
let DEFAULT_RADIUS: f32 = 20.0;

struct CardFinish {
    c0: u32,
    c1: u32,
    tier: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
}

fn card_finish(idx: i64) -> CardFinish {
    let k = ((idx % 4) + 4) % 4;
    if k == 0 { return CardFinish { c0: 0x2d6bff, c1: 0x794cff, tier: "Pro", name_en: "Indigo", name_zh: "靛蓝" }; }
    if k == 1 { return CardFinish { c0: 0x18181b, c1: 0x3f3f46, tier: "Black", name_en: "Carbon", name_zh: "黑曜" }; }
    if k == 2 { return CardFinish { c0: 0x059669, c1: 0x0284c7, tier: "Mint", name_en: "Emerald", name_zh: "翡翠" }; }
    CardFinish { c0: 0xe11d48, c1: 0x9333ea, tier: "Studio", name_en: "Quartz", name_zh: "玫紫" }
}

fn hex_to_rgb01(hex: u32) -> f32[3] {
    [
        ((hex >> 16) & 255) / 255.0,
        ((hex >> 8) & 255) / 255.0,
        (hex & 255) / 255.0,
    ]
}

// Analytic second-order spring supporting snappy hover tracking (zeta = 0.90)
// and soft-overshoot release recovery (zeta = 0.56).
struct TiltSpring {
    from: f32 = 0.0,
    target: f32 = 0.0,
    velocity: f32 = 0.0,
    start_secs: f64 = -1.0,
    omega: f32 = 11.2,
    damping: f32 = 0.56,
}

fn tilt_spring_new(rest: f32) -> TiltSpring {
    TiltSpring { from: rest, target: rest, velocity: 0.0, start_secs: -1.0, omega: 11.2, damping: 0.56 }
}

fn tilt_spring_reset(s: TiltSpring&, v: f32) {
    s.from = v;
    s.target = v;
    s.velocity = 0.0;
    s.start_secs = -1.0;
}

fn tilt_spring_sample(s: TiltSpring, now: f64) -> f32, f32, bool {
    if s.start_secs < 0.0 {
        return s.target, 0.0, false;
    }
    let t = max(0.0, (now - s.start_secs) as f32);
    let zeta = kui_ui::clampf(s.damping, 0.15, 0.995);
    let decay = s.omega * zeta;
    let freq = s.omega * sqrt(1.0 - zeta * zeta);
    let a = s.from - s.target;
    let b = (s.velocity + decay * a) / max(0.0001, freq);
    let sn = sin(t * freq);
    let cs = cos(t * freq);
    let env = exp(-decay * t);
    let wave = a * cs + b * sn;
    let delta = env * wave;
    let vel = env * (freq * (-a * sn + b * cs) - decay * wave);
    if (abs(delta) < 0.0008 && abs(vel) < 0.01) || t > 1.35 {
        return s.target, 0.0, false;
    }
    return s.target + delta, vel, true;
}

fn tilt_spring_retarget(s: TiltSpring&, target: f32, omega: f32, damping: f32, now: f64) {
    if abs(s.target - target) < 0.0004 && abs(s.omega - omega) < 0.05 && abs(s.damping - damping) < 0.02 {
        return;
    }
    let pos, vel, _ = tilt_spring_sample(s, now);
    s.from = pos;
    s.velocity = vel;
    s.target = target;
    s.omega = omega;
    s.damping = damping;
    s.start_secs = now;
}

// Three-dimensional pinhole projection of the card plane in normalized 0.0..=1.0 coordinates.
struct TiltSurface {
    ox: f32,
    oy: f32,
    w: f32,
    h: f32,
    radius: f32,
    sx: f32,
    cx: f32,
    sy: f32,
    cy: f32,
    scale: f32,
    lift_px: f32,
    perspective: f32,
}

fn surface_new(ox: f32, oy: f32, w: f32, h: f32, radius: f32, rx_rad: f32, ry_rad: f32, scale: f32, lift_px: f32, perspective: f32) -> TiltSurface {
    TiltSurface {
        ox: ox,
        oy: oy,
        w: w,
        h: h,
        radius: radius,
        sx: sin(rx_rad),
        cx: cos(rx_rad),
        sy: sin(ry_rad),
        cy: cos(ry_rad),
        scale: scale,
        lift_px: lift_px,
        perspective: max(180.0, perspective),
    }
}

fn surface_project(s: TiltSurface, u: f32, v: f32) -> kgpui::Point {
    let x = s.w * s.scale * (u - 0.5);
    let y = s.h * s.scale * (v - 0.5);
    let z1 = -x * s.sy;
    let y2 = y * s.cx - z1 * s.sx;
    let z2 = y * s.sx + z1 * s.cx;
    let persp = s.perspective / max(40.0, s.perspective - z2);
    kui_ui::point(s.ox + s.w * 0.5 + x * s.cy * persp, s.oy + s.h * 0.5 + y2 * persp - s.lift_px)
}

fn surface_clip_rounded(s: TiltSurface, u_in: f32, v_in: f32) -> f32, f32 {
    let rx = min(0.48, max(0.0, s.radius) / max(1.0, s.w));
    let ry = min(0.48, max(0.0, s.radius) / max(1.0, s.h));
    let u = kui_ui::clamp01(u_in);
    let v = kui_ui::clamp01(v_in);
    if rx <= 0.0001 || ry <= 0.0001 { return u, v; }
    let cu = kui_ui::clampf(u, rx, 1.0 - rx);
    let cv = kui_ui::clampf(v, ry, 1.0 - ry);
    let dx = (u - cu) / rx;
    let dy = (v - cv) / ry;
    let l = max(1.0, sqrt(dx * dx + dy * dy));
    return cu + (u - cu) / l, cv + (v - cv) / l;
}

fn add_projected_rrect(pb: kui_ui::PathBuilder&, s: TiltSurface, u0: f32, v0: f32, u1: f32, v1: f32, ru_in: f32, rv_in: f32, steps: i64) {
    let ru = max(0.0, min(ru_in, (u1 - u0) * 0.49));
    let rv = max(0.0, min(rv_in, (v1 - v0) * 0.49));
    let cus: f32[4] = [u1 - ru, u1 - ru, u0 + ru, u0 + ru];
    let cvs: f32[4] = [v0 + rv, v1 - rv, v1 - rv, v0 + rv];
    var first = true;
    for idx in 0..4 {
        for step in 0..(steps + 1) {
            let ang = ((idx - 1) + step / (steps as f32)) * (PI * 0.5);
            let pt = surface_project(s, cus[idx] + cos(ang) * ru, cvs[idx] + sin(ang) * rv);
            if first { pb.move_to(pt); first = false; } else { pb.line_to(pt); }
        }
    }
    pb.close();
}

fn paint_card_canvas(
    ui: kui_ui::Ui&,
    s: TiltSurface,
    cw: f32,
    ch: f32,
    c0: kgpui::Hsla,
    c1: kgpui::Hsla,
    gx: f32,
    gy: f32,
    glare_a: f32,
    locked: bool,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    let ru = min(0.48, s.radius / max(1.0, s.w));
    let rv = min(0.48, s.radius / max(1.0, s.h));

    // Smooth 135-deg diagonal finish gradient across projected rounded card (20 clipped bands)
    let bands = 20;
    for bi in 0..bands {
        let t0: f32 = bi / (bands as f32);
        let t1: f32 = (bi + 1) / (bands as f32);
        let tm = (t0 + t1) * 0.5;
        let col = kui_ui::mix_color(c0, c1, tm);
        // Horizontal band clipped to rounded outline
        let u_a = max(0.0, t0 - 0.004);
        let u_b = min(1.0, t1 + 0.004);
        pb.reset();
        let segs = 12;
        var started = false;
        // Top edge from u_a..u_b
        for k in 0..(segs + 1) {
            let u = u_a + (u_b - u_a) * (k / (segs as f32));
            let cu, cv = surface_clip_rounded(s, u, 0.0);
            let pt = surface_project(s, cu, cv);
            if !started { pb.move_to(pt); started = true; } else { pb.line_to(pt); }
        }
        // Right side down
        for k in 1..segs {
            let v = k / (segs as f32);
            let cu, cv = surface_clip_rounded(s, u_b, v);
            pb.line_to(surface_project(s, cu, cv));
        }
        // Bottom edge right-to-left
        for k in 0..(segs + 1) {
            let u = u_b - (u_b - u_a) * (k / (segs as f32));
            let cu, cv = surface_clip_rounded(s, u, 1.0);
            pb.line_to(surface_project(s, cu, cv));
        }
        // Left side up
        for k in 1..segs {
            let v = 1.0 - k / (segs as f32);
            let cu, cv = surface_clip_rounded(s, u_a, v);
            pb.line_to(surface_project(s, cu, cv));
        }
        pb.close();
        pb.fill_into(dl, col);
    }

    // Top-left luminous sheen
    pb.reset();
    for i in 0..24 {
        let ang = (i as f32) * (TAU / 24.0);
        let cu, cv = surface_clip_rounded(s, 0.16 + 0.52 * cos(ang), 0.12 + 0.52 * sin(ang));
        let pt = surface_project(s, cu, cv);
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.close();
    pb.fill_into(dl, kgpui::hsla(216.0 / 360.0, 1.0, 0.66, if locked { 0.18 } else { 0.12 }));

    // Contactless wave icon on top-right (viewBox 0..24, 20x20px at (296, 22))
    let icon_u0 = (DEFAULT_WIDTH - 44.0) / DEFAULT_WIDTH;
    let icon_v0 = 22.0 / DEFAULT_HEIGHT;
    let icon_su = 20.0 / DEFAULT_WIDTH;
    let icon_sv = 20.0 / DEFAULT_HEIGHT;
    let arc_cx: f32[3] = [3.138, 4.174, 5.217];
    let arc_r: f32[3] = [7.0, 10.5, 14.0];
    let arc_ha: f32[3] = [0.6982, 0.7297, 0.7458];
    pb.reset();
    for ai in 0..3 {
        for step in 0..13 {
            let frac = step / 12.0;
            let a = -arc_ha[ai] + 2.0 * arc_ha[ai] * frac;
            let xs = arc_cx[ai] + arc_r[ai] * cos(a);
            let ys = 12.0 + arc_r[ai] * sin(a);
            let pt = surface_project(s, icon_u0 + (xs / 24.0) * icon_su, icon_v0 + (ys / 24.0) * icon_sv);
            if step == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
    }
    pb.stroke_into(dl, 1.75 * s.scale, kgpui::hsla(0.0, 0.0, 1.0, 0.86), true);

    // Gold metallic EMV chip (40x30px at (24, 78))
    let chip_u0 = 24.0 / DEFAULT_WIDTH;
    let chip_v0 = 78.0 / DEFAULT_HEIGHT;
    let chip_u1 = 64.0 / DEFAULT_WIDTH;
    let chip_v1 = 108.0 / DEFAULT_HEIGHT;
    let chip_ru = 6.0 / DEFAULT_WIDTH;
    let chip_rv = 6.0 / DEFAULT_HEIGHT;
    pb.reset();
    add_projected_rrect(pb, s, chip_u0, chip_v0, chip_u1, chip_v1, chip_ru, chip_rv, 5);
    pb.fill_into(dl, kui_ui::rgb(0xe3c274));
    pb.stroke_into(dl, 0.9, kgpui::hsla(38.0 / 360.0, 0.62, 0.24, 0.42), true);

    let cu1 = chip_u0 + (chip_u1 - chip_u0) * 0.335;
    let cu2 = chip_u0 + (chip_u1 - chip_u0) * 0.665;
    let cv1 = chip_v0 + (chip_v1 - chip_v0) * 0.34;
    let cv2 = chip_v0 + (chip_v1 - chip_v0) * 0.66;
    let w_ua: f32[6] = [cu1, cu2, chip_u0 + 0.003, chip_u0 + 0.003, cu2, cu2];
    let w_va: f32[6] = [chip_v0 + 0.004, chip_v0 + 0.004, cv1, cv2, cv1, cv2];
    let w_ub: f32[6] = [cu1, cu2, cu1, cu1, chip_u1 - 0.003, chip_u1 - 0.003];
    let w_vb: f32[6] = [chip_v1 - 0.004, chip_v1 - 0.004, cv1, cv2, cv1, cv2];
    pb.reset();
    for wi in 0..6 {
        pb.move_to(surface_project(s, w_ua[wi], w_va[wi]));
        pb.line_to(surface_project(s, w_ub[wi], w_vb[wi]));
    }
    pb.stroke_into(dl, 0.85 * s.scale, kgpui::hsla(38.0 / 360.0, 0.58, 0.22, 0.36), true);

    // 11-ring radial specular glare clipped to rounded card outline
    let ga = kui_ui::clamp01(glare_a);
    if ga > 0.004 {
        let peak = (if dark { 0.165 } else { 0.215 }) * ga;
        let aspect = kui_ui::clampf(s.w / max(1.0, s.h), 0.6, 2.2);
        let steps = 11;
        for rev_i in 0..steps {
            let ring = steps - rev_i;
            let frac = ring / (steps as f32);
            let gr_u = 0.56 * frac;
            let gr_v = gr_u * aspect;
            let ra = peak * (1.0 - frac * 0.72) / (steps * 0.52);
            if ra <= 0.0015 { continue; }
            pb.reset();
            for pi in 0..28 {
                let ang: f32 = (pi as f32) * ((TAU as f32) / 28.0);
                let cu, cv = surface_clip_rounded(s, gx + gr_u * cos(ang), gy + gr_v * sin(ang));
                let pt = surface_project(s, cu, cv);
                if pi == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
            }
            pb.close();
            pb.fill_into(dl, kgpui::white().opacity(ra));
        }
    }

    // Crisp outer specular hairline border
    pb.reset();
    add_projected_rrect(pb, s, 0.0, 0.0, 1.0, 1.0, ru, rv, 9);
    pb.stroke_into(dl, if locked { 1.35 } else { 1.0 }, kgpui::hsla(0.0, 0.0, 1.0, if locked { 0.34 } else { 0.18 }), true);

    kui_ui::canvas_el(ui, cw, ch, dl.vertices)
}

struct TiltLiveState {
    nx: TiltSpring = TiltSpring {},
    ny: TiltSpring = TiltSpring {},
    active: TiltSpring = TiltSpring {},
    gx: kui_ui::Slide = kui_ui::Slide {},
    gy: kui_ui::Slide = kui_ui::Slide {},
    glare_alpha: kui_ui::Slide = kui_ui::Slide {},
    press_slide: kui_ui::Slide = kui_ui::Slide {},
    pulse_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    accent_idx: i64 = 0,
    c0_r: kui_ui::Slide = kui_ui::Slide {},
    c0_g: kui_ui::Slide = kui_ui::Slide {},
    c0_b: kui_ui::Slide = kui_ui::Slide {},
    c1_r: kui_ui::Slide = kui_ui::Slide {},
    c1_g: kui_ui::Slide = kui_ui::Slide {},
    c1_b: kui_ui::Slide = kui_ui::Slide {},
    locked: bool = false,
    lock_nx: f32 = 0.48,
    lock_ny: f32 = -0.34,
    last_u: f32 = 0.68,
    last_v: f32 = 0.34,
    hovered: bool = false,
}

fn live_new() -> TiltLiveState {
    let f = card_finish(0);
    let r0 = hex_to_rgb01(f.c0);
    let r1 = hex_to_rgb01(f.c1);
    TiltLiveState {
        nx: tilt_spring_new(0.0),
        ny: tilt_spring_new(0.0),
        active: tilt_spring_new(0.0),
        gx: kui_ui::slide_snappy(0.5),
        gy: kui_ui::slide_snappy(0.5),
        glare_alpha: kui_ui::slide_new(0.0),
        press_slide: kui_ui::slide_snappy(0.0),
        pulse_clock: kui_ui::phase_clock_new(),
        accent_idx: 0,
        c0_r: kui_ui::slide_new(r0[0]),
        c0_g: kui_ui::slide_new(r0[1]),
        c0_b: kui_ui::slide_new(r0[2]),
        c1_r: kui_ui::slide_new(r1[0]),
        c1_g: kui_ui::slide_new(r1[1]),
        c1_b: kui_ui::slide_new(r1[2]),
        locked: false,
        lock_nx: 0.48,
        lock_ny: -0.34,
        last_u: 0.68,
        last_v: 0.34,
        hovered: false,
    }
}

fn set_accent(s: TiltLiveState&, idx: i64, reduced: bool) {
    let clamped = ((idx % 4) + 4) % 4;
    s.accent_idx = clamped;
    let f = card_finish(clamped);
    let r0 = hex_to_rgb01(f.c0);
    let r1 = hex_to_rgb01(f.c1);
    if reduced {
        s.c0_r.reset(r0[0]); s.c0_g.reset(r0[1]); s.c0_b.reset(r0[2]);
        s.c1_r.reset(r1[0]); s.c1_g.reset(r1[1]); s.c1_b.reset(r1[2]);
    } else {
        s.c0_r.duration(r0[0], 0.34, false); s.c0_g.duration(r0[1], 0.34, false); s.c0_b.duration(r0[2], 0.34, false);
        s.c1_r.duration(r1[0], 0.34, false); s.c1_g.duration(r1[1], 0.34, false); s.c1_b.duration(r1[2], 0.34, false);
        s.pulse_clock.restart(false);
        s.gx.reset(0.16); s.gy.reset(0.24);
        s.gx.duration(0.84, 0.38, false);
        s.gy.duration(0.68, 0.38, false);
        s.glare_alpha.duration(1.0, 0.22, false);
    }
}

fn toggle_lock(s: TiltLiveState&, reduced: bool, now: f64) {
    if s.locked {
        s.locked = false;
        if !s.hovered {
            if reduced {
                tilt_spring_reset(s.nx, 0.0);
                tilt_spring_reset(s.ny, 0.0);
                tilt_spring_reset(s.active, 0.0);
                s.glare_alpha.reset(0.0);
            } else {
                tilt_spring_retarget(s.nx, 0.0, 11.2, 0.56, now);
                tilt_spring_retarget(s.ny, 0.0, 11.2, 0.56, now);
                tilt_spring_retarget(s.active, 0.0, 11.2, 0.58, now);
                s.gx.duration(0.5, 0.50, false);
                s.gy.duration(0.5, 0.50, false);
                s.glare_alpha.duration(0.0, 0.40, false);
            }
        }
    } else {
        var lnx = (s.last_u - 0.5) * 2.0;
        var lny = (s.last_v - 0.5) * 2.0;
        if abs(lnx) < 0.08 && abs(lny) < 0.08 {
            lnx = 0.48;
            lny = -0.34;
        }
        s.locked = true;
        s.lock_nx = lnx;
        s.lock_ny = lny;
        if !reduced {
            tilt_spring_retarget(s.nx, lnx, 22.0, 0.78, now);
            tilt_spring_retarget(s.ny, lny, 22.0, 0.78, now);
            tilt_spring_retarget(s.active, 1.0, 20.0, 0.76, now);
            s.gx.duration(kui_ui::clampf(0.5 + lnx * 0.36, 0.08, 0.92), 0.24, false);
            s.gy.duration(kui_ui::clampf(0.5 + lny * 0.36, 0.08, 0.92), 0.24, false);
            s.glare_alpha.duration(0.88, 0.26, false);
            s.pulse_clock.restart(false);
        }
    }
}

fn render_showcase(s: TiltLiveState&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash("tilt-card");
    let card_id = kui_ui::eid_child(base, "membership-card");
    let lock_id = kui_ui::eid_child(base, "lock-angle");

    // Pointer hover / leave tracking on card
    let cb = ui.bounds_of(card_id);
    let over = ui.is_hovered(card_id) && cb.size.width > 4.0 && cb.size.height > 4.0;
    if over {
        let u = kui_ui::clamp01((ui.mouse_pos.x - cb.origin.x) / cb.size.width);
        let v = kui_ui::clamp01((ui.mouse_pos.y - cb.origin.y) / cb.size.height);
        s.last_u = u;
        s.last_v = v;
        s.hovered = true;
        if !reduced {
            let nx_t = if s.locked { s.lock_nx * 0.65 + (u - 0.5) * 0.70 } else { (u - 0.5) * 2.0 };
            let ny_t = if s.locked { s.lock_ny * 0.65 + (v - 0.5) * 0.70 } else { (v - 0.5) * 2.0 };
            tilt_spring_retarget(s.nx, nx_t, 24.0, 0.90, now);
            tilt_spring_retarget(s.ny, ny_t, 24.0, 0.90, now);
            tilt_spring_retarget(s.active, 1.0, 22.0, 0.88, now);
            s.gx.duration(u, 0.16, false);
            s.gy.duration(v, 0.16, false);
            s.glare_alpha.duration(1.0, 0.40, false);
        }
    } else if s.hovered {
        s.hovered = false;
        if !reduced {
            if s.locked {
                tilt_spring_retarget(s.nx, s.lock_nx, 14.0, 0.72, now);
                tilt_spring_retarget(s.ny, s.lock_ny, 14.0, 0.72, now);
                tilt_spring_retarget(s.active, 0.92, 14.0, 0.74, now);
                s.gx.duration(kui_ui::clampf(0.5 + s.lock_nx * 0.36, 0.08, 0.92), 0.36, false);
                s.gy.duration(kui_ui::clampf(0.5 + s.lock_ny * 0.36, 0.08, 0.92), 0.36, false);
                s.glare_alpha.duration(0.72, 0.36, false);
            } else {
                tilt_spring_retarget(s.nx, 0.0, 11.2, 0.56, now);
                tilt_spring_retarget(s.ny, 0.0, 11.2, 0.56, now);
                tilt_spring_retarget(s.active, 0.0, 11.2, 0.58, now);
                s.gx.duration(0.5, 0.50, false);
                s.gy.duration(0.5, 0.50, false);
                s.glare_alpha.duration(0.0, 0.40, false);
            }
        }
    }

    // Card click: chip area cycles finish; card body locks/unlocks angle
    if ui.was_clicked(card_id) {
        if cb.size.width > 4.0 && cb.size.height > 4.0 {
            let u = kui_ui::clamp01((ui.mouse_pos.x - cb.origin.x) / cb.size.width);
            let v = kui_ui::clamp01((ui.mouse_pos.y - cb.origin.y) / cb.size.height);
            s.last_u = u;
            s.last_v = v;
            if u >= 0.04 && u <= 0.23 && v >= 0.32 && v <= 0.55 {
                set_accent(s, s.accent_idx + 1, reduced);
            } else {
                toggle_lock(s, reduced, now);
            }
        } else {
            toggle_lock(s, reduced, now);
        }
    }
    if ui.was_clicked(lock_id) {
        toggle_lock(s, reduced, now);
    }
    for idx in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(base, "finish"), idx)) {
            set_accent(s, idx, reduced);
        }
    }
    if ui.key_pressed_named("Escape") && s.locked {
        toggle_lock(s, reduced, now);
    }

    let nx_v, _, nx_a = tilt_spring_sample(s.nx, now);
    let ny_v, _, ny_a = tilt_spring_sample(s.ny, now);
    let act_v, _, act_a = tilt_spring_sample(s.active, now);
    let gx_v, gx_a = s.gx.value(reduced);
    let gy_v, gy_a = s.gy.value(reduced);
    let gl_v, gl_a = s.glare_alpha.value(reduced);
    let pulse_age, pulse_a = s.pulse_clock.time(0.45, reduced);
    let pulse_u = kui_ui::clamp01(pulse_age / 0.45);
    let pulse_b: f32 = if pulse_u < 1.0 && !reduced { sin(pulse_u * PI) * 0.45 } else { 0.0 };

    let c0r, a0 = s.c0_r.value(reduced);
    let c0g, a1 = s.c0_g.value(reduced);
    let c0b, a2 = s.c0_b.value(reduced);
    let c1r, a3 = s.c1_r.value(reduced);
    let c1g, a4 = s.c1_g.value(reduced);
    let c1b, a5 = s.c1_b.value(reduced);
    if !reduced && (nx_a || ny_a || act_a || gx_a || gy_a || gl_a || pulse_a || a0 || a1 || a2 || a3 || a4 || a5) {
        ui.request_animation_frame();
    }

    let c0 = kui_ui::rgba_to_hsla(kgpui::QuadColor { r: kui_ui::clamp01(c0r), g: kui_ui::clamp01(c0g), b: kui_ui::clamp01(c0b), a: 1.0 });
    let c1 = kui_ui::rgba_to_hsla(kgpui::QuadColor { r: kui_ui::clamp01(c1r), g: kui_ui::clamp01(c1g), b: kui_ui::clamp01(c1b), a: 1.0 });

    let nx: f32 = if reduced { 0.0 } else { nx_v };
    let ny: f32 = if reduced { 0.0 } else { ny_v };
    let active_t = kui_ui::clampf(act_v, 0.0, 1.3);
    let glare_eff: f32 = if reduced { 0.0 } else { kui_ui::clamp01(gl_v + pulse_b) };
    let rx_rad = (-ny * DEFAULT_MAX_TILT) * (PI / 180.0);
    let ry_rad = (nx * DEFAULT_MAX_TILT) * (PI / 180.0);
    let cur_scale: f32 = if reduced { 1.0 } else { 1.0 + (DEFAULT_SCALE - 1.0) * active_t + 0.012 * pulse_b };
    let lift_px: f32 = if reduced { 0.0 } else { 2.0 * active_t };
    let shadow_t = kui_ui::clamp01(active_t);

    let pad_m: f32 = 20.0;
    let cw = DEFAULT_WIDTH + pad_m * 2.0;
    let ch = DEFAULT_HEIGHT + pad_m * 2.0;
    let surf = surface_new(pad_m, pad_m, DEFAULT_WIDTH, DEFAULT_HEIGHT, DEFAULT_RADIUS, rx_rad, ry_rad, cur_scale, lift_px, DEFAULT_PERSPECTIVE);
    let fin = card_finish(s.accent_idx);

    let pt_brand = surface_project(surf, 24.0 / DEFAULT_WIDTH, 22.0 / DEFAULT_HEIGHT);
    let pt_num = surface_project(surf, 24.0 / DEFAULT_WIDTH, 122.0 / DEFAULT_HEIGHT);
    let pt_mlbl = surface_project(surf, 24.0 / DEFAULT_WIDTH, 155.0 / DEFAULT_HEIGHT);
    let pt_mval = surface_project(surf, 24.0 / DEFAULT_WIDTH, 173.0 / DEFAULT_HEIGHT);
    let pt_slbl = surface_project(surf, 130.0 / DEFAULT_WIDTH, 155.0 / DEFAULT_HEIGHT);
    let pt_sval = surface_project(surf, 130.0 / DEFAULT_WIDTH, 173.0 / DEFAULT_HEIGHT);

    let shift_x = -nx * 10.0 * shadow_t;
    let shift_y = (8.0 + 16.0 * shadow_t) - ny * 7.0 * shadow_t;

    let card_stage = kui_ui::div(ui)
        .id_u64(card_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "KUI membership card", "KUI 会员卡"))
        .tab_index(0)
        .relative()
        .w(cw)
        .h(ch)
        .flex_none()
        .cursor_pointer()
        .focus_ring(p.focus)
        // Soft dynamic drop shadow underneath projected card
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(pad_m)
                .top(pad_m)
                .w(DEFAULT_WIDTH)
                .h(DEFAULT_HEIGHT)
                .rounded(DEFAULT_RADIUS)
                .shadow(kui_ui::box_shadow(
                    kgpui::black().opacity(if dark { 0.58 + 0.14 * shadow_t } else { 0.18 + 0.12 * shadow_t }),
                    kui_ui::point(shift_x, shift_y),
                    24.0 + 24.0 * shadow_t,
                    -10.0,
                ))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(paint_card_canvas(ui, surf, cw, ch, c0, c1, kui_ui::clamp01(gx_v), kui_ui::clamp01(gy_v), glare_eff, s.locked, dark))
        )
        // Projected typography lockup ("KUI Pro" / "KUI Black" / etc.)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(pt_brand.x)
                .top(pt_brand.y)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::text_el(ui, "KUI").text_size(15.0 * cur_scale).font_semibold().text_color(kgpui::white()).whitespace_nowrap())
                .child(kui_ui::text_el(ui, fin.tier).text_size(15.0 * cur_scale).font_medium().text_color(kgpui::hsla(0.0, 0.0, 1.0, 0.78)).whitespace_nowrap())
        )
        // Masked card number
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(pt_num.x)
                .top(pt_num.y)
                .child(kui_ui::text_el(ui, "••••  ••••  ••••  4821").text_size(16.5 * cur_scale).font_medium().text_color(kgpui::hsla(0.0, 0.0, 1.0, 0.95)).whitespace_nowrap())
        )
        // Bottom metadata columns: MEMBER / Alex Morgan & SINCE / 10/26
        .child(
            kui_ui::div(ui).absolute().left(pt_mlbl.x).top(pt_mlbl.y)
                .child(kui_ui::text_el(ui, kui::tr(ui, "MEMBER", "持卡会员")).text_size(10.0 * cur_scale).font_medium().text_color(kgpui::hsla(0.0, 0.0, 1.0, 0.62)).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).absolute().left(pt_mval.x).top(pt_mval.y)
                .child(kui_ui::text_el(ui, "Alex Morgan").text_size(13.0 * cur_scale).font_medium().text_color(kgpui::white()).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).absolute().left(pt_slbl.x).top(pt_slbl.y)
                .child(kui_ui::text_el(ui, kui::tr(ui, "SINCE", "加入时间")).text_size(10.0 * cur_scale).font_medium().text_color(kgpui::hsla(0.0, 0.0, 1.0, 0.62)).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).absolute().left(pt_sval.x).top(pt_sval.y)
                .child(kui_ui::text_el(ui, "10/26").text_size(13.0 * cur_scale).font_medium().text_color(kgpui::white()).whitespace_nowrap())
        );

    // Finish switcher strip + Lock angle button
    var finish_strip = kui_ui::div(ui).mt(4.0).flex_row().flex_wrap().items_center().justify_center().gap(6.0);
    for idx in 0..4 {
        let cf = card_finish(idx);
        let sel = idx == s.accent_idx;
        let lbl = kui::tr(ui, cf.name_en, cf.name_zh);
        finish_strip = finish_strip.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(kui_ui::eid_child(base, "finish"), idx))
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .tab_index(0)
                .selected(sel)
                .h(24.0)
                .px_pad(9.0)
                .flex_none()
                .rounded_full()
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if sel { p.line_strong } else { p.line })
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(kui_ui::rgb(cf.c0)))
                .child(
                    kui_ui::text_el(ui, lbl)
                        .text_size(11.5)
                        .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if sel { p.ink } else { p.muted })
                        .whitespace_nowrap()
                )
        );
    }

    let lock_lbl = if s.locked {
        kui::tr(ui, "Angle locked", "角度已锁定")
    } else {
        kui::tr(ui, "Lock angle", "锁定角度")
    };
    finish_strip = finish_strip.child(
        kui_ui::div(ui)
            .id_u64(lock_id)
            .role(kgpui::Role.Button)
            .aria_label(lock_lbl)
            .tab_index(0)
            .selected(s.locked)
            .h(24.0)
            .px_pad(10.0)
            .flex_none()
            .rounded_full()
            .bg(if s.locked { p.chip } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .border_1()
            .border_color(if s.locked { p.line_strong } else { p.line })
            .flex_row()
            .items_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::text_el(ui, lock_lbl)
                    .text_size(11.5)
                    .font_medium()
                    .text_color(if s.locked { p.ink } else { p.muted })
                    .whitespace_nowrap()
            )
    );

    let hint_text = if s.locked {
        kui::tr(
            ui,
            "Angle locked · click card or press Esc to spring back",
            "角度已锁定 · 点击卡片或按 Esc 弹性复位",
        )
    } else {
        kui::tr(
            ui,
            "Move pointer to tilt · click card to lock · tap chip to switch finish",
            "移动指针体验 3D 倾斜 · 点击卡片锁定角度 · 点击芯片切换材质",
        )
    };

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .h_full()
        .px_pad(24.0)
        .py_pad(24.0)
        .bg(if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) })
        .flex_col()
        .items_center()
        .justify_center()
        .child(card_stage)
        .child(finish_strip)
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, hint_text).text_size(12.5).text_color(kui_ui::rgb(0x8f8f8f)).text_center())
        )
}

var g_tilt: TiltLiveState = TiltLiveState {};
var g_tilt_inited: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_tilt_inited {
        g_tilt = live_new();
        g_tilt_inited = true;
    }
    render_showcase(g_tilt, ui)
}
