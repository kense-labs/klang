# Enrich column

Run a host-provided enrichment task for each row in an editable table.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add enrich-column`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.enrich_column;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_enrich_column::new("enrich-column");
    kui_enrich_column::render(state, ui)
}
```

## Interaction

Edit the instruction, run all rows or one row, stop a run, and retry individual failures. Existing edits are protected; a result for a focused field waits for confirmation.

## API

Rows for known companies display the mark associated with `EnrichRow::name`. Hosts can still supply names and domains for arbitrary accounts.

`finish` · `(u64, EnrichResult, &Window, kui_ui::Ui&) -> bool`

Handle EnrichEvent::Requested and Cancelled in the host. Deliver matching IDs to finish or fail, persist Changed events, and handle OpenSource in the host. Concurrency defaults to two.

Event: `EnrichEvent`.

## Motion

Cell states fade in and the instruction editor expands on a spring. Reduced motion suppresses movement.

Desktop GPU and web use the exact same pure K KUI component.
