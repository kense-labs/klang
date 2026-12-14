# Cookie consent

Let visitors choose optional cookie categories.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add cookie-consent`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.cookie_consent;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_cookie_consent::new("cookie-consent");
    kui_cookie_consent::render(state, ui)
}
```

## Interaction

Accept all, reject optional categories, or customize choices. Escape or Close discards unsaved changes. Essential categories remain enabled.

## API

`restore` · `(&[ConsentChoice], kui_ui::Ui&)`

Provide category IDs and labels. ConsentChanged reports choices; restore loads a previously saved decision. The host persists choices and applies them to integrations.

Event: `ConsentChanged`.

## Motion

The surface grows for preferences and folds to a reopen control after saving; reduced motion applies changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
