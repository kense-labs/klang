# Combobox

Filter single-choice options by name or keyword without losing the committed value.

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
kui add combobox
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.combobox;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_combobox::new("combobox");
    kui_combobox::render(state, ui)
}
```

PickerOption supports aliases and disabled rows. Clearing emits SelectionChanged(None).

## Interaction

Type to filter, use arrows to highlight and Enter to choose. Escape discards the query. The caret rotates on open. The list springs to its filtered height.

- Event: `SelectionChanged`.
- Preview: [English](/en/kui/components/combobox/) · [中文](/kui/components/combobox/).
