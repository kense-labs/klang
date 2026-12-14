# Dropzone

Upload multiple documents and assets with a fanning three-sheet drop target, colored file-type badges, live progress with remaining time, and error recovery.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add dropzone`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.dropzone;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_dropzone::new("dropzone");
    kui_dropzone::render(state, ui)
}
```

## Interaction

Hover or preview-drag over the dashed drop target to fan the stacked document sheets apart, click the dropzone (or `Enter` / `Space`) or quick file-type chips (`+ PDF`, `+ CSV`, `+ PNG`, `+ JSON`) to enqueue uploads, click `Retry` on failed transfers, or remove individual rows and clear the queue.

## API

Primary KUI type: `Dropzone` (`kui::components::dropzone::Dropzone`).
Event type: `DropzoneEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_accept(...)`, `with_max_size(...)`, `with_hint(...)`, `with_items(...)`, `with_autoplay(...)`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Hovering or dragging drives a critically-damped `Slide` spring that fans the left `PDF` and right `PNG` document sheets outward while lifting the central upload sheet; per-row progress bars interpolate via `pro_spring_f32`, active transfers sweep a subtle highlight with `pro_shimmer_text`, failed rows play a brief damped shake, and `Theme::reduced_motion` completes changes instantaneously.

Desktop and web use the same pure-K KUI source.
