# Compact breakdown

Split a single headline metric into its ranked constituent parts in a compact dashboard card — rolling totals, a gliding multi-segment proportion bar, and ranked rows that smoothly trade places across periods.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add compact-breakdown`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.compact_breakdown;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_compact_breakdown::new("compact-breakdown");
    kui_compact_breakdown::render(state, ui)
}
```

## Interaction

Click `7d`, `30d`, or `90d` (or press Left/Right/Home/End) to switch periods and watch ranked channels swap places. Hover any ranked row or segment in the horizontal proportion bar to lift that segment, dim siblings, and roll the `24px` headline figure directly to that part's value and percentage share.

## API

Primary KUI type: `CompactBreakdown` (`kui::components::compact_breakdown::CompactBreakdown`).
Event type: `CompactBreakdownEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_title(...)`, `with_total_label(...)`, `with_number_format(...)`, `with_default_period(...)`, `with_datasets(...)`, `with_footer(...)`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Switching periods slides the active pill via `pro_pill_indicator`, rolls the headline readout and every row's value and share via `pro_rolling_number`, glides each segment's proportional width in place via `Slide`, and animates each row's vertical `y` offset via `Slide` as ranks reorder. `Theme::reduced_motion` switches all positions and values immediately. Below `260px`, the share column hides cleanly.

Desktop and web use the same pure-K KUI source.
