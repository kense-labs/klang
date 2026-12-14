// ModelUsage — AI provider usage breakdown with stacked model segments, metric switching,
// floating model breakdown tooltip, and task filtering.
// Source-to-source port of upstream KUI registry/src/components/model_usage.rs.

namespace kui_model_usage;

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
import primitives.brand_mark;
import components.pro_chrome;

enum UsageMetric {
    Tokens,
    Cost,
    Requests,
}

struct UsageAmounts {
    tokens: f32,
    cost: f32,
    requests: f32,
}

struct UsageCompany {
    name: const u8[:],
    model_count: i64,
    color_hex: u32,
}

struct State {
    id_str: const u8[:],
    metric: i64 = 0,          // 0 = Tokens, 1 = Cost, 2 = Requests
    selected_co: i64 = -1,    // -1 = all providers, 0..3 = pinned provider
}

fn new(id: const u8[:] = "model-usage") -> State {
    State { id_str: id, metric: 0, selected_co: -1 }
}

fn mu_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn mu_fmt_usage(val: f32, metric: i64) -> u8[>..] {
    let v = if val > 0.0 { val } else { 0.0 };
    if metric == 1 {
        let cents = ((v * 100.0) + 0.5) as i64;
        let whole = cents / 100;
        let frac = cents % 100;
        if frac < 10 {
            str("$", whole, ".0", frac)
        } else {
            str("$", whole, ".", frac)
        }
    } else if v >= 1000000.0 {
        let m100 = ((v / 10000.0) + 0.5) as i64;
        let whole = m100 / 100;
        let frac = m100 % 100;
        if frac < 10 {
            str(whole, ".0", frac, "M")
        } else {
            str(whole, ".", frac, "M")
        }
    } else if v >= 1000.0 {
        let k100 = ((v / 10.0) + 0.5) as i64;
        let whole = k100 / 100;
        let frac = k100 % 100;
        if whole >= 100 {
            str(whole, "k")
        } else if frac == 0 {
            str(whole, "k")
        } else if frac % 10 == 0 {
            str(whole, ".", frac / 10, "k")
        } else if frac < 10 {
            str(whole, ".0", frac, "k")
        } else {
            str(whole, ".", frac, "k")
        }
    } else {
        str((v + 0.5) as i64)
    }
}

fn mu_fmt_pct1(v: f32) -> u8[>..] {
    let av = if v < 0.0 { -v } else { v };
    let t = ((av * 10.0) + 0.5) as i64;
    str(t / 10, ".", t % 10, "%")
}

fn mu_brand_el(ui: kui_ui::Ui&, co_idx: i64, sz: f32, col: kgpui::Hsla) -> kui_ui::El {
    if co_idx == 0 {
        kui::brand_mark_el(ui, kui::BrandMark.Claude, sz, col)
    } else if co_idx == 1 {
        kui::brand_mark_el(ui, kui::BrandMark.OpenAi, sz, col)
    } else if co_idx == 2 {
        kui::brand_mark_el(ui, kui::BrandMark.Gemini, sz, col)
    } else {
        kui::brand_mark_el(ui, kui::BrandMark.DeepSeek, sz, col)
    }
}

