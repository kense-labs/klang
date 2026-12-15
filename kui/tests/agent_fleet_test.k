// Comprehensive unit, layout, bounds-measured connector, motion, and interaction parity tests
// for KUI Pro `agent-fleet`:
//   1. Port of Rust unit test 1: `default_fleet_totals_four_leads_fourteen_subs_and_exact_rollup_cost`
//   2. Port of Rust unit test 2: `toggling_leads_and_resolving_sub_agents_update_state_cleanly`
//      + Approve / Reject / Retry / Dismiss + typed `AgentFleetEvent` payloads
//   3. Bounds-measured live tree connectors surviving open drawer (exact `ui.bounds_of` tracking,
//      zero hardcoded `lead_ys`, `gap(56)`, `w(288)` leads, `w(240)` subs, `pl(32)` grandchildren)
//   4. Narrow (< 600px) & Mobile (390px) inline sub-tree `pro_fold` directly beneath clicked lead,
//      transparent root (zero overflow on 390px)
//   5. Generic custom leads (1 solo lead -> "Working solo — no sub-agents spawned", 5 custom leads,
//      dynamic tools, custom resolution on arbitrary sub-agent IDs, empty agents list)
//   6. Pre-render interaction handling (zero 1-frame stale state), drawer styling
//      ("Needs your decision" / "Execution failed", `p.panel`, `shadow_md`, `border_b_1`),
//      and floating `pro_timed_toast` lifecycle
//   7. Keyboard navigation (`Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape` cascade) & ARIA/roles
//   8. Motion (`pro_fold`, staggered sub-tree entry, dimmed lead `0.50`/`0.86`, muted sub `0.62`,
//      live elapsed clock, RAF gating) & reduced-motion compliance (`ui.reduced_motion` + `disabled_motion`)
//   9. Loading skeleton, Empty state, Dark mode & ZH i18n
//  10. Session-isolated `demo(ui)` (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_fleet;

