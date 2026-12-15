// Comprehensive parity tests for KUI Pro `command-menu` (CommandMenu):
//   1. Direct ports of all 3 Rust unit tests (`command_menu.rs:1487-1544`):
//      - 16 default items, "linear" -> 2 entries (create-issue + AI fallback), unmatched -> "ask"
//      - case-insensitive `split_highlight_segments` preserving spaces cleanly
//      - `move_selection`, `jump_section` (0->5), `jump_edge(true)` (->15), `run_suggestion_shortcut(2)` -> "open-pr"
//   2. Restored keywords, dynamic custom groups (>4 groups / >16 items), dynamic "suggestions" lookup for Cmd+1..5
//   3. Full public API (`CommandVisual`, `CommandItem`, `CommandGroup`, `CommandMenu` builders/getters, typed `CommandMenuEvent`)
//   4. Native K keyboard navigation ("Up", "Down", "Return", "Tab", Shift+"Tab", "Home", "End", "Escape", Cmd+1..5, Cmd+K)
//   5. Live `kui::input_line` typing, caret/selection, clear button, same-frame Escape clear & second Escape `Closed`
//   6. Pointer hover, tactile press, click, Google Calendar real artwork, gradient AI Spark tile (regular & fallback),
//      case-insensitive Return/Enter keycaps
//   7. Motion (`pro_pill_indicator`, `CmdRowTactile` 0.11s & 0.14s exec_flash incl. fallback row, `pro_check_draw`,
//      `pro_view_transition`, `pro_swap_label`, phased loading shimmer) + reduced motion
//   8. Loading/Empty states, Desktop 1280 & Mobile 390 & boxed compact (<480) layout, Light/ZH i18n, and `demo(ui)` isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.command_menu;

fn cm_frame(
    m: kui_command_menu::CommandMenu&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = m.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn cm_boxed_frame(
    m: kui_command_menu::CommandMenu&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = m.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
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
    let el = kui_command_menu::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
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

fn has_svg_containing(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let node = ui.nodes[idx];
        if node.payload == kui_ui::NodePayloadKind.Svg && node.data_len > 0 {
            let frag = ui.node_str(node.data_offset, node.data_len);
            if find(frag, needle) >= 0 { return true; }
        }
        idx += 1;
    }
    false
}

fn mouse_down_eid(ui: kui_ui::Ui&, eid: u64) -> bool {
    let b = ui.bounds_of(eid);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: c.x, y: c.y, button: 1, clicks: 1, .. }, "");
    true
}

fn mouse_up_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

// 1. Direct port of Rust unit test 1: `filtering_matches_labels_hints_and_appends_ai_fallback`
//    + verification of all restored EN & ZH keywords
fn test_rust_unit_filtering_and_keywords() {
    let groups_en = kui_command_menu::default_command_groups(false);
    assert(groups_en.len == 4);
    let all_en = kui_command_menu::filter_command_entries(groups_en, "", false);
    assert(all_en.len == 16);

    let linear = kui_command_menu::filter_command_entries(groups_en, "linear", false);
    assert(linear.len == 2); // Create an issue + Ask assistant fallback
    assert(linear[0].item.id == "create-issue");
    assert(!linear[0].is_fallback);
    assert(linear[1].item.id == "ask");
    assert(linear[1].is_fallback);
    assert(linear[1].item.hint == "“linear”");

    let unmatched = kui_command_menu::filter_command_entries(groups_en, "summarize Q3 board deck", false);
    assert(unmatched.len == 1);
    assert(unmatched[0].item.id == "ask");
    assert(unmatched[0].is_fallback);
    assert(unmatched[0].item.label == "Ask assistant");
    assert(unmatched[0].item.hint == "“summarize Q3 board deck”");

    // Verify ALL restored English keywords: "code", "file", "mode"
    let kw_code = kui_command_menu::filter_command_entries(groups_en, "code", false);
    assert(kw_code.len == 2 && kw_code[0].item.id == "open-pr");

    let kw_file = kui_command_menu::filter_command_entries(groups_en, "file", false);
    var found_new_doc = false;
    var fi: i64 = 0;
    while fi < kw_file.len {
        if kw_file[fi].item.id == "new-doc" { found_new_doc = true; }
        fi += 1;
    }
    assert(found_new_doc);

    let kw_mode = kui_command_menu::filter_command_entries(groups_en, "mode", false);
    assert(kw_mode.len == 2 && kw_mode[0].item.id == "toggle-theme");

    // Verify ZH default catalog (16 items) + restored ZH keywords ("draft", "teammate", "access", "charts", "code")
    let groups_zh = kui_command_menu::default_command_groups(true);
    assert(groups_zh.len == 4);
    let all_zh = kui_command_menu::filter_command_entries(groups_zh, "", true);
    assert(all_zh.len == 16);

    let zh_draft = kui_command_menu::filter_command_entries(groups_zh, "draft", true);
    assert(zh_draft.len == 2 && zh_draft[0].item.id == "new-doc");

    let zh_teammate = kui_command_menu::filter_command_entries(groups_zh, "teammate", true);
    assert(zh_teammate.len == 2 && zh_teammate[0].item.id == "invite-member");

    let zh_access = kui_command_menu::filter_command_entries(groups_zh, "access", true);
    assert(zh_access.len == 2 && zh_access[0].item.id == "invite-member");

    let zh_charts = kui_command_menu::filter_command_entries(groups_zh, "charts", true);
    assert(zh_charts.len == 2 && zh_charts[0].item.id == "go-analytics");

    let zh_code = kui_command_menu::filter_command_entries(groups_zh, "code", true);
    assert(zh_code.len == 2 && zh_code[0].item.id == "open-pr");

    let zh_unmatched = kui_command_menu::filter_command_entries(groups_zh, "总结本周进展", true);
    assert(zh_unmatched.len == 1 && zh_unmatched[0].item.id == "ask");
    assert(zh_unmatched[0].item.label == "询问 AI 助手");
    assert(zh_unmatched[0].group_label == "智能助手");
}

