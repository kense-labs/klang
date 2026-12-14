# Metering chart

Daily usage metering bars painted with soft blue-to-lilac gradients, a live growing bar for Today, a Real-time badge, per-day tool breakdown tooltips, and rolling period totals.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add metering-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.metering_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_metering_chart::new("metering-chart");
    kui_metering_chart::render(state, ui)
}
```

## Interaction

Hover across daily bars or press Left, Right, Home, and End to inspect each day's usage count and tool share percentages, or trigger live API bursts to watch Today's bar and rolling totals grow in real time.

## API

Primary KUI type: `MeteringChart` (`kui::components::metering_chart::MeteringChart`).
Event type: `MeteringChartEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Bars rise from left to right in a wave on mount, spring height changes via `pro_spring_f32`, sweep a subtle live sheen across Today's bar, and roll period totals via `pro_rolling_number`. Reduced motion disables sweeps, pulses, and wave staggering.

Desktop and web use the same pure-K KUI source.
