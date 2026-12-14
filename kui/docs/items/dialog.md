# Dialog

Review and confirm an interrupting decision in a modal surface.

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
kui add dialog
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.dialog;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_dialog::new("dialog");
    kui_dialog::render(state, ui)
}
```

Subscribe to Opened, Closed and Confirmed. with_body accepts a custom view factory.

## Interaction

Open with Enter. Tab cycles through the dialog. Escape dismisses and restores trigger focus. The backdrop fades while the panel rises 8px. Closing reverses the current spring.

- Event: `SurfaceEvent`.
- Preview: [English](/en/kui/components/dialog/) · [中文](/kui/components/dialog/).
