// Comprehensive parity tests for KUI Pro `agent-graph` (AgentGraph):
//   1. Direct ports of BOTH Rust unit tests (`agent_graph.rs:2317-2359`):
//      - `default_graph_contains_five_agents_six_tools_and_amber_waiting_node`
//      - `recording_calls_and_approving_amber_node_update_state_cleanly`
//   2. Real `step_simulation`: dynamic pulses on arbitrary edges, landing ripples on any target node,
//      ripple expiration (0.60s), quiet edge-heat decay (>3.5s), and 8-leg auto-traffic loop.
//   3. Approving & declining ANY custom waiting node (NOT hardcoded "writer"), plus header `err_chip`
//      and `wait_chip` opening custom error/waiting nodes on the same frame.
//   4. Rolling 24-call window (no 15-call cap) & same-frame `"Send burst"` mutation (zero 1-frame lag).
//   5. Modal `.id_u64(modal_dlg_eid)` blank-space click guard, scrim dismissal, `w(316)` exact sizing,
//      `Done` checkmark badge (`pro_check_draw`) on node & dialog pill, and floating `pro_timed_toast`
//      auto-dismissal (including hover pause) even when `auto_traffic == false`.
//   6. Automatic orbital layout (`resolve_node_positions`) for pinned, lead, agent, and outer vertices.
//   7. Responsive mobile 390px layout (`narrow < 540px`, ZERO 740px overflow, short names, compact
//      `42/34/32/28` tiles) and desktop 1280px layout (transparent root `max_w(960)`, non-mono header
//      metrics, `46/38/36/34` tiles).
//   8. `loading` skeleton, `empty` state, reduced motion, hover spotlight springs, native keyboard
//      (`Return`, `Space`, `Escape`) + ARIA roles, dark mode + Chinese i18n, and `preview_slot`
//      session-isolated `demo(ui)`.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_graph;

// --- Test Harness Helpers ---

fn ag_frame(
    g: kui_agent_graph::AgentGraph&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = g.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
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
    let el = kui_agent_graph::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_ui_node(ui: const kui_ui::Ui&, eid: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == eid { return idx; }
        idx += 1;
    }
    -1
}

fn has_ui_eid(ui: const kui_ui::Ui&, eid: u64) -> bool {
    find_ui_node(ui, eid) >= 0
}

fn has_text_exact(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let node = ui.nodes[idx];
        if node.payload == kui_ui::NodePayloadKind.Text && node.data_len > 0 {
            let txt = ui.node_str(node.data_offset, node.data_len);
            if txt == needle { return true; }
        }
        idx += 1;
    }
    false
}

fn text_node_is_mono(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let node = ui.nodes[idx];
        if node.payload == kui_ui::NodePayloadKind.Text && node.data_len > 0 {
            let txt = ui.node_str(node.data_offset, node.data_len);
            if txt == needle {
                return node.style.font_family == kui_ui::FontFamily.Mono;
            }
        }
        idx += 1;
    }
    false
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, eid: u64) -> bool {
    let b = ui.bounds_of(eid);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    click_point(ui, c.x, c.y);
    true
}

fn hover_eid(ui: kui_ui::Ui&, eid: u64) -> bool {
    let b = ui.bounds_of(eid);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    true
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn reset_env(clock_s: f64 = 10.0) {
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::theme_global_mut().reduced_motion = false;
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, clock_s);
}

// --- 1. Rust Reference Unit Test #1 ---

