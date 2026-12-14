# Countdown

Show the remaining time until a deadline.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add countdown`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.countdown;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_countdown::new("countdown");
    kui_countdown::render(state, ui)
}
```

## Interaction

The display updates until zero, then shows the completion label.

## API

`reset` · `(Duration, kui_ui::Ui&)`

Supply a duration and an optional completion label. CountdownFinished fires once; reset starts a new run.

Event: `CountdownFinished`.

## Motion

Digital reels roll to each new value with a 0.26s spring; reduced motion snaps. The completion transition is currently not sampled at render time, so the finished state switches without a fade.

Desktop GPU and web use the exact same pure K KUI component.
