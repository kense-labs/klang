// AiChatSpend — Conversational AI spend planner inside AppShell with provider/team
// stacked columns, interactive savings levers with live six-month forecast recalculation,
// weekly spend curve, SQL & methodology fold, composer, and usage/billing/rules ledger.
// Source-to-source pure-K port of KUI registry/src/components/ai_chat_spend.rs.

namespace kui_ai_chat_spend;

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

enum SpendApprovalMode {
    RequestApproval,
    AutoReads,
    FullAutonomy,
}

enum SpendArtifactKind {
    UsageApi,
    BillingInvoice,
    RoutingRules,
}

struct SpendKpi {
    label: const u8[:],
    value: const u8[:],
    change: const u8[:],
    good: bool,
}

struct State {
    id_str: const u8[:],
    standalone: bool = false,
    active_nav: i64 = 8,      // "AI spend in November"
    sidebar_open: bool = false,
    use_alt_split: bool = false, // false=Providers, true=Teams
    trend_recent_only: bool = false,
    picked_bar: i64 = -1,
    panel_open: bool = false,
    artifact_kind: SpendArtifactKind = SpendArtifactKind.UsageApi,
    sql_mask: i64 = 0,
    liked_mask: i64 = 0,
    followup_kind: i64 = 0,   // 0=none, 1=save plan, 2=trend, 3=teams, 4=rules staged
    lever_sonnet_pct: i64 = 50, // 0..=80 step 5
    lever_cache_pct: i64 = 60,  // 0..=90 step 5
    lever_batch_on: bool = true,
    approval_mode: SpendApprovalMode = SpendApprovalMode.RequestApproval,
    selected_model: i64 = 0,
    open_menu: i64 = 0,
    attach_mask: i64 = 0,
    recording: bool = false,
    toast_kind: i64 = 0,      // 1=copied summary, 2=opened ledger, 3=copied sql, 4=copied ledger csv, 5=staged 3 rules
    toast_until: f32 = 0.0,
    copied_turn: i64 = 0,
    copied_until: f32 = 0.0,
}

