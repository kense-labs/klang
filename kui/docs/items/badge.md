# Badge

Mark a status or category with a compact text label.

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
kui add badge
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.badge;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_badge::new("badge");
    kui_badge::render(state, ui)
}
```

## Interaction

Use a short label and tone to identify a status without relying solely on hue.

## API

`set` · `(label, BadgeTone)`

Use a short label and tone to identify a status without relying solely on hue.

## Motion

Changed text crosses over in place with a short directional rise. The foreground, fill and border transition between severity colors.

Desktop GPU and web use the exact same pure K KUI component.
