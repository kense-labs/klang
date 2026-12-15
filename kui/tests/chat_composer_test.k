import std;
import math;
import kgpui from "../vendor/kgpui";
import kui from "../registry";
import kui.components.chat_composer;

fn composer_frame(
    c: kui_chat_composer::ChatComposer&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = c.render(ui);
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
    let el = kui_chat_composer::demo(ui);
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

fn count_aria_label(ui: const kui_ui::Ui&, target: const u8[:]) -> i64 {
    var count: i64 = 0;
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let n = ui.nodes[idx];
        if n.aria_len > 0 {
            let lbl = ui.node_str(n.aria_offset, n.aria_len);
            if lbl == target { count += 1; }
        }
        idx += 1;
    }
    count
}

fn count_svg_nodes_in_bounds(ui: const kui_ui::Ui&, box: kui_ui::Bounds) -> i64 {
    var count: i64 = 0;
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let n = ui.nodes[idx];
        if n.payload == kui_ui::NodePayloadKind.Svg {
            let cx = n.layout_bounds.origin.x + n.layout_bounds.size.width * 0.5;
            let cy = n.layout_bounds.origin.y + n.layout_bounds.size.height * 0.5;
            if cx >= box.origin.x && cx <= box.origin.x + box.size.width
                && cy >= box.origin.y && cy <= box.origin.y + box.size.height
            {
                count += 1;
            }
        }
        idx += 1;
    }
    count
}

fn test_rust_unit_dictation_word_splitter_and_defaults() {
    // 1. Mirrors Rust `dictation_word_splitter_progresses_confirmed_and_trailing_words`
    let script = "Summarize the open PRs in GitHub and Linear today";
    let early_c, early_t = kui_chat_composer::split_dictation_words(script, 0.2);
    assert(early_c == "Summarize");
    assert(early_t.len > 0);

    let done_c, done_t = kui_chat_composer::split_dictation_words(script, 10.0);
    assert(done_c == script);
    assert(done_t.len == 0);

    let empty_c, empty_t = kui_chat_composer::split_dictation_words("   ", 1.0);
    assert(empty_c.len == 0 && empty_t.len == 0);

    // 2. Mirrors Rust `defaults_include_four_providers_and_five_workspace_apps`
    let models = kui_chat_composer::default_models();
    assert(models.len == 5);
    assert(models[0].provider == "claude");
    assert(models[1].provider == "openai");
    assert(models[2].provider == "gemini");
    assert(models[3].provider == "deepseek");
    assert(models[4].provider == "auto");

    let apps = kui_chat_composer::default_apps();
    assert(apps.len == 5);
    var conn_count: i64 = 0;
    var idx: i64 = 0;
    while idx < apps.len {
        if apps[idx].connected { conn_count += 1; }
        idx += 1;
    }
    assert(conn_count == 3);
}

