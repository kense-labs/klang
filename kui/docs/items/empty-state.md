# EmptyState

Explain an empty view and offer a next action.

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
kui add empty-state
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.empty_state;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_empty_state::new("empty-state");
    kui_empty_state::render(state, ui)
}
```

Keep the entity mounted and call set_content to change its message. Subscribe to EmptyAction to handle its optional button.

## Interaction

Tab to the optional action. Enter or Space activates it. The old copy rises out while the new copy and icon enter. The body height follows its content.

- Event: `EmptyAction`.
- Preview: [English](/en/kui/components/empty-state/) · [中文](/kui/components/empty-state/).
