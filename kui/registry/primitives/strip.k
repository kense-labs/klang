// Shared segment input, measurement and drawing. Mirrors primitives/strip.rs.
// State is scoped to the strip and its stable item ids, independent of demo state.
namespace kui;

import std;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;
import .glyph;

enum StripLayout { Joined, Floating, Vertical, Expanding, Split }

struct StripOption {
    id: const u8[:],
    label: const u8[:],
    icon: Glyph = Glyph.Check,
    has_icon: bool = true,
    disabled: bool = false,
    danger: bool = false,
}

var strip_empty_options: StripOption[>..] = [];

struct StripChoice {
    id: const u8[:],
    label: const u8[:],
    icon: Glyph = Glyph.Check,
    has_icon: bool = true,
    active: bool = false,
    disabled: bool = false,
    icon_only: bool = false,
    divider: bool = false,
    toggle: bool = false,
    width: f32 = 0.0,
    reserve: const u8[:] = "",
    options: const StripOption[:] = strip_empty_options,
}

struct StripEvent {
    selected: i64 = 0,
    clicked: i64 = -1,
    option: i64 = -1,
    open: i64 = -1,
    tip: i64 = -1,
    pressed: i64 = -1,
    lit: bool = false,
    snap: bool = false,
}

fn strip_ack(ui: kui_ui::Ui&, id: u64, text: const u8[:], ok: bool = true) {
    let key = kui_ui::eid_child(id,"confirmation");
    ui.write_text_state(key,text);
    let st .= ui.state_of(key);
    st.bool_val = ok;
    st.clock.restart(false);
    ui.request_animation_frame();
}

fn strip_confirmed(ui: kui_ui::Ui&, id: u64, expanding: bool) -> bool {
    let age = ui.state_of(kui_ui::eid_child(id,"confirmation")).clock.age(false);
    let active = age < (if expanding { 1.4 } else { 1.8 });
    if active { ui.request_animation_frame(); }
    active
}

fn strip_seek(items: const StripChoice[:], from: i64, step: i64) -> i64 {
    var i = from;
    for _ in 0..items.len {
        i = (i + items.len + step) % items.len;
        if !items[i].disabled { return i; }
    }
    -1
}

fn strip_menu_seek(options: const StripOption[:], from: i64, step: i64) -> i64 {
    var i = from;
    for _ in 0..options.len {
        i = (i + options.len + step) % options.len;
        if !options[i].disabled { return i; }
    }
    -1
}

fn strip_leave_menu(ui: kui_ui::Ui&, trigger: u64, reverse: bool) {
    // The menu owns arrow navigation. Tab resumes at the trigger's neighbor.
    let n = ui.tab_stops.len;
    for i in 0..n {
        if ui.tab_stops[i] == trigger {
            ui.set_focus(ui.tab_stops[(i+n+(if reverse { -1 } else { 1 })) % n],true);
            return;
        }
    }
    ui.set_focus(trigger,true);
}

