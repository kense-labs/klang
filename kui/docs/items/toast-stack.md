# Toast stack

Show a host-controlled collection of transient notifications.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add toast-stack`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.toast_stack;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_toast_stack::new("toast-stack");
    kui_toast_stack::render(state, ui)
}
```

## Interaction

Push, update or dismiss notifications by ID. Hover pauses each timer.

## API

`push` · `(message, action, Duration, kui_ui::Ui&) -> ToastId`

The queue holds 12 and shows 3 by default; hovering or focusing expands the stack and pauses its timers.

Event: `StackToastEvent`.

## Motion

Notifications tuck behind the front toast and fan out with a spring; reduced motion changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
