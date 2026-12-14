# Race bar chart

Inspect and compare changing data.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add race-bar-chart`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.race_bar_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_race_bar_chart::new("race-bar-chart");
    kui_race_bar_chart::render(state, ui)
}
```

## Interaction

Use stable unique IDs. Non-finite and negative values are treated as zero.

## API

`set_entries` · `(Vec<RaceEntry>, kui_ui::Ui&)`

The host supplies and updates values. Use the keyboard or pointer to inspect.

Event: `RaceInspect`, `RaceFrameChanged`, `RacePlaybackChanged`.

## Motion

Stable IDs animate from their current positions to updated values. Reduced motion updates immediately.

Desktop GPU and web use the exact same pure K KUI component.