fn new(id: const u8[:] = "ai-chat-spend") -> State {
    State {
        id_str: id,
        standalone: false,
        active_nav: 8,
        sidebar_open: false,
        use_alt_split: false,
        trend_recent_only: false,
        picked_bar: -1,
        panel_open: false,
        artifact_kind: SpendArtifactKind.UsageApi,
        sql_mask: 0,
        liked_mask: 0,
        followup_kind: 0,
        lever_sonnet_pct: 50,
        lever_cache_pct: 60,
        lever_batch_on: true,
        approval_mode: SpendApprovalMode.RequestApproval,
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

fn approval_to_i64(m: SpendApprovalMode) -> i64 {
    match m { RequestApproval => 0, AutoReads => 1, FullAutonomy => 2 }
}

fn approval_from_i64(v: i64) -> SpendApprovalMode {
    match v { 1 => SpendApprovalMode.AutoReads, 2 => SpendApprovalMode.FullAutonomy, _ => SpendApprovalMode.RequestApproval }
}

fn approval_label(ui: kui_ui::Ui&, m: SpendApprovalMode) -> const u8[:] {
    match m {
        RequestApproval => kui::tr(ui, "Request approval", "需审批"),
        AutoReads => kui::tr(ui, "Auto-approve reads", "只读自动批准"),
        FullAutonomy => kui::tr(ui, "Full autonomy", "全自动执行"),
    }
}

fn artifact_to_i64(k: SpendArtifactKind) -> i64 {
    match k { UsageApi => 0, BillingInvoice => 1, RoutingRules => 2 }
}

fn artifact_from_i64(v: i64) -> SpendArtifactKind {
    match v { 1 => SpendArtifactKind.BillingInvoice, 2 => SpendArtifactKind.RoutingRules, _ => SpendArtifactKind.UsageApi }
}

fn model_name(idx: i64) -> const u8[:] {
    match idx {
        1 => "Claude Sonnet 4.6",
        2 => "Claude Opus 4.7",
        3 => "GPT-5",
        _ => "Auto",
    }
}

fn coral_c(dark: bool) -> kgpui::Hsla {
    if dark { kui_ui::rgb(0xE07D5B) } else { kui_ui::rgb(0xD97757) }
}

fn teal_c(dark: bool) -> kgpui::Hsla {
    if dark { kui_ui::rgb(0x25BFA9) } else { kui_ui::rgb(0x13B3A0) }
}

fn blue_c(dark: bool) -> kgpui::Hsla {
    if dark { kui_ui::rgb(0x1E96FF) } else { kui_ui::rgb(0x0190FE) }
}

fn planner_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("SpendPlanner");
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

fn render_kpi_card(ui: kui_ui::Ui&, kpi: SpendKpi, edge: kgpui::Hsla, good_c: kgpui::Hsla, bad_c: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1().min_w_0().px_pad(13.0).py_pad(11.0).rounded(12.0).bg(p.card).border_1().border_color(edge)
        .flex_col().gap(2.0)
        .child(kui_ui::text_el(ui, kpi.label).truncate().text_size(11.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, kpi.value).truncate().text_size(19.0).line_height(25.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, kpi.change).truncate().text_size(11.5).text_color(if kpi.good { good_c } else { bad_c }))
}

fn render_action_svg_btn(ui: kui_ui::Ui&, eid: u64, svg_markup: const u8[:], active: bool, p: kui::ProPalette) -> kui_ui::El {
    let fg = if active { p.blue } else { p.muted };
    let bg = if active { p.accent_soft } else { kgpui::transparent_black() };
    kui_ui::div(ui)
        .id_u64(eid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .size(28.0).rounded(7.0).bg(bg).hover_bg(p.hover)
        .flex_row().items_center().justify_center()
        .child(kui_ui::svg_el(ui, svg_markup, 14.0, 24.0, fg))
}

fn draw_spend_trend_canvas(
    ui: kui_ui::Ui&,
    recent_only: bool,
    w_px: f32,
    h_px: f32,
    spc_blue: kgpui::Hsla,
    prev_stroke: kgpui::Hsla,
    grid_stroke: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let bw = max(24.0, w_px);
    let bh = max(24.0, h_px);
    let min_v: f32 = 4.0;
    let span: f32 = 12.0; // 4..16

    for gi in 0..3 {
        let gy = (gi / 2.0) * bh;
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(bw, gy));
        pb.stroke_into(dl, 1.0, grid_stroke, false);
    }

    let cur: f32[8] = [9.4, 9.8, 10.2, 10.9, 11.4, 12.2, 13.6, 12.8];
    let prv: f32[8] = [8.1, 8.4, 8.6, 8.9, 9.2, 9.6, 10.1, 9.9];
    let off: i64 = if recent_only { 4 } else { 0 };
    let n: i64 = 8 - off;
    let denom: f32 = n - 1;

    // Dashed October series
    for i in 0..(n - 1) {
        let x0 = (i / denom) * bw;
        let y0 = (1.0 - kui_ui::clamp01((prv[off + i] - min_v) / span)) * bh;
        let x1 = ((i + 1) / denom) * bw;
        let y1 = (1.0 - kui_ui::clamp01((prv[off + i + 1] - min_v) / span)) * bh;
        for ds in 0..4 {
            let t0: f32 = ds * 0.25;
            let t1: f32 = t0 + 0.14;
            pb.reset();
            pb.move_to(kui_ui::point(x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0));
            pb.line_to(kui_ui::point(x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1));
            pb.stroke_into(dl, 1.3, prev_stroke, false);
        }
    }

    // Area fill under November series
    pb.reset();
    pb.move_to(kui_ui::point(0.0, bh));
    pb.line_to(kui_ui::point(0.0, (1.0 - kui_ui::clamp01((cur[off] - min_v) / span)) * bh));
    for i in 1..n {
        let x = (i / denom) * bw;
        let y = (1.0 - kui_ui::clamp01((cur[off + i] - min_v) / span)) * bh;
        pb.line_to(kui_ui::point(x, y));
    }
    pb.line_to(kui_ui::point(bw, bh));
    pb.close();
    pb.fill_into(dl, spc_blue.opacity(if dark { 0.15 } else { 0.10 }));

    // Solid November curve
    pb.reset();
    for i in 0..n {
        let x = (i / denom) * bw;
        let y = (1.0 - kui_ui::clamp01((cur[off + i] - min_v) / span)) * bh;
        if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
    }
    pb.stroke_into(dl, 1.85, spc_blue, true);

    // Peak W46 ringed dot (index 6 - off)
    let mi = 6 - off;
    let mx = (mi / denom) * bw;
    let my = (1.0 - kui_ui::clamp01((cur[6] - min_v) / span)) * bh;
    pb.reset(); pb.add_circle(mx, my, 5.5, 16); pb.fill_into(dl, card_bg);
    pb.reset(); pb.add_circle(mx, my, 3.8, 16); pb.fill_into(dl, spc_blue);

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn draw_plan_forecast_canvas(
    ui: kui_ui::Ui&,
    save_ratio: f32,
    w_px: f32,
    h_px: f32,
    spc_blue: kgpui::Hsla,
    base_stroke: kgpui::Hsla,
    grid_stroke: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    dark: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let bw = max(24.0, w_px);
    let bh = max(24.0, h_px);
    let min_v: f32 = 20.0;
    let span: f32 = 60.0; // 20..80

    for gi in 0..3 {
        let gy = (gi / 2.0) * bh;
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(bw, gy));
        pb.stroke_into(dl, 1.0, grid_stroke, false);
    }

    // 48.2 * 1.08^m for m = 0..5
    let base_k: f32[6] = [48.2, 52.056, 56.22, 60.718, 65.575, 70.821];
    let sr = kui_ui::clamp01(save_ratio);

    // Dashed baseline trajectory
    for i in 0..5 {
        let x0 = (i / 5.0) * bw;
        let y0 = (1.0 - kui_ui::clamp01((base_k[i] - min_v) / span)) * bh;
        let x1 = ((i + 1) / 5.0) * bw;
        let y1 = (1.0 - kui_ui::clamp01((base_k[i + 1] - min_v) / span)) * bh;
        for ds in 0..4 {
            let t0: f32 = ds * 0.25;
            let t1: f32 = t0 + 0.14;
            pb.reset();
            pb.move_to(kui_ui::point(x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0));
            pb.line_to(kui_ui::point(x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1));
            pb.stroke_into(dl, 1.3, base_stroke, false);
        }
    }

    // Area under planned spend trajectory
    pb.reset();
    pb.move_to(kui_ui::point(0.0, bh));
    pb.line_to(kui_ui::point(0.0, (1.0 - kui_ui::clamp01((base_k[0] - min_v) / span)) * bh));
    for i in 1..6 {
        let pv = base_k[i] * (1.0 - sr);
        let x = (i / 5.0) * bw;
        let y = (1.0 - kui_ui::clamp01((pv - min_v) / span)) * bh;
        pb.line_to(kui_ui::point(x, y));
    }
    pb.line_to(kui_ui::point(bw, bh));
    pb.close();
    pb.fill_into(dl, spc_blue.opacity(if dark { 0.16 } else { 0.11 }));

    // Solid planned spend curve
    pb.reset();
    for i in 0..6 {
        let pv = if i == 0 { base_k[0] } else { base_k[i] * (1.0 - sr) };
        let x = (i / 5.0) * bw;
        let y = (1.0 - kui_ui::clamp01((pv - min_v) / span)) * bh;
        if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
    }
    pb.stroke_into(dl, 1.9, spc_blue, true);

    let last_v = base_k[5] * (1.0 - sr);
    let ly = (1.0 - kui_ui::clamp01((last_v - min_v) / span)) * bh;
    pb.reset(); pb.add_circle(bw - 2.0, ly, 5.5, 16); pb.fill_into(dl, card_bg);
    pb.reset(); pb.add_circle(bw - 2.0, ly, 3.8, 16); pb.fill_into(dl, spc_blue);

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn render_turn_footer(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    turn_idx: i64,
    sql_snippet: const u8[:],
    now_s: f32,
    spc_blue: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bit = (1 as i64) << turn_idx;
    let sql_open = (st.sql_mask & bit) != 0;
    let liked = (st.liked_mask & bit) != 0;
    let is_copied = st.copied_turn == (turn_idx + 1) && now_s < st.copied_until;

    let src0_id = kui_ui::eid_index(kui_ui::eid_child(base, "sp-src0"), turn_idx);
    let src1_id = kui_ui::eid_index(kui_ui::eid_child(base, "sp-src1"), turn_idx);
    let sql_id = kui_ui::eid_index(kui_ui::eid_child(base, "sp-sql"), turn_idx);
    let cp_id = kui_ui::eid_index(kui_ui::eid_child(base, "sp-copy"), turn_idx);
    let dl_id = kui_ui::eid_index(kui_ui::eid_child(base, "sp-dl"), turn_idx);
    let lk_id = kui_ui::eid_index(kui_ui::eid_child(base, "sp-like"), turn_idx);

    if ui.was_clicked(src0_id) { st.artifact_kind = SpendArtifactKind.UsageApi; st.panel_open = true; }
    if ui.was_clicked(src1_id) { st.artifact_kind = SpendArtifactKind.BillingInvoice; st.panel_open = true; }
    if ui.was_clicked(sql_id) { st.sql_mask = st.sql_mask ^ bit; }
    if ui.was_clicked(cp_id) {
        st.copied_turn = turn_idx + 1;
        st.copied_until = now_s + 1.8;
        st.toast_kind = 1;
        st.toast_until = now_s + 2.4;
    }
    if ui.was_clicked(dl_id) {
        st.artifact_kind = SpendArtifactKind.UsageApi;
        st.panel_open = true;
        st.toast_kind = 2;
        st.toast_until = now_s + 2.4;
    }
    if ui.was_clicked(lk_id) { st.liked_mask = st.liked_mask ^ bit; }

    let regen_el, regen_clk = kui::pro_icon_btn(ui, str(st.id_str, ":sp-regen:", turn_idx), kui::ProIcon.Refresh, kui::tr(ui, "Regenerate", "重新生成"), 28.0, false);
    if regen_clk { st.toast_kind = 1; st.toast_until = now_s + 1.5; }

    let row = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "From", "数据来自")).text_size(11.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui).id_u64(src0_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Usage API").whitespace_nowrap().text_size(11.5).text_color(p.text))
                )
                .child(
                    kui_ui::div(ui).id_u64(src1_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Billing").whitespace_nowrap().text_size(11.5).text_color(p.text))
                )
                .child(
                    kui_ui::div(ui).id_u64(sql_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                        .h(20.0).px_pad(7.0).rounded(6.0).bg(if sql_open { p.accent_soft } else { p.chip }).hover_bg(p.chip_hover)
                        .flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "SQL & methodology", "查询与口径")).whitespace_nowrap().text_size(11.0).text_color(if sql_open { spc_blue } else { p.muted }))
                        .child(kui::pro_icon(ui, if sql_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, if sql_open { spc_blue } else { p.muted }))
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
        let cp_sql_el, cp_sql_clk = kui::pro_btn_icon(ui, str(st.id_str, ":sp-cpsql:", turn_idx), kui::ProIcon.Copy, kui::tr(ui, "Copy SQL", "复制 SQL"), kui::ProBtnStyle.Secondary, 26.0);
        if cp_sql_clk { st.toast_kind = 3; st.toast_until = now_s + 2.4; }
        wrap = wrap.child(
            kui_ui::div(ui).w_full().p(11.0).rounded(11.0).bg(p.subtle).border_1().border_color(spc_edge).flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Usage telemetry query · billed input/cache/output rates", "监控用量查询 · 按输入/缓存/输出实际单价折算")).text_size(11.5).font_medium().text_color(p.muted))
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
    force_teams: bool,
    spc_blue: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let tab_p_id = kui_ui::eid_child(base, if force_teams { "spt-t0" } else { "spp-t0" });
    let tab_t_id = kui_ui::eid_child(base, if force_teams { "spt-t1" } else { "spp-t1" });
    if !force_teams {
        if ui.was_clicked(tab_p_id) { st.use_alt_split = false; st.picked_bar = -1; }
        if ui.was_clicked(tab_t_id) { st.use_alt_split = true; st.picked_bar = -1; }
    } else {
        if ui.was_clicked(tab_p_id) { st.use_alt_split = true; st.picked_bar = -1; }
        if ui.was_clicked(tab_t_id) { st.use_alt_split = false; st.picked_bar = -1; }
    }

    let show_teams = if force_teams { !st.use_alt_split } else { st.use_alt_split };
    let title = if force_teams { "November by team" } else { "November" };
    let coral = coral_c(p.dark);
    let teal = teal_c(p.dark);
    let bcol = blue_c(p.dark);

    let hdr = kui_ui::div(ui)
        .w_full().mb(18.0).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, title).text_size(12.5).text_color(p.text))
                .child(kui_ui::text_el(ui, "$48,200").text_size(12.5).font_medium().text_color(p.strong))
                .child(kui::pro_badge(ui, "+22% since October", kui::ProTone.Green, false))
        )
        .child(
            kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0)
                .child(
                    kui_ui::div(ui).id_u64(tab_p_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                        .h(22.0).px_pad(9.0).rounded(6.0).bg(if !show_teams { p.card } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Providers").whitespace_nowrap().text_size(11.5).font_medium().text_color(if !show_teams { p.strong } else { p.text }))
                )
                .child(
                    kui_ui::div(ui).id_u64(tab_t_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                        .h(22.0).px_pad(9.0).rounded(6.0).bg(if show_teams { p.card } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Teams").whitespace_nowrap().text_size(11.5).font_medium().text_color(if show_teams { p.strong } else { p.text }))
                )
        );

    var bars_row = kui_ui::div(ui).w_full().h(176.0).border_t_1().border_b_1().border_color(p.line_soft).px_pad(8.0).flex_row().items_end().gap(12.0);
    var labels_row = kui_ui::div(ui).w_full().mt(8.0).px_pad(8.0).flex_row().gap(12.0);
    var share_row = kui_ui::div(ui).w_full().mt(12.0).pt(10.0).border_t_1().border_color(p.line).flex_row().flex_wrap().gap(10.0);

    if !show_teams {
        let p_names: const u8[:][3] = ["Anthropic", "OpenAI", "Google"];
        let p_tops: const u8[:][3] = ["$37k", "$7k", "$3.9k"];
        let p_pcts: const u8[:][3] = ["77%", "15%", "8%"];
        let p_ratios: f32[3] = [0.77, 0.15, 0.08];
        let p_hs: f32[3] = [154.0, 32.0, 20.0];
        let p_cols: kgpui::Hsla[3] = [coral, teal, bcol];

        for gi in 0..3 {
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "pbar-p"), gi);
            if ui.was_clicked(bid) { st.picked_bar = if st.picked_bar == gi { -1 } else { gi }; }
            let picked = st.picked_bar == gi;
            let c = p_cols[gi];
            var stack = kui_ui::div(ui).w(56.0).h(p_hs[gi]).rounded(5.0).overflow_hidden().flex_col().gap(2.0);
            if gi == 0 {
                stack = stack
                    .child(kui_ui::div(ui).w_full().h(10.0).bg(c.opacity(0.30)))
                    .child(kui_ui::div(ui).w_full().h(36.0).bg(c.opacity(0.54)))
                    .child(kui_ui::div(ui).w_full().flex_1().bg(c));
            } else {
                stack = stack
                    .child(kui_ui::div(ui).w_full().h(max(4.0, p_hs[gi] * 0.28)).bg(c.opacity(0.54)))
                    .child(kui_ui::div(ui).w_full().flex_1().bg(c));
            }
            var col = kui_ui::div(ui).id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_1().h_full().rounded(8.0).flex_col().items_center().justify_end().gap(5.0)
                .child(kui_ui::text_el(ui, p_tops[gi]).text_size(11.5).text_color(if picked { p.strong } else { p.muted }))
                .child(stack);
            if picked { col = col.border_1().border_color(spc_blue); }
            bars_row = bars_row.child(col);

            let logo = match gi {
                0 => kui::brand_mark_el(ui, kui::BrandMark.Claude, 13.0, p.ink),
                1 => kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.0, p.ink),
                _ => kui::brand_mark_el(ui, kui::BrandMark.Gemini, 13.0, p.blue),
            };
            labels_row = labels_row.child(
                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().justify_center().gap(5.0)
                    .child(logo)
                    .child(kui_ui::text_el(ui, p_names[gi]).truncate().text_size(11.5).font_medium().text_color(if picked { p.strong } else { p.text }))
            );

            share_row = share_row.child(
                kui_ui::div(ui).min_w(130.0).flex_1().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(c).flex_none())
                    .child(kui_ui::text_el(ui, p_names[gi]).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.text))
                    .child(kui_ui::div(ui).w(44.0).flex_none().child(kui::pro_spring_bar(ui, p_ratios[gi], c, 4.0)))
                    .child(kui_ui::text_el(ui, p_pcts[gi]).w(28.0).text_size(11.5).font_medium().text_color(p.ink))
            );
        }
    } else {
        let t_names: const u8[:][4] = ["Platform", "Product", "Growth", "Support"];
        let t_tops: const u8[:][4] = ["$19k", "$15k", "$8.6k", "$5.4k"];
        let t_pcts: const u8[:][4] = ["40%", "31%", "18%", "11%"];
        let t_ratios: f32[4] = [0.40, 0.31, 0.18, 0.11];
        let t_hs: f32[4] = [148.0, 114.0, 68.0, 44.0];
        let t_cols: kgpui::Hsla[4] = [coral, p.purple, teal, bcol];

        for gi in 0..4 {
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "pbar-t"), gi);
            if ui.was_clicked(bid) { st.picked_bar = if st.picked_bar == gi { -1 } else { gi }; }
            let picked = st.picked_bar == gi;
            let c = t_cols[gi];
            var col = kui_ui::div(ui).id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_1().h_full().rounded(8.0).flex_col().items_center().justify_end().gap(5.0)
                .child(kui_ui::text_el(ui, t_tops[gi]).text_size(11.5).text_color(if picked { p.strong } else { p.muted }))
                .child(
                    kui_ui::div(ui).w(44.0).h(t_hs[gi]).rounded(5.0).overflow_hidden().flex_col().gap(2.0)
                        .child(kui_ui::div(ui).w_full().h(max(4.0, t_hs[gi] * 0.18)).bg(c.opacity(0.32)))
                        .child(kui_ui::div(ui).w_full().h(max(5.0, t_hs[gi] * 0.28)).bg(c.opacity(0.56)))
                        .child(kui_ui::div(ui).w_full().flex_1().bg(c))
                );
            if picked { col = col.border_1().border_color(spc_blue); }
            bars_row = bars_row.child(col);
            labels_row = labels_row.child(kui_ui::text_el(ui, t_names[gi]).flex_1().min_w_0().truncate().text_center().text_size(11.5).text_color(if picked { p.strong } else { p.text }));
            share_row = share_row.child(
                kui_ui::div(ui).min_w(120.0).flex_1().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(c).flex_none())
                    .child(kui_ui::text_el(ui, t_names[gi]).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.text))
                    .child(kui_ui::div(ui).w(40.0).flex_none().child(kui::pro_spring_bar(ui, t_ratios[gi], c, 4.0)))
                    .child(kui_ui::text_el(ui, t_pcts[gi]).w(28.0).text_size(11.5).font_medium().text_color(p.ink))
            );
        }
    }

    var body = kui_ui::div(ui)
        .w_full().px_pad(16.0).pt(14.0).pb(12.0).rounded(14.0).bg(p.card).border_1().border_color(spc_edge).flex_col()
        .child(hdr);

    // Selected bar breakdown banner when clicked
    if st.picked_bar >= 0 && !show_teams && st.picked_bar < 3 {
        let b_txt = match st.picked_bar {
            0 => "Anthropic ($37,300) · Claude Opus 5.5 $26.4K · Sonnet 5.5 $8.8K · Haiku 5.5 $2.1K",
            1 => "OpenAI ($7,000) · GPT-6 $5.1K · GPT-6 mini $1.9K",
            _ => "Google ($3,900) · Gemini 3 Pro $2.7K · Gemini 3 Flash $1.2K",
        };
        body = body.child(
            kui_ui::div(ui).w_full().mb(10.0).px_pad(10.0).py_pad(6.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, b_txt).text_size(11.5).text_color(p.ink))
        );
    }

    body = body
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).h(176.0).w(34.0).flex_none().flex_col().justify_between().items_end()
                        .child(kui_ui::text_el(ui, if show_teams { "$20k" } else { "$40k" }).text_size(10.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, if show_teams { "$10k" } else { "$20k" }).text_size(10.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "$0").text_size(10.5).text_color(p.muted))
                )
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(bars_row).child(labels_row))
        )
        .child(share_row);

    kui_ui::div(ui).w_full().flex_col().gap(7.0)
        .child(body)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Click a bar to ask about it", "点击任一柱条即可追问")).pl(2.0).text_size(11.5).text_color(p.faint))
}

