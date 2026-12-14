# ChipGroup

Toggle compact filter choices in place.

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
kui add chip-group
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.chip_group;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_chip_group::new("chip-group");
    kui_chip_group::render(state, ui)
}
```

## Interaction

Filter by stable option keys. Expand the overflow row for additional filters.

## API

`selected` · `() -> Vec<const u8[:]>`

Filter by stable option keys. Expand the overflow row for additional filters.

Event: `SelectionChanged`.

## Motion

Independent per-chip spring controls the drawing, check width, and selected fill.

Desktop GPU and web use the exact same pure K KUI component.
