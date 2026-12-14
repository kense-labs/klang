// Carousel — Centered scaled slide viewport with drag scrubbing, indicator pills, prev/next, and rotation.
// Source-to-source pure-K port of KUI `components/carousel.rs` and `extra_story/media.rs`.

namespace kui_carousel;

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

let SLIDE_COUNT: i64 = 5;
let SLIDE_W_DEFAULT: f32 = 256.0;
let SLIDE_GAP: f32 = 16.0;
let INTERVAL_SECS: f32 = 5.0;

struct State {
    id_str: const u8[:],
    index: i64 = 1,
    rotating: bool = false,
    slide_w: f32 = 256.0,
}

fn new(id: const u8[:] = "kui-carousel") -> State {
    State {
        id_str: id,
        index: 1,
        rotating: false,
        slide_w: SLIDE_W_DEFAULT,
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

fn slide_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Oak lounge chair", "橡木休闲椅"); }
    if idx == 1 { return kui::tr(ui, "Opal table lamp", "乳白台灯"); }
    if idx == 2 { return kui::tr(ui, "Stonewashed linen throw", "石洗亚麻毯"); }
    if idx == 3 { return kui::tr(ui, "Ribbed glass carafe", "棱纹玻璃水瓶"); }
    kui::tr(ui, "Sea at dusk", "暮色海景")
}

fn slide_detail(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Woven seat on a solid oak frame", "编织坐面，实心橡木框架"); }
    if idx == 1 { return kui::tr(ui, "Hand-blown glass shade, dimmable", "手工吹制玻璃灯罩，可调光"); }
    if idx == 2 { return kui::tr(ui, "Oat, 130 × 180 cm", "燕麦色，130 × 180 厘米"); }
    if idx == 3 { return kui::tr(ui, "Mouth-blown, holds 1 liter", "人工吹制，容量 1 升"); }
    kui::tr(ui, "Giclée print on cotton rag, 50 × 50 cm", "棉浆艺术微喷，50 × 50 厘米")
}

fn slide_price(idx: i64) -> const u8[:] {
    if idx == 0 { return "$1,450"; }
    if idx == 1 { return "$640"; }
    if idx == 2 { return "$180"; }
    if idx == 3 { return "$95"; }
    "$220"
}

fn render_product_art(ui: kui_ui::Ui&, idx: i64, s: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if idx == 0 {
        fill_r(dl, pb, 0.0, 0.0, s, s * 0.70, kui_ui::rgb(0xe6dfd4));
        fill_r(dl, pb, 0.0, s * 0.70, s, s * 0.30, kui_ui::rgb(0xcbbca9));
        fill_rr(dl, pb, s * 0.22, s * 0.77, s * 0.56, s * 0.09, s * 0.045, kui_ui::rgba(0x4a392a2e));
        let oak = kui_ui::rgb(0xa37547);
        let oak_dark = kui_ui::rgb(0x7c5531);
        fill_rr(dl, pb, s * 0.28, s * 0.28, s * 0.44, s * 0.16, 6.0, oak);
        fill_r(dl, pb, s * 0.29, s * 0.28, s * 0.05, s * 0.52, oak_dark);
        fill_r(dl, pb, s * 0.66, s * 0.28, s * 0.05, s * 0.52, oak_dark);
        fill_rr(dl, pb, s * 0.22, s * 0.48, s * 0.56, s * 0.045, 4.0, oak);
        fill_rr(dl, pb, s * 0.26, s * 0.55, s * 0.48, s * 0.11, 5.0, kui_ui::rgb(0xd8c39f));
        for wi in 0..6 {
            let x = s * (0.30 + (wi as f32) * 0.07);
            fill_r(dl, pb, x, s * 0.56, 1.5, s * 0.09, kui_ui::rgba(0x8c704844));
        }
        fill_r(dl, pb, s * 0.25, s * 0.52, s * 0.05, s * 0.30, oak);
        fill_r(dl, pb, s * 0.70, s * 0.52, s * 0.05, s * 0.30, oak);
    } else if idx == 1 {
        fill_r(dl, pb, 0.0, 0.0, s, s * 0.72, kui_ui::rgb(0x2a292b));
        fill_r(dl, pb, 0.0, s * 0.72, s, s * 0.28, kui_ui::rgb(0x413c38));
        fill_rr(dl, pb, s * 0.12, s * 0.08, s * 0.76, s * 0.76, s * 0.38, kui_ui::rgba(0xffdfb020));
        fill_rr(dl, pb, s * 0.22, s * 0.16, s * 0.56, s * 0.56, s * 0.28, kui_ui::rgba(0xffe9c234));
        fill_rr(dl, pb, s * 0.35, s * 0.60, s * 0.30, s * 0.18, 6.0, kui_ui::rgb(0xc7baaa));
        fill_r(dl, pb, s * 0.42, s * 0.56, s * 0.16, s * 0.045, kui_ui::rgb(0xb89352));
        fill_rr(dl, pb, s * 0.28, s * 0.21, s * 0.44, s * 0.37, s * 0.22, kui_ui::rgb(0xfbf5e8));
        fill_rr(dl, pb, s * 0.33, s * 0.25, s * 0.16, s * 0.12, s * 0.06, kui_ui::rgba(0xffffffc8));
    } else if idx == 2 {
        fill_r(dl, pb, 0.0, 0.0, s, s, kui_ui::rgb(0xd8d2c8));
        fill_rr(dl, pb, s * 0.16, s * 0.24, s * 0.68, s * 0.54, 12.0, kui_ui::rgb(0xcabca7));
        fill_rr(dl, pb, s * 0.18, s * 0.32, s * 0.64, s * 0.42, 10.0, kui_ui::rgb(0xdccfbc));
        fill_rr(dl, pb, s * 0.20, s * 0.42, s * 0.60, s * 0.30, 8.0, kui_ui::rgb(0xe7ddcd));
        fill_r(dl, pb, s * 0.20, s * 0.41, s * 0.60, 2.0, kui_ui::rgba(0x7c6d5938));
        fill_r(dl, pb, s * 0.20, s * 0.55, s * 0.60, 2.0, kui_ui::rgba(0x7c6d5928));
        for fi in 0..14 {
            let x = s * (0.22 + (fi as f32) * 0.042);
            fill_r(dl, pb, x, s * 0.72, 2.0, s * 0.08, kui_ui::rgb(0xb8aa95));
        }
    } else if idx == 3 {
        fill_r(dl, pb, 0.0, 0.0, s, s * 0.74, kui_ui::rgb(0xdde4e6));
        fill_r(dl, pb, 0.0, s * 0.74, s, s * 0.26, kui_ui::rgb(0xc6cfd1));
        fill_rr(dl, pb, s * 0.33, s * 0.76, s * 0.34, s * 0.06, s * 0.03, kui_ui::rgba(0x28384226));
        fill_rr(dl, pb, s * 0.41, s * 0.20, s * 0.18, s * 0.18, 6.0, kui_ui::rgba(0x9fb8c4aa));
        fill_rr(dl, pb, s * 0.33, s * 0.34, s * 0.34, s * 0.44, 18.0, kui_ui::rgba(0x88aab8aa));
        fill_rr(dl, pb, s * 0.35, s * 0.50, s * 0.30, s * 0.26, 14.0, kui_ui::rgba(0x6c96a89a));
        for ri in 0..6 {
            let rx = s * (0.37 + (ri as f32) * 0.048);
            fill_r(dl, pb, rx, s * 0.37, 2.0, s * 0.38, kui_ui::rgba(0xffffff78));
        }
        fill_rr(dl, pb, s * 0.40, s * 0.18, s * 0.20, s * 0.04, 3.0, kui_ui::rgba(0xffffffb8));
    } else {
        fill_r(dl, pb, 0.0, 0.0, s, s, kui_ui::rgb(0xe4dfd7));
        fill_rr(dl, pb, s * 0.15, s * 0.15, s * 0.70, s * 0.70, 3.0, kui_ui::rgb(0x4b3b2e));
        fill_r(dl, pb, s * 0.18, s * 0.18, s * 0.64, s * 0.64, kui_ui::rgb(0xf6f3ee));
        let ax = s * 0.24;
        let ay = s * 0.24;
        let aw = s * 0.52;
        let ah = s * 0.52;
        fill_r(dl, pb, ax, ay, aw, ah * 0.36, kui_ui::rgb(0x3a4a6b));
        fill_r(dl, pb, ax, ay + ah * 0.36, aw, ah * 0.22, kui_ui::rgb(0xc98b78));
        fill_r(dl, pb, ax, ay + ah * 0.52, aw, ah * 0.08, kui_ui::rgb(0xe8bd98));
        fill_r(dl, pb, ax, ay + ah * 0.60, aw, ah * 0.40, kui_ui::rgb(0x28384d));
        fill_r(dl, pb, ax + aw * 0.30, ay + ah * 0.64, aw * 0.40, 2.5, kui_ui::rgba(0xf4cfa888));
        fill_r(dl, pb, ax + aw * 0.36, ay + ah * 0.71, aw * 0.28, 2.0, kui_ui::rgba(0xf4cfa855));
    }
    kui_ui::canvas_el(ui, s, s, dl.vertices)
}

fn render_arrow_icon(ui: kui_ui::Ui&, left_dir: bool, col: kgpui::Hsla) -> kui_ui::El {
    let frag: const u8[:] = if left_dir {
        "<path d=\"M15 12H5m0 0 4-4m-4 4 4 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
    } else {
        "<path d=\"M5 12h10m0 0-4-4m4 4-4 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
    };
    kui_ui::svg_el(ui, frag, 16.0, 20.0, col)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(sid, "stage");
    let rot_eid = kui_ui::eid_child(sid, "rot");
    let prev_eid = kui_ui::eid_child(sid, "prev");
    let next_eid = kui_ui::eid_child(sid, "next");
    let drag_sid = kui_ui::eid_child(sid, "drag");
    let dot_base = kui_ui::eid_child(sid, "dot");
    let card_base = kui_ui::eid_child(sid, "card");

    let width = kui_ui::clampf(ui.viewport_w - 64.0, 310.0, 720.0);
    let slide_w = if width < 360.0 { width * 0.78 } else { st.slide_w };
    let step = slide_w + SLIDE_GAP;
    let cap_h: f32 = 38.0;
    let stage_h = slide_w + 12.0 + cap_h;

    var req_idx: i64 = -1;
    for di in 0..SLIDE_COUNT {
        if ui.was_clicked(kui_ui::eid_index(dot_base, di)) { req_idx = di; }
        if ui.was_clicked(kui_ui::eid_index(card_base, di)) { req_idx = di; }
    }
    let clicked_rot = ui.was_clicked(rot_eid);
    let clicked_prev = ui.was_clicked(prev_eid);
    let clicked_next = ui.was_clicked(next_eid);
    let stage_hovered = ui.is_hovered(stage_eid);

    var cur_idx: i64 = st.index;
    var prev_idx: i64 = st.index;
    var rotating = st.rotating;
    var center: f32 = st.index as f32;
    var dot_active: f32 = 22.0;
    var dot_old: f32 = 6.0;
    var drain: f32 = 0.0;
    var needs_raf = false;

    var drag_offset: f32 = 0.0;
    var dragging = false;
    var drag_released = false;
    var drag_target_delta: f32 = 0.0;

    {
        let dr .= ui.state_of(drag_sid);
        if ui.mouse_down_left && (stage_hovered || dr.bool_val) {
            if !dr.bool_val {
                dr.bool_val = true;
                dr.float_val = ui.mouse_pos.x;
                dr.float_val2 = ui.mouse_pos.x;
            } else {
                dr.float_val2 = ui.mouse_pos.x;
            }
            dragging = true;
            drag_offset = (dr.float_val - dr.float_val2) / step;
        } else if dr.bool_val {
            dr.bool_val = false;
            drag_target_delta = (dr.float_val - dr.float_val2) / step;
            if abs(drag_target_delta) > 0.14 { drag_released = true; }
        }
    }

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = st.index;
            r.float_val2 = st.index as f32;
            r.bool_val = st.rotating;
            r.primary_slide = kui_ui::slide_new(st.index as f32);
            r.hover_slide = kui_ui::slide_new(22.0);
            r.press_slide = kui_ui::slide_new(6.0);
        }

        if clicked_rot {
            r.bool_val = !r.bool_val;
            if r.bool_val { r.clock.restart(false); }
        }
        rotating = r.bool_val;

        var target = r.int_val;
        var changed = false;

        if req_idx >= 0 {
            target = req_idx;
        } else if clicked_prev && r.int_val > 0 {
            target = r.int_val - 1;
        } else if clicked_next && r.int_val + 1 < SLIDE_COUNT {
            target = r.int_val + 1;
        } else if drag_released {
            let bias: f32 = if drag_target_delta > 0.0 { 0.35 } else { -0.35 };
            let cand = ((r.int_val as f32) + drag_target_delta + bias) as i64;
            target = kui_ui::clampf(cand as f32, 0.0, (SLIDE_COUNT - 1) as f32) as i64;
        } else if ui.is_focused(stage_eid) {
            if ui.key_pressed_named("ArrowLeft") && r.int_val > 0 { target = r.int_val - 1; }
            else if ui.key_pressed_named("ArrowRight") && r.int_val + 1 < SLIDE_COUNT { target = r.int_val + 1; }
        }

        if rotating && !stage_hovered && !dragging {
            let age, running = r.clock.time(INTERVAL_SECS, false);
            drain = kui_ui::clamp01(age / INTERVAL_SECS);
            if !running {
                target = (r.int_val + 1) % SLIDE_COUNT;
                r.clock.restart(false);
                drain = 0.0;
            }
            needs_raf = true;
        }

        if target != r.int_val {
            changed = true;
            r.float_val2 = r.int_val as f32;
            r.int_val = target;
            r.hover_slide.reset(6.0);
            r.press_slide.reset(22.0);
            r.hover_slide.duration(22.0, 0.30, ui.reduced_motion);
            r.press_slide.duration(6.0, 0.30, ui.reduced_motion);
            r.primary_slide.duration(target as f32, 0.55, ui.reduced_motion);
            if rotating { r.clock.restart(false); }
        }

        if dragging {
            let live_pos = kui_ui::clampf((r.int_val as f32) + drag_offset, -0.35, (SLIDE_COUNT - 1) as f32 + 0.35);
            r.primary_slide.reset(live_pos);
            center = live_pos;
        } else {
            if !changed {
                let cv, _ = r.primary_slide.value(ui.reduced_motion);
                if abs(cv - (r.int_val as f32)) > 0.001 {
                    r.primary_slide.duration(r.int_val as f32, 0.42, ui.reduced_motion);
                }
            }
            let pos_v, pos_a = r.primary_slide.value(ui.reduced_motion);
            center = pos_v;
            if pos_a { needs_raf = true; }
        }

        let da, da_a = r.hover_slide.value(ui.reduced_motion);
        let do_v, do_a = r.press_slide.value(ui.reduced_motion);
        dot_active = da;
        dot_old = do_v;
        if da_a || do_a { needs_raf = true; }

        cur_idx = r.int_val;
        prev_idx = r.float_val2 as i64;
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.index = cur_idx;
    st.rotating = rotating;

    var viewport = kui_ui::div(ui)
        .id_u64(stage_eid)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Furniture and objects", "家具与器物"))
        .relative()
        .w(width)
        .h(stage_h)
        .overflow_hidden()
        .cursor_pointer();

    for si in 0..SLIDE_COUNT {
        let delta = (si as f32) - center;
        if abs(delta) <= 2.6 {
            let prog = kui_ui::clamp01(abs(delta));
            let scale = 1.0 - 0.1 * prog;
            let op = 1.0 - 0.5 * prog;
            let card_w = slide_w * scale;
            let card_h = stage_h * scale;
            let card_x = width * 0.5 + delta * step - card_w * 0.5;
            let card_y = (stage_h - card_h) * 0.5;
            let name_sz = 14.0 * scale;
            let det_sz = 12.0 * scale;

            let caption = kui_ui::div(ui)
                .w(card_w)
                .h(cap_h * scale)
                .px_pad(4.0 * scale)
                .overflow_hidden()
                .flex()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap(10.0 * scale)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(name_sz)
                                .font_medium()
                                .text_color(p.ink)
                                .whitespace_nowrap()
                                .child(kui_ui::text_el(ui, slide_name(ui, si))),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .text_size(name_sz)
                                .text_color(p.ink)
                                .whitespace_nowrap()
                                .child(kui_ui::text_el(ui, slide_price(si))),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .truncate()
                        .text_size(det_sz)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, slide_detail(ui, si))),
                );

            let card = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(card_base, si))
                .absolute()
                .left(card_x)
                .top(card_y)
                .w(card_w)
                .h(card_h)
                .opacity(op)
                .flex()
                .flex_col()
                .gap(12.0 * scale)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w(card_w)
                        .h(card_w)
                        .rounded(8.0)
                        .overflow_hidden()
                        .border_1()
                        .border_color(p.line.opacity(0.6))
                        .child(render_product_art(ui, si, card_w)),
                )
                .child(caption);

            viewport = viewport.child(card);
        }
    }

    var indicators = kui_ui::div(ui)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Choose a slide", "选择幻灯片"))
        .flex()
        .items_center();

    for ii in 0..SLIDE_COUNT {
        let is_active = ii == cur_idx;
        let is_old = ii == prev_idx && ii != cur_idx;
        let dot_w = if is_active { dot_active } else if is_old { dot_old } else { 6.0 };
        let deid = kui_ui::eid_index(dot_base, ii);
        let d_hov = ui.is_hovered(deid);
        let dot_bg = if is_active { p.ink } else if d_hov { p.secondary } else { p.hover };

        var pill = kui_ui::div(ui)
            .relative()
            .h(6.0)
            .w(dot_w)
            .rounded_full()
            .overflow_hidden()
            .bg(dot_bg);

        if is_active && drain > 0.002 {
            pill = pill.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(0.0)
                    .right(0.0)
                    .h(6.0)
                    .w(dot_w * drain)
                    .bg(p.hover),
            );
        }

        indicators = indicators.child(
            kui_ui::div(ui)
                .id_u64(deid)
                .role(kgpui::Role.Tab)
                .aria_label(slide_name(ui, ii))
                .h(36.0)
                .px_pad(5.0)
                .flex()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(pill),
        );
    }

    let rot_lbl = if rotating {
        kui::tr(ui, "Pause slide rotation", "暂停轮播")
    } else {
        kui::tr(ui, "Start slide rotation", "开始轮播")
    };
    let rot_btn = kui_ui::div(ui)
        .id_u64(rot_eid)
        .role(kgpui::Role.Button)
        .aria_label(rot_lbl)
        .size(36.0)
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(rot_eid) { p.tray } else { p.panel })
        .flex()
        .items_center()
        .justify_center()
        .flex_none()
        .cursor_pointer()
        .child(kui::glyph_icon(
            ui,
            if rotating { kui::Glyph.Pause } else { kui::Glyph.Play },
            15.0,
            p.ink,
        ));

    let prev_btn = kui_ui::div(ui)
        .id_u64(prev_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Previous slide", "上一张"))
        .size(36.0)
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(prev_eid) && cur_idx > 0 { p.tray } else { p.panel })
        .opacity(if cur_idx == 0 { 0.45 } else { 1.0 })
        .flex()
        .items_center()
        .justify_center()
        .flex_none()
        .cursor_pointer()
        .child(render_arrow_icon(ui, true, p.ink));

    let next_btn = kui_ui::div(ui)
        .id_u64(next_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Next slide", "下一张"))
        .size(36.0)
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(next_eid) && cur_idx + 1 < SLIDE_COUNT { p.tray } else { p.panel })
        .opacity(if cur_idx + 1 >= SLIDE_COUNT { 0.45 } else { 1.0 })
        .flex()
        .items_center()
        .justify_center()
        .flex_none()
        .cursor_pointer()
        .child(render_arrow_icon(ui, false, p.ink));

    let bar_pad = kui_ui::clampf((width - slide_w) * 0.5, 0.0, 240.0);
    let controls = kui_ui::div(ui)
        .w(width)
        .px_pad(bar_pad)
        .flex()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(8.0)
                .child(rot_btn)
                .child(indicators),
        )
        .child(
            kui_ui::div(ui)
                .flex()
                .items_center()
                .gap(8.0)
                .flex_none()
                .child(prev_btn)
                .child(next_btn),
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
                .w(width)
                .flex()
                .flex_col()
                .gap(16.0)
                .child(viewport)
                .child(controls),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-carousel-demo");
    render(st, ui)
}
