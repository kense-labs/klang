# Agent orchestration

Visualize a 17-agent delegation hierarchy on a zoomable dot canvas paired with a live trace waterfall, token ledger, and span inspector.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-orchestration`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_orchestration;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_orchestration::new("agent-orchestration");
    kui_agent_orchestration::render(state, ui)
}
```

## Interaction

Pan and zoom the topology, click any agent node or waterfall row to inspect Tasks, Context, and I/O, and approve or pause live branches.

## API

Primary KUI type: `AgentOrchestrationScreen` (`kui::components::agent_orchestration::AgentOrchestrationScreen`).
Event type: `AgentOrchestrationEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