// 2. Direct port of Rust unit test 2: `highlight_segmentation_is_case_insensitive_and_exact`
fn test_rust_unit_highlight_segmentation() {
    let segs = kui_command_menu::split_highlight_segments("Open pull request", "PULL");
    assert(segs.len == 3);
    assert(segs[0].text == "Open " && !segs[0].highlighted);
    assert(segs[1].text == "pull" && segs[1].highlighted);
    assert(segs[2].text == " request" && !segs[2].highlighted);

    // Repeated non-overlapping matches & leading/trailing spaces preserved
    let multi = kui_command_menu::split_highlight_segments("aba aba", "AB");
    assert(multi.len == 4);
    assert(multi[0].text == "ab" && multi[0].highlighted);
    assert(multi[1].text == "a " && !multi[1].highlighted);
    assert(multi[2].text == "ab" && multi[2].highlighted);
    assert(multi[3].text == "a" && !multi[3].highlighted);

    // Empty / whitespace-only query returns single unhighlighted segment
    let empty_q = kui_command_menu::split_highlight_segments("Write an email", "   ");
    assert(empty_q.len == 1 && empty_q[0].text == "Write an email" && !empty_q[0].highlighted);

    // Unicode case folding (Latin-1 accented)
    let uni = kui_command_menu::split_highlight_segments("Résumé Café", "CAFÉ");
    assert(uni.len == 2);
    assert(uni[0].text == "Résumé " && !uni[0].highlighted);
    assert(uni[1].text == "Café" && uni[1].highlighted);
}

