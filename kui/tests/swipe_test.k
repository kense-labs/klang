import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.swipe_actions;

fn swipe_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,520.0);
    let el = kui_swipe_actions::demo(ui);
    let root = kui_ui::div(ui).flex_col().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_swipe_menu_and_undo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    let base = kui_ui::eid_hash("inbox");
    let more = kui_swipe_actions::row_key(base,"more",0);
    swipe_frame(ui,dl);
    let y = ui.bounds_of(more).origin.y;
    assert(kui_ui::click_eid(ui,more));
    swipe_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Archive") && ui.bounds_of(more).origin.y == y);
    kui_ui::press_key(ui,"Return");
    swipe_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"3 left to triage") && kui_ui::drawlist_has_text(dl,"Archived"));
    assert(ui.is_focused(kui_swipe_actions::row_key(base,"more",1)));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"undo")));
    swipe_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"4 left to triage"));
}

fn pointer(x: f32, ms: f32, y: f32 = 130.0) -> kui_ui::UiEvent {
    kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:x,y:y,time_ms:ms,button:1,..}
}

fn test_swipe_reveal_action_and_cancel() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    let base = kui_ui::eid_hash("inbox");
    swipe_frame(ui,dl);
    for pass in 0..2 {
        ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,..pointer(280.0,10.0)},"");
        swipe_frame(ui,dl);
        ui.push_event_key(pointer(175.0,220.0),"");
        swipe_frame(ui,dl);
        ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,cancelled:pass == 0,..pointer(175.0,400.0)},"");
        swipe_frame(ui,dl);
        assert(kui_ui::drawlist_has_text(dl,"Snooze") == (pass == 1));
    }
    let rail = kui_swipe_actions::row_key(base,"rail",1);
    assert(abs(ui.bounds_of(rail).size.width-76.0) < 0.1);
    assert(kui_ui::click_eid(ui,rail));
    swipe_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Snoozed") && kui_ui::drawlist_has_text(dl,"3 left"));
}

fn test_swipe_velocity_hysteresis_and_restore() {
    kui::reset_theme();
    kui_ui::set_test_clock(true,2.0);
    var inbox = kui_swipe_actions::new();
    var row = kui_swipe_actions::SwipeRow {id:"r",label:"Read"};
    row.leading.push(kui_swipe_actions::action_new("archive","Archive",kui::Glyph.Archive));
    row.trailing.push(kui_swipe_actions::action_new("flag","Flag",kui::Glyph.Clock).keep_row());
    assert(inbox.add_row(row) && !inbox.add_row(row));
    inbox.begin(0,pointer(0.0,0.0),true);
    inbox.motion(pointer(6.0,10.0));
    assert(!inbox.drag.locked);
    inbox.motion(pointer(9.0,15.0,151.0));
    assert(inbox.drag.row < 0);
    inbox.begin(0,pointer(0.0,100.0),true);
    inbox.motion(pointer(184.0,200.0));
    assert(inbox.drag.armed);
    inbox.motion(pointer(165.0,214.0));
    assert(inbox.drag.armed);
    inbox.motion(pointer(158.0,219.0));
    assert(!inbox.drag.armed);
    inbox.release(pointer(158.0,230.0),true);
    assert(inbox.remaining() == 1 && inbox.open < 0);
    inbox.begin(0,pointer(0.0,300.0),false);
    inbox.motion(pointer(100.0,360.0));
    inbox.release(pointer(100.0,370.0),false);
    assert(inbox.remaining() == 0 && inbox.selection.action == "archive");
    kui_ui::advance_test_clock(0.12);
    let height,moving = inbox.rows[0].height.value(false);
    assert(moving && height > 0.0 && height < 1.0);
    kui_ui::advance_test_clock(0.22);
    let final_height,_ = inbox.rows[0].height.value(false);
    assert(final_height < 0.03 && inbox.restore("r",true));
    inbox.begin(0,pointer(300.0,500.0),true);
    inbox.motion(pointer(40.0,650.0));
    inbox.release(pointer(40.0,660.0),true);
    assert(inbox.remaining() == 1 && inbox.selection.action == "flag");
    inbox.full = false;
    inbox.begin(0,pointer(0.0,700.0),true);
    inbox.motion(pointer(290.0,760.0));
    inbox.release(pointer(290.0,770.0),true);
    assert(inbox.remaining() == 1 && inbox.open == 0 && inbox.rows[0].offset.to == 76.0);
    kui_ui::set_test_clock(false);
}
