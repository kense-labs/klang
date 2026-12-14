// GradientFloor — Blurred two-layer morphing color gradient anchored to the bottom edge.
// Source-to-source pure-K port of KUI registry/src/components/gradient_floor.rs
// and apps/story/src/extra_story/pro_screens.rs.

namespace kui_gradient_floor;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;

let INV_SQRT3: f32 = 0.57735026;

struct Drift4 {
    dx: f32,
    dy: f32,
    sx: f32,
    sy: f32,
}

// Smooth C-infinity trigonometric interpolation passing through p0 at t=0,
// p33 at t=1/3, and p66 at t=2/3 without velocity dead-stops.
fn smooth_three_phase_scalar(t: f32, y0: f32, y1: f32, y2: f32) -> f32 {
    let ang = t * TAU;
    let a0 = (y0 + y1 + y2) / 3.0;
    let a1 = y0 - a0;
    let b1 = (y1 - y2) * INV_SQRT3;
    a0 + a1 * cos(ang) + b1 * sin(ang)
}

fn smooth_three_phase(t: f32, p33: Drift4, p66: Drift4) -> Drift4 {
    Drift4 {
        dx: smooth_three_phase_scalar(t, 0.0, p33.dx, p66.dx),
        dy: smooth_three_phase_scalar(t, 0.0, p33.dy, p66.dy),
        sx: smooth_three_phase_scalar(t, 1.0, p33.sx, p66.sx),
        sy: smooth_three_phase_scalar(t, 1.0, p33.sy, p66.sy),
    }
}

// Evaluate crest Y in Layer-0 SVG coordinates (0..3447.1 x 0..1514.1) for a given svg_x.
fn crest_y_layer0(svg_x: f32, crests: f32[5]) -> f32, bool {
    if svg_x < 291.3 || svg_x > 3155.8 {
        return 1514.1, false;
    }
    let y_a = crests[0];
    let y_b = crests[1];
    let y_c = crests[2];
    let y_d = crests[3];
    let y_e = crests[4];
    var y: f32 = y_a;
    if svg_x <= 926.8 {
        let u = kui_ui::clamp01((svg_x - 291.3) / (926.8 - 291.3));
        let inv = 1.0 - u;
        y = inv * inv * inv * y_b
            + 3.0 * inv * inv * u * (y_b + 6.0)
            + 3.0 * inv * u * u * y_a
            + u * u * u * y_a;
    } else if svg_x <= 1230.8 {
        y = y_a;
    } else if svg_x <= 1510.8 {
        let u = (svg_x - 1230.8) / (1510.8 - 1230.8);
        y = y_a + (y_e - y_a) * u;
    } else if svg_x <= 1898.8 {
        y = y_e;
    } else if svg_x <= 2189.3 {
        let u = (svg_x - 1898.8) / (2189.3 - 1898.8);
        y = y_e + (y_d - y_e) * u;
    } else if svg_x <= 2493.8 {
        y = y_d;
    } else {
        let u = (svg_x - 2493.8) / (3155.8 - 2493.8);
        y = y_d + (y_c - y_d) * u;
    }
    return y, true;
}

fn sample_grad(svg_y: f32, c0: kgpui::Hsla, c1: kgpui::Hsla, c2: kgpui::Hsla) -> kgpui::Hsla {
    let g = kui_ui::clamp01((svg_y - 423.3) / (894.3 - 423.3));
    if g <= 0.302885 {
        return kui_ui::mix_color(c0, c1, g / 0.302885);
    }
    if g <= 0.673077 {
        return kui_ui::mix_color(c1, c2, (g - 0.302885) / (0.673077 - 0.302885));
    }
    c2
}

struct GradientFloor {
    id_str: const u8[:] = "gradient-floor",
    colors: kgpui::Hsla[3] = [kgpui::Hsla { .. }, kgpui::Hsla { .. }, kgpui::Hsla { .. }],
    speed: f32 = 3.0,
    paused: bool = false,
    has_bg: bool = false,
    background: kgpui::Hsla = kgpui::Hsla { .. },
    height: f32 = 360.0,
    radius: f32 = 20.0,
    started_secs: f64 = 0.0,
}

