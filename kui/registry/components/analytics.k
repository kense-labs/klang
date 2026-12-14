// Analytics — Revenue analytics workspace screen with period picker, KPI stat cards with
// inline mini-bar histograms & delta pills, multi-channel trend canvas chart with interactive
// legend cross-filtering, revenue breakdown sparklines, top-product share bars, and Sessions /
// Average Order Value comparison charts inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/analytics.rs.

namespace kui_analytics;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let TRIANGLE_UP_SVG: const u8[:] = "<path d=\"M4 1.2 7.2 6.4H.8L4 1.2Z\" fill=\"currentColor\"/>";
let TRIANGLE_DOWN_SVG: const u8[:] = "<path d=\"M4 6.8 7.2 1.6H.8L4 6.8Z\" fill=\"currentColor\"/>";

enum AnalyticsPeriod { Last24Hours, Last7Days, Last30Days, Last90Days }
enum AnalyticsGoodDir { Up, Down }
enum AnalyticsSparkTone { Up, Down, Flat }

struct State {
    id_str: const u8[:],
    period: AnalyticsPeriod = AnalyticsPeriod.Last7Days,
    period_menu_open: bool = false,
    selected_stat: i64 = -1,   // -1=none, 0..3
    channel_filter: i64 = -1,  // -1=none, 0..3 (Online store, Marketplace, Wholesale, Subscriptions)
    product_filter: i64 = -1,  // -1=none, 0..3 (Annual plan, Team seats, Monthly plan, Add-ons)
    saved_report: bool = false,
    toast_code: i64 = 0,       // 0=none, 1=exported, 2=saved_report
    active_nav: i64 = 1,       // 1=Revenue
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "analytics") -> State {
    State { id_str: id, .. }
}

fn period_from_i64(v: i64) -> AnalyticsPeriod {
    if v == 0 { AnalyticsPeriod.Last24Hours }
    else if v == 2 { AnalyticsPeriod.Last30Days }
    else if v == 3 { AnalyticsPeriod.Last90Days }
    else { AnalyticsPeriod.Last7Days }
}

fn period_to_i64(pr: AnalyticsPeriod) -> i64 {
    match pr {
        Last24Hours => 0,
        Last7Days => 1,
        Last30Days => 2,
        Last90Days => 3,
    }
}

fn period_label(ui: const kui_ui::Ui&, pr: AnalyticsPeriod) -> const u8[:] {
    match pr {
        Last24Hours => kui::tr(ui, "Last 24 hours", "过去 24 小时"),
        Last7Days => kui::tr(ui, "Last 7 days", "过去 7 天"),
        Last30Days => kui::tr(ui, "Last 30 days", "过去 30 天"),
        Last90Days => kui::tr(ui, "Last 90 days", "过去 90 天"),
    }
}

fn period_slug(pr: AnalyticsPeriod) -> const u8[:] {
    match pr {
        Last24Hours => "24h",
        Last7Days => "7d",
        Last30Days => "30d",
        Last90Days => "90d",
    }
}

fn period_scale(pr: AnalyticsPeriod) -> f32 {
    match pr {
        Last24Hours => 0.16,
        Last7Days => 1.0,
        Last30Days => 4.15,
        Last90Days => 11.8,
    }
}

fn period_x_axis(pr: AnalyticsPeriod) -> const u8[:][3] {
    match pr {
        Last24Hours => ["00:00", "12:00", "Now"],
        Last7Days => ["Mar 3", "Mar 6", "Mar 9"],
        Last30Days => ["Feb 8", "Feb 23", "Mar 9"],
        Last90Days => ["Dec 10", "Jan 24", "Mar 9"],
    }
}

fn channel_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { kui::tr(ui, "Online store", "在线商店") }
    else if idx == 1 { kui::tr(ui, "Marketplace", "应用市场") }
    else if idx == 2 { kui::tr(ui, "Wholesale", "企业批发") }
    else { kui::tr(ui, "Subscriptions", "订阅续费") }
}

fn channel_scale(idx: i64) -> f32 {
    if idx == 0 { 0.48 }
    else if idx == 1 { 0.29 }
    else if idx == 2 { 0.14 }
    else if idx == 3 { 0.09 }
    else { 1.0 }
}

fn product_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { kui::tr(ui, "Annual plan", "年度订阅") }
    else if idx == 1 { kui::tr(ui, "Team seats", "团队席位") }
    else if idx == 2 { kui::tr(ui, "Monthly plan", "月度订阅") }
    else { kui::tr(ui, "Add-ons", "增值扩展") }
}