fn render_plan_card(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    chart_w: f32,
    now_s: f32,
    spc_blue: kgpui::Hsla,
    spc_good: kgpui::Hsla,
    spc_edge: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let s_dec_id = kui_ui::eid_child(base, "lv-s-dec");
    let s_inc_id = kui_ui::eid_child(base, "lv-s-inc");
    let c_dec_id = kui_ui::eid_child(base, "lv-c-dec");
    let c_inc_id = kui_ui::eid_child(base, "lv-c-inc");
    let apply_id = kui_ui::eid_child(base, "apply-plan-btn");

    if ui.was_clicked(s_dec_id) && st.lever_sonnet_pct >= 5 { st.lever_sonnet_pct -= 5; }
    if ui.was_clicked(s_inc_id) && st.lever_sonnet_pct <= 75 { st.lever_sonnet_pct += 5; }
    if ui.was_clicked(c_dec_id) && st.lever_cache_pct >= 5 { st.lever_cache_pct -= 5; }
    if ui.was_clicked(c_inc_id) && st.lever_cache_pct <= 85 { st.lever_cache_pct += 5; }

    let sw_el, _ = kui::pro_switch(ui, str(st.id_str, ":lv-batch-sw"), st.lever_batch_on, "");

    let save_sonnet = 26400.0 * (st.lever_sonnet_pct / 100.0) * 0.62;
    let save_cache = 18200.0 * (st.lever_cache_pct / 100.0) * 0.45;
    let save_batch: f32 = if st.lever_batch_on { 3200.0 } else { 0.0 };
    let monthly_save = save_sonnet + save_cache + save_batch;
    let save_ratio = min(0.85, monthly_save / 48200.0);
    // 5 future months sum of 48.2*(1.08 + 1.08^2 + 1.08^3 + 1.08^4 + 1.08^5) = 305.39K
    let six_mo_save_k = (305.39 * save_ratio) as i64;
    let mo_tenths = ((monthly_save / 100.0) + 0.5) as i64;
    let s_tenths = ((save_sonnet / 100.0) + 0.5) as i64;
    let c_tenths = ((save_cache / 100.0) + 0.5) as i64;

    if ui.was_clicked(apply_id) {
        st.artifact_kind = SpendArtifactKind.RoutingRules;
        st.panel_open = true;
        st.followup_kind = 4;
        st.toast_kind = 5;
        st.toast_until = now_s + 2.5;
    }

    let base_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.34) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.28) };
    let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    let levers_card = kui_ui::div(ui)
        .w_full().px_pad(14.0).py_pad(4.0).rounded(14.0).bg(p.card).border_1().border_color(spc_edge).flex_col()
        // Lever 1: Sonnet routing
        .child(
            kui_ui::div(ui).w_full().py_pad(12.0).flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_start().justify_between().gap(10.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, "Route routine steps to Sonnet 5.5").text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "Classification, file lookups and short summaries currently on Opus 5.5").text_size(12.0).text_color(p.muted))
                        )
                        .child(kui_ui::text_el(ui, str("-$", s_tenths / 10, ".", s_tenths % 10, "K/mo")).flex_none().text_size(12.5).font_medium().text_color(if st.lever_sonnet_pct > 0 { spc_good } else { p.faint }))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).id_u64(s_dec_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().size(22.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Minus, 11.0, p.ink)))
                        .child(kui_ui::div(ui).flex_1().child(kui::pro_spring_bar(ui, st.lever_sonnet_pct / 80.0, spc_blue, 5.0)))
                        .child(kui_ui::div(ui).id_u64(s_inc_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().size(22.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Plus, 11.0, p.ink)))
                        .child(kui_ui::text_el(ui, str(st.lever_sonnet_pct, "%")).w(32.0).text_size(12.0).font_medium().text_color(p.text))
                )
        )
        // Lever 2: Prompt cache
        .child(
            kui_ui::div(ui).w_full().py_pad(12.0).border_t_1().border_color(spc_edge).flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_start().justify_between().gap(10.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, "Cache repeated system & repo prompts").text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "Long agent runs resend ~42K context tokens on every tool step").text_size(12.0).text_color(p.muted))
                        )
                        .child(kui_ui::text_el(ui, str("-$", c_tenths / 10, ".", c_tenths % 10, "K/mo")).flex_none().text_size(12.5).font_medium().text_color(if st.lever_cache_pct > 0 { spc_good } else { p.faint }))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).id_u64(c_dec_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().size(22.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Minus, 11.0, p.ink)))
                        .child(kui_ui::div(ui).flex_1().child(kui::pro_spring_bar(ui, st.lever_cache_pct / 90.0, spc_blue, 5.0)))
                        .child(kui_ui::div(ui).id_u64(c_inc_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().size(22.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Plus, 11.0, p.ink)))
                        .child(kui_ui::text_el(ui, str(st.lever_cache_pct, "%")).w(32.0).text_size(12.0).font_medium().text_color(p.text))
                )
        )
        // Lever 3: Batch overnight evals switch
        .child(
            kui_ui::div(ui).w_full().py_pad(12.0).border_t_1().border_color(spc_edge).flex_row().items_center().justify_between().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, "Batch overnight evaluations & digests").text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "50% off batch pricing for scheduled non-interactive runs").text_size(12.0).text_color(p.muted))
                )
                .child(kui_ui::text_el(ui, if st.lever_batch_on { "-$3.2K/mo" } else { "$0/mo" }).flex_none().text_size(12.5).font_medium().text_color(if st.lever_batch_on { spc_good } else { p.faint }))
                .child(sw_el)
        );

    let forecast_card = kui_ui::div(ui)
        .w_full().px_pad(14.0).pt(12.0).pb(10.0).rounded(14.0).bg(p.card).border_1().border_color(spc_edge).flex_col().gap(9.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Six-month spend forecast", "未来六个月成本预测")).text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(spc_blue)).child(kui_ui::text_el(ui, kui::tr(ui, "With plan", "应用方案后")).text_size(11.5).text_color(p.muted)))
                        .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(kui_ui::div(ui).w(10.0).h(2.5).rounded(1.0).bg(base_stroke)).child(kui_ui::text_el(ui, kui::tr(ui, "Current trajectory", "原增长趋势")).text_size(11.5).text_color(p.muted)))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(10.0)
                .child(
                    kui_ui::div(ui).h(128.0).flex_none().flex_col().justify_between().items_end()
                        .child(kui_ui::text_el(ui, "$80K").text_size(10.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "$50K").text_size(10.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "$20K").text_size(10.5).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(7.0)
                        .child(draw_plan_forecast_canvas(ui, save_ratio, chart_w, 128.0, spc_blue, base_stroke, grid_stroke, p.card, p.dark))
                        .child(
                            kui_ui::div(ui).w_full().flex_row().justify_between()
                                .child(kui_ui::text_el(ui, "Nov").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "Dec").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "Jan").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "Feb").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "Mar").text_size(10.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "Apr").text_size(10.5).text_color(p.muted))
                        )
                )
        );

    let summary_bar = kui_ui::div(ui)
        .w_full().px_pad(2.0).flex_row().flex_wrap().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Saves", "预计节省")).text_size(12.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, str("$", mo_tenths / 10, ".", mo_tenths % 10, "K/mo")).text_size(12.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, str("· $", six_mo_save_k, "K over 6 months")).text_size(12.5).text_color(p.muted))
                .child(kui_ui::div(ui).w(64.0).flex_none().child(kui::pro_spring_bar(ui, min(1.0, monthly_save / 24100.0), spc_good, 4.5)))
        )
        .child(
            kui_ui::div(ui).id_u64(apply_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .h(30.0).px_pad(13.0).rounded(9.0).bg(p.primary).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Turn into rules", "生成路由规则")).whitespace_nowrap().text_size(12.5).font_medium().text_color(p.on_primary))
        );

    kui_ui::div(ui).w_full().flex_col().gap(11.0).child(levers_card).child(forecast_card).child(summary_bar)
}

