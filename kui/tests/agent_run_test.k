import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_run;

fn run_frame(
    s: kui_agent_run::AgentRunScreen&,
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

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_run::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return true; }
    }
    false
}

// 1. Exact parity with Rust unit tests: diff_review_accept_reject_and_undo_reconstructs_text
//    and run_state_machine_pauses_at_approval_and_completes_or_stops.
fn test_diff_review_and_run_state_machine() {
    var draft = kui_agent_run::default_run_draft();
    assert(draft.total_hunks() == 9);
    assert(draft.pending_count() == 9);

    draft.accept_all();
    assert(draft.pending_count() == 0);
    assert(
        draft.committed_text()[..] ==
        "Revenue grew 21% in Q3 to $4.3M, driven by six new enterprise customers. Churn fell to 1.8%, and the pipeline supports raising the Q4 target by 5%."
    );
    assert(draft.committed_text()[..] == draft.suggested_text()[..]);

    draft.reset_all();
    assert(draft.pending_count() == 9);
    draft.accept_hunk(0);
    draft.reject_hunk(1);
    assert(draft.pending_count() == 7);

    draft.reject_all();
    assert(draft.pending_count() == 0);
    draft.reset_all();
    draft.reject_all();
    assert(draft.committed_text()[..] == draft.original_text()[..]);

    // State machine: Steps 1 -> 2 -> 3 -> 4 (Waiting)
    var steps = kui_agent_run::default_run_steps();
    assert(steps.len == 5);
    assert(steps[0].status == kui_agent_run::RunStepStatus.Active);
    assert(steps[0].calls[0].done && !steps[0].calls[1].done);

    assert(kui_agent_run::advance_run_step(steps) == kui_agent_run::RunPhase.Running);
    assert(steps[0].status == kui_agent_run::RunStepStatus.Done);
    assert(steps[0].calls[1].done);
    assert(steps[1].status == kui_agent_run::RunStepStatus.Active);
    assert(kui_agent_run::advance_run_step(steps) == kui_agent_run::RunPhase.Running);
    assert(steps[2].status == kui_agent_run::RunStepStatus.Active);
    assert(kui_agent_run::advance_run_step(steps) == kui_agent_run::RunPhase.Waiting);
    assert(steps[3].status == kui_agent_run::RunStepStatus.Waiting);

    // Branch A: Deny stops at Step 4
    var denied_steps = steps;
    let d_ok, d_id = kui_agent_run::deny_waiting_step(denied_steps, "step-4");
    assert(d_ok && d_id == "step-4");
    assert(denied_steps[3].status == kui_agent_run::RunStepStatus.Failed);
    assert(denied_steps[3].approval.decision == kui_agent_run::ApprovalDecision.Denied);

    // Branch B: Approve continues to Step 5 (c5-cal still spinning) and finishes Done
    let a_ok, a_id, a_phase = kui_agent_run::approve_waiting_step(steps, "step-4");
    assert(a_ok && a_id == "step-4" && a_phase == kui_agent_run::RunPhase.Running);
    assert(steps[3].status == kui_agent_run::RunStepStatus.Done);
    assert(steps[4].status == kui_agent_run::RunStepStatus.Active);
    assert(!steps[4].calls[0].done);
    assert(kui_agent_run::advance_run_step(steps) == kui_agent_run::RunPhase.Done);
    for st in steps {
        assert(st.status == kui_agent_run::RunStepStatus.Done);
    }
    assert(steps[4].calls[0].done);

    // Default files & builders sanity
    let files = kui_agent_run::default_run_files();
    assert(files.len == 3);
    assert(files[0].name == "board-memo-q3.md" && files[0].kind == kui_agent_run::RunFileKind.Document);
    assert(files[1].name == "q3-revenue.csv" && files[1].kind == kui_agent_run::RunFileKind.Sheet);
    assert(files[2].name == "churn-chart.png" && files[2].kind == kui_agent_run::RunFileKind.Image);

    let custom = kui_agent_run::new("custom-run")
        .with_title("Custom Goal")
        .with_agent("Custom Agent")
        .with_workspace("Fieldwork")
        .with_user("Maya Lin", "maya@acme.com")
        .with_auto_run(false)
        .with_standalone(true);
    assert(custom.title == "Custom Goal" && custom.agent == "Custom Agent");
    assert(custom.workspace == "Fieldwork" && custom.user_name == "Maya Lin" && custom.user_email == "maya@acme.com");
    assert(!custom.auto_run && custom.standalone);
}

