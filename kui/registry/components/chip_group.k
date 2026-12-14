// ChipGroup — Multi/single selectable topic chips with animated checkmarks,
// "+N more" / "Show less" overflow collapse, and Any/One/Clear story controls.
// Source-to-source pure-K port of KUI registry/src/components/chip_group.rs,
// primitives/form_choices.rs, and apps/story/src/family_story/forms.rs.

namespace kui_chip_group;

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
import primitives.form_choices;

enum Arrangement {
    Radio,
    Segments,
    Chips,
    Multi,
}

struct ChipGroupLayout {}

struct SelectionChanged {
    mask: u64 = 0,
    changed: bool = false,
}

struct ChipGroup {
    id_str: const u8[:],
    label: const u8[:],
    selected_mask: u64 = 4, // "motion" (index 2)
    single_mode: bool = false,
    expanded: bool = false,
    limit: i64 = 6,
}

fn new(id: const u8[:] = "topics", label: const u8[:] = "Topics") -> ChipGroup {
    ChipGroup {
        id_str: id,
        label: label,
        selected_mask: 4,
        single_mode: false,
        expanded: false,
        limit: 6,
    }
}

fn set_multiple(cg: ChipGroup&, multiple: bool) {
    cg.single_mode = !multiple;
    if cg.single_mode && cg.selected_mask != 0 {
        // Retain lowest selected bit when switching to single mode
        var kept: u64 = 0;
        for i in 0..32 {
            let bit: u64 = 1 << (i as u64);
            if (cg.selected_mask & bit) != 0 {
                kept = bit;
                break;
            }
        }
        cg.selected_mask = kept;
    }
}

fn clear(cg: ChipGroup&) {
    cg.selected_mask = 0;
}

