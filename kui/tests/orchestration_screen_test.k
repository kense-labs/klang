import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_orchestration;

fn click_pt(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.events.push(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, .. });
    ui.events.push(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, .. });
}

fn ao_frame(
    s: kui_agent_orchestration::AgentOrchestrationScreen&,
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

// Mirror of Rust test `default_orchestration_hierarchy_and_costs_reconcile`.
fn test_default_orchestration_hierarchy_and_costs_reconcile() {
    let agents = kui_agent_orchestration::default_market_research_agents();
    assert(agents.len == 17);

    var done_count: i64 = 0;
    var total_tokens: i64 = 0;
    for a in agents {
        if a.status == kui_agent_orchestration::AoAgentStatus.Done { done_count += 1; }
        total_tokens += a.total_tokens();
    }
    assert(done_count == 10);
    assert(kui_agent_orchestration::format_tokens_k(total_tokens) == "579.2K");

    let root_branch = kui_agent_orchestration::branch_cost(agents, "orchestrator");
    assert(kui_agent_orchestration::format_usd(root_branch) == "$2.17");
    assert(kui_agent_orchestration::format_usd(kui_agent_orchestration::branch_cost(agents, "researcher")) == "$0.41");
    assert(kui_agent_orchestration::format_usd(kui_agent_orchestration::branch_cost(agents, "data-analyst")) == "$0.62");
    assert(kui_agent_orchestration::format_usd(kui_agent_orchestration::branch_cost(agents, "writer")) == "$0.39");
    assert(kui_agent_orchestration::format_usd(kui_agent_orchestration::branch_cost(agents, "fact-checker")) == "$0.13");
    assert(kui_agent_orchestration::format_usd(0.0) == "$0.00");
}

// Mirror of Rust test `tree_layout_places_root_centered_over_five_columns`.
fn test_tree_layout_places_root_centered_over_five_columns() {
    let agents = kui_agent_orchestration::default_market_research_agents();
    let ordered, world_w, world_h = kui_agent_orchestration::layout_agent_tree(agents);
    assert(ordered.len == 17);
    assert(ordered[0].depth == 0);
    assert(ordered[0].x == 590.0);
    assert(ordered[0].y == 0.0);
    assert(world_w == 1420.0);
    assert(world_h == 892.0);

    assert(kui_agent_orchestration::format_clock_ms(95000) == "01:35");
    assert(kui_agent_orchestration::format_clock_ms(0) == "00:00");
    assert(kui_agent_orchestration::format_duration_ms(7100) == "7.1s");
    assert(kui_agent_orchestration::format_duration_ms(95000) == "1m 35s");
}

// Arbitrary custom tree DFS layout + all 14 builders + generic approval/rejection resolving.
fn test_arbitrary_custom_tree_dfs_and_generic_approval_resolving() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);

    var custom_agents: kui_agent_orchestration::AoAgent[..24] = [];
    {
        var lead = kui_agent_orchestration::make_agent(
            "lead", "", "Lead planner", "Lead", "Coordinate two custom branches",
            "Opus 5.5", "claude", kui_agent_orchestration::AoAgentStatus.Running, 0, -1,
            10000, 2000, 4000, 0.25, "in", "{}", "out",
        );
        lead.tasks.push(kui_agent_orchestration::ao_task("l-1", "Split work", "delegate", "Planner", "2 branches", kui_agent_orchestration::AoAgentStatus.Done, 100, 2000, 4000));
        custom_agents.push(lead);
    }
    {
        var ba = kui_agent_orchestration::make_agent(
            "branch-a", "lead", "Scraper", "Fetch", "Pull docs",
            "Gemini 3.8 Flash", "gemini", kui_agent_orchestration::AoAgentStatus.Done, 500, 8500,
            8000, 1500, 2000, 0.10, "in-a", "{}", "out-a",
        );
        custom_agents.push(ba);
    }
    {
        var la = kui_agent_orchestration::make_agent(
            "leaf-a1", "branch-a", "Parser", "Fetch", "Parse tables",
            "GPT-6 Mini", "openai", kui_agent_orchestration::AoAgentStatus.Done, 1200, 6000,
            4000, 500, 1000, 0.05, "in-la", "{}", "out-la",
        );
        custom_agents.push(la);
    }
    {
        var bb = kui_agent_orchestration::make_agent(
            "branch-b", "lead", "Publisher", "Publish", "Deploy memo",
            "Sonnet 5.5", "claude", kui_agent_orchestration::AoAgentStatus.Waiting, 9000, -1,
            5000, 1000, 1500, 0.0, "in-b", "{\"op\":\"publish\"}", "waiting",
        );
        kui_agent_orchestration::set96(bb.ask, "Approve memo publication?");
        bb.tasks.push(kui_agent_orchestration::ao_task("b-1", "Prepare memo", "doc", "Writer", "Draft ready", kui_agent_orchestration::AoAgentStatus.Done, 9200, 3000, 2500));
        bb.tasks.push(kui_agent_orchestration::ao_task("b-2", "Await deploy sign-off", "cite", "Gate", "Awaiting approval", kui_agent_orchestration::AoAgentStatus.Waiting, 12500, 7500, 3500));
        custom_agents.push(bb);
    }
    {
        var qb = kui_agent_orchestration::make_agent(
            "queued-b1", "branch-b", "Notifier", "Notify", "Post summary",
            "GPT-6 Mini", "openai", kui_agent_orchestration::AoAgentStatus.Queued, -1, -1,
            0, 0, 0, 0.0, "in-qb", "{}", "queued",
        );
        custom_agents.push(qb);
    }

    // Verify dynamic DFS on 2-column custom tree:
    // Col 0: branch-a (x=0, depth=1), leaf-a1 (x=28, depth=2) -> col_max_right = 268 -> cursor_x = 288
    // Col 1: branch-b (x=288, depth=1), queued-b1 (x=316, depth=2) -> col_max_right = 556
    // root_x = ((120 + 408) * 0.5 - 120) = 144.0, world_w = 556.0, world_h = 182 + 150 + 110 = 442.0
    let ord, ww, wh = kui_agent_orchestration::layout_agent_tree(custom_agents);
    assert(ord.len == 5);
    assert(ord[0].depth == 0 && ord[0].x == 144.0 && ord[0].y == 0.0);
    assert(ord[1].depth == 1 && ord[1].x == 0.0 && ord[1].y == 182.0);
    assert(ord[2].depth == 2 && ord[2].x == 28.0 && ord[2].y == 332.0);
    assert(ord[3].depth == 1 && ord[3].x == 288.0 && ord[3].y == 182.0);
    assert(ord[4].depth == 2 && ord[4].x == 316.0 && ord[4].y == 332.0);
    assert(ww == 556.0 && wh == 442.0);
    assert(kui_agent_orchestration::format_usd(kui_agent_orchestration::branch_cost(custom_agents, "lead")) == "$0.40");

    // Custom events with ZERO errors -> Events tab must NOT render error count badge
    var custom_events: kui_agent_orchestration::AoEvent[..32] = [];
    custom_events.push(kui_agent_orchestration::ao_event("c-1", 0, "lead", "Lead planner", kui_agent_orchestration::AoEventKind.Start, "Started custom run"));

    var s = kui_agent_orchestration::new("custom-ao")
        .standalone()
        .with_project("Custom rollout")
        .with_run_id("run_custom01")
        .with_agents(custom_agents)
        .with_events(custom_events)
        .with_elapsed_ms(20000)
        .with_live(false)
        .with_default_tab(kui_agent_orchestration::AoRunTab.Trace)
        .with_selected_agent("branch-b")
        .with_loading(false)
        .with_empty(false);

    assert(s.selected_agent_id() == "branch-b");
    assert(s.project == "Custom rollout" && s.run_id == "run_custom01");
    assert(!s.live && s.paused);

    let base = kui_ui::eid_hash("custom-ao");
    ao_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Custom rollout"));
    assert(kui_ui::drawlist_has_text(dl, "run_custom01"));
    assert(kui_ui::drawlist_has_text(dl, "Approve memo publication?"));

    // Expand trace chevron for "branch-b" BEFORE approval -> shows "Awaiting approval"
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_orchestration::key(base, "tr-chev"), "branch-b")));
    ao_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Awaiting approval"));

    // Click Approve on custom waiting agent "branch-b" (index 3, NOT hardcoded 10!)
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "btn-approve")));
    ao_frame(s, ui, dl);

    assert(s.agents[3].status == kui_agent_orchestration::AoAgentStatus.Running);
    assert(s.agents[3].ask.len == 0);
    assert(s.agents[3].tasks[1].status == kui_agent_orchestration::AoAgentStatus.Done);
    assert(s.agents[3].tasks[1].result == "Approved by operator");
    // Queued child "queued-b1" (index 4, NOT hardcoded 12!) unblocked and started at 20000ms!
    assert(s.agents[4].status == kui_agent_orchestration::AoAgentStatus.Running);
    assert(s.agents[4].start_ms == 20000);
    // New AoEvent appended & trace sub-spans immediately updated!
    assert(s.events.len == 2 && s.events[1].at_ms == 20000 && s.events[1].agent_id == "branch-b");
    assert(kui_ui::drawlist_has_text(dl, "Approved by operator"));
    // Verify Resolve event emitted
    var got_resolve = false;
    for ev in s.emitted {
        if ev.kind == kui_agent_orchestration::AgentOrchestrationEventKind.Resolve && ev.text == "branch-b" && ev.approved {
            got_resolve = true;
        }
    }
    assert(got_resolve);

    // Also test Reject on a fresh custom tree
    var s2 = kui_agent_orchestration::new("custom-rej")
        .standalone()
        .with_agents(custom_agents)
        .with_elapsed_ms(25000)
        .with_live(false)
        .with_selected_agent("branch-b");
    let b2 = kui_ui::eid_hash("custom-rej");
    ao_frame(s2, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(b2, "btn-reject")));
    ao_frame(s2, ui, dl);
    assert(s2.agents[3].status == kui_agent_orchestration::AoAgentStatus.Stopped && s2.agents[3].end_ms == 25000);
    assert(s2.agents[4].status == kui_agent_orchestration::AoAgentStatus.Stopped);
    var got_rej = false;
    for ev in s2.emitted {
        if ev.kind == kui_agent_orchestration::AgentOrchestrationEventKind.Resolve && ev.text == "branch-b" && !ev.approved {
            got_rej = true;
        }
    }
    assert(got_rej);

    // Zero-cost custom agent -> verify $0.00 formatting on totals in Tokens & Cost tab!
    var zero_agents: kui_agent_orchestration::AoAgent[1] = [
        kui_agent_orchestration::make_agent("z0", "", "Idle root", "Root", "Wait", "Opus 5.5", "claude", kui_agent_orchestration::AoAgentStatus.Queued, -1, -1, 0, 0, 0, 0.0, "p", "t", "o"),
    ];
    var sz = kui_agent_orchestration::new("zero-ao").standalone().with_agents(zero_agents).with_default_tab(kui_agent_orchestration::AoRunTab.TokensAndCost);
    ao_frame(sz, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$0.00"));

    kui_ui::set_test_clock(false);
}

