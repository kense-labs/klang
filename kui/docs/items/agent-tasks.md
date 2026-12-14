# Agent tasks

Supervise active and completed agent tasks grouped by project or status with progress rings, inline asks, and multi-tab artifacts.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-tasks`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_tasks;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_tasks::new("agent-tasks");
    kui_agent_tasks::render(state, ui)
}
```

## Interaction

J/K navigates tasks, Enter opens the task inspector, N or C focuses the new-task composer, and artifact chips open directly in the right work area.

## API

Primary KUI type: `AgentTasksScreen` (`kui::components::agent_tasks::AgentTasksScreen`).
Event type: `AgentTasksEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
