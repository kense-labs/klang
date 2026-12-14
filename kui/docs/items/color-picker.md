# ColorPicker

Adjust a color visually or enter its precise hexadecimal value.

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
kui add color-picker
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.color_picker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_color_picker::new("color-picker");
    kui_color_picker::render(state, ui)
}
```

## Interaction

Pointer and keyboard edit hue, saturation and brightness; valid hex input updates the same RGB value.

## API

`value` · `() -> ColorValue`

Pointer and keyboard edit hue, saturation and brightness; valid hex input updates the same RGB value.

Event: `ColorValue`.

## Motion

Height/width are spring-driven, the three color channels continuously retarget, and exit remains mounted.

Desktop GPU and web use the exact same pure K KUI component.
