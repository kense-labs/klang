# RadioGroup

Choose exactly one alternative in a labeled list.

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
kui add radio-group
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.radio_group;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_radio_group::new("radio-group");
    kui_radio_group::render(state, ui)
}
```

## Interaction

Use one labelled choice for mutually exclusive options.

## API

`selected` · `() -> Vec<const u8[:]>`

Use one labelled choice for mutually exclusive options.

Event: `SelectionChanged`.

## Motion

One plate follows continuous row position. Old/new dots have independent springs.

Desktop GPU and web use the exact same pure K KUI component.
