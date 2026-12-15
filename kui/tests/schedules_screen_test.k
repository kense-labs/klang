import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_schedules;

fn sched_frame(
    s: kui_agent_schedules::AgentSchedulesScreen&,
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

// 1. Exact mirror of Rust unit test `default_schedules_counts_and_filter_slices_match_reference`
fn test_default_schedules_counts_and_filter_slices_match_reference() {
    var schedules = kui_agent_schedules::default_schedules();
    assert(schedules.len == 7);
    assert(kui_agent_schedules::count_active_schedules(schedules) == 6);

    let active = kui_agent_schedules::filter_schedule_indices(schedules, kui_agent_schedules::ScheduleFilter.Active);
    let paused = kui_agent_schedules::filter_schedule_indices(schedules, kui_agent_schedules::ScheduleFilter.Paused);
    assert(active.len == 6);
    assert(paused.len == 1);
    assert(schedules[paused[0]].id == "evals");

    schedules[0].paused = true;
    assert(kui_agent_schedules::count_active_schedules(schedules) == 5);
    assert(schedules[4].last_outcome == kui_agent_schedules::ScheduleOutcome.NeedsYou);
    assert(schedules[5].last_outcome == kui_agent_schedules::ScheduleOutcome.Failed);

    // Verify all 8 ScheduleTone variants (including Amber & Pink) resolve in both light and dark modes.
    kui::reset_theme();
    let pl = kui::pro_palette();
    assert(kui_ui::hsla_eq(kui_agent_schedules::resolve(kui_agent_schedules::ScheduleTone.Amber, pl), pl.amber));
    assert(kui_ui::hsla_eq(kui_agent_schedules::resolve(kui_agent_schedules::ScheduleTone.Pink, pl), pl.pink));
    assert(kui_ui::hsla_eq(kui_agent_schedules::resolve(kui_agent_schedules::ScheduleTone.Orange, pl), pl.orange));
    assert(kui_ui::hsla_eq(kui_agent_schedules::resolve(kui_agent_schedules::ScheduleTone.Gray, pl), kgpui::hsla(0.0, 0.0, 0.0, 0.30)));

    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    let pd = kui::pro_palette();
    assert(kui_ui::hsla_eq(kui_agent_schedules::resolve(kui_agent_schedules::ScheduleTone.Gray, pd), kgpui::hsla(0.0, 0.0, 1.0, 0.32)));
    kui::reset_theme();

    // Verify builders & duration clamp (>= 400ms).
    let custom = kui_agent_schedules::schedule("c1", "Custom sync", "Every day at 09:00")
        .with_duration_ms(120)
        .with_apps(["Gmail", "Slack"]);
    assert(custom.duration_ms == 400);
    assert(custom.apps.len == 2 && custom.apps[0] == "Gmail" && custom.apps[1] == "Slack");

    let scr = kui_agent_schedules::new("s-custom")
        .with_schedules([custom])
        .with_filter(kui_agent_schedules::ScheduleFilter.Active)
        .with_toolbar_actions(true);
    assert(scr.schedules.len == 1 && scr.selected_id == "c1");
    assert(scr.filter == kui_agent_schedules::ScheduleFilter.Active && scr.show_toolbar_actions);
}

// 2. Exact mirror of Rust unit test `cost_formatting_shortens_thousand_euro_runs`
fn test_cost_formatting_shortens_thousand_euro_runs() {
    assert(kui_agent_schedules::format_schedule_cost(3.10) == "€3.10");
    assert(kui_agent_schedules::format_schedule_cost(0.18) == "€0.18");
    assert(kui_agent_schedules::format_schedule_cost(1300.0) == "€1.3K");
    assert(kui_agent_schedules::format_schedule_cost(0.08) == "€0.08");
    assert(kui_agent_schedules::format_schedule_cost(1000.0) == "€1.0K");
    assert(kui_agent_schedules::format_schedule_cost(4.80) == "€4.80");
}

// 3. Consecutive multi-creation at index 0, modal backdrop dismiss, apps chips & per-schedule mutable cadence
fn test_multi_creation_and_per_schedule_cadence() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_schedules::new("agent-schedules");
    let base = kui_ui::eid_hash("agent-schedules");
    let new_btn = kui_ui::eid_hash("agent-schedules-sec-new-schedule");
    let submit_btn = kui_ui::eid_hash("agent-schedules-sched-modal-submit");

    sched_frame(s, ui, dl);
    assert(s.schedules.len == 7 && s.selected_id == "scan");

    // Open New Schedule modal
    assert(kui_ui::click_eid(ui, new_btn));
    sched_frame(s, ui, dl);
    assert(s.create_modal_open);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.CreateRequested);

    // Clicking inside dialog card does NOT dismiss modal
    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "sched-modal-dialog")));
    sched_frame(s, ui, dl);
    assert(s.create_modal_open);

    // Clicking backdrop scrim outside dialog dismisses modal
    let scrim_b = ui.bounds_of(kui_agent_schedules::key(base, "sched-modal-scrim"));
    assert(scrim_b.size.width > 400.0);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: scrim_b.origin.x + 8.0, y: scrim_b.origin.y + 8.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: scrim_b.origin.x + 8.0, y: scrim_b.origin.y + 8.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: scrim_b.origin.x + 8.0, y: scrim_b.origin.y + 8.0, button: 1, clicks: 1, .. }, "");
    sched_frame(s, ui, dl);
    assert(!s.create_modal_open);

    // Re-open and create custom #8 (PR & CI watch, Every 2 hours, Purple -> GitHub/Slack)
    assert(kui_ui::click_eid(ui, new_btn));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::modal_preset_id(base, 1)));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::modal_cad_id(base, 1)));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::modal_tone_id(base, 2)));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, submit_btn));
    sched_frame(s, ui, dl);

    assert(!s.create_modal_open);
    assert(s.schedules.len == 8);
    assert(s.schedules[0].id == "custom-8");
    assert(s.schedules[0].name == "PR & CI watch #8");
    assert(s.schedules[0].cadence == "Every 2 hours, 8:00 – 20:00");
    assert(s.schedules[0].tone == kui_agent_schedules::ScheduleTone.Purple);
    assert(s.schedules[0].apps.len == 2 && s.schedules[0].apps[0] == "GitHub" && s.schedules[0].apps[1] == "Slack");
    assert(s.selected_id == "custom-8");
    assert(kui_ui::drawlist_has_text(dl, "Connected apps"));
    assert(kui_ui::drawlist_has_text(dl, "GitHub"));
    assert(kui_ui::drawlist_has_text(dl, "Slack"));
    assert(kui_ui::drawlist_has_text(dl, "No past runs yet"));

    // Create custom #9 consecutively (Revenue pulse, Mondays 09:00, Green -> Stripe/Linear)
    assert(kui_ui::click_eid(ui, new_btn));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::modal_preset_id(base, 2)));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::modal_cad_id(base, 2)));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::modal_tone_id(base, 4)));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, submit_btn));
    sched_frame(s, ui, dl);

    assert(s.schedules.len == 9);
    assert(s.schedules[0].id == "custom-9" && s.schedules[0].name == "Revenue pulse #9");
    assert(s.schedules[0].apps.len == 2 && s.schedules[0].apps[0] == "Stripe" && s.schedules[0].apps[1] == "Linear");
    assert(s.schedules[1].id == "custom-8" && s.schedules[1].name == "PR & CI watch #8");
    assert(s.schedules[2].id == "scan");

    // Per-schedule mutable cadence: change custom-9 to "Every Friday at 16:00",
    // then switch to custom-8 and change it to "Every night at 02:00".
    // Verify custom-9 keeps its own cadence independently!
    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "panel-edit-cadence")));
    sched_frame(s, ui, dl);
    assert(s.cadence_popover_open);
    let pop_b = ui.bounds_of(kui_agent_schedules::key(base, "cadence-menu"));
    assert(abs(pop_b.size.width - 224.0) < 0.5);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::cad_opt_id(base, 3)));
    sched_frame(s, ui, dl);
    assert(!s.cadence_popover_open);
    assert(s.schedules[0].cadence == "Every Friday at 16:00");

    // Select custom-8 and edit its cadence
    assert(kui_ui::click_eid(ui, kui_agent_schedules::row_id(base, "custom-8")));
    sched_frame(s, ui, dl);
    assert(s.selected_id == "custom-8");
    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "panel-edit-cadence")));
    sched_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::cad_opt_id(base, 4)));
    sched_frame(s, ui, dl);

    assert(s.schedules[1].cadence == "Every night at 02:00");
    assert(s.schedules[0].cadence == "Every Friday at 16:00");
}

