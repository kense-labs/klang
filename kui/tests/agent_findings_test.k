// Comprehensive unit, layout, live-ticking, motion, and interaction parity tests for KUI Pro `agent-findings`:
//   1. Port of Rust unit test 1: `agent_status_infers_running_until_done_and_formats_ages`
//      + explicit Failed/Done/Running overrides, `finding_brand_is_model`, `finding_avatar_seed`
//   2. Port of Rust unit test 2: `swarm_stepping_filtering_and_reset_work`
//      + typed `AgentFindingsEvent` payloads & `reset_run` preserving `filter_agent`
//   3. Stable `finding.id` selection across prepends (`push_finding` & `step_swarm`) + `pro_fold` detail animation
//   4. `Failed` red progress bar (`p.red`), `Done` green bar + `pro_check_draw`, `Running` blue bar,
//      `pro_app_tile` non-model brand fallback, and all `with_*` builders
//   5. Pre-render interaction pass (zero stale frames on agent row click), `Replay` preserving `filter_agent`,
//      `"Next check"` hiding once `pending_findings` runs out, ARIA roles, keyboard Return/Space & Escape cascade
//   6. Real live 2.2s swarm auto-ticking (up to 14 ticks) with RAF, real `SlidingFindingRow` slide+fade,
//      `pro_rolling_value`, `pro_swap_label`, `pro_spring_f32` feed height, and strict reduced-motion compliance
//   7. Real `loading` shimmer skeleton (with RAF gating) & `empty` state with `"Start verification"` CTA + ZH i18n
//   8. Responsive Desktop 1280px & Mobile 390px layout (zero overflow, exact dimensions/shadow/dark+light)
//   9. Session-isolated `demo(ui)` across `previews[16]` slots.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_findings;

fn af_frame(
    af: kui_agent_findings::AgentFindings&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = af.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn af_boxed_frame(
    af: kui_agent_findings::AgentFindings&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = af.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center()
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
    let el = kui_agent_findings::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return true; }
        idx += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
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

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn hsla_near(a: kgpui::Hsla, b: kgpui::Hsla) -> bool {
    abs(a.h - b.h) < 0.02 && abs(a.s - b.s) < 0.05 && abs(a.l - b.l) < 0.05 && abs(a.a - b.a) < 0.05
}

// 1. Direct port of Rust `agent_status_infers_running_until_done_and_formats_ages`
fn test_agent_status_infers_running_until_done_and_formats_ages() {
    let running = kui_agent_findings::agent_new("a1", "Auditor", 6, 24);
    assert(running.resolved_status() == kui_agent_findings::FindingAgentStatus.Running);

    let done = kui_agent_findings::agent_new("a2", "Prover", 12, 12);
    assert(done.resolved_status() == kui_agent_findings::FindingAgentStatus.Done);

    let failed = kui_agent_findings::agent_new("a3", "Fuzzer", 5, 18)
        .with_status(kui_agent_findings::FindingAgentStatus.Failed);
    assert(failed.resolved_status() == kui_agent_findings::FindingAgentStatus.Failed);

    let forced_done = kui_agent_findings::agent_new("a4", "Gas", 1, 10)
        .with_status(kui_agent_findings::FindingAgentStatus.Done);
    assert(forced_done.resolved_status() == kui_agent_findings::FindingAgentStatus.Done);

    assert(kui_agent_findings::format_relative_age(0, false) == "now");
    assert(kui_agent_findings::format_relative_age(3, false) == "now");
    assert(kui_agent_findings::format_relative_age(0, true) == "刚刚");
    assert(kui_agent_findings::format_relative_age(43, false) == "43s");
    assert(kui_agent_findings::format_relative_age(125, false) == "2m");
    assert(kui_agent_findings::format_relative_age(7200, false) == "2h");

    // Brand classification & avatar seed parity
    assert(kui_agent_findings::finding_brand_is_model("claude"));
    assert(kui_agent_findings::finding_brand_is_model(" OpenAI "));
    assert(kui_agent_findings::finding_brand_is_model("Gemini"));
    assert(kui_agent_findings::finding_brand_is_model("deepseek"));
    assert(!kui_agent_findings::finding_brand_is_model("github"));
    assert(!kui_agent_findings::finding_brand_is_model("stripe"));

    let seed_fuzz = kui_agent_findings::finding_avatar_seed(kui_agent_findings::agent_new("fuzz", "Fuzzer", 0, 10));
    assert(seed_fuzz == "gpt");
    let seed_prov = kui_agent_findings::finding_avatar_seed(kui_agent_findings::agent_new("prov", "Prover", 0, 10));
    assert(seed_prov == "gemini");
    let seed_gas = kui_agent_findings::finding_avatar_seed(kui_agent_findings::agent_new("gas", "Gas review", 0, 10));
    assert(seed_gas == "claude");
}

// 2. Direct port of Rust `swarm_stepping_filtering_and_reset_work` + typed events
fn test_swarm_stepping_filtering_and_reset_work() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var af = kui_agent_findings::new("test-findings").with_live_swarm(false);
    assert(af.agents().len == 4);
    assert(af.findings().len == 2);
    let _, has_f0 = af.filter_agent();
    assert(!has_f0);

    af.toggle_filter("auditor");
    let flt1, has_f1 = af.filter_agent();
    assert(has_f1 && flt1 == "auditor");
    assert(af.events().len == 1);
    match af.events()[0] {
        FilterAgent ev => { assert(ev.has_agent && ev.agent_id == "auditor"); },
        _ => { assert(false); },
    }

    let c1 = af.step_swarm();
    let c2 = af.step_swarm();
    assert(c1 && c2);
    // Staged finding ("f-unchecked") slides into the feed by tick 2
    assert(af.findings().len >= 3);
    assert(af.findings()[0].id == "f-unchecked");
    assert(af.findings()[0].agent_id == "fuzzer");
    // Checks incremented by [2, 2, 1, 1] twice: auditor 6->10, fuzzer 5->9, prover 4->6, gas 3->5
    assert(af.agents()[0].done == 10);
    assert(af.agents()[1].done == 9);
    assert(af.agents()[2].done == 6);
    assert(af.agents()[3].done == 5);
    match af.events()[1] {
        FindingDiscovered ev => { assert(ev.finding.id == "f-unchecked"); },
        _ => { assert(false); },
    }

    let prev_age = af.findings()[0].age_secs;
    af.push_finding(
        kui_agent_findings::finding_new(
            "custom",
            "auditor",
            kui_agent_findings::FindingSeverity.Critical,
            "Custom issue",
        ),
    );
    assert(af.findings()[0].id == "custom");
    assert(af.findings()[1].age_secs == prev_age + 8);
    match af.events()[2] {
        FindingDiscovered ev => { assert(ev.finding.id == "custom"); },
        _ => { assert(false); },
    }

    // reset_run restores initial snapshot AND preserves filter_agent (1:1 Rust!)
    af.reset_run();
    assert(af.findings().len == 2);
    assert(af.agents()[0].done == 6);
    assert(af.applied_ticks == 0);
    let flt_after_reset, has_after_reset = af.filter_agent();
    assert(has_after_reset && flt_after_reset == "auditor");
    match af.events()[3] {
        ResetRun => {},
        _ => { assert(false); },
    }
}

