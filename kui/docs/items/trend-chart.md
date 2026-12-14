# Trend chart

Versatile time-series chart—switchable between Line, Area, Bar, and Sparkline from the same series data, with period-over-period dashed overlays, hover scrubber tooltips, and synchronized day scrubbing across linked charts.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add trend-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.trend_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_trend_chart::new("trend-chart");
    kui_trend_chart::render(state, ui)
}
```

## Interaction

Switch between Line, Area, and Bar or between 7D and 30D in the default AI spend showcase, and hover or press Left / Right / Home / End on any of the four linked charts to scrub the same day simultaneously across the primary chart and all three sparklines.

## API

Primary KUI type: `TrendChart` (`kui::components::trend_chart::TrendChart`).
Event type: `TrendChartEvent`.

Supports `TrendVariant` (`Line`, `Area`, `Bar`, `Sparkline`), `TrendAxisMode` (`Both`, `XOnly`, `None`), `with_zero(false)` zoomed rate scales, `None` line gaps via `TrendSeries::with_gaps`, `with_controlled_index` multi-chart sync, light and dark `Theme` modes, bilingual `UiLanguage`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Lines and fills draw in on mount, series values resample smoothly across point counts via `PhaseClock`, Y-axis bounds spring via `pro_spring_f32`, and crosshair guides glide between days. Reduced motion snaps all transitions.

Desktop and web use the same pure-K KUI source.
