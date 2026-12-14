# Expanding search

Open a compact search button, browse recent items and choose from grouped results.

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
kui add expanding-search
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.expanding_search;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_expanding_search::new("expanding-search");
    kui_expanding_search::render(state, ui)
}
```

SearchItem has a stable ID, title, detail, group and keywords. Choose a result through SearchEvent::Selected.

## Interaction

Open with Enter or Space. Type to filter. Arrow keys wrap, Enter selects and Escape closes. The field grows on a spring and one highlight follows the active row.

- Event: `SearchEvent`.
- Preview: [English](/en/kui/components/expanding-search/) · [中文](/kui/components/expanding-search/).
