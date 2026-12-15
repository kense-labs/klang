// Comprehensive layout, motion, interaction, keyboard, and session-isolation tests for `ai-chat-revenue`.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.ai_chat_revenue;

fn draw_screen(
    s: kui_ai_chat_revenue::AiChatRevenueScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn draw_demo(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_ai_chat_revenue::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

// 1. Exact Rust unit test parity (`ai_chat_revenue.rs:5027-5104`) + formatters + builders
fn test_domain_series_focus_responder_and_formatters() {
    let turns = kui_ai_chat_revenue::sample_revenue_turns();
    assert(turns.len == 2);
    assert(turns[0].is_user && turns[0].text[..] == "How did revenue develop last quarter?");
    assert(!turns[1].is_user);
    assert(turns[1].kpis.len == 3);
    assert(turns[1].kpis[0].value[..] == "$1.24M");
    assert(turns[1].chart.kind == kui_ai_chat_revenue::RevenueChartKind.Trend);
    assert(turns[1].chart.labels.len == 13);
    assert(turns[1].chart.has_mark && turns[1].chart.mark == 8);
    assert(turns[1].chart.labels[8][..] == "W35");
    assert(abs(turns[1].chart.current[8] - 134.0) < 0.0001);
    assert(abs(turns[1].chart.previous[8] - 84.0) < 0.0001);
    assert(turns[1].sources.len == 2);
    assert(turns[1].next.len == 3);

    let lbl, detail = kui_ai_chat_revenue::compute_trend_focus(
        turns[1].chart.labels,
        turns[1].chart.current,
        turns[1].chart.previous,
        5,
        7,
    );
    assert(lbl[..] == "W32 – W34");
    assert(detail[..] == "$284K · +18.3% on last year");

    // Formatters parity
    assert(kui_ai_chat_revenue::format_k_dollars(1240.0)[..] == "$1.24M");
    assert(kui_ai_chat_revenue::format_k_dollars(284.0)[..] == "$284K");
    assert(kui_ai_chat_revenue::format_k_dollars_comma(134.0)[..] == "$134,000");
    assert(kui_ai_chat_revenue::format_dollars_comma(1240000.0)[..] == "$1,240,000");
    assert(kui_ai_chat_revenue::format_dollars_compact(682000.0)[..] == "$682K");
    assert(kui_ai_chat_revenue::format_dollars_compact(1240000.0)[..] == "$1.24M");
    assert(kui_ai_chat_revenue::format_dollars_axis(1000000.0)[..] == "$1.0M");
    assert(kui_ai_chat_revenue::format_dollars_axis(700000.0)[..] == "$700K");

    // Domain responder: Split, Forecast, W35, and Focused slice
    let split_turn = kui_ai_chat_revenue::build_revenue_answer("Split it by region", kui_ai_chat_revenue::RevenueChartFocus {}, turns);
    assert(split_turn.chart.kind == kui_ai_chat_revenue::RevenueChartKind.Split);
    assert(split_turn.chart.groups.len == 4 && split_turn.chart.alt_groups.len == 3);
    assert(abs(split_turn.chart.groups[0].total() - 682000.0) < 0.1);
    assert(abs(split_turn.chart.groups[1].total() - 348000.0) < 0.1);
    assert(abs(split_turn.chart.alt_groups[0].total() - 670000.0) < 0.1);
    assert(split_turn.next.len == 2);

    let fc_turn = kui_ai_chat_revenue::build_revenue_answer("Forecast Q4", kui_ai_chat_revenue::RevenueChartFocus {}, turns);
    assert(fc_turn.chart.kind == kui_ai_chat_revenue::RevenueChartKind.Forecast);
    assert(fc_turn.chart.labels.len == 13 && fc_turn.chart.has_target && abs(fc_turn.chart.target - 115.0) < 0.1);
    assert(fc_turn.next.len == 2);

    let w35_turn = kui_ai_chat_revenue::build_revenue_answer("Why did week 35 jump?", kui_ai_chat_revenue::RevenueChartFocus {}, turns);
    assert(w35_turn.chart.kind == kui_ai_chat_revenue::RevenueChartKind.Split);
    assert(w35_turn.chart.groups.len == 3 && w35_turn.chart.alt_groups.len == 0);
    assert(abs(w35_turn.chart.groups[0].total() - 52000.0) < 0.1);

    let foc = kui_ai_chat_revenue::RevenueChartFocus {
        valid: true,
        turn_id: kui_ai_chat_revenue::buf24("a-1"),
        from: 5,
        to: 7,
        label: lbl,
        detail: detail,
    };
    let focused = kui_ai_chat_revenue::build_revenue_answer("What drove these weeks?", foc, turns);
    assert(kui::contains_ci(focused.text, "W32 – W34"));
    assert(focused.kpis[0].value[..] == "W32 – W34");
    assert(focused.next.len == 2);

    // Builders & ask guards
    var s = kui_ai_chat_revenue::new("rev-unit")
        .with_standalone(true)
        .with_loading(true);
    assert(s.standalone && s.loading);
    assert(!s.ask("Forecast Q4", kui_ai_chat_revenue::RevenueChartFocus {}, true));
    s.set_loading(false);
    assert(!s.ask("   ", kui_ai_chat_revenue::RevenueChartFocus {}, true));
    assert(s.ask("Forecast Q4", kui_ai_chat_revenue::RevenueChartFocus {}, true));
    assert(s.turns.len == 4 && s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.Ask);
}

// 2. Desktop collapsed 48px Inset rail (no top header bar), flush-left output alignment, vertical gradient area fill, and mobile 390x760 layout
fn test_desktop_and_mobile_layout_parity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);

    var s = kui_ai_chat_revenue::new("ai-chat-revenue");
    assert(s.shell.layout == kui::AppShellLayout.Inset);
    assert(s.shell.sidebar_collapsed);
    assert(!s.shell.panel_open);

    let base = kui_ui::eid_hash("ai-chat-revenue");
    let shell_base = kui_ai_chat_revenue::key(base, "shell");
    let tk1 = kui_ai_chat_revenue::turn_key(base, 1);

    // Desktop 1280x760
    draw_screen(s, ui, dl, 1280.0, 760.0);
    draw_screen(s, ui, dl, 1280.0, 760.0);

    // 48px collapsed left icon rail, NO flat top header bar
    let side_b = ui.bounds_of(kui_ui::eid_child(shell_base, "side-pane"));
    assert(abs(side_b.size.width - 48.0) < 0.5);
    let flat_bar_b = ui.bounds_of(kui_ui::eid_child(shell_base, "flat-top-bar"));
    assert(flat_bar_b.size.height <= 0.1);

    // Flush-left desktop output offset under 16px 3x3 pixel mark + 12px gap (28px)
    let mark_b = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "mark"));
    let prose_b = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "prose"));
    let kpis_b = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "kpis"));
    let trend_b = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "trend-card"));
    assert(abs(mark_b.size.width - 16.0) < 0.5);
    assert(abs(prose_b.origin.x - (mark_b.origin.x + 28.0)) < 0.5);
    assert(abs(kpis_b.origin.x - mark_b.origin.x) < 0.5);
    assert(abs(trend_b.origin.x - mark_b.origin.x) < 0.5);
    assert(abs(kpis_b.size.width - 760.0) < 1.0);

    // Trend chart plot is 152px tall and renders vertical gradient area fill triangles
    let plot_b = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "trend-plot"));
    assert(abs(plot_b.size.height - 152.0) < 0.5);
    assert(dl.vertices.len > 200);
    var saw_zero_alpha_vert = false;
    var saw_soft_blue_vert = false;
    for v in dl.vertices {
        if v.a < 0.001 { saw_zero_alpha_vert = true; }
        if v.a > 0.08 && v.a < 0.30 && v.b > 0.7 { saw_soft_blue_vert = true; }
    }
    assert(saw_zero_alpha_vert && saw_soft_blue_vert);

    // Desktop shows Weekly/Monthly pill and W35 tooltip
    assert(kui_ui::drawlist_has_text(dl, "Weekly") && kui_ui::drawlist_has_text(dl, "Monthly"));
    assert(kui_ui::drawlist_has_text(dl, "$134,000") && kui_ui::drawlist_has_text(dl, "$84,000"));
    assert(kui_ui::drawlist_has_text(dl, "Request approval"));

    // Mobile 390x760 responsive layout
    s.open_artifact(kui_ai_chat_revenue::RevenueArtifactKind.StripeLedger);
    draw_screen(s, ui, dl, 390.0, 760.0);
    draw_screen(s, ui, dl, 390.0, 760.0);

    // Sidebar collapses to floating mobile button; work panel hidden on <860px; pixel mark & Weekly/Monthly pill hidden
    let mob_btn_b = ui.bounds_of(kui_ui::eid_child(shell_base, "mobile-open"));
    assert(mob_btn_b.size.width >= 26.0);
    assert(!kui_ui::drawlist_has_text(dl, "Verified source snapshot"));
    assert(!kui_ui::drawlist_has_text(dl, "Monthly"));
    assert(!kui_ui::drawlist_has_text(dl, "Request approval"));

    // Mobile stacks 3 KPI cards as 1 full-width + 2 half-width
    let k0 = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "kpi-0"));
    let k1 = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "kpi-1"));
    let k2 = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "kpi-2"));
    assert(k0.size.width > 300.0);
    assert(k1.origin.y > k0.origin.y + 40.0);
    assert(abs(k1.origin.y - k2.origin.y) < 1.0);
    assert(k2.origin.x > k1.origin.x + 100.0);
    assert(k2.origin.x + k2.size.width <= 390.0);

    // Composer fits cleanly within 390px viewport
    let comp_b = ui.bounds_of(kui_ai_chat_revenue::key(base, "rva-comp-card"));
    assert(comp_b.size.width > 300.0 && comp_b.origin.x + comp_b.size.width <= 390.0);
}

