# Elastic slider

Adjust one value using an elastic track and value bubble.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add elastic-slider`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.elastic_slider;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_elastic_slider::new("elastic-slider");
    kui_elastic_slider::render(state, ui)
}
```

## Interaction

Drag, click the rail or use arrow keys to change the value.

## API

`set_value` · `(f64, kui_ui::Ui&)`

Supply a range, step, starting value and suffix. ElasticChanged emits the current value.

Event: `ElasticChanged`.

## Motion

The thumb strains past a bound and springs back; reduced motion suppresses the stretch.

Desktop GPU and web use the exact same pure K KUI component.
