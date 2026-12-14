# Streamgraph

Compare layered time series and inspect individual points.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add streamgraph`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.streamgraph;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_streamgraph::new("streamgraph");
    kui_streamgraph::render(state, ui)
}
```

## Interaction

Each point contains values in layer order. Invalid or negative values count as zero.

## API

`set_points` · `(Vec<StreamPoint>, kui_ui::Ui&)`

Update points with set_points; toggle legend entries and use arrow keys or pointer to inspect.

Event: `StreamInspect`.

## Motion

Data ranges interpolate on a shared grid; reduced motion jumps to the target.

Desktop GPU and web use the exact same pure K KUI component.
