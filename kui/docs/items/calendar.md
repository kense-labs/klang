# Calendar

Browse months and choose a day in a Gregorian calendar grid.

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
kui add calendar
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.calendar;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_calendar::new("calendar");
    kui_calendar::render(state, ui)
}
```

## Interaction

Navigate dates with arrows or Page Up/Down. Enter selects the focused day.

## API

`value` · `() -> Option<DateSpan>`

Navigate dates with arrows or Page Up/Down. Enter selects the focused day.

Event: `DateSpan`.

## Motion

Adjacent months coexist during the slide, jumps skip intermediate months, and the selected plate retargets.

Desktop GPU and web use the exact same pure K KUI component.
