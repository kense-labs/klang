// ThemeSwitch (Split) — Theme switch with vertical center-out split stage transition.
// Source-to-source pure-K port of KUI host.rs `theme-switch-split` & theme_switch.rs.

namespace kui_theme_switch_split;

import engine.state;
import engine.element;
import components.theme_switch;

struct State {
    inner: kui_theme_switch::ThemeSwitch,
}

fn new(id: const u8[:] = "theme-switch-split") -> State {
    State { inner: kui_theme_switch::new(id, kui_theme_switch::ThemeTransition.Split, true) }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let el, _ = st.inner.render(ui);
    el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    kui_theme_switch::render_stage(ui, "theme-switch-split", kui_theme_switch::ThemeTransition.Split)
}
