# PhotoExhibit

Open a larger image and navigate the rest of the gallery.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Library examples use `kui::` imports. Call `kui::init_theme()` before rendering the first frame.
See the [platform guide](https://github.com/kense-labs/KUI/blob/main/docs/PLATFORMS.md)
for features and host setup. Use `kui.engine.gpu` for native Metal/Vulkan/D3D12 or `kui.engine.wasm_bridge` for WebAssembly.

To own this component's source instead:

```bash
kui init
kui add lightbox-gallery
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.lightbox_gallery;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_lightbox_gallery::new("lightbox-gallery");
    kui_lightbox_gallery::render(state, ui)
}
```

## Interaction

Open a tile, use Left/Right, swipe or zoom. Escape and vertical drag close the viewer.

## API

`open` · `(&mut self, index: usize, kui_ui::Ui&)`

Supply ImageSource, title, caption and thumbnail aspect ratio per photo.

Event: `GallerySelection`.

## Motion

The photo flies from its current thumbnail with a stable corner radius. Directional changes slide through adjacent photos; reduced motion fades the viewer in place.

Desktop GPU and web use the exact same pure K KUI component.
