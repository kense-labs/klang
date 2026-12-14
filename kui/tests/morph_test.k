import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.icon_morph;
import kui.components.confirm_morph;
import kui.components.hold_to_confirm;

fn draw_morph(m: kui_icon_morph::IconMorph&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&) -> bool {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,560.0);
    let el,hit = m.render(ui);
    let root = kui_ui::div(ui).flex_row().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    hit
}

fn test_morph_reverse_and_controlled() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,3.0);
    var m = kui_icon_morph::new("tile",kui::Glyph.Menu,kui::Glyph.Close,"Open","Close").with_captions("Menu","Menu open");
    let id = kui_ui::eid_hash("tile");
    assert(!draw_morph(m,ui,dl) && ui.bounds_of(id).size.width == 124.5);
    assert(kui_ui::click_eid(ui,id) && draw_morph(m,ui,dl) && m.on);
    kui_ui::advance_test_clock(0.04);
    assert(kui_ui::click_eid(ui,id) && draw_morph(m,ui,dl) && !m.on);
    let start = ui.state_of(id).float_val;
    assert(start > 0.0 && start < 1.0);
    m = m.controlled(true);
    kui_ui::press_key(ui,"Return");
    assert(draw_morph(m,ui,dl) && m.requested && !m.on);
    m.set(true);
    ui.reduced_motion = true;
    assert(!draw_morph(m,ui,dl) && m.on && kui_ui::drawlist_has_text(dl,"Menu open"));
    kui_ui::set_test_clock(false);
}

fn test_morph_heart_and_custom_pairs() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,8.0);
    var m = kui_icon_morph::new("like",kui::Glyph.Heart,kui::Glyph.Heart,"Like","Unlike");
    assert(!draw_morph(m,ui,dl));
    assert(kui_ui::click_id(ui,"like") && draw_morph(m,ui,dl));
    kui_ui::advance_test_clock(0.13);
    assert(!draw_morph(m,ui,dl));
    let burst = dl.vertices.len;
    kui_ui::advance_test_clock(0.9);
    assert(!draw_morph(m,ui,dl) && dl.vertices.len < burst);
    var custom = kui_icon_morph::new("pair",kui::Glyph.Lock,kui::Glyph.Eye,"Lock","Show");
    assert(!draw_morph(custom,ui,dl) && dl.vertices.len > 0);
    let w = ui.bounds_of(kui_ui::eid_hash("pair")).size.width;
    assert(w == 44.0);
    kui_ui::set_test_clock(false);
}

fn draw_confirm(cm: kui_confirm_morph::ConfirmMorph&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&) -> bool {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(760.0,520.0);
    let el,hit = cm.render(ui);
    let root = kui_ui::div(ui).flex_row().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    hit
}

fn test_confirm_request_retry_undo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true,3.0);
    var cm = kui_confirm_morph::new();
    let id = kui_ui::eid_hash("remove");
    let trigger = kui_ui::eid_child(id,"trigger");
    let answer = kui_ui::eid_child(id,"answer");
    assert(!draw_confirm(cm,ui,dl));
    assert(kui_ui::click_eid(ui,trigger) && !draw_confirm(cm,ui,dl));
    assert(ui.is_focused(answer) && !ui.focus_visible);
    kui_ui::press_key(ui,"Return");
    assert(draw_confirm(cm,ui,dl) && cm.request.intent == kui_confirm_morph::Intent.Delete);
    let ticket = cm.request.ticket;
    kui_ui::advance_test_clock(2.0);
    cm.set_mode(kui_confirm_morph::ConfirmMode.Hold);
    assert(!draw_confirm(cm,ui,dl) && cm.working() && cm.mode == kui_confirm_morph::ConfirmMode.Click);
    assert(!cm.complete(ticket-1,true) && cm.complete(ticket,false));
    assert(!draw_confirm(cm,ui,dl) && kui_ui::drawlist_has_text(dl,"Retry"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(id,"retry")) && draw_confirm(cm,ui,dl));
    assert(!cm.complete(ticket,true) && cm.complete(cm.request.ticket,true));
    cm.set_available(false);
    assert(!draw_confirm(cm,ui,dl) && kui_ui::drawlist_has_text(dl,"Undo"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(id,"undo")) && draw_confirm(cm,ui,dl));
    assert(cm.request.intent == kui_confirm_morph::Intent.Undo && cm.complete(cm.request.ticket,true));
    cm.set_available(true);
    assert(!draw_confirm(cm,ui,dl) && kui_ui::drawlist_has_text(dl,"Delete project"));
    kui_ui::set_test_clock(false);
}

