# SlotText

Animate changes to a short numeric value with rolling digit cells.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add slot-text`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.slot_text;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_slot_text::new("slot-text");
    kui_slot_text::render(state, ui)
}
```

## Interaction

Change text with set_value; digits align from the right.

## API

`set_value` · `(impl const u8[:], kui_ui::Ui&)`

Change text with set_value; digits align from the right.

Event: `—`.

## Motion

Digit reels roll and settle with stagger; reduced motion jumps to the target.

Desktop GPU and web use the exact same pure K KUI component.
