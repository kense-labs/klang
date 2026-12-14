# LineChart

Compare reported and prior values across the same sample positions.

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
kui add line-chart
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.line_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_line_chart::new("line-chart");
    kui_line_chart::render(state, ui)
}
```

## Interaction

Compare a primary series with optional comparison values. Toggle the comparison and inspect aligned samples.

## API

`set_samples` · `Vec<Sample>`

Compare a primary series with optional comparison values. Toggle the comparison and inspect aligned samples.

Event: `InspectSample`.

## Motion

The initial line is revealed from left to right. A new range morphs the curve, comparison data fades independently, and the inspection cursor follows the pointer.

Desktop GPU and web use the exact same pure K KUI component.
