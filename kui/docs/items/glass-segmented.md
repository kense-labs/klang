# Glass segmented

Switch a view on a translucent segmented surface.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add glass-segmented`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.glass_segmented;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_glass_segmented::new("glass-segmented");
    kui_glass_segmented::render(state, ui)
}
```

## Interaction

Use arrows, Home and End to select; drag the selected segment or fling it to settle on another enabled item.

## API

`set_value` · `(&str, kui_ui::Ui&)`

Provide stable option values and optional icons or badges. Subscribe to GlassSegmentChanged to update the host. The surface is translucent; true background blur is not currently available.

Event: `GlassSegmentChanged`.

## Motion

Leading and trailing edges move on independent springs and narrow while stretched. Reduced motion tracks directly and jumps on selection.

Desktop GPU and web use the exact same pure K KUI component.

## Shape

The 36px / 44px glass track, each option and its stretchable selection use `Theme.tokens.radius.full`. They retain semicircular capsule ends while the two highlight edges move independently. This is an explicit exception to KUI's 8px rectangular surface rule (user instruction, 2026-11-05); it does not change the existing drag, keyboard or reduced-motion behavior.
