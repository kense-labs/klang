// Select — A single-choice field with directional value transitions,
// floating overlay listbox, and keyboard navigation.
// Source-to-source pure-K port of KUI registry/src/components/select.rs,
// primitives/picker.rs, and apps/story/src/family_story/workspace.rs.

namespace kui_select;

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
import primitives.picker;

struct SelectStyle {}

struct SelectionChanged {
    value: const u8[:] = "",
    index: i64 = -1,
    changed: bool = false,
}

struct Select {
    id_str: const u8[:],
    label: const u8[:],
    placeholder: const u8[:],
    description: const u8[:] = "",
    selected: i64 = 0,
    prev_selected: i64 = 0,
    active_row: i64 = 0,
    open: bool = false,
    disabled: bool = false,
    swap_dir: f32 = 1.0,
}

fn new(id: const u8[:] = "team", label: const u8[:] = "Team", placeholder: const u8[:] = "Select an option") -> Select {
    Select {
        id_str: id,
        label: label,
        placeholder: placeholder,
        description: "",
        selected: 0,
        prev_selected: 0,
        active_row: 0,
        open: false,
        disabled: false,
        swap_dir: 1.0,
    }
}

fn with_description(s: Select, desc: const u8[:]) -> Select {
    Select { description: desc, ..s }
}

