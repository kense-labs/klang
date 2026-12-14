# JsonViewer

Search, expand and inspect a parsed JSON value.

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
kui add json-viewer
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.json_viewer;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_json_viewer::new("json-viewer");
    kui_json_viewer::render(state, ui)
}
```

## Interaction

Search keys and values without hiding their siblings. Enter and Shift+Enter move between matches, Escape restores prior branches, and Down moves from search into the tree. Arrow keys, Home and End navigate the rows. Cmd/Ctrl+C copies the value; add Shift to copy its display path. Expand all and Collapse all control the branches; long collections load 50 children per page.

## API

`new` · `(title, JsonValue, kui_ui::Ui&) → Self`

Supply a parsed JsonValue. With serde_json’s preserve_order feature, object properties retain their source order. with_max_height controls the scroll viewport (420px by default). with_font_family uses a registered monospace font. selected_path returns a readable path; selected_pointer and JsonCopied.pointer use RFC 6901. String values copy without quotes; containers are copied as indented JSON.

Event: `JsonCopied`.

## Motion

Rows unfold and fold through their measured position. The active row, chevron and scroll follow a reversible spring. Above 400 rows, height changes are immediate; only text near the viewport is painted. Reduced motion uses the settled geometry.

Desktop GPU and web use the exact same pure K KUI component.
