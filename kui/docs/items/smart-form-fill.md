# Smart form fill

Extract structured suggestions into editable fields with review and undo.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add smart-form-fill`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.smart_form_fill;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_smart_form_fill::new("smart-form-fill");
    kui_smart_form_fill::render(state, ui)
}
```

## Interaction

Paste source text, request suggestions, review low-confidence values and save. A value being edited is queued for explicit confirmation. The demonstration uses a local sample parser.

## API

Source evidence is displayed above the editable fields. The preview starts a local extraction and leaves low-confidence suggestions for review.

`apply` · `(u64, SmartSuggestion, &Window, kui_ui::Ui&) -> bool`

Handle SmartFillEvent::Requested and Cancelled in the host; pass the request ID to apply, finish or fail. Submitted contains reviewed values; the host owns extraction and persistence.

Event: `SmartFillEvent`.

## Motion

Accepted fields receive a brief tint; the matching source text is highlighted while filling or hovering. Reduced motion applies the final state immediately.

Desktop GPU and web use the exact same pure K KUI component.
