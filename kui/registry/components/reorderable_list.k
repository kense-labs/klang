// ReorderableList — Draggable ordered list with an equivalent keyboard pathway.
// Pure-K port of KUI registry/src/components/reorderable_list.rs + family_story/navigation.rs.

namespace kui_reorderable_list;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct OrderedItem {
    id: const u8[:],
    title_en: const u8[:],
    title_zh: const u8[:],
    detail_en: const u8[:],
    detail_zh: const u8[:],
}

struct DragRow {
    active: bool = false,
    from_slot: i64 = -1,
    to_slot: i64 = -1,
    start_y: f32 = 0.0,
    curr_y: f32 = 0.0,
}

struct Ghost {
    label_en: const u8[:],
    label_zh: const u8[:],
}

struct OrderChanged {
    order: i64[3],
}

struct ReorderableList {
    id_str: const u8[:],
    items: OrderedItem[3],
    order: i64[3],
    slot_pos: f32[3],
    drag: DragRow,
    last_time: f64 = 0.0,
}

fn new(id: const u8[:] = "reorderable-list") -> ReorderableList {
    // Exact upstream family_story/navigation.rs items
    ReorderableList {
        id_str: id,
        items: [
            OrderedItem {
                id: "brief",
                title_en: "Clarify onboarding",
                title_zh: "梳理入门流程",
                detail_en: "Product brief",
                detail_zh: "产品简报",
            },
            OrderedItem {
                id: "empty",
                title_en: "Review empty states",
                title_zh: "评审空状态",
                detail_en: "Design system",
                detail_zh: "设计系统",
            },
            OrderedItem {
                id: "ship",
                title_en: "Ship the update",
                title_zh: "发布更新",
                detail_en: "Release checklist",
                detail_zh: "发布检查清单",
            },
        ],
        order: [0, 1, 2],
        slot_pos: [0.0, 1.0, 2.0],
        drag: DragRow { active: false, from_slot: -1, to_slot: -1, start_y: 0.0, curr_y: 0.0 },
        last_time: 0.0,
    }
}

fn move_to(rl: ReorderableList&, from: i64, to: i64) {
    if from < 0 || from >= 3 || to < 0 || to >= 3 || from == to { return; }
    let moved = rl.order[from];
    if from < to {
        var i = from;
        while i < to {
            rl.order[i] = rl.order[i + 1];
            i += 1;
        }
    } else {
        var i = from;
        while i > to {
            rl.order[i] = rl.order[i - 1];
            i -= 1;
        }
    }
    rl.order[to] = moved;
}

