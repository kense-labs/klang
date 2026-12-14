# Tooltip

Reveal a short explanation on hover or keyboard focus.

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
kui add tooltip
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tooltip;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tooltip::new("tooltip");
    kui_tooltip::render(state, ui)
}
```

## Interaction

Hover or focus the icon. Escape dismisses the hint.

## API

`new` · `(name, text, &mut App) → Tooltip`

Supply both an accessible name and a short explanation.

Event: `—`.

## Motion

Waits 250ms on pointer intent. A 3px rise and separate opacity channel preserve reversal; reduced motion retains a 90ms fade.

Desktop GPU and web use the exact same pure K KUI component.
