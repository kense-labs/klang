# ExpandableText

Reveal the rest of a long text and collapse it again.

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
kui add expandable-text
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.expandable_text;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_expandable_text::new("expandable-text");
    kui_expandable_text::render(state, ui)
}
```

## Interaction

Read more appears only when measured text exceeds the line clamp.

## API

`new` · `(text, lines: usize) → Self`

The surrounding layout supplies the width; resizing remeasures the text.

Event: `TextExpanded`.

## Motion

Measured overflow drives opening over 500–600ms and closing over 400–450ms, with a fading edge mask and rotating chevron.

Desktop GPU and web use the exact same pure K KUI component.