fn strip_input(ui: kui_ui::Ui&, base: u64, items: const StripChoice[:], layout: StripLayout) -> StripEvent {
    let expanding = layout == StripLayout.Expanding;
    let floating = layout == StripLayout.Floating || layout == StripLayout.Vertical;
    let menu = kui_ui::eid_child(base,"popup");
    let focus = kui_ui::eid_child(base,"focus");
    let pointer = kui_ui::eid_child(base,"pointer");
    let tooltip = kui_ui::eid_child(base,"tooltip");
    let was_lit = ui.state_of(base).bool_val;
    var s = StripEvent { selected: ui.state_of(base).int_val,
        open: ui.state_of(menu).int_val - 1, lit: was_lit || expanding, .. };
    if s.selected < 0 || s.selected >= items.len { s.selected = 0; }
    if s.open >= items.len || (s.open >= 0 && (items[s.open].options.len == 0 || items[s.open].disabled)) { s.open = -1; }
    let moved = ui.has_mouse_move() && (!ui.state_of(pointer).initialized
        || ui.state_of(pointer).float_val != ui.mouse_pos.x || ui.state_of(pointer).float_val2 != ui.mouse_pos.y);
    let inside = ui.bounds_of(base).contains(ui.mouse_pos);
    if moved {
        let pos .= ui.state_of(pointer);
        pos.initialized = inside;
        pos.float_val = ui.mouse_pos.x;
        pos.float_val2 = ui.mouse_pos.y;
    }
    var focused: i64 = -1;
    var hovered: i64 = -1;
    var confirmed: i64 = -1;
    var enter: i64 = -1;
    var key: u8[>..] = [];
    var shift = false;
    var down = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown { key = str(ui.event_key_name(ev)); shift = ev.shift; }
        if ev.kind == kui_ui::UiEventKind.MouseDown { down = true; }
    }
    for i in 0..items.len {
        let it = items[i];
        let id = kui_ui::eid_child(base,it.id);
        let hitbox = ui.bounds_of(id);
        if floating && it.icon_only && hitbox.contains(ui.mouse_pos) { hovered = i; }
        if it.disabled { continue; }
        if expanding && i == s.selected && strip_confirmed(ui,id,true) { confirmed = i; }
        if ui.is_focused(id) { focused = i; }
        if ui.control_pressed(id) { s.pressed = i; }
        if ui.was_clicked(id) {
            if it.options.len > 0 { enter = i; }
            else {
                s.clicked = i;
                if it.toggle {
                    let toggle = kui_ui::eid_child(id,"toggle");
                    let st .= ui.state_of(toggle);
                    st.bool_val = !st.bool_val;
                }
            }
        }
    }
    if moved && !inside {
        if expanding { s.selected = if confirmed >= 0 { confirmed } else { max(0,focused) }; }
        else { s.lit = false; }
    }
    if moved && inside && confirmed < 0 {
        for i in 0..items.len {
            let id = kui_ui::eid_child(base,items[i].id);
            if items[i].disabled || !ui.is_hovered(id) { continue; }
            let hitbox = ui.bounds_of(id);
            if expanding && i != s.selected &&
                (ui.mouse_pos.x < hitbox.left()+4.0 || ui.mouse_pos.x > hitbox.right()-4.0) { continue; }
            s.selected = i;
            s.lit = true;
        }
    }
    if s.open >= 0 {
        let owner = s.open;
        let it = items[owner];
        let id = kui_ui::eid_child(base,it.id);
        var j: i64 = -1;
        for n in 0..it.options.len {
            let op = it.options[n];
            let oid = kui_ui::eid_child(id,op.id);
            if !op.disabled && ui.was_clicked(oid) { s.clicked = owner; s.option = n; }
            if ui.is_focused(oid) { j = n; }
        }
        let outside = down && !ui.bounds_of(menu).contains(ui.mouse_pos) && !ui.bounds_of(id).contains(ui.mouse_pos);
        if key == "Tab" {
            strip_leave_menu(ui,id,shift);
            s.open = -1;
        } else if s.option >= 0 || key == "Escape" || enter == owner || outside {
            ui.set_focus(id,key.len > 0);
            focused = owner;
            s.open = -1;
            enter = -1;
        } else if j >= 0 && (key == "Up" || key == "Down") {
            let next = strip_menu_seek(it.options,j,if key == "Up" { -1 } else { 1 });
            if next >= 0 { ui.set_focus(kui_ui::eid_child(id,it.options[next].id),true); }
        }
    } else if focused >= 0 {
        var next: i64 = -1;
        if key == "Down" && items[focused].options.len > 0 { enter = focused; }
        else if key == "End" { next = strip_seek(items,0,-1); }
        else if key == "Home" { next = strip_seek(items,-1,1); }
        else if key == "Left" || key == "Up" { next = strip_seek(items,focused,-1); }
        else if key == "Right" || key == "Down" { next = strip_seek(items,focused,1); }
        if next >= 0 {
            ui.set_focus(kui_ui::eid_child(base,items[next].id),true);
            focused = next;
        }
    }
    if focused >= 0 && (focused+1 != ui.state_of(focus).int_val || key.len > 0) {
        s.selected = focused;
        s.lit = true;
    }
    if enter >= 0 {
        s.open = enter;
        let it = items[enter];
        let j = strip_menu_seek(it.options,-1,1);
        if j >= 0 {
            let id = kui_ui::eid_child(base,it.id);
            ui.set_focus(kui_ui::eid_child(id,it.options[j].id),key.len > 0);
            focused = -1;
        }
        ui.state_of(menu).clock.restart(false);
    }
    if s.pressed >= 0 || s.clicked >= 0 || s.open >= 0 {
        s.selected = if s.open >= 0 { s.open } else { max(s.pressed,s.clicked) };
        s.lit = true;
    }
    if floating {
        let tip .= ui.state_of(tooltip);
        if tip.int_val != hovered+1 { tip.int_val = hovered+1; tip.clock.restart(false); }
        if hovered >= 0 {
            if tip.clock.age(false) >= 0.25 { s.tip = hovered; }
            else { ui.request_animation_frame(); }
        } else if focused >= 0 && items[focused].icon_only { s.tip = focused; }
    }
    ui.state_of(focus).int_val = focused+1;
    ui.state_of(menu).int_val = s.open+1;
    ui.state_of(base).int_val = s.selected;
    ui.state_of(base).bool_val = s.lit;
    s.snap = s.lit && !was_lit;
    s
}