fn product_scale(idx: i64) -> f32 {
    if idx == 0 { 0.40 }
    else if idx == 1 { 0.25 }
    else if idx == 2 { 0.20 }
    else if idx == 3 { 0.10 }
    else { 1.0 }
}

fn fmt_int_grouped(n_in: i64) -> u8[>..] {
    let n = if n_in < 0 { -n_in } else { n_in };
    if n < 1000 { return str(n); }
    if n < 1000000 {
        let hi = n / 1000;
        let lo = n % 1000;
        if lo < 10 { return str(hi, ",00", lo); }
        if lo < 100 { return str(hi, ",0", lo); }
        return str(hi, ",", lo);
    }
    let m = n / 1000000;
    let rem = n % 1000000;
    let k = rem / 1000;
    let lo = rem % 1000;
    let ks = if k < 10 { str("00", k) } else if k < 100 { str("0", k) } else { str(k) };
    let ls = if lo < 10 { str("00", lo) } else if lo < 100 { str("0", lo) } else { str(lo) };
    str(m, ",", ks, ",", ls)
}

fn fmt_dollars(amount: f32) -> u8[>..] {
    let neg = amount < 0.0;
    let mag = if neg { -amount } else { amount };
    let n: i64 = (mag + 0.5) as i64;
    if neg { str("−$", fmt_int_grouped(n)) } else { str("$", fmt_int_grouped(n)) }
}

fn fmt_k_one_dec(val_k: f32, with_dollar: bool) -> u8[>..] {
    let tenths: i64 = (val_k * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let dec = tenths % 10;
    if with_dollar { str("$", whole, ".", dec, "k") } else { str(whole, ".", dec, "k") }
}

fn render_delta_pill(ui: kui_ui::Ui&, delta: const u8[:], up: bool, is_good: bool, p: kui::ProPalette) -> kui_ui::El {
    let bg = if is_good { p.green_soft } else { p.red_soft };
    let fg = if is_good { p.green_ink } else { p.red_ink };
    let tri = if up { TRIANGLE_UP_SVG } else { TRIANGLE_DOWN_SVG };
    kui_ui::div(ui)
        .h(20.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(bg)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.5)
        .child(kui::pro_svg(ui, tri, 7.0, 8.0, fg))
        .child(kui_ui::text_el(ui, delta).text_size(11.5).font_medium().text_color(fg).whitespace_nowrap())
}

fn draw_mini_bars(ui: kui_ui::Ui&, vals: const f32[:], active: bool, compact: bool, p: kui::ProPalette) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let w: f32 = if compact { 44.0 } else { 58.0 };
    let h: f32 = if compact { 18.0 } else { 22.0 };
    let col = if active { p.blue } else if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.28) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) };
    let slot = w / vals.len;
    let bw = max(3.0, slot * 0.56);
    for i in 0..vals.len {
        let v = kui_ui::clamp01(if active { vals[i] * 1.08 } else { vals[i] });
        let bh = max(3.0, v * h);
        pb.reset();
        pb.add_rect(i * slot, h - bh, bw, bh);
        pb.fill_into(dl, col);
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn draw_sparkline(ui: kui_ui::Ui&, pts: const f32[:], tone: AnalyticsSparkTone, p: kui::ProPalette) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let w: f32 = 40.0;
    let h: f32 = 14.0;
    let ypad: f32 = 1.5;
    let stroke = match tone {
        Up => if p.dark { p.green } else { p.green_ink },
        Down => p.red,
        Flat => p.faint,
    };
    pb.reset();
    let denom: f32 = max(1.0, (pts.len - 1) as f32);
    for i in 0..pts.len {
        let tx = i / denom;
        let ty = 1.0 - kui_ui::clamp01(pts[i]);
        let pt = kui_ui::point(tx * w, ypad + ty * (h - 2.0 * ypad));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.5, stroke, false);
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn draw_channel_chart(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    prod_scale: f32,
    focus_ch: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let pw = max(40.0, w_px);
    let ph = max(40.0, h_px);

    // 3 horizontal grid hairlines
    for gi in 0..3 {
        let gy = 2.0 + (ph - 4.0) * (gi / 2.0);
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(pw, gy));
        pb.stroke_into(dl, 1.0, p.line, false);
    }

    let s0: f32[7] = [4.20, 4.70, 3.90, 4.60, 5.40, 5.10, 5.90];
    let s1: f32[7] = [3.60, 3.30, 4.40, 4.80, 4.00, 4.50, 4.20];
    let s2: f32[7] = [1.80, 2.30, 2.00, 1.50, 2.40, 2.20, 2.70];
    let s3: f32[7] = [1.20, 1.10, 1.70, 2.10, 1.60, 1.30, 1.50];

    let c0 = kui_ui::rgb(0x4fb0fe);
    let c1 = kui_ui::rgb(0xee3e9e);
    let c2 = kui_ui::rgb(0xa651f0);
    let c3 = kui_ui::rgb(0x13b3a0);

    let max_y: f32 = 6.0;

    // Series 0: Online store
    let a0: f32 = if focus_ch < 0 || focus_ch == 0 { 1.0 } else { 0.22 };
    pb.reset();
    for i in 0..7 {
        let tx = i / 6.0;
        let ty = 1.0 - max(0.02, min(0.98, (s0[i] * prod_scale) / max_y));
        let pt = kui_ui::point(tx * pw, 2.0 + ty * (ph - 4.0));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.8, c0.opacity(a0), false);

    // Series 1: Marketplace
    let a1: f32 = if focus_ch < 0 || focus_ch == 1 { 1.0 } else { 0.22 };
    pb.reset();
    for i in 0..7 {
        let tx = i / 6.0;
        let ty = 1.0 - max(0.02, min(0.98, (s1[i] * prod_scale) / max_y));
        let pt = kui_ui::point(tx * pw, 2.0 + ty * (ph - 4.0));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.8, c1.opacity(a1), false);

    // Series 2: Wholesale
    let a2: f32 = if focus_ch < 0 || focus_ch == 2 { 1.0 } else { 0.22 };
    pb.reset();
    for i in 0..7 {
        let tx = i / 6.0;
        let ty = 1.0 - max(0.02, min(0.98, (s2[i] * prod_scale) / max_y));
        let pt = kui_ui::point(tx * pw, 2.0 + ty * (ph - 4.0));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.8, c2.opacity(a2), false);

    // Series 3: Subscriptions
    let a3: f32 = if focus_ch < 0 || focus_ch == 3 { 1.0 } else { 0.22 };
    pb.reset();
    for i in 0..7 {
        let tx = i / 6.0;
        let ty = 1.0 - max(0.02, min(0.98, (s3[i] * prod_scale) / max_y));
        let pt = kui_ui::point(tx * pw, 2.0 + ty * (ph - 4.0));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.8, c3.opacity(a3), false);

    kui_ui::canvas_el(ui, pw, ph, dl.vertices)
}

