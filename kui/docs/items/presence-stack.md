# Presence stack

Show who is present and open a roster of everyone.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add presence-stack`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.presence_stack;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_presence_stack::new("presence-stack");
    kui_presence_stack::render(state, ui)
}
```

## Interaction

Hover or focus to fan the faces out; use Left or Right to inspect names. Activate the stack to open the roster, then select a person or use Escape to close.

## API

`set_people` · `(Vec<PresencePerson>, kui_ui::Ui&)`

Provide stable IDs, names, optional image sources, status and activity detail. Call set_people with each host snapshot; PresenceSelected reports the selected person ID.

Event: `PresenceSelected`.

## Motion

Keyed entries and positions use interruptible springs; the overflow count rolls and typing dots animate. Reduced motion applies changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
