// Comprehensive parity test suite for `agent-chat-rail` (`AgentChatRailScreen`).
// Covers all 3 upstream Rust unit tests, 3-pane desktop geometry + column resizers,
// responsive <820px mobile drawers & <960px panel folding, animated motion & reduced motion,
// real Editor composer/search/formula editing, 9-row interactive spreadsheet (sort/bold/undo/redo/insert/clear),
// popovers/shortcuts/clipboard/toast, localization, and session-isolated demos.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_chat_rail;

fn rail_frame(
    s: kui_agent_chat_rail::AgentChatRailScreen&,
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

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_chat_rail::demo(ui);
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

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn drag_between(ui: kui_ui::Ui&, x0: f32, y0: f32, x1: f32, y1: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x0, y: y0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x0, y: y0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x1, y: y1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x1, y: y1, button: 1, clicks: 1, .. }, "");
}

fn dblclick_eid(ui: kui_ui::Ui&, id: u64) -> bool {
    let b = ui.bounds_of(id);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: c.x, y: c.y, button: 1, clicks: 2, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: c.x, y: c.y, button: 1, clicks: 2, .. }, "");
    true
}

// 1. Upstream Rust Unit Test #1: project_switcher_scopes_visible_chats_and_switches_threads
fn test_project_switcher_scopes_visible_chats_and_switches_threads() {
    var s = kui_agent_chat_rail::new("test-rail-projects");

    // Default: All projects lists all 9 chats, with "best-fabric" active and 4 default turns.
    assert(s.project_filter() == kui_agent_chat_rail::ProjectFilter.All);
    assert(s.visible_threads().len == 9);
    assert(s.active_thread_id() == "best-fabric");
    assert(s.messages().len == 4);

    // Filtering to Summer collection shows only its 3 project threads and emits SelectProject + Navigate.
    s.select_project(kui_agent_chat_rail::ProjectFilter.SummerCollection);
    assert(s.project_filter() == kui_agent_chat_rail::ProjectFilter.SummerCollection);
    assert(s.visible_threads().len == 3);
    let evs1 = s.take_events();
    assert(evs1.len == 2);
    let got_sel_proj = match evs1[0] {
        SelectProject sp => sp.filter == kui_agent_chat_rail::ProjectFilter.SummerCollection,
        _ => false,
    };
    assert(got_sel_proj);

    // Selecting another thread loads its 2-turn conversation with tool trace & sources.md artifact chip.
    s.select_thread("colour-names");
    assert(s.active_thread_id() == "colour-names");
    assert(s.messages().len == 2);
    assert(s.messages()[1].role == kui_agent_chat_rail::AgentChatRailRole.Assistant);
    assert(s.messages()[1].has_tool_summary && s.messages()[1].tools.len == 2);
    assert(s.messages()[1].artifacts.len == 1 && s.messages()[1].artifacts[0].name == "sources.md");
    let evs2 = s.take_events();
    assert(evs2.len == 2);
    let got_sel_thread = match evs2[0] {
        SelectThread st => st.thread_id == "colour-names",
        _ => false,
    };
    assert(got_sel_thread);
}

