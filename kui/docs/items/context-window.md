# CapacityBands

Inspect how different parts of a conversation consume its context budget.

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
kui add context-window
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.context_window;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_context_window::new("context-window");
    kui_context_window::render(state, ui)
}
```

## Interaction

Allocate 200 cells across ordered token categories, free space and reserved output.

## API

`used` · `(&self) -> u64`

Supply ordered Band totals, capacity, reserve and threshold. In response to CapacityAction, apply the host result. After a successful compaction call did_compact(previous_used, cx) with the pre-commit total.

Event: `CapacityAction`.

## Motion

After the host commits a smaller allocation, the first affected grid cell dims immediately. Subsequent cells start 6ms apart; over 720ms each reaches 0.35 opacity at 55%, then lands on the new allocation. A fresh compaction keeps the currently painted alpha and colour. Reduced motion settles on the first frame.

Desktop GPU and web use the exact same pure K KUI component.