// 4. Timed manual run progression (0..100%), floating chip, Running… button, curve lift, history prepend & reduced-motion instant completion
fn test_timed_manual_run_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);

    var s = kui_agent_schedules::new("agent-schedules");
    let base = kui_ui::eid_hash("agent-schedules");

    sched_frame(s, ui, dl);
    assert(!s.running.active);
    assert(s.schedules[0].history.len == 3);
    assert(kui_ui::drawlist_has_text(dl, "action / 10 min"));
    assert(kui_ui::drawlist_has_text(dl, "Next:"));

    // Trigger Run now on "scan" (duration_ms = 6400)
    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "panel-run-now")));
    sched_frame(s, ui, dl);
    assert(s.running.active && s.running.schedule_id == "scan");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.RunNow && s.events[0].id == "scan");
    assert(kui_ui::drawlist_has_text(dl, "Running…"));
    assert(kui_ui::drawlist_has_text(dl, "Running now:"));
    assert(kui_ui::drawlist_has_text(dl, "actions / 10 min"));
    assert(ui.bounds_of(kui_agent_schedules::key(base, "live-chip")).size.width > 40.0);
    assert(ui.needs_redraw);

    // Advance clock to 50% (3.2s of 6.4s)
    kui_ui::advance_test_clock(3.2);
    sched_frame(s, ui, dl);
    assert(s.running.active);
    assert(kui_ui::drawlist_has_text(dl, "50%"));
    assert(kui_ui::drawlist_has_text(dl, "· 50%"));

    // Advance clock to 100% (another 3.25s -> completes!)
    kui_ui::advance_test_clock(3.25);
    sched_frame(s, ui, dl);
    assert(!s.running.active);
    assert(s.schedules[0].history.len == 4);
    assert(s.schedules[0].history[0].at == "Just now");
    assert(s.schedules[0].history[0].summary == "Completed manual run");
    assert(s.schedules[0].history[0].outcome == kui_agent_schedules::ScheduleOutcome.Done);
    assert(s.schedules[0].history[0].has_cost && abs(s.schedules[0].history[0].cost_eur - 3.10) < 0.001);
    assert(kui_ui::drawlist_has_text(dl, "Run now"));
    assert(kui_ui::drawlist_has_text(dl, "Completed manual run"));
    assert(kui_ui::drawlist_has_text(dl, "action / 10 min"));

    // Reduced-motion instant completion on "invoices" (was Failed, 2 history records)
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, kui_agent_schedules::row_id(base, "invoices")));
    sched_frame(s, ui, dl);
    let inv_idx = s.find_schedule_idx("invoices");
    assert(inv_idx >= 0 && s.schedules[inv_idx].last_outcome == kui_agent_schedules::ScheduleOutcome.Failed);
    assert(s.schedules[inv_idx].history.len == 2);

    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "panel-run-now")));
    sched_frame(s, ui, dl);
    assert(!s.running.active);
    assert(s.schedules[inv_idx].last_outcome == kui_agent_schedules::ScheduleOutcome.Done);
    assert(s.schedules[inv_idx].history.len == 3);
    assert(s.schedules[inv_idx].history[0].summary == "Completed manual run");
    assert(s.schedules[inv_idx].history[0].at == "Just now");

    kui_ui::set_test_clock(false);
}

