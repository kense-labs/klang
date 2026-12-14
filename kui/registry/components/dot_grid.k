// DotGrid — Interactive pointer-reactive dot field with click ripples and density selector.
// Source-to-source pure-K port of KUI `components/dot_grid.rs` and `extra_story/dot_grid.rs`.

namespace kui_dot_grid;

import std;
import math;
import kgpui;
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

let RIPPLE_SPEED: f32 = 620.0;
let RIPPLE_DURATION: f32 = 1.5;

struct DotGridOptions {
    gap: f32 = 22.0,
    dot_size: f32 = 1.4,
    radius: f32 = 150.0,
    strength: f32 = 16.0,
    edge_fade: bool = true,
    ripple: bool = true,
}

fn default_options() -> DotGridOptions {
    DotGridOptions {
        gap: 22.0,
        dot_size: 1.4,
        radius: 150.0,
        strength: 16.0,
        edge_fade: true,
        ripple: true,
    }
}

struct State {
    id_str: const u8[:],
    options: DotGridOptions = DotGridOptions {},
    selected_density: i64 = 1,
    width: f32 = 528.0,
    height: f32 = 420.0,
}

fn new(id: const u8[:] = "kui-dot-grid") -> State {
    State {
        id_str: id,
        options: default_options(),
        selected_density: 1,
        width: 528.0,
        height: 420.0,
    }
}

fn gap_for_density(idx: i64) -> f32 {
    if idx == 0 { return 14.0; }
    if idx == 2 { return 32.0; }
    22.0
}

fn density_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Dense", "紧密"); }
    if idx == 2 { return kui::tr(ui, "Loose", "疏朗"); }
    kui::tr(ui, "Default", "默认")
}

