# Button group

Related commands share a continuous surface. Try the edit, zoom and save/preview rows.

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
kui add button-group
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.button_group;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_button_group::new("button-group");
    kui_button_group::render(state, ui)
}
```

Mount the entity as a KUI child. Each segment emits its own stable id. Zoom +/- changes the percentage; the middle segment resets it.

The rows are 44px high (36px for zoom) including their shared border. The highlight travels between adjacent segments.

## Interface

The control, its nested actions and their highlights use the theme’s `radius.md` (8px by default).

- Event: `Activated(const u8[:])`.
- API: `update_label(id, label, cx)`.
- Implementation: `registry/src/components/button_group.rs`.
- Preview: [English](/en/kui/components/button-group/) · [中文](/kui/components/button-group/).
