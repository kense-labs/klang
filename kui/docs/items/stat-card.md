# Stat card

KPI metric card with a rolling figure, directional delta badge (`lower_is_better` aware), embedded sparkline or bar slot below or beside the figure, and interactive link/tab selection.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add stat-card`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.stat_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_stat_card::new("stat-card");
    kui_stat_card::render(state, ui)
}
```

## Interaction

Switch 7D and 30D in the default 4-card Usage showcase (`Spend`, `Tokens`, `Avg. latency`, `Error rate`) to roll figures and morph sparklines together, click any card to spotlight it or follow its link, and hover across any sparkline or bar strip to read daily tags.

## API

Primary KUI type: `StatCard` (`kui::components::stat_card::StatCard`).
Event type: `StatCardEvent`.

Supports `StatCardLayout::Stacked` and `StatCardLayout::Inline`, `with_lower_is_better(true)` for latency/error metrics, `with_href(...)`, `with_selected(Option<bool>)`, light and dark `Theme` modes, bilingual `UiLanguage`, `with_loading(true)` placeholders, and `with_empty(true)` empty states.

## Motion

Figures roll smoothly via `pro_rolling_number`, sparklines and bars resample and morph across periods via `PhaseClock`, and sibling cards dim smoothly via `pro_spring_f32` when one card is spotlighted. Reduced motion disables rolling offsets and curve interpolation.

Desktop and web use the same pure-K KUI source.