fn render_dot_canvas(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    opts: DotGridOptions,
    ptr_x: f32,
    ptr_y: f32,
    ptr_blend: f32,
    r0_active: bool,
    r0_x: f32,
    r0_y: f32,
    r0_age: f32,
    r1_active: bool,
    r1_x: f32,
    r1_y: f32,
    r1_age: f32,
    p: kui::Paint,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let gap = kui_ui::clampf(opts.gap, 10.0, 64.0);
    let cols = ((w - gap * 0.5) / gap) as i64;
    let rows = ((h - gap * 0.5) / gap) as i64;
    let pad_x = (w - (cols - 1) as f32 * gap) * 0.5;
    let pad_y = (h - (rows - 1) as f32 * gap) * 0.5;
    let inv_r = 1.0 / kui_ui::clampf(opts.radius, 24.0, 400.0);
    let pi: f32 = 3.14159265;

    for row in 0..rows {
        let by = pad_y + (row as f32) * gap;
        let fy = if opts.edge_fade { sin(pi * kui_ui::clamp01(by / h)) } else { 1.0 };
        for col in 0..cols {
            let bx = pad_x + (col as f32) * gap;
            let fx = if opts.edge_fade { sin(pi * kui_ui::clamp01(bx / w)) } else { 1.0 };
            let edge = if opts.edge_fade { 0.38 + fx * fy * 0.62 } else { 1.0 };

            var dx: f32 = 0.0;
            var dy: f32 = 0.0;
            var boost: f32 = 0.0;

            if ptr_blend > 0.002 {
                let vx = bx - ptr_x;
                let vy = by - ptr_y;
                let dist = sqrt(vx * vx + vy * vy);
                if dist < opts.radius && dist > 0.001 {
                    let u = dist * inv_r;
                    let one_m = 1.0 - u;
                    let mag = one_m * one_m * u * 6.75 * opts.strength * ptr_blend;
                    dx += (vx / dist) * mag;
                    dy += (vy / dist) * mag;
                    let glow = one_m * one_m * ptr_blend;
                    if glow > boost { boost = glow; }
                }
            }

            if opts.ripple && r0_active && r0_age >= 0.0 && r0_age < RIPPLE_DURATION {
                let rx = bx - r0_x;
                let ry = by - r0_y;
                let rdist = sqrt(rx * rx + ry * ry);
                let front = r0_age * RIPPLE_SPEED;
                let band = rdist - front;
                if band > -96.0 && band < 96.0 && rdist > 0.001 {
                    let env = exp(-(band * band) / 1150.0) * (1.0 - r0_age / RIPPLE_DURATION);
                    let wave = sin(band * 0.11) * env * 13.5;
                    dx += (rx / rdist) * wave;
                    dy += (ry / rdist) * wave;
                    let rg = env * 0.9;
                    if rg > boost { boost = rg; }
                }
            }

            if opts.ripple && r1_active && r1_age >= 0.0 && r1_age < RIPPLE_DURATION {
                let rx = bx - r1_x;
                let ry = by - r1_y;
                let rdist = sqrt(rx * rx + ry * ry);
                let front = r1_age * RIPPLE_SPEED;
                let band = rdist - front;
                if band > -96.0 && band < 96.0 && rdist > 0.001 {
                    let env = exp(-(band * band) / 1150.0) * (1.0 - r1_age / RIPPLE_DURATION);
                    let wave = sin(band * 0.11) * env * 13.5;
                    dx += (rx / rdist) * wave;
                    dy += (ry / rdist) * wave;
                    let rg = env * 0.9;
                    if rg > boost { boost = rg; }
                }
            }

            let dot_r = opts.dot_size * (1.0 + boost * 0.65);
            let base_col = kui_ui::mix_color(p.faint, p.ink, kui_ui::clamp01(boost * 0.85));
            let alpha = kui_ui::clamp01(edge * (0.58 + boost * 0.42));
            let col_final = base_col.opacity(alpha);
            pb.reset();
            pb.add_circle(bx + dx, by + dy, dot_r, 8);
            pb.fill_into(dl, col_final);
        }
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(st.id_str);
    let sid_rip = kui_ui::eid_child(sid, "rip2");
    let field_eid = kui_ui::eid_child(sid, "field");
    let dens_base = kui_ui::eid_child(sid, "dens");

    let narrow = ui.viewport_w < 480.0;
    let margin_x: f32 = if narrow { 48.0 } else { 88.0 };
    let frame_w = kui_ui::clampf(ui.viewport_w - margin_x, 280.0, 528.0);
    let frame_h: f32 = if narrow { 380.0 } else { 420.0 };
    st.width = frame_w;
    st.height = frame_h;

    var clicked_density: i64 = -1;
    for di in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(dens_base, di)) {
            clicked_density = di;
        }
    }

    let hovered = ui.is_hovered(field_eid);
    let clicked_field = ui.was_clicked(field_eid) && clicked_density < 0;
    let fb = ui.bounds_of(field_eid);
    let local_x = if fb.size.width > 1.0 { ui.mouse_pos.x - fb.origin.x } else { frame_w * 0.5 };
    let local_y = if fb.size.height > 1.0 { ui.mouse_pos.y - fb.origin.y } else { frame_h * 0.5 };

    var ptr_x: f32 = frame_w * 0.5;
    var ptr_y: f32 = frame_h * 0.5;
    var ptr_blend: f32 = 0.0;
    var r0_active = false;
    var r0_x: f32 = 0.0;
    var r0_y: f32 = 0.0;
    var r0_age: f32 = 9.0;
    var r1_active = false;
    var r1_x: f32 = 0.0;
    var r1_y: f32 = 0.0;
    var r1_age: f32 = 9.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = st.selected_density;
            r.float_val = frame_w * 0.5;
            r.float_val2 = frame_h * 0.5;
            r.primary_slide = kui_ui::slide_new(0.0);
            r.bool_val = false;
        }
        if clicked_density >= 0 {
            r.int_val = clicked_density;
        }
        st.selected_density = r.int_val;
        st.options.gap = gap_for_density(st.selected_density);

        if hovered {
            let lx = kui_ui::clampf(local_x, 0.0, frame_w);
            let ly = kui_ui::clampf(local_y, 0.0, frame_h);
            r.float_val = r.float_val + (lx - r.float_val) * 0.42;
            r.float_val2 = r.float_val2 + (ly - r.float_val2) * 0.42;
            r.primary_slide.duration(1.0, 0.18, ui.reduced_motion);
        } else if !ui.reduced_motion {
            let t = kui_ui::now_secs() as f32;
            let orb_x = frame_w * (0.5 + 0.30 * sin(t * 0.85));
            let orb_y = frame_h * (0.5 + 0.26 * cos(t * 1.15));
            r.float_val = r.float_val + (orb_x - r.float_val) * 0.22;
            r.float_val2 = r.float_val2 + (orb_y - r.float_val2) * 0.22;
            r.primary_slide.duration(0.68, 0.28, ui.reduced_motion);
            needs_raf = true;
        } else {
            r.primary_slide.duration(0.0, 0.28, ui.reduced_motion);
        }
        ptr_x = r.float_val;
        ptr_y = r.float_val2;
        let pb_v, p_anim = r.primary_slide.value(ui.reduced_motion);
        ptr_blend = kui_ui::clamp01(pb_v);
        if p_anim { needs_raf = true; }

        if clicked_field && !ui.reduced_motion {
            if !r.bool_val {
                r.bool_val = true;
                r.scroll_x = kui_ui::clampf(local_x, 0.0, frame_w);
                r.scroll_y = kui_ui::clampf(local_y, 0.0, frame_h);
                r.clock.restart(ui.reduced_motion);
            } else {
                let age0, _ = r.clock.time(RIPPLE_DURATION, ui.reduced_motion);
                if age0 >= RIPPLE_DURATION {
                    r.scroll_x = kui_ui::clampf(local_x, 0.0, frame_w);
                    r.scroll_y = kui_ui::clampf(local_y, 0.0, frame_h);
                    r.clock.restart(ui.reduced_motion);
                }
            }
        }
        if r.bool_val {
            let age0, a0 = r.clock.time(RIPPLE_DURATION, ui.reduced_motion);
            r0_active = age0 < RIPPLE_DURATION;
            r0_x = r.scroll_x;
            r0_y = r.scroll_y;
            r0_age = age0;
            if a0 {
                needs_raf = true;
            } else {
                r.bool_val = false;
            }
        }
    }

    {
        let r2 .= ui.state_of(sid_rip);
        if clicked_field && !ui.reduced_motion && r0_active && r0_age > 0.05 {
            r2.bool_val = true;
            r2.scroll_x = kui_ui::clampf(local_x, 0.0, frame_w);
            r2.scroll_y = kui_ui::clampf(local_y, 0.0, frame_h);
            r2.clock.restart(ui.reduced_motion);
        }
        if r2.bool_val {
            let age1, a1 = r2.clock.time(RIPPLE_DURATION, ui.reduced_motion);
            r1_active = age1 < RIPPLE_DURATION;
            r1_x = r2.scroll_x;
            r1_y = r2.scroll_y;
            r1_age = age1;
            if a1 {
                needs_raf = true;
            } else {
                r2.bool_val = false;
            }
        }
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    let canvas_view = render_dot_canvas(
        ui, frame_w, frame_h, st.options,
        ptr_x, ptr_y, ptr_blend,
        r0_active, r0_x, r0_y, r0_age,
        r1_active, r1_x, r1_y, r1_age,
        p,
    );

    var density_bar = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "dock"))
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Density", "点阵密度"))
        .h(36.0)
        .w(234.0)
        .flex()
        .items_center()
        .p(2.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel.opacity(0.85));

    for bi in 0..3 {
        let sel = st.selected_density == bi;
        let beid = kui_ui::eid_index(dens_base, bi);
        let b_hov = ui.is_hovered(beid);
        let lbl = density_label(ui, bi);
        let text_col = if sel || b_hov { p.ink } else { p.secondary };
        let bdr_col = if sel { p.line } else { kgpui::transparent_black() };
        let bg_col = if sel { p.tray.opacity(0.65) } else { kgpui::transparent_black() };
        let btn = kui_ui::div(ui)
            .id_u64(beid)
            .role(kgpui::Role.Button)
            .aria_label(lbl)
            .w(76.0)
            .h(30.0)
            .rounded(radius - 2.0)
            .border_1()
            .border_color(bdr_col)
            .bg(bg_col)
            .flex()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .text_size(14.0)
            .text_color(text_col)
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, lbl));
        density_bar = density_bar.child(btn);
    }

    let stage_box = kui_ui::div(ui)
        .id_u64(field_eid)
        .relative()
        .w(frame_w)
        .h(frame_h)
        .bg(p.panel)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(frame_w)
                .h(frame_h)
                .child(canvas_view),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(frame_w)
                .h(frame_h)
                .flex()
                .justify_center()
                .items_end()
                .pb(20.0)
                .child(density_bar),
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(572.0)
        .px_pad(if narrow { 12.0 } else { 22.0 })
        .py_pad(12.0)
        .flex()
        .justify_center()
        .child(stage_box)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-dot-grid-demo");
    render(st, ui)
}
