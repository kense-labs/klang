# Card stack

Review a sequence of cards and choose or skip each, with a throw, an undo, and a redeal.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add card-stack`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.card_stack;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_card_stack::new("card-stack");
    kui_card_stack::render(state, ui)
}
```

## Interaction

Drag the top card; a flick over 500 px/s or a pull past the threshold throws it. `keep` and `pass` stamps fade in from 16px to 96px of travel. Left and right arrow keys decide, Backspace and Command/Ctrl+Z undo, and the empty state offers a redeal. Vertical travel resists past a 48px free zone and is never a decision.

## API

`decide` · `(Decision, kui_ui::Ui&)` — throw the top card as chosen or skipped.

`undo` · `(kui_ui::Ui&)` — fly the last card home from where it left.

`reset` · `(kui_ui::Ui&)` — deal every card back, deepest first.

`index` / `message` — current position and the polite status line.

Labels: `with_labels(skip, choose, undo)`; empty state: `with_empty(title, none_note, action)`.

Events: `StackDecision`, `StackUndo`, `StackReset`.

## Motion

Four cards render: each card behind peeks 12px lower and 5% smaller (27.2px down per step) and darkens with depth; the fourth waits invisible and fades in as it rises. While the top card is dragged, the cards behind rise up to 40% of a step. Decisions retarget every depth spring over 0.35s while the thrown card flies out over 0.5s and fades in 0.22s; undo returns from the recorded exit point. Reduced motion updates immediately.

Desktop GPU and web use the exact same pure K KUI component. The reference tilts cards as they drag; KUI cannot rotate elements, so KUI tracks the same travel without the rotation.
