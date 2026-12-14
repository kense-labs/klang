// DonutChart — Multi-series proportional donut ring with toggleable legend, center readout, and range selector.
// Source-to-source pure-K port of KUI registry/src/components/donut_chart.rs & family_story/insights.rs.

namespace kui_donut_chart;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.presentation;
import primitives.plot;

let VISITS_WEEK: f32[6] = [4042.0, 1949.0, 1262.0, 1543.0, 698.0, 252.0];
let VISITS_MONTH: f32[6] = [16840.0, 8364.0, 5578.0, 7009.0, 3258.0, 1206.0];
let VISITS_YEAR: f32[6] = [171768.0, 87793.0, 60280.0, 77867.0, 37213.0, 14045.0];

struct DonutChart {
    id_str: const u8[:],
    title: const u8[:],
    hidden_mask: i64 = 0,
    width: f32 = 210.0,
    height: f32 = 210.0,
}

fn new(id: const u8[:], title: const u8[:]) -> DonutChart {
    DonutChart { id_str: id, title: title, hidden_mask: 0, width: 210.0, height: 210.0 }
}

fn format_grouped(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let rounded = round(v) as i64;
    if rounded < 0 { out.push('-'); }
    let mag: i64 = if rounded < 0 { -rounded } else { rounded };
    let digits = str(mag);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    out
}

