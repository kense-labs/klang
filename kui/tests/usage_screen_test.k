import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_usage;

fn usage_frame(
    s: kui_agent_usage::AgentUsageScreen&,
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

fn test_forecast_reconciliation_and_formatting() {
    let days = kui_agent_usage::default_days();
    assert(days.len == 19);

    // Exact parity with Rust `november_forecast_matches_reference_spend_and_pace`
    let fc = kui_agent_usage::compute_spend_forecast(days, 30, true, 500.0);
    assert(abs(fc.spent_so_far - 270.40) < 0.000001);
    assert((floor(fc.projected_total + 0.5) as i64) == 427);
    assert(fc.has_budget_pct && fc.budget_pct == 54);
    assert(!fc.has_over_budget_day);

    // Lowering budget cap below projected €427 flags exact November crossing day (Nov 25)
    let tight = kui_agent_usage::compute_spend_forecast(days, 30, true, 350.0);
    assert(tight.has_over_budget_day && tight.over_budget_day == 25);

    // Exact multiple crossing (ensures ceil(rem / daily_pace) with zero off-by-one bug)
    let even_days: f64[2] = [10.0, 10.0];
    let exact = kui_agent_usage::compute_spend_forecast(even_days, 10, true, 30.0);
    assert(exact.has_over_budget_day && exact.over_budget_day == 3);

    // Historical crossing scans prior days first (Nov 1 = 18.10, Nov 2 = 30.80 >= 30.0 -> day 2)
    let hist = kui_agent_usage::compute_spend_forecast(days, 30, true, 30.0);
    assert(hist.has_over_budget_day && hist.over_budget_day == 2);

    // Cleared budget (`None`) produces no budget_pct and no over_budget_day
    let no_b = kui_agent_usage::compute_spend_forecast(days, 30, false, 0.0);
    assert(!no_b.has_budget_pct && !no_b.has_over_budget_day);

    // Single-day series forecast
    let one_day: f64[1] = [12.50];
    let one_fc = kui_agent_usage::compute_spend_forecast(one_day, 30, true, 100.0);
    assert(abs(one_fc.spent_so_far - 12.50) < 0.000001);
    assert(abs(one_fc.projected_total - 375.0) < 0.000001);
    assert(one_fc.has_over_budget_day && one_fc.over_budget_day == 8);

    // Project and model breakdowns reconcile exactly to €270.40
    let projects = kui_agent_usage::default_projects();
    let models = kui_agent_usage::default_models();
    assert(projects.len == 4 && models.len == 4);
    var proj_sum: f64 = 0.0;
    for p in projects { proj_sum += p.amount; }
    var mod_sum: f64 = 0.0;
    for m in models { mod_sum += m.amount; }
    assert(abs(proj_sum - 270.40) < 0.000001);
    assert(abs(mod_sum - 270.40) < 0.000001);

    // Change formatting including >= 1000% factor notation
    assert(kui_agent_usage::format_change(23) == "↑23%");
    assert(kui_agent_usage::format_change(-7) == "↓7%");
    assert(kui_agent_usage::format_change(0) == "0%");
    assert(kui_agent_usage::format_change(1000) == "↑11×");
    assert(kui_agent_usage::format_change(1100) == "↑12×");

    // Multi-currency formatting, zero-decimal JPY, >= 1M shorthand, comma grouping, tokens
    assert(kui_agent_usage::format_money(270.40, kui_agent_usage::UsageCurrency.EUR) == "€270.40");
    assert(kui_agent_usage::format_money(0.05, kui_agent_usage::UsageCurrency.EUR) == "€0.05");
    assert(kui_agent_usage::format_money(1250000.0, kui_agent_usage::UsageCurrency.USD) == "$1.25M");
    assert(kui_agent_usage::format_money(42.5, kui_agent_usage::UsageCurrency.GBP) == "£42.50");
    assert(kui_agent_usage::format_money(12345.6, kui_agent_usage::UsageCurrency.JPY) == "¥12,346");
    assert(kui_agent_usage::format_money(88.90, kui_agent_usage::UsageCurrency.CNY) == "¥88.90");
    assert(kui_agent_usage::format_money(99.5, "usd") == "$99.50");
    assert(kui_agent_usage::format_money_whole(1500.0, kui_agent_usage::UsageCurrency.USD) == "$1,500");
    assert(kui_agent_usage::format_money_whole(426.94, kui_agent_usage::UsageCurrency.EUR) == "€427");
    assert(kui_agent_usage::format_int_grouped(0) == "0");
    assert(kui_agent_usage::format_int_grouped(186) == "186");
    assert(kui_agent_usage::format_int_grouped(1284) == "1,284");
    assert(kui_agent_usage::format_int_grouped(1000000) == "1,000,000");
    assert(kui_agent_usage::format_tokens_millions(48200000) == "48.2M");
    assert(kui_agent_usage::format_tokens_millions(38000) == "38.0K");
    assert(kui_agent_usage::format_tokens_millions(512) == "512");
}

fn test_budget_editor_custom_input_clear_and_cancel() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_usage::new("agent-usage");
    let base = kui_ui::eid_hash(s.id_str);
    let edit_btn = kui_agent_usage::key(base, "edit-budget-btn");
    let save_btn = kui_agent_usage::key(base, "save-budget");

    usage_frame(s, ui, dl);
    let b0, has_b0 = s.budget();
    assert(has_b0 && abs(b0 - 500.0) < 0.001);
    assert(kui_ui::drawlist_has_text(dl, "of €500 · 54%"));
    assert(kui_ui::drawlist_has_text(dl, "On track for €427 by Nov 30"));

    // Click cap label -> opens real inline Editor prefilled with "500" and select_all = true
    assert(kui_ui::click_eid(ui, edit_btn));
    usage_frame(s, ui, dl);
    assert(s.editing_budget);
    assert(ui.is_focused(s.budget_editor.id));
    assert(s.budget_editor.value == "500" && s.budget_editor.select_all);

    // Typing "350" replaces selected text, Return commits and flags over-budget warning on Nov 25
    kui_ui::type_text(ui, "350");
    usage_frame(s, ui, dl);
    assert(s.budget_editor.value == "350");
    kui_ui::press_key(ui, "Return");
    usage_frame(s, ui, dl);
    let b1, has_b1 = s.budget();
    assert(!s.editing_budget && has_b1 && abs(b1 - 350.0) < 0.001);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.BudgetChanged);
    assert(s.events[0].has_budget && abs(s.events[0].budget - 350.0) < 0.001);
    assert(kui_ui::drawlist_has_text(dl, "Passes €350 around Nov 25"));

    // Editing and pressing Escape cancels without mutating budget or emitting events
    assert(kui_ui::click_eid(ui, edit_btn));
    usage_frame(s, ui, dl);
    kui_ui::type_text(ui, "999");
    usage_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    usage_frame(s, ui, dl);
    let b2, has_b2 = s.budget();
    assert(!s.editing_budget && has_b2 && abs(b2 - 350.0) < 0.001 && s.events.len == 0);

    // Clearing editor text to empty and clicking "Save" clears budget to None
    assert(kui_ui::click_eid(ui, edit_btn));
    usage_frame(s, ui, dl);
    assert(s.budget_editor.select_all);
    kui_ui::press_key(ui, "Backspace");
    usage_frame(s, ui, dl);
    assert(s.budget_editor.value.len == 0);
    assert(kui_ui::click_eid(ui, save_btn));
    usage_frame(s, ui, dl);
    let _, has_b3 = s.budget();
    assert(!s.editing_budget && !has_b3);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.BudgetChanged && !s.events[0].has_budget);
    assert(kui_ui::drawlist_has_text(dl, "Set budget cap"));

    // Re-setting decimal budget from cleared state via Return
    assert(kui_ui::click_eid(ui, edit_btn));
    usage_frame(s, ui, dl);
    assert(!s.budget_editor.select_all && s.budget_editor.value.len == 0);
    kui_ui::type_text(ui, "480.50");
    usage_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    usage_frame(s, ui, dl);
    let b4, has_b4 = s.budget();
    assert(!s.editing_budget && has_b4 && abs(b4 - 480.50) < 0.001);

    // Zero / invalid number keeps existing budget unchanged without emitting
    assert(kui_ui::click_eid(ui, edit_btn));
    usage_frame(s, ui, dl);
    kui_ui::type_text(ui, "0");
    usage_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    usage_frame(s, ui, dl);
    let b5, has_b5 = s.budget();
    assert(!s.editing_budget && has_b5 && abs(b5 - 480.50) < 0.001 && s.events.len == 0);
}