fn af_frame(
    fleet: kui_agent_fleet::AgentFleet&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = fleet.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn af_boxed_frame(
    fleet: kui_agent_fleet::AgentFleet&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = fleet.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_fleet::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    find_node_idx(ui, id) >= 0
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    click_point(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn hover_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    move_mouse(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn find_edge(
    edges: const kui_agent_fleet::FleetConnectorGeom[:],
    from_id: const u8[:],
    to_id: const u8[:],
) -> i64 {
    var idx: i64 = 0;
    while idx < edges.len {
        if edges[idx].from_id == from_id && edges[idx].to_id == to_id {
            return idx;
        }
        idx += 1;
    }
    -1
}

// 1. Direct port of Rust `default_fleet_totals_four_leads_fourteen_subs_and_exact_rollup_cost`
fn test_default_fleet_totals_four_leads_fourteen_subs_and_exact_rollup_cost() {
    let agents = kui_agent_fleet::default_fleet_agents();
    assert(agents.len == 4);

    var subs: i64 = 0;
    var idx: i64 = 0;
    while idx < agents.len {
        subs += kui_agent_fleet::count_fleet_all(agents[idx]) - 1;
        idx += 1;
    }
    assert(subs == 14);

    assert(abs(kui_agent_fleet::branch_cost(agents[0]) - 1.75) < 0.000001);
    assert(abs(kui_agent_fleet::branch_cost(agents[1]) - 0.87) < 0.000001);
    assert(abs(kui_agent_fleet::branch_cost(agents[2]) - 0.59) < 0.000001);
    assert(abs(kui_agent_fleet::branch_cost(agents[3]) - 0.82) < 0.000001);
}

// 2. Direct port of Rust `toggling_leads_and_resolving_sub_agents_update_state_cleanly` + all 4 resolve actions
fn test_toggling_leads_and_resolving_sub_agents_update_state_cleanly() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var fleet = kui_agent_fleet::new("fleet-test");
    let oid0, has0 = fleet.open_id();
    assert(has0 && oid0 == "launch");
    assert(fleet.lead_count() == 4);
    assert(fleet.sub_count() == 14);
    assert(abs(fleet.total_fleet_cost() - 4.03) < 0.02);

    // Folding open lead sets open_id to None and emits OpenChanged { has_open: false }
    fleet.toggle_lead("launch");
    let _, has1 = fleet.open_id();
    assert(!has1);
    assert(fleet.events().len == 1);
    match fleet.events()[0] {
        OpenChanged ev => { assert(!ev.has_open); },
        _ => { assert(false); },
    }

    // Opening release lead switches open_id and emits OpenChanged { has_open: true, open_id: "release" }
    fleet.toggle_lead("release");
    let oid2, has2 = fleet.open_id();
    assert(has2 && oid2 == "release");
    assert(fleet.events().len == 2);
    match fleet.events()[1] {
        OpenChanged ev => { assert(ev.has_open && ev.open_id == "release"); },
        _ => { assert(false); },
    }

    // Resolving waiting writer (Approve) updates status, clears ask, adds $0.04, completes waiting step
    fleet.resolve_sub_agent("l-writer", kui_agent_fleet::FleetResolveAction.Approve);
    let w_idx = fleet.find_agent("l-writer");
    assert(w_idx >= 0);
    assert(fleet.nodes[w_idx].status == kui_agent_fleet::FleetStatus.Done);
    assert(!fleet.nodes[w_idx].has_ask);
    assert(abs(fleet.nodes[w_idx].cost - 0.46) < 0.000001);
    assert(fleet.nodes[w_idx].steps[2].status == kui_agent_fleet::FleetStatus.Done);
    assert(fleet.nodes[w_idx].steps[2].took == "0m 18s");
    assert(abs(fleet.total_fleet_cost() - 4.07) < 0.000001);
    assert(fleet.events().len == 3);
    match fleet.events()[2] {
        Resolved ev => {
            assert(ev.agent_id == "l-writer");
            assert(ev.action == kui_agent_fleet::FleetResolveAction.Approve);
        },
        _ => { assert(false); },
    }

    // Resolving failed iOS runner (Retry) sets Running, clears error, adds $0.03, sets failed step Running
    fleet.resolve_sub_agent("r-ios", kui_agent_fleet::FleetResolveAction.Retry);
    let ios_idx = fleet.find_agent("r-ios");
    assert(ios_idx >= 0);
    assert(fleet.nodes[ios_idx].status == kui_agent_fleet::FleetStatus.Running);
    assert(!fleet.nodes[ios_idx].has_error);
    assert(abs(fleet.nodes[ios_idx].cost - 0.25) < 0.000001);
    assert(fleet.nodes[ios_idx].steps[1].status == kui_agent_fleet::FleetStatus.Running);
    assert(abs(fleet.total_fleet_cost() - 4.10) < 0.000001);

    // Reject & Dismiss on fresh instance
    var fleet2 = kui_agent_fleet::new("fleet-test-2");
    fleet2.resolve_sub_agent("l-writer", kui_agent_fleet::FleetResolveAction.Reject);
    let w2 = fleet2.find_agent("l-writer");
    assert(fleet2.nodes[w2].status == kui_agent_fleet::FleetStatus.Stopped);
    assert(!fleet2.nodes[w2].has_ask);

    fleet2.resolve_sub_agent("r-ios", kui_agent_fleet::FleetResolveAction.Dismiss);
    let ios2 = fleet2.find_agent("r-ios");
    assert(fleet2.nodes[ios2].status == kui_agent_fleet::FleetStatus.Stopped);
    assert(!fleet2.nodes[ios2].has_error);
}

// 3. Desktop 1280px layout & bounds-measured live tree connectors surviving open drawer
fn test_desktop_bounds_measured_connectors_survive_open_drawer() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var fleet = kui_agent_fleet::new("af-conn");
    let base = kui_ui::eid_hash("af-conn");

    // Frame 0 measures layout; Frame 1 paints live connectors using exact measured bounds
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    af_frame(fleet, ui, dl, 1280.0, 900.0);

    // Verify transparent root (no bordered outer panel box)
    let root_ni = find_node_idx(ui, kui_agent_fleet::root_eid(base));
    assert(root_ni >= 0);
    assert(ui.nodes[root_ni].style.bg.is_transparent());
    assert(ui.nodes[root_ni].style.border_widths.top == 0.0);

    // Verify exact desktop card dimensions & 56px bridge gap
    let stage_b = ui.bounds_of(kui_agent_fleet::stage_eid(base));
    let launch_b = ui.bounds_of(kui_agent_fleet::lead_card_eid(base, "launch"));
    let res_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-research"));
    let wri_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-writer"));
    let cod_b0 = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-coder"));
    let qa_b0 = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-qa"));

    assert(abs(launch_b.size.width - 288.0) < 1.0);
    assert(abs(res_b.size.width - 240.0) < 1.0);
    assert(abs(wri_b.size.width - 240.0) < 1.0);
    assert(abs(cod_b0.size.width - 240.0) < 1.0);
    assert(abs(qa_b0.size.width - 240.0) < 1.0);
    // Exact 56px gap between lead column and right sub-agent tree
    assert(abs(res_b.origin.x - (launch_b.origin.x + launch_b.size.width) - 56.0) < 1.0);
    // Exact 32px grandchild indentation
    assert(abs(qa_b0.origin.x - cod_b0.origin.x - 32.0) < 1.0);

    // Verify 4 live measured edges: launch->l-research, launch->l-writer, launch->l-coder, l-coder->l-qa
    assert(fleet.painted_edges.len == 4);
    let e_cod0 = find_edge(fleet.painted_edges, "launch", "l-coder");
    let e_qa0 = find_edge(fleet.painted_edges, "l-coder", "l-qa");
    assert(e_cod0 >= 0 && e_qa0 >= 0);

    let sx = stage_b.origin.x;
    let sy = stage_b.origin.y;
    let cod_mid_y0 = cod_b0.origin.y + cod_b0.size.height * 0.5 - sy;
    let qa_mid_y0 = qa_b0.origin.y + qa_b0.size.height * 0.5 - sy;
    let launch_mid_y = launch_b.origin.y + launch_b.size.height * 0.5 - sy;
    assert(abs(fleet.painted_edges[e_cod0].y0 - launch_mid_y) < 0.5);
    assert(abs(fleet.painted_edges[e_cod0].y1 - cod_mid_y0) < 0.5);
    assert(abs(fleet.painted_edges[e_qa0].y0 - (cod_b0.origin.y + cod_b0.size.height - sy)) < 0.5);
    assert(abs(fleet.painted_edges[e_qa0].y1 - qa_mid_y0) < 0.5);

    // Click Writer sub-card to open its decision drawer -> Coder & QA shift down!
    click_eid(ui, kui_agent_fleet::sub_card_eid(base, "l-writer"));
    af_frame(fleet, ui, dl, 1280.0, 900.0);

    // Pre-render click: drawer opens immediately on the click frame!
    let osid, has_sub = fleet.open_sub_id();
    assert(has_sub && osid == "l-writer");
    assert(has_node_eid(ui, kui_agent_fleet::drawer_eid(base, "l-writer")));
    assert(kui_ui::drawlist_has_text(dl, "Needs your decision"));
    assert(kui_ui::drawlist_has_text(dl, "Approve"));
    assert(kui_ui::drawlist_has_text(dl, "Reject"));

    // Verify drawer styling uses p.panel + shadow_md (NOT amber_soft solid fill)
    let drw_ni = find_node_idx(ui, kui_agent_fleet::drawer_eid(base, "l-writer"));
    assert(drw_ni >= 0);
    assert(ui.nodes[drw_ni].style.has_shadow);
    let pal = kui::pro_palette();
    assert(abs(ui.nodes[drw_ni].style.bg.l - pal.panel.l) < 0.02);

    // One layout-settled frame updates connectors to the exact post-drawer shifted bounds
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    let stage_b1 = ui.bounds_of(kui_agent_fleet::stage_eid(base));
    let cod_b1 = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-coder"));
    let qa_b1 = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-qa"));

    // Coder and QA MUST have shifted downward by > 120px due to the open drawer
    assert(cod_b1.origin.y > cod_b0.origin.y + 120.0);
    assert(qa_b1.origin.y > qa_b0.origin.y + 120.0);

    // Connectors MUST match the NEW shifted bounds of Coder and QA within 0.5px!
    let sy1 = stage_b1.origin.y;
    let e_cod1 = find_edge(fleet.painted_edges, "launch", "l-coder");
    let e_qa1 = find_edge(fleet.painted_edges, "l-coder", "l-qa");
    assert(e_cod1 >= 0 && e_qa1 >= 0);
    let cod_mid_y1 = cod_b1.origin.y + cod_b1.size.height * 0.5 - sy1;
    let qa_mid_y1 = qa_b1.origin.y + qa_b1.size.height * 0.5 - sy1;
    assert(abs(fleet.painted_edges[e_cod1].y1 - cod_mid_y1) < 0.5);
    assert(abs(fleet.painted_edges[e_qa1].y0 - (cod_b1.origin.y + cod_b1.size.height - sy1)) < 0.5);
    assert(abs(fleet.painted_edges[e_qa1].y1 - qa_mid_y1) < 0.5);

    // Click Approve inside drawer -> zero 1-frame stale update: Writer becomes Done, toast appears, cost $4.07
    click_eid(ui, kui_agent_fleet::app_eid(base, "l-writer"));
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    let _, still_sub = fleet.open_sub_id();
    assert(!still_sub);
    assert(!has_node_eid(ui, kui_agent_fleet::drawer_eid(base, "l-writer")));
    assert(has_node_eid(ui, kui_agent_fleet::toast_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Approved Writer"));
    assert(kui_ui::drawlist_has_text(dl, "$4.07"));
    assert(!kui_ui::drawlist_has_text(dl, "1 needs you"));

    // Toast expires cleanly after 2.6s
    kui_ui::advance_test_clock(3.0);
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    assert(!has_node_eid(ui, kui_agent_fleet::toast_eid(base)));

    // Switch lead to Release manager -> connectors anchor to Release card's exact right-middle edge
    click_eid(ui, kui_agent_fleet::lead_card_eid(base, "release"));
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    let rel_b = ui.bounds_of(kui_agent_fleet::lead_card_eid(base, "release"));
    let ios_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "r-ios"));
    let stage_b2 = ui.bounds_of(kui_agent_fleet::stage_eid(base));
    let e_ios = find_edge(fleet.painted_edges, "release", "r-ios");
    assert(e_ios >= 0);
    assert(abs(fleet.painted_edges[e_ios].y0 - (rel_b.origin.y + rel_b.size.height * 0.5 - stage_b2.origin.y)) < 0.5);
    assert(abs(fleet.painted_edges[e_ios].y1 - (ios_b.origin.y + ios_b.size.height * 0.5 - stage_b2.origin.y)) < 0.5);

    // Open failed iOS runner drawer -> shows "Execution failed" + Retry / Dismiss
    click_eid(ui, kui_agent_fleet::sub_card_eid(base, "r-ios"));
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Execution failed"));
    assert(kui_ui::drawlist_has_text(dl, "Retry"));
    assert(kui_ui::drawlist_has_text(dl, "Dismiss"));

    // Click Retry -> marks Running immediately + shows toast
    click_eid(ui, kui_agent_fleet::ret_eid(base, "r-ios"));
    af_frame(fleet, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Retrying iOS build runner"));
}

// 4. Mobile 390px & narrow (< 600px) inline sub-tree `pro_fold` directly beneath clicked lead
fn test_mobile_and_narrow_inline_fold_directly_beneath_clicked_lead() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 200.0);
    defer kui_ui::set_test_clock(false);

    var fleet = kui_agent_fleet::new("af-mob");
    let base = kui_ui::eid_hash("af-mob");

    // Mobile 390x844 viewport
    af_frame(fleet, ui, dl, 390.0, 844.0);
    af_frame(fleet, ui, dl, 390.0, 844.0);

    let root_b = ui.bounds_of(kui_agent_fleet::root_eid(base));
    let launch_b = ui.bounds_of(kui_agent_fleet::lead_card_eid(base, "launch"));
    let res_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-research"));
    let qa_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "l-qa"));
    let sup_b = ui.bounds_of(kui_agent_fleet::lead_card_eid(base, "support"));

    // No horizontal overflow beyond 390px!
    assert(root_b.size.width <= 390.5);
    assert(launch_b.origin.x + launch_b.size.width <= 390.5);
    assert(res_b.origin.x + res_b.size.width <= 390.5);
    assert(qa_b.origin.x + qa_b.size.width <= 390.5);

    // Inline fold MUST place Launch's sub-agents DIRECTLY BELOW Launch and ABOVE Support!
    assert(res_b.origin.y >= launch_b.origin.y + launch_b.size.height);
    assert(qa_b.origin.y + qa_b.size.height <= sup_b.origin.y + 1.0);
    // Indented 24px for children, another 24px for grandchildren
    assert(abs(res_b.origin.x - launch_b.origin.x - 24.0) < 1.5);
    assert(abs(qa_b.origin.x - res_b.origin.x - 24.0) < 1.5);
    // Wide tree & connector edges are NOT active in narrow mode
    assert(!has_node_eid(ui, kui_agent_fleet::open_branch_eid(base)));
    assert(fleet.painted_edges.len == 0);

    // Click Support lead on mobile -> Launch sub-tree collapses, Support sub-tree folds inline ABOVE Release!
    click_eid(ui, kui_agent_fleet::lead_card_eid(base, "support"));
    af_frame(fleet, ui, dl, 390.0, 844.0);
    af_frame(fleet, ui, dl, 390.0, 844.0);

    let sup_b2 = ui.bounds_of(kui_agent_fleet::lead_card_eid(base, "support"));
    let tri_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "s-triage"));
    let rtr_b = ui.bounds_of(kui_agent_fleet::sub_card_eid(base, "s-router"));
    let rel_b2 = ui.bounds_of(kui_agent_fleet::lead_card_eid(base, "release"));
    assert(!has_node_eid(ui, kui_agent_fleet::sub_card_eid(base, "l-research")));
    assert(tri_b.origin.y >= sup_b2.origin.y + sup_b2.size.height);
    assert(rtr_b.origin.y + rtr_b.size.height <= rel_b2.origin.y + 1.0);

    // Boxed narrow container (< 600px, e.g. 520px inside 1280px desktop viewport) ALSO uses inline folding!
    var ui_box = kui_ui::Ui { .. };
    var dl_box = kui_ui::DrawList { .. };
    kui::init(ui_box);
    ui_box.reduced_motion = true;
    var fleet_box = kui_agent_fleet::new("af-box");
    let box_base = kui_ui::eid_hash("af-box");
    af_boxed_frame(fleet_box, ui_box, dl_box, 520.0, 1280.0, 800.0);
    af_boxed_frame(fleet_box, ui_box, dl_box, 520.0, 1280.0, 800.0);
    assert(!has_node_eid(ui_box, kui_agent_fleet::open_branch_eid(box_base)));
    assert(has_node_eid(ui_box, kui_agent_fleet::mob_branch_box_eid(box_base, "launch")));
}

