# Action swap

Follow a person, save an article, or send an invitation and recover from a simulated network failure.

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
kui add action-swap
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.action_swap;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_action_swap::new("action-swap");
    kui_action_swap::render(state, ui)
}
```

Mount the entity as a KUI child. Keep selected state only after host acknowledgement. A failed invitation can be retried once the connection is restored.

Only changed letters move. Without a working label, the pending button narrows to a square with control-radius corners.

## Interface

The control uses the theme’s `radius.md` (8px by default).

- Event: `Commit { ticket, next }`.
- API: `complete(ticket, ok, cx)`.
- Implementation: `registry/src/components/action_swap.rs`.
- Preview: [English](/en/kui/components/action-swap/) · [中文](/kui/components/action-swap/).
