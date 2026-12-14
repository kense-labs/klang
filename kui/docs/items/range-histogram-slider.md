# Range histogram slider

Filter a numeric range against a distribution.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add range-histogram-slider`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.range_histogram_slider;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_range_histogram_slider::new("range-histogram-slider");
    kui_range_histogram_slider::render(state, ui)
}
```

## Interaction

Drag either thumb, click the histogram or rail, or focus a thumb and use arrow keys. The selected count updates as the range changes.

## API

`value` · `(&App) -> (f64, f64)`

Supply raw values, bounds, step, initial range and bin count. HistogramRangeChanged reports both bounds. Release and chart clicks snap to the nearest bin edge, rounded to the configured step.

Event: `HistogramRangeChanged`.

## Motion

The shared slider provides elastic dragging and reduced-motion behavior. Bars update as values change.

The header range is a static, right-aligned readout using tabular numerals and a fixed 20px line height. It updates directly with the selected values; it does not switch between rolling character cells and ordinary text. Equal-length amounts keep the same position while dragging and after release.

Desktop GPU and web use the exact same pure K KUI component.
