// CardStack — Swipeable/clickable decision deck with stack depth springs, drag stamps, undo, and redeal.
// Source-to-source pure-K port of KUI `components/card_stack.rs` and `extra_story/media.rs`.

namespace kui_card_stack;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let CARD_COUNT: i64 = 6;
let CARD_HEIGHT: f32 = 304.0;
let STAGE_PEEK: f32 = 24.0;
let VISIBLE: i64 = 4;
let SHRINK: f32 = 0.05;
let PEEK: f32 = 12.0;
let LIFT: f32 = 0.4;
let LIFT_DISTANCE: f32 = 160.0;
let STAMP_DEAD: f32 = 16.0;
let STAMP_FULL: f32 = 96.0;
let FREE_Y: f32 = 48.0;
let STRETCH_Y: f32 = 140.0;

struct State {
    id_str: const u8[:],
    index: i64 = 0,
}

fn new(id: const u8[:] = "kui-card-stack") -> State {
    State {
        id_str: id,
        index: 0,
    }
}

fn card_code(idx: i64) -> const u8[:] {
    if idx == 0 { return "LIS"; }
    if idx == 1 { return "CPH"; }
    if idx == 2 { return "OPO"; }
    if idx == 3 { return "KIX"; }
    if idx == 4 { return "EDI"; }
    "SVQ"
}

fn card_date(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "14–17 Oct", "10 月 14–17 日"); }
    if idx == 1 { return kui::tr(ui, "21–24 Oct", "10 月 21–24 日"); }
    if idx == 2 { return kui::tr(ui, "14–17 Oct", "10 月 14–17 日"); }
    if idx == 3 { return kui::tr(ui, "3–9 Nov", "11 月 3–9 日"); }
    if idx == 4 { return kui::tr(ui, "18–21 Nov", "11 月 18–21 日"); }
    kui::tr(ui, "25–28 Nov", "11 月 25–28 日")
}

fn card_title(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Lisbon", "里斯本"); }
    if idx == 1 { return kui::tr(ui, "Copenhagen", "哥本哈根"); }
    if idx == 2 { return kui::tr(ui, "Porto", "波尔图"); }
    if idx == 3 { return kui::tr(ui, "Kyoto", "京都"); }
    if idx == 4 { return kui::tr(ui, "Edinburgh", "爱丁堡"); }
    kui::tr(ui, "Seville", "塞维利亚")
}

fn card_subtitle(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Portugal", "葡萄牙"); }
    if idx == 1 { return kui::tr(ui, "Denmark", "丹麦"); }
    if idx == 2 { return kui::tr(ui, "Portugal", "葡萄牙"); }
    if idx == 3 { return kui::tr(ui, "Japan", "日本"); }
    if idx == 4 { return kui::tr(ui, "Scotland", "苏格兰"); }
    kui::tr(ui, "Spain", "西班牙")
}

fn card_pitch(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Tiled hills, long lunches, and a riverside workshop space for 18.", "山丘绵延、午宴悠长，还有一间可容 18 人的河畔工坊。"); }
    if idx == 1 { return kui::tr(ui, "Harbour saunas, bikes for everyone, and a studio loft in Nørrebro.", "港口桑拿、人手一辆单车，还有诺雷布罗的阁楼工作室。"); }
    if idx == 2 { return kui::tr(ui, "A river-view warehouse by day and dinners in Ribeira by night.", "白天是河景仓库，夜晚在里贝拉区晚餐。"); }
    if idx == 3 { return kui::tr(ui, "Temple mornings, ryokan evenings, and a long flight to earn them.", "寺院的清晨、旅店的夜晚，还有一段配得上它们的长途飞行。"); }
    if idx == 4 { return kui::tr(ui, "Museum afternoons, a rehearsal room with a view of the castle.", "博物馆的午后，还有一间望得见城堡的排练室。"); }
    kui::tr(ui, "Courtyard tapas and a rooftop session under the lights.", "庭院里的塔帕斯，还有华灯之下的天台会议。")
}

