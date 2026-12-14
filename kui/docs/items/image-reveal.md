# Image reveal

Show host-controlled image generation progress.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add image-reveal`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.image_reveal;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_image_reveal::new("image-reveal");
    kui_image_reveal::render(state, ui)
}
```

## Interaction

The host begins each run with a unique ID, optionally supplies a preview, and reports progress, completion or failure. The four-image preview uses bundled samples and exposes live, queued, done and error states.

## API

`set_progress` · `(u64, f32, kui_ui::Ui&)`

`with_steps` · `(u32) -> Self`. An optional total for the progress label. Zero keeps percentage formatting, which is the default.

begin, set_preview, set_progress, finish and fail ignore replies from older or finished runs. Retry is emitted to the host.

Event: `ImageRevealEvent`.

## Motion

Progress follows updates over 160 ms and reveals the preview from top to bottom with a feathered edge. Latent noise, a multi-resolution prediction sequence and tiled decoding remain to be verified against the reference.

Desktop GPU and web use the exact same pure K KUI component.
