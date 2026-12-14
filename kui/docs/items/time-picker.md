# TimePicker

Select a time of day from a scrollable list.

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
kui add time-picker
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.time_picker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_time_picker::new("time-picker");
    kui_time_picker::render(state, ui)
}
```

## Interaction

Use Up and Down to browse, including across midnight. Enter commits the highlighted time. Escape keeps the current value and returns focus to the field.

## API

`value` · `() -> WallTime`

WallTime stores the hour and minute. with_step sets the slot interval. with_24h changes only the display format.

Event: `WallTime`.

## Motion

The list opens centered on the current time. Its fixed-height viewport scrolls the active row into view during keyboard navigation.

Desktop GPU and web use the exact same pure K KUI component.
