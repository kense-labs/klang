# Product gallery

A product gallery with a hover magnifier, gliding highlights, and a fullscreen zoom viewer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add product-gallery`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.product_gallery;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_product_gallery::new("product-gallery");
    kui_product_gallery::render(state, ui)
}
```

`with_header` and `with_footer` take closures for the name, price, and purchase area; `header` sits above the pickers and `footer` under them. A meta line under the footer lists sizes sold out in the color on show.

## Interaction

Drag or flick the photo track one photo at a time; edges rubber-band. The thumbnail rail is a tablist and swatches and sizes are radiogroups with roving arrows and Home/End — sold-out sizes are skipped. Enter or Space on the main photo opens the fullscreen viewer; Escape zooms out first, then closes, and focus returns to the photo. Clicking the viewer photo toggles 2.4× zoom, which pans after the pointer.

Selecting a color crossfades every photo, retargets the rail, and clears a size that is sold out in the new color (`onSizeChange` fires with `None`). Sold-out sizes stay visible, struck through and skipped.

The gallery stacks the media and details at container widths of 680px or less. At 520px or less, thumbnails move below the main photo.

## API

`set_color` · `(&str, kui_ui::Ui&)` — switch color, resetting to its first photo.

`set_size` · `(&str, kui_ui::Ui&)` — pick a size; sold-out entries refuse.

`set_index` · `(usize, kui_ui::Ui&)` — step the photo track.

`set_viewer` · `(bool, kui_ui::Ui&)` — open or close the fullscreen viewer.

Events: `ProductGalleryEvent::{Color, Size, Index, Viewer}`.

## Motion

The track springs to the photo on show (0.6s) and follows a drag one to one with rubber-band edges; one flick over 360 px/s moves one photo. The 176px hover lens rides a spring behind the pointer at 2.4×. Rail, swatch, and size highlights glide to the active option over 0.3s; color changes crossfade over 0.24s. The viewer grows out of the photo's own rectangle over 0.3s and returns to it on close; zoom scales on a spring over 0.42s. Reduced motion jumps every animation.

Desktop GPU and web use the exact same pure K KUI component. The reference blurs photos while crossfading and counter-scales the viewer corners; KUI has neither blur nor FLIP corner scaling, so KUI crossfades without blur and keeps a constant corner radius.