// 2. Responsive Layout: Desktop (1280x760), Medium (800x760 < 860), Mobile (390x760 < 680),
//    Ultra-compact (< 310 2x2 Hero Figures), and Standalone (>= 760 vs < 760).
fn test_responsive_desktop_medium_mobile_and_standalone_layouts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_run::new("agent-run").with_auto_run(false);
    let base = kui_ui::eid_hash("agent-run");
    let shell_id = kui_agent_run::key(base, "shell");

    // Desktop 1280x760: sidebar (272px) + center page + right inspector (316px)
    run_frame(s, ui, dl, 1280.0, 760.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(shell_id, "side-pane")));
    assert(abs(ui.bounds_of(kui_ui::eid_child(shell_id, "side-pane")).size.width - 272.0) < 0.5);
    assert(has_node_eid(ui, kui_ui::eid_child(shell_id, "fold-panel")));
    let page_b = ui.bounds_of(kui_agent_run::key(base, "page"));
    assert(page_b.size.width > 650.0);
    assert(kui_ui::drawlist_has_text(dl, "Agents"));
    assert(kui_ui::drawlist_has_text(dl, "Prepare the Q3 board update"));
    assert(kui_ui::drawlist_has_text(dl, "Needs your input"));
    assert(kui_ui::drawlist_has_text(dl, "Nothing needs you yet"));
    assert(kui_ui::drawlist_has_text(dl, "Draft"));
    assert(kui_ui::drawlist_has_text(dl, "Files"));
    assert(kui_ui::drawlist_has_text(dl, "board-memo-q3.md"));
    // Deleted hunks render strikethrough bars!
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "hunk-strike"), 0)));
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "hunk-strike"), 7)));

    // Medium 800x760 (< 860): sidebar visible, inspector hidden, center column keeps generous width
    run_frame(s, ui, dl, 800.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    run_frame(s, ui, dl, 800.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(shell_id, "side-pane")));
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_id, "fold-panel")));
    assert(!kui_ui::drawlist_has_text(dl, "Nothing needs you yet"));
    assert(ui.bounds_of(kui_agent_run::key(base, "page")).size.width > 480.0);

    // Mobile 390x760 (< 680): inline sidebar hidden, inspector hidden, center column fills width!
    run_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_id, "side-pane")));
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_id, "fold-panel")));
    assert(has_node_eid(ui, kui_ui::eid_child(shell_id, "mobile-open")));
    let mob_page_b = ui.bounds_of(kui_agent_run::key(base, "page"));
    assert(mob_page_b.size.width > 350.0 && mob_page_b.size.width <= 390.0);
    assert(kui_ui::drawlist_has_text(dl, "Prepare the Q3 board update"));
    assert(kui_ui::drawlist_has_text(dl, "Plan"));

    // Clicking mobile-open opens slide-over sidebar drawer
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_id, "mobile-open")));
    run_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    run_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(has_node_eid(ui, kui_ui::eid_child(shell_id, "drawer-body")));
    kui_ui::press_key(ui, "Escape");
    run_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // Standalone desktop (>= 760) shows 356px panel; wide main_w (>= 860) shows Started 9:10 AM
    var st_wide = kui_agent_run::new("st-wide").with_standalone(true).with_auto_run(false);
    let sw_base = kui_ui::eid_hash("st-wide");
    run_frame(st_wide, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_agent_run::key(sw_base, "standalone-panel")));
    assert(abs(ui.bounds_of(kui_agent_run::key(sw_base, "standalone-panel")).size.width - 356.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Started 9:10 AM"));

    // Standalone narrow (< 760 & < 310 compact): hides panel, hides Runs breadcrumb, renders 2x2 Hero Figures grid!
    run_frame(st_wide, ui, dl, 300.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_run::key(sw_base, "standalone-panel")));
    assert(!has_node_eid(ui, kui_agent_run::key(sw_base, "crumb-runs")));
    assert(has_node_eid(ui, kui_agent_run::key(sw_base, "hero-figures-grid")));
}

