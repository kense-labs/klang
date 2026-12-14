// ImageCompare — Interactive before/after split comparison with horizontal/vertical swing and center reset.
// Source-to-source pure-K port of KUI `components/image_compare.rs` and `extra_story/media.rs`.

namespace kui_image_compare;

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
import primitives.glyph;

enum Orientation {
    Horizontal,
    Vertical,
}

struct State {
    id_str: const u8[:],
    orientation: Orientation = Orientation.Horizontal,
    position: f32 = 0.5,
}

fn new(id: const u8[:] = "kui-image-compare") -> State {
    State {
        id_str: id,
        orientation: Orientation.Horizontal,
        position: 0.5,
    }
}

fn fill_r(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rect(x, y, w, h);
    pb.fill_into(dl, col);
}

fn fill_rr(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, r: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rounded_rect(x, y, w, h, r, r);
    pb.fill_into(dl, col);
}

fn paint_living_room(dl: kui_ui::DrawList&, w: f32, h: f32, graded: bool) {
    var pb = kui_ui::PathBuilder { .. };
    let wall_top = if graded { kui_ui::rgb(0x414f43) } else { kui_ui::rgb(0x5d6569) };
    let wall_bot = if graded { kui_ui::rgb(0x2d3a31) } else { kui_ui::rgb(0x4e565a) };
    let floor_col = if graded { kui_ui::rgb(0x8a6443) } else { kui_ui::rgb(0x6e6a64) };
    let floor_plank = if graded { kui_ui::rgb(0x6d4c30) } else { kui_ui::rgb(0x5c5954) };
    let window_sky = if graded { kui_ui::rgb(0xf8ddb2) } else { kui_ui::rgb(0xcbd3d9) };
    let window_frame = if graded { kui_ui::rgb(0xe8dfd1) } else { kui_ui::rgb(0xbec2c4) };
    let sofa_base = if graded { kui_ui::rgb(0xc88d59) } else { kui_ui::rgb(0x88817a) };
    let sofa_shadow = if graded { kui_ui::rgb(0x9a6539) } else { kui_ui::rgb(0x6c6762) };
    let cushion_a = if graded { kui_ui::rgb(0xd86f49) } else { kui_ui::rgb(0x91837d) };
    let cushion_b = if graded { kui_ui::rgb(0xe8c996) } else { kui_ui::rgb(0xa8a59f) };
    let rug_col = if graded { kui_ui::rgb(0xddd0ba) } else { kui_ui::rgb(0x9e9d9a) };
    let rug_stripe = if graded { kui_ui::rgb(0xb69c79) } else { kui_ui::rgb(0x878784) };
    let plant_leaf = if graded { kui_ui::rgb(0x3b6e44) } else { kui_ui::rgb(0x5c6960) };
    let pot_col = if graded { kui_ui::rgb(0xb86242) } else { kui_ui::rgb(0x7c7470) };
    let lamp_glow = if graded { kui_ui::rgba(0xffd99388) } else { kui_ui::rgba(0xd9dfe436) };
    let lamp_shade = if graded { kui_ui::rgb(0xf5e5c8) } else { kui_ui::rgb(0xc0c4c7) };

    let horizon = h * 0.68;

    for wi in 0..8 {
        let t = (wi as f32) / 7.0;
        let band_y = horizon * ((wi as f32) / 8.0);
        let band_h = horizon / 8.0 + 1.0;
        fill_r(dl, pb, 0.0, band_y, w, band_h, kui_ui::mix_color(wall_top, wall_bot, t));
    }
    fill_r(dl, pb, 0.0, horizon - 10.0, w, 10.0, kui_ui::mix_color(wall_bot, window_frame, 0.25));
    fill_r(dl, pb, 0.0, horizon, w, h - horizon, floor_col);
    for fi in 1..6 {
        let py = horizon + (h - horizon) * ((fi as f32) / 6.0);
        fill_r(dl, pb, 0.0, py, w, 1.5, floor_plank.opacity(0.45));
    }

    let wx = w * 0.07;
    let wy = h * 0.10;
    let ww = w * 0.22;
    let wh = h * 0.48;
    fill_rr(dl, pb, wx - 4.0, wy - 4.0, ww + 8.0, wh + 8.0, 3.0, window_frame);
    fill_r(dl, pb, wx, wy, ww, wh, window_sky);
    if graded {
        fill_r(dl, pb, wx, wy + wh * 0.55, ww, wh * 0.45, kui_ui::rgb(0xf5c886));
    }
    fill_r(dl, pb, wx + ww * 0.5 - 2.0, wy, 4.0, wh, window_frame);
    fill_r(dl, pb, wx, wy + wh * 0.48 - 2.0, ww, 4.0, window_frame);

    let beam_col = if graded { kui_ui::rgba(0xffe1a638) } else { kui_ui::rgba(0xd9e1e816) };
    pb.reset();
    pb.move_to(kgpui::Point { x: wx + ww, y: wy + 8.0 });
    pb.line_to(kgpui::Point { x: w * 0.68, y: horizon + (h - horizon) * 0.62 });
    pb.line_to(kgpui::Point { x: w * 0.34, y: h });
    pb.line_to(kgpui::Point { x: wx, y: wy + wh });
    pb.close();
    pb.fill_into(dl, beam_col);

    // Framed wall print.
    let ax = w * 0.42;
    let ay = h * 0.13;
    let aw = w * 0.24;
    let ah = h * 0.26;
    fill_rr(dl, pb, ax - 4.0, ay - 4.0, aw + 8.0, ah + 8.0, 2.0, kui_ui::rgb(0x28231f));
    fill_r(dl, pb, ax, ay, aw, ah, if graded { kui_ui::rgb(0xf2e7d5) } else { kui_ui::rgb(0xbcc0c2) });
    fill_rr(dl, pb, ax + aw * 0.16, ay + ah * 0.18, aw * 0.44, ah * 0.64, aw * 0.22, if graded { kui_ui::rgb(0xc66b47) } else { kui_ui::rgb(0x888380) });
    fill_rr(dl, pb, ax + aw * 0.48, ay + ah * 0.38, aw * 0.36, ah * 0.44, 4.0, if graded { kui_ui::rgb(0x2e4c44) } else { kui_ui::rgb(0x646c69) });

    // Area rug.
    let rx = w * 0.24;
    let ry = horizon + (h - horizon) * 0.18;
    let rw = w * 0.54;
    let rh = (h - horizon) * 0.62;
    fill_rr(dl, pb, rx, ry, rw, rh, 6.0, rug_col);
    fill_r(dl, pb, rx + 14.0, ry + 10.0, rw - 28.0, 4.0, rug_stripe);
    fill_r(dl, pb, rx + 14.0, ry + rh - 14.0, rw - 28.0, 4.0, rug_stripe);

    // Mid-century sofa.
    let sx = w * 0.33;
    let sy = horizon - h * 0.20;
    let sw = w * 0.42;
    let sh = h * 0.26;
    fill_r(dl, pb, sx + 14.0, sy + sh - 4.0, 5.0, 18.0, kui_ui::rgb(0x2f251e));
    fill_r(dl, pb, sx + sw - 19.0, sy + sh - 4.0, 5.0, 18.0, kui_ui::rgb(0x2f251e));
    fill_rr(dl, pb, sx + 8.0, sy, sw - 16.0, sh * 0.68, 10.0, sofa_shadow);
    fill_rr(dl, pb, sx + 10.0, sy + sh * 0.42, (sw - 24.0) * 0.5, sh * 0.38, 7.0, sofa_base);
    fill_rr(dl, pb, sx + sw * 0.5 + 2.0, sy + sh * 0.42, (sw - 24.0) * 0.5, sh * 0.38, 7.0, sofa_base);
    fill_rr(dl, pb, sx, sy + sh * 0.26, 18.0, sh * 0.62, 7.0, sofa_base);
    fill_rr(dl, pb, sx + sw - 18.0, sy + sh * 0.26, 18.0, sh * 0.62, 7.0, sofa_base);
    fill_rr(dl, pb, sx + 4.0, sy + sh * 0.72, sw - 8.0, sh * 0.22, 4.0, sofa_shadow);
    fill_rr(dl, pb, sx + 20.0, sy + sh * 0.22, 28.0, 26.0, 6.0, cushion_a);
    fill_rr(dl, pb, sx + sw - 52.0, sy + sh * 0.24, 30.0, 24.0, 6.0, cushion_b);

    // Coffee table + ceramic mug.
    let tx = w * 0.43;
    let ty = horizon + (h - horizon) * 0.22;
    let tw = w * 0.22;
    let th = h * 0.08;
    fill_r(dl, pb, tx + tw * 0.24, ty + th * 0.7, 4.0, 22.0, kui_ui::rgb(0x3a2a1e));
    fill_r(dl, pb, tx + tw * 0.72, ty + th * 0.7, 4.0, 22.0, kui_ui::rgb(0x3a2a1e));
    fill_rr(dl, pb, tx, ty, tw, th, th * 0.45, if graded { kui_ui::rgb(0x6d472c) } else { kui_ui::rgb(0x5b5550) });
    fill_rr(dl, pb, tx + tw * 0.58, ty - 9.0, 12.0, 11.0, 2.0, if graded { kui_ui::rgb(0xe8dfd0) } else { kui_ui::rgb(0xb8bcbd) });

    // Potted plant.
    let px = w * 0.83;
    let py = horizon - h * 0.03;
    fill_rr(dl, pb, px - 16.0, py, 32.0, 34.0, 5.0, pot_col);
    fill_r(dl, pb, px - 2.0, py - 46.0, 4.0, 48.0, kui_ui::rgb(0x4b3b2d));
    fill_rr(dl, pb, px - 28.0, py - 58.0, 26.0, 18.0, 9.0, plant_leaf);
    fill_rr(dl, pb, px + 2.0, py - 66.0, 28.0, 20.0, 10.0, plant_leaf);
    fill_rr(dl, pb, px - 18.0, py - 84.0, 30.0, 22.0, 11.0, kui_ui::mix_color(plant_leaf, window_sky, 0.14));

    // Brass standing floor lamp.
    let lx = w * 0.26;
    let ly = h * 0.24;
    fill_rr(dl, pb, lx - 34.0, ly - 16.0, 68.0, 68.0, 34.0, lamp_glow);
    fill_r(dl, pb, lx - 1.5, ly + 22.0, 3.0, horizon - ly + 6.0, if graded { kui_ui::rgb(0xc39c58) } else { kui_ui::rgb(0x888b8d) });
    fill_rr(dl, pb, lx - 14.0, horizon + 26.0, 28.0, 6.0, 3.0, if graded { kui_ui::rgb(0xa98445) } else { kui_ui::rgb(0x747779) });
    pb.reset();
    pb.move_to(kgpui::Point { x: lx - 14.0, y: ly });
    pb.line_to(kgpui::Point { x: lx + 14.0, y: ly });
    pb.line_to(kgpui::Point { x: lx + 22.0, y: ly + 24.0 });
    pb.line_to(kgpui::Point { x: lx - 22.0, y: ly + 24.0 });
    pb.close();
    pb.fill_into(dl, lamp_shade);
}

