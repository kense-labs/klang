# DateRangePicker

Set the start and end of a bounded calendar interval.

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
kui add date-range-picker
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.date_range_picker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_date_range_picker::new("date-range-picker");
    kui_date_range_picker::render(state, ui)
}
```

## Interaction

Choose two endpoints or a preset, then Apply; Escape discards the draft.

## API

`value` · `() -> Option<DateSpan>`

with_bounds accepts optional inclusive start and end limits. Only Apply commits the draft and emits DateSpan when it changes.

Event: `DateSpan`.

## Motion

The date label moves between the field and the panel summary as the surface changes size. Reversing the transition keeps the label in motion. Reduced motion immediately places it in the active slot.

Desktop GPU and web use the exact same pure K KUI component.
