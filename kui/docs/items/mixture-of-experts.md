# Mixture of experts

Illustrate token routing across sparse experts using host-supplied scores.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add mixture-of-experts`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.mixture_of_experts;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_mixture_of_experts::new("mixture-of-experts");
    kui_mixture_of_experts::render(state, ui)
}
```

## Interaction

The host supplies scores and optional parameter counts; no model is executed. Positive finite scores are ranked with stable tie order. Capacity controls skipped choices. Unspecified or invalid scores do not fabricate a route.

## API

`set_data` · `(Vec<MoeExpert>, Vec<MoeToken>, kui_ui::Ui&)`

set_data replaces the illustration; set_top_k changes the number of choices, set_paused and set_visible control playback. MoeEvent reports routes and changes. Token and expert buttons support Enter, Space, arrows, Home, End and Escape.

Event: `MoeEvent`.

## Motion

The router displays a vertical sequence of probabilities, expert counts and an output token. Expert rows wrap to the available width. Colored packets follow the selected routes. The load bar summarizes completed, accepted routes, and its balance is the mean expert load relative to the highest expert load. Hidden, paused and pinned views stop animation. Reduced motion renders static links.

Desktop GPU and web use the exact same pure K KUI component.
