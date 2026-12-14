// Shared navigation panels, labels, pills, and Fold animated disclosure.
// Exact 1:1 port of KUI registry/src/primitives/nav.rs.

namespace kui;

import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;

struct NavFold {
    open: bool = false,
    slide: kui_ui::Slide = kui_ui::Slide {},
}

fn nav_fold_new(open: bool = false) -> NavFold {
    NavFold { open: open, slide: kui_ui::slide_new(if open { 1.0 } else { 0.0 }) }
}

fn set_open(f: NavFold&, open: bool) {
    if f.open == open { return; }
    f.open = open;
    f.slide.duration(if open { 1.0 } else { 0.0 }, 0.22, disabled_motion());
}

fn nav_panel(ui: kui_ui::Ui&) -> kui_ui::El {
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

fn nav_label(ui: kui_ui::Ui&, s: const u8[:]) -> kui_ui::El {
    let p = paint_get();
    kui_ui::text_el(ui, s).text_size(13.0).font_medium().text_color(p.secondary)
}