fn card_flight(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "3h 35m direct from Berlin", "3 小时 35 分柏林直达"); }
    if idx == 1 { return kui::tr(ui, "1h 10m direct from Berlin", "1 小时 10 分柏林直达"); }
    if idx == 2 { return kui::tr(ui, "3h 20m direct from Berlin", "3 小时 20 分柏林直达"); }
    if idx == 3 { return kui::tr(ui, "15h 40m with one stop", "15 小时 40 分，中转一次"); }
    if idx == 4 { return kui::tr(ui, "2h 25m direct from Berlin", "2 小时 25 分柏林直达"); }
    kui::tr(ui, "3h 55m with one stop", "3 小时 55 分，中转一次")
}

fn card_weather(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "22° and mostly sunny", "22°，晴间多云"); }
    if idx == 1 { return kui::tr(ui, "11° with light rain", "11°，小雨"); }
    if idx == 2 { return kui::tr(ui, "19° and clear", "19°，晴"); }
    if idx == 3 { return kui::tr(ui, "17° and dry", "17°，干燥"); }
    if idx == 4 { return kui::tr(ui, "8° and windy", "8°，有风"); }
    kui::tr(ui, "18° and sunny", "18°，晴")
}

fn card_budget(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "From €780 per person", "每人 €780 起"); }
    if idx == 1 { return kui::tr(ui, "From €1,140 per person", "每人 €1,140 起"); }
    if idx == 2 { return kui::tr(ui, "From €690 per person", "每人 €690 起"); }
    if idx == 3 { return kui::tr(ui, "From €2,380 per person", "每人 €2,380 起"); }
    if idx == 4 { return kui::tr(ui, "From €520 per person", "每人 €520 起"); }
    kui::tr(ui, "From €460 per person", "每人 €460 起")
}

fn resist_y(raw: f32) -> f32 {
    let dist = abs(raw);
    if dist <= FREE_Y { return raw; }
    let sign: f32 = if raw < 0.0 { -1.0 } else { 1.0 };
    sign * (FREE_Y + (1.0 - 1.0 / ((dist - FREE_Y) * 0.55 / STRETCH_Y + 1.0)) * STRETCH_Y)
}

fn ramp(val: f32, dead: f32, full: f32) -> f32 {
    kui_ui::clamp01((val - dead) / (full - dead))
}

fn shade_opacity(depth: f32) -> f32 {
    kui_ui::clamp01(kui_ui::clampf(depth, 0.0, 2.0) / 2.0)
}

fn bit_for(idx: i64) -> i64 {
    var b: i64 = 1;
    for _ in 0..idx { b *= 2; }
    b
}

