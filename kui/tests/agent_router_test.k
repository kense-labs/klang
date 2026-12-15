// Comprehensive parity tests for KUI `agent-router` (AgentRouter):
//   1. Direct port of Rust `default_router_initializes_specialists_human_fallback_and_queues`
//   2. Direct port of Rust `manual_reroute_moves_request_into_target_or_human_fallback`
//   3. `advance_flight` 1.45s live transition (`Routing` -> `Routed`), specialist & router activity updates,
//      `RequestDispatched` event, `arrival_glows` top gradient wash (< 0.95s), and RAF gating
//   4. Stable request-ID manual rerouting surviving `simulate_incoming()` prepends, plus dynamic scores,
//      3 tags, custom `RouterAgent.color`, arbitrary specialist count, and safe empty `requests`
//   5. Router -> Human horizontal orange connector + ring dot + escalation pulse on wide desktop
//      (absent when stacked vertically on narrow mobile)
//   6. Two-way hover cross-highlighting (`hovered_agent_id` & `hovered_req_target`) and click-to-filter
//   7. Score modal non-dismiss on empty dialog space (`.id_u64(modal_dlg_eid)`), candidate reroute +
//      `pro_timed_toast` auto-dismiss + `Role.Status` `sr_status`, scrim/close dismiss, and 2-step `Escape`
//   8. `loading` skeleton, `empty` state (EN/ZH + empty `with_agents`), and `reduced_motion`
//   9. Desktop 1280x720 layout (`w(286)` cards, frameless root, `SPIN_ARC_SVG`, no header Simulate button)
//      and Mobile 390x844 layout (zero 560px overflow)
//  10. `demo()` session isolation across `preview_slot` (`previews[16]` + `begin_demo`)

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_router;

fn router_frame(
    rt: kui_agent_router::AgentRouter&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = rt.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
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
    let el = kui_agent_router::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn move_to(ui: kui_ui::Ui&, x: f32, y: f32) {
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

fn node_aria(ui: const kui_ui::Ui&, idx: i32) -> const u8[:] {
    if idx < 0 || idx >= ui.nodes.len { return ""; }
    let n = ui.nodes[idx];
    if n.aria_len <= 0 { return ""; }
    ui.node_str(n.aria_offset, n.aria_len)
}

fn has_gradient_quad(dl: const kui_ui::DrawList&) -> bool {
    var idx: i64 = 0;
    while idx < dl.quads.len {
        if dl.quads[idx].has_gradient { return true; }
        idx += 1;
    }
    false
}

fn count_orange_vertices_in_band(
    dl: const kui_ui::DrawList&,
    x_min: f32,
    x_max: f32,
    y_min: f32,
    y_max: f32,
) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < dl.vertices.len {
        let v = dl.vertices[idx];
        if v.x >= x_min && v.x <= x_max && v.y >= y_min && v.y <= y_max && v.a > 0.15 {
            // Orange hue has strong red, medium green, low blue (r > 0.65 && g > 0.35 && r > b + 0.30)
            if v.r > 0.65 && v.g > 0.35 && v.r > v.b + 0.30 {
                cnt += 1;
            }
        }
        idx += 1;
    }
    cnt
}

fn count_vertices_in_band(
    dl: const kui_ui::DrawList&,
    x_min: f32,
    x_max: f32,
    y_min: f32,
    y_max: f32,
) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < dl.vertices.len {
        let v = dl.vertices[idx];
        if v.x >= x_min && v.x <= x_max && v.y >= y_min && v.y <= y_max && v.a > 0.05 {
            cnt += 1;
        }
        idx += 1;
    }
    cnt
}

