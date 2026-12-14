# TextMorph

Transition a short changing label while matching repeated characters by occurrence.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add text-morph`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.text_morph;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_text_morph::new("text-morph");
    kui_text_morph::render(state, ui)
}
```

## Interaction

Call set_text with the next label; the width follows measured text.

## API

`set_text` · `(impl const u8[:], kui_ui::Ui&)`

Call set_text with the next label; the width follows measured text.

Event: `—`.

## Motion

Matched glyph positions and width use interruptible springs; reduced motion swaps immediately.

Desktop GPU and web use the exact same pure K KUI component.