fn test_public_builders_domain_api_and_auto_provider_detection() {
    var ui = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);

    // ApprovalMode::label bilingual parity
    assert(kui_chat_composer::ComposerApprovalMode.RequestApproval.label(ui) == "Request approval");
    assert(kui_chat_composer::ComposerApprovalMode.ApproveEdits.label(ui) == "Approve edits");
    assert(kui_chat_composer::ComposerApprovalMode.Unrestricted.label(ui) == "Unrestricted access");
    ui.chinese = true;
    assert(kui_chat_composer::ComposerApprovalMode.Unrestricted.label(ui) == "无限制自主执行");
    ui.chinese = false;

    // Put Auto at index 0 to prove auto detection checks provider/id, NOT fixed index == 4!
    let custom_models: kui_chat_composer::ChatModelOption[2] = [
        kui_chat_composer::model_option_new("auto", "Smart Router", "auto", "Routes dynamically"),
        kui_chat_composer::model_option_new("opus", "Claude Opus", "claude", "Deep coding"),
    ];
    let custom_apps: kui_chat_composer::ComposerApp[2] = [
        kui_chat_composer::composer_app_new("linear", "Linear", true),
        kui_chat_composer::composer_app_new("github", "GitHub", false),
    ];
    let custom_atts: kui_chat_composer::ComposerAttachment[1] = [
        kui_chat_composer::composer_attachment_new("rfc-1", "rfc.md", "9 KB"),
    ];
    let custom_folders: const u8[:][2] = ["pkg/core", "pkg/ui"];
    let custom_req = kui_chat_composer::pending_tool_approval_new(
        "call-gh-7",
        "github",
        "GitHub MCP wants to open PR #102",
        "github.open_pr({ base: \"main\" })",
    );

    var c = kui_chat_composer::new("custom-composer")
        .with_placeholder("Ask anything…")
        .with_draft("Check release readiness")
        .with_models(custom_models)
        .with_apps(custom_apps)
        .with_attachments(custom_atts)
        .with_folders(custom_folders)
        .with_folder("pkg/core")
        .with_tool_approval(custom_req)
        .with_dictation("Ship the release notes")
        .with_load_ms(50) // clamps to 200
        .with_loading(false)
        .with_empty(false);

    let act_m, has_m = c.active_model();
    assert(has_m);
    assert(act_m.id == "auto");
    assert(kui_chat_composer::is_auto_model(act_m));
    assert(c.active_model_idx == 0);
    assert(c.load_ms == 200);
    assert(c.with_load_ms(9999).load_ms == 5000);
    assert(kui::text_value(c.editor) == "Check release readiness");
    assert(c.attachments.len == 1 && c.attachments[0].id == "rfc-1");
    assert(c.has_active_folder && c.active_folder == "pkg/core");
    assert(!c.is_recording());

    // connected_app_ids + toggle_app
    let ids0 = c.connected_app_ids();
    assert(ids0.len == 1 && ids0[0] == "linear");
    c.toggle_app("github");
    let ids1 = c.connected_app_ids();
    assert(ids1.len == 2 && ids1[0] == "linear" && ids1[1] == "github");
    assert(c.events.len == 1);
    let apps_ev_ok = match c.events[0] {
        AppsChanged ev => ev.app_ids.len == 2 && ev.app_ids[1] == "github",
        _ => false,
    };
    assert(apps_ev_ok);

    // decide_tool_approval
    c.decide_tool_approval(true);
    assert(!c.has_pending_approval);
    assert(c.events.len == 2);
    let appr_ev_ok = match c.events[1] {
        ToolApprovalDecision ev => ev.id == "call-gh-7" && ev.approved,
        _ => false,
    };
    assert(appr_ev_ok);

    kui_ui::set_test_clock(false);
}

