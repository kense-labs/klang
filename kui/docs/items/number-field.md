# NumberField

Enter a quantity directly or move it by one permitted step.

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
kui add number-field
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.number_field;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_number_field::new("number-field");
    kui_number_field::render(state, ui)
}
```

## Interaction

Type a number and press Enter or leave the field to clamp and commit; arrows change one step.

## API

`value` · `() -> f64`

Type a number and press Enter or leave the field to clamp and commit; arrows change one step.

Event: `f64`.

## Motion

Direct typing remains an editor. The clipped number rolls during stepper changes, with a bounded-limit nudge.

Desktop GPU and web use the exact same pure K KUI component.