fn render_donut(
    c: DonutChart&,
    ui: kui_ui::Ui&,
    samples: const kui::Sample[:],
    range_labels: const (const u8[:])[:],
    selected_range: i64,
) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(c.id_str);
    let canvas_id = kui_ui::eid_child(base, "canvas");

    var next_range = selected_range;
    for i in 0..range_labels.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
        if ui.was_clicked(rid) {
            next_range = i;
        }
    }

    let n = samples.len;
    var hovered_idx: i64 = -1;
    for i in 0..n {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        if ui.is_hovered(lid) { hovered_idx = i; }
        if ui.was_clicked(lid) {
            let bit: i64 = 1 << i;
            let was_hidden = (c.hidden_mask & bit) != 0;
            if was_hidden {
                c.hidden_mask = c.hidden_mask & (~bit);
            } else {
                // Keep at least one segment visible
                var vis_cnt: i64 = 0;
                for j in 0..n {
                    if (c.hidden_mask & (1 << j)) == 0 { vis_cnt += 1; }
                }
                if vis_cnt > 1 {
                    c.hidden_mask = c.hidden_mask | bit;
                } else {
                    c.hidden_mask = 0;
                }
            }
        }
    }

    var sum_vis: f32 = 0.0;
    for i in 0..n {
        if (c.hidden_mask & (1 << i)) == 0 {
            sum_vis += samples[i].value;
        }
    }

    var pinned_idx: i64 = -1;
    {
        let sr .= ui.state_of(canvas_id);
        if !sr.initialized {
            sr.initialized = true;
            sr.int_val = -1;
            sr.primary_slide.reset(0.0);
            sr.secondary_slide.reset(0.0);
        }
        pinned_idx = sr.int_val;
    }

    let cx = c.width * 0.5;
    let cy = c.height * 0.5;
    if n > 0 && sum_vis > 0.0 {
        let cb = ui.bounds_of(canvas_id);
        if cb.size.width > 10.0 && cb.size.height > 10.0 {
            let lx = ui.mouse_pos.x - cb.origin.x;
            let ly = ui.mouse_pos.y - cb.origin.y;
            let dx = lx - cx;
            let dy = ly - cy;
            let dist = sqrt(dx * dx + dy * dy);
            let outer_r = min(c.width, c.height) * 0.48;
            let inner_r = outer_r * 0.45;
            if dist >= inner_r && dist <= outer_r && (ui.is_hovered(canvas_id) || ui.was_clicked(canvas_id)) {
                var ang = atan2(dy, dx) + (PI as f32) * 0.5;
                if ang < 0.0 { ang += TAU; }
                let frac = ang / TAU;
                var acc: f32 = 0.0;
                var hit: i64 = -1;
                for i in 0..n {
                    if (c.hidden_mask & (1 << i)) != 0 { continue; }
                    acc += samples[i].value / sum_vis;
                    if frac <= acc { hit = i; break; }
                }
                if hit >= 0 {
                    if ui.was_clicked(canvas_id) {
                        pinned_idx = if pinned_idx == hit { -1 } else { hit };
                    } else if hovered_idx < 0 {
                        hovered_idx = hit;
                    }
                }
            }
        }
    }
    if pinned_idx >= n || (pinned_idx >= 0 && (c.hidden_mask & (1 << pinned_idx)) != 0) {
        pinned_idx = -1;
    }
    let inspect_idx = if hovered_idx >= 0 { hovered_idx } else { pinned_idx };

    var focus_pos: f32 = if inspect_idx >= 0 { inspect_idx as f32 } else { 0.0 };
    var focus_vis: f32 = if inspect_idx >= 0 { 1.0 } else { 0.0 };
    var p_anim = false;
    {
        let sr .= ui.state_of(canvas_id);
        sr.int_val = pinned_idx;
        if inspect_idx >= 0 {
            sr.primary_slide.duration(inspect_idx as f32, 0.22, rm);
        }
        sr.secondary_slide.duration(if inspect_idx >= 0 { 1.0 } else { 0.0 }, 0.18, rm);
        let pv, pa = sr.primary_slide.value(rm);
        let vv, va = sr.secondary_slide.value(rm);
        focus_pos = pv;
        focus_vis = kui_ui::clamp01(vv);
        p_anim = pa || va;
    }
    if p_anim { ui.request_animation_frame(); }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let ring_r = min(c.width, c.height) * 0.37;
    let sw = max(18.0, ring_r * 0.36);

    // Subtle track behind slices
    pb.reset();
    pb.add_arc(cx, cy, ring_r, 0.0, TAU, 48);
    pb.stroke_into(dl, sw, p.stage, false);

    if sum_vis > 0.0 {
        var ang: f32 = -(PI as f32) * 0.5;
        for i in 0..n {
            if (c.hidden_mask & (1 << i)) != 0 { continue; }
            let frac = samples[i].value / sum_vis;
            let sweep = frac * TAU;
            let dist = abs((i as f32) - focus_pos);
            let sel_boost: f32 = if focus_vis > 0.02 { max(0.0, 1.0 - dist) * focus_vis } else { 0.0 };
            let arc_r = ring_r + 4.5 * sel_boost;
            let col = if focus_vis > 0.02 {
                kui::series_color(i).opacity(0.36 + 0.64 * sel_boost)
            } else {
                kui::series_color(i)
            };
            if sweep > 0.025 {
                let gap = min(0.032, sweep * 0.22);
                pb.reset();
                pb.add_arc(cx, cy, arc_r, ang + gap * 0.5, ang + sweep - gap * 0.5, max(8, (sweep * 14.0) as i64));
                pb.stroke_into(dl, sw + 2.5 * sel_boost, col, false);
            }
            ang += sweep;
        }
    }

    let canvas = kui_ui::canvas_el(ui, c.width, c.height, dl.vertices)
        .id_u64(canvas_id)
        .role(kgpui::Role.Button)
        .aria_label(c.title)
        .tab_index(0)
        .cursor_pointer();

    let center_val: u8[>..] = if inspect_idx >= 0 && inspect_idx < n {
        format_grouped(samples[inspect_idx].value)
    } else {
        format_grouped(sum_vis)
    };
    let center_lbl: u8[>..] = if inspect_idx >= 0 && inspect_idx < n && sum_vis > 0.0 {
        let pct10 = round((samples[inspect_idx].value / sum_vis) * 1000.0) as i64;
        str(samples[inspect_idx].label, " · ", pct10 / 10, ".", pct10 % 10, "%")
    } else {
        str(kui::tr(ui, "Total visits", "总访问量"))
    };

    let ring_box = kui_ui::div(ui)
        .relative()
        .flex_none()
        .w(c.width)
        .h(c.height)
        .child(canvas)
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_col()
                .items_center()
                .justify_center()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, center_val)
                        .text_size(18.0)
                        .font_semibold()
                        .font_mono()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, center_lbl)
                        .text_size(11.0)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );

    var legend = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(4.0);
    for i in 0..n {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        let hidden = (c.hidden_mask & (1 << i)) != 0;
        let hi = !hidden && inspect_idx == i;
        let share_str: u8[>..] = if hidden || sum_vis <= 0.0 {
            str("—")
        } else {
            let pct10 = round((samples[i].value / sum_vis) * 1000.0) as i64;
            str(pct10 / 10, ".", pct10 % 10, "%")
        };
        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(lid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .px_pad(8.0)
                .py_pad(5.0)
                .rounded(6.0)
                .bg(if hi { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .cursor_pointer()
                .opacity(if hidden { 0.42 } else { 1.0 })
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::div(ui).size(9.0).rounded_full().bg(kui::series_color(i)).flex_none())
                        .child(kui_ui::text_el(ui, samples[i].label).text_size(12.5).text_color(p.ink).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::text_el(ui, format_grouped(samples[i].value))
                                .text_size(11.5)
                                .font_mono()
                                .text_color(p.faint)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::text_el(ui, share_str)
                                .w(42.0)
                                .text_right()
                                .text_size(12.0)
                                .font_mono()
                                .font_medium()
                                .text_color(if hi { p.ink } else { p.secondary })
                                .whitespace_nowrap(),
                        ),
                ),
        );
    }

    var range_bar = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .p(3.0)
        .rounded(r)
        .bg(p.tray);
    for i in 0..range_labels.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
        let act = i == next_range;
        range_bar = range_bar.child(
            kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.RadioButton)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(9.0)
                .rounded(max(4.0, r - 2.0))
                .bg(if act { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if act { p.panel } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, range_labels[i])
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if act { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                ),
        );
    }

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(520.0)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::text_el(ui, c.title)
                        .text_size(14.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(range_bar),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(20.0)
                .child(ring_box)
                .child(legend),
        );

    return card, next_range;
}

