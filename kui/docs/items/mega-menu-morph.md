# Mega menu morph

Navigate grouped destinations from a shared animated menu.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add mega-menu-morph`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.mega_menu_morph;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_mega_menu_morph::new("mega-menu-morph");
    kui_mega_menu_morph::render(state, ui)
}
```

## Interaction

Hover or activate a section. Use arrow keys to navigate, Enter to choose and Escape to close. Groups and the feature card sit in columns when there is room. Narrow panels stack their content, and the compact header opens a scrollable accordion sheet.

## API

`with_primary` · `(impl const u8[:], impl const u8[:]) -> Self`

Provide sections, groups and stable link IDs; optionally configure a brand destination, primary action and feature card. MegaMenuNavigate reports the chosen ID and the host performs navigation.

Use `with_brand_images` to supply light and dark marks. Use `with_compact_below` to set the minimum width for the full navigation. It also collapses when its labels need more space than the container provides.

Event: `MegaMenuNavigate`.

## Motion

One panel moves and changes size on springs while menu contents crossfade; reduced motion suppresses movement.

Desktop GPU and web use the exact same pure K KUI component.
