# RichTextEditor

Compose formatted text and apply toolbar commands to a selection.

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
kui add rich-text-editor
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.rich_text_editor;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_rich_text_editor::new("rich-text-editor");
    kui_rich_text_editor::render(state, ui)
}
```

## Interaction

Edit formatted blocks directly. Select text for inline marks or links, type / for blocks, and undo edits in the document history.

The Markdown and HTML output scroll independently. With the output focused, use arrow keys, Page Up, Page Down, Home or End to read longer exports. Switching formats returns to the first line.

## API

`document` · `() -> &RichDocument`

Edit formatted blocks directly. Select text for inline marks or links, type / for blocks, and undo edits in the document history.

Event: `RichDocument`.

## Motion

Selection adds/removes the bar through a measured reveal. Both faces paint during transition.

Desktop GPU and web use the exact same pure K KUI component.
