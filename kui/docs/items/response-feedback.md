# Response feedback

Collect a rating, structured reasons and an optional note for a response.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add response-feedback`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.response_feedback;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_response_feedback::new("response-feedback");
    kui_response_feedback::render(state, ui)
}
```

## Interaction

The host sends Submit events and reports the matching request ID through complete; failure preserves the draft for retry. The example simulates failure and recovery.

## API

`with_response(model, text, cx)` includes the answer, its model attribution and a copy action above the rating controls.

`complete` · `(u64, bool, kui_ui::Ui&)`

Choose a rating, toggle reasons, add an optional note and submit. Duplicate pending submissions and stale callbacks are ignored.

Event: `ResponseFeedbackEvent`.

## Motion

The inline panel expands and folds with a spring and follows the reduced-motion preference. Fine-grained transitions and focus handoff still require visual and accessibility verification.

Desktop GPU and web use the exact same pure K KUI component.
