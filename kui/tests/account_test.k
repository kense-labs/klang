import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.user_menu;

fn account_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,626.0);
    let el = kui_user_menu::demo(ui);
    let root = kui_ui::div(ui).flex_col().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_account_sign_out_waits_for_host() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    ui.reduced_motion = true; kui::theme_global_mut().reduced_motion = true;
    let base = kui_ui::eid_hash("account-menu");
    let panel = kui_ui::eid_child(base,"panel");
    account_frame(ui,dl);
    account_frame(ui,dl);
    let b = ui.bounds_of(panel);
    assert(abs(b.origin.x-256.0)<0.2 && abs(b.origin.y-160.0)<0.2 && b.size.width == 248.0);
    assert(kui_ui::click_eid(ui,kui_user_menu::choice_id(base,false,1)));
    account_frame(ui,dl);
    assert(ui.appearance_request == "dark" && ui.dark_mode && kui_ui::drawlist_has_text(dl,"Profile"));
    let signout = kui_ui::eid_child(panel,"sign-out");
    assert(kui_ui::click_eid(ui,signout));
    account_frame(ui,dl);
    kui_ui::advance_test_clock(0.649);
    assert(kui_ui::click_eid(ui,signout));
    account_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Profile") && !kui_ui::drawlist_has_text(dl,"Signed out"));
    kui_ui::advance_test_clock(0.002);
    account_frame(ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Profile") && kui_ui::drawlist_has_text(dl,"Signed out"));
    kui_ui::set_test_clock(false);
}

fn test_account_compact_drag_cancel_and_dismiss() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    let base = kui_ui::eid_hash("account-menu");
    let panel = kui_ui::eid_child(base,"panel");
    let trigger = kui_ui::eid_child(base,"trigger");
    let grip = kui_ui::eid_child(base,"grip");
    ui.account_compact = 1;
    account_frame(ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Profile"));
    assert(kui_ui::click_eid(ui,trigger));
    account_frame(ui,dl);
    let pos = ui.bounds_of(panel);
    assert(pos.size.width == 760.0 && pos.origin.y == 284.0);
    assert(!kui_ui::drawlist_has_text(dl,"⌘ P"));
    for i in 0..3 {
        let c = kui_ui::center(ui.bounds_of(grip));
        let dy: f32 = if i == 1 { 48.0 } else { 70.0 };
        ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:c.x,y:c.y,button:1,..},"");
        account_frame(ui,dl);
        ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:c.x,y:c.y+dy,..},"");
        account_frame(ui,dl);
        assert(abs(ui.bounds_of(panel).origin.y-pos.origin.y-dy)<0.2);
        ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:c.x,y:c.y+dy,button:1,cancelled:i==0,..},"");
        account_frame(ui,dl);
        assert(kui_ui::drawlist_has_text(dl,"Profile") == (i < 2));
    }
    assert(ui.is_focused(trigger));
}

fn custom_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, menu: kui_user_menu::UserMenu&) -> kui_user_menu::AccountEventKind {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(760.0,626.0);
    let opts: kui::MenuItem[1] = [kui::MenuItem {id:"docs",label:"Docs"}];
    let item,ev = menu.render(ui,opts);
    let kind = ev.kind;
    let root = kui_ui::div(ui).flex_col().items_center().child(item);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    kind
}

fn test_account_keyboard_presence_and_failed_sign_out() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,3.0);
    let acct = kui_user_menu::account_new("林 安","a@example.com");
    var menu = kui_user_menu::new("qa",acct).with_presence(kui_user_menu::Presence.Available).initially_open();
    menu.set_compact(false);
    let _ = custom_frame(ui,dl,menu);
    let _ = custom_frame(ui,dl,menu);
    assert(kui_ui::drawlist_has_text(dl,"林安"));
    kui_ui::press_key(ui,"Home");
    let _ = custom_frame(ui,dl,menu);
    kui_ui::press_key(ui,"Down");
    let _ = custom_frame(ui,dl,menu);
    kui_ui::press_key(ui,"Left");
    assert(custom_frame(ui,dl,menu) == kui_user_menu::AccountEventKind.PresenceChanged);
    assert(menu.status == kui_user_menu::Presence.Away && menu.core.open);
    kui_ui::advance_test_clock(0.06);
    let pos,moving = menu.status_slide.value(false);
    assert(moving && pos > 0.0 && pos < 2.0);
    kui_ui::press_key(ui,"Down");
    let _ = custom_frame(ui,dl,menu);
    kui_ui::press_key(ui,"Right");
    assert(custom_frame(ui,dl,menu) == kui_user_menu::AccountEventKind.AppearanceChanged);
    assert(menu.appearance() == kui_user_menu::Appearance.Light && menu.core.open);
    menu.set_appearance(kui_user_menu::Appearance.Dark);
    assert(custom_frame(ui,dl,menu) == kui_user_menu::AccountEventKind.None);
    kui_ui::press_key(ui,"End");
    let _ = custom_frame(ui,dl,menu);
    kui_ui::press_key(ui,"Return");
    assert(custom_frame(ui,dl,menu) == kui_user_menu::AccountEventKind.SignOutStarted);
    kui_ui::advance_test_clock(2.0);
    kui_ui::press_key(ui,"Return");
    assert(custom_frame(ui,dl,menu) == kui_user_menu::AccountEventKind.None && menu.busy);
    menu.finish_sign_out(ui,false);
    assert(!menu.busy && menu.core.open);
    kui_ui::press_key(ui,"Return");
    assert(custom_frame(ui,dl,menu) == kui_user_menu::AccountEventKind.SignOutStarted);
    menu.finish_sign_out(ui,true);
    assert(!menu.busy && !menu.core.open);
    kui_ui::set_test_clock(false);
}