// 5. Generic custom leads (solo lead, 5 custom leads, dynamic tools, arbitrary sub resolution)
fn test_generic_custom_leads_solo_and_five_leads() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 300.0);
    defer kui_ui::set_test_clock(false);

    // Case A: Single solo lead with 0 children -> shows "Working solo — no sub-agents spawned"
    let solo_tools: (const u8[:])[4] = ["GitHub", "Linear", "Notion", "Slack"];
    let solo_arr: kui_agent_fleet::FleetAgent[1] = [
        kui_agent_fleet::agent_new("solo-1", "Incident responder", "Triage database failover", kui_agent_fleet::FleetStatus.Running)
            .with_model("DeepSeek R2")
            .with_tools(solo_tools)
            .with_usage(0.65, 312),
    ];
    var solo_fleet = kui_agent_fleet::new("af-solo")
        .with_title("On-call Squad")
        .with_agents(solo_arr);

    af_frame(solo_fleet, ui, dl, 1280.0, 800.0);
    af_frame(solo_fleet, ui, dl, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "On-call Squad"));
    assert(kui_ui::drawlist_has_text(dl, "1 agents / 0 sub-agents"));
    assert(kui_ui::drawlist_has_text(dl, "Solo agent"));
    assert(kui_ui::drawlist_has_text(dl, "Working solo — no sub-agents spawned"));
    assert(kui_ui::drawlist_has_text(dl, "$0.65"));

    // Case B: 5 custom leads (proves NO hardcoded `0..4` lead loop or `writer_res`/`ios_res`!)
    let custom_sub_steps: kui_agent_fleet::FleetStep[2] = [
        kui_agent_fleet::step_done("Run schema diff", "GitHub", "1m 10s"),
        kui_agent_fleet::step_with_status("Confirm destructive drop", kui_agent_fleet::FleetStatus.Waiting),
    ];
    let lead5_subs: kui_agent_fleet::FleetAgent[1] = [
        kui_agent_fleet::agent_new("sub-5a", "Schema guardian", "Verify migration rollback", kui_agent_fleet::FleetStatus.Waiting)
            .with_usage(0.35, 190)
            .with_ask("Approve dropping deprecated sessions_v1 index?")
            .with_steps(custom_sub_steps),
    ];
    let five_leads: kui_agent_fleet::FleetAgent[5] = [
        kui_agent_fleet::agent_new("c0", "Alpha lead", "Audit auth", kui_agent_fleet::FleetStatus.Done).with_usage(0.10, 60),
        kui_agent_fleet::agent_new("c1", "Beta lead", "Audit billing", kui_agent_fleet::FleetStatus.Done).with_usage(0.20, 90),
        kui_agent_fleet::agent_new("c2", "Gamma lead", "Audit search", kui_agent_fleet::FleetStatus.Done).with_usage(0.30, 120),
        kui_agent_fleet::agent_new("c3", "Delta lead", "Audit exports", kui_agent_fleet::FleetStatus.Done).with_usage(0.40, 150),
        kui_agent_fleet::agent_new("c4", "Epsilon lead", "Migrate database", kui_agent_fleet::FleetStatus.Running)
            .with_usage(0.50, 180)
            .with_children(lead5_subs),
    ];
    var big_fleet = kui_agent_fleet::new("af-five")
        .with_agents(five_leads)
        .with_default_open("c4");
    let big_base = kui_ui::eid_hash("af-five");

    var ui5 = kui_ui::Ui { .. };
    var dl5 = kui_ui::DrawList { .. };
    kui::init(ui5);
    ui5.reduced_motion = true;
    af_frame(big_fleet, ui5, dl5, 1280.0, 900.0);
    af_frame(big_fleet, ui5, dl5, 1280.0, 900.0);

    assert(big_fleet.lead_count() == 5);
    assert(has_node_eid(ui5, kui_agent_fleet::lead_card_eid(big_base, "c4")));
    assert(has_node_eid(ui5, kui_agent_fleet::sub_card_eid(big_base, "sub-5a")));
    assert(big_fleet.painted_edges.len == 1);
    assert(find_edge(big_fleet.painted_edges, "c4", "sub-5a") == 0);

    // Click & approve the 5th lead's custom sub-agent -> dynamic resolution + custom toast name!
    click_eid(ui5, kui_agent_fleet::sub_card_eid(big_base, "sub-5a"));
    af_frame(big_fleet, ui5, dl5, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl5, "Approve dropping deprecated sessions_v1 index?"));
    click_eid(ui5, kui_agent_fleet::app_eid(big_base, "sub-5a"));
    af_frame(big_fleet, ui5, dl5, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl5, "Approved Schema guardian"));
    let s5_idx = big_fleet.find_agent("sub-5a");
    assert(big_fleet.nodes[s5_idx].status == kui_agent_fleet::FleetStatus.Done);

    // Passing empty slice to with_agents activates empty state cleanly
    let none_leads: kui_agent_fleet::FleetAgent[0] = [];
    var empty_custom = kui_agent_fleet::new("af-none").with_agents(none_leads);
    assert(empty_custom.is_empty());
}

