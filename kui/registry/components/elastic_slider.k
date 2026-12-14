// ElasticSlider — A single-value slider with elastic overscroll, optional side icons, clickable marks and a trailing value bubble.
// Source-to-source pure-K port of KUI `registry/src/components/elastic_slider.rs` & `extra_story/inputs.rs`.

namespace kui_elastic_slider;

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

struct ElasticChanged {
    changed: bool = false,
    value: f64 = 0.0,
}

struct ElasticMark {
    value: f64,
    label: const u8[:],
}

struct ElasticSlider {
    id_str: const u8[:],
    label: const u8[:],
    min_val: f64 = 0.0,
    max_val: f64 = 100.0,
    step: f64 = 1.0,
    value: f64 = 50.0,
    suffix: const u8[:] = "",
    has_icons: bool = false,
    start_icon: kui::Glyph = kui::Glyph.Minus,
    end_icon: kui::Glyph = kui::Glyph.Plus,
    width: f32 = 440.0,
}

fn new(id: const u8[:], label: const u8[:], min_val: f64, max_val: f64, step: f64, val: f64, suffix: const u8[:]) -> ElasticSlider {
    ElasticSlider {
        id_str: id,
        label: label,
        min_val: min_val,
        max_val: max_val,
        step: max(0.0001, step),
        value: min(max_val, max(min_val, val)),
        suffix: suffix,
        has_icons: false,
        start_icon: kui::Glyph.Minus,
        end_icon: kui::Glyph.Plus,
        width: 440.0,
    }
}

fn with_icons(s: ElasticSlider, start_g: kui::Glyph, end_g: kui::Glyph) -> ElasticSlider {
    ElasticSlider { has_icons: true, start_icon: start_g, end_icon: end_g, ..s }
}

fn format_elastic(v: f64, suffix: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    let r0 = round(v) as i64;
    if abs(v - r0) < 0.001 {
        format(out, r0, suffix);
    } else {
        let v100 = round(v * 100.0) as i64;
        let whole = v100 / 100;
        let frac = abs(v100 % 100);
        if frac % 10 == 0 {
            format(out, whole, ".", frac / 10, suffix);
        } else if frac < 10 {
            format(out, whole, ".0", frac, suffix);
        } else {
            format(out, whole, ".", frac, suffix);
        }
    }
    out
}

