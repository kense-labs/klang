# BarChart

Compare categorical measurements on the same scale.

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
kui add bar-chart
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.bar_chart;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_bar_chart::new("bar-chart");
    kui_bar_chart::render(state, ui)
}
```

## Interaction

Read or compare labeled categories with a shared vertical scale.

## API

`set_samples` · `Vec<Sample>`

Read or compare labeled categories with a shared vertical scale.

Event: `InspectSample`.

## Motion

Bars rise in a short stagger on entry. Keyed bars retain position and height through range changes; removed bars shrink away.

Desktop GPU and web use the exact same pure K KUI component.