// 2. Upstream Rust Unit Test #2 + extended spreadsheet coverage (9 rows, bold on row 4, insert, clear, formula edit)
fn test_sheet_default_cell_sorting_and_undo_preserve_header_row() {
    var s = kui_agent_chat_rail::new("test-rail-sheet");

    // 9 rows total (1 header + 4 data + 4 blank) and default selected cell A2 -> "Linen".
    assert(s.sheet_rows.len == 9);
    let cell_ref, val = s.selected_sheet_cell();
    assert(cell_ref == "A2");
    assert(val == "Linen");

    // Sorting descending by column A moves Linen-cotton 55/45 above Linen while keeping row 1 ("Fabric") pinned.
    s.sort_sheet(false);
    assert(s.sheet_rows[0].cells[0] == "Fabric");
    let _, after_sort = s.selected_sheet_cell();
    assert(after_sort == "Linen-cotton 55/45");
    // Blanks stay at rows 5..8
    assert(s.sheet_rows[5].cells[0].len == 0 && s.sheet_rows[8].cells[0].len == 0);

    // Undo restores "Linen" at A2, and Redo re-applies the sort.
    assert(s.sheet_undo());
    let _, after_undo = s.selected_sheet_cell();
    assert(after_undo == "Linen");
    assert(s.sheet_redo());
    let _, after_redo = s.selected_sheet_cell();
    assert(after_redo == "Linen-cotton 55/45");
    assert(!s.sheet_redo());

    // Dynamic sort on column B ("Weight (gsm)") ascending puts "110–130" (Cotton poplin) at row 1.
    s.selected_col = 1;
    s.sort_sheet(true);
    assert(s.sheet_rows[0].cells[1] == "Weight (gsm)");
    assert(s.sheet_rows[1].cells[0] == "Cotton poplin");
    assert(s.sheet_rows[1].cells[1] == "110–130");

    // Bold toggle on row 4 ("Cotton seersucker") does NOT wrap onto header row 0!
    s.selected_row = 4;
    s.selected_col = 0;
    assert(s.cell_is_bold(0, 0));
    assert(!s.cell_is_bold(4, 0));
    s.toggle_cell_bold();
    assert(s.cell_is_bold(4, 0));
    assert(s.cell_is_bold(0, 0));
    assert(s.sheet_undo());
    assert(!s.cell_is_bold(4, 0));

    // Insert row above & clear cell + undo
    let before_rows = s.sheet_rows.len;
    s.selected_row = 2;
    s.sheet_insert_row();
    assert(s.sheet_rows.len == before_rows + 1);
    assert(s.sheet_rows[2].cells[0].len == 0);
    assert(s.sheet_undo());
    assert(s.sheet_rows.len == before_rows);

    s.selected_row = 1;
    s.selected_col = 0;
    let prev_v = s.sheet_rows[1].cells[0];
    s.sheet_clear_cell();
    assert(s.sheet_rows[1].cells[0].len == 0);
    assert(s.sheet_undo());
    assert(s.sheet_rows[1].cells[0] == prev_v);
}

// 3. Upstream Rust Unit Test #3: loading_wins_over_empty_and_submission_waits_appropriately + builders
fn test_loading_wins_over_empty_and_submission_waits_appropriately() {
    var s = kui_agent_chat_rail::new("test-rail-states")
        .with_loading(true)
        .with_empty(true)
        .with_workspace("Acme")
        .with_user("Jordan Lee")
        .with_model("GPT-5");

    assert(s.workspace == "Acme");
    assert(s.user_name == "Jordan Lee");
    assert(s.active_model == "GPT-5");

    // Loading takes precedence over empty; sending waits under both states.
    assert(s.is_loading());
    assert(!s.is_empty());
    assert(!s.submit_prompt("Compare linen weave weights"));

    s.set_loading(false);
    assert(s.is_empty());
    assert(s.visible_threads().len == 0);
    assert(!s.submit_prompt("Compare linen weave weights"));

    // Exiting empty state enables prompt submission, feedback toggles, and artifact tab closing.
    s.set_empty(false);
    let before = s.messages().len;
    assert(s.submit_prompt("Compare linen weave weights"));
    assert(s.messages().len == before + 2);
    let last_msg = s.messages()[s.messages().len - 1];
    assert(last_msg.role == kui_agent_chat_rail::AgentChatRailRole.Assistant);
    assert(last_msg.has_tool_summary && last_msg.tools.len == 2 && last_msg.artifacts.len == 1);

    s.toggle_feedback(last_msg.id, kui_agent_chat_rail::AgentChatRailFeedback.Down);
    assert(s.messages()[s.messages().len - 1].feedback == kui_agent_chat_rail::AgentChatRailFeedback.Down);
    s.toggle_feedback(last_msg.id, kui_agent_chat_rail::AgentChatRailFeedback.Down);
    assert(s.messages()[s.messages().len - 1].feedback == kui_agent_chat_rail::AgentChatRailFeedback.None);

    // Closing both default artifact tabs folds the panel and restores FabricCsv.
    s.close_artifact_tab(1);
    assert(s.panel_open && s.artifact_tabs.len == 1);
    s.close_artifact_tab(0);
    assert(!s.panel_open && s.artifact_tabs.len == 1);

    // Standalone builder renders only main column without outer rail.
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var solo = kui_agent_chat_rail::new("solo-rail").with_standalone(true);
    let sbase = kui_ui::eid_hash("solo-rail");
    rail_frame(solo, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(sbase, "icon-rail")));
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(sbase, "art-panel-card")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(sbase, "main-col")));
}

