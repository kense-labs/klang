// Focus, activation, localization (UiLanguage / UiDirection), and monochrome vector marks.
// Exact 1:1 port of KUI registry/src/primitives/control.rs.

namespace kui;

import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;

enum UiLanguage {
    English,
    Chinese,
}

enum UiDirection {
    Ltr,
    Rtl,
}

var g_language: UiLanguage = UiLanguage.English;
var g_direction: UiDirection = UiDirection.Ltr;

fn ui_language() -> UiLanguage { g_language }
fn set_ui_language(lang: UiLanguage) { g_language = lang; }
fn ui_direction() -> UiDirection { g_direction }
fn set_ui_direction(dir: UiDirection) { g_direction = dir; }

// Bilingual selector matching the active UiLanguage global.
fn tr(en: const u8[:], zh: const u8[:]) -> const u8[:] {
    match g_language {
        Chinese => zh,
        English => en,
    }
}

fn tr(ui: const kui_ui::Ui&, en: const u8[:], zh: const u8[:]) -> const u8[:] {
    if ui.chinese || g_language == UiLanguage.Chinese { return zh; }
    en
}

fn control_surface(ui: kui_ui::Ui&, id: const u8[:], label: const u8[:]) -> kui_ui::El {
    let t = theme_global();
    let c = t.tokens.colors;
    kui_ui::div(ui)
        .id(id)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .min_h(44.0)
        .px_pad(12.0)
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(t.tokens.radius.md)
        .border_1()
        .border_color(c.border)
        .bg(c.surface)
        .text_color(c.foreground)
        .cursor_pointer()
        .focus_ring(c.focus_outline)
}

fn control_action(ui: kui_ui::Ui&, id: const u8[:], label: const u8[:]) -> kui_ui::El, bool {
    let el = control_surface(ui, id, label).text(label);
    return el, ui.was_clicked(kui_ui::eid_hash(id));
}

fn control_quiet(ui: kui_ui::Ui&, id: const u8[:], label: const u8[:]) -> kui_ui::El, bool {
    let c = theme_global().tokens.colors;
    let el = control_surface(ui, id, label)
        .border(0.0)
        .bg(kgpui::transparent_black())
        .text_size(12.0)
        .text_color(c.text_secondary)
        .text(label);
    return el, ui.was_clicked(kui_ui::eid_hash(id));
}

enum Mark {
    Hold,
    Check,
    Mic,
    Stop,
    Chevron,
    Up,
    Spark,
    Heart,
}

fn mark_svg(kind: Mark) -> const u8[:] {
    match kind {
        Hold => "<path d=\"M3 10 Q2.4 2.7 8 2.5 Q13.2 2.5 13.3 8 M4.6 13 Q6 10.5 5.5 7.5 Q8 3.5 10.5 7.5 Q11.1 10.5 9.4 14 M8 7.5 Q8.6 9.2 7.2 12.1\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.55\" stroke-linecap=\"round\"></path>",
        Check => "<path d=\"M2.3 8.1 L6.5 12 L13.8 3.6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.55\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Mic => "<path d=\"M5.4 4 Q8 -0.9 10.6 4 L10.6 7.8 Q8 12.5 5.4 7.8 Z M3.2 7.5 Q8 14.5 12.8 7.5 M8 11.4 L8 14.5 M5.5 14.5 L10.5 14.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.55\" stroke-linecap=\"round\"></path>",
        Stop => "<rect x=\"3.5\" y=\"3.5\" width=\"9\" height=\"9\" fill=\"currentColor\"></rect>",
        Chevron => "<path d=\"M4.2 6.2 L8 10 L11.8 6.2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.55\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Up => "<path d=\"M4.2 10 L8 6.2 L11.8 10\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.55\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>",
        Spark => "<path d=\"M8 1.8 L9.5 6.5 L14.2 8 L9.5 9.5 L8 14.2 L6.5 9.5 L1.8 8 L6.5 6.5 Z\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.45\" stroke-linejoin=\"round\"></path>",
        Heart => "<path d=\"M8 13.5 C8 13.5 2.4 9.8 2.4 5.8 C2.4 3.6 4.1 2.2 6 2.2 C7 2.2 7.7 2.8 8 3.5 C8.3 2.8 9 2.2 10 2.2 C11.9 2.2 13.6 3.6 13.6 5.8 C13.6 9.8 8 13.5 8 13.5 Z\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.55\" stroke-linejoin=\"round\"></path>",
    }
}

fn mark_el(ui: kui_ui::Ui&, kind: Mark, ink: kgpui::Hsla, sz: f32 = 16.0) -> kui_ui::El {
    kui_ui::svg_el(ui, mark_svg(kind), sz, 16.0, ink)
}
