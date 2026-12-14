# ReorderableList

Change list order with a pointer or keyboard.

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
kui add reorderable-list
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.reorderable_list;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_reorderable_list::new("reorderable-list");
    kui_reorderable_list::render(state, ui)
}
```

## Interaction

Drag a handle onto a row or use Up/Down while focused.

## API

`move_to` · `(&mut self, from: usize, to: usize, kui_ui::Ui&)`

Use unique row IDs. Subscribe to the complete new order.

Event: `OrderChanged`.

## Motion

Crossing a slot shifts neighbors before release. Drop commits once; reversing or leaving restores the slot.

Desktop GPU and web use the exact same pure K KUI component.
