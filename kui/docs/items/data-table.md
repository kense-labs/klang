# Data table

Spreadsheet-style table with rectangular cell-range selection, in-place editing, TSV copy and paste, undo/redo, and sorting.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add data-table`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.data_table;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_data_table::new("data-table");
    kui_data_table::render(state, ui)
}
```

## Interaction

Click and pointer-drag or press Shift+Arrow to select rectangular cell ranges, double-click or press Enter/typing to edit in place, copy and paste TSV across cells with Cmd+C / Cmd+V, undo and redo with Cmd+Z / Cmd+Shift+Z, and sort from column headers.

## API

Primary KUI type: `DataTable` (`kui::components::data_table::DataTable`).
Event type: `DataTableEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and horizontal scroll containment on narrow viewports.

## Motion

Sort arrows orient cleanly, tag pickers settle over active cells, and reduced motion disables loading sweeps and transitions.

Desktop and web use the same pure-K KUI source.
