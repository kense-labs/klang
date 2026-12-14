# Agent monitor

Supervise one working agent in a compact card showing its live clock and rolling USD spend, proportional tool time strip, expandable finished steps with tool logos, exact command box when awaiting approval, and a foldable slim status bar.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-monitor`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_monitor;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_monitor::new("agent-monitor");
    kui_agent_monitor::render(state, ui)
}
```

## Interaction

- Hover any segment in the time strip or any finished step row to cross-highlight its partner; click a step (or press `Enter` / `Space`) to unfold (`pro_fold`) its tool, timing, and input/output command summary.
- When `MonitorState::Waiting`, inspect the exact monospace command and click `Approve` (`Enter`) or `Deny` (`Escape`).
- Click the top-right collapse button (`Fold away`) to fold the card into a `44px` status bar showing overlapping icons of every tool used so far; hover a tool icon for its step tooltip or click the bar to reopen.

## API

Primary KUI type: `AgentMonitor` (`kui::components::agent_monitor::AgentMonitor`).
Supporting types: `MonitoredAgent`, `MonitorState`, `MonitorStep`, `MonitorStepKind`, `MonitorStepState`, `MonitorAsk`, `MonitorOutcome`, `format_step_duration`, `format_live_clock`.
Event type: `AgentMonitorEvent` (`Approved`, `Denied`, `Paused`, `Resumed`, `Cancelled`, `Retried`, `OpenLog`, `FoldChanged`, `StepInspected`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

`pro_rolling_number` updates running USD spend, `pro_shimmer_text` sweeps across active step titles, and `pro_fold` drives both step input/output drawers and card collapse; `Theme::reduced_motion` disables continuous loops and transitions.

Desktop and web use the same pure-K KUI source.
