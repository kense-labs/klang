// UserMenu — An account menu with identity header, destinations, live appearance
// segmented control, optional presence status, and asynchronous sign-out spinner.
// Source-to-source pure-K port of KUI registry/src/components/user_menu.rs
// and apps/story/src/family_story/collections.rs.

namespace kui_user_menu;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.menu;
import primitives.portraits;
import engine.text;
import foundation.init;
import kgpui;

enum Appearance {
    Light,
    Dark,
    System,
}

enum Presence {
    Available,
    Busy,
    Away,
}

enum AccountEventKind {
    None,
    Navigate,
    AppearanceChanged,
    PresenceChanged,
    SignOutStarted,
    SignedOut,
}

struct AccountEvent {
    kind: AccountEventKind = AccountEventKind.None,
    target_id: const u8[:] = "",
    appearance: Appearance = Appearance.System,
    presence: Presence = Presence.Available,
}

struct Account {
    name: const u8[:],
    email: const u8[:],
    plan: const u8[:] = "",
}

struct UserMenu {
    id_str: const u8[:],
    account: Account,
    core: kui::MenuCore = kui::MenuCore {},
    show_name: bool = false,
    panel_width: f32 = 280.0,
    align: kui::MenuAlign = kui::MenuAlign.End,
    compact: i64 = -1,
    theme_pref: Appearance = Appearance.System,
    has_presence: bool = false,
    status: Presence = Presence.Available,
    theme_slide: kui_ui::Slide = kui_ui::Slide {to:2.0,omega:20.14},
    status_slide: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    busy: bool = false,
    sign_out_shortcut: const u8[:] = "",
    spin: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    avatar: const u8[:] = "",
    viewbox: f32 = 24.0,
    portrait: i64 = -1,
}

fn appearance_to_i64(a: Appearance) -> i64 {
    match a {
        Light => 0,
        Dark => 1,
        System => 2,
    }
}

fn appearance_from_i64(v: i64) -> Appearance {
    if v == 0 { return Appearance.Light; }
    if v == 1 { return Appearance.Dark; }
    Appearance.System
}

fn presence_to_i64(pr: Presence) -> i64 {
    match pr {
        Available => 0,
        Busy => 1,
        Away => 2,
    }
}

fn presence_from_i64(v: i64) -> Presence {
    if v == 1 { return Presence.Busy; }
    if v == 2 { return Presence.Away; }
    Presence.Available
}

fn account_new(name: const u8[:], email: const u8[:], plan: const u8[:] = "") -> Account {
    Account { name: name, email: email, plan: plan }
}

fn new(id: const u8[:], acct: Account) -> UserMenu { UserMenu {id_str:id,account:acct} }
fn show_name(s: UserMenu) -> UserMenu { UserMenu {show_name:true,..s} }
fn with_align(s: UserMenu, align: kui::MenuAlign) -> UserMenu { UserMenu {align:align,..s} }
fn with_panel_width(s: UserMenu, width: f32) -> UserMenu { UserMenu {panel_width:max(192.0,width),..s} }
fn with_sign_out_shortcut(s: UserMenu, key: const u8[:]) -> UserMenu { UserMenu {sign_out_shortcut:key,..s} }
fn with_avatar(s: UserMenu, svg: const u8[:], viewbox: f32 = 24.0) -> UserMenu {
    UserMenu {avatar:svg,viewbox:max(1.0,viewbox),..s}
}
fn initially_open(s: UserMenu) -> UserMenu {
    UserMenu {core:kui::MenuCore {open:true,appear:kui_ui::slide_snappy(1.0)},..s}
}
fn with_presence(s: UserMenu, status: Presence) -> UserMenu {
    UserMenu {has_presence:true,status:status,status_slide:kui_ui::slide_snappy(presence_to_i64(status)),..s}
}
fn with_appearance(s: UserMenu, pref: Appearance) -> UserMenu {
    UserMenu {theme_pref:pref,theme_slide:kui_ui::slide_snappy(appearance_to_i64(pref)),..s}
}
fn appearance(s: const UserMenu&) -> Appearance { s.theme_pref }
fn set_appearance(s: UserMenu&, pref: Appearance, rm: bool = false) {
    if s.theme_pref == pref { return; }
    s.theme_pref = pref;
    s.theme_slide.set(appearance_to_i64(pref),rm || kui::disabled_motion());
}
fn set_compact(s: UserMenu&, compact: bool?) {
    s.compact = if compact == null { -1 } else if compact { 1 } else { 0 };
}
fn finish_sign_out(s: UserMenu&, ui: kui_ui::Ui&, ok: bool) {
    if !s.busy { return; }
    s.busy = false;
    s.spin.stop();
    if ok { s.core.menu_hide(ui,kui_ui::eid_child(kui_ui::eid_hash(s.id_str),"trigger"),ui.focus_visible); }
}
fn account_initials(name: const u8[:]) -> u8[..8] {
    var out: u8[..8] = [];
    var space = true;
    var n: i64 = 0;
    var i: i64 = 0;
    while i < name.len && n < 2 {
        let cp,end = kui_ui::utf8_next(name,i);
        let split = cp <= 32 || cp == 0x3000 || cp == 0xa0;
        if space && !split { out.append(name[i..end]); n += 1; }
        space = split;
        i = end;
    }
    out
}

