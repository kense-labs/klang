# Timeline

Read chronological updates grouped by date.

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
kui add timeline
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.timeline;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_timeline::new("timeline");
    kui_timeline::render(state, ui)
}
```

## Interaction

Group consecutive entries by day. Activate an entry for its detail.

## API

`prepend` · `TimelineEntry`

Group consecutive entries by day. Activate an entry for its detail.

## Motion

New entries open measured space above their neighbors. The marker grows before its stem extends. Detail disclosures stay mounted during exit and reverse from their current height.

Desktop GPU and web use the exact same pure K KUI component.
