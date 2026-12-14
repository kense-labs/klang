import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_activity;

fn test_activity_catalog() {
    var s = kui_agent_activity::new();
    assert(s.apps.len == 7 && s.items().len == 9);
    let counts: i64[4] = [9,4,5,1];
    for i in 0..4 { assert(kui_agent_activity::count_matching(s.items(),kui_agent_activity::tab(i)) == counts[i]); }
    let pr = s.filtered_indices("#482");
    assert(pr.len == 1 && s.records[pr[0]].id == "a4");
    s.filter = kui_agent_activity::ActivityFilter.Auto;
    let webhook = s.filtered_indices("  Billing WEBHOOKS  ");
    assert(webhook.len == 3 && webhook[0] == 1 && webhook[1] == 2 && webhook[2] == 3);
}

fn activity_frame(s: kui_agent_activity::AgentActivityScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 1280.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let page = s.render(ui);
    kui_ui::finish_frame(ui,dl,page.idx);
    ui.clear_events();
}
fn activity_row_id(base: u64, id: const u8[:]) -> u64 { kui_ui::eid_child(kui_ui::eid_child(base,"rows"),id) }
fn test_activity_focus_selection_and_undo() {
    kui::reset_theme();
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    defer kui_ui::set_test_clock(false);
    var s = kui_agent_activity::new();
    let base = kui_ui::eid_hash(s.id_str);
    let first = activity_row_id(base,"a1");
    activity_frame(s,ui,dl);
    assert(ui.bounds_of(first).origin.y == 103.0);
    assert(ui.bounds_of(base).size.width == 642.0);
    assert(kui_ui::click_eid(ui,first));
    activity_frame(s,ui,dl);
    kui_ui::type_text(ui,"j");
    activity_frame(s,ui,dl);
    assert(s.focused == "a2" && s.selected_id() == "a1");
    kui_ui::press_key(ui,"Return");
    activity_frame(s,ui,dl);
    assert(s.selected_id() == "a2" && s.event == kui_agent_activity::AgentActivityEvent.Select);
    assert(kui_ui::drawlist_has_text(dl,"€0.02"));
    kui_ui::type_text(ui,"u");
    activity_frame(s,ui,dl);
    assert(!s.records[1].undone && s.event == kui_agent_activity::AgentActivityEvent.None);
    kui_ui::press_key(ui,"Down");
    activity_frame(s,ui,dl);
    kui_ui::type_text(ui,"u");
    activity_frame(s,ui,dl);
    assert(s.event == kui_agent_activity::AgentActivityEvent.Undo && s.target == "a3");
    assert(s.selected == "a2" && s.records[2].undone);
    let x,c,alpha = s.records[2].undo_motion(10.20,false);
    assert(x > 0.0 && x < 1.0 && c == 0.0 && alpha == 0.0);
    let x2,c2,alpha2 = s.records[2].undo_motion(10.44,false);
    assert(x2 > x && c2 > 0.0 && c2 < 1.0 && alpha2 > 0.0 && alpha2 < 1.0);
    let x3,c3,alpha3 = s.records[2].undo_motion(10.44,true);
    assert(x3 == 1.0 && c3 == 1.0 && alpha3 == 1.0);
    assert(!s.undo_item("a3") && !s.undo_item("a8") && !s.undo_item("missing"));
    assert(s.revert_undo("a3") && !s.revert_undo("a3") && s.records[2].can_undo());
}
fn test_activity_mobile_search_and_clear() {
    kui::reset_theme();
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_activity::new();
    let base = kui_ui::eid_hash(s.id_str);
    let row = activity_row_id(base,"a4");
    activity_frame(s,ui,dl,390.0);
    assert(ui.bounds_of(base).size.width == 372.0 && !kui_ui::drawlist_has_text(dl,"When"));
    assert(abs(ui.bounds_of(row).origin.y-277.0)<0.1);
    kui_ui::type_text(ui,"/");
    activity_frame(s,ui,dl,390.0);
    assert(s.mobile_search_open && s.search.value().len == 0);
    kui_ui::type_text(ui,"#482");
    activity_frame(s,ui,dl,390.0);
    assert(s.search.value() == "#482" && abs(ui.bounds_of(row).origin.y-144.0)<0.1);
    kui_ui::press_key(ui,"Escape");
    activity_frame(s,ui,dl,390.0);
    assert(s.search.value().len == 0 && s.mobile_search_open);
    kui_ui::press_key(ui,"Escape");
    activity_frame(s,ui,dl,390.0);
    assert(!s.mobile_search_open);
    kui_ui::press_key(ui,"Left");
    activity_frame(s,ui,dl,390.0);
    assert(s.filter == kui_agent_activity::ActivityFilter.Undone);
    s.search.set_value("unmatched");
    activity_frame(s,ui,dl,390.0);
    assert(kui_ui::drawlist_has_text(dl,"No matching steps"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"clear-filters")));
    activity_frame(s,ui,dl,390.0);
    assert(s.filter == kui_agent_activity::ActivityFilter.All && s.search.value().len == 0);
}
fn test_activity_inspector_and_custom_data() {
    kui::reset_theme();
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_activity::new().with_selected("a6");
    let base = kui_ui::eid_hash(s.id_str);
    let shell = kui_ui::eid_child(base,"shell");
    activity_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Show all"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"more")));
    activity_frame(s,ui,dl);
    assert(s.expanded == "a6" && kui_ui::drawlist_has_text(dl,"Show less"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(shell,"fold-panel")));
    activity_frame(s,ui,dl);
    assert(!s.shell.panel_open && ui.bounds_of(base).size.width == 998.0);
    assert(kui_ui::click_eid(ui,activity_row_id(base,"a3")));
    activity_frame(s,ui,dl);
    assert(s.shell.panel_open && s.selected == "a3");
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"task")));
    activity_frame(s,ui,dl);
    assert(s.event == kui_agent_activity::AgentActivityEvent.OpenTask && s.target == "Billing webhooks");
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"permissions")));
    activity_frame(s,ui,dl);
    assert(s.event == kui_agent_activity::AgentActivityEvent.Navigate && s.target == "Permissions");
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"undo")));
    activity_frame(s,ui,dl);
    assert(s.records[2].undone && s.target == "a3");
    let draft = kui_agent_activity::item_new("draft","Monday","20:30","mail","Saved a draft",kui_agent_activity::ActivityActor.Auto)
        .with_details([kui_agent_activity::detail("Team","Orchid")]).with_undo(kui_agent_activity::undo_spec("Remove draft","10m"));
    s.set_items([draft]);
    assert(s.selected == "draft" && s.focused == "draft" && s.filtered_indices("orchid").len == 1);
    s = s.with_apps([kui_agent_activity::app_new("mail","Garden").with_account("Team")]);
    assert(s.filtered_indices("garden").len == 1);
    s.set_loading(true);
    activity_frame(s,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Monday"));
    s.set_loading(false);
    s.set_empty(true);
    activity_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Nothing yet") && kui_ui::drawlist_has_text(dl,"Nothing open"));
}
fn test_activity_resize_release_and_reflow() {
    kui::reset_theme();
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::init(ui);
    var s = kui_agent_activity::new();
    let base = kui_ui::eid_hash(s.id_str);
    let shell = kui_ui::eid_child(base,"shell");
    kui_ui::set_test_clock(true,10.0);
    defer kui_ui::set_test_clock(false);
    activity_frame(s,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:920.0,y:235.0,button:1,clicks:1,..},"");
    activity_frame(s,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:874.0,y:235.0,..},"");
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:846.0,y:235.0,button:1,..},"");
    activity_frame(s,ui,dl);
    assert(s.shell.panel_width == 434.0 && !s.shell.panel_dragging);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(shell,"fold-panel")));
    activity_frame(s,ui,dl);
    kui_ui::advance_test_clock(0.100);
    activity_frame(s,ui,dl);
    let intermediate = ui.bounds_of(base).size.width;
    assert(intermediate > 568.0 && intermediate < 998.0);
    kui_ui::advance_test_clock(1.0);
    activity_frame(s,ui,dl);
    assert(abs(ui.bounds_of(base).size.width-998.0)<0.1);
    ui.reduced_motion = true;
    s.shell.panel_open = true;
    activity_frame(s,ui,dl,859.0);
    assert(!kui_ui::drawlist_has_text(dl,"What happened"));
    activity_frame(s,ui,dl,860.0);
    assert(kui_ui::drawlist_has_text(dl,"What happened"));
}
