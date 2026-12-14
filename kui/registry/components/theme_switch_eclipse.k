// ThemeSwitch (Eclipse) — Theme switch with elliptical eclipse stage transition.
// Source-to-source pure-K port of KUI host.rs `theme-switch-eclipse` & theme_switch.rs.

namespace kui_theme_switch_eclipse;

import engine.state;
import engine.element;
import components.theme_switch;

struct State {
    inner: kui_theme_switch::ThemeSwitch,
}

fn new(id: const u8[:] = "theme-switch-eclipse") -> State {
    State { inner: kui_theme_switch::new(id, kui_theme_switch::ThemeTransition.Eclipse, true) }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let el, _ = st.inner.render(ui);
    el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    kui_theme_switch::render_stage(ui, "theme-switch-eclipse", kui_theme_switch::ThemeTransition.Eclipse)
}
