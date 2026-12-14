# Input

Edit a single line with a visible label, helper text and validation.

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
kui add input
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.input;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_input::new("input");
    kui_input::render(state, ui)
}
```

FieldEvent reports changes as you type and when you submit. set_error accepts an empty string to clear validation.

## Interaction

Tab or click the label to focus. Select, paste or use an IME. Enter submits. The border tracks focus; validation appears beneath the field.

- Event: `FieldEvent`.
- Preview: [English](/en/kui/components/input/) · [中文](/kui/components/input/).
