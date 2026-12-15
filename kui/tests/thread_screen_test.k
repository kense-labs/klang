import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_thread;

fn thread_frame(
    s: kui_agent_thread::AgentThreadScreen&,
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

fn test_sample_conversation_decisions_and_helpers() {
    // 1. Sample conversation parity with Rust agent_thread.rs unit test
    let msgs = kui_agent_thread::sample_thread_messages();
    assert(msgs.len == 5);
    let m0_ok = match msgs[0] {
        User u => u.status == kui_agent_thread::UserMessageStatus.Sent && u.id == "m1",
        _ => false,
    };
    assert(m0_ok);

    let m1_ok = match msgs[1] {
        Agent a => {
            if a.at != "5:21 AM" || a.parts.len != 4 { false }
            else {
                match a.parts[0] {
                    Tools tg => tg.calls.len == 3 && tg.id == "tg-1",
                    _ => false,
                }
            }
        },
        _ => false,
    };
    assert(m1_ok);

    let m3_ok = match msgs[3] {
        Agent a => {
            if a.at != "8:01 AM" || a.parts.len != 3 { false }
            else {
                match a.parts[2] {
                    Artifacts arts => arts.names.len == 2 && arts.names[0] == "load-test-results.csv",
                    _ => false,
                }
            }
        },
        _ => false,
    };
    assert(m3_ok);

    // 2. Sample decisions & ThreadTaskCard progress parity with Rust unit test
    let decs = kui_agent_thread::sample_thread_decisions();
    assert(decs.len == 2);
    assert(!decs[0].is_approval && decs[0].options.len == 3 && decs[0].options[0].recommended);
    assert(decs[1].is_approval && decs[1].facts.len == 3);

    let card = kui_agent_thread::make_task_card(
        "migration", "API migration", "Moving our own apps",
        1, 4, kui_agent_thread::ThreadRingTone.Orange, false,
    );
    assert(abs(card.progress() - 0.25) < 0.0001);
    let done_card = kui_agent_thread::make_task_card(
        "done", "Done task", "Complete",
        1, 4, kui_agent_thread::ThreadRingTone.Green, true,
    );
    assert(abs(done_card.progress() - 1.0) < 0.0001);
    let empty_card = kui_agent_thread::make_task_card(
        "zero", "Zero", "Pending", 0, 0, kui_agent_thread::ThreadRingTone.Amber, false,
    );
    assert(abs(empty_card.progress()) < 0.0001);

    // 3. Defaults & ApprovalOutcome.Edited equality
    let s = kui_agent_thread::new("agent-thread");
    assert(s.connection == kui_agent_thread::ThreadConnection.Online);
    assert(s.approval_policy == kui_agent_thread::ApprovalPolicy.RequestApproval);
    assert(s.dock_state == kui_agent_thread::DockState.Hidden);
    assert(!s.shell.panel_open);
    assert(!s.shell.side_cards);
    assert(abs(s.shell.panel_width - 340.0) < 0.1);
    assert(s.shell.active_nav == 0);
    assert(kui_agent_thread::approval_outcome_eq(
        kui_agent_thread::approval_edited("cap 5%"),
        kui_agent_thread::approval_edited("cap 5%"),
    ));
    assert(!kui_agent_thread::approval_outcome_eq(
        kui_agent_thread::approval_edited("cap 5%"),
        kui_agent_thread::approval_edited("cap 10%"),
    ));

    // 4. Case-insensitive file extension helpers
    let p = kui::pro_palette();
    assert(kui_agent_thread::thread_file_svg("LOAD-TEST.CSV") == kui_agent_thread::THREAD_SHEET_SVG);
    assert(kui_agent_thread::thread_file_svg("report.XLSX ") == kui_agent_thread::THREAD_SHEET_SVG);
    assert(kui_agent_thread::thread_file_svg("config.TOML") == kui_agent_thread::THREAD_CODE_SVG);
    assert(kui_agent_thread::thread_file_svg("schema.JSON") == kui_agent_thread::THREAD_CODE_SVG);
    assert(kui_agent_thread::thread_file_svg("worker.TS") == kui_agent_thread::THREAD_CODE_SVG);
    assert(kui_agent_thread::thread_file_svg("design.MD") == kui_agent_thread::THREAD_DOC_SVG);
    let _ = kui_agent_thread::thread_file_tint("LOAD-TEST.CSV", p);
}

fn test_multi_turn_composer_streaming_stop_and_popovers() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);

    var s = kui_agent_thread::new("agent-thread");
    let base = kui_ui::eid_hash("agent-thread");

    // Initial render: panel closed, header visible ("9" / "running" / "5" / "need you")
    thread_frame(s, ui, dl);
    assert(!s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "running"));
    assert(kui_ui::drawlist_has_text(dl, "need you"));
    assert(kui_ui::drawlist_has_text(dl, "Fieldwork"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Verify floating composer popover does NOT shift composer layout flow!
    let comp_y_before = ui.bounds_of(s.composer_editor.id).origin.y;
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "composer-plus")));
    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    thread_frame(s, ui, dl);
    assert(s.active_popover == kui_agent_thread::ComposerPopover.AddMenu);
    assert(kui_ui::drawlist_has_text(dl, "Add to the chat"));
    let comp_y_with_pop = ui.bounds_of(s.composer_editor.id).origin.y;
    assert(abs(comp_y_before - comp_y_with_pop) < 0.5);

    // Attach staging-config.toml via AddMenu + add one failed attachment to test filtering
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "add-file-item")));
    thread_frame(s, ui, dl);
    assert(s.active_popover == kui_agent_thread::ComposerPopover.None);
    assert(s.attachments.len == 1 && s.attachments[0].name == "staging-config.toml");

    var failed_att = kui_agent_thread::attachment_ready("broken.bin", "0 KB");
    failed_att.failed = true;
    s.attachments.push(failed_att);
    assert(s.attachments.len == 2);

    // Type arbitrary prompt #1 with Shift+Return newline, then submit via Return
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Roll out canary");
    thread_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return", true); // Shift+Enter inserts newline, does NOT send!
    thread_frame(s, ui, dl);
    assert(s.messages.len == 5);
    assert(s.composer_editor.value == "Roll out canary\n");

    kui_ui::type_text(ui, "to staging-us-east");
    thread_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return", false); // Enter submits!
    thread_frame(s, ui, dl);

    // User turn + streaming Agent turn appended; failed attachment filtered out; composer cleared
    assert(s.messages.len == 7);
    assert(s.composer_editor.value.len == 0);
    assert(s.attachments.len == 0);
    assert(s.is_streaming());
    assert(s.events.len == 1);
    let send_ok = match s.events[0] {
        Send ev => ev.text == "Roll out canary\nto staging-us-east" && ev.attachments.len == 1 && ev.attachments[0].name == "staging-config.toml",
        _ => false,
    };
    assert(send_ok);
    // Stop button replaces Send button while streaming
    assert(ui.bounds_of(kui_agent_thread::key(base, "composer-stop")).size.width > 20.0);

    // Mid-stream check (300ms): partial prefix rendered, still streaming
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl);
    assert(s.is_streaming());
    let mid_len = match s.messages[6] {
        Agent a => match a.parts[1] { Text t => t.text.len, _ => 0 },
        _ => 0,
    };
    assert(mid_len > 0 && mid_len < s.stream_target.len);

    // Complete stream (>880ms): finishes and auto-expands decision dock
    kui_ui::advance_test_clock(0.70);
    thread_frame(s, ui, dl);
    assert(!s.is_streaming());
    assert(s.dock_state == kui_agent_thread::DockState.Expanded);
    let full_len = match s.messages[6] {
        Agent a => match a.parts[1] { Text t => t.text.len, _ => 0 },
        _ => 0,
    };
    assert(full_len == s.stream_target.len);

    // Consecutive turn #2 via Send button, then Stop mid-stream
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Check replay cursor lag");
    thread_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "composer-send")));
    thread_frame(s, ui, dl);
    assert(s.messages.len == 9 && s.is_streaming());

    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "composer-stop")));
    thread_frame(s, ui, dl);
    assert(!s.is_streaming());
    let stopped_ok = match s.messages[8] {
        Agent a => !a.streaming && a.stopped,
        _ => false,
    };
    assert(stopped_ok);
    assert(kui_ui::drawlist_has_text(dl, "Stopped"));
    assert(s.events.len == 1);
    let stop_ev_ok = match s.events[0] { Stop => true, _ => false };
    assert(stop_ev_ok);

    // Consecutive turn #3 works independently too!
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Verify third consecutive turn");
    thread_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return", false);
    thread_frame(s, ui, dl);
    assert(s.messages.len == 11 && s.is_streaming());
    kui_ui::advance_test_clock(0.95);
    thread_frame(s, ui, dl);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "Verify third consecutive turn"));

    // Scroll back to top and toggle historical tool group `tg-1` with pro_fold
    ui.state_of(kui_agent_thread::key(base, "thread-scroll")).scroll_y = 0.0;
    thread_frame(s, ui, dl);
    assert(!s.is_tool_expanded("tg-1"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::tools_toggle_eid(base, "tg-1")));
    thread_frame(s, ui, dl);
    assert(s.is_tool_expanded("tg-1"));
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Read Northwind Q4 priorities and backlog"));

    // Toggle `tg-1` closed again
    assert(kui_ui::click_eid(ui, kui_agent_thread::tools_toggle_eid(base, "tg-1")));
    thread_frame(s, ui, dl);
    assert(!s.is_tool_expanded("tg-1"));

    kui_ui::set_test_clock(false);
}

