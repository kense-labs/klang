# Inspect composer

Render an AI chat composer tilted in 3D perspective with Figma-style `#0190fe` selection chrome, corner handles, dimension badges, and a red spacing guide stepping through its regions.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add inspect-composer`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.inspect_composer;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_inspect_composer::new("inspect-composer");
    kui_inspect_composer::render(state, ui)
}
```

## Interaction

Automatically steps the pixel-inspection frame through `Message` (`14px`), `Toolbar` (`14px`), `Mode` selector (`8px`), and `Send & Apps` footer (`10px`). Hovering any region pins inspection via inverse 3D perspective hit-testing; clicking pins/unpins, arrow keys step across regions, and `Enter` / `Space` pauses or resumes playback.

## API

Primary KUI type: `InspectComposer` (`kui::components::inspect_composer::InspectComposer`).
Supporting enum: `InspectComposerRegion`.
Event type: `InspectComposerEvent` (`PinRegion(Option<InspectComposerRegion>)`, `PlayingChanged(bool)`).

Supports light and dark `Theme` modes, `with_mirror(true)` left-fading default (`false` flips to right-fading), `with_flat(true)` zero-tilt mode, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

`Slide` springs morph all four coordinates `(x, y, width, height)` of the `#0190fe` selection frame in 3D perspective while staggered reveal curves sequence the hand cursor, diagonal padding hatch, corner handles, layer tag, padding badges, `#ff3b30` spacing guide, and dimension pill; `Theme::reduced_motion` holds inspection steady on `Message`.

Desktop and web use the same pure-K KUI source.
