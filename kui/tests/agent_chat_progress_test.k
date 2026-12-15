// Exhaustive parity tests for AgentChatProgressScreen (`components/agent_chat_progress.k`):
//   - Rust unit test parity (`middle_truncate`, `default_steps` earlier/recent separation)
//   - Desktop Inset AppShell (`Acme`, `side_cards=false`, `work_area=false`, 4 nav groups, unread dot)
//   - 300px right Progress panel + spring slide open/close + mobile <720px overlay drawer/scrim/Escape
//   - Collapsible `3 earlier steps` (`pro_fold`), Outputs card click/promote, Used in this session
//   - Expandable tool traces (`pro_fold`), real clipboard copy (`clipboard_write`) + timed toast
//   - Persistent `InlineMulti` composer, zero-jump floating popovers, multi-turn follow-up & live step simulation
//   - Keyboard shortcuts (`/`, `j`/`k`, `Return`, `e`, `p`/`[`, `r`, `Escape` cascade)
//   - Loading & Empty states (loading > empty precedence), reduced motion, zh localization, session isolation

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_chat_progress;

fn progress_frame(
    s: kui_agent_chat_progress::AgentChatProgressScreen&,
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
    let el = kui_agent_chat_progress::demo(ui);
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

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len > s.len { return false; }
    s[(s.len - suf.len)..s.len] == suf
}

// 1. Direct Rust unit test parity: middle_truncate + default_steps + builders
fn test_middle_truncate_and_default_steps_rust_parity() {
    // Rust test: `middle_truncate_preserves_stem_end_and_extension`
    let short_name = kui_agent_chat_progress::middle_truncate("Team Directory", 24);
    assert(short_name == "Team Directory");
    let v1 = kui_agent_chat_progress::middle_truncate("northwind-q3-enterprise-follow-up-draft-v1.docx", 24);
    let v2 = kui_agent_chat_progress::middle_truncate("northwind-q3-enterprise-follow-up-draft-v2.docx", 24);
    assert(ends_with(v1, "-v1.docx"));
    assert(ends_with(v2, "-v2.docx"));
    assert(v1 != v2);
    assert(kui_agent_chat_progress::utf8_char_count(v1) <= 24);

    // Non-extension fallback
    let no_ext = kui_agent_chat_progress::middle_truncate("very-long-workspace-session-identifier-name", 18);
    assert(kui_agent_chat_progress::utf8_char_count(no_ext) == 18);
    assert(find(no_ext, "…") >= 0);

    // Rust test: `default_progress_trail_separates_earlier_and_recent_steps`
    var steps = kui_agent_chat_progress::default_steps();
    assert(steps.len == 5);
    var earlier_done: i64 = 0;
    var recent_count: i64 = 0;
    var r0_idx: i64 = -1;
    var r1_idx: i64 = -1;
    for i in 0..steps.len {
        if steps[i].earlier {
            if steps[i].state == kui_agent_chat_progress::ProgressStepState.Done { earlier_done += 1; }
        } else {
            if recent_count == 0 { r0_idx = i; }
            else if recent_count == 1 { r1_idx = i; }
            recent_count += 1;
        }
    }
    assert(earlier_done == 3);
    assert(recent_count == 2);
    assert(steps[r0_idx].state == kui_agent_chat_progress::ProgressStepState.Pending);
    assert(steps[r1_idx].state == kui_agent_chat_progress::ProgressStepState.Done);
    steps[r0_idx].state = kui_agent_chat_progress::ProgressStepState.Running;
    var done_total: i64 = 0;
    for st in steps {
        if st.state == kui_agent_chat_progress::ProgressStepState.Done { done_total += 1; }
    }
    assert(done_total == 4);

    // Builders & getters
    let s = kui_agent_chat_progress::new("acp-build")
        .with_workspace("Northwind")
        .with_user("Sam Rivera", "sam@northwind.co")
        .with_standalone(true);
    assert(s.workspace == "Northwind");
    assert(s.user_name == "Sam Rivera");
    assert(s.user_email == "sam@northwind.co");
    assert(s.standalone);
    let done, total = s.step_counts();
    assert(done == 4 && total == 5);
    assert(abs(s.progress_ratio() - 0.8) < 0.001);
}

