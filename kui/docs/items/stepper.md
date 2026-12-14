# Stepper

Guide a user through the stages of a sequential workflow.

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
kui add stepper
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.stepper;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_stepper::new("stepper");
    kui_stepper::render(state, ui)
}
```

## Interaction

Continue advances; earlier steps remain available. The last action emits Finished.

## API

`select` · `usize`

Use `with_compact(true)` with `set_vertical(true, cx)` to place the marker rail beside the form. The default vertical layout also labels each step. The 28px markers and 2px connectors share an axis in both orientations.

Event: `StepEvent`.

## Motion

The active ring scales, completed markers draw their check, and connectors fill in sequence. Validation can hold a step in place and change the message.

Desktop GPU and web use the exact same pure K KUI component.
