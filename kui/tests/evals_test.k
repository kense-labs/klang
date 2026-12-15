import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.evals;

fn evals_frame(
    s: kui_evals::EvalsScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 820.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_evals::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

// Port of Rust unit test #1: `default_suite_distribution_matches_reference_counts`
fn test_default_suite_distribution_matches_reference_counts() {
    let cases = kui_evals::default_cases();
    assert(cases.len == 25);

    var pass_n: i64 = 0;
    var partial_n: i64 = 0;
    var fail_n: i64 = 0;
    for i in 0..cases.len {
        let v = cases[i].verdict;
        if kui_evals::filter_matches(kui_evals::EvalFilter.Pass, v) { pass_n += 1; }
        if kui_evals::filter_matches(kui_evals::EvalFilter.Partial, v) { partial_n += 1; }
        if kui_evals::filter_matches(kui_evals::EvalFilter.Fail, v) { fail_n += 1; }
        assert(kui_evals::filter_matches(kui_evals::EvalFilter.All, v));
        assert(cases[i].rubrics.len == 3);
    }
    assert(pass_n == 22 && partial_n == 2 && fail_n == 1);
    assert(cases[9].id == "TC-10");
    assert(cases[9].verdict == kui_evals::EvalVerdict.Fail);
    assert(cases[9].score == 1);
    assert(abs(cases[9].latency_s - 1.9) < 0.001);
    assert(cases[9].rubrics[0].passed && !cases[9].rubrics[1].passed && !cases[9].rubrics[2].passed);

    assert(kui_evals::format_latency_s(1.2) == "1.2s");
    assert(kui_evals::format_latency_s(1.0) == "1.0s");
    assert(kui_evals::format_latency_s(0.8) == "0.8s");

    let all_f = kui_evals::eval_filter_all();
    assert(kui_evals::filter_slug(all_f[0]) == "all");
    assert(kui_evals::filter_slug(all_f[1]) == "pass");
    assert(kui_evals::filter_slug(all_f[2]) == "partial");
    assert(kui_evals::filter_slug(all_f[3]) == "fail");
}

// Port of Rust unit test #2: `prompt_diff_hunks_and_provider_mapping_behave_deterministically`
fn test_prompt_diff_hunks_and_provider_mapping_behave_deterministically() {
    var changes = kui_evals::default_prompt_changes();
    assert(changes.len == 7);
    for i in 0..changes.len {
        assert(changes[i].decision == kui_evals::PromptChangeDecision.Pending);
    }
    changes[0].decision = kui_evals::PromptChangeDecision.Accepted;
    changes[1].decision = kui_evals::PromptChangeDecision.Rejected;
    var pending: i64 = 0;
    for i in 0..changes.len {
        if changes[i].decision == kui_evals::PromptChangeDecision.Pending {
            pending += 1;
        }
    }
    assert(pending == 5);

    assert(kui_evals::provider_for_model("claude-sonnet-5-5") == "Claude");
    assert(kui_evals::provider_for_model("gpt-5.4") == "OpenAI");
    assert(kui_evals::provider_for_model("custom-OpenAI-proxy") == "OpenAI");
    assert(kui_evals::provider_for_model("gemini-2.5-pro") == "Gemini");

    // Verify Avg score progress bar ratio computes (rate_val / 100.0) * 0.98 (not hardcoded 0.90)
    assert(abs(kui_evals::avg_score_bar_ratio(12) - 0.92 * 0.98) < 0.0001);
    assert(abs(kui_evals::avg_score_bar_ratio(1) - 0.61 * 0.98) < 0.0001);
    assert(abs(kui_evals::avg_score_bar_ratio(6) - 0.79 * 0.98) < 0.0001);
}

fn test_animated_eval_run_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_evals::new("evals");
    let base = kui_ui::eid_hash("evals");

    evals_frame(s, ui, dl);
    assert(!s.run_active && !s.last_run_done);
    assert(kui_ui::drawlist_has_text(dl, "Last run 2 hours ago"));
    assert(kui_ui::drawlist_has_text(dl, "Run eval"));

    // Click "Run eval" -> starts 1.8s animated run and emits RunEval
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "run-eval-btn")));
    evals_frame(s, ui, dl);
    assert(s.run_active && !s.last_run_done);
    assert(ui.needs_redraw);
    assert(s.events.len == 1);
    let mut_saw_run = match s.events[0] { RunEval => true, _ => false };
    assert(mut_saw_run);

    // Early mid-run frame at +0.10s (frac = 0.10 / 1.8 = 0.0555 -> 1/25 done, TC-01 Done, TC-02 Running, TC-03..TC-06 Queued)
    kui_ui::advance_test_clock(0.10);
    evals_frame(s, ui, dl);
    assert(s.run_active && ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Running 1/25…"));
    assert(kui_ui::drawlist_has_text(dl, "Running…"));
    assert(kui_ui::drawlist_has_text(dl, "Pass"));
    assert(kui_ui::drawlist_has_text(dl, "Running"));
    assert(kui_ui::drawlist_has_text(dl, "Queued"));
    let bar_b = ui.bounds_of(kui_evals::key(base, "run-progress-bar"));
    assert(bar_b.size.width > 100.0 && abs(bar_b.size.height - 2.0) < 0.5);

    // Mid-run frame at +0.40s (total elapsed 0.50s -> 6/25 done)
    kui_ui::advance_test_clock(0.40);
    evals_frame(s, ui, dl);
    assert(s.run_active && ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Running 6/25…"));
    assert(kui_ui::drawlist_has_text(dl, "Running…"));

    // Advance past 1.8s (+1.40s -> elapsed 1.90s): finishes run & displays timed toast
    kui_ui::advance_test_clock(1.40);
    evals_frame(s, ui, dl);
    assert(!s.run_active && s.last_run_done && s.run_count == 1);
    assert(kui_ui::drawlist_has_text(dl, "Last run just now"));
    assert(kui_ui::drawlist_has_text(dl, "Run eval"));
    kui_ui::advance_test_clock(0.15);
    evals_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Eval run complete · 25 cases"));

    // Toast auto-dismisses after 2.60s
    kui_ui::advance_test_clock(2.65);
    evals_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Eval run complete · 25 cases"));

    // Keyboard 'r' triggers animated run; under reduced_motion it completes instantaneously!
    kui_ui::press_key(ui, "r");
    evals_frame(s, ui, dl);
    assert(s.run_active);

    // Turning on reduced_motion finishes immediately on next frame and subsequent runs are instant
    ui.reduced_motion = true;
    evals_frame(s, ui, dl);
    assert(!s.run_active && s.run_count == 2);

    kui_ui::press_key(ui, "r");
    evals_frame(s, ui, dl);
    assert(!s.run_active && s.last_run_done && s.run_count == 3);
}

fn test_diff_hunk_review_fold_and_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_evals::new("evals");
    let base = kui_ui::eid_hash("evals");

    evals_frame(s, ui, dl);
    assert(s.pending_change_count() == 7 && s.active_change == -1);
    assert(kui_ui::drawlist_has_text(dl, "politely"));
    assert(kui_ui::drawlist_has_text(dl, "three"));
    assert(kui_ui::drawlist_has_text(dl, "Reject all"));
    assert(kui_ui::drawlist_has_text(dl, "Accept all"));

    // Click first deleted word of hunk 0 -> opens active diff review fold ("Change 1 / 7")
    assert(kui_ui::click_eid(ui, kui_evals::diff_word_eid(base, 0, false, 0)));
    evals_frame(s, ui, dl);
    assert(s.active_change == 0);
    kui_ui::advance_test_clock(0.30);
    evals_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Change 1 / 7"));
    assert(kui_ui::drawlist_has_text(dl, "Accept · Y"));
    assert(kui_ui::drawlist_has_text(dl, "Reject · N"));
    let fold_h = ui.bounds_of(kui_evals::key(base, "diff-review-fold")).size.height;
    assert(fold_h > 24.0);

    // Click "Accept · Y" -> accepts hunk 0, advances focus to hunk 1, emits ReviewChange
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "chg-accept-one")));
    evals_frame(s, ui, dl);
    assert(s.changes[0].decision == kui_evals::PromptChangeDecision.Accepted);
    assert(s.pending_change_count() == 6 && s.active_change == 1);
    assert(s.events.len == 1);
    let ok_ev0 = match s.events[0] {
        ReviewChange rc => rc.index == 0 && rc.decision == kui_evals::PromptChangeDecision.Accepted,
        _ => false,
    };
    assert(ok_ev0);
    // Deleted phrase "politely" is gone; accepted word "three" remains in plain text
    assert(!kui_ui::drawlist_has_text(dl, "politely"));
    assert(kui_ui::drawlist_has_text(dl, "three"));

    // Keyboard ']' steps forward to hunk 2, '[' steps back to hunk 1
    kui_ui::press_key(ui, "]");
    evals_frame(s, ui, dl);
    assert(s.active_change == 2);
    kui_ui::press_key(ui, "[");
    evals_frame(s, ui, dl);
    assert(s.active_change == 1);

    // Keyboard 'n' rejects hunk 1 and advances to hunk 2
    kui_ui::press_key(ui, "n");
    evals_frame(s, ui, dl);
    assert(s.changes[1].decision == kui_evals::PromptChangeDecision.Rejected);
    assert(s.pending_change_count() == 5 && s.active_change == 2);

    // Keyboard 'y' accepts hunk 2 and advances to hunk 3
    kui_ui::press_key(ui, "y");
    evals_frame(s, ui, dl);
    assert(s.changes[2].decision == kui_evals::PromptChangeDecision.Accepted);
    assert(s.pending_change_count() == 4 && s.active_change == 3);

    // Footer '<' / '>' stepping buttons
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "diff-next")));
    evals_frame(s, ui, dl);
    assert(s.active_change == 4);
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "diff-prev")));
    evals_frame(s, ui, dl);
    assert(s.active_change == 3);

    // "Accept all" resolves remaining hunks -> shows "All changes reviewed" + "Undo"
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "diff-accept-all")));
    evals_frame(s, ui, dl);
    assert(s.pending_change_count() == 0 && s.active_change == -1);
    assert(kui_ui::drawlist_has_text(dl, "All changes reviewed"));
    assert(kui_ui::drawlist_has_text(dl, "Undo"));
    let ok_all = match s.events[0] {
        ReviewAll ra => ra.decision == kui_evals::PromptChangeDecision.Accepted,
        _ => false,
    };
    assert(ok_all);

    // "Undo" restores all 7 suggestions back to Pending
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "diff-undo")));
    evals_frame(s, ui, dl);
    assert(s.pending_change_count() == 7);
    let ok_undo = match s.events[0] { UndoChanges => true, _ => false };
    assert(ok_undo);
    assert(kui_ui::drawlist_has_text(dl, "politely"));
}

