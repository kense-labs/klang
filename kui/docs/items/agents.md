# Agents

Manage specialist agents with mirrored pixel marks, model assignments, connected apps, 14-day run charts, and creation modal.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agents`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agents;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agents::new("agents");
    kui_agents::render(state, ui)
}
```

## Interaction

Arrow keys or H/J/K/L move across cards, Enter opens the inspector, Space or P pauses or resumes, N opens New agent, V switches grid/list, and / searches.

## API

Primary KUI type: `AgentsScreen` (`kui::components::agents::AgentsScreen`).
Event type: `AgentsEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