fn mu_task_icon(ui: kui_ui::Ui&, tidx: i64, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};
    if tidx == 0 {
        pb.add_circle(5.5, 5.5, 3.6, 16);
        pb.stroke_into(dl, 1.4, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(8.2, 8.2));
        pb.line_to(kui_ui::point(11.2, 11.2));
        pb.stroke_into(dl, 1.5, col, true);
    } else if tidx == 1 {
        pb.move_to(kui_ui::point(2.0, 2.0));
        pb.line_to(kui_ui::point(2.0, 10.5));
        pb.line_to(kui_ui::point(11.0, 10.5));
        pb.stroke_into(dl, 1.3, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(4.8, 8.8)); pb.line_to(kui_ui::point(4.8, 6.2));
        pb.stroke_into(dl, 1.4, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(7.4, 8.8)); pb.line_to(kui_ui::point(7.4, 3.8));
        pb.stroke_into(dl, 1.4, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(10.0, 8.8)); pb.line_to(kui_ui::point(10.0, 5.0));
        pb.stroke_into(dl, 1.4, col, true);
    } else if tidx == 2 {
        pb.move_to(kui_ui::point(4.5, 3.5));
        pb.line_to(kui_ui::point(1.8, 6.5));
        pb.line_to(kui_ui::point(4.5, 9.5));
        pb.stroke_into(dl, 1.4, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(8.5, 3.5));
        pb.line_to(kui_ui::point(11.2, 6.5));
        pb.line_to(kui_ui::point(8.5, 9.5));
        pb.stroke_into(dl, 1.4, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(7.2, 2.6));
        pb.line_to(kui_ui::point(5.8, 10.4));
        pb.stroke_into(dl, 1.3, col, true);
    } else {
        pb.move_to(kui_ui::point(4.8, 2.0)); pb.line_to(kui_ui::point(8.2, 2.0));
        pb.stroke_into(dl, 1.4, col, true);
        pb.reset();
        pb.move_to(kui_ui::point(5.3, 2.0));
        pb.line_to(kui_ui::point(5.3, 5.2));
        pb.line_to(kui_ui::point(2.6, 10.4));
        pb.line_to(kui_ui::point(10.4, 10.4));
        pb.line_to(kui_ui::point(7.7, 5.2));
        pb.line_to(kui_ui::point(7.7, 2.0));
        pb.stroke_into(dl, 1.3, col, true);
    }
    kui_ui::div(ui)
        .size(22.0).flex_none().rounded(6.0).bg(col.opacity(0.13))
        .flex_row().items_center().justify_center()
        .child(kui_ui::canvas_el(ui, 13.0, 13.0, dl.vertices))
}