fn test_interactive_pass_rate_chart_hover_and_click() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_evals::new("evals");
    let base = kui_ui::eid_hash("evals");
    let plot_id = kui_evals::key(base, "kpi-plot");

    evals_frame(s, ui, dl, 1280.0, 820.0);
    // Second frame ensures measured canvas width has converged
    evals_frame(s, ui, dl, 1280.0, 820.0);

    let pb_wide = ui.bounds_of(plot_id);
    assert(pb_wide.size.width > 380.0);
    assert(abs(pb_wide.size.height - 136.0) < 0.5);

    // Verify 3 canonical x-axis labels only (no invented v2..v6/v8..v11 axis buttons)
    assert(kui_ui::drawlist_has_text(dl, "v1"));
    assert(kui_ui::drawlist_has_text(dl, "v7"));
    assert(kui_ui::drawlist_has_text(dl, "v12"));
    assert(!kui_ui::drawlist_has_text(dl, "v3"));

    // Hover at 5/11 across plot -> selects hover index 5 (v6 · Feb 10 · 79%) and shows tooltip
    let hx = pb_wide.origin.x + pb_wide.size.width * (5.0 / 11.0);
    let hy = pb_wide.origin.y + pb_wide.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: hx, y: hy, .. }, "");
    evals_frame(s, ui, dl, 1280.0, 820.0);
    assert(s.hover_version_idx == 5);
    assert(kui_ui::drawlist_has_text(dl, "v6 · Feb 10"));
    assert(kui_ui::drawlist_has_text(dl, "79%"));

    // Click on canvas at that point -> selects v6 and emits SelectVersion(6)
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: hx, y: hy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: hx, y: hy, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: hx, y: hy, button: 1, clicks: 1, .. }, "");
    evals_frame(s, ui, dl, 1280.0, 820.0);
    assert(s.version == 6);
    assert(s.events.len == 1);
    let ok_ver = match s.events[0] { SelectVersion sv => sv.version == 6, _ => false };
    assert(ok_ver);

    // Move mouse away -> hover clears and tooltip disappears
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    evals_frame(s, ui, dl, 1280.0, 820.0);
    assert(s.hover_version_idx == -1);
    assert(!kui_ui::drawlist_has_text(dl, "v6 · Feb 10"));
}

