# Sunburst

Explore hierarchical values as nested rings.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add sunburst`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.sunburst;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_sunburst::new("sunburst");
    kui_sunburst::render(state, ui)
}
```

## Interaction

Node IDs must be unique. Branch values are sums of children; non-finite and negative leaf values contribute zero.

## API

`with_value_format(prefix, suffix, decimals)` formats totals in host display units. `set_header(subtitle, extra, cx)` supplies an optional period label and filter view. The legend appears below the chart.

`set_root` · `(SunburstNode, kui_ui::Ui&)`

Use arrow keys to select, Enter to focus, and Escape to return. Each label is shaped as one horizontal line so the text keeps its reading order. Labels are hidden when a segment is too small.

Event: `SunburstFocus`.

## Motion

Arc geometry and center digits transition between levels; reduced motion updates directly.

Desktop GPU and web use the exact same pure K KUI component.
