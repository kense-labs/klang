# Agent recap

Catch up on what background agents accomplished while you were away—a miniature `PathBuilder` event-peak curve on top paired with equal-height `Needs you`, `Failed`, and `Done` triage lanes below.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-recap`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_recap;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_recap::new("agent-recap");
    kui_agent_recap::render(state, ui)
}
```

## Interaction

Hover or click any peak dot along the overnight curve to draw a crosshair cursor, inspect the event tooltip, and highlight its card below—or hover any card to spotlight its peak dot on the chart. Click `Approve`, `Merge`, `Retry`, `Review`, `Undo`, or `Redo` directly on the fixed-height `90px` cards without shifting neighboring lanes.

## API

Primary KUI type: `AgentRecap` (`kui::components::agent_recap::AgentRecap`).
Event type: `AgentRecapEvent`.

Supports `RecapKind` (`Needs`, `Failed`, `Done`), `with_window`, `with_events`, `with_limit`, `with_replay_ms`, light/dark `Theme`, bilingual `UiLanguage`, `with_loading(true)`, and `with_empty(true)`.

## Motion

On mount, the `PathBuilder` Gaussian peak curve sweeps smoothly left to right as peak dots pop in; hovering synchronizes the chart crosshair and card highlight while resolving an item updates counts and badges in place. Respects `Theme::reduced_motion`.

Desktop and web use the same pure-K KUI source.