fn test_offline_queue_flush_and_retry_flows() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_thread::new("agent-thread")
        .with_connection(kui_agent_thread::ThreadConnection.Offline);
    let base = kui_ui::eid_hash("agent-thread");

    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Offline – messages wait to send"));

    // Sending offline queues user message without triggering an agent reply
    assert(s.send_prompt("Queue while offline"));
    assert(s.messages.len == 6);
    assert(!s.is_streaming());
    let queued_ok = match s.messages[5] {
        User u => u.status == kui_agent_thread::UserMessageStatus.Queued,
        _ => false,
    };
    assert(queued_ok);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Waiting to send"));

    // Clicking "Retry now" returns Online, flushes Queued -> Sent, emits Send + Reconnect
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "banner-retry")));
    thread_frame(s, ui, dl);
    assert(s.connection == kui_agent_thread::ThreadConnection.Online);
    let flushed_ok = match s.messages[5] {
        User u => u.status == kui_agent_thread::UserMessageStatus.Sent,
        _ => false,
    };
    assert(flushed_ok);
    assert(s.events.len == 2);
    let ev0_send = match s.events[0] { Send ev => ev.text == "Queue while offline", _ => false };
    let ev1_rec = match s.events[1] { Reconnect => true, _ => false };
    assert(ev0_send && ev1_rec);

    // Reconnecting banner text
    s.set_connection(kui_agent_thread::ThreadConnection.Reconnecting);
    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Reconnecting… 5s"));
    s.set_connection(kui_agent_thread::ThreadConnection.Online);

    // Failed user message Retry + ThreadPart.Error Retry
    var err_parts: kui_agent_thread::ThreadPart[..5] = [];
    err_parts.push(kui_agent_thread::ThreadPart.Error {
        text: kui_agent_thread::buf128("Upstream timeout contacting cluster"),
        retryable: true,
    });
    var custom_msgs: kui_agent_thread::ThreadMessage[..16] = [];
    custom_msgs.push(kui_agent_thread::user_message("u-fail", "Failed ping", kui_agent_thread::UserMessageStatus.Failed));
    custom_msgs.push(kui_agent_thread::ThreadMessage.Agent {
        id: kui_agent_thread::buf24("a-err"),
        at: kui_agent_thread::buf24("8:05 AM"),
        parts: err_parts,
        streaming: false,
        stopped: false,
    });
    var s2 = kui_agent_thread::new("thread-err").with_messages(custom_msgs);
    let base2 = kui_ui::eid_hash("thread-err");
    thread_frame(s2, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Not sent"));
    assert(kui_ui::drawlist_has_text(dl, "Upstream timeout contacting cluster"));

    assert(kui_ui::click_eid(ui, kui_agent_thread::retry_msg_eid(base2, "u-fail")));
    thread_frame(s2, ui, dl);
    let retried_user = match s2.messages[0] {
        User u => u.status == kui_agent_thread::UserMessageStatus.Sent,
        _ => false,
    };
    assert(retried_user && s2.events.len == 1);
    let r_ev0 = match s2.events[0] { Retry r => r.id == "u-fail", _ => false };
    assert(r_ev0);

    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base2, "err-retry", "a-err", 0)));
    thread_frame(s2, ui, dl);
    assert(s2.events.len == 1);
    let r_ev1 = match s2.events[0] { Retry r => r.id == "a-err", _ => false };
    assert(r_ev1);

    kui_ui::set_test_clock(false);
}

