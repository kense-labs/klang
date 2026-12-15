// Comprehensive unit, geometry, layout, motion, responsive, and interaction parity tests
// for KUI Pro `agent-state-machine` (`AgentStateMachine`):
//   1. Direct port of Rust `default_state_machine_starts_with_ten_states_across_three_rows`
//      including `format_count`, `format_dwell_ms`, EN+ZH `tr_sm_state` (including searching/coding),
//      and `infer_provider_key` / `provider_brand_mark`
//   2. Direct port of Rust `firing_transitions_and_approving_waiting_state_advance_cleanly`
//      plus cumulative manual transition counts/visits/dwell, reject path, and 14-step `step_demo_transition`
//   3. Exact transition geometry: same-row backward loop (`x1 < x0`) + `has_spine_under` (`bottom_loop_room = 48.0`),
//      all 5 geometry branches, 10-step tapered comet tail pulse & `0.85s`/`0.78s` expiry, and real elapsed dwell (no 9s wrap!)
//   4. Dynamic custom graph (15 states, 18 transitions, 4 tools on one state -> full tools chip row in state dialog,
//      zero clobbering on `step_demo_transition`, custom labels preserved in ZH mode)
//   5. Header parity (no Step button, `Role.Status`, Final checkmark), modal blank-space non-dismiss,
//      scrim/`Escape`/Close dismiss, same-frame exit/traverse/approve/reject actions, timed toast hover-pause & auto-dismiss,
//      and unique EIDs across the rendered tree
//   6. Keyboard navigation (`Up`/`Down`/`Left`/`Right`/`Home`/`End`/`Return`/`Space`/`Escape`), ARIA roles
//      (`Region`/`Group`/`Button`/`Dialog`/`Status`), `tab_index(0)`, focus rings & hover spotlight dimming
//   7. `loading` skeleton, `empty` state (EN+ZH), idle RAF gating (0 idle RAF on settled `Final` state),
//      and reduced motion (`ui.reduced_motion` + `kui::disabled_motion()`)
//   8. Responsive Desktop 1280x760 & Mobile 390x760 (zero 560px overflow, tools threshold 108px, modal clamp)
//      and session-isolated `demo(ui)` (`previews[16]` + `kui_ui::begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_state_machine;

