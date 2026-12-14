# Select

Choose one value from a short list.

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
kui add select
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.select;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_select::new("select");
    kui_select::render(state, ui)
}
```

Option values are stable identifiers. Subscribe to SelectionChanged for user selections.

## Interaction

Open with Enter, Space or Down. Arrow keys skip disabled rows. Escape retains the current value. The shown value rolls up or down according to the option order.

- Event: `SelectionChanged`.
- Preview: [English](/en/kui/components/select/) · [中文](/kui/components/select/).