// 3. Motion & Reduced-Motion: pro_fold on tool call & group & hunk bar, pro_phase on options menu,
//    pro_timed_toast auto-dismiss, and instant snap under ui.reduced_motion = true.
fn test_motion_fold_phase_toast_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_run::new("motion-run").with_auto_run(false);
    let base = kui_ui::eid_hash("motion-run");
    run_frame(s, ui, dl, 1280.0, 760.0);

    // Expand tool call c1-rev (scroll activity feed into view first) and verify pro_fold grows smoothly
    let c1_head = kui_ui::eid_child(kui_agent_run::key(base, "rcall-head"), "c1-rev");
    let c1_fold_wrap = kui_ui::eid_child(kui_ui::eid_child(kui_agent_run::key(base, "rcall-fold"), "c1-rev"), "wrap");
    let scroll_b = ui.bounds_of(kui_agent_run::key(base, "run-scroll"));
    kui_ui::wheel_at(ui, scroll_b.origin.x + 120.0, scroll_b.origin.y + 120.0, -12.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, c1_fold_wrap));
    assert(kui_ui::click_eid(ui, c1_head));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_call_expanded("c1-rev"));
    kui_ui::advance_test_clock(0.05);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let mid_h = ui.bounds_of(c1_fold_wrap).size.height;
    kui_ui::advance_test_clock(0.50);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let full_h = ui.bounds_of(c1_fold_wrap).size.height;
    assert(mid_h > 0.0 && full_h > mid_h);

    // Scroll slightly further so Copy arguments button inside expanded call is cleanly visible, then click it
    kui_ui::wheel_at(ui, scroll_b.origin.x + 120.0, scroll_b.origin.y + 120.0, -5.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let cpa_id = kui_ui::eid_child(kui_agent_run::key(base, "cp-args"), "c1-rev");
    assert(kui_ui::click_eid(ui, cpa_id));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.clipboard_buf[..] == s.steps[0].calls[0].args);
    assert(ui.clipboard_pending);
    assert(has_node_eid(ui, kui_agent_run::key(base, "run-toast")));
    // Advance clock through toast entrance (0.22s ease-out) and verify visible text & slide-up
    kui_ui::advance_test_clock(0.05);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let toast_y_mid = ui.bounds_of(kui_agent_run::key(base, "run-toast")).origin.y;
    kui_ui::advance_test_clock(0.25);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let toast_y_settled = ui.bounds_of(kui_agent_run::key(base, "run-toast")).origin.y;
    assert(toast_y_settled < toast_y_mid);
    assert(kui_ui::drawlist_has_text(dl, "Copied arguments"));

    // Copy checkmark stays alive before 1.6s and requests frames, then expires after 1.6s; toast expires after 2.60s
    kui_ui::advance_test_clock(0.70);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_agent_run::key(base, "run-toast")));
    kui_ui::advance_test_clock(1.80);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_run::key(base, "run-toast")));

    // Activity group collapse/expand via pro_fold
    let grp1_head = kui_ui::eid_child(kui_agent_run::key(base, "grp-head"), "step-1");
    let grp1_wrap = kui_ui::eid_child(kui_ui::eid_child(kui_agent_run::key(base, "grp-fold"), "step-1"), "wrap");
    let grp_open_h = ui.bounds_of(grp1_wrap).size.height;
    assert(kui_ui::click_eid(ui, grp1_head));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_group_collapsed("step-1"));
    kui_ui::advance_test_clock(0.06);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let grp_mid_h = ui.bounds_of(grp1_wrap).size.height;
    assert(grp_mid_h > 0.0 && grp_mid_h < grp_open_h);
    kui_ui::advance_test_clock(0.60);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, grp1_wrap));

    // Options popover via pro_phase
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "run-more-btn")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.options_open && has_node_eid(ui, kui_agent_run::key(base, "run-options-pop")));

    // Under reduced_motion, hunk bar folds open immediately in 1 frame (no partial-height lag)
    ui.reduced_motion = true;
    kui_ui::press_key(ui, "Escape");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.options_open && !has_node_eid(ui, kui_agent_run::key(base, "run-options-pop")));

    let h0_id = kui_ui::eid_index(kui_agent_run::key(base, "hunk"), 0);
    assert(kui_ui::click_eid(ui, h0_id));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_hunk == 0);
    assert(has_node_eid(ui, kui_agent_run::key(base, "hunk-acc")));
    assert(kui_ui::drawlist_has_text(dl, "Change #1"));
}

