# Agent cursor

A host-driven, read-only document and review cursor.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add agent-cursor`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_cursor;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_cursor::new("agent-cursor");
    kui_agent_cursor::render(state, ui)
}
```

## Interaction

The host supplies document blocks, target positions, run results and persistence. The preview opens with a successful sample, with separate controls for replaying edits or simulating a dropped connection. Retry keeps the original draft and starts a new request.

## API

`set_target_for` · `(u64, impl const u8[:], kui_ui::Ui&) -> bool`

Handle `Run` using its ticket with `set_target_for`, `set_position_for`, `set_status_for` and `set_blocks_for`. Call `select_target_for` to highlight a block before streaming its replacement. Finish or fail the same ticket. Stop invalidates it and restores the original. Review exposes Accept and Undo events. `set_position` uses local logical pixels. `with_meta` adds an optional byline, and `is_visible` combines viewport and host visibility for scheduling playback.

`with_collaborator(name, color)` enables an optional second cursor. Selection fills progressively using UTF-8 character boundaries.

Use set_activity_for to set the current action in the header and mark_correction_for to underline a UTF-8 byte range before replacing it. Both methods require the active Run ticket. Stop restores the draft and invalidates the ticket.

Event: `AgentCursorEvent`.

## Motion

The agent cursor follows measured text positions. It follows the selection endpoint directly and otherwise travels with a spring. New text fades in over 140 ms. A correction can underline a valid UTF-8 range. The review strip fades and slides up 8 px over 200 ms. Reduced motion applies the final state without these transitions.

Desktop GPU and web use the exact same pure K KUI component.
