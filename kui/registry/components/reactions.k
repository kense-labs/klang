// Reactions — A reaction bar with rolling counts and a keyboard-operated picker.
// Source-to-source pure-K port of KUI `registry/src/components/reactions.rs` & `family_story/collections.rs`.

namespace kui_reactions;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.portraits;

struct ReactionOption {
    id: const u8[:],
    label: const u8[:],
    icon: kui::Glyph,
}

struct Reaction {
    id: const u8[:],
    count: i64,
    reacted: bool,
}

struct ReactionChanged {
    id: const u8[:] = "",
    has_change: bool = false,
    option_idx: i64 = -1,
    count: i64 = 0,
    reacted: bool = false,
}

struct Pill {
    count: i64 = 0, old: i64 = 0, mine: bool = false,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    show: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    kick: kui_ui::Slide = kui_ui::Slide {omega:20.14,to:1.0},
}

struct Reactions {
    id_str: const u8[:],
    options: ReactionOption[..16] = [],
    pills: Pill[16] = [Pill {};16],
    order: i64[..16] = [],
    active: i64 = 0, open: bool = false,
    slide: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    high: kui_ui::Slide = kui_ui::Slide {omega:20.14},
}

fn new(id: const u8[:], options: ReactionOption[..16], initial: Reaction[..16]) -> Reactions {
    var bar = Reactions {id_str:id};
    for opt in options {
        if bar.options.len == 16 { break; }
        var duplicate = false;
        for prev in bar.options { if prev.id == opt.id { duplicate = true; } }
        if !duplicate && opt.id.len > 0 { bar.options.push(opt); }
    }
    for v in initial {
        if v.count <= 0 { continue; }
        for i in 0..bar.options.len {
            if bar.options[i].id == v.id && bar.pills[i].count == 0 {
                let count = min(4294967295,v.count);
                bar.pills[i] = Pill {count:count,old:count,mine:v.reacted,show:kui_ui::slide_snappy(1.0)};
                bar.order.push(i);
            }
        }
    }
    bar
}

fn values(s: const Reactions&) -> Reaction[..16] {
    var result: Reaction[..16] = [];
    for i in s.order {
        let v = s.pills[i];
        if v.count > 0 { result.push(Reaction {id:s.options[i].id,count:v.count,reacted:v.mine}); }
    }
    result
}

fn popup(s: Reactions&, ui: kui_ui::Ui&, base: u64, open: bool, rm: bool) {
    s.open = open && s.options.len > 0;
    s.slide.set(if s.open { 1.0 } else { 0.0 },rm);
    if s.open { s.active = 0; s.high.reset(0.0); }
    ui.set_focus(kui_ui::eid_child(base,if s.open { "picker" } else { "add" }),ui.focus_visible);
}

fn toggle(s: Reactions&, ui: kui_ui::Ui&, base: u64, i: i64, rm: bool) -> ReactionChanged {
    let pill .= s.pills[i];
    pill.old = pill.count;
    pill.count = if pill.mine { max(0,pill.count-1) } else { min(4294967295,pill.count+1) };
    pill.mine = !pill.mine;
    pill.clock.restart(rm);
    let from,_ = pill.kick.value(rm);
    pill.kick.reset(min(1.7,from+0.28));
    pill.kick.set(1.0,rm);
    pill.show.set(if pill.count > 0 { 1.0 } else { 0.0 },rm);
    var found = false;
    for existing in s.order { if existing == i { found = true; } }
    if !found { s.order.push(i); }
    if pill.count == 0 && ui.is_focused(kui_ui::eid_index(kui_ui::eid_child(base,"pill"),i)) {
        ui.set_focus(kui_ui::eid_child(base,"add"),ui.focus_visible);
    }
    ReactionChanged {id:s.options[i].id,has_change:true,option_idx:i,count:pill.count,reacted:pill.mine}
}

