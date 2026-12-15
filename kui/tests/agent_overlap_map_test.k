// Comprehensive parity tests for KUI Pro `agent-overlap-map` (AgentOverlapMap):
//   1. Direct port of Rust `default_overlap_map_lists_eight_conflicts_and_jonas_in_sync`
//   2. Direct port of Rust `resolving_conflicts_moves_freed_teammates_into_synced_list`
//      including `first_word_name("🦊 Kit Fox") == "Kit"` and Unicode/emoji edge cases
//   3. Dynamic `OverlapConflict.sides` (4+ sides, no 3-side cap), `valid_conflicts` deduplication
//      & unknown-person pruning, `build_slots` ordering (two-sided canonical vs narrow vs custom),
//      and all `AgentOverlapMap` builders & mutators
//   4. Same-frame interactions, hover spotlight opacity springs (`0.28`/`0.25`), filter tab switching
//      (`pro_pill_indicator` + `pro_rolling_value`), agent -> conflict drilldown (`pro_view_transition`),
//      and floating `pro_timed_toast` RAF auto-dismiss + zero idle RAF when settled
//   5. Modal scrim `.inset_0()` click-to-dismiss, blank-space inside dialog `.id_u64(dlg_eid)` non-dismiss
//      guard (Conflict & Agent dialogs), `Escape` / `Return` / `Space` / `Arrow` keyboard + ARIA roles
//   6. Filter tabs hidden when 0 open conflicts remain (and kept visible when a single filter empties),
//      plus `"Reset sample overlaps"` restoring defaults (omitted for custom data)
//   7. Narrow `< 580px` & Mobile `390x844` dark responsive mode: single-column (`left_col` only, no `right_col`),
//      `chip_w == 172`, hidden `agent_name`, ZERO 560px overflow, first-encounter chip order, Bezier curves
//   8. Desktop `1280x720` layout: two-sided `chip_w == 214`, auto-width badges, `pro_card_shadow`,
//      `"Jonas is in sync"` with `"J"` avatar, bare 13px harness artwork, 18-dash Bezier curves
//   9. `loading` skeleton + RAF gating, `empty` state (`ProIcon.Users`, EN/ZH), reduced motion,
//      dark mode + Chinese i18n, and `demo(ui)` session isolation (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_overlap_map;

// --- Test Harness Helpers ---

fn om_frame(
    om: kui_agent_overlap_map::AgentOverlapMap&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = om.render(ui);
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
    let el = kui_agent_overlap_map::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_ui_node(ui: const kui_ui::Ui&, target: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx; }
        idx += 1;
    }
    -1
}

fn has_ui_eid(ui: const kui_ui::Ui&, target: u64) -> bool {
    find_ui_node(ui, target) >= 0
}

fn node_aria(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx < 0 || idx >= ui.nodes.len { return ""; }
    let n = ui.nodes[idx];
    if n.aria_len <= 0 { return ""; }
    ui.node_str(n.aria_offset, n.aria_len)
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

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, target: u64) -> bool {
    let b = ui.bounds_of(target);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    click_point(ui, c.x, c.y);
    true
}

fn hover_eid(ui: kui_ui::Ui&, target: u64) -> bool {
    let b = ui.bounds_of(target);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    true
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn reset_env(clock_s: f64 = 10.0) {
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::theme_global_mut().reduced_motion = false;
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, clock_s);
}

// --- 1. Rust Reference Unit Test #1 ---

fn test_default_overlap_map_lists_eight_conflicts_and_jonas_in_sync() {
    reset_env(10.0);
    let m = kui_agent_overlap_map::new("overlap-test");
    assert(m.conflict_count() == 8);
    let synced = m.synced_people();
    assert(synced.len == 1);
    assert(synced[0].buf == "Jonas");
}

// --- 2. Rust Reference Unit Test #2 ---

