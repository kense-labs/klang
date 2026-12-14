# Animated counter

Give a changing total a directional, place-keyed digit roll.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add animated-counter`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.animated_counter;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_animated_counter::new("animated-counter");
    kui_animated_counter::render(state, ui)
}
```

## Interaction

The host supplies values. Non-finite updates are ignored; formatting uses comma grouping and up to six decimal places.

## API

`set_value` · `(f64, kui_ui::Ui&)`

Use with_label, with_prefix, with_suffix, with_decimals and with_size. Opt into a first reveal with with_animate_on_view(true); it starts at 60% visibility. Hosts call set_visible when hiding the control.

Event: `—`.

## Motion

Digits retain their place and spring toward the updated value; reduced motion updates immediately.

Desktop GPU and web use the exact same pure K KUI component.
