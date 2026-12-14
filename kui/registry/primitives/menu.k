// Dropdown, context, and command menu primitive with keyboard navigation & shortcuts.
// Exact 1:1 port of KUI registry/src/primitives/menu.rs.

namespace kui;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.text;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;
import .glyph;

enum MenuAlign {
    Start,
    Center,
    End,
}

struct MenuItem {
    id: const u8[:],
    label: const u8[:],
    detail: const u8[:] = "",
    checkable: bool = false,
    checked: bool = false,
    shortcut: const u8[:] = "",
    danger: bool = false,
    disabled: bool = false,
    separator_before: bool = false,
    has_icon: bool = false,
    icon: Glyph = Glyph.More,
}

// Render an interactive menu surface. Returns (El, selected_index or -1).
fn render_menu_list(
    ui: kui_ui::Ui&,
    menu_id: const u8[:],
    items: const MenuItem[:],
    min_width: f32 = 200.0,
) -> kui_ui::El, i64 {
    let p = paint_get();
    let r = surface_radius();
    let base = kui_ui::eid_hash(menu_id);
    var picked: i64 = -1;

    var box = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Menu)
        .flex_col()
        .gap(2.0)
        .p(4.0)
        .w(min_width)
        .min_w(min_width)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_md();

    for i in 0..items.len {
        let item = items[i];
        if item.separator_before && i > 0 {
            box = box.child(kui_ui::div(ui).w_full().h(1.0).my(3.0).bg(p.line));
        }
        let item_eid = kui_ui::eid_child(base, item.id);
        if !item.disabled && ui.was_clicked(item_eid) {
            picked = i;
        }
        let fg = if item.disabled { p.faint } else if item.danger { p.danger } else { p.ink };
        let row = kui_ui::div(ui)
            .id_u64(item_eid)
            .role(kgpui::Role.MenuItem)
            .aria_label(item.label)
            .tab_index(if item.disabled { -1 } else { 0 })
            .disabled(item.disabled)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(12.0)
            .h(34.0)
            .px_pad(10.0)
            .rounded(max(4.0, r - 2.0))
            .when(!item.disabled) { it.hover_bg(p.hover).cursor_pointer() }
            .focus_ring(p.focus)
            .child(
                kui_ui::div(ui)
                    .flex_row().items_center().gap(8.0)
                    .when(item.has_icon) { it.child(glyph_icon(ui, item.icon, 14.0, fg)) }
                    .child(kui_ui::text_el(ui, item.label).text_size(13.0).font_medium().text_color(fg).whitespace_nowrap())
            )
            .when(item.shortcut.len > 0) {
                it.child(kui_ui::text_el(ui, item.shortcut).text_size(11.0).font_mono().text_color(p.faint).whitespace_nowrap())
            };
        box = box.child(row);
    }
    return box, picked;
}

fn my(e: kui_ui::El, v: f32) -> kui_ui::El { e.mt(v).mb(v) }

// One controller per anchor. The panel owns arrow navigation, but does not
// add its individual items to the document Tab order.
struct MenuParts {
    width: f32 = 0.0,
    header: i32 = -1,
    accessories: i32[..64] = [],
    sheet: bool = false,
}

struct MenuCore {
    row_h: f32 = 36.0,
    sheet_drag: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    grip_y: f32 = 0.0,
    pulling: bool = false,
    open: bool = false,
    active: i64 = -1,
    context_point: bool = false,
    x: f32 = 0.0,
    y: f32 = 0.0,
    vw: f32 = 0.0,
    vh: f32 = 0.0,
    count: i64 = 0,
    appear: kui_ui::Slide = kui_ui::Slide { omega:20.14 },
    highlight: kui_ui::Slide = kui_ui::Slide { omega:20.14 },
    rows: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    reveal: bool = false,
}

fn menu_seek(items: const MenuItem[:], start: i64, dir: i64, search: const u8[:] = "") -> i64 {
    for k in 0..items.len {
        let idx = (start + dir*(k+1) + items.len*2) % items.len;
        if items[idx].disabled { continue; }
        if search.len > 0 {
            let label = items[idx].label;
            if label.len < search.len { continue; }
            if search.len == 1 {
                var a = search[0];
                var b = label[0];
                if a >= 'A' && a <= 'Z' { a += 32; }
                if b >= 'A' && b <= 'Z' { b += 32; }
                if a != b { continue; }
            } else if label[0..search.len] != search { continue; }
        }
        return idx;
    }
    -1
}

fn menu_top(items: const MenuItem[:], idx: i64, row_h: f32) -> f32 {
    var y: f32 = idx * row_h;
    for j in 0..min(items.len,idx+1) { if items[j].separator_before { y += 9.0; } }
    y
}

