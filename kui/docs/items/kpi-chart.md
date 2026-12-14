# KPI chart

Metric card with a rolling headline figure, delta badge, multi-series line/area chart, legend toggles, and a pointer-following tooltip.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add kpi-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.kpi_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_kpi_chart::new("kpi-chart");
    kui_kpi_chart::render(state, ui)
}
```

## Interaction

Move across the plot or press Left / Right arrow keys to scrub daily values in the floating tooltip, click any channel pill in the legend to toggle series on or off, and flip between Line and Area rendering from the header.

## API

Primary KUI type: `KpiChart` (`kui::components::kpi_chart::KpiChart`).
Event type: `KpiChartEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Series curves draw in on mount, morph Y-axis ceilings and visibility via `pro_spring_f32`, roll headline totals via `pro_rolling_number`, and glide the vertical crosshair between points. Reduced motion disables sweeps and glides.

Desktop and web use the same pure-K KUI source.
