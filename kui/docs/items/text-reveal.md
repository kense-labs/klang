# TextReveal

Show a sentence as a short sequence of rising words.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add text-reveal`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.text_reveal;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_text_reveal::new("text-reveal");
    kui_text_reveal::render(state, ui)
}
```

## Interaction

Set a delay or replay with new text.

## API

`with_delay` · `(f32) -> Self`

Set a delay or replay with new text.

Event: `—`.

## Motion

Words rise with a capped stagger; reduced motion shows the text immediately.

Desktop GPU and web use the exact same pure K KUI component.