fn test_decision_dock_custom_answer_and_inline_approval_editing() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    // Seed thread with an Asked part linked to "ingest-queue" + dock expanded
    var asked_parts: kui_agent_thread::ThreadPart[..5] = [];
    asked_parts.push(kui_agent_thread::ThreadPart.Asked {
        id: kui_agent_thread::buf24("ingest-queue"),
        question: kui_agent_thread::buf96("Which queue should the ingest service use?"),
        answered: false,
    });
    var init_msgs: kui_agent_thread::ThreadMessage[..16] = [];
    init_msgs.push(kui_agent_thread::ThreadMessage.Agent {
        id: kui_agent_thread::buf24("a-ask"),
        at: kui_agent_thread::buf24("8:02 AM"),
        parts: asked_parts,
        streaming: false,
        stopped: false,
    });

    var s = kui_agent_thread::new("agent-thread")
        .with_messages(init_msgs)
        .with_dock_open(true);
    let base = kui_ui::eid_hash("agent-thread");

    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl);
    assert(s.dock_state == kui_agent_thread::DockState.Expanded);
    assert(kui_ui::drawlist_has_text(dl, "1 of 2"));
    assert(kui_ui::drawlist_has_text(dl, "· waiting"));

    // Navigate next & prev in decision dock
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "dock-next")));
    thread_frame(s, ui, dl);
    assert(s.dock_index == 1);
    assert(kui_ui::drawlist_has_text(dl, "2 of 2"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "dock-prev")));
    thread_frame(s, ui, dl);
    assert(s.dock_index == 0);

    // Answer decision 0 via custom "Something else…" editor + circular ArrowUp send button
    ui.set_focus(s.custom_answer_editor.id, false);
    kui_ui::type_text(ui, "NATS JetStream");
    thread_frame(s, ui, dl);
    assert(ui.bounds_of(kui_agent_thread::key(base, "dock-custom-send")).size.width > 20.0);
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "dock-custom-send")));
    thread_frame(s, ui, dl);

    assert(s.decisions.len == 1 && s.needs_count == 4);
    assert(s.custom_answer_editor.value.len == 0);
    let decide_ok = match s.events[0] {
        Decide d => d.decision_id == "ingest-queue" && d.answer == "NATS JetStream",
        _ => false,
    };
    assert(decide_ok);
    // Asked part updated to answered == true!
    let asked_done = match s.messages[0] {
        Agent a => match a.parts[0] { Asked ak => ak.answered, _ => false },
        _ => false,
    };
    assert(asked_done);
    assert(kui_ui::drawlist_has_text(dl, "· answered below"));
    assert(kui_ui::drawlist_has_text(dl, "NATS JetStream"));

    // Click Later -> minimizes dock, emits Later; click Show -> expands; Approve -> hides dock
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "dock-later")));
    thread_frame(s, ui, dl);
    assert(s.dock_state == kui_agent_thread::DockState.Minimized);
    assert(kui_ui::drawlist_has_text(dl, "1 decision waiting"));
    let later_ok = match s.events[0] { Later l => l.decision_id == "staging-deploy", _ => false };
    assert(later_ok);

    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "dock-show-btn")));
    thread_frame(s, ui, dl);
    assert(s.dock_state == kui_agent_thread::DockState.Expanded);
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "dock-appr-ok")));
    thread_frame(s, ui, dl);
    assert(s.decisions.len == 0 && s.dock_state == kui_agent_thread::DockState.Hidden);

    // Inline approval Edit with custom edited_note + "Save & approve"
    ui.reduced_motion = true;
    assert(s.send_prompt("Prepare deploy gate"));
    thread_frame(s, ui, dl);
    let reply_idx = s.messages.len - 1;
    let reply_id = match s.messages[reply_idx] {
        Agent a => a.id,
        _ => kui_agent_thread::buf24(""),
    };

    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base, "appr-edit", reply_id, 2)));
    thread_frame(s, ui, dl);
    assert(s.editing_approval_id.len > 0);
    assert(ui.is_focused(s.inline_edit_editor.id));

    kui_ui::type_text(ui, "cap 5% canary");
    thread_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base, "appr-save", reply_id, 2)));
    thread_frame(s, ui, dl);

    assert(s.editing_approval_id.len == 0);
    assert(s.events.len == 1);
    let appr_ok = match s.events[0] {
        ApprovalAction aa => kui_agent_thread::approval_outcome_eq(
            aa.outcome,
            kui_agent_thread::approval_edited("cap 5% canary"),
        ),
        _ => false,
    };
    assert(appr_ok);
    assert(kui_ui::drawlist_has_text(dl, "Edited: cap 5% canary"));

    // Also test inline Skip and Approve outcomes + inline_edit_editor Escape cancel
    assert(s.send_prompt("Second approval check"));
    thread_frame(s, ui, dl);
    let r2_id = match s.messages[s.messages.len - 1] {
        Agent a => a.id,
        _ => kui_agent_thread::buf24(""),
    };
    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base, "appr-edit", r2_id, 2)));
    thread_frame(s, ui, dl);
    assert(s.editing_approval_id.len > 0 && ui.is_focused(s.inline_edit_editor.id));
    kui_ui::press_key(ui, "Escape");
    thread_frame(s, ui, dl);
    assert(s.editing_approval_id.len == 0);
    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base, "appr-skip", r2_id, 2)));
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Skipped"));

    assert(s.send_prompt("Third approval check"));
    thread_frame(s, ui, dl);
    let r3_id = match s.messages[s.messages.len - 1] {
        Agent a => a.id,
        _ => kui_agent_thread::buf24(""),
    };
    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base, "appr-ok", r3_id, 2)));
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Approved"));

    // Test clicking unanswered Asked row (OpenInbox fallback when not in dock)
    var ask2_parts: kui_agent_thread::ThreadPart[..5] = [];
    ask2_parts.push(kui_agent_thread::ThreadPart.Asked {
        id: kui_agent_thread::buf24("orphan-ask"),
        question: kui_agent_thread::buf96("Which region for failover?"),
        answered: false,
    });
    var ask2_msgs: kui_agent_thread::ThreadMessage[..16] = [];
    ask2_msgs.push(kui_agent_thread::ThreadMessage.Agent {
        id: kui_agent_thread::buf24("a-orphan"),
        at: kui_agent_thread::buf24("8:10 AM"),
        parts: ask2_parts,
        streaming: false,
        stopped: false,
    });
    var s_ask = kui_agent_thread::new("ask-fallback").with_messages(ask2_msgs);
    let base_ask = kui_ui::eid_hash("ask-fallback");
    thread_frame(s_ask, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base_ask, "asked", "a-orphan", 0)));
    thread_frame(s_ask, ui, dl);
    assert(s_ask.events.len == 1);
    let ask_fb_ok = match s_ask.events[0] {
        OpenInbox oi => oi.has_item && oi.item_id == "orphan-ask",
        _ => false,
    };
    assert(ask_fb_ok);

    kui_ui::set_test_clock(false);
}

