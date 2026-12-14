# ResizablePanels

Distribute horizontal space between adjacent panes.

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
kui add resizable-panels
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.resizable_panels;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_resizable_panels::new("resizable-panels");
    kui_resizable_panels::render(state, ui)
}
```

Give the group a definite height. Pane shares are relative weights. LayoutChanged contains settled percentages in pane order.

## Interaction

Drag a divider or use Left and Right in 16px steps. Shift increases the step to 64px. Enter collapses or restores a collapsible neighbour. Dragging follows the pointer. Limits resist and release springs the divider into place.

- Event: `LayoutChanged`.
- Preview: [English](/en/kui/components/resizable-panels/) · [中文](/kui/components/resizable-panels/).
