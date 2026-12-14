// AiChatRevenue — Conversational revenue analyst screen inside AppShell with KPI cards,
// interactive YoY Trend / Regional Split / Q4 Forecast canvas charts, SQL & methodology
// fold, follow-up turns, multi-mode composer, and tabbed Stripe/HubSpot/CSV inspector.
// Source-to-source pure-K port of KUI registry/src/components/ai_chat_revenue.rs.

namespace kui_ai_chat_revenue;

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
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let COPY_OVERLAP_SVG: const u8[:] = "<path d=\"M7.5 14.5C7.5 11.2002 7.5 9.55025 8.52513 8.52513C9.55025 7.5 11.2002 7.5 14.5 7.5C17.7998 7.5 19.4497 7.5 20.4749 8.52513C21.5 9.55025 21.5 11.2002 21.5 14.5C21.5 17.7998 21.5 19.4497 20.4749 20.4749C19.4497 21.5 17.7998 21.5 14.5 21.5C11.2002 21.5 9.55025 21.5 8.52513 20.4749C7.5 19.4497 7.5 17.7998 7.5 14.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.5 16.5C6.10355 16.5 5.40533 16.5 4.84402 16.3036C3.83866 15.9518 3.0482 15.1613 2.69641 14.156C2.5 13.5947 2.5 12.8964 2.5 11.5V9.5C2.5 6.20017 2.5 4.55025 3.52513 3.52513C4.55025 2.5 6.20017 2.5 9.5 2.5H11.5C12.8964 2.5 13.5947 2.5 14.156 2.69641C15.1613 3.0482 15.9518 3.83866 16.3036 4.84402C16.5 5.40533 16.5 6.10355 16.5 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let DOWNLOAD_ARROW_SVG: const u8[:] = "<path d=\"M16.9504 12.1817C17.1981 12.814 16.5076 13.5726 15.1267 15.0899C13.6702 16.6902 12.9201 17.4904 12 17.5C11.0799 17.4904 10.3298 16.6902 8.87331 15.0899C7.49239 13.5726 6.80193 12.814 7.04964 12.1817C7.05868 12.1586 7.06851 12.1359 7.0791 12.1135C7.34928 11.542 8.24477 11.5029 10 11.5002V4.99998C10 4.53501 10 4.30253 10.0511 4.11179C10.1898 3.59414 10.5941 3.1898 11.1118 3.05111C11.3025 3 11.535 3 12 3C12.4649 3 12.6974 3 12.8882 3.05111C13.4058 3.1898 13.8102 3.59414 13.9489 4.11179C14 4.30253 14 4.53501 14 4.99998V11.5002C15.7552 11.5029 16.6507 11.542 16.9209 12.1135C16.9315 12.1359 16.9413 12.1586 16.9504 12.1817Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.00006 21H19.0001\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let THUMBS_UP_SVG: const u8[:] = "<path d=\"M2 12.5C2 11.3954 2.89543 10.5 4 10.5C5.65685 10.5 7 11.8431 7 13.5V17.5C7 19.1569 5.65685 20.5 4 20.5C2.89543 20.5 2 19.6046 2 18.5V12.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15.4787 7.80626L15.2124 8.66634C14.9942 9.37111 14.8851 9.72349 14.969 10.0018C15.0369 10.2269 15.1859 10.421 15.389 10.5487C15.64 10.7065 16.0197 10.7065 16.7791 10.7065H17.1831C19.7532 10.7065 21.0382 10.7065 21.6452 11.4673C21.7145 11.5542 21.7762 11.6467 21.8296 11.7437C22.2965 12.5921 21.7657 13.7351 20.704 16.0211C19.7297 18.1189 19.2425 19.1678 18.338 19.7852C18.2505 19.8449 18.1605 19.9013 18.0683 19.9541C17.116 20.5 15.9362 20.5 13.5764 20.5H13.0646C10.2057 20.5 8.77628 20.5 7.88814 19.6395C7 18.7789 7 17.3939 7 14.6239V13.6503C7 12.1946 7 11.4668 7.25834 10.8006C7.51668 10.1344 8.01135 9.58664 9.00069 8.49112L13.0921 3.96056C13.1947 3.84694 13.246 3.79012 13.2913 3.75075C13.7135 3.38328 14.3652 3.42464 14.7344 3.84235C14.774 3.8871 14.8172 3.94991 14.9036 4.07554C15.0388 4.27205 15.1064 4.37031 15.1654 4.46765C15.6928 5.33913 15.8524 6.37436 15.6108 7.35715C15.5838 7.46692 15.5488 7.5801 15.4787 7.80626Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let CHECK_LINE_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum RevenueApprovalMode {
    RequestApproval,
    AutoReads,
    FullAutonomy,
}

enum RevenueChartPeriod {
    Weekly,
    Monthly,
}

enum RevenueSplitGrouping {
    ByRegion,
    ByPlan,
}

enum RevenueArtifactKind {
    StripeLedger,
    HubSpotDeals,
    WeeklyCsv,
}

struct RevenueKpi {
    label: const u8[:],
    value: const u8[:],
    change: const u8[:],
    good: bool,
}

struct State {
    id_str: const u8[:],
    standalone: bool = false,
    active_nav: i64 = 5,      // "Q3 revenue review"
    sidebar_open: bool = false,
    period: RevenueChartPeriod = RevenueChartPeriod.Weekly,
    split_grouping: RevenueSplitGrouping = RevenueSplitGrouping.ByRegion,
    selected_week: i64 = 8,   // W35 default mark
    picked_bar: i64 = -1,
    panel_open: bool = false,
    artifact_kind: RevenueArtifactKind = RevenueArtifactKind.StripeLedger,
    sql_mask: i64 = 0,        // bit 0=a1, 1=a-followup
    liked_mask: i64 = 0,      // bit 0=a1, 1=a-followup
    followup_kind: i64 = 0,   // 0=none, 1=region split, 2=Q4 forecast, 3=W35 jump, 4=selected week focus
    approval_mode: RevenueApprovalMode = RevenueApprovalMode.RequestApproval,
    selected_model: i64 = 0,  // 0=Auto, 1=Claude Sonnet 4.6, 2=Claude Opus 4.7, 3=GPT-5
    open_menu: i64 = 0,       // 0=none, 1=Add, 2=Approval, 3=Model
    attach_mask: i64 = 0,     // bit 0=Stripe, 1=HubSpot, 2=Google Drive, 3=Slack
    recording: bool = false,
    toast_kind: i64 = 0,      // 0=none, 1=copied summary, 2=opened sheet, 3=copied SQL, 4=copied CSV
    toast_until: f32 = 0.0,
    copied_turn: i64 = 0,     // 0=none, 1=a1, 2=followup
    copied_until: f32 = 0.0,
}

fn new(id: const u8[:] = "ai-chat-revenue") -> State {
    State {
        id_str: id,
        standalone: false,
        active_nav: 5,
        sidebar_open: false,
        period: RevenueChartPeriod.Weekly,
        split_grouping: RevenueSplitGrouping.ByRegion,
        selected_week: 8,
        picked_bar: -1,
        panel_open: false,
        artifact_kind: RevenueArtifactKind.StripeLedger,
        sql_mask: 0,
        liked_mask: 0,
        followup_kind: 0,
        approval_mode: RevenueApprovalMode.RequestApproval,
        selected_model: 0,
        open_menu: 0,
        attach_mask: 0,
        recording: false,
        toast_kind: 0,
        toast_until: 0.0,
        copied_turn: 0,
        copied_until: 0.0,
    }
}

fn approval_mode_to_i64(m: RevenueApprovalMode) -> i64 {
    match m { RequestApproval => 0, AutoReads => 1, FullAutonomy => 2 }
}

fn approval_mode_from_i64(v: i64) -> RevenueApprovalMode {
    match v { 1 => RevenueApprovalMode.AutoReads, 2 => RevenueApprovalMode.FullAutonomy, _ => RevenueApprovalMode.RequestApproval }
}

fn approval_label(ui: kui_ui::Ui&, m: RevenueApprovalMode) -> const u8[:] {
    match m {
        RequestApproval => kui::tr(ui, "Request approval", "需审批"),
        AutoReads => kui::tr(ui, "Auto-approve reads", "只读自动批准"),
        FullAutonomy => kui::tr(ui, "Full autonomy", "全自动执行"),
    }
}

fn artifact_to_i64(k: RevenueArtifactKind) -> i64 {
    match k { StripeLedger => 0, HubSpotDeals => 1, WeeklyCsv => 2 }
}

fn artifact_from_i64(v: i64) -> RevenueArtifactKind {
    match v { 1 => RevenueArtifactKind.HubSpotDeals, 2 => RevenueArtifactKind.WeeklyCsv, _ => RevenueArtifactKind.StripeLedger }
}

