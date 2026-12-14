# DonutChart

Inspect the contribution of each source to a whole.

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
kui add donut-chart
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.donut_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_donut_chart::new("donut-chart");
    kui_donut_chart::render(state, ui)
}
```

## Interaction

Inspect a slice or its legend entry to read its contribution.

## API

`set_samples` · `Vec<Sample>`

Inspect a slice or its legend entry to read its contribution.

Event: `InspectSample`.

## Motion

Segments sweep from twelve o’clock with delayed trailing edges. Range changes and toggling a legend row retarget live values, and inspecting a slice lifts it radially.

Desktop GPU and web use the exact same pure K KUI component.