fn test_confirm_hold_release_and_timeout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,4.0);
    var cm = kui_confirm_morph::new();
    cm.set_mode(kui_confirm_morph::ConfirmMode.Hold);
    let id = kui_ui::eid_hash("remove");
    let trigger = kui_ui::eid_child(id,"trigger");
    let answer = kui_ui::eid_child(id,"answer");
    assert(!draw_confirm(cm,ui,dl));
    assert(kui_ui::click_eid(ui,trigger) && !draw_confirm(cm,ui,dl));
    kui_ui::advance_test_clock(0.50);
    assert(!draw_confirm(cm,ui,dl));
    let c = kui_ui::center(ui.bounds_of(answer));
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.MouseDown, x:c.x, y:c.y,button:1,.. },"");
    assert(!draw_confirm(cm,ui,dl) && cm.phase == kui_confirm_morph::ConfirmState.Holding);
    kui_ui::advance_test_clock(0.60);
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.MouseMove, x:c.x+150.0,y:c.y,.. },"");
    assert(!draw_confirm(cm,ui,dl) && cm.phase == kui_confirm_morph::ConfirmState.Armed);
    kui_ui::advance_test_clock(0.04);
    let frac,active = cm.drain.value(false);
    assert(active && frac > 0.0 && frac < 0.60);
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.MouseMove,x:c.x,y:c.y,.. },"");
    assert(!draw_confirm(cm,ui,dl) && cm.phase == kui_confirm_morph::ConfirmState.Armed);
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.MouseUp,x:c.x,y:c.y,button:1,.. },"");
    assert(!draw_confirm(cm,ui,dl));
    kui_ui::advance_test_clock(6.0);
    assert(!draw_confirm(cm,ui,dl) && cm.phase == kui_confirm_morph::ConfirmState.Idle);
    ui.reduced_motion = true;
    assert(!draw_confirm(cm,ui,dl));
    assert(kui_ui::click_eid(ui,trigger) && !draw_confirm(cm,ui,dl));
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.KeyDown,.. },"Space");
    assert(!draw_confirm(cm,ui,dl) && cm.phase == kui_confirm_morph::ConfirmState.Holding);
    kui_ui::advance_test_clock(0.999);
    assert(!draw_confirm(cm,ui,dl));
    kui_ui::advance_test_clock(0.002);
    assert(draw_confirm(cm,ui,dl) && cm.working());
    let pending = cm.request.ticket;
    cm.restore();
    assert(!cm.complete(pending,true) && cm.available);
    kui_ui::set_test_clock(false);
}

fn test_confirm_countdown_cancel_and_undo_expiry() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true,2.0);
    var cm = kui_confirm_morph::new();
    cm.set_mode(kui_confirm_morph::ConfirmMode.Countdown);
    let id = kui_ui::eid_hash("remove");
    let trigger = kui_ui::eid_child(id,"trigger");
    let answer = kui_ui::eid_child(id,"answer");
    assert(!draw_confirm(cm,ui,dl));
    for i in 0..3 {
        assert(kui_ui::click_eid(ui,trigger) && !draw_confirm(cm,ui,dl));
        assert(kui_ui::click_eid(ui,answer) && !draw_confirm(cm,ui,dl));
        assert(kui_ui::drawlist_has_text(dl,"Deleting in 3"));
        kui_ui::advance_test_clock(2.999);
        assert(!draw_confirm(cm,ui,dl) && kui_ui::drawlist_has_text(dl,"Deleting in 1"));
        if i == 0 { kui_ui::press_key(ui,"Escape"); }
        if i == 1 { assert(kui_ui::click_eid(ui,kui_ui::eid_child(id,"cancel"))); }
        if i < 2 { assert(!draw_confirm(cm,ui,dl) && ui.is_focused(trigger)); }
    }
    kui_ui::advance_test_clock(0.002);
    assert(draw_confirm(cm,ui,dl) && cm.complete(cm.request.ticket,true));
    cm.set_available(false);
    kui_ui::advance_test_clock(4.999);
    assert(!draw_confirm(cm,ui,dl) && kui_ui::drawlist_has_text(dl,"Undo"));
    kui_ui::advance_test_clock(0.002);
    assert(!draw_confirm(cm,ui,dl) && cm.phase == kui_confirm_morph::ConfirmState.Idle && !cm.available);
    kui_ui::set_test_clock(false);
}