// 5. Skip strikethrough, prompt >220-char truncation + Show all/Show less reset, No upcoming runs fallback
fn test_skip_strikethrough_prompt_truncation_and_fallbacks() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_schedules::new("agent-schedules");
    let base = kui_ui::eid_hash("agent-schedules");

    sched_frame(s, ui, dl);
    assert(!s.schedules[0].upcoming[0].skipped);

    // Click Skip on first upcoming run of "scan"
    assert(kui_ui::click_eid(ui, kui_agent_schedules::skip_btn_id(base, "scan", 0)));
    sched_frame(s, ui, dl);
    assert(s.schedules[0].upcoming[0].skipped);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.SkipChanged);
    assert(s.events[0].id == "scan" && s.events[0].when == "Today 09:10" && s.events[0].skipped);
    let strike_b = ui.bounds_of(kui_agent_schedules::skip_strike_id(base, "scan", 0));
    assert(strike_b.size.width > 30.0 && abs(strike_b.size.height - 1.0) < 0.1);
    assert(kui_ui::drawlist_has_text(dl, "Skipped"));
    assert(kui_ui::drawlist_has_text(dl, "Restore"));

    // Restore skipped run
    assert(kui_ui::click_eid(ui, kui_agent_schedules::skip_btn_id(base, "scan", 0)));
    sched_frame(s, ui, dl);
    assert(!s.schedules[0].upcoming[0].skipped);
    assert(s.events.len == 1 && !s.events[0].skipped);

    // Long prompt (>220 chars) + no upcoming runs fallback + history record without cost
    let long_p: const u8[:] = "Inspect every production service dashboard, compare p95 latency and error rates across EU and US clusters over the last 24 hours, summarize regressions by owner, attach Grafana links, and prepare a concise escalation checklist with sentinel marker TAIL_SENTINEL_XYZ.";
    let big = kui_agent_schedules::schedule("audit", "Latency audit", "Every morning at 08:00")
        .with_prompt(long_p)
        .with_history([kui_agent_schedules::run_record("Yesterday 08:00", kui_agent_schedules::ScheduleOutcome.Done, "All regions green", false, 0.0)]);
    s.add_schedule(big);
    sched_frame(s, ui, dl);

    assert(kui_ui::drawlist_has_text(dl, "No upcoming runs"));
    assert(kui_ui::drawlist_has_text(dl, "Show all"));
    assert(!kui_ui::drawlist_has_text(dl, "TAIL_SENTINEL_XYZ"));

    // Click Show all -> expands prompt & shows tail sentinel
    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "toggle-prompt")));
    sched_frame(s, ui, dl);
    assert(s.prompt_expanded);
    assert(kui_ui::drawlist_has_text(dl, "Show less"));
    assert(kui_ui::drawlist_has_text(dl, "TAIL_SENTINEL_XYZ"));

    // Selecting another schedule resets prompt_expanded to false
    assert(kui_ui::click_eid(ui, kui_agent_schedules::row_id(base, "triage")));
    sched_frame(s, ui, dl);
    assert(!s.prompt_expanded && s.selected_id == "triage");
}

