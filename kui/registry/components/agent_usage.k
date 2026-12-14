// AgentUsage — Monthly agent spend forecast vs editable budget cap, project & model cost
// breakdown bars, spend anomaly notes, and synchronized daily-bar & top-tasks inspector.
// Faithful pure-K source-to-source port of KUI registry/src/components/agent_usage.rs.

namespace kui_agent_usage;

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

let SVG_TREND_UP: const u8[:] = "<path d=\"M3 17L7 13C7.88256 12.1174 8.32385 11.6762 8.86543 11.6274C8.95496 11.6193 9.04504 11.6193 9.13457 11.6274C9.67615 11.6762 10.1174 12.1174 11 13C11.8826 13.8826 12.3238 14.3238 12.8654 14.3726C12.955 14.3807 13.045 14.3807 13.1346 14.3726C13.6762 14.3238 14.1174 13.8826 15 13L20 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16 7.27657C16 7.27657 20.101 6.65426 20.7234 7.27661C21.3458 7.89896 20.7234 12 20.7234 12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

enum UsageBreakdownView {
    Projects,
    Models,
}

enum UsagePeriod {
    SevenDays,
    ThirtyDays,
    BillingCycle,
}

enum UsageGroupTone {
    Orange,
    Purple,
    Teal,
    Blue,
    Amber,
    Pink,
    Green,
    Gray,
}

enum UsageNoteKind {
    Spike,
    Jump,
    Budget,
}

fn period_label(ui: kui_ui::Ui&, prd: UsagePeriod) -> const u8[:] {
    match prd {
        SevenDays => kui::tr(ui, "7d", "近 7 天"),
        ThirtyDays => kui::tr(ui, "30d", "近 30 天"),
        BillingCycle => kui::tr(ui, "Billing cycle", "账单周期"),
    }
}

fn tone_color(t: UsageGroupTone, p: kui::ProPalette) -> kgpui::Hsla {
    match t {
        Orange => p.orange,
        Purple => p.purple,
        Teal => p.teal,
        Blue => p.blue,
        Amber => p.amber,
        Pink => p.pink,
        Green => p.green,
        Gray => p.faint,
    }
}

struct UsageTaskCost {
    title: const u8[:],
    runs: i64,
    cost_cents: i64,
}

struct UsageBreakdownItem {
    id: const u8[:],
    name: const u8[:],
    has_provider: bool,
    provider_app: const u8[:],
    amount_cents: i64,
    change_pct: i64,
    tone: UsageGroupTone,
    daily_cents: i64[19],
    task_count: i64,
    top_tasks: UsageTaskCost[4],
}

struct UsageNote {
    id: const u8[:],
    kind: UsageNoteKind,
    text: const u8[:],
    detail: const u8[:],
    badge: const u8[:],
    target_idx: i64, // project index (0=Northwind, 2=Evalkit)
}

// Sums to €270.40 (27040 cents) across Nov 1..Nov 19
fn base_daily_cents() -> i64[19] {
    [
        1810, 1270, 1050, 1690, 1820, 460, 550, 1980, 1690, 1100,
        1430, 1810, 510, 210, 1690, 1900, 1310, 2820, 1940,
    ]
}

fn project_item(idx: i64) -> UsageBreakdownItem {
    let et = UsageTaskCost { title: "", runs: 0, cost_cents: 0 };
    match idx {
        0 => UsageBreakdownItem {
            id: "northwind", name: "Northwind", has_provider: false, provider_app: "",
            amount_cents: 11840, change_pct: 23, tone: UsageGroupTone.Orange,
            daily_cents: [780, 610, 220, 430, 820, 300, 130, 870, 1000, 520, 390, 690, 260, 50, 430, 870, 690, 1840, 940],
            task_count: 4,
            top_tasks: [
                UsageTaskCost { title: "Competitor scan", runs: 6, cost_cents: 3120 },
                UsageTaskCost { title: "Ingest pipeline", runs: 41, cost_cents: 2780 },
                UsageTaskCost { title: "Client dashboard", runs: 18, cost_cents: 2260 },
                UsageTaskCost { title: "Weekly update", runs: 3, cost_cents: 410 },
            ],
        },
        1 => UsageBreakdownItem {
            id: "platform", name: "Platform", has_provider: false, provider_app: "",
            amount_cents: 8210, change_pct: -7, tone: UsageGroupTone.Purple,
            daily_cents: [580, 410, 480, 640, 510, 90, 220, 610, 420, 330, 540, 590, 140, 90, 620, 480, 340, 530, 590],
            task_count: 4,
            top_tasks: [
                UsageTaskCost { title: "PR security review", runs: 64, cost_cents: 2940 },
                UsageTaskCost { title: "Schema migration check", runs: 19, cost_cents: 2180 },
                UsageTaskCost { title: "Release changelog", runs: 12, cost_cents: 1650 },
                UsageTaskCost { title: "Flaky test triage", runs: 28, cost_cents: 1440 },
            ],
        },
        2 => UsageBreakdownItem {
            id: "evalkit", name: "Evalkit", has_provider: false, provider_app: "",
            amount_cents: 4630, change_pct: 102, tone: UsageGroupTone.Teal,
            daily_cents: [240, 120, 210, 380, 290, 40, 110, 280, 150, 140, 320, 390, 70, 40, 480, 410, 190, 360, 410],
            task_count: 3,
            top_tasks: [
                UsageTaskCost { title: "Nightly regression suite", runs: 19, cost_cents: 2460 },
                UsageTaskCost { title: "Hallucination judge", runs: 34, cost_cents: 1390 },
                UsageTaskCost { title: "Prompt diff benchmark", runs: 9, cost_cents: 780 },
                et,
            ],
        },
        _ => UsageBreakdownItem {
            id: "internal", name: "Internal", has_provider: false, provider_app: "",
            amount_cents: 2360, change_pct: -22, tone: UsageGroupTone.Gray,
            daily_cents: [210, 130, 140, 240, 200, 30, 90, 220, 120, 110, 180, 140, 40, 30, 160, 140, 90, 90, 0],
            task_count: 3,
            top_tasks: [
                UsageTaskCost { title: "Support inbox digest", runs: 22, cost_cents: 1140 },
                UsageTaskCost { title: "Vendor contract summary", runs: 7, cost_cents: 730 },
                UsageTaskCost { title: "Standup notes", runs: 15, cost_cents: 490 },
                et,
            ],
        },
    }
}