// 3. Direct port of Rust unit test 3: `navigation_section_jump_and_shortcut_execution`
//    + dynamic custom groups (>4 groups, >16 items) & dynamic "suggestions" shortcut lookup
fn test_rust_unit_navigation_section_jump_and_shortcuts() {
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var menu = kui_command_menu::new("cm-test");
    assert(menu.active_index() == 0);
    menu.move_selection(1);
    assert(menu.active_index() == 1);
    menu.jump_section(false);
    assert(menu.active_index() == 5); // Share group first item
    menu.jump_edge(true);
    assert(menu.active_index() == 15);
    assert(menu.run_suggestion_shortcut(2));
    let ran_id, ran_lbl, has_ran = menu.last_executed();
    assert(has_ran && ran_id == "open-pr");
    assert(ran_lbl == "Open pull request · GitHub");

    // Verify backwards section jump & Euclidean wrap-around
    menu.jump_edge(false);
    assert(menu.active_index() == 0);
    menu.move_selection(-1);
    assert(menu.active_index() == 15);
    menu.jump_section(true);
    assert(menu.active_index() == 7); // General group first item

    // Verify typed CommandMenuEvent payloads
    let evs = menu.events();
    assert(evs.len >= 5);
    let has_run_ev = match evs[3] {
        Run ev => ev.id == "open-pr" && ev.label == "Open pull request" && ev.query == "",
        _ => false,
    };
    assert(has_run_ev);

    // Dynamic custom groups: 6 groups, 20 items, with "suggestions" at group index 3 (NOT index 0!)
    let g_a_items: kui_command_menu::CommandItem[3] = [
        kui_command_menu::command_item_new("a1", "Alpha One", kui::ProIcon.Code),
        kui_command_menu::command_item_new("a2", "Alpha Two", kui::ProIcon.Code),
        kui_command_menu::command_item_new("a3", "Alpha Three", kui::ProIcon.Code),
    ];
    let g_b_items: kui_command_menu::CommandItem[3] = [
        kui_command_menu::command_item_new("b1", "Beta One", kui::ProIcon.Bolt),
        kui_command_menu::command_item_new("b2", "Beta Two", kui::ProIcon.Bolt),
        kui_command_menu::command_item_new("b3", "Beta Three", kui::ProIcon.Bolt),
    ];
    let g_c_items: kui_command_menu::CommandItem[3] = [
        kui_command_menu::command_item_new("c1", "Gamma One", kui::ProIcon.Folder),
        kui_command_menu::command_item_new("c2", "Gamma Two", kui::ProIcon.Folder),
        kui_command_menu::command_item_new("c3", "Gamma Three", kui::ProIcon.Folder),
    ];
    let g_sug_items: kui_command_menu::CommandItem[5] = [
        kui_command_menu::command_item_app("sug-0", "Deploy prod", "github").with_hint("Prod"),
        kui_command_menu::command_item_app("sug-1", "Inspect trace", "linear").with_hint("Trace"),
        kui_command_menu::command_item_app("sug-2", "Ping on-call", "slack").with_hint("#ops"),
        kui_command_menu::command_item_new("sug-3", "Ask AI helper", kui::ProIcon.Sparkles)
            .with_visual(kui_command_menu::CommandVisual.AiSpark),
        kui_command_menu::command_item_new("sug-4", "Open docs", kui::ProIcon.Globe)
            .with_visual(kui_command_menu::CommandVisual.HelpCircle),
    ];
    let g_e_items: kui_command_menu::CommandItem[3] = [
        kui_command_menu::command_item_new("e1", "Echo One", kui::ProIcon.Bell),
        kui_command_menu::command_item_new("e2", "Echo Two", kui::ProIcon.Bell),
        kui_command_menu::command_item_new("e3", "Echo Three", kui::ProIcon.Bell),
    ];
    let g_f_items: kui_command_menu::CommandItem[3] = [
        kui_command_menu::command_item_new("f1", "Foxtrot One", kui::ProIcon.Star),
        kui_command_menu::command_item_new("f2", "Foxtrot Two", kui::ProIcon.Star),
        kui_command_menu::command_item_new("f3", "Foxtrot Three", kui::ProIcon.Star),
    ];
    let six_groups: kui_command_menu::CommandGroup[6] = [
        kui_command_menu::command_group_new("alpha", "Alpha", g_a_items),
        kui_command_menu::command_group_new("beta", "Beta", g_b_items),
        kui_command_menu::command_group_new("gamma", "Gamma", g_c_items),
        kui_command_menu::command_group_new("suggestions", "Suggestions", g_sug_items),
        kui_command_menu::command_group_new("echo", "Echo", g_e_items),
        kui_command_menu::command_group_new("foxtrot", "Foxtrot", g_f_items),
    ];

    var dyn_menu = kui_command_menu::new("cm-dyn")
        .with_groups(six_groups)
        .with_placeholder("Find across 20 commands…")
        .with_selected(2);
    assert(dyn_menu.visible_entries().len == 20);
    assert(dyn_menu.active_index() == 2);

    // Cmd+3 (slot 2) MUST pick "sug-2" from the "suggestions" group at index 3, NOT items[2] ("a3")!
    assert(dyn_menu.run_suggestion_shortcut(2));
    let did, dlbl, dok = dyn_menu.last_executed();
    assert(dok && did == "sug-2");
    assert(dlbl == "Ping on-call · #ops");
    assert(dyn_menu.active_index() == 11); // 3 + 3 + 3 + 2

    // Without a "suggestions" group, run_suggestion_shortcut falls back to the first group
    let no_sug_groups: kui_command_menu::CommandGroup[2] = [
        kui_command_menu::command_group_new("alpha", "Alpha", g_a_items),
        kui_command_menu::command_group_new("beta", "Beta", g_b_items),
    ];
    var fb_menu = kui_command_menu::new("cm-nosug").with_groups(no_sug_groups);
    assert(fb_menu.run_suggestion_shortcut(1));
    let fid, _, fok = fb_menu.last_executed();
    assert(fok && fid == "a2");
    assert(!fb_menu.run_suggestion_shortcut(4)); // Out of bounds for 3-item first group
}