fn draw_compare_chart(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    cur: const f32[:],
    prev: const f32[:],
    max_y: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let pw = max(40.0, w_px);
    let ph = max(40.0, h_px);

    for gi in 0..3 {
        let gy = 2.0 + (ph - 4.0) * (gi / 2.0);
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(pw, gy));
        pb.stroke_into(dl, 1.0, p.line, false);
    }

    let c_cur = kui_ui::rgb(0x4fb0fe);
    let c_prev = if p.dark { kui_ui::rgb(0x4fb0fe).opacity(0.45) } else { kui_ui::rgb(0xa6d7fe) };

    // Previous week line
    pb.reset();
    for i in 0..prev.len {
        let tx = i / max(1.0, (prev.len - 1) as f32);
        let ty = 1.0 - max(0.02, min(0.98, prev[i] / max_y));
        let pt = kui_ui::point(tx * pw, 2.0 + ty * (ph - 4.0));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.6, c_prev, false);

    // Current week line
    pb.reset();
    for i in 0..cur.len {
        let tx = i / max(1.0, (cur.len - 1) as f32);
        let ty = 1.0 - max(0.02, min(0.98, cur[i] / max_y));
        let pt = kui_ui::point(tx * pw, 2.0 + ty * (ph - 4.0));
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.8, c_cur, false);

    kui_ui::canvas_el(ui, pw, ph, dl.vertices)
}

