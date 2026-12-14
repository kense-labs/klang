# PreviewCard

Inspect an identity or link without leaving the surrounding content.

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
kui add hover-card
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.hover_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_hover_card::new("hover-card");
    kui_hover_card::render(state, ui)
}
```

## Interaction

Hover, focus or tap the identity. The panel stays available when the pointer crosses onto it.

## API

`new` · `(name, badge, body, &mut App) → Self`

Pass the identity and a body factory that can render rich content.

Event: `—`.

## Motion

Pointer intent opens after 500ms and closes after 140ms. The edge offset and opacity are independent; reduced motion uses a short fade.

Desktop GPU and web use the exact same pure K KUI component.