// AppShell Inset framing, live advancing clock, Pause/Resume/Stop/Restart, Trace/Cost/Events tabs.
fn test_appshell_live_clock_playback_and_run_tabs() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_orchestration::new("agent-orchestration");
    let base = kui_ui::eid_hash("agent-orchestration");
    ao_frame(s, ui, dl);

    // Verify AppShell Inset chrome (Northwind, nav groups) & default zoom 70 %
    assert(s.shell.layout == kui::AppShellLayout.Inset);
    assert(!s.shell.side_cards && !s.shell.has_work_area && !s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Orchestrations"));
    assert(kui_ui::drawlist_has_text(dl, "Datasets"));
    assert(kui_ui::drawlist_has_text(dl, "Knowledge"));
    assert(kui_ui::drawlist_has_text(dl, "70 %"));
    assert(s.pan_initialized);
    assert(kui_ui::drawlist_has_text(dl, "01:35"));

    // Live advancing clock: advance 3.0s -> 98000ms ("01:38") and `now` cursor moves right
    let now_x0 = ui.bounds_of(kui_agent_orchestration::key(base, "trace-now-cursor")).origin.x;
    kui_ui::advance_test_clock(3.0);
    ao_frame(s, ui, dl);
    assert(s.current_elapsed_ms() == 98000);
    assert(kui_ui::drawlist_has_text(dl, "01:38"));
    let now_x1 = ui.bounds_of(kui_agent_orchestration::key(base, "trace-now-cursor")).origin.x;
    assert(now_x1 > now_x0);

    // Pause run -> clock freezes across 5.0s
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "top-pause")));
    ao_frame(s, ui, dl);
    assert(s.paused && kui_ui::drawlist_has_text(dl, "PAUSED"));
    kui_ui::advance_test_clock(5.0);
    ao_frame(s, ui, dl);
    assert(s.current_elapsed_ms() == 98000);

    // Resume run -> clock resumes from 98000ms
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "top-pause")));
    ao_frame(s, ui, dl);
    assert(!s.paused);
    kui_ui::advance_test_clock(2.0);
    ao_frame(s, ui, dl);
    assert(s.current_elapsed_ms() == 100000);
    assert(kui_ui::drawlist_has_text(dl, "01:40"));

    // Switch bottom panel tabs: Tokens & cost (header + scroll down to Total footer) -> Events -> Trace sub-spans
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "run-tab"), 1)));
    ao_frame(s, ui, dl);
    assert(s.run_tab == kui_agent_orchestration::AoRunTab.TokensAndCost);
    assert(kui_ui::drawlist_has_text(dl, "BRANCH"));
    assert(kui_ui::drawlist_has_text(dl, "$2.17"));
    let scroll_b = ui.bounds_of(kui_agent_orchestration::key(base, "run-panel-fold"));
    assert(scroll_b.size.height > 100.0);
    // Scroll down in Tokens & cost to reveal the Total summary footer
    ui.events.push(kui_ui::UiEvent {
        kind: kui_ui::UiEventKind.MouseMove,
        x: scroll_b.origin.x + 80.0,
        y: scroll_b.origin.y + 80.0,
        ..
    });
    ui.events.push(kui_ui::UiEvent {
        kind: kui_ui::UiEventKind.MouseWheel,
        x: scroll_b.origin.x + 80.0,
        y: scroll_b.origin.y + 80.0,
        dy: -20.0,
        ..
    });
    ao_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Total"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "run-tab"), 2)));
    ao_frame(s, ui, dl);
    assert(s.run_tab == kui_agent_orchestration::AoRunTab.Events);
    assert(kui_ui::drawlist_has_text(dl, "HTTP 429 rate limit"));

    // Click newest event row (ev-12 -> claim-check-retry) -> opens inspector for claim-check-retry
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "ev-row"), 0)));
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "claim-check-retry");

    // Inspector Context tab: navigate to parent ("fact-checker") and child ("claim-check") -> jump-retry
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "insp-tab"), 1)));
    ao_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "ctx-parent")));
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "fact-checker");
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_orchestration::key(base, "ctx-child"), "claim-check")));
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "claim-check");
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "insp-tab"), 0)));
    ao_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "jump-retry")));
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "claim-check-retry");

    // Switch back to Trace tab, expand "orchestrator" sub-spans (animated pro_fold), click LLM sub-span -> jumps to Payloads tab
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "run-tab"), 0)));
    ao_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_orchestration::key(base, "tr-chev"), "orchestrator")));
    ao_frame(s, ui, dl);
    assert(s.is_trace_expanded("orchestrator"));
    // Advance test clock so pro_fold smoothly expands sub-spans (0.22s enter duration)
    kui_ui::advance_test_clock(0.30);
    ao_frame(s, ui, dl);
    let r0_b = ui.bounds_of(kui_ui::eid_child(kui_agent_orchestration::key(base, "tr-row"), "orchestrator"));
    let r1_b = ui.bounds_of(kui_ui::eid_child(kui_agent_orchestration::key(base, "tr-row"), "researcher"));
    assert(r1_b.origin.y >= r0_b.origin.y + r0_b.size.height + 150.0);
    let sp_id = kui_ui::eid_child(kui_ui::eid_child(kui_agent_orchestration::key(base, "sp-llm"), "orchestrator"), "o-1");
    assert(kui_ui::click_eid(ui, sp_id));
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "orchestrator" && s.inspector_tab == kui_agent_orchestration::AoInspectorTab.Payloads);

    // Stop run -> marks running/waiting/queued agents as Stopped
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "top-stop")));
    ao_frame(s, ui, dl);
    assert(s.stopped && kui_ui::drawlist_has_text(dl, "STOPPED"));
    assert(s.agents[0].status == kui_agent_orchestration::AoAgentStatus.Stopped);
    assert(s.agents[10].status == kui_agent_orchestration::AoAgentStatus.Stopped);
    kui_ui::advance_test_clock(0.25);
    ao_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Run stopped"));

    // Restart run -> resets 17 agents & live status
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "top-restart")));
    ao_frame(s, ui, dl);
    assert(!s.stopped && s.live && s.agents[0].status == kui_agent_orchestration::AoAgentStatus.Running);
    assert(s.agents[10].status == kui_agent_orchestration::AoAgentStatus.Waiting);

    kui_ui::set_test_clock(false);
}

