# Search field

Type a search query and clear it without shifting the toolbar.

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
kui add search-field
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.search_field;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_search_field::new("search-field");
    kui_search_field::render(state, ui)
}
```

FieldEvent::Changed supplies the query, including the empty string after clearing.

## Interaction

Escape or Clear search resets the query. The clear action returns focus to the field. The clear icon scales inside a reserved slot.

- Event: `FieldEvent`.
- Preview: [English](/en/kui/components/search-field/) · [中文](/kui/components/search-field/).
