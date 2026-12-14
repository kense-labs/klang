# Tabs

Navigate peer views while preserving the application state of each panel.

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
kui add tabs
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tabs;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tabs::new("tabs");
    kui_tabs::render(state, ui)
}
```

Give each TabPage a stable value. Capture an existing Entity for a stateful panel.

## Interaction

Left and Right move between enabled tabs. Home and End jump to the edges. One selection surface glides across the rail. Incoming content slides 8px in the direction of travel.

- Event: `TabChanged`.
- Preview: [English](/en/kui/components/tabs/) · [中文](/kui/components/tabs/).
