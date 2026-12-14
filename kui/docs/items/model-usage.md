# Model usage

AI provider usage breakdown—one stacked bar per company shaded from darkest top model to lighter sibling models, a Tokens / Cost / Requests switcher, hover model inspection, and dynamic task-category filtering.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add model-usage`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.model_usage;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_model_usage::new("model-usage");
    kui_model_usage::render(state, ui)
}
```

## Interaction

Switch between Tokens, Cost, and Requests at the top right, hover or press Left / Right / Home / End across AI company bars (Anthropic, OpenAI, Google, DeepSeek) to inspect per-model shares in a side card, and watch the Search / Analyze / Code / Test task breakdown filter to that provider.

## API

Primary KUI type: `ModelUsage` (`kui::components::model_usage::ModelUsage`).
Event type: `ModelUsageEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Stacked provider columns rise sequentially on mount, morph heights and model-segment shares smoothly via `pro_spring_f32` when switching measures, glide the measure tab via `pro_pill_indicator`, and roll figures via `pro_rolling_number`. Reduced motion snaps all transitions.

Desktop and web use the same pure-K KUI source.