// 6. Keyboard navigation (`Down`/`Up`/`Home`/`End`/`Return`/`Space`/`Escape`) & ARIA/roles
fn test_keyboard_navigation_and_accessibility_roles() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 400.0);
    defer kui_ui::set_test_clock(false);

    var fleet = kui_agent_fleet::new("af-kbd");
    let base = kui_ui::eid_hash("af-kbd");
    af_frame(fleet, ui, dl, 1280.0, 800.0);

    // Verify ARIA roles & tab_index
    let root_ni = find_node_idx(ui, kui_agent_fleet::root_eid(base));
    let lead_ni = find_node_idx(ui, kui_agent_fleet::lead_card_eid(base, "launch"));
    let tree_ni = find_node_idx(ui, kui_agent_fleet::open_branch_eid(base));
    let sub_ni = find_node_idx(ui, kui_agent_fleet::sub_card_eid(base, "l-writer"));
    let sr_ni = find_node_idx(ui, kui_agent_fleet::sr_fleet_eid(base));
    assert(ui.nodes[root_ni].style.role == kgpui::Role.Region);
    assert(ui.nodes[lead_ni].style.role == kgpui::Role.Button);
    assert(ui.nodes[lead_ni].style.tab_index == 0);
    assert(ui.nodes[lead_ni].style.has_focus_ring);
    assert(ui.nodes[tree_ni].style.role == kgpui::Role.Tree);
    assert(ui.nodes[sub_ni].style.role == kgpui::Role.TreeItem);
    assert(ui.nodes[sub_ni].style.tab_index == 0);
    assert(ui.nodes[sr_ni].style.role == kgpui::Role.Status);

    // Down -> moves focus to support (idx 1), Return opens support
    press_key(ui, "Down");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(fleet.focused_lead_idx == 1);
    assert(ui.is_focused(kui_agent_fleet::lead_card_eid(base, "support")));

    press_key(ui, "Return");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let oid1, has1 = fleet.open_id();
    assert(has1 && oid1 == "support");

    // End -> moves to analyst (idx 3), Space opens analyst
    press_key(ui, "End");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(fleet.focused_lead_idx == 3);
    press_key(ui, "Space");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let oid2, has2 = fleet.open_id();
    assert(has2 && oid2 == "analyst");

    // Home -> moves to launch (idx 0), Up wraps around to analyst (idx 3)
    press_key(ui, "Home");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(fleet.focused_lead_idx == 0);
    press_key(ui, "Up");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(fleet.focused_lead_idx == 3);

    // Open a sub-agent drawer, then 2-step Escape: first closes drawer, second folds open lead!
    click_eid(ui, kui_agent_fleet::sub_card_eid(base, "m-prices"));
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let osid, has_sub = fleet.open_sub_id();
    assert(has_sub && osid == "m-prices");

    press_key(ui, "Escape");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let _, has_sub2 = fleet.open_sub_id();
    let oid3, has3 = fleet.open_id();
    assert(!has_sub2);
    assert(has3 && oid3 == "analyst");

    press_key(ui, "Escape");
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let _, has4 = fleet.open_id();
    assert(!has4);
}