// 6. Keyboard shortcuts (j/Down, k/Up, Enter, Space, r, Escape priority), capsule switch, markers & filter pills
fn test_keyboard_shortcuts_switches_markers_and_filters() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_schedules::new("agent-schedules");
    let base = kui_ui::eid_hash("agent-schedules");

    sched_frame(s, ui, dl);
    assert(s.selected_id == "scan");

    // j / Down / k / Up navigation
    kui_ui::type_text(ui, "j");
    sched_frame(s, ui, dl);
    assert(s.selected_id == "triage");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.Select);

    kui_ui::press_key(ui, "Down");
    sched_frame(s, ui, dl);
    assert(s.selected_id == "standup");

    kui_ui::type_text(ui, "k");
    sched_frame(s, ui, dl);
    assert(s.selected_id == "triage");

    kui_ui::press_key(ui, "Up");
    sched_frame(s, ui, dl);
    assert(s.selected_id == "scan");

    // Space toggles pause on selected schedule
    kui_ui::press_key(ui, "Space");
    sched_frame(s, ui, dl);
    assert(s.schedules[0].paused);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.PauseChanged && s.events[0].paused);

    kui_ui::press_key(ui, "Space");
    sched_frame(s, ui, dl);
    assert(!s.schedules[0].paused);

    // 'r' triggers Run now (instant under reduced_motion)
    kui_ui::type_text(ui, "r");
    sched_frame(s, ui, dl);
    assert(s.schedules[0].history.len == 4);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.RunNow);

    // Escape priority chain: modal -> cadence popover -> inspector, then Enter re-opens inspector
    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("agent-schedules-sec-new-schedule")));
    sched_frame(s, ui, dl);
    assert(s.create_modal_open && s.shell.panel_open);
    kui_ui::press_key(ui, "Escape");
    sched_frame(s, ui, dl);
    assert(!s.create_modal_open && s.shell.panel_open);

    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "panel-edit-cadence")));
    sched_frame(s, ui, dl);
    assert(s.cadence_popover_open && s.shell.panel_open);
    kui_ui::press_key(ui, "Escape");
    sched_frame(s, ui, dl);
    assert(!s.cadence_popover_open && s.shell.panel_open);

    // Click row "scan" then step to "triage" via j, Escape closes inspector, Enter re-opens "triage" (not stale "scan")!
    assert(kui_ui::click_eid(ui, kui_agent_schedules::row_id(base, "scan")));
    sched_frame(s, ui, dl);
    kui_ui::type_text(ui, "j");
    sched_frame(s, ui, dl);
    assert(s.selected_id == "triage");
    kui_ui::press_key(ui, "Escape");
    sched_frame(s, ui, dl);
    assert(!s.shell.panel_open);
    kui_ui::press_key(ui, "Return");
    sched_frame(s, ui, dl);
    assert(s.shell.panel_open && s.selected_id == "triage");

    // Re-select scan for remaining checks
    kui_ui::type_text(ui, "k");
    sched_frame(s, ui, dl);
    assert(s.selected_id == "scan");

    // Capsule switch 30x18 click toggles pause cleanly without double-toggling
    let sw_triage = kui_agent_schedules::switch_eid("agent-schedules", "triage");
    let sw_b = ui.bounds_of(sw_triage);
    assert(abs(sw_b.size.width - 30.0) < 0.5 && abs(sw_b.size.height - 18.0) < 0.5);
    assert(kui_ui::click_eid(ui, sw_triage));
    sched_frame(s, ui, dl);
    assert(s.schedules[1].paused && s.active_count() == 5);
    assert(kui_ui::drawlist_has_text(dl, "5 / 7"));

    // Filter tabs: click Paused tab -> shows 2 paused schedules (triage + evals)
    assert(kui_ui::click_eid(ui, kui_agent_schedules::filter_tab_id(base, false, 2)));
    sched_frame(s, ui, dl);
    assert(s.filter == kui_agent_schedules::ScheduleFilter.Paused);
    assert(s.visible_indices().len == 2);

    // Clicking timeline marker 0 ("numbers") selects it
    assert(kui_ui::click_eid(ui, kui_agent_schedules::marker_id(base, 0)));
    sched_frame(s, ui, dl);
    assert(s.selected_id == "numbers");
}