fn strip_pulse(ui: kui_ui::Ui&, id: u64, initial: f32, target: f32, rm: bool) -> f32 {
    let st .= ui.state_of(id);
    if !st.initialized { st.primary_slide = kui_ui::slide_snappy(initial); st.initialized = true; }
    st.primary_slide.set(target,rm);
    let value,moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    kui_ui::clamp01(value)
}

fn strip_width(it: StripChoice, label: const u8[:], layout: StripLayout, h: f32, ack: bool) -> f32 {
    if it.icon_only || it.label.len == 0 { return if it.width > 0.0 { it.width } else { h }; }
    if it.width > 0.0 && it.reserve.len == 0 { return it.width; }
    let expanding = layout == StripLayout.Expanding;
    let floating = layout == StripLayout.Floating || layout == StripLayout.Vertical;
    let fs: f32 = if h <= 30.0 { 12.0 } else { 14.0 };
    let edges: f32 = if expanding { if h <= 30.0 { 18.0 } else { 24.0 } }
        else if floating { if h <= 30.0 { 20.0 } else { 24.0 } }
        else if layout == StripLayout.Split { 32.0 } else if h <= 34.0 { 24.0 } else { 28.0 };
    let icon: f32 = if !it.has_icon && !ack { 0.0 } else if expanding && h <= 30.0 { 19.0 }
        else if floating { 22.0 } else if layout == StripLayout.Joined { 24.0 } else { 23.0 };
    max(h,edges+icon+max(label_advance(label,fs),label_advance(it.reserve,fs)))
}

struct StripCaption {
    key: u64,
    previous: u64,
    before: u8[..256],
    after: u8[..256],
}

fn strip_text(changes: StripCaption[>..]&, ui: kui_ui::Ui&, id: u64, label: const u8[:], fs: f32, ink: kgpui::Hsla,
              width: f32, reveal: f32, rm: bool) -> kui_ui::El {
    let key = kui_ui::eid_child(id,"caption");
    let previous = kui_ui::eid_child(id,"previous");
    let current = strip_read(ui,key);
    let changed = current != label && label.len <= 256;
    if changed {
        var after: u8[..256] = [];
        after.append(label);
        changes.push(StripCaption { key: key, previous: previous, before: current, after: after });
        if current.len > 0 { ui.state_of(key).clock.restart(rm); }
    }
    let old = if changed { current } else { strip_read(ui,previous) };
    let age,moving = ui.state_of(key).clock.time(0.4,rm);
    if moving { ui.request_animation_frame(); }
    matched_lettering(ui,old,label,fs,ink,width,if moving { age } else { 1.0 }).left(-4.0*(1.0-reveal)).opacity(kui_ui::ease(reveal))
}

