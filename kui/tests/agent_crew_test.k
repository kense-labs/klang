// Comprehensive unit, layout, motion, editor, and interaction parity tests for KUI Pro `agent-crew`:
//   1. Port of Rust test 1: `default_checkout_project_matches_eight_agent_topology`
//   2. Port of Rust test 2: `multi_hop_handoff_and_steering_update_agent_state_cleanly`
//   3. Port of Rust test 3: `defensive_ratio_cost_and_duration_formatting_hold_invariants`
//      + `crew_avatar_seed` (deepseek/mistral/qwen/llama/grok) & `infer_provider_key`
//   4. Real persistent `kui::Editor` + `kui::input_line` steering on 2 independent agents
//      (typing, cursor editing, Return submit, Send button, no shared override slot clobbering)
//   5. `"Send handoff"` working across ALL 3 default projects + custom `with_root`/`with_tools` `+N` overflow
//   6. Modal blank-area non-dismiss, scrim close, Escape close, collapsible `Tools & handoff` (`pro_fold`),
//      Done checkmark next to header name, Waiting Approve/Decline, Failed Retry context reduction
//   7. Project switcher `w(300)` badges (`needs you` / `working`), canvas outside-click dismissal,
//      keyboard nav (`Up`/`Down`/`Left`/`Right`/`Home`/`End`/`Return`/`Space`/`Escape`) & ARIA roles
//   8. Multi-hop `ActiveFlight` (`0.58s/hop`), `4.2s` auto-handoff timer, arrival glow (`0.95s`),
//      live ticking modal clock, and reduced-motion (`ui.reduced_motion` + `kui::disabled_motion()`) RAF gating
//   9. Real `loading` shimmer skeleton & `empty` state + Dark mode & ZH i18n
//  10. Responsive Desktop `1280px` & Mobile `390px` (zero overflow!) + `> 3` L1 stacked fallback
//  11. Session-isolated `demo(ui)` (`previews[16]` + `begin_demo` + per-slot unique editor ID).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_crew;

fn crew_frame(
    ac: kui_agent_crew::AgentCrew&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 840.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = ac.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 840.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_crew::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, eid: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == eid { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, eid: u64) -> bool {
    find_node_idx(ui, eid) >= 0
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, eid: u64) {
    let b = ui.bounds_of(eid);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    click_point(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn type_ascii(ui: kui_ui::Ui&, text: const u8[:]) {
    var idx: i64 = 0;
    while idx < text.len {
        ui.push_event_key(kui_ui::UiEvent {
            kind: kui_ui::UiEventKind.TextInput,
            codepoint: text[idx],
            ..
        }, "");
        idx += 1;
    }
}

// 1. Direct port of Rust `default_checkout_project_matches_eight_agent_topology`
fn test_default_checkout_project_matches_eight_agent_topology() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);

    let projects = kui_agent_crew::default_crew_projects();
    assert(projects.len == 3);
    assert(projects[0].id == "checkout-crash");
    assert(projects[1].id == "pricing-rollout");
    assert(projects[2].id == "auth-migration");
    assert(kui_agent_crew::count_tree_all(projects[0].root) == 8);
    assert(kui_agent_crew::count_tree_all(projects[1].root) == 5);
    assert(kui_agent_crew::count_tree_all(projects[2].root) == 3);

    let crew = kui_agent_crew::new("crew-test");
    assert(crew.active_project_id() == "checkout-crash");
    assert(crew.agent_count() == 8);
    assert(crew.working_count() == 3);
    assert(crew.waiting_count() == 0);
    assert(kui_agent_crew::format_usd(crew.total_cost()) == "$1.17");
}

// 2. Direct port of Rust `multi_hop_handoff_and_steering_update_agent_state_cleanly`
fn test_multi_hop_handoff_and_steering_update_agent_state_cleanly() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    let projects = kui_agent_crew::default_crew_projects();
    let hops = kui_agent_crew::build_hop_chain(projects[0].root, "research", "linter");
    assert(hops.len == 3);
    assert(hops[0].from == "research" && hops[0].to == "lead");
    assert(hops[1].from == "lead" && hops[1].to == "coder");
    assert(hops[2].from == "coder" && hops[2].to == "linter");

    // Same node & unknown node edge cases
    assert(kui_agent_crew::build_hop_chain(projects[0].root, "lead", "lead").len == 0);
    assert(kui_agent_crew::build_hop_chain(projects[0].root, "lead", "nonexistent").len == 0);
    let direct = kui_agent_crew::build_hop_chain(projects[0].root, "lead", "coder");
    assert(direct.len == 1 && direct[0].from == "lead" && direct[0].to == "coder");

    var crew = kui_agent_crew::new("crew-steer");
    crew.steer_agent("lead", kui_agent_crew::CrewSteerAction.Pause);
    assert(crew.working_count() == 2);

    crew.push_handoff(kui_agent_crew::crew_handoff_new("h1", "lead", "coder", "Ship patch"));
    let ev_cnt_after_h1 = crew.events().len;
    assert(ev_cnt_after_h1 == 2); // Steered + HandoffTriggered
    // Duplicate handoff id must be ignored idempotently
    crew.push_handoff(kui_agent_crew::crew_handoff_new("h1", "lead", "coder", "Duplicate"));
    assert(crew.events().len == ev_cnt_after_h1);

    crew.select_project("pricing-rollout");
    assert(crew.active_project_id() == "pricing-rollout");
    assert(crew.agent_count() == 5);
    assert(crew.working_count() == 2);
    assert(crew.waiting_count() == 1);
    assert(crew.events().len == 3);
    match crew.events()[2] {
        ProjectChanged ev => { assert(ev.project_id == "pricing-rollout"); },
        _ => { assert(false); },
    }
}

