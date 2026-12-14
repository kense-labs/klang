# AvatarGroup

Show a compact group of people and reveal the remaining members.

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
kui add avatar-group
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.avatar_group;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_avatar_group::new("avatar-group");
    kui_avatar_group::render(state, ui)
}
```

## Interaction

Set the visible member limit. Activate the overflow count to inspect the roster.

## API

`set_people` · `Vec<Person>`

Set the visible member limit. Activate the overflow count to inspect the roster.

## Motion

Hover spreads nearby portraits and raises the active one. Membership changes resize keyed slots and roll the overflow count in the direction of change.

Desktop GPU and web use the exact same pure K KUI component.
