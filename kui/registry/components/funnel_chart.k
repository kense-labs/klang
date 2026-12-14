// FunnelChart — Conversion funnel with quintic-eased vector ribbon, segment filter, split mode, flow particles, and stage inspection.
// Source-to-source pure-K port of KUI registry/src/components/funnel_chart.rs & extra_story/charts.rs.

namespace kui_funnel_chart;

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

let SERIES_HEX: u32[4] = [0x55adff, 0x9c37be, 0xe66e00, 0x00a861];

enum FunnelView {
    Total,
    Split,
    Mobile,
    Desktop,
}

struct FunnelStage {
    id: const u8[:],
    label: const u8[:],
    mobile: f32,
    desktop: f32,
}

struct FunnelChart {
    id_str: const u8[:],
    title: const u8[:],
    period: const u8[:] = "",
    unit: const u8[:] = "",
    view: FunnelView = FunnelView.Total,
    flow: bool = true,
    active: i64 = -1,
}

fn new(id: const u8[:], title: const u8[:], period: const u8[:] = "", unit: const u8[:] = "") -> FunnelChart {
    FunnelChart {
        id_str: id,
        title: title,
        period: period,
        unit: unit,
        view: FunnelView.Total,
        flow: true,
        active: -1,
    }
}

fn view_to_i64(v: FunnelView) -> i64 {
    match v {
        Total => 0,
        Split => 1,
        Mobile => 2,
        Desktop => 3,
    }
}

fn view_from_i64(v: i64) -> FunnelView {
    if v == 1 { FunnelView.Split }
    else if v == 2 { FunnelView.Mobile }
    else if v == 3 { FunnelView.Desktop }
    else { FunnelView.Total }
}

fn stage_view_val(st: FunnelStage, v: FunnelView) -> f32 {
    match v {
        Mobile => st.mobile,
        Desktop => st.desktop,
        _ => st.mobile + st.desktop,
    }
}

fn format_compact(v: f32) -> u8[>..] {
    if !is_finite(v) || v < 0.0 { return str("0"); }
    if v >= 1000000.0 {
        let m10 = round(v / 100000.0) as i64;
        return if m10 >= 1000 { str(m10 / 10, "M") } else { str(m10 / 10, ".", m10 % 10, "M") };
    }
    if v >= 1000.0 {
        let k10 = round(v / 100.0) as i64;
        return if k10 >= 1000 { str(k10 / 10, "K") } else { str(k10 / 10, ".", k10 % 10, "K") };
    }
    str(round(v) as i64)
}

fn format_rate(ratio: f32) -> u8[>..] {
    let pct = kui_ui::clampf(ratio * 100.0, 0.0, 1000.0);
    if pct >= 9.95 {
        return str(round(pct) as i64, "%");
    }
    let d10 = round(pct * 10.0) as i64;
    str(d10 / 10, ".", d10 % 10, "%")
}

fn format_thousands(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let rounded = round(max(0.0, v)) as i64;
    let digits = str(rounded);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    out
}

// Quintic smoothstep between flat stage plateaus (matches upstream `funnel_sample`).
fn funnel_sample(vals: const f32[:], x: f32, length: f32) -> f32 {
    let count = vals.len;
    if count == 0 || length <= 0.0 { return 0.0; }
    let n = x / (length / count) - 0.5;
    if n <= 0.0 { return vals[0]; }
    let last = count - 1;
    if n >= last { return vals[last]; }
    let idx = floor(n) as i64;
    let frac = n - idx;
    var t: f32 = 0.0;
    if frac <= 0.275 {
        t = 0.0;
    } else if frac >= 0.725 {
        t = 1.0;
    } else {
        let r = (frac - 0.275) / 0.45;
        t = r * r * r * (r * (r * 6.0 - 15.0) + 10.0);
    }
    vals[idx] + (vals[idx + 1] - vals[idx]) * t
}