fn render_avatar(um: const UserMenu&, ui: kui_ui::Ui&, side: f32) -> kui_ui::El {
    let p = kui::paint_get();
    let initials = account_initials(um.account.name);
    var av = kui_ui::div(ui)
        .relative()
        .size(side).flex_none()
        .rounded_full()
        .bg(p.ink)
        .flex_row().items_center().justify_center()
        .child(
            kui_ui::text_el(ui, initials)
                .text_size(side * 0.36).font_medium().text_color(p.panel).whitespace_nowrap()
        );

    if um.avatar.len > 0 {
        av = av.child(kui_ui::svg_el(ui,um.avatar,side,um.viewbox,p.ink).absolute().left(0.0).top(0.0).rounded_full().overflow_hidden());
    } else if um.portrait >= 0 {
        av = av.child(kui::collection_portrait(ui,um.portrait,side).absolute().left(0.0).top(0.0));
    }
    if um.has_presence {
        let dot_c = match um.status {
            Available => p.success,
            Busy => p.danger,
            Away => p.faint,
        };
        av = av.child(
            kui_ui::div(ui)
                .absolute().right(0.0).bottom(0.0)
                .size(10.0).rounded_full()
                .border_1().border_color(p.panel)
                .bg(dot_c)
        );
    }
    av
}

fn header(s: const UserMenu&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    var name = kui_ui::div(ui).w_full().flex_row().gap(6.0).items_center()
        .child(kui_ui::text_el(ui,s.account.name).text_size(14.0).line_height(22.0).text_color(p.ink).font_medium().truncate());
    if s.account.plan.len > 0 {
        name = name.child(kui_ui::div(ui).flex_none().rounded(kui::surface_radius()).bg(p.hover).px_pad(5.0)
            .child(kui_ui::text_el(ui,s.account.plan).text_size(10.0).line_height(16.0).text_color(p.ink).whitespace_nowrap()));
    }
    kui_ui::div(ui).h(62.0).flex_none().w_full().flex_row().gap(10.0).items_center().px_pad(9.0).border_b_1().border_color(p.line)
        .child(s.render_avatar(ui,38.0))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0).child(name)
            .child(kui_ui::text_el(ui,s.account.email).text_size(12.0).line_height(19.0).text_color(p.secondary).truncate()))
}

fn choice_id(base: u64, status: bool, i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base,if status { "status" } else { "theme" }),i)
}

fn tray(s: UserMenu&, ui: kui_ui::Ui&, base: u64, status: bool, compact: bool, rm: bool) -> kui_ui::El {
    let p = kui::paint_get();
    let w: f32 = if compact { 37.0 } else { 24.0 };
    let h: f32 = if compact { 33.0 } else { 22.0 };
    let current = if status { presence_to_i64(s.status) } else { appearance_to_i64(s.theme_pref) };
    let a,anim = s.status_slide.value(rm);
    let b,slide = s.theme_slide.value(rm);
    let pos = if status { a } else { b };
    let moving = anim || slide;
    if moving { ui.request_animation_frame(); }
    let icons: kui::Glyph[6] = [kui::Glyph.Check,kui::Glyph.Minus,kui::Glyph.Clock,kui::Glyph.Sun,kui::Glyph.Moon,kui::Glyph.Monitor];
    let labels: (const u8[:])[6] = [
        kui::tr(ui,"Available","在线"),kui::tr(ui,"Busy","忙碌"),kui::tr(ui,"Away","离开"),
        kui::tr(ui,"Light","浅色"),kui::tr(ui,"Dark","深色"),kui::tr(ui,"System","跟随系统"),
    ];
    let r = kui::surface_radius();
    var tray = kui_ui::div(ui).relative().w(w*3.0+4.0).h(h+4.0).flex_none().flex_row().items_center().p(2.0).rounded(r).bg(p.hover)
        .child(kui_ui::div(ui).absolute().left(2.0+pos*w).top(2.0).w(w).h(h).rounded(r).bg(p.panel).shadow_sm());
    for i in 0..3 {
        let index = if status { i } else { i+3 };
        tray = tray.child(kui_ui::div(ui).id_u64(choice_id(base,status,i)).role(kgpui::Role.MenuItemRadio)
            .aria_label(labels[index]).checked(i == current).disabled(!s.core.open).tab_index(-1).cursor_pointer()
            .w(w).h(h).flex_none().flex_row().items_center().justify_center().child(kui::glyph_icon(ui,icons[index],14.0,p.ink)));
    }
    tray
}