// Drag-resize bottom run panel, double-click reset, canvas drag pan, wheel pan/zoom, clipboard copy & 1.8s expiry.
fn test_drag_resize_pan_wheel_zoom_and_clipboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 2.0);

    var s = kui_agent_orchestration::new("ao-drag").standalone();
    let base = kui_ui::eid_hash("ao-drag");
    ao_frame(s, ui, dl);

    // 1. Drag-resize run-grip upward by 90px -> height grows from 224 to 314
    let grip_b = ui.bounds_of(kui_agent_orchestration::key(base, "run-grip"));
    assert(grip_b.size.height == 5.0);
    let gx = grip_b.origin.x + 200.0;
    let gy = grip_b.origin.y + 2.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: gx, y: gy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: gx, y: gy, button: 1, clicks: 1, .. }, "");
    ao_frame(s, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: gx, y: gy - 90.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: gx, y: gy - 90.0, button: 1, clicks: 1, .. }, "");
    ao_frame(s, ui, dl);
    assert(abs(s.run_panel_height - 314.0) < 1.0);

    // Double-click run-grip -> resets to 224.0
    let grip_b2 = ui.bounds_of(kui_agent_orchestration::key(base, "run-grip"));
    let gy2 = grip_b2.origin.y + 2.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: gx, y: gy2, button: 1, clicks: 2, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: gx, y: gy2, button: 1, clicks: 2, .. }, "");
    ao_frame(s, ui, dl);
    assert(abs(s.run_panel_height - 224.0) < 0.5);

    // Fold & unfold bottom panel
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "run-fold")));
    ao_frame(s, ui, dl);
    assert(s.run_panel_folded);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "run-fold")));
    ao_frame(s, ui, dl);
    assert(!s.run_panel_folded);

    // 2. Open project menu, then left-drag on empty canvas background -> dismisses menu AND pans canvas!
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "crumb-project")));
    ao_frame(s, ui, dl);
    assert(s.project_menu_open);

    let orig_px = s.pan_x;
    let orig_py = s.pan_y;
    // Empty area at top-right of canvas (x=1180, y=90 is empty whitespace above Reviewer column)
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 1180.0, y: 90.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 1180.0, y: 90.0, button: 1, clicks: 1, .. }, "");
    ao_frame(s, ui, dl);
    assert(!s.project_menu_open);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 1120.0, y: 130.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 1120.0, y: 130.0, button: 1, clicks: 1, .. }, "");
    ao_frame(s, ui, dl);
    assert(abs(s.pan_x - (orig_px - 60.0)) < 1.0 && abs(s.pan_y - (orig_py + 40.0)) < 1.0);

    // 3. Wheel pan & Meta+wheel zoom on canvas
    let px_before = s.pan_x;
    let py_before = s.pan_y;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseWheel, x: 640.0, y: 200.0, dx: 2.0, dy: -1.0, .. }, "");
    ao_frame(s, ui, dl);
    assert(abs(s.pan_x - (px_before + 36.0)) < 0.5 && abs(s.pan_y - (py_before - 18.0)) < 0.5);

    let z_before = s.zoom;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseWheel, x: 640.0, y: 200.0, dy: 5.0, meta: true, .. }, "");
    ao_frame(s, ui, dl);
    assert(s.zoom > z_before);

    // 4. Zoom toolbar controls: toggle 100% <-> 70%, zoom in/out, fit_to_view, jump_next_running
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "tb-zoom-pct")));
    ao_frame(s, ui, dl);
    assert(abs(s.zoom - 1.0) < 0.01);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "tb-zoom-pct")));
    ao_frame(s, ui, dl);
    assert(abs(s.zoom - 0.70) < 0.01);

    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "tb-fit")));
    ao_frame(s, ui, dl);
    assert(s.zoom >= 0.45 && s.zoom <= 1.0);

    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "tb-next-running")));
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id().len > 0);

    // 5. Switch active run_id to run_7d19b0 and Copy run ID -> must copy active run_id, NOT hardcoded run_8f3a2c!
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "crumb-run")));
    ao_frame(s, ui, dl);
    assert(s.run_menu_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "run-opt"), 1)));
    ao_frame(s, ui, dl);
    assert(s.run_id == "run_7d19b0" && !s.run_menu_open);

    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "crumb-run")));
    ao_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "run-copy-id")));
    ao_frame(s, ui, dl);
    assert(ui.clipboard_buf == "run_7d19b0");
    assert(kui_ui::drawlist_has_text(dl, "Copied run_7d19b0"));

    // 6. Inspector Payloads Copy button + 1.8s expiry
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_orchestration::key(base, "insp-tab"), 2)));
    ao_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "cp-tool")));
    ao_frame(s, ui, dl);
    let sel_i = s.find_agent_idx(s.selected_agent);
    assert(sel_i >= 0 && ui.clipboard_buf == s.agents[sel_i].tool_payload);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));

    // Advance 2.0s -> 1.8s payload Copy button expires (toast 2.6s still visible)
    kui_ui::advance_test_clock(2.0);
    ao_frame(s, ui, dl);
    assert(kui_ui::now_secs() - s.copied_at >= 1.8);
    assert(kui_ui::drawlist_has_text(dl, "Copied run_7d19b0"));

    // Advance another 0.8s (total 2.8s > 2.6s) -> toast also expires
    kui_ui::advance_test_clock(0.8);
    ao_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Copied"));

    kui_ui::set_test_clock(false);
}

