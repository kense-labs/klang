# Tone tuner

Tune an editable draft with host-provided rewrites.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add tone-tuner`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tone_tuner;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tone_tuner::new("tone-tuner");
    kui_tone_tuner::render(state, ui)
}
```

## Interaction

The host runs rewrites and handles cancellation. The sample is simulated; Copy uses the real clipboard.

## API

Use `with_recipient_image(image)` to set a source portrait and `with_model(name)` to name the host-selected rewrite model.

`finish` · `(u64, impl Into<String>, &Window, kui_ui::Ui&) -> bool`

A settings change waits 220 ms, then emits Rewrite with a ticket. Stop or a new edit emits Cancel; finish and fail reject stale results or a changed draft. User edits become the source for future rewrites.

Use `with_recipient(name, subject)` to add the optional recipient header. The Changes switch toggles the highlights without requesting a rewrite.

Event: `ToneTunerEvent`.

## Motion

Sliders use shared KUI motion and changed words can be highlighted. Sentence crossfades and full reference comparison remain unimplemented or unverified.

Desktop GPU and web use the exact same pure K KUI component.
