// ContextMenu — Commands anchored at a right-clicked or activated target card
// with copy-link clipboard action, spring entrance, and keyboard navigation.
// Source-to-source pure-K port of KUI registry/src/components/context_menu.rs
// and apps/story/src/family_story/collections.rs.

namespace kui_context_menu;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.menu;
import primitives.clipboard;

struct MenuSelection {
    id: const u8[:] = "",
    index: i64 = -1,
}

struct ContextMenu {
    id_str: const u8[:],
    label: const u8[:],
    open: bool = false,
    core: kui::MenuCore = kui::MenuCore {},
    active_row: i64 = -1,
    anchor_x: f32 = 16.0,
    anchor_y: f32 = 96.0,
}

fn new(id: const u8[:] = "project-target", label: const u8[:] = "Open actions") -> ContextMenu {
    ContextMenu {
        id_str: id,
        label: label,
        open: false,
        active_row: -1,
        anchor_x: 16.0,
        anchor_y: 96.0,
    }
}

fn is_open(cm: const ContextMenu&) -> bool { cm.core.open }

fn render(cm: ContextMenu&, ui: kui_ui::Ui&, items: const kui::MenuItem[:], target: kui_ui::El) -> kui_ui::El, MenuSelection {
    let base = kui_ui::eid_hash(cm.id_str);
    let trigger = kui_ui::eid_child(base,"target");
    let idx = cm.core.menu_input(ui,base,trigger,items,true);
    cm.open = cm.core.open;
    cm.active_row = cm.core.active;
    cm.anchor_x = cm.core.x;
    cm.anchor_y = cm.core.y;
    let btn = kui_ui::div(ui).id_u64(trigger).role(kgpui::Role.Button).aria_label(cm.label).tab_index(0)
        .flex_none().rounded(kui::surface_radius()).focus_ring(kui::paint_get().focus).cursor_pointer().child(target);
    let root = cm.core.menu_popup(ui,base,trigger,cm.label,items,btn,kui::MenuAlign.Start,true);
    return root, MenuSelection {id:if idx >= 0 { items[idx].id } else { "" },index:idx};
}

var previews: ContextMenu[24] = [ContextMenu {id_str:"project-target",label:""};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:context-menu");

    let items: kui::MenuItem[3] = [
        kui::MenuItem { id: "edit", label: kui::tr(ui, "Edit project", "编辑项目"), has_icon: true, icon: kui::Glyph.Edit },
        kui::MenuItem { id: "copy", label: kui::tr(ui, "Copy link", "复制链接"), has_icon: true, icon: kui::Glyph.Copy },
        kui::MenuItem { id: "delete", label: kui::tr(ui, "Delete project", "删除项目"), danger: true, has_icon: true, icon: kui::Glyph.Trash },
    ];

    let cm .= previews[ui.preview_slot];
    if ui.begin_demo("context-menu:demo",true) {
        cm = new("project-target",kui::tr(ui,"Open actions","打开操作"));
        ui.state_of(sid).int_val = 0;
    }
    var note_idx = ui.state_of(sid).int_val;
    let card = kui_ui::div(ui)
        .w(190.0).p(15.0)
        .flex_col().gap(4.0)
        .rounded(r).bg(p.panel)
        .border_1().border_color(p.line)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Quarterly launch", "季度发布")).text_size(14.0).line_height(22.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Product · Updated today", "产品 · 今天更新")).text_size(12.0).line_height(19.0).text_color(p.secondary))
        .child(
            kui_ui::div(ui).mt(7.0).flex_row().items_center().gap(6.0)
                .child(kui::glyph_icon(ui, kui::Glyph.More, 14.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Open actions", "打开操作")).text_size(12.0).line_height(19.0).text_color(p.secondary).whitespace_nowrap())
        );

    let menu_el, sel = cm.render(ui, items, card);
    let idx = sel.index;
    if idx >= 0 { note_idx = idx+1; }
    let result = kui::copy_feedback(ui,sid,"https://kense-labs.github.io/kui/components/context-menu/",idx == 1);
    if idx == 1 && result == 0 { note_idx = 0; }
    if result > 0 { note_idx = 2; }
    if result < 0 { note_idx = 4; }
    ui.state_of(sid).int_val = note_idx;

    let note_txt: const u8[:] = if note_idx == 1 {
        kui::tr(ui, "Edit opened", "已打开编辑")
    } else if note_idx == 2 {
        kui::tr(ui, "Link copied", "已复制链接")
    } else if note_idx == 4 {
        kui::tr(ui,"Could not copy. Try again.","复制失败，请重试。")
    } else if note_idx == 3 {
        kui::tr(ui, "Project deleted", "项目已删除")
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