// 4. Desktop 3-pane layout geometry (52px rail + 226px chat col + center + 318px spreadsheet) & drag resizers
fn test_desktop_three_pane_geometry_and_drag_resizers() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_rail::new("desk-rail");
    let base = kui_ui::eid_hash("desk-rail");

    rail_frame(s, ui, dl, 1280.0, 760.0);
    rail_frame(s, ui, dl, 1280.0, 760.0);

    // Verify exact 52px icon rail, 226px chat column, and 318px artifacts panel widths.
    let rail_b = ui.bounds_of(kui_agent_chat_rail::key(base, "icon-rail"));
    let chat_b = ui.bounds_of(kui_agent_chat_rail::key(base, "chat-col-wrap"));
    let art_b = ui.bounds_of(kui_agent_chat_rail::key(base, "art-panel-wrap"));
    assert(abs(rail_b.size.width - 52.0) < 0.5);
    assert(abs(chat_b.size.width - 226.0) < 0.5);
    assert(abs(art_b.size.width - 318.0) < 0.5);

    // Verify all core visual elements render: both assistant turns, action bars on turn 1 AND turn 2,
    // formula bar A2 / Linen, 9-row spreadsheet, inset focus outline + 5px handle, and "4 fabrics compared".
    assert(kui_ui::drawlist_has_text(dl, "All projects"));
    assert(kui_ui::drawlist_has_text(dl, "Summer collection"));
    assert(kui_ui::drawlist_has_text(dl, "Ran 3 tools · 3.1s"));
    assert(kui_ui::drawlist_has_text(dl, "Ran 1 tool · 1.2s"));
    assert(kui_ui::drawlist_has_text(dl, "fabric-comparison.csv"));
    assert(kui_ui::drawlist_has_text(dl, "A2"));
    assert(kui_ui::drawlist_has_text(dl, "Linen"));
    assert(kui_ui::drawlist_has_text(dl, "Cotton seersucker"));
    assert(kui_ui::drawlist_has_text(dl, "4 fabrics compared"));

    // Verify action bar exists on BOTH turn 1 (idx 1) and turn 2 (idx 3)
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-copy"), 1)));
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-regen"), 1)));
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-copy"), 3)));
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-up"), 3)));
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-down"), 3)));

    // Verify selected cell A2 has inset 1.5px outline and 5x5px bottom-right fill handle
    let out_b = ui.bounds_of(kui_agent_chat_rail::key(base, "sh-sel-outline"));
    let hdl_b = ui.bounds_of(kui_agent_chat_rail::key(base, "sh-sel-handle"));
    assert(out_b.size.width > 80.0 && out_b.size.height > 20.0);
    assert(abs(hdl_b.size.width - 5.0) < 0.2 && abs(hdl_b.size.height - 5.0) < 0.2);

    // Drag-resize chat column (+40px -> 266px) then double-click to reset to 226px.
    let chat_res_id = kui_agent_chat_rail::key(base, "resizer-chat-col");
    let cr_c = kui_ui::center(ui.bounds_of(chat_res_id));
    drag_between(ui, cr_c.x, cr_c.y, cr_c.x + 40.0, cr_c.y);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(abs(s.chat_col_width - 266.0) < 1.0);
    assert(dblclick_eid(ui, chat_res_id));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(abs(s.chat_col_width - 226.0) < 0.5);

    // Drag-resize artifacts panel (drag left -50px -> +50px wider = 368px) then double-click resets to 318px.
    let art_res_id = kui_agent_chat_rail::key(base, "resizer-artifacts");
    let ar_c = kui_ui::center(ui.bounds_of(art_res_id));
    drag_between(ui, ar_c.x, ar_c.y, ar_c.x - 50.0, ar_c.y);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(abs(s.panel_width - 368.0) < 1.0);
    assert(dblclick_eid(ui, art_res_id));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(abs(s.panel_width - 318.0) < 0.5);
}