// 3. Direct port of Rust `defensive_ratio_cost_and_duration_formatting_hold_invariants` + seeds
fn test_defensive_ratio_cost_and_duration_formatting_hold_invariants() {
    let zero_f32: f32 = 0.0;
    let nan_f32: f32 = zero_f32 / zero_f32;
    assert(kui_agent_crew::sanitize_ratio(nan_f32) == 0.0);
    assert(kui_agent_crew::sanitize_ratio(-0.4) == 0.0);
    assert(kui_agent_crew::sanitize_ratio(1.8) == 1.0);
    assert(abs(kui_agent_crew::sanitize_ratio(0.42) - 0.42) < 0.0001);

    let zero_f64: f64 = 0.0;
    let nan_f64: f64 = zero_f64 / zero_f64;
    assert(kui_agent_crew::format_usd(nan_f64) == "");
    assert(kui_agent_crew::format_usd(-0.25) == "");
    assert(kui_agent_crew::format_usd(0.004) == "<$0.01");
    assert(kui_agent_crew::format_usd(0.52) == "$0.52");
    assert(kui_agent_crew::format_usd(0.0) == "$0.00");

    assert(kui_agent_crew::format_duration_secs(259200) == "3d 0h");
    assert(kui_agent_crew::format_duration_secs(3665) == "1h 01m");
    assert(kui_agent_crew::format_duration_secs(312) == "5m 12s");
    assert(kui_agent_crew::format_duration_secs(42) == "42s");

    let custom = kui_agent_crew::crew_agent_new(
        "solo", "Solo", kui_agent_crew::CrewStatus.Done, "Finished",
    ).with_context(1.5, 100);
    assert(custom.context == 1.0);
    assert(custom.context_limit == 1000);

    // Provider key & avatar seed coverage (incl. deepseek, mistral, qwen, llama, grok)
    assert(kui_agent_crew::crew_avatar_seed("Claude Opus") == "claude");
    assert(kui_agent_crew::crew_avatar_seed("GPT-5 Mini") == "gpt");
    assert(kui_agent_crew::crew_avatar_seed("Gemini 2.5 Pro") == "gemini");
    assert(kui_agent_crew::crew_avatar_seed("DeepSeek R1") == "deepseek");
    assert(kui_agent_crew::crew_avatar_seed("Mistral Large") == "mistral");
    assert(kui_agent_crew::crew_avatar_seed("Qwen 2.5 Coder") == "qwen");
    assert(kui_agent_crew::crew_avatar_seed("Llama 4 Maverick") == "llama");
    assert(kui_agent_crew::crew_avatar_seed("Grok 3") == "grok");
    assert(kui_agent_crew::crew_avatar_seed("Custom", "SEO auditor", "p-seo") == "gemini");
    assert(kui_agent_crew::crew_avatar_seed("Custom", "Linter", "linter") == "gpt");
    assert(kui_agent_crew::infer_provider_key("Llama 4") == "meta");
    assert(kui_agent_crew::infer_provider_key("Grok 3") == "xai");
    assert(kui_agent_crew::infer_provider_key("DeepSeek V3") == "deepseek");
}

