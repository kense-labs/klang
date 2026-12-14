# TaskPlan

Review an ordered execution plan and change the sequence of its steps.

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
kui add agent-plan
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_plan;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_plan::new("agent-plan");
    kui_agent_plan::render(state, ui)
}
```

## Interaction

Rename, drag, add or remove steps in draft. Alt plus the arrow keys reorder a step. Approve to run; pause, resume, retry or skip a failed step.


## API

`new` · `(id, goal, Vec<String>, window, cx)`

TaskPlan takes a goal and ordered step titles. Set model for the named model mark. Listen for PlanEvent and update completed; fail_current exposes recovery for the current step.

Event: `PlanEvent`.


## Motion

Completion moves the progress line over 260ms and draws a check over 220ms. Running uses a spinner and a changing title tone; reduced motion leaves both still.

Desktop GPU and web use the exact same pure K KUI component.