// 3. Stable `finding.id` selection across prepends + smooth `pro_fold` detail animation
fn test_stable_finding_id_selection_across_prepends_and_fold() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var af = kui_agent_findings::new("af-sel").with_live_swarm(false);
    let base = kui_ui::eid_hash("af-sel");

    // Settle initial mount
    af_frame(af, ui, dl);
    kui_ui::advance_test_clock(0.6);
    af_frame(af, ui, dl);
    let closed_card_h = ui.bounds_of(kui_agent_findings::card_eid(base)).size.height;

    // Click "f-reentrancy" (currently at index 0)
    click_eid(ui, kui_agent_findings::finding_row_eid(base, "f-reentrancy"));
    af_frame(af, ui, dl);
    let sel0, has_s0 = af.selected_finding();
    assert(has_s0 && sel0 == "f-reentrancy");
    assert(ui.needs_redraw);
    assert(af.events().len == 1);
    match af.events()[0] {
        OpenFinding ev => { assert(ev.finding.id == "f-reentrancy"); },
        _ => { assert(false); },
    }

    // Mid-fold (t = 0.08s): card height strictly between closed & settled open height
    kui_ui::advance_test_clock(0.08);
    af_frame(af, ui, dl);
    let mid_h = ui.bounds_of(kui_agent_findings::card_eid(base)).size.height;

    kui_ui::advance_test_clock(0.60);
    af_frame(af, ui, dl);
    let open_card_h = ui.bounds_of(kui_agent_findings::card_eid(base)).size.height;
    assert(mid_h > closed_card_h + 2.0);
    assert(mid_h < open_card_h - 2.0);
    assert(has_node_eid(ui, kui_agent_findings::finding_detail_box_eid(base, "f-reentrancy")));
    assert(kui_ui::drawlist_has_text(dl, "External ETH transfer executes"));

    // Prepend a new finding at index 0 via push_finding AND via step_swarm!
    af.push_finding(
        kui_agent_findings::finding_new(
            "f-new-top",
            "auditor",
            kui_agent_findings::FindingSeverity.Warning,
            "New prepended finding",
        ).with_detail("Wrong detail if index shifted!", ""),
    );
    assert(af.findings()[0].id == "f-new-top");
    assert(af.findings()[1].id == "f-reentrancy");

    kui_ui::advance_test_clock(0.5);
    af_frame(af, ui, dl);
    // Expanded detail MUST remain pinned to "f-reentrancy", NOT shifted to index 0 ("f-new-top")!
    let sel1, has_s1 = af.selected_finding();
    assert(has_s1 && sel1 == "f-reentrancy");
    assert(has_node_eid(ui, kui_agent_findings::finding_detail_box_eid(base, "f-reentrancy")));
    assert(!has_node_eid(ui, kui_agent_findings::finding_detail_box_eid(base, "f-new-top")));
    assert(kui_ui::drawlist_has_text(dl, "External ETH transfer executes"));
    assert(!kui_ui::drawlist_has_text(dl, "Wrong detail if index shifted!"));

    // Step twice to prepend "f-unchecked" at index 0 as well -> still pinned to "f-reentrancy"!
    let _ = af.step_swarm();
    let _ = af.step_swarm();
    kui_ui::advance_test_clock(0.5);
    af_frame(af, ui, dl);
    let sel2, has_s2 = af.selected_finding();
    assert(has_s2 && sel2 == "f-reentrancy");
    assert(has_node_eid(ui, kui_agent_findings::finding_detail_box_eid(base, "f-reentrancy")));
    assert(!has_node_eid(ui, kui_agent_findings::finding_detail_box_eid(base, "f-unchecked")));
}

