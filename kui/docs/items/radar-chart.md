# Radar chart

Compare multiple profiles across shared dimensions.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add radar-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.radar_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_radar_chart::new("radar-chart");
    kui_radar_chart::render(state, ui)
}
```

## Interaction

Axes are capped at twelve (further axes are truncated); fewer are allowed. Missing and non-finite values render as zero; values are clamped to 0–100.

## API

`set_profiles` · `(Vec<RadarProfile>, kui_ui::Ui&)`

Set axes and profiles at construction; replace profiles with set_profiles. Arrows or axis buttons inspect values.

Event: `RadarInspect`.

## Motion

Matching profile IDs retain their current vertex positions as values change; reduced motion updates immediately.

Desktop GPU and web use the exact same pure K KUI component.