fn render(s: Select&, ui: kui_ui::Ui&, options: const kui::PickerOption[:]) -> kui_ui::El, SelectionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(s.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");
    let list_id = kui_ui::eid_child(base, "listbox");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = SelectionChanged {};

    if !s.disabled && ui.was_clicked(trig_id) {
        s.open = !s.open;
        if s.open { s.active_row = if s.selected >= 0 { s.selected } else { 0 }; }
    }
    if s.open && ui.key_pressed_named("Escape") {
        s.open = false;
    }

    if s.open && options.len > 0 {
        if ui.key_pressed_named("Down") {
            s.active_row = (s.active_row + 1) % options.len;
        } else if ui.key_pressed_named("Up") {
            s.active_row = (s.active_row + options.len - 1) % options.len;
        } else if ui.key_pressed_named("Return") && s.active_row >= 0 && s.active_row < options.len {
            if !options[s.active_row].disabled {
                if s.selected != s.active_row {
                    s.swap_dir = if s.active_row < s.selected { -1.0 } else { 1.0 };
                    s.prev_selected = s.selected;
                    s.selected = s.active_row;
                    { let rs .= ui.state_of(anim_id); rs.clock.restart(rm); }
                    ev = SelectionChanged { value: options[s.active_row].value, index: s.active_row, changed: true };
                }
                s.open = false;
            }
        }
        for i in 0..options.len {
            let oid = kui_ui::eid_child(list_id, options[i].value);
            if !options[i].disabled && ui.is_hovered(oid) {
                s.active_row = i;
            }
            if !options[i].disabled && ui.was_clicked(oid) {
                if s.selected != i {
                    s.swap_dir = if i < s.selected { -1.0 } else { 1.0 };
                    s.prev_selected = s.selected;
                    s.selected = i;
                    { let rs .= ui.state_of(anim_id); rs.clock.restart(rm); }
                    ev = SelectionChanged { value: options[i].value, index: i, changed: true };
                }
                s.open = false;
            }
        }
    }

    var open_t: f32 = if s.open { 1.0 } else { 0.0 };
    var swap_t: f32 = 1.0;
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(open_t);
        }
        rs.primary_slide.duration(if s.open { 1.0 } else { 0.0 }, 0.18, rm);
        let o_raw, oa = rs.primary_slide.value(rm);
        open_t = kui_ui::clamp01(o_raw);
        let age, ca = rs.clock.time(0.24, rm);
        swap_t = if ca { kui_ui::ease(age / 0.24) } else { 1.0 };
        anim_active = oa || ca;
    }
    if anim_active { ui.request_animation_frame(); }

    let has_sel = s.selected >= 0 && s.selected < options.len;
    let cur_lbl: const u8[:] = if has_sel { options[s.selected].label } else { s.placeholder };
    let old_lbl: const u8[:] = if s.prev_selected >= 0 && s.prev_selected < options.len {
        options[s.prev_selected].label
    } else {
        cur_lbl
    };

    var val_slot = kui_ui::div(ui)
        .relative().flex_1().min_w(0.0).h(20.0).overflow_hidden()
        .flex_row().items_center()
        .child(
            kui_ui::div(ui).relative().top((1.0 - swap_t) * 6.0 * s.swap_dir).opacity(swap_t)
                .child(
                    kui_ui::text_el(ui, cur_lbl)
                        .text_size(14.0).font_medium()
                        .text_color(if has_sel { p.ink } else { p.faint })
                        .whitespace_nowrap()
                )
        );
    if swap_t < 0.99 {
        val_slot = val_slot.child(
            kui_ui::div(ui).absolute().left(0.0).top(-6.0 * swap_t * s.swap_dir).opacity(1.0 - swap_t)
                .child(kui_ui::text_el(ui, old_lbl).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    let trig_hov = !s.disabled && !s.open && ui.is_hovered(trig_id);
    let trig = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.ComboBox)
        .aria_label(s.label)
        .expanded(s.open)
        .tab_index(if s.disabled { -1 } else { 0 })
        .disabled(s.disabled)
        .w_full().h(44.0).px_pad(12.0)
        .rounded(r).bg(p.panel)
        .border_1().border_color(if s.open { p.ink } else if trig_hov { p.faint } else { p.line })
        .flex_row().items_center().justify_between().gap(8.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(val_slot)
        .child(kui::glyph_icon(ui, if s.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.secondary));

    var anchor_wrap = kui_ui::div(ui)
        .relative().w_full().mt(7.0)
        .child(trig);

    if s.open || open_t > 0.01 {
        var panel = kui_ui::div(ui)
            .id_u64(list_id)
            .role(kgpui::Role.ListBox)
            .aria_label(s.label)
            .w_full().p(4.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_md()
            .opacity(open_t)
            .flex_col().gap(2.0);

        for i in 0..options.len {
            let opt = options[i];
            let oid = kui_ui::eid_child(list_id, opt.value);
            let is_sel = i == s.selected;
            let is_act = i == s.active_row;
            var row = kui_ui::div(ui)
                .id_u64(oid)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(opt.label)
                .selected(is_sel)
                .tab_index(if opt.disabled { -1 } else { 0 })
                .disabled(opt.disabled)
                .w_full().h(36.0).px_pad(10.0)
                .rounded(max(4.0, r - 2.0))
                .bg(if is_act || is_sel { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row().items_center().justify_between().gap(8.0)
                .cursor_pointer().focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, opt.label)
                        .text_size(14.0).font_medium()
                        .text_color(if opt.disabled { p.faint } else { p.ink })
                        .whitespace_nowrap()
                );
            if is_sel {
                row = row.child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.ink));
            }
            panel = panel.child(row);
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
        .flex_col()
        .child(kui_ui::text_el(ui, s.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(anchor_wrap);

    if s.description.len > 0 {
        root = root.child(
            kui_ui::div(ui).w_full().mt(8.0)
                .child(kui_ui::text_el(ui, s.description).text_size(13.0).text_color(p.secondary))
        );
    }
    if s.disabled { root = root.opacity(0.55); }

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:select");
    let options: kui::PickerOption[3] = [
        kui::PickerOption { value: "design", label: kui::tr(ui, "Design", "设计") },
        kui::PickerOption { value: "engineering", label: kui::tr(ui, "Engineering", "工程") },
        kui::PickerOption { value: "research", label: kui::tr(ui, "Research", "研究") },
    ];

    var sel = new("team", kui::tr(ui, "Team", "团队"), kui::tr(ui, "Select an option", "选择一项"))
        .with_description(kui::tr(ui, "Choose the team that owns this work.", "选择负责这项工作的团队。"));

    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            sel.open = rs.bool_val;
            sel.selected = rs.int_val & 0xF;
            sel.prev_selected = (rs.int_val >> 4) & 0xF;
            sel.active_row = (rs.int_val >> 8) & 0xF;
            sel.swap_dir = if rs.float_val < 0.0 { -1.0 } else { 1.0 };
        } else {
            rs.initialized = true;
            rs.bool_val = false;
            rs.int_val = 0;
            rs.float_val = 1.0;
        }
    }

    let el, _ = sel.render(ui, options);
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = sel.open;
        rs.int_val = (sel.selected & 0xF)
            | ((sel.prev_selected & 0xF) << 4)
            | ((sel.active_row & 0xF) << 8);
        rs.float_val = sel.swap_dir;
    }

    let w_cap = min(538.0, min(ui.viewport_w * 0.86, max(1.0, ui.viewport_w - 32.0)));
    kui_ui::div(ui)
        .w(w_cap).max_w(538.0).pb(32.0)
        .flex_col().items_stretch().justify_start()
        .child(el)
}