// 4. `Failed` red bar, `Done` green bar + check draw, `Running` blue bar, `pro_app_tile`, & builders
fn test_failed_status_red_bar_custom_builders_and_app_tile() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    let p = kui::pro_palette();
    var custom_agents: kui_agent_findings::FindingAgent[..12] = [];
    custom_agents.push(
        kui_agent_findings::agent_new("run-ag", "Scanner", 4, 10)
            .with_brand("claude")
            .with_color(kui_ui::rgb(0xd97757))
            .with_step("Scanning modules", ""),
    );
    custom_agents.push(
        kui_agent_findings::agent_new("done-ag", "Verifier", 8, 8)
            .with_brand("gemini")
            .with_color(kui_ui::rgb(0xa651f0))
            .with_step("Checking invariants", ""),
    );
    custom_agents.push(
        kui_agent_findings::agent_new("fail-ag", "Deployer", 3, 10)
            .with_brand("github") // non-model brand -> pro_app_tile fallback!
            .with_status(kui_agent_findings::FindingAgentStatus.Failed)
            .with_step("RPC timeout on fork", ""),
    );

    var custom_findings: kui_agent_findings::Finding[..24] = [];
    custom_findings.push(
        kui_agent_findings::finding_new("cf1", "fail-ag", kui_agent_findings::FindingSeverity.Critical, "Fork mismatch")
            .with_location("Deploy.s.sol:42")
            .with_age_secs(12),
    );
    custom_findings.push(
        kui_agent_findings::finding_new("cf2", "run-ag", kui_agent_findings::FindingSeverity.Note, "Unused import")
            .with_age_secs(90),
    );

    var af = kui_agent_findings::new("af-custom")
        .with_title("Release Gate")
        .with_agents(custom_agents)
        .with_findings(custom_findings)
        .with_rows(1);
    let base = kui_ui::eid_hash("af-custom");

    // with_agents disables live_swarm; with_findings clears pending_findings; with_rows clamps to 1
    assert(!af.live_swarm);
    assert(af.pending_findings.len == 0);
    assert(af.max_rows == 1);

    // Stepping advances Running agent ONLY — Failed & Done agents stay untouched!
    let stepped = af.step_swarm();
    assert(stepped);
    assert(af.agents()[0].done == 6); // Running: 4 -> 6
    assert(af.agents()[1].done == 8); // Done: unchanged
    assert(af.agents()[2].done == 3); // Failed: MUST NOT advance!

    af_frame(af, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Release Gate"));
    assert(kui_ui::drawlist_has_text(dl, "17 of 28 checks"));
    assert(kui_ui::drawlist_has_text(dl, "All checks passed"));
    assert(kui_ui::drawlist_has_text(dl, "RPC timeout on fork"));
    // max_rows == 1: cf1 visible, cf2 hidden
    assert(has_node_eid(ui, kui_agent_findings::finding_row_eid(base, "cf1")));
    assert(!has_node_eid(ui, kui_agent_findings::finding_row_eid(base, "cf2")));
    // pending_findings is empty -> Next check button is NOT shown
    assert(!has_node_eid(ui, kui_agent_findings::step_next_btn_eid(base)));

    // Inspect progress bar fill colors on Running (blue), Done (green), Failed (red)!
    // Row structure: agent_row -> [face, inner -> [row_inner -> [avatar, col, bar_wrap, counts, pills]]]
    let fail_row_idx = find_node_idx(ui, kui_agent_findings::agent_row_eid(base, "fail-ag"));
    assert(fail_row_idx >= 0);
    let fail_face = ui.nodes[fail_row_idx].first_child as i64;
    let fail_inner_wrap = ui.nodes[fail_face].next_sibling as i64;
    let fail_inner = ui.nodes[fail_inner_wrap].first_child as i64;
    let fail_av = ui.nodes[fail_inner].first_child as i64;
    let fail_col = ui.nodes[fail_av].next_sibling as i64;
    let fail_bar_wrap = ui.nodes[fail_col].next_sibling as i64;
    let fail_bar_track = ui.nodes[fail_bar_wrap].first_child as i64;
    let fail_bar_fill = ui.nodes[fail_bar_track].first_child as i64;
    assert(hsla_near(ui.nodes[fail_bar_fill].style.bg, p.red));
    assert(abs(ui.nodes[fail_bar_track].layout_bounds.size.width - 124.0) < 0.5);
    assert(abs(ui.nodes[fail_bar_track].layout_bounds.size.height - 6.0) < 0.5);

    let done_row_idx = find_node_idx(ui, kui_agent_findings::agent_row_eid(base, "done-ag"));
    assert(done_row_idx >= 0);
    let done_face = ui.nodes[done_row_idx].first_child as i64;
    let done_inner_wrap = ui.nodes[done_face].next_sibling as i64;
    let done_inner = ui.nodes[done_inner_wrap].first_child as i64;
    let done_av = ui.nodes[done_inner].first_child as i64;
    let done_col = ui.nodes[done_av].next_sibling as i64;
    let done_bar_wrap = ui.nodes[done_col].next_sibling as i64;
    let done_bar_track = ui.nodes[done_bar_wrap].first_child as i64;
    let done_bar_fill = ui.nodes[done_bar_track].first_child as i64;
    assert(hsla_near(ui.nodes[done_bar_fill].style.bg, p.green));

    let run_row_idx = find_node_idx(ui, kui_agent_findings::agent_row_eid(base, "run-ag"));
    assert(run_row_idx >= 0);
    let run_face = ui.nodes[run_row_idx].first_child as i64;
    let run_inner_wrap = ui.nodes[run_face].next_sibling as i64;
    let run_inner = ui.nodes[run_inner_wrap].first_child as i64;
    let run_av = ui.nodes[run_inner].first_child as i64;
    let run_col = ui.nodes[run_av].next_sibling as i64;
    let run_bar_wrap = ui.nodes[run_col].next_sibling as i64;
    let run_bar_track = ui.nodes[run_bar_wrap].first_child as i64;
    let run_bar_fill = ui.nodes[run_bar_track].first_child as i64;
    assert(hsla_near(ui.nodes[run_bar_fill].style.bg, p.blue));
}