fn test_default_graph_contains_five_agents_six_tools_and_amber_waiting_node() {
    reset_env(10.0);
    let g = kui_agent_graph::new("graph-test");

    assert(g.nodes.len == 12);
    assert(g.edges.len == 14);
    assert(g.calls_per_minute() == 9);
    assert(abs(g.total_cost() - 0.20) < 0.000001);

    var agent_cnt: i64 = 0;
    var tool_cnt: i64 = 0;
    var user_cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < g.nodes.len {
        let item = g.nodes[idx];
        if item.kind == kui_agent_graph::GraphNodeKind.Agent { agent_cnt += 1; }
        if item.kind == kui_agent_graph::GraphNodeKind.Tool { tool_cnt += 1; }
        if item.kind == kui_agent_graph::GraphNodeKind.User { user_cnt += 1; }
        idx += 1;
    }
    assert(agent_cnt == 5);
    assert(tool_cnt == 6);
    assert(user_cnt == 1);

    let wi = kui_agent_graph::find_node_idx(g, "writer");
    assert(wi >= 0);
    assert(g.nodes[wi].status == kui_agent_graph::GraphNodeStatus.Waiting);
    assert(g.nodes[wi].has_ask);
    assert(g.pulses.len == 3);
    assert(abs(g.edge_heat_of("research", "web") - 3.2) < 0.01);
    assert(abs(g.edge_heat_of("lead", "research") - 2.4) < 0.01);
    assert(abs(g.edge_heat_of("coder", "github") - 2.0) < 0.01);
    assert(abs(g.edge_heat_of("analyst", "db") - 1.8) < 0.01);
}

// --- 2. Rust Reference Unit Test #2 ---

fn test_recording_calls_and_approving_amber_node_update_state_cleanly() {
    reset_env(10.0);
    var g = kui_agent_graph::new("graph-mut");

    g.approve_node("writer", true);
    let wi = kui_agent_graph::find_node_idx(g, "writer");
    assert(wi >= 0);
    assert(g.nodes[wi].status == kui_agent_graph::GraphNodeStatus.Working);
    assert(!g.nodes[wi].has_ask);
    assert(g.nodes[wi].ask.len == 0);
    assert(abs(g.total_cost() - 0.22) < 0.000001);
    assert(g.pulses.len == 4);
    assert(g.pulses[3].from == "you");
    assert(g.pulses[3].to == "writer");
    assert(g.pulses[3].kind == kui_agent_graph::PulseKind.Answer);

    g.record_call(kui_agent_graph::call_new(
        "c10",
        "writer",
        "notion",
        kui_agent_graph::GraphCallStatus.Ok,
        "Publish SLA section",
        290,
    ));
    assert(g.calls_per_minute() == 10);
    assert(g.edge_heat_of("writer", "notion") >= 1.14);
    // Return Answer pulse reverses direction: notion -> writer
    assert(g.pulses.len == 5);
    assert(g.pulses[4].from == "notion");
    assert(g.pulses[4].to == "writer");
    assert(g.pulses[4].kind == kui_agent_graph::PulseKind.Answer);

    // Typed events recorded with full payloads
    assert(g.event_log.len == 2);
    match g.event_log[0] {
        Approved ev => {
            assert(ev.node_id == "writer");
            assert(ev.approved);
        },
        _ => { assert(false); },
    }
    match g.event_log[1] {
        CallDispatched ev => {
            assert(ev.call.id == "c10");
            assert(ev.call.from == "writer");
            assert(ev.call.to == "notion");
            assert(ev.call.has_ms && ev.call.ms == 290);
        },
        _ => { assert(false); },
    }
}

// --- 3. Real step_simulation: Arbitrary Edges, Landing Ripples, Heat Decay & Auto Traffic ---

