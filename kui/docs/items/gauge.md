# Gauge

Show a value against a known range with a named status.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add gauge`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.gauge;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_gauge::new("gauge");
    kui_gauge::render(state, ui)
}
```

## Interaction

The host owns the value. The display clamps to the range; non-finite updates are ignored.

## API

`set_value` · `(f32, kui_ui::Ui&)`

Use with_range, with_detail, with_tone and with_thresholds to configure the meter.

Event: `—`.

## Motion

The arc and displayed count follow one spring; reduced motion reaches the target immediately.

Desktop GPU and web use the exact same pure K KUI component.
