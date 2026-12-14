# Inline edit

Rename a project or edit its description in place, with validation and retry.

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
kui add inline-edit
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.inline_edit;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_inline_edit::new("inline-edit");
    kui_inline_edit::render(state, ui)
}
```

Subscribe to SaveRequest and call finish with its revision and result. An outdated response is ignored.

## Interaction

Activate the value to edit. Enter saves, Escape cancels, leaving saves. Shift+Enter inserts a line in descriptions. The pending draft appears immediately. Success draws a check; failure shows the saved value and a retry.

- Event: `SaveRequest`.
- Preview: [English](/en/kui/components/inline-edit/) · [中文](/kui/components/inline-edit/).
