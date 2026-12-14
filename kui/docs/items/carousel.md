# Carousel

Navigate a collection of images by dragging or using controls.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add carousel`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.carousel;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_carousel::new("carousel");
    kui_carousel::render(state, ui)
}
```

## Interaction

Drag horizontally or use the arrow keys, Home, End and navigation buttons.

## API

`set_index` · `(usize, kui_ui::Ui&)`

Supply images and labels as CarouselSlide values; with_action_labels localizes navigation.

Event: `CarouselChanged(usize)`.

## Motion

Dragging follows the pointer; release settles to a slide using a spring. Reduced motion changes immediately.

Desktop GPU and web use the exact same pure K KUI component.