fn render(c: DonutChart, ui: kui_ui::Ui&, samples: const kui::Sample[:]) -> kui_ui::El {
    kui::render_plot(ui, c.id_str, kui::PlotKind.Donut, c.title, samples, c.width, c.height)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:donut-chart");
    var period: i64 = 1;
    var hidden_mask: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            period = max(0, min(2, r.int_val & 3));
            hidden_mask = (r.int_val >> 2) & 63;
        }
    }

    let names: (const u8[:])[6] = [
        kui::tr(ui, "Search", "搜索"),
        kui::tr(ui, "Direct", "直接访问"),
        kui::tr(ui, "Newsletter", "通讯订阅"),
        kui::tr(ui, "Referrals", "引荐"),
        kui::tr(ui, "Social", "社交"),
        kui::tr(ui, "Other", "其他"),
    ];
    var samples: kui::Sample[>..] = [];
    for i in 0..6 {
        let v = if period == 0 { VISITS_WEEK[i] } else if period == 1 { VISITS_MONTH[i] } else { VISITS_YEAR[i] };
        samples.push(kui::sample_new(names[i], v));
    }

    let range_labels: (const u8[:])[3] = [
        kui::tr(ui, "Week", "周"),
        kui::tr(ui, "Month", "月"),
        kui::tr(ui, "Year", "年"),
    ];
    var dc = new("donut-chart-demo", kui::tr(ui, "Visits by source", "各来源访问量"));
    dc.hidden_mask = hidden_mask;
    let el, next_p = render_donut(dc, ui, samples, range_labels, period);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (next_p & 3) | ((dc.hidden_mask & 63) << 2);
    }
    el
}
