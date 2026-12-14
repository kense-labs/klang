# DailyActivity

Explore activity day by day over a longer interval.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Library examples use `kui::` imports. Call `kui::init_theme()` before rendering the first frame.
See the [platform guide](https://github.com/kense-labs/KUI/blob/main/docs/PLATFORMS.md)
for features and host setup. Use `kui.engine.gpu` for native Metal/Vulkan/D3D12 or `kui.engine.wasm_bridge` for WebAssembly.

To own this component's source instead:

```bash
kui init
kui add activity-heatmap
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.activity_heatmap;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_activity_heatmap::new("activity-heatmap");
    kui_activity_heatmap::render(state, ui)
}
```

## Interaction

One column holds seven chronological days. Arrow keys move by day or week.

## API

`set_samples` · `Vec<Sample>`

set_first_weekday aligns the first sample to a weekday (Sunday = 0). Left/Right move by week, Up/Down by day.

Event: `InspectSample`.

## Motion

Cells appear diagonally across the calendar. Changes between years propagate by diagonal rank and retarget from the currently displayed intensity.

Desktop GPU and web use the exact same pure K KUI component.