// 4. Native K Keyboard Navigation ("Up", "Down", "Return", "Tab", Shift+"Tab", "Home", "End", "Escape", Cmd+1..5, Cmd+K)
fn test_native_keyboard_navigation_and_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var menu = kui_command_menu::new("cm-kbd").with_auto_focus(true);
    let base = kui_ui::eid_hash("cm-kbd");
    let ed_id = kui_command_menu::search_editor_eid(base);

    // First frame auto-focuses search input
    cm_frame(menu, ui, dl);
    assert(ui.is_focused(ed_id));
    assert(menu.active_index() == 0);

    // Native "Down" moves 0 -> 1
    kui_ui::press_key(ui, "Down");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 1);

    // Native "Up" moves 1 -> 0 -> wraps to 15
    kui_ui::press_key(ui, "Up");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 0);
    kui_ui::press_key(ui, "Up");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 15);

    // Native "Home" (focused with empty query) jumps to 0
    kui_ui::press_key(ui, "Home");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 0);

    // Native "Tab" jumps section 0 -> 5 (Share) and keeps search editor focused!
    kui_ui::press_key(ui, "Tab");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 5);
    assert(ui.is_focused(ed_id));

    // Native Shift+"Tab" jumps backwards 5 -> 0
    kui_ui::press_key(ui, "Tab", true);
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 0);
    assert(ui.is_focused(ed_id));

    // Native "End" (focused with empty query) jumps to 15
    kui_ui::press_key(ui, "End");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 15);

    // Native "Return" runs active row (go-help) on SAME frame and updates footer immediately!
    menu.clear_events();
    kui_ui::press_key(ui, "Return");
    cm_frame(menu, ui, dl);
    let rid, rlbl, rok = menu.last_executed();
    assert(rok && rid == "go-help" && rlbl == "Help & shortcuts");
    assert(kui_ui::drawlist_has_text(dl, "Ran Help & shortcuts"));
    assert(menu.events().len == 1);
    let ran_ev_ok = match menu.events()[0] { Run ev => ev.id == "go-help", _ => false };
    assert(ran_ev_ok);

    // Unfocused Home/End works EVEN WHEN query is non-empty!
    menu.set_query("e");
    ui.clear_focus();
    cm_frame(menu, ui, dl);
    let filtered_n = menu.visible_entries().len;
    assert(filtered_n > 3);
    assert(menu.active_index() == 0);

    kui_ui::press_key(ui, "End");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == filtered_n - 1);

    kui_ui::press_key(ui, "Home");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 0);

    // Cmd+K refocuses search editor
    assert(!ui.is_focused(ed_id));
    kui_ui::press_key(ui, "k", false, false, true);
    cm_frame(menu, ui, dl);
    assert(ui.is_focused(ed_id));

    // Cmd+3 runs 3rd suggestion ("open-pr") and shows confirmation on SAME frame
    kui_ui::press_key(ui, "3", false, false, true);
    cm_frame(menu, ui, dl);
    let cid, _, cok = menu.last_executed();
    assert(cok && cid == "open-pr");
    assert(kui_ui::drawlist_has_text(dl, "Ran Open pull request · GitHub"));
}