fn render(cg: ChipGroup&, ui: kui_ui::Ui&, items: const kui::FormOption[:]) -> kui_ui::El, SelectionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(cg.id_str);
    let more_id = kui_ui::eid_child(base, "more");

    var ev = SelectionChanged { mask: cg.selected_mask, changed: false };
    var anim_active = false;

    if ui.was_clicked(more_id) {
        cg.expanded = !cg.expanded;
    }

    let visible_n = if cg.expanded || items.len <= cg.limit { items.len } else { cg.limit };

    for i in 0..visible_n {
        let oid = kui_ui::eid_index(base, i);
        if !items[i].disabled && ui.was_clicked(oid) {
            let bit: u64 = 1 << ((i % 63) as u64);
            if cg.single_mode {
                if (cg.selected_mask & bit) != 0 {
                    cg.selected_mask = 0;
                } else {
                    cg.selected_mask = bit;
                }
            } else {
                cg.selected_mask ^= bit;
            }
            ev = SelectionChanged { mask: cg.selected_mask, changed: true };
        }
    }

    var row = kui_ui::div(ui)
        .w_full()
        .flex_row().flex_wrap().items_center().gap(6.0);

    for i in 0..visible_n {
        let opt = items[i];
        let oid = kui_ui::eid_index(base, i);
        let mark_id = kui_ui::eid_index(kui_ui::eid_child(base, "mark"), i);
        let bit: u64 = 1 << ((i % 63) as u64);
        let on = (cg.selected_mask & bit) != 0;

        var val: f32 = if on { 1.0 } else { 0.0 };
        {
            let ms .= ui.state_of(mark_id);
            if !ms.initialized {
                ms.initialized = true;
                ms.primary_slide.reset(val);
            }
            ms.primary_slide.set(if on { 1.0 } else { 0.0 }, rm);
            let m_raw, ma = ms.primary_slide.value(rm);
            val = kui_ui::clamp01(m_raw);
            if ma { anim_active = true; }
        }

        var chip = kui_ui::div(ui)
            .id_u64(oid)
            .role(kgpui::Role.Button)
            .aria_label(opt.label)
            .checked(on)
            .tab_index(if opt.disabled { -1 } else { 0 })
            .disabled(opt.disabled)
            .h(36.0).px_pad(12.0).flex_none()
            .rounded(r)
            .border_1().border_color(if on { p.bright } else { p.line })
            .bg(p.panel.blend(p.bright.opacity(val)))
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus);

        if val > 0.02 {
            chip = chip.child(
                kui_ui::div(ui)
                    .w(17.0 * val).flex_none().overflow_hidden().opacity(val)
                    .flex_row().items_center()
                    .child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.inverse))
            );
        }
        chip = chip.child(
            kui_ui::text_el(ui, opt.label)
                .text_size(13.0).font_medium()
                .text_color(if on { p.inverse } else { p.secondary })
                .whitespace_nowrap()
        );
        if opt.disabled { chip = chip.opacity(0.45); }
        row = row.child(chip);
    }

    if items.len > cg.limit {
        let more_lbl: u8[>..] = if cg.expanded {
            str(kui::tr(ui, "Show less", "收起"))
        } else {
            str("+", items.len - cg.limit, " ", kui::tr(ui, "more", "更多"))
        };
        row = row.child(
            kui_ui::div(ui)
                .id_u64(more_id)
                .role(kgpui::Role.Button)
                .aria_label(more_lbl)
                .tab_index(0)
                .h(36.0).px_pad(12.0).flex_none()
                .rounded(r).bg(p.panel).hover_bg(p.hover)
                .border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, more_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    if anim_active { ui.request_animation_frame(); }

    let root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().min_w(0.0)
        .flex_col().gap(8.0)
        .child(kui_ui::text_el(ui, cg.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(row);

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:chip-group");
    let any_id = kui_ui::eid_child(sid, "any-topic");
    let one_id = kui_ui::eid_child(sid, "one-topic");
    let clr_id = kui_ui::eid_child(sid, "clear-filters");

    let items: kui::FormOption[11] = [
        kui::FormOption { value: "typography", label: kui::tr(ui, "Typography", "排版") },
        kui::FormOption { value: "color", label: kui::tr(ui, "Color", "色彩") },
        kui::FormOption { value: "motion", label: kui::tr(ui, "Motion", "动效") },
        kui::FormOption { value: "accessibility", label: kui::tr(ui, "Accessibility", "无障碍") },
        kui::FormOption { value: "layout", label: kui::tr(ui, "Layout", "布局") },
        kui::FormOption { value: "components", label: kui::tr(ui, "Components", "组件") },
        kui::FormOption { value: "systems", label: kui::tr(ui, "Systems", "系统") },
        kui::FormOption { value: "writing", label: kui::tr(ui, "Writing", "写作") },
        kui::FormOption { value: "research", label: kui::tr(ui, "Research", "研究") },
        kui::FormOption { value: "brand", label: kui::tr(ui, "Brand", "品牌") },
        kui::FormOption { value: "icons", label: kui::tr(ui, "Icons", "图标") },
    ];

    var cg = new("topics", kui::tr(ui, "Topics", "主题"));
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            cg.expanded = rs.bool_val;
            cg.selected_mask = (rs.int_val & 0xFFFF) as u64;
            cg.single_mode = ((rs.int_val >> 16) & 1) != 0;
        } else {
            rs.initialized = true;
            rs.bool_val = false;
            rs.int_val = 4; // "motion"
        }
    }

    if ui.was_clicked(any_id) { cg.set_multiple(true); }
    if ui.was_clicked(one_id) { cg.set_multiple(false); }
    if ui.was_clicked(clr_id) { cg.clear(); }

    let chips_el, _ = cg.render(ui, items);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = cg.expanded;
        rs.int_val = ((cg.selected_mask & 0xFFFF) as i64) | ((if cg.single_mode { 1 } else { 0 }) << 16);
    }

    let any_lbl = kui::tr(ui, "Any topic", "任意主题");
    let one_lbl = kui::tr(ui, "One topic", "单一主题");
    let clr_lbl = kui::tr(ui, "Clear filters", "清空筛选");

    let actions = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(any_id).role(kgpui::Role.Button).aria_label(any_lbl).tab_index(0)
                .h(32.0).px_pad(10.0).flex_none().rounded(r)
                .bg(if !cg.single_mode { p.hover } else { p.panel }).hover_bg(p.hover)
                .border_1().border_color(if !cg.single_mode { p.faint } else { p.line })
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, any_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(one_id).role(kgpui::Role.Button).aria_label(one_lbl).tab_index(0)
                .h(32.0).px_pad(10.0).flex_none().rounded(r)
                .bg(if cg.single_mode { p.hover } else { p.panel }).hover_bg(p.hover)
                .border_1().border_color(if cg.single_mode { p.faint } else { p.line })
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, one_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(clr_id).role(kgpui::Role.Button).aria_label(clr_lbl).tab_index(0)
                .h(32.0).px_pad(10.0).flex_none().rounded(r)
                .bg(p.panel).hover_bg(p.hover)
                .border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, clr_lbl).text_size(12.0).font_medium().text_color(p.secondary).whitespace_nowrap())
        );

    let w_cap = min(460.0, max(280.0, ui.viewport_w - 32.0));
    kui_ui::div(ui)
        .w(w_cap).max_w(460.0)
        .flex_col().gap(14.0)
        .child(chips_el)
        .child(actions)
}
