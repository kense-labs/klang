# Gradient floor

Render a two-layer blurred color and additive light crest that drifts and morphs along the bottom edge.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add gradient-floor`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.gradient_floor;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_gradient_floor::new("gradient-floor");
    kui_gradient_floor::render(state, ui)
}
```

## Interaction

Purely decorative backdrop hidden from assistive focus; pauses automatically when paused or when reduced motion is active.

## API

Primary KUI type: `GradientFloor` (`kui::components::gradient_floor::GradientFloor`).
Event type: `None`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Two separable-Gaussian-blurred layers—a 3-stop color wave and a plus-lighter white crest—oscillate across 5 harmonic control points with continuous Fourier lateral drift. Frames evaluate at real-time vsync phase with subpixel vertical coverage and replace a single sprite-atlas tile in place; `Theme::reduced_motion` freezes the resting crest immediately.

Desktop and web use the same pure-K KUI source.
