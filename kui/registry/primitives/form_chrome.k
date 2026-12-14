// Shared layout and chrome helpers for KUI form controls.
// Exact 1:1 port of KUI registry/src/primitives/form_chrome.rs.

namespace kui;

import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;

fn form_col(ui: kui_ui::Ui&, gap_px: f32 = 8.0) -> kui_ui::El {
    kui_ui::div(ui).flex_col().gap(gap_px)
}

fn form_row(ui: kui_ui::Ui&, gap_px: f32 = 8.0) -> kui_ui::El {
    kui_ui::div(ui).flex_row().items_center().gap(gap_px)
}

fn form_panel(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = paint_get();
    let r = surface_radius();
    kui_ui::div(ui)
        .flex_col()
        .gap(12.0)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
}

fn form_hint(ui: kui_ui::Ui&, text: const u8[:]) -> kui_ui::El {
    let p = paint_get();
    kui_ui::text_el(ui, text).text_size(12.0).text_color(p.faint)
}

fn form_section_title(ui: kui_ui::Ui&, text: const u8[:]) -> kui_ui::El {
    let p = paint_get();
    kui_ui::text_el(ui, text).text_size(13.0).font_medium().text_color(p.ink)
}