fn test_step_simulation_pulses_ripples_heat_decay_and_auto_traffic() {
    reset_env(20.0);

    var custom_nodes: kui_agent_graph::GraphNode[..32] = [];
    custom_nodes.push(kui_agent_graph::node_new("alpha", "Alpha", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Idle).as_lead());
    custom_nodes.push(kui_agent_graph::node_new("beta", "Beta", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Idle));
    custom_nodes.push(kui_agent_graph::node_new("gamma", "Gamma", kui_agent_graph::GraphNodeKind.Tool, kui_agent_graph::GraphNodeStatus.Idle));

    var custom_edges: kui_agent_graph::GraphEdge[..64] = [];
    custom_edges.push(kui_agent_graph::edge_new("alpha", "gamma", 0.0, 20.0));

    var g = kui_agent_graph::new("sim-custom")
        .with_nodes(custom_nodes)
        .with_edges(custom_edges)
        .with_auto_traffic(false);

    // Idle graph with no pulses/ripples returns false from step_simulation
    assert(!g.step_simulation(false));

    // Record calls on existing edge (alpha->gamma) and dynamically-inserted edge (beta->gamma)
    g.record_call(kui_agent_graph::call_new("k1", "alpha", "gamma", kui_agent_graph::GraphCallStatus.Pending, "query-1"));
    g.record_call(kui_agent_graph::call_new("k2", "beta", "gamma", kui_agent_graph::GraphCallStatus.Error, "query-2"));
    assert(g.edges.len == 2);
    assert(g.pulses.len == 2);
    assert(g.pulses[0].from == "alpha" && g.pulses[0].to == "gamma");
    assert(g.pulses[1].from == "beta" && g.pulses[1].to == "gamma");
    assert(g.pulses[1].kind == kui_agent_graph::PulseKind.Failed);
    let heat_before = g.edge_heat_of("alpha", "gamma");
    assert(heat_before >= 1.14);

    // Mid-flight (0.40s < 0.90s): still pulsing, no ripples yet
    kui_ui::advance_test_clock(0.40);
    assert(g.step_simulation(false));
    assert(g.pulses.len == 2);
    assert(g.ripples.len == 0);

    // After pulse duration (0.95s >= 0.90s): pulses land and spawn ripples on "gamma"!
    kui_ui::advance_test_clock(0.55);
    assert(g.step_simulation(false));
    assert(g.pulses.len == 0);
    assert(g.ripples.len == 2);
    assert(g.ripples[0].node_id == "gamma");
    assert(g.ripples[1].node_id == "gamma");

    // After ripple duration (0.65s >= 0.60s): ripples expire cleanly
    kui_ui::advance_test_clock(0.65);
    assert(!g.step_simulation(false));
    assert(g.ripples.len == 0);

    // Edge heat decays after >3.5s quiet while keeping persistent edge intact
    kui_ui::advance_test_clock(3.0);
    let _ = g.step_simulation(false);
    let heat_after_1 = g.edge_heat_of("alpha", "gamma");
    assert(heat_after_1 < heat_before - 0.02);

    var step_i: i64 = 0;
    while step_i < 45 {
        let _ = g.step_simulation(false);
        step_i += 1;
    }
    assert(g.edge_heat_of("alpha", "gamma") == 0.0);
    assert(g.edges.len == 2);

    // Default auto_traffic cycles through all 8 scripted legs over 1.55s intervals
    reset_env(100.0);
    var gd = kui_agent_graph::new("sim-auto");
    var saw_lead_res = false;
    var saw_web_res = false;
    var saw_gh_coder = false;
    var saw_analyst_db = false;
    var saw_res_lead = false;
    var tick_i: i64 = 0;
    while tick_i < 8 {
        kui_ui::advance_test_clock(1.60);
        assert(gd.step_simulation(false));
        var pi: i64 = 0;
        while pi < gd.pulses.len {
            let pl = gd.pulses[pi];
            if pl.from == "lead" && pl.to == "research" { saw_lead_res = true; }
            if pl.from == "web" && pl.to == "research" { saw_web_res = true; }
            if pl.from == "github" && pl.to == "coder" { saw_gh_coder = true; }
            if pl.from == "analyst" && pl.to == "db" { saw_analyst_db = true; }
            if pl.from == "research" && pl.to == "lead" { saw_res_lead = true; }
            pi += 1;
        }
        tick_i += 1;
    }
    assert(saw_lead_res);
    assert(saw_web_res);
    assert(saw_gh_coder);
    assert(saw_analyst_db);
    assert(saw_res_lead);
}