fn model_name(idx: i64) -> const u8[:] {
    match idx {
        1 => "Claude Sonnet 4.6",
        2 => "Claude Opus 4.7",
        3 => "GPT-5",
        _ => "Auto",
    }
}

fn analyst_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("RevenueAnalyst");
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let on = cells[r * 3 + c];
            row = row.child(kui_ui::div(ui).size(3.0).rounded(0.75).bg(if on { color } else { kgpui::transparent_black() }));
        }
        grid = grid.child(row);
    }
    grid
}

fn render_kpi_card(ui: kui_ui::Ui&, kpi: RevenueKpi, edge: kgpui::Hsla, good_c: kgpui::Hsla, bad_c: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1().min_w_0().px_pad(13.0).py_pad(11.0).rounded(12.0).bg(p.card).border_1().border_color(edge)
        .flex_col().gap(2.0)
        .child(kui_ui::text_el(ui, kpi.label).truncate().text_size(11.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, kpi.value).truncate().text_size(19.0).line_height(25.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, kpi.change).truncate().text_size(11.5).text_color(if kpi.good { good_c } else { bad_c }))
}

fn draw_trend_canvas(
    ui: kui_ui::Ui&,
    is_monthly: bool,
    sel_idx: i64,
    w_px: f32,
    h_px: f32,
    rva_blue: kgpui::Hsla,
    prev_stroke: kgpui::Hsla,
    grid_stroke: kgpui::Hsla,
    guide_stroke: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let bw = max(24.0, w_px);
    let bh = max(24.0, h_px);

    // 3 horizontal grid lines
    for gi in 0..3 {
        let gy = (gi / 2.0) * bh;
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(bw, gy));
        pb.stroke_into(dl, 1.0, grid_stroke, false);
    }

    let w_cur: f32[13] = [82.0, 86.0, 84.0, 89.0, 91.0, 94.0, 93.0, 97.0, 134.0, 104.0, 102.0, 106.0, 109.0];
    let w_prv: f32[13] = [74.0, 75.0, 73.0, 77.0, 78.0, 79.0, 81.0, 80.0, 84.0, 86.0, 85.0, 88.0, 90.0];
    let m_cur: f32[3] = [341.0, 375.0, 555.0];
    let m_prv: f32[3] = [299.0, 318.0, 433.0];

    let n: i64 = if is_monthly { 3 } else { 13 };
    let min_y: f32 = if is_monthly { 200.0 } else { 50.0 };
    let max_y: f32 = if is_monthly { 600.0 } else { 150.0 };
    let span = max_y - min_y;
    let denom: f32 = n - 1;

    // Dashed previous year polyline
    for i in 0..(n - 1) {
        let v0 = if is_monthly { m_prv[i] } else { w_prv[i] };
        let v1 = if is_monthly { m_prv[i + 1] } else { w_prv[i + 1] };
        let x0 = (i / denom) * bw;
        let y0 = (1.0 - kui_ui::clamp01((v0 - min_y) / span)) * bh;
        let x1 = ((i + 1) / denom) * bw;
        let y1 = (1.0 - kui_ui::clamp01((v1 - min_y) / span)) * bh;
        // 4 short dash steps per segment
        for ds in 0..4 {
            let t0 = ds * 0.25;
            let t1 = t0 + 0.14;
            pb.reset();
            pb.move_to(kui_ui::point(x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0));
            pb.line_to(kui_ui::point(x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1));
            pb.stroke_into(dl, 1.3, prev_stroke, false);
        }
    }

    // Soft translucent area under current series
    pb.reset();
    let v_first = if is_monthly { m_cur[0] } else { w_cur[0] };
    pb.move_to(kui_ui::point(0.0, bh));
    pb.line_to(kui_ui::point(0.0, (1.0 - kui_ui::clamp01((v_first - min_y) / span)) * bh));
    for i in 1..n {
        let v = if is_monthly { m_cur[i] } else { w_cur[i] };
        let x = (i / denom) * bw;
        let y = (1.0 - kui_ui::clamp01((v - min_y) / span)) * bh;
        pb.line_to(kui_ui::point(x, y));
    }
    pb.line_to(kui_ui::point(bw, bh));
    pb.close();
    pb.fill_into(dl, rva_blue.opacity(if dark { 0.14 } else { 0.10 }));

    // Solid current-year curve
    pb.reset();
    for i in 0..n {
        let v = if is_monthly { m_cur[i] } else { w_cur[i] };
        let x = (i / denom) * bw;
        let y = (1.0 - kui_ui::clamp01((v - min_y) / span)) * bh;
        if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
    }
    pb.stroke_into(dl, 2.0, rva_blue, true);

    // Active vertical guide + ringed point dots
    let ai = if sel_idx >= 0 && sel_idx < n { sel_idx } else { n - 1 };
    let ax = (ai / denom) * bw;
    let cur_v = if is_monthly { m_cur[ai] } else { w_cur[ai] };
    let prv_v = if is_monthly { m_prv[ai] } else { w_prv[ai] };
    let ay = (1.0 - kui_ui::clamp01((cur_v - min_y) / span)) * bh;
    let py = (1.0 - kui_ui::clamp01((prv_v - min_y) / span)) * bh;

    pb.reset();
    pb.move_to(kui_ui::point(ax, 0.0));
    pb.line_to(kui_ui::point(ax, bh));
    pb.stroke_into(dl, 1.0, guide_stroke, false);

    // Previous point ringed dot
    pb.reset(); pb.add_circle(ax, py, 4.5, 16); pb.fill_into(dl, card_bg);
    pb.reset(); pb.add_circle(ax, py, 3.0, 16); pb.fill_into(dl, prev_stroke);
    // Current point ringed dot
    pb.reset(); pb.add_circle(ax, ay, 5.5, 16); pb.fill_into(dl, card_bg);
    pb.reset(); pb.add_circle(ax, ay, 3.8, 16); pb.fill_into(dl, rva_blue);

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn draw_forecast_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    rva_blue: kgpui::Hsla,
    violet_c: kgpui::Hsla,
    target_c: kgpui::Hsla,
    grid_stroke: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let bw = max(24.0, w_px);
    let bh = max(24.0, h_px);
    let min_v: f32 = 60.0;
    let span: f32 = 100.0; // 60..160

    for gi in 0..3 {
        let gy = (gi / 2.0) * bh;
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(bw, gy));
        pb.stroke_into(dl, 1.0, grid_stroke, false);
    }

    // Dashed target line at $115K
    let ty = (1.0 - (115.0 - min_v) / span) * bh;
    for ds in 0..24 {
        let x0 = (ds / 24.0) * bw;
        let x1 = min(bw, x0 + bw / 48.0);
        pb.reset();
        pb.move_to(kui_ui::point(x0, ty));
        pb.line_to(kui_ui::point(x1, ty));
        pb.stroke_into(dl, 1.2, target_c, false);
    }

    let act: f32[4] = [104.0, 102.0, 106.0, 109.0];
    let fc: f32[10] = [109.0, 111.0, 113.0, 115.0, 118.0, 121.0, 126.0, 132.0, 129.0, 134.0];

    // Confidence band around forecast (indices 3..12)
    pb.reset();
    for k in 0..10 {
        let idx = 3 + k;
        let spread = 4.0 + k * 1.6;
        let x = (idx / 12.0) * bw;
        let y = (1.0 - kui_ui::clamp01((fc[k] + spread - min_v) / span)) * bh;
        if k == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
    }
    for rev in 0..10 {
        let k = 9 - rev;
        let idx = 3 + k;
        let spread = 4.0 + k * 1.6;
        let x = (idx / 12.0) * bw;
        let y = (1.0 - kui_ui::clamp01((fc[k] - spread - min_v) / span)) * bh;
        pb.line_to(kui_ui::point(x, y));
    }
    pb.close();
    pb.fill_into(dl, violet_c.opacity(if dark { 0.16 } else { 0.12 }));

    // Actual solid line (indices 0..3)
    pb.reset();
    for i in 0..4 {
        let x = (i / 12.0) * bw;
        let y = (1.0 - kui_ui::clamp01((act[i] - min_v) / span)) * bh;
        if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
    }
    pb.stroke_into(dl, 2.0, rva_blue, true);

    // Forecast dashed violet line (indices 3..12)
    for k in 0..9 {
        let x0 = ((3 + k) / 12.0) * bw;
        let y0 = (1.0 - kui_ui::clamp01((fc[k] - min_v) / span)) * bh;
        let x1 = ((4 + k) / 12.0) * bw;
        let y1 = (1.0 - kui_ui::clamp01((fc[k + 1] - min_v) / span)) * bh;
        for ds in 0..3 {
            let t0: f32 = ds * 0.34;
            let t1: f32 = min(1.0, t0 + 0.18);
            pb.reset();
            pb.move_to(kui_ui::point(x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0));
            pb.line_to(kui_ui::point(x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1));
            pb.stroke_into(dl, 1.8, violet_c, false);
        }
    }

    // End dot at W48 ($134K)
    let ex = bw;
    let ey = (1.0 - kui_ui::clamp01((134.0 - min_v) / span)) * bh;
    pb.reset(); pb.add_circle(ex - 2.0, ey, 5.5, 16); pb.fill_into(dl, card_bg);
    pb.reset(); pb.add_circle(ex - 2.0, ey, 3.8, 16); pb.fill_into(dl, violet_c);

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn render_action_svg_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    svg_markup: const u8[:],
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let fg = if active { p.blue } else { p.muted };
    let bg = if active { p.accent_soft } else { kgpui::transparent_black() };
    kui_ui::div(ui)
        .id_u64(eid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .size(28.0).rounded(7.0).bg(bg).hover_bg(p.hover)
        .flex_row().items_center().justify_center()
        .child(kui_ui::svg_el(ui, svg_markup, 14.0, 24.0, fg))
}