// 4. Full Interactions: Hunk review (click + y/n + Accept all + Reject all + Undo),
//    Approval workflow (auto-run -> Step 4 Waiting -> Review link -> Approve/Deny/Cmd+Enter -> Done),
//    File tabs (ordered open, Sheet cell select, Image gradient chart, Left/Right/Backspace, close-all folds panel),
//    Inspector toggle, Jump to approval guard, Loading/Empty/Chinese, and Demo session isolation.
fn test_full_interactions_tabs_approvals_keyboard_and_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_run::new("inter-run");
    let base = kui_ui::eid_hash("inter-run");
    let shell_id = kui_agent_run::key(base, "shell");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Running);

    // Breadcrumb "Runs" click emits Navigate("Runs")
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "crumb-runs")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run::AgentRunEventKind.Navigate && s.events[0].payload == "Runs");

    // Inline hunk review: click hunk 0 -> press 'y' -> click hunk 1 -> press 'n'
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "hunk"), 0)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_hunk == 0);
    kui_ui::press_key(ui, "y");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_hunk == -1 && s.draft.pending_count() == 8);

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "hunk"), 1)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "n");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_hunk == -1 && s.draft.pending_count() == 7);

    // Accept all -> Undo -> Reject all -> Undo
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "dfc-accept-all")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft.pending_count() == 0);
    assert(kui_ui::drawlist_has_text(dl, "All changes reviewed"));
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "dfc-undo")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft.pending_count() == 9);
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "dfc-reject-all")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft.pending_count() == 0 && s.draft.committed_text()[..] == s.draft.original_text()[..]);
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "dfc-undo")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft.pending_count() == 9);

    // File chips open ordered tabs: Sheet (idx 1) then Image (idx 2)
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "fchip"), 1)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tabs.len == 2 && s.active_tab == 1 && s.tabs[1].is_file && s.tabs[1].file_idx == 1);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run::AgentRunEventKind.FileOpened && s.events[0].payload == "q3-revenue.csv");
    assert(kui_ui::drawlist_has_text(dl, "$1,310,000"));

    // Click cell (2, 1) -> formula bar updates to B3 / $1,570,000
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "cell"), 2 * 8 + 1)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.sel_row == 2 && s.sel_col == 1);
    assert(kui_ui::drawlist_has_text(dl, "B3"));

    // Switch back to NeedsInput via Left key, open Image file (idx 2), verify custom gradient trend chart draws triangles
    kui_ui::press_key(ui, "Left");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_tab == 0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "fchip"), 2)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tabs.len == 3 && s.active_tab == 2 && s.tabs[2].file_idx == 2);
    assert(kui_ui::drawlist_has_text(dl, "Enterprise Logo Churn (Q1–Q3)"));
    assert(dl.tri_ranges.len > 0 && dl.vertices.len > 30);

    // Backspace closes active file tab (2 -> 1); closing remaining tabs including NeedsInput folds inspector!
    kui_ui::press_key(ui, "Backspace");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tabs.len == 2 && s.active_tab == 1);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_run::key(base, "itab-x"), 1)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tabs.len == 1 && s.active_tab == 0 && kui::app_shell_is_panel_open(s.shell));

    // Close NeedsInput programmatically via close_inspector_tab(0) -> folds panel!
    s.close_inspector_tab(0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui::app_shell_is_panel_open(s.shell));
    assert(has_node_eid(ui, kui_ui::eid_child(shell_id, "reopen-panel")));

    // Reopen panel via shell reopen-panel button
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_id, "reopen-panel")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui::app_shell_is_panel_open(s.shell));

    // Auto-run advances through Step 1 -> 2 -> 3 -> 4 (Waiting for approval after 5.4s+)
    kui_ui::advance_test_clock(6.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Waiting);
    assert(s.steps[3].status == kui_agent_run::RunStepStatus.Waiting);
    assert(kui_ui::drawlist_has_text(dl, "Send Q3 board memo draft to Maya"));
    assert(kui_ui::drawlist_has_text(dl, "Medium risk"));
    assert(kui_ui::drawlist_has_text(dl, "Needs your input · 1"));
    // Scroll activity feed down to Step 4 to verify inline approval note + underlined Review link
    let sc_b = ui.bounds_of(kui_agent_run::key(base, "run-scroll"));
    kui_ui::wheel_at(ui, sc_b.origin.x + 120.0, sc_b.origin.y + 120.0, -30.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Waiting on your approval"));
    assert(has_node_eid(ui, kui_agent_run::key(base, "focus-approval-link")));

    // Cmd+Enter approves waiting Step 4 -> transitions to Running Step 5 -> 1.8s later Done!
    kui_ui::press_key(ui, "Return", false, false, true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Running);
    assert(s.steps[4].status == kui_agent_run::RunStepStatus.Active);
    assert(!s.steps[4].calls[0].done);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run::AgentRunEventKind.Approved && s.events[0].payload == "step-4");

    kui_ui::advance_test_clock(2.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Done);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run::AgentRunEventKind.Completed);

    // Jump to approval must NOT rewind a Done run!
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "run-more-btn")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "opt-skip-approval")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Done);

    // Run again restarts from Step 1, then Stop run stops cleanly
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "restart-run-btn")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Running && s.steps[0].status == kui_agent_run::RunStepStatus.Active);

    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "stop-run-btn")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.phase() == kui_agent_run::RunPhase.Stopped);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run::AgentRunEventKind.Stopped);

    // Loading & Empty states + Chinese localization
    s.set_loading(true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Prepare the Q3 board update"));

    s.set_loading(false);
    s.set_empty(true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No runs yet"));
    assert(kui_ui::click_eid(ui, kui_agent_run::key(base, "empty-new-run")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run::AgentRunEventKind.Navigate && s.events[0].payload == "Chat");

    s.set_empty(false);
    ui.chinese = true;
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "执行计划"));
    assert(kui_ui::drawlist_has_text(dl, "活动明细"));
    assert(kui_ui::drawlist_has_text(dl, "草稿审阅"));
    assert(kui_ui::drawlist_has_text(dl, "相关文件"));
}

// 5. Session isolation across demo() preview slots (slot 0 vs slot 1)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let base = kui_ui::eid_hash("agent-run");

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);

    // Mutate slot 0: accept all draft hunks & stop run
    assert(kui_ui::click_eid(ui0, kui_agent_run::key(base, "dfc-accept-all")));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui0, kui_agent_run::key(base, "stop-run-btn")));
    demo_frame(ui0, dl0, 1280.0, 760.0);

    assert(kui_ui::drawlist_has_text(dl0, "All changes reviewed"));
    assert(kui_ui::drawlist_has_text(dl0, "Stopped"));

    // Slot 1 MUST remain completely unaffected (still Running with 9 pending hunks)!
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl1, "All changes reviewed"));
    assert(kui_ui::drawlist_has_text(dl1, "Running"));
    assert(kui_ui::drawlist_has_text(dl1, "Accept all"));
}