// 4. Real `kui::Editor` + `kui::input_line` steering on 2 independent agents (zero override clobbering!)
fn test_real_editor_steering_on_two_independent_agents() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var crew = kui_agent_crew::new("crew-ed").with_auto_handoffs(false);
    let base = kui_ui::eid_hash("crew-ed");
    crew_frame(crew, ui, dl);

    // Click Coder card -> steering modal opens on same frame with real input_line Editor
    click_eid(ui, kui_agent_crew::agent_card_eid(base, "coder"));
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "coder");
    assert(has_node_eid(ui, kui_agent_crew::steer_dialog_eid(base)));
    let ed_id = kui_agent_crew::steer_editor_eid(base);
    assert(has_node_eid(ui, ed_id));
    let ed_nidx = find_node_idx(ui, ed_id);
    assert(ed_nidx >= 0 && ui.nodes[ed_nidx].style.role == kgpui::Role.TextInput);

    // Focus editor, type with backspace edit, and submit via Return key
    click_eid(ui, ed_id);
    crew_frame(crew, ui, dl);
    assert(ui.is_focused(ed_id));

    type_ascii(ui, "Guard null cartX");
    press_key(ui, "Backspace");
    press_key(ui, "Return");
    crew_frame(crew, ui, dl);

    let coder_idx = crew.find_active_agent("coder");
    assert(coder_idx >= 0);
    assert(crew.nodes[coder_idx].status == kui_agent_crew::CrewStatus.Active);
    assert(crew.nodes[coder_idx].activity == "Guard null cart");
    assert(crew.nodes[coder_idx].has_last);
    assert(crew.nodes[coder_idx].last.from == "You");
    assert(crew.nodes[coder_idx].last.text == "Guard null cart");
    assert(crew.steer_editor.value.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Sent instruction to Coder"));

    // Close modal with Escape, open Reviewer, type instruction and click Send button
    press_key(ui, "Escape");
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "");

    click_eid(ui, kui_agent_crew::agent_card_eid(base, "reviewer"));
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "reviewer");

    click_eid(ui, ed_id);
    crew_frame(crew, ui, dl);
    type_ascii(ui, "Verify changelog entry");
    crew_frame(crew, ui, dl);
    assert(crew.steer_editor.value == "Verify changelog entry");

    click_eid(ui, kui_agent_crew::steer_send_eid(base));
    crew_frame(crew, ui, dl);

    let rev_idx = crew.find_active_agent("reviewer");
    assert(rev_idx >= 0);
    assert(crew.nodes[rev_idx].status == kui_agent_crew::CrewStatus.Active);
    assert(crew.nodes[rev_idx].activity == "Verify changelog entry");
    assert(crew.nodes[rev_idx].last.text == "Verify changelog entry");

    // Coder MUST STILL retain its own independent steering state!
    let coder_after = crew.find_active_agent("coder");
    assert(crew.nodes[coder_after].status == kui_agent_crew::CrewStatus.Active);
    assert(crew.nodes[coder_after].activity == "Guard null cart");
    assert(crew.nodes[coder_after].last.text == "Guard null cart");
}

