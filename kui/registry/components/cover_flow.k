// CoverFlow — 3D pinhole-projected alpine hiking trail rail with reflections, drag scrubbing, and hike stats.
// Source-to-source pure-K port of KUI `components/cover_flow.rs` and `extra_story/cover_flow.rs`.

namespace kui_cover_flow;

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

let TRAIL_COUNT: i64 = 7;
let ASPECT: f32 = 0.8;
let CARD_FADE_EDGE: f32 = 2.7;

struct State {
    id_str: const u8[:],
    active: i64 = 2,
}

fn new(id: const u8[:] = "kui-cover-flow") -> State {
    State {
        id_str: id,
        active: 2,
    }
}

fn trail_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Sunrise Lake", "日出湖"); }
    if idx == 1 { return kui::tr(ui, "Mount Storm King", "风暴王山"); }
    if idx == 2 { return kui::tr(ui, "Wonder Lake", "奇迹湖"); }
    if idx == 3 { return kui::tr(ui, "Wonderland Trail", "仙境步道"); }
    if idx == 4 { return kui::tr(ui, "Manzanita Lake", "曼萨尼塔湖"); }
    if idx == 5 { return kui::tr(ui, "Denali Overlook", "德纳里观景台"); }
    kui::tr(ui, "Paradise Meadows", "天堂草甸")
}

fn trail_location(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Mount Rainier, Washington", "华盛顿州雷尼尔山"); }
    if idx == 1 { return kui::tr(ui, "Olympic Peninsula, Washington", "华盛顿州奥林匹克半岛"); }
    if idx == 2 { return kui::tr(ui, "Denali, Alaska", "阿拉斯加州德纳里"); }
    if idx == 3 { return kui::tr(ui, "Mount Rainier, Washington", "华盛顿州雷尼尔山"); }
    if idx == 4 { return kui::tr(ui, "Lassen Volcanic, California", "加利福尼亚州拉森火山"); }
    if idx == 5 { return kui::tr(ui, "Denali, Alaska", "阿拉斯加州德纳里"); }
    kui::tr(ui, "Mount Rainier, Washington", "华盛顿州雷尼尔山")
}

fn trail_distance(idx: i64) -> const u8[:] {
    if idx == 0 { return "3.2 mi"; }
    if idx == 1 { return "4.0 mi"; }
    if idx == 2 { return "2.6 mi"; }
    if idx == 3 { return "6.8 mi"; }
    if idx == 4 { return "1.8 mi"; }
    if idx == 5 { return "2.9 mi"; }
    "5.2 mi"
}

fn trail_ascent(idx: i64) -> const u8[:] {
    if idx == 0 { return "480 ft"; }
    if idx == 1 { return "2,060 ft"; }
    if idx == 2 { return "160 ft"; }
    if idx == 3 { return "1,520 ft"; }
    if idx == 4 { return "70 ft"; }
    if idx == 5 { return "420 ft"; }
    "1,400 ft"
}

fn trail_light(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Morning", "清晨"); }
    if idx == 1 { return kui::tr(ui, "Late afternoon", "傍晚"); }
    if idx == 2 { return kui::tr(ui, "Sunset", "日落"); }
    if idx == 3 { return kui::tr(ui, "Morning", "清晨"); }
    if idx == 4 { return kui::tr(ui, "Midday", "正午"); }
    if idx == 5 { return kui::tr(ui, "Blue hour", "暮色"); }
    kui::tr(ui, "Sunrise", "日出")
}

fn bit_for(idx: i64) -> i64 {
    var b: i64 = 1;
    for _ in 0..idx { b *= 2; }
    b
}

fn project_col(cx: f32, width: f32, dist: f32, u: f32, reduce: bool) -> f32, f32 {
    let d = abs(dist);
    let first = kui_ui::clampf(d, 0.0, 1.0);
    let second = kui_ui::clampf(d - 1.0, 0.0, 1.0);
    let rest: f32 = if d > 2.0 { d - 2.0 } else { 0.0 };
    let sign: f32 = if dist < 0.0 { -1.0 } else if dist > 0.0 { 1.0 } else { 0.0 };
    let pi: f32 = 3.14159265;
    let angle = if reduce { 0.0 } else { kui_ui::clampf(dist, -1.0, 1.0) * (pi * 0.25) };
    let sa = sin(angle);
    let ca = cos(angle);
    let offset = sign * width * (0.8015 * first + 0.3687 * second + 0.129 * rest);
    let depth = width * (0.3807 * first + 0.1403 * second + 0.0675 * rest);
    let plane = (u - 0.5) * width;
    let camera = width * 3.4;
    let scale = camera / (camera + depth - plane * sa);
    return cx + (offset + plane * ca) * scale, scale;
}

