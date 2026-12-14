// ThemeSwitch (Rise) — Theme switch with bottom-up rise stage transition.
// Source-to-source pure-K port of KUI host.rs `theme-switch-rise` & theme_switch.rs.

namespace kui_theme_switch_rise;

import engine.state;
import engine.element;
import components.theme_switch;

struct State {
    inner: kui_theme_switch::ThemeSwitch,
}

fn new(id: const u8[:] = "theme-switch-rise") -> State {
    State { inner: kui_theme_switch::new(id, kui_theme_switch::ThemeTransition.Rise, true) }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let el, _ = st.inner.render(ui);
    el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    kui_theme_switch::render_stage(ui, "theme-switch-rise", kui_theme_switch::ThemeTransition.Rise)
}