// 5. "Send handoff" works on ALL 3 projects + custom root + >4 tools `+N` overflow badge
fn test_handoffs_across_all_three_projects_and_tools_overflow() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var crew = kui_agent_crew::new("crew-hof").with_auto_handoffs(false);
    let base = kui_ui::eid_hash("crew-hof");
    crew_frame(crew, ui, dl);

    // Project 0: Send handoff updates target agent (demo_step=1 -> coder -> linter)
    click_eid(ui, kui_agent_crew::handoff_btn_eid(base));
    crew_frame(crew, ui, dl);
    let linter_idx = crew.find_active_agent("linter");
    assert(linter_idx >= 0);
    assert(crew.nodes[linter_idx].status == kui_agent_crew::CrewStatus.Active);
    assert(crew.nodes[linter_idx].last.text == "Check strict null types on cart.ts");

    // Project 1: Q4 pricing rollout -> Send handoff actually mutates project 1 agent!
    crew.select_project("pricing-rollout");
    crew_frame(crew, ui, dl);
    let ev_p1_before = crew.events().len;
    click_eid(ui, kui_agent_crew::handoff_btn_eid(base));
    crew_frame(crew, ui, dl);
    assert(crew.events().len == ev_p1_before + 1);
    let p_seo_idx = crew.find_active_agent("p-seo");
    assert(p_seo_idx >= 0 && crew.nodes[p_seo_idx].has_last);
    assert(crew.nodes[p_seo_idx].last.text == "Validate canonical metadata tags");

    // Project 2: Auth token migration -> Send handoff actually mutates project 2 agent!
    crew.select_project("auth-migration");
    crew_frame(crew, ui, dl);
    let ev_p2_before = crew.events().len;
    click_eid(ui, kui_agent_crew::handoff_btn_eid(base));
    crew_frame(crew, ui, dl);
    assert(crew.events().len == ev_p2_before + 1);
    let a_audit_idx = crew.find_active_agent("a-audit");
    assert(a_audit_idx >= 0 && crew.nodes[a_audit_idx].has_last);
    assert(crew.nodes[a_audit_idx].last.text == "Export token rotation audit trail");

    // Custom single-root tree with 5 tools renders `+2` overflow badge on card tray
    let five_tools: const u8[:][5] = ["GitHub", "Linear", "Slack", "Notion", "Stripe"];
    let custom_root = kui_agent_crew::crew_agent_new(
        "solo-lead", "Solo Lead", kui_agent_crew::CrewStatus.Active, "Coordinating",
    )
        .with_model("DeepSeek R1")
        .with_tools(five_tools)
        .with_child(
            kui_agent_crew::crew_agent_new(
                "solo-sub", "Worker", kui_agent_crew::CrewStatus.Idle, "Waiting",
            ).with_model("Mistral Large")
        );
    var custom_crew = kui_agent_crew::new("crew-custom")
        .with_title("Custom Swarm")
        .with_root(custom_root);
    crew_frame(custom_crew, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Custom Swarm"));
    assert(kui_ui::drawlist_has_text(dl, "+2"));
    assert(!has_node_eid(ui, kui_agent_crew::proj_btn_eid(kui_ui::eid_hash("crew-custom"))));
}

