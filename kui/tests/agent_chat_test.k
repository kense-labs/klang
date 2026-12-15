import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_chat;

fn has_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return true; }
    }
    false
}

fn chat_frame(
    s: kui_agent_chat::AgentChatScreen&,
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
    let el = kui_agent_chat::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_rust_unit_parity_channels_angle_loading_and_tabs() {
    kui_ui::set_test_clock(true, 5.0);

    // 1. Mirrors Rust `brief_channels_and_angle_update_ad_count_and_thread`
    var s = kui_agent_chat::new("test-agent-chat");
    assert(s.planned_ad_count() == 6);
    assert(s.selling_angle() == kui_agent_chat::SellingAngle.DesireDriven);
    assert(s.active_model() == "Auto");
    assert(s.is_panel_open());
    assert(!s.is_loading());
    assert(!s.is_empty());

    s.toggle_channel("facebook");
    assert(s.planned_ad_count() == 9);
    assert(s.events.len == 1);
    let ch_ev_ok = match s.events[0] {
        ToggleChannel tc => tc.id == "facebook" && tc.enabled,
        _ => false,
    };
    assert(ch_ev_ok);

    s.select_angle(kui_agent_chat::SellingAngle.SocialProof);
    assert(s.selling_angle() == kui_agent_chat::SellingAngle.SocialProof);
    let msgs = s.messages();
    assert(msgs.len == 2);
    assert(msgs[0].paragraphs[0] == kui_agent_chat::selling_angle_label(kui_agent_chat::SellingAngle.SocialProof));
    let ang_ev_ok = match s.events[1] {
        SelectAngle sa => sa.angle == kui_agent_chat::SellingAngle.SocialProof,
        _ => false,
    };
    assert(ang_ev_ok);

    // 2. Mirrors Rust `loading_blocks_submission_and_closing_last_tab_restores_brief`
    var t = kui_agent_chat::new("test-agent-chat-tabs")
        .with_loading(true)
        .with_empty(true)
        .with_workspace("Northwind")
        .with_user("Sam Rivera", "sam@northwind.io")
        .with_model("GPT-5");
    assert(t.is_loading());
    assert(t.is_empty());
    assert(t.active_model() == "GPT-5");
    assert(!t.submit_prompt("Draft 3 linen Story hooks"));

    t.set_loading(false);
    assert(!t.is_loading());
    assert(t.is_empty());
    assert(t.submit_prompt("Draft 3 linen Story hooks"));
    assert(!t.is_empty());
    assert(t.messages().len == 2);
    assert(t.messages()[0].role == kui_agent_chat::AgentChatRole.User);
    assert(t.messages()[1].role == kui_agent_chat::AgentChatRole.Assistant);
    assert(t.is_streaming());

    let aid = t.messages()[1].id;
    t.toggle_feedback(aid, kui_agent_chat::AgentChatFeedback.Up);
    assert(t.messages()[1].feedback == kui_agent_chat::AgentChatFeedback.Up);
    t.toggle_feedback(aid, kui_agent_chat::AgentChatFeedback.Up);
    assert(t.messages()[1].feedback == kui_agent_chat::AgentChatFeedback.None);

    // Opening an artifact adds a tab; closing all tabs folds panel and restores Brief
    assert(t.work_tabs.len == 1);
    t.open_artifact("brand-guide.md");
    assert(t.work_tabs.len == 2);
    assert(t.active_work_tab == 1);
    t.close_work_tab(1);
    assert(t.work_tabs.len == 1);
    t.close_work_tab(0);
    assert(t.work_tabs.len == 1);
    assert(t.work_tabs[0] == kui_agent_chat::WorkTabSlot.Brief);
    assert(!t.is_panel_open());

    kui_ui::set_test_clock(false);
}

fn test_desktop_and_mobile_layout_and_app_shell_integration() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);

    var s = kui_agent_chat::new("agent-chat");
    let base = kui_ui::eid_hash("agent-chat");
    let shell_base = kui_agent_chat::key(base, "shell");

    // Desktop 1280x760: full AppShell (Inset), sidebar groups, unread dot, chat thread, right inspector
    chat_frame(s, ui, dl, 1280.0, 760.0);
    chat_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Acme"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Pinned"));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Q3 launch messaging"));
    assert(kui_ui::drawlist_has_text(dl, "Ad hooks for the linen overshirt"));
    assert(kui_ui::drawlist_has_text(dl, "Shared folders"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Home"));
    assert(kui_ui::drawlist_has_text(dl, "Generate on-brand creative"));
    assert(kui_ui::drawlist_has_text(dl, "Desire-driven"));
    assert(kui_ui::drawlist_has_text(dl, "Worked for 3m 38s"));
    assert(kui_ui::drawlist_has_text(dl, "Campaign manager"));
    assert(kui_ui::drawlist_has_text(dl, "Orchestrator"));
    assert(kui_ui::drawlist_has_text(dl, "Request approval"));
    assert(kui_ui::drawlist_has_text(dl, "Summer launch"));
    assert(kui_ui::drawlist_has_text(dl, "Linen Overshirt"));
    assert(kui_ui::drawlist_has_text(dl, "Bestseller"));
    assert(kui_ui::drawlist_has_text(dl, "6 ads"));
    assert(kui_ui::drawlist_has_text(dl, "Generate ads"));

    // Unread blue dot on "Ad hooks for the linen overshirt" (index 5 -> eid 160 + 5)
    let unread_b = ui.bounds_of(kui_ui::eid_index(shell_base, 165));
    assert(abs(unread_b.size.width - 6.0) < 0.5 && abs(unread_b.size.height - 6.0) < 0.5);

    // Single work tab hides dynamic tab strip
    assert(ui.bounds_of(kui_agent_chat::key(base, "ptab-pill")).size.width <= 0.1);

    // Desktop right panel is mounted alongside center page (~344px)
    let page_b = ui.bounds_of(kui_agent_chat::key(base, "page"));
    assert(page_b.size.width > 600.0 && page_b.size.width < 700.0);
    let side_b = ui.bounds_of(kui_ui::eid_child(shell_base, "side-pane"));
    assert(abs(side_b.size.width - 272.0) < 2.0);

    // Fold right panel via AppShell fold-panel button -> panel closes smoothly, reopen button appears
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    chat_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    chat_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_panel_open());
    assert(ui.bounds_of(kui_ui::eid_child(shell_base, "reopen-panel")).size.width > 20.0);
    assert(ui.bounds_of(kui_agent_chat::key(base, "page")).size.width > 950.0);

    // Reopen panel via AppShell reopen-panel button
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "reopen-panel")));
    chat_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    chat_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_panel_open());

    // Mobile 390x760: sidebar & right panel hidden, "Home" crumb hidden, approval label hidden, drawer opens cleanly
    chat_frame(s, ui, dl, 390.0, 760.0);
    chat_frame(s, ui, dl, 390.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Home"));
    assert(!kui_ui::drawlist_has_text(dl, "Request approval"));
    assert(!kui_ui::drawlist_has_text(dl, "Summer launch"));
    assert(kui_ui::drawlist_has_text(dl, "Generate on-brand creative"));
    assert(kui_ui::drawlist_has_text(dl, "Orchestrator"));
    let mob_page_b = ui.bounds_of(kui_agent_chat::key(base, "page"));
    assert(mob_page_b.size.width > 360.0 && mob_page_b.size.width <= 390.0);

    // Open mobile sidebar drawer via AppShell hamburger
    let mob_open = kui_ui::eid_child(shell_base, "mobile-open");
    assert(ui.bounds_of(mob_open).size.width > 20.0);
    assert(kui_ui::click_eid(ui, mob_open));
    chat_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Acme"));

    // Close mobile sidebar drawer via Escape
    kui_ui::press_key(ui, "Escape");
    chat_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // Clicking an artifact chip on mobile opens slide-over sheet without crushing chat
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx2(base, "msg-art", 1, 0)));
    chat_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl, 390.0, 760.0);
    assert(s.mobile_sheet_open);
    assert(kui_ui::drawlist_has_text(dl, "Summer Linen — Voice & Palette"));
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "close-mobile-sheet")));
    chat_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.mobile_sheet_open);

    kui_ui::set_test_clock(false);
}

