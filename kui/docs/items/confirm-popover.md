# ConfirmPopover

Ask for a deliberate confirmation near a consequential action.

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
kui add confirm-popover
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.confirm_popover;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_confirm_popover::new("confirm-popover");
    kui_confirm_popover::render(state, ui)
}
```

## Interaction

The 32px confirmation field has 12px of horizontal padding. Clicking the padding focuses the text editor. Enter submits once the full phrase matches and input composition has finished. A failed request can be retried in place.

## API

`resolve` · `(&mut self, ticket: u64, ok: bool, kui_ui::Ui&)`

Subscribe to a request ticket and call resolve with that same ticket after the host operation completes.

Event: `ConfirmRequested`.

## Motion

Width and height grow from the trigger while the 8px radius stays fixed. The content keeps its expanded width and fades in after the surface starts opening.

The progress and success fills use the same 8px rounded face as the confirmation button. Progress reveals that full-size face through a rectangular clip, keeping the moving fill edge straight and the outer corners rounded. The inverted label uses the same clip, so it stays aligned as the button widens.

Desktop GPU and web use the exact same pure K KUI component.
