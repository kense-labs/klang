import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.kanban;

fn test_kanban_model() {
    var kb = kui_kanban::new();
    let all,opened,done = kb.scope_counts();
    assert(all == 11 && opened == 9 && done == 2);
    assert(kb.move_card(0,3,1));
    assert(kb.cards[0].status == kui_kanban::KanbanStatus.Fixed);
    let ids = kb.visible_card_indices(3);
    assert(ids.len == 3 && ids[1] == 0);
    assert(kb.move_card(0,1));
    assert(kb.cards[0].status == kui_kanban::KanbanStatus.Progress);
    let added = kb.create_issue("   Launch  ","hello",0,kui_kanban::KanbanStatus.Review);
    assert(added == 11 && kb.cards[added].title == "Launch");
    assert(kb.add_comment(added,"Hi"));
    assert(kb.add_sub(added,"Check report"));
    kb.open_card(added);
    var ui = kui_ui::Ui { .. };
    let _ = kui_kanban::demo(ui);
}

fn setup_board(ui: kui_ui::Ui&, motion: bool = false) {
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = !motion;
    kui::init(ui);
    ui.reduced_motion = !motion;
    kui_ui::set_test_clock(true,25.0);
}

fn frame_board(kb: kui_kanban::KanbanScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1152.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,760.0);
    let page = kb.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(page);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_kanban_geometry_and_drag() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    setup_board(ui);
    var kb = kui_kanban::new();
    let base = kui_ui::eid_hash(kb.id_str);
    let first = kui_kanban::card_id(base,0);
    frame_board(kb,ui,dl);
    let b = ui.bounds_of(first);
    assert(abs(b.origin.x-286.5) < 1.0 && abs(b.origin.y-134.5) < 1.0 && b.size.height == 110.0);
    let to = ui.bounds_of(kui_kanban::card_id(base,10)).center();
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 330.0, y: 175.0, button: 1, .. },"");
    frame_board(kb,ui,dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 333.0, y: 179.0, .. },"");
    frame_board(kb,ui,dl);
    assert(kb.drag.index == 0 && !kb.drag.active);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: to.x, y: to.y, .. },"");
    frame_board(kb,ui,dl);
    assert(kb.drag.active && kb.drag.column == 3 && kb.drag.slot == 1);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: to.x, y: to.y, button: 1, .. },"");
    frame_board(kb,ui,dl);
    let ids = kb.visible_card_indices(3);
    assert(ids[1] == 0 && kb.open_issue_idx == -1 && kb.activity.len == 3);
    assert(kb.events[0].kind == kui_kanban::KanbanEvent.MoveCard && kb.events[0].to_col == 3);
    kui_ui::press_key(ui,"[");
    frame_board(kb,ui,dl);
    assert(kb.cards[0].column == 2 && kb.cards[0].status == kui_kanban::KanbanStatus.Progress);
    kb.nudge(-1);
    let reordered = kb.visible_card_indices(2);
    assert(reordered[2] == 0 && kb.activity.len == 4);
    frame_board(kb,ui,dl,390.0);
    let mobile = ui.bounds_of(kui_kanban::column_id(base,0));
    assert(mobile.origin.x == 17.0 && mobile.origin.y == 125.0 && mobile.size.width == 176.0);
    assert(kui_ui::click_eid(ui,kui_kanban::action(kui_kanban::action(base,"shell"),"mobile-open")));
    frame_board(kb,ui,dl,390.0);
    assert(kb.shell.mobile_side_open && kui_ui::drawlist_has_text(dl,"My issues"));
    kui_ui::set_test_clock(false);
}

fn test_kanban_filter_and_sort() {
    var kb = kui_kanban::new();
    kb.filter_status_mask = 1;
    kb.search.set_text(" BILLING ");
    let n,a,b = kb.scope_counts();
    assert(n == 1 && a == 1 && b == 0 && kb.filter_count() == 2);
    let one = kb.visible();
    assert(one.len == 1 && one[0] == 8);
    kb.clear_filters();
    kb.search.set_text("credential");
    assert(kb.visible().len == 0);
    kb.search.set_text("OAuth");
    assert(kb.visible().len == 0);
    kb.search.set_text("google");
    assert(kb.visible().len == 1);
    kb.clear_filters();
    kb.filter_assignee = 0;
    let count,open,done = kb.scope_counts();
    assert(count == 3 && open == 2 && done == 1);
    kb.clear_filters();
    kb.sort = kui_kanban::KanbanSort.Title;
    let q = kb.visible_card_indices(1);
    assert(q[0] == 4 && q[1] == 3 && q[2] == 5);
    kb.sort = kui_kanban::KanbanSort.Comments;
    let ties = kb.visible_card_indices(1);
    assert(ties[0] == 3 && ties[1] == 4);
    kb.set_empty(true);
    assert(kb.visible().len == 0);
    assert(kb.create_issue("  ","",1,kui_kanban::KanbanStatus.Review) < 0);
    for j in 0..5 { assert(kb.create_issue(str("Topic ",j),"",0,kui_kanban::KanbanStatus.Review) == 11+j); }
    assert(!kb.empty && kb.cards[15].key == "NOR-157");
}