// --- 4. Approving & Declining Custom Waiting Nodes (NOT Hardcoded "writer") + Header err_chip ---

fn test_approve_and_decline_custom_waiting_nodes_and_err_chip_same_frame() {
    reset_env(30.0);

    var nodes: kui_agent_graph::GraphNode[..32] = [];
    nodes.push(
        kui_agent_graph::node_new("deployer", "Deployer", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Waiting)
            .as_lead()
            .with_detail("Opus 5.5")
            .with_doing("Staging release v4.2")
            .with_ask("Approve shipping v4.2 to production?")
            .with_cost(0.05),
    );
    nodes.push(
        kui_agent_graph::node_new("reviewer", "Reviewer", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Waiting)
            .with_detail("Sonnet 5.5")
            .with_doing("Waiting on changelog approval")
            .with_ask("Approve changelog wording?")
            .with_cost(0.03),
    );
    nodes.push(
        kui_agent_graph::node_new("scanner", "Scanner", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Error)
            .with_detail("Gemini 3.8 Pro")
            .with_doing("Failed dependency audit"),
    );
    nodes.push(
        kui_agent_graph::node_new("you", "You", kui_agent_graph::GraphNodeKind.User, kui_agent_graph::GraphNodeStatus.Idle),
    );

    var edges: kui_agent_graph::GraphEdge[..64] = [];
    edges.push(kui_agent_graph::edge_new("deployer", "you", 0.0, 30.0));
    edges.push(kui_agent_graph::edge_new("reviewer", "you", 0.0, 30.0));
    edges.push(kui_agent_graph::edge_new("deployer", "scanner", 0.0, 30.0));

    var g = kui_agent_graph::new("custom-approve")
        .with_nodes(nodes)
        .with_edges(edges)
        .with_auto_traffic(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    let base = kui_ui::eid_hash("custom-approve");

    ag_frame(g, ui, dl, 1280.0, 760.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);

    // Header renders BOTH wait_chip ("2 needs you") AND err_chip ("1 failed")
    assert(has_ui_eid(ui, kui_agent_graph::wait_chip_eid(base)));
    assert(has_ui_eid(ui, kui_agent_graph::err_chip_eid(base)));
    assert(has_text_exact(ui, "2 needs you"));
    assert(has_text_exact(ui, "1 failed"));

    // Click err_chip -> selects "scanner" on the SAME frame
    assert(click_eid(ui, kui_agent_graph::err_chip_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "scanner");
    assert(has_text_exact(ui, "Failed dependency audit"));

    // Close modal via Close button before clicking wait_chip
    assert(click_eid(ui, kui_agent_graph::modal_close_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "");
    kui_ui::advance_test_clock(0.30);
    ag_frame(g, ui, dl, 1280.0, 760.0);

    // Click wait_chip -> selects first waiting node "deployer" (NOT "writer")
    assert(click_eid(ui, kui_agent_graph::wait_chip_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "deployer");
    assert(has_text_exact(ui, "Approve shipping v4.2 to production?"));

    // Click Approve inside modal -> SAME-FRAME updates deployer status, doing, cost, pulse & toast
    assert(click_eid(ui, kui_agent_graph::modal_approve_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "");
    let di = kui_agent_graph::find_node_idx(g, "deployer");
    assert(g.nodes[di].status == kui_agent_graph::GraphNodeStatus.Working);
    assert(!g.nodes[di].has_ask);
    assert(g.nodes[di].doing == "Publishing approved enterprise copy to Notion");
    assert(abs(g.nodes[di].cost - 0.07) < 0.000001);
    assert(g.pulses.len == 1);
    assert(g.pulses[0].from == "you" && g.pulses[0].to == "deployer");
    assert(has_text_exact(ui, "1 needs you"));
    assert(has_text_exact(ui, "Approved Deployer"));

    // Now decline the 2nd custom waiting node ("reviewer") via UI
    kui_ui::advance_test_clock(0.30);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(click_eid(ui, kui_agent_graph::wait_chip_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "reviewer");
    assert(click_eid(ui, kui_agent_graph::modal_decline_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    let ri = kui_agent_graph::find_node_idx(g, "reviewer");
    assert(g.nodes[ri].status == kui_agent_graph::GraphNodeStatus.Idle);
    assert(!g.nodes[ri].has_ask);
    assert(g.nodes[ri].doing == "Paused awaiting revised wording");
    assert(abs(g.nodes[ri].cost - 0.05) < 0.000001);
    assert(!has_ui_eid(ui, kui_agent_graph::wait_chip_eid(base)));
    assert(has_text_exact(ui, "Declined Reviewer"));
}

// --- 5. Rolling 24-Call Window & Same-Frame "Send burst" ---

fn test_rolling_24_call_window_and_same_frame_send_burst() {
    reset_env(40.0);
    var g = kui_agent_graph::new("burst-graph").with_auto_traffic(false);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    let base = kui_ui::eid_hash("burst-graph");

    ag_frame(g, ui, dl, 1280.0, 760.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.calls_per_minute() == 9);
    assert(g.pulses.len == 0);

    // Click "Send burst" -> updates count, cost, and spawns pulse on the VERY SAME frame!
    assert(click_eid(ui, kui_agent_graph::burst_btn_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.calls_per_minute() == 10);
    assert(abs(g.total_cost() - 0.21) < 0.000001);
    assert(g.pulses.len == 1);
    assert(g.pulses[0].from == "web" && g.pulses[0].to == "research");

    // Push 20 more calls -> rolling window caps at 24 (NOT 15!) and evicts oldest FIFO
    var ci: i64 = 0;
    while ci < 20 {
        g.record_call(kui_agent_graph::call_new(
            str("roll-", ci),
            "research",
            "web",
            kui_agent_graph::GraphCallStatus.Ok,
            str("req-", ci),
            100 + ci,
        ));
        ci += 1;
    }
    assert(g.calls_per_minute() == 24);
    assert(g.calls[23].id == "roll-19");
    assert(g.calls[0].id == "c7");
}

// --- 6. Modal Blank-Space Click Guard, Exact w(316), Done Badge & Toast Auto-Dismiss ---

fn test_modal_blank_click_guard_done_badge_and_toast_auto_dismiss_when_paused() {
    reset_env(50.0);
    var g = kui_agent_graph::new("modal-test").with_auto_traffic(false);
    // Mark "coder" as Done to verify pro_check_draw badge on BOTH node tile and modal pill
    let coder_i = kui_agent_graph::find_node_idx(g, "coder");
    assert(coder_i >= 0);
    g.nodes[coder_i].status = kui_agent_graph::GraphNodeStatus.Done;

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    let base = kui_ui::eid_hash("modal-test");

    ag_frame(g, ui, dl, 1280.0, 760.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);

    // Done node renders pro_check_draw checkmark badge on canvas (state initialized + canvas tris emitted)
    let st_node_chk = ui.states.get(kui_agent_graph::node_chk_eid(base, "coder"));
    assert(st_node_chk != null && st_node_chk.initialized);

    // Open Done node dialog -> verify pro_check_draw badge in dialog pill and width == 316
    assert(click_eid(ui, kui_agent_graph::node_btn_eid(base, "coder")));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "coder");
    let st_dlg_chk = ui.states.get(kui_agent_graph::dlg_chk_eid(base, "coder"));
    assert(st_dlg_chk != null && st_dlg_chk.initialized);
    assert(has_text_exact(ui, "Done"));

    let dlg_b = ui.bounds_of(kui_agent_graph::modal_dlg_eid(base));
    assert(abs(dlg_b.size.width - 316.0) < 1.0);
    let dlg_idx = find_ui_node(ui, kui_agent_graph::modal_dlg_eid(base));
    assert(dlg_idx >= 0 && ui.nodes[dlg_idx].style.role == kgpui::Role.Dialog);

    // Click blank interior space inside modal card -> modal MUST NOT close!
    click_point(ui, dlg_b.origin.x + 20.0, dlg_b.origin.y + dlg_b.size.height - 16.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "coder");

    // Click outside dialog card on scrim -> modal DOES close!
    let scrim_b = ui.bounds_of(kui_agent_graph::modal_scrim_eid(base));
    click_point(ui, scrim_b.origin.x + 8.0, scrim_b.origin.y + 8.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "");

    // Open Writer and approve while auto_traffic == false -> toast must show, pause on hover, & auto-dismiss!
    kui_ui::advance_test_clock(0.30);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(click_eid(ui, kui_agent_graph::node_btn_eid(base, "writer")));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(click_eid(ui, kui_agent_graph::modal_approve_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_graph::toast_eid(base)));
    assert(has_text_exact(ui, "Approved Writer"));
    assert(ui.needs_redraw);

    // Hover toast and advance 3.0s -> timer stays paused while hovered
    kui_ui::advance_test_clock(0.25);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(hover_eid(ui, kui_agent_graph::toast_eid(base)));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(3.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_graph::toast_eid(base)));

    // Move mouse away and advance >2.60s -> toast auto-dismisses even though auto_traffic == false
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 4.0, y: 4.0, .. }, "");
    ag_frame(g, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(2.80);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(!has_ui_eid(ui, kui_agent_graph::toast_eid(base)));
    assert(!has_text_exact(ui, "Approved Writer"));
}

// --- 7. Automatic Orbital Layout (resolve_node_positions) ---

fn test_resolve_node_positions_computes_orbital_rings_and_clamps_pins() {
    var nodes: kui_agent_graph::GraphNode[..32] = [];
    nodes.push(kui_agent_graph::node_new("hub", "Hub", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Working).as_lead());
    nodes.push(kui_agent_graph::node_new("a1", "A1", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Working));
    nodes.push(kui_agent_graph::node_new("a2", "A2", kui_agent_graph::GraphNodeKind.Agent, kui_agent_graph::GraphNodeStatus.Working));
    nodes.push(kui_agent_graph::node_new("t1", "T1", kui_agent_graph::GraphNodeKind.Tool, kui_agent_graph::GraphNodeStatus.Idle));
    nodes.push(kui_agent_graph::node_new("t2", "T2", kui_agent_graph::GraphNodeKind.Tool, kui_agent_graph::GraphNodeStatus.Idle));
    nodes.push(kui_agent_graph::node_new("pin", "Pinned", kui_agent_graph::GraphNodeKind.User, kui_agent_graph::GraphNodeStatus.Idle).with_pos(0.01, 0.99));

    let coords = kui_agent_graph::resolve_node_positions(nodes);
    assert(coords.len == 6);
    // Lead sits at center (0.50, 0.50)
    assert(abs(coords[0].x - 0.50) < 0.001 && abs(coords[0].y - 0.50) < 0.001);
    // Two unpinned agents are opposite each other on (0.19, 0.21) inner orbit starting at -PI/4
    assert(coords[1].x > 0.60 && coords[1].y < 0.40);
    assert(coords[2].x < 0.40 && coords[2].y > 0.60);
    // Two unpinned outer tools at -PI/2 (top) and +PI/2 (bottom)
    assert(abs(coords[3].x - 0.50) < 0.001 && abs(coords[3].y - 0.12) < 0.002);
    assert(abs(coords[4].x - 0.50) < 0.001 && abs(coords[4].y - 0.88) < 0.002);
    // Pinned coordinates clamped to [0.06..0.94] x [0.08..0.92]
    assert(abs(coords[5].x - 0.06) < 0.001 && abs(coords[5].y - 0.92) < 0.001);
}

// --- 8. Responsive Mobile 390px (NO 740px Overflow!) & Desktop 1280px Layout ---

fn test_desktop_1280_and_narrow_mobile_390_responsive_layout() {
    reset_env(60.0);
    var g = kui_agent_graph::new("resp-graph").with_auto_traffic(false);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    let base = kui_ui::eid_hash("resp-graph");

    // Desktop 1280x760
    ag_frame(g, ui, dl, 1280.0, 760.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);

    let desk_root_b = ui.bounds_of(base);
    assert(desk_root_b.size.width <= 960.5);
    assert(desk_root_b.size.width >= 900.0);
    let desk_root_idx = find_ui_node(ui, base);
    assert(desk_root_idx >= 0 && ui.nodes[desk_root_idx].style.bg.a < 0.01);

    // Desktop shows full labels & agent detail sub-lines, non-mono header metrics, exact 46/38/36/34 tiles
    assert(has_text_exact(ui, "Orchestrator"));
    assert(has_text_exact(ui, "Web search"));
    assert(has_text_exact(ui, "Opus 5.5"));
    assert(!text_node_is_mono(ui, "$0.20"));
    assert(!text_node_is_mono(ui, "calls/min"));

    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "lead")).size.width - 46.0) < 0.5);
    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "research")).size.width - 38.0) < 0.5);
    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "you")).size.width - 36.0) < 0.5);
    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "web")).size.width - 34.0) < 0.5);

    // Narrow mobile 390x844 -> MUST fit inside 390px (NO 740px overflow!) & activate narrow mode
    ag_frame(g, ui, dl, 390.0, 844.0);
    ag_frame(g, ui, dl, 390.0, 844.0);

    let mob_root_b = ui.bounds_of(base);
    let mob_card_b = ui.bounds_of(kui_agent_graph::card_eid(base));
    let mob_stage_b = ui.bounds_of(kui_agent_graph::stage_eid(base));
    assert(mob_root_b.size.width <= 390.5);
    assert(mob_card_b.size.width <= 366.5);
    assert(mob_stage_b.size.width < 540.0);
    assert(g.measured_width < 540.0);

    // Narrow mode uses compact short names, hides model sub-lines, and shrinks tiles to 42/34/32/28
    assert(has_text_exact(ui, "Lead"));
    assert(has_text_exact(ui, "Research"));
    assert(has_text_exact(ui, "Search"));
    assert(has_text_exact(ui, "DB"));
    assert(!has_text_exact(ui, "Opus 5.5"));

    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "lead")).size.width - 42.0) < 0.5);
    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "research")).size.width - 34.0) < 0.5);
    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "you")).size.width - 32.0) < 0.5);
    assert(abs(ui.bounds_of(kui_agent_graph::node_btn_eid(base, "web")).size.width - 28.0) < 0.5);

    // Every single interactive node button stays strictly within [0, 390] horizontally
    var ni: i64 = 0;
    while ni < g.nodes.len {
        let nb = ui.bounds_of(kui_agent_graph::node_btn_eid(base, g.nodes[ni].id));
        assert(nb.origin.x >= 0.0);
        assert(nb.origin.x + nb.size.width <= 390.5);
        ni += 1;
    }
}