fn menu_move(m: MenuCore&, items: const MenuItem[:], idx: i64, keyboard: bool, rm: bool) {
    if idx < 0 || idx >= items.len || items[idx].disabled { return; }
    let y = menu_top(items,idx,m.row_h);
    if keyboard || m.active < 0 { m.highlight.reset(y); }
    else { m.highlight.set(y,rm); }
    m.active = idx;
    m.reveal = keyboard;
}

fn menu_hide(m: MenuCore&, ui: kui_ui::Ui&, trigger: u64, keyboard: bool, restore: bool = true) {
    if !m.open { return; }
    m.open = false;
    m.appear.duration(0.0,0.13,disabled_motion() || ui.reduced_motion);
    if restore { ui.set_focus(trigger,keyboard); }
}

fn menu_input(m: MenuCore&, ui: kui_ui::Ui&, base: u64, trigger: u64, items: const MenuItem[:], context: bool = false, keep_from: i64 = -1) -> i64 {
    let panel = kui_ui::eid_child(base,"panel");
    let rm = ui.reduced_motion || disabled_motion();
    let right = context && ui.was_right_clicked(trigger);
    let focused = ui.is_focused(trigger);
    let up = ui.key_pressed_named("Up");
    let accept = ui.key_pressed_named("Space") || ui.key_pressed_named("Return") || ui.key_pressed_named("Enter") || ui.key_pressed_named(" ");
    var f10 = false;
    var moved = false;
    var shift = false;
    var outside = false;
    for e in ui.events {
        if e.kind == kui_ui::UiEventKind.MouseMove { moved = true; }
        if e.kind == kui_ui::UiEventKind.MouseDown {
            let pt = kui_ui::point(e.x,e.y);
            if !ui.bounds_of(trigger).contains(pt) && !ui.bounds_of(panel).contains(pt) { outside = true; }
        }
        if e.kind == kui_ui::UiEventKind.KeyDown {
            shift = e.shift;
            if shift && ui.event_key_name(e) == "F10" { f10 = true; }
        }
    }
    let starts = focused && (up || ui.key_pressed_named("Down") || accept || (context && (f10 || ui.key_pressed_named("ContextMenu"))));
    if context && m.open && (ui.viewport_w != m.vw || ui.viewport_h != m.vh) { m.menu_hide(ui,trigger,false); return -1; }
    if right || (!m.open && (starts || ui.was_clicked(trigger))) {
        m.open = true;
        m.pulling = false;
        m.sheet_drag.reset(0.0);
        m.context_point = right;
        m.x = ui.mouse_pos.x; m.y = ui.mouse_pos.y;
        m.vw = ui.viewport_w; m.vh = ui.viewport_h;
        m.count = items.len;
        m.active = -1;
        m.appear.set(1.0,rm);
        m.rows.restart(rm);
        ui.state_of(panel).scroll_y = 0.0;
        if starts { m.menu_move(items,menu_seek(items,if up { 0 } else { -1 },if up { -1 } else { 1 }),true,rm); }
        ui.set_focus(panel,starts);
        ui.tab_anchor = trigger;
        return -1;
    }
    if !m.open { return -1; }
    if outside { m.menu_hide(ui,trigger,false,false); return -1; }
    if ui.key_pressed_named("Tab") {
        m.menu_hide(ui,trigger,true,false);
        let count = ui.tab_stops.len;
        if ui.focused_eid != 0 {
            for i in 0..count {
                if ui.tab_stops[i] == trigger {
                    ui.set_focus(ui.tab_stops[(i+count+(if shift { -1 } else { 1 }))%count],true);
                    break;
                }
            }
        }
        return -1;
    }
    if ui.key_pressed_named("Escape") || (!accept && ui.was_clicked(trigger)) {
        m.menu_hide(ui,trigger,ui.key_pressed_named("Escape"));
        return -1;
    }
    if m.count != items.len || m.active >= items.len || (m.active >= 0 && items[m.active].disabled) {
        m.count = items.len;
        m.active = -1;
        m.menu_move(items,menu_seek(items,-1,1),true,rm);
    }
    var selected: i64 = -1;
    for j in 0..items.len {
        if items[j].disabled { continue; }
        let row = kui_ui::eid_child(panel,items[j].id);
        if ui.was_clicked(row) { selected = j; break; }
        if moved && ui.is_hovered(row) && m.active != j { m.menu_move(items,j,false,rm); }
    }
    if accept { selected = if m.active >= 0 { m.active } else { menu_seek(items,-1,1) }; }
    if selected >= 0 {
        if keep_from < 0 || selected < keep_from { m.menu_hide(ui,trigger,accept); }
        else { ui.set_focus(panel,accept); }
        return selected;
    }
    for e in ui.events {
        if e.kind != kui_ui::UiEventKind.KeyDown && e.kind != kui_ui::UiEventKind.TextInput { continue; }
        let key = ui.event_key_name(e);
        var next: i64 = -1;
        if key == "Home" { next = menu_seek(items,-1,1); }
        else if key == "End" { next = menu_seek(items,0,-1); }
        else if key == "Down" { next = menu_seek(items,m.active,1); }
        else if key == "Up" { next = menu_seek(items,max(m.active,0),-1); }
        else if key.len > 0 && !e.ctrl && !e.meta && !e.alt {
            let _,end = kui_ui::utf8_next(key,0);
            if end == key.len { next = menu_seek(items,m.active,1,key); }
        }
        if next >= 0 { m.menu_move(items,next,true,rm); ui.set_focus(panel,true); }
    }
    ui.tab_anchor = trigger;
    -1
}