// 5. Live `kui::input_line` Typing, Caret/Selection, Same-Frame Escape Clear & Second Escape `Closed`
fn test_input_line_typing_escape_and_clear_button() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var menu = kui_command_menu::new("cm-edit");
    let base = kui_ui::eid_hash("cm-edit");
    let ed_id = kui_command_menu::search_editor_eid(base);
    let srow_id = kui_command_menu::search_row_eid(base);
    let clr_id = kui_command_menu::clear_btn_eid(base);

    cm_frame(menu, ui, dl);
    assert(!has_node_eid(ui, clr_id));
    let ed_idx = find_node_idx(ui, ed_id);
    assert(ed_idx >= 0 && ui.nodes[ed_idx].style.role == kgpui::Role.SearchInput);

    // Click search row -> focuses search editor
    assert(kui_ui::click_eid(ui, srow_id));
    cm_frame(menu, ui, dl);
    assert(ui.is_focused(ed_id));

    // Type "linear" -> SAME frame filters to 2 rows, shows Clear button, emits QueryChanged("linear")
    menu.clear_events();
    kui_ui::type_text(ui, "linear");
    cm_frame(menu, ui, dl);
    assert(menu.query() == "linear");
    assert(menu.editor.cursor == 6);
    assert(has_node_eid(ui, clr_id));
    assert(has_node_eid(ui, kui_command_menu::row_eid(base, 0, "create-issue")));
    assert(has_node_eid(ui, kui_command_menu::row_eid(base, 1, "ask")));
    assert(!has_node_eid(ui, kui_command_menu::row_eid(base, 0, "write-email")));
    assert(menu.events().len == 1);
    let qc_ok = match menu.events()[0] { QueryChanged ev => ev.query == "linear", _ => false };
    assert(qc_ok);

    // Real input_line caret movement (Left/Home/End) & select_all (Cmd+A) while focused with non-empty query
    kui_ui::press_key(ui, "Left");
    cm_frame(menu, ui, dl);
    assert(menu.editor.cursor == 5);
    kui_ui::press_key(ui, "Home");
    cm_frame(menu, ui, dl);
    assert(menu.editor.cursor == 0);
    kui_ui::press_key(ui, "End");
    cm_frame(menu, ui, dl);
    assert(menu.editor.cursor == 6);
    kui_ui::press_key(ui, "a", false, false, true);
    cm_frame(menu, ui, dl);
    assert(menu.editor.select_all);

    // First "Escape" clears query BEFORE filtering/rendering (ZERO 1-frame stale render!)
    menu.clear_events();
    kui_ui::press_key(ui, "Escape");
    cm_frame(menu, ui, dl);
    assert(menu.query() == "");
    assert(!has_node_eid(ui, clr_id));
    assert(has_node_eid(ui, kui_command_menu::row_eid(base, 0, "write-email")));
    assert(has_node_eid(ui, kui_command_menu::row_eid(base, 15, "go-help")));
    assert(menu.events().len == 1);
    let esc1_ok = match menu.events()[0] { QueryChanged ev => ev.query == "", _ => false };
    assert(esc1_ok);

    // Second "Escape" (query already empty) emits `Closed`
    menu.clear_events();
    kui_ui::press_key(ui, "Escape");
    cm_frame(menu, ui, dl);
    assert(menu.events().len == 1);
    let esc2_ok = match menu.events()[0] { Closed => true, _ => false };
    assert(esc2_ok);

    // Type unmatched query, press Return -> executes AI fallback "ask" on SAME frame
    ui.set_focus(ed_id, false);
    kui_ui::type_text(ui, "draft release notes");
    cm_frame(menu, ui, dl);
    assert(has_node_eid(ui, kui_command_menu::row_eid(base, 0, "ask")));
    kui_ui::press_key(ui, "Return");
    cm_frame(menu, ui, dl);
    let aid, albl, aok = menu.last_executed();
    assert(aok && aid == "ask");
    assert(albl == "Ask assistant: “draft release notes”");
    assert(kui_ui::drawlist_has_text(dl, "Ran Ask assistant: “draft release notes”"));

    // Click Clear button -> clears query on SAME frame & restores all 16 items
    assert(kui_ui::click_eid(ui, clr_id));
    cm_frame(menu, ui, dl);
    assert(menu.query() == "");
    assert(!has_node_eid(ui, clr_id));
    assert(has_node_eid(ui, kui_command_menu::row_eid(base, 0, "write-email")));
}

