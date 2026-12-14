# DetailCard

Open a summary card to inspect its additional detail.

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
kui add expandable-card
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.expandable_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_expandable_card::new("expandable-card");
    kui_expandable_card::render(state, ui)
}
```

## Interaction

Activate the summary to reveal or collapse details in place.

## API

`set_expanded` · `(&mut self, bool, kui_ui::Ui&)`

Pass the title, summary and a body builder. Subscribe to the expanded state.

Event: `DetailsChanged`.

## Motion

Width and measured height change on a shared spring. Details keep the open width and fade in after expansion starts; the arrow rotates.

Desktop GPU and web use the exact same pure K KUI component.
