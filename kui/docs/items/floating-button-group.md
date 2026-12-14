# Floating button group

Spaced controls in a tray; examples include a vertical toolbar and a compact message toolbar.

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
kui add floating-button-group
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.floating_button_group;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_floating_button_group::new("floating-button-group");
    kui_floating_button_group::render(state, ui)
}
```

Mount the entity as a KUI child. Arrows skip disabled tools. Undo initially enables Redo. The highlight travels without moving the controls.

## Interface

The control, its nested actions and their highlights use the theme’s `radius.md` (8px by default).

- Event: `Activated(const u8[:])`.
- API: `vertical() / set_disabled(id, disabled, cx)`.
- Implementation: `registry/src/components/floating_button_group.rs`.
- Preview: [English](/en/kui/components/floating-button-group/) · [中文](/kui/components/floating-button-group/).
