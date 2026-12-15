// Comprehensive parity tests for KUI `agent-monitor` (AgentMonitor):
//   - Direct port of Rust `duration_and_clock_formatters_match_compact_metrics` + rounding (`1850ms -> "1.9s"`)
//   - Direct port of Rust `approve_deny_pause_and_fold_transitions_work` + typed `AgentMonitorEvent` payloads
//   - Real paused clock accumulation (`paused_accum_secs`/`paused_since`): pause freezes clock without resetting to 8s,
//     resumes seamlessly, and auto-completes after 6.5s net active execution
//   - Folded bar hover tooltips (`pro_popover_presence`), latest-step dedup, `relative().top(lift)` lift, & `0.68` dimming
//   - Empty `steps` crash-safety & dynamic custom-step advancement (no hardcoded `i < 3`)
//   - Pre-render same-frame interactions, `pro_fold` step/log drawers, `.font_mono().truncate()` approval box,
//     `w_pct(frac)` time strip + `0.38`/`0.44` dimming, and `MonitorOutcome` `has_diff`/`has_outcome`
//   - Native keyboard (`Return` approve, `Escape` closes step drawer first then denies) + ARIA roles
//   - `loading` skeleton & RAF gating, `empty` state with `"Load release run"` CTA (EN/ZH), and `reduced_motion`
//   - Desktop 1280x720 & Mobile 390x844 layout (no overflow, `max_w(406.0)`, shadows) & `demo()` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_monitor;

fn monitor_frame(
    am: kui_agent_monitor::AgentMonitor&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = am.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().justify_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_monitor::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn hover_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx as i32; }
        idx += 1;
    }
    -1
}

// 1. Direct port of Rust `duration_and_clock_formatters_match_compact_metrics` + proper rounding (`1850ms -> "1.9s"`)
fn test_duration_and_clock_formatters_match_compact_metrics() {
    assert(kui_agent_monitor::format_step_duration(1800) == "1.8s");
    assert(kui_agent_monitor::format_step_duration(1850) == "1.9s");
    assert(kui_agent_monitor::format_step_duration(1849) == "1.8s");
    assert(kui_agent_monitor::format_step_duration(1950) == "2.0s");
    assert(kui_agent_monitor::format_step_duration(9950) == "10.0s");
    assert(kui_agent_monitor::format_step_duration(0) == "0.0s");
    assert(kui_agent_monitor::format_step_duration(-250) == "0.0s");
    assert(kui_agent_monitor::format_step_duration(19000) == "19s");
    assert(kui_agent_monitor::format_step_duration(64000) == "1:04");

    assert(kui_agent_monitor::format_live_clock(0) == "0:00");
    assert(kui_agent_monitor::format_live_clock(8) == "0:08");
    assert(kui_agent_monitor::format_live_clock(84) == "1:24");
    assert(kui_agent_monitor::format_live_clock(-5) == "0:00");

    assert(kui_agent_monitor::format_cost_usd(0.042, 3) == "$0.042");
    assert(kui_agent_monitor::format_cost_usd(0.042, 2) == "$0.04");
    assert(kui_agent_monitor::format_cost_usd(0.056, 2) == "$0.06");
}

// 2. Direct port of Rust `approve_deny_pause_and_fold_transitions_work` + typed event payloads
fn test_approve_deny_pause_and_fold_transitions_work() {
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var am = kui_agent_monitor::new("test-monitor");
    assert(am.state() == kui_agent_monitor::MonitorState.Waiting);
    assert(!am.is_folded());

    am.set_folded(true);
    assert(am.is_folded());
    am.set_folded(false);
    assert(!am.is_folded());

    assert(am.approve());
    assert(am.state() == kui_agent_monitor::MonitorState.Running);
    var any_running = false;
    let st_slice = am.steps();
    var idx: i64 = 0;
    while idx < st_slice.len {
        if st_slice[idx].state == kui_agent_monitor::MonitorStepState.Running {
            any_running = true;
        }
        idx += 1;
    }
    assert(any_running);
    assert(!am.approve()); // approving when not Waiting returns false

    am.pause();
    assert(am.state() == kui_agent_monitor::MonitorState.Paused);
    am.resume();
    assert(am.state() == kui_agent_monitor::MonitorState.Running);

    am.retry_or_replay();
    assert(am.state() == kui_agent_monitor::MonitorState.Waiting);
    assert(am.deny());
    assert(am.state() == kui_agent_monitor::MonitorState.Cancelled);
    assert(!am.deny()); // denying when not Waiting returns false

    // Check emitted event sequence & payloads
    let evs = am.events();
    assert(evs.len == 7);
    let ok0 = match evs[0] { FoldChanged fc => fc.folded, _ => false };
    let ok1 = match evs[1] { FoldChanged fc => !fc.folded, _ => false };
    let ok2 = match evs[2] { Approved ap => ap.ask.title == "Ready to ship release", _ => false };
    let ok3 = match evs[3] { Paused => true, _ => false };
    let ok4 = match evs[4] { Resumed => true, _ => false };
    let ok5 = match evs[5] { Retried => true, _ => false };
    let ok6 = match evs[6] { Denied dn => dn.ask.command == "gh release create v3.2.0 --latest --notes-file RELEASE.md", _ => false };
    assert(ok0 && ok1 && ok2 && ok3 && ok4 && ok5 && ok6);
}

