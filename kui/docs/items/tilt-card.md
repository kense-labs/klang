# Tilt card

Tilt a showcase card in 3D perspective toward the pointer with a soft radial glare and an underdamped spring recovery.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add tilt-card`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tilt_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tilt_card::new("tilt-card");
    kui_tilt_card::render(state, ui)
}
```

## Interaction

Purely visual hover enhancement that adds no extra tab stops while elevating slightly when any inner focusable control receives keyboard focus; touch pointers skip tilt and reduced motion restricts hover feedback to shadow elevation.

## API

Primary KUI types: `TiltCard`, `TiltCardShowcase` (`kui::components::tilt_card`).
Event type: `None`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), configurable `max_tilt`, `glare`, `scale`, `perspective`, `radius`, and custom child content via `with_child` or `with_content`, plus the built-in KUI Pro membership card showcase.

## Motion

Pointer coordinates inside the card drive snappy `140ms` pitch/yaw springs, `1.02x` hover scale, dynamic opposing drop shadows, and a clipped soft-light radial glare. Leaving the card switches to a `700ms` underdamped spring (`zeta = 0.56`) that settles back to rest with a subtle overshoot; `Theme::reduced_motion` disables 3D rotation and glare immediately.

Desktop and web use the same pure-K KUI source.