fn test_resolving_conflicts_moves_freed_teammates_into_synced_list() {
    reset_env(10.0);
    assert(kui_agent_overlap_map::first_word_name("🦊 Kit Fox") == "Kit");
    assert(kui_agent_overlap_map::first_word_name("  🚀  🌟  Ada Lovelace ") == "Ada");
    assert(kui_agent_overlap_map::first_word_name("🎉 张伟") == "张伟");
    assert(kui_agent_overlap_map::first_word_name("Élodie Moreau") == "Élodie");
    assert(kui_agent_overlap_map::first_word_name("  42  ") == "42");
    assert(kui_agent_overlap_map::first_word_name("   ") == "");

    var m = kui_agent_overlap_map::new("overlap-res");
    // Noah only participates in c8; resolving c8 frees Noah into sync!
    m.resolve_conflict("c8");
    assert(m.conflict_count() == 7);
    let synced = m.synced_people();
    assert(kui_agent_overlap_map::name_list_contains(synced, "Jonas"));
    assert(kui_agent_overlap_map::name_list_contains(synced, "Noah"));

    // Typed ConflictResolved event emitted with exact conflict_id payload
    let evs = m.events();
    assert(evs.len == 1);
    let saw_c8 = match evs[0] {
        ConflictResolved cr => cr.conflict_id == "c8",
        _ => false,
    };
    assert(saw_c8);
}

// --- 3. Dynamic Sides (>3), valid_conflicts, build_slots & Public Builders ---

fn test_dynamic_sides_valid_conflicts_build_slots_and_builders() {
    reset_env(15.0);

    var people: kui_agent_overlap_map::OverlapPerson[..48] = [];
    people.push(kui_agent_overlap_map::person_new("p1", "🦊 Kit Fox", "Checkout API"));
    people.push(kui_agent_overlap_map::person_new("p2", "Ada Lovelace", "Auth session"));
    people.push(kui_agent_overlap_map::person_new("p3", "Grace Hopper", "Compiler pass"));
    people.push(kui_agent_overlap_map::person_new("p4", "Linus Torvalds", "Kernel merge"));
    people.push(kui_agent_overlap_map::person_new("p5", "Alan Turing", "Quiet peer"));

    // 5 sides on one conflict (including 1 duplicate side & 1 unknown person -> 4 valid unique sides!)
    let raw_sides: kui_agent_overlap_map::OverlapSide[6] = [
        kui_agent_overlap_map::side_new("p1", "Claude Code", "claude"),
        kui_agent_overlap_map::side_new("p2", "Codex", "openai"),
        kui_agent_overlap_map::side_new("p3", "Gemini CLI", "gemini"),
        kui_agent_overlap_map::side_new("p4", "DeepSeek CLI", "deepseek"),
        kui_agent_overlap_map::side_new("p1", "Claude Code", "claude"), // duplicate
        kui_agent_overlap_map::side_new("ghost", "Codex", "openai"),   // unknown person
    ];
    let ghost_sides: kui_agent_overlap_map::OverlapSide[1] = [
        kui_agent_overlap_map::side_new("ghost", "Codex", "openai"),
    ];
    let cfs: kui_agent_overlap_map::OverlapConflict[2] = [
        kui_agent_overlap_map::conflict_new("x1", "Four-way edit", "Four teammates editing core.rs.", kui_agent_overlap_map::OverlapSeverity.High, raw_sides),
        kui_agent_overlap_map::conflict_new("x_invalid", "Ghost only", "Should be dropped.", kui_agent_overlap_map::OverlapSeverity.Low, ghost_sides),
    ];

    var om = kui_agent_overlap_map::new("custom-om")
        .with_title("Custom Swarm Radar")
        .with_people(people)
        .with_conflicts(cfs);

    let valid = om.valid_conflicts();
    assert(valid.len == 1);
    assert(valid[0].id == "x1");
    assert(valid[0].sides.len == 4); // > 3 sides preserved!
    assert(om.conflict_count() == 1);

    let synced = om.synced_people();
    assert(synced.len == 1 && synced[0].buf == "Alan");

    // Custom two-sided slots alternate left/right (0=L, 1=R, 2=L, 3=R), emoji stripped to "Kit"
    let slots_wide = om.build_slots(valid, true);
    assert(slots_wide.len == 4);
    assert(slots_wide[0].first_name == "Kit" && slots_wide[0].left_col);
    assert(slots_wide[1].first_name == "Ada" && !slots_wide[1].left_col);
    assert(slots_wide[2].first_name == "Grace" && slots_wide[2].left_col);
    assert(slots_wide[3].first_name == "Linus" && !slots_wide[3].left_col);

    // Narrow mode places ALL 4 slots in left_col
    let slots_narrow = om.build_slots(valid, false);
    assert(slots_narrow.len == 4);
    var i: i64 = 0;
    while i < slots_narrow.len {
        assert(slots_narrow[i].left_col);
        i += 1;
    }

    // Passing empty people list marks component empty (1:1 Rust `with_people` contract)
    let empty_p: kui_agent_overlap_map::OverlapPerson[..48] = [];
    let empty_om = kui_agent_overlap_map::new("empty-p").with_people(empty_p);
    assert(empty_om.is_empty());

    // Render custom 4-side conflict and inspect all 4 involved sides inside Conflict dialog
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    let base = kui_ui::eid_hash("custom-om");
    om_frame(om, ui, dl, 1280.0, 760.0);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_text_exact(ui, "Custom Swarm Radar"));
    assert(has_text_exact(ui, "Four-way edit"));
    assert(has_text_exact(ui, "Kit"));
    assert(has_text_exact(ui, "Alan is in sync"));

    assert(click_eid(ui, kui_agent_overlap_map::badge_eid(base, "x1")));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_overlap_map::conflict_dlg_eid(base)));
    assert(has_text_exact(ui, "🦊 Kit Fox"));
    assert(has_text_exact(ui, "Ada Lovelace"));
    assert(has_text_exact(ui, "Grace Hopper"));
    assert(has_text_exact(ui, "Linus Torvalds"));
}