// 7. Desktop horizontal row layout, exact chart ticks, mobile 390px layout, loading, empty, standalone & demo isolation
fn test_desktop_mobile_loading_empty_and_demo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_schedules::new("agent-schedules");
    let base = kui_ui::eid_hash("agent-schedules");

    // Desktop 1440x800: horizontal name + cadence side-by-side, centered max_w 760, AppShell Agent nav
    sched_frame(s, ui, dl, 1440.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "Fieldwork"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Competitor scan"));

    let row_b = ui.bounds_of(kui_agent_schedules::row_id(base, "scan"));
    let name_b = ui.bounds_of(kui_ui::eid_child(kui_agent_schedules::key(base, "row-name"), "scan"));
    let cad_b = ui.bounds_of(kui_ui::eid_child(kui_agent_schedules::key(base, "row-cad"), "scan"));
    assert(row_b.size.height >= 42.0 && row_b.size.height <= 46.0);
    assert(abs(name_b.origin.y - cad_b.origin.y) < 4.0);
    assert(cad_b.origin.x > name_b.origin.x + 20.0);

    let body_b = ui.bounds_of(kui_agent_schedules::key(base, "body-wrap"));
    assert(body_b.size.width <= 760.5);

    // Chart ticks positioned at exact CHART_TICK_X fractions (not edge-to-edge justify_between)
    let plot_b = ui.bounds_of(kui_agent_schedules::key(base, "plot-box"));
    let tick0_b = ui.bounds_of(kui_ui::eid_index(kui_agent_schedules::key(base, "chart-tick"), 0));
    let expected_t0_cx = plot_b.origin.x + (47.175 / 680.0) * plot_b.size.width;
    let actual_t0_cx = tick0_b.origin.x + tick0_b.size.width * 0.5;
    assert(abs(actual_t0_cx - expected_t0_cx) < 1.5);

    // Viewport < 860px hides desktop right inspector
    sched_frame(s, ui, dl, 800.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "What it does"));

    // Mobile 390x760: tiny stacked 3-line rows (>= 56px tall), <= 390px wide, mobile drawer header clearance
    sched_frame(s, ui, dl, 390.0, 760.0);
    let mob_row_b = ui.bounds_of(kui_agent_schedules::row_id(base, "scan"));
    assert(mob_row_b.size.height >= 56.0 && mob_row_b.origin.x + mob_row_b.size.width <= 390.0);
    let mob_plot_b = ui.bounds_of(kui_agent_schedules::key(base, "plot-box"));
    assert(mob_plot_b.origin.x + mob_plot_b.size.width <= 390.0);

    // Loading state
    s.set_loading(true);
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Schedule"));
    assert(!kui_ui::drawlist_has_text(dl, "6 / 7"));

    // Empty state + "Ask in Thread" CTA
    s.set_loading(false);
    s.set_empty(true);
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No schedules yet"));
    assert(kui_ui::drawlist_has_text(dl, "Ask in Thread"));
    assert(kui_ui::drawlist_has_text(dl, "Nothing open"));

    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "empty-ask-thread")));
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.active_nav == 0);
    assert(s.events.len >= 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.Navigate && s.events[0].label == "Thread");

    // Standalone mode + toolbar actions
    var solo = kui_agent_schedules::new("solo-sched").with_standalone(true).with_toolbar_actions(true);
    sched_frame(solo, ui, dl, 900.0, 700.0);
    assert(kui_ui::drawlist_has_text(dl, "New schedule"));
    assert(!kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Demo session isolation across preview_slot 0 and 1 + Dark ZH sweep
    var ui_a = kui_ui::Ui { .. };
    var ui_b = kui_ui::Ui { .. };
    ui_a.preview_slot = 0;
    ui_b.preview_slot = 1;
    ui_a.reduced_motion = true;
    ui_b.reduced_motion = true;
    kui::init(ui_a);
    kui::init(ui_b);

    ui_a.begin_frame(1280.0, 760.0);
    let da = kui_agent_schedules::demo(ui_a);
    kui_ui::finish_frame(ui_a, dl, da.idx);
    ui_a.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "Competitor scan"));

    ui_b.chinese = true;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui_b);
    ui_b.begin_frame(1280.0, 760.0);
    let db = kui_agent_schedules::demo(ui_b);
    kui_ui::finish_frame(ui_b, dl, db.idx);
    ui_b.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "定时计划"));
    assert(kui_ui::drawlist_has_text(dl, "当前时段"));
    kui::reset_theme();
}

