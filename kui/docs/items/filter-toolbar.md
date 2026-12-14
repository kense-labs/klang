# FilterToolbar

Combine and remove facet filters above a result set.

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
kui add filter-toolbar
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.filter_toolbar;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_filter_toolbar::new("filter-toolbar");
    kui_filter_toolbar::render(state, ui)
}
```

## Interaction

Edit a chip, remove it, add a facet or clear all selections.

## API

`set` · `(&mut self, facet: usize, value: Option<usize>, kui_ui::Ui&)`

Each facet accepts one option. Change events contain the complete selection map.

Event: `FiltersChanged`.

## Motion

Filter chips spring their widths. Add filter grows into an anchored chooser, and the contents slide when advancing to values.

Desktop GPU and web use the exact same pure K KUI component.
