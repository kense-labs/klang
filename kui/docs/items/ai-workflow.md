# AI workflow

Build and test a short host-driven automation with a branch.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add ai-workflow`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ai_workflow;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ai_workflow::new("ai-workflow");
    kui_ai_workflow::render(state, ui)
}
```

## Interaction

The host executes steps and resolves matching request IDs. Stop emits Cancel and rejects late responses; Retry resumes the failed step. Branch results must reference a supplied path. The simulated preview sends nothing and offers Passes, Fails, Loading and Empty scenarios. The empty example lists available triggers; triggers in configured workflows cannot be removed through the step list.

## API

`resolve` · `(u64, Result<WorkflowResult, const u8[:]>, kui_ui::Ui&)`

Subscribe to RunStep (which contains Box<WorkflowStep>) and Cancel; call resolve with an output, duration and branch path when applicable. Changed reports editor updates. Provide stable unique step and path IDs.

Use set_loading(bool, cx) for a loading skeleton. Loading cancels any pending run. The step picker searches title, app, and detail. Use Up or Down to move, Enter to add, and Escape to close.

Event: `WorkflowEvent`.

## Motion

A 240 ms marker traces the incoming connector as a step starts. Completed results expand to their measured height and fade in under their step over 240 ms. Reduced motion shows each state immediately. The branch list switches immediately.

Desktop GPU and web use the exact same pure K KUI component.