fn fill_proj_quad(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    cx: f32,
    bottom: f32,
    card_w: f32,
    card_h: f32,
    dist: f32,
    reduce: bool,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    col: kgpui::Hsla,
) {
    let x0, s0 = project_col(cx, card_w, dist, u0, reduce);
    let x1, s1 = project_col(cx, card_w, dist, u1, reduce);
    let top0 = bottom - card_h * s0;
    let top1 = bottom - card_h * s1;
    let y00 = top0 + (bottom - top0) * v0;
    let y01 = top0 + (bottom - top0) * v1;
    let y10 = top1 + (bottom - top1) * v0;
    let y11 = top1 + (bottom - top1) * v1;
    pb.reset();
    pb.move_to(kgpui::Point { x: x0, y: y00 });
    pb.line_to(kgpui::Point { x: x1, y: y10 });
    pb.line_to(kgpui::Point { x: x1, y: y11 });
    pb.line_to(kgpui::Point { x: x0, y: y01 });
    pb.close();
    pb.fill_into(dl, col);
}

fn fill_proj_tri(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    cx: f32,
    bottom: f32,
    card_w: f32,
    card_h: f32,
    dist: f32,
    reduce: bool,
    ua: f32,
    va: f32,
    ub: f32,
    vb: f32,
    uc: f32,
    vc: f32,
    col: kgpui::Hsla,
) {
    let xa, sa = project_col(cx, card_w, dist, ua, reduce);
    let xb, sb = project_col(cx, card_w, dist, ub, reduce);
    let xc, sc = project_col(cx, card_w, dist, uc, reduce);
    let ya = bottom - card_h * sa * (1.0 - va);
    let yb = bottom - card_h * sb * (1.0 - vb);
    let yc = bottom - card_h * sc * (1.0 - vc);
    pb.reset();
    pb.move_to(kgpui::Point { x: xa, y: ya });
    pb.line_to(kgpui::Point { x: xb, y: yb });
    pb.line_to(kgpui::Point { x: xc, y: yc });
    pb.close();
    pb.fill_into(dl, col);
}

