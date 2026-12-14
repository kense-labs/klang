# Blur crossfade

Swap content with a soft-focus blur while the container glides smoothly to the measured size of what comes next.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add blur-crossfade`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.blur_crossfade;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_blur_crossfade::new("blur-crossfade");
    kui_blur_crossfade::render(state, ui)
}
```

## Interaction

Only the active incoming content remains interactive; leaving layers are inert and clipped only while the swap is in flight so focus rings and shadows stay visible at rest.

## API

Primary KUI types: `BlurCrossfade`, `BlurMorph`, `BlurCrossfadeShowcase` (`kui::components::blur_crossfade`).
Event type: `None`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `BlurMorph::Height`, `BlurMorph::Both`, and `BlurMorph::None`, plus instant swaps when reduced motion is active.

## Motion

Outgoing content blurs, expands slightly (`1.0 -> 1.02`), and fades over `0.8x` duration while incoming content sharpens in from `0.98` along `cubic-bezier(0.22, 1.0, 0.36, 1.0)` as `Slide` springs glide the measured height (and width in `BlurMorph::Both`). Rapid consecutive updates retain only the latest leaving copy and current content; `Theme::reduced_motion` swaps immediately.

Desktop and web use the same pure-K KUI source.
