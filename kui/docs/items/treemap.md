# Treemap

Explore hierarchical values with a responsive squarified layout.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add treemap`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.treemap;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_treemap::new("treemap");
    kui_treemap::render(state, ui)
}
```

## Interaction

IDs must be unique within each level. An empty parent value uses the sum of its children.

## API

`set_tiles` · `(Vec<TreeTile>, kui_ui::Ui&)`

Use with_metrics for sizes and with_shades for explicit colors. For numeric shading, use with_shade_values and with_color_scales; with_branch_hues preserves each branch's hue.

Event: `TreemapInspect`.

## Motion

Tiles zoom during drill-down, and matching IDs reflow when the metric changes; reduced motion updates directly.

Desktop GPU and web use the exact same pure K KUI component.
