// Combobox — An editable, filterable single-choice field backed by KUI Editor
// with live keyword filtering, floating overlay listbox, and keyboard selection.
// Source-to-source pure-K port of KUI registry/src/components/combobox.rs,
// primitives/picker.rs, and apps/story/src/family_story/workspace.rs.

namespace kui_combobox;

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
import primitives.picker;

struct ComboboxStyle {}

struct SelectionChanged {
    value: const u8[:] = "",
    index: i64 = -1,
    changed: bool = false,
}

struct Combobox {
    id_str: const u8[:],
    label: const u8[:],
    placeholder: const u8[:],
    description: const u8[:] = "",
    editor: kui::Editor,
    selected: i64 = 0,
    active_row: i64 = 0,
    open: bool = false,
    disabled: bool = false,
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

fn new(id: const u8[:] = "owner", label: const u8[:] = "Owner", placeholder: const u8[:] = "Search or select…") -> Combobox {
    let ed_id = str(id, "-ed");
    let ed = kui::editor_new(ed_id, kui::InputMode.Single, placeholder);
    Combobox {
        id_str: id,
        label: label,
        placeholder: placeholder,
        description: "",
        editor: ed,
        selected: 0,
        active_row: 0,
        open: false,
        disabled: false,
    }
}

fn render(cb: Combobox&, ui: kui_ui::Ui&, options: const kui::PickerOption[:]) -> kui_ui::El, SelectionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(cb.id_str);
    let shell_id = kui_ui::eid_child(base, "shell");
    let toggle_id = kui_ui::eid_child(base, "toggle");
    let list_id = kui_ui::eid_child(base, "listbox");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = SelectionChanged {};
    cb.editor.disabled = cb.disabled;

    if !cb.disabled && ui.was_clicked(toggle_id) {
        cb.open = !cb.open;
        if cb.open {
            cb.editor.set_text("");
            ui.set_focus(cb.editor.id, false);
        }
    } else if !cb.disabled && (ui.was_clicked(shell_id) || ui.was_clicked(cb.editor.id)) {
        if !cb.open {
            cb.open = true;
            cb.editor.set_text("");
        }
        ui.set_focus(cb.editor.id, false);
    }

    let ed_ev = cb.editor.handle_input(ui);
    if ed_ev == kui::EditEvent.Changed {
        if !cb.open { cb.open = true; }
        cb.active_row = 0;
    } else if ed_ev == kui::EditEvent.Cancelled || (cb.open && ui.key_pressed_named("Escape")) {
        cb.open = false;
        cb.editor.set_text("");
    }

    let query = trim(cb.editor.text_value());
    var visible: i64[..16] = [];
    for i in 0..options.len {
        let opt = options[i];
        if query.len == 0
            || contains_ci(opt.label, query)
            || contains_ci(opt.value, query)
            || contains_ci(opt.keywords, query)
        {
            if visible.len < 16 { visible.push(i); }
        }
    }
    if visible.len == 0 {
        cb.active_row = -1;
    } else if cb.active_row < 0 || cb.active_row >= visible.len {
        cb.active_row = 0;
    }

    if cb.open && visible.len > 0 {
        if ui.key_pressed_named("Down") {
            cb.active_row = (cb.active_row + 1) % visible.len;
        } else if ui.key_pressed_named("Up") {
            cb.active_row = (cb.active_row + visible.len - 1) % visible.len;
        } else if (ed_ev == kui::EditEvent.Submitted || ui.key_pressed_named("Return")) && cb.active_row >= 0 {
            let pick_i = visible[cb.active_row];
            if !options[pick_i].disabled {
                cb.selected = pick_i;
                cb.open = false;
                cb.editor.set_text("");
                ev = SelectionChanged { value: options[pick_i].value, index: pick_i, changed: true };
            }
        }
        for row_i in 0..visible.len {
            let opt_i = visible[row_i];
            let oid = kui_ui::eid_child(list_id, options[opt_i].value);
            if !options[opt_i].disabled && ui.is_hovered(oid) {
                cb.active_row = row_i;
            }
            if !options[opt_i].disabled && ui.was_clicked(oid) {
                cb.selected = opt_i;
                cb.open = false;
                cb.editor.set_text("");
                ev = SelectionChanged { value: options[opt_i].value, index: opt_i, changed: true };
            }
        }
    }