// 1. Direct port of Rust `default_router_initializes_specialists_human_fallback_and_queues`
fn test_default_router_initializes_specialists_human_fallback_and_queues() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let rt = kui_agent_router::new("router-test");
    assert(rt.agents.len == 4);
    var has_human = false;
    var ai: i64 = 0;
    while ai < rt.agents.len {
        if rt.agents[ai].human { has_human = true; }
        ai += 1;
    }
    assert(has_human);
    assert(rt.queue_len("billing") == 1);
    assert(rt.queue_len("tech") == 2);
    assert(rt.queue_len("sales") == 1);
    assert(rt.queue_len("human") == 0);
    assert(rt.is_flight_active());
}

// 2. Direct port of Rust `manual_reroute_moves_request_into_target_or_human_fallback`
fn test_manual_reroute_moves_request_into_target_or_human_fallback() {
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var rt = kui_agent_router::new("router-reroute");
    rt.reroute_request("r2", "human");
    assert(rt.queue_len("billing") == 0);
    assert(rt.queue_len("human") == 1);

    let r2_idx = kui_agent_router::find_request_idx(rt.requests, "r2");
    assert(r2_idx >= 0);
    assert(rt.requests[r2_idx].status == kui_agent_router::RouterRequestStatus.Escalated);
    assert(rt.requests[r2_idx].to == "human");

    // Verify typed Rerouted event payload and sr_status
    let evs = rt.events();
    assert(evs.len == 1);
    let ok_ev = match evs[0] {
        Rerouted rr => rr.request_id == "r2" && rr.target_id == "human",
        _ => false,
    };
    assert(ok_ev);
    assert(rt.sr_status_text() == "Rerouted to Support lead");
}

// 3. `advance_flight` 1.45s live transition (`Routing` -> `Routed`), arrival glow gradient wash, & RAF
fn test_advance_flight_transition_arrival_glow_and_raf() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var rt = kui_agent_router::new("flight-router");
    router_frame(rt, ui, dl, 1280.0, 720.0);

    // At t = 0.0s: r1 is still Routing, billing queue = 1, active flight requests RAF, SPIN_ARC_SVG rendered
    assert(rt.is_flight_active());
    assert(rt.queue_len("billing") == 1);
    assert(kui_ui::drawlist_has_text(dl, "1 routing"));
    assert(kui_ui::drawlist_has_text(dl, "4 routed"));
    assert(kui_ui::drawlist_has_text(dl, "Routing"));
    assert(ui.needs_redraw);
    assert(!rt.has_arrival_glow("billing"));

    // Mid-flight at t = 0.90s (stage 2: Router -> Billing): still Routing, pulse active
    kui_ui::advance_test_clock(0.90);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.is_flight_active());
    assert(rt.queue_len("billing") == 1);
    assert(ui.needs_redraw);

    // Past 1.45s (t = 1.50s): r1 transitions Routing -> Routed, billing queue = 2, arrival glow active!
    kui_ui::advance_test_clock(0.60);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.is_flight_active());
    assert(rt.queue_len("billing") == 2);
    let r1_idx = kui_agent_router::find_request_idx(rt.requests, "r1");
    assert(r1_idx >= 0 && rt.requests[r1_idx].status == kui_agent_router::RouterRequestStatus.Routed);
    let bill_idx = kui_agent_router::find_agent_idx(rt.agents, "billing");
    assert(bill_idx >= 0 && rt.agents[bill_idx].activity == "Refund for order #4821");
    assert(rt.router.activity == "Routed “Refund for order #4821” (94%)");
    assert(rt.has_arrival_glow("billing"));
    assert(has_gradient_quad(dl));
    assert(ui.needs_redraw); // arrival glow still animating (< 0.95s)

    // Verify RequestDispatched event emitted
    let evs = rt.events();
    var saw_dispatched = false;
    var ei: i64 = 0;
    while ei < evs.len {
        let ok = match evs[ei] {
            RequestDispatched rd => rd.request_id == "r1" && rd.target_id == "billing",
            _ => false,
        };
        if ok { saw_dispatched = true; }
        ei += 1;
    }
    assert(saw_dispatched);

    // Mid-swap (+0.08s): `pro_swap_label` crossfades Routing -> Ready, arrival glow still active
    kui_ui::advance_test_clock(0.08);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Ready"));

    // Settled (+0.22s, total 0.30s after landing): rolling count finishes 4 -> 5, glow still < 0.95s
    kui_ui::advance_test_clock(0.22);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Ready"));
    assert(kui_ui::drawlist_has_text(dl, "5 routed"));
    assert(rt.has_arrival_glow("billing"));
    assert(has_gradient_quad(dl));

    // Advance past 0.95s arrival glow window -> glow expires cleanly!
    kui_ui::advance_test_clock(0.75);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_arrival_glow("billing"));
    assert(!has_gradient_quad(dl));
}

