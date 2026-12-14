# InViewTitle

Reveal a heading when at least 45% is visible.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add in-view-title`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.in_view_title;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_in_view_title::new("in-view-title");
    kui_in_view_title::render(state, ui)
}
```

## Interaction

Use once for a one-time entrance, or disable it to replay.

## API

`with_once` · `(bool) -> Self`

Use once for a one-time entrance, or disable it to replay.

Event: `—`.

## Motion

The title rises and fades in; reduced motion displays it immediately.

Desktop GPU and web use the exact same pure K KUI component.