fn test_live_run_flash_pill_expiry_and_chart_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_usage::new("agent-usage");
    let base = kui_ui::eid_hash(s.id_str);
    let sim_btn = kui_agent_usage::key(base, "sim-live-run");

    // Frame at boot (t = 10.0): mount reveal starting -> requests animation frame
    usage_frame(s, ui, dl);
    assert(ui.needs_redraw);
    let verts_start = dl.vertices.len;

    // Mid-reveal (t = 10.30, elapsed = 0.30s < 0.85s): curve partially revealed, forecast not yet drawn
    kui_ui::advance_test_clock(0.30);
    usage_frame(s, ui, dl);
    let verts_mid = dl.vertices.len;
    assert(verts_mid > verts_start);

    // Advance past 0.85s mount reveal: forecast dashed line + full polyline produce even more geometry
    kui_ui::advance_test_clock(0.65);
    usage_frame(s, ui, dl);
    assert(dl.vertices.len > verts_mid);

    // Click "+€0.42" header button -> calls record_run("Ingest pipeline", 0.42)
    assert(kui_ui::click_eid(ui, sim_btn));
    usage_frame(s, ui, dl);
    assert(s.has_latest_run && abs(s.latest_run.cost - 0.42) < 0.0001);
    assert(s.latest_run.task == "Ingest pipeline");
    assert(s.stats.runs == 1285 && s.stats.tokens == 48238000);
    assert(abs(s.days[18] - 19.82) < 0.0001);
    assert(abs(s.projects[0].amount - 118.82) < 0.0001);
    assert(abs(s.models[0].amount - 143.22) < 0.0001);

    // Advance 0.20s: flash pill fully entered & visible
    kui_ui::advance_test_clock(0.20);
    usage_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "+€0.42"));
    assert(kui_ui::drawlist_has_text(dl, "· Ingest pipeline"));
    assert(kui_ui::drawlist_has_text(dl, "€270.82"));

    // Advance past 3.0s auto-dismiss window: leave animation starts at 0.24s duration, settles by +0.50s
    kui_ui::advance_test_clock(3.05);
    usage_frame(s, ui, dl);
    // Mid-leave frame (+0.08s): still animating out smoothly
    kui_ui::advance_test_clock(0.08);
    usage_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "· Ingest pipeline"));
    // Settle past leave tail (+0.50s): flash pill completely gone!
    kui_ui::advance_test_clock(0.50);
    usage_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "· Ingest pipeline"));

    // Runtime record_run with custom task & cost flashes that specific run (not cumulative text)
    s.record_run("Backfill audit", 1.25);
    usage_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    usage_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "+€1.25"));
    assert(kui_ui::drawlist_has_text(dl, "· Backfill audit"));

    // Single-day dataset renders cleanly with Today's dot (vis_n == 1)
    var single = kui_agent_usage::new("single-day")
        .with_standalone(true)
        .with_days([42.0], 30)
        .with_currency(kui_agent_usage::UsageCurrency.USD);
    usage_frame(single, ui, dl, 720.0, 640.0);
    assert(kui_ui::drawlist_has_text(dl, "$42.00"));
    assert(dl.vertices.len > 0);
}