fn test_work_tabs_mobile_sheet_away_models_voice_and_jump_pill() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var mdls: kui_agent_thread::ThreadModelOption[..6] = [];
    mdls.push(kui_agent_thread::model_option("sonnet", "Claude Sonnet", "Claude"));
    mdls.push(kui_agent_thread::model_option("gpt5", "GPT-5", "OpenAI"));

    var s = kui_agent_thread::new("agent-thread")
        .with_away_card(true)
        .with_models(mdls);
    let base = kui_ui::eid_hash("agent-thread");

    // 1. Header "9 running" emits Navigate("Tasks"); away card renders
    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "While you were away"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "head-running")));
    thread_frame(s, ui, dl);
    let nav_tasks = match s.events[0] { Navigate n => n.label == "Tasks", _ => false };
    assert(nav_tasks);

    // Dismiss away card via "Mark as read"
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "away-mark-read")));
    thread_frame(s, ui, dl);
    assert(!s.show_away_card);

    // 2. Open task card + artifact pill -> verify work_tabs insertion order & multi-tab strip
    assert(kui_ui::click_eid(ui, kui_agent_thread::msg_part_eid(base, "tcard", "m2", 2)));
    thread_frame(s, ui, dl, 1280.0, 880.0);
    kui_ui::advance_test_clock(0.35);
    thread_frame(s, ui, dl, 1280.0, 880.0);
    assert(s.shell.panel_open);
    assert(s.work_tabs.len == 2 && s.active_work_tab == 0);
    let tab0_task = match s.work_tabs[0] { Task t => t.id == "dashboard", _ => false };
    let tab1_art = match s.work_tabs[1] { Artifact a => a.name == "load-test-results.csv", _ => false };
    assert(tab0_task && tab1_art);
    assert(kui_ui::drawlist_has_text(dl, "Show in Tasks"));
    assert(kui_ui::drawlist_has_text(dl, "Orchestrator"));

    // Click "Show in Tasks" -> emits ShowInTasks("dashboard") + Navigate("Tasks")
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "tp-show-in-tasks")));
    thread_frame(s, ui, dl, 1280.0, 880.0);
    assert(s.events.len == 2);
    let sit_ok = match s.events[0] { ShowInTasks st => st.task_id == "dashboard", _ => false };
    let sit_nav = match s.events[1] { Navigate n => n.label == "Tasks", _ => false };
    assert(sit_ok && sit_nav);

    // Clear decisions and click "Decide" in task pane -> OpenInbox fallback!
    s.decisions.clear();
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "tp-decide-btn")));
    thread_frame(s, ui, dl, 1280.0, 880.0);
    assert(s.events.len == 1);
    let open_inbox_ok = match s.events[0] { OpenInbox oi => !oi.has_item, _ => false };
    assert(open_inbox_ok);

    // Open second artifact pill -> appended in order
    assert(kui_ui::click_eid(ui, kui_agent_thread::artifact_pill_eid(base, "m4", 2, 1)));
    thread_frame(s, ui, dl, 1280.0, 880.0);
    assert(s.work_tabs.len == 3 && s.active_work_tab == 2);
    assert(kui_ui::drawlist_has_text(dl, "Northwind Ingest — Design & Replay Plan"));

    // Switch tab back to CSV artifact via tab strip & close tabs via close buttons
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_thread::key(base, "wtab"), 1)));
    thread_frame(s, ui, dl, 1280.0, 880.0);
    assert(s.active_work_tab == 1);
    assert(kui_ui::drawlist_has_text(dl, "Rate / min"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_thread::key(base, "wtab-close"), 2)));
    thread_frame(s, ui, dl, 1280.0, 880.0);
    assert(s.work_tabs.len == 2);

    // Close remaining work tabs -> panel closes cleanly & header reappears
    s.close_work_tab(1);
    s.close_work_tab(0);
    assert(s.work_tabs.len == 0 && !s.shell.panel_open);

    // 3. Model picker & Approval policy selector
    thread_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "composer-model-btn")));
    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    thread_frame(s, ui, dl);
    assert(s.active_popover == kui_agent_thread::ComposerPopover.ModelMenu);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_thread::key(base, "mdl-opt"), 1)));
    thread_frame(s, ui, dl);
    assert(s.selected_model == 1 && s.active_popover == kui_agent_thread::ComposerPopover.None);

    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "composer-approval")));
    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    thread_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_thread::key(base, "pol-opt"), 2)));
    thread_frame(s, ui, dl);
    assert(s.approval_policy == kui_agent_thread::ApprovalPolicy.FullAutonomy);

    // 4. Live voice recording timer (0:00 -> 0:05) + commit transcript
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "composer-mic")));
    thread_frame(s, ui, dl);
    assert(s.recording && kui_ui::drawlist_has_text(dl, "0:00"));
    kui_ui::advance_test_clock(5.0);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0:05"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "voice-commit")));
    thread_frame(s, ui, dl);
    assert(!s.recording && s.composer_editor.value == "Use Kafka with 24-hour retention and ship staging first.");

    // 5. Jump-to-latest pill
    s.show_jump_pill = true;
    thread_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Jump to latest"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "jump-latest")));
    thread_frame(s, ui, dl);
    assert(!s.show_jump_pill);

    // 6. Mobile viewport (<860): slide-over sheet + scrim non-interactive while closing!
    s.open_task_in_panel("ingest");
    thread_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    thread_frame(s, ui, dl, 390.0, 760.0);
    assert(s.mobile_panel_open);
    let card_w = ui.bounds_of(kui_agent_thread::key(base, "mobile-work-card")).size.width;
    assert(card_w > 280.0 && card_w <= 340.5);

    // Close mobile sheet and check mid-exit frame: scrim MUST NOT have an interactive node ID!
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "close-mobile-work")));
    thread_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.mobile_panel_open);
    kui_ui::advance_test_clock(0.05);
    thread_frame(s, ui, dl, 390.0, 760.0);
    let scrim_eid = kui_agent_thread::key(base, "mobile-work-scrim");
    var scrim_node_found = false;
    for node in ui.nodes {
        if node.eid == scrim_eid { scrim_node_found = true; }
    }
    assert(!scrim_node_found);

    // 7. Standalone mode (no AppShell sidebar) + slide-over work sheet + AppShell nav Navigate event
    var s_sa = kui_agent_thread::new("sa-thread").with_standalone(true);
    let base_sa = kui_ui::eid_hash("sa-thread");
    thread_frame(s_sa, ui, dl, 900.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Fieldwork"));
    assert(kui_ui::drawlist_has_text(dl, "running"));
    s_sa.open_task_in_panel("migration");
    thread_frame(s_sa, ui, dl, 900.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    thread_frame(s_sa, ui, dl, 900.0, 760.0);
    assert(s_sa.mobile_panel_open && kui_ui::drawlist_has_text(dl, "API migration"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base_sa, "close-mobile-work")));
    thread_frame(s_sa, ui, dl, 900.0, 760.0);
    assert(!s_sa.mobile_panel_open);

    // AppShell sidebar navigation click emits Navigate("Inbox")
    var s_nav = kui_agent_thread::new("nav-thread");
    let base_nav = kui_ui::eid_hash("nav-thread");
    let sh_base = kui_agent_thread::key(base_nav, "shell");
    thread_frame(s_nav, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(sh_base, 101))); // Inbox
    thread_frame(s_nav, ui, dl, 1280.0, 760.0);
    assert(s_nav.shell.active_nav == 1);
    assert(s_nav.events.len == 1);
    let nav_inbox = match s_nav.events[0] { Navigate n => n.label == "Inbox", _ => false };
    assert(nav_inbox);

    // Header "need you" opens dock when decisions exist, and falls back to OpenInbox + Navigate("Inbox") when empty
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base_nav, "head-needs")));
    thread_frame(s_nav, ui, dl, 1280.0, 760.0);
    assert(s_nav.dock_state == kui_agent_thread::DockState.Expanded);

    s_nav.decisions.clear();
    s_nav.dock_state = kui_agent_thread::DockState.Hidden;
    thread_frame(s_nav, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base_nav, "head-needs")));
    thread_frame(s_nav, ui, dl, 1280.0, 760.0);
    assert(s_nav.events.len == 2);
    let hn_oi = match s_nav.events[0] { OpenInbox oi => !oi.has_item, _ => false };
    let hn_nav = match s_nav.events[1] { Navigate n => n.label == "Inbox", _ => false };
    assert(hn_oi && hn_nav);

    kui_ui::set_test_clock(false);
}