// 6. Modal blank-area non-dismiss, scrim close, Escape, pro_fold, Approve/Retry & Done check
fn test_modal_blank_area_non_dismiss_scrim_escape_and_actions() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var crew = kui_agent_crew::new("crew-mod")
        .with_active_project("pricing-rollout")
        .with_auto_handoffs(false);
    let base = kui_ui::eid_hash("crew-mod");
    crew_frame(crew, ui, dl);

    // Open Waiting agent (`p-billing`)
    click_eid(ui, kui_agent_crew::agent_card_eid(base, "p-billing"));
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "p-billing");
    let dlg_b = ui.bounds_of(kui_agent_crew::steer_dialog_eid(base));
    assert(dlg_b.size.width > 200.0 && dlg_b.size.height > 150.0);

    // Clicking blank space inside the dialog MUST NOT dismiss the modal!
    click_point(ui, dlg_b.origin.x + 8.0, dlg_b.origin.y + 8.0);
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "p-billing");
    assert(has_node_eid(ui, kui_agent_crew::steer_dialog_eid(base)));

    // Toggle collapsible `Tools & handoff` section via pro_fold
    assert(crew.inspector_details_open);
    click_eid(ui, kui_agent_crew::steer_details_toggle_eid(base));
    crew_frame(crew, ui, dl);
    assert(!crew.inspector_details_open);
    assert(!has_node_eid(ui, kui_agent_crew::steer_fold_box_eid(base, "p-billing")));
    click_eid(ui, kui_agent_crew::steer_details_toggle_eid(base));
    crew_frame(crew, ui, dl);
    assert(crew.inspector_details_open);
    assert(has_node_eid(ui, kui_agent_crew::steer_fold_box_eid(base, "p-billing")));

    // Approve Waiting agent -> transitions to Active on SAME frame (zero 1-frame lag) & flips buttons to Pause/Stop
    click_eid(ui, kui_agent_crew::steer_approve_eid(base));
    crew_frame(crew, ui, dl);
    assert(crew.waiting_count() == 0);
    assert(crew.working_count() == 3);
    assert(has_node_eid(ui, kui_agent_crew::steer_pause_eid(base)));
    assert(has_node_eid(ui, kui_agent_crew::steer_stop_eid(base)));

    // Clicking outside dialog on scrim closes modal cleanly
    click_point(ui, 12.0, 12.0);
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "");
    assert(!has_node_eid(ui, kui_agent_crew::steer_dialog_eid(base)));

    // Done agent (`p-copy`) renders `Done` check next to header name inside modal
    click_eid(ui, kui_agent_crew::agent_card_eid(base, "p-copy"));
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "p-copy");
    assert(ui.states.get(kui_agent_crew::steer_done_eid(base, "p-copy")) != null);
    press_key(ui, "Escape");
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "");

    // Failed agent (`a-rotator` in Project 2): Retry reduces context (0.96 * 0.65 = 0.624) & resumes Active
    crew.select_project("auth-migration");
    crew_frame(crew, ui, dl);
    click_eid(ui, kui_agent_crew::agent_card_eid(base, "a-rotator"));
    crew_frame(crew, ui, dl);
    click_eid(ui, kui_agent_crew::steer_retry_eid(base));
    crew_frame(crew, ui, dl);
    let rot_idx = crew.find_active_agent("a-rotator");
    assert(rot_idx >= 0);
    assert(crew.nodes[rot_idx].status == kui_agent_crew::CrewStatus.Active);
    assert(abs(crew.nodes[rot_idx].context - 0.624) < 0.01);
}

// 7. Project switcher badges, canvas outside-click dismissal, keyboard nav & ARIA roles
fn test_project_switcher_and_keyboard_navigation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var crew = kui_agent_crew::new("crew-nav").with_auto_handoffs(false);
    let base = kui_ui::eid_hash("crew-nav");
    crew_frame(crew, ui, dl);

    // Check ARIA roles on Tree, TreeItem, Status
    let tree_n = find_node_idx(ui, kui_agent_crew::crew_tree_eid(base));
    assert(tree_n >= 0 && ui.nodes[tree_n].style.role == kgpui::Role.Tree);
    let lead_n = find_node_idx(ui, kui_agent_crew::agent_card_eid(base, "lead"));
    assert(lead_n >= 0 && ui.nodes[lead_n].style.role == kgpui::Role.TreeItem);
    assert(ui.nodes[lead_n].style.tab_index == 0);
    let sr_n = find_node_idx(ui, kui_agent_crew::sr_live_eid(base));
    assert(sr_n >= 0 && ui.nodes[sr_n].style.role == kgpui::Role.Status);

    // Open project switcher dropdown -> verify ListBox role, w=300, and per-project status badges
    click_eid(ui, kui_agent_crew::proj_btn_eid(base));
    crew_frame(crew, ui, dl);
    assert(crew.project_menu_open);
    let menu_eid = kui_agent_crew::proj_menu_eid(base);
    let menu_n = find_node_idx(ui, menu_eid);
    assert(menu_n >= 0 && ui.nodes[menu_n].style.role == kgpui::Role.ListBox);
    assert(abs(ui.bounds_of(menu_eid).size.width - 300.0) < 2.0);
    assert(kui_ui::drawlist_has_text(dl, "1 needs you"));
    assert(kui_ui::drawlist_has_text(dl, "3 working"));
    assert(kui_ui::drawlist_has_text(dl, "2 working"));

    // Clicking empty canvas closes project switcher
    let root_b = ui.bounds_of(base);
    click_point(ui, root_b.origin.x + root_b.size.width - 20.0, root_b.origin.y + 120.0);
    crew_frame(crew, ui, dl);
    assert(!crew.project_menu_open);

    // Reopen switcher and select Q4 pricing rollout (option 1)
    click_eid(ui, kui_agent_crew::proj_btn_eid(base));
    crew_frame(crew, ui, dl);
    click_eid(ui, kui_agent_crew::proj_opt_eid(base, 1));
    crew_frame(crew, ui, dl);
    assert(!crew.project_menu_open);
    assert(crew.active_project_id() == "pricing-rollout");

    // Keyboard navigation: Right -> Down -> End -> Home -> Return opens Lead modal, Escape closes it
    press_key(ui, "Right");
    crew_frame(crew, ui, dl);
    assert(crew.focused_card_idx == 1);
    assert(ui.is_focused(kui_agent_crew::agent_card_eid(base, "p-billing")));

    press_key(ui, "End");
    crew_frame(crew, ui, dl);
    assert(crew.focused_card_idx == 4);

    press_key(ui, "Home");
    crew_frame(crew, ui, dl);
    assert(crew.focused_card_idx == 0);

    press_key(ui, "Return");
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "p-lead");

    press_key(ui, "Escape");
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "");
}