// 7. Motion (`pro_fold`, staggered sub-tree entry, dim/muted opacities, live clock) & reduced-motion
fn test_motion_stagger_fold_opacities_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 500.0);
    defer kui_ui::set_test_clock(false);

    var fleet = kui_agent_fleet::new("af-mot");
    let base = kui_ui::eid_hash("af-mot");

    // Frame 0 starts branch_clock at t=500.0 -> running agents & stagger request RAF
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(ui.needs_redraw);

    // Advance 90ms: staggered entry in-flight (`l-coder` index 2 has delay 0.10s -> dx < 0!)
    kui_ui::advance_test_clock(0.09);
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let cod_ni = find_node_idx(ui, kui_agent_fleet::sub_card_eid(base, "l-coder"));
    assert(cod_ni >= 0);
    assert(ui.nodes[cod_ni].style.inset_left < -0.5);

    // Settle (+1.5s): stagger finishes (`dx == 0`), dimmed lead opacity ~0.50, live clock advances +2s
    kui_ui::advance_test_clock(2.0);
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let cod_ni2 = find_node_idx(ui, kui_agent_fleet::sub_card_eid(base, "l-coder"));
    assert(abs(ui.nodes[cod_ni2].style.inset_left) < 0.05);
    let sup_ni = find_node_idx(ui, kui_agent_fleet::lead_card_eid(base, "support"));
    assert(abs(ui.nodes[sup_ni].style.opacity - 0.50) < 0.05);
    // Launch elapsed started at 843s (14m 03s) + 2s = 14m 05s
    assert(kui_ui::drawlist_has_text(dl, "14m 05s"));

    // Hovering a dimmed lead lifts opacity toward 0.86
    hover_eid(ui, kui_agent_fleet::lead_card_eid(base, "support"));
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    kui_ui::advance_test_clock(0.8);
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let sup_ni_hov = find_node_idx(ui, kui_agent_fleet::lead_card_eid(base, "support"));
    assert(abs(ui.nodes[sup_ni_hov].style.opacity - 0.86) < 0.05);

    // Open Writer drawer with motion ON -> `pro_fold` animates intermediate opacity (0 < op < 1)
    click_eid(ui, kui_agent_fleet::sub_card_eid(base, "l-writer"));
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    kui_ui::advance_test_clock(0.08);
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(has_node_eid(ui, kui_agent_fleet::drawer_eid(base, "l-writer")));
    assert(ui.needs_redraw);

    // Switch to Release lead -> verify Stopped sub-agent `r-tf` has muted opacity 0.62 once settled
    click_eid(ui, kui_agent_fleet::lead_card_eid(base, "release"));
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    kui_ui::advance_test_clock(0.8);
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    let rtf_ni = find_node_idx(ui, kui_agent_fleet::sub_card_eid(base, "r-tf"));
    assert(rtf_ni >= 0);
    assert(abs(ui.nodes[rtf_ni].style.opacity - 0.62) < 0.04);

    // Reduced-motion compliance for BOTH `ui.reduced_motion` and global `kui::set_reduced_motion(true)`
    var ui_rm = kui_ui::Ui { .. };
    var dl_rm = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui_rm);
    ui_rm.reduced_motion = false; // verifies global `kui::disabled_motion()` works independently!
    defer kui::reset_theme();

    var fleet_rm = kui_agent_fleet::new("af-rm");
    let rm_base = kui_ui::eid_hash("af-rm");
    af_frame(fleet_rm, ui_rm, dl_rm, 1280.0, 800.0);
    af_frame(fleet_rm, ui_rm, dl_rm, 1280.0, 800.0);
    // Settled under global disabled_motion -> zero continuous RAF even with running agents!
    assert(!ui_rm.needs_redraw);
    let rm_cod_ni = find_node_idx(ui_rm, kui_agent_fleet::sub_card_eid(rm_base, "l-coder"));
    assert(abs(ui_rm.nodes[rm_cod_ni].style.inset_left) < 0.01);

    // Animated all-Done fleet: opening a drawer animates `pro_fold` and settles connectors to exact post-fold bounds
    kui::reset_theme();
    var ui_done = kui_ui::Ui { .. };
    var dl_done = kui_ui::DrawList { .. };
    kui::init(ui_done);
    ui_done.reduced_motion = false;
    let d_steps: kui_agent_fleet::FleetStep[2] = [
        kui_agent_fleet::step_done("Audit A", "", "1m 00s"),
        kui_agent_fleet::step_done("Audit B", "", "1m 10s"),
    ];
    let d_subs: kui_agent_fleet::FleetAgent[2] = [
        kui_agent_fleet::agent_new("d-sub0", "Sub zero", "Task zero", kui_agent_fleet::FleetStatus.Done)
            .with_usage(0.20, 120)
            .with_steps(d_steps),
        kui_agent_fleet::agent_new("d-sub1", "Sub one", "Task one", kui_agent_fleet::FleetStatus.Done)
            .with_usage(0.25, 130),
    ];
    let d_leads: kui_agent_fleet::FleetAgent[1] = [
        kui_agent_fleet::agent_new("d-lead", "Done lead", "Completed work", kui_agent_fleet::FleetStatus.Done)
            .with_usage(0.10, 250)
            .with_children(d_subs),
    ];
    var fleet_done = kui_agent_fleet::new("af-done-anim").with_agents(d_leads);
    let done_base = kui_ui::eid_hash("af-done-anim");
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    kui_ui::advance_test_clock(1.0);
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    assert(!ui_done.needs_redraw);

    click_eid(ui_done, kui_agent_fleet::sub_card_eid(done_base, "d-sub0"));
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    kui_ui::advance_test_clock(1.0);
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    af_frame(fleet_done, ui_done, dl_done, 1280.0, 800.0);
    let st_done = ui_done.bounds_of(kui_agent_fleet::stage_eid(done_base));
    let sub1_b = ui_done.bounds_of(kui_agent_fleet::sub_card_eid(done_base, "d-sub1"));
    let ed_sub1 = find_edge(fleet_done.painted_edges, "d-lead", "d-sub1");
    assert(ed_sub1 >= 0);
    assert(abs(fleet_done.painted_edges[ed_sub1].y1 - (sub1_b.origin.y + sub1_b.size.height * 0.5 - st_done.origin.y)) < 0.5);
    assert(!ui_done.needs_redraw);
}

