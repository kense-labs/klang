# Agent chat rail

Pair a 52px primary icon rail and project-scoped chat list with web-grounded conversation and an interactive spreadsheet artifact viewer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-chat-rail`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_chat_rail;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_chat_rail::new("agent-chat-rail");
    kui_agent_chat_rail::render(state, ui)
}
```

## Interaction

Cmd+K opens search, / focuses the composer, arrow keys navigate spreadsheet cells with live formula bar readout, and Delete closes artifact tabs.

## API

Primary KUI type: `AgentChatRailScreen` (`kui::components::agent_chat_rail::AgentChatRailScreen`).
Event type: `AgentChatRailEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
