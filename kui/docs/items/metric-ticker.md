# Metric ticker

Scan changing metrics and inspect their recent history.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add metric-ticker`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.metric_ticker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_metric_ticker::new("metric-ticker");
    kui_metric_ticker::render(state, ui)
}
```

## Interaction

Use unique stable IDs. The host owns updates and visibility; non-finite values are ignored, and a zero baseline has no percentage change.

## API

`set_metrics` · `(Vec<TickerMetric>, kui_ui::Ui&)`

Configure format, delta type, favorable direction and history per metric. Hover, focus or tap to inspect; use set_visible when outside the viewport. Touch and screen-reader behavior still require device testing.

`with_inline_deltas(false)` hides change badges in the compact strip while keeping trend details in the inspection panel.

Event: `TickerInspect`.

## Motion

Digits roll and the overflow strip drifts while visible; reduced motion disables automatic drift. Frame-by-frame visual comparison remains pending.

Desktop GPU and web use the exact same pure K KUI component.