fn test_frameless_editor_focus_multiline_submit_and_disabled_send() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 15.0);

    var c = kui_chat_composer::new("editor-test");
    let base = kui_chat_composer::root_eid("editor-test");
    let ed_id = kui_chat_composer::editor_eid(base);
    let send_id = kui_chat_composer::send_btn_eid(base);
    let model_btn = kui_chat_composer::model_btn_eid(base);

    composer_frame(c, ui, dl);
    composer_frame(c, ui, dl);

    // 1. Frameless inline editor check: height is ~44px (NOT 88px render_editor box) and zero border!
    let ed_node_i = find_node_idx(ui, ed_id);
    assert(ed_node_i >= 0);
    let ed_node = ui.nodes[ed_node_i];
    assert(ed_node.style.border_widths.top == 0.0);
    assert(ed_node.style.border_widths.left == 0.0);
    let ed_b = ui.bounds_of(ed_id);
    assert(ed_b.size.height >= 43.0 && ed_b.size.height <= 48.0);

    // 2. Disabled Send button must NOT have pointer cursor when draft & attachments are empty
    let send_i = find_node_idx(ui, send_id);
    assert(send_i >= 0);
    assert(ui.nodes[send_i].style.cursor != kgpui::CursorStyle.PointingHand);

    // 3. Open model popover, then click/focus editor -> popover closes & write_card highlights border!
    let p_cur = kui::pro_palette();
    let hit_i_blur = find_node_idx(ui, kui_chat_composer::editor_hit_eid(base));
    assert(hit_i_blur >= 0);
    let card_blur_i = ui.nodes[hit_i_blur].parent as i64;
    assert(card_blur_i >= 0);
    assert(abs(ui.nodes[card_blur_i].style.border_color.a - p_cur.line.a) < 0.005);

    assert(kui_ui::click_eid(ui, model_btn));
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Model);
    assert(kui_ui::click_eid(ui, ed_id));
    composer_frame(c, ui, dl);
    assert(ui.is_focused(ed_id));
    assert(c.editor_focused);
    assert(c.open_menu == kui_chat_composer::OpenMenu.None);
    let hit_i_foc = find_node_idx(ui, kui_chat_composer::editor_hit_eid(base));
    assert(hit_i_foc >= 0);
    let card_foc_i = ui.nodes[hit_i_foc].parent as i64;
    assert(card_foc_i >= 0);
    assert(abs(ui.nodes[card_foc_i].style.border_color.a - p_cur.line_strong.a) < 0.005);

    // 4. Type text, Shift+Return inserts newline (does NOT submit), Return submits!
    kui_ui::type_text(ui, "Line one");
    composer_frame(c, ui, dl);
    assert(kui::text_value(c.editor) == "Line one");
    let send_active_i = find_node_idx(ui, send_id);
    assert(send_active_i >= 0);
    assert(ui.nodes[send_active_i].style.cursor == kgpui::CursorStyle.PointingHand);

    kui_ui::press_key(ui, "Return", true); // Shift+Return inserts newline
    composer_frame(c, ui, dl);
    assert(c.events.len == 0);
    assert(kui::text_value(c.editor) == "Line one\n");

    kui_ui::type_text(ui, "Line two");
    composer_frame(c, ui, dl);
    assert(kui::text_value(c.editor) == "Line one\nLine two");

    // Plain Return emits Send!
    kui_ui::press_key(ui, "Return", false);
    composer_frame(c, ui, dl);
    assert(kui::text_value(c.editor).len == 0);
    assert(c.events.len == 1);
    let send_ok = match c.events[0] {
        Send ev => ev.message == "Line one\nLine two" && ev.model_id == "auto" && ev.connected_apps.len == 3,
        _ => false,
    };
    assert(send_ok);

    // Floating pro_timed_toast appears!
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Sent prompt · auto"));
    let toast_b = ui.bounds_of(kui_chat_composer::toast_eid(base));
    assert(toast_b.size.width > 40.0);

    // 5. Cmd+Return submits too!
    c.clear_events();
    ui.set_focus(ed_id, false);
    kui_ui::type_text(ui, "Quick command submit");
    composer_frame(c, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, meta: true, .. }, "Return");
    composer_frame(c, ui, dl);
    assert(kui::text_value(c.editor).len == 0);
    assert(c.events.len == 1);
    let cmd_ok = match c.events[0] {
        Send ev => ev.message == "Quick command submit",
        _ => false,
    };
    assert(cmd_ok);

    kui_ui::set_test_clock(false);
}

