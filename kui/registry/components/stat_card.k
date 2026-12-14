// StatCard — Synchronized 4-card "Usage" (7D / 30D) KPI showcase with rolling figures,
// directional lower_is_better delta badges, interactive Area & Bars sparklines with pointer scrubbing,
// and click-to-select cross-dimming.
// Source-to-source pure-K port of KUI registry/src/components/stat_card.rs.

namespace kui_stat_card;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import components.pro_chrome;

let DELTA_TRI_UP_SVG: const u8[:] = "<path d=\"M4 1.2 L7.2 6.4 L0.8 6.4 Z\" fill=\"currentColor\"/>";
let DELTA_TRI_DOWN_SVG: const u8[:] = "<path d=\"M4 6.8 L0.8 1.6 L7.2 1.6 Z\" fill=\"currentColor\"/>";

enum StatSparkKind {
    Area,
    Bars,
}

struct StatSpec {
    label: const u8[:],
    val_7d: f32,
    val_30d: f32,
    prefix: const u8[:],
    suffix_7d: const u8[:],
    suffix_30d: const u8[:],
    dec_7d: i64,
    dec_30d: i64,
    chg_7d: f32,
    chg_30d: f32,
    lower_is_better: bool,
    kind: StatSparkKind,
}

fn stat_spec(ui: const kui_ui::Ui&, idx: i64) -> StatSpec {
    if idx == 0 {
        return StatSpec {
            label: kui::tr(ui, "Spend", "费用"),
            val_7d: 2.741,
            val_30d: 11.42,
            prefix: "$",
            suffix_7d: "k",
            suffix_30d: "k",
            dec_7d: 1,
            dec_30d: 1,
            chg_7d: 16.5,
            chg_30d: 21.8,
            lower_is_better: false,
            kind: StatSparkKind.Area,
        };
    }
    if idx == 1 {
        return StatSpec {
            label: kui::tr(ui, "Tokens", "Token 用量"),
            val_7d: 257.7,
            val_30d: 1.08,
            prefix: "",
            suffix_7d: "M",
            suffix_30d: "B",
            dec_7d: 1,
            dec_30d: 2,
            chg_7d: 8.2,
            chg_30d: 14.4,
            lower_is_better: false,
            kind: StatSparkKind.Bars,
        };
    }
    if idx == 2 {
        return StatSpec {
            label: kui::tr(ui, "Avg. latency", "平均延迟"),
            val_7d: 1.18,
            val_30d: 1.24,
            prefix: "",
            suffix_7d: "s",
            suffix_30d: "s",
            dec_7d: 2,
            dec_30d: 2,
            chg_7d: -6.1,
            chg_30d: -4.2,
            lower_is_better: true,
            kind: StatSparkKind.Area,
        };
    }
    StatSpec {
        label: kui::tr(ui, "Error rate", "错误率"),
        val_7d: 0.35,
        val_30d: 0.29,
        prefix: "",
        suffix_7d: "%",
        suffix_30d: "%",
        dec_7d: 2,
        dec_30d: 2,
        chg_7d: 12.3,
        chg_30d: -8.6,
        lower_is_better: true,
        kind: StatSparkKind.Area,
    }
}

fn spark_series_7d(idx: i64) -> f32[7] {
    if idx == 0 { return [435.0, 412.0, 365.0, 402.0, 335.0, 318.0, 474.0]; }
    if idx == 1 { return [34.2, 38.5, 31.8, 36.4, 40.1, 35.6, 41.1]; }
    if idx == 2 { return [1.28, 1.24, 1.16, 1.18, 1.22, 1.19, 1.14]; }
    [0.31, 0.28, 0.30, 0.35, 0.33, 0.37, 0.41]
}

fn spark_series_30d(idx: i64) -> f32[14] {
    if idx == 0 { return [320.0, 345.0, 310.0, 380.0, 410.0, 395.0, 430.0, 405.0, 450.0, 472.0, 440.0, 488.0, 512.0, 540.0]; }
    if idx == 1 { return [28.0, 32.0, 35.0, 30.0, 38.0, 41.0, 36.0, 44.0, 40.0, 46.0, 49.0, 45.0, 52.0, 55.0]; }
    if idx == 2 { return [1.36, 1.34, 1.31, 1.33, 1.29, 1.28, 1.30, 1.26, 1.25, 1.27, 1.23, 1.22, 1.21, 1.19]; }
    [0.38, 0.36, 0.35, 0.39, 0.34, 0.33, 0.31, 0.32, 0.29, 0.30, 0.28, 0.27, 0.26, 0.25]
}

