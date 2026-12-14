# ModelSheet

Inspect a model’s capabilities and select it for a task.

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
kui add model-card
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.model_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_model_card::new("model-card");
    kui_model_card::render(state, ui)
}
```

## Interaction

Compare model limits and prices using data from the host. Sample estimates use 80% input.

## API

`choose` · `(index, cx)`

Model provides limits, input/output prices and normalized benchmark scores. ModelChanged reports the selected index.

Event: `ModelChanged`.

## Motion

The model name and description crossfade, while limits, input cost and normalized benchmark bars interpolate. The monthly volume slider updates the estimate synchronously.

Desktop GPU and web use the exact same pure K KUI component.