// 5. Responsive <820px mobile drawers, <960px panel hide, slide transitions & reduced motion
fn test_mobile_drawers_medium_breakpoint_and_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_rail::new("mob-rail");
    let base = kui_ui::eid_hash("mob-rail");

    // Medium (880px): 820 <= 880 < 960 -> inline icon rail & chat col shown, inline artifacts panel hidden behind top-right btn.
    rail_frame(s, ui, dl, 880.0, 760.0);
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "icon-rail")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "chat-col-wrap")));
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "art-panel-wrap")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "open-artifacts-btn")));

    // Mobile (390x760 < 820px): hides inline rail, chat col, AND artifacts panel behind top-left & top-right buttons!
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "icon-rail")));
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "chat-col-wrap")));
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "art-panel-wrap")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "open-drawer-btn")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "open-artifacts-btn")));
    // Compact composer hides "Request approval" text label (matches Rust mobile baseline).
    assert(!kui_ui::drawlist_has_text(dl, "Request approval"));

    // Open mobile left drawer and verify slide-in animation (mid-transition x < 0 -> settled x == 0).
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "open-drawer-btn")));
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(s.mobile_drawer_open);
    kui_ui::advance_test_clock(0.06);
    rail_frame(s, ui, dl, 390.0, 760.0);
    let mid_x = ui.bounds_of(kui_agent_chat_rail::key(base, "mobile-drawer-body")).origin.x;
    assert(mid_x < -1.0);
    kui_ui::advance_test_clock(0.30);
    rail_frame(s, ui, dl, 390.0, 760.0);
    let end_x = ui.bounds_of(kui_agent_chat_rail::key(base, "mobile-drawer-body")).origin.x;
    assert(abs(end_x) < 1.0);
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "m-icon-rail")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "m-chat-col")));
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "mobile-drawer-scrim")));

    // Clicking scrim closes mobile left drawer; mid-close scrim is non-interactive while body slides out, then unmounts.
    click_point(ui, 370.0, 400.0);
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.mobile_drawer_open);
    kui_ui::advance_test_clock(0.06);
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "mobile-drawer-scrim")));
    kui_ui::advance_test_clock(0.45);
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "mobile-drawer-body")));

    // Open mobile right artifacts drawer via top-right toggle button and verify spreadsheet renders inside!
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "open-artifacts-btn")));
    rail_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(s.mobile_artifacts_open);
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "mobile-artifacts-body")));
    assert(kui_ui::drawlist_has_text(dl, "fabric-comparison.csv"));

    // Escape closes mobile artifacts drawer.
    kui_ui::press_key(ui, "Escape");
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.mobile_artifacts_open);

    // Reduced-motion mode: opening mobile drawer snaps immediately to x == 0 with zero intermediate frames!
    ui.reduced_motion = true;
    kui_ui::advance_test_clock(0.30);
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "open-drawer-btn")));
    rail_frame(s, ui, dl, 390.0, 760.0);
    assert(s.mobile_drawer_open);
    assert(abs(ui.bounds_of(kui_agent_chat_rail::key(base, "mobile-drawer-body")).origin.x) < 0.5);
}

