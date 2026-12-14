// HoloCard — A two-sided 5:7 holographic collectible membership card with 900px 3D perspective,
// pointer-driven tilt & iridescent foil/glitter illumination, and reversible Y-axis flip.
// Source-to-source pure-K port of KUI registry/src/components/holo_card.rs
// and apps/story/src/extra_story/holo_card.rs.

namespace kui_holo_card;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.brand_mark;

let PERSPECTIVE: f32 = 900.0;
let CARD_W: f32 = 290.0;
let CARD_H: f32 = 406.0;
let MAX_TILT_DEG: f32 = 14.0;

// Analytic underdamped spring matching holo_card.rs `Spring`.
struct UnderdampedSpring {
    from: f32 = 0.0,
    target: f32 = 0.0,
    velocity: f32 = 0.0,
    start_secs: f64 = -1.0,
    omega: f32 = 16.0,
    damping: f32 = 0.72,
}

fn spring_new(omega: f32, damping: f32) -> UnderdampedSpring {
    UnderdampedSpring { from: 0.0, target: 0.0, velocity: 0.0, start_secs: -1.0, omega: omega, damping: damping }
}

fn spring_reset(s: UnderdampedSpring&, v: f32) {
    s.from = v;
    s.target = v;
    s.velocity = 0.0;
    s.start_secs = -1.0;
}

fn spring_sample(s: UnderdampedSpring, now: f64) -> f32, f32, bool {
    if s.start_secs < 0.0 {
        return s.target, 0.0, false;
    }
    var t = (now - s.start_secs) as f32;
    if t < 0.0 { t = 0.0; }
    let decay = s.omega * s.damping;
    let freq = s.omega * sqrt(max(0.0001, 1.0 - s.damping * s.damping));
    let a = s.from - s.target;
    let b = (s.velocity + decay * a) / freq;
    let sv = sin(t * freq);
    let cv = cos(t * freq);
    let env = exp(-decay * t);
    let wave = a * cv + b * sv;
    let delta = env * wave;
    let vel = env * (freq * (-a * sv + b * cv) - decay * wave);
    if (abs(delta) < 0.001 && abs(vel) < 0.012) || t > 1.4 {
        return s.target, 0.0, false;
    }
    return s.target + delta, vel, true;
}

fn spring_set(s: UnderdampedSpring&, target: f32, now: f64) {
    if abs(s.target - target) < 0.0001 { return; }
    let pos, vel, _ = spring_sample(s, now);
    s.from = pos;
    s.velocity = vel;
    s.target = target;
    s.start_secs = now;
}

// 3D perspective surface projection in local [0, 1] x [0, 1] card coordinates.
struct HoloSurface {
    w: f32,
    h: f32,
    pad_x: f32,
    pad_y: f32,
    radius: f32,
    sin_y: f32,
    cos_y: f32,
    sin_x: f32,
    cos_x: f32,
    lift: f32,
}

fn holo_surface(w: f32, h: f32, pad_x: f32, pad_y: f32, radius: f32, yaw: f32, pitch: f32, lift: f32) -> HoloSurface {
    HoloSurface {
        w: w,
        h: h,
        pad_x: pad_x,
        pad_y: pad_y,
        radius: radius,
        sin_y: sin(yaw),
        cos_y: cos(yaw),
        sin_x: sin(pitch),
        cos_x: cos(pitch),
        lift: lift,
    }
}

fn project(surf: HoloSurface, u: f32, v: f32) -> kgpui::Point {
    let x = surf.w * (u - 0.5);
    let y = surf.h * (v - 0.5);
    let z = -x * surf.sin_y;
    let depth = y * surf.sin_x + z * surf.cos_x;
    let persp = PERSPECTIVE / max(1.0, PERSPECTIVE - depth);
    kgpui::Point {
        x: surf.pad_x + surf.w * 0.5 + x * surf.cos_y * persp,
        y: surf.pad_y + surf.h * 0.5 + (y * surf.cos_x - z * surf.sin_x) * persp - surf.lift,
    }
}

