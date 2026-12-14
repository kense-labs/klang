// ExperimentCard — Compact A/B experiment disclosure card with miniature head chart, metric switcher, and winner confirmation.
// Source-to-source port of upstream KUI registry/src/components/experiment_card.rs + affect_pro.rs.

namespace kui_experiment_card;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.motion;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.presentation;
import components.pro_chrome;

enum ExperimentTone {
    Neutral,
    Blue,
    Purple,
}

struct ExperimentMetric {
    key: const u8[:],
    label_en: const u8[:],
    label_zh: const u8[:],
}

struct ExperimentVariant {
    key: const u8[:],
    label_en: const u8[:],
    label_zh: const u8[:],
    visitors: const u8[:],
}

struct State {
    id_str: const u8[:],
    open: bool = true,
    metric: i64 = 1,        // 0 = Conversion, 1 = Revenue (matches affect_pro.rs default!), 2 = Retention
    winner: i64 = -1,       // -1 = none, 0..2 = A/B/C
    confirmed: i64 = -1,    // -1 = none, 0..2 = shipped winner
}

fn new(id: const u8[:] = "experiment-card") -> State {
    State { id_str: id, open: true, metric: 1, winner: -1, confirmed: -1 }
}

fn ec_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn ec_fmt_metric(v: f32, metric: i64) -> u8[>..] {
    if metric == 1 {
        let c = ((v * 100.0) + 0.5) as i64;
        let w = c / 100;
        let f = c % 100;
        if f < 10 { str("$", w, ".0", f) } else { str("$", w, ".", f) }
    } else {
        let t = ((v * 10.0) + 0.5) as i64;
        str(t / 10, ".", t % 10, "%")
    }
}

fn ec_fmt_lift(pct: f32) -> u8[>..] {
    let av = if pct < 0.0 { -pct } else { pct };
    let t = ((av * 10.0) + 0.5) as i64;
    if pct >= 0.0 {
        str("+", t / 10, ".", t % 10, "%")
    } else {
        str("−", t / 10, ".", t % 10, "%")
    }
}

fn ec_add_top_bar(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    rad: f32,
    col: kgpui::Hsla,
) {
    let w = x1 - x0;
    let h = y1 - y0;
    if w <= 0.5 || h <= 0.5 { return; }
    var r = rad;
    if r > w * 0.45 { r = w * 0.45; }
    if r > h * 0.45 { r = h * 0.45; }
    pb.reset();
    pb.move_to(kui_ui::point(x0, y1));
    pb.line_to(kui_ui::point(x0, y0 + r));
    pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(x0 + r, y0));
    pb.line_to(kui_ui::point(x1 - r, y0));
    pb.quad_to(kui_ui::point(x1, y0), kui_ui::point(x1, y0 + r));
    pb.line_to(kui_ui::point(x1, y1));
    pb.close();
    pb.fill_into(dl, col);
}

