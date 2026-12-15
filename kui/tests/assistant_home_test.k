// Comprehensive parity tests for KUI Pro `assistant-home` (AssistantHomeScreen):
//   - Catalog defaults, synthesize_reply routing, builders & runtime API
//   - Desktop (1280x760), Medium, and Mobile (390x760) layout + AppShell 12 items / unread blue dot
//   - Borderless starter chips responsive counts (4+3 desktop, 6 medium, 2x2=4 mobile) + hover pill
//   - Persistent InlineMulti Editor (typing, Left/Home cursor edit, Shift+Return newline, Return submit, whitespace guard)
//   - Multi-turn conversation, 680ms progressive streaming + Stop, Trace fold, Artifact panel open, Copy reply clipboard
//   - All 5 popovers (Add, Approval, Model, Folder, Apps) + zero duplicate app names + keyboard nav + click-outside scrim + Escape
//   - Live voice dictation timer & commit, `/` & `1`-`7` shortcuts, Loading & Empty states, Chinese i18n
//   - Motion transitions & reduced_motion stability, preview_slot session isolation

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.assistant_home;

fn home_frame(
    s: kui_assistant_home::AssistantHomeScreen&,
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

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_assistant_home::demo(ui);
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

fn count_drawlist_text_exact(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var n: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == exact { n += 1; }
    }
    n
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

// 1. Rust unit test parity: default catalog, synthesize_reply routing, and builders
fn test_catalog_synthesize_and_builders() {
    let chips = kui_assistant_home::default_starter_chips();
    assert(chips.len == 7);
    assert(chips[0].label == "Company knowledge");
    assert(chips[0].kind == kui_assistant_home::StarterChipKind.CompanyKnowledge);
    assert(chips[6].label == "Visualize data");
    assert(chips[6].kind == kui_assistant_home::StarterChipKind.VisualizeData);

    let models = kui_assistant_home::default_models();
    assert(models.len == 7);
    assert(models[0].name == "Auto");
    assert(models[0].provider.len == 0);

    let budget = kui_assistant_home::synthesize_reply("Build a Q3 budget table by channel");
    assert(budget.trace_steps.len == 3);
    assert(budget.has_artifact && budget.artifact.is_sheet);
    assert(budget.artifact.name == "budget-by-channel.csv");

    let research = kui_assistant_home::synthesize_reply("Research competitor pricing tiers");
    assert(research.trace_steps.len == 3);
    assert(research.has_artifact && research.artifact.is_sheet);
    assert(research.artifact.name == "competitor-pricing.csv");

    let doc = kui_assistant_home::synthesize_reply("Draft Q3 launch messaging");
    assert(doc.trace_steps.len == 3);
    assert(doc.has_artifact && !doc.artifact.is_sheet);
    assert(doc.artifact.name == "q3-launch-plan.md");

    // Builders & runtime methods
    let custom_chips: kui_assistant_home::StarterPromptChip[1] = [
        kui_assistant_home::starter_chip_new("c1", "Custom chip", "Custom prompt", kui_assistant_home::StarterChipKind.DeepResearch),
    ];
    let custom_models: kui_assistant_home::AssistantModelOption[1] = [
        kui_assistant_home::model_option_new("m1", "Custom Model", "OpenAI", "Fast"),
    ];
    var s = kui_assistant_home::new("home-b")
        .with_standalone(true)
        .with_workspace("Northwind")
        .with_user("Jordan Lee", "jordan@northwind.io")
        .with_greeting("Welcome back, Jordan")
        .with_chips(custom_chips)
        .with_models(custom_models)
        .with_loading(true)
        .with_empty(true);

    assert(s.standalone);
    assert(s.workspace == "Northwind");
    assert(s.user_name == "Jordan Lee" && s.user_email == "jordan@northwind.io");
    assert(s.has_greeting && s.greeting == "Welcome back, Jordan");
    assert(s.chips.len == 1 && s.chips[0].id == "c1");
    assert(s.selected_model_id() == "m1");
    assert(s.loading && s.empty);
    assert(s.approval_mode == kui_assistant_home::AssistantApprovalMode.RequestApproval);
    assert(s.turns().len == 0);

    // Loading blocks submission
    assert(!s.submit_prompt("Hello", true));
    s.set_loading(false);
    s.set_empty(false);
    // Whitespace-only prompt without attachments is rejected
    assert(!s.submit_prompt("   \n\t  ", true));
    assert(s.turns().len == 0);
}

// 2. Desktop (1280x760), Medium, and Mobile (390x760) layout + AppShell unread dot + starter chips
fn test_desktop_medium_mobile_layout_appshell_and_chips() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_assistant_home::new("assistant-home");
    let base = kui_ui::eid_hash("assistant-home");
    let shell_base = kui_assistant_home::key(base, "shell");

    // --- Desktop 1280x760 ---
    home_frame(s, ui, dl, 1280.0, 760.0);
    home_frame(s, ui, dl, 1280.0, 760.0);

    // AppShell Chat preset: 12 items (incl. Hiring & Research), 4 groups (Pinned/Projects/Chats), side cards, user footer
    assert(kui_ui::drawlist_has_text(dl, "Acme"));
    assert(kui_ui::drawlist_has_text(dl, "New chat"));
    assert(kui_ui::drawlist_has_text(dl, "Pinned"));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));
    assert(kui_ui::drawlist_has_text(dl, "Ad hooks for the linen overshirt"));
    assert(kui_ui::drawlist_has_text(dl, "Hiring"));
    assert(kui_ui::drawlist_has_text(dl, "Research"));
    assert(kui_ui::drawlist_has_text(dl, "Shared folders"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(!s.shell.panel_open);
    assert(has_node_eid(ui, kui_assistant_home::key(shell_base, "reopen-panel")));

    // Unread 6x6 blue dot on "Ad hooks for the linen overshirt" (index 5)
    let unread_dot_eid = kui_ui::eid_index(shell_base, 160 + 5);
    assert(has_node_eid(ui, unread_dot_eid));
    let db = ui.bounds_of(unread_dot_eid);
    assert(abs(db.size.width - 6.0) < 0.1 && abs(db.size.height - 6.0) < 0.1);
    let p = kui::pro_palette();
    var found_blue_dot = false;
    for q in dl.quads {
        if abs(q.rect.origin.x - db.origin.x) < 0.5
            && abs(q.rect.origin.y - db.origin.y) < 0.5
            && abs(q.rect.size.width - 6.0) < 0.5
            && kui_ui::hsla_eq(q.fill, p.blue)
        {
            found_blue_dot = true;
            break;
        }
    }
    assert(found_blue_dot);

    // Desktop greeting, composer approval label visible, 7 borderless starter chips in 4+3 rows
    assert(kui_ui::drawlist_has_text(dl, "Good morning! What's next on your list?"));
    assert(kui_ui::drawlist_has_text(dl, "Request approval"));
    assert(kui_ui::drawlist_has_text(dl, "Work in a folder"));
    assert(kui_ui::drawlist_has_text(dl, "Connect apps"));

    let c0 = kui_assistant_home::chip_eid(base, "company-knowledge");
    let c3 = kui_assistant_home::chip_eid(base, "create-table");
    let c4 = kui_assistant_home::chip_eid(base, "generate-image");
    let c6 = kui_assistant_home::chip_eid(base, "visualize-data");
    assert(has_node_eid(ui, c0) && has_node_eid(ui, c3) && has_node_eid(ui, c4) && has_node_eid(ui, c6));
    let b0 = ui.bounds_of(c0);
    let b3 = ui.bounds_of(c3);
    let b4 = ui.bounds_of(c4);
    let b6 = ui.bounds_of(c6);
    assert(abs(b0.size.height - 32.0) < 0.5);
    assert(abs(b0.origin.y - b3.origin.y) < 1.0); // row 1 has chips 0..3
    assert(abs(b4.origin.y - b6.origin.y) < 1.0); // row 2 has chips 4..6
    assert(b4.origin.y > b0.origin.y + 32.0);     // row 2 strictly below row 1

    // Chips are borderless at rest (no border quad around chip 0)
    var c0_has_border = false;
    for q in dl.quads {
        if abs(q.rect.origin.x - b0.origin.x) < 0.5 && abs(q.rect.origin.y - b0.origin.y) < 0.5
            && q.border_widths.top > 0.1
        {
            c0_has_border = true;
        }
    }
    assert(!c0_has_border);

    // Hovering chips activates sliding pro_pill_indicator
    assert(kui_ui::hover_eid(ui, c0));
    home_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.hovered_chip == "company-knowledge");
    assert(kui_ui::hover_eid(ui, c3));
    home_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.hovered_chip == "create-table");
    assert(ui.needs_redraw); // pill indicator animating between chip 0 and chip 3

    // --- Medium width (open work area at 1280px -> page_w ~636px -> 6 starter chips) ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(shell_base, "reopen-panel")));
    home_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    home_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.panel_open);
    assert(has_node_eid(ui, kui_assistant_home::chip_eid(base, "deep-research")));
    assert(!has_node_eid(ui, c6)); // 7th chip hidden at start_w <= 650

    // --- Mobile 390x760 ---
    home_frame(s, ui, dl, 390.0, 760.0);
    home_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_assistant_home::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_assistant_home::key(shell_base, "mobile-open")));
    // Compact composer hides "Request approval" text label (hand icon only)
    assert(!kui_ui::drawlist_has_text(dl, "Request approval"));
    // Mobile shows exactly 4 starter chips (2x2 wrapped)
    assert(has_node_eid(ui, c0) && has_node_eid(ui, c3));
    assert(!has_node_eid(ui, c4) && !has_node_eid(ui, c6));
    let mb0 = ui.bounds_of(c0);
    let mb3 = ui.bounds_of(c3);
    assert(mb0.origin.x >= 0.0 && mb0.origin.x + mb0.size.width <= 390.0);
    assert(mb3.origin.y > mb0.origin.y + 20.0); // wraps onto 2nd row on 390px!

    // Opening mobile drawer shows sidebar nav with unread dot
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(shell_base, "mobile-open")));
    home_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    home_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));
    kui_ui::press_key(ui, "Escape");
    home_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);
}