fn model_item(idx: i64) -> UsageBreakdownItem {
    let et = UsageTaskCost { title: "", runs: 0, cost_cents: 0 };
    match idx {
        0 => UsageBreakdownItem {
            id: "claude-sonnet", name: "Claude Sonnet 5.5", has_provider: true, provider_app: "Claude",
            amount_cents: 14280, change_pct: 18, tone: UsageGroupTone.Orange,
            daily_cents: [960, 680, 590, 910, 980, 260, 310, 1040, 920, 610, 790, 940, 290, 120, 860, 980, 710, 1340, 990],
            task_count: 4,
            top_tasks: [
                UsageTaskCost { title: "Ingest pipeline", runs: 41, cost_cents: 2780 },
                UsageTaskCost { title: "PR security review", runs: 64, cost_cents: 2610 },
                UsageTaskCost { title: "Client dashboard", runs: 18, cost_cents: 2260 },
                UsageTaskCost { title: "Flaky test triage", runs: 28, cost_cents: 1440 },
            ],
        },
        1 => UsageBreakdownItem {
            id: "claude-opus", name: "Claude Opus 5.5", has_provider: true, provider_app: "Claude",
            amount_cents: 6420, change_pct: 94, tone: UsageGroupTone.Purple,
            daily_cents: [210, 180, 140, 260, 280, 60, 80, 320, 270, 190, 240, 460, 110, 40, 510, 580, 390, 1220, 880],
            task_count: 3,
            top_tasks: [
                UsageTaskCost { title: "Competitor scan", runs: 6, cost_cents: 3120 },
                UsageTaskCost { title: "Nightly regression suite", runs: 19, cost_cents: 2140 },
                UsageTaskCost { title: "Schema migration check", runs: 19, cost_cents: 1160 },
                et,
            ],
        },
        2 => UsageBreakdownItem {
            id: "openai-gpt", name: "OpenAI GPT-5.4", has_provider: true, provider_app: "OpenAI",
            amount_cents: 4160, change_pct: -11, tone: UsageGroupTone.Teal,
            daily_cents: [410, 270, 200, 330, 360, 90, 100, 390, 310, 190, 250, 260, 70, 30, 210, 220, 140, 180, 150],
            task_count: 3,
            top_tasks: [
                UsageTaskCost { title: "Hallucination judge", runs: 34, cost_cents: 1390 },
                UsageTaskCost { title: "Release changelog", runs: 12, cost_cents: 1280 },
                UsageTaskCost { title: "Support inbox digest", runs: 22, cost_cents: 940 },
                et,
            ],
        },
        _ => UsageBreakdownItem {
            id: "gemini-pro", name: "Gemini 2.5 Pro", has_provider: true, provider_app: "Gemini",
            amount_cents: 2180, change_pct: -6, tone: UsageGroupTone.Blue,
            daily_cents: [230, 140, 120, 190, 200, 50, 60, 230, 190, 110, 150, 150, 40, 20, 110, 120, 70, 80, 0],
            task_count: 3,
            top_tasks: [
                UsageTaskCost { title: "Long-document indexing", runs: 14, cost_cents: 1190 },
                UsageTaskCost { title: "Vendor contract summary", runs: 7, cost_cents: 640 },
                UsageTaskCost { title: "Weekly update", runs: 3, cost_cents: 350 },
                et,
            ],
        },
    }
}

fn note_item(idx: i64) -> UsageNote {
    match idx {
        0 => UsageNote {
            id: "note-competitor-scan",
            kind: UsageNoteKind.Spike,
            text: "Competitor scan cost €18.40 yesterday",
            detail: "4× what it usually costs – it read 212 pages instead of 40",
            badge: "4×",
            target_idx: 0,
        },
        1 => UsageNote {
            id: "note-evalkit-jump",
            kind: UsageNoteKind.Jump,
            text: "Evalkit is up 102% on October",
            detail: "Its evals moved to Claude Opus 5.5 on Nov 12",
            badge: "+102%",
            target_idx: 2,
        },
        _ => UsageNote {
            id: "note-northwind-cap",
            kind: UsageNoteKind.Budget,
            text: "Northwind has used 85% of its €140",
            detail: "At this pace it reaches it around Nov 23",
            badge: "85%",
            target_idx: 0,
        },
    }
}

fn fmt_eur_cents(cents: i64) -> u8[>..] {
    let whole = cents / 100;
    let rem = cents % 100;
    let lead: const u8[:] = if rem < 10 { "0" } else { "" };
    str("€", whole, ".", lead, rem)
}

fn fmt_eur_whole(eur: i64) -> u8[>..] {
    str("€", eur)
}

fn fmt_int_comma(n: i64) -> u8[>..] {
    if n >= 1000 {
        let hi = n / 1000;
        let lo = n % 1000;
        let zpad: const u8[:] = if lo < 10 { "00" } else if lo < 100 { "0" } else { "" };
        return str(hi, ",", zpad, lo);
    }
    str(n)
}

fn fmt_tokens_m(k_tokens: i64) -> u8[>..] {
    // k_tokens is in thousands (e.g. 48200 => 48.2M)
    let tenths = (k_tokens + 50) / 100;
    str(tenths / 10, ".", tenths % 10, "M")
}

fn fmt_change_pct(pct: i64) -> u8[>..] {
    if pct > 0 { return str("↑", pct, "%"); }
    if pct < 0 { return str("↓", -pct, "%"); }
    str("0%")
}

struct State {
    id_str: const u8[:],
    period: UsagePeriod = UsagePeriod.BillingCycle,
    view: UsageBreakdownView = UsageBreakdownView.Projects,
    selected_idx: i64 = 0, // 0=Northwind (Projects) or Claude Sonnet 5.5 (Models)
    budget_tier: i64 = 1, // 0=€350 (over-budget demo), 1=€500 (default), 2=€750, 3=None
    editing_budget: bool = false,
    scrub_day: i64 = -1, // -1=none, 0..18
    panel_scrub_day: i64 = -1, // -1=none, 0..18
    live_runs: i64 = 0, // each click on +€0.42 adds 42 cents, 1 run, 38K tokens
    panel_open: bool = true,
    active_nav: i64 = 7, // Usage
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-usage") -> State {
    State {
        id_str: id,
        period: UsagePeriod.BillingCycle,
        view: UsageBreakdownView.Projects,
        selected_idx: 0,
        budget_tier: 1,
        editing_budget: false,
        scrub_day: -1,
        panel_scrub_day: -1,
        live_runs: 0,
        panel_open: true,
        active_nav: 7,
        sidebar_open: true,
    }
}