fn sm_frame(
    sm: kui_agent_state_machine::AgentStateMachine&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = sm.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn sm_boxed_frame(
    sm: kui_agent_state_machine::AgentStateMachine&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = sm.render(ui);
    let root = kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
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
    let el = kui_agent_state_machine::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, target: u64) {
    let b = ui.bounds_of(target);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    click_point(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn hover_eid(ui: kui_ui::Ui&, target: u64) {
    let b = ui.bounds_of(target);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    move_mouse(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn find_node_idx(ui: const kui_ui::Ui&, target: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, target: u64) -> bool {
    find_node_idx(ui, target) >= 0
}

fn node_aria(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx < 0 || idx >= ui.nodes.len { return ""; }
    let n = ui.nodes[idx];
    if n.aria_len <= 0 { return ""; }
    ui.node_str(n.aria_offset, n.aria_len)
}

fn assert_unique_eids(ui: const kui_ui::Ui&) {
    var i: i64 = 0;
    while i < ui.nodes.len {
        let a = ui.nodes[i].eid;
        if a != 0 {
            var j: i64 = i + 1;
            while j < ui.nodes.len {
                assert(ui.nodes[j].eid != a);
                j += 1;
            }
        }
        i += 1;
    }
}

// 1. Direct port of Rust `default_state_machine_starts_with_ten_states_across_three_rows`
fn test_default_state_machine_starts_with_ten_states_across_three_rows() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Exact Rust formatter assertions + edge cases
    assert(kui_agent_state_machine::format_count(1284) == "1,284");
    assert(kui_agent_state_machine::format_count(12500) == "12K");
    assert(kui_agent_state_machine::format_count(1005) == "1,005");
    assert(kui_agent_state_machine::format_count(1050) == "1,050");
    assert(kui_agent_state_machine::format_count(999) == "999");
    assert(kui_agent_state_machine::format_count(0) == "0");

    assert(kui_agent_state_machine::format_dwell_ms(65000) == "1m 05s");
    assert(kui_agent_state_machine::format_dwell_ms(4200) == "4.2s");
    assert(kui_agent_state_machine::format_dwell_ms(12300) == "12s");
    assert(kui_agent_state_machine::format_dwell_ms(5000) == "5s");
    assert(kui_agent_state_machine::format_dwell_ms(750) == "750ms");

    let sm = kui_agent_state_machine::new("sm-test");
    assert(sm.states.len == 10);
    assert(sm.transitions.len == 15);
    var max_row: i64 = 0;
    var si: i64 = 0;
    while si < sm.states.len {
        if sm.states[si].row > max_row { max_row = sm.states[si].row; }
        si += 1;
    }
    assert(max_row == 2);
    assert(sm.current_state_id() == "reading-results");
    assert(sm.total_transitions() == 14);
    assert(sm.has_pulse && sm.pulse_tx_id == "t-call-read");

    // EN & ZH state label localization including `searching` and `coding`
    var ui = kui_ui::Ui { .. };
    ui.chinese = false;
    assert(kui_agent_state_machine::tr_sm_state(ui, "searching", "x") == "Searching");
    assert(kui_agent_state_machine::tr_sm_state(ui, "coding", "x") == "Coding");
    assert(kui_agent_state_machine::tr_sm_state(ui, "reading-results", "x") == "Reading results");
    ui.chinese = true;
    assert(kui_agent_state_machine::tr_sm_state(ui, "searching", "x") == "检索上下文");
    assert(kui_agent_state_machine::tr_sm_state(ui, "coding", "x") == "编写补丁");
    assert(kui_agent_state_machine::tr_sm_state(ui, "planning", "x") == "任务规划");
    assert(kui_agent_state_machine::tr_sm_state(ui, "waiting", "x") == "等待确认");
    assert(kui_agent_state_machine::tr_sm_state(ui, "custom-id", "Fallback") == "Fallback");

    // Provider key & brand inference
    assert(kui_agent_state_machine::infer_provider_key("Claude Opus 5.5") == "claude");
    assert(kui_agent_state_machine::infer_provider_key("Sonnet 4.5") == "claude");
    assert(kui_agent_state_machine::infer_provider_key("Gemini 3 Pro") == "gemini");
    assert(kui_agent_state_machine::infer_provider_key("GPT-5.5 Codex") == "openai");
    assert(kui_agent_state_machine::provider_brand_mark("Claude Opus 5.5") == kui::BrandMark.Claude);
    assert(kui_agent_state_machine::provider_brand_mark("Gemini 3 Pro") == kui::BrandMark.Gemini);
    assert(kui_agent_state_machine::provider_brand_mark("GPT-5.5") == kui::BrandMark.OpenAi);
}

// 2. Direct port of Rust `firing_transitions_and_approving_waiting_state_advance_cleanly`
//    + cumulative counts/visits/dwell, rejection, and 14-step `step_demo_transition`
fn test_firing_transitions_and_approving_waiting_state_advance_cleanly() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var sm = kui_agent_state_machine::new("sm-step");
    let wait_si = kui_agent_state_machine::find_state_idx(sm.states, "waiting");
    let test_si = kui_agent_state_machine::find_state_idx(sm.states, "testing");
    let done_si = kui_agent_state_machine::find_state_idx(sm.states, "done");
    let call_si = kui_agent_state_machine::find_state_idx(sm.states, "calling-tool");
    assert(wait_si >= 0 && test_si >= 0 && done_si >= 0 && call_si >= 0);

    // Advance 2.5s before firing -> `calling-tool` accumulates elapsed dwell!
    let call_dwell_before = sm.states[call_si].dwell_ms;
    kui_ui::advance_test_clock(2.5);
    sm.fire_transition("t-call-wait");
    assert(sm.current_state_id() == "waiting");
    assert(sm.total_transitions() == 15);
    assert(sm.states[call_si].dwell_ms == call_dwell_before + 2500);
    assert(sm.states[wait_si].visits == 1);
    assert(sm.states[wait_si].dwell_ms == 1200);
    assert(sm.has_pulse && sm.pulse_tx_id == "t-call-wait" && abs(sm.pulse_duration - 0.78) < 0.001);
    assert(sm.events().len == 1);
    match sm.events()[0] {
        Transitioned ev => {
            assert(ev.transition_id == "t-call-wait");
            assert(ev.from == "calling-tool");
            assert(ev.to == "waiting");
        },
        _ => { assert(false); },
    }

    // Approve waiting state -> advances via `t-wait-test` into `testing`, total == 16!
    sm.resolve_waiting_state(true);
    assert(sm.current_state_id() == "testing");
    assert(sm.total_transitions() == 16);
    assert(sm.states[test_si].visits == 3); // 2 + 1
    assert(sm.toast_kind == 1);
    assert(sm.events().len == 3); // Transitioned(call-wait), Transitioned(wait-test), Approved(true)
    match sm.events()[2] {
        Approved ev => {
            assert(ev.state_id == "waiting");
            assert(ev.approved);
        },
        _ => { assert(false); },
    }

    // Fire `t-test-done` -> reaches terminal `done`, total == 17!
    sm.fire_transition("t-test-done");
    assert(sm.current_state_id() == "done");
    assert(sm.total_transitions() == 17);
    assert(sm.states[done_si].visits == 1);

    // Multiple cumulative manual fires MUST preserve all counts (never overwrite/lose earlier counts!)
    let retry_ti = kui_agent_state_machine::find_transition_idx(sm.transitions, "t-call-retry");
    let wait_ti = kui_agent_state_machine::find_transition_idx(sm.transitions, "t-call-wait");
    assert(sm.transitions[wait_ti].count == 1);
    sm.fire_transition("t-call-retry");
    sm.fire_transition("t-call-retry");
    assert(sm.transitions[retry_ti].count == 3); // 1 initial + 2 fires
    assert(sm.transitions[wait_ti].count == 1); // preserved!
    assert(sm.total_transitions() == 19);

    // Reject waiting state -> returns cleanly to first state ("planning"), emits Approved(false)
    var sm_rej = kui_agent_state_machine::new("sm-rej");
    sm_rej.fire_transition("t-call-wait");
    sm_rej.clear_events();
    sm_rej.resolve_waiting_state(false);
    assert(sm_rej.current_state_id() == "planning");
    assert(sm_rej.toast_kind == 2);
    assert(sm_rej.events().len == 1);
    match sm_rej.events()[0] {
        Approved ev => {
            assert(ev.state_id == "waiting");
            assert(!ev.approved);
        },
        _ => { assert(false); },
    }

    // `step_demo_transition` advances along the canonical 14-step script and resets cleanly after `done`
    var sm_step = kui_agent_state_machine::new("sm-demo-step");
    sm_step.step_demo_transition(); // t-read-test -> testing
    assert(sm_step.current_state_id() == "testing");
    sm_step.step_demo_transition(); // t-test-fix -> fixing-error
    assert(sm_step.current_state_id() == "fixing-error");
    sm_step.step_demo_transition(); // t-fix-test -> testing
    assert(sm_step.current_state_id() == "testing");
    sm_step.step_demo_transition(); // t-test-done -> done
    assert(sm_step.current_state_id() == "done");
    sm_step.step_demo_transition(); // from done -> resets to planning, demo_step = 4
    assert(sm_step.current_state_id() == "planning");
    assert(sm_step.demo_step == 4);
    assert(sm_step.total_transitions() == 14);
}

// 3. Same-row backward loop (`x1 < x0`) + `has_spine_under` (`bottom_loop_room = 48.0`) +
//    10-step tapered comet tail pulse & expiry + real elapsed dwell clock (no 9s wrap!)
fn test_geometry_backward_loop_comet_pulse_and_real_dwell() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    // Direct geometry checks for ALL 5 branches
    let r_c0 = kui_agent_state_machine::StateRect { x: 30.0, y: 40.0, w: 158.0, h: 56.0 };
    let r_c2 = kui_agent_state_machine::StateRect { x: 434.0, y: 40.0, w: 158.0, h: 56.0 };
    let spine_bottom: f32 = 96.0;

    // Branch 1: Self-retry loop on top
    let g_self = kui_agent_state_machine::compute_transition_geometry(r_c0, r_c0, spine_bottom, 0);
    assert(g_self.pts.len == 6);
    assert(abs(g_self.dir_x) < 0.001 && abs(g_self.dir_y - 1.0) < 0.001);
    assert(g_self.pill_y < r_c0.y);

    // Branch 2: Same-row forward arrow right (`x1 > x0`) -> 13 evenly spaced points
    let g_fwd = kui_agent_state_machine::compute_transition_geometry(r_c0, r_c2, spine_bottom, 1);
    assert(g_fwd.pts.len == 13);
    assert(abs(g_fwd.dir_x - 1.0) < 0.001 && abs(g_fwd.dir_y) < 0.001);

    // Branch 3: CRITICAL FIX — Same-row backward loop underneath (`x1 < x0`)!
    let g_back0 = kui_agent_state_machine::compute_transition_geometry(r_c2, r_c0, spine_bottom, 2);
    let g_back1 = kui_agent_state_machine::compute_transition_geometry(r_c2, r_c0, spine_bottom, 3);
    assert(g_back0.pts.len == 6);
    assert(abs(g_back0.dir_x) < 0.001 && abs(g_back0.dir_y + 1.0) < 0.001); // arrowhead points UP into target bottom!
    assert(abs(g_back0.pill_y - (spine_bottom + 24.0)) < 0.01); // even idx lane_offset = 24
    assert(abs(g_back1.pill_y - (spine_bottom + 38.0)) < 0.01); // odd idx lane_offset = 38
    assert(g_back0.pts[0].y == r_c2.y + r_c2.h); // exits bottom of source
    assert(g_back0.pts[5].y == r_c0.y + r_c0.h + 2.0); // enters bottom of target

    // Verify `has_spine_under` adds `bottom_loop_room = 48.0` (vs `14.0` without backward edge)
    var two_states: kui_agent_state_machine::MachineState[..32] = [];
    two_states.push(kui_agent_state_machine::state_new("a", "Alpha", 0, 0).with_metrics(1000, 1));
    two_states.push(kui_agent_state_machine::state_new("b", "Beta", 1, 0).with_metrics(1000, 1));

    var fwd_only_tx: kui_agent_state_machine::MachineTransition[..48] = [];
    fwd_only_tx.push(kui_agent_state_machine::transition_new("t-ab", "a", "b", "next", 1));
    var sm_no_back = kui_agent_state_machine::new("no-back")
        .with_states(two_states)
        .with_transitions(fwd_only_tx);
    let nb_base = kui_ui::eid_hash("no-back");
    sm_frame(sm_no_back, ui, dl, 1280.0, 760.0);
    let h_no_back = ui.bounds_of(kui_agent_state_machine::stage_eid(nb_base)).size.height;
    assert(abs(h_no_back - (40.0 + 56.0 + 14.0)) < 0.5); // 110.0

    var back_tx: kui_agent_state_machine::MachineTransition[..48] = [];
    back_tx.push(kui_agent_state_machine::transition_new("t-ab", "a", "b", "next", 1));
    back_tx.push(kui_agent_state_machine::transition_new("t-ba", "b", "a", "retry loop", 2));
    var sm_with_back = kui_agent_state_machine::new("with-back")
        .with_states(two_states)
        .with_transitions(back_tx);
    let wb_base = kui_ui::eid_hash("with-back");
    sm_frame(sm_with_back, ui, dl, 1280.0, 760.0);
    let h_with_back = ui.bounds_of(kui_agent_state_machine::stage_eid(wb_base)).size.height;
    assert(abs(h_with_back - (40.0 + 56.0 + 48.0)) < 0.5); // 144.0 (delta = +34px!)
    assert(h_with_back > h_no_back + 30.0);

    // 10-step tapered comet tail pulse vertex check & expiry check!
    var pulse_dl = kui_ui::DrawList { .. };
    kui_agent_state_machine::paint_tx_pulse(pulse_dl, g_fwd.pts, 0.55, kui_ui::rgb(0x0190fe));
    // 10 tapered stroke segments (>= 60 verts) + 14-seg circle head (>= 42 verts)
    assert(pulse_dl.vertices.len >= 90);

    // Live machine pulse starts active (`0.85s`) and expires cleanly after `0.90s`!
    var sm_live = kui_agent_state_machine::new("live-clock");
    assert(sm_live.has_pulse);
    sm_frame(sm_live, ui, dl, 1280.0, 760.0);
    let verts_with_pulse = dl.vertices.len;
    assert(sm_live.has_pulse);

    kui_ui::advance_test_clock(0.90);
    sm_frame(sm_live, ui, dl, 1280.0, 760.0);
    assert(!sm_live.has_pulse); // expired cleanly (NEVER loops infinitely!)
    assert(dl.vertices.len < verts_with_pulse);

    // Real elapsed dwell clock: advance 14.5s -> `reading-results` (5100ms + 15400ms = 20500ms -> "20s", NEVER wraps at 9s!)
    kui_ui::advance_test_clock(14.5);
    sm_frame(sm_live, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "20s · 3×"));
}

// 4. Dynamic custom graph (>12 states, >16 transitions, 4 tools/state) + full tools chip row in state dialog
fn test_dynamic_custom_graph_and_state_dialog_tools_chips() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 120.0);
    defer kui_ui::set_test_clock(false);

    let four_tools: (const u8[:])[4] = ["GitHub", "Linear", "Slack", "Figma"];
    var custom_states: kui_agent_state_machine::MachineState[..32] = [];
    // 15 states across 3 rows x 5 cols (exceeds legacy 12-state / 4-col caps!)
    var idx: i64 = 0;
    while idx < 15 {
        let col = idx % 5;
        let row = idx / 5;
        var st = kui_agent_state_machine::state_new(str("s", idx), str("Node ", idx), col, row)
            .with_metrics(1500, 1)
            .with_description("Custom dynamic node.");
        if idx == 0 {
            st = st.with_tools(four_tools);
        }
        if idx == 14 {
            st = st.with_kind(kui_agent_state_machine::MachineStateKind.Final);
        }
        custom_states.push(st);
        idx += 1;
    }

    // 18 transitions (exceeds legacy 16-transition cap!)
    var custom_tx: kui_agent_state_machine::MachineTransition[..48] = [];
    var ti: i64 = 0;
    while ti < 14 {
        custom_tx.push(
            kui_agent_state_machine::transition_new(
                str("tx", ti),
                str("s", ti),
                str("s", ti + 1),
                str("edge ", ti),
                1,
            ).with_detail("Forward chain step."),
        );
        ti += 1;
    }
    custom_tx.push(kui_agent_state_machine::transition_new("tx-back", "s3", "s1", "rollback", 1));
    custom_tx.push(kui_agent_state_machine::transition_new("tx-self", "s2", "s2", "retry", 1));
    custom_tx.push(kui_agent_state_machine::transition_new("tx-skip1", "s0", "s5", "branch", 0));
    custom_tx.push(kui_agent_state_machine::transition_new("tx-skip2", "s5", "s10", "escalate", 0));

    var sm = kui_agent_state_machine::new("dyn-sm")
        .with_agent("Nova", "Gemini 3 Pro")
        .with_states(custom_states)
        .with_transitions(custom_tx)
        .with_current("s0");

    assert(sm.custom_data);
    assert(sm.states.len == 15);
    assert(sm.transitions.len == 18);
    assert(sm.states[0].tools.len == 4);
    assert(sm.total_transitions() == 16);

    let base = kui_ui::eid_hash("dyn-sm");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert_unique_eids(ui);
    assert(kui_ui::drawlist_has_text(dl, "Nova"));
    assert(kui_ui::drawlist_has_text(dl, "Gemini 3 Pro"));
    assert(kui_ui::drawlist_has_text(dl, "Node 14"));

    // Custom labels preserved even in ZH mode
    ui.chinese = true;
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Node 0"));
    ui.chinese = false;

    // Click `s0` -> state inspector dialog MUST render ALL 4 tool chips (GitHub, Linear, Slack, Figma)!
    click_eid(ui, kui_agent_state_machine::state_card_eid(base, "s0"));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.State);
    assert(kui_ui::drawlist_has_text(dl, "GitHub"));
    assert(kui_ui::drawlist_has_text(dl, "Linear"));
    assert(kui_ui::drawlist_has_text(dl, "Slack"));
    assert(kui_ui::drawlist_has_text(dl, "Figma"));

    // `step_demo_transition` on custom data advances without clobbering custom states/transitions!
    sm.step_demo_transition(true);
    assert(sm.current_state_id() == "s1");
    assert(sm.states.len == 15);
    assert(sm.transitions.len == 18);
}