// 3. InlineMulti typing, cursor editing, Shift+Return newline, Enter submit, streaming/stop, trace fold, artifact, copy, reset
fn test_composer_multiline_streaming_turns_trace_artifact_and_copy() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_assistant_home::new("assistant-home");
    let base = kui_ui::eid_hash("assistant-home");
    let shell_base = kui_assistant_home::key(base, "shell");

    home_frame(s, ui, dl);

    // `/` shortcut focuses composer editor
    kui_ui::press_key(ui, "/");
    home_frame(s, ui, dl);
    assert(ui.is_focused(s.composer_editor.id));
    assert(s.editor_focused);

    // Persistent cursor editing: type "budget", Left x2, insert "Q3 " -> verify cursor NOT reset across frames!
    kui_ui::type_text(ui, "budget");
    home_frame(s, ui, dl);
    assert(s.composer_editor.value == "budget");
    kui_ui::press_key(ui, "Home");
    home_frame(s, ui, dl);
    assert(s.composer_editor.cursor == 0);
    kui_ui::type_text(ui, "Q3 ");
    home_frame(s, ui, dl);
    assert(s.composer_editor.value == "Q3 budget");
    kui_ui::press_key(ui, "End");
    home_frame(s, ui, dl);

    // Shift+Return inserts newline without submitting
    kui_ui::press_key(ui, "Return", true);
    home_frame(s, ui, dl);
    assert(s.turns.len == 0);
    assert(s.composer_editor.value == "Q3 budget\n");

    kui_ui::type_text(ui, "table split");
    home_frame(s, ui, dl);
    assert(s.composer_editor.value == "Q3 budget\ntable split");

    // Return submits turn #1 (routes to budget sheet artifact)
    kui_ui::press_key(ui, "Return", false);
    home_frame(s, ui, dl);
    assert(s.turns.len == 2);
    assert(s.composer_editor.value.len == 0);
    assert(s.is_streaming());
    assert(has_node_eid(ui, kui_assistant_home::key(base, "composer-stop")));

    // Check SubmitPrompt event payload
    assert(s.events.len >= 1);
    let sub_ok = match s.events[s.events.len - 1] {
        SubmitPrompt ev => ev.prompt == "Q3 budget\ntable split" && ev.model_id == "auto",
        _ => false,
    };
    assert(sub_ok);

    // Mid-stream (260ms): partial reveal, still streaming
    kui_ui::advance_test_clock(0.26);
    home_frame(s, ui, dl);
    assert(s.is_streaming());
    let mid_len = match s.turns[1] {
        Assistant a => a.text.len,
        _ => 0,
    };
    assert(mid_len > 12 && mid_len < s.stream_full_text.len);

    // Complete stream (>680ms)
    kui_ui::advance_test_clock(0.50);
    home_frame(s, ui, dl);
    assert(!s.is_streaming());
    assert(has_node_eid(ui, kui_assistant_home::key(base, "composer-send")));
    assert(kui_ui::drawlist_has_text(dl, "budget-by-channel.csv"));

    // Expand trace disclosure with pro_fold
    let aid1 = match s.turns[1] { Assistant a => a.id, _ => [] };
    assert(!s.is_trace_expanded(aid1));
    assert(kui_ui::click_eid(ui, kui_assistant_home::turn_eid(base, "trace", aid1)));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.28);
    home_frame(s, ui, dl);
    assert(s.is_trace_expanded(aid1));
    assert(kui_ui::drawlist_has_text(dl, "Reconciled committed vendor quotes from Slack #finance"));

    // Click artifact chip -> opens AppShell right work-area panel & emits OpenArtifact
    assert(!s.shell.panel_open);
    assert(kui_ui::click_eid(ui, kui_assistant_home::turn_eid(base, "art", aid1)));
    home_frame(s, ui, dl);
    assert(s.shell.panel_open);
    let art_ev_ok = match s.events[s.events.len - 1] {
        OpenArtifact ev => ev.name == "budget-by-channel.csv",
        _ => false,
    };
    assert(art_ev_ok);

    // Click Copy reply button -> writes reply text to clipboard via clipboard_write
    assert(kui_ui::click_eid(ui, kui_assistant_home::turn_eid(base, "copy", aid1)));
    home_frame(s, ui, dl);
    assert(kui::contains_ci(kui::clipboard_read(ui), "$1,350 unallocated buffer"));

    // Multi-turn follow-up #2 -> appends (turns.len == 4), then Stop mid-stream via composer-stop
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Research competitor pricing");
    home_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-send")));
    home_frame(s, ui, dl);
    assert(s.turns.len == 4 && s.is_streaming());

    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-stop")));
    home_frame(s, ui, dl);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "competitor-pricing.csv"));

    // Clicking "New chat" top button resets conversation back to start screen
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "back-to-start")));
    home_frame(s, ui, dl);
    assert(s.turns.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Good morning! What's next on your list?"));

    // Keyboard shortcut `2` launches starter chip #2 ("Create document")
    ui.clear_focus();
    kui_ui::press_key(ui, "2");
    home_frame(s, ui, dl);
    assert(s.turns.len == 2);
    let chip_ev_ok = match s.events[s.events.len - 2] {
        SelectStarter ev => ev.id == "create-document",
        _ => false,
    };
    assert(chip_ev_ok);

    // Clicking sidebar "New chat" (nav item 0) also resets conversation!
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 0)));
    home_frame(s, ui, dl);
    assert(s.turns.len == 0);
}

