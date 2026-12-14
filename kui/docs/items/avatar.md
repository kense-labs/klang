# Avatar

Identify one person with a portrait or an initials fallback.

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
kui add avatar
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.avatar;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_avatar::new("avatar");
    kui_avatar::render(state, ui)
}
```

## Interaction

Use a profile name for the accessible image label and fallback initials.

## API

`new` · `(Person, f32)`

Use a profile name for the accessible image label and fallback initials.

## Motion

An already decoded image appears directly. A newly decoded image fades in from soft focus over its initials. Presence appears with a short scale change.

Desktop GPU and web use the exact same pure K KUI component.
