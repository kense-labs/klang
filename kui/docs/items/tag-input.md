# TagInput

Turn a draft into removable tokens as you type.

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
kui add tag-input
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tag_input;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tag_input::new("tag-input");
    kui_tag_input::render(state, ui)
}
```

## Interaction

Enter or comma commits unique tags. Empty Backspace arms then removes the last tag.

## API

`tags` · `() -> &[const u8[:]]`

Enter or comma commits unique tags. Empty Backspace arms then removes the last tag.

Event: `TagsChanged`.

## Motion

When tags are inserted or removed, each remaining tag springs in both axes to its measured slot, including across rows. Interrupted moves continue from the visible position.

Desktop GPU and web use the exact same pure K KUI component.