fn render(s: ElasticSlider&, ui: kui_ui::Ui&, marks: const ElasticMark[:]) -> kui_ui::El, ElasticChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(s.id_str);
    let track_id = kui_ui::eid_child(base, "track");
    let thumb_id = kui_ui::eid_child(base, "thumb");
    let anim_id = kui_ui::eid_child(base, "anim");

    let span = max(0.0001, s.max_val - s.min_val);
    let tb = ui.bounds_of(track_id);
    let rail_w: f32 = if tb.size.width > 24.0 { tb.size.width - 22.0 } else { max(120.0, s.width - 22.0) };
    let rail_left: f32 = tb.origin.x + 11.0;

    var changed = false;

    // Clickable marks
    for mi in 0..marks.len {
        let mid = kui_ui::eid_index(kui_ui::eid_child(base, "mark"), mi);
        if ui.was_clicked(mid) {
            let mv = min(s.max_val, max(s.min_val, marks[mi].value));
            if abs(mv - s.value) > 0.0001 {
                s.value = mv;
                changed = true;
            }
            let st .= ui.state_of(anim_id);
            st.clock.restart(rm);
        }
    }

    // Pointer drag / click with detent snapping and elastic edge overscroll
    var dragging = false;
    var stretch_frac: f32 = -999.0;
    let is_pressing = ui.mouse_down_left && (ui.dragging_eid == track_id || ui.dragging_eid == thumb_id);
    let is_clicked = ui.was_clicked(track_id) || ui.was_clicked(thumb_id);
    if (is_pressing || is_clicked) && tb.size.width > 24.0 {
        dragging = is_pressing;
        let raw_f = ((ui.mouse_pos.x - rail_left) / max(1.0, rail_w)) as f64;
        var raw_v = s.min_val + raw_f * span;

        if marks.len > 0 {
            let tol = span * 8.0 / max(1.0, rail_w);
            var best_d = tol + 1.0;
            for mk in marks {
                let d = abs(mk.value - raw_v);
                if d <= tol && d < best_d {
                    best_d = d;
                    raw_v = mk.value;
                }
            }
        }

        let clamped = min(s.max_val, max(s.min_val, raw_v));
        let outside = (raw_v - clamped) / span * rail_w;
        let resistance = if rm { 0.0 } else { outside * 0.55 / (1.0 + abs(outside) * 0.55 / 9.0) };
        stretch_frac = (((clamped - s.min_val) / span) + resistance / rail_w) as f32;

        let snapped = min(s.max_val, max(s.min_val, s.min_val + round((raw_v - s.min_val) / s.step) * s.step));
        if abs(snapped - s.value) > 0.0001 {
            s.value = snapped;
            changed = true;
        }
        if !is_pressing {
            let st .= ui.state_of(anim_id);
            st.clock.restart(rm);
        }
    }

    // Keyboard control on thumb
    if ui.is_focused(thumb_id) {
        var next = s.value;
        var hit = false;
        if ui.key_pressed_named("Left") || ui.key_pressed_named("Down") { next = s.value - s.step; hit = true; }
        else if ui.key_pressed_named("Right") || ui.key_pressed_named("Up") { next = s.value + s.step; hit = true; }
        else if ui.key_pressed_named("Home") { next = s.min_val; hit = true; }
        else if ui.key_pressed_named("End") { next = s.max_val; hit = true; }
        if hit {
            let snapped = min(s.max_val, max(s.min_val, s.min_val + round((next - s.min_val) / s.step) * s.step));
            if abs(snapped - s.value) > 0.0001 {
                s.value = snapped;
                changed = true;
            }
            let st .= ui.state_of(anim_id);
            st.clock.restart(rm);
        }
    }

    let target_f = ((s.value - s.min_val) / span) as f32;
    var disp_f = target_f;
    var bubble_lift: f32 = 0.0;
    var need_anim = false;
    {
        let st .= ui.state_of(anim_id);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(target_f);
            st.secondary_slide = kui_ui::slide_snappy(0.0);
        }
        if dragging && stretch_frac > -100.0 {
            st.primary_slide.reset(stretch_frac);
        } else {
            st.primary_slide.duration(target_f, 0.26, rm);
        }
        let lt, la = st.clock.time(0.70, rm);
        let show = dragging || (lt < 0.70 && la) || ui.is_focus_visible(thumb_id);
        st.secondary_slide.duration(if show { 1.0 } else { 0.0 }, if show { 0.26 } else { 0.16 }, rm);
        let fv, fa = st.primary_slide.value(rm);
        let bv, ba = st.secondary_slide.value(rm);
        disp_f = fv;
        bubble_lift = kui_ui::clamp01(bv);
        if fa || ba || la { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let val_str = format_elastic(s.value, s.suffix);
    let end_f = kui_ui::clamp01(disp_f);

    var rail = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(34.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(14.0)
                .w_full()
                .h(5.0)
                .rounded_full()
                .bg(p.hover)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(14.0)
                .w(end_f * rail_w)
                .h(5.0)
                .rounded_full()
                .bg(p.bright)
        );

    for mk in marks {
        let mf = kui_ui::clamp01(((mk.value - s.min_val) / span) as f32);
        rail = rail.child(
            kui_ui::div(ui)
                .absolute()
                .left(mf * rail_w - 1.0)
                .top(12.0)
                .w(2.0)
                .h(9.0)
                .bg(p.faint)
        );
    }

    let grow_f: f32 = if dragging { 0.16 * bubble_lift } else { 0.0 };
    let side: f32 = 22.0 * (1.0 + grow_f);
    if bubble_lift > 0.02 {
        let bw: f32 = max(44.0, (val_str.len as f32) * 8.4 + 16.0);
        let cx = kui_ui::clampf(disp_f * rail_w, bw * 0.5, max(bw * 0.5, rail_w - bw * 0.5));
        rail = rail.child(
            kui_ui::div(ui)
                .absolute()
                .left(cx - bw * 0.5)
                .top(-28.0 + (1.0 - bubble_lift) * 5.0)
                .h(26.0)
                .w(bw)
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(r)
                .bg(p.bright)
                .opacity(bubble_lift)
                .child(kui_ui::text_el(ui, val_str).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap())
        );
    }

    rail = rail.child(
        kui_ui::div(ui)
            .id_u64(thumb_id)
            .role(kgpui::Role.Slider)
            .aria_label(s.label)
            .tab_index(0)
            .absolute()
            .top(16.5 - side * 0.5)
            .left(disp_f * rail_w - side * 0.5)
            .size(side)
            .rounded_full()
            .bg(p.panel)
            .border_1()
            .border_color(if dragging { p.bright } else { p.faint })
            .shadow_sm()
            .cursor_pointer()
            .focus_ring(p.focus)
    );

    let slider_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, s.label).text_size(14.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, val_str).text_size(14.0).font_mono().text_color(p.secondary).whitespace_nowrap().flex_none())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(track_id)
                .relative()
                .w_full()
                .h(34.0)
                .px_pad(11.0)
                .cursor_pointer()
                .child(rail)
        );

    var top_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(12.0);
    if s.has_icons {
        top_row = top_row.child(
            kui_ui::div(ui).pt(22.0).flex_none().child(kui::glyph_icon(ui, s.start_icon, 18.0, p.secondary))
        );
    }
    top_row = top_row.child(slider_col);
    if s.has_icons {
        top_row = top_row.child(
            kui_ui::div(ui).pt(22.0).flex_none().child(kui::glyph_icon(ui, s.end_icon, 18.0, p.secondary))
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .gap(2.0)
        .child(top_row);

    if marks.len > 0 {
        let pad_x: f32 = if s.has_icons { 42.0 } else { 11.0 };
        var marks_row = kui_ui::div(ui)
            .w_full()
            .px_pad(pad_x)
            .flex_row()
            .items_center()
            .justify_between();
        for mi in 0..marks.len {
            let mk = marks[mi];
            let mid = kui_ui::eid_index(kui_ui::eid_child(base, "mark"), mi);
            let active = abs(s.value - mk.value) < 0.02;
            marks_row = marks_row.child(
                kui_ui::div(ui)
                    .id_u64(mid)
                    .role(kgpui::Role.Button)
                    .aria_label(mk.label)
                    .tab_index(0)
                    .h(22.0)
                    .px_pad(6.0)
                    .rounded(r)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(
                        kui_ui::text_el(ui, mk.label)
                            .text_size(12.0)
                            .font_medium()
                            .text_color(if active { p.ink } else { p.faint })
                            .whitespace_nowrap()
                    )
            );
        }
        root = root.child(marks_row);
    }

    return root, ElasticChanged { changed: changed, value: s.value };
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let card_w: f32 = min(480.0, max(320.0, ui.viewport_w - 48.0));

    let st_id = kui_ui::eid_hash("demo:elastic-slider:state");
    var vol_v: f64 = 68.0;
    var rate_v: f64 = 1.0;
    {
        let st .= ui.state_of(st_id);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 68.0;
            st.float_val2 = 1.0;
        }
        vol_v = st.float_val;
        rate_v = max(0.25, st.float_val2 as f64);
    }

    let no_marks: ElasticMark[0] = [];
    let speed_marks: ElasticMark[4] = [
        ElasticMark { value: 0.5, label: "0.5×" },
        ElasticMark { value: 1.0, label: "1×" },
        ElasticMark { value: 1.5, label: "1.5×" },
        ElasticMark { value: 2.0, label: "2×" },
    ];

    var vol = new("elastic-volume", kui::tr(ui, "Volume", "音量"), 0.0, 100.0, 1.0, vol_v, "%");
    vol.width = card_w - 40.0;
    let vol_el, _ = vol.render(ui, no_marks);

    var speed = new("elastic-speed", kui::tr(ui, "Playback speed", "播放倍速"), 0.5, 2.0, 0.25, rate_v, "×");
    speed.width = card_w - 40.0;
    let speed_el, _ = speed.render(ui, speed_marks);

    {
        let st .= ui.state_of(st_id);
        st.float_val = vol.value as f32;
        st.float_val2 = speed.value as f32;
    }

    let minutes = round(42.0 / max(0.25, speed.value)) as i64;
    let helper = if zh {
        str("按当前倍速，第 118 期将在 ", minutes, " 分钟内播完")
    } else {
        str("Episode 118 plays in ", minutes, " min at this speed")
    };

    let episode_header = kui_ui::div(ui)
        .w_full()
        .pb(14.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .size(38.0)
                .rounded(r)
                .bg(p.ink.opacity(0.08))
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Play, 16.0, p.ink))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Episode 118 · Calm tools", "第 118 期 · 宁静的工具"))
                        .text_size(14.5)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Design notes podcast", "设计笔记播客"))
                        .text_size(12.0)
                        .text_color(p.secondary)
                )
        );

    kui_ui::div(ui)
        .w(card_w)
        .max_w(480.0)
        .p(20.0)
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(18.0)
        .child(episode_header)
        .child(vol_el)
        .child(speed_el)
        .child(
            kui_ui::text_el(ui, helper)
                .text_size(12.5)
                .text_color(p.secondary)
        )
}
