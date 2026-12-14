// Behavior and geometry from Rust TaskBoardBlock and the 894px / 390px WASM previews.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.task_board;

fn draw_board(st: kui_task_board::TaskBoardBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width, 620.0);
    let el = st.render(ui);
    kui_ui::finish_frame(ui, dl, el.idx);
    ui.clear_events();
}

fn test_task_board_layout_and_pointer_reorder() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_task_board::new("board");
    let base = kui_ui::eid_hash("board");
    let id = kui_ui::eid_child(base, "NW-224");
    draw_board(st, ui, dl);
    assert(st.tasks.len == 10 && st.statuses.len == 4);
    let first = ui.bounds_of(id);
    assert(abs(first.origin.x - 34.0) < 0.6 && abs(first.origin.y - 96.0) < 0.6);
    assert(abs(first.size.height - 118.0) < 1.0 && abs(first.size.width - 194.0) < 1.0);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 74.0, y: 126.0, .. }, "");
    draw_board(st, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 77.0, y: 130.0, .. }, "");
    draw_board(st, ui, dl);
    assert(st.drag.index == 0 && !st.drag.active);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 342.0, y: 180.0, .. }, "");
    draw_board(st, ui, dl);
    assert(st.drag.active && st.drag.column == 1 && st.drag.slot == 1);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 342.0, y: 180.0, .. }, "");
    draw_board(st, ui, dl);
    assert(st.open_task_idx == -1 && st.tasks[2].key == "NW-224" && st.tasks[2].col_idx == 1);
    assert(st.events[0] == kui_task_board::TaskBoardEvent.TaskMoved && st.events[1] == kui_task_board::TaskBoardEvent.TasksChanged);
    assert(ui.bounds_of(id).origin.x > first.origin.x + 200.0);
    draw_board(st, ui, dl, 390.0);
    assert(!kui_ui::drawlist_has_text(dl, "Northwind") && !kui_ui::drawlist_has_text(dl, "10 tasks"));
    let column = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_child(base, "column"), 0));
    assert(column.size.width == 232.0 && column.origin.x == 23.0);
}

fn test_board_editor_filters_and_multiple_additions() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_task_board::new("board");
    let base = kui_ui::eid_hash("board");
    draw_board(st, ui, dl);
    assert(kui_ui::click_eid(ui, st.search.id));
    draw_board(st, ui, dl);
    kui_ui::type_text(ui, "sTRiPe");
    draw_board(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "1 tasks") && !kui_ui::drawlist_has_text(dl, "NW-209"));
    kui_ui::press_key(ui, "Escape");
    draw_board(st, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 2)));
    draw_board(st, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "filter"), 2)));
    draw_board(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "3 tasks"));
    for i in 0..2 {
        assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 20)));
        draw_board(st, ui, dl);
        assert(st.quick_add_col == 0 && ui.is_focused(st.quick.id));
        kui_ui::press_key(ui, "Return");
        draw_board(st, ui, dl);
        assert(st.tasks.len == 10 + i);
        kui_ui::type_text(ui, " 支付重试 ");
        kui_ui::press_key(ui, "Return");
        draw_board(st, ui, dl);
        assert(st.tasks[0].label_mask == 4 && st.tasks[0].title_en == "支付重试");
        assert(st.tasks[0].key == str("NW-", 235 + i));
        assert(st.quick_add_col == -1 && st.tasks.len == 11 + i);
    }
    assert(st.tasks[1].key == "NW-235");
    assert(kui_ui::click_id(ui, "board-compact"));
    draw_board(st, ui, dl);
    assert(st.compact && kui_ui::drawlist_has_text(dl, "NW-236"));
}

fn test_board_inspector_keyboard_commit_scroll_and_delete() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_task_board::new("board");
    let base = kui_ui::eid_hash("board");
    draw_board(st, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "NW-224")));
    draw_board(st, ui, dl);
    assert(st.open_task_idx == 0 && kui_ui::drawlist_has_text(dl, "Priority"));
    assert(kui_ui::click_eid(ui, st.title.id));
    draw_board(st, ui, dl);
    kui_ui::press_key(ui, "a", false, true);
    kui_ui::type_text(ui, "测试AB");
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Backspace");
    kui_ui::type_text(ui, "新");
    draw_board(st, ui, dl);
    assert(st.tasks[0].title_en == "测试新B");
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 303)));
    draw_board(st, ui, dl);
    assert(st.tasks[0].priority == kui_task_board::TaskPriority.High);
    kui_ui::wheel_at(ui, 632.0, 340.0, -8.0);
    draw_board(st, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 402)));
    draw_board(st, ui, dl);
    assert(st.tasks[0].sub_done == 3);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, alt: true, .. }, "Right");
    draw_board(st, ui, dl);
    assert(st.tasks[st.open_task_idx].key == "NW-224" && st.tasks[st.open_task_idx].col_idx == 1);
    kui_ui::wheel_at(ui, 632.0, 340.0, 8.0);
    draw_board(st, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "delete")));
    draw_board(st, ui, dl);
    assert(st.open_task_idx == -1 && st.tasks.len == 9 && kui_ui::drawlist_has_text(dl, "Deleted NW-224"));
}

fn test_board_motion_enters_reverses_and_settles() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui_ui::set_test_clock(true, 100.0);
    kui::reset_theme();
    kui::init(ui);
    var st = kui_task_board::new("board");
    let base = kui_ui::eid_hash("board");
    let phase = kui_ui::eid_child(base, "drawer-presence");
    draw_board(st, ui, dl);
    st.inspect_task(0);
    draw_board(st, ui, dl);
    kui_ui::advance_test_clock(0.06);
    draw_board(st, ui, dl);
    let midway, moving = ui.state_of(phase).primary_slide.value(false);
    assert(moving && midway > 0.0 && midway < 1.0);
    st.inspect_task(-1);
    draw_board(st, ui, dl);
    let reversed, _ = ui.state_of(phase).primary_slide.value(false);
    assert(abs(midway - reversed) < 0.002 && kui_ui::drawlist_has_text(dl, "Priority"));
    kui_ui::advance_test_clock(1.0);
    draw_board(st, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Priority"));
    kui_ui::set_test_clock(false);
}
