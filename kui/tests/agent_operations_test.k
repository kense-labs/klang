import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_status;
import kui.components.agent_timeline;
import kui.components.agent_plan;

fn badge_frame(b: kui_agent_status::WorkBadge&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w:f32) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,760.0);
    let el = b.render(ui);
    kui_ui::finish_frame(ui,dl,el.idx);
    ui.clear_events();
}

fn test_badge_wrapping() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,1.0);
    var steps: kui_agent_status::Step[..128] = [kui_agent_status::Step {label:"Inspect workspace",result:"",complete:false}];
    var b = kui_agent_status::new("run","Assistant","Running",steps);
    let base = kui_ui::eid_hash("run");
    let toggle = kui_ui::eid_index(base,1);
    let panel = kui_ui::eid_child(base,"steps");
    badge_frame(b,ui,dl,622.0);
    assert(b.working && !b.open);
    let first = ui.bounds_of(toggle).size.width;
    assert(kui_ui::click_eid(ui,toggle));
    b.activity = "Review deployment checklist";
    badge_frame(b,ui,dl,622.0);
    assert(b.open);
    kui_ui::advance_test_clock(0.08);
    badge_frame(b,ui,dl,622.0);
    let middle = ui.bounds_of(toggle).size.width;
    assert(middle > first);
    b.steps[0].complete = true;
    b.steps[0].result = "Checked the workspace and all dependency manifests. The release checklist is available for review. Checked the workspace and all dependency manifests. The release checklist is available for review. Checked the workspace and all dependency manifests. The release checklist is available for review. ";
    for w in [622.0,320.0] {
        for i in 0..18 {
            kui_ui::advance_test_clock(0.032);
            badge_frame(b,ui,dl,w as f32);
        }
        let box = ui.bounds_of(panel);
        let text = ui.bounds_of(kui_ui::eid_index(panel,0));
        let margin = box.origin.y+box.size.height-text.origin.y-text.size.height;
        assert(!b.working && ui.bounds_of(toggle).size.width > middle);
        assert(text.size.height > 34.0 && abs(margin-17.0) <= 1.0);
    }
    assert(kui_ui::click_eid(ui,toggle));
    badge_frame(b,ui,dl,320.0);
    kui_ui::advance_test_clock(0.6);
    badge_frame(b,ui,dl,320.0);
    assert(!b.open);
    for node in ui.nodes { assert(node.eid != panel); }
    kui_ui::set_test_clock(false);
}

fn timeline_frame(st:kui_agent_timeline::RunLanes&,ui:kui_ui::Ui&,dl:kui_ui::DrawList&,width:f32=524.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let el = st.render(ui);
    kui_ui::finish_frame(ui,dl,el.idx);
    ui.clear_events();
}

fn test_lanes_selection_and_seek() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var st = kui_agent_timeline::new("run","Review",["Plan","Build"],[
        kui_agent_timeline::Span {lane:0,start:-1.0,end:3.0,detail:"Review",kind:0,..},
        kui_agent_timeline::Span {lane:1,start:3.0,end:12.0,detail:"Test",kind:4,parent:0},
        kui_agent_timeline::Span {lane:1,start:5.0,end:4.0,detail:"Invalid",kind:1,parent:99},
    ]).with_models(["Model"]).with_totals("25 tokens");
    let base = kui_ui::eid_hash("run");
    let span = kui_ui::eid_index(base,31);
    let axis = kui_ui::eid_index(base,5);
    timeline_frame(st,ui,dl);
    assert(st.end_time() == 12.0 && !st.playing && st.cursor == 12.0);
    let box = ui.bounds_of(axis);
    assert(box.size.width == 350.0 && box.origin.x == 149.0 && box.size.height == 28.0);
    let bar = ui.bounds_of(span);
    assert(bar.size.height == 16.0 && abs(bar.size.width-262.5) < 1.0);
    assert(ui.bounds_of(kui_ui::eid_index(base,32)).size.width == 0.0);
    for i in 0..2 {
        assert(kui_ui::click_eid(ui,span));
        timeline_frame(st,ui,dl);
        assert(st.events.len == 1 && st.events[0].index == 1);
        assert(st.highlighted(0) && st.highlighted(1) && !st.highlighted(2));
    }
    assert(kui_ui::click_eid(ui,axis));
    timeline_frame(st,ui,dl);
    assert(st.events.len == 0 && st.cursor == 6.0 && !st.playing);
    kui_ui::press_key(ui,"Left");
    timeline_frame(st,ui,dl);
    assert(st.cursor == 5.0);
    kui_ui::press_key(ui,"Home");
    timeline_frame(st,ui,dl);
    assert(st.cursor == 0.0 && ui.bounds_of(span).size.height == 16.0);
    kui_ui::press_key(ui,"End");
    timeline_frame(st,ui,dl);
    assert(st.cursor == 12.0);
    let y = box.origin.y+3.0;
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:box.origin.x+20.0,y:y,..},"");
    timeline_frame(st,ui,dl);
    assert(st.seeking && st.cursor > 0.0 && st.cursor < 1.0);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:10.0,y:y-70.0,..},"");
    timeline_frame(st,ui,dl);
    assert(st.seeking && st.cursor == 0.0);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:535.0,y:y,..},"");
    timeline_frame(st,ui,dl);
    assert(!st.seeking && st.cursor == 12.0);
    timeline_frame(st,ui,dl,390.0);
    assert(ui.bounds_of(axis).size.width == 282.0 && ui.bounds_of(axis).origin.x == 95.0);
}