fn test_dynamic_attachments_more_than_four_insertion_order_and_removal() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 25.0);

    var c = kui_chat_composer::new("attach-test");
    let base = kui_chat_composer::root_eid("attach-test");
    let attach_btn = kui_chat_composer::attach_btn_eid(base);
    let send_btn = kui_chat_composer::send_btn_eid(base);

    composer_frame(c, ui, dl);

    // Attach 6 files (>4 proves no 4-bit bitmask!)
    var click_i: i64 = 0;
    while click_i < 6 {
        assert(kui_ui::click_eid(ui, attach_btn));
        composer_frame(c, ui, dl);
        click_i += 1;
    }
    kui_ui::advance_test_clock(0.30);
    composer_frame(c, ui, dl);

    assert(c.attachments.len == 6);
    assert(c.attachments[0].id == "att-extra-1" && c.attachments[0].name == "q4-metrics.json");
    assert(c.attachments[1].id == "att-extra-2" && c.attachments[1].name == "schema-migration.sql");
    assert(c.attachments[2].id == "att-extra-3" && c.attachments[2].name == "design-tokens.json");
    assert(c.attachments[3].id == "att-extra-4" && c.attachments[3].name == "onboarding-flow.md");
    assert(c.attachments[4].id == "att-extra-5" && c.attachments[4].name == "q4-metrics.json");
    assert(c.attachments[5].id == "att-extra-6" && c.attachments[5].name == "schema-migration.sql");

    // Remove the 2nd chip ("att-extra-2") via its close button; order of remaining 5 preserved!
    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::remove_att_eid(base, "att-extra-2")));
    composer_frame(c, ui, dl);
    assert(c.attachments.len == 5);
    assert(c.attachments[0].id == "att-extra-1");
    assert(c.attachments[1].id == "att-extra-3");
    assert(c.attachments[2].id == "att-extra-4");
    assert(c.attachments[3].id == "att-extra-5");
    assert(c.attachments[4].id == "att-extra-6");
    assert(c.exiting_attachments.len == 1);
    let rm_ok = match c.events[0] {
        RemoveAttachment ev => ev.id == "att-extra-2",
        _ => false,
    };
    assert(rm_ok);

    // Exiting chip settles cleanly after 0.18s
    kui_ui::advance_test_clock(0.22);
    composer_frame(c, ui, dl);
    assert(c.exiting_attachments.len == 0);

    // Submit with empty draft + 5 attachments
    c.clear_events();
    assert(kui_ui::click_eid(ui, send_btn));
    composer_frame(c, ui, dl);
    assert(c.attachments.len == 0);
    assert(c.events.len == 1);
    let att_send_ok = match c.events[0] {
        Send ev => ev.message == "Analyze 5 attached files" && ev.attachments.len == 5,
        _ => false,
    };
    assert(att_send_ok);

    kui_ui::set_test_clock(false);
}