// 3. Hover crosshair, Weekly/Monthly toggle, week-range brush drag & inline ask submit
fn test_hover_period_toggle_and_week_range_brush() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);

    var s = kui_ai_chat_revenue::new("ai-chat-revenue");
    let base = kui_ui::eid_hash("ai-chat-revenue");
    let tk1 = kui_ai_chat_revenue::turn_key(base, 1);

    draw_screen(s, ui, dl);
    draw_screen(s, ui, dl);

    // Hover W29 (index 2) -> dynamic readout updates to W29 ($84,000 / $73,000) and tooltip flips right
    let plot_b = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "trend-plot"));
    let x_w29 = plot_b.origin.x + plot_b.size.width * (2.0 / 12.0);
    let y_mid = plot_b.origin.y + plot_b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x_w29, y: y_mid, .. }, "");
    draw_screen(s, ui, dl);
    assert(s.has_hover && s.hover_turn_idx == 1 && s.hover_point == 2);
    assert(kui_ui::drawlist_has_text(dl, "W29") && kui_ui::drawlist_has_text(dl, "$84,000") && kui_ui::drawlist_has_text(dl, "$73,000"));
    let tip_right = ui.bounds_of(kui_ai_chat_revenue::key(tk1, "tr-tip"));
    assert(tip_right.origin.x > x_w29);

    // Switch to Monthly -> aggregates Jul / Aug / Sep, disables brush drag
    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk1, "per-monthly")));
    draw_screen(s, ui, dl);
    assert(s.period == kui_ai_chat_revenue::RevenueChartPeriod.Monthly);
    assert(kui_ui::drawlist_has_text(dl, "$600K") && kui_ui::drawlist_has_text(dl, "Jul") && kui_ui::drawlist_has_text(dl, "Sep"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, button: 1, x: x_w29, y: y_mid, .. }, "");
    draw_screen(s, ui, dl);
    assert(!s.dragging_pick);

    // Switch back to Weekly
    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk1, "per-weekly")));
    draw_screen(s, ui, dl);
    assert(s.period == kui_ai_chat_revenue::RevenueChartPeriod.Weekly);

    // Click-drag brush W32 (idx 5) -> W34 (idx 7) -> MouseUp opens inline pick ask box
    let x_w32 = plot_b.origin.x + plot_b.size.width * (5.0 / 12.0);
    let x_w34 = plot_b.origin.x + plot_b.size.width * (7.0 / 12.0);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, button: 1, x: x_w32, y: y_mid, .. }, "");
    draw_screen(s, ui, dl);
    assert(s.dragging_pick && s.active_pick.active && s.active_pick.from == 5 && s.active_pick.to == 5);

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x_w34, y: y_mid, .. }, "");
    draw_screen(s, ui, dl);
    assert(s.dragging_pick && s.active_pick.from == 5 && s.active_pick.to == 7 && !s.active_pick.ask_open);

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, button: 1, x: x_w34, y: y_mid, .. }, "");
    draw_screen(s, ui, dl);
    assert(!s.dragging_pick && s.active_pick.ask_open);
    assert(s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.SelectRange);
    assert(s.last_event.focus.label[..] == "W32 – W34");
    assert(s.last_event.focus.detail[..] == "$284K · +18.3% on last year");
    assert(ui.is_focused(s.pick_editor.id));
    assert(kui_ui::drawlist_has_text(dl, "W32 – W34 · $284K · +18.3% on last year"));

    // Type custom follow-up in pick_editor and press Return -> appends user quote + focused assistant turn
    kui_ui::type_text(ui, "Explain W32-W34 lift");
    draw_screen(s, ui, dl);
    assert(s.pick_editor.value[..] == "Explain W32-W34 lift");
    kui_ui::press_key(ui, "Return");
    draw_screen(s, ui, dl);
    assert(s.turns.len == 4);
    assert(s.turns[2].is_user && s.turns[2].has_quote && s.turns[2].quote[..] == "W32 – W34 · $284K · +18.3% on last year");
    assert(s.turns[2].text[..] == "Explain W32-W34 lift");
    assert(!s.turns[3].is_user && s.turns[3].kpis[0].value[..] == "W32 – W34");
    assert(!s.active_pick.active);
}