fn choose(s: UserMenu&, status: bool, idx: i64, rm: bool) -> AccountEvent {
    if status {
        if presence_to_i64(s.status) == idx { return AccountEvent {}; }
        s.status = presence_from_i64(idx);
        s.status_slide.set(idx,rm);
        return AccountEvent {kind:AccountEventKind.PresenceChanged,presence:s.status};
    }
    if appearance_to_i64(s.theme_pref) == idx { return AccountEvent {}; }
    s.set_appearance(appearance_from_i64(idx),rm);
    AccountEvent {kind:AccountEventKind.AppearanceChanged,appearance:s.theme_pref}
}

fn update(s: UserMenu&, ui: kui_ui::Ui&, base: u64, trigger: u64, items: kui::MenuItem[..64],
          links: i64, sheet: bool, rm: bool) -> AccountEvent {
    let row_h: f32 = if sheet { 46.0 } else { 32.0 };
    if s.core.row_h != row_h {
        s.core.row_h = row_h;
        if s.core.active >= 0 { s.core.menu_move(items,s.core.active,true,rm); }
    }
    if s.core.count == 0 { s.core.count = items.len; }
    if sheet { s.core.menu_pull(ui,base,trigger); }
    if s.core.open {
        for i in 0..3 {
            let status = s.has_presence && ui.was_clicked(choice_id(base,true,i));
            if status || ui.was_clicked(choice_id(base,false,i)) {
                ui.set_focus(kui_ui::eid_child(base,"panel"),false);
                return s.choose(status,i,rm);
            }
        }
    }
    let was_open = s.core.open;
    let selected = s.core.menu_input(ui,base,trigger,items,false,links);
    if selected >= 0 && selected < links {
        return AccountEvent {kind:AccountEventKind.Navigate,target_id:items[selected].id};
    }
    if !s.core.open || !was_open { return AccountEvent {}; }
    if selected == items.len-1 {
        if s.busy { return AccountEvent {}; }
        s.busy = true;
        s.spin.restart(false);
        return AccountEvent {kind:AccountEventKind.SignOutStarted};
    }
    let left = ui.key_pressed_named("Left");
    if selected >= links || left || ui.key_pressed_named("Right") {
        let row = if selected >= 0 { selected } else { s.core.active };
        if row >= links && row < items.len-1 {
            let status = row == links && s.has_presence;
            let idx = if status { presence_to_i64(s.status) } else { appearance_to_i64(s.theme_pref) };
            return s.choose(status,(idx+(if left { 2 } else { 1 }))%3,rm);
        }
    }
    AccountEvent {}
}

fn render(s: UserMenu&, ui: kui_ui::Ui&, links: const kui::MenuItem[:]) -> kui_ui::El, AccountEvent {
    let p = kui::paint_get();
    let base = kui_ui::eid_hash(s.id_str);
    let trigger = kui_ui::eid_child(base,"trigger");
    let sheet = if s.compact < 0 { ui.viewport_w < 640.0 } else { s.compact == 1 };
    let rm = ui.reduced_motion || kui::disabled_motion();
    var items: kui::MenuItem[..64] = [];
    let count = min(61,links.len);
    items.append(links[0..count]);
    if s.has_presence { items.push(kui::MenuItem {id:"presence",label:kui::tr(ui,"Status","状态"),has_icon:true,icon:kui::Glyph.User}); }
    items.push(kui::MenuItem {id:"appearance",label:kui::tr(ui,"Theme","主题"),separator_before:true,has_icon:true,icon:kui::Glyph.Sun});
    items.push(kui::MenuItem {id:"sign-out",label:kui::tr(ui,"Sign out","退出登录"),shortcut:s.sign_out_shortcut,
        separator_before:true,has_icon:true,icon:kui::Glyph.LogOut});
    let event = s.update(ui,base,trigger,items,count,sheet,rm);
    let name = str(kui::tr(ui,"Account menu","账户菜单"),", ",s.account.name);
    var button = kui_ui::div(ui).id_u64(trigger).role(kgpui::Role.Button).aria_label(name).tab_index(0)
        .focus_ring(p.focus).rounded(kui::surface_radius()).cursor_pointer().flex_row().items_center().justify_center()
        .h(40.0).flex_none().gap(7.0).child(s.render_avatar(ui,36.0));
    if s.show_name && !sheet {
        button = button.child(kui_ui::text_el(ui,s.account.name).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui::glyph_icon(ui,if s.core.open { kui::Glyph.Up } else { kui::Glyph.Down },13.0,p.secondary));
    }
    var parts = kui::MenuParts {width:s.panel_width,sheet:sheet};
    if s.core.open || s.core.appear.started {
        parts.header = s.header(ui).idx;
        for i in 0..count { parts.accessories.push(-1); }
        if s.has_presence { parts.accessories.push(s.tray(ui,base,true,sheet,rm).idx); }
        parts.accessories.push(s.tray(ui,base,false,sheet,rm).idx);
        if s.busy {
            if !rm { ui.request_animation_frame(); }
            let age = s.spin.age(rm);
            parts.accessories.push(kui::glyph_spinner(ui,14.0,age-floor(age),p.secondary).idx);
        }
    }
    let el = s.core.menu_popup(ui,base,trigger,name,items,button,s.align,false,parts);
    return el,event;
}