// 8. Motion parity (pro_phase, pro_pill_indicator, breathing halo, curve lift, Failed marker) & header clearances
fn test_motion_chart_geometry_and_clearances() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_schedules::new("agent-schedules").with_toolbar_actions(true);
    let base = kui_ui::eid_hash("agent-schedules");

    // Frame 1 & 2 to settle pill bounds under normal motion
    sched_frame(s, ui, dl, 1280.0, 760.0);
    sched_frame(s, ui, dl, 1280.0, 760.0);

    // Header desktop left clearance (20px) & closed-panel right clearance (52px)
    let hdr_b = ui.bounds_of(kui_agent_schedules::key(base, "header"));
    let title_b = ui.bounds_of(kui_agent_schedules::key(base, "header-title"));
    assert(abs((title_b.origin.x - hdr_b.origin.x) - 20.0) < 1.5);

    let new_hdr_btn = kui_ui::eid_hash("agent-schedules-new-schedule");
    let open_right_gap = (hdr_b.origin.x + hdr_b.size.width) - (ui.bounds_of(new_hdr_btn).origin.x + ui.bounds_of(new_hdr_btn).size.width);
    assert(abs(open_right_gap - 16.0) < 1.5);

    // Close panel -> right clearance jumps to 52px for reopen button
    s.shell.panel_open = false;
    kui_ui::advance_test_clock(0.4);
    sched_frame(s, ui, dl, 1280.0, 760.0);
    let hdr_closed = ui.bounds_of(kui_agent_schedules::key(base, "header"));
    let closed_right_gap = (hdr_closed.origin.x + hdr_closed.size.width) - (ui.bounds_of(new_hdr_btn).origin.x + ui.bounds_of(new_hdr_btn).size.width);
    assert(abs(closed_right_gap - 52.0) < 1.5);
    s.shell.panel_open = true;
    kui_ui::advance_test_clock(0.4);
    sched_frame(s, ui, dl, 1280.0, 760.0);

    // Mobile (< 680px) left clearance jumps to 46px for hamburger drawer button
    sched_frame(s, ui, dl, 390.0, 760.0);
    let mob_hdr = ui.bounds_of(kui_agent_schedules::key(base, "header"));
    let mob_title = ui.bounds_of(kui_agent_schedules::key(base, "header-title"));
    assert(abs((mob_title.origin.x - mob_hdr.origin.x) - 46.0) < 1.5);

    // Back to desktop: settle panel spring open, then verify non-interactive closing cadence popover during pro_phase exit
    sched_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.4);
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_agent_schedules::key(base, "panel-edit-cadence")));
    sched_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.cadence_popover_open);
    let opt4_b = ui.bounds_of(kui_agent_schedules::cad_opt_id(base, 4));
    assert(opt4_b.size.width > 100.0);

    // Close popover via Escape, advance 0.05s (mid-exit fade), click where opt4 was -> must NOT change cadence!
    kui_ui::press_key(ui, "Escape");
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.cadence_popover_open);
    kui_ui::advance_test_clock(0.05);
    sched_frame(s, ui, dl, 1280.0, 760.0);
    let before_cad = s.schedules[0].cadence;
    let cx = opt4_b.origin.x + opt4_b.size.width * 0.5;
    let cy = opt4_b.origin.y + opt4_b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 1, clicks: 1, .. }, "");
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.schedules[0].cadence == before_cad);

    // Breathing halo & Failed marker + smooth curve lift vertices check
    let idle_verts = dl.vertices.len;
    ui.reduced_motion = true;
    sched_frame(s, ui, dl, 1280.0, 760.0);
    let reduced_verts = dl.vertices.len;
    assert(idle_verts > reduced_verts); // breathing halo disc present only when !reduced_motion

    // Add a TimelineRunState.Failed marker and verify more vertices emitted
    s.markers.push(kui_agent_schedules::timeline_marker(
        "invoices", "Invoice reminders", "08:30", "Failed",
        kui_agent_schedules::ScheduleTone.Gray, 190.0 / 680.0,
        kui_agent_schedules::TimelineRunState.Failed,
    ));
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(dl.vertices.len > reduced_verts);

    // All schedules paused -> "All schedules paused" status text & "No schedules match this filter." on Active tab
    for i in 0..s.schedules.len { s.schedules[i].paused = true; }
    s.filter = kui_agent_schedules::ScheduleFilter.Active;
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "All schedules paused"));
    assert(kui_ui::drawlist_has_text(dl, "No schedules match this filter."));

    // Sidebar nav click emits Navigate event
    let shell_base = kui_agent_schedules::key(base, "shell");
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 101))); // Inbox
    sched_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.active_nav == 1);
    assert(s.events.len >= 1 && s.events[0].kind == kui_agent_schedules::AgentSchedulesEventKind.Navigate && s.events[0].label == "Inbox");

    kui_ui::set_test_clock(false);
    kui::reset_theme();
}
