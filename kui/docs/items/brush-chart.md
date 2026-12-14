# Brush chart

Inspect a time series and drag an overview window to zoom.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add brush-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.brush_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_brush_chart::new("brush-chart");
    kui_brush_chart::render(state, ui)
}
```

## Interaction

Points are ordered by time. Window endpoints are inclusive indices.

## API

`set_window` · `(usize, usize, kui_ui::Ui&)`

Drag the window or handles; keyboard users can pan and resize. Optional presets select the most recent points.

Event: `BrushChange, BrushInspect`.

## Motion

The line reveals on entry; controlled window changes and axis range use springs. Reduced motion updates directly.

Desktop GPU and web use the exact same pure K KUI component.