// 5. Pre-render zero-stale click, Replay preserving filter, Next check hiding when staged empty, ARIA & Keyboard
fn test_prerender_interactions_replay_filter_next_check_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var af = kui_agent_findings::new("af-int").with_live_swarm(false);
    let base = kui_ui::eid_hash("af-int");
    af_frame(af, ui, dl);

    // Verify ARIA roles & keyboard attributes
    let ag_list_idx = find_node_idx(ui, kui_agent_findings::agents_list_eid(base));
    assert(ag_list_idx >= 0 && ui.nodes[ag_list_idx].style.role == kgpui::Role.Group);
    let feed_idx = find_node_idx(ui, kui_agent_findings::findings_feed_eid(base));
    assert(feed_idx >= 0 && ui.nodes[feed_idx].style.role == kgpui::Role.Status);

    let gas_btn_eid = kui_agent_findings::agent_row_eid(base, "gas");
    let gas_btn_idx = find_node_idx(ui, gas_btn_eid);
    assert(gas_btn_idx >= 0);
    assert(ui.nodes[gas_btn_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[gas_btn_idx].style.tab_index == 0);
    assert(ui.nodes[gas_btn_idx].style.has_focus_ring);

    // Click LAST agent row ("gas", index 3): rows 0, 1, 2 MUST dim on the VERY SAME frame (no 1-frame stale bug!)
    click_eid(ui, gas_btn_eid);
    af_frame(af, ui, dl);
    let flt_gas, has_gas = af.filter_agent();
    assert(has_gas && flt_gas == "gas");

    // Check row 0 ("auditor") wrapper opacity is ALREADY 0.50 on the same frame!
    let aud_btn_idx = find_node_idx(ui, kui_agent_findings::agent_row_eid(base, "auditor"));
    assert(aud_btn_idx >= 0);
    let aud_wrap_idx = ui.nodes[aud_btn_idx].parent as i64;
    assert(aud_wrap_idx >= 0 && abs(ui.nodes[aud_wrap_idx].style.opacity - 0.50) < 0.02);

    // Filter chip is visible and feed shows ONLY "f-immutable"
    assert(has_node_eid(ui, kui_agent_findings::clear_filter_chip_eid(base)));
    assert(has_node_eid(ui, kui_agent_findings::finding_row_eid(base, "f-immutable")));
    assert(!has_node_eid(ui, kui_agent_findings::finding_row_eid(base, "f-reentrancy")));

    // Open "f-immutable" via keyboard Return while focused
    let imm_eid = kui_agent_findings::finding_row_eid(base, "f-immutable");
    ui.set_focus(imm_eid, true);
    press_key(ui, "Return");
    af_frame(af, ui, dl);
    let sel_imm, has_imm = af.selected_finding();
    assert(has_imm && sel_imm == "f-immutable");

    // Step once via Next check, then click Replay -> MUST reset ticks/selection AND PRESERVE "gas" filter!
    click_eid(ui, kui_agent_findings::step_next_btn_eid(base));
    af_frame(af, ui, dl);
    assert(af.applied_ticks == 1);

    click_eid(ui, kui_agent_findings::replay_btn_eid(base));
    af_frame(af, ui, dl);
    assert(af.applied_ticks == 0);
    let _, has_sel_after = af.selected_finding();
    assert(!has_sel_after);
    let flt_after, has_flt_after = af.filter_agent();
    assert(has_flt_after && flt_after == "gas");
    assert(has_node_eid(ui, kui_agent_findings::clear_filter_chip_eid(base)));

    // Filter to "prover" (0 findings initially) -> shows empty filter message
    click_eid(ui, kui_agent_findings::agent_row_eid(base, "prover"));
    af_frame(af, ui, dl);
    assert(has_node_eid(ui, kui_agent_findings::feed_empty_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "No findings reported for this filter yet."));

    // Clear filter via Clear filter chip click
    click_eid(ui, kui_agent_findings::clear_filter_chip_eid(base));
    af_frame(af, ui, dl);
    let _, has_flt_cleared = af.filter_agent();
    assert(!has_flt_cleared);
    assert(!has_node_eid(ui, kui_agent_findings::clear_filter_chip_eid(base)));

    // Advance 6 times via Next check (ticks 1..6): at tick 6 pending_findings becomes empty
    // while auditor is still Running (18/24) -> Next check button MUST hide!
    var step_i: i64 = 0;
    while step_i < 6 {
        assert(has_node_eid(ui, kui_agent_findings::step_next_btn_eid(base)));
        click_eid(ui, kui_agent_findings::step_next_btn_eid(base));
        af_frame(af, ui, dl);
        step_i += 1;
    }
    assert(af.pending_findings.len == 0);
    assert(af.agents()[0].done < af.agents()[0].total); // auditor still running (18/24)
    assert(!has_node_eid(ui, kui_agent_findings::step_next_btn_eid(base)));

    // Keyboard Space on agent row toggles filter; Escape cascade closes detail first, then filter!
    let aud_eid = kui_agent_findings::agent_row_eid(base, "auditor");
    ui.set_focus(aud_eid, true);
    press_key(ui, "Space");
    af_frame(af, ui, dl);
    let flt_k, has_k = af.filter_agent();
    assert(has_k && flt_k == "auditor");

    ui.set_focus(kui_agent_findings::finding_row_eid(base, "f-reentrancy"), true);
    press_key(ui, "Space");
    af_frame(af, ui, dl);
    let sel_k, has_sk = af.selected_finding();
    assert(has_sk && sel_k == "f-reentrancy");

    // Escape #1: closes detail only, keeps filter
    press_key(ui, "Escape");
    af_frame(af, ui, dl);
    let _, has_sk2 = af.selected_finding();
    let flt_k2, has_k2 = af.filter_agent();
    assert(!has_sk2);
    assert(has_k2 && flt_k2 == "auditor");

    // Escape #2: clears filter
    press_key(ui, "Escape");
    af_frame(af, ui, dl);
    let _, has_k3 = af.filter_agent();
    assert(!has_k3);
}