fn update(s: Reactions&, ui: kui_ui::Ui&, base: u64, rm: bool) -> ReactionChanged {
    let add = kui_ui::eid_child(base,"add");
    let panel = kui_ui::eid_child(base,"picker");
    let n = s.options.len;
    let enter = ui.key_pressed_named("Return") || ui.key_pressed_named("Enter") || ui.key_pressed_named("Space") || ui.key_pressed_named(" ");
    if ui.was_clicked(add) || (!s.open && ui.is_focused(add) && enter) {
        s.popup(ui,base,!s.open,rm);
        return ReactionChanged {};
    }
    if s.open {
        var moved = false;
        var dismiss = ui.key_pressed_named("Escape") || ui.key_pressed_named("Tab");
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown {
                let at = kui_ui::point(ev.x,ev.y);
                if !ui.bounds_of(add).contains(at) && !ui.bounds_of(panel).contains(at) { dismiss = true; }
            }
            if ev.kind == kui_ui::UiEventKind.MouseMove { moved = true; }
        }
        if dismiss { s.popup(ui,base,false,rm); return ReactionChanged {}; }
        for i in 0..n {
            let pick = kui_ui::eid_index(kui_ui::eid_child(base,"pick"),i);
            if moved && ui.is_hovered(pick) { s.active = i; }
            if ui.was_clicked(pick) {
                let change = s.toggle(ui,base,i,rm);
                s.popup(ui,base,false,rm);
                return change;
            }
        }
        if enter {
            let change = s.toggle(ui,base,s.active,rm);
            s.popup(ui,base,false,rm);
            return change;
        }
        if ui.key_pressed_named("Left") || ui.key_pressed_named("Up") { s.active = (s.active+n-1)%n; }
        if ui.key_pressed_named("Right") || ui.key_pressed_named("Down") { s.active = (s.active+1)%n; }
        if ui.key_pressed_named("End") { s.active = n-1; }
        if ui.key_pressed_named("Home") { s.active = 0; }
        s.high.set(s.active,rm);
    } else {
        for i in s.order {
            let pill = kui_ui::eid_index(kui_ui::eid_child(base,"pill"),i);
            if ui.was_clicked(pill) || (ui.is_focused(pill) && enter) { return s.toggle(ui,base,i,rm); }
        }
    }
    ReactionChanged {}
}

