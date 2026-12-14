# Image compare

Compare two images using a movable divider.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add image-compare`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.image_compare;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_image_compare::new("image-compare");
    kui_image_compare::render(state, ui)
}
```

## Interaction

Drag the divider, or use arrows, Home and End. Shift changes in larger steps.

## API

`with_position` · `(f32) -> Self`

Position is a fraction from 0 to 1; images are supplied by the host.

Event: `CompareChanged(f32)`.

## Motion

Keyboard and host updates settle with a spring; pointer and touch track input.

Desktop GPU and web use the exact same pure K KUI component.