fn render_turn_footer(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    turn_idx: i64, // 0=a1, 1=followup
    sql_snippet: const u8[:],
    now_s: f32,
    rva_blue: kgpui::Hsla,
    rva_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bit = (1 as i64) << turn_idx;
    let sql_open = (st.sql_mask & bit) != 0;
    let liked = (st.liked_mask & bit) != 0;
    let is_copied = st.copied_turn == (turn_idx + 1) && now_s < st.copied_until;

    let stripe_id = kui_ui::eid_index(kui_ui::eid_child(base, "src-stripe"), turn_idx);
    let hs_id = kui_ui::eid_index(kui_ui::eid_child(base, "src-hubspot"), turn_idx);
    let sql_id = kui_ui::eid_index(kui_ui::eid_child(base, "sql-btn"), turn_idx);
    let cp_id = kui_ui::eid_index(kui_ui::eid_child(base, "act-copy"), turn_idx);
    let dl_id = kui_ui::eid_index(kui_ui::eid_child(base, "act-dl"), turn_idx);
    let lk_id = kui_ui::eid_index(kui_ui::eid_child(base, "act-like"), turn_idx);

    if ui.was_clicked(stripe_id) { st.artifact_kind = RevenueArtifactKind.StripeLedger; st.panel_open = true; }
    if ui.was_clicked(hs_id) { st.artifact_kind = RevenueArtifactKind.HubSpotDeals; st.panel_open = true; }
    if ui.was_clicked(sql_id) { st.sql_mask = st.sql_mask ^ bit; }
    if ui.was_clicked(cp_id) {
        st.copied_turn = turn_idx + 1;
        st.copied_until = now_s + 1.8;
        st.toast_kind = 1;
        st.toast_until = now_s + 2.4;
    }
    if ui.was_clicked(dl_id) {
        st.artifact_kind = RevenueArtifactKind.WeeklyCsv;
        st.panel_open = true;
        st.toast_kind = 2;
        st.toast_until = now_s + 2.4;
    }
    if ui.was_clicked(lk_id) { st.liked_mask = st.liked_mask ^ bit; }

    let regen_el, regen_clk = kui::pro_icon_btn(ui, str(st.id_str, ":regen:", turn_idx), kui::ProIcon.Refresh, kui::tr(ui, "Regenerate", "重新生成"), 28.0, false);
    if regen_clk {
        st.toast_kind = 1;
        st.toast_until = now_s + 1.6;
    }

    let row = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "From", "数据来自")).text_size(11.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui).id_u64(stripe_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Stripe").whitespace_nowrap().text_size(11.5).text_color(p.text))
                )
                .child(
                    kui_ui::div(ui).id_u64(hs_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center()
                        .child(kui_ui::text_el(ui, "HubSpot").whitespace_nowrap().text_size(11.5).text_color(p.text))
                )
                .child(
                    kui_ui::div(ui).id_u64(sql_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(20.0).px_pad(7.0).rounded(6.0).bg(if sql_open { p.accent_soft } else { p.chip }).hover_bg(p.chip_hover)
                        .flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "SQL & methodology", "查询与口径")).whitespace_nowrap().text_size(11.0).text_color(if sql_open { rva_blue } else { p.muted }))
                        .child(kui::pro_icon(ui, if sql_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, if sql_open { rva_blue } else { p.muted }))
                )
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(2.0).flex_none()
                .child(render_action_svg_btn(ui, cp_id, if is_copied { CHECK_LINE_SVG } else { COPY_OVERLAP_SVG }, is_copied, p))
                .child(render_action_svg_btn(ui, dl_id, DOWNLOAD_ARROW_SVG, false, p))
                .child(render_action_svg_btn(ui, lk_id, THUMBS_UP_SVG, liked, p))
                .child(regen_el)
        );

    var wrap = kui_ui::div(ui).w_full().flex_col().gap(8.0).child(row);
    if sql_open {
        let cp_sql_el, cp_sql_clk = kui::pro_btn_icon(ui, str(st.id_str, ":cp-sql:", turn_idx), kui::ProIcon.Copy, kui::tr(ui, "Copy SQL", "复制 SQL"), kui::ProBtnStyle.Secondary, 26.0);
        if cp_sql_clk {
            st.toast_kind = 3;
            st.toast_until = now_s + 2.4;
        }
        wrap = wrap.child(
            kui_ui::div(ui)
                .w_full().p(11.0).rounded(11.0).bg(p.subtle).border_1().border_color(rva_edge).flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Read-only warehouse query · accrual net of refunds", "只读数仓查询 · 已扣除退款净额口径")).text_size(11.5).font_medium().text_color(p.muted))
                        .child(cp_sql_el)
                )
                .child(
                    kui_ui::div(ui).w_full().px_pad(10.0).py_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_soft)
                        .child(kui_ui::text_el(ui, sql_snippet).font_mono().text_size(11.0).line_height(16.5).text_color(p.text))
                )
        );
    }
    wrap
}

