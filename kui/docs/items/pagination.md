# Pagination

Move through a bounded sequence of result pages.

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
kui add pagination
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.pagination;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_pagination::new("pagination");
    kui_pagination::render(state, ui)
}
```

## Interaction

Choose a number or the adjacent navigation arrows. Pages are one-based.

## API

`select` · `(&mut self, page: usize, kui_ui::Ui&)`

Set the page count and initial page. The active index stays within bounds.

Event: `PageChanged`.

## Motion

Five consecutive page numbers roll on one coordinate; the 36px controls are 4px apart. Labels retain spacing and velocity through reversal; reduced motion swaps directly.

Desktop GPU and web use the exact same pure K KUI component.