fn emit_ribbon_band(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    top_vals: const f32[:],
    bot_vals: const f32[:],
    w: f32,
    center_y: f32,
    steps: i64,
    col: kgpui::Hsla,
    clip_lo: f32,
    clip_hi: f32,
) {
    pb.reset();
    var started = false;
    var s_first: i64 = 0;
    var s_last: i64 = steps;
    for s in 0..steps + 1 {
        let u = (s as f32) / steps;
        let x = u * w;
        if x < clip_lo || x > clip_hi { continue; }
        let y = center_y + funnel_sample(top_vals, x, w);
        if !started {
            pb.move_to(kui_ui::point(x, y));
            started = true;
            s_first = s;
        } else {
            pb.line_to(kui_ui::point(x, y));
        }
        s_last = s;
    }
    if !started { return; }
    var r = s_last;
    while r >= s_first {
        let u = (r as f32) / steps;
        let x = u * w;
        let y = center_y + funnel_sample(bot_vals, x, w);
        pb.line_to(kui_ui::point(x, y));
        r -= 1;
    }
    pb.close();
    pb.fill_into(dl, col);
}

fn render_funnel(fc: FunnelChart&, ui: kui_ui::Ui&, stages: const FunnelStage[:]) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(fc.id_str);
    let graph_id = kui_ui::eid_child(base, "graph");
    let split_id = kui_ui::eid_child(base, "split");
    let flow_id = kui_ui::eid_child(base, "flow");

    let dev_all = kui_ui::eid_index(kui_ui::eid_child(base, "dev"), 0);
    let dev_mob = kui_ui::eid_index(kui_ui::eid_child(base, "dev"), 1);
    let dev_dsk = kui_ui::eid_index(kui_ui::eid_child(base, "dev"), 2);
    if ui.was_clicked(dev_all) { fc.view = FunnelView.Total; }
    if ui.was_clicked(dev_mob) { fc.view = FunnelView.Mobile; }
    if ui.was_clicked(dev_dsk) { fc.view = FunnelView.Desktop; }
    if ui.was_clicked(split_id) {
        fc.view = if fc.view == FunnelView.Split { FunnelView.Total } else { FunnelView.Split };
    }
    if ui.was_clicked(flow_id) {
        fc.flow = !fc.flow;
    }

    let n = stages.len;
    let plot_w: f32 = 640.0;
    let plot_h: f32 = 196.0;
    let center_y = plot_h * 0.5;
    let half_h = (plot_h - 18.0) * 0.5;

    // Hover/click stage inspection
    var hover_stage: i64 = -1;
    for i in 0..n {
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "hdr"), i);
        if ui.is_hovered(hid) { hover_stage = i; }
        if ui.was_clicked(hid) { fc.active = if fc.active == i { -1 } else { i }; }
    }
    let gb = ui.bounds_of(graph_id);
    if n > 0 && gb.size.width > 10.0 && (ui.is_hovered(graph_id) || ui.was_clicked(graph_id)) {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - gb.origin.x) / gb.size.width);
        let hit = min(n - 1, max(0, floor(frac * n) as i64));
        if ui.was_clicked(graph_id) {
            fc.active = if fc.active == hit { -1 } else { hit };
        } else if hover_stage < 0 {
            hover_stage = hit;
        }
    }
    if fc.active >= n { fc.active = -1; }
    let inspect_idx = if hover_stage >= 0 { hover_stage } else { fc.active };

    // Compute per-stage totals & heights for active view
    var view_vals: f32[>..] = [];
    var max_v: f32 = 1.0;
    for s in stages {
        let v = stage_view_val(s, fc.view);
        view_vals.push(v);
        if v > max_v { max_v = v; }
    }

    var top_all: f32[>..] = [];
    var bot_all: f32[>..] = [];
    var top_m: f32[>..] = [];
    var bot_m: f32[>..] = [];
    var top_d: f32[>..] = [];
    var bot_d: f32[>..] = [];
    let is_split = fc.view == FunnelView.Split;
    let gap_half: f32 = if is_split { 2.0 } else { 0.0 };
    for i in 0..n {
        let thick = half_h * (view_vals[i] / max_v);
        top_all.push(-thick);
        bot_all.push(thick);
        let tot_i = max(0.001, stages[i].mobile + stages[i].desktop);
        let m_frac = stages[i].mobile / tot_i;
        let mid_y = -thick + 2.0 * thick * m_frac;
        top_m.push(-thick - gap_half);
        bot_m.push(mid_y - gap_half);
        top_d.push(mid_y + gap_half);
        bot_d.push(thick + gap_half);
    }

    let c_mob = kui_ui::rgb(SERIES_HEX[0]);
    let c_dsk = kui_ui::rgb(SERIES_HEX[1]);
    let steps: i64 = 120;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if n >= 2 {
        if is_split {
            emit_ribbon_band(dl, pb, top_m, bot_m, plot_w, center_y, steps, p.panel.blend(c_mob.opacity(0.42)), -1.0, plot_w + 1.0);
            emit_ribbon_band(dl, pb, top_d, bot_d, plot_w, center_y, steps, p.panel.blend(c_dsk.opacity(0.42)), -1.0, plot_w + 1.0);
            if inspect_idx >= 0 {
                let slot = plot_w / n;
                let lo = inspect_idx * slot;
                let hi = (inspect_idx + 1) * slot;
                emit_ribbon_band(dl, pb, top_m, bot_m, plot_w, center_y, steps, c_mob.opacity(0.88), lo, hi);
                emit_ribbon_band(dl, pb, top_d, bot_d, plot_w, center_y, steps, c_dsk.opacity(0.88), lo, hi);
            }
        } else {
            let tone = if fc.view == FunnelView.Desktop { c_dsk } else { c_mob };
            emit_ribbon_band(dl, pb, top_all, bot_all, plot_w, center_y, steps, p.panel.blend(tone.opacity(0.28)), -1.0, plot_w + 1.0);
            if inspect_idx >= 0 {
                let slot = plot_w / n;
                let lo = inspect_idx * slot;
                let hi = (inspect_idx + 1) * slot;
                emit_ribbon_band(dl, pb, top_all, bot_all, plot_w, center_y, steps, tone.opacity(0.86), lo, hi);
            }
        }

        // Subtle flow particles streaming through the funnel
        if fc.flow && !rm {
            let phase = ((kui_ui::now_secs() as f32) * 0.25) % 1.0;
            for dot in 0..36 {
                let u = (phase + dot / 36.0) % 1.0;
                let lane = 0.12 + (((dot * 37) % 83) as f32) / 108.0;
                let x = u * plot_w;
                let tv = funnel_sample(top_all, x, plot_w);
                let bv = funnel_sample(bot_all, x, plot_w);
                let py = center_y + tv + (bv - tv) * lane;
                pb.reset();
                pb.add_circle(x, py, 1.6, 8);
                pb.fill_into(dl, p.ink.opacity(0.42));
            }
        }
    }

    var graph_box = kui_ui::div(ui)
        .id_u64(graph_id)
        .role(kgpui::Role.Group)
        .aria_label(fc.title)
        .tab_index(0)
        .relative()
        .w(plot_w)
        .h(plot_h)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    // Highlight column + tooltip when inspecting a stage
    if inspect_idx >= 0 && inspect_idx < n {
        let slot = plot_w / n;
        graph_box = graph_box.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .bottom(0.0)
                .left(inspect_idx * slot)
                .w(slot)
                .rounded(12.0)
                .bg(p.ink.opacity(0.04)),
        );

        let st = stages[inspect_idx];
        let val = view_vals[inspect_idx];
        let prev_val = if inspect_idx == 0 { val } else { view_vals[inspect_idx - 1] };
        let kept_ratio = if prev_val > 0.0 { val / prev_val } else { 0.0 };
        let tip_w: f32 = 194.0;
        let tip_x = max(8.0, min(plot_w - tip_w - 8.0, inspect_idx * slot + 8.0));

        var tip = kui_ui::div(ui)
            .absolute()
            .left(tip_x)
            .top(10.0)
            .w(tip_w)
            .px_pad(12.0)
            .py_pad(9.0)
            .rounded(12.0)
            .bg(p.tray)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .flex_col()
            .gap(4.0)
            .child(kui_ui::text_el(ui, st.label).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

        if is_split {
            tip = tip
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(c_mob).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Mobile", "移动端")).flex_1().min_w(0.0).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, format_thousands(st.mobile)).flex_none().text_size(13.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(c_dsk).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Desktop", "桌面端")).flex_1().min_w(0.0).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, format_thousands(st.desktop)).flex_none().text_size(13.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                );
        } else {
            tip = tip.child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "全部")).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(format_thousands(val), " ", fc.unit)).text_size(13.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
            );
        }
        if inspect_idx > 0 {
            tip = tip.child(
                kui_ui::text_el(ui, str(format_rate(kept_ratio), " ", kui::tr(ui, "kept from ", "留存自 "), stages[inspect_idx - 1].label))
                    .text_size(11.5)
                    .text_color(p.faint)
                    .whitespace_nowrap(),
            );
        }
        graph_box = graph_box.child(tip);
    }

    // 5-column stage header row
    let first_v = if n > 0 { max(0.001, view_vals[0]) } else { 1.0 };
    var stage_hdr = kui_ui::div(ui).w(plot_w).flex_row().items_end();
    for i in 0..n {
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "hdr"), i);
        let on = inspect_idx < 0 || inspect_idx == i;
        let rate_lbl: u8[>..] = if i == 0 {
            str(kui::tr(ui, "Start", "起点"))
        } else {
            str(format_rate(view_vals[i] / first_v), " ", kui::tr(ui, "of start", "占起始"))
        };
        stage_hdr = stage_hdr.child(
            kui_ui::div(ui)
                .id_u64(hid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_1()
                .min_w(0.0)
                .pr(8.0)
                .opacity(if on { 1.0 } else { 0.48 })
                .flex_col()
                .gap(2.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, stages[i].label).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, format_compact(view_vals[i])).text_size(18.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, rate_lbl).text_size(11.5).text_color(p.faint).whitespace_nowrap()),
        );
    }

    // Drop-off percentages between stages
    var drops_row = kui_ui::div(ui).w(plot_w).h(22.0).relative();
    if n >= 2 {
        let slot = plot_w / n;
        for k in 1..n {
            let prev = view_vals[k - 1];
            let now = view_vals[k];
            let drop_pct = if prev > 0.0 { round((1.0 - now / prev) * 100.0) as i64 } else { 0 };
            let cx = k * slot;
            drops_row = drops_row.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(cx - 26.0)
                    .top(2.0)
                    .w(52.0)
                    .flex_row()
                    .justify_center()
                    .child(kui_ui::text_el(ui, str("↓ ", drop_pct, "%")).text_size(11.5).font_mono().text_color(p.faint).whitespace_nowrap()),
            );
        }
    }

    // Device segmented control (All / Mobile / Desktop)
    let sel_dev: i64 = match fc.view {
        Mobile => 1,
        Desktop => 2,
        _ => 0,
    };
    let dev_labels: (const u8[:])[3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Mobile", "移动端"),
        kui::tr(ui, "Desktop", "桌面端"),
    ];
    var dev_bar = kui_ui::div(ui)
        .flex_none()
        .p(3.0)
        .rounded(8.0)
        .bg(p.hover)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);
    for di in 0..3 {
        let did = kui_ui::eid_index(kui_ui::eid_child(base, "dev"), di);
        let on = di == sel_dev;
        dev_bar = dev_bar.child(
            kui_ui::div(ui)
                .id_u64(did)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(10.0)
                .rounded(6.0)
                .bg(if on { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if on { p.panel } else { p.stage })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, dev_labels[di]).text_size(12.5).font_medium().text_color(if on { p.ink } else { p.secondary }).whitespace_nowrap()),
        );
    }

    // Capsule switches (42x24) for Split & Flow
    let thumb_col = kui::paint_for_mode(kui::ThemeMode.Light).panel;
    let split_on = is_split;
    let split_sw = kui_ui::div(ui)
        .id_u64(split_id)
        .role(kgpui::Role.Switch)
        .tab_index(0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .relative()
                .w(42.0)
                .h(24.0)
                .rounded_full()
                .bg(if split_on { p.hover.blend(p.bright.opacity(0.55)) } else { p.hover })
                .flex_none()
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(3.0)
                        .left(if split_on { 21.0 } else { 3.0 })
                        .size(18.0)
                        .rounded_full()
                        .bg(thumb_col),
                ),
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Split", "拆分")).text_size(12.5).text_color(p.ink).whitespace_nowrap());

    let flow_sw = kui_ui::div(ui)
        .id_u64(flow_id)
        .role(kgpui::Role.Switch)
        .tab_index(0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .relative()
                .w(42.0)
                .h(24.0)
                .rounded_full()
                .bg(if fc.flow { p.hover.blend(p.bright.opacity(0.55)) } else { p.hover })
                .flex_none()
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(3.0)
                        .left(if fc.flow { 21.0 } else { 3.0 })
                        .size(18.0)
                        .rounded_full()
                        .bg(thumb_col),
                ),
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Flow", "流动")).text_size(12.5).text_color(p.ink).whitespace_nowrap());

    let conv_ratio = if n > 0 && view_vals[0] > 0.0 { view_vals[n - 1] / view_vals[0] } else { 0.0 };
    let meta_str: u8[>..] = str(fc.period, ", ", format_rate(conv_ratio), " ", kui::tr(ui, "convert", "转化"));

    kui_ui::div(ui)
        .w_full()
        .max_w(plot_w + 48.0)
        .p(22.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(18.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_start()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, fc.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, meta_str).text_size(12.5).text_color(p.faint).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(12.0)
                        .child(dev_bar)
                        .child(split_sw)
                        .child(flow_sw),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .flex_col()
                .gap(6.0)
                .child(stage_hdr)
                .child(graph_box)
                .child(drops_row),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:funnel-chart");
    var fc = new(
        "funnel-chart-demo",
        kui::tr(ui, "Checkout funnel", "结账转化"),
        kui::tr(ui, "Last 30 days", "近 30 天"),
        kui::tr(ui, "sessions", "次会话"),
    );
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            fc.view = view_from_i64(r.int_val & 3);
            fc.active = ((r.int_val >> 2) & 15) - 1;
            fc.flow = !r.bool_val;
        }
    }

    let stages: FunnelStage[5] = [
        FunnelStage { id: "visit", label: kui::tr(ui, "Visit", "访问"), mobile: 68420.0, desktop: 31580.0 },
        FunnelStage { id: "product", label: kui::tr(ui, "Product", "商品"), mobile: 39710.0, desktop: 21460.0 },
        FunnelStage { id: "cart", label: kui::tr(ui, "Cart", "购物车"), mobile: 9140.0, desktop: 7280.0 },
        FunnelStage { id: "checkout", label: kui::tr(ui, "Checkout", "结账"), mobile: 4310.0, desktop: 4090.0 },
        FunnelStage { id: "purchase", label: kui::tr(ui, "Purchase", "购买"), mobile: 1540.0, desktop: 2050.0 },
    ];

    let el = render_funnel(fc, ui, stages);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (view_to_i64(fc.view) & 3) | (((fc.active + 1) & 15) << 2);
        r.bool_val = !fc.flow;
    }
    el
}