// 6. Full UI interactions: rail switch, thread select, tool fold, composer multiline + attachments + popovers + voice + send,
//    spreadsheet click/edit/sort/bold/undo, sources checklist, NewTab, Copy/clipboard/toast, and ⌘K search!
fn test_full_interactive_flows_composer_sheet_and_search() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_rail::new("act-rail");
    let base = kui_ui::eid_hash("act-rail");

    rail_frame(s, ui, dl, 1280.0, 760.0);
    rail_frame(s, ui, dl, 1280.0, 760.0);

    // A. Rail section switching + re-click collapses chat column via spring animation!
    let sec_tasks_id = kui_ui::eid_index(kui_agent_chat_rail::key(base, "rail-sec"), 1);
    assert(kui_ui::click_eid(ui, sec_tasks_id));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.rail_section == kui_agent_chat_rail::RailSection.Tasks);
    assert(!s.chat_col_collapsed);

    // Clicking active section toggles chat_col_collapsed and animates width toward 0.
    assert(kui_ui::click_eid(ui, sec_tasks_id));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.chat_col_collapsed);
    kui_ui::advance_test_clock(0.60);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_rail::key(base, "chat-col-wrap")));

    // Re-expand via top-chrome toggle button.
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "toggle-chat-rail-btn")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.60);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.chat_col_collapsed);
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "chat-col-wrap")));

    // B. Expand collapsible tool trace on turn 1 (`pro_fold`) and verify tool step text renders.
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "tools-head"), 1)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.messages[1].tools_open);
    assert(kui_ui::drawlist_has_text(dl, "Read 4 textile mill specification sheets"));

    // C. Copy button writes real clipboard & triggers pro_timed_toast!
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-copy"), 1)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.copied_msg_id == "rail-a-1");
    assert(find(kui::clipboard_read(ui), "Linen breathes best") >= 0);
    kui_ui::advance_test_clock(0.10);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Copied response"));

    // D. Composer Add popover attaches file, renders chip, Model popover switches to Claude, Approval switches to AutoRun.
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rcmp-plus")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.composer_popover == kui_agent_chat_rail::ComposerPopover.Add);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-add"), 0)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.attachments.len == 1 && s.attachments[0] == "fabric-comparison.csv");

    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rcmp-model")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-mdl"), 1)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_model == "Claude Sonnet 4.5");

    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rcmp-approval")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "r-appr"), 2)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.approval_mode == kui_agent_chat_rail::RailApprovalMode.AutoRun);

    // E. '/' shortcut focuses multiline composer, Shift+Return inserts newline, Cmd+Return submits & clears attachments!
    ui.clear_focus();
    kui_ui::press_key(ui, "/");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(s.composer_editor.id));

    kui_ui::type_text(ui, "Test hemp weave");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return", true); // Shift+Enter newline
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.composer_editor.value == "Test hemp weave\n");
    kui_ui::type_text(ui, "at 190 gsm");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return", false, false, true); // Cmd+Enter submits
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.messages.len == 6);
    assert(s.composer_editor.value.len == 0);
    assert(s.attachments.len == 0);

    // F. Voice dictation waveform -> commit populates composer text.
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rcmp-mic")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.dictating && has_node_eid(ui, kui_agent_chat_rail::key(base, "rvoice-wave")));
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rvoice-commit")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.dictating);
    assert(s.composer_editor.value == "Compare enzyme-washed linen against Japanese seersucker");

    // G. Interactive spreadsheet: click cell B3, edit via formula bar, bold, sort, undo!
    let cell_b3 = kui_ui::eid_index(kui_agent_chat_rail::key(base, "sh-cell"), 2 * 4 + 1);
    assert(kui_ui::click_eid(ui, cell_b3));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_row == 2 && s.selected_col == 1);
    assert(s.formula_editor.value == "160–180");

    // Edit cell B3 in formula bar and press Return
    assert(kui_ui::click_eid(ui, s.formula_editor.id));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::type_text(ui, "!");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.sheet_rows[2].cells[1] == "160–180!");
    // Undo via toolbar button reverts formula edit!
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "sh-undo")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.sheet_rows[2].cells[1] == "160–180");

    // Switch to sources.md tab, toggle checkbox #2, and open NewTab via '+' button.
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "art-tab"), 1)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_artifact_tab == 1);
    assert(kui_ui::drawlist_has_text(dl, "Summer Overshirt Fabric Notes"));
    assert(!s.source_checks[2]);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "src-chk"), 2)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.source_checks[2]);
    assert(has_node_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "src-strike"), 2)));

    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "art-tab-new")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.artifact_tabs.len == 3 && s.active_artifact_tab == 2);
    assert(kui_ui::drawlist_has_text(dl, "Open an artifact"));

    // H. Command Search modal (⌘K): filter "Lisbon", press Return -> switches to "packing-lisbon"!
    ui.clear_focus();
    kui_ui::press_key(ui, "k", false, false, true);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.search_open && ui.is_focused(s.search_editor.id));
    kui_ui::type_text(ui, "Lisbon");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.search_open);
    assert(s.active_thread_id == "packing-lisbon");

    // I. Notifications bell clears unread dot; Account menu closes on item click; New chat clears thread to empty state.
    assert(s.unread_notifications);
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rail-notif")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.notif_open && !s.unread_notifications);

    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rail-account")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.account_menu_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_rail::key(base, "acct-opt"), 0)));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.account_menu_open);

    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "side-new-chat")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.messages.len == 0 && s.active_thread_id == "new-chat");
    assert(kui_ui::drawlist_has_text(dl, "Start a new search chat"));
}