// 4. Stable request-ID rerouting surviving `simulate_incoming()` prepends + dynamic API (3 tags, custom color, empty requests)
fn test_stable_id_reroute_survives_simulate_incoming_and_custom_api() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var rt = kui_agent_router::new("stable-router");
    // Manually reroute r2 -> sales BEFORE any incoming simulations
    rt.reroute_request("r2", "sales");
    assert(rt.queue_len("billing") == 0);
    assert(rt.queue_len("sales") == 2);

    // Prepend 3 simulated incoming requests (shifts indices of r1..r5 by +3!)
    rt.simulate_incoming(false); // sim-0 -> human (41%)
    kui_ui::advance_test_clock(1.50);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.queue_len("human") == 1);

    rt.simulate_incoming(false); // sim-1 -> tech (96%)
    kui_ui::advance_test_clock(1.50);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.queue_len("tech") == 3);

    rt.simulate_incoming(false); // sim-2 -> sales (92%)
    kui_ui::advance_test_clock(1.50);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    // r2 MUST STILL be routed to sales (never corrupted by prepended indices!), and r3/r4/r5 untouched!
    let r2_idx = kui_agent_router::find_request_idx(rt.requests, "r2");
    let r3_idx = kui_agent_router::find_request_idx(rt.requests, "r3");
    let r5_idx = kui_agent_router::find_request_idx(rt.requests, "r5");
    assert(r2_idx >= 3); // shifted by 3 prepends!
    assert(rt.requests[r2_idx].to == "sales");
    assert(rt.requests[r2_idx].status == kui_agent_router::RouterRequestStatus.Routed);
    assert(rt.requests[r3_idx].to == "tech");
    assert(rt.requests[r5_idx].to == "sales");

    // Reroute sim-0 by its stable ID from human -> billing after further prepends
    rt.reroute_request("sim-0", "billing");
    let s0_idx = kui_agent_router::find_request_idx(rt.requests, "sim-0");
    assert(s0_idx >= 0);
    assert(rt.requests[s0_idx].to == "billing");
    assert(rt.requests[s0_idx].status == kui_agent_router::RouterRequestStatus.Routed);
    assert(rt.queue_len("human") == 0);

    // Custom API: custom color, 2 specialists (not hardcoded 3!), 3 tags on a request, and safe empty requests!
    var custom_agents: kui_agent_router::RouterAgent[..16] = [];
    custom_agents.push(
        kui_agent_router::agent_new("sec", "Security", "Claude Opus")
            .with_activity("Auditing JWT rotation")
            .with_load(0.55)
            .with_color(kui_ui::rgb(0xef4444)),
    );
    custom_agents.push(
        kui_agent_router::agent_new("infra", "Infra", "GPT-5")
            .with_activity("Checking EU pods")
            .with_load(0.15),
    );
    let three_tags: (const u8[:])[3] = ["jwt", "auth", "p0"];
    var custom_reqs: kui_agent_router::RouterRequest[..32] = [];
    custom_reqs.push(
        kui_agent_router::request_new("c1", "Token signature mismatch", "sec@corp.io", "JWKS cache stale")
            .with_channel(kui_agent_router::RouterChannel.Ticket)
            .with_routing(kui_agent_router::RouterRequestStatus.Routed, "sec", 0.97)
            .with_score("sec", 0.97)
            .with_score("infra", 0.21)
            .with_reason("Cryptographic signature mismatch belongs to Security.")
            .with_tags(three_tags),
    );
    var custom_rt = kui_agent_router::new("custom-router")
        .with_title("Incident dispatch")
        .with_router(kui_agent_router::agent_new("hub", "Triage Hub", "Claude Opus"))
        .with_agents(custom_agents)
        .with_requests(custom_reqs);
    router_frame(custom_rt, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Incident dispatch"));
    assert(kui_ui::drawlist_has_text(dl, "Triage Hub"));
    assert(kui_ui::drawlist_has_text(dl, "Security"));
    assert(kui_ui::drawlist_has_text(dl, "jwt"));
    assert(kui_ui::drawlist_has_text(dl, "auth"));
    assert(kui_ui::drawlist_has_text(dl, "p0"));

    // Safe on empty requests (`requests.len == 0`) — zero OOB crash, renders specialists & "No tasks yet"
    let empty_reqs: kui_agent_router::RouterRequest[..32] = [];
    var zero_req_rt = kui_agent_router::new("zero-req-router")
        .with_agents(custom_agents)
        .with_requests(empty_reqs);
    router_frame(zero_req_rt, ui, dl, 1280.0, 720.0);
    router_frame(zero_req_rt, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "No tasks yet"));
    assert(kui_ui::drawlist_has_text(dl, "Idle"));
    // Idle specialists + no flight + no glow + settled springs => ZERO idle RAF!
    kui_ui::advance_test_clock(0.50);
    router_frame(zero_req_rt, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);
}