// 3. Pause freezes live clock without resetting to 8s, resumes smoothly, and auto-completes after 6.5s net active time
fn test_pause_freezes_clock_without_reset_and_auto_completes() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var am = kui_agent_monitor::new("clock-monitor");
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "0:08"));
    assert(ui.needs_redraw); // Waiting ticks live clock

    // Advance 2.0s in Waiting -> 0:10
    kui_ui::advance_test_clock(2.0);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(abs(am.active_elapsed_secs(false) - 10.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "0:10"));

    // Click Approve -> same-frame transition to Running (`Pause` button appears immediately, `pro_swap_label` glides in `Running`)
    let base = kui_ui::eid_hash("clock-monitor");
    let app_b = ui.bounds_of(kui_agent_monitor::approve_btn_eid(base));
    click_at(ui, app_b.origin.x + app_b.size.width * 0.5, app_b.origin.y + app_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Running);
    assert(kui_ui::drawlist_has_text(dl, "Pause"));
    assert(find_node_by_eid(ui, kui_agent_monitor::pause_btn_eid(base)) >= 0);

    // Advance 2.0s while Running -> 0:12 (4.0s net active <= 6.5s, still Running; `pro_swap_label` settled on `Running`)
    kui_ui::advance_test_clock(2.0);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Running);
    assert(kui_ui::drawlist_has_text(dl, "Running"));
    assert(abs(am.active_elapsed_secs(false) - 12.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "0:12"));

    // Click Pause -> clock freezes at 0:12 (MUST NOT reset to 0:08!)
    let pause_b = ui.bounds_of(kui_agent_monitor::pause_btn_eid(base));
    click_at(ui, pause_b.origin.x + pause_b.size.width * 0.5, pause_b.origin.y + pause_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Paused);
    assert(abs(am.active_elapsed_secs(false) - 12.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "0:12"));
    assert(!kui_ui::drawlist_has_text(dl, "0:08"));

    // Advance 10.0s while Paused -> STILL frozen at 0:12, NOT 0:08, NOT 0:22, and NOT auto-finished!
    hover_at(ui, 4.0, 4.0);
    kui_ui::advance_test_clock(10.0);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.8);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Paused);
    assert(abs(am.active_elapsed_secs(false) - 12.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "0:12"));
    assert(!ui.needs_redraw); // Paused stops idle RAF once transitions settle!

    // Click Resume -> continues cleanly from 0:12
    let resume_b = ui.bounds_of(kui_agent_monitor::resume_btn_eid(base));
    click_at(ui, resume_b.origin.x + resume_b.size.width * 0.5, resume_b.origin.y + resume_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Running);
    assert(abs(am.active_elapsed_secs(false) - 12.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "0:12"));

    // Advance 1.5s -> 0:13 (5.5s net <= 6.5s -> still Running)
    kui_ui::advance_test_clock(1.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Running);
    assert(kui_ui::drawlist_has_text(dl, "0:13"));

    // Advance 1.5s -> 7.0s net > 6.5s -> auto-completes to Finished (all 5 steps Done, outcome banner + diff + 19s)
    kui_ui::advance_test_clock(1.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Finished);
    assert(kui_ui::drawlist_has_text(dl, "v3.2.0 is live · 14 changes shipped"));
    assert(kui_ui::drawlist_has_text(dl, "+142"));
    assert(kui_ui::drawlist_has_text(dl, "-28"));
    assert(kui_ui::drawlist_has_text(dl, "19s"));

    // Settle transitions -> Finished stops continuous RAF!
    kui_ui::advance_test_clock(0.6);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.6);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);
}