fn test_breakdown_notes_target_views_period_and_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    let custom_notes: kui_agent_usage::UsageNote[..8] = [
        kui_agent_usage::UsageNote {
            id: "note-opus-spike",
            kind: kui_agent_usage::UsageNoteKind.Spike,
            text: "Claude Opus 5.5 spiked yesterday",
            detail: "Heavy reasoning runs on Nov 18",
            badge: "3×",
            target_view: kui_agent_usage::UsageBreakdownView.Models,
            target_id: "claude-opus",
        },
        kui_agent_usage::UsageNote {
            id: "note-evalkit-jump",
            kind: kui_agent_usage::UsageNoteKind.Jump,
            text: "Evalkit is up 102% on October",
            detail: "Its evals moved to Claude Opus 5.5 on Nov 12",
            badge: "+102%",
            target_view: kui_agent_usage::UsageBreakdownView.Projects,
            target_id: "evalkit",
        },
    ];

    var s = kui_agent_usage::new("agent-usage").with_notes(custom_notes);
    let base = kui_ui::eid_hash(s.id_str);
    usage_frame(s, ui, dl);

    // Default state: Projects view, Northwind selected
    assert(s.view == kui_agent_usage::UsageBreakdownView.Projects);
    assert(s.selected_id == "northwind");
    assert(kui_ui::drawlist_has_text(dl, "Competitor scan"));

    // Scroll main usage page down so "Worth a look" notes are inside the 760px scroll viewport
    s.shell.panel_open = false;
    usage_frame(s, ui, dl);
    kui_ui::wheel_at(ui, 600.0, 420.0, -10.0);
    usage_frame(s, ui, dl);
    assert(ui.state_of(kui_agent_usage::key(base, "usage-scroll")).scroll_y > 0.0);

    // Clicking Models-targeted note switches view -> Models, selects "claude-opus", opens panel
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_usage::key(base, "note-open"), "note-opus-spike")));
    usage_frame(s, ui, dl);
    assert(s.view == kui_agent_usage::UsageBreakdownView.Models);
    assert(s.selected_id == "claude-opus");
    assert(s.shell.panel_open);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.OpenNote && s.events[0].id == "note-opus-spike");
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus 5.5"));

    // Clicking Projects-targeted note switches view -> Projects, selects "evalkit"
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_usage::key(base, "note-open"), "note-evalkit-jump")));
    usage_frame(s, ui, dl);
    assert(s.view == kui_agent_usage::UsageBreakdownView.Projects);
    assert(s.selected_id == "evalkit");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.OpenNote && s.events[0].id == "note-evalkit-jump");
    assert(kui_ui::drawlist_has_text(dl, "Nightly regression suite"));

    // Scroll back up to click breakdown view tab & period pills
    kui_ui::wheel_at(ui, 600.0, 420.0, 12.0);
    usage_frame(s, ui, dl);

    // Switch tab to Models explicitly -> selects first model ("claude-sonnet") and emits Select
    assert(kui_ui::click_eid(ui, kui_agent_usage::key(base, "view-models")));
    usage_frame(s, ui, dl);
    assert(s.view == kui_agent_usage::UsageBreakdownView.Models && s.selected_id == "claude-sonnet");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.Select);
    assert(s.events[0].view == kui_agent_usage::UsageBreakdownView.Models && s.events[0].id == "claude-sonnet");

    // Switch period to 7d -> emits PeriodChanged(SevenDays) & updates labels
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_usage::key(base, "period"), 0)));
    usage_frame(s, ui, dl);
    assert(s.period == kui_agent_usage::UsagePeriod.SevenDays);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.PeriodChanged);
    assert(s.events[0].period == kui_agent_usage::UsagePeriod.SevenDays);
    assert(kui_ui::drawlist_has_text(dl, "Spent in last 7 days"));
    assert(kui_ui::drawlist_has_text(dl, "of 7d"));

    // Click inspector daily bar slot 2 -> scrubs day (Nov 15), clicking again clears
    let pbar2 = kui_ui::eid_index(kui_agent_usage::key(base, "pbar"), 2);
    assert(kui_ui::click_eid(ui, pbar2));
    usage_frame(s, ui, dl);
    assert(s.panel_scrub_day == 2);
    assert(kui_ui::drawlist_has_text(dl, "Nov 15 · €8.60"));
    assert(kui_ui::click_eid(ui, pbar2));
    usage_frame(s, ui, dl);
    assert(s.panel_scrub_day == -1);
}

