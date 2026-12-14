# SymbolPicker

Find a symbol by category or search and insert it into a host view.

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
kui add emoji-picker
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.emoji_picker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_emoji_picker::new("emoji-picker");
    kui_emoji_picker::render(state, ui)
}
```

## Interaction

Search in English or Chinese, or move between categories. Arrow keys move the current emoji. Enter inserts it. Hold Shift while choosing to keep the picker open.

## API

`standard` · `(window, cx)`

standard loads 1,870 emoji. new accepts a custom Vec<Symbol>. SymbolPicked contains the selected Unicode sequence including its tone. Save SymbolPreferences and pass it to with_preferences to restore the tone and up to 27 recent selections.

## Motion

Indicator uses measured tab positions, preview pops on active change, tone menu reverses through the same progress.

Desktop GPU and web use the exact same pure K KUI component.