fn test_filtered_inspector_prev_next_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_evals::new("evals");
    let base = kui_ui::eid_hash("evals");
    let shell_base = kui_evals::key(base, "shell");

    evals_frame(s, ui, dl);
    assert(!s.inspector_open && s.selected_case_id == "TC-10");

    // Filter to Partial -> only TC-05 and TC-20 visible
    assert(kui_ui::click_eid(ui, kui_evals::tab_eid(base, kui_evals::EvalFilter.Partial)));
    evals_frame(s, ui, dl);
    assert(s.filter() == kui_evals::EvalFilter.Partial);
    let vis = s.filtered_case_indices();
    assert(vis.len == 2 && s.cases[vis[0]].id == "TC-05" && s.cases[vis[1]].id == "TC-20");
    assert(s.events.len == 1);
    let ok_flt = match s.events[0] { FilterChanged fc => fc.filter == kui_evals::EvalFilter.Partial, _ => false };
    assert(ok_flt);

    // Click TC-05 row -> opens 370px right-hand inspector with rubrics & baseline/candidate outputs
    assert(kui_ui::click_eid(ui, kui_evals::case_row_eid(base, "TC-05")));
    evals_frame(s, ui, dl);
    assert(s.inspector_open && s.shell.panel_open && s.selected_case_id == "TC-05");
    assert(kui_ui::drawlist_has_text(dl, "TC-05 · Test case"));
    assert(kui_ui::drawlist_has_text(dl, "Grader rubric"));
    assert(kui_ui::drawlist_has_text(dl, "Omitted the secondary workaround"));
    assert(kui_ui::drawlist_has_text(dl, "v12 candidate · claude-sonnet-5-5"));
    assert(kui_ui::drawlist_has_text(dl, "v11 baseline output"));

    // Inspector Next steps through filtered_case_indices() directly from TC-05 -> TC-20 (NOT TC-06!)
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "insp-next")));
    evals_frame(s, ui, dl);
    assert(s.selected_case_id == "TC-20");
    assert(kui_ui::drawlist_has_text(dl, "TC-20 · Test case"));

    // Next at end of filtered list clamps at TC-20
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "insp-next")));
    evals_frame(s, ui, dl);
    assert(s.selected_case_id == "TC-20");

    // Inspector Prev returns to TC-05
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "insp-prev")));
    evals_frame(s, ui, dl);
    assert(s.selected_case_id == "TC-05");

    // Re-run button in inspector triggers eval run & emits RerunCase("TC-05")
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "inspector-rerun")));
    evals_frame(s, ui, dl);
    assert(s.events.len == 2);
    let ok_rerun = match s.events[1] { RerunCase rc => rc.case_id == "TC-05", _ => false };
    assert(ok_rerun);

    // AppShell fold-panel closes inspector cleanly
    assert(kui_ui::click_eid(ui, kui_evals::key(shell_base, "fold-panel")));
    evals_frame(s, ui, dl);
    assert(!s.inspector_open && !s.shell.panel_open);

    // Keyboard j / k / Return / Escape
    kui_ui::press_key(ui, "j");
    evals_frame(s, ui, dl);
    assert(s.selected_case_id == "TC-20");
    kui_ui::press_key(ui, "k");
    evals_frame(s, ui, dl);
    assert(s.selected_case_id == "TC-05");
    kui_ui::press_key(ui, "Return");
    evals_frame(s, ui, dl);
    assert(s.inspector_open && s.shell.panel_open);
    kui_ui::press_key(ui, "Escape");
    evals_frame(s, ui, dl);
    assert(!s.inspector_open && !s.shell.panel_open);
}

