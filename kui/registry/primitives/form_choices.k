// Shared selection choices primitive powering Select, Combobox, MultiSelect,
// RadioGroup, ChipGroup, and SegmentedControl.
// Exact 1:1 port of KUI registry/src/primitives/form_choices.rs.

namespace kui;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.motion;
import engine.element;
import foundation.theme;
import .family;
import .glyph;

struct FormOption {
    value: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    disabled: bool = false,
}

enum ChoiceArrangement {
    RadioList,
    Chips,
    Segmented,
    SelectMenu,
    MultiList,
}

// Single-select groups have one tab stop. Arrow keys move selection and
// focus together, wrapping past disabled choices in either direction.
fn single_choice(ui: kui_ui::Ui&, base: u64, options: const FormOption[:], selected: i64&) -> f32, bool {
    let before = selected;
    var focused: i64 = -1;
    for i in 0..options.len {
        if options[i].disabled { continue; }
        let eid = kui_ui::eid_index(base, i);
        if ui.was_clicked(eid) { selected = i; }
        if ui.is_focused(eid) { focused = i; }
    }
    if focused >= 0 {
        let next = ui.key_pressed_named("Down") || ui.key_pressed_named("Right");
        let prev = ui.key_pressed_named("Up") || ui.key_pressed_named("Left");
        if next || prev {
            let delta: i64 = if next { 1 } else { -1 };
            for _ in 0..options.len {
                focused = (focused + delta + options.len) % options.len;
                if !options[focused].disabled {
                    selected = focused;
                    ui.set_focus(kui_ui::eid_index(base, focused), true);
                    break;
                }
            }
        }
    }
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(base);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide.reset(selected);
    }
    st.primary_slide.duration(selected, 0.42, rm);
    let pos, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    return pos, before != selected;
}

fn choice_item(ui: kui_ui::Ui&, eid: u64, option: FormOption, on: bool, tab: bool) -> kui_ui::El {
    let p = paint_get();
    var item = kui_ui::div(ui).id_u64(eid).role(kgpui::Role.RadioButton)
        .aria_label(option.label).checked(on).disabled(option.disabled)
        .tab_index(if tab && !option.disabled { 0 } else { -1 })
        .rounded(surface_radius()).focus_ring(p.focus).flex_row().items_center()
        .font_medium().text_size(14.0).line_height(19.6).text_color(if on { p.ink } else { p.secondary });
    if option.disabled { return item.opacity(0.45); }
    item.cursor_pointer()
}

fn choice_tab(options: const FormOption[:], index: i64) -> i64 {
    if index >= 0 && index < options.len && !options[index].disabled { return index; }
    for i in 0..options.len { if !options[i].disabled { return i; } }
    -1
}

fn render_radio_group(
    ui: kui_ui::Ui&, id_prefix: const u8[:], options: const FormOption[:],
    selected_idx: i64&, title: const u8[:] = "",
) -> kui_ui::El, bool {
    let p = paint_get();
    let base = kui_ui::eid_hash(id_prefix);
    let pos, changed = single_choice(ui, base, options, selected_idx);
    let active = choice_tab(options, selected_idx);
    var root = kui_ui::div(ui).id_u64(base).role(kgpui::Role.RadioGroup)
        .aria_label(if title.len > 0 { title } else { id_prefix })
        .w_full().max_w(380.0).flex_col().gap(8.0);
    if title.len > 0 {
        root = root.child(kui_ui::text_el(ui, title).text_size(14.0).line_height(20.0).text_color(p.ink));
    }
    var rows = kui_ui::div(ui).relative().w_full().flex_col().gap(4.0);
    if selected_idx >= 0 && selected_idx < options.len {
        rows = rows.child(kui_ui::div(ui).absolute().left(0.0).right(0.0).top(64.0 * pos)
            .h(60.0).rounded(surface_radius()).bg(p.hover).border_1().border_color(p.faint));
    }
    let rm = disabled_motion() || ui.reduced_motion;
    for i in 0..options.len {
        let opt = options[i];
        let eid = kui_ui::eid_index(base, i);
        let on = i == selected_idx;
        let target: f32 = if on { 1.0 } else { 0.0 };
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(target);
        }
        st.primary_slide.duration(target, 0.26, rm);
        let v, moving = st.primary_slide.value(rm);
        if moving { ui.request_animation_frame(); }
        let val = kui_ui::clamp01(v);
        let dot = kui_ui::div(ui).size(18.0).flex_none().rounded_full()
            .border_1().border_color(if on { p.bright } else { p.faint })
            .flex_row().items_center().justify_center()
            .child(kui_ui::div(ui).size(10.0 * (0.4 + 0.6 * val)).rounded_full().bg(p.bright.opacity(val)));
        var label = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
            .child(kui_ui::text_el(ui, opt.label));
        if opt.description.len > 0 {
            label = label.child(kui_ui::text_el(ui, opt.description).text_size(12.0).line_height(17.0).text_color(p.faint));
        }
        rows = rows.child(choice_item(ui, eid, opt, on, active == i)
            .w_full().h(60.0).flex_none().px_pad(12.0).gap(10.0)
            .border_1().border_color(p.line.opacity(1.0 - val)).hover_bg(p.hover.opacity(0.4))
            .child(dot).child(label));
    }
    return root.child(rows), changed;
}

