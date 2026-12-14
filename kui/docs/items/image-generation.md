# Image generation

A host-driven four-image generation surface.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add image-generation`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.image_generation;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_image_generation::new("image-generation");
    kui_image_generation::render(state, ui)
}
```

## Interaction

The host performs generation, upscale and download. Respond to each ticket independently and cancel work when asked. The preview uses local simulated data. Selecting a suggestion fills the prompt so it can be edited before generation.

## API

The four thumbnails select the main preview. Use the arrow keys within the image group and Enter to select a finished image.

`finish` · `(u64, GeneratedImage, kui_ui::Ui&)`

`with_suggestions` · `(Vec<const u8[:]>) -> Self`. Defaults to an empty list.

Call set_progress, finish or fail with the ticket. Stale results after Stop are ignored. A failed or stopped variation keeps its original, and a failure can be retried or restored. Each completed image uses its own reported dimensions. Cmd/Ctrl+Enter starts a batch; plain Enter inserts a newline.

Event: `ImageGenerationEvent`.

## Motion

Progress follows host updates with a 240 ms transition. The pixel mosaic, upscale sweep and full visual comparison are not yet implemented or verified.

Desktop GPU and web use the exact same pure K KUI component.