fn render_work_panel(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32, now_s: f32, p: kui::ProPalette) -> kui_ui::El {
    let close_el, close_clk = kui::pro_icon_btn(ui, str(st.id_str, ":sp-art-close"), kui::ProIcon.Close, kui::tr(ui, "Close ledger", "关闭账本"), 24.0, false);
    if close_clk { st.panel_open = false; }

    let t0_id = kui_ui::eid_child(base, "sp-at0");
    let t1_id = kui_ui::eid_child(base, "sp-at1");
    let t2_id = kui_ui::eid_child(base, "sp-at2");
    if ui.was_clicked(t0_id) { st.artifact_kind = SpendArtifactKind.UsageApi; }
    if ui.was_clicked(t1_id) { st.artifact_kind = SpendArtifactKind.BillingInvoice; }
    if ui.was_clicked(t2_id) { st.artifact_kind = SpendArtifactKind.RoutingRules; }

    let cp_el, cp_clk = kui::pro_btn_icon(ui, str(st.id_str, ":sp-art-cp"), kui::ProIcon.Copy, kui::tr(ui, "Copy", "复制"), kui::ProBtnStyle.Secondary, 26.0);
    if cp_clk { st.toast_kind = 4; st.toast_until = now_s + 2.4; }

    let kidx = artifact_to_i64(st.artifact_kind);
    let title = match st.artifact_kind {
        UsageApi => kui::tr(ui, "Usage API · November", "Usage API · 11 月明细"),
        BillingInvoice => kui::tr(ui, "Billing · November", "账单汇总 · 11 月"),
        RoutingRules => "model-routing.toml",
    };
    let bar_tint = match st.artifact_kind {
        UsageApi => coral_c(p.dark),
        BillingInvoice => p.blue,
        RoutingRules => p.green,
    };

    var card = kui_ui::div(ui).w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
    if kidx == 0 {
        let c1: const u8[:][6] = ["Claude Opus 5.5", "Claude Sonnet 5.5", "GPT-6", "Gemini 3 Pro", "Claude Haiku 5.5", "GPT-6 mini + Flash"];
        let c2: const u8[:][6] = ["$26,400", "$8,800", "$5,100", "$2,700", "$2,100", "$3,100"];
        let c3: const u8[:][6] = ["54.8%", "18.3%", "10.6%", "5.6%", "4.4%", "6.3%"];
        let rs: f32[6] = [0.92, 0.34, 0.21, 0.12, 0.09, 0.14];
        for ri in 0..6 {
            var r_el = kui_ui::div(ui).w_full().px_pad(11.0).py_pad(8.0).flex_col().gap(5.0)
                .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0).child(kui_ui::text_el(ui, c1[ri]).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.ink)).child(kui_ui::text_el(ui, c2[ri]).flex_none().text_size(12.0).font_medium().text_color(p.strong)).child(kui_ui::text_el(ui, c3[ri]).flex_none().text_size(11.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, rs[ri], bar_tint, 3.5));
            if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
            card = card.child(r_el);
        }
    } else if kidx == 1 {
        let c1: const u8[:][5] = ["Anthropic Enterprise", "OpenAI Platform", "Google Vertex AI", "Committed credits", "Net November total"];
        let c2: const u8[:][5] = ["$37,300", "$7,000", "$3,900", "-$4,000", "$44,200"];
        let c3: const u8[:][5] = ["+26% MoM", "+8% MoM", "+5% MoM", "Applied", "Due Dec 1"];
        let rs: f32[5] = [0.84, 0.19, 0.11, 0.10, 1.00];
        for ri in 0..5 {
            var r_el = kui_ui::div(ui).w_full().px_pad(11.0).py_pad(8.0).flex_col().gap(5.0)
                .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0).child(kui_ui::text_el(ui, c1[ri]).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.ink)).child(kui_ui::text_el(ui, c2[ri]).flex_none().text_size(12.0).font_medium().text_color(p.strong)).child(kui_ui::text_el(ui, c3[ri]).flex_none().text_size(11.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, rs[ri], bar_tint, 3.5));
            if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
            card = card.child(r_el);
        }
    } else {
        let c1: const u8[:][4] = ["classify / summarize", "repo context >= 16K", "overnight evals", "architecture / codegen"];
        let c2: const u8[:][4] = ["Sonnet 5.5", "Prompt cache", "Batch API", "Opus 5.5"];
        let c3: const u8[:][4] = ["-62% cost", "5m TTL", "-50% cost", "Unchanged"];
        let rs: f32[4] = [0.62, 0.45, 0.50, 1.00];
        for ri in 0..4 {
            var r_el = kui_ui::div(ui).w_full().px_pad(11.0).py_pad(8.0).flex_col().gap(5.0)
                .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0).child(kui_ui::text_el(ui, c1[ri]).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.ink)).child(kui_ui::text_el(ui, c2[ri]).flex_none().text_size(12.0).font_medium().text_color(p.strong)).child(kui_ui::text_el(ui, c3[ri]).flex_none().text_size(11.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, rs[ri], bar_tint, 3.5));
            if ri > 0 { r_el = r_el.border_t_1().border_color(p.line_soft); }
            card = card.child(r_el);
        }
    }

    kui_ui::div(ui)
        .w(panel_w).h_full().flex_none().border_l_1().border_color(p.line).bg(p.panel).flex_col().overflow_hidden()
        .child(
            kui_ui::div(ui).w_full().h(42.0).px_pad(12.0).border_b_1().border_color(p.line_soft).flex_none()
                .flex_row().items_center().justify_between().gap(6.0)
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Coins, 13.0, p.muted)).child(kui_ui::text_el(ui, title).truncate().text_size(12.5).font_medium().text_color(p.ink)))
                .child(close_el)
        )
        .child(
            kui_ui::div(ui).w_full().px_pad(12.0).py_pad(8.0).border_b_1().border_color(p.line_soft).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui_ui::div(ui).id_u64(t0_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.0).bg(if kidx == 0 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, "Usage API").whitespace_nowrap().text_size(11.5).font_medium().text_color(if kidx == 0 { p.ink } else { p.muted })))
                .child(kui_ui::div(ui).id_u64(t1_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.0).bg(if kidx == 1 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, "Billing").whitespace_nowrap().text_size(11.5).font_medium().text_color(if kidx == 1 { p.ink } else { p.muted })))
                .child(kui_ui::div(ui).id_u64(t2_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.0).bg(if kidx == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Rules", "规则")).whitespace_nowrap().text_size(11.5).font_medium().text_color(if kidx == 2 { p.ink } else { p.muted })))
        )
        .child(
            kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().p(12.0).flex_col().gap(10.0)
                .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0).child(kui_ui::text_el(ui, kui::tr(ui, "Live workspace ledger", "工作区实时成本账本")).text_size(12.0).font_medium().text_color(p.ink)).child(cp_el))
                .child(card)
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "spc-draft");
    let custom_q_id = kui_ui::eid_child(base, "spc-custom-q");
    let now_s = kui_ui::now_secs() as f32;
    let rm = kui::disabled_motion();

    let spc_blue = blue_c(p.dark);
    let spc_good = if p.dark { kui_ui::rgb(0x7DCF9F) } else { kui_ui::rgb(0x1E7A47) };
    let spc_bad = if p.dark { kui_ui::rgb(0xFF8A7A) } else { kui_ui::rgb(0xD72400) };
    let spc_edge = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let mark_color = if p.dark { kgpui::hsla(216.0 / 360.0, 1.0, 0.65, 0.85) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.78) };

    if st.recording && !rm { ui.request_animation_frame(); }

    let sb_w: f32 = if !st.standalone && st.sidebar_open { 212.0 } else { 0.0 };
    let panel_w: f32 = if ui.viewport_w >= 1000.0 { 336.0 } else { 276.0 };
    let avail_w = ui.viewport_w - sb_w - (if st.panel_open { panel_w } else { 0.0 });
    let narrow = avail_w < 540.0;
    let chart_w = max(220.0, min(650.0, avail_w - 110.0));

    let next0_id = kui_ui::eid_child(base, "sp-next-0");
    let next1_id = kui_ui::eid_child(base, "sp-next-1");
    let next2_id = kui_ui::eid_child(base, "sp-next-2");
    if ui.was_clicked(next0_id) { st.followup_kind = 1; ui.write_text_state(custom_q_id, "Where can we save?"); }
    if ui.was_clicked(next1_id) { st.followup_kind = 2; ui.write_text_state(custom_q_id, "Show the trend"); }
    if ui.was_clicked(next2_id) { st.followup_kind = 3; ui.write_text_state(custom_q_id, "Which team spends most?"); }

    let sql_a1 = "SELECT provider, model, SUM(input_usd + cached_usd + output_usd) AS spend_usd\nFROM billing.model_usage_daily WHERE billing_month = '2026-11'\nGROUP BY 1, 2 ORDER BY spend_usd DESC;";

    // Initial November AI Spend Turn
    let turn1_out = kui_ui::div(ui).w_full().flex_col().gap(14.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().gap(9.0)
                .child(render_kpi_card(ui, SpendKpi { label: "Spend this month", value: "$48.2K", change: "+22.0% vs. October", good: false }, spc_edge, spc_good, spc_bad, p))
                .child(render_kpi_card(ui, SpendKpi { label: "Per active user", value: "$3.10", change: "+4.2% vs. October", good: false }, spc_edge, spc_good, spc_bad, p))
                .child(render_kpi_card(ui, SpendKpi { label: "Runs", value: "18.4K", change: "+31.5% vs. October", good: true }, spc_edge, spc_good, spc_bad, p))
        )
        .child(render_split_card(st, ui, base, false, spc_blue, spc_edge, p))
        .child(render_turn_footer(st, ui, base, 0, sql_a1, now_s, spc_blue, spc_edge, p))
        .child(
            kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0)
                .child(kui_ui::div(ui).id_u64(next0_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().h(30.0).pl(11.0).pr(9.0).rounded(9.0).bg(p.card).border_1().border_color(spc_edge).hover_bg(p.hover).flex_row().items_center().gap(5.0).child(kui_ui::text_el(ui, "Where can we save?").whitespace_nowrap().text_size(12.5).text_color(p.text)).child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.faint)))
                .child(kui_ui::div(ui).id_u64(next1_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().h(30.0).pl(11.0).pr(9.0).rounded(9.0).bg(p.card).border_1().border_color(spc_edge).hover_bg(p.hover).flex_row().items_center().gap(5.0).child(kui_ui::text_el(ui, "Show the trend").whitespace_nowrap().text_size(12.5).text_color(p.text)).child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.faint)))
                .child(kui_ui::div(ui).id_u64(next2_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().h(30.0).pl(11.0).pr(9.0).rounded(9.0).bg(p.card).border_1().border_color(spc_edge).hover_bg(p.hover).flex_row().items_center().gap(5.0).child(kui_ui::text_el(ui, "Which team spends most?").whitespace_nowrap().text_size(12.5).text_color(p.text)).child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.faint)))
        );

    var thread = kui_ui::div(ui)
        .w_full().max_w(740.0).pt(20.0).pb(20.0).flex_col().gap(22.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(kui_ui::div(ui).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip).child(kui_ui::text_el(ui, "Where does our AI spend go?").text_size(13.5).text_color(p.ink)))
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                .child(kui_ui::div(ui).mt(3.0).child(planner_pixel_mark(ui, mark_color)))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                        .child(kui_ui::text_el(ui, "You spent $48.2K on AI this month – 22% more than in October. Opus 5.5 is more than half of it, mostly long agent runs; GPT-6 and Gemini are small and steady.").text_size(13.5).line_height(21.0).text_color(p.ink))
                        .child(turn1_out)
                )
        );

    if st.followup_kind > 0 {
        let custom_q_buf = ui.read_text_state(custom_q_id, "Where can we save?");
        let user_q: const u8[:] = if st.followup_kind == 4 {
            "Turn this plan into routing rules"
        } else {
            custom_q_buf
        };
        thread = thread.child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(kui_ui::div(ui).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip).child(kui_ui::text_el(ui, user_q).text_size(13.5).text_color(p.ink)))
        );

        if st.followup_kind == 1 {
            let sql_plan = "SELECT step_kind, model, SUM(uncached_input_tokens) AS uncached_tok,\n       SUM(cost_usd) * 0.62 AS sonnet_route_savings_usd\nFROM telemetry.llm_runs WHERE month = '2026-11' GROUP BY 1, 2;";
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(planner_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "Three changes trim about $16.3K a month without touching final code-generation quality. Adjust the levers below to see how the six-month forecast responds.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, SpendKpi { label: "Current pace", value: "$48.2K/mo", change: "+8% monthly growth", good: false }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "With default plan", value: "$31.9K/mo", change: "-33.8% vs. current", good: true }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Quality impact", value: "None", change: "Keeps Opus on synthesis", good: true }, spc_edge, spc_good, spc_bad, p))
                            )
                            .child(render_plan_card(st, ui, base, chart_w, now_s, spc_blue, spc_good, spc_edge, p))
                            .child(render_turn_footer(st, ui, base, 1, sql_plan, now_s, spc_blue, spc_edge, p))
                    )
            );
        } else if st.followup_kind == 2 {
            let r8_id = kui_ui::eid_child(base, "sp-rng-8w");
            let r4_id = kui_ui::eid_child(base, "sp-rng-4w");
            if ui.was_clicked(r8_id) { st.trend_recent_only = false; }
            if ui.was_clicked(r4_id) { st.trend_recent_only = true; }
            let prev_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.34) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.28) };
            let grid_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
            let sql_tr = "SELECT date_trunc('week', started_at) AS wk, SUM(cost_usd) / 1000.0 AS spend_k\nFROM telemetry.llm_runs WHERE started_at >= '2026-10-01' GROUP BY 1 ORDER BY 1;";
            let trend_card = kui_ui::div(ui)
                .w_full().px_pad(14.0).pt(12.0).pb(10.0).rounded(14.0).bg(p.card).border_1().border_color(spc_edge).flex_col().gap(9.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, "Weekly AI spend ($K) · W46 Platform agent rollout").text_size(12.0).text_color(p.muted))
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(9.0)
                                .child(kui_ui::text_el(ui, "W46 · $13.6K").text_size(11.5).font_medium().text_color(p.ink))
                                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(spc_blue)).child(kui_ui::text_el(ui, kui::tr(ui, "November", "11 月")).text_size(11.0).text_color(p.muted)))
                                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(kui_ui::div(ui).w(10.0).h(2.5).rounded(1.0).bg(prev_stroke)).child(kui_ui::text_el(ui, kui::tr(ui, "October", "10 月")).text_size(11.0).text_color(p.muted)))
                                .child(
                                    kui_ui::div(ui).h(22.0).p(2.0).rounded_full().bg(p.chip).flex_row().items_center().gap(2.0)
                                        .child(kui_ui::div(ui).id_u64(r8_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(18.0).px_pad(7.0).rounded_full().bg(if !st.trend_recent_only { p.card } else { kgpui::transparent_black() }).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "All 8W", "近 8 周")).whitespace_nowrap().text_size(10.5).text_color(if !st.trend_recent_only { p.ink } else { p.muted })))
                                        .child(kui_ui::div(ui).id_u64(r4_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer().h(18.0).px_pad(7.0).rounded_full().bg(if st.trend_recent_only { p.card } else { kgpui::transparent_black() }).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Last 4W", "近 4 周")).whitespace_nowrap().text_size(10.5).text_color(if st.trend_recent_only { p.ink } else { p.muted })))
                                )
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().gap(10.0)
                        .child(kui_ui::div(ui).h(140.0).flex_none().flex_col().justify_between().items_end().child(kui_ui::text_el(ui, "$16K").text_size(10.5).text_color(p.muted)).child(kui_ui::text_el(ui, "$10K").text_size(10.5).text_color(p.muted)).child(kui_ui::text_el(ui, "$4K").text_size(10.5).text_color(p.muted)))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(7.0)
                                .child(draw_spend_trend_canvas(ui, st.trend_recent_only, chart_w, 140.0, spc_blue, prev_stroke, grid_stroke, p.card, p.dark))
                                .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, if st.trend_recent_only { "W44" } else { "W40" }).text_size(10.5).text_color(p.muted)).child(kui_ui::text_el(ui, if st.trend_recent_only { "W46" } else { "W44" }).text_size(10.5).text_color(p.muted)).child(kui_ui::text_el(ui, "W47").text_size(10.5).text_color(p.muted)))
                        )
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Drag across weeks to ask about that stretch", "横向拖动即可针对所选周区间追问")).text_size(11.5).text_color(p.faint));
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(planner_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "Weekly AI spend climbed from $9.8K at the start of November to $13.6K in W46 when autonomous test-fixing rolled out across Platform.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, SpendKpi { label: "Peak week (W46)", value: "$13.6K", change: "+38.8% vs. W44", good: false }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Weekly average", value: "$12.1K", change: "+22.0% vs. October", good: false }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Cost per run", value: "$2.62", change: "-7.4% vs. October", good: true }, spc_edge, spc_good, spc_bad, p))
                            )
                            .child(trend_card)
                            .child(render_turn_footer(st, ui, base, 1, sql_tr, now_s, spc_blue, spc_edge, p))
                    )
            );
        } else if st.followup_kind == 3 {
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(planner_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "Platform accounts for 40% of November spend ($19.4K), mostly background CI triage and migration agents on Opus 5.5. Product and Growth together make up $23.4K.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, SpendKpi { label: "Platform", value: "$19.4K", change: "40% of total · +29% MoM", good: false }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Product", value: "$14.8K", change: "31% of total · +18% MoM", good: false }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Support & Growth", value: "$14.0K", change: "29% of total · +14% MoM", good: true }, spc_edge, spc_good, spc_bad, p))
                            )
                            .child(render_split_card(st, ui, base, true, spc_blue, spc_edge, p))
                            .child(render_turn_footer(st, ui, base, 1, sql_a1, now_s, spc_blue, spc_edge, p))
                    )
            );
        } else {
            thread = thread.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(3.0).child(planner_pixel_mark(ui, mark_color)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(14.0)
                            .child(kui_ui::text_el(ui, "Staged three routing rules in model-routing.toml: routine classification and file lookups move to Sonnet 5.5, repository contexts above 16K tokens enable 5-minute prompt caching, and nightly evaluations run on the Batch API.").text_size(13.5).line_height(21.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().gap(9.0)
                                    .child(render_kpi_card(ui, SpendKpi { label: "Active rules", value: "3", change: "Staged for review", good: true }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Projected Dec", value: "$31.9K", change: "-33.8% vs. November", good: true }, spc_edge, spc_good, spc_bad, p))
                                    .child(render_kpi_card(ui, SpendKpi { label: "Latency impact", value: "-18%", change: "Faster Sonnet steps", good: true }, spc_edge, spc_good, spc_bad, p))
                            )
                            .child(render_turn_footer(st, ui, base, 1, sql_a1, now_s, spc_blue, spc_edge, p))
                    )
            );
        }
    }

    // Composer
    let ph = kui::tr(ui, "Ask about spend, models or teams…", "询问 AI 成本、模型占比或团队用量…");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    var submitted_now = false;
    if ev == kui::EditEvent.Changed { ui.write_text_state(draft_id, ed.text_value()); }
    else if ev == kui::EditEvent.Submitted { submitted_now = true; }

    let send_btn_id = kui_ui::eid_child(base, "spc-send-btn");
    let appr_btn_id = kui_ui::eid_child(base, "spc-approval-btn");
    let mdl_btn_id = kui_ui::eid_child(base, "spc-model-btn");
    let rec_done_id = kui_ui::eid_child(base, "spc-rec-done");

    let plus_el, plus_clk = kui::pro_icon_btn(ui, str(st.id_str, ":spc-plus"), kui::ProIcon.Plus, kui::tr(ui, "Add", "添加"), 28.0, st.open_menu == 1);
    let mic_el, mic_clk = kui::pro_icon_btn(ui, str(st.id_str, ":spc-mic"), kui::ProIcon.Mic, kui::tr(ui, "Dictate", "语音输入"), 28.0, false);
    let rec_x_el, rec_x_clk = kui::pro_icon_btn(ui, str(st.id_str, ":spc-rec-x"), kui::ProIcon.Close, kui::tr(ui, "Cancel voice", "取消录音"), 28.0, false);

    if plus_clk { st.open_menu = if st.open_menu == 1 { 0 } else { 1 }; }
    if ui.was_clicked(appr_btn_id) { st.open_menu = if st.open_menu == 2 { 0 } else { 2 }; }
    if ui.was_clicked(mdl_btn_id) { st.open_menu = if st.open_menu == 3 { 0 } else { 3 }; }
    if mic_clk { st.recording = true; st.open_menu = 0; }
    if rec_x_clk { st.recording = false; }
    if ui.was_clicked(rec_done_id) {
        st.recording = false;
        let sample = "Where can we save on Opus runs?";
        ui.write_text_state(draft_id, sample);
        ed.set_text(sample);
    }

    let add_apps: const u8[:][4] = ["Claude", "OpenAI", "Google Drive", "Slack"];
    for ai in 0..4 {
        let oid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-add"), ai);
        if ui.was_clicked(oid) { st.attach_mask = st.attach_mask | ((1 as i64) << ai); st.open_menu = 0; }
        let rmid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-att-rm"), ai);
        if ui.was_clicked(rmid) { st.attach_mask = st.attach_mask & (~((1 as i64) << ai)); }
    }
    for pi in 0..3 {
        let oid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-pol"), pi);
        if ui.was_clicked(oid) { st.approval_mode = approval_from_i64(pi); st.open_menu = 0; }
    }
    for mi in 0..4 {
        let oid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-mdl"), mi);
        if ui.was_clicked(oid) { st.selected_model = mi; st.open_menu = 0; }
    }

    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0;
    if (submitted_now || ui.was_clicked(send_btn_id)) && can_send {
        ui.write_text_state(custom_q_id, cur_draft);
        if kui::contains_ci(cur_draft, "rule") {
            st.followup_kind = 4;
        } else if kui::contains_ci(cur_draft, "save") || kui::contains_ci(cur_draft, "plan") || kui::contains_ci(cur_draft, "lever") {
            st.followup_kind = 1;
        } else if kui::contains_ci(cur_draft, "trend") || kui::contains_ci(cur_draft, "week") {
            st.followup_kind = 2;
        } else {
            st.followup_kind = 3;
        }
        ui.write_text_state(draft_id, "");
        st.attach_mask = 0;
        st.open_menu = 0;
        ed.set_text("");
    }

    var comp_wrap = kui_ui::div(ui).w_full().max_w(740.0).flex_col().gap(6.0);
    if st.open_menu == 1 {
        var menu = kui_ui::div(ui).w(224.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.0).text_color(p.muted)));
        for ai in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-add"), ai);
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
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批策略变更？")).text_size(11.0).text_color(p.muted)));
        let cur_p = approval_to_i64(st.approval_mode);
        for pi in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-pol"), pi);
            let sel = cur_p == pi;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.ListBoxOption).tab_index(0).cursor_pointer()
                .h(30.0).px_pad(8.0).rounded(7.0).bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, approval_label(ui, approval_from_i64(pi))).text_size(12.5).text_color(if pi == 2 { p.red_ink } else { p.ink }));
            if sel { r = r.child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 13.0, 24.0, p.ink)); }
            menu = menu.child(r);
        }
        comp_wrap = comp_wrap.child(kui_ui::div(ui).w_full().flex_row().justify_start().child(menu));
    } else if st.open_menu == 3 {
        var menu = kui_ui::div(ui).w(208.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0);
        for mi in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-mdl"), mi);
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

    let pol_fg = if st.approval_mode == SpendApprovalMode.FullAutonomy { p.red_ink } else { p.muted };
    var appr_btn = kui_ui::div(ui)
        .id_u64(appr_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .h(28.0).pl(8.0).pr(9.0).rounded(8.0).bg(if st.open_menu == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, pol_fg));
    if !narrow { appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label(ui, st.approval_mode)).whitespace_nowrap().text_size(12.5).text_color(pol_fg)); }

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
            .child(rec_x_el)
            .child(kui_ui::div(ui).id_u64(rec_done_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer().size(28.0).rounded(8.0).bg(p.primary).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, CHECK_LINE_SVG, 14.0, 24.0, p.on_primary)));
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
            let rmid = kui_ui::eid_index(kui_ui::eid_child(base, "spc-att-rm"), ai);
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
            1 => kui::tr(ui, "Copied summary to clipboard", "已复制成本分析"),
            2 => kui::tr(ui, "Opened November usage ledger", "已打开 11 月用量账本"),
            3 => kui::tr(ui, "Copied SQL query", "已复制 SQL 查询"),
            4 => kui::tr(ui, "Copied ledger to clipboard", "已复制账本到剪贴板"),
            _ => kui::tr(ui, "Staged 3 routing rules in model-routing.toml", "已生成 3 条模型路由规则"),
        };
        center_col = center_col.child(
            kui_ui::div(ui).absolute().top(12.0).right(16.0)
                .child(kui::pro_toast_banner(ui, tmsg, spc_blue))
        );
    }

    var page = kui_ui::div(ui).size_full().min_h_0().overflow_hidden().flex_row().child(center_col);
    if st.panel_open {
        page = page.child(render_work_panel(st, ui, base, panel_w, now_s, p));
    }

    if st.standalone {
        return page;
    }

    let nav_items: kui::ShellNavItem[11] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3-launch-msg", label: "Q3 launch messaging", icon: kui::ProIcon.Pin, badge: "" },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "nov-ai-spend", label: "AI spend in November", icon: kui::ProIcon.Coins, badge: "" },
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
    let s1 = kui_ui::eid_hash("demo:ai-chat-spend:s1");
    let s2 = kui_ui::eid_hash("demo:ai-chat-spend:s2");
    let s3 = kui_ui::eid_hash("demo:ai-chat-spend:s3");
    var st = new("ai-chat-spend");

    {
        let r1 .= ui.state_of(s1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.active_nav = v1 & 15;
            st.use_alt_split = ((v1 >> 4) & 1) == 1;
            st.trend_recent_only = ((v1 >> 5) & 1) == 1;
            st.artifact_kind = artifact_from_i64((v1 >> 6) & 3);
            st.followup_kind = (v1 >> 8) & 7;
            st.approval_mode = approval_from_i64((v1 >> 11) & 3);
            st.selected_model = (v1 >> 13) & 3;
            st.open_menu = (v1 >> 15) & 3;
            st.attach_mask = (v1 >> 17) & 15;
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
    {
        let r3 .= ui.state_of(s3);
        if r3.initialized {
            let v3 = r3.int_val;
            st.lever_sonnet_pct = v3 & 127;
            st.lever_cache_pct = (v3 >> 7) & 127;
            st.lever_batch_on = r3.bool_val;
        }
    }

    let out = render(st, ui);

    {
        let w1 .= ui.state_of(s1);
        w1.initialized = true;
        w1.int_val = (st.active_nav & 15)
            | ((if st.use_alt_split { 1 } else { 0 }) << 4)
            | ((if st.trend_recent_only { 1 } else { 0 }) << 5)
            | ((artifact_to_i64(st.artifact_kind) & 3) << 6)
            | ((st.followup_kind & 7) << 8)
            | ((approval_to_i64(st.approval_mode) & 3) << 11)
            | ((st.selected_model & 3) << 13)
            | ((st.open_menu & 3) << 15)
            | ((st.attach_mask & 15) << 17);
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
    {
        let w3 .= ui.state_of(s3);
        w3.initialized = true;
        w3.int_val = (st.lever_sonnet_pct & 127) | ((st.lever_cache_pct & 127) << 7);
        w3.bool_val = st.lever_batch_on;
    }

    out
}