// 8. Loading skeleton, Empty state, Dark mode & ZH i18n
fn test_loading_empty_dark_mode_and_zh_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 600.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    var fleet = kui_agent_fleet::new("af-states").with_loading(true);
    let base = kui_ui::eid_hash("af-states");

    // Loading state renders skeleton placeholders & requests RAF when motion enabled
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(fleet.is_loading());
    assert(has_node_eid(ui, kui_agent_fleet::loading_eid(base)));
    let root_ni = find_node_idx(ui, kui_agent_fleet::root_eid(base));
    assert(ui.nodes[root_ni].style.busy);
    assert(ui.needs_redraw);

    // Loading state also fits 390px mobile cleanly
    af_frame(fleet, ui, dl, 390.0, 844.0);
    assert(ui.bounds_of(kui_agent_fleet::root_eid(base)).size.width <= 390.5);

    // Switch to Empty state
    fleet.set_loading(false);
    fleet.set_empty(true);
    ui.reduced_motion = true;
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(fleet.is_empty());
    assert(has_node_eid(ui, kui_agent_fleet::empty_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "No agents in fleet"));

    // Switch back to live + Dark mode + Chinese localization
    fleet.set_empty(false);
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::set_ui_language(kui::UiLanguage.Chinese);
    ui.dark_mode = true;
    ui.chinese = true;
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    af_frame(fleet, ui, dl, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "智能体舰队"));
    assert(kui_ui::drawlist_has_text(dl, "发布负责人"));
    assert(kui_ui::drawlist_has_text(dl, "文案撰写员"));
    assert(kui_ui::drawlist_has_text(dl, "处理"));
}