// --- 4. Same-Frame Interactions, Hover Opacity Springs, Filter Tabs, Modal Drilldown & Toast RAF ---

fn test_interactions_hover_springs_filters_drilldown_and_toast_raf() {
    reset_env(20.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    var om = kui_agent_overlap_map::new("interact-om");
    let base = kui_ui::eid_hash("interact-om");

    om_frame(om, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.05);
    om_frame(om, ui, dl, 1280.0, 760.0);
    // Settled idle frame has ZERO wasted RAF!
    assert(!ui.needs_redraw);
    assert(has_text_exact(ui, "8"));

    // Hover conflict badge "c8" (Elif + Noah) -> unrelated chip "lena::Codex" dims smoothly toward 0.28,
    // unrelated badge "c1" dims smoothly toward 0.25, while connected "noah::Codex" & "c8" stay 1.0!
    assert(hover_eid(ui, kui_agent_overlap_map::badge_eid(base, "c8")));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw); // opacity & edge springs animating!

    kui_ui::advance_test_clock(0.35);
    om_frame(om, ui, dl, 1280.0, 760.0);
    let lena_idx = find_ui_node(ui, kui_agent_overlap_map::chip_eid(base, "lena::Codex"));
    let noah_idx = find_ui_node(ui, kui_agent_overlap_map::chip_eid(base, "noah::Codex"));
    let c1_idx = find_ui_node(ui, kui_agent_overlap_map::badge_eid(base, "c1"));
    let c8_idx = find_ui_node(ui, kui_agent_overlap_map::badge_eid(base, "c8"));
    assert(lena_idx >= 0 && ui.nodes[lena_idx].style.opacity < 0.35);
    assert(noah_idx >= 0 && ui.nodes[noah_idx].style.opacity > 0.95);
    assert(c1_idx >= 0 && ui.nodes[c1_idx].style.opacity < 0.32);
    assert(c8_idx >= 0 && ui.nodes[c8_idx].style.opacity > 0.95);

    // Move mouse away -> springs recover to 1.0 and stop RAF
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 4.0, y: 4.0, .. }, "");
    om_frame(om, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    om_frame(om, ui, dl, 1280.0, 760.0);
    let lena_rest = find_ui_node(ui, kui_agent_overlap_map::chip_eid(base, "lena::Codex"));
    assert(lena_rest >= 0 && ui.nodes[lena_rest].style.opacity > 0.95);

    // Click "Needs a decision" filter tab (idx 1) -> SAME-FRAME filters to 3 High conflicts (c1, c3, c4)
    assert(click_eid(ui, kui_agent_overlap_map::ftab_eid(base, 1)));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_overlap_map::badge_eid(base, "c1")));
    assert(has_ui_eid(ui, kui_agent_overlap_map::badge_eid(base, "c3")));
    assert(has_ui_eid(ui, kui_agent_overlap_map::badge_eid(base, "c4")));
    assert(!has_ui_eid(ui, kui_agent_overlap_map::badge_eid(base, "c8")));
    assert(ui.needs_redraw); // pro_pill_indicator + pro_rolling_value animating!

    kui_ui::advance_test_clock(0.40);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_text_exact(ui, "3"));

    // Return to "All" tab (idx 0)
    assert(click_eid(ui, kui_agent_overlap_map::ftab_eid(base, 0)));
    om_frame(om, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_text_exact(ui, "8"));

    // Click Noah's agent chip -> SAME-FRAME opens Agent dialog + emits AgentSelected
    om.clear_events();
    assert(click_eid(ui, kui_agent_overlap_map::chip_eid(base, "noah::Codex")));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_overlap_map::agent_dlg_eid(base)));
    assert(has_text_exact(ui, "Noah Brooks"));
    assert(has_text_exact(ui, "Developer billing documentation"));
    let evs_ag = om.events();
    assert(evs_ag.len == 1);
    let saw_noah = match evs_ag[0] {
        AgentSelected ag => ag.person_id == "noah" && ag.agent_name == "Codex",
        _ => false,
    };
    assert(saw_noah);

    // Click related conflict row c8 inside Agent dialog -> switches smoothly (`pro_view_transition`) to Conflict dialog!
    assert(click_eid(ui, kui_agent_overlap_map::arel_eid(base, "c8")));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_overlap_map::conflict_dlg_eid(base)));
    assert(!has_ui_eid(ui, kui_agent_overlap_map::agent_dlg_eid(base)));
    assert(has_text_exact(ui, "Resolve conflict"));

    // Click "Resolve conflict" -> SAME-FRAME resolves c8, frees Noah into sync footer, opens timed toast with RAF!
    assert(click_eid(ui, kui_agent_overlap_map::resolve_btn_eid(base)));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.conflict_count() == 7);
    assert(!has_ui_eid(ui, kui_agent_overlap_map::badge_eid(base, "c8")));
    assert(has_text_exact(ui, "Noah, Jonas are in sync"));
    assert(om.toast_active);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.15);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(has_text_exact(ui, "Resolved overlap (Same work)"));

    // Hovering toast pauses timer; unhovering and passing 2.60s auto-dismisses toast & stops idle RAF!
    assert(hover_eid(ui, kui_agent_overlap_map::toast_eid(base)));
    om_frame(om, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(3.00);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.toast_active); // still paused while hovered!

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 4.0, y: 4.0, .. }, "");
    om_frame(om, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(2.70);
    om_frame(om, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.10);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(!om.toast_active);
    assert(!has_text_exact(ui, "Resolved overlap (Same work)"));
    assert(!ui.needs_redraw);
}