// 4. Split & Forecast toggles/interaction, persistent multiline composer, popovers, work panel & clipboard
fn test_split_forecast_composer_popovers_work_panel_and_clipboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    kui_ui::set_test_clock(true, 100.0);

    var s = kui_ai_chat_revenue::new("ai-chat-revenue");
    let base = kui_ui::eid_hash("ai-chat-revenue");
    let tk1 = kui_ai_chat_revenue::turn_key(base, 1);

    draw_screen(s, ui, dl);
    draw_screen(s, ui, dl);

    // Click follow-up chip 0 ("Split it by region") -> appends Split turn
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(tk1, "next"), 0)));
    draw_screen(s, ui, dl);
    draw_screen(s, ui, dl);
    assert(s.turns.len == 4 && s.turns[3].chart.kind == kui_ai_chat_revenue::RevenueChartKind.Split);
    assert(kui_ui::drawlist_has_text(dl, "Q3 revenue by region"));
    assert(kui_ui::drawlist_has_text(dl, "$1,240,000"));
    assert(kui_ui::drawlist_has_text(dl, "+18% since Q3 2025"));
    assert(kui_ui::drawlist_has_text(dl, "North America") && kui_ui::drawlist_has_text(dl, "$670,000"));

    // Toggle Regions -> Plans on Split turn
    let tk3 = kui_ai_chat_revenue::turn_key(base, 3);
    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk3, "sgrp-pln")));
    draw_screen(s, ui, dl);
    assert(s.split_grouping == kui_ai_chat_revenue::RevenueSplitGrouping.ByPlan);
    assert(kui_ui::drawlist_has_text(dl, "Enterprise") && kui_ui::drawlist_has_text(dl, "APAC & LATAM"));

    // Click Split bar 0 (Enterprise) -> opens inline pick ask box with 54% of total
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(tk3, "sbar"), 0)));
    draw_screen(s, ui, dl);
    assert(s.active_pick.active && s.active_pick.is_bar && s.active_pick.ask_open);
    assert(s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.SelectRange);
    assert(s.last_event.focus.label[..] == "Enterprise");
    assert(kui::contains_ci(s.last_event.focus.detail, "54% of total"));
    kui_ui::press_key(ui, "Escape");
    draw_screen(s, ui, dl);
    assert(!s.active_pick.active);

    // Persistent multiline composer: type line 1 + Shift+Return + line 2 -> Return appends Forecast turn
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Forecast Q4");
    kui_ui::press_key(ui, "Return", true, false, false);
    kui_ui::type_text(ui, "with target");
    draw_screen(s, ui, dl);
    assert(kui::contains_ci(s.composer_editor.value, "\n"));
    kui_ui::press_key(ui, "Return");
    draw_screen(s, ui, dl);
    draw_screen(s, ui, dl);
    assert(s.turns.len == 6 && s.turns[5].chart.kind == kui_ai_chat_revenue::RevenueChartKind.Forecast);
    assert(s.composer_editor.value.len == 0);

    // Forecast chart hover readout updates dynamically (Actual W37 vs Forecast W46)
    let tk5 = kui_ai_chat_revenue::turn_key(base, 5);
    let fc_plot_b = ui.bounds_of(kui_ai_chat_revenue::key(tk5, "fc-plot"));
    assert(fc_plot_b.size.width > 100.0);
    let x_w37 = fc_plot_b.origin.x + fc_plot_b.size.width * (1.0 / 12.0);
    let fc_y = fc_plot_b.origin.y + fc_plot_b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x_w37, y: fc_y, .. }, "");
    draw_screen(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "W37 · Actual $102,000"));

    // Popover menus (Add -> ordered attachments, Approval -> FullAutonomy, Model -> Opus 4.7)
    assert(kui_ui::click_id(ui, "ai-chat-revenue:rva-plus-btn"));
    draw_screen(s, ui, dl);
    assert(s.open_menu == kui_ai_chat_revenue::ComposerMenu.Add);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(base, "rva-add"), 1)));
    draw_screen(s, ui, dl);
    assert(s.attachments.len == 1 && s.attachments[0][..] == "HubSpot");
    assert(kui_ui::click_id(ui, "ai-chat-revenue:rva-plus-btn"));
    draw_screen(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(base, "rva-add"), 0)));
    draw_screen(s, ui, dl);
    assert(s.attachments.len == 2 && s.attachments[0][..] == "HubSpot" && s.attachments[1][..] == "Stripe");

    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(base, "rva-approval-btn")));
    draw_screen(s, ui, dl);
    assert(s.open_menu == kui_ai_chat_revenue::ComposerMenu.Approval);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(base, "rva-pol"), 2)));
    draw_screen(s, ui, dl);
    assert(s.approval_mode == kui_ai_chat_revenue::RevenueApprovalMode.FullAutonomy);

    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(base, "rva-model-btn")));
    draw_screen(s, ui, dl);
    assert(s.open_menu == kui_ai_chat_revenue::ComposerMenu.Model);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(base, "rva-mdl"), 2)));
    draw_screen(s, ui, dl);
    assert(s.selected_model == 2);

    // Voice dictation live elapsed timer + Finish populates composer
    assert(kui_ui::click_id(ui, "ai-chat-revenue:rva-mic-btn"));
    draw_screen(s, ui, dl);
    assert(s.recording && kui_ui::drawlist_has_text(dl, "0:00"));
    kui_ui::advance_test_clock(4.0);
    draw_screen(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0:04"));
    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(base, "rva-rec-done")));
    draw_screen(s, ui, dl);
    assert(!s.recording && s.composer_editor.value[..] == "Split Q3 revenue by region");

    // Source pills -> open AppShell inspector panel + switch tabs + Copy CSV clipboard
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ai_chat_revenue::key(tk5, "src"), 1)));
    draw_screen(s, ui, dl);
    assert(s.shell.panel_open && s.has_artifact && s.artifact_kind == kui_ai_chat_revenue::RevenueArtifactKind.HubSpotDeals);
    assert(s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.OpenSource);
    draw_screen(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "HubSpot · Closed deals") && kui_ui::drawlist_has_text(dl, "University Systems EDU"));

    assert(kui_ui::click_id(ui, "ai-chat-revenue:art-copy-csv"));
    draw_screen(s, ui, dl);
    assert(kui::clipboard_read(ui) == kui_ai_chat_revenue::SAMPLE_CSV);

    // Footer Copy Answer, SQL drawer + Copy SQL, Like, Regenerate
    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk5, "act-copy")));
    draw_screen(s, ui, dl);
    assert(kui::clipboard_read(ui) == s.turns[5].text[..]);
    assert(s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.CopyAnswer);

    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk5, "sql-btn")));
    draw_screen(s, ui, dl);
    assert(s.turns[5].sql_expanded && kui_ui::drawlist_has_text(dl, "revenue_forecast_v4"));
    assert(kui_ui::click_id(ui, "ai-chat-revenue:copy-sql:5"));
    draw_screen(s, ui, dl);
    assert(kui::contains_ci(kui::clipboard_read(ui), "revenue_forecast_v4"));

    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk5, "act-like")));
    draw_screen(s, ui, dl);
    assert(s.turns[5].liked && s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.Feedback && s.last_event.liked);

    kui_ui::set_test_clock(false);
}