fn test_all_four_popovers_keyboard_nav_aria_uniqueness_and_artwork() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 35.0);

    var c = kui_chat_composer::new("pop-test");
    let base = kui_chat_composer::root_eid("pop-test");

    composer_frame(c, ui, dl);
    composer_frame(c, ui, dl);

    // Verify tray footer renders multicolor brand SVGs (Gmail, Slack, Linear = 3 SVGs inside btn-apps)
    let apps_btn_b = ui.bounds_of(kui_chat_composer::apps_btn_eid(base));
    assert(count_svg_nodes_in_bounds(ui, apps_btn_b) == 3);
    // Auto model trigger omits leading artwork (only chevron SVG = 1)
    assert(count_svg_nodes_in_bounds(ui, ui.bounds_of(kui_chat_composer::model_btn_eid(base))) == 1);

    // 1. Model popover + Up / Home / End / Down wrap / Return + Escape
    assert(kui_ui::click_eid(ui, kui_chat_composer::model_btn_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Model);
    assert(c.menu_cursor == 4); // starts at active model (Auto)
    assert(kui_ui::drawlist_has_text(dl, "SELECT MODEL"));
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 4.5"));

    kui_ui::press_key(ui, "Up");
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 3);

    kui_ui::press_key(ui, "Home");
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 0);

    kui_ui::press_key(ui, "End");
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 4);

    kui_ui::press_key(ui, "Down"); // wraps 4 -> 0
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 0);

    c.clear_events();
    kui_ui::press_key(ui, "Return");
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.None);
    assert(c.active_model_idx == 0);
    let mdl_ok = match c.events[0] {
        ModelChanged ev => ev.model.id == "claude-sonnet",
        _ => false,
    };
    assert(mdl_ok);
    // Switching to Claude adds leading brand artwork SVG (artwork + chevron = 2)
    kui_ui::advance_test_clock(0.20);
    composer_frame(c, ui, dl);
    assert(count_svg_nodes_in_bounds(ui, ui.bounds_of(kui_chat_composer::model_btn_eid(base))) == 2);

    // Reopen model menu and close with Escape
    assert(kui_ui::click_eid(ui, kui_chat_composer::model_btn_eid(base)));
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Model);
    kui_ui::press_key(ui, "Escape");
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.None);
    assert(c.active_model_idx == 0);

    // 2. Approval popover + Down + Space -> ApproveEdits
    assert(kui_ui::click_eid(ui, kui_chat_composer::approval_btn_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Approval);
    assert(c.menu_cursor == 0);
    assert(kui_ui::drawlist_has_text(dl, "Simulate tool approval request"));

    kui_ui::press_key(ui, "Down");
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 1);

    c.clear_events();
    kui_ui::press_key(ui, "Space");
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.None);
    assert(c.approval_mode == kui_chat_composer::ComposerApprovalMode.ApproveEdits);
    let ap_ok = match c.events[0] {
        ApprovalModeChanged ev => ev.mode == kui_chat_composer::ComposerApprovalMode.ApproveEdits,
        _ => false,
    };
    assert(ap_ok);

    // 3. Folder popover + Down + Return selects "apps/web", picking again clears!
    assert(kui_ui::click_eid(ui, kui_chat_composer::folder_btn_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Folder);
    assert(kui_ui::drawlist_has_text(dl, "WORKSPACE FOLDER"));

    kui_ui::press_key(ui, "Down");
    composer_frame(c, ui, dl);
    c.clear_events();
    kui_ui::press_key(ui, "Return");
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.None);
    assert(c.has_active_folder && c.active_folder == "apps/web");
    let f1_ok = match c.events[0] {
        FolderChanged ev => ev.has_folder && ev.folder == "apps/web",
        _ => false,
    };
    assert(f1_ok);

    // Reopen Folder popover -> cursor starts on "apps/web" (idx 1) -> Return clears folder
    assert(kui_ui::click_eid(ui, kui_chat_composer::folder_btn_eid(base)));
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 1);
    c.clear_events();
    kui_ui::press_key(ui, "Return");
    composer_frame(c, ui, dl);
    assert(!c.has_active_folder);
    let f2_ok = match c.events[0] {
        FolderChanged ev => !ev.has_folder,
        _ => false,
    };
    assert(f2_ok);

    // 4. Apps popover: pro_switch_aria has exact real app names with ZERO duplicate aria labels!
    assert(kui_ui::click_eid(ui, kui_chat_composer::apps_btn_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Apps);
    assert(kui_ui::drawlist_has_text(dl, "CONNECTED APPS"));
    assert(count_aria_label(ui, "Gmail") == 1);
    assert(count_aria_label(ui, "Slack") == 1);
    assert(count_aria_label(ui, "Linear") == 1);
    assert(count_aria_label(ui, "GitHub") == 1);
    assert(count_aria_label(ui, "Notion") == 1);

    // Click GitHub switch (index 3) -> toggles connected true while keeping Apps popover open
    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::app_switch_eid("pop-test", 3)));
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Apps);
    assert(c.apps[3].connected);
    assert(c.connected_app_ids().len == 4);

    // Keyboard Down + Space toggles Slack (index 1 -> false) and keeps Apps menu open
    kui_ui::press_key(ui, "Down");
    composer_frame(c, ui, dl);
    assert(c.menu_cursor == 1);
    kui_ui::press_key(ui, "Space");
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.Apps);
    assert(!c.apps[1].connected);
    assert(c.connected_app_ids().len == 3);

    // Escape closes Apps popover
    kui_ui::press_key(ui, "Escape");
    composer_frame(c, ui, dl);
    assert(c.open_menu == kui_chat_composer::OpenMenu.None);

    kui_ui::set_test_clock(false);
}

