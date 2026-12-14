# Slider

Adjust a number or the ends of a numeric interval along a track.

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
kui add slider
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.slider;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_slider::new("slider");
    kui_slider::render(state, ui)
}
```

## Interaction

Drag the nearest stop. Two stops cannot cross; Shift + arrow moves ten steps.

## API

`value` · `() -> SlideValue`

Drag the nearest stop. Two stops cannot cross; Shift + arrow moves ten steps.

Event: `SlideValue`.

## Motion

Drag past either stop to feel up to 9px of resistance. Release carries the visible velocity into the return spring. Reduced motion clamps directly.

Desktop GPU and web use the exact same pure K KUI component.
