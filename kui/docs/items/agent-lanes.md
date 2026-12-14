# Agent lanes

Monitor a team of autonomous agents in parallel on a live horizontal swimlane timeline with tasks growing into `"now"`, curved dashed handoff connectors, and inline `Approve` / `Reject` actions.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-lanes`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_lanes;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_lanes::new("agent-lanes");
    kui_agent_lanes::render(state, ui)
}
```

## Interaction

Waiting task blocks surface inline `Reject` and `Approve` actions directly on the block (and open a full decision dialog with the `ask` prompt when clicked or activated via `Enter` / `Space`). Clicking any completed or running block opens a summary popover listing completed bullet points and an `Open run →` action. Hovering an agent row highlights that lane across the timeline.

## API

Primary KUI type: `AgentLanes` (`kui::components::agent_lanes::AgentLanes`).
Supporting types: `LaneAgent`, `LaneTask`, `LaneTaskStatus`.
Event type: `AgentLanesEvent` (`Approve(const u8[:])`, `Reject(const u8[:])`, `OpenTask(const u8[:])`, `SelectTask(Option<const u8[:]>)`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeletons, and `with_empty(true)` empty states.

## Motion

Active tasks widen smoothly with the sliding `"now"` window, live handoff splines flow across lanes with animated dash phase (`PathBuilder`), and waiting indicators pulse softly; `Theme::reduced_motion` freezes continuous motion cleanly.

Desktop and web use the same pure-K KUI source.
