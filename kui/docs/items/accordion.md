# Accordion

Expand sections in a compact stack of disclosures.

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
kui add accordion
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.accordion;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_accordion::new("accordion");
    kui_accordion::render(state, ui)
}
```

## Interaction

Click a heading to toggle. Arrow keys, Home and End navigate headers.

## API

`multiple` · `(self, bool) → Self`

The selected initial index is optional. Event data contains index and expanded.

Event: `AccordionChanged`.

## Motion

The measured panel height, content opacity, 6px content offset and chevron follow the disclosure. A reversal keeps the current height.

Desktop GPU and web use the exact same pure K KUI component.
