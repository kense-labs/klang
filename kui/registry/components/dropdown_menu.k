// DropdownMenu — A labelled trigger for a short list of related commands with
// spring panel entrance, rotating chevron, sliding hover highlight, and keyboard navigation.
// Source-to-source pure-K port of KUI registry/src/components/dropdown_menu.rs
// and apps/story/src/family_story/collections.rs.

namespace kui_dropdown_menu;

import std;
import math;
import engine.color;
import engine.text;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.menu;

struct MenuSelection {
    id: const u8[:] = "",
    index: i64 = -1,
}

struct DropdownMenu {
    id_str: const u8[:],
    label: const u8[:],
    has_icon: bool = false,
    icon_glyph: kui::Glyph = kui::Glyph.More,
    icon_only: bool = false,
    align: kui::MenuAlign = kui::MenuAlign.End,
    open: bool = false,
    core: kui::MenuCore = kui::MenuCore {},
    previous: u8[..256] = [],
    changed: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    active_row: i64 = -1,
    selected_idx: i64 = -1,
}

fn new(id: const u8[:] = "project-menu", label: const u8[:] = "Project actions") -> DropdownMenu {
    DropdownMenu {
        id_str: id,
        label: label,
        has_icon: false,
        icon_glyph: kui::Glyph.More,
        icon_only: false,
        align: kui::MenuAlign.End,
        open: false,
        active_row: -1,
        selected_idx: -1,
    }
}

fn with_icon(dm: DropdownMenu, g: kui::Glyph) -> DropdownMenu {
    DropdownMenu { has_icon: true, icon_glyph: g, ..dm }
}

fn with_align(dm: DropdownMenu, a: kui::MenuAlign) -> DropdownMenu {
    DropdownMenu { align: a, ..dm }
}

fn icon_only(dm: DropdownMenu) -> DropdownMenu { DropdownMenu {icon_only:true,..dm} }
fn is_open(dm: const DropdownMenu&) -> bool { dm.core.open }
fn focus(dm: const DropdownMenu&, ui: kui_ui::Ui&) { ui.set_focus(kui_ui::eid_child(kui_ui::eid_hash(dm.id_str),"trigger"),true); }
fn set_label(dm: DropdownMenu&, label: const u8[:]) {
    if dm.label == label { return; }
    var end = min(256,dm.label.len);
    while end > 0 && end < dm.label.len && (dm.label[end] & 0xc0) == 0x80 { end -= 1; }
    dm.previous.clear();
    dm.previous.append(dm.label[0..end]);
    dm.label = label;
    dm.changed.restart(false);
}

fn render(dm: DropdownMenu&, ui: kui_ui::Ui&, items: const kui::MenuItem[:]) -> kui_ui::El, MenuSelection {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(dm.id_str);
    let trigger = kui_ui::eid_child(base,"trigger");
    let idx = dm.core.menu_input(ui,base,trigger,items);
    dm.open = dm.core.open;
    dm.active_row = dm.core.active;
    if idx >= 0 { dm.selected_idx = idx; }
    let extra: f32 = if dm.has_icon { 22.0 } else { 0.0 };
    let advance = kui_ui::measure_text_width(dm.label,14.0,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium);
    let target = if dm.icon_only { 32.0 } else { min(ui.viewport_w-16.0,ceil(advance)+52.0+extra) };
    let width = kui::control_width(ui,base,target,0.0,rm);
    var btn = kui_ui::div(ui).id_u64(trigger).role(kgpui::Role.Button).tab_index(0).aria_label(dm.label)
        .flex_none().w(width).h(if dm.icon_only { 32.0 } else { 36.0 }).bg(p.panel).hover_bg(p.hover)
        .rounded(r).focus_ring(p.focus).cursor_pointer().flex_row().items_center().justify_center().gap(6.0);
    if dm.has_icon { btn = btn.child(kui::glyph_icon(ui,dm.icon_glyph,15.0,p.secondary)); }
    if !dm.icon_only {
        let tw = max(1.0,width-51.0-extra);
        let age,anim = dm.changed.time(0.48,rm);
        if anim { ui.request_animation_frame(); }
        let lettering = if age < 0.48 { kui::control_lettering(ui,dm.previous,dm.label,14.0,p.ink,tw,age) }
            else { kui_ui::text_el(ui,dm.label).w_full().text_size(14.0).font_medium().text_color(p.ink).truncate() };
        btn = btn.border_1().border_color(p.line)
            .child(kui_ui::div(ui).w(tw).flex_none().overflow_hidden().child(lettering))
            .child(kui::menu_chevron(ui,base,dm.open,p.secondary));
    }
    let root = dm.core.menu_popup(ui,base,trigger,dm.label,items,btn,dm.align);
    return root, MenuSelection {id:if idx >= 0 { items[idx].id } else { "" },index:idx};
}

var previews: DropdownMenu[24] = [DropdownMenu {id_str:"project-menu",label:""};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();

    let items: kui::MenuItem[3] = [
        kui::MenuItem { id: "edit", label: kui::tr(ui, "Edit project", "编辑项目"), has_icon: true, icon: kui::Glyph.Edit },
        kui::MenuItem { id: "download", label: kui::tr(ui, "Download brief", "下载简报"), has_icon: true, icon: kui::Glyph.Download },
        kui::MenuItem { id: "archive", label: kui::tr(ui, "Archive", "归档"), has_icon: true, icon: kui::Glyph.Archive, separator_before: true },
    ];

    let dm .= previews[ui.preview_slot];
    if ui.begin_demo("dropdown-menu:demo",true) {
        dm = new("project-menu",kui::tr(ui,"Project actions","项目操作")).with_icon(kui::Glyph.More);
    }
    let menu_el, _ = dm.render(ui,items);
    let note_idx = dm.selected_idx+1;

    let note_txt: const u8[:] = if note_idx == 1 {
        kui::tr(ui, "Edit opened", "已打开编辑")
    } else if note_idx == 2 {
        kui::tr(ui, "Brief selected", "已选择简报")
    } else if note_idx == 3 {
        kui::tr(ui, "Project archived", "项目已归档")
    } else {
        ""
    };

    kui_ui::div(ui)
        .flex_col().items_center().gap(10.0)
        .child(menu_el)
        .child(
            kui_ui::div(ui).h(18.0).role(kgpui::Role.Status).flex_row().items_center()
                .child(kui_ui::text_el(ui, note_txt).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
        )
}