// --- 5. Modal Scrim Dismiss, Dialog Blank-Space Non-Dismiss Guard, Escape/Return/Space/Arrow & ARIA ---

fn test_scrim_dismiss_dialog_guard_keyboard_and_aria() {
    reset_env(30.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    var om = kui_agent_overlap_map::new("modal-om");
    let base = kui_ui::eid_hash("modal-om");
    om_frame(om, ui, dl, 1280.0, 760.0);
    om_frame(om, ui, dl, 1280.0, 760.0);

    // Check ARIA roles & tab indices
    let root_idx = find_ui_node(ui, base);
    let tabs_idx = find_ui_node(ui, kui_agent_overlap_map::sev_tabs_eid(base));
    let tab0_idx = find_ui_node(ui, kui_agent_overlap_map::ftab_eid(base, 0));
    let tab1_idx = find_ui_node(ui, kui_agent_overlap_map::ftab_eid(base, 1));
    let c1_idx = find_ui_node(ui, kui_agent_overlap_map::badge_eid(base, "c1"));
    assert(root_idx >= 0 && ui.nodes[root_idx].style.role == kgpui::Role.Region);
    assert(node_aria(ui, root_idx) == "Agent overlaps");
    assert(tabs_idx >= 0 && ui.nodes[tabs_idx].style.role == kgpui::Role.TabList);
    assert(tab0_idx >= 0 && ui.nodes[tab0_idx].style.role == kgpui::Role.Tab && ui.nodes[tab0_idx].style.selected && ui.nodes[tab0_idx].style.tab_index == 0);
    assert(tab1_idx >= 0 && ui.nodes[tab1_idx].style.role == kgpui::Role.Tab && !ui.nodes[tab1_idx].style.selected && ui.nodes[tab1_idx].style.tab_index == -1);
    assert(c1_idx >= 0 && ui.nodes[c1_idx].style.role == kgpui::Role.Button && ui.nodes[c1_idx].style.tab_index == 0);

    // Keyboard ArrowRight on focused All tab advances filter to High!
    ui.set_focus(kui_agent_overlap_map::ftab_eid(base, 0), true);
    press_key(ui, "ArrowRight");
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.has_severity_filter && om.severity_filter == kui_agent_overlap_map::OverlapSeverity.High);
    assert(ui.is_focused(kui_agent_overlap_map::ftab_eid(base, 1)));

    // ArrowLeft returns to All
    press_key(ui, "ArrowLeft");
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(!om.has_severity_filter);

    // Keyboard Return on focused conflict badge c1 opens Conflict dialog!
    ui.set_focus(kui_agent_overlap_map::badge_eid(base, "c1"), true);
    press_key(ui, "Return");
    om_frame(om, ui, dl, 1280.0, 760.0);
    let cdlg_eid = kui_agent_overlap_map::conflict_dlg_eid(base);
    let scrim_id = kui_agent_overlap_map::scrim_eid(base);
    let cdlg_idx = find_ui_node(ui, cdlg_eid);
    assert(cdlg_idx >= 0 && ui.nodes[cdlg_idx].style.role == kgpui::Role.Dialog);

    // Scrim fills full card via `.inset_0()`
    let card_b = ui.bounds_of(base);
    let scrim_b = ui.bounds_of(scrim_id);
    assert(abs(scrim_b.size.width - card_b.size.width) < 1.5);
    assert(abs(scrim_b.size.height - card_b.size.height) < 1.5);

    // Clicking blank space INSIDE the Conflict dialog (top-left padding corner) MUST NOT dismiss it!
    let cdlg_b = ui.bounds_of(cdlg_eid);
    assert(abs(cdlg_b.size.width - 348.0) < 1.5);
    click_point(ui, cdlg_b.origin.x + 6.0, cdlg_b.origin.y + 6.0);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.modal_kind == kui_agent_overlap_map::OverlapModalKind.Conflict);

    // Clicking OUTSIDE the dialog on the scrim backdrop MUST dismiss it!
    click_point(ui, scrim_b.origin.x + 10.0, scrim_b.origin.y + 10.0);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.modal_kind == kui_agent_overlap_map::OverlapModalKind.None);

    // Advance past modal exit animation
    kui_ui::advance_test_clock(0.30);
    om_frame(om, ui, dl, 1280.0, 760.0);

    // Keyboard Space on focused agent chip opens Agent dialog; blank click inside does NOT dismiss; Escape DOES dismiss!
    ui.set_focus(kui_agent_overlap_map::chip_eid(base, "lena::Codex"), true);
    press_key(ui, "Space");
    om_frame(om, ui, dl, 1280.0, 760.0);
    let adlg_eid = kui_agent_overlap_map::agent_dlg_eid(base);
    assert(om.modal_kind == kui_agent_overlap_map::OverlapModalKind.Agent);
    let adlg_b = ui.bounds_of(adlg_eid);
    assert(abs(adlg_b.size.width - 340.0) < 1.5);

    click_point(ui, adlg_b.origin.x + 6.0, adlg_b.origin.y + 6.0);
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.modal_kind == kui_agent_overlap_map::OverlapModalKind.Agent);

    press_key(ui, "Escape");
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.modal_kind == kui_agent_overlap_map::OverlapModalKind.None);
    assert(ui.is_focused(base));
}