fn test_composer_typing_multiline_streaming_stop_menus_and_dictation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);

    var s = kui_agent_chat::new("agent-chat");
    let base = kui_ui::eid_hash("agent-chat");
    chat_frame(s, ui, dl);

    // 1. Add menu opens above composer with scrim without shifting composer Y
    let comp_y_before = ui.bounds_of(s.composer_editor.id).origin.y;
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-plus")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(s.composer_menu == kui_agent_chat::ComposerMenu.Add);
    assert(kui_ui::drawlist_has_text(dl, "Attach brand-guide.md"));
    assert(abs(ui.bounds_of(s.composer_editor.id).origin.y - comp_y_before) < 0.5);

    // Attach 2 files, remove 1
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "add-item", 0)));
    chat_frame(s, ui, dl);
    assert(s.attachments.len == 1 && s.attachments[0] == "brand-guide.md");
    assert(s.composer_menu == kui_agent_chat::ComposerMenu.None);

    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-plus")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "add-item", 1)));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl);
    assert(s.attachments.len == 2);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "rm-att", 0)));
    chat_frame(s, ui, dl);
    assert(s.attachments.len == 1 && s.attachments[0] == "launch-budget.csv");

    // 2. Approval menu + scrim dismissal
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-approval")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(s.composer_menu == kui_agent_chat::ComposerMenu.Approval);
    assert(kui_ui::drawlist_has_text(dl, "Auto-run in sandbox"));
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "appr-opt", 2)));
    chat_frame(s, ui, dl);
    assert(s.approval_mode == kui_agent_chat::ApprovalMode.AutoRun);
    assert(kui_ui::drawlist_has_text(dl, "Auto-run in sandbox"));

    // 3. Model menu selection + scrim click dismissal
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-model")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(s.composer_menu == kui_agent_chat::ComposerMenu.Model);
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 4.5"));
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "mdl-opt", 1)));
    chat_frame(s, ui, dl);
    assert(s.active_model() == "Claude Sonnet 4.5");

    // Open menu again and dismiss via scrim click
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-model")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(s.composer_menu == kui_agent_chat::ComposerMenu.Model);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 400.0, y: 120.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 400.0, y: 120.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 400.0, y: 120.0, button: 1, clicks: 1, .. }, "");
    chat_frame(s, ui, dl);
    assert(s.composer_menu == kui_agent_chat::ComposerMenu.None);

    // 4. Focus composer via '/' shortcut, type text, Shift+Return newline, Enter submit -> live streaming
    kui_ui::press_key(ui, "/");
    chat_frame(s, ui, dl);
    assert(ui.is_focused(s.composer_editor.id));

    kui_ui::type_text(ui, "Lead with breathable linen");
    chat_frame(s, ui, dl);
    let h_one = ui.bounds_of(s.composer_editor.id).size.height;
    kui_ui::press_key(ui, "Return", true); // Shift+Enter inserts newline, does NOT submit
    chat_frame(s, ui, dl);
    assert(s.messages().len == 2);
    assert(s.composer_editor.value == "Lead with breathable linen\n");

    kui_ui::type_text(ui, "Line two");
    kui_ui::press_key(ui, "Return", true);
    kui_ui::type_text(ui, "Line three");
    chat_frame(s, ui, dl);
    let h_three = ui.bounds_of(s.composer_editor.id).size.height;
    assert(h_three > h_one); // Auto-grew for 3 lines (60px vs 40px)

    kui_ui::press_key(ui, "Return", false); // Enter submits!
    chat_frame(s, ui, dl);
    assert(s.messages().len == 4);
    assert(s.composer_editor.value.len == 0);
    assert(s.attachments.len == 0); // Cleared on send!
    assert(s.is_streaming());
    assert(ui.bounds_of(kui_agent_chat::key(base, "cmp-stop")).size.width > 20.0);
    let sent_ok = match s.events[0] {
        SendMessage sm => sm.model == "Claude Sonnet 4.5" && sm.attachments.len == 1 && sm.attachments[0] == "launch-budget.csv",
        _ => false,
    };
    assert(sent_ok);

    // Mid-stream progress & completion
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl);
    assert(s.is_streaming());
    assert(s.stream_ratio > 0.25 && s.stream_ratio < 0.90);

    kui_ui::advance_test_clock(0.60);
    chat_frame(s, ui, dl);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 4.5 routing."));
    assert(kui_ui::drawlist_has_text(dl, "Worked for 4s"));

    // 5. Second turn via cmp-send button, then Stop mid-stream via cmp-stop
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Second turn prompt");
    chat_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-send")));
    chat_frame(s, ui, dl);
    assert(s.messages().len == 6);
    assert(s.is_streaming());

    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-stop")));
    chat_frame(s, ui, dl);
    assert(!s.is_streaming());
    let stop_ok = match s.events[0] { StopGeneration => true, _ => false };
    assert(stop_ok);

    // 6. Dictation: mic -> commit populates composer, mic -> cancel dismisses
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-mic")));
    chat_frame(s, ui, dl);
    assert(s.dictating);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "voice-commit")));
    chat_frame(s, ui, dl);
    assert(!s.dictating);
    assert(s.composer_editor.value == "Focus the Story hook on breathable linen for warm summer evenings");

    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "cmp-mic")));
    chat_frame(s, ui, dl);
    assert(s.dictating);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "voice-cancel")));
    chat_frame(s, ui, dl);
    assert(!s.dictating);

    // 7. Submit with attachments only -> posts "Attached 1 file(s)"
    kui::set_text(s.composer_editor, "");
    s.attachments.push(kui_agent_chat::buf32("brand-guide.md"));
    assert(s.submit_prompt(""));
    assert(s.messages()[s.messages().len - 2].paragraphs[0] == "Attached 1 file(s)");
    assert(s.attachments.len == 0);

    kui_ui::set_test_clock(false);
}

