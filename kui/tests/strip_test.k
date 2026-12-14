import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.primitives.strip;
import kui.components.split_button;
import kui.components.button_group;
import kui.components.expanding_button_group;
import kui.components.floating_button_group;

fn init_strip(ui: kui_ui::Ui&, motion: bool = false) {
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = !motion;
    kui::init(ui);
    ui.chinese = false;
    ui.reduced_motion = !motion;
    kui_ui::set_test_clock(true,20.0);
}

fn draw_strip(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, group: i64, w: f32 = 390.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,520.0);
    let el = if group == 0 { kui_split_button::demo(ui) }
        else if group == 1 { kui_button_group::demo(ui) }
        else if group == 2 { kui_floating_button_group::demo(ui) }
        else { kui_expanding_button_group::demo(ui) };
    let root = kui_ui::div(ui).w(w).h(520.0).flex_col().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_strip_split_menu_focus_and_reset() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    init_strip(ui);
    let base = kui_ui::eid_hash("publishing");
    let more = kui_ui::eid_child(base,"options");
    let main_id = kui_ui::eid_child(base,"publish");
    let first = kui_ui::eid_child(more,"notify");
    let last = kui_ui::eid_child(more,"delete");
    draw_strip(ui,dl,0);
    let b = ui.bounds_of(base);
    assert(b.size.height == 46.0 && b.size.width > 141.0 && b.size.width < 145.0);
    assert(kui_ui::click_eid(ui,more));
    draw_strip(ui,dl,0);
    assert(ui.is_focused(first) && !ui.focus_visible);
    assert(ui.bounds_of(base).origin.y == b.origin.y);
    kui_ui::press_key(ui,"Up");
    draw_strip(ui,dl,0);
    assert(ui.is_focus_visible(last));
    kui_ui::press_key(ui,"Escape");
    draw_strip(ui,dl,0);
    assert(ui.is_focus_visible(more) && !kui_ui::drawlist_has_text(dl,"Delete draft"));
    kui_ui::press_key(ui,"Down");
    draw_strip(ui,dl,0);
    assert(ui.is_focus_visible(first));
    kui_ui::press_key(ui,"Down");
    draw_strip(ui,dl,0);
    kui_ui::press_key(ui,"Return");
    draw_strip(ui,dl,0);
    assert(ui.is_focus_visible(more) && kui_ui::drawlist_has_text(dl,"Draft saved"));
    assert(ui.bounds_of(base).size.width > b.size.width);
    kui_ui::advance_test_clock(1.75);
    assert(kui_ui::click_eid(ui,main_id));
    draw_strip(ui,dl,0);
    kui_ui::advance_test_clock(0.08);
    draw_strip(ui,dl,0);
    assert(kui_ui::drawlist_has_text(dl,"Published"));
    kui_ui::advance_test_clock(1.73);
    draw_strip(ui,dl,0);
    assert(!kui_ui::drawlist_has_text(dl,"Published") && ui.bounds_of(base).size.width == b.size.width);
    kui_ui::set_test_clock(false);
}

fn test_strip_attached_menu_tab_and_overlaid_controls() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    init_strip(ui);
    let base = kui_ui::eid_hash("group-0");
    let more = kui_ui::eid_child(base,"more");
    let pin = kui_ui::eid_child(more,"pin");
    let mark = kui_ui::eid_child(more,"final");
    let zoom = kui_ui::eid_hash("group-1");
    draw_strip(ui,dl,1);
    assert(ui.bounds_of(base).size.height == 44.0 && ui.bounds_of(zoom).size.height == 36.0);
    assert(kui_ui::click_eid(ui,more));
    draw_strip(ui,dl,1);
    assert(ui.is_focused(pin));
    kui_ui::press_key(ui,"Up");
    draw_strip(ui,dl,1);
    assert(ui.is_focus_visible(mark));
    kui_ui::press_key(ui,"Tab",true);
    draw_strip(ui,dl,1);
    assert(ui.is_focus_visible(kui_ui::eid_child(base,"archive")));
    kui_ui::press_key(ui,"End");
    draw_strip(ui,dl,1);
    assert(ui.is_focus_visible(more));
    kui_ui::press_key(ui,"Down");
    draw_strip(ui,dl,1);
    kui_ui::press_key(ui,"Tab");
    draw_strip(ui,dl,1);
    assert(ui.is_focus_visible(kui_ui::eid_child(zoom,"zoom-out")));
    assert(kui_ui::click_eid(ui,more));
    draw_strip(ui,dl,1);
    assert(kui_ui::click_eid(ui,mark));
    draw_strip(ui,dl,1);
    assert(!kui_ui::drawlist_has_text(dl,"Delete copy") && kui_ui::drawlist_has_text(dl,"100%"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(zoom,"zoom-in")));
    draw_strip(ui,dl,1);
    assert(kui_ui::drawlist_has_text(dl,"110%"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(zoom,"zoom")));
    draw_strip(ui,dl,1);
    assert(kui_ui::drawlist_has_text(dl,"100%"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"duplicate")));
    draw_strip(ui,dl,1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"share")));
    draw_strip(ui,dl,1);
    assert(kui::clipboard_read(ui) == "https://example.com/launch");
    assert(kui_ui::drawlist_has_text(dl,"Copied") && kui_ui::drawlist_has_text(dl,"Duplicated"));
    kui_ui::set_test_clock(false);
}