fn test_lanes_playback() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,0.0);
    var st = kui_agent_timeline::new("lanes","Release",["A"],[
        kui_agent_timeline::Span {lane:0,start:0.0,end:8.5,detail:"Test",kind:2,..}
    ]);
    let base = kui_ui::eid_hash("lanes");
    timeline_frame(st,ui,dl);
    assert(st.playing && st.cursor == 0.0);
    kui_ui::advance_test_clock(0.08);
    timeline_frame(st,ui,dl);
    assert(abs(st.cursor-0.08) < 0.001);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,4)));
    timeline_frame(st,ui,dl);
    kui_ui::advance_test_clock(1.0);
    timeline_frame(st,ui,dl);
    assert(abs(st.cursor-0.28) < 0.001);
    st.visible = false;
    kui_ui::advance_test_clock(1.0);
    timeline_frame(st,ui,dl);
    assert(abs(st.cursor-0.28) < 0.001);
    st.visible = true;
    st.seek(9.0);
    assert(st.cursor == 8.5 && !st.playing);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,1)));
    timeline_frame(st,ui,dl);
    assert(st.playing && st.cursor == 0.0);
    kui_ui::set_test_clock(false);
}

fn plan_frame(st:kui_agent_plan::TaskPlan&,ui:kui_ui::Ui&,dl:kui_ui::DrawList&,width:f32=628.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let el = st.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_plan_edit_and_add() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var st = kui_agent_plan::new("plan","Review",["Alpha","Beta"]).model("Claude").visibility(false);
    let base = kui_ui::eid_hash("plan");
    let first = kui_agent_plan::part(base,0,"step");
    plan_frame(st,ui,dl);
    assert(!st.visible && st.model_name == "Claude");
    var aligned = false;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == "Alpha" {
            aligned = cmd.align == kui_ui::TextAlign.Left && cmd.x == ui.bounds_of(base).origin.x+47.0;
        }
    }
    assert(aligned);
    assert(kui_ui::click_eid(ui,first));
    plan_frame(st,ui,dl);
    assert(st.editing == 0 && st.edit.value() == "Alpha" && ui.is_focused(st.editor_id()));
    assert(ui.bounds_of(st.editor_id()).size.height == 34.0);
    kui_ui::press_key(ui,"a",false,false,true);
    plan_frame(st,ui,dl);
    kui_ui::type_text(ui,"  核对账单  ");
    plan_frame(st,ui,dl);
    kui_ui::press_key(ui,"Return");
    plan_frame(st,ui,dl);
    assert(st.events.len == 1 && st.events[0].kind == kui_agent_plan::PlanEvent.Changed);
    assert(st.editing == -1 && st.steps[0] == "核对账单");
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,5)));
    plan_frame(st,ui,dl);
    assert(st.editing == 2 && st.edit.value() == "");
    kui_ui::press_key(ui,"Return");
    plan_frame(st,ui,dl);
    assert(st.editing == 2 && st.events.len == 0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,1)));
    plan_frame(st,ui,dl);
    assert(!st.approved);
    assert(kui_ui::click_eid(ui,st.editor_id()));
    plan_frame(st,ui,dl);
    kui_ui::type_text(ui,"Gamma");
    plan_frame(st,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,9)));
    plan_frame(st,ui,dl);
    assert(st.steps.len == 3 && st.steps[2] == "Gamma" && st.editing == -1);
    assert(kui_ui::click_eid(ui,first));
    plan_frame(st,ui,dl);
    kui_ui::type_text(ui,"discard");
    plan_frame(st,ui,dl);
    kui_ui::press_key(ui,"Escape");
    plan_frame(st,ui,dl);
    assert(st.steps[0] == "核对账单" && st.editing == -1 && st.events.len == 0);
}

