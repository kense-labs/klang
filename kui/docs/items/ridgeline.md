# Ridgeline

Compare distributions and inspect their quartiles.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add ridgeline`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ridgeline;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ridgeline::new("ridgeline");
    kui_ridgeline::render(state, ui)
}
```

## Interaction

Non-finite samples are ignored; IDs stay stable between datasets.

## API

`set_series` · `(Vec<RidgeSeries>, kui_ui::Ui&)`

Use pointer, touch or arrow keys to inspect a ridge and its quartiles.

Event: `RidgeInspect`.

## Motion

Curves interpolate on a shared grid and the selected ridge lifts. Reduced motion updates directly.

Desktop GPU and web use the exact same pure K KUI component.