fn format_num(val: f32, decimals: i64, prefix: const u8[:], suffix: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(prefix);
    let a = abs(val);
    var scale: f32 = 1.0;
    var pow10: i64 = 1;
    for _ in 0..decimals { scale *= 10.0; pow10 *= 10; }
    let scaled = round(a * scale) as i64;
    let whole = scaled / pow10;
    let frac = scaled % pow10;
    format(out, whole);
    if decimals > 0 {
        out.push('.');
        var fbuf: u8[>..] = [];
        format(fbuf, frac);
        var zpad = decimals - fbuf.len;
        while zpad > 0 { out.push('0'); zpad -= 1; }
        out.append(fbuf);
    }
    out.append(suffix);
    out
}

fn render_spark_canvas(
    ui: kui_ui::Ui&,
    values: const f32[:],
    kind: StatSparkKind,
    w_px: f32,
    h_px: f32,
    hovered_idx: i64,
    color: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = values.len;
    if n == 0 { return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices); }

    if kind == StatSparkKind.Bars {
        var max_v: f32 = 0.001;
        for v in values { if v > max_v { max_v = v; } }
        let col_w = w_px / (n as f32);
        let bar_w = kui_ui::clampf(col_w * 0.36, 4.0, 12.0);
        let step = if n > 1 { (w_px - bar_w) / ((n - 1) as f32) } else { 0.0 };
        for i in 0..n {
            let bh = max(2.0, (max(0.0, values[i]) / max_v) * (h_px - 6.0));
            let bx = (i as f32) * step;
            let by = h_px - bh;
            let dimmed = hovered_idx >= 0 && hovered_idx != i;
            let a: f32 = if dimmed { 0.36 } else { 0.94 };
            let cr = min(2.5, min(bar_w * 0.5, bh * 0.5));
            pb.reset();
            pb.add_rounded_rect(bx, by, bar_w, bh, cr, cr);
            pb.fill_into(dl, color.opacity(a));
        }
        return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices);
    }

    if n < 2 { return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices); }
    var lo = values[0];
    var hi = values[0];
    for v in values {
        if v < lo { lo = v; }
        if v > hi { hi = v; }
    }
    let span = max(0.001, hi - lo);
    let pad_y: f32 = 4.0;
    var pts: kgpui::Point[>..] = [];
    for i in 0..n {
        let tx = (i as f32) / ((n - 1) as f32);
        let ty = 1.0 - kui_ui::clamp01((values[i] - lo) / span);
        pts.push(kgpui::Point { x: tx * w_px, y: pad_y + ty * (h_px - pad_y * 2.0) });
    }

    // Soft area fill under stroke
    pb.reset();
    pb.move_to(kgpui::Point { x: pts[0].x, y: h_px });
    for pt in pts { pb.line_to(pt); }
    pb.line_to(kgpui::Point { x: pts[n - 1].x, y: h_px });
    pb.close();
    pb.fill_into(dl, color.opacity(if dark { 0.16 } else { 0.12 }));

    // Stroke curve
    pb.reset();
    pb.move_to(pts[0]);
    for i in 1..n { pb.line_to(pts[i]); }
    pb.stroke_into(dl, 1.65, color, true);

    if hovered_idx >= 0 && hovered_idx < n {
        let pt = pts[hovered_idx];
        pb.reset(); pb.add_circle(pt.x, pt.y, 4.5, 16); pb.fill_into(dl, card_bg);
        pb.reset(); pb.add_circle(pt.x, pt.y, 3.0, 14); pb.fill_into(dl, color);
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

struct State {
    id_str: const u8[:],
    range_30d: bool = false,
    selected_idx: i64 = -1, // -1=none, 0..3
    range_slide: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "stat-card") -> State {
    State {
        id_str: id,
        range_30d: false,
        selected_idx: -1,
        range_slide: kui_ui::slide_new(0.0),
    }
}

fn render_tile(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    tile_w: f32,
    range_t: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let dark = p.dark;
    let card_bg = kui_ui::rgb(if dark { 0x1c1c1e } else { 0xffffff });
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.075) };
    let card_hover_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.18) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };

    let spec = stat_spec(ui, idx);
    let tile_eid = kui_ui::eid_index(kui_ui::eid_child(base, "tile"), idx);
    let spark_eid = kui_ui::eid_index(kui_ui::eid_child(base, "spark-hit"), idx);

    let is_sel = st.selected_idx == idx;
    let dimmed = st.selected_idx >= 0 && !is_sel;
    let hovered = ui.is_hovered(tile_eid) || ui.is_hovered(spark_eid);

    let chg = if st.range_30d { spec.chg_30d } else { spec.chg_7d };
    let good = if spec.lower_is_better { chg < 0.0 } else { chg > 0.0 };
    let cbg = if good {
        if dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.13) } else { kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.10) }
    } else {
        if dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.13) } else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.10) }
    };
    let cfg = if good {
        kui_ui::rgb(if dark { 0x5fc88a } else { 0x1e8a4f })
    } else {
        kui_ui::rgb(if dark { 0xff8a7a } else { 0xc4320a })
    };

    // Smoothly interpolate headline figure when units match (Spend, Latency, Error rate)
    let fig_str: u8[>..] = if idx == 1 {
        if st.range_30d { format_num(spec.val_30d, spec.dec_30d, "", spec.suffix_30d) }
        else { format_num(spec.val_7d, spec.dec_7d, "", spec.suffix_7d) }
    } else {
        let v_cur = spec.val_7d + (spec.val_30d - spec.val_7d) * range_t;
        format_num(v_cur, spec.dec_7d, spec.prefix, spec.suffix_7d)
    };
    let chg_str = format_num(abs(chg), 1, "", "%");
    let vs_lbl = if st.range_30d {
        kui::tr(ui, "vs last month", "较上月")
    } else {
        kui::tr(ui, "vs last week", "较上周")
    };

    // Build active series and check pointer scrub inside sparkline
    var vals: f32[>..] = [];
    if st.range_30d {
        let s30 = spark_series_30d(idx);
        for v in s30 { vals.push(v); }
    } else {
        let s7 = spark_series_7d(idx);
        for v in s7 { vals.push(v); }
    }
    let spark_w = max(120.0, tile_w - 32.0);
    var hover_pt: i64 = -1;
    let sb = ui.bounds_of(spark_eid);
    if sb.size.width > 4.0 && sb.size.height > 4.0
        && ui.mouse_pos.x >= sb.origin.x && ui.mouse_pos.x <= sb.origin.x + sb.size.width
        && ui.mouse_pos.y >= sb.origin.y && ui.mouse_pos.y <= sb.origin.y + sb.size.height
    {
        let rx = kui_ui::clamp01((ui.mouse_pos.x - sb.origin.x) / sb.size.width);
        hover_pt = min(vals.len - 1, round(rx * ((vals.len - 1) as f32)) as i64);
    }

    var spark_wrap = kui_ui::div(ui)
        .id_u64(spark_eid)
        .relative()
        .w(spark_w)
        .h(40.0)
        .child(render_spark_canvas(ui, vals, spec.kind, spark_w, 40.0, hover_pt, p.blue, card_bg, dark));

    if hover_pt >= 0 && hover_pt < vals.len {
        let pt_v = vals[hover_pt];
        let pt_txt: u8[>..] = if idx == 0 {
            format_num(pt_v, 0, "$", "")
        } else if idx == 1 {
            format_num(pt_v, 1, "", "M")
        } else if idx == 2 {
            format_num(pt_v, 2, "", "s")
        } else {
            format_num(pt_v, 2, "", "%")
        };
        let day_lbl: u8[>..] = if st.range_30d {
            str("Feb ", (hover_pt + 1) * 2)
        } else {
            str("Mar ", hover_pt + 3)
        };
        let chip_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.93) } else { kgpui::hsla(240.0 / 360.0, 0.06, 0.09, 0.90) };
        let chip_fg = kui_ui::rgb(if dark { 0x111111 } else { 0xfcfcfc });
        let frac = (hover_pt as f32) / max(1.0, (vals.len - 1) as f32);
        let left_px = kui_ui::clampf(frac * spark_w - 44.0, 0.0, max(0.0, spark_w - 88.0));
        spark_wrap = spark_wrap.child(
            kui_ui::div(ui)
                .absolute()
                .top(-22.0)
                .left(left_px)
                .px_pad(6.0)
                .py_pad(2.0)
                .rounded(5.0)
                .bg(chip_bg)
                .shadow_sm()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::text_el(ui, pt_txt).text_size(11.0).font_medium().whitespace_nowrap().text_color(chip_fg))
                .child(kui_ui::text_el(ui, day_lbl).text_size(11.0).whitespace_nowrap().text_color(chip_fg.opacity(0.72))),
        );
    }

    let resolved_border = if is_sel {
        p.blue.opacity(0.54)
    } else if hovered {
        card_hover_border
    } else {
        card_border
    };

    kui_ui::div(ui)
        .id_u64(tile_eid)
        .role(kgpui::Role.Button)
        .aria_label(spec.label)
        .selected(is_sel)
        .tab_index(0)
        .relative()
        .top(if hovered { -1.5 } else { 0.0 })
        .w(tile_w)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(resolved_border)
        .shadow_sm()
        .px_pad(16.0)
        .pt(14.0)
        .pb(16.0)
        .opacity(if dimmed { 0.46 } else { 1.0 })
        .flex_col()
        .gap(10.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, spec.label)
                        .text_size(13.0)
                        .line_height(19.0)
                        .text_color(p.text),
                )
                .child(
                    kui_ui::text_el(ui, fig_str)
                        .text_size(24.0)
                        .line_height(30.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::div(ui)
                        .mt(3.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .h(20.0)
                                .px_pad(6.0)
                                .flex_none()
                                .rounded(5.0)
                                .bg(cbg)
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .child(kui_ui::svg_el(ui, if chg > 0.0 { DELTA_TRI_UP_SVG } else { DELTA_TRI_DOWN_SVG }, 7.0, 8.0, cfg))
                                .child(
                                    kui_ui::text_el(ui, chg_str)
                                        .text_size(12.0)
                                        .font_medium()
                                        .whitespace_nowrap()
                                        .text_color(cfg),
                                ),
                        )
                        .child(
                            kui_ui::text_el(ui, vs_lbl)
                                .text_size(12.0)
                                .text_color(p.muted)
                                .truncate(),
                        ),
                ),
        )
        .child(spark_wrap)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let base = kui_ui::eid_hash(st.id_str);
    let r7_eid = kui_ui::eid_child(base, "rng-7d");
    let r30_eid = kui_ui::eid_child(base, "rng-30d");

    if ui.was_clicked(r7_eid) && st.range_30d {
        st.range_30d = false;
        st.range_slide.duration(0.0, 0.30, ui.reduced_motion);
        ui.request_animation_frame();
    }
    if ui.was_clicked(r30_eid) && !st.range_30d {
        st.range_30d = true;
        st.range_slide.duration(1.0, 0.30, ui.reduced_motion);
        ui.request_animation_frame();
    }
    for i in 0..4 {
        let tile_eid = kui_ui::eid_index(kui_ui::eid_child(base, "tile"), i);
        if ui.was_clicked(tile_eid) {
            st.selected_idx = if st.selected_idx == i { -1 } else { i };
        }
    }

    let range_t, rng_act = st.range_slide.value(ui.reduced_motion);
    if rng_act { ui.request_animation_frame(); }

    let total_w = min(640.0, max(320.0, ui.viewport_w - 40.0));
    let gap: f32 = 12.0;
    let tile_w = (total_w - gap) * 0.5;

    let pill_fill = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.12) } else { kui_ui::rgb(0xffffff) };
    let seg_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };

    let range_seg = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(seg_bg)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(r7_eid)
                .role(kgpui::Role.RadioButton)
                .aria_label("7D")
                .checked(!st.range_30d)
                .tab_index(0)
                .h(22.0)
                .px_pad(9.0)
                .rounded(5.5)
                .bg(if !st.range_30d { pill_fill } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "7D").text_size(12.0).font_medium().whitespace_nowrap().text_color(if !st.range_30d { p.ink } else { p.text })),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(r30_eid)
                .role(kgpui::Role.RadioButton)
                .aria_label("30D")
                .checked(st.range_30d)
                .tab_index(0)
                .h(22.0)
                .px_pad(9.0)
                .rounded(5.5)
                .bg(if st.range_30d { pill_fill } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "30D").text_size(12.0).font_medium().whitespace_nowrap().text_color(if st.range_30d { p.ink } else { p.text })),
        );

    let t0 = render_tile(st, ui, base, 0, tile_w, kui_ui::clamp01(range_t), p);
    let t1 = render_tile(st, ui, base, 1, tile_w, kui_ui::clamp01(range_t), p);
    let t2 = render_tile(st, ui, base, 2, tile_w, kui_ui::clamp01(range_t), p);
    let t3 = render_tile(st, ui, base, 3, tile_w, kui_ui::clamp01(range_t), p);

    kui_ui::div(ui)
        .id_u64(base)
        .w(total_w)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Usage", "用量"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink),
                )
                .child(range_seg),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .gap(gap)
                .child(t0)
                .child(t1),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .gap(gap)
                .child(t2)
                .child(t3),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:stat_card");
    var st = new("stat-card");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.range_30d = r.bool_val;
            st.selected_idx = (r.int_val & 7) - 1;
            st.range_slide = r.primary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = st.range_30d;
        r.int_val = (st.selected_idx + 1) & 7;
        r.primary_slide = st.range_slide;
    }
    el
}
