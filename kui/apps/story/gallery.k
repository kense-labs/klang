// Shared KUI Button gallery view used by native, web, and smoke hosts.
// Exact 1:1 port of KUI apps/story/src/gallery.rs.

namespace kui_story;

import std;
import kui.engine.color;
import kui.engine.style;
import kui.engine.state;
import kui.engine.element;
import kui.foundation.tokens;
import kui.foundation.theme;
import kui.primitives.sizing;
import kui.components.button.style;
import kui.components.button.button;

struct ButtonGallery {
    clicks: i64 = 0,
}

fn gallery_new() -> ButtonGallery {
    ButtonGallery { clicks: 0 }
}

fn render_gallery(g: ButtonGallery&, ui: kui_ui::Ui&) -> kui_ui::El {
    let theme = kui::theme_global();
    let c = theme.tokens.colors;
    let clicks_label = str("Clicked ", g.clicks);
    let motion_label = if theme.reduced_motion { "Motion: off" } else { "Motion: on" };

    let b_primary, _ = kui::button("primary").primary().label("Primary").render(ui);
    let b_secondary, _ = kui::button("secondary").secondary().label("Secondary").render(ui);
    let b_ghost, _ = kui::button("ghost").ghost().label("Ghost").render(ui);
    let b_danger, _ = kui::button("danger").danger().label("Danger").render(ui);
    let b_sm, _ = kui::button("sm").secondary().with_size(kui::Size.Sm).label("Small").render(ui);
    let b_lg, _ = kui::button("lg").primary().with_size(kui::Size.Lg).label("Large").render(ui);
    let b_loading, _ = kui::button("loading").primary().loading(true).label("Loading").render(ui);
    let b_disabled, _ = kui::button("disabled").secondary().disabled(true).label("Disabled").render(ui);
    let b_click, clicked = kui::button("click").primary().label(clicks_label).render(ui);
    if clicked { g.clicks += 1; }

    let b_theme, toggle_theme = kui::button("theme").secondary().label("Toggle theme").render(ui);
    if toggle_theme {
        kui::theme_global_mut().toggle_mode();
        kui::sync_theme_to_ui(ui);
    }
    let b_motion, toggle_motion = kui::button("motion").ghost().label(motion_label).render(ui);
    if toggle_motion {
        let tm .= kui::theme_global_mut();
        tm.reduced_motion = !tm.reduced_motion;
        kui::sync_theme_to_ui(ui);
    }

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .gap(16.0)
        .p(24.0)
        .bg(c.background)
        .child(kui_ui::text_el(ui, "KUI").text_size(22.0).font_semibold().text_color(c.foreground))
        .child(
            kui_ui::text_el(ui, "Button MVP — native desktop and WASM web share this source")
                .text_size(14.0)
                .text_color(c.text_secondary)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(b_primary)
                .child(b_secondary)
                .child(b_ghost)
                .child(b_danger)
                .child(b_sm)
                .child(b_lg)
                .child(b_loading)
                .child(b_disabled)
                .child(b_click)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(b_theme)
                .child(b_motion)
        )
}