// 5. Motion (streaming, springs, rolling values, phase) + reduced-motion + keyboard shortcuts
fn test_motion_streaming_reduced_motion_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = false;
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);

    var s = kui_ai_chat_revenue::new("ai-chat-revenue");
    let base = kui_ui::eid_hash("ai-chat-revenue");
    let tk1 = kui_ai_chat_revenue::turn_key(base, 1);

    // Initial boot animation requests redraw during 0.85s curve reveal
    draw_screen(s, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(1.0);
    draw_screen(s, ui, dl);

    // Ask follow-up -> 260ms thinking state -> 890ms progressive streaming -> settled
    assert(s.ask("Forecast Q4", kui_ai_chat_revenue::RevenueChartFocus {}, false));
    draw_screen(s, ui, dl);
    assert(s.turns[3].streaming && ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Reading Stripe and HubSpot…"));
    assert(!kui_ui::drawlist_has_text(dl, "$1.48M"));

    kui_ui::advance_test_clock(0.60);
    draw_screen(s, ui, dl);
    assert(s.turns[3].streaming && ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "▍"));
    assert(!kui_ui::drawlist_has_text(dl, "$1.48M"));

    kui_ui::advance_test_clock(0.70);
    draw_screen(s, ui, dl);
    assert(!s.turns[3].streaming);
    assert(kui_ui::drawlist_has_text(dl, "$1.48M"));

    // Regenerate re-streams (does NOT show copied toast)
    assert(kui_ui::click_id(ui, "ai-chat-revenue:act-regen:3"));
    draw_screen(s, ui, dl);
    assert(s.turns[3].streaming);
    assert(s.last_event.kind == kui_ai_chat_revenue::AiChatRevenueEventKind.Regenerate);
    assert(!kui_ui::drawlist_has_text(dl, "Copied summary"));

    kui_ui::advance_test_clock(1.30);
    draw_screen(s, ui, dl);
    assert(!s.turns[3].streaming);

    // Keyboard shortcuts: Left/Right/Return range selection on latest chart + `/` focuses composer
    ui.clear_focus();
    kui_ui::press_key(ui, "Home");
    draw_screen(s, ui, dl);
    assert(s.keyboard_point == 0 && s.has_hover);
    kui_ui::press_key(ui, "Return");
    draw_screen(s, ui, dl);
    assert(s.active_pick.active && !s.active_pick.ask_open && s.active_pick.from == 0);
    kui_ui::press_key(ui, "Right");
    kui_ui::press_key(ui, "Right");
    draw_screen(s, ui, dl);
    assert(s.active_pick.to == 2);
    kui_ui::press_key(ui, "Return");
    draw_screen(s, ui, dl);
    assert(s.active_pick.ask_open && ui.is_focused(s.pick_editor.id));
    kui_ui::press_key(ui, "Escape");
    draw_screen(s, ui, dl);
    assert(!s.active_pick.active);

    kui_ui::press_key(ui, "/");
    draw_screen(s, ui, dl);
    assert(ui.is_focused(s.composer_editor.id));

    // Toggle Weekly -> Monthly triggers spring + rolling animations; reduced_motion snaps immediately
    ui.clear_focus();
    assert(kui_ui::click_eid(ui, kui_ai_chat_revenue::key(tk1, "per-monthly")));
    draw_screen(s, ui, dl);
    assert(ui.needs_redraw);

    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    assert(s.ask("Split it by region", kui_ai_chat_revenue::RevenueChartFocus {}, true));
    draw_screen(s, ui, dl);
    assert(!s.turns[5].streaming);
    kui_ui::set_test_clock(false);
}