fn test_keyboard_chart_scrub_hover_and_row_stepping() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_usage::new("agent-usage");
    let base = kui_ui::eid_hash(s.id_str);
    let day_base = kui_agent_usage::key(base, "chart-day");
    usage_frame(s, ui, dl);

    // Hover over day index 4 (Nov 5) previews scrub readout
    assert(kui_ui::hover_eid(ui, kui_ui::eid_index(day_base, 4)));
    usage_frame(s, ui, dl);
    assert(s.hover_scrub_day == 4);
    assert(kui_ui::drawlist_has_text(dl, "Nov 5 · €18.20"));

    // Click day index 9 (Nov 10) pins scrub_day, second click unpins
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(day_base, 9)));
    usage_frame(s, ui, dl);
    assert(s.scrub_day == 9);
    assert(kui_ui::drawlist_has_text(dl, "Nov 10 · €11.00"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(day_base, 9)));
    usage_frame(s, ui, dl);
    assert(s.scrub_day == -1 && s.hover_scrub_day == -1);

    // Keyboard Left / Home / Right / End / Escape chart scrubbing
    kui_ui::press_key(ui, "Left");
    usage_frame(s, ui, dl);
    assert(s.scrub_day == 17);
    assert(kui_ui::drawlist_has_text(dl, "Nov 18 · €28.20"));

    kui_ui::press_key(ui, "Home");
    usage_frame(s, ui, dl);
    assert(s.scrub_day == 0);
    assert(kui_ui::drawlist_has_text(dl, "Nov 1 · €18.10"));

    kui_ui::press_key(ui, "Right");
    usage_frame(s, ui, dl);
    assert(s.scrub_day == 1);

    kui_ui::press_key(ui, "End");
    usage_frame(s, ui, dl);
    assert(s.scrub_day == 18);

    kui_ui::press_key(ui, "Escape");
    usage_frame(s, ui, dl);
    assert(s.scrub_day == -1);

    // Keyboard j / Down / k / Up row stepping reopens inspector & emits Select
    s.shell.panel_open = false;
    usage_frame(s, ui, dl);
    kui_ui::type_text(ui, "j");
    usage_frame(s, ui, dl);
    assert(s.selected_id == "platform" && s.shell.panel_open);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.Select && s.events[0].id == "platform");

    kui_ui::press_key(ui, "Down");
    usage_frame(s, ui, dl);
    assert(s.selected_id == "evalkit");

    kui_ui::type_text(ui, "k");
    usage_frame(s, ui, dl);
    assert(s.selected_id == "platform");

    kui_ui::press_key(ui, "Up");
    usage_frame(s, ui, dl);
    assert(s.selected_id == "northwind");
}