// 2. Desktop layout: Inset AppShell (Acme, side_cards=false, work_area=false) + 300px Progress panel
fn test_desktop_layout_inset_app_shell_and_side_panel() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_progress::new("agent-chat-progress");
    let base = kui_ui::eid_hash("agent-chat-progress");
    let shell_base = kui_agent_chat_progress::key(base, "shell");

    progress_frame(s, ui, dl, 1280.0, 760.0);
    progress_frame(s, ui, dl, 1280.0, 760.0);

    // Inset AppShell: 272px sidebar, Acme, Alex Morgan, 4 nav groups, no side_cards, no work_area
    assert(s.shell.layout == kui::AppShellLayout.Inset);
    assert(!s.shell.side_cards);
    assert(!s.shell.has_work_area);
    assert(abs(ui.bounds_of(kui_ui::eid_child(shell_base, "side-pane")).size.width - 272.0) < 0.5);
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_base, "work-pane")));
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_base, "guide-head")));
    assert(kui_ui::drawlist_has_text(dl, "Acme"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Pinned"));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Chats"));
    assert(kui_ui::drawlist_has_text(dl, "Follow-up after sales calls"));
    // Unread 6px dot on index 6 ("Ad hooks for the linen overshirt")
    assert(has_node_eid(ui, kui_ui::eid_index(shell_base, 160 + 6)));

    // Top bar 48px, right Progress panel 300px with Region role & aria_label
    assert(abs(ui.bounds_of(kui_agent_chat_progress::key(base, "top-bar")).size.height - 48.0) < 0.5);
    let side_id = kui_agent_chat_progress::key(base, "prg-side-scroll");
    assert(abs(ui.bounds_of(side_id).size.width - 300.0) < 0.5);
    let reg_idx = kui_ui::find_node_by_aria_label(ui, "Progress");
    assert(reg_idx >= 0);

    // Default conversation & Progress panel contents
    assert(kui_ui::drawlist_has_text(dl, "notion.search"));
    assert(kui_ui::drawlist_has_text(dl, "drive.read_file"));
    assert(kui_ui::drawlist_has_text(dl, "directory.match_people"));
    assert(kui_ui::drawlist_has_text(dl, "3 earlier steps"));
    assert(kui_ui::drawlist_has_text(dl, "Draft a test email for Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Northwind: follow-up"));
    assert(kui_ui::drawlist_has_text(dl, "Used in this session"));
    assert(kui_ui::drawlist_has_text(dl, "sales-follow-up"));

    // Sidebar navigation emits AgentChatProgressEvent.Navigate
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 1))); // Folders
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.active_nav == 1);
    assert(s.events.len >= 1);
    let nav_ok = match s.events[0] {
        Navigate ev => ev.label == "Folders",
        _ => false,
    };
    assert(nav_ok);

    // Hide Progress panel via prg-close-btn -> spring slides width down and prg-open-btn appears
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "prg-close-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.panel_open);
    // Mid-spring check (still sliding between 0 and 300)
    kui_ui::advance_test_clock(0.08);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    let mid_w = ui.bounds_of(kui_agent_chat_progress::key(base, "desktop-side-wrap")).size.width;
    assert(mid_w > 10.0 && mid_w < 295.0);
    // Settled closed
    kui_ui::advance_test_clock(0.60);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "desktop-side-wrap")));
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "prg-open-btn")));

    // Reopen Progress panel via prg-open-btn
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "prg-open-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.60);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.panel_open);
    assert(abs(ui.bounds_of(kui_agent_chat_progress::key(base, "desktop-side-wrap")).size.width - 300.0) < 1.0);
}

