# Waffle chart

Compare category shares in a 100-cell grid.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add waffle-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.waffle_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_waffle_chart::new("waffle-chart");
    kui_waffle_chart::render(state, ui)
}
```

## Interaction

Legend toggles filter categories; at least one remains visible. Arrow keys inspect grid cells.

## API

`set_categories` · `(Vec<WaffleCategory>, kui_ui::Ui&)`

Supply stable category IDs, labels and values. The theme assigns series colors by default. Use `WaffleCategory::with_color(Hsla)` to override a category color. Subscribe to `WaffleInspect` for the active category.

Event: `WaffleInspect`.

## Motion

Cells retain identity and spring to their new positions; reduced motion places them immediately.

Desktop GPU and web use the exact same pure K KUI component.
