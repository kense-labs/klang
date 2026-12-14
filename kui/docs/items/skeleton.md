# Skeleton

Reserve the shape of content while a view is loading.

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
kui add skeleton
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.skeleton;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_skeleton::new("skeleton");
    kui_skeleton::render(state, ui)
}
```

## Interaction

Provide an accessible loading label and relative line widths. Replace the placeholder when data arrives.

## API

`with_avatar` · `Self → Self`

Provide an accessible loading label and relative line widths. Replace the placeholder when data arrives.

## Motion

Placeholder blocks pulse in sequence every 1.8s, offset by 90ms. They stop after eleven cycles and remain static under reduced motion.

Desktop GPU and web use the exact same pure K KUI component.