fn paint_trail_card(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    idx: i64,
    cx: f32,
    bottom: f32,
    card_w: f32,
    card_h: f32,
    dist: f32,
    reduce: bool,
    alpha: f32,
) {
    var sky_a = kui_ui::rgb(0x4f78a8);
    var sky_b = kui_ui::rgb(0xf2cfa4);
    var mtn_a = kui_ui::rgb(0x4e5f70);
    var mtn_b = kui_ui::rgb(0x2b4536);
    var ground = kui_ui::rgb(0x36607d);
    var accent = kui_ui::rgb(0xfaf0e2);

    if idx == 1 {
        sky_a = kui_ui::rgb(0x365b86);
        sky_b = kui_ui::rgb(0xc69e74);
        mtn_a = kui_ui::rgb(0x2d4347);
        mtn_b = kui_ui::rgb(0x1f3529);
        ground = kui_ui::rgb(0x204d66);
        accent = kui_ui::rgb(0xe8c494);
    } else if idx == 2 {
        sky_a = kui_ui::rgb(0x454672);
        sky_b = kui_ui::rgb(0xe8997c);
        mtn_a = kui_ui::rgb(0x70566b);
        mtn_b = kui_ui::rgb(0x3a323e);
        ground = kui_ui::rgb(0x484f6e);
        accent = kui_ui::rgb(0xfcd2ba);
    } else if idx == 3 {
        sky_a = kui_ui::rgb(0x7a8fa3);
        sky_b = kui_ui::rgb(0xdbe2e8);
        mtn_a = kui_ui::rgb(0x52616c);
        mtn_b = kui_ui::rgb(0x2f4938);
        ground = kui_ui::rgb(0x4f685a);
        accent = kui_ui::rgb(0x7e4d32);
    } else if idx == 4 {
        sky_a = kui_ui::rgb(0x2867a8);
        sky_b = kui_ui::rgb(0x98c6ea);
        mtn_a = kui_ui::rgb(0x637382);
        mtn_b = kui_ui::rgb(0x264b35);
        ground = kui_ui::rgb(0x275b86);
        accent = kui_ui::rgb(0xf7fafd);
    } else if idx == 5 {
        sky_a = kui_ui::rgb(0x1c2848);
        sky_b = kui_ui::rgb(0x5e6e9c);
        mtn_a = kui_ui::rgb(0x344263);
        mtn_b = kui_ui::rgb(0x212a40);
        ground = kui_ui::rgb(0x1a2034);
        accent = kui_ui::rgb(0xc6d4f0);
    } else if idx == 6 {
        sky_a = kui_ui::rgb(0x5b76a8);
        sky_b = kui_ui::rgb(0xf4c49c);
        mtn_a = kui_ui::rgb(0x6a6e82);
        mtn_b = kui_ui::rgb(0x43683b);
        ground = kui_ui::rgb(0x5e7d44);
        accent = kui_ui::rgb(0xfdf2e4);
    }

    let x_l, s_l = project_col(cx, card_w, dist, 0.0, reduce);
    let x_r, s_r = project_col(cx, card_w, dist, 1.0, reduce);
    let proj_w = x_r - x_l;

    pb.reset();
    pb.add_rounded_rect(x_l + proj_w * 0.05, bottom - 4.0, proj_w * 0.90, 9.0, 4.5, 4.5);
    pb.fill_into(dl, kgpui::black().opacity(0.28 * alpha));

    fill_proj_quad(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.0, 0.0, 1.0, 0.34, sky_a.opacity(alpha));
    fill_proj_quad(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.0, 0.32, 1.0, 0.58, sky_b.opacity(alpha));

    let peak_u: f32 = if (idx % 2) == 0 { 0.56 } else { 0.42 };
    fill_proj_tri(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.0, 0.62, peak_u, 0.24, 1.0, 0.62, mtn_a.opacity(alpha));
    fill_proj_tri(dl, pb, cx, bottom, card_w, card_h, dist, reduce, peak_u - 0.16, 0.39, peak_u, 0.24, peak_u + 0.16, 0.39, accent.opacity(0.86 * alpha));

    fill_proj_tri(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.0, 0.72, 0.24, 0.48, 0.62, 0.72, mtn_b.opacity(alpha));
    fill_proj_tri(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.44, 0.72, 0.80, 0.50, 1.0, 0.72, mtn_b.opacity(alpha));

    fill_proj_quad(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.0, 0.64, 1.0, 1.0, ground.opacity(alpha));
    fill_proj_quad(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.24, 0.72, 0.76, 0.78, sky_b.opacity(0.45 * alpha));
    fill_proj_quad(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.34, 0.83, 0.66, 0.87, accent.opacity(0.32 * alpha));

    let refl_h0 = card_h * s_l * 0.14;
    let refl_h1 = card_h * s_r * 0.14;
    pb.reset();
    pb.move_to(kgpui::Point { x: x_l, y: bottom + 2.0 });
    pb.line_to(kgpui::Point { x: x_r, y: bottom + 2.0 });
    pb.line_to(kgpui::Point { x: x_r, y: bottom + 2.0 + refl_h1 });
    pb.line_to(kgpui::Point { x: x_l, y: bottom + 2.0 + refl_h0 });
    pb.close();
    pb.fill_into(dl, ground.opacity(0.18 * alpha));

    let veil_a = kui_ui::clampf(abs(dist) * 0.17, 0.0, 0.47) * alpha;
    if veil_a > 0.005 {
        fill_proj_quad(dl, pb, cx, bottom, card_w, card_h, dist, reduce, 0.0, 0.0, 1.0, 1.0, kgpui::black().opacity(veil_a));
    }

    let top_l = bottom - card_h * s_l;
    let top_r = bottom - card_h * s_r;
    pb.reset();
    pb.move_to(kgpui::Point { x: x_l, y: top_l });
    pb.line_to(kgpui::Point { x: x_r, y: top_r });
    pb.line_to(kgpui::Point { x: x_r, y: bottom });
    pb.line_to(kgpui::Point { x: x_l, y: bottom });
    pb.close();
    pb.stroke_into(dl, 1.0, kgpui::white().opacity(0.24 * alpha));
}