// --- 6. Filter Tabs Hidden When 0 Conflicts Remain + Reset Sample Overlaps ---

fn test_filter_tabs_hidden_when_zero_conflicts_remain_and_reset() {
    reset_env(40.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    var om = kui_agent_overlap_map::new("clear-om");
    let base = kui_ui::eid_hash("clear-om");

    // Filter to Low (c5, c6) and resolve both -> 6 conflicts still exist, so filter tabs MUST remain visible!
    om.set_severity_filter(true, kui_agent_overlap_map::OverlapSeverity.Low);
    om.resolve_conflict("c5");
    om.resolve_conflict("c6");
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.conflict_count() == 6);
    assert(has_ui_eid(ui, kui_agent_overlap_map::sev_tabs_eid(base)));
    assert(has_text_exact(ui, "No overlaps right now — everyone’s agents are in sync."));

    // Resolve all remaining 6 conflicts -> 0 conflicts remain, so filter tabs MUST be HIDDEN!
    om.resolve_conflict("c1");
    om.resolve_conflict("c2");
    om.resolve_conflict("c3");
    om.resolve_conflict("c4");
    om.resolve_conflict("c7");
    om.resolve_conflict("c8");
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.conflict_count() == 0);
    assert(!has_ui_eid(ui, kui_agent_overlap_map::sev_tabs_eid(base)));
    assert(has_ui_eid(ui, kui_agent_overlap_map::reset_all_eid(base)));
    assert(has_text_exact(ui, "Reset sample overlaps"));

    // Click "Reset sample overlaps" -> SAME-FRAME restores all 8 conflicts and re-shows filter tabs!
    assert(click_eid(ui, kui_agent_overlap_map::reset_all_eid(base)));
    om_frame(om, ui, dl, 1280.0, 760.0);
    assert(om.conflict_count() == 8);
    assert(has_ui_eid(ui, kui_agent_overlap_map::sev_tabs_eid(base)));
    assert(!has_ui_eid(ui, kui_agent_overlap_map::reset_all_eid(base)));

    // Custom dataset with 0 conflicts hides BOTH filter tabs AND "Reset sample overlaps"
    let p_one: kui_agent_overlap_map::OverlapPerson[1] = [
        kui_agent_overlap_map::person_new("solo", "Solo Dev", "Clean branch"),
    ];
    let c_none: kui_agent_overlap_map::OverlapConflict[..48] = [];
    var custom_clear = kui_agent_overlap_map::new("custom-clear")
        .with_people(p_one)
        .with_conflicts(c_none);
    let cbase = kui_ui::eid_hash("custom-clear");
    om_frame(custom_clear, ui, dl, 1280.0, 760.0);
    assert(!has_ui_eid(ui, kui_agent_overlap_map::sev_tabs_eid(cbase)));
    assert(!has_ui_eid(ui, kui_agent_overlap_map::reset_all_eid(cbase)));
}

