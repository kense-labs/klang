# SegmentedControl

Switch a setting among a few adjacent segments.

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
kui add segmented-control
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.segmented_control;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_segmented_control::new("segmented-control");
    kui_segmented_control::render(state, ui)
}
```

## Interaction

Select a single view using pointer or arrow keys.

## API

`selected` · `() -> Vec<const u8[:]>`

Select a single view using pointer or arrow keys.

Event: `SelectionChanged`.

## Motion

Rapidly selecting a different segment keeps current position and velocity. KUI regression samples 64ms and switchback.

Desktop GPU and web use the exact same pure K KUI component.