fn clip_uv(surf: HoloSurface, u_in: f32, v_in: f32) -> f32, f32 {
    let rx = min(0.5, surf.radius / max(1.0, surf.w));
    let ry = min(0.5, surf.radius / max(1.0, surf.h));
    let u = kui_ui::clamp01(u_in);
    let v = kui_ui::clamp01(v_in);
    if rx <= 0.0001 || ry <= 0.0001 { return u, v; }
    let cx = kui_ui::clampf(u, rx, 1.0 - rx);
    let cy = kui_ui::clampf(v, ry, 1.0 - ry);
    let du = (u - cx) / rx;
    let dv = (v - cy) / ry;
    let len = max(1.0, sqrt(du * du + dv * dv));
    return cx + (u - cx) / len, cy + (v - cy) / len;
}

fn trace_card_outline(pb: kui_ui::PathBuilder&, surf: HoloSurface) {
    let rx = min(0.5, surf.radius / max(1.0, surf.w));
    let ry = min(0.5, surf.radius / max(1.0, surf.h));
    let cx: f32[4] = [1.0 - rx, 1.0 - rx, rx, rx];
    let cy: f32[4] = [ry, 1.0 - ry, 1.0 - ry, ry];
    var first = true;
    for ci in 0..4 {
        for step in 0..7 {
            let a = (((ci as f32) - 1.0) + (step as f32) / 6.0) * (PI as f32) * 0.5;
            let pt = project(surf, cx[ci] + cos(a) * rx, cy[ci] + sin(a) * ry);
            if first { pb.move_to(pt); first = false; } else { pb.line_to(pt); }
        }
    }
    pb.close();
}

// Fill the rounded card surface with horizontal/vertical gradient strips clipped to the rounded silhouette.
fn fill_projected_band(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    surf: HoloSurface,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    col: kgpui::Hsla,
) {
    let cu0, cv0 = clip_uv(surf, u0, v0);
    let cu1, cv1 = clip_uv(surf, u1, v0);
    let cu2, cv2 = clip_uv(surf, u1, v1);
    let cu3, cv3 = clip_uv(surf, u0, v1);
    pb.reset();
    pb.move_to(project(surf, cu0, cv0));
    pb.line_to(project(surf, cu1, cv1));
    pb.line_to(project(surf, cu2, cv2));
    pb.line_to(project(surf, cu3, cv3));
    pb.close();
    pb.fill_into(dl, col);
}

