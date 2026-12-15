import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_tool_calls;

fn tc_frame(s: kui_agent_tool_calls::AgentToolCallsScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_telemetry_and_default_tools_match_rust() {
    let calls = kui_agent_tool_calls::default_calls();
    var today: kui_agent_tool_calls::ToolCallRecord[..32] = [];
    for c in calls {
        if c.age_days <= 0 { today.push(c); }
    }
    let stats = kui_agent_tool_calls::summarize_calls(today);
    assert(stats.total == 15);
    assert(stats.failed == 2);
    assert(stats.waiting == 1);
    assert(stats.running == 1);
    assert(stats.success_pct == 87);
    assert(stats.has_avg && stats.avg_duration_ms == 2070);
    assert(kui_agent_tool_calls::format_duration_ms(2070) == "2.1s");
    assert(stats.total_tokens == 8930);
    assert(kui_agent_tool_calls::format_tokens_compact(1500000) == "1.5M");
    assert(kui_agent_tool_calls::format_tokens_compact(8930) == "8.9K");

    let tools = kui_agent_tool_calls::default_tools();
    assert(tools.len == 7);
    var slack_ask = false;
    var gmail_paused = false;
    for t in tools {
        if t.id == "slack" && t.mode == kui_agent_tool_calls::ToolAccessMode.AskFirst { slack_ask = true; }
        if t.id == "gmail" && t.mode == kui_agent_tool_calls::ToolAccessMode.Paused { gmail_paused = true; }
    }
    assert(slack_ask && gmail_paused);

    var stripe_calls: kui_agent_tool_calls::ToolCallRecord[..32] = [];
    for c in today {
        if c.tool_id == "stripe" { stripe_calls.push(c); }
    }
    let sstats = kui_agent_tool_calls::summarize_calls(stripe_calls);
    assert(sstats.total == 3 && sstats.has_avg && sstats.avg_duration_ms == 553 && sstats.failed == 1);
}

fn test_dynamic_multiple_retries_preserve_independent_records() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_tool_calls::new("agent-tool-calls");
    let base = kui_ui::eid_hash("agent-tool-calls");
    tc_frame(s, ui, dl);
    assert(s.calls.len == 17);

    // Filter to Failed tab so both failed calls ("call-10" & "call-05") are immediately visible.
    assert(kui_ui::click_eid(ui, kui_agent_tool_calls::key(base, "tab-failed")));
    tc_frame(s, ui, dl);
    assert(s.log_tab == kui_agent_tool_calls::LogTab.Failed);

    // Select failed call-10 (Stripe) and click Retry call -> creates independent call-retry-1.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tool_calls::key(base, "call-row"), "call-10")));
    tc_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    tc_frame(s, ui, dl);
    assert(s.selection.kind == kui_agent_tool_calls::SelKind.Call && s.selection.id == "call-10");

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tool_calls::key(base, "retry-call"), "call-10")));
    tc_frame(s, ui, dl);
    assert(s.calls.len == 18);
    assert(s.calls[0].id == "call-retry-1" && s.calls[0].tool_id == "stripe" && s.calls[0].status == kui_agent_tool_calls::ToolCallStatus.Done);
    assert(s.selection.id == "call-retry-1");
    assert(s.find_call_idx("call-10") >= 0);
    // Verify Retry event carried the original call ID "call-10"
    var got_retry_10 = false;
    for ev in s.events {
        if ev.kind == kui_agent_tool_calls::AgentToolCallsEventKind.Retry && ev.id == "call-10" { got_retry_10 = true; }
    }
    assert(got_retry_10);

    // Now select failed call-05 (Web) and click Retry call -> creates independent call-retry-2 WITHOUT overwriting call-retry-1!
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tool_calls::key(base, "call-row"), "call-05")));
    tc_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    tc_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tool_calls::key(base, "retry-call"), "call-05")));
    tc_frame(s, ui, dl);
    assert(s.calls.len == 19);
    assert(s.calls[0].id == "call-retry-2" && s.calls[0].tool_id == "web");
    assert(s.calls[1].id == "call-retry-1" && s.calls[1].tool_id == "stripe");
    assert(s.selection.id == "call-retry-2");
    assert(s.find_call_idx("call-05") >= 0 && s.find_call_idx("call-10") >= 0);

    var got_retry_05 = false;
    for ev in s.events {
        if ev.kind == kui_agent_tool_calls::AgentToolCallsEventKind.Retry && ev.id == "call-05" { got_retry_05 = true; }
    }
    assert(got_retry_05);

    kui_ui::set_test_clock(false);
}