// 4. Folded bar hover tooltips, latest-step deduplication, `relative().top(lift)`, and `0.68` dimming
fn test_folded_bar_latest_dedup_tooltip_lift_and_dimming() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    // Approve first so `ship` (github, 2.1s) is Running -> must REPLACE earlier `diff` (github, 2.4s) at slot 1!
    var am = kui_agent_monitor::new("fold-monitor").with_default_folded(true);
    assert(am.approve());

    let dedup = kui_agent_monitor::collect_folded_tools(am.steps());
    assert(dedup.len == 3);
    assert(dedup[0].id == "issues");
    assert(dedup[1].id == "ship"); // LATEST github step, NOT `diff`!
    assert(dedup[2].id == "notes");

    monitor_frame(am, ui, dl, 1280.0, 720.0);
    let base = kui_ui::eid_hash("fold-monitor");
    let t0_idx = find_node_by_eid(ui, kui_agent_monitor::ftool_eid(base, 0));
    let t1_idx = find_node_by_eid(ui, kui_agent_monitor::ftool_eid(base, 1));
    let t2_idx = find_node_by_eid(ui, kui_agent_monitor::ftool_eid(base, 2));
    assert(t0_idx >= 0 && t1_idx >= 0 && t2_idx >= 0);

    // Non-last folded icons dimmed to 0.68, last icon at 1.0
    assert(abs(ui.nodes[t0_idx].style.opacity - 0.68) < 0.01);
    assert(abs(ui.nodes[t1_idx].style.opacity - 0.68) < 0.01);
    assert(abs(ui.nodes[t2_idx].style.opacity - 1.0) < 0.01);

    // No tooltip visible before hover
    assert(find_node_by_eid(ui, kui_agent_monitor::ftool_tip_eid(base, 1)) < 0);

    // Hover tool icon 1 (`ship`) -> restores full opacity 1.0, shows tooltip with latest label + duration, lifts via relative top!
    let t1_b = ui.bounds_of(kui_agent_monitor::ftool_eid(base, 1));
    hover_at(ui, t1_b.origin.x + t1_b.size.width * 0.5, t1_b.origin.y + t1_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.12);
    monitor_frame(am, ui, dl, 1280.0, 720.0);

    let t1_hov_idx = find_node_by_eid(ui, kui_agent_monitor::ftool_eid(base, 1));
    let tip1_idx = find_node_by_eid(ui, kui_agent_monitor::ftool_tip_eid(base, 1));
    assert(t1_hov_idx >= 0 && tip1_idx >= 0);
    assert(abs(ui.nodes[t1_hov_idx].style.opacity - 1.0) < 0.01);
    assert(ui.nodes[t1_hov_idx].style.position == kui_ui::Position.Relative);
    assert(ui.nodes[t1_hov_idx].style.inset_top < -0.5);
    assert(ui.nodes[t1_hov_idx].style.margin.top == 0.0); // NO margin-top layout shift!
    assert(kui_ui::drawlist_has_text(dl, "Publishing release v3.2.0"));
    assert(kui_ui::drawlist_has_text(dl, "2.1s"));
    assert(!kui_ui::drawlist_has_text(dl, "Compared v3.1…main"));

    // Click folded bar -> unfolds on the SAME frame!
    let bar_b = ui.bounds_of(kui_agent_monitor::folded_bar_eid(base));
    click_at(ui, bar_b.origin.x + 12.0, bar_b.origin.y + bar_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(!am.is_folded());
    assert(find_node_by_eid(ui, kui_agent_monitor::card_eid(base)) >= 0);
}

