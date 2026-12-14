# Morph select

Choose one value from a surface that grows into an option list.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add morph-select`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.morph_select;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_morph_select::new("morph-select");
    kui_morph_select::render(state, ui)
}
```

## Interaction

Open the control, search by label, group, detail or keyword, and use arrows or Page Up/Down to move among enabled results. Enter selects; Escape closes.

Home and End move to the first and last enabled options when the search is empty. With a query, they move the text cursor. Alt+Up commits the active option from the search field.

## API

`with_searchable` · `(bool) -> Self`

Supply stable values and labels, optional group, detail, keywords and disabled states. with_searchable controls the search field; MorphSelectionChanged emits the chosen value.

Event: `MorphSelectionChanged`.

## Motion

The surface changes width and height on springs below a fixed trigger anchor, the active highlight glides, and changed labels roll and fade. Reduced motion applies changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
