# Agent tool calls

Pair an interactive agent-to-tool topology graph with a resizable call log, latency and failure filters, and JSON payload inspector.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-tool-calls`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_tool_calls;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_tool_calls::new("agent-tool-calls");
    kui_agent_tool_calls::render(state, ui)
}
```

## Interaction

Switch Org, Compact, or pan/zoom Canvas topology, press / to filter the 15-call log, click any node or call to inspect, approve, retry, or copy JSON.

## API

Primary KUI type: `AgentToolCallsScreen` (`kui::components::agent_tool_calls::AgentToolCallsScreen`).
Event type: `AgentToolCallsEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
