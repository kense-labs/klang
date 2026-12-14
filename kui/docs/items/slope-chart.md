# Slope chart

Compare paired measurements across two points.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add slope-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.slope_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_slope_chart::new("slope-chart");
    kui_slope_chart::render(state, ui)
}
```

## Interaction

Hover a line, select its legend item or use arrow keys to inspect a series.

## API

`set_series` · `(Vec<SlopeSeries>, kui_ui::Ui&)`

Provide stable series IDs, labels and paired values. Use `with_highlight` to name the series that starts highlighted. Subscribe to `SlopeInspect` to receive the values of the focused series.

Event: `SlopeInspect`.

## Motion

Existing series interpolate from their current positions when new values arrive.

Desktop GPU and web use the exact same pure K KUI component.
