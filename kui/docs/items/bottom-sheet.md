# Bottom sheet

Open a bottom panel with draggable snap heights.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add bottom-sheet`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.bottom_sheet;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_bottom_sheet::new("bottom-sheet");
    kui_bottom_sheet::render(state, ui)
}
```

## Interaction

Drag the handle or use its arrow keys, Home, End, Enter and Space. Escape closes the sheet.

## API

`with_detents` · `(Vec<f32>) -> Self`

Detents are fractions of the available height. The sheet emits open, close and snap events and returns focus on close.

Event: `BottomSheetEvent`.

## Motion

The sheet follows touch, resists at the top and projects flick speed; reduced motion updates immediately.

Desktop GPU and web use the exact same pure K KUI component.