// 5. Router -> Human horizontal orange connector + ring dot + escalation pulse on wide desktop
fn test_router_human_horizontal_orange_connector_and_escalation_pulse() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var rt = kui_agent_router::new("human-conn-router");
    // Render 2 frames so measured bounds settle
    router_frame(rt, ui, dl, 1280.0, 720.0);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("human-conn-router");
    let rtr_b = ui.bounds_of(kui_agent_router::router_card_eid(base));
    let hum_b = ui.bounds_of(kui_agent_router::human_tag_eid(base));
    assert(hum_b.origin.x > rtr_b.origin.x + rtr_b.size.width + 8.0);

    // At rest: horizontal connector line & ring dot exist between router right edge and human left edge
    let band_x0 = rtr_b.origin.x + rtr_b.size.width - 4.0;
    let band_x1 = hum_b.origin.x + 2.0;
    let band_y0 = rtr_b.origin.y;
    let band_y1 = rtr_b.origin.y + rtr_b.size.height;
    let rest_verts = count_vertices_in_band(dl, band_x0, band_x1, band_y0, band_y1);
    assert(rest_verts > 40);

    // Trigger manual escalation reroute to `"human"` -> emits bright orange escalation pulse along horizontal connector!
    rt.reroute_request("r2", "human");
    kui_ui::advance_test_clock(0.25);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let orange_pulse_verts = count_orange_vertices_in_band(dl, band_x0, band_x1, band_y0, band_y1);
    assert(orange_pulse_verts > 12);

    // Also hovering Human tag turns the horizontal connector orange (`human_spot -> 1.0`)
    kui_ui::advance_test_clock(1.20);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    move_to(ui, hum_b.origin.x + hum_b.size.width * 0.5, hum_b.origin.y + hum_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.30);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let hover_orange_verts = count_orange_vertices_in_band(dl, band_x0, band_x1, band_y0, band_y1);
    assert(hover_orange_verts > 20);
}