// Render the 3D-projected front or back card face + shadow + iridescent foil + 126 glitter flecks + specular gleam.
fn render_holo_canvas(
    ui: kui_ui::Ui&,
    surf: HoloSurface,
    total_w: f32,
    total_h: f32,
    back_visible: bool,
    light_x: f32,
    light_y: f32,
    tilt_x: f32,
    tilt_y: f32,
    sweep: f32,
    reduced_motion: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1. Dynamic perspective drop shadow shifting opposite to tilt
    let sh_dx = -tilt_x * 12.0;
    let sh_dy = 13.0 - tilt_y * 10.0 + surf.lift;
    for si in 0..3 {
        let expand = ((3 - si) as f32) * 5.0;
        let alpha = 0.06 + (si as f32) * 0.04;
        var sh_surf = surf;
        sh_surf.pad_x += sh_dx;
        sh_surf.pad_y += sh_dy;
        sh_surf.w += expand * 2.0;
        sh_surf.h += expand * 2.0;
        sh_surf.pad_x -= expand;
        sh_surf.pad_y -= expand;
        pb.reset();
        trace_card_outline(pb, sh_surf);
        pb.fill_into(dl, kgpui::black().opacity(alpha));
    }

    // 2. Base face fill (exact upstream extra_story/holo_card.rs artwork)
    if !back_visible {
        // Mint-to-sage base (#7adf8f -> #9ab9b1)
        pb.reset();
        trace_card_outline(pb, surf);
        pb.fill_into(dl, kui_ui::rgb(0x88cba0));

        let cols = 10;
        let c_left = kui_ui::rgb(0x7adf8f);
        let c_right = kui_ui::rgb(0x9ab9b1);
        for ci in 0..cols {
            let u0 = (ci as f32) / cols;
            let u1 = ((ci + 1) as f32) / cols;
            let col = kui_ui::mix_color(c_left, c_right, (u0 + u1) * 0.5);
            fill_projected_band(dl, pb, surf, u0, 0.0, u1, 0.72, col);
        }

        // Diagonal magenta iridescent wash (#e270dc, 0.34 -> 0.78)
        let mag = kui_ui::rgb(0xe270dc);
        let diag_steps = 8;
        for di in 0..diag_steps {
            let t = (di as f32) / (diag_steps - 1);
            let u0 = 0.18 + t * 0.62;
            let u1 = min(1.0, u0 + 0.24);
            let a = kui_ui::clamp01((t - 0.12) / 0.88) * 0.52;
            if a > 0.01 {
                fill_projected_band(dl, pb, surf, u0, 0.06 + t * 0.12, u1, 0.68, mag.opacity(a));
            }
        }

        // Dark bottom vignette (#111111 @ 0.0 at v=0.35 -> #101011 @ 1.0 at v=0.67..1.0)
        let dark_base = kui_ui::rgb(0x101011);
        let v_steps = 12;
        for vi in 0..v_steps {
            let v0 = 0.34 + ((vi as f32) / v_steps) * 0.66;
            let v1 = 0.34 + (((vi + 1) as f32) / v_steps) * 0.66;
            let vm = (v0 + v1) * 0.5;
            let a = kui_ui::clamp01((vm - 0.35) / 0.32);
            fill_projected_band(dl, pb, surf, 0.0, v0, 1.0, v1, dark_base.opacity(a));
        }

        // "Pro" pill capsule (top-right: centered around (250.5, 32) on 290x406)
        pb.reset();
        for pi in 0..24 {
            let ang = ((pi as f32) / 24.0) * TAU;
            let cx = if cos(ang) >= 0.0 { 259.5 } else { 241.5 };
            let pt = project(surf, (cx + cos(ang) * 10.5) / CARD_W, (32.0 + sin(ang) * 10.5) / CARD_H);
            if pi == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0xf6f4f7).opacity(0.92));

        // Subtle horizontal divider rule at y = 335 / 406
        pb.reset();
        pb.move_to(project(surf, 20.0 / CARD_W, 334.5 / CARD_H));
        pb.line_to(project(surf, 270.0 / CARD_W, 334.5 / CARD_H));
        pb.line_to(project(surf, 270.0 / CARD_W, 335.8 / CARD_H));
        pb.line_to(project(surf, 20.0 / CARD_W, 335.8 / CARD_H));
        pb.close();
        pb.fill_into(dl, kgpui::white().opacity(0.15));
    } else {
        // Back face: deep obsidian (#141414 -> #0e0f10) + subtle sage tint (#52704f @ 0.10)
        pb.reset();
        trace_card_outline(pb, surf);
        pb.fill_into(dl, kui_ui::rgb(0x111213));

        let g_steps = 8;
        for gi in 0..g_steps {
            let v0 = (gi as f32) / g_steps;
            let v1 = ((gi + 1) as f32) / g_steps;
            let t = (v0 + v1) * 0.5;
            let a = max(0.0, 1.0 - t / 0.65) * 0.14;
            if a > 0.005 {
                fill_projected_band(dl, pb, surf, 0.0, v0, 1.0, v1, kui_ui::rgb(0x52704f).opacity(a));
            }
        }
    }

    // 3. Holographic Illumination: rainbow foil bands + 126 glitter flecks + 7 concentric specular ovals
    let shine = min(1.0, 0.35 + 0.44 * (abs(light_x) + abs(light_y)) + sweep * 0.45);
    let cx = kui_ui::clamp01(0.5 + light_x * 0.48 + sweep * tilt_x * 0.14);
    let cy = kui_ui::clamp01(0.5 + light_y * 0.48);

    // Iridescent rainbow foil wash across card
    let hue_raw = 0.78 + light_x * 0.22 + light_y * 0.16 + sweep * 0.33;
    let hue = hue_raw - floor(hue_raw);
    let foil_bands = 10;
    for fi in 0..foil_bands {
        let f0 = (fi as f32) / foil_bands;
        let f1 = ((fi + 1) as f32) / foil_bands;
        let fm = (f0 + f1) * 0.5;
        let h_band = (hue + fm * 0.48) - floor(hue + fm * 0.48);
        let col = kui_ui::hsla(h_band, 0.64, 0.76, (0.14 + 0.10 * fm) * shine);
        fill_projected_band(dl, pb, surf, f0, 0.0, f1, 1.0, col);
    }

    // 126 holographic diamond glitter flecks near light center (cx, cy)
    if !reduced_motion {
        let fl_col = kgpui::white().opacity(shine * 0.42);
        for i in 0..126 {
            let u = (((i * 69 + 17) % 131) as f32) / 131.0 - tilt_x * 0.02;
            let v = (((i * 41 + 39) % 137) as f32) / 137.0 - tilt_y * 0.02;
            let dist = sqrt((u - cx) * (u - cx) + (v - cy) * (v - cy));
            if dist < 0.33 && u > 0.025 && u < 0.975 && v > 0.025 && v < 0.975 {
                let ctr = project(surf, u, v);
                let rad = (1.0 - dist / 0.33) * (0.75 + ((i % 3) as f32) * 0.28);
                pb.reset();
                pb.move_to(kgpui::Point { x: ctr.x - rad, y: ctr.y });
                pb.line_to(kgpui::Point { x: ctr.x, y: ctr.y - rad });
                pb.line_to(kgpui::Point { x: ctr.x + rad, y: ctr.y });
                pb.line_to(kgpui::Point { x: ctr.x, y: ctr.y + rad });
                pb.close();
                pb.fill_into(dl, fl_col);
            }
        }
    }

    // 7 concentric specular gleam ovals clipped to the rounded card face
    let gleam_col = kgpui::white().opacity(shine * 0.024);
    for gi in 0..7 {
        let ring = (7 - gi) as f32;
        let rad = ring * 0.076;
        pb.reset();
        for j in 0..24 {
            let ang = ((j as f32) / 24.0) * TAU;
            let cu, cv = clip_uv(surf, cx + rad * cos(ang), cy + rad * sin(ang) * 0.78);
            let pt = project(surf, cu, cv);
            if j == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.close();
        pb.fill_into(dl, gleam_col);
    }

    // Crisp rim outline on projected card edge
    pb.reset();
    trace_card_outline(pb, surf);
    pb.stroke_into(dl, 1.0, kgpui::white().opacity(0.18 + shine * 0.20), true);

    kui_ui::canvas_el(ui, total_w, total_h, dl.vertices)
}