    var open_t: f32 = if cb.open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(open_t);
        }
        rs.primary_slide.duration(if cb.open { 1.0 } else { 0.0 }, 0.18, rm);
        let o_raw, oa = rs.primary_slide.value(rm);
        open_t = kui_ui::clamp01(o_raw);
        anim_active = oa;
    }
    if anim_active { ui.request_animation_frame(); }

    let focused = ui.is_focused(cb.editor.id);
    let has_sel = cb.selected >= 0 && cb.selected < options.len;
    let shown_txt: const u8[:] = if cb.open {
        if cb.editor.text_value().len > 0 { cb.editor.text_value() } else { cb.placeholder }
    } else if has_sel {
        options[cb.selected].label
    } else {
        cb.placeholder
    };
    let is_placeholder = (cb.open && cb.editor.text_value().len == 0) || (!cb.open && !has_sel);

    var ed_box = kui_ui::div(ui)
        .id_u64(cb.editor.id)
        .role(kgpui::Role.ComboBox)
        .aria_label(cb.label)
        .expanded(cb.open)
        .tab_index(if cb.disabled { -1 } else { 0 })
        .disabled(cb.disabled)
        .flex_1().min_w(0.0).h_full().overflow_hidden()
        .flex_row().items_center()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, shown_txt)
                .text_size(14.0)
                .text_color(if is_placeholder { p.faint } else { p.ink })
                .whitespace_nowrap()
        );
    if focused && cb.open && !cb.disabled {
        ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(17.0).ml(1.0).bg(p.bright));
    }

    let chev_btn = kui_ui::div(ui)
        .id_u64(toggle_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Show options", "展开选项"))
        .tab_index(-1)
        .size(28.0).flex_none().rounded(max(4.0, r - 2.0)).hover_bg(p.hover)
        .flex_row().items_center().justify_center().cursor_pointer()
        .child(kui::glyph_icon(ui, if cb.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.secondary));

    let hovered = !cb.disabled && !cb.open && !focused && ui.is_hovered(shell_id);
    let shell = kui_ui::div(ui)
        .id_u64(shell_id)
        .w_full().h(44.0).px_pad(12.0)
        .rounded(r).bg(p.panel)
        .border_1().border_color(if cb.open || focused { p.ink } else if hovered { p.faint } else { p.line })
        .flex_row().items_center().gap(8.0)
        .cursor_text()
        .child(ed_box)
        .child(chev_btn);

    var anchor_wrap = kui_ui::div(ui)
        .relative().w_full().mt(7.0)
        .child(shell);

    if cb.open || open_t > 0.01 {
        var panel = kui_ui::div(ui)
            .id_u64(list_id)
            .role(kgpui::Role.ListBox)
            .aria_label(cb.label)
            .w_full().p(4.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_md()
            .opacity(open_t)
            .flex_col().gap(2.0);

        for row_i in 0..visible.len {
            let opt_i = visible[row_i];
            let opt = options[opt_i];
            let oid = kui_ui::eid_child(list_id, opt.value);
            let is_sel = opt_i == cb.selected;
            let is_act = row_i == cb.active_row;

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

        if visible.len == 0 {
            panel = panel.child(
                kui_ui::div(ui).p(12.0).flex_row().items_center()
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
        .flex_col()
        .child(kui_ui::text_el(ui, cb.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(anchor_wrap);

    if cb.description.len > 0 {
        root = root.child(
            kui_ui::div(ui).w_full().mt(8.0)
                .child(kui_ui::text_el(ui, cb.description).text_size(13.0).text_color(p.secondary))
        );
    }
    if cb.disabled { root = root.opacity(0.55); }

    return root, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:combobox");
    let options: kui::PickerOption[3] = [
        kui::PickerOption { value: "emma", label: kui::tr(ui, "Emma Collins", "艾玛·柯林斯"), keywords: "emma" },
        kui::PickerOption { value: "marcus", label: kui::tr(ui, "Marcus Johnson", "马库斯·约翰逊"), keywords: "marcus" },
        kui::PickerOption { value: "ava", label: kui::tr(ui, "Ava Mitchell", "艾娃·米切尔"), keywords: "ava" },
    ];

    var cb = new("owner", kui::tr(ui, "Owner", "负责人"), kui::tr(ui, "Search or select…", "搜索或选择…"));
    cb.editor.set_text(ui.read_text_state(sid, ""));
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            cb.open = rs.bool_val;
            cb.selected = rs.int_val & 0xF;
            cb.active_row = (rs.int_val >> 4) & 0xF;
        } else {
            rs.initialized = true;
            rs.bool_val = false;
            rs.int_val = 0; // "emma"
        }
    }

    let el, _ = cb.render(ui, options);
    ui.write_text_state(sid, cb.editor.text_value());
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = cb.open;
        rs.int_val = (cb.selected & 0xF) | ((max(0, cb.active_row) & 0xF) << 4);
    }

    let w_cap = min(538.0, min(ui.viewport_w * 0.86, max(1.0, ui.viewport_w - 32.0)));
    kui_ui::div(ui)
        .w(w_cap).max_w(538.0).pb(32.0)
        .flex_col().items_stretch().justify_start()
        .child(el)
}