fn render_segmented_control(
    ui: kui_ui::Ui&, id_prefix: const u8[:], options: const FormOption[:],
    selected_idx: i64&, capsule: bool = false, title: const u8[:] = "",
) -> kui_ui::El, bool {
    let p = paint_get();
    let r = if capsule { 9999.0 } else { surface_radius() };
    let base = kui_ui::eid_hash(id_prefix);
    let pos, changed = single_choice(ui, base, options, selected_idx);
    let active = choice_tab(options, selected_idx);
    let width = min(222.0, max(8.0, ui.viewport_w - 16.0));
    var track = kui_ui::div(ui).id_u64(base).role(kgpui::Role.RadioGroup)
        .aria_label(if title.len > 0 { title } else { id_prefix })
        .relative().w(width).h(44.0).flex_none().flex_row().items_center().gap(2.0)
        .p(4.0).rounded(r).bg(p.tray);
    if options.len > 0 {
        let stride = (width - 8.0) / options.len;
        track = track.child(kui_ui::div(ui).absolute().top(4.0).left(4.0 + pos * stride)
            .w(stride).h(36.0).rounded(r).bg(p.panel).shadow_sm());
    }
    for i in 0..options.len {
        let item = choice_item(ui, kui_ui::eid_index(base, i), options[i], selected_idx == i, active == i)
            .flex_1().min_w_0().h(36.0).rounded(r).justify_center()
            .child(kui_ui::text_el(ui, options[i].label).whitespace_nowrap());
        track = track.child(item);
    }
    return track, changed;
}

fn render_chip_group(
    ui: kui_ui::Ui&,
    id_prefix: const u8[:],
    options: const FormOption[:],
    selected_mask: u64&,
) -> kui_ui::El, bool {
    let p = paint_get();
    let r = surface_radius();
    var changed = false;
    var row = kui_ui::div(ui).flex_row().flex_wrap().gap(8.0);
    for i in 0..options.len {
        let opt = options[i];
        let bit: u64 = 1 << ((i % 63) as u64);
        let is_sel = (selected_mask & bit) != 0;
        let item_id = kui_ui::eid_index(kui_ui::eid_hash(id_prefix), i);
        if !opt.disabled && ui.was_clicked(item_id) {
            selected_mask ^= bit;
            changed = true;
        }
        let chip = kui_ui::div(ui)
            .id_u64(item_id)
            .role(kgpui::Role.Button)
            .aria_label(opt.label)
            .tab_index(0)
            .h(34.0)
            .px_pad(12.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .rounded(r)
            .bg(if is_sel { p.bright } else { p.panel })
            .border_1()
            .border_color(if is_sel { p.bright } else { p.line })
            .cursor_pointer()
            .focus_ring(p.focus)
            .when(is_sel) { it.child(glyph_icon(ui, Glyph.Check, 13.0, p.inverse)) }
            .child(
                kui_ui::text_el(ui, opt.label)
                    .text_size(13.0)
                    .font_medium()
                    .text_color(if is_sel { p.inverse } else { p.ink })
                    .whitespace_nowrap()
            );
        row = row.child(chip);
    }
    return row, changed;
}