struct State {
    id_str: const u8[:],
    flipped: bool = false,
    turn: UnderdampedSpring = UnderdampedSpring {},
    tilt_x: UnderdampedSpring = UnderdampedSpring {},
    tilt_y: UnderdampedSpring = UnderdampedSpring {},
    light_x: kui_ui::Slide = kui_ui::Slide {},
    light_y: kui_ui::Slide = kui_ui::Slide {},
    lift: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "membership-card") -> State {
    State {
        id_str: id,
        flipped: false,
        turn: spring_new(16.0, 0.72),
        tilt_x: spring_new(22.0, 0.76),
        tilt_y: spring_new(22.0, 0.76),
        light_x: kui_ui::slide_new(0.0),
        light_y: kui_ui::slide_new(0.0),
        lift: kui_ui::slide_snappy(0.0),
    }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let radius = kui::surface_radius();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(st.id_str);
    let card_eid = kui_ui::eid_child(base, "card");

    let pad_x: f32 = 34.0;
    let pad_y: f32 = 28.0;
    let max_h = max(320.0, ui.viewport_h - 68.0);
    let scale = min(1.0, min((ui.viewport_w - 84.0) / CARD_W, max_h / CARD_H));
    let w_px = CARD_W * scale;
    let h_px = CARD_H * scale;
    let total_w = w_px + pad_x * 2.0;
    let total_h = h_px + pad_y * 2.0;

    // Click or Space/Enter flips 180 deg around Y-axis in the direction of click side
    let b = ui.bounds_of(card_eid);
    let clicked = ui.was_clicked(card_eid) || (ui.is_focused(card_eid) && (ui.key_pressed_named("enter") || ui.key_pressed_named("space")));
    if clicked {
        st.flipped = !st.flipped;
        var dir: f32 = 1.0;
        if b.size.width > 1.0 && ui.mouse_pos.x < b.origin.x + b.size.width * 0.5 {
            dir = -1.0;
        }
        let next_turn = st.turn.target + dir * (PI as f32);
        if ui.reduced_motion {
            st.turn.spring_reset(next_turn);
        } else {
            st.turn.spring_set(next_turn, now);
        }
        ui.request_animation_frame();
    }

    // Real-time pointer tracking over the card box
    let inside = b.size.width > 1.0 && b.size.height > 1.0
        && ui.mouse_pos.x >= b.origin.x && ui.mouse_pos.x <= b.origin.x + b.size.width
        && ui.mouse_pos.y >= b.origin.y && ui.mouse_pos.y <= b.origin.y + b.size.height;
    if inside && !ui.reduced_motion {
        let nx = kui_ui::clampf(2.0 * (ui.mouse_pos.x - (b.origin.x + b.size.width * 0.5)) / b.size.width, -1.0, 1.0);
        let ny = kui_ui::clampf(2.0 * (ui.mouse_pos.y - (b.origin.y + b.size.height * 0.5)) / b.size.height, -1.0, 1.0);
        st.tilt_x.spring_set(nx, now);
        st.tilt_y.spring_set(ny, now);
        st.light_x.duration(nx, 0.44, ui.reduced_motion);
        st.light_y.duration(ny, 0.44, ui.reduced_motion);
        st.lift.set(1.0, ui.reduced_motion);
    } else {
        st.tilt_x.spring_set(0.0, now);
        st.tilt_y.spring_set(0.0, now);
        st.light_x.duration(0.0, 0.44, ui.reduced_motion);
        st.light_y.duration(0.0, 0.44, ui.reduced_motion);
        st.lift.set(0.0, ui.reduced_motion);
    }

    let angle, _, spin_act = spring_sample(st.turn, now);
    let tx_raw, _, tx_act = spring_sample(st.tilt_x, now);
    let ty_raw, _, ty_act = spring_sample(st.tilt_y, now);
    let lx_raw, lx_act = st.light_x.value(ui.reduced_motion);
    let ly_raw, ly_act = st.light_y.value(ui.reduced_motion);
    let lift_raw, lift_act = st.lift.value(ui.reduced_motion);
    if !ui.reduced_motion && (spin_act || tx_act || ty_act || lx_act || ly_act || lift_act) {
        ui.request_animation_frame();
    }

    let tx = if ui.reduced_motion { 0.0 } else { tx_raw };
    let ty = if ui.reduced_motion { 0.0 } else { ty_raw };
    let lx = if ui.reduced_motion { 0.0 } else { lx_raw };
    let ly = if ui.reduced_motion { 0.0 } else { ly_raw };
    let lift = if ui.reduced_motion { 0.0 } else { 4.0 * lift_raw };
    let turn = if ui.reduced_motion { 0.0 } else { angle };

    let raw_yaw = turn + radians(tx * MAX_TILT_DEG);
    let pitch = radians(-ty * MAX_TILT_DEG);
    let back_visible = if ui.reduced_motion { st.flipped } else { cos(raw_yaw) < 0.0 };
    let yaw = if back_visible && !ui.reduced_motion { raw_yaw - (PI as f32) } else { raw_yaw };
    let sweep = if ui.reduced_motion { 0.0 } else { abs(sin(angle)) };

    let surf = holo_surface(w_px, h_px, pad_x, pad_y, radius, yaw, pitch, lift);
    let face_canvas = render_holo_canvas(ui, surf, total_w, total_h, back_visible, lx, ly, tx, ty, sweep, ui.reduced_motion);

    // Projected content layer scaled with cos(yaw) foreshortening (hidden when nearly edge-on)
    let face_vis = kui_ui::clamp01((abs(cos(yaw)) - 0.14) / 0.36);

    let aria = if back_visible {
        kui::tr(ui, "KUI member since March 2023", "KUI 创始成员，2023 年 3 月加入")
    } else {
        kui::tr(
            ui,
            "Leon Zhu, design lead. Member since 2023. Shipped 148 projects.",
            "Leon Zhu，设计负责人。2023 年加入，已交付 148 个项目。",
        )
    };

    var root = kui_ui::div(ui)
        .id_u64(card_eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .relative()
        .w(total_w)
        .h(total_h)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(face_canvas),
        );

    if face_vis > 0.02 {
        if !back_visible {
            let p_mark = project(surf, 20.0 / CARD_W, 20.0 / CARD_H);
            let p_pro = project(surf, 236.0 / CARD_W, 22.0 / CARD_H);
            let p_name = project(surf, 20.0 / CARD_W, 266.0 / CARD_H);
            let p_role = project(surf, 20.0 / CARD_W, 301.0 / CARD_H);
            let p_m1 = project(surf, 20.0 / CARD_W, 348.0 / CARD_H);
            let p_m2 = project(surf, 151.0 / CARD_W, 348.0 / CARD_H);

            root = root
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_mark.x)
                        .top(p_mark.y)
                        .opacity(face_vis)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 24.0 * scale, kgpui::white())),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_pro.x)
                        .top(p_pro.y)
                        .w(30.0 * scale)
                        .h(20.0 * scale)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, "Pro")
                                .text_size(11.0 * scale)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(kui_ui::rgb(0x202020)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_name.x)
                        .top(p_name.y)
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, "Leon Zhu")
                                .text_size(28.0 * scale)
                                .line_height(32.0 * scale)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(kgpui::white()),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_role.x)
                        .top(p_role.y)
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Design lead", "设计负责人"))
                                .text_size(14.0 * scale)
                                .line_height(19.0 * scale)
                                .whitespace_nowrap()
                                .text_color(kui_ui::rgb(0xc1c1c1)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_m1.x)
                        .top(p_m1.y)
                        .flex_col()
                        .gap(2.0)
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Member since", "加入时间"))
                                .text_size(12.0 * scale)
                                .whitespace_nowrap()
                                .text_color(kui_ui::rgb(0xa3a3a3)),
                        )
                        .child(
                            kui_ui::text_el(ui, "2023")
                                .text_size(14.0 * scale)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(kgpui::white()),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_m2.x)
                        .top(p_m2.y)
                        .flex_col()
                        .gap(2.0)
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Shipped", "已交付"))
                                .text_size(12.0 * scale)
                                .whitespace_nowrap()
                                .text_color(kui_ui::rgb(0xa3a3a3)),
                        )
                        .child(
                            kui_ui::text_el(ui, "148")
                                .text_size(14.0 * scale)
                                .font_medium()
                                .whitespace_nowrap()
                                .text_color(kgpui::white()),
                        ),
                );
        } else {
            // Back face projected content: centered 72px Kense mark, "KUI Pro", founding member, URL
            let p_mark = project(surf, 109.0 / CARD_W, 126.0 / CARD_H);
            let p_title = project(surf, 0.5, 221.0 / CARD_H);
            let p_sub = project(surf, 0.5, 260.0 / CARD_H);
            let p_url = project(surf, 0.5, 369.0 / CARD_H);
            let band_w = max(120.0, w_px * abs(cos(yaw)) * 0.88);

            root = root
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_mark.x)
                        .top(p_mark.y)
                        .opacity(face_vis)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 72.0 * scale, kgpui::white())),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_title.x - band_w * 0.5)
                        .top(p_title.y)
                        .w(band_w)
                        .flex_row()
                        .justify_center()
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, "KUI Pro")
                                .text_size(28.0 * scale)
                                .line_height(32.0 * scale)
                                .font_medium()
                                .text_center()
                                .whitespace_nowrap()
                                .text_color(kgpui::white()),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_sub.x - band_w * 0.5)
                        .top(p_sub.y)
                        .w(band_w)
                        .flex_row()
                        .justify_center()
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Founding member, March 2023", "创始成员 · 2023 年 3 月"))
                                .text_size(14.0 * scale)
                                .text_center()
                                .whitespace_nowrap()
                                .text_color(kui_ui::rgb(0xbdbac3)),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(p_url.x - band_w * 0.5)
                        .top(p_url.y)
                        .w(band_w)
                        .flex_row()
                        .justify_center()
                        .opacity(face_vis)
                        .child(
                            kui_ui::text_el(ui, "kense-labs.github.io/kui")
                                .text_size(12.0 * scale)
                                .text_center()
                                .whitespace_nowrap()
                                .text_color(kui_ui::rgb(0xaca9b4)),
                        ),
                );
        }
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid_turn = kui_ui::eid_hash("demo:holo_card:turn");
    let sid_tx = kui_ui::eid_hash("demo:holo_card:tx");
    let sid_ty = kui_ui::eid_hash("demo:holo_card:ty");
    let sid_light = kui_ui::eid_hash("demo:holo_card:light");
    var st = new("membership-card");
    {
        let r .= ui.state_of(sid_turn);
        if r.initialized {
            st.flipped = r.bool_val;
            st.turn.from = r.float_val;
            st.turn.target = r.float_val2;
            st.turn.velocity = r.scroll_x;
            st.turn.start_secs = r.clock.start_secs;
            st.lift = r.hover_slide;
        }
    }
    {
        let rx .= ui.state_of(sid_tx);
        if rx.initialized {
            st.tilt_x.from = rx.float_val;
            st.tilt_x.target = rx.float_val2;
            st.tilt_x.velocity = rx.scroll_x;
            st.tilt_x.start_secs = rx.clock.start_secs;
        }
    }
    {
        let ry .= ui.state_of(sid_ty);
        if ry.initialized {
            st.tilt_y.from = ry.float_val;
            st.tilt_y.target = ry.float_val2;
            st.tilt_y.velocity = ry.scroll_x;
            st.tilt_y.start_secs = ry.clock.start_secs;
        }
    }
    {
        let rl .= ui.state_of(sid_light);
        if rl.initialized {
            st.light_x = rl.primary_slide;
            st.light_y = rl.secondary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid_turn);
        r.initialized = true;
        r.bool_val = st.flipped;
        r.float_val = st.turn.from;
        r.float_val2 = st.turn.target;
        r.scroll_x = st.turn.velocity;
        r.clock.start_secs = st.turn.start_secs;
        r.hover_slide = st.lift;
    }
    {
        let rx .= ui.state_of(sid_tx);
        rx.initialized = true;
        rx.float_val = st.tilt_x.from;
        rx.float_val2 = st.tilt_x.target;
        rx.scroll_x = st.tilt_x.velocity;
        rx.clock.start_secs = st.tilt_x.start_secs;
    }
    {
        let ry .= ui.state_of(sid_ty);
        ry.initialized = true;
        ry.float_val = st.tilt_y.from;
        ry.float_val2 = st.tilt_y.target;
        ry.scroll_x = st.tilt_y.velocity;
        ry.clock.start_secs = st.tilt_y.start_secs;
    }
    {
        let rl .= ui.state_of(sid_light);
        rl.initialized = true;
        rl.primary_slide = st.light_x;
        rl.secondary_slide = st.light_y;
    }
    el
}