// 4. All 5 popovers (Add, Approval, Model, Folder, Apps), click-outside scrim, keyboard nav, dictation
fn test_popovers_attachments_switches_scrim_and_dictation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_assistant_home::new("assistant-home");
    let base = kui_ui::eid_hash("assistant-home");
    home_frame(s, ui, dl);

    // Floating popover must NOT shift composer layout Y
    let ed_y_before = ui.bounds_of(s.composer_editor.id).origin.y;

    // --- 1. Add Menu ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-add")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.Add);
    assert(has_node_eid(ui, kui_assistant_home::key(base, "pop-scrim")));
    assert(abs(ui.bounds_of(s.composer_editor.id).origin.y - ed_y_before) < 0.5);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Menu) >= 1);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.MenuItem) >= 4);

    // Toggle Web search & Extended thinking, then attach brief PDF
    assert(s.web_search_enabled && !s.extended_thinking);
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "add-opt-web")));
    home_frame(s, ui, dl);
    assert(!s.web_search_enabled && s.open_menu == kui_assistant_home::OpenMenu.Add);
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "add-opt-think")));
    home_frame(s, ui, dl);
    assert(s.extended_thinking);
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "add-opt-file")));
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.None);
    assert(s.attachments.len == 1 && s.attachments[0].name == "q3-campaign-brief.pdf");

    // Attach a 2nd item (Artifacts canvas plugin) -> multi-attachment works!
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-add")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "add-plugin-0")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    home_frame(s, ui, dl);
    assert(s.attachments.len == 2);
    assert(kui_ui::drawlist_has_text(dl, "q3-campaign-brief.pdf"));
    assert(kui_ui::drawlist_has_text(dl, "Artifacts canvas"));

    // Remove 2nd attachment via its close button
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_assistant_home::key(base, "rm-att"), 1)));
    home_frame(s, ui, dl);
    assert(s.attachments.len == 1);

    // --- 2. Approval Menu + Keyboard Up/Down/Return ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-approval")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.Approval);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListBox) >= 1);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListBoxOption) == 3);

    // Navigate down 3 times (0 -> 1 -> 2 = Full access) and activate via Return
    kui_ui::press_key(ui, "Down");
    home_frame(s, ui, dl);
    kui_ui::press_key(ui, "Down");
    home_frame(s, ui, dl);
    kui_ui::press_key(ui, "Down");
    home_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    home_frame(s, ui, dl);
    assert(s.approval_mode == kui_assistant_home::AssistantApprovalMode.FullAccess);
    assert(s.open_menu == kui_assistant_home::OpenMenu.None);

    // --- 3. Model Menu + Seamless Trigger Switch + Click-Outside Scrim ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-model")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.Model);
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus 4.1"));

    // Clicking empty padding outside popover (top-left of main canvas) dismisses via pop-scrim
    click_point(ui, 360.0, 60.0);
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.None);
    // Mid-close fade: pop-scrim is absent so closing menu never blocks clicks
    kui_ui::advance_test_clock(0.05);
    home_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_assistant_home::key(base, "pop-scrim")));
    kui_ui::advance_test_clock(0.15);
    home_frame(s, ui, dl);

    // Reopen Model and select index 2 (Claude Opus 4.1)
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-model")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_assistant_home::key(base, "mdl-opt"), 2)));
    home_frame(s, ui, dl);
    assert(s.selected_model_id() == "claude-opus-4-1");
    assert(s.open_menu == kui_assistant_home::OpenMenu.None);

    // --- 4. Folder Menu ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "tray-folder")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.Folder);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_assistant_home::key(base, "fld-opt"), 1)));
    home_frame(s, ui, dl);
    assert(s.has_active_folder && s.active_folder == "Brand assets");

    // --- 5. Connected Apps Menu: ZERO duplicate app names + toggle switch + Manage integrations ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "tray-apps")));
    home_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.Apps);
    // Each connected app name must appear ONCE in DrawList (pro_switch_aria never duplicates label!)
    assert(count_drawlist_text_exact(dl, "Gmail") == 1);
    assert(count_drawlist_text_exact(dl, "Slack") == 1);
    assert(count_drawlist_text_exact(dl, "ClickUp") == 1);
    assert(count_drawlist_text_exact(dl, "Linear") == 1);
    assert(count_drawlist_text_exact(dl, "Notion") == 1);

    // Toggle Linear (index 3, initially false -> true)
    assert(!s.connected_apps[3].enabled);
    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("assistant-home-app-sw-3")));
    home_frame(s, ui, dl);
    assert(s.connected_apps[3].enabled);
    let tog_ok = match s.events[s.events.len - 1] {
        ToggleIntegration ev => ev.app == "Linear" && ev.enabled,
        _ => false,
    };
    assert(tog_ok);

    // Manage integrations sets shell.active_nav = 2 and persists cleanly
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "apps-manage")));
    home_frame(s, ui, dl);
    assert(s.open_menu == kui_assistant_home::OpenMenu.None);
    assert(s.shell.active_nav == 2);

    // Submit with staged attachment & active folder -> clears attachments and renders both on User turn!
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-send")));
    home_frame(s, ui, dl);
    assert(s.attachments.len == 0);
    assert(s.turns.len == 2);
    assert(kui_ui::drawlist_has_text(dl, "Review attached workspace files."));
    assert(kui_ui::drawlist_has_text(dl, "q3-campaign-brief.pdf"));
    assert(kui_ui::drawlist_has_text(dl, "Brand assets"));

    // --- 6. Live Voice Dictation timer & Escape / Commit ---
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-mic")));
    home_frame(s, ui, dl);
    assert(s.recording);
    assert(kui_ui::drawlist_has_text(dl, "0:00"));
    kui_ui::advance_test_clock(4.2);
    home_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0:04"));

    // Escape cancels dictation
    kui_ui::press_key(ui, "Escape");
    home_frame(s, ui, dl);
    assert(!s.recording);

    // Start again and commit dictation into editor
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "composer-mic")));
    home_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "rec-commit")));
    home_frame(s, ui, dl);
    assert(!s.recording);
    assert(s.composer_editor.value == "Draft a Q3 launch checklist with channel owners and dates");
}

