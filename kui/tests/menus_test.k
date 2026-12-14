import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.dropdown_menu;
import kui.components.context_menu;

fn frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, context: bool = false, width: f32 = 390.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,520.0);
    let content = if context { kui_context_menu::demo(ui) } else { kui_dropdown_menu::demo(ui) };
    let root = kui_ui::div(ui).flex_col().items_center().justify_center().child(content);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_dropdown_open_end_archive_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    let base = kui_ui::eid_hash("project-menu");
    let trigger = kui_ui::eid_child(base,"trigger");
    let panel = kui_ui::eid_child(base,"panel");
    frame(ui,dl);
    assert(kui_ui::click_eid(ui,trigger));
    frame(ui,dl);
    let b = ui.bounds_of(trigger);
    let box = ui.bounds_of(panel);
    assert(box.size.width == 192.0 && abs(box.right()-b.right()) < 0.2 && abs(box.origin.y-b.bottom()-8.0)<0.2);
    assert(ui.is_focused(panel) && !ui.focus_visible);
    kui_ui::press_key(ui,"End");
    frame(ui,dl);
    kui_ui::press_key(ui,"Return");
    frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Project archived") && ui.is_focus_visible(trigger));
    kui_ui::press_key(ui,"Down");
    frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Edit project"));
    kui_ui::press_key(ui,"Escape");
    frame(ui,dl);
    assert(ui.is_focused(trigger) && !kui_ui::drawlist_has_text(dl,"Edit project"));
}

fn test_context_anchor_copy_denied_and_reopen() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    ui.clipboard_async = true;
    let base = kui_ui::eid_hash("project-target");
    let trigger = kui_ui::eid_child(base,"target");
    let panel = kui_ui::eid_child(base,"panel");
    frame(ui,dl,true);
    let c = kui_ui::center(ui.bounds_of(trigger));
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,button:3,x:c.x,y:c.y,..},"");
    frame(ui,dl,true);
    let b = ui.bounds_of(panel);
    assert(b.origin.x == 174.0 && b.origin.y == c.y && b.size.width == 208.0);
    kui_ui::press_key(ui,"c");
    frame(ui,dl,true);
    kui_ui::press_key(ui,"Return");
    frame(ui,dl,true);
    assert(ui.clipboard_pending && !kui_ui::drawlist_has_text(dl,"Link copied"));
    ui.clipboard_result = -1;
    frame(ui,dl,true);
    assert(kui_ui::drawlist_has_text(dl,"Could not copy. Try again."));
    kui_ui::press_key(ui,"F10",true);
    frame(ui,dl,true);
    assert(kui_ui::drawlist_has_text(dl,"Copy link") && ui.is_focused(panel));
    frame(ui,dl,true,760.0);
    assert(!kui_ui::drawlist_has_text(dl,"Copy link") && ui.is_focused(trigger));
}

fn long_frame(menu: kui_dropdown_menu::DropdownMenu&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, count: i64 = 8) -> i64 {
    var items: kui::MenuItem[..8] = [];
    let labels: (const u8[:])[8] = ["A","B","C","D","E","F","G","H"];
    for i in 0..count {
        items.push(kui::MenuItem {id:labels[i],label:labels[i],disabled:i == 0 || i == 3});
    }
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,220.0);
    let el,sel = menu.render(ui,items);
    let idx = sel.index;
    let root = kui_ui::div(ui).flex_col().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    idx
}

fn test_menu_long_scroll_disabled_rows_and_label_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,5.0);
    var menu = kui_dropdown_menu::new();
    let base = kui_ui::eid_hash(menu.id_str);
    let trigger = kui_ui::eid_child(base,"trigger");
    let panel = kui_ui::eid_child(base,"panel");
    assert(long_frame(menu,ui,dl) < 0);
    let w = ui.bounds_of(trigger).size.width;
    menu.set_label("Quick");
    menu.focus(ui);
    kui_ui::press_key(ui,"Up");
    assert(long_frame(menu,ui,dl) < 0 && menu.active_row == 7);
    kui_ui::advance_test_clock(0.05);
    assert(long_frame(menu,ui,dl) < 0 && ui.bounds_of(trigger).size.width < w);
    let f,_ = menu.core.appear.value(false);
    assert(f > 0.0 && f < 1.0);
    kui_ui::advance_test_clock(0.6);
    assert(long_frame(menu,ui,dl) < 0);
    let last = ui.bounds_of(kui_ui::eid_child(panel,"H"));
    assert(last.origin.y > 130.0 && last.bottom() <= 212.0);
    kui_ui::press_key(ui,"Down");
    assert(long_frame(menu,ui,dl) < 0 && menu.active_row == 1);
    kui_ui::press_key(ui,"End");
    assert(long_frame(menu,ui,dl) < 0 && menu.active_row == 7);
    assert(long_frame(menu,ui,dl,3) < 0 && menu.active_row == 1);
    kui_ui::press_key(ui,"Space");
    assert(long_frame(menu,ui,dl,3) == 1 && !menu.is_open());
    kui_ui::set_test_clock(false);
}