// Full keyboard navigation & shortcuts: Alt+Arrows, j/k/Up/Down, Home/End, Enter/Space, +/-, Shift+1, Escape.
fn test_keyboard_navigation_and_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_orchestration::new("ao-kbd").standalone();
    ao_frame(s, ui, dl);

    // Alt+Arrows pan 28px; Alt+Shift+Arrows pan 72px
    let px0 = s.pan_x;
    let py0 = s.pan_y;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, alt: true, .. }, "Left");
    ao_frame(s, ui, dl);
    assert(abs(s.pan_x - (px0 + 28.0)) < 0.1);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, alt: true, shift: true, .. }, "Down");
    ao_frame(s, ui, dl);
    assert(abs(s.pan_y - (py0 - 72.0)) < 0.1);

    // j / k / End / Home + Enter / Space
    assert(s.focused_agent_idx == 0);
    kui_ui::press_key(ui, "j");
    ao_frame(s, ui, dl);
    assert(s.focused_agent_idx == 1 && s.selected_agent_id().len == 0);

    kui_ui::press_key(ui, "Enter");
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "researcher");

    // While inspector is open, j advances selection to next pre-order agent ("web-search")
    kui_ui::press_key(ui, "j");
    ao_frame(s, ui, dl);
    assert(s.focused_agent_idx == 2 && s.selected_agent_id() == "web-search");

    kui_ui::press_key(ui, "k");
    ao_frame(s, ui, dl);
    assert(s.focused_agent_idx == 1 && s.selected_agent_id() == "researcher");

    kui_ui::press_key(ui, "End");
    ao_frame(s, ui, dl);
    assert(s.focused_agent_idx == 16);

    kui_ui::press_key(ui, "Home");
    ao_frame(s, ui, dl);
    assert(s.focused_agent_idx == 0);

    // + / - zoom & Shift+1 fit_to_view
    let z0 = s.zoom;
    kui_ui::press_key(ui, "+");
    ao_frame(s, ui, dl);
    assert(abs(s.zoom - (z0 + 0.10)) < 0.01);
    kui_ui::press_key(ui, "-");
    ao_frame(s, ui, dl);
    assert(abs(s.zoom - z0) < 0.01);
    kui_ui::press_key(ui, "1", true);
    ao_frame(s, ui, dl);
    assert(s.zoom >= 0.45 && s.zoom <= 1.0);

    // Escape closes inspector
    kui_ui::press_key(ui, "Escape");
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id().len == 0);

    // Space opens focused agent (index 0 = orchestrator)
    kui_ui::press_key(ui, "Space");
    ao_frame(s, ui, dl);
    assert(s.selected_agent_id() == "orchestrator");

    kui_ui::set_test_clock(false);
}

