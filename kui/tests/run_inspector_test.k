import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.run_inspector;
fn draw_inspector(st: kui_run_inspector::RunInspectorBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1152.0, h: f32 = 1500.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,h);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_inspector_reference_counts_and_retry() {
    var st = kui_run_inspector::new();
    let m = st.metrics();
    assert(m.agent_count == 5 && m.llm_calls == 4 && m.tool_calls == 7);
    assert(m.failures == 1 && m.cost_cents == 48 && m.duration_ms == 24800);
    assert(st.calls[st.open_call_idx].id == "tests");
    st.select_agent(4);
    assert(st.metrics().agent_count == 1 && st.metrics().failures == 1);
    assert(!st.retry_call("missing"));
    assert(st.retry_call("tests"));
    assert(st.metrics().failures == 0 && st.metrics().cost_cents == 12 && st.metrics().duration_ms == 19100);
    st.select_agent(-1);
    assert(st.metrics().agent_count == 5 && st.metrics().cost_cents == 49 && st.metrics().failures == 0);
    assert(st.agents[4].status == kui_run_inspector::RunSpanStatus.Done);
}

fn test_inspector_geometry() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_run_inspector::new();
    draw_inspector(st,ui,dl);
    draw_inspector(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"$0.48"));
    let base = kui_ui::eid_hash(st.id_str);
    let summary = kui_ui::eid_child(base,"summary");
    let root = kui_ui::eid_index(base,50);
    let sup = kui_ui::eid_index(base,51);
    let coder = kui_ui::eid_index(base,54);
    assert(ui.bounds_of(summary).origin.x == 206.0 && ui.bounds_of(summary).size.height == 139.0);
    assert(ui.bounds_of(root).origin.x == 294.0 && ui.bounds_of(root).origin.y == 229.0);
    assert(ui.bounds_of(sup).origin.x == 602.0 && ui.bounds_of(sup).size.width == 256.0);
    assert(ui.bounds_of(coder).origin.x == 724.0 && ui.bounds_of(coder).origin.y == 435.0);
    assert(ui.bounds_of(coder).size.height == 317.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,6)));
    draw_inspector(st,ui,dl);
    assert(st.selected_agent_idx == 4);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,33)));
    draw_inspector(st,ui,dl);
    assert(st.call_tab == kui_run_inspector::InspectorCallTab.Failures);
    assert(kui_ui::drawlist_has_text(dl,"Plan the launch") && kui_ui::drawlist_has_text(dl,"WINTER20"));
    kui_ui::press_key(ui,"Space",true);
    draw_inspector(st,ui,dl);
    assert(!st.live && st.event == kui_run_inspector::RunInspectorEvent.LiveToggled);
    assert(kui_ui::click_id(ui,"run-inspector-retry-10"));
    draw_inspector(st,ui,dl);
    assert(st.event == kui_run_inspector::RunInspectorEvent.RetryCall && st.event_agent == 4 && st.event_call == 10);
    assert(kui_ui::drawlist_has_text(dl,"14 of 14") && kui_ui::drawlist_has_text(dl,"$0.49"));
    assert(ui.bounds_of(coder).size.height == 266.0);
    kui_ui::press_key(ui,"Escape");
    draw_inspector(st,ui,dl);
    assert(st.open_call_idx == -1 && st.selected_agent_idx == 4);
    kui_ui::press_key(ui,"Escape");
    draw_inspector(st,ui,dl,390.0);
    assert(st.selected_agent_idx == -1 && ui.bounds_of(summary).size.height == 248.0);
    assert(ui.bounds_of(root).origin.y == 356.0 && ui.bounds_of(sup).origin.y == 536.0);
    assert(ui.bounds_of(coder).origin.x == 36.0 && ui.bounds_of(coder).origin.y == 1096.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,150)));
    draw_inspector(st,ui,dl,390.0);
    assert(st.folded[0] && !kui_ui::drawlist_has_text(dl,"Run checkout tests") && kui_ui::drawlist_has_text(dl,"Check budget"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,200)));
    draw_inspector(st,ui,dl,390.0);
    assert(st.open_call_idx == 0 && ui.bounds_of(sup).origin.y == 634.0);
}

fn test_inspector_clock_and_reversible_detail() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,1.0);
    var st = kui_run_inspector::new();
    let base = kui_ui::eid_hash(st.id_str);
    let coder = kui_ui::eid_index(base,54);
    draw_inspector(st,ui,dl);
    kui_ui::advance_test_clock(2.0);
    draw_inspector(st,ui,dl);
    assert(st.current_now_ms(false) == 26800 && st.current_now_ms(true) == 24800);
    assert(ui.needs_redraw);
    let full = ui.bounds_of(coder).size.height;
    st.toggle_call(10);
    draw_inspector(st,ui,dl);
    kui_ui::advance_test_clock(0.07);
    draw_inspector(st,ui,dl);
    let mid = ui.bounds_of(coder).size.height;
    assert(mid > 168.0 && mid < full);
    st.toggle_call(10);
    draw_inspector(st,ui,dl);
    kui_ui::advance_test_clock(0.9);
    draw_inspector(st,ui,dl);
    assert(ui.bounds_of(coder).size.height == full);
    kui_ui::advance_test_clock(130.0);
    assert(st.current_now_ms(false) == 144800);
    st.live = false;
    st.started_at_ms = 1000;
    assert(st.current_now_ms(false) == 23800);
    kui_ui::set_test_clock(false);
}

fn test_inspector_custom_run_uses_ids_and_ancestry() {
    let original = kui_run_inspector::default_agents();
    var calls = kui_run_inspector::default_calls();
    let previous = calls[0];
    calls[0] = calls[10];
    calls[10] = previous;
    var st = kui_run_inspector::new();
    assert(st.with_run(original,calls));
    st.select_agent(0);
    assert(st.metrics().agent_count == 4 && st.metrics().cost_cents == 46);
    assert(st.retry_call("tests") && st.event_call == 0);
    st.select_agent(1);
    assert(st.metrics().agent_count == 1 && st.metrics().cost_cents == 2);
    calls[0].owner_idx = 15;
    assert(!st.with_run(original,calls));
    assert(st.metrics().cost_cents == 2);
}