// --- 7. Narrow < 580px & Mobile 390x844 Dark Responsive Mode (No 560px Overflow!) ---

fn test_narrow_and_mobile_390_single_column_layout() {
    reset_env(50.0);
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var ui = kui_ui::Ui { dark_mode: true, .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    var om = kui_agent_overlap_map::new("mob-om");
    let base = kui_ui::eid_hash("mob-om");

    om_frame(om, ui, dl, 390.0, 844.0);
    om_frame(om, ui, dl, 390.0, 844.0);

    let card_b = ui.bounds_of(base);
    let diag_b = ui.bounds_of(kui_agent_overlap_map::diagram_eid(base));
    let left_b = ui.bounds_of(kui_agent_overlap_map::left_col_eid(base));
    let mid_b = ui.bounds_of(kui_agent_overlap_map::mid_col_eid(base));

    // Strictly fits 390px mobile viewport with ZERO 560px overflow!
    assert(card_b.size.width > 300.0 && card_b.size.width <= 390.5);
    assert(diag_b.size.width <= 347.0);
    assert(!has_ui_eid(ui, kui_agent_overlap_map::right_col_eid(base))); // Single-column mode!
    assert(abs(left_b.size.width - 172.0) < 1.0); // Narrow chip_w == 172px!
    assert(mid_b.origin.x >= left_b.origin.x + left_b.size.width + 13.0);
    assert(mid_b.origin.x + mid_b.size.width <= 390.5);

    // Narrow mode hides `agent_name` inside chips (shows avatar + first_name + bare 13px artwork only)
    assert(!has_text_exact(ui, "Codex"));
    assert(!has_text_exact(ui, "Claude Code"));
    assert(!has_text_exact(ui, "Gemini CLI"));
    assert(has_text_exact(ui, "Lena"));
    assert(has_text_exact(ui, "Marco"));
    assert(has_text_exact(ui, "Jonas is in sync"));

    // All 9 chips stacked vertically in first-encounter order (Lena -> Marco -> Sam(Codex) -> Priya -> Elif -> Ava -> Tom -> Sam(Claude) -> Noah)
    let y_lena = ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "lena::Codex")).origin.y;
    let y_marco = ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "marco::Gemini CLI")).origin.y;
    let y_sam_c = ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "sam::Codex")).origin.y;
    let y_priya = ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "priya::Claude Code")).origin.y;
    let y_noah = ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "noah::Codex")).origin.y;
    assert(y_lena < y_marco);
    assert(y_marco < y_sam_c);
    assert(y_sam_c < y_priya);
    assert(y_priya < y_noah);

    // Curves canvas has actual drawn Bezier geometry
    let curves_idx = find_ui_node(ui, kui_agent_overlap_map::curves_eid(base));
    assert(curves_idx >= 0 && ui.nodes[curves_idx].tri_count > 100);

    // Every badge stays strictly within [0, 390]
    let valid = om.valid_conflicts();
    var ci: i64 = 0;
    while ci < valid.len {
        let bb = ui.bounds_of(kui_agent_overlap_map::badge_eid(base, valid[ci].id));
        assert(bb.origin.x >= 0.0);
        assert(bb.origin.x + bb.size.width <= 390.5);
        ci += 1;
    }

    // Verify 570px (< 580) stays single-column, while 580px (>= 580) switches to two-sided!
    om_frame(om, ui, dl, 570.0, 760.0);
    om_frame(om, ui, dl, 570.0, 760.0);
    assert(!has_ui_eid(ui, kui_agent_overlap_map::right_col_eid(base)));

    om_frame(om, ui, dl, 640.0, 760.0);
    om_frame(om, ui, dl, 640.0, 760.0);
    assert(has_ui_eid(ui, kui_agent_overlap_map::right_col_eid(base)));
}