// 5. Header parity (no Step button), Modal non-dismiss on interior click, scrim/Escape/Close dismiss,
//    same-frame exit/traverse/approve/reject actions, timed toast hover-pause & auto-dismiss
fn test_header_modals_non_dismiss_actions_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 140.0);
    defer kui_ui::set_test_clock(false);

    var sm = kui_agent_state_machine::new("modal-sm");
    let base = kui_ui::eid_hash("modal-sm");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert_unique_eids(ui);

    // Header strictly matches Rust: Atlas, Claude Opus 5.5, 14 transitions, Running · Reading results, NO Step button!
    assert(kui_ui::drawlist_has_text(dl, "Atlas"));
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus 5.5"));
    assert(kui_ui::drawlist_has_text(dl, "14 transitions"));
    assert(kui_ui::drawlist_has_text(dl, "Running · Reading results"));
    assert(!kui_ui::drawlist_has_text(dl, "Step"));

    // Click `calling-tool` state card -> opens State inspector dialog on the SAME frame!
    click_eid(ui, kui_agent_state_machine::state_card_eid(base, "calling-tool"));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert_unique_eids(ui);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.State);
    assert(sm.inspect_id == "calling-tool");
    assert(has_node_eid(ui, kui_agent_state_machine::state_dialog_eid(base)));
    assert(has_node_eid(ui, kui_agent_state_machine::scrim_eid(base)));
    assert(sm.events().len == 1);
    match sm.events()[0] {
        StateSelected ev => { assert(ev.state_id == "calling-tool"); },
        _ => { assert(false); },
    }

    // Settle modal presence spring -> check tools chips (`GitHub`, `Notion`) & exit list
    kui_ui::advance_test_clock(0.30);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "GitHub"));
    assert(kui_ui::drawlist_has_text(dl, "Notion"));
    assert(kui_ui::drawlist_has_text(dl, "Exit transitions & reasons"));
    assert(kui_ui::drawlist_has_text(dl, "needs approval"));

    // CRITICAL AUDIT FIX: Clicking empty blank space inside State dialog MUST NOT close it!
    let sdlg_b = ui.bounds_of(kui_agent_state_machine::state_dialog_eid(base));
    assert(sdlg_b.size.width >= 320.0 && sdlg_b.size.height >= 160.0);
    // Exit transition rows stretch full dialog interior width & count pills stay tight capsules
    let exit_b = ui.bounds_of(kui_agent_state_machine::state_exit_eid(base, "t-call-wait"));
    assert(exit_b.size.width >= 300.0);
    let pill_b = ui.bounds_of(kui_agent_state_machine::tx_pill_eid(base, "t-call-read"));
    assert(pill_b.size.width >= 18.0 && pill_b.size.width <= 44.0);
    click_point(ui, sdlg_b.origin.x + 8.0, sdlg_b.origin.y + 8.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.State);
    assert(sm.inspect_id == "calling-tool");
    assert(has_node_eid(ui, kui_agent_state_machine::state_dialog_eid(base)));

    // Clicking exit transition `t-call-wait` inside state dialog fires on SAME frame & closes modal!
    click_eid(ui, kui_agent_state_machine::state_exit_eid(base, "t-call-wait"));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.None);
    assert(sm.current_state_id() == "waiting");
    assert(sm.total_transitions() == 15);
    let hdr_st_idx = find_node_idx(ui, kui_agent_state_machine::hdr_status_eid(base));
    assert(node_aria(ui, hdr_st_idx) == "Needs you · Waiting for you");

    // Settle modal exit + swap label crossfade
    kui_ui::advance_test_clock(0.25);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_state_machine::state_dialog_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Needs you · Waiting for you"));

    // Click transition count pill `t-call-retry` -> opens Transition dialog on SAME frame!
    sm.clear_events();
    click_eid(ui, kui_agent_state_machine::tx_pill_eid(base, "t-call-retry"));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.Transition);
    assert(sm.inspect_id == "t-call-retry");
    assert(has_node_eid(ui, kui_agent_state_machine::tx_dialog_eid(base)));
    match sm.events()[0] {
        TransitionSelected ev => { assert(ev.transition_id == "t-call-retry"); },
        _ => { assert(false); },
    }
    kui_ui::advance_test_clock(0.30);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "timeout, retry"));
    assert(kui_ui::drawlist_has_text(dl, "Traverse now"));

    // Clicking empty space inside Transition dialog MUST NOT close it!
    let tdlg_b = ui.bounds_of(kui_agent_state_machine::tx_dialog_eid(base));
    assert(tdlg_b.size.width >= 300.0 && tdlg_b.size.height >= 120.0);
    click_point(ui, tdlg_b.origin.x + 8.0, tdlg_b.origin.y + tdlg_b.size.height - 10.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.Transition);
    assert(sm.inspect_id == "t-call-retry");

    // Clicking dark scrim outside Transition dialog DOES close it & restores focus!
    let card_b = ui.bounds_of(kui_agent_state_machine::card_eid(base));
    click_point(ui, card_b.origin.x + 10.0, card_b.origin.y + 10.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.None);
    assert(ui.is_focused(kui_agent_state_machine::card_eid(base)));
    kui_ui::advance_test_clock(0.25);
    sm_frame(sm, ui, dl, 1280.0, 760.0);

    // Open `waiting` state card and test Approve + timed toast hover-pause & auto-dismiss!
    click_eid(ui, kui_agent_state_machine::state_card_eid(base, "waiting"));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Approve"));
    assert(kui_ui::drawlist_has_text(dl, "Reject"));

    click_eid(ui, kui_agent_state_machine::approve_eid(base));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.None);
    assert(sm.current_state_id() == "testing");
    assert(sm.total_transitions() == 16);
    assert(sm.toast_kind == 1);
    assert(has_node_eid(ui, kui_agent_state_machine::toast_eid(base)));

    kui_ui::advance_test_clock(0.15);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Approved — resuming state machine"));

    // Hover toast past 2.60s -> stays alive while hovered AND on un-hover!
    hover_eid(ui, kui_agent_state_machine::toast_eid(base));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(3.00);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.toast_kind == 1);
    assert(has_node_eid(ui, kui_agent_state_machine::toast_eid(base)));

    move_mouse(ui, 4.0, 4.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.toast_kind == 1);

    kui_ui::advance_test_clock(2.60);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.toast_kind == 0);
    assert(!has_node_eid(ui, kui_agent_state_machine::toast_eid(base)));
}

