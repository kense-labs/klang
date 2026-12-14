# DatePicker

Choose a single calendar date from a compact field.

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
kui add date-picker
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.date_picker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_date_picker::new("date-picker");
    kui_date_picker::render(state, ui)
}
```

## Interaction

Arrows move by day or week. Page Up and Page Down change months. Enter selects the focused day. Clear removes the current date.

## API

`value` · `() -> Option<DateSpan>`

with_bounds optionally limits selectable dates. Choosing a new day emits DateSpan. Clearing an existing date emits DateCleared.

Event: `DateSpan`, `DateCleared`.

## Motion

The weekday header stays fixed while the month grid slides. A chosen day stays visible for 300ms before the popup closes. Reduced motion closes it immediately.

Desktop GPU and web use the exact same pure K KUI component.