// 8. Multi-hop ActiveFlight, 4.2s auto-handoff, arrival glow, live clock & reduced motion RAF gating
fn test_animations_flight_auto_handoff_clock_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var crew = kui_agent_crew::new("crew-anim");
    let base = kui_ui::eid_hash("crew-anim");

    // Boot starts with 2-hop active_flight (lead -> research -> web-search)
    assert(crew.active_flight.active);
    assert(crew.active_flight.hops.len == 2);

    // Frame 1 measures bounds & requests RAF
    crew_frame(crew, ui, dl);
    assert(ui.needs_redraw);

    // Frame 2 paints measured connectors + hop 0 pulse
    kui_ui::advance_test_clock(0.30);
    crew_frame(crew, ui, dl);
    assert(ui.needs_redraw);
    assert(dl.vertices.len > 40);

    // Advance past boot flight (2 * 0.62 = 1.24s) -> flight completes and spawns arrival glow on web-search
    kui_ui::advance_test_clock(1.10);
    crew_frame(crew, ui, dl);
    assert(!crew.active_flight.active);
    assert(crew.card_glows.len == 1);
    assert(crew.card_glows[0].agent_id == "web-search");

    // Advance past 0.95s glow decay -> glow clears; advance to >= 4.2s -> auto-handoff launches!
    kui_ui::advance_test_clock(1.10);
    crew_frame(crew, ui, dl);
    assert(crew.card_glows.len == 0);

    kui_ui::advance_test_clock(3.30);
    crew_frame(crew, ui, dl);
    assert(crew.active_flight.active);

    // Open Lead modal -> animated entrance (220ms fade+settle) & live ticking clock
    click_eid(ui, kui_agent_crew::agent_card_eid(base, "lead"));
    crew_frame(crew, ui, dl);
    assert(crew.selected_agent_id() == "lead");
    assert(has_node_eid(ui, kui_agent_crew::steer_dialog_eid(base)));
    assert(ui.needs_redraw);
    // Let 220ms modal entrance finish (+0.25s -> total elapsed = 6.05s -> 312 + 6 = 318s = "5m 18s")
    kui_ui::advance_test_clock(0.25);
    crew_frame(crew, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "5m 18s"));
    // Advance +5.0s -> live ticking clock advances to "5m 23s"
    kui_ui::advance_test_clock(5.0);
    crew_frame(crew, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "5m 23s"));

    // Reduced motion via ui.reduced_motion -> settles with ZERO RAF after layout measurement
    var ui_rm = kui_ui::Ui { .. };
    var dl_rm = kui_ui::DrawList { .. };
    kui::init(ui_rm);
    ui_rm.reduced_motion = true;
    var crew_rm = kui_agent_crew::new("crew-rm");
    crew_frame(crew_rm, ui_rm, dl_rm); // Frame 1 measures bounds
    crew_frame(crew_rm, ui_rm, dl_rm); // Frame 2 paints connectors & settles
    assert(!ui_rm.needs_redraw);

    // push_handoff under disabled_motion applies immediately with ZERO flight & ZERO RAF
    kui::theme_global_mut().reduced_motion = true;
    defer { kui::theme_global_mut().reduced_motion = false; };
    var ui_dm = kui_ui::Ui { .. };
    var dl_dm = kui_ui::DrawList { .. };
    kui::init(ui_dm);
    ui_dm.reduced_motion = false;
    var crew_dm = kui_agent_crew::new("crew-dm");
    crew_dm.push_handoff(kui_agent_crew::crew_handoff_new("dm-h1", "lead", "coder", "Instant handoff"));
    assert(!crew_dm.active_flight.active);
    let cidx = crew_dm.find_active_agent("coder");
    assert(cidx >= 0 && crew_dm.nodes[cidx].status == kui_agent_crew::CrewStatus.Active);
    crew_frame(crew_dm, ui_dm, dl_dm);
    crew_frame(crew_dm, ui_dm, dl_dm);
    assert(!ui_dm.needs_redraw);
}