// 5. Empty `steps` safety & dynamic custom-step sync (no hardcoded `i < 3`)
fn test_empty_steps_safety_and_custom_step_advancement() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    let no_steps: kui_agent_monitor::MonitorStep[..1] = [];
    var am_empty = kui_agent_monitor::new("empty-steps-mon")
        .with_steps(no_steps)
        .with_state(kui_agent_monitor::MonitorState.Running)
        .without_outcome();
    // Running with motion enabled uses per-codepoint `pro_shimmer_text`; Paused renders contiguous "Working…"
    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "0/0"));
    assert(kui_ui::drawlist_has_text(dl, "W"));
    am_empty.pause();
    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Working…"));

    // Render empty steps folded, Waiting, and Finished (without_outcome fallback, no diff!)
    am_empty.set_folded(true);
    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    am_empty.set_folded(false);

    var am_wait_empty = kui_agent_monitor::new("wait-empty-mon")
        .with_steps(no_steps)
        .without_outcome();
    assert(am_wait_empty.approve());
    assert(am_wait_empty.state() == kui_agent_monitor::MonitorState.Finished);
    monitor_frame(am_wait_empty, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Run finished cleanly"));
    assert(!kui_ui::drawlist_has_text(dl, "+142"));

    // Custom 2-step run: [Running, Queued] -> approve() marks step 0 Done and step 1 Running dynamically!
    var custom: kui_agent_monitor::MonitorStep[..4] = [];
    custom.push(
        kui_agent_monitor::step_new("plan", "Planned migration", kui_agent_monitor::MonitorStepState.Running)
            .with_took_ms(900),
    );
    custom.push(
        kui_agent_monitor::step_new("apply", "Applying migration", kui_agent_monitor::MonitorStepState.Queued)
            .with_took_ms(1400),
    );
    var am_custom = kui_agent_monitor::new("custom-steps-mon")
        .with_agent(kui_agent_monitor::agent_new("Custom Bot").with_role("DB agent", "数据库代理"))
        .with_steps(custom)
        .with_outcome(kui_agent_monitor::outcome_new("Migrated cleanly"));
    assert(am_custom.approve());
    assert(am_custom.state() == kui_agent_monitor::MonitorState.Running);
    let cs = am_custom.steps();
    assert(cs.len == 2);
    assert(cs[0].state == kui_agent_monitor::MonitorStepState.Done);
    assert(cs[1].state == kui_agent_monitor::MonitorStepState.Running);

    monitor_frame(am_custom, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Custom Bot"));
    assert(kui_ui::drawlist_has_text(dl, "1/2"));
    // Pausing disables shimmer so contiguous active label "Applying migration" is drawn in one run
    am_custom.pause();
    monitor_frame(am_custom, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Applying migration"));
}

// 6. Monospace truncated approval box, step/segment dimming (`0.44`/`0.38`), `pro_fold` step drawer & trace log
fn test_approval_mono_truncate_drawers_and_dimming() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var am = kui_agent_monitor::new("drawer-monitor");
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    let base = kui_ui::eid_hash("drawer-monitor");

    // Verify monospace + truncate on approval command text
    let cmd_idx = find_node_by_eid(ui, kui_agent_monitor::ask_cmd_eid(base));
    assert(cmd_idx >= 0);
    assert(ui.nodes[cmd_idx].style.font_family == kui_ui::FontFamily.Mono);
    assert(ui.nodes[cmd_idx].style.truncate);

    // Verify completed step list negative horizontal inset `mx(-4.0)` aligns cleanly on BOTH sides of card (1px border + 15px pad - 4px = 12px)
    let card_b = ui.bounds_of(kui_agent_monitor::card_eid(base));
    let row0_b = ui.bounds_of(kui_agent_monitor::step_row_eid(base, "issues"));
    assert(abs((row0_b.origin.x - card_b.origin.x) - 12.0) < 0.5);
    assert(abs(row0_b.size.width - (card_b.size.width - 24.0)) < 0.5);

    // Click first completed step row (`issues`) -> drawer opens on SAME frame, other rows dim to 0.44, segments to 0.38!
    click_at(ui, row0_b.origin.x + row0_b.size.width * 0.5, row0_b.origin.y + row0_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    let open_id, has_open = am.open_step();
    assert(has_open && open_id == "issues");
    assert(find_node_by_eid(ui, kui_agent_monitor::step_fold_eid(base, "issues")) >= 0);

    let row0_idx = find_node_by_eid(ui, kui_agent_monitor::step_row_eid(base, "issues"));
    let row1_idx = find_node_by_eid(ui, kui_agent_monitor::step_row_eid(base, "diff"));
    let seg0_idx = find_node_by_eid(ui, kui_agent_monitor::seg_eid(base, "issues"));
    let seg1_idx = find_node_by_eid(ui, kui_agent_monitor::seg_eid(base, "diff"));
    assert(abs(ui.nodes[row0_idx].style.opacity - 1.0) < 0.01);
    assert(abs(ui.nodes[row1_idx].style.opacity - 0.44) < 0.01);
    assert(abs(ui.nodes[seg0_idx].style.opacity - 1.0) < 0.01);
    assert(abs(ui.nodes[seg1_idx].style.opacity - 0.38) < 0.01);

    // Advance 0.30s for pro_fold to expand fully -> fact cells & output visible
    kui_ui::advance_test_clock(0.30);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Linear"));
    assert(kui_ui::drawlist_has_text(dl, "#1"));
    assert(kui_ui::drawlist_has_text(dl, "linear issues list --milestone v3.2 -> 14 closed"));

    // Click time-strip segment for `diff` -> switches open step drawer to `diff` on SAME frame!
    let seg1_b = ui.bounds_of(kui_agent_monitor::seg_eid(base, "diff"));
    click_at(ui, seg1_b.origin.x + seg1_b.size.width * 0.5, seg1_b.origin.y + seg1_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    let open_id2, has_open2 = am.open_step();
    assert(has_open2 && open_id2 == "diff");

    // Click Log toggle -> trace log drawer opens via pro_fold on SAME frame, and closes cleanly after 0.6s!
    let log_b = ui.bounds_of(kui_agent_monitor::open_log_btn_eid(base));
    click_at(ui, log_b.origin.x + log_b.size.width * 0.5, log_b.origin.y + log_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.is_log_open());
    assert(find_node_by_eid(ui, kui_agent_monitor::trace_log_fold_eid(base)) >= 0);

    // Click Fold away button -> folds card into slim bar on SAME frame!
    let fold_b = ui.bounds_of(kui_agent_monitor::fold_away_eid(base));
    click_at(ui, fold_b.origin.x + fold_b.size.width * 0.5, fold_b.origin.y + fold_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.is_folded());
    assert(find_node_by_eid(ui, kui_agent_monitor::folded_bar_eid(base)) >= 0);
}

// 7. Native keyboard shortcuts (`Return` approve, `Escape` closes step drawer first then denies) & ARIA roles
fn test_keyboard_return_escape_and_aria() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var am = kui_agent_monitor::new("kb-monitor");
    am.toggle_step_inspected("diff");
    monitor_frame(am, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("kb-monitor");
    let root_idx = find_node_by_eid(ui, base);
    let status_idx = find_node_by_eid(ui, kui_agent_monitor::hdr_status_eid(base));
    let strip_idx = find_node_by_eid(ui, kui_agent_monitor::time_strip_eid(base));
    let app_idx = find_node_by_eid(ui, kui_agent_monitor::approve_btn_eid(base));
    assert(root_idx >= 0 && ui.nodes[root_idx].style.role == kgpui::Role.Group);
    assert(status_idx >= 0 && ui.nodes[status_idx].style.role == kgpui::Role.Status);
    assert(strip_idx >= 0 && ui.nodes[strip_idx].style.role == kgpui::Role.Image);
    assert(app_idx >= 0 && ui.nodes[app_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[app_idx].style.tab_index == 0 && ui.nodes[app_idx].style.has_focus_ring);

    // 1st Escape: closes open step drawer ONLY, remains Waiting!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    let _, still_open = am.open_step();
    assert(!still_open);
    assert(am.state() == kui_agent_monitor::MonitorState.Waiting);

    // 2nd Escape: now denies approval gate -> Cancelled!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Cancelled);

    // Replay back to Waiting, then press Return -> approves -> Running!
    am.retry_or_replay();
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Waiting);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Return");
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Running);
}

// 8. Loading skeleton, Empty state ("Load release run" CTA), ZH localization, & Reduced motion
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    // Loading state requests RAF when motion enabled, stops RAF when reduced_motion = true
    var am_load = kui_agent_monitor::new("load-monitor").with_loading(true);
    monitor_frame(am_load, ui, dl, 1280.0, 720.0);
    let lbase = kui_ui::eid_hash("load-monitor");
    let lcard_b = ui.bounds_of(kui_agent_monitor::loading_card_eid(lbase));
    assert(lcard_b.size.width > 300.0 && lcard_b.size.width <= 384.5);
    assert(lcard_b.size.height >= 120.0);
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    monitor_frame(am_load, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Empty state renders EN & ZH and CTA clears `empty` on click!
    ui.reduced_motion = false;
    var am_empty = kui_agent_monitor::new("empty-monitor").with_empty(true);
    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    let ebase = kui_ui::eid_hash("empty-monitor");
    assert(find_node_by_eid(ui, kui_agent_monitor::empty_card_eid(ebase)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No active agent run"));
    assert(kui_ui::drawlist_has_text(dl, "Load release run"));

    ui.chinese = true;
    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "暂无运行中的智能体"));
    assert(kui_ui::drawlist_has_text(dl, "加载发布任务"));
    ui.chinese = false;

    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    let cta_b = ui.bounds_of(kui_agent_monitor::start_monitor_eid(ebase));
    click_at(ui, cta_b.origin.x + cta_b.size.width * 0.5, cta_b.origin.y + cta_b.size.height * 0.5);
    monitor_frame(am_empty, ui, dl, 1280.0, 720.0);
    assert(!am_empty.is_empty());
    assert(find_node_by_eid(ui, kui_agent_monitor::card_eid(ebase)) >= 0);

    // Reduced motion freezes elapsed at base_elapsed_secs, suppresses live RAF, and suppresses auto-complete
    ui.reduced_motion = true;
    var am_rm = kui_agent_monitor::new("rm-monitor");
    assert(am_rm.approve());
    kui_ui::advance_test_clock(12.0);
    monitor_frame(am_rm, ui, dl, 1280.0, 720.0);
    assert(am_rm.state() == kui_agent_monitor::MonitorState.Running);
    assert(abs(am_rm.active_elapsed_secs(true) - 8.0) < 0.01);
    assert(kui_ui::drawlist_has_text(dl, "0:08"));
    assert(!ui.needs_redraw);
}

// 9. Desktop 1280x720 & Mobile 390x844 layout + `demo()` session isolation across `preview_slot`
fn test_desktop_mobile_layout_and_demo_session_isolation() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x720 Light
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    demo_frame(ui_a, dl_a, 1280.0, 720.0);

    let base_a = kui_ui::eid_hash("agent-monitor");
    let card_a_b = ui_a.bounds_of(kui_agent_monitor::card_eid(base_a));
    assert(abs(card_a_b.size.width - 406.0) < 1.0);
    assert(abs(card_a_b.origin.x - 437.0) < 1.0);
    assert(dl_a.shadows.len > 0);
    assert(kui_ui::drawlist_has_text(dl_a, "Claude Opus 5.5"));
    assert(kui_ui::drawlist_has_text(dl_a, "Ready to ship release"));
    assert(kui_ui::drawlist_has_text(dl_a, "Collected 14 issues"));
    assert(kui_ui::drawlist_has_text(dl_a, "Approve"));

    // Verify time strip fits completely inside card without overflow
    let strip_a_b = ui_a.bounds_of(kui_agent_monitor::time_strip_eid(base_a));
    let stub_a_b = ui_a.bounds_of(kui_agent_monitor::waiting_stub_eid(base_a));
    assert(strip_a_b.size.width <= card_a_b.size.width - 29.0);
    assert(stub_a_b.origin.x + stub_a_b.size.width <= strip_a_b.origin.x + strip_a_b.size.width + 1.0);

    // Mobile 390x844 Dark (session slot 1)
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    demo_frame(ui_b, dl_b, 390.0, 844.0);

    let base_b = kui_ui::eid_hash("agent-monitor-1");
    let card_b_b = ui_b.bounds_of(kui_agent_monitor::card_eid(base_b));
    let strip_b_b = ui_b.bounds_of(kui_agent_monitor::time_strip_eid(base_b));
    let stub_b_b = ui_b.bounds_of(kui_agent_monitor::waiting_stub_eid(base_b));
    assert(card_b_b.size.width > 340.0 && card_b_b.size.width <= 390.0);
    assert(stub_b_b.origin.x + stub_b_b.size.width <= strip_b_b.origin.x + strip_b_b.size.width + 1.0);

    // Approve in session A (slot 0) -> session B (slot 1) MUST remain in Waiting ("Needs you")!
    let app_a_b = ui_a.bounds_of(kui_agent_monitor::approve_btn_eid(base_a));
    click_at(ui_a, app_a_b.origin.x + app_a_b.size.width * 0.5, app_a_b.origin.y + app_a_b.size.height * 0.5);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Pause"));
    kui_ui::advance_test_clock(0.20);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 390.0, 844.0);

    assert(kui_ui::drawlist_has_text(dl_a, "Running"));
    assert(kui_ui::drawlist_has_text(dl_b, "Needs you"));

    // Fresh Ui on slot 0 cleanly re-initializes to Waiting via `begin_demo`!
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Needs you"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "Approve"));
}

