# Context menu

Right-click a project to open its commands at the pointer, or tap the project to open below it.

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
kui add context-menu
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.context_menu;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_context_menu::new("context-menu");
    kui_context_menu::render(state, ui)
}
```

Provide a target renderer and MenuItem list. Pointer placement and keyboard navigation share the same selection event.

## Interaction

Right-click, tap, or press Shift+F10 on the target. Use arrows, Home and End to navigate; Enter selects, Escape dismisses. The panel opens at the pointer and stays inside the viewport. Destructive commands retain a distinct highlight.

- Event: `MenuSelection`.
- Preview: [English](/en/kui/components/context-menu/) · [中文](/kui/components/context-menu/).