fn test_voice_dictation_commit_trim_refocus_and_cancel() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 45.0);

    var c = kui_chat_composer::new("voice-test")
        .with_draft("   Existing draft   ")
        .with_dictation("Ship the release checklist now");
    let base = kui_chat_composer::root_eid("voice-test");
    let ed_id = kui_chat_composer::editor_eid(base);

    composer_frame(c, ui, dl);

    // Start recording
    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::voice_btn_eid(base)));
    composer_frame(c, ui, dl);
    assert(c.is_recording());
    let start_ok = match c.events[0] {
        VoiceRecordingChanged ev => ev.recording,
        _ => false,
    };
    assert(start_ok);

    // Advance 3.0s so full dictation settles, then commit
    kui_ui::advance_test_clock(3.0);
    composer_frame(c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Ship the release checklist now"));

    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::voice_commit_eid(base)));
    composer_frame(c, ui, dl);
    assert(!c.is_recording());
    // Must trim existing draft and refocus editor!
    assert(kui::text_value(c.editor) == "Existing draft Ship the release checklist now");
    assert(ui.is_focused(ed_id));
    let end_ok = match c.events[0] {
        VoiceRecordingChanged ev => !ev.recording,
        _ => false,
    };
    assert(end_ok);

    // Start recording again and cancel via Escape (draft untouched!)
    assert(kui_ui::click_eid(ui, kui_chat_composer::voice_btn_eid(base)));
    composer_frame(c, ui, dl);
    assert(c.is_recording());
    kui_ui::press_key(ui, "Escape");
    composer_frame(c, ui, dl);
    assert(!c.is_recording());
    assert(kui::text_value(c.editor) == "Existing draft Ship the release checklist now");

    // Start recording again and cancel via voice-discard button
    assert(kui_ui::click_eid(ui, kui_chat_composer::voice_btn_eid(base)));
    composer_frame(c, ui, dl);
    assert(c.is_recording());
    assert(kui_ui::click_eid(ui, kui_chat_composer::voice_discard_eid(base)));
    composer_frame(c, ui, dl);
    assert(!c.is_recording());

    kui_ui::set_test_clock(false);
}