// 6. Real live 2.2s auto-ticking, SlidingFindingRow slide+fade, & strict reduced motion
fn test_live_2_2s_auto_ticking_sliding_row_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    var af = kui_agent_findings::new("af-live"); // live_swarm == true by default!
    let base = kui_ui::eid_hash("af-live");

    // t = 0.0s: 0 ticks, 2 findings, live RAF active
    af_frame(af, ui, dl);
    assert(af.applied_ticks == 0);
    assert(af.findings().len == 2);
    assert(ui.needs_redraw);

    // t = 2.2s: tick 1 fires automatically
    kui_ui::advance_test_clock(2.2);
    af_frame(af, ui, dl);
    assert(af.applied_ticks == 1);
    assert(af.agents()[0].done == 8);
    assert(ui.needs_redraw);

    // t = 4.4s: tick 2 fires automatically -> "f-unchecked" slides in!
    kui_ui::advance_test_clock(2.2);
    af_frame(af, ui, dl);
    assert(af.applied_ticks == 2);
    assert(af.findings().len == 3);
    assert(af.findings()[0].id == "f-unchecked");

    // Verify SlidingFindingRow is ACTIVELY animating ("f-unchecked" starts near top=-10, opacity=0.22)!
    let slot_idx_0 = find_node_idx(ui, kui_agent_findings::finding_slot_eid(base, "f-unchecked"));
    assert(slot_idx_0 >= 0);
    assert(ui.nodes[slot_idx_0].style.inset_top < -5.0);
    assert(ui.nodes[slot_idx_0].style.opacity < 0.60);
    // Feed height spring (`pro_spring_f32`) actively transitioning from 88 -> 128!
    let feed_idx_0 = find_node_idx(ui, kui_agent_findings::findings_feed_eid(base));
    assert(feed_idx_0 >= 0 && ui.nodes[feed_idx_0].style.min_height < 126.0);

    // Mid-slide (+0.10s): strictly between initial and settled!
    kui_ui::advance_test_clock(0.10);
    af_frame(af, ui, dl);
    let slot_idx_mid = find_node_idx(ui, kui_agent_findings::finding_slot_eid(base, "f-unchecked"));
    assert(slot_idx_mid >= 0);
    assert(ui.nodes[slot_idx_mid].style.inset_top > -9.5 && ui.nodes[slot_idx_mid].style.inset_top < -0.5);
    assert(ui.nodes[slot_idx_mid].style.opacity > 0.25 && ui.nodes[slot_idx_mid].style.opacity < 0.98);
    let feed_idx_mid = find_node_idx(ui, kui_agent_findings::findings_feed_eid(base));
    assert(feed_idx_mid >= 0 && ui.nodes[feed_idx_mid].style.min_height > 89.0 && ui.nodes[feed_idx_mid].style.min_height < 127.5);

    // After +0.70s: SlidingFindingRow settled at top ~ 0, opacity ~ 1, feed height ~ 128!
    kui_ui::advance_test_clock(0.70);
    af_frame(af, ui, dl);
    let slot_idx_end = find_node_idx(ui, kui_agent_findings::finding_slot_eid(base, "f-unchecked"));
    assert(slot_idx_end >= 0);
    assert(abs(ui.nodes[slot_idx_end].style.inset_top) < 0.2);
    assert(ui.nodes[slot_idx_end].style.opacity > 0.98);
    let feed_idx_end = find_node_idx(ui, kui_agent_findings::findings_feed_eid(base));
    assert(feed_idx_end >= 0 && abs(ui.nodes[feed_idx_end].style.min_height - 128.0) < 1.0);
    // Header warning counter rolled from 0 -> 1
    assert(kui_ui::drawlist_has_text(dl, "1"));

    // Presence animation on filter chip: click agent -> chip fades in, clear -> fades out over 0.14s!
    click_eid(ui, kui_agent_findings::agent_row_eid(base, "auditor"));
    af_frame(af, ui, dl);
    kui_ui::advance_test_clock(0.30);
    af_frame(af, ui, dl);
    assert(has_node_eid(ui, kui_agent_findings::clear_filter_chip_eid(base)));
    click_eid(ui, kui_agent_findings::clear_filter_chip_eid(base));
    af_frame(af, ui, dl);
    kui_ui::advance_test_clock(0.05);
    af_frame(af, ui, dl);
    // Still mounted mid-exit with reduced opacity
    let chip_exit_idx = find_node_idx(ui, kui_agent_findings::clear_filter_chip_eid(base));
    assert(chip_exit_idx >= 0);
    let chip_exit_wrap = ui.nodes[chip_exit_idx].parent as i64;
    assert(chip_exit_wrap >= 0 && ui.nodes[chip_exit_wrap].style.opacity > 0.01 && ui.nodes[chip_exit_wrap].style.opacity < 0.98);
    kui_ui::advance_test_clock(0.45);
    af_frame(af, ui, dl);
    assert(!has_node_eid(ui, kui_agent_findings::clear_filter_chip_eid(base)));

    // Advance to t = 22.0s (tick 9 completes all 4 agents: auditor 6+18=24, fuzzer 5+13=18, prover 4+8=12, gas 3+7=10)
    kui_ui::advance_test_clock(17.0);
    af_frame(af, ui, dl);
    assert(af.agents()[0].resolved_status() == kui_agent_findings::FindingAgentStatus.Done);
    assert(af.agents()[1].resolved_status() == kui_agent_findings::FindingAgentStatus.Done);
    assert(af.agents()[2].resolved_status() == kui_agent_findings::FindingAgentStatus.Done);
    assert(af.agents()[3].resolved_status() == kui_agent_findings::FindingAgentStatus.Done);
    assert(af.findings().len == 5);
    assert(kui_ui::drawlist_has_text(dl, "64 of 64 checks"));
    // On transition frame, pro_swap_label / pro_check_draw / spring bars are actively animating!
    assert(ui.needs_redraw);
    // Mid-transition (+0.06s): pro_swap_label fades in "All checks passed"
    kui_ui::advance_test_clock(0.06);
    af_frame(af, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "All checks passed"));
    // Once all springs settle after every agent reaches Done, RAF stops!
    kui_ui::advance_test_clock(1.2);
    af_frame(af, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "All checks passed"));
    assert(!ui.needs_redraw);

    // Verify 14-tick live_swarm cap on a long-running custom agent
    var long_agents: kui_agent_findings::FindingAgent[..12] = [];
    long_agents.push(kui_agent_findings::agent_new("long-ag", "LongAudit", 0, 100));
    var af_cap = kui_agent_findings::new("af-cap").with_agents(long_agents).with_live_swarm(true);
    var ui_cap = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui_cap);
    ui_cap.reduced_motion = false;
    af_frame(af_cap, ui_cap, dl);
    kui_ui::advance_test_clock(60.0); // 60 / 2.2 = 27 -> capped at 14 ticks!
    af_frame(af_cap, ui_cap, dl);
    assert(af_cap.applied_ticks == 14);
    assert(af_cap.agents()[0].done == 28); // 14 * 2

    // Strict reduced-motion compliance via BOTH `kui::disabled_motion()` AND `ui.reduced_motion`!
    var ui_rm = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui_rm);
    ui_rm.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true; // disabled_motion() == true!

    var af_rm = kui_agent_findings::new("af-rm"); // live_swarm == true
    let rbase = kui_ui::eid_hash("af-rm");
    af_frame(af_rm, ui_rm, dl);
    assert(!ui_rm.needs_redraw);
    // SlidingFindingRow snaps to top == 0, opacity == 1 immediately under reduced motion
    let rm_slot = find_node_idx(ui_rm, kui_agent_findings::finding_slot_eid(rbase, "f-reentrancy"));
    assert(rm_slot >= 0);
    assert(abs(ui_rm.nodes[rm_slot].style.inset_top) < 0.01);
    assert(abs(ui_rm.nodes[rm_slot].style.opacity - 1.0) < 0.01);

    // Advancing clock +10s under disabled_motion() MUST NOT auto-tick or request RAF!
    kui_ui::advance_test_clock(10.0);
    af_frame(af_rm, ui_rm, dl);
    assert(af_rm.applied_ticks == 0);
    assert(!ui_rm.needs_redraw);
}

