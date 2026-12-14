import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_inbox_board;

fn test_board_order_filter_and_transition() {
    var rows = kui_agent_inbox_board::default_board_tasks();
    assert(rows.len == 7);
    assert(kui_agent_inbox_board::filter_board_tasks(rows,kui_agent_inbox_board::BoardScope.NeedsYou,"","").len == 2);
    assert(kui_agent_inbox_board::filter_board_tasks(rows,kui_agent_inbox_board::BoardScope.Running,"","").len == 3);
    assert(kui_agent_inbox_board::filter_board_tasks(rows,kui_agent_inbox_board::BoardScope.Done,"","").len == 2);
    let by_agent = kui_agent_inbox_board::ordered_navigation_ids(rows,kui_agent_inbox_board::BoardScope.All,"writer","  ");
    assert(by_agent.len == 3 && by_agent[0] == 3 && by_agent[2] == 6);
    let by_desc = kui_agent_inbox_board::ordered_navigation_ids(rows,kui_agent_inbox_board::BoardScope.All,""," POSTGRES ");
    assert(by_desc.len == 1 && by_desc[0] == 0);
    assert(rows[0].transition(kui_agent_inbox_board::AgentInboxBoardEvent.Reject));
    assert(rows[0].status.column() == kui_agent_inbox_board::BoardColumn.Done);
    assert(!rows[0].transition(kui_agent_inbox_board::AgentInboxBoardEvent.Approve));
    assert(rows[0].steps.len == 5 && rows[0].elapsed == "6m 13s");
    assert(rows[0].transition(kui_agent_inbox_board::AgentInboxBoardEvent.Retry));
    assert(rows[0].steps.len == 6 && rows[0].elapsed == "1s");
    let nav = kui_agent_inbox_board::ordered_navigation_ids(rows,kui_agent_inbox_board::BoardScope.All,"","");
    assert(nav[0] == 1 && nav[1] == 0 && nav[6] == 6);
    assert(rows[1].transition(kui_agent_inbox_board::AgentInboxBoardEvent.Retry));
    assert(!rows[1].transition(kui_agent_inbox_board::AgentInboxBoardEvent.Retry));
    rows[0].status = kui_agent_inbox_board::BoardTaskStatus.Waiting;
    assert(rows[0].transition(kui_agent_inbox_board::AgentInboxBoardEvent.Approve));
    assert(rows[0].elapsed == "just now" && rows[0].steps[6].label == "Approved – running on production");
}
fn test_board_create() {
    var s = kui_agent_inbox_board::new().with_empty(true);
    s.modal_open = true;
    s.prompt.set_value("    ");
    assert(!s.create_task_from_modal() && s.modal_open);
    s.prompt.set_value("  中文长标题1234567890123456789012345678901234567890\n正文  ");
    s.modal_agent = 2;
    assert(s.create_task_from_modal());
    assert(!s.empty && !s.modal_open && s.tasks.len == 8);
    assert(s.tasks[0].task_title() == "中文长标题123456789012345678901234567890123456…");
    assert(s.open_task_id() == "task-new-1" && s.tasks[0].agent == "writer");
    assert(s.events.len == 2 && s.events[0].kind == kui_agent_inbox_board::AgentInboxBoardEvent.Create);
    assert(s.events[1].kind == kui_agent_inbox_board::AgentInboxBoardEvent.Select);
    s.prompt.set_value("second");
    assert(s.create_task_from_modal() && s.open_task_id() == "task-new-2");
    assert(s.tasks[1].task_id() == "task-new-1" && s.tasks[2].task_id() == "migrate");
}

