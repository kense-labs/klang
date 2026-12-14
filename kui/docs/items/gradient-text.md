# Gradient text

Cut headline words from an ever-flowing four-blob liquid gradient with an optional left-to-right entrance sweep.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add gradient-text`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.gradient_text;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_gradient_text::new("gradient-text");
    kui_gradient_text::render(state, ui)
}
```

## Interaction

Preserves real accessible headline text beneath the painted glyph slices, automatically switches default pink-to-violet stops between light and dark `Theme` modes, and freezes on the finished gradient when reduced motion is enabled.

## API

Primary KUI types: `GradientText`, `GradientTextShowcase` (`kui::components::gradient_text`).
Event type: `None`.

Supports light and dark `Theme` modes, custom 4-stop `Hsla` or hex palettes (`with_colors` / `with_hex_colors`), configurable cycle speed (`with_speed`), replayable `1100ms` sweep (`with_sweep` / `replay`), and bilingual `UiLanguage` (`English` / `Chinese`).

## Motion

Three radial color blobs orbit smoothly across a `100deg` two-stop base loop while KUI's native `ShapedLine` glyphs are painted through clipped vertical slices for zero font or baseline mismatch with surrounding copy. On first view (and on replay), color wipes from left to right over `1100ms` along `cubic-bezier(0.65, 0.0, 0.25, 1.0)`; `Theme::reduced_motion` displays the full gradient standing still.

Desktop and web use the same pure-K KUI source.
