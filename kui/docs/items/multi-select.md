# MultiSelect

Choose several options while retaining each selection by its stable key.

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
kui add multi-select
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.multi_select;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_multi_select::new("multi-select");
    kui_multi_select::render(state, ui)
}
```

## Interaction

Search options, toggle without closing, or clear all.

Selected values use 24px-high labels with 8px corners and 8px horizontal padding. Long labels truncate at 144px. When selected labels wrap, the field grows to contain the next row.

## API

`selected` · `() -> Vec<const u8[:]>`

Search options, toggle without closing, or clear all.

Event: `SelectionChanged`.

## Motion

Selected labels are 24px high with 8px corners and wrap inside the trigger. Adding or removing a label animates the width around its measured text. The menu remains mounted while it closes.

Desktop GPU and web use the exact same pure K KUI component.
