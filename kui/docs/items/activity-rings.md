# Activity rings

Compare daily goals on concentric progress rings.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add activity-rings`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.activity_rings;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_activity_rings::new("activity-rings");
    kui_activity_rings::render(state, ui)
}
```

## Interaction

Supply stable goal and day IDs. A non-positive goal reports zero progress; values above 100% draw a second lap up to 200%. The last day is selected by default; legend hover and press highlight that ring and swap the center readout.

## API

`new` · `(title, goals, days, kui_ui::Ui&)` selects the last day.

`with_surface(false)` embeds the dial and week picker without the default card. `selected_day()` returns the selected day index for host actions that change its values.

`set_day` · `(index, kui_ui::Ui&)` and `set_days` · `(Vec<ActivityDay>, kui_ui::Ui&)` retarget the rings from their current values on a 0.4s spring. `set_days` preserves the selected day by ID and falls back to the last day if that ID was removed.

Tab enters the selected day. Arrow keys move the selection and focus together. Home and End select the first or last day. Legend buttons highlight a goal.

`ActivityDayChanged` reports a date selection. `ActivityGoalClosed` fires when `set_days` raises a value on the selected date from below its goal to the goal or above.

## Layout

At a component width of 480px or more, the 216px dial sits beside the legend. Below 480px, the 184px dial sits above a full-width compact legend.

## Motion

Rings, per-ring markers and the center counter retarget from their current state; the center counter rolls in from zero when first revealed (0.48s wheel with per-digit stagger). Reduced motion updates directly.

Desktop GPU and web use the exact same pure K KUI component.