fn test_shell_responsive_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);
    ui.reduced_motion = true;

    var s = kui_agent_usage::new("agent-usage");
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = kui_agent_usage::key(base, "shell");

    // Desktop 1280x760: AppShellPreset::Agent with Usage active (6), Fieldwork, Alex Morgan, Inbox [5], panel 332px
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.active_nav == 6 && !s.shell.side_cards && abs(s.shell.panel_width - 332.0) < 0.1);
    assert(kui_ui::drawlist_has_text(dl, "Fieldwork"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Inbox"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "What cost the most"));

    // Second settled frame under reduced_motion should not schedule infinite animation frames
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    // Clicking sidebar "Tasks" (nav index 2) emits Navigate("Tasks")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 102)));
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.Navigate && s.events[0].id == "Tasks");

    // Mobile 390x760: desktop inspector hidden (< 860), mobile sidebar drawer button shown (< 680), no overflow
    usage_frame(s, ui, dl, 390.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "What cost the most"));
    let mob_btn = kui_ui::eid_child(shell_base, "mobile-open");
    assert(ui.bounds_of(mob_btn).size.width > 20.0);
    let chart_b = ui.bounds_of(kui_agent_usage::key(base, "spend-chart-box"));
    assert(chart_b.size.width > 200.0 && chart_b.origin.x + chart_b.size.width <= 390.5);
    assert(abs(chart_b.size.height - 126.0) < 0.5);

    // Loading state shows skeletons without real dollar figure
    s.set_loading(true);
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "€270.40"));
    assert(kui_ui::drawlist_has_text(dl, "Details"));

    // Empty state shows "Nothing spent yet" + "Start a task" CTA emitting Navigate("Tasks")
    s.set_loading(false);
    s.set_empty(true);
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Nothing spent yet"));
    assert(kui_ui::drawlist_has_text(dl, "Start a task"));
    assert(kui_ui::drawlist_has_text(dl, "Select a project or model once spend begins."));
    assert(kui_ui::click_eid(ui, kui_agent_usage::key(base, "empty-start-task")));
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_usage::AgentUsageEventKind.Navigate && s.events[0].id == "Tasks");

    // Restore populated state, fold & reopen desktop inspector panel via AppShell controls
    s.set_empty(false);
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.shell.panel_open);
    assert(!kui_ui::drawlist_has_text(dl, "What cost the most"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "reopen-panel")));
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "What cost the most"));

    // Dark mode + Chinese localization parity check
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    usage_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "用量统计"));
    assert(kui_ui::drawlist_has_text(dl, "费用流向"));
    assert(kui_ui::drawlist_has_text(dl, "值得关注"));
    assert(kui_ui::drawlist_has_text(dl, "最高消耗任务"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);
    ui.chinese = false;

    // Session-isolated demo(ui) smoke test across independent preview slots
    ui.preview_slot = 3;
    ui.begin_frame(1280.0, 760.0);
    let demo_el = kui_agent_usage::demo(ui);
    kui_ui::finish_frame(ui, dl, demo_el.idx);
    ui.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "€270.40"));
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
}
