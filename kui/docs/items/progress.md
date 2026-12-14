# Progress

Display measured completion or an indeterminate operation.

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
kui add progress
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.progress;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_progress::new("progress");
    kui_progress::render(state, ui)
}
```

## Interaction

Pass a fraction from zero to one, or None for indeterminate work.

## API

`set_value` · `Option<f32>`

Pass a fraction from zero to one, or None for indeterminate work.

## Motion

The label follows the same spring as the fill. The completion color and check follow the advance.

Desktop GPU and web use the exact same pure K KUI component.
