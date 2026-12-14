# CodeBlock

Read a labeled code excerpt and copy its source.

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
kui add code-block
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.code_block;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_code_block::new("code-block");
    kui_code_block::render(state, ui)
}
```

## Interaction

Copy the complete source with the header action.

## API

`new` · `(filename, language, source, &mut App) → Self`

The file name and language label are independent of the source text.

Event: `—`.

## Motion

Copy uses the host clipboard. Optional max_lines springs the source height and turns its chevron; short sources stay open.

Desktop GPU and web use the exact same pure K KUI component.
