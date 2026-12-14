# Funnel chart

Inspect conversion across ordered stages and compare two segments.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add funnel-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.funnel_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_funnel_chart::new("funnel-chart");
    kui_funnel_chart::render(state, ui)
}
```

## Interaction

Stages use stable IDs. Values follow segment order; invalid and negative values count as zero.

## API

`set_stages` · `(Vec<FunnelStage>, kui_ui::Ui&)`

Select a segment or compare two segments; inspect stages with pointer, touch or arrow keys. Call set_visible(false, cx) when the embedding host hides the chart; particle phase resumes without a catch-up jump. with_flow and set_flow control the optional particles.

Event: `FunnelInspect`.

## Motion

Bands morph from their current shape. Flow stops outside the viewport or under reduced motion.

Desktop GPU and web use the exact same pure K KUI component.