// --- 9. Loading Skeleton, Empty State, Reduced Motion, Hover Spotlight, Keyboard & Dark/ZH ---

fn test_loading_empty_reduced_motion_hover_keyboard_and_i18n() {
    reset_env(70.0);
    var g = kui_agent_graph::new("state-graph");
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    let base = kui_ui::eid_hash("state-graph");

    // Loading state renders shimmer skeleton and requests RAF
    g.set_loading(true);
    assert(g.is_loading());
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_graph::loading_eid(base)));
    let root_ld_idx = find_ui_node(ui, base);
    assert(root_ld_idx >= 0 && ui.nodes[root_ld_idx].style.busy);
    assert(ui.needs_redraw);

    // Loading state with reduced motion stops requesting RAF once measured
    ui.reduced_motion = true;
    ag_frame(g, ui, dl, 1280.0, 760.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    // Empty state renders pro_empty_state copy
    g.set_loading(false);
    g.set_empty(true);
    assert(g.is_empty());
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_graph::empty_eid(base)));
    assert(has_text_exact(ui, "No network nodes active"));

    // Restore live graph under reduced motion -> step_simulation clears pulses & stops RAF
    g.set_empty(false);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.pulses.len == 0);
    assert(g.ripples.len == 0);
    assert(!ui.needs_redraw);

    // Hover spotlight over "coder" updates hovered_id
    assert(hover_eid(ui, kui_agent_graph::node_btn_eid(base, "coder")));
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.has_hovered && g.hovered_id == "coder");

    // Native keyboard: Return on focused node opens modal, Escape closes modal, Space on Send burst fires burst
    let writer_eid = kui_agent_graph::node_btn_eid(base, "writer");
    let writer_node_idx = find_ui_node(ui, writer_eid);
    assert(writer_node_idx >= 0);
    assert(ui.nodes[writer_node_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[writer_node_idx].style.tab_index == 0);

    ui.set_focus(writer_eid, true);
    press_key(ui, "Return");
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "writer");

    press_key(ui, "Escape");
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.selected_node_id() == "");

    let calls_before = g.calls_per_minute();
    ui.set_focus(kui_agent_graph::burst_btn_eid(base), true);
    press_key(ui, "Space");
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(g.calls_per_minute() == calls_before + 1);

    // Dark mode + Chinese i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui.dark_mode = true;
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    ag_frame(g, ui, dl, 1280.0, 760.0);
    assert(has_text_exact(ui, "智能体调用拓扑"));
    assert(has_text_exact(ui, "发送调用簇"));
    assert(has_text_exact(ui, "主控编排器"));
    reset_env(70.0);
}

