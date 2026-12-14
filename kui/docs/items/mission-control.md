# Mission control

Oversee every active agent at a glance—event peaks since you last looked on top, supervisor-to-worker hierarchy on the left, and live approvals on the right under one filter.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add mission-control`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.mission_control;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_mission_control::new("mission-control");
    kui_mission_control::render(state, ui)
}
```

## Interaction

Switch the unified top filter (`All`, `Running`, `Needs you`, `Failed`) or press Left/Right/Home/End to filter the `"Since you looked"` curve, `"Agents"` tree, and `"NEEDS YOU"` queue together. Hover any colored peak dot on the curve to highlight its agent across both lower panels, click a lead (`Launch lead`, `Support lead`, `Ops`) to inspect its connected sub-agents, and click `Approve`, `Reject`, `Retry`, or answer choices directly on the cards.

## API

Primary KUI type: `MissionControlBlock` (`kui::components::mission_control::MissionControlBlock`).
Event type: `MissionControlEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation (`894px` down to `390px`).

## Motion

Sub-agent connectors animate traveling light pulses (`pro_connector_pulse`), status filter pills glide (`pro_pill_indicator`), working agent avatars twinkle (`pro_agent_avatar`), and resolving an action updates all three panels simultaneously. Respects `Theme::reduced_motion`.

Desktop and web use the same pure-K KUI source.