// 6. Two-way hover cross-highlighting (`hovered_agent_id` & `hovered_req_target`) + click-to-filter
fn test_hover_cross_highlighting_and_filter() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var rt = kui_agent_router::new("hover-router");
    router_frame(rt, ui, dl, 1280.0, 720.0);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("hover-router");
    let tech_b = ui.bounds_of(kui_agent_router::spec_card_eid(base, "tech"));
    let r5_b = ui.bounds_of(kui_agent_router::qitem_eid(base, "r5"));
    let inc_b = ui.bounds_of(kui_agent_router::incoming_card_eid(base));
    let hum_b = ui.bounds_of(kui_agent_router::human_tag_eid(base));

    // Direction A: hover specialist card `tech` -> sets `hovered_agent_id = "tech"`, dims Human & other specialists
    move_to(ui, tech_b.origin.x + tech_b.size.width * 0.5, tech_b.origin.y + tech_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_hovered_agent && rt.hovered_agent_id == "tech");
    kui_ui::advance_test_clock(0.35);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let hum_node = find_node_by_eid(ui, kui_agent_router::human_tag_eid(base));
    assert(hum_node >= 0 && ui.nodes[hum_node].style.opacity < 0.50);

    // Direction B: hover queued request `r5` (assigned to `sales`) -> sets `hovered_req_target = "sales"`
    move_to(ui, r5_b.origin.x + r5_b.size.width * 0.5, r5_b.origin.y + r5_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_hovered_agent);
    assert(rt.has_hovered_req_target && rt.hovered_req_target == "sales");

    // Hover incoming request `r1` (assigned to `billing`) -> sets `hovered_req_target = "billing"`
    move_to(ui, inc_b.origin.x + inc_b.size.width * 0.5, inc_b.origin.y + inc_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_hovered_req_target && rt.hovered_req_target == "billing");

    // Hover Human tag -> restores Human full opacity (`human_op -> 1.0`)
    move_to(ui, hum_b.origin.x + hum_b.size.width * 0.5, hum_b.origin.y + hum_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_hovered_agent && rt.hovered_agent_id == "human");
    kui_ui::advance_test_clock(0.35);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let hum_node2 = find_node_by_eid(ui, kui_agent_router::human_tag_eid(base));
    assert(hum_node2 >= 0 && ui.nodes[hum_node2].style.opacity > 0.90);

    // Click specialist card `tech` toggles filter on/off on the same frame
    click_at(ui, tech_b.origin.x + tech_b.size.width * 0.5, tech_b.origin.y + tech_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_filter_agent && rt.filter_agent_id == "tech");

    click_at(ui, tech_b.origin.x + tech_b.size.width * 0.5, tech_b.origin.y + tech_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_filter_agent);
}

