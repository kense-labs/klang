// MultiSelect — Selectable multi-choice field with removable token chips,
// inline search filter, Clear action, and floating overlay option menu.
// Source-to-source pure-K port of KUI registry/src/components/multi_select.rs,
// primitives/form_choices.rs, and apps/story/src/family_story/forms.rs.

namespace kui_multi_select;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;
import primitives.form_choices;

enum Arrangement {
    Radio,
    Segments,
    Chips,
    Multi,
}

struct MultiSelectLayout {}

struct SelectionChanged {
    mask: u64 = 0,
    changed: bool = false,
}

struct MultiSelect {
    id_str: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    selected_mask: u64 = 0,
    active_row: i64 = 0,
    open: bool = false,
    search: kui::Editor,
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn new(id: const u8[:] = "focus-areas", label: const u8[:] = "Focus areas", search_ph: const u8[:] = "Search options…") -> MultiSelect {
    let ed_id = str(id, "-search");
    let ed = kui::editor_new(ed_id, kui::InputMode.Search, search_ph);
    MultiSelect {
        id_str: id,
        label: label,
        description: "",
        selected_mask: 2,
        active_row: 0,
        open: false,
        search: ed,
    }
}

fn with_description(ms: MultiSelect, desc: const u8[:]) -> MultiSelect {
    MultiSelect { description: desc, ..ms }
}

fn render(ms: MultiSelect&, ui: kui_ui::Ui&, items: const kui::FormOption[:]) -> kui_ui::El, SelectionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(ms.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");
    let clear_id = kui_ui::eid_child(base, "clear");
    let chev_id = kui_ui::eid_child(base, "chevron");
    let panel_id = kui_ui::eid_child(base, "panel");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = SelectionChanged { mask: ms.selected_mask, changed: false };

    var removed_any = false;
    for i in 0..items.len {
        let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "rm"), i);
        let bit: u64 = 1 << ((i % 63) as u64);
        if (ms.selected_mask & bit) != 0 && ui.was_clicked(rm_id) {
            ms.selected_mask ^= bit;
            ev = SelectionChanged { mask: ms.selected_mask, changed: true };
            removed_any = true;
        }
    }

    if ui.was_clicked(clear_id) {
        ms.selected_mask = 0;
        ev = SelectionChanged { mask: 0, changed: true };
    } else if !removed_any && (ui.was_clicked(chev_id) || ui.was_clicked(trig_id)) {
        ms.open = !ms.open;
        if ms.open {
            ms.search.set_text("");
            ui.set_focus(ms.search.id, false);
        }
    }

    if ms.open {
        let ed_ev = ms.search.handle_input(ui);
        if ed_ev == kui::EditEvent.Cancelled || ui.key_pressed_named("Escape") {
            ms.open = false;
        }
    }

    let query = trim(ms.search.text_value());
    var visible: i64[..16] = [];
    for i in 0..items.len {
        if query.len == 0 || contains_ci(items[i].label, query) || contains_ci(items[i].value, query) {
            if visible.len < 16 { visible.push(i); }
        }
    }

    if ms.open && visible.len > 0 {
        if ui.key_pressed_named("Down") {
            ms.active_row = (ms.active_row + 1) % visible.len;
        } else if ui.key_pressed_named("Up") {
            ms.active_row = (ms.active_row + visible.len - 1) % visible.len;
        } else if ui.key_pressed_named("Return") && ms.active_row >= 0 && ms.active_row < visible.len {
            let idx = visible[ms.active_row];
            if !items[idx].disabled {
                let bit: u64 = 1 << ((idx % 63) as u64);
                ms.selected_mask ^= bit;
                ev = SelectionChanged { mask: ms.selected_mask, changed: true };
            }
        }
        for row_i in 0..visible.len {
            let idx = visible[row_i];
            let oid = kui_ui::eid_index(panel_id, idx);
            if !items[idx].disabled && ui.is_hovered(oid) {
                ms.active_row = row_i;
            }
            if !items[idx].disabled && ui.was_clicked(oid) {
                let bit: u64 = 1 << ((idx % 63) as u64);
                ms.selected_mask ^= bit;
                ev = SelectionChanged { mask: ms.selected_mask, changed: true };
            }
        }
    }

    var open_t: f32 = if ms.open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(open_t);
        }
        rs.primary_slide.duration(if ms.open { 1.0 } else { 0.0 }, 0.18, rm);
        let o_raw, oa = rs.primary_slide.value(rm);
        open_t = kui_ui::clamp01(o_raw);
        anim_active = oa;
    }
    if anim_active { ui.request_animation_frame(); }

    var chips_wrap = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().flex_wrap().items_center().gap(6.0);
    var sel_count: i64 = 0;
    for i in 0..items.len {
        let bit: u64 = 1 << ((i % 63) as u64);
        if (ms.selected_mask & bit) != 0 {
            sel_count += 1;
            let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "rm"), i);
            let pill = kui_ui::div(ui)
                .h(24.0).pl(8.0).pr(4.0).flex_none()
                .rounded(max(4.0, r - 2.0))
                .bg(p.hover)
                .flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, items[i].label).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .id_u64(rm_id)
                        .role(kgpui::Role.Button)
                        .aria_label(str(kui::tr(ui, "Remove ", "移除 "), items[i].label))
                        .tab_index(0)
                        .size(18.0).flex_none().rounded(4.0).hover_bg(p.line)
                        .flex_row().items_center().justify_center().cursor_pointer()
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 11.0, p.secondary))
                );
            chips_wrap = chips_wrap.child(pill);
        }
    }
    if sel_count == 0 {
        chips_wrap = chips_wrap.child(
            kui_ui::text_el(ui, kui::tr(ui, "Select options…", "选择选项…"))
                .text_size(14.0).text_color(p.faint).whitespace_nowrap()
        );
    }

    var trig = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.ComboBox)
        .aria_label(ms.label)
        .expanded(ms.open)
        .tab_index(0)
        .w_full().min_h(44.0).px_pad(10.0).py_pad(6.0)
        .rounded(r).bg(p.panel)
        .border_1().border_color(if ms.open { p.ink } else { p.line })
        .flex_row().items_center().gap(6.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(chips_wrap);

    if sel_count > 0 {
        trig = trig.child(
            kui_ui::div(ui)
                .id_u64(clear_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear selections", "清除选择"))
                .tab_index(0)
                .size(22.0).flex_none().rounded(max(4.0, r - 2.0)).hover_bg(p.hover)
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 13.0, p.secondary))
        );
    }
    trig = trig.child(
        kui_ui::div(ui)
            .id_u64(chev_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Show options", "展开选项"))
            .tab_index(-1)
            .size(22.0).flex_none().rounded(max(4.0, r - 2.0)).hover_bg(p.hover)
            .flex_row().items_center().justify_center().cursor_pointer()
            .child(kui::glyph_icon(ui, if ms.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.secondary))
    );

    var anchor_wrap = kui_ui::div(ui)
        .relative().w_full()
        .child(trig);

    if ms.open || open_t > 0.01 {
        let search_focused = ui.is_focused(ms.search.id);
        let q_val = ms.search.text_value();
        var search_box = kui_ui::div(ui)
            .id_u64(ms.search.id)
            .role(kgpui::Role.SearchInput)
            .aria_label(kui::tr(ui, "Filter options", "筛选选项"))
            .tab_index(0)
            .w_full().h(34.0).px_pad(8.0)
            .rounded(max(4.0, r - 2.0)).bg(p.stage)
            .border_1().border_color(if search_focused { p.ink } else { p.line })
            .flex_row().items_center().gap(6.0).cursor_text()
            .child(kui::glyph_icon(ui, kui::Glyph.Search, 14.0, p.faint))
            .child(
                kui_ui::text_el(ui, if q_val.len > 0 { q_val } else { ms.search.placeholder })
                    .text_size(13.0).text_color(if q_val.len > 0 { p.ink } else { p.faint }).whitespace_nowrap()
            );
        if search_focused {
            search_box = search_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.bright));
        }

        var panel = kui_ui::div(ui)
            .id_u64(panel_id)
            .role(kgpui::Role.ListBox)
            .aria_label(ms.label)
            .w_full().p(6.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_md()
            .opacity(open_t)
            .flex_col().gap(3.0)
            .child(search_box);

        for row_i in 0..visible.len {
            let idx = visible[row_i];
            let opt = items[idx];
            let bit: u64 = 1 << ((idx % 63) as u64);
            let is_on = (ms.selected_mask & bit) != 0;
            let is_act = row_i == ms.active_row;
            let oid = kui_ui::eid_index(panel_id, idx);

            var row = kui_ui::div(ui)
                .id_u64(oid)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(opt.label)
                .selected(is_on)
                .tab_index(0)
                .w_full().h(36.0).px_pad(8.0)
                .rounded(max(4.0, r - 2.0))
                .bg(if is_act { p.hover } else { p.panel })
                .hover_bg(p.hover.opacity(0.65))
                .flex_row().items_center().justify_between().gap(8.0)
                .cursor_pointer().focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, opt.label)
                        .text_size(13.0).font_medium()
                        .text_color(if is_on { p.ink } else { p.secondary })
                        .whitespace_nowrap()
                );
            if is_on {
                row = row.child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.ink));
            }
            panel = panel.child(row);
        }

        if visible.len == 0 {
            panel = panel.child(
                kui_ui::div(ui).p(10.0).flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No matches", "没有匹配项")).text_size(13.0).text_color(p.faint))
            );
        }

        let dy = (1.0 - open_t) * -6.0;
        anchor_wrap = anchor_wrap.child(
            kui_ui::div(ui)
                .overlay()
                .absolute().left(0.0).right(0.0).top(50.0 + dy)
                .child(panel)
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().min_w(0.0)
        .flex_col().gap(7.0)
        .child(kui_ui::text_el(ui, ms.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(anchor_wrap);

    if ms.description.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, ms.description).text_size(13.0).text_color(p.secondary)
        );
    }

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:multi-select");
    let items: kui::FormOption[5] = [
        kui::FormOption { value: "type", label: kui::tr(ui, "Typography", "排版") },
        kui::FormOption { value: "motion", label: kui::tr(ui, "Motion", "动效") },
        kui::FormOption { value: "layout", label: kui::tr(ui, "Layout", "布局") },
        kui::FormOption { value: "color", label: kui::tr(ui, "Color", "色彩") },
        kui::FormOption { value: "accessibility", label: kui::tr(ui, "Accessibility", "无障碍") },
    ];

    var ms = new("focus-areas", kui::tr(ui, "Focus areas", "评审重点"), kui::tr(ui, "Search options…", "搜索选项…"))
        .with_description(kui::tr(ui, "Pick the areas to include in the review.", "选择要纳入评审的领域。"));
    ms.search.set_text(ui.read_text_state(sid, ""));
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            ms.open = rs.bool_val;
            ms.selected_mask = (rs.int_val & 0xFFFF) as u64;
            ms.active_row = (rs.int_val >> 16) & 0xFF;
        } else {
            rs.initialized = true;
            rs.bool_val = false;
            rs.int_val = 2; // "motion"
        }
    }

    let el, _ = ms.render(ui, items);
    ui.write_text_state(sid, ms.search.text_value());
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = ms.open;
        rs.int_val = ((ms.selected_mask & 0xFFFF) as i64) | ((max(0, ms.active_row) & 0xFF) << 16);
    }

    let w_cap = min(538.0, max(1.0, ui.viewport_w - 16.0));
    kui_ui::div(ui)
        .w(w_cap).max_w(538.0).min_h(130.0)
        .flex_col().justify_start()
        .child(el)
}
