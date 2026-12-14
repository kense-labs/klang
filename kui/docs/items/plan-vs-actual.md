# Plan vs actual

Compare an autonomous agent's planned Gantt schedule against actual execution—dashed planned ghost bars, amber overruns, downstream steps sliding right via `Slide` springs, dependency connectors, and projected `ETA` vs `Plan` finish markers.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add plan-vs-actual`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.plan_vs_actual;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_plan_vs_actual::new("plan-vs-actual");
    kui_plan_vs_actual::render(state, ui)
}
```

## Interaction

Hovering, clicking, or focusing (`Tab`) any step dims unrelated rows and draws orthogonal dependency connectors (`PathBuilder`) to the upstream steps it waited on and the downstream steps waiting for it. Click `Replay` in the legend footer to watch the run play from `0:00` as overruns turn amber and push downstream steps and `ETA` to the right.

## API

Primary KUI type: `PlanVsActual` (`kui::components::plan_vs_actual::PlanVsActual`).
Supporting types: `PlanStep`, `PlanStepStatus`, `format_plan_ms`.
Event type: `PlanVsActualEvent` (`FocusStep(Option<const u8[:]>)`, `ReplayStarted`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeletons, and `with_empty(true)` empty states.

## Motion

`Slide` springs smoothly glide waiting forecast bars and the horizontal time axis range when upstream steps overrun or finish early, while active steps spin a progress arc; `Theme::reduced_motion` disables continuous animations cleanly.

Desktop and web use the same pure-K KUI source.
