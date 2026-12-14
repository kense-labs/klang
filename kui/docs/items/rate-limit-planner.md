# Rate limit planner

Schedule recurring agent runs across a 24-hour API token-per-minute (`TPM`) ceiling — aggregate load is plotted via `PathBuilder` with diagonal red hatching wherever overlapping peaks exceed the dashed limit, bars drag directly across hours, and `Spread out` eliminates overflow peaks in one click.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add rate-limit-planner`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.rate_limit_planner;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_rate_limit_planner::new("rate-limit-planner");
    kui_rate_limit_planner::render(state, ui)
}
```

## Interaction

Drag any movable horizontal schedule bar left or right (or focus a bar and press `ArrowLeft` / `ArrowRight` for `±15m`, `Shift + ArrowLeft/Right` for `±60m`) to reschedule its start time and watch the 24-hour aggregate curve and red diagonal overflow hatch update live. Clicking `Spread out` shifts overlapping jobs apart while keeping in-flight `pinned_running` jobs anchored; `+ Add run` places a new job in the lowest-load time valley.

## API

Primary KUI type: `RateLimitPlanner` (`kui::components::rate_limit_planner::RateLimitPlanner`).
Supporting types: `PlannedRun`, `LimitHealth`, `LoadSummary`, `compute_load_summary`, `format_clock_hhmm`.
Event type: `RateLimitPlannerEvent` (`RunsChanged`, `SelectedChanged`, `SpreadOut`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

`Spread out` and keyboard shifts glide schedule bars and morph the 24-hour curve via `pro_spring_f32`, pointer drags track directly without lag, and pinned running agent marks twinkle; `Theme::reduced_motion` settles changes immediately.

Desktop and web use the same pure-K KUI source.
