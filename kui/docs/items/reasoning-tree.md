# Reasoning tree

Illustrate a beam search over host-supplied thoughts.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add reasoning-tree`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.reasoning_tree;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_reasoning_tree::new("reasoning-tree");
    kui_reasoning_tree::render(state, ui)
}
```

## Interaction

The host supplies unique stable IDs, thoughts and illustrative scores; no model is queried. Invalid or missing scores use a deterministic fallback.

## API

`with_model(model)` adds the model attribution to the tree header.

`set_thoughts` · `(Vec<Thought>, kui_ui::Ui&)`

Use set_beam_width (1–3), set_playing, step and restart. set_error reports a host failure; Retry asks the host to recover. Arrow keys navigate and expand the visible tree.

Event: `ReasoningTreeEvent`.

## Motion

Stages fade in with score growth; wide containers show connected tree nodes and narrow containers use an outline. Continuous-motion and input verification remain pending.

Desktop GPU and web use the exact same pure K KUI component.