// 6. Keyboard navigation, ARIA roles, focus rings & hover spotlight dimming
fn test_keyboard_aria_roles_and_hover_spotlight() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 180.0);
    defer kui_ui::set_test_clock(false);

    var sm = kui_agent_state_machine::new("kb-sm");
    let base = kui_ui::eid_hash("kb-sm");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);

    // Verify ARIA roles, labels, tab_index(0), and focus rings
    let card_idx = find_node_idx(ui, kui_agent_state_machine::card_eid(base));
    let stage_idx = find_node_idx(ui, kui_agent_state_machine::stage_eid(base));
    let status_idx = find_node_idx(ui, kui_agent_state_machine::hdr_status_eid(base));
    let st_idx = find_node_idx(ui, kui_agent_state_machine::state_card_eid(base, "planning"));
    let pill_idx = find_node_idx(ui, kui_agent_state_machine::tx_pill_eid(base, "t-plan-call"));
    assert(card_idx >= 0 && ui.nodes[card_idx].style.role == kgpui::Role.Region);
    assert(node_aria(ui, card_idx) == "Atlas state machine");
    assert(stage_idx >= 0 && ui.nodes[stage_idx].style.role == kgpui::Role.Group);
    assert(status_idx >= 0 && ui.nodes[status_idx].style.role == kgpui::Role.Status);
    assert(st_idx >= 0 && ui.nodes[st_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[st_idx].style.tab_index == 0 && ui.nodes[st_idx].style.has_focus_ring);
    assert(pill_idx >= 0 && ui.nodes[pill_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[pill_idx].style.tab_index == 0 && ui.nodes[pill_idx].style.has_focus_ring);

    // Arrow / Home / End keyboard traversal across state cards
    ui.set_focus(kui_agent_state_machine::state_card_eid(base, "planning"), true);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    press_key(ui, "Right");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(kui_agent_state_machine::state_card_eid(base, "calling-tool")));

    press_key(ui, "End");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(kui_agent_state_machine::state_card_eid(base, "fixing-error")));

    press_key(ui, "Home");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(kui_agent_state_machine::state_card_eid(base, "planning")));

    // Press `Return` on focused state card -> opens State dialog (`Role.Dialog`)!
    press_key(ui, "Return");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.State);
    assert(sm.inspect_id == "planning");
    let sdlg_idx = find_node_idx(ui, kui_agent_state_machine::state_dialog_eid(base));
    assert(sdlg_idx >= 0 && ui.nodes[sdlg_idx].style.role == kgpui::Role.Dialog);
    assert(node_aria(ui, sdlg_idx) == "Planning");

    // Press `Escape` -> dismisses modal and restores focus to `card_eid(base)`!
    press_key(ui, "Escape");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.None);
    assert(ui.is_focused(kui_agent_state_machine::card_eid(base)));

    kui_ui::advance_test_clock(0.25);
    sm_frame(sm, ui, dl, 1280.0, 760.0);

    // Focus transition count pill and press `Space` -> opens Transition dialog, then `Return` on Traverse now!
    ui.set_focus(kui_agent_state_machine::tx_pill_eid(base, "t-read-write"), true);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    press_key(ui, "Space");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.Transition);
    assert(sm.inspect_id == "t-read-write");

    ui.set_focus(kui_agent_state_machine::fire_tx_btn_eid(base), true);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    press_key(ui, "Return");
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    assert(sm.current_state_id() == "writing-answer");
    assert(sm.total_transitions() == 15);
    assert(sm.inspect_kind == kui_agent_state_machine::MachineInspect.None);

    kui_ui::advance_test_clock(0.25);
    sm_frame(sm, ui, dl, 1280.0, 760.0);

    // Hover `planning` card -> non-incident states (`done`) dim toward `0.32` & non-incident pills toward `0.22`!
    hover_eid(ui, kui_agent_state_machine::state_card_eid(base, "planning"));
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    let plan_ni = find_node_idx(ui, kui_agent_state_machine::state_card_eid(base, "planning"));
    let done_ni = find_node_idx(ui, kui_agent_state_machine::state_card_eid(base, "done"));
    let inc_pill = find_node_idx(ui, kui_agent_state_machine::tx_pill_eid(base, "t-plan-call"));
    let far_pill = find_node_idx(ui, kui_agent_state_machine::tx_pill_eid(base, "t-test-done"));
    assert(plan_ni >= 0 && done_ni >= 0 && inc_pill >= 0 && far_pill >= 0);
    assert(ui.nodes[plan_ni].style.opacity > 0.95);
    assert(ui.nodes[done_ni].style.opacity < 0.45);
    assert(ui.nodes[inc_pill].style.opacity > 0.95);
    assert(ui.nodes[far_pill].style.opacity < 0.35);

    move_mouse(ui, 4.0, 4.0);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    sm_frame(sm, ui, dl, 1280.0, 760.0);
    let done_after = find_node_idx(ui, kui_agent_state_machine::state_card_eid(base, "done"));
    assert(ui.nodes[done_after].style.opacity > 0.95);
}