// 7. Score modal non-dismiss on dialog body, 2-step `Escape`, candidate reroute + timed toast + `Role.Status`
fn test_modal_non_dismiss_two_step_escape_and_reroute_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var rt = kui_agent_router::new("modal-router");
    router_frame(rt, ui, dl, 1280.0, 720.0);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("modal-router");

    // Verify ARIA root Region & Role.Status live region
    let root_node = find_node_by_eid(ui, base);
    let sr_node = find_node_by_eid(ui, kui_agent_router::sr_status_eid(base));
    assert(root_node >= 0 && ui.nodes[root_node].style.role == kgpui::Role.Region);
    assert(sr_node >= 0 && ui.nodes[sr_node].style.role == kgpui::Role.Status);
    assert(node_aria(ui, sr_node) == "Routing Refund for order #4821 to Billing (94% sure)");

    // First filter on `billing`
    let bill_b = ui.bounds_of(kui_agent_router::spec_card_eid(base, "billing"));
    click_at(ui, bill_b.origin.x + bill_b.size.width * 0.5, bill_b.origin.y + bill_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_filter_agent && rt.filter_agent_id == "billing");

    // Click queued item `r2` to open score breakdown modal -> emits RequestSelected
    rt.clear_events();
    let r2_b = ui.bounds_of(kui_agent_router::qitem_eid(base, "r2"));
    click_at(ui, r2_b.origin.x + r2_b.size.width * 0.5, r2_b.origin.y + r2_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    assert(rt.has_inspect_req && rt.inspect_req_id == "r2");
    let sel_evs = rt.events();
    assert(sel_evs.len == 1);
    let saw_sel = match sel_evs[0] {
        RequestSelected rs => rs.request_id == "r2",
        _ => false,
    };
    assert(saw_sel);
    let dlg_node = find_node_by_eid(ui, kui_agent_router::modal_dlg_eid(base));
    assert(dlg_node >= 0 && ui.nodes[dlg_node].style.role == kgpui::Role.Dialog);
    assert(kui_ui::drawlist_has_text(dl, "Tax ID & invoice amendment — handled by Billing."));

    // Clicking empty space inside the dialog (e.g. near top-left inner padding / preview text) MUST NOT dismiss modal!
    let dlg_b = ui.bounds_of(kui_agent_router::modal_dlg_eid(base));
    click_at(ui, dlg_b.origin.x + 16.0, dlg_b.origin.y + 62.0);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_inspect_req && rt.inspect_req_id == "r2");

    // 2-step Escape: 1st Escape closes modal & restores focus to root, KEEPING `filter_agent_id == "billing"`!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_inspect_req);
    assert(rt.has_filter_agent && rt.filter_agent_id == "billing");
    assert(ui.is_focused(base));

    // 2nd Escape clears `filter_agent_id`!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_filter_agent);

    // Reopen modal for `r2`, click close (×) button -> dismisses modal and focuses root
    kui_ui::advance_test_clock(0.30);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    click_at(ui, r2_b.origin.x + r2_b.size.width * 0.5, r2_b.origin.y + r2_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let close_b = ui.bounds_of(kui_agent_router::modal_close_eid(base));
    click_at(ui, close_b.origin.x + close_b.size.width * 0.5, close_b.origin.y + close_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_inspect_req);
    assert(ui.is_focused(base));

    // Reopen modal for `r2`, click scrim outside dialog -> dismisses modal
    kui_ui::advance_test_clock(0.30);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    click_at(ui, r2_b.origin.x + r2_b.size.width * 0.5, r2_b.origin.y + r2_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_inspect_req);
    click_at(ui, 24.0, 24.0); // scrim corner outside centered 356px dialog
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_inspect_req);

    // Reopen modal for `r2` (re-measuring bounds since `r1` landed above `r2` after 1.45s)
    // and click candidate 3 (`Support lead` / human) -> reroutes, closes modal, shows toast & updates sr_status
    kui_ui::advance_test_clock(0.30);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let r2_b2 = ui.bounds_of(kui_agent_router::qitem_eid(base, "r2"));
    click_at(ui, r2_b2.origin.x + r2_b2.size.width * 0.5, r2_b2.origin.y + r2_b2.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    let cand3_b = ui.bounds_of(kui_agent_router::cand_eid(base, 3));
    assert(cand3_b.size.width > 100.0);
    click_at(ui, cand3_b.origin.x + cand3_b.size.width * 0.5, cand3_b.origin.y + cand3_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_inspect_req);
    assert(rt.queue_len("human") == 1);
    assert(rt.has_toast);
    kui_ui::advance_test_clock(0.10);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Rerouted to Support lead"));
    let sr_node2 = find_node_by_eid(ui, kui_agent_router::sr_status_eid(base));
    assert(node_aria(ui, sr_node2) == "Rerouted to Support lead");

    // Clicking Human fallback tag when escalated opens score modal for `r2`
    kui_ui::advance_test_clock(0.25);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    let hum_b = ui.bounds_of(kui_agent_router::human_tag_eid(base));
    click_at(ui, hum_b.origin.x + hum_b.size.width * 0.5, hum_b.origin.y + hum_b.size.height * 0.5);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(rt.has_inspect_req && rt.inspect_req_id == "r2");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_inspect_req);

    // Advance past 2.60s toast window -> toast auto-dismisses cleanly
    kui_ui::advance_test_clock(2.60);
    router_frame(rt, ui, dl, 1280.0, 720.0);
    assert(!rt.has_toast);
    assert(!kui_ui::drawlist_has_text(dl, "Rerouted to Support lead"));
}