// --- 10. Session-Isolated Demo Entrypoint Across preview_slots ---

fn test_demo_session_isolation_across_preview_slots() {
    reset_env(80.0);
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);

    let base0 = kui_ui::eid_hash("agent-graph");
    assert(has_text_exact(ui0, "1 needs you"));
    assert(has_text_exact(ui1, "1 needs you"));

    // Mutate slot 0: send burst + open and approve Writer
    assert(click_eid(ui0, kui_agent_graph::burst_btn_eid(base0)));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(click_eid(ui0, kui_agent_graph::wait_chip_eid(base0)));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(click_eid(ui0, kui_agent_graph::modal_approve_eid(base0)));
    demo_frame(ui0, dl0, 1280.0, 760.0);

    assert(!has_text_exact(ui0, "1 needs you"));
    assert(has_text_exact(ui0, "Approved Writer"));

    // Slot 1 remains completely untouched!
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(has_text_exact(ui1, "1 needs you"));
    assert(!has_text_exact(ui1, "Approved Writer"));

    // Fresh session on slot 0 reinitializes cleanly via begin_demo
    var ui0_fresh = kui_ui::Ui { preview_slot: 0, .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    demo_frame(ui0_fresh, dl0_fresh, 1280.0, 760.0);
    assert(has_text_exact(ui0_fresh, "1 needs you"));
}

fn main() {
    test_default_graph_contains_five_agents_six_tools_and_amber_waiting_node();
    test_recording_calls_and_approving_amber_node_update_state_cleanly();
    test_step_simulation_pulses_ripples_heat_decay_and_auto_traffic();
    test_approve_and_decline_custom_waiting_nodes_and_err_chip_same_frame();
    test_rolling_24_call_window_and_same_frame_send_burst();
    test_modal_blank_click_guard_done_badge_and_toast_auto_dismiss_when_paused();
    test_resolve_node_positions_computes_orbital_rings_and_clamps_pins();
    test_desktop_1280_and_narrow_mobile_390_responsive_layout();
    test_loading_empty_reduced_motion_hover_keyboard_and_i18n();
    test_demo_session_isolation_across_preview_slots();
    print("agent_graph_test: all assertions passed\n");
}
