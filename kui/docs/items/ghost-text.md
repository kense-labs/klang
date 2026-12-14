# Ghost text

Host-driven inline completion in an editable text field.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add ghost-text`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ghost_text;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ghost_text::new("ghost-text");
    kui_ghost_text::render(state, ui)
}
```

## Interaction

The host owns suggestion requests. Abort on Cancel and return chunks with their Request ID; old or composing responses are ignored. The example is simulated.

## API

`push_chunk` · `(u64, impl AsRef<str>, bool, kui_ui::Ui&)`

Tab accepts all; Cmd/Ctrl/Alt+Right accepts a word; Escape dismisses. The action chip accepts on touch. Selection and IME composition suppress suggestions.

Event: `GhostTextEvent`.

## Motion

The current implementation places text without a fade; polished transitions and native IME/touch testing remain pending.

Desktop GPU and web use the exact same pure K KUI component.
