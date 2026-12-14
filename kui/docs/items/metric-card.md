# MetricCard

Read one metric in the context of its change and comparison period.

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
kui add metric-card
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.metric_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_metric_card::new("metric-card");
    kui_metric_card::render(state, ui)
}
```

## Interaction

Pass the absolute value, percentage change and the comparison period.

## API

`update_metric` · `(f32, f32, comparison)`

Pass the absolute value, percentage change and the comparison period.

## Motion

Decimal places roll independently with a stagger on entry. Metric changes retarget the wheels, while the comparison and description crossfade.

Desktop GPU and web use the exact same pure K KUI component.
