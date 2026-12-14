# Agent run

Follow an autonomous multi-app run with a 5-step plan, numbered activity stream, risk-gated email approval, and 9-hunk inline diff review.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-run`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_run;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_run::new("agent-run");
    kui_agent_run::render(state, ui)
}
```

## Interaction

Cmd+Enter approves pending input, Y/N accepts or rejects individual diff hunks, Left/Right switches inspector tabs, and Stop/Run again controls state.

## API

Primary KUI type: `AgentRunScreen` (`kui::components::agent_run::AgentRunScreen`).
Event type: `AgentRunEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