// 8. `loading` skeleton, `empty` state (EN/ZH + empty agents), and `reduced_motion`
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    // Loading state renders skeleton and requests RAF when motion enabled
    var load_rt = kui_agent_router::new("load-router").with_loading(true);
    assert(load_rt.is_loading());
    router_frame(load_rt, ui, dl, 1280.0, 720.0);
    let lbase = kui_ui::eid_hash("load-router");
    assert(find_node_by_eid(ui, kui_agent_router::loading_eid(lbase)) >= 0);
    assert(ui.needs_redraw);

    // Reduced motion halts loading skeleton RAF
    ui.reduced_motion = true;
    router_frame(load_rt, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Empty state (EN & ZH) and empty `with_agents([])`
    ui.reduced_motion = false;
    var empty_rt = kui_agent_router::new("empty-router").with_empty(true);
    assert(empty_rt.is_empty());
    router_frame(empty_rt, ui, dl, 1280.0, 720.0);
    let ebase = kui_ui::eid_hash("empty-router");
    assert(find_node_by_eid(ui, kui_agent_router::empty_eid(ebase)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No specialist routes configured"));

    ui.chinese = true;
    router_frame(empty_rt, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "未配置分流目标智能体"));
    ui.chinese = false;

    let no_agents: kui_agent_router::RouterAgent[..16] = [];
    let no_ag_rt = kui_agent_router::new("no-ag").with_agents(no_agents);
    assert(no_ag_rt.is_empty());

    // Reduced motion immediately settles initial flight and requests ZERO RAF!
    ui.reduced_motion = true;
    var rm_rt = kui_agent_router::new("rm-router");
    router_frame(rm_rt, ui, dl, 1280.0, 720.0);
    assert(!rm_rt.is_flight_active());
    assert(rm_rt.queue_len("billing") == 2);
    assert(!rm_rt.has_arrival_glow("billing"));
    assert(!ui.needs_redraw);
}

// 9. Desktop 1280x720 & Mobile 390x844 layout (w(286) cards, frameless root, zero overflow)
fn test_desktop_1280_and_mobile_390_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x720 (Light mode)
    var rt = kui_agent_router::new("layout-router");
    router_frame(rt, ui, dl, 1280.0, 720.0);
    router_frame(rt, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("layout-router");
    let root_b = ui.bounds_of(base);
    let inc_b = ui.bounds_of(kui_agent_router::incoming_card_eid(base));
    let rtr_b = ui.bounds_of(kui_agent_router::router_card_eid(base));
    let b_bill = ui.bounds_of(kui_agent_router::spec_card_eid(base, "billing"));
    let b_tech = ui.bounds_of(kui_agent_router::spec_card_eid(base, "tech"));
    let b_sales = ui.bounds_of(kui_agent_router::spec_card_eid(base, "sales"));
    let hum_b = ui.bounds_of(kui_agent_router::human_tag_eid(base));

    // Frameless transparent root spans full 1280px, incoming & router cards are 286px centered
    assert(abs(root_b.size.width - 1280.0) < 1.0);
    assert(abs(inc_b.size.width - 286.0) < 1.0);
    assert(abs(rtr_b.size.width - 286.0) < 1.0);
    // 3 specialist columns side-by-side on same row
    assert(abs(b_bill.origin.y - b_tech.origin.y) < 1.5);
    assert(abs(b_tech.origin.y - b_sales.origin.y) < 1.5);
    assert(b_bill.origin.x < b_tech.origin.x && b_tech.origin.x < b_sales.origin.x);
    // Human pill to the right of router card
    assert(hum_b.origin.x > rtr_b.origin.x + rtr_b.size.width + 8.0);
    // No bogus "Simulate incoming" header button!
    assert(!kui_ui::drawlist_has_text(dl, "Simulate incoming"));
    // Card shadows emitted
    assert(dl.shadows.len > 0);

    // Mobile 390x844 (Dark mode)
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var mob_ui = kui_ui::Ui { .. };
    var mob_dl = kui_ui::DrawList { .. };
    kui::init(mob_ui);
    var mob_rt = kui_agent_router::new("mob-router");
    router_frame(mob_rt, mob_ui, mob_dl, 390.0, 844.0);
    router_frame(mob_rt, mob_ui, mob_dl, 390.0, 844.0);

    let mbase = kui_ui::eid_hash("mob-router");
    let mroot_b = mob_ui.bounds_of(mbase);
    let minc_b = mob_ui.bounds_of(kui_agent_router::incoming_card_eid(mbase));
    let mrtr_b = mob_ui.bounds_of(kui_agent_router::router_card_eid(mbase));
    let mhum_b = mob_ui.bounds_of(kui_agent_router::human_tag_eid(mbase));
    let mbill_b = mob_ui.bounds_of(kui_agent_router::spec_card_eid(mbase, "billing"));
    let mtech_b = mob_ui.bounds_of(kui_agent_router::spec_card_eid(mbase, "tech"));

    // Zero 560px overflow: root & all cards fit inside 390px!
    assert(mroot_b.size.width > 300.0 && mroot_b.size.width <= 390.0);
    assert(minc_b.origin.x + minc_b.size.width <= 390.5);
    assert(mrtr_b.origin.x + mrtr_b.size.width <= 390.5);
    assert(mbill_b.origin.x + mbill_b.size.width <= 390.5);
    // Stacked vertically on mobile: Human below Router, Tech below Billing
    assert(mhum_b.origin.y >= mrtr_b.origin.y + mrtr_b.size.height);
    assert(mtech_b.origin.y > mbill_b.origin.y + mbill_b.size.height);
}

// 10. `demo()` session isolation across `preview_slot` (`previews[16]` + `begin_demo`)
fn test_demo_session_isolation() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);

    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;

    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    // Open modal & reroute r2 -> human in session A (slot 0)
    let base_a = kui_ui::eid_hash("agent-router");
    let r2_a_b = ui_a.bounds_of(kui_agent_router::qitem_eid(base_a, "r2"));
    click_at(ui_a, r2_a_b.origin.x + r2_a_b.size.width * 0.5, r2_a_b.origin.y + r2_a_b.size.height * 0.5);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    let cand3_a_b = ui_a.bounds_of(kui_agent_router::cand_eid(base_a, 3));
    click_at(ui_a, cand3_a_b.origin.x + cand3_a_b.size.width * 0.5, cand3_a_b.origin.y + cand3_a_b.size.height * 0.5);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.10);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    // Session A shows escalated human count ("1 needs human"), session B stays untouched!
    assert(kui_ui::drawlist_has_text(dl_a, "1 needs human"));
    assert(!kui_ui::drawlist_has_text(dl_b, "1 needs human"));

    // Fresh Ui on slot 0 cleanly re-initializes via `begin_demo` (0 needs human)
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(!kui_ui::drawlist_has_text(dl_fresh, "1 needs human"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "Support inbox"));
}

fn main() {
    test_default_router_initializes_specialists_human_fallback_and_queues();
    test_manual_reroute_moves_request_into_target_or_human_fallback();
    test_advance_flight_transition_arrival_glow_and_raf();
    test_stable_id_reroute_survives_simulate_incoming_and_custom_api();
    test_router_human_horizontal_orange_connector_and_escalation_pulse();
    test_hover_cross_highlighting_and_filter();
    test_modal_non_dismiss_two_step_escape_and_reroute_toast();
    test_loading_empty_and_reduced_motion();
    test_desktop_1280_and_mobile_390_layout();
    test_demo_session_isolation();
    print("agent_router_test: ALL 10 TESTS PASSED\n");
}
