# Agent sequence

Render a multi-agent run as an interactive UML sequence diagram with participant lifelines (`You`, agents, and tools), activation bars, directional solid call and dashed reply arrows, labelled `par` / `retry` frames, animated tip lights, and click-to-inspect popover cards.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-sequence`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_sequence;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_sequence::new("agent-sequence");
    kui_agent_sequence::render(state, ui)
}
```

## Interaction

Click (or focus via `Tab` and press `Enter` / `Space`) any participant chip on top to open its role, model, and sent/received count card. Click any message arrow—or focus the diagram and step with `ArrowUp` / `ArrowDown` / `Home` / `End` (`Escape` to close)—to inspect the call/reply route, frame badge (`PAR`, `RETRY`), monospace payload/error trace, and round-trip latency. Click the refresh icon in the header to replay all messages sequentially.

## API

Primary KUI type: `AgentSequence` (`kui::components::agent_sequence::AgentSequence`).
Supporting types: `SeqParticipant`, `SeqParticipantKind`, `SeqMessage`, `SeqMessageKind`, `SeqMessageStatus`, `SequenceSelection`.
Event type: `AgentSequenceEvent` (`SelectionChanged(Option<SequenceSelection>)`, `ReplayStarted`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeletons, and `with_empty(true)` empty states.

## Motion

New messages draw across lifelines with a glowing tip streak and bloom a landing ripple at the target lifeline, open activation bars sweep a soft vertical glint while working agent 3x3 marks twinkle, and inspection cards settle via `pro_presence`; `Theme::reduced_motion` disables continuous motion cleanly.

Desktop and web use the same pure-K KUI source.