fn test_thread_actions_copy_folds_navigation_empty_and_loading() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);

    var s = kui_agent_chat::new("agent-chat");
    let base = kui_ui::eid_hash("agent-chat");
    let shell_base = kui_agent_chat::key(base, "shell");
    chat_frame(s, ui, dl);

    // 1. Toggle reasoning fold (`worked-1`) with pro_fold
    assert(!s.messages()[1].reasoning_open);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "worked", 1)));
    chat_frame(s, ui, dl);
    assert(s.messages()[1].reasoning_open);
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Synced Shopify catalog"));
    assert(kui_ui::drawlist_has_text(dl, "Extracted Sand / Olive palette"));

    // Scroll thread down slightly so action bar below expanded steps is inside scroll clip
    ui.state_of(kui_agent_chat::key(base, "thread-scroll")).scroll_y = 140.0;
    chat_frame(s, ui, dl);

    // 2. Real clipboard copy via `act-copy-1`
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "act-copy", 1)));
    chat_frame(s, ui, dl);
    assert(s.copied_msg_id == "msg-assistant-1");
    let copied = kui::clipboard_read(ui);
    assert(find(copied, "Linen Overshirt") >= 0);
    assert(find(copied, "how should we sell this shirt?") >= 0);

    // 3. Regenerate collapses reasoning & emits Regenerate
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "act-regen", 1)));
    chat_frame(s, ui, dl);
    assert(!s.messages()[1].reasoning_open);
    let reg_ok = match s.events[0] { Regenerate r => r.message_id == "msg-assistant-1", _ => false };
    assert(reg_ok);

    // Reset scroll back to top after fold collapses
    ui.state_of(kui_agent_chat::key(base, "thread-scroll")).scroll_y = 0.0;
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl);

    // 4. Thumbs up / down feedback
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "act-up", 1)));
    chat_frame(s, ui, dl);
    assert(s.messages()[1].feedback == kui_agent_chat::AgentChatFeedback.Up);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "act-down", 1)));
    chat_frame(s, ui, dl);
    assert(s.messages()[1].feedback == kui_agent_chat::AgentChatFeedback.Down);

    // 5. Worker pill selection (`Brand research`)
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx2(base, "worker", 1, 1)));
    chat_frame(s, ui, dl);
    assert(!s.messages()[1].agents[0].active && s.messages()[1].agents[1].active);

    // 6. Chat options menu -> Clear messages enters empty state -> Start a chat exits empty state
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "chat-more")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    chat_frame(s, ui, dl);
    assert(s.chat_menu_open);
    assert(kui_ui::drawlist_has_text(dl, "Clear messages"));
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "copt", 3)));
    chat_frame(s, ui, dl);
    assert(s.is_empty());
    assert(kui_ui::drawlist_has_text(dl, "No chats yet"));
    assert(kui_ui::drawlist_has_text(dl, "Start a chat"));
    assert(kui_ui::drawlist_has_text(dl, "Campaign brief"));
    // Sidebar pruned Pinned when empty
    assert(!kui_ui::drawlist_has_text(dl, "Q3 launch messaging"));

    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "empty-start-chat")));
    chat_frame(s, ui, dl);
    assert(!s.is_empty());
    assert(ui.is_focused(s.composer_editor.id));

    // 7. Sidebar navigation switches thread history ("Q3 launch messaging" is index 3)
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 103)));
    chat_frame(s, ui, dl);
    assert(s.chat_title == "Q3 launch messaging");
    assert(kui_ui::drawlist_has_text(dl, "Loaded history for \"Q3 launch messaging\""));
    assert(kui_ui::drawlist_has_text(dl, "Worked for 1m 12s"));

    // Navigate to "New chat" (index 0)
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100)));
    chat_frame(s, ui, dl);
    assert(s.chat_title == "New chat");
    assert(kui_ui::drawlist_has_text(dl, "Ready to coordinate Campaign manager"));

    // 8. Loading skeleton state renders cleanly and hides chat-more
    assert(has_eid(ui, kui_agent_chat::key(base, "chat-more")));
    s.set_loading(true);
    chat_frame(s, ui, dl);
    assert(!has_eid(ui, kui_agent_chat::key(base, "chat-more")));
    assert(!kui_ui::drawlist_has_text(dl, "Linen Overshirt"));

    kui_ui::set_test_clock(false);
}