// 3. Mobile (<720px) Progress overlay drawer with backdrop scrim + Escape close
fn test_mobile_narrow_progress_drawer_scrim_and_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_progress::new("acp-mob");
    let base = kui_ui::eid_hash("acp-mob");
    let shell_base = kui_agent_chat_progress::key(base, "shell");

    progress_frame(s, ui, dl, 390.0, 760.0);
    progress_frame(s, ui, dl, 390.0, 760.0);

    // AppShell mobile: inline sidebar hidden, mobile hamburger visible
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_ui::eid_child(shell_base, "mobile-open")));
    // Progress panel renders as narrow overlay drawer (NOT desktop inline split)
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "desktop-side-wrap")));
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "narrow-side-scrim")));
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "prg-side-scroll")));
    assert(abs(ui.bounds_of(kui_agent_chat_progress::key(base, "prg-side-scroll")).size.width - 300.0) < 0.5);

    // Clicking inside the Progress drawer body does NOT dismiss it
    let side_b = ui.bounds_of(kui_agent_chat_progress::key(base, "prg-side-scroll"));
    click_point(ui, side_b.origin.x + 150.0, side_b.origin.y + 420.0);
    progress_frame(s, ui, dl, 390.0, 760.0);
    assert(s.panel_open);

    // Clicking on the left dimmed backdrop scrim dismisses the Progress drawer
    click_point(ui, 30.0, 400.0);
    progress_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.panel_open);
    // Mid-close fade: scrim is non-interactive while fading out
    kui_ui::advance_test_clock(0.06);
    progress_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "narrow-side-scrim")));
    // Settled closed
    kui_ui::advance_test_clock(0.40);
    progress_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "prg-side-scroll")));
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "prg-open-btn")));

    // Reopen mobile Progress drawer via prg-open-btn, then close with Escape
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "prg-open-btn")));
    progress_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    progress_frame(s, ui, dl, 390.0, 760.0);
    assert(s.panel_open);
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "narrow-side-scrim")));

    kui_ui::press_key(ui, "Escape");
    progress_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.panel_open);
}

// 4. Earlier steps fold, tool trace fold, real clipboard copy + toast, and clickable Outputs card
fn test_earlier_steps_tool_traces_clipboard_and_outputs() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_progress::new("acp-int");
    let base = kui_ui::eid_hash("acp-int");

    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.show_earlier_steps);
    assert(!kui_ui::drawlist_has_text(dl, "Read last twelve call notes in Notion"));

    // Expand `3 earlier steps` via pro_fold
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "earlier-steps-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.show_earlier_steps);
    kui_ui::advance_test_clock(0.40);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Hide earlier steps"));
    assert(kui_ui::drawlist_has_text(dl, "Read last twelve call notes in Notion"));
    assert(kui_ui::drawlist_has_text(dl, "Match attendees with Team Directory"));
    assert(kui_ui::drawlist_has_text(dl, "Connect Slack approval webhook"));

    // Collapse & expand Outputs section
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "sec-outputs-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.sec_outputs_open);
    assert(!kui_ui::drawlist_has_text(dl, "Northwind: follow-up"));

    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "sec-outputs-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.40);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.sec_outputs_open);
    assert(kui_ui::drawlist_has_text(dl, "Northwind: follow-up"));

    // Open tool trace (`tc-notion`) via click + pro_fold
    let notion_head = kui_agent_chat_progress::key2(base, "tclc-head-", "tc-notion");
    assert(!s.is_tool_expanded("tc-notion"));
    assert(!kui_ui::drawlist_has_text(dl, "ARGUMENTS"));
    assert(kui_ui::click_eid(ui, notion_head));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_tool_expanded("tc-notion"));
    kui_ui::advance_test_clock(0.40);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "ARGUMENTS"));
    assert(kui_ui::drawlist_has_text(dl, "RESULT"));
    assert(kui_ui::drawlist_has_text(dl, "Sales call notes"));

    // Copy Arguments writes real JSON to clipboard and triggers timed toast
    let copy_args_id = kui_agent_chat_progress::key2(base, "copy-args-", "tc-notion");
    assert(kui_ui::click_eid(ui, copy_args_id));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(find(kui::clipboard_read(ui), "Sales call notes") >= 0);
    assert(ui.clipboard_pending);
    assert(s.copied_key == "tc-notion-args");
    kui_ui::advance_test_clock(0.15);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Copied arguments"));

    // Copy Result writes real JSON to clipboard
    let copy_res_id = kui_agent_chat_progress::key2(base, "copy-res-", "tc-notion");
    assert(kui_ui::click_eid(ui, copy_res_id));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(find(kui::clipboard_read(ui), "pages_matched") >= 0);
    assert(s.copied_key == "tc-notion-res");

    // Toast auto-dismisses after 2.60s
    kui_ui::advance_test_clock(2.80);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Copied result"));

    // Click Output row 1 ("Team Directory") -> promotes to featured card & emits OutputOpened
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_progress::key(base, "out-row"), 1)));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.featured_output == 1);
    assert(kui_ui::drawlist_has_text(dl, "Team Directory · Meetings"));
    let row_ev_ok = match s.events[0] {
        OutputOpened ev => ev.id == "out-directory",
        _ => false,
    };
    assert(row_ev_ok);

    // Click Featured Output card -> emits OutputOpened + Navigate("Folders") + timed toast
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "featured-output")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 2);
    let feat_open_ok = match s.events[0] {
        OutputOpened ev => ev.id == "out-directory",
        _ => false,
    };
    let feat_nav_ok = match s.events[1] {
        Navigate ev => ev.label == "Folders",
        _ => false,
    };
    assert(feat_open_ok && feat_nav_ok);
    kui_ui::advance_test_clock(0.15);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Opened Team Directory"));
}

