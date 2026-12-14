# Training run

Monitor a host-controlled training job and inspect train and validation loss.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add training-run`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.training_run;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_training_run::new("training-run");
    kui_training_run::render(state, ui)
}
```

## Interaction

The preview begins in Queued and offers Healthy run and Out of memory. Selecting either starts a fresh simulated run.

Status, metrics, events, errors and endpoint come from the host; the component does not train or deploy. Actions are opt-in and must be resolved by request ID. Cancel requires two presses within three seconds.

## API

`resolve` · `(u64, Result<TrainingRunSnapshot, const u8[:]>, kui_ui::Ui&)`

Provide a TrainingRunSnapshot, enable actions with with_actions, subscribe to TrainingRunRequest and call resolve. Supply a fixed positive loss ceiling when needed; the default is 2. Chart focus accepts arrows, Shift+arrows, Home, End and Escape.

Event: `TrainingRunRequest`.

## Motion

The demo is simulated and pauses its updates when hidden. Curves currently update directly without smoothing; pointer scrubbing, result-card transitions and real screen-reader, responsive, desktop and Web acceptance remain pending.

Desktop GPU and web use the exact same pure K KUI component.