fn test_brief_tabs_artifacts_keyboard_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);

    var s = kui_agent_chat::new("agent-chat");
    let base = kui_ui::eid_hash("agent-chat");
    chat_frame(s, ui, dl);
    chat_frame(s, ui, dl);

    // 1. Selling angle + Assets reaction + Generate ads button + Activity timeline
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "angle", 2)));
    chat_frame(s, ui, dl);
    assert(s.selling_angle() == kui_agent_chat::SellingAngle.SocialProof);

    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("agent-chat-generate-ads-btn")));
    chat_frame(s, ui, dl);
    assert(s.ads_generated);
    assert(s.brief_section == kui_agent_chat::BriefSection.Assets);
    assert(kui_ui::drawlist_has_text(dl, "412 sold this month · 4.9★ rated."));

    // Switch to Activity tab -> vertical timeline connector lines present
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "bseg", 2)));
    chat_frame(s, ui, dl);
    assert(s.brief_section == kui_agent_chat::BriefSection.Activity);
    assert(kui_ui::drawlist_has_text(dl, "Shopify sync imported 412 orders"));
    assert(ui.bounds_of(kui_agent_chat::key_idx(base, "act-line", 0)).size.height > 10.0);

    // Switch back to Brief & toggle Facebook switch
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "bseg", 0)));
    chat_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "View assets"));
    let fb_sw = kui_ui::eid_hash("agent-chat-ch-sw-2");
    assert(kui_ui::click_eid(ui, fb_sw));
    chat_frame(s, ui, dl);
    assert(s.planned_ad_count() == 9);
    assert(kui_ui::drawlist_has_text(dl, "9 ads"));

    // Scroll right inspector down to verify bottom Palette, Details, and Files sections
    let shell_base = kui_agent_chat::key(base, "shell");
    ui.state_of(kui_ui::eid_child(shell_base, "custom-panel-scroll")).scroll_y = 600.0;
    chat_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Palette"));
    assert(kui_ui::drawlist_has_text(dl, "May 12 – Jun 9"));
    assert(kui_ui::drawlist_has_text(dl, "Files"));
    assert(has_eid(ui, kui_agent_chat::key(base, "brief-new-tab")));
    assert(has_eid(ui, kui_agent_chat::key_idx(base, "brief-art", 0)));
    ui.state_of(kui_ui::eid_child(shell_base, "custom-panel-scroll")).scroll_y = 0.0;
    chat_frame(s, ui, dl);

    // 2. Artifact tabs: open brand-guide.md, launch-budget.csv, product-photos, NewTab
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx2(base, "msg-art", 1, 0)));
    chat_frame(s, ui, dl);
    assert(s.work_tabs.len == 2 && s.active_work_tab == 1);
    assert(kui_ui::drawlist_has_text(dl, "Summer Linen — Voice & Palette"));
    // Check strikethrough line on checked item 0 and toggle item 2
    assert(ui.bounds_of(kui_agent_chat::key_idx(base, "doc-strike", 0)).size.width > 10.0);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "doc-chk", 2)));
    chat_frame(s, ui, dl);
    assert(s.doc_checks[2]);
    assert(ui.bounds_of(kui_agent_chat::key_idx(base, "doc-strike", 2)).size.width > 10.0);

    // Open launch-budget.csv -> click Total Daily cell (3, 1) -> formula bar shows B5 / $450
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx2(base, "msg-art", 1, 1)));
    chat_frame(s, ui, dl);
    assert(s.work_tabs.len == 3 && s.active_work_tab == 2);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx2(base, "bcell", 3, 1)));
    chat_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "B5"));
    assert(kui_ui::drawlist_has_text(dl, "$450"));

    // Open product-photos -> Quick Look fold + file row selection
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx2(base, "msg-art", 1, 2)));
    chat_frame(s, ui, dl);
    assert(s.work_tabs.len == 4 && s.active_work_tab == 3);
    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("agent-chat-ql-btn")));
    chat_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    chat_frame(s, ui, dl);
    assert(s.quick_look_open);
    assert(kui_ui::click_eid(ui, kui_agent_chat::key_idx(base, "fd-row", 2)));
    chat_frame(s, ui, dl);
    assert(s.folder_selected == 2);
    assert(kui_ui::drawlist_has_text(dl, "collar-weave-macro.png"));

    // Open NewTab via ptab-add -> Suggested launcher -> click BrandGuide focuses existing tab
    assert(kui_ui::click_eid(ui, kui_agent_chat::key(base, "ptab-add")));
    chat_frame(s, ui, dl);
    assert(s.work_tabs.len == 5 && s.work_tabs[4] == kui_agent_chat::WorkTabSlot.NewTab);
    assert(kui_ui::drawlist_has_text(dl, "Suggested"));

    // Alt+Left cycles active work tab backward
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, alt: true, .. }, "Left");
    chat_frame(s, ui, dl);
    assert(s.active_work_tab == 3);

    // Focus tab 4 (`ptab-4`) and press Delete to close it
    ui.set_focus(kui_agent_chat::key_idx(base, "ptab", 4), false);
    kui_ui::press_key(ui, "Delete");
    chat_frame(s, ui, dl);
    assert(s.work_tabs.len == 4);

    // 3. Reduced motion: streaming completes instantaneously on first render frame
    ui.reduced_motion = true;
    assert(s.submit_prompt("Instant reduced motion prompt"));
    assert(s.is_streaming());
    chat_frame(s, ui, dl);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "Instant reduced motion prompt"));

    // 4. Chinese localization
    ui.chinese = true;
    chat_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "编排器"));
    assert(kui_ui::drawlist_has_text(dl, "请求审批"));

    kui_ui::set_test_clock(false);
}

fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    kui_ui::set_test_clock(true, 60.0);

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Desire-driven"));
    assert(kui_ui::drawlist_has_text(dl1, "Desire-driven"));

    let base = kui_ui::eid_hash("agent-chat");
    // Mutate slot 0: switch selling angle to Problem-solution and switch to Assets tab
    assert(kui_ui::click_eid(ui0, kui_agent_chat::key_idx(base, "angle", 1)));
    demo_frame(ui0, dl0);
    assert(kui_ui::click_eid(ui0, kui_agent_chat::key_idx(base, "bseg", 1)));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "Zero itch. Pure airflow above 80°F."));

    // Slot 1 remains completely untouched on Desire-driven + Brief tab!
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Linen Overshirt"));
    assert(!kui_ui::drawlist_has_text(dl1, "Zero itch. Pure airflow above 80°F."));

    // Dark mode smoke test
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui1);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Linen Overshirt"));
    kui::reset_theme();
    kui_ui::set_test_clock(false);
}