fn test_plan_reorder() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var st = kui_agent_plan::new("p","Order",["A","B","C"]);
    let base = kui_ui::eid_hash("p");
    let grip = kui_agent_plan::part(base,0,"handle");
    plan_frame(st,ui,dl,390.0);
    let src = ui.bounds_of(grip).center();
    let dest = ui.bounds_of(kui_agent_plan::row_id(base,2)).center();
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:src.x,y:src.y,..},"");
    plan_frame(st,ui,dl,390.0);
    assert(st.drag == 0);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:dest.x,y:dest.y,..},"");
    plan_frame(st,ui,dl,390.0);
    assert(st.dragging && st.over == 2);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:dest.x,y:dest.y,..},"");
    plan_frame(st,ui,dl,390.0);
    assert(!st.dragging && st.steps[2] == "A" && st.steps[0] == "B" && st.steps[1] == "C");
    assert(st.events.len == 1 && st.events[0].kind == kui_agent_plan::PlanEvent.Changed);
    ui.set_focus(grip,true);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.KeyDown,alt:true,..},"Down");
    plan_frame(st,ui,dl,390.0);
    assert(st.steps[0] == "C" && st.steps[1] == "B");
    assert(kui_ui::click_eid(ui,grip));
    plan_frame(st,ui,dl,390.0);
    assert(st.menu_idx == 0);
    assert(kui_ui::click_eid(ui,kui_agent_plan::part(base,0,"delete")));
    plan_frame(st,ui,dl,390.0);
    assert(st.menu_idx == -1 && st.steps.len == 2 && st.steps[0] == "B");
}

fn test_plan_host_and_failure() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,0.0);
    var st = kui_agent_plan::new("run","Run",["One","Two"]);
    let base = kui_ui::eid_hash("run");
    st.fail_current("Not approved");
    assert(!st.paused && st.events.len == 0);
    plan_frame(st,ui,dl);
    for action in [2,1,3,3] {
        assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,action)));
        plan_frame(st,ui,dl);
        let kind = if action == 2 {kui_agent_plan::PlanEvent.Revise} else if action == 1 {kui_agent_plan::PlanEvent.Approve} else {kui_agent_plan::PlanEvent.Pause};
        assert(st.events.len == 1 && st.events[0].kind == kind && st.events[0].paused == st.paused);
    }
    kui_ui::advance_test_clock(5.0);
    plan_frame(st,ui,dl);
    assert(st.approved && !st.paused && st.completed == 0 && st.events.len == 0);
    for action in [7,8] {
        st.fail_current("Timeout on shard 7");
        plan_frame(st,ui,dl);
        assert(st.failed && st.paused && kui_ui::drawlist_has_text(dl,"Timeout on shard 7"));
        assert(st.events.len == 1 && st.events[0].kind == kui_agent_plan::PlanEvent.Pause && st.events[0].paused);
        assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,action)));
        plan_frame(st,ui,dl);
        assert(!st.failed && !st.paused && st.completed == action-7 && st.failure.len == 0);
        assert(st.events.len == 1 && st.events[0].kind == kui_agent_plan::PlanEvent.Pause && !st.events[0].paused);
    }
    st.completed = 2;
    plan_frame(st,ui,dl);
    st.fail_current("Done");
    assert(!st.failed);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,4)));
    plan_frame(st,ui,dl);
    assert(st.completed == 0 && !st.approved && st.events[0].kind == kui_agent_plan::PlanEvent.Restart);
    kui_ui::set_test_clock(false);
}

fn test_plan_marker_geometry() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,1.0);
    var st = kui_agent_plan::new("geometry","Plan",["One","Two","Three","Four","Five","Six"]);
    let base = kui_ui::eid_hash("geometry");
    plan_frame(st,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,1)));
    plan_frame(st,ui,dl);
    var idle: kui_ui::Bounds[..6] = [];
    for i in 0..6 {
        let id = kui_agent_plan::part(base,i,"marker");
        idle.push(ui.bounds_of(kui_ui::eid_child(id,"disc")));
    }
    for n in [6,0,6] {
        st.completed = n;
        plan_frame(st,ui,dl);
        kui_ui::advance_test_clock(if n == 6 {0.10} else {0.04});
        plan_frame(st,ui,dl);
    }
    kui_ui::advance_test_clock(1.5);
    plan_frame(st,ui,dl);
    for i in 0..6 {
        let id = kui_agent_plan::part(base,i,"marker");
        let slot = ui.bounds_of(id);
        let disc = ui.bounds_of(kui_ui::eid_child(id,"disc"));
        let check = ui.bounds_of(kui_ui::eid_child(id,"check"));
        assert(slot.size.width == 20.0 && slot.size.height == 20.0);
        assert(disc.size.width == 14.0 && disc.size.height == 14.0);
        assert(check.size.width == 12.0 && check.size.height == 12.0);
        assert(slot.center().x == check.center().x && slot.center().y == check.center().y);
        assert(slot.center().x == disc.center().x && slot.center().y == disc.center().y);
        assert(idle[i].origin.x == disc.origin.x && idle[i].origin.y == disc.origin.y);
    }
    kui_ui::set_test_clock(false);
}
