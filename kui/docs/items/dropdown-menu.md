# Dropdown menu

Keep a short list of project commands beside a labelled trigger.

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
kui add dropdown-menu
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.dropdown_menu;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_dropdown_menu::new("dropdown-menu");
    kui_dropdown_menu::render(state, ui)
}
```

Construct with a label and MenuItem list; subscribe to MenuSelection for the stable command ID.

## Interaction

Enter, Space or Down opens. Arrows wrap through enabled commands; Home, End and initial letters navigate. Escape returns focus. A short stagger reveals the rows. One highlight glides between pointer targets and lands directly on keyboard targets.

- Event: `MenuSelection`.
- Preview: [English](/en/kui/components/dropdown-menu/) · [中文](/kui/components/dropdown-menu/).
