# LLM cost calculator

Compare estimated token costs using rates and usage provided by your application.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add llm-cost-calculator`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.llm_cost_calculator;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_llm_cost_calculator::new("llm-cost-calculator");
    kui_llm_cost_calculator::render(state, ui)
}
```

## Interaction

All prices and usage are supplied by the host. Prices are USD per million tokens; the estimate is not a bill. Negative, non-finite or overflowing values return no estimate. Sample prices are explicitly labelled.

## API

`set_usage` · `(LlmUsage, kui_ui::Ui&)`

set_models updates rates; set_usage updates workload; the in-panel reset button restores the initial workload (`reset` is internal to the view, not part of the host API). Subscribe to LlmCostEvent for usage and selection changes. compute_llm_cost is a pure function returning Option<LlmCost>. Four sliders edit workload and cache hit rate; host values outside slider ranges still calculate exactly until edited.

Event: `LlmCostEvent`.

## Motion

Ranks and bars currently update immediately. Reordering springs, rolling totals, loading and error integration, and real desktop, Web, touch and screen-reader acceptance remain pending.

Desktop GPU and web use the exact same pure K KUI component.