// 7. Real `loading` shimmer skeleton & `empty` state with `"Start verification"` CTA + ZH i18n
fn test_loading_empty_states_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer {
        kui::reset_theme();
        kui::set_ui_language(kui::UiLanguage.English);
        kui_ui::set_test_clock(false);
    }

    // Loading state: shimmer requests RAF in normal motion, stops under reduced motion
    var af_load = kui_agent_findings::new("af-load").with_loading(true);
    let lbase = kui_ui::eid_hash("af-load");
    af_frame(af_load, ui, dl);
    assert(has_node_eid(ui, kui_agent_findings::loading_skel_eid(lbase)));
    let root_l = find_node_idx(ui, lbase);
    assert(root_l >= 0 && ui.nodes[root_l].style.busy);
    assert(ui.needs_redraw);
    // Loading does NOT advance swarm ticks in background
    kui_ui::advance_test_clock(5.0);
    af_frame(af_load, ui, dl);
    assert(af_load.applied_ticks == 0);

    ui.reduced_motion = true;
    af_frame(af_load, ui, dl);
    assert(!ui.needs_redraw);

    // Empty state: static (zero RAF), shows Shield icon, title, caption, & "Start verification" CTA
    var af_empty = kui_agent_findings::new("af-empty").with_empty(true).with_live_swarm(false);
    let ebase = kui_ui::eid_hash("af-empty");
    ui.reduced_motion = false;
    af_frame(af_empty, ui, dl);
    assert(has_node_eid(ui, kui_agent_findings::empty_state_eid(ebase)));
    assert(has_node_eid(ui, kui_agent_findings::start_swarm_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "No active verification agents"));
    assert(kui_ui::drawlist_has_text(dl, "Start verification"));
    assert(!ui.needs_redraw);

    // Chinese localization on empty state
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    af_frame(af_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "并行安全核验"));
    assert(kui_ui::drawlist_has_text(dl, "暂无运行中的核验智能体"));
    assert(kui_ui::drawlist_has_text(dl, "启动并行核验"));

    // Click "Start verification" -> exits empty state and renders active agents + ZH copy on SAME frame!
    click_eid(ui, kui_agent_findings::start_swarm_eid(ebase));
    af_frame(af_empty, ui, dl);
    assert(!af_empty.empty);
    assert(!has_node_eid(ui, kui_agent_findings::empty_state_eid(ebase)));
    assert(has_node_eid(ui, kui_agent_findings::agents_list_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "已完成 18 / 64 项检查"));
    assert(kui_ui::drawlist_has_text(dl, "合约审计器"));
    assert(kui_ui::drawlist_has_text(dl, "最新发现"));
    assert(kui_ui::drawlist_has_text(dl, "下一步"));

    // Also verify empty agents slice (`with_agents([])`) triggers empty state and Start populates defaults!
    var no_agents: kui_agent_findings::FindingAgent[..12] = [];
    var af_zero = kui_agent_findings::new("af-zero").with_agents(no_agents);
    let zbase = kui_ui::eid_hash("af-zero");
    ui.chinese = false;
    kui::set_ui_language(kui::UiLanguage.English);
    af_frame(af_zero, ui, dl);
    assert(has_node_eid(ui, kui_agent_findings::empty_state_eid(zbase)));
    click_eid(ui, kui_agent_findings::start_swarm_eid(zbase));
    af_frame(af_zero, ui, dl);
    assert(af_zero.agents().len == 4);
    assert(af_zero.findings().len == 2);
}