fn render_split_card(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    is_w35: bool,
    rva_blue: kgpui::Hsla,
    rva_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let reg_tab_id = kui_ui::eid_child(base, "sgrp-reg");
    let pln_tab_id = kui_ui::eid_child(base, "sgrp-pln");
    if ui.was_clicked(reg_tab_id) { st.split_grouping = RevenueSplitGrouping.ByRegion; st.picked_bar = -1; }
    if ui.was_clicked(pln_tab_id) { st.split_grouping = RevenueSplitGrouping.ByPlan; st.picked_bar = -1; }

    let by_plan = !is_w35 && st.split_grouping == RevenueSplitGrouping.ByPlan;
    let title = if is_w35 { "Week 35 revenue drivers" } else { "Q3 revenue by region" };
    let total_lbl = if is_w35 { "$134,000" } else { "$1,240,000" };
    let badge_lbl = if is_w35 { "+60% since W35 2025" } else { "+18% since Q3 2025" };

    var hdr = kui_ui::div(ui)
        .w_full().mb(16.0).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, title).text_size(12.5).text_color(p.text))
                .child(kui_ui::text_el(ui, total_lbl).text_size(12.5).font_medium().text_color(p.strong))
                .child(kui::pro_badge(ui, badge_lbl, kui::ProTone.Green, false))
        );

    if !is_w35 {
        hdr = hdr.child(
            kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0)
                .child(
                    kui_ui::div(ui).id_u64(reg_tab_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                        .h(22.0).px_pad(9.0).rounded(6.0).bg(if !by_plan { p.card } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Regions", "按地区")).whitespace_nowrap().text_size(11.5).font_medium().text_color(if !by_plan { p.strong } else { p.text }))
                )
                .child(
                    kui_ui::div(ui).id_u64(pln_tab_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                        .h(22.0).px_pad(9.0).rounded(6.0).bg(if by_plan { p.card } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Plans", "按方案")).whitespace_nowrap().text_size(11.5).font_medium().text_color(if by_plan { p.strong } else { p.text }))
                )
        );
    }

    let tones: kgpui::Hsla[4] = [rva_blue, p.teal, p.purple, p.amber];
    var bars_row = kui_ui::div(ui).w_full().h(168.0).border_t_1().border_b_1().border_color(p.line_soft).px_pad(8.0).flex_row().items_end().gap(10.0);
    var labels_row = kui_ui::div(ui).w_full().mt(8.0).px_pad(8.0).flex_row().gap(10.0);

    if is_w35 {
        let names: const u8[:][3] = ["EDU Annual", "Self-serve Pro", "Enterprise"];
        let vals: const u8[:][3] = ["$52,000", "$44,000", "$38,000"];
        let h_tot: f32[3] = [132.0, 112.0, 96.0];
        let h_top: f32[3] = [36.0, 38.0, 35.0];
        for i in 0..3 {
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "sbar-w35"), i);
            if ui.was_clicked(bid) { st.picked_bar = if st.picked_bar == i { -1 } else { i }; }
            let picked = st.picked_bar == i;
            let c = tones[i];
            var col = kui_ui::div(ui).id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_1().h_full().rounded(8.0).flex_col().items_center().justify_end().gap(5.0)
                .child(kui_ui::text_el(ui, vals[i]).text_size(11.5).text_color(if picked { p.strong } else { p.muted }))
                .child(
                    kui_ui::div(ui).w(48.0).h(h_tot[i]).rounded(5.0).overflow_hidden().flex_col().gap(2.0)
                        .child(kui_ui::div(ui).w_full().h(h_top[i]).bg(c.opacity(0.68)))
                        .child(kui_ui::div(ui).w_full().flex_1().bg(c))
                );
            if picked { col = col.border_1().border_color(rva_blue); }
            bars_row = bars_row.child(col);
            labels_row = labels_row.child(kui_ui::text_el(ui, names[i]).flex_1().min_w_0().truncate().text_center().text_size(11.5).text_color(p.text));
        }
    } else if by_plan {
        let names: const u8[:][3] = ["Enterprise", "Pro", "Starter"];
        let vals: const u8[:][3] = ["$670,000", "$404,000", "$166,000"];
        let h_tot: f32[3] = [136.0, 82.0, 36.0];
        for i in 0..3 {
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "sbar-pln"), i);
            if ui.was_clicked(bid) { st.picked_bar = if st.picked_bar == i { -1 } else { i }; }
            let picked = st.picked_bar == i;
            let c = tones[i];
            var col = kui_ui::div(ui).id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_1().h_full().rounded(8.0).flex_col().items_center().justify_end().gap(5.0)
                .child(kui_ui::text_el(ui, vals[i]).text_size(11.5).text_color(if picked { p.strong } else { p.muted }))
                .child(
                    kui_ui::div(ui).w(52.0).h(h_tot[i]).rounded(5.0).overflow_hidden().flex_col().gap(2.0)
                        .child(kui_ui::div(ui).w_full().h(max(5.0, h_tot[i] * 0.16)).bg(c.opacity(0.46)))
                        .child(kui_ui::div(ui).w_full().h(max(6.0, h_tot[i] * 0.28)).bg(c.opacity(0.72)))
                        .child(kui_ui::div(ui).w_full().flex_1().bg(c))
                );
            if picked { col = col.border_1().border_color(rva_blue); }
            bars_row = bars_row.child(col);
            labels_row = labels_row.child(kui_ui::text_el(ui, names[i]).flex_1().min_w_0().truncate().text_center().text_size(11.5).text_color(p.text));
        }
    } else {
        let names: const u8[:][4] = ["North America", "Europe", "APAC", "LATAM"];
        let vals: const u8[:][4] = ["$682,000", "$348,000", "$142,000", "$68,000"];
        let h_tot: f32[4] = [138.0, 72.0, 32.0, 18.0];
        for i in 0..4 {
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "sbar-reg"), i);
            if ui.was_clicked(bid) { st.picked_bar = if st.picked_bar == i { -1 } else { i }; }
            let picked = st.picked_bar == i;
            let c = tones[i];
            var col = kui_ui::div(ui).id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_1().h_full().rounded(8.0).flex_col().items_center().justify_end().gap(5.0)
                .child(kui_ui::text_el(ui, vals[i]).text_size(11.0).text_color(if picked { p.strong } else { p.muted }))
                .child(
                    kui_ui::div(ui).w(44.0).h(h_tot[i]).rounded(5.0).overflow_hidden().flex_col().gap(2.0)
                        .child(kui_ui::div(ui).w_full().h(max(3.0, h_tot[i] * 0.14)).bg(c.opacity(0.46)))
                        .child(kui_ui::div(ui).w_full().h(max(4.0, h_tot[i] * 0.31)).bg(c.opacity(0.72)))
                        .child(kui_ui::div(ui).w_full().flex_1().bg(c))
                );
            if picked { col = col.border_1().border_color(rva_blue); }
            bars_row = bars_row.child(col);
            labels_row = labels_row.child(kui_ui::text_el(ui, names[i]).flex_1().min_w_0().truncate().text_center().text_size(11.5).text_color(p.text));
        }
    }

    let y_top = if is_w35 { "$60K" } else { "$700K" };
    let y_mid = if is_w35 { "$30K" } else { "$350K" };

    kui_ui::div(ui)
        .w_full().flex_col().gap(7.0)
        .child(
            kui_ui::div(ui)
                .w_full().px_pad(16.0).pt(14.0).pb(12.0).rounded(14.0).bg(p.card).border_1().border_color(rva_edge).flex_col()
                .child(hdr)
                .child(
                    kui_ui::div(ui).w_full().flex_row().gap(10.0)
                        .child(
                            kui_ui::div(ui).h(168.0).w(36.0).flex_none().flex_col().justify_between().items_end()
                                .child(kui_ui::text_el(ui, y_top).text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, y_mid).text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "$0").text_size(10.5).text_color(p.muted))
                        )
                        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(bars_row).child(labels_row))
                )
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Click a bar to ask about it", "点击任一柱条即可追问")).pl(2.0).text_size(11.5).text_color(p.faint))
}