// 6. Visual & Pointer Parity: Google Calendar full-color artwork, gradient AI Spark tile,
//    case-insensitive Return/Enter keycap, pointer hover & click
fn test_visual_and_pointer_parity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // 6a. Default menu renders real Google Calendar full-color SVG ("#1A73E8", "#EA4335", "#FBBC04")
    var menu = kui_command_menu::new("cm-vis");
    let base = kui_ui::eid_hash("cm-vis");
    cm_frame(menu, ui, dl);
    cm_frame(menu, ui, dl);
    assert(has_svg_containing(ui, "#1A73E8"));
    assert(has_svg_containing(ui, "#EA4335"));
    assert(has_svg_containing(ui, "#34A853"));
    assert(has_svg_containing(ui, "#FBBC04"));

    // Pointer hover moves active index on MouseMove; click executes on SAME frame
    let row2 = kui_command_menu::row_eid(base, 2, "open-pr");
    assert(kui_ui::hover_eid(ui, row2));
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 2);

    assert(kui_ui::click_eid(ui, row2));
    cm_frame(menu, ui, dl);
    let rid, _, rok = menu.last_executed();
    assert(rok && rid == "open-pr");
    assert(kui_ui::drawlist_has_text(dl, "Ran Open pull request · GitHub"));

    // 6b. Non-fallback CommandVisual.AiSpark wrapped in rounded(5) logo_tile with gradient canvas
    //     + case-insensitive "ENTER" / "Return" keycaps render return arrow SVG (not literal text)
    let k_upper: const u8[:][2] = ["ENTER", "Return"];
    let custom_items: kui_command_menu::CommandItem[1] = [
        kui_command_menu::command_item_new("ai-gen", "Generate summary", kui::ProIcon.Sparkles)
            .with_visual(kui_command_menu::CommandVisual.AiSpark)
            .with_keys(k_upper),
    ];
    let custom_groups: kui_command_menu::CommandGroup[1] = [
        kui_command_menu::command_group_new("ai", "AI Tools", custom_items),
    ];
    var ai_menu = kui_command_menu::new("cm-ai-vis").with_groups(custom_groups);
    cm_frame(ai_menu, ui, dl);

    // Neither "ENTER" nor "Return" should appear as raw text (both converted to return-arrow SVG)
    assert(!kui_ui::drawlist_has_text(dl, "ENTER"));
    assert(!kui_ui::drawlist_has_text(dl, "Return"));
    // Gradient AI Spark emits CustomTris with multiple distinct interpolated vertex colors
    var has_spark_canvas = false;
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        let nd = ui.nodes[ni];
        if nd.payload == kui_ui::NodePayloadKind.CustomTris && nd.tri_count > 6 {
            // Parent tile must be 20x20 rounded(5) with border_1
            let p_idx = nd.parent;
            if p_idx >= 0 {
                let pst = ui.nodes[p_idx].style;
                if abs(pst.corners.top_left - 5.0) < 0.1 && pst.border_widths.top >= 0.9 {
                    has_spark_canvas = true;
                }
            }
        }
        ni += 1;
    }
    assert(has_spark_canvas);
}