// 6. Session isolation across preview_slot 0 & 1 + New chat empty state + Dark/ZH sweep
fn test_session_isolation_empty_starter_and_dark_zh() {
    var ui_a = kui_ui::Ui { preview_slot: 0, .. };
    var ui_b = kui_ui::Ui { preview_slot: 1, .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui_a);
    kui::init(ui_b);

    draw_demo(ui_a, dl_a);
    draw_demo(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_a, "$1.24M"));
    assert(kui_ui::drawlist_has_text(dl_b, "$1.24M"));

    // Mutate slot 0: switch to Monthly and click "New chat" nav item (index 0)
    let base = kui_ui::eid_hash("ai-chat-revenue");
    let shell_base = kui_ai_chat_revenue::key(base, "shell");
    let tk1 = kui_ai_chat_revenue::turn_key(base, 1);
    assert(kui_ui::click_eid(ui_a, kui_ai_chat_revenue::key(tk1, "per-monthly")));
    draw_demo(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "$600K"));

    // Slot 1 remains completely isolated at Weekly $150K!
    draw_demo(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "$150K") && !kui_ui::drawlist_has_text(dl_b, "$600K"));

    // Click "New chat" (nav item 0) in slot 0 -> transitions to empty starter state
    assert(kui_ui::click_eid(ui_a, kui_ui::eid_index(shell_base, 100)));
    draw_demo(ui_a, dl_a);
    draw_demo(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Ask about revenue, customers or plans"));

    // Click starter chip 1 ("Split it by region") -> recovers into thread
    assert(kui_ui::click_eid(ui_a, kui_ui::eid_index(kui_ai_chat_revenue::key(base, "starter"), 1)));
    draw_demo(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Q3 revenue by region"));

    // Dark + Chinese sweep on slot 2
    var ui_zh = kui_ui::Ui { preview_slot: 2, .. };
    var dl_zh = kui_ui::DrawList { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui_zh);
    ui_zh.chinese = true;
    draw_demo(ui_zh, dl_zh);
    assert(kui_ui::drawlist_has_text(dl_zh, "周") && kui_ui::drawlist_has_text(dl_zh, "月"));
    assert(kui_ui::drawlist_has_text(dl_zh, "需审批") && kui_ui::drawlist_has_text(dl_zh, "查询与口径"));

    kui::reset_theme();
}

// 7. Floating popover stability (zero thread shift), click-outside dismiss, panel fold/reopen,
//    Forecast drag brush + default empty ask, W35 dynamic $100K axis + part_totals, and loading skeleton
fn test_popover_floating_w35_axis_forecast_brush_panel_fold_and_loading() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);

    var s = kui_ai_chat_revenue::new("ai-chat-revenue");
    let base = kui_ui::eid_hash("ai-chat-revenue");
    let shell_base = kui_ai_chat_revenue::key(base, "shell");
    let comp_id = kui_ai_chat_revenue::key(base, "rva-comp-card");

    draw_screen(s, ui, dl);
    draw_screen(s, ui, dl);

    // Initially NO reopen-panel button until a source sheet has been opened
    let reopen_id = kui_ui::eid_child(shell_base, "reopen-panel");
    assert(ui.bounds_of(reopen_id).size.width <= 0.1);

    // Floating Add popover does not shift composer card Y position, and click-outside dismisses it
    let comp_y_closed = ui.bounds_of(comp_id).origin.y;
    assert(kui_ui::click_id(ui, "ai-chat-revenue:rva-plus-btn"));
    draw_screen(s, ui, dl);
    assert(s.open_menu == kui_ai_chat_revenue::ComposerMenu.Add);
    assert(abs(ui.bounds_of(comp_id).origin.y - comp_y_closed) < 0.5);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, button: 1, x: 120.0, y: 80.0, .. }, "");
    draw_screen(s, ui, dl);
    assert(s.open_menu == kui_ai_chat_revenue::ComposerMenu.None);

    // Open work panel via source, fold it -> reopen button appears -> click reopen -> panel returns
    s.open_artifact(kui_ai_chat_revenue::RevenueArtifactKind.StripeLedger);
    draw_screen(s, ui, dl);
    assert(s.shell.panel_open && kui_ui::drawlist_has_text(dl, "Stripe · Q3 revenue"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    draw_screen(s, ui, dl);
    assert(!s.shell.panel_open);
    assert(ui.bounds_of(reopen_id).size.width >= 26.0);
    assert(kui_ui::click_eid(ui, reopen_id));
    draw_screen(s, ui, dl);
    assert(s.shell.panel_open);

    // W35 jump split chart has dynamic $100K/$50K/$0 Y-axis (not hardcoded $60K) and part_totals footer
    assert(s.ask("Why did week 35 jump?", kui_ai_chat_revenue::RevenueChartFocus {}, true));
    draw_screen(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Week 35 revenue drivers"));
    assert(kui_ui::drawlist_has_text(dl, "$100K") && kui_ui::drawlist_has_text(dl, "$50K"));
    assert(kui_ui::drawlist_has_text(dl, "Renewals") && kui_ui::drawlist_has_text(dl, "Seat expansion"));

    // Forecast drag brush W36..W40 -> "$532K projected", empty submit defaults to "What drove W36 – W40?"
    assert(s.ask("Forecast Q4", kui_ai_chat_revenue::RevenueChartFocus {}, true));
    draw_screen(s, ui, dl);
    draw_screen(s, ui, dl);
    let tk5 = kui_ai_chat_revenue::turn_key(base, 5);
    let fc_plot_b = ui.bounds_of(kui_ai_chat_revenue::key(tk5, "fc-plot"));
    let fc_y = fc_plot_b.origin.y + fc_plot_b.size.height * 0.5;
    let x0 = fc_plot_b.origin.x + 1.0;
    let x4 = fc_plot_b.origin.x + fc_plot_b.size.width * (4.0 / 12.0);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, button: 1, x: x0, y: fc_y, .. }, "");
    draw_screen(s, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x4, y: fc_y, .. }, "");
    draw_screen(s, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, button: 1, x: x4, y: fc_y, .. }, "");
    draw_screen(s, ui, dl);
    assert(s.active_pick.ask_open && s.last_event.focus.label[..] == "W36 – W40");
    assert(s.last_event.focus.detail[..] == "$532K projected");

    // Empty Ask button click -> defaults to "What drove W36 – W40?"
    assert(kui_ui::click_id(ui, "ai-chat-revenue:pick-ask-submit"));
    draw_screen(s, ui, dl);
    assert(s.turns.len == 8 && s.turns[6].text[..] == "What drove W36 – W40?");
    assert(s.turns[6].has_quote && s.turns[6].quote[..] == "W36 – W40 · $532K projected");

    // Loading skeleton renders cleanly
    s.set_loading(true);
    draw_screen(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "How did revenue develop last quarter?"));
    assert(dl.quads.len > 10);
}