fn monthly_budget_eur(tier: i64) -> i64 {
    match tier {
        0 => 350,
        1 => 500,
        2 => 750,
        _ => 0,
    }
}

fn draw_cumulative_chart(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    cumul: f32[19],
    day_count: i64,
    total_slots: i64,
    budget_eur: f32,
    proj_eur: f32,
    max_val: f32,
    is_over: bool,
    scrub_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let pad_top: f32 = 20.0;
    let base_y: f32 = h_px - 4.0;
    let plot_h: f32 = max(20.0, base_y - pad_top);
    let denom: f32 = max(1.0, (total_slots - 1) as f32);

    // Baseline
    pb.reset();
    pb.move_to(kui_ui::point(0.0, base_y));
    pb.line_to(kui_ui::point(w_px, base_y));
    pb.stroke_into(dl, 1.0, p.line_soft, false);

    // Dashed budget cap line
    let budget_stroke = p.faint.opacity(0.65);
    if budget_eur > 0.5 {
        let bf = kui_ui::clamp01(budget_eur / max_val);
        let by = base_y - bf * plot_h;
        var dx: f32 = 0.0;
        while dx < w_px {
            let x2 = min(w_px, dx + 4.0);
            pb.reset();
            pb.move_to(kui_ui::point(dx, by));
            pb.line_to(kui_ui::point(x2, by));
            pb.stroke_into(dl, 1.0, budget_stroke, false);
            dx += 8.0;
        }
    }

    if day_count >= 2 {
        // Area fill under cumulative spend curve
        let x0 = 1.0;
        let y0 = base_y - kui_ui::clamp01(cumul[0] / max_val) * plot_h;
        let x_last = 1.0 + ((day_count - 1) / denom) * (w_px - 2.0);
        pb.reset();
        pb.move_to(kui_ui::point(x0, base_y));
        pb.line_to(kui_ui::point(x0, y0));
        for i in 1..day_count {
            let xi = 1.0 + (i / denom) * (w_px - 2.0);
            let yi = base_y - kui_ui::clamp01(cumul[i] / max_val) * plot_h;
            pb.line_to(kui_ui::point(xi, yi));
        }
        pb.line_to(kui_ui::point(x_last, base_y));
        pb.close();
        pb.fill_into(dl, p.blue.opacity(0.11));

        // Dashed forecast line from today to end of month
        if day_count < total_slots {
            let p0x = x_last;
            let p0y = base_y - kui_ui::clamp01(cumul[day_count - 1] / max_val) * plot_h;
            let p1x = w_px - 1.0;
            let p1y = base_y - kui_ui::clamp01(proj_eur / max_val) * plot_h;
            let fcol = if is_over { p.amber.opacity(0.75) } else { p.blue.opacity(0.45) };
            let segs: i64 = 12;
            for s in 0..segs {
                let t0 = (s as f32) / segs;
                let t1 = min(1.0, t0 + 0.5 / segs);
                pb.reset();
                pb.move_to(kui_ui::point(p0x + (p1x - p0x) * t0, p0y + (p1y - p0y) * t0));
                pb.line_to(kui_ui::point(p0x + (p1x - p0x) * t1, p0y + (p1y - p0y) * t1));
                pb.stroke_into(dl, 1.5, fcol, true);
            }
        }

        // Solid cumulative spend polyline
        pb.reset();
        pb.move_to(kui_ui::point(x0, y0));
        for i in 1..day_count {
            let xi = 1.0 + (i / denom) * (w_px - 2.0);
            let yi = base_y - kui_ui::clamp01(cumul[i] / max_val) * plot_h;
            pb.line_to(kui_ui::point(xi, yi));
        }
        pb.stroke_into(dl, 2.0, p.blue, true);

        // Today's dot with subtle halo
        let ty = base_y - kui_ui::clamp01(cumul[day_count - 1] / max_val) * plot_h;
        pb.reset();
        pb.add_circle(x_last, ty, 7.5, 16);
        pb.fill_into(dl, p.blue.opacity(0.18));
        pb.reset();
        pb.add_circle(x_last, ty, 5.0, 16);
        pb.fill_into(dl, p.card);
        pb.reset();
        pb.add_circle(x_last, ty, 3.5, 16);
        pb.fill_into(dl, p.blue);

        // Scrubber cursor if a day is clicked
        if scrub_idx >= 0 && scrub_idx < day_count {
            let sx = 1.0 + (scrub_idx / denom) * (w_px - 2.0);
            let sy = base_y - kui_ui::clamp01(cumul[scrub_idx] / max_val) * plot_h;
            pb.reset();
            pb.move_to(kui_ui::point(sx, pad_top));
            pb.line_to(kui_ui::point(sx, base_y));
            pb.stroke_into(dl, 1.0, budget_stroke, false);
            pb.reset();
            pb.add_circle(sx, sy, 4.0, 14);
            pb.fill_into(dl, p.blue);
        }
    }

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render_kpi_cell(ui: kui_ui::Ui&, label: const u8[:], val: const u8[:], left_bdr: bool, p: kui::ProPalette) -> kui_ui::El {
    var cell = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .px_pad(14.0)
        .pt(12.0)
        .pb(14.0)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, label).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
        .child(kui_ui::text_el(ui, val).text_size(15.0).line_height(22.0).font_medium().text_color(p.ink).truncate());
    if left_bdr {
        cell = cell.border_l_1().border_color(p.line);
    }
    cell
}