fn new(id: const u8[:] = "gradient-floor-preview") -> GradientFloor {
    GradientFloor {
        id_str: id,
        colors: [kui_ui::rgb(0xff7700), kui_ui::rgb(0xff0055), kui_ui::rgb(0x0073ff)],
        speed: 3.0,
        paused: false,
        has_bg: false,
        background: kgpui::transparent_black(),
        height: 360.0,
        radius: 20.0,
        started_secs: kui_ui::now_secs(),
    }
}

fn render(st: GradientFloor&, ui: kui_ui::Ui&) -> kui_ui::El {
    let theme = kui::theme_global();
    let dark = theme.mode == kui::ThemeMode.Dark;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let bg = if st.has_bg {
        st.background
    } else if dark {
        kui_ui::rgb(0x111113)
    } else {
        kui_ui::rgb(0xfafafa)
    };

    let animate = !reduced && !st.paused && st.speed > 0.001;
    let now = kui_ui::now_secs();
    var phase: f32 = -1.0;
    if animate {
        let elapsed = max(0.0, (now - st.started_secs) as f32) / st.speed;
        phase = elapsed - floor(elapsed);
        ui.request_animation_frame();
    }

    var crests: f32[5] = [583.4, 389.3, 456.3, 587.8, 318.8];
    var drift_c = Drift4 { dx: 0.0, dy: 0.0, sx: 1.0, sy: 1.0 };
    var drift_l = Drift4 { dx: 0.0, dy: 0.0, sx: 1.0, sy: 1.0 };
    if phase >= 0.0 {
        let shifted = (phase + 0.55) - floor(phase + 0.55);
        let a = shifted * TAU;
        crests = [
            565.65 + 79.55 * sin(a - 0.52),
            291.70 + 109.60 * sin(a + 2.25),
            361.45 + 109.85 * sin(a - 1.38),
            565.40 + 79.60 * sin(a + 3.10),
            429.30 + 109.50 * sin(a + 1.18),
        ];
        drift_c = smooth_three_phase(
            shifted,
            Drift4 { dx: -120.0, dy: -20.0, sx: 1.05, sy: 1.08 },
            Drift4 { dx: 100.0, dy: 12.0, sx: 0.98, sy: 0.96 },
        );
        drift_l = smooth_three_phase(
            shifted,
            Drift4 { dx: -100.0, dy: -10.0, sx: 1.03, sy: 1.00 },
            Drift4 { dx: 85.0, dy: 10.0, sx: 0.98, sy: 0.94 },
        );
    }

    let c0 = st.colors[0]; // #FF7700 amber crest
    let c1 = st.colors[1]; // #FF0055 magenta mid
    let c2 = st.colors[2]; // #0073FF electric blue base

    let bw = max(320.0, ui.viewport_w - 48.0);
    let bh = st.height;
    let aspect = kui_ui::clampf(bh / bw, 0.18, 2.50);
    let cont_w: f32 = 2200.0;
    let cont_h = cont_w * aspect;
    let c_left: f32 = -581.3;
    let c_top = cont_h - 738.3;
    let c_ox = c_left + 3447.1 * 0.5;
    let c_oy = c_top + 1514.1 * 0.7;

    let l_left: f32 = -310.5;
    let l_top = cont_h - 523.5;
    let l_ox = l_left + 2904.96 * 0.5;
    let l_oy = l_top + 1275.97 * 0.7;
    let l_scale: f32 = 3447.1 / 2904.96;

    // Sample 7 analytical Gaussian glow plumes along the exact Layer-0 color crest and Layer-1 highlight crest
    // for silk-smooth zero-banding Gaussian blur matching rasterize_floor_frame's 145px / 122px blur sigmas.
    var root = kui_ui::div(ui)
        .id(st.id_str)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Gradient floor", "渐变底部光效"))
        .relative()
        .w_full()
        .h(bh)
        .rounded(st.radius)
        .overflow_hidden()
        .bg(bg)
        .cursor_pointer();

    // Deep bottom blue floor ribbon anchored to bottom edge
    root = root.child(
        kui_ui::div(ui)
            .absolute()
            .left(-bw * 0.15)
            .top(bh * 0.42)
            .child(kui_ui::radial_glow_el(ui, bw * 1.30, bh * 1.05, c2.opacity(if dark { 0.85 } else { 0.72 })))
    );

    // 7 morphing Layer-0 crest plumes (amber -> magenta -> blue gradient along each crest peak)
    let u_pts: f32[7] = [0.08, 0.22, 0.36, 0.50, 0.64, 0.78, 0.92];
    for i in 0..7 {
        let u = u_pts[i];
        let cx_world = u * cont_w;
        let lx0 = c_ox + (cx_world - drift_c.dx - c_ox) / drift_c.sx - c_left;
        let ty0, ok0 = crest_y_layer0(lx0, crests);
        if ok0 {
            let cy_world = c_oy + (ty0 + c_top - c_oy) * drift_c.sy + drift_c.dy;
            let v_crest = kui_ui::clampf(cy_world / max(1.0, cont_h), 0.15, 0.92);
            let px_x = u * bw;
            let px_y = v_crest * bh;

            // Warm top crest bloom (#FF7700)
            let gw0 = bw * 0.44;
            let gh0 = bh * 0.76;
            root = root.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(px_x - gw0 * 0.5)
                    .top(px_y - gh0 * 0.32)
                    .child(kui_ui::radial_glow_el(ui, gw0, gh0, c0.opacity(if dark { 0.56 } else { 0.48 })))
            );

            // Vivid magenta mid-crest bloom (#FF0055)
            let gw1 = bw * 0.48;
            let gh1 = bh * 0.82;
            let mid_c = sample_grad(ty0 + 180.0, c0, c1, c2);
            root = root.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(px_x - gw1 * 0.5)
                    .top(px_y + bh * 0.12 - gh1 * 0.35)
                    .child(kui_ui::radial_glow_el(ui, gw1, gh1, mid_c.opacity(if dark { 0.64 } else { 0.56 })))
            );
        }

        // Layer-1 plus-lighter white highlight crest
        let lx1 = (l_ox + (cx_world - drift_l.dx - l_ox) / drift_l.sx - l_left) * l_scale;
        let ty1, ok1 = crest_y_layer0(lx1, crests);
        if ok1 {
            let cy_l = l_oy + (ty1 / l_scale + l_top - l_oy) * drift_l.sy + drift_l.dy;
            let v_l = kui_ui::clampf(cy_l / max(1.0, cont_h), 0.38, 0.96);
            let lx = u * bw;
            let ly = v_l * bh;
            let lw = bw * 0.36;
            let lh = bh * 0.54;
            root = root.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(lx - lw * 0.5)
                    .top(ly - lh * 0.25)
                    .child(kui_ui::radial_glow_el(ui, lw, lh, kgpui::white().opacity(if dark { 0.30 } else { 0.44 })))
            );
        }
    }

    // Bright bottom horizon sheen matching the additive white light crest at y -> bottom
    root = root.child(
        kui_ui::div(ui)
            .absolute()
            .left(bw * 0.05)
            .top(bh * 0.66)
            .child(kui_ui::radial_glow_el(ui, bw * 0.90, bh * 0.58, kgpui::white().opacity(if dark { 0.34 } else { 0.52 })))
    );

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let border = if dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.08)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.07)
    };
    let sid = kui_ui::eid_hash("demo:gradient-floor");
    let floor_id = kui_ui::eid_hash("gradient-floor-preview");

    var floor = new("gradient-floor-preview");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            floor.paused = r.bool_val;
            floor.started_secs = r.clock.start_secs;
        } else {
            floor.started_secs = kui_ui::now_secs();
        }
    }
    if ui.was_clicked(floor_id) {
        floor.paused = !floor.paused;
    }

    let floor_el = floor.render(ui);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = floor.paused;
        r.clock.start_secs = floor.started_secs;
    }

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .px_pad(24.0)
        .py_pad(24.0)
        .bg(if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) })
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(360.0)
                .rounded(20.0)
                .overflow_hidden()
                .border_1()
                .border_color(border)
                .child(floor_el)
        )
}
