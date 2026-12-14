# Copy button

Copy a link or an invite code using the system clipboard.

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
kui add copy-button
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.copy_button;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_copy_button::new("copy-button");
    kui_copy_button::render(state, ui)
}
```

Mount the entity as a KUI child. Copy feedback follows the platform write result. A denied write shows failure and permits a retry.

After a successful write, the old word fades out in 100ms, the new word enters in 160ms, and the check draws from 40–260ms. Feedback resets after 1.9s.

## Interface

The control uses the theme’s `radius.md` (8px by default).

- Event: `CopyResult(bool)`.
- API: `icon_only()`.
- Implementation: `registry/src/components/copy_button.rs`.
- Preview: [English](/en/kui/components/copy-button/) · [中文](/kui/components/copy-button/).