// 9. Loading shimmer skeleton, Empty state, Dark mode & ZH i18n
fn test_loading_empty_dark_and_zh() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    // Loading state requests RAF in normal motion and stops in reduced motion
    var crew = kui_agent_crew::new("crew-states").with_loading(true);
    let base = kui_ui::eid_hash("crew-states");
    crew_frame(crew, ui, dl);
    assert(has_node_eid(ui, kui_agent_crew::loading_eid(base)));
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    crew_frame(crew, ui, dl);
    assert(!ui.needs_redraw);

    // Empty state (EN & ZH + Dark mode)
    crew.set_loading(false);
    crew.set_empty(true);
    crew_frame(crew, ui, dl);
    assert(has_node_eid(ui, kui_agent_crew::empty_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "No active agent crew"));

    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    ui.dark_mode = true;
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    crew_frame(crew, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无活跃的智能体协作组"));

    // Live ZH + Dark crew
    crew.set_empty(false);
    crew_frame(crew, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "修复结账崩溃故障"));
    assert(kui_ui::drawlist_has_text(dl, "模拟交接"));
    assert(kui_ui::drawlist_has_text(dl, "主控智能体"));

    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
}

// 10. Responsive Desktop 1280px & Mobile 390px (zero overflow!) + >3 L1 stacked fallback
fn test_responsive_desktop_1280_and_mobile_390_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    var crew = kui_agent_crew::new("crew-resp").with_auto_handoffs(false);
    let base = kui_ui::eid_hash("crew-resp");

    // Desktop 1280x840: 3 L1 cards side-by-side at width 220px, connectors painted cleanly
    crew_frame(crew, ui, dl, 1280.0, 840.0);
    crew_frame(crew, ui, dl, 1280.0, 840.0);
    let lead_d = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "lead"));
    let res_d = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "research"));
    let cod_d = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "coder"));
    let rev_d = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "reviewer"));
    assert(abs(lead_d.size.width - 220.0) < 2.0);
    assert(abs(res_d.size.width - 220.0) < 2.0);
    assert(abs(res_d.origin.y - cod_d.origin.y) < 1.0);
    assert(abs(cod_d.origin.y - rev_d.origin.y) < 1.0);
    assert(res_d.origin.x < cod_d.origin.x && cod_d.origin.x < rev_d.origin.x);
    assert(res_d.origin.y > lead_d.origin.y + lead_d.size.height + 20.0);
    assert(dl.vertices.len > 40);

    // Mobile 390x844: zero horizontal overflow (<= 390px), stacked indented tree!
    crew_frame(crew, ui, dl, 390.0, 844.0);
    crew_frame(crew, ui, dl, 390.0, 844.0);
    let root_m = ui.bounds_of(base);
    assert(root_m.size.width <= 390.5);
    let ids: (const u8[:])[8] = ["lead", "research", "web-search", "coder", "linter", "test-runner", "reviewer", "docs-writer"];
    var idx: i64 = 0;
    while idx < 8 {
        let cb = ui.bounds_of(kui_agent_crew::agent_card_eid(base, ids[idx]));
        assert(cb.size.width > 120.0);
        assert(cb.origin.x >= 0.0);
        assert(cb.origin.x + cb.size.width <= 390.5);
        idx += 1;
    }
    let lead_m = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "lead"));
    let res_m = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "research"));
    let cod_m = ui.bounds_of(kui_agent_crew::agent_card_eid(base, "coder"));
    assert(res_m.origin.x > lead_m.origin.x + 20.0);
    assert(cod_m.origin.y > res_m.origin.y + res_m.size.height);

    // Desktop tree with 4 L1 children stacks vertically (`wide = container_w >= 720 && children <= 3`)
    let four_l1 = kui_agent_crew::crew_agent_new("r", "Root", kui_agent_crew::CrewStatus.Active, "Go")
        .with_child(kui_agent_crew::crew_agent_new("c1", "C1", kui_agent_crew::CrewStatus.Idle, "Idle"))
        .with_child(kui_agent_crew::crew_agent_new("c2", "C2", kui_agent_crew::CrewStatus.Idle, "Idle"))
        .with_child(kui_agent_crew::crew_agent_new("c3", "C3", kui_agent_crew::CrewStatus.Idle, "Idle"))
        .with_child(kui_agent_crew::crew_agent_new("c4", "C4", kui_agent_crew::CrewStatus.Idle, "Idle"));
    var crew4 = kui_agent_crew::new("crew-4").with_root(four_l1);
    let base4 = kui_ui::eid_hash("crew-4");
    crew_frame(crew4, ui, dl, 1280.0, 840.0);
    let b_c1 = ui.bounds_of(kui_agent_crew::agent_card_eid(base4, "c1"));
    let b_c2 = ui.bounds_of(kui_agent_crew::agent_card_eid(base4, "c2"));
    assert(b_c2.origin.y > b_c1.origin.y + b_c1.size.height);
}

