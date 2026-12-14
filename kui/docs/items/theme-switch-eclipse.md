# Eclipse theme transition

Open the new theme with an expanding ellipse.

## Install

```bash
kui add theme-switch-eclipse
```

Use `kui::` imports with the crate or `ui::` imports with copied source. Initialize KUI with `kui::init(cx)` before opening the window.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.theme_switch_eclipse;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_theme_switch_eclipse::new("theme-switch-eclipse");
    kui_theme_switch_eclipse::render(state, ui)
}
```

The subscription above applies the theme. Animate the containing surface in the host when needed. `ThemeChange` carries `next`, `mode` and `trigger` bounds in window coordinates.

## Interaction and motion

The sun and moon use the same center throughout the transition. The accessible name defaults to the next theme. Override it with `with_accessible_label`. Press Enter or Space to activate. The KUI website uses a 430ms document transition. Reduced motion applies the theme immediately.
