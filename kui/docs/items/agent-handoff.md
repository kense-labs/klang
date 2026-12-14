# Agent handoff

A host-controlled assistant-to-person support conversation.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add agent-handoff`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_handoff;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_handoff::new("agent-handoff");
    kui_agent_handoff::render(state, ui)
}
```

## Interaction

The preview provides separate Person joins and No one available scenarios. Switching scenarios resets the sample conversation.

The host owns the conversation and transfer service. The preview simulates all transfers and sends; nothing is sent.

## API

Use `with_assistant_model(name)` to show the model on assistant messages.

`connect` · `(u64, impl const u8[:], kui_ui::Ui&) -> bool`

Handle Request with connect or fail_transfer using its ticket; Cancel invalidates that request. Handle Send with finish_send using its ticket; failure preserves the draft, CancelSend invalidates it, and successful messages are appended by the host with unique IDs. Mark messages after_handoff to display them after the summary card.

Event: `AgentHandoffEvent`.

## Motion

The shared summary expands on a 240 ms spring, respecting reduced motion. Streaming, traveling timeline dot and complete visual comparison remain unimplemented or unverified.

Desktop GPU and web use the exact same pure K KUI component.
