# Model training

Explain the stages of an illustrative model training run.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add model-training`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.model_training;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_model_training::new("model-training");
    kui_model_training::render(state, ui)
}
```

## Interaction

Values are illustrative and must not be presented as actual training metrics. The host should synchronize visibility to stop animation off screen.

## API

`set_config` · `(TrainingConfig, kui_ui::Ui&)`

Configure data counts, classes, epochs, loss and target through TrainingConfig. Use stage buttons or set_step to inspect and set_paused for playback.

Event: `TrainingStepChanged, TrainingPlaybackChanged`.

## Motion

A 21-second sequence shows signal travel, learning, loss and evaluation. Signals travel along the curved links between layers. Training and held-out data sit beside the network on wider layouts and above it on narrow layouts. Loss and epoch appear below the network. Reduced motion shows a still frame.

Desktop GPU and web use the exact same pure K KUI component.