fn draw_hold(h: kui_hold_to_confirm::HoldToConfirm&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&) -> bool {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,520.0);
    let el,hit = h.render(ui);
    let root = kui_ui::div(ui).flex_row().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    hit
}

fn hold_pointer(ui: kui_ui::Ui&, kind: kui_ui::UiEventKind, dx: f32 = 0.0) {
    let c = kui_ui::center(ui.bounds_of(kui_ui::eid_hash("del")));
    ui.push_event_key(kui_ui::UiEvent { kind:kind,x:c.x+dx,y:c.y,button:1,.. },"");
}

fn test_hold_cancel_repress_and_commit_edge() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,3.0);
    var h = kui_hold_to_confirm::new("del").with_done_label("Deleted").danger();
    let id = kui_ui::eid_hash("del");
    assert(!draw_hold(h,ui,dl));
    let width = ui.bounds_of(id).size.width;
    hold_pointer(ui,kui_ui::UiEventKind.MouseDown);
    assert(!draw_hold(h,ui,dl) && h.holding && h.progress == 0.0);
    kui_ui::advance_test_clock(0.6);
    hold_pointer(ui,kui_ui::UiEventKind.MouseMove,width*0.5+23.0);
    assert(!draw_hold(h,ui,dl) && h.progress == 0.5);
    hold_pointer(ui,kui_ui::UiEventKind.MouseMove,width*0.5+25.0);
    assert(!draw_hold(h,ui,dl) && h.event == kui_hold_to_confirm::HoldEvent.Released);
    kui_ui::advance_test_clock(0.05);
    hold_pointer(ui,kui_ui::UiEventKind.MouseMove);
    assert(!draw_hold(h,ui,dl) && !h.holding && h.progress > 0.0 && h.progress < 0.5);
    hold_pointer(ui,kui_ui::UiEventKind.MouseUp);
    assert(!draw_hold(h,ui,dl));
    let at_edge = h.progress;
    hold_pointer(ui,kui_ui::UiEventKind.MouseDown);
    assert(!draw_hold(h,ui,dl) && h.progress == at_edge);
    kui_ui::advance_test_clock(1.0);
    assert(draw_hold(h,ui,dl) && h.confirmed && !h.holding);
    kui_ui::advance_test_clock(0.075);
    assert(!draw_hold(h,ui,dl) && ui.bounds_of(id).size.width < width);
    assert(kui_ui::drawlist_has_text(dl,"Hold to delete") && kui_ui::drawlist_has_text(dl,"Deleted"));
    kui_ui::advance_test_clock(1.0);
    assert(!draw_hold(h,ui,dl) && h.confirmed && !kui_ui::drawlist_has_text(dl,"Hold to delete"));
    h.reset(ui);
    assert(!draw_hold(h,ui,dl) && !h.holding && !h.confirmed);
    kui_ui::set_test_clock(false);
}

fn test_hold_deadline_focus_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true,6.0);
    var h = kui_hold_to_confirm::new("del");
    assert(!draw_hold(h,ui,dl));
    hold_pointer(ui,kui_ui::UiEventKind.MouseDown);
    assert(!draw_hold(h,ui,dl) && h.holding);
    kui_ui::advance_test_clock(1.199);
    hold_pointer(ui,kui_ui::UiEventKind.MouseUp);
    assert(!draw_hold(h,ui,dl) && !h.confirmed && h.progress == 0.0);
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.KeyDown,.. },"Space");
    assert(!draw_hold(h,ui,dl) && h.keyboard && h.holding);
    kui_ui::advance_test_clock(0.6);
    ui.clear_focus();
    assert(!draw_hold(h,ui,dl) && !h.holding);
    kui_ui::press_key(ui,"Tab");
    assert(!draw_hold(h,ui,dl));
    ui.push_event_key(kui_ui::UiEvent { kind:kui_ui::UiEventKind.KeyDown,.. },"Return");
    assert(!draw_hold(h,ui,dl) && h.holding);
    kui_ui::advance_test_clock(1.199);
    assert(!draw_hold(h,ui,dl) && h.progress < 1.0);
    kui_ui::advance_test_clock(0.001);
    assert(draw_hold(h,ui,dl) && h.confirmed);
    assert(!draw_hold(h,ui,dl));
    kui_ui::set_test_clock(false);
}