// 10. Failed state (`with_error`), detail-less step `"Completed cleanly."` fallback, Cancel & Replay clicks
fn test_failed_state_detail_fallback_cancel_and_replay() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);

    var custom_steps: kui_agent_monitor::MonitorStep[..4] = [];
    custom_steps.push(
        kui_agent_monitor::step_new("build", "Built container", kui_agent_monitor::MonitorStepState.Done)
            .with_kind(kui_agent_monitor::MonitorStepKind.Edit)
            .with_took_ms(1850),
    );
    custom_steps.push(
        kui_agent_monitor::step_new("push", "Pushed image", kui_agent_monitor::MonitorStepState.Failed)
            .with_kind(kui_agent_monitor::MonitorStepKind.Web)
            .with_took_ms(4100),
    );

    var am = kui_agent_monitor::new("fail-monitor")
        .with_state(kui_agent_monitor::MonitorState.Failed)
        .with_error("TLS handshake timed out")
        .with_cost(0.128)
        .with_steps(custom_steps);
    am.toggle_step_inspected("build");
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.30);
    monitor_frame(am, ui, dl, 1280.0, 720.0);

    assert(kui_ui::drawlist_has_text(dl, "Failed"));
    assert(kui_ui::drawlist_has_text(dl, "TLS handshake timed out"));
    assert(kui_ui::drawlist_has_text(dl, "$0.128"));
    assert(kui_ui::drawlist_has_text(dl, "1.9s"));
    assert(kui_ui::drawlist_has_text(dl, "Completed cleanly."));
    assert(kui_ui::drawlist_has_text(dl, "Agent tool"));
    assert(kui_ui::drawlist_has_text(dl, "Replay run"));

    // Click Replay run -> resets to default release run in Waiting on SAME frame!
    let base = kui_ui::eid_hash("fail-monitor");
    let rep_b = ui.bounds_of(kui_agent_monitor::replay_btn_eid(base));
    click_at(ui, rep_b.origin.x + rep_b.size.width * 0.5, rep_b.origin.y + rep_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Waiting);
    assert(am.steps().len == 5);
    assert(kui_ui::drawlist_has_text(dl, "Approve"));

    // Approve -> Pause -> Cancel -> Cancelled on SAME frame!
    assert(am.approve());
    am.pause();
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    let can_p_b = ui.bounds_of(kui_agent_monitor::cancel_paused_btn_eid(base));
    click_at(ui, can_p_b.origin.x + can_p_b.size.width * 0.5, can_p_b.origin.y + can_p_b.size.height * 0.5);
    monitor_frame(am, ui, dl, 1280.0, 720.0);
    assert(am.state() == kui_agent_monitor::MonitorState.Cancelled);
    assert(kui_ui::drawlist_has_text(dl, "Run stopped before shipping"));
}

fn main() {
    test_duration_and_clock_formatters_match_compact_metrics();
    test_approve_deny_pause_and_fold_transitions_work();
    test_pause_freezes_clock_without_reset_and_auto_completes();
    test_folded_bar_latest_dedup_tooltip_lift_and_dimming();
    test_empty_steps_safety_and_custom_step_advancement();
    test_approval_mono_truncate_drawers_and_dimming();
    test_keyboard_return_escape_and_aria();
    test_loading_empty_and_reduced_motion();
    test_desktop_mobile_layout_and_demo_session_isolation();
    test_failed_state_detail_fallback_cancel_and_replay();
    print("agent_monitor_test: ALL 10 TESTS PASSED\n");
}
