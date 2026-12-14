# DataGrid

Inspect, sort and edit cells in a spreadsheet-like grid.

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
kui add data-grid
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.data_grid;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_data_grid::new("data-grid");
    kui_data_grid::render(state, ui)
}
```

## Interaction

Search rows, apply column filters, and show, hide or reorder columns before exporting. Arrows and Shift select a range. Double-click or Enter edits, Escape cancels, and dragging the corner fills.

## API

`with_min_column_width` configures the minimum width of a data column before horizontal scrolling. The default is 94px, with the configured width bounded to 72–360px. The row-number gutter remains at the leading edge while scrolling horizontally.

`csv` · `(&self) → String`

Subscribe to CellEdited for backing row/column updates. GridExport carries a file name and CSV in filtered row order and current visible column order. The host saves the CSV.

Event: `CellEdited, GridExport`.

## Motion

The visible region animates row identities after sorting and fades arriving rows. The range glides in scroll-content coordinates and written cells flash for 900ms.

Desktop GPU and web use the exact same pure K KUI component.
