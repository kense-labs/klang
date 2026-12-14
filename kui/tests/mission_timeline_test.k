import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.mission_timeline;

fn test_timeline_shared_clock_and_milestones() {
    var st = kui_mission_timeline::new();
    assert(st.lanes.len == 7 && st.spans.len == 12 && st.handoffs.len == 4);
    assert(st.handoffs[2].from_lane == 1 && st.handoffs[2].from_frac == 0.46 && st.handoffs[2].to_frac == 0.42);
    assert(st.count_timeline_lanes(kui_mission_timeline::TimelineFilter.Running) == 3);
    assert(st.count_timeline_lanes(kui_mission_timeline::TimelineFilter.NeedsYou) == 3);
    for t in st.spans { assert(t.start >= 0.0 && t.end <= 1.0 && t.start < t.end && t.lane_idx < 7); }
    st.toggle_recap_milestone(3);
    assert(st.spans[9].end == 1.0 && st.event == kui_mission_timeline::MissionTimelineEvent.Retried);
    assert(st.count_timeline_lanes(kui_mission_timeline::TimelineFilter.Running) == 4);
    st.toggle_recap_milestone(0);
    assert(st.selected_task_idx == 3 && st.event == kui_mission_timeline::MissionTimelineEvent.TaskSelected);
    st.toggle_recap_milestone(4);
    assert(st.event == kui_mission_timeline::MissionTimelineEvent.Answered && st.answer == "$20 / seat");
    st.resolve(3,false);
    assert(st.spans[7].status == kui_mission_timeline::TimelineAgentStatus.Done);
}

fn draw_timeline(st: kui_mission_timeline::MissionTimelineBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1152.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,1500.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_timeline_controls_and_geometry() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_mission_timeline::new();
    draw_timeline(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Launch lead"));
    let base = kui_ui::eid_hash(st.id_str);
    let grid = kui_ui::eid_child(base,"grid");
    let card = kui_ui::eid_child(base,"lanes");
    let inbox = kui_ui::eid_child(base,"inbox");
    assert(ui.bounds_of(grid).origin.x == 179.0 && ui.bounds_of(grid).origin.y == 342.0);
    assert(ui.bounds_of(grid).size.width == 630.0 && ui.bounds_of(grid).size.height == 308.0);
    assert(ui.bounds_of(card).size.height == 395.0 && ui.bounds_of(inbox).origin.x == 836.0);
    assert(kui_ui::hover_eid(ui,kui_ui::eid_index(base,103)));
    draw_timeline(st,ui,dl);
    assert(st.highlight() == 5 && kui_ui::drawlist_has_text(dl,"7:36"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,103)));
    draw_timeline(st,ui,dl);
    assert(st.event == kui_mission_timeline::MissionTimelineEvent.Retried && st.spans[9].end == 1.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,205)));
    draw_timeline(st,ui,dl);
    assert(st.selected_task_idx == 5 && kui_ui::drawlist_has_text(dl,"Resolve"));
    assert(kui_ui::click_id(ui,"mission-timeline-quick"));
    draw_timeline(st,ui,dl);
    assert(st.event == kui_mission_timeline::MissionTimelineEvent.Answered && st.spans[5].status == kui_mission_timeline::TimelineAgentStatus.Running);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"toggle")));
    draw_timeline(st,ui,dl);
    assert(st.spans[5].status == kui_mission_timeline::TimelineAgentStatus.Done);
    assert(st.lanes[2].status == kui_mission_timeline::TimelineAgentStatus.Running);
    kui_ui::press_key(ui,"Escape");
    draw_timeline(st,ui,dl,894.0);
    assert(st.selected_task_idx == -1 && ui.bounds_of(inbox).origin.y == 673.0);
    draw_timeline(st,ui,dl,390.0);
    assert(ui.bounds_of(grid).origin.x == 61.0 && ui.bounds_of(inbox).origin.y == 763.0);
    assert(!kui_ui::drawlist_has_text(dl,"Launch lead"));
    assert(kui_ui::click_id(ui,"mission-timeline-second-3"));
    draw_timeline(st,ui,dl,390.0);
    assert(st.event == kui_mission_timeline::MissionTimelineEvent.Approved && kui_ui::drawlist_has_text(dl,"Nothing waiting on you"));
    kui_ui::press_key(ui,"End");
    draw_timeline(st,ui,dl,390.0);
    assert(kui_ui::drawlist_has_text(dl,"No agent lanes match this filter."));
}

fn test_timeline_growth_handoff_and_detail_animation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    var st = kui_mission_timeline::new();
    let base = kui_ui::eid_hash(st.id_str);
    let live = kui_ui::eid_index(base,201);
    let retry = kui_ui::eid_index(base,209);
    let card = kui_ui::eid_child(base,"lanes");
    draw_timeline(st,ui,dl);
    let start = ui.bounds_of(live).size.width;
    let h = ui.bounds_of(card).size.height;
    let failed = ui.bounds_of(retry).size.width;
    kui_ui::set_test_clock(true,10.8);
    draw_timeline(st,ui,dl);
    assert(ui.needs_redraw && ui.bounds_of(live).size.width > start+12.0);
    assert(kui_ui::click_eid(ui,retry));
    draw_timeline(st,ui,dl);
    kui_ui::set_test_clock(true,10.88);
    draw_timeline(st,ui,dl);
    let mid = ui.bounds_of(card).size.height;
    assert(mid > h && mid < h+43.0);
    kui_ui::set_test_clock(true,11.8);
    draw_timeline(st,ui,dl);
    assert(ui.bounds_of(card).size.height == h+43.0);
    assert(kui_ui::click_id(ui,"mission-timeline-quick"));
    draw_timeline(st,ui,dl);
    kui_ui::set_test_clock(true,11.87);
    draw_timeline(st,ui,dl);
    let growing = ui.bounds_of(retry).size.width;
    assert(growing > failed && growing < 346.5);
    kui::theme_global_mut().reduced_motion = true;
    draw_timeline(st,ui,dl);
    assert(abs(ui.bounds_of(retry).size.width-346.5)<0.01);
    var a = kui_ui::DrawList { .. };
    var b = kui_ui::DrawList { .. };
    kui_mission_timeline::route(a,40.0,22.0,50.0,66.0,-1.0);
    kui_mission_timeline::route(b,40.0,22.0,50.0,66.0,0.5);
    assert(b.vertices.len > a.vertices.len && a.vertices.len > 0);
    kui_ui::set_test_clock(false);
}
