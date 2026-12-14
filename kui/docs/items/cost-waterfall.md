# Cost waterfall

Inspect where every cent and token of an agent run went—stepped waterfall bars across LLM calls, tool calls, and sub-agents with model artwork, most-expensive highlight, and a `Cost` / `Tokens` switch.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add cost-waterfall`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.cost_waterfall;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_cost_waterfall::new("cost-waterfall");
    kui_cost_waterfall::render(state, ui)
}
```

## Interaction

Toggle `Cost` and `Tokens` in the top switch to glide every waterfall bar between dollar spend and token volume. Click `Most expensive` in the summary strip to unfold and inspect the costliest step, fold or unfold sub-agent rows with their chevrons (or Left/Right arrow keys), and click any row (or press Enter/Space) to open its Prompt/Response or Input/Output inspector.

## API

Primary KUI type: `CostWaterfall` (`kui::components::cost_waterfall::CostWaterfall`).
Event type: `CostWaterfallEvent`.

Supports `CostStepKind` (`Agent`, `Llm`, `Tool`), `CostStepStatus` (`Running`, `Done`, `Failed`), negative prompt-cache credit adjustments, `with_max_height`, light/dark `Theme`, bilingual `UiLanguage`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Switching between `Cost` and `Tokens` glides every stepped bar (`pro_spring_f32`) while the segmented pill tracks via `pro_pill_indicator`; running steps sweep a soft highlight sheen and step inspectors unfold smoothly via `pro_fold`. Respects `Theme::reduced_motion`.

Desktop and web use the same pure-K KUI source.
