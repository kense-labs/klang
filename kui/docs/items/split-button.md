# Split button

Publish immediately or open the adjacent menu for three alternatives.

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
kui add split-button
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.split_button;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_split_button::new("split-button");
    kui_split_button::render(state, ui)
}
```

Mount the entity as a KUI child. Down opens the menu. Arrows move between enabled options; Enter selects, Escape returns focus to the arrow.

The arrow stays still as the menu opens. The main segment follows the label width.

## Interface

The control, its nested actions and their highlights use the theme’s `radius.md` (8px by default).

- Event: `Activated(const u8[:])`.
- API: `Segment::with_menu(Vec<Choice>)`.
- Implementation: `registry/src/components/split_button.rs`.
- Preview: [English](/en/kui/components/split-button/) · [中文](/kui/components/split-button/).
