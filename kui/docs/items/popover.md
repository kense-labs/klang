# Popover

Keep contextual information beside the control that opened it.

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
kui add popover
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.popover;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_popover::new("popover");
    kui_popover::render(state, ui)
}
```

with_cancel adds a dismiss action. with_body mounts interactive host content.

## Interaction

Enter opens the panel. Escape returns to the trigger. Clicking outside dismisses. The surface fades and travels 5px from its anchor. It flips above near the bottom edge.

- Event: `SurfaceEvent`.
- Preview: [English](/en/kui/components/popover/) · [中文](/kui/components/popover/).