fn stat_cell(ui: kui_ui::Ui&, label: const u8[:], value: const u8[:], compact: bool, p: kui::Paint) -> kui_ui::El {
    kui_ui::div(ui)
        .flex()
        .flex_col()
        .gap(2.0)
        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).whitespace_nowrap().child(kui_ui::text_el(ui, label)))
        .child(
            kui_ui::div(ui)
                .text_size(if compact { 14.0 } else { 16.0 })
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, value)),
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(sid, "stage");
    let save_eid = kui_ui::eid_child(sid, "save");
    let drag_sid = kui_ui::eid_child(sid, "drag");
    let tick_base = kui_ui::eid_child(sid, "tick");

    let container_w = kui_ui::clampf(ui.viewport_w - 48.0, 300.0, 522.0);
    let compact = container_w <= 420.0;
    let card_w = if container_w <= 342.0 { container_w * 0.54 } else { 176.0 };
    let card_h = card_w / ASPECT;
    let stage_h = card_h + 44.0;
    let drag_step = card_w * 0.66;

    var clicked_tick: i64 = -1;
    for ti in 0..TRAIL_COUNT {
        if ui.was_clicked(kui_ui::eid_index(tick_base, ti)) { clicked_tick = ti; }
    }
    let clicked_save = ui.was_clicked(save_eid);
    let stage_hovered = ui.is_hovered(stage_eid);
    let stage_clicked = ui.was_clicked(stage_eid);
    let sb = ui.bounds_of(stage_eid);

    var drag_delta: f32 = 0.0;
    var dragging = false;
    var drag_released = false;
    var was_click_only = false;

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
            drag_delta = (dr.float_val - dr.float_val2) / drag_step;
        } else if dr.bool_val {
            dr.bool_val = false;
            drag_delta = (dr.float_val - dr.float_val2) / drag_step;
            if abs(dr.float_val - dr.float_val2) > 8.0 { drag_released = true; }
            else { was_click_only = true; }
        }
    }

    var active: i64 = st.active;
    var saved_mask: i64 = 0;
    var rail_pos: f32 = st.active as f32;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = st.active;
            r.float_val = 0.0;
            r.primary_slide = kui_ui::slide_new(st.active as f32);
        }

        var target = r.int_val;
        if clicked_tick >= 0 {
            target = clicked_tick;
        } else if drag_released {
            let bias: f32 = if drag_delta > 0.0 { 0.35 } else { -0.35 };
            let cand = ((r.int_val as f32) + drag_delta + bias) as i64;
            target = kui_ui::clampf(cand as f32, 0.0, (TRAIL_COUNT - 1) as f32) as i64;
        } else if (stage_clicked || was_click_only) && sb.size.width > 1.0 {
            let rel_x = ui.mouse_pos.x - (sb.origin.x + sb.size.width * 0.5);
            if rel_x < -card_w * 0.52 && r.int_val > 0 { target = r.int_val - 1; }
            else if rel_x > card_w * 0.52 && r.int_val + 1 < TRAIL_COUNT { target = r.int_val + 1; }
        } else if ui.is_focused(stage_eid) {
            if ui.key_pressed_named("ArrowLeft") && r.int_val > 0 { target = r.int_val - 1; }
            else if ui.key_pressed_named("ArrowRight") && r.int_val + 1 < TRAIL_COUNT { target = r.int_val + 1; }
        }

        if target != r.int_val {
            r.int_val = target;
            r.primary_slide.duration(target as f32, 0.42, ui.reduced_motion);
        }

        if clicked_save {
            let bit = bit_for(r.int_val);
            let m = r.float_val as i64;
            if (m & bit) != 0 { r.float_val = (m - bit) as f32; }
            else { r.float_val = (m + bit) as f32; }
        }

        if dragging {
            let live = kui_ui::clampf((r.int_val as f32) + drag_delta, -0.3, (TRAIL_COUNT - 1) as f32 + 0.3);
            r.primary_slide.reset(live);
            rail_pos = live;
        } else {
            let rv, ra = r.primary_slide.value(ui.reduced_motion);
            rail_pos = rv;
            if ra { needs_raf = true; }
        }

        active = r.int_val;
        saved_mask = r.float_val as i64;
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.active = active;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = container_w * 0.5;
    let baseline = 12.0 + card_h;

    var pass: i64 = 3;
    while pass >= 0 {
        for ci in 0..TRAIL_COUNT {
            let dist = (ci as f32) - rail_pos;
            let ad = abs(dist);
            let bucket: i64 = if ad < 0.5 { 0 } else if ad < 1.5 { 1 } else if ad < 2.4 { 2 } else { 3 };
            if bucket == pass && ad < CARD_FADE_EDGE {
                let alpha = kui_ui::clamp01((CARD_FADE_EDGE - ad) / (CARD_FADE_EDGE - 2.0));
                paint_trail_card(dl, pb, ci, cx, baseline, card_w, card_h, dist, ui.reduced_motion, alpha);
            }
        }
        pass -= 1;
    }

    let stage = kui_ui::div(ui)
        .id_u64(stage_eid)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Hiking photos", "徒步风景"))
        .w(container_w)
        .h(stage_h)
        .overflow_hidden()
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, container_w, stage_h, dl.vertices));

    let caption = kui_ui::div(ui)
        .w(container_w)
        .flex()
        .flex_col()
        .items_center()
        .gap(2.0)
        .child(kui_ui::div(ui).text_size(18.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, trail_name(ui, active))))
        .child(kui_ui::div(ui).text_size(14.0).text_color(p.secondary).child(kui_ui::text_el(ui, trail_location(ui, active))));

    var ticks = kui_ui::div(ui).w(container_w).flex().items_center().justify_center().gap(2.0);
    for tki in 0..TRAIL_COUNT {
        let sel = tki == active;
        let tkeid = kui_ui::eid_index(tick_base, tki);
        ticks = ticks.child(
            kui_ui::div(ui)
                .id_u64(tkeid)
                .role(kgpui::Role.Button)
                .aria_label(trail_name(ui, tki))
                .w(18.0)
                .h(22.0)
                .flex()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w(if sel { 12.0 } else { 5.0 })
                        .h(5.0)
                        .rounded_full()
                        .bg(if sel { p.ink } else { p.faint.opacity(0.48) }),
                ),
        );
    }

    let is_saved = (saved_mask & bit_for(active)) != 0;
    let save_lbl = if is_saved { kui::tr(ui, "Saved", "已收藏") } else { kui::tr(ui, "Save hike", "收藏路线") };

    let stats_row = kui_ui::div(ui)
        .flex()
        .items_center()
        .gap(if compact { 14.0 } else { 22.0 })
        .child(stat_cell(ui, kui::tr(ui, "Round trip", "往返"), trail_distance(active), compact, p))
        .child(stat_cell(ui, kui::tr(ui, "Elevation gain", "爬升"), trail_ascent(active), compact, p))
        .child(stat_cell(ui, kui::tr(ui, "Best light", "最佳光线"), trail_light(ui, active), compact, p));

    let save_btn = kui_ui::div(ui)
        .id_u64(save_eid)
        .role(kgpui::Role.Button)
        .aria_label(save_lbl)
        .h(36.0)
        .px_pad(14.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(save_eid) { p.hover } else { p.panel })
        .flex()
        .items_center()
        .gap(8.0)
        .flex_none()
        .cursor_pointer()
        .text_size(14.0)
        .font_medium()
        .text_color(p.ink)
        .whitespace_nowrap()
        .child(kui::glyph_icon(ui, if is_saved { kui::Glyph.Check } else { kui::Glyph.Pin }, 15.0, p.ink))
        .child(kui_ui::text_el(ui, save_lbl));

    var footer = kui_ui::div(ui)
        .w(container_w)
        .flex()
        .gap(12.0)
        .child(stats_row)
        .child(save_btn);
    if compact {
        footer = footer.flex_col().items_start();
    } else {
        footer = footer.items_center().justify_between();
    }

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
                .w(container_w)
                .flex()
                .flex_col()
                .gap(16.0)
                .child(stage)
                .child(caption)
                .child(ticks)
                .child(footer),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-cover-flow-demo");
    render(st, ui)
}