fn test_keyboard_shortcuts_loading_empty_and_demo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_thread::new("agent-thread").with_dock_open(true);
    let base = kui_ui::eid_hash("agent-thread");
    thread_frame(s, ui, dl);

    // `/` focuses composer editor
    kui_ui::press_key(ui, "/");
    thread_frame(s, ui, dl);
    assert(ui.is_focused(s.composer_editor.id));
    ui.clear_focus();
    thread_frame(s, ui, dl);

    // `End` clears show_jump_pill
    s.show_jump_pill = true;
    kui_ui::press_key(ui, "End");
    thread_frame(s, ui, dl);
    assert(!s.show_jump_pill);

    // Key `4` on a 3-option decision focuses custom_answer_editor; Escape on custom_answer_editor minimizes dock
    kui_ui::press_key(ui, "4");
    thread_frame(s, ui, dl);
    assert(ui.is_focused(s.custom_answer_editor.id));
    kui_ui::press_key(ui, "Escape");
    thread_frame(s, ui, dl);
    assert(s.dock_state == kui_agent_thread::DockState.Minimized);
    s.dock_state = kui_agent_thread::DockState.Expanded;
    ui.clear_focus();
    thread_frame(s, ui, dl);

    // Dock navigation: Down -> Up -> Down -> Return selects option 1 ("AWS SQS + S3 archive")
    assert(s.dock_focus_row == 0);
    kui_ui::press_key(ui, "Down");
    thread_frame(s, ui, dl);
    assert(s.dock_focus_row == 1);
    kui_ui::press_key(ui, "Up");
    thread_frame(s, ui, dl);
    assert(s.dock_focus_row == 0);
    kui_ui::press_key(ui, "Down");
    thread_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    thread_frame(s, ui, dl);
    assert(s.decisions.len == 1);
    let dec_ev = match s.events[0] {
        Decide d => d.answer == "AWS SQS + S3 archive",
        _ => false,
    };
    assert(dec_ev);

    // Escape priority chain: popover -> minimize dock + Later -> stop streaming
    s.active_popover = kui_agent_thread::ComposerPopover.ApprovalMenu;
    kui_ui::press_key(ui, "Escape");
    thread_frame(s, ui, dl);
    assert(s.active_popover == kui_agent_thread::ComposerPopover.None);
    assert(s.dock_state == kui_agent_thread::DockState.Expanded);

    kui_ui::press_key(ui, "Escape");
    thread_frame(s, ui, dl);
    assert(s.dock_state == kui_agent_thread::DockState.Minimized);
    let esc_later = match s.events[0] { Later l => l.decision_id == "staging-deploy", _ => false };
    assert(esc_later);

    // Approval dock keyboard shortcut `1` approves
    s.dock_state = kui_agent_thread::DockState.Expanded;
    kui_ui::press_key(ui, "1");
    thread_frame(s, ui, dl);
    assert(s.decisions.len == 0 && s.dock_state == kui_agent_thread::DockState.Hidden);

    // Streaming + Escape stops streaming
    assert(s.send_prompt("Start live run"));
    thread_frame(s, ui, dl);
    assert(s.is_streaming());
    kui_ui::press_key(ui, "Escape");
    thread_frame(s, ui, dl);
    assert(!s.is_streaming());

    // Loading state blocks send_prompt and renders skeletons
    s.set_loading(true);
    assert(!s.send_prompt("Blocked while loading"));
    thread_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "running"));

    // Empty state renders "No chats yet" and CTA starts chat
    s.set_loading(false);
    s.set_empty(true);
    thread_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No chats yet"));
    assert(kui_ui::click_eid(ui, kui_agent_thread::key(base, "empty-start-chat")));
    thread_frame(s, ui, dl);
    assert(!s.empty && ui.is_focused(s.composer_editor.id));
    let start_ev = match s.events[0] { Navigate n => n.label == "New chat", _ => false };
    assert(start_ev);

    // Demo entry point smoke in Light/EN and Dark/ZH
    ui.begin_frame(1024.0, 640.0);
    let demo_el = kui_agent_thread::demo(ui);
    kui_ui::finish_frame(ui, dl, demo_el.idx);
    assert(kui_ui::drawlist_has_text(dl, "Orchestrator"));

    ui.chinese = true;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.begin_frame(1024.0, 640.0);
    let demo_zh = kui_agent_thread::demo(ui);
    kui_ui::finish_frame(ui, dl, demo_zh.idx);
    assert(kui_ui::drawlist_has_text(dl, "协调器"));

    kui::reset_theme();
    kui_ui::set_test_clock(false);
}