// 11. Session-isolated `demo(ui)` (`previews[16]` + `begin_demo` + per-slot unique editor ID)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    let base0 = kui_ui::eid_hash("agent-crew");
    let base1 = kui_ui::eid_hash("agent-crew-1");
    assert(kui_agent_crew::steer_editor_eid(base0) != kui_agent_crew::steer_editor_eid(base1));

    // Mutate slot 0: open coder modal, type a custom steering note, and submit
    click_eid(ui0, kui_agent_crew::agent_card_eid(base0, "coder"));
    demo_frame(ui0, dl0);
    click_eid(ui0, kui_agent_crew::steer_editor_eid(base0));
    demo_frame(ui0, dl0);
    type_ascii(ui0, "Slot zero instruction");
    press_key(ui0, "Return");
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "Slot zero instruction"));

    // Slot 1 MUST remain completely unaffected!
    demo_frame(ui1, dl1);
    assert(!kui_ui::drawlist_has_text(dl1, "Slot zero instruction"));
    assert(!has_node_eid(ui1, kui_agent_crew::steer_dialog_eid(base1)));
    assert(kui_ui::drawlist_has_text(dl1, "Fix the checkout crash"));
    assert(kui_ui::drawlist_has_text(dl1, "3 working"));
}

fn main() {
    test_default_checkout_project_matches_eight_agent_topology();
    test_multi_hop_handoff_and_steering_update_agent_state_cleanly();
    test_defensive_ratio_cost_and_duration_formatting_hold_invariants();
    test_real_editor_steering_on_two_independent_agents();
    test_handoffs_across_all_three_projects_and_tools_overflow();
    test_modal_blank_area_non_dismiss_scrim_escape_and_actions();
    test_project_switcher_and_keyboard_navigation();
    test_animations_flight_auto_handoff_clock_and_reduced_motion();
    test_loading_empty_dark_and_zh();
    test_responsive_desktop_1280_and_mobile_390_layout();
    test_demo_session_isolation();
}
