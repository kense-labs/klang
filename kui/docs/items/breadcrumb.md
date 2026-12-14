# Breadcrumb

Follow the hierarchy of locations back to an ancestor.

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
kui add breadcrumb
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.breadcrumb;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_breadcrumb::new("breadcrumb");
    kui_breadcrumb::render(state, ui)
}
```

## Interaction

Select an ancestor. When the trail exceeds its limit, open the ellipsis.

## API

`navigate` · `(&mut self, usize, kui_ui::Ui&)`

Pass ordered labels, configure the visible limit and subscribe to the new index.

Event: `Navigated`.

## Motion

An added crumb enters from 8px left. A leaving crumb stays until its opacity and offset settle. Initial navigation is immediate.

Desktop GPU and web use the exact same pure K KUI component.
