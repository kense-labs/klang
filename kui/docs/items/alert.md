# Alert

Keep a persistent status message and its recovery action together.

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
kui add alert
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.alert;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_alert::new("alert");
    kui_alert::render(state, ui)
}
```

## Interaction

Offer one recovery action for a persistent status.

## API

`replace` · `Alert`

Offer one recovery action for a persistent status.

Event: `AlertAction`.

## Motion

Changing severity reveals the incoming symbol while the previous one recedes. Heading and detail rise and fade independently.

Desktop GPU and web use the exact same pure K KUI component.
