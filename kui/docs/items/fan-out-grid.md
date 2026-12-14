# Fan-out grid

Render a multi-worker batch job as a dense live status matrix (`Queued`, `Running`, `Retrying`, `Done`, `Failed`) with rolling completion, cost, and ETA telemetry, status-filter pills, failed-batch retry, and a floating cell inspector.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add fan-out-grid`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.fan_out_grid;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_fan_out_grid::new("fan-out-grid");
    kui_fan_out_grid::render(state, ui)
}
```

## Interaction

Hovering any cell or navigating with `ArrowLeft`, `ArrowRight`, `ArrowUp`, `ArrowDown`, `Home`, or `End` pops the cell to `1.3x` scale and opens the floating task detail card without shifting layout. Clicking a cell or pressing `Enter` / `Space` pins the detail card (`Escape` releases it). Clicking status counts in the legend tray isolates a single status, and clicking `Retry N failed` requeues failed cells with incremented attempt counters.

## API

Primary KUI type: `FanOutGrid` (`kui::components::fan_out_grid::FanOutGrid`).
Supporting types: `FanOutTask`, `FanOutStatus`, `FanOutCounts`, `compute_fan_out_counts`.
Event type: `FanOutGridEvent` (`Select(Option<FanOutTask>)`, `Retry { ids }`, `FilterChanged(Option<FanOutStatus>)`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Cells enter in a quick diagonal wave, `Running` cells sweep an out-of-phase specular sheen, `Retrying` cells breathe in amber, and rolling numeric counters interpolate smoothly; `Theme::reduced_motion` renders static cells and instant updates.

Desktop and web use the same pure-K KUI source.