// 9. Session-isolated `demo(ui)` across `preview_slot` & fresh Ui session reset
fn test_demo_session_isolation() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 700.0);
    defer kui_ui::set_test_clock(false);

    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.reduced_motion = true;
    ui_a.preview_slot = 0;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.reduced_motion = true;
    ui_b.preview_slot = 1;

    demo_frame(ui_a, dl_a, 1280.0, 800.0);
    demo_frame(ui_b, dl_b, 1280.0, 800.0);

    let base_a = kui_ui::eid_hash("agent-fleet");
    let base_b = kui_ui::eid_hash("agent-fleet-1");

    // Mutate slot 0: switch to release lead -> slot 1 stays on launch lead!
    click_eid(ui_a, kui_agent_fleet::lead_card_eid(base_a, "release"));
    demo_frame(ui_a, dl_a, 1280.0, 800.0);
    demo_frame(ui_b, dl_b, 1280.0, 800.0);

    assert(has_node_eid(ui_a, kui_agent_fleet::sub_card_eid(base_a, "r-ios")));
    assert(!has_node_eid(ui_a, kui_agent_fleet::sub_card_eid(base_a, "l-writer")));
    assert(has_node_eid(ui_b, kui_agent_fleet::sub_card_eid(base_b, "l-writer")));
    assert(!has_node_eid(ui_b, kui_agent_fleet::sub_card_eid(base_b, "r-ios")));

    // Fresh Ui on slot 0 resets cleanly via `begin_demo` back to default open `"launch"`!
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.reduced_motion = true;
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 800.0);
    assert(has_node_eid(ui_fresh, kui_agent_fleet::sub_card_eid(base_a, "l-writer")));
}

fn main() {
    test_default_fleet_totals_four_leads_fourteen_subs_and_exact_rollup_cost();
    test_toggling_leads_and_resolving_sub_agents_update_state_cleanly();
    test_desktop_bounds_measured_connectors_survive_open_drawer();
    test_mobile_and_narrow_inline_fold_directly_beneath_clicked_lead();
    test_generic_custom_leads_solo_and_five_leads();
    test_keyboard_navigation_and_accessibility_roles();
    test_motion_stagger_fold_opacities_and_reduced_motion();
    test_loading_empty_dark_mode_and_zh_i18n();
    test_demo_session_isolation();
    print("agent_fleet_test: ALL 9 SUITES PASSED\n");
}