// 5. Floating popovers (zero layout jump), persistent InlineMulti composer, multi-turn send & live simulation
fn test_composer_popovers_multiline_followup_and_live_simulation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_progress::new("acp-cmp");
    let base = kui_ui::eid_hash("acp-cmp");

    progress_frame(s, ui, dl, 1280.0, 760.0);
    let comp_y_before = ui.bounds_of(s.composer_editor.id).origin.y;

    // Open Add popover -> MUST float without shifting composer Y
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-plus")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.open_popover == kui_agent_chat_progress::ComposerPopover.Add);
    assert(kui_ui::drawlist_has_text(dl, "Add to the chat"));
    let comp_y_with_pop = ui.bounds_of(s.composer_editor.id).origin.y;
    assert(abs(comp_y_before - comp_y_with_pop) < 0.5);

    // Click "Reference Notion page" -> inserts "@notion " into editor
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key2(base, "add-opt-", "notion")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.open_popover == kui_agent_chat_progress::ComposerPopover.None);
    assert(s.composer_editor.value == "@notion ");

    // Select Approval policy -> AutoSafe
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-approval")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_progress::key(base, "pol-opt"), 1)));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.approval_policy == kui_agent_chat_progress::ApprovalPolicy.AutoSafe);

    // Select Model -> Claude Sonnet 4.5
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-model")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_chat_progress::key(base, "mdl-opt"), 1)));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_model == "Claude Sonnet 4.5");

    // Focus composer, type multiline text with Shift+Return, then submit via Cmd+Return
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Send recap");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return", true); // Shift+Return inserts newline, does NOT submit
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 8);
    assert(s.composer_editor.value == "@notion Send recap\n");

    kui_ui::type_text(ui, "with Q3 pricing");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return", false, false, true); // Cmd+Return submits!
    progress_frame(s, ui, dl, 1280.0, 760.0);

    // Follow-up #1 appended: 8 + 3 = 11 turns, 6 steps, composer cleared, running!
    assert(s.turns.len == 11);
    assert(s.steps.len == 6);
    assert(s.composer_editor.value.len == 0);
    assert(s.running && !s.paused);
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "ccc-stop")));
    assert(s.events.len == 2);
    let sent_ok = match s.events[0] {
        MessageSent ev => ev.text == "@notion Send recap\nwith Q3 pricing",
        _ => false,
    };
    assert(sent_ok);
    // Live tool call interpolates user prompt into args!
    let args_ok = match s.turns[9] {
        ToolCall t => t.call.name == "slack.post_draft"
            && t.call.status == kui_agent_chat_progress::ToolCallStatus.Running
            && find(t.call.args, "@notion Send recap\\nwith Q3 pricing") >= 0,
        _ => false,
    };
    assert(args_ok);

    // Pause mid-run via ccc-stop -> top bar shows Paused + Resume
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-stop")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.running && s.paused);
    assert(kui_ui::drawlist_has_text(dl, "Paused"));
    assert(kui_ui::drawlist_has_text(dl, "Resume"));

    // Resume via top-bar button & advance simulation to completion (3 non-earlier steps * 1300ms = 3900ms)
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "bar-run-toggle")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.running && !s.paused);
    kui_ui::advance_test_clock(4.20);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.running && !s.paused);
    let done_all, total_all = s.step_counts();
    assert(done_all == 6 && total_all == 6);
    let tc_done_ok = match s.turns[9] {
        ToolCall t => t.call.status == kui_agent_chat_progress::ToolCallStatus.Success && t.call.duration == "1.4s",
        _ => false,
    };
    assert(tc_done_ok);

    // Send follow-up #2 via Send button -> appends 3 more turns (11 + 3 = 14) without overwriting #1
    s.composer_editor.set_text("Also copy Maya on the draft");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-send")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 14);
    assert(s.composer_editor.value.len == 0);
    let first_still_there = match s.turns[8] {
        UserBubble u => u.text == "@notion Send recap\nwith Q3 pricing",
        _ => false,
    };
    let second_there = match s.turns[11] {
        UserBubble u => u.text == "Also copy Maya on the draft",
        _ => false,
    };
    assert(first_still_there && second_there);

    // Voice dictation toggle populates sample prompt when stopping on empty editor
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-mic")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.voice_recording);
    assert(kui_ui::drawlist_has_text(dl, "Listening…"));

    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "ccc-mic")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.voice_recording);
    assert(s.composer_editor.value == "Send the updated Northwind follow-up test to Slack.");
}