fn render(s: Reactions&, ui: kui_ui::Ui&) -> kui_ui::El, ReactionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = ui.reduced_motion || kui::disabled_motion();
    let base = kui_ui::eid_hash(s.id_str);
    let add = kui_ui::eid_child(base,"add");
    let changed = s.update(ui,base,rm);
    var bar = kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).aria_label(kui::tr(ui,"Reactions","回应"))
        .relative().flex_row().flex_wrap().items_center().gap_y(6.0).w_full().flex_none();
    var retained: i64[..16] = [];
    for i in s.order {
        let v .= s.pills[i];
        let show,showing = v.show.value(rm);
        if v.count == 0 && show <= 0.008 { continue; }
        retained.push(i);
        let opt = s.options[i];
        let age,rolling = v.clock.time(0.20,rm);
        let kick,kicking = v.kick.value(rm);
        if showing || rolling || kicking { ui.request_animation_frame(); }
        let t = kui_ui::ease(age/0.20);
        let dir: f32 = if v.count >= v.old { 1.0 } else { -1.0 };
        let digits = max(8.0,kui::label_advance(str(v.count),13.0));
        let mine = if v.mine { kui::tr(ui,", including yours","，含你的回应") } else { "" };
        let fg = if v.mine { p.ink } else { p.secondary };
        var slot = kui_ui::div(ui).relative().w(digits+1.0).h(18.0).flex_none().overflow_hidden();
        if t < 1.0 {
            slot = slot.child(kui_ui::text_el(ui,str(v.old)).absolute().top(-dir*t*18.0).left(0.0)
                .text_size(13.0).line_height(18.0).text_color(fg).whitespace_nowrap().opacity(1.0-t));
        }
        slot = slot.child(kui_ui::text_el(ui,str(v.count)).absolute().top(dir*(1.0-t)*18.0).left(0.0)
            .text_size(13.0).line_height(18.0).text_color(fg).whitespace_nowrap().opacity(t));
        let glyph = kui_ui::div(ui).size(16.0).flex_none().relative()
            .child(kui::glyph_icon(ui,opt.icon,16.0*kick,fg).absolute().left(8.0*(1.0-kick)).top(8.0*(1.0-kick)));
        bar = bar.child(kui_ui::div(ui).id_u64(kui_ui::eid_index(kui_ui::eid_child(base,"pill"),i))
            .role(kgpui::Role.Button).aria_label(str(opt.label," · ",v.count,mine)).checked(v.mine)
            .tab_index(if v.count == 0 { -1 } else { 0 }).focus_ring(p.focus).cursor_pointer()
            .w((44.0+digits)*show).h(32.0).mr(6.0*show).flex_none().overflow_hidden().opacity(show)
            .rounded(r).border_1().border_color(if v.mine { p.faint } else { p.line })
            .bg(if v.mine { p.hover } else { p.panel }).hover_bg(p.hover)
            .flex_row().items_center().justify_center().gap(5.0).child(glyph).child(slot));
    }
    s.order = retained;
    let label = kui::tr(ui,"Add reaction","添加回应");
    bar = bar.child(kui_ui::div(ui).id_u64(add).role(kgpui::Role.Button).aria_label(label).expanded(s.open)
        .tab_index(0).cursor_pointer().focus_ring(p.focus).w(38.0).h(32.0).flex_none().rounded(r)
        .border_1().border_color(p.line).bg(p.panel).hover_bg(p.hover).flex_row().items_center().justify_center()
        .child(kui::glyph_icon(ui,if s.open { kui::Glyph.Close } else { kui::Glyph.SmilePlus },16.0,p.secondary)));
    let t,sliding = s.slide.value(rm);
    let high,moving = s.high.value(rm);
    if sliding || moving { ui.request_animation_frame(); }
    if s.open || t > 0.015 {
        let n = s.options.len;
        let gap: f32 = 2.0;
        let space = gap*(n-1);
        let side = kui_ui::clampf((ui.viewport_w-32.0-space)/max(1,n),16.0,40.0);
        let width = n*side+space+12.0;
        let a = ui.bounds_of(add);
        let origin = ui.bounds_of(base).origin;
        let x = kui_ui::clampf(a.origin.x+19.0-width*0.5,6.0,max(6.0,ui.viewport_w-width-6.0));
        let y = if a.origin.y > 85.0 { a.origin.y-76.0 } else { a.bottom()+8.0 };
        var tray = kui_ui::div(ui).relative().flex_row().items_center().gap(gap).p(5.0).h(50.0).flex_none()
            .child(kui_ui::div(ui).absolute().left(5.0+high*(side+gap)).top(5.0).w(side).h(40.0).bg(p.hover).rounded(r));
        for i in 0..n {
            let mine = s.pills[i].mine;
            let opt = s.options[i];
            var button = kui_ui::div(ui).id_u64(kui_ui::eid_index(kui_ui::eid_child(base,"pick"),i))
                .role(kgpui::Role.Button).aria_label(opt.label).checked(mine).tab_index(-1).disabled(!s.open)
                .w(side).h(40.0).flex_none().flex_row().items_center().justify_center().cursor_pointer();
            if mine { button = button.rounded(r).bg(p.ink.opacity(0.10)).border_1().border_color(p.ink.opacity(0.45)); }
            tray = tray.child(button.child(kui::glyph_icon(ui,opt.icon,20.0,if mine || i == s.active { p.ink } else { p.secondary })));
        }
        var caption = kui_ui::div(ui).pb(5.0).flex_row().items_center().gap(4.0);
        if s.pills[s.active].mine { caption = caption.child(kui::glyph_icon(ui,kui::Glyph.Check,12.0,p.secondary)); }
        caption = caption.child(kui_ui::text_el(ui,s.options[s.active].label).text_size(11.0).line_height(17.0).text_color(p.secondary));
        bar = bar.child(kui_ui::div(ui).absolute().overlay().left(x-origin.x).top(y-origin.y+5.0*(1.0-t))
            .id_u64(kui_ui::eid_child(base,"picker")).role(kgpui::Role.Toolbar).aria_label(label).tab_index(-1)
            .w(width).h(74.0).opacity(t).rounded(r).bg(p.panel).shadow_lg().border_1().border_color(p.line)
            .flex_col().items_center().child(tray).child(caption));
    }
    return bar,changed;
}