// 7. Motion Primitives (`pro_pill_indicator`, `CmdRowTactile` 0.11s & 0.14s exec_flash incl. fallback AI row,
//    `pro_check_draw`, `pro_view_transition`, `pro_swap_label`, loading shimmer) + Reduced Motion
fn test_motion_primitives_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var menu = kui_command_menu::new("cm-mot");
    let base = kui_ui::eid_hash("cm-mot");
    let surface = kui_command_menu::rows_surface_eid(base);

    // Frame 1 & 2 settle bounds and initialize pro_pill_indicator
    cm_frame(menu, ui, dl);
    kui_ui::advance_test_clock(0.02);
    cm_frame(menu, ui, dl);

    // 7a. Gliding pro_pill_indicator animates vertically on Tab (row 0 -> row 5)
    let pill_y_id = kui_ui::eid_child(surface, "pill-y");
    let y0, _ = ui.state_of(pill_y_id).primary_slide.value(false);

    kui_ui::press_key(ui, "Tab");
    cm_frame(menu, ui, dl);
    assert(menu.active_index() == 5);

    kui_ui::advance_test_clock(0.08);
    cm_frame(menu, ui, dl);
    assert(ui.needs_redraw);
    let y_mid, y_moving = ui.state_of(pill_y_id).primary_slide.value(false);
    assert(y_moving);
    assert(y_mid > y0 + 5.0);

    kui_ui::advance_test_clock(0.95);
    cm_frame(menu, ui, dl);
    let y_end, y_still = ui.state_of(pill_y_id).primary_slide.value(false);
    assert(!y_still);
    assert(y_end > y_mid);

    // 7b. Mouse-down tactile depression on row 1 (0.11s Slide::snappy -> top > 0 & px > 8)
    let row1 = kui_command_menu::row_eid(base, 1, "create-issue");
    assert(mouse_down_eid(ui, row1));
    cm_frame(menu, ui, dl);
    kui_ui::advance_test_clock(0.05);
    cm_frame(menu, ui, dl);
    let r1_idx = find_node_idx(ui, row1);
    assert(r1_idx >= 0);
    let p1_idx = ui.nodes[r1_idx].first_child as i64;
    assert(p1_idx >= 0);
    assert(ui.nodes[p1_idx].style.inset_top > 0.15);
    assert(ui.nodes[p1_idx].style.padding.left > 8.2);

    // Release mouse away -> returns to rest
    mouse_up_at(ui, 2.0, 2.0);
    cm_frame(menu, ui, dl);
    kui_ui::advance_test_clock(0.35);
    cm_frame(menu, ui, dl);
    let r1_rest = find_node_idx(ui, row1);
    assert(r1_rest >= 0);
    let p1_rest = ui.nodes[r1_rest].first_child as i64;
    assert(p1_rest >= 0 && ui.nodes[p1_rest].style.inset_top < 0.05);

    // 7c. Execute fallback AI row -> 0.14s tactile exec_flash works ON FALLBACK ROW + footer check draw & transition!
    menu.set_query("audit latency");
    cm_frame(menu, ui, dl);
    let ask_row = kui_command_menu::row_eid(base, 0, "ask");
    kui_ui::press_key(ui, "Return");
    cm_frame(menu, ui, dl);
    assert(ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Ran Ask assistant: “audit latency”"));

    kui_ui::advance_test_clock(0.05);
    cm_frame(menu, ui, dl);
    let ask_r_idx = find_node_idx(ui, ask_row);
    assert(ask_r_idx >= 0);
    let ask_p_idx = ui.nodes[ask_r_idx].first_child as i64;
    assert(ask_p_idx >= 0 && ui.nodes[ask_p_idx].style.inset_top > 0.15);

    // At t=+0.15s (> 0.14s exec_flash window), release spring starts; 0.25s later it settles completely
    kui_ui::advance_test_clock(0.10);
    cm_frame(menu, ui, dl);
    kui_ui::advance_test_clock(0.25);
    cm_frame(menu, ui, dl);
    let ask_r_settled = find_node_idx(ui, ask_row);
    assert(ask_r_settled >= 0);
    let ask_p_settled = ui.nodes[ask_r_settled].first_child as i64;
    assert(ask_p_settled >= 0 && ui.nodes[ask_p_settled].style.inset_top < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "Ran Ask assistant: “audit latency”"));

    // After 2.6s (> 2.5s window), footer reverts to idle keyboard tip
    kui_ui::advance_test_clock(2.60);
    cm_frame(menu, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "to jump between sections"));

    // 7d. Loading phased shimmer requests RAF when !rm, stops RAF under both ui.reduced_motion & kui::disabled_motion()
    var load_m = kui_command_menu::new("cm-load-mot").with_loading(true);
    cm_frame(load_m, ui, dl);
    assert(ui.needs_redraw);
    let lroot = find_node_idx(ui, kui_ui::eid_hash("cm-load-mot"));
    assert(lroot >= 0 && ui.nodes[lroot].style.busy);

    kui::theme_global_mut().reduced_motion = true;
    cm_frame(load_m, ui, dl);
    cm_frame(load_m, ui, dl);
    assert(!ui.needs_redraw);
    kui::theme_global_mut().reduced_motion = false;

    ui.reduced_motion = true;
    cm_frame(load_m, ui, dl);
    cm_frame(load_m, ui, dl);
    assert(!ui.needs_redraw);

    // 7e. Reduced motion snaps pill immediately with zero animation
    kui_ui::press_key(ui, "Escape"); // clear query
    cm_frame(menu, ui, dl);
    cm_frame(menu, ui, dl);
    kui_ui::press_key(ui, "Tab");
    cm_frame(menu, ui, dl);
    let _, still_rm = ui.state_of(pill_y_id).primary_slide.value(true);
    assert(!still_rm);
}