fn test_floating_version_and_model_popovers() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_evals::new("evals");
    let base = kui_ui::eid_hash("evals");

    evals_frame(s, ui, dl);
    let scroll_y_before = ui.bounds_of(kui_evals::key(base, "body-scroll")).origin.y;
    let ver_chip_b = ui.bounds_of(kui_evals::key(base, "version-chip"));

    // Open Version floating popover -> must NOT push body content down!
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "version-chip")));
    evals_frame(s, ui, dl);
    assert(s.version_menu_open);
    let scroll_y_after = ui.bounds_of(kui_evals::key(base, "body-scroll")).origin.y;
    assert(abs(scroll_y_after - scroll_y_before) < 0.5);

    let ver_menu_b = ui.bounds_of(kui_evals::key(base, "ver-menu"));
    assert(ver_menu_b.size.width >= 180.0);
    assert(ver_menu_b.origin.y >= ver_chip_b.origin.y + ver_chip_b.size.height);
    assert(kui_ui::drawlist_has_text(dl, "v12 · current"));
    assert(kui_ui::drawlist_has_text(dl, "v11 · baseline"));

    // Select v10 from floating menu -> updates version & negative delta "−4%"
    assert(kui_ui::click_eid(ui, kui_evals::ver_opt_eid(base, 10)));
    evals_frame(s, ui, dl);
    assert(!s.version_menu_open && s.version == 10);
    assert(kui_ui::drawlist_has_text(dl, "81%"));
    assert(kui_ui::drawlist_has_text(dl, "−4%"));

    // Re-open version menu and click outside scrim to dismiss
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "version-chip")));
    evals_frame(s, ui, dl);
    assert(s.version_menu_open);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 900.0, y: 500.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 900.0, y: 500.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 900.0, y: 500.0, button: 1, clicks: 1, .. }, "");
    evals_frame(s, ui, dl);
    assert(!s.version_menu_open);

    // Open Model floating popover anchored under model-chip and switch to gemini-2.5-pro
    let mod_chip_b = ui.bounds_of(kui_evals::key(base, "model-chip"));
    assert(kui_ui::click_eid(ui, kui_evals::key(base, "model-chip")));
    evals_frame(s, ui, dl);
    assert(s.model_menu_open);
    let mod_menu_b = ui.bounds_of(kui_evals::key(base, "model-menu"));
    assert(mod_menu_b.size.width >= 240.0);
    assert(mod_menu_b.origin.y >= mod_chip_b.origin.y + mod_chip_b.size.height);

    assert(kui_ui::click_eid(ui, kui_evals::model_opt_eid(base, 2)));
    evals_frame(s, ui, dl);
    assert(!s.model_menu_open && s.model == "gemini-2.5-pro");
    assert(kui_ui::drawlist_has_text(dl, "$1.12"));
    assert(kui_ui::drawlist_has_text(dl, "−$0.66"));
    let ok_mod = match s.events[0] { SelectModel sm => sm.model == "gemini-2.5-pro", _ => false };
    assert(ok_mod);
}