fn menu_pull(m: MenuCore&, ui: kui_ui::Ui&, base: u64, trigger: u64) {
    if !m.open { return; }
    let rm = ui.reduced_motion || disabled_motion();
    let grip = kui_ui::eid_child(base,"grip");
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 && ui.is_pressed(grip) {
            m.pulling = true;
            m.grip_y = ev.y;
        } else if m.pulling && (ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled) {
            m.pulling = false;
            if !ev.cancelled && ev.y-m.grip_y > 48.0 { m.menu_hide(ui,trigger,false); }
            else { m.sheet_drag.set(0.0,rm); }
        } else if m.pulling && ev.kind == kui_ui::UiEventKind.MouseMove {
            m.sheet_drag.reset(max(0.0,ev.y-m.grip_y));
        }
    }
}

fn menu_popup(m: MenuCore&, ui: kui_ui::Ui&, base: u64, trigger: u64, label: const u8[:],
              items: const MenuItem[:], anchor: kui_ui::El, align: MenuAlign, context: bool = false, parts: MenuParts = MenuParts {}) -> kui_ui::El {
    let rm = ui.reduced_motion || disabled_motion();
    let p = paint_get();
    let r = surface_radius();
    let opacity,sliding = m.appear.value(rm);
    if sliding { ui.request_animation_frame(); }
    let b = ui.bounds_of(trigger);
    var root = kui_ui::div(ui).relative().flex_none().child(anchor.expanded(m.open));
    if (!m.open && opacity < 0.015) || b.size.width < 0.01 {
        if m.open { ui.request_animation_frame(); }
        return root;
    }
    let panel_id = kui_ui::eid_child(base,"panel");
    let target = if parts.width > 0.0 { parts.width } else if context { 208.0 } else { 192.0 };
    let width = if parts.sheet { ui.viewport_w } else { max(1.0,min(target,ui.viewport_w-16.0)) };
    let prefix: f32 = (if parts.header >= 0 { 62.0 } else { 0.0 })+(if parts.sheet { 22.0 } else { 0.0 });
    let full = menu_top(items,items.len,m.row_h)+12.0+prefix;
    let height = min(full,ui.viewport_h-16.0);
    var x = b.origin.x;
    if context { x += 12.0; }
    else if align == MenuAlign.End { x += b.size.width-width; }
    else if align == MenuAlign.Center { x += (b.size.width-width)*0.5; }
    var y = b.bottom()+8.0;
    if m.context_point { x = m.x; y = m.y; }
    else if y+height > ui.viewport_h-8.0 && b.origin.y > height { y = b.origin.y-height-8.0; }
    x = kui_ui::clampf(x,8.0,max(8.0,ui.viewport_w-width-8.0));
    y = kui_ui::clampf(y,8.0,max(8.0,ui.viewport_h-height-8.0))-5.0*(1.0-opacity);
    if parts.sheet {
        let shift,sliding_down = m.sheet_drag.value(rm);
        if sliding_down { ui.request_animation_frame(); }
        x = 0.0;
        y = ui.viewport_h-opacity*(height-2.0)+shift;
        var scrim = kui_ui::div(ui).absolute().overlay().left(-b.origin.x).top(-b.origin.y)
            .w(ui.viewport_w).h(ui.viewport_h).bg(kgpui::black().opacity(0.28*opacity));
        if m.open { scrim = scrim.id_u64(kui_ui::eid_child(base,"scrim")); }
        root = root.child(scrim);
    }
    var panel = kui_ui::div(ui).absolute().overlay().left(x-b.origin.x).top(y-b.origin.y)
        .id_u64(panel_id).role(kgpui::Role.Menu).aria_label(label).tab_index(-1)
        .w(width).h(height).flex_col().p(5.0).rounded(r).bg(p.panel).shadow_lg().border_1().border_color(p.line)
        .opacity(opacity).overflow_y_scroll();
    if parts.sheet {
        panel = panel.rounded_bl(0.0).rounded_br(0.0).child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"grip"))
            .w_full().h(22.0).flex_none().flex_row().items_center().justify_center().cursor_grab()
            .child(kui_ui::div(ui).w(34.0).h(4.0).rounded_full().bg(p.faint)));
    }
    if parts.header >= 0 { panel = panel.child(kui_ui::El {idx:parts.header,ui:ui}); }
    let age,entering = m.rows.time(0.35,rm);
    let high,hovering = m.highlight.value(rm);
    if entering || hovering { ui.request_animation_frame(); }
    if m.active >= 0 && m.active < items.len {
        if m.reveal {
            let offset .= ui.state_of(panel_id);
            let top = prefix+menu_top(items,m.active,m.row_h);
            let current = offset.scroll_y;
            let visible = height-12.0;
            if top < current { offset.scroll_y = top; }
            else if top+m.row_h > current+visible { offset.scroll_y = (top+m.row_h-visible); }
            m.reveal = false;
        }
        let color = if items[m.active].danger { p.danger.opacity(0.11) } else { p.hover };
        panel = panel.child(kui_ui::div(ui).absolute().left(5.0).right(5.0).top(5.0+prefix+high).h(m.row_h).rounded(r).bg(color));
    }
    for i in 0..items.len {
        let item = items[i];
        if item.separator_before {
            panel = panel.child(kui_ui::div(ui).flex_none().w_full().mt(4.0).mb(4.0).h(1.0).bg(p.line));
        }
        let ink = if item.danger { p.danger } else { p.ink };
        let alpha = if item.disabled { 0.4 } else { kui_ui::ease((age-min(i,4)*0.024)/0.16) };
        var row = kui_ui::div(ui).role(kgpui::Role.MenuItem).aria_label(item.label).tab_index(-1)
            .disabled(item.disabled || !m.open).selected(i == m.active)
            .w_full().h(m.row_h).flex_none().px_pad(10.0).flex_row().gap(9.0).items_center().opacity(alpha);
        if m.open && !item.disabled { row = row.id_u64(kui_ui::eid_child(panel_id,item.id)).cursor_pointer(); }
        if item.checkable { row = row.role(kgpui::Role.MenuItemCheckBox).checked(item.checked); }
        if item.has_icon || item.checked {
            row = row.child(glyph_icon(ui,if item.has_icon { item.icon } else { Glyph.Check },16.0,if item.danger { ink } else { p.secondary }));
        }
        let title = kui_ui::text_el(ui,item.label).text_size(14.0).text_color(ink).truncate();
        if item.detail.len > 0 {
            row = row.child(kui_ui::div(ui).flex_1().min_w(0.0).flex_col().child(title.font_medium().line_height(19.0))
                .child(kui_ui::text_el(ui,item.detail).line_height(16.0).text_size(12.0).text_color(p.faint).truncate()));
        } else { row = row.child(title.flex_1().min_w(0.0)); }
        if !parts.sheet && item.shortcut.len > 0 { row = row.child(kui_ui::text_el(ui,item.shortcut).text_size(11.0).text_color(p.faint)); }
        if i < parts.accessories.len && parts.accessories[i] >= 0 {
            row = row.child(kui_ui::El {idx:parts.accessories[i],ui:ui});
        }
        panel = panel.child(row);
    }
    return root.child(panel);
}

fn menu_chevron(ui: kui_ui::Ui&, base: u64, open: bool, color: kgpui::Hsla) -> kui_ui::El {
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(kui_ui::eid_child(base,"turn"));
    if !st.initialized { st.initialized = true; st.primary_slide = kui_ui::slide_snappy(0.0); }
    st.primary_slide.set(if open { 1.0 } else { 0.0 },rm);
    let pos,active = st.primary_slide.value(rm);
    if active { ui.request_animation_frame(); }
    let a: f32 = pos * PI;
    let xs: f32[3] = [-3.5,0.0,3.5];
    let ys: f32[3] = [-1.5,2.0,-1.5];
    var pb = kui_ui::PathBuilder { .. };
    var dl = kui_ui::DrawList { .. };
    for j in 0..3 {
        let pt = kui_ui::point(6.5+xs[j]*cos(a)-ys[j]*sin(a),6.5+xs[j]*sin(a)+ys[j]*cos(a));
        if j == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl,1.3,color,true);
    kui_ui::canvas_el(ui,13.0,13.0,dl.vertices)
}
