# Scrub input

Edit a numeric value or drag its label to adjust it.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add scrub-input`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.scrub_input;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_scrub_input::new("scrub-input");
    kui_scrub_input::render(state, ui)
}
```

## Interaction

Drag the label; Shift and Alt use coarse and fine steps. Type an arithmetic expression with an accepted suffix; click the unit to cycle available units. Vertical touch gestures are left for scrolling.

## API

`with_wrap` · `(bool) -> Self`

Set bounds, step, initial value, accepted units and optional wrapping. with_units supplies unit labels; changing units does not convert numeric values. ScrubChanged, ScrubCommitted and ScrubUnitChanged report user changes. Invalid expressions restore the previous value.

Event: `ScrubChanged / ScrubCommitted / ScrubUnitChanged`.

## Motion

Dragging past a non-wrapping limit strains the field and springs back on release. Reduced motion skips the strain.

Desktop GPU and web use the exact same pure K KUI component.
