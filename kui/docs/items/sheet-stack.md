# Sheet stack

Navigate a short stack of related sheets.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add sheet-stack`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.sheet_stack;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_sheet_stack::new("sheet-stack");
    kui_sheet_stack::render(state, ui)
}
```

## Interaction

Open pages with push; pop returns one level and Escape closes the top layer.

## API

`push` · `(&str, kui_ui::Ui&) -> bool`

SheetStackChanged carries the currently open page IDs. Existing IDs return to that page.

`with_launcher_context` places a heading or profile above the launch button. `set_presentation` accepts `SheetStackPresentation::{Auto, Sheet, Dialog}`. Auto uses the measured container width for a contained stack, or the window width otherwise, and opens a dialog at 640px and wider. Presentation changes preserve the open page IDs.

Event: `SheetStackChanged`.

## Motion

The top panel follows dragging; background layers move with depth. Reduced motion removes depth movement.

Desktop GPU and web use the exact same pure K KUI component.