fn test_strip_tray_tooltip_and_toggle() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    init_strip(ui);
    let tray = kui_ui::eid_hash("tray-0");
    let tools = kui_ui::eid_hash("tray-1");
    let lock = kui_ui::eid_child(tools,"lock");
    let undo = kui_ui::eid_child(tray,"undo");
    draw_strip(ui,dl,2);
    assert(ui.bounds_of(tools).size.height == 215.0 && ui.bounds_of(tools).size.width == 46.0);
    assert(kui_ui::hover_eid(ui,undo));
    draw_strip(ui,dl,2);
    kui_ui::advance_test_clock(0.249);
    draw_strip(ui,dl,2);
    assert(!kui_ui::drawlist_has_text(dl,"Undo"));
    kui_ui::advance_test_clock(0.002);
    draw_strip(ui,dl,2);
    assert(kui_ui::drawlist_has_text(dl,"Undo"));
    assert(kui_ui::click_eid(ui,undo));
    draw_strip(ui,dl,2);
    draw_strip(ui,dl,2);
    assert(ui.state_of(kui_ui::eid_hash("demo:floating-button-group")).bool_val);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(tray,"redo")));
    draw_strip(ui,dl,2);
    assert(!ui.state_of(kui_ui::eid_hash("demo:floating-button-group")).bool_val);
    ui.set_focus(kui_ui::eid_child(tools,"zoom-out"),true);
    kui_ui::press_key(ui,"Down");
    draw_strip(ui,dl,2);
    assert(ui.is_focus_visible(lock));
    kui_ui::press_key(ui,"Space");
    draw_strip(ui,dl,2);
    assert(ui.state_of(kui_ui::eid_child(lock,"toggle")).bool_val);
    kui_ui::set_test_clock(false);
}

fn test_strip_expansion_spring_confirmation_and_copy_failure() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    init_strip(ui,true);
    let base = kui_ui::eid_hash("expand-0");
    let reply = kui_ui::eid_child(base,"reply");
    let forward = kui_ui::eid_child(base,"forward");
    draw_strip(ui,dl,3);
    let w = ui.bounds_of(reply).size.width;
    assert(w > 90.0 && ui.bounds_of(forward).size.width == 36.0);
    assert(kui_ui::hover_eid(ui,forward));
    draw_strip(ui,dl,3);
    kui_ui::advance_test_clock(0.09);
    draw_strip(ui,dl,3);
    assert(ui.bounds_of(reply).size.width > 36.0 && ui.bounds_of(reply).size.width < w);
    assert(ui.bounds_of(forward).size.width > 36.0);
    kui_ui::advance_test_clock(1.0);
    draw_strip(ui,dl,3);
    assert(kui_ui::click_eid(ui,forward));
    draw_strip(ui,dl,3);
    kui_ui::advance_test_clock(1.399);
    assert(kui_ui::hover_eid(ui,reply));
    draw_strip(ui,dl,3);
    assert(ui.state_of(base).int_val == 1 && kui_ui::drawlist_has_text(dl,"Forwarded"));
    kui_ui::advance_test_clock(0.002);
    assert(kui_ui::hover_eid(ui,kui_ui::eid_child(base,"archive")));
    draw_strip(ui,dl,3);
    assert(ui.state_of(base).int_val == 2);
    ui.clipboard_async = true;
    ui.reduced_motion = true;
    let copy_id = kui_ui::eid_child(kui_ui::eid_hash("expand-1"),"copy-link");
    assert(kui_ui::click_eid(ui,copy_id));
    draw_strip(ui,dl,3);
    assert(ui.clipboard_owner == copy_id && !kui_ui::drawlist_has_text(dl,"Copied"));
    ui.clipboard_result = -1;
    draw_strip(ui,dl,3);
    assert(kui_ui::drawlist_has_text(dl,"Failed"));
    kui_ui::set_test_clock(false);
}
