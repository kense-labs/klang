# Experiment card

An A/B test card in two lines that quietly unfolds on hover—variants cross-linked to a miniature chart, a metric switcher with rolling numbers, statistical confidence, and one-click winner confirmation.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add experiment-card`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.experiment_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_experiment_card::new("experiment-card");
    kui_experiment_card::render(state, ui)
}
```

## Interaction

Hover or click the header to unfold the variant comparison, switch between Conversion, Revenue, and Retention (or press Left / Right), hover any variant to cross-highlight its head bar and inspect confidence/visitors, and click a variant row to pick and confirm a winner.

## API

Primary KUI type: `ExperimentCard` (`kui::components::experiment_card::ExperimentCard`).
Event type: `ExperimentCardEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `lower_is_better` metrics, `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Unfolds in place with `pro_fold`, slides metric pills via `pro_pill_indicator`, rolls every variant value and percentage lift via `pro_rolling_number`, and springs comparison bars via `pro_spring_f32`. Reduced motion switches values and heights instantaneously.

Desktop and web use the same pure-K KUI source.
