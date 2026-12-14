// MetricCard — Animated headline, rolling tabular figure, directional change indicator,
// comparison period, and 7D / 30D / 90D interactive range bar.
// Source-to-source pure-K port of KUI registry/src/components/metric_card.rs
// and apps/story/src/family_story/insights.rs.

namespace kui_metric_card;

import std;
import math;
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

struct State {
    id_str: const u8[:],
    period: i64 = 0,          // 0 = 7D, 1 = 30D, 2 = 90D
    prev_period: i64 = 0,
    has_switched: bool = false,
    dir: f32 = 1.0,
    val_slide: kui_ui::Slide = kui_ui::Slide {},
    change_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn new(id: const u8[:] = "metric-card") -> State {
    State {
        id_str: id,
        period: 0,
        prev_period: 0,
        has_switched: false,
        dir: 1.0,
        val_slide: kui_ui::slide_new(2486.0),
        change_clock: kui_ui::phase_clock_new(),
    }
}

fn metric_value_for(idx: i64) -> f32 {
    if idx == 1 { return 8273.0; }
    if idx == 2 { return 21647.0; }
    2486.0
}

fn metric_delta_for(idx: i64) -> f32 {
    if idx == 1 { return 9.2; }
    if idx == 2 { return -2.6; }
    18.4
}

fn format_grouped_int(val: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let n = round(max(0.0, val)) as i64;
    var tmp: u8[>..] = [];
    format(tmp, n);
    let len = tmp.len;
    for i in 0..len {
        if i > 0 && ((len - i) % 3) == 0 { out.push(','); }
        out.push(tmp[i]);
    }
    out
}

fn format_delta(d: f32) -> u8[>..] {
    var out: u8[>..] = [];
    if d >= 0.0 { out.push('+'); } else { out.push('-'); }
    let d10 = round(abs(d) * 10.0) as i64;
    format(out, d10 / 10, ".", d10 % 10, "%");
    out
}

fn comparison_label(ui: const kui_ui::Ui&, idx: i64, switched: bool) -> u8[>..] {
    if !switched && idx == 0 {
        return str(kui::tr(ui, "Compared with the last 7 days", "与前 7 天比较"));
    }
    let days: i64 = if idx == 1 { 30 } else if idx == 2 { 90 } else { 7 };
    str(kui::tr(ui, "Previous", "此前"), " ", days, " ", kui::tr(ui, "days", "天"))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let periods: const u8[:][3] = ["7D", "30D", "90D"];

    for i in 0..3 {
        let opt_eid = kui_ui::eid_index(kui_ui::eid_child(base, "demo-option"), i);
        if ui.was_clicked(opt_eid) && st.period != i {
            let old_delta = metric_delta_for(st.period);
            let new_delta = metric_delta_for(i);
            st.dir = if new_delta < old_delta { -1.0 } else { 1.0 };
            st.prev_period = st.period;
            st.period = i;
            st.has_switched = true;
            st.val_slide.duration(metric_value_for(i), 0.34, ui.reduced_motion);
            st.change_clock.restart(ui.reduced_motion);
            ui.request_animation_frame();
        }
    }

    let cur_val, val_act = st.val_slide.value(ui.reduced_motion);
    let age, clk_act = st.change_clock.time(0.28, ui.reduced_motion);
    if val_act || clk_act { ui.request_animation_frame(); }
    let ch_t = if st.has_switched { kui_ui::ease(min(1.0, age / 0.24)) } else { 1.0 };

    let idx = st.period;
    let delta = metric_delta_for(idx);
    let delta_color = if delta >= 0.0 { p.success } else { p.danger };
    let val_str = format_grouped_int(cur_val);
    let delta_str = format_delta(delta);
    let comp_str = comparison_label(ui, idx, st.has_switched);
    let heading = kui::tr(ui, "Weekly active users", "每周活跃用户");

    let card_w = min(300.0, max(250.0, ui.viewport_w - 32.0));
    let card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "metric_card-article"))
        .role(kgpui::Role.Article)
        .aria_label(heading)
        .w(card_w)
        .max_w(card_w)
        .p(20.0)
        .gap(12.0)
        .flex_col()
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, heading)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .flex_1()
                        .min_w_0(),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(2.0)
                        .rounded(radius)
                        .bg(delta_color.opacity(0.10))
                        .overflow_hidden()
                        .child(
                            kui_ui::div(ui)
                                .relative()
                                .top(st.dir * 6.0 * (1.0 - ch_t))
                                .opacity(ch_t)
                                .child(
                                    kui_ui::text_el(ui, delta_str)
                                        .text_size(12.0)
                                        .line_height(16.0)
                                        .font_medium()
                                        .whitespace_nowrap()
                                        .text_color(delta_color),
                                ),
                        ),
                ),
        )
        .child(
            kui_ui::text_el(ui, val_str)
                .text_size(38.0)
                .line_height(44.0)
                .font_semibold()
                .text_color(p.ink),
        )
        .child(
            kui_ui::div(ui)
                .overflow_hidden()
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(st.dir * 4.0 * (1.0 - ch_t))
                        .opacity(ch_t)
                        .child(
                            kui_ui::text_el(ui, comp_str)
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.secondary),
                        ),
                ),
        );

    // 7D / 30D / 90D range bar below the card (exact insights.rs toolbar)
    var toolbar = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "range-toolbar"))
        .role(kgpui::Role.RadioGroup)
        .flex_row()
        .items_center()
        .gap(4.0)
        .p(3.0)
        .rounded(radius)
        .bg(p.tray)
        .border_1()
        .border_color(p.line);

    for i in 0..3 {
        let opt_eid = kui_ui::eid_index(kui_ui::eid_child(base, "demo-option"), i);
        let active = st.period == i;
        toolbar = toolbar.child(
            kui_ui::div(ui)
                .id_u64(opt_eid)
                .role(kgpui::Role.RadioButton)
                .aria_label(periods[i])
                .checked(active)
                .tab_index(0)
                .flex_none()
                .h(30.0)
                .px_pad(12.0)
                .rounded(radius)
                .bg(if active { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if active { p.panel } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, periods[i])
                        .text_size(13.0)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(if active { p.ink } else { p.secondary }),
                ),
        );
    }

    kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(card)
        .child(toolbar)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:metric_card");
    var st = new("metric-card");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.period = r.int_val & 3;
            st.prev_period = (r.int_val >> 2) & 3;
            st.has_switched = r.bool_val;
            st.dir = if r.float_val < 0.0 { -1.0 } else { 1.0 };
            st.val_slide = r.primary_slide;
            st.change_clock = r.clock;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (st.period & 3) | ((st.prev_period & 3) << 2);
        r.bool_val = st.has_switched;
        r.float_val = st.dir;
        r.primary_slide = st.val_slide;
        r.clock = st.change_clock;
    }
    el
}
