# Ruler slider

Choose a precise value by moving a tape under a fixed needle.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add ruler-slider`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ruler_slider;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ruler_slider::new("ruler-slider");
    kui_ruler_slider::render(state, ui)
}
```

## Interaction

Drag or tap the tape, use arrow keys, or scroll horizontally. Home and End go to the bounds.

## API

`with_unit` · `(impl const u8[:]) -> Self`

Set bounds, step, initial value, unit, major tick spacing and disabled state. RulerChanged reports changes; RulerCommitted reports releases and key or scroll actions.

Event: `RulerChanged / RulerCommitted`.

## Motion

The tape springs to a tick and changed digits roll; reduced motion removes the spring and digit animation.

The readout uses tabular numerals in persistent, fixed-advance columns with a stable 34px line box and baseline. Decimal precision follows the minimum and step: a 0.5 step retains one fractional digit, including `70.0`, so the decimal point and unit do not shift at whole values. Fast updates retarget each digit from its current position; a carry opens or closes only the new column's width. Rest and motion use the same layout.

Desktop GPU and web use the exact same pure K KUI component.