fn render_scene_el(ui: kui_ui::Ui&, w: f32, h: f32, graded: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    paint_living_room(dl, w, h, graded);
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_divider_overlay(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    pos: f32,
    swing: f32,
    hovered: bool,
    dragging: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let pi: f32 = 3.14159265;
    let angle = swing * pi * 0.5;
    let ca = cos(angle);
    let sa = sin(angle);

    let cx = (pos * w) * (1.0 - swing) + (w * 0.5) * swing;
    let cy = (h * 0.5) * (1.0 - swing) + (pos * h) * swing;
    let half_len = sqrt(w * w + h * h) * 0.6;
    let dx = -sa;
    let dy = ca;

    pb.reset();
    pb.move_to(kgpui::Point { x: cx - dx * half_len, y: cy - dy * half_len });
    pb.line_to(kgpui::Point { x: cx + dx * half_len, y: cy + dy * half_len });
    pb.stroke_into(dl, 4.0, kui_ui::rgba(0x00000044));

    pb.reset();
    pb.move_to(kgpui::Point { x: cx - dx * half_len, y: cy - dy * half_len });
    pb.line_to(kgpui::Point { x: cx + dx * half_len, y: cy + dy * half_len });
    pb.stroke_into(dl, 2.0, kui_ui::rgba(0xffffffe8));

    let r: f32 = if dragging { 20.0 } else if hovered { 19.0 } else { 17.5 };
    pb.reset();
    pb.add_circle(cx, cy + 2.0, r + 1.5, 24);
    pb.fill_into(dl, kui_ui::rgba(0x0000004a));

    pb.reset();
    pb.add_circle(cx, cy, r, 24);
    pb.fill_into(dl, kui_ui::rgb(0xffffff));

    let nx = ca;
    let ny = sa;
    let chev_col = kui_ui::rgb(0x1b1c1e);

    pb.reset();
    pb.move_to(kgpui::Point { x: cx - nx * 4.0 + dx * 4.5, y: cy - ny * 4.0 + dy * 4.5 });
    pb.line_to(kgpui::Point { x: cx - nx * 8.5, y: cy - ny * 8.5 });
    pb.line_to(kgpui::Point { x: cx - nx * 4.0 - dx * 4.5, y: cy - ny * 4.0 - dy * 4.5 });
    pb.stroke_into(dl, 1.8, chev_col);

    pb.reset();
    pb.move_to(kgpui::Point { x: cx + nx * 4.0 + dx * 4.5, y: cy + ny * 4.0 + dy * 4.5 });
    pb.line_to(kgpui::Point { x: cx + nx * 8.5, y: cy + ny * 8.5 });
    pb.line_to(kgpui::Point { x: cx + nx * 4.0 - dx * 4.5, y: cy + ny * 4.0 - dy * 4.5 });
    pb.stroke_into(dl, 1.8, chev_col);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(sid, "stage");
    let orient_h_eid = kui_ui::eid_child(sid, "orient-h");
    let orient_v_eid = kui_ui::eid_child(sid, "orient-v");
    let center_eid = kui_ui::eid_child(sid, "center");

    let stage_w = kui_ui::clampf(ui.viewport_w - 64.0, 300.0, 540.0);
    let stage_h = stage_w * 0.62;

    let clicked_h = ui.was_clicked(orient_h_eid);
    let clicked_v = ui.was_clicked(orient_v_eid);
    let clicked_center = ui.was_clicked(center_eid);
    let stage_hovered = ui.is_hovered(stage_eid);
    let stage_clicked = ui.was_clicked(stage_eid);
    let sb = ui.bounds_of(stage_eid);

    var pos: f32 = 0.5;
    var swing_val: f32 = 0.0;
    var is_vert = false;
    var dragging = false;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.float_val = st.position;
            r.int_val = if st.orientation == Orientation.Vertical { 1 } else { 0 };
            r.primary_slide = kui_ui::slide_new(st.position);
            r.secondary_slide = kui_ui::slide_new(r.int_val as f32);
            r.bool_val = false;
        }

        if clicked_h && r.int_val != 0 {
            r.int_val = 0;
            r.secondary_slide.duration(0.0, 0.36, ui.reduced_motion);
        }
        if clicked_v && r.int_val != 1 {
            r.int_val = 1;
            r.secondary_slide.duration(1.0, 0.36, ui.reduced_motion);
        }
        is_vert = r.int_val == 1;
        st.orientation = if is_vert { Orientation.Vertical } else { Orientation.Horizontal };

        if clicked_center {
            r.float_val = 0.5;
            r.primary_slide.duration(0.5, 0.28, ui.reduced_motion);
        }

        if ui.mouse_down_left && (stage_hovered || r.bool_val) && sb.size.width > 1.0 && sb.size.height > 1.0 {
            r.bool_val = true;
            let next = if is_vert {
                kui_ui::clampf((ui.mouse_pos.y - sb.origin.y) / sb.size.height, 0.04, 0.96)
            } else {
                kui_ui::clampf((ui.mouse_pos.x - sb.origin.x) / sb.size.width, 0.04, 0.96)
            };
            r.float_val = next;
            r.primary_slide.reset(next);
        } else {
            r.bool_val = false;
            if stage_clicked && sb.size.width > 1.0 && sb.size.height > 1.0 {
                let next = if is_vert {
                    kui_ui::clampf((ui.mouse_pos.y - sb.origin.y) / sb.size.height, 0.04, 0.96)
                } else {
                    kui_ui::clampf((ui.mouse_pos.x - sb.origin.x) / sb.size.width, 0.04, 0.96)
                };
                r.float_val = next;
                r.primary_slide.duration(next, 0.2, ui.reduced_motion);
            }
        }

        if ui.is_focused(stage_eid) {
            if (!is_vert && ui.key_pressed_named("ArrowLeft")) || (is_vert && ui.key_pressed_named("ArrowUp")) {
                r.float_val = kui_ui::clampf(r.float_val - 0.05, 0.04, 0.96);
                r.primary_slide.duration(r.float_val, 0.16, ui.reduced_motion);
            }
            if (!is_vert && ui.key_pressed_named("ArrowRight")) || (is_vert && ui.key_pressed_named("ArrowDown")) {
                r.float_val = kui_ui::clampf(r.float_val + 0.05, 0.04, 0.96);
                r.primary_slide.duration(r.float_val, 0.16, ui.reduced_motion);
            }
        }

        dragging = r.bool_val;
        let pv, p_anim = r.primary_slide.value(ui.reduced_motion);
        let sv, s_anim = r.secondary_slide.value(ui.reduced_motion);
        pos = kui_ui::clampf(pv, 0.04, 0.96);
        swing_val = kui_ui::clamp01(sv);
        st.position = pos;
        if p_anim || s_anim { needs_raf = true; }
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    let before_lbl = kui::tr(ui, "Before", "之前");
    let after_lbl = kui::tr(ui, "After", "之后");
    let before_scene = render_scene_el(ui, stage_w, stage_h, false);
    let after_scene = render_scene_el(ui, stage_w, stage_h, true);
    let divider_el = render_divider_overlay(ui, stage_w, stage_h, pos, swing_val, stage_hovered, dragging);

    let clip_w = if is_vert { stage_w } else { stage_w * pos };
    let clip_h = if is_vert { stage_h * pos } else { stage_h };

    let before_alpha = kui_ui::clamp01((pos - 0.10) / 0.14);
    let after_alpha = kui_ui::clamp01((0.90 - pos) / 0.14);

    let pill_bg = kui_ui::rgba(0x121417a8);
    let pill_fg = kui_ui::rgb(0xf8fafc);

    let before_badge = kui_ui::div(ui)
        .absolute()
        .top(12.0)
        .left(12.0)
        .h(24.0)
        .px_pad(10.0)
        .rounded_full()
        .bg(pill_bg)
        .opacity(before_alpha)
        .flex()
        .items_center()
        .text_size(12.0)
        .font_medium()
        .text_color(pill_fg)
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, before_lbl));

    let after_badge = if is_vert {
        kui_ui::div(ui)
            .absolute()
            .bottom(12.0)
            .left(12.0)
            .h(24.0)
            .px_pad(10.0)
            .rounded_full()
            .bg(pill_bg)
            .opacity(after_alpha)
            .flex()
            .items_center()
            .text_size(12.0)
            .font_medium()
            .text_color(pill_fg)
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, after_lbl))
    } else {
        kui_ui::div(ui)
            .absolute()
            .top(12.0)
            .right(12.0)
            .h(24.0)
            .px_pad(10.0)
            .rounded_full()
            .bg(pill_bg)
            .opacity(after_alpha)
            .flex()
            .items_center()
            .text_size(12.0)
            .font_medium()
            .text_color(pill_fg)
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, after_lbl))
    };

    let stage = kui_ui::div(ui)
        .id_u64(stage_eid)
        .role(kgpui::Role.Slider)
        .aria_label(kui::tr(ui, "Living room, raw and graded", "客厅，原图与成片对比"))
        .relative()
        .w(stage_w)
        .h(stage_h)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(stage_w)
                .h(stage_h)
                .child(after_scene),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(clip_w)
                .h(clip_h)
                .overflow_hidden()
                .child(kui_ui::div(ui).w(stage_w).h(stage_h).child(before_scene)),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(stage_w)
                .h(stage_h)
                .child(divider_el),
        )
        .child(before_badge)
        .child(after_badge);

    let seg_h = kui_ui::div(ui)
        .id_u64(orient_h_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Side by side", "并排对比"))
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if !is_vert { p.panel } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if !is_vert { p.line } else { kgpui::transparent_black() })
        .flex()
        .items_center()
        .cursor_pointer()
        .text_size(12.0)
        .font_weight(if !is_vert { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
        .text_color(if !is_vert { p.ink } else { p.secondary })
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Side by side", "并排对比")));

    let seg_v = kui_ui::div(ui)
        .id_u64(orient_v_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Stacked", "上下对比"))
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if is_vert { p.panel } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if is_vert { p.line } else { kgpui::transparent_black() })
        .flex()
        .items_center()
        .cursor_pointer()
        .text_size(12.0)
        .font_weight(if is_vert { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
        .text_color(if is_vert { p.ink } else { p.secondary })
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Stacked", "上下对比")));

    let orient_ctrl = kui_ui::div(ui)
        .h(34.0)
        .p(2.0)
        .rounded(8.0)
        .bg(p.tray)
        .border_1()
        .border_color(p.line)
        .flex()
        .items_center()
        .gap(2.0)
        .flex_none()
        .child(seg_h)
        .child(seg_v);

    let center_lbl = kui::tr(ui, "Center", "居中");
    let center_btn = kui_ui::div(ui)
        .id_u64(center_eid)
        .role(kgpui::Role.Button)
        .aria_label(center_lbl)
        .h(34.0)
        .px_pad(12.0)
        .rounded(8.0)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(center_eid) { p.hover } else { p.panel })
        .flex()
        .items_center()
        .gap(6.0)
        .flex_none()
        .cursor_pointer()
        .text_size(13.0)
        .font_medium()
        .text_color(p.ink)
        .whitespace_nowrap()
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.ink))
        .child(kui_ui::text_el(ui, center_lbl));

    let bar = kui_ui::div(ui)
        .w(stage_w)
        .flex()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Living room", "客厅"))),
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.faint)
                        .child(kui_ui::text_el(
                            ui,
                            kui::tr(ui, "Raw capture and final grade", "原始拍摄与最终调色"),
                        )),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(8.0)
                .flex_none()
                .child(orient_ctrl)
                .child(center_btn),
        );

    kui_ui::div(ui)
        .w_full()
        .p(20.0)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .flex_col()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w(stage_w)
                .flex()
                .flex_col()
                .gap(12.0)
                .child(stage)
                .child(bar),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-image-compare-demo");
    render(st, ui)
}
