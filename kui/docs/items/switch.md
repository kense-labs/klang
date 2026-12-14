# Switch

Toggle a setting that takes effect immediately.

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
kui add switch
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.switch;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_switch::new("switch");
    kui_switch::render(state, ui)
}
```

with_checked sets the initial value. set_checked synchronizes host updates without echoing a change event.

## Interaction

Click the label or activate with Enter or Space. A disabled switch ignores input. An 18px thumb stretches by 5px on press and glides across its 42 × 24px track.

## Shape

The 42 × 24px track uses `Theme.tokens.radius.full`, giving semicircular 12px ends; the 18px thumb remains circular and becomes a capsule while stretched. This is an explicit exception to KUI's 8px rectangular surface rule (user instruction, 2026-11-05). Embedded examples, including simulated failures, network interruptions and Cookie settings, keep this default. `with_track_radius(Pixels)` remains an explicit host override; the examples do not force 8px.

- Event: `bool`.
- Preview: [English](/en/kui/components/switch/) · [中文](/kui/components/switch/).
