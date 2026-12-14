# Tree table

Browse, sort and select hierarchical rows with columns.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add tree-table`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tree_table;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tree_table::new("tree-table");
    kui_tree_table::render(state, ui)
}
```

## Interaction

Expand a parent or use arrow keys to navigate. The header selects or expands all known rows. A failed lazy load can be retried by activating its row.

## API

`resolve_children` · `(&str, Result<Vec<TreeTableRow>, ()>, kui_ui::Ui&)`

Provide unique stable IDs and column names. LoadRequested asks the host for lazy children; call resolve_children with success or failure. SelectionChanged returns leaf IDs and ExpandedChanged returns expanded IDs. Visible rows are virtualized; very large trees should still load lazily.

Event: `TreeTableEvent`.

## Motion

Nested rows expand and collapse on a spring; reduced motion applies changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
