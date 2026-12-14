# Sparkline

Inspect the shape of a compact time series.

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
kui add sparkline
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.sparkline;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_sparkline::new("sparkline");
    kui_sparkline::render(state, ui)
}
```

## Interaction

Inspect a compact series with the pointer or arrow keys.

## API

`set_samples` · `Vec<Sample>`

Inspect a compact series with the pointer or arrow keys.

Event: `InspectSample`.

## Motion

The line is revealed across the plot on entry. A new range interpolates the sampled shape; the inspection marker moves between neighboring points.

Desktop GPU and web use the exact same pure K KUI component.