// 7. Localization (zh) & Session-Isolated `demo()` (`previews[16]`)
fn test_localization_and_session_isolated_demo() {
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { chinese: true, preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);

    // Verify English vs Chinese translations
    assert(kui_ui::drawlist_has_text(dl0, "All projects"));
    assert(kui_ui::drawlist_has_text(dl0, "Request approval"));
    assert(kui_ui::drawlist_has_text(dl0, "4 fabrics compared"));

    assert(kui_ui::drawlist_has_text(dl1, "全部项目"));
    assert(kui_ui::drawlist_has_text(dl1, "新建对话"));
    assert(kui_ui::drawlist_has_text(dl1, "请求审批"));
    assert(kui_ui::drawlist_has_text(dl1, "4 种面料对比"));

    // Mutate session 0 (close artifacts panel & select cell C2) and confirm session 1 stays untouched!
    let base = kui_ui::eid_hash("agent-chat-rail");
    assert(kui_ui::click_eid(ui0, kui_agent_chat_rail::key(base, "close-artifacts-btn")));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(!has_node_eid(ui0, kui_agent_chat_rail::key(base, "art-panel-wrap")));

    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(has_node_eid(ui1, kui_agent_chat_rail::key(base, "art-panel-wrap")));
    assert(kui_ui::drawlist_has_text(dl1, "4 种面料对比"));
}

// 8. Keyboard shortcuts (workspace/project menus, sheet arrows, tab cycling/closing), streaming stop, loading & empty renders
fn test_keyboard_navigation_streaming_and_loading_empty_views() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_chat_rail::new("kb-rail");
    let base = kui_ui::eid_hash("kb-rail");
    rail_frame(s, ui, dl, 1280.0, 760.0);

    // Workspace menu keyboard navigation: Down -> Acme, Return selects "Acme"
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rail-ws-btn")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.ws_menu_open);
    kui_ui::press_key(ui, "Down");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.ws_menu_open && s.workspace == "Acme");

    // Project menu keyboard navigation: Down -> SummerCollection, Return selects it
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "proj-switcher")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.project_menu_open);
    kui_ui::press_key(ui, "Down");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.project_menu_open && s.project_filter == kui_agent_chat_rail::ProjectFilter.SummerCollection);

    // Spreadsheet arrow navigation from A2 -> B3
    let a2_id = kui_ui::eid_index(kui_agent_chat_rail::key(base, "sh-cell"), 1 * 4 + 0);
    ui.set_focus(a2_id, true);
    kui_ui::press_key(ui, "Down");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Right");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    let ref_b3, val_b3 = s.selected_sheet_cell();
    assert(ref_b3 == "B3" && val_b3 == "160–180");

    // Artifact tab keyboard Right cycles to SourcesMd, Delete closes it
    let tab0_id = kui_ui::eid_index(kui_agent_chat_rail::key(base, "art-tab"), 0);
    ui.set_focus(tab0_id, true);
    kui_ui::press_key(ui, "Right");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_artifact_tab == 1);
    kui_ui::press_key(ui, "Delete");
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.artifact_tabs.len == 1 && s.active_artifact_tab == 0);

    // Streaming stop button & StopGeneration event
    s.streaming = true;
    let _ = s.take_events();
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_agent_chat_rail::key(base, "rcmp-stop")));
    assert(kui_ui::click_eid(ui, kui_agent_chat_rail::key(base, "rcmp-stop")));
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.streaming);
    let stop_evs = s.take_events();
    let got_stop = if stop_evs.len > 0 {
        match stop_evs[0] { StopGeneration => true, _ => false }
    } else {
        false
    };
    assert(got_stop);

    // Loading & Empty visual renders
    s.set_loading(true);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Linen breathes best"));

    s.set_loading(false);
    s.set_empty(true);
    rail_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No chats yet"));
    assert(kui_ui::drawlist_has_text(dl, "No files yet"));
}

fn main() {
    test_project_switcher_scopes_visible_chats_and_switches_threads();
    test_sheet_default_cell_sorting_and_undo_preserve_header_row();
    test_loading_wins_over_empty_and_submission_waits_appropriately();
    test_desktop_three_pane_geometry_and_drag_resizers();
    test_mobile_drawers_medium_breakpoint_and_motion();
    test_full_interactive_flows_composer_sheet_and_search();
    test_localization_and_session_isolated_demo();
    test_keyboard_navigation_streaming_and_loading_empty_views();
}
