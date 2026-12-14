# Agent checkpoints

Render an autonomous agent run as a Git-like `#82bcff` checkpoint rail where rewinding to any prior snapshot branches a new parallel attempt without deleting history.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-checkpoints`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_checkpoints;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_checkpoints::new("agent-checkpoints");
    kui_agent_checkpoints::render(state, ui)
}
```

## Interaction

Hovering or focusing any prior checkpoint reveals `Rewind` in place of the file count and elapsed time so row height never jumps. Activating `Rewind` (by click or `Enter` / `Space` after moving with `ArrowUp` / `ArrowDown` / `Home` / `End`) marks any `Running` head as `Stopped`, dims the abandoned branch, and bends a new parallel attempt lane out of the chosen parent checkpoint.

## API

Primary KUI type: `AgentCheckpoints` (`kui::components::agent_checkpoints::AgentCheckpoints`).
Supporting types: `Checkpoint`, `CheckpointStatus`, `format_checkpoint_ms`.
Event type: `AgentCheckpointsEvent` (`Rewind { parent_id, new_head_id, attempt }`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton rows, and `with_empty(true)` empty states.

## Motion

`Slide` springs expand the left lane gutter and card height as parallel attempts branch via `PathBuilder` S-curves, newly created checkpoints rise in with a dot glint, and `Running` titles shimmer; `Theme::reduced_motion` renders updates immediately without continuous animation.

Desktop and web use the same pure-K KUI source.
