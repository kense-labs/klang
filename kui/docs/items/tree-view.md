# TreeView

Navigate nested items using their visible parent and child relationships.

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
kui add tree-view
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tree_view;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tree_view::new("tree-view");
    kui_tree_view::render(state, ui)
}
```

## Interaction

Up/Down traverse visible rows. Left folds or selects the parent. Right unfolds or enters a branch.

## API

`expanded` · `(self, Vec<const u8[:]>) → Self`

Each node has a unique ID, a label and its children. Events carry the ID.

Event: `TreeSelected`.

## Motion

Branch height opens together. Labels and icons enter from 6px left at 35ms intervals (seven-step cap). New delay is cancelled on exit, and visible rows retain position on reversal.

Desktop GPU and web use the exact same pure K KUI component.