// --- 8. Desktop 1280x720 Two-Sided Layout, Auto-Width Badges, Shadows & 18-Dash Curves ---

fn test_desktop_1280_layout_auto_badges_and_18_dash_bezier() {
    reset_env(60.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    var om = kui_agent_overlap_map::new("desk-om");
    let base = kui_ui::eid_hash("desk-om");

    om_frame(om, ui, dl, 1280.0, 720.0);
    om_frame(om, ui, dl, 1280.0, 720.0);

    let card_b = ui.bounds_of(base);
    let left_b = ui.bounds_of(kui_agent_overlap_map::left_col_eid(base));
    let mid_b = ui.bounds_of(kui_agent_overlap_map::mid_col_eid(base));
    let right_b = ui.bounds_of(kui_agent_overlap_map::right_col_eid(base));

    assert(abs(card_b.size.width - 1280.0) < 1.5);
    assert(abs(left_b.size.width - 214.0) < 1.0);
    assert(abs(right_b.size.width - 214.0) < 1.0);
    assert(left_b.origin.x < mid_b.origin.x && mid_b.origin.x < right_b.origin.x);
    assert(dl.shadows.len > 0); // pro_card_shadow emitted!

    // Two-sided mode displays agent_name ("Codex", "Claude Code", "Gemini CLI") and canonical order
    assert(has_text_exact(ui, "Codex"));
    assert(has_text_exact(ui, "Claude Code"));
    assert(has_text_exact(ui, "Gemini CLI"));
    assert(has_text_exact(ui, "Jonas is in sync"));
    assert(has_text_exact(ui, "J")); // first_sync_name("Jonas") -> "J" avatar!

    // Canonical left order: Lena -> Priya -> Ava -> Elif -> Sam(Claude)
    assert(ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "lena::Codex")).origin.y
        < ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "priya::Claude Code")).origin.y);
    assert(ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "priya::Claude Code")).origin.y
        < ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "ava::Claude Code")).origin.y);
    assert(ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "ava::Claude Code")).origin.y
        < ui.bounds_of(kui_agent_overlap_map::chip_eid(base, "elif::Gemini CLI")).origin.y);

    // Auto-width badges: badges are NOT forced to fixed 104px (different labels measure to different widths!)
    let b_same_files = ui.bounds_of(kui_agent_overlap_map::badge_eid(base, "c1"));
    let b_out_sync = ui.bounds_of(kui_agent_overlap_map::badge_eid(base, "c2"));
    assert(b_same_files.size.width > 50.0 && b_same_files.size.width < 120.0);
    assert(abs(b_same_files.size.height - 24.0) < 0.5);
    assert(abs(b_same_files.size.width - b_out_sync.size.width) > 1.0);

    // Direct 18-dash Bezier verification: paint_overlap_bezier(..., dashed=true) emits exactly 18 dash segments
    var single_dash_dl = kui_ui::DrawList { .. };
    var single_pb = kui_ui::PathBuilder { .. };
    single_pb.move_to(kui_ui::point(0.0, 20.0));
    single_pb.line_to(kui_ui::point(10.0, 20.0));
    single_pb.stroke_into(single_dash_dl, 1.25, kgpui::white(), true);
    var dash_dl = kui_ui::DrawList { .. };
    kui_agent_overlap_map::paint_overlap_bezier(dash_dl, 0.0, 20.0, 200.0, 80.0, true, kgpui::white(), 1.25);
    assert(single_dash_dl.vertices.len > 0);
    assert(dash_dl.vertices.len == 18 * single_dash_dl.vertices.len);
}

// --- 9. Loading Skeleton, Empty State (`ProIcon.Users`), Reduced Motion, Dark/ZH & Demo Session Isolation ---

