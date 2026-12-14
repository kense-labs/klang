# Split bar

Inspect and compare changing data.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add split-bar`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.split_bar;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_split_bar::new("split-bar");
    kui_split_bar::render(state, ui)
}
```

## Interaction

Use stable unique IDs. Non-finite and negative values are treated as zero.

## API

`set_segments` · `(Vec<SplitSegment>, kui_ui::Ui&)`

Provide stable ids, labels, values and colors; with_description and with_unit configure the header. Call set_segments to update data and set_visible when the host hides the chart.

Event: `SplitInspect`.

## Motion

Inspection expands a segment while the others give way proportionally. Edges and fitted labels retarget their current spring trajectories; hidden charts stop requesting animation frames.

Desktop GPU and web use the exact same pure K KUI component.
