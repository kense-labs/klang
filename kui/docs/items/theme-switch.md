# Theme switcher

Switch the document theme. Compare Reveal, Eclipse, Split and Rise.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Library examples use `kui::` imports. Call `kui::init_theme()` before rendering the first frame.
See the [platform guide](https://github.com/kense-labs/KUI/blob/main/docs/PLATFORMS.md)
for features and host setup. Use `kui.engine.gpu` for native Metal/Vulkan/D3D12 or `kui.engine.wasm_bridge` for WebAssembly.

To own this component's source instead:

```bash
kui init
kui add theme-switch
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.theme_switch;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_theme_switch::new("theme-switch");
    kui_theme_switch::render(state, ui)
}
```

The website begins the visual change on primary pointer-down. Releasing outside the control or cancelling the gesture restores the previous theme. Keyboard activation commits once.

Mount the entity as a KUI child. The host receives the next theme and trigger bounds in window coordinates. Skip the page animation when reduced motion is selected.

Reveal wipes from the left (380ms), Eclipse expands from the center (430ms), Split opens at the center seam (390ms), and Rise moves up from the bottom (360ms).

## Interface

The control uses the theme’s `radius.md` (8px by default).

- Event: `ThemeChange { next, mode, trigger }`.
- API: `with_mode(Transition)`, `with_icon_only(bool)` (off by default) and `with_accessible_label(label)`.
- The icon-only button is 38px square. Its accessible name defaults to the localized switch label.
- The [Eclipse](./theme-switch-eclipse.md), [Split](./theme-switch-split.md) and [Rise](./theme-switch-rise.md) entries install the same control and show the corresponding host transition.
- Implementation: `registry/src/components/theme_switch.rs`.
- Preview: [English](/en/kui/components/theme-switch/) · [中文](/kui/components/theme-switch/).
