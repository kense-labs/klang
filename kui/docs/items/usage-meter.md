# UsageMeter

Compare named allocations with a fixed capacity.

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
kui add usage-meter
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.usage_meter;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_usage_meter::new("usage-meter");
    kui_usage_meter::render(state, ui)
}
```

## Interaction

Specify capacity, units and labeled allocations. Selecting a legend item emphasizes its segment.

## API

`set_usage` · `(f32, Vec<Allocation>)`

Specify capacity, units and labeled allocations. Selecting a legend item emphasizes its segment.

## Motion

On first paint the segments grow with 70ms offsets. Quota and amount changes retarget the displayed values and their widths together.

Desktop GPU and web use the exact same pure K KUI component.