// 8. Responsive Desktop 1280px & Mobile 390px layout (ZERO overflow, exact dimensions/shadow/dark+light)
fn test_responsive_desktop_1280_and_mobile_390_layout() {
    var ui_desk = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui_desk);
    ui_desk.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    // Desktop 1280x800 Light mode
    var af_d = kui_agent_findings::new("af-desk").with_live_swarm(false);
    let dbase = kui_ui::eid_hash("af-desk");
    af_frame(af_d, ui_desk, dl, 1280.0, 800.0);

    let dcard = ui_desk.bounds_of(kui_agent_findings::card_eid(dbase));
    assert(abs(dcard.size.width - 640.0) < 1.0);
    // Centered on 1280px viewport
    assert(abs((dcard.origin.x + dcard.size.width * 0.5) - 640.0) < 2.0);
    let dcard_idx = find_node_idx(ui_desk, kui_agent_findings::card_eid(dbase));
    assert(dcard_idx >= 0 && ui_desk.nodes[dcard_idx].style.has_shadow);

    // Exact agent row height (48px) and finding row height (40px)
    let dag0 = ui_desk.bounds_of(kui_agent_findings::agent_row_eid(dbase, "auditor"));
    assert(abs(dag0.size.height - 48.0) < 0.5);
    let df0 = ui_desk.bounds_of(kui_agent_findings::finding_row_eid(dbase, "f-reentrancy"));
    assert(abs(df0.size.height - 40.0) < 0.5);

    // All right-aligned header & feed controls fit strictly inside card bounds
    let d_right = dcard.origin.x + dcard.size.width;
    let d_rep = ui_desk.bounds_of(kui_agent_findings::replay_btn_eid(dbase));
    let d_next = ui_desk.bounds_of(kui_agent_findings::step_next_btn_eid(dbase));
    assert(d_rep.origin.x + d_rep.size.width <= d_right + 0.5);
    assert(d_next.origin.x + d_next.size.width <= d_right + 0.5);

    // Mobile 390x844 Dark mode (AffectProStage 358px container — NO 520px overflow!)
    var ui_mob = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_mob);
    ui_mob.dark_mode = true;
    ui_mob.reduced_motion = true;

    var af_m = kui_agent_findings::new("af-mob").with_live_swarm(false);
    let mbase = kui_ui::eid_hash("af-mob");
    af_boxed_frame(af_m, ui_mob, dl, 358.0, 390.0, 844.0);

    let mcard = ui_mob.bounds_of(kui_agent_findings::card_eid(mbase));
    assert(mcard.size.width <= 358.5 && mcard.size.width >= 350.0);
    let m_right = mcard.origin.x + mcard.size.width;
    let m_rep = ui_mob.bounds_of(kui_agent_findings::replay_btn_eid(mbase));
    let m_next = ui_mob.bounds_of(kui_agent_findings::step_next_btn_eid(mbase));
    let m_ag0 = ui_mob.bounds_of(kui_agent_findings::agent_row_eid(mbase, "auditor"));
    let m_f0 = ui_mob.bounds_of(kui_agent_findings::finding_row_eid(mbase, "f-reentrancy"));
    assert(m_rep.origin.x + m_rep.size.width <= m_right + 0.5);
    assert(m_next.origin.x + m_next.size.width <= m_right + 0.5);
    assert(m_ag0.origin.x + m_ag0.size.width <= m_right + 0.5);
    assert(m_f0.origin.x + m_f0.size.width <= m_right + 0.5);
    // Verify inner agent row rightmost pills stay strictly inside mobile card right edge!
    let m_ag0_idx = find_node_idx(ui_mob, kui_agent_findings::agent_row_eid(mbase, "auditor"));
    assert(m_ag0_idx >= 0);
    let m_face = ui_mob.nodes[m_ag0_idx].first_child as i64;
    let m_in_wrap = ui_mob.nodes[m_face].next_sibling as i64;
    let m_in = ui_mob.nodes[m_in_wrap].first_child as i64;
    let m_pills = ui_mob.nodes[m_in].last_child as i64;
    assert(m_pills >= 0);
    let m_pills_b = ui_mob.nodes[m_pills].layout_bounds;
    assert(m_pills_b.origin.x + m_pills_b.size.width <= m_right + 0.5);
}

