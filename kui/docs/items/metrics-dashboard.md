# Metrics dashboard

Overview sales and commerce performance with metric-selecting KPI cards, an area-or-bars trend chart, and spring-bar product and channel rankings.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add metrics-dashboard`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.metrics_dashboard;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_metrics_dashboard::new("metrics-dashboard");
    kui_metrics_dashboard::render(state, ui)
}
```

## Interaction

Switch between `Week`, `Month`, and `Quarter` to roll all KPI figures and ranked rows, click any KPI card (`Revenue`, `Orders`, `Avg. order`, `Refund rate`) to focus its series in the central `TrendChart`, toggle between `Area` and `Bars` or enable `Compare to previous period`, and hover or press Left/Right/Home/End/Escape to inspect individual days.

## API

Primary KUI type: `MetricsDashboardBlock` (`kui::components::metrics_dashboard::MetricsDashboardBlock`).
Event type: `MetricsDashboardEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation (`894px` down to `390px`).

## Motion

Selected KPI cards highlight crisply while inactive cards dim, rolling counters interpolate with tabular numerals, area lines and bars morph smoothly between series, and ranked breakdown bars spring to relative shares (`pro_spring_f32`). Respects `Theme::reduced_motion`.

Desktop and web use the same pure-K KUI source.