// 8. Modes (Empty), Responsive Layout (Desktop 1280, Mobile 390, Boxed Compact < 480),
//    Light/ZH i18n, and `demo(ui)` Preview-Slot Session Isolation
fn test_responsive_layout_empty_i18n_and_demo_isolation() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    // 8a. Empty state
    var empty_m = kui_command_menu::new("cm-empty").with_empty(true);
    cm_frame(empty_m, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No commands registered"));
    assert(!has_node_eid(ui, kui_command_menu::search_editor_eid(kui_ui::eid_hash("cm-empty"))));

    // 8b. Desktop 1280x760: card width == 600, zero outer padding, list_area height <= 360, footer/hints/keycaps shown
    var desk_m = kui_command_menu::new("cm-resp");
    let base = kui_ui::eid_hash("cm-resp");
    cm_frame(desk_m, ui, dl, 1280.0, 760.0);
    cm_frame(desk_m, ui, dl, 1280.0, 760.0);
    let root_b = ui.bounds_of(base);
    let card_b = ui.bounds_of(kui_command_menu::card_eid(base));
    let scroll_b = ui.bounds_of(kui_command_menu::scroll_eid(base));
    assert(abs(card_b.size.width - 600.0) < 1.5);
    assert(abs(root_b.size.height - card_b.size.height) < 1.5); // NO extra outer vertical padding!
    assert(scroll_b.size.height <= 360.5 && scroll_b.size.height > 300.0);
    assert(kui_ui::drawlist_has_text(dl, "Gmail"));
    assert(kui_ui::drawlist_has_text(dl, "to jump between sections"));
    assert(kui_ui::drawlist_has_text(dl, "to open"));
    assert(has_node_eid(ui, kui_command_menu::footer_eid(base)));

    // 8c. Mobile 390x844: fits within 390px without overflow, compact mode hides hints/keycaps/idle footer
    cm_frame(desk_m, ui, dl, 390.0, 844.0);
    cm_frame(desk_m, ui, dl, 390.0, 844.0);
    let mob_card = ui.bounds_of(kui_command_menu::card_eid(base));
    assert(mob_card.size.width <= 390.5 && mob_card.size.width > 300.0);
    assert(mob_card.origin.x >= 0.0 && mob_card.origin.x + mob_card.size.width <= 390.5);
    assert(!kui_ui::drawlist_has_text(dl, "Gmail"));
    assert(!kui_ui::drawlist_has_text(dl, "to open"));
    assert(!has_node_eid(ui, kui_command_menu::footer_eid(base)));

    // Executing a command on Mobile reveals footer (`!compact || has_last_ran`)!
    kui_ui::press_key(ui, "Return");
    cm_frame(desk_m, ui, dl, 390.0, 844.0);
    assert(has_node_eid(ui, kui_command_menu::footer_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Ran Write an email · Gmail"));

    // 8d. Boxed 420px container inside 1280px viewport triggers compact mode via measured own bounds!
    var boxed_m = kui_command_menu::new("cm-boxed");
    let bbase = kui_ui::eid_hash("cm-boxed");
    cm_boxed_frame(boxed_m, ui, dl, 420.0, 1280.0, 760.0);
    cm_boxed_frame(boxed_m, ui, dl, 420.0, 1280.0, 760.0);
    assert(boxed_m.measured_width < 480.0);
    assert(!has_node_eid(ui, kui_command_menu::footer_eid(bbase)));
    assert(!kui_ui::drawlist_has_text(dl, "Gmail"));

    // 8e. Dark mode + Light mode + Chinese i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    cm_frame(desk_m, ui, dl, 1280.0, 760.0);
    assert(ui.dark_mode);

    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    var zh_m = kui_command_menu::new("cm-zh");
    cm_frame(zh_m, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "输入命令或搜索…"));
    assert(kui_ui::drawlist_has_text(dl, "快捷建议"));
    assert(kui_ui::drawlist_has_text(dl, "撰写邮件"));
    assert(kui_ui::drawlist_has_text(dl, "跨分组跳转"));
    assert(kui_ui::drawlist_has_text(dl, "随时唤起"));
    kui_ui::press_key(ui, "Return");
    cm_frame(zh_m, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "已执行 撰写邮件 · Gmail"));
    kui::reset_theme();

    // 8f. Session-isolated demo(ui) across preview_slots with unique per-slot editor IDs + fresh replay reset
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

    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);

    let ed_slot0 = kui_command_menu::search_editor_eid(kui_ui::eid_hash("command-menu"));
    let ed_slot1 = kui_command_menu::search_editor_eid(kui_ui::eid_hash("command-menu-1"));
    assert(ed_slot0 != ed_slot1);
    assert(has_node_eid(ui_a, ed_slot0));
    assert(has_node_eid(ui_b, ed_slot1));

    // Type "linear" in slot 0 and run it
    ui_a.set_focus(ed_slot0, false);
    kui_ui::type_text(ui_a, "linear");
    demo_frame(ui_a, dl_a);
    kui_ui::press_key(ui_a, "Return");
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Ran Create an issue · Linear"));

    // Slot 1 MUST remain completely unaffected (empty query, all default items, idle footer)
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "Write an email"));
    assert(kui_ui::drawlist_has_text(dl_b, "to jump between sections"));
    assert(!kui_ui::drawlist_has_text(dl_b, "Ran Create an issue"));

    // Fresh Ui on slot 0 MUST reset via begin_demo (zero leaked query/execution state from ui_a!)
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Write an email"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "to jump between sections"));
    assert(!kui_ui::drawlist_has_text(dl_fresh, "Ran Create an issue"));
}
