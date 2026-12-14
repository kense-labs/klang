# Card

Present related media, descriptive text and independent content actions.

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
kui add card
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_card::new("card");
    kui_card::render(state, ui)
}
```

## Interaction

The title opens content. Save toggles the bookmark independently.

## API

`with_cover` · `impl Into<ImageSource>`

The title opens content. Save toggles the bookmark independently.

Event: `CardEvent`.

## Motion

Hover lifts the surface and eases the cover zoom. Opening expands from the measured card bounds. Escape or the close action retraces the expansion.

Desktop GPU and web use the exact same pure K KUI component.
