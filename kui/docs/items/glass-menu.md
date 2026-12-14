# Glass menu

Show contextual actions on a translucent menu.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add glass-menu`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.glass_menu;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_glass_menu::new("glass-menu");
    kui_glass_menu::render(state, ui)
}
```

## Interaction

Use arrows, Home and End to move. Right or Enter opens one submenu; Left returns. Escape closes and restores trigger focus.

## API

`set_checked` · `(&str, bool, kui_ui::Ui&)`

Provide groups of actions with stable IDs. GlassMenuSelected reports the ID and a proposed checked value; use set_checked to reflect host state. The surface is translucent; true background blur is not available.

Event: `GlassMenuSelected`.

## Motion

The panel springs from the trigger while submenu rows slide in. Reduced motion removes movement.

Desktop GPU and web use the exact same pure K KUI component.