// 6. Keyboard shortcuts, Loading/Empty states, reduced motion, zh locale & session isolation
fn test_shortcuts_loading_empty_reduced_motion_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_chat_progress::new("acp-kb");
    let base = kui_ui::eid_hash("acp-kb");
    progress_frame(s, ui, dl, 1280.0, 760.0);

    // `e` toggles earlier steps (snaps immediately under reduced_motion!)
    kui_ui::press_key(ui, "e");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.show_earlier_steps);
    assert(kui_ui::drawlist_has_text(dl, "Read last twelve call notes in Notion"));

    // `p` and `[` toggle Progress side panel (snaps immediately under reduced_motion!)
    kui_ui::press_key(ui, "p");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.panel_open);
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "desktop-side-wrap")));

    kui_ui::press_key(ui, "[");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.panel_open);
    assert(abs(ui.bounds_of(kui_agent_chat_progress::key(base, "desktop-side-wrap")).size.width - 300.0) < 0.5);

    // `j` / `k` / `Return` navigate and toggle tool call traces
    kui_ui::press_key(ui, "j");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.kb_nav_active && s.focused_tool_idx == 1); // tc-drive
    kui_ui::press_key(ui, "Return");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_tool_expanded("tc-drive"));
    kui_ui::press_key(ui, "k");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.focused_tool_idx == 0); // tc-notion

    // `r` replays progress, `Escape` stops it (cascade!)
    kui_ui::press_key(ui, "r");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.running);
    kui_ui::press_key(ui, "Escape");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.running && s.paused);

    // `/` focuses composer editor
    kui_ui::press_key(ui, "/");
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(s.composer_editor.id));
    ui.clear_focus();

    // Loading state wins over Empty state & blocks submission
    s.set_empty(true);
    s.set_loading(true);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "No chats yet"));
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "prg-ctrl-btn")));
    assert(!s.send_message("Blocked while loading"));

    // Empty state: "No chats yet", "Start a chat" CTA, "No steps yet", omits Outputs & Used sections
    s.set_loading(false);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No chats yet"));
    assert(kui_ui::drawlist_has_text(dl, "Start a chat"));
    assert(kui_ui::drawlist_has_text(dl, "No steps yet"));
    assert(!kui_ui::drawlist_has_text(dl, "Outputs"));
    assert(!kui_ui::drawlist_has_text(dl, "Used in this session"));
    assert(!kui_ui::drawlist_has_text(dl, "Pinned"));
    assert(!s.send_message("Blocked while empty"));
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "empty-start-chat")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    let empty_nav_ok = match s.events[0] {
        Navigate ev => ev.label == "New chat",
        _ => false,
    };
    assert(empty_nav_ok);

    // Chinese localization
    s.set_empty(false);
    ui.chinese = true;
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "进度"));
    assert(kui_ui::drawlist_has_text(dl, "产出文件"));
    assert(kui_ui::drawlist_has_text(dl, "本次会话使用"));
    assert(kui_ui::drawlist_has_text(dl, "请求审批"));
    ui.chinese = false;

    // Session isolation across demo() preview_slot 0 and preview_slot 1
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl0, "3 earlier steps"));
    assert(kui_ui::drawlist_has_text(dl1, "3 earlier steps"));

    // Mutate slot 0 only (expand earlier steps & close Progress panel)
    let demo_base = kui_ui::eid_hash("agent-chat-progress");
    assert(kui_ui::click_eid(ui0, kui_agent_chat_progress::key(demo_base, "earlier-steps-btn")));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl0, "Hide earlier steps"));

    // Slot 1 remains completely untouched!
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl1, "3 earlier steps"));
    assert(!kui_ui::drawlist_has_text(dl1, "Hide earlier steps"));
}