struct Preview {
    menu: UserMenu = UserMenu {id_str:"account-menu",account:Account {name:"Emma Collins",email:"emma@example.com",plan:"Pro"}},
    host: i64 = -1,
    note: i64 = 0,
}
var previews: Preview[24] = [Preview {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let preview .= previews[ui.preview_slot];
    let compact = if ui.account_compact < 0 { ui.viewport_w < 640.0 } else { ui.account_compact == 1 };
    if ui.begin_demo("account-menu:demo",true) {
        preview = Preview {};
        var control = new("account-menu",account_new("Emma Collins","emma@example.com","Pro")).show_name().with_align(kui::MenuAlign.Center).with_panel_width(248.0).with_sign_out_shortcut("⇧ ⌘ Q");
        control.portrait = 0;
        if !compact { control = control.initially_open(); }
        preview.host = ui.account_appearance;
        if preview.host >= 0 { control = control.with_appearance(appearance_from_i64(preview.host)); }
        preview.menu = control;
    }
    let um .= preview.menu;
    um.compact = ui.account_compact;
    if preview.host != ui.account_appearance {
        preview.host = ui.account_appearance;
        if preview.host >= 0 { um.set_appearance(appearance_from_i64(preview.host),ui.reduced_motion); }
    }
    if um.busy {
        if um.spin.age(false) >= 0.65 {
            um.finish_sign_out(ui,true);
            preview.note = 4;
        } else { ui.request_animation_frame(); }
    }
    let links: kui::MenuItem[3] = [
        kui::MenuItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), shortcut: "⌘ P", has_icon: true, icon: kui::Glyph.User },
        kui::MenuItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), shortcut: "⌘ ,", has_icon: true, icon: kui::Glyph.Settings },
        kui::MenuItem { id: "billing", label: kui::tr(ui, "Billing", "账单"), has_icon: true, icon: kui::Glyph.Card },
    ];

    let menu_el,ev = um.render(ui,links);
    if ev.kind == AccountEventKind.Navigate {
        preview.note = if ev.target_id == "profile" { 1 } else if ev.target_id == "billing" { 2 } else { 3 };
    } else if ev.kind == AccountEventKind.AppearanceChanged {
        ui.appearance_request = match ev.appearance { Dark => "dark", Light => "light", System => "system" };
        let dark = ev.appearance == Appearance.Dark || (ev.appearance == Appearance.System && ui.system_dark);
        kui::theme_global_mut().set_mode(if dark { kui::ThemeMode.Dark } else { kui::ThemeMode.Light });
        kui::sync_theme_to_ui(ui);
        ui.request_animation_frame();
    } else if ev.kind == AccountEventKind.SignOutStarted { ui.request_animation_frame(); }
    let note_idx = preview.note;
    let note_txt: const u8[:] = if note_idx == 1 {
        kui::tr(ui, "Opened profile", "已打开个人资料")
    } else if note_idx == 2 {
        kui::tr(ui, "Opened billing", "已打开账单")
    } else if note_idx == 3 {
        kui::tr(ui, "Opened settings", "已打开设置")
    } else if note_idx == 4 {
        kui::tr(ui, "Signed out", "已退出登录")
    } else {
        ""
    };

    kui_ui::div(ui)
        .h(if compact { 40.0 } else { 402.0 })
        .flex_col().items_center().justify_start().gap(10.0)
        .child(menu_el)
        .child(
            kui_ui::div(ui).role(kgpui::Role.Status)
                .child(kui_ui::text_el(ui, note_txt).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
        )
}
