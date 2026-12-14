# Undo toast

Remove rows in a reversible batch and confirm the result with the host.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add undo-toast`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.undo_toast;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_undo_toast::new("undo-toast");
    kui_undo_toast::render(state, ui)
}
```

## Interaction

Archive or delete items, then undo before the countdown expires. Repeated removals join the same batch. Hovering or focusing the notice pauses the timer.

The timestamp shares a fixed-width cell with the archive and delete actions. The cell reveals actions on hover, and shows them for keyboard or touch input.

## API

`resolve_commit` · `(u64, bool, kui_ui::Ui&)`

CommitRequested contains a batch ID and entries. The host must call resolve_commit with the matching ID; a failure restores rows in their original order. Pending operations stay local until the host commits.

`with_avatars` associates optional image sources with item keys.

Event: `UndoToastEvent`.

## Motion

Rows collapse and reopen on a spring. Undo shows a brief confirmation. Reduced motion applies layout changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