fn ec_capsule_bar(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    ratio: f32,
    track: kgpui::Hsla,
    fill_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};
    let y = h * 0.5;
    let r = h * 0.5;
    pb.move_to(kui_ui::point(r, y));
    pb.line_to(kui_ui::point(w - r, y));
    pb.stroke_into(dl, h, track, true);
    let fw = w * ec_clamp(ratio, 0.0, 1.0);
    if fw > 1.0 {
        let x_end = if fw - r > r + 0.2 { fw - r } else { r + 0.2 };
        pb.reset();
        pb.move_to(kui_ui::point(r, y));
        pb.line_to(kui_ui::point(x_end, y));
        pb.stroke_into(dl, h, fill_col, true);
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);

    let head_id = kui_ui::eid_child(base, "head-toggle");
    let ship_id = kui_ui::eid_child(base, "ship-btn");
    let rst_id = kui_ui::eid_child(base, "reset-win");

    if ui.was_clicked(head_id) {
        st.open = !st.open;
    }

    var mi: i64 = 0;
    while mi < 3 {
        let mid = kui_ui::eid_child(base, str("m-", mi));
        if ui.was_clicked(mid) { st.metric = mi; }
        mi += 1;
    }

    var hovered_v: i64 = -1;
    var vi: i64 = 0;
    while vi < 3 {
        let vid = kui_ui::eid_child(base, str("var-", vi));
        if ui.was_clicked(vid) {
            if st.winner == vi {
                st.winner = -1;
                st.confirmed = -1;
            } else {
                st.winner = vi;
                st.confirmed = -1;
            }
        }
        if ui.is_hovered(vid) {
            hovered_v = vi;
        }
        vi += 1;
    }

    if ui.was_clicked(ship_id) && st.winner >= 0 {
        st.confirmed = st.winner;
    }
    if ui.was_clicked(rst_id) {
        st.winner = -1;
        st.confirmed = -1;
    }

    // Exact "Signup button copy" A/B/C experiment data from experiment_card.rs.
    let metrics: ExperimentMetric[3] = [
        ExperimentMetric { key: "conversion", label_en: "Conversion", label_zh: "转化率" },
        ExperimentMetric { key: "revenue",    label_en: "Revenue",    label_zh: "客单价" },
        ExperimentMetric { key: "retention",  label_en: "Retention",  label_zh: "留存率" },
    ];
    let variants: ExperimentVariant[3] = [
        ExperimentVariant { key: "A", label_en: "Start free trial", label_zh: "开始免费试用", visitors: "4,790" },
        ExperimentVariant { key: "B", label_en: "Try it free",      label_zh: "免费体验",     visitors: "4,812" },
        ExperimentVariant { key: "C", label_en: "Get started – $0", label_zh: "免费立即开始", visitors: "4,804" },
    ];
    // Values laid out as [variant * 3 + metric]
    let v_vals: f32[9] = [
        4.2, 18.40, 61.4,   // A (Control)
        4.7, 19.10, 64.8,   // B
        5.1, 21.60, 68.2,   // C
    ];
    let v_conf: i64[9] = [
         0,  0,  0,   // A (Control)
        96, 81, 89,   // B
        98, 94, 96,   // C
    ];
    let v_colors: kgpui::Hsla[3] = [
        if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.34) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.28) },
        if dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0068dc) },
        if dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0xa651f0) },
    ];

    let cur_metric = ((st.metric % 3) + 3) % 3;

    // Active metric max & per-variant values + lifts vs Control A.
    var vals: f32[3] = [0.0; 3];
    var max_v: f32 = 0.001;
    vi = 0;
    while vi < 3 {
        let v = v_vals[vi * 3 + cur_metric];
        vals[vi] = v;
        if v > max_v { max_v = v; }
        vi += 1;
    }
    let ctrl_v = vals[0];
    var lifts: f32[3] = [0.0; 3];
    var lead_idx: i64 = 1;
    vi = 1;
    while vi < 3 {
        lifts[vi] = ((vals[vi] - ctrl_v) / ctrl_v) * 100.0;
        if lifts[vi] > lifts[lead_idx] { lead_idx = vi; }
        vi += 1;
    }

    // Spring-morph miniature head chart columns, row capsule ratios, and spotlights.
    var head_ratios: f32[3] = [0.0; 3];
    var row_ratios: f32[3] = [0.0; 3];
    var alphas: f32[3] = [1.0; 3];
    var hot_t: f32[3] = [0.0; 3];
    vi = 0;
    while vi < 3 {
        let raw_r = ec_clamp(vals[vi] / max_v, 0.06, 1.0);
        let vis_head = ec_clamp(0.28 + 0.72 * raw_r, 0.22, 1.0);
        let is_hot = hovered_v == vi;
        let dimmed = (hovered_v >= 0 && !is_hot) || (st.winner >= 0 && st.winner != vi && !is_hot);
        let tgt_a: f32 = if dimmed { 0.34 } else { 1.0 };
        let tgt_hot: f32 = if is_hot { 1.0 } else { 0.0 };

        let sid_v = kui_ui::eid_child(base, str("vs-", vi));
        {
            let vs .= ui.state_of(sid_v);
            if !vs.initialized {
                vs.initialized = true;
                vs.primary_slide = kui_ui::slide_new(vis_head);
                vs.secondary_slide = kui_ui::slide_new(raw_r);
                vs.hover_slide = kui_ui::slide_snappy(tgt_a);
                vs.press_slide = kui_ui::slide_snappy(tgt_hot);
            }
            vs.primary_slide.set(vis_head, ui.reduced_motion);
            vs.secondary_slide.set(raw_r, ui.reduced_motion);
            vs.hover_slide.set(tgt_a, ui.reduced_motion);
            vs.press_slide.set(tgt_hot, ui.reduced_motion);
            let hv_val, hv_act = vs.primary_slide.value(ui.reduced_motion);
            let rv_val, rv_act = vs.secondary_slide.value(ui.reduced_motion);
            let av_val, av_act = vs.hover_slide.value(ui.reduced_motion);
            let pv_val, pv_act = vs.press_slide.value(ui.reduced_motion);
            head_ratios[vi] = ec_clamp(hv_val, 0.20, 1.0);
            row_ratios[vi] = ec_clamp(rv_val, 0.06, 1.0);
            alphas[vi] = ec_clamp(av_val, 0.28, 1.0);
            hot_t[vi] = ec_clamp(pv_val, 0.0, 1.0);
            if hv_act || rv_act || av_act || pv_act {
                ui.needs_redraw = true;
            }
        }
        vi += 1;
    }

    // Live breathing pulse on Running status indicator.
    let clk_id = kui_ui::eid_child(base, "run-clk");
    var pulse: f32 = 1.0;
    {
        let clk_s .= ui.state_of(clk_id);
        if !clk_s.initialized {
            clk_s.initialized = true;
            clk_s.clock = kui_ui::phase_clock_new();
            clk_s.clock.restart(ui.reduced_motion);
        }
        if st.confirmed < 0 && !ui.reduced_motion {
            let elapsed = clk_s.clock.age(ui.reduced_motion);
            pulse = 0.5 + 0.5 * sin(elapsed * 2.8);
            ui.needs_redraw = true;
        }
    }

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let wash = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };
    let track_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let green_bg = if dark { kgpui::hsla(0.40, 0.46, 0.65, 0.15) } else { kgpui::hsla(0.40, 0.49, 0.58, 0.11) };
    let green_fg = if dark { kui_ui::rgb(0x5fc88a) } else { kui_ui::rgb(0x1e8a4f) };
    let blue_bg = if dark { kgpui::hsla(0.60, 1.0, 0.65, 0.15) } else { kgpui::hsla(0.60, 1.0, 0.44, 0.08) };
    let blue_fg = if dark { kui_ui::rgb(0x90cdfe) } else { kui_ui::rgb(0x0068dc) };

    // 36x36 miniature PathBuilder head comparison bar chart.
    let mw: f32 = 24.0;
    let mh: f32 = 24.0;
    var mdl = kui_ui::DrawList {};
    var mpb = kui_ui::PathBuilder {};
    let m_gap: f32 = 3.0;
    let m_col_w: f32 = 5.5;
    let m_tot_w = m_col_w * 3.0 + m_gap * 2.0;
    let m_sx = (mw - m_tot_w) * 0.5;
    vi = 0;
    while vi < 3 {
        let h_px = mh * head_ratios[vi];
        let w_eff = m_col_w * (1.0 + 0.24 * hot_t[vi]);
        let cx = m_sx + (vi as f32) * (m_col_w + m_gap) + m_col_w * 0.5;
        ec_add_top_bar(mpb, mdl, cx - w_eff * 0.5, mh - h_px, cx + w_eff * 0.5, mh, 1.6, v_colors[vi].opacity(alphas[vi]));
        vi += 1;
    }
    let mini_chart = kui_ui::div(ui)
        .size(36.0).flex_none().rounded(8.0).bg(wash).border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .child(kui_ui::canvas_el(ui, mw, mh, mdl.vertices));

    // Status pill (`Running` green pulsing dot -> `Confirmed C` / `已上线 C` blue once confirmed).
    let is_shipped = st.confirmed >= 0;
    let st_bg = if is_shipped { blue_bg } else { green_bg };
    let st_fg = if is_shipped { blue_fg } else { green_fg };
    let st_lbl: u8[>..] = if is_shipped {
        if en { str("Confirmed ", variants[st.confirmed].key) } else { str("已上线 ", variants[st.confirmed].key) }
    } else {
        str(kui::tr(ui, "Running", "运行中"))
    };
    let status_pill = kui_ui::div(ui)
        .flex_none().h(20.0).px_pad(6.0).rounded(5.0).bg(st_bg)
        .flex_row().items_center().gap(5.0)
        .child(
            kui_ui::div(ui).size(6.0).flex_none().rounded_full()
                .bg(st_fg.opacity(if is_shipped { 1.0 } else { 0.40 + 0.60 * pulse }))
        )
        .child(kui_ui::text_el(ui, st_lbl).text_size(11.0).font_medium().whitespace_nowrap().text_color(st_fg));

    // Right lead/winner badge in header.
    let badge_bg = if st.winner >= 0 { blue_bg } else { green_bg };
    let badge_fg = if st.winner >= 0 { blue_fg } else { green_fg };
    var badge_txt: u8[>..] = str("");
    if st.winner >= 0 {
        if st.winner == 0 {
            badge_txt = str("✓ ", variants[0].key, kui::tr(ui, " Picked", " 已选"));
        } else {
            badge_txt = str("✓ ", variants[st.winner].key, " ", ec_fmt_lift(lifts[st.winner]));
        }
    } else {
        badge_txt = str(variants[lead_idx].key, " ↗ ", ec_fmt_lift(lifts[lead_idx]));
    }
    let lead_badge = kui_ui::div(ui)
        .h(24.0).px_pad(8.0).flex_none().rounded(6.0).bg(badge_bg)
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, badge_txt).text_size(11.5).font_semibold().whitespace_nowrap().text_color(badge_fg));

    let fold_glyph: const u8[:] = if st.open { "▾" } else { "▸" };

    let head_row = kui_ui::div(ui)
        .id_u64(head_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .w_full().p(12.0).hover_bg(wash)
        .flex_row().items_center().gap(10.0)
        .child(mini_chart)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Signup button copy", "注册按钮文案实验")).text_size(13.5).font_semibold().whitespace_nowrap().text_color(p.ink))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(status_pill)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Day 9 of 14", "第 9 / 14 天")).text_size(11.5).whitespace_nowrap().text_color(p.muted))
                )
        )
        .child(lead_badge)
        .child(kui_ui::text_el(ui, fold_glyph).text_size(12.0).text_color(p.muted));

    // Expanded comparison body.
    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(420.0).flex_col().overflow_hidden()
        .rounded(10.0).bg(card_bg).border_1().border_color(card_border).shadow_sm()
        .child(head_row);

    if st.open {
        // Metric segmented switcher (`Conversion` | `Revenue` | `Retention`).
        var m_strip = kui_ui::div(ui)
            .w_full().p(2.0).rounded(7.0).bg(wash).border_1().border_color(p.line)
            .flex_row().items_center().gap(2.0);
        mi = 0;
        while mi < 3 {
            let sel = cur_metric == mi;
            let mid = kui_ui::eid_child(base, str("m-", mi));
            let ml = if en { metrics[mi].label_en } else { metrics[mi].label_zh };
            m_strip = m_strip.child(
                kui_ui::div(ui)
                    .id_u64(mid).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                    .flex_1().min_w(0.0).h(25.0).rounded(5.0)
                    .bg(if sel { if dark { kui_ui::rgb(0x2c2c31) } else { kui_ui::rgb(0xffffff) } } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, ml).text_size(11.5).font_medium().whitespace_nowrap().text_color(if sel { p.ink } else { p.muted }))
            );
            mi += 1;
        }

        // Responsive capsule bar width (never clips inside 420px card or narrow viewport).
        let cap_w: f32 = ec_clamp(ui.viewport_w - 110.0, 180.0, 336.0);

        // Tactile variant rows (`A`, `B`, `C`) with PathBuilder capsule bars & lift badges.
        var rows_col = kui_ui::div(ui).w_full().flex_col().gap(5.0);
        vi = 0;
        while vi < 3 {
            let vid = kui_ui::eid_child(base, str("var-", vi));
            let picked = st.winner == vi;
            let is_hot = hovered_v == vi;
            let col_c = v_colors[vi];
            let row_a = if picked { 1.0 } else { ec_clamp(0.45 + 0.55 * alphas[vi], 0.45, 1.0) };
            let v_lbl = if en { variants[vi].label_en } else { variants[vi].label_zh };
            let val_txt = ec_fmt_metric(vals[vi], cur_metric);

            let sub_meta: u8[>..] = if vi == 0 {
                if en { str(variants[0].visitors, " visitors · Control baseline") } else { str(variants[0].visitors, " 访客 · 对照组基准") }
            } else {
                let conf = v_conf[vi * 3 + cur_metric];
                if en { str(conf, "% confidence · ", variants[vi].visitors, " visitors") } else { str(conf, "% 置信度 · ", variants[vi].visitors, " 访客") }
            };

            let key_mark = kui_ui::div(ui)
                .size(22.0).flex_none().rounded(5.5)
                .bg(if picked { if vi == 0 { blue_fg } else { col_c } } else { col_c.opacity(if dark { 0.20 } else { 0.14 }) })
                .flex_row().items_center().justify_center()
                .child(
                    kui_ui::text_el(ui, if picked { "✓" } else { variants[vi].key })
                        .text_size(11.0).font_bold().whitespace_nowrap()
                        .text_color(if picked { kui_ui::rgb(0xffffff) } else if vi == 0 { p.ink } else { col_c })
                );

            let lift_pill = if vi == 0 {
                kui_ui::div(ui)
                    .flex_none().min_w(52.0).h(20.0).px_pad(6.0).rounded(5.0).bg(wash)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Base", "基准")).text_size(10.5).font_medium().whitespace_nowrap().text_color(p.muted))
            } else {
                kui_ui::div(ui)
                    .flex_none().min_w(52.0).h(20.0).px_pad(6.0).rounded(5.0).bg(green_bg)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, ec_fmt_lift(lifts[vi])).text_size(10.5).font_semibold().font_mono().whitespace_nowrap().text_color(green_fg))
            };

            let row_bg = if picked { blue_bg } else if is_hot { p.hover } else { kgpui::transparent_black() };
            let row_bd = if picked { blue_fg.opacity(0.38) } else { kgpui::transparent_black() };

            rows_col = rows_col.child(
                kui_ui::div(ui)
                    .id_u64(vid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .w_full().p(8.0).rounded(7.0).bg(row_bg).border_1().border_color(row_bd)
                    .opacity(row_a)
                    .flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
                                    .child(key_mark)
                                    .child(
                                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                                            .child(kui_ui::text_el(ui, v_lbl).text_size(12.5).font_medium().whitespace_nowrap().text_color(p.ink))
                                            .child(kui_ui::text_el(ui, sub_meta).text_size(10.5).whitespace_nowrap().text_color(p.muted))
                                    )
                            )
                            .child(
                                kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
                                    .child(kui_ui::text_el(ui, val_txt).text_size(13.0).font_semibold().font_mono().whitespace_nowrap().text_color(p.ink))
                                    .child(lift_pill)
                            )
                    )
                    .child(
                        kui_ui::div(ui).w_full().pl(30.0)
                            .child(ec_capsule_bar(ui, cap_w, 5.5, row_ratios[vi], track_c, col_c))
                    )
            );
            vi += 1;
        }

        // Dynamic footer caption: shows hovered variant stats when hovering, else winner/shipped state.
        var foot_cap: u8[>..] = str(kui::tr(ui, "Pick winner · click any variant", "选择胜出方案 · 点击任意变体"));
        if hovered_v >= 0 && st.confirmed < 0 {
            let hk = variants[hovered_v].key;
            if hovered_v == 0 {
                foot_cap = if en {
                    str(hk, " · Control · ", variants[0].visitors, " visitors")
                } else {
                    str(hk, " · 对照组 · ", variants[0].visitors, " 访客")
                };
            } else {
                let hc = v_conf[hovered_v * 3 + cur_metric];
                foot_cap = if en {
                    str(hk, " · ", hc, "% confidence · ", variants[hovered_v].visitors, " visitors")
                } else {
                    str(hk, " · ", hc, "% 置信度 · ", variants[hovered_v].visitors, " 访客")
                };
            }
        } else if st.confirmed >= 0 {
            let ck = variants[st.confirmed].key;
            foot_cap = if en {
                str("Confirmed ", ck, " · shipped to 100% traffic")
            } else {
                str("已上线 ", ck, " · 全量流量生效")
            };
        } else if st.winner >= 0 {
            let wk = variants[st.winner].key;
            if st.winner == 0 {
                foot_cap = if en { str("Picked Control ", wk) } else { str("已选对照组 ", wk) };
            } else {
                let conf = v_conf[st.winner * 3 + cur_metric];
                foot_cap = if en {
                    str("Picked ", wk, " · ", conf, "% confidence")
                } else {
                    str("已选 ", wk, " · ", conf, "% 置信度")
                };
            }
        }

        var footer = kui_ui::div(ui)
            .w_full().px_pad(12.0).py_pad(9.0).border_t_1().border_color(p.line).bg(wash)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(kui_ui::text_el(ui, foot_cap).text_size(11.5).font_medium().text_color(if st.confirmed >= 0 { blue_fg } else { p.muted }));

        if st.confirmed >= 0 {
            footer = footer.child(
                kui_ui::div(ui)
                    .id_u64(rst_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .flex_none().h(24.0).px_pad(9.0).rounded(6.0).bg(p.subtle).hover_bg(p.hover).border_1().border_color(p.line)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink))
            );
        } else if st.winner >= 0 {
            let ship_lbl: u8[>..] = if en {
                str("Ship ", variants[st.winner].key, " →")
            } else {
                str("发布方案 ", variants[st.winner].key, " →")
            };
            footer = footer.child(
                kui_ui::div(ui)
                    .id_u64(ship_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .flex_none().h(26.0).px_pad(10.0).rounded(6.0).bg(blue_fg).hover_bg(blue_fg.opacity(0.88))
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, ship_lbl).text_size(11.5).font_semibold().whitespace_nowrap().text_color(kui_ui::rgb(0xffffff)))
            );
        }

        let body = kui_ui::div(ui)
            .w_full().px_pad(12.0).pb(10.0).pt(6.0).border_t_1().border_color(p.line)
            .flex_col().gap(8.0)
            .child(m_strip)
            .child(rows_col);

        card = card.child(body).child(footer);
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:experiment-card");
    let wid = kui_ui::eid_child(sid, "win");
    var open_v = true;
    var metric_v: i64 = 1; // Default to Revenue (1), matching upstream affect_pro.rs!
    {
        let r .= ui.state_of(sid);
        if !r.initialized { r.initialized = true; r.int_val = 1; r.bool_val = true; }
        open_v = r.bool_val;
        metric_v = r.int_val;
    }
    var winner_v: i64 = -1;
    var conf_v: i64 = -1;
    {
        let rw .= ui.state_of(wid);
        if !rw.initialized { rw.initialized = true; rw.int_val = -1; rw.float_val = -1.0; }
        winner_v = rw.int_val;
        conf_v = rw.float_val as i64;
    }
    var st = State {
        id_str: "experiment-card",
        open: open_v,
        metric: metric_v,
        winner: winner_v,
        confirmed: conf_v,
    };
    let el = st.render(ui);
    {
        let r2 .= ui.state_of(sid);
        r2.bool_val = st.open;
        r2.int_val = st.metric;
    }
    {
        let rw2 .= ui.state_of(wid);
        rw2.int_val = st.winner;
        rw2.float_val = st.confirmed as f32;
    }
    el
}