// 7. Exact layout geometry, zero-overlap verification, responsive 720px threshold, prg-ctrl-btn & dark mode
fn test_layout_geometry_breakpoints_ctrl_button_and_dark_mode() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui);
    kui::sync_theme_to_ui(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    var s = kui_agent_chat_progress::new("acp-geo");
    let base = kui_ui::eid_hash("acp-geo");
    let shell_base = kui_agent_chat_progress::key(base, "shell");

    progress_frame(s, ui, dl, 1280.0, 760.0);
    progress_frame(s, ui, dl, 1280.0, 760.0);

    // Tool call card head height = 44px with Align.Baseline intact
    let tc_head_b = ui.bounds_of(kui_agent_chat_progress::key2(base, "tclc-head-", "tc-notion"));
    assert(tc_head_b.size.height >= 43.5 && tc_head_b.size.height <= 46.0);

    // Side panel top controls align with Progress header and never overlap
    let side_b = ui.bounds_of(kui_agent_chat_progress::key(base, "prg-side-scroll"));
    let prog_btn_b = ui.bounds_of(kui_agent_chat_progress::key(base, "sec-progress-btn"));
    let ctrl_b = ui.bounds_of(kui_agent_chat_progress::key(base, "prg-ctrl-btn"));
    let close_b = ui.bounds_of(kui_agent_chat_progress::key(base, "prg-close-btn"));
    assert(abs(prog_btn_b.origin.y - close_b.origin.y) < 2.0);
    assert(prog_btn_b.origin.x + prog_btn_b.size.width < ctrl_b.origin.x);
    assert(ctrl_b.origin.x + ctrl_b.size.width <= close_b.origin.x);
    assert(close_b.origin.x + close_b.size.width <= side_b.origin.x + side_b.size.width);

    // Featured output card fits horizontally inside 300px side panel and has height >= 132px
    let feat_b = ui.bounds_of(kui_agent_chat_progress::key(base, "featured-output"));
    assert(feat_b.size.height >= 132.0);
    assert(feat_b.origin.x >= side_b.origin.x && feat_b.origin.x + feat_b.size.width <= side_b.origin.x + side_b.size.width + 0.5);

    // Expanding 3 earlier steps pushes Outputs section downward without overlap
    let out_y_before = ui.bounds_of(kui_agent_chat_progress::key(base, "sec-outputs-btn")).origin.y;
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "earlier-steps-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.45);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    let out_y_after = ui.bounds_of(kui_agent_chat_progress::key(base, "sec-outputs-btn")).origin.y;
    assert(out_y_after > out_y_before + 60.0);

    // Side panel prg-ctrl-btn cycles Replay -> Pause -> Resume
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "prg-ctrl-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.running && !s.paused);
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "prg-ctrl-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.running && s.paused);
    assert(kui_ui::click_eid(ui, kui_agent_chat_progress::key(base, "prg-ctrl-btn")));
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.running && !s.paused);
    // Let replay finish (2 non-earlier steps * 1300ms = 2600ms)
    kui_ui::advance_test_clock(2.80);
    progress_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.running && !s.paused);
    let done_n, total_n = s.step_counts();
    assert(done_n == 5 && total_n == 5);

    // Responsive 720px container breakpoint:
    // At 960px with 272px sidebar -> page_w = 678 < 720 -> narrow overlay drawer
    progress_frame(s, ui, dl, 960.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    progress_frame(s, ui, dl, 960.0, 760.0);
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "narrow-side-scrim")));
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "desktop-side-wrap")));

    // Collapsing AppShell sidebar to 48px icon rail at 960px -> page_w = 902 >= 720 -> inline 300px panel!
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "toggle-side")));
    progress_frame(s, ui, dl, 960.0, 760.0);
    kui_ui::advance_test_clock(0.50);
    progress_frame(s, ui, dl, 960.0, 760.0);
    assert(s.shell.sidebar_collapsed);
    assert(!has_node_eid(ui, kui_agent_chat_progress::key(base, "narrow-side-scrim")));
    assert(has_node_eid(ui, kui_agent_chat_progress::key(base, "desktop-side-wrap")));
    assert(abs(ui.bounds_of(kui_agent_chat_progress::key(base, "desktop-side-wrap")).size.width - 300.0) < 1.0);

    // Mobile 390px: overlay drawer fits completely inside viewport
    progress_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    progress_frame(s, ui, dl, 390.0, 760.0);
    let mob_side_b = ui.bounds_of(kui_agent_chat_progress::key(base, "prg-side-scroll"));
    assert(mob_side_b.origin.x >= 0.0 && mob_side_b.origin.x + mob_side_b.size.width <= 390.0);
}