var previews: Reactions[24] = [Reactions {id_str:"release-reactions"};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();

    let opts: ReactionOption[..16] = [
        ReactionOption { id: "like", label: kui::tr(ui, "Like", "赞"), icon: kui::Glyph.Like },
        ReactionOption { id: "love", label: kui::tr(ui, "Love", "喜欢"), icon: kui::Glyph.Heart },
        ReactionOption { id: "celebrate", label: kui::tr(ui, "Celebrate", "庆祝"), icon: kui::Glyph.Celebrate },
        ReactionOption { id: "insight", label: kui::tr(ui, "Insightful", "有启发"), icon: kui::Glyph.Bulb },
        ReactionOption { id: "curious", label: kui::tr(ui, "Curious", "好奇"), icon: kui::Glyph.Curious },
        ReactionOption { id: "ship", label: kui::tr(ui, "Ship it", "发布吧"), icon: kui::Glyph.Rocket },
    ];

    let votes .= previews[ui.preview_slot];
    if ui.begin_demo("release-reactions:demo",true) {
        let initial: Reaction[..16] = [
            Reaction {id:"celebrate",count:12,reacted:false},
            Reaction {id:"like",count:9,reacted:false},
            Reaction {id:"insight",count:4,reacted:true},
            Reaction {id:"curious",count:1,reacted:false},
        ];
        votes = new("release-reactions",opts,initial);
    }
    let bar,_ = votes.render(ui);
    var total: i64 = 0;
    var mine_names: u8[>..] = [];
    var mine_n: i64 = 0;
    for i in votes.order {
        total += votes.pills[i].count;
        if votes.pills[i].mine && votes.pills[i].count > 0 {
            if mine_n > 0 { mine_names.append("、"); }
            mine_names.append(opts[i].label);
            mine_n += 1;
        }
    }
    var summary: u8[>..] = [];
    format(summary, total, " ", kui::tr(ui, "reactions", "个回应"));
    if mine_n > 0 {
        summary.append(kui::tr(ui, " · You reacted with ", " · 你的回应："));
        summary.append(mine_names);
    }

    let card_w: f32 = min(438.0, max(1.0, ui.viewport_w - 32.0));
    let card = kui_ui::div(ui).relative().top(-14.0)
        .w(card_w)
        .max_w(438.0)
        .p(22.0)
        .flex_col()
        .gap(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::collection_portrait(ui,3,36.0))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .flex_1()
                        .min_w(0.0)
                        .child(kui_ui::text_el(ui, "Sofia Ramirez").text_size(14.0).line_height(23.0).font_medium().text_color(p.ink))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Released Atlas 2.4 · Tue 16 Sep", "发布了 Atlas 2.4 · 9 月 16 日"))
                                .text_size(12.0).line_height(20.0)
                                .text_color(p.secondary)
                        )
                )
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Offline drafts are here", "现在可以离线保存草稿了"))
                .text_size(17.0).line_height(27.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::paragraph_el(
                ui,
                kui::tr(
                    ui,
                    "Keep editing during a flight or train ride. Your draft syncs when you reconnect. If a teammate changes the same field, you can compare both versions before choosing what to keep.",
                    "在飞机或列车上编辑的草稿，会在恢复网络时自动同步。如果两个人修改了同一个字段，两个版本会并排显示，方便对照。",
                ),card_w-46.0,14.0,20.0,p.secondary
            )
        )
        .child(bar);

    card.child(
        kui_ui::text_el(ui, summary)
            .text_size(13.0).line_height(21.0)
            .text_color(p.secondary)
    )
}
