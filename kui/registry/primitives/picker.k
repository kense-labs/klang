// Shared filterable picker primitive for Select, Combobox, ModelPicker, and EmojiPicker.
// Exact 1:1 port of KUI registry/src/primitives/picker.rs.

namespace kui;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;
import .glyph;

struct PickerOption {
    value: const u8[:],
    label: const u8[:],
    meta: const u8[:] = "",
    keywords: const u8[:] = "",
    disabled: bool = false,
}

fn render_picker_options(
    ui: kui_ui::Ui&,
    picker_id: const u8[:],
    options: const PickerOption[:],
    selected_value: const u8[:],
    query: const u8[:],
) -> kui_ui::El, i64 {
    let p = paint_get();
    let r = surface_radius();
    let base = kui_ui::eid_hash(picker_id);
    var picked: i64 = -1;
    var shown: i64 = 0;

    var list = kui_ui::div(ui)
        .role(kgpui::Role.ListBox)
        .flex_col()
        .gap(2.0)
        .p(4.0)
        .w_full()
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line);

    for i in 0..options.len {
        let opt = options[i];
        if query.len > 0 && find(opt.label, query) < 0 && find(opt.keywords, query) < 0 && find(opt.value, query) < 0 {
            continue;
        }
        shown += 1;
        let eid = kui_ui::eid_child(base, opt.value);
        let is_sel = opt.value == selected_value;
        if !opt.disabled && ui.was_clicked(eid) {
            picked = i;
        }
        let row = kui_ui::div(ui)
            .id_u64(eid)
            .role(kgpui::Role.ListBoxOption)
            .aria_label(opt.label)
            .selected(is_sel)
            .tab_index(if opt.disabled { -1 } else { 0 })
            .disabled(opt.disabled)
            .flex_row()
            .items_center()
            .justify_between()
            .h(34.0)
            .px_pad(10.0)
            .rounded(max(4.0, r - 2.0))
            .bg(if is_sel { p.hover } else { kgpui::transparent_black() })
            .when(!opt.disabled && !is_sel) { it.hover_bg(p.hover) }
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::div(ui)
                    .flex_row().items_center().gap(8.0)
                    .child(kui_ui::text_el(ui, opt.label).text_size(13.0).font_medium().text_color(if opt.disabled { p.faint } else { p.ink }))
                    .when(opt.meta.len > 0) {
                        it.child(kui_ui::text_el(ui, opt.meta).text_size(12.0).text_color(p.faint))
                    }
            )
            .when(is_sel) { it.child(glyph_icon(ui, Glyph.Check, 14.0, p.bright)) };
        list = list.child(row);
    }
    if shown == 0 {
        list = list.child(
            kui_ui::div(ui).p(12.0).flex_row().justify_center()
                .child(kui_ui::text_el(ui, "No matches").text_size(13.0).text_color(p.faint))
        );
    }
    return list, picked;
}
