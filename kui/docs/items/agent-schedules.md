# Agent schedules

Monitor recurring automations on an Around-now activity curve with capsule switches, Run now triggers, and upcoming/past run logs.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-schedules`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_schedules;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_schedules::new("agent-schedules");
    kui_agent_schedules::render(state, ui)
}
```

## Interaction

J/K moves across schedules, Enter opens the right schedule inspector, Space toggles active/paused state, R triggers Run now, and Esc closes overlays.

## API

Primary KUI type: `AgentSchedulesScreen` (`kui::components::agent_schedules::AgentSchedulesScreen`).
Event type: `AgentSchedulesEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
