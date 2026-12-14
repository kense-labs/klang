# SortableTable

Sort records by a column while keeping each row’s identity.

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
kui add sortable-data-table
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.sortable_data_table;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_sortable_data_table::new("sortable-data-table");
    kui_sortable_data_table::render(state, ui)
}
```

## Interaction

Activate a column twice to reverse its order. Numeric columns compare parsed numbers.

## API

`sort` · `(&mut self, column: usize, descending: bool, kui_ui::Ui&)`

Provide column definitions and ordered row values. Sorting announces the column and direction.

Event: `TableSorted`.

## Motion

Stable row identities carry the row-position spring across a second sort; the active heading arrow rotates.

Desktop GPU and web use the exact same pure K KUI component.
