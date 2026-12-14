# Checkbox

Mark one option as checked, unchecked or partially selected.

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
kui add checkbox
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.checkbox;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_checkbox::new("checkbox");
    kui_checkbox::render(state, ui)
}
```

## Interaction

Mixed activates to On. A disabled box is inert.

## API

`set_value` · `(CheckValue, kui_ui::Ui&)`

Mixed activates to On. A disabled box is inert.

Event: `CheckValue`.

## Motion

The mark and fill retain spring position on reversal.

Desktop GPU and web use the exact same pure K KUI component.