fn render_work_panel(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32, now_s: f32, p: kui::ProPalette) -> kui_ui::El {
    let close_el, close_clk = kui::pro_icon_btn(ui, str(st.id_str, ":art-close"), kui::ProIcon.Close, kui::tr(ui, "Close sheet", "关闭数据表"), 24.0, false);
    if close_clk { st.panel_open = false; }

    let t0_id = kui_ui::eid_child(base, "art-t0");
    let t1_id = kui_ui::eid_child(base, "art-t1");
    let t2_id = kui_ui::eid_child(base, "art-t2");
    if ui.was_clicked(t0_id) { st.artifact_kind = RevenueArtifactKind.StripeLedger; }
    if ui.was_clicked(t1_id) { st.artifact_kind = RevenueArtifactKind.HubSpotDeals; }
    if ui.was_clicked(t2_id) { st.artifact_kind = RevenueArtifactKind.WeeklyCsv; }

    let cp_csv_el, cp_csv_clk = kui::pro_btn_icon(ui, str(st.id_str, ":art-cp-csv"), kui::ProIcon.Copy, kui::tr(ui, "Copy CSV", "复制 CSV"), kui::ProBtnStyle.Secondary, 26.0);
    if cp_csv_clk {
        st.toast_kind = 4;
        st.toast_until = now_s + 2.4;
    }

    let kidx = artifact_to_i64(st.artifact_kind);
    let title = match st.artifact_kind {
        StripeLedger => kui::tr(ui, "Stripe · Q3 revenue", "Stripe · Q3 营收账本"),
        HubSpotDeals => kui::tr(ui, "HubSpot · Closed deals", "HubSpot · 签约商机"),
        WeeklyCsv => "q3-weekly-revenue.csv",
    };
    let bar_tint = match st.artifact_kind {
        StripeLedger => p.blue,
        HubSpotDeals => p.teal,
        WeeklyCsv => p.purple,
    };

    let c1s: const u8[:][5] = match st.artifact_kind {
        StripeLedger => ["Gross subscriptions", "Expansion & seats", "Refunds & credits", "Net Q3 revenue", "Ending ARR run-rate"],
        HubSpotDeals => ["University Systems EDU", "Nordisk EdTech Group", "Northwind Logistics", "Lumen Labs", "Fieldwork Studio"],
        WeeklyCsv => ["W33 (Aug 17)", "W34 (Aug 24)", "W35 (Aug 31 · Peak)", "W36 (Sep 7)", "W39 (Sep 28)"],
    };
    let c2s: const u8[:][5] = match st.artifact_kind {
        StripeLedger => ["$1,154,000", "$134,200", "-$48,200", "$1,240,000", "$5,180,000"],
        HubSpotDeals => ["Enterprise", "Enterprise", "Pro Annual", "Enterprise", "Pro Annual"],
        WeeklyCsv => ["$93,000", "$97,000", "$134,000", "$104,000", "$109,000"],
    };
    let c3s: const u8[:][5] = match st.artifact_kind {
        StripeLedger => ["+19.1%", "+24.6%", "-2.1%", "+18.2%", "+16.8%"],
        HubSpotDeals => ["$28,400", "$19,200", "$14,800", "$12,600", "$11,000"],
        WeeklyCsv => ["$81,000 LY", "$80,000 LY", "$84,000 LY", "$86,000 LY", "$90,000 LY"],
    };
    let ratios: f32[5] = match st.artifact_kind {
        StripeLedger => [0.89, 0.24, 0.11, 0.96, 1.00],
        HubSpotDeals => [1.00, 0.68, 0.52, 0.44, 0.39],
        WeeklyCsv => [0.69, 0.72, 1.00, 0.78, 0.81],
    };

    var card = kui_ui::div(ui).w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
    for ri in 0..5 {
        var r_el = kui_ui::div(ui).w_full().px_pad(11.0).py_pad(9.0).flex_col().gap(5.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                    .child(kui_ui::text_el(ui, c1s[ri]).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.ink))
                    .child(kui_ui::text_el(ui, c2s[ri]).flex_none().whitespace_nowrap().text_size(12.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, c3s[ri]).flex_none().whitespace_nowrap().text_size(11.0).text_color(p.muted))
            )
            .child(kui::pro_spring_bar(ui, ratios[ri], bar_tint, 3.5));
        if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
        card = card.child(r_el);
    }

    var snap_hdr = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if kidx == 0 { snap_hdr = snap_hdr.child(kui::brand_mark_el(ui, kui::BrandMark.Stripe, 15.0, p.purple)); }
    if kidx == 1 { snap_hdr = snap_hdr.child(kui::brand_mark_el(ui, kui::BrandMark.HubSpot, 15.0, p.amber)); }
    snap_hdr = snap_hdr.child(kui_ui::text_el(ui, kui::tr(ui, "Verified source snapshot", "已校验数据源快照")).text_size(12.0).font_medium().text_color(p.ink));

    kui_ui::div(ui)
        .w(panel_w).h_full().flex_none().border_l_1().border_color(p.line).bg(p.panel).flex_col().overflow_hidden()
        .child(
            kui_ui::div(ui).w_full().h(42.0).px_pad(12.0).border_b_1().border_color(p.line_soft).flex_none()
                .flex_row().items_center().justify_between().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.ClipboardDoc, 13.0, p.muted))
                        .child(kui_ui::text_el(ui, title).truncate().text_size(12.5).font_medium().text_color(p.ink))
                )
                .child(close_el)
        )
        .child(
            kui_ui::div(ui).w_full().px_pad(12.0).py_pad(8.0).border_b_1().border_color(p.line_soft).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui_ui::div(ui).id_u64(t0_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.0).bg(if kidx == 0 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, "Stripe").whitespace_nowrap().text_size(11.5).font_medium().text_color(if kidx == 0 { p.ink } else { p.muted })))
                .child(kui_ui::div(ui).id_u64(t1_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.0).bg(if kidx == 1 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, "HubSpot").whitespace_nowrap().text_size(11.5).font_medium().text_color(if kidx == 1 { p.ink } else { p.muted })))
                .child(kui_ui::div(ui).id_u64(t2_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.0).bg(if kidx == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Weekly CSV", "周度表")).whitespace_nowrap().text_size(11.5).font_medium().text_color(if kidx == 2 { p.ink } else { p.muted })))
        )
        .child(
            kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().p(12.0).flex_col().gap(10.0)
                .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0).child(snap_hdr).child(cp_csv_el))
                .child(card)
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "rva-draft");
    let custom_q_id = kui_ui::eid_child(base, "rva-custom-q");
    let now_s = kui_ui::now_secs() as f32;
    let rm = kui::disabled_motion();

    let rva_blue = if p.dark { kui_ui::rgb(0x4FB0FE) } else { kui_ui::rgb(0x0077ED) };
    let rva_good = if p.dark { kui_ui::rgb(0x7DCF9F) } else { kui_ui::rgb(0x167943) };
    let rva_bad = if p.dark { kui_ui::rgb(0xFF8A7A) } else { kui_ui::rgb(0xD72400) };
    let rva_edge = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.10) };
    let prev_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.42) } else { kgpui::hsla(240.0 / 360.0, 0.05, 0.22, 0.42) };
    let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.095) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let guide_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.24) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.18) };
    let mark_color = if p.dark { kgpui::hsla(216.0 / 360.0, 1.0, 0.65, 0.85) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.78) };

    if st.recording && !rm { ui.request_animation_frame(); }

    let sb_w: f32 = if !st.standalone && st.sidebar_open { 212.0 } else { 0.0 };
    let panel_w: f32 = if ui.viewport_w >= 1000.0 { 336.0 } else { 276.0 };
    let avail_w = ui.viewport_w - sb_w - (if st.panel_open { panel_w } else { 0.0 });
    let narrow = avail_w < 540.0;
    let chart_w = max(220.0, min(650.0, avail_w - 110.0));

    // Handle period toggle + week clicks + follow-up chip clicks
    let per_w_id = kui_ui::eid_child(base, "per-weekly");
    let per_m_id = kui_ui::eid_child(base, "per-monthly");
    if ui.was_clicked(per_w_id) { st.period = RevenueChartPeriod.Weekly; }
    if ui.was_clicked(per_m_id) { st.period = RevenueChartPeriod.Monthly; }

    let is_monthly = st.period == RevenueChartPeriod.Monthly;
    let n_pts: i64 = if is_monthly { 3 } else { 13 };
    for wi in 0..n_pts {
        let hit_id = kui_ui::eid_index(kui_ui::eid_child(base, "wpt"), wi);
        if ui.was_clicked(hit_id) { st.selected_week = wi; }
    }

    let next0_id = kui_ui::eid_child(base, "next-0");
    let next1_id = kui_ui::eid_child(base, "next-1");
    let next2_id = kui_ui::eid_child(base, "next-2");
    if ui.was_clicked(next0_id) { st.followup_kind = 1; ui.write_text_state(custom_q_id, "Split it by region"); }
    if ui.was_clicked(next1_id) { st.followup_kind = 2; ui.write_text_state(custom_q_id, "Forecast Q4"); }
    if ui.was_clicked(next2_id) { st.followup_kind = 3; ui.write_text_state(custom_q_id, "Why did week 35 jump?"); }

    // Week readout for active marker
    let w_lbls: const u8[:][13] = ["W27", "W28", "W29", "W30", "W31", "W32", "W33", "W34", "W35", "W36", "W37", "W38", "W39"];
    let w_cur_s: const u8[:][13] = ["$82,000", "$86,000", "$84,000", "$89,000", "$91,000", "$94,000", "$93,000", "$97,000", "$134,000", "$104,000", "$102,000", "$106,000", "$109,000"];
    let w_prv_s: const u8[:][13] = ["$74,000", "$75,000", "$73,000", "$77,000", "$78,000", "$79,000", "$81,000", "$80,000", "$84,000", "$86,000", "$85,000", "$88,000", "$90,000"];
    let m_lbls: const u8[:][3] = ["Jul", "Aug", "Sep"];
    let m_cur_s: const u8[:][3] = ["$341,000", "$375,000", "$555,000"];
    let m_prv_s: const u8[:][3] = ["$299,000", "$318,000", "$433,000"];

    let sel_i = if st.selected_week >= 0 && st.selected_week < n_pts { st.selected_week } else { n_pts - 1 };
    let tip_lbl = if is_monthly { m_lbls[sel_i] } else { w_lbls[sel_i] };
    let tip_cur = if is_monthly { m_cur_s[sel_i] } else { w_cur_s[sel_i] };
    let tip_prv = if is_monthly { m_prv_s[sel_i] } else { w_prv_s[sel_i] };

    // Hit overlay strips over trend canvas
    var hit_strip = kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).bottom(0.0).flex_row();
    for wi in 0..n_pts {
        let hit_id = kui_ui::eid_index(kui_ui::eid_child(base, "wpt"), wi);
        hit_strip = hit_strip.child(kui_ui::div(ui).id_u64(hit_id).flex_1().h_full().cursor_pointer());
    }

    let tip_box = kui_ui::div(ui)
        .px_pad(9.0).py_pad(6.0).rounded(9.0)
        .bg(if p.dark { kui_ui::rgb(0x252528) } else { p.card })
        .border_1().border_color(p.line_strong).shadow_sm()
        .flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, tip_lbl).text_size(11.5).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).h(1.0).w_full().bg(p.line))
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between().gap(10.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).child(kui_ui::div(ui).size(6.5).rounded(2.0).bg(rva_blue)).child(kui_ui::text_el(ui, kui::tr(ui, "This year", "今年")).text_size(11.0).text_color(p.text)))
                .child(kui_ui::text_el(ui, tip_cur).text_size(11.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between().gap(10.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).child(kui_ui::div(ui).w(7.0).h(2.0).rounded(1.0).bg(prev_stroke)).child(kui_ui::text_el(ui, kui::tr(ui, "Last year", "去年")).text_size(11.0).text_color(p.text)))
                .child(kui_ui::text_el(ui, tip_prv).text_size(11.0).font_medium().text_color(p.ink))
        );

    let trend_chart_card = kui_ui::div(ui)
        .w_full().px_pad(if narrow { 10.0 } else { 14.0 }).pt(12.0).pb(10.0)
        .rounded(14.0).bg(p.card).border_1().border_color(rva_edge).flex_col().gap(9.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, "Weekly revenue · Q3 2026 against Q3 2025 · back to school in W35").text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(rva_blue)).child(kui_ui::text_el(ui, kui::tr(ui, "This year", "今年")).whitespace_nowrap().text_size(11.5).text_color(p.muted)))
                        .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).child(kui_ui::div(ui).flex_row().gap(2.0).child(kui_ui::div(ui).w(4.0).h(2.0).bg(prev_stroke)).child(kui_ui::div(ui).w(4.0).h(2.0).bg(prev_stroke))).child(kui_ui::text_el(ui, kui::tr(ui, "Last year", "去年")).whitespace_nowrap().text_size(11.5).text_color(p.muted)))
                        .child(
                            kui_ui::div(ui).h(22.0).p(2.0).rounded_full().bg(p.chip).flex_row().items_center().gap(2.0)
                                .child(kui_ui::div(ui).id_u64(per_w_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(18.0).px_pad(7.0).rounded_full().bg(if !is_monthly { p.card } else { kgpui::transparent_black() }).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Weekly", "周")).whitespace_nowrap().text_size(10.5).font_medium().text_color(if !is_monthly { p.ink } else { p.muted })))
                                .child(kui_ui::div(ui).id_u64(per_m_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(18.0).px_pad(7.0).rounded_full().bg(if is_monthly { p.card } else { kgpui::transparent_black() }).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Monthly", "月")).whitespace_nowrap().text_size(10.5).font_medium().text_color(if is_monthly { p.ink } else { p.muted })))
                        )
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).h(144.0).flex_none().flex_col().justify_between().items_end()
                        .child(kui_ui::text_el(ui, if is_monthly { "$600K" } else { "$150K" }).text_size(10.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, if is_monthly { "$400K" } else { "$100K" }).text_size(10.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, if is_monthly { "$200K" } else { "$50K" }).text_size(10.5).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(7.0)
                        .child(
                            kui_ui::div(ui).relative().w_full().h(144.0)
                                .child(draw_trend_canvas(ui, is_monthly, sel_i, chart_w, 144.0, rva_blue, prev_stroke, grid_stroke, guide_stroke, p.card, p.dark))
                                .child(kui_ui::div(ui).absolute().top(2.0).right(10.0).child(tip_box))
                                .child(hit_strip)
                        )
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, if is_monthly { "Jul" } else { "W27" }).text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, if is_monthly { "Aug" } else { "W33" }).text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, if is_monthly { "Sep" } else { "W39" }).text_size(10.5).text_color(p.muted))
                        )
                )
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Drag across the chart to ask about those weeks", "在图表上横向拖动即可针对所选周提问")).text_size(11.5).text_color(p.faint));

    let sql_a1 = "SELECT date_trunc('week', paid_at) AS wk, SUM(net_cents) / 100000.0 AS rev_k\nFROM stripe.invoices WHERE status = 'paid' AND paid_at >= '2025-07-01'\nGROUP BY 1 ORDER BY 1;";

    // Initial Q3 Revenue Turn
    var turn1_out = kui_ui::div(ui).w_full().flex_col().gap(14.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(9.0)
                .child(render_kpi_card(ui, RevenueKpi { label: "Revenue", value: "$1.24M", change: "+18.2% vs. last year", good: true }, rva_edge, rva_good, rva_bad, p))
                .child(render_kpi_card(ui, RevenueKpi { label: "New MRR", value: "$86K", change: "+9.4% vs. last year", good: true }, rva_edge, rva_good, rva_bad, p))
                .child(render_kpi_card(ui, RevenueKpi { label: "Churn", value: "2.1%", change: "-0.6% vs. last year", good: true }, rva_edge, rva_good, rva_bad, p))
        )
        .child(trend_chart_card)
        .child(render_turn_footer(st, ui, base, 0, sql_a1, now_s, rva_blue, rva_edge, p))
        .child(
            kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0)
                .child(
                    kui_ui::div(ui).id_u64(next0_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(30.0).pl(11.0).pr(9.0).rounded(9.0).bg(p.card).border_1().border_color(rva_edge).hover_bg(p.hover)
                        .flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, "Split it by region").whitespace_nowrap().text_size(12.5).text_color(p.text))
                        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.faint))
                )
                .child(
                    kui_ui::div(ui).id_u64(next1_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(30.0).pl(11.0).pr(9.0).rounded(9.0).bg(p.card).border_1().border_color(rva_edge).hover_bg(p.hover)
                        .flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, "Forecast Q4").whitespace_nowrap().text_size(12.5).text_color(p.text))
                        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.faint))
                )
                .child(
                    kui_ui::div(ui).id_u64(next2_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(30.0).pl(11.0).pr(9.0).rounded(9.0).bg(p.card).border_1().border_color(rva_edge).hover_bg(p.hover)
                        .flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, "Why did week 35 jump?").whitespace_nowrap().text_size(12.5).text_color(p.text))
                        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.faint))
                )
        );

    var thread = kui_ui::div(ui)
        .w_full().max_w(740.0).pt(20.0).pb(20.0).flex_col().gap(22.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(
                    kui_ui::div(ui).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                        .child(kui_ui::text_el(ui, "How did revenue develop last quarter?").text_size(13.5).line_height(20.0).text_color(p.ink))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                .child(kui_ui::div(ui).mt(3.0).child(analyst_pixel_mark(ui, mark_color)))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                        .child(kui_ui::text_el(ui, "Q3 closed at $1.24M – 18% more than a year ago. Growth was steady through August and jumped in the back-to-school week, then settled about 12% higher than before.").text_size(13.5).line_height(21.0).text_color(p.ink))
                        .child(turn1_out)
                )
        );

    // Optional follow-up turn triggered by chips or composer
    if st.followup_kind > 0 {
        let user_q = ui.read_text_state(custom_q_id, "Split it by region");
        thread = thread.child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(kui_ui::div(ui).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip).child(kui_ui::text_el(ui, user_q).text_size(13.5).text_color(p.ink)))
        );

        if st.followup_kind == 1 {
            let sql_split = "SELECT region, plan_tier, SUM(net_amount_cents) / 100.0 AS rev_usd\nFROM stripe.settled_invoices JOIN hubspot.accounts USING (org_id)\nWHERE quarter = '2026-Q3' GROUP BY 1, 2 ORDER BY rev_usd DESC;";
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(analyst_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "North America brought in 55% of Q3 revenue ($682K), led by annual Enterprise seats. Europe grew fastest at +24% YoY after localized EUR billing launched.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, RevenueKpi { label: "North America", value: "$682K", change: "+16.4% vs. last year", good: true }, rva_edge, rva_good, rva_bad, p))
                                    .child(render_kpi_card(ui, RevenueKpi { label: "Europe", value: "$348K", change: "+24.1% vs. last year", good: true }, rva_edge, rva_good, rva_bad, p))
                                    .child(render_kpi_card(ui, RevenueKpi { label: "APAC & LATAM", value: "$210K", change: "+15.0% vs. last year", good: true }, rva_edge, rva_good, rva_bad, p))
                            )
                            .child(render_split_card(st, ui, base, false, rva_blue, rva_edge, p))
                            .child(render_turn_footer(st, ui, base, 1, sql_split, now_s, rva_blue, rva_edge, p))
                    )
            );
        } else if st.followup_kind == 2 {
            let violet_c = if p.dark { kui_ui::rgb(0xA78BFA) } else { kui_ui::rgb(0x7C3AED) };
            let target_c = if p.dark { p.amber.opacity(0.78) } else { kui_ui::rgb(0xD97706) };
            let sql_fc = "SELECT week_bucket, actual_mrr_k, p50_forecast_k, p80_band_k\nFROM finance.revenue_forecast_v4 WHERE horizon_quarter = '2026-Q4';";
            let fc_card = kui_ui::div(ui)
                .w_full().px_pad(14.0).pt(12.0).pb(10.0).rounded(14.0).bg(p.card).border_1().border_color(rva_edge).flex_col().gap(9.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, "Weekly Q4 projection ($K) · dashed target at $115K/wk").text_size(12.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(10.0)
                                .child(kui_ui::text_el(ui, "W48 · Forecast $134,000").text_size(11.5).font_medium().text_color(p.ink))
                                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(rva_blue)).child(kui_ui::text_el(ui, kui::tr(ui, "Actual", "实际")).text_size(11.0).text_color(p.muted)))
                                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(violet_c)).child(kui_ui::text_el(ui, kui::tr(ui, "Forecast", "预测")).text_size(11.0).text_color(p.muted)))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().gap(10.0)
                        .child(
                            kui_ui::div(ui).h(144.0).flex_none().flex_col().justify_between().items_end()
                                .child(kui_ui::text_el(ui, "$160K").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "$110K").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "$60K").text_size(10.5).text_color(p.muted))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(7.0)
                                .child(draw_forecast_canvas(ui, chart_w, 144.0, rva_blue, violet_c, target_c, grid_stroke, p.card, p.dark))
                                .child(
                                    kui_ui::div(ui).w_full().flex_row().justify_between()
                                        .child(kui_ui::text_el(ui, "W36").text_size(10.5).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, "W42").text_size(10.5).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, "W48").text_size(10.5).text_color(p.muted))
                                )
                        )
                )
                .child(
                    kui_ui::div(ui).pt(2.0).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Plan target pace", "目标达成进度")).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::div(ui).w(88.0).flex_none().child(kui::pro_spring_bar(ui, 0.94, violet_c, 4.0)))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "· Drag weeks to ask", "· 拖动周区间可追问")).text_size(11.5).text_color(p.faint))
                );
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(analyst_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "Carrying September's 12% baseline lift into Q4 puts revenue on pace for $1.48M ($1.41M – $1.55M likely range), clearing the $1.40M Q4 plan by week 50.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, RevenueKpi { label: "Q4 forecast", value: "$1.48M", change: "+19.4% vs. Q3", good: true }, rva_edge, rva_good, rva_bad, p))
                                    .child(render_kpi_card(ui, RevenueKpi { label: "Likely range", value: "$1.41M–$1.55M", change: "80% confidence", good: true }, rva_edge, rva_good, rva_bad, p))
                                    .child(render_kpi_card(ui, RevenueKpi { label: "Plan coverage", value: "105.7%", change: "+$80K above target", good: true }, rva_edge, rva_good, rva_bad, p))
                            )
                            .child(fc_card)
                            .child(render_turn_footer(st, ui, base, 1, sql_fc, now_s, rva_blue, rva_edge, p))
                    )
            );
        } else {
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(analyst_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "Week 35 jumped +38% ($134K vs. $97K in W34) when 14 annual education workspaces renewed together and the back-to-school Pro campaign converted 410 trial teams.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, RevenueKpi { label: "W35 total", value: "$134K", change: "+59.5% vs. W35 last year", good: true }, rva_edge, rva_good, rva_bad, p))
                                    .child(render_kpi_card(ui, RevenueKpi { label: "EDU renewals", value: "$52K", change: "14 annual contracts", good: true }, rva_edge, rva_good, rva_bad, p))
                                    .child(render_kpi_card(ui, RevenueKpi { label: "Trial conversions", value: "410", change: "+2.1x weekly average", good: true }, rva_edge, rva_good, rva_bad, p))
                            )
                            .child(render_split_card(st, ui, base, true, rva_blue, rva_edge, p))
                            .child(render_turn_footer(st, ui, base, 1, sql_a1, now_s, rva_blue, rva_edge, p))
                    )
            );
        }
    }

    // Composer with live editor, menus, attachments, and dictation
    let ph = kui::tr(ui, "Ask about revenue, customers or plans…", "询问营收、客户或订阅方案…");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    var submitted_now = false;
    if ev == kui::EditEvent.Changed {
        ui.write_text_state(draft_id, ed.text_value());
    } else if ev == kui::EditEvent.Submitted {
        submitted_now = true;
    }

    let send_btn_id = kui_ui::eid_child(base, "rva-send-btn");
    let appr_btn_id = kui_ui::eid_child(base, "rva-approval-btn");
    let mdl_btn_id = kui_ui::eid_child(base, "rva-model-btn");
    let rec_done_id = kui_ui::eid_child(base, "rva-rec-done");

    let plus_el, plus_clk = kui::pro_icon_btn(ui, str(st.id_str, ":rva-plus"), kui::ProIcon.Plus, kui::tr(ui, "Add", "添加"), 28.0, st.open_menu == 1);
    let mic_el, mic_clk = kui::pro_icon_btn(ui, str(st.id_str, ":rva-mic"), kui::ProIcon.Mic, kui::tr(ui, "Dictate", "语音输入"), 28.0, false);
    let rec_cancel_el, rec_cancel_clk = kui::pro_icon_btn(ui, str(st.id_str, ":rva-rec-x"), kui::ProIcon.Close, kui::tr(ui, "Cancel voice", "取消录音"), 28.0, false);

    if plus_clk { st.open_menu = if st.open_menu == 1 { 0 } else { 1 }; }
    if ui.was_clicked(appr_btn_id) { st.open_menu = if st.open_menu == 2 { 0 } else { 2 }; }
    if ui.was_clicked(mdl_btn_id) { st.open_menu = if st.open_menu == 3 { 0 } else { 3 }; }
    if mic_clk { st.recording = true; st.open_menu = 0; }
    if rec_cancel_clk { st.recording = false; }
    if ui.was_clicked(rec_done_id) {
        st.recording = false;
        let sample = "Split Q3 revenue by region";
        ui.write_text_state(draft_id, sample);
        ed.set_text(sample);
    }

    let add_apps: const u8[:][4] = ["Stripe", "HubSpot", "Google Drive", "Slack"];
    for ai in 0..4 {
        let oid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-add"), ai);
        if ui.was_clicked(oid) {
            st.attach_mask = st.attach_mask | ((1 as i64) << ai);
            st.open_menu = 0;
        }
        let rmid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-att-rm"), ai);
        if ui.was_clicked(rmid) {
            st.attach_mask = st.attach_mask & (~((1 as i64) << ai));
        }
    }
    for pi in 0..3 {
        let oid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-pol"), pi);
        if ui.was_clicked(oid) { st.approval_mode = approval_mode_from_i64(pi); st.open_menu = 0; }
    }
    for mi in 0..4 {
        let oid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-mdl"), mi);
        if ui.was_clicked(oid) { st.selected_model = mi; st.open_menu = 0; }
    }

    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0;
    if (submitted_now || ui.was_clicked(send_btn_id)) && can_send {
        ui.write_text_state(custom_q_id, cur_draft);
        if kui::contains_ci(cur_draft, "forecast") || kui::contains_ci(cur_draft, "q4") {
            st.followup_kind = 2;
        } else if kui::contains_ci(cur_draft, "region") || kui::contains_ci(cur_draft, "split") {
            st.followup_kind = 1;
        } else {
            st.followup_kind = 3;
        }
        ui.write_text_state(draft_id, "");
        st.attach_mask = 0;
        st.open_menu = 0;
        ed.set_text("");
    }

    var comp_wrap = kui_ui::div(ui).w_full().max_w(740.0).flex_col().gap(6.0);

    // Popover menu above composer
    if st.open_menu == 1 {
        var menu = kui_ui::div(ui).w(224.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.0).text_color(p.muted)));
        for ai in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-add"), ai);
            menu = menu.child(
                kui_ui::div(ui).id_u64(oid).role(kgpui::Role.MenuItem).tab_index(0).cursor_pointer()
                    .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().gap(8.0)
                    .child(kui::pro_app_tile(ui, add_apps[ai], 18.0))
                    .child(kui_ui::text_el(ui, add_apps[ai]).text_size(12.5).text_color(p.ink))
            );
        }
        comp_wrap = comp_wrap.child(kui_ui::div(ui).w_full().flex_row().justify_start().child(menu));
    } else if st.open_menu == 2 {
        var menu = kui_ui::div(ui).w(240.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).text_size(11.0).text_color(p.muted)));
        let cur_p = approval_mode_to_i64(st.approval_mode);
        for pi in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-pol"), pi);
            let sel = cur_p == pi;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.ListBoxOption).tab_index(0).cursor_pointer()
                .h(30.0).px_pad(8.0).rounded(7.0).bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, approval_label(ui, approval_mode_from_i64(pi))).text_size(12.5).text_color(if pi == 2 { p.red_ink } else { p.ink }));
            if sel { r = r.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
            menu = menu.child(r);
        }
        comp_wrap = comp_wrap.child(kui_ui::div(ui).w_full().flex_row().justify_start().child(menu));
    } else if st.open_menu == 3 {
        var menu = kui_ui::div(ui).w(208.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0);
        for mi in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-mdl"), mi);
            let sel = st.selected_model == mi;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.ListBoxOption).tab_index(0).cursor_pointer()
                .h(30.0).px_pad(8.0).rounded(7.0).bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, model_name(mi)).text_size(12.5).text_color(p.ink));
            if sel { r = r.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
            menu = menu.child(r);
        }
        comp_wrap = comp_wrap.child(kui_ui::div(ui).w_full().flex_row().justify_end().child(menu));
    }

    let pol_fg = if st.approval_mode == RevenueApprovalMode.FullAutonomy { p.red_ink } else { p.muted };
    var appr_btn = kui_ui::div(ui)
        .id_u64(appr_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .h(28.0).pl(8.0).pr(9.0).rounded(8.0).bg(if st.open_menu == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, pol_fg));
    if !narrow {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label(ui, st.approval_mode)).whitespace_nowrap().text_size(12.5).text_color(pol_fg));
    }

    var right_tools = kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none();
    if st.recording {
        var bars = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(2.5);
        for bi in 0..8 {
            let bh: f32 = if rm { 8.0 } else { 4.0 + 11.0 * abs(sin(now_s * 6.0 + bi * 0.65)) };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        right_tools = right_tools
            .child(bars)
            .child(kui_ui::text_el(ui, "0:03").text_size(11.5).font_mono().text_color(p.muted))
            .child(rec_cancel_el)
            .child(
                kui_ui::div(ui).id_u64(rec_done_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .size(28.0).rounded(8.0).bg(p.primary).flex_row().items_center().justify_center()
                    .child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 14.0, 24.0, p.on_primary))
            );
    } else {
        right_tools = right_tools
            .child(
                kui_ui::div(ui).id_u64(mdl_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .h(28.0).pl(8.0).pr(6.0).rounded(8.0).bg(if st.open_menu == 3 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, model_name(st.selected_model)).whitespace_nowrap().text_size(12.5).text_color(p.ink))
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted))
            )
            .child(mic_el)
            .child(
                kui_ui::div(ui).id_u64(send_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .size(28.0).rounded(8.0).bg(if can_send { p.primary } else { p.chip })
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint }))
            );
    }

    let focused = ui.is_focused(ed.id);
    let disp_txt = if cur_draft.len > 0 { cur_draft } else { ph };
    var ed_box = kui_ui::div(ui).id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ph).tab_index(0)
        .w_full().min_h(28.0).px_pad(4.0).cursor_text().flex_row().items_center()
        .child(kui_ui::text_el(ui, disp_txt).text_size(13.0).text_color(if cur_draft.len > 0 { p.ink } else { p.faint }));
    if focused { ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(p.primary)); }

    var comp_card = kui_ui::div(ui)
        .w_full().pt(12.0).px_pad(10.0).pb(9.0).rounded(16.0)
        .bg(if p.dark { kui_ui::rgb(0x1C1C1E) } else { p.card })
        .border_1().border_color(if focused { p.line_strong } else { p.line })
        .flex_col().gap(10.0);

    if st.attach_mask != 0 {
        var arow = kui_ui::div(ui).px_pad(4.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..4 {
            if (st.attach_mask & ((1 as i64) << ai)) == 0 { continue; }
            let rmid = kui_ui::eid_index(kui_ui::eid_child(base, "rva-att-rm"), ai);
            arow = arow.child(
                kui_ui::div(ui).h(22.0).px_pad(8.0).rounded(6.0).bg(p.chip).flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, add_apps[ai]).text_size(11.5).text_color(p.ink))
                    .child(kui_ui::div(ui).id_u64(rmid).role(kgpui::Role.Button).tab_index(0).cursor_pointer().child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted)))
            );
        }
        comp_card = comp_card.child(arow);
    }

    comp_card = comp_card
        .child(ed_box)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(plus_el).child(appr_btn))
                .child(right_tools)
        );

    comp_wrap = comp_wrap.child(comp_card);

    var center_col = kui_ui::div(ui)
        .flex_1().min_w_0().min_h_0().h_full().relative().bg(p.panel).flex_col().overflow_hidden()
        .child(
            kui_ui::div(ui).flex_1().min_h_0().w_full().overflow_y_scroll()
                .px_pad(if narrow { 12.0 } else { 22.0 }).flex_col().items_center()
                .child(thread)
        )
        .child(
            kui_ui::div(ui).w_full().flex_none().px_pad(if narrow { 12.0 } else { 22.0 }).pb(14.0).pt(4.0)
                .flex_col().items_center().child(comp_wrap)
        );

    if st.toast_kind > 0 && now_s < st.toast_until {
        let tmsg = match st.toast_kind {
            1 => kui::tr(ui, "Copied summary to clipboard", "已复制分析摘要"),
            2 => kui::tr(ui, "Opened Q3 weekly revenue sheet", "已打开 Q3 周度营收表"),
            3 => kui::tr(ui, "Copied SQL query", "已复制 SQL 查询"),
            _ => kui::tr(ui, "Copied CSV to clipboard", "已复制 CSV 到剪贴板"),
        };
        center_col = center_col.child(
            kui_ui::div(ui).absolute().top(12.0).right(16.0)
                .child(kui::pro_toast_banner(ui, tmsg, p.blue))
        );
    }

    var page = kui_ui::div(ui).size_full().min_h_0().overflow_hidden().flex_row().child(center_col);
    if st.panel_open {
        page = page.child(render_work_panel(st, ui, base, panel_w, now_s, p));
    }

    if st.standalone {
        return page;
    }

    let nav_items: kui::ShellNavItem[12] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3-launch-msg", label: "Q3 launch messaging", icon: kui::ProIcon.Pin, badge: "" },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "q3-revenue-review", label: "Q3 revenue review", icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "linen-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, badge: "1" },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "onboarding-draft", label: "Onboarding email draft", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "aug-calendar", label: "August content calendar", icon: kui::ProIcon.Thread, badge: "" },
    ];
    let shell_el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Acme",
        nav_items,
        st.active_nav,
        st.sidebar_open,
        page,
        true,
    );
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s1 = kui_ui::eid_hash("demo:ai-chat-revenue:s1");
    let s2 = kui_ui::eid_hash("demo:ai-chat-revenue:s2");
    var st = new("ai-chat-revenue");

    {
        let r1 .= ui.state_of(s1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.active_nav = v1 & 15;
            st.period = if ((v1 >> 4) & 1) == 1 { RevenueChartPeriod.Monthly } else { RevenueChartPeriod.Weekly };
            st.split_grouping = if ((v1 >> 5) & 1) == 1 { RevenueSplitGrouping.ByPlan } else { RevenueSplitGrouping.ByRegion };
            st.selected_week = (v1 >> 6) & 15;
            st.artifact_kind = artifact_from_i64((v1 >> 10) & 3);
            st.followup_kind = (v1 >> 12) & 7;
            st.approval_mode = approval_mode_from_i64((v1 >> 15) & 3);
            st.selected_model = (v1 >> 17) & 3;
            st.open_menu = (v1 >> 19) & 3;
            st.attach_mask = (v1 >> 21) & 15;
            st.sidebar_open = r1.bool_val;
            st.toast_until = r1.float_val;
            st.copied_until = r1.float_val2;
        }
    }
    {
        let r2 .= ui.state_of(s2);
        if r2.initialized {
            let v2 = r2.int_val;
            st.sql_mask = v2 & 3;
            st.liked_mask = (v2 >> 2) & 3;
            st.toast_kind = (v2 >> 4) & 7;
            st.copied_turn = (v2 >> 7) & 3;
            let pb = (v2 >> 9) & 7;
            st.picked_bar = if pb == 7 { -1 } else { pb };
            st.recording = ((v2 >> 12) & 1) == 1;
            st.panel_open = r2.bool_val;
        }
    }

    let out = render(st, ui);

    {
        let w1 .= ui.state_of(s1);
        w1.initialized = true;
        w1.int_val = (st.active_nav & 15)
            | ((if st.period == RevenueChartPeriod.Monthly { 1 } else { 0 }) << 4)
            | ((if st.split_grouping == RevenueSplitGrouping.ByPlan { 1 } else { 0 }) << 5)
            | ((st.selected_week & 15) << 6)
            | ((artifact_to_i64(st.artifact_kind) & 3) << 10)
            | ((st.followup_kind & 7) << 12)
            | ((approval_mode_to_i64(st.approval_mode) & 3) << 15)
            | ((st.selected_model & 3) << 17)
            | ((st.open_menu & 3) << 19)
            | ((st.attach_mask & 15) << 21);
        w1.bool_val = st.sidebar_open;
        w1.float_val = st.toast_until;
        w1.float_val2 = st.copied_until;
    }
    {
        let w2 .= ui.state_of(s2);
        w2.initialized = true;
        let pb = if st.picked_bar < 0 { 7 } else { st.picked_bar & 7 };
        w2.int_val = (st.sql_mask & 3)
            | ((st.liked_mask & 3) << 2)
            | ((st.toast_kind & 7) << 4)
            | ((st.copied_turn & 3) << 7)
            | (pb << 9)
            | ((if st.recording { 1 } else { 0 }) << 12);
        w2.bool_val = st.panel_open;
    }

    out
}