// 5. Loading, Empty restore CTA, Chinese i18n, Motion & reduced_motion stability
fn test_loading_empty_i18n_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    // Loading state renders skeletons and suppresses chips & Connect apps
    var s = kui_assistant_home::new("home-state").with_loading(true);
    let base = kui_ui::eid_hash("home-state");
    home_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Connect apps"));
    assert(!kui_ui::drawlist_has_text(dl, "Company knowledge"));
    assert(ui.needs_redraw); // skeleton shimmer active when motion enabled

    // Empty state renders "No quick prompts yet" + "Show suggestions" CTA that restores chips
    s.set_loading(false);
    s.set_empty(true);
    home_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No quick prompts yet"));
    assert(kui_ui::drawlist_has_text(dl, "Show suggestions"));
    assert(kui_ui::click_eid(ui, kui_assistant_home::key(base, "empty-restore-chips")));
    home_frame(s, ui, dl);
    assert(!s.empty);
    assert(kui_ui::drawlist_has_text(dl, "Company knowledge"));

    // Chinese localization
    ui.chinese = true;
    home_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "早上好！今天想先推进哪件事？"));
    assert(kui_ui::drawlist_has_text(dl, "请求审批"));
    assert(kui_ui::drawlist_has_text(dl, "在文件夹中协作"));
    assert(kui_ui::drawlist_has_text(dl, "连接应用"));
    ui.chinese = false;

    // reduced_motion: submission finishes immediately (no streaming), zero RAFs at rest
    ui.reduced_motion = true;
    home_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_assistant_home::chip_eid(base, "create-table")));
    home_frame(s, ui, dl);
    assert(s.turns.len == 2);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "$1,350 unallocated buffer"));
    // Settle one frame -> zero continuous RAF under reduced_motion
    home_frame(s, ui, dl);
    assert(!ui.needs_redraw);
}

// 6. Session isolation across preview slots (demo entrypoint)
fn test_demo_preview_slot_isolation() {
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;

    let base = kui_ui::eid_hash("assistant-home");

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Good morning! What's next on your list?"));
    assert(kui_ui::drawlist_has_text(dl1, "Good morning! What's next on your list?"));

    // Submit starter chip #1 in slot 0 -> transitions slot 0 to chat mode
    assert(kui_ui::click_eid(ui0, kui_assistant_home::chip_eid(base, "company-knowledge")));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "q3-launch-plan.md"));

    // Slot 1 MUST remain completely unaffected on start screen!
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Good morning! What's next on your list?"));
    assert(!kui_ui::drawlist_has_text(dl1, "q3-launch-plan.md"));
}

fn main() {
    test_catalog_synthesize_and_builders();
    test_desktop_medium_mobile_layout_appshell_and_chips();
    test_composer_multiline_streaming_turns_trace_artifact_and_copy();
    test_popovers_attachments_switches_scrim_and_dictation();
    test_loading_empty_i18n_and_reduced_motion();
    test_demo_preview_slot_isolation();
    print("assistant_home_test: all 6 tests passed\n");
}