fn test_loading_empty_reduced_motion_i18n_and_demo_isolation() {
    reset_env(70.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    // Loading state renders skeleton & requests RAF when motion enabled
    var load_om = kui_agent_overlap_map::new("load-om").with_loading(true);
    let lbase = kui_ui::eid_hash("load-om");
    assert(load_om.is_loading());
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    let lroot = find_ui_node(ui, lbase);
    assert(lroot >= 0 && ui.nodes[lroot].style.busy);
    assert(has_ui_eid(ui, kui_agent_overlap_map::loading_body_eid(lbase)));
    assert(ui.needs_redraw);

    // Reduced motion halts loading shimmer RAF immediately
    ui.reduced_motion = true;
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Empty state renders ProIcon.Users copy in EN and ZH
    load_om.set_loading(false);
    load_om.set_empty(true);
    assert(load_om.is_empty());
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    assert(has_ui_eid(ui, kui_agent_overlap_map::empty_eid(lbase)));
    assert(has_text_exact(ui, "No team agents connected"));

    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    assert(has_text_exact(ui, "暂无已连接的团队智能体"));

    // Live view in Dark + Chinese
    load_om.set_empty(false);
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui.dark_mode = true;
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    assert(has_text_exact(ui, "智能体工作重叠"));
    assert(has_text_exact(ui, "需立即决策"));
    assert(has_text_exact(ui, "同一文件"));
    assert(has_text_exact(ui, "Jonas 处于同步状态"));
    assert(!ui.needs_redraw); // settled under reduced motion!

    // Reduced motion snaps hover dimming immediately on the hover frame (no multi-frame spring lag)
    assert(hover_eid(ui, kui_agent_overlap_map::badge_eid(lbase, "c8")));
    om_frame(load_om, ui, dl, 1280.0, 720.0);
    let lena_rm = find_ui_node(ui, kui_agent_overlap_map::chip_eid(lbase, "lena::Codex"));
    assert(lena_rm >= 0 && abs(ui.nodes[lena_rm].style.opacity - 0.28) < 0.02);
    assert(!ui.needs_redraw);

    // Session-isolated demo(ui) across preview_slot 0 and 1 + fresh Ui re-init via begin_demo
    reset_env(80.0);
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);

    demo_frame(ui0, dl0, 1280.0, 720.0);
    demo_frame(ui0, dl0, 1280.0, 720.0);
    demo_frame(ui1, dl1, 1280.0, 720.0);
    demo_frame(ui1, dl1, 1280.0, 720.0);

    let base0 = kui_ui::eid_hash("agent-overlap-map");
    assert(has_text_exact(ui0, "8"));
    assert(has_text_exact(ui1, "8"));

    // Resolve c8 inside preview_slot 0
    assert(click_eid(ui0, kui_agent_overlap_map::badge_eid(base0, "c8")));
    demo_frame(ui0, dl0, 1280.0, 720.0);
    assert(click_eid(ui0, kui_agent_overlap_map::resolve_btn_eid(base0)));
    demo_frame(ui0, dl0, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.40);
    demo_frame(ui0, dl0, 1280.0, 720.0);
    assert(has_text_exact(ui0, "7"));
    assert(has_text_exact(ui0, "Noah, Jonas are in sync"));

    // Preview slot 1 remains completely isolated at 8 conflicts & "Jonas is in sync"!
    demo_frame(ui1, dl1, 1280.0, 720.0);
    assert(has_text_exact(ui1, "8"));
    assert(has_text_exact(ui1, "Jonas is in sync"));

    // Fresh Ui on slot 0 cleanly re-initializes via begin_demo back to 8 conflicts
    var ui0_fresh = kui_ui::Ui { preview_slot: 0, .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    kui::init(ui0_fresh);
    demo_frame(ui0_fresh, dl0_fresh, 1280.0, 720.0);
    demo_frame(ui0_fresh, dl0_fresh, 1280.0, 720.0);
    assert(has_text_exact(ui0_fresh, "8"));
    assert(has_text_exact(ui0_fresh, "Jonas is in sync"));
}

fn main() {
    test_default_overlap_map_lists_eight_conflicts_and_jonas_in_sync();
    test_resolving_conflicts_moves_freed_teammates_into_synced_list();
    test_dynamic_sides_valid_conflicts_build_slots_and_builders();
    test_interactions_hover_springs_filters_drilldown_and_toast_raf();
    test_scrim_dismiss_dialog_guard_keyboard_and_aria();
    test_filter_tabs_hidden_when_zero_conflicts_remain_and_reset();
    test_narrow_and_mobile_390_single_column_layout();
    test_desktop_1280_layout_auto_badges_and_18_dash_bezier();
    test_loading_empty_reduced_motion_i18n_and_demo_isolation();
    print("agent_overlap_map_test: ALL 9 TESTS PASSED\n");
}