fn test_search_approve_copy_tools_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_tool_calls::new("agent-tool-calls");
    let base = kui_ui::eid_hash("agent-tool-calls");
    tc_frame(s, ui, dl);

    // Press '/' to open search and filter by "LIN-482" -> narrows visible calls.
    kui_ui::press_key(ui, "/");
    tc_frame(s, ui, dl);
    assert(s.search_open);
    kui_ui::type_text(ui, "LIN-482");
    tc_frame(s, ui, dl);
    let filtered = s.visible_calls();
    assert(filtered.len == 1 && filtered[0].id == "call-14");

    // Escape clears & closes search
    kui_ui::press_key(ui, "Escape");
    tc_frame(s, ui, dl);
    assert(!s.search_open && s.search_editor.value.len == 0);
    assert(s.visible_calls().len == 15);

    // Keyboard 'j' selects first visible call ("call-15"), second 'j' selects "call-14" (Waiting).
    kui_ui::press_key(ui, "j");
    tc_frame(s, ui, dl);
    assert(s.selection.kind == kui_agent_tool_calls::SelKind.Call && s.selection.id == "call-15");
    kui_ui::press_key(ui, "j");
    tc_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    tc_frame(s, ui, dl);
    assert(s.selection.id == "call-14");

    // Real clipboard copy on Input JSON
    assert(kui_ui::click_eid(ui, kui_agent_tool_calls::key(base, "copy-input")));
    tc_frame(s, ui, dl);
    assert(s.copied_slot == 1 && ui.clipboard_buf == s.calls[1].input_json);

    // Approve waiting call-14 -> Done (240ms, 85 tokens), emits Resolve(true)
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tool_calls::key(base, "approve-call"), "call-14")));
    tc_frame(s, ui, dl);
    assert(s.calls[1].status == kui_agent_tool_calls::ToolCallStatus.Done && s.calls[1].duration_ms == 240 && s.calls[1].tokens == 85);

    // Toggle Headers & Metadata fold -> check mid-animation height!
    assert(kui_ui::click_eid(ui, kui_agent_tool_calls::key(base, "toggle-headers")));
    tc_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.06);
    tc_frame(s, ui, dl);
    assert(s.headers_open && ui.bounds_of(kui_agent_tool_calls::key(base, "call-headers-body")).size.height > 0.0);

    // Picker candidates put catalog_extra_tools ("github") before default tools; connecting appends at end!
    let cands = s.picker_candidates();
    assert(cands.len == 4 && cands[0].id == "github");
    assert(kui_ui::click_eid(ui, kui_agent_tool_calls::key(base, "top-connect")));
    tc_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.3);
    tc_frame(s, ui, dl);
    assert(s.picker_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tool_calls::key(base, "connect"), "github")));
    tc_frame(s, ui, dl);
    assert(!s.picker_open && s.tools.len == 8 && s.tools[7].id == "github");

    // Canvas mode pan & zoom keyboard shortcuts
    s.layout = kui_agent_tool_calls::ToolCallsLayout.Canvas;
    tc_frame(s, ui, dl);
    kui_ui::press_key(ui, "+");
    tc_frame(s, ui, dl);
    assert(abs(s.canvas_zoom - 1.1) < 0.01);
    assert(kui_ui::click_eid(ui, kui_agent_tool_calls::key(base, "zoom-reset")));
    tc_frame(s, ui, dl);
    assert(abs(s.canvas_zoom - 1.0) < 0.01);

    kui_ui::set_test_clock(false);
}

fn test_desktop_floating_vs_mobile_sheet_and_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_tool_calls::new("agent-tool-calls");
    let base = kui_ui::eid_hash("agent-tool-calls");

    // Desktop floating inspector width = 384px
    s.select(kui_agent_tool_calls::SelKind.Agent);
    tc_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    tc_frame(s, ui, dl, 1280.0, 760.0);
    let desk_p = ui.bounds_of(kui_agent_tool_calls::key(base, "floating-panel"));
    assert(abs(desk_p.size.width - 384.0) < 1.0);

    // Mobile 390x760: inspector becomes 420px bottom sheet, and narrow range dropdown appears!
    tc_frame(s, ui, dl, 390.0, 760.0);
    let mob_p = ui.bounds_of(kui_agent_tool_calls::key(base, "floating-panel"));
    assert(abs(mob_p.size.height - 420.0) < 1.0 && mob_p.size.width <= 390.0);

    // Close inspector via Escape, open narrow range dropdown on mobile
    kui_ui::press_key(ui, "Escape");
    tc_frame(s, ui, dl, 390.0, 760.0);
    assert(s.selection.kind == kui_agent_tool_calls::SelKind.None);
    assert(kui_ui::click_eid(ui, kui_agent_tool_calls::key(base, "crumb-range")));
    tc_frame(s, ui, dl, 390.0, 760.0);
    assert(s.range_menu_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_tool_calls::key(base, "rng-opt"), 1)));
    tc_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.range_menu_open && s.range == kui_agent_tool_calls::ToolCallsRange.SevenDays);

    // Loading & Empty states under reduced motion
    ui.reduced_motion = true;
    s.set_loading(true);
    tc_frame(s, ui, dl, 1280.0, 760.0);
    s.set_loading(false);
    s.set_empty(true);
    tc_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No tool calls yet"));
    assert(kui_ui::drawlist_has_text(dl, "Give this agent its first tool"));

    kui_ui::set_test_clock(false);
}
