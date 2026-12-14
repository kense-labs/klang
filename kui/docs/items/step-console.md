# StepConsole

Follow multi-stage execution steps beside a docked, filterable step log console.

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
kui add step-console
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.step_console;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_step_console::new("step-console");
    kui_step_console::render(state, ui)
}
```

## Interaction

Select any stage on the left to inspect its summary, diagnostic note, metrics, and scoped logs. Toggle Auto-follow to track failed or active stages automatically, switch between Current step and All logs, or isolate Error entries.

## API

`new` · `(id, title, Vec<StepStage>, Vec<StepLogLine>) → Self`

`set_stages`, `set_logs`, `push_log`, and `select_stage` update live execution state. `selected_stage_id` and `visible_logs` inspect the current selection.

Event: `StepSelected`.

Desktop GPU and web use the exact same pure K KUI component.