fn test_unrestricted_elevation_and_tool_approval_banner_flow() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 55.0);

    var c = kui_chat_composer::new("elev-test");
    let base = kui_chat_composer::root_eid("elev-test");

    composer_frame(c, ui, dl);

    // 1. Open Approval popover and click Unrestricted -> 1.1s elevation handshake ("Requesting access…")
    assert(kui_ui::click_eid(ui, kui_chat_composer::approval_btn_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);

    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::approval_opt_eid(base, 2)));
    composer_frame(c, ui, dl);
    assert(c.approval_mode == kui_chat_composer::ComposerApprovalMode.RequestApproval);
    assert(c.approval_requesting_since >= 0.0);

    kui_ui::advance_test_clock(0.50);
    composer_frame(c, ui, dl);
    assert(c.approval_mode == kui_chat_composer::ComposerApprovalMode.RequestApproval);
    assert(ui.needs_redraw);

    // Settle after 1.1s total elapsed
    kui_ui::advance_test_clock(0.70);
    composer_frame(c, ui, dl);
    assert(c.approval_mode == kui_chat_composer::ComposerApprovalMode.Unrestricted);
    assert(c.approval_requesting_since < 0.0);
    // pro_swap_label animates the new label in over 0.18s
    kui_ui::advance_test_clock(0.20);
    composer_frame(c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Unrestricted access"));
    let elev_ok = match c.events[0] {
        ApprovalModeChanged ev => ev.mode == kui_chat_composer::ComposerApprovalMode.Unrestricted,
        _ => false,
    };
    assert(elev_ok);

    // 2. Simulate tool approval request -> Inspect -> Allow
    assert(kui_ui::click_eid(ui, kui_chat_composer::approval_btn_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.25);
    composer_frame(c, ui, dl);
    assert(kui_ui::click_eid(ui, kui_chat_composer::requeue_tool_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.30);
    composer_frame(c, ui, dl);
    assert(c.has_pending_approval);
    assert(kui_ui::drawlist_has_text(dl, "Linear MCP wants to create 3 blockers in Q4 Launch"));

    // Inspect payload fold
    assert(kui_ui::click_eid(ui, kui_chat_composer::tool_inspect_eid(base)));
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.30);
    composer_frame(c, ui, dl);
    assert(c.inspect_payload_open);
    assert(kui_ui::drawlist_has_text(dl, "linear.create_issues"));

    // Allow resolves banner and emits decision + floating toast
    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::tool_allow_eid(base)));
    composer_frame(c, ui, dl);
    assert(!c.has_pending_approval);
    assert(!c.inspect_payload_open);
    let allow_ok = match c.events[0] {
        ToolApprovalDecision ev => ev.id == "call-linear-42" && ev.approved,
        _ => false,
    };
    assert(allow_ok);
    kui_ui::advance_test_clock(0.20);
    composer_frame(c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Approved tool execution"));

    // Re-trigger and Deny
    c = c.with_tool_approval(kui_chat_composer::default_tool_approval());
    composer_frame(c, ui, dl);
    kui_ui::advance_test_clock(0.30);
    composer_frame(c, ui, dl);
    c.clear_events();
    assert(kui_ui::click_eid(ui, kui_chat_composer::tool_deny_eid(base)));
    composer_frame(c, ui, dl);
    assert(!c.has_pending_approval);
    let deny_ok = match c.events[0] {
        ToolApprovalDecision ev => ev.id == "call-linear-42" && !ev.approved,
        _ => false,
    };
    assert(deny_ok);
    kui_ui::advance_test_clock(0.20);
    composer_frame(c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Denied tool execution"));

    kui_ui::set_test_clock(false);
}

fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 70.0);

    // 1. Loading skeleton hides editor and renders skeleton card
    var loading_c = kui_chat_composer::new("load-test").with_loading(true);
    composer_frame(loading_c, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Start by typing…"));
    assert(!kui_ui::drawlist_has_text(dl, "Work in a folder"));

    // 2. Empty state renders "Composer disabled" + "Enable composer" CTA, click restores composer
    var empty_c = kui_chat_composer::new("empty-test").with_empty(true);
    let empty_base = kui_chat_composer::root_eid("empty-test");
    composer_frame(empty_c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Composer disabled"));
    assert(kui_ui::drawlist_has_text(dl, "Enable composer"));
    assert(kui_ui::click_eid(ui, kui_chat_composer::enable_composer_eid(empty_base)));
    composer_frame(empty_c, ui, dl);
    assert(!empty_c.empty);
    assert(kui_ui::drawlist_has_text(dl, "Start by typing…"));

    // 3. Reduced motion: Unrestricted settles immediately without waiting 1.1s, dictation shows full text
    ui.reduced_motion = true;
    var rm_c = kui_chat_composer::new("rm-test");
    let rm_base = kui_chat_composer::root_eid("rm-test");
    composer_frame(rm_c, ui, dl);

    assert(kui_ui::click_eid(ui, kui_chat_composer::approval_btn_eid(rm_base)));
    composer_frame(rm_c, ui, dl);
    assert(kui_ui::click_eid(ui, kui_chat_composer::approval_opt_eid(rm_base, 2)));
    composer_frame(rm_c, ui, dl);
    // Settled on the exact same frame in reduced motion!
    assert(rm_c.approval_mode == kui_chat_composer::ComposerApprovalMode.Unrestricted);
    assert(rm_c.approval_requesting_since < 0.0);

    // Reduced motion dictation immediately displays full confirmed transcript
    assert(kui_ui::click_eid(ui, kui_chat_composer::voice_btn_eid(rm_base)));
    composer_frame(rm_c, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "post the release checklist to Slack."));

    kui_ui::set_test_clock(false);
}

