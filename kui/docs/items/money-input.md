# Money input

Enter an amount with a fixed currency symbol and quick-add amounts.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add money-input`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.money_input;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_money_input::new("money-input");
    kui_money_input::render(state, ui)
}
```

## Interaction

Type an amount with up to two fractional digits and press Enter or blur to commit. Invalid or out-of-range drafts revert to the previous value. Arrow keys and quick-add chips step the amount; a step that would cross a limit holds the value and answers with a refusal strain and a warning flash on the allowed-range note instead of silently clamping.

## API

`minor_units` · `() -> i64`

Values, limits and quick-add increments are integer minor units. set_disabled disables editing and quick-add controls. The allowed range is shown as money beside the quick-add chips; a chip at the ceiling dims but stays clickable so its refusal still answers.

Event: `MoneyChanged`.

## Motion

Typing stays direct so the input caret remains stable. A refused step strains the amount toward the pressed direction on a critically damped spring and returns to rest, and the range note flashes to the warning token. Reduced motion applies the refusal with no strain and no flash.

Desktop GPU and web use the exact same pure K KUI component.