fn test_shell_states_breakpoints_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // Verify builders: with_workspace, with_user, with_cases, standalone
    var custom = kui_evals::new("evals-custom")
        .with_workspace("Northwind")
        .with_user("Mina Park", "mina@nw.io");
    let cbase = kui_ui::eid_hash("evals-custom");
    let cshell_base = kui_evals::key(cbase, "shell");

    // Idle frames keep active_nav == 2 (fixes legacy active_nav = -1 bug!)
    evals_frame(custom, ui, dl, 1280.0, 820.0);
    evals_frame(custom, ui, dl, 1280.0, 820.0);
    assert(custom.shell.active_nav == 2);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Mina Park"));
    assert(kui_ui::drawlist_has_text(dl, "Prompts"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));

    // Clicking sidebar "Ticket triage" updates header title & emits Navigate
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(cshell_base, 106)));
    evals_frame(custom, ui, dl, 1280.0, 820.0);
    assert(custom.shell.active_nav == 6);
    assert(custom.prompt_name == "Ticket triage prompt");
    assert(kui_ui::drawlist_has_text(dl, "Ticket triage prompt"));
    assert(custom.events.len == 1);
    let ok_nav = match custom.events[0] { Navigate nv => nv.label == "Ticket triage", _ => false };
    assert(ok_nav);

    // Loading shimmer skeleton requests animation frame when !reduced_motion
    custom.set_loading(true);
    evals_frame(custom, ui, dl, 1280.0, 820.0);
    assert(ui.needs_redraw);
    assert(ui.bounds_of(kui_evals::key(cbase, "loading-skeleton")).size.height > 200.0);
    custom.set_loading(false);

    // Empty v1 state & "Add test case" CTA
    custom.set_empty(true);
    evals_frame(custom, ui, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "No test cases yet"));
    assert(kui_ui::drawlist_has_text(dl, "Add test case"));
    assert(!kui_ui::drawlist_has_text(dl, "current"));
    assert(kui_ui::click_eid(ui, kui_evals::key(cbase, "add-case-btn")));
    evals_frame(custom, ui, dl, 1280.0, 820.0);
    assert(!custom.empty);
    let ok_add = match custom.events[0] { AddCase => true, _ => false };
    assert(ok_add);

    // Mobile breakpoint (< 600px / < 680px): compact header hides "Last run...", clears mobile sidebar button, collapses inspector
    custom.select_case_and_inspect("TC-01", true);
    evals_frame(custom, ui, dl, 390.0, 780.0);
    evals_frame(custom, ui, dl, 390.0, 780.0);
    assert(custom.measured_width < 400.0);
    assert(!kui_ui::drawlist_has_text(dl, "Last run 2 hours ago"));
    assert(!kui_ui::drawlist_has_text(dl, "Grader rubric"));
    // Standalone + with_loading + with_empty + Dark/ZH localization
    var solo = kui_evals::standalone("evals-solo")
        .with_standalone(true)
        .with_cases(kui_evals::default_cases()[0..3]);
    evals_frame(solo, ui, dl, 960.0, 720.0);
    assert(solo.cases.len == 3);
    assert(!kui_ui::drawlist_has_text(dl, "Getting started"));

    var dark_zh = kui_evals::new("evals-zh").with_loading(false).with_empty(false);
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    evals_frame(dark_zh, ui, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "评测"));
    assert(kui_ui::drawlist_has_text(dl, "各版本通过率"));
    assert(kui_ui::drawlist_has_text(dl, "运行评测"));
    assert(kui_ui::drawlist_has_text(dl, "测试用例"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);
    ui.chinese = false;

    // Session-isolated demo previews[16] across two distinct preview slots
    var ui_a = kui_ui::Ui { preview_slot: 0, .. };
    var ui_b = kui_ui::Ui { preview_slot: 1, .. };
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.reduced_motion = true;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl);
    demo_frame(ui_b, dl);

    let dbase = kui_ui::eid_hash("evals");
    // Switch slot 0 to Fail filter and v10; slot 1 must stay on All filter and v12!
    assert(kui_ui::click_eid(ui_a, kui_evals::tab_eid(dbase, kui_evals::EvalFilter.Fail)));
    demo_frame(ui_a, dl);
    assert(kui_ui::click_eid(ui_a, kui_evals::key(dbase, "version-chip")));
    demo_frame(ui_a, dl);
    assert(kui_ui::click_eid(ui_a, kui_evals::ver_opt_eid(dbase, 10)));
    demo_frame(ui_a, dl);
    assert(kui_ui::drawlist_has_text(dl, "81%"));

    demo_frame(ui_b, dl);
    assert(kui_ui::drawlist_has_text(dl, "92%"));
    assert(kui_ui::drawlist_has_text(dl, "TC-01"));
}
