# SetupChecklist

Track independent setup tasks and their instructions.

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
kui add onboarding-checklist
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.onboarding_checklist;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_onboarding_checklist::new("onboarding-checklist");
    kui_onboarding_checklist::render(state, ui)
}
```

## Interaction

Expand a task to read instructions. Its separate completion control updates the count.

## API

`new` · `(heading, Vec<ChecklistItem>)`

Expand a task to read instructions. Its separate completion control updates the count.

Event: `TaskChanged`.

## Motion

Task details, the completed group, and the whole list fold through their measured heights. A checked task stays in place for 720ms before joining the completed group.

Desktop GPU and web use the exact same pure K KUI component.
