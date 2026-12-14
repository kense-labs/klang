# Expanding button group

Reveal a label in place. Mail, document and publishing actions have separate strips.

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
kui add expanding-button-group
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.expanding_button_group;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_expanding_button_group::new("expanding-button-group");
    kui_expanding_button_group::render(state, ui)
}
```

Mount the entity as a KUI child. Hover or focus an icon to reveal its label. The neighbors slide; with reduced motion widths update immediately.

## Interface

The control, its nested actions and their highlights use the theme’s `radius.md` (8px by default).

- Event: `Activated(const u8[:])`.
- API: `Segment::width`.
- Implementation: `registry/src/components/expanding_button_group.rs`.
- Preview: [English](/en/kui/components/expanding-button-group/) · [中文](/kui/components/expanding-button-group/).
