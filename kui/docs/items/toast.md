# Toast

Acknowledge a short-lived outcome with an optional follow-up action.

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
kui add toast
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.toast;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_toast::new("toast");
    kui_toast::render(state, ui)
}
```

## Interaction

Call show on the entity. Hover pauses dismissal. Undo and dismiss are distinct events.

## API

`show` · `(message, Option<const u8[:]>, Duration)`

Call show on the entity. Hover pauses dismissal. Undo and dismiss are distinct events.

Event: `ToastEvent`.

## Motion

The notification rises 16px, draws its check and fades out while dropping 8px. Drag can dismiss it and hover pauses its timeout.

Desktop GPU and web use the exact same pure K KUI component.