// 7. Loading skeleton, Empty state (EN+ZH), RAF gating (0 idle RAF on settled Final), and Reduced Motion
fn test_loading_empty_raf_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 220.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    // Loading skeleton: requests RAF when motion enabled, stops under reduced motion
    var load_sm = kui_agent_state_machine::new("load-sm").with_loading(true);
    let lbase = kui_ui::eid_hash("load-sm");
    assert(load_sm.is_loading());
    sm_frame(load_sm, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_agent_state_machine::loading_eid(lbase)));
    let lcard_idx = find_node_idx(ui, kui_agent_state_machine::card_eid(lbase));
    assert(lcard_idx >= 0 && ui.nodes[lcard_idx].style.busy);
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    sm_frame(load_sm, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    load_sm.set_loading(false);
    assert(!load_sm.is_loading());
    sm_frame(load_sm, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_agent_state_machine::stage_eid(lbase)));

    // Empty state: explicit `with_empty(true)`, runtime `set_empty`, and empty states slice (EN & ZH, ZERO RAF!)
    ui.reduced_motion = false;
    var empty_sm = kui_agent_state_machine::new("empty-sm").with_empty(true);
    let ebase = kui_ui::eid_hash("empty-sm");
    assert(empty_sm.is_empty());
    sm_frame(empty_sm, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_agent_state_machine::empty_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "No states defined"));
    assert(!ui.needs_redraw);

    ui.chinese = true;
    sm_frame(empty_sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "未定义状态节点"));
    ui.chinese = false;

    let no_states: kui_agent_state_machine::MachineState[..1] = [];
    let auto_empty = kui_agent_state_machine::new("auto-empty").with_states(no_states);
    assert(auto_empty.is_empty());

    // Normal active state requests RAF (live dwell + breathe glow + avatar)
    var active_sm = kui_agent_state_machine::new("active-raf");
    sm_frame(active_sm, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);

    // Terminal `Final` state ("done") renders `pro_check_draw` in header + card and drops to ZERO idle RAF once settled!
    var done_sm = kui_agent_state_machine::new("done-raf");
    done_sm.fire_transition("t-write-done");
    assert(done_sm.current_state_id() == "done");
    sm_frame(done_sm, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Finished · Done"));
    assert(ui.needs_redraw); // pulse (0.78s) + check_draw + swap_label still running!
    kui_ui::advance_test_clock(1.20);
    sm_frame(done_sm, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    sm_frame(done_sm, ui, dl, 1280.0, 760.0);
    assert(!done_sm.has_pulse);
    assert(!ui.needs_redraw); // 0 idle RAF once settled at Final!

    // Reduced motion via `ui.reduced_motion` halts ALL RAF (active state, modal, toast!)
    ui.reduced_motion = true;
    var rm_sm = kui_agent_state_machine::new("rm-sm");
    sm_frame(rm_sm, ui, dl, 1280.0, 760.0);
    sm_frame(rm_sm, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);
    rm_sm.fire_transition("t-call-wait", true);
    rm_sm.resolve_waiting_state(true, true);
    sm_frame(rm_sm, ui, dl, 1280.0, 760.0);
    assert(rm_sm.toast_kind == 1);
    assert(!ui.needs_redraw);

    // Reduced motion via global `kui::disabled_motion()` (`theme_global_mut().reduced_motion`) ALSO halts ALL RAF!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    var dm_sm = kui_agent_state_machine::new("dm-sm");
    sm_frame(dm_sm, ui, dl, 1280.0, 760.0);
    sm_frame(dm_sm, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);
    kui::theme_global_mut().reduced_motion = false;
}

// 8. Responsive Desktop 1280x760 + Mobile 390x760 (zero 560px overflow!) & `demo()` session isolation
fn test_desktop_mobile_responsive_and_demo_session_isolation() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 260.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    // --- Desktop 1280x760 (Light) ---
    var ui_desk = kui_ui::Ui { .. };
    var dl_desk = kui_ui::DrawList { .. };
    kui::init(ui_desk);
    var sm_desk = kui_agent_state_machine::new("desk-sm");
    let dbase = kui_ui::eid_hash("desk-sm");
    sm_frame(sm_desk, ui_desk, dl_desk, 1280.0, 760.0);
    sm_frame(sm_desk, ui_desk, dl_desk, 1280.0, 760.0);

    let dcard_b = ui_desk.bounds_of(kui_agent_state_machine::card_eid(dbase));
    assert(abs(dcard_b.size.width - 940.0) < 1.5);
    assert(dcard_b.origin.x >= 160.0); // centered in 1280px
    assert(dl_desk.shadows.len > 0); // pro_card_shadow + active breathing shadow_md
    assert(dl_desk.vertices.len > 250); // arrows + arrowheads + comet pulse + SVGs
    let plan_b_desk = ui_desk.bounds_of(kui_agent_state_machine::state_card_eid(dbase, "planning"));
    assert(abs(plan_b_desk.size.width - 158.0) < 1.0); // max card_w = 158.0

    // --- Mobile 390x760 (Dark, boxed at 358px matching AffectProStage 16px side padding) ---
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var ui_mob = kui_ui::Ui { .. };
    var dl_mob = kui_ui::DrawList { .. };
    kui::init(ui_mob);
    ui_mob.reduced_motion = true;
    var sm_mob = kui_agent_state_machine::new("mob-sm");
    let mbase = kui_ui::eid_hash("mob-sm");
    sm_boxed_frame(sm_mob, ui_mob, dl_mob, 358.0, 390.0, 760.0);
    sm_boxed_frame(sm_mob, ui_mob, dl_mob, 358.0, 390.0, 760.0);

    let mcard_b = ui_mob.bounds_of(kui_agent_state_machine::card_eid(mbase));
    assert(mcard_b.size.width > 300.0 && mcard_b.size.width <= 358.5);
    assert(mcard_b.origin.x + mcard_b.size.width <= 390.0); // ZERO 560px mobile overflow!

    // At 358px card width, card_w clamps to 88.0 (< 108.0 tools threshold)
    let plan_b_mob = ui_mob.bounds_of(kui_agent_state_machine::state_card_eid(mbase, "planning"));
    assert(abs(plan_b_mob.size.width - 88.0) < 1.0);

    // Open State dialog on 390px mobile -> fits cleanly inside mobile card!
    click_eid(ui_mob, kui_agent_state_machine::state_card_eid(mbase, "planning"));
    sm_boxed_frame(sm_mob, ui_mob, dl_mob, 358.0, 390.0, 760.0);
    let mob_sdlg_b = ui_mob.bounds_of(kui_agent_state_machine::state_dialog_eid(mbase));
    assert(mob_sdlg_b.size.width > 220.0 && mob_sdlg_b.size.width <= mcard_b.size.width - 28.0);
    assert(mob_sdlg_b.origin.x >= mcard_b.origin.x);
    assert(mob_sdlg_b.origin.x + mob_sdlg_b.size.width <= mcard_b.origin.x + mcard_b.size.width);

    // Full-width 390x760 (without outer stage box) ALSO fits <= 390px!
    sm_frame(sm_mob, ui_mob, dl_mob, 390.0, 760.0);
    sm_frame(sm_mob, ui_mob, dl_mob, 390.0, 760.0);
    let mcard_full = ui_mob.bounds_of(kui_agent_state_machine::card_eid(mbase));
    assert(mcard_full.size.width <= 390.5);

    // --- Session-isolated `demo(ui)` across `preview_slot` + `begin_demo` ---
    kui::reset_theme();
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    ui_a.reduced_motion = true;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);

    let base_a = kui_ui::eid_hash("agent-state-machine");
    let base_b = kui_ui::eid_hash("agent-state-machine-1");

    // Mutate session A: open `calling-tool` and fire `t-call-wait` -> session A enters `Waiting for you`
    click_eid(ui_a, kui_agent_state_machine::state_card_eid(base_a, "calling-tool"));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    click_eid(ui_a, kui_agent_state_machine::state_exit_eid(base_a, "t-call-wait"));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Needs you · Waiting for you"));
    assert(kui_ui::drawlist_has_text(dl_a, "15 transitions"));

    // Session B MUST remain completely isolated at `Running · Reading results` / `14 transitions`!
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl_b, "Running · Reading results"));
    assert(kui_ui::drawlist_has_text(dl_b, "14 transitions"));

    // Fresh Ui on slot 0 cleanly re-initializes via `begin_demo` back to default state!
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 760.0);
    demo_frame(ui_fresh, dl_fresh, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Running · Reading results"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "14 transitions"));
    assert(has_node_eid(ui_fresh, kui_agent_state_machine::state_card_eid(base_a, "reading-results")));
    assert(has_node_eid(ui_b, kui_agent_state_machine::state_card_eid(base_b, "reading-results")));
}

fn main() {
    test_default_state_machine_starts_with_ten_states_across_three_rows();
    test_firing_transitions_and_approving_waiting_state_advance_cleanly();
    test_geometry_backward_loop_comet_pulse_and_real_dwell();
    test_dynamic_custom_graph_and_state_dialog_tools_chips();
    test_header_modals_non_dismiss_actions_and_toast();
    test_keyboard_aria_roles_and_hover_spotlight();
    test_loading_empty_raf_and_reduced_motion();
    test_desktop_mobile_responsive_and_demo_session_isolation();
    print("agent_state_machine_test: ALL 8 TESTS PASSED\n");
}