fn board_frame(s: kui_agent_inbox_board::AgentInboxBoardScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 1280.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let root = s.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}
fn test_board_geometry_inspector() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_inbox_board::new();
    let base = kui_ui::eid_hash(s.id_str);
    let id = kui_agent_inbox_board::card_id(base,"migrate");
    board_frame(s,ui,dl);
    board_frame(s,ui,dl);
    let initial = ui.bounds_of(id);
    assert(abs(initial.origin.x-289.0)<0.6 && abs(initial.origin.y-97.0)<0.6);
    assert(abs(initial.size.height-112.0)<0.6);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"act-reject")));
    board_frame(s,ui,dl);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_inbox_board::AgentInboxBoardEvent.Reject);
    assert(ui.bounds_of(id).origin.x > 760.0 && s.tasks[0].status == kui_agent_inbox_board::BoardTaskStatus.Stopped);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"act-retry")));
    board_frame(s,ui,dl);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_inbox_board::AgentInboxBoardEvent.Retry);
    assert(ui.bounds_of(id).origin.x > 500.0 && ui.bounds_of(id).origin.x < 580.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"act-open")));
    board_frame(s,ui,dl);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_inbox_board::AgentInboxBoardEvent.Open);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(kui_ui::eid_child(base,"shell"),"fold-panel")));
    board_frame(s,ui,dl);
    assert(!s.shell.panel_open);
    kui_ui::type_text(ui,"j");
    board_frame(s,ui,dl);
    assert(s.open_task_id() == "review-pr" && !s.shell.panel_open);
    kui_ui::press_key(ui,"Return");
    board_frame(s,ui,dl);
    assert(s.shell.panel_open && s.open_task_id() == "review-pr");
}
fn test_board_modal_shortcuts() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_inbox_board::new();
    let base = kui_ui::eid_hash(s.id_str);
    board_frame(s,ui,dl);
    kui_ui::type_text(ui,"n");
    board_frame(s,ui,dl);
    assert(s.modal_open && s.prompt.value() == "" && ui.is_focused(kui_agent_inbox_board::editor_id(s.prompt)));
    assert(abs(ui.bounds_of(kui_ui::eid_child(base,"dialog")).size.width-468.0)<0.5);
    kui_ui::type_text(ui,"检查新手引导");
    board_frame(s,ui,dl);
    kui_ui::press_key(ui,"Return");
    board_frame(s,ui,dl);
    kui_ui::type_text(ui,"Review first run");
    board_frame(s,ui,dl);
    assert(s.prompt.value() == "检查新手引导\nReview first run");
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,102)));
    board_frame(s,ui,dl);
    assert(s.modal_agent == 2);
    kui_ui::press_key(ui,"Return",false,false,true);
    board_frame(s,ui,dl);
    assert(s.events.len == 2 && s.tasks.len == 8 && s.tasks[0].agent == "writer");
    assert(s.tasks[0].task_title() == "检查新手引导" && s.tasks[0].task_description() == "检查新手引导\nReview first run");
    assert(!s.modal_open && s.prompt.value() == "");
    kui_ui::type_text(ui,"/");
    board_frame(s,ui,dl);
    assert(s.search_open && s.query() == "");
    kui_ui::type_text(ui,"jarXn");
    board_frame(s,ui,dl);
    assert(s.search.value() == "jarXn" && !s.modal_open && s.tasks[1].status == kui_agent_inbox_board::BoardTaskStatus.Waiting);
    assert(kui_ui::drawlist_has_text(dl,"No tasks"));
    kui_ui::press_key(ui,"Escape");
    board_frame(s,ui,dl);
    assert(!s.search_open && s.search.value() == "");
}
fn test_board_agent_filter_mobile() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_inbox_board::new();
    let base = kui_ui::eid_hash(s.id_str);
    board_frame(s,ui,dl,390.0);
    let first = ui.bounds_of(kui_agent_inbox_board::card_id(base,"migrate"));
    let running = ui.bounds_of(kui_agent_inbox_board::card_id(base,"review-pr"));
    assert(abs(first.origin.x-21.0)<0.5 && abs(first.origin.y-135.0)<0.5);
    assert(first.size.width == 348.0 && running.origin.y > first.origin.y+220.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"tool-agents")));
    board_frame(s,ui,dl,390.0);
    assert(s.agent_menu_open && kui_ui::click_eid(ui,kui_ui::eid_index(base,53)));
    board_frame(s,ui,dl,390.0);
    assert(s.agent_id() == "writer" && !s.agent_menu_open);
    assert(!kui_ui::drawlist_has_text(dl,"Migrate users table"));
    kui_ui::press_key(ui,"Right");
    board_frame(s,ui,dl,390.0);
    assert(s.view_mode == kui_agent_inbox_board::BoardViewMode.List);
    assert(ui.bounds_of(kui_agent_inbox_board::card_id(base,"release-notes")).size.height == 42.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,13)));
    board_frame(s,ui,dl,390.0);
    assert(s.scope == kui_agent_inbox_board::BoardScope.Done && !kui_ui::drawlist_has_text(dl,"Release notes v2.4"));
    kui_ui::type_text(ui,"j");
    board_frame(s,ui,dl,390.0);
    assert(s.open_task_id() == "onboarding-emails");
}
fn test_board_motion_and_custom_tasks() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var s = kui_agent_inbox_board::new().with_standalone(true)
        .with_agents([kui_agent_inbox_board::BoardAgent {id:"docs",name:"Documentation",color_rgb:0x5588ff}])
        .with_tasks([kui_agent_inbox_board::BoardTask {id:"unique",title:"Update guide",description:"KGPUI migration",agent:"docs"}])
        .with_open_task("unique");
    let base = kui_ui::eid_hash(s.id_str);
    kui_ui::set_test_clock(true,8.0);
    defer kui_ui::set_test_clock(false);
    board_frame(s,ui,dl,400.0);
    let c = kui_agent_inbox_board::card_id(base,"unique");
    let y = ui.bounds_of(c).origin.y;
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,11)));
    board_frame(s,ui,dl,400.0);
    let start = ui.bounds_of(c).origin.y;
    assert(abs(start-y-5.0)<0.5);
    kui_ui::advance_test_clock(0.06);
    board_frame(s,ui,dl,400.0);
    assert(ui.bounds_of(c).origin.y > y && ui.bounds_of(c).origin.y < start);
    kui_ui::advance_test_clock(0.15);
    board_frame(s,ui,dl,400.0);
    assert(abs(ui.bounds_of(c).origin.y-y)<0.1);
    kui_ui::type_text(ui,"n");
    board_frame(s,ui,dl,400.0);
    let modal = kui_ui::eid_child(base,"dialog");
    let first = ui.bounds_of(modal).origin.y;
    kui_ui::advance_test_clock(0.1);
    board_frame(s,ui,dl,400.0);
    let mid = ui.bounds_of(modal).origin.y;
    kui_ui::advance_test_clock(0.7);
    board_frame(s,ui,dl,400.0);
    assert(first > mid && mid > ui.bounds_of(modal).origin.y);
    kui_ui::press_key(ui,"Escape");
    board_frame(s,ui,dl,400.0);
    assert(!s.modal_open);
    s.set_loading(true);
    ui.reduced_motion = true;
    board_frame(s,ui,dl,399.0);
    assert(!kui_ui::drawlist_has_text(dl,"Update guide"));
    s.set_loading(false);
    s.set_empty(true);
    board_frame(s,ui,dl,399.0);
    assert(kui_ui::drawlist_has_text(dl,"No background tasks yet"));
}
