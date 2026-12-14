// Determinate and indeterminate progress share a stable track.
// Direct pure-K port of upstream KUI `registry/src/components/progress.rs`
// and `apps/story/src/family_story/insights.rs` ("progress").

namespace kui_progress;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

fn fmt_pct(v: f32) -> u8[>..] {
    var s: u8[>..] = [];
    let n: i64 = (kui_ui::clamp01(v) * 100.0 + 0.5) as i64;
    format(s, n, "%");
    return s;
}

struct Progress {
    id: u8[..96],
    label: u8[..160],
    has_value: bool,
    value: f32,
}

fn new(id: const u8[:], label: const u8[:], value: f32, determinate: bool = true) -> Progress {
    var pid: u8[..96] = [];
    pid.append(id);
    var plbl: u8[..160] = [];
    plbl.append(label);
    return Progress {
        id: pid,
        label: plbl,
        has_value: determinate,
        value: kui_ui::clamp01(value),
    };
}

fn indeterminate(id: const u8[:], label: const u8[:]) -> Progress {
    return new(id, label, 0.0, false);
}

fn set_value(p_ctrl: Progress&, ui: kui_ui::Ui&, value: f32, determinate: bool = true) {
    let clamped = kui_ui::clamp01(value);
    let was_complete = p_ctrl.has_value && p_ctrl.value >= 0.999;
    p_ctrl.has_value = determinate;
    p_ctrl.value = clamped;
    let reduced = kui::disabled_motion();
    let eid = kui_ui::eid_hash(p_ctrl.id);
    {
        let st .= ui.state_of(eid);
        if determinate {
            st.primary_slide.duration(clamped, 0.4, reduced);
            if !was_complete && clamped >= 0.999 {
                st.clock.restart(reduced);
            }
        }
    }
}

fn render(p_ctrl: const Progress&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let eid = kui_ui::eid_hash(p_ctrl.id);

    var left_frac: f32 = 0.0;
    var width_frac: f32 = 0.4;
    var age: f32 = 0.0;
    let complete = p_ctrl.has_value && p_ctrl.value >= 0.999;

    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_new(if p_ctrl.has_value { p_ctrl.value } else { 0.0 });
            st.clock2.restart(false);
            if complete {
                st.clock.restart(reduced);
            }
        }
        if p_ctrl.has_value {
            if abs(st.primary_slide.to - p_ctrl.value) > 0.0005 {
                let was_done = st.primary_slide.to >= 0.999;
                st.primary_slide.duration(p_ctrl.value, 0.4, reduced);
                if !was_done && p_ctrl.value >= 0.999 {
                    st.clock.restart(reduced);
                }
            }
            let fv, active = st.primary_slide.value(reduced);
            if active { ui.request_animation_frame(); }
            left_frac = 0.0;
            width_frac = kui_ui::clamp01(fv);
            if complete {
                let a, a_act = st.clock.time(0.6, reduced);
                age = a;
                if a_act { ui.request_animation_frame(); }
            }
        } else {
            if reduced {
                left_frac = 0.35;
                width_frac = 0.4;
            } else {
                ui.request_animation_frame();
                let elapsed = st.clock2.age(false);
                let cyc = (elapsed / 1.35) - floor(elapsed / 1.35);
                left_frac = cyc * 1.4 - 0.4;
                width_frac = 0.4;
            }
        }
    }

    let success_t = kui_ui::standard_ease((age - 0.2) / 0.24);
    let fill_col = p.bright.blend(p.success.opacity(success_t));

    let vis_left = kui_ui::clamp01(left_frac);
    let vis_right = kui_ui::clamp01(left_frac + width_frac);
    let vis_w = max(0.0, vis_right - vis_left);

    var track = kui_ui::div(ui)
        .w_full()
        .h(7.0)
        .bg(p.line)
        .rounded(r_surf)
        .overflow_hidden()
        .flex_row();
    if vis_left > 0.0001 {
        track = track.child(kui_ui::div(ui).w_pct(vis_left).h_full());
    }
    track = track.child(
        kui_ui::div(ui)
            .w_pct(vis_w)
            .h_full()
            .rounded(r_surf)
            .bg(fill_col)
    );

    var header = kui_ui::div(ui)
        .flex_row()
        .w_full()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, p_ctrl.label)
                .flex_1()
                .min_w(0.0)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        );

    if p_ctrl.has_value {
        let arrival = kui_ui::ease((age - 0.24) / 0.26);
        var rhs = kui_ui::div(ui)
            .flex_row()
            .flex_none()
            .items_center()
            .gap(4.0);
        if complete {
            let icon_sz = 14.0 * (0.6 + 0.4 * arrival);
            rhs = rhs.child(
                kui_ui::div(ui)
                    .size(14.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(ui, kui::Glyph.Check, icon_sz, p.success.opacity(arrival)))
            );
        }
        let pct_str = fmt_pct(width_frac);
        rhs = rhs.child(
            kui_ui::text_el(ui, pct_str)
                .flex_none()
                .w(36.0)
                .text_right()
                .text_size(13.0)
                .text_color(p.secondary)
                .whitespace_nowrap()
        );
        header = header.child(rhs);
    }

    return kui_ui::div(ui)
        .id(p_ctrl.id)
        .w_full()
        .max_w(380.0)
        .flex_col()
        .gap(8.0)
        .child(header)
        .child(track);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let demo_eid = kui_ui::eid_hash("progress-demo-state");
    let btn_id = "progress-demo-advance";
    let btn_eid = kui_ui::eid_hash(btn_id);

    var counter: i64 = 68;
    {
        let st .= ui.state_of(demo_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 68;
        }
        counter = st.int_val;
    }

    if ui.was_clicked(btn_eid) {
        if counter >= 100 {
            counter = 0;
        } else {
            counter = min(100, counter + 16);
        }
        {
            let st .= ui.state_of(demo_eid);
            st.int_val = counter;
        }
    }

    let frac: f32 = counter / 100.0;
    let ctrl = new(
        "progress-progressindicator",
        kui::tr(ui, "Preparing your workspace", "正在准备工作区"),
        frac,
        true,
    );
    let bar_el = render(ctrl, ui);

    let btn_label = if counter >= 100 {
        kui::tr(ui, "Restart", "重新开始")
    } else {
        kui::tr(ui, "Advance", "推进")
    };
    let note_text = if counter >= 100 {
        kui::tr(ui, "Workspace ready", "工作区已就绪")
    } else {
        kui::tr(ui, "Processing securely", "正在安全处理")
    };

    let btn_bg = if ui.is_hovered(btn_eid) { p.hover } else { p.panel };
    let adv_btn = kui_ui::div(ui)
        .id(btn_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(btn_bg)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, btn_label)
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let toolbar = kui_ui::div(ui)
        .w_full()
        .max_w(380.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_start()
        .gap(8.0)
        .child(adv_btn)
        .child(
            kui_ui::text_el(ui, note_text)
                .text_size(13.0)
                .text_color(p.secondary)
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(bar_el)
        .child(toolbar);
}
