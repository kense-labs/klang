# Hold to confirm

A deliberate hold fills the button before it commits.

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
kui add hold-to-confirm
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.hold_to_confirm;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_hold_to_confirm::new("hold-to-confirm");
    kui_hold_to_confirm::render(state, ui)
}
```

The default duration is 1200ms. Holding(bool) starts and stops hints; Confirmed fires once until reset.

## Interaction

Hold Space or Enter for 1.2 seconds. Releasing early or leaving focus cancels. Restore resets the example. The advancing fill is linear. Release reverses the fill on a spring; a quick re-press continues from the visible edge. Reduced motion preserves the hold duration.

- Event: `HoldEvent`.
- Preview: [English](/en/kui/components/hold-to-confirm/) · [中文](/kui/components/hold-to-confirm/).
