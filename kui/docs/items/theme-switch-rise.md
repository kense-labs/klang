# Rise theme transition

Reveal the new theme from the bottom.

## Install

```bash
kui add theme-switch-rise
```

Use `kui::` imports with the crate or `ui::` imports with copied source. Initialize KUI with `kui::init(cx)` before opening the window.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.theme_switch_rise;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_theme_switch_rise::new("theme-switch-rise");
    kui_theme_switch_rise::render(state, ui)
}
```

The subscription above applies the theme. Animate the containing surface in the host when needed. `ThemeChange` carries `next`, `mode` and `trigger` bounds in window coordinates.

## Interaction and motion

The sun and moon use the same center throughout the transition. The optional icon-only form uses a 38px square trigger. The accessible name defaults to the next theme. Override it with `with_accessible_label`. Press Enter or Space to activate. The KUI website uses a 360ms document transition. Reduced motion applies the theme immediately.
