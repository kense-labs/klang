# Agent timing

Render an autonomous multi-agent run as a hardware-logic-style timing diagram—one rounded step-waveform per participant (`Idle` baseline, `Thinking` low step, `Tool call` high step, `Waiting on you` dashed amber step) with gradient fills, pulsing `"now"` dots, and vertical dashed handoffs.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-timing`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_timing;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_timing::new("agent-timing");
    kui_agent_timing::render(state, ui)
}
```

## Interaction

Hover or click any waveform step or vertical handoff wire (or focus the plot and navigate with `ArrowLeft` / `ArrowRight` / `ArrowUp` / `ArrowDown` / `Home` / `End`, `Escape` to dismiss) to inspect who worked, what tool or thought ran, and exact start/duration timing. Click the refresh icon in the header bar to replay the run from `0:00`.

## API

Primary KUI type: `AgentTiming` (`kui::components::agent_timing::AgentTiming`).
Supporting types: `TimingParticipant`, `TimingParticipantKind`, `TimingSegment`, `TimingState`, `TimingHandoff`, `TimingInspection`.
Event type: `AgentTimingEvent` (`Inspect(Option<TimingInspection>)`, `ReplayStarted`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeletons, and `with_empty(true)` empty states.

## Motion

`PathBuilder` draws rounded cubic step transitions with soft vertical gradient fills underneath, running steps grow smoothly to the `"now"` cursor with pulsing endpoint halos, active agent 3x3 pixel marks twinkle, and vertical handoff wires draw in as `"now"` crosses them; `Theme::reduced_motion` disables pulses and twinkle cleanly.

Desktop and web use the same pure-K KUI source.
