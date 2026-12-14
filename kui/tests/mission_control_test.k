import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.mission_control;

fn test_mission_active_statuses_and_recap_independence() {
    var st = kui_mission_control::new();
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.All) == 7);
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.Running) == 3);
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.NeedsYou) == 3);
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.Failed) == 1);
    st.set_filter(kui_mission_control::MissionFilter.Failed);
    assert(st.open_lead_idx == 1 && st.matches_tree(4) && !st.matches_tree(0));
    assert(st.resolve(5,true) && !st.resolve(5,true));
    assert(st.events[3].kind == kui_mission_control::MissionEventKind.Done);
    assert(st.resolve(2,true,1) && st.answer == "$24 / seat");
    assert(st.resolve(3,false) && st.event == kui_mission_control::MissionControlEvent.Rejected);
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.Running) == 5);
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.NeedsYou) == 0);
}

fn draw_mc(st: kui_mission_control::MissionControlBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,1650.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_mission_hover_filter_and_inbox() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_mission_control::new();
    draw_mc(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"$6.15"));
    let base = kui_ui::eid_hash(st.id_str);
    let fleet = kui_ui::eid_child(base,"fleet");
    let inbox = kui_ui::eid_child(base,"inbox");
    let plot = kui_ui::eid_child(base,"plot");
    assert(ui.bounds_of(fleet).origin.y == 277.0 && ui.bounds_of(fleet).size.width == 540.0);
    assert(ui.bounds_of(inbox).origin.x == 572.0 && ui.bounds_of(inbox).size.height == 403.0);
    assert(ui.bounds_of(plot).origin.x == 35.0 && ui.bounds_of(plot).size.width == 824.0);
    assert(kui_ui::hover_eid(ui,kui_ui::eid_index(base,103)));
    draw_mc(st,ui,dl);
    assert(st.open_lead_idx == 1 && st.hovered_event == 3 && st.highlight() == 5);
    assert(kui_ui::drawlist_has_text(dl,"7:36") && kui_ui::drawlist_has_text(dl,"Billing"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,103)));
    draw_mc(st,ui,dl);
    assert(st.events[3].kind == kui_mission_control::MissionEventKind.Done);
    assert(st.agents[5].status == kui_mission_control::MissionAgentStatus.Failed);
    kui_ui::press_key(ui,"Escape");
    draw_mc(st,ui,dl);
    assert(st.hovered_event == -1 && !kui_ui::drawlist_has_text(dl,"7:36"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,3)));
    draw_mc(st,ui,dl);
    assert(st.filter == kui_mission_control::MissionFilter.NeedsYou && st.open_lead_idx == 1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,502)));
    draw_mc(st,ui,dl);
    assert(st.answer == "$24 / seat" && st.event == kui_mission_control::MissionControlEvent.Answered);
    assert(st.count_mission_agents(kui_mission_control::MissionFilter.NeedsYou) == 2);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,503)));
    draw_mc(st,ui,dl);
    assert(st.event == kui_mission_control::MissionControlEvent.Approved);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,305)));
    draw_mc(st,ui,dl);
    assert(st.event == kui_mission_control::MissionControlEvent.Retried && kui_ui::drawlist_has_text(dl,"Nothing waiting on you"));
    kui_ui::press_key(ui,"End");
    draw_mc(st,ui,dl);
    assert(st.filter == kui_mission_control::MissionFilter.Failed && kui_ui::drawlist_has_text(dl,"No agents match this filter."));
    kui_ui::press_key(ui,"Right");
    draw_mc(st,ui,dl,736.0);
    assert(st.filter == kui_mission_control::MissionFilter.All && ui.bounds_of(inbox).origin.y == 731.0);
}

fn test_mission_curve_and_phone_fold_reverse() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    var st = kui_mission_control::new();
    let base = kui_ui::eid_hash(st.id_str);
    let fleet = kui_ui::eid_child(base,"fleet");
    let inbox = kui_ui::eid_child(base,"inbox");
    draw_mc(st,ui,dl,390.0);
    assert(ui.bounds_of(fleet).origin.y == 334.0);
    assert(ui.bounds_of(kui_ui::eid_index(base,701)).origin.x == 56.0);
    let y = ui.bounds_of(inbox).origin.y;
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,204)));
    draw_mc(st,ui,dl,390.0);
    kui_ui::set_test_clock(true,10.10);
    draw_mc(st,ui,dl,390.0);
    let mid = ui.bounds_of(inbox).origin.y;
    assert(mid < y && st.open_lead_idx == 1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,200)));
    draw_mc(st,ui,dl,390.0);
    kui_ui::set_test_clock(true,11.0);
    draw_mc(st,ui,dl,390.0);
    assert(ui.bounds_of(inbox).origin.y == y && st.open_lead_idx == 0);
    let weight = kui_ui::eid_child(kui_ui::eid_index(base,100),"weight");
    st.set_filter(kui_mission_control::MissionFilter.Failed);
    draw_mc(st,ui,dl,390.0);
    kui_ui::set_test_clock(true,11.08);
    draw_mc(st,ui,dl,390.0);
    let val,moving = ui.state_of(weight).primary_slide.value(false);
    assert(moving && val > 0.0 && val < 1.0);
    st.set_filter(kui_mission_control::MissionFilter.All);
    kui::theme_global_mut().reduced_motion = true;
    draw_mc(st,ui,dl,760.0);
    draw_mc(st,ui,dl,760.0);
    let card = ui.bounds_of(kui_ui::eid_index(base,705));
    let retry = ui.bounds_of(kui_ui::eid_index(base,305));
    assert(retry.size.width > 0.0 && retry.origin.x >= card.origin.x && retry.origin.x+retry.size.width <= card.origin.x+card.size.width);
    kui_ui::set_test_clock(false);
}