fn render(rl: ReorderableList&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let still = kui::disabled_motion();
    let base = kui_ui::eid_hash(rl.id_str);
    let now = kui_ui::now_secs();
    let dt: f32 = if rl.last_time > 0.0 {
        clamp((now - rl.last_time) as f32, 0.0, 0.05)
    } else {
        0.016
    };
    rl.last_time = now;

    // Keyboard & button reordering + pointer drag on grip handles
    for slot in 0..3 {
        let item_idx = rl.order[slot];
        let handle_id = kui_ui::eid_index(kui_ui::eid_child(base, "handle"), item_idx);
        let up_id = kui_ui::eid_index(kui_ui::eid_child(base, "up"), item_idx);
        let dn_id = kui_ui::eid_index(kui_ui::eid_child(base, "dn"), item_idx);

        if ui.is_focused(handle_id) {
            if ui.key_pressed_named("up") && slot > 0 {
                move_to(rl, slot, slot - 1);
            } else if ui.key_pressed_named("down") && slot < 2 {
                move_to(rl, slot, slot + 1);
            }
        }
        if slot > 0 && ui.was_clicked(up_id) {
            move_to(rl, slot, slot - 1);
        }
        if slot < 2 && ui.was_clicked(dn_id) {
            move_to(rl, slot, slot + 1);
        }

        if !rl.drag.active && ui.mouse_down_left && ui.pressed_eid == handle_id {
            rl.drag.active = true;
            rl.drag.from_slot = slot;
            rl.drag.to_slot = slot;
            rl.drag.start_y = ui.mouse_pos.y;
            rl.drag.curr_y = ui.mouse_pos.y;
        }
    }

    if rl.drag.active {
        if ui.mouse_down_left {
            rl.drag.curr_y = ui.mouse_pos.y;
            let dy = rl.drag.curr_y - rl.drag.start_y;
            let delta = floor((dy + 33.0) / 66.0) as i64;
            rl.drag.to_slot = clamp(rl.drag.from_slot + delta, 0, 2);
        } else {
            let from = rl.drag.from_slot;
            let to = rl.drag.to_slot;
            rl.drag.active = false;
            rl.drag.from_slot = -1;
            rl.drag.to_slot = -1;
            if from >= 0 && to >= 0 && from != to {
                move_to(rl, from, to);
            }
        }
    }

    // Update animated visual slot positions
    for slot in 0..3 {
        let item_idx = rl.order[slot];
        var dest: i64 = slot;
        if rl.drag.active {
            let from = rl.drag.from_slot;
            let to = rl.drag.to_slot;
            if slot == from {
                dest = to;
            } else if from < slot && slot <= to {
                dest = slot - 1;
            } else if to <= slot && slot < from {
                dest = slot + 1;
            }
        }
        let target: f32 = dest;
        if still {
            rl.slot_pos[item_idx] = target;
        } else {
            let step = clamp(dt / 0.14, 0.0, 1.0);
            rl.slot_pos[item_idx] = rl.slot_pos[item_idx] + (target - rl.slot_pos[item_idx]) * step;
        }
    }

    let fit_w: f32 = min(460.0, max(280.0, ui.viewport_w - 40.0));
    var root = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "rows"))
        .w(fit_w)
        .flex_col()
        .gap(8.0);

    for slot in 0..3 {
        let item_idx = rl.order[slot];
        let it = rl.items[item_idx];
        let title = kui::tr(ui, it.title_en, it.title_zh);
        let detail = kui::tr(ui, it.detail_en, it.detail_zh);
        let rank_txt = str("0", slot + 1);
        let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "row"), item_idx);
        let handle_id = kui_ui::eid_index(kui_ui::eid_child(base, "handle"), item_idx);
        let up_id = kui_ui::eid_index(kui_ui::eid_child(base, "up"), item_idx);
        let dn_id = kui_ui::eid_index(kui_ui::eid_child(base, "dn"), item_idx);
        let is_dragged = rl.drag.active && rl.drag.from_slot == slot;
        let offset_y: f32 = if is_dragged {
            clamp(rl.drag.curr_y - rl.drag.start_y, -140.0, 140.0)
        } else {
            (rl.slot_pos[item_idx] - slot) * 66.0
        };

        root = root.child(
            kui_ui::div(ui)
                .id_u64(row_id)
                .relative()
                .top(offset_y)
                .w_full()
                .h(58.0)
                .px_pad(12.0)
                .gap(12.0)
                .rounded(r)
                .bg(p.panel)
                .border_1()
                .border_color(if is_dragged { p.secondary } else { p.line })
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .id_u64(handle_id)
                        .role(kgpui::Role.Button)
                        .aria_label(title)
                        .tab_index(0)
                        .size(38.0)
                        .flex_none()
                        .rounded(r)
                        .bg(p.stage)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui::glyph_icon(ui, kui::Glyph.Menu, 16.0, p.secondary))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(
                            kui_ui::text_el(ui, title)
                                .text_size(14.0)
                                .text_color(p.ink)
                                .truncate()
                        )
                        .child(
                            kui_ui::text_el(ui, detail)
                                .text_size(12.0)
                                .text_color(p.secondary)
                                .truncate()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(up_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Move up", "上移"))
                                .tab_index(0)
                                .size(24.0)
                                .rounded(6.0)
                                .bg(p.stage)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .opacity(if slot == 0 { 0.35 } else { 1.0 })
                                .cursor_pointer()
                                .hover_bg(p.hover)
                                .focus_ring(p.focus)
                                .child(kui::glyph_icon(ui, kui::Glyph.Up, 11.0, p.secondary))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(dn_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Move down", "下移"))
                                .tab_index(0)
                                .size(24.0)
                                .rounded(6.0)
                                .bg(p.stage)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .opacity(if slot == 2 { 0.35 } else { 1.0 })
                                .cursor_pointer()
                                .hover_bg(p.hover)
                                .focus_ring(p.focus)
                                .child(kui::glyph_icon(ui, kui::Glyph.Down, 11.0, p.secondary))
                        )
                )
                .child(
                    kui_ui::text_el(ui, rank_txt)
                        .text_size(13.0)
                        .font_mono()
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
        );
    }

    root
}

var g_rl: ReorderableList = ReorderableList {
    id_str: "demo-reorderable-list",
    items: [
        OrderedItem { id: "", title_en: "", title_zh: "", detail_en: "", detail_zh: "" },
        OrderedItem { id: "", title_en: "", title_zh: "", detail_en: "", detail_zh: "" },
        OrderedItem { id: "", title_en: "", title_zh: "", detail_en: "", detail_zh: "" },
    ],
    order: [0, 1, 2],
    slot_pos: [0.0, 1.0, 2.0],
    drag: DragRow { active: false, from_slot: -1, to_slot: -1, start_y: 0.0, curr_y: 0.0 },
    last_time: 0.0,
};
var g_rl_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_rl_init {
        g_rl = new("demo-reorderable-list");
        g_rl_init = true;
    }
    render(g_rl, ui)
}