fn render_inspector_panel(st: State&, ui: kui_ui::Ui&, base: u64, insp_w: f32, scale: f32, p: kui::ProPalette) -> kui_ui::El {
    let is_models = match st.view { Models => true, _ => false };
    let is_7d = match st.period { SevenDays => true, _ => false };
    let sel_idx = st.selected_idx & 3;
    let item = if is_models { model_item(sel_idx) } else { project_item(sel_idx) };
    let tone_c = tone_color(item.tone, p);

    // Compute scaled amount and total for share %
    let extra_cents: i64 = if sel_idx == 0 { st.live_runs * 42 } else { 0 };
    var tot_cents: i64 = 0;
    for i in 0..4 {
        let g = if is_models { model_item(i) } else { project_item(i) };
        let ex: i64 = if i == 0 { st.live_runs * 42 } else { 0 };
        tot_cents += ((g.amount_cents + ex) * scale) as i64;
    }
    let item_cents: i64 = ((item.amount_cents + extra_cents) * scale) as i64;
    let share_pct: i64 = if tot_cents > 0 { (item_cents * 100 + tot_cents / 2) / tot_cents } else { 0 };

    let close_b, close_h = kui::pro_icon_btn(ui, str(st.id_str, "-insp-x"), kui::ProIcon.Close, kui::tr(ui, "Close details", "关闭详情"), 26.0, false);
    if close_h { st.panel_open = false; }

    let tab_ic = if item.has_provider { kui::ProIcon.Sparkles } else { kui::ProIcon.Folder };
    let insp_head = kui_ui::div(ui)
        .h(48.0)
        .px_pad(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(7.0).bg(p.chip).min_w_0().flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, tab_ic, 13.0, p.muted))
                .child(kui_ui::text_el(ui, item.name).text_size(12.5).font_medium().text_color(p.ink).truncate()),
        )
        .child(close_b);

    let head_mark = if item.has_provider {
        kui::pro_app_tile(ui, item.provider_app, 22.0)
    } else {
        kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(tone_c)
    };

    // Daily bars
    let start_day: i64 = if is_7d { 12 } else { 0 };
    let bar_vals_n: i64 = if is_7d { 7 } else { 19 };
    let bar_slots: i64 = if is_7d { 7 } else { 30 };

    var max_bar: i64 = 100;
    for k in 0..bar_vals_n {
        let di = start_day + k;
        var v = item.daily_cents[di];
        if di == 18 && sel_idx == 0 { v += st.live_runs * 42; }
        if v > max_bar { max_bar = v; }
    }

    var bars_row = kui_ui::div(ui).h(72.0).w_full().flex_row().items_end().gap(2.0);
    for slot in 0..bar_slots {
        if slot < bar_vals_n {
            let di = start_day + slot;
            var v = item.daily_cents[di];
            if di == 18 && sel_idx == 0 { v += st.live_runs * 42; }
            let h_px = max(2.0, min(70.0, ((v as f32) / max_bar) * 68.0));
            let is_hi = (st.panel_scrub_day == slot) || (st.panel_scrub_day < 0 && slot + 1 == bar_vals_n);
            let bid = kui_ui::eid_index(base, 600 + slot);
            if ui.was_clicked(bid) {
                if st.panel_scrub_day == slot { st.panel_scrub_day = -1; }
                else { st.panel_scrub_day = slot; }
            }
            bars_row = bars_row.child(
                kui_ui::div(ui).id_u64(bid).role(kgpui::Role.Button).tab_index(0).flex_1().h_full().flex_row().items_end().cursor_pointer()
                    .child(kui_ui::div(ui).w_full().h(h_px).rounded(2.0).bg(tone_c.opacity(if is_hi { 1.0 } else { 0.72 }))),
            );
        } else {
            bars_row = bars_row.child(
                kui_ui::div(ui).flex_1().h_full().flex_row().items_end()
                    .child(kui_ui::div(ui).w_full().h(2.0).rounded(2.0).bg(p.line_soft)),
            );
        }
    }

    let amt_s = fmt_eur_cents(item_cents);
    let bars_cap: u8[>..] = if st.panel_scrub_day >= 0 && st.panel_scrub_day < bar_vals_n {
        let di = start_day + st.panel_scrub_day;
        var v = item.daily_cents[di];
        if di == 18 && sel_idx == 0 { v += st.live_runs * 42; }
        str("Nov ", di + 1, " · ", fmt_eur_cents(v))
    } else if is_7d {
        str("Nov 13 – Nov 19 · ", amt_s)
    } else {
        str("Nov 1 – Nov 19 · ", amt_s)
    };

    // What cost the most
    var max_tk: i64 = 100;
    for ti in 0..item.task_count {
        let tc = (item.top_tasks[ti].cost_cents * scale) as i64;
        if tc > max_tk { max_tk = tc; }
    }
    var tasks_card = kui_ui::div(ui).px_pad(12.0).py_pad(2.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col();
    for ti in 0..item.task_count {
        let tk = item.top_tasks[ti];
        let tc: i64 = (tk.cost_cents * scale) as i64;
        let truns: i64 = max(1.0, tk.runs * scale) as i64;
        let tfrac = max(0.04, min(1.0, (tc as f32) / max_tk));
        let run_lbl: u8[>..] = str(truns, " ", if truns == 1 { kui::tr(ui, "run", "次运行") } else { kui::tr(ui, "runs", "次运行") });
        let cost_s = fmt_eur_cents(tc);
        var trow = kui_ui::div(ui).py_pad(8.0).flex_col().gap(5.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().justify_between().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, tk.title).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, run_lbl).text_size(12.0).line_height(16.0).text_color(p.muted)),
                    )
                    .child(kui_ui::text_el(ui, cost_s).flex_none().text_size(13.0).text_color(p.ink).whitespace_nowrap()),
            )
            .child(kui::pro_spring_bar(ui, tfrac, tone_c, 4.0));
        if ti > 0 { trow = trow.border_t_1().border_color(p.line_soft); }
        tasks_card = tasks_card.child(trow);
    }

    let share_scope: u8[>..] = if is_7d { str(kui::tr(ui, "of 7d", "占近 7 天")) } else { str(kui::tr(ui, "of", "占"), " November") };
    let share_txt: u8[>..] = str(share_pct, "% ", share_scope);
    let chg_txt: u8[>..] = str(fmt_change_pct(item.change_pct), " ", kui::tr(ui, "vs last month", "较上月"));

    let body = kui_ui::div(ui)
        .p(16.0)
        .flex_col()
        .gap(20.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(9.0)
                .child(head_mark)
                .child(kui_ui::text_el(ui, item.name).text_size(15.0).font_medium().text_color(p.ink).truncate()),
        )
        .child(
            kui_ui::div(ui).mt(-10.0).flex_col().gap(3.0)
                .child(
                    kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, amt_s).text_size(22.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, share_txt).text_size(13.0).text_color(p.faint)),
                )
                .child(kui_ui::text_el(ui, chg_txt).text_size(12.0).text_color(if item.change_pct > 0 { p.amber_ink } else { p.muted })),
        )
        .child(
            kui_ui::div(ui).flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Day by day", "逐日分布")).text_size(12.0).font_medium().text_color(p.muted))
                .child(bars_row)
                .child(kui_ui::text_el(ui, bars_cap).text_size(12.0).text_color(p.muted)),
        )
        .child(
            kui_ui::div(ui).flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What cost the most", "最高消耗任务")).text_size(12.0).font_medium().text_color(p.muted))
                .child(tasks_card),
        );

    kui_ui::div(ui)
        .w(insp_w)
        .flex_none()
        .h_full()
        .bg(p.panel)
        .border_l_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(insp_head)
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "inspector-scroll"))
            .flex_1().min_h_0().flex_col().overflow_y_scroll().child(body))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);

    let insp_w: f32 = if ui.viewport_w >= 1040.0 { 332.0 } else { 296.0 };
    let show_insp = st.panel_open && ui.viewport_w >= 760.0;
    let page_w = max(340.0, ui.viewport_w - (if st.sidebar_open { 216.0 } else { 0.0 }) - (if show_insp { insp_w } else { 0.0 }));
    let narrow = page_w < 540.0;
    let is_7d = match st.period { SevenDays => true, _ => false };

    // Build daily series & totals
    var all_days = base_daily_cents();
    all_days[18] += st.live_runs * 42;

    var full_sum: i64 = 0;
    var last7_sum: i64 = 0;
    for i in 0..19 {
        full_sum += all_days[i];
        if i >= 12 { last7_sum += all_days[i]; }
    }
    let scale: f32 = if is_7d && full_sum > 0 { (last7_sum as f32) / full_sum } else { 1.0 };

    let day_count: i64 = if is_7d { 7 } else { 19 };
    let total_slots: i64 = if is_7d { 7 } else { 30 };
    let start_day: i64 = if is_7d { 12 } else { 0 };

    var cumul: f32[19] = [0.0; 19];
    var run_cents: i64 = 0;
    for k in 0..day_count {
        run_cents += all_days[start_day + k];
        cumul[k] = run_cents / 100.0;
    }
    let spent_cents = run_cents;
    let spent_eur: f32 = spent_cents / 100.0;
    let daily_pace: f32 = spent_eur / day_count;
    let proj_eur: f32 = if day_count >= total_slots { spent_eur } else { spent_eur + daily_pace * (total_slots - day_count) };
    let proj_whole: i64 = (proj_eur + 0.5) as i64;

    let raw_budget_eur = monthly_budget_eur(st.budget_tier);
    let active_budget_eur: f32 = if raw_budget_eur <= 0 {
        0.0
    } else if is_7d {
        raw_budget_eur * (7.0 / 30.0)
    } else {
        raw_budget_eur * 1.0
    };
    let active_budget_whole: i64 = (active_budget_eur + 0.5) as i64;
    let has_budget = active_budget_eur > 0.5;
    let budget_pct: i64 = if has_budget { ((spent_eur / active_budget_eur) * 100.0 + 0.5) as i64 } else { 0 };

    var over_day: i64 = -1;
    if has_budget && proj_eur > active_budget_eur && daily_pace > 0.001 {
        let rem_eur = active_budget_eur - spent_eur;
        if rem_eur <= 0.0 {
            over_day = day_count;
        } else {
            let extra = (rem_eur / daily_pace) as i64 + 1;
            let d = day_count + extra;
            over_day = if d > total_slots { total_slots } else { d };
        }
    }
    let is_over = over_day > 0;

    // Header: Usage November + capsule period pills + +€0.42 button
    let prds: UsagePeriod[3] = [UsagePeriod.SevenDays, UsagePeriod.ThirtyDays, UsagePeriod.BillingCycle];
    var period_pills = kui_ui::div(ui).p(2.0).rounded_full().bg(p.chip).flex_row().items_center().gap(2.0);
    for pi in 0..3 {
        let pid = kui_ui::eid_index(base, 10 + pi);
        let sel = match st.period { SevenDays => pi == 0, ThirtyDays => pi == 1, BillingCycle => pi == 2 };
        if ui.was_clicked(pid) {
            st.period = prds[pi];
            st.scrub_day = -1;
            st.panel_scrub_day = -1;
        }
        var tab = kui_ui::div(ui)
            .id_u64(pid)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .h(22.0)
            .px_pad(9.0)
            .rounded_full()
            .bg(if sel { p.card } else { kgpui::transparent_black() })
            .hover_bg(if sel { p.card } else { p.hover })
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, period_label(ui, prds[pi])).text_size(11.5).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap());
        if sel { tab = tab.border_1().border_color(p.line); }
        period_pills = period_pills.child(tab);
    }

    var head_right = kui_ui::div(ui).flex_row().items_center().gap(6.0).child(period_pills);
    if !narrow {
        let sim_b, sim_h = kui::pro_btn_icon(ui, str(st.id_str, "-sim-run"), kui::ProIcon.Bolt, "+€0.42", kui::ProBtnStyle.Ghost, 26.0);
        if sim_h { st.live_runs += 1; }
        head_right = head_right.child(sim_b);
    }
    if !st.panel_open {
        let op_b, op_h = kui::pro_icon_btn(ui, str(st.id_str, "-op-insp"), kui::ProIcon.SidebarRight, kui::tr(ui, "Open details", "打开详情"), 26.0, false);
        if op_h { st.panel_open = true; }
        head_right = head_right.child(op_b);
    }

    let header = kui_ui::div(ui)
        .h(48.0)
        .pl(20.0)
        .pr(14.0)
        .flex_none()
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Usage", "用量统计")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, "November").text_size(13.0).text_color(p.faint)),
        )
        .child(head_right);

    // Spend Card
    let spent_heading: u8[>..] = match st.period {
        SevenDays => str(kui::tr(ui, "Spent in last 7 days", "近 7 天累计支出")),
        ThirtyDays => str(kui::tr(ui, "Spent in last 30 days", "近 30 天累计支出")),
        BillingCycle => str(kui::tr(ui, "Spent in", "本月支出 ·"), " November"),
    };

    var spend_top_row = kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui, spent_heading).text_size(12.0).font_medium().text_color(p.muted));
    if st.scrub_day >= 0 && st.scrub_day < day_count {
        let di = start_day + st.scrub_day;
        let sc_txt: u8[>..] = str(
            "Nov ", di + 1, " · ", fmt_eur_cents(all_days[di]), " (",
            fmt_eur_cents((cumul[st.scrub_day] * 100.0 + 0.5) as i64), " ", kui::tr(ui, "so far", "累计"), ")"
        );
        spend_top_row = spend_top_row.child(
            kui_ui::div(ui).px_pad(7.0).py_pad(1.0).rounded(5.0).bg(p.chip)
                .child(kui_ui::text_el(ui, sc_txt).text_size(11.5).text_color(p.ink)),
        );
    }

    // Editable budget cap button / inline preset picker
    let edit_b_id = kui_ui::eid_index(base, 30);
    if ui.was_clicked(edit_b_id) {
        st.editing_budget = !st.editing_budget;
    }

    var budget_ctrl = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if st.editing_budget {
        let tier_lbls: (const u8[:])[4] = ["€350", "€500", "€750", kui::tr(ui, "Off", "关闭")];
        for ti in 0..4 {
            let tid = kui_ui::eid_index(base, 32 + ti);
            let act = st.budget_tier == ti;
            if ui.was_clicked(tid) {
                st.budget_tier = ti;
                st.editing_budget = false;
            }
            budget_ctrl = budget_ctrl.child(
                kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Button).tab_index(0).h(24.0).px_pad(7.0).rounded(6.0)
                    .bg(if act { p.primary } else { p.chip }).hover_bg(if act { p.primary } else { p.chip_hover })
                    .flex_row().items_center().cursor_pointer()
                    .child(kui_ui::text_el(ui, tier_lbls[ti]).text_size(11.5).font_medium().text_color(if act { p.on_primary } else { p.ink }).whitespace_nowrap()),
            );
        }
    } else {
        let cap_lbl: u8[>..] = if has_budget {
            str(kui::tr(ui, "of", "/ 预算"), " ", fmt_eur_whole(active_budget_whole), " · ", budget_pct, "%")
        } else {
            str(kui::tr(ui, "Set budget cap", "设置预算上限"))
        };
        budget_ctrl = budget_ctrl.child(
            kui_ui::div(ui).id_u64(edit_b_id).role(kgpui::Role.Button).tab_index(0).px_pad(5.0).py_pad(1.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                .child(kui_ui::text_el(ui, cap_lbl).text_size(13.0).text_color(p.muted)),
        );
    }

    let big_val = fmt_eur_cents(spent_cents);
    var big_row = kui_ui::div(ui).pt(2.0).flex_row().flex_wrap().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, big_val).text_size(28.0).line_height(34.0).font_medium().text_color(p.ink))
        .child(budget_ctrl);
    if st.live_runs > 0 {
        let added_s = fmt_eur_cents(st.live_runs * 42);
        let flash_s: u8[>..] = str("+", added_s);
        big_row = big_row.child(
            kui_ui::div(ui).px_pad(8.0).py_pad(2.0).rounded(6.0).bg(p.accent_soft).flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, flash_s).text_size(12.0).font_medium().text_color(p.blue))
                .child(kui_ui::text_el(ui, "· Ingest pipeline").text_size(12.0).text_color(p.blue)),
        );
    }

    let end_date: const u8[:] = if is_7d { kui::tr(ui, "end of week", "本周末") } else { "Nov 30" };
    let proj_s = fmt_eur_whole(proj_whole);
    let pace_line = if is_over {
        let warn_txt: u8[>..] = str(
            kui::tr(ui, "Passes", "按当前增速将于"), " ", fmt_eur_whole(active_budget_whole), " ",
            kui::tr(ui, "around", "前后突破预算 ·"), " Nov ", over_day, " (", proj_s, " ",
            kui::tr(ui, "by", "预计"), " ", end_date, ")"
        );
        kui_ui::div(ui).flex_row().items_center().gap(6.0)
            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 13.0, p.amber_ink))
            .child(kui_ui::text_el(ui, warn_txt).text_size(13.0).text_color(p.amber_ink))
    } else {
        let ok_txt: u8[>..] = str(kui::tr(ui, "On track for", "按当前节奏预计月底达"), " ", proj_s, " ", kui::tr(ui, "by", "·"), " ", end_date);
        kui_ui::div(ui).child(kui_ui::text_el(ui, ok_txt).text_size(13.0).text_color(p.muted))
    };

    var spend_head = kui_ui::div(ui).px_pad(16.0).flex_col().gap(4.0)
        .child(spend_top_row)
        .child(big_row)
        .child(pace_line);
    if has_budget {
        let bratio = kui_ui::clamp01(spent_eur / active_budget_eur);
        spend_head = spend_head.child(kui_ui::div(ui).pt(4.0).child(kui::pro_spring_bar(ui, bratio, if is_over { p.amber } else { p.blue }, 6.0)));
    }

    // Chart canvas + budget label + interactive scrubber hit columns
    let chart_w = max(240.0, min(640.0, page_w - 64.0));
    let chart_h: f32 = 122.0;
    let max_val = max(10.0, max(active_budget_eur, max(proj_eur, spent_eur))) * 1.12;
    let chart_el = draw_cumulative_chart(ui, chart_w, chart_h, cumul, day_count, total_slots, active_budget_eur, proj_eur, max_val, is_over, st.scrub_day, p);

    var hit_row = kui_ui::div(ui).absolute().inset_0().flex_row();
    for k in 0..day_count {
        let hid = kui_ui::eid_index(base, 80 + k);
        if ui.was_clicked(hid) {
            if st.scrub_day == k { st.scrub_day = -1; }
            else { st.scrub_day = k; }
        }
        hit_row = hit_row.child(kui_ui::div(ui).id_u64(hid).flex_1().h_full().cursor_pointer());
    }

    var chart_wrap = kui_ui::div(ui).relative().w(chart_w).h(chart_h).child(chart_el).child(hit_row);
    if has_budget {
        let bf = kui_ui::clamp01(active_budget_eur / max_val);
        let line_y = (chart_h - 4.0) - bf * (chart_h - 24.0);
        let tag_y = max(0.0, line_y - 16.0);
        let btag: u8[>..] = str(kui::tr(ui, "Budget", "预算"), " ", fmt_eur_whole(active_budget_whole));
        chart_wrap = chart_wrap.child(
            kui_ui::div(ui).absolute().right(2.0).top(tag_y)
                .child(kui_ui::text_el(ui, btag).text_size(11.0).text_color(p.faint)),
        );
    }

    let ticks: (const u8[:])[5] = if is_7d {
        ["Nov 13", "Nov 14", "Nov 16", "Nov 18", "Nov 19"]
    } else {
        ["Nov 1", "Nov 8", "Nov 15", "Nov 23", "Nov 30"]
    };
    var ticks_row = kui_ui::div(ui).w(chart_w).flex_row().items_center().justify_between();
    for ti in 0..5 {
        ticks_row = ticks_row.child(kui_ui::text_el(ui, ticks[ti]).text_size(11.0).text_color(p.faint));
    }

    // 4-cell KPI footer
    let s_tasks: i64 = max(1.0, 186.0 * scale) as i64;
    let s_runs: i64 = max(1.0, (1284 + st.live_runs) * scale) as i64;
    let s_ktok: i64 = ((48200 + st.live_runs * 38) * scale) as i64;
    let per_task_cents: i64 = spent_cents / s_tasks;

    let k0 = fmt_int_comma(s_tasks);
    let k1 = fmt_int_comma(s_runs);
    let k2 = fmt_eur_cents(per_task_cents);
    let k3 = fmt_tokens_m(s_ktok);

    let kpi_footer = if narrow {
        kui_ui::div(ui).border_t_1().border_color(p.line).flex_col()
            .child(
                kui_ui::div(ui).flex_row().border_b_1().border_color(p.line)
                    .child(render_kpi_cell(ui, kui::tr(ui, "Tasks", "任务数"), k0, false, p))
                    .child(render_kpi_cell(ui, kui::tr(ui, "Runs", "运行次数"), k1, true, p)),
            )
            .child(
                kui_ui::div(ui).flex_row()
                    .child(render_kpi_cell(ui, kui::tr(ui, "Per task", "单任务均价"), k2, false, p))
                    .child(render_kpi_cell(ui, kui::tr(ui, "Tokens", "词元消耗"), k3, true, p)),
            )
    } else {
        kui_ui::div(ui).border_t_1().border_color(p.line).flex_row()
            .child(render_kpi_cell(ui, kui::tr(ui, "Tasks", "任务数"), k0, false, p))
            .child(render_kpi_cell(ui, kui::tr(ui, "Runs", "运行次数"), k1, true, p))
            .child(render_kpi_cell(ui, kui::tr(ui, "Per task", "单任务均价"), k2, true, p))
            .child(render_kpi_cell(ui, kui::tr(ui, "Tokens", "词元消耗"), k3, true, p))
    };

    let spend_card = kui_ui::div(ui)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .pt(16.0)
        .overflow_hidden()
        .flex_col()
        .gap(14.0)
        .child(spend_head)
        .child(kui_ui::div(ui).px_pad(16.0).flex_col().gap(4.0).child(chart_wrap).child(ticks_row))
        .child(kpi_footer);

    // Where it went breakdown section
    let vp_id = kui_ui::eid_index(base, 140);
    let vm_id = kui_ui::eid_index(base, 141);
    if ui.was_clicked(vp_id) {
        st.view = UsageBreakdownView.Projects;
        st.selected_idx = 0;
        st.panel_scrub_day = -1;
    }
    if ui.was_clicked(vm_id) {
        st.view = UsageBreakdownView.Models;
        st.selected_idx = 0;
        st.panel_scrub_day = -1;
    }
    let proj_act = match st.view { Projects => true, _ => false };

    var vp_el = kui_ui::div(ui).id_u64(vp_id).role(kgpui::Role.Tab).tab_index(0).h(24.0).px_pad(10.0).rounded(6.0)
        .bg(if proj_act { p.card } else { kgpui::transparent_black() }).hover_bg(if proj_act { p.card } else { p.hover })
        .flex_row().items_center().cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Projects", "按项目")).text_size(12.0).font_medium().text_color(if proj_act { p.ink } else { p.muted }).whitespace_nowrap());
    if proj_act { vp_el = vp_el.border_1().border_color(p.line); }

    var vm_el = kui_ui::div(ui).id_u64(vm_id).role(kgpui::Role.Tab).tab_index(0).h(24.0).px_pad(10.0).rounded(6.0)
        .bg(if !proj_act { p.card } else { kgpui::transparent_black() }).hover_bg(if !proj_act { p.card } else { p.hover })
        .flex_row().items_center().cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Models", "按模型")).text_size(12.0).font_medium().text_color(if !proj_act { p.ink } else { p.muted }).whitespace_nowrap());
    if !proj_act { vm_el = vm_el.border_1().border_color(p.line); }

    var grp_tot_cents: i64 = 0;
    var grp_max_cents: i64 = 100;
    for gi in 0..4 {
        let g = if proj_act { project_item(gi) } else { model_item(gi) };
        let ex: i64 = if gi == 0 { st.live_runs * 42 } else { 0 };
        let amt = ((g.amount_cents + ex) * scale) as i64;
        grp_tot_cents += amt;
        if amt > grp_max_cents { grp_max_cents = amt; }
    }

    var list_card = kui_ui::div(ui).p(4.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col();
    for gi in 0..4 {
        let g = if proj_act { project_item(gi) } else { model_item(gi) };
        let ex: i64 = if gi == 0 { st.live_runs * 42 } else { 0 };
        let amt = ((g.amount_cents + ex) * scale) as i64;
        let spct: i64 = if grp_tot_cents > 0 { (amt * 100 + grp_tot_cents / 2) / grp_tot_cents } else { 0 };
        let bfrac = max(0.03, min(1.0, (amt as f32) / grp_max_cents));
        let tc = tone_color(g.tone, p);
        let is_cur = st.selected_idx == gi;
        let rid = kui_ui::eid_index(base, 160 + gi);
        if ui.was_clicked(rid) {
            st.selected_idx = gi;
            st.panel_scrub_day = -1;
            st.panel_open = true;
        }
        let lead = if g.has_provider {
            kui::pro_app_tile(ui, g.provider_app, 20.0)
        } else {
            kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(tc)
        };
        let amt_txt = fmt_eur_cents(amt);
        let pct_txt: u8[>..] = str(spct, "%");
        let chg_txt = fmt_change_pct(g.change_pct);

        var row_btn = kui_ui::div(ui)
            .id_u64(rid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .min_h(44.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(if is_cur { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer()
            .child(lead)
            .child(kui_ui::text_el(ui, g.name).w(if narrow { 112.0 } else { 140.0 }).flex_none().text_size(13.0).text_color(p.ink).truncate());

        if !narrow {
            row_btn = row_btn.child(kui_ui::div(ui).flex_1().min_w(36.0).child(kui::pro_spring_bar(ui, bfrac, tc, 6.0)));
        } else {
            row_btn = row_btn.child(kui_ui::div(ui).flex_1().min_w_0());
        }
        row_btn = row_btn.child(kui_ui::div(ui).w(68.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, amt_txt).text_size(13.0).text_color(p.ink).whitespace_nowrap()));
        if !narrow {
            row_btn = row_btn.child(kui_ui::div(ui).w(34.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, pct_txt).text_size(12.0).text_color(p.faint).whitespace_nowrap()));
        }
        row_btn = row_btn
            .child(kui_ui::div(ui).w(46.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, chg_txt).text_size(12.0).text_color(if g.change_pct > 0 { p.amber_ink } else { p.muted }).whitespace_nowrap()))
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.faint));

        var wrap_row = kui_ui::div(ui).child(row_btn);
        if gi > 0 { wrap_row = wrap_row.border_t_1().border_color(p.line_soft); }
        list_card = list_card.child(wrap_row);
    }

    let brk_section = kui_ui::div(ui)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between().gap(12.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Where it went", "费用流向")).text_size(12.0).font_medium().text_color(p.muted))
                .child(kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0).child(vp_el).child(vm_el)),
        )
        .child(list_card);

    // Worth a look notes section
    var notes_card = kui_ui::div(ui).px_pad(12.0).py_pad(2.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col();
    for ni in 0..3 {
        let note = note_item(ni);
        let is_spike = match note.kind { Spike => true, _ => false };
        let is_warn = match note.kind { Spike => true, Jump => true, _ => false };
        let tile_bg = if is_spike { p.amber_soft } else { p.chip };
        let tile_fg = if is_spike { p.amber_ink } else { p.muted };
        let glyph = match note.kind {
            Spike => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, tile_fg),
            Jump => kui::pro_svg(ui, SVG_TREND_UP, 14.0, 24.0, tile_fg),
            Budget => kui::pro_icon(ui, kui::ProIcon.UsageChart, 14.0, tile_fg),
        };
        let open_b, open_h = kui::pro_btn(ui, str(st.id_str, "-note-", ni), kui::tr(ui, "Open", "查看"), kui::ProBtnStyle.Secondary, 26.0);
        if open_h {
            st.view = UsageBreakdownView.Projects;
            st.selected_idx = note.target_idx;
            st.panel_scrub_day = -1;
            st.panel_open = true;
        }
        var nrow = kui_ui::div(ui)
            .min_h(56.0)
            .py_pad(8.0)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(tile_bg).flex_row().items_center().justify_center().child(glyph))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, note.text).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, note.detail).text_size(12.0).line_height(16.0).text_color(p.muted).truncate()),
            )
            .child(
                kui_ui::div(ui).px_pad(6.0).h(18.0).flex_none().rounded(4.0).bg(if is_warn { p.amber_soft } else { p.chip }).flex_row().items_center()
                    .child(kui_ui::text_el(ui, note.badge).text_size(11.0).font_medium().text_color(if is_warn { p.amber_ink } else { p.muted }).whitespace_nowrap()),
            )
            .child(open_b);
        if ni > 0 { nrow = nrow.border_t_1().border_color(p.line_soft); }
        notes_card = notes_card.child(nrow);
    }

    let notes_section = kui_ui::div(ui)
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Worth a look", "值得关注")).text_size(12.0).font_medium().text_color(p.muted))
        .child(notes_card);

    let page_pad: f32 = if narrow { 16.0 } else { 24.0 };
    let page = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h_full()
        .min_h(520.0)
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "usage-scroll"))
                .flex_1()
                .min_h_0()
                .overflow_y_scroll()
                .flex_col()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .w_full()
                        .max_w(720.0)
                        .px_pad(page_pad)
                        .pt(page_pad)
                        .pb(48.0)
                        .flex_col()
                        .gap(if narrow { 24.0 } else { 28.0 })
                        .child(spend_card)
                        .child(brk_section)
                        .child(notes_section),
                ),
        );

    var split = kui_ui::div(ui)
        .size_full()
        .flex_row()
        .overflow_hidden()
        .child(page);
    if show_insp {
        split = split.child(render_inspector_panel(st, ui, base, insp_w, scale, p));
    }

    let nav_items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "对话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "4" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks, badge: "" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "代理"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory, badge: "" },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时"), icon: kui::ProIcon.Calendar, badge: "" },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "动态"), icon: kui::ProIcon.Activity, badge: "" },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限"), icon: kui::ProIcon.Shield, badge: "" },
    ];

    let shell_el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Fieldwork",
        nav_items,
        st.active_nav,
        st.sidebar_open,
        split,
        false,
    );
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-usage:1");
    let sid2 = kui_ui::eid_hash("demo:agent-usage:2");

    var st = new("agent-usage");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v = r1.int_val;
            let pr = v & 3;
            st.period = if pr == 0 { UsagePeriod.SevenDays } else if pr == 1 { UsagePeriod.ThirtyDays } else { UsagePeriod.BillingCycle };
            st.view = if ((v >> 2) & 1) != 0 { UsageBreakdownView.Models } else { UsageBreakdownView.Projects };
            st.selected_idx = (v >> 3) & 3;
            st.budget_tier = (v >> 5) & 3;
            st.editing_budget = ((v >> 7) & 1) != 0;
            let sd = (v >> 8) & 31;
            st.scrub_day = if sd == 31 { -1 } else { sd };
            let psd = (v >> 13) & 31;
            st.panel_scrub_day = if psd == 31 { -1 } else { psd };
            st.panel_open = ((v >> 18) & 1) != 0;
            st.active_nav = (v >> 19) & 15;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.live_runs = r2.int_val;
        }
    }

    let out = st.render(ui);

    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        let pr: i64 = match st.period { SevenDays => 0, ThirtyDays => 1, BillingCycle => 2 };
        let vw: i64 = match st.view { Models => 1, _ => 0 };
        let sd: i64 = if st.scrub_day < 0 { 31 } else { st.scrub_day & 31 };
        let psd: i64 = if st.panel_scrub_day < 0 { 31 } else { st.panel_scrub_day & 31 };
        w1.int_val = pr
            | (vw << 2)
            | ((st.selected_idx & 3) << 3)
            | ((st.budget_tier & 3) << 5)
            | ((if st.editing_budget { 1 } else { 0 }) << 7)
            | (sd << 8)
            | (psd << 13)
            | ((if st.panel_open { 1 } else { 0 }) << 18)
            | ((st.active_nav & 15) << 19);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = st.live_runs;
    }

    out
}
