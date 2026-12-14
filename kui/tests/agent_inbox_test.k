import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_inbox;
fn queue_frame(ai: kui_agent_inbox::AgentInbox&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 960.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,760.0);
    let el = kui_agent_inbox::render(ui,ai);
    kui_ui::finish_frame(ui,dl,el.idx);
    ui.clear_events();
}
fn test_agent_inbox_queue() {
    var ui = kui_ui::Ui {..};
    kui::init(ui);
    var ai = kui_agent_inbox::new();
    kui_ui::set_test_clock(true,3000.0);
    defer kui_ui::set_test_clock(false);
    ai.started = 3000.0;
    assert(ai.tasks.len == 5 && ai.steps.len == 11);
    kui_ui::advance_test_clock(63.0);
    assert(ai.live_elapsed(0,false) == 422 && ai.live_elapsed(0,true) == 359);
    ai.apply_action(ui,0,false);
    assert(ai.event == kui_agent_inbox::AgentInboxEvent.Reject && ai.target() == "migrate");
    ai.apply_action(ui,0,true);
    assert(ai.event == kui_agent_inbox::AgentInboxEvent.Retry && ai.live_elapsed(0,false) == 0);
    for _ in 0..7 { ai.spawn_queued_task(ui); }
    assert(ai.tasks.len == 12 && ai.tasks[11].task_id() == "queued-7");
    assert(ai.tasks[11].title == "Audit dependency advisories");
    kui_ui::advance_test_clock(2.2);
    assert(ai.live_elapsed(11,false) == 3 && ai.live_elapsed(0,false) == 2);
    ai.apply_action(ui,11,true);
    assert(ai.tasks[11].status == kui_agent_inbox::AgentTaskStatus.Done && ai.steps.len == 21);
}
fn test_agent_inbox_motion() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var ai = kui_agent_inbox::new();
    let base = kui_ui::eid_hash(ai.id_str);
    let key = ai.task_key(0);
    let face = kui_ui::eid_child(key,"face");
    let ok = kui_ui::eid_child(key,"primary");
    kui_ui::set_test_clock(true,20.0);
    defer kui_ui::set_test_clock(false);
    queue_frame(ai,ui,dl);
    queue_frame(ai,ui,dl);
    let x = ui.bounds_of(face).origin.x;
    assert(kui_ui::click_eid(ui,ok));
    queue_frame(ai,ui,dl);
    assert(ai.event == kui_agent_inbox::AgentInboxEvent.Approve && ai.steps.len == 12);
    queue_frame(ai,ui,dl);
    kui_ui::advance_test_clock(0.08);
    queue_frame(ai,ui,dl);
    let middle = ui.bounds_of(face).origin.x;
    kui_ui::advance_test_clock(0.33);
    queue_frame(ai,ui,dl);
    assert(middle > x && middle < ui.bounds_of(face).origin.x && ui.bounds_of(face).origin.x > 300.0);
    assert(kui_ui::click_eid(ui,ok));
    queue_frame(ai,ui,dl);
    queue_frame(ai,ui,dl);
    kui_ui::advance_test_clock(0.6);
    queue_frame(ai,ui,dl);
    assert(ai.tasks[0].status == kui_agent_inbox::AgentTaskStatus.Done);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(key,"secondary")));
    queue_frame(ai,ui,dl);
    assert(ai.tasks[0].archived && ai.open_idx == -1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,4)));
    queue_frame(ai,ui,dl);
    assert(!ai.tasks[0].archived);
}
fn test_agent_inbox_view() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var ai = kui_agent_inbox::new();
    let base = kui_ui::eid_hash(ai.id_str);
    let add = kui_ui::eid_index(base,3);
    queue_frame(ai,ui,dl,619.0);
    queue_frame(ai,ui,dl,619.0);
    assert(kui_ui::click_eid(ui,add));
    queue_frame(ai,ui,dl,619.0);
    assert(ai.tasks.len == 6 && ai.view == kui_agent_inbox::AgentInboxView.Board);
    kui_ui::press_key(ui,"Escape");
    queue_frame(ai,ui,dl,620.0);
    assert(ai.open_idx == -1 && ai.event == kui_agent_inbox::AgentInboxEvent.ExpandedChanged);
    queue_frame(ai,ui,dl,620.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,2)));
    queue_frame(ai,ui,dl,620.0);
    assert(ai.event == kui_agent_inbox::AgentInboxEvent.ViewChanged);
}