fn render_card_face(
    ui: kui_ui::Ui&,
    idx: i64,
    s: f32,
    shade: f32,
    keep: f32,
    pass: f32,
    is_front: bool,
    choose_label: const u8[:],
    skip_label: const u8[:],
    p: kui::Paint,
    radius: f32,
) -> kui_ui::El {
    var face = kui_ui::div(ui)
        .w_full()
        .h_full()
        .overflow_hidden()
        .border_1()
        .border_color(p.line)
        .rounded(radius)
        .bg(p.panel)
        .relative()
        .flex()
        .flex_col()
        .px_pad(20.0 * s)
        .py_pad(20.0 * s);

    if is_front {
        face = face
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex()
                    .justify_between()
                    .text_size(12.0 * s)
                    .text_color(p.faint)
                    .child(kui_ui::text_el(ui, card_code(idx)))
                    .child(kui_ui::text_el(ui, card_date(ui, idx))),
            )
            .child(
                kui_ui::div(ui)
                    .mt(18.0 * s)
                    .flex()
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .text_size(34.0 * s)
                            .font_medium()
                            .text_color(p.ink)
                            .child(kui_ui::text_el(ui, card_title(ui, idx))),
                    )
                    .child(
                        kui_ui::div(ui)
                            .mt(2.0 * s)
                            .text_size(14.0 * s)
                            .text_color(p.secondary)
                            .child(kui_ui::text_el(ui, card_subtitle(ui, idx))),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .mt(10.0 * s)
                    .text_size(13.5 * s)
                    .text_color(p.secondary)
                    .child(kui_ui::text_el(ui, card_pitch(ui, idx))),
            )
            .child(
                kui_ui::div(ui)
                    .mt(14.0 * s)
                    .pt(14.0 * s)
                    .border_t_1()
                    .border_color(p.line)
                    .flex()
                    .flex_col()
                    .gap(6.0 * s)
                    .child(
                        kui_ui::div(ui)
                            .flex()
                            .items_center()
                            .gap(8.0 * s)
                            .child(kui::glyph_icon(ui, kui::Glyph.Plane, 15.0 * s, p.faint))
                            .child(kui_ui::div(ui).text_size(13.5 * s).text_color(p.ink).child(kui_ui::text_el(ui, card_flight(ui, idx)))),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex()
                            .items_center()
                            .gap(8.0 * s)
                            .child(kui::glyph_icon(ui, kui::Glyph.Sun, 15.0 * s, p.faint))
                            .child(kui_ui::div(ui).text_size(13.5 * s).text_color(p.ink).child(kui_ui::text_el(ui, card_weather(ui, idx)))),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex()
                            .items_center()
                            .gap(8.0 * s)
                            .child(kui::glyph_icon(ui, kui::Glyph.Wallet, 15.0 * s, p.faint))
                            .child(kui_ui::div(ui).text_size(13.5 * s).text_color(p.ink).child(kui_ui::text_el(ui, card_budget(ui, idx)))),
                    ),
            );
    } else {
        // Back peeking cards render crisp silhouette + subtle peeking bottom accent bar (no obscured colliding text)
        face = face.justify_end().child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::div(ui).w(48.0 * s).h(4.0).rounded_full().bg(p.line))
                .child(kui_ui::div(ui).w(24.0 * s).h(4.0).rounded_full().bg(p.line)),
        );
    }

    if shade > 0.002 {
        face = face.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w_full()
                .h_full()
                .bg(kgpui::black().opacity(0.22 * shade)),
        );
    }

    var wrap = kui_ui::div(ui).relative().w_full().h_full().child(face);

    if keep > 0.01 {
        let keep_bdr = kui_ui::mix_color(p.line, p.success, 0.45);
        let keep_bg = kui_ui::mix_color(p.panel, p.success, 0.12);
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .top(16.0)
                .left(16.0)
                .h(32.0)
                .pl(10.0)
                .pr(12.0)
                .rounded(radius)
                .border_1()
                .border_color(keep_bdr)
                .bg(keep_bg)
                .opacity(keep)
                .flex()
                .items_center()
                .gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.success))
                .child(
                    kui_ui::div(ui)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, choose_label)),
                ),
        );
    }

    if pass > 0.01 {
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .top(16.0)
                .right(16.0)
                .h(32.0)
                .pl(10.0)
                .pr(12.0)
                .rounded(radius)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .opacity(pass)
                .flex()
                .items_center()
                .gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary))
                .child(
                    kui_ui::div(ui)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, skip_label)),
                ),
        );
    }

    wrap
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(sid, "stage");
    let skip_eid = kui_ui::eid_child(sid, "skip");
    let undo_eid = kui_ui::eid_child(sid, "undo");
    let choose_eid = kui_ui::eid_child(sid, "choose");
    let reset_eid = kui_ui::eid_child(sid, "reset");
    let fly_sid = kui_ui::eid_child(sid, "fly");
    let drag_sid = kui_ui::eid_child(sid, "drag");
    let slot_base = kui_ui::eid_child(sid, "slot");

    let skip_lbl = kui::tr(ui, "Skip", "跳过");
    let choose_lbl = kui::tr(ui, "Shortlist", "收藏");
    let undo_lbl = kui::tr(ui, "Undo", "撤销");
    let empty_title = kui::tr(ui, "Shortlist ready", "收藏清单已就绪");
    let empty_none = kui::tr(ui, "Nothing shortlisted yet", "还没有收藏");
    let empty_action = kui::tr(ui, "Start over", "重新开始");

    let width = kui_ui::clampf(ui.viewport_w - 48.0, 280.0, 320.0);

    let clicked_skip = ui.was_clicked(skip_eid);
    let clicked_undo = ui.was_clicked(undo_eid);
    let clicked_choose = ui.was_clicked(choose_eid);
    let clicked_reset = ui.was_clicked(reset_eid);
    let stage_hovered = ui.is_hovered(stage_eid);

    var drag_dx: f32 = 0.0;
    var drag_dy: f32 = 0.0;
    var dragging = false;
    var drag_decision: i64 = 0;

    {
        let dr .= ui.state_of(drag_sid);
        if ui.mouse_down_left && (stage_hovered || dr.bool_val) {
            if !dr.bool_val {
                dr.bool_val = true;
                dr.float_val = ui.mouse_pos.x;
                dr.float_val2 = ui.mouse_pos.y;
                dr.scroll_x = 0.0;
                dr.scroll_y = 0.0;
            } else {
                dr.scroll_x = ui.mouse_pos.x - dr.float_val;
                dr.scroll_y = resist_y(ui.mouse_pos.y - dr.float_val2);
            }
            dragging = true;
            drag_dx = dr.scroll_x;
            drag_dy = dr.scroll_y;
        } else if dr.bool_val {
            dr.bool_val = false;
            if abs(dr.scroll_x) > width * 0.30 {
                drag_decision = if dr.scroll_x < 0.0 { -1 } else { 1 };
            }
            dr.scroll_x = 0.0;
            dr.scroll_y = 0.0;
        }
    }

    var idx: i64 = 0;
    var kept_mask: i64 = 0;
    var depth_base: f32 = 0.0;
    var flying_idx: i64 = -1;
    var fly_x: f32 = 0.0;
    var fly_y: f32 = 0.0;
    var fly_op: f32 = 0.0;
    var needs_raf = false;

    var decide_dir: i64 = 0;
    if clicked_skip || drag_decision == -1 { decide_dir = -1; }
    else if clicked_choose || drag_decision == 1 { decide_dir = 1; }
    else if ui.is_focused(stage_eid) {
        if ui.key_pressed_named("ArrowLeft") { decide_dir = -1; }
        else if ui.key_pressed_named("ArrowRight") { decide_dir = 1; }
    }

    let do_undo = clicked_undo || (ui.is_focused(stage_eid) && ui.key_pressed_named("Backspace"));

    var launched_card: i64 = -1;
    var launched_dir: i64 = 0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.float_val = 0.0;
            r.primary_slide = kui_ui::slide_new(0.0);
        }

        if clicked_reset {
            r.int_val = 0;
            r.float_val = 0.0;
            r.primary_slide.duration(0.0, 0.35, ui.reduced_motion);
        } else if do_undo && r.int_val > 0 {
            r.int_val -= 1;
            let bit = bit_for(r.int_val);
            let mask_i = r.float_val as i64;
            if (mask_i & bit) != 0 {
                r.float_val = (mask_i - bit) as f32;
            }
            r.primary_slide.duration(r.int_val as f32, 0.35, ui.reduced_motion);
        } else if decide_dir != 0 && r.int_val < CARD_COUNT {
            launched_card = r.int_val;
            launched_dir = decide_dir;
            let bit = bit_for(r.int_val);
            let mask_i = r.float_val as i64;
            if decide_dir > 0 && (mask_i & bit) == 0 {
                r.float_val = (mask_i + bit) as f32;
            }
            r.int_val += 1;
            r.primary_slide.duration(r.int_val as f32, 0.35, ui.reduced_motion);
        }

        idx = r.int_val;
        kept_mask = r.float_val as i64;
        let dv, da = r.primary_slide.value(ui.reduced_motion);
        depth_base = dv;
        if da { needs_raf = true; }
    }

    {
        let fr .= ui.state_of(fly_sid);
        if !fr.initialized {
            fr.initialized = true;
            fr.int_val = -1;
            fr.primary_slide = kui_ui::slide_new(0.0);
            fr.secondary_slide = kui_ui::slide_new(0.0);
            fr.hover_slide = kui_ui::slide_new(0.0);
        }
        if launched_card >= 0 && !ui.reduced_motion {
            fr.int_val = launched_card;
            fr.primary_slide.reset(drag_dx);
            fr.secondary_slide.reset(drag_dy);
            fr.hover_slide.reset(1.0);
            fr.primary_slide.duration((launched_dir as f32) * width * 1.45, 0.42, false);
            fr.secondary_slide.duration(-56.0, 0.42, false);
            fr.hover_slide.duration(0.0, 0.24, false);
        }
        if clicked_reset || do_undo {
            fr.int_val = -1;
        }
        if fr.int_val >= 0 {
            let fx, fa = fr.primary_slide.value(ui.reduced_motion);
            let fy, fb = fr.secondary_slide.value(ui.reduced_motion);
            let fo, fc = fr.hover_slide.value(ui.reduced_motion);
            fly_x = fx;
            fly_y = fy;
            fly_op = kui_ui::clamp01(fo);
            if fa || fb || fc {
                flying_idx = fr.int_val;
                needs_raf = true;
            } else {
                fr.int_val = -1;
            }
        }
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.index = idx;
    let stack_done = idx >= CARD_COUNT;
    let can_undo = idx > 0;
    let drag_lift = if dragging && !stack_done {
        kui_ui::clamp01(sqrt(drag_dx * drag_dx + drag_dy * drag_dy * 0.25) / LIFT_DISTANCE) * LIFT
    } else {
        0.0
    };

    var stage = kui_ui::div(ui)
        .id_u64(stage_eid)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Offsite destinations", "团建目的地"))
        .relative()
        .w(width)
        .h(CARD_HEIGHT + STAGE_PEEK)
        .cursor_pointer();

    if stack_done && flying_idx < 0 {
        var kept_buf: u8[>..] = [];
        for ki in 0..CARD_COUNT {
            if (kept_mask & bit_for(ki)) != 0 {
                if kept_buf.len > 0 { kept_buf.append(", "); }
                kept_buf.append(card_title(ui, ki));
            }
        }
        let again_btn = kui_ui::div(ui)
            .id_u64(reset_eid)
            .role(kgpui::Role.Button)
            .aria_label(empty_action)
            .h(36.0)
            .px_pad(16.0)
            .rounded(radius)
            .border_1()
            .border_color(p.line)
            .bg(if ui.is_hovered(reset_eid) { p.tray } else { p.panel })
            .flex()
            .items_center()
            .gap(8.0)
            .cursor_pointer()
            .text_size(14.0)
            .font_medium()
            .text_color(p.ink)
            .whitespace_nowrap()
            .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.ink))
            .child(kui_ui::text_el(ui, empty_action));

        var note_el = if kept_buf.len == 0 {
            kui_ui::text_el(ui, empty_none)
        } else {
            kui_ui::text_el(ui, kept_buf)
        };

        stage = stage.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(width)
                .h(CARD_HEIGHT)
                .rounded(radius)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .px_pad(24.0)
                .flex()
                .flex_col()
                .items_center()
                .justify_center()
                .gap(12.0)
                .child(kui_ui::div(ui).text_size(16.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, empty_title)))
                .child(kui_ui::div(ui).max_w(240.0).text_center().text_size(14.0).text_color(p.secondary).child(note_el))
                .child(again_btn),
        );
    } else {
        var end_i = idx + VISIBLE;
        if end_i > CARD_COUNT { end_i = CARD_COUNT; }
        var j = end_i - 1;
        while j >= idx {
            let is_top = j == idx;
            var raw_depth = (j as f32) - depth_base;
            if !is_top { raw_depth -= drag_lift; }
            if raw_depth < 0.0 { raw_depth = 0.0; }
            let scale = 1.0 - SHRINK * raw_depth;
            let inset = width * SHRINK * raw_depth * 0.5;
            let drop = PEEK * raw_depth + CARD_HEIGHT * SHRINK * raw_depth;
            let presence = kui_ui::clamp01(3.0 - raw_depth);
            let ox = if is_top && dragging { drag_dx } else { 0.0 };
            let oy = if is_top && dragging { drag_dy } else { 0.0 };
            let shade = if is_top { 0.0 } else { shade_opacity(raw_depth) };
            let keep = if is_top { ramp(ox, STAMP_DEAD, STAMP_FULL) } else { 0.0 };
            let pass = if is_top { ramp(-ox, STAMP_DEAD, STAMP_FULL) } else { 0.0 };

            let card_box = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(slot_base, j))
                .absolute()
                .top(drop + oy)
                .left(inset + ox)
                .w(width * scale)
                .h(CARD_HEIGHT * scale)
                .opacity(presence)
                .child(render_card_face(ui, j, scale, shade, keep, pass, is_top, choose_lbl, skip_lbl, p, radius));
            stage = stage.child(card_box);
            j -= 1;
        }

        if flying_idx >= 0 && flying_idx < CARD_COUNT && fly_op > 0.01 {
            let keep_f = ramp(fly_x, STAMP_DEAD, STAMP_FULL);
            let pass_f = ramp(-fly_x, STAMP_DEAD, STAMP_FULL);
            let fly_box = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "flying"))
                .absolute()
                .top(fly_y)
                .left(fly_x)
                .w(width)
                .h(CARD_HEIGHT)
                .opacity(fly_op)
                .child(render_card_face(ui, flying_idx, 1.0, 0.0, keep_f, pass_f, true, choose_lbl, skip_lbl, p, radius));
            stage = stage.child(fly_box);
        }
    }

    let skip_btn = kui_ui::div(ui)
        .id_u64(skip_eid)
        .role(kgpui::Role.Button)
        .aria_label(skip_lbl)
        .h(44.0)
        .px_pad(16.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(skip_eid) && !stack_done { p.tray } else { p.panel })
        .opacity(if stack_done { 0.42 } else { 1.0 })
        .flex()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .text_size(14.0)
        .font_medium()
        .text_color(p.ink)
        .whitespace_nowrap()
        .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, p.ink))
        .child(kui_ui::text_el(ui, skip_lbl));

    let undo_btn = kui_ui::div(ui)
        .id_u64(undo_eid)
        .role(kgpui::Role.Button)
        .aria_label(undo_lbl)
        .h(44.0)
        .px_pad(14.0)
        .rounded(radius)
        .bg(if ui.is_hovered(undo_eid) && can_undo { p.hover } else { kgpui::transparent_black() })
        .opacity(if can_undo { 1.0 } else { 0.42 })
        .flex()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .text_size(14.0)
        .font_medium()
        .text_color(p.secondary)
        .whitespace_nowrap()
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 16.0, p.secondary))
        .child(kui_ui::text_el(ui, undo_lbl));

    let choose_btn = kui_ui::div(ui)
        .id_u64(choose_eid)
        .role(kgpui::Role.Button)
        .aria_label(choose_lbl)
        .h(44.0)
        .px_pad(16.0)
        .rounded(radius)
        .border_1()
        .border_color(p.bright)
        .bg(if ui.is_hovered(choose_eid) && !stack_done { kui::primary_hover(p, 0.12) } else { p.bright })
        .opacity(if stack_done { 0.42 } else { 1.0 })
        .flex()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .text_size(14.0)
        .font_medium()
        .text_color(p.inverse)
        .whitespace_nowrap()
        .child(kui::glyph_icon(ui, kui::Glyph.Check, 16.0, p.inverse))
        .child(kui_ui::text_el(ui, choose_lbl));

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
                .gap(20.0)
                .child(stage)
                .child(
                    kui_ui::div(ui)
                        .w(width)
                        .flex()
                        .flex_wrap()
                        .gap(8.0)
                        .justify_center()
                        .child(skip_btn)
                        .child(undo_btn)
                        .child(choose_btn),
                ),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-card-stack-demo");
    render(st, ui)
}