fn test_kanban_modal_and_nested_menu() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    setup_board(ui);
    var kb = kui_kanban::new();
    let base = kui_ui::eid_hash(kb.id_str);
    frame_board(kb,ui,dl);
    kui_ui::press_key(ui,"n");
    frame_board(kb,ui,dl);
    assert(kb.composer_open && ui.is_focused(kb.draft.id));
    kui_ui::type_text(ui,"移动端检查");
    frame_board(kb,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,101)));
    frame_board(kb,ui,dl);
    assert(kb.popup == kui_kanban::Popup.Priority);
    assert(kui_ui::drawlist_has_text(dl,"High priority"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,202)));
    frame_board(kb,ui,dl);
    assert(kb.composer_col == 2 && kb.composer_assignee == 0 && kb.popup == kui_kanban::Popup.Closed);
    assert(kui_ui::click_eid(ui,kui_kanban::action(base,"more")));
    frame_board(kb,ui,dl);
    kui_ui::press_key(ui,"Return",false,true);
    frame_board(kb,ui,dl);
    assert(kb.cards.len == 12 && kb.cards[11].title == "移动端检查" && kb.cards[11].column == 2);
    assert(kb.composer_open && kb.draft.value.len == 0 && ui.is_focused(kb.draft.id));
    kui_ui::press_key(ui,"Escape");
    frame_board(kb,ui,dl);
    kui_ui::press_key(ui,"v");
    frame_board(kb,ui,dl);
    assert(kb.view_mode == kui_kanban::KanbanViewMode.List && kui_ui::drawlist_has_text(dl,"NOR-153"));
    kui_ui::set_test_clock(false);
}

fn test_kanban_detail_and_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    setup_board(ui,true);
    var kb = kui_kanban::new();
    let base = kui_ui::eid_hash(kb.id_str);
    frame_board(kb,ui,dl);
    assert(kui_ui::click_eid(ui,kui_kanban::card_id(base,0)));
    frame_board(kb,ui,dl);
    assert(kb.open_issue_idx == 0 && kui_ui::drawlist_has_text(dl,"2/3"));
    assert(kui_ui::click_eid(ui,kui_kanban::action(base,"new-sub")));
    frame_board(kb,ui,dl);
    assert(ui.is_focused(kb.sub.id));
    kui_ui::type_text(ui,"QA");
    frame_board(kb,ui,dl);
    kui_ui::press_key(ui,"Return");
    frame_board(kb,ui,dl);
    assert(kb.subs.len == 4 && kb.subs[3].title == "QA");
    kui_ui::advance_test_clock(0.08);
    frame_board(kb,ui,dl);
    let progress = kui_kanban::action(kui_kanban::card_id(base,0),"progress");
    let f,_,moving = ui.state_of(kui_ui::eid_child(progress,"face-width")).primary_slide.sample(kui_ui::now_secs());
    assert(moving && f < 0.667 && f > 0.5);
    ui.set_focus(kb.comment.id);
    kui_ui::type_text(ui,"复现完成");
    frame_board(kb,ui,dl);
    kui_ui::press_key(ui,"Return",false,false,true);
    frame_board(kb,ui,dl);
    assert(kb.cards[0].comments == 33 && kb.activity[2].body == "复现完成" && kb.comment.value.len == 0);
    ui.set_focus(kb.title.id);
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui,"Release");
    frame_board(kb,ui,dl);
    assert(kb.cards[0].title == "Release");
    kb.remove_card(0);
    assert(kb.subs.len == 0 && kb.activity.len == 0);
    assert(kb.create_issue("Test","",0,kui_kanban::KanbanStatus.Review) == 0);
    assert(kb.cards[0].key == "NOR-153" && kb.activity.len == 1);
    kui_ui::set_test_clock(false);
}

fn test_kanban_standalone_loading_empty_and_search() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    setup_board(ui);
    var kb = kui_kanban::new("solo").with_standalone(true).with_loading(true);
    let base = kui_ui::eid_hash(kb.id_str);
    frame_board(kb,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Reset password flow issue"));
    kb.set_loading(false);
    kb.set_empty(true);
    frame_board(kb,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"No tasks yet"));
    kb.set_empty(false);
    kui_ui::press_key(ui,"/");
    frame_board(kb,ui,dl);
    kui_ui::type_text(ui,"not-in-the-board");
    frame_board(kb,ui,dl);
    assert(kb.search_open && kui_ui::drawlist_has_text(dl,"No matching tasks"));
    assert(kui_ui::click_eid(ui,kui_kanban::action(base,"clear-filter")));
    frame_board(kb,ui,dl);
    assert(kb.visible().len == 11 && !kb.search_open);
    kui_ui::set_test_clock(false);
}

fn test_kanban_custom_columns_reorder_and_done_tone() {
    var kb = kui_kanban::new("custom");
    let cols: kui_kanban::KanbanColumn[2] = [
        kui_kanban::KanbanColumn { id: "closed", label: "Closed", tone: kui_kanban::KanbanTone.Done },
        kui_kanban::KanbanColumn { id: "active", label: "On deck", tone: kui_kanban::KanbanTone.High },
    ];
    let cards: kui_kanban::KanbanCard[1] = [
        kui_kanban::KanbanCard { key: "I-17", title: "Reconcile totals", column: 1 },
    ];
    assert(kb.with_columns(cols) && kb.with_cards(cards));
    assert(kb.column_index("closed") == 0);
    assert(kb.move_card(0,0) && kb.cards[0].status == kui_kanban::KanbanStatus.Fixed);
    let all,opened,done = kb.scope_counts();
    assert(all == 1 && opened == 0 && done == 1);
    let reversed: kui_kanban::KanbanColumn[2] = [cols[1],cols[0]];
    assert(kb.with_columns(reversed) && kb.cards[0].column == 1);
    assert(kb.move_card(0,0) && kb.cards[0].status == kui_kanban::KanbanStatus.Progress);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    setup_board(ui);
    frame_board(kb,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"ON DECK"));
    kui_ui::set_test_clock(false);
}