fn strip_popup(ui: kui_ui::Ui&, base: u64, it: StripChoice, h: f32, rm: bool) -> kui_ui::El {
    let p = paint_get();
    let id = kui_ui::eid_child(base,"popup");
    let owner = kui_ui::eid_child(base,it.id);
    ui.tab_anchor = owner;
    let age,moving = ui.state_of(id).clock.time(0.35,rm);
    if moving { ui.request_animation_frame(); }
    var menu = kui_ui::div(ui).absolute().overlay().z_index(2).right(1.0).top(h+7.0)
        .id_u64(id).role(kgpui::Role.Menu).flex_col().flex_none().p(5.0).w(190.0)
        .rounded(surface_radius()).border_1().border_color(p.line).bg(p.panel).shadow_md()
        .opacity(kui_ui::ease(age/0.12));
    for j in 0..it.options.len {
        let op = it.options[j];
        let alpha = kui_ui::ease((age-0.016*j)/0.16);
        let ink = if op.danger { p.danger } else { p.ink };
        var row = face(ui,op.id,op.label,36.0,surface_radius(),Tone.Clear)
            .id_u64(kui_ui::eid_child(owner,op.id)).role(kgpui::Role.MenuItem).tab_index(-1)
            .justify_start().w_full().px_pad(10.0).top(3.0*(1.0-alpha)).text_color(ink)
            .opacity(if op.disabled { 0.4 } else { alpha });
        if op.disabled { row = row.disabled(true).tab_index(-1).cursor(kgpui::CursorStyle.Arrow); }
        else { row = row.hover_bg(p.hover); }
        if op.has_icon { row = row.child(glyph_icon(ui,op.icon,16.0,ink)); }
        menu = menu.child(row.child(kui_ui::text_el(ui,op.label).whitespace_nowrap().font_medium().text_size(14.0).text_color(ink)));
    }
    menu
}

struct StripCell {
    width: f32,
    wanted: f32,
    ack: bool,
    ok: bool,
}