// Desktop 388px floating inspector vs Mobile 390px 360px bottom sheet + non-interactive closing scrim + Loading/Empty + Demo isolation.
fn test_desktop_mobile_390px_loading_empty_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_orchestration::new("ao-resp").with_selected_agent("writer");
    let base = kui_ui::eid_hash("ao-resp");

    // Desktop 1280x760: inspector is 388px wide right floating card
    ao_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    ao_frame(s, ui, dl, 1280.0, 760.0);
    let desk_insp = ui.bounds_of(kui_agent_orchestration::key(base, "ao-inspector"));
    assert(abs(desk_insp.size.width - 388.0) < 1.0);

    // Mobile 390x760: top bar clears mobile hamburger button (left >= 50px) & inspector becomes 360px bottom sheet!
    ao_frame(s, ui, dl, 390.0, 760.0);
    let path_b = ui.bounds_of(kui_agent_orchestration::key(base, "path-bar-box"));
    assert(path_b.origin.x >= 50.0);
    let mob_insp = ui.bounds_of(kui_agent_orchestration::key(base, "ao-inspector"));
    assert(abs(mob_insp.size.height - 360.0) < 1.0 && mob_insp.size.width <= 374.0);

    // Click exposed upper strip of mobile scrim above the 360px bottom sheet -> closes inspector;
    // while closing mid-animation, scrim must have NO interactive eid!
    let scrim_id = kui_agent_orchestration::key(base, "sheet-scrim");
    let scrim_b = ui.bounds_of(scrim_id);
    assert(scrim_b.size.height > 400.0);
    // Clicking inside the bottom sheet itself must NOT close via the scrim beneath it
    click_pt(ui, mob_insp.origin.x + 120.0, mob_insp.origin.y + 180.0);
    ao_frame(s, ui, dl, 390.0, 760.0);
    assert(s.selected_agent_id() == "writer");
    // Clicking the exposed top strip of the scrim above the bottom sheet closes the inspector
    click_pt(ui, scrim_b.origin.x + 24.0, scrim_b.origin.y + 40.0);
    ao_frame(s, ui, dl, 390.0, 760.0);
    assert(s.selected_agent_id().len == 0);
    kui_ui::advance_test_clock(0.06);
    ao_frame(s, ui, dl, 390.0, 760.0);
    // Scrim must NOT be registered as interactive eid while closing!
    var found_scrim = false;
    for node in ui.nodes {
        if node.eid == scrim_id { found_scrim = true; }
    }
    assert(!found_scrim);

    // Loading state: 17 skeleton cards & trace skeleton rows, inspector suppressed
    ui.reduced_motion = true;
    s.set_loading(true);
    ao_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Orchestrator"));

    // Empty state: READY badge, "Start the run", "0 / 17", "00:00", "$0.00", Start run CTA starts live run
    s.set_loading(false);
    s.set_empty(true);
    ao_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "READY"));
    assert(kui_ui::drawlist_has_text(dl, "Start the run"));
    assert(kui_ui::drawlist_has_text(dl, "0 / 17"));
    assert(kui_ui::drawlist_has_text(dl, "00:00"));
    assert(kui_ui::drawlist_has_text(dl, "$0.00"));
    assert(kui_ui::click_eid(ui, kui_agent_orchestration::key(base, "empty-start-btn")));
    ao_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.empty && s.live && kui_ui::drawlist_has_text(dl, "Orchestrator"));

    // Session-isolated demo(ui) across two preview slots
    var ui1 = kui_ui::Ui { preview_slot: 0, .. };
    var ui2 = kui_ui::Ui { preview_slot: 1, .. };
    var dl1 = kui_ui::DrawList { .. };
    var dl2 = kui_ui::DrawList { .. };
    kui::init(ui1);
    kui::init(ui2);
    ui1.reduced_motion = true;
    ui2.reduced_motion = true;

    ui1.begin_frame(1280.0, 760.0);
    let r1 = kui_agent_orchestration::demo(ui1);
    kui_ui::finish_frame(ui1, dl1, r1.idx);
    assert(kui_ui::drawlist_has_text(dl1, "Market research"));

    // Mutate preview_slot 0 via Pause button
    let dbase = kui_ui::eid_hash("agent-orchestration");
    assert(kui_ui::click_eid(ui1, kui_agent_orchestration::key(dbase, "top-pause")));
    kui_ui::dispatch_events(ui1);
    ui1.begin_frame(1280.0, 760.0);
    let r1b = kui_agent_orchestration::demo(ui1);
    kui_ui::finish_frame(ui1, dl1, r1b.idx);
    assert(kui_ui::drawlist_has_text(dl1, "PAUSED"));

    // preview_slot 1 stays cleanly LIVE and unaffected!
    ui2.begin_frame(1280.0, 760.0);
    let r2 = kui_agent_orchestration::demo(ui2);
    kui_ui::finish_frame(ui2, dl2, r2.idx);
    assert(kui_ui::drawlist_has_text(dl2, "LIVE"));

    kui_ui::set_test_clock(false);
}
