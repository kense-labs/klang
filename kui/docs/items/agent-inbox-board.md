# Agent inbox board

Track background agent tasks across Needs you, Running, and Done columns with live status rings and detail inspector.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-inbox-board`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_inbox_board;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_inbox_board::new("agent-inbox-board");
    kui_agent_inbox_board::render(state, ui)
}
```

## Interaction

J/K navigates tasks, Enter inspects, A approves, X rejects, R retries failed runs, N opens New task, Left/Right toggles Board and List, and / filters.

## API

Primary KUI type: `AgentInboxBoardScreen` (`kui::components::agent_inbox_board::AgentInboxBoardScreen`).
Event type: `AgentInboxBoardEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