fn mu_add_seg_rect(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    r_top: f32,
    r_bot: f32,
    col: kgpui::Hsla,
) {
    let w = x1 - x0;
    let h = y1 - y0;
    if w <= 0.5 || h <= 0.5 { return; }
    var rt = r_top;
    var rb = r_bot;
    if rt > w * 0.45 { rt = w * 0.45; }
    if rt > h * 0.45 { rt = h * 0.45; }
    if rb > w * 0.45 { rb = w * 0.45; }
    if rb > h * 0.45 { rb = h * 0.45; }
    pb.reset();
    pb.move_to(kui_ui::point(x0 + rt, y0));
    pb.line_to(kui_ui::point(x1 - rt, y0));
    if rt > 0.2 { pb.quad_to(kui_ui::point(x1, y0), kui_ui::point(x1, y0 + rt)); }
    pb.line_to(kui_ui::point(x1, y1 - rb));
    if rb > 0.2 { pb.quad_to(kui_ui::point(x1, y1), kui_ui::point(x1 - rb, y1)); }
    pb.line_to(kui_ui::point(x0 + rb, y1));
    if rb > 0.2 { pb.quad_to(kui_ui::point(x0, y1), kui_ui::point(x0, y1 - rb)); }
    pb.line_to(kui_ui::point(x0, y0 + rt));
    if rt > 0.2 { pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(x0 + rt, y0)); }
    pb.close();
    pb.fill_into(dl, col);
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);

    // Metric pill switcher interaction (0=Tokens, 1=Cost, 2=Requests).
    var mi: i64 = 0;
    while mi < 3 {
        let mid = kui_ui::eid_child(base, str("m-", mi));
        if ui.was_clicked(mid) { st.metric = mi; }
        mi += 1;
    }

    // Provider hover & click-to-pin detection.
    var hovered_co: i64 = -1;
    var ci: i64 = 0;
    while ci < 4 {
        let cid_bar = kui_ui::eid_child(base, str("co-bar-", ci));
        let cid_lbl = kui_ui::eid_child(base, str("co-lbl-", ci));
        if ui.was_clicked(cid_bar) || ui.was_clicked(cid_lbl) {
            if st.selected_co == ci { st.selected_co = -1; } else { st.selected_co = ci; }
        }
        if ui.is_hovered(cid_bar) || ui.is_hovered(cid_lbl) {
            hovered_co = ci;
        }
        ci += 1;
    }
    let focus_co = if hovered_co >= 0 { hovered_co } else { st.selected_co };

    // Exact provider & model data from model_usage.rs (up to 3 models per provider, 4 * 3 = 12 slots).
    let companies: UsageCompany[4] = [
        UsageCompany { name: "Anthropic", model_count: 3, color_hex: 0xf04438 },
        UsageCompany { name: "OpenAI",    model_count: 3, color_hex: 0xe8b000 },
        UsageCompany { name: "Google",    model_count: 2, color_hex: 0x5fc88a },
        UsageCompany { name: "DeepSeek",  model_count: 2, color_hex: 0x0190fe },
    ];
    let mod_names: const u8[:][12] = [
        "Claude Sonnet 4.6", "Claude Opus 4.6", "Claude Haiku 4.5",
        "GPT-5",             "o4-mini",         "GPT-5 mini",
        "Gemini 2.5 Pro",    "Gemini 2.5 Flash", "",
        "DeepSeek V3.2",     "DeepSeek R1",      "",
    ];
    let mod_tok: f32[12] = [
        2180000.0, 1260000.0, 620000.0,
        1540000.0,  910000.0, 310000.0,
        1140000.0,  840000.0,      0.0,
         560000.0,  400000.0,      0.0,
    ];
    let mod_cost: f32[12] = [
        13.08, 18.90, 1.86,
        15.40,  4.55, 0.93,
         7.98,  2.10, 0.00,
         1.68,  1.92, 0.00,
    ];
    let mod_req: f32[12] = [
        1420.0, 520.0, 610.0,
         810.0, 490.0, 280.0,
         540.0, 620.0,   0.0,
         340.0, 210.0,   0.0,
    ];

    // Exact per-provider summed task totals (4 providers * 4 tasks: search, analyze, code, test).
    let task_tok: f32[16] = [
        1420000.0, 1020000.0, 1120000.0, 500000.0,  // Anthropic
        1110000.0,  690000.0,  610000.0, 350000.0,  // OpenAI
        1050000.0,  480000.0,  270000.0, 180000.0,  // Google
         310000.0,  170000.0,  280000.0, 200000.0,  // DeepSeek
    ];
    let task_cost: f32[16] = [
        10.50, 9.54, 9.75, 4.05,  // Anthropic
         8.29, 5.38, 4.62, 2.59,  // OpenAI
         5.14, 2.60, 1.44, 0.90,  // Google
         1.15, 0.62, 1.05, 0.78,  // DeepSeek
    ];
    let task_req: f32[16] = [
        985.0, 603.0, 644.0, 318.0,  // Anthropic
        655.0, 387.0, 339.0, 199.0,  // OpenAI
        625.0, 273.0, 154.0, 108.0,  // Google
        178.0,  98.0, 160.0, 114.0,  // DeepSeek
    ];
    let prev_totals: f32[3] = [7072000.0, 51.80, 4390.0];

    let cur_metric = ((st.metric % 3) + 3) % 3;

    // Compute per-company totals and grand total for active metric.
    var co_totals: f32[4] = [0.0; 4];
    var grand_total: f32 = 0.0;
    ci = 0;
    while ci < 4 {
        var s: f32 = 0.0;
        var k: i64 = 0;
        while k < companies[ci].model_count {
            let idx = ci * 3 + k;
            let mv = if cur_metric == 0 { mod_tok[idx] } else if cur_metric == 1 { mod_cost[idx] } else { mod_req[idx] };
            s += mv;
            k += 1;
        }
        co_totals[ci] = s;
        grand_total += s;
        ci += 1;
    }

    let ceil_val: f32 = if cur_metric == 0 { 5000000.0 } else if cur_metric == 1 { 40.0 } else { 3000.0 };

    // Spring-morph provider column height ratios and spotlights.
    var col_ratios: f32[4] = [0.0; 4];
    var col_alphas: f32[4] = [1.0; 4];
    ci = 0;
    while ci < 4 {
        let tgt_r = mu_clamp(co_totals[ci] / ceil_val, 0.05, 1.0);
        let tgt_a: f32 = if focus_co >= 0 && focus_co != ci { 0.28 } else { 1.0 };
        let csid = kui_ui::eid_child(base, str("cs-", ci));
        {
            let cs .= ui.state_of(csid);
            if !cs.initialized {
                cs.initialized = true;
                cs.primary_slide = kui_ui::slide_new(tgt_r);
                cs.hover_slide = kui_ui::slide_snappy(tgt_a);
            }
            cs.primary_slide.set(tgt_r, ui.reduced_motion);
            cs.hover_slide.set(tgt_a, ui.reduced_motion);
            let cr_val, cr_act = cs.primary_slide.value(ui.reduced_motion);
            let ca_val, ca_act = cs.hover_slide.value(ui.reduced_motion);
            col_ratios[ci] = cr_val;
            col_alphas[ci] = mu_clamp(ca_val, 0.22, 1.0);
            if cr_act || ca_act { ui.needs_redraw = true; }
        }
        ci += 1;
    }

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let grid_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };

    // Headline figure & delta/share badge.
    let head_val = if focus_co >= 0 { co_totals[focus_co] } else { grand_total };
    let head_str = mu_fmt_usage(head_val, cur_metric);
    let period_title: const u8[:] = if focus_co >= 0 {
        companies[focus_co].name
    } else {
        kui::tr(ui, "This week", "本周用量")
    };

    var badge_bg = p.green_soft;
    var badge_fg = p.green_ink;
    var badge_txt: u8[>..] = str("");
    if focus_co >= 0 {
        let share = if grand_total > 0.0 { (co_totals[focus_co] / grand_total) * 100.0 } else { 0.0 };
        let ccol = kui_ui::rgb(companies[focus_co].color_hex);
        badge_bg = ccol.opacity(if dark { 0.18 } else { 0.12 });
        badge_fg = ccol;
        badge_txt = str(mu_fmt_pct1(share), kui::tr(ui, " of total", " 占总量"));
    } else {
        let prev = prev_totals[cur_metric];
        let delta = ((grand_total - prev) / prev) * 100.0;
        let is_up = delta >= 0.0;
        badge_bg = if is_up { p.green_soft } else { p.red_soft };
        badge_fg = if is_up { p.green_ink } else { p.red_ink };
        let arrow: const u8[:] = if is_up { "↑ " } else { "↓ " };
        badge_txt = str(arrow, mu_fmt_pct1(delta), kui::tr(ui, " since last week", " 较上周"));
    }

    // Metric segmented pill switcher (`Tokens` | `Cost` | `Requests`).
    let m_labels_en: const u8[:][3] = ["Tokens", "Cost", "Requests"];
    let m_labels_zh: const u8[:][3] = ["Token", "费用", "请求数"];
    var m_strip = kui_ui::div(ui)
        .flex_none().p(2.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0);
    mi = 0;
    while mi < 3 {
        let sel = cur_metric == mi;
        let mid = kui_ui::eid_child(base, str("m-", mi));
        let lbl = if en { m_labels_en[mi] } else { m_labels_zh[mi] };
        m_strip = m_strip.child(
            kui_ui::div(ui)
                .id_u64(mid).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                .flex_none().h(24.0).px_pad(9.0).rounded(5.0)
                .bg(if sel { if dark { kui_ui::rgb(0x2c2c31) } else { kui_ui::rgb(0xffffff) } } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, lbl).text_size(11.5).font_medium().whitespace_nowrap().text_color(if sel { p.ink } else { p.muted }))
        );
        mi += 1;
    }

    let header = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_start().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, period_title).text_size(12.5).font_medium().whitespace_nowrap().text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, head_str).text_size(24.0).font_semibold().font_mono().whitespace_nowrap().text_color(p.ink))
                        .child(
                            kui_ui::div(ui).flex_none().h(20.0).px_pad(7.0).rounded(5.0).bg(badge_bg)
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, badge_txt).text_size(11.0).font_medium().whitespace_nowrap().text_color(badge_fg))
                        )
                )
        )
        .child(m_strip);

    // Vector GPU Stacked Provider Columns (responsive width up to 460px).
    let plot_w: f32 = mu_clamp(ui.viewport_w - 88.0, 320.0, 460.0);
    let plot_h: f32 = 166.0;
    let pad_l: f32 = 38.0;
    let pad_r: f32 = 12.0;
    let pad_t: f32 = 22.0;
    let pad_b: f32 = 8.0;
    let chart_w = plot_w - pad_l - pad_r;
    let chart_h = plot_h - pad_t - pad_b;
    let base_y = pad_t + chart_h;
    let slot_w = chart_w / 4.0;
    let col_w: f32 = mu_clamp(slot_w * 0.50, 34.0, 52.0);

    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};

    // Horizontal dashed gridlines (0%, 50%, 100% ceiling).
    var gi: i64 = 0;
    while gi <= 2 {
        let frac = (gi as f32) / 2.0;
        let gy = base_y - frac * chart_h;
        if gi == 0 {
            pb.reset();
            pb.move_to(kui_ui::point(pad_l, gy));
            pb.line_to(kui_ui::point(plot_w - pad_r, gy));
            pb.stroke_into(dl, 1.0, grid_c, false);
        } else {
            var dx = pad_l;
            while dx < plot_w - pad_r - 2.0 {
                let x_end = if dx + 4.0 < plot_w - pad_r { dx + 4.0 } else { plot_w - pad_r };
                pb.reset();
                pb.move_to(kui_ui::point(dx, gy));
                pb.line_to(kui_ui::point(x_end, gy));
                pb.stroke_into(dl, 1.0, grid_c, false);
                dx += 8.0;
            }
        }
        gi += 1;
    }

    // Stacked model segments per provider.
    ci = 0;
    while ci < 4 {
        let cx = pad_l + ((ci as f32) + 0.5) * slot_w;
        let x0 = cx - col_w * 0.5;
        let x1 = cx + col_w * 0.5;
        let tot_h = col_ratios[ci] * chart_h;
        let co_sum = co_totals[ci];
        let mc = companies[ci].model_count;
        let ccol = kui_ui::rgb(companies[ci].color_hex);
        let alpha = col_alphas[ci];
        let seg_gap: f32 = 2.0;
        let gap_sum = seg_gap * ((mc - 1) as f32);
        let avail_h = if tot_h > gap_sum { tot_h - gap_sum } else { tot_h };
        var cur_y = base_y;

        var k: i64 = 0;
        while k < mc {
            let idx = ci * 3 + k;
            let mv = if cur_metric == 0 { mod_tok[idx] } else if cur_metric == 1 { mod_cost[idx] } else { mod_req[idx] };
            let frac = if co_sum > 0.0 { mv / co_sum } else { 0.0 };
            var sh = avail_h * frac;
            if sh < 4.0 { sh = 4.0; }
            let y1 = cur_y;
            let y0 = cur_y - sh;
            let tint = (k as f32) * 0.24;
            let seg_col = kui_ui::mix_color(ccol, kui_ui::rgb(0xffffff), tint).opacity(alpha);
            let is_top = k == mc - 1;
            let is_bot = k == 0;
            mu_add_seg_rect(
                pb, dl, x0, y0, x1, y1,
                if is_top { 6.0 } else { 2.0 },
                if is_bot { 3.0 } else { 2.0 },
                seg_col,
            );
            cur_y = y0 - seg_gap;
            k += 1;
        }

        if focus_co == ci {
            let top_y = cur_y + seg_gap;
            pb.reset();
            pb.add_rect(x0 - 2.5, top_y - 2.5, col_w + 5.0, base_y - top_y + 4.5);
            pb.stroke_into(dl, 1.5, ccol.opacity(0.60), true);
        }
        ci += 1;
    }

    var plot_box = kui_ui::div(ui)
        .w(plot_w).h(plot_h).relative()
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    // Y-axis tick labels.
    gi = 0;
    while gi <= 2 {
        let frac = (gi as f32) / 2.0;
        let gy = base_y - frac * chart_h - 6.0;
        let lbl = mu_fmt_usage(ceil_val * frac, cur_metric);
        plot_box = plot_box.child(
            kui_ui::div(ui).absolute().left(0.0).top(gy).w(34.0).flex_row().justify_end()
                .child(kui_ui::text_el(ui, lbl).text_size(10.0).font_mono().whitespace_nowrap().text_color(p.muted))
        );
        gi += 1;
    }

    // Column-top values + interactive column hit overlays.
    ci = 0;
    while ci < 4 {
        let cx = pad_l + ((ci as f32) + 0.5) * slot_w;
        let top_y = base_y - col_ratios[ci] * chart_h - 17.0;
        let val_lbl = mu_fmt_usage(co_totals[ci], cur_metric);
        let is_hot = focus_co == ci;
        let cid_bar = kui_ui::eid_child(base, str("co-bar-", ci));
        plot_box = plot_box
            .child(
                kui_ui::div(ui).absolute().left(cx - 32.0).top(top_y).w(64.0).flex_row().justify_center()
                    .child(
                        kui_ui::text_el(ui, val_lbl).text_size(11.0).font_mono()
                            .font_semibold().whitespace_nowrap().text_color(if is_hot { p.ink } else { p.muted })
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(cid_bar).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .absolute().left(pad_l + (ci as f32) * slot_w).top(pad_t).w(slot_w).h(chart_h)
            );
        ci += 1;
    }

    // Floating model breakdown tooltip card beside hovered/pinned provider column (matching model_usage.rs).
    if focus_co >= 0 && focus_co < 4 {
        let cx = pad_l + ((focus_co as f32) + 0.5) * slot_w;
        let tip_w: f32 = 224.0;
        let tip_x = if focus_co >= 2 {
            max(pad_l, cx - col_w * 0.5 - tip_w - 8.0)
        } else {
            min(plot_w - tip_w - 4.0, cx + col_w * 0.5 + 8.0)
        };
        let ccol = kui_ui::rgb(companies[focus_co].color_hex);
        let mc = companies[focus_co].model_count;
        let co_sum = co_totals[focus_co];
        var tip = kui_ui::div(ui)
            .absolute().left(tip_x).top(6.0).w(tip_w).p(9.0).rounded(9.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
            .flex_col().gap(4.0)
            .child(
                kui_ui::div(ui).w_full().pb(3.0).border_b_1().border_color(p.line)
                    .flex_row().items_center().justify_between().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(mu_brand_el(ui, focus_co, 12.0, ccol))
                            .child(kui_ui::text_el(ui, companies[focus_co].name).text_size(11.5).font_semibold().whitespace_nowrap().text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, str(((co_sum / max(1.0, grand_total)) * 100.0 + 0.5) as i64, "%")).text_size(10.5).font_mono().whitespace_nowrap().text_color(p.muted))
            );
        var k: i64 = 0;
        while k < mc {
            let idx = focus_co * 3 + k;
            let mv = if cur_metric == 0 { mod_tok[idx] } else if cur_metric == 1 { mod_cost[idx] } else { mod_req[idx] };
            let mp = if co_sum > 0.0 { ((mv / co_sum) * 100.0 + 0.5) as i64 } else { 0 };
            let seg_c = kui_ui::mix_color(ccol, kui_ui::rgb(0xffffff), (k as f32) * 0.24);
            tip = tip.child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(5.0)
                            .child(kui_ui::div(ui).size(6.5).flex_none().rounded(2.0).bg(seg_c))
                            .child(kui_ui::text_el(ui, mod_names[idx]).text_size(10.5).whitespace_nowrap().text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, str(mp, "%")).text_size(10.0).font_mono().whitespace_nowrap().text_color(p.muted))
                            .child(kui_ui::text_el(ui, mu_fmt_usage(mv, cur_metric)).text_size(10.5).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
                    )
            );
            k += 1;
        }
        tip = tip.child(
            kui_ui::div(ui).w_full().pt(3.0).border_t_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "小计")).text_size(10.5).font_medium().whitespace_nowrap().text_color(p.muted))
                .child(kui_ui::text_el(ui, mu_fmt_usage(co_sum, cur_metric)).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
        );
        plot_box = plot_box.child(tip);
    }

    // Provider brand strip right below the columns (click to pin/filter task shares).
    var brand_row = kui_ui::div(ui)
        .w(plot_w).pl(pad_l).pr(pad_r).flex_row().items_center().justify_between();
    ci = 0;
    while ci < 4 {
        let is_sel = st.selected_co == ci;
        let is_hot = focus_co == ci;
        let cid_lbl = kui_ui::eid_child(base, str("co-lbl-", ci));
        let ccol = kui_ui::rgb(companies[ci].color_hex);
        let share_i = if grand_total > 0.0 { ((co_totals[ci] / grand_total) * 100.0 + 0.5) as i64 } else { 0 };
        brand_row = brand_row.child(
            kui_ui::div(ui)
                .id_u64(cid_lbl).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .w(slot_w - 6.0).py_pad(5.0).px_pad(4.0).rounded(7.0)
                .bg(if is_sel { ccol.opacity(if dark { 0.16 } else { 0.10 }) } else if is_hot { p.hover } else { kgpui::transparent_black() })
                .border_1().border_color(if is_sel { ccol.opacity(0.45) } else { kgpui::transparent_black() })
                .flex_col().items_center().gap(3.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(mu_brand_el(ui, ci, 12.0, ccol))
                        .child(kui_ui::text_el(ui, companies[ci].name).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink))
                )
                .child(kui_ui::text_el(ui, str(share_i, "%")).text_size(10.0).font_mono().whitespace_nowrap().text_color(p.muted))
        );
        ci += 1;
    }

    // Compute 2x2 Task Shares (filtered to focus_co if set, else aggregated across all 4 providers).
    var t_vals: f32[4] = [0.0; 4];
    var t_sum: f32 = 0.0;
    var tk: i64 = 0;
    while tk < 4 {
        var s: f32 = 0.0;
        ci = 0;
        while ci < 4 {
            if focus_co < 0 || focus_co == ci {
                let idx = ci * 4 + tk;
                let tv = if cur_metric == 0 { task_tok[idx] } else if cur_metric == 1 { task_cost[idx] } else { task_req[idx] };
                s += tv;
            }
            ci += 1;
        }
        t_vals[tk] = s;
        t_sum += s;
        tk += 1;
    }

    // Largest-remainder whole % for tasks summing to 100%.
    var t_pcts: i64[4] = [0; 4];
    var t_rems: f32[4] = [0.0; 4];
    var sum_fl: i64 = 0;
    tk = 0;
    while tk < 4 {
        let exact = if t_sum > 0.0 { (t_vals[tk] / t_sum) * 100.0 } else { 0.0 };
        let fl = floor(exact) as i64;
        t_pcts[tk] = fl;
        t_rems[tk] = exact - (fl as f32);
        sum_fl += fl;
        tk += 1;
    }
    var deficit = 100 - sum_fl;
    while deficit > 0 && t_sum > 0.0 {
        var best_k: i64 = 0;
        var best_r: f32 = -1.0;
        tk = 0;
        while tk < 4 {
            if t_rems[tk] > best_r { best_r = t_rems[tk]; best_k = tk; }
            tk += 1;
        }
        t_pcts[best_k] = t_pcts[best_k] + 1;
        t_rems[best_k] = -2.0;
        deficit -= 1;
    }

    let task_names_en: const u8[:][4] = ["Search", "Analyze", "Code", "Test"];
    let task_names_zh: const u8[:][4] = ["搜索", "分析", "编码", "测试"];
    let task_colors: kgpui::Hsla[4] = [
        kui_ui::rgb(0xf04438),
        kui_ui::rgb(0xe8b000),
        kui_ui::rgb(0x5fc88a),
        kui_ui::rgb(0x0190fe),
    ];

    var row_top = kui_ui::div(ui).w_full().flex_row().gap(10.0);
    var row_bot = kui_ui::div(ui).w_full().flex_row().gap(10.0);
    tk = 0;
    while tk < 4 {
        let t_ratio = if t_sum > 0.0 { mu_clamp(t_vals[tk] / t_sum, 0.0, 1.0) } else { 0.0 };
        let tsid = kui_ui::eid_child(base, str("ts-", tk));
        var anim_tr: f32 = t_ratio;
        {
            let ts .= ui.state_of(tsid);
            if !ts.initialized {
                ts.initialized = true;
                ts.primary_slide = kui_ui::slide_new(t_ratio);
            }
            ts.primary_slide.set(t_ratio, ui.reduced_motion);
            let tr_val, tr_act = ts.primary_slide.value(ui.reduced_motion);
            anim_tr = mu_clamp(tr_val, 0.0, 1.0);
            if tr_act { ui.needs_redraw = true; }
        }

        let t_lbl = if en { task_names_en[tk] } else { task_names_zh[tk] };
        let t_amt = mu_fmt_usage(t_vals[tk], cur_metric);
        let t_col = task_colors[tk];

        let cell = kui_ui::div(ui)
            .flex_1().min_w(0.0).p(9.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
            .flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(mu_task_icon(ui, tk, t_col))
                            .child(kui_ui::text_el(ui, t_lbl).text_size(12.0).font_medium().whitespace_nowrap().text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, t_amt).text_size(11.0).font_mono().whitespace_nowrap().text_color(p.muted))
                            .child(kui_ui::text_el(ui, str(t_pcts[tk], "%")).text_size(11.5).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
                    )
            )
            .child(
                kui_ui::div(ui).w_full().h(4.0).rounded_full().bg(p.line).overflow_hidden()
                    .child(kui_ui::div(ui).w_pct(anim_tr).h_full().rounded_full().bg(t_col))
            );
        if tk < 2 { row_top = row_top.child(cell); } else { row_bot = row_bot.child(cell); }
        tk += 1;
    }

    let task_hdr_txt: u8[>..] = if focus_co >= 0 {
        if en { str("Tasks for ", companies[focus_co].name) } else { str("任务分布 · ", companies[focus_co].name) }
    } else {
        str(kui::tr(ui, "Tasks across all models", "全部模型任务分布"))
    };
    let task_section = kui_ui::div(ui)
        .w_full().pt(10.0).border_t_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(kui_ui::text_el(ui, task_hdr_txt).text_size(11.5).font_medium().whitespace_nowrap().text_color(p.muted))
        .child(row_top)
        .child(row_bot);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(492.0).p(16.0).flex_col().gap(10.0)
        .rounded(10.0).bg(card_bg).border_1().border_color(card_border).shadow_sm()
        .child(header)
        .child(plot_box)
        .child(brand_row)
        .child(task_section)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:model-usage");
    let cid = kui_ui::eid_child(sid, "co");
    var metric_v: i64 = 0;
    {
        metric_v = ui.state_of(sid).int_val;
    }
    var co_v: i64 = -1;
    {
        let rc .= ui.state_of(cid);
        if !rc.initialized { rc.initialized = true; rc.int_val = -1; }
        co_v = rc.int_val;
    }
    var st = State { id_str: "model-usage", metric: metric_v, selected_co: co_v };
    let el = st.render(ui);
    ui.state_of(sid).int_val = st.metric;
    ui.state_of(cid).int_val = st.selected_co;
    el
}