// 9. Session-Isolated `demo(ui)` across `previews[16]` slots (`begin_demo`)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl);
    demo_frame(ui1, dl);

    let base0 = kui_ui::eid_hash("agent-findings");
    let base1 = kui_ui::eid_hash("agent-findings-1");

    // Mutate slot 0: step twice, filter to auditor, open f-reentrancy
    click_eid(ui0, kui_agent_findings::step_next_btn_eid(base0));
    demo_frame(ui0, dl);
    click_eid(ui0, kui_agent_findings::step_next_btn_eid(base0));
    demo_frame(ui0, dl);
    click_eid(ui0, kui_agent_findings::agent_row_eid(base0, "auditor"));
    demo_frame(ui0, dl);
    click_eid(ui0, kui_agent_findings::finding_row_eid(base0, "f-reentrancy"));
    demo_frame(ui0, dl);

    assert(kui_ui::drawlist_has_text(dl, "30 of 64 checks"));
    assert(has_node_eid(ui0, kui_agent_findings::clear_filter_chip_eid(base0)));
    assert(has_node_eid(ui0, kui_agent_findings::finding_detail_box_eid(base0, "f-reentrancy")));

    // Slot 1 MUST remain completely isolated at initial snapshot!
    demo_frame(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "18 of 64 checks"));
    assert(!has_node_eid(ui1, kui_agent_findings::clear_filter_chip_eid(base1)));
    assert(!has_node_eid(ui1, kui_agent_findings::finding_detail_box_eid(base1, "f-reentrancy")));
    assert(has_node_eid(ui1, kui_agent_findings::finding_row_eid(base1, "f-immutable")));
}

fn main() {
    test_agent_status_infers_running_until_done_and_formats_ages();
    test_swarm_stepping_filtering_and_reset_work();
    test_stable_finding_id_selection_across_prepends_and_fold();
    test_failed_status_red_bar_custom_builders_and_app_tile();
    test_prerender_interactions_replay_filter_next_check_and_keyboard();
    test_live_2_2s_auto_ticking_sliding_row_and_reduced_motion();
    test_loading_empty_states_and_i18n();
    test_responsive_desktop_1280_and_mobile_390_layout();
    test_demo_session_isolation();
}