fn analytics_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home, badge: "" },
        kui::ShellNavItem { id: "revenue", label: kui::tr(ui, "Revenue", "营收"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "invoices", label: kui::tr(ui, "Invoices", "账单发票"), icon: kui::ProIcon.PageDoc, badge: "12" },
        kui::ShellNavItem { id: "payouts", label: kui::tr(ui, "Payouts", "结算打款"), icon: kui::ProIcon.CreditCard, badge: "" },
        kui::ShellNavItem { id: "customers", label: kui::tr(ui, "Customers", "客户"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "online-store", label: kui::tr(ui, "Online store", "在线商店"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "marketplace", label: kui::tr(ui, "Marketplace", "应用市场"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "wholesale", label: kui::tr(ui, "Wholesale", "企业批发"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "subscriptions", label: kui::tr(ui, "Subscriptions", "订阅续费"), icon: kui::ProIcon.Refresh, badge: "" },
    ]
}

fn render_chart_with_axes(
    ui: kui_ui::Ui&,
    y0: const u8[:],
    y1: const u8[:],
    y2: const u8[:],
    x_lbls: const u8[:][3],
    h_px: f32,
    canvas_node: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(5.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .h(h_px)
                        .w(30.0)
                        .flex_none()
                        .flex_col()
                        .justify_between()
                        .items_end()
                        .child(kui_ui::text_el(ui, y0).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, y1).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, y2).text_size(10.5).text_color(p.muted).whitespace_nowrap()),
                )
                .child(kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden().child(canvas_node)),
        )
        .child(
            kui_ui::div(ui)
                .pl(38.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, x_lbls[0]).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, x_lbls[1]).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, x_lbls[2]).text_size(10.5).text_color(p.muted).whitespace_nowrap()),
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;
    let compact_kpi = ui.viewport_w < 1020.0;
    let kpi_font: f32 = if compact_kpi { 19.0 } else { 22.0 };
    let pop_bg = if p.dark { kui_ui::rgb(0x1b1b1e) } else { kui_ui::rgb(0xffffff) };

    let p_scale = period_scale(st.period);
    let c_scale = channel_scale(st.channel_filter);
    let pr_scale = product_scale(st.product_filter);
    let scale = p_scale * c_scale * pr_scale;
    let x_lbls = period_x_axis(st.period);

    // ── Header (48px) ────────────────────────────────────────────────────────────
    var filter_pills = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if st.channel_filter >= 0 {
        let cl_ch_eid = kui_ui::eid_child(root_id, "clear-ch-pill");
        if ui.was_clicked(cl_ch_eid) {
            st.channel_filter = -1;
            st.active_nav = 1;
        }
        filter_pills = filter_pills.child(
            kui_ui::div(ui)
                .id_u64(cl_ch_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(22.0)
                .px_pad(8.0)
                .rounded_full()
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, channel_name(ui, st.channel_filter)).text_size(11.5).font_medium().text_color(p.blue).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.blue)),
        );
    }
    if st.product_filter >= 0 {
        let cl_pr_eid = kui_ui::eid_child(root_id, "clear-pr-pill");
        if ui.was_clicked(cl_pr_eid) { st.product_filter = -1; }
        filter_pills = filter_pills.child(
            kui_ui::div(ui)
                .id_u64(cl_pr_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(22.0)
                .px_pad(8.0)
                .rounded_full()
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, product_name(ui, st.product_filter)).text_size(11.5).font_medium().text_color(p.blue).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.blue)),
        );
    }

    let per_eid = kui_ui::eid_child(root_id, "period-btn");
    if ui.was_clicked(per_eid) { st.period_menu_open = !st.period_menu_open; }
    let period_btn = kui_ui::div(ui)
        .id_u64(per_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .h(28.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 13.0, p.muted))
        .child(kui_ui::text_el(ui, period_label(ui, st.period)).text_size(12.0).text_color(p.text).whitespace_nowrap())
        .child(kui::pro_icon(ui, if st.period_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

    let exp_btn, exp_hit = kui::pro_btn_icon(ui, str(st.id_str, "-export"), kui::ProIcon.Download, kui::tr(ui, "Export", "导出"), kui::ProBtnStyle.Secondary, 28.0);
    if exp_hit { st.toast_code = 1; }

    var save_btn = kui_ui::div(ui);
    var save_hit = false;
    if st.saved_report {
        let sb, sh = kui::pro_btn_icon(ui, str(st.id_str, "-save"), kui::ProIcon.Check, kui::tr(ui, "Saved report", "已保存报表"), kui::ProBtnStyle.Primary, 28.0);
        save_btn = sb;
        save_hit = sh;
    } else {
        let sb, sh = kui::pro_btn(ui, str(st.id_str, "-save"), kui::tr(ui, "Save as report", "存为报表"), kui::ProBtnStyle.Primary, 28.0);
        save_btn = sb;
        save_hit = sh;
    }
    if save_hit {
        st.saved_report = true;
        st.toast_code = 2;
    }

    let header = kui_ui::div(ui)
        .min_h(48.0)
        .px_pad(16.0)
        .py_pad(8.0)
        .flex_none()
        .bg(p.panel)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Analytics", "数据分析")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue", "营收")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(filter_pills),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(period_btn)
                .child(exp_btn)
                .child(save_btn),
        );

    // ── 1. KPI stat cards (4 cards) ──────────────────────────────────────────────
    let gross_val = fmt_dollars(96412.0 * scale);
    let cust_n: i64 = max(12, (2847.0 * scale) as i64);
    let cust_val = fmt_int_grouped(cust_n);
    let conv_val = match st.period { Last24Hours => "3.41%", Last7Days => "3.24%", Last30Days => "3.18%", Last90Days => "3.09%" };
    let ref_val = match st.period { Last24Hours => "1.5%", Last7Days => "1.8%", Last30Days => "1.9%", Last90Days => "2.1%" };

    let b0: f32[7] = [0.42, 0.56, 0.48, 0.68, 0.62, 0.84, 1.0];
    let b1: f32[7] = [0.50, 0.58, 0.55, 0.66, 0.72, 0.80, 0.94];
    let b2: f32[7] = [0.65, 0.52, 0.70, 0.60, 0.78, 0.74, 0.90];
    let b3: f32[7] = [0.88, 0.78, 0.82, 0.68, 0.64, 0.54, 0.44];

    var stat_cards: kui_ui::El[4] = [kui_ui::div(ui), kui_ui::div(ui), kui_ui::div(ui), kui_ui::div(ui)];
    for si in 0..4 {
        let s_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "stat"), si);
        if ui.was_clicked(s_eid) {
            st.selected_stat = if st.selected_stat == si { -1 } else { si };
        }
        let is_sel = st.selected_stat == si;
        let is_dim = st.selected_stat >= 0 && !is_sel;
        let lbl = if si == 0 { kui::tr(ui, "Gross revenue", "总营收") }
            else if si == 1 { kui::tr(ui, "Active customers", "活跃客户") }
            else if si == 2 { kui::tr(ui, "Conversion", "转化率") }
            else { kui::tr(ui, "Refund rate", "退款率") };
        let val: const u8[:] = if si == 0 { gross_val } else if si == 1 { cust_val } else if si == 2 { conv_val } else { ref_val };
        let delta = if si == 0 { "12.5%" } else if si == 1 { "8.2%" } else if si == 2 { "0.4%" } else { "0.3%" };
        let up = si != 3;
        let mini = if si == 0 { draw_mini_bars(ui, b0, is_sel, compact_kpi, p) }
            else if si == 1 { draw_mini_bars(ui, b1, is_sel, compact_kpi, p) }
            else if si == 2 { draw_mini_bars(ui, b2, is_sel, compact_kpi, p) }
            else { draw_mini_bars(ui, b3, is_sel, compact_kpi, p) };

        var card = kui_ui::div(ui)
            .id_u64(s_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .flex_1()
            .min_w(0.0)
            .overflow_hidden()
            .p(if compact_kpi { 11.0 } else { 14.0 })
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(if is_sel { p.blue } else { p.line })
            .cursor_pointer()
            .flex_col()
            .justify_between()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .min_w(0.0)
                    .flex_col()
                    .child(kui_ui::text_el(ui, lbl).text_size(12.0).text_color(p.text).truncate())
                    .child(kui_ui::text_el(ui, val).mt(2.0).text_size(kpi_font).font_medium().text_color(p.strong).whitespace_nowrap()),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_end()
                    .justify_between()
                    .gap(6.0)
                    .child(render_delta_pill(ui, delta, up, true, p))
                    .child(mini),
            );
        if is_dim { card = card.opacity(0.52); }
        stat_cards[si] = card;
    }

    let stats_grid = if narrow {
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(10.0)
            .child(kui_ui::div(ui).w_full().flex_row().gap(10.0).child(stat_cards[0]).child(stat_cards[1]))
            .child(kui_ui::div(ui).w_full().flex_row().gap(10.0).child(stat_cards[2]).child(stat_cards[3]))
    } else {
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .gap(10.0)
            .child(stat_cards[0])
            .child(stat_cards[1])
            .child(stat_cards[2])
            .child(stat_cards[3])
    };

    // ── 2. Middle row: Revenue by channel + Revenue breakdown ────────────────────
    let ch_w: f32 = if narrow { 460.0 } else { 440.0 };
    let ch_canvas = draw_channel_chart(ui, ch_w, 156.0, pr_scale, st.channel_filter, p);
    let ch_chart = render_chart_with_axes(ui, "$6k", "$3k", "$0", x_lbls, 156.0, ch_canvas, p);

    let ch_colors: kgpui::Hsla[4] = [kui_ui::rgb(0x4fb0fe), kui_ui::rgb(0xee3e9e), kui_ui::rgb(0xa651f0), kui_ui::rgb(0x13b3a0)];
    var legend_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    for ci in 0..4 {
        let leg_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "ch-leg"), ci);
        if ui.was_clicked(leg_eid) {
            if st.channel_filter == ci {
                st.channel_filter = -1;
                st.active_nav = 1;
            } else {
                st.channel_filter = ci;
                st.active_nav = 5 + ci;
            }
        }
        let is_act = st.channel_filter == ci;
        legend_row = legend_row.child(
            kui_ui::div(ui)
                .id_u64(leg_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .px_pad(6.0)
                .py_pad(2.0)
                .rounded(5.0)
                .bg(if is_act { p.chip_hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(ch_colors[ci]))
                .child(kui_ui::text_el(ui, channel_name(ui, ci)).text_size(11.5).text_color(if is_act { p.ink } else { p.muted }).whitespace_nowrap()),
        );
    }

    let ch_headline = fmt_k_one_dec(96.4 * scale, true);
    let ch_delta = fmt_k_one_dec(7.9 * scale, true);

    let main_chart_card = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(14.0)
                .flex_1()
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue by channel", "各渠道营收")).text_size(13.0).text_color(p.text))
                        .child(kui_ui::text_el(ui, ch_headline).mt(2.0).text_size(kpi_font).font_medium().text_color(p.strong).whitespace_nowrap())
                        .child(kui_ui::div(ui).mt(4.0).flex_row().items_center().child(render_delta_pill(ui, ch_delta, true, true, p))),
                )
                .child(ch_chart),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(14.0)
                .py_pad(9.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Top 4 channels", "前 4 大渠道")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(legend_row),
        );

    // Revenue breakdown card
    let bd_sp0: f32[7] = [0.0, 0.4, 0.2, 0.6, 0.4, 0.8, 1.0];
    let bd_sp1: f32[7] = [0.5, 0.0, 1.0, 0.5, 0.0, 0.5, 0.0];
    let bd_sp2: f32[7] = [1.0, 0.67, 0.67, 0.33, 0.33, 0.0, 0.0];
    let bd_sp3: f32[7] = [0.0, 0.33, 0.33, 0.67, 0.33, 0.67, 1.0];
    let bd_sp4: f32[7] = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    let bd_sp5: f32[7] = [0.0, 0.2, 0.2, 0.4, 0.6, 0.6, 1.0];

    let bd_raw: f32[6] = [104210.0, -4180.0, -1734.0, 2940.0, 8316.0, 96412.0];
    let bd_fracs: f32[6] = [1.0, 0.08, 0.05, 0.07, 0.14, 0.92];

    var bd_list = kui_ui::div(ui).mt(10.0).flex_col();
    for bi in 0..6 {
        let lbl = if bi == 0 { kui::tr(ui, "Gross sales", "商品总营收额") }
            else if bi == 1 { kui::tr(ui, "Discounts", "折扣减免") }
            else if bi == 2 { kui::tr(ui, "Refunds", "退款冲销") }
            else if bi == 3 { kui::tr(ui, "Shipping", "运费收入") }
            else if bi == 4 { kui::tr(ui, "Taxes", "税费代收") }
            else { kui::tr(ui, "Net revenue", "净营收") };
        let tone = if bi == 1 || bi == 2 { AnalyticsSparkTone.Down }
            else if bi == 4 { AnalyticsSparkTone.Flat }
            else { AnalyticsSparkTone.Up };
        let bar_col = match tone {
            Up => if p.dark { p.green } else { p.green_ink },
            Down => p.red,
            Flat => p.blue,
        };
        let sp_el = if bi == 0 { draw_sparkline(ui, bd_sp0, tone, p) }
            else if bi == 1 { draw_sparkline(ui, bd_sp1, tone, p) }
            else if bi == 2 { draw_sparkline(ui, bd_sp2, tone, p) }
            else if bi == 3 { draw_sparkline(ui, bd_sp3, tone, p) }
            else if bi == 4 { draw_sparkline(ui, bd_sp4, tone, p) }
            else { draw_sparkline(ui, bd_sp5, tone, p) };

        var row = kui_ui::div(ui)
            .h(36.0)
            .px_pad(6.0)
            .rounded(7.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(kui_ui::text_el(ui, lbl).flex_1().min_w(0.0).truncate().text_size(12.5).text_color(p.muted))
            .child(kui_ui::div(ui).w(28.0).flex_none().child(kui::pro_spring_bar(ui, bd_fracs[bi], bar_col, 4.0)))
            .child(kui_ui::text_el(ui, fmt_dollars(bd_raw[bi] * scale)).flex_none().text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::div(ui).flex_none().child(sp_el));
        if (bi % 2) == 1 { row = row.bg(p.hover); }
        bd_list = bd_list.child(row);
    }

    var breakdown_card = kui_ui::div(ui)
        .p(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue breakdown", "营收构成")).text_size(12.5).text_color(p.muted))
        .child(bd_list);
    if narrow { breakdown_card = breakdown_card.w_full(); } else { breakdown_card = breakdown_card.w(292.0).flex_none(); }

    let mid_row = if narrow {
        kui_ui::div(ui).w_full().flex_col().gap(10.0).child(main_chart_card).child(breakdown_card)
    } else {
        kui_ui::div(ui).w_full().flex_row().gap(10.0).child(main_chart_card).child(breakdown_card)
    };

    // ── 3. Bottom row: Top products + Sessions over time + Average order value ───
    let prod_raw: f32[4] = [38400.0, 24150.0, 18920.0, 9640.0];
    let prod_shares: f32[4] = [1.0, 0.629, 0.493, 0.251];
    let prod_scale_s = p_scale * c_scale;
    let bar_blue = kui_ui::rgb(0x4fb0fe);

    var prod_list = kui_ui::div(ui).flex_col().gap(12.0);
    for pi in 0..4 {
        let pr_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "product"), pi);
        if ui.was_clicked(pr_eid) {
            st.product_filter = if st.product_filter == pi { -1 } else { pi };
        }
        let is_flt = st.product_filter == pi;
        let is_dim = st.product_filter >= 0 && !is_flt;
        var prow = kui_ui::div(ui)
            .id_u64(pr_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .rounded(6.0)
            .cursor_pointer()
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(10.0)
                    .child(kui_ui::text_el(ui, product_name(ui, pi)).min_w(0.0).truncate().text_size(12.5).text_color(if is_flt { p.ink } else { p.muted }))
                    .child(kui_ui::text_el(ui, fmt_dollars(prod_raw[pi] * prod_scale_s)).flex_none().text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()),
            )
            .child(kui::pro_spring_bar(ui, if is_dim { prod_shares[pi] * 0.65 } else { prod_shares[pi] }, bar_blue, 6.0));
        if is_dim { prow = prow.opacity(0.45); }
        prod_list = prod_list.child(prow);
    }

    let products_card = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .p(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Top products", "热门产品")).text_size(12.5).text_color(p.muted))
        .child(prod_list);

    let sess_cur: f32[7] = [1.82, 2.14, 1.96, 2.48, 2.71, 2.39, 2.95];
    let sess_prev: f32[7] = [1.65, 1.72, 1.88, 1.79, 2.01, 1.94, 2.10];
    let mini_cw: f32 = if narrow { 460.0 } else { 196.0 };
    let sess_canvas = draw_compare_chart(ui, mini_cw, 98.0, sess_cur, sess_prev, 3.0, p);
    let sess_chart = render_chart_with_axes(ui, "3k", "1.5k", "0", x_lbls, 98.0, sess_canvas, p);
    let sessions_val = fmt_k_one_dec(16.4 * scale, false);

    let sessions_card = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(14.0)
                .flex_1()
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Sessions over time", "会话趋势")).text_size(12.5).text_color(p.text).truncate())
                        .child(kui_ui::text_el(ui, sessions_val).mt(2.0).text_size(kpi_font).font_medium().text_color(p.strong).whitespace_nowrap())
                        .child(kui_ui::div(ui).mt(4.0).flex_row().items_center().child(render_delta_pill(ui, "2.3k", true, true, p))),
                )
                .child(sess_chart),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(14.0)
                .py_pad(9.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui_ui::text_el(ui, kui::tr(ui, "This week vs. last week", "本周对比上周")).text_size(11.5).text_color(p.muted).truncate()),
        );

    let aov_cur: f32[7] = [118.0, 124.0, 121.0, 132.0, 129.0, 137.0, 141.0];
    let aov_prev: f32[7] = [112.0, 115.0, 119.0, 117.0, 121.0, 120.0, 124.0];
    let aov_canvas = draw_compare_chart(ui, mini_cw, 98.0, aov_cur, aov_prev, 160.0, p);
    let aov_chart = render_chart_with_axes(ui, "$160", "$80", "$0", x_lbls, 98.0, aov_canvas, p);

    let aov_card = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .p(14.0)
                .flex_1()
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Average order value", "平均客单价")).text_size(12.5).text_color(p.text).truncate())
                        .child(kui_ui::text_el(ui, "$141").mt(2.0).text_size(kpi_font).font_medium().text_color(p.strong).whitespace_nowrap())
                        .child(kui_ui::div(ui).mt(4.0).flex_row().items_center().child(render_delta_pill(ui, "$17", true, true, p))),
                )
                .child(aov_chart),
        )
        .child(
            kui_ui::div(ui)
                .px_pad(14.0)
                .py_pad(9.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui_ui::text_el(ui, kui::tr(ui, "This week vs. last week", "本周对比上周")).text_size(11.5).text_color(p.muted).truncate()),
        );

    let bot_row = if narrow {
        kui_ui::div(ui).w_full().flex_col().gap(10.0).child(products_card).child(sessions_card).child(aov_card)
    } else {
        kui_ui::div(ui).w_full().flex_row().gap(10.0).child(products_card).child(sessions_card).child(aov_card)
    };

    var page = kui_ui::div(ui)
        .relative()
        .size_full()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(root_id, "scroll"))
                .flex_1()
                .min_h(0.0)
                .overflow_y_scroll()
                .px_pad(16.0)
                .pb(18.0)
                .flex_col()
                .gap(10.0)
                .child(stats_grid)
                .child(mid_row)
                .child(bot_row),
        );

    // Period dropdown overlay
    if st.period_menu_open {
        var menu = kui_ui::div(ui)
            .absolute()
            .top(44.0)
            .right(160.0)
            .w(172.0)
            .p(4.0)
            .rounded(12.0)
            .bg(pop_bg)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(1.0);
        for oi in 0..4 {
            let opt_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "per-opt"), oi);
            let pr = period_from_i64(oi);
            if ui.was_clicked(opt_eid) {
                st.period = pr;
                st.period_menu_open = false;
            }
            let act = period_to_i64(st.period) == oi;
            var item = kui_ui::div(ui)
                .id_u64(opt_eid)
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .h(30.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(if act { p.select } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, period_label(ui, pr)).text_size(12.5).text_color(if act { p.ink } else { p.text }).whitespace_nowrap());
            if act { item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            menu = menu.child(item);
        }
        page = page.child(menu);
    }

    if st.toast_code > 0 {
        let tmsg: u8[>..] = if st.toast_code == 1 {
            str(kui::tr(ui, "Exported ", "已导出 "), "revenue-", period_slug(st.period), ".csv")
        } else {
            str(kui::tr(ui, "Saved to workspace reports", "已保存至工作区报表"))
        };
        page = page.child(
            kui_ui::div(ui)
                .absolute()
                .top(12.0)
                .right(14.0)
                .child(kui::pro_toast_banner(ui, tmsg, p.green)),
        );
    }

    let navs = analytics_nav_items(ui);
    let shell, next_nav = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, page, false);
    if next_nav >= 0 && next_nav != st.active_nav {
        st.active_nav = next_nav;
        if next_nav >= 5 && next_nav <= 8 {
            let ch_i = next_nav - 5;
            st.channel_filter = if st.channel_filter == ch_i { -1 } else { ch_i };
        } else if next_nav == 1 {
            st.channel_filter = -1;
        }
    }
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:analytics");
    var st = new("analytics");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            st.period = period_from_i64(v & 3);
            st.period_menu_open = ((v >> 2) & 1) != 0;
            st.selected_stat = ((v >> 3) & 7) - 1;
            st.channel_filter = ((v >> 6) & 7) - 1;
            st.product_filter = ((v >> 9) & 7) - 1;
            st.saved_report = ((v >> 12) & 1) != 0;
            st.toast_code = (v >> 13) & 3;
            st.active_nav = (v >> 15) & 15;
            st.sidebar_open = !r.bool_val;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (period_to_i64(st.period) & 3)
            | (if st.period_menu_open { 1 << 2 } else { 0 })
            | (((st.selected_stat + 1) & 7) << 3)
            | (((st.channel_filter + 1) & 7) << 6)
            | (((st.product_filter + 1) & 7) << 9)
            | (if st.saved_report { 1 << 12 } else { 0 })
            | ((st.toast_code & 3) << 13)
            | ((st.active_nav & 15) << 15);
        r.bool_val = !st.sidebar_open;
    }
    el
}