fn test_desktop_1280_mobile_390_responsive_layout_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 85.0);

    var c = kui_chat_composer::new("layout-test");
    let base = kui_chat_composer::root_eid("layout-test");

    // 1. Desktop 1280x760: outer p(20), approval text visible, max_w(620) tray centered
    composer_frame(c, ui, dl, 1280.0, 760.0);
    composer_frame(c, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Request approval"));
    assert(kui_ui::drawlist_has_text(dl, "Auto"));
    assert(kui_ui::drawlist_has_text(dl, "Work in a folder"));
    assert(kui_ui::drawlist_has_text(dl, "Connect apps"));
    let root_i = find_node_idx(ui, base);
    assert(root_i >= 0);
    assert(ui.nodes[root_i].style.padding.left == 20.0);
    let send_desk = ui.bounds_of(kui_chat_composer::send_btn_eid(base));
    let attach_desk = ui.bounds_of(kui_chat_composer::attach_btn_eid(base));
    assert(send_desk.origin.x + send_desk.size.width - attach_desk.origin.x <= 620.0);

    // 2. Mobile 390x844: breakpoint < 440 -> compact = true, outer p(12), approval label hidden (no collision!)
    composer_frame(c, ui, dl, 390.0, 844.0);
    composer_frame(c, ui, dl, 390.0, 844.0);
    let root_mob_i = find_node_idx(ui, base);
    assert(root_mob_i >= 0);
    assert(ui.nodes[root_mob_i].style.padding.left == 12.0);
    assert(!kui_ui::drawlist_has_text(dl, "Request approval"));
    assert(kui_ui::drawlist_has_text(dl, "Auto"));
    let appr_mob = ui.bounds_of(kui_chat_composer::approval_btn_eid(base));
    let model_mob = ui.bounds_of(kui_chat_composer::model_btn_eid(base));
    let send_mob = ui.bounds_of(kui_chat_composer::send_btn_eid(base));
    // Zero horizontal overlap between left approval trigger and right model trigger, and fits within 390px!
    assert(appr_mob.origin.x + appr_mob.size.width < model_mob.origin.x);
    assert(send_mob.origin.x + send_mob.size.width <= 390.0);

    // 2b. Embedded narrow container (380px inside 1280px viewport) triggers compact via bounds_of!
    var emb = kui_chat_composer::new("embed-test");
    let emb_base = kui_chat_composer::root_eid("embed-test");
    var emb_ui = kui_ui::Ui { .. };
    var emb_dl = kui_ui::DrawList { .. };
    kui::init(emb_ui);
    var pass: i64 = 0;
    while pass < 3 {
        emb_ui.begin_frame(1280.0, 760.0);
        let el = emb.render(emb_ui);
        let pane = kui_ui::div(emb_ui).w(380.0).h(760.0).flex_col().child(el);
        let root = kui_ui::div(emb_ui).size_full().flex_row().child(pane);
        kui_ui::finish_frame(emb_ui, emb_dl, root.idx);
        emb_ui.clear_events();
        pass += 1;
    }
    assert(emb.measured_width < 440.0);
    assert(!kui_ui::drawlist_has_text(emb_dl, "Request approval"));
    let emb_root_i = find_node_idx(emb_ui, emb_base);
    assert(emb_root_i >= 0 && emb_ui.nodes[emb_root_i].style.padding.left == 12.0);

    // 3. Demo session isolation across preview_slot 0 and preview_slot 1 (including unique per-slot editor IDs!)
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui::init(ui0);
    kui::init(ui1);

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);
    let base0 = kui_chat_composer::root_eid("chat-composer");
    let base1 = kui_chat_composer::root_eid("chat-composer-1");
    let ed0 = kui_chat_composer::editor_eid(base0);
    let ed1 = kui_chat_composer::editor_eid(base1);
    assert(base0 != base1);
    assert(ed0 != ed1);
    assert(find_node_idx(ui0, ed0) >= 0);
    assert(find_node_idx(ui1, ed1) >= 0);

    // Mutate slot 0: type into editor and attach a file
    assert(kui_ui::click_eid(ui0, ed0));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    kui_ui::type_text(ui0, "Slot zero draft");
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui0, kui_chat_composer::attach_btn_eid(base0)));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl0, "Slot zero draft"));
    assert(kui_ui::drawlist_has_text(dl0, "q4-metrics.json"));

    // Slot 1 remains completely untouched!
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl1, "Slot zero draft"));
    assert(!kui_ui::drawlist_has_text(dl1, "q4-metrics.json"));
    assert(kui_ui::drawlist_has_text(dl1, "Start by typing…"));

    // Dark mode demo smoke test
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui1);
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl1, "Auto"));
    kui::reset_theme();
    kui_ui::set_test_clock(false);
}