fn strip_draw(ui: kui_ui::Ui&, base: u64, items: const StripChoice[:], layout: StripLayout,
              h: f32, primary: bool, s: StripEvent) -> kui_ui::El {
    let p = paint_get();
    let rm = disabled_motion() || ui.reduced_motion;
    let vertical = layout == StripLayout.Vertical;
    let floating = vertical || layout == StripLayout.Floating;
    let expanding = layout == StripLayout.Expanding;
    let separated = floating || expanding;
    let gutter: f32 = if floating && h <= 30.0 { 3.0 } else if separated { 4.0 } else { 0.0 };
    let gap: f32 = if floating { gutter } else if expanding { 2.0 } else { 0.0 };
    let fg = if primary { p.inverse } else { p.ink };
    let bg = if primary { p.bright } else if floating && h > 30.0 { p.tray } else { p.panel };
    let r = surface_radius();
    let visibility = strip_pulse(ui,kui_ui::eid_child(base,"lit"),if expanding { 1.0 } else { 0.0 },if s.lit { 1.0 } else { 0.0 },rm);
    let down = strip_pulse(ui,kui_ui::eid_child(base,"press"),0.0,if s.pressed >= 0 { 1.0 } else { 0.0 },rm);
    var changes: StripCaption[>..] = [];
    var cells: StripCell[>..] = [];
    var total: f32 = max(0,items.len-1)*gap;
    for i in 0..items.len {
        let it = items[i];
        let id = kui_ui::eid_child(base,it.id);
        let key = kui_ui::eid_child(id,"confirmation");
        let ack = strip_confirmed(ui,id,expanding);
        let caption = strip_read(ui,key);
        let wanted = strip_width(it,if ack { caption } else { it.label },layout,h,ack);
        let width = control_width(ui,id,if expanding && i != s.selected { h } else { wanted },0.0,rm);
        cells.push(StripCell { width: width, wanted: wanted, ack: ack, ok: ui.state_of(key).bool_val });
        total += width;
        if floating && it.divider { total += 9.0; }
    }
    let scale: f32 = if vertical { 1.0 } else { min(1.0,max(100.0,ui.viewport_w-18.0-2.0*gutter)/max(1.0,total)) };
    var bar = kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).relative().flex_none().flex_row().rounded(r).p(gutter).bg(bg);
    if !expanding { bar = bar.border_1().border_color(if primary { p.bright } else { p.line }); }
    var row = kui_ui::div(ui).flex_row().gap(gap).flex_none();
    if vertical { row = row.flex_col(); }
    var offset: f32 = 0.0;
    for i in 0..items.len {
        let it = items[i];
        let id = kui_ui::eid_child(base,it.id);
        let cell = cells[i];
        let wide = cell.width*scale;
        let ink = if it.disabled { p.faint.opacity(0.55) } else if floating || (expanding && i != s.selected) { p.secondary } else { fg };
        if floating && it.divider {
            let line = kui_ui::div(ui).bg(p.line);
            var sep = kui_ui::div(ui).flex_none().flex_row().justify_center().items_center();
            if vertical { sep = sep.w(h).h(5.0).child(line.w(h-12.0).h(1.0)); }
            else { sep = sep.h(h).w(5.0).child(line.h(h-12.0).w(1.0)); }
            row = row.child(sep);
            offset += 5.0+gap;
        }
        if i == s.selected && (visibility > 0.001 || s.lit) {
            let duration: f32 = if floating { 0.42 } else if layout == StripLayout.Joined { 0.26 } else { 0.0 };
            let immediate = rm || s.snap || duration == 0.0;
            let start = control_width(ui,kui_ui::eid_child(base,"start"),offset,duration,immediate);
            let length = control_width(ui,kui_ui::eid_child(base,"length"),if vertical { h } else { wide },duration,immediate);
            let w = if vertical { wide } else { length };
            let height = if vertical { length } else { h };
            let shrink: f32 = if floating { 0.06*(1.0-visibility)+0.035*down } else { 0.0 };
            let inset: f32 = if separated { 0.0 } else { 3.0 };
            let dx = w*shrink*0.5+inset;
            let dy = height*shrink*0.5+inset;
            let color = if primary { fg.opacity(0.09+0.06*down) } else { p.hover.blend(fg.opacity(0.05*down)) };
            bar = bar.child(kui_ui::div(ui).absolute().left(gutter+dx+(if vertical { 0.0 } else { start }))
                .top(gutter+dy+(if vertical { start } else { 0.0 })).w(max(0.0,w-2.0*dx)).h(max(0.0,height-2.0*dy))
                .rounded(r).bg(color.opacity(visibility)));
        }
        offset += (if vertical { h } else { wide })+gap;
        let reveal = if expanding { kui_ui::clamp01((wide-h)/max(1.0,cell.wanted-h)) } else { 1.0 };
        let shrink: f32 = if !floating && it.options.len == 0 && s.pressed == i {
            1.0-down*(if it.icon_only { 0.10 } else { 0.03 })
        } else { 1.0 };
        let caption = strip_read(ui,kui_ui::eid_child(id,"confirmation"));
        let label: const u8[:] = if cell.ack { caption } else { it.label };
        let fs: f32 = if h <= 30.0 || scale < 0.85 { 12.0 } else { 14.0 };
        let spacing: f32 = if scale < 0.94 { 3.0 } else if expanding && h <= 30.0 { 5.0 }
            else if floating { 6.0 } else { 7.0 };
        var item = face(ui,it.id,label,h,r,Tone.Clear).id_u64(id).w(wide).relative().gap(spacing)
            .overflow_hidden().text_color(ink).text_size(fs);
        if expanding { item = item.justify_start().pl(if h <= 30.0 { 7.0 } else { 10.0 }); }
        if it.disabled { item = item.tab_index(-1).disabled(true).cursor(kgpui::CursorStyle.Arrow); }
        if !separated && i > 0 {
            let hidden = s.lit && (s.selected == i || s.selected+1 == i);
            let edge = strip_pulse(ui,kui_ui::eid_child(id,"edge"),1.0,if hidden { 0.0 } else { 1.0 },rm);
            item = item.child(kui_ui::div(ui).absolute().left(0.0).top(h*0.28).h(h*0.44).w(1.0).bg(fg.opacity(0.15*edge)));
        }
        if it.toggle || it.active {
            let on = it.active != (it.toggle && ui.state_of(kui_ui::eid_child(id,"toggle")).bool_val);
            item = item.selected(on);
            if on { item = item.bg(p.hover).border_1().border_color(p.line); }
        }
        if it.options.len > 0 { item = item.expanded(s.open == i); }
        if expanding && cell.ack && cell.ok { item = item.bg(p.success.opacity(0.13)); }
        if it.has_icon || cell.ack {
            let mark = if cell.ack { if cell.ok { Glyph.Check } else { Glyph.Alert } }
                else if it.icon == Glyph.Down && s.open == i { Glyph.Up } else { it.icon };
            item = item.child(glyph_icon(ui,mark,(if h <= 30.0 { 14.0 } else { 16.0 })*shrink,
                if expanding && mark == Glyph.Check { p.success } else { ink }));
        }
        if !it.icon_only && label.len > 0 && reveal > 0.0 {
            let slot = max(1.0,label_advance(label,fs))*shrink;
            item = item.child(strip_text(changes,ui,id,label,fs*shrink,ink,slot,reveal,rm));
        }
        var wrap = kui_ui::div(ui).relative().flex_none().w(wide).h(h).child(item);
        if floating && s.tip == i && it.icon_only {
            let width = label_advance(it.label,12.0)+18.0;
            var tip = kui_ui::div(ui).absolute().overlay().z_index(1).flex_row().items_center().justify_center()
                .w(width).h(26.0).rounded(r).bg(p.bright)
                .child(kui_ui::text_el(ui,it.label).text_size(12.0).text_color(p.inverse).whitespace_nowrap());
            if vertical { tip = tip.left(wide+10.0).top(h*0.5-13.0); }
            else { tip = tip.left((wide-width)*0.5).top(-34.0); }
            wrap = wrap.child(tip);
        }
        row = row.child(wrap);
    }
    bar = bar.child(row);
    if s.open >= 0 { bar = bar.child(strip_popup(ui,base,items[s.open],h,rm)); }
    // Keep the input labels borrowed until the last menu row is built.
    for change in changes {
        ui.write_text_state(change.previous,change.before);
        ui.write_text_state(change.key,change.after);
    }
    bar
}

fn render_strip(ui: kui_ui::Ui&, strip_id: const u8[:], choices: const StripChoice[:],
                layout: StripLayout = StripLayout.Joined) -> kui_ui::El, i64 {
    let base = kui_ui::eid_hash(strip_id);
    let event = strip_input(ui,base,choices,layout);
    let h: f32 = if layout == StripLayout.Joined { 42.0 } else if layout == StripLayout.Split { 44.0 } else { 36.0 };
    return strip_draw(ui,base,choices,layout,h,layout == StripLayout.Split,event),event.clicked;
}
fn strip_read(ui: kui_ui::Ui&, id: u64) -> u8[..256] {
    var buf: u8[..256] = [];
    let st = ui.text_states.get(id);
    if st != null { buf.append(st); }
    buf
}
