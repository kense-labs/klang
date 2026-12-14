# Agent chat

Collaborate with a multi-agent creative team in chat alongside a structured campaign brief, audience pills, channel switches, and ad generator.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-chat`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_chat;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_chat::new("agent-chat");
    kui_agent_chat::render(state, ui)
}
```

## Interaction

Press / to focus the orchestrator composer, Cmd+Enter or Enter to submit, toggle reasoning traces inline, and switch Brief, Assets, and Activity tabs.

## API

Primary KUI type: `AgentChatScreen` (`kui::components::agent_chat::AgentChatScreen`).
Event type: `AgentChatEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
