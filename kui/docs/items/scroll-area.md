# ScrollArea

Scroll an overflowing local region independently of the page.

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
kui add scroll-area
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.scroll_area;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_scroll_area::new("scroll-area");
    kui_scroll_area::render(state, ui)
}
```

## Interaction

Scroll with the wheel, Page Up/Down, Home or End.

## API

`handle` · `(&self) → ScrollHandle`

Supply a fixed viewport height and a content factory. horizontal() changes the overflow axis.

Event: `ScrollHandle`.

## Motion

The thumb fades in during scroll or hover, waits 900ms after leaving and fades out. Pressing the track pages 90%; dragging moves the thumb.

Desktop GPU and web use the exact same pure K KUI component.
