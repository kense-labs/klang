# Drawer

Open a side sheet for a focused task and return to the trigger.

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
kui add drawer
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.drawer;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_drawer::new("drawer");
    kui_drawer::render(state, ui)
}
```

## Interaction

Open the side sheet, Tab within its contents, Escape to dismiss.

## API

`set_open` · `(&mut self, bool, kui_ui::Ui&)`

Provide a trigger, heading and body builder. Subscribe to Opened and Closed.

Event: `DrawerEvent`.

## Motion

The sheet slides from its edge; the scrim fades separately. A header drag past one third or a quick flick closes it; reduced motion uses opacity.

Desktop GPU and web use the exact same pure K KUI component.
